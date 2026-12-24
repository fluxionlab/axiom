// A computation of several columns of a record is run whenever one of a single column is.
//
// Every scenario runs on SQLite and on PostgreSQL.

///|
/// The same computation on one column of `Host` and on two.
let scr_targets : Array[@core.BindingTarget] = [
  Property(record="Host", property="one"),
  Properties(record="Host", properties=["one", "two"]),
]

///|
fn scr_schema(
  target : @core.BindingTarget,
  spec : @core.CustomComputationSpec,
) -> @core.Schema raise @core.SchemaError {
  @core.Schema::compile([
    @core.SchemaModule::new(
      "scr",
      entities=[
        @core.Entity::new("Host", properties=[
          @core.Property::string("text"),
          @core.Property::string("other", nullable=true),
          @core.Property::string("one", nullable=true),
          @core.Property::string("two", nullable=true),
        ]),
        @core.Entity::new("Src", properties=[@core.Property::string("name")]),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("made"),
          target~,
          spec=Custom(spec),
        ),
      ],
    ),
  ])
}

///|
fn scr_dep_on_src() -> @core.DataDepSpec {
  @core.DataDepSpec::new(
    "src",
    RecordDep(record_name="Src", attribute_query=["name"], match_exp=None),
  )
}

///|
/// Makes two hosts, then changes what the computation goes by and what it does not; after each
/// step, what `log` was given.
async fn scr_story(
  ctrl : @runtime.Controller,
  log : Array[String],
) -> Array[String] raise Error {
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  let said = []
  let say = (step : String) => {
    log.sort()
    said.push("\{step}: \{log.join(" ")}")
    log.clear()
  }
  for id in ["h1", "h2"] {
    let _ = writer.create_fact(
      "Host",
      Map([("id", css_text(id)), ("text", css_text("a"))]),
    )
  }
  say("hosts made")
  let _ = writer.update_fact(
    "Host",
    Eq("id", css_text("h1")),
    Map([("text", css_text("b"))]),
  )
  say("text changed")
  let _ = writer.update_fact(
    "Host",
    Eq("id", css_text("h1")),
    Map([("other", css_text("b"))]),
  )
  say("other changed")
  let _ = writer.create_fact("Src", Map([("name", css_text("n"))]))
  say("source made")
  said
}

///|
/// The story of the computation on one column and on two, on both databases: all the same.
async fn scr_same_story(
  name : String,
  expected : Array[String],
  run : async (&@driver.DatabaseDriver, @core.BindingTarget) -> Array[String],
) -> Unit raise Error {
  for target in scr_targets {
    css_on_both(name, async fn(db) {
      assert_eq((target, run(db, target)), (target, expected))
    })
  }
}

///|
async fn scr_custom(
  db : &@driver.DatabaseDriver,
  target : @core.BindingTarget,
  spec : @core.CustomComputationSpec,
  handlers : (Array[String]) -> @computations.CustomComputationHandlers,
) -> Array[String] raise Error {
  let schema = scr_schema(target, spec)
  let log = []
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_custom_handlers("made", handlers(log))
  let ctrl = @runtime.Controller::new(
    schema,
    db,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(callbacks),
    ),
  )
  ctrl.setup()
  scr_story(ctrl, log)
}

///|
fn scr_made(host : String?, log : Array[String]) -> @runtime.ComputationOutput {
  log.push(host.unwrap_or("-"))
  RecordPatch(Map([("one", css_text("run"))]))
}

///|
async test "a custom computation of several columns follows its host and its sources" {
  scr_same_story(
    "scr_custom",
    [
      "hosts made: h1 h2", "text changed: h1", "other changed: ", "source made: h1 h2",
    ],
    async fn(db, target) {
      scr_custom(
        db,
        target,
        @core.CustomComputationSpec::new(
          name="made",
          attribute_query=["text"],
          data_deps=[scr_dep_on_src()],
        ),
        log => {
          @computations.CustomComputationHandlers::new(
            compute_full=Some((_ctx, host, _deps) => scr_made(host, log)),
          )
        },
      )
    },
  )
}

///|
async test "a custom computation of several columns runs for the hosts its resolver names" {
  scr_same_story(
    "scr_resolver",
    [
      "hosts made: h1 h1 h2", "text changed: h1", "other changed: ", "source made: h1",
    ],
    async fn(db, target) {
      scr_custom(
        db,
        target,
        @core.CustomComputationSpec::new(
          name="made",
          attribute_query=["text"],
          data_deps=[scr_dep_on_src()],
        ),
        log => {
          @computations.CustomComputationHandlers::new(
            compute_full=Some((_ctx, host, _deps) => scr_made(host, log)),
            resolve_target_ids=Some((_ctx, _event) => ["h1"]),
          )
        },
      )
    },
  )
}

///|
async test "a custom computation of several columns applies its events" {
  scr_same_story(
    "scr_events",
    ["hosts made: ", "text changed: ", "other changed: ", "source made: h2"],
    async fn(db, target) {
      scr_custom(
        db,
        target,
        @core.CustomComputationSpec::new(name="made", event_deps=[
          @core.EventDepSpec::new("src", "Src"),
        ]),
        log => {
          @computations.CustomComputationHandlers::new(
            apply_event=Some((_ctx, _event, host, _last) => scr_made(host, log)),
            resolve_target_ids=Some((_ctx, _event) => ["h2"]),
          )
        },
      )
    },
  )
}

///|
fn scr_async_target(
  target : @core.BindingTarget,
) -> @runtime.ComputationTarget raise Error {
  match target {
    Property(record~, property~) => Property(entity=record, property~)
    Properties(record~, properties~) => Properties(record~, properties~)
    other => fail(@debug.to_string(other))
  }
}

///|
async fn scr_async(
  db : &@driver.DatabaseDriver,
  target : @core.BindingTarget,
  log : Array[String],
  data_deps~ : Array[@core.DataDepSpec] = [],
  event_deps~ : Array[@core.EventDepSpec] = [],
  sources~ : Array[String] = ["Host", "Src"],
) -> (@runtime.Controller, @async_computations.AsyncComputationEngine) raise Error {
  let schema = scr_schema(
    target,
    @core.CustomComputationSpec::new(
      name="made",
      data_deps~,
      event_deps~,
      async_config=Some(@core.AsyncConfig::new()),
    ),
  )
  let ctrl = @runtime.Controller::new(
    schema,
    db,
    registry=@computations.builtin_computation_registry(schema),
  )
  let engine = @async_computations.AsyncComputationEngine::new()
  engine.register(
    @async_computations.AsyncComputationDef::new(
      "made",
      scr_async_target(target),
      data_dep_sources=sources,
      watched_properties=Map([("Host", ["text"])]),
      compute=(_ctx, host) => {
        log.push(host.unwrap_or("-"))
        Async(args=Json::null(), freshness_key=None)
      },
      async_return=async fn(rctx, _result, _args) {
        rctx.comp_ctx.update_owned_property(
          "Host",
          rctx.host_id.unwrap(),
          "one",
          css_text("made"),
          [],
        )
        Mutations
      },
    ),
  )
  engine.attach(ctrl)
  ctrl.setup()
  (ctrl, engine)
}

///|
async test "an asynchronous computation of several columns follows its host and its sources" {
  scr_same_story(
    "scr_async",
    [
      "hosts made: h1 h2", "text changed: h1", "other changed: ", "source made: h1 h2",
    ],
    async fn(db, target) {
      let log = []
      let (ctrl, _) = scr_async(db, target, log)
      scr_story(ctrl, log)
    },
  )
}

///|
async test "an asynchronous computation that names no sources follows those its binding declares" {
  scr_same_story(
    "scr_async_declared",
    [
      "hosts made: h1 h2", "text changed: h1", "other changed: ", "source made: h1 h2",
    ],
    async fn(db, target) {
      let log = []
      let (ctrl, _) = scr_async(db, target, log, sources=[], data_deps=[
        scr_dep_on_src(),
        @core.DataDepSpec::new("text", PropertyDep(property_path="text")),
      ])
      scr_story(ctrl, log)
    },
  )
}

///|
/// A binding that declares events alone does not say which records the tasks follow, so a definition
/// that does not say it either is refused before anything runs. One that says it is taken.
async test "an asynchronous computation whose sources nobody names is refused at setup" {
  for target in scr_targets {
    css_on_both("scr_async_unnamed", async fn(db) {
      let event_deps = [@core.EventDepSpec::new("src", "Src")]
      let refused = try {
        let _ = scr_async(db, target, [], sources=[], event_deps~)
        "nothing"
      } catch {
        @runtime.RuntimeError::Unsupported(message) => message
        err => raise err
      } noraise {
        text => text
      }
      assert_true(refused.contains("names no data_dep_sources"))
      let _ = scr_async(db, target, [], sources=["Src"], event_deps~)
    })
  }
}

///|
async test "a task of several columns is applied without another, and goes with its host" {
  for target in scr_targets {
    css_on_both("scr_task", async fn(db) {
      let log = []
      let (ctrl, engine) = scr_async(db, target, log)
      let writer = ctrl.test_writer(@test_support.TestCap::mint())
      let ids = async fn() raise Error {
        engine
        .list_tasks(db, "made")
        .map(task => {
          task.host_record_id.unwrap_or("-") +
          " " +
          @debug.to_string(task.status)
        })
      }
      for id in ["h1", "h2"] {
        let _ = writer.create_fact(
          "Host",
          Map([("id", css_text(id)), ("text", css_text("a"))]),
        )
      }
      assert_eq(ids(), ["h1 Pending", "h2 Pending"])
      let _ = engine.complete_task_as_worker(db, "made", 1L, Json::null())
      assert_eq(engine.handle_async_return(ctrl, "made", 1L), Applied)
      assert_eq(ctrl.find_records("Host")[0].get("one"), Some(css_text("made")))
      // What it wrote itself has no other task made.
      assert_eq(ids(), ["h1 Applied", "h2 Pending"])
      let _ = engine.complete_task_as_worker(db, "made", 2L, Json::null())
      let _ = writer.delete_fact("Host", Eq("id", css_text("h2")))
      // The task is let go of with the row, and what came for it is written nowhere.
      assert_eq(ids(), ["h1 Applied", "- Success"])
      assert_eq(
        engine.handle_async_return(ctrl, "made", 2L),
        Skipped(OrphanedRecord),
      )
      assert_eq(ctrl.find_records("Host").length(), 1)
    })
  }
}

///|
async test "one column is one value, listed or not: given by a task, and as the last value" {
  let one : Array[@core.BindingTarget] = [
    Property(record="Host", property="one"),
    Properties(record="Host", properties=["one"]),
  ]
  for target in one {
    css_on_both("scr_value", async fn(db) {
      let schema = scr_schema(
        target,
        @core.CustomComputationSpec::new(
          name="made",
          async_config=Some(@core.AsyncConfig::new()),
        ),
      )
      let ctrl = @runtime.Controller::new(
        schema,
        db,
        registry=@computations.builtin_computation_registry(schema),
      )
      let engine = @async_computations.AsyncComputationEngine::new()
      engine.register(
        @async_computations.AsyncComputationDef::new(
          "made",
          scr_async_target(target),
          data_dep_sources=["Host"],
          compute=(_ctx, _host) => Async(args=Json::null(), freshness_key=None),
          async_return=(_rctx, _result, _args) => Value(css_text("made")),
        ),
      )
      engine.attach(ctrl)
      ctrl.setup()
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact("Host", Map([("text", css_text("a"))]))
      let _ = engine.complete_task_as_worker(db, "made", 1L, Json::null())
      assert_eq(engine.handle_async_return(ctrl, "made", 1L), Applied)
      assert_eq(ctrl.find_records("Host")[0].get("one"), Some(css_text("made")))
    })
    css_on_both("scr_last", async fn(db) {
      let last = []
      let _ = scr_custom(
        db,
        target,
        @core.CustomComputationSpec::new(
          name="made",
          attribute_query=["text"],
          use_last_value=true,
        ),
        _log => {
          @computations.CustomComputationHandlers::new(
            compute_full=Some((_ctx, _host, _deps) => Value(css_text("first"))),
            compute_incremental=Some((_ctx, event, _host, value, _deps) => {
              if event.changed_keys.contains("text") &&
                event.kind == @core.MutationEventKind::Update {
                last.push(value)
              }
              Skip
            }),
          )
        },
      )
      assert_eq(last, [Some(css_text("first"))])
    })
  }
}

///|
test "several columns have no one last value, so a computation of them cannot ask for it" {
  let spec = @core.CustomComputationSpec::new(name="made", use_last_value=true)
  let refused = scr_targets.map(target => {
    try {
      let _ = scr_schema(target, spec)
      "accepted"
    } catch {
      InvalidComputation(detail~, ..) => detail
      err => @debug.to_string(err)
    }
  })
  assert_eq(refused[0], "accepted")
  assert_true(refused[1].contains("use_last_value"))
}
