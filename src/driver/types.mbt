///|
/// Parameterized SQL scalar/binary value exchanged with database drivers.
#derive(Eq, Debug)
pub(all) enum SqlValue {
  Null
  Int(Int64)
  Float(Double)
  Decimal(@core.DecimalValue)
  Text(String)
  Bool(Bool)
  Bytes(Bytes)
}

///|
pub fn SqlValue::is_null(self : SqlValue) -> Bool {
  match self {
    SqlValue::Null => true
    _ => false
  }
}

///|
pub fn SqlValue::as_int(self : SqlValue) -> Int64? {
  match self {
    SqlValue::Int(v) => Some(v)
    SqlValue::Bool(b) => Some(if b { 1L } else { 0L })
    _ => None
  }
}

///|
pub fn SqlValue::as_float(self : SqlValue) -> Double? {
  match self {
    SqlValue::Float(v) => Some(v)
    SqlValue::Int(v) => Some(v.to_double())
    _ => None
  }
}

///|
pub fn SqlValue::as_decimal(self : SqlValue) -> @core.DecimalValue? {
  match self {
    SqlValue::Decimal(d) => Some(d)
    _ => None
  }
}

///|
/// Constructs a `SqlValue::Decimal` from an arbitrary-precision unscaled integer
/// and a non-negative `scale` without exposing `@core.DecimalValue` to callers.
pub fn SqlValue::decimal_from_unscaled(
  unscaled : @bigint.BigInt,
  scale~ : Int32,
) -> SqlValue {
  if scale < 0 {
    abort("decimal scale must be non-negative: " + scale.to_string())
  }
  SqlValue::Decimal(@core.DecimalValue::{ unscaled, scale, })
}

///|
/// Extracts `(unscaled, scale)` from `SqlValue::Decimal` without exposing `@core.DecimalValue`.
pub fn SqlValue::as_decimal_unscaled(
  self : SqlValue,
) -> (@bigint.BigInt, Int32)? {
  match self {
    SqlValue::Decimal(d) => Some((d.unscaled, d.scale))
    _ => None
  }
}

///|
pub fn SqlValue::as_text(self : SqlValue) -> String? {
  match self {
    SqlValue::Text(s) => Some(s)
    _ => None
  }
}

///|
pub fn SqlValue::as_bool(self : SqlValue) -> Bool? {
  match self {
    SqlValue::Bool(b) => Some(b)
    SqlValue::Int(0L) => Some(false)
    SqlValue::Int(1L) => Some(true)
    _ => None
  }
}

///|
pub fn SqlValue::as_bytes(self : SqlValue) -> Bytes? {
  match self {
    SqlValue::Bytes(b) => Some(b)
    _ => None
  }
}

///|
/// A single row returned from a SQL query with ordered column names and values.
#derive(Eq, Debug)
pub(all) struct SqlRow {
  columns : Array[String]
  values : Array[SqlValue]
}

///|
pub fn SqlRow::new(columns : Array[String], values : Array[SqlValue]) -> SqlRow {
  { columns, values, }
}

///|
pub fn SqlRow::len(self : SqlRow) -> Int32 {
  self.values.length()
}

///|
pub fn SqlRow::get_at(self : SqlRow, index : Int32) -> SqlValue? {
  if index < 0 || index >= self.values.length() {
    None
  } else {
    Some(self.values[index])
  }
}

///|
pub fn SqlRow::get(self : SqlRow, column : String) -> SqlValue? {
  for i = 0; i < self.columns.length(); i = i + 1 {
    if self.columns[i] == column && i < self.values.length() {
      return Some(self.values[i])
    }
  }
  None
}

///|
/// Result metadata returned by DML / DDL execution statements.
#derive(Eq, Debug)
pub(all) struct ExecResult {
  rows_affected : Int64
  last_insert_rowid : Int64?
}

///|
pub fn ExecResult::new(
  rows_affected~ : Int64,
  last_insert_rowid~ : Int64? = None,
) -> ExecResult {
  { rows_affected, last_insert_rowid, }
}

///|
/// Supported SQL database dialects.
#derive(Eq, Debug)
pub(all) enum Dialect {
  Sqlite
  Postgres
}

///|
/// Quotes a SQL identifier safely according to the dialect (escaping embedded double quotes).
pub fn Dialect::quote_identifier(self : Dialect, name : String) -> String {
  let _ = self
  let escaped = name.replace_all(old="\"", new="\"\"")
  "\"" + escaped + "\""
}

///|
/// Returns the 1-based positional parameter placeholder for the dialect (`?` for SQLite, `$n` for Postgres).
pub fn Dialect::placeholder(self : Dialect, index : Int32) -> String {
  match self {
    Dialect::Sqlite => "?"
    Dialect::Postgres => "$" + index.to_string()
  }
}

///|
/// Feature capabilities advertised by a concrete database driver.
#derive(Eq, Debug)
pub(all) struct DriverCapability {
  supports_transactions : Bool
  supports_savepoints : Bool
  supports_serializable : Bool
  supports_returning : Bool
  supports_concurrent_connections : Bool
  supports_on_conflict_do_nothing : Bool
  supports_for_update : Bool
  supports_for_update_skip_locked : Bool
  supports_for_share : Bool
  supports_advisory_locks : Bool
  max_decimal_precision : Int32?
}

///|
pub fn DriverCapability::sqlite() -> DriverCapability {
  {
    supports_transactions: true,
    supports_savepoints: true,
    supports_serializable: true,
    supports_returning: true,
    supports_concurrent_connections: false,
    supports_on_conflict_do_nothing: true,
    supports_for_update: false,
    supports_for_update_skip_locked: false,
    supports_for_share: false,
    supports_advisory_locks: false,
    max_decimal_precision: Some(18),
  }
}

///|
pub fn DriverCapability::postgres() -> DriverCapability {
  {
    supports_transactions: true,
    supports_savepoints: true,
    supports_serializable: true,
    supports_returning: true,
    supports_concurrent_connections: true,
    supports_on_conflict_do_nothing: true,
    supports_for_update: true,
    supports_for_update_skip_locked: true,
    supports_for_share: true,
    supports_advisory_locks: true,
    max_decimal_precision: None,
  }
}

///|
/// Validates that the driver supports transactions and the requested isolation level.
pub fn DriverCapability::check_isolation(
  self : DriverCapability,
  isolation : IsolationLevel,
) -> Unit raise DriverError {
  if !self.supports_transactions {
    raise DriverError::TransactionCapability(
      "driver does not support transactions",
    )
  }
  match isolation {
    IsolationLevel::Serializable =>
      if !self.supports_serializable {
        raise DriverError::TransactionCapability(
          "driver does not support SERIALIZABLE transaction isolation",
        )
      }
    IsolationLevel::ReadCommitted => ()
  }
}

///|
/// Validates that the driver supports SQL savepoints.
pub fn DriverCapability::check_savepoints(
  self : DriverCapability,
) -> Unit raise DriverError {
  if !self.supports_savepoints {
    raise DriverError::TransactionCapability(
      "driver does not support savepoints",
    )
  }
}

///|
/// Validates that the driver supports `SELECT ... FOR UPDATE` row locking.
pub fn DriverCapability::check_for_update(
  self : DriverCapability,
) -> Unit raise DriverError {
  if !self.supports_for_update {
    raise DriverError::TransactionCapability(
      "driver does not support FOR UPDATE row locking",
    )
  }
}

///|
/// Validates that the driver supports `SELECT ... FOR UPDATE SKIP LOCKED`.
pub fn DriverCapability::check_for_update_skip_locked(
  self : DriverCapability,
) -> Unit raise DriverError {
  if !self.supports_for_update_skip_locked {
    raise DriverError::TransactionCapability(
      "driver does not support FOR UPDATE SKIP LOCKED row locking",
    )
  }
}

///|
/// Validates that the driver supports `SELECT ... FOR SHARE` row locking.
pub fn DriverCapability::check_for_share(
  self : DriverCapability,
) -> Unit raise DriverError {
  if !self.supports_for_share {
    raise DriverError::TransactionCapability(
      "driver does not support FOR SHARE row locking",
    )
  }
}

///|
/// Validates that the driver supports native session-level advisory locks.
pub fn DriverCapability::check_advisory_locks(
  self : DriverCapability,
) -> Unit raise DriverError {
  if !self.supports_advisory_locks {
    raise DriverError::Unsupported(
      "driver does not support native session-level advisory locks",
    )
  }
}

///|
/// Validates that the driver supports fixed-point `Decimal` columns at `precision`.
pub fn DriverCapability::check_decimal_precision(
  self : DriverCapability,
  precision : Int32,
) -> Unit raise DriverError {
  match self.max_decimal_precision {
    Some(max_p) =>
      if precision > max_p {
        raise DriverError::Unsupported(
          "driver supports Decimal precision up to " +
          max_p.to_string() +
          ", got " +
          precision.to_string(),
        )
      }
    None => ()
  }
}

///|
/// Transaction isolation levels supported by Axiom drivers.
#derive(Eq, Debug)
pub(all) enum IsolationLevel {
  ReadCommitted
  Serializable
}

///|
/// Structured error categories emitted by database drivers.
#derive(Eq, Debug)
pub(all) suberror DriverError {
  ConnectionFailed(String)
  QueryFailed(sqlstate~ : String?, message~ : String)
  UniqueViolation(constraint~ : String?, message~ : String)
  CheckViolation(constraint~ : String?, message~ : String)
  ForeignKeyViolation(message~ : String)
  NotNullViolation(column~ : String?, message~ : String)
  RetryableConflict(sqlstate~ : String?, message~ : String)
  TransactionCapability(String)
  /// The statement was not run: another transaction kept the connection for longer than a
  /// statement waits. Nothing is wrong with the statement. The framework does not try again; the
  /// application may, a little later, and does the dispatch or the transaction again as a whole
  /// where the statement was a part of one.
  ConnectionBusy(String)
  Closed
  Unsupported(String)
}

///|
/// Coarse-grained operational classification of a `DriverError` for retry loops,
/// indeterminate-commit recovery, and native SQL constraint mapping.
#derive(Eq, Debug)
pub(all) enum DriverFailureKind {
  ConnectionLost
  IndeterminateCommit
  ConstraintRefused(sqlstate~ : String?, constraint~ : String?)
  RetryableConflict
  Other
}

///|
/// Returns whether the underlying database connection was lost, either locally
/// (`ConnectionFailed`) or via a PostgreSQL fatal connection SQLSTATE (`08*`,
/// `57P01`, `57P02`, `57P03`).
pub fn DriverError::lost_connection(self : DriverError) -> Bool {
  match self {
    ConnectionFailed(_) => true
    QueryFailed(sqlstate~, ..) => is_connection_fatal_sqlstate(sqlstate)
    _ => false
  }
}

///|
fn first_non_empty(primary : String?, fallback : String?) -> String? {
  match normalize_non_empty(primary) {
    Some(s) => Some(s)
    None => normalize_non_empty(fallback)
  }
}

///|
/// Classifies a `DriverError` into an operational `DriverFailureKind`.
/// Pass `during_commit=true` when the error occurred during `COMMIT` so lost
/// connections are distinguished as `IndeterminateCommit`, and pass
/// `constraint_hint=tx.last_constraint_name()` to preserve PostgreSQL
/// `PG_DIAG_CONSTRAINT_NAME` diagnostics (including deferred `23503` FK errors).
pub fn DriverError::classify(
  self : DriverError,
  during_commit~ : Bool = false,
  constraint_hint~ : String? = None,
) -> DriverFailureKind {
  if self.lost_connection() {
    if during_commit {
      return DriverFailureKind::IndeterminateCommit
    } else {
      return DriverFailureKind::ConnectionLost
    }
  }
  match self {
    UniqueViolation(constraint~, ..) =>
      DriverFailureKind::ConstraintRefused(
        sqlstate=Some("23505"),
        constraint=first_non_empty(constraint, constraint_hint),
      )
    CheckViolation(constraint~, ..) =>
      DriverFailureKind::ConstraintRefused(
        sqlstate=Some("23514"),
        constraint=first_non_empty(constraint, constraint_hint),
      )
    ForeignKeyViolation(..) =>
      DriverFailureKind::ConstraintRefused(
        sqlstate=Some("23503"),
        constraint=normalize_non_empty(constraint_hint),
      )
    NotNullViolation(..) =>
      DriverFailureKind::ConstraintRefused(
        sqlstate=Some("23502"),
        constraint=normalize_non_empty(constraint_hint),
      )
    RetryableConflict(..) => DriverFailureKind::RetryableConflict
    QueryFailed(sqlstate~, ..) =>
      match normalize_non_empty(sqlstate) {
        Some("40001") | Some("40P01") => DriverFailureKind::RetryableConflict
        Some("23505") | Some("23514") | Some("23503") | Some("23502") as code =>
          DriverFailureKind::ConstraintRefused(
            sqlstate=code,
            constraint=normalize_non_empty(constraint_hint),
          )
        _ => DriverFailureKind::Other
      }
    _ => DriverFailureKind::Other
  }
}

///|
/// The error for a name that `is_valid_savepoint_name` does not take.
fn invalid_savepoint_name(name : String) -> DriverError {
  DriverError::QueryFailed(
    sqlstate=None,
    message="invalid savepoint identifier: " + @text.without_half_pairs(name),
  )
}

///|
fn is_valid_savepoint_name(name : String) -> Bool {
  if name.length() == 0 {
    return false
  }
  let chars = name.to_array()
  let first = chars[0]
  let first_ok = (first >= 'a' && first <= 'z') ||
    (first >= 'A' && first <= 'Z') ||
    first == '_'
  if !first_ok {
    return false
  }
  for i = 1; i < chars.length(); i = i + 1 {
    let c = chars[i]
    let ok = (c >= 'a' && c <= 'z') ||
      (c >= 'A' && c <= 'Z') ||
      (c >= '0' && c <= '9') ||
      c == '_'
    if !ok {
      return false
    }
  }
  true
}

///|
fn extract_after_prefix(msg : String, prefix : String) -> String? {
  if msg.has_prefix(prefix) {
    let rest = msg[prefix.length():].trim().to_owned()
    if rest.length() > 0 {
      Some(rest)
    } else {
      None
    }
  } else {
    None
  }
}

///|
/// Shared SQLite extended error code + message classifier used identically by native and js backends.
fn classify_sqlite_error(ext_code : Int32, message : String) -> DriverError {
  if ext_code == 2067 ||
    ext_code == 1555 ||
    message.contains("UNIQUE constraint failed") ||
    message.contains("PRIMARY KEY constraint failed") {
    let constraint = match
      extract_after_prefix(message, "UNIQUE constraint failed:") {
      Some(c) => Some(c)
      None =>
        if message.contains("PRIMARY KEY constraint failed") {
          Some("PRIMARY KEY")
        } else {
          None
        }
    }
    DriverError::UniqueViolation(constraint~, message~)
  } else if ext_code == 275 || message.contains("CHECK constraint failed") {
    let constraint = extract_after_prefix(message, "CHECK constraint failed:")
    DriverError::CheckViolation(constraint~, message~)
  } else if ext_code == 787 || message.contains("FOREIGN KEY constraint failed") {
    DriverError::ForeignKeyViolation(message~)
  } else if ext_code == 1299 || message.contains("NOT NULL constraint failed") {
    let column = extract_after_prefix(message, "NOT NULL constraint failed:")
    DriverError::NotNullViolation(column~, message~)
  } else if ext_code == 5 ||
    ext_code == 6 ||
    (ext_code & 0xff) == 5 ||
    (ext_code & 0xff) == 6 ||
    message.contains("database is locked") ||
    message.contains("database table is locked") {
    DriverError::RetryableConflict(sqlstate=Some("SQLITE_BUSY"), message~)
  } else {
    let code_str = if ext_code != 0 {
      Some("SQLITE_" + ext_code.to_string())
    } else {
      None
    }
    DriverError::QueryFailed(sqlstate=code_str, message~)
  }
}

///|
/// Process-scoped advisory lock registry backing `SqliteDriver::try_acquire_advisory_lock`.
/// Keys are partitioned by database scope (`"memory:<id>"` per in-memory connection,
/// `"file:<path>"` for file-backed databases) and store only integer lock IDs (zero Perceus cycles).
priv struct SqliteAdvisoryRegistry {
  mut next_instance_id : Int64
  locks_by_scope : Map[String, Map[Int64, Int64]]
}

///|
let sqlite_advisory_registry : SqliteAdvisoryRegistry = {
  next_instance_id: 0L,
  locks_by_scope: Map([]),
}

///|
fn sqlite_advisory_scope_for_path(path : String) -> String {
  if path == ":memory:" || path.length() == 0 {
    sqlite_advisory_registry.next_instance_id = sqlite_advisory_registry.next_instance_id +
      1L
    "memory:" + sqlite_advisory_registry.next_instance_id.to_string()
  } else {
    "file:" + path
  }
}

///|
fn sqlite_advisory_try_acquire(
  scope : String,
  lock_key : Int64,
  lock_id : Int64,
) -> Bool {
  let scope_map = match sqlite_advisory_registry.locks_by_scope.get(scope) {
    Some(m) => m
    None => {
      let m : Map[Int64, Int64] = Map([])
      sqlite_advisory_registry.locks_by_scope.set(scope, m)
      m
    }
  }
  if scope_map.contains(lock_key) {
    false
  } else {
    scope_map.set(lock_key, lock_id)
    true
  }
}

///|
fn sqlite_advisory_release(
  scope : String,
  lock_key : Int64,
  lock_id : Int64,
) -> Unit {
  match sqlite_advisory_registry.locks_by_scope.get(scope) {
    Some(scope_map) => {
      match scope_map.get(lock_key) {
        Some(owner_id) => if owner_id == lock_id { scope_map.remove(lock_key) }
        None => ()
      }
      if scope_map.is_empty() {
        sqlite_advisory_registry.locks_by_scope.remove(scope)
      }
    }
    None => ()
  }
}

///|
fn sqlite_advisory_is_held(
  scope : String,
  lock_key : Int64,
  lock_id : Int64,
) -> Bool {
  match sqlite_advisory_registry.locks_by_scope.get(scope) {
    Some(scope_map) =>
      match scope_map.get(lock_key) {
        Some(owner_id) => owner_id == lock_id
        None => false
      }
    None => false
  }
}
