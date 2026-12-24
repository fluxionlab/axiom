// What an application registers by name is something the schema declares, and what the
// schema leaves to the application is there before anything is written. A name that is
// not, on either side, is an error that says which.

///|
fn hn_interaction(
  name : String,
  kind~ : @core.ActionKind = Create,
  persistence~ : @core.EventPersistence = Auto,
  condition? : String,
) -> @core.Interaction {
  @core.Interaction::new(
    name~,
    action=@core.Action::new(name, kind~),
    visibility=if condition is Some(_) { Protected } else { Public },
    persistence~,
    data=if kind == Get { Some(@core.Data::new("Item")) } else { None },
    conditions=condition.map(h => {
      @core.Conditions::single(
        @core.Condition::new("of_" + name, handler_name=Some(h)),
      )
    }),
  )
}

///|
fn hn_schema(
  interactions~ : Array[@core.Interaction] = [hn_interaction("AddItem")],
  bindings~ : Array[@core.ComputationBinding] = [],
  side_effects~ : Array[@core.RecordMutationSideEffect] = [],
  outboxes~ : Array[@core.OutboxSpec] = [],
) -> @core.Schema raise @core.SchemaError {
  @core.Schema::compile([
    @core.SchemaModule::new(
      "hn",
      entities=[
        @core.Entity::new("Item", properties=[
          @core.Property::string("name"),
          @core.Property::string("label", nullable=true),
          @core.Property::int("size", nullable=true),
        ]),
      ],
      dictionaries=[@core.RealDictionary::new("total", Int)],
      interactions~,
      computation_bindings=bindings,
      side_effects~,
      outboxes~,
    ),
  ])
}

///|
fn hn_label_by(callback : String) -> @core.ComputationBinding {
  @core.ComputationBinding::new(
    id=Some("label"),
    target=Property(record="Item", property="label"),
    spec=Transform(
      @core.TransformSpec::new(
        track=DataTrack(record_name="Item", attribute_query=["name"]),
        callback_name=callback,
      ),
    ),
  )
}

///|
fn hn_total() -> @core.ComputationBinding {
  @core.ComputationBinding::new(
    id=Some("total"),
    target=Global("total"),
    spec=Count(@core.CountSpec::new(record_name="Item")),
  )
}

///|
/// The text of the error `act` ends with, or "accepted".
fn hn_said(act : () -> Unit raise) -> String {
  try {
    act()
    "accepted"
  } catch {
    err => @debug.to_string(err)
  }
}

///|
async fn hn_said_later(act : async () -> Unit) -> String {
  try {
    act()
    "accepted"
  } catch {
    err => @debug.to_string(err)
  }
}

///|
/// `said` names every one of `names`.
fn hn_names(what : String, said : String, names : Array[String]) -> Unit raise {
  let said = said.replace_all(old="\\\"", new="\"")
  for name in names {
    if !said.contains("\"" + name + "\"") {
      fail("\{what}: '\{name}' is not named in: \{said}")
    }
  }
}

///|
async fn hn_with(
  schema : @core.Schema,
  registry : @runtime.ComputationRegistry,
  body : async (@runtime.Controller, &@driver.DatabaseDriver) -> Unit,
) -> Unit {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  body(@runtime.Controller::new(schema, db, @kernel.Cap::mint(), registry~), db)
  db.close()
}

///|
fn hn_builtin(
  callbacks? : @computations.ComputationCallbacks,
) -> @runtime.ComputationRegistry {
  @computations.builtin_computation_registry(callbacks~)
}

///|
async test "handler names: a handler is registered under a name the schema declares, or not at all" {
  let schema = hn_schema(
    interactions=[hn_interaction("AddItem", condition="may_add")],
    side_effects=[
      @core.RecordMutationSideEffect::new(
        name="told",
        record_name="Item",
        handler_name="tell_item",
      ),
    ],
    bindings=[
      @core.ComputationBinding::new(
        id=Some("size"),
        target=Property(record="Item", property="size"),
        spec=Custom(
          @core.CustomComputationSpec::new(name="measure", attribute_query=[
            "name",
          ]),
        ),
      ),
    ],
  )
  hn_with(schema, hn_builtin(), fn(ctrl, _db) raise {
    let made = fn(
      _i,
      _t,
      _s,
    ) -> &@runtime.ComputationHandle raise @runtime.RuntimeError {
      raise Unsupported("not made here")
    }
    let made_of_binding = fn(
      _i,
      _t,
      _b,
    ) -> &@runtime.ComputationHandle raise @runtime.RuntimeError {
      raise Unsupported("not made here")
    }
    let cases : Array[(String, String, String, () -> Unit raise)] = [
      (
        "action",
        "AddItme",
        "AddItem",
        () => ctrl.register_action("AddItme", (_w, _c) => ()),
      ),
      (
        "condition",
        "may_ad",
        "may_add",
        () => ctrl.register_condition("may_ad", _c => true),
      ),
      (
        "policy condition",
        "may_ad",
        "may_add",
        () => ctrl.register_policy_condition("may_ad", _c => Allow),
      ),
      (
        "after_dispatch",
        "AddItme",
        "AddItem",
        () => ctrl.register_after_dispatch("AddItme", _c => Map([])),
      ),
      (
        "post_commit",
        "AddItme",
        "AddItem",
        () => ctrl.register_post_commit("AddItme", _c => None),
      ),
      (
        "side effect",
        "tell_itme",
        "tell_item",
        () => ctrl.register_side_effect_handler("tell_itme", (_c, _e) => None),
      ),
      (
        "record of a side effect",
        "Itme",
        "Item",
        () => {
          ctrl.register_record_mutation_side_effect(
            @core.RecordMutationSideEffect::new(
              name="more",
              record_name="Itme",
              handler_name="more",
            ),
            (_c, _e) => None,
          )
        },
      ),
      (
        "factory",
        "Cuont",
        "Count",
        () => ctrl.register_computation_factory("Cuont", made),
      ),
      (
        "binding factory",
        "Cuont",
        "Count",
        () => {
          ctrl.register_computation_binding_factory("Cuont", made_of_binding)
        },
      ),
      (
        "custom factory",
        "mesure",
        "measure",
        () => ctrl.register_custom_computation_factory("mesure", made),
      ),
      (
        "custom binding factory",
        "mesure",
        "measure",
        () => {
          ctrl.register_custom_computation_binding_factory(
            "mesure", made_of_binding,
          )
        },
      ),
    ]
    for case_ in cases {
      let (what, name, meant, register) = case_
      hn_names(what, hn_said(register), [name, meant])
    }
  })
}

///|
async test "handler names: a second side effect of one name is refused, not left out" {
  let told = @core.RecordMutationSideEffect::new(
    name="told",
    record_name="Item",
    handler_name="tell_item",
  )
  hn_with(hn_schema(side_effects=[told]), hn_builtin(), fn(ctrl, _db) raise {
    let again = @core.RecordMutationSideEffect::new(
      name="told",
      record_name="Item",
      handler_name="tell_again",
    )
    let said = hn_said(() => {
      ctrl.register_record_mutation_side_effect(again, (_c, _e) => None)
    })
    assert_true(said.contains("told"))
  })
}

///|
async test "handler names: nothing follows the commit of a read that has none" {
  let schema = hn_schema(interactions=[hn_interaction("ReadItems", kind=Get)])
  hn_with(schema, hn_builtin(), fn(ctrl, _db) raise {
    let said = hn_said(() => ctrl.register_post_commit("ReadItems", _c => None))
    assert_true(said.contains("ReadItems"))
    // What it adds to the answer is another matter: that runs.
    ctrl.register_after_dispatch("ReadItems", _c => Map([]))
  })
}

///|
async test "handler names: a worker handles the topics the schema declares" {
  let schema = hn_schema(outboxes=[
    @core.OutboxSpec::new(name="o", topic="items.made", source_record="Item"),
  ])
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let rt = @axiom.new_managed_controller(schema, db)
  let worker = @axiom.ManagedWorker::new(rt.controller, outbox=rt.outbox)
  hn_names(
    "handler",
    hn_said(() => worker.register_outbox_handler("item.made", _e => ())),
    ["item.made", "items.made"],
  )
  hn_names("ignored", hn_said(() => worker.ignore_topic("item.made")), [
    "item.made", "items.made",
  ])
  worker.register_outbox_handler("items.made", _e => ())
  db.close()
}

///|
/// A schema that leaves four things to the application, none of which is given.
fn hn_wanting() -> @core.Schema raise @core.SchemaError {
  hn_schema(
    interactions=[
      hn_interaction("AddItem", condition="may_add"),
      hn_interaction("Vanish", kind=Custom("Vanish"), persistence=Ephemeral),
    ],
    side_effects=[
      @core.RecordMutationSideEffect::new(
        name="told",
        record_name="Item",
        handler_name="tell_item",
      ),
    ],
    bindings=[hn_label_by("label_of")],
  )
}

///|
async test "handler names: setup names all that is missing, and makes nothing" {
  hn_with(hn_wanting(), hn_builtin(), async fn(ctrl, db) {
    let said = hn_said_later(() => ctrl.setup())
    hn_names("setup", said, ["may_add", "tell_item", "label_of", "Vanish"])
    let tables = db.query("SELECT name FROM sqlite_master", [])
    assert_eq(tables.length(), 0)
  })
}

///|
async test "handler names: a controller that was not set up looks before its first write" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let whole = @runtime.Controller::new(
    hn_schema(),
    db,
    @kernel.Cap::mint(),
    registry=hn_builtin(),
  )
  whole.setup()
  let ctrl = @runtime.Controller::new(
    hn_schema(bindings=[hn_label_by("label_of")]),
    db,
    @kernel.Cap::mint(),
    registry=hn_builtin(),
  )
  let said = hn_said_later(async fn() {
    let _ = ctrl.dispatch("AddItem", @runtime.InteractionContext::new())
  })
  hn_names("dispatch", said, ["label_of"])
  db.close()
}

///|
async test "handler names: a declared computation nothing builds is refused" {
  hn_with(
    hn_schema(bindings=[hn_total()]),
    @runtime.ComputationRegistry::new(),
    async fn(ctrl, _db) {
      hn_names("setup", hn_said_later(() => ctrl.setup()), ["Count", "total"])
    },
  )
}

///|
async test "handler names: a missing callback is told with the names that look like it" {
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_transform_property("lable_of", (_c, _r) => {
    Some(css_text("x"))
  })
  hn_with(
    hn_schema(bindings=[hn_label_by("label_of")]),
    hn_builtin(callbacks~),
    async fn(ctrl, _db) {
      hn_names("setup", hn_said_later(() => ctrl.setup()), [
        "label_of", "lable_of",
      ])
    },
  )
}

///|
/// Without the incremental form a dictionary is computed anew each time and nobody is told.
async test "handler names: a callback that only makes a computation faster is used, or refused" {
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_dictionary_compute("sum_up", (_c, _d) => css_int(0L))
  callbacks.register_dictionary_incremental("sum_upp", (_c, _e, _l, _d) => {
    raise @runtime.RuntimeError::Unsupported("never asked")
  })
  let binding = @core.ComputationBinding::new(
    id=Some("total"),
    target=Global("total"),
    spec=RealDictionary(
      @core.DictionaryComputationSpec::new(
        dictionary_name="total",
        callback_name="sum_up",
        data_deps=[
          @core.DataDepSpec::new(
            "items",
            RecordDep(
              record_name="Item",
              attribute_query=["name"],
              match_exp=None,
            ),
          ),
        ],
      ),
    ),
  )
  hn_with(hn_schema(bindings=[binding]), hn_builtin(callbacks~), async fn(
    ctrl,
    db,
  ) {
    let tables = async fn() {
      db.query("SELECT name FROM sqlite_master", []).length()
    }
    hn_names("setup", hn_said_later(() => ctrl.setup()), ["sum_upp", "sum_up"])
    assert_eq(tables(), 0)
    // Nor does a migration to such a controller begin.
    let engine = @migration.MigrationEngine::new()
    let _ = engine.setup(
      @computations.new_controller(hn_schema(), db),
      options=@migration.SetupMigrationOptions::install(),
    )
    let before = tables()
    let said = hn_said_later(async fn() { let _ = engine.migrate(ctrl) })
    hn_names("migrate", said, ["sum_upp", "sum_up"])
    assert_eq(tables(), before)
  })
}

///|
async test "handler names: the factory registered last for a kind builds it" {
  hn_with(hn_schema(bindings=[hn_total()]), hn_builtin(), async fn(ctrl, _db) {
    ctrl.register_computation_factory("Count", (_i, _t, _s) => {
      raise @runtime.RuntimeError::Unsupported("made by the application")
    })
    let said = hn_said_later(() => ctrl.setup())
    assert_true(said.contains("made by the application"))
  })
}

///|
/// What a declaration does not settle is left alone.
async test "interactions that may well have no handler are accepted" {
  let schema = hn_schema(interactions=[
    // Its row is kept.
    hn_interaction("Note", kind=Custom("Note")),
    hn_interaction("AddItem"),
    // It answers whether it may be done.
    hn_interaction(
      "Ask",
      kind=Custom("Ask"),
      persistence=Ephemeral,
      condition="may_ask",
    ),
    // A sink may be given at any time.
    hn_interaction("Seen", kind=Custom("Seen"), persistence=TelemetryStream),
    // Something runs in it.
    hn_interaction("Hooked", kind=Custom("Hooked"), persistence=Ephemeral),
  ])
  hn_with(schema, hn_builtin(), async fn(ctrl, _db) {
    ctrl.register_condition("may_ask", _c => true)
    ctrl.register_after_dispatch("Hooked", _c => Map([]))
    ctrl.setup()
    for name in ["Note", "AddItem", "Ask", "Seen", "Hooked"] {
      let _ = ctrl.dispatch(name, @runtime.InteractionContext::new())
    }
  })
}

///|
/// A list of conditions may have any length: it is gone over, not gone into by a call for each.
async test "handler names: every condition of a long list is asked for its handler" {
  let count = 5000
  let handler = (i : Int32) => {
    if i == 0 {
      "may_first"
    } else if i == count - 1 {
      "may_last"
    } else {
      "may"
    }
  }
  let each = Array::makei(count, i => {
    @core.Conditions::single(
      @core.Condition::new("c\{i}", handler_name=Some(handler(i))),
    )
  })
  let to_those_before = each[1:]
    .iter()
    .fold(init=each[0], (all, one) => all.and_(one))
  let mut to_those_after = each[count - 1]
  for i = count - 2; i >= 0; i = i - 1 {
    to_those_after = each[i].or_(to_those_after)
  }
  for conditions in [to_those_before, to_those_after] {
    let schema = hn_schema(interactions=[
      @core.Interaction::new(
        name="AddItem",
        action=@core.Action::new("AddItem", kind=Create),
        visibility=Protected,
        conditions=Some(conditions),
      ),
    ])
    let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    let ctrl = @computations.new_controller(schema, db)
    ctrl.register_condition("may", _ => true)
    let said = hn_said_later(async fn() { ctrl.setup() })
    assert_true(said.has_prefix("HandlersMissing"), msg=said)
    hn_names("two are missing", said, ["may_first", "may_last"])
    ctrl.register_condition("may_first", _ => true)
    ctrl.register_condition("may_last", _ => true)
    ctrl.setup()
    db.close()
  }
}
