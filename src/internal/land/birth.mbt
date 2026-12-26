///|
/// What a row was when it was born, whatever has become of it since.
pub struct Birth {
  /// The moment of the dispatch that put it there.
  at : Int64
  priv then : @plan.Cells
  priv known : Array[String]
}

///|
/// How these rows were born. One that is not there is not among them; of an entity with a key that `replays`
/// alone.
pub async fn births_of(
  tx : &@driver.TransactionConn,
  tables : Tables,
  entity : String,
  ids : Array[String],
) -> Map[String, Birth] raise @run.Stop {
  let writer : Writer = { tables, tx, }
  let table = tables.table(entity)
  if !table.born {
    raise Broken("it is not kept when a row of \{entity} was born")
  }
  let known = table.born_as
  let columns = if known is [] { "" } else { ", \{@names.own(BornAs)}" }
  let out : Map[String, Birth] = Map([])
  for part in writer.parts(ids, 1) {
    let rows = writer.query(
      "SELECT \"id\", \{@names.own(Born)}\{columns} FROM \{@names.table(entity)} WHERE \"id\" IN (\{part.0})",
      part.1,
    )
    for row in rows {
      guard row.get_at(1) is Some(Int(at)) else { continue }
      let then = if known is [] {
        Map([])
      } else {
        unkept_cells(json_in(row.get_at(2)))
      }
      out[text_in(row.get_at(0))] = { at, then, known, }
    }
  }
  out
}

///|
/// The row, with what `columns` names as it was then. Of personal data and of secrets that is not kept: there
/// the row counts as it is now.
pub fn Birth::cells(
  self : Birth,
  row : @plan.Stored,
  columns : Array[String],
) -> @plan.Cells raise @run.Stop {
  let cells = row.cells.copy()
  for name in columns {
    guard self.known.contains(name) else { continue }
    guard self.then.get(name) is Some(value) else { raise not_as_kept() }
    cells[name] = value
  }
  cells
}
