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
  if admission_beside(tx, env, tables, by, who, now~).refused is Some(why) {
    raise why
  }
}

///|
/// Whether he may, and what there is of what he asks for.
pub(all) struct Beside {
  /// Why he may not.
  refused : @run.Stop?
  /// What came of it when the same was asked for with this key before. It is of the same moment as the answer
  /// whether he may. `None`: nothing was asked of the database, and nobody has looked.
  past : @land.PastAnswer??
}

///|
/// `admit`, and in the same statement what came of `once_key`.
pub async fn admission_beside(
  tx : &@driver.TransactionConn,
  env : @run.Env,
  tables : @land.Tables,
  by : @plan.ByPlan,
  who : @plan.WhoPlan,
  now~ : Int64,
  once_key? : String,
) -> Beside raise @run.Stop {
  let at = who.name
  greet(by, now, at) catch {
    Refused(_, ..) as why => return { refused: Some(why), past: None, }
    error => raise error
  }
  let print = Print::new(env, tables, by, now)
  let kind = print.enter(who)
  if by.layers.is_empty() {
    if kind is None {
      return {
        refused: Some(Refused(nobody_for(by), at~, about=None)),
        past: None,
      }
    }
    // Nothing is asked of one who has no row.
    return { refused: None, past: None, }
  }
  let kinds = match kind {
    Some((why, _)) => [why]
    // Whether he is who he says comes before whether he may.
    None => []
  }
  let him = print.me()
  let shown = print.of_him()
  let from = shown.length()
  let beside = match once_key {
    Some(key) => {
      shown.append(@land.answer_columns("e"))
      " LEFT JOIN \{@names.kernel_table(Event)} e ON e.\"once_key\" = \{print.bind("once key", Text(0, 0), Text(key))}"
    }
    None => ""
  }
  let (sql, binds) = print.finished(
    "WITH \{him}\nSELECT \{shown.join(", ")} FROM _me\{beside}",
  )
  let rows = tx.query(sql, binds) catch { e => raise tables.stop_of(e) }
  guard rows is [row] else {
    raise Broken("it has not come back whether he may")
  }
  let past = match once_key {
    Some(_) => Some(@land.answer_in(row, from))
    None => None
  }
  judge(row, by, print.whys, kinds, at) catch {
    Refused(_, ..) as why => return { refused: Some(why), past, }
    error => raise error
  }
  { refused: None, past, }
}
