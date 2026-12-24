// A `Properties` target is a set of columns of one record: the schema refuses a
// binding that lists a column twice, and a definition is the declared
// computation when its target has the declared columns, in whatever order they
// are written (the pin and `register_declared_computation` compare the
// targets' canonical keys). Everything the engine derives from the target and
// uses in a statement must therefore depend on that set only: the default task
// table name and the `ByComputationGlobal` freshness key. A definition that
// writes the declared columns in another order, or one of them twice, uses the
// task table the schema's binding names and no other; and a binding whose
// columns are not declared in lexical order names the task table the migration
// manifest records for it.
//
// The record is `Acct` (name, note, other); the binding `pp_async` is on
// `Properties(Acct, <declared>)`. The three default names a column list of
// name and note can give are probed after every run.

///|
let tid_name_note : String = "_AsyncTask_Acct_name_note"

///|
let tid_note_name : String = "_AsyncTask_Acct_note_name"

///|
let tid_name_note_name : String = "_AsyncTask_Acct_name_note_name"

///|
/// `Acct` (name, note, other) with the asynchronous Custom computation
/// `pp_async` declared on `Properties(Acct, declared)` with `config`. With
/// `with_acct_name`, also the entity `Acct_name` (label, note) whose property
/// `note` is an asynchronous Custom computation with the default task table,
/// `_AsyncTask_Acct_name_note`.
fn tid_schema(
  declared : Array[String],
  config : @core.AsyncConfig,
  with_acct_name~ : Bool = false,
) -> @core.Schema raise Error {
  let entities = [
    @core.Entity::new("Acct", properties=[
      @core.Property::string("name", nullable=true),
      @core.Property::string("note", nullable=true),
      @core.Property::string("other", nullable=true),
    ]),
  ]
  let bindings = [
    @core.ComputationBinding::new(
      id=Some("pp_async"),
      target=@core.BindingTarget::Properties(
        record="Acct",
        properties=ReadOnlyArray::from_array(declared),
      ),
      spec=@core.ComputationSpec::Custom(
        @core.CustomComputationSpec::new(
          name="pp_async",
          async_config=Some(config),
        ),
      ),
    ),
  ]
  if with_acct_name {
    entities.push(
      @core.Entity::new("Acct_name", properties=[
        @core.Property::string("label"),
        @core.Property::string("note", nullable=true),
      ]),
    )
    bindings.push(
      @core.ComputationBinding::new(
        id=Some("x_async"),
        target=@core.BindingTarget::Property(
          record="Acct_name",
          property="note",
        ),
        spec=@core.ComputationSpec::Custom(
          @core.CustomComputationSpec::new(
            name="x_async",
            async_config=Some(@core.AsyncConfig::new()),
          ),
        ),
      ),
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "async_task_table_target_identity",
      entities~,
      computation_bindings=bindings,
    ),
  ])
}

///|
/// A definition `id` on `Properties(Acct, properties)` with `config` that
/// schedules a task whenever it is computed.
fn tid_def(
  id : String,
  properties : Array[String],
  config : @core.AsyncConfig,
) -> @async_computations.AsyncComputationDef {
  @async_computations.AsyncComputationDef::new(
    id,
    @runtime.ComputationTarget::Properties(
      record="Acct",
      properties=ReadOnlyArray::from_array(properties),
    ),
    config~,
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
/// `status/freshness_key` of every row of the physical table `table`, sorted;
/// `["no table"]` when it does not exist.
async fn tid_rows(
  driver : &@driver.DatabaseDriver,
  table : String,
) -> Array[String] {
  let rows = driver
    .query(
      "SELECT \"status\", \"freshness_key\" FROM " +
      driver.dialect().quote_identifier(table),
      [],
    )
    .map(fn(r) {
      r.get("status").bind(@driver.SqlValue::as_text).unwrap_or("?") +
      "/" +
      r.get("freshness_key").bind(@driver.SqlValue::as_text).unwrap_or("?")
    }) catch {
      _ => return ["no table"]
    }
  rows.sort()
  rows
}

///|
/// What one run left behind: the outcome of each step until the first one that
/// was not accepted, the task table each engine names for its definition, and
/// the rows of the three default tables and of `PpTasks`.
#derive(Eq, Debug)
struct TidRun {
  steps : Array[String]
  engine_tables : Array[String]
  name_note : Array[String]
  note_name : Array[String]
  name_note_name : Array[String]
  pp_tasks : Array[String]
}

///|
/// On `driver`: a controller for `schema`; one engine per element of
/// `engines`, each given its definitions (`(id, properties)`, all with
/// `config`) before `attach`; `setup`; then the host `h1` is created, which
/// computes every definition once. A step that raises is recorded as
/// "claimed" (the task table is already claimed in that engine), "another
/// computation's task table", "not declared" or "duplicate computation id" by
/// the error's text, and ends the run.
async fn tid_run(
  driver : &@driver.DatabaseDriver,
  schema : @core.Schema,
  engines : Array[Array[(String, Array[String])]],
  config : @core.AsyncConfig,
) -> TidRun raise Error {
  let ctrl = @computations.new_controller(schema, driver)
  let built : Array[@async_computations.AsyncComputationEngine] = []
  let steps : Array[(String, async () -> Unit raise Error)] = []
  for defs in engines {
    let engine = @async_computations.AsyncComputationEngine::new()
    built.push(engine)
    for def in defs {
      steps.push(
        (
          "register " + def.0 + " [" + def.1.join(",") + "]",
          fn() raise Error { engine.register(tid_def(def.0, def.1, config)) },
        ),
      )
    }
  }
  steps.push(
    (
      "attach",
      fn() raise Error {
        for engine in built {
          engine.attach(ctrl)
        }
      },
    ),
  )
  steps.push(("setup", async fn() raise Error { ctrl.setup() }))
  steps.push(
    (
      "create host",
      async fn() raise Error {
        let writer = ctrl.test_writer(@test_support.TestCap::mint())
        let _ = writer.create_fact(
          "Acct",
          Map([
            ("id", @driver.SqlValue::Text("h1")),
            ("other", @driver.SqlValue::Text("o")),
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
      err => {
        let text = @debug.to_string(err)
        if text.contains("is already claimed by computation") {
          "claimed"
        } else if text.contains(
            "is also the task table of the asynchronous computation the schema declares on",
          ) {
          "another computation's task table"
        } else if text.contains("is not used: ") {
          "not declared"
        } else if text.contains("DuplicateComputation(\"pp_async\")") {
          "duplicate computation id"
        } else {
          "other error: " + text
        }
      }
    }
    log.push(name + ": " + outcome)
    if outcome != "accepted" {
      break
    }
  }
  let engine_tables : Array[String] = []
  for i, defs in engines {
    for def in defs {
      engine_tables.push(
        def.0 +
        " -> " +
        (built[i].task_table_name(def.0) catch { _ => "not registered" }),
      )
    }
  }
  {
    steps: log,
    engine_tables,
    name_note: tid_rows(driver, tid_name_note),
    note_name: tid_rows(driver, tid_note_name),
    name_note_name: tid_rows(driver, tid_name_note_name),
    pp_tasks: tid_rows(driver, "PpTasks"),
  }
}

///|
/// `tid_run` on a fresh SQLite database and on a fresh PostgreSQL database.
async fn tid_run_on_both(
  suite : String,
  declared : Array[String],
  engines : Array[Array[(String, Array[String])]],
  config~ : @core.AsyncConfig = @core.AsyncConfig::new(),
  with_acct_name~ : Bool = false,
) -> (TidRun, TidRun) raise Error {
  let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let on_sqlite = tid_run(
    sqlite,
    tid_schema(declared, config, with_acct_name~),
    engines,
    config,
  )
  sqlite.close()
  let on_postgres = @driver.with_isolated_pg_db(suite, async fn(pg) {
    let driver : &@driver.DatabaseDriver = pg
    tid_run(
      driver,
      tid_schema(declared, config, with_acct_name~),
      engines,
      config,
    )
  })
  (on_sqlite, on_postgres)
}

///|
/// The run in which every step is accepted and the declared task table
/// `_AsyncTask_Acct_name_note` is the only one: every definition names it, and
/// it holds `pending` tasks with the freshness keys `keys`.
fn tid_declared_table_only(
  registered : Array[String],
  ids : Array[String],
  keys : Array[String],
) -> TidRun {
  {
    steps: [
      ..registered.map(fn(r) { "register " + r + ": accepted" }),
      "attach: accepted",
      "setup: accepted",
      "create host: accepted",
    ],
    engine_tables: ids.map(fn(id) { id + " -> " + tid_name_note }),
    name_note: keys.map(fn(k) { "pending/" + k }),
    note_name: ["no table"],
    name_note_name: ["no table"],
    pp_tasks: ["no table"],
  }
}

///|
async test "async task table target identity: a definition listing the declared properties in another order uses the declared task table, on SQLite and PostgreSQL" {
  let expected = tid_declared_table_only(
    ["pp_async [note,name]"],
    ["pp_async"],
    ["h1"],
  )
  assert_eq(
    tid_run_on_both("tid_reversed", ["name", "note"], [
      [("pp_async", ["note", "name"])],
    ]),
    (expected, expected),
  )
}

///|
async test "async task table target identity: a definition listing a declared property twice uses the declared task table, on SQLite and PostgreSQL" {
  let expected = tid_declared_table_only(
    ["pp_async [name,note,name]"],
    ["pp_async"],
    ["h1"],
  )
  assert_eq(
    tid_run_on_both("tid_twice", ["name", "note"], [
      [("pp_async", ["name", "note", "name"])],
    ]),
    (expected, expected),
  )
}

///|
/// Two definitions of the one declared computation, one per order. One engine
/// refuses the second (its task table is the first one's); with two engines
/// `setup` finds the computation twice.
async test "async task table target identity: definitions in both orders are of the one declared computation, which has one, on SQLite and PostgreSQL" {
  let one_engine : TidRun = {
    steps: [
      "register pp_async [name,note]: accepted", "register pp_async_2 [note,name]: claimed",
    ],
    engine_tables: [
      "pp_async -> " + tid_name_note,
      "pp_async_2 -> not registered",
    ],
    name_note: ["no table"],
    note_name: ["no table"],
    name_note_name: ["no table"],
    pp_tasks: ["no table"],
  }
  assert_eq(
    tid_run_on_both("tid_both_one", ["name", "note"], [
      [("pp_async", ["name", "note"]), ("pp_async_2", ["note", "name"])],
    ]),
    (one_engine, one_engine),
  )
  let two_engines : TidRun = {
    steps: [
      "register pp_async [name,note]: accepted", "register pp_async_2 [note,name]: accepted",
      "attach: accepted", "setup: duplicate computation id",
    ],
    engine_tables: [
      "pp_async -> " + tid_name_note,
      "pp_async_2 -> " + tid_name_note,
    ],
    name_note: [],
    note_name: ["no table"],
    name_note_name: ["no table"],
    pp_tasks: ["no table"],
  }
  assert_eq(
    tid_run_on_both("tid_both_two", ["name", "note"], [
      [("pp_async", ["name", "note"])],
      [("pp_async_2", ["note", "name"])],
    ]),
    (two_engines, two_engines),
  )
}

///|
/// The `ByComputationGlobal` freshness key names the target, so it is the same
/// for every order in which the declared properties are written: by the
/// definition, and by the binding.
async test "async task table target identity: the ByComputationGlobal freshness key does not depend on the order of the properties, on SQLite and PostgreSQL" {
  let config = @core.AsyncConfig::new(
    freshness_strategy=@core.AsyncFreshnessStrategy::ByComputationGlobal,
  )
  let reversed_definition = tid_declared_table_only(
    ["pp_async [note,name]"],
    ["pp_async"],
    ["Acct.[name,note]"],
  )
  assert_eq(
    tid_run_on_both(
      "tid_fresh_def",
      ["name", "note"],
      [[("pp_async", ["note", "name"])]],
      config~,
    ),
    (reversed_definition, reversed_definition),
  )
  let reversed_declaration = tid_declared_table_only(
    ["pp_async [note,name]"],
    ["pp_async"],
    ["Acct.[name,note]"],
  )
  assert_eq(
    tid_run_on_both(
      "tid_fresh_decl",
      ["note", "name"],
      [[("pp_async", ["note", "name"])]],
      config~,
    ),
    (reversed_declaration, reversed_declaration),
  )
}

///|
/// With an explicit task table name the freshness key is the only quantity
/// derived from the target.
async test "async task table target identity: with an explicit task table name the ByComputationGlobal freshness key still does not depend on the order of the properties, on SQLite and PostgreSQL" {
  let named : TidRun = {
    steps: [
      "register pp_async [note,name]: accepted", "attach: accepted", "setup: accepted",
      "create host: accepted",
    ],
    engine_tables: ["pp_async -> PpTasks"],
    name_note: ["no table"],
    note_name: ["no table"],
    name_note_name: ["no table"],
    pp_tasks: ["pending/Acct.[name,note]"],
  }
  assert_eq(
    tid_run_on_both(
      "tid_fresh_named",
      ["name", "note"],
      [[("pp_async", ["note", "name"])]],
      config=@core.AsyncConfig::new(
        task_record_name="PpTasks",
        freshness_strategy=@core.AsyncFreshnessStrategy::ByComputationGlobal,
      ),
    ),
    (named, named),
  )
}

///|
/// The binding's properties are not declared in lexical order and the
/// definition is written exactly as the binding. The engine uses
/// `_AsyncTask_Acct_name_note`, the name the migration manifest records for
/// this target (`async_task_table_target_identity_migration_wbtest.mbt`).
async test "async task table target identity: a binding whose properties are not in lexical order names the task table of the property set, on SQLite and PostgreSQL" {
  let expected = tid_declared_table_only(
    ["pp_async [note,name]"],
    ["pp_async"],
    ["h1"],
  )
  assert_eq(
    tid_run_on_both("tid_decl_order", ["note", "name"], [
      [("pp_async", ["note", "name"])],
    ]),
    (expected, expected),
  )
}

///|
/// `Properties(Acct, [note, name])` and `Property(Acct_name, note)` both name
/// `_AsyncTask_Acct_name_note` by default: two declarations with one task
/// table, refused before anything is registered or created.
async test "async task table target identity: two declarations whose default task tables are one table are refused, on SQLite and PostgreSQL" {
  let expected : TidRun = {
    steps: [
      "register pp_async [note,name]: accepted", "attach: another computation's task table",
    ],
    engine_tables: ["pp_async -> " + tid_name_note],
    name_note: ["no table"],
    note_name: ["no table"],
    name_note_name: ["no table"],
    pp_tasks: ["no table"],
  }
  assert_eq(
    tid_run_on_both(
      "tid_true_collision",
      ["note", "name"],
      [[("pp_async", ["note", "name"])]],
      with_acct_name=true,
    ),
    (expected, expected),
  )
}

///|
/// Controls. Declared in lexical order and defined in the same order: the
/// declared task table, one pending task per host. An explicit
/// `task_record_name`: the task table is that name whatever the order.
async test "async task table target identity control: the declared order, and an explicit task table name with another order, are used as before, on SQLite and PostgreSQL" {
  let same_order = tid_declared_table_only(
    ["pp_async [name,note]"],
    ["pp_async"],
    ["h1"],
  )
  assert_eq(
    tid_run_on_both("tid_ctl_same", ["name", "note"], [
      [("pp_async", ["name", "note"])],
    ]),
    (same_order, same_order),
  )
  let explicit : TidRun = {
    steps: [
      "register pp_async [note,name]: accepted", "attach: accepted", "setup: accepted",
      "create host: accepted",
    ],
    engine_tables: ["pp_async -> PpTasks"],
    name_note: ["no table"],
    note_name: ["no table"],
    name_note_name: ["no table"],
    pp_tasks: ["pending/h1"],
  }
  assert_eq(
    tid_run_on_both(
      "tid_ctl_explicit",
      ["name", "note"],
      [[("pp_async", ["note", "name"])]],
      config=@core.AsyncConfig::new(task_record_name="PpTasks"),
    ),
    (explicit, explicit),
  )
}
