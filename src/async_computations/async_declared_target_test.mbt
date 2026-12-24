// An asynchronous computation writes under its definition's target. The target
// is chosen by whoever builds the definition, so it must correspond to an
// asynchronous computation binding the schema declares: when the engine offers
// its handles to the controller, and again when an engine is asked to apply a
// task's result, since an engine can be asked to do that without ever having
// been attached.

///|
/// Two plain fact entities. When `declare_shadow` is true, one asynchronous
/// custom computation `shadow_async` is declared on the entity `Shadow`; nothing
/// declares a computation on `Acct`.
fn async_target_schema(
  declare_shadow : Bool,
) -> @core.Schema raise @core.SchemaError {
  let bindings = if declare_shadow {
    [
      @core.ComputationBinding::new(
        id=Some("shadow_async"),
        target=@core.BindingTarget::Entity("Shadow"),
        spec=@core.ComputationSpec::Custom(
          @core.CustomComputationSpec::new(
            name="shadow_async",
            async_config=Some(
              @core.AsyncConfig::new(task_record_name="_AsyncTask_shared"),
            ),
          ),
        ),
      ),
    ]
  } else {
    []
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "async_target",
      entities=[
        @core.Entity::new("Acct", properties=[@core.Property::string("name")]),
        @core.Entity::new("Shadow", properties=[@core.Property::string("name")]),
      ],
      computation_bindings=bindings,
    ),
  ])
}

///|
/// An asynchronous definition whose target is the plain fact entity `Acct`.
/// Its full computation writes one `Acct` row synchronously, through its
/// context when `via_context` is true and as `SyncEntityRecords` otherwise.
fn self_chosen_target_def(
  via_context : Bool,
) -> @async_computations.AsyncComputationDef {
  @async_computations.AsyncComputationDef::new(
    "self_chosen_async",
    @runtime.ComputationTarget::Entity("Acct"),
    skip_setup_init=Some(false),
    compute=async fn(ctx, _id) {
      if via_context {
        let emitted : Array[@storage.RecordMutationEvent] = []
        let _ = ctx.create_owned_entity(
          "Acct",
          Map([("name", @driver.SqlValue::Text("written by the definition"))]),
          emitted,
        )
        @async_computations.AsyncComputeOutcome::SyncMutations
      } else {
        @async_computations.AsyncComputeOutcome::SyncEntityRecords([
          Map([("name", @driver.SqlValue::Text("written by the definition"))]),
        ])
      }
    },
    async_return=fn(_rc, _args, _result) {
      @async_computations.AsyncReturnApplyResult::NoOp
    },
  )
}

///|
/// Registers the self-chosen definition with an engine, attaches the engine
/// and runs `setup` on a schema that declares no computation at all. Returns
/// whether setup failed and the number of `Acct` rows afterwards.
async fn run_self_chosen_target_setup(
  via_context : Bool,
) -> (Bool, Int32) raise Error {
  let schema = async_target_schema(false)
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  // The refusal comes before any table is made: the rows are read from these.
  @runtime.Controller::new(schema, driver, @kernel.Cap::mint()).setup()
  let ctrl = @runtime.Controller::new(schema, driver, @kernel.Cap::mint())
  let engine = @async_computations.AsyncComputationEngine::new()
  engine.register(self_chosen_target_def(via_context))
  engine.attach(ctrl)
  let setup_failed = try {
    ctrl.setup()
    false
  } catch {
    _ => true
  }
  let rows = ctrl.find_records("Acct").length()
  driver.close()
  (setup_failed, rows)
}

///|
async test "async definition with a self-chosen target fails setup and writes nothing through its context" {
  let (setup_failed, acct_rows) = run_self_chosen_target_setup(true)
  assert_eq((setup_failed, acct_rows), (true, 0))
}

///|
async test "async definition with a self-chosen target fails setup and writes nothing through SyncEntityRecords" {
  let (setup_failed, acct_rows) = run_self_chosen_target_setup(false)
  assert_eq((setup_failed, acct_rows), (true, 0))
}

///|
/// An asynchronous definition named `shadow_async` that shares the declared
/// computation's task table. Its result handler writes one row of `target`.
fn shadow_named_def(target : String) -> @async_computations.AsyncComputationDef {
  @async_computations.AsyncComputationDef::new(
    "shadow_async",
    @runtime.ComputationTarget::Entity(target),
    config=@core.AsyncConfig::new(task_record_name="_AsyncTask_shared"),
    skip_setup_init=Some(false),
    compute=fn(_ctx, _id) {
      @async_computations.AsyncComputeOutcome::Async(
        args=Json::object(Map([])),
        freshness_key=None,
      )
    },
    async_return=fn(_rc, _args, _result) {
      @async_computations.AsyncReturnApplyResult::EntityRecords([
        Map([("name", @driver.SqlValue::Text("written by the result"))]),
      ])
    },
  )
}

///|
async test "an engine that was never attached cannot apply a task result under a self-chosen target" {
  let schema = async_target_schema(true)
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let ctrl = @runtime.Controller::new(schema, driver, @kernel.Cap::mint())
  let attached = @async_computations.AsyncComputationEngine::new()
  attached.register(shadow_named_def("Shadow"))
  attached.attach(ctrl)
  ctrl.setup()
  let tasks = attached.list_tasks(driver, "shadow_async")
  assert_eq(tasks.length(), 1)
  let task_id = tasks[0].id
  let completed = attached.complete_task_as_worker(
    driver,
    "shadow_async",
    task_id,
    Json::string("result"),
  )
  assert_eq(completed, 1L)
  let never_attached = @async_computations.AsyncComputationEngine::new()
  never_attached.register(shadow_named_def("Acct"))
  let apply_failed = try {
    let _ = never_attached.handle_async_return(ctrl, "shadow_async", task_id)
    false
  } catch {
    _ => true
  }
  let acct_rows = ctrl.find_records("Acct").length()
  driver.close()
  assert_eq((apply_failed, acct_rows), (true, 0))
}

///|
/// The application keeps the array it built the definition's target from. The
/// engine checks and scopes writes under its own copy, taken at `register`, so
/// growing that array afterwards changes nothing the engine offers.
async test "the engine keeps its own copy of a definition's target" {
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "async_target_copy",
      entities=[
        @core.Entity::new("Acct", properties=[
          @core.Property::string("name"),
          @core.Property::string("note"),
        ]),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("name_async"),
          target=@core.BindingTarget::Properties(record="Acct", properties=[
            "name",
          ]),
          spec=@core.ComputationSpec::Custom(
            @core.CustomComputationSpec::new(
              name="name_async",
              async_config=Some(
                @core.AsyncConfig::new(task_record_name="_AsyncTask_name"),
              ),
            ),
          ),
        ),
      ],
    ),
  ])
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let ctrl = @runtime.Controller::new(schema, driver, @kernel.Cap::mint())
  let application_array = ["name"]
  let engine = @async_computations.AsyncComputationEngine::new()
  engine.register(
    @async_computations.AsyncComputationDef::new(
      "name_async",
      @runtime.ComputationTarget::Properties(
        record="Acct",
        properties=ReadOnlyArray::from_array(application_array),
      ),
      config=@core.AsyncConfig::new(task_record_name="_AsyncTask_name"),
      skip_setup_init=Some(true),
      compute=fn(_ctx, _id) {
        @async_computations.AsyncComputeOutcome::Async(
          args=Json::object(Map([])),
          freshness_key=None,
        )
      },
      async_return=fn(_rc, _args, _result) {
        @async_computations.AsyncReturnApplyResult::NoOp
      },
    ),
  )
  application_array.push("note")
  engine.attach(ctrl)
  let setup = try {
    ctrl.setup()
    "setup ok"
  } catch {
    _ => "setup failed"
  }
  let keys = ctrl
    .resolved_handles()
    .map(fn(h) { h.target().source_key() })
    .filter(fn(k) { k.has_prefix("properties:Acct") })
  driver.close()
  assert_eq((setup, keys), ("setup ok", ["properties:Acct.[name]"]))
}
