// Native Perceus zero-cycle memory stability stress test (`D-06`, `REQ-06`).
//
// Exercises full create-run-destroy lifecycle of all core Axiom subsystems
// (`Schema`, `SqliteDriver::open_memory()`, `Controller`, `ActivityManager` +
// `ActivityCall`, `AsyncComputationEngine`, `MigrationEngine`) strictly through
// the top-level `@axiom` facade and emits `AXIOM_Q08_PERCEUS:iters=<N>,dispatches=<D>`
// for external `/usr/bin/time -l` multi-window RSS curve verification.

///|
fn parse_perceus_iters() -> Int32 {
  match @axiom.get_env("AXIOM_PERCEUS_ITERS") {
    None => 200
    Some(raw) => {
      let mut acc = 0
      let mut valid = raw.length() > 0
      for c in raw {
        if c >= '0' && c <= '9' {
          acc = acc * 10 + (c.to_int() - '0'.to_int())
        } else {
          valid = false
          break
        }
      }
      if valid && acc > 0 {
        acc
      } else {
        200
      }
    }
  }
}

///|
async fn run_perceus_lifecycle_iteration(iter : Int32) -> Int32 {
  let mut dispatches = 0

  // 1. Build Activity workflow (with ActivityGroup + Gateway + Transfer) and compile ActivityCall
  let submit_inter = @axiom.Interaction::new(
    name="submit",
    action=@axiom.Action::new(
      "submit",
      kind=@axiom.ActionKind::Custom("submit"),
    ),
  )
  let check_inter = @axiom.Interaction::new(
    name="check_a",
    action=@axiom.Action::new(
      "check_a",
      kind=@axiom.ActionKind::Custom("check_a"),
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
  let check_group = @axiom.ActivityGroup::every("checks", [
    @axiom.Activity::new("branch_a", interactions=[check_inter]),
  ])
  let split_gw = @axiom.Gateway::exclusive_split("gate")
  let join_gw = @axiom.Gateway::exclusive_join("done")
  let workflow = @axiom.Activity::new(
    "StressFlow",
    interactions=[submit_inter, approve_inter, reject_inter],
    groups=[check_group],
    gateways=[split_gw, join_gw],
    transfers=[
      @axiom.Transfer::new("t1", source="submit", target="checks"),
      @axiom.Transfer::new("t2", source="checks", target="gate"),
      @axiom.Transfer::conditional(
        "t3_ok",
        source="gate",
        target="approve",
        predicate=@axiom.BoolExp::atom(
          "approved",
          @axiom.MatchOp::Eq(Json::boolean(true)),
        ),
      ),
      @axiom.Transfer::default_branch("t3_no", source="gate", target="reject"),
      @axiom.Transfer::new("t4_ok", source="approve", target="done"),
      @axiom.Transfer::new("t4_no", source="reject", target="done"),
    ],
  )
  let compiled_call = @axiom.ActivityCall::compile(workflow)
  let submit_node = compiled_call.find_interaction_node("submit").unwrap()
  assert_true(compiled_call.is_start_node(submit_node.id))

  let activity_mgr = @axiom.ActivityManager::new([workflow])

  // 2. Build declarative Schema with Entity.identity, incremental Count/Summation,
  //    StateMachine, AsyncConfig custom property, Relation, and RealDictionary
  let customer = @axiom.Entity::new(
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
    identity=Some(@axiom.EntityIdentity::new("cust_code", ["code"])),
  )

  let order_sm = @axiom.StateMachineSpec::new(
    states=[
      @axiom.StateNodeSpec::new("open"),
      @axiom.StateNodeSpec::new("closed"),
    ],
    initial_state="open",
    transfers=[
      @axiom.StateTransferSpec::new(
        current="open",
        next="closed",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.order_id",
        trigger_mutation=@axiom.MutationEventKind::Create,
        trigger_match=Some(
          @axiom.BoolExp::atom(
            "interaction_name",
            @axiom.MatchOp::Eq(Json::string("closeOrder")),
          ),
        ),
      ),
    ],
  )

  let order = @axiom.Entity::new("Order", properties=[
    @axiom.Property::string("order_no"),
    @axiom.Property::int("amount"),
    @axiom.Property::string(
      "status",
      computation=Some(@axiom.ComputationSpec::StateMachine(order_sm)),
    ),
    @axiom.Property::string(
      "score_badge",
      nullable=true,
      computation=Some(
        @axiom.ComputationSpec::Custom({
          name: "async_score_badge",
          data_deps: [],
          event_deps: [],
          attribute_query: ["amount"],
          use_last_value: false,
          async_config: Some(@axiom.AsyncConfig::new()),
          config: None,
        }),
      ),
    ),
  ])

  let customer_orders = @axiom.Relation::new(
    name=Some("CustomerOrders"),
    source="Customer",
    source_property="orders",
    target="Order",
    target_property="customer",
    cardinality=@axiom.Cardinality::OneToMany,
  )

  let create_order = @axiom.Interaction::new(
    name="createOrder",
    action=@axiom.Action::new("createOrder", kind=@axiom.ActionKind::Create),
  )
  let close_order = @axiom.Interaction::new(
    name="closeOrder",
    action=@axiom.Action::new(
      "closeOrder",
      kind=@axiom.ActionKind::Custom("closeOrder"),
    ),
  )

  let total_orders_dict = @axiom.RealDictionary::new(
    "total_orders",
    @axiom.ScalarType::Int,
    computation=Some(
      @axiom.ComputationSpec::Count(@axiom.CountSpec::new(record_name="Order")),
    ),
  )

  let schema = activity_mgr.build_schema(
    entities=[customer, order],
    relations=[customer_orders],
    dictionaries=[total_orders_dict],
    interactions=[create_order, close_order],
  )

  // 3. Instantiate SqliteDriver, Controller, AsyncComputationEngine, MigrationEngine
  let db = @axiom.SqliteDriver::open_memory()
  let clock = @axiom.ManualClock::new(
    initial_ms=1700000000000L + iter.to_int64() * 1000L,
  )
  let registry = @axiom.builtin_computation_registry(schema)
  let ctrl = @axiom.Controller::new(
    schema,
    db,
    clock~,
    registry~,
    config=@axiom.ControllerConfig::default(),
  )
  activity_mgr.bind_controller(ctrl)

  let async_engine = @axiom.AsyncComputationEngine::new()
  async_engine.register(
    @axiom.AsyncComputationDef::new(
      "property:Order.score_badge",
      @axiom.ComputationTarget::Property(entity="Order", property="score_badge"),
      data_dep_sources=["Order"],
      compute=fn(_ctx, host_id) {
        match host_id {
          Some(oid) =>
            @axiom.AsyncComputeOutcome::Async(
              args=Json::object(Map([("order_id", Json::string(oid))])),
              freshness_key=None,
            )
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
  async_engine.attach(ctrl)

  ctrl.register_action("createOrder", async fn(wctx, ictx) {
    let cid = ictx.payload.get("customer_id").unwrap().as_text().unwrap()
    let ono = ictx.payload.get("order_no").unwrap().as_text().unwrap()
    let amt = ictx.payload.get("amount").unwrap().as_int().unwrap()
    let ord = wctx.create_fact(
      "Order",
      Map([
        ("order_no", @axiom.SqlValue::Text(ono)),
        ("amount", @axiom.SqlValue::Int(amt)),
      ]),
    )
    let _ = wctx.create_relation("CustomerOrders", cid, ord.id().unwrap())
  })
  ctrl.register_action("closeOrder", fn(_wctx, _ictx) { () })
  activity_mgr.register_step_action("StressFlow", "submit", fn(
    _wctx,
    _ictx,
    _aid,
  ) {
    ()
  })
  activity_mgr.register_step_action("StressFlow", "check_a", fn(
    _wctx,
    _ictx,
    _aid,
  ) {
    ()
  })
  activity_mgr.register_step_action("StressFlow", "approve", fn(
    _wctx,
    _ictx,
    _aid,
  ) {
    ()
  })
  activity_mgr.register_step_action("StressFlow", "reject", fn(
    _wctx,
    _ictx,
    _aid,
  ) {
    ()
  })

  // 4. Install schema & manifest via MigrationEngine
  let migration_engine = @axiom.MigrationEngine::new()
  let setup_outcome = migration_engine.setup(
    ctrl,
    options=@axiom.SetupMigrationOptions::install(),
  )
  assert_true(setup_outcome.installed)

  // 5. Execute >= 2 transactional domain dispatches
  let cust = ctrl.create_fact(
    "Customer",
    Map([("code", @axiom.SqlValue::Text("C-\{iter}"))]),
  )
  let cust_id = cust.id().unwrap()

  let create_res = ctrl.dispatch(
    "createOrder",
    @axiom.InteractionContext::new(
      payload=Map([
        ("customer_id", @axiom.SqlValue::Text(cust_id)),
        ("order_no", @axiom.SqlValue::Text("O-\{iter}")),
        ("amount", @axiom.SqlValue::Int(150L)),
      ]),
    ),
  )
  dispatches += 1

  let mut order_id = ""
  for m in create_res.mutations {
    if m.record_name == "Order" {
      order_id = m.record_id
      break
    }
  }
  assert_true(order_id.length() > 0)

  let _ = ctrl.dispatch(
    "closeOrder",
    @axiom.InteractionContext::new(
      payload=Map([("order_id", @axiom.SqlValue::Text(order_id))]),
    ),
  )
  dispatches += 1

  // 6. Advance Activity workflow to completion
  let act_start = activity_mgr.dispatch(
    ctrl,
    "StressFlow",
    "submit",
    @axiom.InteractionContext::new(),
  )
  dispatches += 1
  let mut act_id = ""
  for m in act_start.mutations {
    if m.record_name == @axiom.activity_entity_name {
      act_id = m.record_id
      break
    }
  }
  assert_true(act_id.length() > 0)

  let _ = activity_mgr.dispatch(
    ctrl,
    "StressFlow",
    "check_a",
    @axiom.InteractionContext::new(
      payload=Map([("approved", @axiom.SqlValue::Bool(true))]),
    ),
    activity_id=Some(act_id),
  )
  dispatches += 1

  let _ = activity_mgr.dispatch(
    ctrl,
    "StressFlow",
    "approve",
    @axiom.InteractionContext::new(),
    activity_id=Some(act_id),
  )
  dispatches += 1

  let (act_state, _act_ver) = activity_mgr.get_state(ctrl, "StressFlow", act_id)
  assert_true(act_state.is_completed())

  // 7. Deliver & clean up async computation task
  let tasks = async_engine.list_tasks(db, "property:Order.score_badge")
  assert_eq(tasks.length(), 1)
  let updated = async_engine.complete_task_as_worker(
    db,
    "property:Order.score_badge",
    tasks[0].id,
    Json::string("A+"),
  )
  assert_eq(updated, 1L)
  let outcome = async_engine.handle_async_return(
    ctrl,
    "property:Order.score_badge",
    tasks[0].id,
  )
  assert_eq(outcome, @axiom.AsyncReturnOutcome::Applied)
  let cleaned = async_engine.cleanup_async_tasks(ctrl, statuses=[
    @axiom.AsyncTaskStatus::Applied,
  ])
  assert_eq(cleaned[0].removed, 1L)

  // 8. Spot-check converged state and manifest, then explicitly close SQLite handle
  let ord_rec = ctrl
    .find_one(
      "Order",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(order_id)),
    )
    .unwrap()
  assert_eq(ord_rec.get("status"), Some(@axiom.SqlValue::Text("closed")))
  assert_eq(ord_rec.get("score_badge"), Some(@axiom.SqlValue::Text("A+")))
  let cust_rec = ctrl
    .find_one(
      "Customer",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(cust_id)),
    )
    .unwrap()
  assert_eq(cust_rec.get("order_count"), Some(@axiom.SqlValue::Int(1L)))
  assert_eq(cust_rec.get("total_amount"), Some(@axiom.SqlValue::Float(150.0)))
  assert_eq(
    ctrl.get_global_value("total_orders"),
    Some(@axiom.SqlValue::Int(1L)),
  )
  assert_true(@axiom.load_migration_manifest(db) is Some(_))

  @axiom.close_driver(db)
  dispatches
}

///|
async test "[Q08-C3-P1] native Perceus high-frequency lifecycle stress without cycle leaks" {
  let iters = parse_perceus_iters()
  let mut total_dispatches = 0
  for i = 0; i < iters; i = i + 1 {
    total_dispatches += run_perceus_lifecycle_iteration(i)
  }
  assert_true(total_dispatches >= iters * 2)
  println("AXIOM_Q08_PERCEUS:iters=\{iters},dispatches=\{total_dispatches}")
}
