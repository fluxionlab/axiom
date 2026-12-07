///|
/// Structured error codes for the dispatch idempotency ledger (`D-05`).
#derive(Eq, Debug)
pub(all) enum IdempotencyErrorCode {
  InFlight
  Conflict
}

///|
/// Structured errors emitted by the Axiom runtime scheduler and controller.
#derive(Eq, Debug)
pub(all) suberror RuntimeError {
  UnknownInteraction(String)
  InvalidPayload(interaction~ : String, detail~ : String)
  AdmissionDenied(interaction~ : String, condition~ : String, reason~ : String)
  ActionFailed(interaction~ : String, message~ : String)
  DerivedFieldWriteForbidden(entity~ : String, field~ : String)
  CyclicComputationDependency(Array[String])
  DuplicateComputation(String)
  Storage(@storage.StorageError)
  Driver(@driver.DriverError)
  ComputationFailed(computation~ : String, message~ : String)
  Unsupported(String)
  RetryableWriteConflict(reason~ : String)
  RequireSerializableRetry(reason~ : String)
  TransactionRetryExhausted(
    operation~ : String,
    attempts~ : Int32,
    isolation~ : @driver.IsolationLevel,
    last_error~ : String,
  )
  Idempotency(
    code~ : IdempotencyErrorCode,
    scope_namespace~ : String,
    idempotency_key~ : String,
    interaction~ : String,
    message~ : String,
  )
}
