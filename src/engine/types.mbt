///|
/// Structured error type for the PostgreSQL 18 write-side execution engine.
#derive(Eq, Debug)
pub(all) suberror EngineError {
  UnsupportedDialect(dialect~ : String)
  UnsupportedServerVersion(version_num~ : Int32)
  UnknownInteraction(name~ : String)
  UnknownQuery(name~ : String)
  UnknownEntity(entity~ : String)
  InvalidParam(name~ : String, reason~ : String)
  InvalidCursor(reason~ : String)
  FilterNotAllowed(col~ : String)
  IdempotencyPayloadMismatch(key~ : String)
  Refused(code~ : String)
  ConstraintRefused(
    sqlstate~ : String?,
    constraint~ : String?,
    message~ : String,
  )
  RetryExhausted(attempts~ : Int32, last_sqlstate~ : String?, message~ : String)
  ConnectionLost(message~ : String)
  IndeterminateCommit(message~ : String)
  SafetyViolation(kind~ : String, detail~ : String)
  DriverFailure(message~ : String)
}

///|
pub impl Show for EngineError with fn output(self, logger) {
  match self {
    UnsupportedDialect(dialect~) =>
      logger.write_string("UnsupportedDialect(\{dialect})")
    UnsupportedServerVersion(version_num~) =>
      logger.write_string("UnsupportedServerVersion(\{version_num})")
    UnknownInteraction(name~) =>
      logger.write_string("UnknownInteraction(\{name})")
    UnknownQuery(name~) => logger.write_string("UnknownQuery(\{name})")
    UnknownEntity(entity~) => logger.write_string("UnknownEntity(\{entity})")
    InvalidParam(name~, reason~) =>
      logger.write_string("InvalidParam(\{name}: \{reason})")
    InvalidCursor(reason~) => logger.write_string("InvalidCursor(\{reason})")
    FilterNotAllowed(col~) => logger.write_string("FilterNotAllowed(\{col})")
    IdempotencyPayloadMismatch(key~) =>
      logger.write_string("IdempotencyPayloadMismatch(\{key})")
    Refused(code~) => logger.write_string("Refused(\{code})")
    ConstraintRefused(sqlstate~, constraint~, message~) => {
      let s = sqlstate.unwrap_or("")
      let c = constraint.unwrap_or("")
      logger.write_string("ConstraintRefused(\{s}, \{c}): \{message}")
    }
    RetryExhausted(attempts~, last_sqlstate~, message~) => {
      let s = last_sqlstate.unwrap_or("")
      logger.write_string("RetryExhausted(\{attempts}, \{s}): \{message}")
    }
    ConnectionLost(message~) =>
      logger.write_string("ConnectionLost(\{message})")
    IndeterminateCommit(message~) =>
      logger.write_string("IndeterminateCommit(\{message})")
    SafetyViolation(kind~, detail~) =>
      logger.write_string("SafetyViolation(\{kind}: \{detail})")
    DriverFailure(message~) => logger.write_string("DriverFailure(\{message})")
  }
}

///|
/// Structured immutable outcome returned by `Engine::dispatch`.
#derive(Eq, Debug)
pub(all) enum DispatchOutcome {
  Unit
  CreatedIds(entity~ : String, ids~ : ReadOnlyArray[String])
  UpdatedVersion(entity~ : String, version~ : Int64)
  Projected(
    entity~ : String,
    rows~ : ReadOnlyArray[ReadOnlyArray[(String, @driver.SqlValue)]],
  )
}

///|
/// Occurrence-level Rule-6 cause provenance record.
#derive(Eq, Compare, Debug)
pub(all) struct ReachedCauseRecord {
  transition_name : String
  entity : String
  row_id : String
  target_state : String
  cause_name : String
  cause_ent : String
  cause_pk : String
  payload_index : Int32
}

///|
/// Result of a committed `Engine::dispatch` execution.
#derive(Eq, Debug)
pub(all) struct DispatchResult {
  tx_id : Int64
  attempts : Int32
  layers_executed : Int32
  outcome : DispatchOutcome
  reached_causes : ReadOnlyArray[ReachedCauseRecord]
  deleted_blob_refs : ReadOnlyArray[String]
}

///|
/// Typed array parameter payload for `Expr::InParam` / `Expr::NotInParam` (`F-03`, `D-07.1`).
/// Kept separate from `@driver.SqlValue` so all 21 frozen `v2` packages remain untouched.
#derive(Eq, Debug)
pub(all) enum ArrayParam {
  TextArray(ReadOnlyArray[String])
  IntArray(ReadOnlyArray[Int64])
}

///|
/// Constructs a `TextArray` parameter from a mutable `Array[String]`.
pub fn ArrayParam::text(vals : Array[String]) -> ArrayParam {
  ArrayParam::TextArray(ReadOnlyArray::from_array(vals))
}

///|
/// Constructs an `IntArray` parameter from a mutable `Array[Int64]`.
pub fn ArrayParam::int(vals : Array[Int64]) -> ArrayParam {
  ArrayParam::IntArray(ReadOnlyArray::from_array(vals))
}

///|
/// Input payload for `Engine::dispatch`.
pub struct DispatchInput {
  params : Map[String, @driver.SqlValue]
  array_params : Map[String, ArrayParam]
  batch_items : Map[String, Array[Map[String, @driver.SqlValue]]]
  caller_id : String?
  now_ms : Int64
  shuffle_seed : Int64?
  idempotency_key : String?
}

///|
pub fn DispatchInput::new(
  params~ : Map[String, @driver.SqlValue] = Map([]),
  array_params~ : Map[String, ArrayParam] = Map([]),
  batch_items~ : Map[String, Array[Map[String, @driver.SqlValue]]] = Map([]),
  caller_id~ : String? = None,
  now_ms~ : Int64 = 0L,
  shuffle_seed~ : Int64? = None,
  idempotency_key~ : String? = None,
) -> DispatchInput {
  {
    params,
    array_params,
    batch_items,
    caller_id,
    now_ms,
    shuffle_seed,
    idempotency_key,
  }
}

///|
/// Decoded keyset pagination cursor carrying the exact sort-column values (with known
/// null mask) and immutable `"id"` tie-breaker anchor (`D-07.2`, `D-09.2` Q13).
/// Under `anchor_only == true` (erasable `Personal` sort column), `values` carries
/// `("_erased", Bool)` so `(id, _erased)` is preserved without leaking Personal text.
#derive(Eq, Debug)
pub(all) struct KeysetCursor {
  values : ReadOnlyArray[(String, @driver.SqlValue)]
  anchor_id : String
  anchor_only : Bool
}

///|
/// Extracts the preserved `_erased` anchor flag on `anchor_only` cursors (`D-09.2` Q13).
pub fn KeysetCursor::anchor_erased(self : KeysetCursor) -> Bool? {
  for pair in self.values {
    if pair.0 == "_erased" {
      match pair.1 {
        @driver.SqlValue::Bool(b) => return Some(b)
        _ => ()
      }
    }
  }
  None
}

///|
/// Input parameters for a pure read-only `Engine::query` call.
pub struct QueryInput {
  params : Map[String, @driver.SqlValue]
  array_params : Map[String, ArrayParam]
  caller_id : String?
  now_ms : Int64
  cursor : KeysetCursor?
  limit_override : Int32?
  offset : Int32?
  optional_filters : Map[String, @driver.SqlValue]
  optional_order_by : Array[(String, @ontology.SortDir)]
}

///|
pub fn QueryInput::new(
  params~ : Map[String, @driver.SqlValue] = Map([]),
  array_params~ : Map[String, ArrayParam] = Map([]),
  caller_id~ : String? = None,
  now_ms~ : Int64 = 0L,
  cursor~ : KeysetCursor? = None,
  limit_override~ : Int32? = None,
  offset~ : Int32? = None,
  optional_filters~ : Map[String, @driver.SqlValue] = Map([]),
  optional_order_by~ : Array[(String, @ontology.SortDir)] = [],
) -> QueryInput {
  {
    params,
    array_params,
    caller_id,
    now_ms,
    cursor,
    limit_override,
    offset,
    optional_filters,
    optional_order_by,
  }
}

///|
/// Result of a single-transaction cross-database `Engine::erase_subject` execution (`D-09.3`, `F-04`).
#derive(Eq, Debug)
pub(all) struct SubjectErasureResult {
  subject_entity : String
  subject_id : String
  subject_found : Bool
  business_tables_erased : Int32
  internal_tables_erased : Int32
  executed_ops : ReadOnlyArray[@sql_compiler.PlanOpTag]
  erased_blob_refs : ReadOnlyArray[String]
}

///|
/// Single table/column hit reported by the dynamic `pg_catalog` canary scanner.
#derive(Eq, Debug)
pub(all) struct CanaryHit {
  table_name : String
  col_name : String
  hit_count : Int32
}

///|
/// Full report from `Engine::scan_canary_across_public_schema` (`D-09.3`, zero hardcoded allowlist).
#derive(Eq, Debug)
pub(all) struct CanaryScanReport {
  tables_scanned : Int32
  columns_scanned : Int32
  total_hits : Int32
  hits : ReadOnlyArray[CanaryHit]
  scanned_tables : ReadOnlyArray[String]
}

///|
/// Result of a pure read-only `Engine::query` execution (`tx_attempts == 0, sql_count == 1`).
#derive(Eq, Debug)
pub(all) struct QueryResult {
  rows : ReadOnlyArray[ReadOnlyArray[(String, @driver.SqlValue)]]
  next_cursor : KeysetCursor?
  compiled_sql : String
  op_tag : @sql_compiler.PlanOpTag
}

///|
/// Status of a transactional outbox message in `"_Outbox_"`.
#derive(Eq, Debug)
pub(all) enum OutboxStatus {
  Pending
  Processing
  Acked
  DeadLetter
}

///|
/// A claimed or inspected transactional outbox message from `"_Outbox_"`.
#derive(Eq, Debug)
pub(all) struct OutboxMessage {
  id : String
  tx_id : Int64
  outbox_name : String
  topic : String
  source_entity : String
  source_row_id : String
  event_kind : String
  payload_json : String
  dedup_key : String?
  subject_id : String?
  status : OutboxStatus
  attempts : Int32
  max_attempts : Int32
  base_backoff_ms : Int64
  max_backoff_ms : Int64
  next_attempt_at_ms : Int64
  lease_owner : String?
  lease_until_ms : Int64?
  last_error : String?
}

///|
/// Result of failing a claimed outbox message (backoff retry or dead-letter transition).
#derive(Eq, Debug)
pub(all) struct OutboxFailResult {
  id : String
  status : OutboxStatus
  attempts : Int32
  next_attempt_at_ms : Int64
}

///|
/// A due column-fenced timer discovered by `Engine::scan_due_timers`.
#derive(Eq, Debug)
pub(all) struct DueTimerEntry {
  timer_name : String
  host_entity : String
  host_id : String
  due_at_ms : Int64
  timer_gen : Int64
}

///|
/// Outcome of attempting to fire a due timer under its per-timer generation fence
/// and `"_CausalRoot_"` 5-tuple symmetric total order arbitration (`D-08.2`).
#derive(Eq, Debug)
pub(all) enum TimerFireOutcome {
  Fired(DispatchResult)
  StaleFenceSkipped
  DeferredByCausalOrder(reason~ : String)
}

///|
/// Status of a persisted inbound external receipt in `"_ExternalReceipt_"` (`D-08.2`, `D-09.3`).
#derive(Eq, Debug)
pub(all) enum ReceiptStatus {
  Pending
  Settled
  FailedManualReview
  Dismissed
}

///|
/// A persisted inbound external receipt record from `"_ExternalReceipt_"`.
#derive(Eq, Debug)
pub(all) struct ExternalReceiptRecord {
  id : String
  port_name : String
  correlation_key : String
  causal_root_key : String
  receipt_seq : Int64
  provider_receipt_id : String?
  received_at_ms : Int64
  status : ReceiptStatus
  payload_json : String
  subject_entity : String?
  subject_id : String?
  unattributed_personal_fields : ReadOnlyArray[String]
  last_error : String?
  created_at_ms : Int64
  updated_at_ms : Int64
}

///|
/// Outcome of attempting to settle a persisted `"_ExternalReceipt_"` under `"_CausalRoot_"`
/// 5-tuple symmetric total order arbitration (`D-08.2`).
#derive(Eq, Debug)
pub(all) enum ReceiptSettleOutcome {
  Settled(
    receipt_id~ : String,
    dispatch~ : DispatchResult?,
    process_settlement~ : SettleOutcome?,
  )
  AlreadySettled(receipt_id~ : String)
  DeferredByEarlierReceipt(blocking_receipt_id~ : String, blocking_seq~ : Int64)
  DeferredByEarlierTimer(
    timer_name~ : String,
    host_entity~ : String,
    host_id~ : String,
    due_at_ms~ : Int64,
  )
  MovedToManualReview(receipt_id~ : String, reason~ : String)
}

///|
/// Status of a fenced external process attempt in `"_ExternalProcessAttempt_"` (`D-08.3`, `R-06`).
#derive(Eq, Debug)
pub(all) enum ExternalProcessAttemptStatus {
  Pending
  Processing
  AwaitingReconciliation
  Settled
  DeadLetter
}

///|
/// A persisted fenced external process attempt record from `"_ExternalProcessAttempt_"`.
#derive(Eq, Debug)
pub(all) struct ExternalProcessAttempt {
  id : String
  tx_id : Int64
  process_name : String
  host_entity : String
  host_id : String
  attempt_fence : Int64
  op_idempotency_key : String
  compensation_kind : String?
  source_process_name : String?
  matched_attempt_fence : Int64?
  causal_root_key : String?
  subject_id : String?
  idempotency_contract : @ontology.AdapterIdempotencyContract
  payload_json : String
  status : ExternalProcessAttemptStatus
  attempts : Int32
  max_attempts : Int32
  base_backoff_ms : Int64
  max_backoff_ms : Int64
  timeout_ms : Int64
  next_attempt_at_ms : Int64
  claim_lease_token : String?
  lease_owner : String?
  lease_until_ms : Int64?
  dispatch_started_at_ms : Int64?
  settled_outcome : String?
  provider_receipt_id : String?
  last_error : String?
}

///|
/// Result of Fault Domain A resilient claiming (`claim_or_reconcile_external_process_batch`).
#derive(Eq, Debug)
pub(all) struct ExternalProcessClaimOutcome {
  attempts : ReadOnlyArray[ExternalProcessAttempt]
  reconciled_existing : Bool
  reclaimed_after_rollback : Bool
}

///|
/// Result of failing a claimed external process attempt (`fail_external_process`).
#derive(Eq, Debug)
pub(all) struct ExternalProcessFailResult {
  id : String
  status : ExternalProcessAttemptStatus
  attempts : Int32
  next_attempt_at_ms : Int64
}

///|
/// Result of reclaiming an expired external process attempt lease (`reclaim_expired_external_process_leases`).
#derive(Eq, Debug)
pub(all) struct ExternalProcessReclaimResult {
  id : String
  status : ExternalProcessAttemptStatus
  attempts : Int32
  op_idempotency_key : String
}

///|
/// Settlement outcome kind reported to `Engine::settle_external_process`.
#derive(Eq, Debug)
pub(all) enum ExternalProcessSettlementKind {
  Succeeded
  Failed(reason~ : String)
}

///|
/// Atomic idempotent outcome of `Engine::settle_external_process` (`D-08.3`, `R-06`).
#derive(Eq, Debug)
pub(all) enum SettleOutcome {
  Applied(
    dispatch~ : DispatchResult?,
    compensation_attempt_id~ : String?,
    compensation_idempotency_key~ : String?,
  )
  AlreadySettled
  StaleAttemptIgnored
}

///|
/// Binds an inbound receipt settlement atomically to a fenced `ExternalProcess` settlement
/// in the same `SERIALIZABLE` transaction (`D-08.2` + `D-08.3`).
pub struct ExternalProcessReceiptBinding {
  process_name : String
  host_id : String
  attempt_fence : Int64
  outcome : ExternalProcessSettlementKind
  extra_params : Map[String, @driver.SqlValue]
}

///|
pub fn ExternalProcessReceiptBinding::new(
  process_name~ : String,
  host_id~ : String,
  attempt_fence~ : Int64,
  outcome~ : ExternalProcessSettlementKind,
  extra_params~ : Map[String, @driver.SqlValue] = Map([]),
) -> ExternalProcessReceiptBinding {
  { process_name, host_id, attempt_fence, outcome, extra_params, }
}

///|
/// Explicit reconciliation action for a `NonIdempotent` attempt parked in `awaiting_reconciliation`.
#derive(Eq, Debug)
pub(all) enum NonIdempotentReconcileAction {
  /// Remote reconciliation proved the in-flight request was never applied; re-queue to `pending`.
  ConfirmNeverApplied
  /// Mark attempt as terminally failed in dead-letter without invoking remote gateway again.
  AbandonToDeadLetter(reason~ : String)
}

///|
/// Monotonic per-Engine nonce ensuring concurrent `Engine` instances constructed in the
/// same millisecond initialize non-colliding retry backoff PRNG streams.
let retry_engine_nonce_seq : Ref[UInt64] = { val: 0UL, }

///|
/// PostgreSQL 18-only write-side and read-side execution engine.
pub struct Engine {
  priv driver : &@driver.DatabaseDriver
  priv plan : @plan.CompiledPlan
  priv compiled_sql : @sql_compiler.CompiledSqlBundle
  priv max_retries : Int32
  priv retry_base_delay_ms : Int32
  priv retry_max_delay_ms : Int32
  priv retry_seq : Ref[UInt64]
  priv entity_map : Map[String, @ontology.EntitySpec]
  priv col_types : Map[@ontology.ColRef, @ontology.ColumnValueType]
  priv derived_defs : Map[@ontology.ColRef, @ontology.DerivedDef]
  priv mutable_cols : Map[@ontology.ColRef, Bool]
  priv entity_state_cols : Map[String, Array[String]]
  priv state_col_by_state : Map[(String, String), String]
  priv outboxes_by_ent : Map[String, Array[@ontology.OutboxDecl]]
  priv timers_by_ent : Map[String, Array[@ontology.TimerDecl]]
  priv timer_by_name : Map[String, @ontology.TimerDecl]
  priv external_processes_by_ent : Map[
    String,
    Array[@ontology.ExternalProcessDecl],
  ]
  priv external_process_by_name : Map[String, @ontology.ExternalProcessDecl]
  priv fk_targets : Map[@ontology.ColRef, String]
  priv executed_op_tag_counts_map : Map[@sql_compiler.PlanOpTag, Int32]
}

///|
/// Constructs an `Engine` bound to a PostgreSQL driver and validated `CompiledPlan`.
/// Fails closed with `EngineError::UnsupportedDialect` for any non-PostgreSQL driver.
pub fn Engine::new(
  driver : &@driver.DatabaseDriver,
  plan : @plan.CompiledPlan,
  max_retries~ : Int32 = 8,
  retry_base_delay_ms~ : Int32 = 120,
  retry_max_delay_ms~ : Int32 = 4000,
) -> Engine raise EngineError {
  if !(driver.dialect() is @driver.Dialect::Postgres) {
    let d_name = match driver.dialect() {
      @driver.Dialect::Sqlite => "sqlite"
      @driver.Dialect::Postgres => "postgres"
    }
    raise EngineError::UnsupportedDialect(dialect=d_name)
  }
  let compiled_sql = @sql_compiler.compile_plan(plan)
  let entity_map : Map[String, @ontology.EntitySpec] = Map([])
  let col_types : Map[@ontology.ColRef, @ontology.ColumnValueType] = Map([])
  let derived_defs : Map[@ontology.ColRef, @ontology.DerivedDef] = Map([])
  let mutable_cols : Map[@ontology.ColRef, Bool] = Map([])
  let entity_state_cols : Map[String, Array[String]] = Map([])
  let state_col_by_state : Map[(String, String), String] = Map([])
  let outboxes_by_ent : Map[String, Array[@ontology.OutboxDecl]] = Map([])
  let timers_by_ent : Map[String, Array[@ontology.TimerDecl]] = Map([])
  let timer_by_name : Map[String, @ontology.TimerDecl] = Map([])
  let external_processes_by_ent : Map[
    String,
    Array[@ontology.ExternalProcessDecl],
  ] = Map([])
  let external_process_by_name : Map[String, @ontology.ExternalProcessDecl] = Map([],
  )

  for ob in plan.outboxes() {
    match outboxes_by_ent.get(ob.source_entity) {
      Some(arr) => arr.push(ob)
      None => outboxes_by_ent[ob.source_entity] = [ob]
    }
  }
  for tm in plan.timers() {
    timer_by_name[tm.name] = tm
    match timers_by_ent.get(tm.host_entity) {
      Some(arr) => arr.push(tm)
      None => timers_by_ent[tm.host_entity] = [tm]
    }
  }
  for ep in plan.external_processes() {
    external_process_by_name[ep.name] = ep
    match external_processes_by_ent.get(ep.host_entity) {
      Some(arr) => arr.push(ep)
      None => external_processes_by_ent[ep.host_entity] = [ep]
    }
  }

  for ent in plan.entities() {
    entity_map[ent.name()] = ent
    col_types[@ontology.ColRef::new(ent.name(), "_version")] = @ontology.ColumnValueType::Int64
    for c in ent.columns() {
      let cr = @ontology.ColRef::new(ent.name(), c.name)
      col_types[cr] = c.value_type
      match c.role {
        @ontology.ColumnRoleKind::Registered => mutable_cols[cr] = true
        @ontology.ColumnRoleKind::State(states~, ..) => {
          mutable_cols[cr] = true
          match entity_state_cols.get(ent.name()) {
            Some(arr) => arr.push(c.name)
            None => entity_state_cols[ent.name()] = [c.name]
          }
          for st in states {
            state_col_by_state[(ent.name(), st)] = c.name
          }
        }
        _ => ()
      }
    }
    for d in ent.derived() {
      derived_defs[@ontology.ColRef::new(d.entity(), d.col())] = d.def()
    }
  }

  let fk_targets = @sql_compiler.build_fk_target_map(plan)
  let eff_retries = if max_retries < 1 { 1 } else { max_retries }
  let eff_base_delay = if retry_base_delay_ms < 0 {
    0
  } else {
    retry_base_delay_ms
  }
  let eff_max_delay = if retry_max_delay_ms < eff_base_delay {
    eff_base_delay
  } else {
    retry_max_delay_ms
  }
  retry_engine_nonce_seq.val = retry_engine_nonce_seq.val + 1UL
  let init_retry_seq = retry_engine_nonce_seq.val * 0x9E3779B97F4A7C15UL
  {
    driver,
    plan,
    compiled_sql,
    max_retries: eff_retries,
    retry_base_delay_ms: eff_base_delay,
    retry_max_delay_ms: eff_max_delay,
    retry_seq: { val: init_retry_seq, },
    entity_map,
    col_types,
    derived_defs,
    mutable_cols,
    entity_state_cols,
    state_col_by_state,
    outboxes_by_ent,
    timers_by_ent,
    timer_by_name,
    external_processes_by_ent,
    external_process_by_name,
    fk_targets,
    executed_op_tag_counts_map: Map([]),
  }
}

///|
/// Creates an independent, non-colliding PRNG stream for one retry loop invocation
/// by mixing the Engine's monotonic counter with `@async.now()` through SplitMix64.
fn Engine::new_retry_rng(self : Engine) -> DetRng {
  self.retry_seq.val = self.retry_seq.val + 1UL
  let now_bits = @async.now().reinterpret_as_uint64()
  let mut z = self.retry_seq.val ^ (now_bits * 0x9E3779B97F4A7C15UL)
  z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9UL
  z = (z ^ (z >> 27)) * 0x94D049BB133111EBUL
  z = z ^ (z >> 31)
  DetRng::new(z.reinterpret_as_int64())
}

///|
/// Computes a full-jitter exponential backoff delay in `[0, min(max_delay_ms, base_delay_ms * 2^(attempt-1))]` ms.
/// Returns `0` immediately when `base_delay_ms <= 0` or `max_delay_ms <= 0`.
fn compute_retry_backoff_delay_ms(
  base_delay_ms : Int32,
  max_delay_ms : Int32,
  rng : DetRng,
  attempt : Int32,
) -> Int32 {
  if base_delay_ms <= 0 || max_delay_ms <= 0 {
    return 0
  }
  let shift = if attempt <= 1 {
    0
  } else if attempt - 1 > 20 {
    20
  } else {
    attempt - 1
  }
  let base64 = base_delay_ms.to_int64()
  let max64 = max_delay_ms.to_int64()
  let exp_cap64 = base64 << shift
  let cap64 = if exp_cap64 > max64 { max64 } else { exp_cap64 }
  let bound = (cap64 + 1L).reinterpret_as_uint64()
  (rng.next_u64() % bound).to_int()
}

///|
/// Sleeps a full-jitter exponential backoff delay `uniform(0..=min(max_delay, base * 2^(attempt-1)))`
/// milliseconds before retrying a `40001`/`40P01`/`55P03` conflict.
/// Skips sleeping immediately when `retry_base_delay_ms == 0`.
async fn Engine::sleep_retry_backoff(
  self : Engine,
  rng : DetRng,
  attempt : Int32,
) -> Unit noraise {
  let delay_ms = compute_retry_backoff_delay_ms(
    self.retry_base_delay_ms,
    self.retry_max_delay_ms,
    rng,
    attempt,
  )
  if delay_ms > 0 {
    @async.sleep(delay_ms)
  }
}

///|
/// Opens an `Engine`, verifies PostgreSQL 18+ (`server_version_num >= 180000`),
/// and installs all compiled PostgreSQL 18 DDL tables and indexes.
pub async fn Engine::open(
  driver : &@driver.DatabaseDriver,
  plan : @plan.CompiledPlan,
  max_retries~ : Int32 = 8,
  retry_base_delay_ms~ : Int32 = 120,
  retry_max_delay_ms~ : Int32 = 4000,
) -> Engine raise EngineError {
  let eng = Engine::new(
    driver,
    plan,
    max_retries~,
    retry_base_delay_ms~,
    retry_max_delay_ms~,
  )
  let rows = eng.driver.query("SHOW server_version_num", []) catch {
    err => raise map_non_tx_driver_error(err)
  }
  if rows.length() > 0 {
    match rows[0].get_at(0) {
      Some(@driver.SqlValue::Text(s)) => {
        let ver = parse_int32_simple(s)
        if ver > 0 && ver < 180000 {
          raise EngineError::UnsupportedServerVersion(version_num=ver)
        }
      }
      Some(@driver.SqlValue::Int(n)) => {
        let ver = n.to_int()
        if ver > 0 && ver < 180000 {
          raise EngineError::UnsupportedServerVersion(version_num=ver)
        }
      }
      _ => ()
    }
  }
  eng.install_schema()
  eng
}

///|
pub fn Engine::plan(self : Engine) -> @plan.CompiledPlan {
  self.plan
}

///|
pub fn Engine::compiled_sql(self : Engine) -> @sql_compiler.CompiledSqlBundle {
  self.compiled_sql
}

///|
fn Engine::record_executed_op_tag(
  self : Engine,
  tag : @sql_compiler.PlanOpTag,
) -> Unit {
  let cur = self.executed_op_tag_counts_map.get(tag).unwrap_or(0)
  self.executed_op_tag_counts_map[tag] = cur + 1
}

///|
/// Resets the recorded `PlanOpTag` set and execution counts observed during actual
/// PostgreSQL SQL execution.
pub fn Engine::reset_executed_op_tags(self : Engine) -> Unit {
  self.executed_op_tag_counts_map.clear()
}

///|
/// Returns the deterministically sorted set of `PlanOpTag`s actually executed against
/// PostgreSQL on this `Engine` since construction or the last `reset_executed_op_tags()`.
pub fn Engine::executed_op_tags(
  self : Engine,
) -> ReadOnlyArray[@sql_compiler.PlanOpTag] {
  let tags : Array[@sql_compiler.PlanOpTag] = []
  for tag, count in self.executed_op_tag_counts_map {
    if count > 0 {
      tags.push(tag)
    }
  }
  tags.sort_by(Compare::compare)
  ReadOnlyArray::from_array(tags)
}

///|
/// Returns the deterministically sorted `(PlanOpTag, count)` pairs for all SQL plan
/// operators actually executed against PostgreSQL on this `Engine` since construction
/// or the last `reset_executed_op_tags()`.
pub fn Engine::executed_op_tag_counts(
  self : Engine,
) -> ReadOnlyArray[(@sql_compiler.PlanOpTag, Int32)] {
  let pairs : Array[(@sql_compiler.PlanOpTag, Int32)] = []
  for tag, count in self.executed_op_tag_counts_map {
    if count > 0 {
      pairs.push((tag, count))
    }
  }
  pairs.sort_by(fn(a, b) { Compare::compare(a.0, b.0) })
  ReadOnlyArray::from_array(pairs)
}

///|
fn parse_int32_simple(s : String) -> Int32 {
  let mut acc : Int32 = 0
  let mut neg = false
  let mut started = false
  for ch in s {
    if !started && ch == '-' {
      neg = true
      started = true
    } else if ch >= '0' && ch <= '9' {
      started = true
      acc = acc * 10 + (ch.to_int() - '0'.to_int())
    } else if started {
      break
    }
  }
  if neg {
    -acc
  } else {
    acc
  }
}

///|
fn parse_int64_simple(s : String) -> Int64 {
  let mut acc : Int64 = 0L
  let mut neg = false
  let mut started = false
  for ch in s {
    if !started && ch == '-' {
      neg = true
      started = true
    } else if ch >= '0' && ch <= '9' {
      started = true
      acc = acc * 10L + (ch.to_int() - '0'.to_int()).to_int64()
    } else if started {
      break
    }
  }
  if neg {
    -acc
  } else {
    acc
  }
}

///|
fn driver_error_message(err : @driver.DriverError) -> String {
  match err {
    @driver.DriverError::ConnectionFailed(m) => "ConnectionFailed: \{m}"
    @driver.DriverError::QueryFailed(sqlstate~, message~) =>
      match sqlstate {
        Some(s) => "QueryFailed(\{s}): \{message}"
        None => "QueryFailed: \{message}"
      }
    @driver.DriverError::UniqueViolation(constraint~, message~) =>
      match constraint {
        Some(c) => "UniqueViolation(\{c}): \{message}"
        None => "UniqueViolation: \{message}"
      }
    @driver.DriverError::CheckViolation(constraint~, message~) =>
      match constraint {
        Some(c) => "CheckViolation(\{c}): \{message}"
        None => "CheckViolation: \{message}"
      }
    @driver.DriverError::ForeignKeyViolation(message~) =>
      "ForeignKeyViolation: \{message}"
    @driver.DriverError::NotNullViolation(column~, message~) =>
      match column {
        Some(c) => "NotNullViolation(\{c}): \{message}"
        None => "NotNullViolation: \{message}"
      }
    @driver.DriverError::RetryableConflict(sqlstate~, message~) =>
      match sqlstate {
        Some(s) => "RetryableConflict(\{s}): \{message}"
        None => "RetryableConflict: \{message}"
      }
    @driver.DriverError::TransactionCapability(m) =>
      "TransactionCapability: \{m}"
    @driver.DriverError::ConnectionBusy(m) => "ConnectionBusy: \{m}"
    @driver.DriverError::Closed => "Closed"
    @driver.DriverError::Unsupported(m) => "Unsupported: \{m}"
  }
}

///|
fn map_non_tx_driver_error(err : @driver.DriverError) -> EngineError {
  let msg = driver_error_message(err)
  match err.classify(during_commit=false) {
    @driver.DriverFailureKind::ConnectionLost =>
      EngineError::ConnectionLost(message=msg)
    @driver.DriverFailureKind::IndeterminateCommit =>
      EngineError::IndeterminateCommit(message=msg)
    @driver.DriverFailureKind::ConstraintRefused(sqlstate~, constraint~) =>
      EngineError::ConstraintRefused(sqlstate~, constraint~, message=msg)
    _ => EngineError::DriverFailure(message=msg)
  }
}
