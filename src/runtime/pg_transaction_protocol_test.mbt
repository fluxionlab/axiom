///|
fn rt_err_str(err : @runtime.RuntimeError) -> String {
  let g : Error = err
  g.to_string()
}

///|
priv struct CapabilityOverrideDriver {
  inner : &@driver.DatabaseDriver
  caps : @driver.DriverCapability
}

///|
impl @driver.DatabaseDriver for CapabilityOverrideDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for CapabilityOverrideDriver with fn capabilities(
  self,
) {
  self.caps
}

///|
impl @driver.DatabaseDriver for CapabilityOverrideDriver with fn query(
  self,
  sql,
  params,
) {
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for CapabilityOverrideDriver with fn execute(
  self,
  sql,
  params,
) {
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for CapabilityOverrideDriver with fn begin_transaction(
  self,
  isolation,
) {
  self.caps.check_isolation(isolation)
  self.inner.begin_transaction(isolation)
}

///|
impl @driver.DatabaseDriver for CapabilityOverrideDriver with fn commit(
  self,
  tx,
) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for CapabilityOverrideDriver with fn rollback(
  self,
  tx,
) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for CapabilityOverrideDriver with fn close(self) {
  self.inner.close()
}

///|
priv struct TestCommitHook {
  mut before_commit_calls : Int32
  mut after_commit_calls : Int32
  mut fail_before_commit_40001_once : Bool
  after_commit_event_ids : Array[String]
  after_commit_mutation_counts : Array[Int32]
}

///|
fn TestCommitHook::new() -> TestCommitHook {
  {
    before_commit_calls: 0,
    after_commit_calls: 0,
    fail_before_commit_40001_once: false,
    after_commit_event_ids: [],
    after_commit_mutation_counts: [],
  }
}

///|
impl @runtime.RuntimeHook for TestCommitHook with fn on_setup(
  _self,
  _storage,
  _driver,
) {
  ()
}

///|
impl @runtime.RuntimeHook for TestCommitHook with fn before_commit(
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
impl @runtime.RuntimeHook for TestCommitHook with fn after_commit(
  self,
  event_id,
  events,
) {
  self.after_commit_calls = self.after_commit_calls + 1
  self.after_commit_event_ids.push(event_id)
  self.after_commit_mutation_counts.push(events.length())
}

///|
impl @runtime.RuntimeHook for TestCommitHook with fn on_async_scheduled(
  _self,
  _ctx,
  _cid,
  _target,
  _host_id,
  _payload,
) {
  ()
}

///|
fn build_retry_test_schema() -> @core.Schema raise @core.SchemaError {
  let audit = @core.Entity::new("AuditItem", properties=[
    @core.Property::string("label"),
    @core.Property::int("attempt_no"),
  ])
  let shift = @core.Entity::new("Shift", properties=[
    @core.Property::int("round_no"),
    @core.Property::string("doctor"),
    @core.Property::boolean("on_call"),
  ])
  let leave_log = @core.Entity::new("LeaveLog", properties=[
    @core.Property::int("round_no"),
    @core.Property::string("doctor"),
  ])
  let record_audit = @core.Interaction::new(
    name="record_audit",
    action=@core.Action::new("record_audit", kind=@core.ActionKind::Create),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "mode",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
      ]),
    ),
  )
  let leave_on_call = @core.Interaction::new(
    name="leave_on_call",
    action=@core.Action::new("leave_on_call", kind=@core.ActionKind::Update),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "round_no",
          @core.PayloadItemType::Scalar(@core.ScalarType::Int),
          required=true,
        ),
        @core.PayloadItem::new(
          "doctor",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
      ]),
    ),
  )
  @core.Schema::new(entities=[audit, shift, leave_log], interactions=[
    record_audit, leave_on_call,
  ])
}

///|
async fn run_retry_contract_on_driver(
  driver : &@driver.DatabaseDriver,
  is_postgres : Bool,
) -> Unit {
  let schema = build_retry_test_schema()
  let clock = @runtime.ManualClock::new(initial_ms=10_000L)
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    clock~,
  )
  let hook = TestCommitHook::new()
  ctrl.register_hook(hook)

  let attempt_counter : Ref[Int32] = Ref(0)
  let seen_isolations : Array[@driver.IsolationLevel] = []

  ctrl.register_action("record_audit", async fn(wctx, ictx) {
    attempt_counter.val = attempt_counter.val + 1
    let cur = attempt_counter.val
    seen_isolations.push(wctx.current_isolation())
    let mode = match ictx.payload.get("mode") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => "ok"
    }
    let fields : Map[String, @driver.SqlValue] = Map([])
    fields.set(
      "label",
      @driver.SqlValue::Text(mode + "_attempt_" + cur.to_string()),
    )
    fields.set("attempt_no", @driver.SqlValue::Int(cur.to_int64()))
    let _ = wctx.create_fact("AuditItem", fields)

    if mode == "retry_40001" && cur < 3 {
      raise @runtime.RuntimeError::Driver(
        @driver.DriverError::RetryableConflict(
          sqlstate=Some("40001"),
          message="simulated serialization failure on attempt " +
            cur.to_string(),
        ),
      )
    }
    if mode == "retry_40P01" && cur < 2 {
      raise @runtime.RuntimeError::Driver(
        @driver.DriverError::RetryableConflict(
          sqlstate=Some("40P01"),
          message="simulated deadlock_detected",
        ),
      )
    }
    if mode == "retry_55P03" && cur < 2 {
      raise @runtime.RuntimeError::Driver(
        @driver.DriverError::RetryableConflict(
          sqlstate=Some("55P03"),
          message="simulated lock_not_available",
        ),
      )
    }
    if mode == "retry_write_conflict" && cur < 2 {
      raise @runtime.RuntimeError::RetryableWriteConflict(
        reason="simulated concurrent find-then-create conflict",
      )
    }
    if mode == "upgrade_serializable" &&
      wctx.current_isolation() != @driver.IsolationLevel::Serializable {
      raise @runtime.RuntimeError::RequireSerializableRetry(
        reason="entity replace requires serializable isolation",
      )
    }
    if mode == "always_40001" {
      raise @runtime.RuntimeError::Driver(
        @driver.DriverError::RetryableConflict(
          sqlstate=Some("40001"),
          message="persistent serialization failure",
        ),
      )
    }
  })

  ctrl.setup()

  // 1. DriverCapability enforcement: requesting Serializable or RequireSerializableRetry
  //    on a driver with supports_serializable=false (or supports_transactions=false)
  //    must raise Driver(TransactionCapability) without silently downgrading.
  if !is_postgres {
    let no_ser_driver : CapabilityOverrideDriver = {
      inner: driver,
      caps: { ..driver.capabilities(), supports_serializable: false, },
    }
    let no_ser_ctrl = @runtime.Controller::new(
      schema,
      no_ser_driver,
      @kernel.Cap::mint(),
      clock~,
    )
    let no_ser_runs : Ref[Int32] = Ref(0)
    no_ser_ctrl.register_action("record_audit", async fn(wctx, ictx) {
      no_ser_runs.val = no_ser_runs.val + 1
      let mode = match ictx.payload.get("mode") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => "ok"
      }
      let _ = wctx.create_fact(
        "AuditItem",
        Map([
          ("label", @driver.SqlValue::Text("no_ser_" + mode)),
          ("attempt_no", @driver.SqlValue::Int(1L)),
        ]),
      )
      if mode == "upgrade_serializable" {
        raise @runtime.RuntimeError::RequireSerializableRetry(
          reason="requires serializable",
        )
      }
    })
    let mut got_ser_cap_err = false
    try {
      let _ = no_ser_ctrl.dispatch(
        "record_audit",
        @runtime.InteractionContext::new(
          payload=Map([("mode", @driver.SqlValue::Text("ok"))]),
        ),
        options=@runtime.DispatchOptions::new(
          isolation=@driver.IsolationLevel::Serializable,
          retry_backoff_ms=[],
        ),
      )
    } catch {
      @runtime.RuntimeError::Driver(
        @driver.DriverError::TransactionCapability(_),
      ) => got_ser_cap_err = true
      other =>
        fail(
          "expected TransactionCapability when supports_serializable=false, got: " +
          rt_err_str(other),
        )
    }
    assert_true(got_ser_cap_err)
    assert_eq(no_ser_runs.val, 0)

    let mut got_upgrade_cap_err = false
    try {
      let _ = no_ser_ctrl.dispatch(
        "record_audit",
        @runtime.InteractionContext::new(
          payload=Map([("mode", @driver.SqlValue::Text("upgrade_serializable"))]),
        ),
        options=@runtime.DispatchOptions::new(max_retries=3, retry_backoff_ms=[]),
      )
    } catch {
      @runtime.RuntimeError::Driver(
        @driver.DriverError::TransactionCapability(_),
      ) => got_upgrade_cap_err = true
      other =>
        fail(
          "expected TransactionCapability on RequireSerializableRetry when supports_serializable=false, got: " +
          rt_err_str(other),
        )
    }
    assert_true(got_upgrade_cap_err)
    assert_eq(no_ser_runs.val, 1)
    assert_eq(ctrl.find_records("AuditItem").length(), 0)

    let no_tx_driver : CapabilityOverrideDriver = {
      inner: driver,
      caps: { ..driver.capabilities(), supports_transactions: false, },
    }
    let no_tx_ctrl = @runtime.Controller::new(
      schema,
      no_tx_driver,
      @kernel.Cap::mint(),
      clock~,
    )
    let mut got_tx_cap_err = false
    try {
      let _ = no_tx_ctrl.dispatch(
        "record_audit",
        @runtime.InteractionContext::new(
          payload=Map([("mode", @driver.SqlValue::Text("ok"))]),
        ),
      )
    } catch {
      @runtime.RuntimeError::Driver(
        @driver.DriverError::TransactionCapability(_),
      ) => got_tx_cap_err = true
      other =>
        fail(
          "expected TransactionCapability when supports_transactions=false, got: " +
          rt_err_str(other),
        )
    }
    assert_true(got_tx_cap_err)
  }

  // 2. Retry on 40001 / 40P01 / 55P03 / RetryableWriteConflict: zero leaked writes & events
  let cases = [
    ("retry_40001", 3),
    ("retry_40P01", 2),
    ("retry_55P03", 2),
    ("retry_write_conflict", 2),
  ]
  let mut expected_total_rows = 0
  let mut expected_after_commits = 0
  for pair in cases {
    let (mode, expected_attempts) = pair
    attempt_counter.val = 0
    let res = ctrl.dispatch(
      "record_audit",
      @runtime.InteractionContext::new(
        payload=Map([("mode", @driver.SqlValue::Text(mode))]),
      ),
      options=@runtime.DispatchOptions::new(max_retries=4, retry_backoff_ms=[]),
    )
    assert_eq(res.attempts, expected_attempts)
    assert_eq(res.isolation, @driver.IsolationLevel::ReadCommitted)
    assert_eq(res.outcome, None)
    // Verify mutations ONLY contain the single committed attempt (1 event + 1 AuditItem)
    let mut audit_mut_count = 0
    let mut committed_label = ""
    for ev in res.mutations {
      if ev.record_name == "AuditItem" {
        audit_mut_count = audit_mut_count + 1
        match ev.record {
          Some(rec) =>
            match rec.get("label") {
              Some(@driver.SqlValue::Text(s)) => committed_label = s
              _ => ()
            }
          None => ()
        }
      }
    }
    assert_eq(audit_mut_count, 1)
    assert_eq(
      committed_label,
      mode + "_attempt_" + expected_attempts.to_string(),
    )
    expected_total_rows = expected_total_rows + 1
    expected_after_commits = expected_after_commits + 1
    assert_eq(hook.after_commit_calls, expected_after_commits)
    let rows = ctrl.find_records("AuditItem")
    assert_eq(rows.length(), expected_total_rows)
    // Confirm failed attempt rows were rolled back and never persisted
    let leaked = ctrl.find_records(
      "AuditItem",
      match_exp=@storage.MatchExp::Eq(
        "label",
        @driver.SqlValue::Text(mode + "_attempt_1"),
      ),
    )
    assert_eq(leaked.length(), 0)
  }

  // 3. RequireSerializableRetry upgrades isolation from ReadCommitted -> Serializable
  //    on both SQLite and PostgreSQL (both advertise supports_serializable=true),
  //    rolling back attempt 1 cleanly with zero leaked rows/events.
  attempt_counter.val = 0
  seen_isolations.clear()
  let res_upg = ctrl.dispatch(
    "record_audit",
    @runtime.InteractionContext::new(
      payload=Map([("mode", @driver.SqlValue::Text("upgrade_serializable"))]),
    ),
    options=@runtime.DispatchOptions::new(max_retries=3, retry_backoff_ms=[]),
  )
  assert_eq(res_upg.attempts, 2)
  assert_eq(res_upg.isolation, @driver.IsolationLevel::Serializable)
  assert_eq(seen_isolations.length(), 2)
  assert_eq(seen_isolations[0], @driver.IsolationLevel::ReadCommitted)
  assert_eq(seen_isolations[1], @driver.IsolationLevel::Serializable)
  expected_total_rows = expected_total_rows + 1
  expected_after_commits = expected_after_commits + 1
  assert_eq(ctrl.find_records("AuditItem").length(), expected_total_rows)
  assert_eq(hook.after_commit_calls, expected_after_commits)
  let leaked_upg = ctrl.find_records(
    "AuditItem",
    match_exp=@storage.MatchExp::Eq(
      "label",
      @driver.SqlValue::Text("upgrade_serializable_attempt_1"),
    ),
  )
  assert_eq(leaked_upg.length(), 0)

  // 4. Late-stage before_commit 40001 conflict: discards all staged events from attempt 1
  attempt_counter.val = 0
  hook.fail_before_commit_40001_once = true
  let res_late = ctrl.dispatch(
    "record_audit",
    @runtime.InteractionContext::new(
      payload=Map([("mode", @driver.SqlValue::Text("ok"))]),
    ),
    options=@runtime.DispatchOptions::new(max_retries=3, retry_backoff_ms=[]),
  )
  assert_eq(res_late.attempts, 2)
  let mut late_audit_muts = 0
  for ev in res_late.mutations {
    if ev.record_name == "AuditItem" {
      late_audit_muts = late_audit_muts + 1
    }
  }
  assert_eq(late_audit_muts, 1)
  expected_total_rows = expected_total_rows + 1
  expected_after_commits = expected_after_commits + 1
  assert_eq(ctrl.find_records("AuditItem").length(), expected_total_rows)
  assert_eq(hook.after_commit_calls, expected_after_commits)
  assert_eq(
    hook.after_commit_mutation_counts[hook.after_commit_mutation_counts.length() -
    1],
    res_late.mutations.length(),
  )

  // 5. TransactionRetryExhausted: max_retries=2 => 3 total attempts, zero leaked rows/hooks
  attempt_counter.val = 0
  let mut got_exhausted = false
  let mut exhausted_attempts = 0
  try {
    let _ = ctrl.dispatch(
      "record_audit",
      @runtime.InteractionContext::new(
        payload=Map([("mode", @driver.SqlValue::Text("always_40001"))]),
      ),
      options=@runtime.DispatchOptions::new(max_retries=2, retry_backoff_ms=[]),
    )
  } catch {
    @runtime.RuntimeError::TransactionRetryExhausted(attempts~, ..) => {
      got_exhausted = true
      exhausted_attempts = attempts
    }
    other =>
      fail("expected TransactionRetryExhausted, got: " + rt_err_str(other))
  }
  assert_true(got_exhausted)
  assert_eq(exhausted_attempts, 3)
  assert_eq(attempt_counter.val, 3)
  assert_eq(ctrl.find_records("AuditItem").length(), expected_total_rows)
  assert_eq(hook.after_commit_calls, expected_after_commits)
}

///|
async test "Controller.dispatch configurable isolation, conflict auto-retry with zero leaked writes/events, TransactionRetryExhausted, and real PG SERIALIZABLE write-skew convergence (>=5 rounds)" {
  // Part 1: SQLite
  let sqlite = @driver.SqliteDriver::open_memory()
  run_retry_contract_on_driver(sqlite, false)
  @driver.DatabaseDriver::close(sqlite)

  // Part 2: Real PostgreSQL (contract suite + 6-round real SERIALIZABLE write-skew race)
  @driver.with_isolated_pg_db("c3_r1_retry", max_connections=10, async fn(pg) {
    run_retry_contract_on_driver(pg, true)

    // Real PostgreSQL SERIALIZABLE write-skew automatic retry convergence (6 rounds)
    let schema = build_retry_test_schema()
    let clock = @runtime.ManualClock::new(initial_ms=20_000L)
    let ctrl = @runtime.Controller::new(schema, pg, @kernel.Cap::mint(), clock~)
    let hook = TestCommitHook::new()
    ctrl.register_hook(hook)

    let barrier_arrived : Ref[Int32] = Ref(0)
    let barrier_round : Ref[Int32] = Ref(0)
    let round_action_calls : Ref[Int32] = Ref(0)

    ctrl.register_action("leave_on_call", async fn(wctx, ictx) {
      assert_eq(wctx.current_isolation(), @driver.IsolationLevel::Serializable)
      round_action_calls.val = round_action_calls.val + 1
      let round_no = match ictx.payload.get("round_no") {
        Some(@driver.SqlValue::Int(i)) => i
        _ => 0L
      }
      let doctor = match ictx.payload.get("doctor") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => ""
      }
      let active = wctx.find_records(
        "Shift",
        match_exp=@storage.MatchExp::And(
          @storage.MatchExp::Eq("round_no", @driver.SqlValue::Int(round_no)),
          @storage.MatchExp::Eq("on_call", @driver.SqlValue::Bool(true)),
        ),
      )
      if active.length() < 2 {
        raise @runtime.RuntimeError::admission_denied(
          interaction="leave_on_call",
          condition="min_one_doctor_on_call",
          reason="cannot leave: fewer than 2 doctors on call",
        )
      }
      if barrier_round.val == round_no.to_int() && barrier_arrived.val < 2 {
        barrier_arrived.val = barrier_arrived.val + 1
        // Neither writes before both have read, however long the other takes on a
        // busy machine. If it does not come at all, that is the failure reported.
        let mut spins = 0
        while barrier_arrived.val < 2 {
          if spins >= 30_000 {
            raise @runtime.RuntimeError::ActionFailed(
              interaction="leave_on_call",
              message="the other dispatch did not come to read, so there is no race to judge",
            )
          }
          @async.sleep(1)
          spins = spins + 1
        }
      }
      let _ = wctx.update_fact(
        "Shift",
        @storage.MatchExp::And(
          @storage.MatchExp::Eq("round_no", @driver.SqlValue::Int(round_no)),
          @storage.MatchExp::Eq("doctor", @driver.SqlValue::Text(doctor)),
        ),
        Map([("on_call", @driver.SqlValue::Bool(false))]),
      )
      let log_fields : Map[String, @driver.SqlValue] = Map([])
      log_fields.set("round_no", @driver.SqlValue::Int(round_no))
      log_fields.set("doctor", @driver.SqlValue::Text(doctor))
      let _ = wctx.create_fact("LeaveLog", log_fields)
    })

    ctrl.setup()

    let rounds = 6
    let mut retried_rounds = 0
    for r = 1; r <= rounds; r = r + 1 {
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "Shift",
          Map([
            ("round_no", @driver.SqlValue::Int(r.to_int64())),
            ("doctor", @driver.SqlValue::Text("doc_a")),
            ("on_call", @driver.SqlValue::Bool(true)),
          ]),
        )
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "Shift",
          Map([
            ("round_no", @driver.SqlValue::Int(r.to_int64())),
            ("doctor", @driver.SqlValue::Text("doc_b")),
            ("on_call", @driver.SqlValue::Bool(true)),
          ]),
        )
      barrier_round.val = r
      barrier_arrived.val = 0
      round_action_calls.val = 0
      let hooks_before = hook.after_commit_calls

      let mut ok_count = 0
      let mut denied_count = 0
      let mut unexpected_err : String? = None

      let run_doc = async fn(doc_name : String) -> Unit {
        try {
          let _ = ctrl.dispatch(
            "leave_on_call",
            @runtime.InteractionContext::new(
              payload=Map([
                ("round_no", @driver.SqlValue::Int(r.to_int64())),
                ("doctor", @driver.SqlValue::Text(doc_name)),
              ]),
            ),
            options=@runtime.DispatchOptions::new(
              isolation=@driver.IsolationLevel::Serializable,
              max_retries=5,
              retry_backoff_ms=[2, 5, 10, 20, 40],
            ),
          )
          ok_count = ok_count + 1
        } catch {
          @runtime.RuntimeError::AdmissionDenied(..) =>
            denied_count = denied_count + 1
          @runtime.RuntimeError::ActionFailed(message~, ..) =>
            unexpected_err = Some(doc_name + ": " + message)
          other => unexpected_err = Some(doc_name + ": " + rt_err_str(other))
        }
      }

      @async.with_task_group(fn(group) {
        group.spawn_bg(async fn() { run_doc("doc_a") })
        group.spawn_bg(async fn() { run_doc("doc_b") })
      })

      match unexpected_err {
        Some(msg) =>
          fail("round " + r.to_string() + " unexpected error: " + msg)
        None => ()
      }
      assert_eq(ok_count, 1)
      assert_eq(denied_count, 1)
      // Genuine PostgreSQL SSI 40001 retry must execute the action at least 3 times (2 initial + >=1 retry)
      assert_true(round_action_calls.val >= 3)
      retried_rounds = retried_rounds + 1

      let remaining = ctrl.find_records(
        "Shift",
        match_exp=@storage.MatchExp::And(
          @storage.MatchExp::Eq("round_no", @driver.SqlValue::Int(r.to_int64())),
          @storage.MatchExp::Eq("on_call", @driver.SqlValue::Bool(true)),
        ),
      )
      assert_eq(remaining.length(), 1)
      let logs = ctrl.find_records(
        "LeaveLog",
        match_exp=@storage.MatchExp::Eq(
          "round_no",
          @driver.SqlValue::Int(r.to_int64()),
        ),
      )
      assert_eq(logs.length(), 1)
      assert_eq(hook.after_commit_calls - hooks_before, 1)
    }
    assert_eq(retried_rounds, rounds)
    assert_eq(pg.active_tx_count(), 0)
  })
}

///|
fn build_admission_snapshot_schema() -> @core.Schema raise @core.SchemaError {
  let inventory = @core.Entity::new("Inventory", properties=[
    @core.Property::string("sku"),
    @core.Property::int("stock"),
  ])
  let reservation = @core.Entity::new("Reservation", properties=[
    @core.Property::string("item_id"),
    @core.Property::string("buyer"),
  ])
  let voucher = @core.Entity::new("Voucher", properties=[
    @core.Property::string("batch"),
    @core.Property::string("status"),
  ])
  let claim = @core.Entity::new("Claim", properties=[
    @core.Property::string("voucher_id"),
    @core.Property::string("claimer"),
  ])

  let reserve_item = @core.Interaction::new(
    name="reserve_item",
    action=@core.Action::new("reserve_item", kind=@core.ActionKind::Update),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "item_id",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
        @core.PayloadItem::new(
          "buyer",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
      ]),
    ),
    admission_snapshot=Some(
      @core.AdmissionSnapshot::new([
        @core.AdmissionLockMode::RecordLock(
          record_name="Inventory",
          id_path="payload.item_id",
          attribute_query=["id", "sku", "stock"],
        ),
      ]),
    ),
    conditions=Some(
      @core.Conditions::and_(
        @core.Conditions::single(
          @core.Condition::new(
            "verify_snapshot_sealed",
            handler_name=Some("verify_snapshot_sealed"),
          ),
        ),
        @core.Conditions::single(
          @core.Condition::new("has_stock", handler_name=Some("has_stock")),
        ),
      ),
    ),
  )

  let claim_voucher = @core.Interaction::new(
    name="claim_voucher",
    action=@core.Action::new("claim_voucher", kind=@core.ActionKind::Update),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "claimer",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
      ]),
    ),
    conditions=Some(
      @core.Conditions::single(
        @core.Condition::new(
          "has_available_voucher",
          handler_name=Some("has_available_voucher"),
          admission_snapshot=Some(
            @core.AdmissionSnapshot::new([
              @core.AdmissionLockMode::MatchLock(
                record_name="Voucher",
                match_exp=@core.BoolExp::atom(
                  "status",
                  @core.MatchOp::eq(Json::string("available")),
                ),
                attribute_query=["id", "batch", "status"],
              ),
            ]),
          ),
        ),
      ),
    ),
  )

  @core.Schema::new(entities=[inventory, reservation, voucher, claim], interactions=[
    reserve_item, claim_voucher,
  ])
}

///|
fn register_admission_handlers(
  ctrl : @runtime.Controller,
  action_delay_ms : Int32,
) -> Unit raise {
  ctrl.register_condition("verify_snapshot_sealed", fn(cctx) raise {
    assert_true(cctx.snapshot().is_sealed())
    let mut put_rejected = false
    cctx
    .snapshot()
    .put(
      "Inventory",
      @storage.Record::new(
        fields=Map([("id", @driver.SqlValue::Text("forged"))]),
      ),
    ) catch {
      @runtime.RuntimeError::Unsupported(_) => put_rejected = true
      _ => ()
    }
    assert_true(put_rejected)
    match cctx.interaction_ctx.payload.get("item_id") {
      Some(@driver.SqlValue::Text(iid)) =>
        match cctx.get_locked_record("Inventory", iid) {
          Some(rec) => rec.fields.set("stock", @driver.SqlValue::Int(999L))
          None => ()
        }
      _ => ()
    }
    true
  })

  ctrl.register_condition("has_stock", fn(cctx) {
    let item_id = match cctx.interaction_ctx.payload.get("item_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => return false
    }
    match cctx.get_locked_record("Inventory", item_id) {
      Some(rec) =>
        match rec.get("stock") {
          Some(@driver.SqlValue::Int(s)) => s >= 1L && s != 999L
          _ => false
        }
      None => false
    }
  })

  ctrl.register_action("reserve_item", async fn(wctx, ictx) {
    let item_id = match ictx.payload.get("item_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let buyer = match ictx.payload.get("buyer") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    if action_delay_ms > 0 {
      @async.sleep(action_delay_ms)
    }
    let rec = wctx.find_one(
      "Inventory",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(item_id)),
    )
    let cur_stock = match rec {
      Some(r) =>
        match r.get("stock") {
          Some(@driver.SqlValue::Int(s)) => s
          _ => 0L
        }
      None => 0L
    }
    let _ = wctx.update_fact(
      "Inventory",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(item_id)),
      Map([("stock", @driver.SqlValue::Int(cur_stock - 1L))]),
    )
    let _ = wctx.create_fact(
      "Reservation",
      Map([
        ("item_id", @driver.SqlValue::Text(item_id)),
        ("buyer", @driver.SqlValue::Text(buyer)),
      ]),
    )
  })

  ctrl.register_condition("has_available_voucher", fn(cctx) raise {
    assert_true(cctx.snapshot().is_sealed())
    cctx.get_locked_records("Voucher").length() > 0
  })

  ctrl.register_action("claim_voucher", async fn(wctx, ictx) {
    let claimer = match ictx.payload.get("claimer") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    if action_delay_ms > 0 {
      @async.sleep(action_delay_ms)
    }
    let avail = wctx.find_records(
      "Voucher",
      match_exp=@storage.MatchExp::Eq(
        "status",
        @driver.SqlValue::Text("available"),
      ),
    )
    assert_true(avail.length() > 0)
    let vid = avail[0].id().unwrap()
    let _ = wctx.update_fact(
      "Voucher",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(vid)),
      Map([("status", @driver.SqlValue::Text("claimed"))]),
    )
    let _ = wctx.create_fact(
      "Claim",
      Map([
        ("voucher_id", @driver.SqlValue::Text(vid)),
        ("claimer", @driver.SqlValue::Text(claimer)),
      ]),
    )
  })
}

///|
async test "AdmissionSnapshot RecordLock & MatchLock (PostgreSQL FOR UPDATE) stabilizing admission reads before conditions on SQLite & PostgreSQL" {
  // Part 1: SQLite sequential snapshot locking, sealing, defensive copy, and admission denial
  let sqlite = @driver.SqliteDriver::open_memory()
  let schema = build_admission_snapshot_schema()
  let s_ctrl = @runtime.Controller::new(schema, sqlite, @kernel.Cap::mint())
  register_admission_handlers(s_ctrl, 0)
  s_ctrl.setup()

  let item = s_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Inventory",
      Map([
        ("sku", @driver.SqlValue::Text("SKU-1")),
        ("stock", @driver.SqlValue::Int(1L)),
      ]),
    )
  let item_id = item.id().unwrap()
  let _ = s_ctrl.dispatch(
    "reserve_item",
    @runtime.InteractionContext::new(
      payload=Map([
        ("item_id", @driver.SqlValue::Text(item_id)),
        ("buyer", @driver.SqlValue::Text("alice")),
      ]),
    ),
  )
  let mut denied = false
  try {
    let _ = s_ctrl.dispatch(
      "reserve_item",
      @runtime.InteractionContext::new(
        payload=Map([
          ("item_id", @driver.SqlValue::Text(item_id)),
          ("buyer", @driver.SqlValue::Text("bob")),
        ]),
      ),
    )
  } catch {
    @runtime.RuntimeError::AdmissionDenied(condition="has_stock", ..) =>
      denied = true
    other =>
      fail("expected AdmissionDenied(has_stock), got: " + rt_err_str(other))
  }
  assert_true(denied)
  assert_eq(s_ctrl.find_records("Reservation").length(), 1)

  let _ = s_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Voucher",
      Map([
        ("batch", @driver.SqlValue::Text("b1")),
        ("status", @driver.SqlValue::Text("available")),
      ]),
    )
  let _ = s_ctrl.dispatch(
    "claim_voucher",
    @runtime.InteractionContext::new(
      payload=Map([("claimer", @driver.SqlValue::Text("u1"))]),
    ),
  )
  let mut voucher_denied = false
  try {
    let _ = s_ctrl.dispatch(
      "claim_voucher",
      @runtime.InteractionContext::new(
        payload=Map([("claimer", @driver.SqlValue::Text("u2"))]),
      ),
    )
  } catch {
    @runtime.RuntimeError::AdmissionDenied(
      condition="has_available_voucher",
      ..
    ) => voucher_denied = true
    other =>
      fail(
        "expected AdmissionDenied(has_available_voucher), got: " +
        rt_err_str(other),
      )
  }
  assert_true(voucher_denied)
  assert_eq(s_ctrl.find_records("Claim").length(), 1)
  @driver.DatabaseDriver::close(sqlite)

  // Part 2: Real PostgreSQL concurrent multi-connection RecordLock & MatchLock FOR UPDATE
  @driver.with_isolated_pg_db("c3_r2_admission", max_connections=10, async fn(
    pg,
  ) {
    let pg_ctrl = @runtime.Controller::new(schema, pg, @kernel.Cap::mint())
    register_admission_handlers(pg_ctrl, 20)
    pg_ctrl.setup()

    // 6 concurrent RecordLock rounds under READ COMMITTED: never oversells stock=1
    for r = 1; r <= 6; r = r + 1 {
      let inv = pg_ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "Inventory",
          Map([
            ("sku", @driver.SqlValue::Text("PG-SKU-" + r.to_string())),
            ("stock", @driver.SqlValue::Int(1L)),
          ]),
        )
      let iid = inv.id().unwrap()
      let mut ok_n = 0
      let mut denied_n = 0
      let mut err_msg : String? = None

      let try_buy = async fn(buyer : String) -> Unit {
        try {
          let _ = pg_ctrl.dispatch(
            "reserve_item",
            @runtime.InteractionContext::new(
              payload=Map([
                ("item_id", @driver.SqlValue::Text(iid)),
                ("buyer", @driver.SqlValue::Text(buyer)),
              ]),
            ),
            options=@runtime.DispatchOptions::new(
              isolation=@driver.IsolationLevel::ReadCommitted,
            ),
          )
          ok_n = ok_n + 1
        } catch {
          @runtime.RuntimeError::AdmissionDenied(condition="has_stock", ..) =>
            denied_n = denied_n + 1
          other => err_msg = Some(buyer + ": " + rt_err_str(other))
        }
      }

      @async.with_task_group(fn(group) {
        group.spawn_bg(async fn() { try_buy("buyer_a") })
        group.spawn_bg(async fn() { try_buy("buyer_b") })
      })

      match err_msg {
        Some(m) => fail("RecordLock round " + r.to_string() + ": " + m)
        None => ()
      }
      assert_eq(ok_n, 1)
      assert_eq(denied_n, 1)
      let updated = pg_ctrl.find_one(
        "Inventory",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(iid)),
      )
      assert_eq(updated.unwrap().get("stock"), Some(@driver.SqlValue::Int(0L)))
      let res_rows = pg_ctrl.find_records(
        "Reservation",
        match_exp=@storage.MatchExp::Eq("item_id", @driver.SqlValue::Text(iid)),
      )
      assert_eq(res_rows.length(), 1)
    }

    // 5 concurrent MatchLock rounds under READ COMMITTED: never double-claims single available voucher
    for r = 1; r <= 5; r = r + 1 {
      let _ = pg_ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "Voucher",
          Map([
            ("batch", @driver.SqlValue::Text("batch_" + r.to_string())),
            ("status", @driver.SqlValue::Text("available")),
          ]),
        )
      let mut ok_n = 0
      let mut denied_n = 0
      let mut err_msg : String? = None

      let try_claim = async fn(claimer : String) -> Unit {
        try {
          let _ = pg_ctrl.dispatch(
            "claim_voucher",
            @runtime.InteractionContext::new(
              payload=Map([("claimer", @driver.SqlValue::Text(claimer))]),
            ),
            options=@runtime.DispatchOptions::new(
              isolation=@driver.IsolationLevel::ReadCommitted,
            ),
          )
          ok_n = ok_n + 1
        } catch {
          @runtime.RuntimeError::AdmissionDenied(
            condition="has_available_voucher",
            ..
          ) => denied_n = denied_n + 1
          other => err_msg = Some(claimer + ": " + rt_err_str(other))
        }
      }

      @async.with_task_group(fn(group) {
        group.spawn_bg(async fn() { try_claim("c_a_" + r.to_string()) })
        group.spawn_bg(async fn() { try_claim("c_b_" + r.to_string()) })
      })

      match err_msg {
        Some(m) => fail("MatchLock round " + r.to_string() + ": " + m)
        None => ()
      }
      assert_eq(ok_n, 1)
      assert_eq(denied_n, 1)
    }
    assert_eq(pg_ctrl.find_records("Claim").length(), 5)
    assert_eq(pg.active_tx_count(), 0)
  })
}

///|
fn build_idempotency_test_schema() -> @core.Schema raise @core.SchemaError {
  let order = @core.Entity::new(
    "Order",
    properties=[
      @core.Property::string("code"),
      @core.Property::int("amount"),
      @core.Property::timestamp("created_at"),
    ],
    retention=Some(
      @core.EntityRetention::Ttl(
        partition_by=[],
        ttl=@core.RetentionTtl::new(
          timestamp_property="created_at",
          max_age_ms=100_000L,
        ),
      ),
    ),
  )

  let es_a = @core.EventSource::new(
    "pay_a",
    @core.interaction_event_entity_name,
    idempotency=Some(
      @core.IdempotencySpec::new(
        "payload.req_id",
        scope=@core.IdempotencyScope::EventSourceScope,
      ),
    ),
  )
  let es_b = @core.EventSource::new(
    "pay_b",
    @core.interaction_event_entity_name,
    idempotency=Some(
      @core.IdempotencySpec::new(
        "payload.req_id",
        scope=@core.IdempotencyScope::EventSourceScope,
      ),
    ),
  )
  let es_int_1 = @core.EventSource::new(
    "approve_v1",
    @core.interaction_event_entity_name,
    idempotency=Some(
      @core.IdempotencySpec::new(
        "payload.req_id",
        scope=@core.IdempotencyScope::InteractionScope,
      ),
    ),
    idempotency_interaction_key=Some("approve_order"),
  )
  let es_int_2 = @core.EventSource::new(
    "approve_v2",
    @core.interaction_event_entity_name,
    idempotency=Some(
      @core.IdempotencySpec::new(
        "payload.req_id",
        scope=@core.IdempotencyScope::InteractionScope,
      ),
    ),
    idempotency_interaction_key=Some("approve_order"),
  )

  let pay_a = @core.Interaction::new(
    name="pay_a",
    action=@core.Action::new("pay_a", kind=@core.ActionKind::Create),
    idempotency=Some(
      @core.IdempotencySpec::new(
        "payload.req_id",
        scope=@core.IdempotencyScope::EventSourceScope,
      ),
    ),
    conditions=Some(
      @core.Conditions::single(
        @core.Condition::new("allow_pay", handler_name=Some("allow_pay")),
      ),
    ),
  )
  let pay_b = @core.Interaction::new(
    name="pay_b",
    action=@core.Action::new("pay_b", kind=@core.ActionKind::Create),
    idempotency=Some(
      @core.IdempotencySpec::new(
        "payload.req_id",
        scope=@core.IdempotencyScope::EventSourceScope,
      ),
    ),
  )
  let approve_v1 = @core.Interaction::new(
    name="approve_v1",
    action=@core.Action::new("approve_v1", kind=@core.ActionKind::Create),
    idempotency=Some(
      @core.IdempotencySpec::new(
        "payload.req_id",
        scope=@core.IdempotencyScope::InteractionScope,
      ),
    ),
  )
  let approve_v2 = @core.Interaction::new(
    name="approve_v2",
    action=@core.Action::new("approve_v2", kind=@core.ActionKind::Create),
    idempotency=Some(
      @core.IdempotencySpec::new(
        "payload.req_id",
        scope=@core.IdempotencyScope::InteractionScope,
      ),
    ),
  )
  let custom_web = @core.Interaction::new(
    name="custom_web",
    action=@core.Action::new("custom_web", kind=@core.ActionKind::Create),
    idempotency=Some(
      @core.IdempotencySpec::new(
        "metadata.idem_key",
        scope=@core.IdempotencyScope::CustomScope("orders_custom_ns"),
      ),
    ),
  )
  let custom_api = @core.Interaction::new(
    name="custom_api",
    action=@core.Action::new("custom_api", kind=@core.ActionKind::Create),
    idempotency=Some(
      @core.IdempotencySpec::new(
        "metadata.idem_key",
        scope=@core.IdempotencyScope::CustomScope("orders_custom_ns"),
      ),
    ),
  )
  let custom_other = @core.Interaction::new(
    name="custom_other",
    action=@core.Action::new("custom_other", kind=@core.ActionKind::Create),
    idempotency=Some(
      @core.IdempotencySpec::new(
        "metadata.idem_key",
        scope=@core.IdempotencyScope::CustomScope("other_custom_ns"),
      ),
    ),
  )

  @core.Schema::new(
    entities=[order],
    event_sources=[es_a, es_b, es_int_1, es_int_2],
    interactions=[
      pay_a, pay_b, approve_v1, approve_v2, custom_web, custom_api, custom_other,
    ],
  )
}

///|
async fn run_idempotency_contract_on_driver(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let schema = build_idempotency_test_schema()
  let clock = @runtime.ManualClock::new(initial_ms=50_000L)
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    clock~,
    config=@runtime.ControllerConfig::new(run_retention_after_dispatch=true),
  )
  let hook = TestCommitHook::new()
  ctrl.register_hook(hook)

  let action_runs : Ref[Int32] = Ref(0)
  let deny_next : Ref[Bool] = Ref(false)
  let fail_action_next : Ref[Bool] = Ref(false)

  ctrl.register_condition("allow_pay", fn(_cctx) { !deny_next.val })

  let register_order_action = fn(name : String) -> Unit raise {
    ctrl.register_action(name, async fn(wctx, ictx) {
      action_runs.val = action_runs.val + 1
      if fail_action_next.val {
        raise @runtime.RuntimeError::ActionFailed(
          interaction=name,
          message="simulated action failure",
        )
      }
      let code = match ictx.payload.get("code") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => name
      }
      let _ = wctx.create_fact(
        "Order",
        Map([
          ("code", @driver.SqlValue::Text(code)),
          ("amount", @driver.SqlValue::Int(100L)),
          ("created_at", @driver.SqlValue::Int(wctx.now_ms())),
        ]),
      )
    })
  }
  for
    name in [
      "pay_a", "pay_b", "approve_v1", "approve_v2", "custom_web", "custom_api", "custom_other",
    ] {
    register_order_action(name)
  }

  ctrl.setup()

  // 1. First applied -> second replayed (skips action, after_commit, and retention hook)
  let r1 = ctrl.dispatch(
    "pay_a",
    @runtime.InteractionContext::new(
      payload=Map([
        ("req_id", @driver.SqlValue::Text("k-1")),
        ("code", @driver.SqlValue::Text("ORD-1")),
      ]),
    ),
  )
  assert_eq(r1.outcome, Some(@runtime.DispatchOutcome::Applied))
  assert_true(r1.event_id.length() > 0)
  assert_true(
    r1.entity_retention
    is Some(@runtime.EntityRetentionHookOutcome::Complete(_)),
  )
  assert_eq(action_runs.val, 1)
  assert_eq(hook.after_commit_calls, 1)

  let r1_replay = ctrl.dispatch(
    "pay_a",
    @runtime.InteractionContext::new(
      payload=Map([
        ("req_id", @driver.SqlValue::Text("k-1")),
        ("code", @driver.SqlValue::Text("ORD-1-REPLAY")),
      ]),
    ),
  )
  assert_eq(r1_replay.outcome, Some(@runtime.DispatchOutcome::Replayed))
  assert_eq(r1_replay.event_id, r1.event_id)
  assert_true(r1_replay.mutations.length() > 0)
  assert_eq(r1_replay.mutations, r1.mutations)
  assert_eq(r1_replay.entity_retention, None)
  assert_eq(action_runs.val, 1)
  assert_eq(hook.after_commit_calls, 1)

  // 2. Non-participating dispatch (missing key) has outcome == None and always runs
  let r_unscoped_1 = ctrl.dispatch(
    "pay_a",
    @runtime.InteractionContext::new(
      payload=Map([("code", @driver.SqlValue::Text("UNSCOPED-1"))]),
    ),
  )
  let r_unscoped_2 = ctrl.dispatch(
    "pay_a",
    @runtime.InteractionContext::new(
      payload=Map([("code", @driver.SqlValue::Text("UNSCOPED-2"))]),
    ),
  )
  assert_eq(r_unscoped_1.outcome, None)
  assert_eq(r_unscoped_2.outcome, None)
  assert_eq(action_runs.val, 3)

  // 3. Failed dispatch rolls back idempotency claim so retry with same key succeeds
  deny_next.val = true
  let mut got_denied = false
  try {
    let _ = ctrl.dispatch(
      "pay_a",
      @runtime.InteractionContext::new(
        payload=Map([
          ("req_id", @driver.SqlValue::Text("k-retry-after-fail")),
          ("code", @driver.SqlValue::Text("FAIL-FIRST")),
        ]),
      ),
    )
  } catch {
    @runtime.RuntimeError::AdmissionDenied(..) => got_denied = true
    other => fail("expected AdmissionDenied, got: " + rt_err_str(other))
  }
  assert_true(got_denied)
  deny_next.val = false

  fail_action_next.val = true
  let mut got_action_fail = false
  try {
    let _ = ctrl.dispatch(
      "pay_a",
      @runtime.InteractionContext::new(
        payload=Map([
          ("req_id", @driver.SqlValue::Text("k-retry-after-fail")),
          ("code", @driver.SqlValue::Text("FAIL-SECOND")),
        ]),
      ),
    )
  } catch {
    @runtime.RuntimeError::ActionFailed(..) => got_action_fail = true
    other => fail("expected ActionFailed, got: " + rt_err_str(other))
  }
  assert_true(got_action_fail)
  fail_action_next.val = false

  let r_recovered = ctrl.dispatch(
    "pay_a",
    @runtime.InteractionContext::new(
      payload=Map([
        ("req_id", @driver.SqlValue::Text("k-retry-after-fail")),
        ("code", @driver.SqlValue::Text("RECOVERED")),
      ]),
    ),
  )
  assert_eq(r_recovered.outcome, Some(@runtime.DispatchOutcome::Applied))

  // 4. EventSourceScope isolates pay_a vs pay_b on the same key "k-1"
  let r_b = ctrl.dispatch(
    "pay_b",
    @runtime.InteractionContext::new(
      payload=Map([
        ("req_id", @driver.SqlValue::Text("k-1")),
        ("code", @driver.SqlValue::Text("ORD-B-1")),
      ]),
    ),
  )
  assert_eq(r_b.outcome, Some(@runtime.DispatchOutcome::Applied))

  // 5. InteractionScope shares namespace across approve_v1 and approve_v2 via idempotency_interaction_key
  let r_int_1 = ctrl.dispatch(
    "approve_v1",
    @runtime.InteractionContext::new(
      payload=Map([
        ("req_id", @driver.SqlValue::Text("k-int-shared")),
        ("code", @driver.SqlValue::Text("INT-1")),
      ]),
    ),
  )
  assert_eq(r_int_1.outcome, Some(@runtime.DispatchOutcome::Applied))
  let runs_before_int_replay = action_runs.val
  let r_int_2 = ctrl.dispatch(
    "approve_v2",
    @runtime.InteractionContext::new(
      payload=Map([
        ("req_id", @driver.SqlValue::Text("k-int-shared")),
        ("code", @driver.SqlValue::Text("INT-2")),
      ]),
    ),
  )
  assert_eq(r_int_2.outcome, Some(@runtime.DispatchOutcome::Replayed))
  assert_eq(r_int_2.event_id, r_int_1.event_id)
  assert_eq(action_runs.val, runs_before_int_replay)

  // 6. CustomScope shares namespace across custom_web & custom_api, isolates custom_other
  let r_cust_1 = ctrl.dispatch(
    "custom_web",
    @runtime.InteractionContext::new(
      payload=Map([("code", @driver.SqlValue::Text("CUST-1"))]),
      metadata=Map([("idem_key", @driver.SqlValue::Text("k-custom"))]),
    ),
  )
  assert_eq(r_cust_1.outcome, Some(@runtime.DispatchOutcome::Applied))
  let runs_before_cust_replay = action_runs.val
  let r_cust_2 = ctrl.dispatch(
    "custom_api",
    @runtime.InteractionContext::new(
      payload=Map([("code", @driver.SqlValue::Text("CUST-2"))]),
      metadata=Map([("idem_key", @driver.SqlValue::Text("k-custom"))]),
    ),
  )
  assert_eq(r_cust_2.outcome, Some(@runtime.DispatchOutcome::Replayed))
  assert_eq(r_cust_2.event_id, r_cust_1.event_id)
  assert_eq(action_runs.val, runs_before_cust_replay)

  let r_cust_other = ctrl.dispatch(
    "custom_other",
    @runtime.InteractionContext::new(
      payload=Map([("code", @driver.SqlValue::Text("CUST-OTHER"))]),
      metadata=Map([("idem_key", @driver.SqlValue::Text("k-custom"))]),
    ),
  )
  assert_eq(r_cust_other.outcome, Some(@runtime.DispatchOutcome::Applied))

  // 7. InFlight & Conflict typed errors without leaking raw 23505 or aborting PG transaction
  @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(tx) {
    ctrl.claim_idempotency_in_tx(
      @kernel.Cap::mint(),
      tx,
      "event_source:pay_a",
      "k-inflight-held",
    )
  })
  let mut got_inflight_dispatch = false
  try {
    let _ = ctrl.dispatch(
      "pay_a",
      @runtime.InteractionContext::new(
        payload=Map([
          ("req_id", @driver.SqlValue::Text("k-inflight-held")),
          ("code", @driver.SqlValue::Text("SHOULD-FAIL")),
        ]),
      ),
    )
  } catch {
    @runtime.RuntimeError::Idempotency(
      code=@runtime.IdempotencyErrorCode::InFlight,
      scope_namespace="event_source:pay_a",
      idempotency_key="k-inflight-held",
      ..
    ) => got_inflight_dispatch = true
    other =>
      fail(
        "expected Idempotency(InFlight) on dispatch, got: " + rt_err_str(other),
      )
  }
  assert_true(got_inflight_dispatch)

  // Direct claim conflict inside a transaction must raise typed InFlight/Conflict AND leave
  // the PostgreSQL transaction un-aborted so subsequent load_idempotency_in_tx still succeeds!
  @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(tx) {
    let mut got_claim_inflight = false
    ctrl.claim_idempotency_in_tx(
      @kernel.Cap::mint(),
      tx,
      "event_source:pay_a",
      "k-inflight-held",
    ) catch {
      @runtime.RuntimeError::Idempotency(
        code=@runtime.IdempotencyErrorCode::InFlight,
        ..
      ) => got_claim_inflight = true
      other =>
        fail(
          "expected Idempotency(InFlight) on claim, got: " + rt_err_str(other),
        )
    }
    assert_true(got_claim_inflight)
    let row1 = ctrl.load_idempotency_in_tx(
      tx, "event_source:pay_a", "k-inflight-held",
    )
    assert_true(row1 is Some(_))
    assert_eq(row1.unwrap().state, @storage.DispatchIdempotencyState::InFlight)

    let mut got_claim_conflict = false
    ctrl.claim_idempotency_in_tx(
      @kernel.Cap::mint(),
      tx,
      "event_source:pay_a",
      "k-1",
    ) catch {
      @runtime.RuntimeError::Idempotency(
        code=@runtime.IdempotencyErrorCode::Conflict,
        ..
      ) => got_claim_conflict = true
      other =>
        fail(
          "expected Idempotency(Conflict) on claim, got: " + rt_err_str(other),
        )
    }
    assert_true(got_claim_conflict)
    let row2 = ctrl.load_idempotency_in_tx(tx, "event_source:pay_a", "k-1")
    assert_true(row2 is Some(_))
    assert_eq(row2.unwrap().state, @storage.DispatchIdempotencyState::Succeeded)
  })
}

///|
async test "Dispatch idempotency protocol (EventSource/Interaction/Custom scopes, Replayed short-circuit, InFlight/Conflict, and real PG concurrent races)" {
  // Part 1: SQLite
  let sqlite = @driver.SqliteDriver::open_memory()
  run_idempotency_contract_on_driver(sqlite)
  @driver.DatabaseDriver::close(sqlite)

  // Part 2: Real PostgreSQL (full contract + multi-connection concurrent same-key races)
  @driver.with_isolated_pg_db("c3_r3_idem", max_connections=10, async fn(pg) {
    run_idempotency_contract_on_driver(pg)

    // Real PG concurrent same-key race: 5 rounds READ COMMITTED + 2 rounds SERIALIZABLE
    let schema = build_idempotency_test_schema()
    let clock = @runtime.ManualClock::new(initial_ms=60_000L)
    let ctrl = @runtime.Controller::new(schema, pg, @kernel.Cap::mint(), clock~)
    let hook = TestCommitHook::new()
    ctrl.register_hook(hook)

    let per_key_runs : Map[String, Int32] = Map([])
    let fail_winner_key : Ref[String] = Ref("")
    let failed_once_for_key : Map[String, Bool] = Map([])

    ctrl.register_condition("allow_pay", fn(_cctx) { true })
    ctrl.register_action("pay_a", async fn(wctx, ictx) {
      let req_id = match ictx.payload.get("req_id") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => ""
      }
      let prev = per_key_runs.get(req_id).unwrap_or(0)
      per_key_runs.set(req_id, prev + 1)
      @async.sleep(15)
      if fail_winner_key.val == req_id && !failed_once_for_key.contains(req_id) {
        failed_once_for_key.set(req_id, true)
        raise @runtime.RuntimeError::ActionFailed(
          interaction="pay_a",
          message="winner failed intentionally before commit",
        )
      }
      let _ = wctx.create_fact(
        "Order",
        Map([
          ("code", @driver.SqlValue::Text("RACE-" + req_id)),
          ("amount", @driver.SqlValue::Int(50L)),
          ("created_at", @driver.SqlValue::Int(wctx.now_ms())),
        ]),
      )
    })
    ctrl.setup()

    // A. Winner commits: 5 rounds READ COMMITTED + 2 rounds SERIALIZABLE
    for r = 1; r <= 7; r = r + 1 {
      let iso = if r <= 5 {
        @driver.IsolationLevel::ReadCommitted
      } else {
        @driver.IsolationLevel::Serializable
      }
      let key = "pg-race-win-" + r.to_string()
      let hooks_before = hook.after_commit_calls
      let mut res_a : @runtime.DispatchResult? = None
      let mut res_b : @runtime.DispatchResult? = None
      let mut err_msg : String? = None

      @async.with_task_group(fn(group) {
        group.spawn_bg(async fn() {
          try {
            res_a = Some(
              ctrl.dispatch(
                "pay_a",
                @runtime.InteractionContext::new(
                  payload=Map([("req_id", @driver.SqlValue::Text(key))]),
                ),
                options=@runtime.DispatchOptions::new(isolation=iso),
              ),
            )
          } catch {
            e => err_msg = Some("A: " + rt_err_str(e))
          }
        })
        group.spawn_bg(async fn() {
          try {
            res_b = Some(
              ctrl.dispatch(
                "pay_a",
                @runtime.InteractionContext::new(
                  payload=Map([("req_id", @driver.SqlValue::Text(key))]),
                ),
                options=@runtime.DispatchOptions::new(isolation=iso),
              ),
            )
          } catch {
            e => err_msg = Some("B: " + rt_err_str(e))
          }
        })
      })

      match err_msg {
        Some(m) => fail("PG idempotency race round " + r.to_string() + ": " + m)
        None => ()
      }
      let ra = res_a.unwrap()
      let rb = res_b.unwrap()
      let mut applied_n = 0
      let mut replayed_n = 0
      for res in [ra, rb] {
        match res.outcome {
          Some(@runtime.DispatchOutcome::Applied) => applied_n = applied_n + 1
          Some(@runtime.DispatchOutcome::Replayed) =>
            replayed_n = replayed_n + 1
          None => fail("expected Applied or Replayed outcome")
        }
      }
      assert_eq(applied_n, 1)
      assert_eq(replayed_n, 1)
      assert_eq(ra.event_id, rb.event_id)
      assert_true(ra.mutations.length() > 0)
      assert_eq(ra.mutations, rb.mutations)
      assert_eq(per_key_runs.get(key), Some(1))
      assert_eq(hook.after_commit_calls - hooks_before, 1)
      let orders = ctrl.find_records(
        "Order",
        match_exp=@storage.MatchExp::Eq(
          "code",
          @driver.SqlValue::Text("RACE-" + key),
        ),
      )
      assert_eq(orders.length(), 1)
    }

    // B. Winner rolls back: waiter unblocks, claims cleanly, and commits Applied (3 rounds)
    for r = 1; r <= 3; r = r + 1 {
      let key = "pg-race-rollback-" + r.to_string()
      fail_winner_key.val = key
      let hooks_before = hook.after_commit_calls
      let mut applied_n = 0
      let mut failed_n = 0
      let mut unexpected : String? = None

      let run_one = async fn(tag : String) -> Unit {
        try {
          let res = ctrl.dispatch(
            "pay_a",
            @runtime.InteractionContext::new(
              payload=Map([("req_id", @driver.SqlValue::Text(key))]),
            ),
            options=@runtime.DispatchOptions::new(
              isolation=@driver.IsolationLevel::ReadCommitted,
            ),
          )
          if res.outcome == Some(@runtime.DispatchOutcome::Applied) {
            applied_n = applied_n + 1
          } else {
            unexpected = Some(tag + ": expected Applied after winner rollback")
          }
        } catch {
          @runtime.RuntimeError::ActionFailed(..) => failed_n = failed_n + 1
          other => unexpected = Some(tag + ": " + rt_err_str(other))
        }
      }

      @async.with_task_group(fn(group) {
        group.spawn_bg(async fn() { run_one("A") })
        group.spawn_bg(async fn() { run_one("B") })
      })

      match unexpected {
        Some(m) => fail("PG rollback race round " + r.to_string() + ": " + m)
        None => ()
      }
      assert_eq(failed_n, 1)
      assert_eq(applied_n, 1)
      assert_eq(hook.after_commit_calls - hooks_before, 1)
      let orders = ctrl.find_records(
        "Order",
        match_exp=@storage.MatchExp::Eq(
          "code",
          @driver.SqlValue::Text("RACE-" + key),
        ),
      )
      assert_eq(orders.length(), 1)
    }
    assert_eq(pg.active_tx_count(), 0)
  })
}
