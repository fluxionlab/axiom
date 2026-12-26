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
  place : Int32
  list : Int32
  nth : Int32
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
  /// Which row it was about.
  host : @plan.RowKey?
  err : @run.Stop?
  /// The numbers it has drawn.
  drawn : Array[Int32]
}

///|
/// The same dispatch over other rows, with a ledger of its own.
fn Work::fork(self : Work, now : Map[@plan.RowKey, @plan.Stored?]) -> Work {
  {
    ..self,
    store: { ..self.store, now, },
    queue: [],
    entered: [],
    reached: self.reached.map((_, ways) => ways.copy()),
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
      layered: true,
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
  self.layer(first, Map([]), 0, self.store.now.keys().collect())
  let mut deep = 1
  while self.queue is [_, ..] {
    guard deep < 100 else {
      raise @run.Stop::Broken("one rule causes another without end")
    }
    let events = self.queue.copy()
    self.queue.clear()
    self.layer(events, self.store.now.copy(), self.entered.length(), [])
    deep += 1
  }
  if self.dry is None && !self.once_more() {
    self.no_ties()
  }
  self.run.engine.notes.val.push("layers \{deep}")
}

///|
/// One layer. `entered`: the states entered before it. `touched`: the rows the decision has put
/// there.
async fn Work::layer(
  self : Work,
  events : Array[Happened],
  start : Map[@plan.RowKey, @plan.Stored?],
  entered : Int32,
  touched : Array[@plan.RowKey],
) -> Unit {
  let ledger = self.ledger
  let was = self.fork(start)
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
  for one in order {
    self.take_over(one, touched)
  }
  self.settle_entered(entered, start)
  for i, h in self.queue {
    if h.row is Some(row) && self.store.now.get(row) is Some(Some(_)) {
      self.queue[i] = { ..h, cells: self.cells_now(row), }
    }
  }
  ledger.turn = None
  ledger.totals.clear()
  ledger.lines.clear()
  for one in self.entered[entered:].to_owned() {
    if self.ask(() => self.store.get(one.row) is Some(_)) {
      self.gates_hold(one)
    }
  }
  self.gated = self.entered.length()
  let seen : Map[@plan.RowKey, Unit] = Map([])
  for row in touched {
    if !seen.contains(row) {
      seen[row] = ()
      self.came_in(row, start)
    }
  }
}

///|
/// What the row was when the layer began; none where it was not there.
async fn Work::at_start(
  self : Work,
  key : @plan.RowKey,
  start : Map[@plan.RowKey, @plan.Stored?],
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
  start : Map[@plan.RowKey, @plan.Stored?],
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
/// Less than nought where the first goes first; None where nothing says so.
fn Call::first(self : Call, other : Call) -> Int32? {
  let by_rank = physical_equal(self.step, other.step) &&
    physical_equal(self.event, other.event) &&
    self.rank is Some(_) &&
    other.rank is Some(_)
  if self.line is Some(a) && other.line is Some(b) {
    for i, x in a {
      guard b.get(i) is Some(y) else { return None }
      let c = @eval.compare(x.0, y.0) catch { _ => return None }
      if c != 0 {
        // Within one place all go by the same.
        return if x.1 != y.1 { None } else if x.1 { Some(c) } else { Some(-c) }
      }
    }
  } else if !by_rank {
    return None
  }
  guard by_rank && self.rank is Some(a) && other.rank is Some(b) && a != b else {
    return None
  }
  Some(a.compare(b))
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
          if row.cells.get(column) != Some(value) {
            ledger.becomes(
              Cell(key, column),
              row.cells.get(column).unwrap_or(Null),
              value,
              doing.rule,
            )
          }
          now[column] = value
        }
        tails(self.entity(key.entity), now)
        self.write(key, row, now, doing.origin())
        touched.push(key)
      }
      In(key, cells, made, doing) => {
        self.made[key] = { ..made, at: ledger.tick(), }
        self.store.now[key] = Some({
          key,
          cells: cells.copy(),
          version: 1,
          event: self.event,
        })
        self.say_who(key, doing.origin())
        self.spread(key, None, Some(cells), doing.origin())
        touched.push(key)
      }
      Out(key, doing) => {
        guard self.ask(() => self.store.get(key)) is Some(row) else { continue }
        self.store.now[key] = None
        self.say_who(key, doing.origin())
        self.spread(key, Some(row.cells), None, doing.origin())
      }
    }
  }
  for at, changed in one.work.ledger.changed {
    ledger.changed[at] = (ledger.tick(), changed.1)
  }
  guard !one.work.met else { return }
  for key, by in one.work.ledger.entered_by {
    ledger.entered_by[key] = by
  }
  for entered in one.work.entered {
    self.entered.push(entered)
    if entered.arm is [_, ..] {
      self.reached
      .get_or_init((entered.row, entered.column, entered.state), () => [])
      .push(entered.arm)
    }
  }
  self.queue.append(one.work.queue)
}

///|
/// The row may have come in among those of a set behind which the door is shut. The door is as the
/// layer found it: where it is only shut in this layer, the set is gone through in the next, and the
/// row with it.
async fn Work::came_in(
  self : Work,
  key : @plan.RowKey,
  start : Map[@plan.RowKey, @plan.Stored?],
) -> Unit {
  for door in self.run.engine.index.shut {
    guard door.entity == key.entity &&
      self.ask(() => self.store.get(key)) is Some(row) &&
      row.cells.get(door.each.within) is Some(Text(of)) else {
      continue
    }
    let before = self.at_start(key, start)
    let inside = async fn(at : At) {
      let eyes = { ..self.eyes(host=at), line: Some(at), }
      self.ask(() => {
        self.quietly(() => {
          for part in door.inside {
            guard @eval.holds(part, eyes) else { return false }
          }
          true
        })
      })
    }
    guard inside(Row(key)) else { continue }
    if before is Some(before) &&
      before.cells.get(door.each.within) == Some(Text(of)) &&
      inside(Kept(key, before.cells)) {
      continue
    }
    let mixed = start.copy()
    mixed[key] = Some(row)
    let then = self.fork(mixed)
    let anchor : @plan.RowKey = { entity: door.each.anchor, id: of, }
    guard then.ask(() => then.store.get(anchor)) is Some(_) else { continue }
    let closed = then.ask(() => {
      @eval.holds(door.closed, then.eyes(host=Row(key), event=Row(anchor)))
    })
    if closed {
      raise @run.Stop::Refused(door.or_refuse, at=door.rule, about=None)
    }
  }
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
    let (list, nth, step) = rule
    out.push(Call::{
      step,
      place: i,
      list,
      nth,
      event,
      row: None,
      rank: None,
      line: was.line_of(step, stand),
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
      None => not_there(step.name, each.anchor)
    }
  }
  let ids = self
    .ask(() => self.store.children({ entity, column: each.within, of, }))
    .filter(id => {
      !(each.with_new == Some(false) && self.made.contains({ entity, id, }))
    })
  (of, ids)
}

///|
/// Goes through one piece over the rows as they are in `self`. Where the rows of a set have an order,
/// each finds what the ones before it have done, and is asked for only then; else all find the same.
async fn Work::go_through(self : Work, call : Call) -> Piece {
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
    let none = self.eyes(event=stand.event, was?=stand.was)
    let row = (id : String) => {
      on(none, { row: Row({ entity, id, }), newborn: false, })
    }
    let (of, all) = self.line_up_set(step, each, none)
    self.swept.push((step.name, of))
    let in_it : Map[String, Array[Place]] = Map([])
    let ids = if one_by_one {
      all
    } else {
      let ids = []
      for id in all {
        let (yes, places, _) = self.fits(each.where_, row(id))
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
    } else if self.ledger.other_way {
      ids.rev_in_place()
    }
    let mut taken = 0
    for n, id in ids {
      if each.take is Some(most) && taken >= most {
        break
      }
      let places = if one_by_one {
        let (yes, places, _) = self.fits(each.where_, row(id))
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
      if one.err is Some(_) {
        out.err = one.err
        return out
      }
      if one_by_one {
        self.same_moment(one.work)
        self.take_over(one, [])
      }
    }
    if taken == 0 && each.if_none is Some(plan) {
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
async fn Work::try_call(
  self : Work,
  call : Call,
  now : Map[@plan.RowKey, @plan.Stored?],
) -> Ran {
  let work = self.fork(now)
  let used = self.run.numbers.map(n => n.used)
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
  let drawn = []
  for i, n in self.run.numbers {
    if n.used && !(used.get(i) is Some(true)) {
      drawn.push(i)
    }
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
    host: work.host,
    err,
    drawn,
  }
}

///|
async fn Work::perform(self : Work, call : Call) -> Unit {
  guard call.row is Some(id) else {
    self.step(call.step, call.place, call.list, call.nth, call.event)
    return
  }
  let { step, event, .. } = call
  let path = [
    ..event.path,
    Mark::Nth(call.list, call.nth, false),
    Pass(call.rank.unwrap_or(0), call.rank is Some(_)),
  ]
  ignore(
    self.ledger.begin(step, call.list, call.nth, event, path, event.causes),
  )
  let stand = event.stand(self)
  let row = At::Row({ entity: step.entity, id, })
  self.choose(
    step,
    on(self.eyes(event=stand.event, was?=stand.was), { row, newborn: false, }),
    Doing::of(
      step.from(node=event.node, step=call.place, branch=Arm(0), effect=0),
    ),
  )
}

///|
fn goes_by_event(step : @plan.StepPlan) -> Bool {
  let mut out = asks_new(step)
  let look = (ast : @plan.Ast) => {
    ast.walk(x => {
      if x
        is (Cell(Event | Was, _)
        | IdOf(Event | Was)
        | Held({ on: Event | Was, .. })
        | Answer(_, _)) {
        out = true
      }
    })
  }
  if step.host is Each(each) {
    look(each.where_)
  }
  if step.host is At(OrBorn(key=_, _, rest~)) {
    rest.each(c => look(c.value))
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
    if arm.then is Apply(effects) {
      for effect in effects {
        match effect {
          Set(cell) | SetIfGiven(cell) => look(cell.value)
          Born(entity=_, cells) => cells.each(c => look(c.value))
          Moves(..) | Remove | Rewrite(_) => ()
        }
      }
    }
  }
  out
}

///|
/// The columns that those whose turn is said may change. They are told by name.
fn Work::in_turn_columns(self : Work) -> Array[String] {
  let out = []
  for wire in self.program().wires {
    for step in wire.steps {
      guard step.line is Some(_) else { continue }
      out.append(columns_of(step))
    }
  }
  self.derived_by(out)
}

///|
/// The columns its arms write; `*` where it makes rows or takes them away.
fn columns_of(step : @plan.StepPlan) -> Array[String] {
  let out = []
  if step.host is At(OrBorn(key=_, _, rest=_)) {
    out.push(ANY)
  }
  for arm in step.arms {
    guard arm.then is Apply(effects) else { continue }
    for effect in effects {
      match effect {
        Set(cell) | SetIfGiven(cell) => out.push(cell.column)
        Moves(column~, ..) => out.push(column)
        Rewrite(columns) => out.append(columns)
        Born(entity=_, _) | Remove => out.push(ANY)
      }
    }
  }
  out
}

///|
/// These, and the totals that go by them, and those that go by the totals. They are told by name.
fn Work::derived_by(self : Work, columns : Array[String]) -> Array[String] {
  let out = columns.copy()
  let mut more = true
  while more {
    more = false
    for d in self.program().derived {
      guard !out.contains(d.column) else { continue }
      let goes_by = match d.formula {
        Count | Lookup(_) => false
        Sum(value) => out.iter().any(c => asks_line(value, c))
        Latest(value~, by~) | Earliest(value~, by~) =>
          out.iter().any(c => asks_line(value, c) || asks_line(by, c))
      }
      if out.contains(ANY) ||
        goes_by ||
        out.iter().any(c => asks_line(d.where_, c)) {
        out.push(d.column)
        more = true
      }
    }
  }
  out
}

///|
fn Work::is_derived(self : Work, entity : String, column : String) -> Bool {
  self.run.engine.index.derived.contains((entity, column))
}

///|
/// The parts of the condition of a set that one before it in the same layer may turn.
fn Work::turned(
  self : Work,
  step : @plan.StepPlan,
  each : @plan.EachPlan,
) -> Array[@plan.Ast] {
  if step.line is None {
    // The same rule done twice sees what it has done the first time. The rows it has written it holds;
    // what it may have changed beside them may let others in.
    let own = self.derived_by(columns_of(step))
    return parts(each.where_).filter(p => {
      let mut yes = false
      p.walk(x => {
        if x is Cell(row, path) &&
          own.contains(path.column) &&
          !(row is (Host | Line) &&
          path.hops is [] &&
          !self.is_derived(step.entity, path.column)) {
          yes = true
        }
      })
      yes
    })
  }
  let columns = self.in_turn_columns()
  parts(each.where_).filter(p => {
    let mut yes = false
    p.walk(x => {
      if x is Cell(_, path) && columns.contains(path.column) {
        yes = true
      }
    })
    yes
  })
}

///|
fn Work::staying(
  self : Work,
  step : @plan.StepPlan,
  each : @plan.EachPlan,
) -> Array[@plan.Ast] {
  let turned = self.turned(step, each)
  parts(each.where_).filter(p => !turned.contains(p))
}
