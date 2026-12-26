///|
/// What somebody can have asked about, or written.
#derive(Eq, Hash)
priv enum Place {
  /// Whether the row is there.
  There(@plan.RowKey)
  Cell(@plan.RowKey, String)
  /// Which row has this key: the entity, the place of the key, and its name.
  Key(String, Int32, String)
  /// The next number of a group: the entity, the column, and the group. Every birth that is given one
  /// goes by it and changes it.
  Next(String, String, String)
}

///|
/// For errors: no value stands in it, only which place it is.
fn Place::text(self : Place) -> String {
  match self {
    There(row) => "\{row.entity} \{row.id}"
    Cell(row, column) => "\{row.entity} \{row.id}.\{column}"
    Key(entity, key, _) => "the \{entity} with key \{key}"
    Next(entity, column, _) => "the next number of \{entity}.\{column}"
  }
}

///|
/// The rows of an entity that point at one with this column.
#derive(Eq, Hash)
priv struct Children {
  entity : String
  column : String
  of : String
}

///|
/// The rows a dispatch works with: as the database has them, and over that what the dispatch has
/// done so far. Nothing of it is written before all is done.
priv struct Store {
  tables : @land.Tables
  program : @plan.Program
  /// None where the row is not there.
  base : Map[@plan.RowKey, @plan.Stored?]
  sets : Map[Children, Array[String]]
  /// The same, to ask whether one is among them.
  members : Map[Children, (Array[String], Map[String, Unit])]
  keyed : Map[String, Array[String]]
  /// Those that stand first in the line a column is taken from, by the place of the column and the
  /// host: how many were asked for, and which there are.
  firsts : Map[(Int32, String), (Int32, Array[String])]
  /// What was asked to get those.
  asked_keys : Map[String, (String, Int32, @plan.Cells)]
  /// Of a line all of whose rows were read: them, and those that stand in it in their order.
  ordered : Map[(Int32, String), (Array[String], Array[String])]
  /// Every row the dispatch has changed, put there or taken away.
  now : Touched
  /// What was asked for and is not here yet.
  lacks : Lacks
}

///|
priv struct Lacks {
  rows : Map[@plan.RowKey, Unit]
  sets : Map[Children, Unit]
  keys : Map[String, (String, Int32, @plan.Cells)]
  firsts : Map[(Int32, String), Int32]
}

///|
fn Store::new(tables : @land.Tables, program : @plan.Program) -> Store {
  {
    tables,
    program,
    base: Map([]),
    sets: Map([]),
    members: Map([]),
    keyed: Map([]),
    firsts: Map([]),
    asked_keys: Map([]),
    ordered: Map([]),
    now: Touched::new(),
    lacks: { rows: Map([]), sets: Map([]), keys: Map([]), firsts: Map([]), },
  }
}

///|
/// As the database has it, and nothing done yet. What is read is read for both.
fn Store::anew(self : Store) -> Store {
  { ..self, now: Touched::new(), }
}

///|
/// The one reading after the locks: all that was read before them is forgotten, and whoever asks
/// from now on is answered by statements that began after the last lock was given.
fn Store::forget(self : Store) -> Unit {
  self.base.clear()
  self.sets.clear()
  self.members.clear()
  self.keyed.clear()
  self.firsts.clear()
  self.asked_keys.clear()
  self.ordered.clear()
  self.lacks.none()
}

///|
fn Lacks::none(self : Lacks) -> Unit {
  self.rows.clear()
  self.sets.clear()
  self.keys.clear()
  self.firsts.clear()
}

///|
fn Lacks::is_empty(self : Lacks) -> Bool {
  self.rows.is_empty() &&
  self.sets.is_empty() &&
  self.keys.is_empty() &&
  self.firsts.is_empty()
}

///|
/// As the database has it.
fn Store::before(
  self : Store,
  row : @plan.RowKey,
) -> @plan.Stored? raise @eval.Short {
  match self.base.get(row) {
    Some(found) => found
    None => {
      self.lacks.rows[row] = ()
      raise NotRead(Host, [])
    }
  }
}

///|
/// As it is at this point of the dispatch.
fn Store::get(
  self : Store,
  row : @plan.RowKey,
) -> @plan.Stored? raise @eval.Short {
  match self.now.get(row) {
    Some(found) => found
    None => self.before(row)
  }
}

///|
/// What is known of the cells of a row: as it is at this point, and as the database has it, for some look at
/// it so. One that is none stands for a row that was not read.
fn Store::known(self : Store, row : @plan.RowKey) -> Array[@plan.Cells?] {
  match (self.now.get(row), self.base.get(row)) {
    (None, None) => [None]
    (now, base) =>
      [now, base].filter_map(found => {
        match found {
          Some(Some(row)) => Some(Some(row.cells))
          _ => None
        }
      })
  }
}

///|
/// The ids of those that point at it at this point: those the database has by their ids, then those
/// the dispatch has put there, in that order.
fn Store::children(
  self : Store,
  set : Children,
) -> Array[String] raise @eval.Short {
  guard self.sets.get(set) is Some(ids) else {
    self.lacks.sets[set] = ()
    raise NotRead(Host, [])
  }
  let points = (row : @plan.Stored) => {
    row.cells.get(set.column) == Some(Text(set.of))
  }
  let out = ids.filter(id => {
    match self.now.get({ entity: set.entity, id, }) {
      Some(Some(row)) => points(row)
      Some(None) => false
      None => true
    }
  })
  for one in self.now.with_these(set.entity, [(set.column, Text(set.of))]) {
    let (key, row) = one
    if points(row) && !self.among(set, ids, key.id) {
      out.push(key.id)
    }
  }
  out
}

///|
/// Whether it is one of those of the set that the database has.
fn Store::among(
  self : Store,
  set : Children,
  ids : Array[String],
  id : String,
) -> Bool {
  if self.members.get(set) is Some((of, members)) && physical_equal(of, ids) {
    return members.contains(id)
  }
  let members : Map[String, Unit] = Map([])
  for one in ids {
    members[one] = ()
  }
  self.members[set] = (ids, members)
  members.contains(id)
}

///|
/// Of those a column is taken from, enough to tell which it is: all that the dispatch has touched, and
/// of the others the one that stands first. A new row the database cannot bring. Where the order cannot be told to the database, all.
fn Store::in_line(
  self : Store,
  d : @plan.DerivedPlan,
  host : String,
) -> Array[String] raise @eval.Short {
  let set : Children = { entity: d.source, column: d.by, of: host, }
  if self.sets.contains(set) || @land.line_in_sql(d) is None {
    return self.children(set)
  }
  let place = self.program.derived
    .search_by(x => x.entity == d.entity && x.column == d.column)
    .unwrap_or(-1)
  let mut touched = 0
  for key, _ in self.now {
    if key.entity == d.source && self.stood_in(key, set) {
      touched += 1
    }
  }
  guard self.firsts.get((place, host)) is Some((many, ids)) else {
    self.lacks.firsts[(place, host)] = touched + 1
    raise NotRead(Host, [])
  }
  let out = []
  for id in ids {
    if !self.now.contains({ entity: d.source, id, }) {
      out.push(id)
      break
    }
  }
  // All that came were touched since, and there may be more.
  if out.is_empty() && ids.length() == many {
    self.lacks.firsts[(place, host)] = many + touched + 1
    raise NotRead(Host, [])
  }
  for key, row in self.now {
    if key.entity == d.source &&
      row is Some(row) &&
      row.cells.get(d.by) == Some(Text(host)) {
      out.push(key.id)
    }
  }
  out
}

///|
/// Whether the row is one of these as the database has it, as far as it was read.
fn Store::stood_in(self : Store, row : @plan.RowKey, set : Children) -> Bool {
  self.base.get(row) is Some(Some(was)) &&
  was.cells.get(set.column) == Some(Text(set.of))
}

///|
/// The rows that have this key at this point. In the middle of a dispatch there can be two: only at
/// its end are they held to it.
fn Store::with_key(
  self : Store,
  entity : String,
  key : Int32,
  cells : @plan.Cells,
) -> Array[String] raise @eval.Short {
  let plan = self.key_plan(entity, key)
  guard @names.key_lock(entity, key, plan, cells) is Some(name) else {
    return []
  }
  guard self.keyed.get(name) is Some(ids) else {
    self.lacks.keys[name] = (entity, key, cells)
    raise NotRead(Host, [])
  }
  let has = (row : @plan.Stored) => {
    plan.holds_in(row.cells) &&
    @names.key_lock(entity, key, plan, row.cells) == Some(name)
  }
  let out = ids.filter(id => {
    match self.now.get({ entity, id, }) {
      Some(Some(row)) => has(row)
      Some(None) => false
      None => true
    }
  })
  // The two of a pair may stand either way.
  let by = if plan.pair {
    []
  } else {
    plan.columns.map(c => (c, cells.get(c).unwrap_or(Null)))
  }
  for one in self.now.with_these(entity, by) {
    let (key, row) = one
    if has(row) && !ids.contains(key.id) {
      out.push(key.id)
    }
  }
  out
}

///|
fn Store::key_plan(
  self : Store,
  entity : String,
  key : Int32,
) -> @plan.KeyPlan raise @eval.Short {
  guard self.program.limits_of(entity) is Some(limits) &&
    limits.keys.get(key) is Some(plan) else {
    raise Wrong("\{entity} has no key \{key}")
  }
  plan
}

///|
/// Whether the row is in one of the states in which the key holds.
fn @plan.KeyPlan::holds_in(self : @plan.KeyPlan, cells : @plan.Cells) -> Bool {
  match self.while_ {
    None => true
    Some((column, states)) =>
      cells.get(column) is Some(Text(s)) && states.contains(s)
  }
}

///|
/// Reads what was found missing: one statement for the rows of an entity, one for all that point at some
/// with the same column, one for all that are looked for by the same key, and one for the first of all lines
/// a column is taken from.
async fn Store::fetch(
  self : Store,
  tx : &@driver.TransactionConn,
) -> Unit raise @run.Stop {
  let by_entity : Map[String, Array[String]] = Map([])
  for row, _ in self.lacks.rows {
    by_entity.get_or_init(row.entity, () => []).push(row.id)
  }
  let dialect = tx.dialect()
  for entity, ids in by_entity {
    for some in ids.chunks(500) {
      let places = some.mapi((i, _) => dialect.placeholder(i + 1)).join(", ")
      let found = self.select(
        tx,
        entity,
        "t.\"id\" IN (\{places})",
        some.map(id => @driver.SqlValue::Text(id)),
      )
      for id in some {
        self.base[{ entity, id, }] = None
      }
      for row in found {
        self.base[row.key] = Some(row)
      }
    }
  }
  let by_column : Map[(String, String), Array[String]] = Map([])
  for set, _ in self.lacks.sets {
    by_column.get_or_init((set.entity, set.column), () => []).push(set.of)
  }
  for at, all in by_column {
    let (entity, column) = at
    for some in all.chunks(500) {
      let places = some.mapi((i, _) => dialect.placeholder(i + 1)).join(", ")
      let found = self.select(
        tx,
        entity,
        if some.length() == 1 {
          "t.\{@names.column(column)} = \{places}"
        } else {
          "t.\{@names.column(column)} IN (\{places})"
        },
        some.map(id => @driver.SqlValue::Text(id)),
      )
      let each : Map[String, Array[@plan.Stored]] = Map([])
      for of in some {
        each[of] = []
      }
      for row in found {
        if row.cells.get(column) is Some(Text(of)) && each.get(of) is Some(rows) {
          rows.push(row)
        }
      }
      for of, rows in each {
        self.sets[{ entity, column, of, }] = self.brought(rows)
      }
    }
  }
  let by_line : Map[(Int32, Int32), Array[String]] = Map([])
  for at, many in self.lacks.firsts {
    by_line.get_or_init((at.0, many), () => []).push(at.1)
  }
  for at, hosts in by_line {
    let (place, many) = at
    let found = self.tables.first_in_lines(
      tx,
      self.program.derived[place],
      hosts,
      many,
    )
    for i, host in hosts {
      let ids = found[i].map(row => row.key.id)
      ignore(self.brought(found[i]))
      self.firsts[(place, host)] = (many, ids)
    }
  }
  let by_key : Map[(String, Int32), Array[(String, @plan.Cells)]] = Map([])
  for name, one in self.lacks.keys {
    by_key.get_or_init((one.0, one.1), () => []).push((name, one.2))
  }
  for at, all in by_key {
    let found = self.tables.with_keys(tx, at.0, at.1, all.map(one => one.1))
    for i, one in all {
      self.keyed[one.0] = self.brought(found[i])
      self.asked_keys[one.0] = (at.0, at.1, one.1)
    }
  }
  self.lacks.none()
}

///|
fn Store::brought(self : Store, found : Array[@plan.Stored]) -> Array[String] {
  for row in found {
    if !self.base.contains(row.key) {
      self.base[row.key] = Some(row)
    }
  }
  found.sort_by((a, b) => if a.key.before(b.key) { -1 } else { 1 })
  found.map(row => row.key.id)
}

///|
async fn Store::select(
  self : Store,
  tx : &@driver.TransactionConn,
  entity : String,
  where_ : String,
  values : Array[@driver.SqlValue],
) -> Array[@plan.Stored] raise @run.Stop {
  let rows = tx.query(
    "SELECT \{self.tables.columns(entity, "t")} FROM \{@names.table(entity)} t WHERE \{where_}",
    values,
  ) catch {
    error => raise @run.stop_of(error)
  }
  let out = []
  for row in rows {
    out.push(self.tables.read(entity, row))
  }
  out
}
