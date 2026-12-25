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
  let at = who.name
  greet(by, now, at)
  let print = Print::new(env, tables, by, now)
  let kind = print.enter(who)
  if by.layers.is_empty() {
    if kind is None {
      raise Refused(nobody_for(by), at~, about=None)
    }
    // Nothing is asked of one who has no row.
    return
  }
  let kinds = match kind {
    Some((why, _)) => [why]
    // Whether he is who he says comes before whether he may.
    None => []
  }
  let cols = ["_me._admit", ..print.whys.map(w => "_me.\{w.name}")]
  let (sql, binds) = print.finished(
    "WITH \{print.me()}\nSELECT \{cols.join(", ")} FROM _me",
  )
  let rows = tx.query(sql, binds) catch { e => raise tables.stop_of(e) }
  guard rows is [row] else {
    raise Broken("it has not come back whether he may")
  }
  judge(row, by, print.whys, kinds, at)
}
