// `erase_subject` on interaction event rows stored in a dedicated event entity
// (`Interaction.event_entity_name`). Rows of the default `_InteractionEvent_`
// entity that belong to the subject are erased; rows of a dedicated event entity
// carry the same interaction event columns and must be treated the same way.

///|
fn dee_text(s : String) -> @driver.SqlValue {
  @driver.SqlValue::Text(s)
}

///|
fn dee_schema() -> @core.Schema raise @core.SchemaError {
  let user = @core.Entity::new("User", properties=[
    @core.Property::string("name"),
  ])
  // Dedicated event entity carrying the interaction event columns.
  let audit = @core.Entity::new("AuditEvent", properties=[
    @core.Property::string("interaction_name"),
    @core.Property::string("user_id", nullable=true),
    @core.Property::string("payload_json"),
    @core.Property::int("created_at"),
  ])
  let payload = @core.Payload::new([
    @core.PayloadItem::new(
      "note",
      @core.PayloadItemType::Scalar(@core.ScalarType::String),
      required=true,
    ),
  ])
  @core.Schema::compile([
    @core.SchemaModule::new("dee_mod", entities=[user, audit], interactions=[
      @core.Interaction::public(
        name="Ping",
        action=@core.Action::new("ping", kind=@core.ActionKind::Create),
        payload=Some(payload),
        event_entity_name="AuditEvent",
      ),
      // Erases its own user in the dispatch transaction; its own event row
      // lives in the dedicated event entity and must survive that erasure.
      @core.Interaction::public(
        name="Forget",
        action=@core.Action::new("forget", kind=@core.ActionKind::Create),
        payload=Some(payload),
        event_entity_name="AuditEvent",
        auto_erase_subject=Some(
          @core.AutoEraseSubjectSpec::new(
            subject_kind="User",
            subject_id_path="user_id",
            mode=@core.AutoEraseMode::Erase,
          ),
        ),
      ),
      @core.Interaction::public(
        name="PingDefault",
        action=@core.Action::new("pingDefault", kind=@core.ActionKind::Create),
        payload=Some(payload),
      ),
    ]),
  ])
}

///|
fn dee_users(rows : Array[@storage.Record]) -> Array[String] {
  let out : Array[String] = []
  for r in rows {
    match r.get("user_id") {
      Some(@driver.SqlValue::Text(s)) => out.push(s)
      _ => out.push("<none>")
    }
  }
  out.sort_by(fn(a, b) { a.lexical_compare(b) })
  out
}

///|
async fn dee_run(
  drv : &@driver.DatabaseDriver,
  mode : @runtime.PiiErasureMode,
) -> Unit {
  let schema = dee_schema()
  let ctrl = @computations.new_controller(schema, drv)
  ctrl.setup()
  for uid in ["u1", "u2"] {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "User",
        Map([("id", dee_text(uid)), ("name", dee_text(uid))]),
      )
    let ictx = @runtime.InteractionContext::new(
      user_id=Some(uid),
      payload=Map([("note", dee_text("from " + uid))]),
    )
    let _ = ctrl.dispatch("Ping", ictx)
    let _ = ctrl.dispatch("PingDefault", ictx)
  }
  assert_eq(dee_users(ctrl.find_records(@core.interaction_event_entity_name)), [
    "u1", "u2",
  ])
  assert_eq(dee_users(ctrl.find_records("AuditEvent")), ["u1", "u2"])
  let report = ctrl.erase_subject("User", "u1", mode)
  // Control: the subject's default event row is erased, the other one stays.
  assert_eq(dee_users(ctrl.find_records(@core.interaction_event_entity_name)), [
    "u2",
  ])
  // The dedicated event entity is treated the same way.
  assert_eq(dee_users(ctrl.find_records("AuditEvent")), ["u2"])
  assert_eq(report.interaction_events_erased, 2)
}

///|
async test "dedicated event entity erase sqlite: subject rows are erased like _InteractionEvent_ rows" {
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  dee_run(drv, @runtime.PiiErasureMode::Erase)
  drv.close()
  let drv2 : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  dee_run(drv2, @runtime.PiiErasureMode::Pseudonymize("ANON-U1"))
  drv2.close()
}

///|
async test "dedicated event entity erase pg: subject rows are erased like _InteractionEvent_ rows" {
  for
    mode in [
      @runtime.PiiErasureMode::Erase,
      @runtime.PiiErasureMode::Pseudonymize("ANON-U1"),
    ] {
    let _ : Unit = @driver.with_isolated_pg_db(
      "dedicated_event_erase",
      max_connections=4,
      async fn(pg) {
        let drv : &@driver.DatabaseDriver = pg
        dee_run(drv, mode)
      },
    )
  }
}

///|
fn dee_user_rows(
  rows : Array[@storage.Record],
  uid : String,
) -> Array[(String, String)] {
  let out : Array[(String, String)] = []
  for r in rows {
    match r.get("user_id") {
      Some(@driver.SqlValue::Text(s)) if s == uid =>
        out.push((r.id().unwrap_or(""), dee_str(r.get("interaction_name"))))
      _ => ()
    }
  }
  out
}

///|
fn dee_str(v : @driver.SqlValue?) -> String {
  match v {
    Some(@driver.SqlValue::Text(s)) => s
    _ => "<none>"
  }
}

///|
/// Same-transaction tail erasure (`auto_erase_subject`): the subject's earlier
/// event rows are erased from both event entities, while the in-flight
/// interaction's own row in its dedicated event entity is kept.
async fn dee_tail_run(drv : &@driver.DatabaseDriver) -> Unit {
  let schema = dee_schema()
  let ctrl = @computations.new_controller(schema, drv)
  ctrl.setup()
  let ictx = fn(uid : String) {
    @runtime.InteractionContext::new(
      user_id=Some(uid),
      payload=Map([("note", dee_text("from " + uid))]),
    )
  }
  for uid in ["u1", "u2"] {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "User",
        Map([("id", dee_text(uid)), ("name", dee_text(uid))]),
      )
    let _ = ctrl.dispatch("Ping", ictx(uid))
    let _ = ctrl.dispatch("PingDefault", ictx(uid))
  }
  let res = ctrl.dispatch("Forget", ictx("u1"))
  assert_true(res.event_id.length() > 0)
  // Control: the subject's default event row is erased.
  assert_eq(
    dee_user_rows(ctrl.find_records(@core.interaction_event_entity_name), "u1"),
    [],
  )
  // Dedicated event entity: only the in-flight `Forget` row is left.
  assert_eq(dee_user_rows(ctrl.find_records("AuditEvent"), "u1"), [
    (res.event_id, "Forget"),
  ])
  // The other subject is untouched.
  assert_eq(dee_users(ctrl.find_records("AuditEvent")), ["u1", "u2"])
}

///|
async test "dedicated event entity erase sqlite: tail erasure keeps the in-flight event row" {
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  dee_tail_run(drv)
  drv.close()
}

///|
async test "dedicated event entity erase pg: tail erasure keeps the in-flight event row" {
  let _ : Unit = @driver.with_isolated_pg_db(
    "dedicated_event_tail_erase",
    max_connections=4,
    async fn(pg) {
      let drv : &@driver.DatabaseDriver = pg
      dee_tail_run(drv)
    },
  )
}

///|
/// Dedicated event entity that itself declares `@pii` on `user_id`. Its rows
/// are interaction event rows and must be handled exactly like
/// `_InteractionEvent_` rows: deleted in both modes (not pseudonymized and
/// kept), counted in `interaction_events_erased`, and the in-flight row of a
/// same-transaction tail erasure kept untouched.
fn dee_pii_schema(
  tail_mode : @core.AutoEraseMode,
) -> @core.Schema raise @core.SchemaError {
  let user = @core.Entity::new("User", properties=[
    @core.Property::string("name"),
  ])
  let audit = @core.Entity::new("AuditEvent", properties=[
    @core.Property::string("interaction_name"),
    @core.Property::string(
      "user_id",
      nullable=true,
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="User",
        subject_key_path="user_id",
      ),
    ),
    @core.Property::string("payload_json"),
    @core.Property::int("created_at"),
  ])
  let payload = @core.Payload::new([
    @core.PayloadItem::new(
      "note",
      @core.PayloadItemType::Scalar(@core.ScalarType::String),
      required=true,
    ),
  ])
  @core.Schema::compile([
    @core.SchemaModule::new("dee_pii_mod", entities=[user, audit], interactions=[
      @core.Interaction::public(
        name="Ping",
        action=@core.Action::new("ping", kind=@core.ActionKind::Create),
        payload=Some(payload),
        event_entity_name="AuditEvent",
      ),
      @core.Interaction::public(
        name="PingDefault",
        action=@core.Action::new("pingDefault", kind=@core.ActionKind::Create),
        payload=Some(payload),
      ),
      @core.Interaction::public(
        name="Forget",
        action=@core.Action::new("forget", kind=@core.ActionKind::Create),
        payload=Some(payload),
        event_entity_name="AuditEvent",
        auto_erase_subject=Some(
          @core.AutoEraseSubjectSpec::new(
            subject_kind="User",
            subject_id_path="user_id",
            mode=tail_mode,
          ),
        ),
      ),
    ]),
  ])
}

///|
/// Every row of an event entity as `interaction_name|user_id`, sorted. A
/// pseudonymized row that was kept shows up here with its pseudonym.
fn dee_event_rows(rows : Array[@storage.Record]) -> Array[String] {
  let out : Array[String] = []
  for r in rows {
    out.push(
      dee_str(r.get("interaction_name")) + "|" + dee_str(r.get("user_id")),
    )
  }
  out.sort_by(fn(a, b) { a.lexical_compare(b) })
  out
}

///|
/// The payload never mentions the subject id, so only `user_id` ties a row to
/// the subject.
async fn dee_pii_seed(ctrl : @runtime.Controller) -> Unit {
  for uid in ["u1", "u2"] {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "User",
        Map([("id", dee_text(uid)), ("name", dee_text(uid))]),
      )
    let ictx = @runtime.InteractionContext::new(
      user_id=Some(uid),
      payload=Map([("note", dee_text("hello"))]),
    )
    let _ = ctrl.dispatch("Ping", ictx)
    let _ = ctrl.dispatch("PingDefault", ictx)
  }
}

///|
async fn dee_pii_standalone_run(
  drv : &@driver.DatabaseDriver,
  mode : @runtime.PiiErasureMode,
) -> Unit {
  let ctrl = @computations.new_controller(
    dee_pii_schema(@core.AutoEraseMode::Erase),
    drv,
  )
  ctrl.setup()
  dee_pii_seed(ctrl)
  let report = ctrl.erase_subject("User", "u1", mode)
  // Control: the subject's default event row is deleted.
  assert_eq(
    dee_event_rows(ctrl.find_records(@core.interaction_event_entity_name)),
    ["PingDefault|u2"],
  )
  // The dedicated event entity: deleted as well, not pseudonymized and kept.
  assert_eq(dee_event_rows(ctrl.find_records("AuditEvent")), ["Ping|u2"])
  assert_eq(report.interaction_events_erased, 2)
}

///|
async fn dee_pii_tail_run(
  drv : &@driver.DatabaseDriver,
  tail_mode : @core.AutoEraseMode,
) -> Unit {
  let ctrl = @computations.new_controller(dee_pii_schema(tail_mode), drv)
  ctrl.setup()
  dee_pii_seed(ctrl)
  let res = ctrl.dispatch(
    "Forget",
    @runtime.InteractionContext::new(
      user_id=Some("u1"),
      payload=Map([("note", dee_text("hello"))]),
    ),
  )
  assert_true(res.event_id.length() > 0)
  // Control: the subject's earlier default event row is deleted.
  assert_eq(
    dee_event_rows(ctrl.find_records(@core.interaction_event_entity_name)),
    ["PingDefault|u2"],
  )
  // The subject's earlier dedicated event row is deleted; the in-flight
  // `Forget` row is kept untouched, like the in-flight `_InteractionEvent_` row.
  assert_eq(dee_event_rows(ctrl.find_records("AuditEvent")), [
    "Forget|u1", "Ping|u2",
  ])
  assert_true(
    ctrl.find_one(
      "AuditEvent",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(res.event_id)),
    )
    is Some(_),
  )
}

///|
async fn dee_on_sqlite(f : async (&@driver.DatabaseDriver) -> Unit) -> Unit {
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  f(drv)
  drv.close()
}

///|
async fn dee_on_pg(f : async (&@driver.DatabaseDriver) -> Unit) -> Unit {
  let _ : Unit = @driver.with_isolated_pg_db(
    "dedicated_event_pii_erase",
    max_connections=4,
    async fn(pg) {
      let drv : &@driver.DatabaseDriver = pg
      f(drv)
    },
  )
}

///|
async test "dedicated event entity with @pii erase sqlite: standalone Erase deletes the subject rows" {
  dee_on_sqlite(async fn(drv) {
    dee_pii_standalone_run(drv, @runtime.PiiErasureMode::Erase)
  })
}

///|
async test "dedicated event entity with @pii erase pg: standalone Erase deletes the subject rows" {
  dee_on_pg(async fn(drv) {
    dee_pii_standalone_run(drv, @runtime.PiiErasureMode::Erase)
  })
}

///|
async test "dedicated event entity with @pii erase sqlite: standalone Pseudonymize deletes the subject rows instead of keeping pseudonymized ones" {
  dee_on_sqlite(async fn(drv) {
    dee_pii_standalone_run(
      drv,
      @runtime.PiiErasureMode::Pseudonymize("ANON-U1"),
    )
  })
}

///|
async test "dedicated event entity with @pii erase pg: standalone Pseudonymize deletes the subject rows instead of keeping pseudonymized ones" {
  dee_on_pg(async fn(drv) {
    dee_pii_standalone_run(
      drv,
      @runtime.PiiErasureMode::Pseudonymize("ANON-U1"),
    )
  })
}

///|
async test "dedicated event entity with @pii erase sqlite: tail Erase keeps the in-flight event row" {
  dee_on_sqlite(async fn(drv) {
    dee_pii_tail_run(drv, @core.AutoEraseMode::Erase)
  })
}

///|
async test "dedicated event entity with @pii erase pg: tail Erase keeps the in-flight event row" {
  dee_on_pg(async fn(drv) { dee_pii_tail_run(drv, @core.AutoEraseMode::Erase) })
}

///|
async test "dedicated event entity with @pii erase sqlite: tail Pseudonymize keeps the in-flight event row untouched" {
  dee_on_sqlite(async fn(drv) {
    dee_pii_tail_run(drv, @core.AutoEraseMode::Pseudonymize("ANON-U1"))
  })
}

///|
async test "dedicated event entity with @pii erase pg: tail Pseudonymize keeps the in-flight event row untouched" {
  dee_on_pg(async fn(drv) {
    dee_pii_tail_run(drv, @core.AutoEraseMode::Pseudonymize("ANON-U1"))
  })
}
