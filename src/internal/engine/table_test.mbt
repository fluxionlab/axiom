// A dispatch goes by what the check at the start tells it: which rules find what another has done. In a test it looks
// at every two turns again, and stops where the start has told it otherwise. Here it is told by a check that has looked at
// nothing, so that it is seen that whatever is left out there does not go unseen.

///|
/// There is a box, and somebody goes. `knows`: the table is the one of this program; else of one without any rules.
async fn told_by(program : @plan.Program, knows~ : Bool) -> String {
  let mut out = ""
  @trial.on_sqlite(program, Map([]), async fn(bench) {
    plainly(async fn() {
      bench.seed([
        people[0],
        (
          "Box",
          "b1",
          Map([("sum", Int(0L)), ("note", Int(0L)), ("state", Text("Open"))]),
        ),
      ])
      let engine = if knows {
        bench.engine
      } else {
        @engine.Engine::open(
          bench.engine.env,
          Map([]),
          post_commit=[],
          take_back=false,
          table=@order.Table::new(Map([]), asked=[], never={
            both: [],
            for_one: [],
          }),
        )
      }
      let how = end_of(
        engine,
        Asked(
          interaction="Go",
          by=by_user("ann"),
          cells=Map([("box", Text("b1")), ("x", Int(2L)), ("y", Int(3L))]),
          seen=Map([]),
        ),
      )
      let box = bench.table("Box")[0].cells
      out = "\{how}; \{@debug.to_string((box["sum"], box["note"], box["state"]))}"
    })
  })
  out
}

///|
async test "what the start has not told of two rules is seen in every dispatch of a test" {
  let fills = (name : String) => {
    step(name, "Box", named, [
      Moves(
        column="state",
        from=["Open"],
        to="Full",
        or_refuse=Some(refusal("shut")),
      ),
    ])
  }
  let two_things = step("a", "Box", named, [
    new_thing(the_box, number(1L)),
    new_thing(the_box, number(2L)),
  ])
  let doubles = step("w", "Box", around, [
    Set(put("note", plus(plus(of_box("note"), of_box("note")), number(1L)))),
  ])
  let nothing_done = "(Int(0), Int(0), Text(\"Open\"))"
  for
    one in [
      // The second finds what the first has done.
      (
        "one rule twice about one row",
        boxes([two_things], wires=[on_new([doubles])]),
        "done; (Int(0), Int(3), Text(\"Open\"))",
        "NOT-IN-THE-TABLE w ; w",
      ),
      (
        "two that make sure of one row",
        boxes([tagged("a", number(0L)), tagged("b", number(0L))]),
        "done; \{nothing_done}",
        "NOT-IN-THE-TABLE a ; b",
      ),
      (
        "one arm of two rules",
        boxes([fills("a"), fills("b")]),
        "done; (Int(0), Int(0), Text(\"Full\"))",
        "NOT-IN-THE-TABLE a ; b",
      ),
      // They meet, and nothing says which is first.
      (
        "two that write one cell",
        boxes([sets("a", "note", told("x")), sets("b", "note", told("y"))]),
        "broken: NEEDS-ORDER a ; b meet in Box b1.note",
        "NOT-ASKED-AT-THE-START a ; b meet in Box b1.note",
      ),
    ] {
    let (what, program, knows, does_not) = one
    let got = told_by(program, knows=true)
    guard got.has_prefix(knows) else { fail("\{what}: \{got}") }
    let got = told_by(program, knows=false)
    guard got.has_prefix("broken: \{does_not}") && got.has_suffix(nothing_done) else {
      fail("\{what}, and the start has not told: \{got}")
    }
  }
}
