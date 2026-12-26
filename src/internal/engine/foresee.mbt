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
/// of what causes it. Those are among them that it is only about once others have done what is foretold,
/// and where it is one or the other, both.
fn Work::hosts(
  self : Work,
  node : Int32,
  step : @plan.StepPlan,
  stand : Stand,
) -> (Array[Hosted], Array[(@plan.BranchPlan, @plan.ThenPlan)]) raise @eval.Short {
  let eyes = self.eyes(event=stand.event, was?=stand.was, hint=true)
  let unsure = self.unsure_for(node, step, stand)
  let entity = step.entity
  let row = (id : String) => Hosted::{
    row: Row({ entity, id, }),
    newborn: false,
  }
  let found = []
  let none = []
  let by_id = (id : @plan.Value, missing : @plan.ThenPlan?) => {
    if id is Text(id) && eyes.there({ entity, id, }) {
      found.push(row(id))
    } else if missing is Some(then) {
      // Where nothing is said of it the row is there for certain, and `apply` makes sure of that.
      none.push((@plan.BranchPlan::Missing, then))
    }
  }
  // Whether there is one that has this key now.
  let by_key = (key : Int32, of : @plan.Cells) => {
    let others = self.others_with_key(node, step, stand, key, of)
    let now = self.store.with_key(entity, key, of)
    if now is [id, ..] {
      found.push(row(id))
    }
    found.append(others)
    now is [_, ..]
  }
  match step.host {
    At(ById(ast, missing~)) =>
      for id in unsure.tell(ast, eyes, x => @eval.value(x, eyes)).values {
        by_id(id, missing)
      }
    At(ByMaybe(ast, none=nobody, missing~)) =>
      for id in unsure.tell(ast, eyes, x => @eval.value(x, eyes)).values {
        if id is Null {
          none.push((Nobody, nobody))
        } else {
          by_id(id, missing)
        }
      }
    At(OwnRow) => found.push(row(stand.event.id()))
    At(ByKey(key~, cells, missing~)) =>
      for of in self.cells_told(entity, cells, eyes, unsure, guess=true) {
        if !by_key(key, of) {
          none.push((Missing, missing))
        }
      }
    At(OrBorn(key~, cells, rest~)) => {
      let mut makes = false
      for of in self.cells_told(entity, cells, eyes, unsure, guess=true) {
        if !by_key(key, of) {
          makes = true
        }
      }
      if makes {
        for
          of in self.cells_told(
            entity,
            [..cells, ..rest],
            eyes,
            unsure,
            guess=false,
          ) {
          found.push({ row: Given(entity, "", of), newborn: true, })
        }
      }
    }
    Each(each) => {
      let firm = self.firm_for(node, step).where_
      let fits = (host : Hosted) => {
        let turning = self.turning_of(node, step, stand, host.row)
        firm
        .iter()
        .all(p => {
          asks_turned(p, entity, turning) ||
          (@eval.holds(p, on(eyes, host)) catch {
            Wrong(_) if host.row is Given(_, _, _) => true
            error => raise error
          })
        })
      }
      let anchors = unsure.tell(each.of, eyes, x => @eval.value(x, eyes)).values
      for of in anchors {
        guard of is Text(of) else { continue }
        for id in self.store.children({ entity, column: each.within, of, }) {
          let host = row(id)
          if fits(host) {
            found.push(host)
          }
        }
      }
      if each.with_new != Some(false) {
        for one in self.coming {
          guard one.entity == entity && one.layer <= self.root.layer_of(node) else {
            continue
          }
          let host = Hosted::{
            row: Given(entity, "", one.cells),
            newborn: false,
          }
          let of_it = match one.cells.get(each.within) {
            Some(to) => anchors.contains(to)
            // It cannot be told yet where it points.
            None => true
          }
          if of_it && fits(host) {
            found.push(host)
          }
        }
      }
    }
  }
  (found, none)
}

///|
/// The rows that are foretold to have this key by the time the turn of the rule comes.
fn Work::others_with_key(
  self : Work,
  node : Int32,
  step : @plan.StepPlan,
  stand : Stand,
  key : Int32,
  of : @plan.Cells,
) -> Array[Hosted] raise @eval.Short {
  let entity = step.entity
  let plan = self.store.key_plan(entity, key)
  let out = []
  for row, _ in self.turning {
    guard row.entity == entity else { continue }
    let turning = self.turning_of(node, step, stand, Row(row))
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
    guard one.entity == entity && one.layer <= self.root.layer_of(node) else {
      continue
    }
    let row = At::Given(entity, "", one.cells)
    let turning = self.turning_of(node, step, stand, row)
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
  let layer = self.root.layer_of(node)
  by.1 < layer ||
  (
    by.1 == layer &&
    by.0.line is Some(a) &&
    step.line is Some(b) &&
    a.place <= b.place
  )
}

///|
/// What is foretold to be written into this row before the turn of the rule comes: by other rules, and
/// by this one for another cause. For one cause it comes to a row once.
fn Work::turning_of(
  self : Work,
  node : Int32,
  step : @plan.StepPlan,
  stand : Stand,
  row : At,
) -> Turning {
  self.turning_by(row, t => {
    if t.step.name == step.name && t.layer == self.root.layer_of(node) {
      !(t.cause is Some(cause) && cause.same_row(stand.event))
    } else {
      self.found_by((t.step, t.layer), node, step)
    }
  })
}

///|
/// What is foretold to be written into this row by those.
fn Work::turning_by(self : Work, row : At, by : (Turned) -> Bool) -> Turning {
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
  for column, writes in all {
    let writes = writes.filter(by)
    if writes is [_, ..] {
      out[column] = writes
    }
  }
  out
}

///|
/// Whether it asks for one of these columns of the row it is about, or of that which causes it.
fn asks_turned(
  ast : @plan.Ast,
  entity : String,
  turning : Turning,
  of_event~ : Bool = false,
) -> Bool {
  guard !turning.is_empty() else { return false }
  let mut out = false
  ast.look(line=entity, me="", x => {
    if x is Column(Some(row), read) &&
      (if of_event { row is (Event | Was) } else { row is (Host | Line) }) &&
      read.hops() is [] &&
      read.path is Some(path) &&
      turning.contains(path.column) {
      out = true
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
  let firm = self.firm_for(node, step)
  let unsure = self.unsure_for(node, step, stand)
  for one in missing {
    let (branch, then) = one
    self.foretell_effects(
      stands,
      { ..from, branch, },
      step.entity,
      then,
      eyes,
      unsure,
    )
  }
  for host in hosts {
    let eyes = on(eyes, host)
    let unsure = self.unsure_for(node, step, stand, host=host.row)
    let turning = unsure.host
    if host.newborn && host.row is Given(entity, _, cells) {
      self.foretell_birth(stands, { ..from, branch: Newborn, }, entity, cells)
    }
    for i, arm in step.arms {
      let holds = try {
        match arm.if_ {
          Always | Otherwise => Some(true)
          When(cond) if !firm.arms[i] || asks_turned(cond, step.entity, turning) =>
            None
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
          unsure,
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
    _ => self.root.layer_of(from.node)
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
  unsure : Unsure,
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
        match self.cells_told(entity, [cell], eyes, unsure, guess=false) {
          [one] if one.get(cell.column) is Some(value) =>
            patch[cell.column] = value
          _ => lost.push(cell.column)
        }
      SetIfGiven(cell) =>
        match
          (Some(unsure.tell(cell.value, eyes, x => @eval.value(x, eyes))) catch {
            _ => None
          }) {
          Some({ values: [One(m)], sure: true, }) =>
            if m.get("to") is Some(value) {
              patch[cell.column] = value
            }
          Some({ values: [_], sure: true, }) => ()
          _ => lost.push(cell.column)
        }
      Moves(column~, from=_, to~, or_refuse=_) => {
        patch[column] = Text(to)
        moved.push((column, to, i))
      }
      Born(entity=_, _) => ()
      Remove => removes = Some(i)
      Rewrite(columns) => lost.append(columns)
    }
  }
  let eyes = { ..eyes, after: self.after(eyes, patch, lost, unsure), }
  for i, effect in effects {
    guard effect is Born(entity~, cells) else { continue }
    for one in self.cells_told(entity, cells, eyes, unsure, guess=false) {
      self.foretell_birth(stands, { ..from, effect: i, }, entity, one)
    }
  }
  if eyes.host is Some(host) && self.step_of(from) is Some(step) {
    let layer = self.root.layer_of(from.node)
    self.foretell_writes(host, step, layer, eyes.event, patch, lost)
  }
  guard eyes.host is Some(Row(key)) && self.store.get(key) is Some(row) else {
    return
  }
  let was = At::Kept(key, row.cells)
  if !patch.is_empty() || lost is [_, ..] {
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
/// The row a rule is about once it has done this to it. What cannot be told of it is left out.
fn Work::after(
  self : Work,
  eyes : Eyes,
  patch : @plan.Cells,
  lost : Array[String],
  unsure : Unsure,
) -> At? {
  let changed = (cells : @plan.Cells) => {
    let out : @plan.Cells = Map([])
    for column, value in cells {
      if !lost.contains(column) && !unsure.host.contains(column) {
        out[column] = value
      }
    }
    for column, value in patch {
      out[column] = value
    }
    out
  }
  match eyes.host {
    Some(Given(entity, id, cells)) => Some(Given(entity, id, changed(cells)))
    Some(Row(key)) =>
      match (self.store.get(key) catch { _ => None }) {
        Some(row) => Some(Kept(key, changed(row.cells)))
        None => None
      }
    _ => None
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
  cause : At?,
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
    match
      all
      .iter()
      .find_first(t => {
        t.value == value && t.layer == layer && t.step.name == step.name
      }) {
      Some(t) =>
        if t.cause is Some(before) &&
          !(cause is Some(cause) && cause.same_row(before)) {
          t.cause = None
          self.told += 1
        }
      None => {
        all.push({ value, step, layer, cause, })
        self.told += 1
      }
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
