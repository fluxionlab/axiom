///|
/// A task of an asynchronous computation has in its arguments what stands for a text outside the
/// database, and the row it was read from is deleted: how many texts the store has at each step.
async fn blob_of_a_task(driver : &@driver.DatabaseDriver) -> String raise Error {
  let store = @storage.InMemoryBlobStore::new()
  let config = @core.AsyncConfig::new(task_record_name="_AsyncTask_seen")
  let schema = @core.Schema::compile([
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
  let app = () => {
    @runtime.Controller::new(schema, driver, blob_store=Some(store))
  }
  let before = app()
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
  let ctrl = app()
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
  // The other queues are asked too.
  @async_computations.OutboxEngine::new(schema).attach(ctrl)
  @async_computations.ScheduledTriggerEngine::new(schema).attach(ctrl)
  ctrl.setup()
  let seen : Array[String] = []
  let mut now_ms = 1000L
  let look = async fn(what : String) {
    for _ in 0..<4 {
      let report = ctrl.maintain_external_blobs(now_ms=Some(now_ms))
      assert_true(report.errors.is_empty())
      now_ms += 10_000_000L
    }
    seen.push("\{what}: \{store.len()}")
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
  seen.join(", ")
}

///|
async test "an external content that a task refers to stays until the task is done" {
  let wanted = "written: 1, deleted: 1, worked on: 1, applied: 0"
  let sqlite = @driver.SqliteDriver::open_memory()
  assert_eq(blob_of_a_task(sqlite), wanted)
  @driver.DatabaseDriver::close(sqlite)
  @driver.with_isolated_pg_db("blob_of_a_task", async fn(pg) {
    assert_eq(blob_of_a_task(pg), wanted)
  })
}
