// Before the asynchronous engine executes any statement on a definition's
// task table, the schema of the database must declare the definition: an
// asynchronous computation binding on the definition's target whose
// `async_config` equals the definition's `config`. The task table and what the
// engine does with its rows come from that configuration, so a definition the
// schema does not declare, or declares differently, would have the engine act
// where the schema does not say. These tests reach each path on which the
// engine executes a statement on a task table (`on_setup`, the three lifecycle
// hooks, the three methods that take a controller, the three driver-only
// methods) with a definition
// - the schema declares with an equal configuration (control: accepted, and
//   the statement's effect on the task table is observed),
// - whose target has no asynchronous computation binding,
// - whose binding names another task table,
// - whose binding differs in one other field of `AsyncConfig`,
// on SQLite and PostgreSQL, and check that a refused statement left the task
// table as it was.
//
// `Hst.note` is the declared asynchronous computation (`note_async`); its
// controller handle (id `Hst.note`) is the built-in Custom handle, whose
// output the test chooses (`skip`, a synchronous value, or a scheduled task).
// The definition under test has the id `Hst.note`, so the controller's hooks
// reach it, and the task table `TkTasks`.

///|
/// The configuration of the definition under test.
fn pin_def_config() -> @core.AsyncConfig {
  @core.AsyncConfig::new(
    task_record_name="TkTasks",
    orphan_policy=@core.OrphanTaskPolicy::DeleteOnHostDelete,
  )
}

///|
/// The `async_config` the schema declares on `Hst.note` in `case`.
fn pin_binding_config(case : String) -> @core.AsyncConfig {
  let delete = @core.OrphanTaskPolicy::DeleteOnHostDelete
  match case {
    "no binding on the target" | "task_record_name differs" =>
      @core.AsyncConfig::new(task_record_name="TkOther", orphan_policy=delete)
    "freshness_strategy differs" =>
      @core.AsyncConfig::new(
        task_record_name="TkTasks",
        orphan_policy=delete,
        freshness_strategy=@core.AsyncFreshnessStrategy::ByComputationGlobal,
      )
    "max_retries differs" =>
      @core.AsyncConfig::new(
        task_record_name="TkTasks",
        orphan_policy=delete,
        max_retries=3,
      )
    "timeout_ms differs" =>
      @core.AsyncConfig::new(
        task_record_name="TkTasks",
        orphan_policy=delete,
        timeout_ms=Some(1000L),
      )
    "orphan_policy differs" =>
      @core.AsyncConfig::new(task_record_name="TkTasks")
    "retention_ms differs" =>
      @core.AsyncConfig::new(
        task_record_name="TkTasks",
        orphan_policy=delete,
        retention_ms=Some(1000L),
      )
    _ => pin_def_config()
  }
}

///|
/// Entity `Hst` with the plain column `name` and the asynchronous Custom
/// computation `note` (`note_async`), declared with `pin_binding_config(case)`.
fn pin_schema(case : String) -> @core.Schema raise @core.SchemaError {
  @core.Schema::compile([
    @core.SchemaModule::new("async_task_table_pin", entities=[
      @core.Entity::new("Hst", properties=[
        @core.Property::string("name"),
        @core.Property::string(
          "note",
          nullable=true,
          computation=Some(
            @core.ComputationSpec::Custom(
              @core.CustomComputationSpec::new(
                name="note_async",
                async_config=Some(pin_binding_config(case)),
              ),
            ),
          ),
        ),
      ]),
    ]),
  ])
}

///|
/// The definition under test: id `Hst.note`, task table `TkTasks`. Its target
/// is `Hst.note`, except in the case "no binding on the target", where it is
/// the plain column `Hst.name`.
fn pin_def(case : String) -> @async_computations.AsyncComputationDef {
  let property = if case == "no binding on the target" {
    "name"
  } else {
    "note"
  }
  @async_computations.AsyncComputationDef::new(
    "Hst.note",
    @runtime.ComputationTarget::Property(entity="Hst", property~),
    config=pin_def_config(),
    skip_setup_init=Some(true),
    compute=fn(_ctx, _id) { @async_computations.AsyncComputeOutcome::Skip },
    async_return=fn(_rc, _args, _result) {
      @async_computations.AsyncReturnApplyResult::NoOp
    },
  )
}

///|
/// The built-in registry with handlers for the Custom computation
/// `name`: what it computes for a new host follows `mode` ("sync": a value,
/// "async": a scheduled task, otherwise nothing).
fn pin_registry(
  name : String,
  mode : Ref[String],
) -> @runtime.ComputationRegistry {
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_custom_handlers(
    name,
    @computations.CustomComputationHandlers::new(
      compute_full=Some(fn(_ctx, _host_id, _deps) {
        match mode.val {
          "sync" =>
            @runtime.ComputationOutput::Value(@driver.SqlValue::Text("v"))
          "async" =>
            @runtime.ComputationOutput::AsyncScheduled(Json::object(Map([])))
          _ => @runtime.ComputationOutput::Skip
        }
      }),
    ),
  )
  @computations.builtin_computation_registry(callbacks=Some(callbacks))
}

///|
/// What `f` did, by the text of the error it raised:
/// - "accepted" when it returned;
/// - "not declared" when the error says the schema declares no asynchronous
///   computation binding on the definition's target;
/// - "declared differently (<fields>)" when it says the binding's
///   `async_config` differs from the definition's configuration, with the
///   fields it names;
/// - "collision" when it names an asynchronous task table as another table;
/// - the error's text otherwise.
async fn pin_outcome(f : async () -> Unit raise Error) -> String {
  try {
    f()
    "accepted"
  } catch {
    err => {
      let text = @debug.to_string(err)
      if text.contains(
          "the schema declares no asynchronous computation binding on its target",
        ) {
        "not declared"
      } else if text.contains(
          "its configuration differs from the async_config of the asynchronous computation binding the schema declares on its target",
        ) {
        let fields = [
          "task_record_name", "freshness_strategy", "max_retries", "timeout_ms",
          "orphan_policy", "retention_ms",
        ].filter(fn(field) { text.contains("(" + field + ")") })
        "declared differently (" + fields.join(", ") + ")"
      } else if text.contains("async task table '") {
        "collision"
      } else {
        text
      }
    }
  }
}

///|
/// The statuses of the rows of the physical table `table`, by id; `["no
/// table"]` when the table does not exist.
async fn pin_task_rows(
  driver : &@driver.DatabaseDriver,
  table~ : String = "TkTasks",
) -> Array[String] {
  driver
  .query(
    "SELECT \"status\" FROM " +
    driver.dialect().quote_identifier(table) +
    " ORDER BY \"id\"",
    [],
  )
  .map(fn(r) { r.get("status").bind(@driver.SqlValue::as_text).unwrap_or("?") }) catch {
    _ => ["no table"]
  }
}

///|
/// Inserts one task with `status` on host `host_id` into the physical table
/// `table`.
async fn pin_insert_task(
  driver : &@driver.DatabaseDriver,
  status : String,
  host_id : String,
  table~ : String = "TkTasks",
) -> Unit raise Error {
  let d = driver.dialect()
  let _ = driver.execute(
    "INSERT INTO " +
    d.quote_identifier(table) +
    " (\"status\", \"args\", \"result\", \"freshness_key\", \"host_record_id\") VALUES (" +
    d.placeholder(1) +
    ", '{}', '\"r\"', 'f', " +
    d.placeholder(2) +
    ")",
    [@driver.SqlValue::Text(status), @driver.SqlValue::Text(host_id)],
  )
}

///|
/// The paths on which the engine executes a statement on a task table.
let pin_paths : Array[String] = [
  "on_setup", "on_mutations_propagated", "on_sync_output_produced", "on_async_scheduled",
  "invalidate_unapplied_tasks", "handle_async_return", "cleanup_async_tasks", "list_tasks",
  "find_task", "complete_task_as_worker",
]

///|
/// Reaches `path` on `driver` with the definition of `case` and returns what
/// happened (`pin_outcome`) and the rows of `TkTasks` afterwards.
///
/// `on_setup`: the definition is registered before `attach`, and `setup` runs;
/// nothing created `TkTasks` before.
///
/// Every other path: the engine is attached and set up without a definition,
/// `TkTasks` is created as the engine would create it and gets one task, host
/// `h1` exists; then the engine gets the definition and the operation runs.
/// The task is `pending` on `h1`, except: `pending` on the host `h2` that is
/// about to be created (`on_sync_output_produced`), `success` (`handle_async_return`),
/// `applied` (`cleanup_async_tasks`).
async fn pin_run(
  driver : &@driver.DatabaseDriver,
  case : String,
  path : String,
) -> (String, Array[String]) raise Error {
  let mode : Ref[String] = { val: "skip", }
  let schema = pin_schema(case)
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    registry=pin_registry("note_async", mode),
  )
  let engine = @async_computations.AsyncComputationEngine::new()
  if path == "on_setup" {
    engine.register(pin_def(case))
    let outcome = pin_outcome(async fn() raise Error {
      engine.attach(ctrl)
      ctrl.setup()
    })
    return (outcome, pin_task_rows(driver))
  }
  let kept = tasks_kept(ctrl)
  engine.attach(ctrl)
  ctrl.setup()
  ltr_create_own_task_table(driver)
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  let _ = writer.create_fact(
    "Hst",
    Map([
      ("id", @driver.SqlValue::Text("h1")),
      ("name", @driver.SqlValue::Text("first")),
    ]),
  )
  match path {
    "on_sync_output_produced" => pin_insert_task(driver, "pending", "h2")
    "handle_async_return" => pin_insert_task(driver, "success", "h1")
    "cleanup_async_tasks" => pin_insert_task(driver, "applied", "h1")
    _ => pin_insert_task(driver, "pending", "h1")
  }
  kept.ends()
  engine.register(pin_def(case))
  let create_second_host = async fn() -> Unit raise Error {
    let _ = writer.create_fact(
      "Hst",
      Map([
        ("id", @driver.SqlValue::Text("h2")),
        ("name", @driver.SqlValue::Text("second")),
      ]),
    )
  }
  let outcome = pin_outcome(async fn() raise Error {
    match path {
      "on_mutations_propagated" => {
        let _ = writer.delete_fact(
          "Hst",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text("h1")),
        )
      }
      "on_sync_output_produced" => {
        mode.val = "sync"
        create_second_host()
      }
      "on_async_scheduled" => {
        mode.val = "async"
        create_second_host()
      }
      "invalidate_unapplied_tasks" => {
        let _ = engine.invalidate_unapplied_tasks(
          ctrl,
          "Hst.note",
          @async_computations.AsyncInvalidationScope::All,
        )
      }
      "handle_async_return" => {
        let _ = engine.handle_async_return(ctrl, "Hst.note", 1L)
      }
      "cleanup_async_tasks" => {
        let _ = engine.cleanup_async_tasks(ctrl, statuses=[
          @async_computations.AsyncTaskStatus::Applied,
        ])
      }
      "list_tasks" => {
        let _ = engine.list_tasks(driver, "Hst.note")
      }
      "find_task" => {
        let _ = engine.find_task(driver, "Hst.note", 1L)
      }
      _ => {
        let _ = engine.complete_task_as_worker(
          driver,
          "Hst.note",
          1L,
          Json::string("r"),
        )
      }
    }
  })
  (outcome, pin_task_rows(driver))
}

///|
/// The rows of `TkTasks` after `path` when the statement was refused: the task
/// as it was put there (no table on `on_setup`).
fn pin_rows_when_refused(path : String) -> Array[String] {
  match path {
    "on_setup" => ["no table"]
    "handle_async_return" => ["success"]
    "cleanup_async_tasks" => ["applied"]
    _ => ["pending"]
  }
}

///|
/// The rows of `TkTasks` after `path` when the statement ran: `on_setup`
/// created the table; the deleted host's task, the task of the host with a
/// synchronous value, the invalidated task and the cleaned-up task are gone; a
/// task was scheduled for the new host; the returned task is applied; the
/// completed task is `success`.
fn pin_rows_when_accepted(path : String) -> Array[String] {
  match path {
    "on_setup"
    | "on_mutations_propagated"
    | "on_sync_output_produced"
    | "invalidate_unapplied_tasks"
    | "cleanup_async_tasks" => []
    "on_async_scheduled" => ["pending", "pending"]
    "handle_async_return" => ["applied"]
    "complete_task_as_worker" => ["success"]
    _ => ["pending"]
  }
}

///|
async fn pin_run_all_on_sqlite(
  case : String,
) -> Array[(String, (String, Array[String]))] raise Error {
  let out = []
  for path in pin_paths {
    let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    out.push((path, pin_run(driver, case, path)))
    driver.close()
  }
  out
}

///|
async fn pin_run_all_on_postgres(
  case : String,
  suite : String,
) -> Array[(String, (String, Array[String]))] raise Error {
  let out = []
  for i, path in pin_paths {
    let r = @driver.with_isolated_pg_db(suite + "_" + i.to_string(), async fn(
      pg,
    ) {
      let driver : &@driver.DatabaseDriver = pg
      pin_run(driver, case, path)
    })
    out.push((path, r))
  }
  out
}

///|
/// What every path gives for a refusal `outcome`.
fn pin_refused_on_every_path(
  outcome : String,
) -> Array[(String, (String, Array[String]))] {
  pin_paths.map(fn(path) { (path, (outcome, pin_rows_when_refused(path))) })
}

///|
async test "async task table pin control: a definition equal to the schema's declaration executes its statement on every path, on SQLite and PostgreSQL" {
  let expected = pin_paths.map(fn(path) {
    (path, ("accepted", pin_rows_when_accepted(path)))
  })
  let on_sqlite = pin_run_all_on_sqlite("equal")
  let on_postgres = pin_run_all_on_postgres("equal", "pin_equal")
  assert_eq((on_sqlite, on_postgres), (expected, expected))
}

///|
/// What the computation on `Hst.note` gives does not reach the definition,
/// although it goes by that computation's id: its target is `Hst.name`.
async test "async task table pin: a definition whose target has no asynchronous computation binding is refused on every path that reaches it, on SQLite and PostgreSQL, and its task table stays" {
  let expected = pin_refused_on_every_path("not declared").map(fn(refused) {
    let (path, (outcome, rows)) = refused
    match path {
      "on_sync_output_produced" => (path, ("accepted", rows))
      // No definition is left that keeps the task: the dispatch is refused.
      "on_async_scheduled" =>
        (
          path,
          ("KeeperMissing(computation=\"Hst.note\", work=AsyncTasks)", rows),
        )
      _ => (path, (outcome, rows))
    }
  })
  let case = "no binding on the target"
  let on_sqlite = pin_run_all_on_sqlite(case)
  let on_postgres = pin_run_all_on_postgres(case, "pin_no_binding")
  assert_eq((on_sqlite, on_postgres), (expected, expected))
}

///|
async test "async task table pin: a definition whose binding names another task table is refused on every path, on SQLite and PostgreSQL, and its task table stays" {
  let expected = pin_refused_on_every_path(
    "declared differently (task_record_name)",
  )
  let case = "task_record_name differs"
  let on_sqlite = pin_run_all_on_sqlite(case)
  let on_postgres = pin_run_all_on_postgres(case, "pin_table_differs")
  assert_eq((on_sqlite, on_postgres), (expected, expected))
}

///|
async test "async task table pin: a definition whose binding differs only in orphan_policy is refused on every path, on SQLite and PostgreSQL, and its task table stays" {
  let expected = pin_refused_on_every_path(
    "declared differently (orphan_policy)",
  )
  let case = "orphan_policy differs"
  let on_sqlite = pin_run_all_on_sqlite(case)
  let on_postgres = pin_run_all_on_postgres(case, "pin_field_differs")
  assert_eq((on_sqlite, on_postgres), (expected, expected))
}

///|
async test "async task table pin: a difference in any one field of the binding's async_config refuses the definition on every path" {
  let outcomes = []
  let expected = []
  for
    field in ["freshness_strategy", "max_retries", "timeout_ms", "retention_ms"] {
    outcomes.push((field, pin_run_all_on_sqlite(field + " differs")))
    expected.push(
      (field, pin_refused_on_every_path("declared differently (" + field + ")")),
    )
  }
  assert_eq(outcomes, expected)
}

///|
/// A definition on `Hst.note` with the id `id` and the task table
/// `task_table`, whose `compute` schedules a task.
fn pin_scheduling_def(
  id : String,
  task_table : String,
  sync~ : Bool = false,
) -> @async_computations.AsyncComputationDef {
  @async_computations.AsyncComputationDef::new(
    id,
    @runtime.ComputationTarget::Property(entity="Hst", property="note"),
    config=@core.AsyncConfig::new(
      task_record_name=task_table,
      orphan_policy=@core.OrphanTaskPolicy::DeleteOnHostDelete,
    ),
    skip_setup_init=Some(true),
    compute=fn(_ctx, _id) {
      if sync {
        return @async_computations.AsyncComputeOutcome::SyncValue(
          @driver.SqlValue::Text("v"),
        )
      }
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
/// Two definitions on one target, `Hst.note`, which the schema declares with
/// the task table `TkTasks`. The first equals that declaration (id `Hst.note`,
/// task table `TkTasks`); the second has the task table `second_table` and, by
/// `shape`, is held
/// - "one engine": by the same engine, with the id `Hst.note.second`;
/// - "two engines, same id": by a second engine, with the id `Hst.note`;
/// - "two engines, other id": by a second engine, with the id
///   `Hst.note.second`;
/// - either of the two with ", second registered after setup": by a second
///   engine as it says, registered after `setup`.
/// Both engines are attached to one controller before `setup`. After `setup` a
/// host is created, for which the first definition schedules a task (its
/// engine's handle is the controller's handle of `Hst.note`). Returns a line per
/// step with its outcome (`pin_outcome`; "claimed" when a registration finds
/// the task table claimed; "duplicate computation id" when the controller
/// finds two handles with one id), stopping at the first step that was not
/// accepted, then the rows of `TkTasks` and of `TkOther`.
async fn pin_two_definitions(
  shape : String,
  second_table : String,
  sync~ : Bool = false,
) -> (Array[String], Array[String], Array[String]) raise Error {
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let mode : Ref[String] = { val: "skip", }
  let schema = pin_schema("equal")
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    registry=pin_registry("note_async", mode),
  )
  let one_engine = shape == "one engine"
  let first = @async_computations.AsyncComputationEngine::new()
  let second = if one_engine {
    first
  } else {
    @async_computations.AsyncComputationEngine::new()
  }
  let second_def = pin_scheduling_def(
    if shape.has_prefix("two engines, same id") {
      "Hst.note"
    } else {
      "Hst.note.second"
    },
    second_table,
    sync~,
  )
  let register_second : (String, async () -> Unit raise Error) = (
    "register the second",
    fn() raise Error { second.register(second_def) },
  )
  let steps : Array[(String, async () -> Unit raise Error)] = [
    (
      "register the first",
      fn() raise Error {
        first.register(pin_scheduling_def("Hst.note", "TkTasks", sync~))
      },
    ),
  ]
  let late = shape.has_suffix("second registered after setup")
  if !late {
    steps.push(register_second)
  }
  steps.push(
    (
      "attach",
      fn() raise Error {
        first.attach(ctrl)
        if !one_engine {
          second.attach(ctrl)
        }
      },
    ),
  )
  steps.push(("setup", async fn() raise Error { ctrl.setup() }))
  if late {
    steps.push(register_second)
  }
  steps.push(
    (
      "a task is scheduled for a new host",
      async fn() raise Error {
        mode.val = "async"
        let writer = ctrl.test_writer(@test_support.TestCap::mint())
        let _ = writer.create_fact(
          "Hst",
          Map([
            ("id", @driver.SqlValue::Text("h1")),
            ("name", @driver.SqlValue::Text("first")),
          ]),
        )
      },
    ),
  )
  let log : Array[String] = []
  for step in steps {
    let (name, run) = step
    let outcome = try {
      run()
      "accepted"
    } catch {
      @async_computations.AsyncError::InvalidConfiguration(message) if message.contains(
          "is already claimed by computation",
        ) => "claimed"
      err =>
        if @debug.to_string(err).contains("DuplicateComputation") {
          "duplicate computation id"
        } else {
          pin_outcome(fn() raise Error { raise err })
        }
    }
    log.push(name + ": " + outcome)
    if outcome != "accepted" {
      break
    }
  }
  let rows = (
    log,
    pin_task_rows(driver),
    pin_task_rows(driver, table="TkOther"),
  )
  driver.close()
  rows
}

///|
/// One computation has one definition, whatever ids two go by: with a second,
/// one schedule would queue two tasks. When both equal the schema's
/// declaration, one engine refuses the second registration (the task table is
/// claimed), and with two engines `setup` finds two handles of one computation
/// or, when the second was registered after it, the first schedule does. A
/// second definition with another task table is refused before any statement on
/// that table (by `on_setup`, or by the hook when it was registered after
/// `setup`), and that table is never created.
async test "async task table pin: of two definitions on one target only those equal to the schema's declaration are used" {
  let outcomes = []
  for
    case in [
      ("one engine", "TkTasks"),
      ("one engine", "TkOther"),
      ("two engines, same id", "TkTasks"),
      ("two engines, same id", "TkOther"),
      ("two engines, other id", "TkTasks"),
      ("two engines, other id", "TkOther"),
      ("two engines, same id, second registered after setup", "TkTasks"),
      ("two engines, same id, second registered after setup", "TkOther"),
      ("two engines, other id, second registered after setup", "TkTasks"),
      ("two engines, other id, second registered after setup", "TkOther"),
    ] {
    outcomes.push((case, pin_two_definitions(case.0, case.1)))
  }
  let registered = [
    "register the first: accepted", "register the second: accepted", "attach: accepted",
  ]
  let late = [
    "register the first: accepted", "attach: accepted", "setup: accepted", "register the second: accepted",
  ]
  let differs = "declared differently (task_record_name)"
  let scheduled = "a task is scheduled for a new host: "
  assert_eq(outcomes, [
    (
      ("one engine", "TkTasks"),
      (
        ["register the first: accepted", "register the second: claimed"],
        ["no table"],
        ["no table"],
      ),
    ),
    (
      ("one engine", "TkOther"),
      ([..registered, "setup: " + differs], ["no table"], ["no table"]),
    ),
    (
      ("two engines, same id", "TkTasks"),
      ([..registered, "setup: duplicate computation id"], [], ["no table"]),
    ),
    (
      ("two engines, same id", "TkOther"),
      ([..registered, "setup: " + differs], [], ["no table"]),
    ),
    (
      ("two engines, other id", "TkTasks"),
      ([..registered, "setup: duplicate computation id"], [], ["no table"]),
    ),
    (
      ("two engines, other id", "TkOther"),
      ([..registered, "setup: " + differs], [], ["no table"]),
    ),
    (
      ("two engines, same id, second registered after setup", "TkTasks"),
      ([..late, scheduled + "duplicate computation id"], [], ["no table"]),
    ),
    (
      ("two engines, same id, second registered after setup", "TkOther"),
      ([..late, scheduled + differs], [], ["no table"]),
    ),
    (
      ("two engines, other id, second registered after setup", "TkTasks"),
      ([..late, scheduled + "duplicate computation id"], [], ["no table"]),
    ),
    (
      ("two engines, other id, second registered after setup", "TkOther"),
      ([..late, scheduled + differs], [], ["no table"]),
    ),
  ])
}

///|
/// The driver-only methods get no schema, so a definition must be declared by
/// the schema of every controller the engine was attached to. The engine is
/// attached to controller A, whose schema declares the definition, and then to
/// a controller on another database whose schema declares `Hst.note` as
/// `second` says ("equal", or a case of `pin_binding_config`); both are set up,
/// `TkTasks` exists on A's database with one pending task, and the engine gets
/// the definition. Returns the outcomes (`pin_outcome`) of `list_tasks`,
/// `find_task` and `complete_task_as_worker` on A's driver and the rows of A's
/// `TkTasks`.
async fn pin_driver_only_two_controllers(
  second : String,
) -> (Array[String], Array[String]) raise Error {
  let a : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let b : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let mode : Ref[String] = { val: "skip", }
  let schema_a = pin_schema("equal")
  let ctrl_a = @runtime.Controller::new(
    schema_a,
    a,
    @kernel.Cap::mint(),
    registry=pin_registry("note_async", mode),
  )
  let schema_b = pin_schema(second)
  let ctrl_b = @runtime.Controller::new(
    schema_b,
    b,
    @kernel.Cap::mint(),
    registry=pin_registry("note_async", mode),
  )
  let engine = @async_computations.AsyncComputationEngine::new()
  let kept = [tasks_kept(ctrl_a), tasks_kept(ctrl_b)]
  engine.attach(ctrl_a)
  engine.attach(ctrl_b)
  ctrl_a.setup()
  ctrl_b.setup()
  ltr_create_own_task_table(a)
  pin_insert_task(a, "pending", "h1")
  for it in kept {
    it.ends()
  }
  engine.register(pin_def("equal"))
  let outcomes = [
    pin_outcome(async fn() raise Error {
      let _ = engine.list_tasks(a, "Hst.note")
    }),
    pin_outcome(async fn() raise Error {
      let _ = engine.find_task(a, "Hst.note", 1L)
    }),
    pin_outcome(async fn() raise Error {
      let _ = engine.complete_task_as_worker(
        a,
        "Hst.note",
        1L,
        Json::string("r"),
      )
    }),
  ]
  let rows = pin_task_rows(a)
  a.close()
  b.close()
  (outcomes, rows)
}

///|
async test "async task table pin: the driver-only methods require the definition to be declared by every controller the engine was attached to" {
  let differs = "declared differently (task_record_name)"
  assert_eq(
    (
      pin_driver_only_two_controllers("equal"),
      pin_driver_only_two_controllers("task_record_name differs"),
    ),
    (
      (["accepted", "accepted", "accepted"], ["success"]),
      ([differs, differs, differs], ["pending"]),
    ),
  )
}

///|
/// The value would otherwise delete the tasks of its row in the table of each of
/// the two definitions.
async test "async task table pin: a value computed at once is refused as a scheduled task is when a second definition of its target came after setup" {
  let outcomes = []
  for
    shape in [
      "two engines, same id, second registered after setup", "two engines, other id, second registered after setup",
    ] {
    outcomes.push(pin_two_definitions(shape, "TkTasks", sync=true).0[4])
  }
  let refused = "a task is scheduled for a new host: duplicate computation id"
  assert_eq(outcomes, [refused, refused])
}
