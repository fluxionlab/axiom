///|
priv struct RecordingAsyncHook {
  mut setup_calls : Int32
  propagated_events : Array[(String, @core.MutationEventKind, String)]
}

///|
impl @runtime.AsyncTaskLifecycleHook for RecordingAsyncHook with fn on_setup(
  self,
  _storage,
  _driver,
) {
  self.setup_calls = self.setup_calls + 1
}

///|
impl @runtime.AsyncTaskLifecycleHook for RecordingAsyncHook with fn should_skip_setup_init(
  _self,
  _comp_id,
  _target,
) {
  false
}

///|
impl @runtime.AsyncTaskLifecycleHook for RecordingAsyncHook with fn on_sync_output_produced(
  _self,
  _tx,
  _comp_id,
  _target,
  _host_id,
) {
  ()
}

///|
impl @runtime.AsyncTaskLifecycleHook for RecordingAsyncHook with fn on_async_scheduled(
  _self,
  _tx,
  _comp_id,
  _target,
  _host_id,
  _payload,
) {
  ()
}

///|
impl @runtime.AsyncTaskLifecycleHook for RecordingAsyncHook with fn on_mutations_propagated(
  self,
  _tx,
  events,
) {
  for ev in events {
    self.propagated_events.push((ev.record_name, ev.kind, ev.record_id))
  }
}

///|
async test "AsyncTaskLifecycleHook receives on_mutations_propagated even with zero computation handles across fact, storage-tx, BT, and retention paths" {
  let driver = @driver.SqliteDriver::open_memory()
  let clock = @runtime.ManualClock::new(initial_ms=1000L)
  let log_entity = @core.Entity::new(
    "AuditLog",
    properties=[
      @core.Property::string("msg", nullable=false),
      @core.Property::int("ts", nullable=false),
    ],
    retention=Some(
      @core.EntityRetention::Ttl(
        partition_by=[],
        ttl=@core.RetentionTtl::new(timestamp_property="ts", max_age_ms=500L),
      ),
    ),
  )
  let schema = @core.Schema::new(entities=[log_entity])
  let controller = @runtime.Controller::new(schema, driver, clock~)
  let hook : RecordingAsyncHook = { setup_calls: 0, propagated_events: [], }
  controller.register_async_hook(hook)
  controller.setup()
  assert_eq(hook.setup_calls, 1)

  // 1. Direct create_fact + delete_fact with 0 computation handles
  let f1 : Map[String, @driver.SqlValue] = Map([])
  f1.set("msg", @driver.SqlValue::Text("a"))
  f1.set("ts", @driver.SqlValue::Int(1000L))
  let r1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("AuditLog", f1)
  let r1_id = r1.id().unwrap()
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "AuditLog",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(r1_id)),
    )

  // 2. StorageTransactionScope::create_fact with 0 computation handles
  let r2_id : String = controller.run_in_storage_transaction(async fn(stx) {
    let f2 : Map[String, @driver.SqlValue] = Map([])
    f2.set("msg", @driver.SqlValue::Text("b"))
    f2.set("ts", @driver.SqlValue::Int(1000L))
    let rec = stx.create_fact("AuditLog", f2)
    rec.id().unwrap()
  })

  // 3. BusinessTransactionScope::create_fact + delete_fact
  let _ = controller.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(name="bt_empty_handles"),
    async fn(bt) {
      let f3 : Map[String, @driver.SqlValue] = Map([])
      f3.set("msg", @driver.SqlValue::Text("c"))
      f3.set("ts", @driver.SqlValue::Int(1000L))
      let r3 = bt.create_fact("AuditLog", f3)
      let _ = bt.delete_fact(
        "AuditLog",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(r3.id().unwrap())),
      )
      ()
    },
  )

  // 4. Entity retention TTL delete expires r2
  clock.advance(1000L)
  let ret_report = controller.maintain_entity_retention()
  assert_eq(ret_report.removed, 1)

  // Verify hook observed Create & Delete events across all paths despite 0 computation handles
  let mut saw_r1_del = false
  let mut saw_r2_create = false
  let mut saw_r2_del = false
  for item in hook.propagated_events {
    if item.0 == "AuditLog" &&
      item.1 == @core.MutationEventKind::Delete &&
      item.2 == r1_id {
      saw_r1_del = true
    }
    if item.0 == "AuditLog" &&
      item.1 == @core.MutationEventKind::Create &&
      item.2 == r2_id {
      saw_r2_create = true
    }
    if item.0 == "AuditLog" &&
      item.1 == @core.MutationEventKind::Delete &&
      item.2 == r2_id {
      saw_r2_del = true
    }
  }
  assert_true(saw_r1_del)
  assert_true(saw_r2_create)
  assert_true(saw_r2_del)
  @driver.DatabaseDriver::close(driver)
}
