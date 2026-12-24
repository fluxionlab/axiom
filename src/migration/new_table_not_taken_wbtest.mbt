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
    let engine = MigrationEngine::new()
    oon_install(oon_controller(driver))
    let stop = async fn(ctrl : @runtime.Controller) raise Error {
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
    let other = @core.Entity::new("Other", properties=[])
    // Twice, so that the record of a table outlives a second run.
    stop(oon_controller(driver, entities=[oon_entity("Note")]))
    stop(oon_controller(driver, entities=[other]))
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
