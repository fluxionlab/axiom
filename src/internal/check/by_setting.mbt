///|
/// A setting may be another the next time the application is opened. What was computed by it and is kept
/// stays as it was, and so do the rows a check was asked of.
let by_setting : Rule = {
  id: "C72.kept_by_a_setting",
  code: "C72",
  run: w => {
    let out = []
    let see = (at : String, x : @plan.Ast, what : String, instead : String) => {
      let names = []
      x.walk(part => if part is Setting(name, _) { names.push(name) })
      if names is [_, ..] {
        out.push(
          (
            at,
            "\{what} goes by the setting \{listed(names)}, which may be another the next time the application is opened, and what is stored already would stay as it is: \{instead}",
          ),
        )
      }
    }
    for d in w.program.derived {
      let at = "\{d.entity}.\{d.column}"
      let asked = [d.where_]
      match d.formula {
        Sum(value) => asked.push(value)
        Latest(value~, by~) | Earliest(value~, by~) => asked.append([value, by])
        Count | Lookup(_) => ()
      }
      see(
        at,
        Apply(And, asked),
        "it is computed, and",
        "keep the value in a column of the row, or ask for it in the rule or the decision that uses the total",
      )
    }
    for l in w.program.limits {
      for c in l.checks {
        see(
          l.entity,
          c.cond,
          "a check of its rows",
          "ask for it in the checks of the interaction, or in the rule that writes the row",
        )
      }
    }
    out
  },
}
