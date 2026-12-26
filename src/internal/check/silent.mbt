// What would be opened, and then be done otherwise than it reads, with nobody told of it.

///|
let silent : Array[Rule] = [
  {
    id: "C20.not_rewritten",
    code: "C20",
    run: w => {
      let out = []
      for i in w.interactions {
        for r in i.rewrites {
          for name in r.columns {
            guard w.column(r.entity, name) is Some(c) else { continue }
            let why = match c.how {
              Mutable | Kept(_) => continue
              State(_) =>
                "a state only goes from one to the next, by moves(..): take it out of rewrites"
              Derived | Tail(_, _) =>
                "it is computed: take it out of rewrites, and it follows by itself"
              Caller(_) => "it is stamped with whoever made the row"
              Sequence => "it is counted by the kernel"
              Fixed | Link => "it is not mutable"
            }
            out.push(
              (i.name, "\{r.entity}.\{name} cannot be rewritten: \{why}"),
            )
          }
        }
      }
      out
    },
  },
  {
    id: "C13.appends_undecided",
    code: "C13",
    run: w => {
      let out = []
      for i in w.interactions {
        if i.appends is [_, ..] && !i.decides && i.steps is [] {
          out.push(
            (
              i.name,
              "says that its decision makes \{listed(i.appends)}, and has neither a decision nor a rule: it would be accepted and nothing be done",
            ),
          )
        }
      }
      out
    },
  },
  {
    // It would be taken in, kept, and never be done.
    id: "C41.known_without_a_key",
    code: "C41",
    run: w => {
      if digest_keys(w.interactions, w.places) is [_, ..] {
        return []
      }
      let out = []
      for i in w.interactions {
        if i.once is Some(_) &&
          i.items.iter().find_first(x => x.ty.hides()) is Some(item) {
          out.push(
            (
              i.name,
              "is known again by what is in it, and \{item.name} is personal or secret: that takes a key of the application, and none is declared. Declare one with digests(..), here or in another interaction",
            ),
          )
        }
      }
      out
    },
  },
  {
    // It would be kept, be refused each time it is taken up, and never be done.
    id: "C30.report_of_a_version",
    code: "C30",
    run: w => {
      let out = []
      for i in w.interactions {
        if i.once is Some(Reported(_, ..)) &&
          i.items.iter().find_first(x => x.seen) is Some(item) {
          out.push(
            (
              i.name,
              "is reported by another system, which has looked at no version of ours, and \{item.name} asks for one: leave seen= out",
            ),
          )
        }
      }
      out
    },
  },
  {
    id: "C8.computed_twice",
    code: "C8",
    run: w => {
      again(w.program.derived.map(d => "\{d.entity}.\{d.column}"), names=false).map(at => {
          (at, "is computed twice: one of the two would never be seen")
        },
      )
    },
  },
  {
    // A look up is made of the way it walks; any other is counted over rows, each as it stands itself.
    id: "C8.not_of_the_row",
    code: "C8",
    run: w => {
      let out = []
      for d in w.program.derived {
        let asked = [d.where_]
        match d.formula {
          Sum(value) => asked.push(value)
          Latest(value~, by~) | Earliest(value~, by~) =>
            asked.append([value, by])
          Count | Lookup(_) => ()
        }
        let said = []
        for x in asked {
          for r in readings(x) {
            let asks = match r.hops {
              [first, ..] =>
                "asks \{r.entity}.\{r.column} of the row \{d.source}.\{first.via} refers to"
              [] =>
                match w.column(r.entity, r.column) {
                  Some({ how: Derived, .. }) =>
                    "asks \{r.entity}.\{r.column}, which is computed itself"
                  _ => continue
                }
            }
            if !said.contains(asks) {
              said.push(asks)
              out.push(
                (
                  "\{d.entity}.\{d.column}",
                  "\{asks}, and is not computed anew when that one changes: it can only go by columns \{d.source} is given itself",
                ),
              )
            }
          }
        }
      }
      out
    },
  },
  {
    id: "C62.own_row",
    code: "C62",
    run: each_rule((_, c) => {
      guard c.step.host is At(OwnRow) && c.event != c.step.entity else { [] }
      if c.ask is Some(_) {
        [
          "takes own_row(), and what causes it is the interaction \{c.event}, which is no row: name the \{c.step.entity} it is about, by_id(e[..])",
        ]
      } else {
        [
          "takes own_row(), which is a \{c.event}, as the row that causes it is; this rule is about a \{c.step.entity}: write at(..) with \{c.event}, or name the \{c.step.entity}, by_id(e[..])",
        ]
      }
    }),
  },
  {
    // The locks, the judges and what is told go by the name of a rule.
    id: "C2.rule_name_twice",
    code: "C2",
    run: w => {
      let names = w.caused.map(c => c.step.name)
      w.program.processes.each(p => names.push(p.lost().name))
      again(names, names=false).map(at => {
        (
          at, "two rules have this name, for an interaction, a process, a timer or a module has the name of another: rename one",
        )
      })
    },
  },
  same_name("processes", w => w.program.processes.map(p => p.name)),
  // It is in the name of a column as well.
  same_name("timers", w => w.program.timers.map(t => t.name), column=true),
  same_name("settings", w => w.program.settings.map(s => s.name)),
]

///|
fn same_name(
  what : String,
  names : (World) -> Array[String],
  column~ : Bool = false,
) -> Rule {
  {
    id: "C2.name_twice.\{what}",
    code: "C2",
    run: w => {
      again(names(w), names=column).map(at => (at, "two \{what} have this name"))
    },
  }
}
