// A migration takes the values of an asynchronous computation from `async_completion`, and queues
// no task. So it asks for neither the definition nor the callback, which who writes has to have.

///|
fn avg_schema(kind : String, version : Int32) -> @core.Schema raise Error {
  let asynchronous = Some(@core.AsyncConfig::new(task_record_name="Tk"))
  let note = if version == 1 {
    []
  } else {
    [
      @core.Property::string(
        "note",
        nullable=true,
        computation=Some(
          if kind == "custom" {
            Custom(
              @core.CustomComputationSpec::new(
                name="n",
                async_config=asynchronous,
              ),
            )
          } else {
            Transform(
              @core.TransformSpec::new(
                track=DataTrack(record_name="Row", attribute_query=["name"]),
                callback_name="n",
                async_config=asynchronous,
              ),
            )
          },
        ),
      ),
    ]
  }
  @core.Schema::compile([
    @core.SchemaModule::new("avg", entities=[
      @core.Entity::new(
        "Row",
        properties=[@core.Property::string("name"), ..note],
      ),
    ]),
  ])
}

///|
async test "async values given: a migration needs neither the definition nor the callback, and a write after it does" {
  for kind in ["custom", "transform"] {
    iskm_on_both("avg_\{kind}", async fn(db) {
      let engine = MigrationEngine::new()
      let first = @computations.new_controller(avg_schema(kind, 1), db)
      let _ = engine.setup(first, options=SetupMigrationOptions::install())
      let _ = first
        .test_writer(@test_support.TestCap::mint())
        .create_fact("Row", Map([("name", Text("a"))]))
      let second = @computations.new_controller(avg_schema(kind, 2), db)
      let diff = engine.generate_migration_diff(second)
      let approved = approve_migration_diff(
        diff,
        exec_test_build_decisions(diff),
      )
      let _ = engine.migrate(
        second,
        options=MigrationOptions::new(
          approved_diff=Some(approved),
          handlers=MigrationHandlers::new(
            async_completion=Map([
              ("default_async_handler", _ => Some(Text("given"))),
            ]),
          ),
        ),
      )
      let notes = db
        .query("SELECT \"note\" FROM \"Row\"", [])
        .map(r => r.get("note"))
      assert_eq(notes, [Some(Text("given"))])
      let said = try {
        second.setup()
        "accepted"
      } catch {
        err => @debug.to_string(err)
      }
      assert_true(said.contains("AsyncDefinition"), msg=said)
    })
  }
}
