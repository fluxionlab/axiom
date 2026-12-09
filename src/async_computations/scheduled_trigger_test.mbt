///|
fn st_dec(raw : String) -> @core.DecimalValue {
  @core.DecimalValue::from_string(raw) catch {
    _ => abort("invalid decimal literal in scheduled_trigger_test: " + raw)
  }
}

///|
/// Downstream synchronous `Summation` handle aggregating `Hold.held_amount` (Decimal(10, 2))
/// into `Account.total_held` whenever `Hold` is created, updated, or deleted.
priv struct HoldTotalSummationHandle {
  mut recompute_count : Int32
}

///|
fn HoldTotalSummationHandle::new() -> HoldTotalSummationHandle {
  { recompute_count: 0, }
}

///|
impl @runtime.ComputationHandle for HoldTotalSummationHandle with fn id(_self) {
  "Account.total_held"
}

///|
impl @runtime.ComputationHandle for HoldTotalSummationHandle with fn target(
  _self,
) {
  @runtime.ComputationTarget::Property(entity="Account", property="total_held")
}

///|
impl @runtime.ComputationHandle for HoldTotalSummationHandle with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for HoldTotalSummationHandle with fn data_dep_sources(
  _self,
) {
  ["Hold"]
}

///|
impl @runtime.ComputationHandle for HoldTotalSummationHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for HoldTotalSummationHandle with fn plan_incremental(
  _self,
  ev,
) {
  if ev.record_name == "Hold" {
    @runtime.IncrementalPlan::FullRecompute("Hold changed")
  } else {
    @runtime.IncrementalPlan::Skip("not Hold")
  }
}

///|
impl @runtime.ComputationHandle for HoldTotalSummationHandle with fn resolve_target_ids(
  _self,
  _ctx,
  ev,
) {
  let ids : Array[String] = []
  let push_id = fn(rec_opt : @storage.Record?) -> Unit {
    match rec_opt {
      Some(r) =>
        match r.get("account_id") {
          Some(@driver.SqlValue::Text(aid)) if aid.length() > 0 =>
            if !ids.contains(aid) {
              ids.push(aid)
            }
          _ => ()
        }
      None => ()
    }
  }
  push_id(ev.record)
  push_id(ev.old_record)
  ids
}

///|
impl @runtime.ComputationHandle for HoldTotalSummationHandle with fn compute_full(
  self,
  ctx,
  host_id,
) {
  self.recompute_count = self.recompute_count + 1
  let aid = match host_id {
    Some(id) => id
    None => return @runtime.ComputationOutput::Skip
  }
  let holds = ctx.find_records(
    "Hold",
    match_exp=@storage.MatchExp::Eq("account_id", @driver.SqlValue::Text(aid)),
  )
  let mut total = st_dec("0.00")
  for h in holds {
    match h.get("held_amount") {
      Some(@driver.SqlValue::Decimal(d)) => total = total.add(d)
      _ => ()
    }
  }
  @runtime.ComputationOutput::Value(@driver.SqlValue::Decimal(total))
}

///|
impl @runtime.ComputationHandle for HoldTotalSummationHandle with fn compute_incremental(
  _self,
  _ctx,
  _ev,
  _host_id,
  _last,
) {
  @runtime.ComputationOutput::FullRecomputeFallback("use compute_full")
}

///|
impl @runtime.ComputationHandle for HoldTotalSummationHandle with fn apply_event(
  _self,
  _ctx,
  _ev,
  _host_id,
  _cur,
) {
  @runtime.ComputationOutput::Skip
}

///|
/// Faithful `RealTime`-protocol `ComputationHandle` subscribing to both `Subscription`
/// and `@runtime.clock_tick_event_record_name` (`"_ClockTick_"`).
/// Persists `last`/`next` timestamps in `_RealDictionary_` and invokes `ctx.schedule_timer`
/// to register or cancel durable `_ScheduledTrigger_` rows for multi-stage time transitions:
///   - `now < trial_end_ms`  -> `"trial"`, next = `Some(trial_end_ms)`
///   - `trial_end_ms <= now < grace_end_ms` -> `"grace"`, next = `Some(grace_end_ms)`
///   - `now >= grace_end_ms` -> `"expired"`, next = `None` (no further timer)
///   - `cancelled == true`   -> `"cancelled"`, calls `ctx.schedule_timer(..., cancel=true)`
priv struct SubscriptionRealTimeHandle {
  mut eval_count : Int32
  last_seen_now_ms : Array[Int64]
}

///|
fn SubscriptionRealTimeHandle::new() -> SubscriptionRealTimeHandle {
  { eval_count: 0, last_seen_now_ms: [], }
}

///|
fn sub_rt_next_key(rid : String) -> String {
  "__test_sub_rt__:" + rid + ":next"
}

///|
fn sub_rt_trigger_key(rid : String) -> String {
  "realtime:Subscription.stage:" + rid
}

///|
async fn SubscriptionRealTimeHandle::evaluate_host(
  self : SubscriptionRealTimeHandle,
  ctx : @runtime.ComputationContext,
  rid : String,
) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
  self.eval_count = self.eval_count + 1
  self.last_seen_now_ms.push(ctx.now_ms)
  let rec_opt = ctx.find_one(
    "Subscription",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
  )
  let rec = match rec_opt {
    Some(r) => r
    None => {
      ctx.schedule_timer(
        @runtime.TimerScheduleRequest::new(
          trigger_key=sub_rt_trigger_key(rid),
          record_name="Subscription",
          record_id=rid,
          due_at_ms=0L,
          cancel=true,
        ),
      )
      return @runtime.ComputationOutput::Skip
    }
  }
  let cancelled = match rec.get("cancelled") {
    Some(@driver.SqlValue::Bool(b)) => b
    _ => false
  }
  let fence = match rec.get("fence") {
    Some(@driver.SqlValue::Int(i)) => i
    _ => 0L
  }
  if cancelled {
    ctx.storage.set_global_value_in_tx(
      ctx.tx,
      sub_rt_next_key(rid),
      @driver.SqlValue::Null,
    ) catch {
      err => raise @runtime.RuntimeError::Storage(err)
    }
    ctx.schedule_timer(
      @runtime.TimerScheduleRequest::new(
        trigger_key=sub_rt_trigger_key(rid),
        record_name="Subscription",
        record_id=rid,
        due_at_ms=0L,
        generation_fence=fence,
        cancel=true,
      ),
    )
    return @runtime.ComputationOutput::Value(
      @driver.SqlValue::Text("cancelled"),
    )
  }
  let trial_end = match rec.get("trial_end_ms") {
    Some(@driver.SqlValue::Int(t)) => t
    _ => 0L
  }
  let grace_end = match rec.get("grace_end_ms") {
    Some(@driver.SqlValue::Int(t)) => t
    _ => 0L
  }
  let (stage, next_opt) : (String, Int64?) = if ctx.now_ms < trial_end {
    ("trial", Some(trial_end))
  } else if ctx.now_ms < grace_end {
    ("grace", Some(grace_end))
  } else {
    ("expired", None)
  }
  match next_opt {
    Some(next_ms) => {
      ctx.storage.set_global_value_in_tx(
        ctx.tx,
        sub_rt_next_key(rid),
        @driver.SqlValue::Int(next_ms),
      ) catch {
        err => raise @runtime.RuntimeError::Storage(err)
      }
      ctx.schedule_timer(
        @runtime.TimerScheduleRequest::new(
          trigger_key=sub_rt_trigger_key(rid),
          record_name="Subscription",
          record_id=rid,
          due_at_ms=next_ms,
          generation_fence=fence,
          payload_json=Some(
            "{\"computation_id\":\"Subscription.stage\",\"fence_property\":\"fence\"}",
          ),
        ),
      )
    }
    None =>
      ctx.storage.set_global_value_in_tx(
        ctx.tx,
        sub_rt_next_key(rid),
        @driver.SqlValue::Null,
      ) catch {
        err => raise @runtime.RuntimeError::Storage(err)
      }
  }
  @runtime.ComputationOutput::Value(@driver.SqlValue::Text(stage))
}

///|
impl @runtime.ComputationHandle for SubscriptionRealTimeHandle with fn id(_self) {
  "Subscription.stage"
}

///|
impl @runtime.ComputationHandle for SubscriptionRealTimeHandle with fn target(
  _self,
) {
  @runtime.ComputationTarget::Property(entity="Subscription", property="stage")
}

///|
impl @runtime.ComputationHandle for SubscriptionRealTimeHandle with fn kind(
  _self,
) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for SubscriptionRealTimeHandle with fn data_dep_sources(
  _self,
) {
  [@runtime.clock_tick_event_record_name, "Subscription"]
}

///|
impl @runtime.ComputationHandle for SubscriptionRealTimeHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for SubscriptionRealTimeHandle with fn plan_incremental(
  _self,
  ev,
) {
  if ev.record_name == @runtime.clock_tick_event_record_name {
    @runtime.IncrementalPlan::Incremental([], false)
  } else if ev.record_name == "Subscription" {
    if ev.changed_keys.length() == 1 && ev.changed_keys[0] == "stage" {
      @runtime.IncrementalPlan::Skip("self stage write")
    } else {
      @runtime.IncrementalPlan::FullRecompute("Subscription changed")
    }
  } else {
    @runtime.IncrementalPlan::Skip("unrelated")
  }
}

///|
impl @runtime.ComputationHandle for SubscriptionRealTimeHandle with fn resolve_target_ids(
  _self,
  ctx,
  ev,
) {
  if ev.record_name == @runtime.clock_tick_event_record_name {
    let all = ctx.find_records("Subscription")
    let due : Array[String] = []
    for r in all {
      match r.id() {
        Some(rid) =>
          match ctx.get_global_value(sub_rt_next_key(rid)) {
            Some(@driver.SqlValue::Int(next_ms)) if ctx.now_ms >= next_ms =>
              due.push(rid)
            _ => ()
          }
        None => ()
      }
    }
    due
  } else if ev.record_name == "Subscription" {
    [ev.record_id]
  } else {
    []
  }
}

///|
impl @runtime.ComputationHandle for SubscriptionRealTimeHandle with fn compute_full(
  self,
  ctx,
  host_id,
) {
  match host_id {
    Some(rid) => self.evaluate_host(ctx, rid)
    None => @runtime.ComputationOutput::Skip
  }
}

///|
impl @runtime.ComputationHandle for SubscriptionRealTimeHandle with fn compute_incremental(
  self,
  ctx,
  ev,
  host_id,
  _last,
) {
  if ev.record_name == @runtime.clock_tick_event_record_name {
    match host_id {
      Some(rid) =>
        match ctx.get_global_value(sub_rt_next_key(rid)) {
          Some(@driver.SqlValue::Int(next_ms)) if ctx.now_ms >= next_ms =>
            self.evaluate_host(ctx, rid)
          _ => @runtime.ComputationOutput::Skip
        }
      None => @runtime.ComputationOutput::Skip
    }
  } else {
    @runtime.ComputationOutput::FullRecomputeFallback("fallback")
  }
}

///|
impl @runtime.ComputationHandle for SubscriptionRealTimeHandle with fn apply_event(
  _self,
  _ctx,
  _ev,
  _host_id,
  _cur,
) {
  @runtime.ComputationOutput::Skip
}

///|
fn build_hold_trigger_schema() -> @core.Schema raise @core.SchemaError {
  let account = @core.Entity::new("Account", properties=[
    @core.Property::string("name"),
    @core.Property::new(
      "total_held",
      @core.PropertyKind::Scalar(
        @core.ScalarType::Decimal(precision=10, scale=2),
      ),
      default_value=Some(@core.DefaultValueSpec::Literal(Json::string("0.00"))),
    ),
  ])
  let hold = @core.Entity::new("Hold", properties=[
    @core.Property::string("account_id"),
    @core.Property::string("status"),
    @core.Property::new(
      "held_amount",
      @core.PropertyKind::Scalar(
        @core.ScalarType::Decimal(precision=10, scale=2),
      ),
    ),
    @core.Property::new(
      "released_amount",
      @core.PropertyKind::Scalar(
        @core.ScalarType::Decimal(precision=10, scale=2),
      ),
      default_value=Some(@core.DefaultValueSpec::Literal(Json::string("0.00"))),
    ),
    @core.Property::new(
      "due_at_ms",
      @core.PropertyKind::Scalar(@core.ScalarType::Timestamp),
      nullable=true,
    ),
    @core.Property::new(
      "fence",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      default_value=Some(@core.DefaultValueSpec::Literal(Json::number(1.0))),
    ),
    @core.Property::new(
      "fire_count",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      default_value=Some(@core.DefaultValueSpec::Literal(Json::number(0.0))),
    ),
    @core.Property::new(
      "expired_at_ms",
      @core.PropertyKind::Scalar(@core.ScalarType::Timestamp),
      nullable=true,
    ),
    @core.Property::string("note", nullable=true),
    @core.Property::string(
      "api_token",
      nullable=true,
      sensitivity=@core.FieldSensitivity::Secret,
    ),
  ])

  let create_hold = @core.Interaction::new(
    name="CreateHold",
    action=@core.Action::new("create_hold", kind=@core.ActionKind::Create),
    visibility=@core.InteractionVisibility::Public,
  )
  let update_hold_note = @core.Interaction::new(
    name="UpdateHoldNote",
    action=@core.Action::new("update_hold_note", kind=@core.ActionKind::Update),
    visibility=@core.InteractionVisibility::Public,
  )
  let failing_hold = @core.Interaction::new(
    name="CreateHoldFailing",
    action=@core.Action::new(
      "create_hold_failing",
      kind=@core.ActionKind::Create,
    ),
    visibility=@core.InteractionVisibility::Public,
  )
  let failing_after_dispatch = @core.Interaction::new(
    name="CreateHoldFailAfterDispatch",
    action=@core.Action::new(
      "create_hold_ok_for_ad",
      kind=@core.ActionKind::Create,
    ),
    visibility=@core.InteractionVisibility::Public,
  )

  let expire_trigger = @core.ScheduledTriggerSpec::new(
    name="expire_hold",
    host_entity="Hold",
    due_at_property="due_at_ms",
    fence_property=Some("fence"),
    match_exp=Some(
      @core.BoolExp::atom("status", @core.MatchOp::Eq(Json::string("active"))),
    ),
    on_due_patches=[
      @core.FieldPatchSpec::new(
        property="status",
        expr=@core.FieldPatchExpr::Literal(Json::string("expired")),
      ),
      @core.FieldPatchSpec::new(
        property="released_amount",
        expr=@core.FieldPatchExpr::AddDecimal(
          field="released_amount",
          delta_expr=@core.FieldPatchExpr::HostField("held_amount"),
        ),
      ),
      @core.FieldPatchSpec::new(
        property="held_amount",
        expr=@core.FieldPatchExpr::DecimalLiteral(st_dec("0.00")),
      ),
      @core.FieldPatchSpec::new(
        property="fire_count",
        expr=@core.FieldPatchExpr::IncrementInt(field="fire_count", delta=1L),
      ),
      @core.FieldPatchSpec::new(
        property="expired_at_ms",
        expr=@core.FieldPatchExpr::NowMs,
      ),
      @core.FieldPatchSpec::new(
        property="note",
        expr=@core.FieldPatchExpr::EventPath("note"),
      ),
    ],
    payload_fields=["account_id", "note", "api_token"],
  )

  let outbox_expired = @core.OutboxSpec::new(
    name="ob_hold_expired",
    topic="holds.expired",
    source_record="Hold",
    mutation_types=[@core.MutationEventKind::Update],
    match_exp=Some(
      @core.BoolExp::atom("status", @core.MatchOp::Eq(Json::string("expired"))),
    ),
    payload_fields=["account_id", "status", "held_amount", "released_amount"],
    include_old_record=true,
  )

  @core.Schema::compile([
    @core.SchemaModule::new(
      "hold_timers",
      entities=[account, hold],
      interactions=[
        create_hold, update_hold_note, failing_hold, failing_after_dispatch,
      ],
      scheduled_triggers=[expire_trigger],
      outboxes=[outbox_expired],
    ),
  ])
}

///|
async fn run_c02_01_ddl_status_and_plan_driven_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  // 1. Public DDL contract & PG 63-byte identifier limit check
  assert_eq(
    @async_computations.scheduled_trigger_table_name, "_ScheduledTrigger_",
  )
  let pg_sd = @storage.SchemaDialect::postgres()
  let pg_ddl = @async_computations.compile_scheduled_trigger_ddl(pg_sd)
  assert_true(pg_ddl.length() >= 4)
  assert_true(pg_ddl[0].contains("CREATE TABLE IF NOT EXISTS"))
  assert_true(pg_ddl[0].contains("\"_ScheduledTrigger_\""))

  // 2. Enum roundtrips & unknown fail-closed
  let all_statuses : Array[@async_computations.ScheduledTriggerStatus] = [
    Pending,
    Leased,
    Fired,
    Cancelled,
    StaleFenceSkipped,
    DeadLetter,
  ]
  for st in all_statuses {
    assert_eq(
      @async_computations.ScheduledTriggerStatus::from_db_string(
        st.to_db_string(),
      ),
      Some(st),
    )
  }
  assert_eq(
    @async_computations.ScheduledTriggerStatus::from_db_string("bogus_status"),
    None,
  )
  assert_true(
    !@async_computations.ScheduledTriggerStatus::Pending.is_terminal(),
  )
  assert_true(!@async_computations.ScheduledTriggerStatus::Leased.is_terminal())
  assert_true(@async_computations.ScheduledTriggerStatus::Fired.is_terminal())
  assert_true(
    @async_computations.ScheduledTriggerStatus::Cancelled.is_terminal(),
  )
  assert_true(
    @async_computations.ScheduledTriggerStatus::StaleFenceSkipped.is_terminal(),
  )
  assert_true(
    @async_computations.ScheduledTriggerStatus::DeadLetter.is_terminal(),
  )

  let all_kinds : Array[@async_computations.ScheduledTriggerKind] = [
    Spec,
    RealTime,
    ExternalProcessTimeout,
  ]
  for k in all_kinds {
    assert_eq(
      @async_computations.ScheduledTriggerKind::from_db_string(k.to_db_string()),
      Some(k),
    )
  }
  assert_eq(
    @async_computations.ScheduledTriggerKind::from_db_string("unknown_kind"),
    None,
  )

  // 3. `PlanDriven` blind set-update preservation (`D-03`: requires_full_old_record => false)
  // AND updating unrelated column `note` on an ALREADY-FIRED host must NOT resurrect trigger!
  let schema = build_hold_trigger_schema()
  let clock = @runtime.ManualClock::new(initial_ms=1000L)
  let spy = SqlSpyDriver::new(driver)
  let spy_drv : &@driver.DatabaseDriver = spy
  let trig_engine = @async_computations.ScheduledTriggerEngine::new(
    schema,
    clock~,
  )
  let controller = @runtime.Controller::new(schema, spy_drv, clock~)
  trig_engine.attach(controller)
  controller.register_action("UpdateHoldNote", async fn(wctx, ictx) {
    let hid = match ictx.payload.get("id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let note = match ictx.payload.get("note") {
      Some(v) => v
      None => @driver.SqlValue::Null
    }
    let _ = wctx.update_fact(
      "Hold",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(hid)),
      Map([("note", note)]),
    )
  })
  controller.setup()
  // Second setup must be idempotent
  controller.setup()

  let _ = controller.create_fact(
    "Hold",
    Map([
      ("id", @driver.SqlValue::Text("h1")),
      ("account_id", @driver.SqlValue::Text("a1")),
      ("status", @driver.SqlValue::Text("active")),
      ("held_amount", @driver.SqlValue::Decimal(st_dec("25.00"))),
      ("due_at_ms", @driver.SqlValue::Int(5000L)),
      ("fence", @driver.SqlValue::Int(1L)),
      ("note", @driver.SqlValue::Text("v1")),
    ]),
  )

  // Clear spy log and update ONLY unrelated column `note` (not in live_old_columns)
  spy.select_sqls.clear()
  let _ = controller.dispatch(
    "UpdateHoldNote",
    @runtime.InteractionContext::new(
      payload=Map([
        ("id", @driver.SqlValue::Text("h1")),
        ("note", @driver.SqlValue::Text("v2")),
      ]),
    ),
  )
  // Verify ZERO pre-update SELECT on "Hold" table (blind set-update preserved!)
  for sql in spy.select_sqls {
    assert_true(!sql.contains("\"Hold\""))
  }
  // Verify pending trigger payload was refreshed without duplicating row
  let t1 = trig_engine
    .find_trigger_by_key(driver, "spec:expire_hold:h1")
    .unwrap()
  assert_eq(t1.status, @async_computations.ScheduledTriggerStatus::Pending)
  assert_eq(json_obj_get_string(t1.payload, "note"), Some("v2"))

  // Drain at t = 5000 -> fires
  let outcomes = @async_computations.drain_due_triggers(
    controller,
    now_ms=Some(5000L),
  )
  assert_eq(outcomes.length(), 1)
  match outcomes[0] {
    @async_computations.DrainTriggerOutcome::Fired(record_id~, ..) =>
      assert_eq(record_id, "h1")
    other => abort("expected Fired, got " + Debug::to_repr(other).to_string())
  }
  let t1_fired = trig_engine
    .find_trigger_by_key(driver, "spec:expire_hold:h1")
    .unwrap()
  assert_eq(t1_fired.status, @async_computations.ScheduledTriggerStatus::Fired)

  // Updating `note` AFTER firing must NOT resurrect trigger to `Pending`
  let _ = controller.dispatch(
    "UpdateHoldNote",
    @runtime.InteractionContext::new(
      payload=Map([
        ("id", @driver.SqlValue::Text("h1")),
        ("note", @driver.SqlValue::Text("v3-after-fired")),
      ]),
    ),
  )
  let t1_still_fired = trig_engine
    .find_trigger_by_key(driver, "spec:expire_hold:h1")
    .unwrap()
  assert_eq(
    t1_still_fired.status,
    @async_computations.ScheduledTriggerStatus::Fired,
  )

  // 4. Corrupt status / kind in DB fails closed (unknown = failure)
  let d = driver.dialect()
  let bad_sql = "UPDATE " +
    d.quote_identifier("_ScheduledTrigger_") +
    " SET " +
    d.quote_identifier("status") +
    " = " +
    d.placeholder(1) +
    " WHERE " +
    d.quote_identifier("id") +
    " = " +
    d.placeholder(2)
  let _ = driver.execute(bad_sql, [
    @driver.SqlValue::Text("corrupt_unknown_status"),
    @driver.SqlValue::Int(t1_still_fired.id),
  ])
  let corrupt_failed = try {
    let _ = trig_engine.find_trigger(driver, t1_still_fired.id)
    false
  } catch {
    @async_computations.AsyncError::Storage(_) => true
    _ => false
  }
  assert_true(corrupt_failed)
}

///|
async fn run_c02_02_tx_lifecycle_redaction_and_rollback_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let schema = build_hold_trigger_schema()
  let clock = @runtime.ManualClock::new(initial_ms=2000L)
  let trig_engine = @async_computations.ScheduledTriggerEngine::new(
    schema,
    clock~,
  )
  let fail_once_hook : FailingOnceBeforeCommitHook = { remaining_failures: 0, }
  let controller = @runtime.Controller::new(schema, driver, clock~)
  trig_engine.attach(controller)
  controller.register_hook(fail_once_hook)

  controller.register_action("CreateHold", async fn(wctx, ictx) {
    let _ = wctx.create_fact("Hold", ictx.payload)
  })
  controller.register_action("CreateHoldFailing", async fn(wctx, ictx) {
    let _ = wctx.create_fact("Hold", ictx.payload)
    raise @runtime.RuntimeError::ActionFailed(
      interaction="CreateHoldFailing",
      message="forced mid-tx failure",
    )
  })
  controller.register_action("CreateHoldFailAfterDispatch", async fn(
    wctx,
    ictx,
  ) {
    let _ = wctx.create_fact("Hold", ictx.payload)
  })
  controller.register_after_dispatch("CreateHoldFailAfterDispatch", fn(
    _ctx,
  ) raise {
    raise @runtime.RuntimeError::ActionFailed(
      interaction="CreateHoldFailAfterDispatch",
      message="forced after_dispatch failure",
    )
  })
  controller.setup()

  // 1. Create matching Hold with @secret api_token -> trigger registered, @secret stripped
  let _ = controller.dispatch(
    "CreateHold",
    @runtime.InteractionContext::new(
      payload=Map([
        ("id", @driver.SqlValue::Text("h_ok")),
        ("account_id", @driver.SqlValue::Text("a1")),
        ("status", @driver.SqlValue::Text("active")),
        ("held_amount", @driver.SqlValue::Decimal(st_dec("15.00"))),
        ("due_at_ms", @driver.SqlValue::Int(6000L)),
        ("fence", @driver.SqlValue::Int(1L)),
        ("note", @driver.SqlValue::Text("hold-note")),
        ("api_token", @driver.SqlValue::Text("sk_super_secret_999")),
      ]),
    ),
  )
  let t_ok = trig_engine
    .find_trigger_by_key(driver, "spec:expire_hold:h_ok")
    .unwrap()
  assert_eq(t_ok.status, @async_computations.ScheduledTriggerStatus::Pending)
  assert_eq(t_ok.due_at_ms, 6000L)
  assert_eq(t_ok.generation_fence, 1L)
  assert_true(!t_ok.payload.stringify().contains("sk_super_secret_999"))
  assert_true(!t_ok.payload.stringify().contains("api_token"))

  // 2. Refresh due_at_ms & fence -> idempotent upsert on same row (count remains 1)
  let _ = controller.update_fact(
    "Hold",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("h_ok")),
    Map([
      ("due_at_ms", @driver.SqlValue::Int(9500L)),
      ("fence", @driver.SqlValue::Int(2L)),
    ]),
  )
  let all_after_refresh = trig_engine.list_triggers(driver)
  assert_eq(all_after_refresh.length(), 1)
  assert_eq(all_after_refresh[0].due_at_ms, 9500L)
  assert_eq(all_after_refresh[0].generation_fence, 2L)
  assert_eq(
    all_after_refresh[0].status,
    @async_computations.ScheduledTriggerStatus::Pending,
  )

  // 3. Leave match_exp -> cancelled; re-enter match_exp -> pending again
  let _ = controller.update_fact(
    "Hold",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("h_ok")),
    Map([("status", @driver.SqlValue::Text("settled"))]),
  )
  assert_eq(
    trig_engine.find_trigger_by_key(driver, "spec:expire_hold:h_ok").unwrap().status,
    @async_computations.ScheduledTriggerStatus::Cancelled,
  )
  let _ = controller.update_fact(
    "Hold",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("h_ok")),
    Map([("status", @driver.SqlValue::Text("active"))]),
  )
  assert_eq(
    trig_engine.find_trigger_by_key(driver, "spec:expire_hold:h_ok").unwrap().status,
    @async_computations.ScheduledTriggerStatus::Pending,
  )

  // 4. Clear due_at_ms to NULL -> cancelled; set due_at_ms back -> pending; Delete host -> cancelled
  let _ = controller.update_fact(
    "Hold",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("h_ok")),
    Map([("due_at_ms", @driver.SqlValue::Null)]),
  )
  assert_eq(
    trig_engine.find_trigger_by_key(driver, "spec:expire_hold:h_ok").unwrap().status,
    @async_computations.ScheduledTriggerStatus::Cancelled,
  )
  let _ = controller.update_fact(
    "Hold",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("h_ok")),
    Map([("due_at_ms", @driver.SqlValue::Int(12000L))]),
  )
  assert_eq(
    trig_engine.find_trigger_by_key(driver, "spec:expire_hold:h_ok").unwrap().status,
    @async_computations.ScheduledTriggerStatus::Pending,
  )
  let _ = controller.delete_fact(
    "Hold",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("h_ok")),
  )
  assert_eq(
    trig_engine.find_trigger_by_key(driver, "spec:expire_hold:h_ok").unwrap().status,
    @async_computations.ScheduledTriggerStatus::Cancelled,
  )

  // 5. Rollback atomicity: mid-tx action failure, after_dispatch failure, and SAVEPOINT rollback
  let fail1 = try {
    let _ = controller.dispatch(
      "CreateHoldFailing",
      @runtime.InteractionContext::new(
        payload=Map([
          ("id", @driver.SqlValue::Text("h_fail_act")),
          ("account_id", @driver.SqlValue::Text("a1")),
          ("status", @driver.SqlValue::Text("active")),
          ("held_amount", @driver.SqlValue::Decimal(st_dec("10.00"))),
          ("due_at_ms", @driver.SqlValue::Int(7000L)),
        ]),
      ),
    )
    false
  } catch {
    _ => true
  }
  assert_true(fail1)
  assert_eq(
    trig_engine.find_trigger_by_key(driver, "spec:expire_hold:h_fail_act"),
    None,
  )

  let fail2 = try {
    let _ = controller.dispatch(
      "CreateHoldFailAfterDispatch",
      @runtime.InteractionContext::new(
        payload=Map([
          ("id", @driver.SqlValue::Text("h_fail_ad")),
          ("account_id", @driver.SqlValue::Text("a1")),
          ("status", @driver.SqlValue::Text("active")),
          ("held_amount", @driver.SqlValue::Decimal(st_dec("10.00"))),
          ("due_at_ms", @driver.SqlValue::Int(7000L)),
        ]),
      ),
    )
    false
  } catch {
    _ => true
  }
  assert_true(fail2)
  assert_eq(
    trig_engine.find_trigger_by_key(driver, "spec:expire_hold:h_fail_ad"),
    None,
  )

  // BusinessTransactionScope SAVEPOINT partial rollback: rolled-back sub-dispatch leaves 0 trigger rows
  let _ = controller.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(
      name="bt_timer_sp",
      on_dispatch_error=@runtime.BusinessTransactionOnDispatchError::Continue,
    ),
    async fn(scope) {
      let _ = scope.dispatch(
        "CreateHold",
        @runtime.InteractionContext::new(
          payload=Map([
            ("id", @driver.SqlValue::Text("h_sp_ok")),
            ("account_id", @driver.SqlValue::Text("a1")),
            ("status", @driver.SqlValue::Text("active")),
            ("held_amount", @driver.SqlValue::Decimal(st_dec("5.00"))),
            ("due_at_ms", @driver.SqlValue::Int(8000L)),
          ]),
        ),
      )
      let _ = try {
        let _ = scope.dispatch(
          "CreateHoldFailing",
          @runtime.InteractionContext::new(
            payload=Map([
              ("id", @driver.SqlValue::Text("h_sp_fail")),
              ("account_id", @driver.SqlValue::Text("a1")),
              ("status", @driver.SqlValue::Text("active")),
              ("held_amount", @driver.SqlValue::Decimal(st_dec("5.00"))),
              ("due_at_ms", @driver.SqlValue::Int(8000L)),
            ]),
          ),
        )
      } catch {
        _ => ()
      }
    },
  )
  assert_true(
    trig_engine.find_trigger_by_key(driver, "spec:expire_hold:h_sp_ok")
    is Some(_),
  )
  assert_eq(
    trig_engine.find_trigger_by_key(driver, "spec:expire_hold:h_sp_fail"),
    None,
  )

  // 6. Transient before_commit 40001 retry commits cleanly with exactly 1 row
  fail_once_hook.remaining_failures = 1
  let _ = controller.dispatch(
    "CreateHold",
    @runtime.InteractionContext::new(
      payload=Map([
        ("id", @driver.SqlValue::Text("h_retry_ok")),
        ("account_id", @driver.SqlValue::Text("a1")),
        ("status", @driver.SqlValue::Text("active")),
        ("held_amount", @driver.SqlValue::Decimal(st_dec("9.00"))),
        ("due_at_ms", @driver.SqlValue::Int(8500L)),
      ]),
    ),
  )
  assert_eq(fail_once_hook.remaining_failures, 0)
  assert_true(
    trig_engine.find_trigger_by_key(driver, "spec:expire_hold:h_retry_ok")
    is Some(_),
  )
}

///|
async fn run_c02_03_drain_patches_propagation_stale_fence_and_maintenance_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let schema = build_hold_trigger_schema()
  let clock = @runtime.ManualClock::new(initial_ms=1000L)
  let trig_engine = @async_computations.ScheduledTriggerEngine::new(
    schema,
    clock~,
    max_retries=1,
    retry_backoff_ms=500L,
  )
  let outbox_engine = @async_computations.OutboxEngine::new(schema, clock~)
  let sum_handle = HoldTotalSummationHandle::new()
  let controller = @runtime.Controller::new(schema, driver, clock~)
  controller.register_computation(sum_handle)
  trig_engine.attach(controller)
  outbox_engine.attach(controller)
  controller.setup()

  let _ = controller.create_fact(
    "Account",
    Map([
      ("id", @driver.SqlValue::Text("acc1")),
      ("name", @driver.SqlValue::Text("Alice")),
    ]),
  )
  let _ = controller.create_fact(
    "Hold",
    Map([
      ("id", @driver.SqlValue::Text("h_due")),
      ("account_id", @driver.SqlValue::Text("acc1")),
      ("status", @driver.SqlValue::Text("active")),
      ("held_amount", @driver.SqlValue::Decimal(st_dec("40.50"))),
      ("due_at_ms", @driver.SqlValue::Int(5000L)),
      ("fence", @driver.SqlValue::Int(1L)),
      ("note", @driver.SqlValue::Text("auto-release-quota")),
    ]),
  )
  let _ = controller.create_fact(
    "Hold",
    Map([
      ("id", @driver.SqlValue::Text("h_future")),
      ("account_id", @driver.SqlValue::Text("acc1")),
      ("status", @driver.SqlValue::Text("active")),
      ("held_amount", @driver.SqlValue::Decimal(st_dec("10.25"))),
      ("due_at_ms", @driver.SqlValue::Int(9000L)),
      ("fence", @driver.SqlValue::Int(1L)),
    ]),
  )
  let _ = controller.create_fact(
    "Hold",
    Map([
      ("id", @driver.SqlValue::Text("h_stale")),
      ("account_id", @driver.SqlValue::Text("acc1")),
      ("status", @driver.SqlValue::Text("active")),
      ("held_amount", @driver.SqlValue::Decimal(st_dec("20.00"))),
      ("due_at_ms", @driver.SqlValue::Int(4500L)),
      ("fence", @driver.SqlValue::Int(1L)),
    ]),
  )

  // Verify initial downstream Summation = 40.50 + 10.25 + 20.00 = 70.75
  let acc_before = controller
    .find_one(
      "Account",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("acc1")),
    )
    .unwrap()
  assert_eq(
    acc_before.get("total_held"),
    Some(@driver.SqlValue::Decimal(st_dec("70.75"))),
  )

  // Simulate stale trigger row for `h_stale`: bump host `fence` directly in DB
  // without updating `_ScheduledTrigger_` so trigger still expects fence=1 while host has fence=2!
  let d = driver.dialect()
  let bump_sql = "UPDATE " +
    d.quote_identifier("Hold") +
    " SET " +
    d.quote_identifier("fence") +
    " = " +
    d.placeholder(1) +
    " WHERE " +
    d.quote_identifier("id") +
    " = " +
    d.placeholder(2)
  let _ = driver.execute(bump_sql, [
    @driver.SqlValue::Int(2L),
    @driver.SqlValue::Text("h_stale"),
  ])

  // At t = 4000, nothing is due yet
  let early = trig_engine.drain_due_triggers(controller, now_ms=Some(4000L))
  assert_eq(early.length(), 0)

  // At t = 5000, `h_stale` (due 4500) -> StaleFenceSkipped (0 side effects);
  // `h_due` (due 5000) -> Fired (patches applied, Account.total_held updated, cascading _Outbox_ written);
  // `h_future` (due 9000) -> untouched Pending!
  clock.set(5000L)
  let outcomes = trig_engine.drain_due_triggers(controller)
  assert_eq(outcomes.length(), 2)
  match outcomes[0] {
    @async_computations.DrainTriggerOutcome::StaleFenceSkipped(
      record_id~,
      expected_fence~,
      actual_fence~,
      ..
    ) => {
      assert_eq(record_id, "h_stale")
      assert_eq(expected_fence, 1L)
      assert_eq(actual_fence, Some(2L))
    }
    other =>
      abort(
        "expected StaleFenceSkipped for h_stale, got " +
        Debug::to_repr(other).to_string(),
      )
  }
  match outcomes[1] {
    @async_computations.DrainTriggerOutcome::Fired(
      record_id~,
      mutation_count~,
      ..
    ) => {
      assert_eq(record_id, "h_due")
      assert_true(mutation_count >= 2)
    }
    other =>
      abort(
        "expected Fired for h_due, got " + Debug::to_repr(other).to_string(),
      )
  }

  // Verify `h_stale` was NOT modified (zero side effects!)
  let h_stale_rec = controller
    .find_one(
      "Hold",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("h_stale")),
    )
    .unwrap()
  assert_eq(h_stale_rec.get("status"), Some(@driver.SqlValue::Text("active")))
  assert_eq(
    h_stale_rec.get("held_amount"),
    Some(@driver.SqlValue::Decimal(st_dec("20.00"))),
  )
  assert_eq(h_stale_rec.get("fire_count"), Some(@driver.SqlValue::Int(0L)))

  // Verify `h_due` patches applied cleanly
  let h_due_rec = controller
    .find_one(
      "Hold",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("h_due")),
    )
    .unwrap()
  assert_eq(h_due_rec.get("status"), Some(@driver.SqlValue::Text("expired")))
  assert_eq(
    h_due_rec.get("held_amount"),
    Some(@driver.SqlValue::Decimal(st_dec("0.00"))),
  )
  assert_eq(
    h_due_rec.get("released_amount"),
    Some(@driver.SqlValue::Decimal(st_dec("40.50"))),
  )
  assert_eq(h_due_rec.get("fire_count"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(h_due_rec.get("expired_at_ms"), Some(@driver.SqlValue::Int(5000L)))
  assert_eq(
    h_due_rec.get("note"),
    Some(@driver.SqlValue::Text("auto-release-quota")),
  )

  // Verify downstream `Summation` propagated: 70.75 - 40.50 = 30.25!
  let acc_after = controller
    .find_one(
      "Account",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("acc1")),
    )
    .unwrap()
  assert_eq(
    acc_after.get("total_held"),
    Some(@driver.SqlValue::Decimal(st_dec("30.25"))),
  )

  // Verify cascading `_Outbox_` entry committed in the same transaction!
  let ob_entries = outbox_engine.list_entries(
    driver,
    topic=Some("holds.expired"),
  )
  assert_eq(ob_entries.length(), 1)
  assert_eq(ob_entries[0].record_id, "h_due")
  assert_eq(
    json_obj_get_string(ob_entries[0].payload, "released_amount"),
    Some("40.50"),
  )

  // Verify `h_future` is still pending and cancel_trigger works
  assert_eq(
    trig_engine
    .find_trigger_by_key(driver, "spec:expire_hold:h_future")
    .unwrap().status,
    @async_computations.ScheduledTriggerStatus::Pending,
  )
  assert_true(
    trig_engine.cancel_trigger(
      driver,
      "spec:expire_hold:h_future",
      now_ms=Some(5100L),
    ),
  )
  assert_eq(
    trig_engine
    .find_trigger_by_key(driver, "spec:expire_hold:h_future")
    .unwrap().status,
    @async_computations.ScheduledTriggerStatus::Cancelled,
  )

  // Verify cleanup_terminal_triggers rejects non-terminal status & cleans terminal rows
  let non_term_rejected = try {
    let _ = trig_engine.cleanup_terminal_triggers(driver, statuses=[
      @async_computations.ScheduledTriggerStatus::Pending,
    ])
    false
  } catch {
    @async_computations.AsyncError::InvalidConfiguration(_) => true
    _ => false
  }
  assert_true(non_term_rejected)

  let cleaned = trig_engine.cleanup_terminal_triggers(
    driver,
    older_than_ms=Some(0L),
    now_ms=Some(6000L),
  )
  assert_eq(cleaned, 3L)
  assert_eq(trig_engine.list_triggers(driver).length(), 0)
}

///|
async fn run_c02_04_target_interaction_and_event_source_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let job = @core.Entity::new("Job", properties=[
    @core.Property::string("status"),
    @core.Property::new(
      "due_at_ms",
      @core.PropertyKind::Scalar(@core.ScalarType::Timestamp),
    ),
    @core.Property::new(
      "fence",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
    ),
    @core.Property::string("tag"),
    @core.Property::new(
      "amount",
      @core.PropertyKind::Scalar(
        @core.ScalarType::Decimal(precision=10, scale=2),
      ),
    ),
  ])
  let timeout_event_entity = @core.Entity::new("JobTimeoutEvent", properties=[
    @core.Property::string("record_id"),
    @core.Property::string("tag"),
    @core.Property::new(
      "generation_fence",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
    ),
  ])
  let expire_interaction = @core.Interaction::new(
    name="ExpireJobInteraction",
    action=@core.Action::new("expire_job_act", kind=@core.ActionKind::Update),
    visibility=@core.InteractionVisibility::Public,
  )
  let timeout_es = @core.EventSource::new("JobTimedOut", "JobTimeoutEvent")
  let trig_inter = @core.ScheduledTriggerSpec::new(
    name="trig_job_interaction",
    host_entity="Job",
    due_at_property="due_at_ms",
    fence_property=Some("fence"),
    match_exp=Some(
      @core.BoolExp::atom(
        "status",
        @core.MatchOp::Eq(Json::string("queued_inter")),
      ),
    ),
    target_interaction=Some("ExpireJobInteraction"),
    payload_fields=["tag"],
  )
  let trig_es = @core.ScheduledTriggerSpec::new(
    name="trig_job_event_source",
    host_entity="Job",
    due_at_property="due_at_ms",
    fence_property=Some("fence"),
    match_exp=Some(
      @core.BoolExp::atom(
        "status",
        @core.MatchOp::Eq(Json::string("queued_es")),
      ),
    ),
    target_event_source=Some("JobTimedOut"),
    payload_fields=["tag"],
  )
  let outbox_es = @core.OutboxSpec::new(
    name="ob_timeout_es",
    topic="jobs.timeout_events",
    source_record="JobTimeoutEvent",
    mutation_types=[@core.MutationEventKind::Create],
  )
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "dispatch_timers",
      entities=[job, timeout_event_entity],
      interactions=[expire_interaction],
      event_sources=[timeout_es],
      scheduled_triggers=[trig_inter, trig_es],
      outboxes=[outbox_es],
    ),
  ])

  let clock = @runtime.ManualClock::new(initial_ms=1000L)
  let trig_engine = @async_computations.ScheduledTriggerEngine::new(
    schema,
    clock~,
    max_retries=1,
    retry_backoff_ms=250L,
  )
  let outbox_engine = @async_computations.OutboxEngine::new(schema, clock~)
  let controller = @runtime.Controller::new(schema, driver, clock~)
  trig_engine.attach(controller)
  outbox_engine.attach(controller)

  let mut fail_next_interaction = false
  let mut dispatch_count = 0
  controller.register_action("ExpireJobInteraction", async fn(wctx, ictx) {
    dispatch_count = dispatch_count + 1
    if fail_next_interaction {
      raise @runtime.RuntimeError::ActionFailed(
        interaction="ExpireJobInteraction",
        message="simulated downstream interaction failure",
      )
    }
    let rid = match ictx.payload.get("record_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => abort("missing record_id in trigger interaction payload")
    }
    let tag = match ictx.payload.get("tag") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let _ = wctx.update_fact(
      "Job",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
      Map([
        ("status", @driver.SqlValue::Text("expired_by_inter")),
        ("tag", @driver.SqlValue::Text(tag + ":done")),
      ]),
    )
  })
  controller.setup()

  // 1. `target_interaction` (N-03: non-nested tx on SQLite & zero self-deadlock on PG)
  let _ = controller.create_fact(
    "Job",
    Map([
      ("id", @driver.SqlValue::Text("j1")),
      ("status", @driver.SqlValue::Text("queued_inter")),
      ("due_at_ms", @driver.SqlValue::Int(3000L)),
      ("fence", @driver.SqlValue::Int(1L)),
      ("tag", @driver.SqlValue::Text("alpha")),
      ("amount", @driver.SqlValue::Decimal(st_dec("12.00"))),
    ]),
  )
  // 2. `target_event_source` (N-03: creates JobTimeoutEvent + cascades to _Outbox_)
  let _ = controller.create_fact(
    "Job",
    Map([
      ("id", @driver.SqlValue::Text("j2")),
      ("status", @driver.SqlValue::Text("queued_es")),
      ("due_at_ms", @driver.SqlValue::Int(3000L)),
      ("fence", @driver.SqlValue::Int(7L)),
      ("tag", @driver.SqlValue::Text("beta")),
      ("amount", @driver.SqlValue::Decimal(st_dec("8.00"))),
    ]),
  )

  clock.set(3000L)
  let outcomes = @async_computations.drain_due_triggers(controller)
  assert_eq(outcomes.length(), 2)
  for o in outcomes {
    match o {
      @async_computations.DrainTriggerOutcome::Fired(..) => ()
      other => abort("expected Fired, got " + Debug::to_repr(other).to_string())
    }
  }
  assert_eq(dispatch_count, 1)
  let j1_after = controller
    .find_one("Job", @storage.MatchExp::Eq("id", @driver.SqlValue::Text("j1")))
    .unwrap()
  assert_eq(
    j1_after.get("status"),
    Some(@driver.SqlValue::Text("expired_by_inter")),
  )
  assert_eq(j1_after.get("tag"), Some(@driver.SqlValue::Text("alpha:done")))
  // Trigger row must end in `Fired`, NOT `Cancelled` (even though interaction left match_exp!)
  assert_eq(
    trig_engine
    .find_trigger_by_key(driver, "spec:trig_job_interaction:j1")
    .unwrap().status,
    @async_computations.ScheduledTriggerStatus::Fired,
  )

  let ev_rows = controller.find_records("JobTimeoutEvent")
  assert_eq(ev_rows.length(), 1)
  assert_eq(ev_rows[0].get("record_id"), Some(@driver.SqlValue::Text("j2")))
  assert_eq(ev_rows[0].get("tag"), Some(@driver.SqlValue::Text("beta")))
  assert_eq(ev_rows[0].get("generation_fence"), Some(@driver.SqlValue::Int(7L)))
  assert_eq(
    outbox_engine
    .list_entries(driver, topic=Some("jobs.timeout_events"))
    .length(),
    1,
  )
  assert_eq(
    trig_engine
    .find_trigger_by_key(driver, "spec:trig_job_event_source:j2")
    .unwrap().status,
    @async_computations.ScheduledTriggerStatus::Fired,
  )

  // 3. Failure backoff -> DeadLetter when target_interaction fails > max_retries (1)
  let _ = controller.create_fact(
    "Job",
    Map([
      ("id", @driver.SqlValue::Text("j_fail")),
      ("status", @driver.SqlValue::Text("queued_inter")),
      ("due_at_ms", @driver.SqlValue::Int(4000L)),
      ("fence", @driver.SqlValue::Int(1L)),
      ("tag", @driver.SqlValue::Text("err")),
      ("amount", @driver.SqlValue::Decimal(st_dec("1.00"))),
    ]),
  )
  fail_next_interaction = true
  clock.set(4000L)
  let f1 = trig_engine.drain_due_triggers(controller)
  assert_eq(f1.length(), 1)
  match f1[0] {
    @async_computations.DrainTriggerOutcome::FailedRetry(
      attempts~,
      next_due_at_ms~,
      ..
    ) => {
      assert_eq(attempts, 1)
      assert_eq(next_due_at_ms, 4250L)
    }
    other =>
      abort("expected FailedRetry, got " + Debug::to_repr(other).to_string())
  }
  // Not due at 4200
  assert_eq(
    trig_engine.drain_due_triggers(controller, now_ms=Some(4200L)).length(),
    0,
  )
  // Second failure at 4250 exceeds max_retries=1 -> DeadLetter
  let f2 = trig_engine.drain_due_triggers(controller, now_ms=Some(4250L))
  assert_eq(f2.length(), 1)
  match f2[0] {
    @async_computations.DrainTriggerOutcome::MovedToDeadLetter(attempts~, ..) =>
      assert_eq(attempts, 2)
    other =>
      abort(
        "expected MovedToDeadLetter, got " + Debug::to_repr(other).to_string(),
      )
  }
  assert_eq(
    trig_engine
    .find_trigger_by_key(driver, "spec:trig_job_interaction:j_fail")
    .unwrap().status,
    @async_computations.ScheduledTriggerStatus::DeadLetter,
  )
}

///|
async fn run_c02_05_realtime_dual_clock_paths_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let sub_entity = @core.Entity::new("Subscription", properties=[
    @core.Property::string(
      "stage",
      default_value=Some(@core.DefaultValueSpec::Literal(Json::string("init"))),
    ),
    @core.Property::new(
      "trial_end_ms",
      @core.PropertyKind::Scalar(@core.ScalarType::Timestamp),
    ),
    @core.Property::new(
      "grace_end_ms",
      @core.PropertyKind::Scalar(@core.ScalarType::Timestamp),
    ),
    @core.Property::new(
      "fence",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      default_value=Some(@core.DefaultValueSpec::Literal(Json::number(1.0))),
    ),
    @core.Property::new(
      "cancelled",
      @core.PropertyKind::Scalar(@core.ScalarType::Boolean),
      default_value=Some(@core.DefaultValueSpec::Literal(Json::boolean(false))),
    ),
  ])
  let outbox_stage = @core.OutboxSpec::new(
    name="ob_sub_stage",
    topic="subs.stage_changed",
    source_record="Subscription",
    mutation_types=[@core.MutationEventKind::Update],
    payload_fields=["stage"],
  )
  let schema = @core.Schema::compile([
    @core.SchemaModule::new("rt_timers", entities=[sub_entity], outboxes=[
      outbox_stage,
    ]),
  ])

  let clock = @runtime.ManualClock::new(initial_ms=1000L)
  let rt_handle = SubscriptionRealTimeHandle::new()
  let trig_engine = @async_computations.ScheduledTriggerEngine::new(
    schema,
    clock~,
  )
  let outbox_engine = @async_computations.OutboxEngine::new(schema, clock~)
  let controller = @runtime.Controller::new(schema, driver, clock~)
  controller.register_computation(rt_handle)
  trig_engine.attach(controller)
  outbox_engine.attach(controller)
  controller.setup()

  // Path A: ManualClock advance (effective_now == controller.now_ms())
  let _ = controller.create_fact(
    "Subscription",
    Map([
      ("id", @driver.SqlValue::Text("sub_clock")),
      ("trial_end_ms", @driver.SqlValue::Int(5000L)),
      ("grace_end_ms", @driver.SqlValue::Int(9000L)),
      ("fence", @driver.SqlValue::Int(1L)),
      ("cancelled", @driver.SqlValue::Bool(false)),
    ]),
  )
  assert_eq(
    controller
    .find_one(
      "Subscription",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sub_clock")),
    )
    .unwrap()
    .get("stage"),
    Some(@driver.SqlValue::Text("trial")),
  )
  let rt_t1 = trig_engine
    .find_trigger_by_key(driver, "realtime:Subscription.stage:sub_clock")
    .unwrap()
  assert_eq(
    rt_t1.trigger_kind,
    @async_computations.ScheduledTriggerKind::RealTime,
  )
  assert_eq(rt_t1.due_at_ms, 5000L)
  assert_eq(rt_t1.status, @async_computations.ScheduledTriggerStatus::Pending)

  // Advance ManualClock to 5000 -> transitions trial -> grace AND re-arms timer for 9000!
  clock.set(5000L)
  let o_a1 = @async_computations.drain_due_triggers(controller)
  assert_eq(o_a1.length(), 1)
  assert_eq(
    controller
    .find_one(
      "Subscription",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sub_clock")),
    )
    .unwrap()
    .get("stage"),
    Some(@driver.SqlValue::Text("grace")),
  )
  let rt_t2 = trig_engine
    .find_trigger_by_key(driver, "realtime:Subscription.stage:sub_clock")
    .unwrap()
  assert_eq(rt_t2.status, @async_computations.ScheduledTriggerStatus::Pending)
  assert_eq(rt_t2.due_at_ms, 9000L)

  // Advance ManualClock to 9000 -> transitions grace -> expired, trigger stays Fired
  clock.set(9000L)
  let o_a2 = @async_computations.drain_due_triggers(controller)
  assert_eq(o_a2.length(), 1)
  assert_eq(
    controller
    .find_one(
      "Subscription",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sub_clock")),
    )
    .unwrap()
    .get("stage"),
    Some(@driver.SqlValue::Text("expired")),
  )
  assert_eq(
    trig_engine
    .find_trigger_by_key(driver, "realtime:Subscription.stage:sub_clock")
    .unwrap().status,
    @async_computations.ScheduledTriggerStatus::Fired,
  )

  // Path B: Explicit `now_ms=Some(...)` while ManualClock stays FIXED at 10000L (`D-09`, `N-02`)!
  clock.set(10000L)
  let _ = controller.create_fact(
    "Subscription",
    Map([
      ("id", @driver.SqlValue::Text("sub_explicit")),
      ("trial_end_ms", @driver.SqlValue::Int(15000L)),
      ("grace_end_ms", @driver.SqlValue::Int(20000L)),
      ("fence", @driver.SqlValue::Int(1L)),
      ("cancelled", @driver.SqlValue::Bool(false)),
    ]),
  )
  assert_eq(
    controller
    .find_one(
      "Subscription",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sub_explicit")),
    )
    .unwrap()
    .get("stage"),
    Some(@driver.SqlValue::Text("trial")),
  )
  // Clock is STILL 10000L; pass explicit `now_ms=Some(15000L)` -> must advance to grace & re-arm 20000L!
  let o_b1 = @async_computations.drain_due_triggers(
    controller,
    now_ms=Some(15000L),
  )
  assert_eq(o_b1.length(), 1)
  assert_eq(
    controller
    .find_one(
      "Subscription",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sub_explicit")),
    )
    .unwrap()
    .get("stage"),
    Some(@driver.SqlValue::Text("grace")),
  )
  let rt_b2 = trig_engine
    .find_trigger_by_key(driver, "realtime:Subscription.stage:sub_explicit")
    .unwrap()
  assert_eq(rt_b2.status, @async_computations.ScheduledTriggerStatus::Pending)
  assert_eq(rt_b2.due_at_ms, 20000L)

  // Clock is STILL 10000L; pass explicit `now_ms=Some(20000L)` -> must advance to expired + emit outbox!
  let o_b2 = @async_computations.drain_due_triggers(
    controller,
    now_ms=Some(20000L),
  )
  assert_eq(o_b2.length(), 1)
  assert_eq(
    controller
    .find_one(
      "Subscription",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sub_explicit")),
    )
    .unwrap()
    .get("stage"),
    Some(@driver.SqlValue::Text("expired")),
  )
  assert_eq(
    trig_engine
    .find_trigger_by_key(driver, "realtime:Subscription.stage:sub_explicit")
    .unwrap().status,
    @async_computations.ScheduledTriggerStatus::Fired,
  )

  // Cascading outbox entries were written for BOTH Path A and Path B transitions!
  let ob_stage = outbox_engine.list_entries(
    driver,
    topic=Some("subs.stage_changed"),
  )
  assert_true(ob_stage.length() >= 4)

  // Path C: `on_schedule_timer(..., cancel=true)` cancels pending timer atomically
  let _ = controller.create_fact(
    "Subscription",
    Map([
      ("id", @driver.SqlValue::Text("sub_cancel")),
      ("trial_end_ms", @driver.SqlValue::Int(25000L)),
      ("grace_end_ms", @driver.SqlValue::Int(30000L)),
      ("fence", @driver.SqlValue::Int(1L)),
      ("cancelled", @driver.SqlValue::Bool(false)),
    ]),
  )
  assert_eq(
    trig_engine
    .find_trigger_by_key(driver, "realtime:Subscription.stage:sub_cancel")
    .unwrap().status,
    @async_computations.ScheduledTriggerStatus::Pending,
  )
  let _ = controller.update_fact(
    "Subscription",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sub_cancel")),
    Map([("cancelled", @driver.SqlValue::Bool(true))]),
  )
  assert_eq(
    trig_engine
    .find_trigger_by_key(driver, "realtime:Subscription.stage:sub_cancel")
    .unwrap().status,
    @async_computations.ScheduledTriggerStatus::Cancelled,
  )
  assert_eq(
    @async_computations.drain_due_triggers(controller, now_ms=Some(35000L)).length(),
    0,
  )
}

///|
async fn run_c02_06_concurrent_drain_suite(
  driver : &@driver.DatabaseDriver,
  total_items : Int32,
  worker_count : Int32,
) -> Unit {
  let schema = build_hold_trigger_schema()
  let clock = @runtime.ManualClock::new(initial_ms=1000L)
  let trig_engine = @async_computations.ScheduledTriggerEngine::new(
    schema,
    clock~,
  )
  let controller = @runtime.Controller::new(schema, driver, clock~)
  trig_engine.attach(controller)
  controller.setup()

  // Seed `total_items` due Hold records
  for i = 0; i < total_items; i = i + 1 {
    let hid = "ch_" + i.to_string()
    let _ = controller.create_fact(
      "Hold",
      Map([
        ("id", @driver.SqlValue::Text(hid)),
        ("account_id", @driver.SqlValue::Text("acc_conc")),
        ("status", @driver.SqlValue::Text("active")),
        ("held_amount", @driver.SqlValue::Decimal(st_dec("1.00"))),
        ("due_at_ms", @driver.SqlValue::Int(2000L + i.to_int64())),
        ("fence", @driver.SqlValue::Int(1L)),
      ]),
    )
  }

  clock.set(5000L)
  let per_worker_fired : Array[Array[String]] = Array::makei(worker_count, fn(
    _,
  ) {
    []
  })
  @async.with_task_group(fn(group) {
    for w = 0; w < worker_count; w = w + 1 {
      let wid = w
      group.spawn_bg(async fn() {
        let owner = "timer-replica-" + wid.to_string()
        let mut keep_going = true
        while keep_going {
          let batch = @async_computations.drain_due_triggers(
            controller,
            now_ms=Some(5000L),
            limit=5,
            lease_owner=owner,
          )
          if batch.length() == 0 {
            keep_going = false
          } else {
            for o in batch {
              match o {
                @async_computations.DrainTriggerOutcome::Fired(record_id~, ..) =>
                  per_worker_fired[wid].push(record_id)
                other =>
                  abort(
                    "unexpected non-Fired outcome in concurrent drain: " +
                    Debug::to_repr(other).to_string(),
                  )
              }
            }
          }
        }
      })
    }
  })

  // Assert ZERO duplicates and ZERO lost triggers across all replicas!
  let seen : Map[String, Bool] = Map([])
  let mut total_fired = 0
  for list in per_worker_fired {
    for rid in list {
      assert_true(!seen.contains(rid))
      seen.set(rid, true)
      total_fired = total_fired + 1
    }
  }
  assert_eq(total_fired, total_items)

  // Assert every host has fire_count == 1 and status == "expired"
  for i = 0; i < total_items; i = i + 1 {
    let hid = "ch_" + i.to_string()
    let rec = controller
      .find_one(
        "Hold",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(hid)),
      )
      .unwrap()
    assert_eq(rec.get("status"), Some(@driver.SqlValue::Text("expired")))
    assert_eq(rec.get("fire_count"), Some(@driver.SqlValue::Int(1L)))
  }

  // Part 2: Expired lease reclamation race (12 expired-lease triggers, 6 concurrent workers)
  let exp_count = 12
  for i = 0; i < exp_count; i = i + 1 {
    let hid = "exp_" + i.to_string()
    let _ = controller.create_fact(
      "Hold",
      Map([
        ("id", @driver.SqlValue::Text(hid)),
        ("account_id", @driver.SqlValue::Text("acc_conc")),
        ("status", @driver.SqlValue::Text("active")),
        ("held_amount", @driver.SqlValue::Decimal(st_dec("2.00"))),
        ("due_at_ms", @driver.SqlValue::Int(6000L)),
        ("fence", @driver.SqlValue::Int(1L)),
      ]),
    )
    // Simulate crashed worker holding an expired lease (`lease_expires_at_ms = 6500 <= 7000`)
    let d = driver.dialect()
    let upd_sql = "UPDATE " +
      d.quote_identifier("_ScheduledTrigger_") +
      " SET " +
      d.quote_identifier("status") +
      " = " +
      d.placeholder(1) +
      ", " +
      d.quote_identifier("lease_owner") +
      " = " +
      d.placeholder(2) +
      ", " +
      d.quote_identifier("lease_expires_at_ms") +
      " = " +
      d.placeholder(3) +
      " WHERE " +
      d.quote_identifier("trigger_key") +
      " = " +
      d.placeholder(4)
    let _ = driver.execute(upd_sql, [
      @driver.SqlValue::Text("leased"),
      @driver.SqlValue::Text("crashed-worker"),
      @driver.SqlValue::Int(6500L),
      @driver.SqlValue::Text("spec:expire_hold:" + hid),
    ])
  }

  // Explicit reclaim_expired_leases check on 1st half (reclaims all 12 back to pending?
  // No, test direct concurrent drain reclaiming expired leases atomically!)
  let race_workers = 6
  let race_fired : Array[Array[String]] = Array::makei(race_workers, fn(_) {
    []
  })
  @async.with_task_group(fn(group) {
    for w = 0; w < race_workers; w = w + 1 {
      let wid = w
      group.spawn_bg(async fn() {
        let owner = "reclaim-replica-" + wid.to_string()
        let mut keep_going = true
        while keep_going {
          let batch = @async_computations.drain_due_triggers(
            controller,
            now_ms=Some(7000L),
            limit=4,
            lease_owner=owner,
          )
          if batch.length() == 0 {
            keep_going = false
          } else {
            for o in batch {
              match o {
                @async_computations.DrainTriggerOutcome::Fired(record_id~, ..) =>
                  race_fired[wid].push(record_id)
                other =>
                  abort(
                    "unexpected outcome in expired lease race: " +
                    Debug::to_repr(other).to_string(),
                  )
              }
            }
          }
        }
      })
    }
  })

  let race_seen : Map[String, Bool] = Map([])
  let mut race_total = 0
  for list in race_fired {
    for rid in list {
      assert_true(!race_seen.contains(rid))
      race_seen.set(rid, true)
      race_total = race_total + 1
    }
  }
  assert_eq(race_total, exp_count)
  for i = 0; i < exp_count; i = i + 1 {
    let hid = "exp_" + i.to_string()
    let rec = controller
      .find_one(
        "Hold",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(hid)),
      )
      .unwrap()
    assert_eq(rec.get("fire_count"), Some(@driver.SqlValue::Int(1L)))
  }

  // Also test explicit `reclaim_expired_leases` API directly
  let _ = controller.create_fact(
    "Hold",
    Map([
      ("id", @driver.SqlValue::Text("exp_api")),
      ("account_id", @driver.SqlValue::Text("acc_conc")),
      ("status", @driver.SqlValue::Text("active")),
      ("held_amount", @driver.SqlValue::Decimal(st_dec("3.00"))),
      ("due_at_ms", @driver.SqlValue::Int(8000L)),
      ("fence", @driver.SqlValue::Int(1L)),
    ]),
  )
  let d = driver.dialect()
  let _ = driver.execute(
    "UPDATE " +
    d.quote_identifier("_ScheduledTrigger_") +
    " SET " +
    d.quote_identifier("status") +
    " = " +
    d.placeholder(1) +
    ", " +
    d.quote_identifier("lease_owner") +
    " = " +
    d.placeholder(2) +
    ", " +
    d.quote_identifier("lease_expires_at_ms") +
    " = " +
    d.placeholder(3) +
    " WHERE " +
    d.quote_identifier("trigger_key") +
    " = " +
    d.placeholder(4),
    [
      @driver.SqlValue::Text("leased"),
      @driver.SqlValue::Text("dead-worker"),
      @driver.SqlValue::Int(8100L),
      @driver.SqlValue::Text("spec:expire_hold:exp_api"),
    ],
  )
  assert_eq(trig_engine.reclaim_expired_leases(driver, now_ms=Some(8050L)), 0L)
  assert_eq(trig_engine.reclaim_expired_leases(driver, now_ms=Some(8100L)), 1L)
  assert_eq(
    trig_engine.find_trigger_by_key(driver, "spec:expire_hold:exp_api").unwrap().status,
    @async_computations.ScheduledTriggerStatus::Pending,
  )
}

///|
async test "[Q04-C02-01] ScheduledTrigger DDL, status/kind fail-closed, and PlanDriven blind update preservation on SQLite and real PostgreSQL" {
  let s = @driver.SqliteDriver::open_memory()
  let s_drv : &@driver.DatabaseDriver = s
  run_c02_01_ddl_status_and_plan_driven_suite(s_drv)
  s_drv.close()

  @driver.with_isolated_pg_db("q04_c02_01", async fn(pg) {
    let p_drv : &@driver.DatabaseDriver = pg
    run_c02_01_ddl_status_and_plan_driven_suite(p_drv)
  })
}

///|
async test "[Q04-C02-02] ScheduledTriggerSpec same-tx register/refresh/cancel/delete, @secret redaction, and rollback atomicity on SQLite and real PostgreSQL" {
  let s = @driver.SqliteDriver::open_memory()
  let s_drv : &@driver.DatabaseDriver = s
  run_c02_02_tx_lifecycle_redaction_and_rollback_suite(s_drv)
  s_drv.close()

  @driver.with_isolated_pg_db("q04_c02_02", async fn(pg) {
    let p_drv : &@driver.DatabaseDriver = pg
    run_c02_02_tx_lifecycle_redaction_and_rollback_suite(p_drv)
  })
}

///|
async test "[Q04-C02-03] drain_due_triggers on_due_patches Decimal quota release, downstream Summation, cascading Outbox, and StaleFenceSkipped on SQLite and real PostgreSQL" {
  let s = @driver.SqliteDriver::open_memory()
  let s_drv : &@driver.DatabaseDriver = s
  run_c02_03_drain_patches_propagation_stale_fence_and_maintenance_suite(s_drv)
  s_drv.close()

  @driver.with_isolated_pg_db("q04_c02_03", async fn(pg) {
    let p_drv : &@driver.DatabaseDriver = pg
    run_c02_03_drain_patches_propagation_stale_fence_and_maintenance_suite(
      p_drv,
    )
  })
}

///|
async test "[Q04-C02-04] ScheduledTriggerSpec target_interaction and target_event_source non-nested dispatch and retry/dead-letter on SQLite and real PostgreSQL" {
  let s = @driver.SqliteDriver::open_memory()
  let s_drv : &@driver.DatabaseDriver = s
  run_c02_04_target_interaction_and_event_source_suite(s_drv)
  s_drv.close()

  @driver.with_isolated_pg_db("q04_c02_04", async fn(pg) {
    let p_drv : &@driver.DatabaseDriver = pg
    run_c02_04_target_interaction_and_event_source_suite(p_drv)
  })
}

///|
async test "[Q04-C02-05] RealTime on_schedule_timer precision recompute via ManualClock and explicit now_ms=Some(...) on SQLite and real PostgreSQL" {
  let s = @driver.SqliteDriver::open_memory()
  let s_drv : &@driver.DatabaseDriver = s
  run_c02_05_realtime_dual_clock_paths_suite(s_drv)
  s_drv.close()

  @driver.with_isolated_pg_db("q04_c02_05", async fn(pg) {
    let p_drv : &@driver.DatabaseDriver = pg
    run_c02_05_realtime_dual_clock_paths_suite(p_drv)
  })
}

///|
async fn run_c02_adversarial_recurring_and_edge_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  // 1. Recurring timer whose `on_due_patches` advances `due_at_ms = due_at_ms + 3000` via ScalarExpr
  //    while `fire_count < 2`, then stops matching once `fire_count == 2` -> proves mark-fired-before-before_commit!
  let reminder = @core.Entity::new("Reminder", properties=[
    @core.Property::new(
      "due_at_ms",
      @core.PropertyKind::Scalar(@core.ScalarType::Timestamp),
    ),
    @core.Property::new(
      "fire_count",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      default_value=Some(@core.DefaultValueSpec::Literal(Json::number(0.0))),
    ),
    @core.Property::new(
      "fee",
      @core.PropertyKind::Scalar(
        @core.ScalarType::Decimal(precision=10, scale=2),
      ),
      default_value=Some(@core.DefaultValueSpec::Literal(Json::string("0.00"))),
    ),
  ])
  let recurring_spec = @core.ScheduledTriggerSpec::new(
    name="recurring_reminder",
    host_entity="Reminder",
    due_at_property="due_at_ms",
    match_exp=Some(
      @core.BoolExp::atom("fire_count", @core.MatchOp::Lt(Json::number(2.0))),
    ),
    on_due_patches=[
      @core.FieldPatchSpec::new(
        property="fire_count",
        expr=@core.FieldPatchExpr::IncrementInt(field="fire_count", delta=1L),
      ),
      @core.FieldPatchSpec::new(
        property="due_at_ms",
        expr=@core.FieldPatchExpr::Scalar(
          @core.ScalarExpr::Binary(
            op=@core.ScalarBinaryOp::Add,
            lhs=@core.ScalarExpr::Column("due_at_ms"),
            rhs=@core.ScalarExpr::IntLit(3000L),
          ),
        ),
      ),
      @core.FieldPatchSpec::new(
        property="fee",
        expr=@core.FieldPatchExpr::AddDecimal(
          field="fee",
          delta_expr=@core.FieldPatchExpr::DecimalLiteral(st_dec("1.25")),
        ),
      ),
    ],
  )
  // 2. Host entity with Subscription RealTime stale-fence & deleted-host guards
  let sub_entity = @core.Entity::new("Subscription", properties=[
    @core.Property::string(
      "stage",
      default_value=Some(@core.DefaultValueSpec::Literal(Json::string("init"))),
    ),
    @core.Property::new(
      "trial_end_ms",
      @core.PropertyKind::Scalar(@core.ScalarType::Timestamp),
    ),
    @core.Property::new(
      "grace_end_ms",
      @core.PropertyKind::Scalar(@core.ScalarType::Timestamp),
    ),
    @core.Property::new(
      "fence",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      default_value=Some(@core.DefaultValueSpec::Literal(Json::number(1.0))),
    ),
    @core.Property::new(
      "cancelled",
      @core.PropertyKind::Scalar(@core.ScalarType::Boolean),
      default_value=Some(@core.DefaultValueSpec::Literal(Json::boolean(false))),
    ),
  ])
  let schema = @core.Schema::compile([
    @core.SchemaModule::new("adv_timers", entities=[reminder, sub_entity], scheduled_triggers=[
      recurring_spec,
    ]),
  ])
  let clock = @runtime.ManualClock::new(initial_ms=1000L)
  let trig_engine = @async_computations.ScheduledTriggerEngine::new(
    schema,
    clock~,
  )
  let rt_handle = SubscriptionRealTimeHandle::new()
  let controller = @runtime.Controller::new(schema, driver, clock~)
  controller.register_computation(rt_handle)
  trig_engine.attach(controller)
  controller.setup()

  let _ = controller.create_fact(
    "Reminder",
    Map([
      ("id", @driver.SqlValue::Text("rem1")),
      ("due_at_ms", @driver.SqlValue::Int(5000L)),
    ]),
  )
  // Fire #1 at t = 5000 -> fire_count=1, due_at_ms=8000, fee=1.25, trigger RE-ARMED to Pending!
  let o1 = @async_computations.drain_due_triggers(
    controller,
    now_ms=Some(5000L),
  )
  assert_eq(o1.length(), 1)
  match o1[0] {
    @async_computations.DrainTriggerOutcome::Fired(record_id~, ..) =>
      assert_eq(record_id, "rem1")
    other =>
      abort("expected Fired #1, got " + Debug::to_repr(other).to_string())
  }
  let t_rearmed = trig_engine
    .find_trigger_by_key(driver, "spec:recurring_reminder:rem1")
    .unwrap()
  assert_eq(
    t_rearmed.status,
    @async_computations.ScheduledTriggerStatus::Pending,
  )
  assert_eq(t_rearmed.due_at_ms, 8000L)

  // Not due at 7999
  assert_eq(
    @async_computations.drain_due_triggers(controller, now_ms=Some(7999L)).length(),
    0,
  )

  // Fire #2 at t = 8000 -> fire_count=2 (leaves match_exp `fire_count < 2`), fee=2.50, trigger stays Fired!
  let o2 = @async_computations.drain_due_triggers(
    controller,
    now_ms=Some(8000L),
  )
  assert_eq(o2.length(), 1)
  let r_final = controller
    .find_one(
      "Reminder",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("rem1")),
    )
    .unwrap()
  assert_eq(r_final.get("fire_count"), Some(@driver.SqlValue::Int(2L)))
  assert_eq(r_final.get("due_at_ms"), Some(@driver.SqlValue::Int(11000L)))
  assert_eq(r_final.get("fee"), Some(@driver.SqlValue::Decimal(st_dec("2.50"))))
  assert_eq(
    trig_engine
    .find_trigger_by_key(driver, "spec:recurring_reminder:rem1")
    .unwrap().status,
    @async_computations.ScheduledTriggerStatus::Fired,
  )
  // Does not fire a 3rd time at 15000
  assert_eq(
    @async_computations.drain_due_triggers(controller, now_ms=Some(15000L)).length(),
    0,
  )

  // 2. RealTime stale fence & deleted host guards -> StaleFenceSkipped with zero side effects
  let _ = controller.create_fact(
    "Subscription",
    Map([
      ("id", @driver.SqlValue::Text("sub_stale")),
      ("trial_end_ms", @driver.SqlValue::Int(20000L)),
      ("grace_end_ms", @driver.SqlValue::Int(25000L)),
      ("fence", @driver.SqlValue::Int(1L)),
      ("cancelled", @driver.SqlValue::Bool(false)),
    ]),
  )
  let _ = controller.create_fact(
    "Subscription",
    Map([
      ("id", @driver.SqlValue::Text("sub_deleted")),
      ("trial_end_ms", @driver.SqlValue::Int(20000L)),
      ("grace_end_ms", @driver.SqlValue::Int(25000L)),
      ("fence", @driver.SqlValue::Int(1L)),
      ("cancelled", @driver.SqlValue::Bool(false)),
    ]),
  )
  // Directly bump fence on `sub_stale` and delete `sub_deleted` in DB (simulating concurrent race)
  let d = driver.dialect()
  let _ = driver.execute(
    "UPDATE " +
    d.quote_identifier("Subscription") +
    " SET " +
    d.quote_identifier("fence") +
    " = " +
    d.placeholder(1) +
    " WHERE " +
    d.quote_identifier("id") +
    " = " +
    d.placeholder(2),
    [@driver.SqlValue::Int(9L), @driver.SqlValue::Text("sub_stale")],
  )
  let _ = driver.execute(
    "DELETE FROM " +
    d.quote_identifier("Subscription") +
    " WHERE " +
    d.quote_identifier("id") +
    " = " +
    d.placeholder(1),
    [@driver.SqlValue::Text("sub_deleted")],
  )

  let rt_stale_out = @async_computations.drain_due_triggers(
    controller,
    now_ms=Some(20000L),
  )
  assert_eq(rt_stale_out.length(), 2)
  for o in rt_stale_out {
    match o {
      @async_computations.DrainTriggerOutcome::StaleFenceSkipped(record_id~, ..) =>
        assert_true(record_id == "sub_stale" || record_id == "sub_deleted")
      other =>
        abort(
          "expected StaleFenceSkipped for stale/deleted realtime host, got " +
          Debug::to_repr(other).to_string(),
        )
    }
  }
  assert_eq(
    controller
    .find_one(
      "Subscription",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sub_stale")),
    )
    .unwrap()
    .get("stage"),
    Some(@driver.SqlValue::Text("trial")),
  )
}

///|
async test "[Q04-C02-ADVERSARIAL] Recurring timer re-arm via ScalarExpr and RealTime stale-fence/deleted-host StaleFenceSkipped on SQLite and real PostgreSQL" {
  let s = @driver.SqliteDriver::open_memory()
  let s_drv : &@driver.DatabaseDriver = s
  run_c02_adversarial_recurring_and_edge_suite(s_drv)
  s_drv.close()

  @driver.with_isolated_pg_db("q04_c02_adv", async fn(pg) {
    let p_drv : &@driver.DatabaseDriver = pg
    run_c02_adversarial_recurring_and_edge_suite(p_drv)
  })
}

///|
async fn run_c02_bug_m02_01_combined_dispatch_retry_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let order = @core.Entity::new("ComboOrder", properties=[
    @core.Property::string("status"),
    @core.Property::new(
      "due_at_ms",
      @core.PropertyKind::Scalar(@core.ScalarType::Timestamp),
    ),
    @core.Property::new(
      "fence",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      default_value=Some(@core.DefaultValueSpec::Literal(Json::number(1.0))),
    ),
    @core.Property::new(
      "fire_count",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      default_value=Some(@core.DefaultValueSpec::Literal(Json::number(0.0))),
    ),
    @core.Property::string("tag"),
  ])
  let audit_ev = @core.Entity::new("ComboTimeoutAudit", properties=[
    @core.Property::string("record_id"),
    @core.Property::string("tag"),
  ])
  let notify_inter = @core.Interaction::new(
    name="NotifyComboExpired",
    action=@core.Action::new("notify_combo", kind=@core.ActionKind::Update),
    visibility=@core.InteractionVisibility::Public,
  )
  let mutate_inter = @core.Interaction::new(
    name="MutateComboExpired",
    action=@core.Action::new("mutate_combo", kind=@core.ActionKind::Update),
    visibility=@core.InteractionVisibility::Public,
  )
  let audit_es = @core.EventSource::new("ComboAuditEs", "ComboTimeoutAudit")

  // Combo 1: on_due_patches (leaves match_exp + non-idempotent IncrementInt) + target_interaction
  let trig_patch_and_inter = @core.ScheduledTriggerSpec::new(
    name="combo_patch_and_inter",
    host_entity="ComboOrder",
    due_at_property="due_at_ms",
    fence_property=Some("fence"),
    match_exp=Some(
      @core.BoolExp::atom(
        "status",
        @core.MatchOp::Eq(Json::string("pending_a")),
      ),
    ),
    target_interaction=Some("NotifyComboExpired"),
    on_due_patches=[
      @core.FieldPatchSpec::new(
        property="status",
        expr=@core.FieldPatchExpr::Literal(Json::string("expired_a")),
      ),
      @core.FieldPatchSpec::new(
        property="fire_count",
        expr=@core.FieldPatchExpr::IncrementInt(field="fire_count", delta=1L),
      ),
    ],
    payload_fields=["tag"],
  )
  // Combo 2: target_interaction (mutates host to leave match_exp!) + target_event_source
  let trig_dual_dispatch = @core.ScheduledTriggerSpec::new(
    name="combo_dual_dispatch",
    host_entity="ComboOrder",
    due_at_property="due_at_ms",
    fence_property=Some("fence"),
    match_exp=Some(
      @core.BoolExp::atom(
        "status",
        @core.MatchOp::Eq(Json::string("pending_b")),
      ),
    ),
    target_interaction=Some("MutateComboExpired"),
    target_event_source=Some("ComboAuditEs"),
    payload_fields=["tag"],
  )

  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "combo_mod",
      entities=[order, audit_ev],
      interactions=[notify_inter, mutate_inter],
      event_sources=[audit_es],
      scheduled_triggers=[trig_patch_and_inter, trig_dual_dispatch],
    ),
  ])
  let clock = @runtime.ManualClock::new(initial_ms=1000L)
  let trig_engine = @async_computations.ScheduledTriggerEngine::new(
    schema,
    clock~,
    max_retries=2,
    retry_backoff_ms=500L,
  )
  let controller = @runtime.Controller::new(schema, driver, clock~)
  trig_engine.attach(controller)

  let mut fail_notify = true
  let mut notify_calls = 0
  let mut mutate_calls = 0
  controller.register_action("NotifyComboExpired", fn(_wctx, _ictx) raise {
    notify_calls = notify_calls + 1
    if fail_notify {
      raise @runtime.RuntimeError::ActionFailed(
        interaction="NotifyComboExpired",
        message="downstream webhook down",
      )
    }
  })
  controller.register_action("MutateComboExpired", async fn(wctx, ictx) {
    mutate_calls = mutate_calls + 1
    let rid = match ictx.payload.get("record_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let _ = wctx.update_fact(
      "ComboOrder",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
      Map([
        ("status", @driver.SqlValue::Text("expired_b")),
        ("fire_count", @driver.SqlValue::Int(1L)),
      ]),
    )
  })
  let fail_es_hook : FailingOnceBeforeCommitHook = { remaining_failures: 0, }
  controller.register_hook(fail_es_hook)
  controller.setup()

  // Test 1: Combo 1 (on_due_patches + target_interaction fails once, then retries & succeeds!)
  let _ = controller.create_fact(
    "ComboOrder",
    Map([
      ("id", @driver.SqlValue::Text("co1")),
      ("status", @driver.SqlValue::Text("pending_a")),
      ("due_at_ms", @driver.SqlValue::Int(5000L)),
      ("fence", @driver.SqlValue::Int(1L)),
      ("tag", @driver.SqlValue::Text("t1")),
    ]),
  )
  let r1 = trig_engine.drain_due_triggers(controller, now_ms=Some(5000L))
  assert_eq(r1.length(), 1)
  match r1[0] {
    @async_computations.DrainTriggerOutcome::FailedRetry(
      attempts~,
      next_due_at_ms~,
      ..
    ) => {
      assert_eq(attempts, 1)
      assert_eq(next_due_at_ms, 5500L)
    }
    other =>
      abort("expected FailedRetry, got " + Debug::to_repr(other).to_string())
  }
  // CRITICAL BUG-M02-01 check: DB row MUST be Pending (NOT Cancelled!), attempts==1, due==5500!
  let t1_after_fail = trig_engine
    .find_trigger_by_key(driver, "spec:combo_patch_and_inter:co1")
    .unwrap()
  assert_eq(
    t1_after_fail.status,
    @async_computations.ScheduledTriggerStatus::Pending,
  )
  assert_eq(t1_after_fail.attempts, 1)
  assert_eq(t1_after_fail.due_at_ms, 5500L)
  assert_true(t1_after_fail.last_error is Some(_))
  // Host must NOT have prematurely mutated before retry succeeded!
  let co1_mid = controller
    .find_one(
      "ComboOrder",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("co1")),
    )
    .unwrap()
  assert_eq(co1_mid.get("status"), Some(@driver.SqlValue::Text("pending_a")))
  assert_eq(co1_mid.get("fire_count"), Some(@driver.SqlValue::Int(0L)))

  // Retry at 5500L succeeds -> host patched ONCE (fire_count == 1, NOT 2!) and row is Fired!
  fail_notify = false
  let r2 = trig_engine.drain_due_triggers(controller, now_ms=Some(5500L))
  assert_eq(r2.length(), 1)
  match r2[0] {
    @async_computations.DrainTriggerOutcome::Fired(record_id~, ..) =>
      assert_eq(record_id, "co1")
    other => abort("expected Fired, got " + Debug::to_repr(other).to_string())
  }
  assert_eq(notify_calls, 2)
  let co1_done = controller
    .find_one(
      "ComboOrder",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("co1")),
    )
    .unwrap()
  assert_eq(co1_done.get("status"), Some(@driver.SqlValue::Text("expired_a")))
  assert_eq(co1_done.get("fire_count"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(
    trig_engine
    .find_trigger_by_key(driver, "spec:combo_patch_and_inter:co1")
    .unwrap().status,
    @async_computations.ScheduledTriggerStatus::Fired,
  )

  // Test 2: Combo 2 (target_interaction succeeds & mutates host out of match_exp,
  // then target_event_source fails on attempt 1 -> retry MUST NOT re-run target_interaction!)
  let _ = controller.create_fact(
    "ComboOrder",
    Map([
      ("id", @driver.SqlValue::Text("co2")),
      ("status", @driver.SqlValue::Text("pending_b")),
      ("due_at_ms", @driver.SqlValue::Int(6000L)),
      ("fence", @driver.SqlValue::Int(1L)),
      ("tag", @driver.SqlValue::Text("t2")),
    ]),
  )
  // Force ComboAuditEs creation to fail on attempt 1 by passing a duplicate/bad or failing after_dispatch?
  // Register an after_dispatch on ComboAuditEs that fails once!
  let mut fail_es_once = true
  controller.register_after_dispatch("ComboAuditEs", fn(_ctx) raise {
    if fail_es_once {
      fail_es_once = false
      raise @runtime.RuntimeError::ActionFailed(
        interaction="ComboAuditEs",
        message="event source downstream failed once",
      )
    }
    Map([])
  })
  let d1 = trig_engine.drain_due_triggers(controller, now_ms=Some(6000L))
  assert_eq(d1.length(), 1)
  match d1[0] {
    @async_computations.DrainTriggerOutcome::FailedRetry(
      attempts~,
      next_due_at_ms~,
      ..
    ) => {
      assert_eq(attempts, 1)
      assert_eq(next_due_at_ms, 6500L)
    }
    other =>
      abort(
        "expected FailedRetry on dual dispatch, got " +
        Debug::to_repr(other).to_string(),
      )
  }
  assert_eq(mutate_calls, 1)
  let t2_after_fail = trig_engine
    .find_trigger_by_key(driver, "spec:combo_dual_dispatch:co2")
    .unwrap()
  assert_eq(
    t2_after_fail.status,
    @async_computations.ScheduledTriggerStatus::Pending,
  )
  assert_eq(t2_after_fail.attempts, 1)
  assert_eq(t2_after_fail.due_at_ms, 6500L)

  // Retry at 6500L: target_interaction MUST NOT re-run (mutate_calls stays 1!), target_event_source succeeds!
  let d2 = trig_engine.drain_due_triggers(controller, now_ms=Some(6500L))
  assert_eq(d2.length(), 1)
  match d2[0] {
    @async_computations.DrainTriggerOutcome::Fired(record_id~, ..) =>
      assert_eq(record_id, "co2")
    other =>
      abort(
        "expected Fired on dual dispatch retry, got " +
        Debug::to_repr(other).to_string(),
      )
  }
  assert_eq(mutate_calls, 1)
  assert_eq(controller.find_records("ComboTimeoutAudit").length(), 1)
  assert_eq(
    trig_engine
    .find_trigger_by_key(driver, "spec:combo_dual_dispatch:co2")
    .unwrap().status,
    @async_computations.ScheduledTriggerStatus::Fired,
  )
}

///|
async fn run_c02_bug_m02_03_relation_match_exp_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let org = @core.Entity::new("Org", properties=[@core.Property::string("tier")])
  let task = @core.Entity::new("RelTask", properties=[
    @core.Property::string("status"),
    @core.Property::new(
      "due_at_ms",
      @core.PropertyKind::Scalar(@core.ScalarType::Timestamp),
      nullable=true,
    ),
    @core.Property::new(
      "fire_count",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      default_value=Some(@core.DefaultValueSpec::Literal(Json::number(0.0))),
    ),
    @core.Property::string("note", nullable=true),
  ])
  let task_org = @core.Relation::new(
    name=Some("TaskOrg"),
    source="RelTask",
    source_property="org",
    target="Org",
    target_property="tasks",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let vip_trigger = @core.ScheduledTriggerSpec::new(
    name="vip_task_expire",
    host_entity="RelTask",
    due_at_property="due_at_ms",
    match_exp=Some(
      @core.BoolExp::and_(
        @core.BoolExp::atom("status", @core.MatchOp::Eq(Json::string("open"))),
        @core.BoolExp::atom("org.tier", @core.MatchOp::Eq(Json::string("vip"))),
      ),
    ),
    on_due_patches=[
      @core.FieldPatchSpec::new(
        property="status",
        expr=@core.FieldPatchExpr::Literal(Json::string("escalated")),
      ),
      @core.FieldPatchSpec::new(
        property="fire_count",
        expr=@core.FieldPatchExpr::IncrementInt(field="fire_count", delta=1L),
      ),
    ],
  )
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "rel_trig_mod",
      entities=[org, task],
      relations=[task_org],
      scheduled_triggers=[vip_trigger],
    ),
  ])
  let clock = @runtime.ManualClock::new(initial_ms=1000L)
  let trig_engine = @async_computations.ScheduledTriggerEngine::new(
    schema,
    clock~,
  )
  let controller = @runtime.Controller::new(schema, driver, clock~)
  trig_engine.attach(controller)
  controller.setup()

  let _ = controller.create_fact(
    "Org",
    Map([
      ("id", @driver.SqlValue::Text("o_vip")),
      ("tier", @driver.SqlValue::Text("vip")),
    ]),
  )
  let _ = controller.create_fact(
    "Org",
    Map([
      ("id", @driver.SqlValue::Text("o_free")),
      ("tier", @driver.SqlValue::Text("free")),
    ]),
  )

  // 1. Create Task under VIP org -> trigger MUST be registered immediately in same tx!
  let _ = controller.create_fact(
    "RelTask",
    Map([
      ("id", @driver.SqlValue::Text("t_vip")),
      ("status", @driver.SqlValue::Text("open")),
      ("org", @driver.SqlValue::Text("o_vip")),
      ("due_at_ms", @driver.SqlValue::Int(5000L)),
    ]),
  )
  let tv = trig_engine
    .find_trigger_by_key(driver, "spec:vip_task_expire:t_vip")
    .unwrap()
  assert_eq(tv.status, @async_computations.ScheduledTriggerStatus::Pending)
  assert_eq(tv.due_at_ms, 5000L)

  // 2. Create Task under FREE org -> trigger must NOT be registered
  let _ = controller.create_fact(
    "RelTask",
    Map([
      ("id", @driver.SqlValue::Text("t_free")),
      ("status", @driver.SqlValue::Text("open")),
      ("org", @driver.SqlValue::Text("o_free")),
      ("due_at_ms", @driver.SqlValue::Int(5000L)),
    ]),
  )
  assert_eq(
    trig_engine.find_trigger_by_key(driver, "spec:vip_task_expire:t_free"),
    None,
  )

  // 3. Reassign t_free.org from o_free -> o_vip: trigger registered!
  let _ = controller.update_fact(
    "RelTask",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("t_free")),
    Map([("org", @driver.SqlValue::Text("o_vip"))]),
  )
  assert_eq(
    trig_engine
    .find_trigger_by_key(driver, "spec:vip_task_expire:t_free")
    .unwrap().status,
    @async_computations.ScheduledTriggerStatus::Pending,
  )

  // 4. Reassign t_vip.org from o_vip -> o_free: trigger cancelled!
  let _ = controller.update_fact(
    "RelTask",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("t_vip")),
    Map([("org", @driver.SqlValue::Text("o_free"))]),
  )
  assert_eq(
    trig_engine
    .find_trigger_by_key(driver, "spec:vip_task_expire:t_vip")
    .unwrap().status,
    @async_computations.ScheduledTriggerStatus::Cancelled,
  )

  // 5. Upgrade o_free.tier from "free" -> "vip": t_vip (linked to o_free) re-registers!
  let _ = controller.update_fact(
    "Org",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("o_free")),
    Map([("tier", @driver.SqlValue::Text("vip"))]),
  )
  assert_eq(
    trig_engine
    .find_trigger_by_key(driver, "spec:vip_task_expire:t_vip")
    .unwrap().status,
    @async_computations.ScheduledTriggerStatus::Pending,
  )

  // 6. Drain at 5000L -> both t_vip and t_free fire!
  let drained = @async_computations.drain_due_triggers(
    controller,
    now_ms=Some(5000L),
  )
  assert_eq(drained.length(), 2)
  for o in drained {
    match o {
      @async_computations.DrainTriggerOutcome::Fired(..) => ()
      other =>
        abort(
          "expected Fired for VIP task, got " +
          Debug::to_repr(other).to_string(),
        )
    }
  }
  // Updating unrelated `note` on fired task must NOT resurrect trigger!
  let _ = controller.update_fact(
    "RelTask",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("t_vip")),
    Map([("note", @driver.SqlValue::Text("post-fire-note"))]),
  )
  assert_eq(
    trig_engine
    .find_trigger_by_key(driver, "spec:vip_task_expire:t_vip")
    .unwrap().status,
    @async_computations.ScheduledTriggerStatus::Fired,
  )
}

///|
async fn run_c02_external_process_timeout_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let render_job = @core.Entity::new("RenderJob", properties=[
    @core.Property::string("status"),
    @core.Property::new(
      "attempt_fence",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      default_value=Some(@core.DefaultValueSpec::Literal(Json::number(0.0))),
    ),
    @core.Property::new(
      "held_credits",
      @core.PropertyKind::Scalar(
        @core.ScalarType::Decimal(precision=10, scale=2),
      ),
    ),
    @core.Property::new(
      "refunded_credits",
      @core.PropertyKind::Scalar(
        @core.ScalarType::Decimal(precision=10, scale=2),
      ),
      default_value=Some(@core.DefaultValueSpec::Literal(Json::string("0.00"))),
    ),
    @core.Property::new(
      "expired_at_ms",
      @core.PropertyKind::Scalar(@core.ScalarType::Timestamp),
      nullable=true,
    ),
  ])
  let ep_spec = @core.ExternalProcessSpec::new(
    name="render_video",
    host_entity="RenderJob",
    attempt_fence_property="attempt_fence",
    outbox_topic="render.commands",
    state_property=Some("status"),
    trigger_state=Some("queued"),
    timeout_ms=Some(5000L),
    on_expired=[
      @core.FieldPatchSpec::new(
        property="status",
        expr=@core.FieldPatchExpr::Literal(Json::string("timed_out")),
      ),
      @core.FieldPatchSpec::new(
        property="refunded_credits",
        expr=@core.FieldPatchExpr::AddDecimal(
          field="refunded_credits",
          delta_expr=@core.FieldPatchExpr::HostField("held_credits"),
        ),
      ),
      @core.FieldPatchSpec::new(
        property="held_credits",
        expr=@core.FieldPatchExpr::DecimalLiteral(st_dec("0.00")),
      ),
      @core.FieldPatchSpec::new(
        property="expired_at_ms",
        expr=@core.FieldPatchExpr::NowMs,
      ),
    ],
  )
  let ob_timeout = @core.OutboxSpec::new(
    name="ob_render_timed_out",
    topic="render.timed_out",
    source_record="RenderJob",
    mutation_types=[@core.MutationEventKind::Update],
    match_exp=Some(
      @core.BoolExp::atom(
        "status",
        @core.MatchOp::Eq(Json::string("timed_out")),
      ),
    ),
    payload_fields=["status", "refunded_credits"],
  )
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "ep_timeout_mod",
      entities=[render_job],
      external_processes=[ep_spec],
      outboxes=[ob_timeout],
    ),
  ])
  let clock = @runtime.ManualClock::new(initial_ms=1000L)
  let trig_engine = @async_computations.ScheduledTriggerEngine::new(
    schema,
    clock~,
  )
  let outbox_engine = @async_computations.OutboxEngine::new(schema, clock~)
  let controller = @runtime.Controller::new(schema, driver, clock~)
  trig_engine.attach(controller)
  outbox_engine.attach(controller)
  controller.setup()

  // Seed 3 hosts directly via storage (bypassing DerivedFieldGuard on attempt_fence for direct timeout tests)
  let _ = controller.storage.create(
    driver,
    "RenderJob",
    Map([
      ("id", @driver.SqlValue::Text("rj_hit")),
      ("status", @driver.SqlValue::Text("queued")),
      ("attempt_fence", @driver.SqlValue::Int(2L)),
      ("held_credits", @driver.SqlValue::Decimal(st_dec("15.50"))),
    ]),
    [],
  )
  let _ = controller.storage.create(
    driver,
    "RenderJob",
    Map([
      ("id", @driver.SqlValue::Text("rj_stale")),
      ("status", @driver.SqlValue::Text("queued")),
      ("attempt_fence", @driver.SqlValue::Int(3L)),
      ("held_credits", @driver.SqlValue::Decimal(st_dec("20.00"))),
    ]),
    [],
  )
  let _ = controller.storage.create(
    driver,
    "RenderJob",
    Map([
      ("id", @driver.SqlValue::Text("rj_settled")),
      ("status", @driver.SqlValue::Text("completed")),
      ("attempt_fence", @driver.SqlValue::Int(2L)),
      ("held_credits", @driver.SqlValue::Decimal(st_dec("0.00"))),
    ]),
    [],
  )
  // Mark rj_settled as terminally settled at fence 2 in _RealDictionary_ (D-06)
  controller.storage.set_global_value(
    driver,
    "__axiom_ep_settled__:render_video:rj_settled",
    @driver.SqlValue::Text("2:completed"),
  )

  // Insert 3 ExternalProcessTimeout rows into _ScheduledTrigger_
  let d = driver.dialect()
  let ins_sql = "INSERT INTO " +
    d.quote_identifier("_ScheduledTrigger_") +
    " (" +
    d.quote_identifier("trigger_key") +
    ", " +
    d.quote_identifier("trigger_kind") +
    ", " +
    d.quote_identifier("spec_name") +
    ", " +
    d.quote_identifier("host_entity") +
    ", " +
    d.quote_identifier("record_id") +
    ", " +
    d.quote_identifier("generation_fence") +
    ", " +
    d.quote_identifier("due_at_ms") +
    ", " +
    d.quote_identifier("payload_json") +
    ", " +
    d.quote_identifier("status") +
    ", " +
    d.quote_identifier("attempts") +
    ", " +
    d.quote_identifier("created_at_ms") +
    ", " +
    d.quote_identifier("updated_at_ms") +
    ") VALUES (" +
    d.placeholder(1) +
    ", " +
    d.placeholder(2) +
    ", " +
    d.placeholder(3) +
    ", " +
    d.placeholder(4) +
    ", " +
    d.placeholder(5) +
    ", " +
    d.placeholder(6) +
    ", " +
    d.placeholder(7) +
    ", " +
    d.placeholder(8) +
    ", " +
    d.placeholder(9) +
    ", 0, " +
    d.placeholder(10) +
    ", " +
    d.placeholder(11) +
    ")"
  let rows_to_insert : Array[(String, String, Int64, Int64)] = [
    ("extproc:render_video:rj_hit:2", "rj_hit", 2L, 5000L),
    ("extproc:render_video:rj_stale:1", "rj_stale", 1L, 5001L),
    ("extproc:render_video:rj_settled:2", "rj_settled", 2L, 5002L),
  ]
  for item in rows_to_insert {
    let (tk, rid, fence, due) = item
    let _ = driver.execute(ins_sql, [
      @driver.SqlValue::Text(tk),
      @driver.SqlValue::Text("external_process_timeout"),
      @driver.SqlValue::Text("render_video"),
      @driver.SqlValue::Text("RenderJob"),
      @driver.SqlValue::Text(rid),
      @driver.SqlValue::Int(fence),
      @driver.SqlValue::Int(due),
      @driver.SqlValue::Text("{}"),
      @driver.SqlValue::Text("pending"),
      @driver.SqlValue::Int(1000L),
      @driver.SqlValue::Int(1000L),
    ])
  }

  let outcomes = @async_computations.drain_due_triggers(
    controller,
    now_ms=Some(6000L),
  )
  assert_eq(outcomes.length(), 3)

  // 1. rj_hit -> Fired, on_expired applied, _RealDictionary_ marked "2:expired", cascading _Outbox_ emitted!
  match outcomes[0] {
    @async_computations.DrainTriggerOutcome::Fired(
      trigger_kind~,
      record_id~,
      generation_fence~,
      ..
    ) => {
      assert_eq(
        trigger_kind,
        @async_computations.ScheduledTriggerKind::ExternalProcessTimeout,
      )
      assert_eq(record_id, "rj_hit")
      assert_eq(generation_fence, 2L)
    }
    other =>
      abort(
        "expected Fired for rj_hit, got " + Debug::to_repr(other).to_string(),
      )
  }
  let hit_rec = controller
    .find_one(
      "RenderJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("rj_hit")),
    )
    .unwrap()
  assert_eq(hit_rec.get("status"), Some(@driver.SqlValue::Text("timed_out")))
  assert_eq(
    hit_rec.get("held_credits"),
    Some(@driver.SqlValue::Decimal(st_dec("0.00"))),
  )
  assert_eq(
    hit_rec.get("refunded_credits"),
    Some(@driver.SqlValue::Decimal(st_dec("15.50"))),
  )
  assert_eq(hit_rec.get("expired_at_ms"), Some(@driver.SqlValue::Int(6000L)))
  assert_eq(
    controller.get_global_value("__axiom_ep_settled__:render_video:rj_hit"),
    Some(@driver.SqlValue::Text("2:expired")),
  )
  assert_eq(
    outbox_engine.list_entries(driver, topic=Some("render.timed_out")).length(),
    1,
  )

  // 2. rj_stale -> StaleFenceSkipped (expected 1, actual 3), zero side effects
  match outcomes[1] {
    @async_computations.DrainTriggerOutcome::StaleFenceSkipped(
      record_id~,
      expected_fence~,
      actual_fence~,
      ..
    ) => {
      assert_eq(record_id, "rj_stale")
      assert_eq(expected_fence, 1L)
      assert_eq(actual_fence, Some(3L))
    }
    other =>
      abort(
        "expected StaleFenceSkipped for rj_stale, got " +
        Debug::to_repr(other).to_string(),
      )
  }
  let stale_rec = controller
    .find_one(
      "RenderJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("rj_stale")),
    )
    .unwrap()
  assert_eq(stale_rec.get("status"), Some(@driver.SqlValue::Text("queued")))
  assert_eq(
    stale_rec.get("held_credits"),
    Some(@driver.SqlValue::Decimal(st_dec("20.00"))),
  )

  // 3. rj_settled -> StaleFenceSkipped (already settled "2:completed"), zero side effects
  match outcomes[2] {
    @async_computations.DrainTriggerOutcome::StaleFenceSkipped(record_id~, ..) =>
      assert_eq(record_id, "rj_settled")
    other =>
      abort(
        "expected StaleFenceSkipped for rj_settled, got " +
        Debug::to_repr(other).to_string(),
      )
  }
  let settled_rec = controller
    .find_one(
      "RenderJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("rj_settled")),
    )
    .unwrap()
  assert_eq(
    settled_rec.get("status"),
    Some(@driver.SqlValue::Text("completed")),
  )
}

///|
async test "[Q04-C02-BUG-M02-01] Combined on_due_patches + target_interaction/target_event_source failure retry consistency & idempotency on SQLite and real PostgreSQL" {
  let s = @driver.SqliteDriver::open_memory()
  let s_drv : &@driver.DatabaseDriver = s
  run_c02_bug_m02_01_combined_dispatch_retry_suite(s_drv)
  s_drv.close()

  @driver.with_isolated_pg_db("q04_c02_b01", async fn(pg) {
    let p_drv : &@driver.DatabaseDriver = pg
    run_c02_bug_m02_01_combined_dispatch_retry_suite(p_drv)
  })
}

///|
async test "[Q04-C02-BUG-M02-03] ScheduledTriggerSpec relation-path match_exp same-tx register/refresh/cancel on SQLite and real PostgreSQL" {
  let s = @driver.SqliteDriver::open_memory()
  let s_drv : &@driver.DatabaseDriver = s
  run_c02_bug_m02_03_relation_match_exp_suite(s_drv)
  s_drv.close()

  @driver.with_isolated_pg_db("q04_c02_b03", async fn(pg) {
    let p_drv : &@driver.DatabaseDriver = pg
    run_c02_bug_m02_03_relation_match_exp_suite(p_drv)
  })
}

///|
async test "[Q04-C02-EXTPROC-TIMEOUT] ScheduledTriggerKind::ExternalProcessTimeout drain_due_triggers hit/stale-fence/already-settled on SQLite and real PostgreSQL" {
  let s = @driver.SqliteDriver::open_memory()
  let s_drv : &@driver.DatabaseDriver = s
  run_c02_external_process_timeout_suite(s_drv)
  s_drv.close()

  @driver.with_isolated_pg_db("q04_c02_ept", async fn(pg) {
    let p_drv : &@driver.DatabaseDriver = pg
    run_c02_external_process_timeout_suite(p_drv)
  })
}

///|
async fn run_c02_bug_m02_04_related_entity_dispatch_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let org = @core.Entity::new("B4Org", properties=[
    @core.Property::string("tier"),
  ])
  let task = @core.Entity::new("B4Task", properties=[
    @core.Property::string("status"),
    @core.Property::new(
      "due_at_ms",
      @core.PropertyKind::Scalar(@core.ScalarType::Timestamp),
    ),
    @core.Property::new(
      "fence",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      default_value=Some(@core.DefaultValueSpec::Literal(Json::number(1.0))),
    ),
    @core.Property::new(
      "fire_count",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      default_value=Some(@core.DefaultValueSpec::Literal(Json::number(0.0))),
    ),
    @core.Property::string("note", nullable=true),
  ])
  let task_org = @core.Relation::new(
    name=Some("B4TaskOrg"),
    source="B4Task",
    source_property="org",
    target="B4Org",
    target_property="tasks",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let audit_ev = @core.Entity::new("B4AuditEvent", properties=[
    @core.Property::string("record_id"),
  ])
  let downgrade_inter = @core.Interaction::new(
    name="B4DowngradeOrg",
    action=@core.Action::new("b4_downgrade", kind=@core.ActionKind::Update),
    visibility=@core.InteractionVisibility::Public,
  )
  let audit_es = @core.EventSource::new("B4AuditEs", "B4AuditEvent")

  // Variant A: relation-path match_exp + target_interaction updates related Org + on_due_patches
  let trig_a = @core.ScheduledTriggerSpec::new(
    name="b4_rel_inter_and_patch",
    host_entity="B4Task",
    due_at_property="due_at_ms",
    fence_property=Some("fence"),
    match_exp=Some(
      @core.BoolExp::and_(
        @core.BoolExp::atom("status", @core.MatchOp::Eq(Json::string("mode_a"))),
        @core.BoolExp::atom("org.tier", @core.MatchOp::Eq(Json::string("vip"))),
      ),
    ),
    target_interaction=Some("B4DowngradeOrg"),
    on_due_patches=[
      @core.FieldPatchSpec::new(
        property="fire_count",
        expr=@core.FieldPatchExpr::IncrementInt(field="fire_count", delta=1L),
      ),
      @core.FieldPatchSpec::new(
        property="note",
        expr=@core.FieldPatchExpr::Literal(Json::string("patched-after-org")),
      ),
    ],
  )
  // Variant B: relation-path match_exp + target_interaction updates related Org (NO on_due_patches)
  let trig_b = @core.ScheduledTriggerSpec::new(
    name="b4_rel_inter_only",
    host_entity="B4Task",
    due_at_property="due_at_ms",
    fence_property=Some("fence"),
    match_exp=Some(
      @core.BoolExp::and_(
        @core.BoolExp::atom("status", @core.MatchOp::Eq(Json::string("mode_b"))),
        @core.BoolExp::atom("org.tier", @core.MatchOp::Eq(Json::string("vip"))),
      ),
    ),
    target_interaction=Some("B4DowngradeOrg"),
  )
  // Variant C: relation-path match_exp + target_interaction updates related Org + failing-once target_event_source
  let trig_c = @core.ScheduledTriggerSpec::new(
    name="b4_rel_inter_and_es",
    host_entity="B4Task",
    due_at_property="due_at_ms",
    fence_property=Some("fence"),
    match_exp=Some(
      @core.BoolExp::and_(
        @core.BoolExp::atom("status", @core.MatchOp::Eq(Json::string("mode_c"))),
        @core.BoolExp::atom("org.tier", @core.MatchOp::Eq(Json::string("vip"))),
      ),
    ),
    target_interaction=Some("B4DowngradeOrg"),
    target_event_source=Some("B4AuditEs"),
  )

  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "b4_mod",
      entities=[org, task, audit_ev],
      relations=[task_org],
      interactions=[downgrade_inter],
      event_sources=[audit_es],
      scheduled_triggers=[trig_a, trig_b, trig_c],
    ),
  ])
  let clock = @runtime.ManualClock::new(initial_ms=1000L)
  let trig_engine = @async_computations.ScheduledTriggerEngine::new(
    schema,
    clock~,
    max_retries=2,
    retry_backoff_ms=500L,
  )
  let controller = @runtime.Controller::new(schema, driver, clock~)
  trig_engine.attach(controller)

  let downgrade_calls_by_record : Map[String, Int32] = Map([])
  controller.register_action("B4DowngradeOrg", async fn(wctx, ictx) {
    let rid = match ictx.payload.get("record_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let prev = downgrade_calls_by_record.get(rid).unwrap_or(0)
    downgrade_calls_by_record.set(rid, prev + 1)
    let task_rec = wctx
      .find_one(
        "B4Task",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
      )
      .unwrap()
    let org_id = match task_rec.get("org") {
      Some(@driver.SqlValue::Text(oid)) => oid
      _ => abort("missing org fk")
    }
    // Mutates ONLY the related entity `B4Org`, NOT the host `B4Task`!
    let _ = wctx.update_fact(
      "B4Org",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(org_id)),
      Map([("tier", @driver.SqlValue::Text("free"))]),
    )
  })
  let mut fail_es_once = true
  controller.register_after_dispatch("B4AuditEs", fn(_ctx) raise {
    if fail_es_once {
      fail_es_once = false
      raise @runtime.RuntimeError::ActionFailed(
        interaction="B4AuditEs",
        message="simulated transient audit failure",
      )
    }
    Map([])
  })
  controller.setup()

  // Seed 3 orgs + 3 tasks
  for
    pair in [
      ("o_a", "t_a", "mode_a", 5000L),
      ("o_b", "t_b", "mode_b", 6000L),
      ("o_c", "t_c", "mode_c", 7000L),
    ] {
    let (oid, tid, mode, due) = pair
    let _ = controller.create_fact(
      "B4Org",
      Map([
        ("id", @driver.SqlValue::Text(oid)),
        ("tier", @driver.SqlValue::Text("vip")),
      ]),
    )
    let _ = controller.create_fact(
      "B4Task",
      Map([
        ("id", @driver.SqlValue::Text(tid)),
        ("status", @driver.SqlValue::Text(mode)),
        ("org", @driver.SqlValue::Text(oid)),
        ("due_at_ms", @driver.SqlValue::Int(due)),
        ("fence", @driver.SqlValue::Int(1L)),
      ]),
    )
  }

  // Variant A at t = 5000: target_interaction updates B4Org.tier="free", then on_due_patches MUST run!
  let ta_id = trig_engine
    .find_trigger_by_key(driver, "spec:b4_rel_inter_and_patch:t_a")
    .unwrap().id
  let out_a = trig_engine.drain_due_triggers(controller, now_ms=Some(5000L))
  assert_eq(out_a.length(), 1)
  match out_a[0] {
    @async_computations.DrainTriggerOutcome::Fired(record_id~, ..) =>
      assert_eq(record_id, "t_a")
    other =>
      abort(
        "expected Fired for Variant A, got " + Debug::to_repr(other).to_string(),
      )
  }
  let task_a = controller
    .find_one(
      "B4Task",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("t_a")),
    )
    .unwrap()
  assert_eq(task_a.get("fire_count"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(
    task_a.get("note"),
    Some(@driver.SqlValue::Text("patched-after-org")),
  )
  assert_eq(
    trig_engine
    .find_trigger_by_key(driver, "spec:b4_rel_inter_and_patch:t_a")
    .unwrap().status,
    @async_computations.ScheduledTriggerStatus::Fired,
  )
  // Progress key in _RealDictionary_ must NOT be leaked!
  let prog_a = controller.get_global_value(
    "__axiom_st_prog__:" + ta_id.to_string() + ":1",
  )
  assert_true(prog_a is None || prog_a == Some(@driver.SqlValue::Null))

  // Variant B at t = 6000: target_interaction only (no on_due_patches), updates B4Org.tier="free" -> Fired!
  let out_b = trig_engine.drain_due_triggers(controller, now_ms=Some(6000L))
  assert_eq(out_b.length(), 1)
  match out_b[0] {
    @async_computations.DrainTriggerOutcome::Fired(record_id~, ..) =>
      assert_eq(record_id, "t_b")
    other =>
      abort(
        "expected Fired for Variant B, got " + Debug::to_repr(other).to_string(),
      )
  }
  assert_eq(
    trig_engine
    .find_trigger_by_key(driver, "spec:b4_rel_inter_only:t_b")
    .unwrap().status,
    @async_computations.ScheduledTriggerStatus::Fired,
  )

  // Variant C at t = 7000: target_interaction updates B4Org.tier="free", then target_event_source fails once!
  let tc_id = trig_engine
    .find_trigger_by_key(driver, "spec:b4_rel_inter_and_es:t_c")
    .unwrap().id
  let out_c1 = trig_engine.drain_due_triggers(controller, now_ms=Some(7000L))
  assert_eq(out_c1.length(), 1)
  match out_c1[0] {
    @async_computations.DrainTriggerOutcome::FailedRetry(
      attempts~,
      next_due_at_ms~,
      ..
    ) => {
      assert_eq(attempts, 1)
      assert_eq(next_due_at_ms, 7500L)
    }
    other =>
      abort(
        "expected FailedRetry for Variant C attempt 1, got " +
        Debug::to_repr(other).to_string(),
      )
  }
  assert_eq(downgrade_calls_by_record.get("t_c"), Some(1))
  let tc_mid = trig_engine
    .find_trigger_by_key(driver, "spec:b4_rel_inter_and_es:t_c")
    .unwrap()
  assert_eq(tc_mid.status, @async_computations.ScheduledTriggerStatus::Pending)
  assert_eq(tc_mid.attempts, 1)

  // Retry Variant C at t = 7500: skips already-done B4DowngradeOrg (call count stays 1!), completes B4AuditEs!
  let out_c2 = trig_engine.drain_due_triggers(controller, now_ms=Some(7500L))
  assert_eq(out_c2.length(), 1)
  match out_c2[0] {
    @async_computations.DrainTriggerOutcome::Fired(record_id~, ..) =>
      assert_eq(record_id, "t_c")
    other =>
      abort(
        "expected Fired for Variant C retry, got " +
        Debug::to_repr(other).to_string(),
      )
  }
  assert_eq(downgrade_calls_by_record.get("t_c"), Some(1))
  assert_eq(controller.find_records("B4AuditEvent").length(), 1)
  assert_eq(
    trig_engine
    .find_trigger_by_key(driver, "spec:b4_rel_inter_and_es:t_c")
    .unwrap().status,
    @async_computations.ScheduledTriggerStatus::Fired,
  )
  let prog_c = controller.get_global_value(
    "__axiom_st_prog__:" + tc_id.to_string() + ":1",
  )
  assert_true(prog_c is None || prog_c == Some(@driver.SqlValue::Null))
}

///|
priv struct PostCommitCancelTriggerHook {
  driver : &@driver.DatabaseDriver
  engine : @async_computations.ScheduledTriggerEngine
  target_trigger_key : String
  mut armed : Bool
  mut fired : Bool
}

///|
impl @runtime.RuntimeHook for PostCommitCancelTriggerHook with fn on_setup(
  _self,
  _storage,
  _driver,
) {
  ()
}

///|
impl @runtime.RuntimeHook for PostCommitCancelTriggerHook with fn before_commit(
  _self,
  _tx,
  _events,
) {
  ()
}

///|
impl @runtime.RuntimeHook for PostCommitCancelTriggerHook with fn after_commit(
  self,
  _op_id,
  _events,
) {
  if self.armed && !self.fired {
    self.fired = true
    self.armed = false
    let ok = self.engine.cancel_trigger(
      self.driver,
      self.target_trigger_key,
      now_ms=Some(5000L),
    ) catch {
      _ => false
    }
    if !ok {
      raise @runtime.RuntimeError::ComputationFailed(
        computation="PostCommitCancelTriggerHook",
        message="expected cancel_trigger to revoke active lease",
      )
    }
  }
}

///|
impl @runtime.RuntimeHook for PostCommitCancelTriggerHook with fn on_async_scheduled(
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
impl @runtime.RuntimeHook for PostCommitCancelTriggerHook with fn requires_full_old_record(
  _self,
  _record_name,
) {
  false
}

///|
async fn run_c02_bug_m02_05_external_cancel_no_resurrection_suite(
  driver : &@driver.DatabaseDriver,
  use_concurrent_external_tx : Bool,
) -> Unit {
  let org = @core.Entity::new("B5Org", properties=[
    @core.Property::string("tier"),
  ])
  let order = @core.Entity::new("B5Order", properties=[
    @core.Property::string("status"),
    @core.Property::new(
      "due_at_ms",
      @core.PropertyKind::Scalar(@core.ScalarType::Timestamp),
    ),
    @core.Property::new(
      "fence",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      default_value=Some(@core.DefaultValueSpec::Literal(Json::number(1.0))),
    ),
  ])
  let order_org = @core.Relation::new(
    name=Some("B5OrderOrg"),
    source="B5Order",
    source_property="org",
    target="B5Org",
    target_property="orders",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let ev_ent = @core.Entity::new("B5FailEvent", properties=[
    @core.Property::string("record_id"),
  ])
  let fail_inter = @core.Interaction::new(
    name="B5FailingDispatch",
    action=@core.Action::new("b5_fail_act", kind=@core.ActionKind::Update),
    visibility=@core.InteractionVisibility::Public,
  )
  let pass_inter = @core.Interaction::new(
    name="B5PassInter",
    action=@core.Action::new("b5_pass_act", kind=@core.ActionKind::Update),
    visibility=@core.InteractionVisibility::Public,
  )
  let fail_es = @core.EventSource::new("B5FailEs", "B5FailEvent")

  let trig_local = @core.ScheduledTriggerSpec::new(
    name="b5_local_trig",
    host_entity="B5Order",
    due_at_property="due_at_ms",
    fence_property=Some("fence"),
    match_exp=Some(
      @core.BoolExp::atom("status", @core.MatchOp::Eq(Json::string("active"))),
    ),
    target_interaction=Some("B5FailingDispatch"),
  )
  let trig_rel = @core.ScheduledTriggerSpec::new(
    name="b5_rel_trig",
    host_entity="B5Order",
    due_at_property="due_at_ms",
    fence_property=Some("fence"),
    match_exp=Some(
      @core.BoolExp::and_(
        @core.BoolExp::atom(
          "status",
          @core.MatchOp::Eq(Json::string("vip_act")),
        ),
        @core.BoolExp::atom("org.tier", @core.MatchOp::Eq(Json::string("vip"))),
      ),
    ),
    target_interaction=Some("B5FailingDispatch"),
  )
  // Two-stage trigger: Stage 1 commits, external `cancel_trigger` revokes lease outside tx,
  // then Stage 2 (`B5FailEs`) fails -> works on BOTH single-connection SQLite & multi-conn PG!
  let trig_two_stage = @core.ScheduledTriggerSpec::new(
    name="b5_two_stage_cancel",
    host_entity="B5Order",
    due_at_property="due_at_ms",
    fence_property=Some("fence"),
    match_exp=Some(
      @core.BoolExp::atom(
        "status",
        @core.MatchOp::Eq(Json::string("two_stage")),
      ),
    ),
    target_interaction=Some("B5PassInter"),
    target_event_source=Some("B5FailEs"),
  )
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "b5_mod",
      entities=[org, order, ev_ent],
      relations=[order_org],
      interactions=[fail_inter, pass_inter],
      event_sources=[fail_es],
      scheduled_triggers=[trig_local, trig_rel, trig_two_stage],
    ),
  ])
  let clock = @runtime.ManualClock::new(initial_ms=1000L)
  let trig_engine = @async_computations.ScheduledTriggerEngine::new(
    schema,
    clock~,
    max_retries=3,
    retry_backoff_ms=500L,
  )
  let controller = @runtime.Controller::new(schema, driver, clock~)
  trig_engine.attach(controller)
  let post_commit_cancel_hook : PostCommitCancelTriggerHook = {
    driver,
    engine: trig_engine,
    target_trigger_key: "spec:b5_two_stage_cancel:ord_two_stage",
    armed: false,
    fired: false,
  }
  controller.register_hook(post_commit_cancel_hook)

  let mut action_mode = "cancel_api"
  let mut dispatch_calls = 0
  controller.register_action("B5PassInter", fn(_wctx, _ictx) { () })
  controller.register_after_dispatch("B5FailEs", fn(_ctx) raise {
    raise @runtime.RuntimeError::ActionFailed(
      interaction="B5FailEs",
      message="stage 2 failed after external cancel_trigger",
    )
  })
  controller.register_action("B5FailingDispatch", async fn(_wctx, ictx) {
    dispatch_calls = dispatch_calls + 1
    let rid = match ictx.payload.get("record_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    if use_concurrent_external_tx {
      // On real PostgreSQL (multi-connection pool), run the external cancellation
      // concurrently on another connection while this interaction is in-flight, then fail!
      if action_mode == "cancel_api" {
        let ok = trig_engine.cancel_trigger(
          driver,
          "spec:b5_local_trig:" + rid,
          now_ms=Some(5000L),
        )
        assert_true(ok)
      } else if action_mode == "ext_host_update" {
        let _ = controller.update_fact(
          "B5Order",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
          Map([("status", @driver.SqlValue::Text("user_cancelled"))]),
        )
      } else if action_mode == "ext_rel_update" {
        let _ = controller.update_fact(
          "B5Org",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text("o_b5")),
          Map([("tier", @driver.SqlValue::Text("free"))]),
        )
      }
    }
    raise @runtime.RuntimeError::ActionFailed(
      interaction="B5FailingDispatch",
      message="simulated failure after external cancel",
    )
  })
  controller.setup()

  let _ = controller.create_fact(
    "B5Org",
    Map([
      ("id", @driver.SqlValue::Text("o_b5")),
      ("tier", @driver.SqlValue::Text("vip")),
    ]),
  )

  // Case 0 (SQLite + real PG): External `cancel_trigger` runs outside any tx after Stage 1,
  // then Stage 2 fails -> Cancelled MUST NOT be resurrected to Pending and progress key cleaned!
  let _ = controller.create_fact(
    "B5Order",
    Map([
      ("id", @driver.SqlValue::Text("ord_two_stage")),
      ("status", @driver.SqlValue::Text("two_stage")),
      ("org", @driver.SqlValue::Text("o_b5")),
      ("due_at_ms", @driver.SqlValue::Int(4500L)),
      ("fence", @driver.SqlValue::Int(1L)),
    ]),
  )
  let ts_id = trig_engine
    .find_trigger_by_key(driver, "spec:b5_two_stage_cancel:ord_two_stage")
    .unwrap().id
  post_commit_cancel_hook.armed = true
  let o0 = trig_engine.drain_due_triggers(controller, now_ms=Some(4500L))
  assert_true(post_commit_cancel_hook.fired)
  assert_eq(o0.length(), 0)
  let t0 = trig_engine
    .find_trigger_by_key(driver, "spec:b5_two_stage_cancel:ord_two_stage")
    .unwrap()
  assert_eq(t0.status, @async_computations.ScheduledTriggerStatus::Cancelled)
  assert_eq(t0.attempts, 0)
  let prog0 = controller.get_global_value(
    "__axiom_st_prog__:" + ts_id.to_string() + ":1",
  )
  assert_true(prog0 is None || prog0 == Some(@driver.SqlValue::Null))
  assert_eq(
    trig_engine.drain_due_triggers(controller, now_ms=Some(9000L)).length(),
    0,
  )

  if use_concurrent_external_tx {
    // Case 1 (Real PG multi-connection): External `cancel_trigger` concurrently while Stage 1 fails!
    let _ = controller.create_fact(
      "B5Order",
      Map([
        ("id", @driver.SqlValue::Text("ord_cancel_api")),
        ("status", @driver.SqlValue::Text("active")),
        ("org", @driver.SqlValue::Text("o_b5")),
        ("due_at_ms", @driver.SqlValue::Int(5000L)),
        ("fence", @driver.SqlValue::Int(1L)),
      ]),
    )
    action_mode = "cancel_api"
    let o1 = trig_engine.drain_due_triggers(controller, now_ms=Some(5000L))
    assert_eq(o1.length(), 0)
    let t1 = trig_engine
      .find_trigger_by_key(driver, "spec:b5_local_trig:ord_cancel_api")
      .unwrap()
    assert_eq(t1.status, @async_computations.ScheduledTriggerStatus::Cancelled)
    assert_eq(t1.attempts, 0)
    assert_eq(
      trig_engine.drain_due_triggers(controller, now_ms=Some(10000L)).length(),
      0,
    )

    // Case 2 (Real PG multi-connection): External concurrent tx updates host status="user_cancelled"
    // while `target_interaction` is in-flight and fails -> trigger MUST become Cancelled, NOT Pending!
    let _ = controller.create_fact(
      "B5Order",
      Map([
        ("id", @driver.SqlValue::Text("ord_ext_host")),
        ("status", @driver.SqlValue::Text("active")),
        ("org", @driver.SqlValue::Text("o_b5")),
        ("due_at_ms", @driver.SqlValue::Int(6000L)),
        ("fence", @driver.SqlValue::Int(1L)),
      ]),
    )
    action_mode = "ext_host_update"
    let o2 = trig_engine.drain_due_triggers(controller, now_ms=Some(6000L))
    assert_eq(o2.length(), 0)
    let t2 = trig_engine
      .find_trigger_by_key(driver, "spec:b5_local_trig:ord_ext_host")
      .unwrap()
    assert_eq(t2.status, @async_computations.ScheduledTriggerStatus::Cancelled)
    assert_eq(t2.attempts, 0)
    assert_eq(
      trig_engine.drain_due_triggers(controller, now_ms=Some(12000L)).length(),
      0,
    )

    // Case 3 (Real PG multi-connection): External concurrent tx updates related Org.tier="free"
    // while relation-path trigger's `target_interaction` is in-flight and fails -> Cancelled, NOT Pending!
    let _ = controller.create_fact(
      "B5Order",
      Map([
        ("id", @driver.SqlValue::Text("ord_ext_rel")),
        ("status", @driver.SqlValue::Text("vip_act")),
        ("org", @driver.SqlValue::Text("o_b5")),
        ("due_at_ms", @driver.SqlValue::Int(7000L)),
        ("fence", @driver.SqlValue::Int(1L)),
      ]),
    )
    action_mode = "ext_rel_update"
    let o3 = trig_engine.drain_due_triggers(controller, now_ms=Some(7000L))
    assert_eq(o3.length(), 0)
    let t3 = trig_engine
      .find_trigger_by_key(driver, "spec:b5_rel_trig:ord_ext_rel")
      .unwrap()
    assert_eq(t3.status, @async_computations.ScheduledTriggerStatus::Cancelled)
    assert_eq(t3.attempts, 0)
    assert_eq(
      trig_engine.drain_due_triggers(controller, now_ms=Some(14000L)).length(),
      0,
    )
    assert_eq(dispatch_calls, 3)
  }
}

///|
async test "[Q04-C02-BUG-M02-04] Relation-path trigger self-dispatch mutating related entity preserves lease across on_due_patches, single-target, and multi-stage retry on SQLite and real PostgreSQL" {
  let s = @driver.SqliteDriver::open_memory()
  let s_drv : &@driver.DatabaseDriver = s
  run_c02_bug_m02_04_related_entity_dispatch_suite(s_drv)
  s_drv.close()

  @driver.with_isolated_pg_db("q04_c02_b04", async fn(pg) {
    let p_drv : &@driver.DatabaseDriver = pg
    run_c02_bug_m02_04_related_entity_dispatch_suite(p_drv)
  })
}

///|
async test "[Q04-C02-BUG-M02-05] External cancel_trigger and concurrent external business tx cancellation never resurrected by failing trigger dispatch on SQLite and real PostgreSQL" {
  let s = @driver.SqliteDriver::open_memory()
  let s_drv : &@driver.DatabaseDriver = s
  run_c02_bug_m02_05_external_cancel_no_resurrection_suite(s_drv, false)
  s_drv.close()

  @driver.with_isolated_pg_db("q04_c02_b05", max_connections=6, async fn(pg) {
    let p_drv : &@driver.DatabaseDriver = pg
    run_c02_bug_m02_05_external_cancel_no_resurrection_suite(p_drv, true)
  })
}

///|
async test "[Q04-C02-06] Multi-replica concurrent drain_due_triggers and expired lease reclamation on SQLite and real PostgreSQL (10-conn pool, SKIP LOCKED)" {
  let s = @driver.SqliteDriver::open_memory()
  let s_drv : &@driver.DatabaseDriver = s
  run_c02_06_concurrent_drain_suite(s_drv, 20, 4)
  s_drv.close()

  @driver.with_isolated_pg_db("q04_c02_06", max_connections=10, async fn(pg) {
    let p_drv : &@driver.DatabaseDriver = pg
    run_c02_06_concurrent_drain_suite(p_drv, 40, 8)
  })
}
