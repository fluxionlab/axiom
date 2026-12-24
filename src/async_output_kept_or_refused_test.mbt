// An asynchronous output of a computation is kept as a task, or refused: where no hook of the
// controller keeps the tasks of its target, nothing would ever bring the result.
//
// Every scenario runs on SQLite and on PostgreSQL.

///|
fn aok_schema(declared : Bool) -> @core.Schema raise Error {
  @core.Schema::compile([
    @core.SchemaModule::new(
      "aok",
      entities=[
        @core.Entity::new("Host", properties=[
          @core.Property::string("text"),
          @core.Property::string("answer", nullable=true),
        ]),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("answer"),
          target=Property(record="Host", property="answer"),
          spec=Custom(
            @core.CustomComputationSpec::new(
              name="answer",
              data_deps=[
                @core.DataDepSpec::new(
                  "text",
                  PropertyDep(property_path="text"),
                ),
              ],
              async_config=if declared {
                Some(@core.AsyncConfig::new())
              } else {
                None
              },
            ),
          ),
        ),
      ],
    ),
  ])
}

///|
fn aok_def() -> @async_computations.AsyncComputationDef {
  @async_computations.AsyncComputationDef::new(
    "answer",
    Property(entity="Host", property="answer"),
    data_dep_sources=["Host.text"],
    compute=(_ctx, _host) => Async(args=Json::null(), freshness_key=None),
    async_return=(_ctx, _result, _args) => Value(css_text("answered")),
  )
}

///|
async fn aok_make_host(ctrl : @runtime.Controller) -> String {
  css_outcome(async fn() raise Error {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact("Host", Map([("text", css_text("t"))]))
  })
}

///|
/// The handle of the computation comes from a factory of the application.
fn aok_controller(
  db : &@driver.DatabaseDriver,
  schema : @core.Schema,
) -> @runtime.Controller {
  let ctrl = @runtime.Controller::new(
    schema,
    db,
    registry=@computations.builtin_computation_registry(schema),
  )
  ctrl.register_custom_computation_factory("answer", (_id, _target, _spec) => {
    @async_computations.AsyncComputationHandle::new(aok_def(), schema)
  })
  ctrl
}

///|
async test "an asynchronous computation that no engine defines is refused by setup" {
  for declared in [true, false] {
    for attached in [false, true] {
      css_on_both("aok_setup", async fn(db) {
        let ctrl = aok_controller(db, aok_schema(declared))
        if attached {
          @async_computations.AsyncComputationEngine::new().attach(ctrl)
        }
        let refused = css_outcome(async fn() raise Error { ctrl.setup() })
        assert_true(refused.contains("answer"))
      })
    }
  }
}

///|
async test "an asynchronous computation that the engine defines has its task" {
  css_on_both("aok_defined", async fn(db) {
    let ctrl = aok_controller(db, aok_schema(true))
    let engine = @async_computations.AsyncComputationEngine::new()
    engine.register(aok_def())
    engine.attach(ctrl)
    ctrl.setup()
    assert_eq(aok_make_host(ctrl), "accepted")
    assert_eq(engine.list_tasks(db, "answer").length(), 1)
  })
}

///|
/// A controller whose computation runs `handlers`, which no engine knows of.
fn aok_custom_controller(
  db : &@driver.DatabaseDriver,
  handlers : @computations.CustomComputationHandlers,
) -> @runtime.Controller raise {
  let schema = aok_schema(false)
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_custom_handlers("answer", handlers)
  @runtime.Controller::new(
    schema,
    db,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(callbacks),
    ),
  )
}

///|
async test "an asynchronous output that no engine keeps fails the dispatch" {
  css_on_both("aok_dispatch", async fn(db) {
    let ctrl = aok_custom_controller(
      db,
      @computations.CustomComputationHandlers::new(
        compute_full=Some((_ctx, _host, _deps) => AsyncScheduled(Json::null())),
      ),
    )
    ctrl.setup()
    assert_true(aok_make_host(ctrl).contains("answer"))
    assert_eq(ctrl.find_records("Host").length(), 0)
  })
}

///|
async test "a plan to go on asynchronously that no engine keeps fails the dispatch" {
  css_on_both("aok_plan", async fn(db) {
    let ctrl = aok_custom_controller(
      db,
      @computations.CustomComputationHandlers::new(
        plan_incremental=Some(event => {
          if event.kind == @core.MutationEventKind::Update {
            Async(Json::null())
          } else {
            Skip("computed with the row")
          }
        }),
        compute_full=Some((_ctx, _host, _deps) => Value(css_text("made"))),
      ),
    )
    ctrl.setup()
    assert_eq(aok_make_host(ctrl), "accepted")
    let refused = css_outcome(async fn() raise Error {
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .update_fact("Host", All, Map([("text", css_text("u"))]))
    })
    assert_true(refused.contains("answer"))
    assert_eq(ctrl.find_records("Host")[0].get("text"), Some(css_text("t")))
  })
}

///|
async test "a declared asynchronous computation that nothing defines is refused by setup" {
  // The built-in registry makes the handle.
  css_on_both("aok_builtin", async fn(db) {
    let schema = aok_schema(true)
    let callbacks = @computations.ComputationCallbacks::new()
    let ctrl = @runtime.Controller::new(
      schema,
      db,
      registry=@computations.builtin_computation_registry(
        schema,
        callbacks=Some(callbacks),
      ),
    )
    let refused : @runtime.RuntimeError? = try {
      ctrl.setup()
      None
    } catch {
      err => Some(err)
    }
    assert_eq(
      refused,
      Some(KeeperMissing(computation="answer", work=AsyncTasks)),
    )
    // Handlers that give the value at once need nobody.
    callbacks.register_custom_handlers(
      "answer",
      @computations.CustomComputationHandlers::new(
        compute_full=Some((_ctx, _host, _deps) => Value(css_text("made"))),
      ),
    )
    ctrl.setup()
    assert_eq(aok_make_host(ctrl), "accepted")
    assert_eq(
      ctrl.find_records("Host")[0].get("answer"),
      Some(css_text("made")),
    )
  })
}

///|
async test "a declared asynchronous computation is the engine's with the built-in registry too" {
  css_on_both("aok_engine", async fn(db) {
    let schema = aok_schema(true)
    let ctrl = @runtime.Controller::new(
      schema,
      db,
      registry=@computations.builtin_computation_registry(schema),
    )
    let engine = @async_computations.AsyncComputationEngine::new()
    engine.register(aok_def())
    engine.attach(ctrl)
    ctrl.setup()
    assert_eq(aok_make_host(ctrl), "accepted")
    assert_eq(engine.list_tasks(db, "answer").length(), 1)
  })
}
