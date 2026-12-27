///|
/// `on_postgres` and `on_sqlite` have the same names for the same things.
async fn on_sqlite(f : async (&@driver.DatabaseDriver) -> Unit) -> Unit {
  let driver = @driver.SqliteDriver::open_memory()
  f(driver)
  @driver.DatabaseDriver::close(driver)
}

///|
async fn on_postgres(f : async (&@driver.DatabaseDriver) -> Unit) -> Unit {
  @driver.with_isolated_pg_db("land", async fn(driver) { f(driver) })
}

///|
/// Every type, with the values at its edges.
fn edges() -> Array[Map[String, @plan.Value]] {
  let first : Map[String, @plan.Value] = {
    "text": Text("quote ' \" \\ and \u{1F600} and\na line"),
    "maybe": Null,
    "whole": Int(9223372036854775807L),
    "yes": Bool(true),
    "time": Int(1798161600000L),
    "span": Int(-1L),
    "price": Int(999999999999999999L),
    "json": Text("{\"b\":1.0,\"a\":12345678901234567890}"),
    "photo": Many([Text("k"), Int(9007199254740993L), Text("image/png")]),
    "near": Floats([0.5, -0.25, 1.0]),
    "mood": Text("glad"),
    "one": Text("sad"),
    "all": Many([Int(9007199254740993L), Null, Int(-9223372036854775808L)]),
    "code": Text(""),
  }
  let second = first.copy()
  second["maybe"] = Text("")
  second["whole"] = Int(-9223372036854775808L)
  second["yes"] = Bool(false)
  second["all"] = Many([])
  [first, second]
}

///|
async fn every_value_comes_back(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = tables_of(program_of([example]))
  assert_eq(said(driver, tables), [])
  // A second time there is nothing to do, and nothing is lost.
  let every = tables.iter().find_first(t => t.name == "Every").unwrap()
  for i, row in edges() {
    within(driver, tx => put(tx, every, "r\{i}", row))
  }
  assert_eq(said(driver, tables), [])
  for i, row in edges() {
    let back = got(driver, every, "r\{i}")
    for name, value in row {
      assert_eq((name, back.get(name)), (name, Some(value)))
    }
  }
}

///|
async test "sqlite: every value comes back as it was written" {
  on_sqlite(every_value_comes_back)
}

///|
async test "postgres: every value comes back as it was written" {
  on_postgres(every_value_comes_back)
}

///|
async fn erased_is_not_none(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = tables_of(program_of([example]))
  assert_eq(said(driver, tables), [])
  let person = tables[0]
  let put_nick = async fn(id : String, nick : @plan.Value) {
    within(driver, tx => {
      put(tx, person, id, { "name": Text("n"), "nick": nick, "best": Null })
    })
  }
  put_nick("a", Text(""))
  put_nick("b", Null)
  put_nick("c", Gone)
  assert_eq(got(driver, person, "a")["nick"], Text(""))
  assert_eq(got(driver, person, "b")["nick"], Null)
  assert_eq(got(driver, person, "c")["nick"], Gone)
  within(driver, tx => {
    put(tx, person, "a", { "name": Gone, "nick": Gone }, change=true)
  })
  assert_eq(got(driver, person, "a")["name"], Gone)
  assert_eq(got(driver, person, "a")["nick"], Gone)
  // Whoever writes it past the kernel cannot leave the value beside the mark.
  let kept = driver.execute(
    "UPDATE \"Person\" SET \"nick\" = 'x' WHERE \"id\" = 'a'",
    [],
  ) catch {
    CheckViolation(..) => return
    err => raise err
  }
  fail("written: \{kept.rows_affected}")
}

///|
async test "sqlite: erased is told from never given, and has no value beside it" {
  on_sqlite(erased_is_not_none)
}

///|
async test "postgres: erased is told from never given, and has no value beside it" {
  on_postgres(erased_is_not_none)
}

///|
/// `f` breaks a reference, and is refused when the transaction ends at the latest.
async fn refused(
  driver : &@driver.DatabaseDriver,
  what : String,
  f : async (&@driver.TransactionConn) -> Unit,
) -> Unit {
  try within(driver, f) catch {
    @driver.DriverError::ForeignKeyViolation(..) => ()
    err => raise err
  } noraise {
    _ => fail("\{what} is taken")
  }
}

///|
/// What a count or a sum is written with.
async fn a_sum_too_large_is_refused(driver : &@driver.DatabaseDriver) -> Unit {
  let thing = alone(thing)
  assert_eq(said(driver, thing), [])
  within(driver, tx => {
    put(tx, thing[0], "t", { "a": Null, "b": Int(9223372036854775807L) })
  })
  let refused = try
    driver.execute("UPDATE \"Thing\" SET \"b\" = \"b\" + 1", [])
  catch {
    _ => true
  } noraise {
    _ => false
  }
  assert_true(refused)
  assert_eq(got(driver, thing[0], "t")["b"], Int(9223372036854775807L))
}

///|
async test "sqlite: a sum that is too large is refused" {
  on_sqlite(a_sum_too_large_is_refused)
}

///|
async test "postgres: a sum that is too large is refused" {
  on_postgres(a_sum_too_large_is_refused)
}

///|
/// The mark of `long` has a name that was cut.
async fn a_cut_name_is_found_again(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = tables_of(program_of([example]))
  assert_eq(said(driver, tables), [])
  let (person, named) = (tables[0], tables[3])
  let row = (long_value : @plan.Value) => {
    let out : Map[String, @plan.Value] = {
      "aside": Text("a"),
      "version": Text("v"),
      "event": Text("e"),
      "nick": Null,
      "nick_erased": Text("n"),
    }
    out[long] = long_value
    out["a".repeat(62) + "b"] = Text("ann")
    out
  }
  within(driver, tx => {
    put(tx, person, "ann", { "name": Text("Ann"), "nick": Null, "best": Null })
    put(tx, named, "x", row(Text("kept")))
    put(tx, named, "y", row(Gone))
    put(tx, named, "z", row(Null))
  })
  assert_eq(got(driver, named, "x"), row(Text("kept")))
  assert_eq(got(driver, named, "y"), row(Gone))
  assert_eq(got(driver, named, "z"), row(Null))
}

///|
async test "sqlite: a name that was cut is the same when it is read" {
  on_sqlite(a_cut_name_is_found_again)
}

///|
async test "postgres: a name that was cut is the same when it is read" {
  on_postgres(a_cut_name_is_found_again)
}

///|
/// No entity can be declared with a record yet, so the plan is written out.
async fn a_record_comes_back(driver : &@driver.DatabaseDriver) -> Unit {
  let inner : @plan.TypePlan = record([("n", Int), ("maybe", Opt(Text(0, 9)))])
  let table : Table = {
    name: "Kept",
    columns: [
      { name: "one", ty: inner, refers: None, computed: false, hidden: false, },
      {
        name: "many",
        ty: List(inner),
        refers: None,
        computed: false,
        hidden: false,
      },
    ],
    keys: [],
    timers: [],
    checks: [],
    aparts: [],
    born: false,
    born_as: [],
    recorded: true,
    lines: [],
  }
  assert_eq(said(driver, [table]), [])
  let one : @plan.Value = One({ "n": Int(9007199254740993L), "maybe": Null })
  let two : @plan.Value = One({ "n": Int(-1L), "maybe": Text("") })
  let row : Map[String, @plan.Value] = { "one": one, "many": Many([two, one]) }
  within(driver, tx => put(tx, table, "r", row))
  assert_eq(got(driver, table, "r"), row)
}

///|
async test "sqlite: a record comes back, and records in a list" {
  on_sqlite(a_record_comes_back)
}

///|
async test "postgres: a record comes back, and records in a list" {
  on_postgres(a_record_comes_back)
}

///|
async fn references_hold(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = tables_of(program_of([example]))
  assert_eq(said(driver, tables), [])
  let (person, pet) = (tables[0], tables[1])
  // Each refers to one that is written later.
  within(driver, tx => {
    put(tx, pet, "kitten", { "keeper": Text("ann"), "mother": Text("cat") })
    put(tx, pet, "cat", { "keeper": Text("ann"), "mother": Null })
    put(tx, person, "ann", {
      "name": Text("Ann"),
      "nick": Null,
      "best": Text("cat"),
    })
  })
  refused(driver, "a keeper that is not there", tx => {
    put(tx, pet, "dog", { "keeper": Text("bob"), "mother": Null })
  })
  refused(driver, "a changeable reference to a row that is not there", tx => {
    put(tx, person, "ann", { "best": Text("dog") }, change=true)
  })
  refused(driver, "to delete a row that is referred to", tx => {
    ignore(tx.execute("DELETE FROM \"Person\" WHERE \"id\" = 'ann'", []))
  })
}

///|
async test "sqlite: a reference holds when the transaction ends, in a circle too" {
  on_sqlite(references_hold)
}

///|
async test "postgres: a reference holds when the transaction ends, in a circle too" {
  on_postgres(references_hold)
}

///|
pub struct Thing {
  a : @m.Field[Thing, String?, @m.Fixed]
  b : @m.Field[Thing, Int64, @m.Fixed]
}

///|
let thing_pen : @m.Pen[Thing] = @m.pen(@m.name("Thing"), c => {
  a: c.col("a", @m.opt(plain)),
  b: c.col("b", @m.int),
})

///|
let thing : @m.Entity[Thing] = thing_pen.entity()

///|
/// The same, its columns the other way round.
let thing_turned_pen : @m.Pen[Thing] = @m.pen(@m.name("Thing"), c => {
  let b = c.col("b", @m.int)
  { a: c.col("a", @m.opt(plain)), b, }
})

///|
let thing_turned : @m.Entity[Thing] = thing_turned_pen.entity()

///|
pub struct Other {
  a : @m.Field[Other, String, @m.Fixed]
  c : @m.Field[Other, @m.Id[Other], @m.Link]
}

///|
/// The same name, and other columns.
let thing_later_pen : @m.Pen[Other] = @m.pen(@m.name("Thing"), c => {
  a: c.col("a", plain),
  c: c.refers("c", @m.name("Thing")),
})

///|
let thing_later : @m.Entity[Other] = thing_later_pen.entity()

///|
/// What is said, without how each database writes a type.
fn in_short(lines : Array[String]) -> Array[String] {
  lines.map(l => {
    l
    .replace_all(old=" COLLATE \"C\"", new="")
    .replace_all(old=" TEXT", new=" text")
    .replace_all(old=" INTEGER", new=" bigint")
  })
}

///|
async fn a_difference_is_refused(driver : &@driver.DatabaseDriver) -> Unit {
  assert_eq(said(driver, alone(thing)), [])
  assert_eq(said(driver, alone(thing_turned)), [])
  // A length is asked of what is written, not of the database.
  let found = in_short(said(driver, alone(thing_later)))
  for
    line in [
      "Thing: is declared, and not in the database: \"a\" text NOT NULL", "Thing: is in the database, and not declared: \"a\" text",
      "Thing: is declared, and not in the database: \"c\" text NOT NULL", "Thing: is in the database, and not declared: \"b\" bigint NOT NULL",
    ] {
    assert_true(
      found.contains(line),
      msg="\{line}\nis not in\n\{found.join("\n")}",
    )
  }
  // It was refused, and nothing was changed.
  assert_eq(said(driver, alone(thing)), [])
  assert_eq(said(driver, [..alone(thing), ..alone(every)]), [
    "Every: is declared, and not in the database",
  ])
  // What is no longer declared would no longer be erased.
  assert_eq(said(driver, []), ["Thing: is in the database, and not declared"])
  // A table of somebody else is none of ours.
  let _ = driver.execute("CREATE TABLE \"metrics\" (\"at\" bigint)", [])
  assert_eq(said(driver, alone(thing)), [])
  // An index changes what is written only if it is unique.
  let _ = driver.execute("CREATE INDEX \"faster\" ON \"Thing\" (\"b\")", [])
  assert_eq(said(driver, alone(thing)), [])
  let _ = driver.execute("CREATE UNIQUE INDEX \"once\" ON \"Thing\" (\"b\")", [])
  assert_eq(said(driver, alone(thing)).length(), 1)
}

///|
async test "sqlite: tables that differ from the declared are told and not touched" {
  on_sqlite(a_difference_is_refused)
}

///|
async test "postgres: tables that differ from the declared are told and not touched" {
  on_postgres(a_difference_is_refused)
}

///|
async test "postgres: what somebody took away by hand is told" {
  on_postgres(async fn(driver) {
    let tables = tables_of(program_of([example]))
    assert_eq(said(driver, tables), [])
    for
      sql in [
        "ALTER TABLE \"Pet\" DROP CONSTRAINT \"Pet.keeper\"", "DROP INDEX \"Pet.mother\"",
        "ALTER TABLE \"Person\" DROP CONSTRAINT \"Person.nick.erased\"", "ALTER TABLE \"Every\" ALTER COLUMN \"whole\" TYPE integer",
        "ALTER TABLE \"Every\" ALTER COLUMN \"text\" TYPE text COLLATE \"default\"",
      ] {
      let _ = driver.execute(sql, [])
    }
    assert_eq(said(driver, tables), [
      "Every: is declared, and not in the database: \"text\" text COLLATE \"C\" NOT NULL",
      "Every: is declared, and not in the database: \"whole\" bigint NOT NULL", "Every: is in the database, and not declared: \"text\" text COLLATE \"default\" NOT NULL",
      "Every: is in the database, and not declared: \"whole\" integer NOT NULL",
      "Person: is declared, and not in the database: CONSTRAINT \"Person.nick.erased\" CHECK (NOT (\"nick.erased\" AND nick IS NOT NULL))",
      "Pet: is declared, and not in the database: CONSTRAINT \"Pet.keeper\" FOREIGN KEY (keeper) REFERENCES \"Person\"(id) DEFERRABLE INITIALLY DEFERRED",
      "Pet: is declared, and not in the database: CREATE INDEX \"Pet.mother\" ON \"Pet\" USING btree (mother)",
    ])
  })
}

///|
async fn of_the_other(driver : &@driver.DatabaseDriver) -> Unit {
  // As the other engine makes it, but for the columns nobody asks about.
  let _ = driver.execute(
    "CREATE TABLE \"_InteractionEvent_\" (\"id\" TEXT PRIMARY KEY, \"interactionName\" TEXT NOT NULL)",
    [],
  )
  assert_eq(said(driver, alone(thing)), [
    "the database has the table _InteractionEvent_ of the engine that was before this one: give this application a database of its own",
  ])
}

///|
async test "sqlite: a database of the other engine is refused" {
  on_sqlite(of_the_other)
}

///|
async test "postgres: a database of the other engine is refused" {
  on_postgres(of_the_other)
}

///|
async test "postgres: two that open an empty database at once both have it" {
  on_postgres(async fn(driver) {
    let tables = tables_of(program_of([example]))
    let out : Array[Array[String]] = []
    @async.with_task_group(fn(group) {
      for _ in 0..<4 {
        group.spawn_bg(async fn() { out.push(said(driver, tables)) })
      }
    })
    assert_eq(out, [[], [], [], []])
  })
}

///|
async test "postgres: a schema that is named like the user does not hide the tables" {
  on_postgres(async fn(driver) {
    assert_eq(said(driver, alone(thing)), [])
    let _ = driver.execute("CREATE SCHEMA axiom AUTHORIZATION CURRENT_USER", [])
    let user = driver.query("SELECT current_user::text", [])
    assert_eq(user[0].get_at(0), Some(Text("axiom")))
    assert_eq(said(driver, alone(thing)), [
      "the sessions have the schema axiom for their own, as it is named like the user, and the tables are in public: write the schema that is meant out in the search_path of all connections",
    ])
  })
}

///|
pub struct Near {
  at : @m.Field[Near, @m.Vector, @m.Fixed]
}

///|
let near_by_pen : @m.Pen[Near] = @m.pen(@m.name("Near"), c => {
  at: c.col("at", @m.vector(2)),
})

///|
let near_by : @m.Entity[Near] = near_by_pen.entity()

///|
/// Nobody has prepared the database for it.
async test "postgres: whoever has a vector finds what it takes, or is told where that is" {
  let near = alone(near_by)
  on_postgres(async fn(driver) {
    let out : Array[Array[String]] = []
    @async.with_task_group(fn(group) {
      for _ in 0..<4 {
        group.spawn_bg(async fn() { out.push(said(driver, near)) })
      }
    })
    assert_eq(out, [[], [], [], []])
  })
  on_postgres(async fn(driver) {
    let _ = driver.execute("CREATE SCHEMA aside", [])
    let _ = driver.execute("CREATE EXTENSION vector SCHEMA aside", [])
    assert_eq(said(driver, near), [
      "a vector needs the extension vector, which is in the schema aside, and that is not on the search_path of the connections: write it there, or have the extension moved",
    ])
  })
}

///|
async test "postgres: a search_path that leads nowhere is told" {
  on_postgres(async fn(driver) {
    let told = within(driver, async fn(tx) {
      let _ = tx.execute("SET LOCAL search_path = nowhere", [])
      try own_schema_alone(tx, []) catch {
        NotOpened::NotOpened(why) => why
        err => raise err
      } noraise {
        _ => "taken"
      }
    })
    assert_eq(
      told, "none of the schemas of the search_path (nowhere) is there, or may be used by this user: make it, or set the search_path of all connections to one that is there",
    )
  })
}

///|
/// Every row with each value as a parameter: it is found by it, and comes back by `columns`.
async fn a_value_is_found_by_itself(driver : &@driver.DatabaseDriver) -> Unit {
  let program = program_of([example])
  let tables = Tables::new(program, driver.dialect())
  assert_eq(said(driver, tables.tables), [])
  let every = tables.table("Every")
  let row = edges()[0]
  within(driver, tx => put(tx, every, "r", row))
  let sent = []
  let asked = []
  for c in every.columns {
    if row[c.name] is Null {
      continue
    }
    sent.push(tables.bind(c.ty, row[c.name]))
    asked.push(
      "t.\{@names.column(c.name)} = \{tables.parameter(c.ty, sent.length())}",
    )
  }
  let found = driver.query(
    "SELECT \{tables.columns("Every", "t")} FROM \{@names.table("Every")} t WHERE \{asked.join(" AND ")}",
    sent,
  )
  guard found is [one] else { fail("found \{found.length()}") }
  let stored = tables.read("Every", one)
  assert_eq(stored.cells, row)
  assert_eq(stored.key, { entity: "Every", id: "r", })
  assert_eq((stored.version, stored.event), (1, "e1"))
}

///|
async test "sqlite: a row is found by the values of it, and read whole" {
  on_sqlite(a_value_is_found_by_itself)
}

///|
async test "postgres: a row is found by the values of it, and read whole" {
  on_postgres(a_value_is_found_by_itself)
}

///|
/// A parameter is meant by its number, not by where it stands, and may stand twice.
async fn a_parameter_is_its_number(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = Tables::new(@plan.Program::empty(), driver.dialect())
  let p = (ty : @plan.TypePlan, n : Int32) => tables.parameter(ty, n)
  let rows = driver.query(
    "SELECT \{p(Text(0, 9), 2)}, \{p(Int, 1)}, \{p(Text(0, 9), 2)}",
    [tables.bind(Int, Int(7L)), tables.bind(Text(0, 9), Text("two"))],
  )
  guard rows is [row] else { fail("no row") }
  assert_eq(row.values, [Text("two"), Int(7L), Text("two")])
}

///|
async test "sqlite: a parameter is meant by its number" {
  on_sqlite(a_parameter_is_its_number)
}

///|
async test "postgres: a parameter is meant by its number" {
  on_postgres(a_parameter_is_its_number)
}

///|
test "what is looked up from the row above has no column" {
  let program = program_of([example])
  let with_one : @plan.Program = {
    ..program,
    derived: [
      {
        entity: "Pet",
        column: "latest",
        formula: Lookup({
          from: "Pet",
          hops: [],
          column: "id",
          ty: Id("Person"),
        }),
        source: "Pet",
        by: Refers("mother"),
        where_: Lit(Bool(true)),
      },
    ],
  }
  assert_true(
    Tables::new(program, Sqlite).columns("Pet", "p").contains("latest"),
  )
  assert_false(
    Tables::new(with_one, Sqlite).columns("Pet", "p").contains("latest"),
  )
}

///|
test "a value that does not fit is told by its column alone" {
  let told_of = (t : Table, name : String, value : @plan.Value) => {
    try t.written(t.column(name).unwrap(), value) catch {
      Broken(why) => why
      _ => "another"
    } noraise {
      _ => "taken"
    }
  }
  let every = alone(every)[0]
  let told = (name, value) => told_of(every, name, value)
  // The database would take it, as an erased value is none, and it would be read as erased.
  inspect(
    told_of(alone(person)[0], "name", Null),
    content="not a value of the column Person.name",
  )
  inspect(
    told("code", Int(4711L)),
    content="not a value of the column Every.code",
  )
  inspect(told("whole", Null), content="not a value of the column Every.whole")
  inspect(told("maybe", Gone), content="not a value of the column Every.maybe")
  inspect(
    told("near", Floats([1.0])),
    content="not a value of the column Every.near",
  )
  inspect(
    told("all", Many([Text("4711")])),
    content="not a value of the column Every.all",
  )
}

///|
test "what makes the tables on SQLite" {
  inspect(
    statements(tables_of(program_of([example])), Sqlite)
    .map(s => s.sql)
    .join(";\n"),
    content=(
      #|CREATE TABLE "Person" (
      #|"id" TEXT NOT NULL,
      #|"_version" INTEGER NOT NULL,
      #|"_event" TEXT NOT NULL,
      #|"nick" TEXT,
      #|"nick.erased" INTEGER NOT NULL DEFAULT 0,
      #|"name" TEXT,
      #|"best" TEXT,
      #|"motto" TEXT,
      #|"motto.erased" INTEGER NOT NULL DEFAULT 0,
      #|CONSTRAINT "Person.id" PRIMARY KEY ("id"),
      #|CONSTRAINT "Person.nick.erased" CHECK (NOT ("nick.erased" AND "nick" IS NOT NULL)),
      #|CONSTRAINT "Person.best" FOREIGN KEY ("best") REFERENCES "Pet" ("id") DEFERRABLE INITIALLY DEFERRED,
      #|CONSTRAINT "Person.motto.erased" CHECK (NOT ("motto.erased" AND "motto" IS NOT NULL))
      #|) STRICT;
      #|CREATE TABLE "Pet" (
      #|"id" TEXT NOT NULL,
      #|"_version" INTEGER NOT NULL,
      #|"_event" TEXT NOT NULL,
      #|"keeper" TEXT NOT NULL,
      #|"mother" TEXT,
      #|"latest" TEXT,
      #|CONSTRAINT "Pet.id" PRIMARY KEY ("id"),
      #|CONSTRAINT "Pet.keeper" FOREIGN KEY ("keeper") REFERENCES "Person" ("id") DEFERRABLE INITIALLY DEFERRED,
      #|CONSTRAINT "Pet.mother" FOREIGN KEY ("mother") REFERENCES "Pet" ("id") DEFERRABLE INITIALLY DEFERRED
      #|) STRICT;
      #|CREATE TABLE "Every" (
      #|"id" TEXT NOT NULL,
      #|"_version" INTEGER NOT NULL,
      #|"_event" TEXT NOT NULL,
      #|"text" TEXT NOT NULL,
      #|"maybe" TEXT,
      #|"whole" INTEGER NOT NULL,
      #|"yes" INTEGER NOT NULL,
      #|"time" INTEGER NOT NULL,
      #|"span" INTEGER NOT NULL,
      #|"price" INTEGER NOT NULL,
      #|"json" TEXT NOT NULL,
      #|"photo" TEXT NOT NULL,
      #|"near" TEXT NOT NULL,
      #|"mood" TEXT NOT NULL,
      #|"one" TEXT NOT NULL,
      #|"all" TEXT NOT NULL,
      #|"code" TEXT NOT NULL,
      #|CONSTRAINT "Every.id" PRIMARY KEY ("id")
      #|) STRICT;
      #|CREATE TABLE "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" (
      #|"id" TEXT NOT NULL,
      #|"_version" INTEGER NOT NULL,
      #|"_event" TEXT NOT NULL,
      #|"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaab" TEXT NOT NULL,
      #|"aside" TEXT NOT NULL,
      #|"version" TEXT NOT NULL,
      #|"event" TEXT NOT NULL,
      #|"nick" TEXT,
      #|"nick.erased" INTEGER NOT NULL DEFAULT 0,
      #|"nick_erased" TEXT NOT NULL,
      #|"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" TEXT,
      #|"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.6d8e9d29e2fd" INTEGER NOT NULL DEFAULT 0,
      #|CONSTRAINT "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.a11987a6b20a" PRIMARY KEY ("id"),
      #|CONSTRAINT "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.67472a9e401a" FOREIGN KEY ("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaab") REFERENCES "Person" ("id") DEFERRABLE INITIALLY DEFERRED,
      #|CONSTRAINT "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.539fe1c734e7" CHECK (NOT ("nick.erased" AND "nick" IS NOT NULL)),
      #|CONSTRAINT "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.14254b6d957b" CHECK (NOT ("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.6d8e9d29e2fd" AND "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" IS NOT NULL))
      #|) STRICT;
      #|CREATE INDEX "Person.best" ON "Person" ("best");
      #|CREATE INDEX "Pet.keeper" ON "Pet" ("keeper");
      #|CREATE INDEX "Pet.mother" ON "Pet" ("mother");
      #|CREATE INDEX "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.67472a9e401a" ON "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaab")
    ),
  )
}

///|
test "what makes the tables on PostgreSQL" {
  inspect(
    statements(tables_of(program_of([example])), Postgres)
    .map(s => s.sql)
    .join(";\n"),
    content=(
      #|CREATE TABLE "Person" (
      #|"id" TEXT COLLATE "C" NOT NULL,
      #|"_version" bigint NOT NULL,
      #|"_event" TEXT COLLATE "C" NOT NULL,
      #|"nick" TEXT COLLATE "C",
      #|"nick.erased" boolean NOT NULL DEFAULT false,
      #|"name" TEXT COLLATE "C",
      #|"best" TEXT COLLATE "C",
      #|"motto" TEXT COLLATE "C",
      #|"motto.erased" boolean NOT NULL DEFAULT false,
      #|CONSTRAINT "Person.id" PRIMARY KEY ("id"),
      #|CONSTRAINT "Person.nick.erased" CHECK (NOT ("nick.erased" AND "nick" IS NOT NULL)),
      #|CONSTRAINT "Person.motto.erased" CHECK (NOT ("motto.erased" AND "motto" IS NOT NULL))
      #|);
      #|CREATE TABLE "Pet" (
      #|"id" TEXT COLLATE "C" NOT NULL,
      #|"_version" bigint NOT NULL,
      #|"_event" TEXT COLLATE "C" NOT NULL,
      #|"keeper" TEXT COLLATE "C" NOT NULL,
      #|"mother" TEXT COLLATE "C",
      #|"latest" TEXT COLLATE "C",
      #|CONSTRAINT "Pet.id" PRIMARY KEY ("id")
      #|);
      #|CREATE TABLE "Every" (
      #|"id" TEXT COLLATE "C" NOT NULL,
      #|"_version" bigint NOT NULL,
      #|"_event" TEXT COLLATE "C" NOT NULL,
      #|"text" TEXT COLLATE "C" NOT NULL,
      #|"maybe" TEXT COLLATE "C",
      #|"whole" bigint NOT NULL,
      #|"yes" boolean NOT NULL,
      #|"time" bigint NOT NULL,
      #|"span" bigint NOT NULL,
      #|"price" bigint NOT NULL,
      #|"json" TEXT COLLATE "C" NOT NULL,
      #|"photo" TEXT COLLATE "C" NOT NULL,
      #|"near" vector(3) NOT NULL,
      #|"mood" TEXT COLLATE "C" NOT NULL,
      #|"one" TEXT COLLATE "C" NOT NULL,
      #|"all" TEXT COLLATE "C" NOT NULL,
      #|"code" TEXT COLLATE "C" NOT NULL,
      #|CONSTRAINT "Every.id" PRIMARY KEY ("id")
      #|);
      #|CREATE TABLE "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" (
      #|"id" TEXT COLLATE "C" NOT NULL,
      #|"_version" bigint NOT NULL,
      #|"_event" TEXT COLLATE "C" NOT NULL,
      #|"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaab" TEXT COLLATE "C" NOT NULL,
      #|"aside" TEXT COLLATE "C" NOT NULL,
      #|"version" TEXT COLLATE "C" NOT NULL,
      #|"event" TEXT COLLATE "C" NOT NULL,
      #|"nick" TEXT COLLATE "C",
      #|"nick.erased" boolean NOT NULL DEFAULT false,
      #|"nick_erased" TEXT COLLATE "C" NOT NULL,
      #|"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" TEXT COLLATE "C",
      #|"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.6d8e9d29e2fd" boolean NOT NULL DEFAULT false,
      #|CONSTRAINT "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.a11987a6b20a" PRIMARY KEY ("id"),
      #|CONSTRAINT "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.539fe1c734e7" CHECK (NOT ("nick.erased" AND "nick" IS NOT NULL)),
      #|CONSTRAINT "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.14254b6d957b" CHECK (NOT ("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.6d8e9d29e2fd" AND "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" IS NOT NULL))
      #|);
      #|ALTER TABLE "Person" ADD CONSTRAINT "Person.best" FOREIGN KEY ("best") REFERENCES "Pet" ("id") DEFERRABLE INITIALLY DEFERRED;
      #|CREATE INDEX "Person.best" ON "Person" ("best");
      #|ALTER TABLE "Pet" ADD CONSTRAINT "Pet.keeper" FOREIGN KEY ("keeper") REFERENCES "Person" ("id") DEFERRABLE INITIALLY DEFERRED;
      #|CREATE INDEX "Pet.keeper" ON "Pet" ("keeper");
      #|ALTER TABLE "Pet" ADD CONSTRAINT "Pet.mother" FOREIGN KEY ("mother") REFERENCES "Pet" ("id") DEFERRABLE INITIALLY DEFERRED;
      #|CREATE INDEX "Pet.mother" ON "Pet" ("mother");
      #|ALTER TABLE "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ADD CONSTRAINT "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.67472a9e401a" FOREIGN KEY ("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaab") REFERENCES "Person" ("id") DEFERRABLE INITIALLY DEFERRED;
      #|CREATE INDEX "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.67472a9e401a" ON "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaab")
    ),
  )
}
