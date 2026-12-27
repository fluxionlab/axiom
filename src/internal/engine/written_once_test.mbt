// What is written once is not written again, though nobody has asked of the declarations whether every rule
// looks first: here they are put together by hand.

///|
/// A crate whose word one more may see, once `to` names him; and what is done to it in turn.
fn names_one(steps : Array[@plan.StepPlan]) -> @plan.Program {
  let program = does_to_a_crate(
    steps.mapi((i, step) => {
      ..step,
      line: Some({ place: i.to_int() + 1, by: [], }),
    }),
  )
  let seen_by : @plan.OwnerPlan = {
    path: {
      from: "Crate",
      hops: [],
      column: "to",
      ty: Opt(Points("User", "told once")),
    },
    to: "User",
    shared: true,
    once: true,
  }
  whole({
    ..program,
    entities: program.entities.map(e => {
      guard e.name == "Crate" else { e }
      {
        ..e,
        columns: [
          ..e.columns.map(c => {
            if c.name == "word" {
              { ..c, owners: [..c.owners, seen_by], }
            } else {
              c
            }
          }),
          column("to", Opt(Points("User", "told once")), Kept(Ok(Null))),
        ],
      }
    }),
  })
}

///|
async test "what is said to be written once is not written over, nor emptied, by a rule that does not look" {
  let names = (name : String, to : @plan.Lit) => {
    step(name, "Crate", done_to, [Set(put("to", Lit(to)))])
  }
  let out = []
  for
    then in [
      ("him again", @plan.Lit::Of(Points("User", "told once"), Text("bob"))),
      ("another", Of(Points("User", "told once"), Text("ann"))),
      ("nobody", NoValue),
    ] {
    let program = names_one([
      names("names one", Of(Points("User", "told once"), Text("bob"))),
      names("then", then.1),
    ])
    out.push(
      "\{then.0}: \{told_of(program, there=[in_the_attic[0]]).join("; ")}",
    )
  }
  inspect(
    out.join("\n"),
    content=(
      #|him again: Crate c to: Null -> Text("bob") by then, names one
      #|another: broken: then: Crate.to is written once, and it has been written
      #|nobody: broken: then: Crate.to is written once, and it has been written
    ),
  )
}

///|
/// No application like this is opened. Here nobody has asked, and the dispatch ends with a word all the same, not the
/// whole process: who is first is looked up by the name of the rule, and one of the two has no place.
async test "where two rules have one name, the dispatch is broken off and says so" {
  let bob : @plan.Lit = Of(Points("User", "told once"), Text("bob"))
  // The program that these are put into has a rule of this name already, and nothing is said there of when it has its turn.
  let program = names_one([
    step("first", "Crate", done_to, [Set(put("to", Lit(bob)))]),
  ])
  inspect(
    told_of(program, there=[in_the_attic[0]]).join("; "),
    content="broken: first: no other rule may have this name, and one has it",
  )
}
