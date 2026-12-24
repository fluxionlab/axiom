// An asynchronous definition can enter the engine after the engine was
// attached, and the controller may never call `on_setup` after that: `setup`
// already ran, or this `setup` skips initialization (`SetupMode::Attach`, or a
// `SetupAcceptanceHook` answering `SkipInit` or `Handled`). The engine's
// lifecycle hooks (`on_mutations_propagated`, `on_sync_output_produced`,
// `on_async_scheduled`) and its driver-only methods (`list_tasks`,
// `find_task`, `complete_task_as_worker`) then still execute statements on the
// definition's task table. A task table name that is also the table of an
// entity must be refused on every one of these paths, on SQLite and
// PostgreSQL, and the entity's rows must stay as they were.
//
// The engine reaches a controller's lifecycle hooks only through `attach`,
// which binds the hooks to that controller's tables; registering the engine
// itself with `Controller::register_async_hook` does not compile. An engine
// attached to several controllers checks each hook statement against the
// tables of the controller whose database it lands in.
//
// Fact entity `Tk` has the columns of a task table. `Hst` is a host entity;
// `hst_count` is a synchronous `Count` over `Hst`.
//
// A definition is also refused on every one of these paths when the schema of
// the database does not declare it: no asynchronous computation binding on its
// target, or a binding whose `async_config` is not the definition's `config`.
// The late definitions of this file target `Hst.name`, a plain column the
// operations write, or carry the id of another computation; where the schema
// declares no equal binding for them and their task table is no other table,
// the statement is refused for that reason (`ltr_outcome` tells the two
// refusals apart by the error's text) and neither `Tk` nor the task table
// changes. The same paths with a late definition the schema declares are in
// `async_task_table_declared_late_registration_test.mbt`.

///|
fn ltr_schema(
  with_async_summary : Bool,
  late_task_table? : String,
) -> @core.Schema raise @core.SchemaError {
  let hst_props = [@core.Property::string("name")]
  if with_async_summary {
    hst_props.push(
      @core.Property::string(
        "summary",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::Custom({
            name: "summary_async",
            data_deps: [],
            event_deps: [],
            attribute_query: [],
            use_last_value: false,
            config: None,
            async_config: Some(
              @core.AsyncConfig::new(
                orphan_policy=@core.OrphanTaskPolicy::DeleteOnHostDelete,
              ),
            ),
          }),
        ),
      ),
    )
  }
  let computation_bindings = [
    @core.ComputationBinding::new(
      id=Some("hst_count"),
      target=@core.BindingTarget::Global("hst_count"),
      spec=@core.ComputationSpec::Count(@core.CountSpec::new(record_name="Hst")),
    ),
  ]
  if late_task_table is Some(task_table) {
    computation_bindings.push(ltr_late_binding(task_table))
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "async_task_table_late_registration",
      entities=[
        @core.Entity::new("Tk", properties=[
          @core.Property::string("status"),
          @core.Property::string("label"),
          @core.Property::string("host_record_id", nullable=true),
          @core.Property::string("args", nullable=true),
          @core.Property::string("result", nullable=true),
          @core.Property::string("freshness_key", nullable=true),
        ]),
        @core.Entity::new("Hst", properties=hst_props),
      ],
      dictionaries=[
        @core.RealDictionary::new("hst_count", @core.ScalarType::Int),
      ],
      computation_bindings~,
    ),
  ])
}

///|
/// The asynchronous computation binding on `Hst.name` that declares the late
/// definition `late` (`ltr_late_def`) with task table `task_table`: its
/// `async_config` is the configuration `ltr_def` gives the definition.
fn ltr_late_binding(task_table : String) -> @core.ComputationBinding {
  @core.ComputationBinding::new(
    id=Some("late"),
    target=@core.BindingTarget::Property(record="Hst", property="name"),
    spec=@core.ComputationSpec::Custom({
      name: "late_async",
      data_deps: [],
      event_deps: [],
      attribute_query: [],
      use_last_value: false,
      config: None,
      async_config: Some(
        @core.AsyncConfig::new(
          task_record_name=task_table,
          orphan_policy=@core.OrphanTaskPolicy::DeleteOnHostDelete,
        ),
      ),
    }),
  )
}

///|
/// The id of the asynchronous `summary` computation the schema declares when
/// `ltr_schema(true)`.
let ltr_summary_id : String = "prop:Hst.summary"

///|
fn ltr_def(
  id : String,
  target : @runtime.ComputationTarget,
  task_table : String,
) -> @async_computations.AsyncComputationDef {
  @async_computations.AsyncComputationDef::new(
    id,
    target,
    data_dep_sources=["Hst", "Hst.name"],
    watched_properties=Map([("Hst", ["name"])]),
    config=@core.AsyncConfig::new(
      task_record_name=task_table,
      orphan_policy=@core.OrphanTaskPolicy::DeleteOnHostDelete,
    ),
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
  )
}

///|
/// The definition that arrives late. Its id is `late` unless the path needs it
/// to equal a controller computation's id.
fn ltr_late_def(
  path : String,
  task_table : String,
) -> @async_computations.AsyncComputationDef {
  match path {
    "sync output, id of a synchronous computation" =>
      ltr_def(
        "hst_count",
        @runtime.ComputationTarget::Global("hst_count"),
        task_table,
      )
    "async scheduled, id of an asynchronous computation" =>
      ltr_def(
        ltr_summary_id,
        @runtime.ComputationTarget::Property(entity="Hst", property="summary"),
        task_table,
      )
    _ =>
      ltr_def(
        "late",
        @runtime.ComputationTarget::Property(entity="Hst", property="name"),
        task_table,
      )
  }
}

///|
priv struct LtrSetupAction {
  action : @runtime.SetupAction
}

///|
impl @runtime.SetupAcceptanceHook for LtrSetupAction with fn before_setup(
  self,
  _schema,
  _storage,
  _driver,
  _mode,
) {
  self.action
}

///|
impl @runtime.SetupAcceptanceHook for LtrSetupAction with fn after_setup(
  _self,
  _schema,
  _storage,
  _driver,
  _mode,
) {
  ()
}

///|
/// Creates the non-colliding task table `TkTasks` with the columns the engine's
/// statements use, as the engine would.
async fn ltr_create_own_task_table(
  driver : &@driver.DatabaseDriver,
  name~ : String = "TkTasks",
) -> Unit raise Error {
  let id_col = match driver.dialect() {
    @driver.Dialect::Sqlite => "\"id\" INTEGER PRIMARY KEY AUTOINCREMENT"
    @driver.Dialect::Postgres => "\"id\" BIGSERIAL PRIMARY KEY"
  }
  let _ = driver.execute(
    "CREATE TABLE IF NOT EXISTS " +
    driver.dialect().quote_identifier(name) +
    " (" +
    id_col +
    ", \"status\" TEXT NOT NULL, \"args\" TEXT NOT NULL, \"result\" TEXT, \"freshness_key\" TEXT NOT NULL, \"host_record_id\" TEXT, \"global_key\" TEXT)",
    [],
  )
}

///|
async fn ltr_own_rows(
  driver : &@driver.DatabaseDriver,
) -> Array[String] raise Error {
  driver
  .query("SELECT \"status\" FROM \"TkTasks\" ORDER BY \"id\"", [])
  .map(fn(r) { r.get("status").bind(@driver.SqlValue::as_text).unwrap_or("?") })
}

///|
async fn ltr_tk_rows(
  ctrl : @runtime.Controller,
) -> Array[(String, String)] raise Error {
  let rows = ctrl
    .find_records("Tk")
    .map(fn(r) {
      (
        r.get("label").bind(@driver.SqlValue::as_text).unwrap_or("?"),
        r.get("status").bind(@driver.SqlValue::as_text).unwrap_or("?"),
      )
    })
  rows.sort()
  rows
}

///|
/// "refused" when `f` raised an error naming the task table `task_table`,
/// "accepted" when it returned. When `f` raised an error that does not name the
/// task table: "not declared" when the error says the schema declares no
/// asynchronous computation binding on the definition's target, "declared
/// differently" when it says the binding's `async_config` differs from the
/// definition's configuration, "other error" otherwise.
async fn ltr_outcome(
  task_table : String,
  f : async () -> Unit raise Error,
) -> String {
  try {
    f()
    "accepted"
  } catch {
    err => {
      let text = @debug.to_string(err)
      if text.contains("async task table '" + task_table + "'") {
        "refused"
      } else if text.contains(
          "the schema declares no asynchronous computation binding on its target",
        ) {
        "not declared"
      } else if text.contains(
          "its configuration differs from the async_config of the asynchronous computation binding the schema declares on its target",
        ) {
        "declared differently"
      } else {
        "other error"
      }
    }
  }
}

///|
/// Runs one path on `driver`. The engine gets the late definition (task table
/// `task_table`) at the point `path` names; three `Tk` rows (`t1` pending,
/// `t2` done, `t3` success, all on host `h1`) exist, and, when `task_table` is
/// `TkTasks`, that table exists with one pending task on `h1`. Then the
/// controller write that reaches the engine's hook runs: deleting `h1`, or
/// creating a second `Hst` row. Returns the outcome of that write, the `Tk`
/// rows and the statuses of the `TkTasks` rows afterwards.
async fn ltr_run(
  driver : &@driver.DatabaseDriver,
  path : String,
  task_table : String,
) -> (String, Array[(String, String)], Array[String]) raise Error {
  let schema = ltr_schema(
    path == "async scheduled, id of an asynchronous computation",
  )
  let registry = @computations.builtin_computation_registry()
  let skips_init = path.has_prefix("registered between attach and")
  if skips_init {
    @runtime.Controller::new(schema, driver, registry~).setup()
  }
  let ctrl = @runtime.Controller::new(schema, driver, registry~)
  let engine = @async_computations.AsyncComputationEngine::new()
  let late = ltr_late_def(path, task_table)
  match path {
    "registered after setup, engine first attached to a controller of another schema" => {
      // The other controller's schema has `Hst` and no `Tk`, on its own
      // database; this engine is attached there first, then here after setup.
      let other : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
      let other_schema = @core.Schema::compile([
        @core.SchemaModule::new("ltr_other_schema", entities=[
          @core.Entity::new("Hst", properties=[@core.Property::string("name")]),
        ]),
      ])
      let other_ctrl = @runtime.Controller::new(other_schema, other)
      engine.attach(other_ctrl)
      other_ctrl.setup()
      ctrl.setup()
      engine.attach(ctrl)
      other.close()
    }
    "registered between attach and setup_with_mode(Attach)" => {
      engine.attach(ctrl)
      engine.register(late)
      ctrl.setup_with_mode(@runtime.SetupMode::Attach)
    }
    "registered between attach and a setup a hook answers SkipInit" => {
      ctrl.register_setup_hook(LtrSetupAction::{ action: SkipInit, })
      engine.attach(ctrl)
      engine.register(late)
      ctrl.setup()
    }
    "registered between attach and a setup a hook answers Handled" => {
      ctrl.register_setup_hook(LtrSetupAction::{ action: Handled, })
      engine.attach(ctrl)
      engine.register(late)
      ctrl.setup()
    }
    "async scheduled, id of an asynchronous computation" => {
      // The declared computation's own engine, attached as an application
      // would; the late definition goes to a second engine.
      let own = @async_computations.AsyncComputationEngine::new()
      own.register(
        ltr_def(
          ltr_summary_id,
          @runtime.ComputationTarget::Property(entity="Hst", property="summary"),
          "",
        ),
      )
      own.attach(ctrl)
      engine.attach(ctrl)
      ctrl.setup()
    }
    _ => {
      engine.attach(ctrl)
      ctrl.setup()
    }
  }
  if task_table == "TkTasks" {
    ltr_create_own_task_table(driver)
  }
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  let host = writer.create_fact(
    "Hst",
    Map([("name", @driver.SqlValue::Text("h1"))]),
  )
  let host_id = host.get("id").bind(@driver.SqlValue::as_text).unwrap_or("?")
  for p in [("t1", "pending"), ("t2", "done"), ("t3", "success")] {
    let _ = writer.create_fact(
      "Tk",
      Map([
        ("label", @driver.SqlValue::Text(p.0)),
        ("status", @driver.SqlValue::Text(p.1)),
        ("host_record_id", @driver.SqlValue::Text(host_id)),
      ]),
    )
  }
  if task_table == "TkTasks" {
    let d = driver.dialect()
    let _ = driver.execute(
      "INSERT INTO \"TkTasks\" (\"status\", \"args\", \"freshness_key\", \"host_record_id\") VALUES ('pending', '{}', 'f', " +
      d.placeholder(1) +
      ")",
      [@driver.SqlValue::Text(host_id)],
    )
  }
  if !skips_init {
    engine.register(late)
  }
  let outcome = ltr_outcome(task_table, async fn() raise Error {
    match path {
      "sync output, id of a synchronous computation"
      | "async scheduled, id of an asynchronous computation" => {
        let _ = writer.create_fact(
          "Hst",
          Map([("name", @driver.SqlValue::Text("h2"))]),
        )
      }
      _ => {
        let _ = writer.delete_fact(
          "Hst",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(host_id)),
        )
      }
    }
  })
  let tk = ltr_tk_rows(ctrl)
  let own = if task_table == "TkTasks" { ltr_own_rows(driver) } else { [] }
  (outcome, tk, own)
}

///|
let ltr_paths : Array[String] = [
  "registered after setup", "registered after setup, engine first attached to a controller of another schema",
  "registered between attach and setup_with_mode(Attach)", "registered between attach and a setup a hook answers SkipInit",
  "registered between attach and a setup a hook answers Handled", "sync output, id of a synchronous computation",
  "async scheduled, id of an asynchronous computation",
]

///|
let ltr_tk_untouched : Array[(String, String)] = [
  ("t1", "pending"),
  ("t2", "done"),
  ("t3", "success"),
]

///|
async fn ltr_run_all_on_sqlite(
  task_table : String,
) -> Array[(String, (String, Array[(String, String)], Array[String]))] raise Error {
  let out = []
  for path in ltr_paths {
    let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    out.push((path, ltr_run(driver, path, task_table)))
    driver.close()
  }
  out
}

///|
async fn ltr_run_all_on_postgres(
  task_table : String,
) -> Array[(String, (String, Array[(String, String)], Array[String]))] raise Error {
  let out = []
  for i, path in ltr_paths {
    let r = @driver.with_isolated_pg_db(
      "ltr_" + task_table + "_" + i.to_string(),
      async fn(pg) {
        let driver : &@driver.DatabaseDriver = pg
        ltr_run(driver, path, task_table)
      },
    )
    out.push((path, r))
  }
  out
}

///|
async test "async task table late registration: a definition reaching its task table without on_setup is refused on SQLite when the table is an entity's, and the entity's rows stay" {
  assert_eq(
    ltr_run_all_on_sqlite("Tk"),
    ltr_paths.map(fn(p) { (p, ("refused", ltr_tk_untouched, [])) }),
  )
}

///|
async test "async task table late registration: a definition reaching its task table without on_setup is refused on PostgreSQL when the table is an entity's, and the entity's rows stay" {
  assert_eq(
    ltr_run_all_on_postgres("Tk"),
    ltr_paths.map(fn(p) { (p, ("refused", ltr_tk_untouched, [])) }),
  )
}

///|
/// The same paths with the task table `TkTasks`, which is no other table. The
/// schema does not declare these late definitions: `Hst.name` and `hst_count`
/// have no asynchronous computation binding, and the binding on `Hst.summary`
/// names another task table. The statement is refused for that reason on every
/// path, and neither `Tk` nor `TkTasks` (one pending task on `h1`) changes.
async test "async task table late registration: a late definition the schema does not declare is refused on SQLite and PostgreSQL though its task table is no other table, and no row changes" {
  let expected = ltr_paths.map(fn(p) {
    let r = match p {
      "async scheduled, id of an asynchronous computation" =>
        ("declared differently", ltr_tk_untouched, ["pending"])
      _ => ("not declared", ltr_tk_untouched, ["pending"])
    }
    (p, r)
  })
  let on_sqlite = ltr_run_all_on_sqlite("TkTasks")
  let on_postgres = ltr_run_all_on_postgres("TkTasks")
  assert_eq((on_sqlite, on_postgres), (expected, expected))
}

///|
/// The driver-only methods after a late registration: the engine is attached
/// and set up, then gets the late definition, then is asked to list, find and
/// complete task 1 of it on `driver`. The schema declares the late definition
/// (`ltr_late_binding`); no `Hst` row is written here.
async fn ltr_driver_only(
  driver : &@driver.DatabaseDriver,
  task_table : String,
) -> (String, String, String, Array[(String, String)], Array[String]) raise Error {
  let schema = ltr_schema(false, late_task_table=task_table)
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    // A computation without handlers and without a definition is refused by `setup`.
    registry=pin_registry("late_async", Ref("skip")),
  )
  let engine = @async_computations.AsyncComputationEngine::new()
  engine.attach(ctrl)
  ctrl.setup()
  if task_table == "TkTasks" {
    ltr_create_own_task_table(driver)
    let _ = driver.execute(
      "INSERT INTO \"TkTasks\" (\"status\", \"args\", \"freshness_key\") VALUES ('pending', '{}', 'f')",
      [],
    )
  }
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  for p in [("t1", "pending"), ("t2", "done"), ("t3", "success")] {
    let _ = writer.create_fact(
      "Tk",
      Map([
        ("label", @driver.SqlValue::Text(p.0)),
        ("status", @driver.SqlValue::Text(p.1)),
        ("args", @driver.SqlValue::Text("{}")),
        ("freshness_key", @driver.SqlValue::Text("f")),
      ]),
    )
  }
  engine.register(ltr_late_def("registered after setup", task_table))
  let first_id = match
    driver.query(
      "SELECT \"id\" FROM " +
      driver.dialect().quote_identifier(task_table) +
      " ORDER BY \"id\"",
      [],
    ) {
    [row, ..] =>
      match row.get("id") {
        Some(@driver.SqlValue::Int(i)) => i
        _ => 1L
      }
    _ => 1L
  }
  let listed = ltr_outcome(task_table, async fn() raise Error {
    let _ = engine.list_tasks(driver, "late")
  })
  let found = ltr_outcome(task_table, async fn() raise Error {
    let _ = engine.find_task(driver, "late", first_id)
  })
  let completed = ltr_outcome(task_table, async fn() raise Error {
    let _ = engine.complete_task_as_worker(
      driver,
      "late",
      first_id,
      Json::string("r"),
    )
  })
  let tk = ltr_tk_rows(ctrl)
  let own = if task_table == "TkTasks" { ltr_own_rows(driver) } else { [] }
  (listed, found, completed, tk, own)
}

///|
async test "async task table late registration: list_tasks, find_task and complete_task_as_worker refuse a late definition whose task table is an entity's, on SQLite and PostgreSQL" {
  let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let on_sqlite = ltr_driver_only(sqlite, "Tk")
  sqlite.close()
  let on_postgres = @driver.with_isolated_pg_db("ltr_driver_only", async fn(
    pg,
  ) {
    let driver : &@driver.DatabaseDriver = pg
    ltr_driver_only(driver, "Tk")
  })
  let expected = ("refused", "refused", "refused", ltr_tk_untouched, [])
  assert_eq((on_sqlite, on_postgres), (expected, expected))
}

///|
async test "async task table late registration control: the driver-only methods use a late definition's task table that is no other table" {
  let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let on_sqlite = ltr_driver_only(sqlite, "TkTasks")
  sqlite.close()
  let on_postgres = @driver.with_isolated_pg_db("ltr_driver_only_control", async fn(
    pg,
  ) {
    let driver : &@driver.DatabaseDriver = pg
    ltr_driver_only(driver, "TkTasks")
  })
  let expected = (
    "accepted",
    "accepted",
    "accepted",
    ltr_tk_untouched,
    ["success"],
  )
  assert_eq((on_sqlite, on_postgres), (expected, expected))
}

///|
/// The methods that take a controller check against that controller's tables,
/// whatever the engine was attached to. On database A (whose schema has no
/// `Tk` entity and declares the late definition, `ltr_late_binding`) the engine
/// is attached and set up, then gets the late definition with task table `Tk`,
/// which exists there as a task table. Then it
/// is asked to act for a controller on database B, whose schema has the entity
/// `Tk` and to which it was never attached: `operation` names the method.
/// Returns the outcome of listing on A, of the operation for B, of listing on A
/// again, and B's `Tk` rows.
async fn ltr_second_schema(
  operation : String,
) -> (String, String, String, Array[(String, String)]) raise Error {
  let a : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let b : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let schema_a = @core.Schema::compile([
    @core.SchemaModule::new(
      "ltr_second_schema_a",
      entities=[
        @core.Entity::new("Hst", properties=[@core.Property::string("name")]),
      ],
      computation_bindings=[ltr_late_binding("Tk")],
    ),
  ])
  let ctrl_a = @runtime.Controller::new(
    schema_a,
    a,
    // A computation without handlers and without a definition is refused by `setup`.
    registry=pin_registry("late_async", Ref("skip")),
  )
  let engine = @async_computations.AsyncComputationEngine::new()
  engine.attach(ctrl_a)
  ctrl_a.setup()
  ltr_create_own_task_table(a, name="Tk")
  engine.register(ltr_late_def("registered after setup", "Tk"))
  let schema_b = ltr_schema(false)
  let ctrl_b = @runtime.Controller::new(
    schema_b,
    b,
    registry=@computations.builtin_computation_registry(),
  )
  ctrl_b.setup()
  let writer = ctrl_b.test_writer(@test_support.TestCap::mint())
  for p in [("t1", "pending"), ("t2", "done"), ("t3", "success")] {
    let _ = writer.create_fact(
      "Tk",
      Map([
        ("label", @driver.SqlValue::Text(p.0)),
        ("status", @driver.SqlValue::Text(p.1)),
      ]),
    )
  }
  let listed_on_a = ltr_outcome("Tk", async fn() raise Error {
    let _ = engine.list_tasks(a, "late")
  })
  let acted_for_b = ltr_outcome("Tk", async fn() raise Error {
    match operation {
      "invalidate_unapplied_tasks" => {
        let _ = engine.invalidate_unapplied_tasks(
          ctrl_b,
          "late",
          @async_computations.AsyncInvalidationScope::All,
        )
      }
      "handle_async_return" => {
        let _ = engine.handle_async_return(ctrl_b, "late", 1L)
      }
      _ => {
        let _ = engine.cleanup_async_tasks(ctrl_b, statuses=[
          @async_computations.AsyncTaskStatus::Applied,
          @async_computations.AsyncTaskStatus::Skipped,
        ])
      }
    }
  })
  let listed_on_a_again = ltr_outcome("Tk", async fn() raise Error {
    let _ = engine.list_tasks(a, "late")
  })
  let tk = ltr_tk_rows(ctrl_b)
  a.close()
  b.close()
  (listed_on_a, acted_for_b, listed_on_a_again, tk)
}

///|
async test "async task table late registration: a definition admitted for one schema is checked again when the engine acts for another" {
  let operations = [
    "invalidate_unapplied_tasks", "handle_async_return", "cleanup_async_tasks",
  ]
  let outcomes = []
  for op in operations {
    outcomes.push((op, ltr_second_schema(op)))
  }
  // Acting for B does not change what the engine was attached to: on A the
  // name is still a task table and listing stays accepted.
  assert_eq(
    outcomes,
    operations.map(fn(op) {
      (op, ("accepted", "refused", "accepted", ltr_tk_untouched))
    }),
  )
}

///|
/// One engine attached to two controllers: on database A (schema without a
/// `Tk` entity) `Tk` is the late definition's task table, on database B it is
/// an entity's table. Both controllers are set up, then the engine gets the
/// late definition, and a host is deleted in A and in B. Each lifecycle hook
/// checks against the declarations of its own controller's schema: A's schema
/// does not declare the late definition (`Hst.name` is a plain column the test
/// writes), so in A the delete is refused for that reason and the pending task
/// stays; in B the delete is refused because `Tk` is an entity's table. Returns
/// both outcomes, the statuses left in A's task table `Tk`, and B's `Tk` rows.
async fn ltr_two_controllers() -> (
  String,
  String,
  Array[String],
  Array[(String, String)],
) raise Error {
  let a : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let b : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let schema_a = @core.Schema::compile([
    @core.SchemaModule::new("ltr_two_controllers_a", entities=[
      @core.Entity::new("Hst", properties=[@core.Property::string("name")]),
    ]),
  ])
  let ctrl_a = @runtime.Controller::new(schema_a, a)
  let schema_b = ltr_schema(false)
  let ctrl_b = @runtime.Controller::new(
    schema_b,
    b,
    registry=@computations.builtin_computation_registry(),
  )
  let engine = @async_computations.AsyncComputationEngine::new()
  engine.attach(ctrl_a)
  engine.attach(ctrl_b)
  ctrl_a.setup()
  ctrl_b.setup()
  ltr_create_own_task_table(a, name="Tk")
  let writer_a = ctrl_a.test_writer(@test_support.TestCap::mint())
  let host_a = writer_a.create_fact(
    "Hst",
    Map([("name", @driver.SqlValue::Text("a1"))]),
  )
  let host_a_id = host_a
    .get("id")
    .bind(@driver.SqlValue::as_text)
    .unwrap_or("?")
  let _ = a.execute(
    "INSERT INTO \"Tk\" (\"status\", \"args\", \"freshness_key\", \"host_record_id\") VALUES ('pending', '{}', 'f', " +
    a.dialect().placeholder(1) +
    ")",
    [@driver.SqlValue::Text(host_a_id)],
  )
  let writer_b = ctrl_b.test_writer(@test_support.TestCap::mint())
  let host_b = writer_b.create_fact(
    "Hst",
    Map([("name", @driver.SqlValue::Text("b1"))]),
  )
  let host_b_id = host_b
    .get("id")
    .bind(@driver.SqlValue::as_text)
    .unwrap_or("?")
  for p in [("t1", "pending"), ("t2", "done"), ("t3", "success")] {
    let _ = writer_b.create_fact(
      "Tk",
      Map([
        ("label", @driver.SqlValue::Text(p.0)),
        ("status", @driver.SqlValue::Text(p.1)),
        ("host_record_id", @driver.SqlValue::Text(host_b_id)),
      ]),
    )
  }
  engine.register(ltr_late_def("registered after setup", "Tk"))
  let in_a = ltr_outcome("Tk", async fn() raise Error {
    let _ = writer_a.delete_fact(
      "Hst",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(host_a_id)),
    )
  })
  let in_b = ltr_outcome("Tk", async fn() raise Error {
    let _ = writer_b.delete_fact(
      "Hst",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(host_b_id)),
    )
  })
  let left_in_a = a
    .query("SELECT \"status\" FROM \"Tk\" ORDER BY \"id\"", [])
    .map(fn(r) {
      r.get("status").bind(@driver.SqlValue::as_text).unwrap_or("?")
    })
  let tk_b = ltr_tk_rows(ctrl_b)
  a.close()
  b.close()
  (in_a, in_b, left_in_a, tk_b)
}

///|
async test "async task table late registration: an engine attached to two controllers checks each hook against its own controller's tables" {
  assert_eq(
    ltr_two_controllers(),
    ("not declared", "refused", ["pending"], ltr_tk_untouched),
  )
}

///|
/// The driver-only methods take no schema: they check against the tables of
/// every controller the engine was attached to. An engine never attached knows
/// no other table of the driver's database and refuses them whatever the task
/// table's name; here `TkTasks`, which is no other table, holds one task.
async fn ltr_never_attached(
  driver : &@driver.DatabaseDriver,
) -> (String, String, String, Array[String]) raise Error {
  ltr_create_own_task_table(driver)
  let _ = driver.execute(
    "INSERT INTO \"TkTasks\" (\"status\", \"args\", \"freshness_key\") VALUES ('pending', '{}', 'f')",
    [],
  )
  let engine = @async_computations.AsyncComputationEngine::new()
  engine.register(ltr_late_def("registered after setup", "TkTasks"))
  let listed = ltr_outcome("TkTasks", async fn() raise Error {
    let _ = engine.list_tasks(driver, "late")
  })
  let found = ltr_outcome("TkTasks", async fn() raise Error {
    let _ = engine.find_task(driver, "late", 1L)
  })
  let completed = ltr_outcome("TkTasks", async fn() raise Error {
    let _ = engine.complete_task_as_worker(
      driver,
      "late",
      1L,
      Json::string("r"),
    )
  })
  (listed, found, completed, ltr_own_rows(driver))
}

///|
async test "async task table late registration: an engine never attached to a controller refuses the driver-only methods on SQLite and PostgreSQL" {
  let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let on_sqlite = ltr_never_attached(sqlite)
  sqlite.close()
  let on_postgres = @driver.with_isolated_pg_db("ltr_never_attached", async fn(
    pg,
  ) {
    let driver : &@driver.DatabaseDriver = pg
    ltr_never_attached(driver)
  })
  let expected = ("refused", "refused", "refused", ["pending"])
  assert_eq((on_sqlite, on_postgres), (expected, expected))
}
