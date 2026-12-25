///|
/// Whether he is who he says, layer by layer, and whether each still counts; then what the place
/// itself asks of him. Raises the refusal of the first that does not hold. A dispatch calls it
/// before anything is locked and once more under the locks, each time in statements of its own.
/// What has to be held for the second answer to stay true is in `RootPlan`, not here.
pub async fn admit(
  tx : &@driver.TransactionConn,
  env : @run.Env,
  tables : @land.Tables,
  by : @plan.ByPlan,
  who : @plan.WhoPlan,
  now~ : Int64,
) -> Unit raise @run.Stop {
  raise Broken("not written yet")
}

///|
/// A row a payload names, and by which way it is his.
#derive(Eq, Debug)
pub(all) struct Named {
  /// Where the id stands in the payload.
  item : String
  row : @plan.RowKey
  way : String?
  /// The rows walked to for it. Under the locks they have to be the same as before.
  over : Array[@plan.RowKey]
}

///|
/// Makes sure of every id in the payload what `ItemPlan` says of it: that it is his, is not, goes
/// with another, or is told by whoever knows. Whether the row is there at all comes out the same
/// as its not being his: `not_found`. Called twice, like `admit`.
pub async fn whose(
  tx : &@driver.TransactionConn,
  env : @run.Env,
  tables : @land.Tables,
  by : @plan.ByPlan,
  ask : @plan.AskPlan,
  cells : @plan.Cells,
  now~ : Int64,
) -> Array[Named] raise @run.Stop {
  raise Broken("not written yet")
}

///|
#derive(Eq, Debug)
pub(all) enum Now {
  Given(@plan.Cells)
  /// These columns he may not see, so none is given. For the troubles, never for the caller.
  OnlyId(Array[String])
}

///|
/// The columns of a row that a replay hands back, by the policies as they are at this moment. One
/// statement without a lock brings the caller, the row and all the policies ask. Not to be called
/// in a dispatch that has written something. What goes on record is written in the same transaction.
pub async fn gives_now(
  tx : &@driver.TransactionConn,
  env : @run.Env,
  tables : @land.Tables,
  by : @plan.ByPlan,
  row : @plan.RowKey,
  columns : Array[String],
  act~ : String,
  now~ : Int64,
) -> Now raise @run.Stop {
  raise Broken("not written yet")
}

///|
/// Which of these columns no policy gives this kind of caller: asked when the application is
/// opened. Empty when a replay may hand all of them back.
pub fn may_replay(
  program : @plan.Program,
  who : @plan.WhoPlan,
  entity : String,
  columns : Array[String],
) -> Array[String] {
  abort("not written yet")
}

///|
/// What a query has brought: its shows in their order, for each row.
#derive(Eq, Debug)
pub(all) struct Page {
  rows : Array[Seen]
  /// Where the next page starts; none where this was the last.
  next : String?
}

///|
#derive(Eq, Debug)
pub(all) struct Seen {
  id : String
  version : Int32
  shows : Array[Shown]
}

///|
#derive(Eq, Debug)
pub(all) enum Shown {
  Value(@plan.Value)
  Hidden
}

///|
/// Runs a query in a transaction of its own, of one statement. It never goes through the engine and
/// writes no event. Where a column is kept on record, the record is written in the same
/// transaction, and the page is handed over only after that has committed.
pub async fn ask(
  env : @run.Env,
  tables : @land.Tables,
  by : @plan.ByPlan,
  query : @plan.QueryPlan,
  args : @plan.Cells,
  after~ : String?,
) -> Page raise @run.Stop {
  raise Broken("not written yet")
}

///|
/// Somebody has looked at what is kept on record: what is written into the accesses.
#derive(Eq, Debug)
pub(all) struct Look {
  by : Array[@land.Owner]
  row : @plan.RowKey
  columns : Array[String]
  /// The query or the interaction.
  act : String
  at : Int64
}

///|
/// The same within a transaction of the application, which sees what that has written. The page is
/// in the hands of the application before anything has committed, so the looks are handed over too:
/// if the transaction is rolled back, whoever opened it writes them down in another.
pub async fn ask_in(
  tx : &@driver.TransactionConn,
  env : @run.Env,
  tables : @land.Tables,
  by : @plan.ByPlan,
  query : @plan.QueryPlan,
  args : @plan.Cells,
) -> (Page, Array[Look]) raise @run.Stop {
  raise Broken("not written yet")
}

///|
pub async fn keep_looks(
  tx : &@driver.TransactionConn,
  tables : @land.Tables,
  looks : Array[Look],
) -> Unit raise @run.Stop {
  raise Broken("not written yet")
}

///|
/// How many there are, up to `at_most` of the query.
pub async fn count(
  env : @run.Env,
  tables : @land.Tables,
  by : @plan.ByPlan,
  query : @plan.QueryPlan,
  args : @plan.Cells,
) -> Int32 raise @run.Stop {
  raise Broken("not written yet")
}

///|
/// The content of a large object, asked again whether he may see the column it stands in.
pub async fn content(
  env : @run.Env,
  tables : @land.Tables,
  by : @plan.ByPlan,
  row : @plan.RowKey,
  column : String,
) -> Bytes raise @run.Stop {
  raise Broken("not written yet")
}

///|
/// Wakes whoever waits in this process. One of them for an engine.
pub struct Bells {
  priv hung : Map[Int32, Bell]
  priv mut next : Int32
}

///|
/// What one waiter has hung up. A ring between hanging it and waiting is not lost: the next wait
/// returns at once.
pub struct Bell {
  priv entities : Array[String]
  priv mut rung : Bool
}

///|
pub fn Bells::new() -> Bells {
  { hung: Map([]), next: 0, }
}

///|
/// Called by the outer layer of the engine once the database has committed, for a transaction of the
/// application once and for all of it. Never for one that was rolled back.
pub fn Bells::ring(self : Bells, changed : Array[String]) -> Unit {
  abort("not written yet")
}

///|
/// Hangs a bell for these entities. It is hung before the first look, so that nothing committed
/// after that look goes unheard.
pub fn Bells::hang(self : Bells, entities : Array[String]) -> Bell {
  abort("not written yet")
}

///|
/// Returns when it has rung since the last time, or when so many milliseconds have passed: what
/// another process has committed is heard by nobody here.
pub async fn Bell::wait(self : Bell, within~ : Int64) -> Unit {
  raise @run.Broken("not written yet")
}

///|
pub fn Bells::take_down(self : Bells, bell : Bell) -> Unit {
  abort("not written yet")
}

///|
#derive(Eq, Debug)
pub(all) enum Waited {
  Ready(Seen)
  /// It has not come to anything yet, which says nothing of whether it will.
  NotYet(Seen)
  /// He sees no such row.
  NotThere
}

///|
/// Hangs a bell, asks the query, and as long as the row has not come to what is waited for waits
/// and asks again, each time in a transaction of its own and with everything made sure of anew. It
/// holds no transaction while it waits.
pub async fn wait(
  env : @run.Env,
  tables : @land.Tables,
  bells : Bells,
  by : @plan.ByPlan,
  wait : @plan.WaitPlan,
  args : @plan.Cells,
  within~ : Int64,
) -> Waited raise @run.Stop {
  raise Broken("not written yet")
}
