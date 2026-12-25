///|
/// A task of an asynchronous computation has in its arguments what stands for a text outside the
/// database, and the row it was read from is deleted: how many texts the store has at each step. The
/// work on the texts is done by a process that has the engine of the tasks (`attached`), or by one
/// that has not, and whose model does not declare the computation. The tasks are in `table`. One of an earlier version is not noted in the database
/// (`earlier`), until the engine is set up again.
async fn blob_of_a_task(
  driver : &@driver.DatabaseDriver,
  attached : Bool,
  table : String,
  earlier~ : Bool = false,
) -> String raise Error {
  let store = @storage.InMemoryBlobStore::new()
  let config = @core.AsyncConfig::new(task_record_name=table)
  let model = (tasks : Bool) => {
    @core.Schema::compile([
      @core.SchemaModule::new(
        "blob_of_a_task",
        entities=[
          @core.Entity::new("Doc", properties=[
            @core.Property::string(
              "text",
              storage_mode=ExternalBlobRef(max_inline_bytes=8),
            ),
          ]),
          @core.Entity::new("Seen", properties=[@core.Property::string("name")]),
        ],
        computation_bindings=if tasks {
          [
            @core.ComputationBinding::new(
              id=Some("seen"),
              target=Entity("Seen"),
              spec=Custom(
                @core.CustomComputationSpec::new(
                  name="seen",
                  async_config=Some(config),
                ),
              ),
            ),
          ]
        } else {
          []
        },
      ),
    ])
  }
  let app = (tasks : Bool) => {
    @runtime.Controller::new(
      model(tasks),
      driver,
      @kernel.Cap::mint(),
      blob_store=Some(store),
    )
  }
  let before = app(false)
  before.setup()
  let writer = before.test_writer(@test_support.TestCap::mint())
  ignore(
    writer.create_fact(
      "Doc",
      Map([("id", Text("d")), ("text", Text("a text that is long"))]),
    ),
  )
  guard before.find_records("Doc")[0].get("text") is Some(Text(reference)) else {
    fail("the text of the row is no text")
  }
  let ctrl = app(true)
  let engine = @async_computations.AsyncComputationEngine::new()
  engine.register(
    @async_computations.AsyncComputationDef::new(
      "seen",
      Entity("Seen"),
      config~,
      skip_setup_init=Some(false),
      compute=(_ctx, _id) => {
        Async(args={ "text": Json::string(reference) }, freshness_key=None)
      },
      async_return=(_ctx, _args, _result) => {
        EntityRecords([Map([("name", Text("seen"))])])
      },
    ),
  )
  engine.attach(ctrl)
  ctrl.setup()
  if earlier {
    ignore(
      driver.execute(
        "DELETE FROM \"_ExternalBlobPlace_\" WHERE \"table_name\" = '\{table}'",
        [],
      ),
    )
  }
  let worker = if attached { ctrl } else { before }
  let seen : Array[String] = []
  let mut now_ms = 1000L
  let look = async fn(what : String) {
    let mut told = ""
    for _ in 0..<4 {
      let report = worker.maintain_external_blobs(now_ms=Some(now_ms))
      assert_true(report.errors.is_empty())
      told = if @debug.to_string(report).contains(
          "queue in the table '\{table}'",
        ) {
        " (the queue is not known)"
      } else {
        ""
      }
      now_ms += 10_000_000L
    }
    seen.push("\{what}: \{store.len()}\{told}")
  }
  look("written")
  ignore(writer.delete_fact("Doc", Eq("id", Text("d"))))
  look("deleted")
  let task = engine.list_tasks(driver, "seen")[0].id
  ignore(
    engine.complete_task_as_worker(driver, "seen", task, Json::string("done")),
  )
  look("worked on")
  ignore(engine.handle_async_return(ctrl, "seen", task))
  look("applied")
  if earlier {
    // This makes a task again, which refers to the text too.
    ctrl.setup()
    look("set up")
    ignore(driver.execute("UPDATE \"\{table}\" SET \"status\" = 'skipped'", []))
    look("skipped")
  }
  seen.join(", ")
}

///|
async test "an external content that a task refers to stays until the task is done" {
  let wanted = "written: 1, deleted: 1, worked on: 1, applied: 0"
  // The last is longer than PostgreSQL lets a name be, which cuts it: there it is refused.
  let long = "tasks_\{"of_the_application_".repeat(5)}"
  for table in ["_AsyncTask_seen", "TasksOfTheApp", long] {
    for attached in [true, false] {
      let sqlite = @driver.SqliteDriver::open_memory()
      assert_eq(blob_of_a_task(sqlite, attached, table), wanted)
      @driver.DatabaseDriver::close(sqlite)
    }
  }
  for table in ["_AsyncTask_seen", "TasksOfTheApp", long] {
    for attached in [true, false] {
      @driver.with_isolated_pg_db("blob_of_a_task", async fn(pg) {
        let end = blob_of_a_task(pg, attached, table) catch {
          err =>
            if @debug.to_string(err).contains("exceeds dialect max length") {
              "too long"
            } else {
              @debug.to_string(err)
            }
        }
        assert_eq(end, if table == long { "too long" } else { wanted })
      })
    }
  }
}

///|
/// The tables of the framework, and of its queues the columns that are noted as places where what
/// stands for an external content may be, and those that are not. A new table or a new column of a
/// queue changes this list: who adds it has to say whether it is such a place.
async test "external contents: which columns of the framework's tables may refer to them" {
  let config = @core.AsyncConfig::new(task_record_name="_AsyncTask_seen")
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "noted",
      entities=[
        @core.Entity::new("Seen", properties=[@core.Property::string("name")]),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("seen"),
          target=Entity("Seen"),
          spec=Custom(
            @core.CustomComputationSpec::new(
              name="seen",
              async_config=Some(config),
            ),
          ),
        ),
      ],
    ),
  ])
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let ctrl = @runtime.Controller::new(schema, driver, @kernel.Cap::mint())
  let engine = @async_computations.AsyncComputationEngine::new()
  engine.register(
    @async_computations.AsyncComputationDef::new(
      "seen",
      Entity("Seen"),
      config~,
      compute=(_ctx, _id) => Async(args=Json::null(), freshness_key=None),
      async_return=(_ctx, _args, _result) => EntityRecords([]),
    ),
  )
  engine.attach(ctrl)
  @async_computations.OutboxEngine::new(schema).attach(ctrl)
  @async_computations.ScheduledTriggerEngine::new(schema).attach(ctrl)
  ctrl.setup()
  let text = (row : @driver.SqlRow, name : String) => {
    row.get(name).bind(@driver.SqlValue::as_text).unwrap_or("?")
  }
  let noted : Map[String, String] = Map([])
  for row in driver.query("SELECT * FROM \"_ExternalBlobPlace_\"", []) {
    noted["\{text(row, "table_name")}.\{text(row, "column_name")}"] = text(
      row, "finished",
    )
  }
  let told : Array[String] = []
  for
    table in driver.query(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name LIKE '\\_%' ESCAPE '\\' ORDER BY name",
      [],
    ) {
    let table = text(table, "name")
    let others : Array[String] = []
    let places : Array[String] = []
    for column in driver.query("PRAGMA table_info(\"\{table}\")", []) {
      let column = text(column, "name")
      match noted.get("\{table}.\{column}") {
        Some(finished) => places.push("\{column} until \{finished}")
        None => others.push(column)
      }
    }
    told.push(
      if places.is_empty() {
        "\{table}: no queue"
      } else {
        "\{table}: \{places.join("; ")}\n  not \{others.join(", ")}"
      },
    )
  }
  // These are made by a migration, and have no queue.
  let of_migration = [
    "_MigrationLock_", "_MigrationManifest_", "_MigrationOpLog_", "_MigrationRunState_",
  ]
  for table in @core.framework_table_names {
    if !of_migration.contains(table) &&
      !told.iter().any(line => line.has_prefix("\{table}: ")) {
      told.push("\{table}: not made here")
    }
  }
  driver.close()
  inspect(
    told.join("\n"),
    content=(
      #|_AsyncTask_seen: args until applied,skipped; result until applied,skipped
      #|  not id, status, freshness_key, entity_name
      #|_DispatchIdempotency_: no queue
      #|_ExternalBlobPlace_: no queue
      #|_ExternalBlob_: no queue
      #|_InteractionEvent_: no queue
      #|_Outbox_: payload_json until acked; old_record_json until acked
      #|  not id, spec_name, topic, source_record, record_id, mutation_kind, interaction_name, subject_refs_json, status, attempts, max_retries, retry_backoff_ms, lease_timeout_ms, available_at_ms, lease_owner, lease_expires_at_ms, last_error, created_at_ms, updated_at_ms, acked_at_ms
      #|_RealDictionary_: no queue
      #|_ScheduledTrigger_: payload_json until fired,cancelled,stale_fence_skipped
      #|  not id, trigger_key, trigger_kind, spec_name, host_entity, record_id, generation_fence, due_at_ms, status, attempts, lease_owner, lease_expires_at_ms, last_error, dispatch_progress_json, created_at_ms, updated_at_ms, fired_at_ms
      #|_axiom_id_seq: no queue
    ),
  )
}

///|
/// The table of an earlier version is known by its columns, whatever its name is. Nothing that a task
/// may refer to is deleted, and the report says which table it is.
async test "external contents: a table of tasks that is not noted is told, whatever its name" {
  let ends : Array[String] = []
  for table in ["_AsyncTask_seen", "TasksOfTheApp"] {
    let sqlite = @driver.SqliteDriver::open_memory()
    ends.push(blob_of_a_task(sqlite, false, table, earlier=true))
    @driver.DatabaseDriver::close(sqlite)
  }
  let known = " (the queue is not known)"
  let wanted = "written: 1, deleted: 1\{known}, worked on: 1\{known}, applied: 1\{known}, set up: 1, skipped: 0"
  assert_eq(ends, [wanted, wanted])
  for table in ["_AsyncTask_seen", "TasksOfTheApp"] {
    @driver.with_isolated_pg_db("blob_of_an_earlier_task", async fn(pg) {
      ends.push(blob_of_a_task(pg, false, table, earlier=true))
    })
  }
  assert_eq(ends, [wanted, wanted, wanted, wanted])
}
