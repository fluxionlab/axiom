// `CREATE TABLE IF NOT EXISTS` leaves a table that is there as it is. A
// migration that adds a record whose table is in the database already would put
// the record's rows among somebody else's; it is refused before it begins,
// unless the table is one this migration made before it was interrupted.

///|
fn ntt_pairs() -> @core.Relation {
  @core.Relation::new(
    name=Some("Pair"),
    source="Item",
    source_property="notes",
    target="Note",
    target_property="items",
    cardinality=ManyToMany,
  )
}

///|
async test "a migration does not take a table that is there already for a new record's" {
  let cases = [
    ("table", "CREATE TABLE \"Note\" (\"id\" TEXT PRIMARY KEY, \"label\" TEXT)"),
    (
      "table in another case", "CREATE TABLE \"note\" (\"id\" TEXT PRIMARY KEY, \"label\" TEXT)",
    ),
    ("view", "CREATE VIEW \"Note\" AS SELECT 'v' AS \"id\", 'v' AS \"label\""),
    ("index", "CREATE INDEX \"Note\" ON \"Item\" (\"n\")"),
    (
      "links", "CREATE TABLE \"rel_Pair\" (\"id\" TEXT PRIMARY KEY, \"source_id\" TEXT, \"target_id\" TEXT)",
    ),
  ]
  for case in cases {
    let (what, by_hand) = case
    iskm_on_both("new_table_taken", async fn(driver) {
      oon_install(oon_controller(driver))
      let _ = driver.execute(by_hand, [])
      let before = oon_names(driver)
      let ctrl = oon_controller(driver, entities=[oon_entity("Note")], relations=[
        ntt_pairs(),
      ])
      let outcome = oon_outcome(async fn() raise Error { upk_migrate(ctrl) })
      assert_eq(
        (what, outcome.has_prefix("refused: "), outcome.contains("already")),
        (what, true, true),
      )
      assert_eq((what, oon_names(driver)), (what, before))
    })
  }
}

///|
async test "a new record does not take over the table of one that goes" {
  iskm_on_both("new_table_of_old", async fn(driver) {
    oon_install(oon_controller(driver, entities=[oon_entity("Note")]))
    let _ = driver.execute(
      "INSERT INTO \"Note\" (\"id\", \"label\") VALUES ('a', 'kept')",
      [],
    )
    let ctrl = oon_controller(driver, entities=[oon_entity("NOTE")])
    let outcome = oon_outcome(async fn() raise Error { upk_migrate(ctrl) })
    assert_eq(
      (
        outcome.has_prefix("refused: "),
        outcome.contains("'NOTE'"),
        outcome.contains("'Note'"),
      ),
      (true, true, true),
    )
    assert_eq(upk_first(driver, "SELECT \"label\" FROM \"Note\""), "kept")
  })
}

///|
/// Migrates with a fault after the `call`-th statement, then again without one.
/// The statement at which it stopped, or `None` when there were fewer.
async fn ntt_interrupted(
  inner : &@driver.DatabaseDriver,
  call : Int32,
) -> String? raise Error {
  let v2 = (driver : &@driver.DatabaseDriver) => {
    oon_controller(driver, entities=[oon_entity("Note")], relations=[
      ntt_pairs(),
    ])
  }
  oon_install(oon_controller(inner))
  let faulty = FaultInjectingDriver::wrap(
    inner,
    fail_on_call=0,
    fail_after_execute=true,
    hard_kill_after_trigger=true,
  )
  let engine = MigrationEngine::new()
  let ctrl = v2(faulty)
  let diff = engine.generate_migration_diff(ctrl)
  let options = MigrationOptions::new(
    approved_diff=Some(
      approve_migration_diff(diff, exec_test_build_decisions(diff)),
    ),
  )
  faulty.arm(call)
  let finished = try {
    let _ = engine.migrate(ctrl, options~)
    true
  } catch {
    _ => false
  }
  let stopped_at = faulty.triggered_sql()
  // After its last statement there is nothing left to go on with.
  if !finished &&
    !(load_latest_migration_run(inner) is Some({ status: Succeeded, .. })) {
    let _ = engine.migrate(v2(inner), options~) catch {
      err => fail("after \{stopped_at.unwrap_or("")}: \{@debug.to_string(err)}")
    }
  }
  let ctrl = v2(inner)
  let _ = engine.setup(ctrl, options=SetupMigrationOptions::attach())
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  let _ = writer.create_fact("Note", Map([("label", Text("new"))]))
  assert_eq(upk_first(inner, "SELECT \"label\" FROM \"Note\""), "new")
  assert_eq(upk_first(inner, "SELECT count(*) FROM \"rel_Pair\""), "0")
  stopped_at
}

///|
async test "a migration interrupted anywhere knows the tables it made when it goes on" {
  let stops : Map[String, Bool] = Map([])
  let mut call = 1
  while true {
    let sqlite = @driver.SqliteDriver::open_memory()
    let driver : &@driver.DatabaseDriver = sqlite
    let stopped_at = ntt_interrupted(driver, call)
    driver.close()
    guard stopped_at is Some(sql) else { break }
    stops[sql] = true
    call = call + 1
  }
  let after = (start : String) => stops.keys().any(sql => sql.has_prefix(start))
  assert_true(after("CREATE TABLE IF NOT EXISTS \"Note\""))
  assert_true(after("CREATE TABLE IF NOT EXISTS \"rel_Pair\""))
  // On PostgreSQL, at the statements that make the tables and the ones after.
  let _ : Unit = @driver.with_isolated_pg_db("new_table_interrupted", async fn(
    pg,
  ) {
    let driver : &@driver.DatabaseDriver = pg
    let reached : Array[String] = []
    let mut call = 1
    while call < 40 {
      let _ = driver.execute("DROP SCHEMA public CASCADE", [])
      let _ = driver.execute("CREATE SCHEMA public", [])
      guard ntt_interrupted(driver, call) is Some(sql) else { break }
      reached.push(sql)
      call = call + 1
    }
    assert_true(
      reached
      .iter()
      .any(sql => sql.has_prefix("CREATE TABLE IF NOT EXISTS \"rel_Pair\"")),
    )
  })
}

///|
async test "tables a discarded migration made are free for the next one" {
  iskm_on_both("new_table_discarded", async fn(driver) {
    oon_install(oon_controller(driver))
    let other = @core.Entity::new("Other", properties=[])
    // Twice, so that the record of a table outlives a second run.
    ntt_discarded(driver, oon_controller(driver, entities=[oon_entity("Note")]))
    ntt_discarded(driver, oon_controller(driver, entities=[other]))
    // Another shape than the one the discarded migration made.
    let changed = @core.Entity::new("Note", properties=[
      @core.Property::string("label", nullable=true),
      @core.Property::string("more", nullable=true),
    ])
    let outcome = oon_outcome(async fn() raise Error {
      upk_migrate(oon_controller(driver, entities=[changed]))
    })
    assert_eq(
      (outcome.has_prefix("refused: "), outcome.contains("'more'")),
      (true, true),
    )
    upk_migrate(oon_controller(driver, entities=[oon_entity("Note"), other]))
    let kept = "SELECT count(*) FROM \"\{migration_op_log_table_name}\" WHERE \"migration_id\" = 'discarded-runs'"
    assert_eq(upk_first(driver, kept), "0")
  })
}

///|
/// Begins a migration to `ctrl`, stops it when the schema has been changed, and
/// discards it.
async fn ntt_discarded(
  driver : &@driver.DatabaseDriver,
  ctrl : @runtime.Controller,
) -> Unit raise Error {
  let engine = MigrationEngine::new()
  let diff = engine.generate_migration_diff(ctrl)
  let stopped = try {
    let _ = engine.migrate(
      ctrl,
      options=MigrationOptions::new(
        approved_diff=Some(
          approve_migration_diff(diff, exec_test_build_decisions(diff)),
        ),
        fault_injector=Some(
          MigrationFaultInjector::at_point(AfterSchemaApplied),
        ),
      ),
    )
    false
  } catch {
    MigrationError::FaultInjected(..) => true
    err => raise err
  }
  assert_true(stopped)
  let run = load_unfinished_migration_run(driver).unwrap()
  assert_true(discard_unfinished_migration_run(driver, run.id))
}

///|
async test "a table or a column a discarded migration made is used only by the definition it was made by" {
  let note = (property : @core.Property, checks : Array[@core.CheckConstraint]) => {
    @core.Entity::new("Note", properties=[property], check_constraints=checks)
  }
  let small = (limit : Int64) => {
    @core.CheckConstraint::new(
      "small",
      Compare(op=Lt, lhs=Column("q"), rhs=IntLit(limit)),
    )
  }
  let of = (cardinality : @core.Cardinality) => {
    @core.Relation::new(
      name=Some("Of"),
      source="Note",
      source_property="item",
      target="Item",
      target_property="notes",
      cardinality~,
    )
  }
  let q = @core.Property::int("q", nullable=true)
  // what the next version has instead, and whether it can use the table
  let nexts = [
    ("the same", note(q, [small(10L)]), of(OneToOne), true),
    (
      "another type",
      note(@core.Property::string("q", nullable=true), []),
      of(OneToOne),
      false,
    ),
    (
      "a finer number",
      note(@core.Property::decimal("q", precision=12, scale=2, nullable=true), []),
      of(OneToOne),
      false,
    ),
    (
      "a required column",
      note(@core.Property::int("q", nullable=false), [small(10L)]),
      of(OneToOne),
      false,
    ),
    ("another check", note(q, [small(20L)]), of(OneToOne), false),
    ("no check", note(q, []), of(OneToOne), false),
    ("more for one", note(q, [small(10L)]), of(ManyToOne), false),
    ("links", note(q, [small(10L)]), of(ManyToMany), false),
  ]
  for next in nexts {
    let (what, entity, relation, fits) = next
    iskm_on_both("new_table_other_shape", async fn(driver) {
      oon_install(oon_controller(driver))
      ntt_discarded(
        driver,
        oon_controller(driver, entities=[note(q, [small(10L)])], relations=[
          of(OneToOne),
        ]),
      )
      let ctrl = oon_controller(driver, entities=[entity], relations=[relation])
      let outcome = oon_outcome(async fn() raise Error { upk_migrate(ctrl) })
      assert_eq(
        (what, outcome == "done", outcome.has_prefix("refused: ")),
        (what, fits, !fits),
      )
      if !fits {
        // As the error says.
        let _ = driver.execute("DROP TABLE \"Note\"", [])
        upk_migrate(
          oon_controller(driver, entities=[entity], relations=[relation]),
        )
      }
    })
  }
  // Rows a discarded migration has put there are not the next one's.
  iskm_on_both("new_table_with_rows", async fn(driver) {
    oon_install(oon_controller(driver))
    let ctrl = oon_controller(driver, entities=[note(q, [])])
    ntt_discarded(driver, ctrl)
    let _ = driver.execute("INSERT INTO \"Note\" (\"id\") VALUES ('left')", [])
    let outcome = oon_outcome(async fn() raise Error { upk_migrate(ctrl) })
    assert_eq(
      (outcome.has_prefix("refused: "), outcome.contains("rows in it")),
      (true, true),
    )
  })
  // A new column of a table that stays.
  iskm_on_both("new_column_other_type", async fn(driver) {
    let with_q = (property : @core.Property) => {
      oon_controller(driver, entities=[
        @core.Entity::new("Old", properties=[property]),
      ])
    }
    oon_install(
      oon_controller(driver, entities=[@core.Entity::new("Old", properties=[])]),
    )
    ntt_discarded(driver, with_q(q))
    let outcome = oon_outcome(async fn() raise Error {
      upk_migrate(with_q(@core.Property::string("q", nullable=true)))
    })
    assert_eq(
      (outcome.has_prefix("refused: "), outcome.contains("the column 'q'")),
      (true, true),
    )
    upk_migrate(with_q(q))
  })
}

///|
/// A relation of many `source` to one `target`, or of one.
fn ntt_relation(
  name : String,
  source : String,
  target : String,
  cardinality~ : @core.Cardinality = ManyToOne,
) -> @core.Relation {
  @core.Relation::new(
    name=Some(name),
    source~,
    source_property=name.to_lower(),
    target~,
    target_property="of_" + name.to_lower(),
    cardinality~,
  )
}

///|
async test "what a discarded migration made with other references or indexes is not used" {
  let named = (name : String) => @core.Entity::new(name, properties=[])
  // Two entities that refer to each other: one of the references has to wait
  // until both tables are there.
  let circle = (first : String, second : String) => {
    (
      [named("Note"), named("Page"), named("Leaf")],
      [
        ntt_relation("On", "Note", first),
        ntt_relation("Cover", "Page", second),
        ntt_relation("Of", "Leaf", "Note"),
      ],
    )
  }
  // A new column of a table that stays.
  let column = (target : String, cardinality : @core.Cardinality) => {
    ([], [ntt_relation("On", "Item", target, cardinality~)])
  }
  // what the discarded migration made, and what the next one would
  let cases = [
    ("the circle again", circle("Page", "Note"), circle("Page", "Note"), true),
    (
      "one refers to another",
      circle("Page", "Note"),
      circle("Leaf", "Note"),
      false,
    ),
    ("the other does", circle("Page", "Note"), circle("Page", "Leaf"), false),
    ("the column again", column("Old", OneToOne), column("Old", OneToOne), true),
    (
      "a column for more than one",
      column("Old", OneToOne),
      column("Old", ManyToOne),
      false,
    ),
    (
      "a column for one only",
      column("Old", ManyToOne),
      column("Old", OneToOne),
      false,
    ),
    (
      "a column that refers to another",
      column("Old", ManyToOne),
      column("Older", ManyToOne),
      false,
    ),
  ]
  for item in cases {
    let (what, made, wanted, fits) = item
    iskm_on_both("new_other_references", async fn(driver) {
      let version = (parts : (Array[@core.Entity], Array[@core.Relation])) => {
        oon_controller(
          driver,
          entities=[named("Old"), named("Older"), ..parts.0],
          relations=parts.1,
        )
      }
      oon_install(version(([], [])))
      ntt_discarded(driver, version(made))
      let outcome = oon_outcome(async fn() raise Error {
        upk_migrate(version(wanted))
      })
      assert_eq(
        (what, outcome == "done", outcome.has_prefix("refused: ")),
        (what, fits, !fits),
      )
    })
  }
}

///|
async test "a table or a column a discarded migration made is not used once somebody has changed it" {
  let q = @core.Property::int("q", nullable=true)
  let version = (driver : &@driver.DatabaseDriver) => {
    oon_controller(
      driver,
      entities=[
        @core.Entity::new("Old", properties=[q]),
        @core.Entity::new("Note", properties=[q], check_constraints=[
          @core.CheckConstraint::new(
            "small",
            Compare(op=Lt, lhs=Column("q"), rhs=IntLit(10L)),
          ),
        ]),
      ],
      relations=[
        ntt_relation("Of", "Note", "Item"),
        ntt_relation("Pair", "Note", "Item", cardinality=ManyToMany),
      ],
    )
  }
  let as_made = "(\"id\" TEXT PRIMARY KEY, \"q\" INTEGER, \"of\" TEXT REFERENCES \"Item\" (\"id\")"
  let trigger = "CREATE TRIGGER \"mine\" AFTER INSERT ON \"Note\" "
  // what somebody did, on which dialects, and whether the table can be used
  let changes : Array[(String, Array[String], @driver.Dialect?, Bool)] = [
    ("nothing", [], None, true),
    ("an index less", ["DROP INDEX \"idx_rel_Pair_source\""], None, true),
    ("a column", ["ALTER TABLE \"Note\" ADD COLUMN extra TEXT"], None, false),
    (
      "a column of the links",
      ["ALTER TABLE \"rel_Pair\" ADD COLUMN extra TEXT DEFAULT 'x'"],
      None,
      false,
    ),
    (
      "without the check",
      ["DROP TABLE \"Note\"", "CREATE TABLE \"Note\" \{as_made})"],
      Some(Sqlite),
      false,
    ),
    (
      "without the check",
      ["ALTER TABLE \"Note\" DROP CONSTRAINT \"axiom_chk_Note_small\""],
      Some(Postgres),
      false,
    ),
    (
      "a view",
      [
        "DROP TABLE \"rel_Pair\"", "CREATE VIEW \"rel_Pair\" AS SELECT 1 AS \"id\"",
      ],
      None,
      false,
    ),
    ("an index", ["CREATE INDEX mine ON \"Note\" (\"q\")"], None, false),
    ("a trigger", [trigger + "BEGIN SELECT 1; END"], Some(Sqlite), false),
    (
      "a trigger",
      [
        trigger +
        "FOR EACH ROW EXECUTE FUNCTION suppress_redundant_updates_trigger()",
      ].map(sql => {
        sql
        .replace(old="INSERT", new="UPDATE")
        .replace(old="AFTER", new="BEFORE")
      }),
      Some(Postgres),
      false,
    ),
    (
      "a default",
      ["ALTER TABLE \"Note\" ALTER COLUMN \"q\" SET DEFAULT 5"],
      Some(Postgres),
      false,
    ),
    (
      "a constraint",
      ["ALTER TABLE \"Note\" ADD CONSTRAINT mine UNIQUE (\"q\")"],
      Some(Postgres),
      false,
    ),
    (
      "a check of the new column",
      ["ALTER TABLE \"Old\" ADD CONSTRAINT mine CHECK (\"q\" > 5)"],
      Some(Postgres),
      false,
    ),
    (
      "the new column with a check",
      [
        "ALTER TABLE \"Old\" DROP COLUMN \"q\"", "ALTER TABLE \"Old\" ADD COLUMN \"q\" INTEGER CHECK (\"q\" > 5)",
      ],
      Some(Sqlite),
      false,
    ),
  ]
  let wrong : Array[String] = []
  for change in changes {
    let (what, by_hand, only, fits) = change
    iskm_on_both("new_table_changed", async fn(driver) {
      if only is Some(dialect) && dialect != driver.dialect() {
        return
      }
      oon_install(
        oon_controller(driver, entities=[
          @core.Entity::new("Old", properties=[]),
        ]),
      )
      ntt_discarded(driver, version(driver))
      let _ = driver.execute("SELECT 1", [])
      for sql in by_hand {
        let _ = driver.execute(sql, [])
      }
      let outcome = oon_outcome(async fn() raise Error {
        upk_migrate(version(driver))
      })
      let expected = if fits { "done" } else { "refused: " }
      if !outcome.has_prefix(expected) ||
        load_unfinished_migration_run(driver) is Some(_) {
        wrong.push("\{@debug.to_string(driver.dialect())}, \{what}: \{outcome}")
      }
    })
  }
  assert_eq(wrong, [])
}

///|
async test "a new column that is there already takes NULL and has nobody's values" {
  let q = @core.Property::int("q", nullable=true)
  // what is done to the column a discarded migration made, and what the error says
  let cases = [
    (["UPDATE \"Item\" SET \"q\" = 1"], "left values in it"),
    (
      [
        "ALTER TABLE \"Item\" DROP COLUMN \"q\"", "ALTER TABLE \"Item\" ADD COLUMN \"q\" BIGINT NOT NULL DEFAULT 0",
      ],
      "takes no NULL",
    ),
  ]
  for item in cases {
    let (by_hand, said) = item
    iskm_on_both("new_column_with_values", async fn(driver) {
      let with_q = (properties : Array[@core.Property]) => {
        @computations.new_controller(
          @core.Schema::compile([
            @core.SchemaModule::new("ntt", entities=[
              @core.Entity::new("Item", properties~),
            ]),
          ]),
          driver,
        )
      }
      oon_install(with_q([]))
      let _ = driver.execute("INSERT INTO \"Item\" (\"id\") VALUES ('i1')", [])
      ntt_discarded(driver, with_q([q]))
      for sql in by_hand {
        let _ = driver.execute(sql, [])
      }
      let outcome = oon_outcome(async fn() raise Error {
        upk_migrate(with_q([q]))
      })
      assert_eq(
        (said, outcome.has_prefix("refused: "), outcome.contains(said)),
        (said, true, true),
      )
    })
  }
}

///|
async test "making a table anew does not drop somebody else's table" {
  let sqlite = @driver.SqliteDriver::open_memory()
  let driver : &@driver.DatabaseDriver = sqlite
  oon_install(oon_controller(driver))
  for
    sql in [
      "CREATE TABLE \"__axiom_shadow_Item\" (\"a\" TEXT)", "INSERT INTO \"__axiom_shadow_Item\" VALUES ('kept')",
    ] {
    let _ = driver.execute(sql, [])
  }
  let ctrl = oon_controller(driver, finer=true)
  let outcome = oon_outcome(async fn() raise Error { upk_migrate(ctrl) })
  assert_eq(
    upk_first(driver, "SELECT \"a\" FROM \"__axiom_shadow_Item\""),
    "kept",
  )
  assert_eq(
    (outcome.has_prefix("refused: "), outcome.contains("__axiom_shadow_Item")),
    (true, true),
  )
  driver.close()
}
