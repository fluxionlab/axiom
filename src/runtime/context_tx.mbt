///|
/// The transaction as the contexts that are lent to the application have it. Their methods reach
/// the connection through `read` and `write` only, which hold what is true of every one of them:
/// the loan is asked, one operation runs at a time, and a write takes effect whole or leaves
/// nothing.
///
/// Shared by the contexts made from one another, which take their turns together. Code of the
/// application that runs inside a write is lent one of its own (`run_inside`); once that code has
/// given way, the one around it is refused until the code ends.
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
  /// left, or its savepoint, could not be taken away; an operation met an error for which the
  /// kernel runs the dispatch again; or one was left running inside a write.
  mut failure : RuntimeError?
  /// The one around it, of the write this one is used inside of.
  around : ContextTx?
  /// Whether a write of this one runs code of the application, which has one inside of it.
  mut lent_inside : LentInside
}

///|
priv enum LentInside {
  No
  /// The code runs, and nothing else has had the turn since it began.
  Runs
  /// Something else has had the turn since the code began, so the code has given way, and may be
  /// waiting for whatever is asked of the one around it. Until the write goes on.
  HasGivenWay
  /// The code has ended without giving way, and the write is waiting to go on.
  HasEnded
}

///|
fn ContextTx::new(conn : &@driver.TransactionConn) -> ContextTx {
  {
    conn,
    savepoint: "axiom_write",
    turn: @async.Mutex(),
    failure: None,
    around: None,
    lent_inside: No,
  }
}

///|
/// Runs `code`, which is code of the application, inside a write of this one. It is given one for
/// what it does there. This one is refused meanwhile, to that code, which would wait for itself, and
/// to every other task, since it cannot be told who asks: at once, and also to those that have been
/// waiting for their turn, whom that code may be waiting for.
///
/// Not so where the code ends without giving way: then it has waited for nobody, and those that
/// have been waiting go on doing so (`take_turn`). One of them is woken before the code begins. It
/// runs as soon as the code gives way, before the code can go on, and not earlier.
async fn[T] ContextTx::run_inside(
  self : ContextTx,
  code : async (ContextTx) -> T raise RuntimeError,
) -> T raise RuntimeError {
  self.lent_inside = Runs
  // Those that wait get the turn one after another and give it back; the write has it again after
  // the last of them.
  self.turn.release()
  defer {
    if self.lent_inside is Runs {
      self.lent_inside = HasEnded
    }
    ignore(to_the_end(() => self.turn.acquire()))
    self.lent_inside = No
  }
  code(self.inside())
}

///|
/// Waits for the turn. Who gets it from a write that is not over, but only waits to go on after
/// code that has ended, waits again: behind that write, and in the order they came.
async fn ContextTx::take_turn(self : ContextTx) -> Unit noraise {
  self.turn.acquire()
  while self.lent_inside is HasEnded {
    self.turn.release()
    self.turn.acquire()
  }
  if self.lent_inside is Runs {
    self.lent_inside = HasGivenWay
  }
}

///|
/// One for what is done inside a write of this one.
fn ContextTx::inside(self : ContextTx) -> ContextTx {
  {
    ..ContextTx::new(self.conn),
    savepoint: self.savepoint + "_inside",
    around: Some(self),
  }
}

///|
/// Raises what keeps the transaction from being committed, if there is anything.
fn ContextTx::require_committable(self : ContextTx) -> Unit raise RuntimeError {
  if self.failure is Some(err) {
    raise err
  }
}

///|
/// The error for which the kernel runs the dispatch again, if an operation has met one.
fn ContextTx::rerun_for(self : ContextTx) -> RuntimeError? {
  self.failure.filter(reruns_dispatch)
}

///|
/// Raises where no operation may begin now.
fn ContextTx::require_free(self : ContextTx) -> Unit raise RuntimeError {
  self.require_committable()
  if !(self.lent_inside is No) {
    raise RuntimeError::Driver(
      @driver.DriverError::TransactionCapability(
        "a write of this context is running a callback inside of it; until that ends, only the context the callback was given can be used",
      ),
    )
  }
}

///|
/// The transaction must not commit because of `err`. An error for which the kernel runs the
/// dispatch again goes before any other.
fn ContextTx::keep(self : ContextTx, err : RuntimeError) -> Unit {
  if self.failure is None || reruns_dispatch(err) {
    self.failure = Some(err)
  }
}

///|
/// As `keep`, where also a rollback of the writes this one is used inside of changes nothing.
fn ContextTx::never_commit(self : ContextTx, err : RuntimeError) -> Unit {
  self.keep(err)
  if self.around is Some(around) {
    around.never_commit(err)
  }
}

///|
fn reruns_dispatch(err : RuntimeError) -> Bool {
  is_retryable_runtime_error(err) || is_require_serializable_retry(err)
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
  self.take_turn()
  defer self.turn.release()
  // All of it may have changed while it waited.
  if loan is Some(loan) {
    loan.require_open()
  }
  self.require_free()
  operation() catch {
    err if reruns_dispatch(err) => {
      self.never_commit(err)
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
    let result = {
      // Also where it is the savepoint that fails: it may be there for all that.
      errdefer {
        undone(written)
        self.take_back()
      }
      // Not to be cancelled either: it would not be known whether there is a savepoint.
      let failure = to_the_end(() => self.conn.savepoint(self.savepoint))
      if failure is Some(err) {
        raise RuntimeError::Driver(err)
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
    self.keep(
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
