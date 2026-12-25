// On PostgreSQL every column for text has the collation "C" by name, those of
// the framework's tables too. A database that a version before this rule has
// made is refused wherever one can be attached to, with all of its columns and
// the statements that change them; a migration changes them, and says so. The
// column of a property type of the application is as its type says, and is
// neither refused nor changed.

///|
/// Every kind of column for text: of an entity, of a link in the table of an
/// entity and in one of its own, with an index, a unique constraint and a check
/// on it, and those of the framework; and one of a type of the application.
/// With `later`, a property and a record more; with `fewer`, a number less.
fn tco_schema(
  later~ : Bool = false,
  fewer~ : Bool = false,
) -> @core.Schema raise Error {
  let words = @core.CustomPropertyTypeDesc::new(
    "words",
    sqlite_type="TEXT",
    postgres_type="TEXT",
  )
  let text = (name : String) => @core.Property::string(name, nullable=true)
  let relation = (name : String, cardinality : @core.Cardinality) => {
    @core.Relation::new(
      name=Some(name),
      source="Doc",
      source_property=name.to_lower(),
      target="Person",
      target_property="docs_" + name.to_lower(),
      cardinality~,
      properties=if cardinality is ManyToMany { [text("note")] } else { [] },
    )
  }
  let properties = [
    text("code"),
    text("summary"),
    @core.Property::int("due_at", nullable=true),
    @core.Property::custom("tags", words, nullable=true),
  ]
  if !fewer {
    properties.push(@core.Property::int("weight", nullable=true))
  }
  if later {
    properties.push(text("label"))
  }
  let entities = [
    @core.Entity::new("Person", properties=[text("name")]),
    @core.Entity::new(
      "Doc",
      properties~,
      constraints=[
        @core.UniqueConstraint::new("one_code", ["code"]),
        @core.UniqueConstraint::new(
          "one_open",
          ["summary"],
          where_clause=Some(
            @core.BoolExp::atom("code", @core.MatchOp::eq("open")),
          ),
        ),
      ],
      check_constraints=[
        @core.CheckConstraint::new(
          "not_empty",
          Compare(op=Ne, lhs=Column("code"), rhs=StringLit("")),
        ),
      ],
      indexes=[@core.IndexSpec::new("by_summary", ["summary"])],
    ),
  ]
  if later {
    entities.push(@core.Entity::new("Extra", properties=[text("label")]))
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "tco",
      entities~,
      custom_property_types=[words],
      relations=[relation("Author", ManyToOne), relation("Readers", ManyToMany)],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("doc_summary"),
          target=Property(record="Doc", property="summary"),
          spec=Custom(
            @core.CustomComputationSpec::new(
              name="doc_summary",
              async_config=Some(
                @core.AsyncConfig::new(task_record_name="summary_tasks"),
              ),
            ),
          ),
        ),
      ],
      outboxes=[
        @core.OutboxSpec::new(
          name="doc_made",
          topic="doc.made",
          source_record="Doc",
        ),
      ],
      scheduled_triggers=[
        @core.ScheduledTriggerSpec::new(
          name="doc_due",
          host_entity="Doc",
          due_at_property="due_at",
        ),
      ],
    ),
  ])
}

///|
fn tco_controller(
  driver : &@driver.DatabaseDriver,
  later~ : Bool = false,
  fewer~ : Bool = false,
) -> @runtime.Controller raise Error {
  between_controller(tco_schema(later~, fewer~), driver)
}

///|
/// What `diff` changes, the computation aside, which is in every one.
fn tco_changes(diff : MigrationDiff) -> Array[String] {
  diff.changes.map(change_key).filter(key => !key.has_prefix("computation:"))
}

///|
/// The columns for text in the database, or those of another collation only,
/// without the one that has the type the application wrote.
async fn tco_columns(
  driver : &@driver.DatabaseDriver,
  other~ : Bool,
) -> Array[String] raise Error {
  let only = if other { " AND collation_name IS DISTINCT FROM 'C'" } else { "" }
  driver
  .query(
    "SELECT table_name || '.' || column_name FROM information_schema.columns WHERE table_schema = 'public' AND data_type = 'text' AND column_name <> 'tags'\{only} ORDER BY table_name COLLATE \"C\", column_name COLLATE \"C\"",
    [],
  )
  .map(row => {
    match row.get_at(0) {
      Some(Text(name)) => name
      other => @debug.to_string(other)
    }
  })
}

///|
/// The collation of `Doc.tags`, whose type the application wrote. "null" is that
/// of the database.
async fn tco_of_application(
  driver : &@driver.DatabaseDriver,
) -> String raise Error {
  upk_first(
    driver, "SELECT collation_name::text FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'Doc' AND column_name = 'tags'",
  )
}

///|
/// Makes the database one of a version before the rule.
async fn tco_make_old(driver : &@driver.DatabaseDriver) -> Unit raise Error {
  let _ = driver.execute(
    "DO $$ DECLARE c record; BEGIN FOR c IN SELECT table_name, column_name FROM information_schema.columns WHERE table_schema = 'public' AND data_type = 'text' LOOP EXECUTE format('ALTER TABLE %I ALTER COLUMN %I TYPE text', c.table_name, c.column_name); END LOOP; END $$",
    [],
  )
  if upk_first(driver, "SELECT to_regclass('\"_MigrationManifest_\"')::text") !=
    "null" {
    let _ = driver.execute(
      "UPDATE \"_MigrationManifest_\" SET \"manifest_json\" = (\"manifest_json\"::jsonb - 'text_collation')::text",
      [],
    )
  }
}

///|
/// An installed database that has been migrated once, so that it has all of the
/// framework's tables, and a row in each table of the application.
async fn tco_install(driver : &@driver.DatabaseDriver) -> Unit raise Error {
  let _ = MigrationEngine::new().setup(
    tco_controller(driver),
    options=SetupMigrationOptions::install(),
  )
  ensure_migration_control_tables(driver)
  let _ = driver.execute(compile_migration_lock_table_ddl(driver.dialect()), [])
  for
    sql in [
      "INSERT INTO \"Person\" (\"id\", \"name\") VALUES ('p1', 'P')", "INSERT INTO \"Doc\" (\"id\", \"code\", \"summary\") VALUES ('d1', 'open', 's')",
    ] {
    let _ = driver.execute(sql, [])
  }
}

///|
/// The message on a database that `run` refuses, or `None` when it takes it.
async fn tco_refusal(run : async () -> Unit raise Error) -> String? {
  try {
    run()
    None
  } catch {
    MigrationError::SchemaSuperset(message~, ..) => Some(message)
    MigrationError::InstallFailed(message~, ..) => Some(message)
    @runtime.RuntimeError::Storage(Unsupported(message)) => Some(message)
    @runtime.RuntimeError::Unsupported(message) => Some(message)
    err => Some("unexpected: " + @debug.to_string(err))
  }
}

///|
/// Each way to begin with a database that is there.
fn tco_entries(
  driver : &@driver.DatabaseDriver,
) -> Array[(String, async () -> Unit raise Error)] {
  let engine = MigrationEngine::new()
  let by_engine = (options : SetupMigrationOptions) => {
    async fn() raise Error {
      let _ = engine.setup(tco_controller(driver), options~)
    }
  }
  let accepted = (hooked : Bool, superset : Bool) => {
    async fn() raise Error {
      let ctrl = tco_controller(driver, fewer=true)
      let options = SetupMigrationOptions::attach(
        accept_model_hashes=[engine.build_manifest(tco_schema()).model_hash],
        require_schema_superset=superset,
      )
      if hooked {
        ctrl.register_setup_hook(engine.as_setup_hook(options~))
        ctrl.setup_with_mode(Attach)
      } else {
        let outcome = engine.setup(ctrl, options~)
        assert_eq(outcome.mode, Some(Accepted))
      }
    }
  }
  let hooked = (options : SetupMigrationOptions, mode : @runtime.SetupMode) => {
    async fn() raise Error {
      let ctrl = tco_controller(driver)
      ctrl.register_setup_hook(engine.as_setup_hook(options~))
      ctrl.setup_with_mode(mode)
    }
  }
  [
    (
      "a controller alone",
      async fn() raise Error { tco_controller(driver).setup() },
    ),
    (
      "a controller alone that attaches",
      async fn() raise Error { tco_controller(driver).setup_with_mode(Attach) },
    ),
    ("attach", by_engine(SetupMigrationOptions::attach())),
    ("default", by_engine(SetupMigrationOptions::default())),
    (
      "attach, without the look at the schema",
      by_engine(SetupMigrationOptions::attach(require_schema_superset=false)),
    ),
    ("install over the same model", by_engine(SetupMigrationOptions::install())),
    ("a hook", hooked(SetupMigrationOptions::default(), Default)),
    ("a hook that attaches", hooked(SetupMigrationOptions::attach(), Attach)),
    ("a hook that installs", hooked(SetupMigrationOptions::install(), Install)),
    ("another model that is accepted", accepted(false, true)),
    ("the same, without the look at the schema", accepted(false, false)),
    ("a hook, another model", accepted(true, true)),
    ("a hook, without the look at the schema", accepted(true, false)),
    (
      "a baseline",
      async fn() raise Error {
        let _ = engine.create_migration_baseline(tco_controller(driver))
      },
    ),
  ]
}

///|
async test "text collation: every column for text that an installation or a migration makes has it" {
  let _ : Unit = @driver.with_isolated_pg_db("text_collation_new", async fn(
    pg,
  ) {
    let driver : &@driver.DatabaseDriver = pg
    tco_install(driver)
    upk_migrate(tco_controller(driver, later=true))
    assert_eq(tco_columns(driver, other=true), [])
    let columns = tco_columns(driver, other=false)
    for
      table in [
        "Doc", "Person", "Extra", "rel_Readers", "summary_tasks", "_RealDictionary_",
        "_DispatchIdempotency_", "_InteractionEvent_", "_Outbox_", "_ScheduledTrigger_",
        "_MigrationLock_", "_MigrationManifest_", "_MigrationOpLog_", "_MigrationRunState_",
      ] {
      assert_eq(
        (table, columns.iter().any(name => name.has_prefix(table + "."))),
        (table, true),
      )
    }
    for name in ["Doc.id", "Doc.label", "Extra.label", "rel_Readers.note"] {
      assert_true(columns.contains(name))
    }
    assert_eq(tco_of_application(driver), "null")
    let manifest = load_migration_manifest(driver).unwrap()
    assert_eq(manifest.text_collation, Some("C"))
  })
}

///|
async test "text collation: a database made before is refused wherever it is attached to, and taken after the statements" {
  let _ : Unit = @driver.with_isolated_pg_db("text_collation_setup", async fn(
    pg,
  ) {
    let driver : &@driver.DatabaseDriver = pg
    tco_install(driver)
    // Nobody's but the application's own, which are left alone.
    let _ = driver.execute("CREATE TABLE \"theirs\" (\"t\" text)", [])
    let _ = driver.execute("ALTER TABLE \"Doc\" ADD COLUMN \"theirs\" text", [])
    let entries = tco_entries(driver)
    for entry in entries {
      assert_eq((entry.0, tco_refusal(entry.1)), (entry.0, None))
    }
    tco_make_old(driver)
    let theirs = ["Doc.theirs", "theirs.t"]
    let ours = tco_columns(driver, other=true).filter(name => {
      !theirs.contains(name)
    })
    assert_true(ours.length() > 40)
    let mut statements : Array[String] = []
    for entry in entries {
      let (what, run) = entry
      let message = tco_refusal(run).unwrap_or("taken")
      for name in ours {
        let (table, column) = split_last_dot_pair(name)
        let named = message.contains("'\{table}.\{column}'") ||
          message.contains("\"\{table}\".\"\{column}\"")
        assert_eq((what, name, named, message), (what, name, true, message))
      }
      assert_eq((what, message.contains("theirs")), (what, false))
      assert_eq((what, message.contains("tags")), (what, false))
      let at = message.find("ALTER TABLE").unwrap()
      let told = message[at:]
        .split(";")
        .map(sql => sql.trim().to_owned())
        .filter(sql => sql.has_prefix("ALTER TABLE"))
        .collect()
      if statements.is_empty() {
        statements = told
      }
      assert_eq((what, told), (what, statements))
    }
    // Refused before anything is made or changed.
    assert_eq(
      tco_columns(driver, other=true).filter(name => !theirs.contains(name)),
      ours,
    )
    for sql in statements {
      let _ = driver.execute(sql, [])
    }
    assert_eq(tco_columns(driver, other=true), theirs)
    assert_eq(tco_of_application(driver), "null")
    for entry in entries {
      assert_eq((entry.0, tco_refusal(entry.1)), (entry.0, None))
    }
    let diff = MigrationEngine::new().generate_migration_diff(
      tco_controller(driver),
    )
    assert_eq(tco_changes(diff), [])
  })
}

///|
/// A database of another model, or of none that is written down, is refused for
/// that first, and the refusal tells no statements. The other ways do.
async test "text collation: which refusal tells the statements" {
  let _ : Unit = @driver.with_isolated_pg_db("text_collation_ways", async fn(
    pg,
  ) {
    let driver : &@driver.DatabaseDriver = pg
    let engine = MigrationEngine::new()
    let told = async fn(run : async () -> Unit raise Error) -> String {
      let kind = (kind : String, message : String) => {
        "\{kind}, \{if message.contains("ALTER TABLE") { "told" } else { "not told" }}"
      }
      try {
        run()
        "taken"
      } catch {
        MigrationError::ManifestMismatch(message~, ..)
        | @runtime.RuntimeError::ManifestMismatch(message~, ..) =>
          kind("another model", message)
        MigrationError::MigrationBaseline(message~) =>
          kind("no baseline", message)
        err => kind("the collation", tco_refusal(() => raise err).unwrap())
      }
    }
    let ways = async fn(later : Bool) -> Array[String] {
      let ctrl = () => tco_controller(driver, later~)
      [
        told(async fn() raise Error {
          let _ = engine.setup(ctrl(), options=SetupMigrationOptions::attach())
        }),
        told(async fn() raise Error {
          let _ = engine.create_migration_baseline(ctrl())
        }),
        told(async fn() raise Error { ctrl().setup() }),
        told(async fn() raise Error { ctrl().setup_with_mode(Attach) }),
        told(async fn() raise Error {
          let storage = ctrl().storage(@kernel.Cap::mint())
          storage.setup(driver)
        }),
      ]
    }
    tco_install(driver)
    tco_make_old(driver)
    let old = tco_columns(driver, other=true)
    let of_collation = "the collation, told"
    // Of the same model, of another, and of none
    assert_eq(ways(false), Array::make(5, of_collation))
    assert_eq(ways(true), [
      "another model, not told", of_collation, "another model, not told", "another model, not told",
      of_collation,
    ])
    let _ = driver.execute("DROP TABLE \"_MigrationManifest_\"", [])
    assert_eq(ways(false), [
      "no baseline, not told", of_collation, of_collation, of_collation, of_collation,
    ])
    assert_eq(
      tco_columns(driver, other=true),
      [
        for name in old if !name.has_prefix("_MigrationManifest_.") => name
      ],
    )
  })
}

///|
async test "text collation: a migration tells of each table it changes, and changes it" {
  let _ : Unit = @driver.with_isolated_pg_db("text_collation_migrate", async fn(
    pg,
  ) {
    let driver : &@driver.DatabaseDriver = pg
    // With nothing else to do, and along with another version of the model.
    for later in [false, true] {
      let _ = driver.execute("DROP SCHEMA public CASCADE", [])
      let _ = driver.execute("CREATE SCHEMA public", [])
      tco_install(driver)
      tco_make_old(driver)
      let old = tco_columns(driver, other=true)
      let ctrl = tco_controller(driver, later~)
      let diff = MigrationEngine::new().generate_migration_diff(ctrl)
      let told : Array[String] = []
      for change in diff.changes {
        match change {
          TextCollation(table_name~, columns~, ..) =>
            for column in columns {
              told.push("\{table_name}.\{column}")
            }
          _ => ()
        }
      }
      told.sort_by((a, b) => a.lexical_compare(b))
      assert_eq(told, old)
      assert_eq(
        tco_changes(diff).any(key => !key.has_prefix("text-collation:")),
        later,
      )
      upk_migrate(ctrl)
      assert_eq(tco_columns(driver, other=true), [])
      assert_eq(tco_of_application(driver), "null")
      assert_eq(upk_first(driver, "SELECT \"code\" FROM \"Doc\""), "open")
      let engine = MigrationEngine::new()
      let _ = engine.setup(
        tco_controller(driver, later~),
        options=SetupMigrationOptions::attach(),
      )
      let again = engine.generate_migration_diff(tco_controller(driver, later~))
      assert_eq(tco_changes(again), [])
      let manifest = load_migration_manifest(driver).unwrap()
      assert_eq(manifest.text_collation, Some("C"))
    }
  })
}

///|
async test "text collation: an approval holds when the statements were run by hand after it, not when a column is there that it does not name" {
  let _ : Unit = @driver.with_isolated_pg_db("text_collation_by_hand", async fn(
    pg,
  ) {
    let driver : &@driver.DatabaseDriver = pg
    tco_install(driver)
    tco_make_old(driver)
    let engine = MigrationEngine::new()
    let ctrl = tco_controller(driver, later=true)
    let approved = async fn() raise Error {
      let diff = engine.generate_migration_diff(ctrl)
      MigrationOptions::new(
        approved_diff=Some(
          approve_migration_diff(diff, exec_test_build_decisions(diff)),
        ),
      )
    }
    let before = approved()
    let other = text_columns_to_collate(
      ctrl.storage(@kernel.Cap::mint()),
      introspect_database_catalog(driver),
    )
    for sql in @storage.text_collation_statements(other) {
      let _ = driver.execute(sql, [])
    }
    let after = approved()
    let _ = driver.execute(
      "ALTER TABLE \"Person\" ALTER COLUMN \"name\" TYPE text",
      [],
    )
    let refused = try {
      let _ = engine.migrate(ctrl, options=after)
      false
    } catch {
      MigrationError::InvalidApprovedDiff(..) => true
      err => raise err
    }
    assert_true(refused)
    let _ = driver.execute(
      "ALTER TABLE \"Person\" ALTER COLUMN \"name\" TYPE text COLLATE \"C\"",
      [],
    )
    let _ = engine.migrate(ctrl, options=before)
    assert_eq(tco_columns(driver, other=true), [])
  })
}

///|
async test "text collation: a migration interrupted while it changes them goes on" {
  let _ : Unit = @driver.with_isolated_pg_db("text_collation_resume", async fn(
    pg,
  ) {
    let inner : &@driver.DatabaseDriver = pg
    let engine = MigrationEngine::new()
    // Along with another version of the model, and with nothing else to do.
    for later in [true, false] {
      let mut stops = 0
      let mut call = 1
      while call < 200 {
        let _ = inner.execute("DROP SCHEMA public CASCADE", [])
        let _ = inner.execute("CREATE SCHEMA public", [])
        tco_install(inner)
        tco_make_old(inner)
        let faulty = FaultInjectingDriver::wrap(
          inner,
          fail_on_call=0,
          fail_after_execute=true,
          hard_kill_after_trigger=true,
        )
        let ctrl = tco_controller(faulty, later~)
        let diff = engine.generate_migration_diff(ctrl)
        let options = MigrationOptions::new(
          approved_diff=Some(
            approve_migration_diff(diff, exec_test_build_decisions(diff)),
          ),
        )
        faulty.arm(call)
        let _ = try {
          let _ = engine.migrate(ctrl, options~)
        } catch {
          _ => ()
        }
        guard faulty.triggered_sql() is Some(sql) else { break }
        // The first statement after those that change the columns.
        if sql.has_prefix("CREATE TABLE") && stops > 0 {
          break
        }
        if sql.contains("COLLATE") && sql.has_prefix("ALTER TABLE") {
          stops = stops + 1
        }
        if stops > 0 {
          let _ = engine.migrate(tco_controller(inner, later~), options~) catch {
            err => fail("after \{sql}: \{@debug.to_string(err)}")
          }
          assert_eq((sql, tco_columns(inner, other=true)), (sql, []))
        }
        call = call + 1
      }
      assert_true(stops > 10 && call < 200)
    }
  })
}

///|
async test "text collation: there is none to change on SQLite" {
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let _ = MigrationEngine::new().setup(
    tco_controller(driver),
    options=SetupMigrationOptions::install(),
  )
  let diff = MigrationEngine::new().generate_migration_diff(
    tco_controller(driver),
  )
  assert_eq(tco_changes(diff), [])
  driver.close()
}

///|
fn tco_small_schema() -> @core.Schema raise Error {
  @core.Schema::compile([
    @core.SchemaModule::new(
      "hash",
      entities=[
        @core.Entity::new("Doc", properties=[
          @core.Property::string("code", nullable=true),
          @core.Property::int("n"),
        ]),
      ],
      relations=[
        @core.Relation::new(
          name=Some("Near"),
          source="Doc",
          source_property="near",
          target="Doc",
          target_property="nearby",
          cardinality=ManyToMany,
        ),
      ],
    ),
  ])
}

///|
test "text collation: a manifest written before the rule is read, and is of the same model" {
  let manifest = build_migration_manifest(tco_small_schema())
  // As the version before computes it: the rule is not in the hash.
  assert_eq(
    manifest.model_hash,
    "b109cc64f030d6205b3212b9a3dc97d42a872554a0d117e0f2d57e50416328c6",
  )
  let json = manifest.to_json()
  guard json is Object(fields) else { fail("not an object") }
  assert_true(fields.get("text_collation") is Some(String("C")))
  let old = fields.copy()
  old.remove("text_collation")
  let read = migration_manifest_from_json(Json::object(old))
  assert_eq(read.text_collation, None)
  assert_eq(read.model_hash, manifest.model_hash)
}
