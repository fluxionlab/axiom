// A dispatch is told of the rules by the check at the start, and holds that against what they really do. Here it is told
// of them otherwise than they are, so that it is seen that this does not go unseen: of which two never have their turns
// together, whose row a rule is about, and what it goes by. What else is told of a rule is left out, one by one and in every
// way it may be written, in the examples of `left_out`.

///|
/// There is a box with things in it, and somebody goes. `told`: what the dispatch is told, where that is not what the check
/// of this program says.
async fn told_by(
  program : @plan.Program,
  told? : (@order.Table) -> @order.Table,
) -> String {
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
      let engine = match told {
        None => bench.engine
        Some(told) =>
          @engine.Engine::open(
            bench.engine.env,
            Map([]),
            post_commit=[],
            take_back=false,
            table=told(bench.engine.table),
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
      let things = bench.table("Thing").length()
      out = "\{how}; \{@debug.to_string((box["sum"], box["note"]))}, \{things} things"
    })
  })
  out
}

///|
/// The same as the check says, but for this.
fn but_for(
  table : @order.Table,
  rules : Array[String],
  asked~ : Array[(String, String)] = [],
  both~ : Array[(String, String)] = [],
  for_one~ : Array[(String, String)] = [],
  changed~ : (String, @order.Told) -> @order.Told = (_, told) => told,
) -> @order.Table {
  let all = Map([])
  for rule in rules {
    if table.told(rule) is Some(told) {
      all[rule] = changed(rule, told)
    }
  }
  @order.Table::new(all, asked~, never={ both, for_one, })
}

///|
async test "what the start has told otherwise than it is ends the dispatch that comes to it, and nothing is stored" {
  let two_things = step("a", "Box", named, [
    new_thing(the_box, number(1L)),
    new_thing(the_box, number(2L)),
  ])
  let to_note = (name : String) => {
    step(name, "Box", around, [Set(put("note", number(7L)))])
  }
  let to_sum = (name : String) => {
    step(name, "Box", around, [Set(put("sum", number(8L)))])
  }
  // How many things the box has, asked by the rule itself.
  let how_many = step("h", "Box", named, [
    Set(
      put(
        "note",
        HowMany({
          entity: "Thing",
          within: "box",
          of: IdOf(Host),
          where_: same(cell(Line, "Thing", "n", Int), number(1L)),
        }),
      ),
    ),
  ])
  let left_out = (kind : @plan.Kind) => {
    (table : @order.Table) => {
      but_for(table, ["h"], changed=(_, told) => {
        let asks = told.touches.asks.copy()
        asks.remove(kind)
        { ..told, touches: { ..told.touches, asks, }, }
      })
    }
  }
  let one_after_the_other = step("w", "Box", around, [
    Set(put("note", plus(of_box("note"), number(1L)))),
  ])
  let one_after_the_other = stands(one_after_the_other, 0)
  let one_thing = step("a", "Box", named, [new_thing(the_box, number(1L))])
  for
    one in [
      (
        "nothing is told of a rule",
        boxes([sets("a", "note", told("x"))]),
        "done; (Int(0), Int(2)), 0 things",
        (table : @order.Table) => but_for(table, []),
        "NOT-FORESEEN a is told of nowhere",
      ),
      (
        "it has to be said which of the two is first",
        boxes([one_thing], wires=[on_new([to_note("b"), to_sum("c")])]),
        "done; (Int(8), Int(7)), 1 things",
        table => but_for(table, ["a", "b", "c"], asked=[("b", "c")]),
        "NEEDS-ORDER b ; c: nothing says which of them is first, or they are put in one place where nothing tells them apart",
      ),
      (
        "two never have their turns together",
        boxes([one_thing], wires=[on_new([to_note("b"), to_sum("c")])]),
        "done; (Int(8), Int(7)), 1 things",
        table => but_for(table, ["a", "b", "c"], both=[("c", "b")]),
        "NOT-FORESEEN b ; c: both have their turns in one layer",
      ),
      (
        "one row never causes both",
        boxes([one_thing], wires=[on_new([to_note("b"), to_sum("c")])]),
        "done; (Int(8), Int(7)), 1 things",
        table => but_for(table, ["a", "b", "c"], for_one=[("c", "b")]),
        "NOT-FORESEEN b ; c: both have their turns in one layer",
      ),
      (
        "a rule never has two turns",
        boxes([two_things], wires=[on_new([one_after_the_other])]),
        "done; (Int(0), Int(2)), 2 things",
        table => but_for(table, ["a", "w"], both=[("w", "w")]),
        "NOT-FORESEEN w ; itself: both have their turns in one layer",
      ),
      (
        "a rule is always about the row that has caused it",
        boxes([one_thing], wires=[on_new([to_note("b")])]),
        "done; (Int(0), Int(7)), 1 things",
        table => {
          but_for(table, ["a", "b"], changed=(rule, told) => {
            ..told,
            own_row: rule == "b",
          })
        },
        "NOT-FORESEEN b is about Box b1",
      ),
      (
        "how many there are: which there are",
        boxes([how_many]),
        "done; (Int(0), Int(0)), 0 things",
        left_out(There("Thing")),
        "NOT-FORESEEN h asks which Thing there are by box",
      ),
      (
        "how many there are: whose they are",
        boxes([how_many]),
        "done; (Int(0), Int(0)), 0 things",
        left_out(Cell("Thing", "box")),
        "NOT-FORESEEN h asks which Thing there are by box",
      ),
    ] {
    let (what, program, as_it_is, otherwise, stops) = one
    assert_eq(told_by(program), as_it_is, msg=what)
    assert_eq(
      told_by(program, told=otherwise),
      "broken: \{stops}; (Int(0), Int(0)), 0 things",
      msg=what,
    )
  }
}
