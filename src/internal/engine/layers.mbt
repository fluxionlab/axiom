// Done in layers. Whatever a thing has caused is done as one layer: every rule of it reads the rows
// as the layer found them, and none sees what another of the same layer does. What they have done is
// then put together, the totals follow, and what that has caused is the next layer.

///|
/// One thing a turn has done to a row.
priv enum Op {
  /// These columns become this; of those that were only added to, by how much.
  Up(@plan.RowKey, @plan.Cells, Map[String, Int64], Doing)
  In(@plan.RowKey, @plan.Cells, Made, Doing)
  Out(@plan.RowKey, Doing)
}

///|
/// One rule to be done for one thing that has happened; of a set, for one row of it.
priv struct Call {
  step : @plan.StepPlan
  /// Which of the rules it causes this is: by that the plan knows it.
  place : Int32
  event : Happened
  row : String?
  /// Its place among the rows of the set, where an order was chosen.
  rank : Int32?
  /// Its place among all that meet, where that was said.
  line : Array[(@plan.Value, Bool)]?
}

///|
/// What came of it.
priv struct Ran {
  call : Call
  work : Work
  turn : Turn
  ops : Array[Op]
  /// Who is to be on record for what: what it has done by itself, where nothing says that it comes after
  /// others who do the same.
  origins : Map[@plan.RowKey, @land.Origins]
  /// Which row it was about.
  host : @plan.RowKey?
  err : @run.Stop?
}

///|
/// The same dispatch over other rows, with a ledger of its own.
fn Work::fork(self : Work, now : Touched) -> Work {
  {
    ..self,
    store: { ..self.store, now, },
    queue: [],
    entered: [],
    passed: [],
    reached: self.reached.copy(),
    made: self.made.copy(),
    come_upon: [],
    origins: Map([]),
    swept: [],
    ops: Some([]),
    met: false,
    ledger: {
      ..Ledger::new(),
      turns: self.ledger.turns,
      clock: self.ledger.clock,
      other_way: self.ledger.other_way,
    },
  }
}

///|
/// The moment is that of the whole dispatch, whoever has asked for it.
fn Work::same_moment(self : Work, other : Work) -> Unit {
  self.now = other.now
  self.now_used = self.now_used || other.now_used
  self.now_with = other.now_with
}

///|
/// All that follows from where it starts.
async fn Work::layers(self : Work) -> Unit {
  try self.each_layer() catch {
    @run.Stop::Broken(_) as error => {
      self.nothing_points_at_removed()
      raise error
    }
    error => raise error
  } noraise {
    _ => self.nothing_points_at_removed()
  }
}

///|
async fn Work::each_layer(self : Work) -> Unit {
  let first = []
  let rest = []
  for one in self.queue {
    if one.kind is Start {
      first.push(one)
    } else {
      rest.push(one)
    }
  }
  self.queue.clear()
  self.queue.append(rest)
  // What the decision has handed over is of this layer too: the rules read what it has read.
  self.layer(first, Touched::new(), 0, self.store.now.keys().collect())
  while self.queue is [_, ..] {
    guard self.layer < 100 else {
      raise @run.Stop::Broken("one rule causes another without end")
    }
    let events = self.queue.copy()
    self.queue.clear()
    self.layer(events, self.store.now.copy(), self.entered.length(), [])
  }
  self.run.engine.note("layers \{self.layer}")
}

///|
/// One layer. `entered`: the states entered before it. `touched`: the rows the decision has put
/// there.
async fn Work::layer(
  self : Work,
  events : Array[Happened],
  start : Touched,
  entered : Int32,
  touched : Array[@plan.RowKey],
) -> Unit {
  let ledger = self.ledger
  self.layer += 1
  let was = self.fork(start)
  // What the first one causes was foreseen from the start.
  if self.layer > 1 {
    was.hold_ahead(events)
    self.same_moment(was)
  }
  let lined = []
  for event in events {
    for rule in self.rules_of(event) {
      if rule.line is Some(line) {
        let stand = event.stand(was)
        let eyes = was.eyes(event=stand.event, was?=stand.was)
        for by in line.by {
          lined.push((by.0, eyes))
        }
      }
    }
  }
  was.read_ahead(lined, one => ignore(@eval.value(one.0, one.1)))
  let calls : Array[Call] = []
  for event in events {
    calls.append(self.calls_of(event, was))
  }
  if ledger.other_way {
    calls.rev_in_place()
  }
  let order = self.in_order(was, calls, start, start.is_empty())
  // From here on it is known what each has done.
  for one in order {
    ledger.clock = if one.work.ledger.clock > ledger.clock {
      one.work.ledger.clock
    } else {
      ledger.clock
    }
  }
  for one in order {
    for at, asked in one.work.ledger.asked {
      ledger.asked[at] = asked
    }
    for at, asked in one.work.ledger.asked_all {
      ledger.asked_all[at] = asked
    }
  }
  let touched = touched.copy()
  // From here on it has what was computed there before anything of this layer.
  ledger.totals.clear()
  self.sets_ahead(self.come_to(order))
  for one in order {
    self.take_over(one, touched)
    self.says_the_same(one, start)
  }
  self.together(order, start)
  self.settle_entered(entered, start)
  for i, h in self.queue {
    if h.row is Some(row) && self.store.now.get(row) is Some(Some(_)) {
      self.queue[i] = { ..h, cells: self.cells_now(row), }
    }
  }
  ledger.turn = None
  ledger.totals.clear()
  ledger.lines.clear()
  let came = self.still_there(self.entered[entered:].to_owned())
  self.gates_hold(came)
  self.gated = self.entered.length()
  let seen : Map[@plan.RowKey, Unit] = Map([])
  for row in touched {
    seen[row] = ()
  }
  for row, _ in self.ledger.stands_for {
    if self.store.now.get(row) is Some(Some(_)) {
      seen[row] = ()
    }
  }
  let doors = self.run.engine.index.shut
  let come = seen.keys().collect()
  let kept = AsKept::new(self, start)
  for door in doors {
    self.doors_ahead(door, come, start)
    let late = []
    for row in come {
      if self.comes_too_late(door, row, start) {
        late.push(row)
      }
    }
    if late is [_, ..] {
      kept.or_refuse(door, late)
    }
  }
  let judged = came is [_, ..] ||
    seen.iter().any(one => doors.iter().any(d => d.entity == one.0.entity))
  if judged &&
    self.store.now
    .iter()
    .any(one => one.1 is Some(row) && self.says_of_somebody(row)) {
    self.passed.push({
      start,
      now: self.store.now.copy(),
      came,
      touched: seen.keys().collect(),
    })
  }
}

///|
/// What the row was when the layer began; none where it was not there.
async fn Work::at_start(
  self : Work,
  key : @plan.RowKey,
  start : Touched,
) -> @plan.Stored? {
  match start.get(key) {
    Some(found) => found
    None if self.made.contains(key) => None
    None => self.ask(() => self.store.before(key))
  }
}

///|
/// Only what a row has come to when the layer ends has happened. Where it has gone through a state on
/// the way, or is back where it was, nothing comes of that, and it is not asked what that state asks.
async fn Work::settle_entered(
  self : Work,
  entered : Int32,
  start : Touched,
) -> Unit {
  let truly = async fn(key : @plan.RowKey, column : String, state : String) {
    guard self.ask(() => self.store.get(key)) is Some(row) &&
      row.cells.get(column) == Some(Text(state)) else {
      return false
    }
    match self.at_start(key, start) {
      Some(was) => was.cells.get(column) != Some(Text(state))
      None => true
    }
  }
  // Where a row has been there twice, the last time is the one that counts.
  let last : Map[(@plan.RowKey, String, String), Int32] = Map([])
  let new = self.entered[entered:].to_owned()
  for i, one in new {
    last[(one.row, one.column, one.state)] = i
  }
  self.entered.truncate(entered)
  for i, one in new {
    if last.get((one.row, one.column, one.state)) == Some(i) &&
      truly(one.row, one.column, one.state) {
      self.entered.push(one)
    }
  }
  let caused = self.queue.copy()
  self.queue.clear()
  last.clear()
  for i, one in caused {
    if (one.kind, one.row) is (Enters(column, state), Some(key)) {
      last[(key, column, state)] = i
    }
  }
  for i, one in caused {
    let stays = match (one.kind, one.row) {
      (Enters(column, state), Some(key)) =>
        last.get((key, column, state)) == Some(i) && truly(key, column, state)
      (Birth, Some(key)) => self.ask(() => self.store.get(key)) is Some(_)
      _ => true
    }
    if stays {
      self.queue.push(one)
    }
  }
}

///|
async fn Work::line_of(
  self : Work,
  step : @plan.StepPlan,
  stand : Stand,
) -> Array[(@plan.Value, Bool)]? {
  guard step.line is Some(line) else { return None }
  let eyes = self.eyes(event=stand.event, was?=stand.was)
  let out = [(@plan.Value::Int(line.place.to_int64()), true)]
  for by in line.by {
    out.push((self.ask(() => @eval.value(by.0, eyes)), by.1))
  }
  Some(out)
}

///|
/// One rule and one cause; of a set, whichever row.
fn Call::same(self : Call, other : Call) -> Bool {
  physical_equal(self.step, other.step) &&
  physical_equal(self.event, other.event)
}

///|
/// Less than nought where the first goes first; None where nothing says so. First comes the place, then what
/// each goes by, and where that is the same, the ids of the rows that have caused them: whether two causes
/// happen to have the same number has no say in whether an order is asked for. Two rules with one place and
/// one cause have nothing to tell them apart.
fn Call::first(self : Call, other : Call) -> Int32? {
  if self.line is Some([(a_place, _), .. a]) &&
    other.line is Some([(b_place, _), .. b]) {
    let by_place = @eval.compare(a_place, b_place) catch { _ => return None }
    if by_place != 0 {
      return Some(by_place)
    }
    // Two rules of one place may have been told to go by different things. That is seen from how they are
    // written, and nothing tells who is first then, whatever the rows have.
    guard a.length() == b.length() &&
      a.mapi((i, x) => x.1 == b[i].1).all(yes => yes) else {
      return None
    }
    if !self.same(other) {
      // For one cause nothing tells them apart, even where they go by two columns that differ in this row.
      guard (self.event.row, other.event.row) is (Some(x), Some(y)) && x != y else {
        return None
      }
      for i, one in a {
        let c = @eval.compare(one.0, b[i].0) catch { _ => return None }
        if c != 0 {
          return Some(if one.1 { c } else { -c })
        }
      }
      let c = if x.entity == y.entity {
        @eval.compare(Text(x.id), Text(y.id)) catch {
          _ => return None
        }
      } else {
        x.entity.compare(y.entity)
      }
      return Some(c)
    }
  }
  guard self.same(other) &&
    self.rank is Some(a) &&
    other.rank is Some(b) &&
    a != b else {
    return None
  }
  Some(a.compare(b))
}

///|
/// The rows these have made or changed, as each change leaves them, one after the other.
async fn Work::come_to(
  self : Work,
  order : Array[Ran],
) -> Array[(@plan.RowKey, @plan.Cells)] {
  guard self.ledger.sets is [_, ..] else { return [] }
  let ops = order.iter().flat_map(one => one.ops.iter()).collect()
  // One that they have made is not in the database: nobody looks for it there.
  let now : Map[@plan.RowKey, @plan.Cells] = Map([])
  let there = []
  for op in ops {
    match op {
      In(key, cells, _, _) => now[key] = cells
      Up(key, _, _, _) => if !now.contains(key) { there.push(key) }
      Out(_, _) => ()
    }
  }
  self.read_ahead(there, key => ignore(self.store.get(key)))
  for key in there {
    if self.ask(() => self.store.get(key)) is Some(row) {
      now[key] = row.cells
    }
  }
  let out = []
  for op in ops {
    match op {
      In(key, cells, _, _) => out.push((key, cells))
      Up(key, changed, _, _) => {
        guard now.get(key) is Some(cells) else { continue }
        let cells = cells.copy()
        for column, value in changed {
          cells[column] = value
        }
        now[key] = cells
        out.push((key, cells))
      }
      Out(_, _) => ()
    }
  }
  out
}

///|
/// What one of them has done is done here too.
async fn Work::take_over(
  self : Work,
  one : Ran,
  touched : Array[@plan.RowKey],
) -> Unit {
  let ledger = self.ledger
  ledger.turn = Some(one.turn)
  if !one.work.met {
    for old in one.work.come_upon {
      self.come_upon.push(old)
    }
  }
  for op in one.ops {
    match op {
      Up(key, cells, adds, doing) => {
        guard self.ask(() => self.store.get(key)) is Some(row) else {
          raise @run.Stop::Broken(
            "\{doing.rule}: the \{key.entity} it writes is gone",
          )
        }
        let now = row.cells.copy()
        for column, value in cells {
          let value = match (adds.get(column), row.cells.get(column)) {
            (Some(n), Some(Int(m))) => @plan.Value::Int(m + n)
            _ => value
          }
          now[column] = value
        }
        tails(self.entity(key.entity), now)
        self.write(key, row, now, [])
        touched.push(key)
      }
      In(key, cells, made, doing) => {
        // Two rows with one id would be one row, and nobody would be told that the other is lost.
        guard !self.made.contains(key) else {
          raise @run.Stop::Broken(
            "\{doing.rule}: the \{key.entity} it makes has the id of another that is made in this layer",
          )
        }
        self.made[key] = { ..made, at: ledger.tick(), }
        self.puts(
          key,
          Some({ key, cells: cells.copy(), version: 1, event: self.event, }),
        )
        self.spread(key, None, Some(cells), [])
        touched.push(key)
      }
      Out(key, _) => {
        guard self.ask(() => self.store.get(key)) is Some(row) else { continue }
        self.puts(key, None)
        self.spread(key, Some(row.cells), None, [])
      }
    }
  }
  for at, changed in one.work.ledger.changed {
    ledger.changed[at] = (ledger.tick(), changed.1)
  }
  // Several may have written the same, or taken the same row away. Then all of them did, whoever is put
  // down here first: so each is asked what it has done by itself, and not what was still left to do. Whoever
  // was left nothing at all may have been the first, too.
  for key, by in one.origins {
    self.say_who(key, None, by.row)
    for column, all in by.cells {
      self.say_who(key, Some(column), all)
    }
  }
  guard !one.work.met else { return }
  for entered in one.work.entered {
    self.entered.push(entered)
    if entered.arm is [_, ..] {
      let at = (entered.row, entered.column, entered.state)
      // Others may have the same array.
      self.reached[at] = [..self.reached.get(at).unwrap_or([]), entered.arm]
    }
  }
  self.queue.append(one.work.queue)
}

///|
/// Of two that write one constant the later finds it written where it has to wait for the other, and changes
/// nothing. Where it has not, each changes it. Both are on record, either way.
async fn Work::says_the_same(self : Work, one : Ran, start : Touched) -> Unit {
  for at, by in one.turn.still {
    guard at is Cell(key, column) &&
      one.turn.wrote.get(at) is Some(Always(value) | Moved(value)) &&
      self.at_start(key, start) is Some(was) &&
      was.cells.get(column) != Some(value) else {
      continue
    }
    self.say_who(key, Some(column), by)
  }
}

///|
/// What the rules of a layer have done, by what is asked of it here.
priv struct Doers {
  order : Array[Ran]
  start : Touched
  /// The columns of rows of which some rule is on record that it has changed them.
  named : Map[(@plan.RowKey, String), Unit]
  /// By the source of a derived column and the column it goes by, and then by the host: the rows that were or
  /// are below it, each with who has changed it, in the order of the rules.
  rows : Map[(String, String), Map[String, Array[@land.Origins]]]
  /// The same of the derived columns that have changed.
  totals : Map[(String, String), Map[String, Array[Place]]]
}

///|
fn Doers::new(order : Array[Ran], start : Touched) -> Doers {
  let named : Map[(@plan.RowKey, String), Unit] = Map([])
  for one in order {
    for row, by in one.origins {
      for column, all in by.cells {
        if all is [_, ..] {
          named[(row, column)] = ()
        }
      }
    }
  }
  { order, start, named, rows: Map([]), totals: Map([]), }
}

///|
/// What none of them would have changed alone, and all together have: the last of several rows, say, where
/// each of the last two was taken away by another rule. It is by all who have changed a row it is computed
/// from.
async fn Work::together(
  self : Work,
  order : Array[Ran],
  start : Touched,
) -> Unit {
  guard !self.ledger.totals.is_empty() else { return }
  let doers = Doers::new(order, start)
  for at, before in self.ledger.totals {
    if self.derived_at(at) is Some(d) &&
      self.projects(d) &&
      at is Cell(row, _) &&
      (before is Int(n) && n > 0L) !=
      (self.ask(() => self.store.get(row)) is Some(_)) {
      // It was made, or has gone, because of all of them.
      let by = self.fed_by(at, doers)
      self.say_who(row, None, by)
      self.say_who(row, Some(d.column), by)
      continue
    }
    guard at is Cell(row, column) &&
      !doers.named.contains((row, column)) &&
      self.ask(() => self.store.get(row)) is Some(now) &&
      now.cells.get(column) != Some(before) else {
      continue
    }
    self.say_who(row, Some(column), self.fed_by(at, doers))
  }
}

///|
/// The hosts the row was or is below, by this column.
async fn Work::hosts_of(
  self : Work,
  key : @plan.RowKey,
  d : @plan.DerivedPlan,
  start : Touched,
) -> Array[String] {
  let was = self.at_start(key, start)
  let out = []
  for row in [was, self.ask(() => self.store.get(key))] {
    if row is Some(row) &&
      self.ask(() => self.store.group_in(d, row.cells)) is Some(host) &&
      !out.contains(host) {
      out.push(host)
    }
  }
  out
}

///|
async fn Work::fed_by(
  self : Work,
  at : Place,
  doers : Doers,
) -> Array[@land.Origin] {
  let out : Array[@land.Origin] = []
  guard at is Cell(host, _) && self.derived_at(at) is Some(derived) else {
    return out
  }
  let asked = derived.own_columns()
  let add = (all : Array[@land.Origin]) => {
    for one in all {
      if !out.contains(one) {
        out.push(one)
      }
    }
  }
  let line = (derived.source, derived.by.columns().join(","))
  let group = match self.ledger.stands_for.get(host) {
    Some((group, _)) => Some(group)
    None => self.ask(() => self.store.group_of(derived, host.id))
  }
  guard group is Some(group) else { return out }
  if !doers.rows.contains(line) {
    let rows : Map[String, Array[@land.Origins]] = Map([])
    for one in doers.order {
      for key, by in one.origins {
        guard key.entity == derived.source else { continue }
        for host in self.hosts_of(key, derived, doers.start) {
          rows.get_or_init(host, () => []).push(by)
        }
      }
    }
    doers.rows[line] = rows
    let totals : Map[String, Array[Place]] = Map([])
    for from, _ in self.ledger.totals {
      guard from is Cell(key, _) && key.entity == derived.source else {
        continue
      }
      for host in self.hosts_of(key, derived, doers.start) {
        totals.get_or_init(host, () => []).push(from)
      }
    }
    doers.totals[line] = totals
  }
  for by in doers.rows[line].get(group).unwrap_or([]) {
    add(by.row)
    for column in asked {
      add(by.cells.get(column).unwrap_or([]))
    }
  }
  // It may be computed from what is so itself.
  for from in doers.totals[line].get(group).unwrap_or([]) {
    if from is Cell(key, column) &&
      asked.contains(column) &&
      !doers.named.contains((key, column)) {
      add(self.fed_by(from, doers))
    }
  }
  out
}

///|
/// The row may have come in among those of a set behind which the door is shut. The door is as the
/// layer found it: where it is only shut in this layer, the set is gone through in the next, and the
/// row with it.
async fn Work::comes_too_late(
  self : Work,
  door : Shut,
  key : @plan.RowKey,
  start : Touched,
) -> Bool {
  let was = self.at_start(key, start).map(row => row.cells)
  self.is_shut_out(door, key, was, () => {
    let then = start.copy()
    then.puts(key, self.ask(() => self.store.get(key)))
    self.fork(then)
  })
}

///|
/// One rule and one thing that has caused it: of a set, all the rows it goes through. This is what
/// comes before or after another as a whole.
priv struct Piece {
  call : Call
  parts : Array[Ran]
  /// What was asked of the rows that are not in the set.
  aside : Map[Place, Unit]
  mut err : @run.Stop?
}

///|
/// Every rule this causes.
async fn Work::calls_of(
  self : Work,
  event : Happened,
  was : Work,
) -> Array[Call] {
  let rules = self.rules_of(event)
  guard rules is [_, ..] else { return [] }
  let stand = event.stand(was)
  was.hold_for(event.node, stand)
  let out = []
  for i, rule in rules {
    out.push(Call::{
      step: rule,
      place: i,
      event,
      row: None,
      rank: None,
      line: was.line_of(rule, stand),
    })
  }
  out
}

///|
/// The rows a set speaks of, in the order that was chosen: all that point at the one, whether they
/// are in it or not.
async fn Work::line_up_set(
  self : Work,
  step : @plan.StepPlan,
  each : @plan.EachPlan,
  none : Eyes,
) -> (String, Array[String]) {
  let entity = step.entity
  guard self.ask(() => {
      @eval.value(each.of, none) is Text(id) &&
      none.there({ entity: each.anchor, id, })
    }) &&
    self.ask(() => @eval.value(each.of, none)) is Text(of) else {
    raise match each.missing {
      Some(missing) => @run.Stop::Refused(missing, at=step.name, about=None)
      None =>
        self.not_there(
          step.name,
          each.anchor,
          self.ask(() => @eval.value(each.of, none)),
          cause?=none.event,
        )
    }
  }
  let ids = self
    .ask(() => {
      self.look_among({ entity: each.anchor, id: of, })
      self.store.children({ entity, column: each.within, of, })
    })
    .filter(id => {
      !(each.with_new == Some(false) && self.made.contains({ entity, id, }))
    })
  (of, ids)
}

///|
/// Goes through one piece over the rows as they are in `self`. Where the rows of a set have an order,
/// each finds what the ones before it have done, and is asked for only then; else all find the same.
/// `after`: there are some before it in the layer.
async fn Work::go_through(self : Work, call : Call, after : Bool) -> Piece {
  let one_by_one = call.step.host is Each({ order: By(_), .. })
  let out : Piece = { call, parts: [], aside: Map([]), err: None, }
  guard call.step.host is Each(each) else {
    let one = self.try_call(call, self.store.now.copy())
    out.err = one.err
    out.parts.push(one)
    return out
  }
  let step = call.step
  let entity = step.entity
  try {
    let stand = call.event.stand(self)
    // Those before it may have brought others in.
    if after {
      self.hold_for(call.event.node, stand, rule=step.name)
    }
    let none = self.eyes(event=stand.event, was?=stand.was, rule=step.name)
    let row = (id : String) => {
      on(none, { row: Row({ entity, id, }), newborn: false, })
    }
    let (of, all) = self.line_up_set(step, each, none)
    self.swept.push((step.name, of))
    let in_it : Map[String, Array[Place]] = Map([])
    self.read_ahead(all, id => {
      for part in parts(each.where_) {
        ignore(@eval.holds(part, row(id)))
      }
    })
    let ids = if one_by_one {
      all
    } else {
      let ids = []
      for id in all {
        let (yes, places) = self.fits(each.where_, row(id))
        if yes {
          ids.push(id)
          in_it[id] = places
        } else {
          for at in places {
            out.aside[at] = ()
          }
        }
      }
      ids
    }
    let ordered = each.order is By(_)
    if each.order is By(by) {
      self.unwatched_sort(entity, by, ids, row)
    } else {
      // Which of them are taken is settled before any is done, by their ids.
      if each.take is Some(most) {
        ids.sort_by((a, b) => {
          let a = @plan.RowKey::{ entity, id: a, }
          if a.before({ entity, id: b, }) {
            -1
          } else {
            1
          }
        })
        ids.truncate(if most < 0 { 0 } else { most })
      }
      if self.ledger.other_way {
        ids.rev_in_place()
      }
    }
    let mut taken = 0
    // Where the rows have no order, each is asked, and it is told what is written first in the rule.
    let mut no : No? = None
    for n, id in ids {
      if each.take is Some(most) && taken >= most {
        break
      }
      // One before it may have taken it along. Then it is in no set any more, and has no turn.
      if one_by_one && self.store.now.get({ entity, id, }) is Some(None) {
        continue
      }
      let places = if one_by_one {
        let (yes, places) = self.fits(each.where_, row(id))
        if !yes {
          for at in places {
            out.aside[at] = ()
          }
          continue
        }
        places
      } else {
        in_it[id]
      }
      let one = self.try_call(
        { ..call, row: Some(id), rank: if ordered { Some(n) } else { None }, },
        self.store.now.copy(),
      )
      for at in places {
        one.turn.seen[at] = ()
        one.turn.from_only.remove(at)
      }
      out.parts.push(one)
      taken += 1
      if one.err is Some(error) {
        if !one_by_one && error is Refused(plan, at~, about~) {
          no = Some(No::first(no, self.no(step, plan, at, about)))
          continue
        }
        out.err = one.err
        return out
      }
      if one_by_one {
        self.same_moment(one.work)
        self.take_over(one, [])
      }
    }
    if no is Some(no) {
      out.err = Some(no.stop())
    } else if taken == 0 && each.if_none is Some(plan) {
      out.err = Some(@run.Stop::Refused(plan, at=step.name, about=None))
    }
  } catch {
    @run.Stop::Refused(plan, at~, about~) =>
      out.err = Some(@run.Stop::Refused(plan, at~, about~))
    @run.Stop::Broken(why) => out.err = Some(@run.Stop::Broken(why))
    error => raise error
  }
  out
}

///|
async fn Work::unwatched_sort(
  self : Work,
  entity : String,
  by : Array[(String, Bool)],
  ids : Array[String],
  row : (String) -> Eyes,
) -> Unit {
  self.quiet += 1
  defer {
    self.quiet -= 1
  }
  self.sort(entity, by, ids, row)
}

///|
/// Does one of them over these rows, and keeps what it has done apart.
async fn Work::try_call(self : Work, call : Call, now : Touched) -> Ran {
  let work = { ..self.fork(now), call: Some(call), }
  let err = try {
    work.perform(call)
    None
  } catch {
    @run.Stop::Refused(plan, at~, about~) =>
      Some(@run.Stop::Refused(plan, at~, about~))
    @run.Stop::Broken(why) => Some(@run.Stop::Broken(why))
    error => raise error
  }
  self.same_moment(work)
  guard work.ledger.turn is Some(turn) else {
    raise @run.Stop::Broken("\{call.step.name}: it was not begun")
  }
  {
    call,
    work,
    turn,
    ops: if work.met || err is Some(_) {
      []
    } else {
      work.ops.unwrap_or([])
    },
    origins: work.origins,
    host: work.host,
    err,
  }
}

///|
async fn Work::perform(self : Work, call : Call) -> Unit {
  let { step, event, .. } = call
  ignore(self.ledger.begin(step))
  let id = match (step.host, call.row) {
    (At(find), _) => return self.step(find, call)
    (Each(_), Some(id)) => id
    (Each(_), None) =>
      raise @run.Stop::Broken("\{step.name}: it is not said of which row")
  }
  let stand = event.stand(self)
  let row = At::Row({ entity: step.entity, id, })
  self.choose(
    step,
    on(self.eyes(event=stand.event, was?=stand.was, rule=step.name), {
      row,
      newborn: false,
    }),
    Doing::of(
      step.from(node=event.node, step=call.place, branch=Arm(0), effect=0),
    ),
  )
}

///|
/// Whether what has caused the rule has a say in what it does, whichever row it finds.
fn goes_by_event(step : @plan.StepPlan) -> Bool {
  let mut out = false
  let look = (ast : @plan.Ast) => if by_event(ast) { out = true }
  if step.host is Each(each) {
    look(each.where_)
  }
  for arm in step.arms {
    match arm.if_ {
      When(cond) => look(cond)
      Judged(_, a, b, called=_) => {
        look(a)
        look(b)
      }
      Always | Otherwise => ()
    }
  }
  for one in step.branches() {
    guard one.1 is Apply(effects) else { continue }
    for effect in effects {
      match effect {
        Set(cell) | SetIfGiven(cell) => look(cell.value)
        // Of a row found by its key the cells of the key are the same, or it is not the same key.
        Born(entity=_, cells) =>
          if step.host is At(OrBorn(key=_, _, rest~)) && one.0 is Newborn {
            rest.each(c => look(c.value))
          } else {
            cells.each(c => look(c.value))
          }
        Moves(..) | Remove | Rewrite(_) => ()
      }
    }
  }
  out
}
