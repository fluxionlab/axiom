// What is told of the declarations and refuses nothing.

///|
/// Whether free text is personal is for its author to say, if he likes. Who reads the listing sees what
/// nobody has said anything of.
let told_only : Array[Rule] = [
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
/// What somebody should look at. An application with any of it is opened all the same.
pub fn remarks(modules : Array[@plan.ModulePlan]) -> Array[Finding] {
  let world = World::new(modules)
  told_only
  .map(rule => {
    (rule.run)(world).map(found => Finding::{
      check: rule.code,
      at: @text.one_line(found.0),
      what: @text.one_line(found.1),
    })
  })
  .flatten()
}
