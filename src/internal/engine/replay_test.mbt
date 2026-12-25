// The same thing told again: the row there is, where it is the same, and a refusal where it is not.

///|
/// A slip has a name, and nobody can put down two of one name. It is changed by a rule in the moment
/// it is born, and later by whoever marks it.
let slip : @plan.EntityPlan = {
  name: "Slip",
  columns: [
    column("name", words, Fixed),
    column("due", Time, Fixed),
    column("told", Time, Fixed),
    column("code", words, Fixed),
    column("note", Int, Mutable),
    column("extra", Opt(Int), Kept(Ok(Null))),
    state("state", ["New", "Done"], ["New"], [("New", ["Done"])]),
  ],
}

///|
fn of_slip(name : String, ty : @plan.TypePlan) -> @plan.Path {
  { from: "Slip", hops: [], column: name, ty, }
}

///|
/// A slip is seen as long as nobody has marked it with a hundred or more.
let small : @plan.PolicyPlan = {
  name: "small",
  entity: "Slip",
  who: anybody,
  where_: Apply(Less, [Cell(Line, of_slip("note", Int)), number(100L)]),
  shows: ["due", "code", "state", "name"].map(c => {
    path: of_slip(c, slip.column(c).unwrap().ty),
    even_if_hidden: None,
  }),
  only_by: [],
  only_to_exclude: false,
}

///|
let slips : @plan.Program = {
  let put_down : @plan.AskPlan = {
    ..pay_out,
    name: "PutDown",
    items: [
      item("name", words),
      item("at", Time),
      item("x", Int),
      item("extra", Opt(Int)),
    ],
    checks: [],
    once: None,
    outcome: StateOrNumber(entity="Slip", column="state"),
    appends: ["Slip"],
    refuses: [refusal("too_early")],
  }
  let mark : @plan.AskPlan = {
    ..pay_out,
    name: "Mark",
    items: [item("slip", Id("Slip")), item("n", Int)],
    checks: [],
    once: None,
    outcome: Done(ignoring=[]),
    appends: [],
    decides: false,
    steps: [
      step(
        "marks",
        "Slip",
        At(
          ById(
            cell(Event, "Mark", "slip", Id("Slip")),
            missing=Some(Refuse(refusal("not_found", status=404))),
          ),
        ),
        [Set(put("note", cell(Event, "Mark", "n", Int)))],
      ),
    ],
  }
  let born : @plan.FromPlan = {
    node: 0,
    rule: "PutDown",
    step: 0,
    branch: Decided,
    effect: 0,
  }
  let its_name = [put("name", cell(Event, "Slip", "name", words))]
  {
    ..@plan.Program::empty(),
    entities: [user, slip],
    limits: [
      limits("User"),
      limits("Slip", keys=[
        {
          columns: ["name"],
          while_: None,
          or_refuse: refusal("another_one"),
          replays: true,
          gives_back: ["due", "code"],
          pair: false,
          itself: None,
        },
      ]),
    ],
    policies: [small],
    queries: [
      {
        name: "slips",
        entity: "Slip",
        under: [small],
        args: [],
        shows: [{ name: "id", what: Id, }],
        where_: yes,
        order: Sorted([]),
        at_most: 10,
        on_record: false,
      },
    ],
    asks: [put_down, mark],
    wires: [
      {
        on: Born("Slip"),
        steps: [
          step(
            "settles",
            "Slip",
            At(ById(IdOf(Event), missing=Some(Refuse(refusal("gone"))))),
            [
              Set(
                put("note", plus(cell(Host, "Slip", "note", Int), number(1L))),
              ),
              Moves(
                column="state",
                from=["New"],
                to="Done",
                or_refuse=Some(refusal("not_new")),
              ),
            ],
          ),
        ],
        after: [],
      },
    ],
    roots: [
      {
        root: Asked("PutDown"),
        nodes: [
          node("PutDown", Asked),
          node("Slip", Born, from=born),
          node("Slip", Enters(column="state", state="New"), from=born),
          node("Slip", Changed(["note", "state"]), from=by(1, "settles")),
          node(
            "Slip",
            Enters(column="state", state="Done"),
            from=by(1, "settles", effect=1),
          ),
        ],
        rows: [
          lock("User", Layer(0), Share, Caller),
          lock(
            "Slip",
            Keyed(node=1, key=0, its_name),
            Share,
            Again,
            when=Node(1),
          ),
        ],
        keys: [
          {
            key: Of(entity="Slip", key=0, its_name),
            why: Gained,
            node: 1,
            when: Node(1),
            at: "the test",
          },
        ],
      },
      {
        root: Asked("Mark"),
        nodes: [
          node("Mark", Asked),
          node("Slip", Changed(["note"]), from=by(0, "marks")),
        ],
        rows: [
          lock("User", Layer(0), Share, Caller),
          lock("Slip", Item("slip"), Change, Host),
        ],
        keys: [],
      },
    ],
    fingerprint: "slips",
  }
}

///|
let an_hour : Int64 = 3_600_000L

///|
let a_day : Int64 = 86_400_000L

///|
/// How the decision comes to the moment it gives: each way is another `x`.
let slips_codes : @code.Codes = Map::from_array([
  (
    Decide("PutDown"),
    @code.Code::Decide(async fn(port, told) {
      guard told["at"] is Int(at) else { fail("no moment") }
      let code = if told["x"] == Int(5L) {
        "no. \{port.random_code(length=8, among="abcdefgh")}"
      } else {
        port.random_code(length=8, among="abcdefgh")
      }
      let due = match told["x"] {
        // From now, as far ahead as is said.
        Int(1L) => port.now() + a_day
        // The next midnight.
        Int(2L) => (port.now() / a_day + 1L) * a_day
        // From what the client says.
        Int(3L) => at + an_hour
        Int(4L) => at
        // Only later than at the moment that is said.
        Int(6L) => {
          if port.now() == at {
            raise @run.Stop::Refused(
              refusal("too_early"),
              at="PutDown",
              about=None,
            )
          }
          0L
        }
        _ => 0L
      }
      let cells : @plan.Cells = Map::from_array([
        ("name", told["name"]),
        ("due", Int(due)),
        ("told", told["at"]),
        ("code", Text(code)),
        ("note", Int(0L)),
        ("state", Text("New")),
      ])
      if told["extra"] != Null {
        cells["extra"] = told["extra"]
      }
      [Append(entity="Slip", id=None, cells)]
    }),
  ),
])

///|
fn putting(
  name : String,
  x : Int64,
  at~ : Int64 = 0L,
  extra? : Int64,
  who~ : String = "ann",
) -> @run.Cause {
  Asked(
    interaction="PutDown",
    by=by_user(who),
    cells=cells([
      ("name", Text(name)),
      ("at", Int(at)),
      ("x", Int(x)),
      (
        "extra",
        match extra {
          Some(n) => Int(n)
          None => Null
        },
      ),
    ]),
    seen=Map([]),
  )
}

///|
fn marking(slip : @plan.RowKey, n : Int64) -> @run.Cause {
  Asked(
    interaction="Mark",
    by=by_user("ann"),
    cells=cells([("slip", Text(slip.id)), ("n", Int(n))]),
    seen=Map([]),
  )
}

///|
async test "the same thing told again gives back the row there is" {
  let mut now = 1_750_000_000_000L
  on_each("replay_same", slips, slips_codes, clock=() => now, async fn(
    engine,
    _,
  ) {
    for x in 1L..<=4L {
      let ask = putting("s\{x}", x, at=now)
      let first = @engine.dispatch(engine, ask)
      guard first.result is Some((row, Some("Done"))) else {
        fail("\{x}: \{@debug.to_string(first.result)}")
      }
      let was = rows(engine, "Slip").filter(r => r.key == row)[0]
      let many = events(engine)
      now += an_hour / 2L
      let again = @engine.dispatch(engine, ask)
      assert_eq(again.result, Some((row, Some("Done"))))
      assert_eq(
        again.given,
        cells([("due", was.cells["due"]), ("code", was.cells["code"])]),
      )
      assert_eq((again.event, again.born), (None, []))
      // Changed since, and changed back, and changed again: what it was born with counts.
      for n in [5L, 1L, 7L] {
        ignore(@engine.dispatch(engine, marking(row, n)))
        assert_eq(
          @engine.dispatch(engine, ask).result,
          Some((row, Some("Done"))),
        )
      }
      // He may not see it any more.
      ignore(@engine.dispatch(engine, marking(row, 100L)))
      let hidden = @engine.dispatch(engine, ask)
      assert_eq((hidden.result, hidden.given), (Some((row, None)), Map([])))
      assert_eq(events(engine), many)
      now += an_hour / 4L
    }
    assert_eq(count(engine, "Slip"), 4)
  })
}

///|
async test "the same name with something else is refused" {
  let mut now = 1_750_000_000_000L
  on_each("replay_other", slips, slips_codes, clock=() => now, async fn(
    engine,
    _,
  ) {
    let at = now
    for x in 0L..<=5L {
      ignore(@engine.dispatch(engine, putting("s\{x}", x, at~)))
    }
    ignore(@engine.dispatch(engine, putting("s7", 1L, at~, extra=4L)))
    now += an_hour
    let differs = async fn(name, x, at, extra) {
      let how = ends(() => {
        ignore(@engine.dispatch(engine, putting(name, x, at~, extra?)))
      })
      if how != "another_one" {
        fail("\{name}, \{x}, \{at}: \{how}")
      }
    }
    // As much later as the clock is: worked out from the payload, it is another moment.
    differs("s3", 3L, now, None)
    // Another item only.
    differs("s1", 1L, at + 1L, None)
    // Worked out in another way.
    differs("s1", 2L, at, None)
    // Something that was not said the first time.
    differs("s1", 1L, at, Some(4L))
    // Something that was, and is not now.
    differs("s7", 1L, at, None)
    // A code within other words cannot be told from another word.
    differs("s5", 5L, at, None)
    // All the same, but at the moment that one was born it would not have been let in.
    differs("s0", 6L, at, None)
    assert_eq(
      ends(() => ignore(@engine.dispatch(engine, putting("s6", 6L, at=now)))),
      "too_early",
    )
    ignore(@engine.dispatch(engine, putting("s1", 1L, at~)))
    assert_eq(count(engine, "Slip"), 7)
  })
}
