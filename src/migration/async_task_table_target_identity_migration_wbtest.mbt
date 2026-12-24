// The name of an asynchronous computation's task table is known in three
// places: the engine derives it from its definition, the migration engine
// derives it from the schema's binding when it creates the table, and the
// `_MigrationManifest_` records it, which is what a later migration clears
// when the computation is removed. For a `Properties` target the three must
// be one name whatever the order in which the columns are written, since a
// task table does not record which computation a task belongs to: a name
// that differs in one of the three places leaves tasks behind in a table no
// declaration names, or clears the tasks of another declaration.
//
// The record is `Acct` (name, note, nb, other); `pp_async` is declared on
// `Properties(Acct, <declared>)` with the default task table name.
// `Shadow.tag` is a second asynchronous computation with a task table of its
// own.

///|
/// `Acct` (name, note, nb, other) and `Shadow` (name, tag) with `Shadow.tag` an
/// asynchronous Custom computation. `pp` declares `pp_async` on
/// `Properties(Acct, pp)`. `with_acct_note` adds the entity `Acct_note` (label,
/// name) whose `name` is an asynchronous Custom computation (default task
/// table `_AsyncTask_Acct_note_name`); `with_acct_name` adds `Acct_name`
/// (label, note) whose `note` is one (`_AsyncTask_Acct_name_note`).
fn tidm_schema(
  pp : Array[String]?,
  with_acct_note~ : Bool = false,
  with_acct_name~ : Bool = false,
) -> @core.Schema raise Error {
  let entities = [
    @core.Entity::new("Acct", properties=[
      @core.Property::string("name", nullable=true),
      @core.Property::string("note", nullable=true),
      @core.Property::string("nb", nullable=true),
      @core.Property::string("other", nullable=true),
    ]),
    @core.Entity::new("Shadow", properties=[
      @core.Property::string("name"),
      @core.Property::string("tag", nullable=true),
    ]),
  ]
  let custom = fn(id : String, target : @core.BindingTarget) {
    @core.ComputationBinding::new(
      id=Some(id),
      target~,
      spec=@core.ComputationSpec::Custom(
        @core.CustomComputationSpec::new(
          name=id,
          async_config=Some(@core.AsyncConfig::new()),
        ),
      ),
    )
  }
  let bindings = [
    custom(
      "shadow_tag",
      @core.BindingTarget::Property(record="Shadow", property="tag"),
    ),
  ]
  if pp is Some(properties) {
    bindings.push(
      custom(
        "pp_async",
        @core.BindingTarget::Properties(
          record="Acct",
          properties=ReadOnlyArray::from_array(properties),
        ),
      ),
    )
  }
  for
    extra in [
      ("Acct_note", "name", with_acct_note),
      ("Acct_name", "note", with_acct_name),
    ] {
    if extra.2 {
      entities.push(
        @core.Entity::new(extra.0, properties=[
          @core.Property::string("label"),
          @core.Property::string(extra.1, nullable=true),
        ]),
      )
      bindings.push(
        custom(
          extra.0 + "_async",
          @core.BindingTarget::Property(record=extra.0, property=extra.1),
        ),
      )
    }
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "async_task_table_target_identity_migration",
      entities~,
      computation_bindings=bindings,
    ),
  ])
}

///|
fn tidm_def(
  id : String,
  target : @runtime.ComputationTarget,
) -> @async_computations.AsyncComputationDef {
  @async_computations.AsyncComputationDef::new(
    id,
    target,
    skip_setup_init=Some(true),
    compute=fn(_ctx, _id) { @async_computations.AsyncComputeOutcome::Skip },
    async_return=fn(_rc, _args, _result) {
      @async_computations.AsyncReturnApplyResult::NoOp
    },
  )
}

///|
/// The task table name the `_MigrationManifest_` of `driver` records for the
/// computation on `Properties(Acct, ..)`; `"none"` when it records none.
async fn tidm_manifest_table(driver : &@driver.DatabaseDriver) -> String {
  let manifest = match (load_migration_manifest(driver) catch { _ => None }) {
    Some(m) => m
    None => return "no manifest"
  }
  for c in manifest.computations {
    if c.target_kind == "properties" && c.target_record == "Acct" {
      return extract_manifest_async_task_table(c).unwrap_or("none")
    }
  }
  "none"
}

///|
/// The names of the tables of `driver` among the default names a column list
/// of name and note, or of name and nb, can give.
async fn tidm_pp_tables(driver : &@driver.DatabaseDriver) -> Array[String] {
  let found : Array[String] = []
  for
    table in [
      "_AsyncTask_Acct_name_note", "_AsyncTask_Acct_note_name", "_AsyncTask_Acct_name_note_name",
      "_AsyncTask_Acct_name_nb", "_AsyncTask_Acct_nb_name",
    ] {
    if between_statuses(driver, table) != ["no table"] {
      found.push(table)
    }
  }
  found
}

///|
/// What one run observed.
#derive(Eq, Debug)
struct TidmRun {
  /// The outcome of the migration that adds the declaration of `pp_async`.
  declared : String
  /// The task tables that migration created for `pp_async`.
  built : Array[String]
  /// The task table name the manifest records for `pp_async` after it.
  recorded : String
  /// "accepted", or how attaching the engine and `setup` were refused.
  engine : String
  /// The task table the engine names for `pp_async`.
  engine_table : String
  /// The outcome of the migration to the last schema.
  migration : String
  /// After that migration: the tasks in the table the engine names for
  /// `pp_async`, and the tasks of `Shadow.tag`.
  pp_tasks : Array[String]
  shadow_tasks : Array[String]
}

///|
/// On `driver`: installs the schema without `pp_async` and migrates to `v1`,
/// which declares it (the migration engine creates the task table of the
/// binding and records its name in the manifest); attaches an engine whose
/// definition of `pp_async` lists `defined` and runs `setup`; writes a
/// `pending` and a `success` task into the task table the engine names for
/// `pp_async` and into `Shadow.tag`'s; migrates to `v2`.
async fn tidm_run(
  driver : &@driver.DatabaseDriver,
  v1 : @core.Schema,
  defined : Array[String],
  v2 : @core.Schema,
) -> TidmRun raise Error {
  let _ = MigrationEngine::new().setup(
    @runtime.Controller::new(tidm_schema(None), driver),
    options=SetupMigrationOptions::install(),
  )
  let declared = between_migrate(@runtime.Controller::new(v1, driver))
  let built = tidm_pp_tables(driver)
  let recorded = tidm_manifest_table(driver)
  let ctrl = @runtime.Controller::new(v1, driver)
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
  engine.register(
    tidm_def(
      "shadow_tag",
      @runtime.ComputationTarget::Property(entity="Shadow", property="tag"),
    ),
  )
  let attached = try {
    engine.attach(ctrl)
    ctrl.setup()
    "accepted"
  } catch {
    err => "refused: " + @debug.to_string(err)
  }
  let engine_table = engine.task_table_name("pp_async")
  let shadow_table = engine.task_table_name("shadow_tag")
  let d = driver.dialect()
  for table in [engine_table, shadow_table] {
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
  }
  let migration = between_migrate(@runtime.Controller::new(v2, driver))
  {
    declared,
    built,
    recorded,
    engine: attached,
    engine_table,
    migration,
    pp_tasks: between_statuses(driver, engine_table),
    shadow_tasks: between_statuses(driver, shadow_table),
  }
}

///|
/// `tidm_run` on a fresh SQLite database and on a fresh PostgreSQL database.
async fn tidm_run_on_both(
  suite : String,
  v1 : () -> @core.Schema raise Error,
  defined : Array[String],
  v2 : () -> @core.Schema raise Error,
) -> (TidmRun, TidmRun) raise Error {
  let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let on_sqlite = tidm_run(sqlite, v1(), defined, v2())
  sqlite.close()
  let on_postgres = @driver.with_isolated_pg_db(suite, async fn(pg) {
    let driver : &@driver.DatabaseDriver = pg
    tidm_run(driver, v1(), defined, v2())
  })
  (on_sqlite, on_postgres)
}

///|
let tidm_declared_table : String = "_AsyncTask_Acct_name_note"

///|
/// The binding lists [name, note]; the definition lists the columns in the
/// other order, or one of them twice. The engine uses the declared task table,
/// so a migration that adds a declaration whose task table is
/// `_AsyncTask_Acct_note_name` (`Acct_note.name`) creates a table of its own
/// and leaves the tasks of `pp_async` in place.
async test "async task table target identity: a migration adding the computation on Acct_note.name keeps the tasks of a Properties computation whose definition lists the columns in another order, on SQLite and PostgreSQL" {
  let kept : TidmRun = {
    declared: "accepted",
    built: [tidm_declared_table],
    recorded: tidm_declared_table,
    engine: "accepted",
    engine_table: tidm_declared_table,
    migration: "accepted",
    pp_tasks: ["pending", "success"],
    shadow_tasks: ["pending", "success"],
  }
  assert_eq(
    [
      tidm_run_on_both(
        "tidm_reversed",
        fn() raise Error { tidm_schema(Some(["name", "note"])) },
        ["note", "name"],
        fn() raise Error {
          tidm_schema(Some(["name", "note"]), with_acct_note=true)
        },
      ),
      tidm_run_on_both(
        "tidm_twice",
        fn() raise Error { tidm_schema(Some(["name", "note"])) },
        ["name", "note", "name"],
        fn() raise Error {
          tidm_schema(Some(["name", "note"]), with_acct_note=true)
        },
      ),
    ],
    [(kept, kept), (kept, kept)],
  )
}

///|
/// The binding lists [note, name], which is not lexical order, and the
/// definition is written exactly as the binding. The table the migration
/// engine creates for the binding, the name the manifest records and the table
/// the engine uses are one; the migration that removes `pp_async` clears the
/// unapplied tasks of that table and of no other.
async test "async task table target identity: a binding whose properties are not in lexical order has one task table in the engine, the migration's tables and the manifest, and removing it clears that table only, on SQLite and PostgreSQL" {
  let cleared : TidmRun = {
    declared: "accepted",
    built: [tidm_declared_table],
    recorded: tidm_declared_table,
    engine: "accepted",
    engine_table: tidm_declared_table,
    migration: "accepted",
    pp_tasks: [],
    shadow_tasks: ["pending", "success"],
  }
  assert_eq(
    tidm_run_on_both(
      "tidm_manifest",
      fn() raise Error { tidm_schema(Some(["note", "name"])) },
      ["note", "name"],
      fn() raise Error { tidm_schema(None) },
    ),
    (cleared, cleared),
  )
}

///|
/// The binding lists [name, nb] and the definition is written exactly as the
/// binding. The list is in lexical order (`name` before `nb`), but the
/// manifest keeps a target's properties ordered by length first (`nb` before
/// `name`). The name the manifest records is still the one the engine and the
/// migration engine use, and removing `pp_async` clears that table only.
async test "async task table target identity: a binding whose properties differ in length has one task table in the engine, the migration's tables and the manifest, and removing it clears that table only, on SQLite and PostgreSQL" {
  let table = "_AsyncTask_Acct_name_nb"
  let cleared : TidmRun = {
    declared: "accepted",
    built: [table],
    recorded: table,
    engine: "accepted",
    engine_table: table,
    migration: "accepted",
    pp_tasks: [],
    shadow_tasks: ["pending", "success"],
  }
  assert_eq(
    tidm_run_on_both(
      "tidm_lengths",
      fn() raise Error { tidm_schema(Some(["name", "nb"])) },
      ["name", "nb"],
      fn() raise Error { tidm_schema(None) },
    ),
    (cleared, cleared),
  )
}

///|
/// `Properties(Acct, [note, name])` and `Property(Acct_name, note)` both name
/// `_AsyncTask_Acct_name_note` by default. Installing or baselining a schema
/// that declares both is refused before any table is created, and migrating to
/// it from the schema that declares neither is refused before a task table is
/// created, on both databases.
async test "async task table target identity: installing, baselining or migrating to a Properties declaration whose default task table is another declaration's is refused before a table is created, on SQLite and PostgreSQL" {
  let attempt = async fn(
    driver : &@driver.DatabaseDriver,
    step : String,
  ) -> (String, Bool) raise Error {
    let ctrl = @runtime.Controller::new(
      tidm_schema(Some(["note", "name"]), with_acct_name=true),
      driver,
    )
    let engine = MigrationEngine::new()
    if step == "migrate" {
      let _ = engine.setup(
        @runtime.Controller::new(tidm_schema(None), driver),
        options=SetupMigrationOptions::install(),
      )
      let outcome = between_migrate(ctrl)
      return (outcome, tidm_pp_tables(driver).is_empty())
    }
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
    (outcome, introspect_database_catalog(driver).tables.is_empty())
  }
  let outcomes : Array[(String, (String, Bool), (String, Bool))] = []
  for step in ["setup(install)", "create_migration_baseline", "migrate"] {
    let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    let on_sqlite = attempt(sqlite, step)
    sqlite.close()
    let on_postgres = @driver.with_isolated_pg_db("tidm_install", async fn(pg) {
      let driver : &@driver.DatabaseDriver = pg
      attempt(driver, step)
    })
    outcomes.push((step, on_sqlite, on_postgres))
  }
  assert_eq(outcomes, [
    ("setup(install)", ("rejected", true), ("rejected", true)),
    ("create_migration_baseline", ("rejected", true), ("rejected", true)),
    ("migrate", ("rejected", true), ("rejected", true)),
  ])
}

///|
/// The same two declarations reached one after the other: `pp_async` is
/// declared alone and a later schema adds `Acct_name.note`. Refused, and the
/// tasks stay.
async test "async task table target identity: migrating to a declaration whose default task table is a Properties declaration's is refused and the tasks stay, on SQLite and PostgreSQL" {
  let refused : TidmRun = {
    declared: "accepted",
    built: [tidm_declared_table],
    recorded: tidm_declared_table,
    engine: "accepted",
    engine_table: tidm_declared_table,
    migration: "rejected",
    pp_tasks: ["pending", "success"],
    shadow_tasks: ["pending", "success"],
  }
  assert_eq(
    tidm_run_on_both(
      "tidm_collide",
      fn() raise Error { tidm_schema(Some(["note", "name"])) },
      ["note", "name"],
      fn() raise Error {
        tidm_schema(Some(["note", "name"]), with_acct_name=true)
      },
    ),
    (refused, refused),
  )
}

///|
/// Controls. Declared in lexical order and defined in the same order: adding
/// `Acct_note.name` keeps the tasks, and removing `pp_async` clears its table
/// only.
async test "async task table target identity control: a Properties computation declared and defined in lexical order keeps its tasks when Acct_note.name is added and loses them when it is removed, on SQLite and PostgreSQL" {
  let kept : TidmRun = {
    declared: "accepted",
    built: [tidm_declared_table],
    recorded: tidm_declared_table,
    engine: "accepted",
    engine_table: tidm_declared_table,
    migration: "accepted",
    pp_tasks: ["pending", "success"],
    shadow_tasks: ["pending", "success"],
  }
  assert_eq(
    tidm_run_on_both(
      "tidm_ctl_add",
      fn() raise Error { tidm_schema(Some(["name", "note"])) },
      ["name", "note"],
      fn() raise Error {
        tidm_schema(Some(["name", "note"]), with_acct_note=true)
      },
    ),
    (kept, kept),
  )
  let cleared : TidmRun = { ..kept, pp_tasks: [], }
  assert_eq(
    tidm_run_on_both(
      "tidm_ctl_remove",
      fn() raise Error { tidm_schema(Some(["name", "note"])) },
      ["name", "note"],
      fn() raise Error { tidm_schema(None) },
    ),
    (cleared, cleared),
  )
}
