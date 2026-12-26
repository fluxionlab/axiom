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
/// Whose the personal data are that a dispatch writes, and which of them have been erased. Whoever puts a
/// dispatch together has it told before the totals and the checks are over: they go by the rows as they are kept.
pub struct Whose {
  priv asked : Map[Owner, Bool]
  /// What was read on the way to them. They are held until the commit, so it need not be read again.
  priv known : Map[(@plan.RowKey, String), @plan.Value]
  /// Who had been erased before this dispatch, of all that were asked for.
  priv before : Map[Owner, Bool]
}

///|
/// Of nobody: nothing personal is written.
pub fn Whose::nobody() -> Whose {
  { asked: Map([]), known: Map([]), before: Map([]), }
}

///|
/// Of each row that is there in the end, what is in it.
fn left_by(writes : Array[Write]) -> Map[@plan.RowKey, @plan.Cells?] {
  let there : Map[@plan.RowKey, @plan.Cells?] = Map([])
  for w in writes {
    let (row, _, now) = w.parts()
    there[row] = now
  }
  there
}

///|
/// The columns of each row that would put down something of somebody who has been erased, now or before.
async fn Writer::of_the_erased(
  self : Writer,
  writes : Array[Write],
  erased : Array[Owner],
  told : Whose,
) -> (Whose, Map[@plan.RowKey, Array[String]]) raise @run.Stop {
  let whose : Whose = { ..told, asked: Map([]), }
  let his = self.his_cells(writes, left_by(writes), whose.known)
  self.look_for_erased(
    his.map(one => one.owner).filter(owner => !erased.contains(owner)),
    whose.before,
  )
  for one in his {
    whose.asked[one.owner] = erased.contains(one.owner) ||
      whose.before.get(one.owner) == Some(true)
  }
  let gone : Map[@plan.RowKey, Array[String]] = Map([])
  for one in his {
    if whose.asked[one.owner] {
      let columns = gone.get_or_init(one.row, () => [])
      if !columns.contains(one.column) {
        columns.push(one.column)
      }
    }
  }
  (whose, gone)
}

///|
/// Nothing is written of somebody who has been erased: whoever has put the dispatch together has taken it
/// out. Here it is made sure of, by what he was told and with no question to the database.
///
/// Whoever writes something of his holds him, and whoever erases him does too: so nobody is erased
/// between the question and the commit.
async fn Writer::nothing_of_the_erased(
  self : Writer,
  landing : Landing,
  holds : Holds,
  unchecked : Bool,
) -> Unit raise @run.Stop {
  let there = left_by(landing.writes)
  for one in self.his_cells(landing.writes, there, landing.whose.known) {
    let row : @plan.RowKey = { entity: one.owner.kind, id: one.owner.id, }
    let whose = "\{row.entity} \{row.id}, whose \{one.row.entity}.\{one.column} is"
    // Whether one who is written himself is held is asked of every row that is.
    if !unchecked && !there.contains(row) && (holds.row)(row) is None {
      raise Broken("writes what is not held: \{whose}")
    }
    guard landing.whose.asked.get(one.owner) is Some(erased) else {
      raise Broken("nobody has asked for \{whose}")
    }
    if erased || landing.erased.contains(one.owner) {
      raise Broken("writes something of one who has been erased: \{whose}")
    }
  }
}

///|
/// The cells that would be written with a value of somebody's, each with the way to everybody it is of. What
/// stood there before is not among them, unless the row is somebody else's from now on.
fn Writer::ways(
  self : Writer,
  writes : Array[Write],
) -> Array[(@plan.RowKey, String, @plan.OwnerPlan)] {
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
  ways
}

///|
/// The same, each with whom it is of.
async fn Writer::his_cells(
  self : Writer,
  writes : Array[Write],
  there : Map[@plan.RowKey, @plan.Cells?],
  known : Map[(@plan.RowKey, String), @plan.Value],
) -> Array[HisCell] raise @run.Stop {
  let ways = self.ways(writes)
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
/// Finds out for all of these at once what `of_the_erased` would ask for each: whoever gives it `told` then is
/// answered without a question. They are states one dispatch goes through. Only the first column of a way, the
/// one of the row itself, can become another while it does; from there on it goes by what never changes, and is
/// the same in each state that has the row.
async fn Writer::tell_ahead(
  self : Writer,
  states : Array[Array[Write]],
  told : Whose,
) -> Unit raise @run.Stop {
  let there : Map[@plan.RowKey, @plan.Cells?] = Map([])
  let ways : Map[(@plan.RowKey, String, String), @plan.Path] = Map([])
  let owners = []
  for writes in states {
    for w in writes {
      if w.parts() is (row, _, Some(now)) {
        there[row] = Some(now)
      }
    }
    for way in self.ways(writes) {
      let (row, _, { path, to, .. }) = way
      guard there.get(row) is Some(Some(cells)) else { continue }
      let first = (column : String) => {
        if column == "id" {
          Some(@plan.Value::Text(row.id))
        } else {
          cells.get(column)
        }
      }
      match path.hops {
        [] =>
          if first(path.column) is Some(Text(id)) {
            owners.push(Owner::{ kind: to, id, })
          }
        [hop, .. rest] =>
          if first(hop.via) is Some(Text(id)) {
            let hops = rest.to_owned()
            let by = hops.map(h => h.via).join(".") + "." + path.column
            ways[({ entity: hop.to, id, }, by, to)] = { ..path, hops, }
          }
      }
    }
  }
  let ways = ways.to_array()
  self.cells_ahead(ways.map(way => (way.0.0, way.1)), there, told.known)
  for way in ways {
    if self.walk(way.0.0, way.1, there, told.known) is Some(id) {
      owners.push({ kind: way.0.2, id, })
    }
  }
  self.look_for_erased(owners, told.before)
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
/// Tells of each of whom it is not known yet whether he has been erased.
async fn Writer::look_for_erased(
  self : Writer,
  owners : Array[Owner],
  known : Map[Owner, Bool],
) -> Unit raise @run.Stop {
  let kinds : Map[String, Array[String]] = Map([])
  for owner in owners {
    if !known.contains(owner) {
      known[owner] = false
      kinds.get_or_init(owner.kind, () => []).push(owner.id)
    }
  }
  for kind, ids in kinds {
    for part in self.parts(ids, 2) {
      let found = self.ids(
        "SELECT \"id\" FROM \{@names.kernel_table(Erasing)} WHERE \"who\" = \{self.word(1)} AND \"id\" IN (\{part.0})",
        [Text(kind), ..part.1],
      )
      for id in found {
        known[{ kind, id, }] = true
      }
    }
  }
}
