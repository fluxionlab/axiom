///|
priv type SqliteDbHandle

///|
priv type SqliteStmtHandle

///|
#borrow(path_utf8)
extern "C" fn c_sqlite_open(path_utf8 : Bytes) -> SqliteDbHandle = "axiom_sqlite_open"

///|
#borrow(h)
extern "C" fn c_sqlite_is_open(h : SqliteDbHandle) -> Int32 = "axiom_sqlite_is_open"

///|
#borrow(h)
extern "C" fn c_sqlite_close(h : SqliteDbHandle) -> Unit = "axiom_sqlite_close"

///|
#borrow(h)
extern "C" fn c_sqlite_last_err_code(h : SqliteDbHandle) -> Int32 = "axiom_sqlite_last_err_code"

///|
#borrow(h)
extern "C" fn c_sqlite_last_err_msg(h : SqliteDbHandle) -> Bytes = "axiom_sqlite_last_err_msg"

///|
#borrow(h, sql_utf8)
extern "C" fn c_sqlite_prepare(
  h : SqliteDbHandle,
  sql_utf8 : Bytes,
) -> SqliteStmtHandle = "axiom_sqlite_prepare"

///|
#borrow(s)
extern "C" fn c_sqlite_stmt_is_valid(s : SqliteStmtHandle) -> Int32 = "axiom_sqlite_stmt_is_valid"

///|
#borrow(s)
extern "C" fn c_sqlite_stmt_finalize(s : SqliteStmtHandle) -> Unit = "axiom_sqlite_stmt_finalize"

///|
#borrow(h, s)
extern "C" fn c_sqlite_bind_null(
  h : SqliteDbHandle,
  s : SqliteStmtHandle,
  idx : Int32,
) -> Int32 = "axiom_sqlite_bind_null"

///|
#borrow(h, s)
extern "C" fn c_sqlite_bind_int64(
  h : SqliteDbHandle,
  s : SqliteStmtHandle,
  idx : Int32,
  val : Int64,
) -> Int32 = "axiom_sqlite_bind_int64"

///|
#borrow(h, s)
extern "C" fn c_sqlite_bind_double(
  h : SqliteDbHandle,
  s : SqliteStmtHandle,
  idx : Int32,
  val : Double,
) -> Int32 = "axiom_sqlite_bind_double"

///|
#borrow(h, s, bytes)
extern "C" fn c_sqlite_bind_text(
  h : SqliteDbHandle,
  s : SqliteStmtHandle,
  idx : Int32,
  bytes : Bytes,
) -> Int32 = "axiom_sqlite_bind_text"

///|
#borrow(h, s, bytes)
extern "C" fn c_sqlite_bind_blob(
  h : SqliteDbHandle,
  s : SqliteStmtHandle,
  idx : Int32,
  bytes : Bytes,
) -> Int32 = "axiom_sqlite_bind_blob"

///|
#borrow(h, s)
extern "C" fn c_sqlite_step(h : SqliteDbHandle, s : SqliteStmtHandle) -> Int32 = "axiom_sqlite_step"

///|
#borrow(s)
extern "C" fn c_sqlite_column_count(s : SqliteStmtHandle) -> Int32 = "axiom_sqlite_column_count"

///|
#borrow(s)
extern "C" fn c_sqlite_column_name(s : SqliteStmtHandle, col : Int32) -> Bytes = "axiom_sqlite_column_name"

///|
#borrow(s)
extern "C" fn c_sqlite_column_type(s : SqliteStmtHandle, col : Int32) -> Int32 = "axiom_sqlite_column_type"

///|
#borrow(s)
extern "C" fn c_sqlite_column_int64(s : SqliteStmtHandle, col : Int32) -> Int64 = "axiom_sqlite_column_int64"

///|
#borrow(s)
extern "C" fn c_sqlite_column_double(
  s : SqliteStmtHandle,
  col : Int32,
) -> Double = "axiom_sqlite_column_double"

///|
#borrow(s)
extern "C" fn c_sqlite_column_text(s : SqliteStmtHandle, col : Int32) -> Bytes = "axiom_sqlite_column_text"

///|
#borrow(s)
extern "C" fn c_sqlite_column_blob(s : SqliteStmtHandle, col : Int32) -> Bytes = "axiom_sqlite_column_blob"

///|
#borrow(h)
extern "C" fn c_sqlite_changes(h : SqliteDbHandle) -> Int64 = "axiom_sqlite_changes"

///|
#borrow(h)
extern "C" fn c_sqlite_last_insert_rowid(h : SqliteDbHandle) -> Int64 = "axiom_sqlite_last_insert_rowid"

///|
/// Native SQLite database driver backed by macOS system `-lsqlite3`.
pub struct SqliteDriver {
  priv handle : SqliteDbHandle
  priv mut closed : Bool
  priv mut in_tx : Bool
  priv mut tx_seq : Int64
  priv turn : SqliteTurn
  priv advisory_scope : String
  priv active_advisory_locks : Map[Int64, Int64]
}

///|
priv struct SqliteTxConn {
  driver : SqliteDriver
  tx_id : Int64
}

///|
priv struct SqliteAdvisoryLock {
  driver : SqliteDriver
  lock_id : Int64
  key : Int64
  mut released : Bool
}

///|
/// Opens an in-memory SQLite database.
pub fn SqliteDriver::open_memory() -> SqliteDriver raise DriverError {
  SqliteDriver::open(":memory:")
}

///|
/// Opens a SQLite database at `path` (or `":memory:"`).
///
/// The driver has one connection. A statement or a transaction begun on the driver while another
/// transaction is open waits for that one to end, first come, first served. After five seconds it
/// is given up with `ConnectionBusy`, and has not been run. A callback that is given a transaction
/// has to run its statements on that: one run on the driver would wait for its own transaction.
pub fn SqliteDriver::open(path : String) -> SqliteDriver raise DriverError {
  let h = c_sqlite_open(@utf8.encode(path))
  if c_sqlite_is_open(h) == 0 {
    let msg = @utf8.decode_lossy(c_sqlite_last_err_msg(h)[:])
    raise DriverError::ConnectionFailed(msg)
  }
  {
    handle: h,
    closed: false,
    in_tx: false,
    tx_seq: 0L,
    turn: SqliteTurn::new(),
    advisory_scope: sqlite_advisory_scope_for_path(path),
    active_advisory_locks: Map([]),
  }
}

///|
pub fn SqliteDriver::active_advisory_lock_count(self : SqliteDriver) -> Int32 {
  self.active_advisory_locks.length()
}

///|
fn SqliteDriver::ensure_open(self : SqliteDriver) -> Unit raise DriverError {
  if self.closed || c_sqlite_is_open(self.handle) == 0 {
    raise DriverError::Closed
  }
}

///|
fn SqliteDriver::raise_last_error(
  self : SqliteDriver,
) -> Unit raise DriverError {
  let code = c_sqlite_last_err_code(self.handle)
  let msg = @utf8.decode_lossy(c_sqlite_last_err_msg(self.handle)[:])
  raise classify_sqlite_error(code, msg)
}

///|
fn SqliteDriver::bind_params(
  self : SqliteDriver,
  stmt : SqliteStmtHandle,
  params : Array[SqlValue],
) -> Unit raise DriverError {
  for i = 0; i < params.length(); i = i + 1 {
    let idx = i + 1
    let rc = match params[i] {
      SqlValue::Null => c_sqlite_bind_null(self.handle, stmt, idx)
      SqlValue::Int(v) => c_sqlite_bind_int64(self.handle, stmt, idx, v)
      SqlValue::Float(v) => c_sqlite_bind_double(self.handle, stmt, idx, v)
      SqlValue::Decimal(_) => {
        c_sqlite_stmt_finalize(stmt)
        raise DriverError::Unsupported(
          "SQLite driver does not bind native Decimal parameters; encode Decimal values as scaled 64-bit Int64",
        )
      }
      SqlValue::Text(s) =>
        c_sqlite_bind_text(self.handle, stmt, idx, @utf8.encode(s))
      SqlValue::Bool(b) =>
        c_sqlite_bind_int64(self.handle, stmt, idx, if b { 1L } else { 0L })
      SqlValue::Bytes(b) => c_sqlite_bind_blob(self.handle, stmt, idx, b)
    }
    if rc != 0 {
      c_sqlite_stmt_finalize(stmt)
      self.raise_last_error()
    }
  }
}

///|
fn SqliteDriver::run_query(
  self : SqliteDriver,
  sql : String,
  params : Array[SqlValue],
) -> Array[SqlRow] raise DriverError {
  self.ensure_open()
  let stmt = c_sqlite_prepare(self.handle, @utf8.encode(sql))
  if c_sqlite_stmt_is_valid(stmt) == 0 {
    c_sqlite_stmt_finalize(stmt)
    self.raise_last_error()
  }
  self.bind_params(stmt, params)
  let col_count = c_sqlite_column_count(stmt)
  let columns : Array[String] = []
  for c = 0; c < col_count; c = c + 1 {
    columns.push(@utf8.decode_lossy(c_sqlite_column_name(stmt, c)[:]))
  }
  let rows : Array[SqlRow] = []
  while true {
    let step_rc = c_sqlite_step(self.handle, stmt)
    if step_rc == 1 {
      let values : Array[SqlValue] = []
      for c = 0; c < col_count; c = c + 1 {
        let col_type = c_sqlite_column_type(stmt, c)
        let val = match col_type {
          1 => SqlValue::Int(c_sqlite_column_int64(stmt, c))
          2 => SqlValue::Float(c_sqlite_column_double(stmt, c))
          3 =>
            SqlValue::Text(@utf8.decode_lossy(c_sqlite_column_text(stmt, c)[:]))
          4 => SqlValue::Bytes(c_sqlite_column_blob(stmt, c))
          _ => SqlValue::Null
        }
        values.push(val)
      }
      rows.push(SqlRow::new(columns.copy(), values))
    } else if step_rc == 0 {
      break
    } else {
      c_sqlite_stmt_finalize(stmt)
      self.raise_last_error()
    }
  }
  c_sqlite_stmt_finalize(stmt)
  rows
}

///|
fn SqliteDriver::run_execute(
  self : SqliteDriver,
  sql : String,
  params : Array[SqlValue],
) -> ExecResult raise DriverError {
  self.ensure_open()
  let stmt = c_sqlite_prepare(self.handle, @utf8.encode(sql))
  if c_sqlite_stmt_is_valid(stmt) == 0 {
    c_sqlite_stmt_finalize(stmt)
    self.raise_last_error()
  }
  self.bind_params(stmt, params)
  while true {
    let step_rc = c_sqlite_step(self.handle, stmt)
    if step_rc == 1 {
      continue
    } else if step_rc == 0 {
      break
    } else {
      c_sqlite_stmt_finalize(stmt)
      self.raise_last_error()
    }
  }
  c_sqlite_stmt_finalize(stmt)
  ExecResult::new(
    rows_affected=c_sqlite_changes(self.handle),
    last_insert_rowid=Some(c_sqlite_last_insert_rowid(self.handle)),
  )
}

///|
/// Gives the turn of the transaction back, once.
fn SqliteDriver::end_transaction(self : SqliteDriver) -> Unit {
  if self.in_tx {
    self.in_tx = false
    self.turn.leave()
  }
}

///|
fn SqliteTxConn::ensure_active(self : SqliteTxConn) -> Unit raise DriverError {
  if !self.driver.in_tx || self.driver.tx_seq != self.tx_id {
    raise DriverError::TransactionCapability("transaction is no longer active")
  }
}

///|
impl TransactionConn for SqliteTxConn with fn tx_id(self) {
  self.tx_id
}

///|
impl TransactionConn for SqliteTxConn with fn dialect(_self) {
  Dialect::Sqlite
}

///|
impl TransactionConn for SqliteTxConn with fn query(self, sql, params) {
  self.ensure_active()
  self.driver.run_query(sql, params)
}

///|
impl TransactionConn for SqliteTxConn with fn execute(self, sql, params) {
  self.ensure_active()
  self.driver.run_execute(sql, params)
}

///|
impl TransactionConn for SqliteTxConn with fn savepoint(self, name) {
  self.ensure_active()
  if !is_valid_savepoint_name(name) {
    raise DriverError::QueryFailed(
      sqlstate=None,
      message="invalid savepoint identifier: " + name,
    )
  }
  let _ = self.driver.run_execute(
    "SAVEPOINT " + Dialect::Sqlite.quote_identifier(name),
    [],
  )
}

///|
impl TransactionConn for SqliteTxConn with fn release_savepoint(self, name) {
  self.ensure_active()
  if !is_valid_savepoint_name(name) {
    raise DriverError::QueryFailed(
      sqlstate=None,
      message="invalid savepoint identifier: " + name,
    )
  }
  let _ = self.driver.run_execute(
    "RELEASE SAVEPOINT " + Dialect::Sqlite.quote_identifier(name),
    [],
  )
}

///|
impl TransactionConn for SqliteTxConn with fn rollback_to_savepoint(self, name) {
  self.ensure_active()
  if !is_valid_savepoint_name(name) {
    raise DriverError::QueryFailed(
      sqlstate=None,
      message="invalid savepoint identifier: " + name,
    )
  }
  let _ = self.driver.run_execute(
    "ROLLBACK TO SAVEPOINT " + Dialect::Sqlite.quote_identifier(name),
    [],
  )
}

///|
pub impl DatabaseDriver for SqliteDriver with fn dialect(_self) {
  Dialect::Sqlite
}

///|
pub impl DatabaseDriver for SqliteDriver with fn capabilities(_self) {
  DriverCapability::sqlite()
}

///|
pub impl DatabaseDriver for SqliteDriver with fn query(self, sql, params) {
  self.ensure_open()
  self.turn.enter()
  defer self.turn.leave()
  self.run_query(sql, params)
}

///|
pub impl DatabaseDriver for SqliteDriver with fn execute(self, sql, params) {
  self.ensure_open()
  self.turn.enter()
  defer self.turn.leave()
  self.run_execute(sql, params)
}

///|
pub impl DatabaseDriver for SqliteDriver with fn begin_transaction(
  self,
  isolation,
) {
  self.ensure_open()
  DriverCapability::sqlite().check_isolation(isolation)
  self.turn.enter()
  errdefer self.turn.leave()
  let _ = self.run_execute("BEGIN IMMEDIATE", [])
  let tid = next_global_tx_id()
  self.tx_seq = tid
  self.in_tx = true
  SqliteTxConn::{ driver: self, tx_id: tid, }
}

///|
pub impl DatabaseDriver for SqliteDriver with fn commit(self, tx) {
  self.ensure_open()
  if !self.in_tx || tx.tx_id() != self.tx_seq {
    raise DriverError::TransactionCapability(
      "transaction does not belong to this SQLite driver or is no longer active",
    )
  }
  let _ = self.run_execute("COMMIT", [])
  self.end_transaction()
}

///|
pub impl DatabaseDriver for SqliteDriver with fn rollback(self, tx) {
  self.ensure_open()
  if !self.in_tx || tx.tx_id() != self.tx_seq {
    raise DriverError::TransactionCapability(
      "transaction does not belong to this SQLite driver or is no longer active",
    )
  }
  defer self.end_transaction()
  let _ = self.run_execute("ROLLBACK", [])
}

///|
impl AdvisoryLockHandle for SqliteAdvisoryLock with fn lock_key(self) {
  self.key
}

///|
impl AdvisoryLockHandle for SqliteAdvisoryLock with fn is_held(self) {
  !self.released &&
  !self.driver.closed &&
  self.driver.active_advisory_locks.contains(self.lock_id) &&
  sqlite_advisory_is_held(self.driver.advisory_scope, self.key, self.lock_id)
}

///|
impl AdvisoryLockHandle for SqliteAdvisoryLock with fn release(self) {
  if !self.released {
    self.released = true
    self.driver.active_advisory_locks.remove(self.lock_id)
    sqlite_advisory_release(self.driver.advisory_scope, self.key, self.lock_id)
  }
}

///|
pub impl DatabaseDriver for SqliteDriver with fn try_acquire_advisory_lock(
  self,
  key,
) {
  self.ensure_open()
  let lock_id = next_global_tx_id()
  if sqlite_advisory_try_acquire(self.advisory_scope, key, lock_id) {
    self.active_advisory_locks.set(lock_id, key)
    Some(SqliteAdvisoryLock::{ driver: self, lock_id, key, released: false, })
  } else {
    None
  }
}

///|
pub impl DatabaseDriver for SqliteDriver with fn close(self) {
  if !self.closed {
    self.closed = true
    // Whoever waits for the transaction finds the driver closed.
    self.end_transaction()
    for lock_id, lock_key in self.active_advisory_locks {
      sqlite_advisory_release(self.advisory_scope, lock_key, lock_id)
    }
    self.active_advisory_locks.clear()
    c_sqlite_close(self.handle)
  }
}

///|
extern "C" fn c_current_time_ms() -> Int64 = "axiom_current_time_ms"

///|
/// Returns the current wall-clock time in Unix Epoch milliseconds.
pub fn current_time_ms() -> Int64 {
  c_current_time_ms()
}
