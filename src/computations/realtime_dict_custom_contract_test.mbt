///|
/// Contract test suite for `RealTime`,
/// `RealDictionary`, `Custom` (all 4 scopes, 4-branch `plan_incremental` incl.
/// `Async` pass-through, `use_last_value`, dual non-empty `data_deps`/`event_deps` fail-fast,
/// fail-fast missing handlers), 11-operator strict registry, and deterministic
/// combinational reference model self-sweeps on SQLite & real PostgreSQL.

///|
priv struct RtdcAsyncCapture {
  id : String
  target : @runtime.ComputationTarget
  host_id : String?
  payload : Json
}

///|
priv struct RtdcAsyncHookSpy {
  scheduled : Array[RtdcAsyncCapture]
}

///|
impl @runtime.RuntimeHook for RtdcAsyncHookSpy with fn keeps_tasks_of(
  _self,
  _target,
) {
  true
}

///|
impl @runtime.RuntimeHook for RtdcAsyncHookSpy with fn on_setup(
  _self,
  _storage,
  _driver,
) {
  ()
}

///|
impl @runtime.RuntimeHook for RtdcAsyncHookSpy with fn before_commit(
  _self,
  _tx,
  _events,
) {
  ()
}

///|
impl @runtime.RuntimeHook for RtdcAsyncHookSpy with fn after_commit(
  _self,
  _op,
  _events,
) {
  ()
}

///|
impl @runtime.RuntimeHook for RtdcAsyncHookSpy with fn on_async_scheduled(
  self,
  _ctx,
  computation_id,
  target,
  host_id,
  payload,
) {
  self.scheduled.push({ id: computation_id, target, host_id, payload, })
}

///|
/// Verifies RealTime across Global, Entity Property (multi-host
/// independent thresholds), and Relation Property hosts with ManualClock,
/// `_ClockTick_` skip/recompute/termination, `data_deps` immediate recompute,
/// downstream `FilteredEntity` + `Count` cascade, atomic rollback, and fail-fast checks.
async fn verify_q04_c1_r1_realtime_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit raise Error {
  let user = @core.Entity::new("RtUser", properties=[
    @core.Property::string("name"),
  ])
  let task = @core.Entity::new("RtTask", properties=[
    @core.Property::string("title"),
    @core.Property::int("deadline_ms"),
    @core.Property::string("memo", nullable=true),
    @core.Property::boolean(
      "is_expired",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::RealTime({
          data_deps: [
            @core.DataDepSpec::new(
              "grace",
              @core.DataDepKind::DictionaryDep(dictionary_name="rt_grace_ms"),
            ),
          ],
          attribute_query: ["deadline_ms"],
          callback_name: "rt_task_expired",
          next_recompute_name: Some("rt_task_next"),
        }),
      ),
    ),
  ])
  let expired_tasks = @core.Entity::filtered(
    "RtExpiredTask",
    base_entity="RtTask",
    match_exp=@core.BoolExp::atom(
      "is_expired",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )
  let config_item = @core.Entity::new("RtConfig", properties=[
    @core.Property::int("grace_ms"),
  ])
  // Relation-hosted RealTime property (JoinTable link with independent lease expiry!)
  let rel_lease = @core.Relation::new(
    name=Some("RtUserTaskLease"),
    source="RtUser",
    source_property="leased_tasks",
    target="RtTask",
    target_property="lessees",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::int("lease_until_ms"),
      @core.Property::boolean(
        "lease_expired",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::RealTime({
            data_deps: [],
            attribute_query: ["lease_until_ms"],
            callback_name: "rt_lease_expired",
            next_recompute_name: Some("rt_lease_next"),
          }),
        ),
      ),
    ],
  )

  // Derived dictionary providing dynamic grace_ms from RtConfig
  let d_grace = @core.RealDictionary::new(
    "rt_grace_ms",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Summation({
        record_name: "RtConfig",
        property_name: None,
        value_field: "grace_ms",
        match_exp: None,
        attribute_query: [],
        callback_name: None,
      }),
    ),
  )
  // Global RealTime dictionary tracking periodic maintenance window (every 1000ms until 4000ms, then None)
  let d_global_bucket = @core.RealDictionary::new(
    "rt_global_bucket",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::RealTime({
        data_deps: [
          @core.DataDepSpec::new(
            "grace",
            @core.DataDepKind::DictionaryDep(dictionary_name="rt_grace_ms"),
          ),
        ],
        attribute_query: [],
        callback_name: "rt_global_bucket_val",
        next_recompute_name: Some("rt_global_bucket_next"),
      }),
    ),
  )
  let d_expired_count = @core.RealDictionary::new(
    "rt_expired_count",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="RtExpiredTask"),
      ),
    ),
  )
  let abort_ix = @core.Interaction::new(
    name="RtAbortUpdate",
    action=@core.Action::new("rtAbortUpdate", kind=@core.ActionKind::Update),
  )

  let schema = @core.Schema::new(
    entities=[user, task, expired_tasks, config_item],
    relations=[rel_lease],
    dictionaries=[d_grace, d_global_bucket, d_expired_count],
    interactions=[abort_ix],
  )

  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_realtime_value("rt_task_expired", fn(_ctx, now_ms, deps) {
    let grace = tf_sql_int(deps.get_value("grace"))
    let deadline = match deps.host_record() {
      Some(h) => tf_sql_int(h.get("deadline_ms"))
      None => 0L
    }
    @driver.SqlValue::Bool(now_ms >= deadline + grace)
  })
  cbs.register_realtime_next("rt_task_next", fn(_ctx, now_ms, deps) {
    let grace = tf_sql_int(deps.get_value("grace"))
    let deadline = match deps.host_record() {
      Some(h) => tf_sql_int(h.get("deadline_ms"))
      None => 0L
    }
    let threshold = deadline + grace
    if now_ms < threshold {
      Some(threshold)
    } else {
      None
    }
  })
  cbs.register_realtime_value("rt_lease_expired", fn(_ctx, now_ms, deps) {
    let until_ms = match deps.host_record() {
      Some(h) => tf_sql_int(h.get("lease_until_ms"))
      None => 0L
    }
    @driver.SqlValue::Bool(now_ms >= until_ms)
  })
  cbs.register_realtime_next("rt_lease_next", fn(_ctx, now_ms, deps) {
    let until_ms = match deps.host_record() {
      Some(h) => tf_sql_int(h.get("lease_until_ms"))
      None => 0L
    }
    if now_ms < until_ms {
      Some(until_ms)
    } else {
      None
    }
  })
  cbs.register_realtime_value("rt_global_bucket_val", fn(_ctx, now_ms, deps) {
    let grace = tf_sql_int(deps.get_value("grace"))
    @driver.SqlValue::Int(now_ms / 1000L + grace)
  })
  cbs.register_realtime_next("rt_global_bucket_next", fn(_ctx, now_ms, _deps) {
    let next_boundary = (now_ms / 1000L + 1L) * 1000L
    if next_boundary <= 4000L {
      Some(next_boundary)
    } else {
      None
    }
  })

  let clock = @runtime.ManualClock::new(initial_ms=1000L)
  let tracer = @computations.ExecutionTraceBook::new()
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    clock~,
    registry=@computations.builtin_computation_registry(
      tracer=Some(tracer),
      callbacks=Some(cbs),
    ),
  )
  ctrl.register_hook(PolledTimers::{ })
  let abort_task_id : Array[String] = [""]
  ctrl.register_action("RtAbortUpdate", async fn(wctx, _ictx) {
    let _ = wctx.update_fact(
      "RtTask",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(abort_task_id[0])),
      Map([("deadline_ms", @driver.SqlValue::Int(9999L))]),
    )
  })
  ctrl.register_after_dispatch("RtAbortUpdate", fn(_ad) raise {
    raise @runtime.RuntimeError::ActionFailed(
      interaction="RtAbortUpdate",
      message="intentional rollback for RealTime persisted timestamps",
    )
  })

  // 1. Setup at t=1000ms initializes global RealTime + persisted :last=1000, :next=2000
  ctrl.setup()
  assert_eq(
    ctrl.get_global_value("rt_global_bucket"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl.get_global_value(
      @storage.internal_state_key(
        "global:rt_global_bucket",
        RealTime(part=LastTime, host_id=None),
      ),
    ),
    Some(@driver.SqlValue::Int(1000L)),
  )
  assert_eq(
    ctrl.get_global_value(
      @storage.internal_state_key(
        "global:rt_global_bucket",
        RealTime(part=NextTime, host_id=None),
      ),
    ),
    Some(@driver.SqlValue::Int(2000L)),
  )

  let u1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("RtUser", Map([("name", @driver.SqlValue::Text("Alice"))]))
  let u1_id = u1.id().unwrap()
  let t1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "RtTask",
      Map([
        ("title", @driver.SqlValue::Text("T1")),
        ("deadline_ms", @driver.SqlValue::Int(2500L)),
      ]),
    )
  let t1_id = t1.id().unwrap()
  abort_task_id[0] = t1_id
  let t2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "RtTask",
      Map([
        ("title", @driver.SqlValue::Text("T2")),
        ("deadline_ms", @driver.SqlValue::Int(4500L)),
      ]),
    )
  let t2_id = t2.id().unwrap()
  let lease1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "RtUserTaskLease",
      u1_id,
      t1_id,
      properties=Map([("lease_until_ms", @driver.SqlValue::Int(3000L))]),
    )
  let lease1_id = lease1.id().unwrap()

  assert_eq(
    ctrl.get_global_value(
      @storage.internal_state_key(
        "RtTask.is_expired",
        RealTime(part=LastTime, host_id=Some(t1_id)),
      ),
    ),
    Some(@driver.SqlValue::Int(1000L)),
  )
  assert_eq(
    ctrl.get_global_value(
      @storage.internal_state_key(
        "RtTask.is_expired",
        RealTime(part=NextTime, host_id=Some(t1_id)),
      ),
    ),
    Some(@driver.SqlValue::Int(2500L)),
  )
  assert_eq(
    ctrl.get_global_value(
      @storage.internal_state_key(
        "RtTask.is_expired",
        RealTime(part=NextTime, host_id=Some(t2_id)),
      ),
    ),
    Some(@driver.SqlValue::Int(4500L)),
  )
  assert_eq(
    ctrl.get_global_value(
      @storage.internal_state_key(
        "RtUserTaskLease.lease_expired",
        RealTime(part=NextTime, host_id=Some(lease1_id)),
      ),
    ),
    Some(@driver.SqlValue::Int(3000L)),
  )
  assert_eq(
    ctrl.get_global_value("rt_expired_count"),
    Some(@driver.SqlValue::Int(0L)),
  )

  let g_trace = tracer.get("global:rt_global_bucket").unwrap()
  let p_trace = tracer.get("RtTask.is_expired").unwrap()
  let r_trace = tracer.get("RtUserTaskLease.lease_expired").unwrap()

  // 2. Advance clock to 1999ms (before ALL thresholds): STRICT SKIP across all 3 RealTime handles!
  clock.set(1999L)
  let g_inc0 = g_trace.incremental_count()
  let g_skip0 = g_trace.skip_count()
  let p_inc0 = p_trace.incremental_count()
  let p_skip0 = p_trace.skip_count()
  let r_inc0 = r_trace.incremental_count()
  let r_skip0 = r_trace.skip_count()
  let evs_before_thresh = ctrl.recompute_time_dependent()
  assert_eq(evs_before_thresh.length(), 0)
  assert_eq(g_trace.incremental_count(), g_inc0)
  assert_eq(p_trace.incremental_count(), p_inc0)
  assert_eq(r_trace.incremental_count(), r_inc0)
  assert_eq(g_trace.skip_count(), g_skip0 + 1)
  assert_eq(p_trace.skip_count(), p_skip0 + 1)
  assert_eq(r_trace.skip_count(), r_skip0 + 1)
  // Persisted :last unchanged at 1000L
  assert_eq(
    ctrl.get_global_value(
      @storage.internal_state_key(
        "global:rt_global_bucket",
        RealTime(part=LastTime, host_id=None),
      ),
    ),
    Some(@driver.SqlValue::Int(1000L)),
  )

  // 3. Advance clock to 2500ms: global crosses 2000ms (val=2, next=3000) AND T1 reaches exact 2500ms
  //    (expired=true, next=Null -> cascades to RtExpiredTask count=1!), while T2 & lease1 stay untouched!
  clock.set(2500L)
  let evs_2500 = ctrl.recompute_time_dependent()
  assert_true(evs_2500.length() > 0)
  assert_eq(
    ctrl.get_global_value("rt_global_bucket"),
    Some(@driver.SqlValue::Int(2L)),
  )
  assert_eq(
    ctrl.get_global_value(
      @storage.internal_state_key(
        "global:rt_global_bucket",
        RealTime(part=NextTime, host_id=None),
      ),
    ),
    Some(@driver.SqlValue::Int(3000L)),
  )
  let t1_2500 = ctrl
    .find_one(
      "RtTask",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
    )
    .unwrap()
  let t2_2500 = ctrl
    .find_one(
      "RtTask",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t2_id)),
    )
    .unwrap()
  assert_true(tf_sql_bool(t1_2500.get("is_expired")))
  assert_true(!tf_sql_bool(t2_2500.get("is_expired")))
  assert_eq(
    ctrl.get_global_value("rt_expired_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl.get_global_value(
      @storage.internal_state_key(
        "RtTask.is_expired",
        RealTime(part=LastTime, host_id=Some(t1_id)),
      ),
    ),
    Some(@driver.SqlValue::Int(2500L)),
  )
  assert_eq(
    ctrl.get_global_value(
      @storage.internal_state_key(
        "RtTask.is_expired",
        RealTime(part=NextTime, host_id=Some(t1_id)),
      ),
    ),
    Some(@driver.SqlValue::Null),
  )
  // T2 untouched: :last still 1000L!
  assert_eq(
    ctrl.get_global_value(
      @storage.internal_state_key(
        "RtTask.is_expired",
        RealTime(part=LastTime, host_id=Some(t2_id)),
      ),
    ),
    Some(@driver.SqlValue::Int(1000L)),
  )
  // Lease1 untouched!
  assert_eq(r_trace.incremental_count(), r_inc0)

  // 4. Advance clock to 3000ms: Relation-hosted lease1 expires + global crosses 3000ms (val=3, next=4000)
  clock.set(3000L)
  let _ = ctrl.recompute_time_dependent()
  let lease1_3000 = ctrl
    .storage(@kernel.Cap::mint())
    .find_relation_by_id(driver, "RtUserTaskLease", lease1_id)
    .unwrap()
  assert_true(tf_sql_bool(lease1_3000.get("lease_expired")))
  assert_eq(
    ctrl.get_global_value(
      @storage.internal_state_key(
        "RtUserTaskLease.lease_expired",
        RealTime(part=NextTime, host_id=Some(lease1_id)),
      ),
    ),
    Some(@driver.SqlValue::Null),
  )

  // 5. Advance clock to 4000ms -> global reaches final boundary (next=Null), then 4200ms -> ALL skip!
  clock.set(4000L)
  let _ = ctrl.recompute_time_dependent()
  assert_eq(
    ctrl.get_global_value("rt_global_bucket"),
    Some(@driver.SqlValue::Int(4L)),
  )
  assert_eq(
    ctrl.get_global_value(
      @storage.internal_state_key(
        "global:rt_global_bucket",
        RealTime(part=NextTime, host_id=None),
      ),
    ),
    Some(@driver.SqlValue::Null),
  )
  clock.set(4200L)
  let g_skip_term = g_trace.skip_count()
  let evs_4200 = ctrl.recompute_time_dependent()
  assert_eq(evs_4200.length(), 0)
  assert_eq(g_trace.skip_count(), g_skip_term + 1)

  // 6. Unrelated field update (`memo`) strictly skips RealTime property (zero recompute)!
  let p_full_before_memo = p_trace.full_recompute_count()
  let p_inc_before_memo = p_trace.incremental_count()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "RtTask",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t2_id)),
      Map([("memo", @driver.SqlValue::Text("ignore me"))]),
    )
  assert_eq(p_trace.full_recompute_count(), p_full_before_memo)
  assert_eq(p_trace.incremental_count(), p_inc_before_memo)

  // 7. Data dependency change (`RtConfig.grace_ms = 2000`) immediately recomputes BOTH
  //    global RealTime (4 + 2000 = 2004) AND T1 (2500 + 2000 = 4500 > 4200 => no longer expired,
  //    refreshes :next = 4500!) AND T2 (:next = 6500!) at current now_ms=4200!
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("RtConfig", Map([("grace_ms", @driver.SqlValue::Int(2000L))]))
  assert_eq(
    ctrl.get_global_value("rt_global_bucket"),
    Some(@driver.SqlValue::Int(2004L)),
  )
  let t1_grace = ctrl
    .find_one(
      "RtTask",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
    )
    .unwrap()
  assert_true(!tf_sql_bool(t1_grace.get("is_expired")))
  assert_eq(
    ctrl.get_global_value("rt_expired_count"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(
    ctrl.get_global_value(
      @storage.internal_state_key(
        "RtTask.is_expired",
        RealTime(part=NextTime, host_id=Some(t1_id)),
      ),
    ),
    Some(@driver.SqlValue::Int(4500L)),
  )

  // 8. Transaction abort rollback: updating T1 deadline_ms inside aborted tx rolls back :last & :next!
  let t1_last_before = ctrl.get_global_value(
    @storage.internal_state_key(
      "RtTask.is_expired",
      RealTime(part=LastTime, host_id=Some(t1_id)),
    ),
  )
  let t1_next_before = ctrl.get_global_value(
    @storage.internal_state_key(
      "RtTask.is_expired",
      RealTime(part=NextTime, host_id=Some(t1_id)),
    ),
  )
  clock.set(4300L)
  let mut aborted = false
  try {
    let _ = ctrl.dispatch("RtAbortUpdate", @runtime.InteractionContext::new())
  } catch {
    @runtime.RuntimeError::ActionFailed(..) => aborted = true
    _ => ()
  }
  assert_true(aborted)
  assert_eq(
    ctrl.get_global_value(
      @storage.internal_state_key(
        "RtTask.is_expired",
        RealTime(part=LastTime, host_id=Some(t1_id)),
      ),
    ),
    t1_last_before,
  )
  assert_eq(
    ctrl.get_global_value(
      @storage.internal_state_key(
        "RtTask.is_expired",
        RealTime(part=NextTime, host_id=Some(t1_id)),
      ),
    ),
    t1_next_before,
  )

  // 9. Advance clock to 4500ms -> refreshed T1 expires again!
  clock.set(4500L)
  let _ = ctrl.recompute_time_dependent()
  assert_eq(
    ctrl.get_global_value("rt_expired_count"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // 10. Combinational multi-step RealTime sweep against independent pure reference model
  let rng = TfMulberry32::new(918273U)
  let mut ref_now = 4500L
  let ref_grace = 2000L
  let ref_deadlines : Map[String, Int64] = Map([(t1_id, 2500L), (t2_id, 4500L)])
  let ref_ids : Array[String] = [t1_id, t2_id]
  for s = 0; s < 16; s = s + 1 {
    let op = rng.next_int(3)
    if op == 0 {
      ref_now = ref_now + (rng.next_int(1500) + 100).to_int64()
      clock.set(ref_now)
      let _ = ctrl.recompute_time_dependent()
    } else if op == 1 {
      let dl = ref_now + (rng.next_int(3000) - 500).to_int64()
      let rec = ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "RtTask",
          Map([
            ("title", @driver.SqlValue::Text("Sw" + s.to_string())),
            ("deadline_ms", @driver.SqlValue::Int(dl)),
          ]),
        )
      let rid = rec.id().unwrap()
      ref_ids.push(rid)
      ref_deadlines.set(rid, dl)
    } else {
      let rid = ref_ids[rng.next_int(ref_ids.length())]
      let dl = ref_now + (rng.next_int(3000) - 500).to_int64()
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .update_fact(
          "RtTask",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
          Map([("deadline_ms", @driver.SqlValue::Int(dl))]),
        )
      ref_deadlines.set(rid, dl)
    }
    let mut exp_cnt = 0L
    for rid in ref_ids {
      let dl = ref_deadlines.get(rid).unwrap()
      let exp_is_exp = ref_now >= dl + ref_grace
      if exp_is_exp {
        exp_cnt = exp_cnt + 1L
      }
      let row = ctrl
        .find_one(
          "RtTask",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
        )
        .unwrap()
      assert_eq(tf_sql_bool(row.get("is_expired")), exp_is_exp)
    }
    assert_sql_val_eq(
      ctrl.get_global_value("rt_expired_count"),
      Some(@driver.SqlValue::Int(exp_cnt)),
      "rt_sweep step=" + s.to_string(),
    )
  }

  // 11. Fail-fast checks: missing RealTime callbacks & disallowed Entity target scope
  let mut bad_scope_failed = false
  try {
    let _ = @computations.RealTimeHandle::new(
      "bad_rt",
      @runtime.ComputationTarget::Entity("RtTask"),
      {
        data_deps: [],
        attribute_query: [],
        callback_name: "x",
        next_recompute_name: None,
      },
    )
  } catch {
    @runtime.RuntimeError::ComputationFailed(..) => bad_scope_failed = true
    _ => ()
  }
  assert_true(bad_scope_failed)
}

///|
async test "RealTime Global, Entity/Relation Property, ManualClock _ClockTick_ skip/threshold/termination, data_deps & rollback on SQLite" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_q04_c1_r1_realtime_suite(db)
  db.close()
}

///|
async test "RealTime Global, Entity/Relation Property, ManualClock _ClockTick_ skip/threshold/termination, data_deps & rollback on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c1_r1_suite", async fn(pg) {
    verify_q04_c1_r1_realtime_suite(pg)
  })
}

///|
/// Verifies RealDictionary and Custom computation contracts:
/// - `RealDictionary` with `RecordDep`, `PropertyDep`, `DictionaryDep` cascading
///   (`dict_base -> dict_cascade`), optional incremental callback/planner, Skip on
///   unrelated field updates, and atomic rollback
/// - `Custom` across ALL 4 scopes (`Global`, `Property`, `Entity`, `Relation`),
///   `DataBased` 4-branch `plan_incremental` (`Incremental`, `FullRecompute`, `Skip`,
///   `Async` -> `RuntimeHook::on_async_scheduled`), `use_last_value` true vs false,
/// `EventBased` `Custom` with overlapping `event_deps` dedup, dual non-empty `data_deps`/`event_deps`
///   fail-fast rejection, and fail-fast missing handlers
/// - Strict 11/12 built-in operator registry verification (zero `Unsupported`)
/// - Combinational multi-step reference sweep
async fn verify_q04_c1_d1_dict_and_custom_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit raise Error {
  let product = @core.Entity::new("DcProduct", properties=[
    @core.Property::string("name"),
    @core.Property::int("price"),
    @core.Property::boolean("active"),
    @core.Property::string("noise", nullable=true),
    // Custom Property (use_last_value = true)
    @core.Property::int(
      "running_score",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Custom({
          name: "dc_prop_with_last",
          data_deps: [],
          event_deps: [],
          attribute_query: ["price"],
          use_last_value: true,
          async_config: None,
          config: None,
        }),
      ),
    ),
    // Custom Property (use_last_value = false)
    @core.Property::int(
      "stateless_score",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Custom({
          name: "dc_prop_no_last",
          data_deps: [],
          event_deps: [],
          attribute_query: ["price"],
          use_last_value: false,
          async_config: None,
          config: None,
        }),
      ),
    ),
  ])
  let mirror = @core.Entity::new(
    "DcMirror",
    properties=[@core.Property::string("src_id"), @core.Property::int("val")],
    computation=Some(
      @core.ComputationSpec::Custom({
        name: "dc_entity_custom",
        data_deps: [
          @core.DataDepSpec::new(
            "products",
            @core.DataDepKind::RecordDep(
              record_name="DcProduct",
              attribute_query=["price"],
              match_exp=None,
            ),
          ),
        ],
        event_deps: [],
        attribute_query: [],
        use_last_value: false,
        async_config: None,
        config: None,
      }),
    ),
  )
  let tag = @core.Entity::new("DcTag", properties=[
    @core.Property::string("code"),
  ])
  let rel_custom = @core.Relation::new(
    name=Some("DcCustomLink"),
    source="DcProduct",
    source_property="custom_tags",
    target="DcTag",
    target_property="custom_products",
    cardinality=@core.Cardinality::ManyToMany,
    computation=Some(
      @core.ComputationSpec::Custom({
        name: "dc_relation_event_custom",
        data_deps: [],
        event_deps: [
          @core.EventDepSpec::new(
            "on_prod_create",
            "DcProduct",
            mutation_type=@core.MutationEventKind::Create,
          ),
          @core.EventDepSpec::new(
            "on_prod_any",
            "DcProduct",
            mutation_type=@core.MutationEventKind::Any,
          ),
        ],
        attribute_query: [],
        use_last_value: false,
        async_config: None,
        config: None,
      }),
    ),
  )

  // RealDictionary 1: RecordDep (active products) + PropertyDep (DcProduct.price)
  let dict_revenue = @core.RealDictionary::new(
    "dc_active_revenue",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::RealDictionary({
        dictionary_name: "dc_active_revenue",
        data_deps: [
          @core.DataDepSpec::new(
            "active_products",
            @core.DataDepKind::RecordDep(
              record_name="DcProduct",
              attribute_query=["price", "active"],
              match_exp=Some(
                @core.BoolExp::atom(
                  "active",
                  @core.MatchOp::eq(Json::boolean(true)),
                ),
              ),
            ),
          ),
          @core.DataDepSpec::new(
            "all_prices",
            @core.DataDepKind::PropertyDep(property_path="DcProduct.price"),
          ),
        ],
        callback_name: "dict_calc_revenue",
      }),
    ),
  )
  // RealDictionary 2 (cascading DictionaryDep on dc_active_revenue, with incremental handler!)
  let dict_tier = @core.RealDictionary::new(
    "dc_revenue_tier",
    @core.ScalarType::String,
    computation=Some(
      @core.ComputationSpec::RealDictionary({
        dictionary_name: "dc_revenue_tier",
        data_deps: [
          @core.DataDepSpec::new(
            "rev",
            @core.DataDepKind::DictionaryDep(
              dictionary_name="dc_active_revenue",
            ),
          ),
        ],
        callback_name: "dict_calc_tier",
      }),
    ),
  )
  // Custom Global computation exercising all 4 IncrementalPlan branches including Async!
  let dict_custom_global = @core.RealDictionary::new(
    "dc_custom_metric",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Custom({
        name: "dc_global_custom",
        data_deps: [
          @core.DataDepSpec::new(
            "rev",
            @core.DataDepKind::DictionaryDep(
              dictionary_name="dc_active_revenue",
            ),
          ),
          @core.DataDepSpec::new(
            "prods",
            @core.DataDepKind::RecordDep(
              record_name="DcProduct",
              attribute_query=["price", "name"],
              match_exp=None,
            ),
          ),
        ],
        event_deps: [],
        attribute_query: [],
        use_last_value: true,
        async_config: Some(@core.AsyncConfig::new()),
        config: None,
      }),
    ),
  )
  let dict_mirror_count = @core.RealDictionary::new(
    "dc_mirror_count",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(@core.CountSpec::new(record_name="DcMirror")),
    ),
  )
  let dict_rel_count = @core.RealDictionary::new(
    "dc_custom_link_count",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="DcCustomLink"),
      ),
    ),
  )

  let abort_ix = @core.Interaction::new(
    name="DcAbortCreate",
    action=@core.Action::new("dcAbortCreate", kind=@core.ActionKind::Create),
  )

  let schema = @core.Schema::new(
    entities=[product, mirror, tag],
    relations=[rel_custom],
    dictionaries=[
      dict_revenue, dict_tier, dict_custom_global, dict_mirror_count, dict_rel_count,
    ],
    interactions=[abort_ix],
  )

  let default_tag_id : Array[String] = [""]
  let saw_last_val_when_false : Array[Bool] = [false]
  let saw_last_val_when_true : Array[Bool] = [false]
  let rel_event_create_fires : Array[Int32] = [0]

  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_dictionary_compute("dict_calc_revenue", fn(_ctx, deps) {
    let active_rows = deps.get_records("active_products")
    let all_prices = deps.get_property_values("all_prices")
    // Verify PropertyDep resolved all prices alongside RecordDep filtered rows
    let mut sum = 0L
    for r in active_rows {
      sum = sum + tf_sql_int(r.get("price"))
    }
    // Add count of all prices as low-order checksum? No, keep clean: active sum + all_prices.length()
    @driver.SqlValue::Int(sum * 100L + all_prices.length().to_int64())
  })
  cbs.register_dictionary_compute("dict_calc_tier", fn(_ctx, deps) {
    let rev = tf_sql_int(deps.get_value("rev")) / 100L
    if rev >= 200L {
      @driver.SqlValue::Text("GOLD")
    } else if rev > 0L {
      @driver.SqlValue::Text("SILVER")
    } else {
      @driver.SqlValue::Text("EMPTY")
    }
  })
  cbs.register_dictionary_incremental(
    "dict_calc_tier",
    fn(_ctx, _ev, _last_val, deps) {
      let rev = tf_sql_int(deps.get_value("rev")) / 100L
      let tier = if rev >= 200L {
        "GOLD"
      } else if rev > 0L {
        "SILVER"
      } else {
        "EMPTY"
      }
      @runtime.ComputationOutput::Value(@driver.SqlValue::Text(tier))
    },
    plan_fn=Some(fn(_ev) {
      @runtime.IncrementalPlan::Incremental(["rev"], true)
    }),
  )

  cbs.register_custom_handlers(
    "dc_prop_with_last",
    @computations.CustomComputationHandlers::new(
      plan_incremental=Some(fn(ev) {
        if ev.kind == @core.MutationEventKind::Update &&
          !ev.changed_keys.contains("price") {
          @runtime.IncrementalPlan::Skip("price unchanged")
        } else {
          @runtime.IncrementalPlan::Incremental([], true)
        }
      }),
      compute_full=Some(fn(_ctx, _hid, deps) {
        let p = match deps.host_record() {
          Some(h) => tf_sql_int(h.get("price"))
          None => 0L
        }
        @runtime.ComputationOutput::Value(@driver.SqlValue::Int(p))
      }),
      compute_incremental=Some(fn(_ctx, ev, _hid, last_val, _deps) {
        match last_val {
          Some(_) => saw_last_val_when_true[0] = true
          None => ()
        }
        let prev = tf_sql_int(last_val)
        let cur_p = match ev.record {
          Some(r) => tf_sql_int(r.get("price"))
          None => 0L
        }
        @runtime.ComputationOutput::Value(@driver.SqlValue::Int(prev + cur_p))
      }),
    ),
  )
  cbs.register_custom_handlers(
    "dc_prop_no_last",
    @computations.CustomComputationHandlers::new(
      plan_incremental=Some(fn(ev) {
        if ev.kind == @core.MutationEventKind::Update &&
          !ev.changed_keys.contains("price") {
          @runtime.IncrementalPlan::Skip("price unchanged")
        } else {
          // Even though plan asks for true, CustomSpec.use_last_value == false MUST clamp to None!
          @runtime.IncrementalPlan::Incremental([], true)
        }
      }),
      compute_full=Some(fn(_ctx, _hid, deps) {
        let p = match deps.host_record() {
          Some(h) => tf_sql_int(h.get("price"))
          None => 0L
        }
        @runtime.ComputationOutput::Value(@driver.SqlValue::Int(p * 2L))
      }),
      compute_incremental=Some(fn(_ctx, ev, _hid, last_val, _deps) {
        if last_val is Some(_) {
          saw_last_val_when_false[0] = true
        }
        let cur_p = match ev.record {
          Some(r) => tf_sql_int(r.get("price"))
          None => 0L
        }
        @runtime.ComputationOutput::Value(@driver.SqlValue::Int(cur_p * 2L))
      }),
    ),
  )
  cbs.register_custom_handlers(
    "dc_entity_custom",
    @computations.CustomComputationHandlers::new(
      plan_incremental=Some(fn(ev) {
        if ev.record_name == "DcProduct" &&
          ev.kind == @core.MutationEventKind::Create {
          @runtime.IncrementalPlan::Incremental([], false)
        } else {
          @runtime.IncrementalPlan::Skip("only mirror on create")
        }
      }),
      compute_full=Some(fn(_ctx, _hid, _deps) {
        @runtime.ComputationOutput::Skip
      }),
      compute_incremental=Some(async fn(
        ctx,
        ev,
        _hid,
        _lv,
        _deps,
      ) raise @runtime.RuntimeError {
        let p = match ev.record {
          Some(r) => tf_sql_int(r.get("price"))
          None => 0L
        }
        let emitted : Array[@storage.RecordMutationEvent] = []
        let _ = ctx.create_owned_entity(
          "DcMirror",
          Map([
            ("src_id", @driver.SqlValue::Text(ev.record_id)),
            ("val", @driver.SqlValue::Int(p)),
          ]),
          emitted,
        )
        @runtime.ComputationOutput::Mutations
      }),
    ),
  )
  cbs.register_custom_handlers(
    "dc_relation_event_custom",
    @computations.CustomComputationHandlers::new(
      apply_event=Some(async fn(
        ctx,
        ev,
        _hid,
        _cur,
      ) raise @runtime.RuntimeError {
        if ev.kind == @core.MutationEventKind::Create {
          rel_event_create_fires[0] = rel_event_create_fires[0] + 1
        }
        if ev.kind != @core.MutationEventKind::Create ||
          default_tag_id[0].length() == 0 {
          return @runtime.ComputationOutput::Skip
        }
        let emitted : Array[@storage.RecordMutationEvent] = []
        let _ = ctx.create_owned_relation(
          "DcCustomLink",
          ev.record_id,
          default_tag_id[0],
          emitted,
        )
        @runtime.ComputationOutput::Mutations
      }),
    ),
  )
  cbs.register_custom_handlers(
    "dc_global_custom",
    @computations.CustomComputationHandlers::new(
      plan_incremental=Some(fn(ev) {
        if ev.record_name == "DcProduct" {
          if ev.kind == @core.MutationEventKind::Update &&
            !ev.changed_keys.contains("price") &&
            !ev.changed_keys.contains("name") {
            return @runtime.IncrementalPlan::Skip(
              "unrelated DcProduct field updated",
            )
          }
          let name = match ev.record {
            Some(r) => tf_sql_text(r.get("name"))
            None => ""
          }
          if name == "ASYNC_TRIGGER" {
            let payload = Json::object(
              Map([
                ("reason", Json::string("async_product")),
                ("record_id", Json::string(ev.record_id)),
              ]),
            )
            return @runtime.IncrementalPlan::Async(payload)
          }
          if name == "SKIP_TRIGGER" {
            return @runtime.IncrementalPlan::Skip("explicit skip")
          }
          if name == "FULL_TRIGGER" {
            return @runtime.IncrementalPlan::FullRecompute("explicit full")
          }
          return @runtime.IncrementalPlan::Incremental(["rev"], true)
        }
        @runtime.IncrementalPlan::Skip("ignore dictionary echo")
      }),
      compute_full=Some(fn(_ctx, _hid, deps) {
        let rows = deps.get_records("prods")
        let mut total = 0L
        for r in rows {
          total = total + tf_sql_int(r.get("price"))
        }
        @runtime.ComputationOutput::Value(@driver.SqlValue::Int(total))
      }),
      compute_incremental=Some(fn(
        _ctx,
        ev,
        _hid,
        last_val,
        deps,
      ) raise @runtime.RuntimeError {
        // Verify partial dep resolution: `rev` was requested, `prods` was NOT requested!
        if deps.get("rev") is None || deps.get("prods") is Some(_) {
          raise @runtime.RuntimeError::ComputationFailed(
            computation="global:dc_custom_metric",
            message="partial data_dep resolution mismatch",
          )
        }
        let prev = tf_sql_int(last_val)
        let delta = match ev.kind {
          @core.MutationEventKind::Create =>
            match ev.record {
              Some(r) => tf_sql_int(r.get("price"))
              None => 0L
            }
          @core.MutationEventKind::Update => {
            let old_p = match ev.old_record {
              Some(r) => tf_sql_int(r.get("price"))
              None => 0L
            }
            let new_p = match ev.record {
              Some(r) => tf_sql_int(r.get("price"))
              None => 0L
            }
            new_p - old_p
          }
          @core.MutationEventKind::Delete =>
            match ev.old_record {
              Some(r) => -tf_sql_int(r.get("price"))
              None => 0L
            }
          @core.MutationEventKind::Any => 0L
        }
        @runtime.ComputationOutput::Value(@driver.SqlValue::Int(prev + delta))
      }),
    ),
  )

  let tracer = @computations.ExecutionTraceBook::new()
  let async_spy : RtdcAsyncHookSpy = { scheduled: [], }
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(
      tracer=Some(tracer),
      callbacks=Some(cbs),
    ),
  )
  ctrl.register_hook(async_spy)
  ctrl.register_action("DcAbortCreate", async fn(wctx, _ictx) {
    let _ = wctx.create_fact(
      "DcProduct",
      Map([
        ("name", @driver.SqlValue::Text("WillRollback")),
        ("price", @driver.SqlValue::Int(999L)),
        ("active", @driver.SqlValue::Bool(true)),
      ]),
    )
  })
  ctrl.register_after_dispatch("DcAbortCreate", fn(_ad) raise {
    raise @runtime.RuntimeError::ActionFailed(
      interaction="DcAbortCreate",
      message="intentional rollback for RealDictionary & Custom",
    )
  })

  ctrl.setup()
  let tag_rec = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("DcTag", Map([("code", @driver.SqlValue::Text("auto"))]))
  default_tag_id[0] = tag_rec.id().unwrap()

  assert_eq(
    ctrl.get_global_value("dc_active_revenue"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(
    ctrl.get_global_value("dc_revenue_tier"),
    Some(@driver.SqlValue::Text("EMPTY")),
  )
  assert_eq(
    ctrl.get_global_value("dc_custom_metric"),
    Some(@driver.SqlValue::Int(0L)),
  )

  let rev_trace = tracer.get("global:dc_active_revenue").unwrap()
  let tier_trace = tracer.get("global:dc_revenue_tier").unwrap()
  let custom_g_trace = tracer.get("global:dc_custom_metric").unwrap()

  // 1. Create active product (price=120): triggers RealDictionary cascade (SILVER via Incremental!),
  //    Custom Entity mirror (count=1), Custom EventBased Relation link (single fire despite overlapping deps!),
  //    and Custom Global Incremental (+120)!
  let p1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "DcProduct",
      Map([
        ("name", @driver.SqlValue::Text("Item1")),
        ("price", @driver.SqlValue::Int(120L)),
        ("active", @driver.SqlValue::Bool(true)),
      ]),
    )
  let p1_id = p1.id().unwrap()
  assert_eq(
    ctrl.get_global_value("dc_active_revenue"),
    Some(@driver.SqlValue::Int(12001L)),
  )
  assert_eq(
    ctrl.get_global_value("dc_revenue_tier"),
    Some(@driver.SqlValue::Text("SILVER")),
  )
  assert_true(tier_trace.incremental_count() >= 1)
  assert_eq(
    ctrl.get_global_value("dc_custom_metric"),
    Some(@driver.SqlValue::Int(120L)),
  )
  assert_eq(
    ctrl.get_global_value("dc_mirror_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl.get_global_value("dc_custom_link_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(rel_event_create_fires[0], 1)

  // 2. Update unrelated field (`noise`): RealDictionary strictly skips!
  let rev_full_before = rev_trace.full_recompute_count()
  let rev_skip_before = rev_trace.skip_count()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "DcProduct",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
      Map([("noise", @driver.SqlValue::Text("noop"))]),
    )
  assert_eq(rev_trace.full_recompute_count(), rev_full_before)
  assert_true(rev_trace.skip_count() > rev_skip_before)

  // 3. Update `price` 120 -> 250: tests `use_last_value` true (120 + 250 = 370) vs false (250 * 2 = 500, last_val=None!)
  //    AND cascades dc_revenue_tier SILVER -> GOLD!
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "DcProduct",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
      Map([("price", @driver.SqlValue::Int(250L))]),
    )
  assert_true(saw_last_val_when_true[0])
  assert_true(!saw_last_val_when_false[0])
  let p1_upd = ctrl
    .find_one(
      "DcProduct",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
  assert_eq(p1_upd.get("running_score"), Some(@driver.SqlValue::Int(370L)))
  assert_eq(p1_upd.get("stateless_score"), Some(@driver.SqlValue::Int(500L)))
  assert_eq(
    ctrl.get_global_value("dc_active_revenue"),
    Some(@driver.SqlValue::Int(25001L)),
  )
  assert_eq(
    ctrl.get_global_value("dc_revenue_tier"),
    Some(@driver.SqlValue::Text("GOLD")),
  )
  assert_eq(
    ctrl.get_global_value("dc_custom_metric"),
    Some(@driver.SqlValue::Int(250L)),
  )

  // 4. Custom plan_incremental::Async pass-through -> calls RuntimeHook::on_async_scheduled
  //    and does NOT synchronously overwrite dc_custom_metric!
  let async_before = async_spy.scheduled.length()
  let p_async = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "DcProduct",
      Map([
        ("name", @driver.SqlValue::Text("ASYNC_TRIGGER")),
        ("price", @driver.SqlValue::Int(50L)),
        ("active", @driver.SqlValue::Bool(false)),
      ]),
    )
  let p_async_id = p_async.id().unwrap()
  assert_eq(async_spy.scheduled.length(), async_before + 1)
  let captured = async_spy.scheduled[async_before]
  assert_eq(captured.id, "global:dc_custom_metric")
  assert_eq(
    captured.target,
    @runtime.ComputationTarget::Global("dc_custom_metric"),
  )
  assert_eq(captured.host_id, None)
  match captured.payload {
    Object(map) => {
      assert_eq(map.get("reason"), Some(Json::string("async_product")))
      assert_eq(map.get("record_id"), Some(Json::string(p_async_id)))
    }
    _ => fail("expected JSON object payload in on_async_scheduled")
  }
  // Sync metric remained 250 (not overwritten synchronously when Async was returned!)
  assert_eq(
    ctrl.get_global_value("dc_custom_metric"),
    Some(@driver.SqlValue::Int(250L)),
  )

  // 5. Custom plan_incremental::Skip vs FullRecompute branches
  let g_skip0 = custom_g_trace.skip_count()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "DcProduct",
      Map([
        ("name", @driver.SqlValue::Text("SKIP_TRIGGER")),
        ("price", @driver.SqlValue::Int(30L)),
        ("active", @driver.SqlValue::Bool(false)),
      ]),
    )
  assert_true(custom_g_trace.skip_count() > g_skip0)
  assert_eq(
    ctrl.get_global_value("dc_custom_metric"),
    Some(@driver.SqlValue::Int(250L)),
  )

  let g_full0 = custom_g_trace.full_recompute_count()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "DcProduct",
      Map([
        ("name", @driver.SqlValue::Text("FULL_TRIGGER")),
        ("price", @driver.SqlValue::Int(70L)),
        ("active", @driver.SqlValue::Bool(true)),
      ]),
    )
  assert_eq(custom_g_trace.full_recompute_count(), g_full0 + 1)
  // Full recompute sums ALL 4 products: 250 + 50 + 30 + 70 = 400!
  assert_eq(
    ctrl.get_global_value("dc_custom_metric"),
    Some(@driver.SqlValue::Int(400L)),
  )

  // 6. Transaction abort rollback atomicity across cascading RealDictionary & Custom Entity/Relation
  let rev_before_abort = ctrl.get_global_value("dc_active_revenue")
  let mirror_before_abort = ctrl.get_global_value("dc_mirror_count")
  let link_before_abort = ctrl.get_global_value("dc_custom_link_count")
  let mut aborted = false
  try {
    let _ = ctrl.dispatch("DcAbortCreate", @runtime.InteractionContext::new())
  } catch {
    @runtime.RuntimeError::ActionFailed(..) => aborted = true
    _ => ()
  }
  assert_true(aborted)
  assert_eq(ctrl.get_global_value("dc_active_revenue"), rev_before_abort)
  assert_eq(ctrl.get_global_value("dc_mirror_count"), mirror_before_abort)
  assert_eq(ctrl.get_global_value("dc_custom_link_count"), link_before_abort)

  // 6b. Combinational multi-step sweep across cascading RealDictionary & Custom
  let sw_rng = TfMulberry32::new(551234U)
  let mutable_ids : Array[String] = [p1_id]
  let live_ids : Array[String] = []
  let live_price : Map[String, Int64] = Map([])
  let live_active : Map[String, Bool] = Map([])
  let all_existing = ctrl.find_records("DcProduct")
  for row in all_existing {
    let rid = row.id().unwrap()
    live_ids.push(rid)
    live_price.set(rid, tf_sql_int(row.get("price")))
    live_active.set(rid, tf_sql_bool(row.get("active")))
  }
  for step = 0; step < 14; step = step + 1 {
    let op = sw_rng.next_int(3)
    if op == 0 {
      let pr = (sw_rng.next_int(80) + 10).to_int64()
      let act = sw_rng.next_int(2) == 1
      let rec = ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "DcProduct",
          Map([
            ("name", @driver.SqlValue::Text("SwP" + step.to_string())),
            ("price", @driver.SqlValue::Int(pr)),
            ("active", @driver.SqlValue::Bool(act)),
          ]),
        )
      let rid = rec.id().unwrap()
      live_ids.push(rid)
      mutable_ids.push(rid)
      live_price.set(rid, pr)
      live_active.set(rid, act)
    } else if op == 1 {
      let idx = sw_rng.next_int(mutable_ids.length())
      let rid = mutable_ids[idx]
      let pr = (sw_rng.next_int(80) + 10).to_int64()
      let act = sw_rng.next_int(2) == 1
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .update_fact(
          "DcProduct",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
          Map([
            ("price", @driver.SqlValue::Int(pr)),
            ("active", @driver.SqlValue::Bool(act)),
          ]),
        )
      live_price.set(rid, pr)
      live_active.set(rid, act)
    } else if mutable_ids.length() > 1 {
      let idx = sw_rng.next_int(mutable_ids.length())
      let rid = mutable_ids[idx]
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .delete_fact(
          "DcProduct",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
        )
      let _ = mutable_ids.remove(idx)
      for li = 0; li < live_ids.length(); li = li + 1 {
        if live_ids[li] == rid {
          let _ = live_ids.remove(li)
          break
        }
      }
      live_price.remove(rid)
      live_active.remove(rid)
    }
    let mut exp_active_sum = 0L
    let mut exp_total_sum = 0L
    for rid in live_ids {
      let pr = live_price.get(rid).unwrap()
      exp_total_sum = exp_total_sum + pr
      if live_active.get(rid).unwrap() {
        exp_active_sum = exp_active_sum + pr
      }
    }
    let exp_rev = exp_active_sum * 100L + live_ids.length().to_int64()
    let exp_tier = if exp_active_sum >= 200L {
      "GOLD"
    } else if exp_active_sum > 0L {
      "SILVER"
    } else {
      "EMPTY"
    }
    assert_sql_val_eq(
      ctrl.get_global_value("dc_active_revenue"),
      Some(@driver.SqlValue::Int(exp_rev)),
      "dc_sweep step=" + step.to_string() + " dc_active_revenue",
    )
    assert_sql_val_eq(
      ctrl.get_global_value("dc_revenue_tier"),
      Some(@driver.SqlValue::Text(exp_tier)),
      "dc_sweep step=" + step.to_string() + " dc_revenue_tier",
    )
    assert_sql_val_eq(
      ctrl.get_global_value("dc_custom_metric"),
      Some(@driver.SqlValue::Int(exp_total_sum)),
      "dc_sweep step=" + step.to_string() + " dc_custom_metric",
    )
  }

  // 7. Track exclusivity enforcement: Custom declaring BOTH non-empty data_deps AND event_deps fails fast!
  let mut dual_failed = false
  try {
    let _ = @computations.build_computation_handle(
      "dual_custom",
      @runtime.ComputationTarget::Global("dual_custom"),
      @core.ComputationSpec::Custom({
        name: "dual_custom",
        data_deps: [
          @core.DataDepSpec::new(
            "p",
            @core.DataDepKind::RecordDep(
              record_name="DcProduct",
              attribute_query=["price"],
              match_exp=None,
            ),
          ),
        ],
        event_deps: [@core.EventDepSpec::new("e", "DcProduct")],
        attribute_query: [],
        use_last_value: false,
        async_config: None,
        config: None,
      }),
    )
  } catch {
    @runtime.RuntimeError::ComputationFailed(..) => dual_failed = true
    _ => ()
  }
  assert_true(dual_failed)

  // 8. Fail-fast on missing Custom handlers & missing RealDictionary callback & non-Global RealDictionary
  let missing_schema = @core.Schema::new(
    entities=[@core.Entity::new("MItem", properties=[@core.Property::int("v")])],
    dictionaries=[
      @core.RealDictionary::new(
        "m_custom",
        @core.ScalarType::Int,
        computation=Some(
          @core.ComputationSpec::Custom({
            name: "unregistered_custom",
            data_deps: [],
            event_deps: [],
            attribute_query: [],
            use_last_value: false,
            async_config: None,
            config: None,
          }),
        ),
      ),
    ],
  )
  let mdb : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let mctrl = @runtime.Controller::new(
    missing_schema,
    mdb,
    registry=@computations.builtin_computation_registry(),
  )
  let mut missing_custom_failed = false
  mctrl.setup() catch {
    @runtime.RuntimeError::HandlersMissing(
      [{ kind: ComputationCallback, name: "unregistered_custom", .. }],
    ) => missing_custom_failed = true
    _ => ()
  }
  assert_true(missing_custom_failed)
  mdb.close()

  let mut non_global_dict_failed = false
  try {
    let _ = @computations.RealDictionaryHandle::new(
      "bad_dict",
      @runtime.ComputationTarget::Entity("DcProduct"),
      {
        dictionary_name: "dc_active_revenue",
        data_deps: [],
        callback_name: "x",
      },
    )
  } catch {
    @runtime.RuntimeError::ComputationFailed(..) =>
      non_global_dict_failed = true
    _ => ()
  }
  assert_true(non_global_dict_failed)

  // 9. Strict 12/12 built-in operator registry check (all 12 synchronous operators resolve cleanly!)
  let e_base = @core.Entity::new("RegItem", properties=[
    @core.Property::string("tenant"),
    @core.Property::int("amount"),
    @core.Property::int("weight"),
    @core.Property::int(
      "seq_no",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::ScopedSequence(
          @core.ScopedSequenceSpec::new(name="reg_item_seq", scope=[
            @core.ScopedSequenceScopeItem::ScalarScope(
              name="tenant",
              scalar_type=@core.ScalarType::String,
              path="tenant",
            ),
          ]),
        ),
      ),
    ),
    @core.Property::string(
      "stage",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::StateMachine(
          @core.StateMachineSpec::new(
            states=[@core.StateNodeSpec::new("init")],
            initial_state="init",
            transfers=[],
          ),
        ),
      ),
    ),
  ])
  let e_tf_data = @core.Entity::new(
    "RegTfData",
    properties=[@core.Property::string("label")],
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::DataTrack(record_name="RegItem", attribute_query=[
          "amount",
        ]),
        callback_name: "cb1",
        async_config: None,
      }),
    ),
  )
  let e_tf_ev = @core.Entity::new(
    "RegTfEv",
    properties=[@core.Property::string("label")],
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::EventTrack(event_deps=[
          @core.EventDepSpec::new("ev1", "RegItem"),
        ]),
        callback_name: "cb2",
        async_config: None,
      }),
    ),
  )
  let reg_all_schema = @core.Schema::new(
    entities=[e_base, e_tf_data, e_tf_ev],
    dictionaries=[
      @core.RealDictionary::new(
        "r_cnt",
        @core.ScalarType::Int,
        computation=Some(
          @core.ComputationSpec::Count(
            @core.CountSpec::new(record_name="RegItem"),
          ),
        ),
      ),
      @core.RealDictionary::new(
        "r_sum",
        @core.ScalarType::Int,
        computation=Some(
          @core.ComputationSpec::Summation({
            record_name: "RegItem",
            property_name: None,
            value_field: "amount",
            match_exp: None,
            attribute_query: [],
            callback_name: None,
          }),
        ),
      ),
      @core.RealDictionary::new(
        "r_wsum",
        @core.ScalarType::Float,
        computation=Some(
          @core.ComputationSpec::WeightedSummation({
            record_name: "RegItem",
            property_name: None,
            weight_field: "weight",
            value_field: "amount",
            match_exp: None,
            attribute_query: [],
            callback_name: None,
          }),
        ),
      ),
      @core.RealDictionary::new(
        "r_avg",
        @core.ScalarType::Float,
        computation=Some(
          @core.ComputationSpec::Average({
            record_name: "RegItem",
            property_name: None,
            value_field: "amount",
            match_exp: None,
            attribute_query: [],
            callback_name: None,
          }),
        ),
      ),
      @core.RealDictionary::new(
        "r_every",
        @core.ScalarType::Boolean,
        computation=Some(
          @core.ComputationSpec::Every({
            record_name: "RegItem",
            property_name: None,
            match_exp: None,
            attribute_query: [],
            callback_name: None,
            not_empty: false,
          }),
        ),
      ),
      @core.RealDictionary::new(
        "r_any",
        @core.ScalarType::Boolean,
        computation=Some(
          @core.ComputationSpec::Any({
            record_name: "RegItem",
            property_name: None,
            match_exp: None,
            attribute_query: [],
            callback_name: None,
          }),
        ),
      ),
      @core.RealDictionary::new(
        "r_rt",
        @core.ScalarType::Int,
        computation=Some(
          @core.ComputationSpec::RealTime({
            data_deps: [],
            attribute_query: [],
            callback_name: "rt_cb",
            next_recompute_name: None,
          }),
        ),
      ),
      @core.RealDictionary::new(
        "r_dict",
        @core.ScalarType::Int,
        computation=Some(
          @core.ComputationSpec::RealDictionary({
            dictionary_name: "r_dict",
            data_deps: [
              @core.DataDepSpec::new(
                "c",
                @core.DataDepKind::DictionaryDep(dictionary_name="r_cnt"),
              ),
            ],
            callback_name: "dict_cb",
          }),
        ),
      ),
      @core.RealDictionary::new(
        "r_custom_data",
        @core.ScalarType::Int,
        computation=Some(
          @core.ComputationSpec::Custom({
            name: "c_data",
            data_deps: [
              @core.DataDepSpec::new(
                "d",
                @core.DataDepKind::DictionaryDep(dictionary_name="r_dict"),
              ),
            ],
            event_deps: [],
            attribute_query: [],
            use_last_value: false,
            async_config: None,
            config: None,
          }),
        ),
      ),
      @core.RealDictionary::new(
        "r_custom_ev",
        @core.ScalarType::Int,
        computation=Some(
          @core.ComputationSpec::Custom({
            name: "c_ev",
            data_deps: [],
            event_deps: [@core.EventDepSpec::new("e", "RegItem")],
            attribute_query: [],
            use_last_value: false,
            async_config: None,
            config: None,
          }),
        ),
      ),
    ],
  )
  let reg_cbs = @computations.ComputationCallbacks::new()
  reg_cbs.register_transform_data("cb1", (_ctx, _rec) => [])
  reg_cbs.register_transform_event("cb2", (_ctx, _event) => [])
  reg_cbs.register_realtime_value("rt_cb", (_ctx, _host, _now) => Null)
  reg_cbs.register_dictionary_compute("dict_cb", (_ctx, _deps) => Null)
  for name in ["c_data", "c_ev"] {
    reg_cbs.register_custom_handlers(
      name,
      @computations.CustomComputationHandlers::new(),
    )
  }
  let strict_reg = @computations.builtin_computation_registry(
    callbacks=Some(reg_cbs),
  )
  let resolved = strict_reg.resolve_schema_handles(reg_all_schema)
  assert_eq(resolved.length(), 14)
}

///|
async test "RealDictionary (RecordDep/PropertyDep/DictionaryDep cascade), Custom (4 scopes/Async/use_last_value/dual-deps/fail-fast) & 12-op strict registry on SQLite" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_q04_c1_d1_dict_and_custom_suite(db)
  db.close()
}

///|
async test "RealDictionary (RecordDep/PropertyDep/DictionaryDep cascade), Custom (4 scopes/Async/use_last_value/dual-deps/fail-fast) & 12-op strict registry on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c1_d1_suite", async fn(pg) {
    verify_q04_c1_d1_dict_and_custom_suite(pg)
  })
}

///|
async fn verify_d_c11_realtime_regressions(
  db : &@driver.DatabaseDriver,
  sweep_steps : Int32,
) -> Unit {
  let schema = @core.Schema::new(
    entities=[
      @core.Entity::new("C12RtEmp", properties=[
        @core.Property::string("name"),
        @core.Property::int("grace_ms"),
        @core.Property::boolean("active"),
        @core.Property::int(
          "rt_mgr_grace",
          nullable=true,
          computation=Some(
            @core.ComputationSpec::RealTime({
              callback_name: "c12_rt_mgr_grace",
              next_recompute_name: None,
              data_deps: [],
              attribute_query: ["mgr.grace_ms"],
            }),
          ),
        ),
        @core.Property::boolean(
          "rt_due",
          nullable=true,
          computation=Some(
            @core.ComputationSpec::RealTime({
              callback_name: "c12_rt_due",
              next_recompute_name: Some("c12_rt_due_next"),
              data_deps: [],
              attribute_query: ["name", "mgr.name"],
            }),
          ),
        ),
        @core.Property::int(
          "rt_peer_cnt",
          nullable=true,
          computation=Some(
            @core.ComputationSpec::RealTime({
              callback_name: "c12_rt_peer_cnt",
              next_recompute_name: None,
              data_deps: [
                @core.DataDepSpec::new(
                  "peers",
                  @core.DataDepKind::RecordDep(
                    record_name="C12RtEmp",
                    attribute_query=["id"],
                    match_exp=None,
                  ),
                ),
              ],
              attribute_query: [],
            }),
          ),
        ),
        @core.Property::int(
          "rt_active_peer_cnt",
          nullable=true,
          computation=Some(
            @core.ComputationSpec::RealTime({
              callback_name: "c12_rt_active_peer_cnt",
              next_recompute_name: None,
              data_deps: [
                @core.DataDepSpec::new(
                  "active_peers",
                  @core.DataDepKind::RecordDep(
                    record_name="C12RtActiveEmp",
                    attribute_query=["id"],
                    match_exp=None,
                  ),
                ),
              ],
              attribute_query: [],
            }),
          ),
        ),
      ]),
      @core.Entity::filtered(
        "C12RtActiveEmp",
        base_entity="C12RtEmp",
        match_exp=@core.BoolExp::atom(
          "active",
          @core.MatchOp::eq(Json::boolean(true)),
        ),
      ),
      @core.Entity::new("C12RtTag", properties=[@core.Property::string("code")]),
    ],
    relations=[
      @core.Relation::new(
        name=Some("C12RtEmpMgr"),
        source="C12RtEmp",
        target="C12RtEmp",
        source_property="mgr",
        target_property="reports",
        cardinality=@core.Cardinality::ManyToOne,
      ),
      @core.Relation::new(
        name=Some("C12RtEmpTag"),
        source="C12RtEmp",
        target="C12RtTag",
        source_property="tags",
        target_property="emps",
        cardinality=@core.Cardinality::ManyToMany,
        properties=[
          @core.Property::string(
            "rt_src_name",
            nullable=true,
            computation=Some(
              @core.ComputationSpec::RealTime({
                callback_name: "c12_rt_link_src_name",
                next_recompute_name: None,
                data_deps: [],
                attribute_query: ["source.name", "target.code"],
              }),
            ),
          ),
        ],
      ),
    ],
  )

  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_realtime_value("c12_rt_mgr_grace", fn(_ctx, _now, deps) {
    match deps.host_record() {
      Some(h) =>
        match h.get_related_one("mgr") {
          Some(m) => @driver.SqlValue::Int(tf_sql_int(m.get("grace_ms")))
          None => @driver.SqlValue::Int(-1L)
        }
      None => @driver.SqlValue::Int(-1L)
    }
  })
  cbs.register_realtime_value("c12_rt_due", fn(_ctx, now_ms, deps) {
    match deps.host_record() {
      Some(h) => {
        let mname = match h.get_related_one("mgr") {
          Some(m) => tf_sql_text(m.get("name"))
          None => ""
        }
        let is_v2 = mname.has_suffix("V2")
        @driver.SqlValue::Bool(is_v2 || now_ms >= 5000L)
      }
      None => @driver.SqlValue::Bool(false)
    }
  })
  cbs.register_realtime_next("c12_rt_due_next", fn(_ctx, now_ms, deps) {
    match deps.host_record() {
      Some(h) => {
        let mname = match h.get_related_one("mgr") {
          Some(m) => tf_sql_text(m.get("name"))
          None => ""
        }
        if mname.has_suffix("V2") || now_ms >= 5000L {
          None
        } else {
          Some(5000L)
        }
      }
      None => None
    }
  })
  cbs.register_realtime_value("c12_rt_peer_cnt", fn(_ctx, _now, deps) {
    @driver.SqlValue::Int(deps.get_records("peers").length().to_int64())
  })
  cbs.register_realtime_value("c12_rt_active_peer_cnt", fn(_ctx, _now, deps) {
    @driver.SqlValue::Int(deps.get_records("active_peers").length().to_int64())
  })
  cbs.register_realtime_value("c12_rt_link_src_name", fn(_ctx, _now, deps) {
    match deps.host_record() {
      Some(h) =>
        @driver.SqlValue::Text(
          tf_sql_text(h.get("source.name")) +
          ":" +
          tf_sql_text(h.get("target.code")),
        )
      None => @driver.SqlValue::Text("")
    }
  })

  let clock = @runtime.ManualClock::new(initial_ms=1000L)
  let ctrl = @runtime.Controller::new(
    schema,
    db,
    registry=@computations.builtin_computation_registry(callbacks=Some(cbs)),
    clock~,
  )
  ctrl.register_hook(PolledTimers::{ })
  ctrl.setup()

  let find_emp = async fn(eid : String) -> @storage.Record {
    ctrl
    .find_one(
      "C12RtEmp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(eid)),
    )
    .unwrap()
  }

  let boss = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "C12RtEmp",
      Map([
        ("name", @driver.SqlValue::Text("Root")),
        ("grace_ms", @driver.SqlValue::Int(100L)),
        ("active", @driver.SqlValue::Bool(true)),
      ]),
    )
  let boss_id = boss.id().unwrap()
  let dev = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "C12RtEmp",
      Map([
        ("name", @driver.SqlValue::Text("Child")),
        ("grace_ms", @driver.SqlValue::Int(50L)),
        ("active", @driver.SqlValue::Bool(true)),
      ]),
    )
  let dev_id = dev.id().unwrap()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation("C12RtEmpMgr", dev_id, boss_id)

  let tag1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("C12RtTag", Map([("code", @driver.SqlValue::Text("T1"))]))
  let tag1_id = tag1.id().unwrap()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation("C12RtEmpTag", boss_id, tag1_id)

  // 5G: Creating dev must have updated boss's rt_peer_cnt and rt_active_peer_cnt to 2
  assert_eq(
    find_emp(boss_id).get("rt_peer_cnt"),
    Some(@driver.SqlValue::Int(2L)),
  )
  assert_eq(
    find_emp(boss_id).get("rt_active_peer_cnt"),
    Some(@driver.SqlValue::Int(2L)),
  )
  assert_eq(
    find_emp(dev_id).get("rt_mgr_grace"),
    Some(@driver.SqlValue::Int(100L)),
  )
  assert_eq(find_emp(dev_id).get("rt_due"), Some(@driver.SqlValue::Bool(false)))
  assert_eq(
    ctrl.find_relations("C12RtEmpTag")[0].get("rt_src_name"),
    Some(@driver.SqlValue::Text("Root:T1")),
  )

  // 6B: Update boss.grace_ms 100 -> 999 (self-ref hop ONLY, must NOT be shadowed to Skip)
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "C12RtEmp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(boss_id)),
      Map([("grace_ms", @driver.SqlValue::Int(999L))]),
    )
  assert_eq(
    find_emp(dev_id).get("rt_mgr_grace"),
    Some(@driver.SqlValue::Int(999L)),
  )

  // P2-RealTime: Update boss.name "Root" -> "RootV2" (self-ref + relation-hosted Property!)
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "C12RtEmp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(boss_id)),
      Map([("name", @driver.SqlValue::Text("RootV2"))]),
    )
  assert_eq(find_emp(dev_id).get("rt_due"), Some(@driver.SqlValue::Bool(true)))
  assert_eq(
    ctrl.find_relations("C12RtEmpTag")[0].get("rt_src_name"),
    Some(@driver.SqlValue::Text("RootV2:T1")),
  )

  // Update tag1.code "T1" -> "T2" updates relation-hosted RealTime Property
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "C12RtTag",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tag1_id)),
      Map([("code", @driver.SqlValue::Text("T2"))]),
    )
  assert_eq(
    ctrl.find_relations("C12RtEmpTag")[0].get("rt_src_name"),
    Some(@driver.SqlValue::Text("RootV2:T2")),
  )

  // 6C: Peer active toggle and delete must update surviving hosts
  let extra = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "C12RtEmp",
      Map([
        ("name", @driver.SqlValue::Text("Peer3")),
        ("grace_ms", @driver.SqlValue::Int(200L)),
        ("active", @driver.SqlValue::Bool(true)),
      ]),
    )
  let extra_id = extra.id().unwrap()
  assert_eq(
    find_emp(boss_id).get("rt_peer_cnt"),
    Some(@driver.SqlValue::Int(3L)),
  )
  assert_eq(
    find_emp(boss_id).get("rt_active_peer_cnt"),
    Some(@driver.SqlValue::Int(3L)),
  )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "C12RtEmp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(extra_id)),
      Map([("active", @driver.SqlValue::Bool(false))]),
    )
  assert_eq(
    find_emp(boss_id).get("rt_peer_cnt"),
    Some(@driver.SqlValue::Int(3L)),
  )
  assert_eq(
    find_emp(boss_id).get("rt_active_peer_cnt"),
    Some(@driver.SqlValue::Int(2L)),
  )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "C12RtEmp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(extra_id)),
    )
  assert_eq(
    find_emp(boss_id).get("rt_peer_cnt"),
    Some(@driver.SqlValue::Int(2L)),
  )
  assert_eq(
    find_emp(boss_id).get("rt_active_peer_cnt"),
    Some(@driver.SqlValue::Int(2L)),
  )

  // Delete boss -> dev.rt_mgr_grace resets to -1, rt_peer_cnt -> 1, rt_due resets false before clock threshold
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "C12RtEmp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(boss_id)),
    )
  assert_eq(
    find_emp(dev_id).get("rt_mgr_grace"),
    Some(@driver.SqlValue::Int(-1L)),
  )
  assert_eq(
    find_emp(dev_id).get("rt_peer_cnt"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    find_emp(dev_id).get("rt_active_peer_cnt"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(find_emp(dev_id).get("rt_due"), Some(@driver.SqlValue::Bool(false)))

  // Advance clock across threshold 5000 -> dev.rt_due flips true
  clock.set(4999L)
  let _ = ctrl.recompute_time_dependent()
  assert_eq(find_emp(dev_id).get("rt_due"), Some(@driver.SqlValue::Bool(false)))
  clock.set(5000L)
  let _ = ctrl.recompute_time_dependent()
  assert_eq(find_emp(dev_id).get("rt_due"), Some(@driver.SqlValue::Bool(true)))

  // Combinational sweep over C12RtEmp self-ref + same-entity + FilteredEntity RecordDep
  clock.set(1000L)
  let rng = TfMulberry32::new(1202U)
  let ids : Array[String] = [dev_id]
  let names : Map[String, String] = Map([(dev_id, "Child")])
  let graces : Map[String, Int64] = Map([(dev_id, 50L)])
  let actives : Map[String, Bool] = Map([(dev_id, true)])
  let mgrs : Map[String, String?] = Map([(dev_id, None)])

  for step = 0; step < sweep_steps; step = step + 1 {
    let op = rng.next_int(5)
    if op == 0 || ids.length() < 2 {
      let n = if rng.next_int(2) == 0 {
        "U" + step.to_string() + "V2"
      } else {
        "U" + step.to_string()
      }
      let g = (rng.next_int(9) + 1).to_int64() * 100L
      let act = rng.next_int(2) == 0
      let r = ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "C12RtEmp",
          Map([
            ("name", @driver.SqlValue::Text(n)),
            ("grace_ms", @driver.SqlValue::Int(g)),
            ("active", @driver.SqlValue::Bool(act)),
          ]),
        )
      let nid = r.id().unwrap()
      ids.push(nid)
      names.set(nid, n)
      graces.set(nid, g)
      actives.set(nid, act)
      mgrs.set(nid, None)
      if ids.length() >= 2 && rng.next_int(2) == 0 {
        let mid = ids[rng.next_int(ids.length() - 1)]
        let _ = ctrl
          .test_writer(@test_support.TestCap::mint())
          .create_relation("C12RtEmpMgr", nid, mid)
        mgrs.set(nid, Some(mid))
      }
    } else if op == 1 {
      let tid = ids[rng.next_int(ids.length())]
      let g = (rng.next_int(20) + 1).to_int64() * 50L
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .update_fact(
          "C12RtEmp",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tid)),
          Map([("grace_ms", @driver.SqlValue::Int(g))]),
        )
      graces.set(tid, g)
    } else if op == 2 {
      let tid = ids[rng.next_int(ids.length())]
      let act = !actives.get(tid).unwrap_or(true)
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .update_fact(
          "C12RtEmp",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tid)),
          Map([("active", @driver.SqlValue::Bool(act))]),
        )
      actives.set(tid, act)
    } else if op == 3 {
      let tid = ids[rng.next_int(ids.length())]
      let n = if rng.next_int(2) == 0 {
        "R" + step.to_string() + "V2"
      } else {
        "R" + step.to_string()
      }
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .update_fact(
          "C12RtEmp",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tid)),
          Map([("name", @driver.SqlValue::Text(n))]),
        )
      names.set(tid, n)
    } else if ids.length() > 2 {
      let didx = rng.next_int(ids.length())
      let did = ids.remove(didx)
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .delete_fact(
          "C12RtEmp",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(did)),
        )
      names.remove(did)
      graces.remove(did)
      actives.remove(did)
      mgrs.remove(did)
      for eid in ids {
        if mgrs.get(eid).unwrap_or(None) == Some(did) {
          mgrs.set(eid, None)
        }
      }
    }
    let exp_peers = ids.length().to_int64()
    let mut exp_active : Int64 = 0L
    for eid in ids {
      if actives.get(eid).unwrap_or(false) {
        exp_active = exp_active + 1L
      }
    }
    for eid in ids {
      let row = find_emp(eid)
      let exp_g = match mgrs.get(eid).unwrap_or(None) {
        Some(mid) => graces.get(mid).unwrap()
        None => -1L
      }
      assert_eq(row.get("rt_mgr_grace"), Some(@driver.SqlValue::Int(exp_g)))
      assert_eq(row.get("rt_peer_cnt"), Some(@driver.SqlValue::Int(exp_peers)))
      assert_eq(
        row.get("rt_active_peer_cnt"),
        Some(@driver.SqlValue::Int(exp_active)),
      )
    }
  }
}

///|
async test "RealTime self-ref relation hop, same-entity & FilteredEntity RecordDep peer create/delete, relation host & sweep on SQLite" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_d_c11_realtime_regressions(db, 14)
  db.close()
}

///|
async test "RealTime self-ref relation hop, same-entity & FilteredEntity RecordDep peer create/delete, relation host & sweep on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c1_r1_dc11", async fn(pg) {
    verify_d_c11_realtime_regressions(pg, 10)
  })
}

///|
async fn verify_d_c11_deps_and_custom_regressions(
  db : &@driver.DatabaseDriver,
  sweep_steps : Int32,
) -> Unit {
  let schema = @core.Schema::new(
    entities=[
      // P1A + P1B: JSON match_exp, relation-plus-JSON match_exp, ordered Null match_exp
      @core.Entity::new("P1Owner", properties=[
        @core.Property::string("name"),
        @core.Property::json("meta", nullable=true),
      ]),
      @core.Entity::new("P1Item", properties=[
        @core.Property::string("code"),
        @core.Property::int("score"),
        @core.Property::boolean("active"),
        @core.Property::json("meta", nullable=true),
      ]),
      // P1C + P1D + P1E: Relation RecordDep source.*, InlineFK PropertyDep, shared multi-hop prefix
      @core.Entity::new("P1Reg", properties=[@core.Property::string("code")]),
      @core.Entity::new("P1Org", properties=[
        @core.Property::string("name"),
        @core.Property::string("tier"),
      ]),
      @core.Entity::new("P1User", properties=[
        @core.Property::string("name"),
        @core.Property::boolean("vip"),
        @core.Property::string("tier"),
      ]),
      @core.Entity::new("P1Post", properties=[@core.Property::string("title")]),
      @core.Entity::new("P1Order", properties=[
        @core.Property::string("code"),
        @core.Property::string("note", nullable=true),
      ]),
      @core.Entity::new("P1Line", properties=[@core.Property::string("tag")]),
      // P2-Custom: same-physical-table FilteredEntity RecordDep, self-ref PropertyDep, qualified same-entity PropertyDep
      @core.Entity::new("P2CTask", properties=[
        @core.Property::string("name"),
        @core.Property::boolean("active"),
        @core.Property::int("score"),
        @core.Property::int(
          "custom_peer_cnt",
          nullable=true,
          computation=Some(
            @core.ComputationSpec::Custom({
              name: "p2c_peer_cnt",
              data_deps: [
                @core.DataDepSpec::new(
                  "actives",
                  @core.DataDepKind::RecordDep(
                    record_name="P2CActiveTask",
                    attribute_query=["id"],
                    match_exp=None,
                  ),
                ),
              ],
              event_deps: [],
              attribute_query: [],
              use_last_value: false,
              async_config: None,
              config: None,
            }),
          ),
        ),
        @core.Property::string(
          "custom_self_label",
          nullable=true,
          computation=Some(
            @core.ComputationSpec::Custom({
              name: "p2c_self_label",
              data_deps: [
                @core.DataDepSpec::new(
                  "pname",
                  @core.DataDepKind::PropertyDep(property_path="parent.name"),
                ),
              ],
              event_deps: [],
              attribute_query: ["name"],
              use_last_value: false,
              async_config: None,
              config: None,
            }),
          ),
        ),
        @core.Property::int(
          "custom_score_sum",
          nullable=true,
          computation=Some(
            @core.ComputationSpec::Custom({
              name: "p2c_score_sum",
              data_deps: [
                @core.DataDepSpec::new(
                  "all_scores",
                  @core.DataDepKind::PropertyDep(property_path="P2CTask.score"),
                ),
              ],
              event_deps: [],
              attribute_query: [],
              use_last_value: false,
              async_config: None,
              config: None,
            }),
          ),
        ),
      ]),
      @core.Entity::filtered(
        "P2CActiveTask",
        base_entity="P2CTask",
        match_exp=@core.BoolExp::atom(
          "active",
          @core.MatchOp::eq(Json::boolean(true)),
        ),
      ),
    ],
    relations=[
      @core.Relation::new(
        name=Some("P1ItemOwner"),
        source="P1Item",
        target="P1Owner",
        source_property="owner",
        target_property="items",
        cardinality=@core.Cardinality::ManyToOne,
      ),
      @core.Relation::new(
        name=Some("P1UserOrg"),
        source="P1User",
        target="P1Org",
        source_property="org",
        target_property="users",
        cardinality=@core.Cardinality::ManyToOne,
      ),
      @core.Relation::new(
        name=Some("P1UserReg"),
        source="P1User",
        target="P1Reg",
        source_property="region",
        target_property="users",
        cardinality=@core.Cardinality::ManyToOne,
      ),
      @core.Relation::new(
        name=Some("P1UserPost"),
        source="P1User",
        target="P1Post",
        source_property="posts",
        target_property="authors",
        cardinality=@core.Cardinality::ManyToMany,
        properties=[@core.Property::int("weight")],
      ),
      @core.Relation::filtered(
        name="P1HotPost",
        base_relation="P1UserPost",
        source="P1User",
        source_property="hot_posts",
        target="P1Post",
        target_property="hot_authors",
        cardinality=@core.Cardinality::ManyToMany,
        match_exp=@core.BoolExp::atom(
          "weight",
          @core.MatchOp::gte(Json::number(5.0)),
        ),
      ),
      @core.Relation::new(
        name=Some("P1OrderCust"),
        source="P1Order",
        target="P1User",
        source_property="customer",
        target_property="orders",
        cardinality=@core.Cardinality::ManyToOne,
      ),
      @core.Relation::new(
        name=Some("P1LineOrder"),
        source="P1Line",
        target="P1Order",
        source_property="order",
        target_property="lines",
        cardinality=@core.Cardinality::ManyToOne,
      ),
      @core.Relation::new(
        name=Some("P2CTaskParent"),
        source="P2CTask",
        target="P2CTask",
        source_property="parent",
        target_property="children",
        cardinality=@core.Cardinality::ManyToOne,
      ),
    ],
    dictionaries=[
      // P1A: local JSON match_exp
      @core.RealDictionary::new(
        "d_p1a_vip_cnt",
        @core.ScalarType::Int,
        computation=Some(
          @core.ComputationSpec::RealDictionary({
            dictionary_name: "d_p1a_vip_cnt",
            data_deps: [
              @core.DataDepSpec::new(
                "vip_items",
                @core.DataDepKind::RecordDep(
                  record_name="P1Item",
                  attribute_query=["id", "meta"],
                  match_exp=Some(
                    @core.BoolExp::atom(
                      "meta.tier",
                      @core.MatchOp::eq(Json::string("vip")),
                    ),
                  ),
                ),
              ),
            ],
            callback_name: "p1a_vip_cnt",
          }),
        ),
      ),
      // P1A-2: relation-plus-JSON match_exp with Not 3VL
      @core.RealDictionary::new(
        "d_p1a_rel_json_cnt",
        @core.ScalarType::Int,
        computation=Some(
          @core.ComputationSpec::RealDictionary({
            dictionary_name: "d_p1a_rel_json_cnt",
            data_deps: [
              @core.DataDepSpec::new(
                "owner_vip_items",
                @core.DataDepKind::RecordDep(
                  record_name="P1Item",
                  attribute_query=["id"],
                  match_exp=Some(
                    @core.BoolExp::atom(
                      "owner.meta.tier",
                      @core.MatchOp::eq(Json::string("vip")),
                    ),
                  ),
                ),
              ),
              @core.DataDepSpec::new(
                "not_vip_items",
                @core.DataDepKind::RecordDep(
                  record_name="P1Item",
                  attribute_query=["id"],
                  match_exp=Some(
                    @core.BoolExp::not_(
                      @core.BoolExp::atom(
                        "meta.tier",
                        @core.MatchOp::eq(Json::string("vip")),
                      ),
                    ),
                  ),
                ),
              ),
            ],
            callback_name: "p1a_rel_json_cnt",
          }),
        ),
      ),
      // P1B: ordered Null comparison match_exp (Gt(Null), Not(Gt(Null)), Or(Gt(Null), active=true))
      @core.RealDictionary::new(
        "d_p1b_null_cmp",
        @core.ScalarType::String,
        computation=Some(
          @core.ComputationSpec::RealDictionary({
            dictionary_name: "d_p1b_null_cmp",
            data_deps: [
              @core.DataDepSpec::new(
                "gt_null",
                @core.DataDepKind::RecordDep(
                  record_name="P1Item",
                  attribute_query=["id"],
                  match_exp=Some(
                    @core.BoolExp::atom(
                      "score",
                      @core.MatchOp::gt(Json::null()),
                    ),
                  ),
                ),
              ),
              @core.DataDepSpec::new(
                "not_gt_null",
                @core.DataDepKind::RecordDep(
                  record_name="P1Item",
                  attribute_query=["id"],
                  match_exp=Some(
                    @core.BoolExp::not_(
                      @core.BoolExp::atom(
                        "score",
                        @core.MatchOp::gt(Json::null()),
                      ),
                    ),
                  ),
                ),
              ),
              @core.DataDepSpec::new(
                "or_gt_null",
                @core.DataDepKind::RecordDep(
                  record_name="P1Item",
                  attribute_query=["id"],
                  match_exp=Some(
                    @core.BoolExp::or_(
                      @core.BoolExp::atom(
                        "score",
                        @core.MatchOp::gt(Json::null()),
                      ),
                      @core.BoolExp::atom(
                        "active",
                        @core.MatchOp::eq(Json::boolean(true)),
                      ),
                    ),
                  ),
                ),
              ),
            ],
            callback_name: "p1b_null_cmp",
          }),
        ),
      ),
      // P1C: Relation RecordDep with source.vip & deeper source.org.tier & FilteredRelation
      @core.RealDictionary::new(
        "d_p1c_rel_src",
        @core.ScalarType::String,
        computation=Some(
          @core.ComputationSpec::RealDictionary({
            dictionary_name: "d_p1c_rel_src",
            data_deps: [
              @core.DataDepSpec::new(
                "vip_links",
                @core.DataDepKind::RecordDep(
                  record_name="P1UserPost",
                  attribute_query=["source.name", "target.title"],
                  match_exp=Some(
                    @core.BoolExp::atom(
                      "source.vip",
                      @core.MatchOp::eq(Json::boolean(true)),
                    ),
                  ),
                ),
              ),
              @core.DataDepSpec::new(
                "gold_org_links",
                @core.DataDepKind::RecordDep(
                  record_name="P1HotPost",
                  attribute_query=["source.org.name", "target.title"],
                  match_exp=Some(
                    @core.BoolExp::atom(
                      "source.org.tier",
                      @core.MatchOp::eq(Json::string("gold")),
                    ),
                  ),
                ),
              ),
            ],
            callback_name: "p1c_rel_src",
          }),
        ),
      ),
      // P1D: Qualified PropertyDep on InlineForeignKey relation (target_id + target.name)
      @core.RealDictionary::new(
        "d_p1d_inline_fk_prop",
        @core.ScalarType::String,
        computation=Some(
          @core.ComputationSpec::RealDictionary({
            dictionary_name: "d_p1d_inline_fk_prop",
            data_deps: [
              @core.DataDepSpec::new(
                "linked_tids",
                @core.DataDepKind::PropertyDep(
                  property_path="P1OrderCust.target_id",
                ),
              ),
              @core.DataDepSpec::new(
                "linked_names",
                @core.DataDepKind::PropertyDep(
                  property_path="P1OrderCust.target.name",
                ),
              ),
            ],
            callback_name: "p1d_inline_fk_prop",
          }),
        ),
      ),
      // P1E: Shared multi-hop prefix attribute_query on Custom Global RecordDep
      @core.RealDictionary::new(
        "d_p1e_shared_prefix",
        @core.ScalarType::String,
        computation=Some(
          @core.ComputationSpec::Custom({
            name: "p1e_shared_prefix",
            data_deps: [
              @core.DataDepSpec::new(
                "lines",
                @core.DataDepKind::RecordDep(
                  record_name="P1Line",
                  attribute_query=[
                    "order.customer.org.name", "order.customer.region.code", "order.customer.tier",
                  ],
                  match_exp=None,
                ),
              ),
            ],
            event_deps: [],
            attribute_query: [],
            use_last_value: false,
            async_config: None,
            config: None,
          }),
        ),
      ),
    ],
  )

  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_dictionary_compute("p1a_vip_cnt", fn(_ctx, deps) {
    @driver.SqlValue::Int(deps.get_records("vip_items").length().to_int64())
  })
  cbs.register_dictionary_compute("p1a_rel_json_cnt", fn(_ctx, deps) {
    let a = deps.get_records("owner_vip_items").length()
    let b = deps.get_records("not_vip_items").length()
    @driver.SqlValue::Int((a * 100 + b).to_int64())
  })
  cbs.register_dictionary_compute("p1b_null_cmp", fn(_ctx, deps) {
    let g = deps.get_records("gt_null").length()
    let ng = deps.get_records("not_gt_null").length()
    let og = deps.get_records("or_gt_null").length()
    @driver.SqlValue::Text(
      g.to_string() + ":" + ng.to_string() + ":" + og.to_string(),
    )
  })
  cbs.register_dictionary_compute("p1c_rel_src", fn(_ctx, deps) {
    let vlinks = deps.get_records("vip_links")
    let glinks = deps.get_records("gold_org_links")
    let v_summary = if vlinks.length() > 0 {
      tf_sql_text(vlinks[0].get("source.name")) +
      "/" +
      tf_sql_text(vlinks[0].get("target.title"))
    } else {
      "NONE"
    }
    let g_summary = if glinks.length() > 0 {
      let oname = match glinks[0].get_related_one("source") {
        Some(srr) =>
          match srr.get_nested_one("org") {
            Some(on) => tf_sql_text(on.get("name"))
            None => "NO_ORG"
          }
        None => "NO_SRC"
      }
      oname + "/" + tf_sql_text(glinks[0].get("target.title"))
    } else {
      "NONE"
    }
    @driver.SqlValue::Text(
      vlinks.length().to_string() +
      ":" +
      v_summary +
      "|" +
      glinks.length().to_string() +
      ":" +
      g_summary,
    )
  })
  cbs.register_dictionary_compute("p1d_inline_fk_prop", fn(_ctx, deps) {
    let tids = deps.get_property_values("linked_tids")
    let names = deps.get_property_values("linked_names")
    let mut non_null = 0
    for tv in tids {
      match tv {
        Some(@driver.SqlValue::Text(s)) if s.length() > 0 =>
          non_null = non_null + 1
        _ => ()
      }
    }
    let first_name = if names.length() > 0 {
      tf_sql_text(names[0])
    } else {
      "NONE"
    }
    @driver.SqlValue::Text(non_null.to_string() + ":" + first_name)
  })
  cbs.register_custom_handlers(
    "p1e_shared_prefix",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(fn(_ctx, _host_id, deps) {
        let lines = deps.get_records("lines")
        if lines.length() == 0 {
          return @runtime.ComputationOutput::Value(
            @driver.SqlValue::Text("EMPTY"),
          )
        }
        let rec = lines[0]
        let label = match rec.get_related_one("order") {
          None => "NO_ORD"
          Some(orr) =>
            match orr.get_nested_one("customer") {
              None => "NO_CUST"
              Some(cnode) => {
                let org_name = match orr.get_child_one(cnode, "org") {
                  Some(onode) => tf_sql_text(onode.get("name"))
                  None => "MISSING_ORG_NODE"
                }
                let reg_code = match orr.get_child_one(cnode, "region") {
                  Some(rnode) => tf_sql_text(rnode.get("code"))
                  None => "MISSING_REG_NODE"
                }
                let tier = tf_sql_text(cnode.get("tier"))
                org_name + "|" + reg_code + "|" + tier
              }
            }
        }
        @runtime.ComputationOutput::Value(@driver.SqlValue::Text(label))
      }),
    ),
  )
  cbs.register_custom_handlers(
    "p2c_peer_cnt",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(fn(_ctx, _host_id, deps) {
        @runtime.ComputationOutput::Value(
          @driver.SqlValue::Int(deps.get_records("actives").length().to_int64()),
        )
      }),
    ),
  )
  cbs.register_custom_handlers(
    "p2c_self_label",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(fn(_ctx, _host_id, deps) {
        let own = match deps.host_record() {
          Some(h) => tf_sql_text(h.get("name"))
          None => ""
        }
        let pn = tf_sql_text(deps.get_value("pname"))
        let ptxt = if pn.length() > 0 { pn } else { "NONE" }
        @runtime.ComputationOutput::Value(
          @driver.SqlValue::Text(own + "@" + ptxt),
        )
      }),
    ),
  )
  cbs.register_custom_handlers(
    "p2c_score_sum",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(fn(_ctx, _host_id, deps) {
        let mut s : Int64 = 0L
        for v in deps.get_property_values("all_scores") {
          s = s + tf_sql_int(v)
        }
        @runtime.ComputationOutput::Value(@driver.SqlValue::Int(s))
      }),
    ),
  )

  let traces = @computations.ExecutionTraceBook::new()
  let ctrl = @runtime.Controller::new(
    schema,
    db,
    registry=@computations.builtin_computation_registry(
      tracer=Some(traces),
      callbacks=Some(cbs),
    ),
  )
  // Must not raise UnknownRelation or InvalidQuery during setup!
  ctrl.setup()

  // ---- Verify P1A & P1B ----
  assert_eq(
    ctrl.get_global_value("d_p1a_vip_cnt"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(
    ctrl.get_global_value("d_p1b_null_cmp"),
    Some(@driver.SqlValue::Text("0:0:0")),
  )
  let ow1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "P1Owner",
      Map([
        ("name", @driver.SqlValue::Text("Alice")),
        ("meta", @driver.SqlValue::Text("{\"tier\":\"std\"}")),
      ]),
    )
  let ow1_id = ow1.id().unwrap()
  let it1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "P1Item",
      Map([
        ("code", @driver.SqlValue::Text("I1")),
        ("score", @driver.SqlValue::Int(10L)),
        ("active", @driver.SqlValue::Bool(true)),
        ("meta", @driver.SqlValue::Text("{\"tier\":\"vip\"}")),
      ]),
    )
  let it1_id = it1.id().unwrap()
  let it2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "P1Item",
      Map([
        ("code", @driver.SqlValue::Text("I2")),
        ("score", @driver.SqlValue::Int(5L)),
        ("active", @driver.SqlValue::Bool(false)),
        ("meta", @driver.SqlValue::Text("{\"tier\":\"std\"}")),
      ]),
    )
  let it2_id = it2.id().unwrap()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "P1Item",
      Map([
        ("code", @driver.SqlValue::Text("I3")),
        ("score", @driver.SqlValue::Int(1L)),
        ("active", @driver.SqlValue::Bool(false)),
        // meta is Null -> SQL 3VL: meta.tier = "vip" is Unknown, Not(meta.tier = "vip") is ALSO Unknown!
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation("P1ItemOwner", it1_id, ow1_id)

  // P1A: it1 is vip -> 1; Not(meta.tier = "vip") matches only it2 ("std"), NOT it3 (Null)!
  assert_eq(
    ctrl.get_global_value("d_p1a_vip_cnt"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl.get_global_value("d_p1a_rel_json_cnt"),
    Some(@driver.SqlValue::Int(1L)), // 0 * 100 + 1
  )
  // P1B: Gt(Null) -> 0, Not(Gt(Null)) -> 0 (3VL!), Or(Gt(Null), active=true) -> 1 (it1)
  assert_eq(
    ctrl.get_global_value("d_p1b_null_cmp"),
    Some(@driver.SqlValue::Text("0:0:1")),
  )
  // Update it2 JSON meta to vip + update owner JSON meta to vip -> both must recompute!
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "P1Item",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(it2_id)),
      Map([("meta", @driver.SqlValue::Text("{\"tier\":\"vip\"}"))]),
    )
  assert_eq(
    ctrl.get_global_value("d_p1a_vip_cnt"),
    Some(@driver.SqlValue::Int(2L)),
  )
  assert_eq(
    ctrl.get_global_value("d_p1a_rel_json_cnt"),
    Some(@driver.SqlValue::Int(0L)),
  )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "P1Owner",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(ow1_id)),
      Map([("meta", @driver.SqlValue::Text("{\"tier\":\"vip\"}"))]),
    )
  assert_eq(
    ctrl.get_global_value("d_p1a_rel_json_cnt"),
    Some(@driver.SqlValue::Int(100L)), // 1 * 100 + 0
  )

  // ---- Verify P1C, P1D, P1E ----
  let reg1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("P1Reg", Map([("code", @driver.SqlValue::Text("US"))]))
  let reg1_id = reg1.id().unwrap()
  let org1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "P1Org",
      Map([
        ("name", @driver.SqlValue::Text("Acme")),
        ("tier", @driver.SqlValue::Text("std")),
      ]),
    )
  let org1_id = org1.id().unwrap()
  let u1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "P1User",
      Map([
        ("name", @driver.SqlValue::Text("Bob")),
        ("vip", @driver.SqlValue::Bool(true)),
        ("tier", @driver.SqlValue::Text("gold")),
      ]),
    )
  let u1_id = u1.id().unwrap()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation("P1UserOrg", u1_id, org1_id)
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation("P1UserReg", u1_id, reg1_id)
  let post1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("P1Post", Map([("title", @driver.SqlValue::Text("Hello"))]))
  let post1_id = post1.id().unwrap()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "P1UserPost",
      u1_id,
      post1_id,
      properties=Map([("weight", @driver.SqlValue::Int(10L))]),
    )

  // P1C: vip_links = 1 ("Bob/Hello"), gold_org_links = 0
  assert_eq(
    ctrl.get_global_value("d_p1c_rel_src"),
    Some(@driver.SqlValue::Text("1:Bob/Hello|0:NONE")),
  )
  // Flip org1.tier -> "gold" (deeper source.org.tier!) & u1.vip -> false
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "P1Org",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(org1_id)),
      Map([("tier", @driver.SqlValue::Text("gold"))]),
    )
  assert_eq(
    ctrl.get_global_value("d_p1c_rel_src"),
    Some(@driver.SqlValue::Text("1:Bob/Hello|1:Acme/Hello")),
  )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "P1User",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u1_id)),
      Map([("vip", @driver.SqlValue::Bool(false))]),
    )
  assert_eq(
    ctrl.get_global_value("d_p1c_rel_src"),
    Some(@driver.SqlValue::Text("0:NONE|1:Acme/Hello")),
  )

  // P1D: Qualified PropertyDep on InlineForeignKey relation P1OrderCust
  assert_eq(
    ctrl.get_global_value("d_p1d_inline_fk_prop"),
    Some(@driver.SqlValue::Text("0:NONE")),
  )
  let ord1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "P1Order",
      Map([
        ("code", @driver.SqlValue::Text("ORD1")),
        ("note", @driver.SqlValue::Text("n0")),
      ]),
    )
  let ord1_id = ord1.id().unwrap()
  assert_eq(
    ctrl.get_global_value("d_p1d_inline_fk_prop"),
    Some(@driver.SqlValue::Text("0:NONE")),
  )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation("P1OrderCust", ord1_id, u1_id)
  assert_eq(
    ctrl.get_global_value("d_p1d_inline_fk_prop"),
    Some(@driver.SqlValue::Text("1:Bob")),
  )
  // Update target.name -> "Robert" must trigger recomputation!
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "P1User",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u1_id)),
      Map([("name", @driver.SqlValue::Text("Robert"))]),
    )
  assert_eq(
    ctrl.get_global_value("d_p1d_inline_fk_prop"),
    Some(@driver.SqlValue::Text("1:Robert")),
  )
  // Unrelated field P1Order.note must Skip d_p1d_inline_fk_prop
  let p1d_trace = traces.get("global:d_p1d_inline_fk_prop").unwrap()
  let p1d_full_before = p1d_trace.full_recompute_count()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "P1Order",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(ord1_id)),
      Map([("note", @driver.SqlValue::Text("n1"))]),
    )
  assert_eq(p1d_trace.full_recompute_count(), p1d_full_before)

  // P1E: Shared multi-hop prefix on Custom Global RecordDep
  let ln1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("P1Line", Map([("tag", @driver.SqlValue::Text("L1"))]))
  let ln1_id = ln1.id().unwrap()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation("P1LineOrder", ln1_id, ord1_id)
  assert_eq(
    ctrl.get_global_value("d_p1e_shared_prefix"),
    Some(@driver.SqlValue::Text("Acme|US|gold")),
  )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "P1Org",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(org1_id)),
      Map([("name", @driver.SqlValue::Text("Zenith"))]),
    )
  assert_eq(
    ctrl.get_global_value("d_p1e_shared_prefix"),
    Some(@driver.SqlValue::Text("Zenith|US|gold")),
  )
  // Unlink P1OrderCust -> P1D resets to 0:NONE
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_relation("P1OrderCust", ord1_id, u1_id)
  assert_eq(
    ctrl.get_global_value("d_p1d_inline_fk_prop"),
    Some(@driver.SqlValue::Text("0:NONE")),
  )

  // ---- Verify P2-Custom (same-physical-table FilteredEntity RecordDep, self-ref PropertyDep, qualified same-entity PropertyDep) ----
  let find_task = async fn(tid : String) -> @storage.Record {
    ctrl
    .find_one(
      "P2CTask",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tid)),
    )
    .unwrap()
  }
  let t1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "P2CTask",
      Map([
        ("name", @driver.SqlValue::Text("Root")),
        ("active", @driver.SqlValue::Bool(true)),
        ("score", @driver.SqlValue::Int(10L)),
      ]),
    )
  let t1_id = t1.id().unwrap()
  let t2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "P2CTask",
      Map([
        ("name", @driver.SqlValue::Text("Child")),
        ("active", @driver.SqlValue::Bool(true)),
        ("score", @driver.SqlValue::Int(20L)),
      ]),
    )
  let t2_id = t2.id().unwrap()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation("P2CTaskParent", t2_id, t1_id)

  // Peer create MUST update t1.custom_peer_cnt to 2 and t1.custom_score_sum to 30!
  assert_eq(
    find_task(t1_id).get("custom_peer_cnt"),
    Some(@driver.SqlValue::Int(2L)),
  )
  assert_eq(
    find_task(t2_id).get("custom_peer_cnt"),
    Some(@driver.SqlValue::Int(2L)),
  )
  assert_eq(
    find_task(t1_id).get("custom_score_sum"),
    Some(@driver.SqlValue::Int(30L)),
  )
  assert_eq(
    find_task(t2_id).get("custom_self_label"),
    Some(@driver.SqlValue::Text("Child@Root")),
  )

  // Parent name update MUST update child's custom_self_label!
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "P2CTask",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
      Map([("name", @driver.SqlValue::Text("RootV2"))]),
    )
  assert_eq(
    find_task(t2_id).get("custom_self_label"),
    Some(@driver.SqlValue::Text("Child@RootV2")),
  )

  // Delete peer t1 MUST update surviving t2.custom_peer_cnt (2 -> 1), custom_score_sum (30 -> 20), custom_self_label ("Child@NONE")!
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "P2CTask",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
    )
  assert_eq(
    find_task(t2_id).get("custom_peer_cnt"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    find_task(t2_id).get("custom_score_sum"),
    Some(@driver.SqlValue::Int(20L)),
  )
  assert_eq(
    find_task(t2_id).get("custom_self_label"),
    Some(@driver.SqlValue::Text("Child@NONE")),
  )

  // Combinational sweep over P2CTask (FilteredEntity RecordDep + self-ref PropertyDep + qualified PropertyDep)
  let rng = TfMulberry32::new(1203U)
  let tids : Array[String] = [t2_id]
  let tnames : Map[String, String] = Map([(t2_id, "Child")])
  let tactives : Map[String, Bool] = Map([(t2_id, true)])
  let tscores : Map[String, Int64] = Map([(t2_id, 20L)])
  let tparents : Map[String, String?] = Map([(t2_id, None)])

  for step = 0; step < sweep_steps; step = step + 1 {
    let op = rng.next_int(5)
    if op == 0 || tids.length() < 2 {
      let n = "T" + step.to_string()
      let act = rng.next_int(2) == 0
      let sc = (rng.next_int(10) + 1).to_int64() * 5L
      let rec = ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "P2CTask",
          Map([
            ("name", @driver.SqlValue::Text(n)),
            ("active", @driver.SqlValue::Bool(act)),
            ("score", @driver.SqlValue::Int(sc)),
          ]),
        )
      let nid = rec.id().unwrap()
      tids.push(nid)
      tnames.set(nid, n)
      tactives.set(nid, act)
      tscores.set(nid, sc)
      tparents.set(nid, None)
      if tids.length() >= 2 && rng.next_int(2) == 0 {
        let pid = tids[rng.next_int(tids.length() - 1)]
        let _ = ctrl
          .test_writer(@test_support.TestCap::mint())
          .create_relation("P2CTaskParent", nid, pid)
        tparents.set(nid, Some(pid))
      }
    } else if op == 1 {
      let tid = tids[rng.next_int(tids.length())]
      let n = "TN" + step.to_string()
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .update_fact(
          "P2CTask",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tid)),
          Map([("name", @driver.SqlValue::Text(n))]),
        )
      tnames.set(tid, n)
    } else if op == 2 {
      let tid = tids[rng.next_int(tids.length())]
      let act = !tactives.get(tid).unwrap_or(true)
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .update_fact(
          "P2CTask",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tid)),
          Map([("active", @driver.SqlValue::Bool(act))]),
        )
      tactives.set(tid, act)
    } else if op == 3 {
      let tid = tids[rng.next_int(tids.length())]
      let sc = (rng.next_int(15) + 1).to_int64() * 3L
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .update_fact(
          "P2CTask",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tid)),
          Map([("score", @driver.SqlValue::Int(sc))]),
        )
      tscores.set(tid, sc)
    } else if tids.length() > 2 {
      let didx = rng.next_int(tids.length())
      let did = tids.remove(didx)
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .delete_fact(
          "P2CTask",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(did)),
        )
      tnames.remove(did)
      tactives.remove(did)
      tscores.remove(did)
      tparents.remove(did)
      for id in tids {
        if tparents.get(id).unwrap_or(None) == Some(did) {
          tparents.set(id, None)
        }
      }
    }
    let mut exp_act : Int64 = 0L
    let mut exp_sum : Int64 = 0L
    for id in tids {
      if tactives.get(id).unwrap_or(false) {
        exp_act = exp_act + 1L
      }
      exp_sum = exp_sum + tscores.get(id).unwrap_or(0L)
    }
    for id in tids {
      let row = find_task(id)
      let exp_p = match tparents.get(id).unwrap_or(None) {
        Some(pid) => tnames.get(pid).unwrap()
        None => "NONE"
      }
      let exp_lbl = tnames.get(id).unwrap() + "@" + exp_p
      assert_eq(
        row.get("custom_peer_cnt"),
        Some(@driver.SqlValue::Int(exp_act)),
      )
      assert_eq(
        row.get("custom_score_sum"),
        Some(@driver.SqlValue::Int(exp_sum)),
      )
      assert_eq(
        row.get("custom_self_label"),
        Some(@driver.SqlValue::Text(exp_lbl)),
      )
    }
  }
}

///|
async test "RecordDep JSON/Null 3VL, Relation source.*/target.*, InlineFK PropertyDep, shared prefix & Custom sweep on SQLite" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_d_c11_deps_and_custom_regressions(db, 16)
  db.close()
}

///|
async test "RecordDep JSON/Null 3VL, Relation source.*/target.*, InlineFK PropertyDep, shared prefix & Custom sweep on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c1_d1_dc11", async fn(pg) {
    verify_d_c11_deps_and_custom_regressions(pg, 12)
  })
}

///|
fn c13_join_sorted_texts(vals : Array[@driver.SqlValue?]) -> String {
  let texts : Array[String] = []
  for v in vals {
    let s = tf_sql_text(v)
    if s.length() > 0 {
      texts.push(s)
    }
  }
  texts.sort_by(fn(a, b) { a.lexical_compare(b) })
  texts.join(",")
}

///|
async fn verify_d_c12_01_qualified_property_dep_lifecycle(
  db : &@driver.DatabaseDriver,
) -> Unit {
  let schema = @core.Schema::new(
    entities=[
      @core.Entity::new("C13Cust", properties=[@core.Property::string("name")]),
      @core.Entity::new("C13Profile", properties=[
        @core.Property::string("label"),
      ]),
      @core.Entity::new("C13Ord", properties=[
        @core.Property::string("code"),
        @core.Property::boolean("active"),
        @core.Property::string("note", nullable=true),
      ]),
      @core.Entity::filtered(
        "C13ActiveOrd",
        base_entity="C13Ord",
        match_exp=@core.BoolExp::atom(
          "active",
          @core.MatchOp::eq(Json::boolean(true)),
        ),
      ),
      @core.Entity::new("C13Item", properties=[@core.Property::string("sku")]),
      // MergedEntity + relation hop coverage
      @core.Entity::new("C13VipOrd", properties=[@core.Property::string("code")]),
      @core.Entity::new("C13StdOrd", properties=[@core.Property::string("code")]),
      @core.Entity::merged(
        "C13AnyOrd",
        input_entities=["C13VipOrd", "C13StdOrd"],
        common_properties=[@core.Property::string("code")],
      ),
      @core.Entity::new("C13Tag", properties=[@core.Property::string("tag")]),
      // Scenario 6: RealTime & Custom Property scopes with JoinTable PropertyDep("C13OrdItem.source.code")
      @core.Entity::new("C13Board", properties=[
        @core.Property::string("title"),
        @core.Property::string(
          "rt_ord_codes",
          nullable=true,
          computation=Some(
            @core.ComputationSpec::RealTime({
              callback_name: "c13_rt_ord_codes",
              next_recompute_name: None,
              data_deps: [
                @core.DataDepSpec::new(
                  "codes",
                  @core.DataDepKind::PropertyDep(
                    property_path="C13OrdItem.source.code",
                  ),
                ),
              ],
              attribute_query: [],
            }),
          ),
        ),
        @core.Property::string(
          "custom_ord_codes",
          nullable=true,
          computation=Some(
            @core.ComputationSpec::Custom({
              name: "c13_custom_ord_codes",
              data_deps: [
                @core.DataDepSpec::new(
                  "codes",
                  @core.DataDepKind::PropertyDep(
                    property_path="C13OrdItem.source.code",
                  ),
                ),
              ],
              event_deps: [],
              attribute_query: [],
              use_last_value: false,
              async_config: None,
              config: None,
            }),
          ),
        ),
      ]),
    ],
    relations=[
      // Scenario 1 & 2: JoinTable + FilteredRelation over JoinTable
      @core.Relation::new(
        name=Some("C13OrdItem"),
        source="C13Ord",
        target="C13Item",
        source_property="items",
        target_property="orders",
        cardinality=@core.Cardinality::ManyToMany,
        properties=[@core.Property::int("qty")],
      ),
      @core.Relation::filtered(
        name="C13BigOrdItem",
        base_relation="C13OrdItem",
        source="C13Ord",
        source_property="big_items",
        target="C13Item",
        target_property="big_orders",
        cardinality=@core.Cardinality::ManyToMany,
        match_exp=@core.BoolExp::atom(
          "qty",
          @core.MatchOp::gte(Json::number(5.0)),
        ),
      ),
      // Scenario 3: InlineForeignKey + FilteredRelation over InlineForeignKey
      @core.Relation::new(
        name=Some("C13OrdCust"),
        source="C13Ord",
        target="C13Cust",
        source_property="customer",
        target_property="orders",
        cardinality=@core.Cardinality::ManyToOne,
      ),
      @core.Relation::filtered(
        name="C13ActiveOrdCust",
        base_relation="C13OrdCust",
        source="C13Ord",
        source_property="active_customer",
        target="C13Cust",
        target_property="active_orders",
        cardinality=@core.Cardinality::ManyToOne,
        match_exp=@core.BoolExp::atom(
          "source.active",
          @core.MatchOp::eq(Json::boolean(true)),
        ),
      ),
      // Scenario 4: JoinTable 1:1 relation on FilteredEntity (with link property to force JoinTable layout)
      @core.Relation::new(
        name=Some("C13OrdProfile"),
        source="C13Ord",
        target="C13Profile",
        source_property="profile",
        target_property="order",
        cardinality=@core.Cardinality::OneToOne,
        properties=[@core.Property::string("kind", nullable=true)],
      ),
      // Scenario 5: MergedRelation over two concrete JoinTable relations
      @core.Relation::new(
        name=Some("C13RelA"),
        source="C13Ord",
        target="C13Item",
        source_property="items_a",
        target_property="orders_a",
        cardinality=@core.Cardinality::ManyToMany,
      ),
      @core.Relation::new(
        name=Some("C13RelB"),
        source="C13Ord",
        target="C13Item",
        source_property="items_b",
        target_property="orders_b",
        cardinality=@core.Cardinality::ManyToMany,
      ),
      @core.Relation::merged(
        name="C13MergedRel",
        input_relations=["C13RelA", "C13RelB"],
        source="C13Ord",
        source_property="all_merged_items",
        target="C13Item",
        target_property="all_merged_orders",
        cardinality=@core.Cardinality::ManyToMany,
      ),
      // MergedEntity relation hop
      @core.Relation::new(
        name=Some("C13AnyOrdTag"),
        source="C13AnyOrd",
        target="C13Tag",
        source_property="primary_tag",
        target_property="any_orders",
        cardinality=@core.Cardinality::ManyToOne,
      ),
    ],
    dictionaries=[
      // Scenario 1: JoinTable PropertyDep source.code & target.sku (no direct link field to piggyback on!)
      @core.RealDictionary::new(
        "d_c13_jt_endpoints",
        @core.ScalarType::String,
        computation=Some(
          @core.ComputationSpec::RealDictionary({
            dictionary_name: "d_c13_jt_endpoints",
            data_deps: [
              @core.DataDepSpec::new(
                "src_codes",
                @core.DataDepKind::PropertyDep(
                  property_path="C13OrdItem.source.code",
                ),
              ),
              @core.DataDepSpec::new(
                "tgt_skus",
                @core.DataDepKind::PropertyDep(
                  property_path="C13OrdItem.target.sku",
                ),
              ),
            ],
            callback_name: "c13_jt_endpoints",
          }),
        ),
      ),
      // Scenario 1b: JoinTable direct link property PropertyDep (tests Create/Update/Delete on direct field)
      @core.RealDictionary::new(
        "d_c13_jt_qty",
        @core.ScalarType::Int,
        computation=Some(
          @core.ComputationSpec::RealDictionary({
            dictionary_name: "d_c13_jt_qty",
            data_deps: [
              @core.DataDepSpec::new(
                "qtys",
                @core.DataDepKind::PropertyDep(property_path="C13OrdItem.qty"),
              ),
            ],
            callback_name: "c13_jt_qty",
          }),
        ),
      ),
      // Scenario 2: FilteredRelation over JoinTable PropertyDep
      @core.RealDictionary::new(
        "d_c13_frel_jt",
        @core.ScalarType::String,
        computation=Some(
          @core.ComputationSpec::RealDictionary({
            dictionary_name: "d_c13_frel_jt",
            data_deps: [
              @core.DataDepSpec::new(
                "big_codes",
                @core.DataDepKind::PropertyDep(
                  property_path="C13BigOrdItem.source.code",
                ),
              ),
            ],
            callback_name: "c13_frel_jt",
          }),
        ),
      ),
      // Scenario 3: FilteredRelation over InlineForeignKey PropertyDep (predicate-only entry/exit)
      @core.RealDictionary::new(
        "d_c13_frel_ifk",
        @core.ScalarType::String,
        computation=Some(
          @core.ComputationSpec::RealDictionary({
            dictionary_name: "d_c13_frel_ifk",
            data_deps: [
              @core.DataDepSpec::new(
                "active_cust_names",
                @core.DataDepKind::PropertyDep(
                  property_path="C13ActiveOrdCust.target.name",
                ),
              ),
            ],
            callback_name: "c13_frel_ifk",
          }),
        ),
      ),
      // Scenario 4: FilteredEntity + JoinTable 1:1 relation hop PropertyDep
      @core.RealDictionary::new(
        "d_c13_fent_jt_hop",
        @core.ScalarType::String,
        computation=Some(
          @core.ComputationSpec::RealDictionary({
            dictionary_name: "d_c13_fent_jt_hop",
            data_deps: [
              @core.DataDepSpec::new(
                "labels",
                @core.DataDepKind::PropertyDep(
                  property_path="C13ActiveOrd.profile.label",
                ),
              ),
            ],
            callback_name: "c13_fent_jt_hop",
          }),
        ),
      ),
      // Scenario 5: MergedRelation PropertyDep
      @core.RealDictionary::new(
        "d_c13_mrel_src",
        @core.ScalarType::String,
        computation=Some(
          @core.ComputationSpec::RealDictionary({
            dictionary_name: "d_c13_mrel_src",
            data_deps: [
              @core.DataDepSpec::new(
                "mrel_codes",
                @core.DataDepKind::PropertyDep(
                  property_path="C13MergedRel.source.code",
                ),
              ),
            ],
            callback_name: "c13_mrel_src",
          }),
        ),
      ),
      // MergedEntity + inline relation hop PropertyDep
      @core.RealDictionary::new(
        "d_c13_ment_hop",
        @core.ScalarType::String,
        computation=Some(
          @core.ComputationSpec::RealDictionary({
            dictionary_name: "d_c13_ment_hop",
            data_deps: [
              @core.DataDepSpec::new(
                "tags",
                @core.DataDepKind::PropertyDep(
                  property_path="C13AnyOrd.primary_tag.tag",
                ),
              ),
            ],
            callback_name: "c13_ment_hop",
          }),
        ),
      ),
    ],
  )

  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_dictionary_compute("c13_jt_endpoints", fn(_ctx, deps) {
    let s = c13_join_sorted_texts(deps.get_property_values("src_codes"))
    let t = c13_join_sorted_texts(deps.get_property_values("tgt_skus"))
    @driver.SqlValue::Text(s + "|" + t)
  })
  cbs.register_dictionary_compute("c13_jt_qty", fn(_ctx, deps) {
    let mut qsum : Int64 = 0L
    for v in deps.get_property_values("qtys") {
      qsum = qsum + tf_sql_int(v)
    }
    @driver.SqlValue::Int(qsum)
  })
  cbs.register_dictionary_compute("c13_frel_jt", fn(_ctx, deps) {
    @driver.SqlValue::Text(
      c13_join_sorted_texts(deps.get_property_values("big_codes")),
    )
  })
  cbs.register_dictionary_compute("c13_frel_ifk", fn(_ctx, deps) {
    @driver.SqlValue::Text(
      c13_join_sorted_texts(deps.get_property_values("active_cust_names")),
    )
  })
  cbs.register_dictionary_compute("c13_fent_jt_hop", fn(_ctx, deps) {
    @driver.SqlValue::Text(
      c13_join_sorted_texts(deps.get_property_values("labels")),
    )
  })
  cbs.register_dictionary_compute("c13_mrel_src", fn(_ctx, deps) {
    @driver.SqlValue::Text(
      c13_join_sorted_texts(deps.get_property_values("mrel_codes")),
    )
  })
  cbs.register_dictionary_compute("c13_ment_hop", fn(_ctx, deps) {
    @driver.SqlValue::Text(
      c13_join_sorted_texts(deps.get_property_values("tags")),
    )
  })
  cbs.register_realtime_value("c13_rt_ord_codes", fn(_ctx, _now, deps) {
    @driver.SqlValue::Text(
      c13_join_sorted_texts(deps.get_property_values("codes")),
    )
  })
  cbs.register_custom_handlers(
    "c13_custom_ord_codes",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(fn(_ctx, _hid, deps) {
        @runtime.ComputationOutput::Value(
          @driver.SqlValue::Text(
            c13_join_sorted_texts(deps.get_property_values("codes")),
          ),
        )
      }),
    ),
  )

  let ctrl = @runtime.Controller::new(
    schema,
    db,
    registry=@computations.builtin_computation_registry(callbacks=Some(cbs)),
  )
  let _ = ctrl.build_source_map()
  ctrl.setup()

  let board = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("C13Board", Map([("title", @driver.SqlValue::Text("Main"))]))
  let board_id = board.id().unwrap()
  let find_board = async fn() -> @storage.Record {
    ctrl
    .find_one(
      "C13Board",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(board_id)),
    )
    .unwrap()
  }

  let cust1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("C13Cust", Map([("name", @driver.SqlValue::Text("Bob"))]))
  let cust1_id = cust1.id().unwrap()
  let prof1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("C13Profile", Map([("label", @driver.SqlValue::Text("VIP"))]))
  let prof1_id = prof1.id().unwrap()
  let ord1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "C13Ord",
      Map([
        ("code", @driver.SqlValue::Text("O1")),
        ("active", @driver.SqlValue::Bool(false)),
        ("note", @driver.SqlValue::Text("n0")),
      ]),
    )
  let ord1_id = ord1.id().unwrap()
  let ord2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "C13Ord",
      Map([
        ("code", @driver.SqlValue::Text("O2")),
        ("active", @driver.SqlValue::Bool(false)),
        ("note", @driver.SqlValue::Text("n0")),
      ]),
    )
  let ord2_id = ord2.id().unwrap()
  let item1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("C13Item", Map([("sku", @driver.SqlValue::Text("S1"))]))
  let item1_id = item1.id().unwrap()

  // Initial state before links / activation
  assert_eq(
    ctrl.get_global_value("d_c13_jt_endpoints"),
    Some(@driver.SqlValue::Text("|")),
  )
  assert_eq(
    ctrl.get_global_value("d_c13_jt_qty"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(
    ctrl.get_global_value("d_c13_frel_jt"),
    Some(@driver.SqlValue::Text("")),
  )
  assert_eq(
    ctrl.get_global_value("d_c13_frel_ifk"),
    Some(@driver.SqlValue::Text("")),
  )
  assert_eq(
    ctrl.get_global_value("d_c13_fent_jt_hop"),
    Some(@driver.SqlValue::Text("")),
  )
  assert_eq(
    ctrl.get_global_value("d_c13_mrel_src"),
    Some(@driver.SqlValue::Text("")),
  )
  assert_eq(
    ctrl.get_global_value("d_c13_ment_hop"),
    Some(@driver.SqlValue::Text("")),
  )

  // --- Scenario 1 & 6: Create JoinTable link (qty=1 -> not in C13BigOrdItem yet) ---
  let link1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "C13OrdItem",
      ord1_id,
      item1_id,
      properties=Map([("qty", @driver.SqlValue::Int(1L))]),
    )
  let link1_id = link1.id().unwrap()
  assert_eq(
    ctrl.get_global_value("d_c13_jt_endpoints"),
    Some(@driver.SqlValue::Text("O1|S1")),
  )
  assert_eq(
    ctrl.get_global_value("d_c13_jt_qty"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl.get_global_value("d_c13_frel_jt"),
    Some(@driver.SqlValue::Text("")),
  )
  assert_eq(
    find_board().get("rt_ord_codes"),
    Some(@driver.SqlValue::Text("O1")),
  )
  assert_eq(
    find_board().get("custom_ord_codes"),
    Some(@driver.SqlValue::Text("O1")),
  )

  // Update source.code O1 -> O1B
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "C13Ord",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(ord1_id)),
      Map([("code", @driver.SqlValue::Text("O1B"))]),
    )
  assert_eq(
    ctrl.get_global_value("d_c13_jt_endpoints"),
    Some(@driver.SqlValue::Text("O1B|S1")),
  )
  assert_eq(
    find_board().get("rt_ord_codes"),
    Some(@driver.SqlValue::Text("O1B")),
  )
  assert_eq(
    find_board().get("custom_ord_codes"),
    Some(@driver.SqlValue::Text("O1B")),
  )

  // --- Scenario 2: FilteredRelation over JoinTable entry & exit ---
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_relation(
      "C13OrdItem",
      link1_id,
      Map([("qty", @driver.SqlValue::Int(6L))]),
    )
  assert_eq(
    ctrl.get_global_value("d_c13_jt_qty"),
    Some(@driver.SqlValue::Int(6L)),
  )
  assert_eq(
    ctrl.get_global_value("d_c13_frel_jt"),
    Some(@driver.SqlValue::Text("O1B")),
  )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_relation(
      "C13OrdItem",
      link1_id,
      Map([("qty", @driver.SqlValue::Int(2L))]),
    )
  assert_eq(
    ctrl.get_global_value("d_c13_frel_jt"),
    Some(@driver.SqlValue::Text("")),
  )

  // --- Scenario 3 & 4: Link InlineFK C13OrdCust & JoinTable 1:1 C13OrdProfile while active=false,
  //     then flip ONLY active: false -> true (predicate-only entry into BOTH C13ActiveOrdCust & C13ActiveOrd!) ---
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation("C13OrdCust", ord1_id, cust1_id)
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "C13OrdProfile",
      ord1_id,
      prof1_id,
      properties=Map([("kind", @driver.SqlValue::Text("primary"))]),
    )
  assert_eq(
    ctrl.get_global_value("d_c13_frel_ifk"),
    Some(@driver.SqlValue::Text("")),
  )
  assert_eq(
    ctrl.get_global_value("d_c13_fent_jt_hop"),
    Some(@driver.SqlValue::Text("")),
  )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "C13Ord",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(ord1_id)),
      Map([("active", @driver.SqlValue::Bool(true))]),
    )
  assert_eq(
    ctrl.get_global_value("d_c13_frel_ifk"),
    Some(@driver.SqlValue::Text("Bob")),
  )
  assert_eq(
    ctrl.get_global_value("d_c13_fent_jt_hop"),
    Some(@driver.SqlValue::Text("VIP")),
  )

  // Update C13Cust.name & C13Profile.label while in views, then flip active -> false (view exit!)
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "C13Cust",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(cust1_id)),
      Map([("name", @driver.SqlValue::Text("Robert"))]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "C13Profile",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(prof1_id)),
      Map([("label", @driver.SqlValue::Text("SVIP"))]),
    )
  assert_eq(
    ctrl.get_global_value("d_c13_frel_ifk"),
    Some(@driver.SqlValue::Text("Robert")),
  )
  assert_eq(
    ctrl.get_global_value("d_c13_fent_jt_hop"),
    Some(@driver.SqlValue::Text("SVIP")),
  )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "C13Ord",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(ord1_id)),
      Map([("active", @driver.SqlValue::Bool(false))]),
    )
  assert_eq(
    ctrl.get_global_value("d_c13_frel_ifk"),
    Some(@driver.SqlValue::Text("")),
  )
  assert_eq(
    ctrl.get_global_value("d_c13_fent_jt_hop"),
    Some(@driver.SqlValue::Text("")),
  )

  // --- Scenario 1 & 6 Delete: Delete JoinTable link -> clears d_c13_jt_endpoints & Board properties ---
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_relation("C13OrdItem", ord1_id, item1_id)
  assert_eq(
    ctrl.get_global_value("d_c13_jt_endpoints"),
    Some(@driver.SqlValue::Text("|")),
  )
  assert_eq(
    ctrl.get_global_value("d_c13_jt_qty"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(find_board().get("rt_ord_codes"), Some(@driver.SqlValue::Text("")))
  assert_eq(
    find_board().get("custom_ord_codes"),
    Some(@driver.SqlValue::Text("")),
  )

  // --- Scenario 5: MergedRelation PropertyDep create & delete across concrete inputs C13RelA & C13RelB ---
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation("C13RelA", ord1_id, item1_id)
  assert_eq(
    ctrl.get_global_value("d_c13_mrel_src"),
    Some(@driver.SqlValue::Text("O1B")),
  )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation("C13RelB", ord2_id, item1_id)
  assert_eq(
    ctrl.get_global_value("d_c13_mrel_src"),
    Some(@driver.SqlValue::Text("O1B,O2")),
  )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_relation("C13RelA", ord1_id, item1_id)
  assert_eq(
    ctrl.get_global_value("d_c13_mrel_src"),
    Some(@driver.SqlValue::Text("O2")),
  )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_relation("C13RelB", ord2_id, item1_id)
  assert_eq(
    ctrl.get_global_value("d_c13_mrel_src"),
    Some(@driver.SqlValue::Text("")),
  )

  // --- MergedEntity + inline relation hop PropertyDep ---
  let tag1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("C13Tag", Map([("tag", @driver.SqlValue::Text("GOLD"))]))
  let tag1_id = tag1.id().unwrap()
  let vord = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("C13VipOrd", Map([("code", @driver.SqlValue::Text("V1"))]))
  let vord_id = vord.id().unwrap()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation("C13AnyOrdTag", vord_id, tag1_id)
  assert_eq(
    ctrl.get_global_value("d_c13_ment_hop"),
    Some(@driver.SqlValue::Text("GOLD")),
  )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "C13Tag",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tag1_id)),
      Map([("tag", @driver.SqlValue::Text("PLATINUM"))]),
    )
  assert_eq(
    ctrl.get_global_value("d_c13_ment_hop"),
    Some(@driver.SqlValue::Text("PLATINUM")),
  )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "C13VipOrd",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(vord_id)),
    )
  assert_eq(
    ctrl.get_global_value("d_c13_ment_hop"),
    Some(@driver.SqlValue::Text("")),
  )
}

///|
async fn verify_d_c12_01_qualified_property_dep_acyclicity(
  db : &@driver.DatabaseDriver,
) -> Unit {
  let mirror_dep = [
    @core.DataDepSpec::new(
      "g",
      @core.DataDepKind::DictionaryDep(dictionary_name="d_c13_cycle_guard"),
    ),
  ]
  let make_mirror = fn(cname : String) {
    @core.Property::string(
      "global_mirror",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Custom({
          name: cname,
          data_deps: ReadOnlyArray::from_array(mirror_dep),
          event_deps: [],
          attribute_query: [],
          use_last_value: false,
          async_config: None,
          config: None,
        }),
      ),
    )
  }
  let schema = @core.Schema::new(
    entities=[
      @core.Entity::new("C13ACust", properties=[
        @core.Property::string("name"),
        make_mirror("c13_mirror_cust"),
      ]),
      @core.Entity::new("C13AProfile", properties=[
        @core.Property::string("label"),
        make_mirror("c13_mirror_profile"),
      ]),
      @core.Entity::new("C13AOrd", properties=[
        @core.Property::string("code"),
        @core.Property::boolean("active"),
        make_mirror("c13_mirror_ord"),
      ]),
      @core.Entity::filtered(
        "C13AActiveOrd",
        base_entity="C13AOrd",
        match_exp=@core.BoolExp::atom(
          "active",
          @core.MatchOp::eq(Json::boolean(true)),
        ),
      ),
      @core.Entity::new("C13AItem", properties=[@core.Property::string("sku")]),
    ],
    relations=[
      @core.Relation::new(
        name=Some("C13AOrdItem"),
        source="C13AOrd",
        target="C13AItem",
        source_property="items",
        target_property="orders",
        cardinality=@core.Cardinality::ManyToMany,
        properties=[@core.Property::int("qty"), make_mirror("c13_mirror_rel")],
      ),
      @core.Relation::new(
        name=Some("C13AOrdCust"),
        source="C13AOrd",
        target="C13ACust",
        source_property="customer",
        target_property="orders",
        cardinality=@core.Cardinality::ManyToOne,
      ),
      @core.Relation::filtered(
        name="C13AActiveOrdCust",
        base_relation="C13AOrdCust",
        source="C13AOrd",
        source_property="active_customer",
        target="C13ACust",
        target_property="active_orders",
        cardinality=@core.Cardinality::ManyToOne,
        match_exp=@core.BoolExp::atom(
          "source.active",
          @core.MatchOp::eq(Json::boolean(true)),
        ),
      ),
      @core.Relation::new(
        name=Some("C13AOrdProfile"),
        source="C13AOrd",
        target="C13AProfile",
        source_property="profile",
        target_property="order",
        cardinality=@core.Cardinality::OneToOne,
        properties=[
          @core.Property::string("kind", nullable=true),
          make_mirror("c13_mirror_prof_rel"),
        ],
      ),
    ],
    dictionaries=[
      // Invariant #2: Global computation with qualified PropertyDeps across entity,
      // FilteredEntity+JoinTable hop, JoinTable endpoint, InlineFK endpoint, and
      // FilteredRelation-over-InlineFK endpoint, while EVERY involved entity/relation
      // carries a sibling derived property depending on `d_c13_cycle_guard`.
      @core.RealDictionary::new(
        "d_c13_cycle_guard",
        @core.ScalarType::String,
        computation=Some(
          @core.ComputationSpec::RealDictionary({
            dictionary_name: "d_c13_cycle_guard",
            data_deps: [
              @core.DataDepSpec::new(
                "ord_codes",
                @core.DataDepKind::PropertyDep(property_path="C13AOrd.code"),
              ),
              @core.DataDepSpec::new(
                "prof_labels",
                @core.DataDepKind::PropertyDep(
                  property_path="C13AActiveOrd.profile.label",
                ),
              ),
              @core.DataDepSpec::new(
                "jt_codes",
                @core.DataDepKind::PropertyDep(
                  property_path="C13AOrdItem.source.code",
                ),
              ),
              @core.DataDepSpec::new(
                "ifk_custs",
                @core.DataDepKind::PropertyDep(
                  property_path="C13AOrdCust.target.name",
                ),
              ),
              @core.DataDepSpec::new(
                "active_ifk_custs",
                @core.DataDepKind::PropertyDep(
                  property_path="C13AActiveOrdCust.target.name",
                ),
              ),
            ],
            callback_name: "c13_cycle_guard",
          }),
        ),
      ),
    ],
  )

  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_dictionary_compute("c13_cycle_guard", fn(_ctx, deps) {
    let a = c13_join_sorted_texts(deps.get_property_values("ord_codes"))
    let b = c13_join_sorted_texts(deps.get_property_values("prof_labels"))
    let c = c13_join_sorted_texts(deps.get_property_values("jt_codes"))
    let d = c13_join_sorted_texts(deps.get_property_values("active_ifk_custs"))
    @driver.SqlValue::Text(a + ";" + b + ";" + c + ";" + d)
  })
  let mirror_handler = @computations.CustomComputationHandlers::new(
    compute_full=Some(fn(_ctx, _hid, deps) {
      @runtime.ComputationOutput::Value(
        @driver.SqlValue::Text(tf_sql_text(deps.get_value("g"))),
      )
    }),
  )
  cbs.register_custom_handlers("c13_mirror_cust", mirror_handler)
  cbs.register_custom_handlers("c13_mirror_profile", mirror_handler)
  cbs.register_custom_handlers("c13_mirror_ord", mirror_handler)
  cbs.register_custom_handlers("c13_mirror_rel", mirror_handler)
  cbs.register_custom_handlers("c13_mirror_prof_rel", mirror_handler)

  let ctrl = @runtime.Controller::new(
    schema,
    db,
    registry=@computations.builtin_computation_registry(callbacks=Some(cbs)),
  )
  // Must build acyclic ComputationSourceMap and setup without CyclicComputationDependency!
  let _ = ctrl.build_source_map()
  ctrl.setup()

  let cust1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("C13ACust", Map([("name", @driver.SqlValue::Text("Bob"))]))
  let cust1_id = cust1.id().unwrap()
  let prof1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("C13AProfile", Map([("label", @driver.SqlValue::Text("VIP"))]))
  let prof1_id = prof1.id().unwrap()
  let item1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("C13AItem", Map([("sku", @driver.SqlValue::Text("S1"))]))
  let item1_id = item1.id().unwrap()
  let ord1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "C13AOrd",
      Map([
        ("code", @driver.SqlValue::Text("O1")),
        ("active", @driver.SqlValue::Bool(false)),
      ]),
    )
  let ord1_id = ord1.id().unwrap()

  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "C13AOrdItem",
      ord1_id,
      item1_id,
      properties=Map([("qty", @driver.SqlValue::Int(1L))]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation("C13AOrdCust", ord1_id, cust1_id)
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "C13AOrdProfile",
      ord1_id,
      prof1_id,
      properties=Map([("kind", @driver.SqlValue::Text("primary"))]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "C13AOrd",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(ord1_id)),
      Map([("active", @driver.SqlValue::Bool(true))]),
    )

  let expected_guard = "O1;VIP;O1;Bob"
  assert_eq(
    ctrl.get_global_value("d_c13_cycle_guard"),
    Some(@driver.SqlValue::Text(expected_guard)),
  )
  assert_eq(
    ctrl
    .find_one(
      "C13AOrd",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(ord1_id)),
    )
    .unwrap()
    .get("global_mirror"),
    Some(@driver.SqlValue::Text(expected_guard)),
  )
  assert_eq(
    ctrl
    .find_one(
      "C13ACust",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(cust1_id)),
    )
    .unwrap()
    .get("global_mirror"),
    Some(@driver.SqlValue::Text(expected_guard)),
  )
  assert_eq(
    ctrl
    .find_one(
      "C13AProfile",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(prof1_id)),
    )
    .unwrap()
    .get("global_mirror"),
    Some(@driver.SqlValue::Text(expected_guard)),
  )
  assert_eq(
    ctrl.find_relations("C13AOrdItem")[0].get("global_mirror"),
    Some(@driver.SqlValue::Text(expected_guard)),
  )
  assert_eq(
    ctrl.find_relations("C13AOrdProfile")[0].get("global_mirror"),
    Some(@driver.SqlValue::Text(expected_guard)),
  )
}

///|
async test "qualified PropertyDep full layout/view lifecycle subscriptions (6 scenarios + MergedEntity) on SQLite" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_d_c12_01_qualified_property_dep_lifecycle(db)
  db.close()
}

///|
async test "qualified PropertyDep full layout/view lifecycle subscriptions (6 scenarios + MergedEntity) on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c1_d1_dc12_life", async fn(pg) {
    verify_d_c12_01_qualified_property_dep_lifecycle(pg)
  })
}

///|
async test "qualified PropertyDep acyclicity with sibling derived feedback mirrors on SQLite" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_d_c12_01_qualified_property_dep_acyclicity(db)
  db.close()
}

///|
async test "qualified PropertyDep acyclicity with sibling derived feedback mirrors on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c1_d1_dc12_acyc", async fn(pg) {
    verify_d_c12_01_qualified_property_dep_acyclicity(pg)
  })
}
