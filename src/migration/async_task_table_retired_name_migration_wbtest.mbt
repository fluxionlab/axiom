// A migration also acts on the asynchronous task tables the previous
// `_MigrationManifest_` records: when the new schema no longer declares a
// computation's task table, `migrate` clears that table's unapplied tasks with
// `DELETE ... WHERE status IN ('pending', 'success')`. If that old task table
// name is the physical name of a table of the new schema, the migration would
// act on that table. Two start states reach it:
//
// - (e1) the old task table `Tk` was created by the asynchronous engine on a
//   database whose schema has no `Tk` entity; the new schema drops the
//   asynchronous computation and adds the entity `Tk`.
// - (e2) the previous manifest records `Tk` both as an entity's table and as a
//   task table; the new schema drops the asynchronous computation. The setup
//   and baseline entry points refuse to record such a manifest
//   (`async_task_table_collision_migration_wbtest.mbt`), but the public
//   `build_migration_manifest` and `save_migration_manifest` record it for a
//   database a `Controller::setup` without the asynchronous engine created.
//
// Both must be refused before any statement, on SQLite and PostgreSQL, and
// `Tk`'s rows must stay as they were.

///|
/// The schema of (e1) before the migration: `Shadow.tag` is an asynchronous
/// Custom computation whose task table is `Tk`; there is no `Tk` entity.
fn retired_name_v1() -> @core.Schema raise Error {
  @core.Schema::compile([
    @core.SchemaModule::new(
      "async_task_table_retired_name",
      entities=[
        @core.Entity::new("Shadow", properties=[
          @core.Property::string("name"),
          @core.Property::string("tag", nullable=true),
        ]),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("shadow_tag"),
          target=@core.BindingTarget::Property(record="Shadow", property="tag"),
          spec=@core.ComputationSpec::Custom(
            @core.CustomComputationSpec::new(
              name="shadow_tag",
              async_config=Some(@core.AsyncConfig::new(task_record_name="Tk")),
            ),
          ),
        ),
      ],
    ),
  ])
}

///|
/// The schema of (e1) after the migration: no asynchronous computation, and an
/// entity `Tk`.
fn retired_name_v2() -> @core.Schema raise Error {
  @core.Schema::compile([
    @core.SchemaModule::new("async_task_table_retired_name", entities=[
      @core.Entity::new("Shadow", properties=[
        @core.Property::string("name"),
        @core.Property::string("tag", nullable=true),
      ]),
      @core.Entity::new("Tk", properties=[
        @core.Property::string("status"),
        @core.Property::string("label", nullable=true),
      ]),
    ]),
  ])
}

///|
/// Generates, approves and runs the migration to `controller`'s schema; the
/// outcome as `migration_collision_outcome` names it, or that the entity's table is
/// in the database already.
async fn retired_name_migrate(controller : @runtime.Controller) -> String {
  let engine = MigrationEngine::new()
  try {
    let diff = engine.generate_migration_diff(controller)
    let approved = approve_migration_diff(diff, exec_test_build_decisions(diff))
    let _ = engine.migrate(
      controller,
      options=MigrationOptions::new(
        approved_diff=Some(approved),
        handlers=MigrationHandlers::new(
          async_completion=Map([("default_async_handler", fn(_hctx) { None })]),
        ),
      ),
    )
    "accepted"
  } catch {
    MigrationError::Storage(Unsupported(reason)) if reason.contains(
        "the table 'Tk' of the new entity 'Tk' cannot be made",
      ) => "rejected: the table is there already"
    err => migration_collision_outcome(err)
  }
}

///|
/// The `status` of every row of the physical table `Tk`, sorted.
async fn retired_name_statuses(
  driver : &@driver.DatabaseDriver,
) -> Array[String] raise Error {
  let rows = driver
    .query(
      "SELECT \"status\" FROM " + driver.dialect().quote_identifier("Tk"),
      [],
    )
    .map(fn(r) {
      r.get("status").bind(@driver.SqlValue::as_text).unwrap_or("?")
    })
  rows.sort()
  rows
}

///|
/// The (e1) start state: installs `retired_name_v1`, lets the asynchronous
/// engine create its task table `Tk` and puts three tasks into it (`pending`,
/// `success`, `failed`).
async fn retired_name_e1_start(
  driver : &@driver.DatabaseDriver,
) -> Unit raise Error {
  let v1 = retired_name_v1()
  let _ = MigrationEngine::new().setup(
    between_controller(v1, driver),
    options=SetupMigrationOptions::install(),
  )
  let ctrl1 = @computations.new_controller(v1, driver)
  let async_engine = @async_computations.AsyncComputationEngine::new()
  async_engine.register(
    @async_computations.AsyncComputationDef::new(
      "shadow_tag",
      @runtime.ComputationTarget::Property(entity="Shadow", property="tag"),
      config=@core.AsyncConfig::new(task_record_name="Tk"),
      skip_setup_init=Some(true),
      compute=fn(_ctx, _id) {
        @async_computations.AsyncComputeOutcome::Async(
          args=Json::object(Map([])),
          freshness_key=None,
        )
      },
      async_return=fn(_rc, _args, _result) {
        @async_computations.AsyncReturnApplyResult::NoOp
      },
    ),
  )
  async_engine.attach(ctrl1)
  ctrl1.setup()
  for status in ["pending", "success", "failed"] {
    let _ = driver.execute(
      "INSERT INTO " +
      driver.dialect().quote_identifier("Tk") +
      " (\"status\", \"args\", \"freshness_key\", \"host_record_id\") VALUES ('" +
      status +
      "', '{}', 'k', 'h1')",
      [],
    )
  }
}

///|
/// (e1): from `retired_name_e1_start`, migrates to `retired_name_v2`. Returns
/// the outcome and the statuses left in `Tk`.
async fn run_retired_name_e1(
  driver : &@driver.DatabaseDriver,
) -> (String, Array[String]) raise Error {
  retired_name_e1_start(driver)
  let outcome = retired_name_migrate(
    @computations.new_controller(retired_name_v2(), driver),
  )
  (outcome, retired_name_statuses(driver))
}

///|
/// (e2): `Controller::setup` without the asynchronous engine creates the tables
/// of `migration_collision_schema(Some("Tk"))`, whose manifest
/// (`build_migration_manifest`) is recorded with `save_migration_manifest`;
/// three `Tk` rows are written (`pending`, `done`, `success`). Then migrates to
/// the schema without the asynchronous computation. Returns the outcome and the
/// `Tk` rows.
async fn run_retired_name_e2(
  driver : &@driver.DatabaseDriver,
) -> (String, Array[(String, String)]) raise Error {
  let v1 = migration_collision_schema(Some("Tk"))
  let ctrl1 = between_controller(v1, driver)
  ctrl1.setup()
  save_migration_manifest(driver, build_migration_manifest(v1), 1000L)
  let writer = ctrl1.test_writer(@test_support.TestCap::mint())
  for p in migration_collision_seeded_rows {
    let _ = writer.create_fact(
      "Tk",
      Map([
        ("label", @driver.SqlValue::Text(p.0)),
        ("status", @driver.SqlValue::Text(p.1)),
      ]),
    )
  }
  let outcome = retired_name_migrate(
    @computations.new_controller(migration_collision_schema(None), driver),
  )
  (outcome, migration_collision_rows(ctrl1))
}

///|
async test "async task table retired name: migrating to an entity named like the previous manifest's task table is refused on SQLite and PostgreSQL and the table's rows stay" {
  let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let on_sqlite = run_retired_name_e1(sqlite)
  sqlite.close()
  let on_postgres = @driver.with_isolated_pg_db(
    "async_task_table_retired_name_e1",
    async fn(pg) {
      let driver : &@driver.DatabaseDriver = pg
      run_retired_name_e1(driver)
    },
  )
  let expected = (
    "rejected: the table is there already",
    ["failed", "pending", "success"],
  )
  assert_eq((on_sqlite, on_postgres), (expected, expected))
}

///|
async test "async task table retired name: a previous manifest whose task table is an entity's table is refused by migrate on SQLite and PostgreSQL and the entity's rows stay" {
  let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let on_sqlite = run_retired_name_e2(sqlite)
  sqlite.close()
  let on_postgres = @driver.with_isolated_pg_db(
    "async_task_table_retired_name_e2",
    async fn(pg) {
      let driver : &@driver.DatabaseDriver = pg
      run_retired_name_e2(driver)
    },
  )
  let expected = ("rejected", migration_collision_seeded_rows)
  assert_eq((on_sqlite, on_postgres), (expected, expected))
}

///|
/// Control: the (e1) start state (`retired_name_e1_start`) migrating to a schema whose new entity is
/// `Tk2`. The migration goes through and clears the unapplied tasks of the
/// retired task table `Tk` (`pending`, `success`), as it does for any retired
/// task table.
async fn run_retired_name_control(
  driver : &@driver.DatabaseDriver,
) -> (String, Array[String]) raise Error {
  retired_name_e1_start(driver)
  let v2 = @core.Schema::compile([
    @core.SchemaModule::new("async_task_table_retired_name", entities=[
      @core.Entity::new("Shadow", properties=[
        @core.Property::string("name"),
        @core.Property::string("tag", nullable=true),
      ]),
      @core.Entity::new("Tk2", properties=[
        @core.Property::string("status"),
        @core.Property::string("label", nullable=true),
      ]),
    ]),
  ])
  let outcome = retired_name_migrate(@computations.new_controller(v2, driver))
  (outcome, retired_name_statuses(driver))
}

///|
async test "async task table retired name control: retiring a task table whose name is no table of the new schema clears its unapplied tasks on SQLite and PostgreSQL" {
  let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let on_sqlite = run_retired_name_control(sqlite)
  sqlite.close()
  let on_postgres = @driver.with_isolated_pg_db(
    "async_task_table_retired_name_control",
    async fn(pg) {
      let driver : &@driver.DatabaseDriver = pg
      run_retired_name_control(driver)
    },
  )
  let expected = ("accepted", ["failed"])
  assert_eq((on_sqlite, on_postgres), (expected, expected))
}
