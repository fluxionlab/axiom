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
  abort("not written yet")
}
