// What the declarations say, whatever the rows are.

///|
pub struct Facts {
  program : @plan.Program
  /// Which columns are computed.
  derived : Map[(String, String), @plan.DerivedPlan]
  /// And from which entity each one is. One that only looks at another row is not among these.
  sources : Map[String, Array[@plan.DerivedPlan]]
}

///|
pub fn Facts::new(program : @plan.Program) -> Facts {
  let derived = Map([])
  let sources : Map[String, Array[@plan.DerivedPlan]] = Map([])
  for d in program.derived {
    derived[(d.entity, d.column)] = d
    if !(d.formula is Lookup(_)) {
      sources.get_or_init(d.source, () => []).push(d)
    }
  }
  { program, derived, sources, }
}

///|
/// Whether it cannot become anything else while the row is there. What is personal can be erased,
/// but by no rule: here it counts as what it is declared.
pub fn Facts::steady(self : Facts, entity : String, column : String) -> Bool {
  guard self.program.entity(entity) is Some(of) &&
    of.column(column) is Some(plan) else {
    return false
  }
  plan.how is (Fixed | Link | Caller(_)) ||
  (
    self.program.limits_of(entity) is Some(limits) &&
    limits.sequences.iter().any(s => s.0 == column)
  )
}

///|
/// Whether what stands in this column may be gone by to say that two do not meet, as long as nobody before has
/// written it: it never changes, or it is a state. A reference that may be changed is not, though nobody
/// changes it in this dispatch: it tells which row it leads to, and no more. See `Guess::lasts`.
pub fn Facts::may_rule_out(
  self : Facts,
  entity : String,
  column : String,
) -> Bool {
  self.steady(entity, column) ||
  (
    self.program.entity(entity) is Some(of) &&
    of.column(column) is Some({ how: State(_), .. })
  )
}

///|
/// The same for every turn of the dispatch, whatever the others do. What a payload says is; of a row it
/// names, only what never changes. `of`: it is the same for all who are about one row of this entity, so
/// that what never changes of that row, its id too, counts as well. `payload`: what has caused the rule is a
/// payload.
pub fn Facts::always(
  self : Facts,
  value : @plan.Ast,
  payload~ : Bool,
  of? : String,
) -> Bool {
  let steady = (hops : Array[@plan.Hop], entity : String, column : String) => {
    let mut entity = entity
    let mut yes = true
    for hop in hops {
      yes = yes && !hop.now && self.steady(entity, hop.via)
      entity = hop.to
    }
    yes && self.steady(entity, column)
  }
  let mut yes = true
  value.walk(x => {
    match x {
      Cell(Event, path) if payload =>
        // The payload itself says which row the first of them is.
        if path.hops is [first, .. rest] {
          yes = yes &&
            !first.now &&
            steady(rest.to_owned(), first.to, path.column)
        }
      IdOf(Host) if of is Some(_) => ()
      Cell(Host, path) if of is Some(entity) =>
        yes = yes && steady(path.hops, entity, path.column)
      Cell(_, _)
      | IdOf(_)
      | Mine(_)
      | IsLive(_, _)
      | Held(_)
      | Beside(_)
      | HowMany(_)
      | Newborn(_) => yes = false
      _ => ()
    }
  })
  yes
}

///|
/// `n + x` or `n - x` written into `n` itself, where `x` does not go by `n`: that `x`.
pub fn adds_to(column : String, value : @plan.Ast) -> @plan.Ast? {
  let is_it = (x : @plan.Ast) => {
    x is Cell(Host | After, path) && path.hops is [] && path.column == column
  }
  let free = (x : @plan.Ast) => !goes_by(x, column)
  match value {
    Apply(Add, [a, x]) if is_it(a) && a is Cell(Host, _) && free(x) => Some(x)
    Apply(Add, [x, a]) if is_it(a) && a is Cell(Host, _) && free(x) => Some(x)
    Apply(Sub, [a, x]) if is_it(a) && a is Cell(Host, _) && free(x) => Some(x)
    _ => None
  }
}

///|
/// Whether what caused the rule has a say in it. Whether the row it is about is new has none: that is so
/// for all that see a row which this dispatch has made.
pub fn by_event(value : @plan.Ast) -> Bool {
  let mut out = false
  value.walk(x => {
    if x
      is (Cell(Event | Was, _)
      | IdOf(Event | Was)
      | Held({ on: Event | Was, .. })
      | Newborn(Event | Was)
      | Answer(_, _)) {
      out = true
    }
  })
  out
}

///|
/// Whether what is written into this column is worked out from what stood there.
pub fn goes_by(value : @plan.Ast, column : String) -> Bool {
  value.goes_by_own(Host, column) || value.goes_by_own(After, column)
}

///|
/// Whether what has caused the rule has a say in what it does, whichever row it finds.
pub fn goes_by_event(step : @plan.StepPlan) -> Bool {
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

///|
/// Whether it asks for this column of the line, or goes on from there.
pub fn asks_line(ast : @plan.Ast, column : String) -> Bool {
  ast.goes_by_own(Line, column)
}

///|
fn Facts::lit_of(
  self : Facts,
  entity : String,
  column : String,
  value : @plan.Value,
) -> @plan.Lit? {
  guard self.program.entity(entity) is Some(plan) &&
    plan.column(column) is Some(c) else {
    return None
  }
  match value {
    Null => Some(NoValue)
    Int(n) if c.ty.bare() is Int => Some(Int(n))
    Bool(b) => Some(Bool(b))
    Text(s) if c.how is State(_) || c.ty.bare() is OneOf(_) => Some(Choice(s))
    _ => None
  }
}

///|
/// The columns that are the end of this one, and are written with it.
fn Facts::tails_of(
  self : Facts,
  entity : String,
  column : String,
) -> Array[String] {
  guard self.program.entity(entity) is Some(plan) else { return [] }
  plan.columns
  .filter(c => c.how is Tail(of, _) && of == column)
  .map(c => c.name)
}

///|
/// The columns an arm writes.
fn Facts::written_by(
  self : Facts,
  entity : String,
  arm : Array[@plan.EffectPlan],
) -> Array[String] {
  let out = []
  let add = (column : String) => {
    out.push(column)
    out.append(self.tails_of(entity, column))
  }
  for effect in arm {
    match effect {
      Set(cell) | SetIfGiven(cell) => add(cell.column)
      Moves(column~, ..) => add(column)
      Rewrite(columns) => columns.each(add)
      Born(entity=_, _) | Remove => ()
    }
  }
  out
}

///|
/// Every column that points at rows of this entity, and whether its row goes with the one it points
/// at.
pub fn Facts::pointing_at(
  self : Facts,
  entity : String,
) -> Array[(String, String, Bool)] {
  let out = []
  for e in self.program.entities {
    for c in e.columns {
      if c.ty.points_to() == Some(entity) {
        let too = self.program.limits_of(e.name) is Some(limits) &&
          limits.on_remove.get(c.name) is Some(RemoveToo)
        out.push((e.name, c.name, too))
      }
    }
  }
  out
}

///|
/// The columns that point at a row of this entity and take their own row along when it goes.
pub fn Facts::removed_too(
  self : Facts,
  entity : String,
) -> Array[(String, String)] {
  self.pointing_at(entity).filter(x => x.2).map(x => (x.0, x.1))
}
