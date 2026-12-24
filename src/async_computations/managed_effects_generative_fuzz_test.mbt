///|
priv struct ManagedFuzzRng {
  mut state : UInt32
}

///|
fn ManagedFuzzRng::new(seed : Int32) -> ManagedFuzzRng {
  let u = seed.reinterpret_as_uint()
  { state: u * 0x9E3779B9U + 0x7F4A7C15U, }
}

///|
fn ManagedFuzzRng::next_u32(self : ManagedFuzzRng) -> UInt32 {
  self.state = self.state + 0x6D2B79F5U
  let mut t = self.state
  t = (t ^ (t >> 15)) * (t | 1U)
  t = t ^ (t + (t ^ (t >> 7)) * (t | 61U))
  t ^ (t >> 14)
}

///|
fn ManagedFuzzRng::next_int(self : ManagedFuzzRng, bound : Int32) -> Int32 {
  if bound <= 1 {
    return 0
  }
  (self.next_u32() % bound.reinterpret_as_uint()).reinterpret_as_int()
}

///|
fn ManagedFuzzRng::chance(
  self : ManagedFuzzRng,
  numerator : Int32,
  denominator : Int32,
) -> Bool {
  self.next_int(denominator) < numerator
}

///|
fn[T] ManagedFuzzRng::pick(self : ManagedFuzzRng, items : Array[T]) -> T {
  items[self.next_int(items.length())]
}

///|
fn managed_effects_fuzz_seed_count() -> Int32 {
  match @driver.get_env("AXIOM_MANAGED_EFFECTS_FUZZ_SEEDS") {
    Some(raw) => {
      let trimmed = raw.trim().to_owned()
      if trimmed.length() == 0 {
        return 40
      }
      let mut acc = 0
      let mut ok = true
      for ch in trimmed {
        if ch >= '0' && ch <= '9' {
          acc = acc * 10 + (ch.to_int() - '0'.to_int())
        } else {
          ok = false
          break
        }
      }
      if ok && acc > 0 {
        acc
      } else {
        40
      }
    }
    None => 40
  }
}

///|
fn mf_dec(raw : String) -> @core.DecimalValue {
  @core.DecimalValue::from_string(raw) catch {
    _ => abort("invalid decimal literal in managed_effects_fuzz: " + raw)
  }
}

///|
#derive(Eq)
priv enum ManagedFuzzFault {
  NoFault
  SkipAttemptFenceCheck
  MissingOutboxCommand
  ExpiredLeaseNotReclaimed
  RetriggerMissingOldTimeoutCancel
  OverwriteTerminalOrCancelledState
  LeakSecretInOutbox
  SkipPatchApplication
}

///|
fn ManagedFuzzFault::label(self : ManagedFuzzFault) -> String {
  match self {
    NoFault => "none"
    SkipAttemptFenceCheck => "skip-attempt-fence-check"
    MissingOutboxCommand => "missing-outbox-command"
    ExpiredLeaseNotReclaimed => "expired-lease-not-reclaimed"
    RetriggerMissingOldTimeoutCancel => "retrigger-missing-old-timeout-cancel"
    OverwriteTerminalOrCancelledState => "overwrite-terminal-or-cancelled-state"
    LeakSecretInOutbox => "leak-secret-in-outbox"
    SkipPatchApplication => "skip-patch-application"
  }
}

///|
fn mf_fail(
  db_label : String,
  seed : Int32,
  step : Int32,
  fault : ManagedFuzzFault,
  detail : String,
  op_log : Array[String],
) -> Unit raise {
  let tail_start = if op_log.length() > 14 { op_log.length() - 14 } else { 0 }
  let tail : Array[String] = []
  for i = tail_start; i < op_log.length(); i = i + 1 {
    tail.push(op_log[i])
  }
  fail(
    "[managed-effects-fuzz " +
    db_label +
    " seed=" +
    seed.to_string() +
    " step=" +
    step.to_string() +
    " fault=" +
    fault.label() +
    "] " +
    detail +
    " | ops=[" +
    tail.join(", ") +
    "]",
  )
}

///|
fn mf_compute_backoff_ms(retry_backoff_ms : Int64, attempts : Int32) -> Int64 {
  let base = if retry_backoff_ms <= 0L { 0L } else { retry_backoff_ms }
  if base == 0L {
    return 0L
  }
  let shift = if attempts <= 1 {
    0
  } else if attempts - 1 > 30 {
    30
  } else {
    attempts - 1
  }
  let mut mult = 1L
  for _i = 0; _i < shift; _i = _i + 1 {
    mult = mult * 2L
  }
  base * mult
}

///|
priv struct ManagedFuzzCoverage {
  mut create_job_queued : Int32
  mut create_job_draft : Int32
  mut create_job_rollback : Int32
  mut retry_job : Int32
  mut cancel_job_direct : Int32
  mut update_job_sla : Int32
  mut delete_job : Int32
  mut settle_applied_started : Int32
  mut settle_applied_completed : Int32
  mut settle_applied_failed : Int32
  mut settle_applied_cancelled : Int32
  mut settle_applied_expired : Int32
  mut settle_stale_attempt_ignored : Int32
  mut settle_already_settled : Int32
  mut settle_host_not_found : Int32
  mut outbox_claims : Int32
  mut outbox_claimed_entries : Int32
  mut outbox_ack_ok : Int32
  mut outbox_ack_rejected : Int32
  mut outbox_fail_retry : Int32
  mut outbox_fail_dlq : Int32
  mut outbox_fail_lease_lost : Int32
  mut outbox_reclaims : Int32
  mut outbox_reclaimed_rows : Int64
  mut outbox_replays : Int32
  mut outbox_replayed_rows : Int64
  mut outbox_cleanups : Int32
  mut outbox_cleaned_rows : Int64
  mut trigger_stalled_leases : Int32
  mut trigger_drains : Int32
  mut trigger_fired_spec : Int32
  mut trigger_fired_ep_timeout : Int32
  mut trigger_stale_fence_skipped : Int32
  mut trigger_reclaims : Int32
  mut trigger_cancels : Int32
  mut trigger_cleanups : Int32
  mut pii_pseudonymize_runs : Int32
  mut pii_erase_runs : Int32
}

///|
fn ManagedFuzzCoverage::new() -> ManagedFuzzCoverage {
  {
    create_job_queued: 0,
    create_job_draft: 0,
    create_job_rollback: 0,
    retry_job: 0,
    cancel_job_direct: 0,
    update_job_sla: 0,
    delete_job: 0,
    settle_applied_started: 0,
    settle_applied_completed: 0,
    settle_applied_failed: 0,
    settle_applied_cancelled: 0,
    settle_applied_expired: 0,
    settle_stale_attempt_ignored: 0,
    settle_already_settled: 0,
    settle_host_not_found: 0,
    outbox_claims: 0,
    outbox_claimed_entries: 0,
    outbox_ack_ok: 0,
    outbox_ack_rejected: 0,
    outbox_fail_retry: 0,
    outbox_fail_dlq: 0,
    outbox_fail_lease_lost: 0,
    outbox_reclaims: 0,
    outbox_reclaimed_rows: 0L,
    outbox_replays: 0,
    outbox_replayed_rows: 0L,
    outbox_cleanups: 0,
    outbox_cleaned_rows: 0L,
    trigger_stalled_leases: 0,
    trigger_drains: 0,
    trigger_fired_spec: 0,
    trigger_fired_ep_timeout: 0,
    trigger_stale_fence_skipped: 0,
    trigger_reclaims: 0,
    trigger_cancels: 0,
    trigger_cleanups: 0,
    pii_pseudonymize_runs: 0,
    pii_erase_runs: 0,
  }
}

///|
fn assert_full_managed_fuzz_coverage(
  cov : ManagedFuzzCoverage,
  db_label : String,
) -> Unit raise {
  assert_true(
    cov.create_job_queued > 0,
    msg=db_label + ": create_job_queued == 0",
  )
  assert_true(
    cov.create_job_draft > 0,
    msg=db_label + ": create_job_draft == 0",
  )
  assert_true(
    cov.create_job_rollback > 0,
    msg=db_label + ": create_job_rollback == 0",
  )
  assert_true(cov.retry_job > 0, msg=db_label + ": retry_job == 0")
  assert_true(
    cov.cancel_job_direct > 0,
    msg=db_label + ": cancel_job_direct == 0",
  )
  assert_true(cov.update_job_sla > 0, msg=db_label + ": update_job_sla == 0")
  assert_true(cov.delete_job > 0, msg=db_label + ": delete_job == 0")
  assert_true(
    cov.settle_applied_started > 0,
    msg=db_label + ": settle_applied_started == 0",
  )
  assert_true(
    cov.settle_applied_completed > 0,
    msg=db_label + ": settle_applied_completed == 0",
  )
  assert_true(
    cov.settle_applied_failed > 0,
    msg=db_label + ": settle_applied_failed == 0",
  )
  assert_true(
    cov.settle_applied_cancelled > 0,
    msg=db_label + ": settle_applied_cancelled == 0",
  )
  assert_true(
    cov.settle_applied_expired > 0,
    msg=db_label + ": settle_applied_expired == 0",
  )
  assert_true(
    cov.settle_stale_attempt_ignored > 0,
    msg=db_label + ": settle_stale_attempt_ignored == 0",
  )
  assert_true(
    cov.settle_already_settled > 0,
    msg=db_label + ": settle_already_settled == 0",
  )
  assert_true(
    cov.settle_host_not_found > 0,
    msg=db_label + ": settle_host_not_found == 0",
  )
  assert_true(cov.outbox_claims > 0, msg=db_label + ": outbox_claims == 0")
  assert_true(
    cov.outbox_claimed_entries > 0,
    msg=db_label + ": outbox_claimed_entries == 0",
  )
  assert_true(cov.outbox_ack_ok > 0, msg=db_label + ": outbox_ack_ok == 0")
  assert_true(
    cov.outbox_ack_rejected > 0,
    msg=db_label + ": outbox_ack_rejected == 0",
  )
  assert_true(
    cov.outbox_fail_retry > 0,
    msg=db_label + ": outbox_fail_retry == 0",
  )
  assert_true(cov.outbox_fail_dlq > 0, msg=db_label + ": outbox_fail_dlq == 0")
  assert_true(
    cov.outbox_fail_lease_lost > 0,
    msg=db_label + ": outbox_fail_lease_lost == 0",
  )
  assert_true(cov.outbox_reclaims > 0, msg=db_label + ": outbox_reclaims == 0")
  assert_true(
    cov.outbox_reclaimed_rows > 0L,
    msg=db_label + ": outbox_reclaimed_rows == 0",
  )
  assert_true(cov.outbox_replays > 0, msg=db_label + ": outbox_replays == 0")
  assert_true(
    cov.outbox_replayed_rows > 0L,
    msg=db_label + ": outbox_replayed_rows == 0",
  )
  assert_true(cov.outbox_cleanups > 0, msg=db_label + ": outbox_cleanups == 0")
  assert_true(
    cov.outbox_cleaned_rows > 0L,
    msg=db_label + ": outbox_cleaned_rows == 0",
  )
  assert_true(
    cov.trigger_stalled_leases > 0,
    msg=db_label + ": trigger_stalled_leases == 0",
  )
  assert_true(cov.trigger_drains > 0, msg=db_label + ": trigger_drains == 0")
  assert_true(
    cov.trigger_fired_spec > 0,
    msg=db_label + ": trigger_fired_spec == 0",
  )
  assert_true(
    cov.trigger_fired_ep_timeout > 0,
    msg=db_label + ": trigger_fired_ep_timeout == 0",
  )
  assert_true(
    cov.trigger_stale_fence_skipped > 0,
    msg=db_label + ": trigger_stale_fence_skipped == 0",
  )
  assert_true(
    cov.trigger_reclaims > 0,
    msg=db_label + ": trigger_reclaims == 0",
  )
  assert_true(cov.trigger_cancels > 0, msg=db_label + ": trigger_cancels == 0")
  assert_true(
    cov.trigger_cleanups > 0,
    msg=db_label + ": trigger_cleanups == 0",
  )
  assert_true(
    cov.pii_pseudonymize_runs > 0,
    msg=db_label + ": pii_pseudonymize_runs == 0",
  )
  assert_true(cov.pii_erase_runs > 0, msg=db_label + ": pii_erase_runs == 0")
}

///|
/// Downstream synchronous `Summation` handle aggregating `FuzzJob.held_credits`
/// into `FuzzAccount.total_held` across all create/update/delete/settle/timer paths.
priv struct FuzzAccountHeldSummationHandle {
  mut recompute_count : Int32
}

///|
fn FuzzAccountHeldSummationHandle::new() -> FuzzAccountHeldSummationHandle {
  { recompute_count: 0, }
}

///|
impl @runtime.ComputationHandle for FuzzAccountHeldSummationHandle with fn id(
  _self,
) {
  "FuzzAccount.total_held"
}

///|
impl @runtime.ComputationHandle for FuzzAccountHeldSummationHandle with fn target(
  _self,
) {
  @runtime.ComputationTarget::Property(
    entity="FuzzAccount",
    property="total_held",
  )
}

///|
impl @runtime.ComputationHandle for FuzzAccountHeldSummationHandle with fn kind(
  _self,
) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for FuzzAccountHeldSummationHandle with fn data_dep_sources(
  _self,
) {
  ["FuzzJob"]
}

///|
impl @runtime.ComputationHandle for FuzzAccountHeldSummationHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for FuzzAccountHeldSummationHandle with fn plan_incremental(
  _self,
  ev,
) {
  if ev.record_name == "FuzzJob" {
    @runtime.IncrementalPlan::FullRecompute("FuzzJob mutated")
  } else {
    @runtime.IncrementalPlan::Skip("not FuzzJob")
  }
}

///|
impl @runtime.ComputationHandle for FuzzAccountHeldSummationHandle with fn resolve_target_ids(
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
impl @runtime.ComputationHandle for FuzzAccountHeldSummationHandle with fn compute_full(
  self,
  ctx,
  host_id,
) {
  self.recompute_count = self.recompute_count + 1
  let aid = match host_id {
    Some(id) => id
    None => return @runtime.ComputationOutput::Skip
  }
  let jobs = ctx.find_records(
    "FuzzJob",
    match_exp=@storage.MatchExp::Eq("account_id", @driver.SqlValue::Text(aid)),
  )
  let mut total = mf_dec("0.00")
  for j in jobs {
    match j.get("held_credits") {
      Some(@driver.SqlValue::Decimal(d)) => total = total.add(d)
      _ => ()
    }
  }
  @runtime.ComputationOutput::Value(@driver.SqlValue::Decimal(total))
}

///|
impl @runtime.ComputationHandle for FuzzAccountHeldSummationHandle with fn compute_incremental(
  _self,
  _ctx,
  _ev,
  _host_id,
  _last,
) {
  @runtime.ComputationOutput::FullRecomputeFallback("use compute_full")
}

///|
impl @runtime.ComputationHandle for FuzzAccountHeldSummationHandle with fn apply_event(
  _self,
  _ctx,
  _ev,
  _host_id,
  _cur,
) {
  @runtime.ComputationOutput::Skip
}

///|
/// Co-owning `RecordStateMachine` handle for `FuzzJob.status`, exercising the v2
/// `RecordStateMachine` + `ExternalProcess` co-ownership contract
/// with atomic multi-column CAS updates via `compare_and_set_record_in_tx`.
priv struct FuzzJobRsmHandle {
  handle_id : String
  spec : @core.RecordStateMachineSpec
}

///|
fn FuzzJobRsmHandle::new(
  handle_id : String,
  spec : @core.RecordStateMachineSpec,
) -> FuzzJobRsmHandle {
  { handle_id, spec, }
}

///|
impl @runtime.ComputationHandle for FuzzJobRsmHandle with fn id(self) {
  self.handle_id
}

///|
impl @runtime.ComputationHandle for FuzzJobRsmHandle with fn target(self) {
  @runtime.ComputationTarget::Properties(record="FuzzJob", properties=[
    self.spec.state_property,
    "held_credits",
    "sla_fence",
    "sla_due_at",
    "secret_token",
  ])
}

///|
impl @runtime.ComputationHandle for FuzzJobRsmHandle with fn kind(_self) {
  @runtime.ComputationKind::EventBased
}

///|
impl @runtime.ComputationHandle for FuzzJobRsmHandle with fn data_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for FuzzJobRsmHandle with fn event_dep_sources(
  _self,
) {
  [@core.interaction_event_entity_name]
}

///|
impl @runtime.ComputationHandle for FuzzJobRsmHandle with fn interactions_heard(
  self,
  event_entity,
) {
  @runtime.declared_interactions_heard(
    @runtime.ComputationHandle::target(self),
    RecordStateMachine(self.spec),
    None,
    event_entity,
  )
}

///|
impl @runtime.ComputationHandle for FuzzJobRsmHandle with fn plan_incremental(
  _self,
  ev,
) {
  if ev.record_name == @core.interaction_event_entity_name &&
    ev.kind == @core.MutationEventKind::Create {
    @runtime.IncrementalPlan::FullRecompute("interaction event")
  } else {
    @runtime.IncrementalPlan::Skip("not interaction event")
  }
}

///|
impl @runtime.ComputationHandle for FuzzJobRsmHandle with fn resolve_target_ids(
  _self,
  _ctx,
  ev,
) {
  match ev.record {
    Some(r) =>
      match r.get("payload_json") {
        Some(@driver.SqlValue::Text(raw)) => {
          let parsed = @json.parse(raw) catch { _ => return [] }
          match parsed {
            Json::Object(obj) =>
              match obj.get("id") {
                Some(Json::String(jid)) if jid.length() > 0 => [jid]
                _ => []
              }
            _ => []
          }
        }
        _ => []
      }
    None => []
  }
}

///|
/// Copies the SLA columns an interaction payload carries into `patch`: the fence
/// when present, and the due time (null when absent).
fn mf_patch_sla_from_payload(
  patch : Map[String, @driver.SqlValue],
  payload_obj : Map[String, Json],
) -> Unit {
  match payload_obj.get("sla_fence") {
    Some(Json::Number(n, ..)) =>
      patch.set("sla_fence", @driver.SqlValue::Int(n.to_int64()))
    _ => ()
  }
  match payload_obj.get("sla_due_at") {
    Some(Json::Number(n, ..)) =>
      patch.set("sla_due_at", @driver.SqlValue::Int(n.to_int64()))
    _ => patch.set("sla_due_at", @driver.SqlValue::Null)
  }
}

///|
impl @runtime.ComputationHandle for FuzzJobRsmHandle with fn compute_full(
  _self,
  _ctx,
  _host_id,
) {
  @runtime.ComputationOutput::Skip
}

///|
impl @runtime.ComputationHandle for FuzzJobRsmHandle with fn compute_incremental(
  _self,
  _ctx,
  _ev,
  _host_id,
  _last,
) {
  @runtime.ComputationOutput::Skip
}

///|
impl @runtime.ComputationHandle for FuzzJobRsmHandle with fn apply_event(
  self,
  ctx,
  ev,
  host_id,
  _cur,
) {
  let rid = match host_id {
    Some(id) => id
    None => return @runtime.ComputationOutput::Skip
  }
  let iname = match ev.record {
    Some(r) =>
      match r.get("interaction_name") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => return @runtime.ComputationOutput::Skip
      }
    None => return @runtime.ComputationOutput::Skip
  }
  let payload_obj : Map[String, Json] = match ev.record {
    Some(r) =>
      match r.get("payload_json") {
        Some(@driver.SqlValue::Text(raw)) => {
          let parsed = @json.parse(raw) catch {
            _ => return @runtime.ComputationOutput::Skip
          }
          match parsed {
            Json::Object(obj) => obj
            _ => Map([])
          }
        }
        _ => Map([])
      }
    None => Map([])
  }
  let host = match
    ctx.find_one(
      "FuzzJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
    ) {
    Some(h) => h
    None => return @runtime.ComputationOutput::Skip
  }
  let cur_state = match host.get(self.spec.state_property) {
    Some(@driver.SqlValue::Text(s)) => s
    _ => self.spec.initial_state
  }
  // The SLA columns are owned by this state machine (its spec declares them in
  // `owned_properties`), so the SLA update is applied here, in the state the job
  // is in, without a transition.
  if iname == "UpdateFuzzJobSla" {
    let sla_patch : Map[String, @driver.SqlValue] = Map([])
    mf_patch_sla_from_payload(sla_patch, payload_obj)
    let sla_events : Array[@storage.RecordMutationEvent] = []
    return match
      ctx.compare_and_set_owned(
        "FuzzJob",
        rid,
        sla_patch,
        sla_events,
        expected_state=Some(
          (self.spec.state_property, @driver.SqlValue::Text(cur_state)),
        ),
      ) {
      @storage.CasUpdateOutcome::Applied(_) =>
        @runtime.ComputationOutput::Mutations
      _ => @runtime.ComputationOutput::Skip
    }
  }
  let mut matched_tr : @core.RecordStateTransferSpec? = None
  for tr in self.spec.transfers {
    if tr.current != cur_state {
      continue
    }
    let tr_ok = match tr.trigger_match {
      Some(@core.BoolExp::Atom(atom)) =>
        atom.key == "interaction_name" &&
        atom.op == @core.MatchOp::eq(Json::string(iname))
      _ => false
    }
    if tr_ok {
      matched_tr = Some(tr)
      break
    }
  }
  let tr = match matched_tr {
    Some(t) => t
    None => return @runtime.ComputationOutput::Skip
  }
  let patch : Map[String, @driver.SqlValue] = Map([
    (self.spec.state_property, @driver.SqlValue::Text(tr.next)),
  ])
  if iname == "CreateFuzzJobQueued" || iname == "CreateFuzzJobDraft" {
    match payload_obj.get("held_credits") {
      Some(Json::String(hs)) =>
        patch.set("held_credits", @driver.SqlValue::Decimal(mf_dec(hs)))
      _ => ()
    }
    // The interaction event stores its payload with `@secret` columns removed, so the
    // secret travels as a tag, as for `RetryFuzzJob` below.
    match payload_obj.get("secret_tag") {
      Some(Json::String(tag)) =>
        patch.set("secret_token", @driver.SqlValue::Text("tok-sec-" + tag))
      _ => patch.set("secret_token", @driver.SqlValue::Text(""))
    }
    mf_patch_sla_from_payload(patch, payload_obj)
  } else if iname == "CreateFuzzJobRollback" {
    patch.set("held_credits", @driver.SqlValue::Decimal(mf_dec("99.99")))
    patch.set("secret_token", @driver.SqlValue::Text("rollback-secret-" + rid))
    patch.set("sla_fence", @driver.SqlValue::Int(1L))
    match payload_obj.get("sla_due_at") {
      Some(Json::Number(n, ..)) =>
        patch.set("sla_due_at", @driver.SqlValue::Int(n.to_int64()))
      _ => patch.set("sla_due_at", @driver.SqlValue::Int(200_000L))
    }
  } else if iname == "RetryFuzzJob" {
    match payload_obj.get("held_credits") {
      Some(Json::String(hs)) =>
        patch.set("held_credits", @driver.SqlValue::Decimal(mf_dec(hs)))
      _ => ()
    }
    mf_patch_sla_from_payload(patch, payload_obj)
    match payload_obj.get("secret_tag") {
      Some(Json::String(tag)) =>
        patch.set("secret_token", @driver.SqlValue::Text("tok-retry-" + tag))
      _ => ()
    }
  } else if iname == "CancelFuzzJobDirect" {
    patch.set("held_credits", @driver.SqlValue::Decimal(mf_dec("0.00")))
  }
  let out_events : Array[@storage.RecordMutationEvent] = []
  let cas_res = ctx.compare_and_set_owned(
    "FuzzJob",
    rid,
    patch,
    out_events,
    expected_state=Some(
      (self.spec.state_property, @driver.SqlValue::Text(cur_state)),
    ),
  )
  match cas_res {
    @storage.CasUpdateOutcome::Applied(_) =>
      @runtime.ComputationOutput::Mutations
    _ => @runtime.ComputationOutput::Skip
  }
}

///|
fn build_managed_effects_fuzz_schema() -> @core.Schema raise @core.SchemaError {
  let account = @core.Entity::new("FuzzAccount", properties=[
    @core.Property::string(
      "email",
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="FuzzAccount",
        subject_key_path="id",
      ),
    ),
    @core.Property::string(
      "api_secret",
      sensitivity=@core.FieldSensitivity::Secret,
    ),
    @core.Property::new(
      "total_held",
      @core.PropertyKind::Scalar(
        @core.ScalarType::Decimal(precision=12, scale=2),
      ),
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Custom(
          @core.CustomComputationSpec::new(name="fuzz_account_total_held", data_deps=[
            @core.DataDepSpec::new(
              "jobs",
              @core.DataDepKind::RecordDep(
                record_name="FuzzJob",
                attribute_query=["account_id", "held_credits"],
                match_exp=None,
              ),
            ),
          ]),
        ),
      ),
    ),
  ])

  let job = @core.Entity::new("FuzzJob", properties=[
    @core.Property::string("account_id"),
    @core.Property::string(
      "owner_note",
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="FuzzAccount",
        subject_key_path="account_id",
      ),
    ),
    @core.Property::string(
      "secret_token",
      sensitivity=@core.FieldSensitivity::Secret,
    ),
    @core.Property::string(
      "status",
      default_value=Some(@core.DefaultValueSpec::literal(Json::string("draft"))),
    ),
    @core.Property::new(
      "attempt_fence",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
    ),
    @core.Property::new(
      "held_credits",
      @core.PropertyKind::Scalar(
        @core.ScalarType::Decimal(precision=12, scale=2),
      ),
      default_value=Some(@core.DefaultValueSpec::literal(Json::string("0.00"))),
    ),
    @core.Property::string("result_summary", nullable=true),
    @core.Property::new(
      "retry_count",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
    ),
    @core.Property::new(
      "last_settled_at",
      @core.PropertyKind::Scalar(@core.ScalarType::Timestamp),
      nullable=true,
    ),
    @core.Property::new(
      "sla_due_at",
      @core.PropertyKind::Scalar(@core.ScalarType::Timestamp),
      nullable=true,
    ),
    @core.Property::new(
      "sla_fence",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
    ),
    @core.Property::new(
      "sla_escalated",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
    ),
  ])

  let create_account = @core.Interaction::new(
    name="CreateFuzzAccount",
    action=@core.Action::new(
      "create_fuzz_account",
      kind=@core.ActionKind::Create,
    ),
    visibility=@core.InteractionVisibility::Public,
  )
  let create_job_queued = @core.Interaction::new(
    name="CreateFuzzJobQueued",
    action=@core.Action::new(
      "create_fuzz_job_queued",
      kind=@core.ActionKind::Create,
    ),
    visibility=@core.InteractionVisibility::Public,
  )
  let create_job_draft = @core.Interaction::new(
    name="CreateFuzzJobDraft",
    action=@core.Action::new(
      "create_fuzz_job_draft",
      kind=@core.ActionKind::Create,
    ),
    visibility=@core.InteractionVisibility::Public,
  )
  let create_job_rollback = @core.Interaction::new(
    name="CreateFuzzJobRollback",
    action=@core.Action::new(
      "create_fuzz_job_rollback",
      kind=@core.ActionKind::Create,
    ),
    visibility=@core.InteractionVisibility::Public,
  )
  let retry_job = @core.Interaction::new(
    name="RetryFuzzJob",
    action=@core.Action::new("retry_fuzz_job", kind=@core.ActionKind::Update),
    visibility=@core.InteractionVisibility::Public,
  )
  let cancel_job_direct = @core.Interaction::new(
    name="CancelFuzzJobDirect",
    action=@core.Action::new(
      "cancel_fuzz_job_direct",
      kind=@core.ActionKind::Update,
    ),
    visibility=@core.InteractionVisibility::Public,
  )
  let update_job_sla = @core.Interaction::new(
    name="UpdateFuzzJobSla",
    action=@core.Action::new(
      "update_fuzz_job_sla",
      kind=@core.ActionKind::Update,
    ),
    visibility=@core.InteractionVisibility::Public,
  )
  let delete_job = @core.Interaction::new(
    name="DeleteFuzzJob",
    action=@core.Action::new("delete_fuzz_job", kind=@core.ActionKind::Delete),
    visibility=@core.InteractionVisibility::Public,
  )

  let all_job_states : Array[String] = [
    "draft", "queued", "running", "completed", "failed", "cancelled", "expired",
  ]
  let rsm_transfers : Array[@core.RecordStateTransferSpec] = [
    @core.RecordStateTransferSpec::new(
      current="draft",
      next="queued",
      trigger_record=@core.interaction_event_entity_name,
      target_id_path="payload.id",
      trigger_match=Some(
        @core.BoolExp::atom(
          "interaction_name",
          @core.MatchOp::eq(Json::string("CreateFuzzJobQueued")),
        ),
      ),
    ),
    @core.RecordStateTransferSpec::new(
      current="draft",
      next="draft",
      trigger_record=@core.interaction_event_entity_name,
      target_id_path="payload.id",
      trigger_match=Some(
        @core.BoolExp::atom(
          "interaction_name",
          @core.MatchOp::eq(Json::string("CreateFuzzJobDraft")),
        ),
      ),
    ),
    @core.RecordStateTransferSpec::new(
      current="draft",
      next="queued",
      trigger_record=@core.interaction_event_entity_name,
      target_id_path="payload.id",
      trigger_match=Some(
        @core.BoolExp::atom(
          "interaction_name",
          @core.MatchOp::eq(Json::string("CreateFuzzJobRollback")),
        ),
      ),
    ),
  ]
  for st in all_job_states {
    rsm_transfers.push(
      @core.RecordStateTransferSpec::new(
        current=st,
        next="queued",
        trigger_record=@core.interaction_event_entity_name,
        target_id_path="payload.id",
        trigger_match=Some(
          @core.BoolExp::atom(
            "interaction_name",
            @core.MatchOp::eq(Json::string("RetryFuzzJob")),
          ),
        ),
      ),
    )
    if st != "cancelled" {
      rsm_transfers.push(
        @core.RecordStateTransferSpec::new(
          current=st,
          next="cancelled",
          trigger_record=@core.interaction_event_entity_name,
          target_id_path="payload.id",
          trigger_match=Some(
            @core.BoolExp::atom(
              "interaction_name",
              @core.MatchOp::eq(Json::string("CancelFuzzJobDirect")),
            ),
          ),
        ),
      )
    }
  }
  let rsm_spec = @core.RecordStateMachineSpec::new(
    state_property="status",
    owned_properties=["held_credits", "sla_fence", "sla_due_at", "secret_token"],
    states=all_job_states.map(fn(s) { @core.StateNodeSpec::new(s) }),
    initial_state="draft",
    transfers=rsm_transfers,
  )

  let audit_outbox = @core.OutboxSpec::new(
    name="fuzz_job_audit_outbox",
    topic="fuzz.job.audit",
    source_record="FuzzJob",
    mutation_types=[
      @core.MutationEventKind::Create,
      @core.MutationEventKind::Update,
      @core.MutationEventKind::Delete,
    ],
    include_old_record=true,
    max_retries=1,
    retry_backoff_ms=100L,
    lease_timeout_ms=400L,
  )

  let sla_trigger = @core.ScheduledTriggerSpec::new(
    name="fuzz_job_sla",
    host_entity="FuzzJob",
    due_at_property="sla_due_at",
    fence_property=Some("sla_fence"),
    match_exp=Some(
      @core.BoolExp::atom("status", @core.MatchOp::eq(Json::string("queued"))),
    ),
    on_due_patches=[
      @core.FieldPatchSpec::new(
        property="sla_escalated",
        expr=@core.FieldPatchExpr::IncrementInt(field="sla_escalated", delta=1L),
      ),
    ],
    payload_fields=["account_id", "owner_note", "secret_token"],
  )

  let ep_spec = @core.ExternalProcessSpec::new(
    name="fuzz_render_ep",
    host_entity="FuzzJob",
    attempt_fence_property="attempt_fence",
    outbox_topic="fuzz.ep.render",
    state_property=Some("status"),
    trigger_state=Some("queued"),
    trigger_interaction_names=["RetryFuzzJob"],
    input_projection=[
      "id", "account_id", "owner_note", "secret_token", "held_credits",
    ],
    timeout_ms=Some(1000L),
    on_started=[
      @core.FieldPatchSpec::new(
        property="status",
        expr=@core.FieldPatchExpr::literal(Json::string("running")),
      ),
    ],
    on_completed=[
      @core.FieldPatchSpec::new(
        property="status",
        expr=@core.FieldPatchExpr::literal(Json::string("completed")),
      ),
      @core.FieldPatchSpec::new(
        property="held_credits",
        expr=@core.FieldPatchExpr::DecimalLiteral(mf_dec("0.00")),
      ),
      @core.FieldPatchSpec::new(
        property="result_summary",
        expr=@core.FieldPatchExpr::OutcomePath("summary"),
      ),
      @core.FieldPatchSpec::new(
        property="last_settled_at",
        expr=@core.FieldPatchExpr::NowMs,
      ),
    ],
    on_failed=[
      @core.FieldPatchSpec::new(
        property="status",
        expr=@core.FieldPatchExpr::literal(Json::string("failed")),
      ),
      @core.FieldPatchSpec::new(
        property="held_credits",
        expr=@core.FieldPatchExpr::DecimalLiteral(mf_dec("0.00")),
      ),
      @core.FieldPatchSpec::new(
        property="result_summary",
        expr=@core.FieldPatchExpr::OutcomePath("reason"),
      ),
      @core.FieldPatchSpec::new(
        property="retry_count",
        expr=@core.FieldPatchExpr::IncrementInt(field="retry_count", delta=1L),
      ),
      @core.FieldPatchSpec::new(
        property="last_settled_at",
        expr=@core.FieldPatchExpr::NowMs,
      ),
    ],
    on_cancelled=[
      @core.FieldPatchSpec::new(
        property="status",
        expr=@core.FieldPatchExpr::literal(Json::string("cancelled")),
      ),
      @core.FieldPatchSpec::new(
        property="held_credits",
        expr=@core.FieldPatchExpr::DecimalLiteral(mf_dec("0.00")),
      ),
      @core.FieldPatchSpec::new(
        property="last_settled_at",
        expr=@core.FieldPatchExpr::NowMs,
      ),
    ],
    on_expired=[
      @core.FieldPatchSpec::new(
        property="status",
        expr=@core.FieldPatchExpr::literal(Json::string("expired")),
      ),
      @core.FieldPatchSpec::new(
        property="held_credits",
        expr=@core.FieldPatchExpr::DecimalLiteral(mf_dec("0.00")),
      ),
      @core.FieldPatchSpec::new(
        property="retry_count",
        expr=@core.FieldPatchExpr::IncrementInt(field="retry_count", delta=1L),
      ),
      @core.FieldPatchSpec::new(
        property="last_settled_at",
        expr=@core.FieldPatchExpr::NowMs,
      ),
    ],
  )

  @core.Schema::compile([
    @core.SchemaModule::new(
      "managed_effects_fuzz_mod",
      entities=[account, job],
      interactions=[
        create_account, create_job_queued, create_job_draft, create_job_rollback,
        retry_job, cancel_job_direct, update_job_sla, delete_job,
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("rsm_fuzz_job_status"),
          target=@core.BindingTarget::Property(
            record="FuzzJob",
            property="status",
          ),
          spec=@core.ComputationSpec::RecordStateMachine(rsm_spec),
        ),
      ],
      outboxes=[audit_outbox],
      scheduled_triggers=[sla_trigger],
      external_processes=[ep_spec],
    ),
  ])
}

///|
priv struct OracleAccount {
  email : String
  mut total_held : @core.DecimalValue
}

///|
priv struct OracleJob {
  id : String
  account_id : String
  owner_note : String
  mut status : String
  mut attempt_fence : Int64
  mut held_credits : @core.DecimalValue
  mut result_summary : String?
  mut retry_count : Int64
  mut last_settled_at : Int64?
  mut sla_due_at : Int64?
  mut sla_fence : Int64
  mut sla_escalated : Int64
  // Settlement marker state mirroring `_RealDictionary_` per-fence tracking
  mut marker_fence : Int64
  mut marker_kind : String?
}

///|
priv struct OracleOutboxRow {
  mut real_id : Int64
  spec_name : String
  topic : String
  source_record : String
  record_id : String
  mutation_kind : String
  has_old_record : Bool
  account_id_ref : String
  expected_ep_fence : Int64?
  mut status : @async_computations.OutboxStatus
  mut attempts : Int32
  max_retries : Int32
  retry_backoff_ms : Int64
  lease_timeout_ms : Int64
  mut available_at_ms : Int64
  mut lease_owner : String?
  mut lease_expires_at_ms : Int64?
  mut updated_at_ms : Int64
  mut acked_at_ms : Int64?
}

///|
priv struct OracleTriggerRow {
  mut real_id : Int64
  trigger_key : String
  trigger_kind : @async_computations.ScheduledTriggerKind
  spec_name : String
  host_entity : String
  record_id : String
  mut generation_fence : Int64
  mut due_at_ms : Int64
  mut status : @async_computations.ScheduledTriggerStatus
  mut attempts : Int32
  mut lease_owner : String?
  mut lease_expires_at_ms : Int64?
  mut updated_at_ms : Int64
  mut fired_at_ms : Int64?
}

///|
/// Independent denotational reference state machine for the joint managed effects domain:
/// - `FuzzAccount` + downstream `total_held` exact Decimal summation
/// - `FuzzJob` host state & `ExternalProcess` generation-fenced attempt lifecycle
/// - `_Outbox_` transactional capture, FIFO claim/ack/fail/backoff/DLQ/reclaim/replay/cleanup,
///   `@secret` zero-leakage & `@pii` erasure/pseudonymization
/// - `_ScheduledTrigger_` `Spec` + `ExternalProcessTimeout` lifecycle, stalled leases,
///   `drain_due_triggers` batch claim+execute, `StaleFenceSkipped`, cancel/reclaim/cleanup
priv struct ManagedEffectsOracle {
  fault : ManagedFuzzFault
  accounts : Map[String, OracleAccount]
  account_order : Array[String]
  jobs : Map[String, OracleJob]
  job_order : Array[String]
  deleted_job_ids : Array[String]
  mut outbox : Array[OracleOutboxRow]
  triggers : Map[String, OracleTriggerRow]
  known_secrets : Array[String]
  mut next_temp_outbox_id : Int64
  mut next_temp_trigger_id : Int64
}

///|
fn ManagedEffectsOracle::new(fault : ManagedFuzzFault) -> ManagedEffectsOracle {
  {
    fault,
    accounts: Map([]),
    account_order: [],
    jobs: Map([]),
    job_order: [],
    deleted_job_ids: [],
    outbox: [],
    triggers: Map([]),
    known_secrets: [],
    next_temp_outbox_id: -1L,
    next_temp_trigger_id: -1L,
  }
}

///|
fn ManagedEffectsOracle::recompute_account_held(
  self : ManagedEffectsOracle,
  account_id : String,
) -> Unit {
  match self.accounts.get(account_id) {
    Some(acc) => {
      let mut sum = mf_dec("0.00")
      for jid in self.job_order {
        match self.jobs.get(jid) {
          Some(j) if j.account_id == account_id => sum = sum.add(j.held_credits)
          _ => ()
        }
      }
      acc.total_held = sum
    }
    None => ()
  }
}

///|
fn ManagedEffectsOracle::push_outbox(
  self : ManagedEffectsOracle,
  spec_name~ : String,
  topic~ : String,
  record_id~ : String,
  mutation_kind~ : String,
  has_old_record~ : Bool,
  account_id_ref~ : String,
  now_ms~ : Int64,
  expected_ep_fence~ : Int64? = None,
) -> Unit {
  let tid = self.next_temp_outbox_id
  self.next_temp_outbox_id = self.next_temp_outbox_id - 1L
  self.outbox.push({
    real_id: tid,
    spec_name,
    topic,
    source_record: "FuzzJob",
    record_id,
    mutation_kind,
    has_old_record,
    account_id_ref,
    expected_ep_fence,
    status: @async_computations.OutboxStatus::Pending,
    attempts: 0,
    max_retries: 1,
    retry_backoff_ms: 100L,
    lease_timeout_ms: 400L,
    available_at_ms: now_ms,
    lease_owner: None,
    lease_expires_at_ms: None,
    updated_at_ms: now_ms,
    acked_at_ms: None,
  })
}

///|
fn ManagedEffectsOracle::upsert_trigger(
  self : ManagedEffectsOracle,
  trigger_key~ : String,
  trigger_kind~ : @async_computations.ScheduledTriggerKind,
  spec_name~ : String,
  record_id~ : String,
  generation_fence~ : Int64,
  due_at_ms~ : Int64,
  now_ms~ : Int64,
) -> Unit {
  match self.triggers.get(trigger_key) {
    Some(existing) => {
      existing.generation_fence = generation_fence
      existing.due_at_ms = due_at_ms
      existing.status = @async_computations.ScheduledTriggerStatus::Pending
      existing.attempts = 0
      existing.lease_owner = None
      existing.lease_expires_at_ms = None
      existing.updated_at_ms = now_ms
      existing.fired_at_ms = None
    }
    None => {
      let tid = self.next_temp_trigger_id
      self.next_temp_trigger_id = self.next_temp_trigger_id - 1L
      self.triggers.set(trigger_key, {
        real_id: tid,
        trigger_key,
        trigger_kind,
        spec_name,
        host_entity: "FuzzJob",
        record_id,
        generation_fence,
        due_at_ms,
        status: @async_computations.ScheduledTriggerStatus::Pending,
        attempts: 0,
        lease_owner: None,
        lease_expires_at_ms: None,
        updated_at_ms: now_ms,
        fired_at_ms: None,
      })
    }
  }
}

///|
fn ManagedEffectsOracle::cancel_pending_trigger_by_key(
  self : ManagedEffectsOracle,
  trigger_key : String,
  now_ms : Int64,
) -> Unit {
  match self.triggers.get(trigger_key) {
    Some(t) if t.status == @async_computations.ScheduledTriggerStatus::Pending => {
      t.status = @async_computations.ScheduledTriggerStatus::Cancelled
      t.lease_owner = None
      t.lease_expires_at_ms = None
      t.updated_at_ms = now_ms
    }
    _ => ()
  }
}

///|
fn ManagedEffectsOracle::cancel_pending_ep_timeouts(
  self : ManagedEffectsOracle,
  record_id : String,
  now_ms : Int64,
) -> Unit {
  for _k, t in self.triggers {
    if t.trigger_kind ==
      @async_computations.ScheduledTriggerKind::ExternalProcessTimeout &&
      t.spec_name == "fuzz_render_ep" &&
      t.record_id == record_id &&
      t.status == @async_computations.ScheduledTriggerStatus::Pending {
      t.status = @async_computations.ScheduledTriggerStatus::Cancelled
      t.lease_owner = None
      t.lease_expires_at_ms = None
      t.updated_at_ms = now_ms
    }
  }
}

///|
fn ManagedEffectsOracle::on_create_account(
  self : ManagedEffectsOracle,
  id : String,
  email : String,
  api_secret : String,
) -> Unit {
  self.known_secrets.push(api_secret)
  self.accounts.set(id, { email, total_held: mf_dec("0.00"), })
  self.account_order.push(id)
}

///|
fn ManagedEffectsOracle::on_create_job(
  self : ManagedEffectsOracle,
  id : String,
  account_id : String,
  owner_note : String,
  secret_token : String,
  status : String,
  held_credits : @core.DecimalValue,
  sla_due_at : Int64?,
  sla_fence : Int64,
  now_ms : Int64,
) -> Unit {
  self.known_secrets.push(secret_token)
  let triggers_ep = status == "queued"
  let fence = if triggers_ep { 1L } else { 0L }
  self.jobs.set(id, {
    id,
    account_id,
    owner_note,
    status,
    attempt_fence: fence,
    held_credits,
    result_summary: None,
    retry_count: 0L,
    last_settled_at: None,
    sla_due_at,
    sla_fence,
    sla_escalated: 0L,
    marker_fence: 0L,
    marker_kind: None,
  })
  self.job_order.push(id)
  self.recompute_account_held(account_id)

  // Phase 2 before_commit order: OutboxEngine (Create + RSM Update + Phase 1 EP Update),
  // then ScheduledTriggerEngine, then ExternalProcessEngine.
  self.push_outbox(
    spec_name="fuzz_job_audit_outbox",
    topic="fuzz.job.audit",
    record_id=id,
    mutation_kind="create",
    has_old_record=false,
    account_id_ref=account_id,
    now_ms~,
  )
  if triggers_ep {
    // RSM draft -> queued Update
    self.push_outbox(
      spec_name="fuzz_job_audit_outbox",
      topic="fuzz.job.audit",
      record_id=id,
      mutation_kind="update",
      has_old_record=true,
      account_id_ref=account_id,
      now_ms~,
    )
    // Phase 1 ExternalProcess attempt_fence 0 -> 1 Update
    self.push_outbox(
      spec_name="fuzz_job_audit_outbox",
      topic="fuzz.job.audit",
      record_id=id,
      mutation_kind="update",
      has_old_record=true,
      account_id_ref=account_id,
      now_ms~,
    )
    if self.fault != ManagedFuzzFault::MissingOutboxCommand {
      self.push_outbox(
        spec_name="external_process:fuzz_render_ep",
        topic="fuzz.ep.render",
        record_id=id,
        mutation_kind="external_process_dispatch",
        has_old_record=false,
        account_id_ref=account_id,
        now_ms~,
        expected_ep_fence=Some(fence),
      )
    }
    self.upsert_trigger(
      trigger_key="extproc:fuzz_render_ep:" + id + ":" + fence.to_string(),
      trigger_kind=@async_computations.ScheduledTriggerKind::ExternalProcessTimeout,
      spec_name="fuzz_render_ep",
      record_id=id,
      generation_fence=fence,
      due_at_ms=now_ms + 1000L,
      now_ms~,
    )
  } else {
    // RSM draft -> draft Update initializing managed held_credits
    self.push_outbox(
      spec_name="fuzz_job_audit_outbox",
      topic="fuzz.job.audit",
      record_id=id,
      mutation_kind="update",
      has_old_record=true,
      account_id_ref=account_id,
      now_ms~,
    )
  }
  if status == "queued" {
    match sla_due_at {
      Some(due) =>
        self.upsert_trigger(
          trigger_key="spec:fuzz_job_sla:" + id,
          trigger_kind=@async_computations.ScheduledTriggerKind::Spec,
          spec_name="fuzz_job_sla",
          record_id=id,
          generation_fence=sla_fence,
          due_at_ms=due,
          now_ms~,
        )
      None => ()
    }
  }
}

///|
fn ManagedEffectsOracle::on_retry_job(
  self : ManagedEffectsOracle,
  id : String,
  held_credits : @core.DecimalValue,
  secret_token : String,
  new_sla_due_at : Int64?,
  bump_sla_fence : Bool,
  now_ms : Int64,
) -> Unit {
  let job = match self.jobs.get(id) {
    Some(j) => j
    None => return
  }
  self.known_secrets.push(secret_token)
  let old_matches_sla = job.status == "queued" && job.sla_due_at is Some(_)
  let old_due = job.sla_due_at
  let old_sla_fence = job.sla_fence

  job.status = "queued"
  job.held_credits = held_credits
  job.sla_due_at = new_sla_due_at
  if bump_sla_fence {
    job.sla_fence = job.sla_fence + 1L
  }
  // Phase 1 ExternalProcess always triggers on `RetryFuzzJob` (`trigger_interaction_names`)
  job.attempt_fence = job.attempt_fence + 1L
  let new_fence = job.attempt_fence
  self.recompute_account_held(job.account_id)

  // OutboxEngine emits Update #1 (action) and Update #2 (Phase 1 fence bump)
  self.push_outbox(
    spec_name="fuzz_job_audit_outbox",
    topic="fuzz.job.audit",
    record_id=id,
    mutation_kind="update",
    has_old_record=true,
    account_id_ref=job.account_id,
    now_ms~,
  )
  self.push_outbox(
    spec_name="fuzz_job_audit_outbox",
    topic="fuzz.job.audit",
    record_id=id,
    mutation_kind="update",
    has_old_record=true,
    account_id_ref=job.account_id,
    now_ms~,
  )

  // ScheduledTriggerEngine evaluates Spec trigger on Update #1
  let sla_key = "spec:fuzz_job_sla:" + id
  match job.sla_due_at {
    None => self.cancel_pending_trigger_by_key(sla_key, now_ms)
    Some(cur_due) => {
      let existing_is_absent_or_cancelled = match self.triggers.get(sla_key) {
        None => true
        Some(t) =>
          t.status == @async_computations.ScheduledTriggerStatus::Cancelled
      }
      if !old_matches_sla ||
        old_due != Some(cur_due) ||
        old_sla_fence != job.sla_fence ||
        existing_is_absent_or_cancelled {
        self.upsert_trigger(
          trigger_key=sla_key,
          trigger_kind=@async_computations.ScheduledTriggerKind::Spec,
          spec_name="fuzz_job_sla",
          record_id=id,
          generation_fence=job.sla_fence,
          due_at_ms=cur_due,
          now_ms~,
        )
      }
    }
  }

  // ExternalProcessEngine Phase 2: write command, cancel prior pending timeouts, register new timeout
  if self.fault != ManagedFuzzFault::MissingOutboxCommand {
    self.push_outbox(
      spec_name="external_process:fuzz_render_ep",
      topic="fuzz.ep.render",
      record_id=id,
      mutation_kind="external_process_dispatch",
      has_old_record=false,
      account_id_ref=job.account_id,
      now_ms~,
      expected_ep_fence=Some(new_fence),
    )
  }
  if self.fault != ManagedFuzzFault::RetriggerMissingOldTimeoutCancel {
    self.cancel_pending_ep_timeouts(id, now_ms)
  }
  self.upsert_trigger(
    trigger_key="extproc:fuzz_render_ep:" + id + ":" + new_fence.to_string(),
    trigger_kind=@async_computations.ScheduledTriggerKind::ExternalProcessTimeout,
    spec_name="fuzz_render_ep",
    record_id=id,
    generation_fence=new_fence,
    due_at_ms=now_ms + 1000L,
    now_ms~,
  )
}

///|
fn ManagedEffectsOracle::on_cancel_job_direct(
  self : ManagedEffectsOracle,
  id : String,
  now_ms : Int64,
) -> Unit {
  let job = match self.jobs.get(id) {
    Some(j) => j
    None => return
  }
  if job.status == "cancelled" {
    return
  }
  job.status = "cancelled"
  job.held_credits = mf_dec("0.00")
  self.recompute_account_held(job.account_id)

  self.push_outbox(
    spec_name="fuzz_job_audit_outbox",
    topic="fuzz.job.audit",
    record_id=id,
    mutation_kind="update",
    has_old_record=true,
    account_id_ref=job.account_id,
    now_ms~,
  )
  self.cancel_pending_trigger_by_key("spec:fuzz_job_sla:" + id, now_ms)
  self.cancel_pending_ep_timeouts(id, now_ms)
}

///|
fn ManagedEffectsOracle::on_update_job_sla(
  self : ManagedEffectsOracle,
  id : String,
  new_sla_due_at : Int64?,
  now_ms : Int64,
) -> Unit {
  let job = match self.jobs.get(id) {
    Some(j) => j
    None => return
  }
  job.sla_fence = job.sla_fence + 1L
  job.sla_due_at = new_sla_due_at

  self.push_outbox(
    spec_name="fuzz_job_audit_outbox",
    topic="fuzz.job.audit",
    record_id=id,
    mutation_kind="update",
    has_old_record=true,
    account_id_ref=job.account_id,
    now_ms~,
  )
  let sla_key = "spec:fuzz_job_sla:" + id
  if job.status == "queued" {
    match new_sla_due_at {
      Some(due) =>
        self.upsert_trigger(
          trigger_key=sla_key,
          trigger_kind=@async_computations.ScheduledTriggerKind::Spec,
          spec_name="fuzz_job_sla",
          record_id=id,
          generation_fence=job.sla_fence,
          due_at_ms=due,
          now_ms~,
        )
      None => self.cancel_pending_trigger_by_key(sla_key, now_ms)
    }
  } else {
    self.cancel_pending_trigger_by_key(sla_key, now_ms)
  }
}

///|
fn ManagedEffectsOracle::on_delete_job(
  self : ManagedEffectsOracle,
  id : String,
  now_ms : Int64,
) -> Unit {
  let job = match self.jobs.get(id) {
    Some(j) => j
    None => return
  }
  self.jobs.remove(id)
  let next_order : Array[String] = []
  for jid in self.job_order {
    if jid != id {
      next_order.push(jid)
    }
  }
  self.job_order.clear()
  for jid in next_order {
    self.job_order.push(jid)
  }
  self.deleted_job_ids.push(id)
  self.recompute_account_held(job.account_id)

  self.push_outbox(
    spec_name="fuzz_job_audit_outbox",
    topic="fuzz.job.audit",
    record_id=id,
    mutation_kind="delete",
    has_old_record=true,
    account_id_ref=job.account_id,
    now_ms~,
  )
  self.cancel_pending_trigger_by_key("spec:fuzz_job_sla:" + id, now_ms)
  self.cancel_pending_ep_timeouts(id, now_ms)
}

///|
priv enum OracleSettleResult {
  Applied
  StaleAttemptIgnored(Int64?)
  AlreadySettled
  HostNotFound
}

///|
fn ManagedEffectsOracle::on_settle_external_process(
  self : ManagedEffectsOracle,
  record_id : String,
  attempt_fence : Int64,
  outcome : @async_computations.ExternalProcessOutcome,
  now_ms : Int64,
  from_timeout_trigger~ : Bool = false,
) -> OracleSettleResult {
  let job = match self.jobs.get(record_id) {
    Some(j) => j
    None => return OracleSettleResult::HostNotFound
  }
  let cur_fence = job.attempt_fence
  if attempt_fence <= 0L || attempt_fence != cur_fence {
    if self.fault != ManagedFuzzFault::SkipAttemptFenceCheck {
      return OracleSettleResult::StaleAttemptIgnored(Some(cur_fence))
    }
  }

  let is_terminal_marker = job.marker_fence == cur_fence &&
    (match job.marker_kind {
      Some(k) => k != "started"
      None => false
    })
  let is_started_marker = job.marker_fence == cur_fence &&
    job.marker_kind == Some("started")

  let left_inflight = job.status != "queued" && job.status != "running"
  let already_settled = is_terminal_marker ||
    left_inflight ||
    (
      outcome == @async_computations.ExternalProcessOutcome::Started &&
      is_started_marker
    )
  if already_settled {
    if self.fault != ManagedFuzzFault::OverwriteTerminalOrCancelledState {
      return OracleSettleResult::AlreadySettled
    }
  }

  // Apply outcome patches (unless SkipPatchApplication fault is injected)
  let old_status = job.status
  if self.fault != ManagedFuzzFault::SkipPatchApplication {
    match outcome {
      @async_computations.ExternalProcessOutcome::Started =>
        job.status = "running"
      @async_computations.ExternalProcessOutcome::Completed(fields) => {
        job.status = "completed"
        job.held_credits = mf_dec("0.00")
        match fields.get("summary") {
          Some(Json::String(s)) => job.result_summary = Some(s)
          _ => job.result_summary = None
        }
        job.last_settled_at = Some(now_ms)
      }
      @async_computations.ExternalProcessOutcome::Failed(fields) => {
        job.status = "failed"
        job.held_credits = mf_dec("0.00")
        match fields.get("reason") {
          Some(Json::String(s)) => job.result_summary = Some(s)
          _ => job.result_summary = None
        }
        job.retry_count = job.retry_count + 1L
        job.last_settled_at = Some(now_ms)
      }
      @async_computations.ExternalProcessOutcome::Cancelled => {
        job.status = "cancelled"
        job.held_credits = mf_dec("0.00")
        job.last_settled_at = Some(now_ms)
      }
      @async_computations.ExternalProcessOutcome::Expired => {
        job.status = "expired"
        job.held_credits = mf_dec("0.00")
        job.retry_count = job.retry_count + 1L
        job.last_settled_at = Some(now_ms)
      }
    }
    self.recompute_account_held(job.account_id)
  }

  // Record settlement marker
  job.marker_fence = attempt_fence
  job.marker_kind = Some(outcome.to_kind_string())

  // Cascading `job_audit_outbox` Update entry
  self.push_outbox(
    spec_name="fuzz_job_audit_outbox",
    topic="fuzz.job.audit",
    record_id~,
    mutation_kind="update",
    has_old_record=true,
    account_id_ref=job.account_id,
    now_ms~,
  )

  // Leaving `"queued"` cancels any `Pending` SLA spec trigger
  if old_status == "queued" && job.status != "queued" {
    self.cancel_pending_trigger_by_key("spec:fuzz_job_sla:" + record_id, now_ms)
  }
  // Terminal settlement cancels any `Pending` EP timeout triggers (note: when fired from
  // `drain_due_triggers`, the firing timeout row is currently `Leased`, not `Pending`).
  if outcome.is_terminal() && !from_timeout_trigger {
    self.cancel_pending_ep_timeouts(record_id, now_ms)
  } else if outcome.is_terminal() && from_timeout_trigger {
    // Any other pending EP timeout rows for the same host (if any) are also cancelled
    self.cancel_pending_ep_timeouts(record_id, now_ms)
  }

  OracleSettleResult::Applied
}

///|
fn ManagedEffectsOracle::claim_outbox_batch(
  self : ManagedEffectsOracle,
  lease_owner : String,
  topic : String?,
  limit : Int32,
  lease_timeout_ms : Int64?,
  now_ms : Int64,
) -> Array[Int64] {
  if limit <= 0 {
    return []
  }
  let eligible_indices : Array[Int32] = []
  for i = 0; i < self.outbox.length(); i = i + 1 {
    let row = self.outbox[i]
    let topic_ok = match topic {
      Some(t) => row.topic == t
      None => true
    }
    if !topic_ok {
      continue
    }
    let is_pending_ready = row.status ==
      @async_computations.OutboxStatus::Pending &&
      row.available_at_ms <= now_ms
    let is_lease_expired = self.fault !=
      ManagedFuzzFault::ExpiredLeaseNotReclaimed &&
      row.status == @async_computations.OutboxStatus::Leased &&
      (match row.lease_expires_at_ms {
        Some(exp) => exp <= now_ms
        None => false
      })
    if is_pending_ready || is_lease_expired {
      eligible_indices.push(i)
    }
  }
  // Sort eligible by `(available_at_ms ASC, real_id ASC)`
  let n = eligible_indices.length()
  for i = 1; i < n; i = i + 1 {
    let cur = eligible_indices[i]
    let mut j = i - 1
    while j >= 0 {
      let a = self.outbox[eligible_indices[j]]
      let b = self.outbox[cur]
      let greater = a.available_at_ms > b.available_at_ms ||
        (a.available_at_ms == b.available_at_ms && a.real_id > b.real_id)
      if greater {
        eligible_indices[j + 1] = eligible_indices[j]
        j = j - 1
      } else {
        break
      }
    }
    eligible_indices[j + 1] = cur
  }
  let claimed_ids : Array[Int64] = []
  let take = if n < limit { n } else { limit }
  for k = 0; k < take; k = k + 1 {
    let row = self.outbox[eligible_indices[k]]
    let dur = lease_timeout_ms.unwrap_or(row.lease_timeout_ms)
    row.status = @async_computations.OutboxStatus::Leased
    row.lease_owner = Some(lease_owner)
    row.lease_expires_at_ms = Some(now_ms + dur)
    row.updated_at_ms = now_ms
    claimed_ids.push(row.real_id)
  }
  claimed_ids
}

///|
fn ManagedEffectsOracle::ack_outbox(
  self : ManagedEffectsOracle,
  entry_id : Int64,
  lease_owner : String,
  now_ms : Int64,
) -> Bool {
  for row in self.outbox {
    if row.real_id == entry_id {
      let lease_valid = match row.lease_expires_at_ms {
        Some(exp) => exp > now_ms
        None => true
      }
      if row.status == @async_computations.OutboxStatus::Leased &&
        row.lease_owner == Some(lease_owner) &&
        lease_valid {
        row.status = @async_computations.OutboxStatus::Acked
        row.lease_owner = None
        row.lease_expires_at_ms = None
        row.acked_at_ms = Some(now_ms)
        row.updated_at_ms = now_ms
        return true
      }
      return false
    }
  }
  false
}

///|
priv enum OracleOutboxFailKind {
  ScheduledRetry(Int32, Int64)
  MovedToDeadLetter(Int32)
  LeaseLost
}

///|
fn ManagedEffectsOracle::fail_outbox(
  self : ManagedEffectsOracle,
  entry_id : Int64,
  lease_owner : String,
  now_ms : Int64,
) -> OracleOutboxFailKind {
  for row in self.outbox {
    if row.real_id == entry_id {
      let lease_valid = match row.lease_expires_at_ms {
        Some(exp) => exp > now_ms
        None => true
      }
      if row.status != @async_computations.OutboxStatus::Leased ||
        row.lease_owner != Some(lease_owner) ||
        !lease_valid {
        return OracleOutboxFailKind::LeaseLost
      }
      let new_attempts = row.attempts + 1
      row.attempts = new_attempts
      row.lease_owner = None
      row.lease_expires_at_ms = None
      row.updated_at_ms = now_ms
      if new_attempts > row.max_retries {
        row.status = @async_computations.OutboxStatus::DeadLetter
        return OracleOutboxFailKind::MovedToDeadLetter(new_attempts)
      } else {
        let next_avail = now_ms +
          mf_compute_backoff_ms(row.retry_backoff_ms, new_attempts)
        row.status = @async_computations.OutboxStatus::Pending
        row.available_at_ms = next_avail
        return OracleOutboxFailKind::ScheduledRetry(new_attempts, next_avail)
      }
    }
  }
  OracleOutboxFailKind::LeaseLost
}

///|
fn ManagedEffectsOracle::reclaim_outbox_leases(
  self : ManagedEffectsOracle,
  topic : String?,
  now_ms : Int64,
) -> Int64 {
  if self.fault == ManagedFuzzFault::ExpiredLeaseNotReclaimed {
    return 0L
  }
  let mut count = 0L
  for row in self.outbox {
    let topic_ok = match topic {
      Some(t) => row.topic == t
      None => true
    }
    if topic_ok &&
      row.status == @async_computations.OutboxStatus::Leased &&
      (match row.lease_expires_at_ms {
        Some(exp) => exp <= now_ms
        None => false
      }) {
      row.status = @async_computations.OutboxStatus::Pending
      row.lease_owner = None
      row.lease_expires_at_ms = None
      row.available_at_ms = now_ms
      row.updated_at_ms = now_ms
      count = count + 1L
    }
  }
  count
}

///|
fn ManagedEffectsOracle::replay_outbox_dead_letters(
  self : ManagedEffectsOracle,
  entry_ids : Array[Int64]?,
  topic : String?,
  now_ms : Int64,
) -> Int64 {
  let mut count = 0L
  for row in self.outbox {
    if row.status != @async_computations.OutboxStatus::DeadLetter {
      continue
    }
    let topic_ok = match topic {
      Some(t) => row.topic == t
      None => true
    }
    let id_ok = match entry_ids {
      Some(ids) => ids.contains(row.real_id)
      None => true
    }
    if topic_ok && id_ok {
      row.status = @async_computations.OutboxStatus::Pending
      row.attempts = 0
      row.available_at_ms = now_ms
      row.lease_owner = None
      row.lease_expires_at_ms = None
      row.updated_at_ms = now_ms
      count = count + 1L
    }
  }
  count
}

///|
fn ManagedEffectsOracle::cleanup_outbox_terminal(
  self : ManagedEffectsOracle,
  statuses : Array[@async_computations.OutboxStatus],
  older_than_ms : Int64?,
  topic : String?,
  now_ms : Int64,
) -> Int64 {
  let kept : Array[OracleOutboxRow] = []
  let mut removed = 0L
  for row in self.outbox {
    let status_hit = statuses.contains(row.status)
    let topic_hit = match topic {
      Some(t) => row.topic == t
      None => true
    }
    let age_hit = match older_than_ms {
      Some(age) => row.updated_at_ms <= now_ms - age
      None => true
    }
    if status_hit && topic_hit && age_hit {
      removed = removed + 1L
    } else {
      kept.push(row)
    }
  }
  self.outbox = kept
  removed
}

///|
priv enum OracleDrainKind {
  Fired(String)
  StaleFenceSkipped(String)
}

///|
fn ManagedEffectsOracle::drain_due_triggers(
  self : ManagedEffectsOracle,
  limit : Int32,
  lease_owner : String,
  lease_timeout_ms : Int64,
  now_ms : Int64,
) -> Array[OracleDrainKind] {
  if limit <= 0 {
    return []
  }
  // Phase 1: batch claim due `Pending` or expired `Leased` triggers in `(due_at_ms ASC, real_id ASC)` order
  let candidates : Array[OracleTriggerRow] = []
  for _k, t in self.triggers {
    let is_pending_due = t.status ==
      @async_computations.ScheduledTriggerStatus::Pending &&
      t.due_at_ms <= now_ms
    let is_lease_expired = self.fault !=
      ManagedFuzzFault::ExpiredLeaseNotReclaimed &&
      t.status == @async_computations.ScheduledTriggerStatus::Leased &&
      (match t.lease_expires_at_ms {
        Some(exp) => exp <= now_ms
        None => false
      })
    if is_pending_due || is_lease_expired {
      candidates.push(t)
    }
  }
  let n = candidates.length()
  for i = 1; i < n; i = i + 1 {
    let cur = candidates[i]
    let mut j = i - 1
    while j >= 0 {
      let a = candidates[j]
      let greater = a.due_at_ms > cur.due_at_ms ||
        (a.due_at_ms == cur.due_at_ms && a.real_id > cur.real_id)
      if greater {
        candidates[j + 1] = candidates[j]
        j = j - 1
      } else {
        break
      }
    }
    candidates[j + 1] = cur
  }
  let claimed : Array[OracleTriggerRow] = []
  let take = if n < limit { n } else { limit }
  for k = 0; k < take; k = k + 1 {
    let t = candidates[k]
    t.status = @async_computations.ScheduledTriggerStatus::Leased
    t.lease_owner = Some(lease_owner)
    t.lease_expires_at_ms = Some(now_ms + lease_timeout_ms)
    t.updated_at_ms = now_ms
    claimed.push(t)
  }

  // Phase 2: execute each claimed trigger in FIFO order
  let outcomes : Array[OracleDrainKind] = []
  for t in claimed {
    match t.trigger_kind {
      @async_computations.ScheduledTriggerKind::Spec => {
        let host_opt = self.jobs.get(t.record_id)
        match host_opt {
          None => {
            t.status = @async_computations.ScheduledTriggerStatus::StaleFenceSkipped
            t.lease_owner = None
            t.lease_expires_at_ms = None
            t.updated_at_ms = now_ms
            t.fired_at_ms = None
            outcomes.push(OracleDrainKind::StaleFenceSkipped(t.trigger_key))
          }
          Some(job) => {
            let valid = job.sla_fence == t.generation_fence &&
              job.status == "queued" &&
              job.sla_due_at is Some(_)
            if !valid {
              t.status = @async_computations.ScheduledTriggerStatus::StaleFenceSkipped
              t.lease_owner = None
              t.lease_expires_at_ms = None
              t.updated_at_ms = now_ms
              t.fired_at_ms = None
              outcomes.push(OracleDrainKind::StaleFenceSkipped(t.trigger_key))
            } else {
              if self.fault != ManagedFuzzFault::SkipPatchApplication {
                job.sla_escalated = job.sla_escalated + 1L
              }
              t.status = @async_computations.ScheduledTriggerStatus::Fired
              t.lease_owner = None
              t.lease_expires_at_ms = None
              t.updated_at_ms = now_ms
              t.fired_at_ms = Some(now_ms)
              self.push_outbox(
                spec_name="fuzz_job_audit_outbox",
                topic="fuzz.job.audit",
                record_id=job.id,
                mutation_kind="update",
                has_old_record=true,
                account_id_ref=job.account_id,
                now_ms~,
              )
              outcomes.push(OracleDrainKind::Fired(t.trigger_key))
            }
          }
        }
      }
      @async_computations.ScheduledTriggerKind::ExternalProcessTimeout =>
        match
          self.on_settle_external_process(
            t.record_id,
            t.generation_fence,
            @async_computations.ExternalProcessOutcome::Expired,
            now_ms,
            from_timeout_trigger=true,
          ) {
          OracleSettleResult::Applied => {
            t.status = @async_computations.ScheduledTriggerStatus::Fired
            t.lease_owner = None
            t.lease_expires_at_ms = None
            t.updated_at_ms = now_ms
            t.fired_at_ms = Some(now_ms)
            outcomes.push(OracleDrainKind::Fired(t.trigger_key))
          }
          OracleSettleResult::StaleAttemptIgnored(_)
          | OracleSettleResult::AlreadySettled
          | OracleSettleResult::HostNotFound => {
            t.status = @async_computations.ScheduledTriggerStatus::StaleFenceSkipped
            t.lease_owner = None
            t.lease_expires_at_ms = None
            t.updated_at_ms = now_ms
            t.fired_at_ms = None
            outcomes.push(OracleDrainKind::StaleFenceSkipped(t.trigger_key))
          }
        }
      @async_computations.ScheduledTriggerKind::RealTime =>
        outcomes.push(OracleDrainKind::StaleFenceSkipped(t.trigger_key))
    }
  }
  outcomes
}

///|
fn ManagedEffectsOracle::reclaim_trigger_leases(
  self : ManagedEffectsOracle,
  now_ms : Int64,
) -> Int64 {
  if self.fault == ManagedFuzzFault::ExpiredLeaseNotReclaimed {
    return 0L
  }
  let mut count = 0L
  for _k, t in self.triggers {
    if t.status == @async_computations.ScheduledTriggerStatus::Leased &&
      (match t.lease_expires_at_ms {
        Some(exp) => exp <= now_ms
        None => false
      }) {
      t.status = @async_computations.ScheduledTriggerStatus::Pending
      t.lease_owner = None
      t.lease_expires_at_ms = None
      t.updated_at_ms = now_ms
      count = count + 1L
    }
  }
  count
}

///|
fn ManagedEffectsOracle::cancel_trigger(
  self : ManagedEffectsOracle,
  trigger_key : String,
  now_ms : Int64,
) -> Bool {
  match self.triggers.get(trigger_key) {
    Some(t) if t.status == @async_computations.ScheduledTriggerStatus::Pending => {
      t.status = @async_computations.ScheduledTriggerStatus::Cancelled
      t.lease_owner = None
      t.lease_expires_at_ms = None
      t.updated_at_ms = now_ms
      true
    }
    _ => false
  }
}

///|
fn ManagedEffectsOracle::cleanup_terminal_triggers(
  self : ManagedEffectsOracle,
  statuses : Array[@async_computations.ScheduledTriggerStatus],
  older_than_ms : Int64?,
  now_ms : Int64,
) -> Int64 {
  let remove_keys : Array[String] = []
  for k, t in self.triggers {
    let status_hit = statuses.contains(t.status)
    let age_hit = match older_than_ms {
      Some(age) => t.updated_at_ms <= now_ms - age
      None => true
    }
    if status_hit && age_hit {
      remove_keys.push(k)
    }
  }
  for k in remove_keys {
    self.triggers.remove(k)
  }
  remove_keys.length().to_int64()
}

///|
fn mf_field_str(rec : @storage.Record, key : String) -> String {
  match rec.get(key) {
    Some(@driver.SqlValue::Text(s)) => s
    _ => ""
  }
}

///|
fn mf_field_str_opt(rec : @storage.Record, key : String) -> String? {
  match rec.get(key) {
    Some(@driver.SqlValue::Text(s)) => Some(s)
    _ => None
  }
}

///|
fn mf_field_int(rec : @storage.Record, key : String) -> Int64 {
  match rec.get(key) {
    Some(@driver.SqlValue::Int(i)) => i
    _ => 0L
  }
}

///|
fn mf_field_int_opt(rec : @storage.Record, key : String) -> Int64? {
  match rec.get(key) {
    Some(@driver.SqlValue::Int(i)) => Some(i)
    _ => None
  }
}

///|
fn mf_field_dec(rec : @storage.Record, key : String) -> @core.DecimalValue {
  match rec.get(key) {
    Some(@driver.SqlValue::Decimal(d)) => d
    _ => mf_dec("0.00")
  }
}

///|
async fn mf_reset_pg_schema(pg : &@driver.DatabaseDriver) -> Unit {
  let _ = pg.execute("DROP SCHEMA IF EXISTS public CASCADE", [])
  let _ = pg.execute("CREATE SCHEMA public", [])
}

///|
async fn run_managed_effects_fuzz_seed(
  db_label : String,
  driver : &@driver.DatabaseDriver,
  seed : Int32,
  ops_count : Int32,
  fault : ManagedFuzzFault,
  cov : ManagedFuzzCoverage,
) -> Int32 {
  let rng = ManagedFuzzRng::new(seed)
  let clock = @runtime.ManualClock::new(initial_ms=100_000L)
  let schema = build_managed_effects_fuzz_schema()
  let registry = @runtime.ComputationRegistry::new()
  let sum_handle = FuzzAccountHeldSummationHandle::new()
  registry.register_factory("Custom", fn(
    id,
    _target,
    spec,
  ) raise @runtime.RuntimeError {
    match spec {
      @core.ComputationSpec::Custom(cc) if cc.name == "fuzz_account_total_held" =>
        (sum_handle : &@runtime.ComputationHandle)
      _ => raise @runtime.RuntimeError::Unsupported("unknown custom " + id)
    }
  })
  registry.register_factory("RecordStateMachine", fn(
    id,
    _target,
    spec,
  ) raise @runtime.RuntimeError {
    match spec {
      @core.ComputationSpec::RecordStateMachine(rsm) =>
        (FuzzJobRsmHandle::new(id, rsm) : &@runtime.ComputationHandle)
      _ => raise @runtime.RuntimeError::Unsupported("not rsm " + id)
    }
  })
  let controller = @runtime.Controller::new(schema, driver, clock~, registry~)
  let outbox = @async_computations.OutboxEngine::new(schema, clock~)
  let triggers = @async_computations.ScheduledTriggerEngine::new(
    schema,
    clock~,
    lease_timeout_ms=400L,
    max_retries=2,
    retry_backoff_ms=100L,
  )
  let ep = @async_computations.ExternalProcessEngine::new(
    schema,
    clock~,
    outbox_max_retries=1,
    outbox_retry_backoff_ms=100L,
    outbox_lease_timeout_ms=400L,
  )
  outbox.attach(controller)
  triggers.attach(controller)
  ep.attach(controller)

  // Register interaction actions
  controller.register_action("CreateFuzzAccount", async fn(actx, ictx) {
    let id = match ictx.payload.get("id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let email = match ictx.payload.get("email") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let api_secret = match ictx.payload.get("api_secret") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let _ = actx.create_fact(
      "FuzzAccount",
      Map([
        ("id", @driver.SqlValue::Text(id)),
        ("email", @driver.SqlValue::Text(email)),
        ("api_secret", @driver.SqlValue::Text(api_secret)),
      ]),
    )
  })

  let create_job_action = async fn(
    actx : @runtime.ActionWriteContext,
    ictx : @runtime.InteractionContext,
  ) -> Unit {
    let id = match ictx.payload.get("id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let account_id = match ictx.payload.get("account_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let owner_note = match ictx.payload.get("owner_note") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let _ = actx.create_fact(
      "FuzzJob",
      Map([
        ("id", @driver.SqlValue::Text(id)),
        ("account_id", @driver.SqlValue::Text(account_id)),
        ("owner_note", @driver.SqlValue::Text(owner_note)),
      ]),
    )
  }
  controller.register_action("CreateFuzzJobQueued", create_job_action)
  controller.register_action("CreateFuzzJobDraft", create_job_action)

  controller.register_action("CreateFuzzJobRollback", async fn(actx, ictx) {
    let id = match ictx.payload.get("id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let account_id = match ictx.payload.get("account_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let _ = actx.create_fact(
      "FuzzJob",
      Map([
        ("id", @driver.SqlValue::Text(id)),
        ("account_id", @driver.SqlValue::Text(account_id)),
        ("owner_note", @driver.SqlValue::Text("rollback-note-" + id)),
      ]),
    )
  })
  // Fail in `after_dispatch` (AFTER RSM draft->queued, Summation, AND Phase 1 attempt_fence bump!)
  // to verify full SQL rollback atomicity and zero pending_by_tx leakage across transactions.
  controller.register_after_dispatch("CreateFuzzJobRollback", fn(
    _after_ctx,
  ) raise {
    raise @runtime.RuntimeError::ActionFailed(
      interaction="CreateFuzzJobRollback",
      message="intentional post-phase1 rollback",
    )
  })

  // RetryFuzzJob & CancelFuzzJobDirect are driven atomically by `FuzzJobRsmHandle`
  controller.register_action("RetryFuzzJob", fn(_actx, _ictx) { () })
  controller.register_action("CancelFuzzJobDirect", fn(_actx, _ictx) { () })

  // The SLA columns are owned by `FuzzJobRsmHandle`, which applies the update.
  controller.register_action("UpdateFuzzJobSla", fn(_actx, _ictx) { () })

  controller.register_action("DeleteFuzzJob", async fn(actx, ictx) {
    let id = match ictx.payload.get("id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let _ = actx.delete_fact(
      "FuzzJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(id)),
    )
  })

  controller.setup()

  let oracle = ManagedEffectsOracle::new(fault)
  let op_log : Array[String] = []
  let mut next_job_seq = 0

  // Helper: sync newly inserted DB IDs into oracle rows (`real_id < 0`)
  let sync_new_ids = async fn(step : Int32, op_label : String) -> Unit {
    let db_outbox = outbox.list_entries(driver)
    if db_outbox.length() != oracle.outbox.length() {
      mf_fail(
        db_label,
        seed,
        step,
        fault,
        op_label +
        ": outbox row count mismatch DB=" +
        db_outbox.length().to_string() +
        " vs oracle=" +
        oracle.outbox.length().to_string(),
        op_log,
      )
    }
    for i = 0; i < oracle.outbox.length(); i = i + 1 {
      if oracle.outbox[i].real_id < 0L {
        oracle.outbox[i].real_id = db_outbox[i].id
      }
    }
    let db_triggers = triggers.list_triggers(driver)
    for dt in db_triggers {
      match oracle.triggers.get(dt.trigger_key) {
        Some(ot) if ot.real_id < 0L => ot.real_id = dt.id
        _ => ()
      }
    }
  }

  // Full per-step DB <-> Oracle reconciliation across Accounts, Jobs, _Outbox_, _ScheduledTrigger_, and @secret
  let reconcile_all = async fn(step : Int32, op_label : String) -> Unit {
    sync_new_ids(step, op_label)

    // 1. Reconcile FuzzAccount rows (including downstream Summation `total_held`)
    let db_accounts = controller
      .storage(@kernel.Cap::mint())
      .find(driver, "FuzzAccount")
    if db_accounts.length() != oracle.accounts.length() {
      mf_fail(
        db_label,
        seed,
        step,
        fault,
        op_label +
        ": FuzzAccount count mismatch DB=" +
        db_accounts.length().to_string() +
        " vs oracle=" +
        oracle.accounts.length().to_string(),
        op_log,
      )
    }
    for rec in db_accounts {
      let aid = mf_field_str(rec, "id")
      let oa = match oracle.accounts.get(aid) {
        Some(a) => a
        None => {
          mf_fail(
            db_label,
            seed,
            step,
            fault,
            op_label + ": unexpected FuzzAccount in DB: " + aid,
            op_log,
          )
          return
        }
      }
      let db_email = mf_field_str(rec, "email")
      let db_held = mf_field_dec(rec, "total_held")
      if db_email != oa.email {
        mf_fail(
          db_label,
          seed,
          step,
          fault,
          op_label +
          ": FuzzAccount(" +
          aid +
          ").email DB=" +
          db_email +
          " vs oracle=" +
          oa.email,
          op_log,
        )
      }
      if db_held != oa.total_held {
        mf_fail(
          db_label,
          seed,
          step,
          fault,
          op_label +
          ": Account.total_held mismatch for " +
          aid +
          " DB=" +
          db_held.to_string() +
          " vs oracle=" +
          oa.total_held.to_string(),
          op_log,
        )
      }
    }

    // 2. Reconcile FuzzJob rows field-by-field
    let db_jobs = controller
      .storage(@kernel.Cap::mint())
      .find(driver, "FuzzJob")
    if db_jobs.length() != oracle.jobs.length() {
      mf_fail(
        db_label,
        seed,
        step,
        fault,
        op_label +
        ": FuzzJob count mismatch DB=" +
        db_jobs.length().to_string() +
        " vs oracle=" +
        oracle.jobs.length().to_string(),
        op_log,
      )
    }
    for rec in db_jobs {
      let jid = mf_field_str(rec, "id")
      let oj = match oracle.jobs.get(jid) {
        Some(j) => j
        None => {
          mf_fail(
            db_label,
            seed,
            step,
            fault,
            op_label + ": unexpected FuzzJob in DB: " + jid,
            op_log,
          )
          return
        }
      }
      if mf_field_str(rec, "account_id") != oj.account_id ||
        mf_field_str(rec, "owner_note") != oj.owner_note ||
        mf_field_str(rec, "status") != oj.status ||
        mf_field_int(rec, "attempt_fence") != oj.attempt_fence ||
        mf_field_dec(rec, "held_credits") != oj.held_credits ||
        mf_field_str_opt(rec, "result_summary") != oj.result_summary ||
        mf_field_int(rec, "retry_count") != oj.retry_count ||
        mf_field_int_opt(rec, "last_settled_at") != oj.last_settled_at ||
        mf_field_int_opt(rec, "sla_due_at") != oj.sla_due_at ||
        mf_field_int(rec, "sla_fence") != oj.sla_fence ||
        mf_field_int(rec, "sla_escalated") != oj.sla_escalated {
        mf_fail(
          db_label,
          seed,
          step,
          fault,
          op_label +
          ": host field mismatch for FuzzJob(" +
          jid +
          ") DB(status=" +
          mf_field_str(rec, "status") +
          ",fence=" +
          mf_field_int(rec, "attempt_fence").to_string() +
          ",held=" +
          mf_field_dec(rec, "held_credits").to_string() +
          ",retries=" +
          mf_field_int(rec, "retry_count").to_string() +
          ",sla_esc=" +
          mf_field_int(rec, "sla_escalated").to_string() +
          ") vs oracle(status=" +
          oj.status +
          ",fence=" +
          oj.attempt_fence.to_string() +
          ",held=" +
          oj.held_credits.to_string() +
          ",retries=" +
          oj.retry_count.to_string() +
          ",sla_esc=" +
          oj.sla_escalated.to_string() +
          ")",
          op_log,
        )
      }
    }

    // 3. Reconcile `_Outbox_` rows + strict `@secret` zero-leakage invariant
    let db_outbox = outbox.list_entries(driver)
    if db_outbox.length() != oracle.outbox.length() {
      mf_fail(
        db_label,
        seed,
        step,
        fault,
        op_label +
        ": outbox row count mismatch DB=" +
        db_outbox.length().to_string() +
        " vs oracle=" +
        oracle.outbox.length().to_string(),
        op_log,
      )
    }
    for i = 0; i < db_outbox.length(); i = i + 1 {
      let de = db_outbox[i]
      let oe = oracle.outbox[i]
      if de.id != oe.real_id ||
        de.spec_name != oe.spec_name ||
        de.topic != oe.topic ||
        de.source_record != oe.source_record ||
        de.record_id != oe.record_id ||
        de.mutation_kind != oe.mutation_kind ||
        de.status != oe.status ||
        de.attempts != oe.attempts ||
        de.max_retries != oe.max_retries ||
        de.available_at_ms != oe.available_at_ms ||
        de.lease_owner != oe.lease_owner ||
        de.lease_expires_at_ms != oe.lease_expires_at_ms ||
        de.acked_at_ms != oe.acked_at_ms ||
        (de.old_record is Some(_)) != oe.has_old_record {
        mf_fail(
          db_label,
          seed,
          step,
          fault,
          op_label +
          ": outbox entry mismatch idx=" +
          i.to_string() +
          " id=" +
          de.id.to_string() +
          " DB(topic=" +
          de.topic +
          ",status=" +
          de.status.to_db_string() +
          ",att=" +
          de.attempts.to_string() +
          ",avail=" +
          de.available_at_ms.to_string() +
          ",owner=" +
          de.lease_owner.unwrap_or("none") +
          ") vs oracle(topic=" +
          oe.topic +
          ",status=" +
          oe.status.to_db_string() +
          ",att=" +
          oe.attempts.to_string() +
          ",avail=" +
          oe.available_at_ms.to_string() +
          ",owner=" +
          oe.lease_owner.unwrap_or("none") +
          ")",
          op_log,
        )
      }
      match oe.expected_ep_fence {
        Some(exp_f) =>
          match de.payload {
            Json::Object(obj) => {
              let p_ok = obj.get("process_name") ==
                Some(Json::string("fuzz_render_ep")) &&
                obj.get("record_id") == Some(Json::string(oe.record_id)) &&
                (match obj.get("attempt_fence") {
                  Some(Json::Number(n, ..)) => n.to_int64() == exp_f
                  _ => false
                })
              if !p_ok {
                mf_fail(
                  db_label,
                  seed,
                  step,
                  fault,
                  op_label +
                  ": external_process outbox command payload mismatch for id=" +
                  de.id.to_string(),
                  op_log,
                )
              }
            }
            _ =>
              mf_fail(
                db_label,
                seed,
                step,
                fault,
                op_label +
                ": external_process outbox payload is not JSON object for id=" +
                de.id.to_string(),
                op_log,
              )
          }
        None => ()
      }
      // `@secret` zero-leakage check (with bad-truth injection hook for `LeakSecretInOutbox`)
      let observed_payload_str = if fault ==
        ManagedFuzzFault::LeakSecretInOutbox &&
        oracle.known_secrets.length() > 0 {
        de.payload.stringify() +
        "{\"secret_token\":\"" +
        oracle.known_secrets[0] +
        "\"}"
      } else {
        de.payload.stringify()
      }
      let observed_old_str = match de.old_record {
        Some(oj) => oj.stringify()
        None => ""
      }
      if observed_payload_str.contains("\"secret_token\"") ||
        observed_payload_str.contains("\"api_secret\"") ||
        observed_old_str.contains("\"secret_token\"") ||
        observed_old_str.contains("\"api_secret\"") {
        mf_fail(
          db_label,
          seed,
          step,
          fault,
          op_label +
          ": @secret leaked (secret column key present) in outbox id=" +
          de.id.to_string(),
          op_log,
        )
      }
      for sec in oracle.known_secrets {
        if observed_payload_str.contains(sec) || observed_old_str.contains(sec) {
          mf_fail(
            db_label,
            seed,
            step,
            fault,
            op_label +
            ": @secret leaked (plaintext '" +
            sec +
            "') in outbox id=" +
            de.id.to_string(),
            op_log,
          )
        }
      }
    }

    // 4. Reconcile `_ScheduledTrigger_` rows
    let db_triggers = triggers.list_triggers(driver)
    if db_triggers.length() != oracle.triggers.length() {
      mf_fail(
        db_label,
        seed,
        step,
        fault,
        op_label +
        ": trigger count mismatch DB=" +
        db_triggers.length().to_string() +
        " vs oracle=" +
        oracle.triggers.length().to_string(),
        op_log,
      )
    }
    for dt in db_triggers {
      let ot = match oracle.triggers.get(dt.trigger_key) {
        Some(t) => t
        None => {
          mf_fail(
            db_label,
            seed,
            step,
            fault,
            op_label + ": unexpected trigger in DB: " + dt.trigger_key,
            op_log,
          )
          return
        }
      }
      if dt.id != ot.real_id ||
        dt.trigger_kind != ot.trigger_kind ||
        dt.spec_name != ot.spec_name ||
        dt.host_entity != ot.host_entity ||
        dt.record_id != ot.record_id ||
        dt.generation_fence != ot.generation_fence ||
        dt.due_at_ms != ot.due_at_ms ||
        dt.status != ot.status ||
        dt.attempts != ot.attempts ||
        dt.lease_owner != ot.lease_owner ||
        dt.lease_expires_at_ms != ot.lease_expires_at_ms ||
        dt.fired_at_ms != ot.fired_at_ms {
        mf_fail(
          db_label,
          seed,
          step,
          fault,
          op_label +
          ": trigger status mismatch for " +
          dt.trigger_key +
          " DB(status=" +
          dt.status.to_db_string() +
          ",fence=" +
          dt.generation_fence.to_string() +
          ",due=" +
          dt.due_at_ms.to_string() +
          ",owner=" +
          dt.lease_owner.unwrap_or("none") +
          ") vs oracle(status=" +
          ot.status.to_db_string() +
          ",fence=" +
          ot.generation_fence.to_string() +
          ",due=" +
          ot.due_at_ms.to_string() +
          ",owner=" +
          ot.lease_owner.unwrap_or("none") +
          ")",
          op_log,
        )
      }
      // Also verify `@secret` never leaks into `_ScheduledTrigger_` payload_json
      let tp_str = dt.payload.stringify()
      if tp_str.contains("\"secret_token\"") {
        mf_fail(
          db_label,
          seed,
          step,
          fault,
          op_label + ": @secret leaked in trigger " + dt.trigger_key,
          op_log,
        )
      }
    }
  }

  // Bootstrap 2 prefix-overlapping accounts (`acc-1` and `acc-10`)
  let init_accounts : Array[(String, String, String)] = [
    ("acc-1", "acc-1@fuzz.test", "acc-secret-one-" + seed.to_string()),
    ("acc-10", "acc-10@fuzz.test", "acc-secret-ten-" + seed.to_string()),
  ]
  for entry in init_accounts {
    let (aid, email, sec) = entry
    let _ = controller.dispatch(
      "CreateFuzzAccount",
      @runtime.InteractionContext::new(
        payload=Map([
          ("id", @driver.SqlValue::Text(aid)),
          ("email", @driver.SqlValue::Text(email)),
          ("api_secret", @driver.SqlValue::Text(sec)),
        ]),
      ),
    )
    oracle.on_create_account(aid, email, sec)
  }
  reconcile_all(0, "bootstrap")

  let credit_choices : Array[String] = ["5.25", "10.00", "25.50", "12.75"]
  let worker_choices : Array[String] = ["w-alpha", "w-beta", "w-gamma"]
  let mut executed = 0

  for step = 1; step <= ops_count; step = step + 1 {
    let now_ms = @runtime.Clock::now_ms(clock)
    let has_jobs = oracle.job_order.length() > 0
    let has_outbox = oracle.outbox.length() > 0
    let roll = rng.next_int(100)

    if !has_jobs || (oracle.job_order.length() < 4 && roll < 16) {
      // CreateJobQueued or CreateJobDraft
      next_job_seq = next_job_seq + 1
      let jid = "j" + next_job_seq.to_string()
      let aid = if rng.chance(1, 2) { "acc-1" } else { "acc-10" }
      let note = "note-" + aid + "-" + jid
      let sec_tag = seed.to_string() + "-" + jid + "-s" + step.to_string()
      let sec = "tok-sec-" + sec_tag
      let is_queued = !has_jobs || rng.chance(3, 4)
      let status = if is_queued { "queued" } else { "draft" }
      let held_str = rng.pick(credit_choices)
      let sla_due : Int64? = if is_queued && rng.chance(3, 4) {
        Some(now_ms + (250 + rng.next_int(650)).to_int64())
      } else {
        None
      }
      let sla_fence = 1L
      let payload : Map[String, @driver.SqlValue] = Map([
        ("id", @driver.SqlValue::Text(jid)),
        ("account_id", @driver.SqlValue::Text(aid)),
        ("owner_note", @driver.SqlValue::Text(note)),
        ("secret_tag", @driver.SqlValue::Text(sec_tag)),
        ("held_credits", @driver.SqlValue::Text(held_str)),
        ("sla_fence", @driver.SqlValue::Int(sla_fence)),
      ])
      match sla_due {
        Some(d) => payload.set("sla_due_at", @driver.SqlValue::Int(d))
        None => payload.set("sla_due_at", @driver.SqlValue::Null)
      }
      let iname = if is_queued {
        "CreateFuzzJobQueued"
      } else {
        "CreateFuzzJobDraft"
      }
      let _ = controller.dispatch(
        iname,
        @runtime.InteractionContext::new(payload~),
      )
      oracle.on_create_job(
        jid,
        aid,
        note,
        sec,
        status,
        mf_dec(held_str),
        sla_due,
        sla_fence,
        now_ms,
      )
      if is_queued {
        cov.create_job_queued = cov.create_job_queued + 1
      } else {
        cov.create_job_draft = cov.create_job_draft + 1
      }
      op_log.push(
        "s" + step.to_string() + ":create(" + jid + "," + status + ")",
      )
      executed = executed + 1
      reconcile_all(step, "CreateFuzzJob(" + jid + ")")
    } else if roll < 21 {
      // Transactional rollback test: mid-tx failure leaves 0 rows in Job/Outbox/Trigger
      let rb_id = "rb-" + step.to_string()
      let aid = if rng.chance(1, 2) { "acc-1" } else { "acc-10" }
      let mut failed_as_expected = false
      try {
        let _ = controller.dispatch(
          "CreateFuzzJobRollback",
          @runtime.InteractionContext::new(
            payload=Map([
              ("id", @driver.SqlValue::Text(rb_id)),
              ("account_id", @driver.SqlValue::Text(aid)),
              ("sla_due_at", @driver.SqlValue::Int(now_ms + 300L)),
            ]),
          ),
        )
      } catch {
        _ => failed_as_expected = true
      }
      if !failed_as_expected {
        mf_fail(
          db_label, seed, step, fault, "CreateFuzzJobRollback unexpectedly succeeded",
          op_log,
        )
      }
      cov.create_job_rollback = cov.create_job_rollback + 1
      op_log.push("s" + step.to_string() + ":rollback(" + rb_id + ")")
      executed = executed + 1
      reconcile_all(step, "CreateFuzzJobRollback")
    } else if roll < 31 {
      // RetryFuzzJob (advances attempt_fence, writes new command, cancels prior pending timeout)
      let jid = rng.pick(oracle.job_order)
      let job = oracle.jobs.get(jid).unwrap()
      let held_str = rng.pick(credit_choices)
      let sec_tag = seed.to_string() + "-" + jid + "-s" + step.to_string()
      let sec = "tok-retry-" + sec_tag
      let bump_sla = rng.chance(2, 3)
      let next_sla_fence = if bump_sla {
        job.sla_fence + 1L
      } else {
        job.sla_fence
      }
      let next_sla_due : Int64? = if rng.chance(2, 3) {
        Some(now_ms + (250 + rng.next_int(650)).to_int64())
      } else {
        None
      }
      let payload : Map[String, @driver.SqlValue] = Map([
        ("id", @driver.SqlValue::Text(jid)),
        ("held_credits", @driver.SqlValue::Text(held_str)),
        ("secret_tag", @driver.SqlValue::Text(sec_tag)),
        ("sla_fence", @driver.SqlValue::Int(next_sla_fence)),
      ])
      match next_sla_due {
        Some(d) => payload.set("sla_due_at", @driver.SqlValue::Int(d))
        None => payload.set("sla_due_at", @driver.SqlValue::Null)
      }
      let _ = controller.dispatch(
        "RetryFuzzJob",
        @runtime.InteractionContext::new(payload~),
      )
      oracle.on_retry_job(
        jid,
        mf_dec(held_str),
        sec,
        next_sla_due,
        bump_sla,
        now_ms,
      )
      cov.retry_job = cov.retry_job + 1
      op_log.push(
        "s" +
        step.to_string() +
        ":retry(" +
        jid +
        ",f=" +
        job.attempt_fence.to_string() +
        ")",
      )
      executed = executed + 1
      reconcile_all(step, "RetryFuzzJob(" + jid + ")")
    } else if roll < 36 {
      // CancelFuzzJobDirect
      let jid = rng.pick(oracle.job_order)
      let _ = controller.dispatch(
        "CancelFuzzJobDirect",
        @runtime.InteractionContext::new(
          payload=Map([("id", @driver.SqlValue::Text(jid))]),
        ),
      )
      oracle.on_cancel_job_direct(jid, now_ms)
      cov.cancel_job_direct = cov.cancel_job_direct + 1
      op_log.push("s" + step.to_string() + ":cancel_direct(" + jid + ")")
      executed = executed + 1
      reconcile_all(step, "CancelFuzzJobDirect(" + jid + ")")
    } else if roll < 41 {
      // UpdateFuzzJobSla
      let jid = rng.pick(oracle.job_order)
      let job = oracle.jobs.get(jid).unwrap()
      let next_fence = job.sla_fence + 1L
      let next_due : Int64? = if rng.chance(3, 4) {
        Some(now_ms + (200 + rng.next_int(600)).to_int64())
      } else {
        None
      }
      let payload : Map[String, @driver.SqlValue] = Map([
        ("id", @driver.SqlValue::Text(jid)),
        ("sla_fence", @driver.SqlValue::Int(next_fence)),
      ])
      match next_due {
        Some(d) => payload.set("sla_due_at", @driver.SqlValue::Int(d))
        None => payload.set("sla_due_at", @driver.SqlValue::Null)
      }
      let _ = controller.dispatch(
        "UpdateFuzzJobSla",
        @runtime.InteractionContext::new(payload~),
      )
      oracle.on_update_job_sla(jid, next_due, now_ms)
      cov.update_job_sla = cov.update_job_sla + 1
      op_log.push("s" + step.to_string() + ":update_sla(" + jid + ")")
      executed = executed + 1
      reconcile_all(step, "UpdateFuzzJobSla(" + jid + ")")
    } else if roll < 45 && oracle.job_order.length() >= 2 {
      // DeleteFuzzJob
      let jid = rng.pick(oracle.job_order)
      let _ = controller.dispatch(
        "DeleteFuzzJob",
        @runtime.InteractionContext::new(
          payload=Map([("id", @driver.SqlValue::Text(jid))]),
        ),
      )
      oracle.on_delete_job(jid, now_ms)
      cov.delete_job = cov.delete_job + 1
      op_log.push("s" + step.to_string() + ":delete(" + jid + ")")
      executed = executed + 1
      reconcile_all(step, "DeleteFuzzJob(" + jid + ")")
    } else if roll < 63 {
      // SettleExternalProcess (current fence, stale fence, bogus fence, or deleted host; all 5 outcomes)
      let use_deleted = oracle.deleted_job_ids.length() > 0 && rng.chance(1, 6)
      let (target_id, chosen_fence) = if use_deleted {
        (rng.pick(oracle.deleted_job_ids), 1L)
      } else {
        let jid = rng.pick(oracle.job_order)
        let job = oracle.jobs.get(jid).unwrap()
        let f_pick = rng.next_int(10)
        let f = if f_pick < 6 {
          job.attempt_fence
        } else if f_pick < 8 && job.attempt_fence > 1L {
          1L + rng.next_int((job.attempt_fence - 1L).to_int()).to_int64()
        } else if f_pick == 8 {
          job.attempt_fence + 1L
        } else {
          0L
        }
        (jid, f)
      }
      let outcome_pick = rng.next_int(5)
      let outcome : @async_computations.ExternalProcessOutcome = if outcome_pick ==
        0 {
        @async_computations.ExternalProcessOutcome::Started
      } else if outcome_pick == 1 {
        @async_computations.ExternalProcessOutcome::Completed(
          Map([("summary", Json::string("ok-s" + step.to_string()))]),
        )
      } else if outcome_pick == 2 {
        @async_computations.ExternalProcessOutcome::Failed(
          Map([("reason", Json::string("err-s" + step.to_string()))]),
        )
      } else if outcome_pick == 3 {
        @async_computations.ExternalProcessOutcome::Cancelled
      } else {
        @async_computations.ExternalProcessOutcome::Expired
      }
      let actual = @async_computations.settle_external_process(
        controller, "fuzz_render_ep", target_id, chosen_fence, outcome,
      )
      let expected = oracle.on_settle_external_process(
        target_id, chosen_fence, outcome, now_ms,
      )
      match (actual, expected) {
        (
          @async_computations.SettleOutcome::Applied(..),
          OracleSettleResult::Applied,
        ) =>
          match outcome {
            @async_computations.ExternalProcessOutcome::Started =>
              cov.settle_applied_started = cov.settle_applied_started + 1
            @async_computations.ExternalProcessOutcome::Completed(_) =>
              cov.settle_applied_completed = cov.settle_applied_completed + 1
            @async_computations.ExternalProcessOutcome::Failed(_) =>
              cov.settle_applied_failed = cov.settle_applied_failed + 1
            @async_computations.ExternalProcessOutcome::Cancelled =>
              cov.settle_applied_cancelled = cov.settle_applied_cancelled + 1
            @async_computations.ExternalProcessOutcome::Expired =>
              cov.settle_applied_expired = cov.settle_applied_expired + 1
          }
        (
          @async_computations.SettleOutcome::StaleAttemptIgnored(
            actual_fence~,
            ..
          ),
          OracleSettleResult::StaleAttemptIgnored(exp_fence),
        ) => {
          if actual_fence != exp_fence {
            mf_fail(
              db_label, seed, step, fault, "settle_external_process StaleAttemptIgnored actual_fence mismatch",
              op_log,
            )
          }
          cov.settle_stale_attempt_ignored = cov.settle_stale_attempt_ignored +
            1
        }
        (
          @async_computations.SettleOutcome::AlreadySettled(..),
          OracleSettleResult::AlreadySettled,
        ) => cov.settle_already_settled = cov.settle_already_settled + 1
        (
          @async_computations.SettleOutcome::HostNotFound(..),
          OracleSettleResult::HostNotFound,
        ) => cov.settle_host_not_found = cov.settle_host_not_found + 1
        _ =>
          mf_fail(
            db_label,
            seed,
            step,
            fault,
            "settle_external_process outcome mismatch for " +
            target_id +
            " fence=" +
            chosen_fence.to_string() +
            " outcome=" +
            outcome.to_kind_string(),
            op_log,
          )
      }
      op_log.push(
        "s" +
        step.to_string() +
        ":settle(" +
        target_id +
        ",f=" +
        chosen_fence.to_string() +
        "," +
        outcome.to_kind_string() +
        ")",
      )
      executed = executed + 1
      reconcile_all(step, "settle_external_process(" + target_id + ")")
    } else if roll < 67 {
      // Advance virtual clock
      let delta = (180 + rng.next_int(520)).to_int64()
      clock.advance(delta)
      op_log.push("s" + step.to_string() + ":clock(+" + delta.to_string() + ")")
      executed = executed + 1
      reconcile_all(step, "advance_clock")
    } else if roll < 77 && has_outbox {
      // Outbox claim batch
      let worker = rng.pick(worker_choices)
      let mut retry_topic : String? = None
      for row in oracle.outbox {
        if row.status == @async_computations.OutboxStatus::Pending &&
          row.attempts > 0 &&
          row.available_at_ms <= now_ms {
          retry_topic = Some(row.topic)
          break
        }
      }
      let topic_opt : String? = match retry_topic {
        Some(rt) if rng.chance(2, 3) => Some(rt)
        _ =>
          match rng.next_int(3) {
            0 => None
            1 => Some("fuzz.job.audit")
            _ => Some("fuzz.ep.render")
          }
      }
      let limit = 2 + rng.next_int(6)
      let lease_ms : Int64? = Some((350 + rng.next_int(300)).to_int64())
      let claimed = outbox.claim_outbox_batch(
        driver,
        worker,
        topic=topic_opt,
        limit~,
        lease_timeout_ms=lease_ms,
      )
      let exp_ids = oracle.claim_outbox_batch(
        worker, topic_opt, limit, lease_ms, now_ms,
      )
      let act_ids : Array[Int64] = []
      for c in claimed {
        act_ids.push(c.id)
      }
      if act_ids != exp_ids {
        mf_fail(
          db_label,
          seed,
          step,
          fault,
          "claim_outbox_batch IDs mismatch DB=" +
          act_ids.length().to_string() +
          " vs oracle=" +
          exp_ids.length().to_string(),
          op_log,
        )
      }
      cov.outbox_claims = cov.outbox_claims + 1
      cov.outbox_claimed_entries = cov.outbox_claimed_entries + claimed.length()
      op_log.push(
        "s" +
        step.to_string() +
        ":ob_claim(" +
        worker +
        ",n=" +
        claimed.length().to_string() +
        ")",
      )
      executed = executed + 1
      reconcile_all(step, "claim_outbox_batch")
    } else if roll < 88 && has_outbox {
      // Outbox ack or fail (biased toward currently leased entries, plus adversarial wrong-worker/expired tests)
      let leased_indices : Array[Int32] = []
      let retry_leased_indices : Array[Int32] = []
      for i = 0; i < oracle.outbox.length(); i = i + 1 {
        let r = oracle.outbox[i]
        let still_live = match r.lease_expires_at_ms {
          Some(exp) => exp > now_ms
          None => true
        }
        if r.status == @async_computations.OutboxStatus::Leased && still_live {
          leased_indices.push(i)
          if r.attempts > 0 {
            retry_leased_indices.push(i)
          }
        }
      }
      let row = if retry_leased_indices.length() > 0 && rng.chance(3, 4) {
        oracle.outbox[rng.pick(retry_leased_indices)]
      } else if leased_indices.length() > 0 && rng.chance(4, 5) {
        oracle.outbox[rng.pick(leased_indices)]
      } else {
        rng.pick(oracle.outbox)
      }
      let worker = match row.lease_owner {
        Some(owner) if rng.chance(4, 5) => owner
        _ => rng.pick(worker_choices)
      }
      let do_ack = if row.attempts > 0 {
        rng.chance(1, 5)
      } else {
        rng.chance(2, 5)
      }
      if do_ack {
        let act_ok = outbox.ack_outbox(driver, row.real_id, worker)
        let exp_ok = oracle.ack_outbox(row.real_id, worker, now_ms)
        if act_ok != exp_ok {
          mf_fail(
            db_label,
            seed,
            step,
            fault,
            "ack_outbox mismatch for id=" +
            row.real_id.to_string() +
            " DB=" +
            act_ok.to_string() +
            " vs oracle=" +
            exp_ok.to_string(),
            op_log,
          )
        }
        if act_ok {
          cov.outbox_ack_ok = cov.outbox_ack_ok + 1
        } else {
          cov.outbox_ack_rejected = cov.outbox_ack_rejected + 1
        }
        op_log.push(
          "s" +
          step.to_string() +
          ":ob_ack(" +
          row.real_id.to_string() +
          "," +
          act_ok.to_string() +
          ")",
        )
        executed = executed + 1
        reconcile_all(step, "ack_outbox")
      } else {
        let act_res = outbox.fail_outbox(
          driver,
          row.real_id,
          worker,
          "boom-s" + step.to_string(),
          error_code=Some("E_FUZZ"),
        )
        let exp_res = oracle.fail_outbox(row.real_id, worker, now_ms)
        match (act_res, exp_res) {
          (
            @async_computations.OutboxFailOutcome::ScheduledRetry(
              attempts~,
              available_at_ms~,
              ..
            ),
            OracleOutboxFailKind::ScheduledRetry(exp_att, exp_avail),
          ) => {
            if attempts != exp_att || available_at_ms != exp_avail {
              mf_fail(
                db_label, seed, step, fault, "fail_outbox ScheduledRetry mismatch",
                op_log,
              )
            }
            cov.outbox_fail_retry = cov.outbox_fail_retry + 1
          }
          (
            @async_computations.OutboxFailOutcome::MovedToDeadLetter(
              attempts~,
              ..
            ),
            OracleOutboxFailKind::MovedToDeadLetter(exp_att),
          ) => {
            if attempts != exp_att {
              mf_fail(
                db_label, seed, step, fault, "fail_outbox DeadLetter attempts mismatch",
                op_log,
              )
            }
            cov.outbox_fail_dlq = cov.outbox_fail_dlq + 1
          }
          (
            @async_computations.OutboxFailOutcome::LeaseLost,
            OracleOutboxFailKind::LeaseLost,
          ) => cov.outbox_fail_lease_lost = cov.outbox_fail_lease_lost + 1
          _ =>
            mf_fail(
              db_label,
              seed,
              step,
              fault,
              "fail_outbox outcome kind mismatch for id=" +
              row.real_id.to_string(),
              op_log,
            )
        }
        op_log.push(
          "s" + step.to_string() + ":ob_fail(" + row.real_id.to_string() + ")",
        )
        executed = executed + 1
        reconcile_all(step, "fail_outbox")
      }
    } else if roll < 92 && has_outbox {
      // Outbox reclaim / replay DLQ / cleanup terminal
      let mut has_expired_lease = false
      let mut has_dlq = false
      for row in oracle.outbox {
        if row.status == @async_computations.OutboxStatus::Leased &&
          (match row.lease_expires_at_ms {
            Some(exp) => exp <= now_ms
            None => false
          }) {
          has_expired_lease = true
        }
        if row.status == @async_computations.OutboxStatus::DeadLetter {
          has_dlq = true
        }
      }
      let sub = if has_expired_lease && rng.chance(2, 3) {
        0
      } else if has_dlq && rng.chance(2, 3) {
        1
      } else {
        rng.next_int(3)
      }
      if sub == 0 {
        let topic_opt : String? = if rng.chance(1, 2) {
          None
        } else {
          Some("fuzz.job.audit")
        }
        let act_n = outbox.reclaim_expired_leases(driver, topic=topic_opt)
        let exp_n = oracle.reclaim_outbox_leases(topic_opt, now_ms)
        if act_n != exp_n {
          mf_fail(
            db_label,
            seed,
            step,
            fault,
            "reclaim_expired_leases mismatch DB=" +
            act_n.to_string() +
            " vs oracle=" +
            exp_n.to_string(),
            op_log,
          )
        }
        cov.outbox_reclaims = cov.outbox_reclaims + 1
        cov.outbox_reclaimed_rows = cov.outbox_reclaimed_rows + act_n
        op_log.push(
          "s" + step.to_string() + ":ob_reclaim(" + act_n.to_string() + ")",
        )
        executed = executed + 1
        reconcile_all(step, "reclaim_expired_leases")
      } else if sub == 1 {
        let dlq_ids : Array[Int64] = []
        for row in oracle.outbox {
          if row.status == @async_computations.OutboxStatus::DeadLetter {
            dlq_ids.push(row.real_id)
          }
        }
        let ids_opt : Array[Int64]? = if dlq_ids.length() > 0 &&
          rng.chance(1, 2) {
          Some([rng.pick(dlq_ids)])
        } else {
          None
        }
        let act_n = outbox.replay_dead_letter(driver, entry_ids=ids_opt)
        let exp_n = oracle.replay_outbox_dead_letters(ids_opt, None, now_ms)
        if act_n != exp_n {
          mf_fail(
            db_label,
            seed,
            step,
            fault,
            "replay_dead_letter mismatch DB=" +
            act_n.to_string() +
            " vs oracle=" +
            exp_n.to_string(),
            op_log,
          )
        }
        cov.outbox_replays = cov.outbox_replays + 1
        cov.outbox_replayed_rows = cov.outbox_replayed_rows + act_n
        op_log.push(
          "s" + step.to_string() + ":ob_replay(" + act_n.to_string() + ")",
        )
        executed = executed + 1
        reconcile_all(step, "replay_dead_letter")
      } else {
        let statuses : Array[@async_computations.OutboxStatus] = if rng.chance(
            2, 3,
          ) {
          [@async_computations.OutboxStatus::Acked]
        } else {
          [
            @async_computations.OutboxStatus::Acked,
            @async_computations.OutboxStatus::DeadLetter,
          ]
        }
        let older_opt : Int64? = if rng.chance(1, 2) {
          Some(0L)
        } else {
          Some(200L)
        }
        let act_n = outbox.cleanup_terminal_entries(
          driver,
          statuses~,
          older_than_ms=older_opt,
        )
        let exp_n = oracle.cleanup_outbox_terminal(
          statuses,
          older_opt,
          None,
          now_ms,
        )
        if act_n != exp_n {
          mf_fail(
            db_label,
            seed,
            step,
            fault,
            "cleanup_terminal_entries mismatch DB=" +
            act_n.to_string() +
            " vs oracle=" +
            exp_n.to_string(),
            op_log,
          )
        }
        cov.outbox_cleanups = cov.outbox_cleanups + 1
        cov.outbox_cleaned_rows = cov.outbox_cleaned_rows + act_n
        op_log.push(
          "s" + step.to_string() + ":ob_cleanup(" + act_n.to_string() + ")",
        )
        executed = executed + 1
        reconcile_all(step, "cleanup_terminal_entries")
      }
    } else if roll < 94 {
      // Simulate a stalled worker holding a lease on a `Pending` trigger so subsequent
      // host mutations + clock advance exercise `reclaim_expired_leases` & `StaleFenceSkipped`
      let pending_keys : Array[String] = []
      for k, t in oracle.triggers {
        if t.status == @async_computations.ScheduledTriggerStatus::Pending {
          pending_keys.push(k)
        }
      }
      if pending_keys.length() > 0 {
        let key = rng.pick(pending_keys)
        let t = oracle.triggers.get(key).unwrap()
        let d = driver.dialect()
        let qtable = d.quote_identifier(
          @async_computations.scheduled_trigger_table_name,
        )
        let exp_at = now_ms + 250L
        let sql = "UPDATE " +
          qtable +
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
          ", " +
          d.quote_identifier("updated_at_ms") +
          " = " +
          d.placeholder(4) +
          " WHERE " +
          d.quote_identifier("id") +
          " = " +
          d.placeholder(5) +
          " AND " +
          d.quote_identifier("status") +
          " = " +
          d.placeholder(6)
        let _ = driver.execute(sql, [
          @driver.SqlValue::Text(
            @async_computations.ScheduledTriggerStatus::Leased.to_db_string(),
          ),
          @driver.SqlValue::Text("stalled-trigger-w"),
          @driver.SqlValue::Int(exp_at),
          @driver.SqlValue::Int(now_ms),
          @driver.SqlValue::Int(t.real_id),
          @driver.SqlValue::Text(
            @async_computations.ScheduledTriggerStatus::Pending.to_db_string(),
          ),
        ])
        t.status = @async_computations.ScheduledTriggerStatus::Leased
        t.lease_owner = Some("stalled-trigger-w")
        t.lease_expires_at_ms = Some(exp_at)
        t.updated_at_ms = now_ms
        cov.trigger_stalled_leases = cov.trigger_stalled_leases + 1
        op_log.push("s" + step.to_string() + ":trig_stall(" + key + ")")
        executed = executed + 1
        reconcile_all(step, "trigger_stalled_lease")
      } else {
        clock.advance(350L)
        op_log.push("s" + step.to_string() + ":clock(+350)")
        executed = executed + 1
        reconcile_all(step, "advance_clock_fallback")
      }
    } else {
      // Trigger drain_due_triggers / reclaim / cancel / cleanup
      let sub = rng.next_int(10)
      if sub < 6 {
        let limit = 1 + rng.next_int(4)
        let explicit_now : Int64? = if rng.chance(1, 2) {
          None
        } else {
          Some(now_ms)
        }
        let act_outcomes = @async_computations.drain_due_triggers(
          controller,
          now_ms=explicit_now,
          limit~,
          lease_owner="fuzz-drainer",
          lease_timeout_ms=Some(400L),
        )
        let exp_outcomes = oracle.drain_due_triggers(
          limit, "fuzz-drainer", 400L, now_ms,
        )
        if act_outcomes.length() != exp_outcomes.length() {
          mf_fail(
            db_label,
            seed,
            step,
            fault,
            "drain_due_triggers outcome count mismatch DB=" +
            act_outcomes.length().to_string() +
            " vs oracle=" +
            exp_outcomes.length().to_string(),
            op_log,
          )
        }
        for i = 0; i < act_outcomes.length(); i = i + 1 {
          match (act_outcomes[i], exp_outcomes[i]) {
            (
              @async_computations.DrainTriggerOutcome::Fired(
                trigger_key~,
                trigger_kind~,
                ..
              ),
              OracleDrainKind::Fired(exp_key),
            ) => {
              if trigger_key != exp_key {
                mf_fail(
                  db_label,
                  seed,
                  step,
                  fault,
                  "drain_due_triggers Fired key mismatch DB=" +
                  trigger_key +
                  " vs oracle=" +
                  exp_key,
                  op_log,
                )
              }
              match trigger_kind {
                @async_computations.ScheduledTriggerKind::Spec =>
                  cov.trigger_fired_spec = cov.trigger_fired_spec + 1
                @async_computations.ScheduledTriggerKind::ExternalProcessTimeout =>
                  cov.trigger_fired_ep_timeout = cov.trigger_fired_ep_timeout +
                    1
                @async_computations.ScheduledTriggerKind::RealTime => ()
              }
            }
            (
              @async_computations.DrainTriggerOutcome::StaleFenceSkipped(
                trigger_key~,
                ..
              ),
              OracleDrainKind::StaleFenceSkipped(exp_key),
            ) => {
              if trigger_key != exp_key {
                mf_fail(
                  db_label,
                  seed,
                  step,
                  fault,
                  "drain_due_triggers StaleFenceSkipped key mismatch DB=" +
                  trigger_key +
                  " vs oracle=" +
                  exp_key,
                  op_log,
                )
              }
              cov.trigger_stale_fence_skipped = cov.trigger_stale_fence_skipped +
                1
            }
            _ =>
              mf_fail(
                db_label,
                seed,
                step,
                fault,
                "drain_due_triggers outcome kind mismatch at idx=" +
                i.to_string(),
                op_log,
              )
          }
        }
        cov.trigger_drains = cov.trigger_drains + 1
        op_log.push(
          "s" +
          step.to_string() +
          ":trig_drain(n=" +
          act_outcomes.length().to_string() +
          ")",
        )
        executed = executed + 1
        reconcile_all(step, "drain_due_triggers")
      } else if sub == 6 {
        let act_n = triggers.reclaim_expired_leases(driver)
        let exp_n = oracle.reclaim_trigger_leases(now_ms)
        if act_n != exp_n {
          mf_fail(
            db_label,
            seed,
            step,
            fault,
            "triggers.reclaim_expired_leases mismatch DB=" +
            act_n.to_string() +
            " vs oracle=" +
            exp_n.to_string(),
            op_log,
          )
        }
        cov.trigger_reclaims = cov.trigger_reclaims + 1
        op_log.push(
          "s" + step.to_string() + ":trig_reclaim(" + act_n.to_string() + ")",
        )
        executed = executed + 1
        reconcile_all(step, "triggers.reclaim_expired_leases")
      } else if sub == 7 {
        let all_keys : Array[String] = []
        for k, _t in oracle.triggers {
          all_keys.push(k)
        }
        if all_keys.length() > 0 {
          let key = rng.pick(all_keys)
          let act_ok = triggers.cancel_trigger(driver, key)
          let exp_ok = oracle.cancel_trigger(key, now_ms)
          if act_ok != exp_ok {
            mf_fail(
              db_label,
              seed,
              step,
              fault,
              "cancel_trigger mismatch for " + key,
              op_log,
            )
          }
          cov.trigger_cancels = cov.trigger_cancels + 1
          op_log.push("s" + step.to_string() + ":trig_cancel(" + key + ")")
        } else {
          op_log.push("s" + step.to_string() + ":trig_cancel(empty)")
        }
        executed = executed + 1
        reconcile_all(step, "cancel_trigger")
      } else {
        let statuses : Array[@async_computations.ScheduledTriggerStatus] = [
          @async_computations.ScheduledTriggerStatus::Fired,
          @async_computations.ScheduledTriggerStatus::Cancelled,
          @async_computations.ScheduledTriggerStatus::StaleFenceSkipped,
        ]
        let older_opt : Int64? = if rng.chance(1, 2) {
          Some(0L)
        } else {
          Some(200L)
        }
        let act_n = triggers.cleanup_terminal_triggers(
          driver,
          statuses~,
          older_than_ms=older_opt,
        )
        let exp_n = oracle.cleanup_terminal_triggers(
          statuses, older_opt, now_ms,
        )
        if act_n != exp_n {
          mf_fail(
            db_label,
            seed,
            step,
            fault,
            "cleanup_terminal_triggers mismatch DB=" +
            act_n.to_string() +
            " vs oracle=" +
            exp_n.to_string(),
            op_log,
          )
        }
        cov.trigger_cleanups = cov.trigger_cleanups + 1
        op_log.push(
          "s" + step.to_string() + ":trig_cleanup(" + act_n.to_string() + ")",
        )
        executed = executed + 1
        reconcile_all(step, "cleanup_terminal_triggers")
      }
    }
  }

  // Final compliance phase on every seed: exercise `@pii` Pseudonymize (odd seeds) or Erase (even seeds)
  // on `"acc-1"` while keeping prefix-overlapping `"acc-10"` 100% intact across DB & `_Outbox_`!
  let acc10_outbox_before : Array[Int64] = []
  for row in oracle.outbox {
    if row.account_id_ref == "acc-10" {
      acc10_outbox_before.push(row.real_id)
    }
  }
  let acc10_held_before = oracle.accounts.get("acc-10").unwrap().total_held

  if seed % 2 == 1 {
    let _ = controller.erase_subject(
      "FuzzAccount",
      "acc-1",
      @runtime.PiiErasureMode::Pseudonymize("ANON-ACC-1"),
    )
    let after_ob = outbox.list_entries(driver)
    let acc10_found : Array[Int64] = []
    for e in after_ob {
      let p_str = e.payload.stringify()
      let o_str = match e.old_record {
        Some(oj) => oj.stringify()
        None => ""
      }
      if p_str.contains("acc-1@fuzz.test") ||
        o_str.contains("acc-1@fuzz.test") ||
        p_str.contains("note-acc-1-") ||
        o_str.contains("note-acc-1-") {
        mf_fail(
          db_label,
          seed,
          ops_count + 1,
          fault,
          "PII Pseudonymize leaked raw acc-1 PII in outbox id=" +
          e.id.to_string(),
          op_log,
        )
      }
      for sr in e.subject_refs {
        if sr.subject_kind == "FuzzAccount" && sr.subject_id == "acc-1" {
          mf_fail(
            db_label,
            seed,
            ops_count + 1,
            fault,
            "PII Pseudonymize left subject_id=acc-1 in outbox id=" +
            e.id.to_string(),
            op_log,
          )
        }
      }
      if acc10_outbox_before.contains(e.id) {
        acc10_found.push(e.id)
      }
    }
    if acc10_found.length() != acc10_outbox_before.length() {
      mf_fail(
        db_label,
        seed,
        ops_count + 1,
        fault,
        "PII Pseudonymize damaged prefix-overlapping acc-10 outbox entries",
        op_log,
      )
    }
    cov.pii_pseudonymize_runs = cov.pii_pseudonymize_runs + 1
  } else {
    let _ = controller.erase_subject(
      "FuzzAccount",
      "acc-1",
      @runtime.PiiErasureMode::Erase,
    )
    let after_ob = outbox.list_entries(driver)
    let acc10_found : Array[Int64] = []
    for e in after_ob {
      let p_str = e.payload.stringify()
      let o_str = match e.old_record {
        Some(oj) => oj.stringify()
        None => ""
      }
      if p_str.contains("acc-1@fuzz.test") ||
        o_str.contains("acc-1@fuzz.test") ||
        p_str.contains("note-acc-1-") ||
        o_str.contains("note-acc-1-") {
        mf_fail(
          db_label,
          seed,
          ops_count + 1,
          fault,
          "PII Erase left acc-1 PII in outbox id=" + e.id.to_string(),
          op_log,
        )
      }
      for sr in e.subject_refs {
        if sr.subject_kind == "FuzzAccount" && sr.subject_id == "acc-1" {
          mf_fail(
            db_label,
            seed,
            ops_count + 1,
            fault,
            "PII Erase left subject_id=acc-1 in outbox id=" + e.id.to_string(),
            op_log,
          )
        }
      }
      if acc10_outbox_before.contains(e.id) {
        acc10_found.push(e.id)
      }
    }
    if acc10_found.length() != acc10_outbox_before.length() {
      mf_fail(
        db_label,
        seed,
        ops_count + 1,
        fault,
        "PII Erase damaged prefix-overlapping acc-10 outbox entries",
        op_log,
      )
    }
    cov.pii_erase_runs = cov.pii_erase_runs + 1
  }

  // Verify `acc-10` account & `total_held` remained 100% intact after `acc-1` erasure/pseudonymization
  let acc10_opt = controller
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "FuzzAccount",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("acc-10")),
    )
  match acc10_opt {
    Some(rec) =>
      if mf_field_str(rec, "email") != "acc-10@fuzz.test" ||
        mf_field_dec(rec, "total_held") != acc10_held_before {
        mf_fail(
          db_label,
          seed,
          ops_count + 1,
          fault,
          "PII compliance operation corrupted acc-10 record",
          op_log,
        )
      }
    None =>
      mf_fail(
        db_label,
        seed,
        ops_count + 1,
        fault,
        "PII compliance operation deleted acc-10 record",
        op_log,
      )
  }

  executed
}

///|
async test "managed_effects_generative_fuzz (mulberry32, SQLite & real PostgreSQL, Outbox + ScheduledTrigger + ExternalProcess + downstream Summation + @secret/@pii reconciled against independent denotational oracle)" {
  let seeds = managed_effects_fuzz_seed_count()

  // 1. SQLite: fresh in-memory DB per seed
  let sqlite_cov = ManagedFuzzCoverage::new()
  for seed = 1; seed <= seeds; seed = seed + 1 {
    let step_rng = ManagedFuzzRng::new(seed * 31 + 7)
    let ops_per_seed = 35 + step_rng.next_int(21)
    let sqlite = @driver.SqliteDriver::open_memory()
    let drv : &@driver.DatabaseDriver = sqlite
    let executed = run_managed_effects_fuzz_seed(
      "sqlite",
      drv,
      seed,
      ops_per_seed,
      ManagedFuzzFault::NoFault,
      sqlite_cov,
    )
    assert_eq(executed, ops_per_seed)
    @driver.DatabaseDriver::close(sqlite)
  }
  assert_full_managed_fuzz_coverage(sqlite_cov, "sqlite")

  // 2. Real PostgreSQL (127.0.0.1:55439): single isolated DB with per-seed schema reset
  @driver.with_isolated_pg_db("q04_c03_z1_managed_fuzz", max_connections=4, async fn(
    pg,
  ) {
    let drv : &@driver.DatabaseDriver = pg
    let pg_cov = ManagedFuzzCoverage::new()
    for seed = 1; seed <= seeds; seed = seed + 1 {
      let step_rng = ManagedFuzzRng::new(seed * 31 + 7)
      let ops_per_seed = 35 + step_rng.next_int(21)
      mf_reset_pg_schema(drv)
      let executed = run_managed_effects_fuzz_seed(
        "pg",
        drv,
        seed,
        ops_per_seed,
        ManagedFuzzFault::NoFault,
        pg_cov,
      )
      assert_eq(executed, ops_per_seed)
    }
    assert_full_managed_fuzz_coverage(pg_cov, "pg")
    assert_eq(pg.active_tx_count(), 0)
    assert_eq(pg.in_flight_count(), 0)
  })
}

///|
async test "managed_effects_generative_fuzz bad-truth sensitivity qualification (7 injected faults caught with seed and step on SQLite & real PostgreSQL)" {
  let faults : Array[(String, ManagedFuzzFault, String)] = [
    (
      "skip-attempt-fence-check",
      ManagedFuzzFault::SkipAttemptFenceCheck,
      "settle_external_process outcome mismatch",
    ),
    (
      "missing-outbox-command",
      ManagedFuzzFault::MissingOutboxCommand,
      "outbox row count mismatch",
    ),
    (
      "expired-lease-not-reclaimed",
      ManagedFuzzFault::ExpiredLeaseNotReclaimed,
      "reclaim",
    ),
    (
      "retrigger-missing-old-timeout-cancel",
      ManagedFuzzFault::RetriggerMissingOldTimeoutCancel,
      "trigger status mismatch",
    ),
    (
      "overwrite-terminal-or-cancelled-state",
      ManagedFuzzFault::OverwriteTerminalOrCancelledState,
      "settle_external_process outcome mismatch",
    ),
    (
      "leak-secret-in-outbox",
      ManagedFuzzFault::LeakSecretInOutbox,
      "@secret leaked",
    ),
    (
      "skip-patch-application",
      ManagedFuzzFault::SkipPatchApplication,
      "field mismatch|Account.total_held mismatch",
    ),
  ]

  // 1. Verify all 7 faults are caught deterministically with seed+step+expected signature on SQLite
  for entry in faults {
    let (fault_name, fault, expected_sig) = entry
    let mut caught = false
    let mut err_msg = ""
    let cov = ManagedFuzzCoverage::new()
    for seed = 1; seed <= 30 && !caught; seed = seed + 1 {
      let sqlite = @driver.SqliteDriver::open_memory()
      let drv : &@driver.DatabaseDriver = sqlite
      try {
        let _ = run_managed_effects_fuzz_seed(
          "sqlite-bad-truth", drv, seed, 45, fault, cov,
        )
      } catch {
        err => {
          caught = true
          err_msg = err.to_string()
        }
      }
      @driver.DatabaseDriver::close(sqlite)
    }
    assert_true(
      caught,
      msg="SQLite bad-truth fault '" +
        fault_name +
        "' was NOT caught by managed_effects_generative_fuzz",
    )
    let sig_ok = if expected_sig.contains("|") {
      let mut any_hit = false
      for part in expected_sig.split("|") {
        if err_msg.contains(part.to_owned()) {
          any_hit = true
        }
      }
      any_hit
    } else {
      err_msg.contains(expected_sig)
    }
    assert_true(
      err_msg.contains("[managed-effects-fuzz") &&
      err_msg.contains("seed=") &&
      err_msg.contains("step=") &&
      sig_ok,
      msg="SQLite bad-truth fault '" +
        fault_name +
        "' error lacked expected context (" +
        expected_sig +
        "): " +
        err_msg,
    )
  }

  // 2. Verify all 7 faults are caught deterministically with seed+step+expected signature on real PostgreSQL
  @driver.with_isolated_pg_db("q04_c03_z2_bad_truth", max_connections=4, async fn(
    pg,
  ) {
    let drv : &@driver.DatabaseDriver = pg
    for entry in faults {
      let (fault_name, fault, expected_sig) = entry
      let mut caught = false
      let mut err_msg = ""
      let cov = ManagedFuzzCoverage::new()
      for seed = 1; seed <= 30 && !caught; seed = seed + 1 {
        mf_reset_pg_schema(drv)
        try {
          let _ = run_managed_effects_fuzz_seed(
            "pg-bad-truth", drv, seed, 45, fault, cov,
          )
        } catch {
          err => {
            caught = true
            err_msg = err.to_string()
          }
        }
      }
      assert_true(
        caught,
        msg="PostgreSQL bad-truth fault '" +
          fault_name +
          "' was NOT caught by managed_effects_generative_fuzz",
      )
      let sig_ok = if expected_sig.contains("|") {
        let mut any_hit = false
        for part in expected_sig.split("|") {
          if err_msg.contains(part.to_owned()) {
            any_hit = true
          }
        }
        any_hit
      } else {
        err_msg.contains(expected_sig)
      }
      assert_true(
        err_msg.contains("[managed-effects-fuzz") &&
        err_msg.contains("seed=") &&
        err_msg.contains("step=") &&
        sig_ok,
        msg="PostgreSQL bad-truth fault '" +
          fault_name +
          "' error lacked expected context (" +
          expected_sig +
          "): " +
          err_msg,
      )
    }
    assert_eq(pg.active_tx_count(), 0)
    assert_eq(pg.in_flight_count(), 0)
  })
}
