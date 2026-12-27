///|
/// What is asked of the plan again and again, looked up once.
priv struct Index {
  steps : Map[String, @plan.StepPlan]
  /// Which of them it is, in the order in which they are written down.
  nth : Map[String, Int32]
  /// The columns of an entity that are computed from rows that may have been there before: they are found by a key.
  gathers : Map[String, Array[(Int32, @plan.DerivedPlan)]]
  /// The names that more than one of them has.
  shared : Map[String, Unit]
  facts : Facts
  /// What is computed from the rows of each entity, and its place.
  taken : Map[String, Array[(Int32, @plan.DerivedPlan)]]
  /// The entities that have checks or timers, and those above whose rows there are any of these.
  checked_below : Map[String, Unit]
  /// Of the rows above it, what the checks of a row of this entity go by, and the same of what a timer waits for.
  checks_above : Map[String, Array[@locks.Above]]
  waits_above : Map[String, Array[@locks.Above]]
  /// Those of them that are taken from a line in which a row stands by its own cells, and their places.
  lines : Map[String, Array[(Int32, @plan.DerivedPlan)]]
  /// Of each entity the columns by which rows are looked for: the references, those that stand in a key, and those
  /// by which others count them.
  found_by : Map[String, Array[String]]
  /// The entities of which a rule can remove a row, or a row can go by itself.
  can_go : Map[String, Unit]
  /// Those with a key that replays of which a rule makes rows that go by when that was received.
  by_received : Array[String]
  shut : Array[Shut]
  /// The references that are written once, and never again: of which entity, and which column.
  once : Map[(String, String), Unit]
  /// What stays as it is until the turn of a rule comes, once it has been asked of this root.
  firm : Map[@plan.RootKey, Map[(Int32, String), Firm]]
  /// The same once all is done that comes before a rule, by its layer and its name.
  firm_since : Map[(@plan.RootKey, Int32, String), Map[(Int32, String), Firm]]
}

///|
fn Index::new(program : @plan.Program) -> Index {
  let steps = Map([])
  let nth = Map([])
  let shared = Map([])
  for i, step in steps_of(program) {
    if steps.contains(step.name) {
      shared[step.name] = ()
    }
    steps[step.name] = step
    nth[step.name] = i
  }
  let taken : Map[String, Array[(Int32, @plan.DerivedPlan)]] = Map([])
  let lines : Map[String, Array[(Int32, @plan.DerivedPlan)]] = Map([])
  let gathers : Map[String, Array[(Int32, @plan.DerivedPlan)]] = Map([])
  for place, d in program.derived {
    taken.get_or_init(d.source, () => []).push((place, d))
    if @land.line_in_sql(d) is Some(_) {
      lines.get_or_init(d.source, () => []).push((place, d))
    }
    if d.by is Alike(_) {
      gathers.get_or_init(d.entity, () => []).push((place, d))
    }
  }
  let facts = Facts::new(program)
  let found_by : Map[String, Array[String]] = Map([])
  for entity in program.entities {
    let keyed = match program.limits_of(entity.name) {
      Some(limits) =>
        limits.keys.iter().flat_map(k => k.columns.iter()).collect()
      None => []
    }
    for d in facts.sources.get(entity.name).unwrap_or([]) {
      keyed.append(d.by.columns())
    }
    found_by[entity.name] = entity.columns
      .iter()
      .filter(c => c.ty.points_to() is Some(_) || keyed.contains(c.name))
      .map(c => c.name)
      .collect()
  }
  let checked_below = Map([])
  let above = program.limits
    .filter(limits => limits.checks is [_, ..])
    .map(limits => limits.entity)
  above.append(program.timers.map(t => t.entity))
  while above.pop() is Some(name) {
    guard !checked_below.contains(name) && program.entity(name) is Some(entity) else {
      continue
    }
    checked_below[name] = ()
    for column in entity.columns {
      if column.ty.points_to() is Some(to) {
        above.push(to)
      }
    }
  }
  let checks_above : Map[String, Array[@locks.Above]] = Map([])
  for limits in program.limits {
    checks_above[limits.entity] = limits.checks
      .iter()
      .flat_map(c => @locks.above(program, limits.entity, c.cond).iter())
      .collect()
  }
  let waits_above : Map[String, Array[@locks.Above]] = Map([])
  for t in program.timers {
    waits_above[t.name] = @locks.above(program, t.entity, t.while_)
  }
  let can_go = Map([])
  let goes = (entity : String) => {
    let left = [entity]
    while left.pop() is Some(entity) {
      guard !can_go.contains(entity) else { continue }
      can_go[entity] = ()
      for limits in program.limits {
        for column, on in limits.on_remove {
          if on is RemoveToo &&
            program.entity(limits.entity) is Some(e) &&
            e.column(column) is Some(c) &&
            c.ty.points_to() == Some(entity) {
            left.push(e.name)
          }
        }
      }
    }
  }
  for _, step in steps {
    for branch in step.branches() {
      if branch.1 is Apply(effects) && effects.iter().any(e => e is Remove) {
        goes(step.entity)
      }
    }
  }
  for entity, _ in facts.projects {
    can_go[entity] = ()
  }
  {
    steps,
    nth,
    gathers,
    shared,
    facts,
    taken,
    checked_below,
    checks_above,
    waits_above,
    lines,
    found_by,
    can_go,
    by_received: program.replays_by_received(),
    shut: shut_doors(steps),
    once: written_once(program),
    firm: Map([]),
    firm_since: Map([]),
  }
}

///|
/// See `Field::written_once`.
fn written_once(program : @plan.Program) -> Map[(String, String), Unit] {
  let out = Map([])
  for e in program.entities {
    for c in e.columns {
      for o in c.owners {
        guard o.once else { continue }
        let at = o.path.hops.iter().fold(init=e.name, (_, hop) => hop.to)
        out[(at, o.path.column)] = ()
      }
    }
  }
  out
}

///|
/// The node on whose rows this line hangs, be it by way of other lines. None where it hangs on what
/// the decision asks for, or on what `whose` finds.
fn @plan.RootPlan::node_of(self : @plan.RootPlan, line : Int32) -> Int32? {
  @plan.node_of(self.rows, line)
}
