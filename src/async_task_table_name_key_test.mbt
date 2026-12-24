// Whether two names are one table is decided by the database, not by the
// strings. PostgreSQL truncates an identifier longer than 63 bytes to 63 bytes
// (at a character boundary), so a task table name whose first 63 bytes are an
// entity's physical name is that entity's table there; SQLite ignores ASCII
// case in table names. The engine compares names by one key that applies both
// rules, wherever it decides that a task table is, or is not, another table:
// against the tables of a controller's schema, against the task tables the
// schema declares for other computations, and against the task tables its own
// definitions already claimed.
//
// These tests use a declared definition (`Hst.note`, or `Hst.note` and
// `Hst.memo`, are asynchronous Custom computations whose `async_config` equals
// the definition's `config`), so only the task table's name decides.

///|
/// "accepted" when `f` returned. When `f` raised an error naming the task table
/// `task_table`: "refused: an entity's table", "refused: another computation's
/// task table" or "refused: claimed" by what the error says the table also is
/// ("refused" when it says none of them). "other error" otherwise.
async fn tnk_outcome(
  task_table : String,
  f : async () -> Unit raise Error,
) -> String {
  try {
    f()
    "accepted"
  } catch {
    err => {
      let text = @debug.to_string(err)
      if !text.contains("async task table '" + task_table + "'") {
        "other error"
      } else if text.contains(
          "is also the physical name of the table of entity '",
        ) {
        "refused: an entity's table"
      } else if text.contains(
          "is also the task table of the asynchronous computation the schema declares on '",
        ) {
        "refused: another computation's task table"
      } else if text.contains("is already claimed by computation '") {
        "refused: claimed"
      } else {
        "refused"
      }
    }
  }
}

///|
fn tnk_config(task_table : String) -> @core.AsyncConfig {
  @core.AsyncConfig::new(
    task_record_name=task_table,
    orphan_policy=@core.OrphanTaskPolicy::DeleteOnHostDelete,
  )
}

///|
/// An asynchronous Custom computation property `property` (Custom name
/// `<property>_async`) whose task table is `task_table`.
fn tnk_async_property(property : String, task_table : String) -> @core.Property {
  @core.Property::string(
    property,
    nullable=true,
    computation=Some(
      @core.ComputationSpec::Custom(
        @core.CustomComputationSpec::new(
          name=property + "_async",
          async_config=Some(tnk_config(task_table)),
        ),
      ),
    ),
  )
}

///|
/// The definition of the declared computation `Hst.<property>`: id
/// `Hst.<property>`, the configuration `tnk_async_property` declares.
fn tnk_def(
  property : String,
  task_table : String,
  id~ : String = "Hst." + property,
) -> @async_computations.AsyncComputationDef {
  @async_computations.AsyncComputationDef::new(
    id,
    @runtime.ComputationTarget::Property(entity="Hst", property~),
    config=tnk_config(task_table),
    skip_setup_init=Some(true),
    compute=fn(_ctx, _id) { @async_computations.AsyncComputeOutcome::Skip },
    async_return=fn(_rc, _args, _result) {
      @async_computations.AsyncReturnApplyResult::NoOp
    },
  )
}

///|
/// The built-in registry for `schema` with handlers that compute nothing for
/// the Custom computations `note_async` and `memo_async`.
fn tnk_registry() -> @runtime.ComputationRegistry {
  let callbacks = @computations.ComputationCallbacks::new()
  for name in ["note_async", "memo_async"] {
    callbacks.register_custom_handlers(
      name,
      @computations.CustomComputationHandlers::new(
        compute_full=Some(fn(_ctx, _host_id, _deps) {
          @runtime.ComputationOutput::Skip
        }),
      ),
    )
  }
  @computations.builtin_computation_registry(callbacks=Some(callbacks))
}

///|
/// Entity `entity` with the columns of a task table, and `Hst` whose `note` is
/// the asynchronous computation with task table `task_table`.
fn tnk_entity_schema(
  entity : String,
  task_table : String,
) -> @core.Schema raise @core.SchemaError {
  @core.Schema::compile([
    @core.SchemaModule::new("async_task_table_name_key", entities=[
      @core.Entity::new(entity, properties=[
        @core.Property::string("status"),
        @core.Property::string("label"),
        @core.Property::string("host_record_id", nullable=true),
        @core.Property::string("args", nullable=true),
        @core.Property::string("result", nullable=true),
        @core.Property::string("freshness_key", nullable=true),
      ]),
      @core.Entity::new("Hst", properties=[
        @core.Property::string("name"),
        tnk_async_property("note", task_table),
      ]),
    ]),
  ])
}

///|
let tnk_entity_paths : Array[String] = [
  "registered before attach", "registered after setup, host deleted", "registered after setup, list_tasks",
  "registered after setup, invalidate_unapplied_tasks",
]

///|
/// On `driver`, entity `entity` has three rows (`t1` pending, `t2` done, `t3`
/// success, all on host `h1`); the schema declares `Hst.note` with the task
/// table `declared`. The engine gets the definition of `Hst.note` with task
/// table `task_table` at the point `path` names and reaches the task
/// table: through `attach` and `setup`, or, after `setup`, through the delete
/// of `h1`, `list_tasks` or `invalidate_unapplied_tasks`. With `own_table`, the
/// task table is created (as the engine would) with one pending task on `h1`
/// before a late definition uses it. Returns the outcome (`tnk_outcome`), the
/// entity's rows and, with `own_table`, the task table's rows (`pin_task_rows`;
/// `[]` without `own_table`: there the task table's name may read the entity's
/// table).
async fn tnk_entity_run(
  driver : &@driver.DatabaseDriver,
  entity : String,
  task_table : String,
  path : String,
  own_table : Bool,
  declared~ : String = task_table,
) -> (String, Array[(String, String)], Array[String]) raise Error {
  let schema = tnk_entity_schema(entity, declared)
  let registry = tnk_registry()
  let before_attach = path == "registered before attach"
  // A first controller creates the entity tables and writes the rows.
  let seed = @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    registry~,
  )
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    registry~,
  )
  let engine = @async_computations.AsyncComputationEngine::new()
  let kept = tasks_kept(if before_attach { seed } else { ctrl })
  if before_attach {
    seed.setup()
  } else {
    engine.attach(ctrl)
    ctrl.setup()
  }
  let writer = (if before_attach { seed } else { ctrl }).test_writer(
    @test_support.TestCap::mint(),
  )
  let _ = writer.create_fact(
    "Hst",
    Map([
      ("id", @driver.SqlValue::Text("h1")),
      ("name", @driver.SqlValue::Text("first")),
    ]),
  )
  for p in [("t1", "pending"), ("t2", "done"), ("t3", "success")] {
    let _ = writer.create_fact(
      entity,
      Map([
        ("label", @driver.SqlValue::Text(p.0)),
        ("status", @driver.SqlValue::Text(p.1)),
        ("host_record_id", @driver.SqlValue::Text("h1")),
      ]),
    )
  }
  if own_table && !before_attach {
    ltr_create_own_task_table(driver, name=task_table)
    pin_insert_task(driver, "pending", "h1", table=task_table)
  }
  kept.ends()
  engine.register(tnk_def("note", task_table))
  let outcome = tnk_outcome(task_table, async fn() raise Error {
    match path {
      "registered before attach" => {
        engine.attach(ctrl)
        ctrl.setup()
      }
      "registered after setup, host deleted" => {
        let _ = writer.delete_fact(
          "Hst",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text("h1")),
        )
      }
      "registered after setup, list_tasks" => {
        let _ = engine.list_tasks(driver, "Hst.note")
      }
      _ => {
        let _ = engine.invalidate_unapplied_tasks(
          ctrl,
          "Hst.note",
          @async_computations.AsyncInvalidationScope::All,
        )
      }
    }
  })
  let rows = seed
    .find_records(entity)
    .map(fn(r) {
      (
        r.get("label").bind(@driver.SqlValue::as_text).unwrap_or("?"),
        r.get("status").bind(@driver.SqlValue::as_text).unwrap_or("?"),
      )
    })
  rows.sort()
  let tasks = if own_table {
    pin_task_rows(driver, table=task_table)
  } else {
    []
  }
  (outcome, rows, tasks)
}

///|
async fn tnk_entity_run_all(
  suite : String,
  entity : String,
  task_table : String,
  own_table : Bool,
  declared~ : String = task_table,
) -> Array[(String, String, (String, Array[(String, String)], Array[String]))] raise Error {
  let out = []
  for i, path in tnk_entity_paths {
    let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    out.push(
      (
        "SQLite",
        path,
        tnk_entity_run(sqlite, entity, task_table, path, own_table, declared~),
      ),
    )
    sqlite.close()
    let on_postgres = @driver.with_isolated_pg_db(suite + "_" + i.to_string(), async fn(
      pg,
    ) {
      let driver : &@driver.DatabaseDriver = pg
      tnk_entity_run(driver, entity, task_table, path, own_table, declared~)
    })
    out.push(("PostgreSQL", path, on_postgres))
  }
  out
}

///|
/// What `tnk_entity_run_all` gives when every path has `result`.
fn tnk_on_every_path(
  result : (String) -> (String, Array[(String, String)], Array[String]),
) -> Array[(String, String, (String, Array[(String, String)], Array[String]))] {
  let out = []
  for path in tnk_entity_paths {
    out.push(("SQLite", path, result(path)))
    out.push(("PostgreSQL", path, result(path)))
  }
  out
}

///|
/// The entity's physical name is 63 bytes; the task table name is that name
/// followed by `_late` (68 bytes). PostgreSQL truncates the task table name to
/// the entity's name.
async test "async task table name key: a task table name longer than 63 bytes whose first 63 bytes are an entity's table is refused on every path, on SQLite and PostgreSQL, and the entity's rows stay" {
  let entity = "Tk" + "a".repeat(61)
  let task_table = entity + "_late"
  assert_eq(
    tnk_entity_run_all("tnk_long", entity, task_table, false),
    tnk_on_every_path(fn(_path) {
      ("refused: an entity's table", ltr_tk_untouched, [])
    }),
  )
}

///|
/// The entity's physical name is 62 bytes; the task table name is that name
/// followed by one two-byte character (64 bytes). PostgreSQL truncates at a
/// character boundary, to the entity's 62 bytes. A schema cannot declare such a
/// name (`task_record_name` must be an ASCII identifier), so the schema
/// declares `Hst.note` with `TkTasks` and the definition differs from it; the
/// definition is refused because of the entity's table, which is checked
/// first.
async test "async task table name key: a task table name truncated at a character boundary to an entity's table is refused on every path, on SQLite and PostgreSQL, and the entity's rows stay" {
  let entity = "Tk" + "a".repeat(60)
  let task_table = entity + "é"
  assert_eq(
    tnk_entity_run_all(
      "tnk_boundary",
      entity,
      task_table,
      false,
      declared="TkTasks",
    ),
    tnk_on_every_path(fn(_path) {
      ("refused: an entity's table", ltr_tk_untouched, [])
    }),
  )
}

///|
/// Control. A task table name of exactly 63 bytes is not truncated: one that
/// differs from the 63-byte entity name in its last byte is a table of its own
/// on both databases. `setup` creates it; a late definition uses it (the
/// pending task on the deleted host goes, `invalidate_unapplied_tasks` removes
/// it), and no entity row changes.
async test "async task table name key control: a task table name of 63 bytes that is no other table is used on every path, on SQLite and PostgreSQL, and no entity row changes" {
  let expected = tnk_on_every_path(fn(path) {
    let tasks = match path {
      "registered after setup, list_tasks" => ["pending"]
      _ => []
    }
    ("accepted", ltr_tk_untouched, tasks)
  })
  assert_eq(
    tnk_entity_run_all(
      "tnk_control_last",
      "Tk" + "a".repeat(61),
      "Tk" + "a".repeat(60) + "b",
      true,
    ),
    expected,
  )
}

///|
/// One engine, two definitions on different targets (`Hst.note`, `Hst.memo`):
/// the outcome of registering the second after the first.
async fn tnk_register_two(first : String, second : String) -> String {
  let engine = @async_computations.AsyncComputationEngine::new()
  tnk_outcome(second, fn() raise Error {
    engine.register(tnk_def("note", first))
    engine.register(tnk_def("memo", second))
  })
}

///|
async test "async task table name key: one engine refuses a second definition whose task table may be the first one's table, and accepts 63-byte names that differ" {
  let prefix = "T" + "a".repeat(62)
  let short = "T" + "a".repeat(61)
  assert_eq(
    [
      tnk_register_two("Shared", "Shared"),
      tnk_register_two("Shared", "shared"),
      tnk_register_two(prefix + "_one", prefix + "_two"),
      tnk_register_two(short + "1", short + "2"),
      tnk_register_two("TkTasks", "TkOther"),
    ],
    [
      "refused: claimed", "refused: claimed", "refused: claimed", "accepted", "accepted",
    ],
  )
}

///|
/// `Hst.note` and `Hst.memo` are asynchronous computations declared with the
/// task tables `note_table` and `memo_table`; engine A holds the definition of
/// `Hst.note`, engine B that of `Hst.memo`, each equal to its declaration.
///
/// "registered before attach": both engines are attached and `setup` runs.
///
/// "registered after setup": both engines are attached without a definition
/// and `setup` runs; the table `note_table` is created with two pending tasks
/// on host `h1` (a task table does not record which computation a task belongs
/// to); then the engines get their definitions and engine A is asked to
/// invalidate the unapplied tasks of `Hst.note`, and `h1` is deleted.
///
/// Returns a line per step with its outcome (`tnk_outcome` for the task table
/// of the step's definition), stopping after the first step that was not
/// accepted, and the statuses of the rows of `note_table` at the end
/// (`pin_task_rows`).
async fn tnk_two_computations(
  driver : &@driver.DatabaseDriver,
  note_table : String,
  memo_table : String,
  timing : String,
) -> (Array[String], Array[String]) raise Error {
  let schema = @core.Schema::compile([
    @core.SchemaModule::new("async_task_table_name_key_two", entities=[
      @core.Entity::new("Hst", properties=[
        @core.Property::string("name"),
        tnk_async_property("note", note_table),
        tnk_async_property("memo", memo_table),
      ]),
    ]),
  ])
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    registry=tnk_registry(),
  )
  let engine_a = @async_computations.AsyncComputationEngine::new()
  let engine_b = @async_computations.AsyncComputationEngine::new()
  let log : Array[String] = []
  if timing == "registered before attach" {
    engine_a.register(tnk_def("note", note_table))
    engine_b.register(tnk_def("memo", memo_table))
    let attach_a = tnk_outcome(note_table, fn() raise Error {
      engine_a.attach(ctrl)
    })
    let attach_b = tnk_outcome(memo_table, fn() raise Error {
      engine_b.attach(ctrl)
    })
    log.push("attach A: " + attach_a)
    log.push("attach B: " + attach_b)
    if attach_a == "accepted" && attach_b == "accepted" {
      let setup = try {
        ctrl.setup()
        "accepted"
      } catch {
        _ => "failed"
      }
      log.push("setup: " + setup)
    }
    return (log, pin_task_rows(driver, table=note_table))
  }
  let kept = tasks_kept(ctrl)
  engine_a.attach(ctrl)
  engine_b.attach(ctrl)
  ctrl.setup()
  ltr_create_own_task_table(driver, name=note_table)
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  let _ = writer.create_fact(
    "Hst",
    Map([
      ("id", @driver.SqlValue::Text("h1")),
      ("name", @driver.SqlValue::Text("first")),
    ]),
  )
  pin_insert_task(driver, "pending", "h1", table=note_table)
  pin_insert_task(driver, "pending", "h1", table=note_table)
  kept.ends()
  engine_a.register(tnk_def("note", note_table))
  engine_b.register(tnk_def("memo", memo_table))
  let invalidate = tnk_outcome(note_table, async fn() raise Error {
    let _ = engine_a.invalidate_unapplied_tasks(
      ctrl,
      "Hst.note",
      @async_computations.AsyncInvalidationScope::All,
    )
  })
  log.push("A invalidates the tasks of Hst.note: " + invalidate)
  if invalidate == "accepted" {
    return (log, pin_task_rows(driver, table=note_table))
  }
  let list_b = tnk_outcome(memo_table, async fn() raise Error {
    let _ = engine_b.list_tasks(driver, "Hst.memo")
  })
  log.push("B lists the tasks of Hst.memo: " + list_b)
  let delete = try {
    let _ = writer.delete_fact(
      "Hst",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("h1")),
    )
    "accepted"
  } catch {
    err => {
      let text = @debug.to_string(err)
      if text.contains(
          "is also the task table of the asynchronous computation the schema declares on '",
        ) {
        "refused: another computation's task table"
      } else {
        "other error"
      }
    }
  }
  log.push("h1 is deleted: " + delete)
  (log, pin_task_rows(driver, table=note_table))
}

///|
/// `tnk_two_computations` for both timings on SQLite and PostgreSQL.
async fn tnk_two_computations_all(
  suite : String,
  note_table : String,
  memo_table : String,
) -> Array[(String, String, (Array[String], Array[String]))] raise Error {
  let out = []
  for i, timing in ["registered before attach", "registered after setup"] {
    let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    out.push(
      (
        "SQLite",
        timing,
        tnk_two_computations(sqlite, note_table, memo_table, timing),
      ),
    )
    sqlite.close()
    let on_postgres = @driver.with_isolated_pg_db(suite + "_" + i.to_string(), async fn(
      pg,
    ) {
      let driver : &@driver.DatabaseDriver = pg
      tnk_two_computations(driver, note_table, memo_table, timing)
    })
    out.push(("PostgreSQL", timing, on_postgres))
  }
  out
}

///|
/// What `tnk_two_computations_all` gives when both definitions are refused
/// because their task table is the other computation's.
fn tnk_two_computations_refused() -> Array[
  (String, String, (Array[String], Array[String])),
] {
  let other = "refused: another computation's task table"
  let out = []
  for timing in ["registered before attach", "registered after setup"] {
    for database in ["SQLite", "PostgreSQL"] {
      let result = if timing == "registered before attach" {
        (["attach A: " + other, "attach B: " + other], ["no table"])
      } else {
        (
          [
            "A invalidates the tasks of Hst.note: " + other,
            "B lists the tasks of Hst.memo: " + other,
            "h1 is deleted: " + other,
          ],
          ["pending", "pending"],
        )
      }
      out.push((database, timing, result))
    }
  }
  out
}

///|
async test "async task table name key: two asynchronous computations declared with one task table are refused before any statement, on SQLite and PostgreSQL, and no task is removed" {
  assert_eq(
    tnk_two_computations_all("tnk_two_same", "Shared", "Shared"),
    tnk_two_computations_refused(),
  )
}

///|
/// `Shared` and `shared` are one table on SQLite; two names longer than 63
/// bytes with the same first 63 bytes are one table on PostgreSQL. Both pairs
/// are refused on both databases.
async test "async task table name key: two asynchronous computations whose task table names may be one table are refused before any statement, on SQLite and PostgreSQL" {
  let prefix = "T" + "a".repeat(62)
  let by_case = tnk_two_computations_all("tnk_two_case", "Shared", "shared")
  let by_length = tnk_two_computations_all(
    "tnk_two_length",
    prefix + "_one",
    prefix + "_two",
  )
  assert_eq(
    (by_case, by_length),
    (tnk_two_computations_refused(), tnk_two_computations_refused()),
  )
}

///|
/// Control: two asynchronous computations with task tables of their own.
/// `setup` creates both tables; engine A's invalidation removes the tasks in
/// its table.
async test "async task table name key control: two asynchronous computations with different task tables are used, on SQLite and PostgreSQL" {
  let expected = []
  for timing in ["registered before attach", "registered after setup"] {
    for database in ["SQLite", "PostgreSQL"] {
      let result = if timing == "registered before attach" {
        (["attach A: accepted", "attach B: accepted", "setup: accepted"], [])
      } else {
        (["A invalidates the tasks of Hst.note: accepted"], [])
      }
      expected.push((database, timing, result))
    }
  }
  assert_eq(
    tnk_two_computations_all("tnk_two_control", "NoteTasks", "MemoTasks"),
    expected,
  )
}
