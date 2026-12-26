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
  keyed : Map[String, Array[String]]
  /// Those that stand first in the line a column is taken from, by the place of the column and the
  /// host: how many were asked for, and which there are.
  firsts : Map[(Int32, String), (Int32, Array[String])]
  /// What was asked to get those.
  asked_keys : Map[String, (String, Int32, @plan.Cells)]
  /// Every row the dispatch has changed, put there or taken away.
  now : Map[@plan.RowKey, @plan.Stored?]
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
    keyed: Map([]),
    firsts: Map([]),
    asked_keys: Map([]),
    now: Map([]),
    lacks: { rows: Map([]), sets: Map([]), keys: Map([]), firsts: Map([]), },
  }
}

///|
/// As the database has it, and nothing done yet. What is read is read for both.
fn Store::anew(self : Store) -> Store {
  { ..self, now: Map([]), }
}

///|
/// The one reading after the locks: all that was read before them is forgotten, and whoever asks
/// from now on is answered by statements that began after the last lock was given.
fn Store::forget(self : Store) -> Unit {
  self.base.clear()
  self.sets.clear()
  self.keyed.clear()
  self.firsts.clear()
  self.asked_keys.clear()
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
  for key, row in self.now {
    if key.entity == set.entity &&
      row is Some(row) &&
      points(row) &&
      !ids.contains(key.id) {
      out.push(key.id)
    }
  }
  out
}

///|
/// Of those a column is taken from, enough to tell which it is: all that the dispatch has touched, and
/// of the others the one that stands first. Where the order cannot be told to the database, all.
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
    if key.entity == d.source && !(self.base.get(key) is Some(None)) {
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
  for one, row in self.now {
    if one.entity == entity &&
      row is Some(row) &&
      has(row) &&
      !ids.contains(one.id) {
      out.push(one.id)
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
/// Reads what was found missing: one statement for the rows of an entity, one for each set, one for
/// each key.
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
  for at, many in self.lacks.firsts {
    let (place, host) = at
    let d = self.program.derived[place]
    let found = self.tables.first_in_line(tx, d, host, many)
    let ids = found.map(row => row.key.id)
    ignore(self.brought(found))
    self.firsts[at] = (many, ids)
  }
  for name, one in self.lacks.keys {
    let (entity, key, cells) = one
    let plan = self.key_plan(entity, key) catch {
      error => raise @run.Stop::from(error, at="a key")
    }
    let values : Array[@driver.SqlValue] = []
    let is_ = (column : String, value : @plan.Value) => {
      guard self.program.entity(entity) is Some(e) &&
        e.column(column) is Some(c) else {
        raise @run.Broken("\{entity} has no column \{column}")
      }
      values.push(self.tables.bind(c.ty, value))
      "t.\{@names.column(column)} = \{self.tables.parameter(c.ty, values.length())}"
    }
    let these = (names : Array[String]) => {
      let out = []
      for i, column in plan.columns {
        out.push(is_(column, cells.get(names[i]).unwrap_or(Null)))
      }
      out.join(" AND ")
    }
    let one_way = these(plan.columns)
    let match_ = if plan.pair {
      "(\{one_way} OR \{these(plan.columns.rev())})"
    } else {
      one_way
    }
    let found = self.select(
      tx,
      entity,
      "\{match_} AND \{self.tables.key_holds(entity, key, "t")}",
      values,
    )
    self.keyed[name] = self.brought(found)
    self.asked_keys[name] = one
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
