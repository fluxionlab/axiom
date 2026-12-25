///|
fn policy(name : String, where_ : Ast) -> PolicyPlan {
  {
    name,
    entity: "Star",
    who: {
      kind: Anyone,
      name: "anyone",
      of: None,
      live: [],
      never_stops: None,
      layer: None,
      only: [],
      waiver: None,
    },
    where_,
    shows: [],
    only_by: [],
    only_to_exclude: false,
  }
}

///|
fn beside(where_ : Ast) -> Ast {
  Beside({
    asked: There,
    entity: "Star",
    used: None,
    number: 0,
    under: Some([policy("mine", Apply(Equal, [MineId, Now]))]),
    at: None,
    where_,
  })
}

///|
test "what an argument or another table has to say is never known before the query runs" {
  let yes : Ast = Lit(Bool(true))
  let known = (x : Ast) => {
    if x is Arg(_, _) {
      Some(Lit::Int(1L))
    } else {
      None
    }
  }
  debug_inspect(IfGiven("since", yes).settled(_ => None), content="None")
  debug_inspect(beside(yes).settled(_ => None), content="None")
  // It is not known, so what does not hang on it is.
  debug_inspect(
    Ast::Apply(Or, [yes, beside(yes)]).settled(_ => None),
    content="Some(Bool(true))",
  )
  debug_inspect(
    Ast::Apply(Equal, [Arg("n", Int), Lit(Int(1L))]).settled(known),
    content="Some(Bool(true))",
  )
}

///|
test "a walk goes into what is asked of another table and not into its policies" {
  let seen = []
  Ast::Apply(Not, [
    beside(
      IfGiven("slot", Apply(Equal, [IdOf(Beside(0)), Arg("slot", Id("Slot"))])),
    ),
  ]).walk(x => {
    match x {
      Arg(name, _) => seen.push(name)
      IdOf(Beside(n)) => seen.push("beside \{n}")
      Now | MineId => seen.push("of the policy")
      _ => ()
    }
  })
  debug_inspect(
    seen,
    content=(
      #|["beside 0", "slot"]
    ),
  )
}
