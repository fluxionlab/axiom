// Statements outside a transaction that have to be one whole. On SQLite, where the tasks of an
// application share one connection, another task's transaction can come between any two of them.

///|
/// The connection of a transaction, with no transaction open on it in between. Whoever has begun a
/// transaction has the connection until the driver is told that it has ended, so the statements in
/// here are run by a transaction of the driver, begun to have the connection and taken back at
/// once. They pass through whatever an application has wrapped around its driver.
priv struct HeldConnection {
  driver : &DatabaseDriver
  conn : &TransactionConn
  /// The transaction that is open in here.
  mut open : Int64?
}

///|
priv struct HeldTxConn {
  held : HeldConnection
  id : Int64
}

///|
let sqlite_begin : String = "BEGIN IMMEDIATE"

///|
/// Runs `f` with the connection kept for it: no statement and no transaction of another task runs
/// before `f` has ended, and those of `f`, which has to use the driver it is given, do not wait.
/// `ConnectionBusy` is raised where the connection was not to be had, and `f` has not begun then.
///
/// PostgreSQL has a connection for each task, and does not promise two statements on the driver
/// the same one. There `f` is given `driver` as it is.
pub async fn[T] with_connection_held(
  _cap : @kernel.Cap,
  driver : &DatabaseDriver,
  f : async (&DatabaseDriver) -> T,
) -> T {
  if driver.dialect() is Dialect::Postgres {
    return f(driver)
  }
  let conn = driver.begin_transaction(IsolationLevel::Serializable)
  // Ends whatever is open; the driver gives the connection back even when there is nothing.
  errdefer @async.protect_from_cancel(async fn() {
    driver.rollback(conn) catch {
      _ => ()
    }
  })
  let _ = conn.execute("ROLLBACK", [])
  let result = f(HeldConnection::{ driver, conn, open: None, })
  // A transaction for the driver to end. It takes no lock, so another process is not waited for.
  let _ = conn.execute("BEGIN", [])
  driver.rollback(conn)
  result
}

///|
fn HeldConnection::ensure_none_open(
  self : HeldConnection,
) -> Unit raise DriverError {
  if self.open is Some(_) {
    raise DriverError::TransactionCapability(
      "a transaction is open on this connection: its statements go through the connection the transaction is given",
    )
  }
}

///|
fn HeldConnection::ensure_open(
  self : HeldConnection,
  id : Int64,
) -> Unit raise DriverError {
  if self.open != Some(id) {
    raise DriverError::TransactionCapability("transaction is no longer active")
  }
}

///|
impl DatabaseDriver for HeldConnection with fn dialect(self) {
  self.driver.dialect()
}

///|
impl DatabaseDriver for HeldConnection with fn capabilities(self) {
  self.driver.capabilities()
}

///|
impl DatabaseDriver for HeldConnection with fn query(self, sql, params) {
  self.ensure_none_open()
  self.conn.query(sql, params)
}

///|
impl DatabaseDriver for HeldConnection with fn execute(self, sql, params) {
  self.ensure_none_open()
  self.conn.execute(sql, params)
}

///|
impl DatabaseDriver for HeldConnection with fn begin_transaction(
  self,
  isolation,
) {
  self.ensure_none_open()
  self.driver.capabilities().check_isolation(isolation)
  let _ = self.conn.execute(sqlite_begin, [])
  let id = next_global_tx_id()
  self.open = Some(id)
  HeldTxConn::{ held: self, id, }
}

///|
impl DatabaseDriver for HeldConnection with fn commit(self, tx) {
  self.ensure_open(tx.tx_id())
  let _ = self.conn.execute("COMMIT", [])
  self.open = None
}

///|
impl DatabaseDriver for HeldConnection with fn rollback(self, tx) {
  self.ensure_open(tx.tx_id())
  defer {
    self.open = None
  }
  let _ = self.conn.execute("ROLLBACK", [])
}

///|
impl DatabaseDriver for HeldConnection with fn close(self) {
  self.driver.close()
}

///|
impl DatabaseDriver for HeldConnection with fn try_acquire_advisory_lock(
  self,
  key,
) {
  self.driver.try_acquire_advisory_lock(key)
}

///|
impl TransactionConn for HeldTxConn with fn tx_id(self) {
  self.id
}

///|
impl TransactionConn for HeldTxConn with fn isolation(self) {
  self.held.conn.isolation()
}

///|
impl TransactionConn for HeldTxConn with fn dialect(self) {
  self.held.conn.dialect()
}

///|
impl TransactionConn for HeldTxConn with fn query(self, sql, params) {
  self.held.ensure_open(self.id)
  self.held.conn.query(sql, params)
}

///|
impl TransactionConn for HeldTxConn with fn execute(self, sql, params) {
  self.held.ensure_open(self.id)
  self.held.conn.execute(sql, params)
}

///|
impl TransactionConn for HeldTxConn with fn savepoint(self, name) {
  self.held.ensure_open(self.id)
  self.held.conn.savepoint(name)
}

///|
impl TransactionConn for HeldTxConn with fn release_savepoint(self, name) {
  self.held.ensure_open(self.id)
  self.held.conn.release_savepoint(name)
}

///|
impl TransactionConn for HeldTxConn with fn rollback_to_savepoint(self, name) {
  self.held.ensure_open(self.id)
  self.held.conn.rollback_to_savepoint(name)
}

///|
impl TransactionConn for HeldTxConn with fn last_constraint_name(self) {
  self.held.conn.last_constraint_name()
}
