///|
/// Nobody writes a row that is there because others are, and it goes by itself: whatever would write it, wait for it
/// or point at it is refused.
let projected : Array[Rule] = [
  {
    id: "C8.projects_nothing",
    code: "C8",
    run: w => {
      made_of_others(w, (e, d) => {
        if d.by is Alike([]) {
          [
            (
              e.name,
              "is there for all \{d.source} that have the same in some columns, and none is named: name at least one with by(..)",
            ),
          ]
        } else {
          []
        }
      })
    },
  },
  {
    id: "C8.projection_written",
    code: "C8",
    run: w => {
      made_of_others(w, (e, d) => {
        let out = []
        let wrong = (at : String, what : String) => {
          out.push(
            (
              at,
              "\{what} a \{e.name}, which nobody does: it is there as long as there is a \{d.source} of the kind. Write the \{d.source}",
            ),
          )
        }
        w.program.steps(step => {
          for branch in step.branches() {
            guard branch.1 is Apply(effects) else { continue }
            for effect in effects {
              match effect {
                Born(entity~, _) =>
                  if entity == e.name {
                    wrong(step.name, "makes")
                  }
                Remove =>
                  if step.entity == e.name {
                    wrong(step.name, "removes")
                  }
                Set(_) | SetIfGiven(_) | Moves(..) | Rewrite(_) =>
                  if step.entity == e.name {
                    wrong(step.name, "changes")
                  }
              }
            }
          }
        })
        for a in w.program.asks {
          if a.appends.contains(e.name) {
            wrong(a.name, "makes")
          }
          if a.rewrites.iter().any(r => r.entity == e.name) {
            wrong(a.name, "changes")
          }
        }
        out
      })
    },
  },
  {
    id: "C8.projection_causes",
    code: "C8",
    run: w => {
      made_of_others(w, (e, d) => {
        let out = []
        for wire in w.program.wires {
          if wire.on is Born(entity) && entity == e.name {
            out.push(
              (
                wire.steps.get(0).map_or(e.name, s => s.name),
                "is done when a \{e.name} is made, and that is no cause: it is there as long as there is a \{d.source} of the kind. Do it when something happens to the \{d.source}, and ask how many there are",
              ),
            )
          }
        }
        for t in w.program.timers {
          if t.entity == e.name {
            out.push(
              (
                t.name,
                "falls due for a \{e.name}, on which nobody can put down that it did: let it fall due for the \{d.source}",
              ),
            )
          }
        }
        out
      })
    },
  },
  {
    // Under the id of any other row nobody can put one there, so who finds none holds nothing. This one comes by
    // itself: only its key can be held while it is not there.
    id: "C8.projection_named",
    code: "C8",
    run: w => {
      made_of_others(w, (e, d) => {
        guard d.by is Alike(pairs) else { return [] }
        let named = [
          ..w.items.map(x => ("\{x.0}.\{x.1.at}", x.1.item.ty)),
          ..w.program.processes
          .map(p => p.receipt.map(i => ("\{p.name}.\{i.name}", i.ty)))
          .flatten(),
          ..w.claims().map(c => ("claim \{c.0}", c.1)),
          ..w.program.settings.map(s => ("setting \{s.name}", s.ty)),
        ]
        named
        .filter(x => x.1.targets().contains(e.name))
        .map(x => {
          (
            x.0,
            "is the id of a \{e.name}, which may come by itself while somebody finds that there is none: take \{listed(pairs.map(p => p.1))} instead, and find it by_key",
          )
        })
      })
    },
  },
  {
    id: "C8.projection_pointed_at",
    code: "C8",
    run: w => {
      made_of_others(w, (e, d) => {
        let out = []
        for other in w.program.entities {
          for c in other.columns {
            if c.ty.targets().contains(e.name) {
              out.push(
                (
                  "\{other.name}.\{c.name}",
                  "refers to a \{e.name}, which goes by itself with the last \{d.source} of the kind: keep the columns these have in common instead",
                ),
              )
            }
          }
        }
        out
      })
    },
  },
]

///|
fn made_of_others(
  w : World,
  told : (@plan.EntityPlan, @plan.DerivedPlan) -> Array[(String, String)],
) -> Array[(String, String)] {
  let out = []
  for e in w.program.entities {
    if e.projects is Some(d) {
      out.append(told(e, d))
    }
  }
  out
}
