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

///|
/// When that was received which put these rows there: each with the moment it was born. It is told by the event of
/// that moment that names the row. Whoever has a row that no event has put there, for somebody wrote it into the
/// table by himself, has it as received when it was born.
pub async fn received_of_births(
  tx : &@driver.TransactionConn,
  tables : Tables,
  entity : String,
  rows : Array[(String, Int64)],
) -> Map[String, Int64] raise @run.Stop {
  let writer : Writer = { tables, tx, }
  let events = @names.kernel_table(Event)
  let moments : Map[Int64, Map[String, Unit]] = Map([])
  for row in rows {
    moments.get_or_init(row.1, () => Map([]))[row.0] = ()
  }
  let all = moments.keys().collect()
  let out : Map[String, Int64] = Map([])
  for from = 0; from < all.length(); from = from + Most {
    let part = all[from:(from + Most).min(all.length())]
    let found = writer.query(
      "SELECT \"done_at\", \"received_at\", \"born\" FROM \{events} WHERE \"done_at\" IN (\{part.mapi((i, _) => tables.parameter(Int, 1 + i)).join(", ")})",
      part.map(at => @driver.SqlValue::Int(at)),
    )
    for event in found {
      guard moments.get(number_in(event.get_at(0))) is Some(ids) else {
        continue
      }
      let received = number_in(event.get_at(1))
      for one in layers_in(json_in(event.get_at(2))) {
        if one.kind == entity && ids.contains(one.id) {
          out[one.id] = received
        }
      }
    }
  }
  let without = rows.filter(row => !out.contains(row.0))
  guard without is [_, ..] else { return out }
  // The event of a first version is the one that has put it there. A later one says nothing of that, so there it is
  // asked whether anything was done at the moment it was born.
  for part in writer.parts(without.map(row => row.0), 1) {
    let known = writer.query(
      "SELECT r.\"id\" FROM \{@names.table(entity)} r JOIN \{events} e ON e.\"id\" = r.\{@names.own(LastEvent)} WHERE r.\"id\" IN (\{part.0}) AND (r.\{@names.own(Version)} = 1 OR EXISTS (SELECT 1 FROM \{events} a WHERE a.\"done_at\" = r.\{@names.own(Born)}))",
      part.1,
    )
    if known is [row, ..] {
      raise Broken(
        "\{entity} \{text_in(row.get_at(0))}: no event says that it has put it there",
      )
    }
  }
  for row in without {
    out[row.0] = row.1
  }
  out
}
