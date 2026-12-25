///|
/// The inner layer: one dispatch, from who is admitted to what is landed, in the transaction of the
/// run. It neither begins nor commits, and it does not try again. The next `step` of the same run
/// reads what this one has landed.
///
/// A decision that asks for a row not held ends there, before it has handed over anything. In
/// `dispatch` that is `Again`. In `together`, and on SQLite, this function begins anew by itself in
/// the same transaction, with that row known and every lock kept.
///
/// `Broken` when the run is spent, when a decision of it is still going on, when there is no
/// `RootPlan` for the cause, and for `Reported` in a run of `together`.
pub async fn step(
  run : Run,
  cause : @run.Cause,
) -> @run.Outcome raise @run.Stop {
  if run.spent {
    raise Broken(
      "a dispatch in this transaction was refused or broke, and nothing more is done in it",
    )
  }
  if run.under_way {
    run.spent = true
    raise Broken("a dispatch is asked for while another is under way")
  }
  run.under_way = true
  let outcome = one(run, cause) catch {
    error => {
      run.spent = true
      run.under_way = false
      raise @run.Stop::from(error, at="a dispatch")
    }
  }
  run.under_way = false
  outcome
}

///|
async fn one(run : Run, cause : @run.Cause) -> @run.Outcome {
  raise @run.Stop::Broken("not written yet")
}
