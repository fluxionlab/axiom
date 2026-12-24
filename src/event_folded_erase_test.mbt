// `@pii` erasure on records folded from interaction events (an `Entity` /
// `Relation`-target `ComputationBinding` whose spec `is_event_based()`).
//
// Such rows cannot be rebuilt from other live state once the source events are
// erased, so `Controller::erase_subject` must treat them exactly like a
// structurally identical fact entity / fact relation in the same schema. Every
// scenario compares the event-folded record with its fact control item by item:
// surviving rows and column values, the erasure report entry, the mutation
// events committed by the erasure, a downstream `Count`, and the `_Outbox_`
// entries of an `OutboxSpec` that captures old records.

///|
fn efe_text(s : String) -> @driver.SqlValue {
  @driver.SqlValue::Text(s)
}

///|
fn efe_payload_text(ev : @storage.RecordMutationEvent, key : String) -> String {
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
      match m.get(key) {
        Some(String(s)) => s
        _ => "<none>"
      }
    _ => "<none>"
  }
}

///|
fn efe_event_user(ev : @storage.RecordMutationEvent) -> String {
  match ev.record {
    Some(r) =>
      match r.get("user_id") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => "<none>"
      }
    None => "<none>"
  }
}

///|
fn efe_pii_email(subject_key_path : String) -> @core.Property {
  @core.Property::string(
    "email",
    nullable=true,
    sensitivity=@core.FieldSensitivity::Pii(
      subject_kind="User",
      subject_key_path~,
    ),
  )
}

///|
fn efe_doc_properties() -> Array[@core.Property] {
  [
    @core.Property::string("title"),
    @core.Property::string("owner_id"),
    efe_pii_email("owner_id"),
  ]
}

///|
fn efe_link_properties() -> Array[@core.Property] {
  [@core.Property::string("title"), efe_pii_email("source_id")]
}

///|
/// How the event-folded `Doc` entity and `Link` relation are produced from
/// `CreateDoc` events.
priv enum EfeFolder {
  EventTrackTransform
  EventCustom
  /// Whole-record `StateMachine`: every `CreateDoc` event takes the transition
  /// `open -> open`, whose state mutation callback writes the record.
  EventStateMachine
  /// Event-track `Transform` carrying an `async_config`. With the builtin
  /// registry it is folded in the dispatch transaction; an
  /// `AsyncComputationEngine` definition registered under the binding id takes
  /// it over.
  AsyncConfigTransform
  /// The same for a definition of an engine, which makes a task for every interaction: `Doc`
  /// is declared to depend on every one.
  AsyncEngineTransform
}

///|
fn efe_folder_name(folder : EfeFolder) -> String {
  match folder {
    EventTrackTransform => "event-track Transform"
    EventCustom => "event Custom"
    EventStateMachine => "whole-record StateMachine"
    AsyncConfigTransform => "async_config Transform"
    AsyncEngineTransform => "engine Transform"
  }
}

///|
fn efe_binding(
  folder : EfeFolder,
  id : String,
  target : @core.BindingTarget,
  callback : String,
) -> @core.ComputationBinding {
  let names = if folder is AsyncEngineTransform && callback == "doc" {
    []
  } else {
    ["CreateDoc"]
  }
  let deps = [@core.EventDepSpec::for_interactions("on_create", names)]
  let spec = match folder {
    EventTrackTransform =>
      @core.ComputationSpec::Transform(
        @core.TransformSpec::new(
          track=@core.TransformTrack::EventTrack(
            event_deps=ReadOnlyArray::from_array(deps),
          ),
          callback_name="efe_tf_" + callback,
        ),
      )
    AsyncConfigTransform | AsyncEngineTransform =>
      @core.ComputationSpec::Transform(
        @core.TransformSpec::new(
          track=@core.TransformTrack::EventTrack(
            event_deps=ReadOnlyArray::from_array(deps),
          ),
          callback_name="efe_tf_" + callback,
          async_config=Some(@core.AsyncConfig::new()),
        ),
      )
    EventCustom =>
      @core.ComputationSpec::Custom(
        @core.CustomComputationSpec::new(
          name="efe_custom_" + callback,
          event_deps=deps,
        ),
      )
    EventStateMachine =>
      @core.ComputationSpec::StateMachine(
        @core.StateMachineSpec::new(
          states=[
            @core.StateNodeSpec::new(
              "open",
              compute_value_name=Some("efe_sm_" + callback),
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
                  @core.MatchOp::eq(Json::string("CreateDoc")),
                ),
              ),
            ),
          ],
        ),
      )
  }
  @core.ComputationBinding::new(id=Some(id), target~, spec~)
}

///|
/// `Doc` / `Link` are event-folded; `FactDoc` / `FactLink` are the structurally
/// identical fact controls written by an action handler. Each record has a
/// downstream global `Count` and an `OutboxSpec` capturing old records.
fn efe_schema(folder : EfeFolder) -> @core.Schema raise @core.SchemaError {
  let user = @core.Entity::new("User", properties=[
    @core.Property::string("name"),
  ])
  let tag = @core.Entity::new("Tag", properties=[
    @core.Property::string("label"),
  ])
  let doc = @core.Entity::new("Doc", properties=efe_doc_properties())
  let fact_doc = @core.Entity::new("FactDoc", properties=efe_doc_properties())
  let link = @core.Relation::new(
    name=Some("Link"),
    source="User",
    source_property="links",
    target="Tag",
    target_property="linked_users",
    cardinality=@core.Cardinality::ManyToMany,
    properties=efe_link_properties(),
  )
  let fact_link = @core.Relation::new(
    name=Some("FactLink"),
    source="User",
    source_property="fact_links",
    target="Tag",
    target_property="fact_linked_users",
    cardinality=@core.Cardinality::ManyToMany,
    properties=efe_link_properties(),
  )
  let payload = @core.Payload::new([
    @core.PayloadItem::new(
      "title",
      @core.PayloadItemType::Scalar(@core.ScalarType::String),
      required=true,
    ),
    @core.PayloadItem::new(
      "email",
      @core.PayloadItemType::Scalar(@core.ScalarType::String),
      required=true,
    ),
    @core.PayloadItem::new(
      "tag_id",
      @core.PayloadItemType::Scalar(@core.ScalarType::String),
      required=true,
    ),
  ])
  let records = ["Doc", "FactDoc", "Link", "FactLink"]
  let dicts : Array[@core.RealDictionary] = []
  let bindings : Array[@core.ComputationBinding] = [
    efe_binding(
      folder,
      "efe_doc_folder",
      @core.BindingTarget::Entity("Doc"),
      "doc",
    ),
    efe_binding(
      folder,
      "efe_link_folder",
      @core.BindingTarget::Relation("Link"),
      "link",
    ),
  ]
  let outboxes : Array[@core.OutboxSpec] = []
  for name in records {
    dicts.push(
      @core.RealDictionary::new("count_" + name, @core.ScalarType::Int),
    )
    bindings.push(
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Global("count_" + name),
        spec=@core.ComputationSpec::Count(
          @core.CountSpec::new(record_name=name),
        ),
      ),
    )
    outboxes.push(
      @core.OutboxSpec::new(
        name="ob_" + name,
        topic="efe",
        source_record=name,
        include_old_record=true,
      ),
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "efe_mod",
      entities=[user, tag, doc, fact_doc],
      relations=[link, fact_link],
      dictionaries=dicts,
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
      computation_bindings=bindings,
      outboxes~,
    ),
  ])
}

///|
fn efe_doc_fields(
  ev : @storage.RecordMutationEvent,
) -> Map[String, @driver.SqlValue] {
  Map([
    ("title", efe_text(efe_payload_text(ev, "title"))),
    ("owner_id", efe_text(efe_event_user(ev))),
    ("email", efe_text(efe_payload_text(ev, "email"))),
  ])
}

///|
fn efe_link_fields(
  ev : @storage.RecordMutationEvent,
) -> Map[String, @driver.SqlValue] {
  Map([
    ("title", efe_text(efe_payload_text(ev, "title"))),
    ("email", efe_text(efe_payload_text(ev, "email"))),
  ])
}

///|
async fn efe_fold_into(
  ctx : @runtime.ComputationContext,
  target : String,
  ev : @storage.RecordMutationEvent,
  emitted : Array[@storage.RecordMutationEvent],
) -> Unit raise @runtime.RuntimeError {
  if target == "doc" {
    let _ = ctx.create_owned_entity("Doc", efe_doc_fields(ev), emitted)
  } else {
    let _ = ctx.create_owned_relation(
      "Link",
      efe_event_user(ev),
      efe_payload_text(ev, "tag_id"),
      emitted,
      properties=efe_link_fields(ev),
    )
  }
}

///|
/// Captures the mutation events committed by `erase_subject`.
priv struct EfeEraseSpy {
  events : Array[@storage.RecordMutationEvent]
}

///|
impl @runtime.RuntimeHook for EfeEraseSpy with fn on_setup(
  _self,
  _storage,
  _driver,
) {
  ()
}

///|
impl @runtime.RuntimeHook for EfeEraseSpy with fn before_commit(
  _self,
  _tx,
  _events,
) {
  ()
}

///|
impl @runtime.RuntimeHook for EfeEraseSpy with fn after_commit(
  self,
  event_id,
  events,
) {
  if event_id == "erase_subject" {
    for ev in events {
      self.events.push(ev)
    }
  }
}

///|
impl @runtime.RuntimeHook for EfeEraseSpy with fn on_async_scheduled(
  _self,
  _ctx,
  _comp_id,
  _target,
  _host_id,
  _payload,
) {
  ()
}

///|
priv struct EfeHarness {
  ctrl : @runtime.Controller
  outbox : @async_computations.OutboxEngine
  spy : EfeEraseSpy
}

///|
fn efe_harness(
  schema : @core.Schema,
  drv : &@driver.DatabaseDriver,
) -> EfeHarness raise {
  let cbs = @computations.ComputationCallbacks::new()
  for target in ["doc", "link"] {
    cbs.register_transform_event("efe_tf_" + target, fn(_ctx, ev) {
      if target == "doc" {
        [@computations.TransformRowOutput::entity(efe_doc_fields(ev))]
      } else {
        [
          @computations.TransformRowOutput::relation(
            source_id=efe_event_user(ev),
            target_id=efe_payload_text(ev, "tag_id"),
            properties=efe_link_fields(ev),
          ),
        ]
      }
    })
    cbs.register_custom_handlers(
      "efe_custom_" + target,
      @computations.CustomComputationHandlers::new(
        apply_event=Some(async fn(
          ctx,
          ev,
          _host_id,
          _current,
        ) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
          let emitted : Array[@storage.RecordMutationEvent] = []
          efe_fold_into(ctx, target, ev, emitted)
          @runtime.ComputationOutput::Mutations
        }),
      ),
    )
    cbs.register_state_mutation("efe_sm_" + target, async fn(
      ctx,
      _from,
      _to,
      ev,
    ) -> Unit raise @runtime.RuntimeError {
      let emitted : Array[@storage.RecordMutationEvent] = []
      match ev {
        // Initialization at setup carries no event and writes no record.
        None => ()
        Some(e) => efe_fold_into(ctx, target, e, emitted)
      }
    })
  }
  let ctrl = @runtime.Controller::new(
    schema,
    drv,
    clock=@runtime.ManualClock::new(initial_ms=1_000L),
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(cbs),
    ),
  )
  ctrl.register_action("CreateFactDoc", async fn(wctx, ictx) {
    let get = fn(k : String) {
      ictx.payload.get(k).unwrap_or(@driver.SqlValue::Null)
    }
    let uid = ictx.user_id.unwrap_or("")
    let _ = wctx.create_fact(
      "FactDoc",
      Map([
        ("title", get("title")),
        ("owner_id", efe_text(uid)),
        ("email", get("email")),
      ]),
    )
    let tag_id = match get("tag_id") {
      @driver.SqlValue::Text(s) => s
      _ => ""
    }
    let _ = wctx.create_relation(
      "FactLink",
      uid,
      tag_id,
      properties=Map([("title", get("title")), ("email", get("email"))]),
    )
  })
  let outbox = @async_computations.OutboxEngine::new(schema)
  outbox.attach(ctrl)
  let spy : EfeEraseSpy = { events: [], }
  ctrl.register_hook(spy)
  { ctrl, outbox, spy, }
}

///|
fn efe_ictx(uid : String, tag_id : String) -> @runtime.InteractionContext {
  @runtime.InteractionContext::new(
    user_id=Some(uid),
    payload=Map([
      ("title", efe_text(uid + "-doc")),
      ("email", efe_text(uid + "@example.test")),
      ("tag_id", efe_text(tag_id)),
    ]),
  )
}

///|
async fn efe_seed(ctrl : @runtime.Controller) -> Unit {
  for uid in ["u1", "u2"] {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "User",
        Map([("id", efe_text(uid)), ("name", efe_text(uid))]),
      )
  }
  for tid in ["t1", "t2"] {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "Tag",
        Map([("id", efe_text(tid)), ("label", efe_text(tid))]),
      )
  }
}

///|
fn efe_str(v : @driver.SqlValue?) -> String {
  match v {
    Some(@driver.SqlValue::Text(s)) => s
    Some(@driver.SqlValue::Null) => "NULL"
    Some(other) => @debug.to_string(other)
    None => "-"
  }
}

///|
fn efe_first(r : @storage.Record, keys : Array[String]) -> String {
  for k in keys {
    match r.get(k) {
      Some(v) => return efe_str(Some(v))
      None => ()
    }
  }
  "-"
}

///|
/// Owner, title and email of a `Doc`-shaped row or a `Link`-shaped edge.
fn efe_row_line(r : @storage.Record) -> String {
  efe_first(r, ["owner_id", "source_id", "source"]) +
  "|" +
  efe_str(r.get("title")) +
  "|" +
  efe_str(r.get("email"))
}

///|
fn efe_sorted(lines : Array[String]) -> Array[String] {
  lines.sort_by(fn(a, b) { a.lexical_compare(b) })
  lines
}

///|
async fn efe_rows(
  ctrl : @runtime.Controller,
  name : String,
  is_relation : Bool,
) -> Array[String] {
  let rows = if is_relation {
    ctrl.find_relations(name)
  } else {
    ctrl.find_records(name)
  }
  efe_sorted(rows.map(efe_row_line))
}

///|
fn efe_mentions(j : Json?, needle : String) -> Bool {
  match j {
    Some(v) => v.stringify().contains(needle)
    None => false
  }
}

///|
/// Everything an erasure makes observable about record `name`, with the record
/// name itself left out so an event-folded record and its fact control can be
/// compared directly.
async fn efe_observe(
  h : EfeHarness,
  drv : &@driver.DatabaseDriver,
  report : @runtime.SubjectErasureReport,
  name : String,
  is_relation : Bool,
) -> String {
  let report_line = match
    report.records.iter().find_first(fn(r) { r.record_name == name }) {
    Some(r) =>
      "rows=" +
      r.affected_rows.to_string() +
      " is_relation=" +
      r.is_relation.to_string() +
      " cols=" +
      @debug.to_string(r.affected_columns)
    None => "absent"
  }
  let events : Array[String] = []
  for ev in h.spy.events {
    if ev.record_name != name {
      continue
    }
    let rec = match ev.record {
      Some(r) => efe_row_line(r)
      None => "-"
    }
    let old = match ev.old_record {
      Some(r) => efe_row_line(r)
      None => "-"
    }
    events.push(@debug.to_string(ev.kind) + " new=" + rec + " old=" + old)
  }
  let outbox_lines : Array[String] = []
  for e in h.outbox.list_entries(drv) {
    if e.source_record != name {
      continue
    }
    outbox_lines.push(
      e.mutation_kind +
      " payload_u1=" +
      efe_mentions(Some(e.payload), "u1@example.test").to_string() +
      " old_u1=" +
      efe_mentions(e.old_record, "u1@example.test").to_string() +
      " payload_anon=" +
      efe_mentions(Some(e.payload), "ANON-U1").to_string() +
      " subjects=" +
      @debug.to_string(e.subject_refs.map(fn(s) { s.subject_id })),
    )
  }
  let count = h.ctrl.get_global_value("count_" + name)
  [
    "rows: " + @debug.to_string(efe_rows(h.ctrl, name, is_relation)),
    "report: " + report_line,
    "events: " + @debug.to_string(efe_sorted(events)),
    "count: " + @debug.to_string(count),
    "outbox: " + @debug.to_string(efe_sorted(outbox_lines)),
  ].join("\n")
}

///|
fn efe_mode_name(mode : @runtime.PiiErasureMode) -> String {
  match mode {
    @runtime.PiiErasureMode::Erase => "Erase"
    @runtime.PiiErasureMode::Pseudonymize(_) => "Pseudonymize"
  }
}

///|
/// The fact controls, checked on their own before they are used as the
/// expectation for the event-folded records.
async fn efe_assert_fact_controls(
  h : EfeHarness,
  mode : @runtime.PiiErasureMode,
) -> Unit {
  let docs = efe_rows(h.ctrl, "FactDoc", false)
  let links = efe_rows(h.ctrl, "FactLink", true)
  match mode {
    @runtime.PiiErasureMode::Erase => {
      assert_eq(docs, ["u2|u2-doc|u2@example.test"])
      assert_eq(links, ["u2|u2-doc|u2@example.test"])
    }
    @runtime.PiiErasureMode::Pseudonymize(_) => {
      assert_eq(docs.length(), 2)
      assert_eq(links.length(), 2)
      assert_true(docs.contains("u2|u2-doc|u2@example.test"))
      assert_true(links.contains("u2|u2-doc|u2@example.test"))
      for line in docs + links {
        assert_true(!line.contains("u1@example.test"))
      }
    }
  }
}

///|
/// Runs one erasure and appends `(event-folded observation, fact observation)`
/// for the entity and the relation to `acc`. The fact controls are asserted on
/// their own first; the comparison itself is asserted by the caller over every
/// mode at once, so a failure shows all records and modes that differ.
async fn efe_run(
  drv : &@driver.DatabaseDriver,
  folder : EfeFolder,
  mode : @runtime.PiiErasureMode,
  acc : Array[(String, String)],
) -> Unit {
  let schema = efe_schema(folder)
  assert_true(schema.is_derived_entity("Doc"))
  assert_true(schema.is_derived_relation("Link"))
  let h = efe_harness(schema, drv)
  h.ctrl.setup()
  efe_seed(h.ctrl)
  for pair in [("u1", "t1"), ("u2", "t2")] {
    let (uid, tid) = pair
    let _ = h.ctrl.dispatch("CreateDoc", efe_ictx(uid, tid))
    let _ = h.ctrl.dispatch("CreateFactDoc", efe_ictx(uid, tid))
  }
  // Both sides hold the same two rows before the erasure.
  assert_eq(efe_rows(h.ctrl, "Doc", false), efe_rows(h.ctrl, "FactDoc", false))
  assert_eq(efe_rows(h.ctrl, "Link", true), efe_rows(h.ctrl, "FactLink", true))
  assert_eq(efe_rows(h.ctrl, "Doc", false).length(), 2)
  let report = h.ctrl.erase_subject("User", "u1", mode)
  efe_assert_fact_controls(h, mode)
  let label = efe_folder_name(folder) + " / " + efe_mode_name(mode)
  acc.push(
    (
      label + " / entity\n" + efe_observe(h, drv, report, "Doc", false),
      label + " / entity\n" + efe_observe(h, drv, report, "FactDoc", false),
    ),
  )
  acc.push(
    (
      label + " / relation\n" + efe_observe(h, drv, report, "Link", true),
      label + " / relation\n" + efe_observe(h, drv, report, "FactLink", true),
    ),
  )
}

///|
fn efe_assert_matches(acc : Array[(String, String)]) -> Unit raise {
  assert_eq(acc.length() > 0, true)
  let event_folded = acc.map(fn(p) { p.0 }).join("\n---\n")
  let fact = acc.map(fn(p) { p.1 }).join("\n---\n")
  assert_eq(event_folded, fact)
}

///|
async fn efe_both_modes(
  drv_factory : async (async (&@driver.DatabaseDriver) -> Unit) -> Unit,
  folder : EfeFolder,
) -> Unit {
  let acc : Array[(String, String)] = []
  drv_factory(async fn(drv) {
    efe_run(drv, folder, @runtime.PiiErasureMode::Erase, acc)
  })
  drv_factory(async fn(drv) {
    efe_run(drv, folder, @runtime.PiiErasureMode::Pseudonymize("ANON-U1"), acc)
  })
  efe_assert_matches(acc)
}

///|
async fn efe_on_sqlite(f : async (&@driver.DatabaseDriver) -> Unit) -> Unit {
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  f(drv)
  drv.close()
}

///|
async fn efe_on_pg(f : async (&@driver.DatabaseDriver) -> Unit) -> Unit {
  let _ : Unit = @driver.with_isolated_pg_db(
    "event_folded_erase",
    max_connections=6,
    async fn(pg) {
      let drv : &@driver.DatabaseDriver = pg
      f(drv)
    },
  )
}

///|
async test "event-folded erase sqlite: event-track Transform entity and relation match the fact controls" {
  efe_both_modes(efe_on_sqlite, EfeFolder::EventTrackTransform)
}

///|
async test "event-folded erase pg: event-track Transform entity and relation match the fact controls" {
  efe_both_modes(efe_on_pg, EfeFolder::EventTrackTransform)
}

///|
async test "event-folded erase sqlite: event Custom entity and relation match the fact controls" {
  efe_both_modes(efe_on_sqlite, EfeFolder::EventCustom)
}

///|
async test "event-folded erase pg: event Custom entity and relation match the fact controls" {
  efe_both_modes(efe_on_pg, EfeFolder::EventCustom)
}

///|
async test "event-folded erase sqlite: whole-record StateMachine entity and relation match the fact controls" {
  efe_both_modes(efe_on_sqlite, EfeFolder::EventStateMachine)
}

///|
async test "event-folded erase pg: whole-record StateMachine entity and relation match the fact controls" {
  efe_both_modes(efe_on_pg, EfeFolder::EventStateMachine)
}

///|
async test "event-folded erase sqlite: async_config Transform on the builtin registry matches the fact controls" {
  efe_both_modes(efe_on_sqlite, EfeFolder::AsyncConfigTransform)
}

///|
async test "event-folded erase pg: async_config Transform on the builtin registry matches the fact controls" {
  efe_both_modes(efe_on_pg, EfeFolder::AsyncConfigTransform)
}

// ---------------------------------------------------------------------------
// `AsyncComputationEngine` takeover: the `Doc` binding is executed by an engine
// definition registered under its id, so `Doc` rows are written when a worker
// result is applied. At the moment the erasure runs they are erased exactly like
// the fact control.
// ---------------------------------------------------------------------------

///|
fn efe_engine() -> @async_computations.AsyncComputationEngine raise {
  let engine = @async_computations.AsyncComputationEngine::new()
  engine.register(
    @async_computations.AsyncComputationDef::new(
      "efe_doc_folder",
      @runtime.ComputationTarget::Entity("Doc"),
      data_dep_sources=[@core.interaction_event_entity_name],
      compute=fn(_ctx, _host_id) {
        @async_computations.AsyncComputeOutcome::Async(
          args=Json::object(Map([])),
          freshness_key=None,
        )
      },
      async_return=async fn(rctx, result, _args) {
        let emitted : Array[@storage.RecordMutationEvent] = []
        let row : Map[String, @driver.SqlValue] = Map([])
        match result {
          Some(Object(m)) =>
            for k in ["title", "owner_id", "email"] {
              match m.get(k) {
                Some(String(s)) => row.set(k, efe_text(s))
                _ => ()
              }
            }
          _ => ()
        }
        let _ = rctx.comp_ctx.create_owned_entity("Doc", row, emitted)
        @async_computations.AsyncReturnApplyResult::Mutations
      },
    ),
  )
  engine
}

///|
async fn efe_engine_run(
  drv : &@driver.DatabaseDriver,
  mode : @runtime.PiiErasureMode,
  acc : Array[(String, String)],
) -> Unit {
  let schema = efe_schema(EfeFolder::AsyncEngineTransform)
  let h = efe_harness(schema, drv)
  let engine = efe_engine()
  engine.attach(h.ctrl)
  h.ctrl.setup()
  efe_seed(h.ctrl)
  for pair in [("u1", "t1"), ("u2", "t2")] {
    let (uid, tid) = pair
    let _ = h.ctrl.dispatch("CreateDoc", efe_ictx(uid, tid))
    let tasks = engine.list_tasks(drv, "efe_doc_folder")
    let task_id = tasks[tasks.length() - 1].id
    let result = Json::object(
      Map([
        ("title", Json::string(uid + "-doc")),
        ("owner_id", Json::string(uid)),
        ("email", Json::string(uid + "@example.test")),
      ]),
    )
    let _ = engine.complete_task_as_worker(
      drv, "efe_doc_folder", task_id, result,
    )
    assert_true(
      engine.handle_async_return(h.ctrl, "efe_doc_folder", task_id)
      is @async_computations.AsyncReturnOutcome::Applied(
        post_commit_failures=[],
      ),
    )
    let _ = h.ctrl.dispatch("CreateFactDoc", efe_ictx(uid, tid))
  }
  assert_eq(efe_rows(h.ctrl, "Doc", false), efe_rows(h.ctrl, "FactDoc", false))
  assert_eq(efe_rows(h.ctrl, "Doc", false).length(), 2)
  let report = h.ctrl.erase_subject("User", "u1", mode)
  efe_assert_fact_controls(h, mode)
  let label = "engine takeover / " + efe_mode_name(mode)
  acc.push(
    (
      label + "\n" + efe_observe(h, drv, report, "Doc", false),
      label + "\n" + efe_observe(h, drv, report, "FactDoc", false),
    ),
  )
}

///|
async test "event-folded erase sqlite: AsyncComputationEngine-backed entity matches the fact control" {
  let acc : Array[(String, String)] = []
  efe_on_sqlite(async fn(drv) {
    efe_engine_run(drv, @runtime.PiiErasureMode::Erase, acc)
  })
  efe_on_sqlite(async fn(drv) {
    efe_engine_run(drv, @runtime.PiiErasureMode::Pseudonymize("ANON-U1"), acc)
  })
  efe_assert_matches(acc)
}

///|
async test "event-folded erase pg: AsyncComputationEngine-backed entity matches the fact control" {
  let acc : Array[(String, String)] = []
  efe_on_pg(async fn(drv) {
    efe_engine_run(drv, @runtime.PiiErasureMode::Erase, acc)
  })
  efe_on_pg(async fn(drv) {
    efe_engine_run(drv, @runtime.PiiErasureMode::Pseudonymize("ANON-U1"), acc)
  })
  efe_assert_matches(acc)
}

// ---------------------------------------------------------------------------
// State-derived views keep their behaviour: `erase_subject` does not touch them
// directly; they follow their erased sources through recomputation.
// ---------------------------------------------------------------------------

///|
fn efe_view_schema() -> @core.Schema raise @core.SchemaError {
  let user = @core.Entity::new("User", properties=[
    @core.Property::string("name"),
  ])
  let tag = @core.Entity::new("Tag", properties=[
    @core.Property::string("label"),
  ])
  let fact_doc = @core.Entity::new("FactDoc", properties=efe_doc_properties())
  let view = @core.Entity::new("View", properties=efe_doc_properties())
  let view_link = @core.Relation::new(
    name=Some("ViewLink"),
    source="User",
    source_property="view_links",
    target="Tag",
    target_property="view_linked_users",
    cardinality=@core.Cardinality::ManyToMany,
    properties=efe_link_properties(),
  )
  let track = @core.TransformTrack::DataTrack(record_name="FactDoc", attribute_query=[
    "title", "owner_id", "email",
  ])
  @core.Schema::compile([
    @core.SchemaModule::new(
      "efe_view_mod",
      entities=[user, tag, fact_doc, view],
      relations=[view_link],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("efe_view"),
          target=@core.BindingTarget::Entity("View"),
          spec=@core.ComputationSpec::Transform(
            @core.TransformSpec::new(track~, callback_name="efe_view_rows"),
          ),
        ),
        @core.ComputationBinding::new(
          id=Some("efe_view_link"),
          target=@core.BindingTarget::Relation("ViewLink"),
          spec=@core.ComputationSpec::Transform(
            @core.TransformSpec::new(track~, callback_name="efe_view_links"),
          ),
        ),
      ],
    ),
  ])
}

///|
async fn efe_view_run(
  drv : &@driver.DatabaseDriver,
  mode : @runtime.PiiErasureMode,
) -> Unit {
  let schema = efe_view_schema()
  assert_true(schema.is_derived_entity("View"))
  assert_true(!schema.is_event_folded_entity("View"))
  assert_true(schema.is_derived_relation("ViewLink"))
  assert_true(!schema.is_event_folded_relation("ViewLink"))
  let cbs = @computations.ComputationCallbacks::new()
  let pick = fn(rec : @storage.Record, k : String) {
    rec.get(k).unwrap_or(@driver.SqlValue::Null)
  }
  cbs.register_transform_data("efe_view_rows", fn(_ctx, rec) {
    [
      @computations.TransformRowOutput::entity(
        Map([
          ("title", pick(rec, "title")),
          ("owner_id", pick(rec, "owner_id")),
          ("email", pick(rec, "email")),
        ]),
      ),
    ]
  })
  cbs.register_transform_data("efe_view_links", fn(_ctx, rec) {
    [
      @computations.TransformRowOutput::relation(
        source_id=efe_str(rec.get("owner_id")),
        target_id="t1",
        properties=Map([
          ("title", pick(rec, "title")),
          ("email", pick(rec, "email")),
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
  ctrl.setup()
  efe_seed(ctrl)
  for uid in ["u1", "u2"] {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "FactDoc",
        Map([
          ("title", efe_text(uid + "-doc")),
          ("owner_id", efe_text(uid)),
          ("email", efe_text(uid + "@example.test")),
        ]),
      )
  }
  assert_eq(efe_rows(ctrl, "View", false), efe_rows(ctrl, "FactDoc", false))
  assert_eq(efe_rows(ctrl, "ViewLink", true), efe_rows(ctrl, "FactDoc", false))
  let report = ctrl.erase_subject("User", "u1", mode)
  // The views are not erased directly ...
  let names = report.records.map(fn(r) { r.record_name })
  assert_true(names.contains("FactDoc"))
  assert_true(!names.contains("View"))
  assert_true(!names.contains("ViewLink"))
  // ... they follow the erased source through recomputation.
  let facts = efe_rows(ctrl, "FactDoc", false)
  match mode {
    @runtime.PiiErasureMode::Erase =>
      assert_eq(facts, ["u2|u2-doc|u2@example.test"])
    @runtime.PiiErasureMode::Pseudonymize(_) => {
      assert_eq(facts.length(), 2)
      for line in facts {
        assert_true(!line.contains("u1@example.test"))
      }
    }
  }
  assert_eq(efe_rows(ctrl, "View", false), facts)
  assert_eq(efe_rows(ctrl, "ViewLink", true), facts)
}

///|
async test "state-derived view erase sqlite: views are not erased directly and follow their sources" {
  efe_on_sqlite(async fn(drv) {
    efe_view_run(drv, @runtime.PiiErasureMode::Erase)
  })
  efe_on_sqlite(async fn(drv) {
    efe_view_run(drv, @runtime.PiiErasureMode::Pseudonymize("ANON-U1"))
  })
}

///|
async test "state-derived view erase pg: views are not erased directly and follow their sources" {
  efe_on_pg(async fn(drv) { efe_view_run(drv, @runtime.PiiErasureMode::Erase) })
  efe_on_pg(async fn(drv) {
    efe_view_run(drv, @runtime.PiiErasureMode::Pseudonymize("ANON-U1"))
  })
}
