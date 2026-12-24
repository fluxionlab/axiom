///|
/// Schema for atomic writes performed by interaction handlers dispatched inside a
/// business transaction: an Outbox-observed ledger task, and a blind task whose plan
/// does not need a full old-record snapshot. Each interaction replays one fixed write
/// sequence.
fn build_atomic_baseline_dispatch_schema() -> @core.Schema raise @core.SchemaError {
  let ledger_task = @core.Entity::new("AtomicLedgerTask", properties=[
    @core.Property::string("status"),
    @core.Property::int("balance"),
    @core.Property::int("fence"),
    @core.Property::int("due_at"),
    @core.Property::boolean(
      "expired",
      default_value=Some(@core.DefaultValueSpec::literal(Json::boolean(false))),
    ),
    @core.Property::string("note"),
  ])
  let blind_task = @core.Entity::new("AtomicBlindTask", properties=[
    @core.Property::string("status"),
    @core.Property::int("fence"),
    @core.Property::int("due_at"),
    @core.Property::boolean(
      "expired",
      default_value=Some(@core.DefaultValueSpec::literal(Json::boolean(false))),
    ),
    @core.Property::string("note"),
  ])
  let string_item = fn(name : String) {
    @core.PayloadItem::new(
      name,
      @core.PayloadItemType::Scalar(@core.ScalarType::String),
      required=true,
    )
  }
  let int_item = fn(name : String) {
    @core.PayloadItem::new(
      name,
      @core.PayloadItemType::Scalar(@core.ScalarType::Int),
      required=true,
    )
  }
  let ledger_sequence = @core.Interaction::new(
    name="AtomicLedgerSequence",
    action=@core.Action::new("ledger_sequence", kind=@core.ActionKind::Update),
    payload=Some(
      @core.Payload::new([string_item("task_id"), string_item("blind_id")]),
    ),
    visibility=@core.InteractionVisibility::Public,
  )
  let blind_cas_and_update = @core.Interaction::new(
    name="AtomicBlindCasAndUpdate",
    action=@core.Action::new("blind_cas_update", kind=@core.ActionKind::Update),
    payload=Some(
      @core.Payload::new([
        string_item("blind_id"),
        int_item("expected_fence"),
        int_item("next_fence"),
        string_item("note"),
      ]),
    ),
    visibility=@core.InteractionVisibility::Public,
  )
  let blind_inc_and_update = @core.Interaction::new(
    name="AtomicBlindIncAndUpdate",
    action=@core.Action::new("blind_inc_update", kind=@core.ActionKind::Update),
    payload=Some(
      @core.Payload::new([
        string_item("blind_id"),
        int_item("delta"),
        string_item("note"),
      ]),
    ),
    visibility=@core.InteractionVisibility::Public,
  )
  let ob_ledger = @core.OutboxSpec::new(
    name="ob_atomic_ledger_upd",
    topic="atomic.ledger.updated",
    source_record="AtomicLedgerTask",
    mutation_types=[@core.MutationEventKind::Update],
    include_old_record=true,
  )
  let st_ledger = @core.ScheduledTriggerSpec::new(
    name="st_atomic_ledger_due",
    host_entity="AtomicLedgerTask",
    due_at_property="due_at",
    fence_property=Some("fence"),
    match_exp=Some(
      @core.BoolExp::atom("status", @core.MatchOp::eq(Json::string("active"))),
    ),
    on_due_patches=[
      @core.FieldPatchSpec::new(
        property="expired",
        expr=@core.FieldPatchExpr::literal(Json::boolean(true)),
      ),
    ],
  )
  let st_blind = @core.ScheduledTriggerSpec::new(
    name="st_atomic_blind_due",
    host_entity="AtomicBlindTask",
    due_at_property="due_at",
    fence_property=Some("fence"),
    match_exp=Some(
      @core.BoolExp::atom("status", @core.MatchOp::eq(Json::string("active"))),
    ),
    on_due_patches=[
      @core.FieldPatchSpec::new(
        property="expired",
        expr=@core.FieldPatchExpr::literal(Json::boolean(true)),
      ),
    ],
  )
  @core.Schema::compile([
    @core.SchemaModule::new(
      "atomic_baseline_dispatch_mod",
      entities=[ledger_task, blind_task],
      interactions=[ledger_sequence, blind_cas_and_update, blind_inc_and_update],
      outboxes=[ob_ledger],
      scheduled_triggers=[st_ledger, st_blind],
    ),
  ])
}

///|
async fn run_atomic_baseline_dispatch_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let schema = build_atomic_baseline_dispatch_schema()
  assert_eq(
    schema.plan().find_record_plan("AtomicBlindTask").unwrap().requires_full_old_record_snapshot,
    false,
  )
  let clock = @runtime.ManualClock::new(initial_ms=1700000000000L)
  let ctrl = @runtime.Controller::new(schema, driver, clock~)
  let outbox = @async_computations.OutboxEngine::new(schema, clock~)
  let sched_eng = @async_computations.ScheduledTriggerEngine::new(
    schema,
    clock~,
  )
  outbox.attach(ctrl)
  sched_eng.attach(ctrl)
  // Compare-and-set results observed by the handlers, in dispatch order.
  let cas_results : Array[Bool] = []

  ctrl.register_action("AtomicLedgerSequence", async fn(wctx, ictx) {
    let tid = ictx.payload.get("task_id").unwrap().as_text().unwrap()
    let bid = ictx.payload.get("blind_id").unwrap().as_text().unwrap()
    let _ = wctx.atomic_increment(
      @storage.AtomicTarget::RecordField(
        entity="AtomicLedgerTask",
        record_id=tid,
        property="balance",
      ),
      @driver.SqlValue::Int(75L),
    )
    let cas_ok = wctx.atomic_compare_and_set(
      @storage.AtomicTarget::RecordField(
        entity="AtomicLedgerTask",
        record_id=tid,
        property="fence",
      ),
      @driver.SqlValue::Int(10L),
      @driver.SqlValue::Int(11L),
    )
    cas_results.push(cas_ok)
    let _ = wctx.update_fact(
      "AtomicLedgerTask",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tid)),
      Map([("note", @driver.SqlValue::Text("bt_step_1"))]),
    )
    // The second update in the same transaction sees the post-bt_step_1 row
    let _ = wctx.update_fact(
      "AtomicLedgerTask",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tid)),
      Map([("note", @driver.SqlValue::Text("bt_step_2"))]),
    )
    let _ = wctx.atomic_increment(
      @storage.AtomicTarget::RecordField(
        entity="AtomicBlindTask",
        record_id=bid,
        property="fence",
      ),
      @driver.SqlValue::Int(2L),
    )
    let _ = wctx.update_fact(
      "AtomicBlindTask",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(bid)),
      Map([("note", @driver.SqlValue::Text("bt_blind_step_1"))]),
    )
  })

  ctrl.register_action("AtomicBlindCasAndUpdate", async fn(wctx, ictx) {
    let bid = ictx.payload.get("blind_id").unwrap().as_text().unwrap()
    let ok = wctx.atomic_compare_and_set(
      @storage.AtomicTarget::RecordField(
        entity="AtomicBlindTask",
        record_id=bid,
        property="fence",
      ),
      ictx.payload.get("expected_fence").unwrap(),
      ictx.payload.get("next_fence").unwrap(),
    )
    cas_results.push(ok)
    let _ = wctx.update_fact(
      "AtomicBlindTask",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(bid)),
      Map([("note", ictx.payload.get("note").unwrap())]),
    )
  })

  ctrl.register_action("AtomicBlindIncAndUpdate", async fn(wctx, ictx) {
    let bid = ictx.payload.get("blind_id").unwrap().as_text().unwrap()
    let _ = wctx.atomic_increment(
      @storage.AtomicTarget::RecordField(
        entity="AtomicBlindTask",
        record_id=bid,
        property="fence",
      ),
      ictx.payload.get("delta").unwrap(),
    )
    let note = ictx.payload.get("note").unwrap()
    if note != @driver.SqlValue::Text("") {
      let _ = wctx.update_fact(
        "AtomicBlindTask",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(bid)),
        Map([("note", note)]),
      )
    }
  })

  ctrl.setup()

  // `Controller::dispatch` runs each of these interactions at `ReadCommitted` (the
  // schema declares no binding that needs `Serializable`), so the default business
  // transaction isolation does not weaken the dispatches below.
  // 1. Atomic increment + compare-and-set + 2x update on AtomicLedgerTask, plus an
  //    atomic increment + update on AtomicBlindTask, in one dispatched interaction.
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "AtomicLedgerTask",
      Map([
        ("id", @driver.SqlValue::Text("bt_t1")),
        ("status", @driver.SqlValue::Text("active")),
        ("balance", @driver.SqlValue::Int(200L)),
        ("fence", @driver.SqlValue::Int(10L)),
        ("due_at", @driver.SqlValue::Int(1700000010000L)),
        ("note", @driver.SqlValue::Text("bt_init")),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "AtomicBlindTask",
      Map([
        ("id", @driver.SqlValue::Text("bt_b1")),
        ("status", @driver.SqlValue::Text("active")),
        ("fence", @driver.SqlValue::Int(10L)),
        ("due_at", @driver.SqlValue::Int(1700000010000L)),
        ("note", @driver.SqlValue::Text("bt_blind_init")),
      ]),
    )

  let _ : @runtime.BusinessTransactionResult[Unit] = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(name="bt_atomic_baseline"),
    async fn(bt) {
      let res = bt.dispatch(
        "AtomicLedgerSequence",
        @runtime.InteractionContext::new(
          payload=Map([
            ("task_id", @driver.SqlValue::Text("bt_t1")),
            ("blind_id", @driver.SqlValue::Text("bt_b1")),
          ]),
        ),
      )
      assert_true(res.error is None)
    },
  )
  assert_eq(cas_results, [true])

  let bt_ob_entries = outbox
    .list_entries(driver, topic=Some("atomic.ledger.updated"))
    .filter(fn(e) { e.record_id == "bt_t1" })
  // One for each write, with the row before and after that write.
  let rows = [
    (200L, 10L, "bt_init"),
    (275L, 10L, "bt_init"),
    (275L, 11L, "bt_init"),
    (275L, 11L, "bt_step_1"),
    (275L, 11L, "bt_step_2"),
  ]
  assert_eq(bt_ob_entries.length(), 4)
  for i, entry in bt_ob_entries {
    for
      shown in [
        (entry.old_record.unwrap(), rows[i]),
        (entry.payload, rows[i + 1]),
      ] {
      let (json, (balance, fence, note)) = shown
      assert_eq(read_json_int(json, "balance"), Some(balance))
      assert_eq(read_json_int(json, "fence"), Some(fence))
      assert_eq(read_json_str(json, "note"), Some(note))
    }
  }

  assert_eq(
    sched_eng
    .find_trigger_by_key(driver, "spec:st_atomic_ledger_due:bt_t1")
    .unwrap().generation_fence,
    11L,
  )
  assert_eq(
    sched_eng
    .find_trigger_by_key(driver, "spec:st_atomic_blind_due:bt_b1")
    .unwrap().generation_fence,
    12L,
  )

  // 2. Fired trigger re-arm on AtomicBlindTask (requires_full_old_record_snapshot == false):
  //    Drain to Fired -> failed CAS + update(note) keeps Fired -> successful atomic increment(fence) + update(note) re-arms to Pending!
  clock.advance(20000L)
  let drained = sched_eng.drain_due_triggers(ctrl)
  assert_true(drained.length() > 0)
  let fired_blind = sched_eng
    .find_trigger_by_key(driver, "spec:st_atomic_blind_due:bt_b1")
    .unwrap()
  assert_eq(
    fired_blind.status,
    @async_computations.ScheduledTriggerStatus::Fired,
  )

  // Failed CAS + unrelated note update must NOT spuriously resurrect a Fired trigger
  let _ : @runtime.BusinessTransactionResult[Unit] = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(name="bt_blind_failed_cas"),
    async fn(bt) {
      let res = bt.dispatch(
        "AtomicBlindCasAndUpdate",
        @runtime.InteractionContext::new(
          payload=Map([
            ("blind_id", @driver.SqlValue::Text("bt_b1")),
            ("expected_fence", @driver.SqlValue::Int(999L)),
            ("next_fence", @driver.SqlValue::Int(1000L)),
            ("note", @driver.SqlValue::Text("still_fired")),
          ]),
        ),
      )
      assert_true(res.error is None)
    },
  )
  assert_eq(cas_results, [true, false])
  assert_eq(
    sched_eng
    .find_trigger_by_key(driver, "spec:st_atomic_blind_due:bt_b1")
    .unwrap().status,
    @async_computations.ScheduledTriggerStatus::Fired,
  )

  // Successful atomic increment(fence) + unrelated note update MUST re-arm Fired -> Pending!
  let _ : @runtime.BusinessTransactionResult[Unit] = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(name="bt_blind_rearm_fired"),
    async fn(bt) {
      let res = bt.dispatch(
        "AtomicBlindIncAndUpdate",
        @runtime.InteractionContext::new(
          payload=Map([
            ("blind_id", @driver.SqlValue::Text("bt_b1")),
            ("delta", @driver.SqlValue::Int(1L)),
            ("note", @driver.SqlValue::Text("rearmed_now")),
          ]),
        ),
      )
      assert_true(res.error is None)
    },
  )
  let rearmed_blind = sched_eng
    .find_trigger_by_key(driver, "spec:st_atomic_blind_due:bt_b1")
    .unwrap()
  assert_eq(
    rearmed_blind.status,
    @async_computations.ScheduledTriggerStatus::Pending,
  )
  assert_eq(rearmed_blind.generation_fence, 13L)

  // 3. And so MUST an atomic increment(fence) that no update of the row follows.
  let _ = sched_eng.drain_due_triggers(ctrl)
  let blind = async fn() {
    let trigger = sched_eng
      .find_trigger_by_key(driver, "spec:st_atomic_blind_due:bt_b1")
      .unwrap()
    (@debug.to_string(trigger.status), trigger.generation_fence)
  }
  assert_eq(blind(), ("Fired", 13L))
  let _ : @runtime.BusinessTransactionResult[Unit] = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(name="bt_blind_rearm_alone"),
    async fn(bt) {
      let res = bt.dispatch(
        "AtomicBlindIncAndUpdate",
        @runtime.InteractionContext::new(
          payload=Map([
            ("blind_id", @driver.SqlValue::Text("bt_b1")),
            ("delta", @driver.SqlValue::Int(1L)),
            ("note", @driver.SqlValue::Text("")),
          ]),
        ),
      )
      assert_true(res.error is None)
    },
  )
  assert_eq(blind(), ("Pending", 14L))
}

///|
async test "Atomic writes followed by updates in an interaction dispatched inside a business transaction each carry their own old_record to Outbox and re-arm scheduled triggers (SQLite + PostgreSQL)" {
  let sqlite = @driver.SqliteDriver::open_memory()
  let sqlite_drv : &@driver.DatabaseDriver = sqlite
  run_atomic_baseline_dispatch_suite(sqlite_drv)
  sqlite_drv.close()

  let _ : Unit = @driver.with_isolated_pg_db("atomic_baseline_bt_dispatch", async fn(
    pg,
  ) {
    let pg_drv : &@driver.DatabaseDriver = pg
    run_atomic_baseline_dispatch_suite(pg_drv)
  })
}
