///|
async fn zp_dispatch_es(
  ctrl : @runtime.Controller,
  name : String,
  ctx : @runtime.InteractionContext,
  label : String,
) -> @runtime.DispatchResult? {
  let res = ctrl.dispatch_event_source(name, ctx) catch {
    err => {
      println(
        label +
        " dispatch_event_source(" +
        name +
        ") ERROR: " +
        @debug.to_string(err),
      )
      return None
    }
  }
  println(
    label +
    " dispatch_event_source(" +
    name +
    ") OK: isolation=" +
    @debug.to_string(res.isolation) +
    " mutations=" +
    zp_event_names(res.mutations),
  )
  Some(res)
}

///|
/// H8 candidate A: EventTrack `Transform` callback (schema and callback shared with H2/H3).
async test "probe H8[A]: handler-less creation through an EventTrack Transform callback" {
  let label = "PROBE H8[A EventTrack Transform]:"
  let schema = h23_schema(None)
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let clock = @runtime.ManualClock::new(initial_ms=4_242L)
  let ctrl = h23_controller(schema, drv, clock)
  ctrl.setup()
  let _ = zp_dispatch(
    ctrl,
    "CreateDoc",
    @runtime.InteractionContext::new(
      user_id=Some("u7"),
      payload=Map([("title", zp_text("hello"))]),
    ),
    label,
  )
  let _ = zp_all(ctrl, "Doc", ["id", "title", "owner_id", "created_at"], label)
  println(
    label +
    " is_derived_entity(Doc)=" +
    schema.is_derived_entity("Doc").to_string() +
    " (see H1(d), H2, H3 for handler / erase / retention behaviour of this entity)",
  )
  // Payload validation still applies on this path (declared `title` is required).
  let _ = zp_dispatch(
    ctrl,
    "CreateDoc",
    @runtime.InteractionContext::new(user_id=Some("u7"), payload=Map([])),
    label + " missing required payload.title:",
  )
  drv.close()
}

///|
/// H8 candidate B: `EventSource` dispatched straight into a business entity.
fn h8b_schema(status_nullable : Bool) -> @core.Schema raise @core.SchemaError {
  let user = @core.Entity::new("User", properties=[
    @core.Property::string("name"),
  ])
  let doc = @core.Entity::new(
    "DocEs",
    properties=[
      @core.Property::string("title", nullable=false),
      @core.Property::string("user_id"),
      @core.Property::int("created_at"),
      @core.Property::string("note"),
      @core.Property::string("status", nullable=status_nullable),
      @core.Property::string(
        "email",
        sensitivity=@core.FieldSensitivity::Pii(
          subject_kind="User",
          subject_key_path="user_id",
        ),
      ),
    ],
    retention=Some(
      @core.EntityRetention::Ttl(
        partition_by=[],
        ttl=@core.RetentionTtl::new(
          timestamp_property="created_at",
          max_age_ms=1_000L,
        ),
      ),
    ),
  )
  let custom = fn(
    name : String,
    items : Array[@core.PayloadItem],
  ) -> @core.Interaction {
    @core.Interaction::public(
      name~,
      action=@core.Action::new(name, kind=@core.ActionKind::Custom(name)),
      payload=Some(@core.Payload::new(items)),
    )
  }
  let rsm = @core.RecordStateMachineSpec::new(
    state_property="status",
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
            @core.MatchOp::Eq(Json::string("PublishDocEs")),
          ),
        ),
      ),
    ],
  )
  @core.Schema::compile([
    @core.SchemaModule::new(
      "h8b_mod",
      entities=[user, doc],
      event_sources=[@core.EventSource::new("CreateDocEs", "DocEs")],
      interactions=[
        custom("PublishDocEs", [zp_string_item("doc_id")]),
        custom("RenameDocEs", [
          zp_string_item("doc_id"),
          zp_string_item("title"),
        ]),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("h8b_doc_rsm"),
          target=@core.BindingTarget::Property(
            record="DocEs",
            property="status",
          ),
          spec=@core.ComputationSpec::RecordStateMachine(rsm),
        ),
      ],
    ),
  ])
}

///|
async fn h8b_run(variant : String, status_nullable : Bool) -> Unit {
  let label = "PROBE H8[B EventSource -> entity, " + variant + "]:"
  let cols = ["id", "title", "user_id", "created_at", "note", "status", "email"]
  let schema = h8b_schema(status_nullable) catch {
    err => {
      println(label + " Schema::compile REJECTED: " + @debug.to_string(err))
      return
    }
  }
  println(
    label +
    " Schema::compile ACCEPTED; is_derived_entity(DocEs)=" +
    schema.is_derived_entity("DocEs").to_string() +
    " derived_fields=" +
    @debug.to_string(schema.derived_fields()) +
    " event_source_plan=" +
    @debug.to_string(schema.plan().find_event_source_plan("CreateDocEs")),
  )
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let clock = @runtime.ManualClock::new(initial_ms=4_242L)
  let ctrl = @runtime.Controller::new(
    schema,
    drv,
    clock~,
    registry=@computations.builtin_computation_registry(schema),
  )
  ctrl.register_action("RenameDocEs", async fn(wctx, ictx) {
    let id = ictx.payload.get("doc_id").unwrap_or(@driver.SqlValue::Null)
    let title = ictx.payload.get("title").unwrap_or(@driver.SqlValue::Null)
    let _ = wctx.update_fact(
      "DocEs",
      @storage.MatchExp::Eq("id", id),
      Map([("title", title)]),
    )
  })
  ctrl.setup()
  let _ = ctrl.create_fact(
    "User",
    Map([("id", zp_text("u1")), ("name", zp_text("alice"))]),
  )
  println(
    label +
    " handler_closure_violations()=" +
    @debug.to_string(ctrl.handler_closure_violations()),
  )
  // The plain `dispatch` entry point does not know event sources.
  let _ = zp_dispatch(
    ctrl,
    "CreateDocEs",
    @runtime.InteractionContext::new(
      user_id=Some("u1"),
      payload=Map([("title", zp_text("via-dispatch"))]),
    ),
    label,
  )
  // 1. Clean create: title from payload, owner from user_id, created_at from the clock.
  let _ = zp_dispatch_es(
    ctrl,
    "CreateDocEs",
    @runtime.InteractionContext::new(
      user_id=Some("u1"),
      payload=Map([
        ("title", zp_text("hello")),
        ("email", zp_text("alice@example.test")),
      ]),
    ),
    label + " [clean]",
  )
  let rows = zp_all(ctrl, "DocEs", cols, label + " [clean]")
  // 2. Spoof attempt on system columns, application-supplied id, unknown key, wrong type.
  let _ = zp_dispatch_es(
    ctrl,
    "CreateDocEs",
    @runtime.InteractionContext::new(
      user_id=Some("u1"),
      payload=Map([
        ("id", zp_text("client-chosen-id")),
        ("title", @driver.SqlValue::Int(12345L)),
        ("user_id", zp_text("someone-else")),
        ("created_at", @driver.SqlValue::Int(1L)),
        ("note", zp_text("free-form")),
        ("bogus", zp_text("ignored?")),
      ]),
    ),
    label + " [spoof id/user_id/created_at, Int title, unknown key]",
  )
  let _ = zp_all(ctrl, "DocEs", cols, label + " [spoof]")
  // 3. Payload carrying the RSM-owned column.
  let _ = zp_dispatch_es(
    ctrl,
    "CreateDocEs",
    @runtime.InteractionContext::new(
      user_id=Some("u1"),
      payload=Map([
        ("title", zp_text("with-status")),
        ("status", zp_text("published")),
      ]),
    ),
    label + " [payload sets RSM column status]",
  )
  // 4. Missing non-nullable title.
  let _ = zp_dispatch_es(
    ctrl,
    "CreateDocEs",
    @runtime.InteractionContext::new(user_id=Some("u1"), payload=Map([])),
    label + " [payload without title]",
  )
  // 5. Anonymous caller.
  let _ = zp_dispatch_es(
    ctrl,
    "CreateDocEs",
    @runtime.InteractionContext::new(
      payload=Map([("title", zp_text("anonymous"))]),
    ),
    label + " [no user_id]",
  )
  let _ = zp_all(ctrl, "DocEs", cols, label + " [after 3/4/5]")
  if rows.length() == 0 {
    drv.close()
    return
  }
  let doc_id = rows[0].id().unwrap_or("")
  // 6. RSM transition, handler update, erase and retention on the EventSource-created row.
  let _ = zp_dispatch(
    ctrl,
    "PublishDocEs",
    @runtime.InteractionContext::new(
      user_id=Some("u1"),
      payload=Map([("doc_id", zp_text(doc_id))]),
    ),
    label + " [RSM]",
  )
  let _ = zp_dispatch(
    ctrl,
    "RenameDocEs",
    @runtime.InteractionContext::new(
      user_id=Some("u1"),
      payload=Map([("doc_id", zp_text(doc_id)), ("title", zp_text("renamed"))]),
    ),
    label + " [handler update_fact title]",
  )
  let _ = zp_all(ctrl, "DocEs", cols, label + " [after RSM + handler]")
  let rep = Some(
    ctrl.erase_subject(
      "User",
      "u1",
      @runtime.PiiErasureMode::Pseudonymize("ANON"),
    ),
  ) catch {
    err => {
      println(label + " erase_subject ERROR: " + @debug.to_string(err))
      None
    }
  }
  match rep {
    Some(r) =>
      println(
        label +
        " erase_subject(Pseudonymize) fact_rows_pseudonymized=" +
        r.fact_rows_pseudonymized.to_string() +
        " records=" +
        @debug.to_string(r.records),
      )
    None => ()
  }
  let _ = zp_all(ctrl, "DocEs", cols, label + " [after erase]")
  clock.set(1_000_000L)
  let ret = Some(ctrl.maintain_entity_retention()) catch {
    err => {
      println(
        label + " maintain_entity_retention ERROR: " + @debug.to_string(err),
      )
      None
    }
  }
  println(label + " maintain_entity_retention() -> " + @debug.to_string(ret))
  let _ = zp_all(ctrl, "DocEs", cols, label + " [after retention]")
  drv.close()
}

///|
async test "probe H8[B]: handler-less creation through an EventSource into a business entity" {
  h8b_run("status nullable", true)
  h8b_run("status non-nullable", false)
}

///|
/// H8 candidate B2: an `Interaction` whose `event_entity_name` is a business entity.
async test "probe H8[B2]: Interaction with a custom event_entity_name as the business row" {
  let label = "PROBE H8[B2 Interaction.event_entity_name]:"
  let build = fn(
    with_system_cols : Bool,
  ) -> @core.Schema raise @core.SchemaError {
    let props = [@core.Property::string("title")]
    if with_system_cols {
      props.push(@core.Property::string("interaction_name"))
      props.push(@core.Property::string("user_id"))
      props.push(@core.Property::string("payload_json"))
      props.push(@core.Property::int("created_at"))
    }
    let doc = @core.Entity::new("DocEvt", properties=props)
    let create = @core.Interaction::public(
      name="CreateDocEvt",
      action=@core.Action::new("createDocEvt", kind=@core.ActionKind::Create),
      payload=Some(@core.Payload::new([zp_string_item("title")])),
      event_entity_name="DocEvt",
    )
    @core.Schema::compile([
      @core.SchemaModule::new("h8b2_mod", entities=[doc], interactions=[create]),
    ])
  }
  for with_system_cols in [false, true] {
    let tag = label +
      " [entity declares system columns=" +
      with_system_cols.to_string() +
      "]"
    let schema = build(with_system_cols) catch {
      err => {
        println(tag + " Schema::compile REJECTED: " + @debug.to_string(err))
        continue
      }
    }
    println(tag + " Schema::compile ACCEPTED")
    let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    let clock = @runtime.ManualClock::new(initial_ms=4_242L)
    let ctrl = @runtime.Controller::new(schema, drv, clock~)
    let ok = try {
      ctrl.setup()
      true
    } catch {
      err => {
        println(tag + " setup ERROR: " + @debug.to_string(err))
        false
      }
    }
    if ok {
      let _ = zp_dispatch(
        ctrl,
        "CreateDocEvt",
        @runtime.InteractionContext::new(
          user_id=Some("u1"),
          payload=Map([("title", zp_text("hello"))]),
        ),
        tag,
      )
      let _ = zp_all(
        ctrl,
        "DocEvt",
        [
          "id", "title", "interaction_name", "user_id", "payload_json", "created_at",
        ],
        tag,
      )
    }
    drv.close()
  }
}

///|
/// H8 candidate C: Keyed GroupBy `auto_create_host`.
/// - "c1": source rows come from an `EventSource` entity `DocReq`.
/// - "c2": source rows are the `_InteractionEvent_` rows of interaction `CreateDoc3`.
fn h8c_schema(variant : String) -> @core.Schema raise @core.SchemaError {
  let doc = @core.Entity::new("DocAgg", properties=[
    @core.Property::string("title"),
    @core.Property::string("owner"),
    @core.Property::int("created_at"),
    @core.Property::string("note"),
  ])
  let doc_req = @core.Entity::new("DocReq", properties=[
    @core.Property::string("doc_key"),
    @core.Property::string("title"),
    @core.Property::string("user_id"),
    @core.Property::int("created_at"),
  ])
  let source = if variant == "c1" {
    "DocReq"
  } else {
    @core.interaction_event_entity_name
  }
  let source_key = if variant == "c1" { "doc_key" } else { "id" }
  let title_field = if variant == "c1" { "title" } else { "payload_json" }
  let match_exp : @core.BoolExp? = if variant == "c1" {
    None
  } else {
    Some(
      @core.BoolExp::atom(
        "interaction_name",
        @core.MatchOp::Eq(Json::string("CreateDoc3")),
      ),
    )
  }
  let jk = @core.JoinKeySpec::equi_join([
    @core.KeyEquiJoinPair::new(host_property="id", source_property=source_key),
  ])
  let latest = fn(
    id : String,
    prop : String,
    value_field : String,
  ) -> @core.ComputationBinding {
    @core.ComputationBinding::new(
      id=Some(id),
      target=@core.BindingTarget::Property(record="DocAgg", property=prop),
      spec=@core.ComputationSpec::LatestBy(
        @core.LatestBySpec::new(
          record_name=source,
          order_field="created_at",
          value_field~,
          match_exp~,
        ),
      ),
      join_key=Some(jk),
      auto_create_host=true,
    )
  }
  let create3 = @core.Interaction::public(
    name="CreateDoc3",
    action=@core.Action::new("createDoc3", kind=@core.ActionKind::Create),
    payload=Some(@core.Payload::new([zp_string_item("title")])),
  )
  let touch = @core.Interaction::public(
    name="TouchDocAgg",
    action=@core.Action::new(
      "touchDocAgg",
      kind=@core.ActionKind::Custom("touch"),
    ),
    payload=Some(
      @core.Payload::new([zp_string_item("doc_id"), zp_string_item("column")]),
    ),
  )
  @core.Schema::compile([
    @core.SchemaModule::new(
      "h8c_mod",
      entities=[doc, doc_req],
      event_sources=[@core.EventSource::new("RequestDoc", "DocReq")],
      interactions=[
        create3,
        touch,
        @core.Interaction::public(
          name="Unrelated",
          action=@core.Action::new(
            "unrelated",
            kind=@core.ActionKind::Custom("unrelated"),
          ),
        ),
      ],
      computation_bindings=[
        latest("h8c_title", "title", title_field),
        latest("h8c_owner", "owner", "user_id"),
        @core.ComputationBinding::new(
          id=Some("h8c_created_at"),
          target=@core.BindingTarget::Property(
            record="DocAgg",
            property="created_at",
          ),
          spec=@core.ComputationSpec::Min(
            @core.MinSpec::new(
              record_name=source,
              value_field="created_at",
              match_exp~,
            ),
          ),
          join_key=Some(jk),
          auto_create_host=true,
        ),
      ],
    ),
  ])
}

///|
async fn h8c_run(variant : String) -> Unit {
  let label = "PROBE H8[C auto_create_host, " + variant + "]:"
  let cols = ["id", "title", "owner", "created_at", "note"]
  let schema = h8c_schema(variant) catch {
    err => {
      println(label + " Schema::compile REJECTED: " + @debug.to_string(err))
      return
    }
  }
  println(
    label +
    " Schema::compile ACCEPTED; is_derived_entity(DocAgg)=" +
    schema.is_derived_entity("DocAgg").to_string() +
    " derived_fields=" +
    @debug.to_string(schema.derived_fields()),
  )
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let clock = @runtime.ManualClock::new(initial_ms=4_242L)
  let ctrl = @runtime.Controller::new(
    schema,
    drv,
    clock~,
    registry=@computations.builtin_computation_registry(schema),
  )
  ctrl.register_action("TouchDocAgg", async fn(wctx, ictx) {
    let id = ictx.payload.get("doc_id").unwrap_or(@driver.SqlValue::Null)
    let column = match ictx.payload.get("column") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => "note"
    }
    let _ = wctx.update_fact(
      "DocAgg",
      @storage.MatchExp::Eq("id", id),
      Map([(column, zp_text("handler-wrote-" + column))]),
    )
  })
  let ok = try {
    ctrl.setup()
    true
  } catch {
    err => {
      println(label + " setup ERROR: " + @debug.to_string(err))
      false
    }
  }
  if !ok {
    drv.close()
    return
  }
  if variant == "c1" {
    let _ = zp_dispatch_es(
      ctrl,
      "RequestDoc",
      @runtime.InteractionContext::new(
        user_id=Some("u1"),
        payload=Map([("doc_key", zp_text("d1")), ("title", zp_text("hello"))]),
      ),
      label,
    )
  } else {
    let _ = zp_dispatch(
      ctrl,
      "CreateDoc3",
      @runtime.InteractionContext::new(
        user_id=Some("u1"),
        payload=Map([("title", zp_text("hello"))]),
      ),
      label,
    )
  }
  let rows = zp_all(ctrl, "DocAgg", cols, label)
  // An unrelated handler-less interaction: does `match_exp` keep it from creating a host?
  let _ = zp_dispatch(
    ctrl,
    "Unrelated",
    @runtime.InteractionContext::new(user_id=Some("u2")),
    label + " [unrelated interaction]",
  )
  let _ = zp_all(ctrl, "DocAgg", cols, label + " [after unrelated interaction]")
  if rows.length() > 0 {
    let id = rows[0].id().unwrap_or("")
    for column in ["note", "title"] {
      let _ = zp_dispatch(
        ctrl,
        "TouchDocAgg",
        @runtime.InteractionContext::new(
          user_id=Some("u1"),
          payload=Map([("doc_id", zp_text(id)), ("column", zp_text(column))]),
        ),
        label + " [handler update_fact " + column + "]",
      )
    }
    let _ = zp_all(ctrl, "DocAgg", cols, label + " [after handler writes]")
  }
  drv.close()
}

///|
async test "probe H8[C]: handler-less creation through Keyed GroupBy auto_create_host" {
  h8c_run("c1")
  h8c_run("c2")
}
