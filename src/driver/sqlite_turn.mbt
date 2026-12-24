///|
/// How long a statement waits for a transaction it is not a part of: as long as the
/// `busy_timeout` both SQLite drivers set, by which SQLite waits for another connection.
let sqlite_turn_wait_ms : Int32 = 5000

///|
/// Whose turn it is on the one connection of a `SqliteDriver`. A transaction keeps its turn until
/// it has ended; a statement run on the driver itself is a turn of its own. First come, first
/// served, so that transactions that follow each other closely do not keep a statement waiting.
#valtype
priv struct SqliteTurn {
  taken : @async.Mutex
}

///|
fn SqliteTurn::new() -> SqliteTurn {
  { taken: @async.Mutex(), }
}

///|
/// Waits for the turn; whoever gets it has to `leave`. A task cancelled while it waits has not got
/// it. Which task runs a statement cannot be told here, so a callback that runs one on the driver
/// waits for its own transaction: that is why the wait has an end.
async fn SqliteTurn::enter(self : SqliteTurn) -> Unit raise DriverError {
  if self.taken.try_acquire() {
    return
  }
  let got = @async.with_timeout_opt(sqlite_turn_wait_ms, () => {
    self.taken.acquire()
  }) catch {
    _ => None
  }
  if got is None {
    raise DriverError::TransactionCapability(
      "the statement was not run: the connection of this SQLite driver was in use for \{sqlite_turn_wait_ms} ms. Either another transaction takes longer than that, or the statement was run on the driver from inside a transaction, where it has to go through the connection the callback is given",
    )
  }
}

///|
fn SqliteTurn::leave(self : SqliteTurn) -> Unit {
  self.taken.release()
}
