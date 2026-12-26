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
) -> (Array[Hosted], (@plan.BranchPlan, @plan.ThenPlan)?) raise @eval.Short {
  let eyes = self.eyes(event=stand.event, was?=stand.was, hint=true)
  let entity = step.entity
  let row = (id : String) => Hosted::{
    row: Row({ entity, id, }),
    newborn: false,
  }
  let by_id = (id : @plan.Value, missing : @plan.ThenPlan?) => {
    if id is Text(id) && eyes.there({ entity, id, }) {
      ([row(id)], None)
    } else {
      // Where nothing is said of it the row is there for certain, and `apply` makes sure of that.
      ([], missing.map(then => (@plan.Missing, then)))
    }
  }
  match step.host {
    At(ById(ast, missing~)) => by_id(@eval.value(ast, eyes), missing)
    At(ByMaybe(ast, none~, missing~)) =>
      match @eval.value(ast, eyes) {
        Null => ([], Some((Nobody, none)))
        id => by_id(id, missing)
      }
    At(OwnRow) => ([row(stand.event.id())], None)
    At(ByKey(key~, cells, missing~)) =>
      match self.store.with_key(entity, key, self.cells(entity, cells, eyes)) {
        [id, ..] => ([row(id)], None)
        [] => ([], Some((Missing, missing)))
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
        if self
          .staying(step, each)
          .iter()
          .all(p => @eval.holds(p, on(eyes, host))) {
          out.push(host)
        }
      }
      if each.with_new != Some(false) {
        for one in self.coming {
          guard one.0 == entity else { continue }
          if one.1.get(each.within) is Some(up) && up != Text(of) {
            continue
          }
          let host = Hosted::{ row: Given(entity, "", one.1), newborn: false, }
          let fits = self
            .staying(step, each)
            .iter()
            .all(p => {
              @eval.holds(p, on(eyes, host)) catch {
                NotRead(_, _) as e => raise e
                Wrong(_) => true
              }
            })
          if fits {
            out.push(host)
          }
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
  place : Int32,
  stand : Stand,
) -> Unit raise @eval.Short {
  let from = step.from(node~, step=place, branch=Arm(0), effect=0)
  let (hosts, missing) = self.hosts(step, stand)
  let eyes = self.eyes(event=stand.event, was?=stand.was, hint=true)
  if missing is Some((branch, then)) {
    self.foretell_effects(stands, { ..from, branch, }, step.entity, then, eyes)
  }
  for host in hosts {
    let eyes = on(eyes, host)
    if host.newborn && host.row is Given(entity, _, cells) {
      self.foretell_birth(stands, { ..from, branch: Newborn, }, entity, cells)
    }
    for i, arm in step.arms {
      let holds = try {
        match arm.if_ {
          Always | Otherwise => Some(true)
          When(cond) => Some(@eval.holds(cond, eyes))
          Judged(_, _, _, ..) => None
        }
      } catch {
        _ => None
      }
      if !(holds is Some(false)) {
        self.foretell_effects(
          stands,
          { ..from, branch: Arm(i), },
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
/// Where the plan does not have it, whoever really does it is told so.
fn Work::child(
  self : Work,
  from : @plan.FromPlan,
  entity : String,
  happens : @plan.HappensPlan,
) -> Int32? {
  Some(self.root.child(from, entity, happens)) catch {
    _ => None
  }
}

///|
fn Work::foretell_birth(
  self : Work,
  stands : Array[Array[Stand]],
  from : @plan.FromPlan,
  entity : String,
  cells : @plan.Cells,
) -> Unit {
  if !self.coming.any(one => one.0 == entity && one.1 == cells) {
    self.coming.push((entity, cells))
  }
  let born = At::Given(entity, "", cells)
  let stand : Stand = { event: born, was: Some(born), }
  if self.child(from, entity, Born) is Some(n) {
    stands[n].push(stand)
  }
  for column, value in cells {
    if value is Text(state) &&
      self.child(from, entity, Enters(column~, state~)) is Some(n) {
      stands[n].push(stand)
    }
  }
}

///|
fn Work::foretell_effects(
  self : Work,
  stands : Array[Array[Stand]],
  from : @plan.FromPlan,
  entity : String,
  then : @plan.ThenPlan,
  eyes : Eyes,
) -> Unit raise @eval.Short {
  guard then is Apply(effects) else { return }
  let patch : @plan.Cells = Map([])
  let moved = []
  let mut removes = None
  for i, effect in effects {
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
        moved.push((column, to, i))
      }
      Born(entity~, cells) =>
        self.foretell_birth(
          stands,
          { ..from, effect: i, },
          entity,
          // The row after the change is not known here: whatever goes by it is left out.
          self.foretold_cells(entity, cells, eyes),
        )
      Remove => removes = Some(i)
      Rewrite(_) => ()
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
    let effect = then.change().unwrap_or(0)
    if self.child({ ..from, effect, }, entity, Changed([])) is Some(n) {
      stands[n].push(stand)
    }
    for one in moved {
      if self.child(
          { ..from, effect: one.2, },
          entity,
          Enters(column=one.0, state=one.1),
        )
        is Some(n) {
        // For the rules it causes, what it was is what it was when it had come into the state.
        stands[n].push({ event: stand.event, was: Some(stand.event), })
      }
    }
  }
  if removes is Some(effect) {
    self.foretell_removal(stands, { ..from, effect, }, key, row)
  }
}

///|
fn Work::foretell_removal(
  self : Work,
  stands : Array[Array[Stand]],
  from : @plan.FromPlan,
  key : @plan.RowKey,
  row : @plan.Stored,
) -> Unit raise @eval.Short {
  if self.child(from, key.entity, Removed) is Some(n) {
    let at = At::Kept(key, row.cells)
    stands[n].push({ event: at, was: Some(at), })
  }
  for one in self.removed_too(key.entity) {
    let (entity, column) = one
    for id in self.store.children({ entity, column, of: key.id, }) {
      let key = @plan.RowKey::{ entity, id, }
      if self.store.get(key) is Some(row) {
        self.foretell_removal(stands, from, key, row)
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
  self.coming.clear()
  for _ in 0..<5 {
    let known = self.coming.length()
    let stands = self.foreseen_once(start)
    if self.coming.length() == known {
      return stands
    }
  }
  self.foreseen_once(start)
}

///|
fn Work::foreseen_once(self : Work, start : Stand) -> Array[Array[Stand]] {
  let stands : Array[Array[Stand]] = self.root.nodes.map(_ => [])
  guard stands is [first, ..] else { return stands }
  first.push(start)
  if self.root.root is Asked(name) &&
    self.program().ask(name) is Some(ask) &&
    self.run.memory.decided.get(name) is Some(rows) {
    for one in rows {
      if ask.decided(one.0) is Some(from) {
        self.foretell_birth(stands, from, one.0, one.1)
      }
    }
  }
  for n, node in self.root.nodes {
    // The parent stands before the child, so that all rows of this one are known by now.
    guard stands[n] is [_, ..] else { continue }
    for i, step in self.program().caused_by(self.root.root, node) {
      for stand in stands[n].copy() {
        // What is missing is noted, and the whole is gone through again once it is there.
        self.foretell(stands, n, step, i, stand) catch {
          _ => ()
        }
      }
    }
  }
  stands
}
