// A handle can be made by an application or an engine and not follow what its binding declares.
// The plan is made from the binding, so such a handle is refused when the controller sets up;
// one that keeps to its declaration is run for all of it, and no more.

///|
priv struct HbdHandle {
  id : String
  sources : Array[String]
  heard : Array[String]
}

///|
impl @runtime.ComputationHandle for HbdHandle with fn id(self) {
  self.id
}

///|
impl @runtime.ComputationHandle for HbdHandle with fn target(_self) {
  Global("g")
}

///|
impl @runtime.ComputationHandle for HbdHandle with fn kind(_self) {
  DataBased
}

///|
impl @runtime.ComputationHandle for HbdHandle with fn data_dep_sources(self) {
  self.sources.copy()
}

///|
impl @runtime.ComputationHandle for HbdHandle with fn event_dep_sources(_self) {
  []
}

///|
impl @runtime.ComputationHandle for HbdHandle with fn event_interaction_names(
  self,
) {
  self.heard.copy()
}

///|
impl @runtime.ComputationHandle for HbdHandle with fn plan_incremental(
  _self,
  _event,
) {
  FullRecompute("counts")
}

///|
impl @runtime.ComputationHandle for HbdHandle with fn resolve_target_ids(
  _self,
  _ctx,
  _event,
) {
  []
}

///|
impl @runtime.ComputationHandle for HbdHandle with fn compute_full(
  _self,
  ctx,
  _host,
) {
  Value(Int(ctx.find_records("_InteractionEvent_").length().to_int64()))
}

///|
impl @runtime.ComputationHandle for HbdHandle with fn compute_incremental(
  _self,
  _ctx,
  _event,
  _host,
  _last,
) {
  Skip
}

///|
impl @runtime.ComputationHandle for HbdHandle with fn apply_event(
  _self,
  _ctx,
  _event,
  _host,
  _last,
) {
  Skip
}

///|
fn hbd_named(name : String) -> @core.BoolExp {
  @core.BoolExp::atom("interaction_name", @core.MatchOp::eq(Json::string(name)))
}

///|
fn hbd_rows(
  record : String,
  attribute_query~ : Array[String] = [],
  match_exp? : @core.BoolExp,
) -> @core.DataDepSpec {
  @core.DataDepSpec::new(
    record,
    RecordDep(
      record_name=record,
      attribute_query=ReadOnlyArray::from_array(attribute_query),
      match_exp~,
    ),
  )
}

///|
/// Interactions `a` and `b`, a dictionary `g` that `x` computes, and what `x` is declared to
/// depend on.
fn hbd_schema(
  spec : @core.ComputationSpec,
  serializable : Bool,
) -> @core.Schema raise @core.SchemaError {
  @core.Schema::compile([
    @core.SchemaModule::new(
      "hbd",
      entities=[
        @core.Entity::new("Note", properties=[
          @core.Property::string("text", nullable=true),
          @core.Property::string("other", nullable=true),
        ]),
        @core.Entity::new("Ev", properties=[
          @core.Property::string("interaction_name"),
          @core.Property::string("user_id", nullable=true),
          @core.Property::string("payload_json", nullable=true),
          @core.Property::int("created_at", nullable=true),
        ]),
        @core.Entity::filtered(
          "OfC",
          base_entity="Ev",
          match_exp=hbd_named("c"),
        ),
        @core.Entity::new("Made", properties=[
          @core.Property::string("k", nullable=true),
        ]),
      ],
      dictionaries=[
        @core.RealDictionary::new("g", @core.ScalarType::Int),
        @core.RealDictionary::new("other", @core.ScalarType::Int),
      ],
      interactions=[
        ("a", "_InteractionEvent_"),
        ("b", "_InteractionEvent_"),
        ("c", "Ev"),
        ("d", "Ev"),
      ].map(given => {
        @core.Interaction::public(
          name=given.0,
          action=@core.Action::new(given.0),
          event_entity_name=given.1,
        )
      }),
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("x"),
          target=if spec is Transform(_) { Entity("Made") } else { Global("g") },
          spec~,
          requires_serializable=serializable,
        ),
      ],
    ),
  ])
}

///|
fn hbd_custom(
  data_deps : Array[@core.DataDepSpec],
  asynchronous~ : Bool = false,
  use_last_value~ : Bool = false,
) -> @core.ComputationSpec {
  Custom(
    @core.CustomComputationSpec::new(
      name="cb",
      data_deps~,
      use_last_value~,
      async_config=if asynchronous {
        Some(@core.AsyncConfig::new())
      } else {
        None
      },
    ),
  )
}

///|
/// What `g` is after each of `names` is dispatched, or how the controller refused to be set up.
async fn hbd_story(
  ctrl : @runtime.Controller,
  names : Array[String],
  read : async () -> String,
) -> String {
  try ctrl.setup() catch {
    @runtime.RuntimeError::UndeclaredComputationSource(
      computation~,
      source~,
      remedy~,
    ) => return "\{computation} is run for \{source}; declare \{remedy}"
    err => raise err
  } noraise {
    _ => ()
  }
  let seen : Array[String] = []
  for name in names {
    let done = ctrl.dispatch(name, @runtime.InteractionContext::new())
    assert_true(done.error is None)
    seen.push(read())
  }
  seen.join(" ")
}

///|
fn hbd_int(value : @driver.SqlValue?) -> String {
  match value {
    Some(Int(n)) => n.to_string()
    _ => "-"
  }
}

///|
/// The story of a handle of the application with these sources, for `a`, `b`, `a`.
async fn hbd_made_by_application(
  declared : Array[@core.DataDepSpec],
  serializable : Bool,
  sources : Array[String],
  heard~ : Array[String] = [],
) -> String {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  defer @async.protect_from_cancel(async fn() { db.close() })
  let ctrl = @runtime.Controller::new(
    hbd_schema(hbd_custom(declared), serializable),
    db,
  )
  ctrl.register_custom_computation_factory("cb", (id, _target, _spec) => {
    (HbdHandle::{ id, sources, heard, } : &@runtime.ComputationHandle)
  })
  hbd_story(ctrl, ["a", "b", "a"], async fn() {
    hbd_int(ctrl.get_global_value("g"))
  })
}

///|
async test "a handle of the application that is run for what its binding does not declare is refused" {
  let event = "_InteractionEvent_"
  for serializable in [false, true] {
    let story = (declared, sources) => {
      hbd_made_by_application(declared, serializable, sources)
    }
    let undeclared = "x is run for _InteractionEvent_; declare DataDepSpec with RecordDep(\"_InteractionEvent_\")"
    assert_eq(story([], [event]), undeclared)
    assert_eq(story([hbd_rows("Note")], ["Note", event]), undeclared)
    assert_eq(
      story([hbd_rows(event, match_exp=hbd_named("a"))], [event]),
      "x is run for _InteractionEvent_ of every interaction; declare the dependency on \"_InteractionEvent_\" without a condition on interaction_name, or with one that has it",
    )
    assert_eq(
      story([hbd_rows("Note", attribute_query=["text"])], ["Note.other"]),
      "x is run for Note.other; declare \"other\" in the attribute_query of the dependency on \"Note\"",
    )
    assert_eq(
      story([], ["global:other"]),
      "x is run for global:other; declare DataDepSpec with DictionaryDep(\"other\")",
    )
  }
}

///|
async test "a handle of the application that names the interactions it is run for is held to them" {
  let event = "_InteractionEvent_"
  let of_a = [hbd_rows(event, match_exp=hbd_named("a"))]
  for serializable in [false, true] {
    assert_eq(
      hbd_made_by_application(of_a, serializable, [event], heard=["a", "b"]),
      "x is run for _InteractionEvent_ of interaction 'b'; declare the dependency on \"_InteractionEvent_\" without a condition on interaction_name, or with one that has it",
    )
    assert_eq(
      hbd_made_by_application(of_a, serializable, [event], heard=["a"]),
      "1 1 3",
    )
    assert_eq(
      hbd_made_by_application([hbd_rows(event)], serializable, [event]),
      "1 2 3",
    )
  }
}

///|
/// How many tasks an asynchronous computation has made after `a`, `b` and `a`.
async fn hbd_made_by_engine(
  declared : Array[@core.DataDepSpec],
  serializable : Bool,
  sources? : Array[String],
) -> String {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  defer @async.protect_from_cancel(async fn() { db.close() })
  let schema = hbd_schema(hbd_custom(declared, asynchronous=true), serializable)
  let ctrl = @runtime.Controller::new(
    schema,
    db,
    registry=@computations.builtin_computation_registry(schema),
  )
  let runs = Ref(0)
  let tasks = @async_computations.AsyncComputationEngine::new()
  let compute : async (@runtime.ComputationContext, String?) -> @async_computations.AsyncComputeOutcome = (
    _ctx,
    _host,
  ) => {
    runs.val += 1
    Async(args=Json::null(), freshness_key=None)
  }
  let definition = match sources {
    Some(sources) =>
      @async_computations.AsyncComputationDef::new(
        "x",
        Global("g"),
        data_dep_sources=sources,
        skip_setup_init=Some(true),
        compute~,
        async_return=(_ctx, _result, _args) => Value(Int(0L)),
      )
    None =>
      @async_computations.AsyncComputationDef::new(
        "x",
        Global("g"),
        skip_setup_init=Some(true),
        compute~,
        async_return=(_ctx, _result, _args) => Value(Int(0L)),
      )
  }
  tasks.register(definition)
  tasks.attach(ctrl)
  hbd_story(ctrl, ["a", "b", "a"], () => runs.val.to_string())
}

///|
async test "an asynchronous definition that names more sources than its binding is refused" {
  let event = "_InteractionEvent_"
  for serializable in [false, true] {
    assert_eq(
      hbd_made_by_engine([], serializable, sources=[event]),
      "x is run for _InteractionEvent_; declare DataDepSpec with RecordDep(\"_InteractionEvent_\")",
    )
    assert_eq(
      hbd_made_by_engine([hbd_rows(event)], serializable, sources=[event]),
      "1 2 3",
    )
    // One that names none has those of its binding.
    assert_eq(hbd_made_by_engine([hbd_rows(event)], serializable), "1 2 3")
  }
}

///|
/// What a built-in computation of `spec` gives after `c`, `d` and `c`.
async fn hbd_built_in(
  spec : @core.ComputationSpec,
  serializable : Bool,
) -> String {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  defer @async.protect_from_cancel(async fn() { db.close() })
  let schema = hbd_schema(spec, serializable)
  let callbacks = @computations.ComputationCallbacks::new()
  let values = (deps : @computations.ResolvedDataDeps) => {
    match deps.get("d") {
      Some(PropertyValues(values~, ..)) => values.length().to_int64()
      Some(Records(rows)) => rows.length().to_int64()
      _ => -1L
    }
  }
  callbacks.register_custom_handlers(
    "cb",
    @computations.CustomComputationHandlers::new(
      compute_full=Some((_ctx, _host, deps) => Value(Int(values(deps)))),
      compute_incremental=if spec is Custom({ use_last_value: true, .. }) {
        Some((_ctx, _event, _host, last, _deps) => {
          Value(Int((if last is Some(Int(n)) { n } else { 0L }) + 1L))
        })
      } else {
        None
      },
    ),
  )
  callbacks.register_dictionary_compute("cb", (_ctx, deps) => Int(values(deps)))
  callbacks.register_realtime_value("cb", (_ctx, _now, deps) => {
    Int(values(deps))
  })
  callbacks.register_transform_data("cb", (_ctx, row) => {
    [
      @computations.TransformRowOutput::entity(
        Map([("k", row.get("id").unwrap_or(Null))]),
      ),
    ]
  })
  let ctrl = @runtime.Controller::new(
    schema,
    db,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(callbacks),
    ),
  )
  hbd_story(ctrl, ["c", "d", "c"], async fn() {
    if spec is Transform(_) {
      ctrl.count("Made").to_string()
    } else {
      hbd_int(ctrl.get_global_value("g"))
    }
  })
}

///|
async test "a computation on the columns of event rows is run for all of them" {
  let deps = [
    @core.DataDepSpec::new(
      "d",
      PropertyDep(property_path="Ev.interaction_name"),
    ),
  ]
  for serializable in [false, true] {
    assert_eq(
      hbd_built_in(
        RealDictionary(
          @core.DictionaryComputationSpec::new(
            dictionary_name="g",
            callback_name="cb",
            data_deps=deps,
          ),
        ),
        serializable,
      ),
      "1 2 3",
    )
    assert_eq(hbd_built_in(hbd_custom(deps), serializable), "1 2 3")
    assert_eq(
      hbd_built_in(
        RealTime(@core.RealTimeSpec::new(callback_name="cb", data_deps=deps)),
        serializable,
      ),
      "1 2 3",
    )
  }
}

///|
async test "a computation that needs serializable and adds to its last value adds for the interactions it declares" {
  let deps = [
    @core.DataDepSpec::new(
      "d",
      RecordDep(
        record_name="Ev",
        attribute_query=[],
        match_exp=Some(hbd_named("c")),
      ),
    ),
  ]
  assert_eq(hbd_built_in(hbd_custom(deps, use_last_value=true), true), "1 1 2")
}

///|
async test "a transform of a view of event rows, which always needs serializable, has the rows of the view" {
  let of = record => {
    @core.ComputationSpec::Transform(
      @core.TransformSpec::new(
        track=DataTrack(record_name=record, attribute_query=["interaction_name"]),
        callback_name="cb",
      ),
    )
  }
  assert_eq(hbd_built_in(of("OfC"), false), "1 1 2")
  assert_eq(hbd_built_in(of("Ev"), false), "1 2 3")
}
