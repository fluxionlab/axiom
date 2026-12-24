///|
/// The kernel goes by the schema it was given. Application code gets at that schema by
/// `ctx.schema()`, `Controller.schema`, the hooks and what it kept when it wrote the
/// declarations. What it makes of what it got must not change what the kernel does.
///
/// Up to 79a9b9ce these lists were the kernel's own and could be changed in place; every change
/// below but the one of the names was followed by the kernel (docs/escaped-defects).

///|
fn sho_text(value : String) -> @driver.SqlValue {
  @driver.SqlValue::Text(value)
}

///|
type ShoCode = async (@runtime.ComputationContext) -> Unit raise @runtime.RuntimeError

///|
/// `made` owns the entity `Made` and nothing else, and runs `turn` once when a `Src` is made.
priv struct ShoApp {
  ctrl : @runtime.Controller
  driver : &@driver.DatabaseDriver
  turn : Ref[ShoCode]
  told : Ref[Int32]
}

///|
fn sho_schema(allowed : Array[Json]) -> @core.Schema raise {
  let text = @core.Property::string("text")
  @core.Schema::compile([
    @core.SchemaModule::new(
      "handed_out",
      entities=[
        @core.Entity::new("Src", properties=[text]),
        @core.Entity::new("Note", properties=[
          text,
          @core.Property::string("other", nullable=true),
          @core.Property::timestamp("at", nullable=true),
        ]),
        @core.Entity::new("Ledger", properties=[
          text,
          @core.Property::string("other", nullable=true),
          @core.Property::timestamp("at", nullable=true),
        ]),
        @core.Entity::new("Made", properties=[text]),
        @core.Entity::new("Num", properties=[
          text,
          @core.Property::int("no", nullable=true),
        ]),
      ],
      interactions=["touch", "add", "num"].map(name => {
          @core.Interaction::public(
            name~,
            action=@core.Action::new(name, kind=@core.ActionKind::Create),
          )
        }) +
        [
          @core.Interaction::new(
            name="guarded",
            action=@core.Action::new("guarded", kind=@core.ActionKind::Create),
            visibility=Protected,
          ),
          @core.Interaction::new(
            name="listed",
            action=@core.Action::new("listed", kind=@core.ActionKind::Create),
            visibility=Protected,
            payload=Some(
              @core.Payload::new([
                @core.PayloadItem::new(
                  "role",
                  @core.PayloadItemType::Scalar(String),
                ),
              ]),
            ),
            conditions=Some(
              @core.Conditions::single(
                @core.Condition::new(
                  "on_the_list",
                  predicate=Some(
                    @core.BoolExp::atom("role", @core.MatchOp::in_(allowed)),
                  ),
                ),
              ),
            ),
          ),
        ],
      policy_bindings=[
        @core.PolicyBinding::new(
          interaction_name="guarded",
          conditions=@core.Conditions::single(
            @core.Condition::new("never", handler_name=Some("never")),
          ),
        ),
      ],
      side_effects=[
        @core.RecordMutationSideEffect::new(
          name="told",
          record_name="Note",
          handler_name="told",
          mutation_types=[Create],
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("made"),
          target=@core.BindingTarget::Entity("Made"),
          spec=Custom(
            @core.CustomComputationSpec::new(name="made", data_deps=[
              @core.DataDepSpec::new(
                "s",
                RecordDep(
                  record_name="Src",
                  attribute_query=["text"],
                  match_exp=None,
                ),
              ),
            ]),
          ),
        ),
        @core.ComputationBinding::new(
          id=Some("numbers"),
          target=@core.BindingTarget::Property(record="Num", property="no"),
          spec=@core.ComputationSpec::ScopedSequence(
            @core.ScopedSequenceSpec::new(name="invoice", scope=[
              ScalarScope(name="text", scalar_type=String, path="text"),
            ]),
          ),
        ),
      ],
    ),
  ])
}

///|
fn sho_app(
  driver : &@driver.DatabaseDriver,
  allowed : Array[Json],
) -> ShoApp raise {
  let schema = sho_schema(allowed)
  let turn : Ref[ShoCode] = Ref(_ctx => ())
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_custom_handlers(
    "made",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(async fn(
        ctx,
        _host,
        _deps,
      ) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
        let now = turn.val
        turn.val = _ctx => ()
        now(ctx)
        @runtime.ComputationOutput::Skip
      }),
    ),
  )
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    clock=@runtime.ManualClock::new(initial_ms=1_700_000_000_000L),
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(callbacks),
    ),
  )
  let told = Ref(0)
  ctrl.register_side_effect_handler("told", (_ctx, _event) => {
    told.val += 1
    None
  })
  ctrl.register_policy_condition("never", _ctx => {
    @runtime.PolicyDecision::deny(code="no")
  })
  for
    pair in [
      ("touch", "Src"),
      ("num", "Num"),
      ("add", "Note"),
      ("guarded", "Note"),
      ("listed", "Note"),
    ] {
    let (name, entity) = pair
    ctrl.register_action(name, async fn(writer, _ctx) {
      let _ = writer.create_fact(entity, Map([("text", sho_text(name))]))
    })
  }
  { ctrl, driver, turn, told, }
}

///|
async fn sho_said(call : async () -> Unit) -> String noraise {
  try call() catch {
    err => {
      let text = Debug::to_repr(err).to_string()
      for kind in ["DerivedFieldWriteForbidden", "AdmissionDenied"] {
        if text.contains(kind) {
          return kind
        }
      }
      text
    }
  } noraise {
    _ => "went through"
  }
}

///|
async fn ShoApp::send(self : ShoApp, name : String) -> String {
  let payload : Map[String, @driver.SqlValue] = Map([])
  if name == "listed" {
    payload["role"] = sho_text("guest")
  }
  sho_said(async fn() {
    let _ = self.ctrl.dispatch(name, @runtime.InteractionContext::new(payload~))
  })
}

///|
/// The rows of a table without the id, in the order of their text.
async fn ShoApp::rows(self : ShoApp, table : String) -> String {
  let texts : Array[String] = []
  for row in self.driver.query("SELECT * FROM \"\{table}\"", []) {
    let cells : Array[String] = []
    for i, column in row.columns {
      match row.values[i] {
        Null => ()
        Text(s) => if column != "id" { cells.push("\{column}=\{s}") }
        Int(n) => cells.push("\{column}=\{n}")
        _ => cells.push("\{column}=?")
      }
    }
    cells.sort()
    texts.push(cells.join(" "))
  }
  texts.sort()
  "\{table}[\{texts.join(", ")}]"
}

///|
/// The key under which the counter of `numbers` is kept.
async fn ShoApp::counter(self : ShoApp) -> @storage.InternalStateSlot {
  for
    row in self.driver.query(
      "SELECT \"key\" AS \"k\" FROM \"_RealDictionary_\"",
      [],
    ) {
    if row.get("k") is Some(Text(key)) &&
      @storage.decode_internal_state_key(key)
      is Some((_, SequenceCounter(..) as slot)) {
      return slot
    }
  }
  fail("no counter")
}

///|
/// Everything the kernel does with the declarations after `change` had its turn in a run of
/// `made`: what `made` may write in the same run and after the scheduler was built again, who is
/// admitted, which rows, numbers and events are kept, who is told.
async fn sho_seen(
  driver : &@driver.DatabaseDriver,
  change : (@core.Schema, Array[Json]) -> Unit,
  said : Array[String],
) -> Unit {
  let allowed = [Json::string("admin")]
  let app = sho_app(driver, allowed)
  app.ctrl.setup()
  said.push("num \{app.send("num")}")
  let slot = app.counter()
  let writes = async fn(
    ctx : @runtime.ComputationContext,
    when : String,
  ) -> Unit noraise {
    let counted = sho_said(async fn() {
      let _ = ctx.atomic_increment_internal_state(slot, Int(100L))
    })
    let made = sho_said(async fn() {
      let _ = ctx.create_owned_entity(
        "Ledger",
        Map([("text", sho_text("not mine"))]),
        [],
      )
    })
    said.push("\{when}: counter \{counted}, Ledger \{made}")
  }
  app.turn.val = ctx => {
    change(ctx.schema(), allowed)
    writes(ctx, "same run")
  }
  let _ = app.send("touch")
  app.ctrl.reset_scheduler()
  app.turn.val = ctx => writes(ctx, "built again")
  let _ = app.send("touch")
  for name in ["num", "add", "guarded", "listed"] {
    said.push("\{name} \{app.send(name)}")
  }
  said.push("told \{app.told.val}")
  for table in ["Note", "Ledger", "Num"] {
    said.push(app.rows(table))
  }
  let events = app.ctrl
    .find_records(@core.interaction_event_entity_name)
    .filter(event => event.get("interaction_name") == Some(sho_text("add")))
  said.push("events of add \{events.length()}")
  let kept = app.ctrl.maintain_entity_retention()
  said.push("retention removed \{kept.removed}")
}

///|
let sho_declared : String =
  #|num went through
  #|same run: counter DerivedFieldWriteForbidden, Ledger DerivedFieldWriteForbidden
  #|built again: counter DerivedFieldWriteForbidden, Ledger DerivedFieldWriteForbidden
  #|num went through
  #|add went through
  #|guarded AdmissionDenied
  #|listed AdmissionDenied
  #|told 1
  #|Note[text=add]
  #|Ledger[]
  #|Num[no=1 text=num, no=2 text=num]
  #|events of add 1
  #|retention removed 0

///|
/// What a schema or a definition lists is read-only: this compiles only while it is. A list an
/// application can change is its own copy.
fn[T] sho_own(given : ReadOnlyArray[T]) -> Array[T] {
  [..given]
}

///|
fn sho_entity(entities : Array[@core.Entity], name : String) -> Int32 {
  entities.search_by(e => e.name == name).unwrap()
}

///|
/// The plan of the interaction `add`, changed in a copy of the plans.
fn sho_plan_of_add(
  schema : @core.Schema,
  change : (@core.InteractionExecutionPlan) -> @core.InteractionExecutionPlan,
) -> Unit {
  let plans = sho_own(schema.plan.interaction_plans)
  let i = plans.search_by(p => p.interaction_name == "add").unwrap()
  plans[i] = change(plans[i])
}

///|
/// The binding of `made`, changed in a copy of the bindings.
fn sho_binding_of_made(
  schema : @core.Schema,
  change : (@core.ComputationBinding) -> @core.ComputationBinding,
) -> Unit {
  let bindings = sho_own(schema.computation_bindings)
  let i = bindings.search_by(b => b.id == "made").unwrap()
  bindings[i] = change(bindings[i])
}

///|
/// What the application changes, one at a time.
let sho_changes : Array[(String, (@core.Schema, Array[Json]) -> Unit)] = [
  ("nothing", (_s, _a) => ()),
  (
    "the spec of its own binding",
    (s, _a) => {
      let numbers = s.resolved_bindings().search_by(b => b.id == "numbers")
      sho_binding_of_made(s, b => {
        ..b,
        spec: s.resolved_bindings()[numbers.unwrap()].spec,
      })
    },
  ),
  (
    "the target of its own binding",
    (s, _a) => {
      sho_binding_of_made(s, b => {
        ..b,
        target: @core.BindingTarget::Entity("Ledger"),
      })
    },
  ),
  (
    "the names of two entities",
    (s, _a) => {
      let entities = sho_own(s.entities)
      let i = sho_entity(entities, "Note")
      let j = sho_entity(entities, "Ledger")
      entities[i] = { ..entities[i], name: "Ledger", }
      entities[j] = { ..entities[j], name: "Note", }
    },
  ),
  (
    "a default of a column",
    (s, _a) => {
      let entities = sho_own(s.entities)
      let properties = sho_own(
        entities[sho_entity(entities, "Note")].properties,
      )
      let i = properties.search_by(p => p.name == "at").unwrap()
      properties[i] = { ..properties[i], default_value: Some(NowMs), }
    },
  ),
  (
    "a state machine on a column",
    (s, _a) => {
      sho_own(s.computation_bindings).push(
        @core.ComputationBinding::new(
          id=Some("put_in"),
          target=@core.BindingTarget::Property(record="Note", property="other"),
          spec=RecordStateMachine(
            @core.RecordStateMachineSpec::new(
              state_property="other",
              states=[@core.StateNodeSpec::new("put in")],
              initial_state="put in",
              transfers=[],
            ),
          ),
        ),
      )
    },
  ),
  (
    "a retention",
    (s, _a) => {
      let entities = sho_own(s.entities)
      let i = sho_entity(entities, "Note")
      entities[i] = {
        ..entities[i],
        retention: Some(
          Cap(partition_by=[], retain_latest=0, order_by=["text"], ttl=None),
        ),
      }
    },
  ),
  ("the policies", (s, _a) => sho_own(s.policy_bindings).clear()),
  ("the side effects", (s, _a) => sho_own(s.side_effects).clear()),
  (
    "whether the event is kept",
    (s, _a) => {
      sho_plan_of_add(s, p => { ..p, persist_interaction_event: false, })
    },
  ),
  (
    "the way an interaction is run",
    (s, _a) => sho_plan_of_add(s, p => { ..p, execution_mode: ReadOnlyQuery, }),
  ),
  (
    "the list of a condition",
    (_s, allowed) => allowed.push(Json::string("guest")),
  ),
]

///|
/// The changes after which the kernel does something else than was declared.
async fn sho_followed(
  body : async (async (&@driver.DatabaseDriver) -> Unit) -> Unit,
) -> Array[String] {
  let followed : Array[String] = []
  for pair in sho_changes {
    let (name, change) = pair
    body(async fn(driver) {
      let said : Array[String] = []
      let end = sho_said(async fn() { sho_seen(driver, change, said) })
      if end != "went through" {
        said.push(end)
      }
      if said.join("\n") != sho_declared {
        let declared = sho_declared
          .split("\n")
          .map(l => l.to_owned())
          .to_array()
        let other = said.filter(line => !declared.contains(line))
        followed.push("\{name}: \{other.join("; ")}")
      }
    })
  }
  followed
}

///|
async test "a schema handed out and changed: the kernel does what was declared (sqlite)" {
  let followed = sho_followed(async fn(run) {
    let driver = @driver.SqliteDriver::open_memory()
    run(driver)
    @driver.DatabaseDriver::close(driver)
  })
  for line in followed {
    println(line)
  }
  assert_eq(followed.length(), 0)
}

///|
async test "a schema handed out and changed: the kernel does what was declared (postgres)" {
  let followed = sho_followed(async fn(run) {
    @driver.with_isolated_pg_db("sho", async fn(driver) { run(driver) })
  })
  for line in followed {
    println(line)
  }
  assert_eq(followed.length(), 0)
}

///|
/// The definition of an asynchronous computation, which the application keeps after it gave it
/// to an engine: how many tasks there are after a row was made and after it was changed.
async fn sho_tasks(
  driver : &@driver.DatabaseDriver,
  change : (@async_computations.AsyncComputationDef) -> Unit,
) -> String {
  let config = @core.AsyncConfig::new()
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "definition",
      entities=[
        @core.Entity::new(
          "Note",
          properties=["text", "other", "rated"].map(name => {
            @core.Property::string(name, nullable=true)
          }),
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("rate"),
          target=@core.BindingTarget::Property(record="Note", property="rated"),
          spec=@core.ComputationSpec::Custom(
            @core.CustomComputationSpec::new(
              name="rate",
              attribute_query=["text"],
              async_config=Some(config),
            ),
          ),
        ),
      ],
    ),
  ])
  let definition = @async_computations.AsyncComputationDef::new(
    "rate",
    Property(entity="Note", property="rated"),
    config~,
    data_dep_sources=["Note"],
    watched_properties=Map([("Note", ["text"])]),
    resolve_target_ids=Some((_ctx, event) => [event.record_id]),
    compute=(_ctx, _host_id) => Async(args=Json::null(), freshness_key=None),
    async_return=(_ctx, _result, _args) => NoOp,
  )
  let engine = @async_computations.AsyncComputationEngine::new()
  engine.register(definition)
  change(definition)
  let ctrl = @runtime.Controller::new(schema, driver)
  engine.attach(ctrl)
  ctrl.setup()
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  let note = writer.create_fact("Note", Map([("text", sho_text("n"))]))
  let made = engine.list_tasks(driver, "rate").length()
  let _ = writer.update_fact(
    "Note",
    @storage.MatchExp::Eq("id", sho_text(note.id().unwrap_or("-"))),
    Map([("text", sho_text("m"))]),
  )
  "\{made}, then \{engine.list_tasks(driver, "rate").length()}"
}

///|
async test "an asynchronous definition kept and changed: the engine does what was registered" {
  let followed : Array[String] = []
  let changes : Array[
    (String, (@async_computations.AsyncComputationDef) -> Unit),
  ] = [
    ("nothing", _d => ()),
    ("the sources", d => sho_own(d.data_dep_sources.unwrap()).clear()),
    (
      "the watched properties",
      d => ignore(d.watched_properties.insert("Note", ["other"])),
    ),
    (
      "one list of them",
      d => sho_own(d.watched_properties["Note"])[0] = "other",
    ),
  ]
  for pair in changes {
    let (name, change) = pair
    let on = async fn(driver : &@driver.DatabaseDriver) {
      let got = sho_tasks(driver, change)
      if got != "1, then 2" {
        followed.push("\{name}: \{got}")
      }
    }
    let lite = @driver.SqliteDriver::open_memory()
    on(lite)
    @driver.DatabaseDriver::close(lite)
    @driver.with_isolated_pg_db("sho_async", async fn(pg) { on(pg) })
  }
  for line in followed {
    println(line)
  }
  assert_eq(followed.length(), 0)
}
