///|
/// What is asked of the plan again and again, looked up once.
priv struct Index {
  steps : Map[String, @plan.StepPlan]
  /// Which of them it is, in the order in which they are written down.
  nth : Map[String, Int32]
  /// The columns of an entity that are computed from rows that may have been there before: they are found by a key.
  gathers : Map[String, Array[(Int32, @plan.DerivedPlan)]]
  /// Of those that are said to stand somewhere: the first that it can be compared with where both stand in one place.
  /// That is seen from how they are written, and nothing tells of others who is first, whatever the rows have.
  strands : Map[String, Int32]
  facts : @order.Facts
  /// Those of them that are taken from a line in which a row stands by its own cells, and their places.
  lines : Map[String, Array[(Int32, @plan.DerivedPlan)]]
  /// Of each entity the columns by which rows are looked for: the references, those that stand in a key, and those
  /// by which others count them.
  found_by : Map[String, Array[String]]
  /// The entities of which a rule can remove a row, or a row can go by itself.
  can_go : Map[String, Unit]
  shut : Array[Shut]
  /// The references that are written once, and never again: of which entity, and which column.
  once : Map[(String, String), Unit]
  /// What stays as it is until the turn of a rule comes, once it has been asked of this root.
  firm : Map[@plan.RootKey, Map[(Int32, String), Firm]]
}

///|
fn Index::new(program : @plan.Program) -> Index {
  let steps = Map([])
  let nth = Map([])
  for i, step in steps_of(program) {
    steps[step.name] = step
    nth[step.name] = i
  }
  let strands : Map[String, Int32] = Map([])
  let placed : Array[(@plan.LinePlan, Int32)] = []
  for name, step in steps {
    guard step.line is Some(line) else { continue }
    strands[name] = match
      placed.iter().find_first(one => @order.level(one.0, line) is None) {
      Some(one) => one.1
      None => {
        placed.push((line, nth[name]))
        nth[name]
      }
    }
  }
  let lines : Map[String, Array[(Int32, @plan.DerivedPlan)]] = Map([])
  let gathers : Map[String, Array[(Int32, @plan.DerivedPlan)]] = Map([])
  for place, d in program.derived {
    if @land.line_in_sql(d) is Some(_) {
      lines.get_or_init(d.source, () => []).push((place, d))
    }
    if d.by is Alike(_) {
      gathers.get_or_init(d.entity, () => []).push((place, d))
    }
  }
  let facts = @order.Facts::new(program)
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
    strands,
    facts,
    lines,
    found_by,
    can_go,
    shut: shut_doors(steps),
    once: written_once(program),
    firm: Map([]),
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
