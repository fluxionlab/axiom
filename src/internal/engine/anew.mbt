// In a test, whatever hangs on what a dispatch has done is asked and worked out once more, all of it. While the
// dispatch is done, a total grows by what a row adds, a check is asked where something it goes by is another, and what
// a decision went by is another where somebody has written it: each of these leaves out what need not be done, and is
// wrong where something is left out that had to be done. Here nothing is left out, and only the rows are looked at: as
// they were, and as they are. Nobody is asked who has written them, or how.

///|
fn[T] anew_shows(what : String) -> T raise {
  raise @run.Stop::Broken("ANEW-SHOWS: \{what}")
}

///|
/// Whether it is asked here. Not where all is done the other way round: that is held against the first already. Nor where
/// a test has left out locks, to see what goes wrong without them.
fn Work::asks_anew(self : Work) -> Bool {
  self.run.engine.both_ways &&
  self.dry is None &&
  !self.once_more() &&
  !(self.run.engine.env.probe is Some({ unchecked: true, .. }))
}

///|
/// One of this kind is asked: see `Engine::asked_anew`.
fn Work::asked_one(self : Work, kind : String) -> Unit {
  let all = self.run.engine.anew
  all[kind] = all.get_or_default(kind, 0) + 1
}

///|
/// To look at the rows as they are in `now`: nobody has to make sure of anything for it, and nothing is on record.
fn Work::aside(self : Work, now : Touched) -> Work {
  let aside = {
    ..self.fork(now),
    settings: self.settings.copy(),
    quiet: 1,
    went_by: Map([]),
  }
  aside.ledger.mute = 1
  aside
}

///|
/// Whatever a state asks of who comes into it, and whether a door was shut for those that have come in behind it: of
/// every row that is there now and has not been like that when the layer began.
async fn Work::let_in_rightly(self : Work, start : Touched) -> Unit {
  guard self.asks_anew() else { return }
  let now = self.aside(self.store.now.copy())
  // What was given of one who is erased already may be refused, and what is kept of it not.
  let kept = AsKept::new(now, start)
  let rows = []
  for key, row in now.store.now {
    if row is Some(row) {
      rows.push((key, row, now.at_start(key, start)))
    }
  }
  for limits in self.program().limits {
    for gate in limits.gates {
      for one in rows {
        let (key, row, was) = one
        guard key.entity == limits.entity &&
          row.cells.get(gate.column) == Some(Text(gate.state)) &&
          !(was is Some(was) &&
          was.cells.get(gate.column) == Some(Text(gate.state))) else {
          continue
        }
        self.asked_one("come into a state")
        let holds = async fn(work : Work) {
          work.ask(() => @eval.holds(gate.cond, work.eyes(host=Row(key))))
        }
        if !holds(now) && !(kept.get() is Some((kept, _)) && holds(kept)) {
          anew_shows(
            "\{key.entity} \{key.id} has come into \{gate.column} \{gate.state}, what that asks does not hold, and it is not refused with \{gate.or_refuse.code}",
          )
        }
      }
    }
  }
  for door in self.run.engine.index.shut {
    for one in rows {
      let key = one.0
      guard key.entity == door.entity else { continue }
      self.asked_one("behind a door")
      if now.comes_too_late(door, key, start) &&
        !(kept.get() is Some((kept, start)) &&
        !kept.comes_too_late(door, key, start)) {
        anew_shows(
          "\{key.entity} \{key.id} has come in behind the door that \{door.rule} has shut, and it is not refused with \{door.or_refuse.code}",
        )
      }
    }
  }
}

///|
/// A rule was given the row there is where it would have made one, for it has the same key: then all it says of the row
/// is what was said of the old one when that was born. It is worked out as at that moment, received when that was.
async fn Work::is_told_the_same(
  self : Work,
  old : @plan.RowKey,
  said : Array[@plan.CellPlan],
  eyes : Eyes,
) -> Unit {
  guard self.asks_anew() &&
    self.old_births.get(old) is Some(birth) &&
    self.ask(() => self.store.get(old)) is Some(row) else {
    return
  }
  let entity = self.entity(old.entity)
  let caused_by_new = match eyes.event {
    Some(Row(key) | Caused(key, _) | Kept(key, _)) => self.made.contains(key)
    _ => true
  }
  let said = said.filter(cell => {
    let mut its_id = false
    cell.value.walk(x => if x is IdOf(Event) { its_id = true })
    // Of what is hidden it is not kept what it was.
    entity.column(cell.column) is Some(column) &&
    !column.ty.any_personal() &&
    !column.ty.secret() &&
    !(its_id && caused_by_new)
  })
  if said.iter().any(cell => cell.value.goes_by_received()) {
    self.received_known(old.entity, [old.id])
  }
  self.asked_one("told again")
  let then = {
    ..self.aside(self.store.now),
    now: Some(birth.at),
    received: self.old_received.get(old).unwrap_or(self.received),
  }
  let now = then.ask(() => then.cells(old.entity, said, { ..eyes, work: then, }))
  let was = birth.cells(row, now.keys().collect())
  for column, value in now {
    if was.get(column) != Some(value) {
      anew_shows(
        "\{old.entity} \{old.id} is there already, and \{column} is said to be \{@debug.to_string(value)}, which was \{@debug.to_string(was.get(column))}",
      )
    }
  }
}

///|
/// What the decision has gone by is looked at from here on, whoever makes it something else.
async fn Work::watches_what_it_went_by(self : Work) -> Unit {
  self.went_by.clear()
  self.came_in.clear()
  guard self.asks_anew() else { return }
  for b in self.ledger.bases {
    guard b.why is None && b.at is Cell(row, column) else { continue }
    self.went_by.get_or_init(row, () => []).push(column)
    // It knows of the rows it hands over itself. Only that there are more of them now, or that they come to more, it
    // has to have asked for once more.
    if self.derived_at(b.at) is Some({ formula: Count | Sum(_), .. }) &&
      self.ask(() => self.store.get(row)) is Some(now) &&
      now.cells.get(column) != Some(b.value) {
      self.ledger.moved[b.at] = self.ledger.tick()
    }
  }
  for i, ids in self.of_its_sets(self.store.now) {
    for id in ids {
      self.came_in[(i, id)] = None
    }
  }
}

///|
/// The rows of each set the decision has gone by, as they are in `now`.
async fn Work::of_its_sets(self : Work, now : Touched) -> Array[Array[String]] {
  let now = self.aside(now)
  let out = []
  for one in self.ledger.sets {
    let entity = one.set.entity
    let ids = now.ask(() => now.store.children(one.set))
    now.read_ahead(ids, id => ignore(now.store.get({ entity, id, })))
    let mine = []
    for id in ids {
      let key : @plan.RowKey = { entity, id, }
      if now.ask(() => now.store.get(key)) is Some(row) &&
        now.in_set(one, key, row.cells) {
        mine.push(id)
      }
    }
    out.push(mine)
  }
  out
}

///|
/// Since when a row is one of a set the decision has gone by. That is asked when a layer is over, whoever has put it
/// there; and `over`: when no rule is left, and whoever leaves is erased.
async fn Work::watches_its_sets(self : Work, over~ : Bool) -> Unit {
  guard self.asks_anew() && self.ledger.sets is [_, ..] else { return }
  self.asked_one(
    if over {
      "a set, when all is done"
    } else {
      "a set, when a layer is done"
    },
  )
  let tick = self.ledger.tick()
  for i, ids in self.of_its_sets(self.store.now) {
    let mine : Map[String, Unit] = Map([])
    for id in ids {
      mine[id] = ()
      if !self.came_in.contains((i, id)) {
        self.came_in[(i, id)] = Some(tick)
      }
    }
    for at in self.came_in.keys().collect() {
      if at.0 == i && !mine.contains(at.1) {
        self.came_in.remove(at)
      }
    }
  }
}

///|
/// One of the cells the decision has gone by becomes something else.
fn Work::sees_it_move(
  self : Work,
  key : @plan.RowKey,
  row : @plan.Stored?,
) -> Unit {
  guard self.went_by.get(key) is Some(columns) && row is Some(row) else {
    return
  }
  let was = match self.store.now.get(key) {
    Some(was) => was
    None => self.store.base.get(key).unwrap_or(None)
  }
  for column in columns {
    let at = Place::Cell(key, column)
    if was.bind(was => was.cells.get(column)) != row.cells.get(column) &&
      !self.anyway.contains(at) &&
      // That it is taken from them is what they have asked for.
      !(row.cells.get(column) is Some(Gone)) {
      self.ledger.moved[at] = self.ledger.tick()
    }
  }
}

///|
/// Asks it of a value a rule gives to a cell the decision has gone by.
async fn Work::is_worked_out_anew(
  self : Work,
  key : @plan.RowKey,
  cell : @plan.CellPlan,
  eyes : Eyes,
  if_given~ : Bool,
) -> Unit {
  guard self.went_by.get(key) is Some(columns) && columns.contains(cell.column) else {
    return
  }
  self.asked_one(if if_given { "worked out, if given" } else { "worked out" })
  if !self.is_so_anyway(key, cell.column, cell.value, eyes) {
    self.ledger.grown[Cell(key, cell.column)] = ()
  }
}

///|
/// Whether a value would be the same whatever had stood in this cell of its row before. It is worked out once more
/// with nothing there at all, nor in any total that goes by it: whoever asks for it then finds that out, on
/// whichever way he comes to it.
async fn Work::is_so_anyway(
  self : Work,
  key : @plan.RowKey,
  column : String,
  value : @plan.Ast,
  eyes : Eyes,
) -> Bool {
  guard self.ask(() => self.store.get(key)) is Some(_) else { return true }
  let then = self.store.now.copy()
  let without = async fn(key : @plan.RowKey, column : String) {
    if self.ask(() => self.store.get(key)) is Some(row) {
      let cells = match then.get(key) {
        Some(Some(row)) => row.cells.copy()
        _ => row.cells.copy()
      }
      cells.remove(column)
      then.puts(key, Some({ ..row, cells, }))
    }
  }
  let left = [(key, column)]
  let been : Map[(@plan.RowKey, String), Unit] = Map([])
  while left.pop() is Some(at) {
    guard !been.contains(at) else { continue }
    been[at] = ()
    let (key, column) = at
    without(key, column)
    for d in self.program().derived {
      guard d.source == key.entity &&
        !(d.formula is Lookup(_)) &&
        d.own_columns().contains(column) &&
        self.ask(() => self.store.get(key)) is Some(row) &&
        self.ask(() => self.store.group_in(d, row.cells)) is Some(of) else {
        continue
      }
      for id in self.ask(() => self.store.hosts_in(d, of)) {
        left.push(({ entity: d.entity, id, }, d.column))
      }
    }
  }
  let then = self.aside(then)
  let bare = (at : At?) => {
    match at {
      Some(Caused(of, cells)) if of == key => {
        let cells = cells.copy()
        cells.remove(column)
        Some(At::Caused(of, cells))
      }
      Some(Kept(of, cells)) if of == key => {
        let cells = cells.copy()
        cells.remove(column)
        Some(At::Kept(of, cells))
      }
      at => at
    }
  }
  let eyes = {
    ..eyes,
    work: then,
    host: bare(eyes.host),
    event: bare(eyes.event),
    was: bare(eyes.was),
    line: bare(eyes.line),
  }
  ignore(then.ask(() => @eval.value(value, eyes))) catch {
    @run.Stop::Broken(_) => return false
    error => raise error
  }
  true
}

///|
/// Each number the decision has gone by, and each set, is what it was, or something that refuses has asked for what it
/// has become, or it was made so without a look at what it was.
async fn Work::has_asked_for_what_is_so(self : Work) -> Unit {
  guard self.asks_anew() else { return }
  let through : Map[(Int32, String), Bool] = Map([])
  for b in self.ledger.bases {
    guard b.why is None &&
      b.at is Cell(row, column) &&
      self.ledger.moved.get(b.at) is Some(tick) &&
      self.ask(() => self.store.get(row)) is Some(now) &&
      now.cells.get(column) != Some(b.value) else {
      continue
    }
    self.asked_one("gone by")
    if !self.asked_since(b, tick, through) {
      anew_shows(
        "the decision went by \{b.at.text()}, which was \{@debug.to_string(b.value)} and is \{@debug.to_string(now.cells.get(column))}, and nobody was told",
      )
    }
  }
  for at, since in self.came_in {
    let (i, id) = at
    let one = self.ledger.sets[i]
    let row : @plan.RowKey = { entity: one.set.entity, id, }
    guard one.why is None && since is Some(tick) && !one.ids.contains(id) else {
      continue
    }
    self.asked_one("one more of a set")
    if !self.counted_after(one.set, row, tick, or_before=false) {
      anew_shows(
        "the decision went by all \{one.set.entity} of \{one.set.of}, \{id} is one of them now, and nobody was told",
      )
    }
  }
}

///|
/// What came of a dispatch, read from the database when all of it is there.
priv struct Written {
  /// The same dispatch, which has read nothing yet and has done nothing.
  after : Work
  /// The rows it has touched, those it has taken away too.
  touched : Array[@plan.RowKey]
}

///|
/// Raises where something in the database is other than the rows there say. Only of what the dispatch has touched, and
/// of what is above and below that. Nearly all of it is held. For what is not, and is just being changed by another, it
/// is read once more.
async fn Work::is_so_in_the_database(self : Work) -> Unit {
  guard self.asks_anew() else { return }
  for again = 2; ; again = again - 1 {
    let after = {
      ..self.aside(Touched::new()),
      store: Store::new(self.store.tables, self.program()),
      made: Shared::new(),
    }
    let written : Written = { after, touched: self.store.now.keys().collect(), }
    let done = try {
      written.totals(self)
      let rows = written.and_below()
      written.limits(rows)
      written.timers(rows)
      true
    } catch {
      @run.Stop::Broken(why) if again > 0 && why.has_prefix("ANEW-SHOWS") =>
        false
      error => raise error
    }
    if done {
      return
    }
  }
}

///|
/// Each total of a row it has touched, and of those for which a row it has touched counts, or has counted.
async fn Written::totals(self : Written, then : Work) -> Unit {
  let after = self.after
  after.read_ahead(self.touched, key => ignore(after.store.get(key)))
  for d in after.program().derived {
    guard !(d.formula is Lookup(_)) else { continue }
    let groups : Map[String, Unit] = Map([])
    for key in self.touched {
      let now = after.ask(() => after.store.get(key))
      if key.entity == d.source {
        let was = then.store.base.get(key).unwrap_or(None)
        for row in [was, now] {
          if row is Some(row) &&
            after.ask(() => after.store.group_in(d, row.cells)) is Some(of) {
            groups[of] = ()
          }
        }
      }
      if key.entity == d.entity &&
        now is Some(_) &&
        after.ask(() => after.store.group_of(d, key.id)) is Some(of) {
        groups[of] = ()
      }
    }
    let groups = groups.keys().collect()
    let ty = after.ty_of(d)
    after.read_ahead(groups, of => {
      each_as_far(after.store.hosts_in(d, of), id => {
        ignore(after.store.get({ entity: d.entity, id, }))
      })
      ignore(after.from_nothing(d, ty, of))
    })
    for of in groups {
      let comes_to = after.ask(() => after.from_nothing(d, ty, of))
      let mut there = false
      for id in after.ask(() => after.store.hosts_in(d, of)) {
        guard after.ask(() => after.store.get({ entity: d.entity, id, }))
          is Some(host) else {
          continue
        }
        there = true
        after.asked_one("a total")
        if host.cells.get(d.column) != Some(comes_to) {
          anew_shows(
            "\{d.entity}.\{d.column} of \{id} is \{@debug.to_string(host.cells.get(d.column))}, and comes to \{@debug.to_string(comes_to)} by the \{d.source} there are",
          )
        }
      }
      if after.projects(d) && there != (comes_to is Int(n) && n > 0L) {
        anew_shows(
          "there is \{if there { "a" } else { "no" }} \{d.entity} for \{of}, and \{@debug.to_string(comes_to)} \{d.source}",
        )
      }
    }
  }
}

///|
/// What the column has by all rows there are of this group.
fn Work::from_nothing(
  self : Work,
  d : @plan.DerivedPlan,
  ty : @plan.TypePlan,
  of : String,
) -> @plan.Value raise @eval.Short {
  let rows = self.store
    .children(line_of(d, of))
    .map(id => {
      let eyes : &@eval.View = self.eyes(line=Row({ entity: d.source, id, }))
      (id, eyes)
    })
  if d.formula is (Latest(..) | Earliest(..)) {
    return match @derive.pick(d, ty~, rows) {
      Some((value, _)) => value
      None => Null
    }
  }
  let mut sum = 0L
  each_as_far(rows, row => {
    for
      touch in @derive.touched(
        d,
        ty~,
        { entity: d.source, id: row.0, },
        was=None,
        now=Some(row.1),
        named=key => self.store.group_with(d, key),
        _ => None,
      ) {
      if touch.becomes is Add(Int(n)) {
        sum += n
      }
    }
  })
  Int(sum)
}

///|
/// The rows it has touched, and those that lead up to one of these by whichever references, as far down as there is
/// something that has checks or timers.
async fn Written::and_below(self : Written) -> Array[@plan.RowKey] {
  let after = self.after
  let worth = after.run.engine.index.checked_below
  let out : Map[@plan.RowKey, Unit] = Map([])
  for key in self.touched {
    out[key] = ()
  }
  let mut last = self.touched
  while last is [_, ..] {
    let sets = []
    for of in last {
      for one in after.facts().pointing_at(of.entity) {
        let (entity, column, _) = one
        if worth.contains(entity) {
          sets.push(Children::{ entity, column, of: of.id, })
        }
      }
    }
    after.read_ahead(sets, set => ignore(after.store.children(set)))
    let next = []
    for set in sets {
      for id in after.ask(() => after.store.children(set)) {
        let key : @plan.RowKey = { entity: set.entity, id, }
        if !out.contains(key) {
          out[key] = ()
          next.push(key)
        }
      }
    }
    last = next
  }
  let all = out.keys().collect()
  after.read_ahead(all, key => ignore(after.store.get(key)))
  let there = []
  for key in all {
    if after.ask(() => after.store.get(key)) is Some(_) {
      there.push(key)
    }
  }
  there
}

///|
/// Each check of each of these rows holds, and no other has a key of theirs. That what they point at is there the
/// database sees to by itself, of all of them.
async fn Written::limits(self : Written, rows : Array[@plan.RowKey]) -> Unit {
  let after = self.after
  for limits in after.program().limits {
    let mine = rows.filter(key => key.entity == limits.entity)
    for check in limits.checks {
      let holds = (key : @plan.RowKey) => {
        @eval.holds(check.cond, after.eyes(host=Row(key)))
      }
      after.read_ahead(mine, key => ignore(holds(key)))
      for key in mine {
        after.asked_one(
          if self.touched.contains(key) {
            "a check"
          } else {
            "a check of a row below"
          },
        )
        if !after.ask(() => holds(key)) {
          anew_shows(
            "a check of \{key.entity} does not hold of \{key.id}, and it is not refused with \{check.or_refuse.code}",
          )
        }
      }
    }
    for key in mine {
      guard after.ask(() => after.store.get(key)) is Some(row) else { continue }
      for group in limits.one_of {
        after.asked_one("one of several")
        let { columns, may_be_none, } = group
        let n = columns
          .iter()
          .filter(c => !(row.cells.get(c) is (None | Some(Null))))
          .count()
        if n > 1 || (n == 0 && !may_be_none) {
          anew_shows(
            "of \{columns.join(", ")} of \{key.entity} \{key.id} there are \{n}",
          )
        }
      }
    }
    let mine = self.touched.filter(key => key.entity == limits.entity)
    for i, plan in limits.keys {
      let alike = (key : @plan.RowKey) => {
        guard after.store.get(key) is Some(row) &&
          plan.holds_in(row.cells) &&
          !plan.columns
          .iter()
          .any(c => row.cells.get(c) is (None | Some(Null | Gone))) else {
          return []
        }
        after.store.with_key(limits.entity, i, row.cells)
      }
      after.read_ahead(mine, key => ignore(alike(key)))
      for key in mine {
        after.asked_one("a key")
        let all = after.ask(() => alike(key))
        if all.length() > 1 {
          anew_shows(
            "\{all.join(" and ")} are \{key.entity} with one key, \{plan.columns.join(", ")}",
          )
        }
      }
    }
  }
}

///|
/// No timer has gone off for one of these that has nothing to wait for. Where it goes by the clock that may be so
/// without anybody having written anything.
async fn Written::timers(self : Written, rows : Array[@plan.RowKey]) -> Unit {
  let after = self.after
  for timer in after.program().timers {
    let mut by_the_clock = false
    timer.while_.walk(x => {
      if x is (Now | EvenLate(_) | Received) {
        by_the_clock = true
      }
    })
    guard !by_the_clock else { continue }
    let rows = rows.filter(key => key.entity == timer.entity)
    let waits = (key : @plan.RowKey) => {
      @eval.holds(timer.while_, after.eyes(host=Row(key), event=Row(key)))
    }
    after.read_ahead(rows, key => ignore(waits(key)))
    for row in rows {
      after.asked_one(
        if self.touched.contains(row) {
          "a timer"
        } else {
          "a timer of a row below"
        },
      )
      if !after.ask(() => waits(row)) &&
        @land.fired_at(after.tx(), after.store.tables, timer=timer.name, row~)
        is Some(_) {
        anew_shows(
          "\{timer.name} has gone off for \{row.id}, which has nothing to wait for, and will not again",
        )
      }
    }
  }
}
