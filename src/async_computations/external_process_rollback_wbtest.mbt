///|
/// White-box regression suite for:
/// 1. `ExternalProcessEngine.pending_by_tx` / `tx_timestamps` deterministic rollback cleanup
///    via `RuntimeHook::on_rollback` across 300 (> 256) consecutive rolled-back transactions
///    (`after_dispatch` failure, `max_chain_depth` overflow, `BusinessTransactionScope` SAVEPOINT
///    rollback), followed by multi-wave chained `ExternalProcess A -> ExternalProcess B` and
///    real PostgreSQL (`127.0.0.1:55439`) dual-connection concurrent dispatch verifying 100%
///    `_Outbox_` & `_ScheduledTrigger_` persistence and zero leaked entries.
/// 2. `ScheduledTriggerEngine::drain_due_triggers` and `drain_due_triggers` `max_chain_depth`
///    optional parameter symmetry.

///|
fn build_rollback_chain_schema() -> @core.Schema {
  let job = @core.Entity::new("RbChainJob", properties=[
    @core.Property::string(
      "stage",
      default_value=Some(
        @core.DefaultValueSpec::literal(Json::string("queued_a")),
      ),
    ),
    @core.Property::int(
      "fence_a",
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
    ),
    @core.Property::int(
      "fence_b",
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
    ),
    @core.Property::string("note", nullable=true),
  ])
  let act_create_fail = @core.Interaction::public(
    name="create_and_fail",
    action=@core.Action::new(
      "create_and_fail",
      kind=@core.ActionKind::Custom("custom"),
    ),
  )
  let act_create_ok = @core.Interaction::public(
    name="create_chain_ok",
    action=@core.Action::new(
      "create_chain_ok",
      kind=@core.ActionKind::Custom("custom"),
    ),
  )
  let act_advance_b = @core.Interaction::public(
    name="trigger_chain_b",
    action=@core.Action::new(
      "trigger_chain_b",
      kind=@core.ActionKind::Custom("custom"),
    ),
  )

  // Process A: triggers when stage == "queued_a", timeout_ms = 5000, on_completed -> stage = "queued_b"
  let proc_a = @core.ExternalProcessSpec::new(
    name="proc_chain_a",
    host_entity="RbChainJob",
    outbox_topic="chain.a",
    attempt_fence_property="fence_a",
    state_property=Some("stage"),
    trigger_state=Some("queued_a"),
    timeout_ms=Some(5000L),
    on_completed=[
      @core.FieldPatchSpec::new(
        property="stage",
        expr=@core.FieldPatchExpr::literal(Json::string("queued_b")),
      ),
    ],
    on_expired=[
      @core.FieldPatchSpec::new(
        property="stage",
        expr=@core.FieldPatchExpr::literal(Json::string("expired_a")),
      ),
    ],
  )
  // Process B: triggers when stage == "queued_b", timeout_ms = 7000
  let proc_b = @core.ExternalProcessSpec::new(
    name="proc_chain_b",
    host_entity="RbChainJob",
    outbox_topic="chain.b",
    attempt_fence_property="fence_b",
    state_property=Some("stage"),
    trigger_state=Some("queued_b"),
    timeout_ms=Some(7000L),
    on_completed=[
      @core.FieldPatchSpec::new(
        property="stage",
        expr=@core.FieldPatchExpr::literal(Json::string("done")),
      ),
    ],
    on_expired=[
      @core.FieldPatchSpec::new(
        property="stage",
        expr=@core.FieldPatchExpr::literal(Json::string("expired_b")),
      ),
    ],
  )

  @core.Schema::compile([
    @core.SchemaModule::new(
      "rb_chain_mod",
      entities=[job],
      interactions=[act_create_fail, act_create_ok, act_advance_b],
      external_processes=[proc_a, proc_b],
    ),
  ]) catch {
    err =>
      abort(
        "build_rollback_chain_schema failed: " + Debug::to_repr(err).to_string(),
      )
  }
}

///|
fn wire_rollback_chain_controller(
  schema : @core.Schema,
  driver : &@driver.DatabaseDriver,
  clock : @runtime.ManualClock,
) -> (
  @runtime.Controller,
  ExternalProcessEngine,
  OutboxEngine,
  ScheduledTriggerEngine,
) raise {
  let reg = @runtime.ComputationRegistry::new()
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    clock~,
    registry=reg,
  )
  let outbox = OutboxEngine::new(schema, clock~)
  let triggers = ScheduledTriggerEngine::new(schema, clock~)
  let ep = ExternalProcessEngine::new(schema, clock~)
  outbox.attach(ctrl)
  triggers.attach(ctrl)
  ep.attach(ctrl)

  ctrl.register_action("create_and_fail", async fn(actx, ic) {
    let jid = match ic.payload.get("job_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => "fail_job"
    }
    let _ = actx.create_fact(
      "RbChainJob",
      Map([("id", @driver.SqlValue::Text(jid))]),
    )
  })
  // Fail in after_dispatch (strictly AFTER Phase 1 `after_propagation_before_finalize`
  // has incremented `fence_a` and staged command into `ep.pending_by_tx`!)
  ctrl.register_after_dispatch("create_and_fail", fn(_after_ctx) raise {
    raise @runtime.RuntimeError::ComputationFailed(
      computation="intentional_after_dispatch_rollback",
      message="simulated after_dispatch failure after Phase 1 staging",
    )
  })

  ctrl.register_action("create_chain_ok", async fn(actx, ic) {
    let jid = match ic.payload.get("job_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => "ok_job"
    }
    let _ = actx.create_fact(
      "RbChainJob",
      Map([("id", @driver.SqlValue::Text(jid))]),
    )
  })

  ctrl.register_action("trigger_chain_b", async fn(actx, ic) {
    let jid = match ic.payload.get("job_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => "ok_job"
    }
    let _ = actx.update_fact(
      "RbChainJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(jid)),
      Map([("stage", @driver.SqlValue::Text("queued_b"))]),
    )
  })

  (ctrl, ep, outbox, triggers)
}

///|
async fn run_300_rollbacks_and_chained_ep_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let schema = build_rollback_chain_schema()
  let clock = @runtime.ManualClock::new(initial_ms=10000L)
  let (ctrl, ep, outbox, triggers) = wire_rollback_chain_controller(
    schema, driver, clock,
  )
  ctrl.setup()

  // 1. Run 300 (> 256) consecutive transactions that stage Phase 1 ExternalProcess commands
  //    and then throw & roll back in `after_dispatch`.
  for i = 0; i < 300; i = i + 1 {
    let mut rolled_back = false
    try {
      let _ = ctrl.dispatch(
        "create_and_fail",
        @runtime.InteractionContext::new(
          payload=Map([
            ("job_id", @driver.SqlValue::Text("rb_job_" + i.to_string())),
          ]),
        ),
      )
    } catch {
      _ => rolled_back = true
    }
    assert_true(rolled_back)
  }

  // Zero leaked entries in pending_by_tx / tx_timestamps / active_started_settlement_txs!
  assert_eq(ep.pending_by_tx.length(), 0)
  assert_eq(ep.tx_timestamps.length(), 0)
  assert_eq(triggers.tx_timestamps.length(), 0)
  assert_eq(outbox.list_entries(driver).length(), 0)
  assert_eq(triggers.list_triggers(driver).length(), 0)

  // 2. BusinessTransactionScope SAVEPOINT rollback in Continue mode MUST clean up failed
  //    savepoint's staged command without losing the prior or subsequent dispatch's outbox!
  let bt_res = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(
      name="bt_savepoint_ep_cleanup",
      on_dispatch_error=@runtime.BusinessTransactionOnDispatchError::Continue,
    ),
    async fn(bt) {
      let ok1 = bt.dispatch(
        "create_chain_ok",
        @runtime.InteractionContext::new(
          payload=Map([("job_id", @driver.SqlValue::Text("bt_ok_1"))]),
        ),
      )
      assert_true(ok1.error is None)
      let fail_mid = bt.dispatch(
        "create_and_fail",
        @runtime.InteractionContext::new(
          payload=Map([("job_id", @driver.SqlValue::Text("bt_fail_mid"))]),
        ),
      )
      assert_true(fail_mid.error is Some(_))
      assert_eq(ep.pending_by_tx.length(), 0)
      let ok2 = bt.dispatch(
        "create_chain_ok",
        @runtime.InteractionContext::new(
          payload=Map([("job_id", @driver.SqlValue::Text("bt_ok_2"))]),
        ),
      )
      assert_true(ok2.error is None)
      true
    },
  )
  assert_true(bt_res.value)
  assert_eq(ep.pending_by_tx.length(), 0)
  assert_eq(ep.tx_timestamps.length(), 0)
  // Both bt_ok_1 and bt_ok_2 have 1 Outbox + 1 Timeout trigger each; bt_fail_mid has 0
  assert_eq(outbox.list_entries(driver).length(), 2)
  assert_eq(triggers.list_triggers(driver).length(), 2)

  // 3. Multi-wave chained ExternalProcess A -> ExternalProcess B via `settle_external_process`:
  //    First test max_chain_depth=0 rollback cleanup (throws and leaves pending_by_tx empty!),
  //    then succeed with default max_chain_depth=8 and assert BOTH A and B outbox + timeout rows persist!
  let mut depth_failed = false
  try {
    let _ = ep.settle_external_process(
      ctrl,
      "proc_chain_a",
      "bt_ok_1",
      1L,
      ExternalProcessOutcome::Completed(Map([])),
      now_ms=Some(11000L),
      max_chain_depth=0,
    )
  } catch {
    _ => depth_failed = true
  }
  assert_true(depth_failed)
  assert_eq(ep.pending_by_tx.length(), 0)
  assert_eq(ep.tx_timestamps.length(), 0)

  // Now settle bt_ok_1 and bt_ok_2 cleanly -> chains into proc_chain_b!
  for jid in ["bt_ok_1", "bt_ok_2"] {
    let settle_res = ep.settle_external_process(
      ctrl,
      "proc_chain_a",
      jid,
      1L,
      ExternalProcessOutcome::Completed(Map([])),
      now_ms=Some(12000L),
    )
    assert_true(settle_res is SettleOutcome::Applied(..))
  }
  assert_eq(ep.pending_by_tx.length(), 0)
  assert_eq(ep.tx_timestamps.length(), 0)

  // Total Outbox rows = 2 (proc_chain_a) + 2 (proc_chain_b) = 4
  let all_outbox = outbox.list_entries(driver)
  assert_eq(all_outbox.length(), 4)
  // Total ScheduledTrigger rows = 2 (cancelled proc_chain_a timeouts) + 2 (pending proc_chain_b timeouts) = 4
  let all_triggers = triggers.list_triggers(driver)
  assert_eq(all_triggers.length(), 4)
  let mut pending_b_timeouts = 0
  for tr in all_triggers {
    if tr.spec_name == "proc_chain_b" &&
      tr.status == ScheduledTriggerStatus::Pending {
      pending_b_timeouts = pending_b_timeouts + 1
    }
  }
  assert_eq(pending_b_timeouts, 2)
}

///|
async test "ExternalProcessEngine on_rollback eliminates >256 clear bug & leaks on SQLite and real PostgreSQL (including dual-connection concurrent dispatch)" {
  // 1. SQLite suite (300 rollbacks + BT savepoint rollback + max_chain_depth rollback + A->B chain)
  let sqlite_drv : &@driver.DatabaseDriver = (
    @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
  defer @async.protect_from_cancel(async fn() { sqlite_drv.close() })
  run_300_rollbacks_and_chained_ep_suite(sqlite_drv)

  // 2. Real PostgreSQL suite + dual-connection concurrent dispatch interleaved with rollbacks
  @driver.with_isolated_pg_db("ep_on_rollback_pg", max_connections=10, async fn(
    pg_a,
  ) {
    let drv_a : &@driver.DatabaseDriver = (pg_a : &@driver.DatabaseDriver)
    run_300_rollbacks_and_chained_ep_suite(drv_a)
  })

  @driver.with_isolated_pg_db("ep_conc_chain_pg", max_connections=10, async fn(
    pg_a,
  ) {
    let pg_b = @driver.PostgresDriver::open(pg_a.url(), max_connections=10)
    let drv_a : &@driver.DatabaseDriver = (pg_a : &@driver.DatabaseDriver)
    let drv_b : &@driver.DatabaseDriver = (pg_b : &@driver.DatabaseDriver)
    defer @async.protect_from_cancel(async fn() { drv_b.close() })

    let schema = build_rollback_chain_schema()
    let clock = @runtime.ManualClock::new(initial_ms=20000L)
    // Shared controller on pooled PG driver + second independent PG driver controller
    let (ctrl_a, ep_a, outbox_a, triggers_a) = wire_rollback_chain_controller(
      schema, drv_a, clock,
    )
    let (ctrl_b, ep_b, _outbox_b, _triggers_b) = wire_rollback_chain_controller(
      schema, drv_b, clock,
    )
    ctrl_a.setup()
    let _ = ctrl_b.initialize_scheduler_only()

    // Concurrently execute:
    // - 16 valid chained jobs (8 on ctrl_a, 8 on ctrl_b)
    // - 40 rolling-back dispatches interleaved on ctrl_a (sharing the exact same `ep_a` engine!)
    @async.with_task_group(fn(group) {
      for i = 0; i < 8; i = i + 1 {
        let idx = i
        group.spawn_bg(async fn() {
          let jid = "pg_a_job_" + idx.to_string()
          let _ = ctrl_a.dispatch(
            "create_chain_ok",
            @runtime.InteractionContext::new(
              payload=Map([("job_id", @driver.SqlValue::Text(jid))]),
            ),
          )
          let res = ep_a.settle_external_process(
            ctrl_a,
            "proc_chain_a",
            jid,
            1L,
            ExternalProcessOutcome::Completed(Map([])),
            now_ms=Some(21000L),
          )
          assert_true(res is SettleOutcome::Applied(..))
        })
      }
      for i = 0; i < 8; i = i + 1 {
        let idx = i
        group.spawn_bg(async fn() {
          let jid = "pg_b_job_" + idx.to_string()
          let _ = ctrl_b.dispatch(
            "create_chain_ok",
            @runtime.InteractionContext::new(
              payload=Map([("job_id", @driver.SqlValue::Text(jid))]),
            ),
          )
          let res = ep_b.settle_external_process(
            ctrl_b,
            "proc_chain_a",
            jid,
            1L,
            ExternalProcessOutcome::Completed(Map([])),
            now_ms=Some(21000L),
          )
          assert_true(res is SettleOutcome::Applied(..))
        })
      }
      for i = 0; i < 40; i = i + 1 {
        let idx = i
        group.spawn_bg(async fn() {
          let _ = try {
            let _ = ctrl_a.dispatch(
              "create_and_fail",
              @runtime.InteractionContext::new(
                payload=Map([
                  ("job_id", @driver.SqlValue::Text("pg_rb_" + idx.to_string())),
                ]),
              ),
            )
            true
          } catch {
            _ => false
          }
        })
      }
    })

    // Zero leaked entries on BOTH engines
    assert_eq(ep_a.pending_by_tx.length(), 0)
    assert_eq(ep_a.tx_timestamps.length(), 0)
    assert_eq(ep_b.pending_by_tx.length(), 0)
    assert_eq(ep_b.tx_timestamps.length(), 0)

    // 16 jobs * 2 processes (A + B) = 32 Outbox rows, 0 lost!
    let final_outbox = outbox_a.list_entries(drv_a)
    assert_eq(final_outbox.length(), 32)
    // 16 pending proc_chain_b timeouts + 16 cancelled proc_chain_a timeouts = 32 triggers, 0 lost!
    let final_triggers = triggers_a.list_triggers(drv_a)
    assert_eq(final_triggers.length(), 32)
    let mut b_pending = 0
    for tr in final_triggers {
      if tr.spec_name == "proc_chain_b" &&
        tr.status == ScheduledTriggerStatus::Pending {
        b_pending = b_pending + 1
      }
    }
    assert_eq(b_pending, 16)
  })
}

///|
async test "drain_due_triggers honors optional max_chain_depth parameter symmetrically with settle_external_process" {
  let driver : &@driver.DatabaseDriver = (
    @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
  defer @async.protect_from_cancel(async fn() { driver.close() })

  let task = @core.Entity::new("TrigDepthTask", properties=[
    @core.Property::string(
      "stage",
      default_value=Some(
        @core.DefaultValueSpec::literal(Json::string("waiting")),
      ),
    ),
    @core.Property::int("due_at"),
    @core.Property::int(
      "fence_ep",
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
    ),
  ])
  let trig = @core.ScheduledTriggerSpec::new(
    name="trig_launch_ep",
    host_entity="TrigDepthTask",
    due_at_property="due_at",
    match_exp=Some(
      @core.BoolExp::atom("stage", @core.MatchOp::eq(Json::string("waiting"))),
    ),
    on_due_patches=[
      @core.FieldPatchSpec::new(
        property="stage",
        expr=@core.FieldPatchExpr::literal(Json::string("running")),
      ),
    ],
  )
  let ep_spec = @core.ExternalProcessSpec::new(
    name="ep_from_trig",
    host_entity="TrigDepthTask",
    outbox_topic="trig.ep",
    attempt_fence_property="fence_ep",
    state_property=Some("stage"),
    trigger_state=Some("running"),
    timeout_ms=Some(5000L),
  )
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "trig_depth_mod",
      entities=[task],
      scheduled_triggers=[trig],
      external_processes=[ep_spec],
    ),
  ])
  let clock = @runtime.ManualClock::new(initial_ms=1000L)
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    clock~,
  )
  let outbox = OutboxEngine::new(schema, clock~)
  let triggers = ScheduledTriggerEngine::new(
    schema,
    clock~,
    retry_backoff_ms=10L,
  )
  let ep = ExternalProcessEngine::new(schema, clock~)
  outbox.attach(ctrl)
  triggers.attach(ctrl)
  ep.attach(ctrl)
  ctrl.setup()

  // Negative max_chain_depth rejected immediately
  let mut neg_err = false
  try {
    let _ = triggers.drain_due_triggers(
      ctrl,
      now_ms=Some(2000L),
      max_chain_depth=-1,
    )
  } catch {
    AsyncError::InvalidConfiguration(_) => neg_err = true
    _ => ()
  }
  assert_true(neg_err)

  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "TrigDepthTask",
      Map([
        ("id", @driver.SqlValue::Text("td_1")),
        ("due_at", @driver.SqlValue::Int(2000L)),
      ]),
    )

  // max_chain_depth=0 prevents Phase 1 cascade into `ep_from_trig`, cleanly rolling back and recording failure
  let out0 = triggers.drain_due_triggers(
    ctrl,
    now_ms=Some(2000L),
    max_chain_depth=0,
  )
  assert_eq(out0.length(), 1)
  assert_true(out0[0] is DrainTriggerOutcome::FailedRetry(..))
  assert_eq(ep.pending_by_tx.length(), 0)
  assert_eq(outbox.list_entries(driver).length(), 0)

  // Retry via top-level `drain_due_triggers` with sufficient `max_chain_depth=4` -> succeeds & cascades into Outbox!
  let out1 = drain_due_triggers(ctrl, now_ms=Some(3000L), max_chain_depth=4)
  assert_eq(out1.length(), 1)
  assert_true(out1[0] is DrainTriggerOutcome::Fired(..))
  assert_eq(outbox.list_entries(driver).length(), 1)
  assert_eq(ep.pending_by_tx.length(), 0)
}
