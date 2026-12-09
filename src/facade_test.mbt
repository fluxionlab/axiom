///|
/// `[Q08-C1-F1]` Top-level `@axiom` facade blackbox test covering all 8 subpackages
/// (`core`, `driver`, `storage`, `runtime`, `computations`, `activity`,
/// `async_computations`, `migration`) using ONLY `@axiom.*` imports.
async test "[Q08-C1-F1] top-level @axiom facade exercises all 8 subpackages end-to-end" {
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

  // 2. Activity workflow definition & compiled graph node disambiguation (activity)
  let submit_inter = @axiom.Interaction::new(
    name="submit",
    action=@axiom.Action::new(
      "submit",
      kind=@axiom.ActionKind::Custom("submit"),
    ),
  )
  let review_a = @axiom.Interaction::new(
    name="review_a",
    action=@axiom.Action::new(
      "review_a",
      kind=@axiom.ActionKind::Custom("review_a"),
    ),
  )
  let review_b = @axiom.Interaction::new(
    name="review_b",
    action=@axiom.Action::new(
      "review_b",
      kind=@axiom.ActionKind::Custom("review_b"),
    ),
  )
  let approve_inter = @axiom.Interaction::new(
    name="approve",
    action=@axiom.Action::new(
      "approve",
      kind=@axiom.ActionKind::Custom("approve"),
    ),
  )
  let reject_inter = @axiom.Interaction::new(
    name="reject",
    action=@axiom.Action::new(
      "reject",
      kind=@axiom.ActionKind::Custom("reject"),
    ),
  )

  let review_group = @axiom.ActivityGroup::every("reviews", [
    @axiom.Activity::new("branch_a", interactions=[review_a]),
    @axiom.Activity::new("branch_b", interactions=[review_b]),
  ])
  let decision_gw = @axiom.Gateway::exclusive_split("decision")
  let decision_join = @axiom.Gateway::exclusive_join("decision_join")
  let approval_flow = @axiom.Activity::new(
    "ApprovalFlow",
    interactions=[submit_inter, approve_inter, reject_inter],
    groups=[review_group],
    gateways=[decision_gw, decision_join],
    transfers=[
      @axiom.Transfer::new("t_submit", source="submit", target="reviews"),
      @axiom.Transfer::new("t_reviewed", source="reviews", target="decision"),
      @axiom.Transfer::conditional(
        "t_approve",
        source="decision",
        target="approve",
        predicate=@axiom.BoolExp::atom(
          "approved",
          @axiom.MatchOp::Eq(Json::boolean(true)),
        ),
      ),
      @axiom.Transfer::default_branch(
        "t_reject",
        source="decision",
        target="reject",
      ),
      @axiom.Transfer::new(
        "t_approve_join",
        source="approve",
        target="decision_join",
      ),
      @axiom.Transfer::new(
        "t_reject_join",
        source="reject",
        target="decision_join",
      ),
    ],
  )
  let compiled_call = @axiom.ActivityCall::compile(approval_flow)
  let submit_node = compiled_call.find_interaction_node("submit").unwrap()
  let activity_node_id : @axiom.ActivityNodeId = submit_node.id
  assert_true(compiled_call.is_start_node(activity_node_id))

  let activity_mgr = @axiom.ActivityManager::new([approval_flow])

  // 3. Domain schema with entities, relation, unique/identity, computations,
  //    dictionary, and interaction merged with ActivityManager (core + activity)
  let customer_entity = @axiom.Entity::new(
    "Customer",
    properties=[
      @axiom.Property::string("code"),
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
            @axiom.MatchOp::Eq(Json::string("approveOrder")),
          ),
        ),
      ),
    ],
  )

  let order_entity_v1 = @axiom.Entity::new(
    "Order",
    properties=[
      @axiom.Property::string("order_no"),
      @axiom.Property::int("amount"),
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

  let customer_orders_rel = @axiom.Relation::new(
    name=Some("CustomerOrders"),
    source="Customer",
    source_property="orders",
    target="Order",
    target_property="customer",
    cardinality=@axiom.Cardinality::OneToMany,
  )

  let create_order_inter = @axiom.Interaction::new(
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

  let approve_order_inter = @axiom.Interaction::new(
    name="approveOrder",
    action=@axiom.Action::new(
      "approveOrder",
      kind=@axiom.ActionKind::Custom("approveOrder"),
    ),
  )

  let gmv_dict = @axiom.RealDictionary::new(
    "global_order_count",
    @axiom.ScalarType::Int,
    computation=Some(
      @axiom.ComputationSpec::Count(@axiom.CountSpec::new(record_name="Order")),
    ),
  )

  let schema_v1 = activity_mgr.build_schema(
    entities=[customer_entity, order_entity_v1],
    relations=[customer_orders_rel],
    dictionaries=[gmv_dict],
    interactions=[create_order_inter, approve_order_inter],
  )

  // 4. SQLite driver, Controller, ManualClock, Computations, AsyncEngine, MigrationEngine
  let sqlite = @axiom.SqliteDriver::open_memory()
  let clock = @axiom.ManualClock::new(initial_ms=1700000000000L)
  let trace_book = @axiom.ExecutionTraceBook::new()
  let callbacks = @axiom.ComputationCallbacks::new()
  let registry = @axiom.builtin_computation_registry(
    schema_v1,
    tracer=Some(trace_book),
    callbacks=Some(callbacks),
  )
  let ctrl_v1 = @axiom.Controller::new(
    schema_v1,
    sqlite,
    clock~,
    registry~,
    config=@axiom.ControllerConfig::default(),
  )
  activity_mgr.bind_controller(ctrl_v1)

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

  // Inspect ComputationSourceMap & disambiguated ComputationNodeId (runtime)
  let source_map = ctrl_v1.build_source_map()
  assert_true(source_map.node_count() >= 4)
  let first_comp_node_id : @axiom.ComputationNodeId = source_map.nodes[0].node_id
  assert_eq(first_comp_node_id.index, 0)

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
        ("amount", @axiom.SqlValue::Int(amt)),
      ]),
    )
    let _ = wctx.create_relation("CustomerOrders", cid, ord.id().unwrap())
  })
  ctrl_v1.register_action("approveOrder", fn(_wctx, _ictx) { () })

  let post_commit_events : Array[String] = []
  ctrl_v1.register_post_commit("createOrder", fn(pctx) {
    post_commit_events.push(pctx.event_id)
    Some(Json::string("notified"))
  })

  // Register activity step actions
  activity_mgr.register_step_action("ApprovalFlow", "submit", fn(
    _wctx,
    _ictx,
    _aid,
  ) {
    ()
  })
  activity_mgr.register_step_action("ApprovalFlow", "review_a", fn(
    _wctx,
    _ictx,
    _aid,
  ) {
    ()
  })
  activity_mgr.register_step_action("ApprovalFlow", "review_b", fn(
    _wctx,
    _ictx,
    _aid,
  ) {
    ()
  })
  activity_mgr.register_step_action("ApprovalFlow", "approve", fn(
    _wctx,
    _ictx,
    _aid,
  ) {
    ()
  })
  activity_mgr.register_step_action("ApprovalFlow", "reject", fn(
    _wctx,
    _ictx,
    _aid,
  ) {
    ()
  })

  // Install V1 schema with MigrationEngine (migration + runtime)
  let migration_engine = @axiom.MigrationEngine::new()
  let setup_outcome = migration_engine.setup(
    ctrl_v1,
    options=@axiom.SetupMigrationOptions::install(),
  )
  assert_true(setup_outcome.installed)
  assert_true(@axiom.load_migration_manifest(sqlite) is Some(_))

  // 5. Exercise Entity.identity idempotency & storage query/modifier/atomic (storage)
  let cust1 = ctrl_v1.create_fact(
    "Customer",
    Map([("code", @axiom.SqlValue::Text("ACME"))]),
  )
  let cust1_dup = ctrl_v1.create_fact(
    "Customer",
    Map([("code", @axiom.SqlValue::Text("ACME"))]),
  )
  assert_eq(cust1.id(), cust1_dup.id())
  let cust_id = cust1.id().unwrap()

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

  // Verify incremental Count, Summation, and global RealDictionary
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
    ctrl_v1.get_global_value("global_order_count"),
    Some(@axiom.SqlValue::Int(2L)),
  )

  // Verify storage Modifier + OrderBy + bool_exp_to_match_exp
  let filter_match = @axiom.bool_exp_to_match_exp(
    @axiom.BoolExp::atom("amount", @axiom.MatchOp::Gte(Json::number(200.0))),
  )
  let sorted_orders = ctrl_v1.storage.find(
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

  // 6. Exercise Activity workflow end-to-end (activity)
  let act_start = activity_mgr.dispatch(
    ctrl_v1,
    "ApprovalFlow",
    "submit",
    @axiom.InteractionContext::new(),
  )
  let act_id = act_start.mutations
    .iter()
    .filter(fn(m) { m.record_name == @axiom.activity_entity_name })
    .head()
    .unwrap().record_id

  // Out-of-order step fails with typed ActivityStateError
  let mut saw_not_avail = false
  try {
    let _ = activity_mgr.dispatch(
      ctrl_v1,
      "ApprovalFlow",
      "approve",
      @axiom.InteractionContext::new(),
      activity_id=Some(act_id),
    )
  } catch {
    err =>
      match @axiom.classify_runtime_error(err) {
        Some(@axiom.ActivityStateError::InteractionNotAvailable(..)) =>
          saw_not_avail = true
        _ => ()
      }
  }
  assert_true(saw_not_avail)

  let _ = activity_mgr.dispatch(
    ctrl_v1,
    "ApprovalFlow",
    "review_a",
    @axiom.InteractionContext::new(),
    activity_id=Some(act_id),
  )
  let _ = activity_mgr.dispatch(
    ctrl_v1,
    "ApprovalFlow",
    "review_b",
    @axiom.InteractionContext::new(
      payload=Map([("approved", @axiom.SqlValue::Bool(true))]),
    ),
    activity_id=Some(act_id),
  )
  let _ = activity_mgr.dispatch(
    ctrl_v1,
    "ApprovalFlow",
    "approve",
    @axiom.InteractionContext::new(),
    activity_id=Some(act_id),
  )
  let (final_act_state, final_ver) = activity_mgr.get_state(
    ctrl_v1, "ApprovalFlow", act_id,
  )
  assert_true(final_act_state.is_completed())
  assert_true(final_ver >= 4L)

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
    assert_eq(outcome, @axiom.AsyncReturnOutcome::Applied)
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

  // 8. Exercise online V1 -> V2 Schema Migration with default backfill (migration)
  let order_entity_v2 = @axiom.Entity::new(
    "Order",
    properties=[
      @axiom.Property::string("order_no"),
      @axiom.Property::int("amount"),
      @axiom.Property::string(
        "currency",
        default_value=Some(
          @axiom.DefaultValueSpec::Literal(Json::string("USD")),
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
  let schema_v2 = activity_mgr.build_schema(
    entities=[customer_entity, order_entity_v2],
    relations=[customer_orders_rel],
    dictionaries=[gmv_dict],
    interactions=[create_order_inter, approve_order_inter],
  )
  let ctrl_v2 = @axiom.Controller::new(
    schema_v2,
    sqlite,
    clock~,
    registry=@axiom.builtin_computation_registry(schema_v2),
  )
  async_engine.attach(ctrl_v2)

  let diff = migration_engine.generate_migration_diff(ctrl_v2)
  let approved = @axiom.approve_migration_diff(diff, [])
  let plan = migration_engine.migrate(
    ctrl_v2,
    options=@axiom.MigrationOptions::new(approved_diff=Some(approved)),
  )
  assert_eq(plan.fact_property_backfills.length(), 1)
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
    let _ = ctrl_v2.storage.find(sqlite, "NonExistentEntity")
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
async test "M-03.2: @axiom root facade re-exports complete v2 Open Schema, CompiledSchemaPlan, and runtime contracts" {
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
          @axiom.MatchOp::Eq(Json::string("list_accounts")),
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
                    @axiom.MatchOp::Eq(Json::string("kick_sync")),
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
            expr=@axiom.FieldPatchExpr::Literal(Json::string("done")),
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
  let ctrl = @axiom.Controller::new(schema, drv)
  let pii_spy : FacadePiiSpyHook = { calls: 0, }
  ctrl.register_pii_erasure_hook(pii_spy)
  ctrl.setup()
  let _ = ctrl.create_fact(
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
  let erased = @axiom.with_transaction(
    drv,
    isolation=@axiom.IsolationLevel::ReadCommitted,
    async fn(tx) {
      ctrl.notify_pii_erasure_hooks_in_tx(
        tx,
        "User",
        "u1",
        @axiom.PiiErasureMode::Erase,
      )
    },
  )
  assert_eq(erased, 1)
  assert_eq(pii_spy.calls, 1)
  @axiom.close_driver(drv)
}

///|
async test "M-04.1: top-level @axiom facade re-exports v2 physical-layer, pushdown, and compliance contracts" {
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
  let desc : @axiom.ExternalBlobDescriptor = blob_trait.put(
    @axiom.utf8_encode_string("facade-payload"),
  )
  assert_eq(desc.byte_length, 14)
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

  let ctrl = @axiom.Controller::new(
    schema,
    primary,
    read_replica_driver=Some(replica),
    telemetry_sink=Some(sink),
    blob_store=Some(blob_store),
  )
  ctrl.setup()
  let rec = ctrl.create_fact(
    "FacadeWallet",
    Map([
      ("owner_id", @axiom.SqlValue::Text("u_facade")),
      (
        "balance",
        @axiom.SqlValue::Decimal(@axiom.DecimalValue::from_string("10.000000")),
      ),
      (
        "reserved",
        @axiom.SqlValue::Decimal(@axiom.DecimalValue::from_string("9.500000")),
      ),
    ]),
  )
  let wid = rec.id().unwrap()
  let cas_events : Array[@axiom.RecordMutationEvent] = []
  let cas_out : @axiom.CasUpdateOutcome = ctrl.storage.compare_and_set_record(
    primary,
    "FacadeWallet",
    wid,
    Map([
      (
        "balance",
        @axiom.SqlValue::Decimal(@axiom.DecimalValue::from_string("12.500000")),
      ),
    ]),
    cas_events,
    expected_state=Some(
      (
        "balance",
        @axiom.SqlValue::Decimal(@axiom.DecimalValue::from_string("10.000000")),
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
