///|
/// The personal data of the payload, each with whose it is.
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
    (Personal(_, _), _) => out.push((at, value))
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
  let by : Array[@land.Origin] = [{ rule: "erase", arm: 0, }]
  if self.dry is None {
    self.hold_what_is_theirs(erased)
  }
  let rows = @land.rows_of(self.tx(), self.store.tables, erased)
  self.read_ahead(rows, one => ignore(self.store.get(one.0)))
  for one in rows {
    let (key, columns) = one
    guard self.ask(() => self.store.get(key)) is Some(row) else { continue }
    let cells = row.cells.copy()
    for column in columns {
      if !(cells.get(column) is (None | Some(Null))) {
        cells[column] = Gone
      }
    }
    if cells != row.cells {
      tails(self.entity(key.entity), cells)
      self.write(key, row, cells, by)
    }
  }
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
  let gone : Map[@plan.RowKey, @plan.Cells] = Map([])
  for one in written {
    if self.ask(() => whose(one)) is Text(id) && theirs.contains((one.3.to, id)) {
      gone.get_or_init(one.0, () => one.1.cells.copy())[one.2] = Gone
    }
  }
  for key, cells in gone {
    guard self.store.now.get(key) is Some(Some(row)) else { continue }
    tails(self.entity(key.entity), cells)
    self.write(key, row, cells, by)
  }
  erased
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
/// The timers of the rows it has changed that have nothing left to wait for: they forget for which
/// moment they went off, so that the row may come to it anew.
async fn Work::silenced(
  self : Work,
  but : Array[@land.Fired],
) -> Array[@land.Fired] {
  let out : Array[@land.Fired] = []
  for timer in self.program().timers {
    let mine = []
    for key, row in self.store.now {
      if key.entity == timer.entity &&
        row is Some(row) &&
        !self.made.contains(key) &&
        self.is_new(key, row) {
        mine.push(key)
      }
    }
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
