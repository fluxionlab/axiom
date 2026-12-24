///|
priv struct RetryCommitAuditHook {
  mut before_commit_calls : Int32
  mut after_commit_calls : Int32
  after_commit_ops : Array[String]
  mut fail_before_commit_40001_once : Bool
}

///|
fn RetryCommitAuditHook::new() -> RetryCommitAuditHook {
  {
    before_commit_calls: 0,
    after_commit_calls: 0,
    after_commit_ops: [],
    fail_before_commit_40001_once: false,
  }
}

///|
impl @runtime.RuntimeHook for RetryCommitAuditHook with fn on_setup(
  _self,
  _storage,
  _driver,
) {
  ()
}

///|
impl @runtime.RuntimeHook for RetryCommitAuditHook with fn before_commit(
  self,
  _tx,
  _events,
) {
  self.before_commit_calls = self.before_commit_calls + 1
  if self.fail_before_commit_40001_once {
    self.fail_before_commit_40001_once = false
    raise @runtime.RuntimeError::Driver(
      @driver.DriverError::RetryableConflict(
        sqlstate=Some("40001"),
        message="simulated late before_commit 40001 conflict",
      ),
    )
  }
}

///|
impl @runtime.RuntimeHook for RetryCommitAuditHook with fn after_commit(
  self,
  op_id,
  _events,
) {
  self.after_commit_calls = self.after_commit_calls + 1
  self.after_commit_ops.push(op_id)
}

///|
impl @runtime.RuntimeHook for RetryCommitAuditHook with fn on_async_scheduled(
  _self,
  _ctx,
  _comp_id,
  _target,
  _host_id,
  _payload,
) {
  ()
}

///|
fn async_err_to_string(err : Error) -> String {
  match err {
    @runtime.RuntimeError::ComputationFailed(message~, ..)
    | @async_computations.AsyncError::Runtime(
      @runtime.RuntimeError::ComputationFailed(message~, ..),
    ) => err.to_string() + ": " + message
    _ => err.to_string()
  }
}

///|
/// Waits until the other side of a race has come, however long that takes on a
/// busy machine. If it does not come at all, that is the failure reported.
async fn await_other_side(
  who : String,
  come : async () -> Bool raise Error,
) -> Unit raise Error {
  let mut spins = 0
  while !come() {
    if spins >= 15_000 {
      raise @runtime.RuntimeError::ComputationFailed(
        computation="await_other_side",
        message=who + " did not come, so there is no race to judge",
      )
    }
    @async.sleep(2)
    spins = spins + 1
  }
}

///|
fn outcome_label(out : @async_computations.AsyncReturnOutcome) -> String {
  match out {
    @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]) =>
      "applied"
    @async_computations.AsyncReturnOutcome::Applied(..) =>
      "applied, and an error after the commit"
    @async_computations.AsyncReturnOutcome::Skipped(r) =>
      "skipped:" + r.to_reason_string()
  }
}

///|
fn build_c2_p1_concurrency_schema() -> @core.Schema raise @core.SchemaError {
  let trigger = @core.Entity::new("ConcTrigger", properties=[
    @core.Property::int("seq"),
    @core.Property::string("tag"),
  ])
  let doc = @core.Entity::new("ConcDoc", properties=[
    @core.Property::string("payload"),
    @core.Property::string("custom_fk"),
    @core.Property::string(
      "summary",
      computation=Some(custom_async_spec("conc_doc_summary")),
    ),
    @core.Property::string(
      "badge",
      computation=Some(custom_async_spec("conc_doc_badge")),
    ),
  ])
  let dict = [
    @core.RealDictionary::new(
      "conc_total",
      @core.ScalarType::String,
      computation=Some(custom_async_spec("global_conc_total")),
    ),
    @core.RealDictionary::new(
      "conc_mirror",
      @core.ScalarType::String,
      computation=Some(custom_async_spec("sync_conc_mirror")),
    ),
  ]
  @core.Schema::new(entities=[trigger, doc], dictionaries=dict)
}

///|
async test "Real PostgreSQL multi-connection concurrent handle_async_return delivery (same-task race, dual-order same-partition race, TOCTOU stale-overwrite prevention, and 5-way reverse-order deadlock freedom)" {
  @driver.with_isolated_pg_db("q06_c2_p1", max_connections=10, async fn(pg) {
    let driver : &@driver.DatabaseDriver = pg
    let schema = build_c2_p1_concurrency_schema()
    let clock = @runtime.ManualClock::new(initial_ms=10_000L)
    let controller = @runtime.Controller::new(
      schema,
      driver,
      @kernel.Cap::mint(),
      clock~,
    )
    let hook = RetryCommitAuditHook::new()
    controller.register_hook(hook)

    let engine = @async_computations.AsyncComputationEngine::new()

    // Shared test control state for global async computation
    let active_global_fk : Ref[String] = Ref("same_g")
    let global_return_delay_ms : Ref[Int32] = Ref(0)
    let global_apply_calls : Ref[Int32] = Ref(0)
    let global_applied_values : Array[String] = []

    // TOCTOU Scenario C coordination state
    let toctou_mode : Ref[Bool] = Ref(false)
    let toctou_t1_entered : Ref[Bool] = Ref(false)
    let toctou_t2_delivery_started : Ref[Bool] = Ref(false)
    let toctou_apply_order : Array[String] = []

    engine.register(
      @async_computations.AsyncComputationDef::new(
        "global:conc_total",
        @runtime.ComputationTarget::Global("conc_total"),
        data_dep_sources=["ConcTrigger"],
        compute=async fn(ctx, _host_id) {
          let triggers = ctx.find_records("ConcTrigger")
          @async_computations.AsyncComputeOutcome::Async(
            args=json_obj([
              ("fk", Json::string(active_global_fk.val)),
              ("count", Json::number(triggers.length().to_double())),
            ]),
            freshness_key=Some(active_global_fk.val),
          )
        },
        async_return=async fn(_rctx, result_opt, _args) {
          global_apply_calls.val = global_apply_calls.val + 1
          let text = match result_opt {
            Some(Json::String(s)) => s
            _ => "unexpected"
          }
          if toctou_mode.val {
            if text.has_prefix("toctou_old_") {
              toctou_t1_entered.val = true
              // Hold the FOR UPDATE lock on T1 until T2's handle_async_return waits for a
              // lock, or has applied: that it does first if FOR UPDATE is missing.
              await_other_side("the delivery of T2", async fn() {
                toctou_t2_delivery_started.val &&
                (
                  toctou_apply_order.contains("T2") ||
                  !driver
                  .query(
                    "SELECT 1 FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock'",
                    [],
                  )
                  .is_empty()
                )
              })
              toctou_apply_order.push("T1")
            } else if text.has_prefix("toctou_new_") {
              toctou_apply_order.push("T2")
            }
          } else if global_return_delay_ms.val > 0 {
            @async.sleep(global_return_delay_ms.val)
          }
          global_applied_values.push(text)
          @async_computations.AsyncReturnApplyResult::Value(
            @driver.SqlValue::Text(text),
          )
        },
      ),
    )

    // Property async computation with optional custom_fk for cross-record shared partition
    let prop_return_delay_ms : Ref[Int32] = Ref(0)
    let prop_apply_calls : Ref[Int32] = Ref(0)
    let prop_applied_values : Array[String] = []

    engine.register(
      @async_computations.AsyncComputationDef::new(
        "prop:ConcDoc.summary",
        @runtime.ComputationTarget::Property(
          entity="ConcDoc",
          property="summary",
        ),
        data_dep_sources=["ConcDoc.payload"],
        watched_properties=Map([("ConcDoc", ["payload"])]),
        compute=async fn(ctx, host_id) {
          match host_id {
            None => @async_computations.AsyncComputeOutcome::Skip
            Some(rid) => {
              let row = ctx.find_one(
                "ConcDoc",
                @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
              )
              match row {
                None => @async_computations.AsyncComputeOutcome::Skip
                Some(r) => {
                  let payload = match r.get("payload") {
                    Some(@driver.SqlValue::Text(s)) => s
                    _ => ""
                  }
                  let custom_fk = match r.get("custom_fk") {
                    Some(@driver.SqlValue::Text(s)) if s.length() > 0 => Some(s)
                    _ => None
                  }
                  @async_computations.AsyncComputeOutcome::Async(
                    args=json_obj([("payload", Json::string(payload))]),
                    freshness_key=custom_fk,
                  )
                }
              }
            }
          }
        },
        async_return=async fn(_rctx, result_opt, _args) {
          prop_apply_calls.val = prop_apply_calls.val + 1
          let text = match result_opt {
            Some(Json::String(s)) => s
            _ => "unexpected"
          }
          if prop_return_delay_ms.val > 0 {
            @async.sleep(prop_return_delay_ms.val)
          }
          prop_applied_values.push(text)
          @async_computations.AsyncReturnApplyResult::Value(
            @driver.SqlValue::Text(text),
          )
        },
      ),
    )

    engine.attach(controller)
    controller.register_computation(@kernel.Cap::mint(), DownstreamGlobalMirrorHandle::{
      comp_id: "sync:conc_mirror",
      source_global: "conc_total",
      target_global: "conc_mirror",
      prefix: "mirror:",
    })
    controller.register_computation(@kernel.Cap::mint(), DownstreamPrefixHandle::{
      comp_id: "sync:ConcDoc.badge",
      host_entity: "ConcDoc",
      source_prop: "summary",
      target_prop: "badge",
      prefix: "badge:",
    })
    controller.setup()

    let latest_task_id = async fn(comp_id : String) -> Int64 {
      let tasks = engine.list_tasks(driver, comp_id)
      assert_true(tasks.length() > 0)
      tasks[tasks.length() - 1].id
    }

    // -------------------------------------------------------------------------
    // Scenario 1: Same-task concurrent race on Global scope (4 connections)
    // -------------------------------------------------------------------------
    active_global_fk.val = "same_g"
    let _ = controller
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "ConcTrigger",
        Map([
          ("seq", @driver.SqlValue::Int(1L)),
          ("tag", @driver.SqlValue::Text("same_g")),
        ]),
      )
    let t_same_g = latest_task_id("global:conc_total")
    assert_eq(
      engine.complete_task_as_worker(
        driver,
        "global:conc_total",
        t_same_g,
        Json::string("global_once_17"),
      ),
      1L,
    )

    global_return_delay_ms.val = 40
    global_apply_calls.val = 0
    global_applied_values.clear()
    let hooks_before_s1 = hook.after_commit_calls
    let s1_outcomes : Array[@async_computations.AsyncReturnOutcome] = []
    let mut s1_err : String? = None

    @async.with_task_group(fn(group) {
      for _i = 0; _i < 4; _i = _i + 1 {
        group.spawn_bg(async fn() {
          try {
            let out = engine.handle_async_return(
              controller, "global:conc_total", t_same_g,
            )
            s1_outcomes.push(out)
          } catch {
            err => s1_err = Some(async_err_to_string(err))
          }
        })
      }
    })

    match s1_err {
      Some(msg) => fail("Scenario 1 unexpected error: " + msg)
      None => ()
    }
    assert_eq(s1_outcomes.length(), 4)
    let mut s1_applied = 0
    let mut s1_already = 0
    for out in s1_outcomes {
      match out {
        @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]) =>
          s1_applied = s1_applied + 1
        @async_computations.AsyncReturnOutcome::Skipped(
          @async_computations.AsyncReturnSkipReason::AlreadyHandled,
        ) => s1_already = s1_already + 1
        other => fail("Scenario 1 unexpected outcome: " + outcome_label(other))
      }
    }
    assert_eq(s1_applied, 1)
    assert_eq(s1_already, 3)
    assert_eq(global_apply_calls.val, 1)
    assert_eq(hook.after_commit_calls - hooks_before_s1, 1)
    assert_eq(
      controller.get_global_value("conc_total"),
      Some(@driver.SqlValue::Text("global_once_17")),
    )
    assert_eq(
      controller.get_global_value("conc_mirror"),
      Some(@driver.SqlValue::Text("mirror:global_once_17")),
    )
    assert_eq(
      engine.find_task(driver, "global:conc_total", t_same_g).unwrap().status,
      @async_computations.AsyncTaskStatus::Applied,
    )

    // -------------------------------------------------------------------------
    // Scenario 2: Same-task concurrent race on Property scope (4 connections)
    // -------------------------------------------------------------------------
    let d1 = controller
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "ConcDoc",
        Map([
          ("payload", @driver.SqlValue::Text("p1")),
          ("custom_fk", @driver.SqlValue::Text("")),
        ]),
      )
    let d1_id = d1.id().unwrap()
    let t_same_p = latest_task_id("prop:ConcDoc.summary")
    assert_eq(
      engine.complete_task_as_worker(
        driver,
        "prop:ConcDoc.summary",
        t_same_p,
        Json::string("prop_once_42"),
      ),
      1L,
    )

    prop_return_delay_ms.val = 40
    prop_apply_calls.val = 0
    prop_applied_values.clear()
    let hooks_before_s2 = hook.after_commit_calls
    let s2_outcomes : Array[@async_computations.AsyncReturnOutcome] = []
    let mut s2_err : String? = None

    @async.with_task_group(fn(group) {
      for _i = 0; _i < 4; _i = _i + 1 {
        group.spawn_bg(async fn() {
          try {
            let out = engine.handle_async_return(
              controller, "prop:ConcDoc.summary", t_same_p,
            )
            s2_outcomes.push(out)
          } catch {
            err => s2_err = Some(async_err_to_string(err))
          }
        })
      }
    })

    match s2_err {
      Some(msg) => fail("Scenario 2 unexpected error: " + msg)
      None => ()
    }
    assert_eq(s2_outcomes.length(), 4)
    let mut s2_applied = 0
    let mut s2_already = 0
    for out in s2_outcomes {
      match out {
        @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]) =>
          s2_applied = s2_applied + 1
        @async_computations.AsyncReturnOutcome::Skipped(
          @async_computations.AsyncReturnSkipReason::AlreadyHandled,
        ) => s2_already = s2_already + 1
        other => fail("Scenario 2 unexpected outcome: " + outcome_label(other))
      }
    }
    assert_eq(s2_applied, 1)
    assert_eq(s2_already, 3)
    assert_eq(prop_apply_calls.val, 1)
    assert_eq(hook.after_commit_calls - hooks_before_s2, 1)
    let d1_after = controller.find_records(
      "ConcDoc",
      match_exp=@storage.MatchExp::Eq("id", @driver.SqlValue::Text(d1_id)),
    )
    assert_eq(
      d1_after[0].get("summary"),
      Some(@driver.SqlValue::Text("prop_once_42")),
    )
    assert_eq(
      d1_after[0].get("badge"),
      Some(@driver.SqlValue::Text("badge:prop_once_42")),
    )

    // -------------------------------------------------------------------------
    // Scenario 3a: Dual-order same-partition old/new task concurrent race (Global)
    // -------------------------------------------------------------------------
    global_return_delay_ms.val = 25
    for r = 1; r <= 4; r = r + 1 {
      let fk = "dual_global_" + r.to_string()
      active_global_fk.val = fk
      let _ = controller
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "ConcTrigger",
          Map([
            ("seq", @driver.SqlValue::Int((100 + r * 2).to_int64())),
            ("tag", @driver.SqlValue::Text("old_" + r.to_string())),
          ]),
        )
      let t_old = latest_task_id("global:conc_total")
      let _ = engine.complete_task_as_worker(
        driver,
        "global:conc_total",
        t_old,
        Json::string("stale_g_" + r.to_string()),
      )
      let _ = controller
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "ConcTrigger",
          Map([
            ("seq", @driver.SqlValue::Int((101 + r * 2).to_int64())),
            ("tag", @driver.SqlValue::Text("new_" + r.to_string())),
          ]),
        )
      let t_new = latest_task_id("global:conc_total")
      let _ = engine.complete_task_as_worker(
        driver,
        "global:conc_total",
        t_new,
        Json::string("fresh_g_" + r.to_string()),
      )

      global_applied_values.clear()
      let mut out_old : @async_computations.AsyncReturnOutcome? = None
      let mut out_new : @async_computations.AsyncReturnOutcome? = None
      let mut round_err : String? = None
      let old_starts_first = r % 2 == 1

      @async.with_task_group(fn(group) {
        group.spawn_bg(async fn() {
          if !old_starts_first {
            @async.sleep(5)
          }
          try {
            out_old = Some(
              engine.handle_async_return(controller, "global:conc_total", t_old),
            )
          } catch {
            err => round_err = Some("old: " + async_err_to_string(err))
          }
        })
        group.spawn_bg(async fn() {
          if old_starts_first {
            @async.sleep(5)
          }
          try {
            out_new = Some(
              engine.handle_async_return(controller, "global:conc_total", t_new),
            )
          } catch {
            err => round_err = Some("new: " + async_err_to_string(err))
          }
        })
      })

      match round_err {
        Some(msg) =>
          fail("Scenario 3a round " + r.to_string() + " error: " + msg)
        None => ()
      }
      assert_eq(
        out_old,
        Some(
          @async_computations.AsyncReturnOutcome::Skipped(
            @async_computations.AsyncReturnSkipReason::StaleTask,
          ),
        ),
      )
      assert_eq(
        out_new,
        Some(
          @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]),
        ),
      )
      assert_eq(global_applied_values, ["fresh_g_" + r.to_string()])
      assert_eq(
        engine.find_task(driver, "global:conc_total", t_old).unwrap().status,
        @async_computations.AsyncTaskStatus::Skipped,
      )
      assert_eq(
        engine.find_task(driver, "global:conc_total", t_new).unwrap().status,
        @async_computations.AsyncTaskStatus::Applied,
      )
      assert_eq(
        controller.get_global_value("conc_total"),
        Some(@driver.SqlValue::Text("fresh_g_" + r.to_string())),
      )
      assert_eq(
        controller.get_global_value("conc_mirror"),
        Some(@driver.SqlValue::Text("mirror:fresh_g_" + r.to_string())),
      )
    }

    // -------------------------------------------------------------------------
    // Scenario 3b: Dual-order same-partition old/new task race across distinct
    // Property host records sharing a custom freshnessKey (4 rounds)
    // -------------------------------------------------------------------------
    prop_return_delay_ms.val = 25
    for r = 1; r <= 4; r = r + 1 {
      let shared_fk = "dual_prop_shared_" + r.to_string()
      let host_a = controller
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "ConcDoc",
          Map([
            ("payload", @driver.SqlValue::Text("a_" + r.to_string())),
            ("custom_fk", @driver.SqlValue::Text(shared_fk)),
          ]),
        )
      let host_a_id = host_a.id().unwrap()
      let t_a = latest_task_id("prop:ConcDoc.summary")
      let _ = engine.complete_task_as_worker(
        driver,
        "prop:ConcDoc.summary",
        t_a,
        Json::string("stale_prop_A_" + r.to_string()),
      )

      let host_b = controller
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "ConcDoc",
          Map([
            ("payload", @driver.SqlValue::Text("b_" + r.to_string())),
            ("custom_fk", @driver.SqlValue::Text(shared_fk)),
          ]),
        )
      let host_b_id = host_b.id().unwrap()
      let t_b = latest_task_id("prop:ConcDoc.summary")
      let _ = engine.complete_task_as_worker(
        driver,
        "prop:ConcDoc.summary",
        t_b,
        Json::string("fresh_prop_B_" + r.to_string()),
      )

      // HostA is distinct from HostB, so t_a remains linked (NOT orphaned)
      assert_eq(
        engine.find_task(driver, "prop:ConcDoc.summary", t_a).unwrap().host_record_id,
        Some(host_a_id),
      )

      prop_applied_values.clear()
      let mut out_a : @async_computations.AsyncReturnOutcome? = None
      let mut out_b : @async_computations.AsyncReturnOutcome? = None
      let mut round_err : String? = None
      let a_starts_first = r % 2 == 1

      @async.with_task_group(fn(group) {
        group.spawn_bg(async fn() {
          if !a_starts_first {
            @async.sleep(5)
          }
          try {
            out_a = Some(
              engine.handle_async_return(
                controller, "prop:ConcDoc.summary", t_a,
              ),
            )
          } catch {
            err => round_err = Some("a: " + async_err_to_string(err))
          }
        })
        group.spawn_bg(async fn() {
          if a_starts_first {
            @async.sleep(5)
          }
          try {
            out_b = Some(
              engine.handle_async_return(
                controller, "prop:ConcDoc.summary", t_b,
              ),
            )
          } catch {
            err => round_err = Some("b: " + async_err_to_string(err))
          }
        })
      })

      match round_err {
        Some(msg) =>
          fail("Scenario 3b round " + r.to_string() + " error: " + msg)
        None => ()
      }
      assert_eq(
        out_a,
        Some(
          @async_computations.AsyncReturnOutcome::Skipped(
            @async_computations.AsyncReturnSkipReason::StaleTask,
          ),
        ),
      )
      assert_eq(
        out_b,
        Some(
          @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]),
        ),
      )
      assert_eq(prop_applied_values, ["fresh_prop_B_" + r.to_string()])

      let rec_a = controller.find_records(
        "ConcDoc",
        match_exp=@storage.MatchExp::Eq("id", @driver.SqlValue::Text(host_a_id)),
      )
      assert_eq(rec_a[0].get("summary"), Some(@driver.SqlValue::Null))
      let rec_b = controller.find_records(
        "ConcDoc",
        match_exp=@storage.MatchExp::Eq("id", @driver.SqlValue::Text(host_b_id)),
      )
      assert_eq(
        rec_b[0].get("summary"),
        Some(@driver.SqlValue::Text("fresh_prop_B_" + r.to_string())),
      )
      assert_eq(
        rec_b[0].get("badge"),
        Some(@driver.SqlValue::Text("badge:fresh_prop_B_" + r.to_string())),
      )
    }

    // -------------------------------------------------------------------------
    // Scenario 4: Genuine TOCTOU concurrent stale-overwrite prevention (3 rounds)
    // T1 enters handle_async_return & acquires FOR UPDATE BEFORE T2 exists;
    // while T1 is inside async_return, a concurrent connection inserts T2 in
    // the same freshnessKey partition, completes T2, and calls handle_async_return(T2).
    // With ORDER BY id ASC FOR UPDATE, T2 MUST wait for T1 to commit so final
    // value strictly converges to T2 (zero stale overwrite).
    // -------------------------------------------------------------------------
    toctou_mode.val = true
    global_return_delay_ms.val = 0
    for r = 1; r <= 3; r = r + 1 {
      let fk = "toctou_fk_" + r.to_string()
      active_global_fk.val = fk
      let _ = controller
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "ConcTrigger",
          Map([
            ("seq", @driver.SqlValue::Int((200 + r * 2).to_int64())),
            ("tag", @driver.SqlValue::Text("toctou_old_" + r.to_string())),
          ]),
        )
      let t1 = latest_task_id("global:conc_total")
      let _ = engine.complete_task_as_worker(
        driver,
        "global:conc_total",
        t1,
        Json::string("toctou_old_" + r.to_string()),
      )

      toctou_t1_entered.val = false
      toctou_t2_delivery_started.val = false
      toctou_apply_order.clear()
      let mut out_t1 : @async_computations.AsyncReturnOutcome? = None
      let mut out_t2 : @async_computations.AsyncReturnOutcome? = None
      let mut toctou_err : String? = None

      @async.with_task_group(fn(group) {
        group.spawn_bg(async fn() {
          try {
            out_t1 = Some(
              engine.handle_async_return(controller, "global:conc_total", t1),
            )
          } catch {
            err =>
              if toctou_err is None {
                toctou_err = Some("t1: " + async_err_to_string(err))
              }
          }
        })
        group.spawn_bg(async fn() {
          try {
            await_other_side("the delivery of T1", () => toctou_t1_entered.val)
            let _ = controller
              .test_writer(@test_support.TestCap::mint())
              .create_fact(
                "ConcTrigger",
                Map([
                  ("seq", @driver.SqlValue::Int((201 + r * 2).to_int64())),
                  ("tag", @driver.SqlValue::Text("toctou_new_" + r.to_string())),
                ]),
              )
            let t2 = latest_task_id("global:conc_total")
            assert_true(t2 > t1)
            let _ = engine.complete_task_as_worker(
              driver,
              "global:conc_total",
              t2,
              Json::string("toctou_new_" + r.to_string()),
            )
            toctou_t2_delivery_started.val = true
            out_t2 = Some(
              engine.handle_async_return(controller, "global:conc_total", t2),
            )
          } catch {
            err =>
              if toctou_err is None {
                toctou_err = Some("t2: " + async_err_to_string(err))
              }
          }
        })
      })

      match toctou_err {
        Some(msg) =>
          fail("Scenario 4 round " + r.to_string() + " error: " + msg)
        None => ()
      }
      assert_eq(
        out_t1,
        Some(
          @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]),
        ),
      )
      assert_eq(
        out_t2,
        Some(
          @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]),
        ),
      )
      // T2 must strictly wait for T1's partition lock before applying
      assert_eq(toctou_apply_order, ["T1", "T2"])
      // Final value MUST converge to T2 with zero stale overwrite by T1
      assert_eq(
        controller.get_global_value("conc_total"),
        Some(@driver.SqlValue::Text("toctou_new_" + r.to_string())),
      )
      assert_eq(
        controller.get_global_value("conc_mirror"),
        Some(@driver.SqlValue::Text("mirror:toctou_new_" + r.to_string())),
      )
    }
    toctou_mode.val = false

    // -------------------------------------------------------------------------
    // Scenario 5: 5-way concurrent reverse-order deadlock-freedom stress
    // (T1 < T2 < T3 < T4 + duplicate T4 in same partition delivered concurrently)
    // -------------------------------------------------------------------------
    active_global_fk.val = "fanout_5way"
    let fanout_ids : Array[Int64] = []
    for i = 1; i <= 4; i = i + 1 {
      let _ = controller
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "ConcTrigger",
          Map([
            ("seq", @driver.SqlValue::Int((300 + i).to_int64())),
            ("tag", @driver.SqlValue::Text("fan_" + i.to_string())),
          ]),
        )
      let tid = latest_task_id("global:conc_total")
      let _ = engine.complete_task_as_worker(
        driver,
        "global:conc_total",
        tid,
        Json::string("fan_v" + i.to_string()),
      )
      fanout_ids.push(tid)
    }
    global_return_delay_ms.val = 20
    global_applied_values.clear()
    let fanout_results : Array[(Int64, @async_computations.AsyncReturnOutcome)] = []
    let mut fanout_err : String? = None
    let launch_order : Array[Int64] = [
      fanout_ids[3],
      fanout_ids[0],
      fanout_ids[2],
      fanout_ids[1],
      fanout_ids[3],
    ]

    @async.with_task_group(fn(group) {
      for tid in launch_order {
        let target_tid = tid
        group.spawn_bg(async fn() {
          try {
            let out = engine.handle_async_return(
              controller, "global:conc_total", target_tid,
            )
            fanout_results.push((target_tid, out))
          } catch {
            err => fanout_err = Some(async_err_to_string(err))
          }
        })
      }
    })

    match fanout_err {
      Some(msg) => fail("Scenario 5 unexpected error: " + msg)
      None => ()
    }
    assert_eq(fanout_results.length(), 5)
    let mut latest_applied = 0
    let mut latest_already = 0
    let mut stale_skipped = 0
    let t4_id = fanout_ids[3]
    for pair in fanout_results {
      let (tid, out) = pair
      if tid == t4_id {
        match out {
          @async_computations.AsyncReturnOutcome::Applied(
            post_commit_failures=[],
          ) => latest_applied = latest_applied + 1
          @async_computations.AsyncReturnOutcome::Skipped(
            @async_computations.AsyncReturnSkipReason::AlreadyHandled,
          ) => latest_already = latest_already + 1
          other =>
            fail("Scenario 5 unexpected T4 outcome: " + outcome_label(other))
        }
      } else {
        assert_eq(
          out,
          @async_computations.AsyncReturnOutcome::Skipped(
            @async_computations.AsyncReturnSkipReason::StaleTask,
          ),
        )
        stale_skipped = stale_skipped + 1
      }
    }
    assert_eq(latest_applied, 1)
    assert_eq(latest_already, 1)
    assert_eq(stale_skipped, 3)
    assert_eq(global_applied_values, ["fan_v4"])
    assert_eq(
      controller.get_global_value("conc_total"),
      Some(@driver.SqlValue::Text("fan_v4")),
    )
    assert_eq(
      controller.get_global_value("conc_mirror"),
      Some(@driver.SqlValue::Text("mirror:fan_v4")),
    )

    // Verify clean pool & transaction drainage
    assert_eq(pg.active_tx_count(), 0)
    assert_eq(pg.in_flight_count(), 0)
  })
}

///|
/// The key of what the computation of `RetryItem.result_val` keeps as `name`.
fn retry_state_key(name : String) -> String {
  @storage.internal_state_key("RetryItem.result_val", Application(name~))
}

///|
fn build_c2_p2_retry_schema() -> @core.Schema raise @core.SchemaError {
  let item = @core.Entity::new("RetryItem", properties=[
    @core.Property::string("mode"),
    @core.Property::string("custom_fk"),
    @core.Property::string(
      "result_val",
      computation=Some(custom_async_spec("retry_item_result_val")),
    ),
    @core.Property::string(
      "badge",
      computation=Some(custom_async_spec("retry_item_badge")),
    ),
  ])
  let audit = @core.Entity::new("RetryAudit", properties=[
    @core.Property::string("tag"),
    @core.Property::int("attempt_no"),
  ])
  let budget = @core.Entity::new("SharedBudget", properties=[
    @core.Property::int("round_no"),
    @core.Property::string("slot"),
    @core.Property::boolean("active"),
  ])
  @core.Schema::new(entities=[item, audit, budget])
}

///|
async fn run_c2_p2_retry_contract_on_driver(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let schema = build_c2_p2_retry_schema()
  let clock = @runtime.ManualClock::new(initial_ms=20_000L)
  let controller = @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    clock~,
  )
  let hook = RetryCommitAuditHook::new()
  controller.register_hook(hook)

  let engine = @async_computations.AsyncComputationEngine::new()

  let observed_attempts : Array[(Int32, @driver.IsolationLevel)] = []
  let fault_mode : Ref[String] = Ref("none")
  let mut remaining_faults = 0

  engine.register(
    @async_computations.AsyncComputationDef::new(
      "prop:RetryItem.result_val",
      @runtime.ComputationTarget::Property(
        entity="RetryItem",
        property="result_val",
      ),
      data_dep_sources=["RetryItem.mode"],
      watched_properties=Map([("RetryItem", ["mode"])]),
      compute=async fn(ctx, host_id) {
        match host_id {
          None => @async_computations.AsyncComputeOutcome::Skip
          Some(rid) => {
            let row = ctx.find_one(
              "RetryItem",
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
            )
            match row {
              None => @async_computations.AsyncComputeOutcome::Skip
              Some(r) => {
                let mode = match r.get("mode") {
                  Some(@driver.SqlValue::Text(s)) => s
                  _ => "ok"
                }
                let custom_fk = match r.get("custom_fk") {
                  Some(@driver.SqlValue::Text(s)) if s.length() > 0 => Some(s)
                  _ => None
                }
                @async_computations.AsyncComputeOutcome::Async(
                  args=json_obj([("mode", Json::string(mode))]),
                  freshness_key=custom_fk,
                )
              }
            }
          }
        }
      },
      async_return=async fn(rctx, result_opt, _args) {
        observed_attempts.push((rctx.attempt, rctx.isolation))
        let res_str = match result_opt {
          Some(Json::String(s)) => s
          _ => "empty"
        }
        // Perform a real transactional write into `_RealDictionary_` so rollback of
        // failed attempts is directly observable via the encapsulated context API
        rctx.comp_ctx.set_internal_state(
          @kernel.Cap::mint(),
          Application(name=res_str + "_attempt_" + rctx.attempt.to_string()),
          @driver.SqlValue::Int(rctx.attempt.to_int64()),
        )

        let fm = fault_mode.val
        if fm == "require_serializable" &&
          rctx.isolation != @driver.IsolationLevel::Serializable {
          raise @runtime.RuntimeError::RequireSerializableRetry(
            reason="async_return requires SERIALIZABLE isolation",
          )
        }
        if fm == "retry_write_conflict" && remaining_faults > 0 {
          remaining_faults = remaining_faults - 1
          raise @runtime.RuntimeError::RetryableWriteConflict(
            reason="simulated write conflict on attempt " +
              rctx.attempt.to_string(),
          )
        }
        if fm == "retry_40001" && remaining_faults > 0 {
          remaining_faults = remaining_faults - 1
          raise @runtime.RuntimeError::Driver(
            @driver.DriverError::RetryableConflict(
              sqlstate=Some("40001"),
              message="simulated 40001 serialization_failure",
            ),
          )
        }
        if fm == "retry_40P01" && remaining_faults > 0 {
          remaining_faults = remaining_faults - 1
          raise @runtime.RuntimeError::Driver(
            @driver.DriverError::RetryableConflict(
              sqlstate=Some("40P01"),
              message="simulated 40P01 deadlock_detected",
            ),
          )
        }
        if fm == "retry_55P03" && remaining_faults > 0 {
          remaining_faults = remaining_faults - 1
          raise @runtime.RuntimeError::Driver(
            @driver.DriverError::RetryableConflict(
              sqlstate=Some("55P03"),
              message="simulated 55P03 lock_not_available",
            ),
          )
        }
        if fm == "always_40001" {
          raise @runtime.RuntimeError::Driver(
            @driver.DriverError::RetryableConflict(
              sqlstate=Some("40001"),
              message="persistent 40001 conflict",
            ),
          )
        }

        @async_computations.AsyncReturnApplyResult::Value(
          @driver.SqlValue::Text(res_str + "_ok_a" + rctx.attempt.to_string()),
        )
      },
    ),
  )

  engine.attach(controller)
  controller.register_computation(@kernel.Cap::mint(), DownstreamPrefixHandle::{
    comp_id: "sync:RetryItem.badge",
    host_entity: "RetryItem",
    source_prop: "result_val",
    target_prop: "badge",
    prefix: "badge:",
  })
  controller.setup()

  let latest_task_id = async fn() -> Int64 {
    let tasks = engine.list_tasks(driver, "prop:RetryItem.result_val")
    assert_true(tasks.length() > 0)
    tasks[tasks.length() - 1].id
  }

  let spawn_success_item = async fn(label : String) -> (String, Int64) {
    let rec = controller
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "RetryItem",
        Map([
          ("mode", @driver.SqlValue::Text(label)),
          ("custom_fk", @driver.SqlValue::Text("")),
        ]),
      )
    let rid = rec.id().unwrap()
    let tid = latest_task_id()
    assert_eq(
      engine.complete_task_as_worker(
        driver,
        "prop:RetryItem.result_val",
        tid,
        Json::string(label),
      ),
      1L,
    )
    (rid, tid)
  }

  // ---------------------------------------------------------------------------
  // 1. RequireSerializableRetry upgrades ReadCommitted -> Serializable cleanly,
  //    rolling back attempt 1 writes with zero leaked rows and single after_commit
  // ---------------------------------------------------------------------------
  let (id_upg, t_upg) = spawn_success_item("upg_case")
  observed_attempts.clear()
  fault_mode.val = "require_serializable"
  let hooks_before_1 = hook.after_commit_calls
  let out_upg = engine.handle_async_return(
    controller,
    "prop:RetryItem.result_val",
    t_upg,
    options=@runtime.DispatchOptions::new(max_retries=3, retry_backoff_ms=[]),
  )
  assert_eq(
    out_upg,
    @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]),
  )
  assert_eq(observed_attempts.length(), 2)
  assert_eq(observed_attempts[0], (1, @driver.IsolationLevel::ReadCommitted))
  assert_eq(observed_attempts[1], (2, @driver.IsolationLevel::Serializable))
  assert_eq(hook.after_commit_calls - hooks_before_1, 1)
  // Attempt 1 audit write must be rolled back; only attempt 2 exists
  assert_eq(
    controller.get_global_value(retry_state_key("upg_case_attempt_1")),
    None,
  )
  assert_eq(
    controller.get_global_value(retry_state_key("upg_case_attempt_2")),
    Some(@driver.SqlValue::Int(2L)),
  )
  let upg_row = controller.find_records(
    "RetryItem",
    match_exp=@storage.MatchExp::Eq("id", @driver.SqlValue::Text(id_upg)),
  )
  assert_eq(
    upg_row[0].get("result_val"),
    Some(@driver.SqlValue::Text("upg_case_ok_a2")),
  )
  assert_eq(
    upg_row[0].get("badge"),
    Some(@driver.SqlValue::Text("badge:upg_case_ok_a2")),
  )
  assert_eq(
    engine.find_task(driver, "prop:RetryItem.result_val", t_upg).unwrap().status,
    @async_computations.AsyncTaskStatus::Applied,
  )

  // ---------------------------------------------------------------------------
  // 2. RequireSerializableRetry with max_retries=0 fails cleanly without swallowing
  //    error and leaves task in Success for subsequent recovery
  // ---------------------------------------------------------------------------
  let (id_upg0, t_upg0) = spawn_success_item("upg_zero_budget")
  observed_attempts.clear()
  fault_mode.val = "require_serializable"
  let hooks_before_2 = hook.after_commit_calls
  let mut got_upg0_exhausted = false
  try {
    let _ = engine.handle_async_return(
      controller,
      "prop:RetryItem.result_val",
      t_upg0,
      options=@runtime.DispatchOptions::new(max_retries=0, retry_backoff_ms=[]),
    )
  } catch {
    @async_computations.AsyncError::Runtime(
      @runtime.RuntimeError::TransactionRetryExhausted(
        attempts=1,
        isolation=@driver.IsolationLevel::Serializable,
        ..
      ),
    ) => got_upg0_exhausted = true
    other =>
      fail(
        "expected TransactionRetryExhausted(attempts=1, Serializable), got: " +
        async_err_to_string(other),
      )
  }
  assert_true(got_upg0_exhausted)
  assert_eq(hook.after_commit_calls, hooks_before_2)
  assert_eq(
    controller.get_global_value(retry_state_key("upg_zero_budget_attempt_1")),
    None,
  )
  assert_eq(
    engine.find_task(driver, "prop:RetryItem.result_val", t_upg0).unwrap().status,
    @async_computations.AsyncTaskStatus::Success,
  )
  // Retry with budget now converges
  observed_attempts.clear()
  assert_eq(
    engine.handle_async_return(
      controller,
      "prop:RetryItem.result_val",
      t_upg0,
      options=@runtime.DispatchOptions::new(max_retries=2, retry_backoff_ms=[]),
    ),
    @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]),
  )
  assert_eq(observed_attempts.length(), 2)
  assert_eq(observed_attempts[1], (2, @driver.IsolationLevel::Serializable))
  let upg0_row = controller.find_records(
    "RetryItem",
    match_exp=@storage.MatchExp::Eq("id", @driver.SqlValue::Text(id_upg0)),
  )
  assert_eq(
    upg0_row[0].get("result_val"),
    Some(@driver.SqlValue::Text("upg_zero_budget_ok_a2")),
  )

  // ---------------------------------------------------------------------------
  // 3. Retryable conflicts (RetryableWriteConflict, 40001, 40P01, 55P03)
  //    roll back cleanly and converge within retry budget
  // ---------------------------------------------------------------------------
  let conflict_cases : Array[(String, Int32)] = [
    ("retry_write_conflict", 1),
    ("retry_40001", 2),
    ("retry_40P01", 1),
    ("retry_55P03", 1),
  ]
  for pair in conflict_cases {
    let (mode, faults) = pair
    let (rid, tid) = spawn_success_item(mode)
    observed_attempts.clear()
    fault_mode.val = mode
    remaining_faults = faults
    let hooks_before_c = hook.after_commit_calls
    let out = engine.handle_async_return(
      controller,
      "prop:RetryItem.result_val",
      tid,
      options=@runtime.DispatchOptions::new(max_retries=4, retry_backoff_ms=[]),
    )
    assert_eq(
      out,
      @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]),
    )
    let expected_attempts = faults + 1
    assert_eq(observed_attempts.length(), expected_attempts)
    assert_eq(hook.after_commit_calls - hooks_before_c, 1)
    for failed_a = 1; failed_a < expected_attempts; failed_a = failed_a + 1 {
      assert_eq(
        controller.get_global_value(
          retry_state_key(mode + "_attempt_" + failed_a.to_string()),
        ),
        None,
      )
    }
    assert_eq(
      controller.get_global_value(
        retry_state_key(mode + "_attempt_" + expected_attempts.to_string()),
      ),
      Some(@driver.SqlValue::Int(expected_attempts.to_int64())),
    )
    let row = controller.find_records(
      "RetryItem",
      match_exp=@storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
    )
    let expected_val = mode + "_ok_a" + expected_attempts.to_string()
    assert_eq(
      row[0].get("result_val"),
      Some(@driver.SqlValue::Text(expected_val)),
    )
    assert_eq(
      row[0].get("badge"),
      Some(@driver.SqlValue::Text("badge:" + expected_val)),
    )
  }

  // ---------------------------------------------------------------------------
  // 4. Late-stage before_commit 40001 conflict rolls back task 'applied' status,
  //    downstream writes, and audit rows, retrying cleanly with single after_commit
  // ---------------------------------------------------------------------------
  let (id_late, t_late) = spawn_success_item("late_bc_40001")
  observed_attempts.clear()
  fault_mode.val = "none"
  hook.fail_before_commit_40001_once = true
  let hooks_before_late = hook.after_commit_calls
  assert_eq(
    engine.handle_async_return(
      controller,
      "prop:RetryItem.result_val",
      t_late,
      options=@runtime.DispatchOptions::new(max_retries=3, retry_backoff_ms=[]),
    ),
    @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]),
  )
  assert_eq(observed_attempts.length(), 2)
  assert_eq(hook.after_commit_calls - hooks_before_late, 1)
  assert_eq(
    controller.get_global_value(retry_state_key("late_bc_40001_attempt_1")),
    None,
  )
  assert_eq(
    controller.get_global_value(retry_state_key("late_bc_40001_attempt_2")),
    Some(@driver.SqlValue::Int(2L)),
  )
  let late_row = controller.find_records(
    "RetryItem",
    match_exp=@storage.MatchExp::Eq("id", @driver.SqlValue::Text(id_late)),
  )
  assert_eq(
    late_row[0].get("result_val"),
    Some(@driver.SqlValue::Text("late_bc_40001_ok_a2")),
  )
  assert_eq(
    late_row[0].get("badge"),
    Some(@driver.SqlValue::Text("badge:late_bc_40001_ok_a2")),
  )

  // ---------------------------------------------------------------------------
  // 5. Retry exhaustion raises structured TransactionRetryExhausted with zero
  //    leaked state and zero after_commit notifications; subsequent call succeeds
  // ---------------------------------------------------------------------------
  let (id_exh, t_exh) = spawn_success_item("exhausted_40001")
  observed_attempts.clear()
  fault_mode.val = "always_40001"
  let hooks_before_exh = hook.after_commit_calls
  let mut got_exhausted = false
  let mut exhausted_attempts = 0
  try {
    let _ = engine.handle_async_return(
      controller,
      "prop:RetryItem.result_val",
      t_exh,
      options=@runtime.DispatchOptions::new(max_retries=2, retry_backoff_ms=[]),
    )
  } catch {
    @async_computations.AsyncError::Runtime(
      @runtime.RuntimeError::TransactionRetryExhausted(attempts~, ..),
    ) => {
      got_exhausted = true
      exhausted_attempts = attempts
    }
    other =>
      fail(
        "expected TransactionRetryExhausted, got: " + async_err_to_string(other),
      )
  }
  assert_true(got_exhausted)
  assert_eq(exhausted_attempts, 3)
  assert_eq(observed_attempts.length(), 3)
  assert_eq(hook.after_commit_calls, hooks_before_exh)
  assert_eq(
    engine.find_task(driver, "prop:RetryItem.result_val", t_exh).unwrap().status,
    @async_computations.AsyncTaskStatus::Success,
  )
  for a = 1; a <= 3; a = a + 1 {
    assert_eq(
      controller.get_global_value(
        retry_state_key("exhausted_40001_attempt_" + a.to_string()),
      ),
      None,
    )
  }
  let exh_row_before = controller.find_records(
    "RetryItem",
    match_exp=@storage.MatchExp::Eq("id", @driver.SqlValue::Text(id_exh)),
  )
  assert_eq(exh_row_before[0].get("result_val"), Some(@driver.SqlValue::Null))

  // Recover cleanly once fault clears
  fault_mode.val = "none"
  assert_eq(
    engine.handle_async_return(
      controller,
      "prop:RetryItem.result_val",
      t_exh,
      options=@runtime.DispatchOptions::new(max_retries=2, retry_backoff_ms=[]),
    ),
    @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]),
  )
  assert_eq(hook.after_commit_calls - hooks_before_exh, 1)
  let exh_row_after = controller.find_records(
    "RetryItem",
    match_exp=@storage.MatchExp::Eq("id", @driver.SqlValue::Text(id_exh)),
  )
  assert_eq(
    exh_row_after[0].get("result_val"),
    Some(@driver.SqlValue::Text("exhausted_40001_ok_a1")),
  )
}

///|
async test "handle_async_return retryable framework transaction (RequireSerializableRetry automatic SERIALIZABLE upgrade, conflict auto-retry & exhaustion, and genuine PG SSI 40001 concurrent retry convergence) on SQLite and PG" {
  // Part 1: SQLite
  let sqlite = @driver.SqliteDriver::open_memory()
  run_c2_p2_retry_contract_on_driver(sqlite)
  @driver.DatabaseDriver::close(sqlite)

  // Part 2: Real PostgreSQL (full retry contract + real PG SSI 40001 write-skew + concurrent upgrade race)
  @driver.with_isolated_pg_db("q06_c2_p2", max_connections=10, async fn(pg) {
    let driver : &@driver.DatabaseDriver = pg
    run_c2_p2_retry_contract_on_driver(driver)

    // Genuine PostgreSQL SSI 40001 write-skew convergence via RequireSerializableRetry
    // upgrade inside concurrent handle_async_return calls (3 rounds)
    let schema = build_c2_p2_retry_schema()
    let clock = @runtime.ManualClock::new(initial_ms=30_000L)
    let controller = @runtime.Controller::new(
      schema,
      driver,
      @kernel.Cap::mint(),
      clock~,
    )
    let hook = RetryCommitAuditHook::new()
    controller.register_hook(hook)
    let engine = @async_computations.AsyncComputationEngine::new()

    let barrier_round : Ref[Int32] = Ref(0)
    let barrier_arrived : Ref[Int32] = Ref(0)
    let round_serializable_calls : Ref[Int32] = Ref(0)
    let same_task_upgrade_mode : Ref[Bool] = Ref(false)
    let same_task_upgrade_serializable_calls : Ref[Int32] = Ref(0)

    engine.register(
      @async_computations.AsyncComputationDef::new(
        "prop:RetryItem.result_val",
        @runtime.ComputationTarget::Property(
          entity="RetryItem",
          property="result_val",
        ),
        data_dep_sources=["RetryItem.mode"],
        watched_properties=Map([("RetryItem", ["mode"])]),
        compute=async fn(ctx, host_id) {
          match host_id {
            None => @async_computations.AsyncComputeOutcome::Skip
            Some(rid) => {
              let row = ctx.find_one(
                "RetryItem",
                @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
              )
              match row {
                None => @async_computations.AsyncComputeOutcome::Skip
                Some(r) => {
                  let custom_fk = match r.get("custom_fk") {
                    Some(@driver.SqlValue::Text(s)) if s.length() > 0 => Some(s)
                    _ => None
                  }
                  @async_computations.AsyncComputeOutcome::Async(
                    args=json_obj([]),
                    freshness_key=custom_fk,
                  )
                }
              }
            }
          }
        },
        async_return=async fn(rctx, result_opt, _args) {
          // Always demand SERIALIZABLE upgrade from ReadCommitted
          if rctx.isolation != @driver.IsolationLevel::Serializable {
            raise @runtime.RuntimeError::RequireSerializableRetry(
              reason="SSI invariant guard requires SERIALIZABLE",
            )
          }
          if same_task_upgrade_mode.val {
            same_task_upgrade_serializable_calls.val = same_task_upgrade_serializable_calls.val +
              1
            @async.sleep(30)
            let v = match result_opt {
              Some(Json::String(s)) => s
              _ => "same_upg"
            }
            return @async_computations.AsyncReturnApplyResult::Value(
              @driver.SqlValue::Text(v),
            )
          }

          round_serializable_calls.val = round_serializable_calls.val + 1
          let round_no = match result_opt {
            Some(j) => json_get_int(j, "round_no")
            None => 0L
          }
          let slot = match result_opt {
            Some(j) => json_get_string(j, "slot")
            None => ""
          }
          let budget = fn(slot : String) {
            @storage.InternalStateSlot::Application(
              name=round_no.to_string() + ":" + slot,
            )
          }
          let s1_val = rctx.comp_ctx.get_internal_state(budget("s1"))
          let s2_val = rctx.comp_ctx.get_internal_state(budget("s2"))
          let mut active_count = 0
          if s1_val == Some(@driver.SqlValue::Text("active")) {
            active_count = active_count + 1
          }
          if s2_val == Some(@driver.SqlValue::Text("active")) {
            active_count = active_count + 1
          }
          // Barrier on first SERIALIZABLE attempt so both concurrent transactions
          // observe the exact same snapshot of 2 active slots and trigger genuine PG 40001.
          if barrier_round.val == round_no.to_int() &&
            rctx.attempt == 2 &&
            barrier_arrived.val < 2 {
            barrier_arrived.val = barrier_arrived.val + 1
            await_other_side("the other delivery", () => {
              barrier_arrived.val >= 2
            })
          }
          if active_count >= 2 {
            rctx.comp_ctx.set_internal_state(
              @kernel.Cap::mint(),
              budget(slot),
              @driver.SqlValue::Text("inactive"),
            )
            @async_computations.AsyncReturnApplyResult::Value(
              @driver.SqlValue::Text("claimed:" + slot),
            )
          } else {
            @async_computations.AsyncReturnApplyResult::Value(
              @driver.SqlValue::Text("deferred:" + slot),
            )
          }
        },
      ),
    )

    engine.attach(controller)
    controller.register_computation(@kernel.Cap::mint(), DownstreamPrefixHandle::{
      comp_id: "sync:RetryItem.badge",
      host_entity: "RetryItem",
      source_prop: "result_val",
      target_prop: "badge",
      prefix: "badge:",
    })
    controller.setup()

    let latest_task_id = async fn() -> Int64 {
      let tasks = engine.list_tasks(driver, "prop:RetryItem.result_val")
      assert_true(tasks.length() > 0)
      tasks[tasks.length() - 1].id
    }

    // 3 rounds of genuine PG SSI 40001 write-skew retry inside handle_async_return
    for r = 1; r <= 3; r = r + 1 {
      controller
      .storage(@kernel.Cap::mint())
      .set_global_value(
        @kernel.Cap::mint(),
        driver,
        retry_state_key(r.to_string() + ":s1"),
        @driver.SqlValue::Text("active"),
      )
      controller
      .storage(@kernel.Cap::mint())
      .set_global_value(
        @kernel.Cap::mint(),
        driver,
        retry_state_key(r.to_string() + ":s2"),
        @driver.SqlValue::Text("active"),
      )

      let item1 = controller
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "RetryItem",
          Map([
            ("mode", @driver.SqlValue::Text("ssi_s1_" + r.to_string())),
            ("custom_fk", @driver.SqlValue::Text("ssi_p1_" + r.to_string())),
          ]),
        )
      let item1_id = item1.id().unwrap()
      let t1 = latest_task_id()
      let _ = engine.complete_task_as_worker(
        driver,
        "prop:RetryItem.result_val",
        t1,
        json_obj([
          ("round_no", Json::number(r.to_double())),
          ("slot", Json::string("s1")),
        ]),
      )

      let item2 = controller
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "RetryItem",
          Map([
            ("mode", @driver.SqlValue::Text("ssi_s2_" + r.to_string())),
            ("custom_fk", @driver.SqlValue::Text("ssi_p2_" + r.to_string())),
          ]),
        )
      let item2_id = item2.id().unwrap()
      let t2 = latest_task_id()
      let _ = engine.complete_task_as_worker(
        driver,
        "prop:RetryItem.result_val",
        t2,
        json_obj([
          ("round_no", Json::number(r.to_double())),
          ("slot", Json::string("s2")),
        ]),
      )

      barrier_round.val = r
      barrier_arrived.val = 0
      round_serializable_calls.val = 0
      let hooks_before_r = hook.after_commit_calls
      let mut out1 : @async_computations.AsyncReturnOutcome? = None
      let mut out2 : @async_computations.AsyncReturnOutcome? = None
      let mut ssi_err : String? = None
      let ssi_opts = @runtime.DispatchOptions::new(
        isolation=@driver.IsolationLevel::ReadCommitted,
        max_retries=6,
        retry_backoff_ms=[2, 5, 10, 20, 40],
      )

      @async.with_task_group(fn(group) {
        group.spawn_bg(async fn() {
          try {
            out1 = Some(
              engine.handle_async_return(
                controller,
                "prop:RetryItem.result_val",
                t1,
                options=ssi_opts,
              ),
            )
          } catch {
            err =>
              if ssi_err is None {
                ssi_err = Some("s1: " + async_err_to_string(err))
              }
          }
        })
        group.spawn_bg(async fn() {
          try {
            out2 = Some(
              engine.handle_async_return(
                controller,
                "prop:RetryItem.result_val",
                t2,
                options=ssi_opts,
              ),
            )
          } catch {
            err =>
              if ssi_err is None {
                ssi_err = Some("s2: " + async_err_to_string(err))
              }
          }
        })
      })

      match ssi_err {
        Some(msg) => fail("PG SSI round " + r.to_string() + " error: " + msg)
        None => ()
      }
      assert_eq(
        out1,
        Some(
          @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]),
        ),
      )
      assert_eq(
        out2,
        Some(
          @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]),
        ),
      )
      // Genuine PostgreSQL SSI 40001 retry must execute SERIALIZABLE body >= 3 times
      assert_true(round_serializable_calls.val >= 3)
      // Exactly 1 SSI budget slot must remain active (zero write-skew!)
      let mut still_active_count = 0
      if controller.get_global_value(retry_state_key(r.to_string() + ":s1")) ==
        Some(@driver.SqlValue::Text("active")) {
        still_active_count = still_active_count + 1
      }
      if controller.get_global_value(retry_state_key(r.to_string() + ":s2")) ==
        Some(@driver.SqlValue::Text("active")) {
        still_active_count = still_active_count + 1
      }
      assert_eq(still_active_count, 1)
      let r1 = controller.find_records(
          "RetryItem",
          match_exp=@storage.MatchExp::Eq(
            "id",
            @driver.SqlValue::Text(item1_id),
          ),
        )[0]
      let r2 = controller.find_records(
          "RetryItem",
          match_exp=@storage.MatchExp::Eq(
            "id",
            @driver.SqlValue::Text(item2_id),
          ),
        )[0]
      let v1 = match r1.get("result_val") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => ""
      }
      let v2 = match r2.get("result_val") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => ""
      }
      let mut claimed = 0
      let mut deferred = 0
      if v1.has_prefix("claimed:") {
        claimed = claimed + 1
      } else if v1.has_prefix("deferred:") {
        deferred = deferred + 1
      }
      if v2.has_prefix("claimed:") {
        claimed = claimed + 1
      } else if v2.has_prefix("deferred:") {
        deferred = deferred + 1
      }
      assert_eq(claimed, 1)
      assert_eq(deferred, 1)
      assert_eq(r1.get("badge"), Some(@driver.SqlValue::Text("badge:" + v1)))
      assert_eq(r2.get("badge"), Some(@driver.SqlValue::Text("badge:" + v2)))
      assert_eq(hook.after_commit_calls - hooks_before_r, 2)
    }

    // Concurrent same-task race combined with RequireSerializableRetry upgrade
    // (verifies FOR UPDATE + SERIALIZABLE 40001 retry converge to 1 Applied + 2 AlreadyHandled)
    same_task_upgrade_mode.val = true
    same_task_upgrade_serializable_calls.val = 0
    let race_item = controller
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "RetryItem",
        Map([
          ("mode", @driver.SqlValue::Text("same_task_upg")),
          ("custom_fk", @driver.SqlValue::Text("same_task_upg_fk")),
        ]),
      )
    let race_item_id = race_item.id().unwrap()
    let t_race = latest_task_id()
    let _ = engine.complete_task_as_worker(
      driver,
      "prop:RetryItem.result_val",
      t_race,
      Json::string("same_task_upgraded_val"),
    )
    let hooks_before_same = hook.after_commit_calls
    let same_outs : Array[@async_computations.AsyncReturnOutcome] = []
    let mut same_err : String? = None
    let race_opts = @runtime.DispatchOptions::new(
      isolation=@driver.IsolationLevel::ReadCommitted,
      max_retries=6,
      retry_backoff_ms=[2, 5, 10, 20, 40],
    )

    @async.with_task_group(fn(group) {
      for _i = 0; _i < 3; _i = _i + 1 {
        group.spawn_bg(async fn() {
          try {
            let out = engine.handle_async_return(
              controller,
              "prop:RetryItem.result_val",
              t_race,
              options=race_opts,
            )
            same_outs.push(out)
          } catch {
            err => same_err = Some(async_err_to_string(err))
          }
        })
      }
    })

    match same_err {
      Some(msg) => fail("same-task upgrade race error: " + msg)
      None => ()
    }
    assert_eq(same_outs.length(), 3)
    let mut upg_applied = 0
    let mut upg_already = 0
    for out in same_outs {
      match out {
        @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]) =>
          upg_applied = upg_applied + 1
        @async_computations.AsyncReturnOutcome::Skipped(
          @async_computations.AsyncReturnSkipReason::AlreadyHandled,
        ) => upg_already = upg_already + 1
        other =>
          fail(
            "same-task upgrade race unexpected outcome: " + outcome_label(other),
          )
      }
    }
    assert_eq(upg_applied, 1)
    assert_eq(upg_already, 2)
    assert_eq(same_task_upgrade_serializable_calls.val, 1)
    assert_eq(hook.after_commit_calls - hooks_before_same, 1)
    let race_after = controller.find_records(
        "RetryItem",
        match_exp=@storage.MatchExp::Eq(
          "id",
          @driver.SqlValue::Text(race_item_id),
        ),
      )[0]
    assert_eq(
      race_after.get("result_val"),
      Some(@driver.SqlValue::Text("same_task_upgraded_val")),
    )
    assert_eq(
      race_after.get("badge"),
      Some(@driver.SqlValue::Text("badge:same_task_upgraded_val")),
    )

    assert_eq(pg.active_tx_count(), 0)
    assert_eq(pg.in_flight_count(), 0)
  })
}
