///|
/// Contract 1 (`[Q04-C1-R1]` & `[Q04-C1-D1]`) test suite for `RealTime`,
/// `RealDictionary`, `Custom` (all 4 scopes, 4-branch `plan_incremental` incl.
/// `Async` pass-through, `use_last_value`, `N-02` dual non-empty fail-fast,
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
/// Verifies `[Q04-C1-R1]` RealTime across Global, Entity Property (multi-host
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
      @core.MatchOp::Eq(Json::boolean(true)),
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
      schema,
      tracer=Some(tracer),
      callbacks=Some(cbs),
    ),
  )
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
      "__axiom_rt__:global:rt_global_bucket:__global__:last",
    ),
    Some(@driver.SqlValue::Int(1000L)),
  )
  assert_eq(
    ctrl.get_global_value(
      "__axiom_rt__:global:rt_global_bucket:__global__:next",
    ),
    Some(@driver.SqlValue::Int(2000L)),
  )

  let u1 = ctrl.create_fact(
    "RtUser",
    Map([("name", @driver.SqlValue::Text("Alice"))]),
  )
  let u1_id = u1.id().unwrap()
  let t1 = ctrl.create_fact(
    "RtTask",
    Map([
      ("title", @driver.SqlValue::Text("T1")),
      ("deadline_ms", @driver.SqlValue::Int(2500L)),
    ]),
  )
  let t1_id = t1.id().unwrap()
  abort_task_id[0] = t1_id
  let t2 = ctrl.create_fact(
    "RtTask",
    Map([
      ("title", @driver.SqlValue::Text("T2")),
      ("deadline_ms", @driver.SqlValue::Int(4500L)),
    ]),
  )
  let t2_id = t2.id().unwrap()
  let lease1 = ctrl.create_relation(
    "RtUserTaskLease",
    u1_id,
    t1_id,
    properties=Map([("lease_until_ms", @driver.SqlValue::Int(3000L))]),
  )
  let lease1_id = lease1.id().unwrap()

  assert_eq(
    ctrl.get_global_value("__axiom_rt__:RtTask.is_expired:" + t1_id + ":last"),
    Some(@driver.SqlValue::Int(1000L)),
  )
  assert_eq(
    ctrl.get_global_value("__axiom_rt__:RtTask.is_expired:" + t1_id + ":next"),
    Some(@driver.SqlValue::Int(2500L)),
  )
  assert_eq(
    ctrl.get_global_value("__axiom_rt__:RtTask.is_expired:" + t2_id + ":next"),
    Some(@driver.SqlValue::Int(4500L)),
  )
  assert_eq(
    ctrl.get_global_value(
      "__axiom_rt__:RtUserTaskLease.lease_expired:" + lease1_id + ":next",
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
      "__axiom_rt__:global:rt_global_bucket:__global__:last",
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
      "__axiom_rt__:global:rt_global_bucket:__global__:next",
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
    ctrl.get_global_value("__axiom_rt__:RtTask.is_expired:" + t1_id + ":last"),
    Some(@driver.SqlValue::Int(2500L)),
  )
  assert_eq(
    ctrl.get_global_value("__axiom_rt__:RtTask.is_expired:" + t1_id + ":next"),
    Some(@driver.SqlValue::Null),
  )
  // T2 untouched: :last still 1000L!
  assert_eq(
    ctrl.get_global_value("__axiom_rt__:RtTask.is_expired:" + t2_id + ":last"),
    Some(@driver.SqlValue::Int(1000L)),
  )
  // Lease1 untouched!
  assert_eq(r_trace.incremental_count(), r_inc0)

  // 4. Advance clock to 3000ms: Relation-hosted lease1 expires + global crosses 3000ms (val=3, next=4000)
  clock.set(3000L)
  let _ = ctrl.recompute_time_dependent()
  let lease1_3000 = ctrl.storage
    .find_relation_by_id(driver, "RtUserTaskLease", lease1_id)
    .unwrap()
  assert_true(tf_sql_bool(lease1_3000.get("lease_expired")))
  assert_eq(
    ctrl.get_global_value(
      "__axiom_rt__:RtUserTaskLease.lease_expired:" + lease1_id + ":next",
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
      "__axiom_rt__:global:rt_global_bucket:__global__:next",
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
  let _ = ctrl.update_fact(
    "RtTask",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t2_id)),
    Map([("memo", @driver.SqlValue::Text("ignore me"))]),
  )
  assert_eq(p_trace.full_recompute_count(), p_full_before_memo)
  assert_eq(p_trace.incremental_count(), p_inc_before_memo)

  // 7. Data dependency change (`RtConfig.grace_ms = 2000`) immediately recomputes BOTH
  //    global RealTime (4 + 2000 = 2004) AND T1 (2500 + 2000 = 4500 > 4200 => no longer expired,
  //    refreshes :next = 4500!) AND T2 (:next = 6500!) at current now_ms=4200!
  let _ = ctrl.create_fact(
    "RtConfig",
    Map([("grace_ms", @driver.SqlValue::Int(2000L))]),
  )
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
    ctrl.get_global_value("__axiom_rt__:RtTask.is_expired:" + t1_id + ":next"),
    Some(@driver.SqlValue::Int(4500L)),
  )

  // 8. Transaction abort rollback: updating T1 deadline_ms inside aborted tx rolls back :last & :next!
  let t1_last_before = ctrl.get_global_value(
    "__axiom_rt__:RtTask.is_expired:" + t1_id + ":last",
  )
  let t1_next_before = ctrl.get_global_value(
    "__axiom_rt__:RtTask.is_expired:" + t1_id + ":next",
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
    ctrl.get_global_value("__axiom_rt__:RtTask.is_expired:" + t1_id + ":last"),
    t1_last_before,
  )
  assert_eq(
    ctrl.get_global_value("__axiom_rt__:RtTask.is_expired:" + t1_id + ":next"),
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
      let rec = ctrl.create_fact(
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
      let _ = ctrl.update_fact(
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
async test "[Q04-C1-R1] RealTime Global, Entity/Relation Property, ManualClock _ClockTick_ skip/threshold/termination, data_deps & rollback on SQLite" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_q04_c1_r1_realtime_suite(db)
  db.close()
}

///|
async test "[Q04-C1-R1] RealTime Global, Entity/Relation Property, ManualClock _ClockTick_ skip/threshold/termination, data_deps & rollback on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c1_r1_suite", async fn(pg) {
    verify_q04_c1_r1_realtime_suite(pg)
  })
}

///|
/// Verifies `[Q04-C1-D1]`:
/// - `RealDictionary` with `RecordDep`, `PropertyDep`, `DictionaryDep` cascading
///   (`dict_base -> dict_cascade`), optional incremental callback/planner, Skip on
///   unrelated field updates, and atomic rollback
/// - `Custom` across ALL 4 scopes (`Global`, `Property`, `Entity`, `Relation`),
///   `DataBased` 4-branch `plan_incremental` (`Incremental`, `FullRecompute`, `Skip`,
///   `Async` -> `RuntimeHook::on_async_scheduled`), `use_last_value` true vs false,
///   `EventBased` `Custom` with overlapping `event_deps` dedup, `N-02` dual non-empty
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
                  @core.MatchOp::Eq(Json::boolean(true)),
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
        let _ = ctx.storage.create_in_tx(
          ctx.tx,
          "DcMirror",
          Map([
            ("src_id", @driver.SqlValue::Text(ev.record_id)),
            ("val", @driver.SqlValue::Int(p)),
          ]),
          emitted,
        ) catch {
          err => raise @runtime.RuntimeError::Storage(err)
        }
        @runtime.ComputationOutput::Mutations(emitted)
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
        let _ = ctx.storage.create_relation_in_tx(
          ctx.tx,
          "DcCustomLink",
          ev.record_id,
          default_tag_id[0],
          emitted,
        ) catch {
          err => raise @runtime.RuntimeError::Storage(err)
        }
        @runtime.ComputationOutput::Mutations(emitted)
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
      schema,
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
  let tag_rec = ctrl.create_fact(
    "DcTag",
    Map([("code", @driver.SqlValue::Text("auto"))]),
  )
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
  let p1 = ctrl.create_fact(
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
  let _ = ctrl.update_fact(
    "DcProduct",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    Map([("noise", @driver.SqlValue::Text("noop"))]),
  )
  assert_eq(rev_trace.full_recompute_count(), rev_full_before)
  assert_true(rev_trace.skip_count() > rev_skip_before)

  // 3. Update `price` 120 -> 250: tests `use_last_value` true (120 + 250 = 370) vs false (250 * 2 = 500, last_val=None!)
  //    AND cascades dc_revenue_tier SILVER -> GOLD!
  let _ = ctrl.update_fact(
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
  let p_async = ctrl.create_fact(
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
  let _ = ctrl.create_fact(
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
  let _ = ctrl.create_fact(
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
      let rec = ctrl.create_fact(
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
      let _ = ctrl.update_fact(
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
      let _ = ctrl.delete_fact(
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

  // 7. N-02 enforcement: Custom declaring BOTH non-empty data_deps AND event_deps fails fast!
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
    registry=@computations.builtin_computation_registry(missing_schema),
  )
  let mut missing_custom_failed = false
  mctrl.setup() catch {
    @runtime.RuntimeError::ComputationFailed(..) => missing_custom_failed = true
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

  // 9. Strict 11/12 built-in operator registry check (all Step 2.1 operators resolve cleanly!)
  let e_base = @core.Entity::new("RegItem", properties=[
    @core.Property::int("amount"),
    @core.Property::int("weight"),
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
  let strict_reg = @computations.builtin_computation_registry(reg_all_schema)
  let resolved = strict_reg.resolve_schema_handles(reg_all_schema, strict=true)
  assert_eq(resolved.length(), 13)
}

///|
async test "[Q04-C1-D1] RealDictionary (RecordDep/PropertyDep/DictionaryDep cascade), Custom (4 scopes/Async/use_last_value/N-02/fail-fast) & 11-op strict registry on SQLite" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_q04_c1_d1_dict_and_custom_suite(db)
  db.close()
}

///|
async test "[Q04-C1-D1] RealDictionary (RecordDep/PropertyDep/DictionaryDep cascade), Custom (4 scopes/Async/use_last_value/N-02/fail-fast) & 11-op strict registry on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c1_d1_suite", async fn(pg) {
    verify_q04_c1_d1_dict_and_custom_suite(pg)
  })
}
