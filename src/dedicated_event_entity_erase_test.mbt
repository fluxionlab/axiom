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
  let ctrl = @runtime.Controller::new(schema, drv)
  ctrl.setup()
  for uid in ["u1", "u2"] {
    let _ = ctrl.create_fact(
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
  let ctrl = @runtime.Controller::new(schema, drv)
  ctrl.setup()
  let ictx = fn(uid : String) {
    @runtime.InteractionContext::new(
      user_id=Some(uid),
      payload=Map([("note", dee_text("from " + uid))]),
    )
  }
  for uid in ["u1", "u2"] {
    let _ = ctrl.create_fact(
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
/// A dedicated event entity that itself declares `@pii` on `user_id` is erased
/// by the fact path first; the event-row pass must neither fail nor leave a row
/// carrying the subject id.
async fn dee_pii_event_entity_run(
  drv : &@driver.DatabaseDriver,
  mode : @runtime.PiiErasureMode,
) -> Unit {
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
  let schema = @core.Schema::compile([
    @core.SchemaModule::new("dee_pii_mod", entities=[user, audit], interactions=[
      @core.Interaction::public(
        name="Ping",
        action=@core.Action::new("ping", kind=@core.ActionKind::Create),
        event_entity_name="AuditEvent",
      ),
    ]),
  ])
  let ctrl = @runtime.Controller::new(schema, drv)
  ctrl.setup()
  for uid in ["u1", "u2"] {
    let _ = ctrl.create_fact(
      "User",
      Map([("id", dee_text(uid)), ("name", dee_text(uid))]),
    )
    let _ = ctrl.dispatch(
      "Ping",
      @runtime.InteractionContext::new(user_id=Some(uid)),
    )
  }
  let _ = ctrl.erase_subject("User", "u1", mode)
  let left = dee_users(ctrl.find_records("AuditEvent"))
  assert_true(!left.contains("u1"))
  assert_true(left.contains("u2"))
}

///|
async test "dedicated event entity erase sqlite: an event entity with its own @pii column is erased once without error" {
  for
    mode in [
      @runtime.PiiErasureMode::Erase,
      @runtime.PiiErasureMode::Pseudonymize("ANON-U1"),
    ] {
    let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    dee_pii_event_entity_run(drv, mode)
    drv.close()
  }
}

///|
async test "dedicated event entity erase pg: an event entity with its own @pii column is erased once without error" {
  for
    mode in [
      @runtime.PiiErasureMode::Erase,
      @runtime.PiiErasureMode::Pseudonymize("ANON-U1"),
    ] {
    let _ : Unit = @driver.with_isolated_pg_db(
      "dedicated_event_pii_erase",
      max_connections=4,
      async fn(pg) {
        let drv : &@driver.DatabaseDriver = pg
        dee_pii_event_entity_run(drv, mode)
      },
    )
  }
}
