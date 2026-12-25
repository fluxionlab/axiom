///|
/// The cells a row had when it was born. Each event says which one has changed the row before it, so
/// that the changes can be gone back over; only what `columns` names is wanted. Of what is personal or secret it is only on record that it
/// has changed: there the row counts as it is now.
pub async fn as_born(
  tx : &@driver.TransactionConn,
  tables : Tables,
  row : @plan.Stored,
  columns : Array[String],
) -> @plan.Cells raise @run.Stop {
  let writer : Writer = { tables, tx, }
  let cells = row.cells.copy()
  guard !columns.is_empty() else { return cells }
  let mut event = row.event
  for _ in 0..<row.version {
    guard writer.query(
        "SELECT \"changes\" FROM \{@names.kernel_table(Event)} WHERE \"id\" = \{writer.word(1)}",
        [Text(event)],
      )
      is [found] &&
      json_in(found.get("changes")) is Array(lines) else {
      raise not_as_kept()
    }
    let mut line : Map[String, Json]? = None
    for one in lines {
      if one is Object(one) &&
        one.get("entity") == Some(Json::string(row.key.entity)) &&
        one.get("id") == Some(Json::string(row.key.id)) {
        line = Some(one)
      }
    }
    guard line is Some(line) && line.get("columns") is Some(Object(columns)) else {
      raise not_as_kept()
    }
    for name, both in columns {
      if both is Array([then, ..]) && columns.contains(name) {
        cells[name] = unkept(then)
      }
    }
    match line.get("before") {
      Some(String(before)) => event = before
      _ => break
    }
  }
  cells
}
