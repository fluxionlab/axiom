///|
async test "200+ real StateMachineHandles achieve strict O(actual subscribers) interaction routing" {
  // Build an entity with 202 state properties:
  // - 200 unrelated StateMachines listening to distinct interactions `noise_0 .. noise_199`
  // - 2 target StateMachines listening to `approve_order` (one via Eq, one via In([...]) + And)
  let props : Array[@core.Property] = [@core.Property::string("title")]
  let interactions : Array[@core.Interaction] = []
  let bindings : Array[@core.ComputationBinding] = []

  let make_inter_sm = fn(
    trigger_match : @core.BoolExp?,
  ) -> @core.StateMachineSpec {
    @core.StateMachineSpec::new(
      states=[
        @core.StateNodeSpec::new("idle"),
        @core.StateNodeSpec::new("active"),
      ],
      initial_state="idle",
      transfers=[
        @core.StateTransferSpec::new(
          current="idle",
          next="active",
          trigger_record=@core.interaction_event_entity_name,
          trigger_mutation=@core.MutationEventKind::Create,
          trigger_match~,
          target_id_path="payload.order_id",
        ),
      ],
    )
  }

  for i = 0; i < 200; i = i + 1 {
    let col = "s_" + i.to_string()
    let iname = "noise_" + i.to_string()
    props.push(@core.Property::string(col, nullable=true))
    interactions.push(
      @core.Interaction::public(
        name=iname,
        action=@core.Action::new(iname, kind=@core.ActionKind::Custom(iname)),
        payload=Some(
          @core.Payload::new([
            @core.PayloadItem::new(
              "order_id",
              @core.PayloadItemType::Scalar(@core.ScalarType::String),
            ),
          ]),
        ),
      ),
    )
    bindings.push(
      @core.ComputationBinding::new(
        id=Some("Order." + col),
        target=@core.BindingTarget::Property(record="Order", property=col),
        spec=@core.ComputationSpec::StateMachine(
          make_inter_sm(
            Some(
              @core.BoolExp::atom(
                "interaction_name",
                @core.MatchOp::eq(Json::string(iname)),
              ),
            ),
          ),
        ),
      ),
    )
  }

  // Target interaction #1 (`approve_order`) and #2 (`fast_approve`) + unsubscribed audited interaction
  for iname in ["approve_order", "fast_approve", "unwatched_audit"] {
    interactions.push(
      @core.Interaction::public(
        name=iname,
        action=@core.Action::new(iname, kind=@core.ActionKind::Custom(iname)),
        payload=Some(
          @core.Payload::new([
            @core.PayloadItem::new(
              "order_id",
              @core.PayloadItemType::Scalar(@core.ScalarType::String),
            ),
          ]),
        ),
        persistence=if iname == "unwatched_audit" {
          @core.EventPersistence::TransactionalAudit(
            capture_result_ids=false,
            retention_ttl_ms=None,
          )
        } else {
          @core.EventPersistence::Auto
        },
      ),
    )
  }

  props.push(@core.Property::string("approval_state", nullable=true))
  props.push(@core.Property::string("audit_state", nullable=true))
  bindings.push(
    @core.ComputationBinding::new(
      id=Some("Order.approval_state"),
      target=@core.BindingTarget::Property(
        record="Order",
        property="approval_state",
      ),
      spec=@core.ComputationSpec::StateMachine(
        make_inter_sm(
          Some(
            @core.BoolExp::atom(
              "interaction_name",
              @core.MatchOp::eq(Json::string("approve_order")),
            ),
          ),
        ),
      ),
    ),
  )
  bindings.push(
    @core.ComputationBinding::new(
      id=Some("Order.audit_state"),
      target=@core.BindingTarget::Property(
        record="Order",
        property="audit_state",
      ),
      spec=@core.ComputationSpec::StateMachine(
        make_inter_sm(
          Some(
            @core.BoolExp::and_(
              @core.BoolExp::atom(
                "interaction_name",
                @core.MatchOp::in_([
                  Json::string("approve_order"),
                  Json::string("fast_approve"),
                ]),
              ),
              @core.BoolExp::atom("payload.order_id", @core.MatchOp::IsNotNull),
            ),
          ),
        ),
      ),
    ),
  )

  let order = @core.Entity::new("Order", properties=props)
  let mod = @core.SchemaModule::new(
    "sm_200_stress",
    entities=[order],
    interactions~,
    computation_bindings=bindings,
  )
  let schema = @core.Schema::compile([mod])
  let driver = @driver.SqliteDriver::open_memory()
  let ctrl = @runtime.Controller::new(schema, driver)
  let traces = @computations.ExecutionTraceBook::new()
  @computations.register_builtin_computations_on_controller(
    ctrl,
    tracer=Some(traces),
  )

  let sm = ctrl.build_source_map(strict=true)
  assert_eq(sm.node_count(), 202)
  // Static 4D O(1) index assertions:
  assert_eq(sm.subscribers_for_interaction("approve_order").length(), 2)
  assert_eq(sm.subscribers_for_interaction("fast_approve").length(), 1)
  assert_eq(sm.subscribers_for_interaction("noise_77").length(), 1)
  assert_eq(sm.subscribers_for_interaction("unwatched_audit").length(), 0)

  ctrl.setup()

  let ord = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Order", Map([("title", @driver.SqlValue::Text("VIP"))]))
  let oid = ord.id().unwrap()

  // Reset trace counters after Phase A initial state writes
  for i = 0; i < 200; i = i + 1 {
    traces.get("Order.s_" + i.to_string()).unwrap().reset()
  }
  traces.get("Order.approval_state").unwrap().reset()
  traces.get("Order.audit_state").unwrap().reset()

  // 1. Dispatch `approve_order`: strictly 2 candidates woken out of 202!
  let _ = ctrl.dispatch(
    "approve_order",
    @runtime.InteractionContext::new(
      payload=Map([("order_id", @driver.SqlValue::Text(oid))]),
    ),
  )
  assert_eq(ctrl.last_routed_candidate_count(), 2)
  let woken_ids = ctrl.last_routed_computation_ids()
  assert_eq(woken_ids.length(), 2)
  assert_true(woken_ids.contains("Order.approval_state"))
  assert_true(woken_ids.contains("Order.audit_state"))

  // Verify ZERO executions (0 full, 0 incremental, 0 skip) on all 200 unrelated StateMachines!
  for i = 0; i < 200; i = i + 1 {
    let t = traces.get("Order.s_" + i.to_string()).unwrap()
    assert_eq(
      t.full_recompute_count() + t.incremental_count() + t.skip_count(),
      0,
    )
  }
  assert_eq(traces.get("Order.approval_state").unwrap().incremental_count(), 1)
  assert_eq(traces.get("Order.audit_state").unwrap().incremental_count(), 1)

  let updated = ctrl
    .find_one("Order", @storage.MatchExp::Eq("id", @driver.SqlValue::Text(oid)))
    .unwrap()
  assert_eq(
    updated.get("approval_state"),
    Some(@driver.SqlValue::Text("active")),
  )
  assert_eq(updated.get("audit_state"), Some(@driver.SqlValue::Text("active")))
  assert_eq(updated.get("s_0"), Some(@driver.SqlValue::Text("idle")))
  assert_eq(updated.get("s_199"), Some(@driver.SqlValue::Text("idle")))

  // 2. Dispatch `noise_77`: strictly 1 candidate woken out of 202!
  let _ = ctrl.dispatch(
    "noise_77",
    @runtime.InteractionContext::new(
      payload=Map([("order_id", @driver.SqlValue::Text(oid))]),
    ),
  )
  assert_eq(ctrl.last_routed_candidate_count(), 1)
  assert_eq(ctrl.last_routed_computation_ids(), ["Order.s_77"])
  assert_eq(traces.get("Order.s_77").unwrap().incremental_count(), 1)
  let t76 = traces.get("Order.s_76").unwrap()
  assert_eq(
    t76.full_recompute_count() + t76.incremental_count() + t76.skip_count(),
    0,
  )
  let t78 = traces.get("Order.s_78").unwrap()
  assert_eq(
    t78.full_recompute_count() + t78.incremental_count() + t78.skip_count(),
    0,
  )

  // 3. Dispatch `unwatched_audit`: strictly 0 candidates woken out of 202!
  let _ = ctrl.dispatch(
    "unwatched_audit",
    @runtime.InteractionContext::new(
      payload=Map([("order_id", @driver.SqlValue::Text(oid))]),
    ),
  )
  assert_eq(ctrl.last_routed_candidate_count(), 0)
  assert_eq(ctrl.last_routed_computation_ids(), [])

  @driver.DatabaseDriver::close(driver)
}

///|
async test "200+ real StateMachineHandles field-level Update routing + mixed Create/Update trigger_keys" {
  // Ticket has 1 unrelated column (`notes`), 201 trigger columns (`f_0 .. f_200`),
  // 201 StateMachine columns (`st_0 .. st_200`), plus 1 mixed Create+Update StateMachine (`mixed_st`).
  // To stay well within SQLite's column count limit (2000), 1 + 201 + 201 + 1 = 404 columns fits easily!
  let props : Array[@core.Property] = [
    @core.Property::string("notes", nullable=true),
    @core.Property::string("mixed_st", nullable=true),
  ]
  let bindings : Array[@core.ComputationBinding] = []

  for i = 0; i < 201; i = i + 1 {
    let fcol = "f_" + i.to_string()
    let scol = "st_" + i.to_string()
    props.push(@core.Property::string(fcol, nullable=true))
    props.push(@core.Property::string(scol, nullable=true))
    bindings.push(
      @core.ComputationBinding::new(
        id=Some("Ticket." + scol),
        target=@core.BindingTarget::Property(record="Ticket", property=scol),
        spec=@core.ComputationSpec::StateMachine(
          @core.StateMachineSpec::new(
            states=[
              @core.StateNodeSpec::new("init"),
              @core.StateNodeSpec::new("changed"),
            ],
            initial_state="init",
            transfers=[
              @core.StateTransferSpec::new(
                current="init",
                next="changed",
                trigger_record="Ticket",
                trigger_mutation=@core.MutationEventKind::Update,
                trigger_keys=[fcol],
                target_id_path="record_id",
              ),
            ],
          ),
        ),
      ),
    )
  }

  // Mixed StateMachine: Create (trigger_keys=[]) + Update (trigger_keys=["f_200"])
  bindings.push(
    @core.ComputationBinding::new(
      id=Some("Ticket.mixed_st"),
      target=@core.BindingTarget::Property(record="Ticket", property="mixed_st"),
      spec=@core.ComputationSpec::StateMachine(
        @core.StateMachineSpec::new(
          states=[
            @core.StateNodeSpec::new("new"),
            @core.StateNodeSpec::new("created"),
            @core.StateNodeSpec::new("escalated"),
          ],
          initial_state="new",
          transfers=[
            @core.StateTransferSpec::new(
              current="new",
              next="created",
              trigger_record="Ticket",
              trigger_mutation=@core.MutationEventKind::Create,
              trigger_keys=[],
              target_id_path="record_id",
            ),
            @core.StateTransferSpec::new(
              current="created",
              next="escalated",
              trigger_record="Ticket",
              trigger_mutation=@core.MutationEventKind::Update,
              trigger_keys=["f_200"],
              target_id_path="record_id",
            ),
          ],
        ),
      ),
    ),
  )

  let ticket = @core.Entity::new("Ticket", properties=props)
  let mod = @core.SchemaModule::new(
    "sm_field_200",
    entities=[ticket],
    computation_bindings=bindings,
  )
  let schema = @core.Schema::compile([mod])
  let driver = @driver.SqliteDriver::open_memory()
  let ctrl = @runtime.Controller::new(schema, driver)
  let traces = @computations.ExecutionTraceBook::new()
  @computations.register_builtin_computations_on_controller(
    ctrl,
    tracer=Some(traces),
  )
  ctrl.setup()

  // Create Ticket: mixed_st receives Create lifecycle event -> transitions `new` -> `created`!
  let tk = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Ticket", Map([("notes", @driver.SqlValue::Text("hello"))]))
  let tid = tk.id().unwrap()
  let after_create = ctrl
    .find_one(
      "Ticket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tid)),
    )
    .unwrap()
  assert_eq(
    after_create.get("mixed_st"),
    Some(@driver.SqlValue::Text("created")),
  )

  // Reset all traces before testing Update routing
  for i = 0; i < 201; i = i + 1 {
    traces.get("Ticket.st_" + i.to_string()).unwrap().reset()
  }
  traces.get("Ticket.mixed_st").unwrap().reset()

  // 1. Update unrelated column `notes`: strictly 0 candidates woken out of 202!
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Ticket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tid)),
      Map([("notes", @driver.SqlValue::Text("edited"))]),
    )
  assert_eq(ctrl.last_routed_candidate_count(), 0)
  assert_eq(ctrl.last_routed_computation_ids(), [])
  for i = 0; i < 201; i = i + 1 {
    let ti = traces.get("Ticket.st_" + i.to_string()).unwrap()
    assert_eq(
      ti.full_recompute_count() + ti.incremental_count() + ti.skip_count(),
      0,
    )
  }
  let tm = traces.get("Ticket.mixed_st").unwrap()
  assert_eq(
    tm.full_recompute_count() + tm.incremental_count() + tm.skip_count(),
    0,
  )

  // 2. Update `f_42`: strictly 1 candidate (`Ticket.st_42`) woken out of 202!
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Ticket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tid)),
      Map([("f_42", @driver.SqlValue::Text("go"))]),
    )
  assert_eq(ctrl.last_routed_candidate_count(), 1)
  assert_eq(ctrl.last_routed_computation_ids(), ["Ticket.st_42"])
  assert_eq(traces.get("Ticket.st_42").unwrap().incremental_count(), 1)
  let t41 = traces.get("Ticket.st_41").unwrap()
  assert_eq(
    t41.full_recompute_count() + t41.incremental_count() + t41.skip_count(),
    0,
  )
  let tm2 = traces.get("Ticket.mixed_st").unwrap()
  assert_eq(
    tm2.full_recompute_count() + tm2.incremental_count() + tm2.skip_count(),
    0,
  )

  // 3. Update `f_200`: strictly 2 candidates (`Ticket.st_200` and `Ticket.mixed_st`) woken!
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Ticket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tid)),
      Map([("f_200", @driver.SqlValue::Text("urgent"))]),
    )
  assert_eq(ctrl.last_routed_candidate_count(), 2)
  let woken200 = ctrl.last_routed_computation_ids()
  assert_eq(woken200.length(), 2)
  assert_true(woken200.contains("Ticket.st_200"))
  assert_true(woken200.contains("Ticket.mixed_st"))

  let after_f200 = ctrl
    .find_one(
      "Ticket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tid)),
    )
    .unwrap()
  assert_eq(after_f200.get("st_42"), Some(@driver.SqlValue::Text("changed")))
  assert_eq(after_f200.get("st_200"), Some(@driver.SqlValue::Text("changed")))
  assert_eq(
    after_f200.get("mixed_st"),
    Some(@driver.SqlValue::Text("escalated")),
  )
  assert_eq(after_f200.get("st_0"), Some(@driver.SqlValue::Text("init")))

  @driver.DatabaseDriver::close(driver)
}
