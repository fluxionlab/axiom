///|
async fn run_v21_scheduled_trigger_defer_and_internal_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let job_ent = @core.Entity::new("DeferJob", properties=[
    @core.Property::string("kind"),
    @core.Property::string("status"),
    @core.Property::string("expired_note", nullable=true),
    @core.Property::new(
      "due_at_ms",
      @core.PropertyKind::Scalar(@core.ScalarType::Timestamp),
    ),
    @core.Property::int(
      "patch_count",
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
    ),
    @core.Property::int(
      "fence",
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(1.0))),
    ),
  ])
  let es_ent = @core.Entity::new("DeferAuditEvent", properties=[
    @core.Property::string("job_id", nullable=true),
    @core.Property::string("event_source_name", nullable=true),
    @core.Property::string("payload_json", nullable=true),
  ])
  let defer_es = @core.EventSource::new(
    "DeferAuditEs",
    "DeferAuditEvent",
    persistence=@core.EventPersistence::TransactionalAudit(
      capture_result_ids=false,
      retention_ttl_ms=None,
    ),
  )

  // Internal target interactions (must fail-closed on external dispatch, allowed via ScheduledTrigger)
  let path_a_pure_inter = @core.Interaction::internal(
    name="InternalPathAPure",
    action=@core.Action::new("InternalPathAPure", kind=@core.ActionKind::Update),
  )
  let path_a_combo_inter = @core.Interaction::internal(
    name="InternalPathACombo",
    action=@core.Action::new(
      "InternalPathACombo",
      kind=@core.ActionKind::Update,
    ),
  )
  let path_b_combo_inter = @core.Interaction::internal(
    name="InternalPathBCombo",
    action=@core.Action::new(
      "InternalPathBCombo",
      kind=@core.ActionKind::Update,
    ),
  )
  let path_a2_override_inter = @core.Interaction::internal(
    name="InternalPathA2Override",
    action=@core.Action::new(
      "InternalPathA2Override",
      kind=@core.ActionKind::Update,
    ),
  )

  let spec_a_pure = @core.ScheduledTriggerSpec::new(
    name="defer_a_pure",
    host_entity="DeferJob",
    due_at_property="due_at_ms",
    fence_property=Some("fence"),
    match_exp=Some(
      @core.BoolExp::and_(
        @core.BoolExp::atom("kind", @core.MatchOp::eq(Json::string("a_pure"))),
        @core.BoolExp::atom("status", @core.MatchOp::eq(Json::string("armed"))),
      ),
    ),
    target_interaction=Some("InternalPathAPure"),
  )
  let spec_a_combo = @core.ScheduledTriggerSpec::new(
    name="defer_a_combo",
    host_entity="DeferJob",
    due_at_property="due_at_ms",
    fence_property=Some("fence"),
    match_exp=Some(
      @core.BoolExp::and_(
        @core.BoolExp::atom("kind", @core.MatchOp::eq(Json::string("a_combo"))),
        @core.BoolExp::atom("status", @core.MatchOp::eq(Json::string("armed"))),
      ),
    ),
    target_interaction=Some("InternalPathACombo"),
    target_event_source=Some("DeferAuditEs"),
    on_due_patches=[
      @core.FieldPatchSpec::new(
        property="patch_count",
        expr=@core.FieldPatchExpr::IncrementInt(field="patch_count", delta=1L),
      ),
      @core.FieldPatchSpec::new(
        property="expired_note",
        expr=@core.FieldPatchExpr::literal(Json::string("expired")),
      ),
    ],
  )
  let spec_b_combo = @core.ScheduledTriggerSpec::new(
    name="defer_b_combo",
    host_entity="DeferJob",
    due_at_property="due_at_ms",
    fence_property=Some("fence"),
    match_exp=Some(
      @core.BoolExp::and_(
        @core.BoolExp::atom("kind", @core.MatchOp::eq(Json::string("b_combo"))),
        @core.BoolExp::atom("status", @core.MatchOp::eq(Json::string("armed"))),
      ),
    ),
    target_interaction=Some("InternalPathBCombo"),
    target_event_source=Some("DeferAuditEs"),
    on_due_patches=[
      @core.FieldPatchSpec::new(
        property="patch_count",
        expr=@core.FieldPatchExpr::IncrementInt(field="patch_count", delta=1L),
      ),
      @core.FieldPatchSpec::new(
        property="expired_note",
        expr=@core.FieldPatchExpr::literal(Json::string("expired")),
      ),
    ],
  )
  let spec_a2 = @core.ScheduledTriggerSpec::new(
    name="defer_a2_override",
    host_entity="DeferJob",
    due_at_property="due_at_ms",
    fence_property=Some("fence"),
    match_exp=Some(
      @core.BoolExp::and_(
        @core.BoolExp::atom(
          "kind",
          @core.MatchOp::eq(Json::string("a2_override")),
        ),
        @core.BoolExp::atom("status", @core.MatchOp::eq(Json::string("armed"))),
      ),
    ),
    target_interaction=Some("InternalPathA2Override"),
    target_event_source=Some("DeferAuditEs"),
  )

  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "v21_defer_mod",
      entities=[job_ent, es_ent],
      event_sources=[defer_es],
      interactions=[
        path_a_pure_inter, path_a_combo_inter, path_b_combo_inter, path_a2_override_inter,
      ],
      scheduled_triggers=[spec_a_pure, spec_a_combo, spec_b_combo, spec_a2],
    ),
  ])

  let max_retries = 2
  let clock = @runtime.ManualClock::new(initial_ms=1000L)
  let trig_engine = @async_computations.ScheduledTriggerEngine::new(
    schema,
    clock~,
    max_retries~,
    retry_backoff_ms=500L,
  )
  let ctrl = @runtime.Controller::new(schema, driver, clock~)
  trig_engine.attach(ctrl)
  ctrl.setup()

  // 0. Fail-Closed negative control: external dispatch to Internal target_interaction MUST be denied (403)
  let mut ext_denied = false
  try {
    let _ = ctrl.dispatch(
      "InternalPathAPure",
      @runtime.InteractionContext::new(),
    )
  } catch {
    @runtime.RuntimeError::AdmissionDenied(code~, status_hint~, ..) => {
      assert_eq(code, Some("INTERNAL_INTERACTION_FORBIDDEN"))
      assert_eq(status_hint, Some(403))
      ext_denied = true
    }
    err => abort("unexpected ext deny err: " + Debug::to_repr(err).to_string())
  }
  assert_true(ext_denied)

  // --- 1. Path A (pure target_interaction): max_retries + 5 (= 7) consecutive deferrals + retry-then-defer + invalid <= 0L ---
  let total_defers = max_retries + 5
  let mut a_pure_fail_once = false
  let mut a_pure_bad_defer : Int64? = None
  let mut a_pure_defer_remaining = total_defers
  let mut a_pure_calls = 0
  ctrl.register_action("InternalPathAPure", async fn(wctx, ictx) {
    a_pure_calls += 1
    match a_pure_bad_defer {
      Some(bad_ts) => {
        a_pure_bad_defer = None
        wctx.defer_scheduled_trigger(bad_ts)
      }
      None => ()
    }
    if a_pure_fail_once {
      a_pure_fail_once = false
      raise @runtime.RuntimeError::ActionFailed(
        interaction="InternalPathAPure",
        message="transient failure before defer recovery",
      )
    }
    let fired_at = ictx.payload.get("fired_at_ms").unwrap().as_int().unwrap()
    if a_pure_defer_remaining > 0 {
      a_pure_defer_remaining -= 1
      wctx.defer_scheduled_trigger(fired_at + 2000L)
    } else {
      let rid = ictx.payload.get("record_id").unwrap().as_text().unwrap()
      let _ = wctx.update_fact(
        "DeferJob",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
        Map([("status", @driver.SqlValue::Text("completed"))]),
      )
    }
  })

  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "DeferJob",
      Map([
        ("id", @driver.SqlValue::Text("job_a_pure")),
        ("kind", @driver.SqlValue::Text("a_pure")),
        ("status", @driver.SqlValue::Text("armed")),
        ("due_at_ms", @driver.SqlValue::Int(5000L)),
        ("fence", @driver.SqlValue::Int(1L)),
      ]),
    )

  // Negative control: defer_scheduled_trigger(0L) rejects with InvalidPayload -> FailedRetry (not Rescheduled)
  a_pure_bad_defer = Some(0L)
  let bad_zero_out = trig_engine.drain_due_triggers(ctrl, now_ms=Some(5000L))
  assert_eq(bad_zero_out.length(), 1)
  match bad_zero_out[0] {
    @async_computations.DrainTriggerOutcome::FailedRetry(attempts~, error~, ..) => {
      assert_eq(attempts, 1)
      assert_true(error.contains("next_due_at_ms > 0"))
    }
    other =>
      abort(
        "expected FailedRetry for 0L defer, got " +
        Debug::to_repr(other).to_string(),
      )
  }
  // Negative control: defer_scheduled_trigger(-100L) also rejects -> attempts becomes 2
  a_pure_bad_defer = Some(-100L)
  let bad_neg_out = trig_engine.drain_due_triggers(ctrl, now_ms=Some(6000L))
  assert_eq(bad_neg_out.length(), 1)
  match bad_neg_out[0] {
    @async_computations.DrainTriggerOutcome::FailedRetry(attempts~, ..) =>
      assert_eq(attempts, 2)
    other =>
      abort(
        "expected FailedRetry for -100L defer, got " +
        Debug::to_repr(other).to_string(),
      )
  }
  let row_before_recover = trig_engine
    .find_trigger_by_key(driver, "spec:defer_a_pure:job_a_pure")
    .unwrap()
  assert_eq(row_before_recover.attempts, 2)
  assert_true(row_before_recover.last_error is Some(_))

  // Now run 7 (= max_retries + 5) consecutive Path A deferrals!
  // Starting from attempts == 2 (which is already at max_retries!), the very first deferral
  // MUST reset attempts = 0 and clear last_error = None, and all 7 deferrals MUST stay Pending
  // with attempts == 0 and NEVER enter DeadLetter!
  let mut cur_t = 10000L
  for round = 0; round < total_defers; round = round + 1 {
    let out = trig_engine.drain_due_triggers(ctrl, now_ms=Some(cur_t))
    assert_eq(out.length(), 1)
    let expected_next = cur_t + 2000L
    match out[0] {
      @async_computations.DrainTriggerOutcome::Rescheduled(
        record_id~,
        next_due_at_ms~,
        ..
      ) => {
        assert_eq(record_id, "job_a_pure")
        assert_eq(next_due_at_ms, expected_next)
      }
      other =>
        abort(
          "Path A pure round " +
          round.to_string() +
          " expected Rescheduled, got " +
          Debug::to_repr(other).to_string(),
        )
    }
    let row = trig_engine
      .find_trigger_by_key(driver, "spec:defer_a_pure:job_a_pure")
      .unwrap()
    assert_eq(row.status, @async_computations.ScheduledTriggerStatus::Pending)
    assert_eq(row.attempts, 0)
    assert_eq(row.due_at_ms, expected_next)
    assert_true(row.last_error is None)
    assert_true(row.lease_owner is None)
    // Not due 1ms before next_due_at_ms
    assert_eq(
      trig_engine
      .drain_due_triggers(ctrl, now_ms=Some(expected_next - 1L))
      .length(),
      0,
    )
    cur_t = expected_next
  }
  // Final round: stops deferring -> Fired!
  let final_a_pure = trig_engine.drain_due_triggers(ctrl, now_ms=Some(cur_t))
  assert_eq(final_a_pure.length(), 1)
  match final_a_pure[0] {
    @async_computations.DrainTriggerOutcome::Fired(record_id~, ..) =>
      assert_eq(record_id, "job_a_pure")
    other =>
      abort(
        "Path A pure final expected Fired, got " +
        Debug::to_repr(other).to_string(),
      )
  }
  assert_eq(
    ctrl
    .find_one(
      "DeferJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("job_a_pure")),
    )
    .unwrap()
    .get("status"),
    Some(@driver.SqlValue::Text("completed")),
  )
  assert_eq(a_pure_calls, 2 + total_defers + 1)

  // --- 2. Path A combined with target_event_source + on_due_patches ---
  // Intermediate deferred rounds MUST short-circuit (0 EventSource rows, 0 on_due_patches)!
  let mut a_combo_defer_remaining = total_defers
  ctrl.register_action("InternalPathACombo", (wctx, ictx) => {
    let fired_at = ictx.payload.get("fired_at_ms").unwrap().as_int().unwrap()
    if a_combo_defer_remaining > 0 {
      a_combo_defer_remaining -= 1
      wctx.defer_scheduled_trigger(fired_at + 3000L)
    }
  })

  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "DeferJob",
      Map([
        ("id", @driver.SqlValue::Text("job_a_combo")),
        ("kind", @driver.SqlValue::Text("a_combo")),
        ("status", @driver.SqlValue::Text("armed")),
        ("due_at_ms", @driver.SqlValue::Int(50000L)),
        ("fence", @driver.SqlValue::Int(1L)),
      ]),
    )
  let mut t_ac = 50000L
  for round = 0; round < total_defers; round = round + 1 {
    let out = trig_engine.drain_due_triggers(ctrl, now_ms=Some(t_ac))
    assert_eq(out.length(), 1)
    let expected_next = t_ac + 3000L
    match out[0] {
      @async_computations.DrainTriggerOutcome::Rescheduled(
        record_id~,
        next_due_at_ms~,
        ..
      ) => {
        assert_eq(record_id, "job_a_combo")
        assert_eq(next_due_at_ms, expected_next)
      }
      other =>
        abort(
          "Path A combo round " +
          round.to_string() +
          " expected Rescheduled, got " +
          Debug::to_repr(other).to_string(),
        )
    }
    // Verify ZERO target_event_source executions and ZERO on_due_patches mutations!
    assert_eq(ctrl.count("DeferAuditEvent"), 0L)
    let j = ctrl
      .find_one(
        "DeferJob",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("job_a_combo")),
      )
      .unwrap()
    assert_eq(j.get("patch_count"), Some(@driver.SqlValue::Int(0L)))
    assert_eq(j.get("status"), Some(@driver.SqlValue::Text("armed")))
    let trow = trig_engine
      .find_trigger_by_key(driver, "spec:defer_a_combo:job_a_combo")
      .unwrap()
    assert_eq(trow.status, @async_computations.ScheduledTriggerStatus::Pending)
    assert_eq(trow.attempts, 0)
    assert_eq(trow.due_at_ms, expected_next)
    t_ac = expected_next
  }
  // Final due round: no defer -> target_event_source + on_due_patches execute once & Fired!
  let final_ac = trig_engine.drain_due_triggers(ctrl, now_ms=Some(t_ac))
  assert_eq(final_ac.length(), 1)
  assert_true(final_ac[0] is @async_computations.DrainTriggerOutcome::Fired(..))
  assert_eq(ctrl.count("DeferAuditEvent"), 1L)
  let j_ac_done = ctrl
    .find_one(
      "DeferJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("job_a_combo")),
    )
    .unwrap()
  assert_eq(j_ac_done.get("patch_count"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(
    j_ac_done.get("expired_note"),
    Some(@driver.SqlValue::Text("expired")),
  )

  // --- 3. Path B: target_interaction directly updates host due_at_property to future > effective_now ---
  // Combined with target_event_source + on_due_patches; 7 (= max_retries + 5) consecutive deferrals!
  let mut b_combo_defer_remaining = total_defers
  ctrl.register_action("InternalPathBCombo", async fn(wctx, ictx) {
    let fired_at = ictx.payload.get("fired_at_ms").unwrap().as_int().unwrap()
    let rid = ictx.payload.get("record_id").unwrap().as_text().unwrap()
    if b_combo_defer_remaining > 0 {
      b_combo_defer_remaining -= 1
      let _ = wctx.update_fact(
        "DeferJob",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
        Map([("due_at_ms", @driver.SqlValue::Int(fired_at + 4000L))]),
      )
    }
  })

  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "DeferJob",
      Map([
        ("id", @driver.SqlValue::Text("job_b_combo")),
        ("kind", @driver.SqlValue::Text("b_combo")),
        ("status", @driver.SqlValue::Text("armed")),
        ("due_at_ms", @driver.SqlValue::Int(100000L)),
        ("fence", @driver.SqlValue::Int(1L)),
      ]),
    )
  let es_count_before_b = ctrl.count("DeferAuditEvent")
  let mut t_bc = 100000L
  for round = 0; round < total_defers; round = round + 1 {
    let out = trig_engine.drain_due_triggers(ctrl, now_ms=Some(t_bc))
    assert_eq(out.length(), 1)
    let expected_next = t_bc + 4000L
    match out[0] {
      @async_computations.DrainTriggerOutcome::Rescheduled(
        record_id~,
        next_due_at_ms~,
        ..
      ) => {
        assert_eq(record_id, "job_b_combo")
        assert_eq(next_due_at_ms, expected_next)
      }
      other =>
        abort(
          "Path B combo round " +
          round.to_string() +
          " expected Rescheduled, got " +
          Debug::to_repr(other).to_string(),
        )
    }
    // Intermediate rounds MUST NOT run target_event_source or on_due_patches!
    assert_eq(ctrl.count("DeferAuditEvent"), es_count_before_b)
    let j = ctrl
      .find_one(
        "DeferJob",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("job_b_combo")),
      )
      .unwrap()
    assert_eq(j.get("patch_count"), Some(@driver.SqlValue::Int(0L)))
    assert_eq(j.get("status"), Some(@driver.SqlValue::Text("armed")))
    assert_eq(j.get("due_at_ms"), Some(@driver.SqlValue::Int(expected_next)))
    let trow = trig_engine
      .find_trigger_by_key(driver, "spec:defer_b_combo:job_b_combo")
      .unwrap()
    assert_eq(trow.status, @async_computations.ScheduledTriggerStatus::Pending)
    assert_eq(trow.attempts, 0)
    assert_eq(trow.due_at_ms, expected_next)
    assert_eq(
      trig_engine
      .drain_due_triggers(ctrl, now_ms=Some(expected_next - 1L))
      .length(),
      0,
    )
    t_bc = expected_next
  }
  // Final due round: no due_at_property mutation -> target_event_source + on_due_patches run & Fired!
  let final_bc = trig_engine.drain_due_triggers(ctrl, now_ms=Some(t_bc))
  assert_eq(final_bc.length(), 1)
  assert_true(final_bc[0] is @async_computations.DrainTriggerOutcome::Fired(..))
  assert_eq(ctrl.count("DeferAuditEvent"), es_count_before_b + 1L)
  let j_bc_done = ctrl
    .find_one(
      "DeferJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("job_b_combo")),
    )
    .unwrap()
  assert_eq(j_bc_done.get("patch_count"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(
    j_bc_done.get("expired_note"),
    Some(@driver.SqlValue::Text("expired")),
  )

  // --- 4. Path A Case A2: target_interaction updates host due_at_property AND emits explicit defer_scheduled_trigger ---
  let mut a2_done = false
  ctrl.register_action("InternalPathA2Override", async fn(wctx, ictx) {
    let rid = ictx.payload.get("record_id").unwrap().as_text().unwrap()
    if !a2_done {
      a2_done = true
      // Update host due_at_ms to 210000L while explicitly deferring trigger to 215000L
      let _ = wctx.update_fact(
        "DeferJob",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
        Map([("due_at_ms", @driver.SqlValue::Int(210000L))]),
      )
      wctx.defer_scheduled_trigger(215000L)
    } else {
      let _ = wctx.update_fact(
        "DeferJob",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
        Map([("status", @driver.SqlValue::Text("completed"))]),
      )
    }
  })
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "DeferJob",
      Map([
        ("id", @driver.SqlValue::Text("job_a2")),
        ("kind", @driver.SqlValue::Text("a2_override")),
        ("status", @driver.SqlValue::Text("armed")),
        ("due_at_ms", @driver.SqlValue::Int(200000L)),
        ("fence", @driver.SqlValue::Int(1L)),
      ]),
    )
  let es_before_a2 = ctrl.count("DeferAuditEvent")
  let a2_res1 = trig_engine.drain_due_triggers(ctrl, now_ms=Some(200000L))
  assert_eq(a2_res1.length(), 1)
  match a2_res1[0] {
    @async_computations.DrainTriggerOutcome::Rescheduled(next_due_at_ms~, ..) =>
      assert_eq(next_due_at_ms, 215000L)
    other =>
      abort(
        "Case A2 expected Rescheduled(215000), got " +
        Debug::to_repr(other).to_string(),
      )
  }
  assert_eq(ctrl.count("DeferAuditEvent"), es_before_a2)
  let a2_row = trig_engine
    .find_trigger_by_key(driver, "spec:defer_a2_override:job_a2")
    .unwrap()
  assert_eq(a2_row.status, @async_computations.ScheduledTriggerStatus::Pending)
  assert_eq(a2_row.attempts, 0)
  assert_eq(a2_row.due_at_ms, 215000L)
  // Not due at 214999L, fires at 215000L
  assert_eq(
    trig_engine.drain_due_triggers(ctrl, now_ms=Some(214999L)).length(),
    0,
  )
  let a2_res2 = trig_engine.drain_due_triggers(ctrl, now_ms=Some(215000L))
  assert_eq(a2_res2.length(), 1)
  assert_true(a2_res2[0] is @async_computations.DrainTriggerOutcome::Fired(..))
  assert_eq(ctrl.count("DeferAuditEvent"), es_before_a2 + 1L)
}

///|
async test "ScheduledTrigger dual-path explicit deferral short-circuit and Internal visibility dispatch on SQLite and PostgreSQL" {
  let s_drv = @driver.SqliteDriver::open_memory()
  run_v21_scheduled_trigger_defer_and_internal_suite(s_drv)
  @driver.DatabaseDriver::close(s_drv)

  @driver.with_isolated_pg_db("v21_trig_defer_internal", async fn(p_drv) {
    run_v21_scheduled_trigger_defer_and_internal_suite(p_drv)
  })
}
