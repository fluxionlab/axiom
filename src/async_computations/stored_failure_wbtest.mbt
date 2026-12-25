// What is stored of a failure says which error it was. `StoredFailure::of` is given any `Error`, so
// it ends in a catch-all, and the compiler does not see that a kind of error was left out there. The
// functions here have an arm for each kind and no catch-all: a new kind does not compile until it is
// named here, and goes into the errors below and into `StoredFailure::of` with it.

///|
fn stf_of_driver(err : @driver.DriverError) -> String {
  match err {
    ConnectionFailed(_) => "ConnectionFailed"
    QueryFailed(..) => "QueryFailed"
    UniqueViolation(..) => "UniqueViolation"
    CheckViolation(..) => "CheckViolation"
    ForeignKeyViolation(..) => "ForeignKeyViolation"
    NotNullViolation(..) => "NotNullViolation"
    RetryableConflict(..) => "RetryableConflict"
    TransactionCapability(_) => "TransactionCapability"
    ConnectionBusy(_) => "ConnectionBusy"
    Closed => "Closed"
    Unsupported(_) => "Unsupported"
  }
}

///|
fn stf_of_storage(err : @storage.StorageError) -> String {
  match err {
    UnknownEntity(_) => "UnknownEntity"
    UnknownProperty(..) => "UnknownProperty"
    UnknownRelation(..) => "UnknownRelation"
    RecordNotFound(..) => "RecordNotFound"
    UniqueConstraintViolation(..) => "UniqueConstraintViolation"
    NonNullConstraintViolation(..) => "NonNullConstraintViolation"
    CheckConstraintViolation(..) => "CheckConstraintViolation"
    Driver(err) => stf_of_driver(err)
    OlderInternalState(..) => "OlderInternalState"
    InvalidRecord(_) => "InvalidRecord"
    InvalidQuery(_) => "InvalidQuery"
    Unsupported(_) => "Unsupported"
  }
}

///|
/// What a handler gets that reads a large object which has been deleted, or is not what it was.
fn stf_of_blob_read(err : @storage.ExternalBlobReadError) -> String {
  match err {
    NotFound(..) => "ExternalBlobNotFound"
    Store(err) => stf_of_storage(err)
    ContentMismatch(..) => "ExternalBlobContentMismatch"
  }
}

///|
fn stf_of_runtime(err : @runtime.RuntimeError) -> String {
  match err {
    UnknownInteraction(_) => "UnknownInteraction"
    InvalidPayload(..) => "InvalidPayload"
    AdmissionDenied(..) => "AdmissionDenied"
    ActionRejected(..) => "ActionRejected"
    ActionFailed(..) => "ActionFailed"
    DerivedFieldWriteForbidden(..) => "DerivedFieldWriteForbidden"
    CyclicComputationDependency(_) => "CyclicComputationDependency"
    DuplicateComputation(_) => "DuplicateComputation"
    Storage(err) => stf_of_storage(err)
    Driver(err) => stf_of_driver(err)
    ComputationFailed(..) => "ComputationFailed"
    Unsupported(_) => "Unsupported"
    KeeperMissing(..) => "KeeperMissing"
    ManifestMismatch(..) => "ManifestMismatch"
    UnfinishedMigration(..) => "UnfinishedMigration"
    UnfinishedWork(..) => "UnfinishedWork"
    UnclaimedRows(..) => "UnclaimedRows"
    UnknownHandlerName(..) => "UnknownHandlerName"
    HandlersMissing(..) => "HandlersMissing"
    SequenceExhausted(..) => "SequenceExhausted"
    ConcurrencyConflict(..) => "ConcurrencyConflict"
    RetryableWriteConflict(..) => "RetryableWriteConflict"
    RequireSerializableRetry(..) => "RequireSerializableRetry"
    TransactionRetryExhausted(..) => "TransactionRetryExhausted"
    Idempotency(..) => "Idempotency"
    NestedDispatch(..) => "NestedDispatch"
    BusinessTransactionBoundary(..) => "BusinessTransactionBoundary"
    InsufficientIsolation(..) => "InsufficientIsolation"
    PostCommitRerun(..) => "PostCommitRerun"
    AfterCommitFailed(..) => "AfterCommitFailed"
    RetentionIncomplete(..) => "RetentionIncomplete"
  }
}

///|
fn stf_of_async(err : AsyncError) -> String {
  match err {
    UnknownComputation(_) => "UnknownComputation"
    DuplicateComputation(_) => "DuplicateComputation"
    InvalidConfiguration(_) => "InvalidConfiguration"
    InvalidCleanupStatus(_) => "InvalidCleanupStatus"
    MaintenanceFailed(..) => "MaintenanceFailed"
    Runtime(err) => stf_of_runtime(err)
    Storage(err) => stf_of_storage(err)
    Driver(err) => stf_of_driver(err)
  }
}

///|
/// One of each kind.
let stf_driver_errors : Array[@driver.DriverError] = [
  ConnectionFailed("m"),
  QueryFailed(sqlstate=None, message="m"),
  UniqueViolation(constraint=None, message="m"),
  CheckViolation(constraint=None, message="m"),
  ForeignKeyViolation(message="m"),
  NotNullViolation(column=None, message="m"),
  RetryableConflict(sqlstate=None, message="m"),
  TransactionCapability("m"),
  ConnectionBusy("m"),
  Closed,
  Unsupported("m"),
]

///|
let stf_storage_errors : Array[@storage.StorageError] = [
  UnknownEntity("E"),
  UnknownProperty(entity="E", property="p"),
  UnknownRelation(owner="E", relation="r"),
  RecordNotFound(entity="E", id="1"),
  UniqueConstraintViolation(
    entity="E",
    constraint="c",
    violation_code=None,
    message="m",
  ),
  NonNullConstraintViolation(
    entity="E",
    constraint="c",
    property="p",
    violation_code=None,
    message="m",
  ),
  CheckConstraintViolation(
    entity="E",
    constraint="c",
    violation_code=None,
    message="m",
  ),
  OlderInternalState(key="k", message="m"),
  InvalidRecord("m"),
  InvalidQuery("m"),
  Unsupported("m"),
]

///|
let stf_blob_read_errors : Array[@storage.ExternalBlobReadError] = [
  NotFound(uri="u"),
  ContentMismatch(
    descriptor=@storage.ExternalBlobDescriptor::new(
      uri="u",
      sha256="s",
      byte_length=1,
    ),
    actual_sha256="t",
    actual_byte_length=1,
  ),
]

///|
let stf_runtime_errors : Array[@runtime.RuntimeError] = [
  UnknownInteraction("I"),
  InvalidPayload(interaction="I", detail="m"),
  AdmissionDenied(
    interaction="I",
    condition="c",
    reason="m",
    code=None,
    status_hint=None,
    params=None,
  ),
  ActionRejected(
    interaction="I",
    code="c",
    message="m",
    status_hint=None,
    retryable=false,
    params=None,
  ),
  ActionFailed(interaction="I", message="m"),
  DerivedFieldWriteForbidden(entity="E", field="p"),
  CyclicComputationDependency(["a", "a"]),
  DuplicateComputation("a"),
  ComputationFailed(computation="a", message="m"),
  Unsupported("m"),
  KeeperMissing(computation="a", work=Timers),
  ManifestMismatch(
    declared_model_hash="a",
    database_model_hash="b",
    message="m",
  ),
  UnfinishedMigration(
    migration_id="a",
    target_model_hash="b",
    phase="p",
    changed=[],
    message="m",
  ),
  UnfinishedWork(found=[], message="m"),
  UnclaimedRows(found=[], message="m"),
  UnknownHandlerName(kind=ExternalProcess, name="a", similar=[]),
  HandlersMissing(needed_by="n", missing=[]),
  SequenceExhausted(sequence="a", scope="s"),
  ConcurrencyConflict(kind=FenceLost, entity="E", record_id="1", detail="m"),
  RetryableWriteConflict(reason="m"),
  RequireSerializableRetry(reason="m"),
  TransactionRetryExhausted(
    operation="o",
    attempts=3,
    isolation=Serializable,
    last_error="m",
  ),
  Idempotency(
    code=InFlight,
    scope_namespace="n",
    idempotency_key="k",
    interaction="I",
    message="m",
  ),
  NestedDispatch(outer_interaction="I", nested_interaction="J", message="m"),
  BusinessTransactionBoundary(
    code=Aborted,
    business_transaction_name=None,
    message="m",
  ),
  InsufficientIsolation(
    interaction="I",
    required=Serializable,
    actual=ReadCommitted,
    business_transaction_name="b",
  ),
  PostCommitRerun(
    code=InvalidInput,
    record_name=None,
    record_id=None,
    business_transaction_name=None,
    message="m",
  ),
  AfterCommitFailed(operation="o", failures=[]),
  RetentionIncomplete(
    report={ entities: [], removed: 0, post_commit_failures: [], },
    error=Unsupported("m"),
  ),
]

///|
let stf_async_errors : Array[AsyncError] = [
  UnknownComputation("a"),
  DuplicateComputation("a"),
  InvalidConfiguration("m"),
  InvalidCleanupStatus([]),
  MaintenanceFailed(operation="o", report=[], failures=[]),
]

///|
test "a stored failure says which error of the framework it was" {
  let schema = @core.Schema::compile([@core.SchemaModule::new("stf")])
  let wrong : Array[String] = []
  let told = (err : Error, kind : String) => {
    let stored = StoredFailure::of(schema, err).kind
    if stored != kind {
      wrong.push("\{kind} is stored as \{stored}")
    }
  }
  for err in stf_driver_errors {
    told(err, stf_of_driver(err))
    told(@storage.StorageError::Driver(err), stf_of_driver(err))
  }
  for err in stf_storage_errors {
    told(err, stf_of_storage(err))
    told(@runtime.RuntimeError::Storage(err), stf_of_storage(err))
    told(@storage.ExternalBlobReadError::Store(err), stf_of_storage(err))
  }
  for err in stf_blob_read_errors {
    told(err, stf_of_blob_read(err))
  }
  for err in stf_runtime_errors {
    told(err, stf_of_runtime(err))
    told(AsyncError::Runtime(err), stf_of_runtime(err))
  }
  for err in stf_async_errors {
    told(err, stf_of_async(err))
  }
  told(Failure::Failure("m"), "ApplicationError")
  assert_eq(wrong, [])
}
