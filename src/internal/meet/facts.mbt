// What is declared, laid out to be looked up: the judge asks for a column more often than for anything else.

///|
/// All that is asked of the declarations. It is laid out once for an application and never changes: every world
/// has the same.
priv struct Facts {
  /// What everybody asks.
  plain : @order.Facts
  /// What only somebody asks who has to give names.
  laid : Map[(String, String), Laid]
  /// The same, those of one entity together.
  laid_of : Map[String, Array[Laid]]
  /// The references by which one may come from a row to another of its own entity.
  round : Map[(String, String), Unit]
}

///|
/// What is asked of a column whenever it gets a name.
priv struct Laid {
  column : String
  /// It cannot become anything else while the row is there.
  steady : Bool
  /// It is stored, so that a layer finds it with the row.
  kept : Bool
  /// There is always something in it.
  some : Bool
  /// What it can be, where that can be told one by one.
  domain : Array[String]?
  points : Bool
}

///|
fn Laid::of(column : @plan.ColumnPlan, steady : Bool) -> Laid {
  let named = (all : Array[String]) => Some(all.map(x => "=\{x}"))
  {
    column: column.name,
    steady,
    kept: !(column.how is (Derived | Tail(_, _))),
    some: column.how is State(_) || !(column.ty is Opt(_)),
    domain: match (column.how, column.ty.bare()) {
      (State(s), _) => named(s.all)
      (_, OneOf(all)) => named(all)
      (_, Bool) => Some(["=true", "=false"])
      _ => None
    },
    points: column.ty.points_to() is Some(_),
  }
}

///|
fn Facts::of(program : @plan.Program) -> Facts {
  let plain = @order.Facts::new(program)
  let laid = Map([])
  let laid_of = Map([])
  for entity in program.entities {
    let all = []
    for column in entity.columns {
      let one = Laid::of(column, plain.steady(entity.name, column.name))
      laid[(entity.name, column.name)] = one
      all.push(one)
    }
    laid_of[entity.name] = all
  }
  { plain, laid, laid_of, round: round(program), }
}

///|
fn Facts::entity(self : Facts, name : String) -> @plan.EntityPlan? {
  self.plain.entity(name)
}

///|
fn Facts::limits_of(self : Facts, entity : String) -> @plan.LimitsPlan? {
  self.plain.limits_of(entity)
}

///|
fn Facts::steady(self : Facts, entity : String, column : String) -> Bool {
  self.plain.steady(entity, column)
}

///|
fn Facts::ask(self : Facts, name : String) -> @plan.AskPlan? {
  self.plain.program.ask(name)
}
