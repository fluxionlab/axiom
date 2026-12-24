///|
/// How long an object handed to a callback of the application may be used: while the callback
/// runs. The application may keep the object, and may have started a task that still uses it; an
/// operation counts as running from `enter` to `leave`.
priv struct Loan {
  /// The kind of the callback and its name, for the messages: `action`, `Name`
  what : String
  name : String
  /// The loan of the object this one was made from: it is over when that is, and an operation
  /// of this one is one of that too.
  within : Loan?
  /// Set when the callback has ended and an operation has not. Whoever goes on with the
  /// transaction after a failure looks at it: a rollback to a savepoint does not reach what that
  /// operation has yet to write.
  left_running : Ref[Bool]
  mut open : Bool
  mut running : Int32
}

///|
fn Loan::new(
  what : String,
  name : String,
  within~ : Loan? = None,
  left_running~ : Ref[Bool],
) -> Loan {
  { what, name, within, left_running, open: true, running: 0, }
}

///|
/// Raises what a driver raises once a transaction has ended, as for the holder it has: an error
/// the application does not get for a failure of its own.
fn Loan::require_open(self : Loan) -> Unit raise RuntimeError {
  if !self.open {
    raise RuntimeError::Driver(
      @driver.DriverError::TransactionCapability(
        "the context of \{self.what} '\{self.name}' is closed: the \{self.what} has ended",
      ),
    )
  }
  if self.within is Some(outer) {
    outer.require_open()
  }
}

///|
/// An operation begins; raises when the loan is over.
fn Loan::enter(self : Loan) -> Unit raise RuntimeError {
  self.require_open()
  if self.within is Some(outer) {
    outer.enter()
  }
  self.running = self.running + 1
}

///|
fn Loan::leave(self : Loan) -> Unit {
  self.running = self.running - 1
  if self.within is Some(outer) {
    outer.leave()
  }
}

///|
/// Runs `callback`. The loan ends however that does, also by a cancellation. What an operation
/// still running then writes would be propagated to nothing, so this raises; and so it does where
/// an operation made through `tx` failed in a way that keeps the transaction from being committed,
/// whether or not the callback handled the failure. Where the kernel runs the dispatch again for
/// that failure, it is raised instead of whatever the callback raises.
async fn[T] Loan::lasts_for(
  self : Loan,
  tx : ContextTx,
  callback : async () -> T raise RuntimeError,
) -> T raise RuntimeError {
  let result = {
    defer {
      self.open = false
      if self.running > 0 {
        self.left_running.val = true
        if tx.around is Some(_) {
          // What it has yet to write is past the savepoint of the write around it, and with that
          // the events of it are gone. Whoever handles this cannot wait for it.
          tx.never_commit(self.still_running())
        }
      }
    }
    callback() catch {
      err => raise tx.rerun_for().unwrap_or(err)
    }
  }
  tx.require_committable()
  if self.running > 0 {
    raise self.still_running()
  }
  result
}

///|
fn Loan::still_running(self : Loan) -> RuntimeError {
  RuntimeError::Driver(
    @driver.DriverError::TransactionCapability(
      "\{self.what} '\{self.name}' has ended while an operation of its context was still running; the transaction cannot commit",
    ),
  )
}
