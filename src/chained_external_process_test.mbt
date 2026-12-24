// Dual-database integration tests for bounded-depth same-transaction chained
// `ExternalProcess` and `ScheduledTrigger` propagation with cycle protection.

///|
async fn run_chained_external_process_in_same_tx_suite(
  driver : &@axiom.DatabaseDriver,
) -> Unit {
  let stage_a = @axiom.Entity::new("StageAJob", properties=[
    @axiom.Property::string("stage_b_id"),
    @axiom.Property::string("status", nullable=true),
    @axiom.Property::int(
      "attempt_fence",
      default_value=Some(@axiom.DefaultValueSpec::literal(Json::number(0.0))),
    ),
  ])
  let stage_b = @axiom.Entity::new("StageBJob", properties=[
    @axiom.Property::string("stage_c_id"),
    @axiom.Property::string("status", nullable=true),
    @axiom.Property::int(
      "attempt_fence",
      default_value=Some(@axiom.DefaultValueSpec::literal(Json::number(0.0))),
    ),
  ])
  let stage_c = @axiom.Entity::new("StageCJob", properties=[
    @axiom.Property::string("status", nullable=true),
    @axiom.Property::int(
      "attempt_fence",
      default_value=Some(@axiom.DefaultValueSpec::literal(Json::number(0.0))),
    ),
  ])
  let scheduled_job = @axiom.Entity::new("ScheduledKickJob", properties=[
    @axiom.Property::string("status", nullable=true),
    @axiom.Property::timestamp("kick_at_ms", nullable=true),
    @axiom.Property::int(
      "attempt_fence",
      default_value=Some(@axiom.DefaultValueSpec::literal(Json::number(0.0))),
    ),
  ])

  let start_stage_a = @axiom.Interaction::public(
    name="StartStageA",
    action=@axiom.Action::new(
      "startStageA",
      kind=@axiom.ActionKind::Custom("StartStageA"),
    ),
  )

  let rsm_a = @axiom.RecordStateMachineSpec::new(
    state_property="status",
    states=[
      @axiom.StateNodeSpec::new("draft"),
      @axiom.StateNodeSpec::new("queued"),
      @axiom.StateNodeSpec::new("done"),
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
            @axiom.MatchOp::eq(Json::string("StartStageA")),
          ),
        ),
      ),
    ],
  )
  let rsm_b = @axiom.RecordStateMachineSpec::new(
    state_property="status",
    states=[
      @axiom.StateNodeSpec::new("waiting"),
      @axiom.StateNodeSpec::new("queued"),
      @axiom.StateNodeSpec::new("done"),
    ],
    initial_state="waiting",
    transfers=[
      @axiom.RecordStateTransferSpec::new(
        current="waiting",
        next="queued",
        trigger_record="StageAJob",
        target_id_path="stage_b_id",
        trigger_mutation=@axiom.MutationEventKind::Update,
        trigger_match=Some(
          @axiom.BoolExp::atom(
            "status",
            @axiom.MatchOp::eq(Json::string("done")),
          ),
        ),
      ),
    ],
  )
  let rsm_c = @axiom.RecordStateMachineSpec::new(
    state_property="status",
    states=[
      @axiom.StateNodeSpec::new("waiting"),
      @axiom.StateNodeSpec::new("queued"),
      @axiom.StateNodeSpec::new("done"),
    ],
    initial_state="waiting",
    transfers=[
      @axiom.RecordStateTransferSpec::new(
        current="waiting",
        next="queued",
        trigger_record="StageBJob",
        target_id_path="stage_c_id",
        trigger_mutation=@axiom.MutationEventKind::Update,
        trigger_match=Some(
          @axiom.BoolExp::atom(
            "attempt_fence",
            @axiom.MatchOp::gte(Json::number(1.0)),
          ),
        ),
      ),
    ],
  )
  let rsm_kick = @axiom.RecordStateMachineSpec::new(
    state_property="status",
    states=[
      @axiom.StateNodeSpec::new("pending"),
      @axiom.StateNodeSpec::new("queued"),
      @axiom.StateNodeSpec::new("done"),
    ],
    initial_state="pending",
    transfers=[],
  )
  let ep_a = @axiom.ExternalProcessSpec::new(
    name="proc_stage_a",
    host_entity="StageAJob",
    attempt_fence_property="attempt_fence",
    outbox_topic="chain.stage_a",
    state_property=Some("status"),
    trigger_state=Some("queued"),
    timeout_ms=Some(10000L),
    on_completed=[
      @axiom.FieldPatchSpec::new(
        property="status",
        expr=@axiom.FieldPatchExpr::literal(Json::string("done")),
      ),
    ],
  )
  let ep_b = @axiom.ExternalProcessSpec::new(
    name="proc_stage_b",
    host_entity="StageBJob",
    attempt_fence_property="attempt_fence",
    outbox_topic="chain.stage_b",
    state_property=Some("status"),
    trigger_state=Some("queued"),
    timeout_ms=Some(10000L),
    on_completed=[
      @axiom.FieldPatchSpec::new(
        property="status",
        expr=@axiom.FieldPatchExpr::literal(Json::string("done")),
      ),
    ],
  )
  let ep_c = @axiom.ExternalProcessSpec::new(
    name="proc_stage_c",
    host_entity="StageCJob",
    attempt_fence_property="attempt_fence",
    outbox_topic="chain.stage_c",
    state_property=Some("status"),
    trigger_state=Some("queued"),
    timeout_ms=Some(10000L),
    on_completed=[
      @axiom.FieldPatchSpec::new(
        property="status",
        expr=@axiom.FieldPatchExpr::literal(Json::string("done")),
      ),
    ],
  )
  let ep_kick = @axiom.ExternalProcessSpec::new(
    name="proc_scheduled_kick",
    host_entity="ScheduledKickJob",
    attempt_fence_property="attempt_fence",
    outbox_topic="chain.scheduled_kick",
    state_property=Some("status"),
    trigger_state=Some("queued"),
    timeout_ms=Some(10000L),
    on_completed=[
      @axiom.FieldPatchSpec::new(
        property="status",
        expr=@axiom.FieldPatchExpr::literal(Json::string("done")),
      ),
    ],
  )
  let kick_trigger = @axiom.ScheduledTriggerSpec::new(
    name="kick_delayed_job",
    host_entity="ScheduledKickJob",
    due_at_property="kick_at_ms",
    match_exp=Some(
      @axiom.BoolExp::atom(
        "status",
        @axiom.MatchOp::eq(Json::string("pending")),
      ),
    ),
    on_due_patches=[
      @axiom.FieldPatchSpec::new(
        property="status",
        expr=@axiom.FieldPatchExpr::literal(Json::string("queued")),
      ),
    ],
  )

  let schema = @axiom.Schema::compile([
    @axiom.SchemaModule::new(
      "chained_ep_mod",
      entities=[stage_a, stage_b, stage_c, scheduled_job],
      interactions=[start_stage_a],
      computation_bindings=[
        @axiom.ComputationBinding::new(
          id=Some("rsm_stage_a"),
          target=@axiom.BindingTarget::Properties(
            record="StageAJob",
            properties=ReadOnlyArray::from_array(rsm_a.all_owned_properties()),
          ),
          spec=@axiom.ComputationSpec::RecordStateMachine(rsm_a),
        ),
        @axiom.ComputationBinding::new(
          id=Some("rsm_stage_b"),
          target=@axiom.BindingTarget::Properties(
            record="StageBJob",
            properties=ReadOnlyArray::from_array(rsm_b.all_owned_properties()),
          ),
          spec=@axiom.ComputationSpec::RecordStateMachine(rsm_b),
        ),
        @axiom.ComputationBinding::new(
          id=Some("rsm_stage_c"),
          target=@axiom.BindingTarget::Properties(
            record="StageCJob",
            properties=ReadOnlyArray::from_array(rsm_c.all_owned_properties()),
          ),
          spec=@axiom.ComputationSpec::RecordStateMachine(rsm_c),
        ),
        @axiom.ComputationBinding::new(
          id=Some("rsm_scheduled_kick"),
          target=@axiom.BindingTarget::Properties(
            record="ScheduledKickJob",
            properties=ReadOnlyArray::from_array(
              rsm_kick.all_owned_properties(),
            ),
          ),
          spec=@axiom.ComputationSpec::RecordStateMachine(rsm_kick),
        ),
      ],
      external_processes=[ep_a, ep_b, ep_c, ep_kick],
      scheduled_triggers=[kick_trigger],
    ),
  ])

  let clock = @axiom.ManualClock::new(initial_ms=1700000000000L)
  let rt = @axiom.new_managed_controller(schema, driver, clock~)
  let outbox_engine = rt.outbox.unwrap()
  let trig_engine = rt.triggers.unwrap()
  rt.controller.register_action("StartStageA", fn(_wctx, _ictx) { () })
  rt.setup()

  let rec_c = rt.controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("StageCJob", Map([]))
  let cid = rec_c.id().unwrap()
  let rec_b = rt.controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("StageBJob", Map([("stage_c_id", @axiom.SqlValue::Text(cid))]))
  let bid = rec_b.id().unwrap()
  let rec_a = rt.controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("StageAJob", Map([("stage_b_id", @axiom.SqlValue::Text(bid))]))
  let aid = rec_a.id().unwrap()
  let _ = rt.dispatch(
    "StartStageA",
    @axiom.InteractionContext::new(
      payload=Map([("job_id", @axiom.SqlValue::Text(aid))]),
    ),
  )
  assert_eq(
    rt
    .find_one(
      "StageAJob",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(aid)),
    )
    .unwrap()
    .get("attempt_fence"),
    Some(@axiom.SqlValue::Int(1L)),
  )

  // Single settle_external_process on StageAJob chains StageBJob (wave 1) -> StageCJob (wave 2)
  // atomically inside the same transaction, staging both outbox entries and attempt timeouts.
  let settled = rt.settle_external_process(
    "proc_stage_a",
    aid,
    1L,
    @axiom.ExternalProcessOutcome::Completed(Map([])),
  )
  assert_true(settled is @axiom.SettleOutcome::Applied(..))

  let b_after = rt
    .find_one(
      "StageBJob",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(bid)),
    )
    .unwrap()
  assert_eq(b_after.get("status"), Some(@axiom.SqlValue::Text("queued")))
  assert_eq(b_after.get("attempt_fence"), Some(@axiom.SqlValue::Int(1L)))
  let c_after = rt
    .find_one(
      "StageCJob",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(cid)),
    )
    .unwrap()
  assert_eq(c_after.get("status"), Some(@axiom.SqlValue::Text("queued")))
  assert_eq(c_after.get("attempt_fence"), Some(@axiom.SqlValue::Int(1L)))

  let b_msgs = outbox_engine.claim_outbox_batch(
    driver,
    "chain-worker",
    topic=Some("chain.stage_b"),
    limit=10,
  )
  assert_eq(b_msgs.length(), 1)
  assert_eq(b_msgs[0].record_id, bid)
  let c_msgs = outbox_engine.claim_outbox_batch(
    driver,
    "chain-worker",
    topic=Some("chain.stage_c"),
    limit=10,
  )
  assert_eq(c_msgs.length(), 1)
  assert_eq(c_msgs[0].record_id, cid)

  assert_eq(
    trig_engine
    .find_trigger_by_key(driver, "extproc:proc_stage_b:" + bid + ":1")
    .unwrap().status,
    @axiom.ScheduledTriggerStatus::Pending,
  )
  assert_eq(
    trig_engine
    .find_trigger_by_key(driver, "extproc:proc_stage_c:" + cid + ":1")
    .unwrap().status,
    @axiom.ScheduledTriggerStatus::Pending,
  )

  // ScheduledTrigger on_due_patches transitioning ScheduledKickJob -> queued chains into proc_scheduled_kick
  let kick_rec = rt.controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "ScheduledKickJob",
      Map([("kick_at_ms", @axiom.SqlValue::Int(1700000005000L))]),
    )
  let kid = kick_rec.id().unwrap()
  clock.advance(6000L)
  let drained = rt.drain_due_triggers(
    now_ms=Some(@axiom.Clock::now_ms(clock)),
    limit=10,
    lease_owner="chain-timer",
  )
  assert_eq(drained.length(), 1)
  assert_true(drained[0] is @axiom.DrainTriggerOutcome::Fired(..))
  let kick_after = rt
    .find_one(
      "ScheduledKickJob",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(kid)),
    )
    .unwrap()
  assert_eq(kick_after.get("status"), Some(@axiom.SqlValue::Text("queued")))
  assert_eq(kick_after.get("attempt_fence"), Some(@axiom.SqlValue::Int(1L)))
  let kick_msgs = outbox_engine.claim_outbox_batch(
    driver,
    "chain-worker",
    topic=Some("chain.scheduled_kick"),
    limit=10,
  )
  assert_eq(kick_msgs.length(), 1)
  assert_eq(kick_msgs[0].record_id, kid)
}

///|
async test "chained_external_process_in_same_tx: settle_external_process and drain_due_triggers chain multi-hop ExternalProcesses atomically on SQLite and real PostgreSQL" {
  let sqlite_drv = @axiom.SqliteDriver::open_memory()
  let sqlite_ref : &@axiom.DatabaseDriver = sqlite_drv
  run_chained_external_process_in_same_tx_suite(sqlite_ref)
  @axiom.close_driver(sqlite_ref)

  @axiom.with_isolated_pg_db("chained_ep_same_tx", async fn(pg) {
    let pg_ref : &@axiom.DatabaseDriver = pg
    run_chained_external_process_in_same_tx_suite(pg_ref)
  })
}

///|
async fn run_chained_external_process_depth_guard_suite(
  driver : &@axiom.DatabaseDriver,
) -> Unit {
  // Build an acyclic 10-stage ExternalProcess chain: Hop0 -> Hop1 -> ... -> Hop9
  // (settling Hop0 initiates 9 downstream Phase 1 hops, exceeding default max_chain_depth = 8;
  // settling Hop6 initiates 3 downstream Phase 1 hops, verifying exact boundary 2 vs 3).
  let entities : Array[@axiom.Entity] = []
  let bindings : Array[@axiom.ComputationBinding] = []
  let eps : Array[@axiom.ExternalProcessSpec] = []
  let start_hop = @axiom.Interaction::public(
    name="StartHop0",
    action=@axiom.Action::new(
      "startHop0",
      kind=@axiom.ActionKind::Custom("StartHop0"),
    ),
  )

  for i = 0; i < 10; i = i + 1 {
    let name = "ChainHop" + i.to_string()
    let props : Array[@axiom.Property] = [
      @axiom.Property::string("status", nullable=true),
      @axiom.Property::int(
        "attempt_fence",
        default_value=Some(@axiom.DefaultValueSpec::literal(Json::number(0.0))),
      ),
    ]
    if i < 9 {
      props.push(@axiom.Property::string("next_id"))
    }
    entities.push(@axiom.Entity::new(name, properties=props))

    let transfers : Array[@axiom.RecordStateTransferSpec] = []
    if i == 0 {
      transfers.push(
        @axiom.RecordStateTransferSpec::new(
          current="waiting",
          next="queued",
          trigger_record=@axiom.interaction_event_entity_name,
          target_id_path="payload.job_id",
          trigger_mutation=@axiom.MutationEventKind::Create,
          trigger_match=Some(
            @axiom.BoolExp::atom(
              "interaction_name",
              @axiom.MatchOp::eq(Json::string("StartHop0")),
            ),
          ),
        ),
      )
    } else if i == 1 {
      transfers.push(
        @axiom.RecordStateTransferSpec::new(
          current="waiting",
          next="queued",
          trigger_record="ChainHop0",
          target_id_path="next_id",
          trigger_mutation=@axiom.MutationEventKind::Update,
          trigger_match=Some(
            @axiom.BoolExp::atom(
              "status",
              @axiom.MatchOp::eq(Json::string("done")),
            ),
          ),
        ),
      )
    } else {
      let prev_name = "ChainHop" + (i - 1).to_string()
      transfers.push(
        @axiom.RecordStateTransferSpec::new(
          current="waiting",
          next="queued",
          trigger_record=prev_name,
          target_id_path="next_id",
          trigger_mutation=@axiom.MutationEventKind::Update,
          trigger_match=Some(
            @axiom.BoolExp::atom(
              "attempt_fence",
              @axiom.MatchOp::gte(Json::number(1.0)),
            ),
          ),
        ),
      )
    }
    let rsm = @axiom.RecordStateMachineSpec::new(
      state_property="status",
      states=[
        @axiom.StateNodeSpec::new("waiting"),
        @axiom.StateNodeSpec::new("queued"),
        @axiom.StateNodeSpec::new("done"),
      ],
      initial_state="waiting",
      transfers~,
    )
    bindings.push(
      @axiom.ComputationBinding::new(
        id=Some("rsm_hop_" + i.to_string()),
        target=@axiom.BindingTarget::Properties(
          record=name,
          properties=ReadOnlyArray::from_array(rsm.all_owned_properties()),
        ),
        spec=@axiom.ComputationSpec::RecordStateMachine(rsm),
      ),
    )
    eps.push(
      @axiom.ExternalProcessSpec::new(
        name="proc_hop_" + i.to_string(),
        host_entity=name,
        attempt_fence_property="attempt_fence",
        outbox_topic="chain.hop." + i.to_string(),
        state_property=Some("status"),
        trigger_state=Some("queued"),
        on_completed=[
          @axiom.FieldPatchSpec::new(
            property="status",
            expr=@axiom.FieldPatchExpr::literal(Json::string("done")),
          ),
        ],
      ),
    )
  }

  let schema = @axiom.Schema::compile([
    @axiom.SchemaModule::new(
      "chain_depth_guard_mod",
      entities~,
      interactions=[start_hop],
      computation_bindings=bindings,
      external_processes=eps,
    ),
  ])

  let clock = @axiom.ManualClock::new(initial_ms=1700000000000L)
  let rt = @axiom.new_managed_controller(schema, driver, clock~)
  let outbox_engine = rt.outbox.unwrap()
  rt.controller.register_action("StartHop0", fn(_wctx, _ictx) { () })
  rt.setup()

  // Seed chain A (Hop0 -> Hop1 -> ... -> Hop9): 9 downstream Phase 1 hops (> default 8)
  let ids_a : Array[String] = Array::make(10, "")
  for rev = 9; rev >= 0; rev = rev - 1 {
    let name = "ChainHop" + rev.to_string()
    let data : Map[String, @axiom.SqlValue] = if rev == 9 {
      Map([])
    } else {
      Map([("next_id", @axiom.SqlValue::Text(ids_a[rev + 1]))])
    }
    let rec = rt.controller
      .test_writer(@test_support.TestCap::mint())
      .create_fact(name, data)
    ids_a[rev] = rec.id().unwrap()
  }
  let _ = rt.dispatch(
    "StartHop0",
    @axiom.InteractionContext::new(
      payload=Map([("job_id", @axiom.SqlValue::Text(ids_a[0]))]),
    ),
  )

  let mut guard_hit = false
  try {
    let _ = rt.settle_external_process(
      "proc_hop_0",
      ids_a[0],
      1L,
      @axiom.ExternalProcessOutcome::Completed(Map([])),
    )
  } catch {
    @axiom.AsyncError::Runtime(
      @axiom.RuntimeError::ComputationFailed(
        computation="external_process_chain",
        ..
      ),
    ) => guard_hit = true
    _ => fail("expected ComputationFailed(external_process_chain)")
  }
  assert_true(guard_hit)

  // Full transaction rollback: Hop0 remains queued, Hop1..Hop9 remain waiting with fence=0, 0 outbox entries for Hop1..Hop9
  assert_eq(
    rt
    .find_one(
      "ChainHop0",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(ids_a[0])),
    )
    .unwrap()
    .get("status"),
    Some(@axiom.SqlValue::Text("queued")),
  )
  for i = 1; i < 10; i = i + 1 {
    let rec = rt
      .find_one(
        "ChainHop" + i.to_string(),
        @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(ids_a[i])),
      )
      .unwrap()
    assert_eq(rec.get("status"), Some(@axiom.SqlValue::Text("waiting")))
    assert_eq(rec.get("attempt_fence"), Some(@axiom.SqlValue::Int(0L)))
    assert_eq(
      outbox_engine
      .claim_outbox_batch(
        driver,
        "guard-worker",
        topic=Some("chain.hop." + i.to_string()),
        limit=10,
      )
      .length(),
      0,
    )
  }

  // Exact boundary: the same 9-hop chain succeeds atomically when max_chain_depth=9
  // and fails with full rollback when max_chain_depth=8 (already verified above).
  let ok_res = rt.settle_external_process(
    "proc_hop_0",
    ids_a[0],
    1L,
    @axiom.ExternalProcessOutcome::Completed(Map([])),
    max_chain_depth=9,
  )
  assert_true(ok_res is @axiom.SettleOutcome::Applied(..))
  assert_eq(
    rt
    .find_one(
      "ChainHop0",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(ids_a[0])),
    )
    .unwrap()
    .get("status"),
    Some(@axiom.SqlValue::Text("done")),
  )
  for i = 1; i < 10; i = i + 1 {
    let rec = rt
      .find_one(
        "ChainHop" + i.to_string(),
        @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(ids_a[i])),
      )
      .unwrap()
    assert_eq(rec.get("status"), Some(@axiom.SqlValue::Text("queued")))
    assert_eq(rec.get("attempt_fence"), Some(@axiom.SqlValue::Int(1L)))
    assert_eq(
      outbox_engine
      .claim_outbox_batch(
        driver,
        "guard-worker",
        topic=Some("chain.hop." + i.to_string()),
        limit=10,
      )
      .length(),
      1,
    )
  }
}

///|
async test "chained_external_process_depth_guard: bounded max_chain_depth stops cyclic external process chains and rolls back atomically on SQLite and real PostgreSQL" {
  let sqlite_drv = @axiom.SqliteDriver::open_memory()
  let sqlite_ref : &@axiom.DatabaseDriver = sqlite_drv
  run_chained_external_process_depth_guard_suite(sqlite_ref)
  @axiom.close_driver(sqlite_ref)

  @axiom.with_isolated_pg_db("chained_ep_depth_guard", async fn(pg) {
    let pg_ref : &@axiom.DatabaseDriver = pg
    run_chained_external_process_depth_guard_suite(pg_ref)
  })
}
