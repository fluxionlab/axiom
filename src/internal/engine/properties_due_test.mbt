// What must hold and does not yet. Each of these is red, and says what is missing; it goes to where
// the others are once it is green.

///|
async test "due: a cell only the engine writes is not taken from a decision and passed over" {
  assert_eq(
    taken_from_a_decision([
      ("by", Text("bob")),
      ("no", Int(770077L)),
      ("of_box", Int(1L)),
    ]),
    [],
  )
}

///|
async test "due: the lock on whoever asks is missed too when the plan forgets it" {
  assert_eq(passed_over(l => l.why is Caller), [])
}

///|
/// Without it he can be erased between the look whether he is and the commit of what is his.
async test "due: the lock on whom something is about is missed too when the plan forgets it" {
  assert_eq(passed_over(l => l.why is Owner && l.entity == "User"), [])
}

///|
async test "due: what comes of somebody after he was erased is not kept" {
  on_attic("late", async fn(bench, _) {
    let engine = bench.engine
    assert_eq(end_of(engine, asks_for("Leave", [])), "done")
    // Somebody else puts it into the box that was his.
    ignore(
      end_of(
        engine,
        asks_for("Put", who="bob", [
          ("box", Text("b1")),
          ("n", Int(4L)),
          ("said", Text("Marigold")),
          ("pin", Text("1")),
        ]),
      ),
    )
    assert_true(!everything(engine).contains("Marigold"))
  })
}

///|
async test "due: after a number a test has given, the next is greater" {
  on_shelf(name="given", shelf([], decides=true), hands_over([]), async fn(
    bench,
  ) {
    bench.seed([
      (
        "Thing",
        "t1",
        Map([
          ("box", Text("b1")),
          ("n", Int(1L)),
          ("by", Text("ann")),
          ("no", Int(5L)),
          ("state", Text("New")),
        ]),
      ),
    ])
    assert_eq(end_of(bench.engine, go_with([("x", Int(1L))])), "done")
    let numbers = bench.table("Thing").map(t => t.cells["no"])
    assert_true(numbers.contains(Int(5L)))
    assert_true(numbers.contains(Int(6L)))
  })
}

///|
async test "due: the same JSON in other words is no change, and is known again" {
  let keeps = sets("keeps", "text", cell(Event, "Go", "data", Json))
  let program = shelf(
    [keeps],
    items=[item("x", Int), item("key", words), item("data", Json)],
    once=Some(PerCaller(["key"])),
  )
  let program = {
    ..program,
    entities: program.entities.map(e => {
      if e.name == "Box" {
        {
          ..e,
          columns: [..e.columns, column("text", Opt(Json), Kept(Ok(Null)))],
        }
      } else {
        e
      }
    }),
  }
  let ask = (key : String, data : String) => {
    go_with([("x", Int(1L)), ("key", Text(key)), ("data", Text(data))])
  }
  on_shelf(name="json", program, Map([]), async fn(bench) {
    let one = "{\"a\":1.0,\"b\":2}"
    let other = "{ \"b\": 2, \"a\": 10e-1 }"
    assert_eq(end_of(bench.engine, ask("k1", one)), "done")
    assert_eq(end_of(bench.engine, ask("k1", other)), "replayed")
    let version = bench.table("Box")[0].version
    assert_eq(end_of(bench.engine, ask("k2", other)), "done")
    assert_eq(bench.table("Box")[0].version, version)
  })
}
