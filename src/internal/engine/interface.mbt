///|
/// An application that is open.
pub struct Engine {
  env : @run.Env
  tables : @land.Tables
  /// Rung after every commit with the entities it has changed.
  bells : @read.Bells
  priv codes : @code.Codes
  /// What the application does with a copy of every dispatch that has written something.
  priv post_commit : Array[(String, async (@code.Told) -> Unit)]
}

///|
/// Raises when the database is not that of this application, and when a piece of code is missing.
pub async fn Engine::open(
  env : @run.Env,
  codes : @code.Codes,
  post_commit~ : Array[(String, async (@code.Told) -> Unit)],
  take_back~ : Bool,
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
  /// What `ask_in` has shown, to be written down even if the run comes to nothing.
  priv looks : Array[@read.Look]
  /// Something in it has refused or broken: nothing more is done in it, and it does not commit.
  priv mut spent : Bool
  priv mut deciding : Bool
}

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
/// error. An attempt that takes longer than `within`, in milliseconds, is rolled back, and `Broken`:
/// what it holds nobody else can change.
pub async fn[T] together(
  engine : Engine,
  within~ : Int64,
  f : async (Run) -> T,
) -> T {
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
/// Test support, and only that: the same application, the same database and connections, with
/// somebody standing beside it. Each dispatch that is to be told apart gets one of its own.
pub fn Engine::probed(
  self : Engine,
  probe : @run.Probe,
) -> Engine raise @run.Stop {
  { ..self, env: self.env.probed(probe), }
}

///|
/// A query of the application within its transaction: what `Tx::ask` calls.
pub async fn ask(
  run : Run,
  by : @plan.ByPlan,
  query : @plan.QueryPlan,
  args : @plan.Cells,
) -> @read.Page raise @run.Stop {
  raise Broken("not written yet")
}

///|
/// Test support, and only that: one row, in whatever state, without a rule, a request or a record of
/// a look. Its type, references, keys, checks and gates are made sure of all the same, computed
/// columns are worked out, here and in the rows above, and it goes through `land` with an event
/// whose cause is `Seed`.
pub async fn seed(
  engine : Engine,
  row : @plan.RowKey,
  cells : @plan.Cells,
) -> Unit raise @run.Stop {
  raise Broken("not written yet")
}
