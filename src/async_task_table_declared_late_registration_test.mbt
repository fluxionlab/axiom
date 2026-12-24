// The paths of `async_task_table_late_registration_test.mbt` with a late
// definition the schema declares: `Hst.note` is an asynchronous Custom
// computation whose `async_config` equals the definition's `config`, and the
// operations write only `Hst.name`. A definition can enter the engine after
// the engine was attached, and reach its task table without `on_setup`; when
// the schema declares it and its task table is no other table, its statements
// run on that task table and on no entity's rows (control: the engine does not
// refuse more than it must). The same definition with a task table that is an
// entity's table is refused on every path because of that table.
//
// The controller handle of `Hst.note` (id `Hst.note`) is the built-in Custom
// handle (`pin_registry`); the late definition has the same id, so the hooks
// for that computation's output reach it.

///|
/// `ltr_schema`'s entities `Tk` and `Hst` and the dictionary `hst_count`, with
/// `Hst.note` declared as the asynchronous computation the late definition
/// `dlr_late_def(task_table)` is.
fn dlr_schema(task_table : String) -> @core.Schema raise @core.SchemaError {
  @core.Schema::compile([
    @core.SchemaModule::new(
      "async_task_table_declared_late_registration",
      entities=[
        @core.Entity::new("Tk", properties=[
          @core.Property::string("status"),
          @core.Property::string("label"),
          @core.Property::string("host_record_id", nullable=true),
          @core.Property::string("args", nullable=true),
          @core.Property::string("result", nullable=true),
          @core.Property::string("freshness_key", nullable=true),
        ]),
        dlr_host_entity(task_table),
      ],
      dictionaries=[
        @core.RealDictionary::new("hst_count", @core.ScalarType::Int),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("hst_count"),
          target=@core.BindingTarget::Global("hst_count"),
          spec=@core.ComputationSpec::Count(
            @core.CountSpec::new(record_name="Hst"),
          ),
        ),
      ],
    ),
  ])
}

///|
/// `Hst` with the plain column `name` and the asynchronous Custom computation
/// `note` (`note_async`) whose task table is `task_table`.
fn dlr_host_entity(task_table : String) -> @core.Entity {
  @core.Entity::new("Hst", properties=[
    @core.Property::string("name"),
    @core.Property::string(
      "note",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Custom(
          @core.CustomComputationSpec::new(
            name="note_async",
            async_config=Some(dlr_config(task_table)),
          ),
        ),
      ),
    ),
  ])
}

///|
fn dlr_config(task_table : String) -> @core.AsyncConfig {
  @core.AsyncConfig::new(
    task_record_name=task_table,
    orphan_policy=@core.OrphanTaskPolicy::DeleteOnHostDelete,
  )
}

///|
/// The late definition: id `Hst.note`, target `Hst.note`, the configuration
/// `dlr_schema(task_table)` declares.
fn dlr_late_def(task_table : String) -> @async_computations.AsyncComputationDef {
  @async_computations.AsyncComputationDef::new(
    "Hst.note",
    @runtime.ComputationTarget::Property(entity="Hst", property="note"),
    config=dlr_config(task_table),
    skip_setup_init=Some(true),
    compute=fn(_ctx, _id) { @async_computations.AsyncComputeOutcome::Skip },
    async_return=fn(_rc, _args, _result) {
      @async_computations.AsyncReturnApplyResult::NoOp
    },
  )
}

///|
/// `ltr_paths`, with the two paths that go through another computation's id
/// replaced by the declared computation's own output.
let dlr_paths : Array[String] = [
  "registered after setup", "registered after setup, engine first attached to a controller of another schema",
  "registered between attach and setup_with_mode(Attach)", "registered between attach and a setup a hook answers SkipInit",
  "registered between attach and a setup a hook answers Handled", "sync output of the declared computation",
  "async scheduled by the declared computation",
]

///|
/// Runs one path on `driver`, as `ltr_run` does. The engine gets the late
/// definition (task table `task_table`) at the point `path` names; three `Tk`
/// rows (`t1` pending, `t2` done, `t3` success, all on host `h1`) exist, and,
/// when `task_table` is `TkTasks`, that table exists with one pending task on
/// `h1` and one on `h2`. Then the controller write that reaches the engine's
/// hook runs: deleting `h1`, or creating the host `h2`, for which `Hst.note`
/// yields a synchronous value or schedules a task. Returns the outcome of that
/// write (`ltr_outcome`), or of the `setup` before it when that is refused, the `Tk` rows and the statuses of the `TkTasks` rows
/// afterwards.
async fn dlr_run(
  driver : &@driver.DatabaseDriver,
  path : String,
  task_table : String,
) -> (String, Array[(String, String)], Array[String]) raise Error {
  let mode : Ref[String] = { val: "skip", }
  let schema = dlr_schema(task_table)
  let registry = pin_registry("note_async", mode)
  let skips_init = path.has_prefix("registered between attach and")
  // Makes the database where `ctrl` does not, and writes the rows there.
  let first = @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    registry~,
  )
  let _ = tasks_kept(first)
  if skips_init {
    first.setup()
  }
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    registry~,
  )
  let engine = @async_computations.AsyncComputationEngine::new()
  let late = dlr_late_def(task_table)
  let kept = tasks_kept(ctrl)
  if skips_init {
    kept.ends()
  }
  let mut setup_said = "accepted"
  match path {
    "registered after setup, engine first attached to a controller of another schema" => {
      let other : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
      let other_schema = @core.Schema::compile([
        @core.SchemaModule::new("dlr_other_schema", entities=[
          @core.Entity::new("Hst", properties=[@core.Property::string("name")]),
        ]),
      ])
      let other_ctrl = @computations.new_controller(other_schema, other)
      engine.attach(other_ctrl)
      other_ctrl.setup()
      ctrl.setup()
      engine.attach(ctrl)
      other.close()
    }
    "registered between attach and setup_with_mode(Attach)" => {
      engine.attach(ctrl)
      engine.register(late)
      setup_said = ltr_outcome(task_table, () => {
        ctrl.setup_with_mode(@runtime.SetupMode::Attach)
      })
    }
    "registered between attach and a setup a hook answers SkipInit" => {
      ctrl.register_setup_hook(LtrSetupAction::{ action: SkipInit, })
      engine.attach(ctrl)
      engine.register(late)
      setup_said = ltr_outcome(task_table, () => ctrl.setup())
    }
    "registered between attach and a setup a hook answers Handled" => {
      ctrl.register_setup_hook(LtrSetupAction::{ action: Handled, })
      engine.attach(ctrl)
      engine.register(late)
      setup_said = ltr_outcome(task_table, () => ctrl.setup())
    }
    _ => {
      engine.attach(ctrl)
      ctrl.setup()
    }
  }
  if task_table == "TkTasks" {
    ltr_create_own_task_table(driver)
  }
  let writer = (if skips_init { first } else { ctrl }).test_writer(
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
      "Tk",
      Map([
        ("label", @driver.SqlValue::Text(p.0)),
        ("status", @driver.SqlValue::Text(p.1)),
        ("host_record_id", @driver.SqlValue::Text("h1")),
      ]),
    )
  }
  if task_table == "TkTasks" {
    pin_insert_task(driver, "pending", "h1")
    pin_insert_task(driver, "pending", "h2")
  }
  if !skips_init {
    kept.ends()
    engine.register(late)
  }
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  let outcome = if setup_said != "accepted" {
    setup_said
  } else {
    ltr_outcome(task_table, async fn() raise Error {
      match path {
        "sync output of the declared computation"
        | "async scheduled by the declared computation" => {
          mode.val = if path.has_prefix("sync") { "sync" } else { "async" }
          let _ = writer.create_fact(
            "Hst",
            Map([
              ("id", @driver.SqlValue::Text("h2")),
              ("name", @driver.SqlValue::Text("second")),
            ]),
          )
        }
        _ => {
          let _ = writer.delete_fact(
            "Hst",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text("h1")),
          )
        }
      }
    })
  }
  let tk = ltr_tk_rows(ctrl)
  let own = if task_table == "TkTasks" { pin_task_rows(driver) } else { [] }
  (outcome, tk, own)
}

///|
async fn dlr_run_all_on_sqlite(
  task_table : String,
) -> Array[(String, (String, Array[(String, String)], Array[String]))] raise Error {
  let out = []
  for path in dlr_paths {
    let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    out.push((path, dlr_run(driver, path, task_table)))
    driver.close()
  }
  out
}

///|
async fn dlr_run_all_on_postgres(
  task_table : String,
) -> Array[(String, (String, Array[(String, String)], Array[String]))] raise Error {
  let out = []
  for i, path in dlr_paths {
    let r = @driver.with_isolated_pg_db(
      "dlr_" + task_table + "_" + i.to_string(),
      async fn(pg) {
        let driver : &@driver.DatabaseDriver = pg
        dlr_run(driver, path, task_table)
      },
    )
    out.push((path, r))
  }
  out
}

///|
/// Control. `TkTasks` holds one pending task on `h1` and one on `h2`. Deleting
/// `h1` removes the task on `h1`; a synchronous value for `h2` removes the task
/// on `h2`; a task scheduled for `h2` is added. No `Tk` row changes.
async test "async task table declared late registration control: a late definition the schema declares uses its task table on every path, on SQLite and PostgreSQL, and no entity row changes" {
  let expected = dlr_paths.map(fn(p) {
    let own = match p {
      "async scheduled by the declared computation" =>
        ["pending", "pending", "pending"]
      _ => ["pending"]
    }
    (p, ("accepted", ltr_tk_untouched, own))
  })
  let on_sqlite = dlr_run_all_on_sqlite("TkTasks")
  let on_postgres = dlr_run_all_on_postgres("TkTasks")
  assert_eq((on_sqlite, on_postgres), (expected, expected))
}

///|
async test "async task table declared late registration: a late definition the schema declares is refused on every path, on SQLite and PostgreSQL, when its task table is an entity's, and the entity's rows stay" {
  let expected = dlr_paths.map(fn(p) { (p, ("refused", ltr_tk_untouched, [])) })
  let on_sqlite = dlr_run_all_on_sqlite("Tk")
  let on_postgres = dlr_run_all_on_postgres("Tk")
  assert_eq((on_sqlite, on_postgres), (expected, expected))
}

///|
/// One engine attached to two controllers, as `ltr_two_controllers`: on
/// database A (schema without a `Tk` entity) `Tk` is the task table the schema
/// declares for the late definition; on database B (`dlr_schema("Tk")`) the
/// schema declares the same definition and `Tk` is also an entity's table. Both
/// controllers are set up, then the engine gets the late definition, and a host
/// is deleted in A and in B. In A the pending task on the deleted host goes; in
/// B the delete is refused. Returns both outcomes, the statuses left in A's
/// task table `Tk`, and B's `Tk` rows.
async fn dlr_two_controllers(
  a : &@driver.DatabaseDriver,
  b : &@driver.DatabaseDriver,
) -> (String, String, Array[String], Array[(String, String)]) raise Error {
  let mode : Ref[String] = { val: "skip", }
  let schema_a = @core.Schema::compile([
    @core.SchemaModule::new("dlr_two_controllers_a", entities=[
      dlr_host_entity("Tk"),
    ]),
  ])
  let ctrl_a = @runtime.Controller::new(
    schema_a,
    a,
    @kernel.Cap::mint(),
    registry=pin_registry("note_async", mode),
  )
  let schema_b = dlr_schema("Tk")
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
  ltr_create_own_task_table(a, name="Tk")
  let writer_a = ctrl_a.test_writer(@test_support.TestCap::mint())
  let _ = writer_a.create_fact(
    "Hst",
    Map([
      ("id", @driver.SqlValue::Text("a1")),
      ("name", @driver.SqlValue::Text("first")),
    ]),
  )
  pin_insert_task(a, "pending", "a1", table="Tk")
  let writer_b = ctrl_b.test_writer(@test_support.TestCap::mint())
  let _ = writer_b.create_fact(
    "Hst",
    Map([
      ("id", @driver.SqlValue::Text("b1")),
      ("name", @driver.SqlValue::Text("first")),
    ]),
  )
  for p in [("t1", "pending"), ("t2", "done"), ("t3", "success")] {
    let _ = writer_b.create_fact(
      "Tk",
      Map([
        ("label", @driver.SqlValue::Text(p.0)),
        ("status", @driver.SqlValue::Text(p.1)),
        ("host_record_id", @driver.SqlValue::Text("b1")),
      ]),
    )
  }
  for it in kept {
    it.ends()
  }
  engine.register(dlr_late_def("Tk"))
  let in_a = ltr_outcome("Tk", async fn() raise Error {
    let _ = writer_a.delete_fact(
      "Hst",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("a1")),
    )
  })
  let in_b = ltr_outcome("Tk", async fn() raise Error {
    let _ = writer_b.delete_fact(
      "Hst",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("b1")),
    )
  })
  (in_a, in_b, pin_task_rows(a, table="Tk"), ltr_tk_rows(ctrl_b))
}

///|
async test "async task table declared late registration control: an engine attached to two controllers uses a declared late definition's task table where it is no other table and refuses it where it is an entity's, on SQLite and PostgreSQL" {
  let a : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let b : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let on_sqlite = dlr_two_controllers(a, b)
  a.close()
  b.close()
  let on_postgres = @driver.with_isolated_pg_db("dlr_two_a", async fn(pg_a) {
    @driver.with_isolated_pg_db("dlr_two_b", async fn(pg_b) {
      let a : &@driver.DatabaseDriver = pg_a
      let b : &@driver.DatabaseDriver = pg_b
      dlr_two_controllers(a, b)
    })
  })
  let expected = ("accepted", "refused", [], ltr_tk_untouched)
  assert_eq((on_sqlite, on_postgres), (expected, expected))
}
