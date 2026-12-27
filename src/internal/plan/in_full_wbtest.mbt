///|
/// Of the row at hand it is written out what can be, and what is left is still asked of who he is.
test "whether a row at hand counts is written out as what that asks of its columns" {
  let who = (live : Array[Ast], only : Array[Ast], layer : LayerPlan?) => {
    let term = (cond : Ast) => TermPlan::{
      cond,
      or_refuse: { code: "NO", status: 403, },
    }
    WhoPlan::{
      kind: Account,
      name: "a",
      of: Some({ name: "A", columns: [], projects: None, }),
      live: live.map(term),
      never_stops: None,
      layer,
      only: only.map(o => { name: "only", term: term(o), }),
      waiver: None,
    }
  }
  let path = (column : String) => Path::{
    from: "A",
    hops: [],
    column,
    ty: Bool,
  }
  let mine = (column : String) => Ast::Mine(path(column))
  let (x, y) = (Ast::Cell(Line, path("x")), Ast::Cell(Line, path("y")))
  let claim : Ast = Claim("c", Bool)
  let one = who([mine("x")], [mine("y")], None)
  let line : Ast = IdOf(Line)
  assert_eq(IsLive(one, line).in_full(), Apply(And, [x, y]))
  assert_eq(
    IsLive(one, IdOf(Host)).in_full(),
    Apply(And, [Cell(Host, path("x")), Cell(Host, path("y"))]),
  )
  assert_eq(
    Ast::Apply(Not, [IsLive(who([], [], None), line)]).in_full(),
    Apply(Not, [Lit(Bool(true))]),
  )
  // By way of another who that is the very row.
  assert_eq(
    IsLive(who([IsLive(one, MineId)], [], None), line).in_full(),
    Apply(And, [x, y]),
  )
  // A claim is of him who calls.
  assert_eq(
    IsLive(who([mine("x"), claim], [], None), line).in_full(),
    Apply(And, [x, IsLive(who([claim], [], None), line)]),
  )
  // And what is asked of whom he acts for is of another row.
  let below = Some(LayerPlan::{ through: path("b"), as_: one, })
  assert_eq(
    IsLive(who([mine("x")], [], below), line).in_full(),
    Apply(And, [x, IsLive(who([], [], below), line)]),
  )
  // What is left is written out no further.
  let left = IsLive(who([claim], [], below), line)
  assert_eq(left.in_full(), left)
  // The row that is the cause may be another by now, and so may any that is found by a column.
  for id in [Ast::IdOf(Event), IdOf(Was), Cell(Line, path("b")), MineId] {
    assert_eq(IsLive(one, id).in_full(), IsLive(one, id))
  }
}
