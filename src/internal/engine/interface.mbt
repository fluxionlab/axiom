///|
/// An application that is open.
pub struct Engine {
  env : @run.Env
  tables : @land.Tables
  priv codes : @code.Codes
}

///|
/// Raises when the database is not that of this application, and when a piece of code is missing.
pub async fn Engine::open(
  env : @run.Env,
  codes : @code.Codes,
) -> Engine raise @run.Stop {
  raise Broken("not written yet")
}

///|
/// One attempt at one transaction. Only `dispatch` and `together` make one.
pub struct Run {
  priv engine : Engine
  priv held : @hold.Held
  /// What the attempts before this one have found it needs.
  priv known : @hold.Wanted
  priv after : Array[async () -> Unit]
  /// Something in it has refused or broken: nothing more is done in it, and it does not commit.
  priv mut spent : Bool
  priv mut deciding : Bool
}

///|
/// The inner layer: one dispatch, from who is admitted to what is landed, in the transaction of the
/// run. It neither begins nor commits, and it does not try again. The next `step` of the same run
/// reads what this one has landed.
///
/// `Broken` when the run is spent, when a decision of it is still going on, when there is no
/// `RootPlan` for the cause, and for `Reported` in a run of `together`.
pub async fn step(
  run : Run,
  cause : @run.Cause,
) -> @run.Outcome raise @run.Stop {
  raise Broken("not written yet")
}

///|
/// The outer layer: one dispatch in a transaction of its own. `Again` begins a new transaction with
/// all that is known to be needed, 15 times at most, and is `Broken` after that. Returns after the
/// commit and after what was hung on it.
pub async fn dispatch(
  engine : Engine,
  cause : @run.Cause,
) -> @run.Outcome raise @run.Stop {
  raise Broken("not written yet")
}

///|
/// The outer layer for a transaction of the application: `f` may `step` several times. It is run
/// again from its start when anything in it has to begin again, so it does nothing outside the
/// database. It commits when `f` returns and the run is not spent, even where `f` has caught the
/// error.
pub async fn[T] together(engine : Engine, f : async (Run) -> T) -> T {
  raise @run.Broken("not written yet")
}

///|
/// To be done once the transaction has committed, in this order, each by itself: one that raises
/// is put among the troubles, and neither the others nor the answer hang on it. Dropped when the
/// transaction begins again. Lost when the process ends in between: what must not be lost is a
/// process.
pub fn Run::after_commit(self : Run, f : async () -> Unit) -> Unit {
  self.after.push(f)
}

///|
/// Returns when a dispatch of this process has changed a row of one of these entities, or when so
/// long has passed. It holds no transaction. The one who waits asks his query again either way.
pub async fn Engine::changed(
  self : Engine,
  entities : Array[String],
  within~ : Int64,
) -> Unit {
  raise @run.Broken("not written yet")
}
