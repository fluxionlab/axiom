///|
/// A row of a node: what the lines of the plan speak of when they say `Event`.
priv struct Stand {
  event : At
  was : At?
}

///|
/// A row a rule is about, or the one it would give birth to.
priv struct Hosted {
  row : At
  newborn : Bool
}

///|
/// Which rows the rule is about when this causes it, and what is done where there is none.
fn Work::hosts(
  self : Work,
  step : @plan.StepPlan,
  stand : Stand,
) -> (Array[Hosted], @plan.ThenPlan?) raise @eval.Short {
  let eyes = self.eyes(event=stand.event, was?=stand.was, hint=true)
  let entity = step.entity
  let row = (id : String) => Hosted::{
    row: Row({ entity, id, }),
    newborn: false,
  }
  let by_id = (id : @plan.Value, missing : @plan.ThenPlan) => {
    if id is Text(id) && eyes.there({ entity, id, }) {
      ([row(id)], None)
    } else {
      ([], Some(missing))
    }
  }
  match step.host {
    At(ById(ast, missing~)) => by_id(@eval.value(ast, eyes), missing)
    At(ByMaybe(ast, none~, missing~)) =>
      match @eval.value(ast, eyes) {
        Null => ([], Some(none))
        id => by_id(id, missing)
      }
    At(OwnRow) => ([row(stand.event.id())], None)
    At(ByKey(key~, cells, missing~)) =>
      match self.store.with_key(entity, key, self.cells(entity, cells, eyes)) {
        [id, ..] => ([row(id)], None)
        [] => ([], Some(missing))
      }
    At(OrBorn(key~, cells, rest~)) => {
      let of = self.cells(entity, cells, eyes)
      match self.store.with_key(entity, key, of) {
        [id, ..] => ([row(id)], None)
        [] => {
          for column, value in self.foretold_cells(entity, rest, eyes) {
            of[column] = value
          }
          ([{ row: Given(entity, "", of), newborn: true, }], None)
        }
      }
    }
    Each(each) => {
      guard @eval.value(each.of, eyes) is Text(of) else { return ([], None) }
      let out = []
      for id in self.store.children({ entity, column: each.within, of, }) {
        let host = row(id)
        if @eval.holds(each.where_, on(eyes, host)) {
          out.push(host)
        }
      }
      (out, None)
    }
  }
}

///|
/// In what is said of a sweep the row is the host, and it is the line as well.
fn on(eyes : Eyes, host : Hosted) -> Eyes {
  { ..eyes, host: Some(host.row), line: Some(host.row), newborn: host.newborn, }
}

///|
/// What each column is given, as the type of the column has it.
fn Work::cells(
  self : Work,
  entity : String,
  cells : Array[@plan.CellPlan],
  eyes : Eyes,
) -> @plan.Cells raise @eval.Short {
  let out : @plan.Cells = Map([])
  for cell in cells {
    out[cell.column] = self.cell(entity, cell, eyes)
  }
  out
}

///|
fn Work::cell(
  self : Work,
  entity : String,
  cell : @plan.CellPlan,
  eyes : Eyes,
) -> @plan.Value raise @eval.Short {
  guard self.program().entity(entity) is Some(plan) &&
    plan.column(cell.column) is Some(column) else {
    raise Wrong("\{entity} has no column \{cell.column}")
  }
  @eval.value_for(cell.value, column.ty, eyes)
}

///|
/// The same as far as it can be told yet: what is still missing in the store is noted, and what
/// cannot be told is left out.
fn Work::foretold_cells(
  self : Work,
  entity : String,
  cells : Array[@plan.CellPlan],
  eyes : Eyes,
) -> @plan.Cells {
  let out : @plan.Cells = Map([])
  for cell in cells {
    if (Some(self.cell(entity, cell, eyes)) catch { _ => None }) is Some(value) {
      out[cell.column] = value
    }
  }
  out
}

///|
/// What would become of it if the rule were done now: the rows of each node below this one. Only a
/// guess, so that what it takes can be held from the start; what is guessed wrong is found out when
/// it happens.
fn Work::foretell(
  self : Work,
  stands : Array[Array[Stand]],
  node : Int32,
  step : @plan.StepPlan,
  stand : Stand,
) -> Unit raise @eval.Short {
  let (hosts, missing) = self.hosts(step, stand)
  let eyes = self.eyes(event=stand.event, was?=stand.was, hint=true)
  if missing is Some(then) {
    self.foretell_effects(stands, node, step.name, step.entity, then, eyes)
  }
  for host in hosts {
    let eyes = on(eyes, host)
    if host.newborn && host.row is Given(entity, _, cells) {
      self.foretell_birth(stands, node, step.name, entity, cells)
    }
    for arm in step.arms {
      let holds = try {
        match arm.if_ {
          Always | Otherwise => Some(true)
          When(cond) => Some(@eval.holds(cond, eyes))
          Judged(_, _, _) => None
        }
      } catch {
        _ => None
      }
      if !(holds is Some(false)) {
        self.foretell_effects(
          stands,
          node,
          step.name,
          step.entity,
          arm.then,
          eyes,
        )
      }
      if holds is Some(true) {
        break
      }
    }
  }
}

///|
fn Work::foretell_birth(
  self : Work,
  stands : Array[Array[Stand]],
  node : Int32,
  rule : String,
  entity : String,
  cells : @plan.Cells,
) -> Unit {
  let born = At::Given(entity, "", cells)
  let stand : Stand = { event: born, was: Some(born), }
  if self.root.child(node, rule, entity, h => h is Born) is Some(n) {
    stands[n].push(stand)
  }
  for column, value in cells {
    if value is Text(state) &&
      self.root.child(node, rule, entity, h => {
        h is Enters(column=c, state=s) && c == column && s == state
      })
      is Some(n) {
      stands[n].push(stand)
    }
  }
}

///|
fn Work::foretell_effects(
  self : Work,
  stands : Array[Array[Stand]],
  node : Int32,
  rule : String,
  entity : String,
  then : @plan.ThenPlan,
  eyes : Eyes,
) -> Unit raise @eval.Short {
  guard then is Apply(effects) else { return }
  let patch : @plan.Cells = Map([])
  let moved = []
  for effect in effects {
    match effect {
      Set(cell) =>
        for column, value in self.foretold_cells(entity, [cell], eyes) {
          patch[column] = value
        }
      SetIfGiven(cell) =>
        if (@eval.value(cell.value, eyes) catch { _ => Null }) is One(m) &&
          m.get("to") is Some(value) {
          patch[cell.column] = value
        }
      Moves(column~, from=_, to~, or_refuse=_) => {
        patch[column] = Text(to)
        moved.push((column, to))
      }
      Born(entity~, cells) =>
        self.foretell_birth(
          stands,
          node,
          rule,
          entity,
          // The row after the change is not known here: whatever goes by it is left out.
          self.foretold_cells(entity, cells, eyes),
        )
      Remove | Rewrite(_) => ()
    }
  }
  guard eyes.host is Some(Row(key)) && self.store.get(key) is Some(row) else {
    return
  }
  let was = At::Kept(key, row.cells)
  if !patch.is_empty() {
    let cells = row.cells.copy()
    for column, value in patch {
      cells[column] = value
    }
    let stand : Stand = { event: Kept(key, cells), was: Some(was), }
    if self.root.child(node, rule, entity, h => h is Changed(_)) is Some(n) {
      stands[n].push(stand)
    }
    for one in moved {
      if self.root.child(node, rule, entity, h => {
          h is Enters(column=c, state=s) && c == one.0 && s == one.1
        })
        is Some(n) {
        // For the rules it causes, what it was is what it was when it had come into the state.
        stands[n].push({ event: stand.event, was: Some(stand.event), })
      }
    }
  }
  if effects.iter().any(e => e is Remove) {
    self.foretell_removal(stands, node, rule, key, row)
  }
}

///|
fn Work::foretell_removal(
  self : Work,
  stands : Array[Array[Stand]],
  node : Int32,
  rule : String,
  key : @plan.RowKey,
  row : @plan.Stored,
) -> Unit raise @eval.Short {
  if self.root.child(node, rule, key.entity, h => h is Removed) is Some(n) {
    let at = At::Kept(key, row.cells)
    stands[n].push({ event: at, was: Some(at), })
  }
  for one in self.removed_too(key.entity) {
    let (entity, column) = one
    for id in self.store.children({ entity, column, of: key.id, }) {
      let key = @plan.RowKey::{ entity, id, }
      if self.store.get(key) is Some(row) {
        self.foretell_removal(stands, node, rule, key, row)
      }
    }
  }
}

///|
/// The columns that point at a row of this entity and take their own row along when it goes.
fn Work::removed_too(self : Work, entity : String) -> Array[(String, String)] {
  self.pointing_at(entity).filter(x => x.2).map(x => (x.0, x.1))
}

///|
/// Every column that points at rows of this entity, and whether its row goes with the one it points
/// at.
fn Work::pointing_at(
  self : Work,
  entity : String,
) -> Array[(String, String, Bool)] {
  let out = []
  for e in self.program().entities {
    for c in e.columns {
      if c.ty.points_to() == Some(entity) {
        let too = self.program().limits_of(e.name) is Some(limits) &&
          limits.on_remove.get(c.name) is Some(RemoveToo)
        out.push((e.name, c.name, too))
      }
    }
  }
  out
}

///|
/// The rows of every node, as far as they can be told from the start.
fn Work::foreseen(self : Work, start : Stand) -> Array[Array[Stand]] {
  let stands : Array[Array[Stand]] = self.root.nodes.map(_ => [])
  guard stands is [first, ..] else { return stands }
  first.push(start)
  for n, node in self.root.nodes {
    // The parent stands before the child, so that all rows of this one are known by now.
    let done : Array[String] = []
    for child in self.root.nodes {
      guard child.from is Some({ node: parent, rule, .. }) && parent == n else {
        continue
      }
      guard !done.contains(rule) &&
        self.run.engine.index.steps.get(rule) is Some(step) else {
        continue
      }
      done.push(rule)
      for stand in stands[n].copy() {
        // What is missing is noted, and the whole is gone through again once it is there.
        self.foretell(stands, n, step, stand) catch {
          _ => ()
        }
      }
    }
    ignore(node)
  }
  stands
}
