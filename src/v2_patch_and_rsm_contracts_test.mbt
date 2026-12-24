///|
/// End-to-end dual-database (SQLite + real PostgreSQL) contract tests for:
/// 1. Extended patch & scalar AST (`ScalarExpr::If`, `FieldPatchExpr::If`, `SubDecimal`,
///    `AddInt`, `SubInt`), `CheckConstraint` `CASE WHEN` DDL, and unified fail-fast
///    `Div`/`Mod` divide-by-zero parity across synchronous and asynchronous evaluators;
/// 2. Natural-key `RecordStateMachine` targeting via `target_lookup_key`;
/// 3. Relation-host single-SQL `WHERE` conditional CAS (`compare_and_set_relation_in_tx`)
///    including multi-connection PostgreSQL concurrency serialization;
/// 4. Runtime `DerivedFieldGuard` enforcement on `ExternalProcess` non-state patch columns
///    and `ScheduledTrigger.on_due_patches` columns.

///|
fn v2_pr_dec(raw : String) -> @axiom.DecimalValue {
  @axiom.DecimalValue::from_string(raw) catch {
    _ => abort("invalid decimal literal: " + raw)
  }
}

///|
async fn run_patch_eval_div_mod_zero_parity_suite(
  driver : &@axiom.DatabaseDriver,
) -> Unit {
  let acct = @axiom.Entity::new(
    "ParityAccount",
    properties=[
      @axiom.Property::string("code"),
      @axiom.Property::string("tier"),
      @axiom.Property::decimal(
        "balance",
        precision=18,
        scale=4,
        default_value=Some(
          @axiom.DefaultValueSpec::literal(Json::string("100.0000")),
        ),
      ),
      @axiom.Property::int(
        "points",
        default_value=Some(@axiom.DefaultValueSpec::literal(Json::number(10.0))),
      ),
      @axiom.Property::int("denom_i"),
      @axiom.Property::float("denom_f"),
      @axiom.Property::decimal("denom_d", precision=10, scale=2),
      @axiom.Property::string("status", nullable=true),
      @axiom.Property::int(
        "attempt_fence",
        default_value=Some(@axiom.DefaultValueSpec::literal(Json::number(0.0))),
      ),
      @axiom.Property::string("ep_note", nullable=true),
      @axiom.Property::timestamp("due_at", nullable=true),
      @axiom.Property::int(
        "due_hits",
        default_value=Some(@axiom.DefaultValueSpec::literal(Json::number(0.0))),
      ),
      @axiom.Property::int("calc_out", nullable=true),
    ],
    check_constraints=[
      // SQL `CASE WHEN tier = 'vip' THEN balance >= -50.0000 ELSE balance >= 0.0000 END`
      @axiom.CheckConstraint::new(
        "chk_tier_min_balance",
        @axiom.ScalarExpr::gte(
          @axiom.ScalarExpr::col("balance"),
          @axiom.ScalarExpr::if_(
            cond=@axiom.ScalarExpr::eq(
              @axiom.ScalarExpr::col("tier"),
              @axiom.ScalarExpr::str("vip"),
            ),
            then_expr=@axiom.ScalarExpr::decimal(v2_pr_dec("-50.00")),
            else_expr=@axiom.ScalarExpr::decimal(v2_pr_dec("0.00")),
          ),
        ),
      ),
    ],
  )

  let apply_ok = @axiom.Interaction::public(
    name="ApplyGoodPatch",
    action=@axiom.Action::new(
      "ApplyGoodPatch",
      kind=@axiom.ActionKind::Custom("ApplyGoodPatch"),
    ),
  )
  let apply_div_i = @axiom.Interaction::public(
    name="ApplySyncDivIntZero",
    action=@axiom.Action::new(
      "ApplySyncDivIntZero",
      kind=@axiom.ActionKind::Custom("ApplySyncDivIntZero"),
    ),
  )
  let apply_mod_i = @axiom.Interaction::public(
    name="ApplySyncModIntZero",
    action=@axiom.Action::new(
      "ApplySyncModIntZero",
      kind=@axiom.ActionKind::Custom("ApplySyncModIntZero"),
    ),
  )
  let apply_div_f = @axiom.Interaction::public(
    name="ApplySyncDivFloatZero",
    action=@axiom.Action::new(
      "ApplySyncDivFloatZero",
      kind=@axiom.ActionKind::Custom("ApplySyncDivFloatZero"),
    ),
  )
  let apply_div_d = @axiom.Interaction::public(
    name="ApplySyncDivDecZero",
    action=@axiom.Action::new(
      "ApplySyncDivDecZero",
      kind=@axiom.ActionKind::Custom("ApplySyncDivDecZero"),
    ),
  )
  let apply_mod_d = @axiom.Interaction::public(
    name="ApplySyncModDecZero",
    action=@axiom.Action::new(
      "ApplySyncModDecZero",
      kind=@axiom.ActionKind::Custom("ApplySyncModDecZero"),
    ),
  )
  let start_ep = @axiom.Interaction::public(
    name="StartParityEp",
    action=@axiom.Action::new(
      "StartParityEp",
      kind=@axiom.ActionKind::Custom("StartParityEp"),
    ),
  )

  let rsm = @axiom.RecordStateMachineSpec::new(
    state_property="status",
    owned_properties=["balance", "points", "calc_out"],
    states=[
      @axiom.StateNodeSpec::new("ready"),
      @axiom.StateNodeSpec::new("patched"),
      @axiom.StateNodeSpec::new("running"),
      @axiom.StateNodeSpec::new("done"),
      @axiom.StateNodeSpec::new("failed"),
    ],
    initial_state="ready",
    transfers=[
      @axiom.RecordStateTransferSpec::new(
        current="ready",
        next="patched",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.id",
        trigger_match=Some(
          @axiom.BoolExp::atom(
            "interaction_name",
            @axiom.MatchOp::eq(Json::string("ApplyGoodPatch")),
          ),
        ),
        patch_fields=[
          @axiom.FieldPatchSpec::new(
            property="balance",
            expr=@axiom.FieldPatchExpr::If(
              cond=@axiom.ScalarExpr::eq(
                @axiom.ScalarExpr::col("tier"),
                @axiom.ScalarExpr::str("vip"),
              ),
              then_expr=@axiom.FieldPatchExpr::SubDecimal(
                field="balance",
                delta_expr=@axiom.FieldPatchExpr::EventPath("payload.delta"),
              ),
              else_expr=@axiom.FieldPatchExpr::AddDecimal(
                field="balance",
                delta_expr=@axiom.FieldPatchExpr::EventPath("payload.delta"),
              ),
            ),
          ),
          @axiom.FieldPatchSpec::new(
            property="points",
            expr=@axiom.FieldPatchExpr::AddInt(
              field="points",
              delta_expr=@axiom.FieldPatchExpr::EventPath("payload.pts"),
            ),
          ),
          // Short-circuit `ScalarExpr::If` must NOT evaluate `10 / denom_i` when `denom_i == 0`
          @axiom.FieldPatchSpec::new(
            property="calc_out",
            expr=@axiom.FieldPatchExpr::Scalar(
              @axiom.ScalarExpr::if_(
                cond=@axiom.ScalarExpr::ne(
                  @axiom.ScalarExpr::col("denom_i"),
                  @axiom.ScalarExpr::int(0L),
                ),
                then_expr=@axiom.ScalarExpr::div(
                  @axiom.ScalarExpr::int(10L),
                  @axiom.ScalarExpr::col("denom_i"),
                ),
                else_expr=@axiom.ScalarExpr::int(77L),
              ),
            ),
          ),
        ],
      ),
      @axiom.RecordStateTransferSpec::new(
        current="patched",
        next="running",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.id",
        trigger_match=Some(
          @axiom.BoolExp::atom(
            "interaction_name",
            @axiom.MatchOp::eq(Json::string("StartParityEp")),
          ),
        ),
        patch_fields=[
          @axiom.FieldPatchSpec::new(
            property="points",
            expr=@axiom.FieldPatchExpr::SubInt(
              field="points",
              delta_expr=@axiom.FieldPatchExpr::EventPath("payload.sub_pts"),
            ),
          ),
        ],
      ),
      @axiom.RecordStateTransferSpec::new(
        current="ready",
        next="failed",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.id",
        trigger_match=Some(
          @axiom.BoolExp::atom(
            "interaction_name",
            @axiom.MatchOp::eq(Json::string("ApplySyncDivIntZero")),
          ),
        ),
        patch_fields=[
          @axiom.FieldPatchSpec::new(
            property="calc_out",
            expr=@axiom.FieldPatchExpr::Scalar(
              @axiom.ScalarExpr::div(
                @axiom.ScalarExpr::int(10L),
                @axiom.ScalarExpr::col("denom_i"),
              ),
            ),
          ),
        ],
      ),
      @axiom.RecordStateTransferSpec::new(
        current="ready",
        next="failed",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.id",
        trigger_match=Some(
          @axiom.BoolExp::atom(
            "interaction_name",
            @axiom.MatchOp::eq(Json::string("ApplySyncModIntZero")),
          ),
        ),
        patch_fields=[
          @axiom.FieldPatchSpec::new(
            property="calc_out",
            expr=@axiom.FieldPatchExpr::Scalar(
              @axiom.ScalarExpr::Binary(
                op=@axiom.ScalarBinaryOp::Mod,
                lhs=@axiom.ScalarExpr::int(10L),
                rhs=@axiom.ScalarExpr::col("denom_i"),
              ),
            ),
          ),
        ],
      ),
      @axiom.RecordStateTransferSpec::new(
        current="ready",
        next="failed",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.id",
        trigger_match=Some(
          @axiom.BoolExp::atom(
            "interaction_name",
            @axiom.MatchOp::eq(Json::string("ApplySyncDivFloatZero")),
          ),
        ),
        patch_fields=[
          @axiom.FieldPatchSpec::new(
            property="calc_out",
            expr=@axiom.FieldPatchExpr::Scalar(
              @axiom.ScalarExpr::div(
                @axiom.ScalarExpr::float(10.0),
                @axiom.ScalarExpr::col("denom_f"),
              ),
            ),
          ),
        ],
      ),
      @axiom.RecordStateTransferSpec::new(
        current="ready",
        next="failed",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.id",
        trigger_match=Some(
          @axiom.BoolExp::atom(
            "interaction_name",
            @axiom.MatchOp::eq(Json::string("ApplySyncDivDecZero")),
          ),
        ),
        patch_fields=[
          @axiom.FieldPatchSpec::new(
            property="balance",
            expr=@axiom.FieldPatchExpr::Scalar(
              @axiom.ScalarExpr::div(
                @axiom.ScalarExpr::col("balance"),
                @axiom.ScalarExpr::col("denom_d"),
              ),
            ),
          ),
        ],
      ),
      @axiom.RecordStateTransferSpec::new(
        current="ready",
        next="failed",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.id",
        trigger_match=Some(
          @axiom.BoolExp::atom(
            "interaction_name",
            @axiom.MatchOp::eq(Json::string("ApplySyncModDecZero")),
          ),
        ),
        patch_fields=[
          @axiom.FieldPatchSpec::new(
            property="balance",
            expr=@axiom.FieldPatchExpr::Scalar(
              @axiom.ScalarExpr::Binary(
                op=@axiom.ScalarBinaryOp::Mod,
                lhs=@axiom.ScalarExpr::col("balance"),
                rhs=@axiom.ScalarExpr::col("denom_d"),
              ),
            ),
          ),
        ],
      ),
    ],
  )

  let ep = @axiom.ExternalProcessSpec::new(
    name="parity_ep",
    host_entity="ParityAccount",
    attempt_fence_property="attempt_fence",
    outbox_topic="parity.jobs",
    state_property=Some("status"),
    trigger_state=Some("running"),
    on_completed=[
      @axiom.FieldPatchSpec::new(
        property="status",
        expr=@axiom.FieldPatchExpr::If(
          cond=@axiom.ScalarExpr::eq(
            @axiom.ScalarExpr::col("tier"),
            @axiom.ScalarExpr::str("vip"),
          ),
          then_expr=@axiom.FieldPatchExpr::literal(Json::string("done")),
          else_expr=@axiom.FieldPatchExpr::literal(Json::string("done")),
        ),
      ),
      @axiom.FieldPatchSpec::new(
        property="balance",
        expr=@axiom.FieldPatchExpr::SubDecimal(
          field="balance",
          delta_expr=@axiom.FieldPatchExpr::OutcomePath("fee"),
        ),
      ),
      @axiom.FieldPatchSpec::new(
        property="points",
        expr=@axiom.FieldPatchExpr::AddInt(
          field="points",
          delta_expr=@axiom.FieldPatchExpr::OutcomePath("bonus"),
        ),
      ),
      @axiom.FieldPatchSpec::new(
        property="ep_note",
        expr=@axiom.FieldPatchExpr::OutcomePath("note"),
      ),
    ],
    // Exercise async Div-by-zero fail-fast parity on `Failed` settlement
    on_failed=[
      @axiom.FieldPatchSpec::new(
        property="status",
        expr=@axiom.FieldPatchExpr::literal(Json::string("failed")),
      ),
      @axiom.FieldPatchSpec::new(
        property="balance",
        expr=@axiom.FieldPatchExpr::Scalar(
          @axiom.ScalarExpr::div(
            @axiom.ScalarExpr::col("balance"),
            @axiom.ScalarExpr::col("denom_d"),
          ),
        ),
      ),
    ],
  )

  let due_trig = @axiom.ScheduledTriggerSpec::new(
    name="parity_due",
    host_entity="ParityAccount",
    due_at_property="due_at",
    on_due_patches=[
      @axiom.FieldPatchSpec::new(
        property="due_hits",
        expr=@axiom.FieldPatchExpr::IncrementInt(field="due_hits", delta=1L),
      ),
    ],
  )

  let schema = @axiom.Schema::compile([
    @axiom.SchemaModule::new(
      "parity_mod",
      entities=[acct],
      interactions=[
        apply_ok, apply_div_i, apply_mod_i, apply_div_f, apply_div_d, apply_mod_d,
        start_ep,
      ],
      computation_bindings=[
        @axiom.ComputationBinding::new(
          id=Some("parity_rsm"),
          target=@axiom.BindingTarget::Properties(
            record="ParityAccount",
            properties=ReadOnlyArray::from_array(rsm.all_owned_properties()),
          ),
          spec=@axiom.ComputationSpec::RecordStateMachine(rsm),
        ),
      ],
      external_processes=[ep],
      scheduled_triggers=[due_trig],
    ),
  ])

  let clock = @axiom.ManualClock::new(initial_ms=1000L)
  let ctrl = @axiom.Controller::new(
    schema,
    driver,
    clock~,
    registry=@axiom.builtin_computation_registry(),
  )
  let ep_engine = @axiom.ExternalProcessEngine::new(schema, clock~)
  let trig_engine = @axiom.ScheduledTriggerEngine::new(schema, clock~)
  ep_engine.attach(ctrl)
  trig_engine.attach(ctrl)
  for
    iname in [
      "ApplyGoodPatch", "ApplySyncDivIntZero", "ApplySyncModIntZero", "ApplySyncDivFloatZero",
      "ApplySyncDivDecZero", "ApplySyncModDecZero", "StartParityEp",
    ] {
    ctrl.register_action(iname, fn(_wctx, _ictx) { () })
  }
  ctrl.setup()

  // 1. DerivedFieldGuard blocks direct fact writes to ExternalProcess non-state `ep_note` and ScheduledTrigger `due_hits`
  let ep_note_blocked = try {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "ParityAccount",
        Map([
          ("id", @axiom.SqlValue::Text("bad_ep_write")),
          ("code", @axiom.SqlValue::Text("bad1")),
          ("tier", @axiom.SqlValue::Text("std")),
          ("denom_i", @axiom.SqlValue::Int(0L)),
          ("denom_f", @axiom.SqlValue::Float(0.0)),
          ("denom_d", @axiom.SqlValue::Decimal(v2_pr_dec("0.00"))),
          ("ep_note", @axiom.SqlValue::Text("forged")),
        ]),
      )
    false
  } catch {
    @axiom.RuntimeError::DerivedFieldWriteForbidden(
      entity="ParityAccount",
      field="ep_note",
    ) => true
    _ => false
  }
  assert_true(ep_note_blocked)

  let due_hits_blocked = try {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "ParityAccount",
        Map([
          ("id", @axiom.SqlValue::Text("bad_st_write")),
          ("code", @axiom.SqlValue::Text("bad2")),
          ("tier", @axiom.SqlValue::Text("std")),
          ("denom_i", @axiom.SqlValue::Int(0L)),
          ("denom_f", @axiom.SqlValue::Float(0.0)),
          ("denom_d", @axiom.SqlValue::Decimal(v2_pr_dec("0.00"))),
          ("due_hits", @axiom.SqlValue::Int(99L)),
        ]),
      )
    false
  } catch {
    @axiom.RuntimeError::DerivedFieldWriteForbidden(
      entity="ParityAccount",
      field="due_hits",
    ) => true
    _ => false
  }
  assert_true(due_hits_blocked)

  // 2. Create two valid accounts: VIP (can go negative down to -50) and standard (must stay >= 0)
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "ParityAccount",
      Map([
        ("id", @axiom.SqlValue::Text("pa_vip")),
        ("code", @axiom.SqlValue::Text("vip-1")),
        ("tier", @axiom.SqlValue::Text("vip")),
        ("denom_i", @axiom.SqlValue::Int(0L)),
        ("denom_f", @axiom.SqlValue::Float(0.0)),
        ("denom_d", @axiom.SqlValue::Decimal(v2_pr_dec("0.00"))),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "ParityAccount",
      Map([
        ("id", @axiom.SqlValue::Text("pa_zero")),
        ("code", @axiom.SqlValue::Text("zero-1")),
        ("tier", @axiom.SqlValue::Text("std")),
        ("denom_i", @axiom.SqlValue::Int(0L)),
        ("denom_f", @axiom.SqlValue::Float(0.0)),
        ("denom_d", @axiom.SqlValue::Decimal(v2_pr_dec("0.00"))),
      ]),
    )

  // 3. Sync RecordStateMachine: all 5 Div/Mod by zero interactions MUST fail fast with ComputationFailed
  for
    zero_inter in [
      "ApplySyncDivIntZero", "ApplySyncModIntZero", "ApplySyncDivFloatZero", "ApplySyncDivDecZero",
      "ApplySyncModDecZero",
    ] {
    let sync_failed = try {
      let _ = ctrl.dispatch(
        zero_inter,
        @axiom.InteractionContext::new(
          payload=Map([("id", @axiom.SqlValue::Text("pa_zero"))]),
        ),
      )
      false
    } catch {
      @axiom.RuntimeError::ComputationFailed(..) => true
      _ => false
    }
    assert_true(sync_failed)
  }
  // Verify rolled-back row stayed in "ready" state
  let pa_zero_after = ctrl
    .find_one(
      "ParityAccount",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("pa_zero")),
    )
    .unwrap()
  assert_eq(pa_zero_after.get("status"), Some(@axiom.SqlValue::Text("ready")))

  // 4. Sync RecordStateMachine: If + SubDecimal + AddInt + short-circuit ScalarExpr::If
  // VIP starts at 100.0000; subtracting 120.2500 -> -20.2500 (permitted by `CASE WHEN tier='vip' THEN -50 ELSE 0 END`!)
  let _ = ctrl.dispatch(
    "ApplyGoodPatch",
    @axiom.InteractionContext::new(
      payload=Map([
        ("id", @axiom.SqlValue::Text("pa_vip")),
        ("delta", @axiom.SqlValue::Text("120.2500")),
        ("pts", @axiom.SqlValue::Int(5L)),
      ]),
    ),
  )
  let vip_patched = ctrl
    .find_one(
      "ParityAccount",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("pa_vip")),
    )
    .unwrap()
  assert_eq(vip_patched.get("status"), Some(@axiom.SqlValue::Text("patched")))
  assert_eq(
    vip_patched.get("balance"),
    Some(@axiom.SqlValue::Decimal(v2_pr_dec("-20.2500"))),
  )
  assert_eq(vip_patched.get("points"), Some(@axiom.SqlValue::Int(15L)))
  assert_eq(vip_patched.get("calc_out"), Some(@axiom.SqlValue::Int(77L)))

  // Transition to "running" via SubInt (points: 15 - 4 = 11) -> triggers ExternalProcess attempt_fence = 1
  let _ = ctrl.dispatch(
    "StartParityEp",
    @axiom.InteractionContext::new(
      payload=Map([
        ("id", @axiom.SqlValue::Text("pa_vip")),
        ("sub_pts", @axiom.SqlValue::Int(4L)),
      ]),
    ),
  )
  let vip_run = ctrl
    .find_one(
      "ParityAccount",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("pa_vip")),
    )
    .unwrap()
  assert_eq(vip_run.get("points"), Some(@axiom.SqlValue::Int(11L)))
  assert_eq(vip_run.get("attempt_fence"), Some(@axiom.SqlValue::Int(1L)))

  // 5. Async ExternalProcess: Failed outcome triggers Div-by-zero -> fails fast with ComputationFailed/InvalidConfiguration
  let async_div_failed = try {
    let _ = @axiom.settle_external_process(
      ctrl,
      "parity_ep",
      "pa_vip",
      1L,
      @axiom.ExternalProcessOutcome::Failed(Map([])),
    )
    false
  } catch {
    @axiom.AsyncError::InvalidConfiguration(msg) =>
      msg.contains("division by zero")
    @axiom.AsyncError::Runtime(
      @axiom.RuntimeError::ComputationFailed(message~, ..),
    ) => message.contains("division by zero")
    _ => false
  }
  assert_true(async_div_failed)

  // 6. Async ExternalProcess: Completed outcome applies If + SubDecimal + AddInt (-20.2500 - 5.5000 = -25.7500, points 11 + 9 = 20)
  let settled = @axiom.settle_external_process(
    ctrl,
    "parity_ep",
    "pa_vip",
    1L,
    @axiom.ExternalProcessOutcome::Completed(
      Map([
        ("fee", Json::string("5.5000")),
        ("bonus", Json::number(9.0)),
        ("note", Json::string("settled-ok")),
      ]),
    ),
  )
  match settled {
    @axiom.SettleOutcome::Applied(attempt_fence=1L, ..) => ()
    other => fail("expected Applied, got " + @debug.to_string(other))
  }
  let vip_done = ctrl
    .find_one(
      "ParityAccount",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("pa_vip")),
    )
    .unwrap()
  assert_eq(vip_done.get("status"), Some(@axiom.SqlValue::Text("done")))
  assert_eq(
    vip_done.get("balance"),
    Some(@axiom.SqlValue::Decimal(v2_pr_dec("-25.7500"))),
  )
  assert_eq(vip_done.get("points"), Some(@axiom.SqlValue::Int(20L)))
  assert_eq(vip_done.get("ep_note"), Some(@axiom.SqlValue::Text("settled-ok")))

  // 7. CheckConstraint `ScalarExpr::If` rejects standard tier balance < 0 on both SQLite & PostgreSQL
  let chk_rejected = try {
    let _ = ctrl.dispatch(
      "ApplyGoodPatch",
      @axiom.InteractionContext::new(
        payload=Map([
          ("id", @axiom.SqlValue::Text("pa_zero")),
          ("delta", @axiom.SqlValue::Text("-105.0000")),
          ("pts", @axiom.SqlValue::Int(1L)),
        ]),
      ),
    )
    false
  } catch {
    @axiom.RuntimeError::Storage(
      @axiom.StorageError::CheckConstraintViolation(..),
    ) => true
    other =>
      fail("expected CheckConstraintViolation, got " + @debug.to_string(other))
  }
  assert_true(chk_rejected)
}

///|
async test "patch_eval_div_mod_zero_parity: sync and async If, SubDecimal, AddInt, SubInt, CheckConstraint CASE, and Div/Mod zero parity on SQLite and real PostgreSQL" {
  let sqlite_drv = @axiom.SqliteDriver::open_memory()
  let sqlite_ref : &@axiom.DatabaseDriver = sqlite_drv
  run_patch_eval_div_mod_zero_parity_suite(sqlite_ref)
  sqlite_ref.close()

  @axiom.with_isolated_pg_db("patch_eval_parity", async fn(pg) {
    let pg_ref : &@axiom.DatabaseDriver = pg
    run_patch_eval_div_mod_zero_parity_suite(pg_ref)
  })
}

///|
async fn run_target_lookup_key_rsm_suite(
  driver : &@axiom.DatabaseDriver,
) -> Unit {
  let org_summary = @axiom.Entity::new("OrgLedgerSummary", properties=[
    @axiom.Property::string("org_code"),
    @axiom.Property::decimal(
      "total_available",
      precision=18,
      scale=4,
      default_value=Some(
        @axiom.DefaultValueSpec::literal(Json::string("0.0000")),
      ),
    ),
  ])
  let wallet = @axiom.Entity::new(
    "WorkspaceWallet",
    properties=[
      @axiom.Property::string("org_code"),
      @axiom.Property::string("workspace_id"),
      @axiom.Property::string("status", nullable=true),
      @axiom.Property::decimal(
        "available",
        precision=18,
        scale=4,
        default_value=Some(
          @axiom.DefaultValueSpec::literal(Json::string("200.0000")),
        ),
      ),
      @axiom.Property::decimal(
        "reserved",
        precision=18,
        scale=4,
        default_value=Some(
          @axiom.DefaultValueSpec::literal(Json::string("0.0000")),
        ),
      ),
      @axiom.Property::int(
        "version",
        default_value=Some(@axiom.DefaultValueSpec::literal(Json::number(0.0))),
      ),
    ],
    constraints=[
      @axiom.UniqueConstraint::new("uq_wallet_workspace", ["workspace_id"]),
    ],
  )
  let reserve_inter = @axiom.Interaction::public(
    name="ReserveByWorkspace",
    action=@axiom.Action::new(
      "ReserveByWorkspace",
      kind=@axiom.ActionKind::Custom("ReserveByWorkspace"),
    ),
  )
  let wallet_rsm = @axiom.RecordStateMachineSpec::new(
    state_property="status",
    owned_properties=["available", "reserved"],
    target_lookup_key=Some("workspace_id"),
    version_property=Some("version"),
    expected_version_path=Some("payload.expected_version"),
    states=[
      @axiom.StateNodeSpec::new("active"),
      @axiom.StateNodeSpec::new("frozen"),
    ],
    initial_state="active",
    transfers=[
      @axiom.RecordStateTransferSpec::new(
        current="active",
        next="active",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.workspace_id",
        trigger_match=Some(
          @axiom.BoolExp::atom(
            "interaction_name",
            @axiom.MatchOp::eq(Json::string("ReserveByWorkspace")),
          ),
        ),
        patch_fields=[
          @axiom.FieldPatchSpec::new(
            property="available",
            expr=@axiom.FieldPatchExpr::SubDecimal(
              field="available",
              delta_expr=@axiom.FieldPatchExpr::EventPath("payload.amount"),
            ),
          ),
          @axiom.FieldPatchSpec::new(
            property="reserved",
            expr=@axiom.FieldPatchExpr::AddDecimal(
              field="reserved",
              delta_expr=@axiom.FieldPatchExpr::EventPath("payload.amount"),
            ),
          ),
        ],
      ),
    ],
  )
  let schema = @axiom.Schema::compile([
    @axiom.SchemaModule::new(
      "wallet_lookup_mod",
      entities=[org_summary, wallet],
      interactions=[reserve_inter],
      computation_bindings=[
        @axiom.ComputationBinding::new(
          id=Some("wallet_rsm_by_ws"),
          target=@axiom.BindingTarget::Properties(
            record="WorkspaceWallet",
            properties=ReadOnlyArray::from_array(
              wallet_rsm.all_owned_properties(),
            ),
          ),
          spec=@axiom.ComputationSpec::RecordStateMachine(wallet_rsm),
        ),
        @axiom.ComputationBinding::new(
          id=Some("org_total_available"),
          target=@axiom.BindingTarget::Property(
            record="OrgLedgerSummary",
            property="total_available",
          ),
          spec=@axiom.ComputationSpec::Summation(
            @axiom.SummationSpec::new(
              record_name="WorkspaceWallet",
              value_field="available",
            ),
          ),
          join_key=Some(
            @axiom.JoinKeySpec::KeyEquiJoin(pairs=[
              @axiom.KeyEquiJoinPair::new(
                host_property="org_code",
                source_property="org_code",
              ),
            ]),
          ),
        ),
      ],
    ),
  ])

  let ctrl = @axiom.Controller::new(
    schema,
    driver,
    registry=@axiom.builtin_computation_registry(),
  )
  ctrl.register_action("ReserveByWorkspace", fn(_wctx, _ictx) { () })
  ctrl.setup()

  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "OrgLedgerSummary",
      Map([
        ("id", @axiom.SqlValue::Text("org_1")),
        ("org_code", @axiom.SqlValue::Text("acme")),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "WorkspaceWallet",
      Map([
        ("id", @axiom.SqlValue::Text("wal_internal_pk_999")),
        ("org_code", @axiom.SqlValue::Text("acme")),
        ("workspace_id", @axiom.SqlValue::Text("ws_alpha")),
      ]),
    )

  // Target solely via natural key `workspace_id = "ws_alpha"` (never passing PK `wal_internal_pk_999`)
  let _ = ctrl.dispatch(
    "ReserveByWorkspace",
    @axiom.InteractionContext::new(
      payload=Map([
        ("workspace_id", @axiom.SqlValue::Text("ws_alpha")),
        ("amount", @axiom.SqlValue::Text("35.7500")),
        ("expected_version", @axiom.SqlValue::Int(0L)),
      ]),
    ),
  )
  let w_after = ctrl
    .find_one(
      "WorkspaceWallet",
      @axiom.MatchExp::Eq("workspace_id", @axiom.SqlValue::Text("ws_alpha")),
    )
    .unwrap()
  assert_eq(
    w_after.get("available"),
    Some(@axiom.SqlValue::Decimal(v2_pr_dec("164.2500"))),
  )
  assert_eq(
    w_after.get("reserved"),
    Some(@axiom.SqlValue::Decimal(v2_pr_dec("35.7500"))),
  )
  assert_eq(w_after.get("version"), Some(@axiom.SqlValue::Int(1L)))

  // Downstream Summation received the event propagated from natural-key RSM CAS update!
  let org_after = ctrl
    .find_one(
      "OrgLedgerSummary",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("org_1")),
    )
    .unwrap()
  assert_eq(
    org_after.get("total_available"),
    Some(@axiom.SqlValue::Decimal(v2_pr_dec("164.2500"))),
  )

  // Stale expected_version -> ConcurrencyConflict::VersionConflict
  let ver_conflict = try {
    let _ = ctrl.dispatch(
      "ReserveByWorkspace",
      @axiom.InteractionContext::new(
        payload=Map([
          ("workspace_id", @axiom.SqlValue::Text("ws_alpha")),
          ("amount", @axiom.SqlValue::Text("10.0000")),
          ("expected_version", @axiom.SqlValue::Int(0L)),
        ]),
      ),
    )
    false
  } catch {
    @axiom.RuntimeError::ConcurrencyConflict(
      kind=@axiom.ConcurrencyConflictKind::VersionConflict,
      record_id="wal_internal_pk_999",
      ..
    ) => true
    _ => false
  }
  assert_true(ver_conflict)

  // Non-existent natural key -> Skip cleanly without error
  let _ = ctrl.dispatch(
    "ReserveByWorkspace",
    @axiom.InteractionContext::new(
      payload=Map([
        ("workspace_id", @axiom.SqlValue::Text("ws_nonexistent")),
        ("amount", @axiom.SqlValue::Text("5.0000")),
      ]),
    ),
  )
}

///|
async test "target_lookup_key: RecordStateMachine resolves host by unique natural key with CAS and downstream propagation on SQLite and real PostgreSQL" {
  let sqlite_drv = @axiom.SqliteDriver::open_memory()
  let sqlite_ref : &@axiom.DatabaseDriver = sqlite_drv
  run_target_lookup_key_rsm_suite(sqlite_ref)
  sqlite_ref.close()

  @axiom.with_isolated_pg_db("rsm_target_lookup_key", async fn(pg) {
    let pg_ref : &@axiom.DatabaseDriver = pg
    run_target_lookup_key_rsm_suite(pg_ref)
  })
}

///|
async fn run_relation_rsm_sql_where_cas_suite(
  driver : &@axiom.DatabaseDriver,
  run_pg_concurrency~ : Bool = false,
) -> Unit {
  let user = @axiom.Entity::new("CasUser", properties=[
    @axiom.Property::string("name"),
  ])
  let team = @axiom.Entity::new("CasTeam", properties=[
    @axiom.Property::string("name"),
  ])
  let membership = @axiom.Relation::new(
    name=Some("TeamMembership"),
    source="CasUser",
    source_property="teams",
    target="CasTeam",
    target_property="members",
    cardinality=@axiom.Cardinality::ManyToMany,
    properties=[
      @axiom.Property::string("invite_code"),
      @axiom.Property::string("status", nullable=true),
      @axiom.Property::string("role", nullable=true),
      @axiom.Property::string("invite", nullable=true),
      @axiom.Property::int(
        "version",
        default_value=Some(@axiom.DefaultValueSpec::literal(Json::number(0.0))),
      ),
      @axiom.Property::int(
        "fence",
        default_value=Some(@axiom.DefaultValueSpec::literal(Json::number(1.0))),
      ),
    ],
    constraints=[
      @axiom.UniqueConstraint::new("uq_membership_invite", ["invite_code"]),
    ],
  )
  let approve_inter = @axiom.Interaction::public(
    name="ApproveMembership",
    action=@axiom.Action::new(
      "ApproveMembership",
      kind=@axiom.ActionKind::Custom("ApproveMembership"),
    ),
  )
  let promote_inter = @axiom.Interaction::public(
    name="PromoteMembership",
    action=@axiom.Action::new(
      "PromoteMembership",
      kind=@axiom.ActionKind::Custom("PromoteMembership"),
    ),
  )
  let resend_inter = @axiom.Interaction::public(
    name="ResendInvite",
    action=@axiom.Action::new(
      "ResendInvite",
      kind=@axiom.ActionKind::Custom("ResendInvite"),
    ),
  )
  // Sending the invite again advances the fence, so an answer to an earlier one is refused.
  let invite_rsm = @axiom.RecordStateMachineSpec::new(
    state_property="invite",
    target_lookup_key=Some("invite_code"),
    version_property=Some("fence"),
    states=[@axiom.StateNodeSpec::new("sent")],
    initial_state="sent",
    transfers=[
      @axiom.RecordStateTransferSpec::new(
        current="sent",
        next="sent",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.invite_code",
        trigger_match=Some(
          @axiom.BoolExp::atom(
            "interaction_name",
            @axiom.MatchOp::eq(Json::string("ResendInvite")),
          ),
        ),
      ),
    ],
  )
  let rel_rsm = @axiom.RecordStateMachineSpec::new(
    state_property="status",
    owned_properties=["role"],
    target_lookup_key=Some("invite_code"),
    version_property=Some("version"),
    expected_version_path=Some("payload.expected_version"),
    fence_property=Some("fence"),
    expected_fence_path=Some("payload.expected_fence"),
    states=[
      @axiom.StateNodeSpec::new("pending"),
      @axiom.StateNodeSpec::new("approved"),
      @axiom.StateNodeSpec::new("admin"),
    ],
    initial_state="pending",
    transfers=[
      @axiom.RecordStateTransferSpec::new(
        current="pending",
        next="approved",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.invite_code",
        trigger_match=Some(
          @axiom.BoolExp::atom(
            "interaction_name",
            @axiom.MatchOp::eq(Json::string("ApproveMembership")),
          ),
        ),
        patch_fields=[
          @axiom.FieldPatchSpec::new(
            property="role",
            expr=@axiom.FieldPatchExpr::EventPath("payload.role"),
          ),
        ],
      ),
      @axiom.RecordStateTransferSpec::new(
        current="approved",
        next="admin",
        trigger_record=@axiom.interaction_event_entity_name,
        target_id_path="payload.invite_code",
        trigger_match=Some(
          @axiom.BoolExp::atom(
            "interaction_name",
            @axiom.MatchOp::eq(Json::string("PromoteMembership")),
          ),
        ),
        patch_fields=[
          @axiom.FieldPatchSpec::new(
            property="role",
            expr=@axiom.FieldPatchExpr::literal(Json::string("owner")),
          ),
        ],
      ),
    ],
  )
  let schema = @axiom.Schema::compile([
    @axiom.SchemaModule::new(
      "rel_cas_mod",
      entities=[user, team],
      relations=[membership],
      interactions=[approve_inter, promote_inter, resend_inter],
      computation_bindings=[
        @axiom.ComputationBinding::new(
          id=Some("team_membership_invite"),
          target=@axiom.BindingTarget::Properties(
            record="TeamMembership",
            properties=ReadOnlyArray::from_array(
              invite_rsm.all_owned_properties(),
            ),
          ),
          spec=@axiom.ComputationSpec::RecordStateMachine(invite_rsm),
        ),
        @axiom.ComputationBinding::new(
          id=Some("team_membership_rsm"),
          target=@axiom.BindingTarget::Properties(
            record="TeamMembership",
            properties=ReadOnlyArray::from_array(rel_rsm.all_owned_properties()),
          ),
          spec=@axiom.ComputationSpec::RecordStateMachine(rel_rsm),
        ),
      ],
    ),
  ])

  let ctrl = @axiom.Controller::new(
    schema,
    driver,
    registry=@axiom.builtin_computation_registry(),
  )
  ctrl.register_action("ApproveMembership", fn(_wctx, _ictx) { () })
  ctrl.register_action("PromoteMembership", fn(_wctx, _ictx) { () })
  ctrl.register_action("ResendInvite", fn(_wctx, _ictx) { () })
  ctrl.setup()

  let u = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("CasUser", Map([("name", @axiom.SqlValue::Text("Ada"))]))
  let t = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("CasTeam", Map([("name", @axiom.SqlValue::Text("Core"))]))
  let link = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "TeamMembership",
      u.id().unwrap(),
      t.id().unwrap(),
      properties=Map([("invite_code", @axiom.SqlValue::Text("inv-100"))]),
    )
  let lid = link.id().unwrap()

  // 1. Direct ERStorage::compare_and_set_relation mismatch classification (StateMismatch, VersionMismatch, FenceMismatch, NotFound)
  let cas_evs : Array[@axiom.RecordMutationEvent] = []
  let st_mis = ctrl
    .storage(@kernel.Cap::mint())
    .compare_and_set_relation(
      @kernel.Cap::mint(),
      driver,
      "TeamMembership",
      lid,
      Map([("role", @axiom.SqlValue::Text("member"))]),
      cas_evs,
      expected_state=Some(("status", @axiom.SqlValue::Text("approved"))),
    )
  assert_true(st_mis is @axiom.CasUpdateOutcome::StateMismatch(..))

  let ver_mis = ctrl
    .storage(@kernel.Cap::mint())
    .compare_and_set_relation(
      @kernel.Cap::mint(),
      driver,
      "TeamMembership",
      lid,
      Map([("role", @axiom.SqlValue::Text("member"))]),
      cas_evs,
      expected_state=Some(("status", @axiom.SqlValue::Text("pending"))),
      expected_version=Some(("version", @axiom.SqlValue::Int(99L))),
    )
  assert_true(ver_mis is @axiom.CasUpdateOutcome::VersionMismatch(..))

  let fnc_mis = ctrl
    .storage(@kernel.Cap::mint())
    .compare_and_set_relation(
      @kernel.Cap::mint(),
      driver,
      "TeamMembership",
      lid,
      Map([("role", @axiom.SqlValue::Text("member"))]),
      cas_evs,
      expected_state=Some(("status", @axiom.SqlValue::Text("pending"))),
      expected_version=Some(("version", @axiom.SqlValue::Int(0L))),
      expected_fence=Some(("fence", @axiom.SqlValue::Int(77L))),
    )
  assert_true(fnc_mis is @axiom.CasUpdateOutcome::FenceMismatch(..))

  let not_found = ctrl
    .storage(@kernel.Cap::mint())
    .compare_and_set_relation(
      @kernel.Cap::mint(),
      driver,
      "TeamMembership",
      "missing-link-id",
      Map([("role", @axiom.SqlValue::Text("member"))]),
      cas_evs,
    )
  assert_eq(not_found, @axiom.CasUpdateOutcome::NotFound)

  // 2. FenceLost and VersionConflict via Controller::dispatch on Relation RSM:
  // the invite was sent again (fence 1 -> 2), and an answer to the first is refused
  let _ = ctrl.dispatch(
    "ResendInvite",
    @axiom.InteractionContext::new(
      payload=Map([("invite_code", @axiom.SqlValue::Text("inv-100"))]),
    ),
  )
  let fence_lost = try {
    let _ = ctrl.dispatch(
      "ApproveMembership",
      @axiom.InteractionContext::new(
        payload=Map([
          ("invite_code", @axiom.SqlValue::Text("inv-100")),
          ("role", @axiom.SqlValue::Text("editor")),
          ("expected_version", @axiom.SqlValue::Int(0L)),
          ("expected_fence", @axiom.SqlValue::Int(1L)),
        ]),
      ),
    )
    false
  } catch {
    @axiom.RuntimeError::ConcurrencyConflict(
      kind=@axiom.ConcurrencyConflictKind::FenceLost,
      ..
    ) => true
    _ => false
  }
  assert_true(fence_lost)

  // 3. Successful Relation RSM transition via natural key + SQL WHERE CAS
  let _ = ctrl.dispatch(
    "ApproveMembership",
    @axiom.InteractionContext::new(
      payload=Map([
        ("invite_code", @axiom.SqlValue::Text("inv-100")),
        ("role", @axiom.SqlValue::Text("editor")),
        ("expected_version", @axiom.SqlValue::Int(0L)),
        ("expected_fence", @axiom.SqlValue::Int(2L)),
      ]),
    ),
  )
  let after_app = ctrl
    .storage(@kernel.Cap::mint())
    .find_relation_by_id(driver, "TeamMembership", lid)
    .unwrap()
  assert_eq(after_app.get("status"), Some(@axiom.SqlValue::Text("approved")))
  assert_eq(after_app.get("role"), Some(@axiom.SqlValue::Text("editor")))
  assert_eq(after_app.get("version"), Some(@axiom.SqlValue::Int(1L)))

  // Duplicate approve -> StateCasMismatch
  let dup_app = try {
    let _ = ctrl.dispatch(
      "ApproveMembership",
      @axiom.InteractionContext::new(
        payload=Map([
          ("invite_code", @axiom.SqlValue::Text("inv-100")),
          ("role", @axiom.SqlValue::Text("editor")),
        ]),
      ),
    )
    false
  } catch {
    @axiom.RuntimeError::ConcurrencyConflict(
      kind=@axiom.ConcurrencyConflictKind::StateCasMismatch,
      ..
    ) => true
    _ => false
  }
  assert_true(dup_app)

  // 4. Real PostgreSQL 8-way concurrent Relation RSM CAS race: exact 1 winner, 7 StateCasMismatch
  if run_pg_concurrency {
    let u2 = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact("CasUser", Map([("name", @axiom.SqlValue::Text("Grace"))]))
    let race_link = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_relation(
        "TeamMembership",
        u2.id().unwrap(),
        t.id().unwrap(),
        properties=Map([("invite_code", @axiom.SqlValue::Text("inv-race-8"))]),
      )
    let rlid = race_link.id().unwrap()
    let winners : Ref[Int32] = { val: 0, }
    let conflicts : Ref[Int32] = { val: 0, }
    @async.with_task_group(fn(group) {
      for i = 0; i < 8; i = i + 1 {
        let idx = i
        group.spawn_bg(async fn() {
          try {
            let _ = ctrl.dispatch(
              "ApproveMembership",
              @axiom.InteractionContext::new(
                payload=Map([
                  ("invite_code", @axiom.SqlValue::Text("inv-race-8")),
                  ("role", @axiom.SqlValue::Text("winner-" + idx.to_string())),
                  ("expected_version", @axiom.SqlValue::Int(0L)),
                  ("expected_fence", @axiom.SqlValue::Int(1L)),
                ]),
              ),
            )
            winners.val = winners.val + 1
          } catch {
            @axiom.RuntimeError::ConcurrencyConflict(
              kind=@axiom.ConcurrencyConflictKind::StateCasMismatch,
              ..
            ) => conflicts.val = conflicts.val + 1
            err =>
              fail(
                "unexpected error in concurrent relation CAS race: " +
                @debug.to_string(err),
              )
          }
        })
      }
    })
    assert_eq(winners.val, 1)
    assert_eq(conflicts.val, 7)
    let final_race = ctrl
      .storage(@kernel.Cap::mint())
      .find_relation_by_id(driver, "TeamMembership", rlid)
      .unwrap()
    assert_eq(final_race.get("status"), Some(@axiom.SqlValue::Text("approved")))
    assert_eq(final_race.get("version"), Some(@axiom.SqlValue::Int(1L)))
  }
}

///|
async test "relation_rsm_sql_where_cas: Relation RecordStateMachine executes single-SQL WHERE CAS on SQLite and 8-way concurrent real PostgreSQL" {
  let sqlite_drv = @axiom.SqliteDriver::open_memory()
  let sqlite_ref : &@axiom.DatabaseDriver = sqlite_drv
  run_relation_rsm_sql_where_cas_suite(sqlite_ref, run_pg_concurrency=false)
  sqlite_ref.close()

  @axiom.with_isolated_pg_db("relation_rsm_sql_where_cas", max_connections=8, async fn(
    pg,
  ) {
    let pg_ref : &@axiom.DatabaseDriver = pg
    run_relation_rsm_sql_where_cas_suite(pg_ref, run_pg_concurrency=true)
  })
}

///|
/// Verifies that `ComputationContext` strictly enforces `active_owner` write boundaries
/// and internal `"__axiom_"` dictionary prefixes across `Property`-scoped and `Entity`-scoped
/// `Custom` callbacks on both SQLite and real PostgreSQL.
async fn run_computation_context_encapsulation_negative_suite(
  driver : &@axiom.DatabaseDriver,
  label : String,
) -> Unit raise Error {
  let host_entity = @axiom.Entity::new("EncapHost", properties=[
    @axiom.Property::string("mode"),
    @axiom.Property::int(
      "unowned_counter",
      default_value=Some(@axiom.DefaultValueSpec::literal(Json::number(10.0))),
    ),
    @axiom.Property::int(
      "attempt_fence",
      default_value=Some(@axiom.DefaultValueSpec::literal(Json::number(0.0))),
    ),
    @axiom.Property::string("derived_tag", nullable=true),
  ])
  let target_entity = @axiom.Entity::new(
    "EncapTarget",
    properties=[
      @axiom.Property::string("code"),
      @axiom.Property::string("note"),
    ],
    constraints=[@axiom.UniqueConstraint::new("uq_encap_target_code", ["code"])],
  )
  let owned_mirror = @axiom.Entity::new("EncapOwnedMirror", properties=[
    @axiom.Property::string("source_id"),
    @axiom.Property::string("summary"),
  ])
  let target_rel = @axiom.Relation::new(
    name=Some("EncapLink"),
    source="EncapHost",
    target="EncapTarget",
    source_property="links",
    target_property="hosts",
    cardinality=@axiom.Cardinality::ManyToMany,
  )
  let ep_spec = @axiom.ExternalProcessSpec::new(
    name="encap_ep",
    host_entity="EncapHost",
    attempt_fence_property="attempt_fence",
    outbox_topic="encap.ep",
  )

  let prop_custom = @axiom.ComputationBinding::new(
    id=Some("encap_prop_custom"),
    target=@axiom.BindingTarget::Property(
      record="EncapHost",
      property="derived_tag",
    ),
    spec=@axiom.ComputationSpec::Custom(
      @axiom.CustomComputationSpec::new(name="encap_prop_custom_cb", event_deps=[
        @axiom.EventDepSpec::new(
          "host_create",
          "EncapHost",
          mutation_type=@axiom.MutationEventKind::Create,
        ),
      ]),
    ),
  )
  let entity_custom = @axiom.ComputationBinding::new(
    id=Some("encap_entity_custom"),
    target=@axiom.BindingTarget::Entity("EncapOwnedMirror"),
    spec=@axiom.ComputationSpec::Custom(
      @axiom.CustomComputationSpec::new(name="encap_entity_custom_cb", event_deps=[
        @axiom.EventDepSpec::new(
          "host_create_mirror",
          "EncapHost",
          mutation_type=@axiom.MutationEventKind::Create,
        ),
      ]),
    ),
  )

  let schema = @axiom.Schema::compile([
    @axiom.SchemaModule::new(
      "encap_mod",
      entities=[host_entity, target_entity, owned_mirror],
      relations=[target_rel],
      computation_bindings=[prop_custom, entity_custom],
      external_processes=[ep_spec],
    ),
  ])

  let seed_target_id : Ref[String] = { val: "", }
  let cbs = @axiom.ComputationCallbacks::new()
  cbs.register_custom_handlers(
    "encap_prop_custom_cb",
    @axiom.CustomComputationHandlers::new(
      compute_full=Some(fn(_ctx, _hid, _deps) {
        @axiom.ComputationOutput::Value(@axiom.SqlValue::Text("init"))
      }),
      apply_event=Some(async fn(
        ctx,
        ev,
        host_id,
        _cur,
      ) -> @axiom.ComputationOutput raise @axiom.RuntimeError {
        let mode = match ev.record {
          Some(r) => r.get("mode").bind(@axiom.SqlValue::as_text).unwrap_or("")
          None => ""
        }
        let hid = host_id.unwrap_or(ev.record_id)
        let emitted : Array[@axiom.RecordMutationEvent] = []
        match mode {
          "ok" =>
            @axiom.ComputationOutput::Value(@axiom.SqlValue::Text("clean"))
          "forbid_create_entity" => {
            let _ = ctx.create_owned_entity(
              "EncapTarget",
              Map([
                ("code", @axiom.SqlValue::Text("rogue")),
                ("note", @axiom.SqlValue::Text("bypass")),
              ]),
              emitted,
            )
            @axiom.ComputationOutput::Skip
          }
          "forbid_update_entity" => {
            let _ = ctx.update_owned_entity(
              "EncapTarget",
              @axiom.MatchExp::Eq("code", @axiom.SqlValue::Text("seed")),
              Map([("note", @axiom.SqlValue::Text("tampered"))]),
              emitted,
            )
            @axiom.ComputationOutput::Skip
          }
          "forbid_delete_entity" => {
            let _ = ctx.delete_owned_entity(
              "EncapTarget",
              @axiom.MatchExp::Eq("code", @axiom.SqlValue::Text("seed")),
              emitted,
            )
            @axiom.ComputationOutput::Skip
          }
          "forbid_upsert_entity" => {
            let _ = ctx.upsert_owned_entity_by_key(
              "EncapTarget",
              ["code"],
              Map([
                ("code", @axiom.SqlValue::Text("seed")),
                ("note", @axiom.SqlValue::Text("upserted")),
              ]),
              emitted,
            )
            @axiom.ComputationOutput::Skip
          }
          "forbid_create_relation" => {
            let _ = ctx.create_owned_relation(
              "EncapLink",
              hid,
              seed_target_id.val,
              emitted,
            )
            @axiom.ComputationOutput::Skip
          }
          "forbid_update_unowned_prop" => {
            ctx.update_owned_property(
              "EncapHost",
              hid,
              "unowned_counter",
              @axiom.SqlValue::Int(999L),
              emitted,
            )
            @axiom.ComputationOutput::Skip
          }
          "forbid_cas_unowned_prop" => {
            let _ = ctx.compare_and_set_owned(
              "EncapHost",
              hid,
              Map([("unowned_counter", @axiom.SqlValue::Int(999L))]),
              emitted,
            )
            @axiom.ComputationOutput::Skip
          }
          "forbid_delta_unowned_prop" => {
            let _ = ctx.atomic_delta_owned(
              "EncapHost",
              hid,
              Map([("unowned_counter", @axiom.SqlValue::Int(5L))]),
              emitted,
            )
            @axiom.ComputationOutput::Skip
          }
          "forbid_non_internal_dict" => {
            ctx.set_owned_global_value(
              "user_namespace_key",
              @axiom.SqlValue::Text("tampered"),
            )
            @axiom.ComputationOutput::Skip
          }
          "forbid_fence_escalation" => {
            let _ = ctx.advance_external_process_fence(
              @kernel.Cap::mint(),
              "encap_ep",
              hid,
              42L,
              emitted,
            )
            @axiom.ComputationOutput::Skip
          }
          _ => @axiom.ComputationOutput::Value(@axiom.SqlValue::Text("clean"))
        }
      }),
    ),
  )
  cbs.register_custom_handlers(
    "encap_entity_custom_cb",
    @axiom.CustomComputationHandlers::new(
      compute_full=Some(fn(_ctx, _hid, _deps) { @axiom.ComputationOutput::Skip }),
      apply_event=Some(async fn(
        ctx,
        ev,
        _host_id,
        _cur,
      ) -> @axiom.ComputationOutput raise @axiom.RuntimeError {
        let mode = match ev.record {
          Some(r) => r.get("mode").bind(@axiom.SqlValue::as_text).unwrap_or("")
          None => ""
        }
        let emitted : Array[@axiom.RecordMutationEvent] = []
        if mode == "entity_forbid_cross_write" {
          let _ = ctx.create_owned_entity(
            "EncapTarget",
            Map([
              ("code", @axiom.SqlValue::Text("cross_bypass")),
              ("note", @axiom.SqlValue::Text("illegal")),
            ]),
            emitted,
          )
          return @axiom.ComputationOutput::Mutations
        }
        let _ = ctx.create_owned_entity(
          "EncapOwnedMirror",
          Map([
            ("source_id", @axiom.SqlValue::Text(ev.record_id)),
            ("summary", @axiom.SqlValue::Text("mirrored:" + mode)),
          ]),
          emitted,
        )
        @axiom.ComputationOutput::Mutations
      }),
    ),
  )

  let ctrl = @axiom.Controller::new(
    schema,
    driver,
    registry=@axiom.builtin_computation_registry(callbacks=Some(cbs)),
  )
  ctrl.setup()

  let seed_tgt = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "EncapTarget",
      Map([
        ("code", @axiom.SqlValue::Text("seed")),
        ("note", @axiom.SqlValue::Text("original")),
      ]),
    )
  seed_target_id.val = seed_tgt.id().unwrap()

  // Legitimate execution succeeds: Property Custom returns Value, Entity Custom writes EncapOwnedMirror
  let ok_host = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("EncapHost", Map([("mode", @axiom.SqlValue::Text("ok"))]))
  let ok_reloaded = ctrl
    .find_one(
      "EncapHost",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(ok_host.id().unwrap())),
    )
    .unwrap()
  assert_eq(
    ok_reloaded.get("derived_tag"),
    Some(@axiom.SqlValue::Text("clean")),
  )
  assert_eq(ctrl.find_records("EncapOwnedMirror").length(), 1)

  // Every unauthorized write vector MUST raise RuntimeError::DerivedFieldWriteForbidden and roll back cleanly
  let forbidden_modes = [
    "forbid_create_entity", "forbid_update_entity", "forbid_delete_entity", "forbid_upsert_entity",
    "forbid_create_relation", "forbid_update_unowned_prop", "forbid_cas_unowned_prop",
    "forbid_delta_unowned_prop", "forbid_non_internal_dict", "forbid_fence_escalation",
    "entity_forbid_cross_write",
  ]
  for mode in forbidden_modes {
    let mut caught = false
    try {
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact("EncapHost", Map([("mode", @axiom.SqlValue::Text(mode))]))
    } catch {
      @axiom.RuntimeError::DerivedFieldWriteForbidden(..) => caught = true
      other =>
        fail(
          label +
          " mode=" +
          mode +
          ": expected DerivedFieldWriteForbidden, got " +
          @debug.to_string(other),
        )
    }
    assert_true(
      caught,
      msg=label +
        " mode=" +
        mode +
        ": must raise RuntimeError::DerivedFieldWriteForbidden",
    )
  }

  // Zero side-effect leakage after all 11 rejected attempts
  assert_eq(ctrl.find_records("EncapHost").length(), 1)
  let targets = ctrl.find_records("EncapTarget")
  assert_eq(targets.length(), 1)
  assert_eq(targets[0].get("note"), Some(@axiom.SqlValue::Text("original")))
  assert_eq(ctrl.find_records("EncapOwnedMirror").length(), 1)
  assert_eq(ctrl.get_global_value("user_namespace_key"), None)
}

///|
async test "computation_context_encapsulation: unauthorized writes from Property and Entity Custom callbacks raise DerivedFieldWriteForbidden on SQLite and real PostgreSQL" {
  let sqlite_drv = @axiom.SqliteDriver::open_memory()
  let sqlite_ref : &@axiom.DatabaseDriver = sqlite_drv
  run_computation_context_encapsulation_negative_suite(sqlite_ref, "SQLite")
  sqlite_ref.close()

  @axiom.with_isolated_pg_db("comp_ctx_encap_neg", max_connections=4, async fn(
    pg,
  ) {
    let pg_ref : &@axiom.DatabaseDriver = pg
    run_computation_context_encapsulation_negative_suite(pg_ref, "PostgreSQL")
  })
}
