///|
/// The three ways a dispatch comes to nothing. Every part of the engine raises this and no error of
/// its own. In each case the transaction is rolled back as a whole.
pub(all) suberror Stop {
  /// The application says no. Not tried again. `at` is the declaration that said it; `about` the
  /// item of the payload that will not do.
  Refused(@plan.RefusalPlan, at~ : String, about~ : About?)
  /// Begin again from the first step, for this reason. Only who opened the transaction catches it.
  Again(String)
  /// An error of the application or of the kernel. Not tried again by the engine.
  Broken(String)
  /// Another version of the application has taken the database over. Not tried again here: whoever
  /// asked is to ask the new one.
  Outdated
}

///|
#derive(Eq, Debug)
pub(all) struct About {
  field : String
  rule : String
  limit : Int32?
}

///|
/// What an error of the database means wherever no more is known of it: a deadlock, a wait that was
/// too long or a lost connection is `Again`, everything else `Broken`. `land` asks its own tables
/// about violations first.
pub fn stop_of(error : @driver.DriverError) -> Stop {
  match error {
    RetryableConflict(sqlstate~, ..) =>
      Again("the database: \{sqlstate.unwrap_or("conflict")}")
    ConnectionFailed(_) | ConnectionBusy(_) => Again("the connection was lost")
    // What the database says may quote a value, so only its code is told.
    QueryFailed(sqlstate~, ..) =>
      if sqlstate is Some(code) &&
        (code.has_prefix("08") || code is ("57P01" | "57P02" | "57P03")) {
        Again("the connection was lost")
      } else {
        Broken("the database: \{sqlstate.unwrap_or("a statement failed")}")
      }
    UniqueViolation(constraint~, ..) =>
      Broken("the database: unique \{constraint.unwrap_or("")}")
    CheckViolation(constraint~, ..) =>
      Broken("the database: check \{constraint.unwrap_or("")}")
    ForeignKeyViolation(_) => Broken("the database: a reference to no row")
    NotNullViolation(column~, ..) =>
      Broken("the database: no value for \{column.unwrap_or("a column")}")
    TransactionCapability(what) | Unsupported(what) =>
      Broken("the driver: \{what}")
    Closed => Broken("the driver is closed")
  }
}

///|
/// Whether an error that comes when a transaction is to commit leaves it open whether it has. What the
/// database says of a row or of another transaction it says instead of committing. After anything else
/// the transaction is never to be done again as if it had not been.
pub fn may_have_committed(error : @driver.DriverError) -> Bool {
  match error {
    RetryableConflict(..)
    | UniqueViolation(..)
    | ForeignKeyViolation(..)
    | CheckViolation(..)
    | NotNullViolation(..)
    | TransactionCapability(_) => false
    _ => true
  }
}

///|
/// What is told then.
pub let not_known_whether_committed = "the connection was lost while the transaction was to commit, and whether it did is not known"

///|
/// What an error means that came out of a function which may raise anything. One that is no `Stop`
/// is `Broken`, and only where it happened is told: its text may quote a value.
pub fn Stop::from(error : Error, at~ : String) -> Stop {
  match error {
    Stop::Refused(refusal, at~, about~) => Refused(refusal, at~, about~)
    Stop::Again(why) => Again(why)
    Stop::Broken(why) => Broken(why)
    Stop::Outdated => Outdated
    _ => Broken("an error was raised by \{at}")
  }
}
