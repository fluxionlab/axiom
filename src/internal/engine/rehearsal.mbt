///|
/// What a decision has asked for while it was tried. The number is the place in `AskPlan::reads`, or
/// in `AskPlan::rewrites`.
#derive(Eq, Debug)
pub(all) enum Wish {
  One(read~ : Int32, id~ : String)
  ByKey(read~ : Int32, @plan.Cells)
  /// The anchor. Every row of the set is meant, as the read says.
  All(read~ : Int32, anchor~ : String)
  Old(rewrite~ : Int32, id~ : String)
}

///|
/// Tries the decision before anything it reads is locked, to learn which rows it will ask for. Only
/// where the interaction has guarded reads.
///
/// It is given a transaction to read by, and neither the `Run` nor what is held: it has nothing it
/// could leave a trace in. It takes no lock, and tells no probe of one. Whatever the decision raises
/// counts for nothing, and what it had asked for until then is given all the same; the rows it hands
/// over are dropped. Only an error of the database is raised, as `Again` or `Broken`.
///
/// Under the locks the decision is run anew, with the moment taken anew. When it then asks for more
/// than is held, `Again`, with that known.
pub async fn rehearse(
  engine : Engine,
  tx : &@driver.TransactionConn,
  by : @plan.ByPlan,
  ask : @plan.AskPlan,
  cells : @plan.Cells,
) -> Array[Wish] raise @run.Stop {
  raise Broken("not written yet")
}
