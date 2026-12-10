///|
/// Structured error codes for the dispatch idempotency ledger.
#derive(Eq, Debug)
pub(all) enum IdempotencyErrorCode {
  InFlight
  Conflict
}

///|
/// Boundary error codes for `run_in_business_transaction` ownership and
/// transaction path uniqueness.
#derive(Eq, Debug)
pub(all) enum BusinessTransactionBoundaryCode {
  NestedStorageTransaction
  Reentrant
  SavepointUnsupported
  Aborted
  TransactionsUnsupported
  DispatchInNonBtTransaction
}

///|
/// Validation error codes for explicit post-commit obligation rerun APIs
/// (`rerun_post_commit` / `rerun_create_mutation_side_effects`).
#derive(Eq, Debug)
pub(all) enum PostCommitRerunErrorCode {
  InvalidInput
  UnknownRecordName
  RecordNotFound
  UnsupportedMutationType
  InBusinessTransaction
}

///|
/// Fine-grained classification of synchronous optimistic concurrency conflicts.
#derive(Eq, Debug)
pub(all) enum ConcurrencyConflictKind {
  StateCasMismatch
  VersionConflict
  FenceLost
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
  ConcurrencyConflict(
    kind~ : ConcurrencyConflictKind,
    entity~ : String,
    record_id~ : String,
    detail~ : String,
  )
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
  NestedDispatch(
    outer_interaction~ : String,
    nested_interaction~ : String,
    message~ : String,
  )
  BusinessTransactionBoundary(
    code~ : BusinessTransactionBoundaryCode,
    business_transaction_name~ : String?,
    message~ : String,
  )
  PostCommitRerun(
    code~ : PostCommitRerunErrorCode,
    record_name~ : String?,
    record_id~ : String?,
    business_transaction_name~ : String?,
    message~ : String,
  )
}
