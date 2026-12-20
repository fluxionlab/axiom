///|
/// H7: `Note.title` is an RSM `owned_properties` column edited declaratively by a
/// same-state transfer on interaction `RenameNote`. Modes:
/// - "base": only the `RenameNote` transfer; the `CreateNote` handler writes `title`.
/// - "w1":   plus a transfer triggered by the `Note` row's own `Create` mutation that
///           copies a plain staging column `initial_title` into `title`.
/// - "w2":   plus a transfer triggered by the `CreateNote` interaction event itself
///           (`target_id_path="payload.note_id"`); the handler creates the row with
///           an application-supplied id and does not write `title`.
/// - "w3":   no handler; the row is created by an EventTrack `Transform` whose
///           callback writes `title` (the RSM-owned column) at insert time.
fn h7_schema(
  mode : String,
  title_nullable : Bool,
) -> @core.Schema raise @core.SchemaError {
  let note = @core.Entity::new("Note", properties=[
    @core.Property::string("title", nullable=title_nullable),
    @core.Property::string("initial_title", nullable=true),
    @core.Property::string("status", nullable=true),
  ])
  let create_note = @core.Interaction::public(
    name="CreateNote",
    action=@core.Action::new("createNote", kind=@core.ActionKind::Create),
    payload=Some(
      @core.Payload::new([
        zp_string_item("note_id", required=false),
        zp_string_item("title"),
      ]),
    ),
  )
  let rename_note = @core.Interaction::public(
    name="RenameNote",
    action=@core.Action::new(
      "renameNote",
      kind=@core.ActionKind::Custom("rename"),
    ),
    payload=Some(
      @core.Payload::new([zp_string_item("note_id"), zp_string_item("title")]),
    ),
  )
  let interaction_transfer = fn(
    name : String,
  ) -> @core.RecordStateTransferSpec {
    @core.RecordStateTransferSpec::new(
      current="active",
      next="active",
      trigger_record=@core.interaction_event_entity_name,
      target_id_path="payload.note_id",
      trigger_match=Some(
        @core.BoolExp::atom(
          "interaction_name",
          @core.MatchOp::Eq(Json::string(name)),
        ),
      ),
      patch_fields=[
        @core.FieldPatchSpec::new(
          property="title",
          expr=@core.FieldPatchExpr::EventPath("payload.title"),
        ),
      ],
    )
  }
  let transfers = [interaction_transfer("RenameNote")]
  if mode == "w1" {
    transfers.push(
      @core.RecordStateTransferSpec::new(
        current="active",
        next="active",
        trigger_record="Note",
        trigger_mutation=@core.MutationEventKind::Create,
        target_id_path="id",
        patch_fields=[
          @core.FieldPatchSpec::new(
            property="title",
            expr=@core.FieldPatchExpr::EventPath("initial_title"),
          ),
        ],
      ),
    )
  }
  if mode == "w2" {
    transfers.push(interaction_transfer("CreateNote"))
  }
  let rsm = @core.RecordStateMachineSpec::new(
    state_property="status",
    owned_properties=["title"],
    states=[@core.StateNodeSpec::new("active")],
    initial_state="active",
    transfers~,
  )
  let bindings = [
    @core.ComputationBinding::new(
      id=Some("h7_note_rsm"),
      target=@core.BindingTarget::Properties(record="Note", properties=[
        "status", "title",
      ]),
      spec=@core.ComputationSpec::RecordStateMachine(rsm),
    ),
  ]
  if mode == "w3" {
    bindings.push(
      @core.ComputationBinding::new(
        id=Some("h7_note_transform"),
        target=@core.BindingTarget::Entity("Note"),
        spec=@core.ComputationSpec::Transform(
          @core.TransformSpec::new(
            track=@core.TransformTrack::EventTrack(event_deps=[
              @core.EventDepSpec::for_interactions("on_create", ["CreateNote"]),
            ]),
            callback_name="h7_make_note",
          ),
        ),
      ),
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "h7_mod",
      entities=[note],
      interactions=[create_note, rename_note],
      computation_bindings=bindings,
    ),
  ])
}

///|
async fn h7_run(mode : String, title_nullable : Bool) -> Unit {
  let label = "PROBE H7[" +
    mode +
    ", title " +
    (if title_nullable { "nullable" } else { "non-nullable" }) +
    "]:"
  let cols = ["id", "title", "initial_title", "status"]
  let schema = h7_schema(mode, title_nullable) catch {
    err => {
      println(label + " Schema::compile REJECTED: " + @debug.to_string(err))
      return
    }
  }
  println(
    label +
    " Schema::compile ACCEPTED; is_derived_entity(Note)=" +
    schema.is_derived_entity("Note").to_string() +
    " derived_fields=" +
    @debug.to_string(schema.derived_fields()),
  )
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_transform_event("h7_make_note", fn(_ctx, ev) {
    [
      @computations.TransformRowOutput::entity(
        Map([
          ("title", zp_text(zp_payload_text(ev, "title").unwrap_or("<none>"))),
        ]),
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
  if mode != "w3" {
    ctrl.register_action("CreateNote", async fn(wctx, ictx) {
      let title = ictx.payload.get("title").unwrap_or(@driver.SqlValue::Null)
      let fields : Map[String, @driver.SqlValue] = Map([])
      if mode == "base" {
        // The claim: a handler initialising the RSM-owned column from the payload.
        fields.set("title", title)
      } else if mode == "w1" {
        fields.set("initial_title", title)
      } else if mode == "w2" {
        fields.set(
          "id",
          ictx.payload.get("note_id").unwrap_or(@driver.SqlValue::Null),
        )
      }
      let rec = wctx.create_fact("Note", fields)
      println(
        label + " CreateNote handler create_fact returned " + zp_row(rec, cols),
      )
    })
  }
  ctrl.setup()
  let _ = zp_dispatch(
    ctrl,
    "CreateNote",
    @runtime.InteractionContext::new(
      user_id=Some("u1"),
      payload=Map([
        ("note_id", zp_text("note-1")),
        ("title", zp_text("first title")),
      ]),
    ),
    label,
  )
  let rows = zp_all(ctrl, "Note", cols, label + " after CreateNote:")
  if rows.length() == 0 {
    drv.close()
    return
  }
  let note_id = rows[0].id().unwrap_or("")
  let _ = zp_dispatch(
    ctrl,
    "RenameNote",
    @runtime.InteractionContext::new(
      user_id=Some("u1"),
      payload=Map([
        ("note_id", zp_text(note_id)),
        ("title", zp_text("second title")),
      ]),
    ),
    label,
  )
  let _ = zp_all(ctrl, "Note", cols, label + " after RenameNote:")
  drv.close()
}

///|
async test "probe H7: RSM-owned editable column initialised from the create payload" {
  h7_run("base", true)
  h7_run("base", false)
  h7_run("w1", true)
  h7_run("w1", false)
  h7_run("w2", true)
  h7_run("w2", false)
  h7_run("w3", true)
  h7_run("w3", false)
}
