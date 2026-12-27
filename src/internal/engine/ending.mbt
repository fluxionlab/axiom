///|
/// The personal data of the payload, each with whose it is. No event keeps a secret, whosever it is.
async fn Work::personal_of(
  self : Work,
  ask : @plan.AskPlan,
  cells : @plan.Cells,
) -> Array[@land.PersonalItem] {
  let out = []
  for item in ask.items {
    guard cells.get(item.name) is Some(value) else { continue }
    let found = []
    personal_in(item.ty, value, item.name, found)
    guard found is [_, ..] else { continue }
    guard self.owner_of(item) is Some(owner) else { continue }
    for one in found {
      out.push(@land.PersonalItem::{ item: one.0, value: one.1, owner, })
    }
  }
  out
}

///|
fn personal_in(
  ty : @plan.TypePlan,
  value : @plan.Value,
  at : String,
  out : Array[(String, @plan.Value)],
) -> Unit {
  match (ty, value) {
    (_, Null | Gone) => ()
    (Personal(of, ..), _) => if !of.secret() { out.push((at, value)) }
    (Secret(_), _) => ()
    (Opt(ty) | NotPersonal(ty, _), _) => personal_in(ty, value, at, out)
    (Edit(ty), One(cells)) =>
      if cells.get("to") is Some(to) {
        personal_in(ty, to, "\{at}.to", out)
      }
    (List(ty), Many(values)) =>
      for i, value in values {
        personal_in(ty, value, "\{at}.\{i}", out)
      }
    (Record(record), One(cells)) =>
      for item in record.items {
        if cells.get(item.name) is Some(value) {
          personal_in(item.ty, value, "\{at}.\{item.name}", out)
        }
      }
    _ => ()
  }
}

///|
/// Told from the payload, or from a row of this dispatch the item went into.
async fn Work::owner_of(self : Work, item : @plan.ItemPlan) -> @land.Owner? {
  let name = match self.start {
    Given(name, _, _) => name
    _ => ""
  }
  for owner in item.owners {
    if owner.shared {
      continue
    }
    let from = if owner.path.from == name {
      [self.start]
    } else {
      let rows = []
      for key, row in self.store.now {
        if key.entity == owner.path.from && row is Some(_) {
          rows.push(At::Row(key))
        }
      }
      rows
    }
    let walks = (at : At) => {
      self.quietly(() => {
        self.eyes().walk(at, owner.path.hops, owner.path.column)
      })
    }
    self.read_ahead(from, at => ignore(walks(at)))
    for at in from {
      let id = self.ask(() => walks(at))
      if id is Text(id) {
        return Some({ kind: owner.to, id, })
      }
    }
  }
  None
}

///|
/// Whoever has come into a state that erases him: all that is theirs becomes `Gone`, here among all
/// other changes, so that what is computed from it and what limits it are asked of the row as it
/// will be.
async fn Work::erase(self : Work) -> Array[@land.Owner] {
  let erased : Array[@land.Owner] = []
  for one in self.entered {
    if self.entity(one.row.entity).column(one.column)
      is Some({ how: State(plan), .. }) &&
      plan.erases.contains(one.state) {
      let owner : @land.Owner = { kind: one.row.entity, id: one.row.id, }
      if !erased.contains(owner) {
        erased.push(owner)
      }
    }
  }
  guard erased is [_, ..] else { return erased }
  let by = [@land.by_erasing]
  if self.dry is None {
    self.hold_what_is_theirs(erased)
  }
  let rows = @land.rows_of(self.tx(), self.store.tables, erased)
  self.read_ahead(rows, one => ignore(self.store.get(one.0)))
  self.make_gone(rows, by)
  // What this dispatch itself has only now written of theirs.
  let theirs : Map[(String, String), Unit] = Map([])
  for owner in erased {
    theirs[(owner.kind, owner.id)] = ()
  }
  let kinds = erased.map(owner => owner.kind)
  let written = []
  for key, row in self.store.now {
    guard row is Some(row) else { continue }
    for column in self.entity(key.entity).columns {
      if !(row.cells.get(column.name) is (None | Some(Null | Gone))) {
        for of in column.owners {
          if !of.shared && kinds.contains(of.to) {
            written.push((key, row, column.name, of))
          }
        }
      }
    }
  }
  let whose = (one : (@plan.RowKey, @plan.Stored, String, @plan.OwnerPlan)) => {
    self.quietly(() => {
      self.eyes().walk(Row(one.0), one.3.path.hops, one.3.path.column)
    })
  }
  self.read_ahead(written, one => ignore(whose(one)))
  let gone : Map[@plan.RowKey, Array[String]] = Map([])
  for one in written {
    if self.ask(() => whose(one)) is Text(id) && theirs.contains((one.3.to, id)) {
      gone.get_or_init(one.0, () => []).push(one.2)
    }
  }
  self.make_gone(gone.to_array(), by)
  erased
}

///|
/// These columns of these rows become `Gone`, but for what is empty.
async fn Work::make_gone(
  self : Work,
  all : Array[(@plan.RowKey, Array[String])],
  by : Array[@land.Origin],
) -> Unit {
  // As it is by now: what is told from one of them may stand in another.
  let becomes = async fn(one : (@plan.RowKey, Array[String])) {
    guard self.ask(() => self.store.get(one.0)) is Some(row) else {
      return None
    }
    let cells = row.cells.copy()
    for column in one.1 {
      if !(cells.get(column) is (None | Some(Null))) {
        cells[column] = Gone
      }
    }
    guard cells != row.cells else { return None }
    Some((one.0, row, cells))
  }
  let ahead = []
  for one in all {
    if becomes(one) is Some(change) {
      ahead.push(change)
    }
  }
  self.spread_ahead(ahead)
  for one in all {
    if becomes(one) is Some((key, row, cells)) {
      self.write(key, row, cells, by)
    }
  }
}

///|
/// What this dispatch would write of somebody who was erased before it: it becomes `Gone`, here among all
/// other changes, for the same reason. While the rules were done it was what they were given. The rows are
/// born and changed all the same; but whoever has come into a state, or into a set that lets nobody in any
/// more, is judged once more by the rows as they would have been kept. It is judged by the layer it has come in
/// with, as it was then: what was done after that has no say in it, now as before.
async fn Work::forget(self : Work, erased : Array[@land.Owner]) -> @land.Whose {
  let (whose, gone) = self.made_gone(erased)
  guard gone is [_, ..] else { return whose }
  // There is one for each row a decision has handed over behind a door: whom they are of is asked once for all.
  let states = []
  for one in self.passed {
    states.push(self.fork(one.now).writes())
    states.push(self.fork(one.start).writes())
  }
  @land.tell_ahead(self.tx(), self.store.tables, states, whose)
  for one in self.passed.copy() {
    let then = self.fork(one.now)
    guard then.made_gone([], told=whose).1 is [_, ..] else { continue }
    then.gates_hold(one.came)
    let start = self.start_as_kept(one.start, told=whose)
    for door in self.run.engine.index.shut {
      then.doors_ahead(door, one.touched, start)
      for row in one.touched {
        if then.comes_too_late(door, row, start) {
          door.refuses()
        }
      }
    }
  }
  whose
}

///|
/// Whether there is anything in the row that would be gone if somebody had been erased.
fn Work::says_of_somebody(self : Work, row : @plan.Stored) -> Bool {
  self.program().entity(row.key.entity) is Some(entity) &&
  entity.columns
  .iter()
  .any(c => {
    c.owners is [_, ..] &&
    row.cells.get(c.name) is Some(value) &&
    !(value is (Null | Gone))
  })
}

///|
/// The rows as they would be kept if it were over now, and as those would be that a layer has begun with. It is
/// only worked out where something would be refused, and once for all that would.
priv struct AsKept {
  work : Work
  start : Touched
  told : @land.Whose?
  mut worked_out : (Work, Touched)??
}

///|
fn AsKept::new(work : Work, start : Touched, told? : @land.Whose) -> AsKept {
  { work, start, told, worked_out: None, }
}

///|
/// None where that is as they are.
async fn AsKept::get(self : AsKept) -> (Work, Touched)? {
  if self.worked_out is Some(kept) {
    return kept
  }
  let work = self.work.fork(self.work.store.now.copy())
  let kept = if work.made_gone([], told?=self.told).1 is [_, ..] {
    Some((work, self.work.start_as_kept(self.start, told?=self.told)))
  } else {
    None
  }
  self.worked_out = Some(kept)
  kept
}

///|
/// These come in too late by what was given: that is refused, unless by what will be kept of them none does.
async fn AsKept::or_refuse(
  self : AsKept,
  door : Shut,
  late : Array[@plan.RowKey],
) -> Unit {
  guard self.get() is Some((kept, start)) else { door.refuses() }
  kept.doors_ahead(door, late, start)
  for row in late {
    if kept.comes_too_late(door, row, start) {
      door.refuses()
    }
  }
}

///|
/// The rows a layer has begun with, as they would be kept.
async fn Work::start_as_kept(
  self : Work,
  start : Touched,
  told? : @land.Whose,
) -> Touched {
  let then = self.fork(start.copy())
  ignore(then.made_gone([], told?))
  then.store.now
}

///|
/// Makes everything `Gone` that is of one who has been erased, before or as `erased` says, and tells of whom
/// the rest is, and which rows are another by it.
async fn Work::made_gone(
  self : Work,
  erased : Array[@land.Owner],
  told? : @land.Whose,
) -> (@land.Whose, Array[@plan.RowKey]) {
  let (whose, gone) = @land.of_the_erased(
    self.tx(),
    self.store.tables,
    self.writes(),
    erased,
    told?,
  )
  self.make_gone(gone.to_array(), [@land.by_erasing])
  (whose, gone.keys().collect())
}

///|
/// The rows with something of theirs were foreseen and are held; one that has come since is held now.
async fn Work::hold_what_is_theirs(
  self : Work,
  owners : Array[@land.Owner],
) -> Unit {
  let wanted = @hold.Wanted::new()
  for one in @land.rows_of(self.tx(), self.store.tables, owners) {
    for i, lock in self.root.rows {
      if lock.why is (Erased | ErasedOf) && lock.entity == one.0.entity {
        self.want(wanted, one.0, lock.strength, Row(self.root.root, i))
      }
    }
  }
  self.hold(wanted)
}

///|
/// What is told after the commit. What was done is on record under the event, and is read from there by
/// whoever wants to know.
fn Work::told_of(self : Work, what : String) -> @code.Told {
  let (env, tables, event) = (
    self.run.engine.env,
    self.run.engine.tables,
    self.event,
  )
  {
    what,
    who: match self.by {
      Some(by) => if by.id == "" { by.name } else { "\{by.name} \{by.id}" }
      None => "system"
    },
    at: self.now.unwrap_or(self.received),
    changes: () => @land.changes_of(env, tables, event),
  }
}

///|
/// The timers that have nothing left to wait for, of the rows that are other than the database has them, or above which
/// something is that the timer goes by: they forget for which moment they went off, so that the row may come to it
/// anew.
async fn Work::silenced(
  self : Work,
  but : Array[@land.Fired],
) -> Array[@land.Fired] {
  let out : Array[@land.Fired] = []
  for timer in self.program().timers {
    let mine : Map[@plan.RowKey, Unit] = Map([])
    for key, row in self.store.now {
      if key.entity == timer.entity && row is Some(row) && self.is_new(key, row) {
        mine[key] = ()
      }
    }
    if self.run.engine.index.waits_above.get(timer.name) is Some(above) {
      for key in self.moved_from_above(timer.entity, above) {
        mine[key] = ()
      }
    }
    // One that this dispatch has made has none that went off.
    let mine = mine.keys().filter(key => !self.made.contains(key)).collect()
    // The rows above are not held for this. Whoever writes one of them holds the timers that go by it first, and this one
    // is held here. That is enough as long as the way up to them stays: one that is just being led to another row is not
    // found by whoever writes that one.
    let waits = (key : @plan.RowKey) => {
      self.quietly(() => {
        @eval.holds(timer.while_, self.eyes(host=Row(key), event=Row(key)))
      })
    }
    self.read_ahead(mine, key => ignore(waits(key)))
    for key in mine {
      let holds = self.ask(() => waits(key))
      if !holds && !but.iter().any(f => f.row == key && f.timer == timer.name) {
        out.push({ row: key, timer: timer.name, at: None, })
      }
    }
  }
  out
}
