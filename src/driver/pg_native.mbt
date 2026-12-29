///|
priv type PgConnHandle

///|
priv type PgParamsHandle

///|
priv type PgResHandle

///|
extern "C" fn c_pg_next_tx_id() -> Int64 = "axiom_pg_next_tx_id"

///|
extern "C" fn c_pg_next_db_seq() -> Int64 = "axiom_pg_next_db_seq"

///|
extern "C" fn c_pg_getpid() -> Int64 = "axiom_pg_getpid"

///|
#borrow(name_utf8)
extern "C" fn c_pg_getenv(name_utf8 : Bytes) -> Bytes = "axiom_pg_getenv"

///|
extern "C" fn c_pg_realpath_cwd() -> Bytes = "axiom_pg_realpath_cwd"

///|
#borrow(url_utf8)
extern "C" fn c_pg_connect_start(url_utf8 : Bytes) -> PgConnHandle = "axiom_pg_connect_start"

///|
#borrow(c)
extern "C" fn c_pg_has_conn(c : PgConnHandle) -> Int32 = "axiom_pg_has_conn"

///|
#borrow(c)
extern "C" fn c_pg_take_notify_read_fd(c : PgConnHandle) -> @types.Fd = "axiom_pg_take_notify_read_fd"

///|
#borrow(fd)
extern "C" fn c_pg_fd_is_valid(fd : @types.Fd) -> Int32 = "axiom_pg_fd_is_valid"

///|
#borrow(c)
extern "C" fn c_pg_arm_wait(c : PgConnHandle, events : Int32) -> Int32 = "axiom_pg_arm_wait"

///|
#borrow(c)
extern "C" fn c_pg_disarm_wait(c : PgConnHandle) -> Unit = "axiom_pg_disarm_wait"

///|
#borrow(c)
extern "C" fn c_pg_connect_poll(c : PgConnHandle) -> Int32 = "axiom_pg_connect_poll"

///|
#borrow(c)
extern "C" fn c_pg_is_ok(c : PgConnHandle) -> Int32 = "axiom_pg_is_ok"

///|
#borrow(c)
extern "C" fn c_pg_tx_status(c : PgConnHandle) -> Int32 = "axiom_pg_tx_status"

///|
#borrow(c)
extern "C" fn c_pg_finish(c : PgConnHandle) -> Unit = "axiom_pg_finish"

///|
#borrow(c)
extern "C" fn c_pg_finish_sync(c : PgConnHandle) -> Unit = "axiom_pg_finish_sync"

///|
#borrow(c)
extern "C" fn c_pg_conn_err_msg(c : PgConnHandle) -> Bytes = "axiom_pg_conn_err_msg"

///|
extern "C" fn c_pg_params_new(cap : Int32) -> PgParamsHandle = "axiom_pg_params_new"

///|
#borrow(p)
extern "C" fn c_pg_params_push_null(p : PgParamsHandle) -> Unit = "axiom_pg_params_push_null"

///|
#borrow(p, utf8)
extern "C" fn c_pg_params_push_text(p : PgParamsHandle, utf8 : Bytes) -> Unit = "axiom_pg_params_push_text"

///|
#borrow(c, sql_utf8, p)
extern "C" fn c_pg_send_query(
  c : PgConnHandle,
  sql_utf8 : Bytes,
  p : PgParamsHandle,
) -> Int32 = "axiom_pg_send_query"

///|
#borrow(c)
extern "C" fn c_pg_poll_flush(c : PgConnHandle) -> Int32 = "axiom_pg_poll_flush"

///|
#borrow(c)
extern "C" fn c_pg_poll_read(c : PgConnHandle) -> Int32 = "axiom_pg_poll_read"

///|
#borrow(c)
extern "C" fn c_pg_consume_result(c : PgConnHandle) -> PgResHandle = "axiom_pg_consume_result"

///|
#borrow(r)
extern "C" fn c_pg_res_status(r : PgResHandle) -> Int32 = "axiom_pg_res_status"

///|
#borrow(r)
extern "C" fn c_pg_res_sqlstate(r : PgResHandle) -> Bytes = "axiom_pg_res_sqlstate"

///|
#borrow(r)
extern "C" fn c_pg_res_constraint(r : PgResHandle) -> Bytes = "axiom_pg_res_constraint"

///|
#borrow(r)
extern "C" fn c_pg_res_column(r : PgResHandle) -> Bytes = "axiom_pg_res_column"

///|
#borrow(r)
extern "C" fn c_pg_res_err_msg(r : PgResHandle) -> Bytes = "axiom_pg_res_err_msg"

///|
#borrow(r)
extern "C" fn c_pg_res_cmd_status(r : PgResHandle) -> Bytes = "axiom_pg_res_cmd_status"

///|
#borrow(r)
extern "C" fn c_pg_res_cmd_tuples(r : PgResHandle) -> Int64 = "axiom_pg_res_cmd_tuples"

///|
#borrow(r)
extern "C" fn c_pg_res_nrows(r : PgResHandle) -> Int32 = "axiom_pg_res_nrows"

///|
#borrow(r)
extern "C" fn c_pg_res_ncols(r : PgResHandle) -> Int32 = "axiom_pg_res_ncols"

///|
#borrow(r)
extern "C" fn c_pg_res_col_name(r : PgResHandle, col : Int32) -> Bytes = "axiom_pg_res_col_name"

///|
#borrow(r)
extern "C" fn c_pg_res_col_oid(r : PgResHandle, col : Int32) -> Int32 = "axiom_pg_res_col_oid"

///|
#borrow(r)
extern "C" fn c_pg_res_is_null(
  r : PgResHandle,
  row : Int32,
  col : Int32,
) -> Int32 = "axiom_pg_res_is_null"

///|
#borrow(r)
extern "C" fn c_pg_res_val_text(
  r : PgResHandle,
  row : Int32,
  col : Int32,
) -> Bytes = "axiom_pg_res_val_text"

///|
#borrow(r)
extern "C" fn c_pg_res_val_int64(
  r : PgResHandle,
  row : Int32,
  col : Int32,
) -> Int64 = "axiom_pg_res_val_int64"

///|
#borrow(r)
extern "C" fn c_pg_res_val_double(
  r : PgResHandle,
  row : Int32,
  col : Int32,
) -> Double = "axiom_pg_res_val_double"

///|
#borrow(r)
extern "C" fn c_pg_res_val_bool(
  r : PgResHandle,
  row : Int32,
  col : Int32,
) -> Int32 = "axiom_pg_res_val_bool"

///|
#borrow(r)
extern "C" fn c_pg_res_val_bytea(
  r : PgResHandle,
  row : Int32,
  col : Int32,
) -> Bytes = "axiom_pg_res_val_bytea"

///|
#borrow(r)
extern "C" fn c_pg_res_clear(r : PgResHandle) -> Unit = "axiom_pg_res_clear"

///|
fn next_global_tx_id() -> Int64 {
  c_pg_next_tx_id()
}

///|
fn pg_next_db_seq() -> Int64 {
  c_pg_next_db_seq()
}

///|
fn pg_getpid() -> Int64 {
  c_pg_getpid()
}

///|
fn pg_getenv(name : String) -> String {
  @utf8.decode_lossy(c_pg_getenv(@utf8.encode(name))[:])
}

///|
fn pg_realpath_cwd() -> String {
  @utf8.decode_lossy(c_pg_realpath_cwd()[:])
}

///|
const PG_WAIT_READ : Int32 = 1

///|
const PG_WAIT_WRITE : Int32 = 2

///|
const PG_WAIT_READ_WRITE : Int32 = 3

///|
priv struct PgConnSlot {
  handle : PgConnHandle
  notify_fd : @raw_fd.RawFd
  notify_buf : FixedArray[Byte]
  mut broken : Bool
  /// The first error of the transaction that is open that no savepoint took back
  mut failure : DriverError?
  mut tx_constraint_sink : Ref[String?]?
  mut closed : Bool
  mut waiting : Bool
  mut notify_closed : Bool
}

///|
fn PgConnSlot::close_notify(self : PgConnSlot) -> Unit {
  if !self.notify_closed {
    self.notify_closed = true
    self.notify_fd.close()
  }
}

///|
fn destroy_pg_slot(slot : PgConnSlot, sync_shutdown : Bool) -> Unit {
  slot.broken = true
  slot.closed = true
  if sync_shutdown {
    c_pg_finish_sync(slot.handle)
  } else {
    c_pg_finish(slot.handle)
  }
  if !slot.waiting {
    slot.close_notify()
  }
}

///|
async fn wait_pg_event(
  slot : PgConnSlot,
  events : Int32,
) -> Unit raise DriverError {
  if slot.closed {
    raise DriverError::Closed
  }
  let armed = c_pg_arm_wait(slot.handle, events)
  if armed == 0 {
    return
  }
  if armed < 0 {
    slot.broken = true
    let msg = @utf8.decode_lossy(c_pg_conn_err_msg(slot.handle)[:])
    let detail = if msg.length() > 0 {
      msg
    } else {
      "failed to arm PostgreSQL socket event watcher"
    }
    raise DriverError::ConnectionFailed(detail)
  }
  slot.waiting = true
  defer {
    c_pg_disarm_wait(slot.handle)
    slot.waiting = false
    if slot.closed {
      slot.close_notify()
    }
  }
  let _ = slot.notify_fd.read_into_once(slot.notify_buf.mut_view()) catch {
    err => {
      if slot.closed {
        raise DriverError::Closed
      }
      slot.broken = true
      raise DriverError::ConnectionFailed(
        "PostgreSQL event notification pipe read failed: " + err.to_string(),
      )
    }
  }
}

///|
/// Native PostgreSQL async database driver backed by dynamically loaded `libpq`.
pub struct PostgresDriver {
  priv url : String
  priv db_name : String
  priv max_conns : Int32
  priv hnsw_ef_search : Int32?
  priv mut closed : Bool
  priv mut total_conns : Int32
  priv mut in_flight_conns : Int32
  priv pool_cond : @cond_var.Cond
  priv idle_conns : Array[PgConnSlot]
  priv active_txs : Map[Int64, PgConnSlot]
  priv active_advisory_locks : Map[Int64, PgConnSlot]
}

///|
priv struct PostgresTxConn {
  driver : PostgresDriver
  tx_id : Int64
  isolation : IsolationLevel
  last_constraint : Ref[String?]
}

///|
priv struct PostgresAdvisoryLock {
  driver : PostgresDriver
  lock_id : Int64
  key : Int64
  mut released : Bool
}

///|
async fn connect_pg_nonblocking(
  url : String,
  hnsw_ef_search : Int32?,
) -> PgConnSlot raise DriverError {
  connect_pg_nonblocking_with_fd_ctor(url, hnsw_ef_search, async fn(raw_fd) {
    @raw_fd.RawFd(raw_fd)
  })
}

///|
async fn connect_pg_nonblocking_with_fd_ctor(
  url : String,
  hnsw_ef_search : Int32?,
  wrap_fd : async (@types.Fd) -> @raw_fd.RawFd,
) -> PgConnSlot raise DriverError {
  let conn = c_pg_connect_start(@utf8.encode(url))
  errdefer c_pg_finish(conn)
  if c_pg_has_conn(conn) == 0 {
    let msg = @utf8.decode_lossy(c_pg_conn_err_msg(conn)[:])
    let detail = if msg.length() > 0 {
      msg
    } else {
      "failed to connect to PostgreSQL"
    }
    raise DriverError::ConnectionFailed(detail)
  }
  // Atomically transfer ownership of `c->notify_read_fd` to `wrap_fd`
  // (`@raw_fd.RawFd`) inside `@async.protect_from_cancel`:
  // 1. Clearing `c->notify_read_fd = -1` before calling `wrap_fd` ensures
  //    that when `IoHandle::from_fd` fails and closes `fd` via its internal
  //    `errdefer`, our outer `errdefer c_pg_finish(conn)` never double-closes
  //    the same fd number.
  // 2. Shielding both `take` and `wrap_fd` from external cancellation closes
  //    the window where `@raw_fd.RawFd`'s async `kind_of_fd` could cancel
  //    after `take` cleared `c->notify_read_fd` and before `IoHandle::from_fd`
  //    installed its `errdefer close(fd)`.
  let notify_fd = @async.protect_from_cancel(async fn() {
    let notify_raw_fd = c_pg_take_notify_read_fd(conn)
    if c_pg_fd_is_valid(notify_raw_fd) == 0 {
      raise DriverError::ConnectionFailed(
        "failed to allocate PostgreSQL notification pipe",
      )
    }
    wrap_fd(notify_raw_fd) catch {
      err =>
        raise DriverError::ConnectionFailed(
          "failed to register PostgreSQL notification fd: " + err.to_string(),
        )
    }
  }) catch {
    DriverError::ConnectionFailed(msg) =>
      raise DriverError::ConnectionFailed(msg)
    other =>
      raise DriverError::ConnectionFailed(
        "failed to register PostgreSQL notification fd: " + other.to_string(),
      )
  }
  let slot : PgConnSlot = {
    handle: conn,
    notify_fd,
    notify_buf: FixedArray::make(64, b'\x00'),
    broken: false,
    failure: None,
    tx_constraint_sink: None,
    closed: false,
    waiting: false,
    notify_closed: false,
  }
  errdefer destroy_pg_slot(slot, false)
  while true {
    let st = c_pg_connect_poll(slot.handle)
    if st == 0 {
      let stmts = ["SET jit = off"]
      if hnsw_ef_search is Some(ef) {
        stmts.push("SET hnsw.ef_search = " + ef.to_string())
      }
      for stmt in stmts {
        let set_res = run_pg_raw_native(slot, stmt, []) catch {
          err => raise DriverError::ConnectionFailed(driver_error_summary(err))
        }
        c_pg_res_clear(set_res)
      }
      return slot
    }
    if st < 0 {
      let msg = @utf8.decode_lossy(c_pg_conn_err_msg(slot.handle)[:])
      let detail = if msg.length() > 0 {
        msg
      } else {
        "failed to connect to PostgreSQL"
      }
      raise DriverError::ConnectionFailed(detail)
    }
    let wait_events = if st == 1 { PG_WAIT_READ } else { PG_WAIT_WRITE }
    wait_pg_event(slot, wait_events)
  }
  slot
}

///|
fn encode_pg_params_native(params : Array[SqlValue]) -> PgParamsHandle {
  let p = c_pg_params_new(params.length())
  for v in params {
    match v {
      SqlValue::Null => c_pg_params_push_null(p)
      SqlValue::Int(i) => c_pg_params_push_text(p, @utf8.encode(i.to_string()))
      SqlValue::Float(f) =>
        c_pg_params_push_text(p, @utf8.encode(f.to_string()))
      SqlValue::Decimal(d) =>
        c_pg_params_push_text(p, @utf8.encode(d.to_string()))
      SqlValue::Text(s) => c_pg_params_push_text(p, @utf8.encode(s))
      SqlValue::Bool(b) =>
        c_pg_params_push_text(p, @utf8.encode(if b { "true" } else { "false" }))
      SqlValue::Bytes(bs) =>
        c_pg_params_push_text(p, @utf8.encode(encode_bytes_pg_hex(bs)))
    }
  }
  p
}

///|
async fn run_pg_raw_native(
  slot : PgConnSlot,
  sql : String,
  params : Array[SqlValue],
) -> PgResHandle raise DriverError {
  if slot.tx_constraint_sink is Some(sink) {
    sink.val = None
  }
  if slot.broken || c_pg_is_ok(slot.handle) == 0 {
    slot.broken = true
    raise DriverError::ConnectionFailed("PostgreSQL connection is broken")
  }
  refuse_too_many_pg_params(params)
  refuse_unheld_text(Postgres, sql, params)
  let encoded = encode_pg_params_native(params)
  if c_pg_send_query(slot.handle, @utf8.encode(sql), encoded) == 0 {
    let msg = @utf8.decode_lossy(c_pg_conn_err_msg(slot.handle)[:])
    if c_pg_is_ok(slot.handle) == 0 {
      slot.broken = true
      raise DriverError::ConnectionFailed(msg)
    }
    raise DriverError::QueryFailed(sqlstate=None, message=msg)
  }
  let mut wire_busy = true
  errdefer (if wire_busy { slot.broken = true })
  while true {
    let f = c_pg_poll_flush(slot.handle)
    if f == 0 {
      break
    }
    if f < 0 {
      slot.broken = true
      let msg = @utf8.decode_lossy(c_pg_conn_err_msg(slot.handle)[:])
      raise DriverError::ConnectionFailed(msg)
    }
    wait_pg_event(slot, PG_WAIT_READ_WRITE)
  }
  while true {
    let r = c_pg_poll_read(slot.handle)
    if r == 0 {
      break
    }
    if r < 0 {
      slot.broken = true
      let msg = @utf8.decode_lossy(c_pg_conn_err_msg(slot.handle)[:])
      raise DriverError::ConnectionFailed(msg)
    }
    wait_pg_event(slot, PG_WAIT_READ)
  }
  let res = c_pg_consume_result(slot.handle)
  wire_busy = false
  if c_pg_res_status(res) == 1 {
    return res
  }
  let sqlstate_str = @utf8.decode_lossy(c_pg_res_sqlstate(res)[:])
  let constraint_str = @utf8.decode_lossy(c_pg_res_constraint(res)[:])
  let column_str = @utf8.decode_lossy(c_pg_res_column(res)[:])
  let msg = @utf8.decode_lossy(c_pg_res_err_msg(res)[:])
  c_pg_res_clear(res)
  let sqlstate_opt = if sqlstate_str.length() > 0 {
    Some(sqlstate_str)
  } else {
    None
  }
  let constraint_opt = if constraint_str.length() > 0 {
    Some(constraint_str)
  } else {
    None
  }
  let column_opt = if column_str.length() > 0 { Some(column_str) } else { None }
  if slot.tx_constraint_sink is Some(sink) {
    sink.val = constraint_opt
  }
  let mut err = classify_postgres_error(
    sqlstate_opt, constraint_opt, column_opt, msg,
  )
  if c_pg_is_ok(slot.handle) == 0 || is_connection_fatal_sqlstate(sqlstate_opt) {
    slot.broken = true
    err = lost_with_connection(err)
  }
  if slot.failure is None {
    slot.failure = Some(err)
  }
  raise err
}

///|
fn decode_pg_rows_native(res : PgResHandle) -> Array[SqlRow] {
  let ncols = c_pg_res_ncols(res)
  let nrows = c_pg_res_nrows(res)
  let columns : Array[String] = []
  let oids : Array[Int32] = []
  for c = 0; c < ncols; c = c + 1 {
    columns.push(@utf8.decode_lossy(c_pg_res_col_name(res, c)[:]))
    oids.push(c_pg_res_col_oid(res, c))
  }
  let rows : Array[SqlRow] = []
  for r = 0; r < nrows; r = r + 1 {
    let values : Array[SqlValue] = []
    for c = 0; c < ncols; c = c + 1 {
      if c_pg_res_is_null(res, r, c) != 0 {
        values.push(SqlValue::Null)
      } else {
        let oid = oids[c]
        let val = match oid {
          16 => SqlValue::Bool(c_pg_res_val_bool(res, r, c) != 0)
          17 => SqlValue::Bytes(c_pg_res_val_bytea(res, r, c))
          20 | 21 | 23 | 26 => SqlValue::Int(c_pg_res_val_int64(res, r, c))
          700 | 701 => SqlValue::Float(c_pg_res_val_double(res, r, c))
          1700 =>
            decode_pg_numeric_text(
              @utf8.decode_lossy(c_pg_res_val_text(res, r, c)[:]),
            )
          _ =>
            SqlValue::Text(@utf8.decode_lossy(c_pg_res_val_text(res, r, c)[:]))
        }
        values.push(val)
      }
    }
    rows.push(SqlRow::new(columns.copy(), values))
  }
  c_pg_res_clear(res)
  rows
}

///|
/// Opens a pooled PostgreSQL driver connected to `url` and verifies initial connectivity.
pub async fn PostgresDriver::open(
  url : String,
  max_connections~ : Int32 = 8,
  hnsw_ef_search~ : Int32? = None,
) -> PostgresDriver raise DriverError {
  if max_connections <= 0 {
    raise DriverError::ConnectionFailed("max_connections must be >= 1")
  }
  let validated_ef = validate_hnsw_ef_search(hnsw_ef_search)
  refuse_unheld_address(Postgres, url)
  let initial_slot = connect_pg_nonblocking(url, validated_ef)
  let mut keep_initial = false
  errdefer (if !keep_initial { destroy_pg_slot(initial_slot, false) })
  let res = run_pg_raw_native(initial_slot, "SELECT 1", []) catch {
    err => raise DriverError::ConnectionFailed(driver_error_summary(err))
  }
  c_pg_res_clear(res)
  keep_initial = true
  {
    url,
    db_name: extract_pg_url_database(url),
    max_conns: max_connections,
    hnsw_ef_search: validated_ef,
    closed: false,
    total_conns: 1,
    in_flight_conns: 0,
    pool_cond: @cond_var.Cond(),
    idle_conns: [initial_slot],
    active_txs: {},
    active_advisory_locks: Map([]),
  }
}

///|
pub fn PostgresDriver::hnsw_ef_search(self : PostgresDriver) -> Int32? {
  self.hnsw_ef_search
}

///|
pub fn PostgresDriver::url(self : PostgresDriver) -> String {
  self.url
}

///|
pub fn PostgresDriver::database_name(self : PostgresDriver) -> String {
  self.db_name
}

///|
pub fn PostgresDriver::max_connections(self : PostgresDriver) -> Int32 {
  self.max_conns
}

///|
pub fn PostgresDriver::active_tx_count(self : PostgresDriver) -> Int32 {
  self.active_txs.length()
}

///|
pub fn PostgresDriver::active_advisory_lock_count(
  self : PostgresDriver,
) -> Int32 {
  self.active_advisory_locks.length()
}

///|
pub fn PostgresDriver::in_flight_count(self : PostgresDriver) -> Int32 {
  self.in_flight_conns
}

///|
fn PostgresDriver::ensure_open(self : PostgresDriver) -> Unit raise DriverError {
  if self.closed {
    raise DriverError::Closed
  }
}

///|
async fn PostgresDriver::acquire_conn(
  self : PostgresDriver,
) -> PgConnSlot raise DriverError {
  while true {
    self.ensure_open()
    match self.idle_conns.pop() {
      Some(slot) =>
        if !slot.broken &&
          c_pg_is_ok(slot.handle) == 1 &&
          c_pg_tx_status(slot.handle) == 0 {
          self.in_flight_conns = self.in_flight_conns + 1
          return slot
        } else {
          destroy_pg_slot(slot, false)
          if self.total_conns > 0 {
            self.total_conns = self.total_conns - 1
          }
          self.pool_cond.signal()
          continue
        }
      None => ()
    }
    if self.total_conns < self.max_conns {
      self.total_conns = self.total_conns + 1
      self.in_flight_conns = self.in_flight_conns + 1
      errdefer {
        if self.total_conns > 0 {
          self.total_conns = self.total_conns - 1
        }
        if self.in_flight_conns > 0 {
          self.in_flight_conns = self.in_flight_conns - 1
        }
        self.pool_cond.signal()
      }
      let slot = connect_pg_nonblocking(self.url, self.hnsw_ef_search)
      if self.closed {
        destroy_pg_slot(slot, false)
        raise DriverError::Closed
      }
      return slot
    }
    self.pool_cond.wait()
  }
  raise DriverError::Closed
}

///|
fn PostgresDriver::release_conn(
  self : PostgresDriver,
  slot : PgConnSlot,
  force_destroy : Bool,
) -> Unit {
  slot.tx_constraint_sink = None
  if self.in_flight_conns > 0 {
    self.in_flight_conns = self.in_flight_conns - 1
  }
  let unhealthy = force_destroy ||
    self.closed ||
    slot.broken ||
    c_pg_is_ok(slot.handle) == 0 ||
    c_pg_tx_status(slot.handle) != 0
  if unhealthy {
    destroy_pg_slot(slot, false)
    if self.total_conns > 0 {
      self.total_conns = self.total_conns - 1
    }
  } else {
    self.idle_conns.push(slot)
  }
  self.pool_cond.signal()
}

///|
fn PostgresTxConn::require_slot(
  self : PostgresTxConn,
) -> PgConnSlot raise DriverError {
  self.driver.ensure_open()
  match self.driver.active_txs.get(self.tx_id) {
    Some(slot) => slot
    None =>
      raise DriverError::TransactionCapability(
        "transaction is no longer active",
      )
  }
}

///|
impl TransactionConn for PostgresTxConn with fn tx_id(self) {
  self.tx_id
}

///|
impl TransactionConn for PostgresTxConn with fn isolation(self) {
  self.isolation
}

///|
impl TransactionConn for PostgresTxConn with fn dialect(_self) {
  Dialect::Postgres
}

///|
impl TransactionConn for PostgresTxConn with fn query(self, sql, params) {
  let slot = self.require_slot()
  let res = run_pg_raw_native(slot, sql, params)
  decode_pg_rows_native(res)
}

///|
impl TransactionConn for PostgresTxConn with fn execute(self, sql, params) {
  let slot = self.require_slot()
  let res = run_pg_raw_native(slot, sql, params)
  let rows_affected = c_pg_res_cmd_tuples(res)
  c_pg_res_clear(res)
  ExecResult::new(rows_affected~, last_insert_rowid=None)
}

///|
impl TransactionConn for PostgresTxConn with fn savepoint(self, name) {
  let slot = self.require_slot()
  if !is_valid_savepoint_name(name) {
    raise invalid_savepoint_name(name)
  }
  let res = run_pg_raw_native(
    slot,
    "SAVEPOINT " + Dialect::Postgres.quote_identifier(name),
    [],
  )
  c_pg_res_clear(res)
}

///|
impl TransactionConn for PostgresTxConn with fn release_savepoint(self, name) {
  let slot = self.require_slot()
  if !is_valid_savepoint_name(name) {
    raise invalid_savepoint_name(name)
  }
  let res = run_pg_raw_native(
    slot,
    "RELEASE SAVEPOINT " + Dialect::Postgres.quote_identifier(name),
    [],
  )
  c_pg_res_clear(res)
}

///|
impl TransactionConn for PostgresTxConn with fn rollback_to_savepoint(
  self,
  name,
) {
  let slot = self.require_slot()
  if !is_valid_savepoint_name(name) {
    raise invalid_savepoint_name(name)
  }
  let res = run_pg_raw_native(
    slot,
    "ROLLBACK TO SAVEPOINT " + Dialect::Postgres.quote_identifier(name),
    [],
  )
  c_pg_res_clear(res)
  slot.failure = None
  if slot.tx_constraint_sink is Some(sink) {
    sink.val = None
  }
}

///|
impl TransactionConn for PostgresTxConn with fn last_constraint_name(self) {
  self.last_constraint.val
}

///|
pub impl DatabaseDriver for PostgresDriver with fn dialect(_self) {
  Dialect::Postgres
}

///|
pub impl DatabaseDriver for PostgresDriver with fn capabilities(_self) {
  DriverCapability::postgres()
}

///|
pub impl DatabaseDriver for PostgresDriver with fn query(self, sql, params) {
  let slot = self.acquire_conn()
  errdefer self.release_conn(slot, false)
  let res = run_pg_raw_native(slot, sql, params)
  let rows = decode_pg_rows_native(res)
  self.release_conn(slot, false)
  rows
}

///|
pub impl DatabaseDriver for PostgresDriver with fn execute(self, sql, params) {
  let slot = self.acquire_conn()
  errdefer self.release_conn(slot, false)
  let res = run_pg_raw_native(slot, sql, params)
  let rows_affected = c_pg_res_cmd_tuples(res)
  c_pg_res_clear(res)
  self.release_conn(slot, false)
  ExecResult::new(rows_affected~, last_insert_rowid=None)
}

///|
pub impl DatabaseDriver for PostgresDriver with fn begin_transaction(
  self,
  isolation,
) {
  self.ensure_open()
  DriverCapability::postgres().check_isolation(isolation)
  let slot = self.acquire_conn()
  errdefer self.release_conn(slot, true)
  let res = run_pg_raw_native(slot, isolation_begin_sql(isolation), [])
  c_pg_res_clear(res)
  slot.failure = None
  let constraint_sink : Ref[String?] = Ref(None)
  slot.tx_constraint_sink = Some(constraint_sink)
  let tid = next_global_tx_id()
  self.active_txs.set(tid, slot)
  PostgresTxConn::{
    driver: self,
    tx_id: tid,
    isolation,
    last_constraint: constraint_sink,
  }
}

///|
pub impl DatabaseDriver for PostgresDriver with fn commit(self, tx) {
  self.ensure_open()
  let tid = tx.tx_id()
  let slot = match self.active_txs.get(tid) {
    Some(s) => s
    None =>
      raise DriverError::TransactionCapability(
        "transaction does not belong to this PostgreSQL driver or is no longer active",
      )
  }
  self.active_txs.remove(tid)
  let answer = {
    errdefer self.release_conn(slot, true)
    let res = run_pg_raw_native(slot, "COMMIT", [])
    let answer = @utf8.decode_lossy(c_pg_res_cmd_status(res)[:])
    c_pg_res_clear(res)
    answer
  }
  // Whatever the answer, the transaction is over and the connection is good
  self.release_conn(slot, false)
  check_commit_answer(answer, slot.failure)
}

///|
pub impl DatabaseDriver for PostgresDriver with fn rollback(self, tx) {
  self.ensure_open()
  let tid = tx.tx_id()
  let slot = match self.active_txs.get(tid) {
    Some(s) => s
    None =>
      raise DriverError::TransactionCapability(
        "transaction does not belong to this PostgreSQL driver or is no longer active",
      )
  }
  self.active_txs.remove(tid)
  errdefer self.release_conn(slot, true)
  if !slot.broken && c_pg_is_ok(slot.handle) == 1 {
    let res = run_pg_raw_native(slot, "ROLLBACK", [])
    c_pg_res_clear(res)
    self.release_conn(slot, false)
  } else {
    self.release_conn(slot, true)
  }
}

///|
impl AdvisoryLockHandle for PostgresAdvisoryLock with fn lock_key(self) {
  self.key
}

///|
impl AdvisoryLockHandle for PostgresAdvisoryLock with fn is_held(self) {
  !self.released &&
  !self.driver.closed &&
  self.driver.active_advisory_locks.contains(self.lock_id)
}

///|
impl AdvisoryLockHandle for PostgresAdvisoryLock with fn release(self) {
  if self.released {
    return
  }
  self.released = true
  if self.driver.closed {
    return
  }
  let slot = match self.driver.active_advisory_locks.get(self.lock_id) {
    Some(s) => s
    None => return
  }
  self.driver.active_advisory_locks.remove(self.lock_id)
  // The session is of the lock alone, and ends here in any case; the lock ends with it.
  defer destroy_pg_slot(slot, true)
  let res = run_pg_raw_native(slot, "SELECT pg_advisory_unlock($1::bigint)", [
    SqlValue::Int(self.key),
  ]) catch {
    // Refused by a database that is there: it sees the session end.
    _ if !slot.broken => return
    err => raise err
  }
  c_pg_res_clear(res)
}

///|
pub impl DatabaseDriver for PostgresDriver with fn try_acquire_advisory_lock(
  self,
  key,
) {
  self.ensure_open()
  let slot = connect_pg_nonblocking(self.url, self.hnsw_ef_search)
  let mut keep_slot = false
  errdefer (if !keep_slot { destroy_pg_slot(slot, true) })
  if self.closed {
    raise DriverError::Closed
  }
  let res = run_pg_raw_native(
    slot,
    "SELECT pg_try_advisory_lock($1::bigint) AS acquired",
    [SqlValue::Int(key)],
  )
  let rows = decode_pg_rows_native(res)
  let acquired = match rows.get(0) {
    Some(row) =>
      match row.get("acquired") {
        Some(SqlValue::Bool(b)) => b
        _ => false
      }
    None => false
  }
  if acquired {
    if self.closed {
      raise DriverError::Closed
    }
    let lock_id = next_global_tx_id()
    self.active_advisory_locks.set(lock_id, slot)
    keep_slot = true
    Some(PostgresAdvisoryLock::{ driver: self, lock_id, key, released: false, })
  } else {
    destroy_pg_slot(slot, true)
    keep_slot = true
    None
  }
}

///|
pub impl DatabaseDriver for PostgresDriver with fn close(self) {
  if self.closed {
    return
  }
  self.closed = true
  self.pool_cond.broadcast()
  for slot in self.idle_conns {
    destroy_pg_slot(slot, false)
  }
  self.idle_conns.clear()
  for _, slot in self.active_txs {
    destroy_pg_slot(slot, false)
  }
  self.active_txs.clear()
  for _, slot in self.active_advisory_locks {
    destroy_pg_slot(slot, true)
  }
  self.active_advisory_locks.clear()
  self.total_conns = 0
  self.in_flight_conns = 0
}
