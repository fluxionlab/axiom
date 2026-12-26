///|
/// Every expression that is asked or computed when something is done, wherever it stands. What says who
/// may call and whose a row is that a payload names is not among them: it is told by `WhoPlan` and
/// `WhosePlan`.
pub fn Program::expressions(self : Program, visit : (Ast) -> Unit) -> Unit {
  for l in self.limits {
    l.gates.each(g => visit(g.cond))
    l.checks.each(c => visit(c.cond))
  }
  for d in self.derived {
    match d.formula {
      Count | Lookup(_) => ()
      Sum(x) => visit(x)
      Latest(value~, by~) | Earliest(value~, by~) => {
        visit(value)
        visit(by)
      }
    }
    visit(d.where_)
  }
  for a in self.asks {
    a.checks.each(c => visit(c.cond))
    for p in a.placed() {
      p.item.ty.walk(t => {
        if t is Record(r) {
          r.checks.each(c => visit(c.cond))
        }
      })
    }
    for n in a.needs {
      n.find.expressions(visit)
      visit(n.cond)
    }
    for r in a.reads {
      if r is All(where_=Some(x), ..) {
        visit(x)
      }
    }
  }
  for p in self.processes {
    p.sends.each(s => visit(s.value))
    p.checks.each(c => visit(c.cond))
    for item in p.receipt {
      item.ty.walk(t => if t is Record(r) { r.checks.each(c => visit(c.cond)) })
    }
  }
  for t in self.timers {
    visit(t.while_)
  }
  self.steps(s => s.expressions(visit))
}

///|
/// Every rule, whatever causes it.
pub fn Program::steps(self : Program, visit : (StepPlan) -> Unit) -> Unit {
  self.asks.each(a => a.steps.each(visit))
  self.wires.each(w => w.steps.each(visit))
  self.processes.each(p => p.steps().each(visit))
  self.timers.each(t => t.steps.each(visit))
}

///|
/// All its rules, whichever answer they are for.
pub fn ProcessPlan::steps(self : ProcessPlan) -> Array[StepPlan] {
  let out = [..self.completed, ..self.failed]
  match self.late {
    Rules(completed~, failed~) => {
      out.append(completed)
      out.append(failed)
    }
    OnlyRecorded(_) | Unsaid => ()
  }
  match self.turned {
    Rules(completed~, failed~) => {
      out.append(completed)
      out.append(failed)
    }
    OnlyRecorded(_) => ()
  }
  out
}

///|
pub fn StepPlan::expressions(self : StepPlan, visit : (Ast) -> Unit) -> Unit {
  match self.host {
    At(find) => find.expressions(visit)
    Each(each) => {
      visit(each.of)
      visit(each.where_)
      if each.shut is Closed(x, _) {
        visit(x)
      }
    }
  }
  for arm in self.arms {
    match arm.if_ {
      Always | Otherwise => ()
      When(x) => visit(x)
      Judged(_, a, b, called=_) => {
        visit(a)
        visit(b)
      }
    }
    arm.then.expressions(visit)
  }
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
      Moves(column=_, from=_, to=_, or_refuse=_) | Remove | Rewrite(_) => ()
    }
  }
}
