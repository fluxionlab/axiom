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
