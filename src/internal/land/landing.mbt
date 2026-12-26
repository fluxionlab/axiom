// `land`: what a dispatch has decided goes into the database, all of it or nothing.

///|
/// Whether a row, and a key, is held. `Held` answers both; a test may answer otherwise.
priv struct Holds {
  row : (@plan.RowKey) -> @plan.Strength?
  key : (String) -> Bool
}

///|
/// What becomes of one row, looked over.
priv struct Turned {
  table : Table
  key : @plan.RowKey
  was : @plan.Cells?
  now : @plan.Cells?
  adds : @plan.Cells
  by : Array[Origin]
  /// The columns that are to be written.
  changed : Array[Column]
}

///|
/// One of its keys, before or after.
priv struct HasKey {
  table : Table
  plan : @plan.KeyPlan
  cells : @plan.Cells
  lock : String
}

///|
/// The keys a row with these cells has: those that hold in its state and have a value in every
/// column.
fn keys_of(table : Table, cells : @plan.Cells) -> Array[HasKey] {
  let out = []
  for place, plan in table.keys {
    if plan.while_ is Some((column, those)) {
      guard cells.get(column) is Some(Text(state)) && those.contains(state) else {
        continue
      }
    }
    if @names.key_lock(table.name, place, plan, cells) is Some(lock) {
      out.push({ table, plan, cells, lock, })
    }
  }
  out
}

///|
/// The keys the row has before the dispatch, and which of them it gives up only when that is over:
/// those of which something is erased.
fn Turned::keys_before(self : Turned) -> (Array[HasKey], Array[HasKey]) {
  guard self.was is Some(was) else { return ([], []) }
  let (still, given) = ([], [])
  for k in keys_of(self.table, was) {
    if self.now is Some(now) &&
      k.plan.columns.iter().any(c => !(was[c] is Gone) && now[c] is Gone) {
      still.push(k)
    } else {
      given.push(k)
    }
  }
  (given, still)
}

///|
/// Every write once, each with all the columns of its table and no other.
fn Tables::looked_over(
  self : Tables,
  writes : Array[Write],
) -> Array[Turned] raise @run.Stop {
  let seen : Map[@plan.RowKey, Unit] = Map([])
  let out = []
  let no_cells : @plan.Cells = Map([])
  for w in writes {
    let (key, was, now, adds, by) = match w {
      Born(key, now~, by~) => (key, None, Some(now), no_cells, by)
      Changed(key, was~, now~, adds~, by~) =>
        (key, Some(was), Some(now), adds, by)
      Removed(key, was~, by~) => (key, Some(was), None, no_cells, by)
    }
    if seen.contains(key) {
      raise Broken("\{key.entity} \{key.id} is written twice in one dispatch")
    }
    seen[key] = ()
    let table = self.table(key.entity)
    for cells in [was, now] {
      if cells is Some(cells) {
        table.has_all(key, cells)
      }
    }
    let changed = match (was, now) {
      (Some(was), Some(now)) =>
        table.columns.filter(c => !same(c.ty, was[c.name], now[c.name]))
      _ => table.columns
    }
    for name, by in adds {
      if was is Some(was) &&
        (was.get(name), by) is (Some(Int(a)), Int(b)) &&
        (a < 0L) == (b < 0L) &&
        (a + b < 0L) != (a < 0L) {
        raise Broken(
          "\{key.entity}.\{name} goes beyond the largest number that can be kept",
        )
      }
      let right = match (was, now) {
        (Some(was), Some(now)) =>
          match (was.get(name), by, now.get(name)) {
            (Some(Int(a)), Int(b), Some(Int(c))) => a + b == c
            _ => false
          }
        _ => false
      }
      if !right {
        raise Broken(
          "\{key.entity}.\{name} of \{key.id} does not come to what is added to it",
        )
      }
    }
    if was is Some(_) && now is Some(_) && changed.is_empty() {
      continue
    }
    out.push({ table, key, was, now, adds, by, changed, })
  }
  // The one order in which rows are written, whatever order the rules were done in.
  out.sort_by((a, b) => {
    if a.key == b.key {
      0
    } else if a.key.before(b.key) {
      -1
    } else {
      1
    }
  })
  out
}

///|
fn Table::has_all(
  self : Table,
  key : @plan.RowKey,
  cells : @plan.Cells,
) -> Unit raise @run.Stop {
  for c in self.columns {
    if !cells.contains(c.name) {
      raise Broken("\{self.name} \{key.id} comes without its column \{c.name}")
    }
  }
  if cells.length() != self.columns.length() {
    for name, _ in cells {
      if self.column(name) is None {
        raise Broken(
          "\{self.name} \{key.id} comes with \{name}, which is not kept",
        )
      }
    }
  }
}

///|
/// Every row that is written is held, and every key that is gained or given up. This is asked in
/// service too: a lock missing from the plan would otherwise show only as wrong data, now and then.
fn all_held(rows : Array[Turned], holds : Holds) -> Unit raise @run.Stop {
  let missing = []
  for r in rows {
    let need : @plan.Strength? = match (r.was, r.now) {
      (Some(_), Some(_)) => Some(Change)
      (Some(_), None) => Some(Strong)
      // Nobody else knows of it yet.
      _ => None
    }
    if need is Some(need) &&
      !((holds.row)(r.key) is Some(has) && has.at_least(need)) {
      missing.push("\{r.key.entity} \{r.key.id}")
    }
    let (before, _) = r.keys_before()
    let after = r.now.map(c => keys_of(r.table, c)).unwrap_or([])
    for one in [..before, ..after] {
      let same = (k : HasKey) => k.lock == one.lock
      if !(before.iter().any(same) && after.iter().any(same)) &&
        !(holds.key)(one.lock) {
        missing.push(
          "the key (\{one.plan.columns.join(", ")}) of \{r.key.entity} \{r.key.id}",
        )
      }
    }
  }
  if !missing.is_empty() {
    raise Broken("writes what is not held: \{missing.join("; ")}")
  }
}

///|
/// No two rows have one key when the dispatch is over: neither among those it writes, nor one of
/// them and one that is there.
async fn Writer::keys_free(
  self : Writer,
  rows : Array[Turned],
) -> Unit raise @run.Stop {
  let taken : Map[String, @plan.RowKey] = Map([])
  let written : Map[@plan.RowKey, Unit] = Map([])
  for r in rows {
    for one in r.keys_before().1 {
      taken[one.lock] = r.key
    }
  }
  for r in rows {
    written[r.key] = ()
    guard r.now is Some(now) else { continue }
    for one in keys_of(r.table, now) {
      if one.plan.pair &&
        one.plan.itself is Some(why) &&
        one.plan.columns is [a, b] &&
        now[a] == now[b] {
        raise Refused(why, at="\{r.key.entity}.key(\{a}, \{b})", about=None)
      }
      if taken.contains(one.lock) {
        raise refused_by_key(r.key.entity, one.plan)
      }
      taken[one.lock] = r.key
    }
  }
  let asked : Array[(@plan.KeyPlan, Array[HasKey])] = []
  for r in rows {
    guard r.now is Some(now) else { continue }
    let before = r.was.map(c => keys_of(r.table, c)).unwrap_or([])
    for one in keys_of(r.table, now) {
      if before.iter().any(k => k.lock == one.lock) {
        continue
      }
      match
        asked
        .iter()
        .find_first(a => {
          physical_equal(a.0, one.plan) && a.1[0].table.name == one.table.name
        }) {
        Some(a) => a.1.push(one)
        None => asked.push((one.plan, [one]))
      }
    }
  }
  for one in asked {
    let (plan, all) = one
    for some in all.chunks(200) {
      let entity = some[0].table.name
      for id in self.with_keys(some.to_owned()) {
        // A row that is written too has its last word above.
        if !written.contains({ entity, id, }) {
          raise refused_by_key(entity, plan)
        }
      }
    }
  }
}

///|
/// The rows that have one of these keys now, all of them of one kind.
async fn Writer::with_keys(
  self : Writer,
  keys : Array[HasKey],
) -> Array[String] raise @run.Stop {
  let sent = []
  let any = keys.map(key => "(\{self.same_key(key, sent)})")
  let key = keys[0]
  self.ids(
    "SELECT t.\"id\" FROM \{@names.table(key.table.name)} t WHERE (\{any.join(" OR ")}) AND \{key_holds(key.plan, "t.")}",
    sent,
  )
}

///|
fn Writer::same_key(
  self : Writer,
  key : HasKey,
  sent : Array[@driver.SqlValue],
) -> String raise @run.Stop {
  let marks = []
  for name in key.plan.columns {
    guard key.table.column(name) is Some(c) else {
      raise Broken(
        "a key of \{key.table.name} has the column \{name}, which is not kept",
      )
    }
    sent.push(self.tables.bind(c.ty, key.cells[name]))
    marks.push(self.tables.parameter(c.ty, sent.length()))
  }
  let columns = key.plan.columns.map(n => "t.\{@names.column(n)}")
  if key.plan.pair && columns is [a, b] && marks is [x, y] {
    let (least, greatest) = match self.tables.dialect {
      Postgres => ("LEAST", "GREATEST")
      Sqlite => ("min", "max")
    }
    "\{least}(\{a}, \{b}) = \{least}(\{x}, \{y}) AND \{greatest}(\{a}, \{b}) = \{greatest}(\{x}, \{y}) AND \{a} IS NOT NULL AND \{b} IS NOT NULL"
  } else {
    columns.mapi((i, c) => "\{c} = \{marks[i]}").join(" AND ")
  }
}

///|
async fn Writer::ids(
  self : Writer,
  sql : String,
  sent : Array[@driver.SqlValue],
) -> Array[String] raise @run.Stop {
  let out = []
  for row in self.query(sql, sent) {
    guard row.get_at(0) is Some(Text(id)) else {
      raise Broken("a row has no id")
    }
    out.push(id)
  }
  out
}

///|
/// Nothing points at a row that is removed, and what is pointed at anew is there. The database would
/// find both, but PostgreSQL only when all is written, and SQLite only at the end and without a word
/// of which it was.
async fn Writer::references_hold(
  self : Writer,
  rows : Array[Turned],
  there : (@plan.RowKey) -> Bool,
) -> Unit raise @run.Stop {
  let removed : Map[@plan.RowKey, Unit] = Map([])
  let born : Map[@plan.RowKey, Unit] = Map([])
  let written : Map[String, Array[Turned]] = Map([])
  let gone : Map[String, Array[String]] = Map([])
  let looked_at : Map[@plan.RowKey, Unit] = Map([])
  for r in rows {
    looked_at[r.key] = ()
    match written.get(r.table.name) {
      Some(all) => all.push(r)
      None => written[r.table.name] = [r]
    }
    if r.now is None {
      removed[r.key] = ()
      match gone.get(r.table.name) {
        Some(all) => all.push(r.key.id)
        None => gone[r.table.name] = [r.key.id]
      }
    } else if r.was is None {
      born[r.key] = ()
    }
  }
  for t in self.tables.tables {
    let mine = written.get(t.name).unwrap_or([])
    for c in t.columns {
      guard c.refers is Some(to) else { continue }
      let asked : Map[String, Unit] = Map([])
      for r in mine {
        guard r.now is Some(now) && now[c.name] is Text(id) else { continue }
        let target : @plan.RowKey = { entity: to, id, }
        if removed.contains(target) {
          raise still_referenced(t.name, c.name)
        }
        // One that is held is there, and stays.
        if r.changed.iter().any(x => x.name == c.name) &&
          !born.contains(target) &&
          !there(target) {
          asked[id] = ()
        }
      }
      let mut there = 0
      for part in self.parts(asked.keys().collect(), 1) {
        there += self
          .ids(
            "SELECT \"id\" FROM \{@names.table(to)} WHERE \"id\" IN (\{part.0})",
            part.1,
          )
          .length()
      }
      if there != asked.length() {
        raise not_found(t.name, c.name)
      }
      guard gone.get(to) is Some(ids) else { continue }
      // Of the rows that point there, those that are written are looked at above. One more than
      // there are of them is enough to find another.
      for part in self.parts(ids, 1) {
        let pointing = self.ids(
          "SELECT \"id\" FROM \{@names.table(t.name)} WHERE \{@names.column(c.name)} IN (\{part.0}) LIMIT \{mine.length() + 1}",
          part.1,
        )
        for id in pointing {
          if !looked_at.contains({ entity: t.name, id, }) {
            raise still_referenced(t.name, c.name)
          }
        }
      }
    }
  }
}

///|
/// The version and the last event of rows that are there.
async fn Writer::standing(
  self : Writer,
  rows : Array[Turned],
  known : Map[@plan.RowKey, (Int64, String)],
) -> Map[@plan.RowKey, (Int64, String)] raise @run.Stop {
  let ids : Map[String, Array[String]] = Map([])
  let out = known.copy()
  for r in rows {
    if r.was is Some(_) && !known.contains(r.key) {
      match ids.get(r.table.name) {
        Some(all) => all.push(r.key.id)
        None => ids[r.table.name] = [r.key.id]
      }
    }
  }
  for entity, all in ids {
    for part in self.parts(all, 1) {
      let found = self.query(
        "SELECT \"id\", \{@names.own(Version)}, \{@names.own(LastEvent)} FROM \{@names.table(entity)} WHERE \"id\" IN (\{part.0})",
        part.1,
      )
      for row in found {
        guard row.values is [Text(id), Int(version), Text(event)] else {
          raise Broken("a row of \{entity} has not its own columns")
        }
        out[{ entity, id, }] = (version, event)
      }
    }
    for id in all {
      if !out.contains({ entity, id, }) {
        raise Broken("\{entity} \{id} is to be written and is not there")
      }
    }
  }
  out
}

///|
/// Whether the version goes up and the event is told: not when only computed columns have changed,
/// which neither whoever read the row before nor the record of changes has to know.
fn Turned::own_change(self : Turned) -> Bool {
  self.changed.iter().any(c => !c.computed)
}

///|
/// The rows, each with one statement, but for those that first put their keys aside.
async fn Writer::rows(
  self : Writer,
  rows : Array[Turned],
  standing : Map[@plan.RowKey, (Int64, String)],
  event : String,
  at : Int64,
  fired : Array[Fired],
) -> Array[Wrote] raise @run.Stop {
  let wrote = []
  let by_table = (f : (Turned) -> Bool) => {
    let out : Map[String, Array[String]] = Map([])
    for r in rows {
      if f(r) {
        match out.get(r.table.name) {
          Some(all) => all.push(r.key.id)
          None => out[r.table.name] = [r.key.id]
        }
      }
    }
    out
  }
  for entity, ids in by_table(r => r.now is None) {
    for part in self.parts(ids, 1) {
      let done = self.execute(
        "DELETE FROM \{@names.table(entity)} WHERE \"id\" IN (\{part.0})",
        part.1,
      )
      if done != part.1.length().to_int64() {
        raise Broken("not every row of \{entity} that is removed was there")
      }
    }
  }
  // Which keys the rows that change come to have, and who still has one of them.
  let wanted : Map[String, @plan.RowKey] = Map([])
  for r in rows {
    if r.was is Some(_) && r.now is Some(now) {
      for k in keys_of(r.table, now) {
        wanted[k.lock] = r.key
      }
    }
  }
  let aside = (r : Turned) => {
    r.now is Some(_) &&
    r.keys_before().0
    .iter()
    .any(k => wanted.get(k.lock) is Some(who) && who != r.key)
  }
  for entity, ids in by_table(aside) {
    for part in self.parts(ids, 1) {
      let _ = self.execute(
        "UPDATE \{@names.table(entity)} SET \{@names.own(Aside)} = 1 WHERE \"id\" IN (\{part.0})",
        part.1,
      )
    }
  }
  let alike : Map[String, Array[(Turned, @plan.Cells, Int64)]] = Map([])
  let together : Map[@plan.RowKey, Int32] = Map([])
  for r in rows {
    if r.was is Some(_) && r.now is Some(now) {
      let gone_off = fired.filter(f => f.row == r.key).map(f => f.timer)
      let shape = "\{r.key.entity} \{aside(r)} \{r.changed.map(c => "\{c.name}\{r.adds.contains(c.name)}").join(" ")} \{gone_off.join(" ")}"
      alike.get_or_init(shape, () => []).push((r, now, standing[r.key].0))
    }
  }
  for _, all in alike {
    if all is [(r, _, _), _, ..] {
      for some in all.chunks(200) {
        self.change_all(some.to_owned(), aside(r), event, fired)
      }
      for one in all {
        together[one.0.key] = if one.0.own_change() {
          one.2.to_int() + 1
        } else {
          one.2.to_int()
        }
      }
    }
  }
  for r in rows {
    match (r.was, r.now) {
      (Some(_), Some(now)) => {
        let (before, _) = standing[r.key]
        let put_aside = aside(r)
        let version = match together.get(r.key) {
          Some(version) => version
          None =>
            self.change(
              r,
              now,
              put_aside,
              before,
              event,
              fired.filter(f => f.row == r.key),
            )
        }
        wrote.push({ row: r.key, statements: 1, aside: put_aside, version, })
      }
      (Some(_), None) =>
        wrote.push({
          row: r.key,
          statements: 1,
          aside: false,
          version: standing[r.key].0.to_int(),
        })
      _ => ()
    }
  }
  let born : Map[String, Array[(Turned, @plan.Cells)]] = Map([])
  for r in rows {
    if r.was is None && r.now is Some(now) {
      born.get_or_init(r.key.entity, () => []).push((r, now))
      wrote.push({ row: r.key, statements: 1, aside: false, version: 1, })
    }
  }
  for _, all in born {
    for some in all.chunks(200) {
      self.bear(some.to_owned(), event, at)
    }
  }
  wrote
}

///|
/// Several rows of one entity of which the same columns change.
async fn Writer::change_all(
  self : Writer,
  rows : Array[(Turned, @plan.Cells, Int64)],
  put_aside : Bool,
  event : String,
  fired : Array[Fired],
) -> Unit raise @run.Stop {
  let sent : Array[@driver.SqlValue] = []
  let sets = []
  let names = ["\"id\""]
  let lines = []
  guard rows is [(first, _, _), ..] else { return }
  let table = @names.table(first.table.name)
  for n, one in rows {
    let (r, now, before) = one
    sent.push(Text(r.key.id))
    let marks = [self.word(sent.length())]
    let put = (
      value : @driver.SqlValue,
      name : String,
      mark : (Int32) -> String,
      adds : Bool,
    ) => {
      sent.push(value)
      marks.push(mark(sent.length()))
      if n == 0 {
        let v = "\"v\{names.length()}\""
        names.push(v)
        sets.push(
          if adds {
            "\{name} = \{table}.\{name} + w.\{v}"
          } else {
            "\{name} = w.\{v}"
          },
        )
      }
    }
    for c in r.changed {
      let by = r.adds.get(c.name)
      for i, cell in r.table.written(c, by.unwrap_or(now[c.name])) {
        put(
          cell.1,
          "\"\{cell.0}\"",
          k => self.tables.parameter(if i == 0 { c.ty } else { Bool }, k),
          by is Some(_) && i == 0,
        )
      }
    }
    if r.own_change() {
      put(Int(before + 1L), @names.own(Version), k => self.whole(k), false)
      put(Text(event), @names.own(LastEvent), k => self.word(k), false)
    }
    for f in fired {
      if f.row == r.key {
        put(
          f.at.map(at => @driver.SqlValue::Int(at)).unwrap_or(Null),
          @names.fired(f.timer),
          k => self.whole(k),
          false,
        )
      }
    }
    lines.push("(\{marks.join(", ")})")
  }
  if put_aside {
    sets.push("\{@names.own(Aside)} = 0")
  }
  sets.append(first.moments_anew(fired.filter(f => f.row == first.key)))
  let done = self.execute(
    "WITH w(\{names.join(", ")}) AS (VALUES \{lines.join(", ")}) UPDATE \{table} SET \{sets.join(", ")} FROM w WHERE \{table}.\"id\" = w.\"id\"",
    sent,
  )
  if done != rows.length().to_int64() {
    raise Broken(
      "not every row of \{first.key.entity} that is changed is there",
    )
  }
}

///|
/// A moment that is written is a new one, also where it is the one a timer has gone off for: it was
/// put off in between and is called back now. Those of `fired` are told apart.
fn Turned::moments_anew(self : Turned, fired : Array[Fired]) -> Array[String] {
  self.table.timers
  .filter(t => {
    self.changed.iter().any(c => c.name == t.at) &&
    !fired.iter().any(f => f.timer == t.name)
  })
  .map(t => "\{@names.fired(t.name)} = NULL")
}

///|
async fn Writer::change(
  self : Writer,
  r : Turned,
  now : @plan.Cells,
  put_aside : Bool,
  before : Int64,
  event : String,
  fired : Array[Fired],
) -> Int32 raise @run.Stop {
  let sets = []
  let sent : Array[@driver.SqlValue] = []
  for c in r.changed {
    let by = r.adds.get(c.name)
    for i, cell in r.table.written(c, by.unwrap_or(now[c.name])) {
      sent.push(cell.1)
      let name = "\"\{cell.0}\""
      let mark = if i == 0 {
        self.tables.parameter(c.ty, sent.length())
      } else {
        self.tables.parameter(Bool, sent.length())
      }
      sets.push(
        if by is Some(_) && i == 0 {
          "\{name} = \{name} + \{mark}"
        } else {
          "\{name} = \{mark}"
        },
      )
    }
  }
  self.set_fired(fired, sets, sent)
  sets.append(r.moments_anew(fired))
  let version = if r.own_change() { before + 1L } else { before }
  if r.own_change() {
    sent.push(Int(version))
    sets.push("\{@names.own(Version)} = \{self.whole(sent.length())}")
    sent.push(Text(event))
    sets.push("\{@names.own(LastEvent)} = \{self.word(sent.length())}")
  }
  if put_aside {
    sets.push("\{@names.own(Aside)} = 0")
  }
  sent.push(Text(r.key.id))
  let done = self.execute(
    "UPDATE \{@names.table(r.table.name)} SET \{sets.join(", ")} WHERE \"id\" = \{self.word(sent.length())}",
    sent,
  )
  if done != 1L {
    raise Broken(
      "\{r.key.entity} \{r.key.id} is to be changed and is not there",
    )
  }
  version.to_int()
}

///|
async fn Writer::bear(
  self : Writer,
  rows : Array[(Turned, @plan.Cells)],
  event : String,
  at : Int64,
) -> Unit raise @run.Stop {
  let mut names : Array[String] = []
  let sent : Array[@driver.SqlValue] = []
  let lines = []
  guard rows is [(first, _), ..] else { return }
  for one in rows {
    let (r, now) = one
    names = ["\"id\"", @names.own(Version), @names.own(LastEvent)]
    let n = sent.length()
    sent.append([Text(r.key.id), Int(1L), Text(event)])
    let marks = [self.word(n + 1), self.whole(n + 2), self.word(n + 3)]
    if r.table.born {
      names.push(@names.own(Born))
      sent.push(Int(at))
      marks.push(self.whole(sent.length()))
    }
    for c in r.table.columns {
      for i, cell in r.table.written(c, now[c.name]) {
        sent.push(cell.1)
        names.push("\"\{cell.0}\"")
        marks.push(
          self.tables.parameter(if i == 0 { c.ty } else { Bool }, sent.length()),
        )
      }
    }
    lines.push("(\{marks.join(", ")})")
  }
  let _ = self.execute(
    "INSERT INTO \{@names.table(first.table.name)} (\{names.join(", ")}) VALUES \{lines.join(", ")}",
    sent,
  )
}

///|
/// `land`.
async fn Tables::land_in(
  self : Tables,
  tx : &@driver.TransactionConn,
  landing : Landing,
  holds : Holds,
  unchecked : Bool,
  known~ : Map[@plan.RowKey, (Int64, String)] = Map([]),
  last~ : Bool = false,
  there~ : (@plan.RowKey) -> Bool = _ => false,
) -> Landed raise @run.Stop {
  let writer : Writer = { tables: self, tx, }
  // The rows a test begins with come from no plan that would tell whom they are of.
  let writes = writer.without_the_erased(
    landing,
    holds,
    unchecked || landing.event.cause is Seed,
  )
  let rows = self.looked_over(writes)
  let alone = self.fired_alone(landing.fired, rows)
  if !unchecked {
    all_held(rows, holds)
    for row, _ in alone {
      if !((holds.row)(row) is Some(has) && has.at_least(Change)) {
        raise Broken("writes what is not held: \{row.entity} \{row.id}")
      }
    }
  }
  writer.keys_free(rows)
  writer.references_hold(rows, there)
  let standing = writer.standing(rows, known)
  let blobs = writer.blobs_told(rows, landing.event.done_at)
  let wrote = writer.rows(
    rows,
    standing,
    landing.event.id,
    landing.event.done_at,
    landing.fired,
  )
  for row, fired in alone {
    wrote.push(writer.fire(row, fired))
  }
  if landing.event.cause is Seed {
    writer.count_on(rows)
  }
  writer.record(landing, rows, standing, holds)
  let apart = writer.stay_apart(rows)
  if self.dialect is Postgres && (!last || apart) {
    let _ = writer.execute("SET CONSTRAINTS ALL IMMEDIATE", [])
    // Another dispatch may follow in the same transaction.
    if !last {
      let _ = writer.execute("SET CONSTRAINTS ALL DEFERRED", [])
    }
  }
  { wrote, blobs, }
}

///|
/// What timers have gone off, of the rows that are not written for anything else.
fn Tables::fired_alone(
  self : Tables,
  fired : Array[Fired],
  rows : Array[Turned],
) -> Map[@plan.RowKey, Array[Fired]] raise @run.Stop {
  let out : Map[@plan.RowKey, Array[Fired]] = Map([])
  let seen : Map[(@plan.RowKey, String), Unit] = Map([])
  for f in fired {
    if !self.table(f.row.entity).timers.iter().any(t => t.name == f.timer) {
      raise Broken("\{f.row.entity} has no timer \{f.timer}")
    }
    if seen.contains((f.row, f.timer)) {
      raise Broken("the timer \{f.timer} of \{f.row.id} is written twice")
    }
    seen[(f.row, f.timer)] = ()
    match rows.iter().find_first(r => r.key == f.row) {
      // One that is removed has none any more, and one that is born has them as it is born.
      Some(r) =>
        if r.was is None && f.at is Some(_) {
          raise Broken(
            "the timer \{f.timer} of \{f.row.id} has gone off before it was born",
          )
        }
      None =>
        match out.get(f.row) {
          Some(all) => all.push(f)
          None => out[f.row] = [f]
        }
    }
  }
  out
}

///|
fn Writer::set_fired(
  self : Writer,
  fired : Array[Fired],
  sets : Array[String],
  sent : Array[@driver.SqlValue],
) -> Unit {
  for f in fired {
    sent.push(
      match f.at {
        Some(at) => Int(at)
        None => Null
      },
    )
    sets.push("\{@names.fired(f.timer)} = \{self.whole(sent.length())}")
  }
}

///|
async fn Writer::fire(
  self : Writer,
  row : @plan.RowKey,
  fired : Array[Fired],
) -> Wrote raise @run.Stop {
  let sets = []
  let sent = []
  self.set_fired(fired, sets, sent)
  sent.push(Text(row.id))
  let found = self.query(
    "UPDATE \{@names.table(row.entity)} SET \{sets.join(", ")} WHERE \"id\" = \{self.word(sent.length())} RETURNING \{@names.own(Version)}",
    sent,
  )
  guard found is [one] && one.get_at(0) is Some(Int(version)) else {
    raise Broken(
      "\{row.entity} \{row.id} has a timer that went off and is not there",
    )
  }
  { row, statements: 1, aside: false, version: version.to_int(), }
}

///|
/// `fired_at`.
async fn Writer::fired_at(
  self : Writer,
  timer : String,
  row : @plan.RowKey,
) -> Int64? raise @run.Stop {
  if !self.tables.table(row.entity).timers.iter().any(t => t.name == timer) {
    raise Broken("\{row.entity} has no timer \{timer}")
  }
  let found = self.query(
    "SELECT \{@names.fired(timer)} FROM \{@names.table(row.entity)} WHERE \"id\" = \{self.word(1)}",
    [Text(row.id)],
  )
  match found {
    [one] if one.get_at(0) is Some(Int(at)) => Some(at)
    _ => None
  }
}

///|
/// `born_at`.
async fn Writer::born_at(
  self : Writer,
  row : @plan.RowKey,
) -> Int64? raise @run.Stop {
  if !self.tables.table(row.entity).born {
    raise Broken("it is not kept when a row of \{row.entity} was born")
  }
  let found = self.query(
    "SELECT \{@names.own(Born)} FROM \{@names.table(row.entity)} WHERE \"id\" = \{self.word(1)}",
    [Text(row.id)],
  )
  match found {
    [one] if one.get_at(0) is Some(Int(at)) => Some(at)
    _ => None
  }
}
