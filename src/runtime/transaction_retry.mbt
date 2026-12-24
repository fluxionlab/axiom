///|
/// Optional caller-supplied query filters, projection, pagination/sorting modifiers,
/// virtual vector distance projection (`include_distance_as`), and PostgreSQL HNSW
/// iterative scan mode (`iterative_scan`) for `ActionKind::Get` interactions.
/// Merged monotonically with the interaction's declarative `DataPolicy`.
/// One that names a `Secret` column in a condition or an order, wherever in the
/// query it is, is refused with `AdmissionDenied`. On a relation the last two
/// are refused with `InvalidQuery`.
#derive(Eq, Debug)
pub(all) struct GetQueryOptions {
  match_exp : @storage.MatchExp?
  attribute_query : @storage.AttributeQuery?
  modifier : @storage.Modifier?
  include_distance_as : String?
  iterative_scan : @storage.HnswIterativeScan?
}

///|
/// A query that shares no array with `self`, at any depth.
fn GetQueryOptions::detached(self : GetQueryOptions) -> GetQueryOptions {
  {
    ..self,
    match_exp: self.match_exp.map(@storage.MatchExp::detached),
    attribute_query: self.attribute_query.map(@storage.AttributeQuery::detached),
    modifier: self.modifier.map(@storage.Modifier::detached),
  }
}

///|
pub fn GetQueryOptions::new(
  match_exp~ : @storage.MatchExp? = None,
  attribute_query~ : @storage.AttributeQuery? = None,
  modifier~ : @storage.Modifier? = None,
  include_distance_as~ : String? = None,
  iterative_scan~ : @storage.HnswIterativeScan? = None,
) -> GetQueryOptions {
  { match_exp, attribute_query, modifier, include_distance_as, iterative_scan, }
}

///|
/// Opaque capability token authorizing dispatch of `InteractionVisibility::Internal`
/// interactions by internal framework subsystems (such as `_ScheduledTrigger_`) or
/// explicit system callers.
#derive(Eq, Debug)
pub struct InternalDispatchCredential {
  priv caller : String
}

///|
/// Mints a system `InternalDispatchCredential` tagged with a non-empty caller identity.
pub fn InternalDispatchCredential::system(
  caller : String,
) -> InternalDispatchCredential {
  let trimmed = caller.trim().to_owned()
  { caller: if trimmed.length() > 0 { trimmed } else { "system" }, }
}

///|
/// Returns the caller identity attached to this internal dispatch credential.
pub fn InternalDispatchCredential::caller(
  self : InternalDispatchCredential,
) -> String {
  self.caller
}

///|
/// Transaction isolation, retry, optional read-query policy, and optional internal
/// dispatch credential for `Controller::dispatch`.
#derive(Eq, Debug)
pub(all) struct DispatchOptions {
  isolation : @driver.IsolationLevel
  isolation_override : @driver.IsolationLevel?
  max_retries : Int32
  retry_backoff_ms : Array[Int32]
  query : GetQueryOptions?
  internal_credential : InternalDispatchCredential?
}

///|
pub fn DispatchOptions::default() -> DispatchOptions {
  {
    isolation: @driver.IsolationLevel::ReadCommitted,
    isolation_override: None,
    max_retries: 5,
    retry_backoff_ms: [2, 5, 10, 25, 50],
    query: None,
    internal_credential: None,
  }
}

///|
pub fn DispatchOptions::new(
  isolation? : @driver.IsolationLevel,
  max_retries~ : Int32 = 5,
  retry_backoff_ms~ : Array[Int32] = [2, 5, 10, 25, 50],
  query~ : GetQueryOptions? = None,
  internal_credential~ : InternalDispatchCredential? = None,
) -> DispatchOptions {
  let effective_iso = match isolation {
    Some(iso) => iso
    None => @driver.IsolationLevel::ReadCommitted
  }
  {
    isolation: effective_iso,
    isolation_override: isolation,
    max_retries,
    retry_backoff_ms,
    query,
    internal_credential,
  }
}

///|
/// Returns a copy of these `DispatchOptions` authorized with `credential` for
/// dispatching `InteractionVisibility::Internal` interactions.
pub fn DispatchOptions::with_internal_credential(
  self : DispatchOptions,
  credential : InternalDispatchCredential,
) -> DispatchOptions {
  { ..self, internal_credential: Some(credential), }
}

///|
/// These options as they are now: what the caller does later to an array in them does not reach the
/// copy. For an operation that goes on asking them after it has waited for something.
pub fn DispatchOptions::detached(self : DispatchOptions) -> DispatchOptions {
  {
    ..self,
    retry_backoff_ms: self.retry_backoff_ms.copy(),
    query: self.query.map(GetQueryOptions::detached),
  }
}

///|
/// Resolves effective transaction isolation for a dispatch by honoring explicit caller
/// overrides (`options.isolation_override`) and otherwise applying the statically
/// decided `ExecutionIsolation` `plan_iso` (Pass 6, raised by
/// `Controller::dispatch_static_isolation` for handler-backed interactions).
fn resolve_plan_isolation(
  plan_iso : @core.ExecutionIsolation,
  options : DispatchOptions,
) -> DispatchOptions {
  match options.isolation_override {
    Some(_) => options
    None => {
      let target_iso = match plan_iso {
        @core.ExecutionIsolation::Serializable =>
          @driver.IsolationLevel::Serializable
        @core.ExecutionIsolation::ReadCommitted
        | @core.ExecutionIsolation::ReadOnly =>
          @driver.IsolationLevel::ReadCommitted
      }
      { ..options, isolation: target_iso, }
    }
  }
}

///|
/// Outcome of an idempotency-enabled `Controller::dispatch`.
#derive(Eq, Debug)
pub(all) enum DispatchOutcome {
  Applied
  Replayed
}

///|
/// Returns `true` when `err` represents a retryable transaction conflict
/// (`40001` serialization_failure, `40P01` deadlock_detected, `55P03` lock_not_available,
/// `SQLITE_BUSY`, or framework `RetryableWriteConflict`).
fn is_retryable_runtime_error(err : RuntimeError) -> Bool {
  match err {
    RuntimeError::Driver(@driver.DriverError::RetryableConflict(..)) => true
    RuntimeError::Storage(
      @storage.StorageError::Driver(@driver.DriverError::RetryableConflict(..)),
    ) => true
    RuntimeError::RetryableWriteConflict(..) => true
    _ => false
  }
}

///|
/// Returns `true` when `err` requests promoting the next attempt to `SERIALIZABLE` isolation.
fn is_require_serializable_retry(err : RuntimeError) -> Bool {
  match err {
    RuntimeError::RequireSerializableRetry(..) => true
    _ => false
  }
}

///|
fn retry_backoff_delay_ms(backoff : Array[Int32], retry_index : Int32) -> Int32 {
  if backoff.length() == 0 {
    return 0
  }
  let idx = if retry_index < 0 {
    0
  } else if retry_index >= backoff.length() {
    backoff.length() - 1
  } else {
    retry_index
  }
  let v = backoff[idx]
  if v < 0 {
    0
  } else {
    v
  }
}

///|
/// Executes `run_attempt` inside a retryable database transaction boundary.
/// - Validates driver transaction & isolation capability up front and upon `Serializable` upgrade.
/// - Rolls back the database transaction cleanly on every failed attempt before retrying.
/// - Upgrades isolation to `Serializable` on `RuntimeError::RequireSerializableRetry`. That one
///   attempt, which is made at most once, takes none of `options.max_retries`: nothing was lost
///   to another transaction. Asked for again at `Serializable`, it is a retry like any other.
/// - Retries up to `options.max_retries` times on retryable conflicts, raising
///   `RuntimeError::TransactionRetryExhausted` once attempts are exhausted.
/// - Gives the value, the attempts and the isolation only to what comes after the commit.
async fn[T] run_with_transaction_retry(
  driver : &@driver.DatabaseDriver,
  operation : String,
  options : DispatchOptions,
  run_attempt : async (&@driver.TransactionConn, @driver.IsolationLevel, Int32) -> T,
  on_rollback~ : (Int64) -> Unit = fn(_) { () },
) -> @committed.Committed[(T, Int32, @driver.IsolationLevel)] raise RuntimeError {
  let options = options.detached()
  if options.max_retries < 0 {
    raise RuntimeError::Unsupported(
      "dispatch max_retries must be non-negative (got " +
      options.max_retries.to_string() +
      ")",
    )
  }
  let max_attempts = options.max_retries + 1
  let caps = driver.capabilities()
  let mut current_isolation = options.isolation
  caps.check_isolation(current_isolation) catch {
    err => raise RuntimeError::Driver(err)
  }
  let mut attempt = 0
  let mut raised = 0
  for ;; {
    attempt = attempt + 1
    let mut attempt_tx_id : Int64? = None
    try {
      let value = @driver.with_transaction(
        @kernel.Cap::mint(),
        driver,
        isolation=current_isolation,
        async fn(tx) {
          attempt_tx_id = Some(tx.tx_id())
          run_attempt(tx, current_isolation, attempt)
        },
      )
      return @committed.Committed::new((value, attempt, current_isolation))
    } catch {
      err => {
        match attempt_tx_id {
          Some(tid) => on_rollback(tid)
          None => ()
        }
        let lifted = lift_runtime_error(operation, err)
        if is_require_serializable_retry(lifted) &&
          !(current_isolation is Serializable) {
          let next_iso = @driver.IsolationLevel::Serializable
          caps.check_isolation(next_iso) catch {
            cap_err => raise RuntimeError::Driver(cap_err)
          }
          current_isolation = next_iso
          raised = 1
          continue
        }
        if is_retryable_runtime_error(lifted) ||
          is_require_serializable_retry(lifted) {
          if attempt < max_attempts + raised {
            let delay = retry_backoff_delay_ms(
              options.retry_backoff_ms,
              attempt - 1 - raised,
            )
            if delay > 0 {
              @async.sleep(delay)
            }
            continue
          }
          let generic : Error = lifted
          raise RuntimeError::TransactionRetryExhausted(
            operation~,
            attempts=attempt,
            isolation=current_isolation,
            last_error=generic.to_string(),
          )
        }
        raise lifted
      }
    }
  }
}
