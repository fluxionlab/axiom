///|
/// H1: entity created by an EventTrack `Transform` (subscribed to interaction
/// `CreateDoc`) that ALSO hosts a `RecordStateMachine` on `status`/`version`.
fn h1_schema(nullable_rsm : Bool) -> @core.Schema raise @core.SchemaError {
  let doc = @core.Entity::new("Doc", properties=[
    @core.Property::string("title"),
    @core.Property::string("status", nullable=nullable_rsm),
    @core.Property::int("version", nullable=nullable_rsm),
  ])
  let create_doc = @core.Interaction::public(
    name="CreateDoc",
    action=@core.Action::new("createDoc", kind=@core.ActionKind::Create),
    payload=Some(@core.Payload::new([zp_string_item("title")])),
  )
  let publish_doc = @core.Interaction::public(
    name="PublishDoc",
    action=@core.Action::new(
      "publishDoc",
      kind=@core.ActionKind::Custom("publish"),
    ),
    payload=Some(@core.Payload::new([zp_string_item("doc_id")])),
  )
  let rename_doc = @core.Interaction::public(
    name="RenameDoc",
    action=@core.Action::new(
      "renameDoc",
      kind=@core.ActionKind::Custom("rename"),
    ),
    payload=Some(
      @core.Payload::new([zp_string_item("doc_id"), zp_string_item("title")]),
    ),
  )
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
      "h1_mod",
      entities=[doc],
      interactions=[create_doc, publish_doc, rename_doc],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("h1_doc_transform"),
          target=@core.BindingTarget::Entity("Doc"),
          spec=@core.ComputationSpec::Transform(
            @core.TransformSpec::new(
              track=@core.TransformTrack::EventTrack(event_deps=[
                @core.EventDepSpec::for_interactions("on_create", ["CreateDoc"]),
              ]),
              callback_name="h1_make_doc",
            ),
          ),
        ),
        @core.ComputationBinding::new(
          id=Some("h1_doc_rsm"),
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
async fn h1_run(
  variant : String,
  nullable_rsm : Bool,
  callback_sets_rsm : Bool,
) -> Unit {
  let label = "PROBE H1[" + variant + "]:"
  let cols = ["id", "title", "status", "version"]
  let schema = h1_schema(nullable_rsm) catch {
    err => {
      println(label + " (a) Schema::compile REJECTED: " + @debug.to_string(err))
      return
    }
  }
  println(
    label +
    " (a) Schema::compile ACCEPTED; is_derived_entity(Doc)=" +
    schema.is_derived_entity("Doc").to_string() +
    " derived_fields=" +
    @debug.to_string(schema.derived_fields()) +
    " insert_materialized_rsm_fields=" +
    @debug.to_string(schema.insert_materialized_rsm_fields()),
  )
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let fires = Ref(0)
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_transform_event("h1_make_doc", fn(_ctx, ev) {
    fires.val = fires.val + 1
    let title = zp_payload_text(ev, "title").unwrap_or("<no-title>")
    let fields : Map[String, @driver.SqlValue] = Map([("title", zp_text(title))])
    if callback_sets_rsm {
      fields.set("status", zp_text("draft"))
      fields.set("version", @driver.SqlValue::Int(0L))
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
  let setup_ok = try {
    ctrl.setup()
    true
  } catch {
    err => {
      println(label + " setup ERROR: " + @debug.to_string(err))
      false
    }
  }
  if !setup_ok {
    drv.close()
    return
  }
  println(
    label +
    " handler_closure_violations(before any register_action)=" +
    @debug.to_string(ctrl.handler_closure_violations()),
  )

  // (b) dispatch CreateDoc with NO action handler registered.
  let _ = zp_dispatch(
    ctrl,
    "CreateDoc",
    @runtime.InteractionContext::new(
      user_id=Some("u1"),
      payload=Map([("title", zp_text("hello"))]),
    ),
    label + " (b)",
  )
  println(
    label +
    " (b) transform callback fires=" +
    fires.val.to_string() +
    " _InteractionEvent_ rows committed=" +
    ctrl.count(@core.interaction_event_entity_name).to_string(),
  )
  let rows = zp_all(ctrl, "Doc", cols, label + " (b)")

  if rows.length() == 0 {
    println(label + " (c)/(d) skipped: no Doc row exists")
    drv.close()
    return
  }
  let doc_id = rows[0].id().unwrap_or("")

  // (c) dispatch PublishDoc (no handler) -> RSM transfer draft -> published.
  let _ = zp_dispatch(
    ctrl,
    "PublishDoc",
    @runtime.InteractionContext::new(
      user_id=Some("u1"),
      payload=Map([("doc_id", zp_text(doc_id))]),
    ),
    label + " (c)",
  )
  let _ = zp_all(ctrl, "Doc", cols, label + " (c)")

  // (d) a handler tries to update a plain non-RSM column of the Transform-created row.
  ctrl.register_action("RenameDoc", async fn(wctx, ictx) {
    let id = ictx.payload.get("doc_id").unwrap_or(@driver.SqlValue::Null)
    let title = ictx.payload.get("title").unwrap_or(@driver.SqlValue::Null)
    let updated = wctx.update_fact(
      "Doc",
      @storage.MatchExp::Eq("id", id),
      Map([("title", title)]),
    )
    println(
      label +
      " (d) handler update_fact returned " +
      updated.length().to_string() +
      " row(s)",
    )
  })
  let _ = zp_dispatch(
    ctrl,
    "RenameDoc",
    @runtime.InteractionContext::new(
      user_id=Some("u1"),
      payload=Map([("doc_id", zp_text(doc_id)), ("title", zp_text("renamed"))]),
    ),
    label + " (d)",
  )
  let _ = zp_all(ctrl, "Doc", cols, label + " (d)")

  // (d') top-level Controller::update_fact / create_fact / delete_fact on the same entity.
  let _ = ctrl.update_fact(
    "Doc",
    @storage.MatchExp::Eq("id", zp_text(doc_id)),
    Map([("title", zp_text("renamed2"))]),
  ) catch {
    err => {
      println(
        label + " (d') Controller::update_fact ERROR: " + @debug.to_string(err),
      )
      []
    }
  }
  let _ = ctrl.delete_fact("Doc", @storage.MatchExp::Eq("id", zp_text(doc_id))) catch {
    err => {
      println(
        label + " (d') Controller::delete_fact ERROR: " + @debug.to_string(err),
      )
      []
    }
  }
  let _ = zp_all(ctrl, "Doc", cols, label + " (d')")
  drv.close()
}

///|
async test "probe H1: EventTrack Transform-created entity hosting a RecordStateMachine" {
  h1_run("non-nullable rsm cols, callback omits status/version", false, false)
  h1_run("nullable rsm cols, callback omits status/version", true, false)
  h1_run("non-nullable rsm cols, callback sets status/version", false, true)
  h1_run("nullable rsm cols, callback sets status/version", true, true)
}
