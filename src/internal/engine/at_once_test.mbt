// What is read for a dispatch does not grow with what there is, nor the statements with what it does.

///|
/// Boxes `b1` and so on, none with anything in it.
async fn empty_boxes(engine : @engine.Engine, many : Int32) -> Unit {
  for i in 0..<many {
    @engine.seed(
      engine,
      { entity: "Box", id: "b\{i + 1}", },
      Map([("sum", Int(0L)), ("note", Int(7L)), ("state", Text("Open"))]),
    )
  }
}

///|
async test "rows that are handed over and each point at another row: as many statements for two as for forty" {
  // From the box with this number on, one thing into each of so many.
  let codes : @code.Codes = Map::from_array([
    (
      Decide("Go"),
      @code.Code::Decide(async fn(_, told) {
        guard (told["x"], told["y"]) is (Int(many), Int(from)) else {
          fail("two numbers")
        }
        Array::makei(many.to_int(), i => {
          Append(
            entity="Thing",
            id=None,
            Map::from_array([
              ("box", @plan.Value::Text("b\{from.to_int() + i}")),
              ("n", Int(1L)),
              ("no", Int(1L)),
              ("state", Text("New")),
            ]),
          )
        })
      }),
    ),
  ])
  let program = shelf([], items=[item("x", Int), item("y", Int)], decides=true)
  // The next number of a box, and what is the last in it, is asked for box by box: here is neither.
  let kept = program.derived.filter(d => {
    !(d.formula is (Latest(..) | Earliest(..)))
  })
  let program = whole({
    ..program,
    derived: kept,
    entities: program.entities.map(e => {
      ..e,
      columns: e.columns.filter(c => {
        !(c.how is Derived) ||
        kept.iter().any(d => d.entity == e.name && d.column == c.name)
      }),
    }),
    limits: program.limits.map(l => { ..l, sequences: [], }),
  })
  on_each("pointed_at", program, codes, async fn(engine, faulty) {
    empty_boxes(engine, 45)
    let took = async fn(many : Int64, from : Int64) {
      statements(engine, faulty, go_with([("x", Int(many)), ("y", Int(from))]))
    }
    assert_eq(took(2L, 1L), took(40L, 4L))
    assert_eq(rows(engine, "Thing").length(), 42)
  })
}

///|
async test "the last in a line of three hundred is found without reading them all" {
  let program = shelf([one_more])
  // In a test all of a line is gone through once more when it is over.
  on_each("last_in_line", program, Map([]), both_ways=false, async fn(
    engine,
    faulty,
  ) {
    empty_boxes(engine, 2)
    let came = async fn(box : String, there : Int32) {
      for i in 0..<there {
        @engine.seed(
          engine,
          { entity: "Thing", id: "\{box}-\{i}", },
          Map([
            ("box", Text(box)),
            ("n", Int(1L)),
            ("by", Text("ann")),
            ("no", Int(i.to_int64() + 1L)),
            ("state", Text("New")),
          ]),
        )
      }
      faulty.came = 0
      ignore(@engine.dispatch(engine, go_with(box~, [("x", Int(9L))])))
      let came = faulty.came
      guard rows(engine, "Box").iter().find_first(r => r.key.id == box)
        is Some(now) else {
        fail("the box is there")
      }
      assert_eq(now.cells.get("last"), Some(Int(9L)))
      came
    }
    assert_eq(came("b1", 3), came("b2", 300))
  })
}
