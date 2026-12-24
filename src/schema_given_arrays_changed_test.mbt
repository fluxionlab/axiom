///|
/// The declarations are written with arrays, maps and JSON the application may keep. The kernel
/// goes by what they held when they were given: what the application makes of them once the
/// schema is compiled does not reach it. Only constructors that take an ordinary array, map or
/// JSON are used here.

///|
fn sga_text(value : String) -> @driver.SqlValue {
  @driver.SqlValue::Text(value)
}

///|
/// What the application kept.
priv struct SgaKept {
  properties : Array[@core.Property]
  items : Array[@core.PayloadItem]
  sent : Array[String]
  kinds : Array[@core.MutationEventKind]
  tags : Array[Json]
  watched : Map[String, Array[String]]
}

///|
fn sga_kept() -> SgaKept {
  {
    properties: [
      @core.Property::string("text"),
      @core.Property::string("other", nullable=true),
      @core.Property::timestamp("at", nullable=true),
      @core.Property::string("src_id", nullable=true),
      @core.Property::json("tags", nullable=true),
      @core.Property::string("rated", nullable=true),
    ],
    items: [
      @core.PayloadItem::new(
        "role",
        @core.PayloadItemType::Scalar(String),
        required=true,
      ),
    ],
    sent: ["text"],
    kinds: [Create],
    tags: [Json::string("a")],
    watched: Map([("Note", ["text"])]),
  }
}

///|
fn sga_schema(kept : SgaKept, config : @core.AsyncConfig) -> @core.Schema raise {
  @core.Schema::compile([
    @core.SchemaModule::new(
      "given",
      entities=[
        @core.Entity::new("Src", properties=[
          @core.Property::json("tags", nullable=true),
        ]),
        @core.Entity::new("Note", properties=kept.properties),
      ],
      interactions=[
        @core.Interaction::public(
          name="add",
          action=@core.Action::new("add", kind=@core.ActionKind::Create),
        ),
        @core.Interaction::public(
          name="edit",
          action=@core.Action::new("edit", kind=@core.ActionKind::Update),
        ),
        @core.Interaction::public(
          name="ask",
          action=@core.Action::new("ask", kind=@core.ActionKind::Create),
          payload=Some(@core.Payload::new(kept.items)),
        ),
      ],
      side_effects=[
        @core.RecordMutationSideEffect::new(
          name="told",
          record_name="Note",
          handler_name="told",
          mutation_types=kept.kinds,
        ),
      ],
      outboxes=[
        @core.OutboxSpec::new(
          name="noted",
          topic="noted",
          source_record="Note",
          payload_fields=kept.sent,
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("tags_of_src"),
          target=@core.BindingTarget::Property(record="Note", property="tags"),
          spec=@core.ComputationSpec::Lookup(
            @core.LookupSpec::new(
              pointer_property="src_id",
              target_entity="Src",
              projections=[
                @core.LookupProjectionField::new(
                  host_property="tags",
                  target_property="tags",
                  default_value=Some(Json::array(kept.tags)),
                ),
              ],
            ),
          ),
        ),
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
}

///|
async fn sga_told(call : async () -> Unit) -> String noraise {
  try call() catch {
    err => {
      let text = Debug::to_repr(err).to_string()
      if text.contains("role") {
        "refused for role"
      } else {
        text
      }
    }
  } noraise {
    _ => "went through"
  }
}

///|
fn sga_shown(value : @driver.SqlValue?) -> String {
  match value {
    Some(Text(s)) => s
    Some(Int(n)) => n.to_string()
    None | Some(Null) => "-"
    Some(other) => @debug.to_string(other)
  }
}

///|
/// Everything the kernel does with the declarations when `change` had its turn between the
/// compilation and the making of the controller.
async fn sga_seen(
  driver : &@driver.DatabaseDriver,
  change : (SgaKept) -> Unit,
) -> Array[String] {
  let kept = sga_kept()
  let config = @core.AsyncConfig::new()
  let schema = sga_schema(kept, config)
  let engine = @async_computations.AsyncComputationEngine::new()
  engine.register(
    @async_computations.AsyncComputationDef::new(
      "rate",
      Property(entity="Note", property="rated"),
      config~,
      data_dep_sources=["Note"],
      watched_properties=kept.watched,
      resolve_target_ids=Some((_ctx, event) => [event.record_id]),
      compute=(_ctx, _host_id) => Async(args=Json::null(), freshness_key=None),
      async_return=(_ctx, _result, _args) => NoOp,
    ),
  )
  change(kept)
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    clock=@runtime.ManualClock::new(initial_ms=1_700_000_000_000L),
    registry=@computations.builtin_computation_registry(schema),
  )
  let outbox = @async_computations.OutboxEngine::new(schema)
  outbox.attach(ctrl)
  engine.attach(ctrl)
  let told = Ref(0)
  ctrl.register_side_effect_handler("told", (_ctx, _event) => {
    told.val += 1
    None
  })
  let made = Ref("")
  ctrl.register_action("add", async fn(writer, _ctx) {
    made.val = writer
      .create_fact(
        "Note",
        Map([("text", sga_text("n")), ("other", sga_text("o"))]),
      )
      .id()
      .unwrap_or("-")
  })
  ctrl.register_action("edit", async fn(writer, _ctx) {
    let _ = writer.update_fact(
      "Note",
      @storage.MatchExp::Eq("id", sga_text(made.val)),
      Map([("text", sga_text("m"))]),
    )
  })
  ctrl.register_action("ask", (_writer, _ctx) => ())
  ctrl.setup()
  let send = async fn(name : String) {
    sga_told(async fn() {
      let _ = ctrl.dispatch(name, @runtime.InteractionContext::new())
    })
  }
  let said : Array[String] = []
  said.push("add \{send("add")}")
  said.push("told \{told.val}")
  let before = engine.list_tasks(driver, "rate").length()
  said.push("edit \{send("edit")}")
  let after = engine.list_tasks(driver, "rate").length()
  said.push("tasks \{before}, then \{after}")
  said.push("ask without a role \{send("ask")}")
  for note in ctrl.find_records("Note") {
    said.push(
      "note at \{sga_shown(note.get("at"))}, tags \{sga_shown(note.get("tags"))}",
    )
  }
  for entry in outbox.list_entries(driver, topic=Some("noted")) {
    said.push("sent \{entry.payload.stringify()}")
  }
  said
}

///|
let sga_declared : Array[String] = [
  "add went through", "told 1", "edit went through", "tasks 1, then 2", "ask without a role refused for role",
  "note at -, tags [\"a\"]", "sent {\"text\":\"n\"}",
]

///|
let sga_changes : Array[(String, (SgaKept) -> Unit)] = [
  ("nothing", _k => ()),
  (
    "the properties of an entity",
    k => {
      k.properties[2] = @core.Property::timestamp(
        "at",
        nullable=true,
        default_value=Some(NowMs),
      )
    },
  ),
  ("the items of a payload", k => k.items.clear()),
  ("the fields an outbox sends", k => k.sent.push("other")),
  ("the mutations a side effect waits for", k => k.kinds[0] = Delete),
  ("the default of a lookup, a JSON array", k => k.tags.push(Json::string("b"))),
  ("the properties a computation watches", k => k.watched["Note"] = ["other"]),
  (
    "one list of the properties a computation watches",
    k => k.watched["Note"][0] = "other",
  ),
]

///|
/// The changes after which the kernel does something else than was declared.
async fn sga_followed(
  body : async (async (&@driver.DatabaseDriver) -> Unit) -> Unit,
) -> Array[String] {
  let followed : Array[String] = []
  for pair in sga_changes {
    let (name, change) = pair
    body(async fn(driver) {
      let other = sga_seen(driver, change).filter(line => {
        !sga_declared.contains(line)
      })
      if !other.is_empty() {
        followed.push("\{name}: \{other.join("; ")}")
      }
    })
  }
  followed
}

///|
async test "arrays kept from the declarations: changed later, they do not reach the kernel (sqlite)" {
  let followed = sga_followed(async fn(run) {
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
async test "arrays kept from the declarations: changed later, they do not reach the kernel (postgres)" {
  let followed = sga_followed(async fn(run) {
    @driver.with_isolated_pg_db("sga", async fn(driver) { run(driver) })
  })
  for line in followed {
    println(line)
  }
  assert_eq(followed.length(), 0)
}
