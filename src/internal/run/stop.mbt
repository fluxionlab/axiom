///|
/// The three ways a dispatch comes to nothing. Every part of the engine raises this and no error of
/// its own. In each case the transaction is rolled back as a whole.
pub(all) suberror Stop {
  /// The application says no. Not tried again. `at` is the declaration that said it.
  Refused(@plan.RefusalPlan, at~ : String)
  /// Begin again from the first step, for this reason. Only who opened the transaction catches it.
  Again(String)
  /// An error of the application or of the kernel. Not tried again by the engine.
  Broken(String)
}

///|
/// What an error of the database means wherever no more is known of it: a deadlock, a wait that was
/// too long or a lost connection is `Again`, everything else `Broken`. `land` asks its own tables
/// about violations first.
pub fn stop_of(error : @driver.DriverError) -> Stop {
  abort("not written yet")
}
