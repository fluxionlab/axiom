// Insert-time materialization of `RecordStateMachine` initial state and initial
// version on the remaining row-insert paths of the runtime:
//
// - the interaction event row written into a dedicated event entity
//   (`Interaction.event_entity_name`);
// - rows inserted by a `KeyedProjection` (natural-key upsert of a
//   computation-owned entity);
// - links with properties inserted into a computation-owned relation;
// - group host rows created by `auto_create_host` (natural-key ensure).
//
// On every such path the `Create` mutation event must already carry the initial
// state and the initial version, no `Update` may follow merely to fill them in,
// and a state column declared `nullable=false` must be insertable. The shared
// helpers (`itrs_*`) live in `insert_time_rsm_initial_state_test.mbt`.

///|
/// Renders the mutation events on `record_name`, in emission order. A `Create`
/// is rendered as `Create(status=<state>,version=<version>)`; an `Update` also
/// lists its changed keys, as `Update[k1,k2](status=..,version=..)`, so that an
/// update which only fills in the state machine's columns is visible.
fn itrsp_shape(
  events : Array[@storage.RecordMutationEvent],
  record_name : String,
) -> String {
  let parts : Array[String] = []
  for e in events {
    if e.record_name == record_name {
      let (status, version) = match e.record {
        Some(r) => (itrs_value(r.get("status")), itrs_value(r.get("version")))
        None => ("<no record>", "<no record>")
      }
      let kind = @debug.to_string(e.kind)
      let keys = if kind == "Update" {
        let sorted = e.changed_keys.copy()
        sorted.sort()
        "[" + sorted.join(",") + "]"
      } else {
        ""
      }
      parts.push(
        kind + keys + "(status=" + status + ",version=" + version + ")",
      )
    }
  }
  parts.join(";")
}

///|
fn itrsp_id_of(
  events : Array[@storage.RecordMutationEvent],
  record_name : String,
) -> String raise {
  let found = events.filter(fn(e) { e.record_name == record_name })
  if found.length() == 0 {
    fail("no mutation event on " + record_name)
  }
  found[0].record_id
}

///|
async fn itrsp_dispatch(
  ctrl : @runtime.Controller,
  interaction : String,
  payload : Map[String, @driver.SqlValue],
) -> @runtime.DispatchResult {
  let res = ctrl.dispatch(
    interaction,
    @runtime.InteractionContext::new(user_id=Some("u1"), payload~),
  ) catch {
    err =>
      fail("dispatch(" + interaction + ") raised: " + @debug.to_string(err))
  }
  assert_true(res.error is None)
  res
}

///|
/// Renders the stored rows of `record` as `<label>:<status>:<version>`, sorted,
/// joined by `;`, where `<label>` is the value of `label_property`. With
/// `relation`, `record` is a relation and its links are read.
async fn itrsp_stored(
  ctrl : @runtime.Controller,
  record : String,
  label_property : String,
  relation~ : Bool = false,
) -> String {
  let recs = if relation {
    ctrl.find_relations(record) catch {
      err =>
        fail("find_relations(" + record + ") raised: " + @debug.to_string(err))
    }
  } else {
    ctrl.find_records(record) catch {
      err =>
        fail("find_records(" + record + ") raised: " + @debug.to_string(err))
    }
  }
  let parts : Array[String] = []
  for r in recs {
    parts.push(
      itrs_value(r.get(label_property)) +
      ":" +
      itrs_value(r.get("status")) +
      ":" +
      itrs_value(r.get("version")),
    )
  }
  parts.sort()
  parts.join(";")
}

///|
/// Runs `body` on an in-memory SQLite driver and closes it.
async fn itrsp_on_sqlite(
  body : async (&@driver.DatabaseDriver) -> Unit,
) -> Unit {
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  body(drv)
  drv.close()
}

///|
/// Runs `body` on an isolated PostgreSQL test database.
async fn itrsp_on_pg(
  label : String,
  body : async (&@driver.DatabaseDriver) -> Unit,
) -> Unit {
  let _ : Unit = @driver.with_isolated_pg_db(label, max_connections=6, async fn(
    pg,
  ) {
    let drv : &@driver.DatabaseDriver = pg
    body(drv)
  })
}

// ---------------------------------------------------------------------------
// Path: the interaction event row of a dedicated event entity.
// ---------------------------------------------------------------------------

///|
fn itrsp_event_row_schema(
  state_nullable : Bool,
) -> @core.Schema raise @core.SchemaError {
  // Dedicated event entity: the interaction event columns, plus a column read
  // by `initial_state_rules` and the state machine's columns.
  let doc_event = @core.Entity::new("DocEvent", properties=[
    @core.Property::string("interaction_name"),
    @core.Property::string("user_id", nullable=true),
    @core.Property::string("payload_json"),
    @core.Property::int("created_at"),
    @core.Property::string("priority", nullable=true),
    @core.Property::string("status", nullable=state_nullable),
    @core.Property::int("version", nullable=state_nullable),
  ])
  @core.Schema::compile([
    @core.SchemaModule::new(
      "itrsp_event_row_mod",
      entities=[doc_event],
      interactions=[
        @core.Interaction::public(
          name="PingDoc",
          action=@core.Action::new("pingDoc", kind=@core.ActionKind::Create),
          payload=Some(@core.Payload::new([itrs_string_item("title")])),
          event_entity_name="DocEvent",
        ),
        itrs_advance_interaction("CloseDocEvent"),
      ],
      computation_bindings=[
        itrs_state_machine_binding(
          "itrsp_doc_event_rsm", "DocEvent", "CloseDocEvent",
        ),
      ],
    ),
  ])
}

///|
async fn itrsp_event_row_run(
  drv : &@driver.DatabaseDriver,
  state_nullable : Bool,
) -> Unit {
  let schema = itrsp_event_row_schema(state_nullable)
  let ctrl = @runtime.Controller::new(
    schema,
    drv,
    registry=@computations.builtin_computation_registry(schema),
  )
  ctrl.setup()
  let first = itrsp_dispatch(ctrl, "PingDoc", Map([("title", itrs_text("a"))]))
  assert_eq(
    itrsp_shape(first.mutations, "DocEvent"),
    "Create(status=open,version=0)",
  )
  let second = itrsp_dispatch(ctrl, "PingDoc", Map([("title", itrs_text("b"))]))
  assert_eq(
    itrsp_shape(second.mutations, "DocEvent"),
    "Create(status=open,version=0)",
  )
  assert_eq(
    itrsp_stored(ctrl, "DocEvent", "interaction_name"),
    "PingDoc:open:0;PingDoc:open:0",
  )
  // The state machine advances the event row from its initial state.
  let closed = itrsp_dispatch(
    ctrl,
    "CloseDocEvent",
    Map([("record_id", itrs_text(itrsp_id_of(first.mutations, "DocEvent")))]),
  )
  assert_eq(
    itrsp_shape(closed.mutations, "DocEvent"),
    "Update[status,version](status=closed,version=1)",
  )
  assert_eq(
    itrsp_stored(ctrl, "DocEvent", "interaction_name"),
    "PingDoc:open:0;PingDoc:closed:1",
  )
}

///|
async test "insert-time RSM initial state paths: interaction event row with NOT NULL state columns (sqlite)" {
  itrsp_on_sqlite(async fn(drv) { itrsp_event_row_run(drv, false) })
}

///|
async test "insert-time RSM initial state paths: interaction event row with nullable state columns (sqlite)" {
  itrsp_on_sqlite(async fn(drv) { itrsp_event_row_run(drv, true) })
}

///|
async test "insert-time RSM initial state paths: interaction event row with NOT NULL state columns (pg)" {
  itrsp_on_pg("itrsp_ev_nn", async fn(drv) { itrsp_event_row_run(drv, false) })
}

///|
async test "insert-time RSM initial state paths: interaction event row with nullable state columns (pg)" {
  itrsp_on_pg("itrsp_ev_nl", async fn(drv) { itrsp_event_row_run(drv, true) })
}

// ---------------------------------------------------------------------------
// Path: rows upserted by natural key by a `KeyedProjection`.
// ---------------------------------------------------------------------------

///|
fn itrsp_keyed_schema(
  state_nullable : Bool,
) -> @core.Schema raise @core.SchemaError {
  let source = @core.Entity::new("SlotSource", properties=[
    @core.Property::string("code"),
    @core.Property::string("title"),
    @core.Property::string("priority", nullable=true),
  ])
  let slot = @core.Entity::new("Slot", properties=[
    @core.Property::string("code"),
    @core.Property::string("title"),
    @core.Property::string("priority", nullable=true),
    @core.Property::string("status", nullable=state_nullable),
    @core.Property::int("version", nullable=state_nullable),
  ])
  @core.Schema::compile([
    @core.SchemaModule::new(
      "itrsp_keyed_mod",
      entities=[source, slot],
      interactions=[
        @core.Interaction::public(
          name="CreateSlotSource",
          action=@core.Action::new(
            "createSlotSource",
            kind=@core.ActionKind::Create,
          ),
          payload=Some(
            @core.Payload::new([
              itrs_string_item("code"),
              itrs_string_item("title"),
              itrs_string_item("priority", required=false),
            ]),
          ),
        ),
        @core.Interaction::public(
          name="RenameSlotSource",
          action=@core.Action::new(
            "renameSlotSource",
            kind=@core.ActionKind::Update,
          ),
          payload=Some(
            @core.Payload::new([
              itrs_string_item("source_id"),
              itrs_string_item("title"),
            ]),
          ),
        ),
        itrs_advance_interaction("CloseSlot"),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("itrsp_slot_projection"),
          target=@core.BindingTarget::Entity("Slot"),
          spec=@core.ComputationSpec::KeyedProjection(
            @core.KeyedProjectionSpec::single_source(
              record_name="SlotSource",
              key_properties=["code"],
              callback_name="itrsp_slot_rows",
              attribute_query=["code", "title", "priority"],
            ),
          ),
        ),
        itrs_state_machine_binding("itrsp_slot_rsm", "Slot", "CloseSlot"),
      ],
    ),
  ])
}

///|
async fn itrsp_keyed_run(
  drv : &@driver.DatabaseDriver,
  state_nullable : Bool,
) -> Unit {
  let schema = itrsp_keyed_schema(state_nullable)
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_keyed_projection("itrsp_slot_rows", fn(
    _ctx,
    _alias,
    rec,
    _deps,
  ) {
    // The callback supplies neither `status` nor `version`: the state machine
    // owns them.
    let fields : Map[String, @driver.SqlValue] = Map([
      ("code", rec.get("code").unwrap_or(@driver.SqlValue::Null)),
      ("title", rec.get("title").unwrap_or(@driver.SqlValue::Null)),
    ])
    match rec.get("priority") {
      Some(@driver.SqlValue::Text(p)) => fields.set("priority", itrs_text(p))
      _ => ()
    }
    [@computations.TransformRowOutput::entity(fields)]
  })
  let ctrl = @runtime.Controller::new(
    schema,
    drv,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(cbs),
    ),
  )
  ctrl.register_action("CreateSlotSource", async fn(wctx, ictx) {
    let data : Map[String, @driver.SqlValue] = Map([])
    ictx.payload.each(fn(k, v) { data.set(k, v) })
    let _ = wctx.create_fact("SlotSource", data)
  })
  ctrl.register_action("RenameSlotSource", async fn(wctx, ictx) {
    let id = ictx.payload.get("source_id").unwrap_or(@driver.SqlValue::Null)
    let title = ictx.payload.get("title").unwrap_or(@driver.SqlValue::Null)
    let _ = wctx.update_fact(
      "SlotSource",
      @storage.MatchExp::Eq("id", id),
      Map([("title", title)]),
    )
  })
  ctrl.setup()

  let plain = itrsp_dispatch(
    ctrl,
    "CreateSlotSource",
    Map([("code", itrs_text("p")), ("title", itrs_text("plain"))]),
  )
  assert_eq(
    itrsp_shape(plain.mutations, "Slot"),
    "Create(status=open,version=0)",
  )
  let urgent = itrsp_dispatch(
    ctrl,
    "CreateSlotSource",
    Map([
      ("code", itrs_text("u")),
      ("title", itrs_text("urgent")),
      ("priority", itrs_text("urgent")),
    ]),
  )
  assert_eq(
    itrsp_shape(urgent.mutations, "Slot"),
    "Create(status=escalated,version=0)",
  )
  assert_eq(
    itrsp_stored(ctrl, "Slot", "title"),
    "plain:open:0;urgent:escalated:0",
  )

  let closed = itrsp_dispatch(
    ctrl,
    "CloseSlot",
    Map([("record_id", itrs_text(itrsp_id_of(plain.mutations, "Slot")))]),
  )
  assert_eq(
    itrsp_shape(closed.mutations, "Slot"),
    "Update[status,version](status=closed,version=1)",
  )

  // Re-projecting an existing key goes through the projection's locked update
  // of the existing row, not through the natural-key upsert: only the projected
  // columns change, and the state and version the machine reached are kept.
  let renamed = itrsp_dispatch(
    ctrl,
    "RenameSlotSource",
    Map([
      ("source_id", itrs_text(itrsp_id_of(plain.mutations, "SlotSource"))),
      ("title", itrs_text("renamed")),
    ]),
  )
  assert_eq(
    itrsp_shape(renamed.mutations, "Slot"),
    "Update[title](status=closed,version=1)",
  )
  assert_eq(
    itrsp_stored(ctrl, "Slot", "title"),
    "renamed:closed:1;urgent:escalated:0",
  )
}

///|
async test "insert-time RSM initial state paths: KeyedProjection row with NOT NULL state columns (sqlite)" {
  itrsp_on_sqlite(async fn(drv) { itrsp_keyed_run(drv, false) })
}

///|
async test "insert-time RSM initial state paths: KeyedProjection row with nullable state columns (sqlite)" {
  itrsp_on_sqlite(async fn(drv) { itrsp_keyed_run(drv, true) })
}

///|
async test "insert-time RSM initial state paths: KeyedProjection row with NOT NULL state columns (pg)" {
  itrsp_on_pg("itrsp_kp_nn", async fn(drv) { itrsp_keyed_run(drv, false) })
}

///|
async test "insert-time RSM initial state paths: KeyedProjection row with nullable state columns (pg)" {
  itrsp_on_pg("itrsp_kp_nl", async fn(drv) { itrsp_keyed_run(drv, true) })
}

// ---------------------------------------------------------------------------
// Path: links with properties inserted into a computation-owned relation.
// ---------------------------------------------------------------------------

///|
fn itrsp_relation_schema(
  state_nullable : Bool,
) -> @core.Schema raise @core.SchemaError {
  let doc = @core.Entity::new("LinkDoc", properties=[
    @core.Property::string("title"),
  ])
  let tag = @core.Entity::new("LinkTag", properties=[
    @core.Property::string("title"),
  ])
  // Many-to-many with properties: stored as a join table.
  let doc_tag = @core.Relation::new(
    name=Some("DocTag"),
    source="LinkDoc",
    source_property="tags",
    target="LinkTag",
    target_property="docs",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::string("label"),
      @core.Property::string("priority", nullable=true),
      @core.Property::string("status", nullable=state_nullable),
      @core.Property::int("version", nullable=state_nullable),
    ],
  )
  let create_item = fn(name : String) {
    @core.Interaction::public(
      name~,
      action=@core.Action::new(name, kind=@core.ActionKind::Create),
      payload=Some(@core.Payload::new([itrs_string_item("title")])),
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "itrsp_relation_mod",
      entities=[doc, tag],
      relations=[doc_tag],
      interactions=[
        create_item("CreateLinkDoc"),
        create_item("CreateLinkTag"),
        @core.Interaction::public(
          name="TagDoc",
          action=@core.Action::new("tagDoc", kind=@core.ActionKind::Create),
          payload=Some(
            @core.Payload::new([
              itrs_string_item("doc_id"),
              itrs_string_item("tag_id"),
              itrs_string_item("label"),
              itrs_string_item("priority", required=false),
            ]),
          ),
        ),
        itrs_advance_interaction("CloseDocTag"),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("itrsp_doc_tag_transform"),
          target=@core.BindingTarget::Relation("DocTag"),
          spec=@core.ComputationSpec::Transform(
            @core.TransformSpec::new(
              track=@core.TransformTrack::EventTrack(event_deps=[
                @core.EventDepSpec::for_interactions("on_tag", ["TagDoc"]),
              ]),
              callback_name="itrsp_doc_tag_links",
            ),
          ),
        ),
        itrs_state_machine_binding("itrsp_doc_tag_rsm", "DocTag", "CloseDocTag"),
      ],
    ),
  ])
}

///|
async fn itrsp_relation_run(
  drv : &@driver.DatabaseDriver,
  state_nullable : Bool,
) -> Unit {
  let schema = itrsp_relation_schema(state_nullable)
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_transform_event("itrsp_doc_tag_links", fn(_ctx, ev) {
    // The callback supplies neither `status` nor `version`: the state machine
    // owns them.
    let props : Map[String, @driver.SqlValue] = Map([
      ("label", itrs_text(itrs_payload_text(ev, "label").unwrap_or("<none>"))),
    ])
    match itrs_payload_text(ev, "priority") {
      Some(p) => props.set("priority", itrs_text(p))
      None => ()
    }
    [
      @computations.TransformRowOutput::relation(
        source_id=itrs_payload_text(ev, "doc_id").unwrap_or(""),
        target_id=itrs_payload_text(ev, "tag_id").unwrap_or(""),
        properties=props,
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
  ctrl.register_action("CreateLinkDoc", async fn(wctx, ictx) {
    let data : Map[String, @driver.SqlValue] = Map([])
    ictx.payload.each(fn(k, v) { data.set(k, v) })
    let _ = wctx.create_fact("LinkDoc", data)
  })
  ctrl.register_action("CreateLinkTag", async fn(wctx, ictx) {
    let data : Map[String, @driver.SqlValue] = Map([])
    ictx.payload.each(fn(k, v) { data.set(k, v) })
    let _ = wctx.create_fact("LinkTag", data)
  })
  ctrl.setup()
  let doc = itrsp_dispatch(
    ctrl,
    "CreateLinkDoc",
    Map([("title", itrs_text("doc"))]),
  )
  let doc_id = itrsp_id_of(doc.mutations, "LinkDoc")
  let tag_a = itrsp_dispatch(
    ctrl,
    "CreateLinkTag",
    Map([("title", itrs_text("a"))]),
  )
  let tag_b = itrsp_dispatch(
    ctrl,
    "CreateLinkTag",
    Map([("title", itrs_text("b"))]),
  )

  let plain = itrsp_dispatch(
    ctrl,
    "TagDoc",
    Map([
      ("doc_id", itrs_text(doc_id)),
      ("tag_id", itrs_text(itrsp_id_of(tag_a.mutations, "LinkTag"))),
      ("label", itrs_text("plain")),
    ]),
  )
  assert_eq(
    itrsp_shape(plain.mutations, "DocTag"),
    "Create(status=open,version=0)",
  )
  let urgent = itrsp_dispatch(
    ctrl,
    "TagDoc",
    Map([
      ("doc_id", itrs_text(doc_id)),
      ("tag_id", itrs_text(itrsp_id_of(tag_b.mutations, "LinkTag"))),
      ("label", itrs_text("urgent")),
      ("priority", itrs_text("urgent")),
    ]),
  )
  assert_eq(
    itrsp_shape(urgent.mutations, "DocTag"),
    "Create(status=escalated,version=0)",
  )
  assert_eq(
    itrsp_stored(ctrl, "DocTag", "label", relation=true),
    "plain:open:0;urgent:escalated:0",
  )
  // The state machine advances the link from its initial state.
  let closed = itrsp_dispatch(
    ctrl,
    "CloseDocTag",
    Map([("record_id", itrs_text(itrsp_id_of(plain.mutations, "DocTag")))]),
  )
  assert_eq(
    itrsp_shape(closed.mutations, "DocTag"),
    "Update[status,version](status=closed,version=1)",
  )
  assert_eq(
    itrsp_stored(ctrl, "DocTag", "label", relation=true),
    "plain:closed:1;urgent:escalated:0",
  )
}

///|
async test "insert-time RSM initial state paths: relation link with NOT NULL state columns (sqlite)" {
  itrsp_on_sqlite(async fn(drv) { itrsp_relation_run(drv, false) })
}

///|
async test "insert-time RSM initial state paths: relation link with nullable state columns (sqlite)" {
  itrsp_on_sqlite(async fn(drv) { itrsp_relation_run(drv, true) })
}

///|
async test "insert-time RSM initial state paths: relation link with NOT NULL state columns (pg)" {
  itrsp_on_pg("itrsp_rel_nn", async fn(drv) { itrsp_relation_run(drv, false) })
}

///|
async test "insert-time RSM initial state paths: relation link with nullable state columns (pg)" {
  itrsp_on_pg("itrsp_rel_nl", async fn(drv) { itrsp_relation_run(drv, true) })
}

// ---------------------------------------------------------------------------
// Path: group host rows created by `auto_create_host` (natural-key ensure).
// ---------------------------------------------------------------------------

///|
fn itrsp_host_schema(
  state_nullable : Bool,
) -> @core.Schema raise @core.SchemaError {
  let item = @core.Entity::new("BucketItem", properties=[
    @core.Property::string("code"),
  ])
  let bucket = @core.Entity::new(
    "Bucket",
    properties=[
      @core.Property::string("code"),
      @core.Property::int("cnt", nullable=true),
      @core.Property::string("priority", nullable=true),
      @core.Property::string("status", nullable=state_nullable),
      @core.Property::int("version", nullable=state_nullable),
    ],
    identity=Some(@core.EntityIdentity::new("uk_itrsp_bucket_code", ["code"])),
  )
  @core.Schema::compile([
    @core.SchemaModule::new(
      "itrsp_host_mod",
      entities=[item, bucket],
      interactions=[
        @core.Interaction::public(
          name="CreateBucketItem",
          action=@core.Action::new(
            "createBucketItem",
            kind=@core.ActionKind::Create,
          ),
          payload=Some(@core.Payload::new([itrs_string_item("code")])),
        ),
        itrs_advance_interaction("CloseBucket"),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("itrsp_bucket_count"),
          target=@core.BindingTarget::Property(record="Bucket", property="cnt"),
          spec=@core.ComputationSpec::Count(
            @core.CountSpec::new(record_name="BucketItem"),
          ),
          join_key=Some(
            @core.JoinKeySpec::equi_join([
              @core.KeyEquiJoinPair::new(
                host_property="code",
                source_property="code",
              ),
            ]),
          ),
          auto_create_host=true,
        ),
        itrs_state_machine_binding("itrsp_bucket_rsm", "Bucket", "CloseBucket"),
      ],
    ),
  ])
}

///|
async fn itrsp_host_run(
  drv : &@driver.DatabaseDriver,
  state_nullable : Bool,
) -> Unit {
  let schema = itrsp_host_schema(state_nullable)
  let ctrl = @runtime.Controller::new(
    schema,
    drv,
    registry=@computations.builtin_computation_registry(schema),
  )
  ctrl.register_action("CreateBucketItem", async fn(wctx, ictx) {
    let data : Map[String, @driver.SqlValue] = Map([])
    ictx.payload.each(fn(k, v) { data.set(k, v) })
    let _ = wctx.create_fact("BucketItem", data)
  })
  ctrl.setup()
  let first = itrsp_dispatch(
    ctrl,
    "CreateBucketItem",
    Map([("code", itrs_text("x"))]),
  )
  // The host is created with its initial state and version; the only update
  // that follows is the group count.
  assert_eq(
    itrsp_shape(first.mutations, "Bucket"),
    "Create(status=open,version=0);Update[cnt](status=open,version=0)",
  )
  let second = itrsp_dispatch(
    ctrl,
    "CreateBucketItem",
    Map([("code", itrs_text("x"))]),
  )
  assert_eq(
    itrsp_shape(second.mutations, "Bucket"),
    "Update[cnt](status=open,version=0)",
  )
  assert_eq(itrsp_stored(ctrl, "Bucket", "code"), "x:open:0")
  let closed = itrsp_dispatch(
    ctrl,
    "CloseBucket",
    Map([("record_id", itrs_text(itrsp_id_of(first.mutations, "Bucket")))]),
  )
  assert_eq(
    itrsp_shape(closed.mutations, "Bucket"),
    "Update[status,version](status=closed,version=1)",
  )
  // A further item on the existing host leaves its state untouched.
  let third = itrsp_dispatch(
    ctrl,
    "CreateBucketItem",
    Map([("code", itrs_text("x"))]),
  )
  assert_eq(
    itrsp_shape(third.mutations, "Bucket"),
    "Update[cnt](status=closed,version=1)",
  )
  assert_eq(itrsp_stored(ctrl, "Bucket", "code"), "x:closed:1")
}

///|
async test "insert-time RSM initial state paths: auto-created group host with NOT NULL state columns (sqlite)" {
  itrsp_on_sqlite(async fn(drv) { itrsp_host_run(drv, false) })
}

///|
async test "insert-time RSM initial state paths: auto-created group host with nullable state columns (sqlite)" {
  itrsp_on_sqlite(async fn(drv) { itrsp_host_run(drv, true) })
}

///|
async test "insert-time RSM initial state paths: auto-created group host with NOT NULL state columns (pg)" {
  itrsp_on_pg("itrsp_host_nn", async fn(drv) { itrsp_host_run(drv, false) })
}

///|
async test "insert-time RSM initial state paths: auto-created group host with nullable state columns (pg)" {
  itrsp_on_pg("itrsp_host_nl", async fn(drv) { itrsp_host_run(drv, true) })
}
