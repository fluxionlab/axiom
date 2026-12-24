// A cleanup tells what depends on a task table that its tasks are deleted, by an event under the
// name of that table. A name that events have another meaning under is therefore refused for a task
// table, as the name of another table is: at `attach`, by every path that uses the table, and by a
// migration.
//
// Every scenario runs on SQLite and on PostgreSQL. Helpers of
// `async_task_table_late_registration_test.mbt`.

///|
/// The records of `arn_schema` that are counted, each in the dictionary `n_<record>`.
let arn_records : Array[String] = [
  "BoxTag", "BoxLid", "OldTag", "AnyTag", "NewTag", "OpenBox", "Pet", "Cat",
]

///|
/// `Job.mark` is asynchronous with the task table `table`, unless there is none; nothing else
/// reads `Job`. `heard` depends on the dictionary `n_OpenBox`.
fn arn_schema(table : String?) -> @core.Schema raise Error {
  let link = (name : String, target : String, cardinality : @core.Cardinality) => {
    @core.Relation::new(
      name=Some(name),
      source="Box",
      source_property="\{name}_to",
      target~,
      target_property="\{name}_from",
      cardinality~,
      properties=[@core.Property::string("kind", nullable=true)],
    )
  }
  let bindings = arn_records.map(record => {
    @core.ComputationBinding::new(
      id=Some("n_\{record}"),
      target=Global("n_\{record}"),
      spec=Count(@core.CountSpec::new(record_name=record)),
    )
  })
  bindings.push(
    @core.ComputationBinding::new(
      id=Some("heard"),
      target=Global("heard"),
      spec=Custom(
        @core.CustomComputationSpec::new(name="heard", data_deps=[
          @core.DataDepSpec::new(
            "n",
            DictionaryDep(dictionary_name="n_OpenBox"),
          ),
        ]),
      ),
    ),
  )
  if table is Some(name) {
    bindings.push(
      @core.ComputationBinding::new(
        id=Some("later"),
        target=Property(record="Job", property="mark"),
        spec=Custom(
          @core.CustomComputationSpec::new(
            name="later",
            data_deps=[
              @core.DataDepSpec::new(
                "read",
                RecordDep(record_name="Job", attribute_query=[], match_exp=None),
              ),
            ],
            async_config=Some(@core.AsyncConfig::new(task_record_name=name)),
          ),
        ),
      ),
    )
  }
  let text = (name : String) => @core.Property::string(name, nullable=true)
  @core.Schema::compile([
    @core.SchemaModule::new(
      "arn",
      entities=[
        @core.Entity::new("Job", properties=[text("name"), text("mark")]),
        @core.Entity::new("Box", properties=[text("state")]),
        @core.Entity::new("Tag", properties=[text("name")]),
        @core.Entity::new("Lid", properties=[text("name")]),
        @core.Entity::new("Cat", properties=[text("name")]),
        @core.Entity::new("Dog", properties=[text("name")]),
        @core.Entity::merged("Pet", input_entities=["Cat", "Dog"]),
        @core.Entity::filtered(
          "OpenBox",
          base_entity="Box",
          match_exp=@core.BoolExp::atom(
            "state",
            @core.MatchOp::eq(Json::string("open")),
          ),
        ),
      ],
      relations=[
        link("BoxTag", "Tag", ManyToMany),
        link("OldTag", "Tag", ManyToMany),
        link("BoxLid", "Lid", ManyToOne),
        @core.Relation::merged(
          name="AnyTag",
          input_relations=["BoxTag", "OldTag"],
          source="Box",
          source_property="any_to",
          target="Tag",
          target_property="any_from",
          cardinality=ManyToMany,
        ),
        @core.Relation::filtered(
          name="NewTag",
          base_relation="BoxTag",
          source="Box",
          source_property="new_to",
          target="Tag",
          target_property="new_from",
          cardinality=ManyToMany,
          match_exp=@core.BoolExp::atom(
            "kind",
            @core.MatchOp::eq(Json::string("new")),
          ),
        ),
      ],
      dictionaries=[
        ..arn_records.map(record => {
          @core.RealDictionary::new("n_\{record}", @core.ScalarType::Int)
        }),
        @core.RealDictionary::new("heard", @core.ScalarType::String),
      ],
      computation_bindings=bindings,
    ),
  ])
}

///|
/// `heard` notes under what name it is told of a change.
fn arn_controller(
  driver : &@driver.DatabaseDriver,
  table : String?,
  heard : Array[String],
) -> @runtime.Controller raise Error {
  let schema = arn_schema(table)
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_custom_handlers(
    "heard",
    @computations.CustomComputationHandlers::new(
      plan_incremental=Some(event => {
        heard.push(event.record_name)
        Skip("noted")
      }),
      compute_full=Some((_ctx, _host_id, _deps) => Skip),
    ),
  )
  callbacks.register_custom_handlers(
    "later",
    @computations.CustomComputationHandlers::new(
      compute_full=Some((_ctx, _host_id, _deps) => Skip),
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
fn arn_def(table : String) -> @async_computations.AsyncComputationDef {
  @async_computations.AsyncComputationDef::new(
    "later",
    Property(entity="Job", property="mark"),
    data_dep_sources=["Job"],
    config=@core.AsyncConfig::new(task_record_name=table),
    skip_setup_init=Some(true),
    compute=(_ctx, _id) => Async(args=Json::object(Map([])), freshness_key=None),
    async_return=(_rc, _args, _result) => NoOp,
  )
}

///|
/// `refused` when the error says that the task table `table` is also something else.
fn arn_refusal(err : Error, table : String) -> String {
  let text = @debug.to_string(err)
  if text.contains("async task table '\{table}'") &&
    text.contains("is also the ") {
    "refused"
  } else {
    text
  }
}

///|
/// The tables there are.
async fn arn_tables(driver : &@driver.DatabaseDriver) -> Int32 {
  let sql = match driver.dialect() {
    Sqlite => "SELECT name FROM sqlite_master WHERE type = 'table'"
    Postgres =>
      "SELECT table_name FROM information_schema.tables WHERE table_schema = 'public'"
  }
  driver.query(sql, []).length()
}

///|
/// Two of every counted record, and two tasks on the table `table` that have been applied and are
/// then cleaned up. Says which counts are wrong after it, and what `heard` was told of by it.
async fn arn_cleaned_up(
  driver : &@driver.DatabaseDriver,
  table : String,
) -> String raise Error {
  let heard = []
  let ctrl = arn_controller(driver, Some(table), heard)
  let engine = @async_computations.AsyncComputationEngine::new()
  engine.register(arn_def(table))
  try engine.attach(ctrl) catch {
    err => return "\{arn_refusal(err, table)}, tables \{arn_tables(driver)}"
  } noraise {
    _ => ()
  }
  ctrl.setup()
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  for id in ["1", "2"] {
    for name in ["Tag", "Lid", "Cat", "Dog", "Job"] {
      let _ = writer.create_fact(name, Map([("id", css_text(name + id))]))
    }
    let _ = writer.create_fact(
      "Box",
      Map([("id", css_text("Box" + id)), ("state", css_text("open"))]),
    )
    for name in ["BoxTag", "OldTag", "BoxLid"] {
      let _ = writer.create_relation(
        name,
        "Box" + id,
        (if name == "BoxLid" { "Lid" } else { "Tag" }) + id,
        properties=Map([("kind", css_text("new"))]),
      )
    }
  }
  for task in engine.list_tasks(driver, "later") {
    let _ = engine.complete_task_as_worker(
      driver,
      "later",
      task.id,
      Json::null(),
    )
    let _ = engine.handle_async_return(ctrl, "later", task.id)
  }
  heard.clear()
  let removed = engine.cleanup_async_tasks(ctrl).map(report => report.removed)
  let wrong = []
  for record in arn_records {
    let there = match record {
      "BoxTag" | "OldTag" | "BoxLid" | "NewTag" | "AnyTag" =>
        ctrl.find_relations(record).length()
      _ => ctrl.find_records(record).length()
    }
    let counted = @debug.to_string(ctrl.get_global_value("n_\{record}"))
    if counted != "Some(Int(\{there}))" {
      wrong.push("\{record} \{counted} of \{there}")
    }
  }
  "removed \{@debug.to_string(removed)}; wrong \{wrong.join(", ")}; heard \{heard.join(" ")}"
}

///|
async test "a task table is not named as anything events have another meaning under" {
  let cells : Array[(String, String, String)] = []
  let fine = "removed [2]; wrong ; heard "
  let names = [
    ..arn_records.map(name => (name, "refused, tables 0")),
    ("n_OpenBox", "refused, tables 0"),
    ("heard", "refused, tables 0"),
    (@runtime.clock_tick_event_record_name, "refused, tables 0"),
    // Events tell names apart that differ in case, and so may be one table.
    ("boxtag", fine),
    ("BoxTagTasks", fine),
    ("", fine),
  ]
  for cell in names {
    let (name, expected) = cell
    css_on_both("arn", async fn(driver) {
      let on = if driver.dialect() is Sqlite { "sqlite" } else { "pg" }
      cells.push(("\{on} '\{name}'", arn_cleaned_up(driver, name), expected))
    })
  }
  assert_eq(htc_differing(cells), "")
}

///|
async test "a definition that comes after attach is not used with a task table named as a record" {
  css_on_both("arn_late", async fn(driver) {
    let ctrl = arn_controller(driver, Some("BoxTag"), [])
    let engine = @async_computations.AsyncComputationEngine::new()
    engine.attach(ctrl)
    let outcomes = []
    engine.register(arn_def("BoxTag"))
    ctrl.setup() catch {
      err => outcomes.push(arn_refusal(err, "BoxTag"))
    }
    let _ = engine.cleanup_async_tasks(ctrl) catch {
      err => {
        outcomes.push(arn_refusal(err, "BoxTag"))
        []
      }
    }
    let _ = engine.list_tasks(driver, "later") catch {
      err => {
        outcomes.push(arn_refusal(err, "BoxTag"))
        []
      }
    }
    assert_eq(outcomes, ["refused", "refused", "refused"])
  })
}

///|
async test "a migration makes no task table named as a record, and leaves one that has such a name" {
  css_on_both("arn_migration", async fn(driver) {
    // Installed and migrated to: refused before a table is made.
    let engine = @migration.MigrationEngine::new()
    let named = arn_controller(driver, Some("BoxTag"), [])
    let installed = try
      engine.setup(named, options=@migration.SetupMigrationOptions::install())
    catch {
      err => arn_refusal(err, "BoxTag")
    } noraise {
      _ => "installed"
    }
    assert_eq((installed, arn_tables(driver)), ("refused", 0))
    let plain = arn_controller(driver, None, [])
    let _ = engine.setup(
      plain,
      options=@migration.SetupMigrationOptions::install(),
    )
    let before = arn_tables(driver)
    let migrated = try ctm_migrate(named, None) catch {
      err => arn_refusal(err, "BoxTag")
    } noraise {
      _ => "migrated"
    }
    assert_eq((migrated, arn_tables(driver)), ("refused", before))
  })
  // A database of an earlier release has such a table. Its schema can be mended.
  css_on_both("arn_mended", async fn(driver) {
    arn_controller(driver, None, []).setup()
    @migration.save_migration_manifest(
      driver,
      @migration.build_migration_manifest(arn_schema(Some("BoxTag"))),
      1L,
    )
    ltr_create_own_task_table(driver, name="BoxTag")
    for status in ["applied", "pending"] {
      let _ = driver.execute(
        "INSERT INTO \"BoxTag\" (\"status\", \"args\", \"freshness_key\") VALUES ('\{status}', '{}', '\{status}')",
        [],
      )
    }
    ctm_migrate(arn_controller(driver, Some("JobTasks"), []), None)
    let left = driver
      .query("SELECT \"status\" FROM \"BoxTag\"", [])
      .map(row => row.get("status").bind(@driver.SqlValue::as_text).unwrap())
    assert_eq(left, ["applied"])
  })
}
