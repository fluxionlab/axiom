// A migration knows the task tables the schema's bindings and the previous
// manifest name. An engine whose definition writes the declared columns
// joined into one name ("name,note" for `name` and `note`) used to get a task
// table of its own that neither knows, so the migration that removes the
// computation left its tasks behind. Such a definition is refused before the
// engine touches a task table; the declared table, created by the migration
// engine, keeps its tasks and is what the later migration clears.
// (`between_migrate` and `between_statuses` come from
// `async_task_table_between_migration_wbtest.mbt`, `tidm_def` from
// `async_task_table_target_identity_migration_wbtest.mbt`.)

///|
/// `Acct` (name, note, a, b, c); `declared` puts the asynchronous Custom
/// computation `pp_async` on `Properties(Acct, declared)`.
fn ttkm_schema(declared : Array[String]?) -> @core.Schema raise Error {
  let bindings = match declared {
    Some(properties) =>
      [
        @core.ComputationBinding::new(
          id=Some("pp_async"),
          target=@core.BindingTarget::Properties(
            record="Acct",
            properties=ReadOnlyArray::from_array(properties),
          ),
          spec=@core.ComputationSpec::Custom(
            @core.CustomComputationSpec::new(
              name="pp_async",
              async_config=Some(@core.AsyncConfig::new()),
            ),
          ),
        ),
      ]
    None => []
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "async_task_table_target_key_migration",
      entities=[
        @core.Entity::new(
          "Acct",
          properties=["name", "note", "a", "b", "c"].map(name => {
            @core.Property::string(name, nullable=true)
          }),
        ),
      ],
      computation_bindings=bindings,
    ),
  ])
}

///|
/// The task tables of `driver`, sorted, each with the status of its rows.
async fn ttkm_task_tables(
  driver : &@driver.DatabaseDriver,
) -> Array[(String, Array[String])] raise Error {
  let names : Array[String] = []
  for name, _ in introspect_database_catalog(driver).tables {
    if name.has_prefix("_AsyncTask_") {
      names.push(name)
    }
  }
  names.sort()
  let tables : Array[(String, Array[String])] = []
  for name in names {
    tables.push((name, between_statuses(driver, name)))
  }
  tables
}

///|
#derive(Eq, Debug)
struct TtkmRun {
  /// The outcome of the migration that adds the declaration of `pp_async`.
  declared : String
  /// "accepted", or how attaching the engine and `setup` were refused.
  engine : String
  /// The task tables after that.
  with_engine : Array[(String, Array[String])]
  /// The outcome of the migration that removes `pp_async`, and the task tables
  /// after it.
  removed : String
  after_removal : Array[(String, Array[String])]
}

///|
/// On `driver`: installs the schema without `pp_async` and migrates to the one
/// that declares it on `declared`; writes a `pending` and a `success` task into
/// the declared task table `table`; attaches an engine that defines `pp_async`
/// on `defined` and runs `setup`; migrates back to the first schema.
async fn ttkm_run(
  driver : &@driver.DatabaseDriver,
  declared : Array[String],
  table : String,
  defined : Array[String],
) -> TtkmRun raise Error {
  let _ = MigrationEngine::new().setup(
    @runtime.Controller::new(ttkm_schema(None), driver),
    options=SetupMigrationOptions::install(),
  )
  let schema = ttkm_schema(Some(declared))
  let added = between_migrate(@runtime.Controller::new(schema, driver))
  let d = driver.dialect()
  for status in ["pending", "success"] {
    let _ = driver.execute(
      "INSERT INTO " +
      d.quote_identifier(table) +
      " (\"status\", \"args\", \"result\", \"freshness_key\", \"host_record_id\") VALUES (" +
      d.placeholder(1) +
      ", '{}', '\"r\"', 'f', 'h1')",
      [@driver.SqlValue::Text(status)],
    )
  }
  let ctrl = @runtime.Controller::new(schema, driver)
  let engine = @async_computations.AsyncComputationEngine::new()
  engine.register(
    tidm_def(
      "pp_async",
      @runtime.ComputationTarget::Properties(
        record="Acct",
        properties=ReadOnlyArray::from_array(defined),
      ),
    ),
  )
  let attached = try {
    engine.attach(ctrl)
    ctrl.setup()
    "accepted"
  } catch {
    err => {
      let text = @debug.to_string(err)
      if text.contains("declares no asynchronous computation binding on") {
        "not declared"
      } else {
        "other error: " + text
      }
    }
  }
  let with_engine = ttkm_task_tables(driver)
  let removed = between_migrate(
    @runtime.Controller::new(ttkm_schema(None), driver),
  )
  {
    declared: added,
    engine: attached,
    with_engine,
    removed,
    after_removal: ttkm_task_tables(driver),
  }
}

///|
/// `ttkm_run` on a fresh SQLite database and on a fresh PostgreSQL database.
async fn ttkm_run_on_both(
  declared : Array[String],
  table : String,
  defined : Array[String],
) -> (TtkmRun, TtkmRun) raise Error {
  let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let on_sqlite = ttkm_run(sqlite, declared, table, defined)
  sqlite.close()
  let on_postgres = @driver.with_isolated_pg_db("ttkm", async fn(pg) {
    let driver : &@driver.DatabaseDriver = pg
    ttkm_run(driver, declared, table, defined)
  })
  (on_sqlite, on_postgres)
}

///|
/// The declared task table `table` is the only one throughout and the
/// migration that removes the computation clears it.
fn ttkm_expected(table : String, engine : String) -> TtkmRun {
  {
    declared: "accepted",
    engine,
    with_engine: [(table, ["pending", "success"])],
    removed: "accepted",
    after_removal: [(table, [])],
  }
}

///|
async test "async task table target key: a definition whose columns join declared ones gets no task table of its own, and removing the computation clears the declared one, on SQLite and PostgreSQL" {
  let two = "_AsyncTask_Acct_name_note"
  let three = "_AsyncTask_Acct_a_b_c"
  for
    case in [
      (["name", "note"], two, ["name,note"]),
      (["a", "b", "c"], three, ["a,b", "c"]),
    ] {
    let (declared, table, defined) = case
    let refused = ttkm_expected(table, "not declared")
    assert_eq(
      (defined, ttkm_run_on_both(declared, table, defined)),
      (defined, (refused, refused)),
    )
  }
}

///|
async test "async task table target key control: a definition that lists the declared columns uses the declared task table, and removing the computation clears it, on SQLite and PostgreSQL" {
  let table = "_AsyncTask_Acct_name_note"
  let accepted = ttkm_expected(table, "accepted")
  assert_eq(
    ttkm_run_on_both(["name", "note"], table, ["name", "note"]),
    (accepted, accepted),
  )
}
