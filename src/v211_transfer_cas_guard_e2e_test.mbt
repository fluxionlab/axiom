///|
/// End-to-end heterogeneous event-source integration tests for per-transfer
/// `TransferCasGuard` on a single `RecordStateMachineSpec` declaring both
/// `version_property` (`expected_version_path`) and `fence_property`
/// (`expected_fence_path`), running on SQLite and real PostgreSQL across
/// native and JS targets.

///|
async fn run_heterogeneous_transfer_cas_guard_e2e(
  driver : &@axiom.DatabaseDriver,
  label : String,
) -> Unit {
  let order = @axiom.Entity::new("HeteroCasOrder", properties=[
    @axiom.Property::string("status", nullable=true),
    @axiom.Property::int("version", nullable=true),
    @axiom.Property::int(
      "generation_fence",
      default_value=Some(@axiom.DefaultValueSpec::literal(Json::number(1.0))),
    ),
    @axiom.Property::new(
      "due_at_ms",
      @axiom.PropertyKind::Scalar(@axiom.ScalarType::Timestamp),
    ),
    @axiom.Property::string("note", nullable=true),
  ])

  let user_edit = @axiom.Interaction::public(
    name="UserEditHeteroOrder",
    action=@axiom.Action::new(
      "UserEditHeteroOrder",
      kind=@axiom.ActionKind::Custom("custom"),
    ),
  )
  let user_confirm = @axiom.Interaction::public(
    name="UserConfirmHeteroOrder",
    action=@axiom.Action::new(
      "UserConfirmHeteroOrder",
      kind=@axiom.ActionKind::Custom("custom"),
    ),
  )
  let timer_expire = @axiom.Interaction::internal(
    name="TimerExpireHeteroOrder",
    action=@axiom.Action::new(
      "TimerExpireHeteroOrder",
      kind=@axiom.ActionKind::Custom("custom"),
    ),
  )
  let rearm = @axiom.Interaction::public(
    name="RearmHeteroOrder",
    action=@axiom.Action::new(
      "RearmHeteroOrder",
      kind=@axiom.ActionKind::Custom("custom"),
    ),
  )
  let webhook_settle = @axiom.Interaction::public(
    name="WebhookSettleHeteroOrder",
    action=@axiom.Action::new(
      "WebhookSettleHeteroOrder",
      kind=@axiom.ActionKind::Custom("custom"),
    ),
  )

  let rsm = @axiom.RecordStateMachineSpec::new(
    state_property="status",
    owned_properties=["note"],
    version_property=Some("version"),
    expected_version_path=Some("payload.expected_version"),
    fence_property=Some("generation_fence"),
    expected_fence_path=Some("payload.generation_fence"),
    states=[
      @axiom.StateNodeSpec::new("pending"),
      @axiom.StateNodeSpec::new("confirmed"),
      @axiom.StateNodeSpec::new("timed_out"),
      @axiom.StateNodeSpec::new("settled"),
    ],
    initial_state="pending",
    transfers=[
      // 1a. User concurrent self-loop edit: requires expected_version (Inherit), exempts fence (HostSnapshot)
      @axiom.RecordStateTransferSpec::new(
        current="pending",
        next="pending",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.order_id",
        trigger_match=Some(
          @axiom.BoolExp::atom(
            "interaction_name",
            @axiom.MatchOp::eq(Json::string("UserEditHeteroOrder")),
          ),
        ),
        patch_fields=[
          @axiom.FieldPatchSpec::new(
            property="note",
            expr=@axiom.FieldPatchExpr::EventPath("payload.note"),
          ),
        ],
        version_guard=@core.TransferCasGuard::Inherit,
        fence_guard=@core.TransferCasGuard::HostSnapshot,
      ),
      // 1b. User concurrent confirmation: requires expected_version (Inherit), exempts fence (HostSnapshot)
      @axiom.RecordStateTransferSpec::new(
        current="pending",
        next="confirmed",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.order_id",
        trigger_match=Some(
          @axiom.BoolExp::atom(
            "interaction_name",
            @axiom.MatchOp::eq(Json::string("UserConfirmHeteroOrder")),
          ),
        ),
        patch_fields=[
          @axiom.FieldPatchSpec::new(
            property="note",
            expr=@axiom.FieldPatchExpr::literal(
              Json::string("confirmed_by_user"),
            ),
          ),
        ],
        version_guard=@core.TransferCasGuard::Inherit,
        fence_guard=@core.TransferCasGuard::HostSnapshot,
      ),
      // 2. ScheduledTrigger timeout edge: exempts version (HostSnapshot), requires generation_fence (Inherit)
      @axiom.RecordStateTransferSpec::new(
        current="pending",
        next="timed_out",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.record_id",
        trigger_match=Some(
          @axiom.BoolExp::atom(
            "interaction_name",
            @axiom.MatchOp::eq(Json::string("TimerExpireHeteroOrder")),
          ),
        ),
        patch_fields=[
          @axiom.FieldPatchSpec::new(
            property="note",
            expr=@axiom.FieldPatchExpr::literal(
              Json::string("expired_by_timer"),
            ),
          ),
        ],
        version_guard=@core.TransferCasGuard::HostSnapshot,
        fence_guard=@core.TransferCasGuard::Inherit,
      ),
      // 3. External webhook / pure state transition edge: exempts both version & fence (HostSnapshot)
      @axiom.RecordStateTransferSpec::new(
        current="confirmed",
        next="settled",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.order_id",
        trigger_match=Some(
          @axiom.BoolExp::atom(
            "interaction_name",
            @axiom.MatchOp::eq(Json::string("WebhookSettleHeteroOrder")),
          ),
        ),
        patch_fields=[
          @axiom.FieldPatchSpec::new(
            property="note",
            expr=@axiom.FieldPatchExpr::literal(
              Json::string("settled_by_webhook"),
            ),
          ),
        ],
        version_guard=@core.TransferCasGuard::HostSnapshot,
        fence_guard=@core.TransferCasGuard::HostSnapshot,
      ),
    ],
  )

  let expire_trigger = @axiom.ScheduledTriggerSpec::new(
    name="hetero_order_expire_timer",
    host_entity="HeteroCasOrder",
    due_at_property="due_at_ms",
    fence_property=Some("generation_fence"),
    match_exp=Some(
      @axiom.BoolExp::atom(
        "status",
        @axiom.MatchOp::eq(Json::string("pending")),
      ),
    ),
    target_interaction=Some("TimerExpireHeteroOrder"),
  )

  let schema = @axiom.Schema::compile(
    [
      @axiom.SchemaModule::new(
        "hetero_transfer_cas_guard_mod",
        entities=[order],
        interactions=[
          user_edit, user_confirm, timer_expire, rearm, webhook_settle,
        ],
        // Each time an order is armed again is a new generation: a timer set for
        // an earlier one no longer passes the fence.
        external_processes=[
          @axiom.ExternalProcessSpec::new(
            name="hetero_order_generation",
            host_entity="HeteroCasOrder",
            attempt_fence_property="generation_fence",
            outbox_topic="hetero_order_generation",
            trigger_interaction_names=["RearmHeteroOrder"],
          ),
        ],
        computation_bindings=[
          @axiom.ComputationBinding::new(
            id=Some("hetero_order_rsm"),
            target=@axiom.BindingTarget::Properties(
              record="HeteroCasOrder",
              properties=ReadOnlyArray::from_array(rsm.all_owned_properties()),
            ),
            spec=@axiom.ComputationSpec::RecordStateMachine(rsm),
          ),
        ],
        scheduled_triggers=[expire_trigger],
      ),
    ],
    options=@axiom.CompileOptions::strict(),
  )

  let clock = @axiom.ManualClock::new(initial_ms=1000L)
  let managed = @axiom.new_managed_controller(schema, driver, clock~)
  let ctrl = managed.controller
  ctrl.register_action("UserEditHeteroOrder", fn(_wctx, _ictx) { () })
  ctrl.register_action("UserConfirmHeteroOrder", fn(_wctx, _ictx) { () })
  ctrl.register_action("TimerExpireHeteroOrder", fn(_wctx, _ictx) { () })
  ctrl.register_action("WebhookSettleHeteroOrder", fn(_wctx, _ictx) { () })
  ctrl.register_action("RearmHeteroOrder", async fn(wctx, ictx) {
    let _ = wctx.update_fact(
      "HeteroCasOrder",
      @axiom.MatchExp::Eq("id", ictx.payload.get("order_id").unwrap()),
      Map([("due_at_ms", ictx.payload.get("due_at_ms").unwrap())]),
    )
  })
  ctrl.setup()
  let rearm = async fn(id : String, due_at_ms : Int64) {
    let _ = managed.dispatch(
      "RearmHeteroOrder",
      @axiom.InteractionContext::new(
        payload=Map([
          ("order_id", @axiom.SqlValue::Text(id)),
          ("due_at_ms", @axiom.SqlValue::Int(due_at_ms)),
        ]),
      ),
    )
  }

  let expect_public_conflict = async fn(
    interaction_name : String,
    payload : Map[String, @axiom.SqlValue],
    expected_kind : @axiom.ConcurrencyConflictKind,
    case_name : String,
  ) -> Unit {
    let mut matched = false
    try {
      let _ = managed.dispatch(
        interaction_name,
        @axiom.InteractionContext::new(payload~),
      )
    } catch {
      @axiom.RuntimeError::ConcurrencyConflict(kind~, ..) =>
        if kind == expected_kind {
          matched = true
        } else {
          abort(
            label +
            " " +
            case_name +
            ": unexpected conflict kind " +
            Debug::to_repr(kind).to_string(),
          )
        }
      err => raise err
    }
    assert_true(matched, msg=label + " " + case_name + ": expected conflict")
  }

  let expect_internal_conflict = async fn(
    interaction_name : String,
    payload : Map[String, @axiom.SqlValue],
    expected_kind : @axiom.ConcurrencyConflictKind,
    case_name : String,
  ) -> Unit {
    let mut matched = false
    try {
      let _ = managed.dispatch_internal(
        interaction_name,
        @axiom.InteractionContext::new(payload~),
        credential=@axiom.InternalDispatchCredential::system(
          "hetero_cas_e2e_test",
        ),
      )
    } catch {
      @axiom.RuntimeError::ConcurrencyConflict(kind~, ..) =>
        if kind == expected_kind {
          matched = true
        } else {
          abort(
            label +
            " " +
            case_name +
            ": unexpected conflict kind " +
            Debug::to_repr(kind).to_string(),
          )
        }
      err => raise err
    }
    assert_true(matched, msg=label + " " + case_name + ": expected conflict")
  }

  // ---------------------------------------------------------------------------
  // Flow 1 + Flow 3: User concurrent version CAS edge + Webhook double-HostSnapshot edge
  // ---------------------------------------------------------------------------
  let ord_user_id = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "HeteroCasOrder",
      Map([("due_at_ms", @axiom.SqlValue::Int(50000L))]),
    )
    .id()
    .unwrap()

  // Missing / Null / non-integer / stale expected_version MUST fail closed with VersionConflict
  expect_public_conflict(
    "UserConfirmHeteroOrder",
    Map([("order_id", @axiom.SqlValue::Text(ord_user_id))]),
    @axiom.ConcurrencyConflictKind::VersionConflict,
    "user_confirm_missing_version",
  )
  expect_public_conflict(
    "UserConfirmHeteroOrder",
    Map([
      ("order_id", @axiom.SqlValue::Text(ord_user_id)),
      ("expected_version", @axiom.SqlValue::Null),
    ]),
    @axiom.ConcurrencyConflictKind::VersionConflict,
    "user_confirm_null_version",
  )
  expect_public_conflict(
    "UserConfirmHeteroOrder",
    Map([
      ("order_id", @axiom.SqlValue::Text(ord_user_id)),
      ("expected_version", @axiom.SqlValue::Text("bad")),
    ]),
    @axiom.ConcurrencyConflictKind::VersionConflict,
    "user_confirm_text_version",
  )
  expect_public_conflict(
    "UserConfirmHeteroOrder",
    Map([
      ("order_id", @axiom.SqlValue::Text(ord_user_id)),
      ("expected_version", @axiom.SqlValue::Float(0.5)),
    ]),
    @axiom.ConcurrencyConflictKind::VersionConflict,
    "user_confirm_float_version",
  )
  expect_public_conflict(
    "UserConfirmHeteroOrder",
    Map([
      ("order_id", @axiom.SqlValue::Text(ord_user_id)),
      ("expected_version", @axiom.SqlValue::Bool(true)),
    ]),
    @axiom.ConcurrencyConflictKind::VersionConflict,
    "user_confirm_bool_version",
  )
  expect_public_conflict(
    "UserConfirmHeteroOrder",
    Map([
      ("order_id", @axiom.SqlValue::Text(ord_user_id)),
      ("expected_version", @axiom.SqlValue::Int(99L)),
    ]),
    @axiom.ConcurrencyConflictKind::VersionConflict,
    "user_confirm_stale_version",
  )

  let untouched = managed
    .find_one(
      "HeteroCasOrder",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(ord_user_id)),
    )
    .unwrap()
  assert_eq(untouched.get("status"), Some(@axiom.SqlValue::Text("pending")))
  assert_eq(untouched.get("version"), Some(@axiom.SqlValue::Int(0L)))

  // Correct expected_version WITHOUT generation_fence succeeds and bumps version 0 -> 1
  let _ = managed.dispatch(
    "UserConfirmHeteroOrder",
    @axiom.InteractionContext::new(
      payload=Map([
        ("order_id", @axiom.SqlValue::Text(ord_user_id)),
        ("expected_version", @axiom.SqlValue::Int(0L)),
      ]),
    ),
  )
  let confirmed = managed
    .find_one(
      "HeteroCasOrder",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(ord_user_id)),
    )
    .unwrap()
  assert_eq(confirmed.get("status"), Some(@axiom.SqlValue::Text("confirmed")))
  assert_eq(confirmed.get("version"), Some(@axiom.SqlValue::Int(1L)))
  assert_eq(
    confirmed.get("note"),
    Some(@axiom.SqlValue::Text("confirmed_by_user")),
  )

  // External webhook edge (version_guard=HostSnapshot, fence_guard=HostSnapshot):
  // succeeds with NEITHER expected_version NOR generation_fence, and increments version 1 -> 2
  let _ = managed.dispatch(
    "WebhookSettleHeteroOrder",
    @axiom.InteractionContext::new(
      payload=Map([("order_id", @axiom.SqlValue::Text(ord_user_id))]),
    ),
  )
  let settled = managed
    .find_one(
      "HeteroCasOrder",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(ord_user_id)),
    )
    .unwrap()
  assert_eq(settled.get("status"), Some(@axiom.SqlValue::Text("settled")))
  assert_eq(settled.get("version"), Some(@axiom.SqlValue::Int(2L)))
  assert_eq(
    settled.get("note"),
    Some(@axiom.SqlValue::Text("settled_by_webhook")),
  )

  // Replaying webhook when already settled raises StateCasMismatch
  expect_public_conflict(
    "WebhookSettleHeteroOrder",
    Map([("order_id", @axiom.SqlValue::Text(ord_user_id))]),
    @axiom.ConcurrencyConflictKind::StateCasMismatch,
    "webhook_replay_wrong_state",
  )

  // ---------------------------------------------------------------------------
  // Flow 2: Real ScheduledTriggerSpec timeout edge (version_guard=HostSnapshot,
  //         fence_guard=Inherit -> payload.generation_fence)
  // ---------------------------------------------------------------------------
  let ord_timer_id = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "HeteroCasOrder",
      Map([("due_at_ms", @axiom.SqlValue::Int(3000L))]),
    )
    .id()
    .unwrap()
  // Armed again twice: generation_fence 1 -> 3, due at 5000L
  rearm(ord_timer_id, 4000L)
  rearm(ord_timer_id, 5000L)

  // User edits pending order first (version 0 -> 1, generation_fence remains 3)
  let _ = managed.dispatch(
    "UserEditHeteroOrder",
    @axiom.InteractionContext::new(
      payload=Map([
        ("order_id", @axiom.SqlValue::Text(ord_timer_id)),
        ("expected_version", @axiom.SqlValue::Int(0L)),
        ("note", @axiom.SqlValue::Text("edited_once")),
      ]),
    ),
  )
  // Stale user version (0) is now rejected
  expect_public_conflict(
    "UserEditHeteroOrder",
    Map([
      ("order_id", @axiom.SqlValue::Text(ord_timer_id)),
      ("expected_version", @axiom.SqlValue::Int(0L)),
      ("note", @axiom.SqlValue::Text("stale_edit")),
    ]),
    @axiom.ConcurrencyConflictKind::VersionConflict,
    "user_edit_stale_version",
  )

  // Stale / missing / Null / non-integer generation_fence on TimerExpireHeteroOrder
  // MUST fail closed with FenceLost and leave host untouched
  expect_internal_conflict(
    "TimerExpireHeteroOrder",
    Map([
      ("record_id", @axiom.SqlValue::Text(ord_timer_id)),
      ("generation_fence", @axiom.SqlValue::Int(2L)),
    ]),
    @axiom.ConcurrencyConflictKind::FenceLost,
    "timer_stale_fence",
  )
  expect_internal_conflict(
    "TimerExpireHeteroOrder",
    Map([("record_id", @axiom.SqlValue::Text(ord_timer_id))]),
    @axiom.ConcurrencyConflictKind::FenceLost,
    "timer_missing_fence",
  )
  expect_internal_conflict(
    "TimerExpireHeteroOrder",
    Map([
      ("record_id", @axiom.SqlValue::Text(ord_timer_id)),
      ("generation_fence", @axiom.SqlValue::Null),
    ]),
    @axiom.ConcurrencyConflictKind::FenceLost,
    "timer_null_fence",
  )
  expect_internal_conflict(
    "TimerExpireHeteroOrder",
    Map([
      ("record_id", @axiom.SqlValue::Text(ord_timer_id)),
      ("generation_fence", @axiom.SqlValue::Text("bad-fence")),
    ]),
    @axiom.ConcurrencyConflictKind::FenceLost,
    "timer_non_int_fence",
  )
  let before_drain = managed
    .find_one(
      "HeteroCasOrder",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(ord_timer_id)),
    )
    .unwrap()
  assert_eq(before_drain.get("status"), Some(@axiom.SqlValue::Text("pending")))
  assert_eq(before_drain.get("version"), Some(@axiom.SqlValue::Int(1L)))
  assert_eq(
    before_drain.get("generation_fence"),
    Some(@axiom.SqlValue::Int(3L)),
  )

  // Drain real ScheduledTriggerSpec at due_at_ms=5000L:
  // trigger injects payload.generation_fence=3L (without expected_version),
  // succeeds even though version already advanced to 1L, and increments version 1 -> 2!
  let outcomes = managed.drain_due_triggers(now_ms=Some(5000L))
  assert_eq(
    outcomes.length(),
    1,
    msg=label + ": expected exactly 1 due trigger fired",
  )
  match outcomes[0] {
    @axiom.DrainTriggerOutcome::Fired(record_id~, ..) =>
      assert_eq(record_id, ord_timer_id)
    other =>
      abort(
        label +
        ": expected DrainTriggerOutcome::Fired, got " +
        Debug::to_repr(other).to_string(),
      )
  }
  let expired = managed
    .find_one(
      "HeteroCasOrder",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(ord_timer_id)),
    )
    .unwrap()
  assert_eq(expired.get("status"), Some(@axiom.SqlValue::Text("timed_out")))
  assert_eq(expired.get("version"), Some(@axiom.SqlValue::Int(2L)))
  assert_eq(
    expired.get("note"),
    Some(@axiom.SqlValue::Text("expired_by_timer")),
  )

  // ---------------------------------------------------------------------------
  // Flow 2b: Real ScheduledTriggerSpec fence re-arming & stale-fence safety
  // ---------------------------------------------------------------------------
  let ord_rearm_id = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "HeteroCasOrder",
      Map([("due_at_ms", @axiom.SqlValue::Int(6000L))]),
    )
    .id()
    .unwrap()
  // Arming it again advances generation_fence (1 -> 2) and extends due_at_ms to 9000L
  rearm(ord_rearm_id, 9000L)
  // Draining at old due_at_ms=6000L fires nothing; stale fence 1L is rejected by RSM
  let early_out = managed.drain_due_triggers(now_ms=Some(6000L))
  assert_eq(early_out.length(), 0)
  expect_internal_conflict(
    "TimerExpireHeteroOrder",
    Map([
      ("record_id", @axiom.SqlValue::Text(ord_rearm_id)),
      ("generation_fence", @axiom.SqlValue::Int(1L)),
    ]),
    @axiom.ConcurrencyConflictKind::FenceLost,
    "rearmed_old_fence_rejected",
  )
  // Draining at new due_at_ms=9000L fires with generation_fence=2L and bumps version 0 -> 1
  let late_out = managed.drain_due_triggers(now_ms=Some(9000L))
  assert_eq(late_out.length(), 1)
  assert_true(late_out[0] is @axiom.DrainTriggerOutcome::Fired(..))
  let rearm_done = managed
    .find_one(
      "HeteroCasOrder",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(ord_rearm_id)),
    )
    .unwrap()
  assert_eq(rearm_done.get("status"), Some(@axiom.SqlValue::Text("timed_out")))
  assert_eq(rearm_done.get("version"), Some(@axiom.SqlValue::Int(1L)))
  assert_eq(rearm_done.get("generation_fence"), Some(@axiom.SqlValue::Int(2L)))
}

///|
async test "Heterogeneous TransferCasGuard E2E (user version CAS + ScheduledTrigger fence timeout + webhook snapshot) on SQLite and PostgreSQL" {
  let sqlite = @axiom.SqliteDriver::open_memory()
  defer @async.protect_from_cancel(async fn() {
    @axiom.DatabaseDriver::close(sqlite)
  })
  run_heterogeneous_transfer_cas_guard_e2e(sqlite, "sqlite")

  @axiom.with_isolated_pg_db("v211_transfer_cas_e2e", async fn(pg) {
    run_heterogeneous_transfer_cas_guard_e2e(pg, "postgres")
  })
}
