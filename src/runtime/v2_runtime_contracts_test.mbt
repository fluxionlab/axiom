///|
/// Axiom v2 Runtime Spine Contract Suite:
/// - `ActionKind::Get` data queries, `DataPolicy` monotonic tightening, `@secret` redaction,
///   transaction-free `ExecutionMode::ReadOnlyQuery` (zero `_InteractionEvent_` writes, zero
///   SQL transactions, zero scheduler/retention hooks), `TransactionalRead`, and automatic
///   promotion to `TransactionalWrite` via external `ComputationBinding` or `TransactionalAudit`.
/// - `BusinessTransactionScope::dispatch` compatibility with `ReadOnlyQuery` (reusing outer
///   `ReadExecutor::Tx`, read-your-own-writes, SAVEPOINT safety on SQLite & PostgreSQL).
/// - `Controller::register_action` strict rejection of `ActionKind::Get`.
/// - `Controller::dispatch_event_source` (custom event entities, `_InteractionEvent_`,
///   idempotency, `Ephemeral` skip, Pass 6 static isolation, downstream propagation).
/// - Pass 6 static transaction isolation direct execution (`ReadCommitted` vs `Serializable`,
///   explicit caller override vs omitted override, real PostgreSQL `SHOW transaction_isolation`).
/// - `RuntimeError::ConcurrencyConflict` (`StateCasMismatch | VersionConflict | FenceLost`)
///   distinct from `AdmissionDenied` / `ActionFailed` / `RetryableWriteConflict`.
/// - Two-phase non-reentrant transactional `RuntimeHook` (`after_propagation_before_finalize` +
///   `before_commit`), `on_schedule_timer` via `ComputationContext::schedule_timer`, legacy
/// 4-method `RuntimeHook` compatibility, and `PiiErasureHook` (non-reentrant two-phase hook contract).

///|
fn v2_err_str(err : @runtime.RuntimeError) -> String {
  let e : Error = err
  e.to_string()
}

///|
/// Spy driver wrapping any `&@driver.DatabaseDriver` to count top-level queries, writes,
/// and transaction openings/isolation levels for exact zero-transaction / static-isolation proofs.
priv struct V2SpyDriver {
  inner : &@driver.DatabaseDriver
  mut begin_tx_count : Int32
  mut commit_count : Int32
  mut rollback_count : Int32
  mut query_count : Int32
  mut execute_count : Int32
  tx_isolations : Array[@driver.IsolationLevel]
}

///|
fn V2SpyDriver::new(inner : &@driver.DatabaseDriver) -> V2SpyDriver {
  {
    inner,
    begin_tx_count: 0,
    commit_count: 0,
    rollback_count: 0,
    query_count: 0,
    execute_count: 0,
    tx_isolations: [],
  }
}

///|
fn V2SpyDriver::reset_counts(self : V2SpyDriver) -> Unit {
  self.begin_tx_count = 0
  self.commit_count = 0
  self.rollback_count = 0
  self.query_count = 0
  self.execute_count = 0
  self.tx_isolations.clear()
}

///|
impl @driver.DatabaseDriver for V2SpyDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for V2SpyDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for V2SpyDriver with fn query(self, sql, params) {
  self.query_count = self.query_count + 1
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for V2SpyDriver with fn execute(self, sql, params) {
  self.execute_count = self.execute_count + 1
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for V2SpyDriver with fn begin_transaction(self, iso) {
  self.begin_tx_count = self.begin_tx_count + 1
  self.tx_isolations.push(iso)
  self.inner.begin_transaction(iso)
}

///|
impl @driver.DatabaseDriver for V2SpyDriver with fn commit(self, tx) {
  self.commit_count = self.commit_count + 1
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for V2SpyDriver with fn rollback(self, tx) {
  self.rollback_count = self.rollback_count + 1
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for V2SpyDriver with fn close(self) {
  self.inner.close()
}

///|
/// Minimal real `Count` handle for `src/runtime` tests (counts rows of `record_name`
/// optionally filtered by `interaction_name == filter_interaction`).
priv struct V2EventCountHandle {
  cid : String
  target_val : @runtime.ComputationTarget
  record_name : String
  filter_interaction : String?
  mut wakeup_count : Int32
}

///|
impl @runtime.ComputationHandle for V2EventCountHandle with fn id(self) {
  self.cid
}

///|
impl @runtime.ComputationHandle for V2EventCountHandle with fn target(self) {
  self.target_val
}

///|
impl @runtime.ComputationHandle for V2EventCountHandle with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for V2EventCountHandle with fn data_dep_sources(
  self,
) {
  [self.record_name]
}

///|
impl @runtime.ComputationHandle for V2EventCountHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for V2EventCountHandle with fn interactions_heard(
  self,
  _event_entity,
) {
  self.filter_interaction.map(name => [name])
}

///|
impl @runtime.ComputationHandle for V2EventCountHandle with fn plan_incremental(
  self,
  ev,
) {
  self.wakeup_count = self.wakeup_count + 1
  if ev.record_name != self.record_name {
    return @runtime.IncrementalPlan::Skip("unrelated")
  }
  @runtime.IncrementalPlan::FullRecompute("recount")
}

///|
impl @runtime.ComputationHandle for V2EventCountHandle with fn resolve_target_ids(
  _self,
  _ctx,
  _ev,
) {
  []
}

///|
impl @runtime.ComputationHandle for V2EventCountHandle with fn compute_full(
  self,
  ctx,
  _host_id,
) {
  let match_exp = match self.filter_interaction {
    Some(iname) =>
      @storage.MatchExp::Eq("interaction_name", @driver.SqlValue::Text(iname))
    None => @storage.MatchExp::All
  }
  let rows = ctx.find_records(self.record_name, match_exp~)
  @runtime.ComputationOutput::Value(
    @driver.SqlValue::Int(rows.length().to_int64()),
  )
}

///|
impl @runtime.ComputationHandle for V2EventCountHandle with fn compute_incremental(
  self,
  ctx,
  _ev,
  host_id,
  _last,
) {
  @runtime.ComputationHandle::compute_full(self, ctx, host_id)
}

///|
impl @runtime.ComputationHandle for V2EventCountHandle with fn apply_event(
  _self,
  _ctx,
  _ev,
  _host_id,
  _cur,
) {
  @runtime.ComputationOutput::Skip
}

///|
fn register_v2_test_count_factory(ctrl : @runtime.Controller) -> Unit {
  ctrl.register_computation_factory("Count", fn(
    id,
    target,
    spec,
  ) raise @runtime.RuntimeError {
    match spec {
      @core.ComputationSpec::Count(cs) => {
        let filter_interaction = match
          @core.extract_constrained_interaction_names(cs.match_exp) {
          Some(names) if names.length() == 1 => Some(names[0])
          _ => None
        }
        let h : V2EventCountHandle = {
          cid: id,
          target_val: target,
          record_name: cs.record_name,
          filter_interaction,
          wakeup_count: 0,
        }
        (h : &@runtime.ComputationHandle)
      }
      _ =>
        raise @runtime.RuntimeError::Unsupported(
          "expected CountSpec in factory",
        )
    }
  })
}

///|
/// Spy hook implementing all two-phase methods (`after_propagation_before_finalize`,
/// `before_commit`, `on_schedule_timer`, `after_commit`) to verify two-phase hook non-reentrancy.
priv struct V2TwoPhaseSpyHook {
  mut phase1_calls : Int32
  mut phase2_calls : Int32
  mut after_commit_calls : Int32
  timeline : Array[String]
  scheduled_timers : Array[@runtime.TimerScheduleRequest]
  mut before_commit_events : Array[@storage.RecordMutationEvent]
  advance_job_fence : Bool
}

///|
fn V2TwoPhaseSpyHook::new(
  advance_job_fence~ : Bool = true,
) -> V2TwoPhaseSpyHook {
  {
    phase1_calls: 0,
    phase2_calls: 0,
    after_commit_calls: 0,
    timeline: [],
    scheduled_timers: [],
    before_commit_events: [],
    advance_job_fence,
  }
}

///|
impl @runtime.RuntimeHook for V2TwoPhaseSpyHook with fn on_setup(
  _self,
  _storage,
  _driver,
) {
  ()
}

///|
impl @runtime.RuntimeHook for V2TwoPhaseSpyHook with fn after_propagation_before_finalize(
  self,
  ctx,
  events,
) {
  self.phase1_calls = self.phase1_calls + 1
  self.timeline.push("phase1")
  if !self.advance_job_fence {
    return []
  }
  let emitted : Array[@storage.RecordMutationEvent] = []
  for ev in events {
    if ev.record_name == "Job" && ev.kind == @core.MutationEventKind::Create {
      let _ = ctx.advance_external_process_fence(
        @kernel.Cap::mint(),
        "spy_job_process",
        ev.record_id,
        1L,
        emitted,
      )
    }
  }
  emitted
}

///|
impl @runtime.RuntimeHook for V2TwoPhaseSpyHook with fn before_commit(
  self,
  _tx,
  events,
) {
  self.phase2_calls = self.phase2_calls + 1
  self.timeline.push("phase2")
  self.before_commit_events = events.copy()
}

///|
impl @runtime.RuntimeHook for V2TwoPhaseSpyHook with fn after_commit(
  self,
  _op_id,
  _events,
) {
  self.after_commit_calls = self.after_commit_calls + 1
  self.timeline.push("after_commit")
}

///|
impl @runtime.RuntimeHook for V2TwoPhaseSpyHook with fn on_async_scheduled(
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
impl @runtime.RuntimeHook for V2TwoPhaseSpyHook with fn keeps_timers(_self) {
  true
}

///|
impl @runtime.RuntimeHook for V2TwoPhaseSpyHook with fn on_schedule_timer(
  self,
  _tx,
  _ctx,
  request,
) {
  self.timeline.push("timer")
  self.scheduled_timers.push(request)
}

///|
/// Legacy 4-method `RuntimeHook` proving zero breakage for implementations that omit
/// `after_propagation_before_finalize` and `on_schedule_timer` (`= _` defaults).
priv struct V2LegacyFourMethodHook {
  mut commits : Int32
}

///|
impl @runtime.RuntimeHook for V2LegacyFourMethodHook with fn on_setup(
  _self,
  _storage,
  _driver,
) {
  ()
}

///|
impl @runtime.RuntimeHook for V2LegacyFourMethodHook with fn before_commit(
  self,
  _tx,
  _events,
) {
  self.commits = self.commits + 1
}

///|
impl @runtime.RuntimeHook for V2LegacyFourMethodHook with fn after_commit(
  _self,
  _op_id,
  _events,
) {
  ()
}

///|
impl @runtime.RuntimeHook for V2LegacyFourMethodHook with fn on_async_scheduled(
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
/// Downstream computation subscribing to `Job` updates: tracks max `attempt_fence` in a
/// global dictionary and schedules a timeout timer via `ctx.schedule_timer` when fence > 0.
priv struct V2JobFenceTrackerHandle {
  mut apply_count : Int32
  mut create_count : Int32
  mut update_count : Int32
}

///|
impl @runtime.ComputationHandle for V2JobFenceTrackerHandle with fn id(_self) {
  "global:latest_job_fence"
}

///|
impl @runtime.ComputationHandle for V2JobFenceTrackerHandle with fn target(
  _self,
) {
  @runtime.ComputationTarget::Global("latest_job_fence")
}

///|
impl @runtime.ComputationHandle for V2JobFenceTrackerHandle with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for V2JobFenceTrackerHandle with fn data_dep_sources(
  _self,
) {
  ["Job"]
}

///|
impl @runtime.ComputationHandle for V2JobFenceTrackerHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for V2JobFenceTrackerHandle with fn plan_incremental(
  _self,
  ev,
) {
  if ev.record_name == "Job" {
    @runtime.IncrementalPlan::Incremental(["Job"], true)
  } else {
    @runtime.IncrementalPlan::Skip("not Job")
  }
}

///|
impl @runtime.ComputationHandle for V2JobFenceTrackerHandle with fn resolve_target_ids(
  _self,
  _ctx,
  _ev,
) {
  []
}

///|
impl @runtime.ComputationHandle for V2JobFenceTrackerHandle with fn compute_full(
  _self,
  _ctx,
  _host_id,
) {
  @runtime.ComputationOutput::Value(@driver.SqlValue::Int(0L))
}

///|
impl @runtime.ComputationHandle for V2JobFenceTrackerHandle with fn compute_incremental(
  self,
  ctx,
  ev,
  _host_id,
  _last,
) {
  self.apply_count = self.apply_count + 1
  if ev.kind == @core.MutationEventKind::Create {
    self.create_count = self.create_count + 1
  } else if ev.kind == @core.MutationEventKind::Update {
    self.update_count = self.update_count + 1
  }
  let fence = match ev.record {
    Some(rec) =>
      match rec.get("attempt_fence") {
        Some(@driver.SqlValue::Int(v)) => v
        _ => 0L
      }
    None => 0L
  }
  if fence > 0L {
    ctx.schedule_timer(
      host_id=None,
      due_at_ms=ctx.now_ms + 30000L,
      name=Some("job_timeout:" + ev.record_id),
      generation_fence=fence,
      payload_json=Some("{\"kind\":\"timeout\"}"),
    )
  }
  @runtime.ComputationOutput::Value(@driver.SqlValue::Int(fence))
}

///|
impl @runtime.ComputationHandle for V2JobFenceTrackerHandle with fn apply_event(
  _self,
  _ctx,
  _ev,
  _host_id,
  _cur,
) {
  @runtime.ComputationOutput::Skip
}

///|
/// Spy `PiiErasureHook` recording subject erasure invocations inside an active transaction.
priv struct V2SpyPiiHook {
  erased_per_call : Int32
  calls : Array[(String, String, @runtime.PiiErasureMode)]
}

///|
impl @runtime.PiiErasureHook for V2SpyPiiHook with fn on_erase_subject(
  self,
  _tx,
  subject_kind,
  subject_id,
  mode,
) {
  self.calls.push((subject_kind, subject_id, mode))
  self.erased_per_call
}

///|
fn build_v2_doc_schema(
  subscribe_get~ : Bool = false,
  audited_get~ : Bool = false,
  with_lock_get~ : Bool = false,
) -> @core.Schema raise {
  let doc = @core.Entity::new("Doc", properties=[
    @core.Property::new(
      "title",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    @core.Property::new(
      "status",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    @core.Property::new(
      "author",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    @core.Property::new(
      "rank",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
    ),
    @core.Property::new(
      "secret_token",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      sensitivity=@core.FieldSensitivity::Secret,
    ),
    @core.Property::new(
      "internal_note",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
  ])
  let event_entity = @core.Entity::new(@core.interaction_event_entity_name, properties=[
    @core.Property::new(
      "interaction_name",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    @core.Property::new(
      "user_id",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    @core.Property::new(
      "payload_json",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    @core.Property::new(
      "created_at",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
    ),
  ])
  let create_doc = @core.Interaction::public(
    name="CreateDoc",
    action=@core.Action::new("createDoc", kind=@core.ActionKind::Create),
    data=Some(@core.Data::new("Doc")),
  )
  let get_persistence = if audited_get {
    @core.EventPersistence::TransactionalAudit(
      capture_result_ids=true,
      retention_ttl_ms=None,
    )
  } else {
    @core.EventPersistence::Auto
  }
  let get_docs = @core.Interaction::new(
    name="GetDocs",
    action=@core.Action::new("getDocs", kind=@core.ActionKind::Get),
    data=Some(
      @core.Data::new(
        "Doc",
        policy=Some(
          @core.DataPolicy::new(
            match_exp=Some(
              @core.BoolExp::atom(
                "status",
                @core.MatchOp::eq(Json::string("published")),
              ),
            ),
            attribute_query=["id", "title", "author", "rank", "secret_token"],
            modifier=Some(
              Json::object(
                Map([
                  ("limit", Json::number(2.0)),
                  (
                    "orderBy",
                    Json::array([
                      Json::object(
                        Map([
                          ("property", Json::string("rank")),
                          ("direction", Json::string("asc")),
                        ]),
                      ),
                    ]),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
    ),
    visibility=@core.InteractionVisibility::Protected,
    persistence=get_persistence,
  )
  let interactions : Array[@core.Interaction] = [create_doc, get_docs]
  if with_lock_get {
    interactions.push(
      @core.Interaction::public(
        name="GetDocLocked",
        action=@core.Action::new("getDocLocked", kind=@core.ActionKind::Get),
        data=Some(@core.Data::new("Doc")),
        admission_snapshot=Some(
          @core.AdmissionSnapshot::new([
            @core.AdmissionLockMode::RecordLock(
              record_name="Doc",
              id_path="payload.doc_id",
              attribute_query=["id", "title"],
            ),
          ]),
        ),
        conditions=Some(
          @core.Conditions::single(
            @core.Condition::new(
              "check_locked_doc",
              handler_name=Some("check_locked_doc"),
            ),
          ),
        ),
      ),
    )
  }
  let dicts : Array[@core.RealDictionary] = []
  let bindings : Array[@core.ComputationBinding] = []
  if subscribe_get {
    dicts.push(
      @core.RealDictionary::new("doc_get_reads", @core.ScalarType::Int),
    )
    bindings.push(
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Global("doc_get_reads"),
        spec=@core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name=@core.interaction_event_entity_name,
            match_exp=Some(
              @core.BoolExp::atom(
                "interaction_name",
                @core.MatchOp::eq(Json::string("GetDocs")),
              ),
            ),
          ),
        ),
      ),
    )
  }
  let base_mod = @core.SchemaModule::new(
    "docs_base",
    entities=[doc, event_entity],
    interactions~,
  )
  let policy_mod = @core.SchemaModule::new("docs_policy", policy_bindings=[
    @core.PolicyBinding::new(
      interaction_name="GetDocs",
      conditions=@core.Conditions::single(
        @core.Condition::new("allow_reader", handler_name=Some("allow_reader")),
      ),
    ),
  ])
  let modules : Array[@core.SchemaModule] = [base_mod, policy_mod]
  if subscribe_get {
    modules.push(
      @core.SchemaModule::new(
        "docs_analytics",
        dictionaries=dicts,
        computation_bindings=bindings,
      ),
    )
  }
  @core.Schema::compile(modules)
}

///|
async test "ActionKind::Get zero-write ReadOnlyQuery, DataPolicy tightening, @secret redaction, register_action guard, and subscription/audit promotion" {
  // Part A: Unsubscribed ActionKind::Get + Auto -> transaction-free ReadOnlyQuery
  let raw_driver = @driver.SqliteDriver::open_memory()
  let spy_driver = V2SpyDriver::new(raw_driver)
  let schema = build_v2_doc_schema(subscribe_get=false, with_lock_get=true)

  // Verify compiler inferred ReadOnlyQuery & TransactionalRead
  assert_eq(
    schema
    .plan()
    .find_interaction_plan("GetDocs")
    .map(fn(p) { p.execution_mode }),
    Some(@core.ExecutionMode::ReadOnlyQuery),
  )
  assert_eq(
    schema
    .plan()
    .find_interaction_plan("GetDocLocked")
    .map(fn(p) { p.execution_mode }),
    Some(@core.ExecutionMode::TransactionalRead),
  )

  let ctrl = @runtime.Controller::new(
    schema,
    spy_driver,
    clock=@runtime.ManualClock::new(initial_ms=1000L),
    config=@runtime.ControllerConfig::new(run_retention_after_dispatch=true),
  )
  let hook = V2TwoPhaseSpyHook::new(advance_job_fence=false)
  ctrl.register_hook(hook)

  // Negative test: Controller::register_action MUST reject ActionKind::Get with Unsupported
  let mut rejected_get_action = false
  ctrl.register_action("GetDocs", fn(_wctx, _ictx) { () }) catch {
    @runtime.RuntimeError::Unsupported(_) => rejected_get_action = true
    other =>
      fail("expected RuntimeError::Unsupported, got: " + v2_err_str(other))
  }
  assert_true(rejected_get_action)

  // Register policy condition (runs via ReadExecutor::Driver during ReadOnlyQuery!)
  let allow_read : Ref[Bool] = { val: true, }
  ctrl.register_condition("allow_reader", async fn(cctx) {
    // Verify ConditionCheckContext can query storage even without an active SQL transaction
    let _ = cctx.find_records("Doc")
    allow_read.val
  })
  let saw_locked_doc : Ref[Bool] = { val: false, }
  ctrl.register_condition("check_locked_doc", fn(cctx) {
    match cctx.interaction_ctx.payload.get("doc_id") {
      Some(@driver.SqlValue::Text(did)) => {
        saw_locked_doc.val = cctx.get_locked_record("Doc", did) is Some(_)
        saw_locked_doc.val
      }
      _ => false
    }
  })

  ctrl.register_action("CreateDoc", async fn(wctx, ictx) {
    let _ = wctx.create_fact("Doc", ictx.payload.to_map())
  })
  ctrl.setup()

  // Seed 4 docs (3 published, 1 draft) with @secret and internal_note fields
  let d1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Doc",
      Map([
        ("title", @driver.SqlValue::Text("Alpha")),
        ("status", @driver.SqlValue::Text("published")),
        ("author", @driver.SqlValue::Text("alice")),
        ("rank", @driver.SqlValue::Int(1L)),
        ("secret_token", @driver.SqlValue::Text("sk_secret_1")),
        ("internal_note", @driver.SqlValue::Text("private_1")),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Doc",
      Map([
        ("title", @driver.SqlValue::Text("Beta")),
        ("status", @driver.SqlValue::Text("published")),
        ("author", @driver.SqlValue::Text("bob")),
        ("rank", @driver.SqlValue::Int(2L)),
        ("secret_token", @driver.SqlValue::Text("sk_secret_2")),
        ("internal_note", @driver.SqlValue::Text("private_2")),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Doc",
      Map([
        ("title", @driver.SqlValue::Text("Gamma")),
        ("status", @driver.SqlValue::Text("published")),
        ("author", @driver.SqlValue::Text("alice")),
        ("rank", @driver.SqlValue::Int(3L)),
        ("secret_token", @driver.SqlValue::Text("sk_secret_3")),
        ("internal_note", @driver.SqlValue::Text("private_3")),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Doc",
      Map([
        ("title", @driver.SqlValue::Text("DraftSecret")),
        ("status", @driver.SqlValue::Text("draft")),
        ("author", @driver.SqlValue::Text("alice")),
        ("rank", @driver.SqlValue::Int(0L)),
        ("secret_token", @driver.SqlValue::Text("sk_secret_draft")),
        ("internal_note", @driver.SqlValue::Text("private_draft")),
      ]),
    )

  // Reset spy counters right before ReadOnlyQuery dispatch
  spy_driver.reset_counts()
  let prev_phase1 = hook.phase1_calls
  let prev_phase2 = hook.phase2_calls

  // 1. Default ReadOnlyQuery GetDocs: policy caps limit=2, orders rank ASC, filters status="published",
  //    excludes internal_note (DataPolicy.attribute_query), and redacts @secret secret_token!
  let res = ctrl.dispatch(
    "GetDocs",
    @runtime.InteractionContext::new(user_id=Some("reader_1")),
    options=@runtime.DispatchOptions::new(
      query=Some(
        @runtime.GetQueryOptions::new(
          modifier=Some(@storage.Modifier::new(limit=Some(100))),
        ),
      ),
    ),
  )
  assert_true(res.read_only)
  assert_eq(res.event_id, "")
  assert_eq(res.mutations.length(), 0)
  assert_eq(res.entity_retention, None)
  assert_eq(spy_driver.begin_tx_count, 0)
  assert_eq(spy_driver.execute_count, 0)
  assert_eq(hook.phase1_calls, prev_phase1)
  assert_eq(hook.phase2_calls, prev_phase2)
  assert_eq(res.data.length(), 2)
  assert_eq(res.data[0].get("title"), Some(@driver.SqlValue::Text("Alpha")))
  assert_eq(res.data[1].get("title"), Some(@driver.SqlValue::Text("Beta")))
  assert_eq(res.data[0].get("internal_note"), None)
  assert_eq(res.data[0].get("secret_token"), None)

  // Verify _InteractionEvent_ has strictly 0 rows!
  let ev_rows = ctrl.find_records(@core.interaction_event_entity_name)
  assert_eq(ev_rows.length(), 0)

  // 2. Caller filter monotonically tightens (cannot bypass policy status="published")
  let draft_attempt = ctrl.dispatch(
    "GetDocs",
    @runtime.InteractionContext::new(),
    options=@runtime.DispatchOptions::new(
      query=Some(
        @runtime.GetQueryOptions::new(
          match_exp=Some(
            @storage.MatchExp::Eq("status", @driver.SqlValue::Text("draft")),
          ),
        ),
      ),
    ),
  )
  assert_true(draft_attempt.read_only)
  assert_eq(draft_attempt.data.length(), 0)

  // 3. Caller projection narrows via intersection (cannot escalate to internal_note)
  let narrowed = ctrl.dispatch(
    "GetDocs",
    @runtime.InteractionContext::new(),
    options=@runtime.DispatchOptions::new(
      query=Some(
        @runtime.GetQueryOptions::new(
          match_exp=Some(
            @storage.MatchExp::Eq("author", @driver.SqlValue::Text("alice")),
          ),
          attribute_query=Some(
            @storage.AttributeQuery::Fields(["title", "internal_note"]),
          ),
        ),
      ),
    ),
  )
  assert_eq(narrowed.data.length(), 2)
  assert_eq(
    narrowed.data[0].get("title"),
    Some(@driver.SqlValue::Text("Alpha")),
  )
  assert_eq(
    narrowed.data[1].get("title"),
    Some(@driver.SqlValue::Text("Gamma")),
  )
  assert_eq(narrowed.data[0].get("internal_note"), None)
  assert_eq(narrowed.data[0].get("author"), None)

  // 4. Caller requesting ONLY forbidden column fails closed with AdmissionDenied
  let mut denied_escalation = false
  try {
    let _ = ctrl.dispatch(
      "GetDocs",
      @runtime.InteractionContext::new(),
      options=@runtime.DispatchOptions::new(
        query=Some(
          @runtime.GetQueryOptions::new(
            attribute_query=Some(
              @storage.AttributeQuery::Fields(["internal_note"]),
            ),
          ),
        ),
      ),
    )
  } catch {
    @runtime.RuntimeError::AdmissionDenied(
      condition="DataPolicy.attribute_query",
      ..
    ) => denied_escalation = true
    other =>
      fail(
        "expected AdmissionDenied for disallowed projection, got: " +
        v2_err_str(other),
      )
  }
  assert_true(denied_escalation)

  // 5. External PolicyBinding denial on ReadOnlyQuery (still zero transactions!)
  spy_driver.reset_counts()
  allow_read.val = false
  let mut denied_by_policy = false
  try {
    let _ = ctrl.dispatch("GetDocs", @runtime.InteractionContext::new())
  } catch {
    @runtime.RuntimeError::AdmissionDenied(condition="allow_reader", ..) =>
      denied_by_policy = true
    other =>
      fail("expected AdmissionDenied(allow_reader), got: " + v2_err_str(other))
  }
  assert_true(denied_by_policy)
  assert_eq(spy_driver.begin_tx_count, 0)
  allow_read.val = true

  // 6. TransactionalRead (Get + AdmissionSnapshot lock, no consumers):
  //    opens tx & locks row, returns data, but persists ZERO _InteractionEvent_ rows!
  spy_driver.reset_counts()
  let d1_id = d1.id().unwrap()
  let locked_res = ctrl.dispatch(
    "GetDocLocked",
    @runtime.InteractionContext::new(
      payload=Map([("doc_id", @driver.SqlValue::Text(d1_id))]),
    ),
    options=@runtime.DispatchOptions::new(
      query=Some(
        @runtime.GetQueryOptions::new(
          match_exp=Some(
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(d1_id)),
          ),
        ),
      ),
    ),
  )
  assert_true(saw_locked_doc.val)
  assert_false(locked_res.read_only)
  assert_eq(spy_driver.begin_tx_count, 1)
  assert_eq(locked_res.event_id, "")
  assert_eq(locked_res.data.length(), 1)
  assert_eq(
    locked_res.data[0].get("title"),
    Some(@driver.SqlValue::Text("Alpha")),
  )
  assert_eq(ctrl.find_records(@core.interaction_event_entity_name).length(), 0)

  // Part B: Same GetDocs interaction + external ComputationBinding -> auto-promotes to TransactionalWrite!
  let raw_sub = @driver.SqliteDriver::open_memory()
  let spy_sub = V2SpyDriver::new(raw_sub)
  let sub_schema = build_v2_doc_schema(subscribe_get=true)
  assert_eq(
    sub_schema
    .plan()
    .find_interaction_plan("GetDocs")
    .map(fn(p) { p.execution_mode }),
    Some(@core.ExecutionMode::TransactionalWrite),
  )
  let sub_ctrl = @runtime.Controller::new(
    sub_schema,
    spy_sub,
    clock=@runtime.ManualClock::new(initial_ms=2000L),
  )
  register_v2_test_count_factory(sub_ctrl)
  sub_ctrl.register_condition("allow_reader", fn(_cctx) { true })
  sub_ctrl.setup()
  let _ = sub_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Doc",
      Map([
        ("title", @driver.SqlValue::Text("PromotedDoc")),
        ("status", @driver.SqlValue::Text("published")),
        ("author", @driver.SqlValue::Text("carol")),
        ("rank", @driver.SqlValue::Int(1L)),
        ("secret_token", @driver.SqlValue::Text("sk_hidden")),
        ("internal_note", @driver.SqlValue::Text("note")),
      ]),
    )
  assert_eq(
    sub_ctrl.get_global_value("doc_get_reads"),
    Some(@driver.SqlValue::Int(0L)),
  )
  spy_sub.reset_counts()
  let r1 = sub_ctrl.dispatch("GetDocs", @runtime.InteractionContext::new())
  assert_false(r1.read_only)
  assert_true(r1.event_id.length() > 0)
  assert_eq(spy_sub.begin_tx_count, 1)
  assert_eq(r1.data.length(), 1)
  assert_eq(
    r1.data[0].get("title"),
    Some(@driver.SqlValue::Text("PromotedDoc")),
  )
  assert_eq(r1.data[0].get("secret_token"), None)
  assert_eq(
    sub_ctrl.find_records(@core.interaction_event_entity_name).length(),
    1,
  )
  assert_eq(
    sub_ctrl.get_global_value("doc_get_reads"),
    Some(@driver.SqlValue::Int(1L)),
  )
  let r2 = sub_ctrl.dispatch("GetDocs", @runtime.InteractionContext::new())
  assert_false(r2.read_only)
  assert_eq(
    sub_ctrl.find_records(@core.interaction_event_entity_name).length(),
    2,
  )
  assert_eq(
    sub_ctrl.get_global_value("doc_get_reads"),
    Some(@driver.SqlValue::Int(2L)),
  )

  // Part C: TransactionalAudit on GetDocs -> persists event & returns data even without consumers
  let raw_aud = @driver.SqliteDriver::open_memory()
  let aud_schema = build_v2_doc_schema(subscribe_get=false, audited_get=true)
  assert_eq(
    aud_schema
    .plan()
    .find_interaction_plan("GetDocs")
    .map(fn(p) { p.execution_mode }),
    Some(@core.ExecutionMode::TransactionalWrite),
  )
  let aud_ctrl = @runtime.Controller::new(aud_schema, raw_aud)
  aud_ctrl.register_condition("allow_reader", fn(_cctx) { true })
  aud_ctrl.setup()
  let _ = aud_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Doc",
      Map([
        ("title", @driver.SqlValue::Text("AuditedDoc")),
        ("status", @driver.SqlValue::Text("published")),
        ("author", @driver.SqlValue::Text("dave")),
        ("rank", @driver.SqlValue::Int(1L)),
        ("secret_token", @driver.SqlValue::Text("sk_aud")),
        ("internal_note", @driver.SqlValue::Text("note")),
      ]),
    )
  let aud_res = aud_ctrl.dispatch("GetDocs", @runtime.InteractionContext::new())
  assert_false(aud_res.read_only)
  assert_true(aud_res.event_id.length() > 0)
  assert_eq(aud_res.data.length(), 1)
  assert_eq(
    aud_ctrl.find_records(@core.interaction_event_entity_name).length(),
    1,
  )

  @driver.DatabaseDriver::close(raw_driver)
  @driver.DatabaseDriver::close(raw_sub)
  @driver.DatabaseDriver::close(raw_aud)
}

///|
async test "ReadOnlyQuery Get inside BusinessTransactionScope reuses outer tx (RYOW & SAVEPOINT Continue) on SQLite and PostgreSQL" {
  let run_suite = async fn(driver : &@driver.DatabaseDriver) -> Unit {
    let schema = build_v2_doc_schema(subscribe_get=false)
    let ctrl = @runtime.Controller::new(
      schema,
      driver,
      clock=@runtime.ManualClock::new(initial_ms=5000L),
    )
    let allow_read : Ref[Bool] = { val: true, }
    ctrl.register_condition("allow_reader", fn(_cctx) { allow_read.val })
    ctrl.register_action("CreateDoc", async fn(wctx, ictx) {
      let _ = wctx.create_fact("Doc", ictx.payload.to_map())
    })
    ctrl.setup()

    let bt_res = ctrl.run_in_business_transaction(
      @runtime.BusinessTransactionOptions::new(
        name="bt_ryow_get",
        on_dispatch_error=@runtime.BusinessTransactionOnDispatchError::Continue,
      ),
      async fn(bt) {
        // 1. Write uncommitted doc inside outer business transaction
        let c_res = bt.dispatch(
          "CreateDoc",
          @runtime.InteractionContext::new(
            payload=Map([
              ("title", @driver.SqlValue::Text("UncommittedInBt")),
              ("status", @driver.SqlValue::Text("published")),
              ("author", @driver.SqlValue::Text("bt_user")),
              ("rank", @driver.SqlValue::Int(1L)),
              ("secret_token", @driver.SqlValue::Text("sk_bt")),
              ("internal_note", @driver.SqlValue::Text("internal")),
            ]),
          ),
        )
        assert_eq(c_res.error, None)
        assert_eq(bt.deferred_count(), 1)

        // 2. ReadOnlyQuery GetDocs inside same BT MUST reuse outer tx (sees uncommitted row!)
        //    and MUST NOT write _InteractionEvent_ or add a deferred post-commit item!
        let g_res = bt.dispatch("GetDocs", @runtime.InteractionContext::new())
        assert_eq(g_res.error, None)
        assert_true(g_res.read_only)
        assert_eq(g_res.event_id, "")
        assert_eq(g_res.data.length(), 1)
        assert_eq(
          g_res.data[0].get("title"),
          Some(@driver.SqlValue::Text("UncommittedInBt")),
        )
        assert_eq(g_res.data[0].get("secret_token"), None)
        assert_eq(bt.deferred_count(), 1)

        // 3. Failed GetDocs under Continue mode rolls back SAVEPOINT cleanly (PG 25P02-safe)
        allow_read.val = false
        let denied_res = bt.dispatch(
          "GetDocs",
          @runtime.InteractionContext::new(),
        )
        assert_true(
          denied_res.error is Some(@runtime.RuntimeError::AdmissionDenied(..)),
        )
        allow_read.val = true

        // 4. Subsequent GetDocs still succeeds cleanly in the same BT
        let g2 = bt.dispatch("GetDocs", @runtime.InteractionContext::new())
        assert_eq(g2.error, None)
        assert_eq(g2.data.length(), 1)
        "ok"
      },
    )
    assert_eq(bt_res.value, "ok")
    assert_eq(bt_res.dispatch_results.length(), 1)
    assert_eq(bt_res.dispatch_results[0].interaction_name, "CreateDoc")
    // Exactly 1 _InteractionEvent_ row (only from CreateDoc, 0 from GetDocs!)
    assert_eq(
      ctrl.find_records(@core.interaction_event_entity_name).length(),
      1,
    )
  }

  let sqlite = @driver.SqliteDriver::open_memory()
  run_suite(sqlite)
  @driver.DatabaseDriver::close(sqlite)

  @driver.with_isolated_pg_db("v2_m03_1_bt_get", async fn(pg) { run_suite(pg) })
}

///|
async test "Controller::dispatch_event_source supports custom event entities, idempotency replay, Ephemeral skip, and Pass 6 Serializable isolation" {
  let webhook_ev = @core.Entity::new("StripeWebhookEvent", properties=[
    @core.Property::new(
      "external_id",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    @core.Property::new(
      "event_kind",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    @core.Property::new(
      "amount",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
    ),
    @core.Property::new(
      "created_at",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
    ),
  ])
  let ephemeral_ev = @core.Entity::new("TelemetryPing", properties=[
    @core.Property::new(
      "ping_id",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
  ])
  let webhook_count = @core.RealDictionary::new(
    "stripe_webhook_count",
    @core.ScalarType::Int,
  )
  let stripe_es = @core.EventSource::new(
    "StripeWebhook",
    "StripeWebhookEvent",
    idempotency=Some(
      @core.IdempotencySpec::new(
        "payload.external_id",
        scope=@core.IdempotencyScope::EventSourceScope,
      ),
    ),
  )
  let ping_es = @core.EventSource::new(
    "TelemetryPingSource",
    "TelemetryPing",
    persistence=@core.EventPersistence::Ephemeral,
  )
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "webhooks",
      entities=[webhook_ev, ephemeral_ev],
      dictionaries=[webhook_count],
      event_sources=[stripe_es, ping_es],
      computation_bindings=[
        @core.ComputationBinding::new(
          target=@core.BindingTarget::Global("stripe_webhook_count"),
          spec=@core.ComputationSpec::Count(
            @core.CountSpec::new(record_name="StripeWebhookEvent"),
          ),
          requires_serializable=true,
        ),
      ],
    ),
  ])

  let raw_driver = @driver.SqliteDriver::open_memory()
  let spy_driver = V2SpyDriver::new(raw_driver)
  let ctrl = @runtime.Controller::new(
    schema,
    spy_driver,
    clock=@runtime.ManualClock::new(initial_ms=9000L),
  )
  register_v2_test_count_factory(ctrl)
  ctrl.setup()

  // 1. Unknown EventSource -> UnknownInteraction
  let mut saw_unknown = false
  try {
    let _ = ctrl.dispatch_event_source(
      "NonExistentWebhook",
      @runtime.InteractionContext::new(),
    )
  } catch {
    @runtime.RuntimeError::UnknownInteraction("NonExistentWebhook") =>
      saw_unknown = true
    other => fail("expected UnknownInteraction, got: " + v2_err_str(other))
  }
  assert_true(saw_unknown)

  // 2. Dispatch StripeWebhook: persists custom entity, runs Serializable (Pass 6), propagates Count
  spy_driver.reset_counts()
  let ctx1 = @runtime.InteractionContext::new(
    payload=Map([
      ("external_id", @driver.SqlValue::Text("evt_100")),
      ("event_kind", @driver.SqlValue::Text("invoice.paid")),
      ("amount", @driver.SqlValue::Int(4200L)),
      ("ignored_extra_field", @driver.SqlValue::Text("ok")),
    ]),
  )
  let res1 = ctrl.dispatch_event_source("StripeWebhook", ctx1)
  assert_true(res1.event_id.length() > 0)
  assert_eq(res1.outcome, Some(@runtime.DispatchOutcome::Applied))
  assert_eq(res1.isolation, @driver.IsolationLevel::Serializable)
  assert_eq(spy_driver.tx_isolations, [@driver.IsolationLevel::Serializable])
  assert_eq(
    ctrl.get_global_value("stripe_webhook_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  let rows = ctrl.find_records("StripeWebhookEvent")
  assert_eq(rows.length(), 1)
  assert_eq(rows[0].get("external_id"), Some(@driver.SqlValue::Text("evt_100")))
  assert_eq(rows[0].get("amount"), Some(@driver.SqlValue::Int(4200L)))
  assert_eq(rows[0].get("created_at"), Some(@driver.SqlValue::Int(9000L)))

  // 3. Idempotent replay with same external_id
  let res2 = ctrl.dispatch_event_source("StripeWebhook", ctx1)
  assert_eq(res2.outcome, Some(@runtime.DispatchOutcome::Replayed))
  assert_eq(res2.event_id, res1.event_id)
  assert_true(res2.mutations.length() > 0)
  assert_eq(res2.mutations, res1.mutations)
  assert_eq(ctrl.find_records("StripeWebhookEvent").length(), 1)
  assert_eq(
    ctrl.get_global_value("stripe_webhook_count"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // 4. Ephemeral EventSource skips DB write & transaction completely
  spy_driver.reset_counts()
  let ping_res = ctrl.dispatch_event_source(
    "TelemetryPingSource",
    @runtime.InteractionContext::new(
      payload=Map([("ping_id", @driver.SqlValue::Text("p1"))]),
    ),
  )
  assert_eq(ping_res.event_id, "")
  assert_eq(ping_res.mutations.length(), 0)
  assert_eq(spy_driver.begin_tx_count, 0)
  assert_eq(ctrl.find_records("TelemetryPing").length(), 0)

  @driver.DatabaseDriver::close(raw_driver)
}

///|
async test "Pass 6 static transaction isolation direct dispatch (default vs explicit override) on SQLite and real PostgreSQL" {
  let ledger = @core.Entity::new("LedgerEntry", properties=[
    @core.Property::new(
      "amount",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
    ),
  ])
  let note = @core.Entity::new("PlainNote", properties=[
    @core.Property::new(
      "body",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
  ])
  let event_entity = @core.Entity::new(@core.interaction_event_entity_name, properties=[
    @core.Property::new(
      "interaction_name",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    @core.Property::new(
      "user_id",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    @core.Property::new(
      "payload_json",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    @core.Property::new(
      "created_at",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
    ),
  ])
  let critical_total = @core.RealDictionary::new(
    "critical_ledger_count",
    @core.ScalarType::Int,
  )
  let write_critical = @core.Interaction::public(
    name="WriteCritical",
    action=@core.Action::new("writeCritical", kind=@core.ActionKind::Create),
    data=Some(@core.Data::new("LedgerEntry")),
  )
  let write_plain = @core.Interaction::public(
    name="WritePlain",
    action=@core.Action::new("writePlain", kind=@core.ActionKind::Create),
    data=Some(@core.Data::new("PlainNote")),
  )
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "iso_mod",
      entities=[ledger, note, event_entity],
      dictionaries=[critical_total],
      interactions=[write_critical, write_plain],
      computation_bindings=[
        @core.ComputationBinding::new(
          target=@core.BindingTarget::Global("critical_ledger_count"),
          spec=@core.ComputationSpec::Count(
            @core.CountSpec::new(record_name="LedgerEntry"),
          ),
          requires_serializable=true,
        ),
      ],
    ),
  ])
  assert_eq(
    schema
    .plan()
    .find_interaction_plan("WriteCritical")
    .map(fn(p) { p.isolation }),
    Some(@core.ExecutionIsolation::Serializable),
  )
  assert_eq(
    schema.plan().find_interaction_plan("WritePlain").map(fn(p) { p.isolation }),
    Some(@core.ExecutionIsolation::ReadCommitted),
  )

  // SQLite spy verification
  let sqlite = @driver.SqliteDriver::open_memory()
  let spy = V2SpyDriver::new(sqlite)
  let ctrl = @runtime.Controller::new(schema, spy)
  register_v2_test_count_factory(ctrl)
  ctrl.register_action("WriteCritical", async fn(wctx, _ictx) {
    let _ = wctx.create_fact(
      "LedgerEntry",
      Map([("amount", @driver.SqlValue::Int(10L))]),
    )
  })
  ctrl.register_action("WritePlain", async fn(wctx, _ictx) {
    let _ = wctx.create_fact(
      "PlainNote",
      Map([("body", @driver.SqlValue::Text("hi"))]),
    )
  })
  ctrl.setup()

  // 1. Default DispatchOptions -> Pass 6 picks Serializable for WriteCritical on attempt 1
  spy.reset_counts()
  let r_crit = ctrl.dispatch(
    "WriteCritical",
    @runtime.InteractionContext::new(),
  )
  assert_eq(r_crit.isolation, @driver.IsolationLevel::Serializable)
  assert_eq(r_crit.attempts, 1)
  assert_eq(spy.tx_isolations, [@driver.IsolationLevel::Serializable])

  // 2. DispatchOptions::new(max_retries=2) omitting isolation -> STILL uses Pass 6 Serializable!
  spy.reset_counts()
  let r_crit_retry_opts = ctrl.dispatch(
    "WriteCritical",
    @runtime.InteractionContext::new(),
    options=@runtime.DispatchOptions::new(max_retries=2),
  )
  assert_eq(r_crit_retry_opts.isolation, @driver.IsolationLevel::Serializable)
  assert_eq(spy.tx_isolations, [@driver.IsolationLevel::Serializable])

  // 3. Explicit caller override isolation=ReadCommitted takes precedence over Pass 6
  spy.reset_counts()
  let r_override = ctrl.dispatch(
    "WriteCritical",
    @runtime.InteractionContext::new(),
    options=@runtime.DispatchOptions::new(
      isolation=@driver.IsolationLevel::ReadCommitted,
    ),
  )
  assert_eq(r_override.isolation, @driver.IsolationLevel::ReadCommitted)
  assert_eq(spy.tx_isolations, [@driver.IsolationLevel::ReadCommitted])

  // 4. WritePlain -> Pass 6 picks ReadCommitted for the interaction, but its registered
  //    action handler raises dispatch to the schema's strictest binding isolation
  spy.reset_counts()
  let r_plain = ctrl.dispatch("WritePlain", @runtime.InteractionContext::new())
  assert_eq(r_plain.isolation, @driver.IsolationLevel::Serializable)
  assert_eq(spy.tx_isolations, [@driver.IsolationLevel::Serializable])
  @driver.DatabaseDriver::close(sqlite)

  // Real PostgreSQL verification: observe current_isolation() inside action handler
  @driver.with_isolated_pg_db("v2_m03_1_pass6_iso", async fn(pg) {
    let pg_ctrl = @runtime.Controller::new(schema, pg)
    register_v2_test_count_factory(pg_ctrl)
    let observed_iso : Ref[@driver.IsolationLevel?] = { val: None, }
    pg_ctrl.register_action("WriteCritical", async fn(wctx, _ictx) {
      observed_iso.val = Some(wctx.current_isolation())
      let _ = wctx.create_fact(
        "LedgerEntry",
        Map([("amount", @driver.SqlValue::Int(20L))]),
      )
    })
    pg_ctrl.register_action("WritePlain", async fn(wctx, _ictx) {
      observed_iso.val = Some(wctx.current_isolation())
      let _ = wctx.create_fact(
        "PlainNote",
        Map([("body", @driver.SqlValue::Text("pg"))]),
      )
    })
    pg_ctrl.setup()

    let pg_crit = pg_ctrl.dispatch(
      "WriteCritical",
      @runtime.InteractionContext::new(),
    )
    assert_eq(pg_crit.isolation, @driver.IsolationLevel::Serializable)
    assert_eq(observed_iso.val, Some(@driver.IsolationLevel::Serializable))

    let pg_plain = pg_ctrl.dispatch(
      "WritePlain",
      @runtime.InteractionContext::new(),
    )
    assert_eq(pg_plain.isolation, @driver.IsolationLevel::Serializable)
    assert_eq(observed_iso.val, Some(@driver.IsolationLevel::Serializable))
  })
}

///|
async test "RuntimeError::ConcurrencyConflict fine-grained variants survive action, condition, and business transaction with clean rollback" {
  let item = @core.Entity::new("CasItem", properties=[
    @core.Property::new(
      "state",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
  ])
  let event_entity = @core.Entity::new(@core.interaction_event_entity_name, properties=[
    @core.Property::new(
      "interaction_name",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    @core.Property::new(
      "user_id",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    @core.Property::new(
      "payload_json",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    @core.Property::new(
      "created_at",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
    ),
  ])
  let act_inter = @core.Interaction::new(
    name="MutateCasItem",
    action=@core.Action::new("mutateCasItem", kind=@core.ActionKind::Update),
    conditions=Some(
      @core.Conditions::single(
        @core.Condition::new("cas_guard", handler_name=Some("cas_guard")),
      ),
    ),
  )
  let schema = @core.Schema::compile([
    @core.SchemaModule::new("cas_mod", entities=[item, event_entity], interactions=[
      act_inter,
    ]),
  ])
  let driver = @driver.SqliteDriver::open_memory()
  let ctrl = @runtime.Controller::new(schema, driver)
  let mode : Ref[String] = { val: "cas", }
  ctrl.register_condition("cas_guard", fn(_cctx) raise {
    if mode.val == "cond_fence" {
      raise @runtime.RuntimeError::ConcurrencyConflict(
        kind=@runtime.ConcurrencyConflictKind::FenceLost,
        entity="CasItem",
        record_id="item_1",
        detail="stale generation fence in guard",
      )
    }
    true
  })
  ctrl.register_action("MutateCasItem", async fn(wctx, _ictx) {
    // Perform a tentative write that MUST roll back when ConcurrencyConflict is raised
    let _ = wctx.create_fact(
      "CasItem",
      Map([("state", @driver.SqlValue::Text("tentative"))]),
    )
    if mode.val == "cas" {
      raise @runtime.RuntimeError::ConcurrencyConflict(
        kind=@runtime.ConcurrencyConflictKind::StateCasMismatch,
        entity="CasItem",
        record_id="item_1",
        detail="expected state 'draft', actual 'published'",
      )
    } else if mode.val == "version" {
      raise @runtime.RuntimeError::ConcurrencyConflict(
        kind=@runtime.ConcurrencyConflictKind::VersionConflict,
        entity="CasItem",
        record_id="item_1",
        detail="expected version 3, actual 4",
      )
    }
  })
  ctrl.setup()

  // 1. StateCasMismatch from action rolls back tentative write & preserves exact variant
  mode.val = "cas"
  let mut saw_cas = false
  try {
    let _ = ctrl.dispatch("MutateCasItem", @runtime.InteractionContext::new())
  } catch {
    @runtime.RuntimeError::ConcurrencyConflict(
      kind=@runtime.ConcurrencyConflictKind::StateCasMismatch,
      entity="CasItem",
      record_id="item_1",
      ..
    ) => saw_cas = true
    other => fail("expected StateCasMismatch, got: " + v2_err_str(other))
  }
  assert_true(saw_cas)
  assert_eq(ctrl.find_records("CasItem").length(), 0)

  // 2. VersionConflict from action
  mode.val = "version"
  let mut saw_ver = false
  try {
    let _ = ctrl.dispatch("MutateCasItem", @runtime.InteractionContext::new())
  } catch {
    @runtime.RuntimeError::ConcurrencyConflict(
      kind=@runtime.ConcurrencyConflictKind::VersionConflict,
      entity="CasItem",
      record_id="item_1",
      ..
    ) => saw_ver = true
    other => fail("expected VersionConflict, got: " + v2_err_str(other))
  }
  assert_true(saw_ver)

  // 3. FenceLost from condition guard (MUST NOT be downgraded to AdmissionDenied!)
  mode.val = "cond_fence"
  let mut saw_fence = false
  try {
    let _ = ctrl.dispatch("MutateCasItem", @runtime.InteractionContext::new())
  } catch {
    @runtime.RuntimeError::ConcurrencyConflict(
      kind=@runtime.ConcurrencyConflictKind::FenceLost,
      entity="CasItem",
      record_id="item_1",
      ..
    ) => saw_fence = true
    other => fail("expected FenceLost, got: " + v2_err_str(other))
  }
  assert_true(saw_fence)

  // 4. Inside BusinessTransactionScope Continue mode -> captured cleanly on DispatchResult.error
  mode.val = "version"
  let bt_res = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(
      on_dispatch_error=@runtime.BusinessTransactionOnDispatchError::Continue,
    ),
    async fn(bt) {
      let r = bt.dispatch("MutateCasItem", @runtime.InteractionContext::new())
      r.error
    },
  )
  assert_true(
    bt_res.value
    is Some(
      @runtime.RuntimeError::ConcurrencyConflict(
        kind=@runtime.ConcurrencyConflictKind::VersionConflict,
        ..
      ),
    ),
  )
  assert_eq(ctrl.find_records("CasItem").length(), 0)

  @driver.DatabaseDriver::close(driver)
}

///|
async test "two-phase non-reentrant RuntimeHook, after_dispatch & idempotency visibility, on_schedule_timer, legacy hook compat, and PiiErasureHook" {
  let job = @core.Entity::new("Job", properties=[
    @core.Property::new(
      "status",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    @core.Property::new(
      "attempt_fence",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
    ),
  ])
  let event_entity = @core.Entity::new(@core.interaction_event_entity_name, properties=[
    @core.Property::new(
      "interaction_name",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    @core.Property::new(
      "user_id",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    @core.Property::new(
      "payload_json",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    @core.Property::new(
      "created_at",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
    ),
  ])
  let latest_fence_dict = @core.RealDictionary::new(
    "latest_job_fence",
    @core.ScalarType::Int,
  )
  let start_job = @core.Interaction::public(
    name="StartJob",
    action=@core.Action::new("startJob", kind=@core.ActionKind::Create),
    data=Some(@core.Data::new("Job")),
    idempotency=Some(
      @core.IdempotencySpec::new(
        "payload.idem_key",
        scope=@core.IdempotencyScope::InteractionScope,
      ),
    ),
  )
  let spy_proc = @core.ExternalProcessSpec::new(
    name="spy_job_process",
    host_entity="Job",
    attempt_fence_property="attempt_fence",
    outbox_topic="spy.job.dispatch",
  )
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "jobs_mod",
      entities=[job, event_entity],
      dictionaries=[latest_fence_dict],
      interactions=[start_job],
      external_processes=[spy_proc],
    ),
  ])

  let driver = @driver.SqliteDriver::open_memory()
  let clock = @runtime.ManualClock::new(initial_ms=10000L)
  let ctrl = @runtime.Controller::new(schema, driver, clock~)

  let tracker : V2JobFenceTrackerHandle = {
    apply_count: 0,
    create_count: 0,
    update_count: 0,
  }
  ctrl.register_computation(@kernel.Cap::mint(), tracker)

  let two_phase_hook = V2TwoPhaseSpyHook::new(advance_job_fence=true)
  let legacy_hook : V2LegacyFourMethodHook = { commits: 0, }
  ctrl.register_hook(two_phase_hook)
  ctrl.register_hook(legacy_hook)

  let job_id_box : Ref[String] = { val: "", }
  ctrl.register_action("StartJob", async fn(wctx, _ictx) {
    let created = wctx.create_fact(
      "Job",
      Map([("status", @driver.SqlValue::Text("queued"))]),
    )
    job_id_box.val = created.id().unwrap()
  })

  ctrl.register_after_dispatch("StartJob", async fn(after_ctx) {
    two_phase_hook.timeline.push("after_dispatch")
    let job_row = after_ctx.find_one(
      "Job",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(job_id_box.val)),
    )
    let fence_num = match job_row {
      Some(r) =>
        match r.get("attempt_fence") {
          Some(@driver.SqlValue::Int(v)) => v.to_double()
          _ => -1.0
        }
      None => -1.0
    }
    let global_fence_num = match
      after_ctx.get_global_value("latest_job_fence") {
      Some(@driver.SqlValue::Int(v)) => v.to_double()
      _ => -1.0
    }
    Map([
      ("observed_fence", Json::number(fence_num)),
      ("observed_global_fence", Json::number(global_fence_num)),
      (
        "observed_mutation_count",
        Json::number(after_ctx.mutations.length().to_double()),
      ),
    ])
  })

  ctrl.setup()

  let ictx = @runtime.InteractionContext::new(
    payload=Map([("idem_key", @driver.SqlValue::Text("job-req-1"))]),
  )
  let res = ctrl.dispatch("StartJob", ictx)

  // Two-phase hook assertion 1: Strictly single non-reentrant Phase 1 call & Phase 2 call!
  assert_eq(two_phase_hook.phase1_calls, 1)
  assert_eq(two_phase_hook.phase2_calls, 1)
  assert_eq(two_phase_hook.after_commit_calls, 1)
  assert_eq(legacy_hook.commits, 1)

  // Two-phase hook assertion 2: Exact causal order:
  //   wave 1 (Create Job fence=0) -> phase1 (Update Job fence=1) ->
  //   wave 2 (downstream tracker sees Update fence=1 & calls schedule_timer -> "timer") ->
  //   after_dispatch (sees fence=1 & global_fence=1) ->
  //   phase2 (before_commit receives complete event list) ->
  //   after_commit
  assert_eq(two_phase_hook.timeline, [
    "phase1", "timer", "after_dispatch", "phase2", "after_commit",
  ])

  // Two-phase hook assertion 3: Wave 1 Create was NOT double-propagated in Wave 2!
  assert_eq(tracker.create_count, 1)
  assert_eq(tracker.update_count, 1)
  assert_eq(tracker.apply_count, 2)

  // Two-phase hook assertion 4: DB state & global derived value reflect Phase 1 advancement + Wave 2
  let persisted_job = ctrl.find_one(
    "Job",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(job_id_box.val)),
  )
  assert_eq(
    persisted_job.unwrap().get("attempt_fence"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl.get_global_value("latest_job_fence"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // Two-phase hook assertion 5: after_dispatch observed BOTH the new fence AND wave-2 global update
  assert_eq(
    res.after_dispatch_context.get("observed_fence"),
    Some(Json::number(1.0)),
  )
  assert_eq(
    res.after_dispatch_context.get("observed_global_fence"),
    Some(Json::number(1.0)),
  )

  // Two-phase hook assertion 6: before_commit received the COMPLETE event set including Phase 1 Update
  let mut saw_job_create = false
  let mut saw_job_fence_update = false
  for ev in two_phase_hook.before_commit_events {
    if ev.record_name == "Job" && ev.kind == @core.MutationEventKind::Create {
      saw_job_create = true
    }
    if ev.record_name == "Job" && ev.kind == @core.MutationEventKind::Update {
      match ev.record {
        Some(r) if r.get("attempt_fence") == Some(@driver.SqlValue::Int(1L)) =>
          saw_job_fence_update = true
        _ => ()
      }
    }
  }
  assert_true(saw_job_create)
  assert_true(saw_job_fence_update)

  // Two-phase hook assertion 7: on_schedule_timer received exact TimerScheduleRequest from Wave 2
  assert_eq(two_phase_hook.scheduled_timers.length(), 1)
  assert_eq(
    two_phase_hook.scheduled_timers[0],
    @runtime.TimerScheduleRequest::new(
      computation_id="global:latest_job_fence",
      trigger_key=@storage.ComputationTimer::{
        computation_id: "global:latest_job_fence",
        name: Some("job_timeout:" + job_id_box.val),
        host_id: None,
      }.key(),
      record_name="latest_job_fence",
      record_id="__global__",
      due_at_ms=40000L,
      generation_fence=1L,
      payload_json=Some("{\"kind\":\"timeout\"}"),
    ),
  )

  // Two-phase hook assertion 8: Idempotent replay returns cached POST-Phase-1 after_dispatch_context
  //                   without re-invoking Phase 1 or Phase 2 hooks!
  let replay = ctrl.dispatch("StartJob", ictx)
  assert_eq(replay.outcome, Some(@runtime.DispatchOutcome::Replayed))
  assert_eq(replay.event_id, res.event_id)
  assert_eq(
    replay.after_dispatch_context.get("observed_fence"),
    Some(Json::number(1.0)),
  )
  assert_eq(
    replay.after_dispatch_context.get("observed_global_fence"),
    Some(Json::number(1.0)),
  )
  assert_eq(two_phase_hook.phase1_calls, 1)
  assert_eq(two_phase_hook.phase2_calls, 1)

  // PiiErasureHook registration & in-transaction invocation contract
  let pii_outbox : V2SpyPiiHook = { erased_per_call: 3, calls: [], }
  let pii_triggers : V2SpyPiiHook = { erased_per_call: 2, calls: [], }
  ctrl.register_pii_erasure_hook(pii_outbox)
  ctrl.register_pii_erasure_hook(pii_triggers)

  let erased = ctrl.erase_subject(
    "User",
    "u_42",
    @runtime.PiiErasureMode::Erase,
  )
  let pseudonymized = ctrl.erase_subject(
    "User",
    "u_99",
    @runtime.PiiErasureMode::Pseudonymize("anon_99"),
  )
  assert_eq(erased.hook_rows_erased, 5)
  assert_eq(pseudonymized.hook_rows_erased, 5)
  assert_eq(pii_outbox.calls.length(), 2)
  assert_eq(pii_triggers.calls.length(), 2)
  assert_eq(
    pii_outbox.calls[0],
    ("User", "u_42", @runtime.PiiErasureMode::Erase),
  )
  assert_eq(
    pii_triggers.calls[1],
    ("User", "u_99", @runtime.PiiErasureMode::Pseudonymize("anon_99")),
  )

  @driver.DatabaseDriver::close(driver)
}

///|
async test "ActionKind::Get AttributeQuery::Tree recursively redacts @secret across One/Many relations and multi-hop nested_nodes, plus <record>.* wildcard parity" {
  let org = @core.Entity::new("SecOrg", properties=[
    @core.Property::new(
      "name",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    @core.Property::new(
      "billing_secret",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      sensitivity=@core.FieldSensitivity::Secret,
    ),
  ])
  let sec_member = @core.Entity::new("SecMember", properties=[
    @core.Property::new(
      "username",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    @core.Property::new(
      "password_hash",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      sensitivity=@core.FieldSensitivity::Secret,
    ),
  ])
  // PublicPost intentionally has ZERO top-level @secret columns so we also verify
  // recursive redaction is NEVER short-circuited when the root entity has no secrets.
  let post = @core.Entity::new("PublicPost", properties=[
    @core.Property::new(
      "title",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    @core.Property::new(
      "internal_flag",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
  ])
  let tag = @core.Entity::new("SecTag", properties=[
    @core.Property::new(
      "label",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    @core.Property::new(
      "tag_secret",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      sensitivity=@core.FieldSensitivity::Secret,
    ),
  ])
  let event_entity = @core.Entity::new(@core.interaction_event_entity_name, properties=[
    @core.Property::new(
      "interaction_name",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    @core.Property::new(
      "user_id",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    @core.Property::new(
      "payload_json",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    @core.Property::new(
      "created_at",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
    ),
  ])
  let post_author = @core.Relation::new(
    name=Some("PublicPostAuthor"),
    source="PublicPost",
    source_property="author",
    target="SecMember",
    target_property="posts",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let post_tags = @core.Relation::new(
    name=Some("PublicPostTags"),
    source="PublicPost",
    source_property="tags",
    target="SecTag",
    target_property="posts",
    cardinality=@core.Cardinality::ManyToMany,
  )
  let member_org = @core.Relation::new(
    name=Some("SecMemberOrg"),
    source="SecMember",
    source_property="org",
    target="SecOrg",
    target_property="members",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let get_posts_tree = @core.Interaction::public(
    name="GetPostsTree",
    action=@core.Action::new("getPostsTree", kind=@core.ActionKind::Get),
    data=Some(@core.Data::new("PublicPost")),
  )
  let get_posts_record_wildcard_policy = @core.Interaction::public(
    name="GetPostsRecordWildcard",
    action=@core.Action::new("getPostsWildcard", kind=@core.ActionKind::Get),
    data=Some(
      @core.Data::new(
        "PublicPost",
        policy=Some(@core.DataPolicy::new(attribute_query=["PublicPost.*"])),
      ),
    ),
  )
  let get_posts_restricted_policy = @core.Interaction::public(
    name="GetPostsRestricted",
    action=@core.Action::new("getPostsRestricted", kind=@core.ActionKind::Get),
    data=Some(
      @core.Data::new(
        "PublicPost",
        policy=Some(@core.DataPolicy::new(attribute_query=["id", "title"])),
      ),
    ),
  )

  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "tree_sec_mod",
      entities=[org, sec_member, post, tag, event_entity],
      relations=[post_author, post_tags, member_org],
      interactions=[
        get_posts_tree, get_posts_record_wildcard_policy, get_posts_restricted_policy,
      ],
    ),
  ])

  let driver = @driver.SqliteDriver::open_memory()
  let ctrl = @runtime.Controller::new(schema, driver)
  ctrl.setup()

  let org_rec = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "SecOrg",
      Map([
        ("name", @driver.SqlValue::Text("AcmeCorp")),
        ("billing_secret", @driver.SqlValue::Text("card_4242_secret")),
      ]),
    )
  let org_id = org_rec.id().unwrap()

  let author_rec = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "SecMember",
      Map([
        ("username", @driver.SqlValue::Text("alice")),
        ("password_hash", @driver.SqlValue::Text("bcrypt_alice_xyz")),
      ]),
    )
  let author_id = author_rec.id().unwrap()

  let peer_rec = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "SecMember",
      Map([
        ("username", @driver.SqlValue::Text("bob")),
        ("password_hash", @driver.SqlValue::Text("bcrypt_bob_secret")),
      ]),
    )
  let peer_id = peer_rec.id().unwrap()

  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation("SecMemberOrg", author_id, org_id)
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation("SecMemberOrg", peer_id, org_id)

  let post_rec = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "PublicPost",
      Map([
        ("title", @driver.SqlValue::Text("Hello Tree")),
        ("internal_flag", @driver.SqlValue::Text("flag_internal")),
      ]),
    )
  let post_id = post_rec.id().unwrap()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation("PublicPostAuthor", post_id, author_id)

  let tag_rec = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "SecTag",
      Map([
        ("label", @driver.SqlValue::Text("security")),
        ("tag_secret", @driver.SqlValue::Text("tag_tok_999")),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation("PublicPostTags", post_id, tag_rec.id().unwrap())

  // Build 3-hop AttributeQuery::Tree:
  //   PublicPost -> author (One: SecMember) -> org (One: SecOrg) -> members (Many: SecMember)
  //              -> tags (Many: SecTag)
  let author_rq = @storage.RelationQuery::new("author", fields=[
    "id", "username", "password_hash",
  ])
  let org_idx = author_rq.add_child(
    @storage.NestedRelationQueryNode::new("org", fields=[
      "id", "name", "billing_secret",
    ]),
  )
  let _ = author_rq.add_nested_child(
    org_idx,
    @storage.NestedRelationQueryNode::new("members", fields=[
      "id", "username", "password_hash",
    ]),
  )
  let tags_rq = @storage.RelationQuery::new("tags", fields=[
    "id", "label", "tag_secret",
  ])

  let tree_res = ctrl.dispatch(
    "GetPostsTree",
    @runtime.InteractionContext::new(),
    options=@runtime.DispatchOptions::new(
      query=Some(
        @runtime.GetQueryOptions::new(
          attribute_query=Some(
            @storage.AttributeQuery::Tree(fields=["id", "title"], relations=[
              author_rq, tags_rq,
            ]),
          ),
        ),
      ),
    ),
  )
  assert_true(tree_res.read_only)
  assert_eq(tree_res.data.length(), 1)
  let p = tree_res.data[0]
  assert_eq(p.get("title"), Some(@driver.SqlValue::Text("Hello Tree")))

  // 1-hop One: author
  let author_rr = p.get_related_one("author").unwrap()
  assert_eq(author_rr.get("username"), Some(@driver.SqlValue::Text("alice")))
  assert_eq(author_rr.get("password_hash"), None)

  // 2-hop One (nested_nodes): author -> org
  let org_node = author_rr.get_nested_one("org").unwrap()
  assert_eq(org_node.get("name"), Some(@driver.SqlValue::Text("AcmeCorp")))
  assert_eq(org_node.get("billing_secret"), None)

  // 3-hop Many (nested_nodes): author -> org -> members
  let org_members = author_rr.get_child_many(org_node, "members").unwrap()
  assert_eq(org_members.length(), 2)
  for m in org_members {
    assert_true(m.get("username") is Some(_))
    assert_eq(m.get("password_hash"), None)
  }

  // 1-hop Many: tags
  let tag_rows = p.get_related_many("tags").unwrap()
  assert_eq(tag_rows.length(), 1)
  assert_eq(tag_rows[0].get("label"), Some(@driver.SqlValue::Text("security")))
  assert_eq(tag_rows[0].get("tag_secret"), None)

  // Wildcard parity: DataPolicy.attribute_query=["PublicPost.*"] acts as unrestricted wildcard
  let wc_policy_res = ctrl.dispatch(
    "GetPostsRecordWildcard",
    @runtime.InteractionContext::new(),
  )
  assert_eq(wc_policy_res.data.length(), 1)
  assert_eq(
    wc_policy_res.data[0].get("internal_flag"),
    Some(@driver.SqlValue::Text("flag_internal")),
  )

  // Wildcard parity: restricted policy ["id", "title"] + caller ["PublicPost.*"] MUST cap to ["id", "title"]
  let wc_caller_res = ctrl.dispatch(
    "GetPostsRestricted",
    @runtime.InteractionContext::new(),
    options=@runtime.DispatchOptions::new(
      query=Some(
        @runtime.GetQueryOptions::new(
          attribute_query=Some(
            @storage.AttributeQuery::Fields(["PublicPost.*"]),
          ),
        ),
      ),
    ),
  )
  assert_eq(wc_caller_res.data.length(), 1)
  assert_eq(
    wc_caller_res.data[0].get("title"),
    Some(@driver.SqlValue::Text("Hello Tree")),
  )
  assert_eq(wc_caller_res.data[0].get("internal_flag"), None)

  @driver.DatabaseDriver::close(driver)
}

///|
async test "Controller::dispatch_event_source blocks system column spoofing and enforces DerivedFieldGuard" {
  let event_entity = @core.Entity::new(@core.interaction_event_entity_name, properties=[
    @core.Property::new(
      "interaction_name",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    @core.Property::new(
      "user_id",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    @core.Property::new(
      "payload_json",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    @core.Property::new(
      "created_at",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
    ),
  ])
  let custom_audit_ev = @core.Entity::new("AuditWebhookEvent", properties=[
    @core.Property::new(
      "event_source_name",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    @core.Property::new(
      "interaction_name",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    @core.Property::new(
      "user_id",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    @core.Property::new(
      "payload_json",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    @core.Property::new(
      "created_at",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
    ),
    @core.Property::new(
      "code",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
  ])
  let hook_with_derived = @core.Entity::new("HookEventWithDerived", properties=[
    @core.Property::new(
      "code",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    @core.Property::new(
      "derived_tag",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
  ])
  let derived_ent = @core.Entity::new(
    "DerivedEventEntity",
    properties=[
      @core.Property::new(
        "label",
        @core.PropertyKind::Scalar(@core.ScalarType::String),
      ),
    ],
    computation=Some(
      @core.ComputationSpec::Transform(
        @core.TransformSpec::new(
          track=@core.TransformTrack::EventTrack(event_deps=[
            @core.EventDepSpec::new("ev", @core.interaction_event_entity_name),
          ]),
          callback_name="noop_transform",
        ),
      ),
    ),
  )

  let billing_es = @core.EventSource::new(
    "BillingHook", @core.interaction_event_entity_name,
  )
  let audit_es = @core.EventSource::new("AuditHook", "AuditWebhookEvent")
  let derived_col_es = @core.EventSource::new(
    "DerivedColHook", "HookEventWithDerived",
  )
  let derived_ent_es = @core.EventSource::new(
    "DerivedEntHook", "DerivedEventEntity",
  )

  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "es_security_mod",
      entities=[event_entity, custom_audit_ev, hook_with_derived, derived_ent],
      event_sources=[billing_es, audit_es, derived_col_es, derived_ent_es],
      computation_bindings=[
        @core.ComputationBinding::new(
          target=@core.BindingTarget::Property(
            record="HookEventWithDerived",
            property="derived_tag",
          ),
          spec=@core.ComputationSpec::Custom(
            @core.CustomComputationSpec::new(name="tag_computer"),
          ),
        ),
      ],
    ),
  ])

  let driver = @driver.SqliteDriver::open_memory()
  let clock = @runtime.ManualClock::new(initial_ms=7777L)
  let ctrl = @runtime.Controller::new(schema, driver, clock~)
  ctrl.setup()

  // 1. _InteractionEvent_ system columns MUST NOT be spoofable by ctx.payload
  let _ = ctrl.dispatch_event_source(
    "BillingHook",
    @runtime.InteractionContext::new(
      user_id=Some("real_actor"),
      payload=Map([
        ("id", @driver.SqlValue::Text("forged_sys_id")),
        ("interaction_name", @driver.SqlValue::Text("AdminDelete")),
        ("user_id", @driver.SqlValue::Text("spoofed_root")),
        ("payload_json", @driver.SqlValue::Text("{\"forged\":true}")),
        ("created_at", @driver.SqlValue::Int(1L)),
        ("invoice_id", @driver.SqlValue::Text("inv_9")),
      ]),
    ),
  )
  let sys_rows = ctrl.find_records(@core.interaction_event_entity_name)
  assert_eq(sys_rows.length(), 1)
  assert_not_eq(sys_rows[0].id(), Some("forged_sys_id"))
  assert_eq(
    sys_rows[0].get("interaction_name"),
    Some(@driver.SqlValue::Text("BillingHook")),
  )
  assert_eq(
    sys_rows[0].get("user_id"),
    Some(@driver.SqlValue::Text("real_actor")),
  )
  assert_eq(sys_rows[0].get("created_at"), Some(@driver.SqlValue::Int(7777L)))
  match sys_rows[0].get("payload_json") {
    Some(@driver.SqlValue::Text(pj)) => assert_true(pj.contains("inv_9"))
    _ => fail("expected payload_json text containing inv_9")
  }

  // 2. Custom event entity framework system columns MUST NOT be spoofable by ctx.payload
  let _ = ctrl.dispatch_event_source(
    "AuditHook",
    @runtime.InteractionContext::new(
      user_id=Some("real_actor"),
      payload=Map([
        ("event_source_name", @driver.SqlValue::Text("FakeSource")),
        ("interaction_name", @driver.SqlValue::Text("AdminDelete")),
        ("user_id", @driver.SqlValue::Text("spoofed_root")),
        ("payload_json", @driver.SqlValue::Text("{\"forged\":true}")),
        ("created_at", @driver.SqlValue::Int(1L)),
        ("code", @driver.SqlValue::Text("legit_code")),
      ]),
    ),
  )
  let custom_rows = ctrl.find_records("AuditWebhookEvent")
  assert_eq(custom_rows.length(), 1)
  assert_eq(
    custom_rows[0].get("event_source_name"),
    Some(@driver.SqlValue::Text("AuditHook")),
  )
  assert_eq(
    custom_rows[0].get("interaction_name"),
    Some(@driver.SqlValue::Text("AuditHook")),
  )
  assert_eq(
    custom_rows[0].get("user_id"),
    Some(@driver.SqlValue::Text("real_actor")),
  )
  assert_eq(
    custom_rows[0].get("created_at"),
    Some(@driver.SqlValue::Int(7777L)),
  )
  assert_eq(
    custom_rows[0].get("code"),
    Some(@driver.SqlValue::Text("legit_code")),
  )
  match custom_rows[0].get("payload_json") {
    Some(@driver.SqlValue::Text(pj)) => assert_true(pj.contains("legit_code"))
    _ => fail("expected payload_json text containing legit_code")
  }

  // 3. DerivedFieldGuard MUST block writing derived column via dispatch_event_source (0 rows!)
  let mut blocked_derived_col = false
  try {
    let _ = ctrl.dispatch_event_source(
      "DerivedColHook",
      @runtime.InteractionContext::new(
        payload=Map([
          ("code", @driver.SqlValue::Text("c1")),
          ("derived_tag", @driver.SqlValue::Text("forged_derived")),
        ]),
      ),
    )
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(
      entity="HookEventWithDerived",
      field="derived_tag",
    ) => blocked_derived_col = true
    other =>
      fail(
        "expected DerivedFieldWriteForbidden(HookEventWithDerived.derived_tag), got: " +
        v2_err_str(other),
      )
  }
  assert_true(blocked_derived_col)
  assert_eq(ctrl.find_records("HookEventWithDerived").length(), 0)

  // Writing only non-derived fact column on HookEventWithDerived succeeds cleanly
  let ok_res = ctrl.dispatch_event_source(
    "DerivedColHook",
    @runtime.InteractionContext::new(
      payload=Map([("code", @driver.SqlValue::Text("c_ok"))]),
    ),
  )
  assert_true(ok_res.event_id.length() > 0)
  assert_eq(ctrl.find_records("HookEventWithDerived").length(), 1)

  // 4. DerivedFieldGuard MUST block writing to a derived entity EventSource target (0 rows!)
  let mut blocked_derived_ent = false
  try {
    let _ = ctrl.dispatch_event_source(
      "DerivedEntHook",
      @runtime.InteractionContext::new(
        payload=Map([("label", @driver.SqlValue::Text("forged_row"))]),
      ),
    )
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(
      entity="DerivedEventEntity",
      field="*",
    ) => blocked_derived_ent = true
    other =>
      fail(
        "expected DerivedFieldWriteForbidden(DerivedEventEntity.*), got: " +
        v2_err_str(other),
      )
  }
  assert_true(blocked_derived_ent)
  assert_eq(ctrl.find_records("DerivedEventEntity").length(), 0)

  @driver.DatabaseDriver::close(driver)
}

///|
async test "payload_condition_decimal_comparison: Condition.predicate evaluates DecimalValue payload predicates with exact precision" {
  let transfer = @core.Entity::new("DecimalTransfer", properties=[
    @core.Property::decimal("amount", precision=18, scale=4),
    @core.Property::string("currency"),
  ])
  let high_prec_threshold = "100000000000000000000.0000"
  let submit_high = @core.Interaction::new(
    name="SubmitHighPrecision",
    action=@core.Action::new("submitHigh", kind=@core.ActionKind::Create),
    data=Some(@core.Data::new("DecimalTransfer")),
    visibility=@core.InteractionVisibility::Protected,
    conditions=Some(
      @core.Conditions::and_(
        @core.Conditions::single(
          @core.Condition::new(
            "min_exact_decimal",
            predicate=Some(
              @core.BoolExp::atom(
                "payload.amount",
                @core.MatchOp::gt(Json::string(high_prec_threshold)),
              ),
            ),
          ),
        ),
        @core.Conditions::single(
          @core.Condition::new(
            "fee_bounds",
            predicate=Some(
              @core.BoolExp::and_(
                @core.BoolExp::atom(
                  "payload.fee",
                  @core.MatchOp::gte(Json::number(0.5)),
                ),
                @core.BoolExp::atom(
                  "payload.fee",
                  @core.MatchOp::lte(Json::string("10.5000")),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  )
  let check_eq_in = @core.Interaction::new(
    name="CheckDecimalEqIn",
    action=@core.Action::new("checkEqIn", kind=@core.ActionKind::Create),
    data=Some(@core.Data::new("DecimalTransfer")),
    visibility=@core.InteractionVisibility::Protected,
    conditions=Some(
      @core.Conditions::single(
        @core.Condition::new(
          "exact_eq_and_in",
          predicate=Some(
            @core.BoolExp::and_(
              @core.BoolExp::atom(
                "payload.amount",
                @core.MatchOp::eq(Json::string("10.5")),
              ),
              @core.BoolExp::and_(
                @core.BoolExp::atom(
                  "payload.amount",
                  @core.MatchOp::in_([Json::number(5.0), Json::string("10.500")]),
                ),
                @core.BoolExp::atom(
                  "payload.delta",
                  @core.MatchOp::lt(Json::string("0.0000")),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  )
  let schema = @core.Schema::compile([
    @core.SchemaModule::new("decimal_payload_cond_mod", entities=[transfer], interactions=[
      submit_high, check_eq_in,
    ]),
  ])
  assert_eq(schema.plan().inferred_indexes_for("DecimalTransfer").length(), 0)

  let driver = @driver.SqliteDriver::open_memory()
  let ctrl = @runtime.Controller::new(schema, driver)
  ctrl.register_action("SubmitHighPrecision", fn(_wctx, _ictx) { () })
  ctrl.register_action("CheckDecimalEqIn", fn(_wctx, _ictx) { () })
  ctrl.setup()

  // Exact high-precision comparison: 100000000000000000000.0001 > 100000000000000000000.0000 must pass
  let ok_high = ctrl.dispatch(
    "SubmitHighPrecision",
    @runtime.InteractionContext::new(
      payload=Map([
        (
          "amount",
          @driver.SqlValue::Decimal(
            @core.DecimalValue::from_string("100000000000000000000.0001"),
          ),
        ),
        (
          "fee",
          @driver.SqlValue::Decimal(@core.DecimalValue::from_string("10.50")),
        ),
      ]),
    ),
  )
  assert_true(ok_high.event_id.length() > 0)

  // Equal boundary value must deny strict Gt
  let mut denied_eq = false
  try {
    let _ = ctrl.dispatch(
      "SubmitHighPrecision",
      @runtime.InteractionContext::new(
        payload=Map([
          (
            "amount",
            @driver.SqlValue::Decimal(
              @core.DecimalValue::from_string("100000000000000000000.0000"),
            ),
          ),
          (
            "fee",
            @driver.SqlValue::Decimal(@core.DecimalValue::from_string("1.00")),
          ),
        ]),
      ),
    )
  } catch {
    @runtime.RuntimeError::AdmissionDenied(
      interaction="SubmitHighPrecision",
      condition="min_exact_decimal",
      ..
    ) => denied_eq = true
    other =>
      fail(
        "expected AdmissionDenied(min_exact_decimal), got: " + other.to_string(),
      )
  }
  assert_true(denied_eq)

  // Fee exceeding upper bound (10.5001 > 10.5000) must deny
  let mut denied_fee = false
  try {
    let _ = ctrl.dispatch(
      "SubmitHighPrecision",
      @runtime.InteractionContext::new(
        payload=Map([
          (
            "amount",
            @driver.SqlValue::Decimal(
              @core.DecimalValue::from_string("100000000000000000000.0001"),
            ),
          ),
          (
            "fee",
            @driver.SqlValue::Decimal(
              @core.DecimalValue::from_string("10.5001"),
            ),
          ),
        ]),
      ),
    )
  } catch {
    @runtime.RuntimeError::AdmissionDenied(
      interaction="SubmitHighPrecision",
      condition="fee_bounds",
      ..
    ) => denied_fee = true
    other =>
      fail("expected AdmissionDenied(fee_bounds), got: " + other.to_string())
  }
  assert_true(denied_fee)

  // Scale-normalized Eq/In and negative Lt
  let ok_eq = ctrl.dispatch(
    "CheckDecimalEqIn",
    @runtime.InteractionContext::new(
      payload=Map([
        (
          "amount",
          @driver.SqlValue::Decimal(@core.DecimalValue::from_string("10.5000")),
        ),
        (
          "delta",
          @driver.SqlValue::Decimal(@core.DecimalValue::from_string("-0.0001")),
        ),
      ]),
    ),
  )
  assert_true(ok_eq.event_id.length() > 0)

  let mut denied_neg = false
  try {
    let _ = ctrl.dispatch(
      "CheckDecimalEqIn",
      @runtime.InteractionContext::new(
        payload=Map([
          (
            "amount",
            @driver.SqlValue::Decimal(
              @core.DecimalValue::from_string("10.5000"),
            ),
          ),
          (
            "delta",
            @driver.SqlValue::Decimal(@core.DecimalValue::from_string("0.0000")),
          ),
        ]),
      ),
    )
  } catch {
    @runtime.RuntimeError::AdmissionDenied(
      interaction="CheckDecimalEqIn",
      condition="exact_eq_and_in",
      ..
    ) => denied_neg = true
    other =>
      fail(
        "expected AdmissionDenied(exact_eq_and_in), got: " + other.to_string(),
      )
  }
  assert_true(denied_neg)

  @driver.DatabaseDriver::close(driver)
}
