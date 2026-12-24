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
async test "AsyncTaskLifecycleHook receives on_mutations_propagated even with zero computation handles across fact, dispatch, BT, and retention paths" {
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
  let write_log = @core.Interaction::new(
    name="WriteLog",
    action=@core.Action::new("writeLog", kind=@core.ActionKind::Create),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "msg",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
      ]),
    ),
  )
  let drop_log = @core.Interaction::new(
    name="DropLog",
    action=@core.Action::new("dropLog", kind=@core.ActionKind::Delete),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "log_id",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
      ]),
    ),
  )
  let schema = @core.Schema::new(entities=[log_entity], interactions=[
    write_log, drop_log,
  ])
  let controller = @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    clock~,
  )
  let hook : RecordingAsyncHook = { setup_calls: 0, propagated_events: [], }
  controller.register_async_hook(hook)
  let last_written : Ref[String] = Ref("")
  controller.register_action("WriteLog", async fn(wctx, ictx) {
    let rec = wctx.create_fact(
      "AuditLog",
      Map([
        ("msg", ictx.payload.get("msg").unwrap()),
        ("ts", @driver.SqlValue::Int(1000L)),
      ]),
    )
    last_written.val = rec.id().unwrap()
  })
  controller.register_action("DropLog", async fn(wctx, ictx) {
    let _ = wctx.delete_fact(
      "AuditLog",
      @storage.MatchExp::Eq("id", ictx.payload.get("log_id").unwrap()),
    )
  })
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

  // 2. A dispatch of its own with 0 computation handles
  let _ = controller.dispatch(
    "WriteLog",
    @runtime.InteractionContext::new(
      payload=Map([("msg", @driver.SqlValue::Text("b"))]),
    ),
  )
  let r2_id = last_written.val

  // 3. Dispatches inside a business transaction: create + delete
  let _ = controller.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(name="bt_empty_handles"),
    async fn(bt) {
      let _ = bt.dispatch(
        "WriteLog",
        @runtime.InteractionContext::new(
          payload=Map([("msg", @driver.SqlValue::Text("c"))]),
        ),
      )
      let _ = bt.dispatch(
        "DropLog",
        @runtime.InteractionContext::new(
          payload=Map([("log_id", @driver.SqlValue::Text(last_written.val))]),
        ),
      )
      ()
    },
  )
  let r3_id = last_written.val

  // 4. Entity retention TTL delete expires r2
  clock.advance(1000L)
  let ret_report = controller.maintain_entity_retention()
  assert_eq(ret_report.removed, 1)

  // Verify hook observed Create & Delete events across all paths despite 0 computation handles
  let mut saw_r1_del = false
  let mut saw_r2_create = false
  let mut saw_r2_del = false
  let mut saw_r3_create = false
  let mut saw_r3_del = false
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
    if item.0 == "AuditLog" &&
      item.1 == @core.MutationEventKind::Create &&
      item.2 == r3_id {
      saw_r3_create = true
    }
    if item.0 == "AuditLog" &&
      item.1 == @core.MutationEventKind::Delete &&
      item.2 == r3_id {
      saw_r3_del = true
    }
  }
  assert_true(saw_r1_del)
  assert_true(saw_r2_create)
  assert_true(saw_r2_del)
  assert_true(saw_r3_create)
  assert_true(saw_r3_del)
  @driver.DatabaseDriver::close(driver)
}
