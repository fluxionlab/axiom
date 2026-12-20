// Insert-time materialization of `RecordStateMachine` initial state and initial
// version on row-insert paths that are not an action handler `create_fact`:
//
// - rows inserted by an EventTrack or a DataTrack `Transform` (a
//   computation-owned entity);
// - rows inserted by `Controller::dispatch_event_source` into the event
//   source's entity.
//
// On every such path the `Create` mutation event must already carry the initial
// state (resolved through `initial_state_rules`) and the initial version, no
// `Update` may follow merely to fill them in, and a state column declared
// `nullable=false` must be insertable.

///|
fn itrs_text(s : String) -> @driver.SqlValue {
  @driver.SqlValue::Text(s)
}

///|
fn itrs_string_item(
  name : String,
  required~ : Bool = true,
) -> @core.PayloadItem {
  @core.PayloadItem::new(
    name,
    @core.PayloadItemType::Scalar(@core.ScalarType::String),
    required~,
  )
}

///|
fn itrs_value(v : @driver.SqlValue?) -> String {
  match v {
    None | Some(@driver.SqlValue::Null) => "NULL"
    Some(@driver.SqlValue::Text(s)) => s
    Some(@driver.SqlValue::Int(i)) => i.to_string()
    Some(other) => @debug.to_string(other)
  }
}

///|
/// Renders the mutation events on `record_name`, in emission order, as
/// `Kind(status=<state>,version=<version>)` joined by `;`.
fn itrs_shape(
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
      parts.push(
        @debug.to_string(e.kind) +
        "(status=" +
        status +
        ",version=" +
        version +
        ")",
      )
    }
  }
  parts.join(";")
}

///|
/// Renders the stored rows of `entity`, ordered by `title`, as
/// `<title>:<status>:<version>` joined by `;`.
async fn itrs_stored(ctrl : @runtime.Controller, entity : String) -> String {
  let recs = ctrl.find_records(entity) catch {
    err => fail("find_records(" + entity + ") raised: " + @debug.to_string(err))
  }
  let parts : Array[String] = []
  for r in recs {
    parts.push(
      itrs_value(r.get("title")) +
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
/// Reads a top-level text key from the `payload_json` column of an interaction
/// event row.
fn itrs_payload_text(
  ev : @storage.RecordMutationEvent,
  key : String,
) -> String? {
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

///|
/// A `RecordStateMachine` owning `status` and `version` on `record`:
/// `initial_state` is `open`, rows whose `priority` is `urgent` start in
/// `escalated`, and the interaction `advance_interaction` moves either state to
/// `closed`. No state node has a `compute_value` callback, so every initial
/// value is known when the row is inserted.
fn itrs_state_machine_binding(
  id : String,
  record : String,
  advance_interaction : String,
) -> @core.ComputationBinding {
  let advance = fn(current : String) -> @core.RecordStateTransferSpec {
    @core.RecordStateTransferSpec::new(
      current~,
      next="closed",
      trigger_record=@core.interaction_event_entity_name,
      target_id_path="payload.record_id",
      trigger_match=Some(
        @core.BoolExp::atom(
          "interaction_name",
          @core.MatchOp::Eq(Json::string(advance_interaction)),
        ),
      ),
    )
  }
  @core.ComputationBinding::new(
    id=Some(id),
    target=@core.BindingTarget::Properties(record~, properties=[
      "status", "version",
    ]),
    spec=@core.ComputationSpec::RecordStateMachine(
      @core.RecordStateMachineSpec::new(
        state_property="status",
        version_property=Some("version"),
        states=[
          @core.StateNodeSpec::new("open"),
          @core.StateNodeSpec::new("escalated"),
          @core.StateNodeSpec::new("closed"),
        ],
        initial_state="open",
        initial_state_rules=[
          (
            @core.BoolExp::atom(
              "priority",
              @core.MatchOp::Eq(Json::string("urgent")),
            ),
            "escalated",
          ),
        ],
        transfers=[advance("open"), advance("escalated")],
      ),
    ),
  )
}

///|
fn itrs_advance_interaction(name : String) -> @core.Interaction {
  @core.Interaction::public(
    name~,
    action=@core.Action::new(name, kind=@core.ActionKind::Custom(name)),
    payload=Some(@core.Payload::new([itrs_string_item("record_id")])),
  )
}

// ---------------------------------------------------------------------------
// Path 1: rows inserted by an EventTrack `Transform`.
// ---------------------------------------------------------------------------

///|
fn itrs_folded_schema(
  state_nullable : Bool,
) -> @core.Schema raise @core.SchemaError {
  let doc = @core.Entity::new("Doc", properties=[
    @core.Property::string("title"),
    @core.Property::string("priority", nullable=true),
    @core.Property::string("status", nullable=state_nullable),
    @core.Property::int("version", nullable=state_nullable),
  ])
  @core.Schema::compile([
    @core.SchemaModule::new(
      "itrs_folded_mod",
      entities=[doc],
      interactions=[
        @core.Interaction::public(
          name="CreateDoc",
          action=@core.Action::new("createDoc", kind=@core.ActionKind::Create),
          payload=Some(
            @core.Payload::new([
              itrs_string_item("title"),
              itrs_string_item("priority", required=false),
            ]),
          ),
        ),
        itrs_advance_interaction("CloseDoc"),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("itrs_doc_transform"),
          target=@core.BindingTarget::Entity("Doc"),
          spec=@core.ComputationSpec::Transform(
            @core.TransformSpec::new(
              track=@core.TransformTrack::EventTrack(event_deps=[
                @core.EventDepSpec::for_interactions("on_create", ["CreateDoc"]),
              ]),
              callback_name="itrs_make_doc",
            ),
          ),
        ),
        itrs_state_machine_binding("itrs_doc_rsm", "Doc", "CloseDoc"),
      ],
    ),
  ])
}

///|
async fn itrs_folded_run(
  drv : &@driver.DatabaseDriver,
  state_nullable : Bool,
) -> Unit {
  let schema = itrs_folded_schema(state_nullable)
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_transform_event("itrs_make_doc", fn(_ctx, ev) {
    // The callback supplies neither `status` nor `version`: the state machine
    // owns them.
    let fields : Map[String, @driver.SqlValue] = Map([
      ("title", itrs_text(itrs_payload_text(ev, "title").unwrap_or("<none>"))),
    ])
    match itrs_payload_text(ev, "priority") {
      Some(p) => fields.set("priority", itrs_text(p))
      None => ()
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
  ctrl.setup()

  // A row matching no `initial_state_rules` entry starts in `initial_state`.
  let plain = ctrl.dispatch(
    "CreateDoc",
    @runtime.InteractionContext::new(
      user_id=Some("u1"),
      payload=Map([("title", itrs_text("plain"))]),
    ),
  ) catch {
    err => fail("dispatch(CreateDoc plain) raised: " + @debug.to_string(err))
  }
  assert_true(plain.error is None)
  assert_eq(itrs_shape(plain.mutations, "Doc"), "Create(status=open,version=0)")

  // A row matching an `initial_state_rules` entry starts in the rule's state.
  let urgent = ctrl.dispatch(
    "CreateDoc",
    @runtime.InteractionContext::new(
      user_id=Some("u1"),
      payload=Map([
        ("title", itrs_text("urgent")),
        ("priority", itrs_text("urgent")),
      ]),
    ),
  ) catch {
    err => fail("dispatch(CreateDoc urgent) raised: " + @debug.to_string(err))
  }
  assert_true(urgent.error is None)
  assert_eq(
    itrs_shape(urgent.mutations, "Doc"),
    "Create(status=escalated,version=0)",
  )
  assert_eq(itrs_stored(ctrl, "Doc"), "plain:open:0;urgent:escalated:0")

  // The state machine still advances the inserted row from its initial state
  // and version.
  let plain_id = plain.mutations.filter(fn(e) { e.record_name == "Doc" })[0].record_id
  let closed = ctrl.dispatch(
    "CloseDoc",
    @runtime.InteractionContext::new(
      user_id=Some("u1"),
      payload=Map([("record_id", itrs_text(plain_id))]),
    ),
  ) catch {
    err => fail("dispatch(CloseDoc) raised: " + @debug.to_string(err))
  }
  assert_true(closed.error is None)
  assert_eq(
    itrs_shape(closed.mutations, "Doc"),
    "Update(status=closed,version=1)",
  )
  assert_eq(itrs_stored(ctrl, "Doc"), "plain:closed:1;urgent:escalated:0")
}

///|
async test "insert-time RSM initial state: EventTrack Transform row with NOT NULL state columns (sqlite)" {
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  itrs_folded_run(drv, false)
  drv.close()
}

///|
async test "insert-time RSM initial state: EventTrack Transform row with nullable state columns (sqlite)" {
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  itrs_folded_run(drv, true)
  drv.close()
}

///|
async test "insert-time RSM initial state: EventTrack Transform row with NOT NULL state columns (pg)" {
  let _ : Unit = @driver.with_isolated_pg_db(
    "itrs_fold_nn",
    max_connections=6,
    async fn(pg) {
      let drv : &@driver.DatabaseDriver = pg
      itrs_folded_run(drv, false)
    },
  )
}

///|
async test "insert-time RSM initial state: EventTrack Transform row with nullable state columns (pg)" {
  let _ : Unit = @driver.with_isolated_pg_db(
    "itrs_fold_nl",
    max_connections=6,
    async fn(pg) {
      let drv : &@driver.DatabaseDriver = pg
      itrs_folded_run(drv, true)
    },
  )
}

// ---------------------------------------------------------------------------
// Path 1, second caller: rows inserted by a DataTrack `Transform`, which
// inserts through the same computation-owned insert as the EventTrack one.
// ---------------------------------------------------------------------------

///|
fn itrs_projected_schema(
  state_nullable : Bool,
) -> @core.Schema raise @core.SchemaError {
  let note = @core.Entity::new("Note", properties=[
    @core.Property::string("title"),
    @core.Property::string("priority", nullable=true),
  ])
  let card = @core.Entity::new("NoteCard", properties=[
    @core.Property::string("title"),
    @core.Property::string("priority", nullable=true),
    @core.Property::string("status", nullable=state_nullable),
    @core.Property::int("version", nullable=state_nullable),
  ])
  @core.Schema::compile([
    @core.SchemaModule::new(
      "itrs_projected_mod",
      entities=[note, card],
      interactions=[
        @core.Interaction::public(
          name="CreateNote",
          action=@core.Action::new("createNote", kind=@core.ActionKind::Create),
          payload=Some(
            @core.Payload::new([
              itrs_string_item("title"),
              itrs_string_item("priority", required=false),
            ]),
          ),
        ),
        @core.Interaction::public(
          name="RenameNote",
          action=@core.Action::new("renameNote", kind=@core.ActionKind::Update),
          payload=Some(
            @core.Payload::new([
              itrs_string_item("note_id"),
              itrs_string_item("title"),
            ]),
          ),
        ),
        itrs_advance_interaction("CloseCard"),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("itrs_card_transform"),
          target=@core.BindingTarget::Entity("NoteCard"),
          spec=@core.ComputationSpec::Transform(
            @core.TransformSpec::new(
              track=@core.TransformTrack::DataTrack(record_name="Note", attribute_query=[
                "title", "priority",
              ]),
              callback_name="itrs_card_rows",
            ),
          ),
        ),
        itrs_state_machine_binding("itrs_card_rsm", "NoteCard", "CloseCard"),
      ],
    ),
  ])
}

///|
async fn itrs_projected_run(
  drv : &@driver.DatabaseDriver,
  state_nullable : Bool,
) -> Unit {
  let schema = itrs_projected_schema(state_nullable)
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_transform_data("itrs_card_rows", fn(_ctx, rec) {
    let fields : Map[String, @driver.SqlValue] = Map([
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
  ctrl.register_action("CreateNote", async fn(wctx, ictx) {
    let data : Map[String, @driver.SqlValue] = Map([])
    ictx.payload.each(fn(k, v) { data.set(k, v) })
    let _ = wctx.create_fact("Note", data)
  })
  ctrl.register_action("RenameNote", async fn(wctx, ictx) {
    let id = ictx.payload.get("note_id").unwrap_or(@driver.SqlValue::Null)
    let title = ictx.payload.get("title").unwrap_or(@driver.SqlValue::Null)
    let _ = wctx.update_fact(
      "Note",
      @storage.MatchExp::Eq("id", id),
      Map([("title", title)]),
    )
  })
  ctrl.setup()

  let plain = ctrl.dispatch(
    "CreateNote",
    @runtime.InteractionContext::new(
      user_id=Some("u1"),
      payload=Map([("title", itrs_text("plain"))]),
    ),
  ) catch {
    err => fail("dispatch(CreateNote plain) raised: " + @debug.to_string(err))
  }
  assert_true(plain.error is None)
  assert_eq(
    itrs_shape(plain.mutations, "NoteCard"),
    "Create(status=open,version=0)",
  )

  let urgent = ctrl.dispatch(
    "CreateNote",
    @runtime.InteractionContext::new(
      user_id=Some("u1"),
      payload=Map([
        ("title", itrs_text("urgent")),
        ("priority", itrs_text("urgent")),
      ]),
    ),
  ) catch {
    err => fail("dispatch(CreateNote urgent) raised: " + @debug.to_string(err))
  }
  assert_true(urgent.error is None)
  assert_eq(
    itrs_shape(urgent.mutations, "NoteCard"),
    "Create(status=escalated,version=0)",
  )
  assert_eq(itrs_stored(ctrl, "NoteCard"), "plain:open:0;urgent:escalated:0")

  let plain_card_id = plain.mutations.filter(fn(e) {
      e.record_name == "NoteCard"
    })[0].record_id
  let closed = ctrl.dispatch(
    "CloseCard",
    @runtime.InteractionContext::new(
      user_id=Some("u1"),
      payload=Map([("record_id", itrs_text(plain_card_id))]),
    ),
  ) catch {
    err => fail("dispatch(CloseCard) raised: " + @debug.to_string(err))
  }
  assert_true(closed.error is None)
  assert_eq(
    itrs_shape(closed.mutations, "NoteCard"),
    "Update(status=closed,version=1)",
  )

  // Re-projecting an existing row updates it in place: the initial state and
  // version are insert-only and are not applied again.
  let plain_note_id = plain.mutations.filter(fn(e) { e.record_name == "Note" })[0].record_id
  let renamed = ctrl.dispatch(
    "RenameNote",
    @runtime.InteractionContext::new(
      user_id=Some("u1"),
      payload=Map([
        ("note_id", itrs_text(plain_note_id)),
        ("title", itrs_text("renamed")),
      ]),
    ),
  ) catch {
    err => fail("dispatch(RenameNote) raised: " + @debug.to_string(err))
  }
  assert_true(renamed.error is None)
  assert_eq(
    itrs_shape(renamed.mutations, "NoteCard"),
    "Update(status=closed,version=1)",
  )
  assert_eq(
    itrs_stored(ctrl, "NoteCard"),
    "renamed:closed:1;urgent:escalated:0",
  )
}

///|
async test "insert-time RSM initial state: DataTrack Transform row with NOT NULL state columns (sqlite)" {
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  itrs_projected_run(drv, false)
  drv.close()
}

///|
async test "insert-time RSM initial state: DataTrack Transform row with nullable state columns (sqlite)" {
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  itrs_projected_run(drv, true)
  drv.close()
}

///|
async test "insert-time RSM initial state: DataTrack Transform row with NOT NULL state columns (pg)" {
  let _ : Unit = @driver.with_isolated_pg_db(
    "itrs_proj_nn",
    max_connections=6,
    async fn(pg) {
      let drv : &@driver.DatabaseDriver = pg
      itrs_projected_run(drv, false)
    },
  )
}

///|
async test "insert-time RSM initial state: DataTrack Transform row with nullable state columns (pg)" {
  let _ : Unit = @driver.with_isolated_pg_db(
    "itrs_proj_nl",
    max_connections=6,
    async fn(pg) {
      let drv : &@driver.DatabaseDriver = pg
      itrs_projected_run(drv, true)
    },
  )
}

// ---------------------------------------------------------------------------
// Path 2: rows inserted by `Controller::dispatch_event_source`.
// ---------------------------------------------------------------------------

///|
fn itrs_event_source_schema(
  state_nullable : Bool,
  natural_key~ : Bool = false,
) -> @core.Schema raise @core.SchemaError {
  let ticket = @core.Entity::new(
    "Ticket",
    properties=[
      @core.Property::string("title", nullable=false),
      @core.Property::string("priority", nullable=true),
      @core.Property::string("user_id"),
      @core.Property::int("created_at"),
      @core.Property::string("status", nullable=state_nullable),
      @core.Property::int("version", nullable=state_nullable),
    ],
    identity=if natural_key {
      Some(@core.EntityIdentity::new("ticket_by_title", ["title"]))
    } else {
      None
    },
  )
  @core.Schema::compile([
    @core.SchemaModule::new(
      "itrs_event_source_mod",
      entities=[ticket],
      event_sources=[@core.EventSource::new("OpenTicket", "Ticket")],
      interactions=[itrs_advance_interaction("CloseTicket")],
      computation_bindings=[
        itrs_state_machine_binding("itrs_ticket_rsm", "Ticket", "CloseTicket"),
      ],
    ),
  ])
}

///|
async fn itrs_event_source_run(
  drv : &@driver.DatabaseDriver,
  state_nullable : Bool,
) -> Unit {
  let schema = itrs_event_source_schema(state_nullable)
  let ctrl = @runtime.Controller::new(
    schema,
    drv,
    registry=@computations.builtin_computation_registry(schema),
  )
  ctrl.setup()

  let plain = ctrl.dispatch_event_source(
    "OpenTicket",
    @runtime.InteractionContext::new(
      user_id=Some("u1"),
      payload=Map([("title", itrs_text("plain"))]),
    ),
  ) catch {
    err =>
      fail(
        "dispatch_event_source(OpenTicket plain) raised: " +
        @debug.to_string(err),
      )
  }
  assert_true(plain.error is None)
  assert_eq(
    itrs_shape(plain.mutations, "Ticket"),
    "Create(status=open,version=0)",
  )

  let urgent = ctrl.dispatch_event_source(
    "OpenTicket",
    @runtime.InteractionContext::new(
      user_id=Some("u1"),
      payload=Map([
        ("title", itrs_text("urgent")),
        ("priority", itrs_text("urgent")),
      ]),
    ),
  ) catch {
    err =>
      fail(
        "dispatch_event_source(OpenTicket urgent) raised: " +
        @debug.to_string(err),
      )
  }
  assert_true(urgent.error is None)
  assert_eq(
    itrs_shape(urgent.mutations, "Ticket"),
    "Create(status=escalated,version=0)",
  )
  assert_eq(itrs_stored(ctrl, "Ticket"), "plain:open:0;urgent:escalated:0")

  // The event payload still may not write a column the state machine owns.
  let spoof_rejected = try {
    let _ = ctrl.dispatch_event_source(
      "OpenTicket",
      @runtime.InteractionContext::new(
        user_id=Some("u1"),
        payload=Map([
          ("title", itrs_text("spoof")),
          ("status", itrs_text("closed")),
        ]),
      ),
    )
    false
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(..) => true
    err =>
      fail("unexpected error for a spoofed state: " + @debug.to_string(err))
  }
  assert_true(spoof_rejected)
  assert_eq(itrs_stored(ctrl, "Ticket"), "plain:open:0;urgent:escalated:0")

  let urgent_id = urgent.mutations.filter(fn(e) { e.record_name == "Ticket" })[0].record_id
  let closed = ctrl.dispatch(
    "CloseTicket",
    @runtime.InteractionContext::new(
      user_id=Some("u1"),
      payload=Map([("record_id", itrs_text(urgent_id))]),
    ),
  ) catch {
    err => fail("dispatch(CloseTicket) raised: " + @debug.to_string(err))
  }
  assert_true(closed.error is None)
  assert_eq(
    itrs_shape(closed.mutations, "Ticket"),
    "Update(status=closed,version=1)",
  )
  assert_eq(itrs_stored(ctrl, "Ticket"), "plain:open:0;urgent:closed:1")
}

///|
async test "insert-time RSM initial state: event source row with NOT NULL state columns (sqlite)" {
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  itrs_event_source_run(drv, false)
  drv.close()
}

///|
async test "insert-time RSM initial state: event source row with nullable state columns (sqlite)" {
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  itrs_event_source_run(drv, true)
  drv.close()
}

///|
async test "insert-time RSM initial state: event source row with NOT NULL state columns (pg)" {
  let _ : Unit = @driver.with_isolated_pg_db("itrs_es_nn", max_connections=6, async fn(
    pg,
  ) {
    let drv : &@driver.DatabaseDriver = pg
    itrs_event_source_run(drv, false)
  })
}

///|
async test "insert-time RSM initial state: event source row with nullable state columns (pg)" {
  let _ : Unit = @driver.with_isolated_pg_db("itrs_es_nl", max_connections=6, async fn(
    pg,
  ) {
    let drv : &@driver.DatabaseDriver = pg
    itrs_event_source_run(drv, true)
  })
}

///|
/// The materialized initial state and version are insert-only: when the event
/// source's entity declares a natural key and the key already exists, the
/// existing row is returned as it is and no mutation event is emitted.
async fn itrs_event_source_natural_key_run(
  drv : &@driver.DatabaseDriver,
) -> Unit {
  let schema = itrs_event_source_schema(false, natural_key=true)
  let ctrl = @runtime.Controller::new(
    schema,
    drv,
    registry=@computations.builtin_computation_registry(schema),
  )
  ctrl.setup()
  let open = async fn() -> @runtime.DispatchResult {
    ctrl.dispatch_event_source(
      "OpenTicket",
      @runtime.InteractionContext::new(
        user_id=Some("u1"),
        payload=Map([("title", itrs_text("same"))]),
      ),
    ) catch {
      err =>
        fail(
          "dispatch_event_source(OpenTicket) raised: " + @debug.to_string(err),
        )
    }
  }
  let first = open()
  assert_eq(
    itrs_shape(first.mutations, "Ticket"),
    "Create(status=open,version=0)",
  )
  let ticket_id = first.mutations.filter(fn(e) { e.record_name == "Ticket" })[0].record_id
  let closed = ctrl.dispatch(
    "CloseTicket",
    @runtime.InteractionContext::new(
      user_id=Some("u1"),
      payload=Map([("record_id", itrs_text(ticket_id))]),
    ),
  ) catch {
    err => fail("dispatch(CloseTicket) raised: " + @debug.to_string(err))
  }
  assert_eq(
    itrs_shape(closed.mutations, "Ticket"),
    "Update(status=closed,version=1)",
  )
  let again = open()
  assert_eq(itrs_shape(again.mutations, "Ticket"), "")
  assert_eq(again.event_id, ticket_id)
  assert_eq(itrs_stored(ctrl, "Ticket"), "same:closed:1")
}

///|
async test "insert-time RSM initial state: event source row on an existing natural key is left unchanged (sqlite)" {
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  itrs_event_source_natural_key_run(drv)
  drv.close()
}

///|
async test "insert-time RSM initial state: event source row on an existing natural key is left unchanged (pg)" {
  let _ : Unit = @driver.with_isolated_pg_db("itrs_es_nk", max_connections=6, async fn(
    pg,
  ) {
    let drv : &@driver.DatabaseDriver = pg
    itrs_event_source_natural_key_run(drv)
  })
}
