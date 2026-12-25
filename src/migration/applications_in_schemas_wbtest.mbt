// On PostgreSQL an application has the schema its sessions make tables in, the first of their
// `search_path` that is there. Several applications can be in one database, each in a schema: what
// one of them does, and what it is told, is the same as if it were alone, and it changes nothing of
// the others. The tests run an application with nothing beside it and with another one beside it that
// has the same names, and compare.

///|
/// The application: `before` and after a migration that drops an index, two constraints and the rule
/// that a relation is to one, changes the type of a column, and adds two tables that refer to each
/// other.
fn ais_schema(before : Bool) -> @core.Schema raise Error {
  let named = (name : String) => {
    @core.Entity::new(name, properties=[
      @core.Property::string("name", nullable=true),
    ])
  }
  let to = (
    source : String,
    source_property : String,
    target : String,
    cardinality : @core.Cardinality,
  ) => {
    @core.Relation::new(
      name=Some("\{source}_\{source_property}"),
      source~,
      source_property~,
      target~,
      target_property="\{source_property}_of",
      cardinality~,
    )
  }
  let entities = [
    @core.Entity::new(
      "Item",
      properties=[
        @core.Property::string("label"),
        @core.Property::string("kind", nullable=true),
        if before {
          @core.Property::int("size")
        } else {
          @core.Property::float("size")
        },
        @core.Property::int("due_at", nullable=true),
        @core.Property::boolean("rung", nullable=true),
        @core.Property::string(
          "body",
          nullable=true,
          storage_mode=ExternalBlobRef(max_inline_bytes=8),
        ),
      ],
      constraints=[
        @core.UniqueConstraint::new("one_label", ["label"]),
        ..if before {
          [@core.UniqueConstraint::new("one_kind", ["kind"])]
        } else {
          []
        },
      ],
      check_constraints=[
        @core.CheckConstraint::new(
          "not_negative",
          Compare(
            op=Gte,
            lhs=@core.ScalarExpr::col("size"),
            rhs=@core.ScalarExpr::int(0),
          ),
        ),
        ..if before {
          [
            @core.CheckConstraint::new(
              "small",
              Compare(
                op=Lte,
                lhs=@core.ScalarExpr::col("size"),
                rhs=@core.ScalarExpr::int(100),
              ),
            ),
          ]
        } else {
          []
        },
      ],
      indexes=[
        @core.IndexSpec::new("by_due", ["due_at"]),
        ..if before {
          [@core.IndexSpec::new("by_size", ["size"])]
        } else {
          []
        },
      ],
    ),
    named("Dept"),
    named("Emp"),
    ..if before {
      []
    } else {
      [named("Team"), named("Member")]
    },
  ]
  let relations = [
    to("Item", "next", "Item", if before { OneToOne } else { ManyToOne }),
    to("Emp", "dept", "Dept", ManyToOne),
    to("Dept", "lead", "Emp", OneToOne),
    ..if before {
      []
    } else {
      [
        to("Member", "team", "Team", ManyToOne),
        to("Team", "lead", "Member", OneToOne),
      ]
    },
  ]
  @core.Schema::compile([
    @core.SchemaModule::new(
      "ais",
      entities~,
      relations~,
      outboxes=[
        @core.OutboxSpec::new(
          name="items",
          topic="items",
          source_record="Item",
          mutation_types=[Create],
        ),
      ],
      scheduled_triggers=[
        @core.ScheduledTriggerSpec::new(
          name="due",
          host_entity="Item",
          due_at_property="due_at",
          on_due_patches=[
            @core.FieldPatchSpec::new(
              property="rung",
              expr=@core.FieldPatchExpr::literal(Json::boolean(true)),
            ),
          ],
        ),
      ],
    ),
  ])
}

///|
/// One of the applications: its sessions, and what it keeps outside the database.
priv struct AisApp {
  driver : &@driver.DatabaseDriver
  schema : String
  store : @storage.InMemoryBlobStore
}

///|
fn AisApp::controller(
  self : AisApp,
  before : Bool,
) -> @runtime.Controller raise Error {
  let schema = ais_schema(before)
  let ctrl = @computations.new_controller(
    schema,
    self.driver,
    clock=@runtime.ManualClock::new(initial_ms=1000L),
    blob_store=Some(self.store),
  )
  @async_computations.OutboxEngine::new(schema).attach(ctrl)
  @async_computations.ScheduledTriggerEngine::new(schema).attach(ctrl)
  ctrl
}

///|
/// Everything of the schema `name` that a session of `driver` finds in the system tables, with a dot
/// in place of the name; and the rows, if `rows`.
async fn ais_catalog(
  driver : &@driver.DatabaseDriver,
  name : String,
  rows~ : Bool,
) -> Array[String] raise Error {
  let lines : Array[String] = []
  let of_schema = "JOIN pg_namespace n ON n.oid = c.relnamespace WHERE n.nspname = $1"
  for
    sql in [
      "SELECT 'column ' || c.relname || '.' || a.attname || ' ' || format_type(a.atttypid, a.atttypmod) || ' ' || a.attnotnull FROM pg_attribute a JOIN pg_class c ON c.oid = a.attrelid AND c.relkind = 'r' \{of_schema} AND a.attnum > 0 AND NOT a.attisdropped",
      "SELECT 'index ' || c.relname || ' ' || pg_get_indexdef(c.oid) FROM pg_class c \{of_schema} AND c.relkind = 'i'",
      "SELECT 'constraint ' || c.relname || '.' || k.conname || ' ' || pg_get_constraintdef(k.oid) FROM pg_constraint k JOIN pg_class c ON c.oid = k.conrelid \{of_schema}",
      "SELECT 'other ' || c.relname || ' ' || c.relkind::text FROM pg_class c \{of_schema} AND c.relkind NOT IN ('r', 'i')",
    ] {
    for row in driver.query(sql, [Text(name)]) {
      guard row.get_at(0) is Some(Text(line)) else { fail(sql) }
      lines.push(
        line
        .replace_all(old="\"\{name}\".", new=".")
        .replace_all(old="\{name}.", new="."),
      )
    }
  }
  if rows {
    for
      row in driver.query(
        "SELECT c.relname::text, c.relkind::text FROM pg_class c \{of_schema} AND c.relkind IN ('r', 'S')",
        [Text(name)],
      ) {
      guard row.get_at(0) is Some(Text(table)) else { fail("no name") }
      let what = if row.get_at(1) == Some(Text("S")) {
        "t.last_value::text || ' ' || t.is_called::text"
      } else {
        "t::text"
      }
      for
        row in driver.query(
          "SELECT \{what} FROM \"\{name}\".\"\{table}\" AS t",
          [],
        ) {
        lines.push("row of \{table} \{@debug.to_string(row)}")
      }
    }
  }
  lines.sort_by((a, b) => a.lexical_compare(b))
  lines
}

///|
/// What the round of the background work has done.
async fn AisApp::round(self : AisApp, before : Bool) -> String raise Error {
  let worker = @async_computations.ManagedWorker::new(self.controller(before))
  let told : Array[String] = []
  worker.register_outbox_handler("items", entry => told.push(entry.record_id))
  let report = worker.tick_once(now_ms=Some(1000L))
  let errors = [
    ..report.outbox_errors,
    ..report.trigger_errors,
    ..report.external_blob_errors,
  ]
  "round: handled [\{told.join(" ")}], \{report.trigger_outcomes.length()} timers, in the store \{self.store.len()}, errors [\{errors.join("; ")}]"
}

///|
/// The rows of `Item` as a process reads them.
async fn AisApp::items(self : AisApp, before : Bool) -> String raise Error {
  let rows = self
    .controller(before)
    .find_records("Item")
    .map(row => {
      let value = (name : String) => @debug.to_string(row.get(name))
      "\{value("id")} \{value("label")} \{value("size")} \{value("rung")}"
    })
  rows.sort()
  "items: \{rows.join(", ")}"
}

///|
/// Sets the application up, works, and stops before the migration.
async fn AisApp::first(
  self : AisApp,
  label : String,
) -> Array[String] raise Error {
  let said = []
  let ctrl = self.controller(true)
  let setup = MigrationEngine::new().setup(
    ctrl,
    options=SetupMigrationOptions::install(),
  )
  said.push("setup: \{@debug.to_string(setup.mode)}")
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  for i, due in [500L, 5000L] {
    let item = writer.create_fact(
      "Item",
      Map([
        ("label", Text("\{label} \{i}")),
        ("size", Int(7L)),
        ("due_at", Int(due)),
        ("body", Text("a text of \{label} that is long")),
      ]),
    )
    said.push("made \{@debug.to_string(item.id())}")
  }
  let broken = try {
    ignore(
      writer.create_fact(
        "Dept",
        Map([("name", Text("d")), ("lead", Text("nobody"))]),
      ),
    )
    "not refused"
  } catch {
    _ => "refused"
  }
  said.push("a leader who is not there: \{broken}")
  said.push(self.round(true))
  said.push(self.items(true))
  said
}

///|
/// The migration, the work after it, and a process that starts then.
async fn AisApp::second(self : AisApp) -> Array[String] raise Error {
  let said = ["migration: \{between_migrate(self.controller(false))}"]
  let again = @debug.to_string(
    MigrationEngine::new().setup(self.controller(false)).mode,
  ) catch {
    err => @debug.to_string(err)
  }
  said.push("started: \{again}")
  said.push(self.round(false))
  said.push(self.items(false))
  said
}

///|
/// Applications in one database of its own: for each of `paths` the schema that is to be its own, and
/// the `search_path` of its sessions.
async fn[T] ais_applications(
  name : String,
  paths : Array[(String, String)],
  body : async (&@driver.DatabaseDriver, Array[AisApp]) -> T raise Error,
) -> T {
  @driver.with_isolated_pg_db(name, async fn(pg) {
    let admin : &@driver.DatabaseDriver = pg
    let opened : Array[@driver.PostgresDriver] = []
    let apps = []
    for of_app in paths {
      let (schema, path) = of_app
      ignore(admin.execute("CREATE SCHEMA IF NOT EXISTS \"\{schema}\"", []))
      let path = path
        .replace_all(old=",", new="%2C")
        .replace_all(old="\"", new="%22")
      let driver = @driver.PostgresDriver::open(
        "\{pg.url()}?options=-c%20search_path%3D\{path}",
        max_connections=3,
      )
      opened.push(driver)
      let driver : &@driver.DatabaseDriver = driver
      let own = driver.query("SELECT current_schema()::text", [])[0].get_at(0)
      assert_eq(own, Some(Text(schema)))
      apps.push(AisApp::{
        driver,
        schema,
        store: @storage.InMemoryBlobStore::new(),
      })
    }
    let outcome : Result[T, Error] = Ok(body(admin, apps)) catch {
      err => Err(err)
    }
    for driver in opened {
      let driver : &@driver.DatabaseDriver = driver
      driver.close()
    }
    match outcome {
      Ok(value) => value
      Err(Failure(_) as err) => raise err
      Err(err) => fail(@debug.to_string(err))
    }
  })
}

///|
/// The schema of an application, the `search_path` of its sessions, and the schema of another one,
/// which has the default one or that of the first the other way round.
let ais_neighbours : Array[(String, String, String)] = [
  ("app", "app", "public"),
  ("app", "app,public", "public"),
  ("public", "public", "app"),
  ("My.app", "\"My.app\",public", "public"),
]

///|
/// The indexes on `lost`, if given, are dropped by hand before the migration of the application.
async fn ais_compare(
  name : String,
  own : (String, String, String),
  lost : String?,
) -> Unit raise Error {
  let (schema, path, other) = own
  let run = async fn(
    admin : &@driver.DatabaseDriver,
    app : AisApp,
  ) -> Array[String] raise Error {
    let said = app.first("own")
    if lost is Some(columns) {
      let indexes = admin.query(
        "SELECT indexname::text FROM pg_indexes WHERE schemaname = $1 AND right(indexdef, length($2)) = $2",
        [Text(schema), Text(columns)],
      )
      assert_eq(indexes.length(), 1)
      guard indexes[0].get_at(0) is Some(Text(index)) else { fail("no name") }
      ignore(app.driver.execute("DROP INDEX \"\{index}\"", []))
    }
    said.append(app.second())
    said.append(ais_catalog(admin, schema, rows=false))
    said
  }
  let alone = ais_applications("\{name}_alone", [(schema, path)], async fn(
    admin,
    apps,
  ) {
    run(admin, apps[0])
  })
  ais_applications("\{name}_beside", [(schema, path), (other, other)], async fn(
    admin,
    apps,
  ) {
    let neighbour = apps[1]
    let neighbour_first = neighbour.first("other")
    let was = ais_catalog(admin, other, rows=true)
    let beside = run(admin, apps[0])
    let of_path = (difference : String) => "\{path}: \{difference}"
    assert_eq(of_path(frt_difference(alone, beside)), of_path("the same"))
    assert_eq(
      of_path(frt_difference(was, ais_catalog(admin, other, rows=true))),
      of_path("the same"),
    )
    // The other one is as able as before.
    assert_true(neighbour_first.contains("a leader who is not there: refused"))
    let second = neighbour.second()
    assert_eq(second[0], "migration: accepted")
    assert_eq(second[1], "started: Some(Exact)")
    assert_true(second[2].has_suffix("errors []"))
  })
}

///|
async test "applications in one database: each is as if it were alone (PostgreSQL)" {
  for i, own in ais_neighbours {
    ais_compare("ais_\{i}", own, None)
  }
}

///|
/// An index that the migration is to drop has been dropped by hand. The other application, which the
/// `search_path` goes on to, has one of that name.
async test "applications in one database: what one lacks is not taken from the other (PostgreSQL)" {
  for i, lost in ["(kind)", "(size)"] {
    ais_compare("ais_lost_\{i}", ais_neighbours[1], Some(lost))
  }
}

///|
/// An index that is there when the migration is planned can be gone when it is dropped. The plan is
/// that of the application in `public`; it is carried out where the own schema has the table without
/// its indexes, and the `search_path` goes on to `public`. So is taking a column away that has one.
async test "applications in one database: an index that is gone meanwhile is not dropped elsewhere (PostgreSQL)" {
  ais_applications("ais_gone", [("public", "public"), ("app", "app,public")], async fn(
    admin,
    apps,
  ) {
    ignore(apps[0].first("own"))
    for
      sql in [
        "ALTER TABLE \"public\".\"Item\" ADD COLUMN \"byHand\" TEXT", "CREATE INDEX \"ofHand\" ON \"public\".\"Item\" (\"byHand\")",
      ] {
      ignore(admin.execute(sql, []))
    }
    let next = apps[0].controller(false)
    let engine = MigrationEngine::new()
    let diff = engine.generate_migration_diff(next)
    let plan = engine.validate_approved_diff(
        next,
        Some(approve_migration_diff(diff, exec_test_build_decisions(diff))),
      ).schema_plan
    ignore(
      admin.execute(
        "CREATE TABLE \"app\".\"Item\" (LIKE \"public\".\"Item\")",
        [],
      ),
    )
    let was = ais_catalog(admin, "public", rows=false)
    let catalog = introspect_database_catalog(apps[0].driver)
    assert_true(catalog.tables.get("Item").unwrap().indexes.contains("ofHand"))
    let driver = apps[1].driver
    let tx = driver.begin_transaction(ReadCommitted)
    drop_relation_indexes_in_tx(tx, plan.relation_index_changes)
    apply_pre_recompute_constraint_cleanup_in_tx(tx, plan)
    drop_column_in_tx(tx, catalog, "Item", "byHand")
    driver.commit(tx)
    assert_true(!plan.relation_index_changes.is_empty())
    assert_true(!plan.constraint_changes.is_empty())
    assert_eq(
      frt_difference(was, ais_catalog(admin, "public", rows=false)),
      "the same",
    )
  })
}

///|
/// What becomes of each way to start with `app`, whose own schema has no table and a later one has:
/// what it is told, or that it has been let.
async fn AisApp::started(self : AisApp) -> Array[String] {
  let engine = MigrationEngine::new()
  let refused = (message : String) => {
    if message.contains("has no table of the framework, and 'public'") {
      "refused"
    } else {
      message
    }
  }
  let told = []
  let ways : Array[(String, async () -> Unit raise Error)] = [
    ("attached", () => ignore(engine.setup(self.controller(true)))),
    (
      "by the hook",
      () => {
        let ctrl = self.controller(true)
        ctrl.register_setup_hook(engine.as_setup_hook())
        ctrl.setup()
      },
    ),
    ("by the controller", () => self.controller(true).setup()),
    (
      "compared",
      () => ignore(engine.generate_migration_diff(self.controller(false))),
    ),
    (
      "migrated under the lock",
      () => ignore(engine.migrate(self.controller(false))),
    ),
    (
      "given a baseline",
      () => ignore(engine.create_migration_baseline(self.controller(true))),
    ),
    (
      "installed by the hook",
      () => {
        let ctrl = self.controller(true)
        ctrl.register_setup_hook(
          engine.as_setup_hook(options=SetupMigrationOptions::install()),
        )
        ctrl.setup()
      },
    ),
    (
      "installed",
      () => {
        ignore(
          engine.setup(
            self.controller(true),
            options=SetupMigrationOptions::install(),
          ),
        )
      },
    ),
  ]
  for way in ways {
    let (name, start) = way
    let end = try {
      start()
      "let"
    } catch {
      MigrationError::Storage(Unsupported(message)) => refused(message)
      @runtime.RuntimeError::Storage(Unsupported(message)) => refused(message)
      err => @debug.to_string(err)
    }
    told.push("\{name}: \{end}")
  }
  told
}

///|
/// The own schema has no table, and `public`, further on in the `search_path`, has those of an
/// application: it is not taken for a new database unless that is asked for.
async test "applications in one database: an empty schema before another one is no new database (PostgreSQL)" {
  let told = ais_applications(
    "ais_attach",
    [("app", "app,public"), ("public", "public")],
    async fn(admin, apps) {
      ignore(apps[1].first("other"))
      let was = ais_catalog(admin, "public", rows=true)
      let told = apps[0].started()
      assert_eq(
        frt_difference(was, ais_catalog(admin, "public", rows=true)),
        "the same",
      )
      told.join("\n")
    },
  )
  inspect(
    told,
    content=(
      #|attached: refused
      #|by the hook: refused
      #|by the controller: refused
      #|compared: refused
      #|migrated under the lock: refused
      #|given a baseline: refused
      #|installed by the hook: let
      #|installed: let
    ),
  )
}

///|
/// The default `search_path` begins with the name of the user. Somebody makes a schema of that name,
/// and the sessions of an application whose tables are in `public` make tables there from then on.
async test "applications in one database: a schema with the name of the user is made later (PostgreSQL)" {
  let told = @driver.with_isolated_pg_db("ais_user", async fn(pg) {
    let admin : &@driver.DatabaseDriver = pg
    let app = AisApp::{
      driver: admin,
      schema: "public",
      store: @storage.InMemoryBlobStore::new(),
    }
    ignore(app.first("own"))
    guard admin.query("SELECT current_user::text", [])[0].get_at(0)
      is Some(Text(user)) else {
      fail("no user")
    }
    ignore(admin.execute("CREATE SCHEMA \"\{user}\"", []))
    let told = app.started()
    assert_eq(ais_catalog(admin, user, rows=true), [])
    told.join("\n")
  })
  inspect(
    told,
    content=(
      #|attached: refused
      #|by the hook: refused
      #|by the controller: refused
      #|compared: refused
      #|migrated under the lock: refused
      #|given a baseline: refused
      #|installed by the hook: refused
      #|installed: refused
    ),
  )
}

///|
/// The sequence that the ids are counted in is gone, and the `search_path` goes on to one of the same
/// name.
async test "applications in one database: ids are not counted in the sequence of another one (PostgreSQL)" {
  let told = ais_applications(
    "ais_sequence",
    [("app", "app,public"), ("public", "public")],
    async fn(_admin, apps) {
      ignore(apps[1].first("other"))
      frt_attach(
        apps[0].driver,
        "DROP SEQUENCE \"\{@storage.postgres_id_sequence_name}\"",
        false,
      )
    },
  )
  inspect(
    told,
    content="refused: missing sequence \"_axiom_id_seq\"; then attached",
  )
}

///|
/// The lock of a migration is that of one application.
async test "applications in one database: they do not wait for each other (PostgreSQL)" {
  ais_applications(
    "ais_locks",
    [("public", "public"), ("app", "app,public"), ("app", "app,public")],
    async fn(_admin, apps) {
      let said = []
      for app in apps[:2] {
        ignore(app.first(app.schema))
      }
      let lock = acquire_migration_lock(apps[1].driver)
      for app in [apps[2], apps[0]] {
        let outcome = try {
          let lock = acquire_migration_lock(app.driver)
          lock.release(app.driver)
          "free"
        } catch {
          MigrationLockBusy(..) => "busy"
          err => @debug.to_string(err)
        }
        said.push("\{app.schema}: \{outcome}")
      }
      lock.release(apps[1].driver)
      inspect(said.join(", "), content="app: busy, public: free")
    },
  )
}

///|
/// What an installation keeps while it begins and while it ends holds up its own application only.
async test "applications in one database: they are installed at the same time (PostgreSQL)" {
  ais_applications(
    "ais_installed",
    [("app", "app,public"), ("app", "app,public"), ("public", "public")],
    async fn(_admin, apps) {
      let said = []
      let tx = apps[0].driver.begin_transaction(ReadCommitted)
      lock_installations_in_tx(tx)
      for app in apps[1:] {
        let beside = app.driver.begin_transaction(ReadCommitted)
        ignore(beside.execute("SET LOCAL lock_timeout = '300ms'", []))
        let outcome = try {
          lock_installations_in_tx(beside)
          "free"
        } catch {
          @driver.DriverError::RetryableConflict(sqlstate=Some("55P03"), ..) =>
            "busy"
          err => @debug.to_string(err)
        }
        app.driver.rollback(beside)
        said.push("\{app.schema}: \{outcome}")
      }
      apps[0].driver.rollback(tx)
      inspect(said.join(", "), content="app: busy, public: free")
    },
  )
}

///|
/// None of the schemas of the `search_path` is there: that is told before anything else.
async test "applications in one database: a session without a schema is told so (PostgreSQL)" {
  @driver.with_isolated_pg_db("ais_nowhere", async fn(pg) {
    let driver = @driver.PostgresDriver::open(
      "\{pg.url()}?options=-c%20search_path%3Dnowhere",
      max_connections=2,
    )
    let on : &@driver.DatabaseDriver = driver
    let app = AisApp::{
      driver: on,
      schema: "",
      store: @storage.InMemoryBlobStore::new(),
    }
    let told = app.started()
    on.close()
    for line in told {
      assert_true(
        line.contains(
          "none of the schemas of the search_path (nowhere) is there",
        ),
        msg=line,
      )
      assert_true(line.contains("CREATE SCHEMA"), msg=line)
    }
    assert_eq(told.length(), 8)
  })
}
