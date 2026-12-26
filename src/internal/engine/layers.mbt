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
  work : Work
  turn : Turn
  ops : Array[Op]
  /// Which row it was about.
  host : @plan.RowKey?
  err : @run.Stop?
  /// The numbers it has drawn.
  drawn : Array[Int32]
  /// Other rules that would have done the very same, and were left out for it.
  also : Array[@land.Origin]
}

///|
/// What has gone wrong in a layer. All that is wrong is gathered before anything is told, as one thing may
/// happen to many rows, and they stand in the order of their ids or in none: told is what is declared
/// first, by what has caused the rule, the rule, and the arm of it.
priv struct Wrong {
  mut first : ((Int32, Int32, Int32, String), @run.Stop)?
}

///|
fn Wrong::add(
  self : Wrong,
  event : Happened,
  place : Int32,
  arm : Int32,
  error : @run.Stop,
) -> Unit {
  let code = match error {
    Refused(plan, ..) => plan.code
    // Nobody is to be told that he is refused where the application is at fault.
    _ => ""
  }
  let at = (event.node, place, arm, code)
  if !(self.first is Some((before, _)) && before <= at) {
    self.first = Some((at, error))
  }
}

///|
fn Wrong::tell(self : Wrong) -> Unit raise @run.Stop {
  if self.first is Some((_, error)) {
    raise error
  }
}

///|
/// The same dispatch over other rows, with a ledger of its own.
fn Work::fork(self : Work, now : Map[@plan.RowKey, @plan.Stored?]) -> Work {
  {
    ..self,
    store: { ..self.store, now, },
    queue: [],
    entered: [],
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
  let wrong : Wrong = { first: None, }
  for event in events {
    calls.append(self.calls_of(event, was, wrong))
  }
  wrong.tell()
  self.same_moment(was)
  for one in was.swept {
    self.swept.push(one)
  }
  if ledger.other_way {
    calls.rev_in_place()
  }
  let ran = []
  for call in calls {
    ran.push(self.try_call(call, start.copy()))
  }
  let order = self.in_order(calls, ran, start)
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
  for one in order {
    self.take_over(one, touched)
  }
  self.together(order, start)
  for i, h in self.queue {
    if h.row is Some(row) && self.store.now.get(row) is Some(Some(_)) {
      self.queue[i] = { ..h, cells: self.cells_now(row), }
    }
  }
  ledger.turn = None
  ledger.totals.clear()
  ledger.lines.clear()
  self.gates_hold(self.still_there(self.entered[entered:].to_owned()))
  self.gated = self.entered.length()
  let seen : Map[@plan.RowKey, Unit] = Map([])
  for row in touched {
    seen[row] = ()
  }
  for door in self.run.engine.index.shut {
    for row, _ in seen {
      self.came_in(door, row, start)
    }
  }
}

///|
/// Every rule this causes, and of a set for every row that is in it when the layer begins.
async fn Work::calls_of(
  self : Work,
  event : Happened,
  was : Work,
  wrong : Wrong,
) -> Array[Call] {
  let rules = self.rules_of(event)
  guard rules is [_, ..] else { return [] }
  let stand = event.stand(was)
  was.hold_for(event.node, stand)
  let out = []
  for i, rule in rules {
    let (list, nth, step) = rule
    let call = Call::{
      step,
      place: i,
      list,
      nth,
      event,
      row: None,
      rank: None,
      line: was.line_of(step, stand),
    }
    guard step.host is Each(each) else {
      out.push(call)
      continue
    }
    let none = was.eyes(event=stand.event, was?=stand.was)
    let ordered = each.order is By(_)
    let ids = was.set_of(step, each, none) catch {
      @run.Stop::Refused(plan, at~, about~) => {
        wrong.add(event, i, -1, Refused(plan, at~, about~))
        return out
      }
      error => raise error
    }
    for n, id in ids {
      out.push({
        ..call,
        row: Some(id),
        rank: if ordered {
          Some(n)
        } else {
          None
        },
      })
    }
  }
  out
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
/// The rows of a set, as the layer finds them, in the order that was chosen.
async fn Work::set_of(
  self : Work,
  step : @plan.StepPlan,
  each : @plan.EachPlan,
  none : Eyes,
) -> Array[String] {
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
        )
    }
  }
  self.swept.push((step.name, of))
  let row = (id : String) => {
    on(none, { row: Row({ entity, id, }), newborn: false, })
  }
  let ids = []
  for
    id in self.ask(() => {
      self.store.children({ entity, column: each.within, of, })
    }) {
    let new = self.made.contains({ entity, id, })
    if new && each.with_new == Some(false) {
      continue
    }
    // One that is not in it is not held either.
    if self.fits(each.where_, row(id)).0 {
      guard !new || each.with_new == Some(true) else {
        raise @run.Stop::Broken(
          "\{step.name}: it meets a \{entity} that this very dispatch has made, and does not say whether that one is meant too",
        )
      }
      ids.push(id)
    }
  }
  if ids is [] && each.if_none is Some(plan) {
    raise @run.Stop::Refused(plan, at=step.name, about=None)
  }
  if each.order is By(by) {
    self.sort(entity, by, ids, row)
  }
  match each.take {
    Some(n) if ids.length() > n => ids[:n].to_owned()
    _ => ids
  }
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
    also: [],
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
/// Where two of them meet: nothing says which of them is first, and it would make a difference.
fn Work::meet(self : Work, a : Ran, b : Ran) -> Array[Place] {
  let out = []
  let asks = (at : Place) => {
    a.turn.seen.contains(at) || b.turn.seen.contains(at)
  }
  for at, how in a.turn.wrote {
    guard b.turn.wrote.get(at) is Some(other) else { continue }
    let derived = self.derived_at(at) is Some(_)
    let same = match (how, other) {
      // Who looks by a key finds whoever had it when the layer began, and two that take it are
      // refused at the end: there is nothing for an order to tell.
      (Adds, Adds) => at is Key(_, _, _) || !asks(at)
      (Always(x), Always(y)) | (Moved(x), Moved(y)) if x == y => true
      (Gone, Gone) => true
      _ => derived && !asks(at)
    }
    if !same {
      out.push(at)
    }
  }
  out
}

///|
/// What it has done, told without whom it has done it for, and new rows only by their number.
fn Ran::says(self : Ran) -> Array[(String, @plan.RowKey?, @plan.Cells)] {
  let new : Array[String] = []
  for op in self.ops {
    if op is In(key, _, _, _) {
      new.push(key.id)
    }
  }
  let name = (id : String) => {
    match new.search(id) {
      Some(i) => "(new \{i})"
      None => id
    }
  }
  let plain = (cells : @plan.Cells) => {
    let out : @plan.Cells = Map([])
    for column, value in cells {
      out[column] = if value is Text(id) { Text(name(id)) } else { value }
    }
    out
  }
  self.ops.map(op => {
    match op {
      Up(key, cells, _, _) =>
        ("becomes", Some({ ..key, id: name(key.id), }), plain(cells))
      In(key, cells, _, _) =>
        ("is born", Some({ ..key, id: name(key.id), }), plain(cells))
      Out(key, _) => ("goes", Some(key), Map([]))
    }
  })
}

///|
/// Both bring the same row into the same state.
fn both_move(a : Ran, b : Ran) -> Place? {
  for at, how in a.turn.wrote {
    if how is Moved(x) && b.turn.wrote.get(at) is Some(Moved(y)) && x == y {
      return Some(at)
    }
  }
  None
}

///|
/// The same rule for the same row, and nothing in it goes by what has caused it: whichever is first,
/// it comes to the same.
fn same_twice(a : (Call, Ran), b : (Call, Ran)) -> Bool {
  physical_equal(a.0.step, b.0.step) &&
  a.1.host is Some(x) &&
  b.1.host is Some(y) &&
  x == y &&
  !goes_by_event(a.0.step)
}

///|
fn goes_by_event(step : @plan.StepPlan) -> Bool {
  let mut out = asks_new(step)
  for arm in step.arms {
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
/// Both would make the row with this key, or take the one there is, and say the same of it; and all
/// else they do to it is to add.
fn both_make(a : Ran, b : Ran) -> Bool {
  a.turn.born_by is Some((k, x)) &&
  b.turn.born_by is Some((l, y)) &&
  k == l &&
  x == y &&
  !a.turn.asks_new &&
  !b.turn.asks_new
}

///|
fn comes_after_any(
  calls : Array[Call],
  group : Array[Int32],
  i : Int32,
) -> Bool {
  group.iter().any(j => i != j && calls[j].first(calls[i]) is Some(c) && c < 0)
}

///|
/// As they are listed, but none before one of which it is said that it comes first.
fn said_first(calls : Array[Call], group : Array[Int32]) -> Array[Int32] {
  let left = group.copy()
  let out = []
  while left is [_, ..] {
    let mut at = 0
    while at + 1 < left.length() && comes_after_any(calls, left, left[at]) {
      at += 1
    }
    out.push(left.remove(at))
  }
  out
}

///|
/// Of those that take one row by its key or make it, the one that has its turn first makes it, and the
/// others find it. Where nothing says that it comes after another, each might have been that one: so it is
/// told of it what it has done by itself, before there was such a row, and not what was left for it to do.
/// Other rows that it has made are its own. `row`: the one they share.
fn Ran::as_the_first(self : Ran, alone : Ran, row : @plan.RowKey) -> Ran {
  guard alone.turn.born is Some(mine) else { return self }
  let made = (one : Ran, key : @plan.RowKey) => {
    one.ops.iter().any(op => op is In(other, _, _, _) && other == key)
  }
  let origins : Map[@plan.RowKey, @land.Origins] = Map([])
  for key, by in alone.work.origins {
    if key == mine {
      origins[row] = by
    } else if !made(alone, key) {
      origins[key] = by
    }
  }
  for key, by in self.work.origins {
    if key != row && made(self, key) {
      origins[key] = by
    }
  }
  { ..self, work: { ..self.work, origins, }, }
}

///|
/// Those that meet are done one after the other, in the order that was chosen; and where none was,
/// it stops. Gives back all of them in the order in which they are put together.
async fn Work::in_order(
  self : Work,
  calls : Array[Call],
  ran : Array[Ran],
  start : Map[@plan.RowKey, @plan.Stored?],
) -> Array[Ran] {
  let n = calls.length()
  let up = Array::makei(n, i => i)
  let find = (i : Int32) => {
    let mut at = i
    while up[at] != at {
      at = up[at]
    }
    at
  }
  let dropped = Array::make(n, false)
  let hits : Map[Int32, Array[Place]] = Map([])
  let notes = self.run.engine.notes.val
  for i in 0..<n {
    for j in (i + 1)..<n {
      guard !dropped[i] && !dropped[j] && !ran[i].work.met && !ran[j].work.met else {
        continue
      }
      let hit = self.meet(ran[i], ran[j])
      if hit is [] && both_move(ran[i], ran[j]) is Some(at) {
        if ran[i].says() == ran[j].says() {
          dropped[j] = true
          for op in ran[j].ops {
            let Up(_, _, _, doing) | In(_, _, _, doing) | Out(_, doing) = op
            for by in [..doing.origin(), ..ran[j].also] {
              if !ran[i].also.contains(by) {
                ran[i].also.push(by)
              }
            }
          }
          notes.push("reached in one layer: \{calls[j].step.name}")
          continue
        }
        hit.push(at)
      }
      if calls[i].first(calls[j]) is Some(c) {
        // Where it is said which comes first, the later one goes by what the earlier one has done.
        let turns = if c < 0 {
          [(ran[j], ran[i])]
        } else if c > 0 {
          [(ran[i], ran[j])]
        } else {
          [(ran[i], ran[j]), (ran[j], ran[i])]
        }
        for one in turns {
          let (later, earlier) = one
          for at, _ in later.turn.seen {
            if earlier.turn.wrote.contains(at) &&
              !earlier.turn.still.contains(at) {
              hit.push(at)
            }
          }
        }
      }
      if hit is [_, ..] {
        up[find(i)] = find(j)
        hits[i] = hit
        hits[j] = hit
      } else {
        self.note_old(calls[i], ran[i], calls[j], ran[j])
      }
    }
  }
  let groups : Map[Int32, Array[Int32]] = Map([])
  for i in 0..<n {
    if !dropped[i] {
      groups.get_or_init(find(i), () => []).push(i)
    }
  }
  let out = []
  let wrong : Wrong = { first: None, }
  let goes_wrong = (i : Int32, one : Ran, error : @run.Stop) => {
    wrong.add(calls[i].event, calls[i].place, one.turn.arm, error)
  }
  for _, group in groups {
    if group is [i] {
      if ran[i].err is Some(error) {
        goes_wrong(i, ran[i], error)
        continue
      }
      if ran[i].work.met {
        notes.push("reached already: \{calls[i].step.name}")
      }
      out.push(ran[i])
      continue
    }
    let first = group[0]
    let alike = group
      .iter()
      .all(i => same_twice((calls[first], ran[first]), (calls[i], ran[i])))
    let making = group.iter().all(i => both_make(ran[first], ran[i])) &&
      group
      .iter()
      .all(i => {
        ran[i].turn.wrote
        .iter()
        .all(w => {
          (w.1 is Adds && !ran[i].turn.seen.contains(w.0)) ||
          w.0 is Key(_, _, _) ||
          (w.0 is Cell(row, _) && ran[i].turn.born == Some(row))
        })
      })
    let line = if making { said_first(calls, group) } else { group.copy() }
    if !alike && !making {
      guard group
        .iter()
        .all(i => {
          group.iter().all(j => i == j || calls[i].first(calls[j]) is Some(_))
        }) else {
        let mut any = false
        for i in group {
          if ran[i].err is Some(error) {
            goes_wrong(i, ran[i], error)
            any = true
          }
        }
        if any {
          continue
        }
        raise @run.Stop::Broken(
          "NEEDS-ORDER \{group.map(i => calls[i].step.name).join(" ; ")} meet in \{hits.get(first).unwrap_or([]).map(p => p.text()).join(", ")}, and nothing says which of them is first",
        )
      }
      line.sort_by((a, b) => {
        if a == b {
          0
        } else {
          calls[a].first(calls[b]).unwrap_or(0)
        }
      })
      self.apart_by_order(calls, line, start)
    }
    // Their numbers are given back, and drawn again as each has its turn.
    for i in line {
      for at in ran[i].drawn {
        self.run.numbers[at].used = false
      }
    }
    let over = self.fork(start.copy())
    let touched = []
    let mut made = None
    for i in line {
      let one = {
        ..over.try_call(calls[i], over.store.now.copy()),
        also: ran[i].also,
      }
      if one.err is Some(error) {
        goes_wrong(i, one, error)
        break
      }
      self.same_moment(over)
      over.take_over(one, touched)
      if made is None {
        made = one.turn.born
      }
      out.push(
        match made {
          Some(row) if making && !comes_after_any(calls, group, i) =>
            one.as_the_first(ran[i], row)
          _ => one
        },
      )
    }
    notes.push(
      "one after the other: \{calls[first].step.name} x\{group.length()}",
    )
  }
  wrong.tell()
  out
}

///|
/// Two rows made here that stand at the same place of the order: only their ids would tell.
async fn Work::apart_by_order(
  self : Work,
  calls : Array[Call],
  line : Array[Int32],
  start : Map[@plan.RowKey, @plan.Stored?],
) -> Unit {
  guard line is [first, ..] &&
    line.iter().all(i => physical_equal(calls[i].step, calls[first].step)) &&
    calls[first].line is None &&
    calls[first].step.host is Each({ order: By(by), .. }) else {
    return
  }
  self
  .fork(start)
  .no_equals(
    calls[first].step.entity,
    by,
    line.map(i => calls[i].row.unwrap_or("")),
    calls[first].step.name,
  )
}

///|
/// One reads what the other changes in the same layer: it has gone by what was before. That is what
/// a layer means, and it is told all the same.
fn Work::note_old(self : Work, a : Call, x : Ran, b : Call, y : Ran) -> Unit {
  guard self.run.engine.env.in_test && !self.once_more() else { return }
  for one in [(a, x, b, y), (b, y, a, x)] {
    let (reader, r, writer, w) = one
    for at, _ in r.turn.seen {
      if w.turn.wrote.contains(at) && !w.turn.still.contains(at) {
        let what = match at {
          Cell(row, column) => "\{row.entity}.\{column}"
          There(row) => row.entity
          Key(entity, _, _) => "a key of \{entity}"
        }
        self.run.engine.notes.val.push(
          "goes by what was: \{reader.step.name} reads \{what}, which \{writer.step.name} changes",
        )
      }
    }
  }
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
        self.write(key, row, now, [])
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
        self.spread(key, None, Some(cells), [])
        touched.push(key)
      }
      Out(key, _) => {
        guard self.ask(() => self.store.get(key)) is Some(row) else { continue }
        self.store.now[key] = None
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
  for key, by in one.work.origins {
    if by.row is [_, ..] {
      self.say_who(key, None, [..by.row, ..one.also])
    }
    for column, all in by.cells {
      if all is [_, ..] {
        self.say_who(key, Some(column), [..all, ..one.also])
      }
    }
  }
  guard !one.work.met else { return }
  for key, by in one.work.ledger.entered_by {
    ledger.entered_by[key] = by
  }
  for entered in one.work.entered {
    let key = (entered.row, entered.column, entered.state)
    if self.reached.contains(key) &&
      self.entered
      .iter()
      .any(e => {
        e.row == entered.row &&
        e.column == entered.column &&
        e.state == entered.state
      }) {
      continue
    }
    self.reached[key] = ()
    self.entered.push(entered)
  }
  for event in one.work.queue {
    if event.kind is Enters(column, state) &&
      event.row is Some(row) &&
      self.queue
      .iter()
      .any(q => {
        q.row == Some(row) &&
        q.kind is Enters(c, s) &&
        c == column &&
        s == state
      }) {
      continue
    }
    self.queue.push(event)
  }
}

///|
/// What none of them would have changed alone, and all together have: the last of several rows, say, where
/// each of the last two was taken away by another rule. It is by all who have changed a row it is computed
/// from.
async fn Work::together(
  self : Work,
  order : Array[Ran],
  start : Map[@plan.RowKey, @plan.Stored?],
) -> Unit {
  for at, before in self.ledger.totals {
    guard at is Cell(row, column) &&
      !named(order, row, column) &&
      self.ask(() => self.store.get(row)) is Some(now) &&
      now.cells.get(column) != Some(before) else {
      continue
    }
    self.say_who(row, Some(column), self.fed_by(at, order, start))
  }
}

///|
fn named(order : Array[Ran], row : @plan.RowKey, column : String) -> Bool {
  order
  .iter()
  .any(one => {
    one.work.origins.get(row) is Some(by) &&
    by.cells.get(column) is Some([_, ..])
  })
}

///|
async fn Work::fed_by(
  self : Work,
  at : Place,
  order : Array[Ran],
  start : Map[@plan.RowKey, @plan.Stored?],
) -> Array[@land.Origin] {
  let out : Array[@land.Origin] = []
  guard at is Cell(host, _) && self.derived_at(at) is Some(derived) else {
    return out
  }
  let asked = [derived.by]
  let look = (x : @plan.Ast) => {
    x.walk(x => if x is Cell(_, { hops: [], column, .. }) { asked.push(column) })
  }
  look(derived.where_)
  match derived.formula {
    Count | Lookup(_) => ()
    Sum(x) => look(x)
    Latest(value~, by~) | Earliest(value~, by~) => {
      look(value)
      look(by)
    }
  }
  let below = async fn(key : @plan.RowKey) {
    guard key.entity == derived.source else { return false }
    let was = match start.get(key) {
      Some(found) => found
      None if self.made.contains(key) => None
      None => self.ask(() => self.store.before(key))
    }
    [was, self.ask(() => self.store.get(key))]
    .iter()
    .any(r => r is Some(r) && r.cells.get(derived.by) == Some(Text(host.id)))
  }
  let add = (all : Array[@land.Origin]) => {
    for one in all {
      if !out.contains(one) {
        out.push(one)
      }
    }
  }
  for one in order {
    for key, by in one.work.origins {
      guard below(key) else { continue }
      let mine = by.row.copy()
      for column in asked {
        mine.append(by.cells.get(column).unwrap_or([]))
      }
      if mine is [_, ..] {
        add([..mine, ..one.also])
      }
    }
  }
  // It may be computed from what is so itself.
  for from, _ in self.ledger.totals {
    if from is Cell(key, column) &&
      asked.contains(column) &&
      !named(order, key, column) &&
      below(key) {
      add(self.fed_by(from, order, start))
    }
  }
  out
}

///|
/// The row may have come in among those of a set behind which the door is shut. The door is as the
/// layer found it: where it is only shut in this layer, the set is gone through in the next, and the
/// row with it.
async fn Work::came_in(
  self : Work,
  door : Shut,
  key : @plan.RowKey,
  start : Map[@plan.RowKey, @plan.Stored?],
) -> Unit {
  guard door.entity == key.entity &&
    self.ask(() => self.store.get(key)) is Some(row) &&
    row.cells.get(door.each.within) is Some(Text(of)) else {
    return
  }
  let before = match start.get(key) {
    Some(found) => found
    None if self.made.contains(key) => None
    None => self.ask(() => self.store.before(key))
  }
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
  guard inside(Row(key)) else { return }
  if before is Some(before) &&
    before.cells.get(door.each.within) == Some(Text(of)) &&
    inside(Kept(key, before.cells)) {
    return
  }
  let mixed = start.copy()
  mixed[key] = Some(row)
  let then = self.fork(mixed)
  let anchor : @plan.RowKey = { entity: door.each.anchor, id: of, }
  guard then.ask(() => then.store.get(anchor)) is Some(_) else { return }
  let closed = then.ask(() => {
    @eval.holds(door.closed, then.eyes(host=Row(key), event=Row(anchor)))
  })
  if closed {
    raise @run.Stop::Refused(door.or_refuse, at=door.rule, about=None)
  }
}
