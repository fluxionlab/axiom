///|
priv struct RtSqlLog {
  sqls : Array[String]
}

///|
fn RtSqlLog::new() -> RtSqlLog {
  { sqls: [], }
}

///|
fn RtSqlLog::clear(self : RtSqlLog) -> Unit {
  self.sqls.clear()
}

///|
fn RtSqlLog::select_sqls(self : RtSqlLog) -> Array[String] {
  let out : Array[String] = []
  for s in self.sqls {
    let t = s.trim().to_owned()
    if t.has_prefix("SELECT") || t.has_prefix("WITH") {
      out.push(t)
    }
  }
  out
}

///|
fn RtSqlLog::update_sqls(self : RtSqlLog) -> Array[String] {
  let out : Array[String] = []
  for s in self.sqls {
    let t = s.trim().to_owned()
    if t.has_prefix("UPDATE") {
      out.push(t)
    }
  }
  out
}

///|
priv struct RtSqlSpyTx {
  inner : &@driver.TransactionConn
  log : RtSqlLog
}

///|
impl @driver.TransactionConn for RtSqlSpyTx with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for RtSqlSpyTx with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for RtSqlSpyTx with fn query(self, sql, params) {
  let rows = self.inner.query(sql, params)
  self.log.sqls.push(sql)
  rows
}

///|
impl @driver.TransactionConn for RtSqlSpyTx with fn execute(self, sql, params) {
  let res = self.inner.execute(sql, params)
  self.log.sqls.push(sql)
  res
}

///|
impl @driver.TransactionConn for RtSqlSpyTx with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for RtSqlSpyTx with fn rollback_to_savepoint(
  self,
  name,
) {
  self.inner.rollback_to_savepoint(name)
}

///|
impl @driver.TransactionConn for RtSqlSpyTx with fn release_savepoint(
  self,
  name,
) {
  self.inner.release_savepoint(name)
}

///|
priv struct RtSqlSpyDriver {
  inner : &@driver.DatabaseDriver
  log : RtSqlLog
}

///|
fn RtSqlSpyDriver::wrap(
  inner : &@driver.DatabaseDriver,
) -> (RtSqlSpyDriver, RtSqlLog) {
  let log = RtSqlLog::new()
  ({ inner, log, }, log)
}

///|
impl @driver.DatabaseDriver for RtSqlSpyDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for RtSqlSpyDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for RtSqlSpyDriver with fn query(self, sql, params) {
  let rows = self.inner.query(sql, params)
  self.log.sqls.push(sql)
  rows
}

///|
impl @driver.DatabaseDriver for RtSqlSpyDriver with fn execute(
  self,
  sql,
  params,
) {
  let res = self.inner.execute(sql, params)
  self.log.sqls.push(sql)
  res
}

///|
impl @driver.DatabaseDriver for RtSqlSpyDriver with fn begin_transaction(
  self,
  isolation,
) {
  let inner_tx = self.inner.begin_transaction(isolation)
  ({ inner: inner_tx, log: self.log, } : RtSqlSpyTx)
}

///|
impl @driver.DatabaseDriver for RtSqlSpyDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for RtSqlSpyDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for RtSqlSpyDriver with fn try_acquire_advisory_lock(
  self,
  lock_key,
) {
  self.inner.try_acquire_advisory_lock(lock_key)
}

///|
impl @driver.DatabaseDriver for RtSqlSpyDriver with fn close(self) {
  self.inner.close()
}

///|
/// Default `RuntimeHook` (does NOT override `requires_full_old_record` -> inherits `true`).
priv struct DefaultFullOldHook {
  captured_old_present : Array[Bool]
}

///|
impl @runtime.RuntimeHook for DefaultFullOldHook with fn on_setup(
  _self,
  _storage,
  _driver,
) {
  ()
}

///|
impl @runtime.RuntimeHook for DefaultFullOldHook with fn before_commit(
  self,
  _tx,
  events,
) {
  for ev in events {
    if ev.kind == @core.MutationEventKind::Update {
      self.captured_old_present.push(ev.old_record is Some(_))
    }
  }
}

///|
impl @runtime.RuntimeHook for DefaultFullOldHook with fn after_commit(
  _self,
  _op,
  _events,
) {
  ()
}

///|
impl @runtime.RuntimeHook for DefaultFullOldHook with fn on_async_scheduled(
  _self,
  _ctx,
  _cid,
  _target,
  _hid,
  _payload,
) {
  ()
}

///|
/// Plan-aware `RuntimeHook` overriding `requires_full_old_record` -> `false` (like Q-04 `_Outbox_`).
priv struct PlanAwareNoOldHook {
  captured_count : Array[Int32]
}

///|
impl @runtime.RuntimeHook for PlanAwareNoOldHook with fn on_setup(
  _self,
  _storage,
  _driver,
) {
  ()
}

///|
impl @runtime.RuntimeHook for PlanAwareNoOldHook with fn before_commit(
  self,
  _tx,
  events,
) {
  self.captured_count.push(events.length())
}

///|
impl @runtime.RuntimeHook for PlanAwareNoOldHook with fn after_commit(
  _self,
  _op,
  _events,
) {
  ()
}

///|
impl @runtime.RuntimeHook for PlanAwareNoOldHook with fn on_async_scheduled(
  _self,
  _ctx,
  _cid,
  _target,
  _hid,
  _payload,
) {
  ()
}

///|
impl @runtime.RuntimeHook for PlanAwareNoOldHook with fn requires_full_old_record(
  _self,
  _record_name,
) {
  false
}

///|
/// Uncompiled dynamic `ComputationHandle` subscribing to `DocItem` updates.
priv struct DynamicDocWatcherHandle {
  saw_old_notes : Array[String]
}

///|
impl @runtime.ComputationHandle for DynamicDocWatcherHandle with fn id(_self) {
  "dyn_doc_watcher"
}

///|
impl @runtime.ComputationHandle for DynamicDocWatcherHandle with fn target(
  _self,
) {
  @runtime.ComputationTarget::Global("dyn_watch_flag")
}

///|
impl @runtime.ComputationHandle for DynamicDocWatcherHandle with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for DynamicDocWatcherHandle with fn data_dep_sources(
  _self,
) {
  ["entity:DocItem"]
}

///|
impl @runtime.ComputationHandle for DynamicDocWatcherHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for DynamicDocWatcherHandle with fn plan_incremental(
  _self,
  ev,
) {
  if ev.record_name == "DocItem" && ev.kind == @core.MutationEventKind::Update {
    @runtime.IncrementalPlan::Incremental(["DocItem"], false)
  } else {
    @runtime.IncrementalPlan::Skip("not_update")
  }
}

///|
impl @runtime.ComputationHandle for DynamicDocWatcherHandle with fn resolve_target_ids(
  _self,
  _ctx,
  _ev,
) {
  []
}

///|
impl @runtime.ComputationHandle for DynamicDocWatcherHandle with fn compute_full(
  _self,
  _ctx,
  _hid,
) {
  @runtime.ComputationOutput::Value(@driver.SqlValue::Int(0L))
}

///|
impl @runtime.ComputationHandle for DynamicDocWatcherHandle with fn compute_incremental(
  self,
  _ctx,
  ev,
  _hid,
  _last,
) {
  match ev.old_record {
    Some(old_r) =>
      match old_r.get("note") {
        Some(@driver.SqlValue::Text(s)) => self.saw_old_notes.push(s)
        _ => self.saw_old_notes.push("<missing>")
      }
    None => self.saw_old_notes.push("<none>")
  }
  @runtime.ComputationOutput::Skip
}

///|
impl @runtime.ComputationHandle for DynamicDocWatcherHandle with fn apply_event(
  _self,
  _ctx,
  _ev,
  _hid,
  _last,
) {
  @runtime.ComputationOutput::Skip
}

///|
async fn run_runtime_update_policy_pushdown_suite(
  raw_driver : &@driver.DatabaseDriver,
) -> Unit {
  let (spy_drv, log) = RtSqlSpyDriver::wrap(raw_driver)
  let drv : &@driver.DatabaseDriver = spy_drv

  let doc = @core.Entity::new("DocItem", properties=[
    @core.Property::string("note"),
    @core.Property::int("views"),
    @core.Property::string("huge_body"),
  ])
  let update_doc_inter = @core.Interaction::new(
    name="update_doc_note",
    action=@core.Action::new("update_doc_note", kind=@core.ActionKind::Update),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "doc_id",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
        ),
        @core.PayloadItem::new(
          "note",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
        ),
      ]),
    ),
    persistence=@core.EventPersistence::Ephemeral,
  )
  let schema = @core.Schema::new(entities=[doc], interactions=[update_doc_inter])

  // 1. Clean Controller (no dynamic hooks/SE/handles):
  //    effective_update_old_record_policy == PlanDriven across update_fact,
  //    ActionWriteContext::update_fact, and BusinessTransactionScope::update_fact (0 pre-SELECTs!)
  let ctrl = @runtime.Controller::new(schema, drv)
  ctrl.setup()
  assert_eq(
    ctrl.effective_update_old_record_policy("DocItem"),
    @storage.UpdateOldRecordPolicy::PlanDriven,
  )
  let _ = ctrl.create_fact(
    "DocItem",
    Map([
      ("id", @driver.SqlValue::Text("d1")),
      ("note", @driver.SqlValue::Text("n0")),
      ("views", @driver.SqlValue::Int(1L)),
      ("huge_body", @driver.SqlValue::Text("HUGE")),
    ]),
  )

  // 1a. Controller::update_fact -> 0 SELECTs!
  log.clear()
  let u1 = ctrl.update_fact(
    "DocItem",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("d1")),
    Map([("note", @driver.SqlValue::Text("n1"))]),
  )
  assert_eq(log.select_sqls().length(), 0)
  assert_eq(log.update_sqls().length(), 1)
  assert_eq(u1[0].get("note"), Some(@driver.SqlValue::Text("n1")))

  // 1b. ActionWriteContext::update_fact -> 0 SELECTs!
  ctrl.register_action("update_doc_note", async fn(wctx, ictx) {
    let did = match ictx.payload.get("doc_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let note = ictx.payload.get("note").unwrap_or(@driver.SqlValue::Text(""))
    let _ = wctx.update_fact(
      "DocItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(did)),
      Map([("note", note)]),
    )
  })
  log.clear()
  let _ = ctrl.dispatch(
    "update_doc_note",
    @runtime.InteractionContext::new(
      payload=Map([
        ("doc_id", @driver.SqlValue::Text("d1")),
        ("note", @driver.SqlValue::Text("n2")),
      ]),
    ),
  )
  assert_eq(log.select_sqls().length(), 0)
  assert_eq(log.update_sqls().length(), 1)

  // 1c. BusinessTransactionScope::update_fact -> 0 SELECTs!
  log.clear()
  let _ = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(),
    async fn(scope) {
      let _ = scope.update_fact(
        "DocItem",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("d1")),
        Map([("note", @driver.SqlValue::Text("n3"))]),
      )
    },
  )
  assert_eq(log.select_sqls().length(), 0)
  assert_eq(log.update_sqls().length(), 1)

  // 2. Plan-aware RuntimeHook (`requires_full_old_record == false`) keeps PlanDriven (0 pre-SELECTs!)
  let plan_hook : PlanAwareNoOldHook = { captured_count: [], }
  ctrl.register_hook(plan_hook)
  assert_eq(
    ctrl.effective_update_old_record_policy("DocItem"),
    @storage.UpdateOldRecordPolicy::PlanDriven,
  )
  log.clear()
  let _ = ctrl.update_fact(
    "DocItem",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("d1")),
    Map([("note", @driver.SqlValue::Text("n4"))]),
  )
  assert_eq(log.select_sqls().length(), 0)
  assert_eq(plan_hook.captured_count, [1])

  // 3. Default RuntimeHook (`requires_full_old_record` defaults to `true`) safely falls back to FullSnapshot!
  let default_hook : DefaultFullOldHook = { captured_old_present: [], }
  ctrl.register_hook(default_hook)
  assert_eq(
    ctrl.effective_update_old_record_policy("DocItem"),
    @storage.UpdateOldRecordPolicy::FullSnapshot,
  )
  log.clear()
  let _ = ctrl.update_fact(
    "DocItem",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("d1")),
    Map([("note", @driver.SqlValue::Text("n5"))]),
  )
  assert_eq(log.select_sqls().length(), 1)
  assert_eq(default_hook.captured_old_present, [true])

  // 4. Fresh Controller + dynamic register_record_mutation_side_effect:
  //    Create-only side effect keeps PlanDriven; Update side effect falls back to FullSnapshot!
  let ctrl_se = @runtime.Controller::new(schema, drv)
  ctrl_se.register_record_mutation_side_effect(
    @core.RecordMutationSideEffect::new(
      name="dyn_create_se",
      record_name="DocItem",
      handler_name="h_create",
      mutation_types=[@core.MutationEventKind::Create],
    ),
    fn(_ctx, _ev) { None },
  )
  assert_eq(
    ctrl_se.effective_update_old_record_policy("DocItem"),
    @storage.UpdateOldRecordPolicy::PlanDriven,
  )
  let se_saw_old : Array[Bool] = []
  ctrl_se.register_record_mutation_side_effect(
    @core.RecordMutationSideEffect::new(
      name="dyn_update_se",
      record_name="DocItem",
      handler_name="h_update",
      mutation_types=[@core.MutationEventKind::Update],
    ),
    fn(_ctx, ev) {
      se_saw_old.push(ev.old_record is Some(_))
      None
    },
  )
  assert_eq(
    ctrl_se.effective_update_old_record_policy("DocItem"),
    @storage.UpdateOldRecordPolicy::FullSnapshot,
  )
  ctrl_se.register_action("update_doc_note", async fn(wctx, ictx) {
    let did = match ictx.payload.get("doc_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let note = ictx.payload.get("note").unwrap_or(@driver.SqlValue::Text(""))
    let _ = wctx.update_fact(
      "DocItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(did)),
      Map([("note", note)]),
    )
  })
  log.clear()
  let _ = ctrl_se.dispatch(
    "update_doc_note",
    @runtime.InteractionContext::new(
      payload=Map([
        ("doc_id", @driver.SqlValue::Text("d1")),
        ("note", @driver.SqlValue::Text("n6")),
      ]),
    ),
  )
  assert_eq(log.select_sqls().length(), 1)
  assert_eq(se_saw_old, [true])

  // 5. Fresh Controller + dynamic uncompiled ComputationHandle via register_computation:
  //    Safely falls back to FullSnapshot and delivers exact old_record to handle!
  let ctrl_dyn = @runtime.Controller::new(schema, drv)
  let dyn_handle : DynamicDocWatcherHandle = { saw_old_notes: [], }
  ctrl_dyn.register_computation(dyn_handle)
  assert_eq(
    ctrl_dyn.effective_update_old_record_policy("DocItem"),
    @storage.UpdateOldRecordPolicy::FullSnapshot,
  )
  log.clear()
  let _ = ctrl_dyn.update_fact(
    "DocItem",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("d1")),
    Map([("note", @driver.SqlValue::Text("n7"))]),
  )
  assert_eq(log.select_sqls().length(), 1)
  assert_eq(dyn_handle.saw_old_notes, ["n6"])

  // 6. Scheduler derived property update path: compiled property computation updated via
  //    Scheduler::propagate honors PlanDriven when no hook requires full old_record.
  let metric_ent = @core.Entity::new("SchedMetric", properties=[
    @core.Property::int("raw_val"),
    @core.Property::int(
      "doubled",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Custom(
          @core.CustomComputationSpec::new(name="double_raw", data_deps=[
            @core.DataDepSpec::new(
              "metric",
              @core.DataDepKind::RecordDep(
                record_name="SchedMetric",
                attribute_query=["raw_val"],
                match_exp=None,
              ),
            ),
          ]),
        ),
      ),
    ),
  ])
  let sched_schema = @core.Schema::new(entities=[metric_ent])
  let ctrl_sched = @runtime.Controller::new(sched_schema, drv)
  ctrl_sched.register_custom_computation_factory("double_raw", fn(
    id,
    target,
    _spec,
  ) {
    ({ cid: id, target, } : DoubledPropHandle)
  })
  ctrl_sched.setup()
  let _ = ctrl_sched.create_fact(
    "SchedMetric",
    Map([
      ("id", @driver.SqlValue::Text("m1")),
      ("raw_val", @driver.SqlValue::Int(5L)),
    ]),
  )
  let m1 = ctrl_sched
    .find_one(
      "SchedMetric",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("m1")),
    )
    .unwrap()
  assert_eq(m1.get("doubled"), Some(@driver.SqlValue::Int(10L)))
  let _ = ctrl_sched.update_fact(
    "SchedMetric",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("m1")),
    Map([("raw_val", @driver.SqlValue::Int(12L))]),
  )
  let m1_after = ctrl_sched
    .find_one(
      "SchedMetric",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("m1")),
    )
    .unwrap()
  assert_eq(m1_after.get("doubled"), Some(@driver.SqlValue::Int(24L)))
}

///|
priv struct DoubledPropHandle {
  cid : String
  target : @runtime.ComputationTarget
}

///|
impl @runtime.ComputationHandle for DoubledPropHandle with fn id(self) {
  self.cid
}

///|
impl @runtime.ComputationHandle for DoubledPropHandle with fn target(self) {
  self.target
}

///|
impl @runtime.ComputationHandle for DoubledPropHandle with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for DoubledPropHandle with fn data_dep_sources(
  _self,
) {
  ["entity:SchedMetric"]
}

///|
impl @runtime.ComputationHandle for DoubledPropHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for DoubledPropHandle with fn plan_incremental(
  _self,
  ev,
) {
  if ev.record_name == "SchedMetric" && ev.changed_keys.contains("raw_val") {
    @runtime.IncrementalPlan::Incremental(["SchedMetric"], false)
  } else {
    @runtime.IncrementalPlan::Skip("unchanged")
  }
}

///|
impl @runtime.ComputationHandle for DoubledPropHandle with fn resolve_target_ids(
  _self,
  _ctx,
  ev,
) {
  [ev.record_id]
}

///|
impl @runtime.ComputationHandle for DoubledPropHandle with fn compute_full(
  _self,
  ctx,
  hid,
) {
  match hid {
    None => @runtime.ComputationOutput::Skip
    Some(id) =>
      match
        ctx.find_one(
          "SchedMetric",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(id)),
        ) {
        Some(r) =>
          match r.get("raw_val") {
            Some(@driver.SqlValue::Int(n)) =>
              @runtime.ComputationOutput::Value(@driver.SqlValue::Int(n * 2L))
            _ => @runtime.ComputationOutput::Skip
          }
        None => @runtime.ComputationOutput::Skip
      }
  }
}

///|
impl @runtime.ComputationHandle for DoubledPropHandle with fn compute_incremental(
  _self,
  _ctx,
  ev,
  _hid,
  _last,
) {
  match ev.record {
    Some(r) =>
      match r.get("raw_val") {
        Some(@driver.SqlValue::Int(n)) =>
          @runtime.ComputationOutput::Value(@driver.SqlValue::Int(n * 2L))
        _ => @runtime.ComputationOutput::Skip
      }
    None => @runtime.ComputationOutput::Skip
  }
}

///|
impl @runtime.ComputationHandle for DoubledPropHandle with fn apply_event(
  _self,
  _ctx,
  _ev,
  _hid,
  _last,
) {
  @runtime.ComputationOutput::Skip
}

///|
async test "[C02-01 Runtime] Controller UpdateOldRecordPolicy, RuntimeHook::requires_full_old_record, and dynamic fallback on SQLite & PostgreSQL" {
  let sqlite = @driver.SqliteDriver::open_memory()
  let sqlite_drv : &@driver.DatabaseDriver = sqlite
  run_runtime_update_policy_pushdown_suite(sqlite_drv)
  sqlite_drv.close()

  let _ : Unit = @driver.with_isolated_pg_db("v2_rt_upd_pol", async fn(pg) {
    run_runtime_update_policy_pushdown_suite(pg)
  })
}

///|
priv enum RtPolicyOracleFault {
  NoFault
  IgnoreDefaultHookFullOldRecord
  DegradeCleanControllerToPreSelect
}

///|
async fn run_rt_policy_oracle_with_fault(fault : RtPolicyOracleFault) -> Unit {
  let sqlite = @driver.SqliteDriver::open_memory()
  let sqlite_drv : &@driver.DatabaseDriver = sqlite
  let (spy_drv, log) = RtSqlSpyDriver::wrap(sqlite_drv)
  let drv : &@driver.DatabaseDriver = spy_drv

  let ent = @core.Entity::new("RtQualDoc", properties=[
    @core.Property::string("note"),
  ])
  let schema = @core.Schema::new(entities=[ent])
  let ctrl = @runtime.Controller::new(schema, drv)
  ctrl.setup()
  let _ = ctrl.create_fact(
    "RtQualDoc",
    Map([
      ("id", @driver.SqlValue::Text("d1")),
      ("note", @driver.SqlValue::Text("v0")),
    ]),
  )

  log.clear()
  match fault {
    RtPolicyOracleFault::DegradeCleanControllerToPreSelect => {
      let _ = ctrl.find_one(
        "RtQualDoc",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("d1")),
      )
    }
    _ => ()
  }
  let _ = ctrl.update_fact(
    "RtQualDoc",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("d1")),
    Map([("note", @driver.SqlValue::Text("v1"))]),
  )
  if log.select_sqls().length() != 0 {
    sqlite_drv.close()
    fail("RtPolicy oracle failed: clean controller executed pre-SELECT")
  }

  let default_hook : DefaultFullOldHook = { captured_old_present: [], }
  match fault {
    RtPolicyOracleFault::IgnoreDefaultHookFullOldRecord => ()
    _ => ctrl.register_hook(default_hook)
  }
  let _ = ctrl.update_fact(
    "RtQualDoc",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("d1")),
    Map([("note", @driver.SqlValue::Text("v2"))]),
  )
  let got_full_old = default_hook.captured_old_present.length() == 1 &&
    default_hook.captured_old_present[0]
  sqlite_drv.close()
  if !got_full_old {
    fail(
      "RtPolicy oracle failed: default RuntimeHook did not receive old_record",
    )
  }
}

///|
async test "[C02-01 Runtime Qualification] Bad-truth sensitivity self-check for runtime UpdateOldRecordPolicy oracle" {
  run_rt_policy_oracle_with_fault(RtPolicyOracleFault::NoFault)

  for
    f in [
      RtPolicyOracleFault::IgnoreDefaultHookFullOldRecord,
      RtPolicyOracleFault::DegradeCleanControllerToPreSelect,
    ] {
    let mut caught = false
    run_rt_policy_oracle_with_fault(f) catch {
      _ => caught = true
    }
    assert_true(caught)
  }
}
