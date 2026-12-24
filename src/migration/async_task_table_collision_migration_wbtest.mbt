// The migration engine creates the asynchronous task tables of the schema it
// installs or migrates to, and clears their unapplied tasks with
// `DELETE ... WHERE status IN ('pending', 'success')`. A task table named like
// an entity's table would make those statements act on the entity's rows. These
// tests check that `migrate`, `setup` and `create_migration_baseline` refuse
// such a schema before any DDL, on SQLite and PostgreSQL, and leave the
// entity's rows as they were.

///|
/// Entities `Tk` (status, label) and `Shadow` (name, tag). With `task_table`,
/// `Shadow.tag` is an asynchronous Custom computation whose task table is
/// `task_table` (`""` selects the default name).
fn migration_collision_schema(task_table : String?) -> @core.Schema raise Error {
  let bindings = match task_table {
    Some(name) =>
      [
        @core.ComputationBinding::new(
          id=Some("shadow_tag"),
          target=@core.BindingTarget::Property(record="Shadow", property="tag"),
          spec=@core.ComputationSpec::Custom(
            @core.CustomComputationSpec::new(
              name="shadow_tag",
              async_config=Some(@core.AsyncConfig::new(task_record_name=name)),
            ),
          ),
        ),
      ]
    None => []
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "async_task_table_collision_migration",
      entities=[
        @core.Entity::new("Tk", properties=[
          @core.Property::string("status"),
          @core.Property::string("label"),
        ]),
        @core.Entity::new("Shadow", properties=[
          @core.Property::string("name"),
          @core.Property::string("tag", nullable=true),
        ]),
      ],
      computation_bindings=bindings,
    ),
  ])
}

///|
fn migration_collision_outcome(err : Error) -> String {
  match err {
    MigrationError::Runtime(@runtime.RuntimeError::Unsupported(_))
    | MigrationError::Storage(Unsupported(_)) => "rejected"
    _ => "other error: " + @debug.to_string(err)
  }
}

///|
async fn migration_collision_rows(
  controller : @runtime.Controller,
) -> Array[(String, String)] {
  let rows = controller
    .find_records("Tk")
    .map(fn(r) {
      (
        r.get("label").bind(@driver.SqlValue::as_text).unwrap_or("?"),
        r.get("status").bind(@driver.SqlValue::as_text).unwrap_or("?"),
      )
    })
  rows.sort()
  rows
}

///|
/// Installs the schema without the asynchronous computation and writes three
/// `Tk` rows (`pending`, `done`, `success`), then migrates to the schema whose
/// `Shadow.tag` names `task_table` as its task table. Returns the outcome of the
/// migration and the `Tk` rows afterwards.
async fn run_migration_collision(
  driver : &@driver.DatabaseDriver,
  task_table : String,
) -> (String, Array[(String, String)]) raise Error {
  let engine = MigrationEngine::new()
  let ctrl1 = @runtime.Controller::new(migration_collision_schema(None), driver)
  let _ = engine.setup(ctrl1, options=SetupMigrationOptions::install())
  let writer = ctrl1.test_writer(@test_support.TestCap::mint())
  for p in [("t1", "pending"), ("t2", "done"), ("t3", "success")] {
    let _ = writer.create_fact(
      "Tk",
      Map([
        ("label", @driver.SqlValue::Text(p.0)),
        ("status", @driver.SqlValue::Text(p.1)),
      ]),
    )
  }
  let ctrl2 = @runtime.Controller::new(
    migration_collision_schema(Some(task_table)),
    driver,
  )
  let outcome = try {
    let diff = engine.generate_migration_diff(ctrl2)
    let approved = approve_migration_diff(diff, exec_test_build_decisions(diff))
    let _ = engine.migrate(
      ctrl2,
      options=MigrationOptions::new(
        approved_diff=Some(approved),
        handlers=MigrationHandlers::new(
          async_completion=Map([("default_async_handler", fn(_hctx) { None })]),
        ),
      ),
    )
    "accepted"
  } catch {
    err => migration_collision_outcome(err)
  }
  (outcome, migration_collision_rows(ctrl1))
}

///|
let migration_collision_seeded_rows : Array[(String, String)] = [
  ("t1", "pending"),
  ("t2", "done"),
  ("t3", "success"),
]

///|
async test "async task table collision: migrating to a task table named like an entity's table is refused on SQLite and PostgreSQL and the entity's rows stay" {
  let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let on_sqlite = run_migration_collision(sqlite, "Tk")
  sqlite.close()
  let on_postgres = @driver.with_isolated_pg_db(
    "async_task_table_collision_migration",
    async fn(pg) {
      let driver : &@driver.DatabaseDriver = pg
      run_migration_collision(driver, "Tk")
    },
  )
  let expected = ("rejected", migration_collision_seeded_rows)
  assert_eq((on_sqlite, on_postgres), (expected, expected))
}

///|
async test "async task table collision: installing or baselining a schema whose task table is named like an entity's table is refused before any table is created" {
  let outcomes : Array[(String, String, Array[String])] = []
  for step in ["setup(install)", "create_migration_baseline"] {
    let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    let ctrl = @runtime.Controller::new(
      migration_collision_schema(Some("Tk")),
      driver,
    )
    let engine = MigrationEngine::new()
    let outcome = try {
      if step == "setup(install)" {
        let _ = engine.setup(ctrl, options=SetupMigrationOptions::install())
      } else {
        let _ = engine.create_migration_baseline(ctrl)
      }
      "accepted"
    } catch {
      err => migration_collision_outcome(err)
    }
    let tables = driver
      .query(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' ORDER BY name",
        [],
      )
      .map(fn(r) {
        r.get("name").bind(@driver.SqlValue::as_text).unwrap_or("?")
      })
    driver.close()
    outcomes.push((step, outcome, tables))
  }
  assert_eq(outcomes, [
    ("setup(install)", "rejected", []),
    ("create_migration_baseline", "rejected", []),
  ])
}

///|
async test "async task table collision control: migrating to the default task table name is accepted on SQLite and PostgreSQL and touches no entity row" {
  let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let on_sqlite = run_migration_collision(sqlite, "")
  sqlite.close()
  let on_postgres = @driver.with_isolated_pg_db(
    "async_task_table_collision_migration_control",
    async fn(pg) {
      let driver : &@driver.DatabaseDriver = pg
      run_migration_collision(driver, "")
    },
  )
  let expected = ("accepted", migration_collision_seeded_rows)
  assert_eq((on_sqlite, on_postgres), (expected, expected))
}
