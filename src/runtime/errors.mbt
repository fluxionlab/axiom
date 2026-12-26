///|
/// Structured error codes for the dispatch idempotency ledger.
#derive(Eq, Debug)
pub(all) enum IdempotencyErrorCode {
  InFlight
  Conflict
  /// The key was used by the same caller with another payload. Nothing was done.
  PayloadMismatch
  /// The same dispatch was made before and has taken effect. The caller would not be admitted
  /// now, so its result is not given again.
  AlreadyDone
}

///|
/// Boundary error codes for `run_in_business_transaction` ownership.
#derive(Eq, Debug)
pub(all) enum BusinessTransactionBoundaryCode {
  Reentrant
  SavepointUnsupported
  Aborted
  TransactionsUnsupported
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
/// Structured admission policy decision returned by handlers registered via
/// `Controller::register_policy_condition`.
#derive(Eq, Debug)
pub(all) enum PolicyDecision {
  Allow
  Deny(
    code~ : String,
    status_hint~ : Int32?,
    reason~ : String,
    params~ : Map[String, Json]?,
  )
}

///|
/// Convenience constructor for `PolicyDecision::Deny` with optional defaults.
pub fn PolicyDecision::deny(
  code~ : String = "",
  reason~ : String = "admission condition evaluated to false",
  status_hint~ : Int32? = None,
  params~ : Map[String, Json]? = None,
) -> PolicyDecision {
  PolicyDecision::Deny(code~, status_hint~, reason~, params~)
}

///|
/// What a computation leaves to a hook of the controller.
#derive(Eq, Debug)
pub(all) enum KeptWork {
  /// The timers it sets: `RuntimeHook::keeps_timers`.
  Timers
  /// The tasks of its asynchronous output: `RuntimeHook::keeps_tasks_of` and
  /// `AsyncTaskLifecycleHook::keeps_tasks_of`.
  AsyncTasks
}

///|
/// Structured errors emitted by the Axiom runtime scheduler and controller.
#derive(Eq, Debug)
pub(all) suberror RuntimeError {
  UnknownInteraction(String)
  InvalidPayload(interaction~ : String, detail~ : String)
  AdmissionDenied(
    interaction~ : String,
    condition~ : String,
    reason~ : String,
    code~ : String?,
    status_hint~ : Int32?,
    params~ : Map[String, Json]?,
  )
  ActionRejected(
    interaction~ : String,
    code~ : String,
    message~ : String,
    status_hint~ : Int32?,
    retryable~ : Bool,
    params~ : Map[String, Json]?,
  )
  ActionFailed(interaction~ : String, message~ : String)
  DerivedFieldWriteForbidden(entity~ : String, field~ : String)
  CyclicComputationDependency(Array[String])
  DuplicateComputation(String)
  Storage(@storage.StorageError)
  Driver(@driver.DriverError)
  ComputationFailed(computation~ : String, message~ : String)
  Unsupported(String)
  /// `computation` leaves `work` to a hook, and no hook of the controller keeps it, so nothing
  /// would ever come of it: attach the engine that does (`ScheduledTriggerEngine`, or the
  /// `AsyncComputationEngine` that defines the computation) before `setup`.
  KeeperMissing(computation~ : String, work~ : KeptWork)
  /// The database is of another model than the controller's: by its manifest, whose hash is
  /// `database_model_hash`. Nothing of the database was changed.
  ManifestMismatch(
    declared_model_hash~ : String,
    database_model_hash~ : String,
    message~ : String,
  )
  /// The database is between two versions: a migration that has not finished has
  /// changed what the version before it reads or writes. `setup` does not start on
  /// it. `changed` says what it has changed.
  UnfinishedMigration(
    migration_id~ : String,
    target_model_hash~ : String,
    phase~ : String,
    changed~ : Array[String],
    message~ : String,
  )
  /// Entries of the outbox, timers or attempts of external processes are not finished,
  /// and the schema has no declaration that would take them up. `setup` does not start.
  /// `found` says of which declarations, and how many of each.
  UnfinishedWork(found~ : Array[String], message~ : String)
  /// The database has links, or rows of an input of a merged entity, that nothing of the
  /// schema reads: what they are of has another name in it, or is gone. `setup` does not
  /// start. `found` says where they are, and how many.
  UnclaimedRows(found~ : Array[String], message~ : String)
  /// A handler was to be registered under `name`, and the schema declares nothing of the kind
  /// by that name, so it would never run. `similar` are the declared names it may have been
  /// meant for.
  UnknownHandlerName(
    kind~ : HandlerKind,
    name~ : String,
    similar~ : Array[String],
  )
  /// The schema leaves these to the application, `needed_by` would run them, and they are not
  /// registered. Nothing was written and no row was claimed: register them before `setup`, in
  /// every program that makes that call.
  HandlersMissing(needed_by~ : String, missing~ : Array[MissingHandler])
  /// The sequence has fewer numbers left in the scope than were asked for: the
  /// last one it gave, or a row was given, is too near the greatest `Int64`.
  /// `scope` is the scope as the counter of the sequence is kept under. Trying
  /// again does not help.
  SequenceExhausted(sequence~ : String, scope~ : String)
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
  /// An interaction was dispatched in a business transaction whose isolation (`actual`) is
  /// lower than the one `Controller::dispatch` runs it at (`required`), or it came to a
  /// computation that needs `required`. Nothing is left written. Open the transaction at
  /// `required`, or dispatch outside it.
  InsufficientIsolation(
    interaction~ : String,
    required~ : @driver.IsolationLevel,
    actual~ : @driver.IsolationLevel,
    business_transaction_name~ : String,
  )
  PostCommitRerun(
    code~ : PostCommitRerunErrorCode,
    record_name~ : String?,
    record_id~ : String?,
    business_transaction_name~ : String?,
    message~ : String,
  )
  /// `operation` has committed, and nothing of it is undone. `failures` are the errors of the hooks
  /// that were told so. Not raised by a dispatch, which gives them in
  /// `DispatchResult.post_commit_phase`.
  AfterCommitFailed(
    operation~ : String,
    failures~ : Array[PostCommitPhaseFailure],
  )
  /// A retention run stopped at `error`. What `report` counts has committed before, and is not
  /// undone; its `post_commit_failures` are those of the hooks that were told of it.
  RetentionIncomplete(report~ : RetentionReport, error~ : RuntimeError)
}

///|
/// Convenience constructor for `RuntimeError::AdmissionDenied` with optional structured diagnostic defaults.
pub fn RuntimeError::admission_denied(
  interaction~ : String,
  condition~ : String,
  reason~ : String,
  code~ : String? = None,
  status_hint~ : Int32? = None,
  params~ : Map[String, Json]? = None,
) -> RuntimeError {
  RuntimeError::AdmissionDenied(
    interaction~,
    condition~,
    reason~,
    code~,
    status_hint~,
    params~,
  )
}

///|
/// Convenience constructor for `RuntimeError::ActionRejected` with optional structured diagnostic defaults.
pub fn RuntimeError::action_rejected(
  interaction~ : String,
  code~ : String,
  message~ : String,
  status_hint~ : Int32? = None,
  retryable~ : Bool = false,
  params~ : Map[String, Json]? = None,
) -> RuntimeError {
  RuntimeError::ActionRejected(
    interaction~,
    code~,
    message~,
    status_hint~,
    retryable~,
    params~,
  )
}
