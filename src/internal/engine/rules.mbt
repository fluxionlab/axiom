///|
fn Happened::stand(self : Happened, work : Work) -> Stand {
  match self.row {
    None => { event: work.start, was: Some(work.start), }
    Some(key) =>
      { event: Caused(key, self.cells), was: Some(Kept(key, self.cells)), }
  }
}

///|
fn Happened::name(self : Happened) -> String {
  match (self.kind, self.row) {
    (Birth, Some(row)) => "\{row.entity} born"
    (Enters(column, state), Some(row)) =>
      "\{row.entity}.\{column} enters \{state}"
    _ => "the start"
  }
}

///|
/// The rules this causes, and those causes whose rules are to be done before.
fn Work::rules_of(self : Work, event : Happened) -> Array[@plan.StepPlan] {
  if event.kind is Start {
    return self.first_steps
  }
  let out = []
  for wire in self.program().wires {
    if event.is_(wire.on) {
      out.append(wire.steps)
    }
  }
  out
}

///|
fn Happened::is_(self : Happened, source : @plan.SourcePlan) -> Bool {
  match (source, self.kind, self.row) {
    (Born(entity), Birth, Some(row)) => row.entity == entity
    (Enters(entity~, column~, state~), Enters(c, s), Some(row)) =>
      row.entity == entity && c == column && s == state
    _ => false
  }
}

///|
/// Whether the rules of `self` are said to wait for those of `other`.
fn Work::waits_for(self : Work, one : Happened, other : Happened) -> Bool {
  self.program().wires
  .iter()
  .any(w => one.is_(w.on) && w.after.iter().any(s => other.is_(s))) &&
  one.name() != other.name()
}

///|
/// What one thing has caused, in the order it was caused; where one is said to come after another,
/// it waits for it.
fn Work::line_up(self : Work, given : Array[Happened]) -> Array[Happened] {
  let left = given.copy()
  let out = []
  while left is [_, ..] {
    let i = left
      .search_by(h => !left.iter().any(o => self.waits_for(h, o)))
      .unwrap_or(0)
    out.push(left.remove(i))
  }
  out
}

///|
/// Everything caused since `from`: each one with all that it causes in turn, then the next.
async fn Work::follow(self : Work, from : Int32) -> Unit {
  let next = self.line_up(self.queue[from:].to_owned())
  self.queue.truncate(from)
  guard next is [_, ..] else { return }
  self.deep += 1
  guard self.deep < 100 else {
    raise @run.Stop::Broken("one rule causes another without end")
  }
  for event in next {
    for step in self.rules_of(event) {
      self.step(step, event)
    }
  }
  self.deep -= 1
}

///|
async fn Work::step(
  self : Work,
  step : @plan.StepPlan,
  event : Happened,
) -> Unit {
  self.turn(step)
  let from = self.queue.length()
  let stand = event.stand(self)
  // Which rows it is about may be told by what has been done since the locks were taken.
  self.hold_for(event.node, stand)
  let none = self.eyes(event=stand.event, was?=stand.was)
  let doing : Doing = { rule: step.name, arm: 0, node: event.node, }
  let entity = step.entity
  let by_id = async fn(id : @plan.Value, missing : @plan.ThenPlan) {
    if id is Text(id) && self.ask(() => none.there({ entity, id, })) {
      self.choose(
        step,
        on(none, { row: Row({ entity, id, }), newborn: false, }),
        doing,
      )
    } else {
      self.act(missing, none, doing, entity)
    }
  }
  match step.host {
    At(ById(ast, missing~)) =>
      by_id(self.ask(() => @eval.value(ast, none)), missing)
    At(ByMaybe(ast, none=nobody, missing~)) =>
      match self.ask(() => @eval.value(ast, none)) {
        Null => self.act(nobody, none, doing, entity)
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
      match self.with_key(entity, key, of, step.name) {
        Some(id) =>
          self.choose(
            step,
            on(none, { row: Row({ entity, id, }), newborn: false, }),
            doing,
          )
        None => self.act(missing, none, doing, entity)
      }
    }
    At(OrBorn(key~, cells, rest~)) => {
      let of = self.ask(() => self.cells(entity, cells, none))
      let rest = self.ask(() => self.cells(entity, rest, none))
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
          let row = self.insert(entity, of, doing)
          self.choose(step, on(none, { row: Row(row), newborn: true, }), doing)
        }
      }
    }
    Each(each) => self.sweep(step, each, event, none, doing, from)
  }
  self.follow(from)
}

///|
fn Work::turn(self : Work, step : @plan.StepPlan) -> Unit raise @run.Stop {
  self.turns += 1
  guard self.turns < 10_000 else {
    raise Broken("\{step.name}: one rule causes another without end")
  }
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
    _ =>
      raise @run.Stop::Broken(
        "\{rule}: it looks for a \{entity} by a key that two have at this point",
      )
  }
}

///|
async fn Work::sweep(
  self : Work,
  step : @plan.StepPlan,
  each : @plan.EachPlan,
  event : Happened,
  none : Eyes,
  doing : Doing,
  from : Int32,
) -> Unit {
  ignore(event)
  let entity = step.entity
  let refuse = (plan : @plan.RefusalPlan) => {
    @run.Stop::Refused(plan, at=step.name, about=None)
  }
  guard self.ask(() => {
      @eval.value(each.of, none) is Text(id) &&
      none.there({ entity: each.anchor, id, })
    }) &&
    self.ask(() => @eval.value(each.of, none)) is Text(of) else {
    raise refuse(each.missing)
  }
  let row = (id : String) => {
    on(none, { row: Row({ entity, id, }), newborn: false, })
  }
  let fits = async fn(id : String) {
    self.ask(() => @eval.holds(each.where_, row(id)))
  }
  let ids = []
  for
    id in self.ask(() => {
      self.store.children({ entity, column: each.within, of, })
    }) {
    if self.made.contains({ entity, id, }) {
      match each.with_new {
        Some(false) => continue
        Some(true) => ()
        None =>
          if fits(id) {
            raise @run.Stop::Broken(
              "\{step.name}: it meets a \{entity} that this very dispatch has made, and does not say whether that one is meant too",
            )
          }
      }
    }
    ids.push(id)
  }
  if each.order is By(by) {
    self.sort(entity, by, ids, row)
  }
  let picked = match each.take {
    None => ids
    Some(n) => {
      let out = []
      for id in ids {
        if out.length() < n && fits(id) {
          out.push(id)
        }
      }
      out
    }
  }
  self.swept.push((step.name, of))
  let mut some = false
  for id in picked {
    self.turn(step)
    // What the row before has caused is all done by now; whether this one still fits is asked anew.
    let there = self.ask(() => self.store.get({ entity, id, }) is Some(_))
    if there && fits(id) {
      some = true
      self.choose(step, row(id), doing)
      self.follow(from)
    } else if each.take is Some(_) {
      raise @run.Stop::Broken(
        "\{step.name}: it picked a \{entity} among the first, and one before it has changed it so that it no longer fits",
      )
    }
  }
  if !some && each.if_none is Some(plan) {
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
  for i, arm in step.arms {
    let yes = match arm.if_ {
      Always | Otherwise => true
      When(cond) => self.ask(() => @eval.holds(cond, eyes))
      Judged(key, a, b) => {
        let (a, b) = self.ask(() => (@eval.value(a, eyes), @eval.value(b, eyes)))
        guard self.run.engine.codes.get(key) is Some(Judge(judge)) else {
          raise @run.Stop::Broken("\{step.name}: its judgement is missing")
        }
        judge(a, b) catch {
          error => raise @run.Stop::from(error, at=step.name)
        }
      }
    }
    if yes {
      self.act(arm.then, eyes, { ..doing, arm: i, }, step.entity)
      return
    }
  }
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
  let patch : @plan.Cells = Map([])
  let moved = []
  let births = []
  let mut removes = false
  for effect in effects {
    match effect {
      Set(cell) => {
        ignore(own())
        patch[cell.column] = self.ask(() => self.cell(entity, cell, eyes))
      }
      SetIfGiven(cell) => {
        ignore(own())
        if self.ask(() => @eval.value(cell.value, eyes)) is One(m) &&
          m.get("to") is Some(value) {
          patch[cell.column] = value
        }
      }
      Moves(column~, from~, to~, or_refuse~) => {
        let key = own()
        guard self.ask(() => eyes.read(Row(key), column)) is Text(state) &&
          from.contains(state) else {
          raise @run.Stop::Refused(or_refuse, at=doing.rule, about=None)
        }
        patch[column] = Text(to)
        moved.push((column, to))
      }
      Rewrite(columns) =>
        for column, value in self.version_of(own(), columns, doing) {
          patch[column] = value
        }
      Born(entity=born, cells) => {
        let after = cells.iter().any(c => says_after(c.value))
        births.push(
          (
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
        removes = true
      }
    }
  }
  let before = if births.iter().any(b => b.2 is None) {
    Some(self.store.now.copy())
  } else {
    None
  }
  if host is Some(key) && !patch.is_empty() {
    self.update(key, patch, doing)
    for one in moved {
      let cells = self.cells_now(key)
      self.enters(key, one.0, one.1, cells, doing)
    }
  }
  for birth in births {
    let (born, cells, values) = birth
    let values = match values {
      Some(values) => values
      None => {
        let eyes = { ..eyes, after: eyes.host, frame: before, }
        self.ask(() => self.cells(born, cells, eyes))
      }
    }
    ignore(self.insert(born, values, doing))
  }
  if removes {
    self.remove(own(), doing)
  }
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
