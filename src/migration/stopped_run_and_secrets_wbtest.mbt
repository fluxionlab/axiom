// What a migration that has stopped between its batches notes and tells of the
// secrets in the rows it worked on. On SQLite and on PostgreSQL.

///|
/// `Vault` with two secret columns. The second version has `made`, from a default
/// generator, and computes `kept` anew.
fn srs_controller(
  driver : &@driver.DatabaseDriver,
  version : String,
) -> @runtime.Controller raise Error {
  let properties = [
    @core.Property::string("label"),
    @core.Property::string("token", sensitivity=Secret),
    @core.Property::int("pin", sensitivity=Secret),
    @core.Property::int("kept", nullable=true),
  ]
  if version == "2" {
    properties.push(
      @core.Property::string(
        "made",
        nullable=true,
        default_value=Some(NamedGenerator("made")),
      ),
    )
  }
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "srs",
      entities=[
        @core.Entity::new("Vault", properties~),
        @core.Entity::new("Src", properties=[@core.Property::string("code")]),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("kept"),
          version=Some(version),
          target=Property(record="Vault", property="kept"),
          spec=Custom(
            @core.CustomComputationSpec::new(name="kept", event_deps=[
              @core.EventDepSpec::new("e", "Src", mutation_type=Create),
            ]),
          ),
        ),
      ],
    ),
  ])
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_custom_handlers(
    "kept",
    @computations.CustomComputationHandlers::new(
      compute_full=Some((_ctx, _host, _deps) => Skip),
      apply_event=Some((_ctx, _event, _host, _current) => Skip),
    ),
  )
  @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(callbacks),
    ),
  )
}

///|
fn srs_tells(text : String) -> Bool {
  text.contains("TOK-SECRET") || text.contains("48151623")
}

///|
/// Migrates to the second version a row at a time; `keep` gives `kept` of a row.
/// What the generator was given goes to `given`.
async fn srs_migrate(
  driver : &@driver.DatabaseDriver,
  given : Array[String],
  keep : (@storage.Record) -> @driver.SqlValue raise MigrationError,
) -> Result[Unit, MigrationError] raise Error {
  let engine = MigrationEngine::new()
  let next = srs_controller(driver, "2")
  let event_rebuild : Map[String, EventRebuildHandlerFn] = Map([])
  let handler : EventRebuildHandlerFn = ctx => ctx.record.map(row => keep(row))
  event_rebuild["default_event_handler"] = handler
  for c in engine.build_manifest(next.schema).computations {
    event_rebuild[c.data_context] = handler
  }
  let handlers = MigrationHandlers::new(
    event_rebuild~,
    default_generators=Map([
      (
        "made",
        (_record, _property, row, _now_ms) => {
          given.push(@debug.to_string(row))
          Text("made")
        },
      ),
    ]),
  )
  try {
    let diff = engine.generate_migration_diff(next, handlers~)
    let _ = engine.migrate(
      next,
      options=MigrationOptions::new(
        approved_diff=Some(
          approve_migration_diff(diff, exec_test_build_decisions(diff)),
        ),
        handlers~,
        batch_size=Some(1),
      ),
    )
    Ok(())
  } catch {
    err => Err(err)
  }
}

///|
/// Everything the database has of the run.
async fn srs_noted(driver : &@driver.DatabaseDriver) -> String raise Error {
  let rows = [
    ..driver.query("SELECT * FROM \"_MigrationRunState_\"", []),
    ..driver.query("SELECT * FROM \"_MigrationOpLog_\"", []),
  ]
  rows.map(row => @debug.to_string(row)).join("\n")
}

///|
async test "a run that has stopped between its batches neither notes nor tells a secret" {
  iskm_on_both("srs", async fn(driver) {
    // The application's own error, and a value of another kind than the column.
    let stops : Array[
      (
        String,
        String,
        (@storage.Record) -> @driver.SqlValue raise MigrationError,
      ),
    ] = [
      (
        "an error",
        "{\"kind\":\"InvalidApprovedDiff\"}",
        row => raise InvalidApprovedDiff(message=@debug.to_string(row)),
      ),
      ("a value", "{\"kind\":\"InvalidRecord\"}", _row => Text("TOK-SECRET-2")),
    ]
    for stop in stops {
      let (way, noted, stopping) = stop
      if driver.dialect() is Postgres {
        rrk_empty(driver)
      } else {
        for table in introspect_database_catalog(driver).tables.keys() {
          let _ = driver.execute("DROP TABLE \"\{table}\"", [])
        }
      }
      let first = srs_controller(driver, "1")
      let engine = MigrationEngine::new()
      let _ = engine.setup(first, options=SetupMigrationOptions::install())
      for i in 1..<3 {
        let _ = first
          .test_writer(@test_support.TestCap::mint())
          .create_fact(
            "Vault",
            Map([
              ("id", Text("v\{i}")),
              ("label", Text("of \{i}")),
              ("token", Text("TOK-SECRET-\{i}")),
              ("pin", Int(48151623L + i.to_int64())),
            ]),
          )
      }
      let given : Array[String] = []
      let ended = srs_migrate(driver, given, row => {
        if row.id() == Some("v2") {
          stopping(row)
        } else {
          Int(1L)
        }
      })
      guard ended is Err(told) else { fail("\{way}: not stopped") }
      // The text of the application's error goes to who runs the migration.
      assert_eq((way, srs_tells(told.message())), (way, way == "an error"))
      let run = load_latest_migration_run(driver).unwrap()
      assert_eq((way, run.error_message), (way, Some(noted)))
      let next = srs_controller(driver, "2")
      let told : Array[(String, String)] = [
        (
          "discard",
          mbr_outcome(() => {
            ignore(discard_unfinished_migration_run(driver, run.id))
          }),
        ),
        (
          "baseline",
          mbr_outcome(() => ignore(engine.create_migration_baseline(next))),
        ),
      ]
      for how in btv_ways {
        told.push((how, btv_attach_by(how, first)))
      }
      let manifest = driver.query("SELECT * FROM \"_MigrationManifest_\"", [])[0]
      let _ = driver.execute("DELETE FROM \"_MigrationManifest_\"", [])
      told.push(
        (
          "discard, no manifest",
          mbr_outcome(() => {
            ignore(discard_unfinished_migration_run(driver, run.id))
          }),
        ),
      )
      match srs_migrate(driver, given, _row => Int(1L)) {
        Ok(_) => fail("\{way}: migrated without a manifest")
        Err(err) =>
          told.push(("resume, no manifest", "unfinished, \{err.message()}"))
      }
      let columns = manifest.columns
      let _ = driver.execute(
        "INSERT INTO \"_MigrationManifest_\" (\{columns.map(c => "\"\{c}\"").join(", ")}) VALUES (\{columns.mapi((i, _) => driver.dialect().placeholder(i + 1)).join(", ")})",
        columns.map(c => manifest.get(c).unwrap()),
      )
      for one in told {
        assert_true(
          one.1.contains("unfinished"),
          msg="\{way}, \{one.0}: \{one.1}",
        )
        assert_false(srs_tells(one.1), msg="\{way}, \{one.0}: \{one.1}")
      }
      let noted = srs_noted(driver)
      assert_false(srs_tells(noted), msg="\{way}: \{noted}")
      // Going on hands the generator no more than the first time.
      let finished = srs_migrate(driver, given, _row => Int(1L))
      assert_true(
        finished is Ok(_),
        msg="\{way}: \{@debug.to_string(finished)}",
      )
      assert_true(given.length() >= 2)
      for row in given {
        assert_true(row.contains("label") && !srs_tells(row), msg=row)
      }
      assert_false(srs_tells(srs_noted(driver)))
      assert_eq(
        driver
        .query("SELECT \"kept\", \"made\" FROM \"Vault\" ORDER BY \"id\"", [])
        .map(row => (row.get("kept"), row.get("made"))),
        [
          (Some(Int(1L)), Some(Text("made"))),
          (Some(Int(1L)), Some(Text("made"))),
        ],
      )
    }
  })
}
