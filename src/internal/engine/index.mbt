///|
/// What is asked of the plan again and again, looked up once.
priv struct Index {
  steps : Map[String, @plan.StepPlan]
  /// Which of them it is, in the order in which they are written down.
  nth : Map[String, Int32]
  /// Which columns are computed, and from which entity each one is.
  derived : Map[(String, String), @plan.DerivedPlan]
  sources : Map[String, Array[@plan.DerivedPlan]]
  /// The entities of which a rule can remove a row.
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
  let derived = Map([])
  let sources : Map[String, Array[@plan.DerivedPlan]] = Map([])
  for d in program.derived {
    derived[(d.entity, d.column)] = d
    if !(d.formula is Lookup(_)) {
      sources.get_or_init(d.source, () => []).push(d)
    }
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
    for then in thens_of(step) {
      if then is Apply(effects) && effects.iter().any(e => e is Remove) {
        goes(step.entity)
      }
    }
  }
  {
    steps,
    nth,
    derived,
    sources,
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
  match self.rows[line].reach {
    Layer(_) | Item(_) | Cause | Received => Some(0)
    Told(node~, _)
    | Keyed(node~, key=_, _)
    | Row(node~)
    | Hosts(node~, rule=_) => Some(node)
    Along(line~, _) | Within(line~, _) => self.node_of(line)
    Read(_) | ReadAnchor(_) | Tied(_) => None
  }
}

///|
/// Everything a rule can do, whatever it finds.
fn thens_of(step : @plan.StepPlan) -> Array[@plan.ThenPlan] {
  let out = step.arms.map(a => a.then)
  match step.host {
    At(ByKey(key=_, _, missing~)) => out.push(missing)
    At(ById(_, missing=Some(then))) => out.push(then)
    At(ByMaybe(_, none~, missing~)) => {
      out.push(none)
      if missing is Some(then) {
        out.push(then)
      }
    }
    _ => ()
  }
  out
}
