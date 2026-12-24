///|
/// Once an attempt of an external process is over, its handler is not called for it again, also
/// where its entry in the outbox was not acknowledged and is handed out once more.

///|
priv struct SpnApp {
  managed : @axiom.ManagedRuntime
  worker : @axiom.ManagedWorker
  away : AtcAway
  db : &@driver.DatabaseDriver
  /// The attempts the handler was called for.
  calls : Array[Int64]
  mut answer : @async_computations.ExternalProcessOutcome
}

///|
async fn spn_app(
  db : &@driver.DatabaseDriver,
  raw~ : Bool = false,
) -> SpnApp raise Error {
  let to = state => {
    [
      @core.FieldPatchSpec::new(
        property="status",
        expr=Literal(@core.JsonLiteral::new(Json::string(state))),
      ),
    ]
  }
  let internal = name => {
    @core.Interaction::internal(
      name~,
      action=@core.Action::new(name, kind=Custom(name)),
    )
  }
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "spn_app",
      entities=[
        @core.Entity::new("Job", properties=[
          @core.Property::string("status", nullable=true),
          @core.Property::int(
            "fence",
            default_value=Some(@core.DefaultValueSpec::literal(Json::number(0))),
          ),
        ]),
        @core.Entity::new("Note", properties=[@core.Property::string("text")]),
      ],
      interactions=[
        internal("Create"),
        internal("Queue"),
        internal("Stop"),
        internal("Remove"),
        internal("Note"),
      ],
      external_processes=[
        @core.ExternalProcessSpec::new(
          name="pay",
          host_entity="Job",
          attempt_fence_property="fence",
          outbox_topic="pay",
          state_property=Some("status"),
          trigger_state=Some("queued"),
          co_owned_properties=["status"],
          timeout_ms=Some(1000L),
          on_started=to("running"),
          on_completed=to("paid"),
          on_failed=to("refused"),
          on_cancelled=to("cancelled"),
          on_expired=to("expired"),
        ),
      ],
      outboxes=[
        @core.OutboxSpec::new(
          name="notes",
          topic="notes",
          source_record="Note",
          mutation_types=[Create],
        ),
      ],
    ),
  ])
  let away : AtcAway = {
    acks: false,
    next_transaction: false,
    lock: false,
    unlock: false,
  }
  let managed = @axiom.new_managed_controller(
    schema,
    AtcDriver::{ inner: db, away, },
    clock=@runtime.ManualClock::new(initial_ms=1000L),
  )
  managed.setup()
  let set_status = (name, status) => {
    managed.controller.register_action(name, async fn(writer, ctx) {
      let fence = ctx.payload.get("fence").unwrap_or(Null)
      let _ = writer.update_fact(
        "Job",
        And(Eq("id", rcl_text("j")), Eq("fence", fence)),
        Map([("status", rcl_text(status))]),
      )
    })
  }
  managed.controller.register_action("Create", async fn(writer, _ctx) {
    let _ = writer.create_fact("Job", Map([("id", rcl_text("j"))]))
  })
  set_status("Queue", "queued")
  set_status("Stop", "stopped")
  managed.controller.register_action("Remove", async fn(writer, _ctx) {
    let _ = writer.delete_fact("Job", Eq("id", rcl_text("j")))
  })
  managed.controller.register_action("Note", async fn(writer, _ctx) {
    let _ = writer.create_fact("Note", Map([("text", rcl_text("n"))]))
  })
  let app : SpnApp = {
    managed,
    worker: managed.new_worker(
      config=@async_computations.ManagedWorkerConfig::new(worker_id="w"),
    ),
    away,
    db,
    calls: [],
    answer: Completed(Map([])),
  }
  // It refuses to do the same twice.
  let pay = fn(command : @async_computations.ExternalProcessCommand) raise {
    app.calls.push(command.attempt_fence)
    if app.calls.iter().filter(fence => fence == command.attempt_fence).count() >
      1 {
      fail("paid already")
    }
    app.answer
  }
  if raw {
    app.worker.register_outbox_handler("pay", async fn(entry) {
      let command = @async_computations.ExternalProcessCommand::from_outbox_entry(
        entry,
      )
      let _ = @async_computations.settle_external_process(
        managed.controller,
        command.process_name,
        command.record_id,
        command.attempt_fence,
        pay(command),
      )
    })
  } else {
    app.worker.register_external_process_handler("pay", command => pay(command))
  }
  // The next transaction after a note is the one of the entry that follows it.
  app.worker.register_outbox_handler("notes", _entry => {
    away.next_transaction = true
  })
  app.run("Create")
  app
}

///|
/// `fence` is the attempt the `Job` is at.
async fn SpnApp::run(
  self : SpnApp,
  name : String,
  fence~ : Int64 = 0L,
) -> Unit raise Error {
  let _ = self.managed.dispatch_internal(
    name,
    @runtime.InteractionContext::new(payload=Map([("fence", Int(fence))])),
  )
}

///|
/// A round of the worker, long after every lease of the ones before has expired.
async fn SpnApp::round(
  self : SpnApp,
  round : Int64,
  acks_fail~ : Bool = false,
) -> String raise Error {
  self.away.acks = acks_fail
  let report = self.worker.poll_outbox_once(
    now_ms=Some(1000L + round * 864000000L),
  )
  self.away.acks = false
  "acked \{report.outbox_acked} failed \{report.outbox_failed} errors \{report.outbox_errors.length()}"
}

///|
/// The attempts the handler was called for, the state of the `Job`, and the entries of the process.
async fn SpnApp::end(self : SpnApp) -> String raise Error {
  let jobs = self.managed.controller
    .find_records("Job")
    .map(job => job.get("status").bind(@driver.SqlValue::as_text).unwrap_or("-"))
  let entries = self.db
    .query(
      "SELECT \"status\" FROM \"_Outbox_\" WHERE \"topic\" = 'pay' ORDER BY \"id\"",
      [],
    )
    .map(row => row.get("status").bind(@driver.SqlValue::as_text).unwrap_or("-"))
  "called for \{self.calls.map(fence => fence.to_string()).join(",")}; job \{jobs.join(",")}; entries \{entries.join(",")}"
}

///|
/// `between` happens after the first call, whose entry could not be acknowledged.
async fn spn_again(
  db : &@driver.DatabaseDriver,
  answer : @async_computations.ExternalProcessOutcome,
  between~ : async (SpnApp) -> Unit = _app => (),
  raw~ : Bool = false,
) -> String raise Error {
  let app = spn_app(db, raw~)
  app.answer = answer
  app.run("Queue")
  let _ = app.round(0L, acks_fail=true)
  between(app)
  let _ = app.round(1L, acks_fail=true)
  for round in 2L..<=10L {
    let _ = app.round(round)
  }
  app.end()
}

///|
async test "settled process: not run again, whatever its answer was" {
  let mut actual = ""
  for
    one in (
      [
        ("completed", Completed(Map([]))),
        ("failed", Failed(Map([]))),
        ("cancelled", Cancelled),
        ("expired", Expired),
      ] : Array[(String, @async_computations.ExternalProcessOutcome)]) {
    let (name, answer) = one
    let told = rcl_on_both("spn_" + name, async fn(db) { spn_again(db, answer) })
    actual += "\{name}: \{told}\n"
  }
  assert_eq(
    actual,
    (
      #|completed: called for 1; job paid; entries acked
      #|failed: called for 1; job refused; entries acked
      #|cancelled: called for 1; job cancelled; entries acked
      #|expired: called for 1; job expired; entries acked
      #|
    ),
  )
}

///|
async test "settled process: not run again where it was ended by something else" {
  let cases : Array[(String, async (SpnApp) -> Unit)] = [
    (
      "timed out",
      async fn(app) {
        let _ = app.worker.poll_triggers_once(now_ms=Some(864000000L))
      },
    ),
    ("stopped", async fn(app) { app.run("Stop", fence=1L) }),
    (
      "replaced",
      async fn(app) {
        app.run("Stop", fence=1L)
        app.answer = Completed(Map([]))
        app.run("Queue", fence=1L)
      },
    ),
    ("removed", async fn(app) { app.run("Remove") }),
  ]
  let mut actual = ""
  for i, one in cases {
    let (name, between) = one
    let told = rcl_on_both("spn_else_\{i}", async fn(db) {
      spn_again(db, Started, between~)
    })
    actual += "\{name}: \{told}\n"
  }
  assert_eq(
    actual,
    (
      #|timed out: called for 1; job expired; entries acked
      #|stopped: called for 1; job stopped; entries acked
      #|replaced: called for 1,2; job paid; entries acked,acked
      #|removed: called for 1; job ; entries acked
      #|
    ),
  )
}

///|
async test "settled process: not run again by a handler of the topic either" {
  let actual = rcl_on_both("spn_raw", async fn(db) {
    spn_again(db, Completed(Map([])), raw=true)
  })
  assert_eq(actual, "called for 1; job paid; entries acked")
}

///|
/// Whether it is settled cannot be read: that is not taken for "it is not".
async test "settled process: not run while it cannot be read whether it is settled" {
  let actual = rcl_on_both("spn_unread", async fn(db) {
    let app = spn_app(db)
    app.run("Queue")
    let first = app.round(0L, acks_fail=true)
    app.run("Note")
    let unread = app.round(1L)
    let _ = db.execute(
      "UPDATE \"_RealDictionary_\" SET \"value_text\" = '1:who knows' WHERE \"key\" LIKE '%pay:j'",
      [],
    )
    let unknown = app.round(2L)
    "\{first}\n\{unread}\n\{unknown}\n\{app.end()}"
  })
  assert_eq(
    actual,
    (
      #|acked 0 failed 0 errors 1
      #|acked 1 failed 0 errors 1
      #|acked 0 failed 0 errors 1
      #|called for 1; job paid; entries leased
    ),
  )
}

///|
/// An entry that is done and one that was never run are both not acknowledged, and are told apart.
async test "told of a process: whether its handler was called" {
  let actual = rcl_on_both("spn_told", async fn(db) {
    let app = spn_app(db)
    app.run("Queue")
    app.run("Stop", fence=1L)
    app.away.acks = true
    let over = app.worker.poll_outbox_once(now_ms=Some(1000L))
    app.away.acks = false
    app.run("Queue", fence=1L)
    app.away.acks = true
    let done = app.worker.poll_outbox_once(now_ms=Some(1000L))
    app.away.acks = false
    "\{over.outbox_errors.join("\n")}\n\{done.outbox_errors.join("\n")}\n\{app.end()}"
  })
  assert_eq(
    actual,
    (
      #|outbox entry #1 (topic=pay) stays leased: its handler was not called in this round, as the attempt is over, but it was not acknowledged: Driver(ConnectionFailed("the database is away"))
      #|outbox entry #2 (topic=pay) stays leased: its handler is done, but it was not acknowledged: Driver(ConnectionFailed("the database is away"))
      #|called for 2; job paid; entries leased,leased
    ),
  )
}

///|
/// The row that cannot be read is named by its key, by the outbox and by the timer of the process.
/// Neither goes on, nor counts it as a failure; once the row is right again, both do.
async test "told of a process: which row cannot be read" {
  let actual = rcl_on_both("spn_which", async fn(db) {
    let app = spn_app(db)
    app.answer = Started
    app.run("Queue")
    let _ = app.round(0L, acks_fail=true)
    let told : Array[String] = []
    let set = async fn(value : String) {
      let _ = db.execute(
        "UPDATE \"_RealDictionary_\" SET \"value_text\" = '\{value}' WHERE \"key\" LIKE '%pay:j'",
        [],
      )
    }
    set("1:who knows")
    let now = 1000L + 864000000L
    let names_it = (error : String) => {
      error.contains(
        "the row of _RealDictionary_ with the key '__axiom_ep_settled__:pay:j'",
      )
    }
    for error in app.worker.poll_outbox_once(now_ms=Some(now)).outbox_errors {
      told.push("outbox, the row \{names_it(error)}")
    }
    for round in [now, now + 864000000L] {
      for
        one in app.worker.poll_triggers_once(now_ms=Some(round)).trigger_outcomes {
        told.push(
          if one is FailedRetry(attempts~, error~, ..) {
            "timer, attempts \{attempts}, the row \{names_it(error)}"
          } else {
            "timer: \{@debug.to_string(one)}"
          },
        )
      }
    }
    set("1:started")
    let _ = app.worker.poll_triggers_once(now_ms=Some(now + 2L * 864000000L))
    let _ = app.round(5L)
    "\{told.join("\n")}\n\{app.end()}"
  })
  assert_eq(
    actual,
    (
      #|outbox, the row true
      #|timer, attempts 0, the row true
      #|timer, attempts 0, the row true
      #|called for 1; job expired; entries acked
    ),
  )
}

///|
/// It is the fence of the attempt that lets it be settled once.
async test "settled process: it neither looks for an idempotency key nor leaves one" {
  let told = rcl_on_both("spn_key", async fn(db) {
    let end = spn_again(db, Completed(Map([])))
    let kept = db.query("SELECT * FROM \"_DispatchIdempotency_\"", [])
    "\{end}; kept \{kept.length()}"
  })
  assert_eq(told, "called for 1; job paid; entries acked; kept 0")
}
