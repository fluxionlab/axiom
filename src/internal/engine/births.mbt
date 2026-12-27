// What new rows need to be born. The numbers a layer will need are drawn before any of its rules is done, those
// of all groups at once, and are then given out in the order the rows are born in.

///|
/// The numbers of one group that are this dispatch's to give. They are not drawn twice where it begins again
/// in the same transaction, or is done once more.
priv struct Numbers {
  entity : String
  column : String
  group : @plan.Cells
  /// In the order they go out. A row that is made once more, as somebody else finds it, is given one again.
  drawn : Array[Int64]
  /// The rows each was given to.
  given : Map[Int64, Array[@plan.RowKey]]
  /// So many from the start on have a row among these, which only become more.
  mut gone : (Shared[@plan.RowKey, Made], Int32)?
  /// The group belongs to a row this dispatch has made: nobody else counts in it, and no count is there yet.
  new : Bool
}

///|
/// Whether some row that is there at this point has the number.
fn Work::has_number(self : Work, of : Numbers, number : Int64) -> Bool {
  of.given.get(number) is Some(rows) &&
  rows
  .iter()
  .any(row => {
    self.made.get(row) is Some(made) &&
    made.birth.get(of.column) == Some(Int(number))
  })
}

///|
/// The first of those drawn that no row has.
fn Work::first_free(self : Work, of : Numbers) -> Int64? {
  let mut gone = match of.gone {
    Some((made, gone)) if physical_equal(made, self.made) => gone
    _ => 0
  }
  while of.drawn.get(gone) is Some(number) && self.has_number(of, number) {
    gone += 1
  }
  of.gone = Some((self.made, gone))
  of.drawn.get(gone)
}

///|
fn Work::numbers_of(
  self : Work,
  entity : String,
  column : String,
  group : @plan.Cells,
) -> Numbers {
  self.run.numbers.get_or_init(
    Next(entity, column, group_name(group.keys().collect(), group)),
    () => {
      entity,
      column,
      group,
      drawn: [],
      given: Map([]),
      gone: None,
      new: self.leads_to_new(entity, group),
    },
  )
}

///|
/// The next number within this group, for this new row.
async fn Work::number(
  self : Work,
  row : @plan.RowKey,
  column : String,
  group : @plan.Cells,
) -> Int64 {
  if self.dry is Some(_) {
    return 0L
  }
  let entity = row.entity
  self.ledger.put(
    Next(entity, column, group_name(group.keys().collect(), group)),
    Worked(Null, true),
  )
  let mine = self.numbers_of(entity, column, group)
  let free = () => self.first_free(mine)
  let number = match free() {
    Some(number) => number
    None => {
      self.draw([(mine, 1)])
      free().unwrap()
    }
  }
  mine.given.get_or_init(number, () => []).push(row)
  number
}

///|
/// Reads and draws what these rows need to be born, for all of them at once: their numbers, and where there is
/// one already by a key that replays, how that one was born. `rows`: the entity of each, and what is known of
/// it. What cannot be told yet is asked for when its turn comes. `coming`: these rows only have the names they
/// are foreseen by, so nothing in the database speaks of them.
async fn Work::births_ahead(
  self : Work,
  rows : Array[(String, @plan.Cells)],
  coming~ : Map[@plan.RowKey, Unit] = Map([]),
) -> Unit {
  self.read_ahead(rows, one => {
    guard self.program().entity(one.0) is Some(plan) else { return }
    for column in plan.columns {
      if column.ty.points_to() is Some(to) &&
        one.1.get(column.name) is Some(Text(id)) &&
        !coming.contains({ entity: to, id, }) {
        ignore(self.store.get({ entity: to, id, }))
      }
    }
    // Which rows it counts for by what it has in common with them.
    for d in self.facts().sources.get(one.0).unwrap_or([]) {
      if d.by is Alike(_) &&
        d.by.key(one.1) is Some(key) &&
        !key.values().any(value => value is Text(id) && is_foretold(id)) {
        ignore(self.store.hosts_in(d, self.store.group_with(d, key))) catch {
          NotRead(_, _) => ()
          error => raise error
        }
      }
    }
  })
  // Where it is only tried, no number is drawn, and what was born before is looked for in its turn.
  guard self.dry is None else { return }
  let wanted : Map[Place, (Numbers, Int32)] = Map([])
  // The rows with a number of their own, in order, and of which numbers.
  let numbered : Array[(String, @plan.Cells, Array[(String, Numbers)])] = []
  let old : Map[String, Array[(Int32, @plan.Cells)]] = Map([])
  for one in rows {
    let (entity, cells) = one
    guard self.program().limits_of(entity) is Some(limits) &&
      self.program().entity(entity) is Some(plan) else {
      continue
    }
    let known = (name : String) => {
      cells.get(name) is Some(value) &&
      !(value is Text(id) &&
      plan.column(name) is Some(column) &&
      column.ty.points_to() is Some(to) &&
      coming.contains({ entity: to, id, }))
    }
    let its = []
    for sequence in limits.sequences {
      let (column, by) = sequence
      // A test may give the number itself.
      guard !(cells.get(column) is Some(Int(_))) && by.iter().all(known) else {
        continue
      }
      let group : @plan.Cells = Map([])
      for name in by {
        group[name] = cells[name]
      }
      let at = Place::Next(entity, column, group_name(by, group))
      let mine = self.numbers_of(entity, column, group)
      let had = wanted.get(at).map(w => w.1).unwrap_or(0)
      wanted[at] = (mine, had + 1)
      its.push((column, mine))
    }
    if its is [_, ..] {
      numbered.push((entity, cells, its))
    }
    for i, key in limits.keys {
      if key.replays && key.columns.iter().all(known) && key.holds_in(cells) {
        old.get_or_init(entity, () => []).push((i, cells))
      }
    }
  }
  for entity, keys in old {
    let ids : Map[String, Unit] = Map([])
    self.ask(() => {
      let mut lacks = false
      for one in keys {
        let found = self.store.with_key(entity, one.0, one.1) catch {
          NotRead(_, _) => {
            lacks = true
            continue
          }
          error => raise error
        }
        for id in found {
          if !self.made.contains({ entity, id, }) {
            ids[id] = ()
          }
        }
      }
      if lacks {
        raise @eval.Short::NotRead(Host, [])
      }
    })
    self.births_known(entity, ids.keys().collect())
  }
  let short = []
  for one in wanted.values() {
    let (mine, many) = one
    let free = mine.drawn.iter().filter(n => !self.has_number(mine, n)).count()
    if many > free {
      short.push((mine, many - free))
    }
  }
  self.draw(short)
  self.keys_with_numbers(numbered)
}

///|
/// A key may be made of the number a row is given. Which these are is known once they are drawn, and they are
/// held all at once: whichever row is given which of them, together they are the same.
async fn Work::keys_with_numbers(
  self : Work,
  rows : Array[(String, @plan.Cells, Array[(String, Numbers)])],
) -> Unit {
  let wanted = @hold.Wanted::new()
  // Those of each group that are still to be given, the next one last.
  let left : Map[Place, Array[Int64]] = Map([])
  for one in rows {
    let (entity, cells, its) = one
    let cells = cells.copy()
    for its in its {
      let (column, mine) = its
      let at = Place::Next(
        entity,
        column,
        group_name(mine.group.keys().collect(), mine.group),
      )
      let left = left.get_or_init(at, () => {
        let free = mine.drawn.filter(n => !self.has_number(mine, n))
        free.rev_in_place()
        free
      })
      if left.pop() is Some(number) {
        cells[column] = Int(number)
      }
    }
    for i, line in self.root.keys {
      guard line.why is Gained &&
        line.key is Of(entity=of, key~, _) &&
        of == entity &&
        self.program().limits_of(entity) is Some(limits) &&
        limits.keys.get(key) is Some(plan) &&
        plan.columns.iter().any(c => its.iter().any(s => s.0 == c)) &&
        plan.columns.iter().all(c => cells.contains(c)) &&
        plan.holds_in(cells) &&
        !self.leads_to_foretold(entity, cells) &&
        @names.key_lock(entity, key, plan, cells) is Some(name) else {
        continue
      }
      self.want_key(wanted, name, Key(self.root.root, i))
    }
  }
  self.hold(wanted)
}

///|
async fn Work::draw(self : Work, all : Array[(Numbers, Int32)]) -> Unit {
  let asked = []
  for one in all {
    if one.0.new {
      let from = one.0.drawn.length().to_int64()
      for n in 0..<one.1 {
        one.0.drawn.push(from + n.to_int64() + 1L)
      }
    } else {
      asked.push(one)
    }
  }
  guard asked is [_, ..] else { return }
  let first = @land.draw_numbers(
    self.run.held,
    self.store.tables,
    asked.map(one => {
      entity: one.0.entity,
      column: one.0.column,
      within: one.0.group,
    }),
    asked.map(one => one.1),
  )
  for i, one in asked {
    for n in 0..<one.1 {
      one.0.drawn.push(first[i] + n.to_int64())
    }
  }
}

///|
/// It is known by now which numbers are given. Those that were drawn and that no row has are the last of their
/// group, and go back: the next is then given the one after the last. The count of a new group begins here.
async fn Work::numbers_settle(self : Work) -> Unit {
  guard self.dry is None else { return }
  let counts = []
  let last = []
  for mine in self.run.numbers.values() {
    guard mine.drawn is [first, ..] else { continue }
    let mut to = first - 1L
    for n in mine.drawn {
      if self.has_number(mine, n) {
        to = n
      }
    }
    if (if mine.new { to >= first } else { mine.drawn.last() != Some(to) }) {
      counts.push(@land.Count::{
        entity: mine.entity,
        column: mine.column,
        within: mine.group,
      })
      last.push(to)
    }
  }
  if counts is [_, ..] {
    @land.count_from(self.run.held, self.store.tables, counts, last)
  }
}

///|
/// The lines a column is taken from that will be asked for, all at once. `lines`: by the place of the column and
/// the host, how many of its rows may be touched before.
async fn Work::lines_ahead(
  self : Work,
  lines : Map[(Int32, String), Int32],
) -> Unit {
  let store = self.store
  for at, touched in lines {
    let d = store.program.derived[at.0]
    let set = line_of(d, at.1)
    if store.sets.contains(set) {
      continue
    }
    if @land.line_in_sql(d) is None {
      store.lacks.sets[set] = ()
    } else if !(store.firsts.get(at) is Some((many, _)) && many > touched) {
      store.lacks.firsts[at] = touched + 1
    }
  }
  if !store.lacks.is_empty() {
    store.fetch(self.tx())
  }
}

///|
/// The lines these rules may bring something into or take something out of. `into`: some that are known to be.
fn Work::lines_of(
  self : Work,
  mays : Array[May],
  coming : Map[@plan.RowKey, Unit],
  into : Map[(Int32, String), Unit],
) -> Map[(Int32, String), Int32] {
  let out : Map[(Int32, String), Int32] = Map([])
  for at, _ in into {
    out[at] = 0
  }
  let touched : Map[@plan.RowKey, Unit] = Map([])
  for may in mays {
    for at, _ in may.does {
      guard at is (Cell(row, _) | There(row)) && !is_any(row.id) else {
        continue
      }
      touched[row] = ()
      if at is Cell(_, column) && !coming.contains(row) {
        for place, d in self.program().derived {
          if d.entity == row.entity &&
            d.column == column &&
            d.formula is (Latest(..) | Earliest(..)) &&
            self.known_group(() => self.store.group_of(d, row.id)) is Some(of) {
            out[(place, of)] = 0
          }
        }
      }
    }
  }
  for row, _ in touched {
    guard self.store.base.get(row) is Some(Some(was)) else { continue }
    for place, d in self.program().derived {
      if d.source == row.entity &&
        self.known_group(() => self.store.group_in(d, was.cells)) is Some(host) &&
        out.get((place, host)) is Some(many) {
        out[(place, host)] = many + 1
      }
    }
  }
  out
}

///|
/// None too where it is not known yet: then it is not read ahead, but when it is asked for.
/// Whatever is missing is forgotten with it, so it is not to be asked while others find out what they lack.
fn Work::known_group(
  self : Work,
  f : () -> String? raise @eval.Short,
) -> String? {
  let found = f() catch { _ => None }
  self.store.lacks.none()
  found
}

///|
/// Whether a row the database has, as far as was read, is the one this group counts for.
fn Work::is_for_one_there(
  self : Work,
  d : @plan.DerivedPlan,
  of : String,
) -> Bool {
  let hosts = self.store.hosts_in(d, of) catch { _ => [] }
  self.store.lacks.none()
  hosts
  .iter()
  .any(id => self.store.base.get({ entity: d.entity, id, }) is Some(Some(_)))
}

///|
/// Whether this column of a row that a group makes is told from what was there before when that row comes.
fn Work::begins_with_all(self : Work, d : @plan.DerivedPlan) -> Bool {
  self.run.engine.index.facts.projects.get(d.entity) is Some(one) &&
  one.column != d.column &&
  !has_none_before(one, d)
}

///|
/// Whether there are none this column is computed from as long as there is no row `one` counts for: `one` counts all of
/// the same group. What is computed from others, or by what other columns have, may well be there before.
fn has_none_before(one : @plan.DerivedPlan, d : @plan.DerivedPlan) -> Bool {
  one.where_ is Lit(Bool(true)) && d.source == one.source && d.by == one.by
}

///|
/// The lines that count for these new rows by their key as soon as they are there: what stands in them was there
/// before.
fn Work::lines_behind(
  self : Work,
  rows : Array[(String, @plan.Cells)],
) -> Map[(Int32, String), Int32] {
  let out : Map[(Int32, String), Int32] = Map([])
  let projects = self.run.engine.index.facts.projects
  for one in rows {
    for place, d in self.program().derived {
      if d.entity == one.0 &&
        d.by is Alike(pairs) &&
        (!projects.contains(d.entity) || self.begins_with_all(d)) &&
        self.group_by_key(d, pairs, one.1) is Some(of) {
        out[(place, of)] = 0
      }
    }
  }
  out
}

///|
/// The group that counts for a row that has these cells, where they tell it. Nothing is read for that, nor is it
/// forgotten what others have found missing: see `known_group`.
fn Work::group_by_key(
  self : Work,
  d : @plan.DerivedPlan,
  pairs : Array[(String, String)],
  cells : @plan.Cells,
) -> String? {
  let key : @plan.Cells = Map([])
  for pair in pairs {
    match cells.get(pair.1) {
      None | Some(Null | Gone) => return None
      Some(Text(id)) if is_foretold(id) => return None
      Some(value) => key[pair.1] = value
    }
  }
  Some(self.store.group_with(d, key)) catch {
    _ => None
  }
}

///|
/// The lines that are asked for when the row comes that stands for the group of a row with these cells: that is when the
/// first one comes of which there are any by `d`.
fn Work::lines_begun(
  self : Work,
  d : @plan.DerivedPlan,
  cells : @plan.Cells,
) -> Map[(Int32, String), Int32] {
  if self.projects(d) && d.by.key(cells) is Some(key) {
    self.lines_behind([(d.entity, key)])
  } else {
    Map([])
  }
}

///|
/// The lines that are asked for when a row comes again that stands for others: it is there, and these may take it away,
/// so that whoever puts one there after that is the first again.
fn Work::lines_begun_anew(
  self : Work,
  mays : Array[May],
) -> Map[(Int32, String), Int32] {
  let rows : Map[@plan.RowKey, Unit] = Map([])
  for may in mays {
    for at, _ in may.does {
      if at is There(row) &&
        self.run.engine.index.facts.projects.contains(row.entity) {
        rows[row] = ()
      }
    }
  }
  let again = []
  for row, _ in rows {
    if self.store.base.get(row) is Some(Some(was)) {
      again.push((row.entity, was.cells))
    }
  }
  self.lines_behind(again)
}

///|
/// The lines these new rows stand in, and those behind them.
fn Work::lines_with(
  self : Work,
  rows : Array[(String, @plan.Cells)],
) -> Map[(Int32, String), Int32] {
  let out = self.lines_behind(rows)
  for one in rows {
    for place, d in self.program().derived {
      if d.source == one.0 &&
        self.known_group(() => self.store.group_in(d, one.1)) is Some(of) {
        if !self.is_for_one_there(d, of) {
          for at, _ in self.lines_begun(d, one.1) {
            out[at] = 0
          }
        } else if d.formula is (Latest(..) | Earliest(..)) {
          out[(place, of)] = 0
        }
      }
    }
  }
  out
}
