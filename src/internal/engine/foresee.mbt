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
/// Which rows the rule is about when this causes it, and what is done where there is none. `node`: that
/// of what causes it. Those are among them that it is only about once others have done what is foretold.
fn Work::hosts(
  self : Work,
  node : Int32,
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
    At(ByKey(key~, cells, missing~)) => {
      let of = self.cells(entity, cells, eyes)
      let others = self.others_with_key(node, step, entity, key, of)
      match self.store.with_key(entity, key, of) {
        [id, ..] => ([row(id), ..others], None)
        [] => (others, Some((Missing, missing)))
      }
    }
    At(OrBorn(key~, cells, rest~)) => {
      let of = self.cells(entity, cells, eyes)
      let others = self.others_with_key(node, step, entity, key, of)
      match self.store.with_key(entity, key, of) {
        [id, ..] => ([row(id), ..others], None)
        [] => {
          for column, value in self.foretold_cells(entity, rest, eyes) {
            of[column] = value
          }
          ([{ row: Given(entity, "", of), newborn: true, }, ..others], None)
        }
      }
    }
    Each(each) => {
      guard @eval.value(each.of, eyes) is Text(of) else { return ([], None) }
      let out = []
      let staying = self.run.engine.index.staying.get(step.name).unwrap_or([])
      let fits = (host : Hosted) => {
        let turning = self.turning_of(node, step, host.row)
        staying
        .iter()
        .all(p => {
          asks_turned(p, entity, turning) ||
          (@eval.holds(p, on(eyes, host)) catch {
            Wrong(_) if host.row is Given(_, _, _) => true
            error => raise error
          })
        })
      }
      let ids = self.store.children({ entity, column: each.within, of, })
      for id in ids {
        let host = row(id)
        if fits(host) {
          out.push(host)
        }
      }
      for key, _ in self.turning {
        guard key.entity == entity && !ids.contains(key.id) else { continue }
        let host = row(key.id)
        if self.turning_of(node, step, host.row).get(each.within) is Some(all) &&
          all.iter().any(t => t.value is None || t.value == Some(Text(of))) &&
          fits(host) {
          out.push(host)
        }
      }
      if each.with_new != Some(false) {
        for one in self.coming {
          guard one.entity == entity && one.layer <= self.layer_of(node) else {
            continue
          }
          let host = Hosted::{
            row: Given(entity, "", one.cells),
            newborn: false,
          }
          if may_be(
              one.cells,
              self.turning_of(node, step, host.row),
              each.within,
              Text(of),
            ) &&
            fits(host) {
            out.push(host)
          }
        }
      }
      (out, None)
    }
  }
}

///|
/// The rows that are foretold to have this key by the time the turn of the rule comes.
fn Work::others_with_key(
  self : Work,
  node : Int32,
  step : @plan.StepPlan,
  entity : String,
  key : Int32,
  of : @plan.Cells,
) -> Array[Hosted] raise @eval.Short {
  let plan = self.store.key_plan(entity, key)
  let out = []
  for row, _ in self.turning {
    guard row.entity == entity else { continue }
    let turning = self.turning_of(node, step, Row(row))
    let turned = (column : String) => turning.contains(column)
    guard plan.columns.iter().any(turned) ||
      (plan.while_ is Some((state, _)) && turned(state)) else {
      continue
    }
    if self.store.get(row) is Some(found) &&
      plan.columns
      .iter()
      .all(c => may_be(found.cells, turning, c, of.get(c).unwrap_or(Null))) {
      out.push({ row: At::Row(row), newborn: false, })
    }
  }
  for one in self.coming {
    guard one.entity == entity && one.layer <= self.layer_of(node) else {
      continue
    }
    let row = At::Given(entity, "", one.cells)
    let turning = self.turning_of(node, step, row)
    if plan.columns
      .iter()
      .all(c => may_be(one.cells, turning, c, of.get(c).unwrap_or(Null))) {
      out.push({ row, newborn: false, })
    }
  }
  out
}

///|
/// Whether the column may come to this value. What a row that is foretold to be born does not have
/// cannot be told yet.
fn may_be(
  cells : @plan.Cells,
  turning : Turning,
  column : String,
  value : @plan.Value,
) -> Bool {
  (match cells.get(column) {
    Some(has) => has == value
    None => true
  }) ||
  (
    turning.get(column) is Some(all) &&
    all.iter().any(t => t.value is None || t.value == Some(value))
  )
}

///|
/// Whether what is done in this layer by the one may be found by the other, that is caused by the node.
fn Work::found_by(
  self : Work,
  by : (@plan.StepPlan, Int32),
  node : Int32,
  step : @plan.StepPlan,
) -> Bool {
  let layer = self.layer_of(node)
  by.1 < layer ||
  (
    by.1 == layer &&
    by.0.line is Some(a) &&
    step.line is Some(b) &&
    a.place <= b.place
  )
}

///|
/// What is foretold to be written into this row before the turn of the rule comes, by other rules than
/// this one.
fn Work::turning_of(
  self : Work,
  node : Int32,
  step : @plan.StepPlan,
  row : At,
) -> Turning {
  let all = match row {
    Row(key) | Kept(key, _) | Caused(key, _) => self.turning.get(key)
    Given(entity, _, cells) =>
      self.coming
      .iter()
      .find_first(o => o.entity == entity && o.cells == cells)
      .map(o => o.turning)
  }
  let out : Turning = Map([])
  guard all is Some(all) else { return out }
  for column, by in all {
    let by = by.filter(t => {
      !(t.step.name == step.name && t.layer == self.layer_of(node)) &&
      self.found_by((t.step, t.layer), node, step)
    })
    if by is [_, ..] {
      out[column] = by
    }
  }
  out
}

///|
/// In which layer the rules are done that this node causes, the first being 0.
fn Work::layer_of(self : Work, node : Int32) -> Int32 {
  for n = node, layer = 0 {
    match self.root.nodes[n].from {
      None => break layer
      Some({ branch: Decided | Recorded, .. }) => break layer + 1
      Some(from) => continue from.node, layer + 1
    }
  }
}

///|
/// Whether it asks for one of these columns of the row it is about, or goes on from there.
fn asks_turned(ast : @plan.Ast, entity : String, turning : Turning) -> Bool {
  guard !turning.is_empty() else { return false }
  let mut out = false
  ast.look(line=entity, me="", x => {
    if x is Column(Some(Host | Line), read) {
      let first = match read.hops() {
        [hop, ..] => Some(hop.via)
        [] => read.path.map(p => p.column)
      }
      if first is Some(column) && turning.contains(column) {
        out = true
      }
    }
  })
  out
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
  let (hosts, missing) = self.hosts(node, step, stand)
  let eyes = self.eyes(event=stand.event, was?=stand.was, hint=true)
  if missing is Some((branch, then)) {
    self.foretell_effects(stands, { ..from, branch, }, step.entity, then, eyes)
  }
  for host in hosts {
    let eyes = on(eyes, host)
    let turning = self.turning_of(node, step, host.row)
    if host.newborn && host.row is Given(entity, _, cells) {
      self.foretell_birth(stands, { ..from, branch: Newborn, }, entity, cells)
    }
    for i, arm in step.arms {
      let holds = try {
        match arm.if_ {
          Always | Otherwise => Some(true)
          When(cond) if asks_turned(cond, step.entity, turning) => None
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
  let layer = match from.branch {
    Decided | Recorded => 0
    _ => self.layer_of(from.node)
  }
  match
    self.coming.iter().find_first(o => o.entity == entity && o.cells == cells) {
    Some(one) =>
      if layer < one.layer {
        one.layer = layer
        self.told += 1
      }
    None => {
      self.coming.push({ entity, cells, layer, turning: Map([]), })
      self.told += 1
    }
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
  // The columns it writes of which it cannot be told yet what they come to.
  let lost = []
  let moved = []
  let mut removes = None
  for i, effect in effects {
    match effect {
      Set(cell) =>
        match self.foretold_cells(entity, [cell], eyes).get(cell.column) {
          Some(value) => patch[cell.column] = value
          None => lost.push(cell.column)
        }
      SetIfGiven(cell) =>
        match (Some(@eval.value(cell.value, eyes)) catch { _ => None }) {
          Some(One(m)) if m.get("to") is Some(value) =>
            patch[cell.column] = value
          Some(_) => ()
          None => lost.push(cell.column)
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
      Rewrite(columns) => lost.append(columns)
    }
  }
  if eyes.host is Some(host) && self.step_of(from) is Some(step) {
    self.foretell_writes(host, step, self.layer_of(from.node), patch, lost)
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
/// The rule a branch is of.
fn Work::step_of(self : Work, from : @plan.FromPlan) -> @plan.StepPlan? {
  self.run.engine.index.steps.get(from.rule)
}

///|
/// Remembers what the rule would write into this row.
fn Work::foretell_writes(
  self : Work,
  row : At,
  step : @plan.StepPlan,
  layer : Int32,
  patch : @plan.Cells,
  lost : Array[String],
) -> Unit {
  guard !patch.is_empty() || lost is [_, ..] else { return }
  let turning = match row {
    Row(key) | Kept(key, _) | Caused(key, _) =>
      self.turning.get_or_init(key, () => Map([]))
    Given(entity, _, cells) =>
      match
        self.coming
        .iter()
        .find_first(o => o.entity == entity && o.cells == cells) {
        Some(one) => one.turning
        None => return
      }
  }
  let write = (column : String, value : @plan.Value?) => {
    let all = turning.get_or_init(column, () => [])
    if !all
      .iter()
      .any(t => t.value == value && t.layer == layer && t.step.name == step.name) {
      all.push({ value, step, layer, })
      self.told += 1
    }
  }
  for column, value in patch {
    write(column, Some(value))
  }
  for column in lost {
    write(column, None)
  }
  if self.program().entity(step.entity) is Some(entity) {
    for c in entity.columns {
      if c.how is Tail(of, _) && (patch.contains(of) || lost.contains(of)) {
        write(c.name, None)
      }
    }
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
/// The rows of every node, as far as they can be told from the start. What one is foretold to do may let
/// another do more, so it is gone through until there is nothing more; where that takes too long, what is
/// left is held when its turn comes.
fn Work::foreseen(self : Work, start : Stand) -> Array[Array[Stand]] {
  self.coming.clear()
  self.turning.clear()
  for _ in 0..<most_rounds {
    let told = self.told
    let stands = self.foreseen_once(start)
    if self.told == told {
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
