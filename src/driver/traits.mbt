///|
/// Active transactional database connection supporting parameterized queries and savepoints.
pub(open) trait TransactionConn {
  fn tx_id(Self) -> Int64
  fn dialect(Self) -> Dialect
  async fn query(Self, String, Array[SqlValue]) -> Array[SqlRow] raise DriverError
  async fn execute(Self, String, Array[SqlValue]) -> ExecResult raise DriverError
  async fn savepoint(Self, String) -> Unit raise DriverError
  async fn release_savepoint(Self, String) -> Unit raise DriverError
  async fn rollback_to_savepoint(Self, String) -> Unit raise DriverError
}

///|
/// Unified async database driver abstraction across SQLite and PostgreSQL backends.
pub(open) trait DatabaseDriver {
  fn dialect(Self) -> Dialect
  fn capabilities(Self) -> DriverCapability
  async fn query(Self, String, Array[SqlValue]) -> Array[SqlRow] raise DriverError
  async fn execute(Self, String, Array[SqlValue]) -> ExecResult raise DriverError
  async fn begin_transaction(Self, IsolationLevel) -> &TransactionConn raise DriverError
  async fn commit(Self, &TransactionConn) -> Unit raise DriverError
  async fn rollback(Self, &TransactionConn) -> Unit raise DriverError
  async fn close(Self) -> Unit raise DriverError
}

///|
/// Runs `f` inside a database transaction, committing on normal return and
/// unconditionally rolling back before re-raising the original error on failure.
pub async fn[T] with_transaction(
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

///|
/// Explicit placeholder entry point for PostgreSQL driver reserved for `Q-02`.
/// Always fails with a typed `DriverError::Unsupported` rather than silently succeeding.
pub fn open_postgres_placeholder(
  url : String,
) -> &DatabaseDriver raise DriverError {
  raise DriverError::Unsupported(
    "PostgreSQL driver is reserved for Q-02 and not enabled in Q-01 vertical spine (url=" +
    url +
    ")",
  )
}
