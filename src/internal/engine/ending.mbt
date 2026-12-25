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
    (Record(items), One(cells)) =>
      for item in items {
        if cells.get(item.0) is Some(value) {
          personal_in(item.1, value, "\{at}.\{item.0}", out)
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
    for at in from {
      let id = self.ask(() => {
        self.quietly(() => {
          self.eyes().walk(at, owner.path.hops, owner.path.column)
        })
      })
      if id is Text(id) {
        return Some({ kind: owner.to, id, })
      }
    }
  }
  None
}

///|
/// Whoever has come into a state that erases him: all that is his becomes `Gone`, here among all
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
  let by : @land.Origin = { rule: "erase", arm: 0, }
  for owner in erased {
    if self.dry is None {
      self.hold_what_is_his(owner)
    }
    let rows = @land.rows_of(self.tx(), self.store.tables, owner)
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
    // What this dispatch itself has only now written of his.
    for key, row in self.store.now.copy() {
      guard row is Some(row) else { continue }
      let entity = self.entity(key.entity)
      let cells = row.cells.copy()
      for column in entity.columns {
        for of in column.owners {
          if !of.shared &&
            of.to == owner.kind &&
            !(cells.get(column.name) is (None | Some(Null | Gone))) &&
            self.ask(() => {
              self.quietly(() => {
                self.eyes().walk(Row(key), of.path.hops, of.path.column)
              })
            }) ==
            Text(owner.id) {
            cells[column.name] = Gone
          }
        }
      }
      if cells != row.cells {
        tails(entity, cells)
        self.write(key, row, cells, by)
      }
    }
  }
  erased
}

///|
/// The rows with something of his were foreseen and are held; one that has come since is held now.
async fn Work::hold_what_is_his(self : Work, owner : @land.Owner) -> Unit {
  let wanted = @hold.Wanted::new()
  for one in @land.rows_of(self.tx(), self.store.tables, owner) {
    for i, lock in self.root.rows {
      if lock.why is (Erased | ErasedOf) && lock.entity == one.0.entity {
        self.want(wanted, one.0, lock.strength, Row(self.root.root, i))
      }
    }
  }
  self.hold(wanted)
}

///|
/// What the dispatch has done, as the application is told of it: nothing personal and no secret.
fn Work::told_of(self : Work, what : String) -> @code.Told {
  let changes = []
  let shown = (entity : String, cells : @plan.Cells, but : @plan.Cells?) => {
    let out : @plan.Cells = Map([])
    guard self.program().entity(entity) is Some(plan) else { return out }
    for column in plan.columns {
      guard cells.get(column.name) is Some(value) else { continue }
      if but is Some(but) && but.get(column.name) == Some(value) {
        continue
      }
      out[column.name] = masked(column.ty, value)
    }
    out
  }
  let name = (by : Array[@land.Origin]) => by.map(o => o.rule).join(", ")
  for write in self.writes() {
    match write {
      Born(row, now~, by~) =>
        changes.push(@code.ToldChange::{
          row,
          by: name(by),
          before: Map([]),
          after: shown(row.entity, now, None),
        })
      Changed(row, was~, now~, by~, ..) =>
        changes.push({
          row,
          by: name(by),
          before: shown(row.entity, was, Some(now)),
          after: shown(row.entity, now, Some(was)),
        })
      Removed(row, was~, by~) =>
        changes.push({
          row,
          by: name(by),
          before: shown(row.entity, was, None),
          after: Map([]),
        })
    }
  }
  {
    what,
    who: match self.by {
      Some(by) => if by.id == "" { by.name } else { "\{by.name} \{by.id}" }
      None => "system"
    },
    at: self.now.unwrap_or(self.received),
    changes,
  }
}

///|
/// The records the application keeps of every dispatch that has written something.
async fn Work::audits(self : Work, told : @code.Told) -> Unit {
  for entity in self.program().audits {
    guard self.run.engine.codes.get(Audit(entity)) is Some(Audit(make)) else {
      raise @run.Stop::Broken("the record in \{entity} is missing")
    }
    let rows = make(told) catch {
      error => raise @run.Stop::from(error, at="the record in \{entity}")
    }
    for cells in rows {
      ignore(self.insert(entity, cells, { rule: recorded, arm: 0, node: 0, }))
    }
  }
  // Nothing hangs on them.
  self.queue.clear()
}

///|
/// The name under which the plan has the records of every dispatch.
let recorded : String = "record"

///|
/// The timers of the rows it has changed that have nothing left to wait for: they forget for which
/// moment they went off, so that the row may come to it anew.
async fn Work::silenced(
  self : Work,
  but : Array[@land.Fired],
) -> Array[@land.Fired] {
  let out : Array[@land.Fired] = []
  for timer in self.program().timers {
    for key, row in self.store.now.copy() {
      guard key.entity == timer.entity &&
        row is Some(row) &&
        !self.made.contains(key) &&
        self.is_new(key, row) else {
        continue
      }
      let eyes = self.eyes(host=Row(key), event=Row(key))
      let holds = self.ask(() => {
        self.quietly(() => @eval.holds(timer.while_, eyes))
      })
      if !holds && !but.iter().any(f => f.row == key && f.timer == timer.name) {
        out.push({ row: key, timer: timer.name, at: None, })
      }
    }
  }
  out
}
