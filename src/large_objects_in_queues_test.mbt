// Large objects that an entry of a queue refers to, and who does the work on them: it may be a
// process that has not attached the engine of the queue, or whose model does not declare it.
// What is used here is in `large_objects_test.mbt`.

///|
/// `Doc` and `Letter` as they are in `lob_schema`, and no queue.
fn lob_schema_without_queues() -> @core.Schema raise Error {
  @core.Schema::compile([
    @core.SchemaModule::new("lob", entities=[
      @core.Entity::new("Person", properties=[@core.Property::string("name")]),
      @core.Entity::new("Part", properties=[
        lob_away("text"),
        @core.Property::int("due_at", nullable=true),
      ]),
      @core.Entity::new("Letter", properties=[
        @core.Property::string("about"),
        lob_away("text", sensitivity=lob_of_person),
      ]),
    ]),
  ])
}

///|
/// Several rounds of the work on the contents.
async fn lob_rounds(ctrl : @runtime.Controller, store : LobStore) -> Unit {
  for _ in 0..<5 {
    store.now += 10_000_000L
    let report = ctrl.maintain_external_blobs(now_ms=Some(store.now))
    guard report.errors.is_empty() else {
      fail(@debug.to_string(report.errors))
    }
  }
}

///|
/// How many contents the store still has when no row refers to them any more, and an entry of one
/// queue does; and then, when that entry is finished. The work is done by a process of its own.
async test "in a queue: who works on the contents need not know the queue" {
  let ways : Array[(String, (@runtime.Controller) -> Unit raise Error, Bool)] = [
    (
      "both engines",
      ctrl => {
        @axiom.OutboxEngine::new(ctrl.schema).attach(ctrl)
        @axiom.ScheduledTriggerEngine::new(ctrl.schema).attach(ctrl)
      },
      true,
    ),
    (
      "the outbox alone",
      ctrl => @axiom.OutboxEngine::new(ctrl.schema).attach(ctrl),
      true,
    ),
    (
      "the triggers alone",
      ctrl => @axiom.ScheduledTriggerEngine::new(ctrl.schema).attach(ctrl),
      true,
    ),
    ("no engine", _ctrl => (), true),
    ("a model without queues", _ctrl => (), false),
  ]
  let told : Array[String] = []
  for way in ways {
    let (name, attach, declared) = way
    for
      queue in [
        ("_Outbox_", "_ScheduledTrigger_", "acked"),
        ("_ScheduledTrigger_", "_Outbox_", "fired"),
      ] {
      let (table, other, finished) = queue
      let end = rcl_on_both("lob_known_\{told.length()}", async fn(db) {
        let store = LobStore::new()
        let (writer, _) = lob_with_queues(db, store)
        writer.setup()
        lob_write(writer, db, lob_letter)
        lob_rounds(writer, store)
        ignore(db.execute("DELETE FROM \"\{other}\"", []))
        // One that is pending would be cancelled together with its host.
        ignore(db.execute("UPDATE \"\{table}\" SET \"status\" = 'leased'", []))
        let schema = if declared {
          lob_schema()
        } else {
          lob_schema_without_queues()
        }
        let ctrl = lob_app(schema, db, store)
        attach(ctrl)
        lob_write(ctrl, db, t => {
          t.delete("Part", "a")
          t.delete("Letter", "l")
        })
        lob_rounds(ctrl, store)
        let while_queued = store.kept.length()
        ignore(
          db.execute("UPDATE \"\{table}\" SET \"status\" = '\{finished}'", []),
        )
        lob_rounds(ctrl, store)
        "\{while_queued}, then \{store.kept.length()}"
      })
      told.push("\{name}, in \{table}: \{end}")
    }
  }
  inspect(
    told.join("\n"),
    content=(
      #|both engines, in _Outbox_: 1, then 0
      #|both engines, in _ScheduledTrigger_: 1, then 0
      #|the outbox alone, in _Outbox_: 1, then 0
      #|the outbox alone, in _ScheduledTrigger_: 1, then 0
      #|the triggers alone, in _Outbox_: 1, then 0
      #|the triggers alone, in _ScheduledTrigger_: 1, then 0
      #|no engine, in _Outbox_: 1, then 0
      #|no engine, in _ScheduledTrigger_: 1, then 0
      #|a model without queues, in _Outbox_: 1, then 0
      #|a model without queues, in _ScheduledTrigger_: 1, then 0
    ),
  )
}

///|
/// An erasure deletes what no other row refers to, whatever is in a queue, and says what is left.
/// It is so in a process without the engines too.
async test "in a queue: an erasure does not wait for it, and tells what is left" {
  inspect(
    rcl_on_both("lob_known_erased", async fn(db) {
      let store = LobStore::new()
      let (writer, _) = lob_with_queues(db, store)
      writer.setup()
      lob_write(writer, db, lob_letter)
      lob_rounds(writer, store)
      let ctrl = lob_app(lob_schema(), db, store)
      lob_write(ctrl, db, t => t.delete("Part", "a"))
      store.away = true
      let report = ctrl.erase_subject("Person", "p", Erase)
      let told = "\{report.external_blobs_left} left, \{report.post_commit_failures.length()} failure, \{store.kept.length()} in the store"
      store.away = false
      lob_rounds(ctrl, store)
      "\{told}, then \{store.kept.length()}"
    }),
    content="1 left, 1 failure, 1 in the store, then 0",
  )
}
