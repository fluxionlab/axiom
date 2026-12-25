// More of what must hold of every dispatch: rows that go and what goes with them, somebody who is
// erased, what the application is handed and may do with it, and two applications in one database.

///|
let left_behind : @plan.EntityPlan = {
  ..user,
  columns: [
    user.columns[0],
    state(
      "standing",
      ["Active", "Stopped", "Left"],
      ["Active"],
      [("Active", ["Stopped", "Left"])],
      erases=["Left"],
    ),
  ],
}

///|
/// Whose what is said of a thing is: of him who has the box.
fn of_the_owner(
  from : String,
  hops : Array[@plan.Hop],
) -> Array[@plan.OwnerPlan] {
  [
    {
      path: { from, hops, column: "owner", ty: Id("User"), },
      to: "User",
      shared: false,
      once: true,
    },
  ]
}

///|
fn hop(via : String, to : String) -> @plan.Hop {
  { via, to, maybe: false, now: false, }
}

///|
let private_words : @plan.TypePlan = Personal(Text(1, 100), false)

///|
/// Somebody has a box, in it are things, and of each thing there are notes. `Put` puts a thing in,
/// `Drop` removes the box and all that is in it, `Mark` takes over in a note what stands in
/// its thing, `Leave` erases whoever asks.
let attic : @plan.Program = {
  let things : @plan.EntityPlan = {
    name: "Thing",
    columns: [
      column("box", Id("Box"), Link),
      column("n", Int, Mutable),
      column(
        "said",
        Opt(private_words),
        Mutable,
        owners=of_the_owner("Thing", [hop("box", "Box")]),
      ),
    ],
  }
  let notes : @plan.EntityPlan = {
    name: "Note",
    columns: [column("thing", Id("Thing"), Link), column("n", Int, Mutable)],
  }
  let boxes : @plan.EntityPlan = {
    name: "Box",
    columns: [
      column("owner", Id("User"), Link),
      column("things", Int, Derived),
      column("spoken", Int, Derived),
    ],
  }
  let logs = (name : String) => @plan.EntityPlan::{
    name,
    columns: [column("text", words, Fixed), column("n", Int, Fixed)],
  }
  let ask = (name, items, steps, appends) => @plan.AskPlan::{
    ..pay_out,
    name,
    items,
    checks: [],
    once: None,
    outcome: Done(ignoring=[]),
    appends,
    decides: appends is [_, ..],
    steps,
  }
  let a_box = item("box", Id("Box"))
  let to_thing = hop("thing", "Thing")
  let gone = refusal("not_found", status=404)
  let from = (name : String, effect) => @plan.FromPlan::{
    node: 0,
    rule: name,
    step: 0,
    branch: Decided,
    effect,
  }
  let recorded = [
    node("LogA", Born, from={
      node: 0,
      rule: "LogA",
      step: 0,
      branch: Recorded,
      effect: 0,
    }),
    node("LogB", Born, from={
      node: 0,
      rule: "LogB",
      step: 0,
      branch: Recorded,
      effect: 1,
    }),
  ]
  {
    ..@plan.Program::empty(),
    entities: [left_behind, boxes, things, notes, logs("LogA"), logs("LogB")],
    limits: [
      limits("User"),
      limits("Box"),
      limits("Thing", on_remove=Map([("box", RemoveToo)])),
      limits("Note", on_remove=Map([("thing", RemoveToo)])),
      limits("LogA"),
      limits("LogB"),
    ],
    derived: [
      {
        entity: "Box",
        column: "things",
        formula: Count,
        source: "Thing",
        by: "box",
        where_: yes,
      },
      {
        entity: "Box",
        column: "spoken",
        formula: Count,
        source: "Thing",
        by: "box",
        where_: Apply(UnlessErased(false), [
          cell(Line, "Thing", "said", Opt(private_words)),
          yes,
        ]),
      },
    ],
    asks: [
      ask(
        "Put",
        [
          a_box,
          item("n", Int),
          {
            ..item("said", private_words),
            owners: of_the_owner("Put", [hop("box", "Box")]),
          },
          item("pin", Secret(Text(1, 10))),
        ],
        [],
        ["Thing"],
      ),
      ask(
        "Drop",
        [a_box],
        [
          step(
            "drops",
            "Box",
            At(
              ById(cell(Event, "Drop", "box", Id("Box")), missing=Refuse(gone)),
            ),
            [Remove],
          ),
        ],
        [],
      ),
      ask(
        "Mark",
        [item("note", Id("Note"))],
        [
          step(
            "marks",
            "Note",
            At(
              ById(
                cell(Event, "Mark", "note", Id("Note")),
                missing=Refuse(gone),
              ),
            ),
            [Set(put("n", cell(Host, "Note", "n", Int, hops=[to_thing])))],
          ),
        ],
        [],
      ),
      ask(
        "Leave",
        [],
        [
          step("leaves", "User", At(ById(MineId, missing=Refuse(gone))), [
            Moves(
              column="standing",
              from=["Active"],
              to="Left",
              or_refuse=refusal("gone"),
            ),
          ]),
        ],
        [],
      ),
    ],
    audits: ["LogA", "LogB"],
    fingerprint: "attic",
    roots: [
      {
        root: Asked("Put"),
        nodes: [
          node("Put", Asked),
          node("Thing", Born, from=from("Put", 0)),
          ..recorded,
        ],
        rows: [
          lock("User", Layer(0), Share, Caller),
          lock("Box", Item("box"), Change, Total),
        ],
        keys: [],
      },
      {
        root: Asked("Drop"),
        nodes: [
          node("Drop", Asked),
          node("Box", Removed, from=by(0, "drops")),
          node("Thing", Removed, from=by(0, "drops")),
          node("Note", Removed, from=by(0, "drops")),
          ..recorded,
        ],
        rows: [
          lock("User", Layer(0), Share, Caller),
          lock("Box", Item("box"), Strong, Host),
          lock("Thing", Within(line=1, "box"), Strong, RemovedToo),
          lock("Note", Within(line=2, "thing"), Strong, RemovedToo),
        ],
        keys: [],
      },
      {
        root: Asked("Mark"),
        nodes: [
          node("Mark", Asked),
          node("Note", Changed(["n"]), from=by(0, "marks")),
          ..recorded,
        ],
        rows: [
          lock("User", Layer(0), Share, Caller),
          lock("Note", Item("note"), Change, Host),
          lock("Thing", Along(line=1, to_thing), Share, Up),
        ],
        keys: [],
      },
      {
        root: Asked("Leave"),
        nodes: [
          node("Leave", Asked),
          node("User", Changed(["standing"]), from=by(0, "leaves")),
          node(
            "User",
            Enters(column="standing", state="Left"),
            from=by(0, "leaves"),
          ),
          ..recorded,
        ],
        rows: [
          lock("User", Layer(0), Change, Host),
          lock("Box", Within(line=0, "owner"), Change, Total),
          lock("Thing", Within(line=1, "box"), Change, Erased),
          lock("User", Layer(0), Change, Erased),
        ],
        keys: [],
      },
    ],
  }
}

///|
/// The first record spoils all it was handed; the second says what it was handed.
fn attic_codes(told_to : Array[@code.Told]) -> @code.Codes {
  Map::from_array([
    (
      Decide("Put"),
      @code.Code::Decide(async fn(_, told) {
        [
          Append(
            entity="Thing",
            id=None,
            Map::from_array([
              ("box", told["box"]),
              ("n", told["n"]),
              ("said", told["said"]),
            ]),
          ),
        ]
      }),
    ),
    (
      Audit("LogA"),
      Audit(told => {
        let n = told.changes.length()
        for change in told.changes {
          change.after.clear()
          change.before.clear()
        }
        told.changes.clear()
        [Map([("text", Text(told.what)), ("n", Int(n.to_int64()))])]
      }),
    ),
    (
      Audit("LogB"),
      Audit(told => {
        told_to.push(told)
        [
          Map([
            ("text", Text(told.what)),
            ("n", Int(told.changes.length().to_int64())),
          ]),
        ]
      }),
    ),
  ])
}

///|
let in_the_attic : Array[(String, String, @plan.Cells)] = [
  (
    "User",
    "ann",
    Map([("name", Text("Zebedee")), ("standing", Text("Active"))]),
  ),
  (
    "User",
    "bob",
    Map([("name", Text("Barnaby")), ("standing", Text("Active"))]),
  ),
  ("Box", "b1", Map([("owner", Text("ann"))])),
  ("Box", "b2", Map([("owner", Text("bob"))])),
  (
    "Thing",
    "t1",
    Map([("box", Text("b1")), ("n", Int(1L)), ("said", Text("Quixotic"))]),
  ),
  ("Thing", "t2", Map([("box", Text("b1")), ("n", Int(2L)), ("said", Null)])),
  (
    "Thing",
    "t3",
    Map([("box", Text("b2")), ("n", Int(3L)), ("said", Text("Halcyon"))]),
  ),
  ("Note", "n1", Map([("thing", Text("t1")), ("n", Int(1L))])),
  ("Note", "n2", Map([("thing", Text("t2")), ("n", Int(2L))])),
  ("Note", "n3", Map([("thing", Text("t3")), ("n", Int(3L))])),
]

///|
fn asks_for(
  what : String,
  cells : Array[(String, @plan.Value)],
  who~ : String = "ann",
) -> @run.Cause {
  Asked(
    interaction=what,
    by=by_user(who),
    cells=Map::from_array(cells),
    seen=Map([]),
  )
}

///|
async fn on_attic(
  name : String,
  f : async (@trial.Bench, Array[@code.Told]) -> Unit,
) -> Unit {
  let told_to = []
  @trial.on_both("attic_\{name}", attic, attic_codes(told_to), async fn(bench) {
    plainly(async fn() {
      told_to.clear()
      bench.seed(in_the_attic)
      f(bench, told_to)
    })
  })
}

///|
fn ids(rows : Array[@plan.Stored]) -> Array[String] {
  let out = rows.map(r => r.key.id)
  out.sort()
  out
}

///|
async test "a row goes with all that hangs on it, however far down, and nothing of another goes" {
  on_attic("drops", async fn(bench, _) {
    assert_eq(
      end_of(bench.engine, asks_for("Drop", [("box", Text("b1"))])),
      "done",
    )
    assert_eq(ids(bench.table("Box")), ["b2"])
    assert_eq(ids(bench.table("Thing")), ["t3"])
    assert_eq(ids(bench.table("Note")), ["n3"])
    assert_eq(bench.table("Box")[0].cells.get("things"), Some(Int(1L)))
  })
}

///|
async test "of somebody who is erased nothing is left anywhere, and what was counted of it counts no more" {
  on_attic("leaves", async fn(bench, _) {
    let engine = bench.engine
    let put = (who, box, said : String) => {
      asks_for("Put", who~, [
        ("box", Text(box)),
        ("n", Int(4L)),
        ("said", Text(said)),
        ("pin", Text("kiwi-9")),
      ])
    }
    assert_eq(end_of(engine, put("ann", "b1", "Vermilion")), "done")
    assert_eq(end_of(engine, put("bob", "b2", "Sycamore")), "done")
    let spoken = async fn() -> Array[@plan.Value?] {
      bench.table("Box").map(r => r.cells.get("spoken"))
    }
    assert_eq(spoken(), [Some(Int(3L)), Some(Int(2L))])
    let before = whole(engine)
    for word in ["Zebedee", "Quixotic", "Vermilion"] {
      assert_true(before.contains(word))
    }
    assert_true(!before.contains("kiwi-9"))
    assert_eq(end_of(engine, asks_for("Leave", [])), "done")
    // The one of which nothing was said still counts, and the two that were his do not.
    assert_eq(spoken(), [Some(Int(1L)), Some(Int(2L))])
    assert_eq(bench.table("Box").map(r => r.cells.get("things")), [
      Some(Int(3L)),
      Some(Int(2L)),
    ])
    let after = whole(engine)
    for word in ["Zebedee", "Quixotic", "Vermilion"] {
      assert_true(!after.contains(word))
    }
    for word in ["Barnaby", "Halcyon", "Sycamore"] {
      assert_true(after.contains(word))
    }
  })
}

///|
async test "each record is made from what was done, whatever the one before has made of it; and no secret is in it" {
  on_attic("records", async fn(bench, told_to) {
    assert_eq(
      end_of(
        bench.engine,
        asks_for("Put", [
          ("box", Text("b1")),
          ("n", Int(4L)),
          ("said", Text("Vermilion")),
          ("pin", Text("kiwi-9")),
        ]),
      ),
      "done",
    )
    // One for each thing done here, and what had been done is still in it.
    let n = async fn(log) -> Array[String] {
      let out = bench.table(log).map(r => @debug.to_string(r.cells["n"]))
      out.sort()
      out
    }
    let counted = n("LogB")
    assert_eq(counted.length(), in_the_attic.length() + 1)
    assert_true(!counted.contains("Int(0)"))
    assert_eq(n("LogA"), counted)
    assert_true(told_to.iter().all(t => !t.changes[0].after.is_empty()))
    let said = @debug.to_string(told_to)
    for word in ["Zebedee", "Vermilion", "kiwi-9"] {
      assert_true(!said.contains(word))
    }
  })
}

///|
async test "what a row was counted with is taken off when it goes, whatever is done to it before" {
  let first : @plan.Ast = same(of_thing("n"), number(5L))
  let goes_out : @plan.StepPlan = step("out", "Thing", things(first), [
    Set(put("m", number(50L))),
    Remove,
  ])
  let box = goes_through(boxes([goes_out]))
  assert_eq(box.get("total"), Some(Int(6L)))
  assert_eq(box.get("things"), Some(Int(1L)))
}

///|
async test "a row that has only now been born is not removed again" {
  let again : @plan.WirePlan = {
    on: Born("Thing"),
    steps: [step("again", "Thing", At(OwnRow), [Remove])],
    after: [],
  }
  let (how, box) = goes(
    boxes([step("a", "Box", named, [new_thing(the_box, number(1L))])], wires=[
      again,
    ]),
  )
  assert_true(how.has_prefix("broken: "))
  assert_eq(box.get("things"), Some(Int(0L)))
}

///|
fn grows(value : @plan.Value) -> Unit {
  match value {
    Many(values) => {
      for one in values {
        grows(one)
      }
      values.push(Int(770077L))
    }
    One(cells) => {
      for _, one in cells {
        grows(one)
      }
      cells["spoiled"] = Int(770077L)
    }
    _ => ()
  }
}

///|
fn deep(n : Int64) -> @plan.Value {
  Many([Many([Int(n)]), Many([])])
}

///|
async test "whatever a decision does to what it was handed, however deep, nothing else is changed by it" {
  let kept : Array[@plan.Value] = []
  let codes : @code.Codes = Map::from_array([
    (
      Decide("Go"),
      @code.Code::Decide(async fn(port, told) {
        // What the last time has handed over is changed only now.
        kept.each(grows)
        let read = async fn() -> @plan.Value {
          guard port.one(0, "t1") is Some(row) else { fail("it is there") }
          row.cells["data"]
        }
        let one = read()
        grows(one)
        let again = read()
        let mine = told["data"]
        grows(mine)
        told["x"] = Int(770077L)
        let gives = deep(5L)
        kept.push(gives)
        [
          Append(
            entity="Thing",
            id=None,
            Map::from_array([
              ("box", @plan.Value::Text("b1")),
              ("n", Int(if again == deep(1L) { 1L } else { 0L })),
              ("state", Text("New")),
              ("data", gives),
            ]),
          ),
        ]
      }),
    ),
    (
      Judge("judges", 0),
      Judge((a, b) => {
        let same = a == b
        grows(a)
        grows(b)
        same
      }),
    ),
  ])
  let reads : Array[@plan.GuardedPlan] = [
    One(entity="Thing", key=None, columns=["data"], as_read=[("data", "a test")]),
  ]
  let data = cell(Host, "Thing", "data", Opt(List(List(Int))))
  let judges : @plan.StepPlan = {
    ..step("judges", "Thing", things(yes, with_new=true), []),
    arms: [
      {
        if_: Judged(Judge("judges", 0), data, data),
        then: Apply([Set(put("n", plus(of_thing("n"), number(10L))))]),
      },
      { if_: Otherwise, then: Skip("it is not"), },
    ],
  }
  let program = shelf(
    [judges],
    items=[item("x", Int), item("data", List(List(Int)))],
    decides=true,
    reads~,
  )
  let program = {
    ..program,
    roots: program.roots.map(root => {
      ..root,
      rows: [..root.rows, lock("Thing", Read(0), Change, Read)],
    }),
  }
  on_shelf(name="deep", program, codes, async fn(bench) {
    kept.clear()
    bench.seed([
      (
        "Thing",
        "t1",
        Map([
          ("box", Text("b1")),
          ("n", Int(0L)),
          ("by", Text("ann")),
          ("no", Int(1L)),
          ("state", Text("New")),
          ("data", deep(1L)),
        ]),
      ),
    ])
    assert_eq(
      end_of(bench.engine, go_with([("x", Int(3L)), ("data", deep(3L))])),
      "done",
    )
    let things = bench.table("Thing")
    guard things.iter().find_first(t => t.key.id == "t1") is Some(old) &&
      things.iter().find_first(t => t.key.id != "t1") is Some(new) else {
      fail("there are two")
    }
    assert_eq(old.cells.get("data"), Some(deep(1L)))
    assert_eq(new.cells.get("data"), Some(deep(5L)))
    assert_eq(old.cells.get("n"), Some(Int(10L)))
    assert_eq(new.cells.get("n"), Some(Int(11L)))
    assert_true(!whole(bench.engine).contains("770077"))
  })
}

///|
/// The locks that can be left out of a plan of these rows without the dispatch saying so. Each row
/// is held by one line here, so that leaving it out leaves it free.
async fn passed_over(which : (@plan.LockPlan) -> Bool) -> Array[String] {
  let program : @plan.Program = {
    ..attic,
    roots: attic.roots.map(root => {
      ..root,
      rows: root.rows.filter(l => !(l.why is Erased && l.entity == "User")),
    }),
  }
  let asked = [
    asks_for("Put", [
      ("box", Text("b1")),
      ("n", Int(4L)),
      ("said", Text("Vermilion")),
      ("pin", Text("1")),
    ]),
    asks_for("Drop", [("box", Text("b1"))]),
    asks_for("Mark", [("note", Text("n2"))]),
    asks_for("Leave", []),
  ]
  let went = []
  for i, root in program.roots {
    for line, one in root.rows {
      guard which(one) else { continue }
      @trial.on_sqlite(program, attic_codes([]), async fn(bench) {
        plainly(async fn() {
          bench.seed(in_the_attic)
          let had = whole(bench.engine)
          let stops = @trial.Stops::new(_ => false)
          let how = end_of(
            bench.engine.probed(stops.probe(without=[Row(root.root, line)])),
            asked[i],
          )
          if !how.has_prefix("broken: ") || whole(bench.engine) != had {
            went.push(
              "\{@debug.to_string(root.root)} \{one.entity} \{line}: \{how}",
            )
          }
        })
      })
    }
  }
  went
}

///|
async test "whichever lock the plan forgets, the dispatch says so and does nothing" {
  assert_eq(passed_over(l => !(l.why is Caller)), [])
}

///|
async test "a caller whose number is no text is an error, and the next one is served" {
  let half = "a" + (0xD800).unsafe_to_char().to_string()
  let once = Some(@plan.OncePlan::PerCaller(["x"]))
  on_shelf(name="half", shelf([], decides=true, once~), hands_over([]), async fn(
    bench,
  ) {
    let how = end_of(bench.engine, go_with(who=half, [("x", Int(1L))]))
    assert_true(how != "done" && how != "replayed")
    assert_eq(bench.table("Thing").length(), 0)
    assert_eq(end_of(bench.engine, go_with([("x", Int(1L))])), "done")
  })
}

///|
async test "postgres: two applications in one database do not wait for each other" {
  @trial.on_postgres("next_door", async fn(url) {
    let open = async fn(schema) {
      @trial.Bench::postgres(url~, schema~, payments, payments_codes)
    }
    let one = open("axiom_test_one")
    let other = open("axiom_test_other")
    plainly(async fn() {
      one.seed(people)
      other.seed(people)
      let stops = @trial.Stops::new(landing)
      @async.with_task_group(async fn(group) {
        group.spawn_bg(async fn() {
          assert_eq(
            end_of(
              one.engine.probed(stops.probe()),
              paying("ann", "o1", 60L, "k1"),
            ),
            "done",
          )
        })
        ignore(stops.reached())
        // The same row, the same key of the same caller, while the other holds them.
        let there = @async.with_timeout_opt(5000, () => {
          end_of(other.engine, paying("ann", "o1", 60L, "k1"))
        })
        stops.let_go()
        assert_eq(there, Some("done"))
      })
      assert_eq(paid(one), (Some(Int(60L)), 1))
      assert_eq(paid(other), (Some(Int(60L)), 1))
    })
    one.close()
    other.close()
  })
}
