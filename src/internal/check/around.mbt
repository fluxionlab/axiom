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
