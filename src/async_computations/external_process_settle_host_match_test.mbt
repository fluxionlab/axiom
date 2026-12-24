///|
/// End-to-end `ExternalProcessSpec.settle_host_match` and controlled co-owned property
/// settlement tests on SQLite and real PostgreSQL:
/// - `SettleOutcome::HostConditionUnsatisfied` with zero DB writes when host precondition
///   fails (boolean flag, `BoolExp::FieldRef` inequality, `Null` 3VL, and `state_property=None`
///   admin co-owned phase override)
/// - Idempotent re-invocation when condition remains unsatisfied
/// - Timeout trigger (`on_expired`) honoring `settle_host_match` without overwriting admin state
/// - Normal `Applied` settlement once precondition is satisfied, followed by `AlreadySettled`
///   and `StaleAttemptIgnored` semantics preservation.

///|
fn mk_settle_protected_interaction(
  name : String,
  action_name : String,
) -> @core.Interaction {
  @core.Interaction::new(
    name~,
    action=@core.Action::new(action_name),
    conditions=Some(
      @core.Conditions::single(
        @core.Condition::new(
          "allow_operator",
          handler_name=Some("allow_operator"),
        ),
      ),
    ),
    visibility=@core.InteractionVisibility::Protected,
  )
}

///|
async fn run_ep_settle_host_match_case(
  drv : &@driver.DatabaseDriver,
  label : String,
) -> Unit {
  let job = @core.Entity::new("SettleMatchJob", properties=[
    @core.Property::string("status", nullable=false),
    @core.Property::int(
      "attempt_fence",
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
    ),
    @core.Property::string("result_url", nullable=true),
    @core.Property::string("override_note", nullable=true),
    @core.Property::int("settled_at", nullable=true),
    @core.Property::boolean(
      "manual_locked",
      default_value=Some(@core.DefaultValueSpec::literal(Json::boolean(false))),
    ),
    @core.Property::int("applied_rev", nullable=true),
    @core.Property::int(
      "target_rev",
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(2.0))),
    ),
  ])

  // Second host entity without `state_property`, relying on `settle_host_match` on co-owned `phase`
  let stateless_job = @core.Entity::new("StatelessCoOwnJob", properties=[
    @core.Property::string("phase"),
    @core.Property::int(
      "attempt_fence",
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
    ),
    @core.Property::string("result_url", nullable=true),
  ])

  let create_job_it = mk_settle_protected_interaction(
    "CreateMediaJob", "create",
  )
  let admin_override_it = mk_settle_protected_interaction(
    "AdminOverrideJob", "update",
  )
  let stateless_start_it = mk_settle_protected_interaction(
    "CreateStatelessJob", "create",
  )
  let stateless_override_it = mk_settle_protected_interaction(
    "OverrideStatelessJob", "update",
  )

  let ep_media = @core.ExternalProcessSpec::new(
    name="media_settle_ep",
    host_entity="SettleMatchJob",
    attempt_fence_property="attempt_fence",
    outbox_topic="media.settle",
    state_property=Some("status"),
    trigger_state=Some("running"),
    timeout_ms=Some(5000L),
    on_completed=[
      @core.FieldPatchSpec::new(
        property="status",
        expr=@core.FieldPatchExpr::literal(Json::string("completed")),
      ),
      @core.FieldPatchSpec::new(
        property="result_url",
        expr=@core.FieldPatchExpr::OutcomePath("url"),
      ),
      @core.FieldPatchSpec::new(
        property="settled_at",
        expr=@core.FieldPatchExpr::NowMs,
      ),
    ],
    on_expired=[
      @core.FieldPatchSpec::new(
        property="status",
        expr=@core.FieldPatchExpr::literal(Json::string("expired")),
      ),
    ],
    co_owned_properties=["status", "result_url", "override_note"],
    settle_host_match=Some(
      @core.BoolExp::and_(
        @core.BoolExp::atom(
          "manual_locked",
          @core.MatchOp::eq(Json::boolean(false)),
        ),
        @core.BoolExp::field_ref(
          "applied_rev",
          @core.ScalarCompareOp::Lt,
          "target_rev",
        ),
      ),
    ),
  )

  let ep_stateless = @core.ExternalProcessSpec::new(
    name="stateless_coown_ep",
    host_entity="StatelessCoOwnJob",
    attempt_fence_property="attempt_fence",
    outbox_topic="stateless.settle",
    trigger_match=Some(
      @core.BoolExp::atom(
        "phase",
        @core.MatchOp::eq(Json::string("in_progress")),
      ),
    ),
    on_completed=[
      @core.FieldPatchSpec::new(
        property="phase",
        expr=@core.FieldPatchExpr::literal(Json::string("worker_done")),
      ),
      @core.FieldPatchSpec::new(
        property="result_url",
        expr=@core.FieldPatchExpr::OutcomePath("url"),
      ),
    ],
    co_owned_properties=["phase", "result_url"],
    settle_host_match=Some(
      @core.BoolExp::atom(
        "phase",
        @core.MatchOp::eq(Json::string("in_progress")),
      ),
    ),
  )

  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "settle_match_mod",
      entities=[job, stateless_job],
      interactions=[
        create_job_it, admin_override_it, stateless_start_it, stateless_override_it,
      ],
      external_processes=[ep_media, ep_stateless],
    ),
  ])

  let clock = @runtime.ManualClock::new(initial_ms=1000L)
  let ctrl = @runtime.Controller::new(schema, drv, @kernel.Cap::mint(), clock~)
  let ep_engine = @async_computations.ExternalProcessEngine::new(schema, clock~)
  let trig_engine = @async_computations.ScheduledTriggerEngine::new(
    schema,
    clock~,
  )
  ctrl.register_hook(ep_engine)
  ctrl.register_hook(trig_engine)
  ctrl.register_condition("allow_operator", fn(_ctx) { true })
  ctrl.setup()

  ctrl.register_action("CreateMediaJob", async fn(wctx, ctx) {
    let _ = wctx.create_fact(
      "SettleMatchJob",
      Map([
        ("id", ctx.payload.get("id").unwrap()),
        ("status", @driver.SqlValue::Text("running")),
        ("applied_rev", @driver.SqlValue::Int(1L)),
        ("target_rev", @driver.SqlValue::Int(2L)),
        ("manual_locked", @driver.SqlValue::Bool(false)),
      ]),
    )
  })
  ctrl.register_action("AdminOverrideJob", async fn(wctx, ctx) {
    let patch : Map[String, @driver.SqlValue] = Map([])
    match ctx.payload.get("result_url") {
      Some(v) => patch.set("result_url", v)
      None => ()
    }
    match ctx.payload.get("override_note") {
      Some(v) => patch.set("override_note", v)
      None => ()
    }
    match ctx.payload.get("manual_locked") {
      Some(v) => patch.set("manual_locked", v)
      None => ()
    }
    match ctx.payload.get("applied_rev") {
      Some(v) => patch.set("applied_rev", v)
      None => ()
    }
    match ctx.payload.get("target_rev") {
      Some(v) => patch.set("target_rev", v)
      None => ()
    }
    let updated = wctx.update_fact(
      "SettleMatchJob",
      @storage.MatchExp::And(
        @storage.MatchExp::Eq("id", ctx.payload.get("id").unwrap()),
        @storage.MatchExp::Eq(
          "attempt_fence",
          ctx.payload.get("fence").unwrap(),
        ),
      ),
      patch,
    )
    assert_eq(updated.length(), 1)
  })
  ctrl.register_action("CreateStatelessJob", async fn(wctx, ctx) {
    let _ = wctx.create_fact(
      "StatelessCoOwnJob",
      Map([
        ("id", ctx.payload.get("id").unwrap()),
        ("phase", @driver.SqlValue::Text("in_progress")),
      ]),
    )
  })
  ctrl.register_action("OverrideStatelessJob", async fn(wctx, ctx) {
    let updated = wctx.update_fact(
      "StatelessCoOwnJob",
      @storage.MatchExp::And(
        @storage.MatchExp::Eq("id", ctx.payload.get("id").unwrap()),
        @storage.MatchExp::Eq(
          "attempt_fence",
          ctx.payload.get("fence").unwrap(),
        ),
      ),
      Map([
        ("phase", @driver.SqlValue::Text("manual_done")),
        ("result_url", @driver.SqlValue::Text("https://admin.stateless")),
      ]),
    )
    assert_eq(updated.length(), 1)
  })

  // 1. Create running job -> EP sets attempt_fence=1 and stages timeout
  let _ = ctrl.dispatch(
    "CreateMediaJob",
    @runtime.InteractionContext::new(
      payload=Map([("id", @driver.SqlValue::Text("mj-1"))]),
    ),
  )
  let after_start = ctrl
    .find_one(
      "SettleMatchJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("mj-1")),
    )
    .unwrap()
  assert_eq(
    after_start.fields.get("status"),
    Some(@driver.SqlValue::Text("running")),
  )
  assert_eq(
    after_start.fields.get("attempt_fence"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // 2. Admin overrides co-owned columns with fence guard and sets manual_locked=true
  let _ = ctrl.dispatch(
    "AdminOverrideJob",
    @runtime.InteractionContext::new(
      payload=Map([
        ("id", @driver.SqlValue::Text("mj-1")),
        ("fence", @driver.SqlValue::Int(1L)),
        ("result_url", @driver.SqlValue::Text("https://admin.override")),
        ("override_note", @driver.SqlValue::Text("curated")),
        ("manual_locked", @driver.SqlValue::Bool(true)),
      ]),
    ),
  )

  // 3. Worker settles while manual_locked=true -> HostConditionUnsatisfied with ZERO DB writes
  clock.set(2000L)
  let skip_1 = @async_computations.settle_external_process(
    ctrl,
    "media_settle_ep",
    "mj-1",
    1L,
    @async_computations.ExternalProcessOutcome::Completed(
      Map([("url", Json::string("https://worker.stale"))]),
    ),
  )
  assert_eq(
    skip_1,
    @async_computations.SettleOutcome::HostConditionUnsatisfied(
      process_name="media_settle_ep",
      host_entity="SettleMatchJob",
      record_id="mj-1",
      attempt_fence=1L,
    ),
    msg=label + ": manual_locked=true must yield HostConditionUnsatisfied",
  )

  let after_skip_1 = ctrl
    .find_one(
      "SettleMatchJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("mj-1")),
    )
    .unwrap()
  assert_eq(
    after_skip_1.fields.get("status"),
    Some(@driver.SqlValue::Text("running")),
  )
  assert_eq(
    after_skip_1.fields.get("result_url"),
    Some(@driver.SqlValue::Text("https://admin.override")),
  )
  assert_eq(
    after_skip_1.fields.get("override_note"),
    Some(@driver.SqlValue::Text("curated")),
  )
  assert_eq(after_skip_1.fields.get("settled_at"), Some(@driver.SqlValue::Null))

  // Idempotent second call while still locked
  let skip_2 = @async_computations.settle_external_process(
    ctrl,
    "media_settle_ep",
    "mj-1",
    1L,
    @async_computations.ExternalProcessOutcome::Completed(
      Map([("url", Json::string("https://worker.stale2"))]),
    ),
  )
  assert_eq(skip_2, skip_1)

  // 4. Timeout expiry while manual_locked=true MUST also honor settle_host_match (zero host overwrite)
  clock.set(10000L)
  let drained = trig_engine.drain_due_triggers(ctrl)
  assert_eq(drained.length(), 1)
  match drained[0] {
    @async_computations.DrainTriggerOutcome::StaleFenceSkipped(reason~, ..) =>
      assert_true(
        reason.contains("settle_host_match"),
        msg=label + ": timeout drain must skip due to settle_host_match",
      )
    other =>
      fail(
        label +
        ": expected StaleFenceSkipped on unsatisfied settle_host_match timeout, got " +
        Debug::to_repr(other).to_string(),
      )
  }
  let after_timeout = ctrl
    .find_one(
      "SettleMatchJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("mj-1")),
    )
    .unwrap()
  assert_eq(
    after_timeout.fields.get("status"),
    Some(@driver.SqlValue::Text("running")),
  )
  assert_eq(
    after_timeout.fields.get("result_url"),
    Some(@driver.SqlValue::Text("https://admin.override")),
  )

  // 5. Unlock manual_locked=false, but fail BoolExp::FieldRef (applied_rev=2 == target_rev=2) -> HostConditionUnsatisfied
  let _ = ctrl.dispatch(
    "AdminOverrideJob",
    @runtime.InteractionContext::new(
      payload=Map([
        ("id", @driver.SqlValue::Text("mj-1")),
        ("fence", @driver.SqlValue::Int(1L)),
        ("manual_locked", @driver.SqlValue::Bool(false)),
        ("applied_rev", @driver.SqlValue::Int(2L)),
      ]),
    ),
  )
  let skip_field_ref = @async_computations.settle_external_process(
    ctrl,
    "media_settle_ep",
    "mj-1",
    1L,
    @async_computations.ExternalProcessOutcome::Completed(
      Map([("url", Json::string("https://worker.rev-blocked"))]),
    ),
  )
  assert_eq(
    skip_field_ref,
    @async_computations.SettleOutcome::HostConditionUnsatisfied(
      process_name="media_settle_ep",
      host_entity="SettleMatchJob",
      record_id="mj-1",
      attempt_fence=1L,
    ),
  )

  // 6. FieldRef with NULL (applied_rev=Null, target_rev=2) -> HostConditionUnsatisfied (SQL 3VL)
  let _ = ctrl.dispatch(
    "AdminOverrideJob",
    @runtime.InteractionContext::new(
      payload=Map([
        ("id", @driver.SqlValue::Text("mj-1")),
        ("fence", @driver.SqlValue::Int(1L)),
        ("applied_rev", @driver.SqlValue::Null),
      ]),
    ),
  )
  let skip_null = @async_computations.settle_external_process(
    ctrl,
    "media_settle_ep",
    "mj-1",
    1L,
    @async_computations.ExternalProcessOutcome::Completed(
      Map([("url", Json::string("https://worker.null-blocked"))]),
    ),
  )
  assert_eq(
    skip_null,
    @async_computations.SettleOutcome::HostConditionUnsatisfied(
      process_name="media_settle_ep",
      host_entity="SettleMatchJob",
      record_id="mj-1",
      attempt_fence=1L,
    ),
  )

  // 7. Satisfy settle_host_match (manual_locked=false && applied_rev=2 < target_rev=3) -> Applied!
  let _ = ctrl.dispatch(
    "AdminOverrideJob",
    @runtime.InteractionContext::new(
      payload=Map([
        ("id", @driver.SqlValue::Text("mj-1")),
        ("fence", @driver.SqlValue::Int(1L)),
        ("applied_rev", @driver.SqlValue::Int(2L)),
        ("target_rev", @driver.SqlValue::Int(3L)),
      ]),
    ),
  )
  clock.set(12000L)
  let applied = @async_computations.settle_external_process(
    ctrl,
    "media_settle_ep",
    "mj-1",
    1L,
    @async_computations.ExternalProcessOutcome::Completed(
      Map([("url", Json::string("https://worker.final"))]),
    ),
  )
  match applied {
    @async_computations.SettleOutcome::Applied(
      process_name="media_settle_ep",
      host_entity="SettleMatchJob",
      record_id="mj-1",
      attempt_fence=1L,
      mutation_count~,
      ..
    ) => assert_true(mutation_count > 0)
    other =>
      fail(
        label +
        ": expected Applied once settle_host_match satisfied, got " +
        Debug::to_repr(other).to_string(),
      )
  }
  let after_apply = ctrl
    .find_one(
      "SettleMatchJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("mj-1")),
    )
    .unwrap()
  assert_eq(
    after_apply.fields.get("status"),
    Some(@driver.SqlValue::Text("completed")),
  )
  assert_eq(
    after_apply.fields.get("result_url"),
    Some(@driver.SqlValue::Text("https://worker.final")),
  )
  assert_eq(
    after_apply.fields.get("settled_at"),
    Some(@driver.SqlValue::Int(12000L)),
  )

  // Duplicate settlement returns AlreadySettled; stale fence returns StaleAttemptIgnored
  let dup = @async_computations.settle_external_process(
    ctrl,
    "media_settle_ep",
    "mj-1",
    1L,
    @async_computations.ExternalProcessOutcome::Completed(
      Map([("url", Json::string("https://worker.dup"))]),
    ),
  )
  assert_true(
    dup is @async_computations.SettleOutcome::AlreadySettled(..),
    msg=label + ": duplicate settle must return AlreadySettled",
  )

  let stale = @async_computations.settle_external_process(
    ctrl,
    "media_settle_ep",
    "mj-1",
    99L,
    @async_computations.ExternalProcessOutcome::Completed(
      Map([("url", Json::string("https://worker.zombie"))]),
    ),
  )
  assert_true(
    stale is @async_computations.SettleOutcome::StaleAttemptIgnored(..),
    msg=label + ": stale fence must return StaleAttemptIgnored",
  )

  // 8. Stateless ExternalProcess (state_property=None): admin co-owned phase override
  //    prevents worker settlement via settle_host_match without overwriting new state
  let _ = ctrl.dispatch(
    "CreateStatelessJob",
    @runtime.InteractionContext::new(
      payload=Map([("id", @driver.SqlValue::Text("sj-1"))]),
    ),
  )
  let _ = ctrl.dispatch(
    "OverrideStatelessJob",
    @runtime.InteractionContext::new(
      payload=Map([
        ("id", @driver.SqlValue::Text("sj-1")),
        ("fence", @driver.SqlValue::Int(1L)),
      ]),
    ),
  )
  let sj_skip = @async_computations.settle_external_process(
    ctrl,
    "stateless_coown_ep",
    "sj-1",
    1L,
    @async_computations.ExternalProcessOutcome::Completed(
      Map([("url", Json::string("https://worker.overwrite"))]),
    ),
  )
  assert_eq(
    sj_skip,
    @async_computations.SettleOutcome::HostConditionUnsatisfied(
      process_name="stateless_coown_ep",
      host_entity="StatelessCoOwnJob",
      record_id="sj-1",
      attempt_fence=1L,
    ),
  )
  let sj_after = ctrl
    .find_one(
      "StatelessCoOwnJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sj-1")),
    )
    .unwrap()
  assert_eq(
    sj_after.fields.get("phase"),
    Some(@driver.SqlValue::Text("manual_done")),
  )
  assert_eq(
    sj_after.fields.get("result_url"),
    Some(@driver.SqlValue::Text("https://admin.stateless")),
  )
}

///|
async test "ExternalProcess settle_host_match idempotent skip and controlled co-owned write lifecycle on SQLite" {
  let drv = @driver.SqliteDriver::open_memory()
  run_ep_settle_host_match_case(drv, "SQLite")
  @driver.DatabaseDriver::close(drv)
}

///|
async test "ExternalProcess settle_host_match idempotent skip and controlled co-owned write lifecycle on PostgreSQL" {
  @driver.with_isolated_pg_db("ep_settle_match", async fn(pg) {
    run_ep_settle_host_match_case(pg, "PostgreSQL")
  })
}
