///|
fn anyone(name : String) -> @plan.PolicyPlan {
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
    where_: Lit(Bool(true)),
    shows: [],
    only_by: [],
    only_to_exclude: false,
  }
}

///|
fn path(column : String, ty : @plan.TypePlan) -> @plan.Path {
  { from: "", hops: [], column, ty, }
}

///|
test "arguments, and what another table has, in words" {
  let t = Teller::new()
  let expr = (x : @plan.Ast) => t.expr(x.numbered())
  let slot = path("slot", Id("Slot"))
  let mine : @plan.Ast = Beside({
    asked: There,
    entity: "Star",
    used: None,
    number: 0,
    under: Some([anyone("my_star"), anyone("shared")]),
    at: None,
    where_: Apply(Equal, [Cell(Beside(0), slot), IdOf(Line)]),
  })
  inspect(
    expr(Apply(Not, [mine])),
    content="not has(Star x1 under my_star, shared: x1.slot = id)",
  )
  inspect(
    expr(
      Apply(And, [
        IfGiven(
          "words",
          Apply(Contains, [
            Cell(Line, path("title", Text(0, 9))),
            Arg("words", Text(0, 9)),
          ]),
        ),
        Apply(In, [IdOf(Line), Arg("ids", List(Id("Slot")))]),
      ]),
    ),
    content="(if given $words: title contains $words and id in ($ids))",
  )
  inspect(
    expr(
      Beside({
        asked: HowMany,
        entity: "Star",
        used: None,
        number: 1,
        under: None,
        at: None,
        where_: Apply(And, [
          Apply(Equal, [Cell(Beside(1), slot), IdOf(Line)]),
          mine,
        ]),
      }),
    ),
    content="count(Star x1: (x1.slot = id and has(Star x2 under my_star, shared: x2.slot = id)))",
  )
  inspect(
    expr(
      Beside({
        asked: There,
        entity: "Slot",
        used: None,
        number: 0,
        under: Some([anyone("open")]),
        at: Some(slot),
        where_: Apply(Equal, [IdOf(Beside(0)), Cell(Line, slot)]),
      }),
    ),
    content="slot is visible under open",
  )
  inspect(
    expr(Apply(OrHidden, [Cell(Line, path("price", Int)), Lit(Int(0L))])),
    content="price (if hidden: 0)",
  )
}
