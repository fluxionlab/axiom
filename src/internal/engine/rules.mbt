///|
fn Happened::stand(self : Happened, work : Work) -> Stand {
  match self.row {
    None => { event: work.start, was: Some(work.start), }
    Some(key) =>
      { event: Caused(key, self.cells), was: Some(Kept(key, self.cells)), }
  }
}

///|
/// The rules this causes. Their order is that of `Program::caused_by`, by which the plan counts them.
fn Work::rules_of(self : Work, event : Happened) -> Array[@plan.StepPlan] {
  let out = []
  for wire in self.program().wires {
    let causes = match (event.kind, event.row, wire.on) {
      (Birth, Some(row), Born(entity)) => row.entity == entity
      (Enters(c, s), Some(row), Enters(entity~, column~, state~)) =>
        row.entity == entity && c == column && s == state
      _ => false
    }
    if causes {
      out.append(wire.steps)
    }
  }
  if event.kind is Start {
    self.first_steps
  } else {
    out
  }
}

///|
/// Does a rule that is about one row.
async fn Work::step(self : Work, find : @plan.FindPlan, call : Call) -> Unit {
  let { step, event, place, .. } = call
  let ledger = self.ledger
  let stand = event.stand(self)
  // Which rows it is about may be told by what has been done since the locks were taken.
  self.hold_for(event.node, stand, rule=step.name)
  let none = self.eyes(event=stand.event, was?=stand.was, rule=step.name)
  let doing = Doing::of(
    step.from(node=event.node, step=place, branch=Arm(0), effect=0),
  )
  let entity = step.entity
  let by_id = async fn(id : @plan.Value, missing : @plan.ThenPlan?) {
    if id is Text(id) && ledger.turn is Some(turn) {
      turn.about = Some({ entity, id, })
    }
    if id is Text(id) && self.ask(() => none.there({ entity, id, })) {
      self.choose(
        step,
        on(none, { row: Row({ entity, id, }), newborn: false, }),
        doing,
      )
    } else {
      guard missing is Some(missing) else {
        raise self.not_there(step.name, entity, id, cause=stand.event)
      }
      self.act(missing, none, { ..doing, branch: Missing, }, entity)
    }
  }
  match find {
    ById(ast, missing~) =>
      by_id(self.ask(() => @eval.value(ast, none)), missing)
    ByMaybe(ast, none=nobody, missing~) =>
      match self.ask(() => @eval.value(ast, none)) {
        Null => self.act(nobody, none, { ..doing, branch: Nobody, }, entity)
        id => by_id(id, missing)
      }
    OwnRow => {
      let id = stand.event.id()
      guard self.ask(() => none.there({ entity, id, })) else {
        raise @run.Stop::Broken("\{step.name}: \{cause_is_gone(entity)}")
      }
      self.choose(
        step,
        on(none, { row: Row({ entity, id, }), newborn: false, }),
        doing,
      )
    }
    ByKey(key~, cells, missing~) => {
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
        None =>
          self.act(
            missing,
            none,
            { ..doing, branch: Missing, },
            entity,
            sought=(key, of),
          )
      }
    }
    OrBorn(key~, cells, rest~) => {
      let of = self.ask(() => self.cells(entity, cells, none))
      match self.with_key(entity, key, of, step.name) {
        Some(id) =>
          self.choose(
            step,
            on(none, { row: Row({ entity, id, }), newborn: false, }),
            doing,
          )
        None => {
          // Where the row is there nobody asks what a new one would get, as with `by_key`.
          for column, value in self.ask(() => self.cells(entity, rest, none)) {
            of[column] = value
          }
          let row = self.insert(
            entity,
            of,
            { ..doing, branch: Newborn, },
            by?=self.of_key(entity, key, of),
          )
          self.account()
          self.choose(step, on(none, { row: Row(row), newborn: true, }), doing)
        }
      }
    }
  }
}

///|
/// Another has removed it, before its turn. A rule about some other row can go by what stood in it all the same.
fn cause_is_gone(entity : String) -> String {
  "the \{entity} that caused it is gone by the time the rule comes to it (a rule about another row reads what stood in it then with `was`)"
}

///|
/// It was not said what is done where there is no such row. If this dispatch has removed the very row that
/// caused the rule, two rules of the application are at odds, and it is no fault of the caller's, whoever has
/// named the row. Else, if the payload names it, the caller has given an id that leads nowhere; otherwise there
/// always is one.
fn Work::not_there(
  self : Work,
  rule : String,
  entity : String,
  id : @plan.Value,
  cause? : At,
) -> @run.Stop {
  if cause is Some(Caused(key, _)) &&
    key.entity == entity &&
    id == Text(key.id) &&
    self.store.now.get(key) is Some(None) {
    return Broken(
      "\{rule}: \{cause_is_gone(entity)}, and what is done then is not said",
    )
  }
  if id is Text(id) && self.named(id) {
    return Refused({ code: "not_found", }, at=rule, about=None)
  }
  Broken(
    "\{rule}: there is no such \{entity}, and what is done then is not said",
  )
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
/// Somebody goes by which row has this key.
fn Work::seeks_key(self : Work, entity : String, key : Int32) -> Unit {
  guard self.program().limits_of(entity) is Some(limits) &&
    limits.keys.get(key) is Some(plan) else {
    return
  }
  let columns = plan.columns.copy()
  if plan.while_ is Some((state, _)) {
    columns.push(state)
  }
  self.ledger.seeks(entity, columns)
}

///|
/// What a row is born of that is made for a key: whoever comes first makes it, and the others find it.
fn Work::of_key(
  self : Work,
  entity : String,
  key : Int32,
  cells : @plan.Cells,
) -> String? raise @run.Stop {
  match self.key_place(entity, key, cells) {
    Some(Key(_, _, name)) => Some("\{entity} \{key} \{name}")
    _ => None
  }
}

///|
/// A row that is born in a state in which the key does not hold is not the one that is looked for by it.
fn Work::key_holds(
  self : Work,
  entity : String,
  key : Int32,
  cells : @plan.Cells,
) -> Bool {
  self.program().limits_of(entity) is Some(limits) &&
  limits.keys.get(key) is Some(plan) &&
  plan.holds_in(cells)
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
  let place = self.key_place(entity, key, cells)
  self.seeks_key(entity, key)
  let found = self.ask(() => {
    if place is Some(at) {
      self.look_for_key(at, cells)
    }
    self.store.with_key(entity, key, cells)
  })
  match found {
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
/// By these columns; one that has no value comes last, whichever way it goes; the id decides at the
/// end.
async fn Work::sort(
  self : Work,
  entity : String,
  by : Array[@plan.InOrder[String]],
  ids : Array[String],
  row : (String) -> Eyes,
) -> Unit {
  let values : Map[String, Array[@plan.Value]] = Map([])
  self.read_ahead(ids, id => {
    for o in by {
      ignore(row(id).read(Row({ entity, id, }), o.of))
    }
  })
  for id in ids {
    values[id] = self.ask(() => {
      by.map(o => row(id).read(Row({ entity, id, }), o.of))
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
        return if o.rising { c } else { -c }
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
  let ledger = self.ledger
  if eyes.host is Some(Row(key)) {
    self.host = Some(key)
    if ledger.turn is Some(turn) {
      turn.about = Some(key)
    }
  }
  for i, arm in step.arms {
    let rest = step.arms[i + 1:]
    let rest_refuse = rest is [_, ..] &&
      rest.iter().all(a => a.then is Refuse(_))
    let (yes, places) = match arm.if_ {
      Always | Otherwise => (true, [])
      When(cond) => self.weigh(() => self.ask(() => @eval.holds(cond, eyes)))
      Judged(key, a, b, ..) =>
        self.weigh(() => {
          let (a, b) = self.ask(() => {
            (@eval.value(a, eyes), @eval.value(b, eyes))
          })
          self.run.judges(step.name, key, a, b)
        })
    }
    let refuses = if yes { rest_refuse } else { arm.then is Refuse(_) }
    ledger.looked(places, refuses, "arm \{i + 1} of \{step.name}")
    if yes {
      self.act(arm.then, eyes, { ..doing, branch: Arm(i), }, step.entity)
      return
    }
  }
}

///|
/// What the application judges of these two values. It goes by nothing else, so it says the same whenever it is asked. Where
/// it does not, some would have been done by the one answer and some by the other, and nothing is done at all.
fn Run::judges(
  self : Run,
  rule : String,
  key : @plan.CodeKey,
  a : @plan.Value,
  b : @plan.Value,
) -> Bool raise @run.Stop {
  guard self.engine.codes.get(key) is Some(Judge(judge)) else {
    raise Broken("\{rule}: its judgement is missing")
  }
  let says = judge(copied(a), copied(b)) catch {
    error => raise @run.Stop::from(error, at=rule)
  }
  let name = "\{@debug.to_string(key)} \{@names.spelled(a)} \{@names.spelled(b)}"
  let was = self.judged.get(name).unwrap_or(Some(says))
  self.judged[name] = if was == Some(says) { was } else { None }
  guard was == Some(says) else {
    raise Broken(
      "\{rule}: its judgement says one thing and then another of the same two values",
    )
  }
  says
}

///|
/// Everything is worked out from the row as it was; then the row is changed, in one go; then the
/// new ones are born, which may also ask for the row as it has become; last it is removed. `sought`: the
/// key that was looked for and that no row has.
async fn Work::act(
  self : Work,
  then : @plan.ThenPlan,
  eyes : Eyes,
  doing : Doing,
  entity : String,
  sought? : (Int32, @plan.Cells),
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
        ignore(own())
        if adds_to(cell.column, cell.value) is Some(x) {
          // Whoever adds to a number has not asked what it is.
          ignore(self.ask(() => @eval.value(x, eyes)))
          patch[cell.column] = self.unnoted(() => {
            self.ask(() => self.cell(entity, cell, eyes))
          })
          hows[cell.column] = Adds
        } else {
          let (value, read) = self.worked_from(() => {
            self.ask(() => self.cell(entity, cell, eyes))
          })
          patch[cell.column] = value
          hows[cell.column] = if self.call is Some(call) &&
            self
            .facts()
            .always(
              cell.value,
              payload=by_payload(self, call.event.kind),
              of=entity,
            ) {
            Always(value)
          } else {
            Worked(value, self.has_a_say(Cell(own(), cell.column), read))
          }
          self.is_worked_out_anew(own(), cell, eyes, if_given=false)
        }
      }
      SetIfGiven(cell) => {
        let key = own()
        let (edit, read) = self.worked_from(() => {
          self.ask(() => @eval.value(cell.value, eyes))
        })
        if edit is One(m) && m.get("to") is Some(value) {
          patch[cell.column] = value
          hows[cell.column] = Worked(
            value,
            self.has_a_say(Cell(key, cell.column), read),
          )
          self.is_worked_out_anew(key, cell, eyes, if_given=true)
        }
      }
      Moves(column~, from~, to~, or_refuse~) => {
        let key = own()
        let (yes, places) = self.weigh(() => {
          self.ask(() => {
            eyes.read(Row(key), column) is Text(state) && from.contains(state)
          })
        })
        ledger.looked(places, true, "\{doing.rule}, before it moves it on")
        guard yes else {
          if self.reached.get((key, column, to)) is Some(ways) &&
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
  // Of two that bring a row to one state, or make the row for one key, only the first does what is done along
  // with it. So what is born then is told by the state, or by the key.
  let mut by : String? = None
  if host is Some(key) && moved is [one, ..] {
    by = Some("\{key.entity} \{key.id} \{one.0} \{one.1}")
  }
  if sought is Some((key, of)) {
    let name = self.of_key(entity, key, of)
    for birth in births {
      if birth.1 == entity &&
        birth.3 is Some(cells) &&
        self.of_key(entity, key, cells) == name &&
        self.key_holds(entity, key, cells) {
        by = name
      }
    }
  }
  if host is Some(key) && !patch.is_empty() {
    let effect = then.change().unwrap_or(0)
    self.update(key, patch, hows, { ..doing, effect, })
    for one in moved {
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
    let eyes = if values is None {
      { ..eyes, after: eyes.host, frame: before, }
    } else {
      eyes
    }
    let values = match values {
      Some(values) => values
      None => self.ask(() => self.cells(born, cells, eyes))
    }
    let met = self.come_upon.length()
    let key = self.insert(
      born,
      values,
      { ..doing, effect, },
      by?,
      made_by=(cells, eyes),
    )
    if self.come_upon.length() > met {
      self.is_told_the_same(key, cells, eyes)
    }
  }
  if removes is Some(effect) {
    self.remove(own(), { ..doing, effect, })
  }
  self.account()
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
