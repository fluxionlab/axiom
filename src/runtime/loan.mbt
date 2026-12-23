///|
/// How long an object handed to a callback of the application may be used: while the callback
/// runs. The application may keep the object, and may have started a task that still uses it; an
/// operation counts as running from `enter` to `leave`.
priv struct Loan {
  /// The callback, for the messages: `action 'Name'`
  borrower : String
  mut open : Bool
  mut running : Int32
}

///|
fn Loan::new(borrower : String) -> Loan {
  { borrower, open: true, running: 0, }
}

///|
/// Raises what a driver raises once a transaction has ended, as for the holder it has: an error
/// the application does not get for a failure of its own.
fn Loan::enter(self : Loan) -> Unit raise RuntimeError {
  if !self.open {
    raise RuntimeError::Driver(
      @driver.DriverError::TransactionCapability(
        "the context of \{self.borrower} is closed: the action has ended",
      ),
    )
  }
  self.running = self.running + 1
}

///|
fn Loan::leave(self : Loan) -> Unit {
  self.running = self.running - 1
}

///|
/// For a `defer`: the loan ends however the callback does, also by a cancellation.
fn Loan::close(self : Loan) -> Unit {
  self.open = false
}

///|
/// What an operation still running after the callback writes would be propagated to nothing.
fn Loan::require_nothing_running(self : Loan) -> Unit raise RuntimeError {
  if self.running > 0 {
    raise RuntimeError::Driver(
      @driver.DriverError::TransactionCapability(
        "\{self.borrower} has ended while an operation of its context was still running; the transaction cannot commit",
      ),
    )
  }
}
