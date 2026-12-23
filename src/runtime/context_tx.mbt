///|
/// The transaction as the contexts that are lent to the application have it. Their methods reach
/// the connection through `read` and `write` only, which hold what is true of every one of them:
/// the loan is asked, one operation runs at a time, and a write takes effect whole or leaves
/// nothing.
///
/// Shared by the contexts made from one another, which take their turns together.
priv struct ContextTx {
  conn : &@driver.TransactionConn
  /// The name of the savepoint of a write. Never are two of one name open at a time: writes take
  /// turns, none goes on where one was not taken away, and one that is inside another has a name
  /// of its own. The rollback to a savepoint would else go to another one.
  savepoint : String
  /// Held by the operation that runs. Another task of the application waits: a statement of its
  /// own between those of a write would be taken back with it, and would see half of it.
  turn : @async.Mutex
  /// Why the transaction must not commit, whether or not the application handled it: what a write
  /// left, or its savepoint, could not be taken away; or an operation met an error for which the
  /// kernel runs the dispatch again.
  mut failure : RuntimeError?
}

///|
fn ContextTx::new(conn : &@driver.TransactionConn) -> ContextTx {
  { conn, savepoint: "axiom_write", turn: @async.Mutex(), failure: None, }
}

///|
/// For what is done inside a write of this one, which holds the turn until it ends.
fn ContextTx::inside(self : ContextTx) -> ContextTx {
  { ..ContextTx::new(self.conn), savepoint: self.savepoint + "_inside", }
}

///|
/// Raises what keeps the transaction from being committed, if there is anything.
fn ContextTx::require_committable(self : ContextTx) -> Unit raise RuntimeError {
  if self.failure is Some(err) {
    raise err
  }
}

///|
/// An error for which the kernel runs the dispatch again is kept: what the dispatch has read is out
/// of date, or was read at too weak an isolation, so nothing the application does instead of the
/// operation is right, and it would be done only where somebody else was writing at the time.
async fn[T] ContextTx::in_turn(
  self : ContextTx,
  loan : Loan?,
  operation : async () -> T raise RuntimeError,
) -> T raise RuntimeError {
  if loan is Some(loan) {
    loan.enter()
  }
  defer (if loan is Some(loan) { loan.leave() })
  self.turn.acquire()
  defer self.turn.release()
  // Both may have changed while it waited.
  if loan is Some(loan) {
    loan.require_open()
  }
  self.require_committable()
  operation() catch {
    err if is_retryable_runtime_error(err) || is_require_serializable_retry(err) => {
      self.failure = Some(err)
      raise err
    }
    err => raise err
  }
}

///|
/// Runs an operation that writes nothing.
async fn[T] ContextTx::read(
  self : ContextTx,
  loan : Loan?,
  statements : async (&@driver.TransactionConn) -> T raise RuntimeError,
) -> T raise RuntimeError {
  self.in_turn(loan, () => statements(self.conn))
}

///|
/// Runs the statements of one write, which put their events into the array they are given. Where
/// they end well, `record` is called with that array: the events, and whatever else is kept of
/// the write in memory, are recorded there and nowhere else. Where they raise or are cancelled,
/// the database is put back to what it was before them, whatever they had done, and `undone` is
/// called instead: the application may handle the failure and commit, unless `in_turn` keeps it.
///
/// Whether the write is allowed is asked in `statements` too, so that a loan that is over is told
/// before anything else is.
async fn[T] ContextTx::write(
  self : ContextTx,
  loan : Loan?,
  record~ : (T, Array[@storage.RecordMutationEvent]) -> Unit,
  undone~ : (Array[@storage.RecordMutationEvent]) -> Unit,
  statements : async (
    &@driver.TransactionConn,
    Array[@storage.RecordMutationEvent],
  ) -> T raise RuntimeError,
) -> T raise RuntimeError {
  self.in_turn(loan, async fn() raise RuntimeError {
    let written : Array[@storage.RecordMutationEvent] = []
    // Not to be cancelled either: it would not be known whether there is a savepoint.
    let failure = to_the_end(() => self.conn.savepoint(self.savepoint))
    if failure is Some(err) {
      raise RuntimeError::Driver(err)
    }
    let result = {
      errdefer {
        undone(written)
        self.take_back()
      }
      if @async.is_being_cancelled() {
        // Here, and not in the first statement: one that is cut off on its way may take the
        // connection with it.
        @async.pause()
      }
      let result = statements(self.conn, written)
      // Not to be cancelled between the end of the write and its events.
      let failure = to_the_end(() => self.conn.release_savepoint(self.savepoint))
      if failure is Some(err) {
        raise RuntimeError::Driver(err)
      }
      result
    }
    record(result, written)
    result
  })
}

///|
async fn ContextTx::take_back(self : ContextTx) -> Unit noraise + nocancel {
  let failure = to_the_end(async fn() raise @driver.DriverError {
    self.conn.rollback_to_savepoint(self.savepoint)
    self.conn.release_savepoint(self.savepoint)
  })
  if failure is Some(_) {
    self.failure = Some(
      RuntimeError::Driver(
        @driver.DriverError::TransactionCapability(
          "a write that failed could not be taken back; the transaction cannot commit",
        ),
      ),
    )
  }
}

///|
/// Runs `statements` whether or not the task is cancelled; what they raise.
async fn to_the_end(
  statements : async () -> Unit raise @driver.DriverError,
) -> @driver.DriverError? noraise + nocancel {
  @async.protect_from_cancel(async fn() -> @driver.DriverError? noraise {
    statements() catch {
      err => return Some(err)
    }
    None
  }) catch {
    err =>
      Some(
        @driver.DriverError::QueryFailed(sqlstate=None, message=err.to_string()),
      )
  }
}
