///|
/// What is stored of an error with the entry or the timer that failed by it: which error it was, and
/// its code where the framework, the database or the schema has set that. Its text is not stored, and
/// neither is a code that was made up where the error was raised: either may repeat a value of a
/// secret column, and there need not be a row left to tell by. The error itself goes to whoever is
/// there when it happens.
///
/// Shared with the migration, whose failed runs are noted in the same way.
pub struct StoredFailure {
  priv kind : String
  priv code : StoredCode
}

///|
priv enum StoredCode {
  /// The error has none.
  NoCode
  Code(String)
  /// The error has one that is not stored, and whoever reads the row is told so.
  NotStored
}

///|
/// Of a code made up where the error was raised.
fn StoredCode::made_up(code : String?) -> StoredCode {
  if code is (None | Some("")) {
    NoCode
  } else {
    NotStored
  }
}

///|
/// A failure that is known by its kind alone.
pub fn StoredFailure::named(kind : String) -> StoredFailure {
  { kind, code: NoCode, }
}

///|
pub fn StoredFailure::of(schema : @core.Schema, err : Error) -> StoredFailure {
  let named = StoredFailure::named
  match err {
    AsyncError::Runtime(err) => StoredFailure::of(schema, err)
    AsyncError::Storage(err) => StoredFailure::of(schema, err)
    AsyncError::Driver(err) => StoredFailure::of(schema, err)
    @runtime.RuntimeError::Storage(err) => StoredFailure::of(schema, err)
    @runtime.RuntimeError::Driver(err) => StoredFailure::of(schema, err)
    @storage.StorageError::Driver(err) => StoredFailure::of(schema, err)
    @storage.ExternalBlobReadError::Store(err) => StoredFailure::of(schema, err)
    AsyncError::UnknownComputation(_) => named("UnknownComputation")
    AsyncError::DuplicateComputation(_) => named("DuplicateComputation")
    AsyncError::InvalidConfiguration(_) => named("InvalidConfiguration")
    AsyncError::InvalidCleanupStatus(_) => named("InvalidCleanupStatus")
    AsyncError::MaintenanceFailed(..) => named("MaintenanceFailed")
    @runtime.RuntimeError::ConcurrencyConflict(kind~, ..) =>
      {
        kind: "ConcurrencyConflict",
        code: Code(
          match kind {
            StateCasMismatch => "StateCasMismatch"
            VersionConflict => "VersionConflict"
            FenceLost => "FenceLost"
          },
        ),
      }
    @runtime.RuntimeError::Idempotency(code~, ..) =>
      {
        kind: "Idempotency",
        code: Code(
          match code {
            InFlight => "InFlight"
            Conflict => "Conflict"
            PayloadMismatch => "PayloadMismatch"
            AlreadyDone => "AlreadyDone"
          },
        ),
      }
    @runtime.RuntimeError::BusinessTransactionBoundary(code~, ..) =>
      {
        kind: "BusinessTransactionBoundary",
        code: Code(
          match code {
            Reentrant => "Reentrant"
            SavepointUnsupported => "SavepointUnsupported"
            Aborted => "Aborted"
            TransactionsUnsupported => "TransactionsUnsupported"
          },
        ),
      }
    @runtime.RuntimeError::PostCommitRerun(code~, ..) =>
      {
        kind: "PostCommitRerun",
        code: Code(
          match code {
            InvalidInput => "InvalidInput"
            UnknownRecordName => "UnknownRecordName"
            RecordNotFound => "RecordNotFound"
            UnsupportedMutationType => "UnsupportedMutationType"
            InBusinessTransaction => "InBusinessTransaction"
          },
        ),
      }
    @runtime.RuntimeError::UnknownInteraction(_) => named("UnknownInteraction")
    @runtime.RuntimeError::InvalidPayload(..) => named("InvalidPayload")
    @runtime.RuntimeError::AdmissionDenied(code~, ..) =>
      { kind: "AdmissionDenied", code: StoredCode::made_up(code), }
    @runtime.RuntimeError::ActionRejected(code~, ..) =>
      { kind: "ActionRejected", code: StoredCode::made_up(Some(code)), }
    @runtime.RuntimeError::ActionFailed(..) => named("ActionFailed")
    @runtime.RuntimeError::DerivedFieldWriteForbidden(..) =>
      named("DerivedFieldWriteForbidden")
    @runtime.RuntimeError::CyclicComputationDependency(_) =>
      named("CyclicComputationDependency")
    @runtime.RuntimeError::DuplicateComputation(_) =>
      named("DuplicateComputation")
    @runtime.RuntimeError::ComputationFailed(..) => named("ComputationFailed")
    @runtime.RuntimeError::Unsupported(_) => named("Unsupported")
    @runtime.RuntimeError::KeeperMissing(..) => named("KeeperMissing")
    @runtime.RuntimeError::ManifestMismatch(..) => named("ManifestMismatch")
    @runtime.RuntimeError::UnfinishedMigration(..) =>
      named("UnfinishedMigration")
    @runtime.RuntimeError::UnfinishedWork(..) => named("UnfinishedWork")
    @runtime.RuntimeError::UnclaimedRows(..) => named("UnclaimedRows")
    @runtime.RuntimeError::UnknownHandlerName(..) => named("UnknownHandlerName")
    @runtime.RuntimeError::HandlersMissing(..) => named("HandlersMissing")
    @runtime.RuntimeError::SequenceExhausted(..) => named("SequenceExhausted")
    @runtime.RuntimeError::RetryableWriteConflict(..) =>
      named("RetryableWriteConflict")
    @runtime.RuntimeError::RequireSerializableRetry(..) =>
      named("RequireSerializableRetry")
    @runtime.RuntimeError::TransactionRetryExhausted(..) =>
      named("TransactionRetryExhausted")
    @runtime.RuntimeError::NestedDispatch(..) => named("NestedDispatch")
    @runtime.RuntimeError::InsufficientIsolation(..) =>
      named("InsufficientIsolation")
    @runtime.RuntimeError::AfterCommitFailed(..) => named("AfterCommitFailed")
    @runtime.RuntimeError::RetentionIncomplete(..) =>
      named("RetentionIncomplete")
    @storage.StorageError::UniqueConstraintViolation(violation_code~, ..) =>
      {
        kind: "UniqueConstraintViolation",
        code: declared_violation_code(schema, violation_code),
      }
    @storage.StorageError::NonNullConstraintViolation(violation_code~, ..) =>
      {
        kind: "NonNullConstraintViolation",
        code: declared_violation_code(schema, violation_code),
      }
    @storage.StorageError::CheckConstraintViolation(violation_code~, ..) =>
      {
        kind: "CheckConstraintViolation",
        code: declared_violation_code(schema, violation_code),
      }
    @storage.StorageError::UnknownEntity(_) => named("UnknownEntity")
    @storage.StorageError::UnknownProperty(..) => named("UnknownProperty")
    @storage.StorageError::UnknownRelation(..) => named("UnknownRelation")
    @storage.StorageError::RecordNotFound(..) => named("RecordNotFound")
    @storage.StorageError::OlderInternalState(..) => named("OlderInternalState")
    @storage.StorageError::InvalidRecord(_) => named("InvalidRecord")
    @storage.StorageError::InvalidQuery(_) => named("InvalidQuery")
    @storage.StorageError::Unsupported(_) => named("Unsupported")
    @storage.ExternalBlobReadError::NotFound(..) =>
      named("ExternalBlobNotFound")
    @storage.ExternalBlobReadError::ContentMismatch(..) =>
      named("ExternalBlobContentMismatch")
    @driver.DriverError::QueryFailed(sqlstate~, ..) =>
      { kind: "QueryFailed", code: sqlstate_of(sqlstate), }
    @driver.DriverError::RetryableConflict(sqlstate~, ..) =>
      { kind: "RetryableConflict", code: sqlstate_of(sqlstate), }
    @driver.DriverError::ConnectionFailed(_) => named("ConnectionFailed")
    @driver.DriverError::UniqueViolation(..) => named("UniqueViolation")
    @driver.DriverError::CheckViolation(..) => named("CheckViolation")
    @driver.DriverError::ForeignKeyViolation(..) => named("ForeignKeyViolation")
    @driver.DriverError::NotNullViolation(..) => named("NotNullViolation")
    @driver.DriverError::TransactionCapability(_) =>
      named("TransactionCapability")
    @driver.DriverError::ConnectionBusy(_) => named("ConnectionBusy")
    @driver.DriverError::Closed => named("Closed")
    @driver.DriverError::Unsupported(_) => named("Unsupported")
    // The compiler does not tell of a kind left out above; `stored_failure_wbtest.mbt` does.
    _ => named("ApplicationError")
  }
}

///|
/// `code`, if it is one: an error can be raised by a handler, too, with any text for its sqlstate.
fn sqlstate_of(code : String?) -> StoredCode {
  guard code is Some(code) &&
    code.length() == 5 &&
    code.iter().all(c => c is ('0'..<='9' | 'A'..<='Z')) else {
    return StoredCode::made_up(code)
  }
  Code(code)
}

///|
/// `code`, if a constraint of `schema` declares it.
fn declared_violation_code(schema : @core.Schema, code : String?) -> StoredCode {
  guard code is Some(declared) else { return NoCode }
  for entity in schema.entities {
    if entity.constraints.iter().any(one => one.violation_code == code) ||
      entity.non_null_constraints.iter().any(one => one.violation_code == code) ||
      entity.check_constraints.iter().any(one => one.violation_code == code) {
      return Code(declared)
    }
  }
  for relation in schema.relations {
    if relation.constraints.iter().any(one => one.violation_code == code) ||
      relation.check_constraints.iter().any(one => one.violation_code == code) {
      return Code(declared)
    }
  }
  StoredCode::made_up(code)
}

///|
/// The JSON text of `_Outbox_.last_error` and `_ScheduledTrigger_.last_error`.
fn StoredFailure::of_attempt(
  self : StoredFailure,
  attempts : Int32,
  failed_at_ms : Int64,
  lease_owner : String,
) -> String {
  self.to_json_text(
    beside=Map([
      ("attempt", Json::number(attempts.to_double())),
      ("failed_at_ms", @text.json_of_int(failed_at_ms)),
      ("lease_owner", Json::string(lease_owner)),
    ]),
  )
}

///|
/// The failure as JSON text, with the entries of `beside`.
pub fn StoredFailure::to_json_text(
  self : StoredFailure,
  beside~ : Map[String, Json] = Map([]),
) -> String {
  let told = beside.copy()
  told.set("kind", Json::string(self.kind))
  match self.code {
    NoCode => ()
    Code(code) => told.set("code", Json::string(code))
    NotStored => told.set("code_not_stored", Json::boolean(true))
  }
  @core.canonical_json_stringify(Json::object(told))
}
