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
  by : Origins
  /// The columns that are to be written.
  changed : Array[Column]
}

///|
/// One of its keys, before or after.
priv struct HasKey {
  table : Table
  place : Int32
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
      out.push({ table, place, plan, cells, lock, })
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
  let have : Map[(String, Int32), Array[(Turned, HasKey)]] = Map([])
  for r in rows {
    written[r.key] = ()
    for one in r.keys_before().1 {
      taken[one.lock] = r.key
    }
    guard r.now is Some(now) else { continue }
    for one in keys_of(r.table, now) {
      have.get_or_init((r.table.name, one.place), () => []).push((r, one))
    }
  }
  for t in self.tables.tables {
    for place, plan in t.keys {
      guard have.get((t.name, place)) is Some(all) else { continue }
      if plan.pair && plan.itself is Some(why) && plan.columns is [a, b] {
        for one in all {
          if one.1.cells[a] == one.1.cells[b] {
            raise Refused(why, at="\{t.name}.key(\{a}, \{b})", about=None)
          }
        }
      }
      for one in all {
        if taken.contains(one.1.lock) {
          raise refused_by_key(t.name, plan)
        }
        taken[one.1.lock] = one.0.key
      }
      let asked = all
        .filter(one => {
          !(one.0.was is Some(was) &&
          keys_of(t, was).iter().any(k => k.lock == one.1.lock))
        })
        .map(one => one.1)
      for some in asked.chunks(200) {
        for id in self.with_keys(some.to_owned()) {
          // A row that is written too has its last word above.
          if !written.contains({ entity: t.name, id, }) {
            raise refused_by_key(t.name, plan)
          }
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
/// Whether the version goes up and the row says that this event was the last: not when only computed
/// columns have changed, which whoever read the row before need not know.
fn Turned::own_change(self : Turned) -> Bool {
  self.changed.iter().any(c => !c.computed)
}

///|
/// The rows, each with one statement, but for those that first put their keys aside.
async fn Writer::rows(
  self : Writer,
  rows : Array[Turned],
  standing : Map[@plan.RowKey, (Int64, String)],
  births : Map[@plan.RowKey, @plan.Cells],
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
  let removed : Map[String, Array[Turned]] = Map([])
  for r in rows {
    if r.now is None {
      removed.get_or_init(r.table.name, () => []).push(r)
    }
  }
  for _, all in removed {
    for some in all.chunks(Most) {
      self.take_away(some.to_owned(), event)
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
  for r in rows {
    guard r.was is Some(_) else { continue }
    let before = standing[r.key].0
    wrote.push({
      row: r.key,
      statements: 1,
      aside: aside(r),
      version: (if r.now is Some(_) && r.own_change() {
        before + 1L
      } else {
        before
      }).to_int(),
    })
    if r.now is Some(now) {
      let gone_off = fired.filter(f => f.row == r.key).map(f => f.timer)
      let shape = "\{r.key.entity} \{aside(r)} \{r.changed.map(c => "\{c.name}\{r.adds.contains(c.name)}").join(" ")} \{gone_off.join(" ")}"
      alike.get_or_init(shape, () => []).push((r, now, before))
    }
  }
  for _, all in alike {
    for some in all.chunks(200) {
      self.change(some.to_owned(), aside(all[0].0), event, fired)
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
      self.bear(some.to_owned(), births, event, at)
    }
  }
  wrote
}

///|
/// Rows of one entity, and what is put on record of each.
async fn Writer::take_away(
  self : Writer,
  rows : Array[Turned],
  event : String,
) -> Unit raise @run.Stop {
  guard rows is [first, ..] else { return }
  let table = first.table
  let sent = Sent::new(self)
  let lines = rows.map(r => {
    let marks = [sent.add(Text(r.key.id))]
    if table.recorded {
      marks.push(sent.once(told_by(r.made_by())))
    }
    "(\{marks.join(", ")})"
  })
  let log = if table.recorded {
    let went = ToldCell::{
      column: "",
      was: "NULL",
      now: "NULL",
      hidden: false,
      by: "w.\"by\"",
    }
    let cells = table.columns.map(c => {
      let hidden = c.hidden
      {
        ..went,
        column: c.name,
        was: if hidden {
          "NULL"
        } else {
          self.as_text(c.ty, "t.\{@names.column(c.name)}")
        },
        hidden,
      }
    })
    Some(self.telling(table, "removed", [went, ..cells], sent.once(event)))
  } else {
    None
  }
  let names = if table.recorded { "\"id\", \"by\"" } else { "\"id\"" }
  let done = self.telling_too(
    "w(\{names}) AS (VALUES \{lines.join(", ")})",
    log,
    "DELETE FROM \{@names.table(table.name)} WHERE \"id\" IN (SELECT \"id\" FROM w)",
    sent.values,
  )
  if done != rows.length().to_int64() {
    raise Broken("not every row of \{table.name} that is removed was there")
  }
}

///|
/// Rows of one entity of which the same columns change, and what is put on record of each: which rules
/// did it is told row by row, so rows that were changed by others go together all the same.
async fn Writer::change(
  self : Writer,
  rows : Array[(Turned, @plan.Cells, Int64)],
  put_aside : Bool,
  event : String,
  fired : Array[Fired],
) -> Unit raise @run.Stop {
  guard rows is [(first, _, _), ..] else { return }
  let table = @names.table(first.table.name)
  let sent = Sent::new(self)
  let sets = []
  let names = ["\"id\""]
  let lines = []
  let told : Array[ToldCell] = []
  for n, one in rows {
    let (r, now, before) = one
    let marks = [sent.add(Text(r.key.id))]
    // The name it has in `w`.
    let put = (mark : String) => {
      let name = "\"v\{marks.length()}\""
      marks.push(mark)
      if n == 0 {
        names.push(name)
      }
      "w.\{name}"
    }
    for c in r.changed {
      let by = r.adds.get(c.name)
      let mut comes_to = ""
      for i, cell in r.table.written(c, by.unwrap_or(now[c.name])) {
        let name = "\"\{cell.0}\""
        let v = put(sent.typed(if i == 0 { c.ty } else { Bool }, cell.1))
        let adds = by is Some(_) && i == 0
        let next = (before : String) => {
          if adds {
            "\{before} + \{v}"
          } else {
            v
          }
        }
        if i == 0 {
          comes_to = next("t.\{name}")
        }
        if n == 0 {
          sets.push("\{name} = \{next("\{table}.\{name}")}")
        }
      }
      if r.table.recorded {
        let by = put(sent.once(told_by(r.did(c.name))))
        if n == 0 {
          let hidden = c.hidden
          let text = (x : String) => {
            if hidden {
              "NULL"
            } else {
              self.as_text(c.ty, x)
            }
          }
          told.push({
            column: c.name,
            was: text("t.\{@names.column(c.name)}"),
            now: text(comes_to),
            hidden,
            by,
          })
        }
      }
    }
    if r.own_change() {
      let v = put(sent.typed(Int, Int(before + 1L)))
      if n == 0 {
        sets.push("\{@names.own(Version)} = \{v}")
      }
    }
    for f in fired {
      if f.row == r.key {
        let v = put(sent.typed(Int, f.at.map_or(Null, at => Int(at))))
        if n == 0 {
          sets.push("\{@names.fired(f.timer)} = \{v}")
        }
      }
    }
    lines.push("(\{marks.join(", ")})")
  }
  if first.own_change() {
    sets.push("\{@names.own(LastEvent)} = \{sent.once(event)}")
  }
  if put_aside {
    sets.push("\{@names.own(Aside)} = 0")
  }
  sets.append(first.moments_anew(fired.filter(f => f.row == first.key)))
  let log = if told.is_empty() {
    None
  } else {
    Some(self.telling(first.table, "changed", told, sent.once(event)))
  }
  let done = self.telling_too(
    "w(\{names.join(", ")}) AS (VALUES \{lines.join(", ")})",
    log,
    "UPDATE \{table} SET \{sets.join(", ")} FROM w WHERE \{table}.\"id\" = w.\"id\"",
    sent.values,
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
/// New rows of one entity. On record is that each was born, and which cells were changed since: the
/// others stand in the row, and are told as they were by whoever changes them first.
async fn Writer::bear(
  self : Writer,
  rows : Array[(Turned, @plan.Cells)],
  births : Map[@plan.RowKey, @plan.Cells],
  event : String,
  at : Int64,
) -> Unit raise @run.Stop {
  guard rows is [(first, _), ..] else { return }
  let table = first.table
  let mut names : Array[String] = []
  let sent = Sent::new(self)
  let last = sent.once(event)
  let born = sent.add_whole(1L)
  let moment = if table.born { sent.add_whole(at) } else { "" }
  let lines = []
  let told = []
  for one in rows {
    let (r, now) = one
    names = ["\"id\"", @names.own(Version), @names.own(LastEvent)]
    let id = sent.add(Text(r.key.id))
    let marks = [id, born, last]
    if table.born {
      names.push(@names.own(Born))
      marks.push(moment)
    }
    let birth = births.get(r.key).unwrap_or(now)
    if !table.born_as.is_empty() {
      let cells : @plan.Cells = Map([])
      for c in table.born_as {
        cells[c] = birth.get(c).unwrap_or(now[c])
      }
      names.push(@names.own(BornAs))
      marks.push(sent.add(text_of(kept_cells(cells))))
    }
    let tell = (column : String, what : String, was, comes_to, hidden, by) => {
      told.push(
        "(\{last}, \{literal(table.name)}, \{id}, \{literal(column)}, '\{what}', \{was}, \{comes_to}, \{if hidden { 1 } else { 0 }}, \{sent.once(told_by(by))})",
      )
    }
    if table.recorded {
      tell("", "born", "NULL", "NULL", false, r.made_by())
    }
    for c in table.columns {
      for i, cell in table.written(c, now[c.name]) {
        names.push("\"\{cell.0}\"")
        let mark = sent.typed(if i == 0 { c.ty } else { Bool }, cell.1)
        marks.push(mark)
        if i == 0 &&
          table.recorded &&
          birth.get(c.name) is Some(first) &&
          !same(c.ty, first, now[c.name]) {
          let by = r.did(c.name)
          if c.hidden {
            tell(c.name, "changed", "NULL", "NULL", true, by)
          } else {
            let was = sent.typed(c.ty, table.written(c, first)[0].1)
            tell(
              c.name,
              "changed",
              self.as_text(c.ty, was),
              self.as_text(c.ty, mark),
              false,
              by,
            )
          }
        }
      }
    }
    lines.push("(\{marks.join(", ")})")
  }
  let _ = self.telling_too(
    "",
    if told.is_empty() {
      None
    } else {
      Some("\{into_changes} VALUES \{told.join(", ")}")
    },
    "INSERT INTO \{@names.table(table.name)} (\{names.join(", ")}) VALUES \{lines.join(", ")}",
    sent.values,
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
  writer.nothing_of_the_erased(
    landing,
    holds,
    unchecked || landing.event.cause is Seed,
  )
  let rows = self.looked_over(landing.writes)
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
  self.none_backwards(rows)
  let standing = writer.standing(rows, known)
  let blobs = writer.blobs_told(rows, landing.event.done_at)
  let wrote = writer.rows(
    rows,
    standing,
    landing.births,
    landing.event.id,
    landing.event.done_at,
    landing.fired,
  )
  let silent : Map[(String, Array[String]), Array[String]] = Map([])
  for row, fired in alone {
    if fired.iter().all(f => f.at is None) {
      silent
      .get_or_init((row.entity, fired.map(f => f.timer)), () => [])
      .push(row.id)
    } else {
      wrote.push(writer.fire(row, fired))
    }
  }
  for at, ids in silent {
    writer.silence(at.0, at.1, ids, wrote)
  }
  if landing.event.cause is Seed {
    writer.count_on(rows)
  }
  writer.record(landing, rows, holds)
  writer.stay_apart(rows)
  // Another dispatch may follow in the same transaction.
  if self.dialect is Postgres && !last {
    let _ = writer.execute("SET CONSTRAINTS ALL IMMEDIATE", [])
    let _ = writer.execute("SET CONSTRAINTS ALL DEFERRED", [])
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
  let written : Map[@plan.RowKey, Turned] = Map([])
  for r in rows {
    written[r.key] = r
  }
  for f in fired {
    if !self.table(f.row.entity).timers.iter().any(t => t.name == f.timer) {
      raise Broken("\{f.row.entity} has no timer \{f.timer}")
    }
    if seen.contains((f.row, f.timer)) {
      raise Broken("the timer \{f.timer} of \{f.row.id} is written twice")
    }
    seen[(f.row, f.timer)] = ()
    match written.get(f.row) {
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
/// These rows of the entity have nothing left that these timers wait for: however many they are, it is said once.
async fn Writer::silence(
  self : Writer,
  entity : String,
  timers : Array[String],
  ids : Array[String],
  wrote : Array[Wrote],
) -> Unit raise @run.Stop {
  let sets = timers.map(t => "\{@names.fired(t)} = NULL").join(", ")
  for part in self.parts(ids, 1) {
    let found = self.query(
      "UPDATE \{@names.table(entity)} SET \{sets} WHERE \"id\" IN (\{part.0}) RETURNING \"id\", \{@names.own(Version)}",
      part.1,
    )
    guard found.length() == part.1.length() else {
      raise Broken(
        "not every row of \{entity} with a timer that waits no more is there",
      )
    }
    for one in found {
      guard (one.get_at(0), one.get_at(1)) is (Some(Text(id)), Some(Int(n))) else {
        raise Broken("a row of \{entity} without its id or its version")
      }
      wrote.push({
        row: { entity, id, },
        statements: 1,
        aside: false,
        version: n.to_int(),
      })
    }
  }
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
