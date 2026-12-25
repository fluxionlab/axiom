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
/// The framework's tables in the database, with columns, checks and indexes.
async fn fwt_tables(
  driver : &@driver.DatabaseDriver,
  ctrl : @runtime.Controller,
) -> Map[String, String] raise Error {
  let catalog = introspect_database_catalog(driver)
  Map::from_iter(
    framework_tables(ctrl.storage(@kernel.Cap::mint()))
    .iter()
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
      sql in framework_tables(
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
      if !(outcome.contains("_RealDictionary_") && outcome.contains("value_int")) ||
        outcome.has_prefix("failed") {
        wrong.push("column, \{way}: \{outcome}")
      }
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
