// Effects of `erase_subject` on the subject's interaction event rows that live
// in a schema-declared event entity.
//
// Differential check: the schema holds a dedicated event entity `AuditEvent`
// and a fact entity `AuditFact` with the same columns (the same `@pii` and
// `ExternalBlobRef` declarations) and the same data-based keyed count on top.
// Both receive rows with the same shape for every subject. After the erasure
// every observable of the event entity is compared with the fact entity: rows,
// committed mutation events, the `before_commit` batch, derived counts, the
// blob store, pre-erasure hook snapshots and the report. The only differences
// allowed are:
// - `Pseudonymize` deletes the event row while it overwrites the fact row;
// - the event row is counted in `interaction_events_erased`, the fact row in
//   `fact_rows_erased` / `fact_rows_pseudonymized`;
// - the in-flight event row of a same-transaction tail erasure is kept.
//
// The blob store is content-addressed, so every row offloads distinct bytes:
// rows sharing a payload would share one blob and hide a leftover.

///|
fn iee_text(s : String) -> @driver.SqlValue {
  @driver.SqlValue::Text(s)
}

///|
fn iee_str(v : @driver.SqlValue?) -> String {
  match v {
    Some(@driver.SqlValue::Text(s)) => s
    _ => "<none>"
  }
}

///|
fn iee_pii(path : String) -> @core.FieldSensitivity {
  @core.FieldSensitivity::Pii(subject_kind="User", subject_key_path=path)
}

///|
fn iee_payload() -> @core.Payload {
  @core.Payload::new([
    @core.PayloadItem::new(
      "note",
      @core.PayloadItemType::Scalar(@core.ScalarType::String),
      required=true,
    ),
  ])
}

///|
fn iee_interactions(
  event_entity : String,
  tail_mode : @core.AutoEraseMode,
) -> Array[@core.Interaction] {
  [
    @core.Interaction::public(
      name="Ping",
      action=@core.Action::new("ping", kind=@core.ActionKind::Create),
      payload=Some(iee_payload()),
      event_entity_name=event_entity,
    ),
    // Erases its own user in the dispatch transaction (tail erasure).
    @core.Interaction::public(
      name="Forget",
      action=@core.Action::new("forget", kind=@core.ActionKind::Create),
      payload=Some(iee_payload()),
      event_entity_name=event_entity,
      auto_erase_subject=Some(
        @core.AutoEraseSubjectSpec::new(
          subject_kind="User",
          subject_id_path="user_id",
          mode=tail_mode,
        ),
      ),
    ),
  ]
}

///|
/// `User.<property>` counts the rows of `source` whose `user_id` is the user.
fn iee_count_binding(
  property : String,
  source : String,
) -> @core.ComputationBinding {
  @core.ComputationBinding::new(
    id=Some("user_" + property),
    target=@core.BindingTarget::Property(record="User", property~),
    spec=@core.ComputationSpec::Count(@core.CountSpec::new(record_name=source)),
    join_key=Some(
      @core.JoinKeySpec::equi_join([
        @core.KeyEquiJoinPair::new(
          host_property="id",
          source_property="user_id",
        ),
      ]),
    ),
  )
}

///|
/// The interaction event columns with `@pii` on `user_id` and on an offloaded
/// `payload_json`. Used for both the event entity and its fact twin.
fn iee_pii_row_properties() -> Array[@core.Property] {
  [
    @core.Property::string("interaction_name"),
    @core.Property::string(
      "user_id",
      nullable=true,
      sensitivity=iee_pii("user_id"),
    ),
    @core.Property::new(
      "payload_json",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      storage_mode=@core.StorageMode::ExternalBlobRef(max_inline_bytes=16),
      sensitivity=iee_pii("user_id"),
    ),
    @core.Property::int("created_at"),
  ]
}

///|
fn iee_twin_schema(
  tail_mode : @core.AutoEraseMode,
) -> @core.Schema raise @core.SchemaError {
  let user = @core.Entity::new("User", properties=[
    @core.Property::string("name"),
    @core.Property::int("event_count", nullable=true),
    @core.Property::int("fact_count", nullable=true),
  ])
  let audit_event = @core.Entity::new(
    "AuditEvent",
    properties=iee_pii_row_properties(),
  )
  let audit_fact = @core.Entity::new(
    "AuditFact",
    properties=iee_pii_row_properties(),
  )
  @core.Schema::compile([
    @core.SchemaModule::new(
      "iee_twin",
      entities=[user, audit_event, audit_fact],
      interactions=iee_interactions("AuditEvent", tail_mode),
      computation_bindings=[
        iee_count_binding("event_count", "AuditEvent"),
        iee_count_binding("fact_count", "AuditFact"),
      ],
    ),
  ])
}

///|
/// Records what the erasure hands to the runtime hooks.
priv struct IeeSpy {
  // One entry per `before_commit` call: `(record_name, kind)` of every event.
  before_commits : Array[Array[(String, String)]]
  // `(record_name, kind)` of every committed event, in order.
  committed : Array[(String, String)]
  // `(record_name, "record_id:affected_columns")` of every pre-erasure snapshot.
  snapshots : Array[(String, String)]
  // URIs of the blobs scheduled for reclamation.
  hook_blob_uris : Array[String]
}

///|
fn IeeSpy::new() -> IeeSpy {
  { before_commits: [], committed: [], snapshots: [], hook_blob_uris: [], }
}

///|
fn IeeSpy::reset(self : IeeSpy) -> Unit {
  self.before_commits.clear()
  self.committed.clear()
  self.snapshots.clear()
  self.hook_blob_uris.clear()
}

///|
fn iee_event_labels(
  events : Array[@storage.RecordMutationEvent],
) -> Array[(String, String)] {
  let out : Array[(String, String)] = []
  for ev in events {
    out.push((ev.record_name, @debug.to_string(ev.kind)))
  }
  out
}

///|
impl @runtime.RuntimeHook for IeeSpy with fn on_setup(_self, _storage, _driver) {
  ()
}

///|
impl @runtime.RuntimeHook for IeeSpy with fn before_commit(self, _tx, events) {
  self.before_commits.push(iee_event_labels(events))
}

///|
impl @runtime.RuntimeHook for IeeSpy with fn after_commit(self, _id, events) {
  for label in iee_event_labels(events) {
    self.committed.push(label)
  }
}

///|
impl @runtime.RuntimeHook for IeeSpy with fn on_async_scheduled(
  _self,
  _ctx,
  _id,
  _target,
  _host,
  _payload,
) {
  ()
}

///|
impl @runtime.PiiErasureHook for IeeSpy with fn on_erase_subject(
  _self,
  _tx,
  _kind,
  _id,
  _mode,
) {
  0
}

///|
impl @runtime.PiiErasureHook for IeeSpy with fn on_erase_subject_with_context(
  self,
  _tx,
  ctx,
) {
  for snap in ctx.before_snapshots {
    self.snapshots.push(
      (snap.record_name, snap.record_id + ":" + snap.affected_columns.join("+")),
    )
  }
  for desc in ctx.external_blobs {
    self.hook_blob_uris.push(desc.uri)
  }
  0
}

///|
/// Kinds of the events on `record_name`, in order.
fn iee_kinds_of(
  labels : Array[(String, String)],
  record_name : String,
) -> Array[String] {
  let out : Array[String] = []
  for label in labels {
    if label.0 == record_name {
      out.push(label.1)
    }
  }
  out
}

///|
/// Kinds of the events on `record_name` in the `before_commit` calls that
/// carry any, one entry per such call.
fn iee_before_commit_kinds(
  spy : IeeSpy,
  record_name : String,
) -> Array[Array[String]] {
  let out : Array[Array[String]] = []
  for call in spy.before_commits {
    let kinds = iee_kinds_of(call, record_name)
    if kinds.length() > 0 {
      out.push(kinds)
    }
  }
  out
}

///|
/// The snapshots taken on `record_name`, as `record_id:affected_columns`,
/// sorted.
fn iee_snapshots_of(spy : IeeSpy, record_name : String) -> Array[String] {
  let out : Array[String] = []
  for snap in spy.snapshots {
    if snap.0 == record_name {
      out.push(snap.1)
    }
  }
  out.sort_by(fn(a, b) { a.lexical_compare(b) })
  out
}

///|
/// URI of the blob that holds the row's offloaded `payload_json`.
fn iee_blob_uri(row : @storage.Record) -> String raise {
  let raw = match row.get("payload_json") {
    Some(@driver.SqlValue::Text(s)) => s
    Some(@driver.SqlValue::Bytes(b)) =>
      @storage.utf8_decode_bytes(b).unwrap_or("")
    _ => ""
  }
  match @storage.ExternalBlobDescriptor::parse(raw) {
    Some(desc) => desc.uri
    None => fail("payload_json is not offloaded: " + raw)
  }
}

///|
/// Every row as `interaction_name|user_id`, sorted.
fn iee_rows(rows : Array[@storage.Record]) -> Array[String] {
  let out : Array[String] = []
  for r in rows {
    out.push(
      iee_str(r.get("interaction_name")) + "|" + iee_str(r.get("user_id")),
    )
  }
  out.sort_by(fn(a, b) { a.lexical_compare(b) })
  out
}

///|
async fn iee_find_row(
  ctrl : @runtime.Controller,
  entity : String,
  id : String,
) -> @storage.Record {
  match ctrl.find_one(entity, @storage.MatchExp::Eq("id", iee_text(id))) {
    Some(row) => row
    None => fail("row " + id + " of " + entity + " not found")
  }
}

///|
/// The single row of `entity` written for `uid` by the seed.
async fn iee_seed_row(
  ctrl : @runtime.Controller,
  entity : String,
  uid : String,
) -> @storage.Record {
  let rows = ctrl.find_records(
    entity,
    match_exp=@storage.MatchExp::Eq("user_id", iee_text(uid)),
  )
  assert_eq(rows.length(), 1)
  rows[0]
}

///|
async fn iee_count(
  ctrl : @runtime.Controller,
  uid : String,
  property : String,
) -> Int64 {
  match iee_find_row(ctrl, "User", uid).get(property) {
    Some(@driver.SqlValue::Int(n)) => n
    _ => -1
  }
}

///|
fn iee_ping_ctx(uid : String, note : String) -> @runtime.InteractionContext {
  @runtime.InteractionContext::new(
    user_id=Some(uid),
    payload=Map([("note", iee_text(note))]),
  )
}

///|
/// Two subjects, each with one event row (`dispatch("Ping")`). The payloads
/// never mention a subject id and differ per subject.
async fn iee_seed_events(ctrl : @runtime.Controller) -> Unit {
  for pair in [("u1", "alpha"), ("u2", "beta")] {
    let (uid, tag) = pair
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "User",
        Map([("id", iee_text(uid)), ("name", iee_text(tag))]),
      )
    let _ = ctrl.dispatch(
      "Ping",
      iee_ping_ctx(uid, "an event note long enough to be offloaded: " + tag),
    )
  }
}

///|
/// The fact twin of every seeded event row.
async fn iee_seed_fact_twins(ctrl : @runtime.Controller) -> Unit {
  for pair in [("u1", "alpha"), ("u2", "beta")] {
    let (uid, tag) = pair
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "AuditFact",
        Map([
          ("interaction_name", iee_text("Ping")),
          ("user_id", iee_text(uid)),
          (
            "payload_json",
            iee_text("a fact payload long enough to be offloaded: " + tag),
          ),
          ("created_at", @driver.SqlValue::Int(1)),
        ]),
      )
  }
}

///|
fn iee_pii_mode(mode : @core.AutoEraseMode) -> @runtime.PiiErasureMode {
  match mode {
    @core.AutoEraseMode::Erase => @runtime.PiiErasureMode::Erase
    @core.AutoEraseMode::Pseudonymize(token) =>
      @runtime.PiiErasureMode::Pseudonymize(token)
  }
}

///|
fn iee_record_entry(
  report : @runtime.SubjectErasureReport,
  record_name : String,
) -> String {
  for entry in report.records {
    if entry.record_name == record_name {
      return "rows=" +
        entry.affected_rows.to_string() +
        " columns=" +
        entry.affected_columns.join("+")
    }
  }
  "<no entry>"
}

///|
/// Event rows that match `@pii` columns declared on their dedicated event
/// entity, compared with their fact twins. `tail` runs the erasure as the
/// same-transaction tail of `dispatch("Forget")`, whose own event row is in
/// flight; otherwise `Controller::erase_subject` runs it.
async fn iee_twin_run(
  drv : &@driver.DatabaseDriver,
  mode : @core.AutoEraseMode,
  tail : Bool,
) -> Unit {
  let blob_store = @storage.InMemoryBlobStore::new()
  let schema = iee_twin_schema(mode)
  let ctrl = @runtime.Controller::new(
    schema,
    drv,
    blob_store=Some(blob_store),
    registry=@computations.builtin_computation_registry(schema),
  )
  let spy = IeeSpy::new()
  ctrl.register_hook(spy)
  ctrl.register_pii_erasure_hook(spy)
  ctrl.setup()
  iee_seed_events(ctrl)
  iee_seed_fact_twins(ctrl)
  let is_erase = mode is @core.AutoEraseMode::Erase

  // Before: the twins are in the same state.
  let event_row_u1 = iee_seed_row(ctrl, "AuditEvent", "u1")
  let fact_row_u1 = iee_seed_row(ctrl, "AuditFact", "u1")
  let event_blob_u1 = iee_blob_uri(event_row_u1)
  let fact_blob_u1 = iee_blob_uri(fact_row_u1)
  let event_blob_u2 = iee_blob_uri(iee_seed_row(ctrl, "AuditEvent", "u2"))
  let fact_blob_u2 = iee_blob_uri(iee_seed_row(ctrl, "AuditFact", "u2"))
  assert_eq(blob_store.len(), 4)
  assert_eq(iee_rows(ctrl.find_records("AuditEvent")), ["Ping|u1", "Ping|u2"])
  assert_eq(iee_rows(ctrl.find_records("AuditFact")), ["Ping|u1", "Ping|u2"])
  for uid in ["u1", "u2"] {
    assert_eq(iee_count(ctrl, uid, "event_count"), 1)
    assert_eq(iee_count(ctrl, uid, "fact_count"), 1)
  }

  spy.reset()
  let mut in_flight_id = ""
  let mut report : @runtime.SubjectErasureReport? = None
  if tail {
    let res = ctrl.dispatch(
      "Forget",
      iee_ping_ctx("u1", "an in-flight note long enough to be offloaded"),
    )
    assert_true(res.event_id.length() > 0)
    in_flight_id = res.event_id
  } else {
    report = Some(ctrl.erase_subject("User", "u1", iee_pii_mode(mode)))
  }

  // Blob store: the subject's offloaded `@pii` bytes are reclaimed for the
  // event row exactly as for its fact twin; the other subject's stay.
  assert_eq(blob_store.contains(fact_blob_u1), false)
  assert_eq(
    blob_store.contains(event_blob_u1),
    blob_store.contains(fact_blob_u1),
  )
  assert_eq(blob_store.contains(fact_blob_u2), true)
  assert_eq(
    blob_store.contains(event_blob_u2),
    blob_store.contains(fact_blob_u2),
  )
  assert_eq(
    spy.hook_blob_uris.contains(event_blob_u1),
    spy.hook_blob_uris.contains(fact_blob_u1),
  )
  assert_eq(spy.hook_blob_uris.contains(fact_blob_u1), true)
  assert_eq(spy.hook_blob_uris.contains(event_blob_u2), false)

  // Derived counts: the deletion of the event row is propagated like the
  // mutation of its fact twin. The in-flight event row still counts.
  let in_flight_rows : Int64 = if tail { 1 } else { 0 }
  assert_eq(iee_count(ctrl, "u1", "fact_count"), 0)
  assert_eq(
    iee_count(ctrl, "u1", "event_count"),
    iee_count(ctrl, "u1", "fact_count") + in_flight_rows,
  )
  assert_eq(
    iee_count(ctrl, "u2", "event_count"),
    iee_count(ctrl, "u2", "fact_count"),
  )

  // Pre-erasure hook snapshots: one per row, with the same affected columns.
  assert_eq(iee_snapshots_of(spy, "AuditFact"), [
    fact_row_u1.id().unwrap_or("") + ":payload_json+user_id",
  ])
  assert_eq(iee_snapshots_of(spy, "AuditEvent"), [
    event_row_u1.id().unwrap_or("") + ":payload_json+user_id",
  ])

  // Rows: the event row is deleted in both modes; the fact twin is deleted by
  // `Erase` and overwritten by `Pseudonymize`. The in-flight event row is kept.
  let fact_rows = iee_rows(ctrl.find_records("AuditFact"))
  let event_rows = iee_rows(ctrl.find_records("AuditEvent"))
  if is_erase {
    assert_eq(fact_rows, ["Ping|u2"])
  } else {
    assert_eq(fact_rows, ["Ping|ANON", "Ping|u2"])
  }
  if tail {
    assert_eq(event_rows, ["Forget|u1", "Ping|u2"])
  } else {
    assert_eq(event_rows, ["Ping|u2"])
  }

  // Committed mutation events and the `before_commit` batch: one event per
  // row, `Delete` for the event row, in the same single `before_commit` call
  // as the event of the fact twin.
  let fact_kind = if is_erase { "Delete" } else { "Update" }
  let in_flight_kinds : Array[String] = if tail { ["Create"] } else { [] }
  assert_eq(iee_kinds_of(spy.committed, "AuditFact"), [fact_kind])
  assert_eq(
    iee_kinds_of(spy.committed, "AuditEvent"),
    [..in_flight_kinds, "Delete"],
  )
  assert_eq(iee_before_commit_kinds(spy, "AuditFact"), [[fact_kind]])
  assert_eq(iee_before_commit_kinds(spy, "AuditEvent"), [
    [..in_flight_kinds, "Delete"],
  ])

  if tail {
    // The in-flight event row and its blob are untouched.
    let in_flight = iee_find_row(ctrl, "AuditEvent", in_flight_id)
    assert_eq(iee_str(in_flight.get("user_id")), "u1")
    assert_eq(blob_store.contains(iee_blob_uri(in_flight)), true)
    assert_eq(blob_store.len(), 3)
  } else {
    assert_eq(blob_store.len(), 2)
  }

  // Report: the same `records` entry for both; each row counted once.
  match report {
    Some(rep) => {
      assert_eq(
        iee_record_entry(rep, "AuditFact"),
        "rows=1 columns=payload_json+user_id",
      )
      assert_eq(
        iee_record_entry(rep, "AuditEvent"),
        iee_record_entry(rep, "AuditFact"),
      )
      assert_eq(rep.interaction_events_erased, 1)
      assert_eq(rep.fact_rows_erased, if is_erase { 1 } else { 0 })
      assert_eq(rep.fact_rows_pseudonymized, if is_erase { 0 } else { 1 })
    }
    None => ()
  }
}

///|
async fn iee_on_sqlite(f : async (&@driver.DatabaseDriver) -> Unit) -> Unit {
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  f(drv)
  drv.close()
}

///|
async fn iee_on_pg(f : async (&@driver.DatabaseDriver) -> Unit) -> Unit {
  let _ : Unit = @driver.with_isolated_pg_db(
    "event_row_erasure_effects",
    max_connections=4,
    async fn(pg) {
      let drv : &@driver.DatabaseDriver = pg
      f(drv)
    },
  )
}

///|
async test "interaction event row erasure effects sqlite: standalone Erase matches the fact twin" {
  iee_on_sqlite(async fn(drv) {
    iee_twin_run(drv, @core.AutoEraseMode::Erase, false)
  })
}

///|
async test "interaction event row erasure effects pg: standalone Erase matches the fact twin" {
  iee_on_pg(async fn(drv) {
    iee_twin_run(drv, @core.AutoEraseMode::Erase, false)
  })
}

///|
async test "interaction event row erasure effects sqlite: standalone Pseudonymize matches the fact twin except for deleting the row" {
  iee_on_sqlite(async fn(drv) {
    iee_twin_run(drv, @core.AutoEraseMode::Pseudonymize("ANON"), false)
  })
}

///|
async test "interaction event row erasure effects pg: standalone Pseudonymize matches the fact twin except for deleting the row" {
  iee_on_pg(async fn(drv) {
    iee_twin_run(drv, @core.AutoEraseMode::Pseudonymize("ANON"), false)
  })
}

///|
async test "interaction event row erasure effects sqlite: tail Erase matches the fact twin and keeps the in-flight row" {
  iee_on_sqlite(async fn(drv) {
    iee_twin_run(drv, @core.AutoEraseMode::Erase, true)
  })
}

///|
async test "interaction event row erasure effects pg: tail Erase matches the fact twin and keeps the in-flight row" {
  iee_on_pg(async fn(drv) {
    iee_twin_run(drv, @core.AutoEraseMode::Erase, true)
  })
}

///|
async test "interaction event row erasure effects sqlite: tail Pseudonymize matches the fact twin and keeps the in-flight row" {
  iee_on_sqlite(async fn(drv) {
    iee_twin_run(drv, @core.AutoEraseMode::Pseudonymize("ANON"), true)
  })
}

///|
async test "interaction event row erasure effects pg: tail Pseudonymize matches the fact twin and keeps the in-flight row" {
  iee_on_pg(async fn(drv) {
    iee_twin_run(drv, @core.AutoEraseMode::Pseudonymize("ANON"), true)
  })
}

///|
/// Dedicated event entity whose event rows match no `@pii` column of the
/// subject. With `owner_pii` the entity still declares `@pii` on `owner_id`,
/// which the event rows leave empty.
fn iee_unmatched_schema(
  owner_pii : Bool,
  tail_mode : @core.AutoEraseMode,
) -> @core.Schema raise @core.SchemaError {
  let user = @core.Entity::new("User", properties=[
    @core.Property::string("name"),
    @core.Property::int("event_count", nullable=true),
  ])
  let properties = [
    @core.Property::string("interaction_name"),
    @core.Property::string("user_id", nullable=true),
    @core.Property::new(
      "payload_json",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      storage_mode=@core.StorageMode::ExternalBlobRef(max_inline_bytes=16),
    ),
    @core.Property::int("created_at"),
  ]
  if owner_pii {
    properties.push(
      @core.Property::string(
        "owner_id",
        nullable=true,
        sensitivity=iee_pii("owner_id"),
      ),
    )
  }
  let audit_event = @core.Entity::new("AuditEvent", properties~)
  @core.Schema::compile([
    @core.SchemaModule::new(
      "iee_unmatched",
      entities=[user, audit_event],
      interactions=iee_interactions("AuditEvent", tail_mode),
      computation_bindings=[iee_count_binding("event_count", "AuditEvent")],
    ),
  ])
}

///|
/// Event rows without matched `@pii` columns: the deletion is propagated, and
/// there is no snapshot, no blob reclamation and no `records` count for them.
/// With `owner_pii` the entity also holds a row that belongs to the subject
/// only through `owner_id`: that row keeps the fact treatment.
async fn iee_unmatched_run(
  drv : &@driver.DatabaseDriver,
  owner_pii : Bool,
  mode : @core.AutoEraseMode,
  tail : Bool,
) -> Unit {
  let blob_store = @storage.InMemoryBlobStore::new()
  let schema = iee_unmatched_schema(owner_pii, mode)
  let ctrl = @runtime.Controller::new(
    schema,
    drv,
    blob_store=Some(blob_store),
    registry=@computations.builtin_computation_registry(schema),
  )
  let spy = IeeSpy::new()
  ctrl.register_hook(spy)
  ctrl.register_pii_erasure_hook(spy)
  ctrl.setup()
  iee_seed_events(ctrl)
  let is_erase = mode is @core.AutoEraseMode::Erase
  let mut owned_row_id = ""
  if owner_pii {
    let owned = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "AuditEvent",
        Map([
          ("interaction_name", iee_text("Import")),
          ("user_id", iee_text("importer")),
          ("owner_id", iee_text("u1")),
          (
            "payload_json",
            iee_text("an imported payload long enough to be offloaded"),
          ),
          ("created_at", @driver.SqlValue::Int(1)),
        ]),
      )
    owned_row_id = owned.id().unwrap_or("")
  }
  let event_row_u1 = iee_seed_row(ctrl, "AuditEvent", "u1")
  let event_blob_u1 = iee_blob_uri(event_row_u1)
  assert_eq(iee_count(ctrl, "u1", "event_count"), 1)
  assert_eq(iee_count(ctrl, "u2", "event_count"), 1)

  spy.reset()
  let mut report : @runtime.SubjectErasureReport? = None
  if tail {
    let res = ctrl.dispatch(
      "Forget",
      iee_ping_ctx("u1", "an in-flight note long enough to be offloaded"),
    )
    assert_true(res.event_id.length() > 0)
  } else {
    report = Some(ctrl.erase_subject("User", "u1", iee_pii_mode(mode)))
  }

  // Derived count: the deletion of the event row is propagated. Only the
  // in-flight event row of a tail erasure still counts for the subject.
  assert_eq(iee_count(ctrl, "u1", "event_count"), if tail { 1 } else { 0 })
  assert_eq(iee_count(ctrl, "u2", "event_count"), 1)

  // Rows.
  let expected_rows : Array[String] = []
  if tail {
    expected_rows.push("Forget|u1")
  }
  if owner_pii && !is_erase {
    expected_rows.push("Import|importer")
  }
  expected_rows.push("Ping|u2")
  assert_eq(iee_rows(ctrl.find_records("AuditEvent")), expected_rows)

  // Mutation events: one `Delete` for the event row, handed to the single
  // `before_commit` call and committed. The row owned through `owner_id` is
  // deleted by `Erase` and overwritten by `Pseudonymize`.
  let expected_kinds : Array[String] = []
  if tail {
    expected_kinds.push("Create")
  }
  expected_kinds.push("Delete")
  if owner_pii {
    expected_kinds.push(if is_erase { "Delete" } else { "Update" })
  }
  let committed_kinds = iee_kinds_of(spy.committed, "AuditEvent")
  committed_kinds.sort_by(fn(a, b) { a.lexical_compare(b) })
  assert_eq(committed_kinds, expected_kinds)
  let before_commit_kinds = iee_before_commit_kinds(spy, "AuditEvent")
  assert_eq(before_commit_kinds.length(), 1)
  before_commit_kinds[0].sort_by(fn(a, b) { a.lexical_compare(b) })
  assert_eq(before_commit_kinds[0], expected_kinds)

  // No snapshot and no blob reclamation for the event row: none of its columns
  // is a matched `@pii` column.
  let expected_snapshots : Array[String] = if owner_pii {
    [owned_row_id + ":owner_id"]
  } else {
    []
  }
  assert_eq(iee_snapshots_of(spy, "AuditEvent"), expected_snapshots)
  assert_eq(spy.hook_blob_uris.contains(event_blob_u1), false)
  assert_eq(spy.hook_blob_uris, [])

  // Report: the event row is counted in `interaction_events_erased` only.
  match report {
    Some(rep) => {
      assert_eq(rep.interaction_events_erased, 1)
      if owner_pii {
        assert_eq(
          iee_record_entry(rep, "AuditEvent"),
          "rows=1 columns=owner_id",
        )
        assert_eq(rep.fact_rows_erased, if is_erase { 1 } else { 0 })
        assert_eq(rep.fact_rows_pseudonymized, if is_erase { 0 } else { 1 })
      } else {
        assert_eq(iee_record_entry(rep, "AuditEvent"), "<no entry>")
        assert_eq(rep.fact_rows_erased, 0)
        assert_eq(rep.fact_rows_pseudonymized, 0)
      }
    }
    None => ()
  }
}

///|
async fn iee_unmatched_grid(
  on_db : async (async (&@driver.DatabaseDriver) -> Unit) -> Unit,
  tail : Bool,
) -> Unit {
  for owner_pii in [false, true] {
    for
      mode in [
        @core.AutoEraseMode::Erase,
        @core.AutoEraseMode::Pseudonymize("ANON"),
      ] {
      on_db(async fn(drv) { iee_unmatched_run(drv, owner_pii, mode, tail) })
    }
  }
}

///|
async test "interaction event row erasure effects sqlite: standalone erasure propagates the deletion of event rows without matched @pii columns" {
  iee_unmatched_grid(iee_on_sqlite, false)
}

///|
async test "interaction event row erasure effects pg: standalone erasure propagates the deletion of event rows without matched @pii columns" {
  iee_unmatched_grid(iee_on_pg, false)
}

///|
async test "interaction event row erasure effects sqlite: tail erasure propagates the deletion of event rows without matched @pii columns" {
  iee_unmatched_grid(iee_on_sqlite, true)
}

///|
async test "interaction event row erasure effects pg: tail erasure propagates the deletion of event rows without matched @pii columns" {
  iee_unmatched_grid(iee_on_pg, true)
}

///|
/// The schema declares the default `_InteractionEvent_` entity itself, with
/// `@pii` on `user_id` and on an offloaded `payload_json`.
fn iee_declared_default_schema(
  tail_mode : @core.AutoEraseMode,
) -> @core.Schema raise @core.SchemaError {
  let user = @core.Entity::new("User", properties=[
    @core.Property::string("name"),
  ])
  let event = @core.Entity::new(
    @core.interaction_event_entity_name,
    properties=iee_pii_row_properties(),
  )
  @core.Schema::compile([
    @core.SchemaModule::new(
      "iee_declared_default",
      entities=[user, event],
      interactions=iee_interactions(
        @core.interaction_event_entity_name, tail_mode,
      ),
    ),
  ])
}

///|
/// The `@pii` declarations on a schema-declared default event entity are
/// honoured for the subject's event rows: blob reclamation, pre-erasure
/// snapshot and the `records` entry.
async fn iee_declared_default_run(
  drv : &@driver.DatabaseDriver,
  mode : @core.AutoEraseMode,
  tail : Bool,
) -> Unit {
  let blob_store = @storage.InMemoryBlobStore::new()
  let ctrl = @runtime.Controller::new(
    iee_declared_default_schema(mode),
    drv,
    blob_store=Some(blob_store),
  )
  let spy = IeeSpy::new()
  ctrl.register_hook(spy)
  ctrl.register_pii_erasure_hook(spy)
  ctrl.setup()
  iee_seed_events(ctrl)
  let event_entity = @core.interaction_event_entity_name
  let event_row_u1 = iee_seed_row(ctrl, event_entity, "u1")
  let event_blob_u1 = iee_blob_uri(event_row_u1)
  let event_blob_u2 = iee_blob_uri(iee_seed_row(ctrl, event_entity, "u2"))
  assert_eq(blob_store.len(), 2)

  spy.reset()
  let mut in_flight_id = ""
  let mut report : @runtime.SubjectErasureReport? = None
  if tail {
    let res = ctrl.dispatch(
      "Forget",
      iee_ping_ctx("u1", "an in-flight note long enough to be offloaded"),
    )
    assert_true(res.event_id.length() > 0)
    in_flight_id = res.event_id
  } else {
    report = Some(ctrl.erase_subject("User", "u1", iee_pii_mode(mode)))
  }

  assert_eq(blob_store.contains(event_blob_u1), false)
  assert_eq(blob_store.contains(event_blob_u2), true)
  assert_eq(spy.hook_blob_uris, [event_blob_u1])
  assert_eq(iee_snapshots_of(spy, event_entity), [
    event_row_u1.id().unwrap_or("") + ":payload_json+user_id",
  ])
  if tail {
    // The in-flight event row and its blob are untouched.
    assert_eq(iee_rows(ctrl.find_records(event_entity)), [
      "Forget|u1", "Ping|u2",
    ])
    let in_flight = iee_find_row(ctrl, event_entity, in_flight_id)
    assert_eq(blob_store.contains(iee_blob_uri(in_flight)), true)
    assert_eq(blob_store.len(), 2)
  } else {
    assert_eq(iee_rows(ctrl.find_records(event_entity)), ["Ping|u2"])
    assert_eq(blob_store.len(), 1)
  }
  match report {
    Some(rep) => {
      assert_eq(
        iee_record_entry(rep, event_entity),
        "rows=1 columns=payload_json+user_id",
      )
      assert_eq(rep.interaction_events_erased, 1)
      assert_eq(rep.fact_rows_erased, 0)
      assert_eq(rep.fact_rows_pseudonymized, 0)
    }
    None => ()
  }
}

///|
async fn iee_declared_default_grid(
  on_db : async (async (&@driver.DatabaseDriver) -> Unit) -> Unit,
  tail : Bool,
) -> Unit {
  for
    mode in [
      @core.AutoEraseMode::Erase,
      @core.AutoEraseMode::Pseudonymize("ANON"),
    ] {
    on_db(async fn(drv) { iee_declared_default_run(drv, mode, tail) })
  }
}

///|
async test "interaction event row erasure effects sqlite: standalone erasure honours @pii declared on a schema-declared default event entity" {
  iee_declared_default_grid(iee_on_sqlite, false)
}

///|
async test "interaction event row erasure effects pg: standalone erasure honours @pii declared on a schema-declared default event entity" {
  iee_declared_default_grid(iee_on_pg, false)
}

///|
async test "interaction event row erasure effects sqlite: tail erasure honours @pii declared on a schema-declared default event entity" {
  iee_declared_default_grid(iee_on_sqlite, true)
}

///|
async test "interaction event row erasure effects pg: tail erasure honours @pii declared on a schema-declared default event entity" {
  iee_declared_default_grid(iee_on_pg, true)
}

///|
/// The schema-declared default event entity with `@pii` columns, plus a
/// data-based keyed count over it.
fn iee_declared_default_counted_schema(
  tail_mode : @core.AutoEraseMode,
) -> @core.Schema raise @core.SchemaError {
  let user = @core.Entity::new("User", properties=[
    @core.Property::string("name"),
    @core.Property::int("event_count", nullable=true),
  ])
  let event = @core.Entity::new(
    @core.interaction_event_entity_name,
    properties=iee_pii_row_properties(),
  )
  @core.Schema::compile([
    @core.SchemaModule::new(
      "iee_declared_default_counted",
      entities=[user, event],
      interactions=iee_interactions(
        @core.interaction_event_entity_name, tail_mode,
      ),
      computation_bindings=[
        iee_count_binding("event_count", @core.interaction_event_entity_name),
      ],
    ),
  ])
}

///|
/// An event row of a schema-declared default event entity that matches `@pii`
/// columns declared on it is erased like a fact row: its `Delete` is
/// propagated to derivations, handed to `before_commit` and committed.
async fn iee_declared_default_propagation_run(
  drv : &@driver.DatabaseDriver,
  mode : @core.AutoEraseMode,
  tail : Bool,
) -> Unit {
  let blob_store = @storage.InMemoryBlobStore::new()
  let schema = iee_declared_default_counted_schema(mode)
  let ctrl = @runtime.Controller::new(
    schema,
    drv,
    blob_store=Some(blob_store),
    registry=@computations.builtin_computation_registry(schema),
  )
  let spy = IeeSpy::new()
  ctrl.register_hook(spy)
  ctrl.register_pii_erasure_hook(spy)
  ctrl.setup()
  iee_seed_events(ctrl)
  let event_entity = @core.interaction_event_entity_name
  assert_eq(iee_count(ctrl, "u1", "event_count"), 1)
  assert_eq(iee_count(ctrl, "u2", "event_count"), 1)

  spy.reset()
  if tail {
    let res = ctrl.dispatch(
      "Forget",
      iee_ping_ctx("u1", "an in-flight note long enough to be offloaded"),
    )
    assert_true(res.event_id.length() > 0)
  } else {
    let _ = ctrl.erase_subject("User", "u1", iee_pii_mode(mode))
  }

  // Derived count: the deletion of the event row is propagated. Only the
  // in-flight event row of a tail erasure still counts for the subject.
  assert_eq(iee_count(ctrl, "u1", "event_count"), if tail { 1 } else { 0 })
  assert_eq(iee_count(ctrl, "u2", "event_count"), 1)

  // Mutation events: one `Delete` for the event row, handed to the single
  // `before_commit` call and committed.
  let expected_kinds : Array[String] = if tail {
    ["Create", "Delete"]
  } else {
    ["Delete"]
  }
  assert_eq(iee_kinds_of(spy.committed, event_entity), expected_kinds)
  assert_eq(iee_before_commit_kinds(spy, event_entity), [expected_kinds])
}

///|
async fn iee_declared_default_propagation_grid(
  on_db : async (async (&@driver.DatabaseDriver) -> Unit) -> Unit,
  tail : Bool,
) -> Unit {
  for
    mode in [
      @core.AutoEraseMode::Erase,
      @core.AutoEraseMode::Pseudonymize("ANON"),
    ] {
    on_db(async fn(drv) {
      iee_declared_default_propagation_run(drv, mode, tail)
    })
  }
}

///|
async test "interaction event row erasure effects sqlite: standalone erasure propagates the deletion of matched @pii event rows on a schema-declared default event entity" {
  iee_declared_default_propagation_grid(iee_on_sqlite, false)
}

///|
async test "interaction event row erasure effects pg: standalone erasure propagates the deletion of matched @pii event rows on a schema-declared default event entity" {
  iee_declared_default_propagation_grid(iee_on_pg, false)
}

///|
async test "interaction event row erasure effects sqlite: tail erasure propagates the deletion of matched @pii event rows on a schema-declared default event entity" {
  iee_declared_default_propagation_grid(iee_on_sqlite, true)
}

///|
async test "interaction event row erasure effects pg: tail erasure propagates the deletion of matched @pii event rows on a schema-declared default event entity" {
  iee_declared_default_propagation_grid(iee_on_pg, true)
}
