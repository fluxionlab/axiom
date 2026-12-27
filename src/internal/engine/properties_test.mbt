// What must hold of every dispatch, one test for each of the errors an engine has made once. All of
// it is asked from outside: a dispatch, and what stands in the tables afterwards.

///|
/// The things of a box, with one column of each kind that nobody but the engine writes.
let stamped : @plan.EntityPlan = {
  name: "Thing",
  columns: [
    column("box", Id("Box"), Link),
    column("n", Int, Mutable),
    column("by", Id("User"), Caller("User")),
    column("no", Int, Fixed),
    column("of_box", Int, Derived),
    column("five", Int, Kept(Ok(Int(5L)))),
    column("data", Opt(List(List(Int))), Kept(Ok(Null))),
    state("state", ["New", "Done"], ["New"], [("New", ["Done"])]),
  ],
  projects: None,
}

///|
let no_code : @plan.RefusalPlan = refusal("not_found", status=404)

///|
/// A box and its things. `Go` names the box; what else it does each test says for itself.
fn shelf(
  steps : Array[@plan.StepPlan],
  items~ : Array[@plan.ItemPlan] = [item("x", Int)],
  once~ : @plan.OncePlan? = None,
  decides~ : Bool = false,
  reads~ : Array[@plan.GuardedPlan] = [],
  wires~ : Array[@plan.WirePlan] = [],
  checks~ : Array[@plan.CheckPlan] = [],
  thing_checks~ : Array[@plan.CheckPlan] = [],
  thing_gates~ : Array[@plan.GatePlan] = [],
  keys~ : Array[@plan.KeyPlan] = [],
) -> @plan.Program {
  let program = boxes(steps, wires~, checks~, reads~)
  let ask : @plan.AskPlan = {
    ..program.asks[0],
    items: [program.asks[0].items[0], ..items],
    once,
    decides,
    appends: if decides {
      ["Thing"]
    } else {
      []
    },
  }
  let program = {
    ..program,
    entities: [user, box, stamped],
    limits: [
      limits("User"),
      limits("Box", checks~),
      {
        ..limits("Thing", keys~, gates=thing_gates, checks=thing_checks),
        sequences: [("no", ["box"])],
      },
    ],
    derived: [
      {
        entity: "Box",
        column: "things",
        formula: Count,
        source: "Thing",
        by: Refers("box"),
        where_: yes,
      },
      {
        entity: "Box",
        column: "total",
        formula: Sum(cell(Line, "Thing", "n", Int)),
        source: "Thing",
        by: Refers("box"),
        where_: yes,
      },
      {
        entity: "Box",
        column: "last",
        formula: Latest(
          value=cell(Line, "Thing", "n", Int),
          by=cell(Line, "Thing", "no", Int),
        ),
        source: "Thing",
        by: Refers("box"),
        where_: yes,
      },
      {
        entity: "Box",
        column: "ready",
        formula: Count,
        source: "Thing",
        by: Refers("box"),
        where_: same(
          cell(Line, "Thing", "state", OneOf(["New", "Done"])),
          Lit(Choice("Done")),
        ),
      },
      {
        entity: "Box",
        column: "best",
        formula: Latest(
          value=cell(Line, "Thing", "five", Int),
          by=cell(Line, "Thing", "no", Int),
        ),
        source: "Thing",
        by: Refers("box"),
        where_: yes,
      },
      {
        entity: "Thing",
        column: "of_box",
        formula: Lookup({
          from: "Thing",
          hops: [{ via: "box", to: "Box", maybe: false, now: false, }],
          column: "note",
          ty: Int,
        }),
        source: "Box",
        by: Refers("box"),
        where_: yes,
      },
    ],
    asks: [ask],
    fingerprint: "shelf",
  }
  whole(program)
}

///|
/// One user and two boxes, on SQLite in memory; and with a name on PostgreSQL as well.
async fn on_shelf(
  name? : String,
  program : @plan.Program,
  codes : @code.Codes,
  f : async (@trial.Bench) -> Unit,
) -> Unit {
  let on = async fn(bench) {
    plainly(async fn() {
      stocked(bench)
      f(bench)
    })
  }
  match name {
    None => @trial.on_sqlite(program, codes, on)
    Some(name) => @trial.on_both("shelf_\{name}", program, codes, on)
  }
}

///|
async fn stocked(bench : @trial.Bench) -> Unit {
  bench.seed([people[0], people[1], people[2]])
  for id in ["b1", "b2"] {
    bench.seed([
      (
        "Box",
        id,
        Map([("sum", Int(0L)), ("note", Int(7L)), ("state", Text("Open"))]),
      ),
    ])
  }
}

///|
fn go_with(
  who~ : String = "ann",
  box~ : String = "b1",
  cells : Array[(String, @plan.Value)],
) -> @run.Cause {
  Asked(
    interaction="Go",
    by=by_user(who),
    cells=Map::from_array([("box", Text(box)), ..cells]),
    seen=Map([]),
  )
}

///|
/// A decision that hands over one thing, with these cells besides those it has to have.
fn hands_over(more : Array[(String, @plan.Value)]) -> @code.Codes {
  Map::from_array([
    (
      Decide("Go"),
      @code.Code::Decide(async fn(_, told) {
        let cells = Map::from_array([
          ("box", told["box"]),
          ("n", told["x"]),
          ("state", @plan.Value::Text("New")),
        ])
        for one in more {
          cells[one.0] = one.1
        }
        [Append(entity="Thing", id=None, cells)]
      }),
    ),
  ])
}

///|
/// Every cell of every table of the database, those of the kernel too.
async fn everything(engine : @engine.Engine) -> String {
  let driver = engine.env.driver
  let names = driver.query(
    match driver.dialect() {
      Sqlite =>
        "SELECT name FROM sqlite_master WHERE type = 'table' ORDER BY name"
      Postgres =>
        "SELECT c.relname::text FROM pg_class c WHERE c.relkind = 'r' AND c.relnamespace = current_schema()::regnamespace ORDER BY c.relname"
    },
    [],
  )
  let out = StringBuilder()
  for name in names {
    guard name.get_at(0) is Some(Text(name)) else { continue }
    for row in driver.query("SELECT * FROM \"\{name}\"", []) {
      out.write_string("\{name}: \{@debug.to_string(row.values)}\n")
    }
  }
  out.to_string()
}

///|
/// Those of these cells that are not refused when a decision gives them, one at a time.
async fn taken_from_a_decision(
  cells : Array[(String, @plan.Value)],
) -> Array[String] {
  let ends = async fn(more : Array[(String, @plan.Value)]) -> (String, Int32) {
    let mut out = ("", 0)
    let program = shelf([], decides=true)
    on_shelf(name="cells", program, hands_over(more), async fn(bench) {
      let now = (
        end_of(bench.engine, go_with([("x", Int(1L))])),
        bench.table("Thing").length(),
      )
      // The second database says what the first one has said.
      if out.0 != "" {
        assert_eq(now, out)
      }
      out = now
    })
    out
  }
  assert_eq(ends([]), ("done", 1))
  let taken = []
  for one in cells {
    let (how, there) = ends([one])
    if !how.has_prefix("broken: ") || there != 0 {
      taken.push("\{one.0}: \{how}")
    }
  }
  taken
}

///|
async test "a state nothing is born in, a cell there is not, and one only the engine writes are not taken from a decision" {
  assert_eq(
    taken_from_a_decision([
      ("state", Text("Done")),
      ("nothing", Int(1L)),
      ("by", Text("bob")),
      ("no", Int(770077L)),
      ("of_box", Int(1L)),
    ]),
    [],
  )
}

///|
/// A rule that puts the same thing there as the decision does.
let one_more : @plan.StepPlan = step("more", "Box", named, [
  Born(entity="Thing", [
    put("box", the_box),
    put("n", told("x")),
    put("state", Lit(Choice("New"))),
  ]),
])

///|
async test "a row is the same whoever makes it, and what looks at it sees what the engine has put in" {
  // The check, the state and the rule all ask for a cell nobody has given.
  let five = same(cell(Host, "Thing", "five", Int), number(5L))
  let is_ann = same(cell(Host, "Thing", "by", Id("User")), Lit(Text("ann")))
  let marks = step("marks", "Box", around, [
    Set(put("sum", plus(of_box("sum"), cell(Event, "Thing", "five", Int)))),
  ])
  let of = (steps : Array[@plan.StepPlan], wires : Array[@plan.WirePlan]) => {
    shelf(
      steps,
      decides=true,
      thing_checks=[{ cond: is_ann, or_refuse: refusal("no_stamp"), }],
      thing_gates=[
        {
          column: "state",
          state: "New",
          cond: five,
          or_refuse: refusal("no_default"),
        },
      ],
      wires=[{ on: Born("Thing"), steps: [marks], after: [], }, ..wires],
    )
  }
  // Both take the next number of the box, and nothing says which of them is first.
  on_shelf(name="born_beside", of([one_more], []), hands_over([]), async fn(
    bench,
  ) {
    let how = end_of(bench.engine, go_with([("x", Int(3L))]))
    guard how.contains(
      "NEEDS-ORDER more ; what the decision hands over meet in the next number of Thing.no,",
    ) else {
      fail(how)
    }
    assert_eq(bench.table("Thing").length(), 0)
  })
  // The rule makes its own a layer later.
  let fills = step("fills", "Box", named, [
    Moves(column="state", from=["Open"], to="Full", or_refuse=None),
  ])
  let one_later = step("more", "Box", At(OwnRow), [
    Born(entity="Thing", [
      put("box", cell(Host, "Box", "id", Id("Box"))),
      put("n", number(3L)),
      put("state", Lit(Choice("New"))),
    ]),
  ])
  let program = of([fills], [
    {
      on: Enters(entity="Box", column="state", state="Full"),
      steps: [one_later],
      after: [],
    },
  ])
  on_shelf(name="born", program, hands_over([]), async fn(bench) {
    assert_eq(end_of(bench.engine, go_with([("x", Int(3L))])), "done")
    guard bench.table("Thing") is [one, other] else { fail("there are two") }
    let but_number = (cells : @plan.Cells) => {
      let out = cells.copy()
      out.remove("no")
      out
    }
    assert_eq(but_number(one.cells), but_number(other.cells))
    let numbers = [one.cells["no"], other.cells["no"]]
    assert_true(numbers == [Int(1L), Int(2L)] || numbers == [Int(2L), Int(1L)])
    assert_eq(one.cells.get("by"), Some(Text("ann")))
    assert_eq(one.cells.get("five"), Some(Int(5L)))
    assert_eq(one.cells.get("data"), Some(Null))
    assert_eq(bench.table("Box")[0].cells.get("sum"), Some(Int(10L)))
    // On record is that they were born, and of what they were born with nothing: it stands there.
    guard bench.engine.env.driver.query(
        "SELECT \"id\" FROM \{@names.kernel_table(Event)} WHERE \"name\" = 'Go'",
        [],
      )
      is [row] &&
      row.get_at(0) is Some(Text(event)) else {
      fail("there is one event")
    }
    let all = @land.changes_of(bench.engine.env, bench.engine.tables, event)
    let born = all.filter(c => c.what is Born)
    assert_eq(born.map(c => c.row.entity), ["Thing", "Thing"])
    assert_eq(born.map(c => c.cells.map(c => c.column)), [[], []])
  })
}

///|
async test "a number that has no room any more stops the dispatch, wherever it is worked out" {
  let most = 9223372036854775807L
  let least = -9223372036854775807L - 1L
  let ends = async fn(program : @plan.Program, x : Int64) -> String {
    let mut out = ""
    on_shelf(program, Map([]), async fn(bench) {
      let had = bench.table("Box")
      out = end_of(bench.engine, go_with([("x", Int(x))]))
      assert_eq(bench.table("Box"), had)
    })
    out
  }
  let too_large = (how : String) => {
    how.has_prefix("broken: ") && how.contains("the largest number")
  }
  let worked = [
    (plus(of_box("note"), told("x")), most),
    (Apply(Sub, [number(-2L), told("x")]), most),
    (Apply(Times, [of_box("note"), told("x")]), most),
    (Apply(Over(Down), [told("x"), number(-1L), number(0L)]), least),
  ]
  for one in worked {
    let (value, x) = one
    // In what a rule writes, in what it asks, in a check, and in what a state asks for.
    let how = ends(shelf([sets("a", "note", value)]), x)
    assert_true(too_large(how))
    assert_true(!how.contains("9223372036854775807"))
    let asks : @plan.StepPlan = {
      ..sets("a", "sum", number(1L)),
      arms: [
        {
          if_: When(Apply(Less, [value, number(0L)])),
          then: Apply([Set(put("sum", number(1L)))]),
        },
        { if_: Otherwise, then: Skip(Some("no")), },
      ],
    }
    assert_true(too_large(ends(shelf([asks]), x)))
  }
  // Of the row alone, as a check has to be.
  let check : @plan.CheckPlan = {
    cond: Apply(Less, [number(0L), plus(of_box("sum"), of_box("note"))]),
    or_refuse: refusal("too_little"),
  }
  let how = ends(shelf([sets("a", "sum", told("x"))], checks=[check]), most)
  assert_true(too_large(how))
}

///|
async test "what a row takes from the one above is looked at again when that one changes" {
  let check : @plan.CheckPlan = {
    cond: Apply(AtMost, [cell(Host, "Thing", "of_box", Int), number(10L)]),
    or_refuse: refusal("too_much"),
  }
  let program = shelf([sets("a", "note", told("x"))], thing_checks=[check])
  on_shelf(name="above", program, Map([]), async fn(bench) {
    // Without a thing in it the box may have what it likes.
    let there : Array[(String, @plan.Value)] = [("x", Int(11L))]
    assert_eq(end_of(bench.engine, go_with(box="b2", there)), "done")
    bench.seed([
      (
        "Thing",
        "t1",
        Map([
          ("box", Text("b1")),
          ("n", Int(1L)),
          ("by", Text("ann")),
          ("no", Int(1L)),
          ("state", Text("New")),
        ]),
      ),
    ])
    assert_eq(end_of(bench.engine, go_with(there)), "too_much")
    assert_eq(bench.table("Box")[0].cells.get("note"), Some(Int(7L)))
    assert_eq(end_of(bench.engine, go_with([("x", Int(10L))])), "done")
    assert_eq(bench.table("Box")[0].cells.get("note"), Some(Int(10L)))
  })
}

///|
async test "one dispatch has one moment, and the next takes its own" {
  let codes : @code.Codes = Map::from_array([
    (
      Decide("Go"),
      @code.Code::Decide(async fn(port, told) {
        [
          Append(
            entity="Thing",
            id=None,
            Map::from_array([
              ("box", told["box"]),
              ("n", Int(port.now())),
              ("state", Text("New")),
            ]),
          ),
        ]
      }),
    ),
  ])
  let writes = step("writes", "Box", named, [Set(put("note", Now))])
  let program = shelf([writes], decides=true)
  on_shelf(name="moment", program, codes, async fn(bench) {
    // Whoever asks what time it is makes it later.
    let mut now = 1_750_000_000_000L
    let clock = () => {
      now += 1L
      now
    }
    let env = bench.engine.env
    let ticking = @run.Env::new(
      env.cap,
      env.driver,
      env.program,
      clock~,
      blobs=None,
      settings=Map([]),
      digest_keys=Map([]),
      in_test=true,
    )
    let heard = []
    let engine = @engine.Engine::open(
      ticking,
      codes,
      post_commit=[("hears", async fn(told) { heard.push(told.at) })],
      take_back=false,
      table=@meet.judged(ticking.program).table,
    )
    ignore(@engine.dispatch(engine, go_with([("x", Int(1L))])))
    ignore(@engine.dispatch(engine, go_with(box="b2", [("x", Int(1L))])))
    let events = env.driver
      .query(
        "SELECT \"done_at\" FROM \{@names.kernel_table(Event)} WHERE \"name\" = 'Go' ORDER BY \"done_at\"",
        [],
      )
      .map(row => row.get_at(0))
    let notes = bench.table("Box").map(r => r.cells["note"])
    let things = bench.table("Thing").map(r => r.cells["n"])
    things.sort_by((a, b) => {
      if a is Int(a) && b is Int(b) {
        a.compare(b)
      } else {
        0
      }
    })
    guard heard is [one, other] && one < other else { fail("two moments") }
    assert_eq(notes, [Int(one), Int(other)])
    assert_eq(things, [Int(one), Int(other)])
    assert_eq(events, [Some(Int(one)), Some(Int(other))])
  })
}

///|
async test "asked again with JSON in which one digit of a great number is another, it is not the same" {
  let program = shelf(
    [],
    items=[item("x", Int), item("key", words), item("data", Json)],
    once=Some(PerCaller(["key"])),
    decides=true,
  )
  let ask = (n : String) => {
    go_with([("x", Int(1L)), ("key", Text("k")), ("data", Text("{\"n\":\{n}}"))])
  }
  on_shelf(name="great", program, hands_over([]), async fn(bench) {
    assert_eq(end_of(bench.engine, ask("9007199254740993")), "done")
    assert_eq(end_of(bench.engine, ask("9007199254740993")), "replayed")
    assert_eq(end_of(bench.engine, ask("9007199254740992")), "replay_mismatch")
    assert_eq(bench.table("Thing").length(), 1)
  })
}

///|
async test "the same JSON in other words is no change, and is known again" {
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
  plainly(() => {
    on_shelf(name="json", program, Map([]), async fn(bench) {
      let one = "{\"a\":1.0,\"b\":[0,2]}"
      let other = "{ \"b\": [-0, 2], \"a\": 10e-1 }"
      assert_eq(end_of(bench.engine, ask("k1", one)), "done")
      assert_eq(end_of(bench.engine, ask("k1", other)), "replayed")
      assert_eq(
        end_of(bench.engine, ask("k1", "{\"a\":1,\"b\":[2,0]}")),
        "replay_mismatch",
      )
      let version = bench.table("Box")[0].version
      assert_eq(end_of(bench.engine, ask("k2", other)), "done")
      assert_eq(bench.table("Box")[0].version, version)
    })
  })
}

///|
async test "after a number a test has given, the next is greater, also where the group was counted before" {
  plainly(() => {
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
      // A lower one takes nothing back.
      for given in [("t2", 9L), ("t3", 2L)] {
        let (id, no) = given
        bench.seed([
          (
            "Thing",
            id,
            Map([
              ("box", Text("b1")),
              ("n", Int(1L)),
              ("by", Text("ann")),
              ("no", Int(no)),
              ("state", Text("New")),
            ]),
          ),
        ])
      }
      assert_eq(end_of(bench.engine, go_with([("x", Int(1L))])), "done")
      let numbers = bench.table("Thing").map(t => t.cells["no"])
      assert_eq(numbers.length(), 5)
      for no in [2L, 5L, 6L, 9L, 10L] {
        assert_true(numbers.contains(Int(no)))
      }
    })
  })
}
