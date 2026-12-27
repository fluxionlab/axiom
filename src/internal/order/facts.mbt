// What the declarations say, whatever the rows are.

///|
/// All that is asked of the declarations. It is laid out once for an application, by what it is asked for, and
/// never changes: a rule is held against others by asking for one column after another.
pub struct Facts {
  program : @plan.Program
  priv entities : Map[String, @plan.EntityPlan]
  priv limits : Map[String, @plan.LimitsPlan]
  priv columns : Map[(String, String), @plan.ColumnPlan]
  /// The columns that cannot become anything else while the row is there.
  priv steady : Map[(String, String), Unit]
  /// By the entity that is pointed at: every column that points at its rows, and whether its row goes with the one
  /// it points at. Those of an entity nobody writes are left out: see `Program::pointing_at`.
  priv pointing : Map[String, Array[(String, String, Bool)]]
  /// Which columns are computed.
  derived : Map[(String, String), @plan.DerivedPlan]
  /// And from which entity each one is. One that only looks at another row is not among these.
  sources : Map[String, Array[@plan.DerivedPlan]]
  /// The columns that tell of which group a row is, by what stands in them.
  groups : Map[(String, String), Unit]
  /// The entities whose rows are there as long as others are, by how many there are of these.
  projects : Map[String, @plan.DerivedPlan]
}

///|
pub fn Facts::new(program : @plan.Program) -> Facts {
  let limits = Map([])
  for one in program.limits {
    limits[one.entity] = one
  }
  let entities = Map([])
  let columns = Map([])
  let steady = Map([])
  let pointing : Map[String, Array[(String, String, Bool)]] = Map([])
  let projects = Map([])
  for entity in program.entities {
    entities[entity.name] = entity
    if entity.projects is Some(d) {
      projects[entity.name] = d
    }
    let of : @plan.LimitsPlan? = limits.get(entity.name)
    for column in entity.columns {
      let at = (entity.name, column.name)
      columns[at] = column
      // What is personal can be erased, but by no rule: here it counts as what it is declared.
      if column.how is (Fixed | Link | Caller(_)) ||
        (of is Some(l) && l.sequences.iter().any(s => s.0 == column.name)) {
        steady[at] = ()
      }
      if column.ty.points_to() is Some(to) && entity.projects is None {
        let too = of is Some(l) &&
          l.on_remove.get(column.name) is Some(RemoveToo)
        pointing.get_or_init(to, () => []).push((at.0, at.1, too))
      }
    }
  }
  let derived = Map([])
  let groups = Map([])
  let sources : Map[String, Array[@plan.DerivedPlan]] = Map([])
  for d in program.derived {
    derived[(d.entity, d.column)] = d
    if d.by is Alike(pairs) {
      for pair in pairs {
        groups[(d.source, pair.0)] = ()
      }
    }
    if !(d.formula is Lookup(_)) {
      sources.get_or_init(d.source, () => []).push(d)
    }
  }
  {
    program,
    entities,
    limits,
    columns,
    steady,
    pointing,
    derived,
    sources,
    groups,
    projects,
  }
}

///|
pub fn Facts::entity(self : Facts, name : String) -> @plan.EntityPlan? {
  self.entities.get(name)
}

///|
pub fn Facts::limits_of(self : Facts, entity : String) -> @plan.LimitsPlan? {
  self.limits.get(entity)
}

///|
pub fn Facts::column(
  self : Facts,
  entity : String,
  column : String,
) -> @plan.ColumnPlan? {
  self.columns.get((entity, column))
}

///|
/// Whether it cannot become anything else while the row is there.
pub fn Facts::steady(self : Facts, entity : String, column : String) -> Bool {
  self.steady.contains((entity, column))
}

///|
/// Whether what stands in this column may be gone by to say that two do not meet, as long as nobody before has
/// written it: it never changes, or it is a state. A reference that may be changed is not, though nobody
/// changes it in this dispatch: it tells which row it leads to, and no more. So does what tells a
/// group. See `Guess::lasts`.
pub fn Facts::may_rule_out(
  self : Facts,
  entity : String,
  column : String,
) -> Bool {
  self.steady(entity, column) ||
  self.column(entity, column) is Some({ how: State(_), .. })
}

///|
/// The same for every turn of the dispatch, whatever the others do. What a payload says is; of a row it
/// names, only what never changes. `of`: it is the same for all who are about one row of this entity, so
/// that what never changes of that row, its id too, counts as well. `payload`: what has caused the rule is a
/// payload.
///
/// Every kind is written here: a new one has to be thought of, and what is not known to stay is not said to.
pub fn Facts::always(
  self : Facts,
  value : @plan.Ast,
  payload~ : Bool,
  of? : String,
) -> Bool {
  match value {
    // The payload itself says which row the first of them is.
    Cell(Event, path) =>
      payload &&
      (match path.hops {
        [] => true
        [first, .. rest] =>
          !first.now && self.stays_there(rest, first.to, path.column)
      })
    Cell(Host, path) =>
      of is Some(entity) && self.stays_there(path.hops, entity, path.column)
    IdOf(Host) => of is Some(_)
    // One for the whole dispatch.
    MineId
    | Claim(_, _)
    | Lit(_)
    | Now
    | EvenLate(_)
    | Received
    | Setting(_, _)
    | Answer(_, _) => true
    // What is worked out of these alone.
    Apply(_, parts) => parts.iter().all(x => self.always(x, payload~, of?))
    Cell(_, _)
    | IdOf(_)
    | Mine(_)
    | IsLive(_, _)
    | Held(_)
    | Newborn(_)
    | HowMany(_)
    | Arg(_, _)
    | IfGiven(_, _)
    | Beside(_) => false
  }
}

///|
/// Whether this column at the end of the way never changes, nor where the way leads.
fn Facts::stays_there(
  self : Facts,
  hops : ArrayView[@plan.Hop],
  entity : String,
  column : String,
) -> Bool {
  let mut entity = entity
  for hop in hops {
    guard !hop.now && self.steady(entity, hop.via) else { return false }
    entity = hop.to
  }
  self.steady(entity, column)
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
/// for all that see a row which this dispatch has made. Every kind is written here; those that a rule cannot
/// say count as going by the cause.
pub fn by_event(value : @plan.Ast) -> Bool {
  let of_event = (row : @plan.Row) => {
    match row {
      Event | Was | Beside(_) => true
      Host | Line | After => false
    }
  }
  match value {
    Cell(row, _) | IdOf(row) | Newborn(row) => of_event(row)
    Held(h) => of_event(h.on) || by_event(h.body)
    // The other side answers once, and it is what has caused this.
    Answer(_, _) | Arg(_, _) | IfGiven(_, _) | Beside(_) => true
    Apply(_, _) | IsLive(_, _) | HowMany(_) =>
      value.parts().iter().any(x => by_event(x))
    Mine(_)
    | MineId
    | Claim(_, _)
    | Lit(_)
    | Now
    | EvenLate(_)
    | Received
    | Setting(_, _) => false
  }
}

///|
/// Whether it is told by the rows as the layer has found them, and by what is one for the whole dispatch.
/// `after`: which columns are the same after the change as before it. Every kind is written here.
pub fn is_plain(value : @plan.Ast, after : (@plan.Path) -> Bool) -> Bool {
  match value {
    Cell(After, path) => after(path)
    Cell(Host | Line | Event | Was, _)
    | IdOf(Host | Line | Event | Was)
    | Mine(_)
    | MineId
    | Claim(_, _)
    | Lit(_)
    | Now
    | EvenLate(_)
    | Received
    | Setting(_, _)
    | Answer(_, _) => true
    // Whether somebody counts is told by rows too; see `Guess::stays_as_told`.
    IsLive(_, id) => is_plain(id, after)
    Apply(_, parts) => parts.iter().all(x => is_plain(x, after))
    Cell(Beside(_), _)
    | IdOf(After | Beside(_))
    | Held(_)
    | Newborn(_)
    | HowMany(_)
    | Arg(_, _)
    | IfGiven(_, _)
    | Beside(_) => false
  }
}

///|
/// Whether the value is one of the very row that is asked about: then the condition holds two of its columns against
/// each other, and tells of neither what it is.
fn of_the_row(value : @plan.Ast) -> Bool {
  let mut found = false
  value.walk(x => {
    if x is (Cell(Host | Line | After, _) | IdOf(Host | Line | After)) {
      found = true
    }
  })
  found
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
  guard self.column(entity, column) is Some(c) else { return None }
  match value {
    Null => Some(NoValue)
    Int(n) if c.ty.bare() is Int => Some(Int(n))
    Bool(b) => Some(Bool(b))
    Text(s) if c.how is State(_) || c.ty.bare() is OneOf(_) => Some(Choice(s))
    _ => None
  }
}

///|
/// Whether a rule itself may go by what stands there: a number, a yes or no, a choice, and that there is none.
fn Facts::is_gone_by(
  self : Facts,
  entity : String,
  column : String,
  value : @plan.Value,
) -> Bool {
  value is Null ||
  (
    self.column(entity, column) is Some(c) &&
    (c.how is State(_) || c.ty.bare() is (Int | Bool | OneOf(_)))
  )
}

///|
/// The columns that are the end of this one, and are written with it.
fn Facts::tails_of(
  self : Facts,
  entity : String,
  column : String,
) -> Array[String] {
  guard self.entity(entity) is Some(plan) else { return [] }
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
  self.pointing.get(entity).unwrap_or([])
}

///|
/// The columns that point at a row of this entity and take their own row along when it goes.
pub fn Facts::removed_too(
  self : Facts,
  entity : String,
) -> Array[(String, String)] {
  self.pointing_at(entity).filter(x => x.2).map(x => (x.0, x.1))
}
