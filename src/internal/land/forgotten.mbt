// What comes of somebody after he was erased. It may come from a rule, a decision, an answer or a
// report: here is the one place that all of it goes through, and nothing of his is written.

///|
/// A cell that is written with something of somebody's.
priv struct HisCell {
  row : @plan.RowKey
  column : String
  owner : Owner
}

///|
fn Write::parts(self : Write) -> (@plan.RowKey, @plan.Cells?, @plan.Cells?) {
  match self {
    Born(row, now~, ..) => (row, None, Some(now))
    Changed(row, was~, now~, ..) => (row, Some(was), Some(now))
    Removed(row, was~, ..) => (row, Some(was), None)
  }
}

///|
/// The writes, with `Gone` wherever one would put down something of somebody who has been erased, now or
/// before. The rows are born and changed all the same.
///
/// Whoever writes something of his holds him, and whoever erases him does too: so nobody is erased
/// between the question and the commit.
async fn Writer::without_the_erased(
  self : Writer,
  landing : Landing,
  holds : Holds,
  unchecked : Bool,
) -> Array[Write] raise @run.Stop {
  let there : Map[@plan.RowKey, @plan.Cells?] = Map([])
  for w in landing.writes {
    let (row, _, now) = w.parts()
    there[row] = now
  }
  let his = self.his_cells(landing.writes, there)
  let asked : Map[Owner, Bool] = Map([])
  for one in his {
    let row : @plan.RowKey = { entity: one.owner.kind, id: one.owner.id, }
    // Whether one who is written himself is held is asked of every row that is.
    if !unchecked &&
      !asked.contains(one.owner) &&
      !there.contains(row) &&
      (holds.row)(row) is None {
      raise Broken(
        "writes what is not held: \{row.entity} \{row.id}, whose \{one.row.entity}.\{one.column} is",
      )
    }
    asked[one.owner] = landing.erased.contains(one.owner)
  }
  self.look_for_erased(asked)
  let gone : Map[@plan.RowKey, @plan.Cells] = Map([])
  for one in his {
    if asked[one.owner] && there[one.row] is Some(now) {
      put_among(gone, one.row, one.column, now[one.column])
    }
  }
  if gone.is_empty() {
    return landing.writes
  }
  self.tables.copies_of(landing.writes, there, gone)
  landing.writes.map(w => {
    guard gone.get(w.parts().0) is Some(columns) else { return w }
    let without = (cells : @plan.Cells) => {
      let out = cells.copy()
      for c, _ in columns {
        out[c] = Gone
      }
      out
    }
    // What nobody else has written here goes because he was erased.
    let told = (by : Origins) => {
      let cells = by.cells.copy()
      for c, _ in columns {
        if !cells.contains(c) {
          cells[c] = [by_erasing]
        }
      }
      { ..by, cells, }
    }
    match w {
      Born(row, now~, by~) => Born(row, now=without(now), by=told(by))
      Changed(row, was~, now~, adds~, by~) => {
        let adds = adds.copy()
        for c, _ in columns {
          adds.remove(c)
        }
        Changed(row, was~, now=without(now), adds~, by=told(by))
      }
      Removed(_) => w
    }
  })
}

///|
/// The cells that would be written with a value of somebody's, each with everybody it is of. What
/// stood there before is not among them, unless the row is somebody else's from now on.
async fn Writer::his_cells(
  self : Writer,
  writes : Array[Write],
  there : Map[@plan.RowKey, @plan.Cells?],
) -> Array[HisCell] raise @run.Stop {
  let ways : Array[(@plan.RowKey, String, @plan.OwnerPlan)] = []
  for w in writes {
    let (row, was, now) = w.parts()
    guard now is Some(now) &&
      self.tables.program.entity(row.entity) is Some(entity) else {
      continue
    }
    for c in entity.columns {
      guard now.get(c.name) is Some(value) && !(value is (Null | Gone)) else {
        continue
      }
      for whose in c.owners {
        if whose.shared {
          continue
        }
        let first = match whose.path.hops {
          [hop, ..] => hop.via
          [] => whose.path.column
        }
        if was is Some(was) &&
          was.get(c.name) is Some(old) &&
          same(c.ty, old, value) &&
          was.get(first) == now.get(first) {
          continue
        }
        ways.push((row, c.name, whose))
      }
    }
  }
  let known : Map[(@plan.RowKey, String), @plan.Value] = Map([])
  self.cells_ahead(ways.map(way => (way.0, way.2.path)), there, known)
  let out = []
  for way in ways {
    let (row, column, whose) = way
    if self.walk(row, whose.path, there, known) is Some(id) {
      out.push({ row, column, owner: { kind: whose.to, id, }, })
    }
  }
  out
}

///|
/// Reads into `known` whatever these paths go through, for all of them at once: those of one column with one
/// statement, and one step farther each time, until nobody has farther to go.
async fn Writer::cells_ahead(
  self : Writer,
  ways : Array[(@plan.RowKey, @plan.Path)],
  there : Map[@plan.RowKey, @plan.Cells?],
  known : Map[(@plan.RowKey, String), @plan.Value],
) -> Unit raise @run.Stop {
  for ;; {
    let wanted : Map[(String, String), Map[String, Unit]] = Map([])
    for way in ways {
      if not_known(way.0, way.1, there, known) is Some((row, column)) {
        wanted.get_or_init((row.entity, column), () => Map([]))[row.id] = ()
      }
    }
    if wanted.is_empty() {
      return
    }
    for at, ids in wanted {
      let (entity, column) = at
      guard self.tables.table(entity).column(column) is Some(c) else {
        raise Broken("\{entity}.\{column} is not kept")
      }
      let ids = ids.keys().collect()
      for id in ids {
        known[({ entity, id, }, column)] = Null
      }
      for part in self.parts(ids, 1) {
        let found = self.query(
          "SELECT \"id\", \{@names.column(column)} FROM \{@names.table(entity)} WHERE \"id\" IN (\{part.0})",
          part.1,
        )
        for one in found {
          guard one.get_at(1) is Some(v) else { continue }
          known[({ entity, id: text_in(one.get_at(0)), }, column)] = self.tables.value(
            c.ty,
            v,
          )
        }
      }
    }
  }
}

///|
/// The first cell on the way that is neither among the rows that are written nor known yet; none where the
/// way can be gone to its end, or ends before.
fn not_known(
  row : @plan.RowKey,
  path : @plan.Path,
  there : Map[@plan.RowKey, @plan.Cells?],
  known : Map[(@plan.RowKey, String), @plan.Value],
) -> (@plan.RowKey, String)? {
  let mut at = row
  for hop in path.hops {
    let value : @plan.Value = match there.get(at) {
      _ if hop.via == "id" => Text(at.id)
      Some(cells) => cells.bind(c => c.get(hop.via)).unwrap_or(Null)
      None =>
        match known.get((at, hop.via)) {
          Some(value) => value
          None => return Some((at, hop.via))
        }
    }
    guard value is Text(id) else { return None }
    at = { entity: hop.to, id, }
  }
  if path.column == "id" ||
    there.contains(at) ||
    known.contains((at, path.column)) {
    None
  } else {
    Some((at, path.column))
  }
}

///|
/// The id at the end of the path, by the rows as they are after this dispatch.
async fn Writer::walk(
  self : Writer,
  row : @plan.RowKey,
  path : @plan.Path,
  there : Map[@plan.RowKey, @plan.Cells?],
  known : Map[(@plan.RowKey, String), @plan.Value],
) -> String? raise @run.Stop {
  let mut at = row
  for hop in path.hops {
    guard self.cell(at, hop.via, there, known) is Text(id) else { return None }
    at = { entity: hop.to, id, }
  }
  match self.cell(at, path.column, there, known) {
    Text(id) => Some(id)
    _ => None
  }
}

///|
async fn Writer::cell(
  self : Writer,
  row : @plan.RowKey,
  column : String,
  there : Map[@plan.RowKey, @plan.Cells?],
  known : Map[(@plan.RowKey, String), @plan.Value],
) -> @plan.Value raise @run.Stop {
  if column == "id" {
    return Text(row.id)
  }
  if there.get(row) is Some(cells) {
    return cells.bind(c => c.get(column)).unwrap_or(Null)
  }
  if known.get((row, column)) is Some(value) {
    return value
  }
  guard self.tables.table(row.entity).column(column) is Some(c) else {
    raise Broken("\{row.entity}.\{column} is not kept")
  }
  let found = self.query(
    "SELECT \{@names.column(column)} FROM \{@names.table(row.entity)} WHERE \"id\" = \{self.word(1)}",
    [Text(row.id)],
  )
  let value = match found {
    [one] if one.get_at(0) is Some(v) => self.tables.value(c.ty, v)
    _ => Null
  }
  known[(row, column)] = value
  value
}

///|
/// Tells of each who is not known to be erased whether he is.
async fn Writer::look_for_erased(
  self : Writer,
  asked : Map[Owner, Bool],
) -> Unit raise @run.Stop {
  let kinds : Map[String, Array[String]] = Map([])
  for owner, erased in asked {
    if !erased {
      match kinds.get(owner.kind) {
        Some(all) => all.push(owner.id)
        None => kinds[owner.kind] = [owner.id]
      }
    }
  }
  for kind, ids in kinds {
    for part in self.parts(ids, 2) {
      let found = self.ids(
        "SELECT \"id\" FROM \{@names.kernel_table(Erasing)} WHERE \"who\" = \{self.word(1)} AND \"id\" IN (\{part.0})",
        [Text(kind), ..part.1],
      )
      for id in found {
        asked[{ kind, id, }] = true
      }
    }
  }
}

///|
fn put_among(
  gone : Map[@plan.RowKey, @plan.Cells],
  row : @plan.RowKey,
  column : String,
  value : @plan.Value,
) -> Unit {
  match gone.get(row) {
    Some(cells) => cells[column] = value
    None => gone[row] = Map([(column, value)])
  }
}

///|
/// Adds the cells that were worked out from one of these: the end of a text, and the first or the last
/// value of the rows below. They have no owner of their own.
fn Tables::copies_of(
  self : Tables,
  writes : Array[Write],
  there : Map[@plan.RowKey, @plan.Cells?],
  gone : Map[@plan.RowKey, @plan.Cells],
) -> Unit {
  let before : Map[@plan.RowKey, @plan.Cells] = Map([])
  for w in writes {
    if w is Changed(row, was~, ..) {
      before[row] = was
    }
  }
  // What is found is looked at in its turn: the last of the last.
  let next = gone.keys().collect()
  while next.pop() is Some(row) {
    guard there.get(row) is Some(Some(now)) &&
      gone.get(row) is Some(cells) &&
      self.program.entity(row.entity) is Some(entity) else {
      continue
    }
    for c in entity.columns {
      if c.how is Tail(of, _) && cells.contains(of) {
        put_among(gone, row, c.name, now.get(c.name).unwrap_or(Null))
      }
    }
    for d in self.program.derived {
      guard d.source == row.entity &&
        d.formula is (Latest(value=from, ..) | Earliest(value=from, ..)) &&
        now.get(d.by) is Some(Text(id)) else {
        continue
      }
      let host : @plan.RowKey = { entity: d.entity, id, }
      guard there.get(host) is Some(Some(host_now)) &&
        host_now.get(d.column) is Some(value) &&
        !(value is (Null | Gone)) &&
        !(before.get(host) is Some(was) && was.get(d.column) == Some(value)) &&
        copied_from(from, cells, value) &&
        !(gone.get(host) is Some(already) && already.contains(d.column)) else {
        continue
      }
      put_among(gone, host, d.column, value)
      next.push(host)
    }
  }
}

///|
/// Whether this value comes from one of the cells that are gone. Where it is not simply that of one
/// column nobody can tell, so it does.
fn copied_from(
  from : @plan.Ast,
  cells : @plan.Cells,
  value : @plan.Value,
) -> Bool {
  if from is Cell(_, { hops: [], column, .. }) {
    return cells.get(column) == Some(value)
  }
  from.own_columns(Line).iter().any(column => cells.contains(column))
}
