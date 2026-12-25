// What several checks ask of the declarations. Whatever goes through rules, their effects or what an
// expression reads goes through here, so that a new place to write something in is seen by all.

///|
/// A rule, with what causes it.
priv struct Caused {
  step : @plan.StepPlan
  /// The entity of the row that causes it, or the interaction where that does.
  event : String
  /// The interaction, where it is one of its own rules.
  ask : @plan.AskPlan?
}

///|
/// Every rule there is, be it reached or not.
fn caused(program : @plan.Program) -> Array[Caused] {
  let out : Array[Caused] = []
  let add = (
    steps : Array[@plan.StepPlan],
    event : String,
    ask : @plan.AskPlan?,
  ) => steps.each(step => out.push({ step, event, ask, }))
  program.asks.each(a => add(a.steps, a.name, Some(a)))
  for w in program.wires {
    add(
      w.steps,
      match w.on {
        Born(entity) | Enters(entity~, ..) => entity
      },
      None,
    )
  }
  program.processes.each(p => add(p.steps(), p.entity, None))
  program.timers.each(t => add(t.steps, t.entity, None))
  out
}

///|
/// What is told of every rule.
fn each_rule(
  told : (World, Caused) -> Array[String],
) -> (World) -> Array[(String, String)] {
  w => w.caused.map(c => told(w, c).map(what => (c.step.name, what))).flatten()
}

///|
/// All that a rule may do, in whichever branch.
fn effects(step : @plan.StepPlan) -> Array[@plan.EffectPlan] {
  let out = []
  for b in step.branches() {
    if b.1 is Apply(effects) {
      out.append(effects)
    }
  }
  out
}

///|
/// Every rule there is does this in some branch.
fn World::does(
  self : World,
  is_it : (@plan.StepPlan, @plan.EffectPlan) -> Bool,
) -> Bool {
  self.caused.iter().any(c => effects(c.step).iter().any(e => is_it(c.step, e)))
}

///|
fn World::column(
  self : World,
  entity : String,
  column : String,
) -> @plan.ColumnPlan? {
  self.by_name.get(entity).bind(e => e.column(column))
}

///|
fn World::state(
  self : World,
  entity : String,
  column : String,
) -> @plan.StatePlan? {
  if self.column(entity, column) is Some({ how: State(s), .. }) {
    Some(s)
  } else {
    None
  }
}

///|
/// The columns with states.
fn World::states_of(
  self : World,
  entity : String,
) -> Array[(String, @plan.StatePlan)] {
  self.by_name
  .get(entity)
  .map_or([], e => {
    e.columns.filter_map(c => {
      if c.how is State(s) {
        Some((c.name, s))
      } else {
        None
      }
    })
  })
}

///|
/// Where a state goes on to.
fn next_of(states : @plan.StatePlan, state : String) -> Array[String] {
  states.next.iter().find_first(x => x.0 == state).map_or([], x => x.1)
}

///|
/// This state and all it can come to from there.
fn on_from(states : @plan.StatePlan, state : String) -> Array[String] {
  let out = [state]
  for i = 0; i < out.length(); i = i + 1 {
    for s in next_of(states, out[i]) {
      if !out.contains(s) {
        out.push(s)
      }
    }
  }
  out
}

///|
fn show(x : @plan.Ast) -> String {
  @words.Teller::new().expr(x)
}

///|
fn has(x : @plan.Ast, is_it : (@plan.Ast) -> Bool) -> Bool {
  let mut found = false
  x.walk(y => found = found || is_it(y))
  found
}

///|
/// A column an expression reads: from which row it sets out, the references it walks, and the entity
/// the column is of.
priv struct Reading {
  /// None where it is the row of whoever calls.
  row : @plan.Row?
  hops : Array[@plan.Hop]
  entity : String
  column : String
}

///|
fn readings(x : @plan.Ast) -> Array[Reading] {
  let out = []
  x.look(line="", me="", a => {
    if a is Column(row, read) && read.path is Some(path) {
      out.push({
        row,
        hops: read.hops(),
        entity: path.hops.last().map_or(path.from, h => h.to),
        column: path.column,
      })
    }
  })
  out
}

///|
/// The column it is copied from, however many times over.
fn World::origin(
  self : World,
  entity : String,
  column : String,
) -> (String, String) {
  let mut at = (entity, column)
  for _ in 0..<20 {
    guard @locks.formula(self.program, at.0, at.1) is Some(Lookup(path)) else {
      break
    }
    at = (path.hops.last().map_or(path.from, h => h.to), path.column)
  }
  at
}

///|
/// Whether it can be another one later. A copy is as what it is copied from, and as the way there.
fn World::may_change(self : World, entity : String, column : String) -> Bool {
  match @locks.formula(self.program, entity, column) {
    Some(Lookup(path)) => {
      let mut at = path.from
      let mut yes = false
      for h in path.hops {
        yes = yes || self.may_change(at, h.via)
        at = h.to
      }
      yes || self.may_change(at, path.column)
    }
    _ => self.column(entity, column) is Some(c) && c.varies()
  }
}

///|
/// The columns the value comes from. What was only compared, or asked whether it is there, has not gone
/// into it.
fn flows(x : @plan.Ast, visit : (@plan.Ast, @plan.TypePlan) -> Unit) -> Unit {
  match x {
    Cell(_, path) | Mine(path) => visit(x, path.ty)
    Arg(_, ty) | Answer(_, ty) | Claim(_, ty) | Setting(_, ty) => visit(x, ty)
    IfGiven(_, y) => flows(y, visit)
    Apply(op, parts) =>
      match (op, parts) {
        (
          Less
          | AtMost
          | Equal
          | In
          | Contains
          | And
          | Or
          | Not
          | IsNone
          | Known(_)
          | UnlessErased(_)
          | Digest(_),
          _,
        ) => ()
        // What it is done with is told by the second part.
        (Inside, [_, y]) => flows(y, visit)
        (If, [_, a, b]) => {
          flows(a, visit)
          flows(b, visit)
        }
        _ => parts.each(p => flows(p, visit))
      }
    IdOf(_)
    | MineId
    | IsLive(_, _)
    | Lit(_)
    | Now
    | Held(_)
    | Beside(_)
    | EvenLate(_)
    | Received
    | Newborn(_)
    | HowMany(_) => ()
  }
}

///|
/// `column` plus or minus something that does not ask it: what is added, and whether it is taken away.
fn adds_to(column : String, x : @plan.Ast) -> (@plan.Ast, Bool)? {
  let it = (y : @plan.Ast) => {
    y is Cell(Host, { hops: [], column: c, .. }) && c == column
  }
  match x {
    Apply(Add, [a, y]) if it(a) && !has(y, it) => Some((y, false))
    Apply(Add, [y, a]) if it(a) && !has(y, it) => Some((y, false))
    Apply(Sub, [a, y]) if it(a) && !has(y, it) => Some((y, true))
    _ => None
  }
}

///|
/// The value of the column in this set of cells.
fn cell_of(cells : Array[@plan.CellPlan], column : String) -> @plan.Ast? {
  cells.iter().find_first(c => c.column == column).map(c => c.value)
}

///|
/// The states a row is born in, where these cells say it.
fn World::born_in(
  self : World,
  entity : String,
  cells : Array[@plan.CellPlan],
) -> @locks.Known {
  let out : @locks.Known = Map([])
  for c in cells {
    if c.value is Lit(Choice(_) as v) &&
      self.column(entity, c.column) is Some({ how: State(_), .. }) {
      out[c.column] = v
    }
    if c.value is Lit(Bool(_) as v) &&
      self.column(entity, c.column) is Some({ how: Fixed, .. }) {
      out[c.column] = v
    }
  }
  out
}

///|
/// Whether it can be somebody that is absent.
fn may_be_none(x : @plan.Ast) -> Bool {
  match x {
    Lit(NoValue) => true
    Cell(_, path) | Mine(path) =>
      path.ty.nullable() || path.hops.iter().any(h => h.maybe)
    Arg(_, ty) | Answer(_, ty) | Setting(_, ty) => ty.nullable()
    Claim(_, _) => true
    Apply(OrElse, [_, b]) => may_be_none(b)
    Apply(If, [_, a, b]) => may_be_none(a) || may_be_none(b)
    Apply(Inside, [_, b]) => may_be_none(b)
    _ => false
  }
}

///|
/// The names of the rules, each once, in this order.
fn listed(all : Array[String]) -> String {
  let out = []
  for x in all {
    if !out.contains(x) {
      out.push(x)
    }
  }
  out.join(", ")
}
