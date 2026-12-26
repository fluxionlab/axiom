///|
/// The row, with what `columns` names as it was when it was born, whatever has become of it since. Of
/// personal data and of secrets that is not kept: there the row counts as it is now.
pub async fn as_born(
  tx : &@driver.TransactionConn,
  tables : Tables,
  row : @plan.Stored,
  columns : Array[String],
) -> @plan.Cells raise @run.Stop {
  let writer : Writer = { tables, tx, }
  let cells = row.cells.copy()
  let known = tables.table(row.key.entity).born_as
  let wanted = columns.filter(c => known.contains(c))
  guard !wanted.is_empty() else { return cells }
  guard writer.query(
      "SELECT \{@names.own(BornAs)} FROM \{@names.table(row.key.entity)} WHERE \"id\" = \{writer.word(1)}",
      [Text(row.key.id)],
    )
    is [found] else {
    raise not_as_kept()
  }
  let then = unkept_cells(json_in(found.get_at(0)))
  for name in wanted {
    guard then.get(name) is Some(value) else { raise not_as_kept() }
    cells[name] = value
  }
  cells
}
