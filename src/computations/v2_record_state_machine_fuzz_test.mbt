///|
/// Axiom v2 RecordStateMachine Generative Fuzz Suite & Bad-Truth Self-Check:
///
/// Runs deterministic `mulberry32(seed)` sequences (`40..50` steps per seed; default CI
/// `40` seeds, expandable via `AXIOM_FUZZ_SEEDS=150` to `150` seeds) interleaving:
/// - Legal and illegal multi-state transitions (`draft <-> pending -> approved -> settled`,
///   `pending -> rejected -> draft`, `draft -> draft` self-loop)
/// - Multi-column declarative `FieldPatchExpr` (`Literal`, `DecimalLiteral`, `Null`,
///   `NowMs`, `EventPath`, `HostField`, `IncrementInt`, `AddDecimal`, `Scalar` with
///   arithmetic/Coalesce/Abs/Compare) + `compute_patch_name` callback
/// - High-precision `Decimal(18, 4)` arithmetic with zero `Double` truncation
/// - Correct and stale `expected_version` & `expected_fence` (a second machine
///   on the row advances `fence`)
/// - Both `CasConflictPolicy::FailWithConflict` (`FuzzOrderStrict`) and
///   `CasConflictPolicy::IgnoreStale` (`FuzzOrderLenient`)
/// - Multi-target batch transitions via `compute_target_name`
/// - Downstream `Keyed GroupBy Summation` observing `FuzzOrderStrict.balance`
///
/// Asserts on EVERY single step:
/// 1. Strictly 1 consolidated `Update` `RecordMutationEvent` per transitioned host and
///    zero Torn Rows observed by hooks/downstream computations
/// 2. 100% field-by-field parity against an independent reference state machine model
///    (with `fence` never written by the machine that compares it)
/// 3. Exact `RuntimeError::ConcurrencyConflict(StateCasMismatch | VersionConflict | FenceLost)`
///    classification and clean rollback on conflict
///
/// Includes a 3-fault bad-truth injection self-check (missed version/fence check,
/// split Torn-Row updates, misclassified `AdmissionDenied` conflict).

///|
priv enum V2RsmFuzzFault {
  NoFault
  CorruptMissVersionOrFenceCheck
  CorruptSplitTornRowUpdate
  CorruptMisclassifyAsAdmissionDenied
}

///|
priv enum V2RsmExpectedOutcome {
  ExpectApplied
  ExpectSkipped
  ExpectConflict(@runtime.ConcurrencyConflictKind)
}

///|
priv enum V2RsmActualOutcome {
  ActualOk
  ActualConflict(@runtime.ConcurrencyConflictKind)
  ActualAdmissionDenied
  ActualOtherError(String)
}

///|
priv struct V2RsmRefOrder {
  mut status : String
  mut balance : @core.DecimalValue
  mut computed_fee : @core.DecimalValue
  mut step_count : Int64
  mut note : String?
  mut approved_by : String?
  mut flag_high : Bool
  mut last_ts : Int64?
  mut version : Int64
  mut fence : Int64
  tenant : String
}

///|
priv struct V2RsmFuzzEventSpy {
  mut last_events : Array[@storage.RecordMutationEvent]
}

///|
fn V2RsmFuzzEventSpy::new() -> V2RsmFuzzEventSpy {
  { last_events: [], }
}

///|
fn V2RsmFuzzEventSpy::clear(self : V2RsmFuzzEventSpy) -> Unit {
  self.last_events = []
}

///|
impl @runtime.RuntimeHook for V2RsmFuzzEventSpy with fn on_setup(
  _self,
  _storage,
  _driver,
) {
  ()
}

///|
impl @runtime.RuntimeHook for V2RsmFuzzEventSpy with fn before_commit(
  _self,
  _tx,
  _events,
) {
  ()
}

///|
impl @runtime.RuntimeHook for V2RsmFuzzEventSpy with fn after_commit(
  self,
  _op,
  events,
) {
  let copy : Array[@storage.RecordMutationEvent] = []
  for ev in events {
    copy.push(ev)
  }
  self.last_events = copy
}

///|
impl @runtime.RuntimeHook for V2RsmFuzzEventSpy with fn on_async_scheduled(
  _self,
  _ctx,
  _computation_id,
  _target,
  _host_id,
  _payload,
) {
  ()
}

///|
impl @runtime.RuntimeHook for V2RsmFuzzEventSpy with fn keeps_timers(_self) {
  true
}

///|
impl @runtime.RuntimeHook for V2RsmFuzzEventSpy with fn on_schedule_timer(
  _self,
  _tx,
  _ctx,
  _request,
) {
  ()
}

///|
priv struct V2RsmFuzzClock {
  mut current_ms : Int64
}

///|
impl @runtime.Clock for V2RsmFuzzClock with fn now_ms(self) {
  self.current_ms
}

///|
fn rsm_fuzz_dec(s : String) -> @core.DecimalValue {
  @core.DecimalValue::from_string(s) catch {
    _ => abort("invalid decimal in rsm fuzz: " + s)
  }
}

///|
fn rsm_fuzz_eq(k : String, v : String) -> @core.BoolExp {
  @core.BoolExp::atom(k, @core.MatchOp::eq(Json::string(v)))
}

///|
fn rsm_conflict_kind_str(k : @runtime.ConcurrencyConflictKind) -> String {
  match k {
    @runtime.ConcurrencyConflictKind::StateCasMismatch => "StateCasMismatch"
    @runtime.ConcurrencyConflictKind::VersionConflict => "VersionConflict"
    @runtime.ConcurrencyConflictKind::FenceLost => "FenceLost"
  }
}

///|
fn build_v2_rsm_spec(
  prefix : String,
  policy : @core.CasConflictPolicy,
) -> @core.RecordStateMachineSpec {
  let states = [
    @core.StateNodeSpec::new("draft"),
    @core.StateNodeSpec::new("pending"),
    @core.StateNodeSpec::new("approved"),
    @core.StateNodeSpec::new("rejected"),
    @core.StateNodeSpec::new("settled"),
  ]
  let transfers : Array[@core.RecordStateTransferSpec] = [
    // draft -> pending (submit)
    @core.RecordStateTransferSpec::new(
      current="draft",
      next="pending",
      trigger_record=@core.interaction_event_entity_name,
      target_id_path="payload.order_id",
      trigger_match=Some(rsm_fuzz_eq("interaction_name", prefix + "_submit")),
      patch_fields=[
        @core.FieldPatchSpec::new(
          property="balance",
          expr=@core.FieldPatchExpr::AddDecimal(
            field="balance",
            delta_expr=@core.FieldPatchExpr::EventPath("payload.delta"),
          ),
        ),
        @core.FieldPatchSpec::new(
          property="computed_fee",
          expr=@core.FieldPatchExpr::Scalar(
            @core.ScalarExpr::Binary(
              op=@core.ScalarBinaryOp::Add,
              lhs=@core.ScalarExpr::Abs(
                @core.ScalarExpr::Coalesce([
                  @core.ScalarExpr::Column("balance"),
                  @core.ScalarExpr::DecimalLit(rsm_fuzz_dec("0.0000")),
                ]),
              ),
              rhs=@core.ScalarExpr::DecimalLit(rsm_fuzz_dec("1.2500")),
            ),
          ),
        ),
        @core.FieldPatchSpec::new(
          property="step_count",
          expr=@core.FieldPatchExpr::IncrementInt(field="step_count", delta=1L),
        ),
        @core.FieldPatchSpec::new(
          property="note",
          expr=@core.FieldPatchExpr::EventPath("payload.note"),
        ),
        @core.FieldPatchSpec::new(
          property="last_ts",
          expr=@core.FieldPatchExpr::NowMs,
        ),
      ],
    ),
    // draft -> draft (self-loop with compute_patch_name callback)
    @core.RecordStateTransferSpec::new(
      current="draft",
      next="draft",
      trigger_record=@core.interaction_event_entity_name,
      target_id_path="payload.order_id",
      trigger_match=Some(rsm_fuzz_eq("interaction_name", prefix + "_edit")),
      patch_fields=[
        @core.FieldPatchSpec::new(
          property="balance",
          expr=@core.FieldPatchExpr::AddDecimal(
            field="balance",
            delta_expr=@core.FieldPatchExpr::EventPath("payload.delta"),
          ),
        ),
        @core.FieldPatchSpec::new(
          property="step_count",
          expr=@core.FieldPatchExpr::IncrementInt(field="step_count", delta=1L),
        ),
      ],
      compute_patch_name=Some("rsm_fuzz_edit_patch"),
    ),
    // pending -> approved
    @core.RecordStateTransferSpec::new(
      current="pending",
      next="approved",
      trigger_record=@core.interaction_event_entity_name,
      target_id_path="payload.order_id",
      trigger_match=Some(rsm_fuzz_eq("interaction_name", prefix + "_approve")),
      patch_fields=[
        @core.FieldPatchSpec::new(
          property="approved_by",
          expr=@core.FieldPatchExpr::EventPath("payload.approver"),
        ),
        @core.FieldPatchSpec::new(
          property="flag_high",
          expr=@core.FieldPatchExpr::Scalar(
            @core.ScalarExpr::Compare(
              op=@core.ScalarCompareOp::Gte,
              lhs=@core.ScalarExpr::Coalesce([
                @core.ScalarExpr::Column("balance"),
                @core.ScalarExpr::DecimalLit(rsm_fuzz_dec("0.0000")),
              ]),
              rhs=@core.ScalarExpr::DecimalLit(rsm_fuzz_dec("100.0000")),
            ),
          ),
        ),
        @core.FieldPatchSpec::new(
          property="step_count",
          expr=@core.FieldPatchExpr::IncrementInt(field="step_count", delta=2L),
        ),
        @core.FieldPatchSpec::new(
          property="last_ts",
          expr=@core.FieldPatchExpr::NowMs,
        ),
      ],
    ),
    // pending -> approved (multi-target batch transition!)
    @core.RecordStateTransferSpec::new(
      current="pending",
      next="approved",
      trigger_record=@core.interaction_event_entity_name,
      target_id_path="payload.target_ids_csv",
      compute_target_name=Some("rsm_fuzz_batch_targets"),
      trigger_match=Some(
        rsm_fuzz_eq("interaction_name", prefix + "_batch_approve"),
      ),
      patch_fields=[
        @core.FieldPatchSpec::new(
          property="approved_by",
          expr=@core.FieldPatchExpr::literal(Json::string("batch_bot")),
        ),
        @core.FieldPatchSpec::new(
          property="step_count",
          expr=@core.FieldPatchExpr::IncrementInt(field="step_count", delta=1L),
        ),
        @core.FieldPatchSpec::new(
          property="last_ts",
          expr=@core.FieldPatchExpr::NowMs,
        ),
      ],
    ),
    // pending -> rejected
    @core.RecordStateTransferSpec::new(
      current="pending",
      next="rejected",
      trigger_record=@core.interaction_event_entity_name,
      target_id_path="payload.order_id",
      trigger_match=Some(rsm_fuzz_eq("interaction_name", prefix + "_reject")),
      patch_fields=[
        @core.FieldPatchSpec::new(
          property="note",
          expr=@core.FieldPatchExpr::literal(Json::string("rejected_by_rule")),
        ),
        @core.FieldPatchSpec::new(
          property="approved_by",
          expr=@core.FieldPatchExpr::Null,
        ),
        @core.FieldPatchSpec::new(
          property="flag_high",
          expr=@core.FieldPatchExpr::literal(Json::boolean(false)),
        ),
        @core.FieldPatchSpec::new(
          property="step_count",
          expr=@core.FieldPatchExpr::IncrementInt(field="step_count", delta=1L),
        ),
      ],
    ),
    // approved -> settled
    @core.RecordStateTransferSpec::new(
      current="approved",
      next="settled",
      trigger_record=@core.interaction_event_entity_name,
      target_id_path="payload.order_id",
      trigger_match=Some(rsm_fuzz_eq("interaction_name", prefix + "_settle")),
      patch_fields=[
        @core.FieldPatchSpec::new(
          property="balance",
          expr=@core.FieldPatchExpr::DecimalLiteral(rsm_fuzz_dec("0.0000")),
        ),
        @core.FieldPatchSpec::new(
          property="note",
          expr=@core.FieldPatchExpr::HostField("approved_by"),
        ),
        @core.FieldPatchSpec::new(
          property="step_count",
          expr=@core.FieldPatchExpr::IncrementInt(field="step_count", delta=1L),
        ),
        @core.FieldPatchSpec::new(
          property="last_ts",
          expr=@core.FieldPatchExpr::NowMs,
        ),
      ],
    ),
    // rejected -> draft (reopen)
    @core.RecordStateTransferSpec::new(
      current="rejected",
      next="draft",
      trigger_record=@core.interaction_event_entity_name,
      target_id_path="payload.order_id",
      trigger_match=Some(rsm_fuzz_eq("interaction_name", prefix + "_reopen")),
      patch_fields=[
        @core.FieldPatchSpec::new(
          property="note",
          expr=@core.FieldPatchExpr::literal(Json::string("reopened")),
        ),
        @core.FieldPatchSpec::new(
          property="step_count",
          expr=@core.FieldPatchExpr::IncrementInt(field="step_count", delta=1L),
        ),
      ],
    ),
  ]

  @core.RecordStateMachineSpec::new(
    state_property="status",
    owned_properties=[
      "balance", "computed_fee", "step_count", "note", "approved_by", "flag_high",
      "last_ts",
    ],
    version_property=Some("version"),
    expected_version_path=Some("payload.expected_version"),
    fence_property=Some("fence"),
    expected_fence_path=Some("payload.expected_fence"),
    cas_conflict_policy=policy,
    states~,
    initial_state="draft",
    transfers~,
  )
}

///|
fn build_v2_rsm_fuzz_schema() -> @core.Schema raise Error {
  let make_order_entity = fn(name : String) -> @core.Entity {
    @core.Entity::new(name, properties=[
      @core.Property::string("tenant"),
      @core.Property::string("status", nullable=true),
      @core.Property::decimal(
        "balance",
        precision=18,
        scale=4,
        nullable=true,
        default_value=Some(
          @core.DefaultValueSpec::literal(Json::string("50.0000")),
        ),
      ),
      @core.Property::decimal(
        "computed_fee",
        precision=18,
        scale=4,
        nullable=true,
        default_value=Some(
          @core.DefaultValueSpec::literal(Json::string("0.0000")),
        ),
      ),
      @core.Property::int(
        "step_count",
        nullable=true,
        default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
      ),
      @core.Property::string("note", nullable=true),
      @core.Property::string("approved_by", nullable=true),
      @core.Property::boolean(
        "flag_high",
        nullable=true,
        default_value=Some(
          @core.DefaultValueSpec::literal(Json::boolean(false)),
        ),
      ),
      @core.Property::int("last_ts", nullable=true),
      @core.Property::int("version", nullable=true),
      rsm_fence("fence", 1.0),
      @core.Property::string("lease", nullable=true),
    ])
  }

  let strict_order = make_order_entity("FuzzOrderStrict")
  let lenient_order = make_order_entity("FuzzOrderLenient")
  let tenant_summary = @core.Entity::new("FuzzTenantSummary", properties=[
    @core.Property::string("tenant"),
    @core.Property::decimal(
      "strict_balance_sum",
      precision=18,
      scale=4,
      nullable=true,
    ),
  ])

  let strict_spec = build_v2_rsm_spec(
    "strict",
    @core.CasConflictPolicy::FailWithConflict,
  )
  let lenient_spec = build_v2_rsm_spec(
    "lenient",
    @core.CasConflictPolicy::IgnoreStale,
  )

  let interactions : Array[@core.Interaction] = []
  for
    name in [
      "strict_submit", "strict_edit", "strict_approve", "strict_batch_approve", "strict_reject",
      "strict_settle", "strict_reopen", "lenient_submit", "lenient_edit", "lenient_approve",
      "lenient_batch_approve", "lenient_reject", "lenient_settle", "lenient_reopen",
      "strict_renew", "lenient_renew", "noop_ping",
    ] {
    interactions.push(
      @core.Interaction::public(
        name~,
        action=@core.Action::new(name, kind=@core.ActionKind::Custom("custom")),
      ),
    )
  }

  let base_mod = @core.SchemaModule::new(
    "v2_rsm_fuzz_base",
    entities=[strict_order, lenient_order, tenant_summary],
    interactions~,
  )
  let rules_mod = @core.SchemaModule::new("v2_rsm_fuzz_rules", computation_bindings=[
    rsm_fence_lease("FuzzOrderStrict", "strict_renew"),
    rsm_fence_lease("FuzzOrderLenient", "lenient_renew"),
    @core.ComputationBinding::new(
      id=Some("rsm_strict_order"),
      target=@core.BindingTarget::Properties(
        record="FuzzOrderStrict",
        properties=ReadOnlyArray::from_array(strict_spec.all_owned_properties()),
      ),
      spec=@core.ComputationSpec::RecordStateMachine(strict_spec),
    ),
    @core.ComputationBinding::new(
      id=Some("rsm_lenient_order"),
      target=@core.BindingTarget::Properties(
        record="FuzzOrderLenient",
        properties=ReadOnlyArray::from_array(
          lenient_spec.all_owned_properties(),
        ),
      ),
      spec=@core.ComputationSpec::RecordStateMachine(lenient_spec),
    ),
    // Downstream observer aggregating strict order balances (verifies atomic propagation!)
    @core.ComputationBinding::new(
      id=Some("rsm_tenant_strict_balance_sum"),
      target=@core.BindingTarget::Property(
        record="FuzzTenantSummary",
        property="strict_balance_sum",
      ),
      join_key=Some(
        @core.JoinKeySpec::equi_join([
          @core.KeyEquiJoinPair::new(
            host_property="tenant",
            source_property="tenant",
          ),
        ]),
      ),
      spec=@core.ComputationSpec::Summation(
        @core.SummationSpec::new(
          record_name="FuzzOrderStrict",
          value_field="balance",
        ),
      ),
    ),
  ])

  @core.Schema::compile([base_mod, rules_mod])
}

///|
fn build_v2_rsm_fuzz_callbacks() -> @computations.ComputationCallbacks {
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_record_state_patch("rsm_fuzz_edit_patch", fn(
    _ctx,
    host,
    _event,
  ) {
    let prev_steps = match host.get("step_count") {
      Some(@driver.SqlValue::Int(i)) => i
      _ => 0L
    }
    Map([
      (
        "note",
        @driver.SqlValue::Text("edited_at_" + (prev_steps + 1L).to_string()),
      ),
    ])
  })
  cbs.register_state_target("rsm_fuzz_batch_targets", fn(_ctx, event) {
    let rec = match event.record {
      Some(r) => r
      None => return []
    }
    match rec.get("payload_json") {
      Some(@driver.SqlValue::Text(raw)) => {
        let j = @json.parse(raw) catch { _ => return [] }
        match j {
          Json::Object(obj) =>
            match obj.get("target_ids_csv") {
              Some(Json::String(csv)) => {
                let ids : Array[String] = []
                for part in csv.split(",") {
                  let s = part.trim().to_owned()
                  if s.length() > 0 {
                    ids.push(s)
                  }
                }
                ids
              }
              _ => []
            }
          _ => []
        }
      }
      _ => []
    }
  })
  cbs
}

///|
fn rsm_abs_dec(d : @core.DecimalValue) -> @core.DecimalValue {
  let z = rsm_fuzz_dec("0.0000")
  if d.compare(z) < 0 {
    d.neg()
  } else {
    d
  }
}

///|
/// Pure-MoonBit independent reference state machine step function.
/// Evaluates guards (`state`, `version`, `fence`), updates `ref_order` on match,
/// and returns the exact expected outcome (`ExpectApplied`, `ExpectSkipped`, or
/// `ExpectConflict(kind)`).
fn ref_rsm_apply_single(
  ref_order : V2RsmRefOrder,
  action_kind : String,
  is_strict : Bool,
  exp_ver : Int64?,
  exp_fence : Int64?,
  delta_str : String,
  note_str : String,
  approver_str : String,
  now_ms : Int64,
) -> V2RsmExpectedOutcome {
  let req_state = match action_kind {
    "submit" | "edit" => "draft"
    "approve" | "batch_approve" | "reject" => "pending"
    "settle" => "approved"
    "reopen" => "rejected"
    _ => return V2RsmExpectedOutcome::ExpectSkipped
  }

  if ref_order.status != req_state {
    return if is_strict {
      V2RsmExpectedOutcome::ExpectConflict(
        @runtime.ConcurrencyConflictKind::StateCasMismatch,
      )
    } else {
      V2RsmExpectedOutcome::ExpectSkipped
    }
  }
  match exp_ver {
    None =>
      return if is_strict {
        V2RsmExpectedOutcome::ExpectConflict(
          @runtime.ConcurrencyConflictKind::VersionConflict,
        )
      } else {
        V2RsmExpectedOutcome::ExpectSkipped
      }
    Some(ev) if ev != ref_order.version =>
      return if is_strict {
        V2RsmExpectedOutcome::ExpectConflict(
          @runtime.ConcurrencyConflictKind::VersionConflict,
        )
      } else {
        V2RsmExpectedOutcome::ExpectSkipped
      }
    Some(_) => ()
  }
  match exp_fence {
    None =>
      return if is_strict {
        V2RsmExpectedOutcome::ExpectConflict(
          @runtime.ConcurrencyConflictKind::FenceLost,
        )
      } else {
        V2RsmExpectedOutcome::ExpectSkipped
      }
    Some(ef) if ef != ref_order.fence =>
      return if is_strict {
        V2RsmExpectedOutcome::ExpectConflict(
          @runtime.ConcurrencyConflictKind::FenceLost,
        )
      } else {
        V2RsmExpectedOutcome::ExpectSkipped
      }
    Some(_) => ()
  }

  // Transition applies atomically!
  match action_kind {
    "submit" => {
      let old_bal = ref_order.balance
      let new_bal = old_bal.add(rsm_fuzz_dec(delta_str))
      // Note: ScalarExpr evaluates Column("balance") against pre-patch host record!
      let new_fee = rsm_abs_dec(old_bal).add(rsm_fuzz_dec("1.2500"))
      ref_order.status = "pending"
      ref_order.balance = new_bal
      ref_order.computed_fee = new_fee
      ref_order.step_count = ref_order.step_count + 1L
      ref_order.note = Some(note_str)
      ref_order.last_ts = Some(now_ms)
      ref_order.version = ref_order.version + 1L
    }
    "edit" => {
      let new_bal = ref_order.balance.add(rsm_fuzz_dec(delta_str))
      let next_steps = ref_order.step_count + 1L
      ref_order.status = "draft"
      ref_order.balance = new_bal
      ref_order.step_count = next_steps
      ref_order.note = Some("edited_at_" + next_steps.to_string())
      ref_order.version = ref_order.version + 1L
    }
    "approve" => {
      let is_high = ref_order.balance.compare(rsm_fuzz_dec("100.0000")) >= 0
      ref_order.status = "approved"
      ref_order.approved_by = Some(approver_str)
      ref_order.flag_high = is_high
      ref_order.step_count = ref_order.step_count + 2L
      ref_order.last_ts = Some(now_ms)
      ref_order.version = ref_order.version + 1L
    }
    "batch_approve" => {
      ref_order.status = "approved"
      ref_order.approved_by = Some("batch_bot")
      ref_order.step_count = ref_order.step_count + 1L
      ref_order.last_ts = Some(now_ms)
      ref_order.version = ref_order.version + 1L
    }
    "reject" => {
      ref_order.status = "rejected"
      ref_order.note = Some("rejected_by_rule")
      ref_order.approved_by = None
      ref_order.flag_high = false
      ref_order.step_count = ref_order.step_count + 1L
      ref_order.version = ref_order.version + 1L
    }
    "settle" => {
      let prev_approver = ref_order.approved_by
      ref_order.status = "settled"
      ref_order.balance = rsm_fuzz_dec("0.0000")
      ref_order.note = prev_approver
      ref_order.step_count = ref_order.step_count + 1L
      ref_order.last_ts = Some(now_ms)
      ref_order.version = ref_order.version + 1L
    }
    "reopen" => {
      ref_order.status = "draft"
      ref_order.note = Some("reopened")
      ref_order.step_count = ref_order.step_count + 1L
      ref_order.version = ref_order.version + 1L
    }
    _ => ()
  }
  V2RsmExpectedOutcome::ExpectApplied
}

///|
fn clone_ref_order(o : V2RsmRefOrder) -> V2RsmRefOrder {
  {
    status: o.status,
    balance: o.balance,
    computed_fee: o.computed_fee,
    step_count: o.step_count,
    note: o.note,
    approved_by: o.approved_by,
    flag_high: o.flag_high,
    last_ts: o.last_ts,
    version: o.version,
    fence: o.fence,
    tenant: o.tenant,
  }
}

///|
fn assert_rsm_outcome_and_events(
  expected_outcome : V2RsmExpectedOutcome,
  actual_outcome : V2RsmActualOutcome,
  entity_name : String,
  expected_applied_ids : Map[String, V2RsmRefOrder],
  committed_events : Array[@storage.RecordMutationEvent],
  ctx : String,
) -> Unit raise Error {
  // 1. Verify outcome & exact ConcurrencyConflictKind classification
  match (expected_outcome, actual_outcome) {
    (V2RsmExpectedOutcome::ExpectApplied, V2RsmActualOutcome::ActualOk) => ()
    (V2RsmExpectedOutcome::ExpectSkipped, V2RsmActualOutcome::ActualOk) => ()
    (
      V2RsmExpectedOutcome::ExpectConflict(ek),
      V2RsmActualOutcome::ActualConflict(ak),
    ) =>
      if ek != ak {
        fail(
          ctx +
          " ConcurrencyConflict kind mismatch: actual=" +
          rsm_conflict_kind_str(ak) +
          " expected=" +
          rsm_conflict_kind_str(ek),
        )
      }
    (
      V2RsmExpectedOutcome::ExpectConflict(ek),
      V2RsmActualOutcome::ActualAdmissionDenied,
    ) =>
      fail(
        ctx +
        " conflict misclassified as AdmissionDenied instead of ConcurrencyConflict(" +
        rsm_conflict_kind_str(ek) +
        ")",
      )
    (V2RsmExpectedOutcome::ExpectConflict(ek), V2RsmActualOutcome::ActualOk) =>
      fail(
        ctx +
        " expected ConcurrencyConflict(" +
        rsm_conflict_kind_str(ek) +
        ") but dispatch succeeded!",
      )
    (_, V2RsmActualOutcome::ActualOtherError(msg)) =>
      fail(ctx + " unexpected runtime error: " + msg)
    (exp, act) =>
      fail(
        ctx +
        " outcome mismatch: expected=" +
        (match exp {
          ExpectApplied => "Applied"
          ExpectSkipped => "Skipped"
          ExpectConflict(k) => "Conflict(" + rsm_conflict_kind_str(k) + ")"
        }) +
        " actual=" +
        (match act {
          ActualOk => "Ok"
          ActualConflict(k) => "Conflict(" + rsm_conflict_kind_str(k) + ")"
          ActualAdmissionDenied => "AdmissionDenied"
          ActualOtherError(m) => "Other(" + m + ")"
        }),
      )
  }

  // 2. Verify strictly 1 consolidated Update event per applied host & zero Torn Rows
  let updates_by_host : Map[String, Array[@storage.RecordMutationEvent]] = Map([])
  for ev in committed_events {
    if ev.record_name == entity_name &&
      ev.kind == @core.MutationEventKind::Update {
      let arr = match updates_by_host.get(ev.record_id) {
        Some(a) => a
        None => {
          let a : Array[@storage.RecordMutationEvent] = []
          updates_by_host.set(ev.record_id, a)
          a
        }
      }
      arr.push(ev)
    }
  }

  match expected_outcome {
    V2RsmExpectedOutcome::ExpectApplied =>
      for hid, ref_o in expected_applied_ids {
        let evs = match updates_by_host.get(hid) {
          Some(a) => a
          None => []
        }
        if evs.length() != 1 {
          fail(
            ctx +
            " expected strictly 1 consolidated Update event for " +
            entity_name +
            " id=" +
            hid +
            ", got " +
            evs.length().to_string(),
          )
        }
        // Assert zero Torn Row in the emitted event record itself!
        match evs[0].record {
          Some(rec) =>
            assert_rsm_record_matches_ref(
              rec,
              ref_o,
              entity_name,
              hid,
              ctx + " [event-record]",
            )
          None =>
            fail(
              ctx +
              " Update event for " +
              entity_name +
              " id=" +
              hid +
              " had record=None",
            )
        }
      }
    V2RsmExpectedOutcome::ExpectSkipped
    | V2RsmExpectedOutcome::ExpectConflict(_) =>
      if updates_by_host.length() > 0 {
        fail(
          ctx +
          " expected 0 Update events on skip/conflict for " +
          entity_name +
          ", got " +
          updates_by_host.length().to_string(),
        )
      }
  }
}

///|
fn assert_rsm_record_matches_ref(
  rec : @storage.Record,
  ref_o : V2RsmRefOrder,
  entity_name : String,
  rid : String,
  ctx : String,
) -> Unit raise Error {
  let checks : Array[(String, @driver.SqlValue?, @driver.SqlValue?)] = [
    ("status", rec.get("status"), Some(@driver.SqlValue::Text(ref_o.status))),
    (
      "balance",
      rec.get("balance"),
      Some(@driver.SqlValue::Decimal(ref_o.balance)),
    ),
    (
      "computed_fee",
      rec.get("computed_fee"),
      Some(@driver.SqlValue::Decimal(ref_o.computed_fee)),
    ),
    (
      "step_count",
      rec.get("step_count"),
      Some(@driver.SqlValue::Int(ref_o.step_count)),
    ),
    (
      "note",
      rec.get("note"),
      match ref_o.note {
        Some(s) => Some(@driver.SqlValue::Text(s))
        None => Some(@driver.SqlValue::Null)
      },
    ),
    (
      "approved_by",
      rec.get("approved_by"),
      match ref_o.approved_by {
        Some(s) => Some(@driver.SqlValue::Text(s))
        None => Some(@driver.SqlValue::Null)
      },
    ),
    (
      "flag_high",
      rec.get("flag_high"),
      Some(@driver.SqlValue::Bool(ref_o.flag_high)),
    ),
    (
      "last_ts",
      rec.get("last_ts"),
      match ref_o.last_ts {
        Some(ts) => Some(@driver.SqlValue::Int(ts))
        None => Some(@driver.SqlValue::Null)
      },
    ),
    ("version", rec.get("version"), Some(@driver.SqlValue::Int(ref_o.version))),
    ("fence", rec.get("fence"), Some(@driver.SqlValue::Int(ref_o.fence))),
  ]
  for ch in checks {
    let (col, act, exp) = ch
    if !comp_fuzz_sql_eq(act, exp) {
      fail(
        ctx +
        " " +
        entity_name +
        "." +
        col +
        " mismatch on id=" +
        rid +
        ": actual=" +
        comp_fuzz_sql_fmt(act) +
        " expected=" +
        comp_fuzz_sql_fmt(exp),
      )
    }
  }
}

///|
async fn run_v2_rsm_fuzz_seed(
  backend_label : String,
  seed : Int32,
  drv : &@driver.DatabaseDriver,
  fault : V2RsmFuzzFault,
) -> (Int32, Int32, Int32, Int32, Int32) raise Error {
  let rng = CompFuzzRng::new(seed)
  let schema = build_v2_rsm_fuzz_schema()
  let callbacks = build_v2_rsm_fuzz_callbacks()
  let spy = V2RsmFuzzEventSpy::new()
  let clock : V2RsmFuzzClock = { current_ms: 1700000000000L, }

  let ctrl = @runtime.Controller::new(
    schema,
    drv,
    clock=(clock : &@runtime.Clock),
  )
  @computations.register_builtin_computations_on_controller(
    ctrl,
    callbacks=Some(callbacks),
  )
  ctrl.register_hook((spy : &@runtime.RuntimeHook))
  for
    name in [
      "strict_submit", "strict_edit", "strict_approve", "strict_batch_approve", "strict_reject",
      "strict_settle", "strict_reopen", "lenient_submit", "lenient_edit", "lenient_approve",
      "lenient_batch_approve", "lenient_reject", "lenient_settle", "lenient_reopen",
      "strict_renew", "lenient_renew", "noop_ping",
    ] {
    ctrl.register_action(name, fn(_wctx, _ictx) { () })
  }
  ctrl.setup()

  // Seed 2 tenants
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "FuzzTenantSummary",
      Map([("tenant", @driver.SqlValue::Text("T1"))]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "FuzzTenantSummary",
      Map([("tenant", @driver.SqlValue::Text("T2"))]),
    )

  // Seed 3 strict orders & 2 lenient orders (passing ONLY non-derived fact columns!)
  let strict_ids : Array[String] = []
  let strict_refs : Map[String, V2RsmRefOrder] = Map([])
  for i = 0; i < 3; i = i + 1 {
    let t = if i % 2 == 0 { "T1" } else { "T2" }
    let init_bal = rsm_fuzz_dec("50.0000")
    let rec = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "FuzzOrderStrict",
        Map([("tenant", @driver.SqlValue::Text(t))]),
      )
    let id = rec.id().unwrap()
    strict_ids.push(id)
    strict_refs.set(id, {
      status: "draft",
      balance: init_bal,
      computed_fee: rsm_fuzz_dec("0.0000"),
      step_count: 0L,
      note: None,
      approved_by: None,
      flag_high: false,
      last_ts: None,
      version: 0L,
      fence: 1L,
      tenant: t,
    })
  }

  let lenient_ids : Array[String] = []
  let lenient_refs : Map[String, V2RsmRefOrder] = Map([])
  for i = 0; i < 2; i = i + 1 {
    let t = if i == 0 { "T1" } else { "T2" }
    let init_bal = rsm_fuzz_dec("50.0000")
    let rec = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "FuzzOrderLenient",
        Map([("tenant", @driver.SqlValue::Text(t))]),
      )
    let id = rec.id().unwrap()
    lenient_ids.push(id)
    lenient_refs.set(id, {
      status: "draft",
      balance: init_bal,
      computed_fee: rsm_fuzz_dec("0.0000"),
      step_count: 0L,
      note: None,
      approved_by: None,
      flag_high: false,
      last_ts: None,
      version: 0L,
      fence: 1L,
      tenant: t,
    })
  }

  let ops_count = 40 + rng.next_int(11) // 40..50 steps
  let op_log : Array[String] = []
  let mut applied_count = 0
  let mut state_cas_count = 0
  let mut ver_conflict_count = 0
  let mut fence_lost_count = 0
  let mut executed = 0

  let make_ctx = fn(step : Int32, op_desc : String) -> String {
    "[" +
    backend_label +
    " seed=" +
    seed.to_string() +
    " step=" +
    step.to_string() +
    " op=" +
    op_desc +
    " recent=" +
    comp_fuzz_recent_ops(op_log, 6) +
    "]"
  }

  let delta_pool = [
    "0.0001", "10.2500", "-5.1250", "75.0000", "100000000000.1234",
  ]

  for step = 1; step <= ops_count; step = step + 1 {
    clock.current_ms = clock.current_ms + 1000L
    spy.clear()
    let mode = rng.next_int(10)
    let mut op_desc = ""

    if mode == 0 {
      // Unrelated interaction -> must Skip cleanly
      let _ = ctrl.dispatch(
        "noop_ping",
        @runtime.InteractionContext::new(
          payload=Map([("seq", @driver.SqlValue::Int(step.to_int64()))]),
        ),
      )
      op_desc = "noop_ping"
      assert_rsm_outcome_and_events(
        V2RsmExpectedOutcome::ExpectSkipped,
        V2RsmActualOutcome::ActualOk,
        "FuzzOrderStrict",
        Map([]),
        spy.last_events,
        make_ctx(step, op_desc),
      )
      executed = executed + 1
    } else if mode == 1 {
      // The second machine on the row advances the fence
      let use_strict = rng.chance(2, 3)
      let (ename, prefix, ids, refs) = if use_strict {
        ("FuzzOrderStrict", "strict", strict_ids, strict_refs)
      } else {
        ("FuzzOrderLenient", "lenient", lenient_ids, lenient_refs)
      }
      let oid = rng.pick(ids)
      let ro = refs.get(oid).unwrap()
      let next_fence = ro.fence + 1L
      rsm_renew(ctrl, prefix + "_renew", oid)
      ro.fence = next_fence
      op_desc = "bump_fence(" +
        ename +
        ":" +
        oid +
        "->" +
        next_fence.to_string() +
        ")"
      // One update, with every column of the first machine as it was
      assert_rsm_outcome_and_events(
        V2RsmExpectedOutcome::ExpectApplied,
        V2RsmActualOutcome::ActualOk,
        ename,
        Map([(oid, ro)]),
        spy.last_events,
        make_ctx(step, op_desc),
      )
      executed = executed + 1
    } else if mode == 2 {
      // Multi-target batch_approve (targets 2 distinct orders in 1 event!)
      let use_strict = rng.chance(1, 2)
      let (ename, prefix, ids, refs) = if use_strict {
        ("FuzzOrderStrict", "strict", strict_ids, strict_refs)
      } else {
        ("FuzzOrderLenient", "lenient", lenient_ids, lenient_refs)
      }
      let id_a = ids[0]
      let id_b = ids[1]
      let csv = id_a + "," + id_b
      let ra_orig = clone_ref_order(refs.get(id_a).unwrap())
      let rb_orig = clone_ref_order(refs.get(id_b).unwrap())
      let ra_try = clone_ref_order(ra_orig)
      let rb_try = clone_ref_order(rb_orig)
      let batch_exp_ver = Some(ra_orig.version)
      let batch_exp_fence = Some(ra_orig.fence)
      let out_a = ref_rsm_apply_single(
        ra_try,
        "batch_approve",
        use_strict,
        batch_exp_ver,
        batch_exp_fence,
        "0.0000",
        "",
        "",
        clock.current_ms,
      )
      let out_b = ref_rsm_apply_single(
        rb_try,
        "batch_approve",
        use_strict,
        batch_exp_ver,
        batch_exp_fence,
        "0.0000",
        "",
        "",
        clock.current_ms,
      )
      let expected_outcome : V2RsmExpectedOutcome = match (out_a, out_b) {
        (V2RsmExpectedOutcome::ExpectConflict(k), _) =>
          V2RsmExpectedOutcome::ExpectConflict(k)
        (_, V2RsmExpectedOutcome::ExpectConflict(k)) =>
          V2RsmExpectedOutcome::ExpectConflict(k)
        (V2RsmExpectedOutcome::ExpectApplied, _)
        | (_, V2RsmExpectedOutcome::ExpectApplied) =>
          V2RsmExpectedOutcome::ExpectApplied
        _ => V2RsmExpectedOutcome::ExpectSkipped
      }
      let expected_applied : Map[String, V2RsmRefOrder] = Map([])
      match expected_outcome {
        V2RsmExpectedOutcome::ExpectApplied => {
          if out_a is V2RsmExpectedOutcome::ExpectApplied {
            refs.set(id_a, ra_try)
            expected_applied.set(id_a, ra_try)
            applied_count = applied_count + 1
          }
          if out_b is V2RsmExpectedOutcome::ExpectApplied {
            refs.set(id_b, rb_try)
            expected_applied.set(id_b, rb_try)
            applied_count = applied_count + 1
          }
        }
        V2RsmExpectedOutcome::ExpectConflict(k) =>
          // Whole transaction rolls back on strict conflict!
          match k {
            @runtime.ConcurrencyConflictKind::StateCasMismatch =>
              state_cas_count = state_cas_count + 1
            @runtime.ConcurrencyConflictKind::VersionConflict =>
              ver_conflict_count = ver_conflict_count + 1
            @runtime.ConcurrencyConflictKind::FenceLost =>
              fence_lost_count = fence_lost_count + 1
          }
        V2RsmExpectedOutcome::ExpectSkipped => ()
      }

      let mut actual_outcome = V2RsmActualOutcome::ActualOk
      try {
        let _ = ctrl.dispatch(
          prefix + "_batch_approve",
          @runtime.InteractionContext::new(
            payload=Map([
              ("target_ids_csv", @driver.SqlValue::Text(csv)),
              ("expected_version", @driver.SqlValue::Int(ra_orig.version)),
              ("expected_fence", @driver.SqlValue::Int(ra_orig.fence)),
            ]),
          ),
        )
      } catch {
        @runtime.RuntimeError::ConcurrencyConflict(kind~, ..) =>
          actual_outcome = V2RsmActualOutcome::ActualConflict(kind)
        @runtime.RuntimeError::AdmissionDenied(..) =>
          actual_outcome = V2RsmActualOutcome::ActualAdmissionDenied
        err => {
          let e : Error = err
          actual_outcome = V2RsmActualOutcome::ActualOtherError(e.to_string())
        }
      }
      op_desc = prefix + "_batch_approve(" + csv + ")"
      assert_rsm_outcome_and_events(
        expected_outcome,
        actual_outcome,
        ename,
        expected_applied,
        spy.last_events,
        make_ctx(step, op_desc),
      )
      executed = executed + 1
    } else {
      // Single-target transition (mix of legal & illegal state, correct & stale version/fence)
      let use_strict = rng.chance(3, 5)
      let (ename, prefix, ids, refs) = if use_strict {
        ("FuzzOrderStrict", "strict", strict_ids, strict_refs)
      } else {
        ("FuzzOrderLenient", "lenient", lenient_ids, lenient_refs)
      }
      let oid = rng.pick(ids)
      let ro_cur = refs.get(oid).unwrap()

      // Choose legal transition 65% of the time, random (often illegal) 35% of the time
      let action_kind = if rng.chance(65, 100) {
        match ro_cur.status {
          "draft" => if rng.chance(2, 3) { "submit" } else { "edit" }
          "pending" => if rng.chance(2, 3) { "approve" } else { "reject" }
          "approved" => "settle"
          "rejected" => "reopen"
          _ => rng.pick(["submit", "approve", "reject", "settle", "reopen"])
        }
      } else {
        rng.pick(["submit", "edit", "approve", "reject", "settle", "reopen"])
      }

      // Choose expected_version: correct (60%), stale (20%), omitted (20%)
      let ver_roll = rng.next_int(10)
      let exp_ver : Int64? = if ver_roll < 6 {
        Some(ro_cur.version)
      } else if ver_roll < 8 {
        Some(ro_cur.version + 99L)
      } else {
        None
      }
      // Choose expected_fence: correct (60%), stale (20%), omitted (20%)
      let fence_roll = rng.next_int(10)
      let exp_fence : Int64? = if fence_roll < 6 {
        Some(ro_cur.fence)
      } else if fence_roll < 8 {
        Some(ro_cur.fence + 77L)
      } else {
        None
      }

      let delta_str = rng.pick(delta_pool)
      let note_str = "n_" + step.to_string()
      let approver_str = rng.pick(["alice", "bob", "carol"])

      let ro_try = clone_ref_order(ro_cur)
      let expected_outcome = ref_rsm_apply_single(
        ro_try,
        action_kind,
        use_strict,
        exp_ver,
        exp_fence,
        delta_str,
        note_str,
        approver_str,
        clock.current_ms,
      )

      let payload : Map[String, @driver.SqlValue] = Map([
        ("order_id", @driver.SqlValue::Text(oid)),
        ("delta", @driver.SqlValue::Decimal(rsm_fuzz_dec(delta_str))),
        ("note", @driver.SqlValue::Text(note_str)),
        ("approver", @driver.SqlValue::Text(approver_str)),
      ])
      match exp_ver {
        Some(v) => payload.set("expected_version", @driver.SqlValue::Int(v))
        None => ()
      }
      match exp_fence {
        Some(f) => payload.set("expected_fence", @driver.SqlValue::Int(f))
        None => ()
      }

      let mut actual_outcome = V2RsmActualOutcome::ActualOk
      try {
        let _ = ctrl.dispatch(
          prefix + "_" + action_kind,
          @runtime.InteractionContext::new(payload~),
        )
      } catch {
        @runtime.RuntimeError::ConcurrencyConflict(kind~, ..) =>
          actual_outcome = V2RsmActualOutcome::ActualConflict(kind)
        @runtime.RuntimeError::AdmissionDenied(..) =>
          actual_outcome = V2RsmActualOutcome::ActualAdmissionDenied
        err => {
          let e : Error = err
          actual_outcome = V2RsmActualOutcome::ActualOtherError(e.to_string())
        }
      }

      let expected_applied : Map[String, V2RsmRefOrder] = Map([])
      match expected_outcome {
        V2RsmExpectedOutcome::ExpectApplied => {
          refs.set(oid, ro_try)
          expected_applied.set(oid, ro_try)
          applied_count = applied_count + 1
        }
        V2RsmExpectedOutcome::ExpectConflict(k) =>
          match k {
            @runtime.ConcurrencyConflictKind::StateCasMismatch =>
              state_cas_count = state_cas_count + 1
            @runtime.ConcurrencyConflictKind::VersionConflict =>
              ver_conflict_count = ver_conflict_count + 1
            @runtime.ConcurrencyConflictKind::FenceLost =>
              fence_lost_count = fence_lost_count + 1
          }
        V2RsmExpectedOutcome::ExpectSkipped => ()
      }

      // Optional bad-truth fault injection into observed outcome / events before calling oracle!
      let mut eval_actual = actual_outcome
      let eval_events : Array[@storage.RecordMutationEvent] = []
      for ev in spy.last_events {
        eval_events.push(ev)
      }
      match fault {
        V2RsmFuzzFault::NoFault => ()
        V2RsmFuzzFault::CorruptMissVersionOrFenceCheck =>
          match expected_outcome {
            V2RsmExpectedOutcome::ExpectConflict(
              @runtime.ConcurrencyConflictKind::VersionConflict,
            )
            | V2RsmExpectedOutcome::ExpectConflict(
              @runtime.ConcurrencyConflictKind::FenceLost,
            ) => eval_actual = V2RsmActualOutcome::ActualOk
            _ => ()
          }
        V2RsmFuzzFault::CorruptSplitTornRowUpdate =>
          if expected_outcome is V2RsmExpectedOutcome::ExpectApplied &&
            eval_events.length() > 0 {
            // Simulate a Torn Row: duplicate the Update event with stale version
            for ev in spy.last_events {
              if ev.record_name == ename &&
                ev.kind == @core.MutationEventKind::Update {
                match ev.record {
                  Some(ev_rec) => {
                    let torn_fields : Map[String, @driver.SqlValue] = Map([])
                    for k, v in ev_rec.fields {
                      torn_fields.set(k, v)
                    }
                    torn_fields.set(
                      "version",
                      @driver.SqlValue::Int(ro_cur.version),
                    )
                    eval_events.push({
                      ..ev,
                      record: Some(@storage.Record::new(fields=torn_fields)),
                    })
                    break
                  }
                  None => ()
                }
              }
            }
          }
        V2RsmFuzzFault::CorruptMisclassifyAsAdmissionDenied =>
          if expected_outcome is V2RsmExpectedOutcome::ExpectConflict(_) {
            eval_actual = V2RsmActualOutcome::ActualAdmissionDenied
          }
      }

      op_desc = prefix +
        "_" +
        action_kind +
        "(" +
        oid +
        " v=" +
        (match exp_ver {
          Some(v) => v.to_string()
          None => "auto"
        }) +
        " f=" +
        (match exp_fence {
          Some(f) => f.to_string()
          None => "none"
        }) +
        ")"
      assert_rsm_outcome_and_events(
        expected_outcome,
        eval_actual,
        ename,
        expected_applied,
        eval_events,
        make_ctx(step, op_desc),
      )
      executed = executed + 1
    }

    op_log.push(step.to_string() + ":" + op_desc)
    let ctx = make_ctx(step, op_desc)

    // Full DB field-by-field reconciliation against reference model on EVERY step!
    let db_strict = ctrl.find_records("FuzzOrderStrict")
    let strict_by_id : Map[String, @storage.Record] = Map([])
    for r in db_strict {
      strict_by_id.set(r.id().unwrap(), r)
    }
    for sid, ro in strict_refs {
      let rec = strict_by_id.get(sid).unwrap()
      assert_rsm_record_matches_ref(rec, ro, "FuzzOrderStrict", sid, ctx)
    }

    let db_lenient = ctrl.find_records("FuzzOrderLenient")
    let lenient_by_id : Map[String, @storage.Record] = Map([])
    for r in db_lenient {
      lenient_by_id.set(r.id().unwrap(), r)
    }
    for lid, ro in lenient_refs {
      let rec = lenient_by_id.get(lid).unwrap()
      assert_rsm_record_matches_ref(rec, ro, "FuzzOrderLenient", lid, ctx)
    }

    // Also reconcile downstream Keyed GroupBy Summation over FuzzOrderStrict.balance!
    let exp_tenant_sums : Map[String, @core.DecimalValue] = Map([
      ("T1", rsm_fuzz_dec("0.0000")),
      ("T2", rsm_fuzz_dec("0.0000")),
    ])
    for _, ro in strict_refs {
      let cur = exp_tenant_sums.get(ro.tenant).unwrap()
      exp_tenant_sums.set(ro.tenant, cur.add(ro.balance))
    }
    let db_tenants = ctrl.find_records("FuzzTenantSummary")
    for tr in db_tenants {
      let t = comp_fuzz_sql_text(tr.get("tenant"))
      let exp_s = exp_tenant_sums.get(t).unwrap()
      if !comp_fuzz_sql_eq(
          tr.get("strict_balance_sum"),
          Some(@driver.SqlValue::Decimal(exp_s)),
        ) {
        fail(
          ctx +
          " downstream FuzzTenantSummary.strict_balance_sum mismatch on tenant=" +
          t +
          ": actual=" +
          comp_fuzz_sql_fmt(tr.get("strict_balance_sum")) +
          " expected=" +
          exp_s.to_string(),
        )
      }
    }
  }

  (
    executed, applied_count, state_cas_count, ver_conflict_count, fence_lost_count,
  )
}

///|
async test "v2_record_state_machine_fuzz on SQLite (multi-column CAS + Decimal + version/fence + IgnoreStale/FailWithConflict + multi-target + zero Torn Rows)" {
  let seeds = comp_fuzz_seed_count()
  println("[v2_record_state_machine_fuzz][sqlite] seeds=" + seeds.to_string())
  let mut total_applied = 0
  let mut total_state_cas = 0
  let mut total_ver_conflict = 0
  let mut total_fence_lost = 0
  for seed = 1; seed <= seeds; seed = seed + 1 {
    let drv : &@driver.DatabaseDriver = (
      @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
    defer @async.protect_from_cancel(async fn() { drv.close() })
    let (executed, applied, sc, vc, fl) = run_v2_rsm_fuzz_seed(
      "sqlite",
      seed,
      drv,
      V2RsmFuzzFault::NoFault,
    )
    assert_true(executed >= 40, msg="sqlite rsm fuzz executed too few steps")
    total_applied = total_applied + applied
    total_state_cas = total_state_cas + sc
    total_ver_conflict = total_ver_conflict + vc
    total_fence_lost = total_fence_lost + fl
  }
  assert_true(total_applied > 0, msg="expected applied RSM transitions > 0")
  assert_true(
    total_state_cas > 0,
    msg="expected StateCasMismatch conflicts > 0",
  )
  assert_true(
    total_ver_conflict > 0,
    msg="expected VersionConflict conflicts > 0",
  )
  assert_true(total_fence_lost > 0, msg="expected FenceLost conflicts > 0")
}

///|
async test "v2_record_state_machine_fuzz on PostgreSQL (multi-column CAS + Decimal + version/fence + IgnoreStale/FailWithConflict + multi-target + zero Torn Rows)" {
  let seeds = comp_fuzz_seed_count()
  println("[v2_record_state_machine_fuzz][postgres] seeds=" + seeds.to_string())
  let mut total_applied = 0
  let mut total_state_cas = 0
  let mut total_ver_conflict = 0
  let mut total_fence_lost = 0
  @driver.with_isolated_pg_db("v2_rsm_fuzz_pg", async fn(pg) {
    let drv : &@driver.DatabaseDriver = (pg : &@driver.DatabaseDriver)
    for seed = 1; seed <= seeds; seed = seed + 1 {
      comp_fuzz_reset_pg_schema(drv)
      let (executed, applied, sc, vc, fl) = run_v2_rsm_fuzz_seed(
        "postgres",
        seed,
        drv,
        V2RsmFuzzFault::NoFault,
      )
      assert_true(executed >= 40, msg="pg rsm fuzz executed too few steps")
      total_applied = total_applied + applied
      total_state_cas = total_state_cas + sc
      total_ver_conflict = total_ver_conflict + vc
      total_fence_lost = total_fence_lost + fl
    }
  })
  assert_true(total_applied > 0, msg="pg expected applied RSM transitions > 0")
  assert_true(
    total_state_cas > 0,
    msg="pg expected StateCasMismatch conflicts > 0",
  )
  assert_true(
    total_ver_conflict > 0,
    msg="pg expected VersionConflict conflicts > 0",
  )
  assert_true(total_fence_lost > 0, msg="pg expected FenceLost conflicts > 0")
}

///|
async test "v2_record_state_machine_fuzz 3-fault bad-truth sensitivity self-check" {
  let faults : Array[(String, V2RsmFuzzFault)] = [
    (
      "miss_version_or_fence_check",
      V2RsmFuzzFault::CorruptMissVersionOrFenceCheck,
    ),
    ("split_torn_row_update", V2RsmFuzzFault::CorruptSplitTornRowUpdate),
    (
      "misclassify_as_admission_denied",
      V2RsmFuzzFault::CorruptMisclassifyAsAdmissionDenied,
    ),
  ]
  for entry in faults {
    let (fname, fault) = entry
    let mut caught = false
    let mut err_msg = ""
    for seed = 1; seed <= 6 && !caught; seed = seed + 1 {
      let drv : &@driver.DatabaseDriver = (
        @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
      try {
        let _ = run_v2_rsm_fuzz_seed("sqlite-bad-truth", seed, drv, fault)
      } catch {
        err => {
          caught = true
          err_msg = err.to_string()
        }
      }
      drv.close()
    }
    assert_true(
      caught,
      msg="bad-truth fault '" +
        fname +
        "' was NOT caught by v2_record_state_machine_fuzz oracle",
    )
    assert_true(
      err_msg.contains("seed=") && err_msg.contains("step="),
      msg="bad-truth fault '" +
        fname +
        "' error lacked seed=/step= context: " +
        err_msg,
    )
  }
  // Restored control: NoFault passes cleanly on seed 1
  let drv_ok : &@driver.DatabaseDriver = (
    @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
  defer @async.protect_from_cancel(async fn() { drv_ok.close() })
  let _ = run_v2_rsm_fuzz_seed(
    "sqlite-restored",
    1,
    drv_ok,
    V2RsmFuzzFault::NoFault,
  )
}
