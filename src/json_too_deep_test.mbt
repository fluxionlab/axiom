// JSON of more arrays and objects in one another than the framework takes. What
// goes through it by calling itself ends the process, from 1200 levels on js:
// nothing told the application before. 256 are taken wherever JSON is handed
// over, and what was taken can be read back.

///|
/// `last` within `depth` arrays and objects, by turns. Without a call for each.
fn jtd_nested(depth : Int32, last : Json) -> Json {
  let mut value = last
  for i in 0..<depth {
    value = if i % 2 == 0 { [value] } else { Json::object(Map([("k", value)])) }
  }
  value
}

///|
fn jtd_text(depth : Int32) -> String {
  jtd_nested(depth, Json::null()).stringify()
}

///|
/// The arrays and objects of `jtd_nested` in one another.
fn jtd_depth(value : Json) -> Int32 {
  for value = value, depth = 0 {
    match value {
      [inner] | { "k": inner, .. } => continue inner, depth + 1
      _ => break depth
    }
  }
}

///|
/// One more than is taken; as many as are read; and as many as end a process, on
/// native too.
fn jtd_refused_depths() -> Array[Int32] {
  [257, 600, 100000]
}

///|
/// That `run` raises an error that tells what was wrong.
async fn jtd_refused(
  what : String,
  depth : Int32,
  run : async () -> Unit raise Error,
) -> Unit {
  let told = try {
    run()
    "taken"
  } catch {
    err => @debug.to_string(err)
  }
  if !told.contains("arrays and objects in one another") {
    // Without what follows: it may have the text in it.
    let told = told[:if told.length() < 200 { told.length() } else { 200 }]
    fail("\{what} of \{depth} levels: \{told}")
  }
}

///|
fn jtd_schema() -> @core.Schema raise Error {
  let interaction = fn(name : String, items : Array[@core.PayloadItem]) {
    @core.Interaction::public(
      name~,
      action=@core.Action::new(name, kind=Custom(name)),
      payload=Some(@core.Payload::new(items)),
    )
  }
  let zero = @core.DefaultValueSpec::literal(Json::number(0))
  @core.Schema::compile([
    @core.SchemaModule::new(
      "jtd",
      entities=[
        @core.Entity::new("Job", properties=[
          @core.Property::string("name", nullable=true),
          @core.Property::string("status", nullable=true),
          @core.Property::json("doc", nullable=true),
          @core.Property::json("answer", nullable=true),
          @core.Property::int("fence", default_value=Some(zero)),
        ]),
      ],
      dictionaries=[@core.RealDictionary::new("settings", Json)],
      interactions=[
        @core.Interaction::internal(
          name="Queue",
          action=@core.Action::new("Queue", kind=Custom("Queue")),
        ),
        interaction("Act", []),
        interaction("Send", [
          @core.PayloadItem::new("doc", Scalar(Json), required=false),
          @core.PayloadItem::new("note", Scalar(String), required=false),
        ]),
      ],
      external_processes=[
        @core.ExternalProcessSpec::new(
          name="rate",
          host_entity="Job",
          attempt_fence_property="fence",
          outbox_topic="rate",
          state_property=Some("status"),
          trigger_state=Some("queued"),
          co_owned_properties=["status"],
          on_completed=[
            @core.FieldPatchSpec::new(
              property="answer",
              expr=OutcomePath("answer"),
            ),
          ],
          on_failed=[
            @core.FieldPatchSpec::new(
              property="answer",
              expr=OutcomePath("reason"),
            ),
          ],
        ),
      ],
    ),
  ])
}

///|
/// A runtime with the job `j`, which waits to be rated.
async fn jtd_runtime(db : &@driver.DatabaseDriver) -> @axiom.ManagedRuntime {
  let rt = @axiom.new_managed_controller(
    jtd_schema(),
    db,
    clock=@runtime.ManualClock::new(initial_ms=1000L),
  )
  rt.setup()
  rt.controller.register_action("Send", (_w, _ctx) => ())
  rt.controller.register_action("Queue", async fn(w, _ctx) {
    ignore(w.create_fact("Job", Map([("id", rcl_text("j"))])))
    let row = @storage.MatchExp::And(
      Eq("id", rcl_text("j")),
      Eq("fence", Int(0L)),
    )
    ignore(w.update_fact("Job", row, Map([("status", rcl_text("queued"))])))
  })
  ignore(rt.dispatch_internal("Queue", @runtime.InteractionContext::new()))
  rt
}

///|
async fn jtd_act(
  rt : @axiom.ManagedRuntime,
  act : async (@runtime.ActionWriteContext) -> Unit raise Error,
) -> Unit raise Error {
  rt.controller.register_action("Act", async fn(w, _ctx) { act(w) })
  ignore(rt.dispatch("Act", @runtime.InteractionContext::new()))
}

///|
/// The JSON of the job `id` as the application gets it.
async fn jtd_doc(
  rt : @axiom.ManagedRuntime,
  id : String,
  property~ : String = "doc",
) -> Json raise Error {
  let job = rt.controller.find_one("Job", Eq("id", rcl_text(id))).unwrap()
  guard rt.encode_record_json("Job", job) is Object(fields) else {
    fail("no job")
  }
  fields.get(property).unwrap_or(Json::null())
}

///|
async test "too deep: what is written to a column, an entry or a payload" {
  wtw_on_both("jtd_written", async fn(db, on) {
    let rt = jtd_runtime(db)
    let j = @storage.MatchExp::Eq("id", rcl_text("j"))
    let writes : Array[
      (
        String,
        async (@runtime.ActionWriteContext, @driver.SqlValue) -> Unit raise Error,
      ),
    ] = [
      (
        "create_fact",
        async fn(w, doc) {
          ignore(
            w.create_fact("Job", Map([("id", rcl_text("a")), ("doc", doc)])),
          )
        },
      ),
      (
        "create_facts_batch",
        async fn(w, doc) {
          ignore(
            w.create_facts_batch("Job", [
              Map([("id", rcl_text("b")), ("doc", doc)]),
            ]),
          )
        },
      ),
      (
        "update_fact",
        async fn(w, doc) {
          ignore(w.update_fact("Job", j, Map([("doc", doc)])))
        },
      ),
      (
        "compare_and_set",
        async fn(w, doc) {
          let target = @storage.AtomicTarget::RecordField(
            entity="Job",
            record_id="j",
            property="doc",
          )
          let before = w.find_one("Job", j).unwrap().get("doc").unwrap()
          assert_true(w.atomic_compare_and_set(target, before, doc))
        },
      ),
      (
        "entry of the dictionary",
        async fn(w, doc) {
          ignore(w.atomic_compare_and_set(GlobalKey("settings"), Null, doc))
        },
      ),
    ]
    for write in writes {
      let (name, run) = write
      for depth in jtd_refused_depths() {
        let doc = rcl_text(jtd_text(depth))
        jtd_refused("\{on}, \{name}", depth, () => jtd_act(rt, w => run(w, doc)))
      }
    }
    assert_eq((on, rt.controller.count("Job")), (on, 1L))
    assert_eq((on, jtd_doc(rt, "j")), (on, Json::null()))
    let doc = rcl_text(jtd_text(256))
    for write in writes {
      jtd_act(rt, w => (write.1)(w, doc))
    }
    for id in ["a", "b", "j"] {
      assert_eq((on, id, jtd_depth(jtd_doc(rt, id))), (on, id, 256))
    }
    assert_true(rt.controller.get_global_value("settings") is Some(Text(_)))
    let send = async fn(item : String, depth : Int32) {
      ignore(
        rt.dispatch(
          "Send",
          @runtime.InteractionContext::new(
            payload=Map([(item, rcl_text(jtd_text(depth)))]),
          ),
        ),
      )
    }
    for depth in jtd_refused_depths() {
      jtd_refused("\{on}, payload", depth, () => send("doc", depth))
    }
    send("doc", 256)
    // Any text is a string, whatever could be read from it.
    send("note", 600)
  })
}

///|
async test "too deep: what is decoded, and a record that was read" {
  let rt = jtd_runtime(@driver.SqliteDriver::open_memory())
  let decode = fn(depth : Int32) raise {
    ignore(
      rt.controller.decode_entity_patch_json(
        "Job",
        Json::object(Map([("doc", jtd_nested(depth, Json::null()))])),
      ),
    )
  }
  for depth in [600, 100000] {
    jtd_refused("a patch", depth, () => decode(depth))
  }
  decode(256)
  // With the object of the record around it, it is given back as it was read.
  jtd_act(rt, async fn(w) {
    ignore(
      w.update_fact(
        "Job",
        Eq("id", rcl_text("j")),
        Map([("doc", rcl_text(jtd_text(256)))]),
      ),
    )
  })
  let patch = rt.controller.decode_entity_patch_json(
    "Job",
    Json::object(Map([("doc", jtd_doc(rt, "j"))])),
  )
  jtd_act(rt, async fn(w) {
    ignore(w.update_fact("Job", Eq("id", rcl_text("j")), patch))
  })
  assert_eq(jtd_depth(jtd_doc(rt, "j")), 256)
}

///|
async test "too deep: the answer of an external process" {
  wtw_on_both("jtd_answer", async fn(db, on) {
    let rt = jtd_runtime(db)
    let answer = async fn(name : String, depth : Int32) {
      let fields = Map([(name, jtd_nested(depth, Json::null()))])
      ignore(rt.settle_external_process("rate", "j", 1L, Completed(fields)))
    }
    for depth in jtd_refused_depths() {
      // Also where no declared patch reads it.
      jtd_refused("\{on}: answer", depth, () => answer("answer", depth))
      jtd_refused("\{on}: more", depth, () => answer("more", depth))
    }
    answer("answer", 256)
    assert_eq((on, jtd_depth(jtd_doc(rt, "j", property="answer"))), (on, 256))
    let command = fn(depth : Int32) raise {
      let command = @async_computations.ExternalProcessCommand::new(
        process_name="rate",
        host_entity="Job",
        record_id="j",
        attempt_fence=1L,
        input=jtd_nested(depth, Json::null()),
      )
      ignore(@axiom.parse_external_process_command(command.to_json()))
    }
    for depth in jtd_refused_depths() {
      jtd_refused("a command", depth, () => command(depth))
    }
    command(256)
  })
}

///|
/// Refused, neither would be learnt of: it is told without what is too deep.
async test "too deep: why a process failed or an action is rejected" {
  for depth in jtd_refused_depths() {
    let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    let rt = jtd_runtime(db)
    let why = jtd_nested(depth, Json::null())
    ignore(
      rt.settle_external_process(
        "rate",
        "j",
        1L,
        Failed(Map([("reason", why)])),
      ),
    )
    assert_eq(jtd_depth(jtd_doc(rt, "j", property="answer")), 256)
    let params : Map[String, Json]? = try {
      jtd_act(rt, w => {
        w.reject(code="no", message="no", params=Some(Map([("why", why)])))
      })
      None
    } catch {
      @runtime.RuntimeError::ActionRejected(code="no", params~, ..) => params
      _ => None
    }
    guard params is Some({ "why": told, .. }) else { fail("not rejected") }
    assert_eq(jtd_depth(told), 256)
  }
}

///|
async test "too deep: what a handler gives" {
  let result = Ref(Json::null())
  let rt = jtd_runtime(@driver.SqliteDriver::open_memory())
  let act = async fn() {
    rt.dispatch("Send", @runtime.InteractionContext::new())
  }
  rt.controller.register_post_commit("Send", _ctx => Some(result.val))
  for depth in jtd_refused_depths() {
    result.val = jtd_nested(depth, Json::null())
    guard act().side_effect_results is [{ outcome: Failed(why), .. }] else {
      fail("a result of \{depth} levels is taken")
    }
    assert_true(why.contains("arrays and objects in one another"))
  }
  result.val = jtd_nested(256, Json::null())
  guard act().side_effect_results is [{ outcome: Succeeded(Some(kept)), .. }] else {
    fail("a result of 256 levels is refused")
  }
  assert_eq(jtd_depth(kept), 256)
  rt.controller.register_after_dispatch("Send", _ctx => {
    Map([("more", result.val)])
  })
  for depth in jtd_refused_depths() {
    result.val = jtd_nested(depth, Json::null())
    jtd_refused("context", depth, () => ignore(act()))
    jtd_refused("context of a rerun", depth, () => {
      ignore(
        rt.controller.rerun_post_commit(
          "Send",
          @runtime.InteractionContext::new(),
          after_dispatch_context=Map([("more", result.val)]),
        ),
      )
    })
  }
  result.val = jtd_nested(256, Json::null())
  guard act().after_dispatch_context is { "more": kept, .. } else {
    fail("no context")
  }
  assert_eq(jtd_depth(kept), 256)
}

///|
/// What has no error to raise goes through any depth.
test "too deep: JSON in a schema, and its canonical text" {
  let depth = 100000
  let deep = jtd_nested(depth, Json::null())
  assert_true(@axiom.canonical_json_stringify(deep) == deep.stringify())
  assert_eq(jtd_depth(@core.JsonLiteral::new(deep).to_json()), depth)
}

///|
async test "too deep: what a task is given and what comes of it" {
  wtw_on_both("jtd_task", async fn(db, on) {
    let schema = @core.Schema::compile([
      @core.SchemaModule::new(
        "m",
        entities=[
          @core.Entity::new("Src", properties=[@core.Property::string("name")]),
        ],
        dictionaries=[@core.RealDictionary::new("g", @core.ScalarType::Int)],
        computation_bindings=[
          @core.ComputationBinding::new(
            id=Some("later"),
            target=Global("g"),
            spec=Custom(
              @core.CustomComputationSpec::new(
                name="later",
                async_config=Some(@core.AsyncConfig::new()),
              ),
            ),
          ),
        ],
      ),
    ])
    let ctrl = @runtime.Controller::new(
      schema,
      db,
      registry=@computations.builtin_computation_registry(schema),
    )
    let mut args = Json::null()
    let engine = @async_computations.AsyncComputationEngine::new()
    engine.register(
      @async_computations.AsyncComputationDef::new(
        "later",
        Global("g"),
        data_dep_sources=["Src"],
        compute=async fn(ctx, _handle) {
          if ctx.find_records("Src").is_empty() {
            Skip
          } else {
            Async(args~, freshness_key=None)
          }
        },
        async_return=fn(_ctx, _result, _args) { Value(Int(1L)) },
      ),
    )
    engine.attach(ctrl)
    ctrl.setup()
    let start = async fn(depth : Int32) {
      args = jtd_nested(depth, Json::null())
      ignore(
        ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact("Src", Map([("name", rcl_text("s"))])),
      )
    }
    for depth in jtd_refused_depths() {
      jtd_refused("\{on}: arguments", depth, () => start(depth))
    }
    assert_eq((on, engine.list_tasks(db, "later").length()), (on, 0))
    start(256)
    let task = engine.list_tasks(db, "later")[0]
    assert_eq((on, jtd_depth(task.args)), (on, 256))
    let complete = async fn(depth : Int32) {
      let result = jtd_nested(depth, Json::null())
      ignore(engine.complete_task_as_worker(db, "later", task.id, result))
    }
    for depth in jtd_refused_depths() {
      jtd_refused("\{on}: result", depth, () => complete(depth))
    }
    complete(256)
    ignore(engine.handle_async_return(ctrl, "later", task.id))
    let settled = engine.list_tasks(db, "later")[0]
    assert_eq((on, jtd_depth(settled.result.unwrap())), (on, 256))
    assert_eq((on, ctrl.get_global_value("g") is Some(Int(1L))), (on, true))
  })
}

///|
/// What a path reads out of a text without a declared kind: were it taken for
/// nothing, an event that comes again would be done again.
async test "too deep: a text a key is read out of" {
  let key = "payload.doc.key"
  let once = @core.IdempotencySpec::new(key)
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "keys",
      entities=[@core.Entity::new("Job", properties=[])],
      interactions=[
        @core.Interaction::public(
          name="Undeclared",
          action=@core.Action::new("Undeclared", kind=Custom("Undeclared")),
          idempotency=Some(once),
        ),
      ],
      event_sources=[
        @core.EventSource::new(
          "told",
          @core.interaction_event_entity_name,
          idempotency=Some(once),
        ),
      ],
    ),
  ])
  wtw_on_both("jtd_key", async fn(db, on) {
    let rt = @axiom.new_managed_controller(schema, db)
    rt.setup()
    rt.controller.register_action("Undeclared", (_w, _ctx) => ())
    let events = async fn() {
      rt.controller.count(@core.interaction_event_entity_name)
    }
    let told = fn(depth : Int32) {
      let doc : Json = {
        "key": "k",
        "more": jtd_nested(depth - 1, Json::null()),
      }
      @runtime.InteractionContext::new(
        payload=Map([("doc", rcl_text(doc.stringify()))]),
      )
    }
    let ways : Array[(String, async (Int32) -> Unit raise Error)] = [
      (
        "interaction",
        async fn(depth) { ignore(rt.dispatch("Undeclared", told(depth))) },
      ),
      (
        "event source",
        async fn(depth) {
          ignore(rt.controller.dispatch_event_source("told", told(depth)))
        },
      ),
    ]
    for way in ways {
      let (name, give) = way
      let before = events()
      for depth in [513, 100000] {
        jtd_refused("\{on}: \{name}", depth, () => give(depth))
      }
      assert_eq((on, name, events()), (on, name, before))
      // What is read is known when it comes again.
      give(512)
      give(512)
      assert_eq((on, name, events()), (on, name, before + 1L))
    }
  })
}

///|
async test "too deep: a handler that answers with it fails, and its entry ends as a dead letter" {
  wtw_on_both("jtd_worker", async fn(db, on) {
    let rt = jtd_runtime(db)
    let worker = rt.new_worker(
      config=@async_computations.ManagedWorkerConfig::new(worker_id="w"),
    )
    let mut asked = 0
    worker.register_external_process_handler("rate", _command => {
      asked += 1
      let depth = jtd_refused_depths()[asked % 3]
      Completed(Map([("answer", jtd_nested(depth, Json::null()))]))
    })
    let entries = rt.outbox.unwrap()
    let retries = entries.list_entries(db)[0].max_retries
    for round in 1..<=(retries + 1) {
      let report = worker.poll_outbox_once(
        now_ms=Some(1000L + round.to_int64() * 86400000L),
      )
      assert_eq((on, round, report.outbox_failed), (on, round, 1))
      let entry = entries.list_entries(db)[0]
      assert_eq((on, asked, entry.attempts), (on, round, round))
      assert_eq(
        (on, round, entry.status is DeadLetter),
        (on, round, round > retries),
      )
      assert_true(
        entry.last_error.unwrap().contains("arrays and objects in one another"),
      )
    }
  })
}
