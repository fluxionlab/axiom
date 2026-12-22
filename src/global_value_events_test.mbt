// A global value a computation writes through its context reaches the
// computations that read it exactly as a value it returns does: one event for
// each change, in write order, and none for a write that changes nothing.
//
// Every case runs on SQLite and on PostgreSQL.

///|
fn gve_int(n : Int64) -> @driver.SqlValue {
  @driver.SqlValue::Int(n)
}

///|
/// Records the changes of the dictionary entry `up` that a transaction
/// propagated.
priv struct GveSpy {
  changes : Array[String]
}

///|
fn gve_show(record : @storage.Record?) -> String {
  match record {
    None => "none"
    Some(r) =>
      match r.get("value") {
        Some(Int(n)) => n.to_string()
        Some(Null) => "null"
        other => @debug.to_string(other)
      }
  }
}

///|
impl @runtime.RuntimeHook for GveSpy with fn on_setup(_self, _s, _d) {
  ()
}

///|
impl @runtime.RuntimeHook for GveSpy with fn before_commit(self, _tx, events) {
  for ev in events {
    if ev.record_id == "up" {
      self.changes.push(
        @debug.to_string(ev.kind) +
        " " +
        gve_show(ev.old_record) +
        "->" +
        gve_show(ev.record),
      )
    }
  }
}

///|
impl @runtime.RuntimeHook for GveSpy with fn after_commit(_self, _id, _evs) {
  ()
}

///|
impl @runtime.RuntimeHook for GveSpy with fn on_async_scheduled(
  _self,
  _ctx,
  _id,
  _target,
  _host,
  _payload,
) {
  ()
}

///|
/// `up` is computed from `Src`; `down` is ten times `up`.
fn gve_schema(async_config : @core.AsyncConfig?) -> @core.Schema raise Error {
  let bind = fn(
    name : String,
    kind : @core.DataDepKind,
    async_config : @core.AsyncConfig?,
  ) {
    @core.ComputationBinding::new(
      id=Some(name),
      target=@core.BindingTarget::Global(name),
      spec=@core.ComputationSpec::Custom(
        @core.CustomComputationSpec::new(
          name~,
          data_deps=[@core.DataDepSpec::new("dep", kind)],
          async_config~,
        ),
      ),
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "gve",
      entities=[
        @core.Entity::new("Src", properties=[@core.Property::int("base")]),
      ],
      dictionaries=[
        @core.RealDictionary::new("up", @core.ScalarType::Int),
        @core.RealDictionary::new("down", @core.ScalarType::Int),
      ],
      computation_bindings=[
        bind(
          "up",
          @core.DataDepKind::RecordDep(
            record_name="Src",
            attribute_query=["base"],
            match_exp=None,
          ),
          async_config,
        ),
        bind(
          "down",
          @core.DataDepKind::DictionaryDep(dictionary_name="up"),
          None,
        ),
      ],
    ),
  ])
}

///|
fn gve_register_down(cbs : @computations.ComputationCallbacks) -> Unit {
  cbs.register_custom_handlers(
    "down",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(async fn(
        ctx,
        _hid,
        _deps,
      ) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
        match ctx.get_global_value("up") {
          Some(Int(n)) => @runtime.ComputationOutput::Value(gve_int(n * 10L))
          Some(Null) =>
            @runtime.ComputationOutput::Value(@driver.SqlValue::Null)
          _ => @runtime.ComputationOutput::Skip
        }
      }),
    ),
  )
}

///|
async fn gve_result(
  ctrl : @runtime.Controller,
  spy : GveSpy,
) -> String raise Error {
  let read = async fn(key : String) raise Error {
    match ctrl.get_global_value(key) {
      Some(Int(n)) => n.to_string()
      Some(Null) => "null"
      None => "none"
      other => @debug.to_string(other)
    }
  }
  "up=" +
  read("up") +
  " down=" +
  read("down") +
  " [" +
  spy.changes.join(", ") +
  "]"
}

///|
async fn gve_on_both(
  label : String,
  run : async (&@driver.DatabaseDriver) -> String raise Error,
) -> String raise Error {
  let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let on_sqlite = run(sqlite)
  sqlite.close()
  let on_postgres = @driver.with_isolated_pg_db("gve_" + label, async fn(pg) {
    let db : &@driver.DatabaseDriver = pg
    run(db)
  })
  if on_sqlite == on_postgres {
    on_sqlite
  } else {
    "sqlite: " + on_sqlite + "; postgres: " + on_postgres
  }
}

///|
/// `up` runs `body` when each of two `Src` rows is created.
async fn gve_sync(
  driver : &@driver.DatabaseDriver,
  body : async (@runtime.ComputationContext) -> @runtime.ComputationOutput raise @runtime.RuntimeError,
) -> String raise Error {
  let schema = gve_schema(None)
  let on : Ref[Bool] = Ref(false)
  let cbs = @computations.ComputationCallbacks::new()
  gve_register_down(cbs)
  cbs.register_custom_handlers(
    "up",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(async fn(
        ctx,
        _hid,
        _deps,
      ) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
        if on.val {
          body(ctx)
        } else {
          @runtime.ComputationOutput::Skip
        }
      }),
    ),
  )
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(cbs),
    ),
  )
  let spy : GveSpy = { changes: [], }
  ctrl.register_hook(spy)
  ctrl.setup()
  on.val = true
  let tw = ctrl.test_writer(@test_support.TestCap::mint())
  for base in [1L, 2L] {
    let _ = tw.create_fact("Src", Map([("base", gve_int(base))]))
  }
  gve_result(ctrl, spy)
}

///|
async test "global value events: a value written through the context propagates as a returned one does" {
  let set = async fn(
    ctx : @runtime.ComputationContext,
    value : @driver.SqlValue,
  ) -> Unit raise @runtime.RuntimeError {
    ctx.set_owned_global_value("up", value)
  }
  let cases : Array[
    (
      String,
      async (@runtime.ComputationContext) -> @runtime.ComputationOutput raise @runtime.RuntimeError,
      String,
    ),
  ] = [
    (
      "returned",
      fn(_ctx) { @runtime.ComputationOutput::Value(gve_int(5L)) },
      "up=5 down=50 [Create none->5]",
    ),
    (
      "written",
      async fn(ctx) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
        set(ctx, gve_int(5L))
        @runtime.ComputationOutput::Skip
      },
      "up=5 down=50 [Create none->5]",
    ),
    (
      "written_mutations",
      async fn(ctx) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
        set(ctx, gve_int(5L))
        @runtime.ComputationOutput::Mutations
      },
      "up=5 down=50 [Create none->5]",
    ),
    (
      "written_and_returned",
      async fn(ctx) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
        set(ctx, gve_int(5L))
        @runtime.ComputationOutput::Value(gve_int(5L))
      },
      "up=5 down=50 [Create none->5]",
    ),
    (
      "written_then_another_returned",
      async fn(ctx) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
        set(ctx, gve_int(5L))
        @runtime.ComputationOutput::Value(gve_int(6L))
      },
      "up=6 down=60 [Create none->5, Update 5->6, Update 6->5, Update 5->6]",
    ),
    (
      "written_twice",
      async fn(ctx) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
        set(ctx, gve_int(5L))
        set(ctx, gve_int(5L))
        @runtime.ComputationOutput::Skip
      },
      "up=5 down=50 [Create none->5]",
    ),
    (
      "written_null",
      async fn(ctx) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
        set(ctx, @driver.SqlValue::Null)
        @runtime.ComputationOutput::Skip
      },
      "up=null down=null [Create none->null]",
    ),
  ]
  let actual : Array[String] = []
  let expected : Array[String] = []
  for c in cases {
    let (label, body, outcome) = c
    actual.push(
      label +
      ": " +
      gve_on_both(label, async fn(driver) { gve_sync(driver, body) }),
    )
    expected.push(label + ": " + outcome)
  }
  assert_eq(actual.join("\n"), expected.join("\n"))
}

///|
/// `up` is asynchronous. Its task, if it leaves one, is completed and its
/// result delivered.
async fn gve_async(
  driver : &@driver.DatabaseDriver,
  compute : async (@runtime.ComputationContext, String?) -> @async_computations.AsyncComputeOutcome,
  async_return : async (@async_computations.AsyncReturnContext, Json?, Json) -> @async_computations.AsyncReturnApplyResult,
) -> String raise Error {
  let config = @core.AsyncConfig::new()
  let schema = gve_schema(Some(config))
  let cbs = @computations.ComputationCallbacks::new()
  gve_register_down(cbs)
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(cbs),
    ),
  )
  let spy : GveSpy = { changes: [], }
  ctrl.register_hook(spy)
  let engine = @async_computations.AsyncComputationEngine::new()
  engine.register(
    @async_computations.AsyncComputationDef::new(
      "up",
      @runtime.ComputationTarget::Global("up"),
      data_dep_sources=["Src"],
      watched_properties=Map([("Src", ["base"])]),
      config~,
      skip_setup_init=Some(true),
      compute~,
      async_return~,
    ),
  )
  engine.attach(ctrl)
  ctrl.setup()
  let tw = ctrl.test_writer(@test_support.TestCap::mint())
  let _ = tw.create_fact("Src", Map([("base", gve_int(1L))]))
  for task in engine.list_tasks(driver, "up") {
    let _ = engine.complete_task_as_worker(
      driver,
      "up",
      task.id,
      Json::string("done"),
    )
    let _ = engine.handle_async_return(ctrl, "up", task.id)
  }
  gve_result(ctrl, spy)
}

///|
async test "global value events: an asynchronous computation propagates a value it writes through its context" {
  let set = async fn(
    ctx : @runtime.ComputationContext,
    n : Int64,
  ) -> Unit raise @runtime.RuntimeError {
    ctx.set_owned_global_value("up", gve_int(n))
  }
  let later : async (@runtime.ComputationContext, String?) -> @async_computations.AsyncComputeOutcome = fn(
    _ctx,
    _hid,
  ) {
    @async_computations.AsyncComputeOutcome::Async(
      args=Json::null(),
      freshness_key=None,
    )
  }
  let resolved : async (@runtime.ComputationContext, String?) -> @async_computations.AsyncComputeOutcome = fn(
    _ctx,
    _hid,
  ) {
    @async_computations.AsyncComputeOutcome::Resolved(
      result=Json::null(),
      args=Json::null(),
    )
  }
  let cases : Array[
    (
      String,
      async (@runtime.ComputationContext, String?) -> @async_computations.AsyncComputeOutcome,
      async (@async_computations.AsyncReturnContext, Json?, Json) -> @async_computations.AsyncReturnApplyResult,
      String,
    ),
  ] = [
    (
      "compute_writes",
      async fn(ctx, _hid) {
        set(ctx, 5L)
        @async_computations.AsyncComputeOutcome::Skip
      },
      fn(_ctx, _result, _args) {
        @async_computations.AsyncReturnApplyResult::NoOp
      },
      "up=5 down=50 [Create none->5]",
    ),
    (
      "resolved_writes",
      resolved,
      async fn(rctx, _result, _args) {
        set(rctx.comp_ctx, 5L)
        @async_computations.AsyncReturnApplyResult::NoOp
      },
      "up=5 down=50 [Create none->5]",
    ),
    (
      "delivered_writes",
      later,
      async fn(rctx, _result, _args) {
        set(rctx.comp_ctx, 5L)
        @async_computations.AsyncReturnApplyResult::NoOp
      },
      "up=5 down=50 [Create none->5]",
    ),
    (
      "delivered_returns",
      later,
      fn(_ctx, _result, _args) {
        @async_computations.AsyncReturnApplyResult::Value(gve_int(5L))
      },
      "up=5 down=50 [Create none->5]",
    ),
    (
      "delivered_writes_and_returns",
      later,
      async fn(rctx, _result, _args) {
        set(rctx.comp_ctx, 5L)
        @async_computations.AsyncReturnApplyResult::Value(gve_int(5L))
      },
      "up=5 down=50 [Create none->5]",
    ),
    (
      "delivered_writes_then_returns_another",
      later,
      async fn(rctx, _result, _args) {
        set(rctx.comp_ctx, 5L)
        @async_computations.AsyncReturnApplyResult::Value(gve_int(6L))
      },
      "up=6 down=60 [Create none->5, Update 5->6]",
    ),
  ]
  let actual : Array[String] = []
  let expected : Array[String] = []
  for c in cases {
    let (label, compute, async_return, outcome) = c
    actual.push(
      label +
      ": " +
      gve_on_both(label, async fn(driver) {
        gve_async(driver, compute, async_return)
      }),
    )
    expected.push(label + ": " + outcome)
  }
  assert_eq(actual.join("\n"), expected.join("\n"))
}
