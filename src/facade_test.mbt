///|
/// Top-level `@axiom` facade blackbox test covering all 7 active subpackages
/// (`core`, `driver`, `storage`, `runtime`, `computations`, `async_computations`,
/// `migration`) and Axiom v2 capabilities using ONLY `@axiom.*` imports.
async test "top-level @axiom facade exercises all 7 subpackages end-to-end" {
  // 0. Root facade version & identifier helpers (core)
  assert_eq(@axiom.version(), "0.1.0")
  assert_true(@axiom.is_valid_identifier("Order"))
  assert_false(@axiom.is_valid_identifier("123bad"))

  // Verify core SchemaError is catchable through @axiom
  let mut saw_schema_err = false
  try {
    let _ = @axiom.Schema::new(entities=[
      @axiom.Entity::new("Dup"),
      @axiom.Entity::new("Dup"),
    ])
  } catch {
    @axiom.SchemaError::DuplicateName(kind="Entity", name="Dup") =>
      saw_schema_err = true
    _ => ()
  }
  assert_true(saw_schema_err)

  // 1. Driver capability & typed error checks through @axiom (driver)
  assert_eq(@axiom.Dialect::Sqlite.placeholder(1), "?")
  assert_eq(@axiom.Dialect::Postgres.placeholder(2), "$2")
  assert_true(@axiom.DriverCapability::postgres().supports_serializable)
  let mut saw_driver_err = false
  try {
    let _ = @axiom.PostgresDriver::open(
      "postgresql://axiom:axiom@127.0.0.1:55439/axiom_default",
      max_connections=0,
    )
  } catch {
    @axiom.DriverError::ConnectionFailed(_) => saw_driver_err = true
    _ => ()
  }
  assert_true(saw_driver_err)

  // 2. Domain schema assembled via Open Schema (`Schema::compile`) with entities,
  //    relation, unique/identity, incremental computations (Count, Summation, Min,
  //    Max, LatestBy, Lookup, KeyedProjection, RecordStateMachine, ScopedSequence),
  //    dictionary, ExternalProcess, Outbox, and ScheduledTrigger (core + computations + async_computations)
  let approval_rsm = @axiom.RecordStateMachineSpec::new(
    state_property="review_status",
    owned_properties=["reviewer", "decision_note"],
    states=[
      @axiom.StateNodeSpec::new("draft"),
      @axiom.StateNodeSpec::new("screening"),
      @axiom.StateNodeSpec::new("approved"),
      @axiom.StateNodeSpec::new("rejected"),
      @axiom.StateNodeSpec::new("expired"),
    ],
    initial_state="draft",
    transfers=[
      @axiom.RecordStateTransferSpec::new(
        current="draft",
        next="screening",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.case_id",
        trigger_mutation=@axiom.MutationEventKind::Create,
        trigger_match=Some(
          @axiom.BoolExp::atom(
            "interaction_name",
            @axiom.MatchOp::eq(Json::string("submitReview")),
          ),
        ),
        patch_fields=[
          @axiom.FieldPatchSpec::new(
            property="reviewer",
            expr=@axiom.FieldPatchExpr::EventPath("payload.reviewer"),
          ),
        ],
      ),
    ],
  )
  let approval_ep = @axiom.ExternalProcessSpec::new(
    name="approval_screening_proc",
    host_entity="ApprovalCase",
    attempt_fence_property="attempt_fence",
    outbox_topic="approval.screening",
    state_property=Some("review_status"),
    trigger_state=Some("screening"),
    input_projection=["case_code", "reviewer"],
    timeout_ms=Some(10000L),
    on_completed=[
      @axiom.FieldPatchSpec::new(
        property="review_status",
        expr=@axiom.FieldPatchExpr::literal(Json::string("approved")),
      ),
      @axiom.FieldPatchSpec::new(
        property="decision_note",
        expr=@axiom.FieldPatchExpr::OutcomePath("note"),
      ),
    ],
    on_failed=[
      @axiom.FieldPatchSpec::new(
        property="review_status",
        expr=@axiom.FieldPatchExpr::literal(Json::string("rejected")),
      ),
    ],
    on_expired=[
      @axiom.FieldPatchSpec::new(
        property="review_status",
        expr=@axiom.FieldPatchExpr::literal(Json::string("expired")),
      ),
    ],
  )
  let approval_case = @axiom.Entity::new("ApprovalCase", properties=[
    @axiom.Property::string("case_code"),
    @axiom.Property::string("review_status", nullable=true),
    @axiom.Property::string("reviewer", nullable=true),
    @axiom.Property::string("decision_note", nullable=true),
    @axiom.Property::int(
      "attempt_fence",
      default_value=Some(@axiom.DefaultValueSpec::literal(Json::number(0.0))),
    ),
  ])

  let catalog_item = @axiom.Entity::new("CatalogItem", properties=[
    @axiom.Property::string("sku"),
    @axiom.Property::string("title"),
  ])

  let customer_entity = @axiom.Entity::new(
    "Customer",
    properties=[
      @axiom.Property::string("code"),
      @axiom.Property::string("featured_item_id", nullable=true),
      @axiom.Property::string("featured_title", nullable=true),
      @axiom.Property::int(
        "order_count",
        computation=Some(
          @axiom.ComputationSpec::Count(
            @axiom.CountSpec::new(
              record_name="Order",
              property_name=Some("orders"),
            ),
          ),
        ),
      ),
      @axiom.Property::float(
        "total_amount",
        computation=Some(
          @axiom.ComputationSpec::Summation({
            record_name: "Order",
            property_name: Some("orders"),
            value_field: "amount",
            match_exp: None,
            attribute_query: [],
            callback_name: None,
          }),
        ),
      ),
      @axiom.Property::int("min_order_amount", nullable=true),
      @axiom.Property::int("max_order_amount", nullable=true),
      @axiom.Property::string("latest_order_no", nullable=true),
    ],
    identity=Some(@axiom.EntityIdentity::new("customer_code", ["code"])),
  )

  let order_sm = @axiom.StateMachineSpec::new(
    states=[
      @axiom.StateNodeSpec::new("pending"),
      @axiom.StateNodeSpec::new("approved"),
    ],
    initial_state="pending",
    transfers=[
      @axiom.StateTransferSpec::new(
        current="pending",
        next="approved",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.order_id",
        trigger_mutation=@axiom.MutationEventKind::Create,
        trigger_match=Some(
          @axiom.BoolExp::atom(
            "interaction_name",
            @axiom.MatchOp::eq(Json::string("approveOrder")),
          ),
        ),
      ),
    ],
  )

  let order_seq_spec = @axiom.ScopedSequenceSpec::new(
    name="facade_order_seq",
    scope=[
      @axiom.ScopedSequenceScopeItem::ScalarScope(
        name="customer_code",
        scalar_type=@axiom.ScalarType::String,
        path="customer_code",
      ),
    ],
    initial_value=1L,
    step=1L,
  )

  let order_entity_v1 = @axiom.Entity::new(
    "Order",
    properties=[
      @axiom.Property::string("order_no"),
      @axiom.Property::string("customer_code"),
      @axiom.Property::int("amount"),
      @axiom.Property::int("seq_no", nullable=true),
      @axiom.Property::string(
        "status",
        computation=Some(@axiom.ComputationSpec::StateMachine(order_sm)),
      ),
      @axiom.Property::string(
        "risk_badge",
        nullable=true,
        computation=Some(
          @axiom.ComputationSpec::Custom({
            name: "async_risk_badge",
            data_deps: [],
            event_deps: [],
            attribute_query: ["amount"],
            use_last_value: false,
            async_config: Some(@axiom.AsyncConfig::new()),
            config: None,
          }),
        ),
      ),
    ],
    constraints=[@axiom.UniqueConstraint::new("uq_order_no", ["order_no"])],
  )

  let order_summary_entity = @axiom.Entity::new("OrderSummary", properties=[
    @axiom.Property::string("order_no"),
    @axiom.Property::int("amount"),
  ])

  let customer_orders_rel = @axiom.Relation::new(
    name=Some("CustomerOrders"),
    source="Customer",
    source_property="orders",
    target="Order",
    target_property="customer",
    cardinality=@axiom.Cardinality::OneToMany,
  )

  let create_order_inter = @axiom.Interaction::public(
    name="createOrder",
    action=@axiom.Action::new("createOrder", kind=@axiom.ActionKind::Create),
    payload=Some(
      @axiom.Payload::new([
        @axiom.PayloadItem::new(
          "customer_id",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::String),
        ),
        @axiom.PayloadItem::new(
          "order_no",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::String),
        ),
        @axiom.PayloadItem::new(
          "amount",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::Int),
        ),
      ]),
    ),
    conditions=Some(
      @axiom.Conditions::single(
        @axiom.Condition::new("positive_amount", handler_name=Some("pos_amt")),
      ),
    ),
  )

  let approve_order_inter = @axiom.Interaction::public(
    name="approveOrder",
    action=@axiom.Action::new(
      "approveOrder",
      kind=@axiom.ActionKind::Custom("approveOrder"),
    ),
  )

  let submit_review_inter = @axiom.Interaction::public(
    name="submitReview",
    action=@axiom.Action::new(
      "submitReview",
      kind=@axiom.ActionKind::Custom("submitReview"),
    ),
  )

  let gmv_dict = @axiom.RealDictionary::new(
    "global_order_count",
    @axiom.ScalarType::Int,
    computation=Some(
      @axiom.ComputationSpec::Count(@axiom.CountSpec::new(record_name="Order")),
    ),
  )

  let v2_bindings : Array[@axiom.ComputationBinding] = [
    @axiom.ComputationBinding::new(
      id=Some("rsm_approval_case"),
      target=@axiom.BindingTarget::Properties(
        record="ApprovalCase",
        properties=ReadOnlyArray::from_array(
          approval_rsm.all_owned_properties(),
        ),
      ),
      spec=@axiom.ComputationSpec::RecordStateMachine(approval_rsm),
    ),
    @axiom.ComputationBinding::new(
      id=Some("lookup_customer_featured"),
      target=@axiom.BindingTarget::Properties(record="Customer", properties=[
        "featured_title",
      ]),
      spec=@axiom.ComputationSpec::Lookup(
        @axiom.LookupSpec::new(
          pointer_property="featured_item_id",
          target_entity="CatalogItem",
          projections=[
            @axiom.LookupProjectionField::new(
              host_property="featured_title",
              target_property="title",
            ),
          ],
        ),
      ),
    ),
    @axiom.ComputationBinding::new(
      id=Some("min_customer_order"),
      target=@axiom.BindingTarget::Property(
        record="Customer",
        property="min_order_amount",
      ),
      spec=@axiom.ComputationSpec::Min(
        @axiom.MinSpec::new(
          record_name="Order",
          value_field="amount",
          property_name=Some("orders"),
        ),
      ),
    ),
    @axiom.ComputationBinding::new(
      id=Some("max_customer_order"),
      target=@axiom.BindingTarget::Property(
        record="Customer",
        property="max_order_amount",
      ),
      spec=@axiom.ComputationSpec::Max(
        @axiom.MaxSpec::new(
          record_name="Order",
          value_field="amount",
          property_name=Some("orders"),
        ),
      ),
    ),
    @axiom.ComputationBinding::new(
      id=Some("latest_customer_order"),
      target=@axiom.BindingTarget::Property(
        record="Customer",
        property="latest_order_no",
      ),
      spec=@axiom.ComputationSpec::LatestBy(
        @axiom.LatestBySpec::new(
          record_name="Order",
          order_field="amount",
          value_field="order_no",
          property_name=Some("orders"),
        ),
      ),
    ),
    @axiom.ComputationBinding::new(
      id=Some("kp_order_summary"),
      target=@axiom.BindingTarget::Entity("OrderSummary"),
      spec=@axiom.ComputationSpec::KeyedProjection(
        @axiom.KeyedProjectionSpec::single_source(
          record_name="Order",
          key_properties=["order_no"],
          callback_name="project_order_summary",
          attribute_query=["order_no", "amount"],
        ),
      ),
    ),
    @axiom.ComputationBinding::new(
      id=Some("seq_order_no"),
      target=@axiom.BindingTarget::Property(record="Order", property="seq_no"),
      spec=@axiom.ComputationSpec::ScopedSequence(order_seq_spec),
    ),
  ]

  let schema_v1 = @axiom.Schema::compile([
    @axiom.SchemaModule::new(
      "facade_v1_mod",
      entities=[
        catalog_item, customer_entity, order_entity_v1, order_summary_entity, approval_case,
      ],
      relations=[customer_orders_rel],
      dictionaries=[gmv_dict],
      interactions=[
        create_order_inter, approve_order_inter, submit_review_inter,
      ],
      computation_bindings=v2_bindings,
      external_processes=[approval_ep],
    ),
  ])

  // 3. SQLite driver, Controller, ManualClock, Computations, Outbox/Trigger/ExternalProcess/AsyncEngine, MigrationEngine
  let sqlite = @axiom.SqliteDriver::open_memory()
  let clock = @axiom.ManualClock::new(initial_ms=1700000000000L)
  let trace_book = @axiom.ExecutionTraceBook::new()
  let callbacks = @axiom.ComputationCallbacks::new()
  callbacks.register_keyed_projection("project_order_summary", fn(
    _ctx,
    _alias,
    rec,
    _deps,
  ) {
    let ono = rec.get("order_no").unwrap()
    let amt = rec.get("amount").unwrap()
    [
      @axiom.TransformRowOutput::entity(
        Map([("order_no", ono), ("amount", amt)]),
      ),
    ]
  })
  let ctrl_v1 = @axiom.new_controller(
    schema_v1,
    sqlite,
    clock~,
    tracer=Some(trace_book),
    callbacks=Some(callbacks),
    config=@axiom.ControllerConfig::default(),
  )
  let outbox_engine = @axiom.OutboxEngine::new(schema_v1, clock~)
  let trigger_engine = @axiom.ScheduledTriggerEngine::new(schema_v1, clock~)
  let ep_engine = @axiom.ExternalProcessEngine::new(schema_v1, clock~)
  outbox_engine.attach(ctrl_v1)
  trigger_engine.attach(ctrl_v1)
  ep_engine.attach(ctrl_v1)

  // Register AsyncComputationEngine for Order.risk_badge (async_computations)
  let async_engine = @axiom.AsyncComputationEngine::new()
  async_engine.register(
    @axiom.AsyncComputationDef::new(
      "property:Order.risk_badge",
      @axiom.ComputationTarget::Property(entity="Order", property="risk_badge"),
      data_dep_sources=["Order"],
      compute=async fn(ctx, host_id) {
        let oid = match host_id {
          Some(id) => id
          None => return @axiom.AsyncComputeOutcome::Skip
        }
        let rec = ctx.find_one(
          "Order",
          @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(oid)),
        ) catch {
          _ => None
        }
        match rec {
          Some(r) => {
            let amt = match r.get("amount") {
              Some(@axiom.SqlValue::Int(v)) => v
              _ => 0L
            }
            @axiom.AsyncComputeOutcome::Async(
              args=Json::object(
                Map([
                  ("order_id", Json::string(oid)),
                  ("amount", Json::number(amt.to_double())),
                ]),
              ),
              freshness_key=None,
            )
          }
          None => @axiom.AsyncComputeOutcome::Skip
        }
      },
      async_return=fn(_rctx, result_opt, _args) {
        match result_opt {
          Some(String(badge)) =>
            @axiom.AsyncReturnApplyResult::Value(@axiom.SqlValue::Text(badge))
          _ => @axiom.AsyncReturnApplyResult::NoOp
        }
      },
    ),
  )
  async_engine.attach(ctrl_v1)

  // Inspect ComputationSourceMap & both direct `@axiom.NodeId` and alias `ComputationNodeId` (runtime)
  let source_map = ctrl_v1.build_source_map()
  assert_true(source_map.node_count() >= 4)
  let first_comp_node_id : @axiom.ComputationNodeId = source_map.nodes[0].node_id
  let direct_node_id : @axiom.NodeId = source_map.nodes[0].node_id
  assert_eq(first_comp_node_id.index, 0)
  assert_eq(direct_node_id, first_comp_node_id)

  // Register condition, actions, and post_commit hook (runtime)
  ctrl_v1.register_condition("pos_amt", fn(cctx) {
    match cctx.interaction_ctx.payload.get("amount") {
      Some(@axiom.SqlValue::Int(v)) => v > 0L
      _ => false
    }
  })
  ctrl_v1.register_action("createOrder", async fn(wctx, ictx) {
    let cid = ictx.payload.get("customer_id").unwrap().as_text().unwrap()
    let order_no = ictx.payload.get("order_no").unwrap().as_text().unwrap()
    let amt = ictx.payload.get("amount").unwrap().as_int().unwrap()
    let ord = wctx.create_fact(
      "Order",
      Map([
        ("order_no", @axiom.SqlValue::Text(order_no)),
        ("customer_code", @axiom.SqlValue::Text("ACME")),
        ("amount", @axiom.SqlValue::Int(amt)),
      ]),
    )
    let _ = wctx.create_relation("CustomerOrders", cid, ord.id().unwrap())
  })
  ctrl_v1.register_action("approveOrder", fn(_wctx, _ictx) { () })
  ctrl_v1.register_action("submitReview", fn(_wctx, _ictx) { () })

  let post_commit_events : Array[String] = []
  ctrl_v1.register_post_commit("createOrder", fn(pctx) {
    post_commit_events.push(pctx.event_id)
    Some(Json::string("notified"))
  })

  // Install V1 schema with MigrationEngine (migration + runtime)
  let migration_engine = @axiom.MigrationEngine::new()
  let setup_outcome = migration_engine.setup(
    ctrl_v1,
    options=@axiom.SetupMigrationOptions::install(),
  )
  assert_true(setup_outcome.installed)
  assert_true(@axiom.load_migration_manifest(sqlite) is Some(_))

  // 5. Exercise Entity.identity idempotency, Lookup, KeyedProjection, Min/Max/LatestBy, and reserve_sequence_range
  let item = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "CatalogItem",
      Map([
        ("sku", @axiom.SqlValue::Text("SKU-1")),
        ("title", @axiom.SqlValue::Text("Pro Workstation")),
      ]),
    )
  let item_id = item.id().unwrap()
  let cust1 = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Customer",
      Map([
        ("code", @axiom.SqlValue::Text("ACME")),
        ("featured_item_id", @axiom.SqlValue::Text(item_id)),
      ]),
    )
  let cust1_dup = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Customer",
      Map([
        ("code", @axiom.SqlValue::Text("ACME")),
        ("featured_item_id", @axiom.SqlValue::Text(item_id)),
      ]),
    )
  assert_eq(cust1.id(), cust1_dup.id())
  let cust_id = cust1.id().unwrap()
  let seq_key = @axiom.encode_scoped_sequence_key(
    order_seq_spec,
    Map([("customer_code", @axiom.SqlValue::Text("ACME"))]),
  )
  let reserved : @axiom.ReservedSequenceRange = @axiom.reserve_sequence_range(
    ctrl_v1, order_seq_spec, seq_key, 3,
  )
  assert_eq(reserved.values(), [1L, 2L, 3L])

  // Verify condition admission denial raises typed RuntimeError
  let mut denied = false
  try {
    let _ = ctrl_v1.dispatch(
      "createOrder",
      @axiom.InteractionContext::new(
        payload=Map([
          ("customer_id", @axiom.SqlValue::Text(cust_id)),
          ("order_no", @axiom.SqlValue::Text("ORD-BAD")),
          ("amount", @axiom.SqlValue::Int(-10L)),
        ]),
      ),
    )
  } catch {
    @axiom.RuntimeError::AdmissionDenied(interaction="createOrder", ..) =>
      denied = true
    _ => ()
  }
  assert_true(denied)

  // Dispatch valid orders via Controller (runtime + computations + storage)
  let d1 = ctrl_v1.dispatch(
    "createOrder",
    @axiom.InteractionContext::new(
      payload=Map([
        ("customer_id", @axiom.SqlValue::Text(cust_id)),
        ("order_no", @axiom.SqlValue::Text("ORD-1")),
        ("amount", @axiom.SqlValue::Int(250L)),
      ]),
    ),
    options=@axiom.DispatchOptions::default(),
  )
  assert_true(@axiom.is_post_commit_phase_complete(d1))
  assert_eq(post_commit_events.length(), 1)

  let bt_res = ctrl_v1.run_in_business_transaction(
    @axiom.BusinessTransactionOptions::new(name="create_second_order"),
    async fn(scope) {
      let _ = scope.dispatch(
        "createOrder",
        @axiom.InteractionContext::new(
          payload=Map([
            ("customer_id", @axiom.SqlValue::Text(cust_id)),
            ("order_no", @axiom.SqlValue::Text("ORD-2")),
            ("amount", @axiom.SqlValue::Int(750L)),
          ]),
        ),
      )
      "ok"
    },
  )
  assert_eq(bt_res.value, "ok")

  // Verify incremental Count, Summation, Min, Max, LatestBy, Lookup, KeyedProjection, and RealDictionary
  let refreshed_cust = ctrl_v1
    .find_one(
      "Customer",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(cust_id)),
      query=@axiom.AttributeQuery::All,
    )
    .unwrap()
  assert_eq(refreshed_cust.get("order_count"), Some(@axiom.SqlValue::Int(2L)))
  assert_eq(
    refreshed_cust.get("total_amount"),
    Some(@axiom.SqlValue::Float(1000.0)),
  )
  assert_eq(
    refreshed_cust.get("min_order_amount"),
    Some(@axiom.SqlValue::Int(250L)),
  )
  assert_eq(
    refreshed_cust.get("max_order_amount"),
    Some(@axiom.SqlValue::Int(750L)),
  )
  assert_eq(
    refreshed_cust.get("latest_order_no"),
    Some(@axiom.SqlValue::Text("ORD-2")),
  )
  assert_eq(
    refreshed_cust.get("featured_title"),
    Some(@axiom.SqlValue::Text("Pro Workstation")),
  )
  assert_eq(ctrl_v1.find_records("OrderSummary").length(), 2)
  assert_eq(
    ctrl_v1.get_global_value("global_order_count"),
    Some(@axiom.SqlValue::Int(2L)),
  )

  // Verify storage Modifier + OrderBy + bool_exp_to_match_exp
  let filter_match = @axiom.bool_exp_to_match_exp(
    @axiom.BoolExp::atom("amount", @axiom.MatchOp::gte(Json::number(200.0))),
  )
  let sorted_orders = ctrl_v1
    .storage(@kernel.Cap::mint())
    .find(
      sqlite,
      "Order",
      match_exp=filter_match,
      modifier=Some(
        @axiom.Modifier::new(order_by=[@axiom.OrderBy::desc("amount")]),
      ),
    )
  assert_eq(sorted_orders.length(), 2)
  assert_eq(
    sorted_orders[0].get("order_no"),
    Some(@axiom.SqlValue::Text("ORD-2")),
  )
  let order2_id = sorted_orders[0].id().unwrap()
  assert_eq(
    sorted_orders[0].get("status"),
    Some(@axiom.SqlValue::Text("pending")),
  )

  // Verify StateMachine transition via dispatch
  let _ = ctrl_v1.dispatch(
    "approveOrder",
    @axiom.InteractionContext::new(
      payload=Map([("order_id", @axiom.SqlValue::Text(order2_id))]),
    ),
  )
  let order2_after = ctrl_v1
    .find_one(
      "Order",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(order2_id)),
    )
    .unwrap()
  assert_eq(order2_after.get("status"), Some(@axiom.SqlValue::Text("approved")))

  // 6. Exercise RecordStateMachine + ExternalProcess + Outbox + ScheduledTrigger end-to-end
  let approval_rec = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "ApprovalCase",
      Map([("case_code", @axiom.SqlValue::Text("CASE-1"))]),
    )
  let case_id = approval_rec.id().unwrap()
  let _ = ctrl_v1.dispatch(
    "submitReview",
    @axiom.InteractionContext::new(
      payload=Map([
        ("case_id", @axiom.SqlValue::Text(case_id)),
        ("reviewer", @axiom.SqlValue::Text("alice")),
      ]),
    ),
  )
  let outbox_batch = outbox_engine.claim_outbox_batch(
    sqlite,
    "worker-1",
    topic=Some("approval.screening"),
    limit=10,
  )
  assert_eq(outbox_batch.length(), 1)
  assert_true(outbox_engine.ack_outbox(sqlite, outbox_batch[0].id, "worker-1"))

  // Stale fence is ignored safely without mutating the host record
  let stale_settle = @axiom.settle_external_process(
    ctrl_v1,
    "approval_screening_proc",
    case_id,
    99L,
    @axiom.ExternalProcessOutcome::Completed(
      Map([("note", Json::string("stale"))]),
    ),
  )
  assert_true(stale_settle is @axiom.SettleOutcome::StaleAttemptIgnored(..))

  // Matching fence settles atomically and applies pure FieldPatchSpec AST
  let applied_settle = @axiom.settle_external_process(
    ctrl_v1,
    "approval_screening_proc",
    case_id,
    1L,
    @axiom.ExternalProcessOutcome::Completed(
      Map([("note", Json::string("cleared"))]),
    ),
  )
  assert_true(applied_settle is @axiom.SettleOutcome::Applied(..))
  let settled_case = ctrl_v1
    .find_one(
      "ApprovalCase",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(case_id)),
    )
    .unwrap()
  assert_eq(
    settled_case.get("review_status"),
    Some(@axiom.SqlValue::Text("approved")),
  )
  assert_eq(
    settled_case.get("decision_note"),
    Some(@axiom.SqlValue::Text("cleared")),
  )
  // Trigger table & top-level drain_due_triggers helper accessible via @axiom
  assert_eq(@axiom.outbox_table_name, "_Outbox_")
  assert_eq(@axiom.scheduled_trigger_table_name, "_ScheduledTrigger_")
  let drained = @axiom.drain_due_triggers(
    ctrl_v1,
    now_ms=Some(1700000020000L),
    limit=10,
  )
  assert_true(drained.length() >= 0)

  // 7. Exercise AsyncComputationEngine delivery & cleanup (async_computations)
  let tasks = async_engine.list_tasks(sqlite, "property:Order.risk_badge")
  assert_eq(tasks.length(), 2)
  for task in tasks {
    assert_eq(task.status, @axiom.AsyncTaskStatus::Pending)
    let badge = if task.host_record_id == Some(order2_id) {
      "HIGH"
    } else {
      "LOW"
    }
    let updated = async_engine.complete_task_as_worker(
      sqlite,
      "property:Order.risk_badge",
      task.id,
      Json::string(badge),
    )
    assert_eq(updated, 1L)
    let outcome = async_engine.handle_async_return(
      ctrl_v1,
      "property:Order.risk_badge",
      task.id,
    )
    assert_true(
      outcome is @axiom.AsyncReturnOutcome::Applied(post_commit_failures=[]),
    )
  }
  let order2_with_badge = ctrl_v1
    .find_one(
      "Order",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(order2_id)),
    )
    .unwrap()
  assert_eq(
    order2_with_badge.get("risk_badge"),
    Some(@axiom.SqlValue::Text("HIGH")),
  )
  let cleanup_reports = async_engine.cleanup_async_tasks(ctrl_v1, statuses=[
    @axiom.AsyncTaskStatus::Applied,
  ])
  assert_eq(cleanup_reports[0].removed, 2L)

  // 8. Exercise online V1 -> V2 Schema Migration with default backfill & v2 stats (migration)
  let order_entity_v2 = @axiom.Entity::new(
    "Order",
    properties=[
      @axiom.Property::string("order_no"),
      @axiom.Property::string("customer_code"),
      @axiom.Property::int("amount"),
      @axiom.Property::int("seq_no", nullable=true),
      @axiom.Property::string(
        "currency",
        default_value=Some(
          @axiom.DefaultValueSpec::literal(Json::string("USD")),
        ),
      ),
      @axiom.Property::string(
        "status",
        computation=Some(@axiom.ComputationSpec::StateMachine(order_sm)),
      ),
      @axiom.Property::string(
        "risk_badge",
        nullable=true,
        computation=Some(
          @axiom.ComputationSpec::Custom({
            name: "async_risk_badge",
            data_deps: [],
            event_deps: [],
            attribute_query: ["amount"],
            use_last_value: false,
            async_config: Some(@axiom.AsyncConfig::new()),
            config: None,
          }),
        ),
      ),
    ],
    constraints=[@axiom.UniqueConstraint::new("uq_order_no", ["order_no"])],
  )
  let schema_v2 = @axiom.Schema::compile([
    @axiom.SchemaModule::new(
      "facade_v2_mod",
      entities=[
        catalog_item, customer_entity, order_entity_v2, order_summary_entity, approval_case,
      ],
      relations=[customer_orders_rel],
      dictionaries=[gmv_dict],
      interactions=[
        create_order_inter, approve_order_inter, submit_review_inter,
      ],
      computation_bindings=v2_bindings,
      external_processes=[approval_ep],
    ),
  ])
  let ctrl_v2 = @axiom.new_controller(
    schema_v2,
    sqlite,
    clock~,
    callbacks=Some(callbacks),
  )
  async_engine.attach(ctrl_v2)

  let diff = migration_engine.generate_migration_diff(ctrl_v2)
  let approved = @axiom.approve_migration_diff(diff, [])
  let plan = migration_engine.migrate(
    ctrl_v2,
    options=@axiom.MigrationOptions::new(
      approved_diff=Some(approved),
      batch_size=Some(50),
    ),
  )
  assert_eq(plan.fact_property_backfills.length(), 1)
  let stats : @axiom.MigrationExecutionStats = plan.execution_stats
  assert_true(stats.set_based_sql_backfills >= 1)
  let _strat : @axiom.TakeoverStrategy = @axiom.TakeoverStrategy::TakeoverWithBackfill
  let _evo : @axiom.ColumnEvolutionKind = @axiom.ColumnEvolutionKind::IntToFloat
  assert_eq(@axiom.migration_lock_table_name, "_MigrationLock_")
  let order2_v2 = ctrl_v2
    .find_one(
      "Order",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(order2_id)),
    )
    .unwrap()
  assert_eq(order2_v2.get("currency"), Some(@axiom.SqlValue::Text("USD")))

  let manifest_v2 = @axiom.load_migration_manifest(sqlite).unwrap()
  assert_eq(
    manifest_v2.model_hash,
    @axiom.build_migration_manifest(schema_v2).model_hash,
  )

  // Verify StorageError catchable via @axiom
  let mut saw_storage_err = false
  try {
    let _ = ctrl_v2
      .storage(@kernel.Cap::mint())
      .find(sqlite, "NonExistentEntity")
  } catch {
    @axiom.StorageError::UnknownEntity("NonExistentEntity") =>
      saw_storage_err = true
    _ => ()
  }
  assert_true(saw_storage_err)

  // Verify clock advance & ergonomic close_driver helper
  clock.advance(5000L)
  assert_eq(ctrl_v2.now_ms(), 1700000005000L)
  @axiom.close_driver(sqlite)
}

///|
priv struct FacadePiiSpyHook {
  mut calls : Int32
}

///|
impl @axiom.PiiErasureHook for FacadePiiSpyHook with fn on_erase_subject(
  self,
  _tx,
  _subject_kind,
  _subject_id,
  _mode,
) {
  self.calls = self.calls + 1
  1
}

///|
async test "@axiom root facade re-exports complete v2 Open Schema, CompiledSchemaPlan, and runtime contracts" {
  // 1. DecimalValue & DecimalError & sha256_hex / canonical_json_stringify via @axiom
  let d1 = @axiom.DecimalValue::from_string("123.45")
  let d2 = @axiom.DecimalValue::from_string("0.55")
  assert_eq(d1.add(d2).to_string(), "124.00")
  assert_eq(
    @axiom.sha256_hex("abc"),
    "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
  )
  assert_eq(
    @axiom.canonical_json_stringify(
      Json::object(Map([("b", Json::number(2.0)), ("a", Json::number(1.0))])),
    ),
    "{\"a\":1,\"b\":2}",
  )
  assert_eq(
    @axiom.sha256_canonical_json(Json::object(Map([("k", Json::string("v"))]))),
    @axiom.sha256_hex("{\"k\":\"v\"}"),
  )
  assert_eq(
    @axiom.extract_constrained_interaction_names(
      Some(
        @axiom.BoolExp::atom(
          "interaction_name",
          @axiom.MatchOp::eq(Json::string("list_accounts")),
        ),
      ),
    ),
    Some(["list_accounts"]),
  )

  // 2. Open Schema v2 AST: SchemaModule, CheckConstraint/ScalarExpr, IndexSpec,
  //    annotations, ComputationBinding, PolicyBinding, ExternalProcess/Outbox/ScheduledTrigger,
  //    and CompiledSchemaPlan diagnostics via @axiom
  let account = @axiom.Entity::new(
    "Account",
    properties=[
      @axiom.Property::string("owner_id"),
      @axiom.Property::decimal("balance", precision=18, scale=2),
      @axiom.Property::string(
        "secret_token",
        nullable=true,
        sensitivity=@axiom.FieldSensitivity::Secret,
      ),
      @axiom.Property::string(
        "email",
        nullable=true,
        sensitivity=@axiom.FieldSensitivity::Pii(
          subject_kind="User",
          subject_key_path="owner_id",
        ),
      ),
      @axiom.Property::string(
        "blob_payload",
        nullable=true,
        storage_mode=@axiom.StorageMode::ExternalBlobRef(max_inline_bytes=1024),
      ),
      @axiom.Property::string("state", nullable=true),
      @axiom.Property::int("attempt_fence", nullable=true),
      @axiom.Property::int("due_at", nullable=true),
    ],
    check_constraints=[
      @axiom.CheckConstraint::new(
        "non_negative_balance",
        @axiom.ScalarExpr::gte(
          @axiom.ScalarExpr::col("balance"),
          @axiom.ScalarExpr::int(0L),
        ),
      ),
    ],
    indexes=[
      @axiom.IndexSpec::new(
        "idx_account_owner",
        ["owner_id"],
        index_method=@axiom.IndexMethod::BTree,
      ),
    ],
  )
  let list_accounts = @axiom.Interaction::new(
    name="list_accounts",
    action=@axiom.Action::new("list_accounts", kind=@axiom.ActionKind::Get),
    data=Some(@axiom.Data::new("Account")),
    visibility=@axiom.InteractionVisibility::Protected,
    persistence=@axiom.EventPersistence::Auto,
    read_consistency=@axiom.ReadConsistency::Primary,
  )
  let kick_sync = @axiom.Interaction::public(
    name="kick_sync",
    action=@axiom.Action::new(
      "kick_sync",
      kind=@axiom.ActionKind::Custom("kick"),
    ),
  )
  let vocab = @axiom.SchemaModule::new("facade_v2_vocab", entities=[account], interactions=[
    list_accounts, kick_sync,
  ])
  let policy_mod = @axiom.SchemaModule::new(
    "facade_v2_policy",
    policy_bindings=[
      @axiom.PolicyBinding::new(
        interaction_name="list_accounts",
        conditions=@axiom.Conditions::single(
          @axiom.Condition::new(
            "allow_all",
            predicate=Some(@axiom.BoolExp::True),
          ),
        ),
      ),
    ],
    computation_bindings=[
      @axiom.ComputationBinding::new(
        target=@axiom.BindingTarget::Properties(record="Account", properties=[
          "state",
        ]),
        spec=@axiom.ComputationSpec::RecordStateMachine(
          @axiom.RecordStateMachineSpec::new(
            state_property="state",
            states=[
              @axiom.StateNodeSpec::new("idle"),
              @axiom.StateNodeSpec::new("syncing"),
              @axiom.StateNodeSpec::new("done"),
            ],
            initial_state="idle",
            transfers=[
              @axiom.RecordStateTransferSpec::new(
                current="idle",
                next="syncing",
                trigger_record=@axiom.interaction_event_entity_name,
                trigger_mutation=@axiom.MutationEventKind::Create,
                trigger_match=Some(
                  @axiom.BoolExp::atom(
                    "interaction_name",
                    @axiom.MatchOp::eq(Json::string("kick_sync")),
                  ),
                ),
                target_id_path="payload.account_id",
              ),
            ],
            cas_conflict_policy=@axiom.CasConflictPolicy::FailWithConflict,
          ),
        ),
        join_key=Some(
          @axiom.JoinKeySpec::equi_join([
            @axiom.KeyEquiJoinPair::new(
              host_property="owner_id",
              source_property="owner_id",
            ),
          ]),
        ),
      ),
    ],
    outboxes=[
      @axiom.OutboxSpec::new(
        name="account_outbox",
        topic="account.events",
        source_record="Account",
      ),
    ],
    scheduled_triggers=[
      @axiom.ScheduledTriggerSpec::new(
        name="account_due",
        host_entity="Account",
        due_at_property="due_at",
      ),
    ],
    external_processes=[
      @axiom.ExternalProcessSpec::new(
        name="account_sync_proc",
        host_entity="Account",
        attempt_fence_property="attempt_fence",
        outbox_topic="account.sync",
        state_property=Some("state"),
        trigger_state=Some("syncing"),
        on_completed=[
          @axiom.FieldPatchSpec::new(
            property="state",
            expr=@axiom.FieldPatchExpr::literal(Json::string("done")),
          ),
        ],
      ),
    ],
  )
  let schema = @axiom.Schema::compile(
    [vocab, policy_mod],
    options=@axiom.CompileOptions::default(),
  )
  let plan : @axiom.CompiledSchemaPlan = schema.plan()
  let get_plan = plan.find_interaction_plan("list_accounts").unwrap()
  assert_eq(get_plan.execution_mode, @axiom.ExecutionMode::ReadOnlyQuery)
  assert_eq(get_plan.isolation, @axiom.ExecutionIsolation::ReadOnly)
  assert_false(get_plan.persist_interaction_event)
  assert_true(schema.explain_plan().contains("list_accounts"))

  // 3. Runtime v2 types & hooks via @axiom: GetQueryOptions, ConcurrencyConflictKind,
  //    TimerScheduleRequest, PiiErasureMode, PiiErasureHook, ComputationTarget::Properties,
  //    ComputationOutput::RecordPatch, ComputationBindingBuilder
  let _qopts = @axiom.GetQueryOptions::new()
  let _ckind : @axiom.ConcurrencyConflictKind = @axiom.ConcurrencyConflictKind::StateCasMismatch
  let _treq = @axiom.TimerScheduleRequest::new(
    computation_id="c",
    trigger_key="k",
    record_name="Account",
    record_id="a1",
    due_at_ms=1000L,
  )
  let _ptarget = @axiom.ComputationTarget::Properties(record="Account", properties=[
    "state",
  ])
  let _pout = @axiom.ComputationOutput::RecordPatch(
    Map([("state", @axiom.SqlValue::Text("idle"))]),
  )

  let drv = @axiom.SqliteDriver::open_memory()
  let ctrl = @axiom.new_controller(schema, drv)
  let pii_spy : FacadePiiSpyHook = { calls: 0, }
  ctrl.register_pii_erasure_hook(pii_spy)
  ctrl.setup()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Account",
      Map([
        ("owner_id", @axiom.SqlValue::Text("u1")),
        ("balance", @axiom.SqlValue::Int(100L)),
        ("secret_token", @axiom.SqlValue::Text("TOP_SECRET")),
      ]),
    )
  let get_res = ctrl.dispatch(
    "list_accounts",
    @axiom.InteractionContext::new(),
    options=@axiom.DispatchOptions::new(query=Some(_qopts)),
  )
  assert_true(get_res.read_only)
  assert_eq(get_res.data.length(), 1)
  // `@secret` automatically redacted on ActionKind::Get response!
  assert_true(get_res.data[0].get("secret_token") is None)
  let _snap = @axiom.PiiErasureSnapshot::new(
    record_name="Account",
    is_relation=false,
    record_id="a1",
    record=@axiom.Record::new(),
    affected_columns=["secret_token"],
  )
  let _hook_ctx = @axiom.PiiErasureHookContext::new(
    subject_kind="User",
    subject_id="u1",
    mode=@axiom.PiiErasureMode::Erase,
    before_snapshots=[_snap],
    external_blobs=[],
  )
  let erased = ctrl.erase_subject("User", "u1", @axiom.PiiErasureMode::Erase)
  assert_eq(erased.hook_rows_erased, 1)
  assert_eq(pii_spy.calls, 1)
  @axiom.close_driver(drv)
}

///|
async test "top-level @axiom facade re-exports v2 physical-layer, pushdown, and compliance contracts" {
  // Storage v2 types, traits & helpers via @axiom
  let _policy : @axiom.UpdateOldRecordPolicy = @axiom.UpdateOldRecordPolicy::PlanDriven
  let _lock_mode : @axiom.RowLockMode = @axiom.RowLockMode::ForUpdate
  let _metric = @axiom.AggregateMetric::sum("total_balance", "balance")
  let _op : @axiom.AggregateOp = @axiom.AggregateOp::CountAll
  let _having : @axiom.HavingExp = @axiom.HavingExp::Gt(
    "total_balance",
    @axiom.SqlValue::Int(0L),
  )
  let _agg_req = @axiom.AggregateRequest::new(
    group_by=["owner_id"],
    metrics=[_metric],
    having=Some(_having),
  )
  let _order_expr : @axiom.OrderByExpr = @axiom.OrderByExpr::Distance(
    property="embedding",
    vector=[1.0, 0.0],
    metric=@axiom.DistanceMetric::Cosine,
  )
  let _order_by = @axiom.OrderBy::by_expr(_order_expr)
  let _page_req : @axiom.PageRequest = @axiom.PageRequest::Offset(
    limit=10,
    offset=0,
  )
  let blob_store = @axiom.InMemoryBlobStore::new()
  let blob_trait : &@axiom.ExternalBlobStore = blob_store
  let kept = @axiom.utf8_encode_string("facade-payload")
  blob_trait.put("axiom-blob://facade", kept)
  let desc : @axiom.ExternalBlobDescriptor = @axiom.ExternalBlobDescriptor::new(
    uri="axiom-blob://facade",
    sha256=@axiom.sha256_bytes_hex(kept),
    byte_length=kept.length(),
  )
  assert_eq(blob_trait.get(desc.uri), Some(kept))
  let _ : @axiom.ExternalBlobReport = @axiom.ExternalBlobReport::empty()
  assert_eq(@axiom.dispatch_idempotency_key_hash("k").length(), 64)
  assert_eq(
    @axiom.sanitize_secret_text("secret=TOP_SECRET", ["TOP_SECRET"]),
    "secret=" + @axiom.redacted_secret_placeholder,
  )

  // Runtime v2 telemetry, read replica, blob store & PII erasure contracts via @axiom
  let sink = @axiom.InMemoryTelemetrySink::new()
  let _sink_trait : &@axiom.TelemetrySink = sink
  let entity = @axiom.Entity::new(
    "FacadeWallet",
    properties=[
      @axiom.Property::string(
        "owner_id",
        sensitivity=@axiom.FieldSensitivity::Pii(
          subject_kind="User",
          subject_key_path="owner_id",
        ),
      ),
      @axiom.Property::decimal("balance", precision=18, scale=6),
      @axiom.Property::decimal("reserved", precision=18, scale=6),
    ],
    check_constraints=[
      @axiom.CheckConstraint::new(
        "avail_ge_zero",
        @axiom.ScalarExpr::Compare(
          op=@axiom.ScalarCompareOp::Gte,
          lhs=@axiom.ScalarExpr::Column("balance"),
          rhs=@axiom.ScalarExpr::Column("reserved"),
        ),
      ),
    ],
  )
  let schema = @axiom.Schema::new(entities=[entity])
  let primary = @axiom.SqliteDriver::open_memory()
  let primary_drv : &@axiom.DatabaseDriver = primary
  let replica = @axiom.SqliteDriver::open_memory()
  let lock_opt = primary_drv.try_acquire_advisory_lock(42L)
  assert_true(lock_opt is Some(_))
  let lock : &@axiom.AdvisoryLockHandle = lock_opt.unwrap()
  assert_true(lock.is_held())
  lock.release()
  assert_false(lock.is_held())

  let ctrl = @axiom.new_controller(
    schema,
    primary,
    read_replica_driver=Some(replica),
    telemetry_sink=Some(sink),
    blob_store=Some(blob_store),
  )
  ctrl.setup()
  let rec = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "FacadeWallet",
      Map([
        ("owner_id", @axiom.SqlValue::Text("u_facade")),
        (
          "balance",
          @axiom.SqlValue::Decimal(
            @axiom.DecimalValue::from_string("10.000000"),
          ),
        ),
        (
          "reserved",
          @axiom.SqlValue::Decimal(@axiom.DecimalValue::from_string("9.500000")),
        ),
      ]),
    )
  let wid = rec.id().unwrap()
  let cas_events : Array[@axiom.RecordMutationEvent] = []
  let cas_out : @axiom.CasUpdateOutcome = ctrl
    .storage(@kernel.Cap::mint())
    .compare_and_set_record(
      @kernel.Cap::mint(),
      primary,
      "FacadeWallet",
      wid,
      Map([
        (
          "balance",
          @axiom.SqlValue::Decimal(
            @axiom.DecimalValue::from_string("12.500000"),
          ),
        ),
      ]),
      cas_events,
      expected_state=Some(
        (
          "balance",
          @axiom.SqlValue::Decimal(
            @axiom.DecimalValue::from_string("10.000000"),
          ),
        ),
      ),
    )
  assert_true(cas_out is @axiom.CasUpdateOutcome::Applied(_))

  let page : @axiom.PageResult = ctrl.find_page(
    "FacadeWallet",
    page=_page_req,
    include_total=true,
  )
  assert_eq(page.items.length(), 1)
  assert_eq(page.total_count, Some(1L))
  let agg_rows : Array[@axiom.AggregateRow] = ctrl.aggregate(
    "FacadeWallet", _agg_req,
  )
  assert_eq(agg_rows.length(), 1)

  let report : @axiom.SubjectErasureReport = ctrl.erase_subject(
    "User",
    "u_facade",
    @axiom.PiiErasureMode::delete(),
  )
  assert_eq(report.fact_rows_erased, 1)
  let _rec_reports : Array[@axiom.SubjectErasureRecordReport] = report.records
  assert_eq(_rec_reports.length(), 1)
  @axiom.close_driver(replica)
  @axiom.close_driver(primary)
}

///|
async test "top-level ManagedRuntime factory, DistanceMetric alias, Property::bytes, and ScopedSequenceInitializer::new ergonomics" {
  // 1. Unified DistanceMetric aliases @core.VectorMetric with full type identity
  let vm : @axiom.VectorMetric = @axiom.DistanceMetric::Cosine
  let dm : @axiom.DistanceMetric = @axiom.VectorMetric::L2
  assert_eq(vm, @axiom.VectorMetric::Cosine)
  assert_eq(dm, @axiom.DistanceMetric::L2)

  // 2. Property::bytes and ScopedSequenceInitializer::new convenience constructors
  let bytes_prop = @axiom.Property::bytes("raw_chunk", nullable=true)
  assert_eq(
    bytes_prop.kind,
    @axiom.PropertyKind::Scalar(@axiom.ScalarType::Bytes),
  )
  let seq_init = @axiom.ScopedSequenceInitializer::new(
    record_name="ManagedJob",
    value_path="seq_num",
    scope_paths=[("tenant_id", "tenant_id")],
  )
  assert_eq(seq_init.record_name, "ManagedJob")
  assert_eq(seq_init.value_path, "seq_num")

  // 3. Minimal schema without managed ports leaves optional engines as None
  let plain_schema = @axiom.Schema::compile([
    @axiom.SchemaModule::new("plain_managed_mod", entities=[
      @axiom.Entity::new("PlainItem", properties=[
        @axiom.Property::string("label"),
        bytes_prop,
      ]),
    ]),
  ])
  let plain_db = @axiom.SqliteDriver::open_memory()
  let plain_rt = @axiom.new_managed_controller(plain_schema, plain_db)
  assert_true(plain_rt.outbox is None)
  assert_true(plain_rt.triggers is None)
  assert_true(plain_rt.external_processes is None)
  plain_rt.setup()
  let created = plain_rt.controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("PlainItem", Map([("label", @axiom.SqlValue::Text("hello"))]))
  assert_eq(plain_rt.count("PlainItem"), 1L)
  assert_eq(
    plain_rt
    .find_one(
      "PlainItem",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(created.id().unwrap())),
    )
    .unwrap()
    .get("label"),
    Some(@axiom.SqlValue::Text("hello")),
  )
  plain_rt.close()

  // 4. Full managed schema auto-wires OutboxEngine, ScheduledTriggerEngine, and ExternalProcessEngine
  let job = @axiom.Entity::new("ManagedJob", properties=[
    @axiom.Property::string("tenant_id"),
    @axiom.Property::string("status", nullable=true),
    @axiom.Property::int(
      "attempt_fence",
      default_value=Some(@axiom.DefaultValueSpec::literal(Json::number(0.0))),
    ),
    @axiom.Property::string("result_ref", nullable=true),
  ])
  let start_job = @axiom.Interaction::public(
    name="StartManagedJob",
    action=@axiom.Action::new(
      "startManagedJob",
      kind=@axiom.ActionKind::Custom("StartManagedJob"),
    ),
  )
  let rsm = @axiom.RecordStateMachineSpec::new(
    state_property="status",
    owned_properties=["result_ref"],
    states=[
      @axiom.StateNodeSpec::new("draft"),
      @axiom.StateNodeSpec::new("queued"),
      @axiom.StateNodeSpec::new("done"),
      @axiom.StateNodeSpec::new("expired"),
    ],
    initial_state="draft",
    transfers=[
      @axiom.RecordStateTransferSpec::new(
        current="draft",
        next="queued",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.job_id",
        trigger_mutation=@axiom.MutationEventKind::Create,
        trigger_match=Some(
          @axiom.BoolExp::atom(
            "interaction_name",
            @axiom.MatchOp::eq(Json::string("StartManagedJob")),
          ),
        ),
      ),
    ],
  )
  let ep = @axiom.ExternalProcessSpec::new(
    name="managed_job_proc",
    host_entity="ManagedJob",
    attempt_fence_property="attempt_fence",
    outbox_topic="managed.job.run",
    state_property=Some("status"),
    trigger_state=Some("queued"),
    timeout_ms=Some(5000L),
    on_completed=[
      @axiom.FieldPatchSpec::new(
        property="status",
        expr=@axiom.FieldPatchExpr::literal(Json::string("done")),
      ),
      @axiom.FieldPatchSpec::new(
        property="result_ref",
        expr=@axiom.FieldPatchExpr::OutcomePath("ref"),
      ),
    ],
    on_expired=[
      @axiom.FieldPatchSpec::new(
        property="status",
        expr=@axiom.FieldPatchExpr::literal(Json::string("expired")),
      ),
    ],
  )
  let full_schema = @axiom.Schema::compile([
    @axiom.SchemaModule::new(
      "full_managed_mod",
      entities=[job],
      interactions=[start_job],
      computation_bindings=[
        @axiom.ComputationBinding::new(
          id=Some("managed_job_rsm"),
          target=@axiom.BindingTarget::Properties(
            record="ManagedJob",
            properties=ReadOnlyArray::from_array(rsm.all_owned_properties()),
          ),
          spec=@axiom.ComputationSpec::RecordStateMachine(rsm),
        ),
      ],
      external_processes=[ep],
    ),
  ])
  let full_db = @axiom.SqliteDriver::open_memory()
  let clock = @axiom.ManualClock::new(initial_ms=1700000000000L)
  let rt = @axiom.new_managed_controller(full_schema, full_db, clock~)
  assert_true(rt.outbox is Some(_))
  assert_true(rt.triggers is Some(_))
  assert_true(rt.external_processes is Some(_))
  rt.controller.register_action("StartManagedJob", fn(_wctx, _ictx) { () })
  rt.setup()

  let j1 = rt.controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "ManagedJob",
      Map([("tenant_id", @axiom.SqlValue::Text("t1"))]),
    )
  let j2 = rt.controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "ManagedJob",
      Map([("tenant_id", @axiom.SqlValue::Text("t1"))]),
    )
  let _ = rt.dispatch(
    "StartManagedJob",
    @axiom.InteractionContext::new(
      payload=Map([("job_id", @axiom.SqlValue::Text(j1.id().unwrap()))]),
    ),
  )
  let _ = rt.dispatch(
    "StartManagedJob",
    @axiom.InteractionContext::new(
      payload=Map([("job_id", @axiom.SqlValue::Text(j2.id().unwrap()))]),
    ),
  )

  let outbox = rt.outbox.unwrap()
  let batch = outbox.claim_outbox_batch(
    full_db,
    "managed-worker",
    topic=Some("managed.job.run"),
    limit=10,
  )
  assert_eq(batch.length(), 2)
  for msg in batch {
    assert_true(outbox.ack_outbox(full_db, msg.id, "managed-worker"))
  }

  let settled = rt.settle_external_process(
    "managed_job_proc",
    j1.id().unwrap(),
    1L,
    @axiom.ExternalProcessOutcome::Completed(
      Map([("ref", Json::string("s3://bucket/j1"))]),
    ),
  )
  assert_true(settled is @axiom.SettleOutcome::Applied(..))

  clock.advance(6000L)
  let drained = rt.drain_due_triggers(
    now_ms=Some(@axiom.Clock::now_ms(clock)),
    limit=10,
  )
  assert_eq(drained.length(), 1)
  assert_eq(
    rt
    .find_one(
      "ManagedJob",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(j1.id().unwrap())),
    )
    .unwrap()
    .get("status"),
    Some(@axiom.SqlValue::Text("done")),
  )
  assert_eq(
    rt
    .find_one(
      "ManagedJob",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(j2.id().unwrap())),
    )
    .unwrap()
    .get("status"),
    Some(@axiom.SqlValue::Text("expired")),
  )
  rt.close()
}

///|
test "facade exposes FieldSensitivity::SecretPii, CompileOptions::strict, and Schema::is_data_based_derived_field" {
  let spii = @axiom.FieldSensitivity::SecretPii(
    subject_kind="FacadeUser",
    subject_key_path="id",
  )
  assert_true(spii.is_secret())
  assert_true(spii.is_pii())
  assert_eq(spii.pii_target(), Some(("FacadeUser", "id")))
  assert_true(@axiom.CompileOptions::strict().enforce_pii_subject_entities)
  assert_false(@axiom.CompileOptions::default().enforce_pii_subject_entities)
  let opts = @axiom.CompileOptions::new(enforce_pii_subject_entities=true)
  assert_true(opts.enforce_pii_subject_entities)
  let schema = @axiom.Schema::compile(
    [
      @axiom.SchemaModule::new("m_facade_spii", entities=[
        @axiom.Entity::new("FacadeUser", properties=[
          @axiom.Property::string("national_id", sensitivity=spii),
        ]),
      ]),
    ],
    options=@axiom.CompileOptions::strict(),
  )
  assert_false(schema.is_data_based_derived_field("FacadeUser", "national_id"))
  assert_eq(schema.data_based_derived_fields().length(), 0)
}

///|
test "facade exposes auto_create_host, enforce_explicit_rsm_cas_paths, and allow_implicit_cas_paths" {
  assert_true(@axiom.CompileOptions::strict().enforce_explicit_rsm_cas_paths)
  assert_false(@axiom.CompileOptions::default().enforce_explicit_rsm_cas_paths)
  let opts = @axiom.CompileOptions::new(enforce_explicit_rsm_cas_paths=true)
  assert_true(opts.enforce_explicit_rsm_cas_paths)

  let src = @axiom.Entity::new("FacadeAcSrc", properties=[
    @axiom.Property::string("code"),
  ])
  let host = @axiom.Entity::new(
    "FacadeAcHost",
    properties=[
      @axiom.Property::string("code"),
      @axiom.Property::int("cnt", nullable=true),
      @axiom.Property::string("status", nullable=true),
      @axiom.Property::int("ver", nullable=true),
    ],
    identity=Some(@axiom.EntityIdentity::new("uk_fac_ac", ["code"])),
  )
  let act = @axiom.Interaction::public(
    name="fac_step",
    action=@axiom.Action::new(
      "fac_step",
      kind=@axiom.ActionKind::Custom("custom"),
    ),
  )
  let rsm = @axiom.RecordStateMachineSpec::new(
    state_property="status",
    version_property=Some("ver"),
    states=[
      @axiom.StateNodeSpec::new("open"),
      @axiom.StateNodeSpec::new("closed"),
    ],
    initial_state="open",
    transfers=[
      @axiom.RecordStateTransferSpec::new(
        current="open",
        next="closed",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.id",
      ),
    ],
    allow_implicit_cas_paths=true,
  )
  assert_true(rsm.allow_implicit_cas_paths)

  let b_ac = @axiom.ComputationBinding::new(
    id=Some("fac_ac_cnt"),
    target=@axiom.BindingTarget::Property(record="FacadeAcHost", property="cnt"),
    spec=@axiom.ComputationSpec::Count(
      @axiom.CountSpec::new(record_name="FacadeAcSrc"),
    ),
    join_key=Some(
      @axiom.JoinKeySpec::equi_join([
        @axiom.KeyEquiJoinPair::new(
          host_property="code",
          source_property="code",
        ),
      ]),
    ),
    auto_create_host=true,
  )
  assert_true(b_ac.auto_create_host)

  let compiled = @axiom.Schema::compile(
    [
      @axiom.SchemaModule::new(
        "m_facade_auto_create_rsm",
        entities=[src, host],
        interactions=[act],
        computation_bindings=[
          b_ac,
          @axiom.ComputationBinding::new(
            id=Some("fac_rsm"),
            target=@axiom.BindingTarget::Properties(record="FacadeAcHost", properties=[
              "status", "ver",
            ]),
            spec=@axiom.ComputationSpec::RecordStateMachine(rsm),
          ),
        ],
      ),
    ],
    options=@axiom.CompileOptions::strict(),
  )
  assert_eq(compiled.resolved_bindings().length(), 2)
}

///|
priv struct FacadeContextAwarePiiHook {
  mut snapshot_count : Int32
  mut blob_count : Int32
  blob_uris : Array[String]
}

///|
impl @axiom.PiiErasureHook for FacadeContextAwarePiiHook with fn on_erase_subject(
  _self,
  _tx,
  _subject_kind,
  _subject_id,
  _mode,
) {
  0
}

///|
impl @axiom.PiiErasureHook for FacadeContextAwarePiiHook with fn on_erase_subject_with_context(
  self,
  _tx,
  ctx,
) {
  self.snapshot_count = self.snapshot_count + ctx.before_snapshots.length()
  self.blob_count = self.blob_count + ctx.external_blobs.length()
  for b in ctx.external_blobs {
    self.blob_uris.push(b.uri)
  }
  ctx.before_snapshots.length()
}

///|
async test "facade covers v2.1 public APIs across locking, batch writes, savepoint, PII context, outbox scrubbing, and index degradation" {
  // 1. Storage helpers & IndexSpec.skip_if_unsupported
  assert_true(
    @axiom.is_index_method_supported(
      @axiom.Dialect::Postgres,
      @axiom.IndexMethod::Hnsw(
        metric=@axiom.VectorMetric::Cosine,
        m=16,
        ef_construction=64,
      ),
    ),
  )
  assert_false(
    @axiom.is_index_method_supported(
      @axiom.Dialect::Sqlite,
      @axiom.IndexMethod::Gin,
    ),
  )

  let vec_type = @axiom.CustomPropertyTypeDesc::new(
    "facade_v21_vec",
    sqlite_type="TEXT",
    postgres_type="vector(3)",
  )
  let user_ent = @axiom.Entity::new("FacadeV21User", properties=[
    @axiom.Property::string("code"),
  ])
  let item_ent = @axiom.Entity::new(
    "FacadeV21Item",
    properties=[
      @axiom.Property::string("code"),
      @axiom.Property::string("owner_id"),
      @axiom.Property::string(
        "secret_gov_id",
        nullable=true,
        sensitivity=@axiom.FieldSensitivity::SecretPii(
          subject_kind="FacadeV21User",
          subject_key_path="owner_id",
        ),
      ),
      @axiom.Property::string(
        "pii_blob",
        nullable=true,
        sensitivity=@axiom.FieldSensitivity::Pii(
          subject_kind="FacadeV21User",
          subject_key_path="owner_id",
        ),
        storage_mode=@axiom.StorageMode::ExternalBlobRef(max_inline_bytes=8),
      ),
      @axiom.Property::custom("embedding", vec_type, nullable=true),
    ],
    identity=Some(@axiom.EntityIdentity::new("uk_fac_v21_item_code", ["code"])),
    indexes=[
      @axiom.IndexSpec::new(
        "idx_fac_v21_emb_skip",
        ["embedding"],
        index_method=@axiom.IndexMethod::Hnsw(
          metric=@axiom.VectorMetric::Cosine,
          m=16,
          ef_construction=64,
        ),
        skip_if_unsupported=true,
      ),
      @axiom.IndexSpec::new(
        "idx_fac_v21_emb_strict",
        ["embedding"],
        index_method=@axiom.IndexMethod::Gin,
      ),
    ],
  )
  let lock_and_batch = @axiom.Interaction::public(
    name="lockAndBatch",
    action=@axiom.Action::new(
      "lockAndBatch",
      kind=@axiom.ActionKind::Custom("lockAndBatch"),
    ),
    payload=Some(
      @axiom.Payload::new([
        @axiom.PayloadItem::new(
          "code",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::String),
          required=true,
        ),
      ]),
    ),
  )
  let outbox_spec = @axiom.OutboxSpec::new(
    name="ob_fac_v21_item",
    topic="facade.v21.item",
    source_record="FacadeV21Item",
    mutation_types=[@axiom.MutationEventKind::Create],
    payload_fields=["code"],
  )
  let schema = @axiom.Schema::compile(
    [
      @axiom.SchemaModule::new(
        "mod_fac_v21_a",
        entities=[user_ent, item_ent],
        interactions=[lock_and_batch],
        outboxes=[outbox_spec],
        custom_property_types=[vec_type],
      ),
      // Equivalent CustomPropertyTypeDesc across modules deduplicates cleanly
      @axiom.SchemaModule::new("mod_fac_v21_b", custom_property_types=[vec_type]),
    ],
    options=@axiom.CompileOptions::strict(),
  )
  assert_eq(schema.derived_fields().length(), 0)
  assert_false(schema.is_derived_field("FacadeV21Item", "code"))
  assert_eq(schema.data_based_derived_fields().length(), 0)
  assert_false(schema.is_data_based_derived_field("FacadeV21Item", "code"))

  // 2. MigrationManifest encodes non-Public sensitivity_json & skip_if_unsupported
  let manifest = @axiom.build_migration_manifest(schema)
  let item_manifest = manifest.entities
    .iter()
    .find_first(fn(e) { e.name == "FacadeV21Item" })
    .unwrap()
  let gov_prop = item_manifest.properties
    .iter()
    .find_first(fn(p) { p.name == "secret_gov_id" })
    .unwrap()
  assert_true(gov_prop.sensitivity_json is Some(_))
  let skip_idx_manifest = manifest.storage.managed_indexes
    .iter()
    .find_first(fn(i) { i.index_name == "idx_fac_v21_emb_skip" })
    .unwrap()
  assert_true(skip_idx_manifest.skip_if_unsupported)

  // 3. ERStorage::new / with_blob_store / setup(ignore_unsupported_index_methods=true),
  //    create_batch, create_batch_in_tx, ensure_record_by_key_in_tx, and should_skip_managed_index
  let st_drv = @axiom.SqliteDriver::open_memory()
  let st_blob = @axiom.InMemoryBlobStore::new()
  let st_direct = @axiom.ERStorage::new(
    schema,
    @axiom.Dialect::Sqlite,
    ignore_unsupported_index_methods=true,
  )
  assert_true(st_direct.ignore_unsupported_index_methods)
  let st_with_blob = @axiom.ERStorage::with_blob_store(
    schema,
    @axiom.Dialect::Sqlite,
    st_blob,
    ignore_unsupported_index_methods=false,
  )
  st_with_blob.setup(st_drv, ignore_unsupported_index_methods=true)
  let managed_idx_skip = @axiom.EntityToTableMap::from_schema(schema)
    .managed_indexes()
    .iter()
    .find_first(fn(m) { m.index_name == "idx_fac_v21_emb_skip" })
    .unwrap()
  assert_true(managed_idx_skip.skip_if_unsupported)
  assert_true(
    @axiom.should_skip_managed_index(
      @axiom.Dialect::Sqlite,
      managed_idx_skip,
      false,
    ),
  )
  let evs_direct : Array[@axiom.RecordMutationEvent] = []
  let direct_created = st_with_blob.create_batch(
    @kernel.Cap::mint(),
    st_drv,
    "FacadeV21Item",
    [
      Map([
        ("code", @axiom.SqlValue::Text("ST-1")),
        ("owner_id", @axiom.SqlValue::Text("u-st")),
      ]),
    ],
    evs_direct,
  )
  assert_eq(direct_created.length(), 1)
  let ensured_pair = @driver.with_transaction(
    @kernel.Cap::mint(),
    st_drv,
    isolation=@axiom.IsolationLevel::ReadCommitted,
    async fn(tx) {
      let evs_tx : Array[@axiom.RecordMutationEvent] = []
      let _ = st_with_blob.create_batch_in_tx(
        @kernel.Cap::mint(),
        tx,
        "FacadeV21Item",
        [
          Map([
            ("code", @axiom.SqlValue::Text("ST-2")),
            ("owner_id", @axiom.SqlValue::Text("u-st")),
          ]),
        ],
        evs_tx,
      )
      st_with_blob.ensure_record_by_key_in_tx(
        @kernel.Cap::mint(),
        tx,
        "FacadeV21Item",
        ["code"],
        Map([
          ("code", @axiom.SqlValue::Text("ST-2")),
          ("owner_id", @axiom.SqlValue::Text("u-st")),
        ]),
        evs_tx,
      )
    },
  )
  assert_false(ensured_pair.1)
  @axiom.close_driver(st_drv)

  // 4. ManagedRuntime::setup(ignore_unsupported_index_methods=true),
  //    MigrationEngine::new(ignore_unsupported_index_methods=true),
  //    ActionWriteContext locking / batch, BusinessTransactionScope locking / with_savepoint / dispatch,
  //    OutboxEngine::fail_outbox(secret_values~), and PiiErasureHook::on_erase_subject_with_context
  let drv = @axiom.SqliteDriver::open_memory()
  let blob_store = @axiom.InMemoryBlobStore::new()
  let rt = @axiom.new_managed_controller(
    schema,
    drv,
    config=@axiom.ControllerConfig::new(ignore_unsupported_index_methods=false),
    blob_store=Some(blob_store),
  )
  let mig = @axiom.MigrationEngine::new(ignore_unsupported_index_methods=true)
  let _ = mig.setup(
    rt.controller,
    options=@axiom.SetupMigrationOptions::install(),
  )

  // Also exercise ManagedRuntime::setup(ignore_unsupported_index_methods=true) on a fresh DB
  let drv2 = @axiom.SqliteDriver::open_memory()
  let rt2 = @axiom.new_managed_controller(schema, drv2)
  rt2.setup(ignore_unsupported_index_methods=true)
  let rt2_rows = rt2.controller
    .test_writer(@test_support.TestCap::mint())
    .create_facts_batch("FacadeV21Item", [
      Map([
        ("code", @axiom.SqlValue::Text("RT2-1")),
        ("owner_id", @axiom.SqlValue::Text("u-rt2")),
      ]),
    ])
  assert_eq(rt2_rows.length(), 1)
  rt2.close()

  let u1 = rt.controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("FacadeV21User", Map([("code", @axiom.SqlValue::Text("U1"))]))
  let u1_id = u1.id().unwrap()
  let seeded = rt.controller
    .test_writer(@test_support.TestCap::mint())
    .create_facts_batch("FacadeV21Item", [
      Map([
        ("code", @axiom.SqlValue::Text("IT-1")),
        ("owner_id", @axiom.SqlValue::Text(u1_id)),
        ("secret_gov_id", @axiom.SqlValue::Text("GOV-SECRET-9988")),
        (
          "pii_blob",
          @axiom.SqlValue::Text("external-pii-payload-exceeding-inline-limit"),
        ),
      ]),
    ])
  let it1_id = seeded[0].id().unwrap()

  // ActionWriteContext: find_one(for_update=true), find_records(lock_mode=...), lock_records, create_facts_batch
  rt.controller.register_action("lockAndBatch", async fn(wctx, ictx) {
    let found_one = wctx.find_one(
      "FacadeV21Item",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(it1_id)),
      for_update=true,
    )
    assert_true(found_one is Some(_))
    let found_many = wctx.find_records(
      "FacadeV21Item",
      match_exp=@axiom.MatchExp::Eq("owner_id", @axiom.SqlValue::Text(u1_id)),
      lock_mode=Some(@axiom.RowLockMode::ForUpdate),
    )
    assert_true(found_many.length() >= 1)
    let locked = wctx.lock_records(
      [
        @axiom.LockRecordTarget::new("FacadeV21Item", it1_id),
        @axiom.LockRecordTarget::new("FacadeV21User", u1_id),
      ],
      lock_mode=@axiom.RowLockMode::ForUpdate,
    )
    assert_eq(locked.length(), 2)
    let _ = wctx.create_facts_batch("FacadeV21Item", [
      Map([
        ("code", ictx.payload.get("code").unwrap()),
        ("owner_id", @axiom.SqlValue::Text(u1_id)),
      ]),
    ])
  })
  let _ = rt.dispatch(
    "lockAndBatch",
    @axiom.InteractionContext::new(
      payload=Map([("code", @axiom.SqlValue::Text("IT-ACT"))]),
    ),
  )

  // BusinessTransactionScope: find_one(for_update), find_records(lock_mode), lock_records, with_savepoint, dispatch
  let bt_out = rt.controller.run_in_business_transaction(
    @axiom.BusinessTransactionOptions::new(name="bt_facade_v21"),
    async fn(bt) {
      let one = bt.find_one(
        "FacadeV21Item",
        @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(it1_id)),
        for_update=true,
      )
      assert_true(one is Some(_))
      let many = bt.find_records(
        "FacadeV21Item",
        match_exp=@axiom.MatchExp::Eq("owner_id", @axiom.SqlValue::Text(u1_id)),
        lock_mode=Some(@axiom.RowLockMode::ForUpdate),
      )
      assert_true(many.length() >= 2)
      let locked = bt.lock_records(
        [
          @axiom.LockRecordTarget::new("FacadeV21Item", it1_id),
          @axiom.LockRecordTarget::new("FacadeV21User", u1_id),
        ],
        lock_mode=@axiom.RowLockMode::ForUpdate,
      )
      assert_eq(locked.length(), 2)
      bt.with_savepoint(async fn(sp) {
        let res = sp.dispatch(
          "lockAndBatch",
          @axiom.InteractionContext::new(
            payload=Map([("code", @axiom.SqlValue::Text("IT-BT"))]),
          ),
        )
        let rows = res.mutations.filter(fn(ev) {
          ev.record_name == "FacadeV21Item" &&
          ev.kind == @axiom.MutationEventKind::Create
        })
        rows.length()
      })
    },
  )
  assert_eq(bt_out.value, 1)

  // OutboxEngine::fail_outbox stores which error it was and not its text
  let ob = rt.outbox.unwrap()
  let claimed = ob.claim_outbox_batch(drv, "facade-worker", limit=1)
  assert_eq(claimed.length(), 1)
  let _ = ob.fail_outbox(
    drv,
    claimed[0].id,
    "facade-worker",
    Failure::Failure("upstream rejected GOV-SECRET-9988 token"),
  )
  let failed_entry = ob.find_entry(drv, claimed[0].id).unwrap()
  let last_err = failed_entry.last_error.unwrap()
  assert_false(last_err.contains("GOV-SECRET-9988"))
  assert_true(last_err.contains("ApplicationError"))

  // PiiErasureHook::on_erase_subject_with_context receives before_snapshots and external_blobs
  let ctx_spy : FacadeContextAwarePiiHook = {
    snapshot_count: 0,
    blob_count: 0,
    blob_uris: [],
  }
  rt.controller.register_pii_erasure_hook(ctx_spy)
  let report = rt.controller.erase_subject(
    "FacadeV21User",
    u1_id,
    @axiom.PiiErasureMode::Pseudonymize("anon"),
  )
  assert_true(report.fact_rows_pseudonymized >= 1)
  assert_true(ctx_spy.snapshot_count >= 1)
  assert_eq(ctx_spy.blob_count, 1)
  assert_eq(ctx_spy.blob_uris.length(), 1)
  let blob_trait : &@axiom.ExternalBlobStore = blob_store
  assert_true(blob_trait.get(ctx_spy.blob_uris[0]) is None)
  assert_eq(blob_store.len(), 0)
  rt.close()
}

///|
/// Top-level `@axiom` facade coverage for `TransferCasGuard` (`Inherit`,
/// `RequirePath`, and `HostSnapshot`), strict-mode compilation, runtime
/// per-transfer CAS resolution, and migration manifest determinism using ONLY
/// `@axiom.*` imports.
async test "top-level @axiom facade covers TransferCasGuard compilation, runtime CAS, and manifest" {
  // 1. Verify all TransferCasGuard variants are directly constructible and comparable via @axiom
  let g_inherit : @axiom.TransferCasGuard = @axiom.TransferCasGuard::Inherit
  let g_req : @axiom.TransferCasGuard = @axiom.TransferCasGuard::RequirePath(
    "payload.override_version",
  )
  let g_snap : @axiom.TransferCasGuard = @axiom.TransferCasGuard::HostSnapshot
  assert_eq(g_inherit, @axiom.TransferCasGuard::Inherit)
  assert_eq(
    g_req,
    @axiom.TransferCasGuard::RequirePath("payload.override_version"),
  )
  assert_eq(g_snap, @axiom.TransferCasGuard::HostSnapshot)
  assert_not_eq(g_inherit, g_snap)

  let entity = @axiom.Entity::new("FacadeCasDoc", properties=[
    @axiom.Property::string("status", nullable=true),
    @axiom.Property::int("version", nullable=true),
    @axiom.Property::int("fence"),
    @axiom.Property::string("summary", nullable=true),
  ])
  let inter_inherit = @axiom.Interaction::public(
    name="FacadeInheritStep",
    action=@axiom.Action::new(
      "FacadeInheritStep",
      kind=@axiom.ActionKind::Custom("custom"),
    ),
  )
  let inter_override = @axiom.Interaction::public(
    name="FacadeOverrideStep",
    action=@axiom.Action::new(
      "FacadeOverrideStep",
      kind=@axiom.ActionKind::Custom("custom"),
    ),
  )
  let inter_snapshot = @axiom.Interaction::public(
    name="FacadeSnapshotStep",
    action=@axiom.Action::new(
      "FacadeSnapshotStep",
      kind=@axiom.ActionKind::Custom("custom"),
    ),
  )

  // 2. Invalid RequirePath fails Schema::compile via @axiom
  let bad_rsm = @axiom.RecordStateMachineSpec::new(
    state_property="status",
    version_property=Some("version"),
    expected_version_path=Some("payload.expected_version"),
    states=[
      @axiom.StateNodeSpec::new("open"),
      @axiom.StateNodeSpec::new("closed"),
    ],
    initial_state="open",
    transfers=[
      @axiom.RecordStateTransferSpec::new(
        current="open",
        next="closed",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.doc_id",
        version_guard=@axiom.TransferCasGuard::RequirePath(""),
      ),
    ],
  )
  let mut saw_invalid_guard_err = false
  try {
    let _ = @axiom.Schema::compile([
      @axiom.SchemaModule::new(
        "facade_cas_bad",
        entities=[entity],
        external_processes=[
          @axiom.ExternalProcessSpec::new(
            name="facade_cas_attempt",
            host_entity="FacadeCasDoc",
            attempt_fence_property="fence",
            outbox_topic="facade_cas_attempt",
          ),
        ],
        interactions=[inter_inherit],
        computation_bindings=[
          @axiom.ComputationBinding::new(
            id=Some("rsm_bad"),
            target=@axiom.BindingTarget::Properties(
              record="FacadeCasDoc",
              properties=ReadOnlyArray::from_array(
                bad_rsm.all_owned_properties(),
              ),
            ),
            spec=@axiom.ComputationSpec::RecordStateMachine(bad_rsm),
          ),
        ],
      ),
    ])
  } catch {
    @axiom.SchemaError::InvalidComputation(_) => saw_invalid_guard_err = true
    _ => ()
  }
  assert_true(saw_invalid_guard_err)

  // 3. Strict compilation succeeds when parent paths are omitted but every transfer declares explicit guards
  let strict_explicit_rsm = @axiom.RecordStateMachineSpec::new(
    state_property="status",
    version_property=Some("version"),
    fence_property=Some("fence"),
    states=[
      @axiom.StateNodeSpec::new("open"),
      @axiom.StateNodeSpec::new("closed"),
    ],
    initial_state="open",
    transfers=[
      @axiom.RecordStateTransferSpec::new(
        current="open",
        next="closed",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.doc_id",
        version_guard=@axiom.TransferCasGuard::RequirePath("payload.ver"),
        fence_guard=@axiom.TransferCasGuard::HostSnapshot,
      ),
    ],
  )
  let strict_schema = @axiom.Schema::compile(
    [
      @axiom.SchemaModule::new(
        "facade_cas_strict",
        entities=[entity],
        external_processes=[
          @axiom.ExternalProcessSpec::new(
            name="facade_cas_attempt",
            host_entity="FacadeCasDoc",
            attempt_fence_property="fence",
            outbox_topic="facade_cas_attempt",
          ),
        ],
        interactions=[inter_inherit],
        computation_bindings=[
          @axiom.ComputationBinding::new(
            id=Some("rsm_strict"),
            target=@axiom.BindingTarget::Properties(
              record="FacadeCasDoc",
              properties=ReadOnlyArray::from_array(
                strict_explicit_rsm.all_owned_properties(),
              ),
            ),
            spec=@axiom.ComputationSpec::RecordStateMachine(strict_explicit_rsm),
          ),
        ],
      ),
    ],
    options=@axiom.CompileOptions::strict(),
  )
  assert_eq(strict_schema.entities.length(), 1)

  // 4. Runtime verification covering Inherit, RequirePath, and HostSnapshot guards on one RSM
  let rsm = @axiom.RecordStateMachineSpec::new(
    state_property="status",
    owned_properties=["summary"],
    version_property=Some("version"),
    expected_version_path=Some("payload.expected_version"),
    fence_property=Some("fence"),
    expected_fence_path=Some("payload.expected_fence"),
    states=[
      @axiom.StateNodeSpec::new("draft"),
      @axiom.StateNodeSpec::new("review"),
      @axiom.StateNodeSpec::new("published"),
      @axiom.StateNodeSpec::new("archived"),
    ],
    initial_state="draft",
    transfers=[
      // Inherit parent version path; exempt fence via HostSnapshot
      @axiom.RecordStateTransferSpec::new(
        current="draft",
        next="review",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.doc_id",
        trigger_match=Some(
          @axiom.BoolExp::atom(
            "interaction_name",
            @axiom.MatchOp::eq(Json::string("FacadeInheritStep")),
          ),
        ),
        patch_fields=[
          @axiom.FieldPatchSpec::new(
            property="summary",
            expr=@axiom.FieldPatchExpr::literal(Json::string("in-review")),
          ),
        ],
        version_guard=@axiom.TransferCasGuard::Inherit,
        fence_guard=@axiom.TransferCasGuard::HostSnapshot,
      ),
      // Override both version and fence paths via RequirePath
      @axiom.RecordStateTransferSpec::new(
        current="review",
        next="published",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.doc_id",
        trigger_match=Some(
          @axiom.BoolExp::atom(
            "interaction_name",
            @axiom.MatchOp::eq(Json::string("FacadeOverrideStep")),
          ),
        ),
        patch_fields=[
          @axiom.FieldPatchSpec::new(
            property="summary",
            expr=@axiom.FieldPatchExpr::literal(Json::string("live")),
          ),
        ],
        version_guard=@axiom.TransferCasGuard::RequirePath(
          "payload.override_version",
        ),
        fence_guard=@axiom.TransferCasGuard::RequirePath(
          "payload.override_fence",
        ),
      ),
      // Exempt both version and fence via HostSnapshot
      @axiom.RecordStateTransferSpec::new(
        current="published",
        next="archived",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.doc_id",
        trigger_match=Some(
          @axiom.BoolExp::atom(
            "interaction_name",
            @axiom.MatchOp::eq(Json::string("FacadeSnapshotStep")),
          ),
        ),
        patch_fields=[
          @axiom.FieldPatchSpec::new(
            property="summary",
            expr=@axiom.FieldPatchExpr::literal(Json::string("done")),
          ),
        ],
        version_guard=@axiom.TransferCasGuard::HostSnapshot,
        fence_guard=@axiom.TransferCasGuard::HostSnapshot,
      ),
    ],
  )
  let schema = @axiom.Schema::compile(
    [
      @axiom.SchemaModule::new(
        "facade_cas_runtime",
        entities=[entity],
        external_processes=[
          @axiom.ExternalProcessSpec::new(
            name="facade_cas_attempt",
            host_entity="FacadeCasDoc",
            attempt_fence_property="fence",
            outbox_topic="facade_cas_attempt",
          ),
        ],
        interactions=[inter_inherit, inter_override, inter_snapshot],
        computation_bindings=[
          @axiom.ComputationBinding::new(
            id=Some("rsm_facade_cas"),
            target=@axiom.BindingTarget::Properties(
              record="FacadeCasDoc",
              properties=ReadOnlyArray::from_array(rsm.all_owned_properties()),
            ),
            spec=@axiom.ComputationSpec::RecordStateMachine(rsm),
          ),
        ],
      ),
    ],
    options=@axiom.CompileOptions::strict(),
  )

  // Verify manifest hash deterministically reflects non-default guards vs all-Inherit
  let default_guards_rsm = @axiom.RecordStateMachineSpec::new(
    state_property="status",
    owned_properties=["summary"],
    version_property=Some("version"),
    expected_version_path=Some("payload.expected_version"),
    fence_property=Some("fence"),
    expected_fence_path=Some("payload.expected_fence"),
    states=[
      @axiom.StateNodeSpec::new("draft"),
      @axiom.StateNodeSpec::new("review"),
      @axiom.StateNodeSpec::new("published"),
      @axiom.StateNodeSpec::new("archived"),
    ],
    initial_state="draft",
    transfers=[
      @axiom.RecordStateTransferSpec::new(
        current="draft",
        next="review",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.doc_id",
        trigger_match=Some(
          @axiom.BoolExp::atom(
            "interaction_name",
            @axiom.MatchOp::eq(Json::string("FacadeInheritStep")),
          ),
        ),
        patch_fields=[
          @axiom.FieldPatchSpec::new(
            property="summary",
            expr=@axiom.FieldPatchExpr::literal(Json::string("in-review")),
          ),
        ],
      ),
      @axiom.RecordStateTransferSpec::new(
        current="review",
        next="published",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.doc_id",
        trigger_match=Some(
          @axiom.BoolExp::atom(
            "interaction_name",
            @axiom.MatchOp::eq(Json::string("FacadeOverrideStep")),
          ),
        ),
        patch_fields=[
          @axiom.FieldPatchSpec::new(
            property="summary",
            expr=@axiom.FieldPatchExpr::literal(Json::string("live")),
          ),
        ],
      ),
      @axiom.RecordStateTransferSpec::new(
        current="published",
        next="archived",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.doc_id",
        trigger_match=Some(
          @axiom.BoolExp::atom(
            "interaction_name",
            @axiom.MatchOp::eq(Json::string("FacadeSnapshotStep")),
          ),
        ),
        patch_fields=[
          @axiom.FieldPatchSpec::new(
            property="summary",
            expr=@axiom.FieldPatchExpr::literal(Json::string("done")),
          ),
        ],
      ),
    ],
  )
  let default_schema = @axiom.Schema::compile([
    @axiom.SchemaModule::new(
      "facade_cas_runtime",
      entities=[entity],
      external_processes=[
        @axiom.ExternalProcessSpec::new(
          name="facade_cas_attempt",
          host_entity="FacadeCasDoc",
          attempt_fence_property="fence",
          outbox_topic="facade_cas_attempt",
        ),
      ],
      interactions=[inter_inherit, inter_override, inter_snapshot],
      computation_bindings=[
        @axiom.ComputationBinding::new(
          id=Some("rsm_facade_cas"),
          target=@axiom.BindingTarget::Properties(
            record="FacadeCasDoc",
            properties=ReadOnlyArray::from_array(
              default_guards_rsm.all_owned_properties(),
            ),
          ),
          spec=@axiom.ComputationSpec::RecordStateMachine(default_guards_rsm),
        ),
      ],
    ),
  ])
  let m_guarded = @axiom.build_migration_manifest(schema)
  let m_default = @axiom.build_migration_manifest(default_schema)
  assert_not_eq(m_guarded.model_hash, m_default.model_hash)

  let drv = @axiom.SqliteDriver::open_memory()
  let rt = @axiom.new_managed_controller(schema, drv)
  rt.setup()
  rt.controller.register_action("FacadeInheritStep", fn(_w, _i) { () })
  rt.controller.register_action("FacadeOverrideStep", fn(_w, _i) { () })
  rt.controller.register_action("FacadeSnapshotStep", fn(_w, _i) { () })

  let created = rt.controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("FacadeCasDoc", {})
  let doc_id = created.id().unwrap()
  assert_eq(created.get("status"), Some(@axiom.SqlValue::Text("draft")))
  assert_eq(created.get("version"), Some(@axiom.SqlValue::Int(0L)))

  // Inherit version guard fails closed when expected_version is omitted
  let mut saw_ver_conflict = false
  try {
    let _ = rt.dispatch(
      "FacadeInheritStep",
      @axiom.InteractionContext::new(
        payload=Map([("doc_id", @axiom.SqlValue::Text(doc_id))]),
      ),
    )
  } catch {
    @axiom.RuntimeError::ConcurrencyConflict(
      kind=@axiom.ConcurrencyConflictKind::VersionConflict,
      ..
    ) => saw_ver_conflict = true
    _ => ()
  }
  assert_true(saw_ver_conflict)

  // Inherit version + HostSnapshot fence succeeds with expected_version=0 and no fence
  let _ = rt.dispatch(
    "FacadeInheritStep",
    @axiom.InteractionContext::new(
      payload=Map([
        ("doc_id", @axiom.SqlValue::Text(doc_id)),
        ("expected_version", @axiom.SqlValue::Int(0L)),
      ]),
    ),
  )
  let after_review = rt
    .find_one(
      "FacadeCasDoc",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(doc_id)),
    )
    .unwrap()
  assert_eq(after_review.get("status"), Some(@axiom.SqlValue::Text("review")))
  assert_eq(after_review.get("version"), Some(@axiom.SqlValue::Int(1L)))

  // RequirePath fence mismatch raises FenceLost when override_version matches
  let mut saw_fence_lost = false
  try {
    let _ = rt.dispatch(
      "FacadeOverrideStep",
      @axiom.InteractionContext::new(
        payload=Map([
          ("doc_id", @axiom.SqlValue::Text(doc_id)),
          ("override_version", @axiom.SqlValue::Int(1L)),
          ("override_fence", @axiom.SqlValue::Int(99L)),
        ]),
      ),
    )
  } catch {
    @axiom.RuntimeError::ConcurrencyConflict(
      kind=@axiom.ConcurrencyConflictKind::FenceLost,
      ..
    ) => saw_fence_lost = true
    _ => ()
  }
  assert_true(saw_fence_lost)

  // Matching RequirePath overrides transition review -> published (version 1 -> 2)
  let _ = rt.dispatch(
    "FacadeOverrideStep",
    @axiom.InteractionContext::new(
      payload=Map([
        ("doc_id", @axiom.SqlValue::Text(doc_id)),
        ("override_version", @axiom.SqlValue::Int(1L)),
        ("override_fence", @axiom.SqlValue::Int(1L)),
      ]),
    ),
  )
  let after_pub = rt
    .find_one(
      "FacadeCasDoc",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(doc_id)),
    )
    .unwrap()
  assert_eq(after_pub.get("status"), Some(@axiom.SqlValue::Text("published")))
  assert_eq(after_pub.get("version"), Some(@axiom.SqlValue::Int(2L)))

  // Dual HostSnapshot transitions published -> archived without external tokens (version 2 -> 3)
  let _ = rt.dispatch(
    "FacadeSnapshotStep",
    @axiom.InteractionContext::new(
      payload=Map([("doc_id", @axiom.SqlValue::Text(doc_id))]),
    ),
  )
  let after_arch = rt
    .find_one(
      "FacadeCasDoc",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(doc_id)),
    )
    .unwrap()
  assert_eq(after_arch.get("status"), Some(@axiom.SqlValue::Text("archived")))
  assert_eq(after_arch.get("version"), Some(@axiom.SqlValue::Int(3L)))
  assert_eq(after_arch.get("summary"), Some(@axiom.SqlValue::Text("done")))
  rt.close()
}

///|
async test "top-level @axiom facade exposes RecordGuardSpec, Condition::record_guard, and DispatchResult final snapshot views" {
  // Construct `RecordGuardSpec` directly through `@axiom` facade and verify
  // `Condition::record_guard` + `DispatchResult::latest_record` / `final_records`.
  let direct_guard : @axiom.RecordGuardSpec = @axiom.RecordGuardSpec::new(
    record_name="VaultDoc",
    id_path="payload.doc_id",
    not_found_code=Some("DOC_NOT_FOUND"),
    owner_field=Some("owner_id"),
    forbidden_code=Some("DOC_FORBIDDEN"),
  )
  assert_eq(direct_guard.record_name, "VaultDoc")
  assert_eq(direct_guard.owner_field, Some("owner_id"))

  let vault_doc = @axiom.Entity::new("VaultDoc", properties=[
    @axiom.Property::string("owner_id"),
    @axiom.Property::string("title"),
    @axiom.Property::string(
      "status",
      default_value=Some(
        @axiom.DefaultValueSpec::literal(Json::string("draft")),
      ),
    ),
  ])

  let create_inter = @axiom.Interaction::public(
    name="CreateVaultDoc",
    action=@axiom.Action::new("CreateVaultDoc", kind=@axiom.ActionKind::Create),
    payload=Some(
      @axiom.Payload::new([
        @axiom.PayloadItem::new(
          "title",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::String),
        ),
      ]),
    ),
  )

  let rename_guard_cond = @axiom.Condition::record_guard(
    name="vault_doc_owner_guard",
    record_name="VaultDoc",
    id_path="payload.doc_id",
    not_found_code=Some("DOC_NOT_FOUND"),
    owner_field=Some("owner_id"),
    forbidden_code=Some("DOC_FORBIDDEN"),
  )
  assert_eq(rename_guard_cond.record_guard, Some(direct_guard))

  let rename_inter = @axiom.Interaction::new(
    name="RenameVaultDoc",
    action=@axiom.Action::new("RenameVaultDoc", kind=@axiom.ActionKind::Update),
    payload=Some(
      @axiom.Payload::new([
        @axiom.PayloadItem::new(
          "doc_id",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::String),
        ),
        @axiom.PayloadItem::new(
          "title",
          @axiom.PayloadItemType::Scalar(@axiom.ScalarType::String),
        ),
      ]),
    ),
    conditions=Some(@axiom.Conditions::single(rename_guard_cond)),
    visibility=@axiom.InteractionVisibility::Protected,
  )

  let schema = @axiom.Schema::compile([
    @axiom.SchemaModule::new(
      "facade_v212_guard_and_latest_mod",
      entities=[vault_doc],
      interactions=[create_inter, rename_inter],
    ),
  ])

  let drv = @axiom.SqliteDriver::open_memory()
  let rt = @axiom.new_managed_controller(schema, drv)
  rt.setup()
  rt.controller.register_action("CreateVaultDoc", async fn(wctx, ictx) {
    let uid = ictx.user_id.unwrap_or("anon")
    let title = ictx.payload.get("title").unwrap().as_text().unwrap()
    let created = wctx.create_fact(
      "VaultDoc",
      Map([
        ("owner_id", @axiom.SqlValue::Text(uid)),
        ("title", @axiom.SqlValue::Text(title)),
      ]),
    )
    let _ = wctx.update_fact(
      "VaultDoc",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(created.id().unwrap())),
      Map([("status", @axiom.SqlValue::Text("ready"))]),
    )
  })
  rt.controller.register_action("RenameVaultDoc", async fn(wctx, ictx) {
    let doc_id = ictx.payload.get("doc_id").unwrap().as_text().unwrap()
    let title = ictx.payload.get("title").unwrap().as_text().unwrap()
    let _ = wctx.update_fact(
      "VaultDoc",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(doc_id)),
      Map([("title", @axiom.SqlValue::Text(title))]),
    )
  })

  // Create + Update in one transaction: `latest_record` and `final_records` see converged state
  let create_res = rt.dispatch(
    "CreateVaultDoc",
    @axiom.InteractionContext::new(
      user_id=Some("user_alice"),
      payload=Map([("title", @axiom.SqlValue::Text("Spec v1"))]),
    ),
  )
  let converged = create_res.latest_record("VaultDoc").unwrap()
  let doc_id = converged.id().unwrap()
  assert_eq(converged.get("title"), Some(@axiom.SqlValue::Text("Spec v1")))
  assert_eq(converged.get("status"), Some(@axiom.SqlValue::Text("ready")))
  assert_eq(create_res.final_records("VaultDoc"), [converged])

  // Missing row -> 404 DOC_NOT_FOUND
  let mut saw_404 = false
  try {
    let _ = rt.dispatch(
      "RenameVaultDoc",
      @axiom.InteractionContext::new(
        user_id=Some("user_alice"),
        payload=Map([
          ("doc_id", @axiom.SqlValue::Text("missing_doc")),
          ("title", @axiom.SqlValue::Text("Nope")),
        ]),
      ),
    )
  } catch {
    @axiom.RuntimeError::AdmissionDenied(
      code=Some("DOC_NOT_FOUND"),
      status_hint=Some(404),
      ..
    ) => saw_404 = true
    _ => ()
  }
  assert_true(saw_404)

  // Non-owner -> 403 DOC_FORBIDDEN
  let mut saw_403 = false
  try {
    let _ = rt.dispatch(
      "RenameVaultDoc",
      @axiom.InteractionContext::new(
        user_id=Some("user_bob"),
        payload=Map([
          ("doc_id", @axiom.SqlValue::Text(doc_id)),
          ("title", @axiom.SqlValue::Text("Hijack")),
        ]),
      ),
    )
  } catch {
    @axiom.RuntimeError::AdmissionDenied(
      code=Some("DOC_FORBIDDEN"),
      status_hint=Some(403),
      ..
    ) => saw_403 = true
    _ => ()
  }
  assert_true(saw_403)

  // Owner -> succeeds and `latest_record` reflects updated title
  let rename_res = rt.dispatch(
    "RenameVaultDoc",
    @axiom.InteractionContext::new(
      user_id=Some("user_alice"),
      payload=Map([
        ("doc_id", @axiom.SqlValue::Text(doc_id)),
        ("title", @axiom.SqlValue::Text("Spec v2")),
      ]),
    ),
  )
  let renamed = rename_res.latest_record("VaultDoc", record_id=doc_id).unwrap()
  assert_eq(renamed.get("title"), Some(@axiom.SqlValue::Text("Spec v2")))
  rt.close()
}
