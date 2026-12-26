// What must hold of a database whoever opens it and whatever is landed in it, one test for each of
// the errors an engine has made once.

///|
/// Why this is refused; `open` where it is not.
async fn opening(
  driver : &@driver.DatabaseDriver,
  program : @plan.Program,
) -> String {
  try
    Tables::new(program, driver.dialect()).open_in(
      @kernel.Cap::mint(),
      driver,
      false,
    )
  catch {
    Broken(why) => why
    err => raise err
  } noraise {
    _ => "open"
  }
}

///|
/// A column of a plan that is written out.
fn col(
  name : String,
  ty : @plan.TypePlan,
  how~ : @plan.How = Mutable,
  owners~ : Array[@plan.OwnerPlan] = [],
) -> @plan.ColumnPlan {
  { name, ty, how, owners, group: None, }
}

///|
fn owned_by(entity : String, via : String, to : String) -> @plan.OwnerPlan {
  {
    path: { from: entity, hops: [], column: via, ty: Id(to), },
    to,
    shared: false,
    once: false,
  }
}

///|
/// A program of these entities, under this fingerprint.
fn plain_program(
  fingerprint : String,
  entities : Array[(String, Array[@plan.ColumnPlan])],
) -> @plan.Program {
  {
    ..@plan.Program::empty(),
    fingerprint,
    entities: entities.map(e => @plan.EntityPlan::{ name: e.0, columns: e.1, }),
  }
}

///|
/// How the database looks, and everything in it.
async fn whole_of(driver : &@driver.DatabaseDriver) -> String {
  let lines = within(driver, tx => live_lines(tx))
  let out = []
  let names = lines.keys().collect()
  names.sort()
  for name in names {
    out.push("\{name}: \{lines[name].join("; ")}")
    for row in driver.query("SELECT * FROM \"\{name}\"", []) {
      out.push(@debug.to_string(row.values))
    }
  }
  out.join("\n")
}

///|
async fn all_that_is_missing(driver : &@driver.DatabaseDriver) -> Unit {
  assert_eq(opening(driver, seats()), "open")
  let damage = [
    (
      "DROP INDEX \"_Event_.once_key\"", "_Event_: is declared, and not in the database: CREATE UNIQUE INDEX \"_Event_.once_key\"",
    ),
    (
      "DROP INDEX \"Seat.Leave.due\"", "Seat: is declared, and not in the database: CREATE INDEX \"Seat.Leave.due\"",
    ),
    (
      "DROP INDEX \"Seat.key.1\"", "Seat: is declared, and not in the database: CREATE UNIQUE INDEX \"Seat.key.1\"",
    ),
    (
      "ALTER TABLE \"Seat\" DROP COLUMN \"Leave.fired\"", "Seat: is declared, and not in the database: \"Leave.fired\"",
    ),
    (
      "ALTER TABLE \"Seat\" DROP COLUMN \"at\"", "Seat: is declared, and not in the database: \"at\"",
    ),
    (
      "ALTER TABLE \"_Request_\" DROP COLUMN \"fault\"", "_Request_: is declared, and not in the database: \"fault\"",
    ),
    (
      "DROP TABLE \"_Trouble_\"", "_Trouble_: is declared, and not in the database",
    ),
    (
      "CREATE UNIQUE INDEX \"mine\" ON \"Seat\" (\"room\")", "Seat: is in the database, and not declared: CREATE UNIQUE INDEX",
    ),
    ("ALTER TABLE \"Seat\" ADD COLUMN \"more\" INTEGER", "\"more\""),
  ]
  let expected = []
  for one in damage {
    let _ = driver.execute(one.0, [])
    expected.push(one.1)
    let before = whole_of(driver)
    let told = opening(driver, seats())
    // All of them at once, and not one after the other.
    for line in expected {
      assert_true(told.contains(line), msg="\{line}\nis not in\n\{told}")
    }
    assert_eq(whole_of(driver), before)
  }
}

///|
async test "sqlite: everything that is missing is told at once, and nothing is changed" {
  on_sqlite(all_that_is_missing)
}

///|
async test "postgres: everything that is missing is told at once, and nothing is changed" {
  on_postgres(all_that_is_missing)
}

///|
async fn no_version_is_told(driver : &@driver.DatabaseDriver) -> Unit {
  assert_eq(opening(driver, seats()), "open")
  let _ = driver.execute("DELETE FROM \"_Engine_\"", [])
  let before = whole_of(driver)
  assert_eq(
    opening(driver, seats()),
    "the database does not tell whether it is one for tests",
  )
  assert_eq(whole_of(driver), before)
}

///|
async test "sqlite: a database that does not tell whose it is is refused" {
  on_sqlite(no_version_is_told)
}

///|
async test "postgres: a database that does not tell whose it is is refused" {
  on_postgres(no_version_is_told)
}

///|
async test "postgres: an index that was not finished is told" {
  on_postgres(async fn(driver) {
    assert_eq(opening(driver, seats()), "open")
    // As one is left behind that was made while others went on writing, and failed.
    let _ = driver.execute(
      "UPDATE pg_index SET indisvalid = false WHERE indexrelid = '\"Seat.key.1\"'::regclass",
      [],
    )
    let told = opening(driver, seats())
    assert_true(told.contains("\"Seat.key.1\""), msg=told)
    assert_true(told.contains("INVALID"), msg=told)
    // A column that is in the order of a language.
    let _ = driver.execute(
      "ALTER TABLE \"Seat\" ALTER COLUMN \"other\" TYPE text COLLATE \"default\"",
      [],
    )
    let told = opening(driver, seats())
    assert_true(
      told.contains(
        "Seat: is in the database, and not declared: \"other\" text COLLATE \"default\"",
      ),
      msg=told,
    )
  })
}

///|
async fn keys_the_other_way_round(driver : &@driver.DatabaseDriver) -> Unit {
  let program = (keys : Array[@plan.KeyPlan]) => {
    let out : @plan.Program = { ..seats(), limits: [limits("Seat", keys)], }
    out
  }
  let (room, phone) = (
    key_of(["room", "place"], "seat_taken"),
    key_of(["phone"], "phone_taken"),
  )
  assert_eq(opening(driver, program([room, phone])), "open")
  let told = opening(driver, program([phone, room]))
  assert_true(told.contains("\"Seat.key.0\""), msg=told)
  assert_true(told.contains("\"Seat.key.1\""), msg=told)
  assert_eq(opening(driver, program([room, phone])), "open")
}

///|
async test "sqlite: two keys that have changed places are no longer those that are declared" {
  on_sqlite(keys_the_other_way_round)
}

///|
async test "postgres: two keys that have changed places are no longer those that are declared" {
  on_postgres(keys_the_other_way_round)
}

///|
/// PostgreSQL keeps a condition in words of its own.
async fn conditions_come_back(driver : &@driver.DatabaseDriver) -> Unit {
  let odd = ["it's", "a \"b\"", "9223372036854775807", "a, b", "\u{5F00}"]
  let state : @plan.How = State({
    all: [..odd, "over"],
    born: odd,
    next: [],
    erases: [],
    said_erases: false,
  })
  let program : @plan.Program = {
    ..plain_program("odd", [
      (
        "Odd",
        [
          col("mood", OneOf([..odd, "over"]), how=state),
          col("room", Text(0, 9)),
          col("at", Opt(Time)),
        ],
      ),
    ]),
    limits: [
      limits("Odd", [
        key_of(["room"], "taken", while_=("mood", odd)),
        key_of(["at"], "at_taken", while_=("mood", [odd[0]])),
      ]),
    ],
    timers: [
      {
        name: "Go",
        entity: "Odd",
        at: "at",
        while_: Apply(
          In,
          [
            Cell(Host, { from: "Odd", hops: [], column: "mood", ty: Bool, }),
            ..odd.map(s => @plan.Ast::Lit(Choice(s))),
          ],
        ),
        steps: [],
      },
    ],
  }
  for _ in 0..<3 {
    assert_eq(opening(driver, program), "open")
  }
  let tables = Tables::new(program, driver.dialect())
  let put_one = async fn(id : String, mood : String) {
    outcome(
      landed(driver, tables, event("e\{id}"), [
        born("Odd", id, { "mood": Text(mood), "room": Text("r"), "at": Null }),
      ]),
    )
  }
  assert_eq(put_one("1", odd[1]), "done")
  assert_eq(put_one("2", "over"), "done")
  assert_eq(put_one("3", odd[4]), "taken at Odd.key(room)")
}

///|
async test "sqlite: a condition with any words in it is known again" {
  on_sqlite(conditions_come_back)
}

///|
async test "postgres: a condition with any words in it is known again" {
  on_postgres(conditions_come_back)
}

///|
async test "postgres: a schema of any name, beside a neighbour who keeps what is his" {
  on_postgres(async fn(driver) {
    let tables = opened(driver, club())
    assert_eq(
      outcome(
        landed(driver, tables, event("e1"), [
          born("Person", "u1", a_person("Ann")),
        ]),
      ),
      "done",
    )
    let theirs = whole_of(driver)
    let _ = driver.execute("CREATE SCHEMA \"Our.App\"", [])
    within(driver, async fn(tx) {
      let _ = tx.execute("SET LOCAL search_path = \"Our.App\", public", [])
      assert_eq(tables.make_or_look(tx), false)
      assert_eq(tables.make_or_look(tx), true)
      let _ = tables.land_in(
        tx,
        {
          held: @hold.Held::none(tx),
          event: event("e1"),
          writes: [born("Person", "u1", a_person("Ann"))],
          personal: [],
          requests: [],
          concludes: None,
          erased: [{ kind: "Person", id: "u7", }],
          troubles: [],
          fired: [],
          births: Map([]),
        },
        every_lock,
        false,
      )
      let rows = tx.query("SELECT COUNT(*) FROM \"Our.App\".\"Person\"", [])
      assert_eq(rows.map(r => r.get_at(0)), [Some(Int(1L))])
    })
    assert_eq(whole_of(driver), theirs)
  })
}

///|
/// The last thing that is made has its name taken: what was made before it goes, too.
async fn half_a_database(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = Tables::new(seats(), driver.dialect())
  let last = tables.statements().last().unwrap().sql
  assert_true(last.contains("\"Seat.Leave.due\""), msg=last)
  let count = async fn() {
    driver.query(
      match driver.dialect() {
        Sqlite => "SELECT COUNT(*) FROM sqlite_master"
        Postgres =>
          "SELECT COUNT(*) FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE n.nspname = current_schema()"
      },
      [],
    )[0].get_at(0)
  }
  let before = count()
  for
    taken in [
      (
        "TABLE \"other\" (\"a\" bigint)", "INDEX \"Seat.Leave.due\" ON \"other\" (\"a\")",
      ),
      ("VIEW \"Seat\" AS SELECT 1 AS a", ""),
    ] {
    let _ = driver.execute("CREATE \{taken.0}", [])
    if taken.1 != "" {
      let _ = driver.execute("CREATE \{taken.1}", [])
    }
    let there = count()
    let told = opening(driver, seats())
    assert_true(told.contains("already"), msg=told)
    assert_true(told.contains("Seat"), msg=told)
    assert_eq(count(), there)
    let _ = driver.execute(
      if taken.1 == "" {
        "DROP VIEW \"Seat\""
      } else {
        "DROP TABLE \"other\""
      },
      [],
    )
  }
  assert_eq(count(), before)
  assert_eq(opening(driver, seats()), "open")
  assert_eq(opening(driver, seats()), "open")
}

///|
async test "sqlite: tables are made all together or not at all" {
  on_sqlite(half_a_database)
}

///|
async test "postgres: tables are made all together or not at all" {
  on_postgres(half_a_database)
}

///|
async test "sqlite: two connections open an empty file at once, and each holds the references" {
  // Among what is built, so that no other checkout has the same.
  let path = "_build/axiom_test_land.db"
  let drivers : Array[&@driver.DatabaseDriver] = [
    @driver.SqliteDriver::open(path),
    @driver.SqliteDriver::open(path),
  ]
  // Whatever an earlier run has left.
  for t in tables_of(club()) {
    let _ = drivers[0].execute("DROP TABLE IF EXISTS \"\{t.name}\"", [])
  }
  for p in kernel_plans {
    let _ = drivers[0].execute(
      "DROP TABLE IF EXISTS \{@names.kernel_table(p.table)}",
      [],
    )
  }
  let said : Array[String] = []
  @async.with_task_group(fn(group) {
    for driver in drivers {
      group.spawn_bg(async fn() { said.push(opening(driver, club())) })
    }
  })
  assert_eq(said, ["open", "open"])
  // After an error, and on a connection made anew, too.
  for driver in [..drivers, @driver.SqliteDriver::open(path)] {
    for _ in 0..<2 {
      let told = try
        within(driver, tx => {
          ignore(
            tx.execute(
              "INSERT INTO \"Post\" (\"id\", \"_version\", \"_event\", \"board\", \"by\", \"body\", \"nr\") VALUES ('p1', 1, 'e0', 'b9', 'u9', 'x', 1)",
              [],
            ),
          )
        })
      catch {
        @driver.DriverError::ForeignKeyViolation(..) => "refused"
        err => raise err
      } noraise {
        _ => "written"
      }
      assert_eq(told, "refused")
    }
    assert_eq(count_of(driver, "\"Post\""), 0L)
    driver.close()
  }
}

///|
/// A column that looks the same in the database and means something else.
async fn meant_another_way(driver : &@driver.DatabaseDriver) -> Unit {
  let with_ = (fingerprint : String, ty : @plan.TypePlan) => {
    plain_program(fingerprint, [("Bill", [col("sum", ty), col("nr", Int)])])
  }
  let types : Array[(@plan.TypePlan, String)] = [
    (Decimal(12, 2), "number with 2 digits after the point"),
    (Decimal(12, 0), "whole number"),
    (Decimal(12, 4), "number with 4 digits after the point"),
    (Span, "length of time"),
    (Time, "moment"),
  ]
  let mut before = 0
  assert_eq(opening(driver, with_("v0", types[0].0)), "open")
  for i, one in types {
    if i != before {
      let looks = whole_of(driver)
      // Whether or not the version says that it is another.
      for fingerprint in ["v\{before}", "v\{i}"] {
        assert_eq(
          opening(driver, with_(fingerprint, one.0)),
          "the tables in the database are not those that are declared:\nBill.sum: has a \{types[before].1} in the database, and is declared as a \{one.1}",
        )
      }
      assert_eq(whole_of(driver), looks)
      let _ = driver.execute("DROP TABLE \"Bill\"", [])
      for p in kernel_plans {
        let _ = driver.execute("DROP TABLE \{@names.kernel_table(p.table)}", [])
      }
      assert_eq(opening(driver, with_("v\{i}", one.0)), "open")
      before = i
    }
  }
}

///|
async test "sqlite: a column that means something else is not opened" {
  on_sqlite(meant_another_way)
}

///|
async test "postgres: a column that means something else is not opened" {
  on_postgres(meant_another_way)
}

///|
/// What is marked, and what is not a change.
async fn marked_another_way(driver : &@driver.DatabaseDriver) -> Unit {
  let words : @plan.TypePlan = Text(0, 9)
  let with_ = (
    fingerprint : String,
    ty : @plan.TypePlan,
    owner : String,
    formula : @plan.FormulaPlan,
    why : String,
  ) => {
    let program : @plan.Program = {
      ..plain_program(fingerprint, [
        ("Human", []),
        (
          "Note",
          [
            col("by", Id("Human"), how=Link),
            col("to", Points("Human", why)),
            col(
              "words",
              ty,
              owners=if ty.personal() {
                [owned_by("Note", owner, "Human")]
              } else {
                []
              },
            ),
            col("hearts", Int, how=Derived),
          ],
        ),
        (
          "Heart",
          [col("note", Id("Note"), how=Link), col("size", Int), col("nr", Int)],
        ),
      ]),
      derived: [
        {
          entity: "Note",
          column: "hearts",
          formula,
          source: "Heart",
          by: "note",
          where_: Lit(Bool(true)),
        },
      ],
    }
    program
  }
  let of_heart = (column : String, why : String) => {
    @plan.Ast::Cell(Line, {
      from: "Heart",
      hops: [],
      column,
      ty: NotPersonal(Int, why),
    })
  }
  let size : @plan.FormulaPlan = Sum(of_heart("size", "one"))
  let his : @plan.TypePlan = Personal(words, false)
  assert_eq(opening(driver, with_("v1", his, "by", size, "moves")), "open")
  let tables = Tables::new(
    with_("v1", his, "by", size, "moves"),
    driver.dialect(),
  )
  assert_eq(
    outcome(
      landed(driver, tables, event("e1"), [
        born("Human", "u1", {}),
        born("Human", "u2", {}),
        born("Note", "n1", {
          "by": Text("u1"),
          "to": Text("u2"),
          "words": Text("hello"),
          "hearts": Int(0L),
        }),
      ]),
    ),
    "done",
  )
  let refused = async fn(
    ty : @plan.TypePlan,
    formula : @plan.FormulaPlan,
    line : String,
  ) {
    let told = opening(driver, with_("v2", ty, "by", formula, "moves"))
    assert_true(told.contains(line), msg=told)
  }
  refused(words, size, "Note")
  refused(
    Secret(his),
    size,
    "Note.words: has a personal text in the database, and is declared as a secret personal text",
  )
  refused(his, Count, "Note.hearts: is worked out in another way")
  refused(
    his,
    Sum(of_heart("nr", "one")),
    "Note.hearts: is worked out in another way",
  )
  // Longer, or for another reason, is no other meaning.
  assert_eq(
    opening(
      driver,
      with_(
        "v3",
        Personal(Text(1, 99), true),
        "by",
        Sum(of_heart("size", "two")),
        "goes",
      ),
    ),
    "open",
  )
  // Whoever was erased before was erased by whose it was then.
  let told = opening(driver, with_("v4", his, "to", size, "moves"))
  assert_true(
    told.contains(
      "Note.words: is of the Human at by in the database, and is declared to be of the Human at to",
    ),
    msg=told,
  )
}

///|
async test "sqlite: a column that is marked or worked out otherwise is not opened" {
  on_sqlite(marked_another_way)
}

///|
async test "postgres: a column that is marked or worked out otherwise is not opened" {
  on_postgres(marked_another_way)
}

///|
/// JSON as deep as it may be is read again wherever the kernel keeps it.
async fn as_deep_as_may_be(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = opened(
    driver,
    plain_program("deep", [("Deep", [col("raw", Json)])]),
  )
  let most = @text.MAX_JSON_DEPTH
  let nested = (n : Int32) => "[".repeat(n) + "]".repeat(n)
  let raw : @plan.Value = Text(nested(most))
  assert_eq(
    outcome(
      landed(
        driver,
        tables,
        { ..event("e1"), payload: { "raw": raw }, once_key: Some("k"), },
        [born("Deep", "d1", { "raw": raw })],
        requests=[
          {
            process: "Any",
            host: key("Deep", "d1"),
            entry: 1,
            content: { "raw": raw },
          },
        ],
      ),
    ),
    "done",
  )
  assert_eq(stored_in(driver, tables, "Deep", "d1").cells["raw"], raw)
  let back = within(driver, tx => event_by_once(tx, tables, "k"))
  assert_eq(back.map(e => e.row.payload["raw"]), Some(raw))
  let rows = driver.query("SELECT \"content\" FROM \"_Request_\"", [])
  guard rows is [row] && row.get_at(0) is Some(Text(content)) else {
    fail("no request")
  }
  assert_eq(tables.request_content(content)["raw"], raw)
  for n in [@text.MAX_READ_JSON_DEPTH + 1, 100000] {
    assert_eq(
      outcome(
        landed(driver, tables, event("e2"), [
          born("Deep", "d2", { "raw": Text(nested(n)) }),
        ]),
      ),
      "broken: not a value of the column Deep.raw",
    )
  }
  // What was received has it in it, too.
  let program = club()
  let club = Tables::new(program, driver.dialect())
  let r = report("r1")
  r.cells["raw"] = raw
  assert_eq(within(driver, tx => keep(tx, club, r)), New)
  let back = within(driver, tx => received(tx, club, "r1"))
  assert_eq(back.map(b => b.cells["raw"]), Some(raw))
}

///|
async test "sqlite: JSON as deep as it may be is read again" {
  on_sqlite(as_deep_as_may_be)
}

///|
async test "postgres: JSON as deep as it may be is read again" {
  on_postgres(as_deep_as_may_be)
}

///|
async fn numbers_that_are_nearly_one(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = opened(
    driver,
    plain_program("near", [
      ("Raw", [col("raw", Json), col("sum", Int, how=Derived)]),
    ]),
  )
  let cells = (raw : String, sum : Int64) => {
    let out : @plan.Cells = { "raw": Text(raw), "sum": Int(sum) }
    out
  }
  let (one, other) = ("{\"n\":9007199254740992}", "{\"n\":9007199254740993}")
  let (big, most, least) = (
    9007199254740993L, 9223372036854775807L, -9223372036854775808L,
  )
  assert_eq(
    outcome(
      landed(driver, tables, event("e1"), [
        born("Raw", "a", cells(one, big)),
        born("Raw", "b", cells(one, 0L)),
      ]),
    ),
    "done",
  )
  let said : EventRow = {
    ..event("e2"),
    payload: { "raw": Text(other) },
    once_key: Some("k"),
  }
  let done = landed(driver, tables, said, [
    changed("Raw", "a", cells(one, big), { "raw": Text(other) }),
  ])
  guard done is Ok(done) else { fail(outcome(done)) }
  let back = within(driver, tx => event_by_once(tx, tables, "k"))
  assert_eq(back.map(e => e.row.payload), Some(said.payload))
  assert_eq(done.wrote.length(), 1)
  assert_eq(stored_in(driver, tables, "Raw", "a").cells["raw"], Text(other))
  let rows = driver.query(
    "SELECT \"changes\" FROM \"_Event_\" WHERE \"id\" = 'e2'",
    [],
  )
  guard rows is [row] && row.get_at(0) is Some(Text(changes)) else {
    fail("no event")
  }
  assert_true(changes.contains("9007199254740992"), msg=changes)
  assert_true(changes.contains("9007199254740993"), msg=changes)
  // Sums, up to the last number at either end.
  let mut count = 2
  let add = async fn(id : String, was : Int64, by : Int64) {
    count += 1
    let raw = if id == "a" { other } else { one }
    outcome(
      landed(driver, tables, event("e\{count}"), [
        changed("Raw", id, cells(raw, was), { "sum": Int(was + by) }, adds={
          "sum": Int(by),
        }),
      ]),
    )
  }
  let sum = async fn(id : String) {
    stored_in(driver, tables, "Raw", id).cells["sum"]
  }
  assert_eq(add("a", big, 1L), "done")
  assert_eq(sum("a"), Int(9007199254740994L))
  assert_eq(add("a", 9007199254740994L, most - 9007199254740994L), "done")
  assert_eq(sum("a"), Int(most))
  assert_eq(add("b", 0L, least), "done")
  assert_eq(sum("b"), Int(least))
  let beyond = "broken: Raw.sum goes beyond the largest number that can be kept"
  assert_eq((add("a", most, 1L), add("b", least, -1L)), (beyond, beyond))
  assert_eq((sum("a"), sum("b")), (Int(most), Int(least)))
}

///|
async test "sqlite: numbers that a floating point number takes for one are two" {
  on_sqlite(numbers_that_are_nearly_one)
}

///|
async test "postgres: numbers that a floating point number takes for one are two" {
  on_postgres(numbers_that_are_nearly_one)
}

///|
/// Two entities, two columns, two keys and two timers whose names are the same for long.
async fn long_names(driver : &@driver.DatabaseDriver) -> Unit {
  let long = "a".repeat(63)
  let entity = (name : String) => {
    (
      name,
      [
        col(long + "b", Opt(Text(0, 9))),
        col(long + "c", Opt(Text(0, 9))),
        col("at", Opt(Time)),
      ],
    )
  }
  let program : @plan.Program = {
    ..plain_program("long", [
      entity(long + "X"),
      entity(long + "Y"),
      // The same with a stroke elsewhere.
      ("A_b", [col("c", Opt(Id(long + "X")))]),
      ("A", [col("b_c", Opt(Id(long + "Y")))]),
    ]),
    limits: ["X", "Y"].map(e => {
      limits(long + e, [
        key_of([long + "b"], "b\{e}"),
        key_of([long + "c"], "c\{e}"),
      ])
    }),
    timers: ["X", "Y"]
    .map(e => {
      ["1", "2"].map(t => @plan.TimerPlan::{
        name: long + t,
        entity: long + e,
        at: "at",
        while_: Lit(Bool(true)),
        steps: [],
      })
    })
    .flatten(),
  }
  assert_eq(opening(driver, program), "open")
  assert_eq(opening(driver, program), "open")
  let tables = Tables::new(program, driver.dialect())
  let row = (b : String, c : String) => {
    let out : @plan.Cells = { "at": Int(5L) }
    out[long + "b"] = Text(b)
    out[long + "c"] = Text(c)
    out
  }
  let put_one = async fn(e : String, id : String, b : String, c : String) {
    outcome(
      landed(driver, tables, event("\{e}\{id}"), [born(long + e, id, row(b, c))]),
    )
  }
  assert_eq(put_one("X", "1", "p", "q"), "done")
  assert_eq(put_one("Y", "1", "p", "q"), "done")
  assert_eq(put_one("X", "2", "q", "p"), "done")
  assert_eq(put_one("X", "3", "p", "r"), "bX at \{long}X.key(\{long}b)")
  assert_eq(put_one("X", "3", "r", "q"), "cX at \{long}X.key(\{long}c)")
  assert_eq(stored_in(driver, tables, long + "Y", "1").cells, row("p", "q"))
  let one = key(long + "X", "1")
  assert_eq(
    outcome(
      landed(driver, tables, event("f"), [], fired=[
        { row: one, timer: long + "1", at: Some(5L), },
      ]),
    ),
    "done",
  )
  let fired = async fn(timer : String) {
    within(driver, tx => fired_at(tx, tables, timer=long + timer, row=one))
  }
  assert_eq((fired("1"), fired("2")), (Some(5L), None))
  // Each points at its own.
  let point = async fn(e : String, column : String, id : String) {
    let cells : @plan.Cells = Map([])
    cells[column] = Text(id)
    outcome(landed(driver, tables, event("p\{e}\{id}"), [born(e, id, cells)]))
  }
  assert_eq(point("A_b", "c", "2"), "done")
  assert_eq(point("A", "b_c", "2"), "not_found at A.b_c")
}

///|
async test "sqlite: names that are the same for long are two" {
  on_sqlite(long_names)
}

///|
async test "postgres: names that are the same for long are two" {
  on_postgres(long_names)
}

///|
/// Something received with a name in it that was never done: nobody knows whose it is, and that is
/// said, until somebody closes it. When it is given up it goes at once.
async fn names_of_nobody(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = opened(driver, club())
  let ends : Array[(String, Conclusion?)] = [
    ("r1", None),
    ("r2", Some(Refused({ code: "no", status: 409, }))),
    ("r3", Some(GaveUp)),
    ("r4", Some(Differs)),
  ]
  for one in ends {
    assert_eq(within(driver, tx => keep(tx, tables, report(one.0))), New)
    if one.1 is Some(how) {
      within(driver, tx => conclude(tx, tables, one.0, how, at=4L))
    }
  }
  assert_eq(
    outcome(
      landed(driver, tables, event("e1"), [], erased=[
        { kind: "Person", id: "u1", },
      ]),
    ),
    "done",
  )
  let left = async fn() {
    within(driver, tx => of_nobody_yet(tx, tables)).keys().collect()
  }
  assert_eq(left(), ["r1", "r2", "r4"])
  assert_true(all_text(driver, tables).contains("Annabel"))
  for one in ends {
    within(driver, tx => conclude(tx, tables, one.0, Closed("told"), at=5L))
  }
  assert_eq(left(), [])
  assert_false(all_text(driver, tables).contains("Annabel"))
}

///|
async test "sqlite: what was received and never done is told where somebody is erased" {
  on_sqlite(names_of_nobody)
}

///|
async test "postgres: what was received and never done is told where somebody is erased" {
  on_postgres(names_of_nobody)
}

///|
/// Somebody whose id is the name of an item and of a column, and whose words stand elsewhere, too.
async fn only_what_is_his(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = opened(driver, club())
  let (him, her) : (Owner, Owner) = (
    { kind: "Person", id: "body", },
    { kind: "Person", id: "to", },
  )
  let (his, hers) = (a_post("b1", "body", "sea"), a_post("b1", "to", "sea"))
  assert_eq(
    outcome(
      landed(
        driver,
        tables,
        {
          ..event("e1"),
          payload: { "to": Gone, "body": Gone, "said": Text("body to sea") },
          once_key: Some("k"),
        },
        [
          born("Person", "body", a_person("Sea")),
          born("Person", "to", a_person("body")),
          born("Board", "b1", a_board("body", 2L)),
          born("Post", "p1", his),
          born("Post", "p2", hers),
        ],
        personal=[
          { item: "to", value: Text("Sea"), owner: him, },
          { item: "body", value: Text("Sea"), owner: her, },
        ],
      ),
    ),
    "done",
  )
  let found = within(driver, tx => rows_of(tx, tables, him))
  assert_eq(found, [
    (key("Person", "body"), ["name"]),
    (key("Post", "p1"), ["body"]),
  ])
  let others = async fn() {
    (
      stored_in(driver, tables, "Person", "to"),
      stored_in(driver, tables, "Board", "b1"),
      stored_in(driver, tables, "Post", "p2"),
    )
  }
  let before = others()
  assert_eq(
    outcome(
      landed(
        driver,
        tables,
        event("e2"),
        [
          changed("Person", "body", a_person("Sea"), { "name": Gone }),
          changed("Post", "p1", his, { "body": Gone }),
        ],
        erased=[him],
      ),
    ),
    "done",
  )
  assert_eq(others(), before)
  guard within(driver, tx => event_by_once(tx, tables, "k")) is Some(e) else {
    fail("no event")
  }
  assert_eq(e.row.payload, {
    "to": Gone,
    "body": Text("Sea"),
    "said": Text("body to sea"),
  })
  // Nobody is a board.
  let told = try
    within(driver, tx => rows_of(tx, tables, { kind: "Board", id: "b1", }))
  catch {
    @run.Stop::Broken(why) => why
    err => raise err
  } noraise {
    _ => "found"
  }
  assert_eq(told, "nothing is ever of a Board: there is nobody to erase")
}

///|
async test "sqlite: nothing of anybody else goes with him" {
  on_sqlite(only_what_is_his)
}

///|
async test "postgres: nothing of anybody else goes with him" {
  on_postgres(only_what_is_his)
}

///|
async fn objects_of_two(driver : &@driver.DatabaseDriver) -> Unit {
  let blob : @plan.TypePlan = Opt(Personal(Blob, false))
  let tables = opened(driver, {
    ..plain_program("two", [
      ("Human", []),
      (
        "Pair",
        [
          col("a", Id("Human"), how=Link),
          col("b", Id("Human"), how=Link),
          col("of_a", blob, owners=[owned_by("Pair", "a", "Human")]),
          col("of_b", blob, owners=[owned_by("Pair", "b", "Human")]),
        ],
      ),
    ]),
    processes: club().processes,
  })
  let shelf : Shelf = { there: {}, fails: false, }
  let mut count = 0
  let mut now = 0L
  let keeping : Keeping = {
    cap: @kernel.Cap::mint(),
    driver,
    blobs: Some(shelf),
    clock: () => now,
  }
  let put_one = async fn() {
    tables.put_blob(
      keeping,
      () => {
        count += 1
        "key-number-\{count}"
      },
      None,
      "text/plain",
      b"abc",
    )
  }
  let there = async fn() {
    let _ = tables.blob_round(keeping, @run.Halt::new())
    shelf.there.keys().map(k => k[11:].to_owned()).collect()
  }
  let (one, two, three) = (put_one(), put_one(), put_one())
  let pair : @plan.Cells = {
    "a": Text("u1"),
    "b": Text("u2"),
    "of_a": one,
    "of_b": two,
  }
  assert_eq(
    outcome(
      landed(driver, tables, event("e1"), [
        born("Human", "u1", {}),
        born("Human", "u2", {}),
        born("Pair", "p", pair),
      ]),
    ),
    "done",
  )
  // Another in its place: the one before it goes.
  assert_eq(
    outcome(
      landed(driver, tables, { ..event("e2"), done_at: now, }, [
        changed("Pair", "p", pair, { "of_a": three }),
      ]),
    ),
    "done",
  )
  assert_eq(there(), ["2", "3"])
  let him : Owner = { kind: "Human", id: "u1", }
  assert_eq(within(driver, tx => rows_of(tx, tables, him)), [
    (key("Pair", "p"), ["of_a"]),
  ])
  assert_eq(
    outcome(
      landed(
        driver,
        tables,
        { ..event("e3"), done_at: now, },
        [
          changed("Pair", "p", with_cells(pair, { "of_a": three }), {
            "of_a": Gone,
          }),
        ],
        erased=[him],
      ),
    ),
    "done",
  )
  assert_eq(there(), ["2"])
  assert_eq(stored_in(driver, tables, "Pair", "p").cells["of_b"], two)
  // One that only something received has, and one that only a request has. Asked in the meantime,
  // they are asked again: nobody says when either is over.
  let (told, sent) = (put_one(), put_one())
  let r = report("r1")
  r.cells["scan"] = told
  assert_eq(within(driver, tx => keep(tx, tables, r)), New)
  assert_eq(
    outcome(
      landed(driver, tables, event("e4"), [], requests=[
        {
          process: "Print",
          host: key("Pair", "p"),
          entry: 1,
          content: { "picture": sent },
        },
      ]),
    ),
    "done",
  )
  now += Day
  assert_eq(there(), ["2", "4", "5"])
  within(driver, tx => conclude(tx, tables, "r1", Closed("told"), at=now))
  now += Day
  assert_eq(there(), ["2", "5"])
  let _ = driver.execute("UPDATE \"_Request_\" SET \"step\" = 'answered'", [])
  now += Day
  assert_eq(there(), ["2"])
  now += Day
  assert_eq(there(), ["2"])
}

///|
async test "sqlite: a large object goes with its owner alone, and when what waited is over" {
  on_sqlite(objects_of_two)
}

///|
async test "postgres: a large object goes with its owner alone, and when what waited is over" {
  on_postgres(objects_of_two)
}

///|
/// Two references to the same kind of row: whoever removes the one above has to say for each.
async fn two_references(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = opened(
    driver,
    plain_program("two", [
      ("Top", []),
      ("Low", [col("from", Id("Top"), how=Link), col("to", Opt(Id("Top")))]),
    ]),
  )
  let low = (from : String, to : @plan.Value) => {
    let out : @plan.Cells = { "from": Text(from), "to": to }
    out
  }
  assert_eq(
    outcome(
      landed(driver, tables, event("e1"), [
        born("Top", "a", {}),
        born("Top", "b", {}),
        born("Low", "1", low("a", Null)),
        born("Low", "2", low("b", Text("a"))),
      ]),
    ),
    "done",
  )
  let before = whole_of(driver)
  // Those that go with it by the one reference go; the one that has it in the other is in the way.
  assert_eq(
    outcome(
      landed(driver, tables, event("e2"), [
        removed("Top", "a", {}),
        removed("Low", "1", low("a", Null)),
      ]),
    ),
    "still_referenced at Low.to",
  )
  assert_eq(
    outcome(landed(driver, tables, event("e2"), [removed("Top", "b", {})])),
    "still_referenced at Low.from",
  )
  assert_eq(whole_of(driver), before)
  assert_eq(
    outcome(
      landed(driver, tables, event("e2"), [
        removed("Top", "a", {}),
        removed("Low", "1", low("a", Null)),
        changed("Low", "2", low("b", Text("a")), { "to": Null }),
      ]),
    ),
    "done",
  )
  assert_eq(count_of(driver, "\"Low\""), 1L)
}

///|
async test "sqlite: of two references to one kind of row each is looked at by itself" {
  on_sqlite(two_references)
}

///|
async test "postgres: of two references to one kind of row each is looked at by itself" {
  on_postgres(two_references)
}

///|
async fn three_change_places(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = opened(driver, club())
  let names = ["Ann", "Bob", "Cid"]
  assert_eq(
    outcome(
      landed(
        driver,
        tables,
        event("e1"),
        names.mapi((i, n) => born("Person", "u\{i}", a_person(n))),
      ),
    ),
    "done",
  )
  assert_eq(
    outcome(
      landed(
        driver,
        tables,
        event("e2"),
        names.mapi((i, n) => {
          changed("Person", "u\{i}", a_person(n), {
            "name": Text(names[(i + 1) % 3]),
          })
        }),
      ),
    ),
    "done",
  )
  for i in 0..<3 {
    assert_eq(
      stored_in(driver, tables, "Person", "u\{i}").cells["name"],
      Text(names[(i + 1) % 3]),
    )
  }
  assert_eq(count_of(driver, "\"Person\" WHERE \"_aside\" = 0"), 3L)
}

///|
async test "sqlite: three rows give their keys to one another" {
  on_sqlite(three_change_places)
}

///|
async test "postgres: three rows give their keys to one another" {
  on_postgres(three_change_places)
}

///|
/// More rows than a statement takes parameters.
async fn very_many_rows(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = opened(
    driver,
    plain_program("many", [
      ("Top", []),
      ("Low", [col("top", Id("Top"), how=Link)]),
    ]),
  )
  let many = 70000
  let numbers = match driver.dialect() {
    Sqlite =>
      "WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < \{many}) SELECT 'l' || i, 1, 'e0', 'a' FROM n"
    Postgres =>
      "SELECT 'l' || i, 1, 'e0', 'a' FROM generate_series(1, \{many}) AS i"
  }
  assert_eq(
    outcome(landed(driver, tables, event("e1"), [born("Top", "a", {})])),
    "done",
  )
  let _ = driver.execute(
    "INSERT INTO \"Low\" (\"id\", \"_version\", \"_event\", \"top\") \{numbers}",
    [],
  )
  let low : @plan.Cells = { "top": Text("a") }
  let writes = [removed("Top", "a", {})]
  for i in 1..<many {
    writes.push(removed("Low", "l\{i}", low))
  }
  // One is forgotten.
  assert_eq(
    outcome(landed(driver, tables, event("e2"), writes)),
    "still_referenced at Low.top",
  )
  assert_eq(count_of(driver, "\"Low\""), many.to_int64())
  writes.push(removed("Low", "l\{many}", low))
  assert_eq(outcome(landed(driver, tables, event("e2"), writes)), "done")
  assert_eq(count_of(driver, "\"Low\""), 0L)
}

///|
async test "sqlite: a row goes with seventy thousand others" {
  on_sqlite(very_many_rows)
}

///|
async test "postgres: a row goes with seventy thousand others" {
  on_postgres(very_many_rows)
}

///|
async test "sqlite: a request does not keep what is somebody's" {
  on_sqlite(async fn(driver) {
    let program = club()
    let sent = (name : String, ty : @plan.TypePlan) => @plan.SentPlan::{
      name,
      ty,
      value: Lit(NoValue),
      anew: None,
    }
    let tables = opened(driver, {
      ..program,
      processes: [
        {
          ..program.processes[0],
          sends: [
            sent("nr", Int),
            sent("to", Opt(Personal(Text(0, 9), false))),
            sent("code", Secret(Text(0, 9))),
          ],
        },
      ],
    })
    let ask = async fn(id : String, content : @plan.Cells) {
      outcome(
        landed(driver, tables, event(id), [], requests=[
          { process: "Print", host: key("Post", "p1"), entry: 1, content, },
        ]),
      )
    }
    for name in ["to", "code"] {
      let content : @plan.Cells = { "nr": Int(1L) }
      content[name] = Text("Ann")
      assert_eq(
        ask("e1", content),
        "broken: a request of Print would keep \{name}, which is personal data or a secret",
      )
    }
    assert_eq(ask("e1", { "nr": Int(1L) }), "done")
  })
}

///|
/// Whatever makes a group, each has numbers of its own; and a group nobody has counted goes on after
/// the rows that are there.
async fn groups_are_counted_apart(driver : &@driver.DatabaseDriver) -> Unit {
  let columns = [
    col("a", Text(0, 9)),
    col("b", Text(0, 9)),
    col("may", Opt(Text(0, 9))),
    col("big", Int),
    col("raw", Json),
    col("nr", Int),
    col("by_may", Int),
    col("by_big", Int),
    col("by_raw", Int),
    col("by_may_too", Int),
  ]
  let sequences = [
    ("nr", ["a", "b"]),
    ("by_may", ["may"]),
    ("by_may_too", ["may"]),
    ("by_big", ["big"]),
    ("by_raw", ["raw"]),
  ]
  let tables = opened(driver, {
    ..plain_program("counted", [("One", columns), ("Two", columns)]),
    limits: ["One", "Two"].map(e => {
      let out : @plan.LimitsPlan = { ..limits(e, []), sequences, }
      out
    }),
  })
  let next = async fn(entity : String, column : String, within_ : @plan.Cells) {
    within(driver, tx => {
      next_number(@hold.Held::none(tx), tables, entity, column, within_)
    })
  }
  let two = (a : String, b : String) => {
    let out : @plan.Cells = { "a": Text(a), "b": Text(b) }
    out
  }
  // Where one value ends and the next begins.
  assert_eq(next("One", "nr", two("a:b", "c")), 1L)
  assert_eq(next("One", "nr", two("a", "b:c")), 1L)
  assert_eq(next("One", "nr", two("a:b", "c")), 2L)
  // There may be personal data in it.
  assert_false(all_text(driver, tables).contains("a:b"))
  // The same group of another column, and of another entity.
  let none : @plan.Cells = { "may": Null }
  assert_eq(next("One", "by_may", none), 1L)
  assert_eq(next("One", "by_may", none), 2L)
  assert_eq(next("One", "by_may_too", none), 1L)
  assert_eq(next("Two", "by_may", none), 1L)
  // None is a group, and none of the words that say so.
  for word in ["", "null", "n;"] {
    assert_eq(next("One", "by_may", { "may": Text(word) }), 1L)
  }
  assert_eq(next("One", "by_may", none), 3L)
  for n in [9007199254740992L, 9007199254740993L] {
    assert_eq(next("One", "by_big", { "big": Int(n) }), 1L)
    assert_eq(next("One", "by_raw", { "raw": Text("{\"n\":\{n}}") }), 1L)
  }
  // Rows that are there, and no count of them.
  let row = (id : String, may : @plan.Value, n : Int64) => {
    born("One", id, {
      "a": Text("x"),
      "b": Text("y"),
      "may": may,
      "big": Int(7L),
      "raw": Text("[7]"),
      "nr": Int(n),
      "by_may": Int(n),
      "by_big": Int(n),
      "by_raw": Int(n),
      "by_may_too": Int(n),
    })
  }
  assert_eq(
    outcome(
      landed(driver, tables, event("e1"), [
        row("1", Null, 5L),
        row("2", Text("m"), 9L),
      ]),
    ),
    "done",
  )
  let _ = driver.execute("DELETE FROM \"_Number_\"", [])
  assert_eq(next("One", "nr", two("x", "y")), 10L)
  assert_eq(next("One", "nr", two("x", "y")), 11L)
  assert_eq(next("One", "nr", two("x", "z")), 1L)
  assert_eq(next("One", "by_may", none), 6L)
  assert_eq(next("One", "by_may", { "may": Text("m") }), 10L)
  assert_eq(next("One", "by_big", { "big": Int(7L) }), 10L)
  assert_eq(next("One", "by_raw", { "raw": Text("[7]") }), 10L)
  assert_eq(next("Two", "nr", two("x", "y")), 1L)
}

///|
async test "sqlite: each group is counted by itself, and after the rows that are there" {
  on_sqlite(groups_are_counted_apart)
}

///|
async test "postgres: each group is counted by itself, and after the rows that are there" {
  on_postgres(groups_are_counted_apart)
}

///|
/// Two keys on the same column, among states that differ in the last digit of a large number.
async fn keys_among_nearly_the_same(driver : &@driver.DatabaseDriver) -> Unit {
  let (one, other) = ("9007199254740992", "9007199254740993")
  let program = (first : String, second : String) => {
    let state : @plan.How = State({
      all: [one, other],
      born: [one, other],
      next: [],
      erases: [],
      said_erases: false,
    })
    let out : @plan.Program = {
      ..plain_program("near", [
        (
          "Seat",
          [col("mood", OneOf([one, other]), how=state), col("room", Text(0, 9))],
        ),
      ]),
      limits: [
        limits("Seat", [
          key_of(["room"], "one_taken", while_=("mood", [first])),
          key_of(["room"], "other_taken", while_=("mood", [second])),
        ]),
      ],
    }
    out
  }
  let tables = opened(driver, program(one, other))
  let put_one = async fn(id : String, mood : String) {
    outcome(
      landed(driver, tables, event("e\{id}"), [
        born("Seat", id, { "mood": Text(mood), "room": Text("r") }),
      ]),
    )
  }
  assert_eq(put_one("1", one), "done")
  assert_eq(put_one("2", other), "done")
  assert_eq(put_one("3", one), "one_taken at Seat.key(room)")
  assert_eq(put_one("3", other), "other_taken at Seat.key(room)")
  assert_eq(opening(driver, program(one, other)), "open")
  let told = opening(driver, program(one, one))
  assert_true(told.contains("\"Seat.key.1\""), msg=told)
  assert_false(told.contains("\"Seat.key.0\""), msg=told)
}

///|
async test "sqlite: two conditions that differ in one digit are two" {
  on_sqlite(keys_among_nearly_the_same)
}

///|
async test "postgres: two conditions that differ in one digit are two" {
  on_postgres(keys_among_nearly_the_same)
}

///|
/// The same group of columns in two tables: whoever is erased is found in both.
async fn a_group_in_two_tables(driver : &@driver.DatabaseDriver) -> Unit {
  let address = (entity : String) => {
    ["address_street", "address_town"].map(name => @plan.ColumnPlan::{
      ..col(name, Personal(Text(0, 9), false), owners=[
        owned_by(entity, "by", "Human"),
      ]),
      group: Some(("address", "Address")),
    })
  }
  let tables = opened(
    driver,
    plain_program("group", [
      ("Human", []),
      ("Order", [col("by", Id("Human"), how=Link), ..address("Order")]),
      ("Invoice", [col("by", Id("Human"), how=Link), ..address("Invoice")]),
    ]),
  )
  let cells = (who : String) => {
    let out : @plan.Cells = {
      "by": Text(who),
      "address_street": Text("Elm \{who}"),
      "address_town": Text("Rye \{who}"),
    }
    out
  }
  assert_eq(
    outcome(
      landed(driver, tables, event("e1"), [
        born("Human", "u1", {}),
        born("Human", "u2", {}),
        born("Order", "o1", cells("u1")),
        born("Order", "o2", cells("u2")),
        born("Invoice", "i1", cells("u1")),
      ]),
    ),
    "done",
  )
  let him : Owner = { kind: "Human", id: "u1", }
  let found = within(driver, tx => rows_of(tx, tables, him))
  let both = ["address_street", "address_town"]
  assert_eq(found, [(key("Invoice", "i1"), both), (key("Order", "o1"), both)])
  assert_eq(
    outcome(
      landed(
        driver,
        tables,
        event("e2"),
        found.map(f => {
          changed(f.0.entity, f.0.id, cells("u1"), {
            "address_street": Gone,
            "address_town": Gone,
          })
        }),
        erased=[him],
      ),
    ),
    "done",
  )
  let all = all_text(driver, tables)
  assert_false(all.contains("Elm u1") || all.contains("Rye u1"))
  assert_true(all.contains("Elm u2") && all.contains("Rye u2"))
}

///|
async test "sqlite: a group of columns in two tables goes from both" {
  on_sqlite(a_group_in_two_tables)
}

///|
async test "postgres: a group of columns in two tables goes from both" {
  on_postgres(a_group_in_two_tables)
}

///|
/// A shelf that will not let go of one of them.
priv struct Stuck {
  there : Map[String, Bytes]
  stuck : String
}

///|
impl @run.BlobStore for Stuck with fn put(self, key, body) {
  self.there[key] = body
}

///|
impl @run.BlobStore for Stuck with fn get(self, key) {
  self.there.get(key)
}

///|
impl @run.BlobStore for Stuck with fn delete(self, key) {
  if key == self.stuck {
    raise Failure("the shelf")
  }
  self.there.remove(key)
}

///|
/// The version before this one still goes round, and does not know of a column that has an object.
async fn the_old_one_cleans_up(driver : &@driver.DatabaseDriver) -> Unit {
  let old_program = plain_program("v1", [("Thing", [])])
  let new_program = plain_program("v2", [
    ("Thing", []),
    ("Album", [col("photo", Opt(Blob))]),
  ])
  let new = opened(driver, new_program)
  let old = Tables::new(old_program, driver.dialect())
  let shelf : Stuck = { there: {}, stuck: "number-2", }
  let mut count = 0
  let mut now = 0L
  let keeping : Keeping = {
    cap: @kernel.Cap::mint(),
    driver,
    blobs: Some(shelf),
    clock: () => now,
  }
  let put_one = async fn() {
    new.put_blob(
      keeping,
      () => {
        count += 1
        "number-\{count}"
      },
      None,
      "text/plain",
      b"abc",
    )
  }
  let kept = put_one()
  assert_eq(
    outcome(
      landed(driver, new, event("e1"), [born("Album", "a", { "photo": kept })]),
    ),
    "done",
  )
  now += Day
  let told = try old.blob_round(keeping, @run.Halt::new()) catch {
    @run.Stop::Outdated => "outdated"
    err => raise err
  } noraise {
    _ => "went round"
  }
  assert_eq(told, "outdated")
  assert_eq(new.blob_round(keeping, @run.Halt::new()).did, 0)
  assert_eq(new.blob_body(keeping, "number-1"), Some(b"abc"))
  // One the store will not let go of does not stop the others.
  for _ in 0..<3 {
    let _ = put_one()
  }
  now += Day
  assert_eq(new.blob_round(keeping, @run.Halt::new()), {
    did: 2,
    more: false,
    next_at: Some(now + Soon),
  })
  assert_eq(shelf.there.keys().collect(), ["number-1", "number-2"])
}

///|
async test "sqlite: only the current version takes objects away, and one that stays stops no other" {
  on_sqlite(the_old_one_cleans_up)
}

///|
async test "postgres: only the current version takes objects away, and one that stays stops no other" {
  on_postgres(the_old_one_cleans_up)
}

///|
/// What was received or is to be sent under one version, and read by another.
async fn read_by_another_version(driver : &@driver.DatabaseDriver) -> Unit {
  let process = (name : String, items : Array[(String, @plan.TypePlan)]) => @plan.ProcessPlan::{
    ..club().processes[0],
    name,
    receipt: items.map(i => item(i.0, i.1)),
    sends: items.map(i => @plan.SentPlan::{
      name: i.0,
      ty: i.1,
      value: Lit(NoValue),
      anew: None,
    }),
  }
  let version = (items : Array[(String, @plan.TypePlan)]) => {
    Tables::new(
      {
        ..plain_program("v", [("Post", [])]),
        processes: [process("Pay", items), process("Pay1", items)],
      },
      driver.dialect(),
    )
  }
  let old = version([("sum", Decimal(12, 2)), ("note", Text(0, 9))])
  old.open_in(@kernel.Cap::mint(), driver, false)
  let told = (id : String, name : String, their_key : String, sum : Int64) => {
    let out : Received = {
      id,
      cause: Completed(name),
      host: None,
      their_key: Some(their_key),
      at: 1L,
      by: [],
      cells: { "sum": Int(sum), "note": Text("n") },
    }
    out
  }
  let keep_one = async fn(tables : Tables, r : Received) {
    within(driver, tx => keep(tx, tables, r))
  }
  assert_eq(keep_one(old, told("r1", "Pay", "12", 150L)), New)
  // Where the name ends and the key begins.
  assert_eq(keep_one(old, told("r2", "Pay1", "2", 7L)), New)
  assert_eq(keep_one(old, told("r3", "Pay", "12", 150L)), Same("r1", None))
  assert_eq(
    outcome(
      landed(driver, old, event("e1"), [], requests=[
        {
          process: "Pay",
          host: key("Post", "p1"),
          entry: 1,
          content: { "sum": Int(150L), "note": Text("n") },
        },
      ]),
    ),
    "done",
  )
  let rows = driver.query("SELECT \"shape\" FROM \"_Request_\"", [])
  guard rows is [row] && row.get_at(0) is Some(Text(shape)) else {
    fail("no request")
  }
  let versions : Array[(Array[(String, @plan.TypePlan)], Array[String])] = [
    ([("sum", Decimal(12, 2)), ("note", Text(0, 9))], []),
    // Wider, longer, or one more that may be missing, is read as before.
    ([("sum", Decimal(18, 2)), ("note", Text(0, 99)), ("more", Opt(Int))], []),
    ([("sum", Decimal(12, 0)), ("note", Text(0, 9))], ["sum"]),
    ([("sum", Int), ("note", Personal(Text(0, 9), false))], ["sum", "note"]),
    ([("sum", Decimal(12, 2))], ["note"]),
    ([("sum", Decimal(12, 2)), ("words", Text(0, 9))], ["note", "words"]),
  ]
  for one in versions {
    let tables = version(one.0)
    assert_eq(within(driver, tx => told_otherwise(tx, tables, "r1")), one.1)
    assert_eq(tables.request_otherwise("Pay", shape), one.1)
  }
  // The row comes into the state once more, under another version: it is as that one means it.
  let whole = version([("sum", Decimal(12, 0)), ("note", Text(0, 9))])
  assert_eq(
    outcome(
      landed(driver, whole, event("e2"), [], requests=[
        {
          process: "Pay",
          host: key("Post", "p1"),
          entry: 2,
          content: { "sum": Int(2L), "note": Text("n") },
        },
      ]),
    ),
    "done",
  )
  let rows = driver.query("SELECT \"shape\" FROM \"_Request_\"", [])
  guard rows is [row] && row.get_at(0) is Some(Text(anew)) else {
    fail("no request")
  }
  assert_eq(whole.request_otherwise("Pay", anew), [])
  assert_eq(old.request_otherwise("Pay", anew), ["sum"])
  // A hundred and fifty is not one and a half.
  let new = version([("sum", Decimal(12, 0)), ("note", Text(0, 9))])
  assert_eq(keep_one(new, told("r4", "Pay", "12", 150L)), Other("r1"))
}

///|
async test "sqlite: what was put down tells what it meant then" {
  on_sqlite(read_by_another_version)
}

///|
async test "postgres: what was put down tells what it meant then" {
  on_postgres(read_by_another_version)
}

///|
/// A trigger somebody has made may write something else than the kernel has, and nobody would see it.
async fn a_trigger_of_somebody(driver : &@driver.DatabaseDriver) -> Unit {
  let program = plain_program("v1", [("Human", [col("nr", Int)])])
  assert_eq(opening(driver, program), "open")
  let pg = driver.dialect() is Postgres
  let run = async fn(sql : String) { ignore(driver.execute(sql, [])) }
  if pg {
    run(
      "CREATE FUNCTION one_more() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN NEW.nr := NEW.nr + 1; RETURN NEW; END'",
    )
  }
  let of_table = async fn(name : String, table : String) {
    run(
      if pg {
        "CREATE TRIGGER \"\{name}\" BEFORE UPDATE ON \"\{table}\" FOR EACH ROW EXECUTE FUNCTION one_more()"
      } else {
        "CREATE TRIGGER \"\{name}\" AFTER UPDATE ON \"\{table}\" BEGIN DELETE FROM \"Human\"; END"
      },
    )
  }
  let gone = async fn(name : String, table : String) {
    run(
      if pg {
        "DROP TRIGGER \"\{name}\" ON \"\{table}\""
      } else {
        "DROP TRIGGER \"\{name}\""
      },
    )
  }
  for table in ["Human", "_Event_"] {
    of_table("one more", table)
    let told = opening(driver, program)
    assert_true(
      told.has_suffix(
        "\n\{table}: is in the database, and not declared: TRIGGER \"one more\"",
      ),
      msg=told,
    )
    gone("one more", table)
    assert_eq(opening(driver, program), "open")
  }
  // One on a table of somebody else's is his own affair.
  run("CREATE TABLE theirs (nr INTEGER)")
  of_table("his own", "theirs")
  assert_eq(opening(driver, program), "open")
  if pg {
    run("CREATE RULE no_more AS ON DELETE TO \"Human\" DO INSTEAD NOTHING")
    assert_true(opening(driver, program).contains("RULE \"no_more\""))
  }
}

///|
async test "sqlite: a trigger that somebody has made is told, and not opened" {
  on_sqlite(a_trigger_of_somebody)
}

///|
async test "postgres: a trigger that somebody has made is told, and not opened" {
  on_postgres(a_trigger_of_somebody)
}

///|
/// With another digest key nothing that came before is known again.
async fn another_digest_key(driver : &@driver.DatabaseDriver) -> Unit {
  let opens = async fn(fingerprint : String, keys : Array[(String, Bytes)]) {
    let program : @plan.Program = {
      ..plain_program(fingerprint, [("Human", [])]),
      digest_keys: keys.map(k => k.0),
    }
    let env = @run.Env::new(
      @kernel.Cap::mint(),
      driver,
      program,
      clock=() => 1L,
      blobs=None,
      settings=Map([]),
      digest_keys=Map::from_array(keys),
      in_test=false,
    )
    try
      Tables::new(program, driver.dialect()).open(env, take_back=false)
    catch {
      Broken(why) => why
      err => raise err
    } noraise {
      _ => "open"
    }
  }
  assert_eq(opens("v1", [("phones", b"first-secret")]), "open")
  assert_eq(opens("v1", [("phones", b"first-secret")]), "open")
  let before = whole_of(driver)
  assert_false(before.contains("first-secret"))
  for version in ["v1", "v2"] {
    let told = opens(version, [("phones", b"two")])
    assert_true(
      told.has_prefix(
        "not the digest keys the database was worked on with: phones.",
      ),
      msg=told,
    )
  }
  assert_eq(whole_of(driver), before)
  // One more is no other, and one that was taken away for a while is still known.
  assert_eq(
    opens("v3", [("phones", b"first-secret"), ("cards", b"two")]),
    "open",
  )
  assert_eq(opens("v4", [("phones", b"first-secret")]), "open")
  assert_true(
    opens("v5", [("phones", b"first-secret"), ("cards", b"six")]).contains(
      ": cards.",
    ),
  )
}

///|
async test "sqlite: with another digest key it is not opened" {
  on_sqlite(another_digest_key)
}

///|
async test "postgres: with another digest key it is not opened" {
  on_postgres(another_digest_key)
}
