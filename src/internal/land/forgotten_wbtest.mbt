// Of somebody who has been erased nothing is written again, wherever it comes from; and what was only
// received of him goes with him.

///|
fn walked(
  entity : String,
  hops : Array[(String, String)],
  column : String,
  to : String,
) -> @plan.OwnerPlan {
  {
    path: {
      from: entity,
      hops: hops.map(h => @plan.Hop::{
        via: h.0,
        to: h.1,
        maybe: false,
        now: false,
      }),
      column,
      ty: Id(to),
    },
    to,
    shared: false,
    once: false,
  }
}

///|
/// Rooms somebody has, with notes of whoever writes them there. The last note is copied up to the
/// room, and the last of the rooms to the house.
fn house() -> @plan.Program {
  let words : @plan.TypePlan = Personal(Text(0, 99), false)
  let copied : @plan.TypePlan = Opt(words)
  let of_line = (from : String, column : String, ty : @plan.TypePlan) => {
    @plan.Ast::Cell(Line, { from, hops: [], column, ty, })
  }
  let last = (
    entity : String,
    column : String,
    source : String,
    by : String,
    value : String,
  ) => @plan.DerivedPlan::{
    entity,
    column,
    formula: Latest(
      value=of_line(source, value, words),
      by=of_line(source, "nr", Int),
    ),
    source,
    by,
    where_: Lit(Bool(true)),
  }
  {
    ..plain_program("house", [
      ("Human", []),
      ("House", [col("last", copied, how=Derived)]),
      (
        "Room",
        [
          col("house", Id("House"), how=Link),
          col("whose", Id("Human"), how=Link),
          col("nr", Int),
          col("last", copied, how=Derived),
        ],
      ),
      (
        "Note",
        [
          col("room", Id("Room"), how=Link),
          col("by", Id("Human")),
          col("nr", Int),
          col("words", words, owners=[owned_by("Note", "by", "Human")]),
          col("end", words, how=Tail("words", 3)),
          // Of whoever has the room.
          col("to", copied, owners=[
            walked("Note", [("room", "Room")], "whose", "Human"),
          ]),
        ],
      ),
    ]),
    derived: [
      last("Room", "last", "Note", "room", "words"),
      last("House", "last", "Room", "house", "last"),
    ],
  }
}

///|
fn a_note(by : String, nr : Int64, words : String, to : String) -> @plan.Cells {
  {
    "room": Text("r1"),
    "by": Text(by),
    "nr": Int(nr),
    "words": Text(words),
    "end": Text(words[words.length() - 3:].to_owned()),
    "to": Text(to),
  }
}

///|
async fn nothing_of_the_erased(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = opened(driver, house())
  let room : @plan.Cells = {
    "house": Text("h1"),
    "whose": Text("u2"),
    "nr": Int(1L),
    "last": Null,
  }
  let cells = async fn(entity : String, id : String) {
    stored_in(driver, tables, entity, id).cells
  }
  let lands = async fn(id : String, writes : Array[Write]) {
    assert_eq(outcome(landed(driver, tables, event(id), writes)), "done")
  }
  lands("e1", [
    born("Human", "u1", {}),
    born("Human", "u2", {}),
    born("Human", "u3", {}),
    born("House", "h1", { "last": Null }),
    born("Room", "r1", room),
  ])
  let of_u3 = a_note("u3", 1L, "by the third", "to the second")
  lands("e2", [
    born("Note", "n1", of_u3),
    changed("Room", "r1", room, { "last": Text("by the third") }),
    changed("House", "h1", { "last": Null }, { "last": Text("by the third") }),
  ])
  assert_eq(cells("Note", "n1"), of_u3)
  assert_eq(cells("Room", "r1")["last"], Text("by the third"))
  assert_eq(cells("House", "h1")["last"], Text("by the third"))
  assert_eq(
    outcome(
      landed(driver, tables, event("e3"), [], erased=[
        { kind: "Human", id: "u1", },
      ]),
    ),
    "done",
  )
  // A new row with his words: it is born, and so is what was copied from it, without them.
  let room = with_cells(room, { "last": Text("by the third") })
  lands("e4", [
    born("Note", "n2", a_note("u1", 2L, "Marigold", "to the second")),
    changed("Room", "r1", room, { "last": Text("Marigold") }),
    changed("House", "h1", { "last": Text("by the third") }, {
      "last": Text("Marigold"),
    }),
  ])
  let n2 = cells("Note", "n2")
  assert_eq((n2["words"], n2["end"], n2["nr"]), (Gone, Gone, Int(2L)))
  // Somebody else's in the same row is kept.
  assert_eq(n2["to"], Text("to the second"))
  assert_eq(
    (cells("Room", "r1")["last"], cells("House", "h1")["last"]),
    (Gone, Gone),
  )
  // A row that is there, changed to say something of his, or to be his.
  let was = cells("Note", "n2")
  lands("e5", [
    changed("Note", "n2", was, { "words": Text("Marigold"), "nr": Int(3L) }),
    changed("Note", "n1", of_u3, { "by": Text("u1") }),
  ])
  let n2 = cells("Note", "n2")
  assert_eq((n2["words"], n2["nr"]), (Gone, Int(3L)))
  let n1 = cells("Note", "n1")
  assert_eq((n1["by"], n1["words"], n1["end"]), (Text("u1"), Gone, Gone))
  // Who has the room is found along the reference, and is erased in this very dispatch.
  assert_eq(
    outcome(
      landed(
        driver,
        tables,
        event("e6"),
        [born("Note", "n3", a_note("u3", 4L, "still there", "Tulip"))],
        erased=[{ kind: "Human", id: "u2", }],
      ),
    ),
    "done",
  )
  let n3 = cells("Note", "n3")
  assert_eq((n3["words"], n3["to"]), (Text("still there"), Gone))
  let all = all_text(driver, tables)
  assert_false(all.contains("Marigold"))
  assert_false(all.contains("Tulip"))
  // Whoever writes something of somebody's has to hold him, or he might be erased just now.
  let holds : Holds = {
    ..every_lock,
    row: k => if k.entity == "Human" { None } else { Some(Strong) },
  }
  let late = [born("Note", "n4", a_note("u3", 5L, "a word", "another"))]
  assert_eq(
    outcome(landed(driver, tables, event("e7"), late, holds~)),
    "broken: writes what is not held: Human u3, whose Note.words is",
  )
  // The rows a test begins with say nothing of whom they are of, and are not his words either.
  assert_eq(
    outcome(
      landed(
        driver,
        tables,
        { ..event("e8"), cause: Seed, },
        [born("Note", "n5", a_note("u1", 6L, "Periwinkle", "to nobody"))],
        holds~,
      ),
    ),
    "done",
  )
  assert_eq(cells("Note", "n5")["words"], Gone)
  assert_false(all_text(driver, tables).contains("Periwinkle"))
}

///|
async test "sqlite: nothing of somebody who was erased is written again" {
  on_sqlite(nothing_of_the_erased)
}

///|
async test "postgres: nothing of somebody who was erased is written again" {
  on_postgres(nothing_of_the_erased)
}

///|
/// A report that says of whom it is, and a failure of something that was sent for a post.
fn told_of() -> @plan.Program {
  let program = club()
  let words : @plan.TypePlan = Personal(Text(0, 99), false)
  {
    ..program,
    asks: [
      {
        ..asked("Tell", Reported(["to"], sent_as=[])),
        items: [
          item("whom", Id("Person")),
          { ..item("to", words), owners: [owned_by("Tell", "whom", "Person")], },
          {
            ..item("why", words),
            owners: [owned_by("Tell", "whom", "Person")],
          },
        ],
      },
    ],
    processes: program.processes.map(p => {
      ..p,
      sends: [
        {
          name: "body",
          ty: words,
          value: Cell(Host, {
            from: "Post",
            hops: [],
            column: "body",
            ty: words,
          }),
          anew: None,
        },
      ],
    }),
  }
}

///|
fn a_telling(id : String, whom : String, to : String) -> Received {
  {
    id,
    cause: Asked("Tell"),
    host: None,
    their_key: Some("key of \{id}"),
    at: 1L,
    by: [],
    cells: { "whom": Text(whom), "to": Text(to), "why": Text("since \{to}") },
  }
}

///|
/// The ids of what was received, and which still have their key and some personal data.
async fn still_kept(
  driver : &@driver.DatabaseDriver,
) -> Array[(String, Bool, Int64)] {
  driver
  .query(
    "SELECT r.\"id\", r.\"their_key\", (SELECT COUNT(*) FROM \"_Personal_\" p WHERE p.\"of\" = 'Received' AND p.\"of_id\" = r.\"id\") FROM \"_Received_\" r ORDER BY r.\"id\"",
    [],
  )
  .map(row => {
    match row.values {
      [Text(id), key, Int(n)] => (id, key is Text(_), n)
      _ => ("?", false, -1L)
    }
  })
}

///|
async fn received_and_never_done(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = opened(driver, told_of())
  let post = a_post("b1", "u1", "a body")
  assert_eq(
    outcome(
      landed(driver, tables, event("e1"), [
        born("Person", "u1", a_person("Ann")),
        born("Person", "u2", a_person("Bob")),
        born("Board", "b1", a_board("news", 0L)),
        born("Post", "p1", post),
      ]),
    ),
    "done",
  )
  let keeps = async fn(r : Received) {
    within(driver, tx => keep(tx, tables, r))
  }
  let ends = async fn(id : String, how : Conclusion) {
    within(driver, tx => conclude(tx, tables, id, how, at=4L))
  }
  for one in [("r1", "u1"), ("r2", "u1"), ("r3", "u2")] {
    assert_eq(keeps(a_telling(one.0, one.1, "name of \{one.0}")), New)
  }
  ends("r2", Refused({ code: "no", status: 409, }))
  // The other side says why it has failed, and may well name whom it was sent about.
  let failure : Received = {
    id: "r4",
    cause: Failed("Print"),
    host: Some(key("Post", "p1")),
    their_key: Some("k"),
    at: 2L,
    by: [],
    cells: { "code": Text("no"), "message": Text("Ann is not known") },
  }
  assert_eq(keeps(failure), New)
  assert_eq(within(driver, tx => of_nobody_yet(tx, tables)), Map([]))
  assert_eq(
    outcome(
      landed(driver, tables, event("e2"), [], erased=[
        { kind: "Person", id: "u1", },
      ]),
    ),
    "done",
  )
  assert_eq(still_kept(driver), [
    ("r1", false, 0L),
    ("r2", false, 0L),
    ("r3", true, 2L),
    ("r4", true, 0L),
  ])
  // What comes after that is kept without what is his.
  assert_eq(keeps(a_telling("r5", "u1", "Marigold")), New)
  assert_eq(keeps({ ..failure, id: "r6", their_key: Some("k6"), }), New)
  assert_eq(still_kept(driver)[4:].to_owned(), [
    ("r5", true, 0L),
    ("r6", true, 0L),
  ])
  let all = all_text(driver, tables)
  assert_false(all.contains("Marigold"))
  assert_false(all.contains("Ann is not known"))
  assert_true(all.contains("name of r3"))
}

///|
async test "sqlite: what was received and never done goes with whom it is of" {
  on_sqlite(received_and_never_done)
}

///|
async test "postgres: what was received and never done goes with whom it is of" {
  on_postgres(received_and_never_done)
}

///|
/// Given up, what is personal goes at once. It is not mistaken for that of somebody who was erased, and
/// told again it is there again.
async fn given_up_and_told_again(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = opened(driver, told_of())
  assert_eq(
    outcome(
      landed(driver, tables, event("e1"), [
        born("Person", "u1", a_person("Ann")),
      ]),
    ),
    "done",
  )
  let r = a_telling("r1", "u1", "Marigold")
  let told = async fn(r : Received) {
    within(driver, tx => keep(tx, tables, r))
  }
  let missing = async fn() {
    let out = within(driver, tx => told_otherwise(tx, tables, "r1"))
    out.sort()
    out
  }
  assert_eq(told(r), New)
  assert_eq(missing(), [])
  within(driver, tx => conclude(tx, tables, "r1", GaveUp, at=4L))
  assert_false(all_text(driver, tables).contains("Marigold"))
  assert_eq(missing(), ["to", "why"])
  assert_eq(told({ ..r, id: "r2", }), Same("r1", Some(GaveUp)))
  assert_eq(missing(), [])
  assert_eq(
    within(driver, tx => received(tx, tables, "r1")).map(r => r.cells),
    Some(r.cells),
  )
  // Whom it is of is known again, too.
  assert_eq(
    outcome(
      landed(driver, tables, event("e2"), [], erased=[
        { kind: "Person", id: "u1", },
      ]),
    ),
    "done",
  )
  assert_false(all_text(driver, tables).contains("Marigold"))
  // Of somebody who was erased nothing is missing: it is known to be gone.
  assert_eq(missing(), [])
}

///|
async test "sqlite: what was given up and is told again is whole again" {
  on_sqlite(given_up_and_told_again)
}

///|
async test "postgres: what was given up and is told again is whole again" {
  on_postgres(given_up_and_told_again)
}

///|
/// A copy that is not there and one that was erased are two, and another comes after either.
async fn none_and_erased(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = opened(driver, house())
  let last = async fn() {
    stored_in(driver, tables, "House", "h1").cells["last"]
  }
  let turns = async fn(id : String, was : @plan.Value, now : @plan.Value) {
    assert_eq(
      outcome(
        landed(driver, tables, event(id), [
          changed("House", "h1", { "last": was }, { "last": now }),
        ]),
      ),
      "done",
    )
    assert_eq(last(), now)
  }
  assert_eq(
    outcome(
      landed(driver, tables, event("e1"), [
        born("House", "h1", { "last": Null }),
      ]),
    ),
    "done",
  )
  assert_eq(last(), Null)
  turns("e2", Null, Text("a word"))
  turns("e3", Text("a word"), Gone)
  turns("e4", Gone, Text("another"))
  turns("e5", Text("another"), Gone)
  turns("e6", Gone, Null)
}

///|
async test "sqlite: a copy that was erased is not one that never was" {
  on_sqlite(none_and_erased)
}

///|
async test "postgres: a copy that was erased is not one that never was" {
  on_postgres(none_and_erased)
}

///|
/// Whoever is erased takes the key of a report with him, too, where nothing came of it and its content
/// went long before.
async fn the_key_of_what_ended(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = opened(driver, told_of())
  assert_eq(
    outcome(
      landed(driver, tables, event("e1"), [
        born("Person", "u1", a_person("Ann")),
        born("Person", "u2", a_person("Bob")),
      ]),
    ),
    "done",
  )
  for
    one in [
      ("r1", "u1", GaveUp),
      ("r2", "u1", Closed("told him")),
      ("r3", "u2", GaveUp),
    ] {
    let (id, whom, how) : (String, String, Conclusion) = one
    let r = a_telling(id, whom, "name of \{id}")
    assert_eq(within(driver, tx => keep(tx, tables, r)), New)
    within(driver, tx => conclude(tx, tables, id, how, at=4L))
  }
  let keys = async fn() { still_kept(driver).map(r => r.1) }
  assert_false(all_text(driver, tables).contains("name of"))
  assert_eq(keys(), [true, true, true])
  assert_eq(within(driver, tx => of_nobody_yet(tx, tables)), {})
  assert_eq(
    outcome(
      landed(driver, tables, event("e2"), [], erased=[
        { kind: "Person", id: "u1", },
      ]),
    ),
    "done",
  )
  assert_eq(keys(), [false, false, true])
}

///|
async test "sqlite: the key of what was given up goes with whom it is of" {
  on_sqlite(the_key_of_what_ended)
}

///|
async test "postgres: the key of what was given up goes with whom it is of" {
  on_postgres(the_key_of_what_ended)
}

///|
/// Letters of him that were refused and are not known by what is his: the statements that clear them are
/// as many for one as for two hundred.
async fn cleared_at_once(driver : &@driver.DatabaseDriver) -> Unit {
  let told = told_of()
  let tables = opened(driver, {
    ..told,
    asks: told.asks.map(a => {
      ..a,
      once: Some(Reported(["nr"], sent_as=[])),
      items: [item("nr", Int), ..a.items],
    }),
  })
  let asked = async fn(n : Int32) {
    let who = "u\{n}"
    assert_eq(
      outcome(
        landed(driver, tables, event("b\{n}"), [
          born("Person", who, a_person("Ann the \{n}th")),
        ]),
      ),
      "done",
    )
    within(driver, async fn(tx) {
      for i in 0..<n {
        let r = a_telling("r\{n}_\{i}", who, "Marigold")
        let cells = r.cells.copy()
        cells["nr"] = Int(i.to_int64())
        ignore(keep(tx, tables, { ..r, cells, }))
        conclude(tx, tables, r.id, Refused({ code: "no", status: 409, }), at=4L)
      }
    })
    let asked = []
    within(driver, tx => {
      let watched : &@driver.TransactionConn = { tx, asked, }
      Writer::{ tables, tx: watched, }.erase(
        [{ kind: "Person", id: who, }],
        "e",
      )
    })
    assert_false(all_text(driver, tables).contains("Marigold"))
    asked.length()
  }
  let one = asked(1)
  assert_true(one <= 4, msg="\{one}")
  assert_eq(asked(200), one)
}

///|
async test "sqlite: what is his is cleared by as many statements for one letter as for many" {
  on_sqlite(cleared_at_once)
}

///|
async test "postgres: what is his is cleared by as many statements for one letter as for many" {
  on_postgres(cleared_at_once)
}
