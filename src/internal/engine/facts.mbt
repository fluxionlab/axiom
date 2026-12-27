// What the declarations say, whatever the rows are.

///|
/// It is laid out once for an application, by what it is asked for, and never changes.
priv struct Facts {
  /// The columns that cannot become anything else while the row is there.
  steady : Map[(String, String), Unit]
  /// By the entity that is pointed at: every column that points at its rows, and whether its row goes with the one
  /// it points at. Those of an entity nobody writes are left out: see `Program::pointing_at`.
  pointing : Map[String, Array[(String, String, Bool)]]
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
fn Facts::new(program : @plan.Program) -> Facts {
  let steady = Map([])
  let pointing : Map[String, Array[(String, String, Bool)]] = Map([])
  let projects = Map([])
  for entity in program.entities {
    if entity.projects is Some(d) {
      projects[entity.name] = d
    }
    let of = program.limits_of(entity.name)
    for column in entity.columns {
      let at = (entity.name, column.name)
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
  { steady, pointing, derived, sources, groups, projects, }
}

///|
/// Whether it cannot become anything else while the row is there.
fn Facts::steady(self : Facts, entity : String, column : String) -> Bool {
  self.steady.contains((entity, column))
}

///|
/// Every column that points at rows of this entity, and whether its row goes with the one it points
/// at.
fn Facts::pointing_at(
  self : Facts,
  entity : String,
) -> Array[(String, String, Bool)] {
  self.pointing.get(entity).unwrap_or([])
}

///|
/// The columns that point at a row of this entity and take their own row along when it goes.
fn Facts::removed_too(self : Facts, entity : String) -> Array[(String, String)] {
  self.pointing_at(entity).filter(x => x.2).map(x => (x.0, x.1))
}

///|
/// The same for every turn of the dispatch, whatever the others do. What a payload says is; of a row it
/// names, only what never changes. `of`: it is the same for all who are about one row of this entity, so
/// that what never changes of that row, its id too, counts as well. `payload`: what has caused the rule is a
/// payload.
///
/// Every kind is written here: a new one has to be thought of, and what is not known to stay is not said to.
fn Facts::always(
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
fn adds_to(column : String, value : @plan.Ast) -> @plan.Ast? {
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
/// Whether what is written into this column is worked out from what stood there.
fn goes_by(value : @plan.Ast, column : String) -> Bool {
  value.goes_by_own(Host, column) || value.goes_by_own(After, column)
}

///|
/// Whether it asks for this column of the line, or goes on from there.
fn asks_line(ast : @plan.Ast, column : String) -> Bool {
  ast.goes_by_own(Line, column)
}

///|
/// Whether both are one transition: out of the same states into the same one, and the same is written
/// along with it and born of it. The values may be others, as those of a parameter are.
fn same_way(a : Array[@plan.EffectPlan], b : Array[@plan.EffectPlan]) -> Bool {
  guard a.length() == b.length() else { return false }
  for i, x in a {
    let same = match (x, b[i]) {
      (
        Moves(column=c, from=f, to=t, or_refuse=_),
        Moves(column=d, from=g, to=u, or_refuse=_),
      ) =>
        c == d &&
        t == u &&
        f.length() == g.length() &&
        f.iter().all(s => g.contains(s))
      (Set(x) | SetIfGiven(x), Set(y) | SetIfGiven(y)) => x.column == y.column
      (Born(entity=x, cells), Born(entity=y, others)) =>
        x == y &&
        cells.length() == others.length() &&
        cells.iter().all(c => others.iter().any(o => o.column == c.column))
      (Remove, Remove) => true
      _ => false
    }
    guard same else { return false }
  }
  true
}
