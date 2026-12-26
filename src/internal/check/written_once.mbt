///|
/// A reference said to be written once lets one more person see what is another's. Written a second time it
/// lets a second one, and nobody is told: so whatever writes it has to ask first that it is still empty.
let written_once : Rule = {
  id: "C18.written_twice",
  code: "C18",
  run: each_rule((w, c) => {
    let out = []
    for name in w.written_once(c.step.entity) {
      for branch in c.step.branches() {
        // Where a row is made, nothing was written before.
        guard branch is (Arm(nth), Apply(effects)) &&
          effects.iter().any(e => e.writes(name)) else {
          continue
        }
        if c.step.arms[nth].if_ is When(cond) &&
          cond.asks_that_empty(Host, name) {
          continue
        }
        if c.step.host is Each(e) && e.where_.asks_that_empty(Line, name) {
          continue
        }
        out.push(
          "writes \{c.step.entity}.\{name}, which is said to be written once (written_once), and does not ask that it is still empty: whoever it named before has seen what is shared with him, and now another would. Put the change under when(..), and ask there that \{name} is_none(), joined by & to whatever else is asked",
        )
      }
    }
    out
  }),
}

///|
/// The columns of this entity that are said to be written once, wherever that is said.
fn World::written_once(self : World, entity : String) -> Array[String] {
  let out = []
  for e in self.entities {
    for c in e.columns {
      for o in c.owners {
        guard o.once else { continue }
        for s in self.steps(e, o) {
          if s.last && s.of == entity && !out.contains(s.name) {
            out.push(s.name)
          }
        }
      }
    }
  }
  out
}

///|
/// Whether it writes this column of the row the rule is about, be it with nothing.
fn @plan.EffectPlan::writes(self : @plan.EffectPlan, column : String) -> Bool {
  match self {
    Set(c) | SetIfGiven(c) => c.column == column
    Rewrite(columns) => columns.contains(column)
    Moves(column=moved, ..) => moved == column
    Remove | Born(entity=_, _) => false
  }
}

///|
/// Whether it can only hold where this column of the row is empty. What is asked in one branch of an "or"
/// only does not count.
fn @plan.Ast::asks_that_empty(
  self : @plan.Ast,
  row : @plan.Row,
  column : String,
) -> Bool {
  match self {
    Apply(And, parts) => parts.iter().any(p => p.asks_that_empty(row, column))
    Apply(IsNone, [Cell(of, { hops: [], column: asked, .. })]) =>
      of == row && asked == column
    // What has a name is said of its own row. About this one itself, and not one it refers to.
    Held({ on, at: [], body, .. }) =>
      on == row && body.asks_that_empty(Host, column)
    _ => false
  }
}
