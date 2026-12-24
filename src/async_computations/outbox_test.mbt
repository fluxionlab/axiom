///|
priv struct SqlSpyTx {
  inner : &@driver.TransactionConn
  select_sqls : Array[String]
}

///|
impl @driver.TransactionConn for SqlSpyTx with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for SqlSpyTx with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @driver.TransactionConn for SqlSpyTx with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for SqlSpyTx with fn query(self, sql, params) {
  if sql.contains("SELECT") {
    self.select_sqls.push(sql)
  }
  self.inner.query(sql, params)
}

///|
impl @driver.TransactionConn for SqlSpyTx with fn execute(self, sql, params) {
  self.inner.execute(sql, params)
}

///|
impl @driver.TransactionConn for SqlSpyTx with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for SqlSpyTx with fn release_savepoint(self, name) {
  self.inner.release_savepoint(name)
}

///|
impl @driver.TransactionConn for SqlSpyTx with fn rollback_to_savepoint(
  self,
  name,
) {
  self.inner.rollback_to_savepoint(name)
}

///|
priv struct SqlSpyDriver {
  inner : &@driver.DatabaseDriver
  select_sqls : Array[String]
}

///|
fn SqlSpyDriver::new(inner : &@driver.DatabaseDriver) -> SqlSpyDriver {
  { inner, select_sqls: [], }
}

///|
impl @driver.DatabaseDriver for SqlSpyDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for SqlSpyDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for SqlSpyDriver with fn query(self, sql, params) {
  if sql.contains("SELECT") {
    self.select_sqls.push(sql)
  }
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for SqlSpyDriver with fn execute(self, sql, params) {
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for SqlSpyDriver with fn begin_transaction(
  self,
  isolation,
) {
  let tx = self.inner.begin_transaction(isolation)
  let spy : SqlSpyTx = { inner: tx, select_sqls: self.select_sqls, }
  spy
}

///|
impl @driver.DatabaseDriver for SqlSpyDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for SqlSpyDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for SqlSpyDriver with fn close(self) {
  self.inner.close()
}

///|
priv struct FailingOnceBeforeCommitHook {
  mut remaining_failures : Int32
}

///|
impl @runtime.RuntimeHook for FailingOnceBeforeCommitHook with fn on_setup(
  _self,
  _storage,
  _driver,
) {
  ()
}

///|
impl @runtime.RuntimeHook for FailingOnceBeforeCommitHook with fn before_commit(
  self,
  _tx,
  _events,
) {
  if self.remaining_failures > 0 {
    self.remaining_failures = self.remaining_failures - 1
    raise @runtime.RuntimeError::Driver(
      @driver.DriverError::RetryableConflict(
        sqlstate=Some("40001"),
        message="simulated transient before_commit serialization conflict",
      ),
    )
  }
}

///|
impl @runtime.RuntimeHook for FailingOnceBeforeCommitHook with fn after_commit(
  _self,
  _op_id,
  _events,
) {
  ()
}

///|
impl @runtime.RuntimeHook for FailingOnceBeforeCommitHook with fn on_async_scheduled(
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
impl @runtime.RuntimeHook for FailingOnceBeforeCommitHook with fn requires_full_old_record(
  _self,
  _record_name,
) {
  false
}

///|
priv struct FailingPiiHook {
  mut should_fail : Bool
}

///|
impl @runtime.PiiErasureHook for FailingPiiHook with fn on_erase_subject(
  self,
  _tx,
  _subject_kind,
  _subject_id,
  _mode,
) {
  if self.should_fail {
    raise @runtime.RuntimeError::ActionFailed(
      interaction="erase_subject",
      message="simulated downstream PII hook failure",
    )
  }
  0
}

///|
fn utf8_len_check(s : String) -> Int32 {
  let mut total : Int32 = 0
  for c in s.to_array() {
    let cp = c.to_int()
    if cp <= 0x7f {
      total = total + 1
    } else if cp <= 0x7ff {
      total = total + 2
    } else if cp <= 0xffff {
      total = total + 3
    } else {
      total = total + 4
    }
  }
  total
}

///|
fn extract_quoted_index_name(ddl : String) -> String? {
  let prefix = "CREATE INDEX IF NOT EXISTS \""
  if !ddl.has_prefix(prefix) {
    return None
  }
  let rest = ddl.unsafe_substring(start=prefix.length(), end=ddl.length())
  let mut end_idx = -1
  for i = 0; i < rest.length(); i = i + 1 {
    if rest.code_unit_at(i) == 34 {
      // '"'
      end_idx = i
      break
    }
  }
  if end_idx <= 0 {
    return None
  }
  Some(rest.unsafe_substring(start=0, end=end_idx))
}

///|
fn json_obj_get_string(j : Json, key : String) -> String? {
  match j {
    Object(map) =>
      match map.get(key) {
        Some(String(s)) => Some(s)
        _ => None
      }
    _ => None
  }
}

///|
fn json_obj_has_key(j : Json, key : String) -> Bool {
  match j {
    Object(map) => map.contains(key)
    _ => false
  }
}

///|
async test "Public table constants and idempotent DDL generators for _Outbox_ and _ScheduledTrigger_ on SQLite and real PostgreSQL" {
  assert_eq(@async_computations.outbox_table_name, "_Outbox_")
  assert_eq(
    @async_computations.scheduled_trigger_table_name, "_ScheduledTrigger_",
  )

  let sqlite_sd = @storage.SchemaDialect::sqlite()
  let pg_sd = @storage.SchemaDialect::postgres()
  let narrow_sd : @storage.SchemaDialect = {
    ..pg_sd,
    max_identifier_length: 28,
  }

  for sd in [sqlite_sd, pg_sd, narrow_sd] {
    let ob_ddls = @async_computations.compile_outbox_ddl(sd)
    let st_ddls = @async_computations.compile_scheduled_trigger_ddl(sd)
    assert_true(ob_ddls.length() >= 4)
    assert_true(st_ddls.length() >= 3)
    assert_true(ob_ddls[0].contains("CREATE TABLE IF NOT EXISTS \"_Outbox_\""))
    assert_true(
      st_ddls[0].contains("CREATE TABLE IF NOT EXISTS \"_ScheduledTrigger_\""),
    )
    for ddl in ob_ddls {
      match extract_quoted_index_name(ddl) {
        Some(idx_name) =>
          assert_true(utf8_len_check(idx_name) <= sd.max_identifier_length)
        None => ()
      }
    }
    for ddl in st_ddls {
      match extract_quoted_index_name(ddl) {
        Some(idx_name) =>
          assert_true(utf8_len_check(idx_name) <= sd.max_identifier_length)
        None => ()
      }
    }
  }

  // Execute DDL twice on SQLite (idempotency)
  let sqlite_drv = @driver.SqliteDriver::open_memory()
  let sqlite_ref : &@driver.DatabaseDriver = sqlite_drv
  for _pass = 0; _pass < 2; _pass = _pass + 1 {
    for sql in @async_computations.compile_outbox_ddl(sqlite_sd) {
      let _ = sqlite_ref.execute(sql, [])
    }
    for sql in @async_computations.compile_scheduled_trigger_ddl(sqlite_sd) {
      let _ = sqlite_ref.execute(sql, [])
    }
  }
  sqlite_ref.close()

  // Execute DDL twice on real PostgreSQL (idempotency)
  @driver.with_isolated_pg_db("q04_c01_ddl", async fn(pg) {
    let pg_ref : &@driver.DatabaseDriver = pg
    for _pass = 0; _pass < 2; _pass = _pass + 1 {
      for sql in @async_computations.compile_outbox_ddl(pg_sd) {
        let _ = pg_ref.execute(sql, [])
      }
      for sql in @async_computations.compile_scheduled_trigger_ddl(pg_sd) {
        let _ = pg_ref.execute(sql, [])
      }
    }
  })
}

///|
fn build_outbox_capture_schema() -> @core.Schema raise @core.SchemaError {
  let order = @core.Entity::new(
    "Order",
    properties=[
      @core.Property::string("code"),
      @core.Property::string("status"),
      @core.Property::int("amount"),
      @core.Property::string(
        "secret_key",
        sensitivity=@core.FieldSensitivity::Secret,
      ),
      @core.Property::string("note", nullable=true),
    ],
    constraints=[@core.UniqueConstraint::new("order_code_uniq", ["code"])],
  )
  let tag = @core.Entity::new("Tag", properties=[
    @core.Property::string("label"),
  ])
  let order_tag = @core.Relation::new(
    name=Some("OrderTag"),
    source="Order",
    source_property="tags",
    target="Tag",
    target_property="orders",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::string("added_by")],
  )
  let place_order = @core.Interaction::new(
    name="PlaceOrder",
    action=@core.Action::new("create_order", kind=@core.ActionKind::Create),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "code",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
        ),
        @core.PayloadItem::new(
          "status",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
        ),
        @core.PayloadItem::new(
          "amount",
          @core.PayloadItemType::Scalar(@core.ScalarType::Int),
        ),
        @core.PayloadItem::new(
          "secret_key",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          sensitivity=@core.FieldSensitivity::Secret,
        ),
        @core.PayloadItem::new(
          "fail_midway",
          @core.PayloadItemType::Scalar(@core.ScalarType::Boolean),
          required=false,
        ),
      ]),
    ),
    visibility=@core.InteractionVisibility::Public,
  )
  let noop_ping = @core.Interaction::new(
    name="Ping",
    action=@core.Action::new("ping", kind=@core.ActionKind::Custom("ping")),
    visibility=@core.InteractionVisibility::Public,
  )

  let mod = @core.SchemaModule::new(
    "orders_outbox",
    entities=[order, tag],
    relations=[order_tag],
    interactions=[place_order, noop_ping],
    outboxes=[
      // 1. Interaction event outbox filtered to PlaceOrder only
      @core.OutboxSpec::new(
        name="ob_place_order_event",
        topic="events.place_order",
        source_record=@core.interaction_event_entity_name,
        mutation_types=[@core.MutationEventKind::Create],
        interaction_names=["PlaceOrder"],
      ),
      // 2. Entity Create/Update outbox with match_exp, payload_fields, and include_old_record
      @core.OutboxSpec::new(
        name="ob_order_paid",
        topic="orders.paid",
        source_record="Order",
        mutation_types=[
          @core.MutationEventKind::Create,
          @core.MutationEventKind::Update,
        ],
        match_exp=Some(
          @core.BoolExp::atom("status", @core.MatchOp::eq(Json::string("paid"))),
        ),
        payload_fields=["id", "code", "status", "amount", "note"],
        include_old_record=true,
      ),
      // 3. Entity Delete outbox capturing redacted old_record
      @core.OutboxSpec::new(
        name="ob_order_deleted",
        topic="orders.deleted",
        source_record="Order",
        mutation_types=[@core.MutationEventKind::Delete],
        include_old_record=true,
      ),
      // 4. Relation Any outbox capturing link Create & Delete with old_record
      @core.OutboxSpec::new(
        name="ob_order_tag",
        topic="orders.tags",
        source_record="OrderTag",
        mutation_types=[@core.MutationEventKind::Any],
        include_old_record=true,
      ),
    ],
  )
  @core.Schema::compile([mod])
}

///|
async fn run_outbox_capture_and_rollback_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let schema = build_outbox_capture_schema()
  let clock = @runtime.ManualClock::new(initial_ms=10000L)
  let outbox = @async_computations.OutboxEngine::new(schema, clock~)
  let controller = @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    clock~,
  )
  outbox.attach(controller)

  let fail_after_dispatch = Ref(false)
  controller.register_action("PlaceOrder", async fn(wctx, ictx) {
    let code = ictx.payload.get("code").unwrap()
    let status = ictx.payload.get("status").unwrap()
    let amount = ictx.payload.get("amount").unwrap()
    let secret = ictx.payload.get("secret_key").unwrap()
    let _ = wctx.create_fact(
      "Order",
      Map([
        ("code", code),
        ("status", status),
        ("amount", amount),
        ("secret_key", secret),
        (
          "note",
          @driver.SqlValue::Text("leak-check-" + secret.as_text().unwrap()),
        ),
      ]),
    )
    match ictx.payload.get("fail_midway") {
      Some(@driver.SqlValue::Bool(true)) =>
        raise @runtime.RuntimeError::ActionFailed(
          interaction="PlaceOrder",
          message="simulated mid-action failure",
        )
      _ => ()
    }
  })
  controller.register_after_dispatch("PlaceOrder", _actx => {
    if fail_after_dispatch.val {
      raise @runtime.RuntimeError::ActionFailed(
        interaction="PlaceOrder",
        message="simulated after_dispatch failure",
      )
    }
    Map([])
  })
  controller.register_action("Ping", fn(_wctx, _ictx) { () })
  controller.setup()

  // Negative control 1: Mid-action failure rolls back BOTH Order and _Outbox_
  let mut action_failed = false
  try {
    let _ = controller.dispatch(
      "PlaceOrder",
      @runtime.InteractionContext::new(
        user_id=Some("actor-1"),
        payload=Map([
          ("code", @driver.SqlValue::Text("ORD-FAIL-1")),
          ("status", @driver.SqlValue::Text("paid")),
          ("amount", @driver.SqlValue::Int(100L)),
          ("secret_key", @driver.SqlValue::Text("sk_live_rollback_1")),
          ("fail_midway", @driver.SqlValue::Bool(true)),
        ]),
      ),
    )
  } catch {
    _ => action_failed = true
  }
  assert_true(action_failed)
  assert_eq(outbox.list_entries(driver).length(), 0)
  assert_eq(controller.find_records("Order").length(), 0)

  // Negative control 2: after_dispatch failure rolls back _Outbox_
  fail_after_dispatch.val = true
  let mut after_failed = false
  try {
    let _ = controller.dispatch(
      "PlaceOrder",
      @runtime.InteractionContext::new(
        user_id=Some("actor-1"),
        payload=Map([
          ("code", @driver.SqlValue::Text("ORD-FAIL-2")),
          ("status", @driver.SqlValue::Text("paid")),
          ("amount", @driver.SqlValue::Int(200L)),
          ("secret_key", @driver.SqlValue::Text("sk_live_rollback_2")),
        ]),
      ),
    )
  } catch {
    _ => after_failed = true
  }
  fail_after_dispatch.val = false
  assert_true(after_failed)
  assert_eq(outbox.list_entries(driver).length(), 0)

  // Unmatched interaction (Ping) emits 0 outbox rows
  let _ = controller.dispatch("Ping", @runtime.InteractionContext::new())
  assert_eq(outbox.list_entries(driver).length(), 0)

  // Create draft order (doesn't match orders.paid, DOES match events.place_order)
  let _ = controller.dispatch(
    "PlaceOrder",
    @runtime.InteractionContext::new(
      user_id=Some("actor-1"),
      payload=Map([
        ("code", @driver.SqlValue::Text("ORD-1")),
        ("status", @driver.SqlValue::Text("draft")),
        ("amount", @driver.SqlValue::Int(500L)),
        ("secret_key", @driver.SqlValue::Text("sk_super_secret_999")),
      ]),
    ),
  )
  let ev_entries = outbox.list_entries(driver, topic=Some("events.place_order"))
  assert_eq(ev_entries.length(), 1)
  assert_eq(ev_entries[0].interaction_name, Some("PlaceOrder"))
  assert_eq(ev_entries[0].created_at_ms, 10000L)
  // Verify @secret never leaked into _InteractionEvent_ outbox payload
  assert_true(
    !ev_entries[0].payload.stringify().contains("sk_super_secret_999"),
  )
  assert_eq(outbox.list_entries(driver, topic=Some("orders.paid")).length(), 0)

  // Negative control 3: Unique constraint violation on duplicate code rolls back _Outbox_
  let mut uniq_failed = false
  try {
    let _ = controller.dispatch(
      "PlaceOrder",
      @runtime.InteractionContext::new(
        user_id=Some("actor-1"),
        payload=Map([
          ("code", @driver.SqlValue::Text("ORD-1")),
          ("status", @driver.SqlValue::Text("paid")),
          ("amount", @driver.SqlValue::Int(999L)),
          ("secret_key", @driver.SqlValue::Text("sk_dup_fail")),
        ]),
      ),
    )
  } catch {
    _ => uniq_failed = true
  }
  assert_true(uniq_failed)
  // Still only 1 event entry and 0 paid entries!
  assert_eq(
    outbox.list_entries(driver, topic=Some("events.place_order")).length(),
    1,
  )
  assert_eq(outbox.list_entries(driver, topic=Some("orders.paid")).length(), 0)

  // Update draft -> paid: emits orders.paid with redacted payload AND old_record!
  clock.advance(500L)
  let orders = controller.find_records("Order")
  assert_eq(orders.length(), 1)
  let oid = orders[0].id().unwrap()
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Order",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(oid)),
      Map([("status", @driver.SqlValue::Text("paid"))]),
    )
  let paid_entries = outbox.list_entries(driver, topic=Some("orders.paid"))
  assert_eq(paid_entries.length(), 1)
  let pe = paid_entries[0]
  assert_eq(pe.mutation_kind, "update")
  assert_eq(pe.created_at_ms, 10500L)
  assert_eq(json_obj_get_string(pe.payload, "status"), Some("paid"))
  assert_eq(json_obj_get_string(pe.payload, "code"), Some("ORD-1"))
  // The column `secret_key` is not sent. The application wrote its text into `note`, which is sent
  assert_true(!json_obj_has_key(pe.payload, "secret_key"))
  let note = "leak-check-sk_super_secret_999"
  assert_eq(json_obj_get_string(pe.payload, "note"), Some(note))
  match pe.old_record {
    Some(old_j) => {
      assert_eq(json_obj_get_string(old_j, "status"), Some("draft"))
      assert_true(!json_obj_has_key(old_j, "secret_key"))
      assert_eq(json_obj_get_string(old_j, "note"), Some(note))
    }
    None =>
      fail("expected old_record on Update outbox with include_old_record=true")
  }

  // Relation Create & Delete outbox
  let tag_rec = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Tag", Map([("label", @driver.SqlValue::Text("vip"))]))
  let tid = tag_rec.id().unwrap()
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "OrderTag",
      oid,
      tid,
      properties=Map([("added_by", @driver.SqlValue::Text("admin"))]),
    )
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .delete_relation("OrderTag", oid, tid)
  let rel_entries = outbox.list_entries(driver, topic=Some("orders.tags"))
  assert_eq(rel_entries.length(), 2)
  assert_eq(rel_entries[0].mutation_kind, "create")
  assert_eq(
    json_obj_get_string(rel_entries[0].payload, "added_by"),
    Some("admin"),
  )
  assert_eq(rel_entries[1].mutation_kind, "delete")
  assert_true(rel_entries[1].old_record is Some(_))

  // Entity Delete outbox with redacted old_record
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "Order",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(oid)),
    )
  let del_entries = outbox.list_entries(driver, topic=Some("orders.deleted"))
  assert_eq(del_entries.length(), 1)
  assert_eq(del_entries[0].mutation_kind, "delete")
  assert_true(!json_obj_has_key(del_entries[0].payload, "secret_key"))
  match del_entries[0].old_record {
    Some(old_j) => {
      assert_eq(json_obj_get_string(old_j, "code"), Some("ORD-1"))
      assert_true(!json_obj_has_key(old_j, "secret_key"))
      assert_eq(json_obj_get_string(old_j, "note"), Some(note))
    }
    None => fail("expected old_record on Delete outbox")
  }

  // Negative control 4: Transient 40001 conflict in late before_commit retries cleanly with exact 1 row
  let fail_once : FailingOnceBeforeCommitHook = { remaining_failures: 1, }
  controller.register_hook(fail_once)
  let before_retry_count = outbox
    .list_entries(driver, topic=Some("orders.paid"))
    .length()
  let _ = controller.dispatch(
    "PlaceOrder",
    @runtime.InteractionContext::new(
      user_id=Some("actor-2"),
      payload=Map([
        ("code", @driver.SqlValue::Text("ORD-RETRY-1")),
        ("status", @driver.SqlValue::Text("paid")),
        ("amount", @driver.SqlValue::Int(777L)),
        ("secret_key", @driver.SqlValue::Text("sk_retry_secret")),
      ]),
    ),
  )
  assert_eq(fail_once.remaining_failures, 0)
  assert_eq(
    outbox.list_entries(driver, topic=Some("orders.paid")).length(),
    before_retry_count + 1,
  )
}

///|
async test "Transactional Outbox capture, @secret redaction, and rollback atomicity on SQLite and real PostgreSQL" {
  let sqlite_drv = @driver.SqliteDriver::open_memory()
  let sqlite_ref : &@driver.DatabaseDriver = sqlite_drv
  run_outbox_capture_and_rollback_suite(sqlite_ref)
  sqlite_ref.close()

  @driver.with_isolated_pg_db("q04_c01_capture", async fn(pg) {
    let pg_ref : &@driver.DatabaseDriver = pg
    run_outbox_capture_and_rollback_suite(pg_ref)
  })
}

///|
fn build_plan_driven_outbox_schema() -> @core.Schema raise @core.SchemaError {
  let plain = @core.Entity::new("PlainItem", properties=[
    @core.Property::string("title"),
    @core.Property::int("qty"),
  ])
  let watched = @core.Entity::new("WatchedItem", properties=[
    @core.Property::string("title"),
    @core.Property::string("status"),
  ])
  let mod = @core.SchemaModule::new(
    "plan_driven_ob",
    entities=[plain, watched],
    outboxes=[
      @core.OutboxSpec::new(
        name="ob_plain_create",
        topic="plain.created",
        source_record="PlainItem",
        mutation_types=[@core.MutationEventKind::Create],
      ),
      @core.OutboxSpec::new(
        name="ob_watched_update",
        topic="watched.updated",
        source_record="WatchedItem",
        mutation_types=[@core.MutationEventKind::Update],
        payload_fields=["status"],
        include_old_record=true,
      ),
    ],
  )
  @core.Schema::compile([mod])
}

///|
async test "OutboxEngine requires_full_old_record=false preserves PlanDriven blind set-updates (zero pre-SELECT) on SQLite and PostgreSQL" {
  let schema = build_plan_driven_outbox_schema()

  // 1. SQLite with SQL-counting spy driver verifying ZERO pre-update SELECT
  let raw_sqlite = @driver.SqliteDriver::open_memory()
  let spy = SqlSpyDriver::new(raw_sqlite)
  let spy_ref : &@driver.DatabaseDriver = spy
  let clock = @runtime.ManualClock::new(initial_ms=2000L)
  let outbox = @async_computations.OutboxEngine::new(schema, clock~)
  let controller = @runtime.Controller::new(
    schema,
    spy_ref,
    @kernel.Cap::mint(),
    clock~,
  )
  outbox.attach(controller)
  controller.setup()

  assert_eq(
    controller.effective_update_old_record_policy("PlainItem"),
    @storage.UpdateOldRecordPolicy::PlanDriven,
  )
  assert_eq(
    controller.effective_update_old_record_policy("WatchedItem"),
    @storage.UpdateOldRecordPolicy::PlanDriven,
  )

  let p_rec = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "PlainItem",
      Map([
        ("title", @driver.SqlValue::Text("alpha")),
        ("qty", @driver.SqlValue::Int(1L)),
      ]),
    )
  let pid = p_rec.id().unwrap()
  let w_rec = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "WatchedItem",
      Map([
        ("title", @driver.SqlValue::Text("beta")),
        ("status", @driver.SqlValue::Text("open")),
      ]),
    )
  let wid = w_rec.id().unwrap()

  // Blind update on PlainItem MUST execute ZERO SELECT queries!
  spy.select_sqls.clear()
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "PlainItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(pid)),
      Map([("title", @driver.SqlValue::Text("alpha-2"))]),
    )
  assert_eq(spy.select_sqls.length(), 0)

  // Updating non-live column `title` on WatchedItem MUST ALSO execute ZERO SELECT queries,
  // while still reconstructing unchanged `old_record.status = "open"`!
  spy.select_sqls.clear()
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "WatchedItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(wid)),
      Map([("title", @driver.SqlValue::Text("beta-2"))]),
    )
  assert_eq(spy.select_sqls.length(), 0)

  // Updating live column `status` fetches minimal old column and records old_record="open" -> payload="closed"
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "WatchedItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(wid)),
      Map([("status", @driver.SqlValue::Text("closed"))]),
    )
  let w_entries = outbox.list_entries(spy_ref, topic=Some("watched.updated"))
  assert_eq(w_entries.length(), 2)
  assert_eq(
    json_obj_get_string(w_entries[0].old_record.unwrap(), "status"),
    Some("open"),
  )
  assert_eq(json_obj_get_string(w_entries[1].payload, "status"), Some("closed"))
  assert_eq(
    json_obj_get_string(w_entries[1].old_record.unwrap(), "status"),
    Some("open"),
  )
  spy_ref.close()

  // 2. Real PostgreSQL verification
  @driver.with_isolated_pg_db("q04_c01_plan", async fn(pg) {
    let pg_spy = SqlSpyDriver::new(pg)
    let pg_ref : &@driver.DatabaseDriver = pg_spy
    let pg_clock = @runtime.ManualClock::new(initial_ms=2000L)
    let pg_outbox = @async_computations.OutboxEngine::new(
      schema,
      clock=pg_clock,
    )
    let pg_ctrl = @runtime.Controller::new(
      schema,
      pg_ref,
      @kernel.Cap::mint(),
      clock=pg_clock,
    )
    pg_outbox.attach(pg_ctrl)
    pg_ctrl.setup()
    assert_eq(
      pg_ctrl.effective_update_old_record_policy("PlainItem"),
      @storage.UpdateOldRecordPolicy::PlanDriven,
    )
    let r = pg_ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "PlainItem",
        Map([
          ("title", @driver.SqlValue::Text("pg-1")),
          ("qty", @driver.SqlValue::Int(5L)),
        ]),
      )
    pg_spy.select_sqls.clear()
    let _ = pg_ctrl
      .test_writer(@test_support.TestCap::mint())
      .update_fact(
        "PlainItem",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(r.id().unwrap())),
        Map([("qty", @driver.SqlValue::Int(9L))]),
      )
    assert_eq(pg_spy.select_sqls.length(), 0)
  })
}

///|
fn build_outbox_lifecycle_schema() -> @core.Schema raise @core.SchemaError {
  let job = @core.Entity::new("Job", properties=[
    @core.Property::string("kind"),
    @core.Property::string("payload"),
  ])
  let mod = @core.SchemaModule::new("job_outbox", entities=[job], outboxes=[
    @core.OutboxSpec::new(
      name="ob_job_retry",
      topic="jobs.retry",
      source_record="Job",
      mutation_types=[@core.MutationEventKind::Create],
      match_exp=Some(
        @core.BoolExp::atom("kind", @core.MatchOp::eq(Json::string("retry"))),
      ),
      max_retries=2,
      retry_backoff_ms=1000L,
      lease_timeout_ms=5000L,
    ),
    @core.OutboxSpec::new(
      name="ob_job_zero_retry",
      topic="jobs.zero",
      source_record="Job",
      mutation_types=[@core.MutationEventKind::Create],
      match_exp=Some(
        @core.BoolExp::atom("kind", @core.MatchOp::eq(Json::string("zero"))),
      ),
      max_retries=0,
      retry_backoff_ms=500L,
      lease_timeout_ms=2000L,
    ),
  ])
  @core.Schema::compile([mod])
}

///|
async fn run_outbox_consumer_lifecycle_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let schema = build_outbox_lifecycle_schema()
  let clock = @runtime.ManualClock::new(initial_ms=1000L)
  let outbox = @async_computations.OutboxEngine::new(schema, clock~)
  let controller = @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    clock~,
  )
  outbox.attach(controller)
  controller.setup()

  // Seed 2 retryable jobs and 1 zero-retry job
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Job",
      Map([
        ("kind", @driver.SqlValue::Text("retry")),
        ("payload", @driver.SqlValue::Text("r1")),
      ]),
    )
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Job",
      Map([
        ("kind", @driver.SqlValue::Text("retry")),
        ("payload", @driver.SqlValue::Text("r2")),
      ]),
    )
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Job",
      Map([
        ("kind", @driver.SqlValue::Text("zero")),
        ("payload", @driver.SqlValue::Text("z1")),
      ]),
    )

  // Topic filtering + limit + FIFO
  let b1 = outbox.claim_outbox_batch(
    driver,
    "worker-a",
    topic=Some("jobs.retry"),
    limit=1,
  )
  assert_eq(b1.length(), 1)
  let e1 = b1[0]
  assert_eq(e1.status, @async_computations.OutboxStatus::Leased)
  assert_eq(e1.lease_owner, Some("worker-a"))
  assert_eq(e1.lease_expires_at_ms, Some(6000L)) // 1000 + 5000
  assert_eq(json_obj_get_string(e1.payload, "payload"), Some("r1"))

  // Wrong worker cannot ack or fail
  assert_eq(outbox.ack_outbox(driver, e1.id, "worker-wrong"), false)
  assert_eq(
    outbox.fail_outbox(driver, e1.id, "worker-wrong", Failure::Failure("bad")),
    @async_computations.OutboxFailOutcome::LeaseLost,
  )

  // Exponential backoff & DeadLetter on e1 (max_retries=2, backoff=1000)
  // Fail #1 at t=1000 -> attempts=1, available_at_ms=2000
  let f1 = outbox.fail_outbox(
    driver,
    e1.id,
    "worker-a",
    Failure::Failure("timeout-1"),
  )
  assert_eq(
    f1,
    @async_computations.OutboxFailOutcome::ScheduledRetry(
      id=e1.id,
      attempts=1,
      available_at_ms=2000L,
    ),
  )

  // Claim remaining r2 and ack it
  let b2 = outbox.claim_outbox_batch(
    driver,
    "worker-b",
    topic=Some("jobs.retry"),
    limit=5,
  )
  assert_eq(b2.length(), 1)
  let e2 = b2[0]
  assert_eq(json_obj_get_string(e2.payload, "payload"), Some("r2"))
  assert_eq(outbox.ack_outbox(driver, e2.id, "worker-b"), true)
  // Double-ack rejected
  assert_eq(outbox.ack_outbox(driver, e2.id, "worker-b"), false)

  // At t=1999 e1 is NOT yet available
  assert_eq(
    outbox
    .claim_outbox_batch(
      driver,
      "worker-a",
      topic=Some("jobs.retry"),
      now_ms=Some(1999L),
    )
    .length(),
    0,
  )
  // At t=2000 e1 is available
  clock.set(2000L)
  let b1_retry1 = outbox.claim_outbox_batch(
    driver,
    "worker-a",
    topic=Some("jobs.retry"),
  )
  assert_eq(b1_retry1.length(), 1)
  assert_eq(b1_retry1[0].id, e1.id)
  assert_eq(b1_retry1[0].attempts, 1)

  // Fail #2 at t=2000 -> attempts=2, delay = 1000 * 2^1 = 2000 -> available_at_ms=4000
  let f2 = outbox.fail_outbox(
    driver,
    e1.id,
    "worker-a",
    Failure::Failure("timeout-2"),
  )
  assert_eq(
    f2,
    @async_computations.OutboxFailOutcome::ScheduledRetry(
      id=e1.id,
      attempts=2,
      available_at_ms=4000L,
    ),
  )
  assert_eq(
    outbox
    .claim_outbox_batch(
      driver,
      "worker-a",
      topic=Some("jobs.retry"),
      now_ms=Some(3999L),
    )
    .length(),
    0,
  )
  clock.set(4000L)
  let b1_retry2 = outbox.claim_outbox_batch(
    driver,
    "worker-a",
    topic=Some("jobs.retry"),
  )
  assert_eq(b1_retry2.length(), 1)

  // Fail #3 at t=4000 -> attempts=3 > max_retries(2) -> DeadLetter with structured JSON last_error
  let f3 = outbox.fail_outbox(
    driver,
    e1.id,
    "worker-a",
    @driver.DriverError::QueryFailed(
      sqlstate=Some("57014"),
      message="permanent-500",
    ),
  )
  match f3 {
    @async_computations.OutboxFailOutcome::MovedToDeadLetter(
      id~,
      attempts~,
      last_error~,
    ) => {
      assert_eq(id, e1.id)
      assert_eq(attempts, 3)
      let parsed_err = @json.parse(last_error)
      assert_eq(json_obj_get_string(parsed_err, "code"), Some("57014"))
      assert_eq(json_obj_get_string(parsed_err, "kind"), Some("QueryFailed"))
      assert_false(last_error.contains("permanent-500"))
      assert_eq(
        json_obj_get_string(parsed_err, "lease_owner"),
        Some("worker-a"),
      )
    }
    _ => fail("expected MovedToDeadLetter")
  }
  assert_eq(
    outbox
    .claim_outbox_batch(driver, "worker-a", topic=Some("jobs.retry"))
    .length(),
    0,
  )

  // Boundary: max_retries = 0 -> 1st fail immediately moves to DeadLetter!
  let bz = outbox.claim_outbox_batch(
    driver,
    "worker-z",
    topic=Some("jobs.zero"),
  )
  assert_eq(bz.length(), 1)
  let ez = bz[0]
  assert_eq(ez.lease_expires_at_ms, Some(6000L)) // 4000 + 2000
  let fz = outbox.fail_outbox(
    driver,
    ez.id,
    "worker-z",
    Failure::Failure("instant-dlq"),
  )
  match fz {
    @async_computations.OutboxFailOutcome::MovedToDeadLetter(id~, attempts~, ..) => {
      assert_eq(id, ez.id)
      assert_eq(attempts, 1)
    }
    _ => fail("expected immediate DeadLetter for max_retries=0")
  }

  // Replay DeadLetter on e1 -> resets to Pending, attempts=0, claimable immediately
  clock.set(5000L)
  let replayed = outbox.replay_dead_letter(driver, entry_ids=Some([e1.id]))
  assert_eq(replayed, 1L)
  let e1_replayed = outbox.find_entry(driver, e1.id).unwrap()
  assert_eq(e1_replayed.status, @async_computations.OutboxStatus::Pending)
  assert_eq(e1_replayed.attempts, 0)
  assert_eq(e1_replayed.available_at_ms, 5000L)
  assert_eq(e1_replayed.lease_owner, None)
  assert_eq(e1_replayed.lease_expires_at_ms, None)

  // Expired lease rejection + explicit reclaim_expired_leases + automatic takeover
  let claimed_for_expiry = outbox.claim_outbox_batch(
    driver,
    "worker-stale",
    topic=Some("jobs.retry"),
    lease_timeout_ms=Some(1000L),
  )
  assert_eq(claimed_for_expiry.length(), 1)
  assert_eq(claimed_for_expiry[0].lease_expires_at_ms, Some(6000L))
  // Not yet expired at 5999
  assert_eq(
    outbox.reclaim_expired_leases(
      driver,
      topic=Some("jobs.retry"),
      now_ms=Some(5999L),
    ),
    0L,
  )
  // At t=6000 lease IS expired -> stale worker's ack MUST be rejected!
  clock.set(6000L)
  assert_eq(outbox.ack_outbox(driver, e1.id, "worker-stale"), false)
  assert_eq(
    outbox.fail_outbox(
      driver,
      e1.id,
      "worker-stale",
      Failure::Failure("too-late"),
    ),
    @async_computations.OutboxFailOutcome::LeaseLost,
  )
  // Explicit reclaim resets it to Pending
  assert_eq(outbox.reclaim_expired_leases(driver, topic=Some("jobs.retry")), 1L)
  // Re-claim with short lease, then verify automatic takeover on claim_outbox_batch without explicit reclaim
  let c_auto1 = outbox.claim_outbox_batch(
    driver,
    "worker-crashed",
    topic=Some("jobs.retry"),
    lease_timeout_ms=Some(500L),
  )
  assert_eq(c_auto1.length(), 1)
  clock.set(6500L)
  let c_auto2 = outbox.claim_outbox_batch(
    driver,
    "worker-healthy",
    topic=Some("jobs.retry"),
  )
  assert_eq(c_auto2.length(), 1)
  assert_eq(c_auto2[0].id, e1.id)
  assert_eq(c_auto2[0].lease_owner, Some("worker-healthy"))
  assert_eq(outbox.ack_outbox(driver, e1.id, "worker-healthy"), true)

  // cleanup_terminal_entries validation (refuses Pending / Leased / empty)
  let mut bad_cleanup_rejected = false
  try {
    let _ = outbox.cleanup_terminal_entries(driver, statuses=[
      @async_computations.OutboxStatus::Pending,
    ])
  } catch {
    @async_computations.AsyncError::InvalidConfiguration(_) =>
      bad_cleanup_rejected = true
    err => fail("unexpected error: " + async_err_to_string(err))
  }
  assert_true(bad_cleanup_rejected)

  // Create one more Pending entry so we confirm cleanup never deletes Pending
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Job",
      Map([
        ("kind", @driver.SqlValue::Text("retry")),
        ("payload", @driver.SqlValue::Text("r3-keep")),
      ]),
    )
  // e2 was acked at t=1000, e1 was acked at t=6500, ez is DeadLetter at t=4000
  // Cleanup Acked older than 2000ms at t=7000 (cutoff=5000) -> deletes ONLY e2!
  clock.set(7000L)
  let purged1 = outbox.cleanup_terminal_entries(
    driver,
    statuses=[@async_computations.OutboxStatus::Acked],
    older_than_ms=Some(2000L),
  )
  assert_eq(purged1, 1L)
  assert_eq(outbox.find_entry(driver, e2.id), None)
  assert_true(outbox.find_entry(driver, e1.id) is Some(_))
  assert_true(outbox.find_entry(driver, ez.id) is Some(_))

  // Cleanup all Acked + DeadLetter -> leaves only Pending r3-keep
  let purged2 = outbox.cleanup_terminal_entries(driver, statuses=[
    @async_computations.OutboxStatus::Acked,
    @async_computations.OutboxStatus::DeadLetter,
  ])
  assert_eq(purged2, 2L)
  let remaining = outbox.list_entries(driver)
  assert_eq(remaining.length(), 1)
  assert_eq(remaining[0].status, @async_computations.OutboxStatus::Pending)
}

///|
async test "Outbox claim/ack/fail/backoff/DLQ/reclaim/replay/cleanup on SQLite and real PostgreSQL" {
  let sqlite_drv = @driver.SqliteDriver::open_memory()
  let sqlite_ref : &@driver.DatabaseDriver = sqlite_drv
  run_outbox_consumer_lifecycle_suite(sqlite_ref)
  sqlite_ref.close()

  @driver.with_isolated_pg_db("q04_c01_life", async fn(pg) {
    let pg_ref : &@driver.DatabaseDriver = pg
    run_outbox_consumer_lifecycle_suite(pg_ref)
  })
}

///|
async test "Real PostgreSQL multi-connection FOR UPDATE SKIP LOCKED zero-duplicate claim and expired-lease race" {
  @driver.with_isolated_pg_db("q04_c01_conc", max_connections=10, async fn(pg) {
    let driver : &@driver.DatabaseDriver = pg
    let item = @core.Entity::new("ConcItem", properties=[
      @core.Property::int("seq"),
      @core.Property::string("lane"),
    ])
    let mod = @core.SchemaModule::new("conc_outbox", entities=[item], outboxes=[
      @core.OutboxSpec::new(
        name="ob_lane_a",
        topic="lane.a",
        source_record="ConcItem",
        mutation_types=[@core.MutationEventKind::Create],
        match_exp=Some(
          @core.BoolExp::atom("lane", @core.MatchOp::eq(Json::string("a"))),
        ),
        lease_timeout_ms=10000L,
      ),
      @core.OutboxSpec::new(
        name="ob_lane_b",
        topic="lane.b",
        source_record="ConcItem",
        mutation_types=[@core.MutationEventKind::Create],
        match_exp=Some(
          @core.BoolExp::atom("lane", @core.MatchOp::eq(Json::string("b"))),
        ),
        lease_timeout_ms=10000L,
      ),
    ])
    let schema = @core.Schema::compile([mod])
    let clock = @runtime.ManualClock::new(initial_ms=1000L)
    let outbox = @async_computations.OutboxEngine::new(schema, clock~)
    let controller = @runtime.Controller::new(
      schema,
      driver,
      @kernel.Cap::mint(),
      clock~,
    )
    outbox.attach(controller)
    controller.setup()

    // Part A: Explicit non-blocking SKIP LOCKED proof across 2 simultaneous PG connections
    for i = 0; i < 6; i = i + 1 {
      let _ = controller
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "ConcItem",
          Map([
            ("seq", @driver.SqlValue::Int(i.to_int64())),
            ("lane", @driver.SqlValue::Text("a")),
          ]),
        )
    }
    let tx1 = driver.begin_transaction(@driver.IsolationLevel::ReadCommitted)
    let batch_tx1 = outbox.claim_outbox_batch_in_tx(
      tx1,
      "holder-1",
      topic=Some("lane.a"),
      limit=3,
    )
    assert_eq(batch_tx1.length(), 3)
    // While tx1 holds FOR UPDATE locks uncommitted, Conn 2 claims the NEXT 3 disjoint rows immediately!
    let batch_conn2 = outbox.claim_outbox_batch(
      driver,
      "holder-2",
      topic=Some("lane.a"),
      limit=3,
    )
    assert_eq(batch_conn2.length(), 3)
    driver.commit(tx1)

    let seen_part_a : Map[Int64, Bool] = Map([])
    for e in batch_tx1 {
      seen_part_a.set(e.id, true)
    }
    for e in batch_conn2 {
      assert_true(!seen_part_a.contains(e.id))
      seen_part_a.set(e.id, true)
    }
    assert_eq(seen_part_a.length(), 6)
    // Ack all 6 from Part A
    for e in batch_tx1 {
      assert_eq(outbox.ack_outbox(driver, e.id, "holder-1"), true)
    }
    for e in batch_conn2 {
      assert_eq(outbox.ack_outbox(driver, e.id, "holder-2"), true)
    }

    // Part B: 8 concurrent workers racing across 40 pending entries -> exact-once claim
    for i = 0; i < 40; i = i + 1 {
      let lane = if i % 2 == 0 { "a" } else { "b" }
      let _ = controller
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "ConcItem",
          Map([
            ("seq", @driver.SqlValue::Int((100 + i).to_int64())),
            ("lane", @driver.SqlValue::Text(lane)),
          ]),
        )
    }
    let claimed_ids : Array[Int64] = []
    let mut race_err : String? = None
    @async.with_task_group(fn(group) {
      for w = 0; w < 8; w = w + 1 {
        let worker_name = "worker-" + w.to_string()
        group.spawn_bg(async fn() {
          try {
            let mut keep_going = true
            while keep_going {
              let batch = outbox.claim_outbox_batch(
                driver,
                worker_name,
                limit=3,
                lease_timeout_ms=Some(5000L),
              )
              if batch.length() == 0 {
                keep_going = false
              } else {
                for entry in batch {
                  claimed_ids.push(entry.id)
                }
              }
            }
          } catch {
            err => race_err = Some(async_err_to_string(err))
          }
        })
      }
    })
    assert_eq(race_err, None)
    assert_eq(claimed_ids.length(), 40)
    let uniq_b : Map[Int64, Bool] = Map([])
    for id in claimed_ids {
      assert_true(!uniq_b.contains(id))
      uniq_b.set(id, true)
    }
    assert_eq(uniq_b.length(), 40)

    // Part C: Concurrent expired-lease takeover race across 6 workers on all 40 expired rows
    clock.advance(6000L) // All 40 leases (expires at 6000L) are now expired!
    let reclaimed_ids : Array[Int64] = []
    let mut reclaim_err : String? = None
    @async.with_task_group(fn(group) {
      for w = 0; w < 6; w = w + 1 {
        let worker_name = "takeover-" + w.to_string()
        group.spawn_bg(async fn() {
          try {
            let mut keep_going = true
            while keep_going {
              let batch = outbox.claim_outbox_batch(
                driver,
                worker_name,
                limit=4,
                lease_timeout_ms=Some(10000L),
              )
              if batch.length() == 0 {
                keep_going = false
              } else {
                for entry in batch {
                  reclaimed_ids.push(entry.id)
                }
              }
            }
          } catch {
            err => reclaim_err = Some(async_err_to_string(err))
          }
        })
      }
    })
    assert_eq(reclaim_err, None)
    assert_eq(reclaimed_ids.length(), 40)
    let uniq_c : Map[Int64, Bool] = Map([])
    for id in reclaimed_ids {
      assert_true(!uniq_c.contains(id))
      uniq_c.set(id, true)
    }
    assert_eq(uniq_c.length(), 40)
  })
}

///|
fn build_pii_outbox_schema() -> @core.Schema raise @core.SchemaError {
  let user = @core.Entity::new("User", properties=[
    @core.Property::string(
      "email",
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="User",
        subject_key_path="id",
      ),
    ),
    @core.Property::string(
      "phone",
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="User",
        subject_key_path="id",
      ),
    ),
    @core.Property::string(
      "api_token",
      sensitivity=@core.FieldSensitivity::Secret,
    ),
  ])
  let profile = @core.Entity::new("Profile", properties=[
    @core.Property::string("user_id"),
    @core.Property::string(
      "address",
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="User",
        subject_key_path="user_id",
      ),
    ),
  ])
  let update_user = @core.Interaction::new(
    name="UpdateUserEmail",
    action=@core.Action::new("upd_email", kind=@core.ActionKind::Update),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "user_id",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
        ),
        @core.PayloadItem::new(
          "email",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
        ),
      ]),
    ),
    visibility=@core.InteractionVisibility::Public,
  )
  let mod = @core.SchemaModule::new(
    "pii_outbox_mod",
    entities=[user, profile],
    interactions=[update_user],
    outboxes=[
      // Watches Create/Update/Delete on User WITH include_old_record=true (tests anti-reinsertion on PII erasure!)
      @core.OutboxSpec::new(
        name="ob_user_all",
        topic="users.audit",
        source_record="User",
        mutation_types=[@core.MutationEventKind::Any],
        include_old_record=true,
      ),
      // Projects ONLY `email` (id omitted from payload!) — proves subject_refs_json catches it!
      @core.OutboxSpec::new(
        name="ob_user_email_only",
        topic="users.email_only",
        source_record="User",
        mutation_types=[
          @core.MutationEventKind::Create,
          @core.MutationEventKind::Update,
        ],
        payload_fields=["email"],
        include_old_record=true,
      ),
      // Child entity Profile with Update/Delete + include_old_record=true (tests anti-reinsertion on child PII erasure!)
      @core.OutboxSpec::new(
        name="ob_profile_all",
        topic="profiles.audit",
        source_record="Profile",
        mutation_types=[@core.MutationEventKind::Any],
        include_old_record=true,
      ),
      // Interaction event outbox referencing user_id
      @core.OutboxSpec::new(
        name="ob_user_events",
        topic="users.events",
        source_record=@core.interaction_event_entity_name,
        mutation_types=[@core.MutationEventKind::Create],
        interaction_names=["UpdateUserEmail"],
      ),
    ],
  )
  @core.Schema::compile([mod])
}

///|
async fn run_pii_erasure_and_pseudonymize_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let schema = build_pii_outbox_schema()
  let clock = @runtime.ManualClock::new(initial_ms=5000L)
  let outbox = @async_computations.OutboxEngine::new(schema, clock~)
  let controller = @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    clock~,
  )
  outbox.attach(controller)
  controller.register_action("UpdateUserEmail", async fn(wctx, ictx) {
    let uid = ictx.payload.get("user_id").unwrap().as_text().unwrap()
    let email = ictx.payload.get("email").unwrap()
    let _ = wctx.update_fact(
      "User",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(uid)),
      Map([("email", email)]),
    )
  })
  controller.setup()

  // Seed prefix-overlapping subjects: "u1" and "u10"
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "User",
      Map([
        ("id", @driver.SqlValue::Text("u1")),
        ("email", @driver.SqlValue::Text("u1@example.com")),
        ("phone", @driver.SqlValue::Text("555-0001")),
        ("api_token", @driver.SqlValue::Text("tok-u1-secret")),
      ]),
    )
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "User",
      Map([
        ("id", @driver.SqlValue::Text("u10")),
        ("email", @driver.SqlValue::Text("u10@example.com")),
        ("phone", @driver.SqlValue::Text("555-0010")),
        ("api_token", @driver.SqlValue::Text("tok-u10-secret")),
      ]),
    )
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Profile",
      Map([
        ("id", @driver.SqlValue::Text("p1")),
        ("user_id", @driver.SqlValue::Text("u1")),
        ("address", @driver.SqlValue::Text("1 Main St")),
      ]),
    )
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Profile",
      Map([
        ("id", @driver.SqlValue::Text("p10")),
        ("user_id", @driver.SqlValue::Text("u10")),
        ("address", @driver.SqlValue::Text("10 Oak Ave")),
      ]),
    )
  let _ = controller.dispatch(
    "UpdateUserEmail",
    @runtime.InteractionContext::new(
      user_id=Some("u1"),
      payload=Map([
        ("user_id", @driver.SqlValue::Text("u1")),
        ("email", @driver.SqlValue::Text("u1-new@example.com")),
      ]),
    ),
  )
  let _ = controller.dispatch(
    "UpdateUserEmail",
    @runtime.InteractionContext::new(
      user_id=Some("u10"),
      payload=Map([
        ("user_id", @driver.SqlValue::Text("u10")),
        ("email", @driver.SqlValue::Text("u10-new@example.com")),
      ]),
    ),
  )

  // Verify @secret never leaked before erasure
  let pre_entries = outbox.list_entries(driver)
  assert_true(pre_entries.length() >= 10)
  for e in pre_entries {
    assert_true(!e.payload.stringify().contains("tok-u1-secret"))
    assert_true(!e.payload.stringify().contains("tok-u10-secret"))
  }

  // Negative control: Hook failure inside erase_subject rolls back ALL outbox erasure cleanly!
  let bad_hook : FailingPiiHook = { should_fail: true, }
  controller.register_pii_erasure_hook(bad_hook)
  let mut erase_rolled_back = false
  try {
    let _ = controller.erase_subject(
      "User",
      "u1",
      @runtime.PiiErasureMode::Erase,
    )
  } catch {
    _ => erase_rolled_back = true
  }
  assert_true(erase_rolled_back)
  assert_eq(outbox.list_entries(driver).length(), pre_entries.length())
  bad_hook.should_fail = false

  // Case A: Pseudonymize("ANON-U1") on "u1" (with Update+old_record OutboxSpecs active!)
  let pseudo_rep = controller.erase_subject(
    "User",
    "u1",
    @runtime.PiiErasureMode::Pseudonymize("ANON-U1"),
  )
  assert_true(pseudo_rep.hook_rows_erased > 0)
  let after_pseudo = outbox.list_entries(driver)
  let mut saw_anon_token = false
  let mut saw_u10_intact = false
  for e in after_pseudo {
    let p_str = e.payload.stringify()
    let o_str = match e.old_record {
      Some(oj) => oj.stringify()
      None => ""
    }
    // ZERO raw PII of u1 anywhere (including in new outbox rows written by same-tx before_commit!)
    assert_true(!p_str.contains("u1@example.com"))
    assert_true(!p_str.contains("u1-new@example.com"))
    assert_true(!p_str.contains("555-0001"))
    assert_true(!p_str.contains("1 Main St"))
    assert_true(!o_str.contains("u1@example.com"))
    assert_true(!o_str.contains("u1-new@example.com"))
    assert_true(!o_str.contains("555-0001"))
    assert_true(!o_str.contains("1 Main St"))
    for sr in e.subject_refs {
      assert_true(sr.subject_id != "u1")
      if sr.subject_id == "ANON-U1" {
        saw_anon_token = true
      }
    }
    if p_str.contains("ANON-U1") {
      saw_anon_token = true
    }
    if p_str.contains("u10-new@example.com") || p_str.contains("10 Oak Ave") {
      saw_u10_intact = true
    }
  }
  assert_true(saw_anon_token)
  assert_true(saw_u10_intact)

  // Now create a fresh subject "u2" alongside "u20" and test Erase mode (with Delete+old_record OutboxSpecs active!)
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "User",
      Map([
        ("id", @driver.SqlValue::Text("u2")),
        ("email", @driver.SqlValue::Text("u2@example.com")),
        ("phone", @driver.SqlValue::Text("555-0002")),
        ("api_token", @driver.SqlValue::Text("tok-u2-secret")),
      ]),
    )
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "User",
      Map([
        ("id", @driver.SqlValue::Text("u20")),
        ("email", @driver.SqlValue::Text("u20@example.com")),
        ("phone", @driver.SqlValue::Text("555-0020")),
        ("api_token", @driver.SqlValue::Text("tok-u20-secret")),
      ]),
    )
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Profile",
      Map([
        ("id", @driver.SqlValue::Text("p2")),
        ("user_id", @driver.SqlValue::Text("u2")),
        ("address", @driver.SqlValue::Text("2 Pine Rd")),
      ]),
    )
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Profile",
      Map([
        ("id", @driver.SqlValue::Text("p20")),
        ("user_id", @driver.SqlValue::Text("u20")),
        ("address", @driver.SqlValue::Text("20 Cedar Ln")),
      ]),
    )

  let erase_rep = controller.erase_subject(
    "User",
    "u2",
    @runtime.PiiErasureMode::Erase,
  )
  assert_true(erase_rep.hook_rows_erased >= 3) // ob_user_all, ob_user_email_only, ob_profile_all

  // Verify ZERO rows for "u2" exist (not even from Delete outbox in trailing before_commit!)
  // AND "u20" + "u10" are 100% intact!
  let after_erase = outbox.list_entries(driver)
  let mut u20_user_rows = 0
  let mut u20_profile_rows = 0
  for e in after_erase {
    let p_str = e.payload.stringify()
    let o_str = match e.old_record {
      Some(oj) => oj.stringify()
      None => ""
    }
    assert_true(e.record_id != "u2")
    assert_true(e.record_id != "p2")
    assert_true(!p_str.contains("u2@example.com"))
    assert_true(!p_str.contains("555-0002"))
    assert_true(!p_str.contains("2 Pine Rd"))
    assert_true(!o_str.contains("u2@example.com"))
    assert_true(!o_str.contains("555-0002"))
    assert_true(!o_str.contains("2 Pine Rd"))
    for sr in e.subject_refs {
      assert_true(sr.subject_id != "u2")
    }
    if e.source_record == "User" && e.record_id == "u20" {
      u20_user_rows = u20_user_rows + 1
    }
    if e.source_record == "Profile" && e.record_id == "p20" {
      u20_profile_rows = u20_profile_rows + 1
    }
  }
  // u20 has 2 User outbox rows (ob_user_all + ob_user_email_only) and 1 Profile outbox row (ob_profile_all)
  assert_eq(u20_user_rows, 2)
  assert_eq(u20_profile_rows, 1)
}

///|
async test "PiiErasureHook Erase & Pseudonymize with prefix-overlapping subjects and same-tx anti-reinsertion on SQLite and real PostgreSQL" {
  let sqlite_drv = @driver.SqliteDriver::open_memory()
  let sqlite_ref : &@driver.DatabaseDriver = sqlite_drv
  run_pii_erasure_and_pseudonymize_suite(sqlite_ref)
  sqlite_ref.close()

  @driver.with_isolated_pg_db("q04_c01_pii", async fn(pg) {
    let pg_ref : &@driver.DatabaseDriver = pg
    run_pii_erasure_and_pseudonymize_suite(pg_ref)
  })
}

///|
async fn run_outbox_savepoint_and_multihop_pii_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  // Part A: BusinessTransactionScope SAVEPOINT rollback leaves zero ghost _Outbox_ rows
  let order_schema = build_outbox_capture_schema()
  let clock = @runtime.ManualClock::new(initial_ms=8000L)
  let outbox = @async_computations.OutboxEngine::new(order_schema, clock~)
  let controller = @runtime.Controller::new(
    order_schema,
    driver,
    @kernel.Cap::mint(),
    clock~,
  )
  outbox.attach(controller)
  controller.register_action("PlaceOrder", async fn(wctx, ictx) {
    let code = ictx.payload.get("code").unwrap()
    let status = ictx.payload.get("status").unwrap()
    let amount = ictx.payload.get("amount").unwrap()
    let secret = ictx.payload.get("secret_key").unwrap()
    let _ = wctx.create_fact(
      "Order",
      Map([
        ("code", code),
        ("status", status),
        ("amount", amount),
        ("secret_key", secret),
      ]),
    )
    match ictx.payload.get("fail_midway") {
      Some(@driver.SqlValue::Bool(true)) =>
        raise @runtime.RuntimeError::ActionFailed(
          interaction="PlaceOrder",
          message="savepoint rollback failure",
        )
      _ => ()
    }
  })
  controller.register_action("Ping", fn(_wctx, _ictx) { () })
  controller.setup()

  let bt_opts = @runtime.BusinessTransactionOptions::new(
    name="bt_outbox_sp",
    on_dispatch_error=@runtime.BusinessTransactionOnDispatchError::Continue,
  )
  let _ = controller.run_in_business_transaction(bt_opts, async fn(bt) {
    let _ = bt.dispatch(
      "PlaceOrder",
      @runtime.InteractionContext::new(
        user_id=Some("bt-user"),
        payload=Map([
          ("code", @driver.SqlValue::Text("BT-OK-1")),
          ("status", @driver.SqlValue::Text("paid")),
          ("amount", @driver.SqlValue::Int(10L)),
          ("secret_key", @driver.SqlValue::Text("sk_bt_1")),
        ]),
      ),
    )
    // Dispatch 2 fails midway -> rolled back to SAVEPOINT
    try {
      let _ = bt.dispatch(
        "PlaceOrder",
        @runtime.InteractionContext::new(
          user_id=Some("bt-user"),
          payload=Map([
            ("code", @driver.SqlValue::Text("BT-FAIL-SP")),
            ("status", @driver.SqlValue::Text("paid")),
            ("amount", @driver.SqlValue::Int(20L)),
            ("secret_key", @driver.SqlValue::Text("sk_bt_fail")),
            ("fail_midway", @driver.SqlValue::Bool(true)),
          ]),
        ),
      )
    } catch {
      _ => ()
    }
    let _ = bt.dispatch(
      "PlaceOrder",
      @runtime.InteractionContext::new(
        user_id=Some("bt-user"),
        payload=Map([
          ("code", @driver.SqlValue::Text("BT-OK-2")),
          ("status", @driver.SqlValue::Text("paid")),
          ("amount", @driver.SqlValue::Int(30L)),
          ("secret_key", @driver.SqlValue::Text("sk_bt_2")),
        ]),
      ),
    )
  })

  let paid_rows = outbox.list_entries(driver, topic=Some("orders.paid"))
  assert_eq(paid_rows.length(), 2)
  assert_eq(json_obj_get_string(paid_rows[0].payload, "code"), Some("BT-OK-1"))
  assert_eq(json_obj_get_string(paid_rows[1].payload, "code"), Some("BT-OK-2"))
  for e in outbox.list_entries(driver) {
    assert_true(!e.payload.stringify().contains("BT-FAIL-SP"))
    assert_true(!e.payload.stringify().contains("sk_bt_"))
  }
}

///|
async fn run_multihop_pii_outbox_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let author = @core.Entity::new("Author", properties=[
    @core.Property::string(
      "email",
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="Author",
        subject_key_path="id",
      ),
    ),
  ])
  let post = @core.Entity::new("Post", properties=[
    @core.Property::string("title"),
  ])
  let comment = @core.Entity::new("Comment", properties=[
    @core.Property::string(
      "body",
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="Author",
        subject_key_path="post.author.id",
      ),
    ),
  ])
  let post_author = @core.Relation::new(
    name=Some("PostAuthor"),
    source="Post",
    source_property="author",
    target="Author",
    target_property="posts",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let comment_post = @core.Relation::new(
    name=Some("CommentPost"),
    source="Comment",
    source_property="post",
    target="Post",
    target_property="comments",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let mod = @core.SchemaModule::new(
    "multihop_pii",
    entities=[author, post, comment],
    relations=[post_author, comment_post],
    outboxes=[
      @core.OutboxSpec::new(
        name="ob_comment_all",
        topic="comments.audit",
        source_record="Comment",
        mutation_types=[@core.MutationEventKind::Any],
        include_old_record=true,
      ),
    ],
  )
  let schema = @core.Schema::compile([mod])
  let clock = @runtime.ManualClock::new(initial_ms=9000L)
  let outbox = @async_computations.OutboxEngine::new(schema, clock~)
  let controller = @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    clock~,
  )
  outbox.attach(controller)
  controller.setup()

  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Author",
      Map([
        ("id", @driver.SqlValue::Text("a1")),
        ("email", @driver.SqlValue::Text("a1@example.com")),
      ]),
    )
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Author",
      Map([
        ("id", @driver.SqlValue::Text("a10")),
        ("email", @driver.SqlValue::Text("a10@example.com")),
      ]),
    )
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Post",
      Map([
        ("id", @driver.SqlValue::Text("post1")),
        ("title", @driver.SqlValue::Text("p1")),
        ("author", @driver.SqlValue::Text("a1")),
      ]),
    )
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Post",
      Map([
        ("id", @driver.SqlValue::Text("post10")),
        ("title", @driver.SqlValue::Text("p10")),
        ("author", @driver.SqlValue::Text("a10")),
      ]),
    )
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Comment",
      Map([
        ("id", @driver.SqlValue::Text("c1")),
        ("post", @driver.SqlValue::Text("post1")),
        ("body", @driver.SqlValue::Text("private-comment-of-a1")),
      ]),
    )
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Comment",
      Map([
        ("id", @driver.SqlValue::Text("c10")),
        ("post", @driver.SqlValue::Text("post10")),
        ("body", @driver.SqlValue::Text("private-comment-of-a10")),
      ]),
    )

  let pre_rows = outbox.list_entries(driver, topic=Some("comments.audit"))
  assert_eq(pre_rows.length(), 2)
  assert_eq(pre_rows[0].subject_refs.length(), 1)
  assert_eq(pre_rows[0].subject_refs[0].subject_id, "a1")
  assert_eq(pre_rows[1].subject_refs[0].subject_id, "a10")

  // Erase Author "a1": deletes Comment("c1") and Author("a1"), erases c1 outbox,
  // and MUST NOT re-insert c1's Delete outbox with raw body in trailing before_commit!
  let rep = controller.erase_subject(
    "Author",
    "a1",
    @runtime.PiiErasureMode::Erase,
  )
  assert_eq(rep.hook_rows_erased, 1)
  let remaining = outbox.list_entries(driver, topic=Some("comments.audit"))
  assert_eq(remaining.length(), 1)
  assert_eq(remaining[0].record_id, "c10")
  assert_eq(
    json_obj_get_string(remaining[0].payload, "body"),
    Some("private-comment-of-a10"),
  )
}

///|
async test "BusinessTransaction SAVEPOINT rollback and multi-hop PII subject_key_path erasure on SQLite and real PostgreSQL" {
  let sqlite_drv1 = @driver.SqliteDriver::open_memory()
  let s1 : &@driver.DatabaseDriver = sqlite_drv1
  run_outbox_savepoint_and_multihop_pii_suite(s1)
  s1.close()

  let sqlite_drv2 = @driver.SqliteDriver::open_memory()
  let s2 : &@driver.DatabaseDriver = sqlite_drv2
  run_multihop_pii_outbox_suite(s2)
  s2.close()

  @driver.with_isolated_pg_db("q04_c01_adv1", async fn(pg) {
    let p : &@driver.DatabaseDriver = pg
    run_outbox_savepoint_and_multihop_pii_suite(p)
  })
  @driver.with_isolated_pg_db("q04_c01_adv2", async fn(pg) {
    let p : &@driver.DatabaseDriver = pg
    run_multihop_pii_outbox_suite(p)
  })
}
