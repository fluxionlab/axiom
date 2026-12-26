// What several checks ask of the declarations. Whatever goes through rules, their effects or what an
// expression reads goes through here, so that a new place to write something in is seen by all.

///|
/// What is told of every rule.
fn each_rule(
  told : (World, @plan.CausedPlan) -> Array[String],
) -> (World) -> Array[(String, String)] {
  w => w.caused.map(c => told(w, c).map(what => (c.step.name, what))).flatten()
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
/// A column an expression reads: the references it walks, and the entity the column is of.
priv struct Reading {
  hops : Array[@plan.Hop]
  entity : String
  column : String
}

///|
fn readings(x : @plan.Ast) -> Array[Reading] {
  let out = []
  x.look(line="", me="", a => {
    if a is Column(_, read) && read.path is Some(path) {
      out.push({
        hops: read.hops(),
        entity: path.hops.last().map_or(path.from, h => h.to),
        column: path.column,
      })
    }
  })
  out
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
