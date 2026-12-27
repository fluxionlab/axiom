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
    row: eyes.row({ entity, id, }),
    newborn: false,
  }
  let found = []
  let none = []
  let by_id = (id : @plan.Value, missing : @plan.ThenPlan?) => {
    let there = id is Text(id) && eyes.there({ entity, id, })
    if there && id is Text(id) {
      found.push(row(id))
    }
    // Where nothing is said of it the row is there for certain, and `apply` makes sure of that.
    if missing is Some(then) &&
      !(there && id is Text(id) && self.stays(node, step, stand, id, [])) {
      none.push((@plan.BranchPlan::Missing, then))
    }
  }
  // Whether there is one that has this key now, and will have it.
  let by_key = (key : Int32, of : @plan.Cells) => {
    let others = self.others_with_key(node, step, stand, key, of)
    let now = self.keyed_now(entity, key, of)
    if now is [id, ..] {
      found.push(row(id))
    }
    found.append(others)
    let plan = self.store.key_plan(entity, key)
    let goes_by = plan.columns.copy()
    if plan.while_ is Some((state, _)) {
      goes_by.push(state)
    }
    now is [id, ..] && self.stays(node, step, stand, id, goes_by)
  }
  // Where the key cannot be told yet, it may come to be that of any row, and that of none. Of such a row nothing
  // is known; but what is done where one is found may be about others that are.
  let told = (cells : Array[@plan.CellPlan]) => {
    let sure = self.is_told(entity, cells, eyes, unsure)
    if !sure {
      found.push({ row: Given(entity, "", Map([])), newborn: false, })
    }
    sure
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
    At(ByKey(key~, cells, missing~)) => {
      let sure = told(cells)
      for of in self.cells_told(entity, cells, eyes, unsure, guess=true) {
        if !by_key(key, of) || !sure {
          none.push((Missing, missing))
        }
      }
    }
    At(OrBorn(key~, cells, rest~)) => {
      let mut makes = !told(cells)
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
          found.push({
            row: match self.foretold_as(entity, of) {
              Some(one) => one.at()
              None => Given(entity, "", of)
            },
            newborn: true,
          })
        }
      }
    }
    Each(each) => {
      // What cannot be told yet of the row that causes it keeps none out.
      let firm = self.firm_for(node, step).where_.filter(p => {
        !asks_untold(p, stand.event)
      })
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
      let there = []
      each_as_far(anchors, of => {
        guard of is Text(of) && !is_foretold(of) else { return }
        there.append(self.store.children({ entity, column: each.within, of, }))
      })
      // What the condition goes by may be of another row for each: all of them are read at once.
      each_as_far(there, id => {
        let host = row(id)
        if fits(host) {
          found.push(host)
        }
      })
      if each.with_new != Some(false) {
        each_as_far(self.coming, one => {
          guard one.entity == entity && self.meets(node, step, stand, one) else {
            return
          }
          let host = Hosted::{ row: one.at(), newborn: false, }
          let of_it = match one.cells.get(each.within) {
            Some(to) => anchors.contains(to)
            // It cannot be told yet where it points.
            None => true
          }
          if of_it && fits(host) {
            found.push(host)
          }
        })
      }
    }
  }
  (found, none)
}

///|
/// Whether this row is still there when the rule has its turn, with the same in these columns.
fn Work::stays(
  self : Work,
  node : Int32,
  step : @plan.StepPlan,
  stand : Stand,
  id : String,
  columns : Array[String],
) -> Bool {
  let row = At::Row({ entity: step.entity, id, })
  let turning = self.turning_of(node, step, stand, row)
  !turning.contains(GONE) && !columns.iter().any(c => turning.contains(c))
}

///|
/// Stands among the columns that are foretold to be written for the row itself, where it is foretold to be
/// taken away. No column has this name.
const GONE : String = ""

///|
/// So the names begin that foretold rows go by.
const FORETOLD : String = "foretold "

///|
fn is_foretold(id : String) -> Bool {
  id.has_prefix(FORETOLD)
}

///|
fn Foretold::at(self : Foretold) -> At {
  Given(self.entity, self.name, self.cells)
}

///|
/// The foretold row that goes by this name.
fn Work::foretold(self : Work, key : @plan.RowKey) -> Foretold? {
  guard is_foretold(key.id) &&
    self.coming_as.get(key.id) is Some(nth) &&
    self.coming[nth].entity == key.entity else {
    return None
  }
  Some(self.coming[nth])
}

///|
/// The foretold row that is born with this. Two that are born with the same are looked at as one.
fn Work::foretold_as(
  self : Work,
  entity : String,
  cells : @plan.Cells,
) -> Foretold? {
  self.coming_as.get(spelled(entity, cells)).map(nth => self.coming[nth])
}

///|
fn spelled(entity : String, cells : @plan.Cells) -> String {
  "\{entity} \{@names.spelled(One(cells))}"
}

///|
/// Whether the rule may find this new row when it has its turn. What it makes itself for this cause it
/// does not find.
fn Work::finds(
  self : Work,
  node : Int32,
  step : @plan.StepPlan,
  stand : Stand,
  one : Foretold,
) -> Bool {
  let layer = self.root.layer_of(node)
  one.layer < layer ||
  (one.layer == layer && !one.makers.iter().all(m => m.is_(step, stand)))
}

///|
/// The same for a rule that goes through a set. Of those of its own layer it finds only what one has made that is
/// said to come before it, or the rule itself for another cause: where nothing is said the layer is not begun.
fn Work::meets(
  self : Work,
  node : Int32,
  step : @plan.StepPlan,
  stand : Stand,
  one : Foretold,
) -> Bool {
  guard self.finds(node, step, stand, one) else { return false }
  one.layer < self.root.layer_of(node) ||
  one.makers
  .iter()
  .any(m => {
    if m.rule == step.name {
      return !m.is_(step, stand)
    }
    match self.run.engine.index.steps.get(m.rule) {
      Some(by) => self.found_by((by, one.layer), node, step)
      // The decision has handed it over.
      None => true
    }
  })
}

///|
fn Maker::is_(self : Maker, step : @plan.StepPlan, stand : Stand) -> Bool {
  self.rule == step.name && self.cause.same_row(stand.event)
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
  each_as_far(self.turning_as.who_may(entity, plan.columns, of), nth => {
    let row = self.turning_as.rows[nth]
    guard row.entity == entity else { return }
    let turning = self.turning_of(node, step, stand, Row(row))
    let turned = (column : String) => turning.contains(column)
    guard plan.columns.iter().any(turned) ||
      (plan.while_ is Some((state, _)) && turned(state)) else {
      return
    }
    if self.store.get(row) is Some(found) &&
      plan.columns
      .iter()
      .all(c => may_be(found.cells, turning, c, of.get(c).unwrap_or(Null))) {
      out.push({ row: At::Row(row), newborn: false, })
    }
  })
  for nth in self.coming_with.who_may(entity, plan.columns, of) {
    let one = self.coming[nth]
    guard one.entity == entity && self.finds(node, step, stand, one) else {
      continue
    }
    let row = one.at()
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
    Given(entity, id, _) =>
      self.foretold({ entity, id, }).map(one => one.turning)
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
  // Asked by itself, and not by an `if` within the condition below: written that way, the compiler of
  // November 2026 stops with a failed assertion when it links for js.
  let is_it = (row : @plan.Row) => {
    match row {
      Event | Was => of_event
      Host | Line => !of_event
      _ => false
    }
  }
  ast.look(line=entity, me="", x => {
    if x is Column(Some(row), read) &&
      is_it(row) &&
      read.hops() is [] &&
      read.path is Some(path) &&
      turning.contains(path.column) {
      out = true
    }
  })
  out
}

///|
/// Whether it asks for a column of what causes it that cannot be told yet: a row that is foretold to be born
/// does not have it.
fn asks_untold(ast : @plan.Ast, event : At) -> Bool {
  guard event is Given(_, _, cells) else { return false }
  let mut out = false
  ast.look(line="", me="", x => {
    if x is Column(Some(Event), read) &&
      !read.given &&
      (match (read.hops(), read.path) {
        ([hop, ..], _) => !cells.contains(hop.via)
        ([], Some(path)) => !cells.contains(path.column)
        ([], None) => false
      }) {
      out = true
    }
  })
  out
}

///|
/// In what is said of a sweep the row is the host, and it is the line as well.
fn on(eyes : Eyes, host : Hosted) -> Eyes {
  { ..eyes, host: Some(host.row), line: Some(host.row), }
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
  stands : Gathered,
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
  each_as_far(hosts, host => {
    let host = if host.newborn && host.row is Given(entity, _, cells) {
      let from = { ..from, branch: Newborn, }
      let maker = Maker::{ rule: step.name, cause: stand.event, }
      match self.foretell_birth(stands, from, entity, cells, maker, None) {
        Some(row) => { ..host, row, }
        None => return
      }
    } else {
      host
    }
    let eyes = on(eyes, host)
    let unsure = self.unsure_for(node, step, stand, host=host.row)
    let turning = unsure.host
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
  })
}

///|
/// Tells it of each of them, also where something is still to be read for one before it. So whatever is missing
/// for any is noted, and is read for all at once.
fn[A] each_as_far(
  all : Array[A],
  tell : (A) -> Unit raise @eval.Short,
) -> Unit raise @eval.Short {
  let mut lacks : @eval.Short? = None
  for one in all {
    tell(one) catch {
      NotRead(_, _) as error => lacks = Some(error)
      error => raise error
    }
  }
  if lacks is Some(error) {
    raise error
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
/// `of`: the row of which it comes. None where there cannot be such a one.
fn Work::foretell_birth(
  self : Work,
  stands : Gathered,
  from : @plan.FromPlan,
  entity : String,
  cells : @plan.Cells,
  maker : Maker,
  of : At?,
) -> At? {
  let layer = match from.branch {
    Decided => 0
    _ => self.root.layer_of(from.node)
  }
  let its = "\{from.node}.\{from.step}.\{@debug.to_string(from.branch)}.\{from.effect}"
  let (nth, by) = match of {
    Some(Given(entity, id, _)) if self.foretold({ entity, id, }) is Some(of) &&
      of.layer == layer => (of.nth + 1, "\{of.by} \{its}")
    _ => (1, its)
  }
  // Each has its turn once, so what makes a row out of what another has made comes to an end. The
  // first of them may also have been handed over by the decision.
  if nth > 1 && self.makers.get(layer) is Some(most) && nth > most + 1 {
    return None
  }
  let one = match self.foretold_as(entity, cells) {
    Some(one) => {
      if layer < one.layer {
        one.layer = layer
        self.comes_by(one, nth, by)
        one.makers.clear()
        self.told += 1
      } else if layer == one.layer && nth < one.nth {
        self.comes_by(one, nth, by)
        self.told += 1
      }
      one
    }
    None => {
      // There may be as many ways to make one out of another as there are orders of those that do. How many rows
      // are made in each of them is another matter: that is told by how many there are to begin with.
      if nth > 1 &&
        !self.coming_by.contains(by) &&
        self.coming_by.length() >= most_ways_out_of_new {
        self.cut_short = true
        return None
      }
      let name = "\{FORETOLD}\{self.coming.length()}"
      let turning : Turning = Map([])
      let one = Foretold::{
        name,
        entity,
        cells,
        layer,
        makers: [],
        nth: 1,
        by: "",
        turning,
      }
      self.comes_by(one, nth, by)
      self.coming_as[name] = self.coming.length()
      self.coming_as[spelled(entity, cells)] = self.coming.length()
      self.coming.push(one)
      self.coming_with.add(self.program(), { entity, id: name, }, [Some(cells)])
      self.told += 1
      one
    }
  }
  if layer == one.layer &&
    !one.makers
    .iter()
    .any(m => m.rule == maker.rule && m.cause.same_row(maker.cause)) {
    one.makers.push(maker)
    self.told += 1
  }
  let born = one.at()
  let stand : Stand = { event: born, was: Some(born), }
  if self.child(from, entity, Born) is Some(n) {
    stand.goes_to(stands, n)
  }
  for column, value in cells {
    if value is Text(state) &&
      self.child(from, entity, Enters(column~, state~)) is Some(n) {
      stand.goes_to(stands, n)
    }
  }
  Some(born)
}

///|
/// The rows of every node, and where each of them is to be found: a row that is there already is not put
/// there once more.
priv struct Gathered {
  stands : Array[Array[Stand]]
  /// Of each node, by the entity and the id of what has caused it.
  of_row : Array[Map[(String, String), Array[Int32]]]
}

///|
fn Gathered::new(nodes : Int32) -> Gathered {
  {
    stands: Array::makei(nodes, _ => []),
    of_row: Array::makei(nodes, _ => Map([])),
  }
}

///|
fn Gathered::put(self : Gathered, node : Int32, stand : Stand) -> Unit {
  self.of_row[node]
  .get_or_init((stand.event.entity(), stand.event.id()), () => [])
  .push(self.stands[node].length())
  self.stands[node].push(stand)
}

///|
/// In so many ways new rows are foretold that are made out of new ones of the same layer: by one rule after
/// another. What is made in further ways is held when its turn comes.
let most_ways_out_of_new : Int32 = 200

///|
/// The row is known to be made so soon, and by these rules.
fn Work::comes_by(
  self : Work,
  one : Foretold,
  nth : Int32,
  by : String,
) -> Unit {
  if one.nth > 1 {
    match self.coming_by.get(one.by) {
      Some(many) if many > 1 => self.coming_by[one.by] = many - 1
      _ => self.coming_by.remove(one.by)
    }
  }
  if nth > 1 {
    self.coming_by[by] = self.coming_by.get(by).unwrap_or(0) + 1
  }
  one.nth = nth
  one.by = by
}

///|
/// Adds it to those of a node, where it is not among them.
fn Stand::goes_to(self : Stand, all : Gathered, node : Int32) -> Unit {
  let same = (a : At, b : At) => a.same_row(b) && cells_of(a) == cells_of(b)
  if all.of_row[node].get((self.event.entity(), self.event.id())) is Some(at) {
    for i in at {
      let one = all.stands[node][i]
      if same(one.event, self.event) &&
        (match (one.was, self.was) {
          (Some(a), Some(b)) => same(a, b)
          (None, None) => true
          _ => false
        }) {
        return
      }
    }
  }
  all.put(node, self)
}

///|
fn Work::foretell_effects(
  self : Work,
  stands : Gathered,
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
      let maker = match (self.step_of(from), eyes.event) {
        (Some(step), Some(cause)) => Maker::{ rule: step.name, cause, }
        _ => continue
      }
      let from = { ..from, effect: i, }
      ignore(self.foretell_birth(stands, from, entity, one, maker, eyes.host))
    }
  }
  if eyes.host is Some(host) && self.step_of(from) is Some(step) {
    let layer = self.root.layer_of(from.node)
    self.foretell_writes(host, step, layer, eyes.event, patch, lost)
  }
  // The row before this, and with other cells.
  let (was, now) : (At, (@plan.Cells) -> At) = match eyes.host {
    Some(Row(key)) => {
      guard self.store.get(key) is Some(row) else { return }
      (Kept(key, row.cells), cells => Kept(key, cells))
    }
    Some(Given(entity, id, cells)) if is_foretold(id) =>
      (Given(entity, id, cells), cells => Given(entity, id, cells))
    _ => return
  }
  if (!patch.is_empty() || lost is [_, ..]) && cells_of(was) is Some(cells) {
    let cells = cells.copy()
    for column, value in patch {
      cells[column] = value
    }
    let stand : Stand = { event: now(cells), was: Some(was), }
    let effect = then.change().unwrap_or(0)
    if self.child({ ..from, effect, }, entity, Changed([])) is Some(n) {
      stand.goes_to(stands, n)
    }
    for one in moved {
      if self.child(
          { ..from, effect: one.2, },
          entity,
          Enters(column=one.0, state=one.1),
        )
        is Some(n) {
        // For the rules it causes, what it was is what it was when it had come into the state.
        Stand::{ event: stand.event, was: Some(stand.event), }.goes_to(
          stands, n,
        )
      }
    }
  }
  if removes is Some(effect) && self.step_of(from) is Some(step) {
    let by = (step, self.root.layer_of(from.node), eyes.event)
    self.foretell_removal(stands, { ..from, effect, }, entity, was, by, Map([]))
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
  let (key, turning, by_value) = match row {
    Row(key) | Kept(key, _) | Caused(key, _) => {
      if !self.turning.contains(key) {
        self.turning_as.add(self.program(), key, self.store.known(key))
      }
      (key, self.turning.get_or_init(key, () => Map([])), self.turning_as)
    }
    Given(entity, id, _) =>
      match self.foretold({ entity, id, }) {
        Some(one) => ({ entity, id, }, one.turning, self.coming_with)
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
        by_value.comes_to(self.program(), key, column, value)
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
/// `been`: the rows met on the way. Each goes once, however many ways lead to it.
fn Work::foretell_removal(
  self : Work,
  stands : Gathered,
  from : @plan.FromPlan,
  entity : String,
  at : At,
  by : (@plan.StepPlan, Int32, At?),
  been : Map[@plan.RowKey, Unit],
) -> Unit raise @eval.Short {
  if at is (Row(key) | Kept(key, _) | Caused(key, _)) {
    guard !been.contains(key) else { return }
    been[key] = ()
  }
  self.foretell_writes(at, by.0, by.1, by.2, Map([]), [GONE])
  if self.child(from, entity, Removed) is Some(n) {
    Stand::{ event: at, was: Some(at), }.goes_to(stands, n)
  }
  let of = at.id()
  each_as_far(self.removed_too(entity), one => {
    let (entity, column) = one
    if !is_foretold(of) {
      each_as_far(self.store.children({ entity, column, of, }), id => {
        let key = @plan.RowKey::{ entity, id, }
        if self.store.get(key) is Some(row) {
          self.foretell_removal(
            stands,
            from,
            entity,
            Kept(key, row.cells),
            by,
            been,
          )
        }
      })
    }
    each_as_far(self.coming, one => {
      if one.entity == entity && one.cells.get(column) == Some(Text(of)) {
        self.foretell_removal(stands, from, entity, one.at(), by, been)
      }
    })
  })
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
/// The rows of every node, as far as they can be told from these, each at its node: from the start, or from
/// what has caused the layer that begins. What one is foretold to do may let another do more, so it is gone
/// through until there is nothing more; where that takes too long, what is left is held when its turn comes.
/// `rule`: of all these cause, only this one.
fn Work::foreseen(
  self : Work,
  from : Array[(Int32, Stand)],
  rule? : String,
) -> Array[Array[Stand]] {
  self.coming.clear()
  self.coming_as.clear()
  self.coming_with.clear()
  self.coming_by.clear()
  self.makers.clear()
  self.turning.clear()
  self.turning_as.clear()
  for _ in 0..<most_rounds {
    let told = self.told
    let stands = self.foreseen_once(from, rule?)
    self.count_makers(stands)
    if self.told == told {
      return stands
    }
  }
  self.cut_short = true
  self.foreseen_once(from, rule?)
}

///|
/// How many rules can make rows in each layer, one for each of its causes.
fn Work::count_makers(self : Work, stands : Array[Array[Stand]]) -> Unit {
  let out : Map[Int32, Int32] = Map([])
  for n, node in self.root.nodes {
    let steps = self
      .program()
      .caused_by(self.root.root, node)
      .filter(makes_rows)
      .length()
    let layer = self.root.layer_of(n)
    out[layer] = out.get(layer).unwrap_or(0) + steps * stands[n].length()
  }
  for layer, many in out {
    if self.makers.get(layer) != Some(many) {
      self.makers[layer] = many
      self.told += 1
    }
  }
}

///|
fn makes_rows(step : @plan.StepPlan) -> Bool {
  let makes = (then : @plan.ThenPlan) => {
    then is Apply(effects) && effects.iter().any(e => e is Born(_, ..))
  }
  step.arms.iter().any(arm => makes(arm.then)) ||
  (match step.host {
    At(OrBorn(_, ..)) => true
    At(ById(_, missing=Some(then))) | At(ByKey(_, missing=then, ..)) =>
      makes(then)
    At(ByMaybe(_, none~, missing~)) =>
      makes(none) || (missing is Some(then) && makes(then))
    _ => false
  })
}

///|
fn Work::foreseen_once(
  self : Work,
  from : Array[(Int32, Stand)],
  rule? : String,
) -> Array[Array[Stand]] {
  let stands = Gathered::new(self.root.nodes.length())
  guard !stands.stands.is_empty() else { return stands.stands }
  for one in from {
    stands.put(one.0, one.1)
  }
  if from is [(0, start)] &&
    self.root.root is Asked(name) &&
    self.program().ask(name) is Some(ask) &&
    self.run.memory.decided.get(name) is Some(rows) {
    for one in rows {
      if ask.decided(one.0) is Some(from) {
        let maker = Maker::{ rule: name, cause: start.event, }
        ignore(self.foretell_birth(stands, from, one.0, one.1, maker, None))
      }
    }
  }
  for n, node in self.root.nodes {
    // The parent stands before the child, so that all rows of this one are known by now.
    guard stands.stands[n] is [_, ..] else { continue }
    let starts = rule is Some(_) && from.iter().any(one => one.0 == n)
    for i, step in self.program().caused_by(self.root.root, node) {
      if starts && rule is Some(rule) && step.name != rule {
        continue
      }
      for stand in stands.stands[n].copy() {
        // What is missing is noted, and the whole is gone through again once it is there.
        self.foretell(stands, n, step, i, stand) catch {
          _ => ()
        }
      }
    }
  }
  stands.stands
}
