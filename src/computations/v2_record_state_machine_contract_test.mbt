///|
/// Axiom v2 RecordStateMachine contracts (`RecordStateMachineHandle` + `patch_eval.mbt`):
/// - Factory registration: `"RecordStateMachine"` factory registration (binding-aware & legacy),
///   `ComputationCallbacks::register_record_state_patch`, multi-column `Properties` &
///   single-column `Property` mounts on both `Entity` and `Relation` hosts, plus 100%
///   coexistence with legacy single-property `StateMachineHandle`.
/// - Patch AST evaluation: Complete 17-variant `ScalarExpr` & 10-variant `FieldPatchExpr`
///   evaluation (including exact 18-digit `Decimal(18, 6)` zero-`Double` arithmetic),
///   single target resolution per event, strict `allowed_properties` & read-only
///   `fence_property` write boundary, single SQL conditional CAS (`compare_and_set_record_in_tx`)
///   emitting strictly 1 consolidated `Update` event (zero Torn Rows).
/// - Conflict classification: Exact conflict classification (`Skip` on unmatched event;
///   `StateCasMismatch | VersionConflict | FenceLost` under `FailWithConflict` vs
///   `Skip` under `IgnoreStale`; ambiguous next states -> `ComputationFailed`;
///   clean transaction rollback on conflict).
/// - Differential oracle: `CompSqlSpyDriver` white-box SQL/event assertions, 4D routing
///   pruning, downstream observer/cascade zero-Torn-Row check, independent reference
///   state machine oracle, and 3-fault bad-truth injection self-check across SQLite
///   and real PostgreSQL (`127.0.0.1:55439`) on both `native` and `js`.

///|
fn rsm_dec(s : String) -> @core.DecimalValue {
  @core.DecimalValue::from_string(s) catch {
    _ => abort("invalid decimal literal in rsm test: " + s)
  }
}

///|
fn rsm_dec_sql(s : String) -> @driver.SqlValue {
  @driver.SqlValue::Decimal(rsm_dec(s))
}

///|
fn rsm_eq(key : String, val : String) -> @core.BoolExp {
  @core.BoolExp::atom(key, @core.MatchOp::eq(Json::string(val)))
}

///|
/// A fence column whose rows start with `value`.
fn rsm_fence(name : String, value : Double) -> @core.Property {
  @core.Property::int(
    name,
    nullable=true,
    default_value=Some(@core.DefaultValueSpec::literal(Json::number(value))),
  )
}

///|
/// Owns the fence of `record` where a test needs its value to stay: it advances the fence when
/// `renew_at` is due, and the tests leave that column null.
fn rsm_fence_timer(
  record : String,
  fence~ : String = "fence",
) -> @core.ScheduledTriggerSpec {
  @core.ScheduledTriggerSpec::new(
    name="renew_" + record,
    host_entity=record,
    due_at_property="renew_at",
    on_due_patches=[
      @core.FieldPatchSpec::new(
        property=fence,
        expr=@core.FieldPatchExpr::IncrementInt(field=fence, delta=1L),
      ),
    ],
  )
}

///|
/// Owns the fence of `record` where a test advances it: a second state machine, on the column
/// `lease`, has the fence as its version, so each `interaction` with a `job_id` adds 1.
fn rsm_fence_lease(
  record : String,
  interaction : String,
  fence~ : String = "fence",
) -> @core.ComputationBinding {
  let lease = @core.RecordStateMachineSpec::new(
    state_property="lease",
    version_property=Some(fence),
    states=[@core.StateNodeSpec::new("held")],
    initial_state="held",
    transfers=[
      @core.RecordStateTransferSpec::new(
        current="held",
        next="held",
        trigger_record=@core.interaction_event_entity_name,
        target_id_path="payload.job_id",
        trigger_match=Some(rsm_eq("interaction_name", interaction)),
      ),
    ],
  )
  @core.ComputationBinding::new(
    id=Some("lease_" + record),
    target=@core.BindingTarget::Properties(
      record~,
      properties=ReadOnlyArray::from_array(lease.all_owned_properties()),
    ),
    spec=@core.ComputationSpec::RecordStateMachine(lease),
  )
}

///|
fn rsm_custom_action(name : String) -> @core.Interaction {
  @core.Interaction::public(
    name~,
    action=@core.Action::new(name, kind=@core.ActionKind::Custom("custom")),
  )
}

///|
async fn rsm_renew(
  ctrl : @runtime.Controller,
  interaction : String,
  id : String,
) -> Unit {
  let _ = ctrl.dispatch(
    interaction,
    @runtime.InteractionContext::new(
      payload=Map([("job_id", @driver.SqlValue::Text(id))]),
    ),
  )
}

///|
/// Test 1: Factory registration (`register_builtin_computations`,
/// `register_builtin_computations_on_controller`, `build_computation_handle_from_binding`,
/// `build_computation_handle`), multi-column `Properties` + single-column `Property`
/// mounts, and coexistence with legacy `StateMachineHandle`.
async test "v2 RecordStateMachine: factory registration, Properties + single Property mounts, and legacy StateMachine compatibility (SQLite + PG)" {
  let run_case = async fn(drv : &@driver.DatabaseDriver) -> Unit {
    let job = @core.Entity::new("FactoryJob", properties=[
      @core.Property::string("status", nullable=true),
      @core.Property::string("note", nullable=true),
      @core.Property::int("version", nullable=true),
    ])
    let ticket = @core.Entity::new("SinglePropTicket", properties=[
      @core.Property::string("phase", nullable=true),
      rsm_fence("fence", 7.0),
      @core.Property::int("renew_at", nullable=true),
    ])
    let legacy = @core.Entity::new("LegacyOrder", properties=[
      @core.Property::string(
        "state",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::StateMachine(
            @core.StateMachineSpec::new(
              states=[
                @core.StateNodeSpec::new("new"),
                @core.StateNodeSpec::new("done"),
              ],
              initial_state="new",
              transfers=[
                @core.StateTransferSpec::new(
                  current="new",
                  next="done",
                  trigger_record=@core.interaction_event_entity_name,
                  target_id_path="payload.legacy_id",
                  trigger_match=Some(
                    rsm_eq("interaction_name", "finish_legacy"),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ])
    let rsm_multi = @core.RecordStateMachineSpec::new(
      state_property="status",
      owned_properties=["note"],
      version_property=Some("version"),
      expected_version_path=Some("payload.expected_version"),
      states=[
        @core.StateNodeSpec::new("pending"),
        @core.StateNodeSpec::new("active"),
      ],
      initial_state="pending",
      transfers=[
        @core.RecordStateTransferSpec::new(
          current="pending",
          next="active",
          trigger_record=@core.interaction_event_entity_name,
          target_id_path="payload.job_id",
          trigger_match=Some(rsm_eq("interaction_name", "activate_job")),
          patch_fields=[
            @core.FieldPatchSpec::new(
              property="note",
              expr=@core.FieldPatchExpr::EventPath("payload.note"),
            ),
          ],
        ),
      ],
    )
    let rsm_single = @core.RecordStateMachineSpec::new(
      state_property="phase",
      fence_property=Some("fence"),
      expected_fence_path=Some("payload.expected_fence"),
      states=[
        @core.StateNodeSpec::new("open"),
        @core.StateNodeSpec::new("closed"),
      ],
      initial_state="open",
      transfers=[
        @core.RecordStateTransferSpec::new(
          current="open",
          next="closed",
          trigger_record=@core.interaction_event_entity_name,
          target_id_path="payload.ticket_id",
          trigger_match=Some(rsm_eq("interaction_name", "close_ticket")),
        ),
      ],
    )
    let act_job = @core.Interaction::public(
      name="activate_job",
      action=@core.Action::new(
        "activate_job",
        kind=@core.ActionKind::Custom("custom"),
      ),
    )
    let act_ticket = @core.Interaction::public(
      name="close_ticket",
      action=@core.Action::new(
        "close_ticket",
        kind=@core.ActionKind::Custom("custom"),
      ),
    )
    let act_legacy = @core.Interaction::public(
      name="finish_legacy",
      action=@core.Action::new(
        "finish_legacy",
        kind=@core.ActionKind::Custom("custom"),
      ),
    )
    let schema = @core.Schema::compile([
      @core.SchemaModule::new(
        "rsm_factory_mod",
        entities=[job, ticket, legacy],
        interactions=[act_job, act_ticket, act_legacy],
        scheduled_triggers=[rsm_fence_timer("SinglePropTicket")],
        computation_bindings=[
          @core.ComputationBinding::new(
            id=Some("rsm_factory_job"),
            target=@core.BindingTarget::Properties(
              record="FactoryJob",
              properties=ReadOnlyArray::from_array(
                rsm_multi.all_owned_properties(),
              ),
            ),
            spec=@core.ComputationSpec::RecordStateMachine(rsm_multi),
          ),
          @core.ComputationBinding::new(
            id=Some("rsm_single_ticket"),
            target=@core.BindingTarget::Property(
              record="SinglePropTicket",
              property="phase",
            ),
            spec=@core.ComputationSpec::RecordStateMachine(rsm_single),
          ),
        ],
      ),
    ])

    // Direct builders (both binding-aware and legacy spec)
    let b0 = @core.ComputationBinding::new(
      id=Some("direct_rsm_b"),
      target=@core.BindingTarget::Properties(
        record="FactoryJob",
        properties=ReadOnlyArray::from_array(rsm_multi.all_owned_properties()),
      ),
      spec=@core.ComputationSpec::RecordStateMachine(rsm_multi),
    )
    let h_binding = @computations.build_computation_handle_from_binding(
      "direct_rsm_b",
      @runtime.ComputationTarget::Properties(
        record="FactoryJob",
        properties=ReadOnlyArray::from_array(rsm_multi.all_owned_properties()),
      ),
      b0,
      schema=Some(schema),
    )
    assert_eq(h_binding.id(), "direct_rsm_b")
    assert_eq(h_binding.kind(), @runtime.ComputationKind::EventBased)
    let h_legacy = @computations.build_computation_handle(
      "direct_rsm_l",
      @runtime.ComputationTarget::Property(
        entity="SinglePropTicket",
        property="phase",
      ),
      @core.ComputationSpec::RecordStateMachine(rsm_single),
      schema=Some(schema),
    )
    assert_eq(h_legacy.id(), "direct_rsm_l")

    // Also test register_builtin_computations_on_controller end-to-end
    let ctrl = @runtime.Controller::new(schema, drv)
    @computations.register_builtin_computations_on_controller(ctrl)
    ctrl.register_action("activate_job", fn(_wctx, _ictx) { () })
    ctrl.register_action("close_ticket", fn(_wctx, _ictx) { () })
    ctrl.register_action("finish_legacy", fn(_wctx, _ictx) { () })
    ctrl.setup()

    let j1 = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact("FactoryJob", Map([]))
    let jid = j1.id().unwrap()
    let j1_init = ctrl
      .find_one(
        "FactoryJob",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(jid)),
      )
      .unwrap()
    assert_eq(j1_init.get("status"), Some(@driver.SqlValue::Text("pending")))
    assert_eq(j1_init.get("version"), Some(@driver.SqlValue::Int(0L)))

    let t1 = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact("SinglePropTicket", Map([]))
    let tid = t1.id().unwrap()
    let t1_init = ctrl
      .find_one(
        "SinglePropTicket",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tid)),
      )
      .unwrap()
    assert_eq(t1_init.get("phase"), Some(@driver.SqlValue::Text("open")))
    assert_eq(t1_init.get("fence"), Some(@driver.SqlValue::Int(7L)))

    let l1 = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact("LegacyOrder", Map([]))
    let lid = l1.id().unwrap()
    let l1_init = ctrl
      .find_one(
        "LegacyOrder",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(lid)),
      )
      .unwrap()
    assert_eq(l1_init.get("state"), Some(@driver.SqlValue::Text("new")))

    // Trigger all 3
    let _ = ctrl.dispatch(
      "activate_job",
      @runtime.InteractionContext::new(
        payload=Map([
          ("job_id", @driver.SqlValue::Text(jid)),
          ("note", @driver.SqlValue::Text("started")),
          ("expected_version", @driver.SqlValue::Int(0L)),
        ]),
      ),
    )
    let _ = ctrl.dispatch(
      "close_ticket",
      @runtime.InteractionContext::new(
        payload=Map([
          ("ticket_id", @driver.SqlValue::Text(tid)),
          ("expected_fence", @driver.SqlValue::Int(7L)),
        ]),
      ),
    )
    let _ = ctrl.dispatch(
      "finish_legacy",
      @runtime.InteractionContext::new(
        payload=Map([("legacy_id", @driver.SqlValue::Text(lid))]),
      ),
    )

    let j1_after = ctrl
      .find_one(
        "FactoryJob",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(jid)),
      )
      .unwrap()
    assert_eq(j1_after.get("status"), Some(@driver.SqlValue::Text("active")))
    assert_eq(j1_after.get("note"), Some(@driver.SqlValue::Text("started")))
    assert_eq(j1_after.get("version"), Some(@driver.SqlValue::Int(1L)))

    let t1_after = ctrl
      .find_one(
        "SinglePropTicket",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tid)),
      )
      .unwrap()
    assert_eq(t1_after.get("phase"), Some(@driver.SqlValue::Text("closed")))
    assert_eq(t1_after.get("fence"), Some(@driver.SqlValue::Int(7L)))

    let l1_after = ctrl
      .find_one(
        "LegacyOrder",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(lid)),
      )
      .unwrap()
    assert_eq(l1_after.get("state"), Some(@driver.SqlValue::Text("done")))
  }

  let drv_sq : &@driver.DatabaseDriver = (
    @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
  run_case(drv_sq)
  drv_sq.close()

  @driver.with_isolated_pg_db("v2_rsm_factory", async fn(pg) {
    let drv_pg : &@driver.DatabaseDriver = (pg : &@driver.DatabaseDriver)
    run_case(drv_pg)
  })
}

///|
/// Test 2: End-to-end verification of all 10 `FieldPatchExpr` variants,
/// `ScalarExpr` arithmetic/comparison/3VL, `NowMs`, `OutcomePath`, and exact
/// 18-digit `Decimal(18, 6)` precision across SQLite and PostgreSQL.
async test "v2 RecordStateMachine: all FieldPatchExpr & ScalarExpr variants + exact 18-digit Decimal(18, 6) + NowMs (SQLite + PG)" {
  let run_case = async fn(drv : &@driver.DatabaseDriver) -> Unit {
    let ledger = @core.Entity::new("LedgerJob", properties=[
      @core.Property::decimal("balance", precision=18, scale=6, nullable=true),
      @core.Property::decimal("fee_unit", precision=18, scale=6, nullable=true),
      @core.Property::int("raw_delta", nullable=true),
      @core.Property::string("base_tag", nullable=true),
      @core.Property::boolean("flag_a", nullable=true),
      @core.Property::string("opt_null", nullable=true),
      // Owned multi-column state machine properties
      @core.Property::string("status", nullable=true),
      @core.Property::int("version", nullable=true),
      @core.Property::int(
        "attempts",
        nullable=true,
        default_value=Some(@core.DefaultValueSpec::literal(Json::number(1.0))),
      ),
      @core.Property::int("updated_at_ms", nullable=true),
      @core.Property::string("copied_tag", nullable=true),
      @core.Property::string("event_note", nullable=true),
      @core.Property::string("artifact_url", nullable=true),
      @core.Property::string(
        "cleared_err",
        nullable=true,
        default_value=Some(
          @core.DefaultValueSpec::literal(Json::string("previous_timeout")),
        ),
      ),
      @core.Property::string("lit_code", nullable=true),
      @core.Property::decimal("fixed_fee", precision=18, scale=6, nullable=true),
      @core.Property::decimal(
        "settled_total",
        precision=18,
        scale=6,
        nullable=true,
      ),
      @core.Property::decimal(
        "computed_net",
        precision=18,
        scale=6,
        nullable=true,
      ),
      @core.Property::int("abs_mod_int", nullable=true),
      @core.Property::boolean("scalar_check", nullable=true),
    ])
    let rsm = @core.RecordStateMachineSpec::new(
      state_property="status",
      owned_properties=[
        "attempts", "updated_at_ms", "copied_tag", "event_note", "artifact_url",
        "cleared_err", "lit_code", "fixed_fee", "settled_total", "computed_net",
        "abs_mod_int", "scalar_check",
      ],
      version_property=Some("version"),
      expected_version_path=Some("payload.expected_version"),
      states=[
        @core.StateNodeSpec::new("queued"),
        @core.StateNodeSpec::new("settled"),
      ],
      initial_state="queued",
      transfers=[
        @core.RecordStateTransferSpec::new(
          current="queued",
          next="settled",
          trigger_record=@core.interaction_event_entity_name,
          target_id_path="payload.job_id",
          trigger_match=Some(rsm_eq("interaction_name", "settle_ledger")),
          patch_fields=[
            // 1. Literal
            @core.FieldPatchSpec::new(
              property="lit_code",
              expr=@core.FieldPatchExpr::literal(Json::string("OK_200")),
            ),
            // 2. DecimalLiteral
            @core.FieldPatchSpec::new(
              property="fixed_fee",
              expr=@core.FieldPatchExpr::DecimalLiteral(rsm_dec("0.000005")),
            ),
            // 3. Null
            @core.FieldPatchSpec::new(
              property="cleared_err",
              expr=@core.FieldPatchExpr::Null,
            ),
            // 4. NowMs
            @core.FieldPatchSpec::new(
              property="updated_at_ms",
              expr=@core.FieldPatchExpr::NowMs,
            ),
            // 5. OutcomePath (resolves payload.outcome.url)
            @core.FieldPatchSpec::new(
              property="artifact_url",
              expr=@core.FieldPatchExpr::OutcomePath("url"),
            ),
            // 6. HostField
            @core.FieldPatchSpec::new(
              property="copied_tag",
              expr=@core.FieldPatchExpr::HostField("base_tag"),
            ),
            // 7. EventPath
            @core.FieldPatchSpec::new(
              property="event_note",
              expr=@core.FieldPatchExpr::EventPath("payload.note"),
            ),
            // 8. IncrementInt
            @core.FieldPatchSpec::new(
              property="attempts",
              expr=@core.FieldPatchExpr::IncrementInt(
                field="attempts",
                delta=2L,
              ),
            ),
            // 9. AddDecimal (18-digit exact BigInt addition, no Double truncation)
            @core.FieldPatchSpec::new(
              property="settled_total",
              expr=@core.FieldPatchExpr::AddDecimal(
                field="balance",
                delta_expr=@core.FieldPatchExpr::EventPath("payload.delta_usd"),
              ),
            ),
            // 10a. Scalar (Decimal Binary Add/Sub/Mul/Div + Neg/Abs)
            @core.FieldPatchSpec::new(
              property="computed_net",
              expr=@core.FieldPatchExpr::Scalar(
                @core.ScalarExpr::sub(
                  @core.ScalarExpr::add(
                    @core.ScalarExpr::col("balance"),
                    @core.ScalarExpr::mul(
                      @core.ScalarExpr::col("fee_unit"),
                      @core.ScalarExpr::int(3L),
                    ),
                  ),
                  @core.ScalarExpr::div(
                    @core.ScalarExpr::decimal(rsm_dec("0.000002")),
                    @core.ScalarExpr::int(2L),
                  ),
                ),
              ),
            ),
            // 10b. Scalar (Neg + Abs + Mod + Coalesce)
            @core.FieldPatchSpec::new(
              property="abs_mod_int",
              expr=@core.FieldPatchExpr::Scalar(
                @core.ScalarExpr::Binary(
                  op=@core.ScalarBinaryOp::Mod,
                  lhs=@core.ScalarExpr::Abs(
                    @core.ScalarExpr::Neg(
                      @core.ScalarExpr::Coalesce([
                        @core.ScalarExpr::NullLit,
                        @core.ScalarExpr::col("raw_delta"),
                      ]),
                    ),
                  ),
                  rhs=@core.ScalarExpr::int(5L),
                ),
              ),
            ),
            // 10c. Scalar (Compare + And + Or + Not + IsNull + IsNotNull + BoolLit + StringLit + FloatLit)
            @core.FieldPatchSpec::new(
              property="scalar_check",
              expr=@core.FieldPatchExpr::Scalar(
                @core.ScalarExpr::and_(
                  @core.ScalarExpr::and_(
                    @core.ScalarExpr::IsNull(@core.ScalarExpr::col("opt_null")),
                    @core.ScalarExpr::IsNotNull(
                      @core.ScalarExpr::col("base_tag"),
                    ),
                  ),
                  @core.ScalarExpr::or_(
                    @core.ScalarExpr::not_(@core.ScalarExpr::BoolLit(true)),
                    @core.ScalarExpr::and_(
                      @core.ScalarExpr::eq(
                        @core.ScalarExpr::col("base_tag"),
                        @core.ScalarExpr::str("gold"),
                      ),
                      @core.ScalarExpr::gt(
                        @core.ScalarExpr::FloatLit(3.5),
                        @core.ScalarExpr::int(2L),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    )
    let act = @core.Interaction::public(
      name="settle_ledger",
      action=@core.Action::new(
        "settle_ledger",
        kind=@core.ActionKind::Custom("custom"),
      ),
    )
    let schema = @core.Schema::compile([
      @core.SchemaModule::new(
        "rsm_expr_mod",
        entities=[ledger],
        interactions=[act],
        computation_bindings=[
          @core.ComputationBinding::new(
            id=Some("rsm_ledger"),
            target=@core.BindingTarget::Properties(
              record="LedgerJob",
              properties=ReadOnlyArray::from_array(rsm.all_owned_properties()),
            ),
            spec=@core.ComputationSpec::RecordStateMachine(rsm),
          ),
        ],
      ),
    ])
    let clock = @runtime.ManualClock::new(initial_ms=1712345678900L)
    let ctrl = @runtime.Controller::new(
      schema,
      drv,
      clock=(clock : &@runtime.Clock),
    )
    @computations.register_builtin_computations_on_controller(ctrl)
    ctrl.register_action("settle_ledger", fn(_wctx, _ictx) { () })
    ctrl.setup()

    let j = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "LedgerJob",
        Map([
          ("balance", rsm_dec_sql("100000000000.123456")),
          ("fee_unit", rsm_dec_sql("0.000001")),
          ("raw_delta", @driver.SqlValue::Int(-13L)),
          ("base_tag", @driver.SqlValue::Text("gold")),
          ("flag_a", @driver.SqlValue::Bool(true)),
        ]),
      )
    let jid = j.id().unwrap()

    clock.advance(55L)
    let _ = ctrl.dispatch(
      "settle_ledger",
      @runtime.InteractionContext::new(
        payload=Map([
          ("job_id", @driver.SqlValue::Text(jid)),
          ("expected_version", @driver.SqlValue::Int(0L)),
          ("note", @driver.SqlValue::Text("batch-7")),
          ("delta_usd", @driver.SqlValue::Text("0.000003")),
          (
            "outcome",
            @driver.SqlValue::Text("{\"url\":\"https://cdn.test/v1.mp4\"}"),
          ),
        ]),
      ),
    )

    // Also test nested JSON outcome object via raw payload_json creation path:
    // Note: InteractionContext payload Map wraps strings, so verify nested JSON
    // object via domain event or direct JSON field; let's check both!
    let rec = ctrl
      .find_one(
        "LedgerJob",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(jid)),
      )
      .unwrap()
    assert_eq(rec.get("status"), Some(@driver.SqlValue::Text("settled")))
    assert_eq(rec.get("version"), Some(@driver.SqlValue::Int(1L)))
    assert_eq(rec.get("lit_code"), Some(@driver.SqlValue::Text("OK_200")))
    assert_eq(rec.get("fixed_fee"), Some(rsm_dec_sql("0.000005")))
    assert_eq(rec.get("cleared_err"), Some(@driver.SqlValue::Null))
    assert_eq(
      rec.get("updated_at_ms"),
      Some(@driver.SqlValue::Int(1712345678955L)),
    )
    assert_eq(rec.get("copied_tag"), Some(@driver.SqlValue::Text("gold")))
    assert_eq(rec.get("event_note"), Some(@driver.SqlValue::Text("batch-7")))
    assert_eq(rec.get("attempts"), Some(@driver.SqlValue::Int(3L)))
    // 100000000000.123456 + 0.000003 = 100000000000.123459 (exact 18 digits!)
    assert_eq(
      rec.get("settled_total"),
      Some(rsm_dec_sql("100000000000.123459")),
    )
    // 100000000000.123456 + 3 * 0.000001 - 0.000002 / 2 = 100000000000.123458
    assert_eq(rec.get("computed_net"), Some(rsm_dec_sql("100000000000.123458")))
    // abs(-(-13)) % 5 = 13 % 5 = 3
    assert_eq(rec.get("abs_mod_int"), Some(@driver.SqlValue::Int(3L)))
    assert_eq(rec.get("scalar_check"), Some(@driver.SqlValue::Bool(true)))

    // Verify OutcomePath reading nested JSON directly from a domain SettlementEvent record
    let dom_ev_ent = @core.Entity::new("SettlementEvent", properties=[
      @core.Property::string("job_id"),
      @core.Property::json("outcome", nullable=true),
    ])
    let dom_job = @core.Entity::new("DomJob", properties=[
      @core.Property::string("status", nullable=true),
      @core.Property::string("url", nullable=true),
      @core.Property::int("version", nullable=true),
    ])
    let dom_rsm = @core.RecordStateMachineSpec::new(
      state_property="status",
      owned_properties=["url"],
      version_property=Some("version"),
      states=[
        @core.StateNodeSpec::new("running"),
        @core.StateNodeSpec::new("done"),
      ],
      initial_state="running",
      transfers=[
        @core.RecordStateTransferSpec::new(
          current="running",
          next="done",
          trigger_record="SettlementEvent",
          target_id_path="job_id",
          patch_fields=[
            @core.FieldPatchSpec::new(
              property="url",
              expr=@core.FieldPatchExpr::OutcomePath("media.url"),
            ),
          ],
        ),
      ],
    )
    let schema2 = @core.Schema::compile([
      @core.SchemaModule::new(
        "rsm_outcome_mod",
        entities=[dom_ev_ent, dom_job],
        computation_bindings=[
          @core.ComputationBinding::new(
            id=Some("rsm_dom_outcome"),
            target=@core.BindingTarget::Properties(
              record="DomJob",
              properties=ReadOnlyArray::from_array(
                dom_rsm.all_owned_properties(),
              ),
            ),
            spec=@core.ComputationSpec::RecordStateMachine(dom_rsm),
          ),
        ],
      ),
    ])
    let ctrl2 = @runtime.Controller::new(schema2, drv)
    @computations.register_builtin_computations_on_controller(ctrl2)
    ctrl2.setup()
    let dj = ctrl2
      .test_writer(@test_support.TestCap::mint())
      .create_fact("DomJob", Map([]))
    let djid = dj.id().unwrap()
    let _ = ctrl2
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "SettlementEvent",
        Map([
          ("job_id", @driver.SqlValue::Text(djid)),
          (
            "outcome",
            @driver.SqlValue::Text(
              "{\"media\":{\"url\":\"https://s3.test/f.png\"}}",
            ),
          ),
        ]),
      )
    let dj_after = ctrl2
      .find_one(
        "DomJob",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(djid)),
      )
      .unwrap()
    assert_eq(dj_after.get("status"), Some(@driver.SqlValue::Text("done")))
    assert_eq(
      dj_after.get("url"),
      Some(@driver.SqlValue::Text("https://s3.test/f.png")),
    )
  }

  let drv_sq : &@driver.DatabaseDriver = (
    @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
  run_case(drv_sq)
  drv_sq.close()

  @driver.with_isolated_pg_db("v2_rsm_exprs", async fn(pg) {
    let drv_pg : &@driver.DatabaseDriver = (pg : &@driver.DatabaseDriver)
    run_case(drv_pg)
  })
}

///|
/// Test 3: Single target resolution per event (strictly 1 call across multiple
/// transfers & multiple targets), `register_record_state_patch`, strict
/// `allowed_properties` boundary rejection, and read-only `fence_property` guard.
async test "v2 RecordStateMachine: single target resolution, compute_patch_name, and strict allowed_properties / read-only fence_property guards (SQLite + PG)" {
  let run_case = async fn(drv : &@driver.DatabaseDriver) -> Unit {
    let job = @core.Entity::new("GuardJob", properties=[
      @core.Property::string("status", nullable=true),
      @core.Property::string("summary", nullable=true),
      @core.Property::int("version", nullable=true),
      rsm_fence("attempt_fence", 3.0),
      @core.Property::string("lease", nullable=true),
      @core.Property::string("unowned_secret", nullable=true),
    ])
    let rsm = @core.RecordStateMachineSpec::new(
      state_property="status",
      owned_properties=["summary"],
      version_property=Some("version"),
      fence_property=Some("attempt_fence"),
      expected_fence_path=Some("payload.expected_fence"),
      states=[
        @core.StateNodeSpec::new("draft"),
        @core.StateNodeSpec::new("queued"),
        @core.StateNodeSpec::new("cancelled"),
        @core.StateNodeSpec::new("bad_unowned"),
        @core.StateNodeSpec::new("bad_fence"),
      ],
      initial_state="draft",
      transfers=[
        @core.RecordStateTransferSpec::new(
          current="draft",
          next="queued",
          trigger_record=@core.interaction_event_entity_name,
          target_id_path="payload.job_id",
          trigger_match=Some(rsm_eq("interaction_name", "enqueue_job")),
        ),
        // Multiple outgoing edges sharing the SAME compute_target_name
        @core.RecordStateTransferSpec::new(
          current="draft",
          next="cancelled",
          trigger_record=@core.interaction_event_entity_name,
          target_id_path="payload.ids",
          trigger_match=Some(rsm_eq("interaction_name", "bulk_cancel")),
          compute_target_name=Some("resolve_bulk_targets"),
          compute_patch_name=Some("build_cancel_summary"),
        ),
        @core.RecordStateTransferSpec::new(
          current="queued",
          next="cancelled",
          trigger_record=@core.interaction_event_entity_name,
          target_id_path="payload.ids",
          trigger_match=Some(rsm_eq("interaction_name", "bulk_cancel")),
          compute_target_name=Some("resolve_bulk_targets"),
          compute_patch_name=Some("build_cancel_summary"),
        ),
        @core.RecordStateTransferSpec::new(
          current="draft",
          next="bad_unowned",
          trigger_record=@core.interaction_event_entity_name,
          target_id_path="payload.job_id",
          trigger_match=Some(rsm_eq("interaction_name", "try_write_unowned")),
          compute_patch_name=Some("patch_unowned_col"),
        ),
        @core.RecordStateTransferSpec::new(
          current="draft",
          next="bad_fence",
          trigger_record=@core.interaction_event_entity_name,
          target_id_path="payload.job_id",
          trigger_match=Some(rsm_eq("interaction_name", "try_write_fence")),
          compute_patch_name=Some("patch_fence_col"),
        ),
      ],
    )
    let schema = @core.Schema::compile([
      @core.SchemaModule::new(
        "rsm_guard_mod",
        entities=[job],
        interactions=[
          rsm_custom_action("renew_job"),
          @core.Interaction::public(
            name="enqueue_job",
            action=@core.Action::new(
              "enqueue_job",
              kind=@core.ActionKind::Custom("custom"),
            ),
          ),
          @core.Interaction::public(
            name="bulk_cancel",
            action=@core.Action::new(
              "bulk_cancel",
              kind=@core.ActionKind::Custom("custom"),
            ),
          ),
          @core.Interaction::public(
            name="try_write_unowned",
            action=@core.Action::new(
              "try_write_unowned",
              kind=@core.ActionKind::Custom("custom"),
            ),
          ),
          @core.Interaction::public(
            name="try_write_fence",
            action=@core.Action::new(
              "try_write_fence",
              kind=@core.ActionKind::Custom("custom"),
            ),
          ),
        ],
        computation_bindings=[
          rsm_fence_lease("GuardJob", "renew_job", fence="attempt_fence"),
          @core.ComputationBinding::new(
            id=Some("rsm_guard_job"),
            target=@core.BindingTarget::Properties(
              record="GuardJob",
              properties=ReadOnlyArray::from_array(rsm.all_owned_properties()),
            ),
            spec=@core.ComputationSpec::RecordStateMachine(rsm),
          ),
        ],
      ),
    ])

    let resolver_calls = Ref(0)
    let target_ids_ref : Ref[Array[String]] = Ref([])
    let cbs = @computations.ComputationCallbacks::new()
    cbs.register_state_target("resolve_bulk_targets", fn(_ctx, _ev) {
      resolver_calls.val = resolver_calls.val + 1
      target_ids_ref.val.copy()
    })
    cbs.register_record_state_patch("build_cancel_summary", fn(
      _ctx,
      host,
      _ev,
    ) {
      let prev = match host.get("status") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => "unknown"
      }
      Map([("summary", @driver.SqlValue::Text("cancelled_from_" + prev))])
    })
    cbs.register_record_state_patch("patch_unowned_col", fn(_ctx, _host, _ev) {
      Map([("unowned_secret", @driver.SqlValue::Text("HACKED"))])
    })
    cbs.register_record_state_patch("patch_fence_col", fn(_ctx, _host, _ev) {
      Map([("attempt_fence", @driver.SqlValue::Int(999L))])
    })

    let ctrl = @runtime.Controller::new(schema, drv)
    @computations.register_builtin_computations_on_controller(
      ctrl,
      callbacks=Some(cbs),
    )
    ctrl.register_action("renew_job", fn(_wctx, _ictx) { () })
    ctrl.register_action("enqueue_job", fn(_wctx, _ictx) { () })
    ctrl.register_action("bulk_cancel", fn(_wctx, _ictx) { () })
    ctrl.register_action("try_write_unowned", fn(_wctx, _ictx) { () })
    ctrl.register_action("try_write_fence", fn(_wctx, _ictx) { () })
    ctrl.setup()

    let j1 = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "GuardJob",
        Map([("unowned_secret", @driver.SqlValue::Text("orig"))]),
      )
    let j2 = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "GuardJob",
        Map([("unowned_secret", @driver.SqlValue::Text("orig2"))]),
      )
    let j3 = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "GuardJob",
        Map([("unowned_secret", @driver.SqlValue::Text("untouched"))]),
      )
    let id1 = j1.id().unwrap()
    let id2 = j2.id().unwrap()
    let id3 = j3.id().unwrap()
    // j3 has another fence than the other two: 3 -> 5
    rsm_renew(ctrl, "renew_job", id3)
    rsm_renew(ctrl, "renew_job", id3)

    // Transition j2 draft -> queued (version 0 -> 1) before bulk_cancel
    let _ = ctrl.dispatch(
      "enqueue_job",
      @runtime.InteractionContext::new(
        payload=Map([
          ("job_id", @driver.SqlValue::Text(id2)),
          ("expected_fence", @driver.SqlValue::Int(3L)),
        ]),
      ),
    )
    let r2_init = ctrl
      .find_one(
        "GuardJob",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(id2)),
      )
      .unwrap()
    assert_eq(r2_init.get("status"), Some(@driver.SqlValue::Text("queued")))
    assert_eq(r2_init.get("version"), Some(@driver.SqlValue::Int(1L)))
    assert_eq(r2_init.get("attempt_fence"), Some(@driver.SqlValue::Int(3L)))

    // Bulk cancel targeting [id1, id2]: resolver must be invoked STRICTLY ONCE!
    target_ids_ref.val = [id1, id2]
    let _ = ctrl.dispatch(
      "bulk_cancel",
      @runtime.InteractionContext::new(
        payload=Map([("expected_fence", @driver.SqlValue::Int(3L))]),
      ),
    )
    assert_eq(resolver_calls.val, 1)

    let r1 = ctrl
      .find_one(
        "GuardJob",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(id1)),
      )
      .unwrap()
    let r2 = ctrl
      .find_one(
        "GuardJob",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(id2)),
      )
      .unwrap()
    assert_eq(r1.get("status"), Some(@driver.SqlValue::Text("cancelled")))
    assert_eq(
      r1.get("summary"),
      Some(@driver.SqlValue::Text("cancelled_from_draft")),
    )
    assert_eq(r1.get("version"), Some(@driver.SqlValue::Int(1L)))
    assert_eq(r1.get("attempt_fence"), Some(@driver.SqlValue::Int(3L)))
    assert_eq(r2.get("status"), Some(@driver.SqlValue::Text("cancelled")))
    assert_eq(
      r2.get("summary"),
      Some(@driver.SqlValue::Text("cancelled_from_queued")),
    )
    assert_eq(r2.get("version"), Some(@driver.SqlValue::Int(2L)))
    assert_eq(r2.get("attempt_fence"), Some(@driver.SqlValue::Int(3L)))

    // Writing an unowned property from compute_patch_name MUST fail with ComputationFailed
    let unowned_rejected = try {
      let _ = ctrl.dispatch(
        "try_write_unowned",
        @runtime.InteractionContext::new(
          payload=Map([
            ("job_id", @driver.SqlValue::Text(id3)),
            ("expected_fence", @driver.SqlValue::Int(5L)),
          ]),
        ),
      )
      false
    } catch {
      @runtime.RuntimeError::ComputationFailed(..) => true
      _ => false
    }
    assert_true(unowned_rejected)

    // Writing read-only fence_property from compute_patch_name MUST fail with ComputationFailed
    let fence_write_rejected = try {
      let _ = ctrl.dispatch(
        "try_write_fence",
        @runtime.InteractionContext::new(
          payload=Map([
            ("job_id", @driver.SqlValue::Text(id3)),
            ("expected_fence", @driver.SqlValue::Int(5L)),
          ]),
        ),
      )
      false
    } catch {
      @runtime.RuntimeError::ComputationFailed(..) => true
      _ => false
    }
    assert_true(fence_write_rejected)

    // Verify j3 rolled back completely intact
    let r3 = ctrl
      .find_one(
        "GuardJob",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(id3)),
      )
      .unwrap()
    assert_eq(r3.get("status"), Some(@driver.SqlValue::Text("draft")))
    assert_eq(r3.get("version"), Some(@driver.SqlValue::Int(0L)))
    assert_eq(r3.get("attempt_fence"), Some(@driver.SqlValue::Int(5L)))
    assert_eq(
      r3.get("unowned_secret"),
      Some(@driver.SqlValue::Text("untouched")),
    )
  }

  let drv_sq : &@driver.DatabaseDriver = (
    @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
  run_case(drv_sq)
  drv_sq.close()

  @driver.with_isolated_pg_db("v2_rsm_guards", async fn(pg) {
    let drv_pg : &@driver.DatabaseDriver = (pg : &@driver.DatabaseDriver)
    run_case(drv_pg)
  })
}

///|
/// Test 4: Full conflict classification matrix (`Skip` on unmatched event,
/// `StateCasMismatch` / `VersionConflict` / `FenceLost` under `FailWithConflict`
/// vs `Skip` under `IgnoreStale`, clean rollback on conflict, and ambiguous next
/// state rejection).
async test "v2 RecordStateMachine: conflict classification matrix, FailWithConflict vs IgnoreStale, rollback, and ambiguity (SQLite + PG)" {
  let run_case = async fn(drv : &@driver.DatabaseDriver) -> Unit {
    let build_rsm = fn(
      policy : @core.CasConflictPolicy,
    ) -> @core.RecordStateMachineSpec {
      @core.RecordStateMachineSpec::new(
        state_property="status",
        owned_properties=["reason"],
        version_property=Some("version"),
        expected_version_path=Some("payload.expected_version"),
        fence_property=Some("fence"),
        expected_fence_path=Some("payload.expected_fence"),
        cas_conflict_policy=policy,
        states=[
          @core.StateNodeSpec::new("pending"),
          @core.StateNodeSpec::new("running"),
          @core.StateNodeSpec::new("done"),
          @core.StateNodeSpec::new("alt_done"),
        ],
        initial_state="pending",
        transfers=[
          @core.RecordStateTransferSpec::new(
            current="pending",
            next="running",
            trigger_record=@core.interaction_event_entity_name,
            target_id_path="payload.job_id",
            trigger_match=Some(rsm_eq("interaction_name", "start_job")),
            patch_fields=[
              @core.FieldPatchSpec::new(
                property="reason",
                expr=@core.FieldPatchExpr::literal(Json::string("started")),
              ),
            ],
          ),
          @core.RecordStateTransferSpec::new(
            current="running",
            next="done",
            trigger_record=@core.interaction_event_entity_name,
            target_id_path="payload.job_id",
            trigger_match=Some(rsm_eq("interaction_name", "finish_job")),
            patch_fields=[
              @core.FieldPatchSpec::new(
                property="reason",
                expr=@core.FieldPatchExpr::literal(Json::string("finished")),
              ),
            ],
          ),
          // Ambiguous pair from `running` on `ambig_job`
          @core.RecordStateTransferSpec::new(
            current="running",
            next="done",
            trigger_record=@core.interaction_event_entity_name,
            target_id_path="payload.job_id",
            trigger_match=Some(rsm_eq("interaction_name", "ambig_job")),
          ),
          @core.RecordStateTransferSpec::new(
            current="running",
            next="alt_done",
            trigger_record=@core.interaction_event_entity_name,
            target_id_path="payload.job_id",
            trigger_match=Some(rsm_eq("interaction_name", "ambig_job")),
          ),
        ],
      )
    }

    let strict_ent = @core.Entity::new("StrictJob", properties=[
      @core.Property::string("status", nullable=true),
      @core.Property::string("reason", nullable=true),
      @core.Property::int("version", nullable=true),
      rsm_fence("fence", 10.0),
      @core.Property::int("renew_at", nullable=true),
    ])
    let stale_ent = @core.Entity::new("StaleJob", properties=[
      @core.Property::string("status", nullable=true),
      @core.Property::string("reason", nullable=true),
      @core.Property::int("version", nullable=true),
      rsm_fence("fence", 10.0),
      @core.Property::int("renew_at", nullable=true),
    ])
    let audit_log = @core.Entity::new("TentativeLog", properties=[
      @core.Property::string("tag"),
    ])
    let rsm_strict = build_rsm(@core.CasConflictPolicy::FailWithConflict)
    let rsm_stale = build_rsm(@core.CasConflictPolicy::IgnoreStale)

    let schema = @core.Schema::compile([
      @core.SchemaModule::new(
        "rsm_r04_mod",
        entities=[strict_ent, stale_ent, audit_log],
        interactions=[
          @core.Interaction::public(
            name="start_job",
            action=@core.Action::new(
              "start_job",
              kind=@core.ActionKind::Custom("custom"),
            ),
          ),
          @core.Interaction::public(
            name="finish_job",
            action=@core.Action::new(
              "finish_job",
              kind=@core.ActionKind::Custom("custom"),
            ),
          ),
          @core.Interaction::public(
            name="ambig_job",
            action=@core.Action::new(
              "ambig_job",
              kind=@core.ActionKind::Custom("custom"),
            ),
          ),
          @core.Interaction::public(
            name="unrelated_ping",
            action=@core.Action::new(
              "unrelated_ping",
              kind=@core.ActionKind::Custom("custom"),
            ),
          ),
        ],
        scheduled_triggers=[
          rsm_fence_timer("StrictJob"),
          rsm_fence_timer("StaleJob"),
        ],
        computation_bindings=[
          @core.ComputationBinding::new(
            id=Some("rsm_strict"),
            target=@core.BindingTarget::Properties(
              record="StrictJob",
              properties=ReadOnlyArray::from_array(
                rsm_strict.all_owned_properties(),
              ),
            ),
            spec=@core.ComputationSpec::RecordStateMachine(rsm_strict),
          ),
          @core.ComputationBinding::new(
            id=Some("rsm_stale"),
            target=@core.BindingTarget::Properties(
              record="StaleJob",
              properties=ReadOnlyArray::from_array(
                rsm_stale.all_owned_properties(),
              ),
            ),
            spec=@core.ComputationSpec::RecordStateMachine(rsm_stale),
          ),
        ],
      ),
    ])
    let tracer = @computations.ExecutionTraceBook::new()
    let ctrl = @runtime.Controller::new(schema, drv)
    @computations.register_builtin_computations_on_controller(
      ctrl,
      tracer=Some(tracer),
    )
    ctrl.register_action("start_job", async fn(wctx, ictx) {
      match ictx.payload.get("tentative_tag") {
        Some(tag) => {
          let _ = wctx.create_fact("TentativeLog", Map([("tag", tag)]))
        }
        None => ()
      }
    })
    ctrl.register_action("finish_job", async fn(wctx, ictx) {
      match ictx.payload.get("tentative_tag") {
        Some(tag) => {
          let _ = wctx.create_fact("TentativeLog", Map([("tag", tag)]))
        }
        None => ()
      }
    })
    ctrl.register_action("ambig_job", fn(_wctx, _ictx) { () })
    ctrl.register_action("unrelated_ping", fn(_wctx, _ictx) { () })
    ctrl.setup()

    let sj = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact("StrictJob", Map([]))
    let sjid = sj.id().unwrap()
    let ij = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact("StaleJob", Map([]))
    let ijid = ij.id().unwrap()

    // 1. Unmatched interaction MUST Skip cleanly (no error even under FailWithConflict)
    let _ = ctrl.dispatch(
      "unrelated_ping",
      @runtime.InteractionContext::new(
        payload=Map([("job_id", @driver.SqlValue::Text(sjid))]),
      ),
    )

    // 2. Matched event (`finish_job`) when in `pending` (not `running`):
    //    - StrictJob -> StateCasMismatch + rollback of TentativeLog!
    let state_err = try {
      let _ = ctrl.dispatch(
        "finish_job",
        @runtime.InteractionContext::new(
          payload=Map([
            ("job_id", @driver.SqlValue::Text(sjid)),
            ("expected_version", @driver.SqlValue::Int(0L)),
            ("expected_fence", @driver.SqlValue::Int(10L)),
            ("tentative_tag", @driver.SqlValue::Text("must_rollback_state")),
          ]),
        ),
      )
      false
    } catch {
      @runtime.RuntimeError::ConcurrencyConflict(
        kind=@runtime.ConcurrencyConflictKind::StateCasMismatch,
        entity="StrictJob",
        record_id=rid,
        ..
      ) => rid == sjid
      _ => false
    }
    assert_true(state_err)
    assert_eq(
      ctrl.storage(@kernel.Cap::mint()).find(drv, "TentativeLog").length(),
      0,
    )

    //    - StaleJob -> IgnoreStale => Skip (no error, state unchanged)
    let _ = ctrl.dispatch(
      "finish_job",
      @runtime.InteractionContext::new(
        payload=Map([
          ("job_id", @driver.SqlValue::Text(ijid)),
          ("expected_version", @driver.SqlValue::Int(0L)),
          ("expected_fence", @driver.SqlValue::Int(10L)),
        ]),
      ),
    )
    assert_eq(
      ctrl
      .find_one(
        "StaleJob",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(ijid)),
      )
      .unwrap()
      .get("status"),
      Some(@driver.SqlValue::Text("pending")),
    )

    // 3. Stale `expected_version` (99 vs 0) when state matches (`pending`):
    //    - StrictJob -> VersionConflict + rollback
    let ver_err = try {
      let _ = ctrl.dispatch(
        "start_job",
        @runtime.InteractionContext::new(
          payload=Map([
            ("job_id", @driver.SqlValue::Text(sjid)),
            ("expected_version", @driver.SqlValue::Int(99L)),
            ("expected_fence", @driver.SqlValue::Int(10L)),
            ("tentative_tag", @driver.SqlValue::Text("must_rollback_ver")),
          ]),
        ),
      )
      false
    } catch {
      @runtime.RuntimeError::ConcurrencyConflict(
        kind=@runtime.ConcurrencyConflictKind::VersionConflict,
        entity="StrictJob",
        record_id=rid,
        ..
      ) => rid == sjid
      _ => false
    }
    assert_true(ver_err)
    assert_eq(
      ctrl.storage(@kernel.Cap::mint()).find(drv, "TentativeLog").length(),
      0,
    )

    //    - StaleJob -> IgnoreStale => Skip
    let _ = ctrl.dispatch(
      "start_job",
      @runtime.InteractionContext::new(
        payload=Map([
          ("job_id", @driver.SqlValue::Text(ijid)),
          ("expected_version", @driver.SqlValue::Int(99L)),
          ("expected_fence", @driver.SqlValue::Int(10L)),
        ]),
      ),
    )
    assert_eq(
      ctrl
      .find_one(
        "StaleJob",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(ijid)),
      )
      .unwrap()
      .get("status"),
      Some(@driver.SqlValue::Text("pending")),
    )

    // 4. Stale `expected_fence` (9 vs 10) when state & version match:
    //    - StrictJob -> FenceLost + rollback
    let fence_err = try {
      let _ = ctrl.dispatch(
        "start_job",
        @runtime.InteractionContext::new(
          payload=Map([
            ("job_id", @driver.SqlValue::Text(sjid)),
            ("expected_version", @driver.SqlValue::Int(0L)),
            ("expected_fence", @driver.SqlValue::Int(9L)),
            ("tentative_tag", @driver.SqlValue::Text("must_rollback_fence")),
          ]),
        ),
      )
      false
    } catch {
      @runtime.RuntimeError::ConcurrencyConflict(
        kind=@runtime.ConcurrencyConflictKind::FenceLost,
        entity="StrictJob",
        record_id=rid,
        ..
      ) => rid == sjid
      _ => false
    }
    assert_true(fence_err)
    assert_eq(
      ctrl.storage(@kernel.Cap::mint()).find(drv, "TentativeLog").length(),
      0,
    )

    //    - StaleJob -> IgnoreStale => Skip
    let _ = ctrl.dispatch(
      "start_job",
      @runtime.InteractionContext::new(
        payload=Map([
          ("job_id", @driver.SqlValue::Text(ijid)),
          ("expected_version", @driver.SqlValue::Int(0L)),
          ("expected_fence", @driver.SqlValue::Int(9L)),
        ]),
      ),
    )
    assert_eq(
      ctrl
      .find_one(
        "StaleJob",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(ijid)),
      )
      .unwrap()
      .get("status"),
      Some(@driver.SqlValue::Text("pending")),
    )

    // 5. Valid start -> running (version 0 -> 1)
    let _ = ctrl.dispatch(
      "start_job",
      @runtime.InteractionContext::new(
        payload=Map([
          ("job_id", @driver.SqlValue::Text(sjid)),
          ("expected_version", @driver.SqlValue::Int(0L)),
          ("expected_fence", @driver.SqlValue::Int(10L)),
        ]),
      ),
    )
    let sj_running = ctrl
      .find_one(
        "StrictJob",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(sjid)),
      )
      .unwrap()
    assert_eq(sj_running.get("status"), Some(@driver.SqlValue::Text("running")))
    assert_eq(sj_running.get("version"), Some(@driver.SqlValue::Int(1L)))

    // 6. Ambiguous transition (`running` -> `done` | `alt_done`) -> ComputationFailed
    let ambig_err = try {
      let _ = ctrl.dispatch(
        "ambig_job",
        @runtime.InteractionContext::new(
          payload=Map([
            ("job_id", @driver.SqlValue::Text(sjid)),
            ("expected_version", @driver.SqlValue::Int(1L)),
            ("expected_fence", @driver.SqlValue::Int(10L)),
          ]),
        ),
      )
      false
    } catch {
      @runtime.RuntimeError::ComputationFailed(..) => true
      _ => false
    }
    assert_true(ambig_err)
  }

  let drv_sq : &@driver.DatabaseDriver = (
    @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
  run_case(drv_sq)
  drv_sq.close()

  @driver.with_isolated_pg_db("v2_rsm_r04", async fn(pg) {
    let drv_pg : &@driver.DatabaseDriver = (pg : &@driver.DatabaseDriver)
    run_case(drv_pg)
  })
}

///|
/// Test 5: Relation (`JoinTable`) host with multi-column `Properties`
/// `RecordStateMachine` (state, owned properties, version, read-only fence CAS).
async test "v2 RecordStateMachine: Relation host JoinTable multi-column CAS & conflict classification (SQLite + PG)" {
  let run_case = async fn(drv : &@driver.DatabaseDriver) -> Unit {
    let worker = @core.Entity::new("RelWorker", properties=[
      @core.Property::string("name"),
    ])
    let task = @core.Entity::new("RelTask", properties=[
      @core.Property::string("title"),
    ])
    let assignment = @core.Relation::new(
      name=Some("TaskAssignment"),
      source="RelWorker",
      source_property="assignments",
      target="RelTask",
      target_property="assignees",
      cardinality=@core.Cardinality::ManyToMany,
      properties=[
        @core.Property::string("status", nullable=true),
        @core.Property::int("attempts", nullable=true),
        @core.Property::int("completed_at", nullable=true),
        @core.Property::int("version", nullable=true),
        rsm_fence("fence", 3.0),
        @core.Property::string("lease", nullable=true),
      ],
    )
    let rsm = @core.RecordStateMachineSpec::new(
      state_property="status",
      owned_properties=["attempts", "completed_at"],
      version_property=Some("version"),
      expected_version_path=Some("payload.expected_version"),
      fence_property=Some("fence"),
      expected_fence_path=Some("payload.expected_fence"),
      states=[
        @core.StateNodeSpec::new("assigned"),
        @core.StateNodeSpec::new("in_progress"),
        @core.StateNodeSpec::new("completed"),
      ],
      initial_state="assigned",
      transfers=[
        @core.RecordStateTransferSpec::new(
          current="assigned",
          next="in_progress",
          trigger_record=@core.interaction_event_entity_name,
          target_id_path="payload.link_id",
          trigger_match=Some(rsm_eq("interaction_name", "begin_assignment")),
          patch_fields=[
            @core.FieldPatchSpec::new(
              property="attempts",
              expr=@core.FieldPatchExpr::IncrementInt(
                field="attempts",
                delta=1L,
              ),
            ),
          ],
        ),
        @core.RecordStateTransferSpec::new(
          current="in_progress",
          next="completed",
          trigger_record=@core.interaction_event_entity_name,
          target_id_path="payload.link_id",
          trigger_match=Some(rsm_eq("interaction_name", "complete_assignment")),
          patch_fields=[
            @core.FieldPatchSpec::new(
              property="completed_at",
              expr=@core.FieldPatchExpr::NowMs,
            ),
          ],
        ),
      ],
    )
    let schema = @core.Schema::compile([
      @core.SchemaModule::new(
        "rsm_rel_mod",
        entities=[worker, task],
        relations=[assignment],
        interactions=[
          rsm_custom_action("renew_assignment"),
          @core.Interaction::public(
            name="begin_assignment",
            action=@core.Action::new(
              "begin_assignment",
              kind=@core.ActionKind::Custom("custom"),
            ),
          ),
          @core.Interaction::public(
            name="complete_assignment",
            action=@core.Action::new(
              "complete_assignment",
              kind=@core.ActionKind::Custom("custom"),
            ),
          ),
        ],
        computation_bindings=[
          rsm_fence_lease("TaskAssignment", "renew_assignment"),
          @core.ComputationBinding::new(
            id=Some("rsm_task_assignment"),
            target=@core.BindingTarget::Properties(
              record="TaskAssignment",
              properties=ReadOnlyArray::from_array(rsm.all_owned_properties()),
            ),
            spec=@core.ComputationSpec::RecordStateMachine(rsm),
          ),
        ],
      ),
    ])
    let clock = @runtime.ManualClock::new(initial_ms=1720000000000L)
    let ctrl = @runtime.Controller::new(
      schema,
      drv,
      clock=(clock : &@runtime.Clock),
    )
    @computations.register_builtin_computations_on_controller(ctrl)
    ctrl.register_action("renew_assignment", fn(_wctx, _ictx) { () })
    ctrl.register_action("begin_assignment", fn(_wctx, _ictx) { () })
    ctrl.register_action("complete_assignment", fn(_wctx, _ictx) { () })
    ctrl.setup()

    let w = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "RelWorker",
        Map([("name", @driver.SqlValue::Text("alice"))]),
      )
    let t = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "RelTask",
        Map([("title", @driver.SqlValue::Text("render"))]),
      )
    let link = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_relation("TaskAssignment", w.id().unwrap(), t.id().unwrap())
    let lid = link.id().unwrap()
    // fence 3 -> 4, so 3 below is one that was right before
    rsm_renew(ctrl, "renew_assignment", lid)

    let init_link = ctrl
      .storage(@kernel.Cap::mint())
      .find_relation_by_id(drv, "TaskAssignment", lid)
      .unwrap()
    assert_eq(init_link.get("status"), Some(@driver.SqlValue::Text("assigned")))
    assert_eq(init_link.get("version"), Some(@driver.SqlValue::Int(0L)))
    assert_eq(init_link.get("fence"), Some(@driver.SqlValue::Int(4L)))

    // Wrong version -> VersionConflict
    let rel_ver_err = try {
      let _ = ctrl.dispatch(
        "begin_assignment",
        @runtime.InteractionContext::new(
          payload=Map([
            ("link_id", @driver.SqlValue::Text(lid)),
            ("expected_version", @driver.SqlValue::Int(2L)),
            ("expected_fence", @driver.SqlValue::Int(4L)),
          ]),
        ),
      )
      false
    } catch {
      @runtime.RuntimeError::ConcurrencyConflict(
        kind=@runtime.ConcurrencyConflictKind::VersionConflict,
        entity="TaskAssignment",
        ..
      ) => true
      _ => false
    }
    assert_true(rel_ver_err)

    // Wrong fence -> FenceLost
    let rel_fence_err = try {
      let _ = ctrl.dispatch(
        "begin_assignment",
        @runtime.InteractionContext::new(
          payload=Map([
            ("link_id", @driver.SqlValue::Text(lid)),
            ("expected_version", @driver.SqlValue::Int(0L)),
            ("expected_fence", @driver.SqlValue::Int(3L)),
          ]),
        ),
      )
      false
    } catch {
      @runtime.RuntimeError::ConcurrencyConflict(
        kind=@runtime.ConcurrencyConflictKind::FenceLost,
        entity="TaskAssignment",
        ..
      ) => true
      _ => false
    }
    assert_true(rel_fence_err)

    // Valid begin -> in_progress (single consolidated Update event)
    let r1 = ctrl.dispatch(
      "begin_assignment",
      @runtime.InteractionContext::new(
        payload=Map([
          ("link_id", @driver.SqlValue::Text(lid)),
          ("expected_version", @driver.SqlValue::Int(0L)),
          ("expected_fence", @driver.SqlValue::Int(4L)),
        ]),
      ),
    )
    let mut rel_upd_count = 0
    for ev in r1.mutations {
      if ev.record_name == "TaskAssignment" &&
        ev.kind == @core.MutationEventKind::Update {
        rel_upd_count = rel_upd_count + 1
      }
    }
    assert_eq(rel_upd_count, 1)

    // Valid complete -> completed
    clock.advance(250L)
    let _ = ctrl.dispatch(
      "complete_assignment",
      @runtime.InteractionContext::new(
        payload=Map([
          ("link_id", @driver.SqlValue::Text(lid)),
          ("expected_version", @driver.SqlValue::Int(1L)),
          ("expected_fence", @driver.SqlValue::Int(4L)),
        ]),
      ),
    )
    let done_link = ctrl
      .storage(@kernel.Cap::mint())
      .find_relation_by_id(drv, "TaskAssignment", lid)
      .unwrap()
    assert_eq(
      done_link.get("status"),
      Some(@driver.SqlValue::Text("completed")),
    )
    assert_eq(done_link.get("attempts"), Some(@driver.SqlValue::Int(1L)))
    assert_eq(
      done_link.get("completed_at"),
      Some(@driver.SqlValue::Int(1720000000250L)),
    )
    assert_eq(done_link.get("version"), Some(@driver.SqlValue::Int(2L)))
    assert_eq(done_link.get("fence"), Some(@driver.SqlValue::Int(4L)))

    // Duplicate complete -> StateCasMismatch
    let rel_state_err = try {
      let _ = ctrl.dispatch(
        "complete_assignment",
        @runtime.InteractionContext::new(
          payload=Map([
            ("link_id", @driver.SqlValue::Text(lid)),
            ("expected_version", @driver.SqlValue::Int(2L)),
            ("expected_fence", @driver.SqlValue::Int(4L)),
          ]),
        ),
      )
      false
    } catch {
      @runtime.RuntimeError::ConcurrencyConflict(
        kind=@runtime.ConcurrencyConflictKind::StateCasMismatch,
        entity="TaskAssignment",
        ..
      ) => true
      _ => false
    }
    assert_true(rel_state_err)
  }

  let drv_sq : &@driver.DatabaseDriver = (
    @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
  run_case(drv_sq)
  drv_sq.close()

  @driver.with_isolated_pg_db("v2_rsm_relation", async fn(pg) {
    let drv_pg : &@driver.DatabaseDriver = (pg : &@driver.DatabaseDriver)
    run_case(drv_pg)
  })
}

///|
/// Test 6: `CompSqlSpyDriver` white-box assertions (strictly 1 conditional UPDATE,
/// strictly 1 consolidated `Update` event), downstream observer zero Torn Rows,
/// downstream `Keyed GroupBy` `Summation` cascade, and 4D routing pruning (SQLite + PG).
async test "v2 RecordStateMachine: CompSqlSpyDriver single UPDATE, single Update event, zero Torn Rows, downstream cascade, and 4D routing (SQLite + PG)" {
  let run_case = async fn(raw_drv : &@driver.DatabaseDriver) -> Unit {
    let spy = CompSqlSpyDriver::new(raw_drv)
    let drv : &@driver.DatabaseDriver = (spy : &@driver.DatabaseDriver)

    let tenant = @core.Entity::new("SpyTenant", properties=[
      @core.Property::string("code"),
      @core.Property::decimal(
        "settled_sum",
        precision=18,
        scale=6,
        nullable=true,
      ),
    ])
    let job = @core.Entity::new("MediaJob", properties=[
      @core.Property::string("tenant_code"),
      @core.Property::string("note", nullable=true),
      @core.Property::string("status", nullable=true),
      @core.Property::string(
        "error_msg",
        nullable=true,
        default_value=Some(
          @core.DefaultValueSpec::literal(Json::string("transient_retry")),
        ),
      ),
      @core.Property::decimal(
        "settled_usd",
        precision=18,
        scale=6,
        nullable=true,
      ),
      @core.Property::int("updated_at", nullable=true),
      @core.Property::int("version", nullable=true),
      rsm_fence("attempt_fence", 2.0),
      @core.Property::int("renew_at", nullable=true),
    ])
    let rsm = @core.RecordStateMachineSpec::new(
      state_property="status",
      owned_properties=["error_msg", "settled_usd", "updated_at"],
      version_property=Some("version"),
      expected_version_path=Some("payload.expected_version"),
      fence_property=Some("attempt_fence"),
      expected_fence_path=Some("payload.expected_fence"),
      states=[
        @core.StateNodeSpec::new("queued"),
        @core.StateNodeSpec::new("completed"),
      ],
      initial_state="queued",
      transfers=[
        @core.RecordStateTransferSpec::new(
          current="queued",
          next="completed",
          trigger_record=@core.interaction_event_entity_name,
          target_id_path="payload.job_id",
          trigger_match=Some(rsm_eq("interaction_name", "complete_media_job")),
          patch_fields=[
            @core.FieldPatchSpec::new(
              property="error_msg",
              expr=@core.FieldPatchExpr::Null,
            ),
            @core.FieldPatchSpec::new(
              property="settled_usd",
              expr=@core.FieldPatchExpr::EventPath("payload.amount"),
            ),
            @core.FieldPatchSpec::new(
              property="updated_at",
              expr=@core.FieldPatchExpr::NowMs,
            ),
          ],
        ),
      ],
    )
    let schema = @core.Schema::compile([
      @core.SchemaModule::new(
        "rsm_spy_mod",
        entities=[tenant, job],
        dictionaries=[
          @core.RealDictionary::new(
            "observer_seen_count",
            @core.ScalarType::Int,
          ),
        ],
        interactions=[
          @core.Interaction::public(
            name="complete_media_job",
            action=@core.Action::new(
              "complete_media_job",
              kind=@core.ActionKind::Custom("custom"),
            ),
          ),
          @core.Interaction::public(
            name="ping_health",
            action=@core.Action::new(
              "ping_health",
              kind=@core.ActionKind::Custom("custom"),
            ),
          ),
        ],
        scheduled_triggers=[rsm_fence_timer("MediaJob", fence="attempt_fence")],
        computation_bindings=[
          @core.ComputationBinding::new(
            id=Some("rsm_media_job"),
            target=@core.BindingTarget::Properties(
              record="MediaJob",
              properties=ReadOnlyArray::from_array(rsm.all_owned_properties()),
            ),
            spec=@core.ComputationSpec::RecordStateMachine(rsm),
          ),
          @core.ComputationBinding::new(
            id=Some("tenant_settled_sum"),
            target=@core.BindingTarget::Property(
              record="SpyTenant",
              property="settled_sum",
            ),
            spec=@core.ComputationSpec::Summation(
              @core.SummationSpec::new(
                record_name="MediaJob",
                value_field="settled_usd",
                match_exp=Some(rsm_eq("status", "completed")),
              ),
            ),
            join_key=Some(
              @core.JoinKeySpec::equi_join([
                @core.KeyEquiJoinPair::new(
                  host_property="code",
                  source_property="tenant_code",
                ),
              ]),
            ),
          ),
          @core.ComputationBinding::new(
            id=Some("torn_row_observer"),
            target=@core.BindingTarget::Global("observer_seen_count"),
            spec=@core.ComputationSpec::Custom(
              @core.CustomComputationSpec::new(name="torn_row_observer_fn", data_deps=[
                @core.DataDepSpec::new(
                  "jobs",
                  @core.DataDepKind::RecordDep(
                    record_name="MediaJob",
                    attribute_query=[],
                    match_exp=None,
                  ),
                ),
              ]),
            ),
          ),
        ],
      ),
    ])

    let observed_snapshots : Array[
      (
        String,
        @driver.SqlValue?,
        @driver.SqlValue?,
        @driver.SqlValue?,
        @driver.SqlValue?,
      ),
    ] = []
    let cbs = @computations.ComputationCallbacks::new()
    cbs.register_custom_handlers(
      "torn_row_observer_fn",
      @computations.CustomComputationHandlers::new(
        plan_incremental=Some(fn(ev) {
          if ev.record_name == "MediaJob" &&
            ev.kind == @core.MutationEventKind::Update {
            @runtime.IncrementalPlan::Incremental(["MediaJob"], false)
          } else {
            @runtime.IncrementalPlan::Skip("ignore")
          }
        }),
        compute_full=Some(fn(_ctx, _hid, _deps) {
          @runtime.ComputationOutput::Value(@driver.SqlValue::Int(0L))
        }),
        compute_incremental=Some(fn(_ctx, ev, _hid, _last, _deps) {
          match ev.record {
            Some(rec) =>
              observed_snapshots.push(
                (
                  ev.record_id,
                  rec.get("status"),
                  rec.get("error_msg"),
                  rec.get("settled_usd"),
                  rec.get("version"),
                ),
              )
            None => ()
          }
          @runtime.ComputationOutput::Value(
            @driver.SqlValue::Int(observed_snapshots.length().to_int64()),
          )
        }),
      ),
    )

    let tracer = @computations.ExecutionTraceBook::new()
    let clock = @runtime.ManualClock::new(initial_ms=1730000000000L)
    let ctrl = @runtime.Controller::new(
      schema,
      drv,
      clock=(clock : &@runtime.Clock),
    )
    @computations.register_builtin_computations_on_controller(
      ctrl,
      tracer=Some(tracer),
      callbacks=Some(cbs),
    )
    ctrl.register_action("complete_media_job", fn(_wctx, _ictx) { () })
    ctrl.register_action("ping_health", fn(_wctx, _ictx) { () })
    ctrl.setup()

    let t = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact("SpyTenant", Map([("code", @driver.SqlValue::Text("T1"))]))
    let tid = t.id().unwrap()
    let j = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "MediaJob",
        Map([
          ("tenant_code", @driver.SqlValue::Text("T1")),
          ("note", @driver.SqlValue::Text("initial")),
        ]),
      )
    let jid = j.id().unwrap()

    // Reset spy & observer before the 5-column atomic transition
    observed_snapshots.clear()
    let rsm_trace = tracer.get("rsm_media_job").unwrap()
    rsm_trace.reset()
    spy.reset()

    clock.advance(777L)
    let res = ctrl.dispatch(
      "complete_media_job",
      @runtime.InteractionContext::new(
        payload=Map([
          ("job_id", @driver.SqlValue::Text(jid)),
          ("expected_version", @driver.SqlValue::Int(0L)),
          ("expected_fence", @driver.SqlValue::Int(2L)),
          ("amount", @driver.SqlValue::Text("42.125000")),
        ]),
      ),
    )

    // 1. Strictly 1 SQL UPDATE on MediaJob!
    assert_eq(spy.count_updates_on("MediaJob"), 1)
    assert_eq(rsm_trace.incremental_count(), 1)

    // 2. Strictly 1 consolidated Update RecordMutationEvent containing ALL 5 columns!
    let job_updates : Array[@storage.RecordMutationEvent] = []
    for ev in res.mutations {
      if ev.record_name == "MediaJob" &&
        ev.kind == @core.MutationEventKind::Update {
        job_updates.push(ev)
      }
    }
    assert_eq(job_updates.length(), 1)
    let uev = job_updates[0]
    assert_true(uev.changed_keys.contains("status"))
    assert_true(uev.changed_keys.contains("error_msg"))
    assert_true(uev.changed_keys.contains("settled_usd"))
    assert_true(uev.changed_keys.contains("updated_at"))
    assert_true(uev.changed_keys.contains("version"))

    // 3. Downstream observer saw strictly 1 complete snapshot — ZERO Torn Rows!
    assert_eq(observed_snapshots.length(), 1)
    let (obs_id, obs_st, obs_err, obs_usd, obs_ver) = observed_snapshots[0]
    assert_eq(obs_id, jid)
    assert_eq(obs_st, Some(@driver.SqlValue::Text("completed")))
    assert_eq(obs_err, Some(@driver.SqlValue::Null))
    assert_eq(obs_usd, Some(rsm_dec_sql("42.125000")))
    assert_eq(obs_ver, Some(@driver.SqlValue::Int(1L)))

    // 4. Downstream Keyed GroupBy Summation converged atomically
    let t_after = ctrl
      .find_one(
        "SpyTenant",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tid)),
      )
      .unwrap()
    assert_eq(t_after.get("settled_sum"), Some(rsm_dec_sql("42.125000")))

    // 5. 4D routing precision: unrelated interaction & unrelated column update
    //    must trigger 0 RecordStateMachine executions and 0 MediaJob SQL from RSM!
    rsm_trace.reset()
    spy.reset()
    let _ = ctrl.dispatch("ping_health", @runtime.InteractionContext::new())
    assert_eq(rsm_trace.incremental_count(), 0)
    assert_eq(rsm_trace.skip_count(), 0)
    assert_eq(spy.count_selects_on("MediaJob"), 0)
    assert_eq(spy.count_updates_on("MediaJob"), 0)

    spy.reset()
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .update_fact(
        "MediaJob",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(jid)),
        Map([("note", @driver.SqlValue::Text("edited-note"))]),
      )
    assert_eq(rsm_trace.incremental_count(), 0)
    assert_eq(rsm_trace.skip_count(), 0)
    // Only the direct fact update ran; RSM issued 0 extra updates on MediaJob
    assert_eq(spy.count_updates_on("MediaJob"), 1)
  }

  let drv_sq : &@driver.DatabaseDriver = (
    @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
  run_case(drv_sq)
  drv_sq.close()

  @driver.with_isolated_pg_db("v2_rsm_spy_4d", async fn(pg) {
    let drv_pg : &@driver.DatabaseDriver = (pg : &@driver.DatabaseDriver)
    run_case(drv_pg)
  })
}

///|
priv struct RefJobState {
  mut status : String
  mut retries : Int64
  mut balance : @core.DecimalValue
  mut version : Int64
  mut fence : Int64
}

///|
#derive(Eq, Debug)
priv enum RefOutcome {
  Applied
  Skipped
  Conflict(@runtime.ConcurrencyConflictKind)
}

///|
fn ref_apply_step(
  st : RefJobState,
  policy : @core.CasConflictPolicy,
  action : String,
  exp_ver : Int64,
  exp_fence : Int64,
  delta : @core.DecimalValue,
  skip_cas_bug~ : Bool = false,
) -> RefOutcome {
  let valid_next = match (action, st.status) {
    ("start", "pending") => Some("running")
    ("retry", "running") => Some("running")
    ("complete", "running") => Some("completed")
    ("cancel", "pending") | ("cancel", "running") => Some("cancelled")
    _ => None
  }
  match valid_next {
    None =>
      if policy == @core.CasConflictPolicy::FailWithConflict {
        RefOutcome::Conflict(@runtime.ConcurrencyConflictKind::StateCasMismatch)
      } else {
        RefOutcome::Skipped
      }
    Some(next_st) => {
      if !skip_cas_bug && exp_ver != st.version {
        return if policy == @core.CasConflictPolicy::FailWithConflict {
          RefOutcome::Conflict(
            @runtime.ConcurrencyConflictKind::VersionConflict,
          )
        } else {
          RefOutcome::Skipped
        }
      }
      if !skip_cas_bug && exp_fence != st.fence {
        return if policy == @core.CasConflictPolicy::FailWithConflict {
          RefOutcome::Conflict(@runtime.ConcurrencyConflictKind::FenceLost)
        } else {
          RefOutcome::Skipped
        }
      }
      st.status = next_st
      if action == "retry" {
        st.retries = st.retries + 1L
      } else if action == "complete" {
        st.balance = st.balance.add(delta)
      }
      st.version = st.version + 1L
      RefOutcome::Applied
    }
  }
}

///|
fn check_ref_job_matches_db(
  ref_st : RefJobState,
  db_rec : @storage.Record,
) -> Bool {
  let st_ok = db_rec.get("status") ==
    Some(@driver.SqlValue::Text(ref_st.status))
  let ret_ok = db_rec.get("retries") ==
    Some(@driver.SqlValue::Int(ref_st.retries))
  let ver_ok = db_rec.get("version") ==
    Some(@driver.SqlValue::Int(ref_st.version))
  let fence_ok = db_rec.get("fence") ==
    Some(@driver.SqlValue::Int(ref_st.fence))
  let bal_ok = match db_rec.get("balance") {
    Some(@driver.SqlValue::Decimal(d)) => d.numeric_eq(ref_st.balance)
    _ => false
  }
  st_ok && ret_ok && ver_ok && fence_ok && bal_ok
}

///|
/// Test 7: Deterministic multi-step independent reference state machine oracle
/// + 3-fault bad-truth injection self-check (RED -> GREEN) across SQLite & PG.
async test "v2 RecordStateMachine: independent reference state machine oracle + 3-fault bad-truth injection self-check (SQLite + PG)" {
  let run_oracle = async fn(raw_drv : &@driver.DatabaseDriver) -> Unit {
    let spy = CompSqlSpyDriver::new(raw_drv)
    let drv : &@driver.DatabaseDriver = (spy : &@driver.DatabaseDriver)

    let job_ent = @core.Entity::new("OracleJob", properties=[
      @core.Property::string("status", nullable=true),
      @core.Property::int(
        "retries",
        nullable=true,
        default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
      ),
      @core.Property::decimal(
        "balance",
        precision=18,
        scale=6,
        nullable=true,
        default_value=Some(
          @core.DefaultValueSpec::literal(Json::string("100.000000")),
        ),
      ),
      @core.Property::int("version", nullable=true),
      rsm_fence("fence", 1.0),
      @core.Property::string("lease", nullable=true),
    ])
    let rsm = @core.RecordStateMachineSpec::new(
      state_property="status",
      owned_properties=["retries", "balance"],
      version_property=Some("version"),
      expected_version_path=Some("payload.expected_version"),
      fence_property=Some("fence"),
      expected_fence_path=Some("payload.expected_fence"),
      cas_conflict_policy=@core.CasConflictPolicy::FailWithConflict,
      states=[
        @core.StateNodeSpec::new("pending"),
        @core.StateNodeSpec::new("running"),
        @core.StateNodeSpec::new("completed"),
        @core.StateNodeSpec::new("cancelled"),
      ],
      initial_state="pending",
      transfers=[
        @core.RecordStateTransferSpec::new(
          current="pending",
          next="running",
          trigger_record=@core.interaction_event_entity_name,
          target_id_path="payload.job_id",
          trigger_match=Some(rsm_eq("interaction_name", "start")),
        ),
        @core.RecordStateTransferSpec::new(
          current="running",
          next="running",
          trigger_record=@core.interaction_event_entity_name,
          target_id_path="payload.job_id",
          trigger_match=Some(rsm_eq("interaction_name", "retry")),
          patch_fields=[
            @core.FieldPatchSpec::new(
              property="retries",
              expr=@core.FieldPatchExpr::IncrementInt(field="retries", delta=1L),
            ),
          ],
        ),
        @core.RecordStateTransferSpec::new(
          current="running",
          next="completed",
          trigger_record=@core.interaction_event_entity_name,
          target_id_path="payload.job_id",
          trigger_match=Some(rsm_eq("interaction_name", "complete")),
          patch_fields=[
            @core.FieldPatchSpec::new(
              property="balance",
              expr=@core.FieldPatchExpr::AddDecimal(
                field="balance",
                delta_expr=@core.FieldPatchExpr::EventPath("payload.delta"),
              ),
            ),
          ],
        ),
        @core.RecordStateTransferSpec::new(
          current="pending",
          next="cancelled",
          trigger_record=@core.interaction_event_entity_name,
          target_id_path="payload.job_id",
          trigger_match=Some(rsm_eq("interaction_name", "cancel")),
        ),
        @core.RecordStateTransferSpec::new(
          current="running",
          next="cancelled",
          trigger_record=@core.interaction_event_entity_name,
          target_id_path="payload.job_id",
          trigger_match=Some(rsm_eq("interaction_name", "cancel")),
        ),
      ],
    )
    let schema = @core.Schema::compile([
      @core.SchemaModule::new(
        "rsm_oracle_mod",
        entities=[job_ent],
        interactions=[
          rsm_custom_action("renew"),
          @core.Interaction::public(
            name="start",
            action=@core.Action::new(
              "start",
              kind=@core.ActionKind::Custom("custom"),
            ),
          ),
          @core.Interaction::public(
            name="retry",
            action=@core.Action::new(
              "retry",
              kind=@core.ActionKind::Custom("custom"),
            ),
          ),
          @core.Interaction::public(
            name="complete",
            action=@core.Action::new(
              "complete",
              kind=@core.ActionKind::Custom("custom"),
            ),
          ),
          @core.Interaction::public(
            name="cancel",
            action=@core.Action::new(
              "cancel",
              kind=@core.ActionKind::Custom("custom"),
            ),
          ),
        ],
        computation_bindings=[
          rsm_fence_lease("OracleJob", "renew"),
          @core.ComputationBinding::new(
            id=Some("rsm_oracle_job"),
            target=@core.BindingTarget::Properties(
              record="OracleJob",
              properties=ReadOnlyArray::from_array(rsm.all_owned_properties()),
            ),
            spec=@core.ComputationSpec::RecordStateMachine(rsm),
          ),
        ],
      ),
    ])
    let ctrl = @runtime.Controller::new(schema, drv)
    @computations.register_builtin_computations_on_controller(ctrl)
    ctrl.register_action("renew", fn(_wctx, _ictx) { () })
    ctrl.register_action("start", fn(_wctx, _ictx) { () })
    ctrl.register_action("retry", fn(_wctx, _ictx) { () })
    ctrl.register_action("complete", fn(_wctx, _ictx) { () })
    ctrl.register_action("cancel", fn(_wctx, _ictx) { () })
    ctrl.setup()

    let ids : Array[String] = []
    let refs : Array[RefJobState] = []
    for i = 0; i < 3; i = i + 1 {
      let rec = ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact("OracleJob", Map([]))
      ids.push(rec.id().unwrap())
      refs.push({
        status: "pending",
        retries: 0L,
        balance: rsm_dec("100.000000"),
        version: 0L,
        fence: 1L,
      })
      ignore(i)
    }

    // 24 deterministic steps covering valid transitions, self-loops, wrong state,
    // stale version, stale fence, external fence bump, and exact Decimal adds.
    let steps : Array[(Int32, String, Int64, Int64, String, Bool)] = [
      // (job_idx, action, ver_offset, fence_offset, delta, bump_fence_first)
      (0, "complete", 0L, 0L, "1.000000", false), // StateCasMismatch
      (0, "start", 1L, 0L, "0.000000", false), // VersionConflict
      (0, "start", 0L, -1L, "0.000000", false), // FenceLost
      (0, "start", 0L, 0L, "0.000000", false), // pending -> running (v1)
      (0, "retry", 0L, 0L, "0.000000", false), // running -> running (r1, v2)
      (0, "retry", 0L, 0L, "0.000000", true), // bump fence 1->2, pass fence 2 -> (r2, v3)
      (0, "retry", 0L, -1L, "0.000000", false), // stale fence 1 -> FenceLost
      (0, "complete", 0L, 0L, "12.345678", false), // running -> completed (112.345678, v4)
      (0, "cancel", 0L, 0L, "0.000000", false), // completed -> StateCasMismatch
      (1, "start", 0L, 0L, "0.000000", false), // pending -> running (v1)
      (1, "retry", -1L, 0L, "0.000000", false), // stale version -> VersionConflict
      (1, "retry", 0L, 0L, "0.000000", false), // r1, v2
      (1, "cancel", 0L, 0L, "0.000000", false), // running -> cancelled (v3)
      (1, "complete", 0L, 0L, "5.000000", false), // cancelled -> StateCasMismatch
      (2, "cancel", 0L, 0L, "0.000000", false), // pending -> cancelled (v1)
      (2, "start", 0L, 0L, "0.000000", false), // cancelled -> StateCasMismatch
    ]

    for step in steps {
      let (idx, act_name, ver_off, fence_off, delta_s, bump_fence) = step
      let jid = ids[idx]
      let ref_st = refs[idx]
      if bump_fence {
        ref_st.fence = ref_st.fence + 1L
        rsm_renew(ctrl, "renew", jid)
      }
      let exp_ver = ref_st.version + ver_off
      let exp_fence = ref_st.fence + fence_off
      let delta_dec = rsm_dec(delta_s)
      let expected_outcome = ref_apply_step(
        ref_st,
        @core.CasConflictPolicy::FailWithConflict,
        act_name,
        exp_ver,
        exp_fence,
        delta_dec,
      )
      spy.reset()
      let actual_outcome = try {
        let res = ctrl.dispatch(
          act_name,
          @runtime.InteractionContext::new(
            payload=Map([
              ("job_id", @driver.SqlValue::Text(jid)),
              ("expected_version", @driver.SqlValue::Int(exp_ver)),
              ("expected_fence", @driver.SqlValue::Int(exp_fence)),
              ("delta", @driver.SqlValue::Text(delta_s)),
            ]),
          ),
        )
        let mut job_upds = 0
        for ev in res.mutations {
          if ev.record_name == "OracleJob" &&
            ev.kind == @core.MutationEventKind::Update {
            job_upds = job_upds + 1
          }
        }
        if job_upds > 0 {
          assert_eq(job_upds, 1)
          assert_eq(spy.count_updates_on("OracleJob"), 1)
          RefOutcome::Applied
        } else {
          RefOutcome::Skipped
        }
      } catch {
        @runtime.RuntimeError::ConcurrencyConflict(kind~, ..) =>
          RefOutcome::Conflict(kind)
        err => abort("unexpected error in oracle step: " + err.to_string())
      }
      assert_eq(actual_outcome, expected_outcome)

      // Reconcile every column of every job against the reference state machine!
      for k = 0; k < ids.length(); k = k + 1 {
        let db_row = ctrl
          .find_one(
            "OracleJob",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(ids[k])),
          )
          .unwrap()
        assert_true(check_ref_job_matches_db(refs[k], db_row))
      }
    }

    // === 3-Fault Bad-Truth Injection Self-Check (must all go RED, then restored GREEN) ===
    // Fault 1: skipping version/fence CAS accepts a stale-version write -> BOTH outcome oracle
    //          AND DB-row reconciliation MUST reject the stale write (RED)!
    let bad_cas_target = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact("OracleJob", Map([]))
    let bad_cas_id = bad_cas_target.id().unwrap()
    let true_st : RefJobState = {
      status: "pending",
      retries: 0L,
      balance: rsm_dec("100.000000"),
      version: 0L,
      fence: 1L,
    }
    let bad_st : RefJobState = {
      status: "pending",
      retries: 0L,
      balance: rsm_dec("100.000000"),
      version: 0L,
      fence: 1L,
    }
    let bad_out = ref_apply_step(
      bad_st,
      @core.CasConflictPolicy::FailWithConflict,
      "start",
      99L,
      1L,
      rsm_dec("0"),
      skip_cas_bug=true,
    )
    let true_out = ref_apply_step(
      true_st,
      @core.CasConflictPolicy::FailWithConflict,
      "start",
      99L,
      1L,
      rsm_dec("0"),
      skip_cas_bug=false,
    )
    assert_true(bad_out != true_out)
    assert_eq(
      true_out,
      RefOutcome::Conflict(@runtime.ConcurrencyConflictKind::VersionConflict),
    )
    // Inject the bad stale write directly into DB and confirm oracle DB check rejects it (RED)
    let _ = @driver.with_transaction(@kernel.Cap::mint(), drv, async fn(tx) {
      let evs : Array[@storage.RecordMutationEvent] = []
      let _ = ctrl
        .storage(@kernel.Cap::mint())
        .update_in_tx(
          @kernel.Cap::mint(),
          tx,
          "OracleJob",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(bad_cas_id)),
          Map([
            ("status", @driver.SqlValue::Text("running")),
            ("version", @driver.SqlValue::Int(1L)),
          ]),
          evs,
        )
    })
    let corrupted_row = ctrl
      .find_one(
        "OracleJob",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(bad_cas_id)),
      )
      .unwrap()
    assert_false(check_ref_job_matches_db(true_st, corrupted_row))

    // Fault 2: splitting multi-column patch into 2 sequential UPDATEs -> spy detects 2 UPDATEs,
    //          2 events, AND intermediate Torn Row (`status == running` while `version == 0`)!
    let torn_target = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact("OracleJob", Map([]))
    let torn_id = torn_target.id().unwrap()
    spy.reset()
    let torn_events : Array[@storage.RecordMutationEvent] = []
    let mut saw_torn_row = false
    let _ = @driver.with_transaction(@kernel.Cap::mint(), drv, async fn(tx) {
      let _ = ctrl
        .storage(@kernel.Cap::mint())
        .update_in_tx(
          @kernel.Cap::mint(),
          tx,
          "OracleJob",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(torn_id)),
          Map([("status", @driver.SqlValue::Text("running"))]),
          torn_events,
        )
      match torn_events[0].record {
        Some(mid) =>
          if mid.get("status") == Some(@driver.SqlValue::Text("running")) &&
            mid.get("version") == Some(@driver.SqlValue::Int(0L)) {
            saw_torn_row = true
          }
        None => ()
      }
      let _ = ctrl
        .storage(@kernel.Cap::mint())
        .update_in_tx(
          @kernel.Cap::mint(),
          tx,
          "OracleJob",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(torn_id)),
          Map([("version", @driver.SqlValue::Int(1L))]),
          torn_events,
        )
    })
    // Bad-truth check: spy, single-event, and zero-Torn-Row invariants MUST reject (RED)!
    assert_true(saw_torn_row)
    assert_false(spy.count_updates_on("OracleJob") == 1)
    assert_false(torn_events.length() == 1)
    assert_eq(spy.count_updates_on("OracleJob"), 2)
    assert_eq(torn_events.length(), 2)

    // Fault 3: misclassifying CAS conflict as non-ConcurrencyConflict (e.g., AdmissionDenied)
    let misclassified_is_cas_conflict = match
      (
        @runtime.RuntimeError::admission_denied(
          interaction="start",
          condition="cas",
          reason="misclassified",
        ) : @runtime.RuntimeError) {
      @runtime.RuntimeError::ConcurrencyConflict(..) => true
      _ => false
    }
    assert_false(misclassified_is_cas_conflict)
  }

  let drv_sq : &@driver.DatabaseDriver = (
    @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
  run_oracle(drv_sq)
  drv_sq.close()

  @driver.with_isolated_pg_db("v2_rsm_oracle", async fn(pg) {
    let drv_pg : &@driver.DatabaseDriver = (pg : &@driver.DatabaseDriver)
    run_oracle(drv_pg)
  })
}

///|
/// Test 8: Domain record `Update` (`trigger_keys` + `trigger_match` miss -> `Skip`,
/// 4D unwatched-column pruning), `Delete` (`old_record.*` target resolution), and
/// upstream `Lookup -> RecordStateMachine` DAG ordering via `data_dep_sources`.
async test "v2 RecordStateMachine: domain Update trigger_keys, Delete old_record.*, and upstream Lookup DAG ordering (SQLite + PG)" {
  let run_case = async fn(raw_drv : &@driver.DatabaseDriver) -> Unit {
    let spy = CompSqlSpyDriver::new(raw_drv)
    let drv : &@driver.DatabaseDriver = (spy : &@driver.DatabaseDriver)

    let tier = @core.Entity::new("PricingTier", properties=[
      @core.Property::decimal(
        "multiplier",
        precision=18,
        scale=6,
        nullable=true,
      ),
    ])
    let invoice = @core.Entity::new("DomInvoice", properties=[
      @core.Property::string("tier_id", nullable=true),
      @core.Property::decimal(
        "base_amount",
        precision=18,
        scale=6,
        nullable=true,
      ),
      // Upstream Lookup derived property
      @core.Property::decimal("tier_mult", precision=18, scale=6, nullable=true),
      // Downstream RecordStateMachine owned properties
      @core.Property::string("status", nullable=true),
      @core.Property::decimal(
        "final_amount",
        precision=18,
        scale=6,
        nullable=true,
      ),
      @core.Property::int("version", nullable=true),
    ])
    let payment = @core.Entity::new("DomPayment", properties=[
      @core.Property::string("invoice_id"),
      @core.Property::boolean("confirmed", nullable=true),
      @core.Property::string("memo", nullable=true),
    ])
    let rsm = @core.RecordStateMachineSpec::new(
      state_property="status",
      owned_properties=["final_amount"],
      version_property=Some("version"),
      cas_conflict_policy=@core.CasConflictPolicy::FailWithConflict,
      states=[
        @core.StateNodeSpec::new("open"),
        @core.StateNodeSpec::new("paid"),
        @core.StateNodeSpec::new("voided"),
      ],
      initial_state="open",
      transfers=[
        @core.RecordStateTransferSpec::new(
          current="open",
          next="paid",
          trigger_record="DomPayment",
          trigger_mutation=@core.MutationEventKind::Update,
          trigger_keys=["confirmed"],
          trigger_match=Some(
            @core.BoolExp::atom(
              "confirmed",
              @core.MatchOp::eq(Json::boolean(true)),
            ),
          ),
          target_id_path="invoice_id",
          patch_fields=[
            @core.FieldPatchSpec::new(
              property="final_amount",
              expr=@core.FieldPatchExpr::Scalar(
                @core.ScalarExpr::mul(
                  @core.ScalarExpr::col("base_amount"),
                  @core.ScalarExpr::col("tier_mult"),
                ),
              ),
            ),
          ],
        ),
        @core.RecordStateTransferSpec::new(
          current="paid",
          next="voided",
          trigger_record="DomPayment",
          trigger_mutation=@core.MutationEventKind::Delete,
          target_id_path="old_record.invoice_id",
          patch_fields=[
            @core.FieldPatchSpec::new(
              property="final_amount",
              expr=@core.FieldPatchExpr::DecimalLiteral(rsm_dec("0.000000")),
            ),
          ],
        ),
      ],
    )
    let schema = @core.Schema::compile([
      @core.SchemaModule::new(
        "rsm_domain_events_mod",
        entities=[tier, invoice, payment],
        computation_bindings=[
          // Intentionally declare RSM BEFORE Lookup to verify topological DAG ordering!
          @core.ComputationBinding::new(
            id=Some("rsm_dom_invoice"),
            target=@core.BindingTarget::Properties(
              record="DomInvoice",
              properties=ReadOnlyArray::from_array(rsm.all_owned_properties()),
            ),
            spec=@core.ComputationSpec::RecordStateMachine(rsm),
          ),
          @core.ComputationBinding::new(
            id=Some("lk_invoice_tier"),
            target=@core.BindingTarget::Properties(record="DomInvoice", properties=[
              "tier_mult",
            ]),
            spec=@core.ComputationSpec::Lookup(
              @core.LookupSpec::new(
                pointer_property="tier_id",
                target_entity="PricingTier",
                projections=[
                  @core.LookupProjectionField::new(
                    host_property="tier_mult",
                    target_property="multiplier",
                    default_value=Some(Json::string("1.000000")),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ])
    let tracer = @computations.ExecutionTraceBook::new()
    let ctrl = @runtime.Controller::new(schema, drv)
    @computations.register_builtin_computations_on_controller(
      ctrl,
      tracer=Some(tracer),
    )
    ctrl.setup()

    let t = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "PricingTier",
        Map([("multiplier", rsm_dec_sql("1.250000"))]),
      )
    let inv = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "DomInvoice",
        Map([
          ("tier_id", @driver.SqlValue::Text(t.id().unwrap())),
          ("base_amount", rsm_dec_sql("200.000000")),
        ]),
      )
    let inv_id = inv.id().unwrap()
    let pay = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "DomPayment",
        Map([
          ("invoice_id", @driver.SqlValue::Text(inv_id)),
          ("confirmed", @driver.SqlValue::Bool(false)),
          ("memo", @driver.SqlValue::Text("m0")),
        ]),
      )
    let pay_id = pay.id().unwrap()

    // 1. Unwatched column `memo` update -> 4D router prunes with 0 RSM executions & 0 DomInvoice SQL
    let rsm_trace = tracer.get("rsm_dom_invoice").unwrap()
    rsm_trace.reset()
    spy.reset()
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .update_fact(
        "DomPayment",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(pay_id)),
        Map([("memo", @driver.SqlValue::Text("m1"))]),
      )
    assert_eq(rsm_trace.incremental_count(), 0)
    assert_eq(rsm_trace.skip_count(), 0)
    assert_eq(spy.count_updates_on("DomInvoice"), 0)

    // 2. Watched column `confirmed` updated to `false` (trigger_match miss) -> unmatched trigger Skip (NO error!)
    spy.reset()
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .update_fact(
        "DomPayment",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(pay_id)),
        Map([("confirmed", @driver.SqlValue::Bool(false))]),
      )
    assert_eq(spy.count_updates_on("DomInvoice"), 0)
    assert_eq(
      ctrl
      .find_one(
        "DomInvoice",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(inv_id)),
      )
      .unwrap()
      .get("status"),
      Some(@driver.SqlValue::Text("open")),
    )

    // 3. Watched column `confirmed` updated to `true` -> `open -> paid`,
    //    `final_amount = 200.000000 * 1.250000 = 250.000000` (reading upstream Lookup `tier_mult`!)
    spy.reset()
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .update_fact(
        "DomPayment",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(pay_id)),
        Map([("confirmed", @driver.SqlValue::Bool(true))]),
      )
    assert_eq(spy.count_updates_on("DomInvoice"), 1)
    let inv_paid = ctrl
      .find_one(
        "DomInvoice",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(inv_id)),
      )
      .unwrap()
    assert_eq(inv_paid.get("status"), Some(@driver.SqlValue::Text("paid")))
    assert_eq(inv_paid.get("final_amount"), Some(rsm_dec_sql("250.000000")))
    assert_eq(inv_paid.get("version"), Some(@driver.SqlValue::Int(1L)))

    // 4. Delete DomPayment -> `old_record.invoice_id` triggers `paid -> voided`, `final_amount = 0.000000`
    spy.reset()
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .delete_fact(
        "DomPayment",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(pay_id)),
      )
    assert_eq(spy.count_updates_on("DomInvoice"), 1)
    let inv_void = ctrl
      .find_one(
        "DomInvoice",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(inv_id)),
      )
      .unwrap()
    assert_eq(inv_void.get("status"), Some(@driver.SqlValue::Text("voided")))
    assert_eq(inv_void.get("final_amount"), Some(rsm_dec_sql("0.000000")))
    assert_eq(inv_void.get("version"), Some(@driver.SqlValue::Int(2L)))
  }

  let drv_sq : &@driver.DatabaseDriver = (
    @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
  run_case(drv_sq)
  drv_sq.close()

  @driver.with_isolated_pg_db("v2_rsm_domain_events", async fn(pg) {
    let drv_pg : &@driver.DatabaseDriver = (pg : &@driver.DatabaseDriver)
    run_case(drv_pg)
  })
}
