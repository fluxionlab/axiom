// `Entity.retention` on entities whose rows are folded from interaction events
// (an `Entity`-target `ComputationBinding` whose spec `is_event_based()`).
//
// Such rows cannot be rebuilt from other live state once the source events are
// gone, so `Controller::maintain_entity_retention` must prune them exactly like
// a structurally identical fact entity. Every scenario carries a fact-entity
// control (`FactDoc`) written by an action handler in the same schema.

///|
fn efr_text(s : String) -> @driver.SqlValue {
  @driver.SqlValue::Text(s)
}

///|
fn efr_payload_title(ev : @storage.RecordMutationEvent) -> String {
  let rec = match ev.record {
    Some(r) => r
    None => return "<none>"
  }
  let raw = match rec.get("payload_json") {
    Some(@driver.SqlValue::Text(s)) => s
    _ => return "<none>"
  }
  let j = @json.parse(raw) catch { _ => return "<none>" }
  match j {
    Object(m) =>
      match m.get("title") {
        Some(String(s)) => s
        _ => "<none>"
      }
    _ => "<none>"
  }
}

///|
fn efr_doc_properties() -> Array[@core.Property] {
  [@core.Property::string("title"), @core.Property::int("created_at")]
}

///|
/// How the event-folded `Doc` entity is produced from `CreateDoc` events.
priv enum EfrFolder {
  EventTrackTransform
  EventCustom
  /// Whole-entity `StateMachine`: every `CreateDoc` event takes the transition
  /// `open -> open`, whose state mutation callback writes the row.
  EventStateMachine
}

///|
fn efr_doc_binding(folder : EfrFolder) -> @core.ComputationBinding {
  let deps = [@core.EventDepSpec::for_interactions("on_create", ["CreateDoc"])]
  let spec = match folder {
    EventTrackTransform =>
      @core.ComputationSpec::Transform(
        @core.TransformSpec::new(
          track=@core.TransformTrack::EventTrack(event_deps=deps),
          callback_name="efr_make_doc",
        ),
      )
    EventCustom =>
      @core.ComputationSpec::Custom(
        @core.CustomComputationSpec::new(name="efr_custom_doc", event_deps=deps),
      )
    EventStateMachine =>
      @core.ComputationSpec::StateMachine(
        @core.StateMachineSpec::new(
          states=[
            @core.StateNodeSpec::new(
              "open",
              compute_value_name=Some("efr_sm_make_doc"),
            ),
          ],
          initial_state="open",
          transfers=[
            @core.StateTransferSpec::new(
              current="open",
              next="open",
              trigger_record=@core.interaction_event_entity_name,
              target_id_path="id",
              trigger_match=Some(
                @core.BoolExp::atom(
                  "interaction_name",
                  @core.MatchOp::Eq(Json::string("CreateDoc")),
                ),
              ),
            ),
          ],
        ),
      )
  }
  @core.ComputationBinding::new(
    id=Some("efr_doc_folder"),
    target=@core.BindingTarget::Entity("Doc"),
    spec~,
  )
}

///|
fn efr_schema(
  folder : EfrFolder,
  retention : @core.EntityRetention,
) -> @core.Schema raise @core.SchemaError {
  let doc = @core.Entity::new(
    "Doc",
    properties=efr_doc_properties(),
    retention=Some(retention),
  )
  let fact_doc = @core.Entity::new(
    "FactDoc",
    properties=efr_doc_properties(),
    retention=Some(retention),
  )
  let payload = @core.Payload::new([
    @core.PayloadItem::new(
      "title",
      @core.PayloadItemType::Scalar(@core.ScalarType::String),
      required=true,
    ),
  ])
  @core.Schema::compile([
    @core.SchemaModule::new(
      "efr_mod",
      entities=[doc, fact_doc],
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
      computation_bindings=[efr_doc_binding(folder)],
    ),
  ])
}

///|
fn efr_doc_fields(
  ev : @storage.RecordMutationEvent,
) -> Map[String, @driver.SqlValue] {
  let created_at = match ev.record {
    Some(r) => r.get("created_at").unwrap_or(@driver.SqlValue::Null)
    None => @driver.SqlValue::Null
  }
  Map([("title", efr_text(efr_payload_title(ev))), ("created_at", created_at)])
}

///|
fn efr_controller(
  schema : @core.Schema,
  drv : &@driver.DatabaseDriver,
  clock : @runtime.ManualClock,
) -> @runtime.Controller raise {
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_transform_event("efr_make_doc", fn(_ctx, ev) {
    [@computations.TransformRowOutput::entity(efr_doc_fields(ev))]
  })
  cbs.register_custom_handlers(
    "efr_custom_doc",
    @computations.CustomComputationHandlers::new(
      apply_event=Some(async fn(
        ctx,
        ev,
        _host_id,
        _current,
      ) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
        let emitted : Array[@storage.RecordMutationEvent] = []
        let _ = ctx.create_owned_entity("Doc", efr_doc_fields(ev), emitted)
        @runtime.ComputationOutput::Mutations(emitted)
      }),
    ),
  )
  cbs.register_state_mutation("efr_sm_make_doc", async fn(
    ctx,
    _from,
    _to,
    ev,
  ) -> Array[@storage.RecordMutationEvent] raise @runtime.RuntimeError {
    let emitted : Array[@storage.RecordMutationEvent] = []
    match ev {
      // Initialization at setup carries no event and writes no row.
      None => ()
      Some(e) => {
        let _ = ctx.create_owned_entity("Doc", efr_doc_fields(e), emitted)
      }
    }
    emitted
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
    let _ = wctx.create_fact(
      "FactDoc",
      Map([
        ("title", ictx.payload.get("title").unwrap_or(@driver.SqlValue::Null)),
        ("created_at", @driver.SqlValue::Int(wctx.now_ms())),
      ]),
    )
  })
  ctrl
}

///|
fn efr_ictx(title : String) -> @runtime.InteractionContext {
  @runtime.InteractionContext::new(
    user_id=Some("u1"),
    payload=Map([("title", efr_text(title))]),
  )
}

///|
async fn efr_dispatch_both(ctrl : @runtime.Controller, title : String) -> Unit {
  let _ = ctrl.dispatch("CreateDoc", efr_ictx(title))
  let _ = ctrl.dispatch("CreateFactDoc", efr_ictx(title))
}

///|
fn efr_titles(rows : Array[@storage.Record]) -> Array[String] {
  let out : Array[String] = []
  for r in rows {
    match r.get("title") {
      Some(@driver.SqlValue::Text(s)) => out.push(s)
      _ => out.push("<missing>")
    }
  }
  out.sort()
  out
}

///|
/// `Ttl`: two rows of each entity expire, one fresh row of each survives.
async fn efr_ttl_run(drv : &@driver.DatabaseDriver, folder : EfrFolder) -> Unit {
  let retention = @core.EntityRetention::Ttl(
    partition_by=[],
    ttl=@core.RetentionTtl::new(
      timestamp_property="created_at",
      max_age_ms=1_000L,
    ),
  )
  let schema = efr_schema(folder, retention)
  let clock = @runtime.ManualClock::new(initial_ms=1_000L)
  let ctrl = efr_controller(schema, drv, clock)
  ctrl.setup()
  efr_dispatch_both(ctrl, "old-1")
  efr_dispatch_both(ctrl, "old-2")
  clock.set(1_000_000L)
  efr_dispatch_both(ctrl, "fresh")
  assert_eq(ctrl.count("Doc"), 3)
  assert_eq(ctrl.count("FactDoc"), 3)
  let report = ctrl.maintain_entity_retention()
  // Fact control.
  assert_eq(efr_titles(ctrl.find_records("FactDoc")), ["fresh"])
  // The event-folded entity is pruned the same way.
  assert_eq(efr_titles(ctrl.find_records("Doc")), ["fresh"])
  assert_eq(report.removed, 4)
}

///|
/// `Cap`: three rows of each entity, only the latest by `created_at` is kept.
async fn efr_cap_run(drv : &@driver.DatabaseDriver, folder : EfrFolder) -> Unit {
  let retention = @core.EntityRetention::Cap(
    partition_by=[],
    retain_latest=1,
    order_by=["created_at"],
    ttl=None,
  )
  let schema = efr_schema(folder, retention)
  let clock = @runtime.ManualClock::new(initial_ms=1_000L)
  let ctrl = efr_controller(schema, drv, clock)
  ctrl.setup()
  efr_dispatch_both(ctrl, "first")
  clock.set(2_000L)
  efr_dispatch_both(ctrl, "second")
  clock.set(3_000L)
  efr_dispatch_both(ctrl, "third")
  assert_eq(ctrl.count("Doc"), 3)
  assert_eq(ctrl.count("FactDoc"), 3)
  let report = ctrl.maintain_entity_retention()
  // Fact control.
  assert_eq(efr_titles(ctrl.find_records("FactDoc")), ["third"])
  // The event-folded entity is capped the same way.
  assert_eq(efr_titles(ctrl.find_records("Doc")), ["third"])
  assert_eq(report.removed, 4)
}

///|
async fn efr_on_sqlite(f : async (&@driver.DatabaseDriver) -> Unit) -> Unit {
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  f(drv)
  drv.close()
}

///|
async fn efr_on_pg(
  label : String,
  f : async (&@driver.DatabaseDriver) -> Unit,
) -> Unit {
  let _ : Unit = @driver.with_isolated_pg_db(label, max_connections=6, async fn(
    pg,
  ) {
    let drv : &@driver.DatabaseDriver = pg
    f(drv)
  })
}

///|
async test "event-folded retention sqlite: Ttl prunes an event-track Transform entity like a fact entity" {
  efr_on_sqlite(async fn(drv) {
    efr_ttl_run(drv, EfrFolder::EventTrackTransform)
  })
}

///|
async test "event-folded retention pg: Ttl prunes an event-track Transform entity like a fact entity" {
  efr_on_pg("efr_ttl_tf", async fn(drv) {
    efr_ttl_run(drv, EfrFolder::EventTrackTransform)
  })
}

///|
async test "event-folded retention sqlite: Cap keeps the latest rows of an event-track Transform entity like a fact entity" {
  efr_on_sqlite(async fn(drv) {
    efr_cap_run(drv, EfrFolder::EventTrackTransform)
  })
}

///|
async test "event-folded retention pg: Cap keeps the latest rows of an event-track Transform entity like a fact entity" {
  efr_on_pg("efr_cap_tf", async fn(drv) {
    efr_cap_run(drv, EfrFolder::EventTrackTransform)
  })
}

///|
async test "event-folded retention sqlite: Ttl prunes an event-based Custom entity like a fact entity" {
  efr_on_sqlite(async fn(drv) { efr_ttl_run(drv, EfrFolder::EventCustom) })
}

///|
async test "event-folded retention pg: Ttl prunes an event-based Custom entity like a fact entity" {
  efr_on_pg("efr_ttl_cu", async fn(drv) {
    efr_ttl_run(drv, EfrFolder::EventCustom)
  })
}

///|
async test "event-folded retention sqlite: Cap keeps the latest rows of an event-based Custom entity like a fact entity" {
  efr_on_sqlite(async fn(drv) { efr_cap_run(drv, EfrFolder::EventCustom) })
}

///|
async test "event-folded retention pg: Cap keeps the latest rows of an event-based Custom entity like a fact entity" {
  efr_on_pg("efr_cap_cu", async fn(drv) {
    efr_cap_run(drv, EfrFolder::EventCustom)
  })
}

///|
async test "event-folded retention sqlite: Ttl prunes a whole-entity StateMachine entity like a fact entity" {
  efr_on_sqlite(async fn(drv) { efr_ttl_run(drv, EfrFolder::EventStateMachine) })
}

///|
async test "event-folded retention pg: Ttl prunes a whole-entity StateMachine entity like a fact entity" {
  efr_on_pg("efr_ttl_sm", async fn(drv) {
    efr_ttl_run(drv, EfrFolder::EventStateMachine)
  })
}

///|
async test "event-folded retention sqlite: Cap keeps the latest rows of a whole-entity StateMachine entity like a fact entity" {
  efr_on_sqlite(async fn(drv) { efr_cap_run(drv, EfrFolder::EventStateMachine) })
}

///|
async test "event-folded retention pg: Cap keeps the latest rows of a whole-entity StateMachine entity like a fact entity" {
  efr_on_pg("efr_cap_sm", async fn(drv) {
    efr_cap_run(drv, EfrFolder::EventStateMachine)
  })
}
