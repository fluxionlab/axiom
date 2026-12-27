///|
/// A rule, with what causes it.
#derive(Debug)
pub(all) struct CausedPlan {
  step : StepPlan
  /// The entity of the row that causes it, or the interaction where that does.
  event : String
  /// The interaction, where it is one of its own rules.
  ask : AskPlan?
}

///|
/// Every rule there is, be it reached or not. The application is taken apart by its fields: one that is
/// added does not compile until it is said here whether there are rules in it.
pub fn Program::caused(self : Program) -> Array[CausedPlan] {
  let {
    asks,
    wires,
    processes,
    timers,
    entities: _,
    limits: _,
    derived: _,
    policies: _,
    said: _,
    queries: _,
    waits: _,
    settings: _,
    digest_keys: _,
    contacts: _,
    unfinished: _,
    unrecorded: _,
    roots: _,
    doors: _,
    fingerprint: _,
  } = self
  let out = []
  let add = (steps : Array[StepPlan], event : String, ask : AskPlan?) => {
    steps.each(step => out.push({ step, event, ask, }))
  }
  asks.each(a => add(a.steps, a.name, Some(a)))
  for w in wires {
    let event = match w.on {
      Born(entity) | Enters(entity~, column=_, state=_) => entity
    }
    add(w.steps, event, None)
  }
  processes.each(p => add(p.steps(), p.entity, None))
  timers.each(t => add(t.steps, t.entity, None))
  out
}

///|
/// What nobody has written besides: what is done when all attempts to ask another system are used up.
pub fn Program::unwritten(self : Program) -> Array[CausedPlan] {
  self.processes.map(p => { step: p.lost(), event: p.entity, ask: None, })
}

///|
/// Every rule, whatever causes it.
pub fn Program::steps(self : Program, visit : (StepPlan) -> Unit) -> Unit {
  self.caused().each(c => visit(c.step))
}

///|
/// The entities with a key that `replays` of which a rule makes rows that go by when that was received which has
/// caused them. What a decision goes by is not told here: it is code.
pub fn Program::replays_by_received(self : Program) -> Array[String] {
  let out = []
  self.steps(step => {
    for one in step.branches() {
      guard one.1 is Apply(effects) else { continue }
      for effect in effects {
        if effect is Born(entity~, cells) &&
          !out.contains(entity) &&
          self.limits_of(entity) is Some(limits) &&
          limits.keys.iter().any(k => k.replays) &&
          cells.iter().any(c => c.value.goes_by_received()) {
          out.push(entity)
        }
      }
    }
  })
  out
}

///|
pub fn Ast::goes_by_received(self : Ast) -> Bool {
  let mut out = false
  self.walk(a => if a is Received { out = true })
  out
}

///|
/// All its rules, whichever answer they are for.
pub fn ProcessPlan::steps(self : ProcessPlan) -> Array[StepPlan] {
  let {
    completed,
    failed,
    turned,
    late,
    name: _,
    entity: _,
    column: _,
    starts: _,
    sends: _,
    times: _,
    within: _,
    unknown: _,
    look_up: _,
    receipt: _,
    checks: _,
  } = self
  let out = [..completed, ..failed]
  match late {
    Rules(completed~, failed~) => {
      out.append(completed)
      out.append(failed)
    }
    OnlyRecorded(_) | Unsaid => ()
  }
  match turned {
    Rules(completed~, failed~) => {
      out.append(completed)
      out.append(failed)
    }
    OnlyRecorded(_) => ()
  }
  out
}

///|
pub fn FindPlan::expressions(self : FindPlan, visit : (Ast) -> Unit) -> Unit {
  let cells = (cells : Array[CellPlan]) => cells.each(c => visit(c.value))
  match self {
    ById(x, missing~) => {
      visit(x)
      if missing is Some(then) {
        then.expressions(visit)
      }
    }
    ByMaybe(x, none~, missing~) => {
      visit(x)
      none.expressions(visit)
      if missing is Some(then) {
        then.expressions(visit)
      }
    }
    ByKey(key=_, by, missing~) => {
      cells(by)
      missing.expressions(visit)
    }
    OrBorn(key=_, by, rest~) => {
      cells(by)
      cells(rest)
    }
    OwnRow => ()
  }
}

///|
pub fn ThenPlan::expressions(self : ThenPlan, visit : (Ast) -> Unit) -> Unit {
  guard self is Apply(effects) else { return }
  for e in effects {
    match e {
      Set(c) | SetIfGiven(c) => visit(c.value)
      Born(entity=_, cells) => cells.each(c => visit(c.value))
      Moves(column=_, from=_, to=_, or_refuse=_) | Remove => ()
    }
  }
}
