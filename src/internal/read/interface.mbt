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
  ignore(tables)
  if after is Some(_) {
    raise not_yet("the page after another")
  }
  let looked = Site::of(env).look(by, query, args, until=None)
  if looked.more {
    raise not_yet("the page after another")
  }
  { rows: looked.rows.map(r => r.0), next: None, }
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
