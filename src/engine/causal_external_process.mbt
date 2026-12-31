///|
/// Deterministic logical operation idempotency key for an armed external process attempt (`D-08.3`):
/// `op_idempotency_key = sha256(process_name || ":" || host_id || ":" || attempt_fence)`.
pub fn compute_external_process_op_key(
  process_name : String,
  host_id : String,
  attempt_fence : Int64,
) -> String {
  @digest.sha256_hex("\{process_name}:\{host_id}:\{attempt_fence}")
}

///|
/// Deterministic late-success compensation idempotency key derived strictly from the original
/// logical attempt (`D-08.3`, NEVER incorporating `provider_receipt_id`):
/// `compensation_idempotency_key = sha256(process_name || ":comp:" || compensation_kind || ":" || host_id || ":" || matched_attempt_fence)`.
pub fn compute_external_process_compensation_key(
  process_name : String,
  compensation_kind : String,
  host_id : String,
  matched_attempt_fence : Int64,
) -> String {
  @digest.sha256_hex(
    "\{process_name}:comp:\{compensation_kind}:\{host_id}:\{matched_attempt_fence}",
  )
}

///|
fn adapter_contract_to_sql(c : @ontology.AdapterIdempotencyContract) -> String {
  match c {
    @ontology.AdapterIdempotencyContract::AtomicIdempotent =>
      "atomic_idempotent"
    @ontology.AdapterIdempotencyContract::NonIdempotent => "non_idempotent"
  }
}

///|
fn parse_adapter_contract(s : String) -> @ontology.AdapterIdempotencyContract {
  match s {
    "non_idempotent" => @ontology.AdapterIdempotencyContract::NonIdempotent
    _ => @ontology.AdapterIdempotencyContract::AtomicIdempotent
  }
}

///|
fn parse_receipt_status(s : String) -> ReceiptStatus {
  match s {
    "pending" => ReceiptStatus::Pending
    "settled" => ReceiptStatus::Settled
    "failed_manual_review" => ReceiptStatus::FailedManualReview
    "dismissed" => ReceiptStatus::Dismissed
    _ => ReceiptStatus::Pending
  }
}

///|
fn parse_ep_attempt_status(s : String) -> ExternalProcessAttemptStatus {
  match s {
    "pending" => ExternalProcessAttemptStatus::Pending
    "processing" => ExternalProcessAttemptStatus::Processing
    "awaiting_reconciliation" =>
      ExternalProcessAttemptStatus::AwaitingReconciliation
    "settled" => ExternalProcessAttemptStatus::Settled
    "dead_letter" => ExternalProcessAttemptStatus::DeadLetter
    _ => ExternalProcessAttemptStatus::Pending
  }
}

///|
/// Splits a `causal_root_key` of the form `"<Entity>:<id>"` at its first `':'`.
/// Returns `("", "")` when no `':'` is present so entity-prefixed timers never spuriously
/// match an empty `id`, while full-key-column timers `(None, Some(full_key_col))` still match `$1`.
fn split_causal_root_key(key : String) -> (String, String) {
  let chars = key.to_array()
  let mut idx : Int32 = -1
  for i = 0; i < chars.length(); i = i + 1 {
    if chars[i] == ':' {
      idx = i
      break
    }
  }
  if idx < 0 {
    ("", "")
  } else {
    (
      key.clamped_view(end=idx).to_owned(),
      key.clamped_view(start=idx + 1).to_owned(),
    )
  }
}

///|
/// Exact symmetric predicate matching `@sql_compiler.compile_causal_root_earliest_due_timer_op`
/// across all 6 `(causal_root_entity, causal_root_col)` combinations (`DEF-C37-01`).
/// Returns `false` ONLY when it is statically provable that at most ONE single-row PK timer
/// instance in the entire schema can match `root_ent` (so `CausalRootEarliestDueTimer` can be
/// elided with 100% behavioral equivalence).
fn causal_root_needs_multi_timer_arbitration(
  root_ent : String,
  timers : ReadOnlyArray[@ontology.TimerDecl],
) -> Bool {
  let mut match_count : Int32 = 0
  let mut any_non_pk = false
  for tm in timers {
    let matches_root = match (tm.causal_root_entity, tm.causal_root_col) {
      (Some(re), _) => root_ent.length() > 0 && re == root_ent
      (None, Some(c)) =>
        if c == "id" {
          root_ent.length() > 0 && tm.host_entity == root_ent
        } else {
          true
        }
      (None, None) => root_ent.length() > 0 && tm.host_entity == root_ent
    }
    if matches_root {
      match_count = match_count + 1
      match tm.causal_root_col {
        Some(c) => if c != "id" { any_non_pk = true }
        None => ()
      }
    }
  }
  match_count >= 2 || (match_count == 1 && any_non_pk)
}

///|
/// Resolves `causal_root_key` from a host row map according to `(causal_root_entity, causal_root_col)`.
fn resolve_causal_root_key_from_row(
  host_entity : String,
  host_id : String,
  rmap : Map[String, @driver.SqlValue],
  causal_root_entity : String?,
  causal_root_col : String?,
) -> String? {
  match (causal_root_entity, causal_root_col) {
    (Some(re), None) => Some("\{re}:\{host_id}")
    (Some(re), Some(rc)) =>
      if rc == "id" {
        Some("\{re}:\{host_id}")
      } else {
        match rmap.get(rc) {
          Some(@driver.SqlValue::Text(v)) => Some("\{re}:\{v}")
          _ => None
        }
      }
    (None, None) => Some("\{host_entity}:\{host_id}")
    (None, Some(rc)) =>
      if rc == "id" {
        Some("\{host_entity}:\{host_id}")
      } else {
        match rmap.get(rc) {
          Some(@driver.SqlValue::Text(v)) => Some(v)
          _ => None
        }
      }
  }
}

///|
/// Exact 4-tuple comparison `(due_at_ms ASC, host_entity COLLATE "C" ASC, host_id COLLATE "C" ASC, timer_name COLLATE "C" ASC)`
/// matching PostgreSQL `COLLATE "C"` bytewise lexical order (`D-08.2`, `codex-review-r4 #7`).
fn compare_timer_tuple(
  a_due : Int64,
  a_ent : String,
  a_hid : String,
  a_tname : String,
  b_due : Int64,
  b_ent : String,
  b_hid : String,
  b_tname : String,
) -> Int32 {
  let c0 = a_due.compare(b_due)
  if c0 != 0 {
    return c0
  }
  let c1 = a_ent.lexical_compare(b_ent)
  if c1 != 0 {
    return c1
  }
  let c2 = a_hid.lexical_compare(b_hid)
  if c2 != 0 {
    return c2
  }
  a_tname.lexical_compare(b_tname)
}

///|
fn parse_unattributed_fields_json(raw : String?) -> ReadOnlyArray[String] {
  match raw {
    None => ReadOnlyArray::from_array([])
    Some(s) =>
      if s.length() == 0 {
        ReadOnlyArray::from_array([])
      } else {
        let j = @text.parse_json_strict(s) catch {
          _ => return ReadOnlyArray::from_array([])
        }
        match j {
          @json.Json::Array(arr) => {
            let out : Array[String] = []
            for item in arr {
              match item {
                @json.Json::String(f) => out.push(f)
                _ => ()
              }
            }
            ReadOnlyArray::from_array(out)
          }
          _ => ReadOnlyArray::from_array([])
        }
      }
  }
}

///|
fn row_to_external_receipt(r : @driver.SqlRow) -> ExternalReceiptRecord {
  let id = match r.get_at(0) {
    Some(@driver.SqlValue::Text(s)) => s
    _ => ""
  }
  let port_name = match r.get_at(1) {
    Some(@driver.SqlValue::Text(s)) => s
    _ => ""
  }
  let correlation_key = match r.get_at(2) {
    Some(@driver.SqlValue::Text(s)) => s
    _ => ""
  }
  let causal_root_key = match r.get_at(3) {
    Some(@driver.SqlValue::Text(s)) => s
    _ => ""
  }
  let receipt_seq = sql_value_as_int64(
    r.get_at(4).unwrap_or(@driver.SqlValue::Int(0L)),
  ).unwrap_or(0L)
  let provider_receipt_id = match r.get_at(5) {
    Some(@driver.SqlValue::Text(s)) => Some(s)
    _ => None
  }
  let received_at_ms = sql_value_as_int64(
    r.get_at(6).unwrap_or(@driver.SqlValue::Int(0L)),
  ).unwrap_or(0L)
  let status = match r.get_at(7) {
    Some(@driver.SqlValue::Text(s)) => parse_receipt_status(s)
    _ => ReceiptStatus::Pending
  }
  let payload_json = match r.get_at(8) {
    Some(@driver.SqlValue::Text(s)) => s
    _ => "{}"
  }
  let subject_entity = match r.get_at(9) {
    Some(@driver.SqlValue::Text(s)) => Some(s)
    _ => None
  }
  let subject_id = match r.get_at(10) {
    Some(@driver.SqlValue::Text(s)) => Some(s)
    _ => None
  }
  let unattr_raw = match r.get_at(11) {
    Some(@driver.SqlValue::Text(s)) => Some(s)
    _ => None
  }
  let last_error = match r.get_at(12) {
    Some(@driver.SqlValue::Text(s)) => Some(s)
    _ => None
  }
  let created_at_ms = sql_value_as_int64(
    r.get_at(13).unwrap_or(@driver.SqlValue::Int(0L)),
  ).unwrap_or(0L)
  let updated_at_ms = sql_value_as_int64(
    r.get_at(14).unwrap_or(@driver.SqlValue::Int(0L)),
  ).unwrap_or(0L)
  {
    id,
    port_name,
    correlation_key,
    causal_root_key,
    receipt_seq,
    provider_receipt_id,
    received_at_ms,
    status,
    payload_json,
    subject_entity,
    subject_id,
    unattributed_personal_fields: parse_unattributed_fields_json(unattr_raw),
    last_error,
    created_at_ms,
    updated_at_ms,
  }
}

///|
fn row_to_external_process_attempt(
  r : @driver.SqlRow,
) -> ExternalProcessAttempt {
  let id = match r.get_at(0) {
    Some(@driver.SqlValue::Text(s)) => s
    _ => ""
  }
  let tx_id = sql_value_as_int64(
    r.get_at(1).unwrap_or(@driver.SqlValue::Int(0L)),
  ).unwrap_or(0L)
  let process_name = match r.get_at(2) {
    Some(@driver.SqlValue::Text(s)) => s
    _ => ""
  }
  let host_entity = match r.get_at(3) {
    Some(@driver.SqlValue::Text(s)) => s
    _ => ""
  }
  let host_id = match r.get_at(4) {
    Some(@driver.SqlValue::Text(s)) => s
    _ => ""
  }
  let attempt_fence = sql_value_as_int64(
    r.get_at(5).unwrap_or(@driver.SqlValue::Int(0L)),
  ).unwrap_or(0L)
  let op_idempotency_key = match r.get_at(6) {
    Some(@driver.SqlValue::Text(s)) => s
    _ => ""
  }
  let compensation_kind = match r.get_at(7) {
    Some(@driver.SqlValue::Text(s)) => Some(s)
    _ => None
  }
  let source_process_name = match r.get_at(8) {
    Some(@driver.SqlValue::Text(s)) => Some(s)
    _ => None
  }
  let matched_attempt_fence = match r.get_at(9) {
    Some(v) => sql_value_as_int64(v)
    None => None
  }
  let causal_root_key = match r.get_at(10) {
    Some(@driver.SqlValue::Text(s)) => Some(s)
    _ => None
  }
  let subject_id = match r.get_at(11) {
    Some(@driver.SqlValue::Text(s)) => Some(s)
    _ => None
  }
  let idempotency_contract = match r.get_at(12) {
    Some(@driver.SqlValue::Text(s)) => parse_adapter_contract(s)
    _ => @ontology.AdapterIdempotencyContract::AtomicIdempotent
  }
  let payload_json = match r.get_at(13) {
    Some(@driver.SqlValue::Text(s)) => s
    _ => "{}"
  }
  let status = match r.get_at(14) {
    Some(@driver.SqlValue::Text(s)) => parse_ep_attempt_status(s)
    _ => ExternalProcessAttemptStatus::Pending
  }
  let attempts = sql_value_as_int64(
      r.get_at(15).unwrap_or(@driver.SqlValue::Int(0L)),
    )
    .unwrap_or(0L)
    .to_int()
  let max_attempts = sql_value_as_int64(
      r.get_at(16).unwrap_or(@driver.SqlValue::Int(5L)),
    )
    .unwrap_or(5L)
    .to_int()
  let base_backoff_ms = sql_value_as_int64(
    r.get_at(17).unwrap_or(@driver.SqlValue::Int(1000L)),
  ).unwrap_or(1000L)
  let max_backoff_ms = sql_value_as_int64(
    r.get_at(18).unwrap_or(@driver.SqlValue::Int(60000L)),
  ).unwrap_or(60000L)
  let timeout_ms = sql_value_as_int64(
    r.get_at(19).unwrap_or(@driver.SqlValue::Int(30000L)),
  ).unwrap_or(30000L)
  let next_attempt_at_ms = sql_value_as_int64(
    r.get_at(20).unwrap_or(@driver.SqlValue::Int(0L)),
  ).unwrap_or(0L)
  let claim_lease_token = match r.get_at(21) {
    Some(@driver.SqlValue::Text(s)) => Some(s)
    _ => None
  }
  let lease_owner = match r.get_at(22) {
    Some(@driver.SqlValue::Text(s)) => Some(s)
    _ => None
  }
  let lease_until_ms = match r.get_at(23) {
    Some(v) => sql_value_as_int64(v)
    None => None
  }
  let dispatch_started_at_ms = match r.get_at(24) {
    Some(v) => sql_value_as_int64(v)
    None => None
  }
  let settled_outcome = match r.get_at(25) {
    Some(@driver.SqlValue::Text(s)) => Some(s)
    _ => None
  }
  let provider_receipt_id = match r.get_at(26) {
    Some(@driver.SqlValue::Text(s)) => Some(s)
    _ => None
  }
  let last_error = match r.get_at(27) {
    Some(@driver.SqlValue::Text(s)) => Some(s)
    _ => None
  }
  {
    id,
    tx_id,
    process_name,
    host_entity,
    host_id,
    attempt_fence,
    op_idempotency_key,
    compensation_kind,
    source_process_name,
    matched_attempt_fence,
    causal_root_key,
    subject_id,
    idempotency_contract,
    payload_json,
    status,
    attempts,
    max_attempts,
    base_backoff_ms,
    max_backoff_ms,
    timeout_ms,
    next_attempt_at_ms,
    claim_lease_token,
    lease_owner,
    lease_until_ms,
    dispatch_started_at_ms,
    settled_outcome,
    provider_receipt_id,
    last_error,
  }
}

///|
/// Persists an inbound external receipt into `"_ExternalReceipt_"` inside a `SERIALIZABLE`
/// transaction whose standalone first SQL statement is the `"_CausalRoot_"` version-anchor UPSERT (`D-08.2`).
/// Preserves raw `received_at_ms` verbatim, allocates monotonic `receipt_seq` per `(port_name, correlation_key)`,
/// deduplicates idempotently on `(port_name, provider_receipt_id)`, and stores M-04 erasure metadata.
pub async fn Engine::ingest_external_receipt(
  self : Engine,
  port_name~ : String,
  correlation_key~ : String,
  causal_root_key~ : String,
  received_at_ms~ : Int64,
  payload_json~ : String,
  provider_receipt_id~ : String? = None,
  subject_entity~ : String? = None,
  subject_id~ : String? = None,
  unattributed_personal_fields~ : Array[String] = [],
  initial_manual_review_reason~ : String? = None,
  now_ms~ : Int64? = None,
) -> ExternalReceiptRecord raise EngineError {
  if port_name.length() == 0 {
    raise EngineError::InvalidParam(
      name="port_name",
      reason="port_name must not be empty",
    )
  }
  if correlation_key.length() == 0 {
    raise EngineError::InvalidParam(
      name="correlation_key",
      reason="correlation_key must not be empty",
    )
  }
  if causal_root_key.length() == 0 {
    raise EngineError::InvalidParam(
      name="causal_root_key",
      reason="causal_root_key must not be empty",
    )
  }
  let parsed_payload = @text.parse_json_strict(payload_json) catch {
    _ =>
      raise EngineError::InvalidParam(
        name="payload_json",
        reason="invalid JSON payload",
      )
  }
  let canonical_payload = @text.json_text(
    @text.json_with_sorted_keys(parsed_payload),
  )
  let unattr_json : @driver.SqlValue = if unattributed_personal_fields.length() >
    0 {
    let arr : Array[@json.Json] = []
    for f in unattributed_personal_fields {
      arr.push(@json.Json::string(f))
    }
    @driver.SqlValue::Text(@text.json_text(@json.Json::array(arr)))
  } else {
    @driver.SqlValue::Null
  }
  let (init_status, init_err) = match initial_manual_review_reason {
    Some(r) => ("failed_manual_review", @driver.SqlValue::Text(r))
    None => ("pending", @driver.SqlValue::Null)
  }
  let created_ms = now_ms.unwrap_or(received_at_ms)
  let anchor_sql = match @sql_compiler.compile_causal_root_anchor_upsert_op() {
    @sql_compiler.SqlPlanOp::CausalRootAnchorUpsert(sql~) => sql
    _ => ""
  }
  let ingest_sql = match @sql_compiler.compile_external_receipt_ingest_op() {
    @sql_compiler.SqlPlanOp::ExternalReceiptIngest(sql~) => sql
    _ => ""
  }

  let mut last_retry_sqlstate : String? = None
  let mut last_retry_msg : String = ""
  let retry_rng = self.new_retry_rng()

  for attempt = 1; attempt <= self.max_retries; attempt = attempt + 1 {
    let tx = self.driver.begin_transaction(@driver.IsolationLevel::Serializable) catch {
      err =>
        match err.classify(during_commit=false) {
          @driver.DriverFailureKind::RetryableConflict => {
            last_retry_sqlstate = extract_sqlstate_from_driver_error(err)
            last_retry_msg = driver_error_message(err)
            if attempt < self.max_retries {
              self.sleep_retry_backoff(retry_rng, attempt)
              continue
            }
            raise EngineError::RetryExhausted(
              attempts=attempt,
              last_sqlstate=last_retry_sqlstate,
              message=last_retry_msg,
            )
          }
          _ => raise map_non_tx_driver_error(err)
        }
    }

    let attempt_res : Result[
      ExternalReceiptRecord,
      (EngineError, Bool, String?, String),
    ] = try {
      // 0. Shared erasure fairness gates (`1..9999` ASC) BEFORE `"_CausalRoot_"` UPSERT (`N-03`)
      let ing_extra : Array[String] = match subject_entity {
        Some(se) => [se]
        None => []
      }
      let ing_eg = self.collect_erasure_gates_for_causal_root(
        causal_root_key, ing_extra,
      )
      if ing_eg.length() > 0 {
        let _ = self.acquire_erasure_gates_in_tx(tx, ing_eg, exclusive=false)
      }
      // Standalone FIRST SQL statement: `"_CausalRoot_"` version-anchor UPSERT (`D-08.2`)
      let _ = tx.execute(anchor_sql, [@driver.SqlValue::Text(causal_root_key)]) catch {
        err => raise map_tx_error(err, tx, during_commit=false)
      }
      self.record_executed_op_tag(
        @sql_compiler.PlanOpTag::CausalRootAnchorUpsertTag,
      )
      let rows = tx.query(ingest_sql, [
        @driver.SqlValue::Text(port_name),
        @driver.SqlValue::Text(correlation_key),
        @driver.SqlValue::Text(causal_root_key),
        @driver.SqlValue::Int(received_at_ms),
        @driver.SqlValue::Text(canonical_payload),
        match provider_receipt_id {
          Some(s) => @driver.SqlValue::Text(s)
          None => @driver.SqlValue::Null
        },
        @driver.SqlValue::Text(init_status),
        match subject_entity {
          Some(s) => @driver.SqlValue::Text(s)
          None => @driver.SqlValue::Null
        },
        match subject_id {
          Some(s) => @driver.SqlValue::Text(s)
          None => @driver.SqlValue::Null
        },
        unattr_json,
        init_err,
        @driver.SqlValue::Int(created_ms),
      ]) catch {
        err => raise map_tx_error(err, tx, during_commit=false)
      }
      self.record_executed_op_tag(
        @sql_compiler.PlanOpTag::ExternalReceiptIngestTag,
      )
      if rows.length() == 0 {
        raise EngineError::DriverFailure(
          message="ExternalReceiptIngest returned 0 rows",
        )
      }
      Ok(row_to_external_receipt(rows[0]))
    } catch {
      EngineError::DriverFailure(message~) => {
        let (is_ret, ss_opt, clean_msg) = parse_retryable_driver_failure(
          message,
        )
        if is_ret {
          Err(
            (
              EngineError::DriverFailure(message=clean_msg),
              true,
              ss_opt,
              clean_msg,
            ),
          )
        } else {
          Err((EngineError::DriverFailure(message~), false, None, message))
        }
      }
      err => Err((err, false, None, ""))
    }

    match attempt_res {
      Err((err, should_retry, sqlstate_opt, msg)) => {
        self.driver.rollback(tx) catch {
          _ => ()
        }
        if should_retry {
          last_retry_sqlstate = sqlstate_opt
          last_retry_msg = msg
          if attempt < self.max_retries {
            self.sleep_retry_backoff(retry_rng, attempt)
            continue
          }
          raise EngineError::RetryExhausted(
            attempts=attempt,
            last_sqlstate=last_retry_sqlstate,
            message=last_retry_msg,
          )
        }
        raise err
      }
      Ok(rec) => {
        let commit_res : Result[Unit, @driver.DriverError] = try {
          self.driver.commit(tx)
          Ok(())
        } catch {
          err => Err(err)
        }
        match commit_res {
          Ok(_) => return rec
          Err(cerr) => {
            if is_retryable_driver_error(cerr, tx, during_commit=true) {
              last_retry_sqlstate = extract_sqlstate_from_driver_error(cerr)
              last_retry_msg = driver_error_message(cerr)
              if attempt < self.max_retries {
                self.sleep_retry_backoff(retry_rng, attempt)
                continue
              }
              raise EngineError::RetryExhausted(
                attempts=attempt,
                last_sqlstate=last_retry_sqlstate,
                message=last_retry_msg,
              )
            }
            raise map_tx_error(cerr, tx, during_commit=true)
          }
        }
      }
    }
  }

  raise EngineError::RetryExhausted(
    attempts=self.max_retries,
    last_sqlstate=last_retry_sqlstate,
    message=last_retry_msg,
  )
}

///|
/// Settles a persisted `"_ExternalReceipt_"` inside a `SERIALIZABLE` transaction under:
/// 1. Standalone first-statement `"_CausalRoot_"` version-anchor UPSERT (`D-08.2`);
/// 2. Strict per-`(port_name, correlation_key)` `receipt_seq` head check;
/// 3. Borrowed `effective_at_ms = MIN(received_at_ms)` across all open receipts on `causal_root_key`
///    arbitrated symmetrically against ALL armed due timers (`due_at_ms <= now_ms`) on `causal_root_key`
///    (`head` wins iff no armed due timer has `due_at_ms < effective_at_ms`, so `Receipt@100 == Timer@100`
///    prioritizes the receipt while `Timer@100 < Receipt@101` yields to the overdue timer);
/// 4. Optional atomic execution of a declared business interaction OR fenced `ExternalProcess` settlement.
pub async fn Engine::settle_external_receipt(
  self : Engine,
  receipt_id~ : String,
  now_ms~ : Int64,
  causal_root_key~ : String? = None,
  interaction_name~ : String? = None,
  input~ : DispatchInput? = None,
  external_process_settlement~ : ExternalProcessReceiptBinding? = None,
) -> ReceiptSettleOutcome raise EngineError {
  if receipt_id.length() == 0 {
    raise EngineError::InvalidParam(
      name="receipt_id",
      reason="receipt_id must not be empty",
    )
  }
  if interaction_name is Some(_) && external_process_settlement is Some(_) {
    raise EngineError::InvalidParam(
      name="interaction_name",
      reason="cannot specify both interaction_name and external_process_settlement",
    )
  }

  // Resolve `causal_root_key` (and `subject_entity` when erasure plans exist) by PK before opening `SERIALIZABLE` tx
  let mut rcpt_subject_ent : String? = None
  let resolved_crk = match causal_root_key {
    Some(k) => {
      if self.plan.erasure_plans().length() > 0 {
        let pre_se = self.driver.query(
          "SELECT \"subject_entity\" FROM \"_ExternalReceipt_\" WHERE \"id\" = $1::text",
          [@driver.SqlValue::Text(receipt_id)],
        ) catch {
          err => raise map_non_tx_driver_error(err)
        }
        if pre_se.length() > 0 {
          match pre_se[0].get_at(0) {
            Some(@driver.SqlValue::Text(s)) => rcpt_subject_ent = Some(s)
            _ => ()
          }
        }
      }
      k
    }
    None => {
      let pre = self.driver.query(
        "SELECT \"causal_root_key\", \"subject_entity\" FROM \"_ExternalReceipt_\" WHERE \"id\" = $1::text",
        [@driver.SqlValue::Text(receipt_id)],
      ) catch {
        err => raise map_non_tx_driver_error(err)
      }
      if pre.length() == 0 {
        raise EngineError::InvalidParam(
          name="receipt_id",
          reason="unknown external receipt '\{receipt_id}'",
        )
      }
      match pre[0].get_at(1) {
        Some(@driver.SqlValue::Text(s)) => rcpt_subject_ent = Some(s)
        _ => ()
      }
      match pre[0].get_at(0) {
        Some(@driver.SqlValue::Text(s)) => s
        _ =>
          raise EngineError::InvalidParam(
            name="receipt_id",
            reason="missing causal_root_key on receipt '\{receipt_id}'",
          )
      }
    }
  }

  // Pre-resolve interaction declaration/plan if bound
  let bound_inter : (
    @plan.CompiledInteractionPlan,
    @ontology.InteractionDecl,
    Array[RuntimeDecl],
    Array[RuntimeDecl],
    DispatchInput,
  )? = match interaction_name {
    Some(iname) => {
      let cip = match self.plan.interaction(iname) {
        Some(p) => p
        None => raise EngineError::UnknownInteraction(name=iname)
      }
      let idecl = match self.plan.interaction_decl(iname) {
        Some(d) => d
        None => raise EngineError::UnknownInteraction(name=iname)
      }
      if !idecl.allow_external_receipt {
        raise EngineError::InvalidParam(
          name="interaction_name",
          reason="interaction '\{iname}' does not declare allow_external_receipt=true",
        )
      }
      let (rds, rls) = self.build_runtime_decls_for_interaction(idecl)
      let inp = input.unwrap_or(DispatchInput::new(now_ms~))
      Some((cip, idecl, rds, rls, inp))
    }
    None => None
  }

  let anchor_sql = match @sql_compiler.compile_causal_root_anchor_upsert_op() {
    @sql_compiler.SqlPlanOp::CausalRootAnchorUpsert(sql~) => sql
    _ => ""
  }
  let arb_sql = match
    @sql_compiler.compile_external_receipt_arbitrate_head_op() {
    @sql_compiler.SqlPlanOp::ExternalReceiptArbitrateHead(sql~) => sql
    _ => ""
  }
  let mark_sql = match @sql_compiler.compile_external_receipt_mark_status_op() {
    @sql_compiler.SqlPlanOp::ExternalReceiptMarkStatus(sql~) => sql
    _ => ""
  }
  let (root_ent, root_id) = split_causal_root_key(resolved_crk)
  let earliest_timer_sql = match
    @sql_compiler.compile_causal_root_earliest_due_timer_op(
      root_ent,
      self.plan.timers(),
    ) {
    @sql_compiler.SqlPlanOp::CausalRootEarliestDueTimer(sql~, ..) => sql
    _ => ""
  }

  let mut last_retry_sqlstate : String? = None
  let mut last_retry_msg : String = ""
  let retry_rng = self.new_retry_rng()

  for attempt = 1; attempt <= self.max_retries; attempt = attempt + 1 {
    let tx = self.driver.begin_transaction(@driver.IsolationLevel::Serializable) catch {
      err =>
        match err.classify(during_commit=false) {
          @driver.DriverFailureKind::RetryableConflict => {
            last_retry_sqlstate = extract_sqlstate_from_driver_error(err)
            last_retry_msg = driver_error_message(err)
            if attempt < self.max_retries {
              self.sleep_retry_backoff(retry_rng, attempt)
              continue
            }
            raise EngineError::RetryExhausted(
              attempts=attempt,
              last_sqlstate=last_retry_sqlstate,
              message=last_retry_msg,
            )
          }
          _ => raise map_non_tx_driver_error(err)
        }
    }

    let attempt_res : Result[
      ReceiptSettleOutcome,
      (EngineError, Bool, String?, String),
    ] = try {
      // 0. Acquire shared erasure fairness gates (`1..9999` ASC) BEFORE `"_CausalRoot_"` UPSERT (`N-03`, `N-06`)
      let rcpt_eg_set : Map[Int64, Bool] = Map([])
      let rcpt_eg_arr : Array[Int64] = []
      fn add_rcpt_eg(gid : Int64) -> Unit {
        if gid > 0L && !rcpt_eg_set.contains(gid) {
          rcpt_eg_set[gid] = true
          rcpt_eg_arr.push(gid)
        }
      }
      let rcpt_extra : Array[String] = match rcpt_subject_ent {
        Some(se) => [se]
        None => []
      }
      for
        gid in self.collect_erasure_gates_for_causal_root(
          resolved_crk, rcpt_extra,
        ) {
        add_rcpt_eg(gid)
      }
      match bound_inter {
        Some((cip, _, _, _, _)) =>
          for gid in cip.required_erasure_gates {
            add_rcpt_eg(gid)
          }
        None => ()
      }
      match external_process_settlement {
        Some(binding) =>
          match self.external_process_by_name.get(binding.process_name) {
            Some(ep_decl) =>
              for
                gid in self.collect_erasure_gates_for_external_process(ep_decl) {
                add_rcpt_eg(gid)
              }
            None => ()
          }
        None => ()
      }
      if rcpt_eg_arr.length() > 0 {
        let _ = self.acquire_erasure_gates_in_tx(
          tx,
          rcpt_eg_arr,
          exclusive=false,
        )
      }

      // 0b. Plan 1A (`D-01`): if bound interaction uses `ReadCommitted`, acquire its
      //     `"_Gate_Group_<gid>"` in `EXCLUSIVE` mode STRICTLY BEFORE Step 1 `"_CausalRoot_"`
      //     UPSERT freezes the `SERIALIZABLE` snapshot `S0`.
      //     Global lock order: `_Gate_Erasure_ < _Gate_Group_ < "_CausalRoot_" < "_ExternalReceipt_" < _Gate_Scc_ < business rows`.
      let mut preacquired_excl_group_gate = false
      match bound_inter {
        Some((cip, idecl, _, _, _)) =>
          if cip.isolation == @plan.IsolationLevel::ReadCommitted {
            match cip.group_gate_mode {
              @plan.GroupGateMode::Shared(gate_id~)
              | @plan.GroupGateMode::Exclusive(gate_id~) => {
                let _ = self.acquire_table_gates_in_tx(
                  tx,
                  [@sql_compiler.group_gate_table_name(gate_id)],
                  exclusive=true,
                )
                preacquired_excl_group_gate = true
              }
              @plan.GroupGateMode::NoGate =>
                raise EngineError::SafetyViolation(
                  kind="EXTERNAL_RECEIPT_NOGATE",
                  detail="ReadCommitted interaction '\{idecl.name}' bound to settle_external_receipt must not use GroupGateMode::NoGate",
                )
            }
          }
        None => ()
      }

      // 1. Standalone FIRST SQL statement: `"_CausalRoot_"` version-anchor UPSERT (`D-08.2`)
      let _ = tx.execute(anchor_sql, [@driver.SqlValue::Text(resolved_crk)]) catch {
        err => raise map_tx_error(err, tx, during_commit=false)
      }
      self.record_executed_op_tag(
        @sql_compiler.PlanOpTag::CausalRootAnchorUpsertTag,
      )

      // 2. Lock receipt, verify head-of-sequence, and compute borrowed `effective_at_ms`
      let a_rows = tx.query(arb_sql, [
        @driver.SqlValue::Text(receipt_id),
        @driver.SqlValue::Text(resolved_crk),
      ]) catch {
        err => raise map_tx_error(err, tx, during_commit=false)
      }
      self.record_executed_op_tag(
        @sql_compiler.PlanOpTag::ExternalReceiptArbitrateHeadTag,
      )
      if a_rows.length() == 0 {
        raise EngineError::InvalidParam(
          name="receipt_id",
          reason="unknown external receipt '\{receipt_id}'",
        )
      }
      let r0 = a_rows[0]
      let cur_status = match r0.get_at(1) {
        Some(@driver.SqlValue::Text(s)) => s
        _ => ""
      }
      let actual_crk = match r0.get_at(2) {
        Some(@driver.SqlValue::Text(s)) => s
        _ => ""
      }
      if actual_crk != resolved_crk {
        raise EngineError::InvalidParam(
          name="causal_root_key",
          reason="causal_root_key mismatch for receipt '\{receipt_id}'",
        )
      }
      if cur_status == "settled" || cur_status == "dismissed" {
        Ok(ReceiptSettleOutcome::AlreadySettled(receipt_id~))
      } else if cur_status == "failed_manual_review" {
        Ok(
          ReceiptSettleOutcome::MovedToManualReview(
            receipt_id~,
            reason="receipt is already in failed_manual_review",
          ),
        )
      } else {
        let blocking_id_opt = match r0.get_at(8) {
          Some(@driver.SqlValue::Text(s)) => Some(s)
          _ => None
        }
        match blocking_id_opt {
          Some(bid) => {
            let bseq = sql_value_as_int64(
              r0.get_at(9).unwrap_or(@driver.SqlValue::Int(0L)),
            ).unwrap_or(0L)
            Ok(
              ReceiptSettleOutcome::DeferredByEarlierReceipt(
                blocking_receipt_id=bid,
                blocking_seq=bseq,
              ),
            )
          }
          None => {
            let own_recv = sql_value_as_int64(
              r0.get_at(4).unwrap_or(@driver.SqlValue::Int(0L)),
            ).unwrap_or(0L)
            let effective_at_ms = match r0.get_at(10) {
              Some(v) => sql_value_as_int64(v).unwrap_or(own_recv)
              None => own_recv
            }
            let prov_rcpt_id : String? = match r0.get_at(5) {
              Some(@driver.SqlValue::Text(s)) => Some(s)
              _ => None
            }
            let unattr_raw = r0.get_at(7).unwrap_or(@driver.SqlValue::Null)

            // 3. Check ALL armed due timers (`due_at_ms <= now_ms`) on `causal_root_key`:
            //    yield iff an armed due timer exists with `T.due_at_ms < effective_at_ms`.
            //    (`Receipt@100 == Timer@100` does NOT satisfy `<` so receipt wins via `kind_rank 0 < 1`!)
            let t_rows = tx.query(earliest_timer_sql, [
              @driver.SqlValue::Text(resolved_crk),
              @driver.SqlValue::Text(root_id),
              @driver.SqlValue::Int(now_ms),
            ]) catch {
              err => raise map_tx_error(err, tx, during_commit=false)
            }
            self.record_executed_op_tag(
              @sql_compiler.PlanOpTag::CausalRootEarliestDueTimerTag,
            )
            let mut deferred_timer : ReceiptSettleOutcome? = None
            if t_rows.length() > 0 {
              let t_due = sql_value_as_int64(
                t_rows[0].get_at(0).unwrap_or(@driver.SqlValue::Int(0L)),
              ).unwrap_or(0L)
              if t_due < effective_at_ms {
                let t_ent = match t_rows[0].get_at(1) {
                  Some(@driver.SqlValue::Text(s)) => s
                  _ => ""
                }
                let t_hid = match t_rows[0].get_at(2) {
                  Some(@driver.SqlValue::Text(s)) => s
                  _ => ""
                }
                let t_name = match t_rows[0].get_at(3) {
                  Some(@driver.SqlValue::Text(s)) => s
                  _ => ""
                }
                deferred_timer = Some(
                  ReceiptSettleOutcome::DeferredByEarlierTimer(
                    timer_name=t_name,
                    host_entity=t_ent,
                    host_id=t_hid,
                    due_at_ms=t_due,
                  ),
                )
              }
            }

            match deferred_timer {
              Some(def) => Ok(def)
              None => {
                // 4. Receipt wins 5-tuple arbitration: execute bound interaction OR ExternalProcess settlement
                //    (mutually exclusive by entry validation above).
                //    - When `bound_inter` is `ReadCommitted`, `_Gate_Group_<gid>` EXCLUSIVE was already
                //      acquired in Step 0b before `"_CausalRoot_"` UPSERT (`preacquired_excl_group_gate=true`),
                //      so Step 4 skips duplicate group locking and sets `effective_exclusive_group_gate=true`.
                //    - When `bound_inter` is `Serializable`, `preacquired_excl_group_gate=false` and Step 4
                //      acquires `_Gate_Scc_` in strict order `ErasureGates < "_CausalRoot_" < "_ExternalReceipt_" < SCC Gates`.
                let mut dispatch_res : DispatchResult? = None
                let mut ep_settle_res : SettleOutcome? = None
                match bound_inter {
                  Some((cip, idecl, rds, rls, inp)) => {
                    let dr = self.execute_dispatch_body_in_tx(
                      tx,
                      cip,
                      idecl,
                      rds,
                      rls,
                      inp,
                      attempt,
                      preacquired_exclusive_group_gate=preacquired_excl_group_gate,
                      skip_erasure_gates=true,
                      acquired_erasure_gates=Some(rcpt_eg_set),
                    )
                    dispatch_res = Some(dr)
                  }
                  None => ()
                }
                match external_process_settlement {
                  Some(binding) => {
                    let sr = self.execute_settle_external_process_in_tx(
                      tx,
                      binding.process_name,
                      binding.host_id,
                      binding.attempt_fence,
                      binding.outcome,
                      prov_rcpt_id,
                      now_ms,
                      binding.extra_params,
                      attempt,
                      acquired_erasure_gates=Some(rcpt_eg_set),
                    )
                    ep_settle_res = Some(sr)
                  }
                  None => ()
                }

                // 5. Mark receipt settled atomically in the SAME transaction
                let _ = tx.query(mark_sql, [
                  @driver.SqlValue::Text(receipt_id),
                  @driver.SqlValue::Text("settled"),
                  @driver.SqlValue::Null,
                  unattr_raw,
                  @driver.SqlValue::Null,
                  @driver.SqlValue::Int(now_ms),
                ]) catch {
                  err => raise map_tx_error(err, tx, during_commit=false)
                }
                self.record_executed_op_tag(
                  @sql_compiler.PlanOpTag::ExternalReceiptMarkStatusTag,
                )
                Ok(
                  ReceiptSettleOutcome::Settled(
                    receipt_id~,
                    dispatch=dispatch_res,
                    process_settlement=ep_settle_res,
                  ),
                )
              }
            }
          }
        }
      }
    } catch {
      EngineError::DriverFailure(message~) => {
        let (is_ret, ss_opt, clean_msg) = parse_retryable_driver_failure(
          message,
        )
        if is_ret {
          Err(
            (
              EngineError::DriverFailure(message=clean_msg),
              true,
              ss_opt,
              clean_msg,
            ),
          )
        } else {
          Err((EngineError::DriverFailure(message~), false, None, message))
        }
      }
      err => Err((err, false, None, ""))
    }

    match attempt_res {
      Err((err, should_retry, sqlstate_opt, msg)) => {
        self.driver.rollback(tx) catch {
          _ => ()
        }
        if should_retry {
          last_retry_sqlstate = sqlstate_opt
          last_retry_msg = msg
          if attempt < self.max_retries {
            self.sleep_retry_backoff(retry_rng, attempt)
            continue
          }
          raise EngineError::RetryExhausted(
            attempts=attempt,
            last_sqlstate=last_retry_sqlstate,
            message=last_retry_msg,
          )
        }
        raise err
      }
      Ok(
        ReceiptSettleOutcome::AlreadySettled(_)
        | ReceiptSettleOutcome::DeferredByEarlierReceipt(..)
        | ReceiptSettleOutcome::DeferredByEarlierTimer(..)
        | ReceiptSettleOutcome::MovedToManualReview(..) as out,
      ) => {
        self.driver.rollback(tx) catch {
          _ => ()
        }
        return out
      }
      Ok(ReceiptSettleOutcome::Settled(..) as out) => {
        let commit_res : Result[Unit, @driver.DriverError] = try {
          self.driver.commit(tx)
          Ok(())
        } catch {
          err => Err(err)
        }
        match commit_res {
          Ok(_) => return out
          Err(cerr) => {
            if is_retryable_driver_error(cerr, tx, during_commit=true) {
              last_retry_sqlstate = extract_sqlstate_from_driver_error(cerr)
              last_retry_msg = driver_error_message(cerr)
              if attempt < self.max_retries {
                self.sleep_retry_backoff(retry_rng, attempt)
                continue
              }
              raise EngineError::RetryExhausted(
                attempts=attempt,
                last_sqlstate=last_retry_sqlstate,
                message=last_retry_msg,
              )
            }
            raise map_tx_error(cerr, tx, during_commit=true)
          }
        }
      }
    }
  }

  raise EngineError::RetryExhausted(
    attempts=self.max_retries,
    last_sqlstate=last_retry_sqlstate,
    message=last_retry_msg,
  )
}

///|
/// Moves a pending receipt to `failed_manual_review` inside a `SERIALIZABLE` transaction with:
/// - Standalone first-statement `"_CausalRoot_"` version-anchor UPSERT + bounded `40001`/`40P01` retry;
/// - In-transaction `FOR UPDATE` state check enforcing terminal-state immutability
///   (`settled` -> `Refused("RECEIPT_ALREADY_SETTLED")`, `dismissed` -> `Refused("RECEIPT_ALREADY_DISMISSED")`).
pub async fn Engine::mark_external_receipt_manual_review(
  self : Engine,
  receipt_id~ : String,
  reason~ : String,
  now_ms~ : Int64,
) -> Unit raise EngineError {
  if receipt_id.length() == 0 {
    raise EngineError::InvalidParam(
      name="receipt_id",
      reason="receipt_id must not be empty",
    )
  }
  // Read ONLY immutable `causal_root_key` (and `subject_entity`) pre-tx so `"_CausalRoot_"` UPSERT is standalone Stmt #1
  let pre = self.driver.query(
    "SELECT \"causal_root_key\", \"subject_entity\" FROM \"_ExternalReceipt_\" WHERE \"id\" = $1::text",
    [@driver.SqlValue::Text(receipt_id)],
  ) catch {
    err => raise map_non_tx_driver_error(err)
  }
  if pre.length() == 0 {
    raise EngineError::InvalidParam(
      name="receipt_id",
      reason="unknown external receipt '\{receipt_id}'",
    )
  }
  let crk = match pre[0].get_at(0) {
    Some(@driver.SqlValue::Text(s)) => s
    _ => ""
  }
  let mr_extra : Array[String] = match pre[0].get_at(1) {
    Some(@driver.SqlValue::Text(s)) => [s]
    _ => []
  }
  let mr_eg = self.collect_erasure_gates_for_causal_root(crk, mr_extra)
  let anchor_sql = match @sql_compiler.compile_causal_root_anchor_upsert_op() {
    @sql_compiler.SqlPlanOp::CausalRootAnchorUpsert(sql~) => sql
    _ => ""
  }
  let mark_sql = match @sql_compiler.compile_external_receipt_mark_status_op() {
    @sql_compiler.SqlPlanOp::ExternalReceiptMarkStatus(sql~) => sql
    _ => ""
  }

  let mut last_retry_sqlstate : String? = None
  let mut last_retry_msg : String = ""
  let retry_rng = self.new_retry_rng()

  for attempt = 1; attempt <= self.max_retries; attempt = attempt + 1 {
    let tx = self.driver.begin_transaction(@driver.IsolationLevel::Serializable) catch {
      err =>
        match err.classify(during_commit=false) {
          @driver.DriverFailureKind::RetryableConflict => {
            last_retry_sqlstate = extract_sqlstate_from_driver_error(err)
            last_retry_msg = driver_error_message(err)
            if attempt < self.max_retries {
              self.sleep_retry_backoff(retry_rng, attempt)
              continue
            }
            raise EngineError::RetryExhausted(
              attempts=attempt,
              last_sqlstate=last_retry_sqlstate,
              message=last_retry_msg,
            )
          }
          _ => raise map_non_tx_driver_error(err)
        }
    }

    let attempt_res : Result[Unit, (EngineError, Bool, String?, String)] = try {
      // 0. Shared erasure fairness gates (`1..9999` ASC) BEFORE `"_CausalRoot_"` UPSERT (`N-03`)
      if mr_eg.length() > 0 {
        let _ = self.acquire_erasure_gates_in_tx(tx, mr_eg, exclusive=false)
      }
      // 1. Standalone FIRST SQL statement: `"_CausalRoot_"` version-anchor UPSERT (`D-08.2`)
      let _ = tx.execute(anchor_sql, [@driver.SqlValue::Text(crk)]) catch {
        err => raise map_tx_error(err, tx, during_commit=false)
      }
      // 2. Lock receipt row inside tx and read live status + metadata (zero TOCTOU)
      let locked = tx.query(
        "SELECT \"status\", \"unattributed_personal_fields\" FROM \"_ExternalReceipt_\" WHERE \"id\" = $1::text FOR UPDATE",
        [@driver.SqlValue::Text(receipt_id)],
      ) catch {
        err => raise map_tx_error(err, tx, during_commit=false)
      }
      if locked.length() == 0 {
        raise EngineError::InvalidParam(
          name="receipt_id",
          reason="unknown external receipt '\{receipt_id}'",
        )
      }
      let cur_status = match locked[0].get_at(0) {
        Some(@driver.SqlValue::Text(s)) => s
        _ => ""
      }
      let unattr_raw = locked[0].get_at(1).unwrap_or(@driver.SqlValue::Null)
      if cur_status == "settled" {
        raise EngineError::Refused(code="RECEIPT_ALREADY_SETTLED")
      }
      if cur_status == "dismissed" {
        raise EngineError::Refused(code="RECEIPT_ALREADY_DISMISSED")
      }
      let _ = tx.query(mark_sql, [
        @driver.SqlValue::Text(receipt_id),
        @driver.SqlValue::Text("failed_manual_review"),
        @driver.SqlValue::Null,
        unattr_raw,
        @driver.SqlValue::Text(reason),
        @driver.SqlValue::Int(now_ms),
      ]) catch {
        err => raise map_tx_error(err, tx, during_commit=false)
      }
      self.record_executed_op_tag(
        @sql_compiler.PlanOpTag::ExternalReceiptMarkStatusTag,
      )
      Ok(())
    } catch {
      EngineError::DriverFailure(message~) => {
        let (is_ret, ss_opt, clean_msg) = parse_retryable_driver_failure(
          message,
        )
        if is_ret {
          Err(
            (
              EngineError::DriverFailure(message=clean_msg),
              true,
              ss_opt,
              clean_msg,
            ),
          )
        } else {
          Err((EngineError::DriverFailure(message~), false, None, message))
        }
      }
      err => Err((err, false, None, ""))
    }

    match attempt_res {
      Err((err, should_retry, sqlstate_opt, msg)) => {
        self.driver.rollback(tx) catch {
          _ => ()
        }
        if should_retry {
          last_retry_sqlstate = sqlstate_opt
          last_retry_msg = msg
          if attempt < self.max_retries {
            self.sleep_retry_backoff(retry_rng, attempt)
            continue
          }
          raise EngineError::RetryExhausted(
            attempts=attempt,
            last_sqlstate=last_retry_sqlstate,
            message=last_retry_msg,
          )
        }
        raise err
      }
      Ok(_) => {
        let commit_res : Result[Unit, @driver.DriverError] = try {
          self.driver.commit(tx)
          Ok(())
        } catch {
          err => Err(err)
        }
        match commit_res {
          Ok(_) => return
          Err(cerr) => {
            if is_retryable_driver_error(cerr, tx, during_commit=true) {
              last_retry_sqlstate = extract_sqlstate_from_driver_error(cerr)
              last_retry_msg = driver_error_message(cerr)
              if attempt < self.max_retries {
                self.sleep_retry_backoff(retry_rng, attempt)
                continue
              }
              raise EngineError::RetryExhausted(
                attempts=attempt,
                last_sqlstate=last_retry_sqlstate,
                message=last_retry_msg,
              )
            }
            raise map_tx_error(cerr, tx, during_commit=true)
          }
        }
      }
    }
  }

  raise EngineError::RetryExhausted(
    attempts=self.max_retries,
    last_sqlstate=last_retry_sqlstate,
    message=last_retry_msg,
  )
}

///|
/// Dismisses/closes an external receipt (`failed_manual_review` or `pending`) inside a `SERIALIZABLE`
/// transaction with bounded `40001`/`40P01` retry, in-tx `FOR UPDATE` read (zero pre-tx TOCTOU),
/// terminal-state immutability (`settled` -> `Refused("RECEIPT_ALREADY_SETTLED")`, `dismissed` -> idempotent no-op),
/// and physical redaction of `unattributed_personal_fields` from `payload_json` (`D-09.3`).
pub async fn Engine::dismiss_external_receipt(
  self : Engine,
  receipt_id~ : String,
  now_ms~ : Int64,
) -> Unit raise EngineError {
  if receipt_id.length() == 0 {
    raise EngineError::InvalidParam(
      name="receipt_id",
      reason="receipt_id must not be empty",
    )
  }
  // Read ONLY immutable `causal_root_key` (and `subject_entity`) pre-tx so `"_CausalRoot_"` UPSERT is standalone Stmt #1
  let pre = self.driver.query(
    "SELECT \"causal_root_key\", \"subject_entity\" FROM \"_ExternalReceipt_\" WHERE \"id\" = $1::text",
    [@driver.SqlValue::Text(receipt_id)],
  ) catch {
    err => raise map_non_tx_driver_error(err)
  }
  if pre.length() == 0 {
    raise EngineError::InvalidParam(
      name="receipt_id",
      reason="unknown external receipt '\{receipt_id}'",
    )
  }
  let crk = match pre[0].get_at(0) {
    Some(@driver.SqlValue::Text(s)) => s
    _ => ""
  }
  let mr_extra : Array[String] = match pre[0].get_at(1) {
    Some(@driver.SqlValue::Text(s)) => [s]
    _ => []
  }
  let mr_eg = self.collect_erasure_gates_for_causal_root(crk, mr_extra)

  let anchor_sql = match @sql_compiler.compile_causal_root_anchor_upsert_op() {
    @sql_compiler.SqlPlanOp::CausalRootAnchorUpsert(sql~) => sql
    _ => ""
  }
  let mark_sql = match @sql_compiler.compile_external_receipt_mark_status_op() {
    @sql_compiler.SqlPlanOp::ExternalReceiptMarkStatus(sql~) => sql
    _ => ""
  }

  let mut last_retry_sqlstate : String? = None
  let mut last_retry_msg : String = ""
  let retry_rng = self.new_retry_rng()

  for attempt = 1; attempt <= self.max_retries; attempt = attempt + 1 {
    let tx = self.driver.begin_transaction(@driver.IsolationLevel::Serializable) catch {
      err =>
        match err.classify(during_commit=false) {
          @driver.DriverFailureKind::RetryableConflict => {
            last_retry_sqlstate = extract_sqlstate_from_driver_error(err)
            last_retry_msg = driver_error_message(err)
            if attempt < self.max_retries {
              self.sleep_retry_backoff(retry_rng, attempt)
              continue
            }
            raise EngineError::RetryExhausted(
              attempts=attempt,
              last_sqlstate=last_retry_sqlstate,
              message=last_retry_msg,
            )
          }
          _ => raise map_non_tx_driver_error(err)
        }
    }

    let attempt_res : Result[Bool, (EngineError, Bool, String?, String)] = try {
      // 0. Shared erasure fairness gates (`1..9999` ASC) BEFORE `"_CausalRoot_"` UPSERT (`N-03`)
      if mr_eg.length() > 0 {
        let _ = self.acquire_erasure_gates_in_tx(tx, mr_eg, exclusive=false)
      }
      // 1. Standalone FIRST SQL statement: `"_CausalRoot_"` version-anchor UPSERT (`D-08.2`)
      let _ = tx.execute(anchor_sql, [@driver.SqlValue::Text(crk)]) catch {
        err => raise map_tx_error(err, tx, during_commit=false)
      }
      // 2. Lock receipt row inside tx and read live status, payload, and unattributed fields (zero TOCTOU)
      let locked = tx.query(
        "SELECT \"status\", \"payload_json\", \"unattributed_personal_fields\" FROM \"_ExternalReceipt_\" WHERE \"id\" = $1::text FOR UPDATE",
        [@driver.SqlValue::Text(receipt_id)],
      ) catch {
        err => raise map_tx_error(err, tx, during_commit=false)
      }
      if locked.length() == 0 {
        raise EngineError::InvalidParam(
          name="receipt_id",
          reason="unknown external receipt '\{receipt_id}'",
        )
      }
      let cur_status = match locked[0].get_at(0) {
        Some(@driver.SqlValue::Text(s)) => s
        _ => ""
      }
      if cur_status == "settled" {
        raise EngineError::Refused(code="RECEIPT_ALREADY_SETTLED")
      }
      if cur_status == "dismissed" {
        // Already dismissed: idempotent no-op without mutating row
        Ok(false)
      } else {
        let payload_raw = match locked[0].get_at(1) {
          Some(@driver.SqlValue::Text(s)) => s
          _ => "{}"
        }
        let unattr_raw = match locked[0].get_at(2) {
          Some(@driver.SqlValue::Text(s)) => Some(s)
          _ => None
        }
        let unattr_fields = parse_unattributed_fields_json(unattr_raw)
        let redacted_payload : @driver.SqlValue = if unattr_fields.length() > 0 {
          let parsed = @text.parse_json_strict(payload_raw) catch {
            _ => @json.Json::object(Map([]))
          }
          match parsed {
            @json.Json::Object(obj) => {
              let cleaned : Map[String, @json.Json] = Map([])
              let drop_set : Map[String, Bool] = Map([])
              for f in unattr_fields {
                drop_set[f] = true
              }
              for k, v in obj {
                if !drop_set.contains(k) {
                  cleaned[k] = v
                }
              }
              @driver.SqlValue::Text(
                @text.json_text(
                  @text.json_with_sorted_keys(@json.Json::object(cleaned)),
                ),
              )
            }
            _ => @driver.SqlValue::Text("{}")
          }
        } else {
          @driver.SqlValue::Null
        }
        let _ = tx.query(mark_sql, [
          @driver.SqlValue::Text(receipt_id),
          @driver.SqlValue::Text("dismissed"),
          redacted_payload,
          @driver.SqlValue::Null,
          @driver.SqlValue::Null,
          @driver.SqlValue::Int(now_ms),
        ]) catch {
          err => raise map_tx_error(err, tx, during_commit=false)
        }
        Ok(true)
      }
    } catch {
      EngineError::DriverFailure(message~) => {
        let (is_ret, ss_opt, clean_msg) = parse_retryable_driver_failure(
          message,
        )
        if is_ret {
          Err(
            (
              EngineError::DriverFailure(message=clean_msg),
              true,
              ss_opt,
              clean_msg,
            ),
          )
        } else {
          Err((EngineError::DriverFailure(message~), false, None, message))
        }
      }
      err => Err((err, false, None, ""))
    }

    match attempt_res {
      Err((err, should_retry, sqlstate_opt, msg)) => {
        self.driver.rollback(tx) catch {
          _ => ()
        }
        if should_retry {
          last_retry_sqlstate = sqlstate_opt
          last_retry_msg = msg
          if attempt < self.max_retries {
            self.sleep_retry_backoff(retry_rng, attempt)
            continue
          }
          raise EngineError::RetryExhausted(
            attempts=attempt,
            last_sqlstate=last_retry_sqlstate,
            message=last_retry_msg,
          )
        }
        raise err
      }
      Ok(false) => {
        self.driver.rollback(tx) catch {
          _ => ()
        }
        return
      }
      Ok(true) => {
        let commit_res : Result[Unit, @driver.DriverError] = try {
          self.driver.commit(tx)
          Ok(())
        } catch {
          err => Err(err)
        }
        match commit_res {
          Ok(_) => return
          Err(cerr) => {
            if is_retryable_driver_error(cerr, tx, during_commit=true) {
              last_retry_sqlstate = extract_sqlstate_from_driver_error(cerr)
              last_retry_msg = driver_error_message(cerr)
              if attempt < self.max_retries {
                self.sleep_retry_backoff(retry_rng, attempt)
                continue
              }
              raise EngineError::RetryExhausted(
                attempts=attempt,
                last_sqlstate=last_retry_sqlstate,
                message=last_retry_msg,
              )
            }
            raise map_tx_error(cerr, tx, during_commit=true)
          }
        }
      }
    }
  }

  raise EngineError::RetryExhausted(
    attempts=self.max_retries,
    last_sqlstate=last_retry_sqlstate,
    message=last_retry_msg,
  )
}

///|
/// Pure read-only inspection of `"_ExternalReceipt_"` rows (optionally filtered by `causal_root_key`).
pub async fn Engine::read_external_receipts(
  self : Engine,
  causal_root_key~ : String? = None,
) -> Array[ExternalReceiptRecord] raise EngineError {
  let (sql, params) = match causal_root_key {
    Some(crk) =>
      (
        "SELECT \"id\", \"port_name\", \"correlation_key\", \"causal_root_key\", \"receipt_seq\", \"provider_receipt_id\", \"received_at_ms\", \"status\", \"payload_json\", \"subject_entity\", \"subject_id\", \"unattributed_personal_fields\", \"last_error\", \"created_at_ms\", \"updated_at_ms\" FROM \"_ExternalReceipt_\" WHERE \"causal_root_key\" = $1::text ORDER BY \"receipt_seq\" ASC, \"id\" COLLATE \"C\" ASC",
        [@driver.SqlValue::Text(crk)],
      )
    None =>
      (
        "SELECT \"id\", \"port_name\", \"correlation_key\", \"causal_root_key\", \"receipt_seq\", \"provider_receipt_id\", \"received_at_ms\", \"status\", \"payload_json\", \"subject_entity\", \"subject_id\", \"unattributed_personal_fields\", \"last_error\", \"created_at_ms\", \"updated_at_ms\" FROM \"_ExternalReceipt_\" ORDER BY \"causal_root_key\" COLLATE \"C\" ASC, \"receipt_seq\" ASC, \"id\" COLLATE \"C\" ASC",
        [],
      )
  }
  let rows = self.driver.query(sql, params) catch {
    err => raise map_non_tx_driver_error(err)
  }
  let out : Array[ExternalReceiptRecord] = []
  for r in rows {
    out.push(row_to_external_receipt(r))
  }
  out
}

///|
/// Claims up to `limit` pending external process attempts across `process_names` using
/// PostgreSQL 18 `FOR UPDATE SKIP LOCKED` in `O(1)` SQL (`D-08.3`), persisting `claim_lease_token`
/// for Fault Domain A (`IndeterminateCommit`) reconciliation.
pub async fn Engine::claim_external_process_batch(
  self : Engine,
  process_names~ : Array[String],
  limit~ : Int32,
  claim_lease_token~ : String,
  lease_owner~ : String,
  now_ms~ : Int64,
  lease_duration_ms~ : Int64 = 30000L,
) -> Array[ExternalProcessAttempt] raise EngineError {
  if limit <= 0 {
    raise EngineError::InvalidParam(name="limit", reason="limit must be > 0")
  }
  if lease_duration_ms <= 0L {
    raise EngineError::InvalidParam(
      name="lease_duration_ms",
      reason="lease_duration_ms must be > 0",
    )
  }
  if claim_lease_token.length() == 0 {
    raise EngineError::InvalidParam(
      name="claim_lease_token",
      reason="claim_lease_token must not be empty",
    )
  }
  if lease_owner.length() == 0 {
    raise EngineError::InvalidParam(
      name="lease_owner",
      reason="lease_owner must not be empty",
    )
  }
  if process_names.length() == 0 || self.plan.external_processes().length() == 0 {
    return []
  }

  let lease_until_ms = now_ms + lease_duration_ms
  let claim_sql = match
    @sql_compiler.compile_external_process_claim_batch_op() {
    @sql_compiler.SqlPlanOp::ExternalProcessClaimBatch(sql~) => sql
    _ => ""
  }
  let tx = self.driver.begin_transaction(@driver.IsolationLevel::ReadCommitted) catch {
    err => raise map_non_tx_driver_error(err)
  }
  let res : Result[Array[ExternalProcessAttempt], EngineError] = try {
    let rows = tx.query(claim_sql, [
      @driver.SqlValue::Text(encode_pg_text_array(process_names)),
      @driver.SqlValue::Int(now_ms),
      @driver.SqlValue::Int(limit.to_int64()),
      @driver.SqlValue::Text(claim_lease_token),
      @driver.SqlValue::Text(lease_owner),
      @driver.SqlValue::Int(lease_until_ms),
    ]) catch {
      err => raise map_tx_error(err, tx, during_commit=false)
    }
    self.record_executed_op_tag(
      @sql_compiler.PlanOpTag::ExternalProcessClaimBatchTag,
    )
    let out : Array[ExternalProcessAttempt] = []
    for r in rows {
      out.push(row_to_external_process_attempt(r))
    }
    Ok(out)
  } catch {
    err => Err(err)
  }

  match res {
    Err(err) => {
      self.driver.rollback(tx) catch {
        _ => ()
      }
      raise err
    }
    Ok(list) => {
      self.driver.commit(tx) catch {
        err => raise map_tx_error(err, tx, during_commit=true)
      }
      list
    }
  }
}

///|
/// Fault Domain A reconciliation lookup (`D-08.3`, `R-06`): queries `"_ExternalProcessAttempt_"`
/// by `claim_lease_token` via `idx__ExternalProcessAttempt__claim_token` (`0 Seq Scan`, `tx_attempts == 0`, `sql_count == 1`).
/// Non-empty result proves the indeterminate claim committed (continue dispatching with `0` retry budget lost);
/// empty result proves the indeterminate claim rolled back (safe to re-claim with `0` retry budget lost).
pub async fn Engine::reconcile_external_process_claim(
  self : Engine,
  claim_lease_token~ : String,
) -> Array[ExternalProcessAttempt] raise EngineError {
  if claim_lease_token.length() == 0 {
    raise EngineError::InvalidParam(
      name="claim_lease_token",
      reason="claim_lease_token must not be empty",
    )
  }
  if self.plan.external_processes().length() == 0 {
    return []
  }
  let sql = match @sql_compiler.compile_external_process_reconcile_claim_op() {
    @sql_compiler.SqlPlanOp::ExternalProcessReconcileClaim(sql~) => sql
    _ => ""
  }
  let rows = self.driver.query(sql, [@driver.SqlValue::Text(claim_lease_token)]) catch {
    err => raise map_non_tx_driver_error(err)
  }
  self.record_executed_op_tag(
    @sql_compiler.PlanOpTag::ExternalProcessReconcileClaimTag,
  )
  let out : Array[ExternalProcessAttempt] = []
  for r in rows {
    out.push(row_to_external_process_attempt(r))
  }
  out
}

///|
/// End-to-end Fault Domain A resilient claim (`D-08.3`, `R-06`):
/// attempts `claim_external_process_batch` with `claim_lease_token`; on `EngineError::IndeterminateCommit`,
/// reconciles locally by `claim_lease_token`:
/// - if committed on PG, returns those claimed rows (`reconciled_existing=true`, `0` retry budget lost);
/// - if rolled back on PG, re-claims once with `fallback_claim_lease_token` (`reclaimed_after_rollback=true`, `0` retry budget lost).
pub async fn Engine::claim_or_reconcile_external_process_batch(
  self : Engine,
  process_names~ : Array[String],
  limit~ : Int32,
  claim_lease_token~ : String,
  fallback_claim_lease_token~ : String,
  lease_owner~ : String,
  now_ms~ : Int64,
  lease_duration_ms~ : Int64 = 30000L,
) -> ExternalProcessClaimOutcome raise EngineError {
  let first_res : Result[Array[ExternalProcessAttempt], EngineError] = Ok(
    self.claim_external_process_batch(
      process_names~,
      limit~,
      claim_lease_token~,
      lease_owner~,
      now_ms~,
      lease_duration_ms~,
    ),
  ) catch {
    err => Err(err)
  }
  match first_res {
    Ok(claimed) =>
      {
        attempts: ReadOnlyArray::from_array(claimed),
        reconciled_existing: false,
        reclaimed_after_rollback: false,
      }
    Err(EngineError::IndeterminateCommit(_)) => {
      let existing = self.reconcile_external_process_claim(claim_lease_token~)
      if existing.length() > 0 {
        {
          attempts: ReadOnlyArray::from_array(existing),
          reconciled_existing: true,
          reclaimed_after_rollback: false,
        }
      } else {
        let reclaimed = self.claim_external_process_batch(
          process_names~,
          limit~,
          claim_lease_token=fallback_claim_lease_token,
          lease_owner~,
          now_ms~,
          lease_duration_ms~,
        )
        {
          attempts: ReadOnlyArray::from_array(reclaimed),
          reconciled_existing: false,
          reclaimed_after_rollback: true,
        }
      }
    }
    Err(other) => raise other
  }
}

///|
/// Durably records `dispatch_started_at_ms` BEFORE issuing the remote external request (`D-08.3` Fault Domain B).
/// Owner-fenced & batched (`O(1)` SQL for `M in {1, 20, 1000}`). Returns the number of attempts marked.
pub async fn Engine::mark_external_process_dispatch_started(
  self : Engine,
  ids~ : Array[String],
  lease_owner~ : String,
  now_ms~ : Int64,
) -> Int32 raise EngineError {
  if lease_owner.length() == 0 {
    raise EngineError::InvalidParam(
      name="lease_owner",
      reason="lease_owner must not be empty",
    )
  }
  if ids.length() == 0 || self.plan.external_processes().length() == 0 {
    return 0
  }
  let sql = match @sql_compiler.compile_external_process_mark_dispatched_op() {
    @sql_compiler.SqlPlanOp::ExternalProcessMarkDispatched(sql~) => sql
    _ => ""
  }
  let tx = self.driver.begin_transaction(@driver.IsolationLevel::ReadCommitted) catch {
    err => raise map_non_tx_driver_error(err)
  }
  let res : Result[Int32, EngineError] = try {
    let rows = tx.query(sql, [
      @driver.SqlValue::Text(encode_pg_text_array(ids)),
      @driver.SqlValue::Text(lease_owner),
      @driver.SqlValue::Int(now_ms),
    ]) catch {
      err => raise map_tx_error(err, tx, during_commit=false)
    }
    self.record_executed_op_tag(
      @sql_compiler.PlanOpTag::ExternalProcessMarkDispatchedTag,
    )
    Ok(rows.length())
  } catch {
    err => Err(err)
  }
  match res {
    Err(err) => {
      self.driver.rollback(tx) catch {
        _ => ()
      }
      raise err
    }
    Ok(cnt) => {
      self.driver.commit(tx) catch {
        err => raise map_tx_error(err, tx, during_commit=true)
      }
      cnt
    }
  }
}

///|
/// Fails a batch of claimed external process attempts (`O(1)` SQL).
/// Each tuple is `(attempt_id, error_message, uncertain_remote_outcome)`:
/// when `idempotency_contract == NonIdempotent && dispatch_started_at_ms IS NOT NULL && uncertain_remote_outcome`,
/// deterministically transitions to `AwaitingReconciliation` (never blindly re-dispatched).
pub async fn Engine::fail_external_process(
  self : Engine,
  failures~ : Array[(String, String, Bool)],
  lease_owner~ : String,
  now_ms~ : Int64,
) -> Array[ExternalProcessFailResult] raise EngineError {
  if lease_owner.length() == 0 {
    raise EngineError::InvalidParam(
      name="lease_owner",
      reason="lease_owner must not be empty",
    )
  }
  if failures.length() == 0 || self.plan.external_processes().length() == 0 {
    return []
  }
  let ids : Array[String] = []
  let errs : Array[String] = []
  let uncertains : Array[Bool] = []
  for f in failures {
    ids.push(f.0)
    errs.push(f.1)
    uncertains.push(f.2)
  }
  let sql = match @sql_compiler.compile_external_process_fail_batch_op() {
    @sql_compiler.SqlPlanOp::ExternalProcessFailBatch(sql~) => sql
    _ => ""
  }
  let tx = self.driver.begin_transaction(@driver.IsolationLevel::ReadCommitted) catch {
    err => raise map_non_tx_driver_error(err)
  }
  let res : Result[Array[ExternalProcessFailResult], EngineError] = try {
    let rows = tx.query(sql, [
      @driver.SqlValue::Text(encode_pg_text_array(ids)),
      @driver.SqlValue::Text(encode_pg_text_array(errs)),
      @driver.SqlValue::Text(encode_pg_bool_array(uncertains)),
      @driver.SqlValue::Text(lease_owner),
      @driver.SqlValue::Int(now_ms),
    ]) catch {
      err => raise map_tx_error(err, tx, during_commit=false)
    }
    self.record_executed_op_tag(
      @sql_compiler.PlanOpTag::ExternalProcessFailBatchTag,
    )
    let out : Array[ExternalProcessFailResult] = []
    for r in rows {
      let id = match r.get_at(0) {
        Some(@driver.SqlValue::Text(s)) => s
        _ => ""
      }
      let status = match r.get_at(1) {
        Some(@driver.SqlValue::Text(s)) => parse_ep_attempt_status(s)
        _ => ExternalProcessAttemptStatus::Pending
      }
      let attempts = sql_value_as_int64(
          r.get_at(2).unwrap_or(@driver.SqlValue::Int(0L)),
        )
        .unwrap_or(0L)
        .to_int()
      let next_attempt_at_ms = sql_value_as_int64(
        r.get_at(3).unwrap_or(@driver.SqlValue::Int(0L)),
      ).unwrap_or(0L)
      out.push({ id, status, attempts, next_attempt_at_ms, })
    }
    Ok(out)
  } catch {
    err => Err(err)
  }
  match res {
    Err(err) => {
      self.driver.rollback(tx) catch {
        _ => ()
      }
      raise err
    }
    Ok(out) => {
      self.driver.commit(tx) catch {
        err => raise map_tx_error(err, tx, during_commit=true)
      }
      out
    }
  }
}

///|
/// Reclaims expired `processing` external process leases (`lease_until_ms <= now_ms`) in `O(1)` SQL
/// (`D-08.3`, `R-06` Fault Domain B):
/// - `AtomicIdempotent` returns to `Pending` preserving the exact same `op_idempotency_key`;
/// - `NonIdempotent` with `dispatch_started_at_ms IS NOT NULL` deterministically transitions to
///   `AwaitingReconciliation` (forbidding blind re-dispatch).
pub async fn Engine::reclaim_expired_external_process_leases(
  self : Engine,
  now_ms~ : Int64,
  limit~ : Int32 = 100,
) -> Array[ExternalProcessReclaimResult] raise EngineError {
  if limit <= 0 {
    raise EngineError::InvalidParam(name="limit", reason="limit must be > 0")
  }
  if self.plan.external_processes().length() == 0 {
    return []
  }
  let sql = match
    @sql_compiler.compile_external_process_reclaim_expired_leases_op() {
    @sql_compiler.SqlPlanOp::ExternalProcessReclaimExpiredLeases(sql~) => sql
    _ => ""
  }
  let tx = self.driver.begin_transaction(@driver.IsolationLevel::ReadCommitted) catch {
    err => raise map_non_tx_driver_error(err)
  }
  let res : Result[Array[ExternalProcessReclaimResult], EngineError] = try {
    let rows = tx.query(sql, [
      @driver.SqlValue::Int(now_ms),
      @driver.SqlValue::Int(limit.to_int64()),
    ]) catch {
      err => raise map_tx_error(err, tx, during_commit=false)
    }
    self.record_executed_op_tag(
      @sql_compiler.PlanOpTag::ExternalProcessReclaimExpiredLeasesTag,
    )
    let out : Array[ExternalProcessReclaimResult] = []
    for r in rows {
      let id = match r.get_at(0) {
        Some(@driver.SqlValue::Text(s)) => s
        _ => ""
      }
      let status = match r.get_at(1) {
        Some(@driver.SqlValue::Text(s)) => parse_ep_attempt_status(s)
        _ => ExternalProcessAttemptStatus::Pending
      }
      let attempts = sql_value_as_int64(
          r.get_at(2).unwrap_or(@driver.SqlValue::Int(0L)),
        )
        .unwrap_or(0L)
        .to_int()
      let op_idempotency_key = match r.get_at(3) {
        Some(@driver.SqlValue::Text(s)) => s
        _ => ""
      }
      out.push({ id, status, attempts, op_idempotency_key, })
    }
    Ok(out)
  } catch {
    err => Err(err)
  }
  match res {
    Err(err) => {
      self.driver.rollback(tx) catch {
        _ => ()
      }
      raise err
    }
    Ok(out) => {
      self.driver.commit(tx) catch {
        err => raise map_tx_error(err, tx, during_commit=true)
      }
      out
    }
  }
}

///|
/// Explicitly reconciles a `NonIdempotent` attempt currently parked in `AwaitingReconciliation`.
pub async fn Engine::reconcile_non_idempotent_attempt(
  self : Engine,
  attempt_id~ : String,
  action~ : NonIdempotentReconcileAction,
  now_ms~ : Int64,
) -> ExternalProcessAttemptStatus raise EngineError {
  if attempt_id.length() == 0 {
    raise EngineError::InvalidParam(
      name="attempt_id",
      reason="attempt_id must not be empty",
    )
  }
  let (next_status, clear_dispatch, err_val) = match action {
    NonIdempotentReconcileAction::ConfirmNeverApplied =>
      ("pending", true, @driver.SqlValue::Null)
    NonIdempotentReconcileAction::AbandonToDeadLetter(reason~) =>
      ("dead_letter", false, @driver.SqlValue::Text(reason))
  }
  let tx = self.driver.begin_transaction(@driver.IsolationLevel::ReadCommitted) catch {
    err => raise map_non_tx_driver_error(err)
  }
  let res : Result[ExternalProcessAttemptStatus, EngineError] = try {
    let sql = if clear_dispatch {
      "UPDATE \"_ExternalProcessAttempt_\" SET \"status\" = $2::text, \"dispatch_started_at_ms\" = NULL, \"next_attempt_at_ms\" = $3::bigint, \"last_error\" = $4::text, \"updated_at_ms\" = $3::bigint WHERE \"id\" = $1::text AND \"status\" = 'awaiting_reconciliation' RETURNING \"status\""
    } else {
      "UPDATE \"_ExternalProcessAttempt_\" SET \"status\" = $2::text, \"last_error\" = $4::text, \"updated_at_ms\" = $3::bigint WHERE \"id\" = $1::text AND \"status\" = 'awaiting_reconciliation' RETURNING \"status\""
    }
    let rows = tx.query(sql, [
      @driver.SqlValue::Text(attempt_id),
      @driver.SqlValue::Text(next_status),
      @driver.SqlValue::Int(now_ms),
      err_val,
    ]) catch {
      err => raise map_tx_error(err, tx, during_commit=false)
    }
    if rows.length() == 0 {
      raise EngineError::InvalidParam(
        name="attempt_id",
        reason="attempt '\{attempt_id}' is not in awaiting_reconciliation",
      )
    }
    let st = match rows[0].get_at(0) {
      Some(@driver.SqlValue::Text(s)) => parse_ep_attempt_status(s)
      _ => ExternalProcessAttemptStatus::Pending
    }
    Ok(st)
  } catch {
    err => Err(err)
  }
  match res {
    Err(e) => {
      self.driver.rollback(tx) catch {
        _ => ()
      }
      raise e
    }
    Ok(st) => {
      self.driver.commit(tx) catch {
        err => raise map_tx_error(err, tx, during_commit=true)
      }
      st
    }
  }
}

///|
fn state_in_list(state_opt : String?, list : ReadOnlyArray[String]) -> Bool {
  match state_opt {
    None => false
    Some(st) => {
      for s in list {
        if s == st {
          return true
        }
      }
      false
    }
  }
}

///|
/// Executes atomic fenced `ExternalProcess` settlement inside an already-open `SERIALIZABLE` transaction.
/// Used by both `Engine::settle_external_process` and `Engine::settle_external_receipt`.
async fn Engine::execute_settle_external_process_in_tx(
  self : Engine,
  tx : &@driver.TransactionConn,
  process_name : String,
  host_id : String,
  attempt_fence : Int64,
  outcome : ExternalProcessSettlementKind,
  provider_receipt_id : String?,
  now_ms : Int64,
  extra_params : Map[String, @driver.SqlValue],
  attempt_num : Int32,
  acquired_erasure_gates~ : Map[Int64, Bool]? = None,
  orphan_terminated~ : Ref[Bool]? = None,
) -> SettleOutcome raise EngineError {
  let ep = match self.external_process_by_name.get(process_name) {
    Some(e) => e
    None =>
      raise EngineError::InvalidParam(
        name="process_name",
        reason="unknown external process '\{process_name}'",
      )
  }

  // Acquire any `G_tbl` SCC advisory gates required by settlement interactions BEFORE
  // acquiring any business table row locks (`D-06.1`).
  let gate_set : Map[Int64, Bool] = Map([])
  let gate_ids : Array[Int64] = []
  fn collect_inter_gates(iname_opt : String?) -> Unit {
    match iname_opt {
      Some(iname) =>
        match self.plan.interaction(iname) {
          Some(cip) =>
            for gid in cip.required_scc_gates {
              if !gate_set.contains(gid) {
                gate_set[gid] = true
                gate_ids.push(gid)
              }
            }
          None => ()
        }
      None => ()
    }
  }
  collect_inter_gates(ep.on_success_interaction)
  collect_inter_gates(ep.on_failure_interaction)
  collect_inter_gates(ep.on_late_success_interaction)
  if gate_ids.length() > 0 {
    gate_ids.sort_by(Int64::compare)
    let _ = self.acquire_scc_gates_in_tx(
      tx,
      ReadOnlyArray::from_array(gate_ids),
    )
  }

  let state_col_opt = self.plan
    .compiled_external_process(ep.name)
    .bind(fn(p) { p.state_col })
  let lock_op = @sql_compiler.compile_external_process_settle_lock_check_op(
    ep,
    state_col=state_col_opt,
  )
  let lock_sql = match lock_op {
    @sql_compiler.SqlPlanOp::ExternalProcessSettleLockCheck(sql~, ..) => sql
    _ => ""
  }
  let l_rows = tx.query(lock_sql, [
    @driver.SqlValue::Text(host_id),
    @driver.SqlValue::Text(ep.name),
    @driver.SqlValue::Text(ep.host_entity),
    @driver.SqlValue::Int(attempt_fence),
  ]) catch {
    err => raise map_tx_error(err, tx, during_commit=false)
  }
  self.record_executed_op_tag(lock_op.op_tag())
  if l_rows.length() == 0 {
    // R3-B-01 defense-in-depth: if the host row no longer exists, atomically terminate any
    // remaining active orphan attempt for this `(process_name, host_entity, host_id, attempt_fence)`
    // so workers never loop retrying an orphan until `dead_letter`.
    let host_tbl = @sql_compiler.quote_pg_ident(ep.host_entity)
    let term_rows = tx.query(
      "UPDATE \"_ExternalProcessAttempt_\" SET \"status\" = 'settled', \"settled_outcome\" = 'host_deleted', \"claim_lease_token\" = NULL, \"lease_owner\" = NULL, \"lease_until_ms\" = NULL, \"updated_at_ms\" = $5::bigint WHERE \"process_name\" = $2::text AND \"host_entity\" = $3::text AND \"host_id\" = $1::text AND \"attempt_fence\" = $4::bigint AND \"status\" IN ('pending', 'processing', 'awaiting_reconciliation') AND NOT EXISTS (SELECT 1 FROM \{host_tbl} AS h WHERE h.\"id\" = $1::text) RETURNING \"id\"",
      [
        @driver.SqlValue::Text(host_id),
        @driver.SqlValue::Text(ep.name),
        @driver.SqlValue::Text(ep.host_entity),
        @driver.SqlValue::Int(attempt_fence),
        @driver.SqlValue::Int(now_ms),
      ],
    ) catch {
      err => raise map_tx_error(err, tx, during_commit=false)
    }
    if term_rows.length() > 0 {
      match orphan_terminated {
        Some(flag) => flag.val = true
        None => ()
      }
    }
    return SettleOutcome::StaleAttemptIgnored
  }

  let r0 = l_rows[0]
  let current_host_fence = sql_value_as_int64(
    r0.get_at(1).unwrap_or(@driver.SqlValue::Int(-1L)),
  ).unwrap_or(-1L)
  let host_state : String? = match r0.get_at(2) {
    Some(@driver.SqlValue::Text(s)) => Some(s)
    _ => None
  }
  let attempt_id = match r0.get_at(3) {
    Some(@driver.SqlValue::Text(s)) => s
    _ => ""
  }
  let attempt_status = match r0.get_at(4) {
    Some(@driver.SqlValue::Text(s)) => s
    _ => ""
  }
  let attempt_payload = match r0.get_at(6) {
    Some(@driver.SqlValue::Text(s)) => s
    _ => "{}"
  }
  let attempt_crk = match r0.get_at(7) {
    Some(@driver.SqlValue::Text(s)) => Some(s)
    _ => None
  }
  let attempt_subj = match r0.get_at(8) {
    Some(@driver.SqlValue::Text(s)) => Some(s)
    _ => None
  }

  // 1. Fence check: zombie worker carrying superseded fence is strictly ignored (`StaleAttemptIgnored`)
  if attempt_fence != current_host_fence {
    return SettleOutcome::StaleAttemptIgnored
  }

  // 2. Duplicate settlement of an already-settled attempt returns `AlreadySettled`
  if attempt_status == "settled" {
    return SettleOutcome::AlreadySettled
  }

  // Helper to dispatch a bound settlement interaction inside this same transaction
  async fn dispatch_bound_inter(
    inter_name : String?,
    skip_ep_arm : (String, String)?,
  ) -> DispatchResult? raise EngineError {
    match inter_name {
      None => None
      Some(iname) => {
        let cip = match self.plan.interaction(iname) {
          Some(p) => p
          None => raise EngineError::UnknownInteraction(name=iname)
        }
        let idecl = match self.plan.interaction_decl(iname) {
          Some(d) => d
          None => raise EngineError::UnknownInteraction(name=iname)
        }
        let (rds, rls) = self.build_runtime_decls_for_interaction(idecl)
        let pmap : Map[String, @driver.SqlValue] = Map([])
        for k, v in extra_params {
          pmap[k] = v
        }
        pmap[ep.host_id_param] = @driver.SqlValue::Text(host_id)
        let dr = self.execute_dispatch_body_in_tx(
          tx,
          cip,
          idecl,
          rds,
          rls,
          DispatchInput::new(params=pmap, now_ms~),
          attempt_num,
          skip_scc_gates=true,
          skip_erasure_gates=true,
          acquired_erasure_gates~,
          skip_ep_arm~,
        )
        Some(dr)
      }
    }
  }

  // 3. Check late-success compensation branch (`D-08.3`):
  //    Host has ALREADY transitioned into `late_success_host_states` (e.g. cancelled/timed_out)
  //    and a late `Succeeded` callback arrives for the matching attempt fence!
  let is_late_success_host = state_in_list(
    host_state,
    ep.late_success_host_states,
  )
  if is_late_success_host {
    match outcome {
      ExternalProcessSettlementKind::Succeeded =>
        match ep.compensation_kind {
          Some(comp_kind) => {
            // Deterministic compensation idempotency key derived STRICTLY from logical attempt
            // (NEVER incorporates `provider_receipt_id`, `D-08.3` / `R-06`).
            let comp_key = compute_external_process_compensation_key(
              ep.name,
              comp_kind,
              host_id,
              attempt_fence,
            )
            let (
              comp_proc_name,
              comp_contract,
              comp_max_att,
              comp_base_bo,
              comp_max_bo,
              comp_timeout,
              comp_fence,
            ) = match ep.compensation_process_name {
              Some(cpn) =>
                match self.external_process_by_name.get(cpn) {
                  Some(comp_ep) => {
                    let bump_op = @sql_compiler.compile_external_process_bump_fence_batch_op(
                      comp_ep,
                    )
                    let bump_sql = match bump_op {
                      @sql_compiler.SqlPlanOp::ExternalProcessBumpFenceBatch(
                        sql~,
                        ..
                      ) => sql
                      _ => ""
                    }
                    let brows = tx.query(bump_sql, [
                      @driver.SqlValue::Text(encode_pg_text_array([host_id])),
                    ]) catch {
                      err => raise map_tx_error(err, tx, during_commit=false)
                    }
                    self.record_executed_op_tag(bump_op.op_tag())
                    let new_cf = if brows.length() > 0 {
                      sql_value_as_int64(
                        brows[0].get_at(1).unwrap_or(@driver.SqlValue::Int(1L)),
                      ).unwrap_or(1L)
                    } else {
                      1L
                    }
                    (
                      comp_ep.name,
                      adapter_contract_to_sql(comp_ep.idempotency_contract),
                      comp_ep.max_attempts,
                      comp_ep.base_backoff_ms,
                      comp_ep.max_backoff_ms,
                      comp_ep.timeout_ms,
                      new_cf,
                    )
                  }
                  None =>
                    (
                      cpn,
                      adapter_contract_to_sql(ep.idempotency_contract),
                      ep.max_attempts,
                      ep.base_backoff_ms,
                      ep.max_backoff_ms,
                      ep.timeout_ms,
                      attempt_fence,
                    )
                }
              None =>
                (
                  "\{ep.name}:comp:\{comp_kind}",
                  adapter_contract_to_sql(ep.idempotency_contract),
                  ep.max_attempts,
                  ep.base_backoff_ms,
                  ep.max_backoff_ms,
                  ep.timeout_ms,
                  attempt_fence,
                )
            }

            // Enqueue compensation attempt with `ON CONFLICT ("op_idempotency_key") DO NOTHING`
            let enq_sql = match
              @sql_compiler.compile_external_process_enqueue_batch_op() {
              @sql_compiler.SqlPlanOp::ExternalProcessEnqueueBatch(sql~) => sql
              _ => ""
            }
            let comp_rows = tx.query(enq_sql, [
              @driver.SqlValue::Int(tx.tx_id()),
              @driver.SqlValue::Text(encode_pg_text_array([comp_proc_name])),
              @driver.SqlValue::Text(encode_pg_text_array([ep.host_entity])),
              @driver.SqlValue::Text(encode_pg_text_array([host_id])),
              @driver.SqlValue::Text(encode_pg_int64_array([comp_fence])),
              @driver.SqlValue::Text(encode_pg_text_array([comp_key])),
              @driver.SqlValue::Text(
                encode_pg_opt_text_array([Some(comp_kind)]),
              ),
              @driver.SqlValue::Text(encode_pg_opt_text_array([Some(ep.name)])),
              @driver.SqlValue::Text(
                encode_pg_opt_int64_array([Some(attempt_fence)]),
              ),
              @driver.SqlValue::Text(encode_pg_opt_text_array([attempt_crk])),
              @driver.SqlValue::Text(encode_pg_opt_text_array([attempt_subj])),
              @driver.SqlValue::Text(encode_pg_text_array([comp_contract])),
              @driver.SqlValue::Text(encode_pg_text_array([attempt_payload])),
              @driver.SqlValue::Text(encode_pg_int32_array([comp_max_att])),
              @driver.SqlValue::Text(encode_pg_int64_array([comp_base_bo])),
              @driver.SqlValue::Text(encode_pg_int64_array([comp_max_bo])),
              @driver.SqlValue::Text(encode_pg_int64_array([comp_timeout])),
              @driver.SqlValue::Int(now_ms),
            ]) catch {
              err => raise map_tx_error(err, tx, during_commit=false)
            }
            self.record_executed_op_tag(
              @sql_compiler.PlanOpTag::ExternalProcessEnqueueBatchTag,
            )
            let comp_att_id : String? = if comp_rows.length() > 0 {
              match comp_rows[0].get_at(0) {
                Some(@driver.SqlValue::Text(s)) => Some(s)
                _ => None
              }
            } else {
              None
            }

            // Mark primary attempt settled as late_success_compensated
            let _ = tx.execute(
              "UPDATE \"_ExternalProcessAttempt_\" SET \"status\" = 'settled', \"settled_outcome\" = 'late_success_compensated', \"provider_receipt_id\" = $2::text, \"lease_owner\" = NULL, \"lease_until_ms\" = NULL, \"claim_lease_token\" = NULL, \"updated_at_ms\" = $3::bigint WHERE \"id\" = $1::text",
              [
                @driver.SqlValue::Text(attempt_id),
                match provider_receipt_id {
                  Some(p) => @driver.SqlValue::Text(p)
                  None => @driver.SqlValue::Null
                },
                @driver.SqlValue::Int(now_ms),
              ],
            ) catch {
              err => raise map_tx_error(err, tx, during_commit=false)
            }

            let dr = dispatch_bound_inter(
              ep.on_late_success_interaction,
              Some((comp_proc_name, host_id)),
            )
            return SettleOutcome::Applied(
              dispatch=dr,
              compensation_attempt_id=comp_att_id,
              compensation_idempotency_key=Some(comp_key),
            )
          }
          None => return SettleOutcome::StaleAttemptIgnored
        }
      ExternalProcessSettlementKind::Failed(_) =>
        // Host already exited active states; late failure does not mutate cancelled host
        return SettleOutcome::StaleAttemptIgnored
    }
  }

  // 4. Normal active-state settlement check
  if ep.active_states.length() > 0 &&
    !state_in_list(host_state, ep.active_states) {
    return SettleOutcome::StaleAttemptIgnored
  }

  let (settled_label, err_sql, target_inter) = match outcome {
    ExternalProcessSettlementKind::Succeeded =>
      ("succeeded", @driver.SqlValue::Null, ep.on_success_interaction)
    ExternalProcessSettlementKind::Failed(reason~) =>
      ("failed", @driver.SqlValue::Text(reason), ep.on_failure_interaction)
  }

  let _ = tx.execute(
    "UPDATE \"_ExternalProcessAttempt_\" SET \"status\" = 'settled', \"settled_outcome\" = $2::text, \"provider_receipt_id\" = $3::text, \"last_error\" = COALESCE($4::text, \"last_error\"), \"lease_owner\" = NULL, \"lease_until_ms\" = NULL, \"claim_lease_token\" = NULL, \"updated_at_ms\" = $5::bigint WHERE \"id\" = $1::text",
    [
      @driver.SqlValue::Text(attempt_id),
      @driver.SqlValue::Text(settled_label),
      match provider_receipt_id {
        Some(p) => @driver.SqlValue::Text(p)
        None => @driver.SqlValue::Null
      },
      err_sql,
      @driver.SqlValue::Int(now_ms),
    ],
  ) catch {
    err => raise map_tx_error(err, tx, during_commit=false)
  }

  let dr = dispatch_bound_inter(target_inter, None)
  SettleOutcome::Applied(
    dispatch=dr,
    compensation_attempt_id=None,
    compensation_idempotency_key=None,
  )
}

///|
/// Atomically settles a fenced external process attempt in a single `SERIALIZABLE` transaction (`D-08.3`, `R-06`):
/// - Returns `SettleOutcome::StaleAttemptIgnored` if the attempt does not exist, host fence advanced,
///   or host left `active_states` without late-success compensation eligibility;
/// - Returns `SettleOutcome::AlreadySettled` if the matching attempt was already settled;
/// - Returns `SettleOutcome::Applied(...)` on first valid settlement (including deterministic
///   `compensation_idempotency_key` late-success compensation that never depends on `provider_receipt_id`).
pub async fn Engine::settle_external_process(
  self : Engine,
  process_name~ : String,
  host_id~ : String,
  attempt_fence~ : Int64,
  outcome~ : ExternalProcessSettlementKind,
  provider_receipt_id~ : String? = None,
  now_ms~ : Int64 = 0L,
  extra_params~ : Map[String, @driver.SqlValue] = Map([]),
) -> SettleOutcome raise EngineError {
  let ep = match self.external_process_by_name.get(process_name) {
    Some(e) => e
    None =>
      raise EngineError::InvalidParam(
        name="process_name",
        reason="unknown external process '\{process_name}'",
      )
  }

  // Resolve optional `causal_root_key` before opening `SERIALIZABLE` tx so `"_CausalRoot_"` UPSERT
  // is standalone Statement #1 when applicable
  let causal_root_key : String? = match
    (ep.causal_root_entity, ep.causal_root_col) {
    (Some(re), None) => Some("\{re}:\{host_id}")
    (Some(re), Some(rc)) =>
      if rc == "id" {
        Some("\{re}:\{host_id}")
      } else {
        let tbl = @sql_compiler.quote_pg_ident(ep.host_entity)
        let rc_q = @sql_compiler.quote_pg_ident(rc)
        let rows = self.driver.query(
          "SELECT h.\{rc_q} FROM \{tbl} AS h WHERE h.\"id\" = $1::text",
          [@driver.SqlValue::Text(host_id)],
        ) catch {
          err => raise map_non_tx_driver_error(err)
        }
        if rows.length() > 0 {
          match rows[0].get_at(0) {
            Some(@driver.SqlValue::Text(v)) => Some("\{re}:\{v}")
            _ => None
          }
        } else {
          None
        }
      }
    (None, None) => Some("\{ep.host_entity}:\{host_id}")
    (None, Some(rc)) =>
      if rc == "id" {
        Some("\{ep.host_entity}:\{host_id}")
      } else {
        let tbl = @sql_compiler.quote_pg_ident(ep.host_entity)
        let rc_q = @sql_compiler.quote_pg_ident(rc)
        let rows = self.driver.query(
          "SELECT h.\{rc_q} FROM \{tbl} AS h WHERE h.\"id\" = $1::text",
          [@driver.SqlValue::Text(host_id)],
        ) catch {
          err => raise map_non_tx_driver_error(err)
        }
        if rows.length() > 0 {
          match rows[0].get_at(0) {
            Some(@driver.SqlValue::Text(v)) => Some(v)
            _ => None
          }
        } else {
          None
        }
      }
  }
  let anchor_sql = match @sql_compiler.compile_causal_root_anchor_upsert_op() {
    @sql_compiler.SqlPlanOp::CausalRootAnchorUpsert(sql~) => sql
    _ => ""
  }

  let mut last_retry_sqlstate : String? = None
  let mut last_retry_msg : String = ""
  let retry_rng = self.new_retry_rng()

  for attempt = 1; attempt <= self.max_retries; attempt = attempt + 1 {
    let tx = self.driver.begin_transaction(@driver.IsolationLevel::Serializable) catch {
      err =>
        match err.classify(during_commit=false) {
          @driver.DriverFailureKind::RetryableConflict => {
            last_retry_sqlstate = extract_sqlstate_from_driver_error(err)
            last_retry_msg = driver_error_message(err)
            if attempt < self.max_retries {
              self.sleep_retry_backoff(retry_rng, attempt)
              continue
            }
            raise EngineError::RetryExhausted(
              attempts=attempt,
              last_sqlstate=last_retry_sqlstate,
              message=last_retry_msg,
            )
          }
          _ => raise map_non_tx_driver_error(err)
        }
    }

    let orphan_terminated : Ref[Bool] = { val: false, }
    let attempt_res : Result[
      SettleOutcome,
      (EngineError, Bool, String?, String),
    ] = try {
      // 0. Shared erasure fairness gates (`1..9999` ASC) BEFORE `"_CausalRoot_"` UPSERT (`N-03`, `N-06`)
      let ep_eg_set : Map[Int64, Bool] = Map([])
      let ep_eg_arr : Array[Int64] = []
      fn add_ep_eg(gid : Int64) -> Unit {
        if gid > 0L && !ep_eg_set.contains(gid) {
          ep_eg_set[gid] = true
          ep_eg_arr.push(gid)
        }
      }
      for gid in self.collect_erasure_gates_for_external_process(ep) {
        add_ep_eg(gid)
      }
      match causal_root_key {
        Some(crk) =>
          for gid in self.collect_erasure_gates_for_causal_root(crk, []) {
            add_ep_eg(gid)
          }
        None => ()
      }
      if ep_eg_arr.length() > 0 {
        let _ = self.acquire_erasure_gates_in_tx(tx, ep_eg_arr, exclusive=false)
      }
      match causal_root_key {
        Some(crk) => {
          let _ = tx.execute(anchor_sql, [@driver.SqlValue::Text(crk)]) catch {
            err => raise map_tx_error(err, tx, during_commit=false)
          }
          self.record_executed_op_tag(
            @sql_compiler.PlanOpTag::CausalRootAnchorUpsertTag,
          )
        }
        None => ()
      }
      let out = self.execute_settle_external_process_in_tx(
        tx,
        process_name,
        host_id,
        attempt_fence,
        outcome,
        provider_receipt_id,
        now_ms,
        extra_params,
        attempt,
        acquired_erasure_gates=Some(ep_eg_set),
        orphan_terminated=Some(orphan_terminated),
      )
      Ok(out)
    } catch {
      EngineError::DriverFailure(message~) => {
        let (is_ret, ss_opt, clean_msg) = parse_retryable_driver_failure(
          message,
        )
        if is_ret {
          Err(
            (
              EngineError::DriverFailure(message=clean_msg),
              true,
              ss_opt,
              clean_msg,
            ),
          )
        } else {
          Err((EngineError::DriverFailure(message~), false, None, message))
        }
      }
      err => Err((err, false, None, ""))
    }

    match attempt_res {
      Err((err, should_retry, sqlstate_opt, msg)) => {
        self.driver.rollback(tx) catch {
          _ => ()
        }
        if should_retry {
          last_retry_sqlstate = sqlstate_opt
          last_retry_msg = msg
          if attempt < self.max_retries {
            self.sleep_retry_backoff(retry_rng, attempt)
            continue
          }
          raise EngineError::RetryExhausted(
            attempts=attempt,
            last_sqlstate=last_retry_sqlstate,
            message=last_retry_msg,
          )
        }
        raise err
      }
      Ok(
        SettleOutcome::AlreadySettled
        | SettleOutcome::StaleAttemptIgnored as out,
      ) if !orphan_terminated.val => {
        self.driver.rollback(tx) catch {
          _ => ()
        }
        return out
      }
      Ok(out) => {
        let commit_res : Result[Unit, @driver.DriverError] = try {
          self.driver.commit(tx)
          Ok(())
        } catch {
          err => Err(err)
        }
        match commit_res {
          Ok(_) => return out
          Err(cerr) => {
            if is_retryable_driver_error(cerr, tx, during_commit=true) {
              last_retry_sqlstate = extract_sqlstate_from_driver_error(cerr)
              last_retry_msg = driver_error_message(cerr)
              if attempt < self.max_retries {
                self.sleep_retry_backoff(retry_rng, attempt)
                continue
              }
              raise EngineError::RetryExhausted(
                attempts=attempt,
                last_sqlstate=last_retry_sqlstate,
                message=last_retry_msg,
              )
            }
            raise map_tx_error(cerr, tx, during_commit=true)
          }
        }
      }
    }
  }

  raise EngineError::RetryExhausted(
    attempts=self.max_retries,
    last_sqlstate=last_retry_sqlstate,
    message=last_retry_msg,
  )
}

///|
/// Pure read-only inspection of `"_ExternalProcessAttempt_"` rows (optionally filtered by `process_name`).
pub async fn Engine::read_external_process_attempts(
  self : Engine,
  process_name~ : String? = None,
) -> Array[ExternalProcessAttempt] raise EngineError {
  if self.plan.external_processes().length() == 0 {
    return []
  }
  let (sql, params) = match process_name {
    Some(p) =>
      (
        "SELECT \"id\", \"tx_id\", \"process_name\", \"host_entity\", \"host_id\", \"attempt_fence\", \"op_idempotency_key\", \"compensation_kind\", \"source_process_name\", \"matched_attempt_fence\", \"causal_root_key\", \"subject_id\", \"idempotency_contract\", \"payload_json\", \"status\", \"attempts\", \"max_attempts\", \"base_backoff_ms\", \"max_backoff_ms\", \"timeout_ms\", \"next_attempt_at_ms\", \"claim_lease_token\", \"lease_owner\", \"lease_until_ms\", \"dispatch_started_at_ms\", \"settled_outcome\", \"provider_receipt_id\", \"last_error\" FROM \"_ExternalProcessAttempt_\" WHERE \"process_name\" = $1::text ORDER BY \"id\" COLLATE \"C\" ASC",
        [@driver.SqlValue::Text(p)],
      )
    None =>
      (
        "SELECT \"id\", \"tx_id\", \"process_name\", \"host_entity\", \"host_id\", \"attempt_fence\", \"op_idempotency_key\", \"compensation_kind\", \"source_process_name\", \"matched_attempt_fence\", \"causal_root_key\", \"subject_id\", \"idempotency_contract\", \"payload_json\", \"status\", \"attempts\", \"max_attempts\", \"base_backoff_ms\", \"max_backoff_ms\", \"timeout_ms\", \"next_attempt_at_ms\", \"claim_lease_token\", \"lease_owner\", \"lease_until_ms\", \"dispatch_started_at_ms\", \"settled_outcome\", \"provider_receipt_id\", \"last_error\" FROM \"_ExternalProcessAttempt_\" ORDER BY \"id\" COLLATE \"C\" ASC",
        [],
      )
  }
  let rows = self.driver.query(sql, params) catch {
    err => raise map_non_tx_driver_error(err)
  }
  let out : Array[ExternalProcessAttempt] = []
  for r in rows {
    out.push(row_to_external_process_attempt(r))
  }
  out
}
