///|
/// Active transactional database connection supporting parameterized queries and savepoints.
pub(open) trait TransactionConn {
  fn tx_id(Self) -> Int64
  /// The isolation the transaction runs at, which may be stricter than the one it was begun with:
  /// a transaction of SQLite is always `Serializable`. One that wraps another passes its answer on.
  fn isolation(Self) -> IsolationLevel
  fn dialect(Self) -> Dialect
  async fn query(Self, String, Array[SqlValue]) -> Array[SqlRow] raise DriverError
  async fn execute(Self, String, Array[SqlValue]) -> ExecResult raise DriverError
  async fn savepoint(Self, String) -> Unit raise DriverError
  async fn release_savepoint(Self, String) -> Unit raise DriverError
  async fn rollback_to_savepoint(Self, String) -> Unit raise DriverError
  /// Returns the native protocol constraint name (`PG_DIAG_CONSTRAINT_NAME` /
  /// `err.constraint`) captured from the most recent failed statement on this
  /// transaction (cleared before each subsequent statement), or `None`.
  fn last_constraint_name(Self) -> String? = _
}

///|
impl TransactionConn with fn last_constraint_name(_self) {
  None
}

///|
/// Session-scoped advisory lock handle bound to an independent database session/connection.
/// `release` gives the lock back. Where the database refuses that, the session has to be ended, and
/// never used for anything else: PostgreSQL gives back the locks of a session that ends. `release`
/// raises where it cannot be told whether the database has let go of the lock, as after the
/// connection is lost. Closing the owning driver ends the sessions of all locks that are still held.
pub(open) trait AdvisoryLockHandle {
  fn lock_key(Self) -> Int64
  fn is_held(Self) -> Bool
  async fn release(Self) -> Unit raise DriverError
}

///|
/// Unified async database driver abstraction across SQLite and PostgreSQL backends.
pub(open) trait DatabaseDriver {
  fn dialect(Self) -> Dialect
  fn capabilities(Self) -> DriverCapability
  async fn query(Self, String, Array[SqlValue]) -> Array[SqlRow] raise DriverError
  async fn execute(Self, String, Array[SqlValue]) -> ExecResult raise DriverError
  async fn begin_transaction(Self, IsolationLevel) -> &TransactionConn raise DriverError
  /// Returns only where the database has committed. Where it has rolled back instead, as after
  /// a statement that failed and whose error was caught, this raises. That holds as long as
  /// nothing but the driver ends the transaction: a `COMMIT` or `ROLLBACK` the application runs
  /// on the connection as a statement of its own is not noticed on PostgreSQL.
  async fn commit(Self, &TransactionConn) -> Unit raise DriverError
  async fn rollback(Self, &TransactionConn) -> Unit raise DriverError
  async fn close(Self) -> Unit raise DriverError
  async fn try_acquire_advisory_lock(Self, Int64) -> &AdvisoryLockHandle? raise DriverError = _
}

///|
impl DatabaseDriver with fn try_acquire_advisory_lock(_self, _lock_key) {
  raise DriverError::Unsupported("driver does not support advisory locks")
}

///|
/// Runs `f` inside a database transaction, committing on normal return and
/// unconditionally rolling back before re-raising the original error on failure.
pub async fn[T] with_transaction(
  _cap : @kernel.Cap,
  driver : &DatabaseDriver,
  isolation~ : IsolationLevel = IsolationLevel::ReadCommitted,
  f : async (&TransactionConn) -> T,
) -> T {
  let tx = driver.begin_transaction(isolation)
  errdefer @async.protect_from_cancel(async fn() {
    driver.rollback(tx) catch {
      _ => ()
    }
  })
  let result = f(tx)
  driver.commit(tx)
  result
}
