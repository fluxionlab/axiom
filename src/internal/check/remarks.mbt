// What is told of the declarations and refuses nothing.

///|
/// Whether free text is personal is for its author to say, if he likes. Who reads the listing sees what
/// nobody has said anything of.
let told_only : Array[(String, Array[Rule])] = [
  ("nobody has said whether it is personal", personal_unsaid),
  ("several may stand at one place in a line", [tied]),
]

///|
let personal_unsaid : Array[Rule] = [
  {
    // All of them in one sentence: who adds the marks later wants the whole list.
    id: "C41.columns_unsaid",
    code: "C41",
    run: w => {
      let unsaid = []
      for e in w.entities {
        for c in e.columns {
          if c.ty.unsaid() && !(c.how is Derived) {
            unsaid.push("\{e.name}.\{c.name}")
          }
        }
      }
      if unsaid is [] {
        []
      } else {
        [
          (
            unsaid.join(", "),
            "free text, and nobody says whether it is personal: if it is, write personal(..) and held_by; if not, write not_personal(.., why=..)",
          ),
        ]
      }
    },
  },
  {
    id: "C41.claim_unsaid",
    code: "C41",
    run: claims(ty => {
      if ty.unsaid() {
        Some(
          "free text, and nobody says whether it is personal: if it is, write personal(..), the owner is whoever is signed in; if not, write not_personal(.., why=..)",
        )
      } else {
        None
      }
    }),
  },
]

///|
/// The latest and the earliest of rows of which two may stand at the same place. Then it is told by their ids which
/// comes first, always in the same way, but that has nothing to do with which was there first.
let tied : Rule = {
  id: "C8.tied",
  code: "C8",
  run: w => {
    let out = []
    for d in w.program.derived {
      guard d.formula is (Latest(by~, ..) | Earliest(by~, ..)) else { continue }
      let group = d.by.columns()
      let apart = match by {
        Cell(Line, { hops: [], column, .. }) =>
          w.program.limits
          .iter()
          .any(l => {
            l.entity == d.source &&
            (
              l.sequences
              .iter()
              .any(s => s.0 == column && same_columns(s.1, group)) ||
              l.keys
              .iter()
              .any(k => {
                k.while_ is None &&
                k.columns.iter().all(c => c == column || group.contains(c))
              })
            )
          })
        _ => false
      }
      if !apart {
        out.push(
          (
            "\{d.entity}.\{d.column}",
            "nothing says that no two \{d.source} of one \{d.entity} stand at the same place; of two that do, the one with the greater id is the later, which says nothing of which was there first: if that matters, order them by a sequence within \{listed(group)}",
          ),
        )
      }
    }
    out
  },
}

///|
/// What somebody should look at, under the words it is told under. An application with any of it is opened all the
/// same.
pub fn remarks(
  modules : Array[@plan.ModulePlan],
) -> Array[(String, Array[Finding])] {
  let world = World::new(modules)
  told_only
  .map(kind => {
    (
      kind.0,
      kind.1
      .map(rule => {
        (rule.run)(world).map(found => Finding::{
          check: rule.code,
          at: @text.one_line(found.0),
          what: @text.one_line(found.1),
        })
      })
      .flatten(),
    )
  })
  .filter(kind => !(kind.1 is []))
}

///|
fn same_columns(a : Array[String], b : Array[String]) -> Bool {
  a.length() == b.length() && a.iter().all(c => b.contains(c))
}
