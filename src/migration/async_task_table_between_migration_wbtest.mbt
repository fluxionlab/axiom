// The migration engine creates the asynchronous task tables of the schema it
// installs or migrates to and clears the unapplied tasks of the task tables
// the previous `_MigrationManifest_` records. Whether a task table is another
// table is decided as the database decides it (PostgreSQL truncates an
// identifier to 63 bytes, SQLite ignores ASCII case), and a task table must
// not be the task table of the asynchronous computation on another target: a
// task table does not record which computation a task belongs to, so clearing
// one computation's tasks would remove the other's. These tests check that
// `migrate`, `setup` and `create_migration_baseline` refuse such schemas
// before any statement, on SQLite and PostgreSQL.

///|
/// Entity `entity` (status, label) and `Shadow` (name, tag, memo). `Shadow.tag`
/// and `Shadow.memo` are asynchronous Custom computations when `tag_table` and
/// `memo_table` name their task tables (`""` selects the default name).
fn between_schema(
  tag_table : String?,
  memo_table : String?,
  entity~ : String = "Tk",
) -> @core.Schema raise Error {
  let bindings = []
  for pair in [("tag", tag_table), ("memo", memo_table)] {
    if pair.1 is Some(name) {
      bindings.push(
        @core.ComputationBinding::new(
          id=Some("shadow_" + pair.0),
          target=@core.BindingTarget::Property(record="Shadow", property=pair.0),
          spec=@core.ComputationSpec::Custom(
            @core.CustomComputationSpec::new(
              name="shadow_" + pair.0,
              async_config=Some(@core.AsyncConfig::new(task_record_name=name)),
            ),
          ),
        ),
      )
    }
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "async_task_table_between_migration",
      entities=[
        @core.Entity::new(entity, properties=[
          @core.Property::string("status"),
          @core.Property::string("label"),
        ]),
        @core.Entity::new("Shadow", properties=[
          @core.Property::string("name"),
          @core.Property::string("tag", nullable=true),
          @core.Property::string("memo", nullable=true),
        ]),
      ],
      computation_bindings=bindings,
    ),
  ])
}

///|
/// A controller of `schema` with no asynchronous engine: the built-in computations, and
/// handlers that give nothing for every asynchronous Custom computation. Their tasks are kept
/// elsewhere (`tasks_kept`).
fn between_controller(
  schema : @core.Schema,
  driver : &@driver.DatabaseDriver,
  blob_store~ : &@storage.ExternalBlobStore? = None,
) -> @runtime.Controller {
  let callbacks = @computations.ComputationCallbacks::new()
  for binding in schema.resolved_bindings() {
    if binding.spec is Custom({ async_config: Some(_), name, .. }) {
      callbacks.register_custom_handlers(
        name,
        @computations.CustomComputationHandlers::new(
          compute_full=Some((_ctx, _host_id, _deps) => Skip),
        ),
      )
    }
  }
  let ctrl = @computations.new_controller(
    schema,
    driver,
    callbacks=Some(callbacks),
    blob_store~,
  )
  tasks_kept(ctrl)
  ctrl
}

///|
/// Generates, approves and runs the migration to `controller`'s schema; the
/// outcome as `migration_collision_outcome` names it.
async fn between_migrate(controller : @runtime.Controller) -> String {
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
    err => migration_collision_outcome(err)
  }
}

///|
/// The `status` of every row of the physical table `table`, sorted; `["no
/// table"]` when it does not exist.
async fn between_statuses(
  driver : &@driver.DatabaseDriver,
  table : String,
) -> Array[String] {
  let rows = driver
    .query(
      "SELECT \"status\" FROM " + driver.dialect().quote_identifier(table),
      [],
    )
    .map(fn(r) {
      r.get("status").bind(@driver.SqlValue::as_text).unwrap_or("?")
    }) catch {
      _ => return ["no table"]
    }
  rows.sort()
  rows
}

///|
/// Installs the schema without an asynchronous computation and writes three
/// rows of `entity` (`pending`, `done`, `success`), then migrates to the
/// schema whose `Shadow.tag` and `Shadow.memo` name `tag_table` and
/// `memo_table`. Returns the outcome of the migration and the statuses of
/// `entity`'s rows afterwards.
async fn run_between_migration(
  driver : &@driver.DatabaseDriver,
  tag_table : String?,
  memo_table : String?,
  entity~ : String = "Tk",
) -> (String, Array[String]) raise Error {
  let ctrl1 = @computations.new_controller(
    between_schema(None, None, entity~),
    driver,
  )
  let _ = MigrationEngine::new().setup(
    ctrl1,
    options=SetupMigrationOptions::install(),
  )
  let writer = ctrl1.test_writer(@test_support.TestCap::mint())
  for p in [("t1", "pending"), ("t2", "done"), ("t3", "success")] {
    let _ = writer.create_fact(
      entity,
      Map([
        ("label", @driver.SqlValue::Text(p.0)),
        ("status", @driver.SqlValue::Text(p.1)),
      ]),
    )
  }
  let outcome = between_migrate(
    between_controller(between_schema(tag_table, memo_table, entity~), driver),
  )
  let rows = ctrl1
    .find_records(entity)
    .map(fn(r) {
      r.get("status").bind(@driver.SqlValue::as_text).unwrap_or("?")
    })
  rows.sort()
  (outcome, rows)
}

///|
/// `run_between_migration` on SQLite and on PostgreSQL.
async fn run_between_migration_on_both(
  suite : String,
  tag_table : String?,
  memo_table : String?,
  entity~ : String = "Tk",
) -> ((String, Array[String]), (String, Array[String])) raise Error {
  let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let on_sqlite = run_between_migration(sqlite, tag_table, memo_table, entity~)
  sqlite.close()
  let on_postgres = @driver.with_isolated_pg_db(suite, async fn(pg) {
    let driver : &@driver.DatabaseDriver = pg
    run_between_migration(driver, tag_table, memo_table, entity~)
  })
  (on_sqlite, on_postgres)
}

///|
let between_rows_untouched : Array[String] = ["done", "pending", "success"]

///|
async test "async task table between: migrating to two asynchronous computations with one task table is refused on SQLite and PostgreSQL" {
  let prefix = "T" + "a".repeat(62)
  let refused = ("rejected", between_rows_untouched)
  assert_eq(
    [
      run_between_migration_on_both(
        "between_same",
        Some("Shared"),
        Some("Shared"),
      ),
      run_between_migration_on_both(
        "between_case",
        Some("Shared"),
        Some("shared"),
      ),
      run_between_migration_on_both(
        "between_length",
        Some(prefix + "_one"),
        Some(prefix + "_two"),
      ),
    ],
    [(refused, refused), (refused, refused), (refused, refused)],
  )
}

///|
async test "async task table between: installing or baselining two asynchronous computations with one task table is refused before any table is created" {
  let outcomes : Array[(String, String, Array[String])] = []
  for step in ["setup(install)", "create_migration_baseline"] {
    let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    let ctrl = between_controller(
      between_schema(Some("Shared"), Some("Shared")),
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
/// The entity's physical name is 63 bytes; the task table name is that name
/// followed by `_late`. PostgreSQL truncates the task table name to the
/// entity's name.
async test "async task table between: migrating to a task table name longer than 63 bytes whose first 63 bytes are an entity's table is refused on SQLite and PostgreSQL and the entity's rows stay" {
  let entity = "Tk" + "a".repeat(61)
  let refused = ("rejected", between_rows_untouched)
  assert_eq(
    run_between_migration_on_both(
      "between_long_entity",
      Some(entity + "_late"),
      None,
      entity~,
    ),
    (refused, refused),
  )
}

///|
/// Control: two asynchronous computations with task tables of their own, one a
/// 63-byte name that differs from the 63-byte entity name in its last byte.
async test "async task table between control: migrating to two asynchronous computations with different task tables is accepted on SQLite and PostgreSQL and touches no entity row" {
  let entity = "Tk" + "a".repeat(61)
  let accepted = ("accepted", between_rows_untouched)
  assert_eq(
    [
      run_between_migration_on_both(
        "between_control",
        Some("TagTasks"),
        Some("MemoTasks"),
      ),
      run_between_migration_on_both(
        "between_control_long",
        Some("Tk" + "a".repeat(60) + "b"),
        Some(""),
        entity~,
      ),
    ],
    [(accepted, accepted), (accepted, accepted)],
  )
}

///|
/// The previous manifest records `Shared` as the task table of `Shadow.tag`;
/// that table holds three tasks (`pending`, `success`, `failed`). The new
/// schema declares `next_tag` and `next_memo`. A migration clears the
/// unapplied tasks of a previous task table the new schema no longer uses for
/// that computation; when the new schema declares that table for the
/// computation on another target, those statements would act on that
/// computation's task table. Returns the outcome and the statuses left in
/// `Shared`.
async fn run_between_previous(
  driver : &@driver.DatabaseDriver,
  next_tag : String?,
  next_memo : String?,
) -> (String, Array[String]) raise Error {
  let v1 = between_schema(Some("Shared"), None)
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
      config=@core.AsyncConfig::new(task_record_name="Shared"),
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
      driver.dialect().quote_identifier("Shared") +
      " (\"status\", \"args\", \"freshness_key\", \"host_record_id\") VALUES ('" +
      status +
      "', '{}', 'k', 'h1')",
      [],
    )
  }
  let outcome = between_migrate(
    between_controller(between_schema(next_tag, next_memo), driver),
  )
  (outcome, between_statuses(driver, "Shared"))
}

///|
async fn run_between_previous_on_both(
  suite : String,
  next_tag : String?,
  next_memo : String?,
) -> ((String, Array[String]), (String, Array[String])) raise Error {
  let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let on_sqlite = run_between_previous(sqlite, next_tag, next_memo)
  sqlite.close()
  let on_postgres = @driver.with_isolated_pg_db(suite, async fn(pg) {
    let driver : &@driver.DatabaseDriver = pg
    run_between_previous(driver, next_tag, next_memo)
  })
  (on_sqlite, on_postgres)
}

///|
async test "async task table between: migrating to a schema that gives the previous manifest's task table to the computation on another target is refused on SQLite and PostgreSQL and the table's rows stay" {
  let refused = ("rejected", ["failed", "pending", "success"])
  assert_eq(
    [
      run_between_previous_on_both(
        "between_previous_moved",
        None,
        Some("Shared"),
      ),
      run_between_previous_on_both(
        "between_previous_moved_case",
        None,
        Some("shared"),
      ),
      run_between_previous_on_both(
        "between_previous_swapped",
        Some("TagTasks"),
        Some("Shared"),
      ),
    ],
    [(refused, refused), (refused, refused), (refused, refused)],
  )
}

///|
/// Control: the computation keeps its task table (no statement on it), or
/// stops being asynchronous while no other computation takes the table (its
/// unapplied tasks are cleared, as before).
async test "async task table between control: a previous manifest's task table the new schema keeps for the same computation, or gives to none, is accepted on SQLite and PostgreSQL" {
  let kept = ("accepted", ["failed", "pending", "success"])
  let retired = ("accepted", ["failed"])
  assert_eq(
    [
      run_between_previous_on_both(
        "between_previous_kept",
        Some("Shared"),
        Some("MemoTasks"),
      ),
      run_between_previous_on_both("between_previous_retired", None, None),
    ],
    [(kept, kept), (retired, retired)],
  )
}
