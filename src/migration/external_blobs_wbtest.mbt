///|
/// How a migration ends to a model that does not declare the text `body` of `Doc` as
/// `ExternalBlobRef` any more. `Attachment`, which has such a text too and no rows, is not in the
/// new model.
///
/// It is tried while a row still refers to a content, and again when the row has a short text
/// instead. Then all contents that are not referred to are deleted, by a process of the new model.
async fn ebm_run(driver : &@driver.DatabaseDriver) -> String raise Error {
  let store = @storage.InMemoryBlobStore::new()
  let kept = (name : String) => {
    @core.Property::string(
      name,
      nullable=true,
      storage_mode=ExternalBlobRef(max_inline_bytes=8),
    )
  }
  let controller = fn(
    entities : Array[@core.Entity],
  ) -> @runtime.Controller raise Error {
    @runtime.Controller::new(
      @core.Schema::compile([@core.SchemaModule::new("ebm", entities~)]),
      driver,
      @kernel.Cap::mint(),
      blob_store=Some(store),
    )
  }
  let title = kept("title")
  let first = controller([
    @core.Entity::new("Doc", properties=[title, kept("body")]),
    @core.Entity::new("Attachment", properties=[kept("text")]),
  ])
  let second = controller([
    @core.Entity::new("Doc", properties=[
      title,
      @core.Property::string("body", nullable=true),
    ]),
  ])
  let engine = MigrationEngine::new()
  ignore(engine.setup(first, options=SetupMigrationOptions::install()))
  let writer = first.test_writer(@test_support.TestCap::mint())
  ignore(
    writer.create_fact(
      "Doc",
      Map([
        ("id", Text("d")),
        ("title", Text("a title that is long")),
        ("body", Text("a body that is long")),
      ]),
    ),
  )
  // The table that is dropped has had a reference.
  ignore(
    writer.create_fact(
      "Attachment",
      Map([("id", Text("a")), ("text", Text("a text that is long"))]),
    ),
  )
  ignore(writer.delete_fact("Attachment", Eq("id", Text("a"))))
  let migrate = async fn() -> String {
    try {
      let diff = engine.generate_migration_diff(second)
      ignore(
        engine.migrate(
          second,
          options=MigrationOptions::new(
            approved_diff=Some(
              approve_migration_diff(diff, exec_test_build_decisions(diff)),
            ),
          ),
        ),
      )
      "done"
    } catch {
      InvalidApprovedDiff(message~) =>
        "refused" +
        (if message.contains("'Doc.body' is no longer declared") {
          " for Doc.body"
        } else {
          ": " + message
        })
      err => @debug.to_string(err)
    }
  }
  let while_referred_to = migrate()
  ignore(
    writer.update_fact(
      "Doc",
      Eq("id", Text("d")),
      Map([("body", Text("short"))]),
    ),
  )
  let afterwards = migrate()
  let mut now_ms = 1000L
  for _ in 0..<4 {
    ignore(second.maintain_external_blobs(now_ms=Some(now_ms)))
    now_ms += 10_000_000L
  }
  "\{while_referred_to}, then \{afterwards}; \{store.len()} in the store"
}

///|
async test "external contents and migration: a column is not given up while rows refer to them in it" {
  inspect(
    mas_on_both("ebm", ebm_run),
    content="refused for Doc.body, then done; 1 in the store",
  )
}

///|
/// The queues that a migration makes the tables of, for a model that begins to declare them, are
/// noted where the contents outside the database are looked for before they are deleted. So are those
/// that are there already and are not noted, as an earlier version has made them, by the next
/// migration, whatever it is about. No engine is set up here.
async test "external contents and migration: the queues it makes are noted" {
  let told = mas_on_both("ebm_queues", async fn(driver) {
    let controller = (queues : Bool, titled : Bool) => {
      let config = @core.AsyncConfig::new(task_record_name="_AsyncTask_seen")
      @runtime.Controller::new(
        @core.Schema::compile([
          @core.SchemaModule::new(
            "ebm",
            entities=[
              @core.Entity::new(
                "Doc",
                properties=if titled {
                  [
                    @core.Property::string("name"),
                    @core.Property::string("title", nullable=true),
                  ]
                } else {
                  [@core.Property::string("name")]
                },
              ),
            ],
            dictionaries=if queues {
              [@core.RealDictionary::new("seen", String)]
            } else {
              []
            },
            outboxes=if queues {
              [
                @core.OutboxSpec::new(
                  name="docs",
                  topic="docs",
                  source_record="Doc",
                ),
              ]
            } else {
              []
            },
            computation_bindings=if queues {
              [
                @core.ComputationBinding::new(
                  id=Some("seen"),
                  target=Global("seen"),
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
        ]),
        driver,
        @kernel.Cap::mint(),
      )
    }
    ignore(
      MigrationEngine::new().setup(
        controller(false, false),
        options=SetupMigrationOptions::install(),
      ),
    )
    let noted = async fn() {
      driver
      .query(
        "SELECT DISTINCT \"table_name\" AS \"t\" FROM \"_ExternalBlobPlace_\" ORDER BY \"t\"",
        [],
      )
      .map(row => row.get("t").bind(@driver.SqlValue::as_text).unwrap_or("?"))
      .join(", ")
    }
    let made = "\{between_migrate(controller(true, false))}: \{noted()}"
    ignore(driver.execute("DELETE FROM \"_ExternalBlobPlace_\"", []))
    "\{made}\nthere already, \{between_migrate(controller(true, true))}: \{noted()}"
  })
  inspect(
    told,
    content=(
      #|accepted: _AsyncTask_seen, _Outbox_, _ScheduledTrigger_
      #|there already, accepted: _AsyncTask_seen, _Outbox_, _ScheduledTrigger_
    ),
  )
}
