///|
/// Real PostgreSQL (`127.0.0.1:55439`) multi-connection concurrency suite for Axiom v2
/// managed effects (`v2_managed_effects_pg_concurrency_test`):
/// 1. Zombie old `attempt_fence = 1` vs active `attempt_fence = 2` concurrent settlement race
///    (zero cross-generation pollution; all zombies `StaleAttemptIgnored`, exact 1 `Applied` + rest `AlreadySettled`);
/// 2. 8-way concurrent duplicate settlement on the SAME `attempt_fence`
///    (exact 1 `Applied`, 7 `AlreadySettled`, exact Decimal credit conservation, zero double-charge/refund);
/// 3. 8-way concurrent `drain_due_triggers` timeout (`Expired`) vs `settle_external_process` (`Completed`) race
///    (exact 1 total winner across both paths, exact Decimal ledger & `MediaAccount.total_held == 0.00`);
/// 4. Multi-worker `OutboxEngine::claim_outbox_batch` (`SKIP LOCKED`) claiming 24 `ExternalProcess`-emitted
///    commands across 6 concurrent PG connections with zero duplicate claims & full settlement convergence;
/// 5. Concurrent external `RecordStateMachine` cancel (`CancelRender`) racing with `drain_due_triggers` timeout
///    and late zombie settlement (zero overwrite of `"cancelled"`).
async test "v2_managed_effects_pg_concurrency_test: zombie fence, duplicate settle, timeout vs settle, SKIP LOCKED claim & RSM cancel races on real PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c03_pg_conc", max_connections=10, async fn(
    pg,
  ) {
    let driver : &@driver.DatabaseDriver = pg
    let schema = build_render_lifecycle_schema()
    let clock = @runtime.ManualClock::new(initial_ms=1000L)
    let registry = @runtime.ComputationRegistry::new()
    let controller = @runtime.Controller::new(
      schema,
      driver,
      @kernel.Cap::mint(),
      clock~,
      registry~,
    )
    let _ = register_render_lifecycle_handlers(schema, registry, controller)
    let outbox_engine = @async_computations.OutboxEngine::new(schema, clock~)
    let trig_engine = @async_computations.ScheduledTriggerEngine::new(
      schema,
      clock~,
    )
    let ep_engine = @async_computations.ExternalProcessEngine::new(
      schema,
      clock~,
    )
    outbox_engine.attach(controller)
    trig_engine.attach(controller)
    ep_engine.attach(controller)
    controller.setup()

    // =========================================================================
    // Race 1: Zombie old `attempt_fence = 1` vs active `attempt_fence = 2`
    //         concurrent settlement across 8 PG connections
    // =========================================================================
    let _ = controller
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "MediaAccount",
        Map([
          ("id", @driver.SqlValue::Text("acc_r1")),
          ("name", @driver.SqlValue::Text("Race 1 Account")),
        ]),
      )
    let _ = controller.dispatch(
      "StartRender",
      @runtime.InteractionContext::new(
        payload=Map([
          ("job_id", @driver.SqlValue::Text("job_r1")),
          ("account_id", @driver.SqlValue::Text("acc_r1")),
          ("prompt", @driver.SqlValue::Text("race 1 prompt")),
        ]),
      ),
    )
    // Advance fence to 2 via `RetryRender`
    let _ = controller.dispatch(
      "RetryRender",
      @runtime.InteractionContext::new(
        payload=Map([("job_id", @driver.SqlValue::Text("job_r1"))]),
      ),
    )

    let r1_zombie_stale : Ref[Int32] = { val: 0, }
    let r1_active_applied : Ref[Int32] = { val: 0, }
    let r1_active_already : Ref[Int32] = { val: 0, }
    @async.with_task_group(fn(group) {
      // 4 zombie workers attempting to settle stale fence 1
      for i = 0; i < 4; i = i + 1 {
        let idx = i
        group.spawn_bg(async fn() {
          let outcome = if idx % 2 == 0 {
            @async_computations.ExternalProcessOutcome::Completed(
              Map([
                (
                  "url",
                  Json::string("https://zombie-" + idx.to_string() + ".mp4"),
                ),
              ]),
            )
          } else {
            @async_computations.ExternalProcessOutcome::Failed(
              Map([("code", Json::string("E_ZOMBIE"))]),
            )
          }
          let res = @async_computations.settle_external_process(
            controller, "render_media", "job_r1", 1L, outcome,
          )
          match res {
            @async_computations.SettleOutcome::StaleAttemptIgnored(
              expected_fence=1L,
              actual_fence=Some(2L),
              ..
            ) => r1_zombie_stale.val = r1_zombie_stale.val + 1
            other =>
              fail(
                "Race 1 zombie expected StaleAttemptIgnored, got " +
                Debug::to_repr(other).to_string(),
              )
          }
        })
      }
      // 4 active workers racing to settle current fence 2
      for i = 0; i < 4; i = i + 1 {
        let idx = i
        group.spawn_bg(async fn() {
          let res = @async_computations.settle_external_process(
            controller,
            "render_media",
            "job_r1",
            2L,
            @async_computations.ExternalProcessOutcome::Completed(
              Map([
                (
                  "url",
                  Json::string("https://winner-" + idx.to_string() + ".mp4"),
                ),
              ]),
            ),
          )
          match res {
            @async_computations.SettleOutcome::Applied(attempt_fence=2L, ..) =>
              r1_active_applied.val = r1_active_applied.val + 1
            @async_computations.SettleOutcome::AlreadySettled(
              attempt_fence=2L,
              settled_as="completed",
              ..
            ) => r1_active_already.val = r1_active_already.val + 1
            other =>
              fail(
                "Race 1 active expected Applied or AlreadySettled, got " +
                Debug::to_repr(other).to_string(),
              )
          }
        })
      }
    })
    assert_eq(r1_zombie_stale.val, 4)
    assert_eq(r1_active_applied.val, 1)
    assert_eq(r1_active_already.val, 3)

    let job_r1 = controller
      .storage(@kernel.Cap::mint())
      .find_one(
        driver,
        "RenderJob",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("job_r1")),
      )
      .unwrap()
    assert_eq(job_r1.get("status"), Some(@driver.SqlValue::Text("completed")))
    assert_eq(
      job_r1.get("charged_credits"),
      Some(@driver.SqlValue::Decimal(ep_dec("15.50"))),
    )
    assert_eq(
      job_r1.get("refunded_credits"),
      Some(@driver.SqlValue::Decimal(ep_dec("0.00"))),
    )
    assert_eq(
      job_r1.get("held_credits"),
      Some(@driver.SqlValue::Decimal(ep_dec("0.00"))),
    )
    match job_r1.get("output_url") {
      Some(@driver.SqlValue::Text(u)) =>
        assert_true(u.has_prefix("https://winner-"))
      other =>
        fail(
          "Race 1 unexpected output_url: " + Debug::to_repr(other).to_string(),
        )
    }
    let acc_r1 = controller
      .storage(@kernel.Cap::mint())
      .find_one(
        driver,
        "MediaAccount",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("acc_r1")),
      )
      .unwrap()
    assert_eq(
      acc_r1.get("total_held"),
      Some(@driver.SqlValue::Decimal(ep_dec("0.00"))),
    )

    // =========================================================================
    // Race 2: 8-way concurrent duplicate terminal settlement (mixed Completed/Failed/Cancelled)
    //         on the SAME `attempt_fence = 1`
    // =========================================================================
    let _ = controller
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "MediaAccount",
        Map([
          ("id", @driver.SqlValue::Text("acc_r2")),
          ("name", @driver.SqlValue::Text("Race 2 Account")),
        ]),
      )
    let _ = controller.dispatch(
      "StartRender",
      @runtime.InteractionContext::new(
        payload=Map([
          ("job_id", @driver.SqlValue::Text("job_r2")),
          ("account_id", @driver.SqlValue::Text("acc_r2")),
          ("prompt", @driver.SqlValue::Text("race 2 prompt")),
        ]),
      ),
    )

    let r2_applied : Ref[Int32] = { val: 0, }
    let r2_already : Ref[Int32] = { val: 0, }
    @async.with_task_group(fn(group) {
      for i = 0; i < 8; i = i + 1 {
        let idx = i
        group.spawn_bg(async fn() {
          let outcome = match idx % 3 {
            0 =>
              @async_computations.ExternalProcessOutcome::Completed(
                Map([("url", Json::string("https://r2.example/ok.mp4"))]),
              )
            1 =>
              @async_computations.ExternalProcessOutcome::Failed(
                Map([("code", Json::string("E_R2"))]),
              )
            _ => @async_computations.ExternalProcessOutcome::Cancelled
          }
          let res = @async_computations.settle_external_process(
            controller, "render_media", "job_r2", 1L, outcome,
          )
          match res {
            @async_computations.SettleOutcome::Applied(attempt_fence=1L, ..) =>
              r2_applied.val = r2_applied.val + 1
            @async_computations.SettleOutcome::AlreadySettled(
              attempt_fence=1L,
              ..
            ) => r2_already.val = r2_already.val + 1
            other =>
              fail(
                "Race 2 expected Applied or AlreadySettled, got " +
                Debug::to_repr(other).to_string(),
              )
          }
        })
      }
    })
    assert_eq(r2_applied.val, 1)
    assert_eq(r2_already.val, 7)

    let job_r2 = controller
      .storage(@kernel.Cap::mint())
      .find_one(
        driver,
        "RenderJob",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("job_r2")),
      )
      .unwrap()
    let r2_charged = match job_r2.get("charged_credits") {
      Some(@driver.SqlValue::Decimal(d)) => d
      _ => ep_dec("0.00")
    }
    let r2_refunded = match job_r2.get("refunded_credits") {
      Some(@driver.SqlValue::Decimal(d)) => d
      _ => ep_dec("0.00")
    }
    assert_eq(r2_charged.add(r2_refunded), ep_dec("15.50"))
    assert_eq(
      job_r2.get("held_credits"),
      Some(@driver.SqlValue::Decimal(ep_dec("0.00"))),
    )
    let acc_r2 = controller
      .storage(@kernel.Cap::mint())
      .find_one(
        driver,
        "MediaAccount",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("acc_r2")),
      )
      .unwrap()
    assert_eq(
      acc_r2.get("total_held"),
      Some(@driver.SqlValue::Decimal(ep_dec("0.00"))),
    )

    // =========================================================================
    // Race 3: 8-way concurrent `drain_due_triggers` timeout (`Expired`) vs
    //         `settle_external_process` (`Completed`) across 6 independent jobs
    // =========================================================================
    let _ = controller
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "MediaAccount",
        Map([
          ("id", @driver.SqlValue::Text("acc_r3")),
          ("name", @driver.SqlValue::Text("Race 3 Account")),
        ]),
      )
    clock.set(10000L)
    let r3_job_count = 6
    for j = 0; j < r3_job_count; j = j + 1 {
      let _ = controller.dispatch(
        "StartRender",
        @runtime.InteractionContext::new(
          payload=Map([
            ("job_id", @driver.SqlValue::Text("job_r3_" + j.to_string())),
            ("account_id", @driver.SqlValue::Text("acc_r3")),
            ("prompt", @driver.SqlValue::Text("race 3 prompt " + j.to_string())),
          ]),
        ),
      )
    }
    // Advance clock past all 6 timeouts (`10000 + 10000 = 20000`)
    clock.set(25000L)

    let r3_settle_applied : Array[Int32] = Array::make(r3_job_count, 0)
    let r3_timer_fired : Array[Int32] = Array::make(r3_job_count, 0)
    @async.with_task_group(fn(group) {
      // 4 timer drain replicas competing for the 6 due timeouts
      for w = 0; w < 4; w = w + 1 {
        let wid = w
        group.spawn_bg(async fn() {
          let owner = "r3-timer-" + wid.to_string()
          let mut keep = true
          while keep {
            let outcomes = @async_computations.drain_due_triggers(
              controller,
              now_ms=Some(25000L),
              limit=2,
              lease_owner=owner,
            )
            if outcomes.length() == 0 {
              keep = false
            } else {
              for o in outcomes {
                match o {
                  @async_computations.DrainTriggerOutcome::Fired(record_id~, ..) =>
                    for j = 0; j < r3_job_count; j = j + 1 {
                      if record_id == "job_r3_" + j.to_string() {
                        r3_timer_fired[j] = r3_timer_fired[j] + 1
                      }
                    }
                  @async_computations.DrainTriggerOutcome::StaleFenceSkipped(..) =>
                    ()
                  other =>
                    fail(
                      "Race 3 unexpected timer outcome: " +
                      Debug::to_repr(other).to_string(),
                    )
                }
              }
            }
          }
        })
      }
      // 4 completion workers racing against timers across all 6 jobs
      for w = 0; w < 4; w = w + 1 {
        let wid = w
        group.spawn_bg(async fn() {
          for step = 0; step < r3_job_count; step = step + 1 {
            let j = (step + wid) % r3_job_count
            let jid = "job_r3_" + j.to_string()
            let res = @async_computations.settle_external_process(
              controller,
              "render_media",
              jid,
              1L,
              @async_computations.ExternalProcessOutcome::Completed(
                Map([("url", Json::string("https://r3.example/" + jid))]),
              ),
              now_ms=Some(25000L),
            )
            match res {
              @async_computations.SettleOutcome::Applied(..) =>
                r3_settle_applied[j] = r3_settle_applied[j] + 1
              @async_computations.SettleOutcome::AlreadySettled(..) => ()
              other =>
                fail(
                  "Race 3 unexpected settle outcome on " +
                  jid +
                  ": " +
                  Debug::to_repr(other).to_string(),
                )
            }
          }
        })
      }
    })

    for j = 0; j < r3_job_count; j = j + 1 {
      // EXACTLY 1 terminal winner per job (either Completed or Expired, NEVER both!)
      assert_eq(r3_settle_applied[j] + r3_timer_fired[j], 1)
      let jid = "job_r3_" + j.to_string()
      let rec = controller
        .storage(@kernel.Cap::mint())
        .find_one(
          driver,
          "RenderJob",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(jid)),
        )
        .unwrap()
      let ch = match rec.get("charged_credits") {
        Some(@driver.SqlValue::Decimal(d)) => d
        _ => ep_dec("0.00")
      }
      let rf = match rec.get("refunded_credits") {
        Some(@driver.SqlValue::Decimal(d)) => d
        _ => ep_dec("0.00")
      }
      assert_eq(ch.add(rf), ep_dec("15.50"))
      assert_eq(
        rec.get("held_credits"),
        Some(@driver.SqlValue::Decimal(ep_dec("0.00"))),
      )
      if r3_settle_applied[j] == 1 {
        assert_eq(rec.get("status"), Some(@driver.SqlValue::Text("completed")))
        assert_eq(ch, ep_dec("15.50"))
        assert_eq(rf, ep_dec("0.00"))
      } else {
        assert_eq(rec.get("status"), Some(@driver.SqlValue::Text("expired")))
        assert_eq(ch, ep_dec("0.00"))
        assert_eq(rf, ep_dec("15.50"))
      }
    }
    let acc_r3 = controller
      .storage(@kernel.Cap::mint())
      .find_one(
        driver,
        "MediaAccount",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("acc_r3")),
      )
      .unwrap()
    assert_eq(
      acc_r3.get("total_held"),
      Some(@driver.SqlValue::Decimal(ep_dec("0.00"))),
    )

    // =========================================================================
    // Race 4: 6-worker PostgreSQL `SKIP LOCKED` Outbox claim + settlement
    //         of 24 `ExternalProcess`-emitted commands (zero duplicate claims)
    // =========================================================================
    // Clear prior dispatch outbox entries so Race 4 claims exclusively its 24 commands
    let prior_cmds = outbox_engine.claim_outbox_batch(
      driver,
      "cleanup-worker",
      topic=Some("media.render.dispatch"),
      limit=100,
    )
    for pc in prior_cmds {
      let _ = outbox_engine.ack_outbox(driver, pc.id, "cleanup-worker")
    }

    let _ = controller
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "MediaAccount",
        Map([
          ("id", @driver.SqlValue::Text("acc_r4")),
          ("name", @driver.SqlValue::Text("Race 4 Account")),
        ]),
      )
    clock.set(40000L)
    let r4_job_count = 24
    for j = 0; j < r4_job_count; j = j + 1 {
      let _ = controller.dispatch(
        "StartRender",
        @runtime.InteractionContext::new(
          payload=Map([
            ("job_id", @driver.SqlValue::Text("job_r4_" + j.to_string())),
            ("account_id", @driver.SqlValue::Text("acc_r4")),
            ("prompt", @driver.SqlValue::Text("batch job " + j.to_string())),
          ]),
        ),
      )
    }

    let worker_count = 6
    let claimed_ids : Array[Array[Int64]] = Array::makei(worker_count, fn(_) {
      []
    })
    @async.with_task_group(fn(group) {
      for w = 0; w < worker_count; w = w + 1 {
        let wid = w
        group.spawn_bg(async fn() {
          let owner = "r4-worker-" + wid.to_string()
          let mut keep = true
          while keep {
            let batch = outbox_engine.claim_outbox_batch(
              driver,
              owner,
              topic=Some("media.render.dispatch"),
              limit=3,
              now_ms=Some(40000L),
            )
            if batch.length() == 0 {
              keep = false
            } else {
              for entry in batch {
                claimed_ids[wid].push(entry.id)
                let rid = ep_json_get_str(entry.payload, "record_id").unwrap()
                let fence = ep_json_get_int(entry.payload, "attempt_fence").unwrap()
                let s_out = @async_computations.settle_external_process(
                  controller,
                  "render_media",
                  rid,
                  fence,
                  @async_computations.ExternalProcessOutcome::Completed(
                    Map([("url", Json::string("https://r4.example/" + rid))]),
                  ),
                )
                match s_out {
                  @async_computations.SettleOutcome::Applied(..) => ()
                  other =>
                    fail(
                      "Race 4 worker settle expected Applied, got " +
                      Debug::to_repr(other).to_string(),
                    )
                }
                let acked = outbox_engine.ack_outbox(driver, entry.id, owner)
                assert_true(acked)
              }
            }
          }
        })
      }
    })

    // Verify 100% disjoint `SKIP LOCKED` claims covering all 24 commands with 0 duplicates
    let seen_ob : Map[Int64, Bool] = Map([])
    let mut total_claimed = 0
    for w = 0; w < worker_count; w = w + 1 {
      for id in claimed_ids[w] {
        assert_true(!seen_ob.contains(id))
        seen_ob.set(id, true)
        total_claimed = total_claimed + 1
      }
    }
    assert_eq(total_claimed, r4_job_count)
    let acc_r4 = controller
      .storage(@kernel.Cap::mint())
      .find_one(
        driver,
        "MediaAccount",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("acc_r4")),
      )
      .unwrap()
    assert_eq(
      acc_r4.get("total_held"),
      Some(@driver.SqlValue::Decimal(ep_dec("0.00"))),
    )

    // =========================================================================
    // Race 5: Concurrent external `RecordStateMachine` `CancelRender` racing with
    //         `drain_due_triggers` timeout & late settlement on real PostgreSQL
    // =========================================================================
    let _ = controller
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "MediaAccount",
        Map([
          ("id", @driver.SqlValue::Text("acc_r5")),
          ("name", @driver.SqlValue::Text("Race 5 Account")),
        ]),
      )
    clock.set(60000L)
    let _ = controller.dispatch(
      "StartRender",
      @runtime.InteractionContext::new(
        payload=Map([
          ("job_id", @driver.SqlValue::Text("job_r5")),
          ("account_id", @driver.SqlValue::Text("acc_r5")),
          ("prompt", @driver.SqlValue::Text("cancel vs timeout")),
        ]),
      ),
    )
    clock.set(75000L)
    let r5_timer_fired : Ref[Int32] = { val: 0, }
    @async.with_task_group(fn(group) {
      group.spawn_bg(async fn() {
        let _ = controller.dispatch(
          "CancelRender",
          @runtime.InteractionContext::new(
            payload=Map([("job_id", @driver.SqlValue::Text("job_r5"))]),
          ),
        )
      })
      for w = 0; w < 3; w = w + 1 {
        let wid = w
        group.spawn_bg(async fn() {
          let outs = @async_computations.drain_due_triggers(
            controller,
            now_ms=Some(75000L),
            limit=5,
            lease_owner="r5-timer-" + wid.to_string(),
          )
          for o in outs {
            match o {
              @async_computations.DrainTriggerOutcome::Fired(
                record_id="job_r5",
                ..
              ) => r5_timer_fired.val = r5_timer_fired.val + 1
              _ => ()
            }
          }
        })
      }
    })
    let job_r5 = controller
      .storage(@kernel.Cap::mint())
      .find_one(
        driver,
        "RenderJob",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("job_r5")),
      )
      .unwrap()
    let r5_status = match job_r5.get("status") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    // Must be cleanly either `"cancelled"` (RSM won, 0 timer fires) or `"expired"` (timer won, 1 fire),
    // with exact single refund of 15.50 (never double-refunded 31.00!)
    assert_true(r5_status == "cancelled" || r5_status == "expired")
    if r5_status == "cancelled" {
      assert_eq(r5_timer_fired.val, 0)
    } else {
      assert_eq(r5_timer_fired.val, 1)
    }
    assert_eq(
      job_r5.get("refunded_credits"),
      Some(@driver.SqlValue::Decimal(ep_dec("15.50"))),
    )
    assert_eq(
      job_r5.get("held_credits"),
      Some(@driver.SqlValue::Decimal(ep_dec("0.00"))),
    )
    // Subsequent late settlement MUST return `AlreadySettled` regardless of which path won!
    let r5_late = @async_computations.settle_external_process(
      controller,
      "render_media",
      "job_r5",
      1L,
      @async_computations.ExternalProcessOutcome::Completed(
        Map([("url", Json::string("https://late.example/r5.mp4"))]),
      ),
    )
    match r5_late {
      @async_computations.SettleOutcome::AlreadySettled(attempt_fence=1L, ..) =>
        ()
      other =>
        fail(
          "Race 5 late settle expected AlreadySettled, got " +
          Debug::to_repr(other).to_string(),
        )
    }
  })
}
