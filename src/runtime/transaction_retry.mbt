///|
/// Transaction isolation and retry policy for `Controller::dispatch` (`D-05`).
#derive(Eq, Debug)
pub(all) struct DispatchOptions {
  isolation : @driver.IsolationLevel
  max_retries : Int32
  retry_backoff_ms : Array[Int32]
}

///|
pub fn DispatchOptions::default() -> DispatchOptions {
  {
    isolation: @driver.IsolationLevel::ReadCommitted,
    max_retries: 5,
    retry_backoff_ms: [2, 5, 10, 25, 50],
  }
}

///|
pub fn DispatchOptions::new(
  isolation~ : @driver.IsolationLevel = @driver.IsolationLevel::ReadCommitted,
  max_retries~ : Int32 = 5,
  retry_backoff_ms~ : Array[Int32] = [2, 5, 10, 25, 50],
) -> DispatchOptions {
  { isolation, max_retries, retry_backoff_ms, }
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
pub fn is_retryable_runtime_error(err : RuntimeError) -> Bool {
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
pub fn is_require_serializable_retry(err : RuntimeError) -> Bool {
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
/// - Upgrades isolation to `Serializable` on `RuntimeError::RequireSerializableRetry`.
/// - Retries up to `options.max_retries` times on retryable conflicts, raising
///   `RuntimeError::TransactionRetryExhausted` once attempts are exhausted.
async fn[T] run_with_transaction_retry(
  driver : &@driver.DatabaseDriver,
  operation : String,
  options : DispatchOptions,
  run_attempt : async (&@driver.TransactionConn, @driver.IsolationLevel, Int32) -> T,
) -> (T, Int32, @driver.IsolationLevel) raise RuntimeError {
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
  for ;; {
    attempt = attempt + 1
    try {
      let value = @driver.with_transaction(
        driver,
        isolation=current_isolation,
        async fn(tx) { run_attempt(tx, current_isolation, attempt) },
      )
      return (value, attempt, current_isolation)
    } catch {
      err => {
        let lifted = lift_runtime_error(operation, err)
        if is_require_serializable_retry(lifted) {
          let next_iso = @driver.IsolationLevel::Serializable
          caps.check_isolation(next_iso) catch {
            cap_err => raise RuntimeError::Driver(cap_err)
          }
          current_isolation = next_iso
          if attempt < max_attempts {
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
        if is_retryable_runtime_error(lifted) {
          if attempt < max_attempts {
            let delay = retry_backoff_delay_ms(
              options.retry_backoff_ms,
              attempt - 1,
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
