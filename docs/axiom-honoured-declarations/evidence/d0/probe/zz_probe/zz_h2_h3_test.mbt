///|
/// H2 / H3 shared shape: `Doc` rows are created by an EventTrack `Transform`
/// subscribed to interaction `CreateDoc`; `FactDoc` is a plain fact entity with the
/// same columns created by an action handler `create_fact`.
fn h23_doc_properties() -> Array[@core.Property] {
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
fn h23_schema(
  retention : @core.EntityRetention?,
) -> @core.Schema raise @core.SchemaError {
  let user = @core.Entity::new("User", properties=[
    @core.Property::string("name"),
  ])
  let doc = @core.Entity::new(
    "Doc",
    properties=h23_doc_properties(),
    retention~,
  )
  let fact_doc = @core.Entity::new(
    "FactDoc",
    properties=h23_doc_properties(),
    retention~,
  )
  let payload = @core.Payload::new([
    zp_string_item("title"),
    zp_string_item("email", required=false),
  ])
  let create_doc = @core.Interaction::public(
    name="CreateDoc",
    action=@core.Action::new("createDoc", kind=@core.ActionKind::Create),
    payload=Some(payload),
  )
  let create_fact_doc = @core.Interaction::public(
    name="CreateFactDoc",
    action=@core.Action::new("createFactDoc", kind=@core.ActionKind::Create),
    payload=Some(payload),
    data=Some(@core.Data::new("FactDoc")),
  )
  @core.Schema::compile([
    @core.SchemaModule::new(
      "h23_mod",
      entities=[user, doc, fact_doc],
      interactions=[create_doc, create_fact_doc],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("h23_doc_transform"),
          target=@core.BindingTarget::Entity("Doc"),
          spec=@core.ComputationSpec::Transform(
            @core.TransformSpec::new(
              track=@core.TransformTrack::EventTrack(event_deps=[
                @core.EventDepSpec::for_interactions("on_create", ["CreateDoc"]),
              ]),
              callback_name="h23_make_doc",
            ),
          ),
        ),
      ],
    ),
  ])
}

///|
fn h23_controller(
  schema : @core.Schema,
  drv : &@driver.DatabaseDriver,
  clock : @runtime.ManualClock,
) -> @runtime.Controller raise {
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_transform_event("h23_make_doc", fn(_ctx, ev) {
    let rec = match ev.record {
      Some(r) => r
      None => return []
    }
    let fields : Map[String, @driver.SqlValue] = Map([
      ("title", zp_text(zp_payload_text(ev, "title").unwrap_or("<no-title>"))),
      ("owner_id", rec.get("user_id").unwrap_or(@driver.SqlValue::Null)),
      ("created_at", rec.get("created_at").unwrap_or(@driver.SqlValue::Null)),
    ])
    match zp_payload_text(ev, "email") {
      Some(e) => fields.set("email", zp_text(e))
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
      ("owner_id", zp_text(ictx.user_id.unwrap_or(""))),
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
async fn h2_run(variant : String, mode : @runtime.PiiErasureMode) -> Unit {
  let label = "PROBE H2[" + variant + "]:"
  let cols = ["id", "title", "owner_id", "email"]
  let schema = h23_schema(None) catch {
    err => {
      println(label + " Schema::compile REJECTED: " + @debug.to_string(err))
      return
    }
  }
  println(
    label +
    " Schema::compile ACCEPTED with @pii on Transform-created Doc; plan.pii_bindings_for_subject(User)=" +
    @debug.to_string(schema.plan().pii_bindings_for_subject("User")),
  )
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let clock = @runtime.ManualClock::new(initial_ms=1_000L)
  let ctrl = h23_controller(schema, drv, clock)
  ctrl.setup()
  let _ = ctrl.create_fact(
    "User",
    Map([("id", zp_text("u1")), ("name", zp_text("alice"))]),
  )
  let ictx = @runtime.InteractionContext::new(
    user_id=Some("u1"),
    payload=Map([
      ("title", zp_text("hello")),
      ("email", zp_text("alice@example.test")),
    ]),
  )
  let _ = zp_dispatch(ctrl, "CreateDoc", ictx, label)
  let _ = zp_dispatch(ctrl, "CreateFactDoc", ictx, label)
  let _ = zp_all(ctrl, "Doc", cols, label + " before erase:")
  let _ = zp_all(ctrl, "FactDoc", cols, label + " before erase:")
  println(
    label +
    " before erase: _InteractionEvent_ count=" +
    ctrl.count(@core.interaction_event_entity_name).to_string(),
  )
  let report = Some(ctrl.erase_subject("User", "u1", mode)) catch {
    err => {
      println(label + " erase_subject ERROR: " + @debug.to_string(err))
      None
    }
  }
  match report {
    Some(r) =>
      println(
        label +
        " erase_subject OK: fact_rows_erased=" +
        r.fact_rows_erased.to_string() +
        " fact_rows_pseudonymized=" +
        r.fact_rows_pseudonymized.to_string() +
        " interaction_events_erased=" +
        r.interaction_events_erased.to_string() +
        " derived_mutations_propagated=" +
        r.derived_mutations_propagated.to_string() +
        " records=" +
        @debug.to_string(r.records),
      )
    None => ()
  }
  let _ = zp_all(ctrl, "Doc", cols, label + " after erase:")
  let _ = zp_all(ctrl, "FactDoc", cols, label + " after erase:")
  println(
    label +
    " after erase: _InteractionEvent_ count=" +
    ctrl.count(@core.interaction_event_entity_name).to_string(),
  )
  drv.close()
}

///|
async test "probe H2: @pii on an EventTrack Transform-created entity vs erase_subject" {
  h2_run("Erase", @runtime.PiiErasureMode::Erase)
  h2_run("Pseudonymize", @runtime.PiiErasureMode::Pseudonymize("ANON"))
}

///|
async test "probe H3: Entity.retention Ttl on an EventTrack Transform-created entity" {
  let label = "PROBE H3:"
  let cols = ["id", "title", "created_at"]
  let retention = Some(
    @core.EntityRetention::Ttl(
      partition_by=[],
      ttl=@core.RetentionTtl::new(
        timestamp_property="created_at",
        max_age_ms=1_000L,
      ),
    ),
  )
  let schema = h23_schema(retention) catch {
    err => {
      println(label + " Schema::compile REJECTED: " + @debug.to_string(err))
      return
    }
  }
  println(
    label +
    " Schema::compile ACCEPTED with Entity.retention=Ttl on Transform-created Doc (is_derived_entity(Doc)=" +
    schema.is_derived_entity("Doc").to_string() +
    ", is_derived_entity(FactDoc)=" +
    schema.is_derived_entity("FactDoc").to_string() +
    ")",
  )
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let clock = @runtime.ManualClock::new(initial_ms=1_000L)
  let ctrl = h23_controller(schema, drv, clock)
  ctrl.setup()
  let ictx = fn(title : String) -> @runtime.InteractionContext {
    @runtime.InteractionContext::new(
      user_id=Some("u1"),
      payload=Map([("title", zp_text(title))]),
    )
  }
  // Two old rows of each kind at t=1000.
  let _ = zp_dispatch(ctrl, "CreateDoc", ictx("old-1"), label)
  let _ = zp_dispatch(ctrl, "CreateDoc", ictx("old-2"), label)
  let _ = zp_dispatch(ctrl, "CreateFactDoc", ictx("old-1"), label)
  let _ = zp_dispatch(ctrl, "CreateFactDoc", ictx("old-2"), label)
  // One fresh row of each kind at t=1_000_000.
  clock.set(1_000_000L)
  let _ = zp_dispatch(ctrl, "CreateDoc", ictx("fresh"), label)
  let _ = zp_dispatch(ctrl, "CreateFactDoc", ictx("fresh"), label)
  let _ = zp_all(ctrl, "Doc", cols, label + " before retention:")
  let _ = zp_all(ctrl, "FactDoc", cols, label + " before retention:")

  let report = Some(ctrl.maintain_entity_retention()) catch {
    err => {
      println(
        label + " maintain_entity_retention() ERROR: " + @debug.to_string(err),
      )
      None
    }
  }
  println(
    label +
    " maintain_entity_retention() at now=1_000_000, max_age=1000 -> " +
    @debug.to_string(report),
  )
  let report_named = Some(
    ctrl.maintain_entity_retention(entity_names=Some(["Doc"])),
  ) catch {
    err => {
      println(
        label +
        " maintain_entity_retention(entity_names=[Doc]) ERROR: " +
        @debug.to_string(err),
      )
      None
    }
  }
  println(
    label +
    " maintain_entity_retention(entity_names=[Doc]) -> " +
    @debug.to_string(report_named),
  )
  let _ = zp_all(ctrl, "Doc", cols, label + " after retention:")
  let _ = zp_all(ctrl, "FactDoc", cols, label + " after retention:")
  drv.close()
}
