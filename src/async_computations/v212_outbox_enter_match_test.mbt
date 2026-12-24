///|
/// Runtime end-to-end contract tests for `OutboxSpec.trigger_on_enter_match` across
/// SQLite and isolated PostgreSQL (`127.0.0.1:55439`), verifying:
/// 1. Direct updates with composite multi-column `match_exp` under `PlanDriven`
///    (`BlindSetUpdate` & `MinimalColumnProjection`), `Create`, `Update`, `Delete`,
///    self-write idempotence, and leave/re-enter rising-edge transitions.
/// 2. `@pii` host entity settled via `ExternalProcessSpec::settle_external_process`
///    (without `interaction_name`) -> strictly 1 rising-edge enqueue, followed by
///    unrelated column updates and `Controller::erase_subject(..., Pseudonymize("ANON"))`
///    -> strictly 0 duplicate rising-edge enqueues while coexisting default CDC Outbox
///    (`trigger_on_enter_match = false`) continues receiving sanitized updates.

///|
fn count_outbox_entries_for_spec(
  entries : Array[@async_computations.OutboxEntry],
  outbox_name : String,
) -> Int32 {
  let mut n = 0
  for e in entries {
    if e.spec_name == outbox_name {
      n = n + 1
    }
  }
  n
}

///|
async fn run_v212_direct_composite_enter_match_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let task_entity = @core.Entity::new("OrderTask", properties=[
    @core.Property::string("status"),
    @core.Property::string("tier"),
    @core.Property::string("note", nullable=true),
  ])
  let match_ready_pro = @core.BoolExp::and_(
    @core.BoolExp::atom("status", @core.MatchOp::eq(Json::string("ready"))),
    @core.BoolExp::atom("tier", @core.MatchOp::eq(Json::string("pro"))),
  )
  let ob_edge = @core.OutboxSpec::new(
    name="ob_task_ready_edge",
    topic="tasks.ready.edge",
    source_record="OrderTask",
    mutation_types=[@core.MutationEventKind::Any],
    match_exp=Some(match_ready_pro),
    payload_fields=["status", "tier", "note"],
    trigger_on_enter_match=true,
  )
  let ob_cdc = @core.OutboxSpec::new(
    name="ob_task_ready_cdc",
    topic="tasks.ready.cdc",
    source_record="OrderTask",
    mutation_types=[@core.MutationEventKind::Any],
    match_exp=Some(match_ready_pro),
    payload_fields=["status", "tier", "note"],
    trigger_on_enter_match=false,
  )
  let schema = @core.Schema::compile([
    @core.SchemaModule::new("m_v212_direct", entities=[task_entity], outboxes=[
      ob_edge, ob_cdc,
    ]),
  ])
  // Verify Pass 3 compiled column-precise live_old_columns
  let rp = schema.plan().find_record_plan("OrderTask").unwrap()
  assert_true(rp.live_old_columns.contains("status"))
  assert_true(rp.live_old_columns.contains("tier"))
  assert_false(rp.requires_full_old_record_snapshot)

  let clock = @runtime.ManualClock::new(initial_ms=1000L)
  let controller = @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    clock~,
  )
  let outbox = @async_computations.OutboxEngine::new(schema, clock~)
  outbox.attach(controller)
  controller.setup()

  // 1. Create non-matching row -> 0 entries in both
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "OrderTask",
      Map([
        ("id", @driver.SqlValue::Text("t1")),
        ("status", @driver.SqlValue::Text("draft")),
        ("tier", @driver.SqlValue::Text("pro")),
        ("note", @driver.SqlValue::Text("n1")),
      ]),
    )
  let entries_1 = outbox.list_entries(driver)
  assert_eq(count_outbox_entries_for_spec(entries_1, "ob_task_ready_edge"), 0)
  assert_eq(count_outbox_entries_for_spec(entries_1, "ob_task_ready_cdc"), 0)

  // 2. Create already-matching row -> 1 entry in both
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "OrderTask",
      Map([
        ("id", @driver.SqlValue::Text("t2")),
        ("status", @driver.SqlValue::Text("ready")),
        ("tier", @driver.SqlValue::Text("pro")),
        ("note", @driver.SqlValue::Text("n2")),
      ]),
    )
  let entries_2 = outbox.list_entries(driver)
  assert_eq(count_outbox_entries_for_spec(entries_2, "ob_task_ready_edge"), 1)
  assert_eq(count_outbox_entries_for_spec(entries_2, "ob_task_ready_cdc"), 1)

  // 3. Update unrelated column on matching row `t2` (BlindSetUpdate under PlanDriven)
  //    -> rising-edge stays 1 (0 duplicate); default CDC increments to 2
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "OrderTask",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("t2")),
      Map([("note", @driver.SqlValue::Text("n2-unrelated"))]),
    )
  let entries_3 = outbox.list_entries(driver)
  assert_eq(count_outbox_entries_for_spec(entries_3, "ob_task_ready_edge"), 1)
  assert_eq(count_outbox_entries_for_spec(entries_3, "ob_task_ready_cdc"), 2)

  // 4. Update ONLY `status` on `t1` (tier="pro" is untouched in patch -> MinimalColumnProjection
  //    must still load `tier` in old_record!) -> enters match set -> rising-edge +1 (total 2)
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "OrderTask",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("t1")),
      Map([("status", @driver.SqlValue::Text("ready"))]),
    )
  let entries_4 = outbox.list_entries(driver)
  assert_eq(count_outbox_entries_for_spec(entries_4, "ob_task_ready_edge"), 2)
  assert_eq(count_outbox_entries_for_spec(entries_4, "ob_task_ready_cdc"), 3)

  // 5. Self-write same matching state on `t1` (touches `status` -> MinimalColumnProjection loads old)
  //    -> old already matches -> rising-edge stays 2 (0 duplicate); CDC increments to 4
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "OrderTask",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("t1")),
      Map([
        ("status", @driver.SqlValue::Text("ready")),
        ("note", @driver.SqlValue::Text("n1-same")),
      ]),
    )
  let entries_5 = outbox.list_entries(driver)
  assert_eq(count_outbox_entries_for_spec(entries_5, "ob_task_ready_edge"), 2)
  assert_eq(count_outbox_entries_for_spec(entries_5, "ob_task_ready_cdc"), 4)

  // 6. Leave match set (`status="paused"`) -> 0 new entries; re-enter (`status="ready"`) -> +1 rising-edge
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "OrderTask",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("t1")),
      Map([("status", @driver.SqlValue::Text("paused"))]),
    )
  let entries_6a = outbox.list_entries(driver)
  assert_eq(count_outbox_entries_for_spec(entries_6a, "ob_task_ready_edge"), 2)
  assert_eq(count_outbox_entries_for_spec(entries_6a, "ob_task_ready_cdc"), 4)

  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "OrderTask",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("t1")),
      Map([("status", @driver.SqlValue::Text("ready"))]),
    )
  let entries_6b = outbox.list_entries(driver)
  assert_eq(count_outbox_entries_for_spec(entries_6b, "ob_task_ready_edge"), 3)
  assert_eq(count_outbox_entries_for_spec(entries_6b, "ob_task_ready_cdc"), 5)

  // 7. Delete matching row `t2` -> rising-edge skips Delete (stays 3); CDC enqueues Delete (6)
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "OrderTask",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("t2")),
    )
  let entries_7 = outbox.list_entries(driver)
  assert_eq(count_outbox_entries_for_spec(entries_7, "ob_task_ready_edge"), 3)
  assert_eq(count_outbox_entries_for_spec(entries_7, "ob_task_ready_cdc"), 6)
}

///|
async fn run_v212_ep_settle_and_pii_pseudonymize_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let customer = @core.Entity::new("Customer", properties=[
    @core.Property::string(
      "email",
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="Customer",
        subject_key_path="id",
      ),
    ),
  ])
  let task = @core.Entity::new("MediaTask", properties=[
    @core.Property::string("customer_id"),
    @core.Property::string(
      "customer_email",
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="Customer",
        subject_key_path="customer_id",
      ),
    ),
    @core.Property::string(
      "status",
      default_value=Some(
        @core.DefaultValueSpec::literal(Json::string("queued")),
      ),
    ),
    @core.Property::int(
      "attempt_fence",
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
    ),
    @core.Property::string("output_url", nullable=true),
    @core.Property::string("note", nullable=true),
  ])

  let ep_spec = @core.ExternalProcessSpec::new(
    name="proc_media_task",
    host_entity="MediaTask",
    attempt_fence_property="attempt_fence",
    outbox_topic="media.dispatch",
    state_property=Some("status"),
    trigger_state=Some("queued"),
    input_projection=["customer_id", "note"],
    on_completed=[
      @core.FieldPatchSpec::new(
        property="status",
        expr=@core.FieldPatchExpr::literal(Json::string("completed")),
      ),
      @core.FieldPatchSpec::new(
        property="output_url",
        expr=@core.FieldPatchExpr::OutcomePath("url"),
      ),
    ],
  )

  let terminal_match = @core.BoolExp::atom(
    "status",
    @core.MatchOp::in_([Json::string("completed"), Json::string("failed")]),
  )
  let ob_edge = @core.OutboxSpec::new(
    name="ob_media_settled_edge",
    topic="media.settled.edge",
    source_record="MediaTask",
    mutation_types=[@core.MutationEventKind::Update],
    match_exp=Some(terminal_match),
    payload_fields=["status", "output_url", "customer_email", "note"],
    trigger_on_enter_match=true,
  )
  let ob_cdc = @core.OutboxSpec::new(
    name="ob_media_settled_cdc",
    topic="media.settled.cdc",
    source_record="MediaTask",
    mutation_types=[@core.MutationEventKind::Update],
    match_exp=Some(terminal_match),
    payload_fields=["status", "output_url", "customer_email", "note"],
    include_old_record=true,
    trigger_on_enter_match=false,
  )

  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "m_v212_ep_pii",
      entities=[customer, task],
      external_processes=[ep_spec],
      outboxes=[ob_edge, ob_cdc],
    ),
  ])

  let clock = @runtime.ManualClock::new(initial_ms=2000L)
  let controller = @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    clock~,
  )
  let outbox = @async_computations.OutboxEngine::new(schema, clock~)
  let ep_engine = @async_computations.ExternalProcessEngine::new(schema, clock~)
  outbox.attach(controller)
  ep_engine.attach(controller)
  controller.setup()

  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Customer",
      Map([
        ("id", @driver.SqlValue::Text("cust_1")),
        ("email", @driver.SqlValue::Text("alice@example.com")),
      ]),
    )
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "MediaTask",
      Map([
        ("id", @driver.SqlValue::Text("mt_1")),
        ("customer_id", @driver.SqlValue::Text("cust_1")),
        ("customer_email", @driver.SqlValue::Text("alice@example.com")),
        ("note", @driver.SqlValue::Text("initial")),
      ]),
    )

  let created = controller
    .find_one(
      "MediaTask",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("mt_1")),
    )
    .unwrap()
  let fence = match created.get("attempt_fence") {
    Some(@driver.SqlValue::Int(i)) => i
    _ => fail("expected attempt_fence >= 1 after ExternalProcess trigger")
  }
  assert_true(fence >= 1L)

  // Before settle: 0 entries in both settled outboxes
  let before_settle = outbox.list_entries(driver)
  assert_eq(
    count_outbox_entries_for_spec(before_settle, "ob_media_settled_edge"),
    0,
  )
  assert_eq(
    count_outbox_entries_for_spec(before_settle, "ob_media_settled_cdc"),
    0,
  )

  // 1. Settle via ExternalProcessEngine::settle_external_process (no interaction_name!)
  let settle_res = ep_engine.settle_external_process(
    controller,
    "proc_media_task",
    "mt_1",
    fence,
    @async_computations.ExternalProcessOutcome::Completed(
      Map([("url", Json::string("https://cdn.example.invalid/out.mp4"))]),
    ),
  )
  match settle_res {
    @async_computations.SettleOutcome::Applied(..) => ()
    other =>
      fail(
        "expected SettleOutcome::Applied, got: " +
        Debug::to_repr(other).to_string(),
      )
  }
  let after_settle = outbox.list_entries(driver)
  assert_eq(
    count_outbox_entries_for_spec(after_settle, "ob_media_settled_edge"),
    1,
  )
  assert_eq(
    count_outbox_entries_for_spec(after_settle, "ob_media_settled_cdc"),
    1,
  )

  // 2. Subsequent update to unrelated non-status column `note` ->
  //    rising-edge stays strictly 1 (0 duplicates); default CDC increments to 2
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "MediaTask",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("mt_1")),
      Map([("note", @driver.SqlValue::Text("post-settle-note"))]),
    )
  let after_note = outbox.list_entries(driver)
  assert_eq(
    count_outbox_entries_for_spec(after_note, "ob_media_settled_edge"),
    1,
  )
  assert_eq(
    count_outbox_entries_for_spec(after_note, "ob_media_settled_cdc"),
    2,
  )

  // 3. Pseudonymize PII subject `cust_1` ->
  //    rising-edge stays strictly 1 (0 duplicates, and existing entry is pseudonymized);
  //    default CDC outbox receives the sanitized Pseudonymize update (count -> 3)
  let rep = controller.erase_subject(
    "Customer",
    "cust_1",
    @runtime.PiiErasureMode::Pseudonymize("ANON"),
  )
  assert_true(rep.fact_rows_pseudonymized >= 2)

  let after_pseudo = outbox.list_entries(driver)
  assert_eq(
    count_outbox_entries_for_spec(after_pseudo, "ob_media_settled_edge"),
    1,
  )
  assert_eq(
    count_outbox_entries_for_spec(after_pseudo, "ob_media_settled_cdc"),
    3,
  )
  let mut saw_cdc_anon = false
  for e in after_pseudo {
    let p_str = e.payload.stringify()
    let o_str = match e.old_record {
      Some(oj) => oj.stringify()
      None => ""
    }
    // Zero raw PII remains anywhere in outbox entries
    assert_false(p_str.contains("alice@example.com"))
    assert_false(o_str.contains("alice@example.com"))
    if e.spec_name == "ob_media_settled_cdc" && p_str.contains("ANON") {
      saw_cdc_anon = true
    }
  }
  assert_true(saw_cdc_anon)
}

///|
async test "OutboxSpec.trigger_on_enter_match direct composite & ExternalProcess+PII Pseudonymize parity on SQLite and real PostgreSQL" {
  let sqlite_a = @driver.SqliteDriver::open_memory()
  let sqlite_a_ref : &@driver.DatabaseDriver = sqlite_a
  run_v212_direct_composite_enter_match_suite(sqlite_a_ref)
  sqlite_a_ref.close()

  let sqlite_b = @driver.SqliteDriver::open_memory()
  let sqlite_b_ref : &@driver.DatabaseDriver = sqlite_b
  run_v212_ep_settle_and_pii_pseudonymize_suite(sqlite_b_ref)
  sqlite_b_ref.close()

  @driver.with_isolated_pg_db("v212_ob_edge_direct", async fn(pg) {
    run_v212_direct_composite_enter_match_suite(pg)
  })
  @driver.with_isolated_pg_db("v212_ob_edge_ep_pii", async fn(pg) {
    run_v212_ep_settle_and_pii_pseudonymize_suite(pg)
  })
}
