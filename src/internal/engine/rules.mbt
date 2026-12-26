///|
fn Happened::stand(self : Happened, work : Work) -> Stand {
  match self.row {
    None => { event: work.start, was: Some(work.start), }
    Some(key) =>
      { event: Caused(key, self.cells), was: Some(Kept(key, self.cells)), }
  }
}

///|
fn Happened::cause(self : Happened) -> Cause {
  match (self.kind, self.row) {
    (Birth, Some(row)) => Birth(row.entity)
    (Enters(column, state), Some(row)) => Enters(row.entity, column, state)
    _ => Start
  }
}

///|
/// The rules this causes, each with the list it stands in and its place there. Their order is that
/// of `Program::caused_by`, by which the plan counts them.
fn Work::rules_of(
  self : Work,
  event : Happened,
) -> Array[(Int32, Int32, @plan.StepPlan)] {
  if event.kind is Start {
    return self.first_steps.mapi((i, step) => (-1, i, step))
  }
  let cause = event.cause()
  let out = []
  for n, wire in self.program().wires {
    if cause.is_(wire.on) {
      for i, step in wire.steps {
        out.push((n, i, step))
      }
    }
  }
  out
}

///|
/// What one thing has caused, in the order it was caused; where one is said to come after another,
/// it waits for it.
fn Work::line_up(self : Work, given : Array[Happened]) -> Array[Happened] {
  let left = given.copy()
  let out = []
  while left is [_, ..] {
    let i = left
      .search_by(h => !left.iter().any(o => self.after(h.cause(), o.cause())))
      .unwrap_or(0)
    out.push(left.remove(i))
  }
  out
}

///|
/// Everything caused since `from`: each one with all that it causes in turn, then the next.
async fn Work::follow(self : Work, from : Int32) -> Unit {
  guard self.ops is None else { return }
  let ledger = self.ledger
  ledger.turn = None
  let given = self.queue[from:].to_owned()
  let next = self.line_up(given)
  self.queue.truncate(from)
  guard next is [_, ..] else { return }
  self.deep += 1
  guard self.deep < 100 else {
    raise @run.Stop::Broken("one rule causes another without end")
  }
  let (was, all) = (ledger.not_yet, ledger.sees_all)
  ledger.sees_all = false
  for event in next {
    let rules = self.rules_of(event)
    guard rules is [_, ..] else { continue }
    let later = self.later_ones(given, event)
    if later is [_, ..] {
      ledger.brothers = true
      if ledger.second_look {
        ledger.not_yet = [..was, ..later]
      }
    }
    for i, rule in rules {
      let (list, nth, step) = rule
      self.step(step, i, list, nth, event)
    }
    ledger.not_yet = was
  }
  ledger.sees_all = all
  self.deep -= 1
}

///|
/// The rows of the same kind that came with this one and whose turn comes after it.
fn Work::later_ones(
  self : Work,
  given : Array[Happened],
  event : Happened,
) -> Array[@plan.RowKey] {
  let out = []
  guard event.row is Some(row) else { return out }
  let mut met = false
  let before = []
  for one in given {
    guard one.row is Some(other) else { continue }
    if other == row {
      met = true
    } else if !met {
      before.push(other)
    } else if other.entity == row.entity &&
      self.made.contains(other) &&
      !out.contains(other) &&
      !before.contains(other) {
      out.push(other)
    }
  }
  out
}

///|
async fn Work::step(
  self : Work,
  step : @plan.StepPlan,
  place : Int32,
  list : Int32,
  nth : Int32,
  event : Happened,
) -> Unit {
  let ledger = self.ledger
  let from = self.queue.length()
  let path = [..event.path, Mark::Nth(list, nth, step.after_above)]
  let turn = ledger.begin(step, list, nth, event, path, event.causes)
  // Whoever takes the new rows of a set along means all of them.
  ledger.sees_all = step.counts_all is Some(_) ||
    step.host is Each({ with_new: Some(true), .. })
  let stand = event.stand(self)
  // Which rows it is about may be told by what has been done since the locks were taken.
  self.hold_for(event.node, stand)
  let none = self.eyes(event=stand.event, was?=stand.was)
  let doing = Doing::of(
    step.from(node=event.node, step=place, branch=Arm(0), effect=0),
  )
  let entity = step.entity
  let by_id = async fn(id : @plan.Value, missing : @plan.ThenPlan?) {
    if id is Text(id) && self.ask(() => none.there({ entity, id, })) {
      self.choose(
        step,
        on(none, { row: Row({ entity, id, }), newborn: false, }),
        doing,
      )
    } else {
      guard missing is Some(missing) else { raise not_there(step.name, entity) }
      self.act(missing, none, { ..doing, branch: Missing, }, entity)
    }
  }
  match step.host {
    At(ById(ast, missing~)) =>
      by_id(self.ask(() => @eval.value(ast, none)), missing)
    At(ByMaybe(ast, none=nobody, missing~)) =>
      match self.ask(() => @eval.value(ast, none)) {
        Null => self.act(nobody, none, { ..doing, branch: Nobody, }, entity)
        id => by_id(id, missing)
      }
    At(OwnRow) => {
      let id = stand.event.id()
      guard self.ask(() => none.there({ entity, id, })) else {
        raise @run.Stop::Broken(
          "\{step.name}: the \{entity} that caused it is gone by the time the rule comes to it",
        )
      }
      self.choose(
        step,
        on(none, { row: Row({ entity, id, }), newborn: false, }),
        doing,
      )
    }
    At(ByKey(key~, cells, missing~)) => {
      let of = self.ask(() => self.cells(entity, cells, none))
      if self.key_place(entity, key, of) is Some(at) {
        ledger.saw(at)
      }
      match self.with_key(entity, key, of, step.name) {
        Some(id) =>
          self.choose(
            step,
            on(none, { row: Row({ entity, id, }), newborn: false, }),
            doing,
          )
        None => self.act(missing, none, { ..doing, branch: Missing, }, entity)
      }
    }
    At(OrBorn(key~, cells, rest~)) => {
      let of = self.ask(() => self.cells(entity, cells, none))
      let rest = self.ask(() => self.cells(entity, rest, none))
      if self.key_place(entity, key, of) is Some(at) {
        turn.born_by = Some((at, rest))
      }
      turn.asks_new = asks_new(step)
      match self.with_key(entity, key, of, step.name) {
        Some(id) =>
          self.choose(
            step,
            on(none, { row: Row({ entity, id, }), newborn: false, }),
            doing,
          )
        None => {
          for column, value in rest {
            of[column] = value
          }
          let row = self.insert(entity, of, { ..doing, branch: Newborn, })
          turn.first = ledger.nth
          turn.born = Some(row)
          self.account()
          self.choose(step, on(none, { row: Row(row), newborn: true, }), doing)
        }
      }
    }
    Each(each) => self.sweep(step, each, turn, none, doing, from)
  }
  self.follow(from)
}

///|
/// It was not said what is done where there is no such row, for there always is one.
fn not_there(rule : String, entity : String) -> @run.Stop {
  Broken(
    "\{rule}: there is no such \{entity}, and what is done then is not said",
  )
}

///|
fn asks_new(step : @plan.StepPlan) -> Bool {
  let mut out = false
  let look = (ast : @plan.Ast) => {
    ast.walk(x => if x is Newborn(_) { out = true })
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
fn Work::key_place(
  self : Work,
  entity : String,
  key : Int32,
  cells : @plan.Cells,
) -> Place? raise @run.Stop {
  guard self.program().limits_of(entity) is Some(limits) &&
    limits.keys.get(key) is Some(plan) else {
    raise Broken("\{entity} has no key \{key}")
  }
  @names.key_lock(entity, key, plan, cells).map(name => Key(entity, key, name))
}

///|
/// The one row with this key at this point.
async fn Work::with_key(
  self : Work,
  entity : String,
  key : Int32,
  cells : @plan.Cells,
  rule : String,
) -> String? {
  match self.ask(() => self.store.with_key(entity, key, cells)) {
    [] => None
    [id] => Some(id)
    _ => {
      // Of those before it two have come to one key: that is what the key refuses.
      if self.ops is Some(_) &&
        self.program().limits_of(entity) is Some(limits) &&
        limits.keys.get(key) is Some(plan) {
        raise @run.Stop::Refused(
          plan.or_refuse,
          at="\{entity}.key(\{plan.columns.join(", ")})",
          about=None,
        )
      }
      raise @run.Stop::Broken(
        "\{rule}: it looks for a \{entity} by a key that two have at this point",
      )
    }
  }
}

///|
async fn Work::sweep(
  self : Work,
  step : @plan.StepPlan,
  each : @plan.EachPlan,
  whole : Turn,
  none : Eyes,
  doing : Doing,
  from : Int32,
) -> Unit {
  let ledger = self.ledger
  let entity = step.entity
  let refuse = (plan : @plan.RefusalPlan) => {
    @run.Stop::Refused(plan, at=step.name, about=None)
  }
  guard self.ask(() => {
      @eval.value(each.of, none) is Text(id) &&
      none.there({ entity: each.anchor, id, })
    }) &&
    self.ask(() => @eval.value(each.of, none)) is Text(of) else {
    raise match each.missing {
      Some(missing) => refuse(missing)
      None => not_there(step.name, each.anchor)
    }
  }
  let row = (id : String) => {
    on(none, { row: Row({ entity, id, }), newborn: false, })
  }
  let ids = []
  let had = []
  for
    id in self.ask(() => {
      self.store.children({ entity, column: each.within, of, })
    }) {
    let key : @plan.RowKey = { entity, id, }
    if self.made.contains(key) {
      if each.with_new == Some(false) {
        continue
      }
      let (yes, seen, out) = self.fits(each.where_, row(id))
      if yes {
        ledger.looked(seen, false, "")
        guard each.with_new == Some(true) else {
          raise @run.Stop::Broken(
            "\{step.name}: it meets a \{entity} that this very dispatch has made, and does not say whether that one is meant too",
          )
        }
        had.push(key)
      } else {
        whole.aside.push({ row: key, seen, out, })
      }
    }
    ids.push(id)
  }
  // Those that fit now are put in line by what they have now, and that was asked of each of them,
  // whether it still fits when its turn comes or not.
  let by = match each.order {
    By(by) => by
    _ => []
  }
  let in_line : Array[String] = []
  let asked_by = async fn(id : String) {
    self.unwatched(() => {
      self.ask(() => {
        for o in by {
          ignore(row(id).read(Row({ entity, id, }), o.0))
        }
      })
    })
  }
  if by is [_, ..] {
    self.unnoted(() => {
      self.unwatched(() => self.sort(entity, by, ids, row))
      for id in ids {
        if self.fits(each.where_, row(id)).0 {
          in_line.push(id)
        }
      }
    })
    self.no_equals(entity, by, in_line, step.name)
    for id in in_line {
      asked_by(id)
    }
  }
  if each.order is AnyOrder(_) && ledger.other_way {
    ids.rev_in_place()
  }
  ledger.sweeps.push({
    turn: whole,
    entity,
    within: each.within,
    anchor: of,
    where_: each.where_,
    with_new: each.with_new,
    at: ledger.tick(),
    had,
  })
  let picked = match each.take {
    None => ids
    Some(n) => {
      let out = []
      for id in ids {
        let (yes, seen, why) = self.fits(each.where_, row(id))
        if !yes {
          whole.aside.push({ row: { entity, id, }, seen, out: why, })
          continue
        }
        ledger.looked(seen, false, "")
        if out.length() < n {
          out.push(id)
        }
      }
      out
    }
  }
  self.swept.push((step.name, of))
  let mut done = 0
  for i, id in picked {
    let key : @plan.RowKey = { entity, id, }
    let turn = ledger.begin(
      step,
      whole.list,
      whole.nth,
      whole.event,
      [..whole.path, Pass(i, !(each.order is Unsaid))],
      [..whole.causes, whole.n],
    )
    ledger.saw(There(key))
    // What the row before has caused is all done by now; whether this one still fits is asked anew.
    let (yes, seen, out) = if self.ask(() => self.store.get(key)) is Some(_) {
      self.fits(each.where_, row(id))
    } else {
      (false, [], [])
    }
    ledger.looked(seen, false, "")
    turn.out.append(out)
    if yes {
      done += 1
      if done == 2 && each.order is AnyOrder(_) {
        ledger.any_way[step.name] = ()
      }
      if by is [_, ..] && !in_line.contains(id) {
        asked_by(id)
        self.no_equals(entity, by, [..in_line, id], step.name)
      }
      self.choose(step, row(id), doing)
      self.follow(from)
    } else if each.take is Some(_) {
      raise @run.Stop::Broken(
        "\{step.name}: it picked a \{entity} among the first, and one before it has changed it so that it no longer fits",
      )
    } else {
      turn.passed_over = Some(key)
    }
  }
  if done == 0 && each.if_none is Some(plan) {
    raise refuse(plan)
  }
}

///|
/// By these columns; one that has no value comes last, whichever way it goes; the id decides at the
/// end.
async fn Work::sort(
  self : Work,
  entity : String,
  by : Array[(String, Bool)],
  ids : Array[String],
  row : (String) -> Eyes,
) -> Unit {
  let values : Map[String, Array[@plan.Value]] = Map([])
  for id in ids {
    values[id] = self.ask(() => {
      by.map(o => row(id).read(Row({ entity, id, }), o.0))
    })
  }
  let mut bad = false
  ids.sort_by((a, b) => {
    for i, o in by {
      let c = match (values[a][i], values[b][i]) {
        (Null | Gone, Null | Gone) => 0
        (Null | Gone, _) => return 1
        (_, Null | Gone) => return -1
        (x, y) =>
          @eval.compare(x, y) catch {
            _ => {
              bad = true
              0
            }
          }
      }
      if c != 0 {
        return if o.1 { c } else { -c }
      }
    }
    if @plan.RowKey::{ entity, id: a, }.before({ entity, id: b, }) {
      -1
    } else {
      1
    }
  })
  if bad {
    raise @run.Stop::Broken("the \{entity} cannot be put in order")
  }
}

///|
/// The first arm that holds is done, and no other.
async fn Work::choose(
  self : Work,
  step : @plan.StepPlan,
  eyes : Eyes,
  doing : Doing,
) -> Unit {
  if eyes.host is Some(Row(key)) {
    self.host = Some(key)
  }
  let ledger = self.ledger
  let all = ledger.sees_all
  defer {
    ledger.sees_all = all
  }
  for i, arm in step.arms {
    let rest = step.arms[i + 1:]
    let rest_refuse = rest is [_, ..] &&
      rest.iter().all(a => a.then is Refuse(_))
    // Where nothing but a refusal hangs on it, it is asked of all there is in the end.
    ledger.sees_all = all || arm.then is Refuse(_) || rest_refuse
    let (yes, places) = match arm.if_ {
      Always | Otherwise => (true, [])
      When(cond) => self.weigh(() => self.ask(() => @eval.holds(cond, eyes)))
      Judged(key, a, b, ..) =>
        self.weigh(() => {
          let (a, b) = self.ask(() => {
            (@eval.value(a, eyes), @eval.value(b, eyes))
          })
          guard self.run.engine.codes.get(key) is Some(Judge(judge)) else {
            raise @run.Stop::Broken("\{step.name}: its judgement is missing")
          }
          judge(copied(a), copied(b)) catch {
            error => raise @run.Stop::from(error, at=step.name)
          }
        })
    }
    let refuses = if yes { rest_refuse } else { arm.then is Refuse(_) }
    ledger.looked(places, refuses, "arm \{i + 1} of \{step.name}")
    ledger.sees_all = all
    if yes {
      self.act(arm.then, eyes, { ..doing, branch: Arm(i), }, step.entity)
      return
    }
  }
}

///|
/// `n + x` or `n - x` written into `n` itself, where `x` does not go by `n`: that `x`.
fn adds_to(column : String, value : @plan.Ast) -> @plan.Ast? {
  let is_it = (x : @plan.Ast) => {
    x is Cell(Host | After, path) && path.hops is [] && path.column == column
  }
  let free = (x : @plan.Ast) => {
    let mut yes = true
    x.walk(y => if is_it(y) { yes = false })
    yes
  }
  match value {
    Apply(Add, [a, x]) if is_it(a) && a is Cell(Host, _) && free(x) => Some(x)
    Apply(Add, [x, a]) if is_it(a) && a is Cell(Host, _) && free(x) => Some(x)
    Apply(Sub, [a, x]) if is_it(a) && a is Cell(Host, _) && free(x) => Some(x)
    _ => None
  }
}

///|
/// The same for every turn of the dispatch, whatever the others do.
fn Work::always(self : Work, value : @plan.Ast, event : Kind) -> Bool {
  if value is Cell(Event, _) && event is Start && self.start is Given(_, _, _) {
    return true
  }
  let mut yes = true
  value.walk(x => {
    if x
      is (Cell(_, _)
      | IdOf(_)
      | Mine(_)
      | IsLive(_, _)
      | Beside(_)
      | HowMany(_)
      | Newborn(_)) {
      yes = false
    }
  })
  yes
}

///|
/// Whether what caused the rule has a say in it.
fn by_event(value : @plan.Ast) -> Bool {
  let mut out = false
  value.walk(x => {
    if x
      is (Cell(Event | Was, _)
      | IdOf(Event | Was)
      | Held({ on: Event | Was, .. })) {
      out = true
    }
  })
  out
}

///|
/// Everything is worked out from the row as it was; then the row is changed, in one go; then the
/// new ones are born, which may also ask for the row as it has become; last it is removed.
async fn Work::act(
  self : Work,
  then : @plan.ThenPlan,
  eyes : Eyes,
  doing : Doing,
  entity : String,
) -> Unit {
  let effects = match then {
    Refuse(plan) => raise @run.Stop::Refused(plan, at=doing.rule, about=None)
    Skip(_) => return
    Apply(effects) => effects
  }
  let host = match eyes.host {
    Some(Row(key)) => Some(key)
    _ => None
  }
  let own = () => {
    guard host is Some(key) else {
      raise @run.Stop::Broken(
        "\{doing.rule}: it changes a row where there is none",
      )
    }
    key
  }
  let ledger = self.ledger
  let patch : @plan.Cells = Map([])
  let hows : Map[String, Wrote] = Map([])
  let moved = []
  let births = []
  let mut removes = None
  for n, effect in effects {
    match effect {
      Set(cell) => {
        let key = own()
        if adds_to(cell.column, cell.value) is Some(x) {
          // Whoever adds to a number has not asked what it is.
          ignore(self.ask(() => @eval.value(x, eyes)))
          patch[cell.column] = self.unnoted(() => {
            self.ask(() => self.cell(entity, cell, eyes))
          })
          hows[cell.column] = Adds
        } else {
          let value = self.ask(() => self.cell(entity, cell, eyes))
          patch[cell.column] = value
          hows[cell.column] = if ledger.turn is Some(turn) &&
            self.always(cell.value, turn.event.kind) {
            Always(value)
          } else {
            Worked(value, goes_by(cell.value, cell.column))
          }
          if ledger.turn is Some(turn) && !by_event(cell.value) {
            turn.by_host[Cell(key, cell.column)] = ()
          }
        }
      }
      SetIfGiven(cell) => {
        ignore(own())
        if self.ask(() => @eval.value(cell.value, eyes)) is One(m) &&
          m.get("to") is Some(value) {
          patch[cell.column] = value
          hows[cell.column] = Worked(value, false)
        }
      }
      Moves(column~, from~, to~, or_refuse~) => {
        let key = own()
        let (yes, places) = self.weigh(() => {
          self.ask(() => {
            eyes.read(Row(key), column) is Text(state) && from.contains(state)
          })
        })
        let mine = Place::Cell(key, column)
        let asked = ledger.turn is Some(turn) && turn.seen.contains(mine)
        ledger.looked(places, true, "\{doing.rule}, before it moves it on")
        if !asked && ledger.turn is Some(turn) && turn.seen.contains(mine) {
          turn.from_only[mine] = ()
        }
        guard yes else {
          if self.ops is Some(_) &&
            self.reached.get((key, column, to)) is Some(ways) &&
            ways.iter().any(w => same_way(w, effects)) &&
            self.ask(() => self.store.get(key)) is Some(row) &&
            row.cells.get(column) == Some(Text(to)) {
            self.met = true
            return
          }
          guard or_refuse is Some(or_refuse) else {
            raise @run.Stop::Broken(
              "\{doing.rule}: \{column} is in none of the states it is moved from, and what is done then is not said",
            )
          }
          raise @run.Stop::Refused(or_refuse, at=doing.rule, about=None)
        }
        patch[column] = Text(to)
        hows[column] = Moved(Text(to))
        moved.push((column, to, n))
      }
      Rewrite(columns) =>
        for column, value in self.version_of(own(), columns, doing) {
          patch[column] = value
          hows[column] = Worked(value, false)
        }
      Born(entity=born, cells) => {
        let after = cells.iter().any(c => says_after(c.value))
        births.push(
          (
            n,
            born,
            cells,
            if after {
              None
            } else {
              Some(self.ask(() => self.cells(born, cells, eyes)))
            },
          ),
        )
      }
      Remove => {
        ignore(own())
        removes = Some(n)
      }
    }
  }
  let before = if births.iter().any(b => b.3 is None) {
    Some(self.store.now.copy())
  } else {
    None
  }
  if host is Some(key) && !patch.is_empty() {
    let effect = then.change().unwrap_or(0)
    self.update(key, patch, hows, { ..doing, effect, })
    for one in moved {
      ledger.nth += 1
      let cells = self.cells_now(key)
      self.enters(
        key,
        one.0,
        one.1,
        cells,
        { ..doing, effect: one.2, },
        effects,
      )
    }
  }
  for birth in births {
    let (effect, born, cells, values) = birth
    let values = match values {
      Some(values) => values
      None => {
        let eyes = { ..eyes, after: eyes.host, frame: before, }
        self.ask(() => self.cells(born, cells, eyes))
      }
    }
    ignore(
      self.insert(
        born,
        values,
        { ..doing, effect, },
        by_kernel=another_each_time(
          cells,
          match eyes.event {
            Some(Row(key)) => self.made.contains(key)
            _ => true
          },
        ),
      ),
    )
  }
  if removes is Some(effect) {
    self.remove(own(), { ..doing, effect, })
  }
  self.account()
}

///|
fn goes_by(value : @plan.Ast, column : String) -> Bool {
  let mut out = false
  value.walk(x => {
    if x is Cell(Host | After, { hops: [], column: c, .. }) && c == column {
      out = true
    }
  })
  out
}

///|
fn says_after(value : @plan.Ast) -> Bool {
  let mut out = false
  value.walk(x => {
    if x is (Cell(After, _) | IdOf(After) | Held({ on: After, .. })) {
      out = true
    }
  })
  out
}

///|
/// The columns that go by what is another each time, and says nothing of whether it is the same thing.
fn another_each_time(
  cells : Array[@plan.CellPlan],
  new_event : Bool,
) -> Array[String] {
  let out = []
  for cell in cells {
    let mut yes = false
    cell.value.walk(a => {
      if a is (Now | EvenLate(_) | Received) || (new_event && a is IdOf(Event)) {
        yes = true
      }
    })
    if yes {
      out.push(cell.column)
    }
  }
  out
}
