///|
/// Parameterized SQL scalar/binary value exchanged with database drivers.
#derive(Eq, Debug)
pub(all) enum SqlValue {
  Null
  Int(Int64)
  Float(Double)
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
  ForeignKeyViolation(message~ : String)
  NotNullViolation(column~ : String?, message~ : String)
  RetryableConflict(sqlstate~ : String?, message~ : String)
  TransactionCapability(String)
  Closed
  Unsupported(String)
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
