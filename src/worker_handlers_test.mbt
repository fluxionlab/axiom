// A program that lacks a handler it would need is told so at once. It is no failure of the row it
// would have come to: no row is claimed, no attempt is counted, nothing outside is called. Each
// program needs what it runs itself, not all that the schema leaves to applications.
//
// Every scenario runs on SQLite and on PostgreSQL.

///|
/// What can be left out: conditions, side effects, callbacks and actions by their name, the
/// handlers of a worker by that of their topic or process.
let wh_names : Array[String] = [
  "may_place", "tell", "label_of", "Ping", "made", "ship",
]

///|
fn wh_schema(
  target~ : Bool = true,
  process~ : Bool = true,
  task~ : Bool = false,
) -> @axiom.Schema raise {
  let patch = @axiom.FieldPatchSpec::new(
    property="state",
    expr=@axiom.FieldPatchExpr::literal(Json::string("done")),
  )
  let bindings = [
    @axiom.ComputationBinding::new(
      id=Some("label"),
      target=Property(record="Item", property="label"),
      spec=Transform(
        @axiom.TransformSpec::new(
          track=DataTrack(record_name="Item", attribute_query=["name"]),
          callback_name="label_of",
        ),
      ),
    ),
  ]
  if task {
    bindings.push(
      @axiom.ComputationBinding::new(
        id=Some("note"),
        target=Property(record="Item", property="note"),
        spec=Custom(
          @axiom.CustomComputationSpec::new(
            name="note",
            async_config=Some(@axiom.AsyncConfig::new()),
          ),
        ),
      ),
    )
  }
  @axiom.Schema::compile([
    @axiom.SchemaModule::new(
      "wh",
      entities=[
        @axiom.Entity::new("Order", properties=[
          @axiom.Property::string("state", nullable=true),
          @axiom.Property::timestamp("due", nullable=true),
        ]),
        @axiom.Entity::new("Job", properties=[
          @axiom.Property::int("fence", nullable=true),
          @axiom.Property::string("state", nullable=true),
        ]),
        @axiom.Entity::new("Item", properties=[
          @axiom.Property::string("name"),
          @axiom.Property::string("label", nullable=true),
          @axiom.Property::string("note", nullable=true),
        ]),
        @axiom.Entity::new("Ring", properties=[
          @axiom.Property::string("payload_json", nullable=true),
        ]),
      ],
      interactions=[
        @axiom.Interaction::new(
          name="Place",
          action=@axiom.Action::new("Place", kind=@axiom.ActionKind::Create),
          conditions=Some(
            @axiom.Conditions::single(
              @axiom.Condition::new("ok", handler_name=Some("may_place")),
            ),
          ),
        ),
        @axiom.Interaction::new(
          name="Expire",
          action=@axiom.Action::new("Expire", kind=@axiom.ActionKind::Update),
          visibility=Public,
        ),
        @axiom.Interaction::new(
          name="Ping",
          action=@axiom.Action::new("Ping", kind=@axiom.ActionKind::Create),
          visibility=Public,
          persistence=@axiom.EventPersistence::Ephemeral,
        ),
        @axiom.Interaction::new(
          name="ReadOrders",
          action=@axiom.Action::new("ReadOrders", kind=@axiom.ActionKind::Get),
          data=Some(@axiom.Data::new("Order")),
          visibility=Public,
        ),
      ],
      event_sources=[@axiom.EventSource::new("rang", "Ring")],
      side_effects=[
        @axiom.RecordMutationSideEffect::new(
          name="told",
          record_name="Order",
          handler_name="tell",
          mutation_types=[@axiom.MutationEventKind::Create],
        ),
      ],
      scheduled_triggers=[
        @axiom.ScheduledTriggerSpec::new(
          name="exp",
          host_entity="Order",
          due_at_property="due",
          target_interaction=if target { Some("Expire") } else { None },
          on_due_patches=if target { [] } else { [patch] },
        ),
      ],
      outboxes=[
        @axiom.OutboxSpec::new(name="o", topic="made", source_record="Order", mutation_types=[
          @axiom.MutationEventKind::Create,
        ]),
      ],
      external_processes=if process {
        [
          @axiom.ExternalProcessSpec::new(
            name="ship",
            host_entity="Job",
            attempt_fence_property="fence",
            outbox_topic="jobs",
            on_completed=[patch],
          ),
        ]
      } else {
        []
      },
      computation_bindings=bindings,
    ),
  ])
}

///|
/// One program, and what of it has been called.
priv struct WhProgram {
  db : &@axiom.DatabaseDriver
  rt : @axiom.ManagedRuntime
  callbacks : @axiom.ComputationCallbacks
  worker : @axiom.ManagedWorker
  tasks : @axiom.AsyncComputationEngine
  mut calls : Int32
}

///|
fn wh_text(value : String) -> @axiom.SqlValue {
  @axiom.SqlValue::Text(value)
}

///|
/// A program without the handlers of `lacks`, on a schema that `db` may hold already.
fn wh_program(
  db : &@axiom.DatabaseDriver,
  schema : @axiom.Schema,
  lacks~ : Array[String] = [],
) -> WhProgram raise {
  let callbacks = @axiom.ComputationCallbacks::new()
  let rt = @axiom.new_managed_controller(
    schema,
    db,
    clock=@axiom.ManualClock::new(initial_ms=5000L),
    callbacks=Some(callbacks),
  )
  let tasks = @axiom.AsyncComputationEngine::new()
  let program : WhProgram = {
    db,
    rt,
    callbacks,
    worker: rt.new_worker(),
    tasks,
    calls: 0,
  }
  rt.controller.register_action("Place", async fn(w, _) {
    program.calls += 1
    let _ = w.create_fact(
      "Order",
      Map([("id", wh_text("o1")), ("due", @axiom.SqlValue::Int(2000L))]),
    )
    let _ = w.create_fact("Job", Map([("id", wh_text("j1"))]))
    let _ = w.create_fact(
      "Item",
      Map([("id", wh_text("i1")), ("name", wh_text("a"))]),
    )
  })
  rt.controller.register_action("Expire", async fn(w, _) {
    program.calls += 1
    let _ = w.update_fact(
      "Order",
      @axiom.MatchExp::Eq("id", wh_text("o1")),
      Map([("state", wh_text("done"))]),
    )
  })
  if schema.resolved_bindings().iter().any(it => it.spec is Custom(_)) {
    tasks.register(
      @axiom.AsyncComputationDef::new(
        "note",
        Property(entity="Item", property="note"),
        data_dep_sources=["Item"],
        watched_properties=Map([("Item", ["name"])]),
        compute=(_ctx, _host) => Async(args=Json::null(), freshness_key=None),
        async_return=(_ctx, _result, _args) => {
          program.calls += 1
          Value(wh_text("noted"))
        },
      ),
    )
    tasks.attach(rt.controller)
  }
  for name in wh_names {
    if !lacks.contains(name) {
      program.add(name)
    }
  }
  program
}

///|
fn WhProgram::add(self : WhProgram, name : String) -> Unit raise {
  let schema = self.rt.controller.schema
  match name {
    "may_place" =>
      self.rt.controller.register_condition("may_place", _c => {
        self.calls += 1
        true
      })
    "tell" =>
      self.rt.controller.register_side_effect_handler("tell", (_c, _e) => {
        self.calls += 1
        None
      })
    "label_of" =>
      self.callbacks.register_transform_property("label_of", (_c, _r) => {
        self.calls += 1
        Some(wh_text("x"))
      })
    "Ping" => self.rt.controller.register_action("Ping", (_w, _c) => ())
    "made" => self.worker.register_outbox_handler("made", _e => self.calls += 1)
    "ship" =>
      if !schema.external_processes.is_empty() {
        self.worker.register_external_process_handler("ship", _c => {
          self.calls += 1
          Completed(Map([]))
        })
      }
    _ => fail("nothing is called \{name}")
  }
}

///|
/// All that a refused program must leave as it is.
async fn wh_state(db : &@axiom.DatabaseDriver) -> String {
  let out = StringBuilder()
  for
    sql in [
      "SELECT topic, status, attempts, lease_owner, lease_expires_at_ms, available_at_ms, last_error, updated_at_ms FROM \"_Outbox_\" ORDER BY id",
      "SELECT status, attempts, lease_owner, lease_expires_at_ms, due_at_ms, last_error, updated_at_ms FROM \"_ScheduledTrigger_\" ORDER BY id",
      "SELECT id, state FROM \"Order\" ORDER BY id", "SELECT id, state, fence FROM \"Job\" ORDER BY id",
      "SELECT id, label, note FROM \"Item\" ORDER BY id", "SELECT id FROM \"Ring\" ORDER BY id",
      "SELECT interaction_name FROM \"_InteractionEvent_\" ORDER BY id",
    ] {
    for row in db.query(sql, []) {
      out.write_string(@debug.to_string(row.values))
      out.write_string("\n")
    }
  }
  out.to_string()
}

///|
/// Runs `act` in a program that lacks each of `needs`, then all of them: it is refused by the name
/// of `entry` and theirs, and leaves everything as it was. Then the same program gets them, still
/// without what it does not need, and `act` is `done`.
async fn wh_check(
  label : String,
  entry : String,
  needs : Array[String],
  act : async (WhProgram) -> Unit,
  done : async (WhProgram) -> Bool,
  schema? : @axiom.Schema,
  placed~ : Bool = true,
) -> Unit raise Error {
  let schema = schema.unwrap_or_else(() => wh_schema())
  css_on_both("wh_" + label, async fn(db) {
    let app = wh_program(db, schema)
    app.rt.setup()
    if placed {
      let _ = app.rt.dispatch("Place", @axiom.InteractionContext::new())
    }
    let before = wh_state(db)
    for name in needs {
      let program = wh_program(db, schema, lacks=[name])
      let said = hn_said_later(() => act(program))
      hn_names("\{label} without \{name}", said, [entry, name])
      assert_eq(program.calls, 0)
      assert_eq(wh_state(db), before)
    }
    let program = wh_program(db, schema, lacks=wh_names)
    let said = hn_said_later(() => act(program))
    hn_names("\{label} without any", said, [entry, ..needs])
    for name in wh_names {
      if !needs.contains(name) && said.contains("\"\{name}\"") {
        fail("\{label}: '\{name}' is not needed, but named in: \{said}")
      }
    }
    assert_eq(program.calls, 0)
    assert_eq(wh_state(db), before)
    for name in needs {
      program.add(name)
    }
    act(program)
    assert_true(done(program), msg=wh_state(db))
  })
}

///|
let wh_dispatch_needs : Array[String] = [
  "may_place", "tell", "label_of", "Ping",
]

///|
async fn wh_order_done(program : WhProgram) -> Bool {
  program.rt.count(
    "Order",
    match_exp=@axiom.MatchExp::Eq("state", wh_text("done")),
  ) ==
  1L
}

///|
async fn wh_job_done(program : WhProgram) -> Bool {
  program.rt.count(
    "Job",
    match_exp=@axiom.MatchExp::Eq("state", wh_text("done")),
  ) ==
  1L
}

///|
async test "worker handlers: who dispatches needs all that a dispatch runs, and no handler of a worker" {
  wh_check(
    "dispatch",
    "dispatch",
    wh_dispatch_needs,
    async fn(p) {
      let _ = p.rt.dispatch("Place", @axiom.InteractionContext::new())
    },
    p => p.rt.count("Order") == 1L,
    placed=false,
  )
  wh_check(
    "business",
    "BusinessTransactionScope::dispatch",
    wh_dispatch_needs,
    async fn(p) {
      let _ = p.rt.controller.run_in_business_transaction(
        @axiom.BusinessTransactionOptions::new(name="b", isolation=Serializable),
        async fn(bt) { bt.dispatch("Place", @axiom.InteractionContext::new()) },
      )
    },
    p => p.rt.count("Order") == 1L,
    placed=false,
  )
  wh_check(
    "event",
    "dispatch_event_source",
    wh_dispatch_needs,
    async fn(p) {
      let _ = p.rt.controller.dispatch_event_source(
        "rang",
        @axiom.InteractionContext::new(),
      )
    },
    p => p.rt.count("Ring") == 1L,
    placed=false,
  )
}

///|
async test "worker handlers: who fires timers that dispatch needs all that a dispatch runs" {
  wh_check(
    "drain",
    "drain_due_triggers",
    wh_dispatch_needs,
    async fn(p) { let _ = @axiom.drain_due_triggers(p.rt.controller) },
    wh_order_done,
  )
  wh_check(
    "poll_triggers",
    "ManagedWorker::poll_triggers_once",
    wh_dispatch_needs,
    async fn(p) { let _ = p.worker.poll_triggers_once() },
    wh_order_done,
  )
}

///|
async test "worker handlers: who fires timers that only write needs what computes" {
  wh_check(
    "drain_patch",
    "drain_due_triggers",
    ["label_of"],
    async fn(p) { let _ = @axiom.drain_due_triggers(p.rt.controller) },
    wh_order_done,
    schema=wh_schema(target=false),
  )
}

///|
async test "worker handlers: who delivers needs the handlers of its topics, and what computes once it settles" {
  wh_check(
    "poll_outbox",
    "ManagedWorker::poll_outbox_once",
    ["made", "ship", "label_of"],
    async fn(p) { let _ = p.worker.poll_outbox_once() },
    async fn(p) { wh_job_done(p) && p.calls == 2 },
  )
  wh_check(
    "poll_topic",
    "ManagedWorker::poll_outbox_once",
    ["made"],
    async fn(p) { let _ = p.worker.poll_outbox_once() },
    p => p.calls == 1,
    schema=wh_schema(process=false),
  )
}

///|
async test "worker handlers: a tick asks for both halves before either begins" {
  wh_check(
    "tick",
    "ManagedWorker::tick_once",
    wh_names,
    async fn(p) { let _ = p.worker.tick_once() },
    async fn(p) { wh_order_done(p) && wh_job_done(p) },
  )
}

///|
async test "worker handlers: who settles a process needs what computes" {
  wh_check(
    "settle",
    "settle_external_process",
    ["label_of"],
    async fn(p) {
      let _ = @axiom.settle_external_process(
        p.rt.controller,
        "ship",
        "j1",
        1L,
        Completed(Map([])),
      )
    },
    wh_job_done,
  )
}

///|
async test "worker handlers: who erases, prunes or recomputes needs what computes" {
  wh_check(
    "erase",
    "erase_subject",
    ["label_of"],
    async fn(p) { let _ = p.rt.controller.erase_subject("User", "u1", Erase) },
    _p => true,
  )
  wh_check(
    "prune",
    "maintain_entity_retention",
    ["label_of"],
    async fn(p) { let _ = p.rt.controller.maintain_entity_retention() },
    _p => true,
  )
  wh_check(
    "recompute",
    "recompute_time_dependent",
    ["label_of"],
    async fn(p) { let _ = p.rt.controller.recompute_time_dependent() },
    _p => true,
  )
}

///|
async test "worker handlers: who applies the result of a task needs what computes" {
  wh_check(
    "task",
    "handle_async_return",
    ["label_of"],
    async fn(p) {
      let _ = p.tasks.complete_task_as_worker(p.db, "note", 1L, Json::null())
      let _ = p.tasks.handle_async_return(p.rt.controller, "note", 1L)
    },
    p => {
      p.rt.count(
        "Item",
        match_exp=@axiom.MatchExp::Eq("note", wh_text("noted")),
      ) ==
      1L
    },
    schema=wh_schema(task=true),
  )
}

///|
async test "worker handlers: an entry keeps its attempts when the handler of its topic dispatches in a program that cannot" {
  css_on_both("wh_nested", async fn(db) {
    let schema = wh_schema(process=false)
    let app = wh_program(db, schema)
    app.rt.setup()
    let _ = app.rt.dispatch("Place", @axiom.InteractionContext::new())
    let program = wh_program(db, schema, lacks=["may_place", "made"])
    let mut delivered = 0
    program.worker.register_outbox_handler("made", async fn(_e) {
      let _ = program.rt.dispatch("Expire", @axiom.InteractionContext::new())
      delivered += 1
    })
    for _ in 0..<10 {
      let said = hn_said_later(async fn() {
        let _ = program.worker.poll_outbox_once()
      })
      hn_names("nested", said, ["dispatch", "may_place"])
      let row = db.query(
          "SELECT status, attempts, lease_owner, last_error FROM \"_Outbox_\"",
          [],
        )[0]
      assert_eq(row.get("status"), Some(wh_text("pending")))
      assert_eq(row.get("attempts"), Some(@axiom.SqlValue::Int(0L)))
      assert_eq(row.get("lease_owner"), Some(@axiom.SqlValue::Null))
      assert_eq(row.get("last_error"), Some(@axiom.SqlValue::Null))
    }
    program.add("may_place")
    let report = program.worker.poll_outbox_once()
    assert_eq((report.outbox_acked, delivered), (1, 1))
  })
}

///|
async test "who only reads needs no handler at all" {
  css_on_both("wh_reads", async fn(db) {
    let schema = wh_schema()
    let app = wh_program(db, schema)
    app.rt.setup()
    let _ = app.rt.dispatch("Place", @axiom.InteractionContext::new())
    let reader = @axiom.new_managed_controller(schema, db)
    assert_eq(
      reader.dispatch("ReadOrders", @axiom.InteractionContext::new()).data.length(),
      1,
    )
    assert_eq(reader.find_records("Item").length(), 1)
    assert_eq(reader.count("Job"), 1L)
    // It has nothing to set up either: `setup` asks for all, whatever the mode.
    let said = hn_said_later(() => reader.setup(mode=Attach))
    hn_names("attach", said, ["setup", ..wh_dispatch_needs])
  })
}

///|
async test "worker handlers: a program without the definition of a task cannot queue it, and says so before it writes" {
  css_on_both("wh_no_engine", async fn(db) {
    let schema = wh_schema(task=true)
    let app = wh_program(db, schema)
    app.rt.setup()
    // With the definition, and with no one near who does the task, it dispatches.
    let _ = app.rt.dispatch("Place", @axiom.InteractionContext::new())
    assert_eq(app.tasks.list_tasks(db, "note").length(), 1)
    let before = wh_state(db)
    let callbacks = @axiom.ComputationCallbacks::new()
    callbacks.register_transform_property("label_of", (_c, _r) => None)
    let program = @axiom.new_managed_controller(
      schema,
      db,
      callbacks=Some(callbacks),
    )
    program.controller.register_condition("may_place", _c => true)
    program.controller.register_side_effect_handler("tell", (_c, _e) => None)
    program.controller.register_action("Ping", (_w, _c) => ())
    let mut calls = 0
    // The schema does not tell that `note` follows the name: only the definition does. Without it
    // the name would be written, and no task be queued, and nobody be told.
    program.controller.register_action("Expire", async fn(w, _c) {
      calls += 1
      let _ = w.update_fact(
        "Item",
        @axiom.MatchExp::All,
        Map([("name", wh_text("b"))]),
      )
    })
    for by_timer in [true, false, true] {
      let said = hn_said_later(async fn() {
        if by_timer {
          let _ = @axiom.drain_due_triggers(program.controller)
        } else {
          let _ = program.dispatch("Expire", @axiom.InteractionContext::new())
        }
      })
      assert_true(said.contains("AsyncDefinition"), msg=said)
      hn_names("no engine", said, ["note"])
      assert_eq(wh_state(db), before)
    }
    assert_eq(calls, 0)
  })
}

///|
/// The second handler, or the second timer, dispatches in a program that cannot. What the first has
/// done is committed, so the round tells it, and the next round raises.
async test "worker handlers: a round that ends at what the program cannot do tells what it has done" {
  css_on_both("wh_round", async fn(db) {
    let schema = wh_schema(process=false)
    let app = wh_program(db, schema)
    app.rt.setup()
    let writer = app.rt.controller.test_writer(@test_support.TestCap::mint())
    for id in ["o1", "o2"] {
      let _ = writer.create_fact(
        "Order",
        Map([("id", wh_text(id)), ("due", @axiom.SqlValue::Int(2000L))]),
      )
    }
    let cannot = @axiom.RuntimeError::HandlersMissing(needed_by="dispatch", missing=[])
    let program = wh_program(db, schema, lacks=["made"])
    let mut calls = 0
    program.worker.register_outbox_handler("made", _e => {
      calls += 1
      if calls > 1 {
        raise cannot
      }
    })
    program.rt.controller.register_action("Expire", (_w, _c) => {
      calls += 1
      if calls > 1 {
        raise cannot
      }
    })
    let left = async fn(table : String) {
      db
      .query(
        "SELECT status, attempts, lease_owner FROM \"\{table}\" WHERE status = 'pending'",
        [],
      )
      .map(row => {
        (row.get("status"), row.get("attempts"), row.get("lease_owner"))
      })
    }
    let untouched = [
      (
        Some(wh_text("pending")),
        Some(@axiom.SqlValue::Int(0L)),
        Some(@axiom.SqlValue::Null),
      ),
    ]
    let report = program.worker.poll_outbox_once()
    assert_eq((report.outbox_claimed, report.outbox_acked), (2, 1))
    assert_eq(report.outbox_failed, 0)
    assert_eq(report.outbox_errors.length(), 1)
    hn_names("outbox", report.outbox_errors[0], ["dispatch"])
    assert_eq(left("_Outbox_"), untouched)
    let said = hn_said_later(() => ignore(program.worker.poll_outbox_once()))
    hn_names("outbox again", said, ["dispatch"])
    assert_eq(left("_Outbox_"), untouched)
    calls = 0
    let report = program.worker.poll_triggers_once()
    match report.trigger_outcomes {
      [Fired(..), FailedRetry(attempts=0, error~, ..)] =>
        hn_names("timers", error, ["dispatch"])
      other => fail(@debug.to_string(other))
    }
    assert_eq(left("_ScheduledTrigger_"), untouched)
    let said = hn_said_later(() => ignore(program.worker.poll_triggers_once()))
    hn_names("timers again", said, ["dispatch"])
    assert_eq(left("_ScheduledTrigger_"), untouched)
  })
}
