///|
fn key_of(
  columns : Array[String],
  code : String,
  while_? : (String, Array[String]),
  pair~ : Bool = false,
) -> @plan.KeyPlan {
  {
    columns,
    while_,
    or_refuse: { code, },
    replays: false,
    gives_back: [],
    pair,
    itself: None,
  }
}

///|
fn limits(entity : String, keys : Array[@plan.KeyPlan]) -> @plan.LimitsPlan {
  {
    entity,
    keys,
    gates: [],
    checks: [],
    aparts: [],
    one_of: [],
    on_remove: Map([]),
    sequences: [],
  }
}

///|
pub struct Seat {
  room : @m.Field[Seat, String, @m.Mutable]
  place : @m.Field[Seat, Int64?, @m.Mutable]
  phone : @m.Field[Seat, @m.Personal[String], @m.Mutable]
  mood : @m.Field[Seat, Mood, @m.Staged]
  one : @m.Field[Seat, String?, @m.Mutable]
  other : @m.Field[Seat, String?, @m.Mutable]
  at : @m.Field[Seat, @m.Time?, @m.Mutable]
}

///|
let seat_pen : @m.Pen[Seat] = @m.pen(@m.name("Seat"), c => {
  room: c.mutable("room", plain),
  place: c.mutable("place", @m.opt(@m.int)),
  phone: c.held_by_itself(
    c.mutable("phone", @m.personal(@m.text(least=0, most=200))),
  ),
  mood: c.state("mood", all=[Mood::Glad, Sad], born=[Glad]),
  one: c.mutable("one", @m.opt(plain)),
  other: c.mutable("other", @m.opt(plain)),
  at: c.mutable("at", @m.opt(@m.time)),
})

///|
let seat : @m.Entity[Seat] = seat_pen.entity()

///|
/// Seats, with a key of each kind, and a timer.
fn seats() -> @plan.Program {
  {
    ..program_of([@m.module_("seats", [seat.part()])]),
    limits: [
      limits("Seat", [
        key_of(["room", "place"], "seat_taken", while_=("mood", ["glad"])),
        key_of(["phone"], "phone_taken"),
        key_of(["one", "other"], "pair_taken", pair=true),
      ]),
    ],
    timers: [
      {
        name: "Leave",
        entity: "Seat",
        at: "at",
        while_: Apply(And, [
          Apply(Equal, [
            Cell(Host, { from: "Seat", hops: [], column: "mood", ty: Bool, }),
            Lit(Choice("glad")),
          ]),
          Lit(Bool(true)),
        ]),
        steps: [],
      },
    ],
    fingerprint: "v1",
  }
}

///|
/// A row of `Seat` that has no key in common with any other, but for what is given.
fn a_seat(id : String, given : @plan.Cells) -> @plan.Cells {
  let out : @plan.Cells = {
    "room": Text(id),
    "place": Int(1L),
    "phone": Text(id),
    "mood": Text("glad"),
    "one": Null,
    "other": Null,
    "at": Null,
  }
  for name, value in given {
    out[name] = value
  }
  out
}

///|
/// How a statement ends: `done`, or which declaration refuses it.
async fn ending(
  tables : Tables,
  driver : &@driver.DatabaseDriver,
  f : async (&@driver.TransactionConn) -> Unit,
) -> String {
  within(driver, f) catch {
    @driver.DriverError::UniqueViolation(constraint~, message~) =>
      return told_as(tables.stop_of(UniqueViolation(constraint~, message~)))
    err => raise err
  }
  "done"
}

///|
fn told_as(stop : @run.Stop) -> String {
  match stop {
    Refused(why, at~, ..) => "\{why.code} at \{at}"
    Again(why) => "again: \{why}"
    Broken(why) => "broken: \{why}"
    Outdated => "outdated"
  }
}

///|
async fn keys_hold(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = Tables::new(seats(), driver.dialect())
  let cap = @kernel.Cap::mint()
  tables.open_in(cap, driver, false)
  tables.open_in(cap, driver, false)
  let t = tables.table("Seat")
  let put_one = async fn(id : String, given : @plan.Cells) {
    ending(tables, driver, tx => put(tx, t, id, a_seat(id, given)))
  }
  assert_eq(put_one("a", { "room": Text("r"), "phone": Text("1") }), "done")
  assert_eq(
    put_one("b", { "room": Text("r") }),
    "seat_taken at Seat.key(room, place)",
  )
  // One without a place has no key, and one that is sad is none of those it holds among.
  assert_eq(put_one("c", { "room": Text("r"), "place": Null }), "done")
  assert_eq(put_one("d", { "room": Text("r"), "place": Null }), "done")
  assert_eq(put_one("e", { "room": Text("r"), "mood": Text("sad") }), "done")
  assert_eq(
    put_one("f", { "phone": Text("1") }),
    "phone_taken at Seat.key(phone)",
  )
  // Erased, a value is nobody's.
  assert_eq(put_one("g", { "phone": Gone }), "done")
  assert_eq(put_one("h", { "phone": Gone }), "done")
  // A pair is one whichever comes first, and none when half of it is not there.
  assert_eq(put_one("i", { "one": Text("x"), "other": Text("y") }), "done")
  assert_eq(
    put_one("j", { "one": Text("y"), "other": Text("x") }),
    "pair_taken at Seat.key(one, other)",
  )
  assert_eq(put_one("k", { "one": Text("x") }), "done")
  assert_eq(put_one("l", { "one": Text("x") }), "done")
  assert_eq(put_one("m", { "other": Text("x") }), "done")
  // A row that is put aside has given up its keys.
  let _ = driver.execute(
    "UPDATE \"Seat\" SET \"_aside\" = 1 WHERE \"id\" = 'a'",
    [],
  )
  assert_eq(put_one("n", { "room": Text("r"), "phone": Text("1") }), "done")
  assert_eq(
    put_one("a", {}),
    "broken: a row of Seat is born with an id that is there already",
  )
}

///|
async test "sqlite: a key holds among the rows it is said to, and tells which it was" {
  on_sqlite(keys_hold)
}

///|
async test "postgres: a key holds among the rows it is said to, and tells which it was" {
  on_postgres(keys_hold)
}

///|
async test "postgres: a row is found by the index of its key" {
  on_postgres(async fn(driver) {
    let tables = Tables::new(seats(), Postgres)
    tables.open_in(@kernel.Cap::mint(), driver, false)
    let rows = within(driver, async fn(tx) {
      let _ = tx.execute("SET LOCAL enable_seqscan = off", [])
      tx.query(
        "EXPLAIN SELECT \{tables.columns("Seat", "s")} FROM \"Seat\" s WHERE s.\"room\" = 'r' AND s.\"place\" = 1 AND \{tables.key_holds("Seat", 0, "s")}",
        [],
      )
    })
    let plan = rows.map(r => {
      match r.get_at(0) {
        Some(Text(line)) => line
        _ => ""
      }
    })
    assert_true(plan.join("\n").contains("Seat.key.0"), msg=plan.join("\n"))
  })
}

///|
async fn versions_take_turns(driver : &@driver.DatabaseDriver) -> Unit {
  let cap = @kernel.Cap::mint()
  let old = Tables::new(seats(), driver.dialect())
  let new = Tables::new({ ..seats(), fingerprint: "v2", }, driver.dialect())
  let state = async fn(tables : Tables) {
    try within(driver, tx => tables.current_in(tx)) catch {
      @run.Stop::Outdated => "outdated"
      err => raise err
    } noraise {
      _ => "current"
    }
  }
  old.open_in(cap, driver, false)
  assert_eq(state(old), "current")
  new.open_in(cap, driver, false)
  assert_eq((state(old), state(new)), ("outdated", "current"))
  // The old one is started again: that is no word that it is wanted.
  old.open_in(cap, driver, false)
  assert_eq((state(old), state(new)), ("outdated", "current"))
  old.open_in(cap, driver, true)
  assert_eq((state(old), state(new)), ("current", "outdated"))
}

///|
async test "sqlite: one version of an application dispatches at a time" {
  on_sqlite(versions_take_turns)
}

///|
async test "postgres: one version of an application dispatches at a time" {
  on_postgres(versions_take_turns)
}

///|
async test "postgres: a new version waits for the dispatches under way" {
  on_postgres(async fn(driver) {
    let cap = @kernel.Cap::mint()
    let old = Tables::new(seats(), Postgres)
    let new = Tables::new({ ..seats(), fingerprint: "v2", }, Postgres)
    old.open_in(cap, driver, false)
    let order : Array[String] = []
    @async.with_task_group(fn(group) {
      let held : @async.Queue[Unit] = @async.Queue(kind=Unbounded)
      group.spawn_bg(async fn() {
        within(driver, async fn(tx) {
          old.current_in(tx)
          held.put(())
          @async.sleep(300)
          order.push("dispatched")
        })
      })
      group.spawn_bg(async fn() {
        held.get()
        new.open_in(cap, driver, false)
        order.push("taken over")
      })
    })
    assert_eq(order, ["dispatched", "taken over"])
  })
}

///|
async test "postgres: what is due is found by the index of its timer" {
  on_postgres(async fn(driver) {
    let tables = Tables::new(seats(), Postgres)
    tables.open_in(@kernel.Cap::mint(), driver, false)
    let rows = within(driver, async fn(tx) {
      let _ = tx.execute("SET LOCAL enable_seqscan = off", [])
      tx.query(
        "EXPLAIN SELECT s.\"id\" FROM \"Seat\" s WHERE \{tables.waits("Leave", "s")} AND s.\"at\" <= 5 ORDER BY s.\"at\"",
        [],
      )
    })
    let plan = rows.map(r => {
      match r.get_at(0) {
        Some(Text(line)) => line
        _ => ""
      }
    })
    assert_true(plan.join("\n").contains("Seat.Leave.due"), msg=plan.join("\n"))
  })
}

///|
async test "sqlite: what is looked for is found by the index made for it" {
  on_sqlite(async fn(driver) {
    let tables = Tables::new(seats(), Sqlite)
    tables.open_in(@kernel.Cap::mint(), driver, false)
    let by = async fn(where_ : String) {
      let rows = driver.query(
        "EXPLAIN QUERY PLAN SELECT s.\"room\" FROM \"Seat\" s WHERE \{where_}",
        [],
      )
      rows
      .map(r => {
        match r.get("detail") {
          Some(Text(line)) => line
          _ => ""
        }
      })
      .join("\n")
    }
    let due = by("\{tables.waits("Leave", "s")} AND s.\"at\" <= 5")
    assert_true(due.contains("Seat.Leave.due"), msg=due)
    let key = by(
      "s.\"room\" = 'r' AND s.\"place\" = 1 AND \{tables.key_holds("Seat", 0, "s")}",
    )
    assert_true(key.contains("Seat.key.0"), msg=key)
  })
}

///|
async test "postgres: a table that only a neighbour has is not taken for ours" {
  on_postgres(async fn(driver) {
    let tables = Tables::new(seats(), Postgres)
    let cap = @kernel.Cap::mint()
    // The neighbour has every table, in `public`.
    tables.open_in(cap, driver, false)
    let _ = driver.execute("CREATE SCHEMA ours", [])
    // Each time in a transaction that sees the schemas so.
    let look = async fn() {
      try
        within(driver, async fn(tx) {
          let _ = tx.execute("SET LOCAL search_path = ours, public", [])
          tables.make_or_look(tx)
        })
      catch {
        NotOpened::NotOpened(why) => why
        err => raise err
      } noraise {
        _ => "opened"
      }
    }
    // Ours is empty, whatever the neighbour has: the tables are made.
    assert_eq(look(), "opened")
    assert_eq(look(), "opened")
    for gone in ["Seat", "_Event_"] {
      let _ = driver.execute("DROP TABLE ours.\"\{gone}\"", [])
      assert_true(
        look().contains("\{gone}: is declared, and not in the database"),
      )
      within(driver, async fn(tx) {
        let _ = tx.execute("SET LOCAL search_path = ours, public", [])
        for s in tables.statements() {
          if s.table == gone {
            let _ = tx.execute(s.sql, [])
          }
        }
      })
      assert_eq(look(), "opened")
    }
  })
}

///|
async fn a_kernel_table_is_looked_at(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = Tables::new(seats(), driver.dialect())
  let cap = @kernel.Cap::mint()
  tables.open_in(cap, driver, false)
  let _ = driver.execute("ALTER TABLE \"_Event_\" DROP COLUMN \"settings\"", [])
  let told = try tables.open_in(cap, driver, false) catch {
    Broken(why) => why
    err => raise err
  } noraise {
    _ => "opened"
  }
  assert_true(
    told.contains("_Event_: is declared, and not in the database: \"settings\""),
    msg=told,
  )
}

///|
async test "sqlite: a column is missing in a table of the kernel" {
  on_sqlite(a_kernel_table_is_looked_at)
}

///|
async test "postgres: a column is missing in a table of the kernel" {
  on_postgres(a_kernel_table_is_looked_at)
}

///|
test "names that SQLite takes for one are refused on both databases" {
  let column = (name : String) => @plan.ColumnPlan::{
    name,
    ty: Int,
    how: Fixed,
    owners: [],
    group: None,
  }
  let program : @plan.Program = {
    ..@plan.Program::empty(),
    entities: [
      {
        name: "Order",
        columns: [column("total"), column("Total"), column("ID")],
        projects: None,
      },
      { name: "order", columns: [column("a"), column("b")], projects: None, },
    ],
  }
  let words = "differ only in small and capital letters, and SQLite takes them for one"
  for dialect in [@driver.Dialect::Sqlite, Postgres] {
    assert_eq(Tables::new(program, dialect).names_alike(), [
      "the entities Order and order \{words}",
      "in Order the columns total and Total \{words}",
      "in Order the columns id and ID \{words}",
    ])
  }
}

///|
test "no name in the database is there twice, nor longer than PostgreSQL takes" {
  let seen : Map[String, Unit] = Map([])
  for program in [seats(), program_of([example])] {
    seen.clear()
    for s in Tables::new(program, Postgres).statements() {
      for line in s.sql.split("\n") {
        let words = line.split("\"").to_array()
        let first = line.trim_start().to_owned()
        if (first.has_prefix("CREATE") || first.has_prefix("CONSTRAINT")) &&
          words.get(1) is Some(name) {
          let name = name.to_owned()
          assert_true(name.length() <= 63)
          // A primary key is an index, and an index and a table are in one space of names.
          if !first.contains(" CHECK ") {
            assert_false(seen.contains(name), msg=name)
            seen[name] = ()
          }
        }
      }
    }
  }
}

///|
async fn stamps_are_told_apart(driver : &@driver.DatabaseDriver) -> Unit {
  let cap = @kernel.Cap::mint()
  let tables = Tables::new(seats(), driver.dialect())
  let ending_of = async fn(for_tests : Bool) {
    try tables.open_in(cap, driver, false, for_tests~) catch {
      Broken(why) => why
      err => raise err
    } noraise {
      _ => "open"
    }
  }
  assert_eq(ending_of(true), "open")
  assert_eq(ending_of(true), "open")
  assert_eq(
    ending_of(false),
    "the database is one for tests: open it for a test, or give this application another",
  )
  let _ = driver.execute("UPDATE \"_Engine_\" SET \"for_tests\" = 0", [])
  assert_eq(ending_of(false), "open")
  assert_eq(
    ending_of(true),
    "the database is one in service: give the test one that is empty",
  )
}

///|
async test "sqlite: a database for tests is told from one in service" {
  on_sqlite(stamps_are_told_apart)
}

///|
async test "postgres: a database for tests is told from one in service" {
  on_postgres(stamps_are_told_apart)
}

///|
/// The same column, that points at another entity than before.
async fn a_reference_turned_elsewhere(driver : &@driver.DatabaseDriver) -> Unit {
  let points_at = (to : String) => {
    let entity = (name : String, columns : Array[@plan.ColumnPlan]) => @plan.EntityPlan::{
      name,
      columns,
      projects: None,
    }
    Tables::new(
      {
        ..@plan.Program::empty(),
        entities: [
          entity("Cat", []),
          entity("Dog", []),
          entity("Leash", [
            { name: "on", ty: Id(to), how: Link, owners: [], group: None, },
          ]),
        ],
      },
      driver.dialect(),
    )
  }
  let cap = @kernel.Cap::mint()
  points_at("Cat").open_in(cap, driver, false)
  points_at("Cat").open_in(cap, driver, false)
  let found = try points_at("Dog").open_in(cap, driver, false) catch {
    Broken(why) => why
    err => raise err
  } noraise {
    _ => "open"
  }
  assert_true(found.contains("Leash: is declared"), msg=found)
  assert_true(found.contains("Dog"), msg=found)
}

///|
async test "sqlite: a reference that points at another entity than before is told" {
  on_sqlite(a_reference_turned_elsewhere)
}

///|
async test "postgres: a reference that points at another entity than before is told" {
  on_postgres(a_reference_turned_elsewhere)
}

///|
async fn a_pair_with_itself(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = opened(driver, {
    ..seats(),
    limits: [
      limits("Seat", [
        {
          ..key_of(["one", "other"], "pair_taken", pair=true),
          itself: Some({ code: "same_twice", }),
        },
      ]),
    ],
  })
  let put_one = async fn(id : String, one : @plan.Value, other : @plan.Value) {
    outcome(
      landed(driver, tables, event("e\{id}"), [
        born("Seat", id, a_seat(id, { "one": one, "other": other })),
      ]),
    )
  }
  assert_eq(
    put_one("a", Text("x"), Text("x")),
    "same_twice at Seat.key(one, other)",
  )
  assert_eq(put_one("b", Null, Null), "done")
  assert_eq(put_one("c", Text("x"), Text("y")), "done")
  assert_eq(
    put_one("d", Text("y"), Text("x")),
    "pair_taken at Seat.key(one, other)",
  )
}

///|
async test "sqlite: a pair of one with itself is refused" {
  on_sqlite(a_pair_with_itself)
}

///|
async test "postgres: a pair of one with itself is refused" {
  on_postgres(a_pair_with_itself)
}

///|
async test "sqlite: an application with two names SQLite takes for one is not opened" {
  on_sqlite(async fn(driver) {
    let entity = (name : String) => @plan.EntityPlan::{
      name,
      columns: [],
      projects: None,
    }
    let tables = Tables::new(
      {
        ..@plan.Program::empty(),
        entities: [entity("Order"), entity("order")],
      },
      Sqlite,
    )
    let told = try tables.open_in(@kernel.Cap::mint(), driver, false) catch {
      Broken(why) => why
      err => raise err
    } noraise {
      _ => "open"
    }
    assert_eq(
      told, "the entities Order and order differ only in small and capital letters, and SQLite takes them for one",
    )
    let rows = driver.query("SELECT COUNT(*) FROM sqlite_master", [])
    assert_eq(rows.map(r => r.get_at(0)), [Some(Int(0L))])
  })
}

///|
test "what a timer says of states is taken from the row itself, and only where it always holds" {
  let mood = (from : @plan.Row, hops : Array[@plan.Hop]) => {
    @plan.Ast::Cell(from, { from: "Seat", hops, column: "mood", ty: Bool, })
  }
  let glad : @plan.Ast = Lit(Choice("glad"))
  let is_glad : @plan.Ast = Apply(Equal, [mood(Host, []), glad])
  let of_ = (x : @plan.Ast) => states_in(x, ["mood"])
  assert_eq(of_(is_glad), [("mood", ["glad"])])
  assert_eq(of_(Apply(In, [mood(Host, []), glad, Lit(Choice("sad"))])), [
    ("mood", ["glad", "sad"]),
  ])
  assert_eq(of_(Apply(And, [is_glad, Lit(Bool(true))])), [("mood", ["glad"])])
  let next : @plan.Hop = { via: "one", to: "Seat", maybe: false, now: true, }
  for
    other in [
      @plan.Ast::Apply(Or, [is_glad, Lit(Bool(true))]),
      Apply(Not, [is_glad]),
      Apply(Equal, [mood(Host, [next]), glad]),
      Apply(Equal, [mood(Event, []), glad]),
      Apply(In, [mood(Host, []), glad, mood(Host, [])]),
      Held({ name: "x", of: "Seat", on: Host, at: [next], body: is_glad, }),
      Held({ name: "x", of: "Seat", on: Event, at: [], body: is_glad, }),
    ] {
    assert_eq(of_(other), [])
  }
}

///|
async test "postgres: a reference that broke in between is told in the dispatch" {
  on_postgres(async fn(driver) {
    let tables = opened(driver, club())
    let mut told = "nothing"
    within(driver, async fn(tx) -> Unit {
      // Somebody else in the same transaction, who asks nothing.
      let _ = tx.execute(
        "INSERT INTO \"Post\" (\"id\", \"_version\", \"_event\", \"board\", \"by\", \"body\", \"nr\") VALUES ('p1', 1, 'e0', 'b9', 'u9', 'x', 1)",
        [],
      )
      let landing : Landing = {
        held: @hold.Held::none(tx),
        event: event("e1"),
        writes: [born("Person", "u1", a_person("Ann"))],
        personal: [],
        requests: [],
        concludes: None,
        whose: Whose::nobody(),
        erased: [],
        troubles: [],
        fired: [],
        births: Map([]),
      }
      told = try
        tables.land_in(tx, asked_whose(tx, tables, landing), every_lock, false)
      catch {
        @run.Stop::Again(_) => "again"
        err => raise err
      } noraise {
        _ => "done"
      }
    }) catch {
      // It cannot be committed, whichever way that is told.
      _ => ()
    }
    assert_eq(told, "again")
  })
}
