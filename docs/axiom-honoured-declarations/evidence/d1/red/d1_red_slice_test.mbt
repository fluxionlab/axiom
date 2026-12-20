// d1 design-phase red tests (scratch only). Each test asserts the DESIRED
// behaviour through public API that already exists at baseline 7a476fd, so on
// baseline it must compile and fail at an assertion.
//
// Test-name prefix `d1red_m<N>_<backend>` lets escape-proof select one member.

///|
fn d1r_text(s : String) -> @driver.SqlValue {
  @driver.SqlValue::Text(s)
}

///|
fn d1r_string_item(name : String, required~ : Bool = true) -> @core.PayloadItem {
  @core.PayloadItem::new(
    name,
    @core.PayloadItemType::Scalar(@core.ScalarType::String),
    required~,
  )
}

///|
/// Reads `key` from the `payload_json` text column of an interaction event row.
fn d1r_payload_text(ev : @storage.RecordMutationEvent, key : String) -> String? {
  let rec = match ev.record {
    Some(r) => r
    None => return None
  }
  let raw = match rec.get("payload_json") {
    Some(@driver.SqlValue::Text(s)) => s
    _ => return None
  }
  let j = @json.parse(raw) catch { _ => return None }
  match j {
    Object(m) =>
      match m.get(key) {
        Some(String(s)) => Some(s)
        _ => None
      }
    _ => None
  }
}

// ---------------------------------------------------------------------------
// Group 1 (members 1, 2): `Doc` is created by an EventTrack `Transform`
// subscribed to `CreateDoc`; `FactDoc` is a structurally identical fact entity
// created by an action handler.
// ---------------------------------------------------------------------------

///|
fn d1r_doc_properties() -> Array[@core.Property] {
  [
    @core.Property::string("title"),
    @core.Property::string("owner_id"),
    @core.Property::string(
      "email",
      nullable=true,
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="User",
        subject_key_path="owner_id",
      ),
    ),
    @core.Property::int("created_at", nullable=true),
  ]
}

///|
fn d1r_g1_schema(
  retention : @core.EntityRetention?,
) -> @core.Schema raise @core.SchemaError {
  let user = @core.Entity::new("User", properties=[
    @core.Property::string("name"),
  ])
  let doc = @core.Entity::new(
    "Doc",
    properties=d1r_doc_properties(),
    retention~,
  )
  let fact_doc = @core.Entity::new(
    "FactDoc",
    properties=d1r_doc_properties(),
    retention~,
  )
  let payload = @core.Payload::new([
    d1r_string_item("title"),
    d1r_string_item("email", required=false),
  ])
  @core.Schema::compile([
    @core.SchemaModule::new(
      "d1r_g1_mod",
      entities=[user, doc, fact_doc],
      interactions=[
        @core.Interaction::public(
          name="CreateDoc",
          action=@core.Action::new("createDoc", kind=@core.ActionKind::Create),
          payload=Some(payload),
        ),
        @core.Interaction::public(
          name="CreateFactDoc",
          action=@core.Action::new(
            "createFactDoc",
            kind=@core.ActionKind::Create,
          ),
          payload=Some(payload),
          data=Some(@core.Data::new("FactDoc")),
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("d1r_doc_transform"),
          target=@core.BindingTarget::Entity("Doc"),
          spec=@core.ComputationSpec::Transform(
            @core.TransformSpec::new(
              track=@core.TransformTrack::EventTrack(event_deps=[
                @core.EventDepSpec::for_interactions("on_create", ["CreateDoc"]),
              ]),
              callback_name="d1r_make_doc",
            ),
          ),
        ),
      ],
    ),
  ])
}

///|
fn d1r_g1_controller(
  schema : @core.Schema,
  drv : &@driver.DatabaseDriver,
  clock : @runtime.ManualClock,
) -> @runtime.Controller raise {
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_transform_event("d1r_make_doc", fn(_ctx, ev) {
    let rec = match ev.record {
      Some(r) => r
      None => return []
    }
    let fields : Map[String, @driver.SqlValue] = Map([
      ("title", d1r_text(d1r_payload_text(ev, "title").unwrap_or("<none>"))),
      ("owner_id", rec.get("user_id").unwrap_or(@driver.SqlValue::Null)),
      ("created_at", rec.get("created_at").unwrap_or(@driver.SqlValue::Null)),
    ])
    match d1r_payload_text(ev, "email") {
      Some(e) => fields.set("email", d1r_text(e))
      None => ()
    }
    [@computations.TransformRowOutput::entity(fields)]
  })
  let ctrl = @runtime.Controller::new(
    schema,
    drv,
    clock~,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(cbs),
    ),
  )
  ctrl.register_action("CreateFactDoc", async fn(wctx, ictx) {
    let fields : Map[String, @driver.SqlValue] = Map([
      ("title", ictx.payload.get("title").unwrap_or(@driver.SqlValue::Null)),
      ("owner_id", d1r_text(ictx.user_id.unwrap_or(""))),
      ("created_at", @driver.SqlValue::Int(wctx.now_ms())),
    ])
    match ictx.payload.get("email") {
      Some(e) => fields.set("email", e)
      None => ()
    }
    let _ = wctx.create_fact("FactDoc", fields)
  })
  ctrl
}

///|
fn d1r_ictx(title : String, email? : String) -> @runtime.InteractionContext {
  let payload : Map[String, @driver.SqlValue] = Map([("title", d1r_text(title))])
  match email {
    Some(e) => payload.set("email", d1r_text(e))
    None => ()
  }
  @runtime.InteractionContext::new(user_id=Some("u1"), payload~)
}

///|
/// Member 1: `Entity.retention` Ttl on the event-folded `Doc` removes expired
/// rows exactly as it does on the fact control `FactDoc`.
async fn d1r_m1_run(drv : &@driver.DatabaseDriver) -> Unit {
  let retention = Some(
    @core.EntityRetention::Ttl(
      partition_by=[],
      ttl=@core.RetentionTtl::new(
        timestamp_property="created_at",
        max_age_ms=1_000L,
      ),
    ),
  )
  let schema = d1r_g1_schema(retention)
  let clock = @runtime.ManualClock::new(initial_ms=1_000L)
  let ctrl = d1r_g1_controller(schema, drv, clock)
  ctrl.setup()
  // Two expired rows of each kind at t=1000, one fresh row at t=1_000_000.
  let _ = ctrl.dispatch("CreateDoc", d1r_ictx("old-1"))
  let _ = ctrl.dispatch("CreateDoc", d1r_ictx("old-2"))
  let _ = ctrl.dispatch("CreateFactDoc", d1r_ictx("old-1"))
  let _ = ctrl.dispatch("CreateFactDoc", d1r_ictx("old-2"))
  clock.set(1_000_000L)
  let _ = ctrl.dispatch("CreateDoc", d1r_ictx("fresh"))
  let _ = ctrl.dispatch("CreateFactDoc", d1r_ictx("fresh"))
  assert_eq(ctrl.count("Doc"), 3)
  assert_eq(ctrl.count("FactDoc"), 3)
  let report = ctrl.maintain_entity_retention()
  // Control: the fact entity is pruned.
  assert_eq(ctrl.count("FactDoc"), 1)
  // Desired: the event-folded entity is pruned the same way.
  assert_eq(ctrl.count("Doc"), 1)
  assert_eq(report.removed, 4)
  let remaining = ctrl.find_records("Doc")
  assert_eq(remaining[0].get("title"), Some(d1r_text("fresh")))
}

///|
async test "d1red_m1_sqlite: Entity.retention Ttl prunes an EventTrack Transform-created entity" {
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  d1r_m1_run(drv)
  drv.close()
}

///|
async test "d1red_m1_pg: Entity.retention Ttl prunes an EventTrack Transform-created entity" {
  let _ : Unit = @driver.with_isolated_pg_db("d1r_m1", max_connections=6, async fn(
    pg,
  ) {
    let drv : &@driver.DatabaseDriver = pg
    d1r_m1_run(drv)
  })
}

///|
/// Member 2: `@pii` on the event-folded `Doc` is erased by `erase_subject` in
/// `Erase` mode exactly like on the fact control `FactDoc`.
async fn d1r_m2_run(drv : &@driver.DatabaseDriver) -> Unit {
  let schema = d1r_g1_schema(None)
  let clock = @runtime.ManualClock::new(initial_ms=1_000L)
  let ctrl = d1r_g1_controller(schema, drv, clock)
  ctrl.setup()
  let _ = ctrl.create_fact(
    "User",
    Map([("id", d1r_text("u1")), ("name", d1r_text("alice"))]),
  )
  let _ = ctrl.dispatch(
    "CreateDoc",
    d1r_ictx("hello", email="alice@example.test"),
  )
  let _ = ctrl.dispatch(
    "CreateFactDoc",
    d1r_ictx("hello", email="alice@example.test"),
  )
  assert_eq(ctrl.count("Doc"), 1)
  assert_eq(ctrl.count("FactDoc"), 1)
  let _ = ctrl.erase_subject("User", "u1", @runtime.PiiErasureMode::Erase)
  // Control: the fact entity row of the subject is erased.
  assert_eq(ctrl.count("FactDoc"), 0)
  // Desired: the event-folded entity row of the subject is erased the same way.
  assert_eq(ctrl.count("Doc"), 0)
}

///|
async test "d1red_m2_sqlite: erase_subject Erase removes @pii rows of an EventTrack Transform-created entity" {
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  d1r_m2_run(drv)
  drv.close()
}

///|
async test "d1red_m2_pg: erase_subject Erase removes @pii rows of an EventTrack Transform-created entity" {
  let _ : Unit = @driver.with_isolated_pg_db("d1r_m2", max_connections=6, async fn(
    pg,
  ) {
    let drv : &@driver.DatabaseDriver = pg
    d1r_m2_run(drv)
  })
}

// ---------------------------------------------------------------------------
// Group 2 (members 3, 4): declared column values are honoured on insert.
// ---------------------------------------------------------------------------

///|
fn d1r_m3_schema() -> @core.Schema raise @core.SchemaError {
  let doc = @core.Entity::new("Doc", properties=[
    @core.Property::string("title"),
    @core.Property::string("status", nullable=false),
    @core.Property::int("version", nullable=false),
  ])
  let rsm = @core.RecordStateMachineSpec::new(
    state_property="status",
    version_property=Some("version"),
    states=[
      @core.StateNodeSpec::new("draft"),
      @core.StateNodeSpec::new("published"),
    ],
    initial_state="draft",
    transfers=[
      @core.RecordStateTransferSpec::new(
        current="draft",
        next="published",
        trigger_record=@core.interaction_event_entity_name,
        target_id_path="payload.doc_id",
        trigger_match=Some(
          @core.BoolExp::atom(
            "interaction_name",
            @core.MatchOp::Eq(Json::string("PublishDoc")),
          ),
        ),
      ),
    ],
  )
  @core.Schema::compile([
    @core.SchemaModule::new(
      "d1r_m3_mod",
      entities=[doc],
      interactions=[
        @core.Interaction::public(
          name="CreateDoc",
          action=@core.Action::new("createDoc", kind=@core.ActionKind::Create),
          payload=Some(@core.Payload::new([d1r_string_item("title")])),
        ),
        @core.Interaction::public(
          name="PublishDoc",
          action=@core.Action::new(
            "publishDoc",
            kind=@core.ActionKind::Custom("publish"),
          ),
          payload=Some(@core.Payload::new([d1r_string_item("doc_id")])),
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("d1r_m3_doc_transform"),
          target=@core.BindingTarget::Entity("Doc"),
          spec=@core.ComputationSpec::Transform(
            @core.TransformSpec::new(
              track=@core.TransformTrack::EventTrack(event_deps=[
                @core.EventDepSpec::for_interactions("on_create", ["CreateDoc"]),
              ]),
              callback_name="d1r_m3_make_doc",
            ),
          ),
        ),
        @core.ComputationBinding::new(
          id=Some("d1r_m3_doc_rsm"),
          target=@core.BindingTarget::Properties(record="Doc", properties=[
            "status", "version",
          ]),
          spec=@core.ComputationSpec::RecordStateMachine(rsm),
        ),
      ],
    ),
  ])
}

///|
/// Member 3: an EventTrack-Transform-created entity hosting a
/// `RecordStateMachine` whose state column is NOT NULL: the dispatch succeeds
/// and the `Create` mutation event already carries the initial state and version.
async fn d1r_m3_run(drv : &@driver.DatabaseDriver) -> Unit {
  let schema = d1r_m3_schema()
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_transform_event("d1r_m3_make_doc", fn(_ctx, ev) {
    let title = d1r_payload_text(ev, "title").unwrap_or("<none>")
    // The callback does not supply status/version: the RSM owns them.
    [
      @computations.TransformRowOutput::entity(
        Map([("title", d1r_text(title))]),
      ),
    ]
  })
  let ctrl = @runtime.Controller::new(
    schema,
    drv,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(cbs),
    ),
  )
  ctrl.setup()
  let res = ctrl.dispatch(
    "CreateDoc",
    @runtime.InteractionContext::new(
      user_id=Some("u1"),
      payload=Map([("title", d1r_text("hello"))]),
    ),
  ) catch {
    err => fail("dispatch(CreateDoc) raised: " + @debug.to_string(err))
  }
  assert_true(res.error is None)
  let creates = res.mutations.filter(fn(e) {
    e.kind == @core.MutationEventKind::Create && e.record_name == "Doc"
  })
  assert_eq(creates.length(), 1)
  let rec = creates[0].record.unwrap()
  assert_eq(rec.get("status"), Some(d1r_text("draft")))
  assert_eq(rec.get("version"), Some(@driver.SqlValue::Int(0L)))
  assert_eq(ctrl.count("Doc"), 1)
}

///|
async test "d1red_m3_sqlite: Transform-created RSM host with NOT NULL state inserts with initial state" {
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  d1r_m3_run(drv)
  drv.close()
}

///|
async test "d1red_m3_pg: Transform-created RSM host with NOT NULL state inserts with initial state" {
  let _ : Unit = @driver.with_isolated_pg_db("d1r_m3", max_connections=6, async fn(
    pg,
  ) {
    let drv : &@driver.DatabaseDriver = pg
    d1r_m3_run(drv)
  })
}

///|
/// Member 4: `DefaultValueSpec::NowMs` is filled with the dispatch clock when
/// an action handler's `create_fact` omits the key.
async fn d1r_m4_run(drv : &@driver.DatabaseDriver) -> Unit {
  let stamp = @core.Entity::new("Stamp", properties=[
    @core.Property::string("label"),
    @core.Property::int(
      "created_at",
      nullable=true,
      default_value=Some(@core.DefaultValueSpec::NowMs),
    ),
  ])
  let schema = @core.Schema::compile([
    @core.SchemaModule::new("d1r_m4_mod", entities=[stamp], interactions=[
      @core.Interaction::public(
        name="MakeStamp",
        action=@core.Action::new("makeStamp", kind=@core.ActionKind::Create),
      ),
    ]),
  ])
  let clock = @runtime.ManualClock::new(initial_ms=5_000L)
  let ctrl = @runtime.Controller::new(schema, drv, clock~)
  ctrl.register_action("MakeStamp", async fn(wctx, _ictx) {
    let _ = wctx.create_fact("Stamp", Map([("label", d1r_text("handler"))]))
  })
  ctrl.setup()
  let _ = ctrl.dispatch("MakeStamp", @runtime.InteractionContext::new())
  let rows = ctrl.find_records("Stamp")
  assert_eq(rows.length(), 1)
  assert_eq(rows[0].get("created_at"), Some(@driver.SqlValue::Int(5_000L)))
}

///|
async test "d1red_m4_sqlite: DefaultValueSpec::NowMs is filled by create_fact inside a handler" {
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  d1r_m4_run(drv)
  drv.close()
}

///|
async test "d1red_m4_pg: DefaultValueSpec::NowMs is filled by create_fact inside a handler" {
  let _ : Unit = @driver.with_isolated_pg_db("d1r_m4", max_connections=6, async fn(
    pg,
  ) {
    let drv : &@driver.DatabaseDriver = pg
    d1r_m4_run(drv)
  })
}

// ---------------------------------------------------------------------------
// Group 3 (member 5): isolation of handler-backed interactions.
// ---------------------------------------------------------------------------

///|
/// Member 5: a non-Get interaction with a registered action handler, in a schema
/// containing a `requires_serializable` binding, runs at Serializable and the
/// handler observes the same isolation.
async fn d1r_m5_run(drv : &@driver.DatabaseDriver) -> Unit {
  let item = @core.Entity::new("Item", properties=[
    @core.Property::string("name"),
  ])
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "d1r_m5_mod",
      entities=[item],
      dictionaries=[
        @core.RealDictionary::new("item_count", @core.ScalarType::Int),
      ],
      interactions=[
        // No `data` declared: the handler's write set is invisible to the planner.
        @core.Interaction::public(
          name="TouchItem",
          action=@core.Action::new("touchItem", kind=@core.ActionKind::Create),
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("d1r_m5_item_count"),
          target=@core.BindingTarget::Global("item_count"),
          spec=@core.ComputationSpec::Count(
            @core.CountSpec::new(record_name="Item"),
          ),
          requires_serializable=true,
        ),
      ],
    ),
  ])
  let ctrl = @runtime.Controller::new(
    schema,
    drv,
    registry=@computations.builtin_computation_registry(schema),
  )
  let seen : Ref[@driver.IsolationLevel?] = Ref(None)
  ctrl.register_action("TouchItem", async fn(wctx, _ictx) {
    seen.val = Some(wctx.current_isolation())
    let _ = wctx.create_fact("Item", Map([("name", d1r_text("one"))]))
  })
  ctrl.setup()
  let res = ctrl.dispatch("TouchItem", @runtime.InteractionContext::new())
  assert_eq(ctrl.count("Item"), 1)
  assert_eq(res.isolation, @driver.IsolationLevel::Serializable)
  assert_eq(seen.val, Some(@driver.IsolationLevel::Serializable))
}

///|
async test "d1red_m5_sqlite: handler-backed interaction runs Serializable when a binding requires it" {
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  d1r_m5_run(drv)
  drv.close()
}

///|
async test "d1red_m5_pg: handler-backed interaction runs Serializable when a binding requires it" {
  let _ : Unit = @driver.with_isolated_pg_db("d1r_m5", max_connections=6, async fn(
    pg,
  ) {
    let drv : &@driver.DatabaseDriver = pg
    d1r_m5_run(drv)
  })
}
