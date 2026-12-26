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
