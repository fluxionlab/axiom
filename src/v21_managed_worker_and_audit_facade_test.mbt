// Root `@axiom` facade E2E verification for ManagedWorker, ExternalProcessCommand, and TransactionalAudit:
// - `ManagedRuntime::new_worker`, `ManagedWorker`, `ManagedWorkerConfig`, `ManagedWorkerTickReport`
// - `ExternalProcessCommand` & `parse_external_process_command` (lossless Int64 > 2^53-1)
// - `AuditRecordDelta`, `TransactionalAuditContext` (implementing `@axiom.RecordReader`)
// - Combined end-to-end flow: audited dispatch -> multi-topic Outbox + ExternalProcess + ScheduledTrigger
//   drained by `ManagedWorker::tick_once()` through the top-level `@axiom` facade (SQLite + PostgreSQL).

///|
fn build_facade_mw_audit_schema() -> @axiom.Schema raise Error {
  let job = @axiom.Entity::new("FacadeJob", properties=[
    @axiom.Property::string("title"),
    @axiom.Property::string("status", nullable=true),
    @axiom.Property::string("result_uri", nullable=true),
    @axiom.Property::string(
      "secret_key",
      nullable=true,
      sensitivity=@axiom.FieldSensitivity::Secret,
    ),
    @axiom.Property::int("due_at", nullable=true),
    @axiom.Property::int(
      "attempt_fence",
      default_value=Some(@axiom.DefaultValueSpec::Literal(Json::number(0.0))),
    ),
  ])
  let audit_entry = @axiom.Entity::new("FacadeAuditEntry", properties=[
    @axiom.Property::string("interaction_name"),
    @axiom.Property::int("delta_count"),
  ])
  let submit_inter = @axiom.Interaction::public(
    name="FacadeSubmitJob",
    action=@axiom.Action::new(
      "FacadeSubmitJob",
      kind=@axiom.ActionKind::Custom("FacadeSubmitJob"),
    ),
    persistence=@axiom.EventPersistence::TransactionalAudit(
      capture_result_ids=true,
      retention_ttl_ms=None,
    ),
  )
  let reminder_inter = @axiom.Interaction::internal(
    name="FacadeJobReminder",
    action=@axiom.Action::new(
      "FacadeJobReminder",
      kind=@axiom.ActionKind::Custom("FacadeJobReminder"),
    ),
  )
  let queue_inter = @axiom.Interaction::internal(
    name="FacadeQueueJob",
    action=@axiom.Action::new(
      "FacadeQueueJob",
      kind=@axiom.ActionKind::Custom("FacadeQueueJob"),
    ),
  )
  let ep_spec = @axiom.ExternalProcessSpec::new(
    name="facade_exec_job",
    host_entity="FacadeJob",
    attempt_fence_property="attempt_fence",
    outbox_topic="facade.ep.exec",
    state_property=Some("status"),
    trigger_state=Some("queued"),
    input_projection=["title"],
    co_owned_properties=["status"],
    on_completed=[
      @axiom.FieldPatchSpec::new(
        property="status",
        expr=@axiom.FieldPatchExpr::Literal(Json::string("completed")),
      ),
      @axiom.FieldPatchSpec::new(
        property="result_uri",
        expr=@axiom.FieldPatchExpr::OutcomePath("uri"),
      ),
    ],
  )
  let outbox_spec = @axiom.OutboxSpec::new(
    name="facade_notify_ob",
    topic="facade.notify",
    source_record="FacadeJob",
    mutation_types=[@axiom.MutationEventKind::Create],
  )
  let trig_spec = @axiom.ScheduledTriggerSpec::new(
    name="facade_job_remind",
    host_entity="FacadeJob",
    due_at_property="due_at",
    match_exp=Some(
      @axiom.BoolExp::atom(
        "status",
        @axiom.MatchOp::Eq(Json::string("completed")),
      ),
    ),
    target_interaction=Some("FacadeJobReminder"),
  )
  @axiom.Schema::compile([
    @axiom.SchemaModule::new(
      "facade_mw_audit_mod",
      entities=[job, audit_entry],
      interactions=[submit_inter, reminder_inter, queue_inter],
      outboxes=[outbox_spec],
      external_processes=[ep_spec],
      scheduled_triggers=[trig_spec],
    ),
  ])
}

///|
async fn[R : @axiom.RecordReader] facade_audit_generic_count(
  reader : R,
) -> Int64 raise @axiom.RuntimeError {
  reader.count("FacadeJob", match_exp=@axiom.MatchExp::All)
}

///|
async fn run_facade_mw_audit_e2e(
  driver : &@axiom.DatabaseDriver,
) -> Unit raise Error {
  let schema = build_facade_mw_audit_schema()
  let clock = @axiom.ManualClock::new(initial_ms=1730000000000L)
  let managed = @axiom.new_managed_controller(schema, driver, clock~)
  managed.setup()

  let ctrl = managed.controller
  let reminders_fired : Ref[Int32] = Ref(0)
  ctrl.register_action("FacadeSubmitJob", async fn(wctx, ictx) {
    let jid = ictx.payload.get("id").unwrap().as_text().unwrap()
    let _ = wctx.create_fact(
      "FacadeJob",
      Map([
        ("id", @axiom.SqlValue::Text(jid)),
        ("title", @axiom.SqlValue::Text("draft-title")),
        ("secret_key", @axiom.SqlValue::Text("FACADE_TOP_SECRET")),
        ("due_at", @axiom.SqlValue::Int(1730000005000L)),
      ]),
    )
    let _ = wctx.update_fact(
      "FacadeJob",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(jid)),
      Map([("title", @axiom.SqlValue::Text("final-title"))]),
    )
  })
  ctrl.register_action("FacadeQueueJob", async fn(wctx, ictx) {
    let jid = ictx.payload.get("id").unwrap().as_text().unwrap()
    let _ = wctx.update_fact(
      "FacadeJob",
      @axiom.MatchExp::And(
        @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(jid)),
        @axiom.MatchExp::Eq("attempt_fence", @axiom.SqlValue::Int(0L)),
      ),
      Map([("status", @axiom.SqlValue::Text("queued"))]),
    )
  })
  ctrl.register_action("FacadeJobReminder", async fn(wctx, ictx) {
    let jid = ictx.payload.get("record_id").unwrap().as_text().unwrap()
    reminders_fired.val = reminders_fired.val + 1
    let _ = wctx.update_fact(
      "FacadeJob",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(jid)),
      Map([("due_at", @axiom.SqlValue::Null)]),
    )
  })

  // Register batch TransactionalAudit callback via @axiom facade
  let audit_deltas : Array[@axiom.AuditRecordDelta] = []
  ctrl.register_transactional_audit_callback(
    async fn(actx : @axiom.TransactionalAuditContext) {
      let cnt = facade_audit_generic_count(actx)
      assert_eq(cnt, 1L)
      let dyn_reader : &@axiom.RecordReader = actx
      assert_eq(dyn_reader.now_ms(), 1730000000000L)
      for d in actx.deltas {
        audit_deltas.push(d)
      }
      let _ = actx.create_fact(
        "FacadeAuditEntry",
        Map([
          ("interaction_name", @axiom.SqlValue::Text(actx.interaction_name)),
          ("delta_count", @axiom.SqlValue::Int(actx.deltas.length().to_int64())),
        ]),
      )
    },
    name="facade_audit",
  )

  // Queue job via an Internal/Protected flow? FacadeSubmitJob created it with status=None;
  // let's dispatch FacadeSubmitJob and verify audit coalescing + secret redaction!
  let _ = managed.dispatch(
    "FacadeSubmitJob",
    @axiom.InteractionContext::new(
      user_id=Some("u_facade"),
      payload=Map([("id", @axiom.SqlValue::Text("fj_1"))]),
    ),
  )
  assert_eq(audit_deltas.length(), 1)
  assert_eq(audit_deltas[0].kind, @axiom.MutationEventKind::Create)
  assert_eq(
    audit_deltas[0].record.unwrap().get("title"),
    Some(@axiom.SqlValue::Text("final-title")),
  )
  assert_true(
    audit_deltas[0].record.unwrap().get("secret_key") !=
    Some(@axiom.SqlValue::Text("FACADE_TOP_SECRET")),
  )
  assert_eq(managed.count("FacadeAuditEntry"), 1L)

  // Construct ManagedWorker via ManagedRuntime::new_worker
  let worker : @axiom.ManagedWorker = managed.new_worker(
    config=@axiom.ManagedWorkerConfig::new(
      worker_id="facade-worker-1",
      require_topic_closure=true,
    ),
  )
  let notify_count : Ref[Int32] = Ref(0)
  worker.register_outbox_handler("facade.notify", fn(_entry) {
    notify_count.val = notify_count.val + 1
  })
  worker.register_external_process_handler("facade_exec_job", fn(
    cmd : @axiom.ExternalProcessCommand,
  ) raise {
    let encoded = cmd.to_json(stringify_fence=true)
    let round_trip = @axiom.parse_external_process_command(encoded)
    assert_eq(round_trip, cmd)
    @axiom.ExternalProcessOutcome::Completed(
      Map([("uri", Json::string("s3://bucket/" + cmd.record_id))]),
    )
  })
  worker.verify_topic_closure()

  // Trigger external process via Internal interaction, then run worker.tick_once()!
  let _ = managed.dispatch_internal(
    "FacadeQueueJob",
    @axiom.InteractionContext::new(
      payload=Map([("id", @axiom.SqlValue::Text("fj_1"))]),
    ),
  )
  let tick1 : @axiom.ManagedWorkerTickReport = worker.tick_once()
  assert_eq(tick1.outbox_claimed, 2)
  assert_eq(tick1.outbox_acked, 2)
  assert_eq(notify_count.val, 1)
  assert_eq(tick1.external_process_outcomes.length(), 1)
  assert_false(tick1.triggers_skipped_due_to_lock)
  let settled_job = managed
    .find_one(
      "FacadeJob",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("fj_1")),
    )
    .unwrap()
  assert_eq(settled_job.get("status"), Some(@axiom.SqlValue::Text("completed")))
  assert_eq(
    settled_job.get("result_uri"),
    Some(@axiom.SqlValue::Text("s3://bucket/fj_1")),
  )

  // Verify ExternalProcessCommand > 2^53-1 directly through @axiom facade
  let big_cmd = @axiom.ExternalProcessCommand::new(
    process_name="facade_exec_job",
    host_entity="FacadeJob",
    record_id="fj_big",
    attempt_fence=9007199254740993L,
  )
  assert_eq(
    @axiom.parse_external_process_command(big_cmd.to_json()).attempt_fence,
    9007199254740993L,
  )

  // Advance clock past due_at -> reminder trigger fires cleanly via ManagedWorker!
  clock.advance(10000L)
  let tick2 = worker.tick_once()
  assert_eq(tick2.trigger_outcomes.length(), 1)
  assert_eq(reminders_fired.val, 1)
}

///|
async test "root facade ManagedWorker and TransactionalAudit E2E (SQLite + PostgreSQL)" {
  let db : &@axiom.DatabaseDriver = @axiom.SqliteDriver::open_memory()
  run_facade_mw_audit_e2e(db)
  @axiom.close_driver(db)

  let _ : Unit = @axiom.with_isolated_pg_db("v21_facade_mw_aud", async fn(pg) {
    run_facade_mw_audit_e2e(pg)
  })
}
