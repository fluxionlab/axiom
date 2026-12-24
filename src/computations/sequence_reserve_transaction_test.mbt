///|
/// The transaction a reservation of sequence numbers runs in
/// (`ScopedSequenceHandle::reserve_sequence_range`): it has ended when the call has, also when
/// the call is cancelled, so that the next one can begin and nothing else is written into it.
/// What it retries, and the errors the caller sees, are those of the transaction as it was.

///|
/// Goes on once `reached`, however long that takes. Where it never is, this fails after a
/// minute: no test here goes on without it.
async fn reserve_until(what : String, reached : async () -> Bool) -> Unit {
  let never = @runtime.RuntimeError::Unsupported("never reached: " + what)
  @async.with_timeout(60000, error=never, async fn() {
    while !reached() {
      @async.sleep(1)
    }
  })
}

///|
/// Runs `reserve` and cancels it as `@async.with_timeout_opt` does, not after a time but once
/// `when` has returned. `None` where it was cancelled.
async fn reserve_cancelled(
  reserve : async () -> Int64,
  when : async () -> Unit,
) -> Int64? {
  let mut result : Int64? = None
  @async.with_task_group(async fn(group) {
    group.spawn_bg(no_wait=true, async fn() {
      when()
      group.return_immediately()
    })
    result = Some(reserve())
  })
  result
}

///|
/// A driver that waits after a statement of a transaction, which only a cancellation ends, or
/// fails, as often as it is told.
priv struct ReserveFaults {
  mut waits : Int32
  mut waiting : Bool
  mut begin_errors : Array[@driver.DriverError]
  mut statement_errors : Array[@driver.DriverError]
  mut commit_errors : Array[@driver.DriverError]
  mut begun : Int32
}

///|
fn ReserveFaults::new() -> ReserveFaults {
  {
    waits: 0,
    waiting: false,
    begin_errors: [],
    statement_errors: [],
    commit_errors: [],
    begun: 0,
  }
}

///|
priv struct ReserveTx {
  inner : &@driver.TransactionConn
  faults : ReserveFaults
}

///|
impl @driver.TransactionConn for ReserveTx with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for ReserveTx with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @driver.TransactionConn for ReserveTx with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for ReserveTx with fn query(self, sql, params) {
  self.inner.query(sql, params)
}

///|
impl @driver.TransactionConn for ReserveTx with fn execute(self, sql, params) {
  if self.faults.statement_errors.pop() is Some(err) {
    raise err
  }
  let done = self.inner.execute(sql, params)
  if self.faults.waits > 0 {
    self.faults.waits = self.faults.waits - 1
    self.faults.waiting = true
    reserve_until("the cancellation", () => false) catch {
      err =>
        raise @driver.DriverError::QueryFailed(
          sqlstate=None,
          message=err.to_string(),
        )
    }
  }
  done
}

///|
impl @driver.TransactionConn for ReserveTx with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for ReserveTx with fn release_savepoint(self, name) {
  self.inner.release_savepoint(name)
}

///|
impl @driver.TransactionConn for ReserveTx with fn rollback_to_savepoint(
  self,
  name,
) {
  self.inner.rollback_to_savepoint(name)
}

///|
priv struct ReserveDriver {
  inner : &@driver.DatabaseDriver
  faults : ReserveFaults
}

///|
impl @driver.DatabaseDriver for ReserveDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for ReserveDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for ReserveDriver with fn query(self, sql, params) {
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for ReserveDriver with fn execute(self, sql, params) {
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for ReserveDriver with fn begin_transaction(
  self,
  isolation,
) {
  self.faults.begun = self.faults.begun + 1
  if self.faults.begin_errors.pop() is Some(err) {
    raise err
  }
  let tx : ReserveTx = {
    inner: self.inner.begin_transaction(isolation),
    faults: self.faults,
  }
  tx
}

///|
impl @driver.DatabaseDriver for ReserveDriver with fn commit(self, tx) {
  if self.faults.commit_errors.pop() is Some(err) {
    raise err
  }
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for ReserveDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for ReserveDriver with fn close(self) {
  self.inner.close()
}

///|
fn reserve_sequence() -> @core.ScopedSequenceSpec {
  @core.ScopedSequenceSpec::new(name="reserved", scope=[
    ScalarScope(name="shop", scalar_type=String, path="shop"),
  ])
}

///|
/// Sets the schema up and gives what reserves one number of shop `a`, as its first number.
async fn reserving(driver : &@driver.DatabaseDriver) -> async () -> Int64 {
  let schema = @core.Schema::compile([
    @core.SchemaModule::new("reserve_mod", entities=[
      @core.Entity::new("Row", properties=[
        @core.Property::string("shop"),
        @core.Property::int(
          "no",
          nullable=true,
          computation=Some(
            @core.ComputationSpec::ScopedSequence(reserve_sequence()),
          ),
        ),
      ]),
      @core.Entity::new("Note", properties=[@core.Property::string("text")]),
    ]),
  ])
  let storage = @storage.ERStorage::new(schema, driver.dialect())
  storage.setup(driver)
  let handle = @computations.ScopedSequenceHandle::new(
    "Row.no",
    @runtime.ComputationTarget::Property(entity="Row", property="no"),
    reserve_sequence(),
    schema=Some(schema),
  )
  let scope = handle.encode_scope_key(
    Map([("shop", @driver.SqlValue::Text("a"))]),
  )
  async fn() { handle.reserve_sequence_range(storage, driver, scope, 1).start }
}

///|
async test "sequence reservation: a cancelled one leaves no transaction open (SQLite)" {
  let inner : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let faults = ReserveFaults::new()
  let driver : ReserveDriver = { inner, faults, }
  let reserve = reserving(driver)
  assert_eq(reserve(), 1L)
  // The driver as it is has nothing to wait for, so nothing to cancel
  faults.waits = 1
  let cancelled = reserve_cancelled(reserve, () => {
    reserve_until("the statement", () => faults.waiting)
  })
  assert_true(cancelled is None)
  let _ = @driver.DatabaseDriver::execute(
    driver,
    "INSERT INTO \"Note\" (\"id\", \"text\") VALUES ('n', 'n')",
    [],
  )
  // Written outside a transaction, so there is none that could take it back
  let _ = inner.execute("ROLLBACK", []) catch {
    @driver.DriverError::QueryFailed(..) =>
      @driver.ExecResult::new(rows_affected=0L)
    err => raise err
  }
  assert_eq(inner.query("SELECT \"id\" FROM \"Note\"", []).length(), 1)
  @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(tx) {
    let _ = tx.query("SELECT \"id\" FROM \"Note\"", [])
  })
  assert_eq(reserve(), 2L)
  inner.close()
}

///|
/// On js the wait for PostgreSQL cannot be cancelled, and the reservation completes.
async test "sequence reservation: one cancelled while it waits for a lock gives its connection back (PostgreSQL)" {
  @driver.with_isolated_pg_db("reserve_cancelled", async fn(pg) {
    let reserve = reserving(pg)
    assert_eq(reserve(), 1L)
    @async.with_task_group(async fn(group) {
      let holds = Ref(false)
      let cancelled = Ref(false)
      group.spawn_bg(async fn() {
        @driver.with_transaction(@kernel.Cap::mint(), pg, async fn(tx) {
          let _ = tx.execute(
            "LOCK TABLE \"_RealDictionary_\" IN ACCESS EXCLUSIVE MODE",
            [],
          )
          holds.val = true
          // Let go of only after the cancellation
          reserve_until("the cancellation", () => cancelled.val)
        })
      })
      reserve_until("the lock", () => holds.val)
      let _ = reserve_cancelled(reserve, () => {
        reserve_until("the wait for the lock", () => {
          !(pg : &@driver.DatabaseDriver)
          .query(
            "SELECT pid FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock'",
            [],
          )
          .is_empty()
        })
        cancelled.val = true
      })
    })
    assert_eq((pg.active_tx_count(), pg.in_flight_count()), (0, 0))
    assert_true(reserve() > 1L)
  })
}

///|
fn reserve_conflict() -> @driver.DriverError {
  @driver.DriverError::RetryableConflict(
    sqlstate=Some("40001"),
    message="try again",
  )
}

///|
async fn reserve_error(reserve : async () -> Int64) -> @runtime.RuntimeError {
  let _ = reserve() catch {
    @runtime.RuntimeError::Driver(_) as err => return err
    err => raise err
  }
  fail("the reservation was expected to fail")
}

///|
async test "sequence reservation: what is retried and what is raised" {
  let run = async fn(inner : &@driver.DatabaseDriver) {
    let faults = ReserveFaults::new()
    let driver : ReserveDriver = { inner, faults, }
    let reserve = reserving(driver)
    let conflicts = fn(n : Int32) { Array::makei(n, _ => reserve_conflict()) }
    // A conflict at the begin, at a statement and at the commit is tried again,
    // and takes no number
    faults.begun = 0
    faults.begin_errors = conflicts(2)
    faults.statement_errors = conflicts(1)
    faults.commit_errors = conflicts(2)
    assert_eq(reserve(), 1L)
    assert_eq(faults.begun, 6)
    // Six attempts at the most, then the conflict itself is raised
    for at_begin in [true, false] {
      faults.begun = 0
      if at_begin {
        faults.begin_errors = conflicts(6)
      } else {
        faults.commit_errors = conflicts(6)
      }
      assert_true(
        reserve_error(reserve)
        is @runtime.RuntimeError::Driver(
          @driver.DriverError::RetryableConflict(message="try again", ..),
        ),
      )
      assert_eq(faults.begun, 6)
    }
    // Anything else is raised at once
    for at_begin in [true, false] {
      let refused = @driver.DriverError::QueryFailed(
        sqlstate=None,
        message="refused",
      )
      faults.begun = 0
      if at_begin {
        faults.begin_errors = [refused]
      } else {
        faults.commit_errors = [refused]
      }
      assert_true(
        reserve_error(reserve)
        is @runtime.RuntimeError::Driver(
          @driver.DriverError::QueryFailed(message="refused", ..),
        ),
      )
      assert_eq(faults.begun, 1)
    }
    assert_eq(reserve(), 2L)
  }
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run(db)
  db.close()
  @driver.with_isolated_pg_db("reserve_retried", async fn(pg) { run(pg) })
}
