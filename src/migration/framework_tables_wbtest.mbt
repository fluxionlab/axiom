// The framework's own tables: a migration makes those that are not there as an
// installation does, and a database without them, or with others in their place, is
// told when the application starts and not when the first dispatch fails.
//
// Every scenario runs on SQLite and on PostgreSQL.

///|
/// A schema that needs all of the framework's tables; `more` adds a column.
fn fwt_controller(
  driver : &@driver.DatabaseDriver,
  more~ : Bool = false,
) -> @runtime.Controller raise Error {
  let text = fn(name : String) { @core.Property::string(name, nullable=true) }
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "fwt",
      entities=[
        @core.Entity::new(
          "Order",
          properties=if more {
            [text("name"), text("code"), text("more")]
          } else {
            [text("name"), text("code")]
          },
        ),
      ],
      dictionaries=[@core.RealDictionary::new("rate", @core.ScalarType::Float)],
      outboxes=[
        @core.OutboxSpec::new(
          name="orders",
          topic="orders",
          source_record="Order",
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("names"),
          target=Properties(record="Order", properties=["name", "code"]),
          spec=Custom(
            @core.CustomComputationSpec::new(
              name="names",
              async_config=Some(@core.AsyncConfig::new()),
            ),
          ),
        ),
      ],
    ),
  ])
  let ctrl = @computations.new_controller(schema, driver)
  let tasks = @async_computations.AsyncComputationEngine::new()
  tasks.register(
    @async_computations.AsyncComputationDef::new(
      "names",
      Properties(record="Order", properties=["name", "code"]),
      config=@core.AsyncConfig::new(),
      skip_setup_init=Some(true),
      compute=(_ctx, _id) => {
        Async(args=Json::object(Map([])), freshness_key=None)
      },
      async_return=(_ctx, _args, _result) => NoOp,
    ),
  )
  tasks.attach(ctrl)
  ctrl
}

///|
/// The framework's tables that `ctrl` cannot do without, with columns, checks and indexes.
async fn fwt_tables(
  driver : &@driver.DatabaseDriver,
  ctrl : @runtime.Controller,
) -> Map[String, String] raise Error {
  let catalog = introspect_database_catalog(driver)
  let storage = ctrl.storage(@kernel.Cap::mint())
  Map::from_iter(
    framework_tables_of(storage)
    .iter()
    .filter(table => storage.needs_framework_table(table))
    .map(table => (table.name, @debug.to_string(catalog.tables.get(table.name)))),
  )
}

///|
/// How a start of the application, a baseline and a migration end.
async fn fwt_ways(
  driver : &@driver.DatabaseDriver,
) -> Array[(String, String)] raise Error {
  let engine = MigrationEngine::new()
  let outcome = async fn(run : async () -> Unit) {
    try {
      run()
      "done"
    } catch {
      MigrationError::SchemaSuperset(violations~, ..) =>
        violations.map(v => v.reason).join("\n")
      err => "failed: " + @debug.to_string(err)
    }
  }
  [
    (
      "start",
      outcome(() => {
        let _ = engine.setup(fwt_controller(driver))
      }),
    ),
    (
      "baseline",
      outcome(() => {
        let _ = engine.create_migration_baseline(fwt_controller(driver))
      }),
    ),
    ("migration", outcome(() => upk_migrate(fwt_controller(driver, more=true)))),
  ]
}

///|
async test "a migration makes the framework's tables as an installation does" {
  iskm_on_both("fwt_made", async fn(driver) {
    let engine = MigrationEngine::new()
    let ctrl = fwt_controller(driver)
    let _ = engine.setup(ctrl, options=SetupMigrationOptions::install())
    let installed = fwt_tables(driver, ctrl)
    assert_eq(installed.length(), 5)
    for name, there in installed {
      assert_true(there.has_prefix("Some"), msg=name)
      let _ = driver.execute("DROP TABLE \"\{name}\"", [])
    }
    let after = fwt_controller(driver, more=true)
    upk_migrate(after)
    assert_eq(fwt_tables(driver, after), installed)
    // Each column of the dictionary is written, by a value of its type.
    let cap = @kernel.Cap::mint()
    after.storage(cap).set_global_value(cap, driver, "rate", Float(1.5))
    assert_eq(after.get_global_value("rate"), Some(Float(1.5)))
    // Whoever starts next finds all there.
    let _ = engine.setup(fwt_controller(driver, more=true))
  })
}

///|
async test "a database without one of the framework's tables is told at the start" {
  let names = [
    "_RealDictionary_", "_DispatchIdempotency_", "_AsyncTask_Order_code_name", "_Outbox_",
    "_ScheduledTrigger_",
  ]
  let wrong : Array[String] = []
  iskm_on_both("fwt_absent", async fn(driver) {
    for name in names {
      if driver.dialect() is Postgres {
        rrk_empty(driver)
      } else {
        for table in introspect_database_catalog(driver).tables.keys() {
          let _ = driver.execute("DROP TABLE \"\{table}\"", [])
        }
      }
      let _ = MigrationEngine::new().setup(
        fwt_controller(driver),
        options=SetupMigrationOptions::install(),
      )
      let _ = driver.execute(
        "ALTER TABLE \"\{name}\" RENAME TO \"elsewhere\"",
        [],
      )
      for pair in fwt_ways(driver) {
        let (way, outcome) = pair
        let expected = if way == "migration" {
          outcome == "done"
        } else {
          outcome.contains("missing table \"\{name}\"") &&
          outcome.contains("CREATE TABLE IF NOT EXISTS \"\{name}\"") &&
          name.has_prefix("_AsyncTask_") == outcome.contains("rename that one")
        }
        if !expected {
          wrong.push("\{name}, \{way}: \{outcome}")
        }
      }
    }
  })
  assert_eq(wrong.join("\n"), "")
}

///|
async test "a table of the framework's with a column or an index less is told" {
  let wrong : Array[String] = []
  iskm_on_both("fwt_less", async fn(driver) {
    let _ = MigrationEngine::new().setup(
      fwt_controller(driver),
      options=SetupMigrationOptions::install(),
    )
    let _ = driver.execute(
      "DROP INDEX \"idx__ScheduledTrigger__status_due_id\"",
      [],
    )
    for pair in fwt_ways(driver)[:2] {
      let (way, outcome) = pair
      if !outcome.contains(
          "To make it: CREATE INDEX IF NOT EXISTS \"idx__ScheduledTrigger__status_due_id\"",
        ) {
        wrong.push("index, \{way}: \{outcome}")
      }
    }
    for
      sql in framework_tables_of(
        fwt_controller(driver).storage(@kernel.Cap::mint()),
      ).filter(t => t.name == "_ScheduledTrigger_")[0].statements {
      let _ = driver.execute(sql, [])
    }
    let _ = driver.execute(
      "ALTER TABLE \"_RealDictionary_\" DROP COLUMN \"value_int\"",
      [],
    )
    for pair in fwt_ways(driver) {
      let (way, outcome) = pair
      let expected = if way == "migration" {
        outcome == "done"
      } else {
        outcome.contains(
          "To add it: ALTER TABLE \"_RealDictionary_\" ADD COLUMN \"value_int\"",
        )
      }
      if !expected {
        wrong.push("column, \{way}: \{outcome}")
      }
    }
    // The migration has added it. What is of every entry cannot be added.
    let _ = MigrationEngine::new().setup(fwt_controller(driver, more=true))
    for
      sql in [
        "DROP TABLE \"_RealDictionary_\"", "CREATE TABLE \"_RealDictionary_\" (\"key\" TEXT PRIMARY KEY)",
      ] {
      let _ = driver.execute(sql, [])
    }
    for pair in fwt_ways(driver) {
      let (way, outcome) = pair
      if !outcome.contains("\"_RealDictionary_\".\"value_type\"") ||
        outcome.has_prefix("failed") {
        wrong.push("required column, \{way}: \{outcome}")
      }
    }
  })
  assert_eq(wrong.join("\n"), "")
}

///|
/// The work that is not finished is looked for in these columns, and that they are not there is
/// told before.
async test "a queue of the framework's without a column is told as such" {
  let wrong : Array[String] = []
  iskm_on_both("fwt_queue", async fn(driver) {
    let _ = MigrationEngine::new().setup(
      fwt_controller(driver),
      options=SetupMigrationOptions::install(),
    )
    for
      column in [
        ("_Outbox_", "topic"),
        ("_Outbox_", "mutation_kind"),
        ("_ScheduledTrigger_", "trigger_kind"),
        ("_ScheduledTrigger_", "host_entity"),
      ] {
      let (table, name) = column
      let rename = async fn(from : String, to : String) {
        let _ = driver.execute(
          "ALTER TABLE \"\{table}\" RENAME COLUMN \"\{from}\" TO \"\{to}\"",
          [],
        )
      }
      rename(name, "before")
      for pair in fwt_ways(driver) {
        let (way, outcome) = pair
        if !outcome.contains("\"\{table}\".\"\{name}\"") ||
          outcome.has_prefix("failed") {
          wrong.push("\{name}, \{way}: \{outcome}")
        }
      }
      rename("before", name)
    }
  })
  assert_eq(wrong.join("\n"), "")
}

///|
async test "what is told of missing framework tables makes them at once" {
  iskm_on_both("fwt_at_once", async fn(driver) {
    let _ = MigrationEngine::new().setup(
      fwt_controller(driver),
      options=SetupMigrationOptions::install(),
    )
    let made = fwt_tables(driver, fwt_controller(driver))
    for name in made.keys() {
      let _ = driver.execute("DROP TABLE \"\{name}\"", [])
    }
    let told = try {
      let _ = MigrationEngine::new().setup(fwt_controller(driver))
      "ok"
    } catch {
      MigrationError::_ as err => err.message()
      err => raise err
    }
    for part in told.split("CREATE ").drop(1) {
      let statement = match part.find(";") {
        Some(end) => part[:end]
        None => part
      }
      let _ = driver.execute("CREATE \{statement}", [])
    }
    let _ = MigrationEngine::new().setup(fwt_controller(driver))
    assert_eq(fwt_tables(driver, fwt_controller(driver)), made)
  })
}

// The tables of the framework are made by who sets up a database and by the migration engine, and
// who attaches to a database finds out if one is missing. All of them take the tables from one list
// (`@storage.framework_tables`, `framework_tables_of`).

///|
/// `Doc`, and what gives a database every table of the framework if `whole`: an outbox, computations
/// that run asynchronously on a column and on a global value, and a text kept outside the database.
fn frt_schema(whole : Bool) -> @core.Schema raise Error {
  guard whole else {
    return @core.Schema::compile([
      @core.SchemaModule::new("frt", entities=[
        @core.Entity::new("Doc", properties=[@core.Property::string("name")]),
      ]),
    ])
  }
  let binding = (id : String, target : @core.BindingTarget) => {
    @core.ComputationBinding::new(
      id=Some(id),
      target~,
      spec=Custom(
        @core.CustomComputationSpec::new(
          name=id,
          async_config=Some(
            @core.AsyncConfig::new(task_record_name="_AsyncTask_" + id),
          ),
        ),
      ),
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "frt",
      entities=[
        @core.Entity::new("Doc", properties=[
          @core.Property::string("name"),
          @core.Property::string("tag", nullable=true),
          @core.Property::string(
            "text",
            nullable=true,
            storage_mode=ExternalBlobRef(max_inline_bytes=8),
          ),
        ]),
      ],
      dictionaries=[@core.RealDictionary::new("seen", String)],
      outboxes=[
        @core.OutboxSpec::new(name="docs", topic="docs", source_record="Doc", mutation_types=[
          Delete,
        ]),
      ],
      computation_bindings=[
        binding("seen", Global("seen")),
        binding("tag", Property(record="Doc", property="tag")),
      ],
    ),
  ])
}

///|
/// A process of `frt_schema(whole)`, with the engines of all queues if `engines`.
fn frt_controller(
  driver : &@driver.DatabaseDriver,
  whole : Bool,
  engines~ : Bool = false,
  blob_store~ : &@storage.ExternalBlobStore? = None,
) -> @runtime.Controller raise Error {
  let schema = frt_schema(whole)
  guard engines else { return between_controller(schema, driver, blob_store~) }
  let controller = @computations.new_controller(schema, driver, blob_store~)
  let tasks = @async_computations.AsyncComputationEngine::new()
  for binding in schema.resolved_bindings() {
    guard binding.spec is Custom({ async_config: Some(config), name, .. }) else {
      continue
    }
    tasks.register(
      @async_computations.AsyncComputationDef::new(
        name,
        match binding.target {
          Property(record~, property~) => Property(entity=record, property~)
          _ => Global("seen")
        },
        config~,
        skip_setup_init=Some(true),
        compute=fn(_ctx, _id) { Skip },
        async_return=fn(_rc, _args, _result) { NoOp },
      ),
    )
  }
  tasks.attach(controller)
  @async_computations.OutboxEngine::new(schema).attach(controller)
  @async_computations.ScheduledTriggerEngine::new(schema).attach(controller)
  controller
}

///|
/// The tables of the framework that `driver` has: those that are neither of a record nor of the
/// migration engine alone.
async fn frt_tables(driver : &@driver.DatabaseDriver) -> Array[CatalogTable] {
  let catalog = introspect_database_catalog(driver)
  let names = catalog.table_names.filter(name => {
    name.has_prefix("_") &&
    !name.has_prefix("_Migration") &&
    name != "_InteractionEvent_"
  })
  names.sort_by((a, b) => a.lexical_compare(b))
  names.map(name => catalog.tables[name])
}

///|
/// One line for each table, column and index of `frt_tables`, and what the queues are noted with.
async fn frt_told(driver : &@driver.DatabaseDriver) -> Array[String] {
  let lines : Array[String] = []
  for table in frt_tables(driver) {
    lines.push(table.name)
    for _, column in table.columns {
      lines.push("\{table.name} column \{@debug.to_string(column)}")
    }
    for _, index in table.indexes {
      lines.push("\{table.name} index \{@debug.to_string(index)}")
    }
    for _, check in table.checks {
      lines.push("\{table.name} check \{@debug.to_string(check)}")
    }
  }
  for row in driver.query("SELECT * FROM \"_ExternalBlobPlace_\"", []) {
    lines.push("noted \{@debug.to_string(row)}")
  }
  if driver.dialect() is Postgres {
    let rows = driver.query(
      "SELECT \"relname\"::text AS \"n\" FROM \"pg_catalog\".\"pg_class\" WHERE \"relkind\" = 'S' AND pg_table_is_visible(\"oid\")",
      [],
    )
    for row in rows {
      lines.push("sequence \{@debug.to_string(row)}")
    }
  }
  lines.sort_by((a, b) => a.lexical_compare(b))
  lines
}

///|
/// What of the two is only in one of them.
fn frt_difference(a : Array[String], b : Array[String]) -> String {
  let only = (a : Array[String], b : Array[String]) => {
    a.filter(line => !b.contains(line)).join("\n")
  }
  if a == b {
    "the same"
  } else {
    "only in the first:\n\{only(a, b)}\nonly in the second:\n\{only(b, a)}"
  }
}

///|
/// Each of `names` has a database with the model `frt_schema(true)`, set up by the engines, by the
/// migration engine, or by a migration of an earlier database: of one without a table of the
/// framework, and of one whose dictionary has the columns of an earlier version.
async fn frt_database(
  driver : &@driver.DatabaseDriver,
  made : String,
) -> Array[String] raise Error {
  let engine = MigrationEngine::new()
  match made {
    "by the engines" => frt_controller(driver, true, engines=true).setup()
    "by the migration engine" =>
      ignore(
        engine.setup(
          frt_controller(driver, true),
          options=SetupMigrationOptions::install(),
        ),
      )
    _ => {
      ignore(
        engine.setup(
          frt_controller(driver, false),
          options=SetupMigrationOptions::install(),
        ),
      )
      for table in frt_tables(driver) {
        ignore(driver.execute("DROP TABLE \"\{table.name}\"", []))
      }
      if driver.dialect() is Postgres {
        ignore(
          driver.execute(
            "DROP SEQUENCE \"\{@storage.postgres_id_sequence_name}\"",
            [],
          ),
        )
      }
      if made == "from a dictionary of three columns" {
        let text = @storage.text_column_type(driver.dialect())
        ignore(
          driver.execute(
            "CREATE TABLE \"_RealDictionary_\" (\"key\" \{text} PRIMARY KEY, \"value_type\" \{text} NOT NULL, \"value_text\" \{text})",
            [],
          ),
        )
      }
      assert_eq(between_migrate(frt_controller(driver, true)), "accepted")
    }
  }
  frt_told(driver)
}

///|
/// A table that is added for the one and forgotten for the other makes this fail.
async test "tables of the framework: a database that is migrated has those of a new one" {
  let first : Map[String, Array[String]] = Map([])
  let tables = mas_on_both("frt_engines", async fn(driver) {
    let told = frt_database(driver, "by the engines")
    first[@debug.to_string(driver.dialect())] = told
    frt_tables(driver)
    .map(table => table.name)
    // PostgreSQL counts the ids in a sequence.
    .filter(name => name != @storage.postgres_id_sequence_name)
    .join(" ")
  })
  inspect(
    tables,
    content="_AsyncTask_seen _AsyncTask_tag _DispatchIdempotency_ _ExternalBlobPlace_ _ExternalBlob_ _Outbox_ _RealDictionary_ _ScheduledTrigger_",
  )
  for
    i, made in [
      "by the migration engine", "from none", "from a dictionary of three columns",
    ] {
    let told = mas_on_both("frt_made_\{i}", async fn(driver) {
      frt_difference(
        first[@debug.to_string(driver.dialect())],
        frt_database(driver, made),
      )
    })
    assert_eq("\{made}: \{told}", "\{made}: the same")
  }
}

///|
/// What is missing, and the statements that make it.
fn frt_what_and_how(
  violation : SchemaSupersetViolation,
) -> (String, String) raise Error {
  guard violation.reason.split(" it: ").collect() is [before, statements] else {
    fail(violation.reason)
  }
  (before.split(". ").collect()[0].to_owned(), statements.to_owned())
}

///|
/// Whether a process of the whole model can attach to a database on which `statement` has been
/// executed, and whether it can when the statements that the refusal tells of have been too.
async fn frt_attach(
  driver : &@driver.DatabaseDriver,
  statement : String,
  by_hook : Bool,
) -> String raise Error {
  let engine = MigrationEngine::new()
  ignore(
    engine.setup(
      frt_controller(driver, true),
      options=SetupMigrationOptions::install(),
    ),
  )
  ignore(driver.execute(statement, []))
  let attach = async fn() raise MigrationError {
    let controller = frt_controller(driver, true) catch {
      _ => raise MigrationError::InvalidApprovedDiff(message="no controller")
    }
    if by_hook {
      let hook = engine.as_setup_hook()
      controller.register_setup_hook(hook)
      controller.setup() catch {
        err => raise hook.last_error().unwrap_or(MigrationError::Runtime(err))
      }
    } else {
      ignore(engine.setup(controller))
    }
  }
  let violations = try {
    attach()
    return "attached"
  } catch {
    SchemaSuperset(violations~, manifest_mode=Exact, ..) => violations
    err => return @debug.to_string(err)
  }
  let missing : Array[String] = []
  for violation in violations {
    let (what, statements) = frt_what_and_how(violation)
    for sql in statements.split("; ") {
      ignore(driver.execute(sql.to_owned(), []))
    }
    missing.push(what)
  }
  attach()
  "refused: \{missing.join(", ")}; then attached"
}

///|
/// The manifest of a database says nothing of these tables, so that it is the same with and without.
async test "tables of the framework: a database that lacks one is not attached to" {
  let told : Array[String] = []
  for
    i, statement in [
      "DROP TABLE \"_ExternalBlob_\"", "DROP TABLE \"_ExternalBlobPlace_\"", "DROP TABLE \"_DispatchIdempotency_\"",
      "ALTER TABLE \"_RealDictionary_\" DROP COLUMN \"value_int\"", "DROP TABLE \"_Outbox_\"",
      "DELETE FROM \"_ExternalBlobPlace_\"",
    ] {
    for by_hook in [false, true] {
      told.push(
        mas_on_both("frt_attach_\{i}_\{by_hook}", async fn(driver) {
          frt_attach(driver, statement, by_hook)
        }),
      )
    }
  }
  inspect(
    told.join("\n"),
    content=(
      #|refused: missing table "_ExternalBlob_" (framework-internal table); then attached
      #|refused: missing table "_ExternalBlob_" (framework-internal table); then attached
      #|refused: missing table "_ExternalBlobPlace_" (framework-internal table), missing note of the queue "_AsyncTask_seen" in "_ExternalBlobPlace_", missing note of the queue "_AsyncTask_tag" in "_ExternalBlobPlace_", missing note of the queue "_Outbox_" in "_ExternalBlobPlace_", missing note of the queue "_ScheduledTrigger_" in "_ExternalBlobPlace_"; then attached
      #|refused: missing table "_ExternalBlobPlace_" (framework-internal table), missing note of the queue "_AsyncTask_seen" in "_ExternalBlobPlace_", missing note of the queue "_AsyncTask_tag" in "_ExternalBlobPlace_", missing note of the queue "_Outbox_" in "_ExternalBlobPlace_", missing note of the queue "_ScheduledTrigger_" in "_ExternalBlobPlace_"; then attached
      #|refused: missing table "_DispatchIdempotency_" (framework-internal table); then attached
      #|refused: missing table "_DispatchIdempotency_" (framework-internal table); then attached
      #|refused: missing column "_RealDictionary_"."value_int"; then attached
      #|refused: missing column "_RealDictionary_"."value_int"; then attached
      #|refused: missing table "_Outbox_" (framework-internal table); then attached
      #|refused: missing table "_Outbox_" (framework-internal table); then attached
      #|refused: missing note of the queue "_AsyncTask_seen" in "_ExternalBlobPlace_", missing note of the queue "_AsyncTask_tag" in "_ExternalBlobPlace_", missing note of the queue "_Outbox_" in "_ExternalBlobPlace_", missing note of the queue "_ScheduledTrigger_" in "_ExternalBlobPlace_"; then attached
      #|refused: missing note of the queue "_AsyncTask_seen" in "_ExternalBlobPlace_", missing note of the queue "_AsyncTask_tag" in "_ExternalBlobPlace_", missing note of the queue "_Outbox_" in "_ExternalBlobPlace_", missing note of the queue "_ScheduledTrigger_" in "_ExternalBlobPlace_"; then attached
    ),
  )
}

///|
/// A model without contents outside the database can go on with what an earlier version has made.
async test "tables of the framework: who needs no large objects attaches without their tables" {
  let told = mas_on_both("frt_unneeded", async fn(driver) {
    let engine = MigrationEngine::new()
    ignore(
      engine.setup(
        frt_controller(driver, false),
        options=SetupMigrationOptions::install(),
      ),
    )
    for table in ["_ExternalBlob_", "_ExternalBlobPlace_"] {
      ignore(driver.execute("DROP TABLE \"\{table}\"", []))
    }
    @debug.to_string(engine.setup(frt_controller(driver, false)).mode)
  })
  inspect(told, content="Some(Exact)")
}

///|
/// The tables are in a schema of their own, which the sessions of the application look in.
async test "tables of the framework: they are found in another schema (PostgreSQL)" {
  @driver.with_isolated_pg_db("frt_schema", async fn(pg) {
    let driver : &@driver.DatabaseDriver = pg
    guard driver.query("SELECT current_database() AS n", [])[0].get("n")
      is Some(Text(name)) else {
      fail("no name")
    }
    for
      sql in [
        "CREATE SCHEMA app",
        "ALTER DATABASE \"\{name}\" SET search_path = app",
        "SET search_path = app",
      ] {
      ignore(driver.execute(sql, []))
    }
    inspect(frt_attach(driver, "SELECT 1", false), content="attached")
  })
}

///|
/// A database of a version that had no tables for them gets a model with large objects by a
/// migration: a content is written, given to the store, and deleted there with the last reference,
/// which an entry of the outbox has.
async test "tables of the framework: large objects in a database of an earlier version" {
  let told = mas_on_both("frt_large", async fn(driver) {
    let store = @storage.InMemoryBlobStore::new()
    ignore(
      MigrationEngine::new().setup(
        frt_controller(driver, false),
        options=SetupMigrationOptions::install(),
      ),
    )
    for table in ["_ExternalBlob_", "_ExternalBlobPlace_"] {
      ignore(driver.execute("DROP TABLE \"\{table}\"", []))
    }
    let migrated = between_migrate(frt_controller(driver, true))
    let controller = frt_controller(
      driver,
      true,
      engines=true,
      blob_store=Some(store),
    )
    let attached = @debug.to_string(
      MigrationEngine::new().setup(controller).mode,
    )
    "\{migrated}, \{attached}; \{frt_content(driver, controller, store)}"
  })
  inspect(
    told,
    content="accepted, Some(Exact); in the store 1, in a queue 1, then 0",
  )
}

///|
/// The same for a database that has no manifest, as who sets it up without the migration engine
/// leaves it, and gets one by a baseline: the queues are there, and not noted.
async test "tables of the framework: a baseline of a database whose queues are not noted" {
  let told = mas_on_both("frt_baseline", async fn(driver) {
    let store = @storage.InMemoryBlobStore::new()
    let app = () => {
      frt_controller(driver, true, engines=true, blob_store=Some(store))
    }
    app().setup()
    for table in ["_ExternalBlob_", "_ExternalBlobPlace_"] {
      ignore(driver.execute("DROP TABLE \"\{table}\"", []))
    }
    let engine = MigrationEngine::new()
    let refused = try {
      ignore(engine.create_migration_baseline(app()))
      "not refused"
    } catch {
      SchemaSuperset(violations~, ..) => {
        for violation in violations {
          let (_, statements) = frt_what_and_how(violation)
          for sql in statements.split("; ") {
            ignore(driver.execute(sql.to_owned(), []))
          }
        }
        "\{violations.length()} missing"
      }
      err => @debug.to_string(err)
    }
    ignore(engine.create_migration_baseline(app()))
    let controller = app()
    let attached = @debug.to_string(engine.setup(controller).mode)
    "\{refused}, \{attached}; \{frt_content(driver, controller, store)}"
  })
  inspect(
    told,
    content="6 missing, Some(Exact); in the store 1, in a queue 1, then 0",
  )
}

///|
/// How many contents `store` has when one is written, when its row is deleted and an entry of the
/// outbox refers to it, and when that entry is finished.
async fn frt_content(
  driver : &@driver.DatabaseDriver,
  controller : @runtime.Controller,
  store : @storage.InMemoryBlobStore,
) -> String raise Error {
  let writer = controller.test_writer(@test_support.TestCap::mint())
  ignore(
    writer.create_fact(
      "Doc",
      Map([
        ("id", Text("d")),
        ("name", Text("a")),
        ("text", Text("a text that is long")),
      ]),
    ),
  )
  let mut now_ms = 1000L
  let rounds = async fn() {
    for _ in 0..<4 {
      now_ms += 10_000_000L
      let report = controller.maintain_external_blobs(now_ms=Some(now_ms))
      guard report.errors.is_empty() && report.queues_not_known.is_empty() else {
        fail(@debug.to_string(report))
      }
    }
    store.len()
  }
  let written = rounds()
  ignore(writer.delete_fact("Doc", Eq("id", Text("d"))))
  let queued = rounds()
  ignore(driver.execute("UPDATE \"_Outbox_\" SET \"status\" = 'acked'", []))
  "in the store \{written}, in a queue \{queued}, then \{rounds()}"
}

///|
/// The queues are of a version that has not noted them, and the model from now on has none: the
/// migration notes them all the same, as their entries are still there.
async test "tables of the framework: a migration notes the queues the model no longer has" {
  let told = mas_on_both("frt_left", async fn(driver) {
    let engine = MigrationEngine::new()
    ignore(
      engine.setup(
        frt_controller(driver, true),
        options=SetupMigrationOptions::install(),
      ),
    )
    ignore(driver.execute("DELETE FROM \"_ExternalBlobPlace_\"", []))
    let schema = @core.Schema::compile([
      @core.SchemaModule::new("frt", entities=[
        @core.Entity::new("Doc", properties=[
          @core.Property::string("name"),
          @core.Property::string("tag", nullable=true),
          @core.Property::string(
            "text",
            nullable=true,
            storage_mode=ExternalBlobRef(max_inline_bytes=8),
          ),
        ]),
      ]),
    ])
    let migrated = between_migrate(between_controller(schema, driver))
    let attached = @debug.to_string(
      engine.setup(between_controller(schema, driver)).mode,
    )
    let noted = driver.query(
      "SELECT DISTINCT \"table_name\" AS \"t\" FROM \"_ExternalBlobPlace_\" ORDER BY 1",
      [],
    )
    "\{migrated}, \{attached}: \{noted.map(row => row.get("t").bind(@driver.SqlValue::as_text).unwrap_or("?")).join(" ")}"
  })
  inspect(
    told,
    content="accepted, Some(Exact): _AsyncTask_seen _AsyncTask_tag _Outbox_ _ScheduledTrigger_",
  )
}
