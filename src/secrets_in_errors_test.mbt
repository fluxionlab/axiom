///|
/// Secret values of each kind a column can hold, and what tells them in a text.
let sie_row : Map[String, @driver.SqlValue] = Map([
  ("token", @driver.SqlValue::Text("TOK-SECRET-1")),
  ("pin", @driver.SqlValue::Int(918273645L)),
  (
    "doc",
    @driver.SqlValue::Text("{\"word\":\"DOC-SECRET-2\",\"list\":[564738291]}"),
  ),
  ("key", @driver.SqlValue::Bytes(b"KEY-SECRET-3")),
  ("amount", @driver.SqlValue::Decimal({ unscaled: 9876540, scale: 2, })),
])

///|
/// Which of them `text` tells; `-` for a text that is not there at all.
fn sie_told(text : String?) -> String {
  guard text is Some(text) else { return "-" }
  let told = [
      ("token", "TOK-SECRET-1"),
      ("pin", "918273645"),
      ("doc", "DOC-SECRET-2"),
      ("doc list", "564738291"),
      ("key", "KEY-SECRET-3"),
      ("key byte by byte", "0x4b"),
      ("token of a group", "TOK-SECRET-4"),
      ("pin of a group", "192837465"),
      ("amount of a group", "135791"),
      ("amount", "98765.4"),
      ("amount without its point", "987654"),
    ]
    .filter(one => text.contains(one.1))
    .map(one => one.0)
  if told.is_empty() {
    "nothing"
  } else {
    told.join(", ")
  }
}

///|
fn sie_secrets(sensitivity : @core.FieldSensitivity) -> Array[@core.Property] {
  [
    @core.Property::string("token", nullable=true, sensitivity~),
    @core.Property::int("pin", nullable=true, sensitivity~),
    @core.Property::json("doc", nullable=true, sensitivity~),
    @core.Property::bytes("key", nullable=true, sensitivity~),
    @core.Property::decimal(
      "amount",
      precision=10,
      scale=2,
      nullable=true,
      sensitivity~,
    ),
  ]
}

///|
fn sie_schema() -> @core.Schema raise {
  @core.Schema::compile([
    @core.SchemaModule::new(
      "sie",
      entities=[
        @core.Entity::new(
          "Vault",
          properties=[
            ..sie_secrets(
              SecretPii(subject_kind="Owner", subject_key_path="id"),
            ),
            @core.Property::string("label", nullable=true),
            @core.Property::string("phase", nullable=true),
            @core.Property::string("answer", nullable=true),
            @core.Property::int("due", nullable=true),
            @core.Property::int(
              "fence",
              default_value=Some(
                @core.DefaultValueSpec::literal(Json::number(0)),
              ),
            ),
            @core.Property::string("digest", nullable=true),
            @core.Property::string("seen", nullable=true),
          ],
        ),
        @core.Entity::new(
          "Temp",
          properties=[
            ..sie_secrets(Secret),
            @core.Property::string("group"),
            @core.Property::int("at"),
          ],
          retention=Some(
            Cap(
              partition_by=["group"],
              retain_latest=1,
              order_by=["at"],
              ttl=None,
            ),
          ),
        ),
      ],
      interactions=[
        @core.Interaction::internal(
          name="Start",
          action=@core.Action::new("Start", kind=Custom("Start")),
        ),
        @core.Interaction::internal(
          name="Due",
          action=@core.Action::new("Due", kind=Custom("Due")),
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("Vault.digest"),
          target=Property(record="Vault", property="digest"),
          spec=Custom(
            @core.CustomComputationSpec::new(
              name="digest",
              attribute_query=["token"],
              async_config=Some(@core.AsyncConfig::new()),
            ),
          ),
        ),
        @core.ComputationBinding::new(
          id=Some("Vault.seen"),
          target=Property(record="Vault", property="seen"),
          spec=RealTime(
            @core.RealTimeSpec::new(
              callback_name="seen",
              next_recompute_name=Some("seen"),
              attribute_query=["label"],
            ),
          ),
        ),
      ],
      outboxes=[
        @core.OutboxSpec::new(
          name="made",
          topic="made",
          source_record="Vault",
          mutation_types=[Create],
          payload_fields=["label"],
        ),
      ],
      scheduled_triggers=[
        @core.ScheduledTriggerSpec::new(
          name="due",
          host_entity="Vault",
          due_at_property="due",
          target_interaction=Some("Due"),
          payload_fields=["label"],
        ),
      ],
      external_processes=[
        @core.ExternalProcessSpec::new(
          name="ask",
          host_entity="Vault",
          attempt_fence_property="fence",
          outbox_topic="ask",
          state_property=Some("phase"),
          trigger_state=Some("asked"),
          co_owned_properties=["phase"],
          on_completed=[
            @core.FieldPatchSpec::new(
              property="answer",
              expr=OutcomePath("answer"),
            ),
          ],
        ),
      ],
    ),
  ])
}

///|
/// Refuses the commit with the text of all it is told.
priv struct SieRefusal {
  mut on : Bool
}

///|
impl @runtime.RuntimeHook for SieRefusal with fn on_setup(_s, _storage, _db) {
  ()
}

///|
impl @runtime.RuntimeHook for SieRefusal with fn before_commit(
  self,
  _tx,
  events,
) {
  if self.on {
    raise @runtime.RuntimeError::ActionFailed(
      interaction="hook",
      message=@debug.to_string(events),
    )
  }
}

///|
impl @runtime.RuntimeHook for SieRefusal with fn after_commit(_s, _id, _events) {
  ()
}

///|
impl @runtime.RuntimeHook for SieRefusal with fn on_async_scheduled(
  _s,
  _ctx,
  _id,
  _target,
  _host,
  _payload,
) {
  ()
}

///|
/// Fails with the text of the rows as they were.
priv struct SieErasure {
  _unused : Unit
}

///|
impl @runtime.PiiErasureHook for SieErasure with fn on_erase_subject_with_context(
  _self,
  _tx,
  ctx,
) {
  raise @runtime.RuntimeError::Unsupported(
    "erasure " + @debug.to_string(ctx.before_snapshots),
  )
}

///|
impl @runtime.PiiErasureHook for SieErasure with fn on_erase_subject(
  _self,
  _tx,
  _kind,
  _id,
  _mode,
) {
  0
}

///|
priv struct SieApp {
  ctrl : @runtime.Controller
  tasks : @async_computations.AsyncComputationEngine
  outbox : @async_computations.OutboxEngine
  triggers : @async_computations.ScheduledTriggerEngine
  processes : @async_computations.ExternalProcessEngine
  refusal : SieRefusal
  /// The callback that raises the text of all vaults: one of `compute`, `return` and `seen`,
  /// or `groups` for that of an aggregate of them.
  raising : Ref[String]
  clock : @runtime.ManualClock
  told : Array[String]
}

///|
async fn SieApp::new(db : &@driver.DatabaseDriver) -> SieApp {
  let schema = sie_schema()
  let clock = @runtime.ManualClock::new(initial_ms=1000L)
  let raising : Ref[String] = Ref("")
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_realtime_value("seen", async fn(
    ctx,
    now,
    _deps,
  ) raise @runtime.RuntimeError {
    if raising.val == "seen" {
      raise @runtime.RuntimeError::ActionFailed(
        interaction="seen",
        message=@debug.to_string(ctx.find_records("Vault")),
      )
    }
    if raising.val == "groups" {
      raise @runtime.RuntimeError::ActionFailed(
        interaction="groups",
        message=@debug.to_string(
          ctx.aggregate(
            "Temp",
            @storage.AggregateRequest::new(group_by=["group", "token"], metrics=[
              @storage.AggregateMetric::max("highest", "pin"),
              @storage.AggregateMetric::sum("all", "amount"),
            ]),
          ),
        ),
      )
    }
    @driver.SqlValue::Text(now.to_string())
  })
  callbacks.register_realtime_next("seen", (_ctx, now, _deps) => {
    Some(now + 100000L)
  })
  let ctrl = @computations.new_controller(
    schema,
    db,
    clock~,
    callbacks=Some(callbacks),
  )
  let tasks = @async_computations.AsyncComputationEngine::new()
  tasks.register(
    @async_computations.AsyncComputationDef::new(
      "Vault.digest",
      Property(entity="Vault", property="digest"),
      data_dep_sources=["Vault", "Vault.token"],
      watched_properties=Map([("Vault", ["token"])]),
      compute=async fn(ctx, _host) {
        if raising.val == "compute" {
          raise Failure::Failure(
            "compute " + @debug.to_string(ctx.find_records("Vault")),
          )
        }
        @async_computations.AsyncComputeOutcome::Async(
          args=Json::object(Map([])),
          freshness_key=None,
        )
      },
      async_return=async fn(ctx, _result, _args) {
        if raising.val == "return" {
          raise Failure::Failure(
            "return " + @debug.to_string(ctx.comp_ctx.find_records("Vault")),
          )
        }
        @async_computations.AsyncReturnApplyResult::Value(
          @driver.SqlValue::Text("d"),
        )
      },
    ),
  )
  tasks.attach(ctrl)
  let outbox = @async_computations.OutboxEngine::new(schema, clock~)
  outbox.attach(ctrl)
  let triggers = @async_computations.ScheduledTriggerEngine::new(schema, clock~)
  triggers.attach(ctrl)
  let processes = @async_computations.ExternalProcessEngine::new(schema, clock~)
  processes.attach(ctrl)
  let refusal : SieRefusal = { on: false, }
  ctrl.register_hook(refusal)
  ctrl.register_action("Start", async fn(w, _ctx) {
    ignore(
      w.update_fact(
        "Vault",
        And(Eq("id", Text("v1")), Eq("fence", Int(0L))),
        Map([("phase", @driver.SqlValue::Text("asked"))]),
      ),
    )
  })
  ctrl.setup()
  {
    ctrl,
    tasks,
    outbox,
    triggers,
    processes,
    refusal,
    raising,
    clock,
    told: [],
  }
}

///|
async fn SieApp::make(
  self : SieApp,
  entity : String,
  id : String,
  more~ : Array[(String, @driver.SqlValue)] = [],
) -> Unit {
  let row = sie_row.copy()
  row.set("id", Text(id))
  for field in more {
    row.set(field.0, field.1)
  }
  ignore(
    self.ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(entity, row),
  )
}

///|
/// Notes what the error of `run` tells. It has to come from where it was meant to, and to quote
/// a row: `label` is no secret.
async fn SieApp::tells(
  self : SieApp,
  what : String,
  from : String,
  run : async () -> Unit,
) -> Unit {
  let text : String? = try {
    run()
    None
  } catch {
    err => Some(@debug.to_string(err))
  }
  let whole = text is Some(text) &&
    text.contains(from) &&
    text.contains("PLAIN-LABEL")
  self.told.push(
    what +
    (if whole { ": " } else { " (" + text.unwrap_or("no error") + "): " }) +
    sie_told(text),
  )
}

///|
async test "secrets in errors: what an application raises in any entry point is told without them" {
  let actual = rcl_on_both("sie_entries", async fn(db) {
    let app = SieApp::new(db)
    let label = [("label", @driver.SqlValue::Text("PLAIN-LABEL"))]
    app.make("Vault", "v1", more=label)
    let task = app.tasks.list_tasks(db, "Vault.digest")[0].id
    ignore(
      app.tasks.complete_task_as_worker(
        db,
        "Vault.digest",
        task,
        Json::string("x"),
      ),
    )
    ignore(
      app.ctrl.dispatch_internal("Start", @runtime.InteractionContext::new()),
    )
    let deliver = async fn() {
      ignore(app.tasks.handle_async_return(app.ctrl, "Vault.digest", task))
    }
    // The callbacks, which read the rows themselves.
    app.raising.val = "return"
    app.tells("the result of a task", "return", deliver)
    app.raising.val = "compute"
    app.tells("a computation of a new row", "compute", () => {
      app.make("Vault", "v2", more=label)
    })
    app.raising.val = "seen"
    app.clock.advance(200000L)
    app.tells("a computation of the time", "seen", () => {
      ignore(app.ctrl.recompute_time_dependent())
    })
    // Values that nothing else has read.
    app.make("Temp", "t0", more=[
      ("group", Text("PLAIN-LABEL")),
      ("at", Int(0L)),
      ("token", Text("TOK-SECRET-4")),
      ("pin", Int(192837465L)),
      ("amount", Decimal({ unscaled: 135791, scale: 2, })),
    ])
    app.raising.val = "groups"
    app.tells("a computation that groups rows", "groups", () => {
      ignore(app.ctrl.recompute_time_dependent())
    })
    app.raising.val = ""
    // The hook, which is given what the transaction has written.
    app.refusal.on = true
    app.tells("a refused row", "hook", () => app.make("Vault", "v3", more=label))
    app.tells("a refused erasure", "hook", () => {
      ignore(app.ctrl.erase_subject("Owner", "v1", Erase))
    })
    app.refusal.on = false
    app.ctrl.register_pii_erasure_hook(SieErasure::{ _unused: (), })
    app.tells("a failed erasure", "erasure", () => {
      ignore(app.ctrl.erase_subject("Owner", "v1", Pseudonymize("x")))
    })
    for at in [1L, 2L, 3L] {
      app.make("Temp", "t\{at}", more=[
        ("group", Text("PLAIN-LABEL")),
        ("at", Int(at)),
      ])
    }
    app.refusal.on = true
    app.tells("a refused retention", "hook", () => {
      ignore(app.ctrl.maintain_entity_retention())
    })
    "\n" + app.told.join("\n")
  })
  assert_eq(
    actual,
    (
      #|
      #|the result of a task: nothing
      #|a computation of a new row: nothing
      #|a computation of the time: nothing
      #|a computation that groups rows: nothing
      #|a refused row: nothing
      #|a refused erasure: nothing
      #|a failed erasure: nothing
      #|a refused retention: nothing
    ),
  )
}

///|
/// Here the hook is given the changed row whole, as another hook asks for it.
async test "secrets in errors: a refused delivery and a refused settlement are told without them" {
  let actual = rcl_on_both("sie_settle", async fn(db) {
    let app = SieApp::new(db)
    app.make("Vault", "v1", more=[("label", Text("PLAIN-LABEL"))])
    let task = app.tasks.list_tasks(db, "Vault.digest")[0].id
    ignore(
      app.tasks.complete_task_as_worker(
        db,
        "Vault.digest",
        task,
        Json::string("x"),
      ),
    )
    ignore(
      app.ctrl.dispatch_internal("Start", @runtime.InteractionContext::new()),
    )
    app.refusal.on = true
    app.tells("a refused delivery", "hook", () => {
      ignore(app.tasks.handle_async_return(app.ctrl, "Vault.digest", task))
    })
    app.tells("a refused settlement", "hook", () => {
      ignore(
        app.processes.settle_external_process(
          app.ctrl,
          "ask",
          "v1",
          1L,
          Completed(Map([("answer", Json::string("PLAIN-LABEL"))])),
        ),
      )
    })
    "\n" + app.told.join("\n")
  })
  assert_eq(
    actual,
    (
      #|
      #|a refused delivery: nothing
      #|a refused settlement: nothing
    ),
  )
}

///|
/// An action reads a row the timer is not for, and a handler has its own ways to know a secret:
/// neither can be told from the row of the entry.
async test "secrets in errors: a stored failure says which error it was, not its text" {
  let actual = rcl_on_both("sie_stored", async fn(db) {
    let app = SieApp::new(db)
    app.make("Vault", "v1")
    app.ctrl.register_action("Due", async fn(w, _ctx) {
      let highest = w.aggregate(
        "Vault",
        @storage.AggregateRequest::new(metrics=[
          @storage.AggregateMetric::max("t", "token"),
          @storage.AggregateMetric::max("p", "pin"),
        ]),
      )
      let text = @debug.to_string(highest)
      w.reject(code=text, message=text)
    })
    ignore(
      app.ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact("Vault", Map([("id", Text("v2")), ("due", Int(500L))])),
    )
    ignore(app.triggers.drain_due_triggers(app.ctrl))
    let worker = @async_computations.ManagedWorker::new(
      app.ctrl,
      outbox=Some(app.outbox),
      triggers=Some(app.triggers),
      external_processes=Some(app.processes),
    )
    worker.ignore_topic("ask")
    worker.register_outbox_handler("made", _entry => {
      raise Failure::Failure(@debug.to_string(sie_row))
    })
    ignore(worker.poll_outbox_once())
    let stored : Array[(String, Int32, String?)] = [
      ..app.triggers
      .list_triggers(db)
      .filter(it => it.spec_name == "due")
      .map(it => ("timer", it.attempts, it.last_error)),
      ..app.outbox
      .list_entries(db)
      .map(it => ("message", it.attempts, it.last_error)),
    ]
    "\n" +
    stored
    .map(it => {
      let kind = match it.2.map(text => @json.parse(text)) {
        Some(Object(fields)) if fields.get("kind") is Some(String(kind)) =>
          match (fields.get("code"), fields.get("code_not_stored")) {
            (None, None) => kind
            (None, Some(True)) => kind + " with a code that is not stored"
            _ => kind + " with a code"
          }
        _ => "no kind"
      }
      "\{it.0}, \{it.1} failed: \{kind}, tells \{sie_told(it.2)}"
    })
    .join("\n")
  })
  assert_eq(
    actual,
    (
      #|
      #|timer, 1 failed: ActionRejected with a code that is not stored, tells nothing
      #|message, 1 failed: ApplicationError, tells nothing
      #|message, 1 failed: ApplicationError, tells nothing
    ),
  )
}

///|
/// The failure of an attempt is noted whether or not its row can be read. Where it is not, the
/// message is handed out again without end.
async test "secrets in errors: a failure is noted where the row cannot be read" {
  let actual = rcl_on_both("sie_unread", async fn(db) {
    let app = SieApp::new(db)
    app.make("Vault", "v1")
    let worker = @async_computations.ManagedWorker::new(
      app.ctrl,
      outbox=Some(app.outbox),
      triggers=Some(app.triggers),
      external_processes=Some(app.processes),
    )
    worker.ignore_topic("ask")
    worker.register_outbox_handler("made", async fn(_entry) {
      ignore(db.execute("ALTER TABLE \"Vault\" RENAME TO \"Gone\"", []))
      raise Failure::Failure("refused TOK-SECRET-1")
    })
    ignore(worker.poll_outbox_once()) catch {
      _ => ()
    }
    let entry = app.outbox.list_entries(db)[0]
    "\{@debug.to_string(entry.status)}, \{entry.attempts} failed, tells \{sie_told(entry.last_error)}"
  })
  assert_eq(actual, "Pending, 1 failed, tells nothing")
}

///|
/// The id of a record and the name of a business transaction are given while the application
/// runs, so they may be made of anything. What is declared in the schema is told as it is.
test "secrets in errors: an id and a name given at run time are told without them" {
  let given = "x7319x"
  let errors : Array[@runtime.RuntimeError] = [
    Storage(RecordNotFound(entity="Vault", id=given)),
    ConcurrencyConflict(
      kind=VersionConflict,
      entity="Vault",
      record_id=given,
      detail="",
    ),
    PostCommitRerun(
      code=UnknownRecordName,
      record_name=Some("Vault"),
      record_id=Some(given),
      business_transaction_name=None,
      message="",
    ),
    PostCommitRerun(
      code=InBusinessTransaction,
      record_name=Some("Vault"),
      record_id=None,
      business_transaction_name=Some(given),
      message="",
    ),
    BusinessTransactionBoundary(
      code=TransactionsUnsupported,
      business_transaction_name=Some(given),
      message="Vault",
    ),
    InsufficientIsolation(
      interaction="Vault",
      required=Serializable,
      actual=ReadCommitted,
      business_transaction_name=given,
    ),
    PostCommitRerun(
      code=UnknownRecordName,
      record_name=Some(given),
      record_id=None,
      business_transaction_name=None,
      message="Vault",
    ),
    TransactionRetryExhausted(
      operation="settle_external_process:Vault:" + given,
      attempts=1,
      isolation=Serializable,
      last_error="",
    ),
    AfterCommitFailed(operation="drain_due_triggers:Vault:" + given, failures=[]),
  ]
  for error in errors {
    let told = @debug.to_string(
      @runtime.sanitize_runtime_error(error, ["7319"]),
    )
    assert_true(told.contains("Vault"))
    assert_true(told.contains("x[REDACTED]x"))
    assert_false(told.contains("7319"))
  }
}

///|
/// The two databases and the two targets write a number each in its way, and an error has it in any
/// of them.
async test "a secret number is not told, as whoever writes it" {
  css_on_both("sie_numbers", async fn(db) {
    let schema = @core.Schema::compile([
      @core.SchemaModule::new(
        "sin",
        entities=[
          @core.Entity::new("Vault", properties=[
            @core.Property::float("amount", nullable=true, sensitivity=Secret),
            @core.Property::int("whole", nullable=true, sensitivity=Secret),
            @core.Property::decimal(
              "exact",
              precision=18,
              scale=4,
              nullable=true,
              sensitivity=Secret,
            ),
          ]),
        ],
        interactions=[
          @core.Interaction::new(
            name="Tell",
            visibility=Public,
            action=@core.Action::new("Tell"),
          ),
        ],
      ),
    ])
    let managed = @axiom.new_managed_controller(schema, db)
    let ctrl = managed.controller
    let as_text = Ref("")
    let column = Ref("")
    ctrl.register_action("Tell", async fn(ctx, _given) {
      guard ctx.find_one("Vault", All) is Some(vault) else { fail("no row") }
      let as_read = match vault.get(column.val) {
        Some(Float(amount) as value) =>
          "\{amount}|\{@debug.to_string(value)}|\{Json::number(amount).stringify()}"
        Some(Int(whole) as value) => "\{whole}|\{@debug.to_string(value)}"
        Some(Decimal(exact) as value) =>
          "\{exact.to_string()}|\{@debug.to_string(value)}"
        _ => fail("no number")
      }
      fail("<\{as_text.val}|\{as_read}>")
    })
    managed.setup()
    let writer = ctrl.test_writer(@test_support.TestCap::mint())
    let left = []
    let decimal = text => {
      @driver.SqlValue::Decimal(@core.DecimalValue::from_string(text))
    }
    let floats = [
      1.0e20,
      1.0e-7,
      1.5e300,
      1234567.0e10,
      0.1 + 0.2,
      123456789.125,
      1152921504606846976.0,
      1.0e15,
      1.0e16,
      5.0e-324,
      -2.5e-9,
    ].map(value => ("amount", @driver.SqlValue::Float(value)))
    let others = [
      ("whole", @driver.SqlValue::Int(9223372036854775001L)),
      ("whole", Int(-9007199254740993L)),
      ("exact", decimal("12345678901234.1500")),
      ("exact", decimal("10000000000000")),
      ("exact", decimal("-0.0750")),
    ]
    for one in [..floats, ..others] {
      let (name, value) = one
      column.val = name
      ignore(writer.delete_fact("Vault", All))
      ignore(writer.create_fact("Vault", Map([(name, value)])))
      as_text.val = match
        db.query("SELECT CAST(\"\{name}\" AS TEXT) AS t FROM \"Vault\"", [])[0].values.get(
          0,
        ) {
        Some(Text(text)) => text
        other => fail("\{@debug.to_string(other)}")
      }
      let told = try {
        ignore(ctrl.dispatch("Tell", @runtime.InteractionContext::new()))
        "none"
      } catch {
        ActionFailed(message~, ..) => message
        err => @debug.to_string(err)
      }
      let clean = told.replace_all(old="-[REDACTED]", new="[REDACTED]")
      let debug = match value {
        Float(_) => "Float([REDACTED])|[REDACTED]"
        Int(_) => "Int([REDACTED])"
        _ => "Decimal({ unscaled: [REDACTED], scale: 4 })"
      }
      if !clean.contains("<[REDACTED]|[REDACTED]|\{debug}>") {
        left.push(told)
      }
    }
    assert_eq(left.join("\n"), "")
  })
}
