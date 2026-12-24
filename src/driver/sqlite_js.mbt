///|
#external
priv type JsSqliteHandle

///|
#external
priv type JsParamArray

///|
#external
priv type JsQueryResult

///|
#external
priv type JsExecResult

///|
extern "js" fn js_sqlite_open(path : String) -> JsSqliteHandle =
  #| (path) => {
  #|   const { DatabaseSync } = require("node:sqlite");
  #|   try {
  #|     const db = new DatabaseSync(path);
  #|     db.exec("PRAGMA foreign_keys = ON;");
  #|     db.exec("PRAGMA case_sensitive_like = ON;");
  #|     db.exec("PRAGMA busy_timeout = 5000;");
  #|     return { db, closed: false, errCode: 0, errMsg: "" };
  #|   } catch (e) {
  #|     return {
  #|       db: null,
  #|       closed: true,
  #|       errCode: typeof e?.errcode === "number" ? e.errcode : 1,
  #|       errMsg: String(e?.message || e),
  #|     };
  #|   }
  #| }

///|
extern "js" fn js_sqlite_is_open(h : JsSqliteHandle) -> Bool =
  #| (h) => Boolean(h && h.db && !h.closed)

///|
extern "js" fn js_sqlite_last_err_code(h : JsSqliteHandle) -> Int32 =
  #| (h) => (h && typeof h.errCode === "number" ? (h.errCode | 0) : 0)

///|
extern "js" fn js_sqlite_last_err_msg(h : JsSqliteHandle) -> String =
  #| (h) => (h && typeof h.errMsg === "string" ? h.errMsg : "")

///|
extern "js" fn js_sqlite_close(h : JsSqliteHandle) -> Unit =
  #| (h) => {
  #|   if (h && h.db && !h.closed) {
  #|     try { h.db.close(); } catch (_) {}
  #|     h.db = null;
  #|     h.closed = true;
  #|   }
  #| }

///|
extern "js" fn js_params_new() -> JsParamArray =
  #| () => []

///|
extern "js" fn js_params_push_null(arr : JsParamArray) -> Unit =
  #| (arr) => { arr.push(null); }

///|
extern "js" fn js_params_push_int64_parts(
  arr : JsParamArray,
  hi : Int32,
  lo : Int32,
) -> Unit =
  #| (arr, hi, lo) => {
  #|   const v = (BigInt(hi) << 32n) | BigInt(lo >>> 0);
  #|   arr.push(v);
  #| }

///|
extern "js" fn js_params_push_float(arr : JsParamArray, v : Double) -> Unit =
  #| (arr, v) => { arr.push(v); }

///|
extern "js" fn js_params_push_text(arr : JsParamArray, s : String) -> Unit =
  #| (arr, s) => { arr.push(s); }

///|
extern "js" fn js_params_push_bytes(arr : JsParamArray, b : Bytes) -> Unit =
  #| (arr, b) => { arr.push(b); }

///|
extern "js" fn js_sqlite_query(
  h : JsSqliteHandle,
  sql : String,
  params : JsParamArray,
) -> JsQueryResult =
  #| (h, sql, params) => {
  #|   h.errCode = 0;
  #|   h.errMsg = "";
  #|   try {
  #|     const stmt = h.db.prepare(sql);
  #|     stmt.setReadBigInts(true);
  #|     stmt.setReturnArrays(true);
  #|     const cols = stmt.columns().map((c) => c.name);
  #|     const rows = stmt.all(...params);
  #|     return { ok: true, cols, rows };
  #|   } catch (e) {
  #|     h.errCode = typeof e?.errcode === "number" ? e.errcode : 1;
  #|     h.errMsg = String(e?.message || e);
  #|     return { ok: false, cols: [], rows: [] };
  #|   }
  #| }

///|
extern "js" fn js_qres_ok(r : JsQueryResult) -> Bool =
  #| (r) => Boolean(r.ok)

///|
extern "js" fn js_qres_col_count(r : JsQueryResult) -> Int32 =
  #| (r) => r.cols.length | 0

///|
extern "js" fn js_qres_col_name(r : JsQueryResult, idx : Int32) -> String =
  #| (r, idx) => r.cols[idx] || ""

///|
extern "js" fn js_qres_row_count(r : JsQueryResult) -> Int32 =
  #| (r) => r.rows.length | 0

///|
/// Cell tag: 0=Null, 1=Int(BigInt), 2=Float(Number), 3=Text(String), 4=Bytes(Uint8Array)
extern "js" fn js_qres_cell_tag(
  r : JsQueryResult,
  row : Int32,
  col : Int32,
) -> Int32 =
  #| (r, row, col) => {
  #|   const v = r.rows[row][col];
  #|   if (v === null || v === undefined) return 0;
  #|   if (typeof v === "bigint") return 1;
  #|   if (typeof v === "number") return 2;
  #|   if (typeof v === "string") return 3;
  #|   if (v instanceof Uint8Array) return 4;
  #|   return 3;
  #| }

///|
extern "js" fn js_qres_cell_int_hi(
  r : JsQueryResult,
  row : Int32,
  col : Int32,
) -> Int32 =
  #| (r, row, col) => {
  #|   const v = BigInt(r.rows[row][col]);
  #|   return Number((v >> 32n) & 0xffffffffn) | 0;
  #| }

///|
extern "js" fn js_qres_cell_int_lo(
  r : JsQueryResult,
  row : Int32,
  col : Int32,
) -> Int32 =
  #| (r, row, col) => {
  #|   const v = BigInt(r.rows[row][col]);
  #|   return Number(v & 0xffffffffn) | 0;
  #| }

///|
extern "js" fn js_qres_cell_float(
  r : JsQueryResult,
  row : Int32,
  col : Int32,
) -> Double =
  #| (r, row, col) => Number(r.rows[row][col])

///|
extern "js" fn js_qres_cell_text(
  r : JsQueryResult,
  row : Int32,
  col : Int32,
) -> String =
  #| (r, row, col) => String(r.rows[row][col])

///|
extern "js" fn js_qres_cell_bytes(
  r : JsQueryResult,
  row : Int32,
  col : Int32,
) -> Bytes =
  #| (r, row, col) => {
  #|   const v = r.rows[row][col];
  #|   return v instanceof Uint8Array ? new Uint8Array(v) : new Uint8Array(0);
  #| }

///|
extern "js" fn js_sqlite_execute(
  h : JsSqliteHandle,
  sql : String,
  params : JsParamArray,
) -> JsExecResult =
  #| (h, sql, params) => {
  #|   h.errCode = 0;
  #|   h.errMsg = "";
  #|   try {
  #|     const stmt = h.db.prepare(sql);
  #|     stmt.setReadBigInts(true);
  #|     const info = stmt.run(...params);
  #|     const changes = BigInt(info?.changes ?? 0);
  #|     const rowid = BigInt(info?.lastInsertRowid ?? 0);
  #|     return {
  #|       ok: true,
  #|       changesHi: Number((changes >> 32n) & 0xffffffffn) | 0,
  #|       changesLo: Number(changes & 0xffffffffn) | 0,
  #|       rowidHi: Number((rowid >> 32n) & 0xffffffffn) | 0,
  #|       rowidLo: Number(rowid & 0xffffffffn) | 0,
  #|     };
  #|   } catch (e) {
  #|     h.errCode = typeof e?.errcode === "number" ? e.errcode : 1;
  #|     h.errMsg = String(e?.message || e);
  #|     return { ok: false, changesHi: 0, changesLo: 0, rowidHi: 0, rowidLo: 0 };
  #|   }
  #| }

///|
extern "js" fn js_eres_ok(r : JsExecResult) -> Bool =
  #| (r) => Boolean(r.ok)

///|
extern "js" fn js_eres_changes_hi(r : JsExecResult) -> Int32 =
  #| (r) => r.changesHi | 0

///|
extern "js" fn js_eres_changes_lo(r : JsExecResult) -> Int32 =
  #| (r) => r.changesLo | 0

///|
extern "js" fn js_eres_rowid_hi(r : JsExecResult) -> Int32 =
  #| (r) => r.rowidHi | 0

///|
extern "js" fn js_eres_rowid_lo(r : JsExecResult) -> Int32 =
  #| (r) => r.rowidLo | 0

///|
fn i64_from_parts(hi : Int32, lo : Int32) -> Int64 {
  (hi.to_int64() << 32) | (lo.to_int64() & 0xffffffffL)
}

///|
fn encode_params_js(params : Array[SqlValue]) -> JsParamArray raise DriverError {
  let arr = js_params_new()
  for p in params {
    match p {
      SqlValue::Null => js_params_push_null(arr)
      SqlValue::Int(v) => {
        let hi = (v >> 32).to_int()
        let lo = v.to_int()
        js_params_push_int64_parts(arr, hi, lo)
      }
      SqlValue::Float(v) => js_params_push_float(arr, v)
      SqlValue::Decimal(_) =>
        raise DriverError::Unsupported(
          "SQLite driver does not bind native Decimal parameters; encode Decimal values as scaled 64-bit Int64",
        )
      SqlValue::Text(s) => js_params_push_text(arr, s)
      SqlValue::Bool(b) =>
        js_params_push_int64_parts(arr, 0, if b { 1 } else { 0 })
      SqlValue::Bytes(b) => js_params_push_bytes(arr, b)
    }
  }
  arr
}

///|
/// Node 26 `node:sqlite` database driver.
pub struct SqliteDriver {
  priv handle : JsSqliteHandle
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
  let h = js_sqlite_open(path)
  if !js_sqlite_is_open(h) {
    raise DriverError::ConnectionFailed(js_sqlite_last_err_msg(h))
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
  if self.closed || !js_sqlite_is_open(self.handle) {
    raise DriverError::Closed
  }
}

///|
fn SqliteDriver::raise_last_error(
  self : SqliteDriver,
) -> Unit raise DriverError {
  let code = js_sqlite_last_err_code(self.handle)
  let msg = js_sqlite_last_err_msg(self.handle)
  raise classify_sqlite_error(code, msg)
}

///|
fn SqliteDriver::run_query(
  self : SqliteDriver,
  sql : String,
  params : Array[SqlValue],
) -> Array[SqlRow] raise DriverError {
  self.ensure_open()
  let res = js_sqlite_query(self.handle, sql, encode_params_js(params))
  if !js_qres_ok(res) {
    self.raise_last_error()
  }
  let col_count = js_qres_col_count(res)
  let columns : Array[String] = []
  for c = 0; c < col_count; c = c + 1 {
    columns.push(js_qres_col_name(res, c))
  }
  let row_count = js_qres_row_count(res)
  let rows : Array[SqlRow] = []
  for r = 0; r < row_count; r = r + 1 {
    let values : Array[SqlValue] = []
    for c = 0; c < col_count; c = c + 1 {
      let tag = js_qres_cell_tag(res, r, c)
      let val = match tag {
        1 =>
          SqlValue::Int(
            i64_from_parts(
              js_qres_cell_int_hi(res, r, c),
              js_qres_cell_int_lo(res, r, c),
            ),
          )
        2 => SqlValue::Float(js_qres_cell_float(res, r, c))
        3 => SqlValue::Text(js_qres_cell_text(res, r, c))
        4 => SqlValue::Bytes(js_qres_cell_bytes(res, r, c))
        _ => SqlValue::Null
      }
      values.push(val)
    }
    rows.push(SqlRow::new(columns.copy(), values))
  }
  rows
}

///|
fn SqliteDriver::run_execute(
  self : SqliteDriver,
  sql : String,
  params : Array[SqlValue],
) -> ExecResult raise DriverError {
  self.ensure_open()
  let res = js_sqlite_execute(self.handle, sql, encode_params_js(params))
  if !js_eres_ok(res) {
    self.raise_last_error()
  }
  let rows_affected = i64_from_parts(
    js_eres_changes_hi(res),
    js_eres_changes_lo(res),
  )
  let rowid = i64_from_parts(js_eres_rowid_hi(res), js_eres_rowid_lo(res))
  ExecResult::new(rows_affected~, last_insert_rowid=Some(rowid))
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
    js_sqlite_close(self.handle)
  }
}

///|
extern "js" fn js_current_time_ms() -> Double =
  #| () => Date.now()

///|
/// Returns the current wall-clock time in Unix Epoch milliseconds.
pub fn current_time_ms() -> Int64 {
  js_current_time_ms().to_int64()
}
