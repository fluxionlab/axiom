// Tests for ExternalProcessCommand lossless Int64 codec, multi-topic OutboxEngine, and ManagedWorker:
// - Strong-typed `ExternalProcessCommand` with lossless `Int64` codec (safe ints + > 2^53-1 + negative controls)
// - Multi-topic single parameterized SQL `WHERE ... "topic" IN (...)` for `OutboxEngine::claim_outbox_batch`,
//   `claim_outbox_batch_in_tx`, and `reclaim_expired_leases` with SQL statement-count & SQL shape interception
//   on BOTH SQLite and real PostgreSQL (127.0.0.1:55439)
// - Zero-cycle `ManagedWorker`: Fail-Closed `verify_topic_closure()`, `ignore_topic()`, multi-topic Outbox
//   consumption, automatic `ExternalProcess` settlement (`Applied`/`HostConditionUnsatisfied`/
//   `StaleAttemptIgnored`/`AlreadySettled`), handler failure `fail_outbox`
// - `ManagedWorker::poll_triggers_once` deterministic concurrent mutual exclusion on BOTH SQLite and real
//   PostgreSQL dual connection pools (`pg_try_advisory_lock`) + unconditional error-path lock release.

///|
priv struct SqlRecordingTx {
  inner : &@driver.TransactionConn
  recorded_sqls : Array[String]
  fail_on_substring : String?
}

///|
impl @driver.TransactionConn for SqlRecordingTx with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for SqlRecordingTx with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @driver.TransactionConn for SqlRecordingTx with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for SqlRecordingTx with fn query(self, sql, params) {
  self.recorded_sqls.push(sql)
  match self.fail_on_substring {
    Some(sub) if sql.contains(sub) =>
      raise @driver.DriverError::QueryFailed(
        sqlstate=Some("XX000"),
        message="injected query failure on: " + sub,
      )
    _ => ()
  }
  self.inner.query(sql, params)
}

///|
impl @driver.TransactionConn for SqlRecordingTx with fn execute(
  self,
  sql,
  params,
) {
  self.recorded_sqls.push(sql)
  match self.fail_on_substring {
    Some(sub) if sql.contains(sub) =>
      raise @driver.DriverError::QueryFailed(
        sqlstate=Some("XX000"),
        message="injected execute failure on: " + sub,
      )
    _ => ()
  }
  self.inner.execute(sql, params)
}

///|
impl @driver.TransactionConn for SqlRecordingTx with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for SqlRecordingTx with fn release_savepoint(
  self,
  name,
) {
  self.inner.release_savepoint(name)
}

///|
impl @driver.TransactionConn for SqlRecordingTx with fn rollback_to_savepoint(
  self,
  name,
) {
  self.inner.rollback_to_savepoint(name)
}

///|
priv struct SqlRecordingDriver {
  inner : &@driver.DatabaseDriver
  recorded_sqls : Array[String]
  mut fail_on_substring : String?
  mut tx_begins : Int32
}

///|
fn SqlRecordingDriver::new(
  inner : &@driver.DatabaseDriver,
) -> SqlRecordingDriver {
  { inner, recorded_sqls: [], fail_on_substring: None, tx_begins: 0, }
}

///|
fn SqlRecordingDriver::reset(self : SqlRecordingDriver) -> Unit {
  self.recorded_sqls.clear()
  self.tx_begins = 0
}

///|
impl @driver.DatabaseDriver for SqlRecordingDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for SqlRecordingDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for SqlRecordingDriver with fn query(
  self,
  sql,
  params,
) {
  self.recorded_sqls.push(sql)
  match self.fail_on_substring {
    Some(sub) if sql.contains(sub) =>
      raise @driver.DriverError::QueryFailed(
        sqlstate=Some("XX000"),
        message="injected driver query failure on: " + sub,
      )
    _ => ()
  }
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for SqlRecordingDriver with fn execute(
  self,
  sql,
  params,
) {
  self.recorded_sqls.push(sql)
  match self.fail_on_substring {
    Some(sub) if sql.contains(sub) =>
      raise @driver.DriverError::QueryFailed(
        sqlstate=Some("XX000"),
        message="injected driver execute failure on: " + sub,
      )
    _ => ()
  }
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for SqlRecordingDriver with fn begin_transaction(
  self,
  iso,
) {
  self.tx_begins = self.tx_begins + 1
  let tx = self.inner.begin_transaction(iso)
  SqlRecordingTx::{
    inner: tx,
    recorded_sqls: self.recorded_sqls,
    fail_on_substring: self.fail_on_substring,
  }
}

///|
impl @driver.DatabaseDriver for SqlRecordingDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for SqlRecordingDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for SqlRecordingDriver with fn close(self) {
  self.inner.close()
}

///|
impl @driver.DatabaseDriver for SqlRecordingDriver with fn try_acquire_advisory_lock(
  self,
  key,
) {
  self.inner.try_acquire_advisory_lock(key)
}

///|
test "ExternalProcessCommand lossless Int64 codec beyond 2^53-1 and negative controls" {
  // 1. Safe integer round-trip keeps numeric attempt_fence for backward compatibility
  let safe_cmd = @async_computations.ExternalProcessCommand::new(
    process_name="render_job",
    host_entity="RenderJob",
    record_id="job_1",
    attempt_fence=42L,
    input=Json::object(Map([("prompt", Json::string("sunset"))])),
  )
  let safe_json = safe_cmd.to_json()
  match safe_json {
    Json::Object(m) => {
      assert_true(m.get("attempt_fence") is Some(Json::Number(_, ..)))
      assert_true(m.get("attempt_fence_str") is None)
    }
    _ => fail("expected object json")
  }
  let safe_parsed = @async_computations.parse_external_process_command(
    @json.parse(safe_json.stringify()),
  )
  assert_eq(safe_parsed, safe_cmd)

  // 2. Explicit stringify_fence=true on safe integer
  let str_json = safe_cmd.to_json(stringify_fence=true)
  match str_json {
    Json::Object(m) => {
      assert_eq(m.get("attempt_fence"), Some(Json::string("42")))
      assert_eq(m.get("attempt_fence_str"), Some(Json::string("42")))
    }
    _ => fail("expected object json")
  }
  assert_eq(
    @async_computations.ExternalProcessCommand::from_json(
      @json.parse(str_json.stringify()),
    ),
    safe_cmd,
  )

  // 3. Exact boundary & beyond 2^53 - 1 lossless round-trips (including Int64 max and min!)
  let big_fences : Array[Int64] = [
    9007199254740991L,
    9007199254740992L,
    9007199254740993L,
    9223372036854775807L,
    -9223372036854775807L - 1L,
  ]
  for fence in big_fences {
    let cmd = @async_computations.ExternalProcessCommand::new(
      process_name="big_fence_proc",
      host_entity="BigJob",
      record_id="bj_" + fence.to_string(),
      attempt_fence=fence,
      input=Json::object(Map([("v", Json::number(1.0))])),
    )
    let encoded = cmd.to_json()
    if fence > 9007199254740991L || fence < -9007199254740991L {
      match encoded {
        Json::Object(m) => {
          assert_eq(
            m.get("attempt_fence"),
            Some(Json::string(fence.to_string())),
          )
          assert_eq(
            m.get("attempt_fence_str"),
            Some(Json::string(fence.to_string())),
          )
        }
        _ => fail("expected object json")
      }
    }
    let wire = encoded.stringify()
    let decoded = @async_computations.ExternalProcessCommand::from_json(
      @json.parse(wire),
    )
    assert_eq(decoded.attempt_fence, fence)
    assert_eq(decoded, cmd)
  }

  // 4. Raw JSON with unquoted > 2^53-1 integer decoded losslessly via Json::Number(repr~)
  let raw_big_num = "{\"process_name\":\"p\",\"host_entity\":\"H\",\"record_id\":\"r1\",\"attempt_fence\":9007199254740993,\"input\":{}}"
  let decoded_num = @async_computations.parse_external_process_command(
    @json.parse(raw_big_num),
  )
  assert_eq(decoded_num.attempt_fence, 9007199254740993L)

  // 5. Negative controls: missing / malformed / overflow / conflicting fields MUST raise InvalidConfiguration
  let bad_payloads : Array[String] = [
    "[]", "{\"host_entity\":\"H\",\"record_id\":\"r\",\"attempt_fence\":1,\"input\":{}}",
    "{\"process_name\":\"\",\"host_entity\":\"H\",\"record_id\":\"r\",\"attempt_fence\":1,\"input\":{}}",
    "{\"process_name\":\"p\",\"record_id\":\"r\",\"attempt_fence\":1,\"input\":{}}",
    "{\"process_name\":\"p\",\"host_entity\":\"H\",\"attempt_fence\":1,\"input\":{}}",
    "{\"process_name\":\"p\",\"host_entity\":\"H\",\"record_id\":\"r\",\"input\":{}}",
    "{\"process_name\":\"p\",\"host_entity\":\"H\",\"record_id\":\"r\",\"attempt_fence\":1}",
    "{\"process_name\":\"p\",\"host_entity\":\"H\",\"record_id\":\"r\",\"attempt_fence\":\"not_a_number\",\"input\":{}}",
    "{\"process_name\":\"p\",\"host_entity\":\"H\",\"record_id\":\"r\",\"attempt_fence\":1.5,\"input\":{}}",
    "{\"process_name\":\"p\",\"host_entity\":\"H\",\"record_id\":\"r\",\"attempt_fence\":\"9223372036854775808\",\"input\":{}}",
    "{\"process_name\":\"p\",\"host_entity\":\"H\",\"record_id\":\"r\",\"attempt_fence\":\"10\",\"attempt_fence_str\":\"11\",\"input\":{}}",
  ]
  for bad in bad_payloads {
    let mut rejected = false
    try {
      let _ = @async_computations.parse_external_process_command(
        @json.parse(bad),
      )
    } catch {
      @async_computations.AsyncError::InvalidConfiguration(_) => rejected = true
      _ => fail("expected InvalidConfiguration for bad payload: " + bad)
    }
    assert_true(rejected)
  }
}

///|
fn build_multi_topic_outbox_schema() -> @core.Schema raise Error {
  let msg = @core.Entity::new("MwMessage", properties=[
    @core.Property::string("channel"),
    @core.Property::string("body"),
  ])
  let ep_job = @core.Entity::new("MwRenderJob", properties=[
    @core.Property::string("prompt"),
    @core.Property::string("status", nullable=true),
    @core.Property::string("output_url", nullable=true),
    @core.Property::boolean(
      "locked_by_admin",
      default_value=Some(@core.DefaultValueSpec::literal(Json::boolean(false))),
    ),
    @core.Property::int(
      "attempt_fence",
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
    ),
  ])
  let ob_alpha = @core.OutboxSpec::new(
    name="ob_alpha",
    topic="t.alpha",
    source_record="MwMessage",
    mutation_types=[@core.MutationEventKind::Create],
    match_exp=Some(
      @core.BoolExp::atom("channel", @core.MatchOp::eq(Json::string("alpha"))),
    ),
  )
  let ob_beta = @core.OutboxSpec::new(
    name="ob_beta",
    topic="t.beta",
    source_record="MwMessage",
    mutation_types=[@core.MutationEventKind::Create],
    match_exp=Some(
      @core.BoolExp::atom("channel", @core.MatchOp::eq(Json::string("beta"))),
    ),
  )
  let ob_gamma = @core.OutboxSpec::new(
    name="ob_gamma",
    topic="t.gamma",
    source_record="MwMessage",
    mutation_types=[@core.MutationEventKind::Create],
    match_exp=Some(
      @core.BoolExp::atom("channel", @core.MatchOp::eq(Json::string("gamma"))),
    ),
  )
  let ob_delta = @core.OutboxSpec::new(
    name="ob_delta",
    topic="t.delta",
    source_record="MwMessage",
    mutation_types=[@core.MutationEventKind::Create],
    match_exp=Some(
      @core.BoolExp::atom("channel", @core.MatchOp::eq(Json::string("delta"))),
    ),
  )
  let ep_render = @core.ExternalProcessSpec::new(
    name="mw_render",
    host_entity="MwRenderJob",
    attempt_fence_property="attempt_fence",
    outbox_topic="ep.render",
    state_property=Some("status"),
    trigger_state=Some("queued"),
    input_projection=["prompt"],
    co_owned_properties=["status"],
    on_completed=[
      @core.FieldPatchSpec::new(
        property="status",
        expr=@core.FieldPatchExpr::literal(Json::string("done")),
      ),
      @core.FieldPatchSpec::new(
        property="output_url",
        expr=@core.FieldPatchExpr::OutcomePath("url"),
      ),
    ],
    settle_host_match=Some(
      @core.BoolExp::atom(
        "locked_by_admin",
        @core.MatchOp::eq(Json::boolean(false)),
      ),
    ),
  )
  let cancel_job_inter = @core.Interaction::new(
    name="CancelMwRenderJob",
    action=@core.Action::new(
      "CancelMwRenderJob",
      kind=@core.ActionKind::Custom("CancelMwRenderJob"),
    ),
    conditions=Some(
      @core.Conditions::single(
        @core.Condition::new("allow_cancel", handler_name=Some("allow_cancel")),
      ),
    ),
  )
  let queue_job_inter = @core.Interaction::new(
    name="QueueMwRenderJob",
    action=@core.Action::new(
      "QueueMwRenderJob",
      kind=@core.ActionKind::Custom("QueueMwRenderJob"),
    ),
    conditions=Some(
      @core.Conditions::single(
        @core.Condition::new("allow_queue", handler_name=Some("allow_queue")),
      ),
    ),
  )
  @core.Schema::compile([
    @core.SchemaModule::new(
      "mw_multi_topic_mod",
      entities=[msg, ep_job],
      interactions=[cancel_job_inter, queue_job_inter],
      outboxes=[ob_alpha, ob_beta, ob_gamma, ob_delta],
      external_processes=[ep_render],
    ),
  ])
}

///|
async fn run_multi_topic_sql_interception_suite(
  raw_driver : &@driver.DatabaseDriver,
) -> Unit raise Error {
  let rec_driver = SqlRecordingDriver::new(raw_driver)
  let db : &@driver.DatabaseDriver = rec_driver
  let schema = build_multi_topic_outbox_schema()
  let clock = @runtime.ManualClock::new(initial_ms=1721000000000L)
  let ctrl = @runtime.Controller::new(schema, db, @kernel.Cap::mint(), clock~)
  let outbox = @async_computations.OutboxEngine::new(schema, clock~)
  outbox.attach(ctrl)
  let ep_eng = @async_computations.ExternalProcessEngine::new(schema, clock~)
  ep_eng.attach(ctrl)
  ctrl.register_condition("allow_queue", fn(_cctx) { true })
  ctrl.register_condition("allow_cancel", fn(_cctx) { true })
  ctrl.setup()

  // Seed 4 outbox entries across 4 topics
  for ch in ["alpha", "beta", "gamma", "delta"] {
    clock.advance(10L)
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "MwMessage",
        Map([
          ("channel", @driver.SqlValue::Text(ch)),
          ("body", @driver.SqlValue::Text("msg-" + ch)),
        ]),
      )
  }

  // 1. Negative control: empty topics array issues ZERO SQL statements & ZERO transactions
  rec_driver.reset()
  let empty_claim = outbox.claim_outbox_batch(db, "w1", topics=Some([]))
  assert_eq(empty_claim.length(), 0)
  assert_eq(rec_driver.recorded_sqls.length(), 0)
  assert_eq(rec_driver.tx_begins, 0)

  let empty_reclaim = outbox.reclaim_expired_leases(db, topics=Some([]))
  assert_eq(empty_reclaim, 0L)
  assert_eq(rec_driver.recorded_sqls.length(), 0)

  // 2. Negative control: both topic and topics together raises InvalidConfiguration with ZERO SQL
  let mut saw_both_err = false
  try {
    let _ = outbox.claim_outbox_batch(
      db,
      "w1",
      topic=Some("t.alpha"),
      topics=Some(["t.alpha"]),
    )
  } catch {
    @async_computations.AsyncError::InvalidConfiguration(_) =>
      saw_both_err = true
    _ => fail("expected InvalidConfiguration when both topic and topics given")
  }
  assert_true(saw_both_err)
  assert_eq(rec_driver.recorded_sqls.length(), 0)

  // 3. Multi-topic claim_outbox_batch issues EXACTLY ONE parameterized SQL with `WHERE ... "topic" IN (...)`
  rec_driver.reset()
  let claimed = outbox.claim_outbox_batch(
    db,
    "worker-multi",
    topics=Some(["t.alpha", "t.beta", "t.gamma", "t.beta"]),
    limit=10,
    lease_timeout_ms=Some(1000L),
  )
  assert_eq(claimed.length(), 3)
  assert_eq(claimed[0].topic, "t.alpha")
  assert_eq(claimed[1].topic, "t.beta")
  assert_eq(claimed[2].topic, "t.gamma")
  assert_eq(rec_driver.recorded_sqls.length(), 1)
  let claim_sql = rec_driver.recorded_sqls[0]
  assert_true(claim_sql.contains("\"topic\" IN ("))
  if raw_driver.dialect() == @driver.Dialect::Postgres {
    assert_true(claim_sql.contains("FOR UPDATE SKIP LOCKED"))
  }

  // 4. Multi-topic reclaim_expired_leases issues EXACTLY ONE parameterized SQL with `"topic" IN (`
  clock.advance(2000L)
  rec_driver.reset()
  let reclaimed = outbox.reclaim_expired_leases(
    db,
    topics=Some(["t.alpha", "t.beta"]),
  )
  assert_eq(reclaimed, 2L)
  assert_eq(rec_driver.recorded_sqls.length(), 1)
  let reclaim_sql = rec_driver.recorded_sqls[0]
  assert_true(reclaim_sql.contains("\"topic\" IN ("))

  // Verify gamma stayed leased while alpha and beta became pending
  let gamma_row = outbox.find_entry(db, claimed[2].id).unwrap()
  assert_eq(gamma_row.status, @async_computations.OutboxStatus::Leased)

  // 5. Backward compatibility: single topic=Some("t.delta") still claims ONLY delta
  let delta_claimed = outbox.claim_outbox_batch(
    db,
    "worker-single",
    topic=Some("t.delta"),
    limit=10,
  )
  assert_eq(delta_claimed.length(), 1)
  assert_eq(delta_claimed[0].topic, "t.delta")

  // 6. End-to-end > 2^53-1 ExternalProcess attempt_fence through _Outbox_ + from_outbox_entry + settle
  ctrl.register_action("QueueMwRenderJob", async fn(wctx, ictx) {
    let rid = ictx.payload.get("job_id").unwrap().as_text().unwrap()
    let expected_fence = ictx.payload.get("fence").unwrap().as_int().unwrap()
    let _ = wctx.update_fact(
      "MwRenderJob",
      @storage.MatchExp::And(
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
        @storage.MatchExp::Eq(
          "attempt_fence",
          @driver.SqlValue::Int(expected_fence),
        ),
      ),
      Map([("status", @driver.SqlValue::Text("queued"))]),
    )
  })
  let big_job = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "MwRenderJob",
      Map([
        ("id", @driver.SqlValue::Text("big_fence_job")),
        ("prompt", @driver.SqlValue::Text("hi-res")),
      ]),
    )
  // Fast-forward persisted attempt_fence to 2^53 (9007199254740992L) in DB to test > 2^53-1 increment
  let d = raw_driver.dialect()
  let phys_tbl = ctrl
    .storage(@kernel.Cap::mint())
    .table_map(@kernel.Cap::mint())
    .get_entity("MwRenderJob")
    .unwrap().table_name
  let _ = raw_driver.execute(
    "UPDATE " +
    d.quote_identifier(phys_tbl) +
    " SET " +
    d.quote_identifier("attempt_fence") +
    " = " +
    d.placeholder(1) +
    " WHERE " +
    d.quote_identifier("id") +
    " = " +
    d.placeholder(2),
    [
      @driver.SqlValue::Int(9007199254740992L),
      @driver.SqlValue::Text("big_fence_job"),
    ],
  )
  let _ = ctrl.dispatch(
    "QueueMwRenderJob",
    @runtime.InteractionContext::new(
      payload=Map([
        ("job_id", @driver.SqlValue::Text("big_fence_job")),
        ("fence", @driver.SqlValue::Int(9007199254740992L)),
      ]),
    ),
  )
  // Trigger incremented 9007199254740992 -> 9007199254740993!
  let reloaded_big = ctrl
    .find_one(
      "MwRenderJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(big_job.id().unwrap())),
    )
    .unwrap()
  assert_eq(
    reloaded_big.get("attempt_fence"),
    Some(@driver.SqlValue::Int(9007199254740993L)),
  )
  let ep_entries = outbox.claim_outbox_batch(
    db,
    "worker-big",
    topics=Some(["ep.render"]),
    limit=5,
  )
  assert_eq(ep_entries.length(), 1)
  let parsed_cmd = @async_computations.ExternalProcessCommand::from_outbox_entry(
    ep_entries[0],
  )
  assert_eq(parsed_cmd.process_name, "mw_render")
  assert_eq(parsed_cmd.record_id, "big_fence_job")
  assert_eq(parsed_cmd.attempt_fence, 9007199254740993L)
  let settled = @async_computations.settle_external_process(
    ctrl,
    parsed_cmd.process_name,
    parsed_cmd.record_id,
    parsed_cmd.attempt_fence,
    @async_computations.ExternalProcessOutcome::Completed(
      Map([("url", Json::string("https://cdn.example/big.png"))]),
    ),
  )
  match settled {
    @async_computations.SettleOutcome::Applied(attempt_fence~, ..) =>
      assert_eq(attempt_fence, 9007199254740993L)
    _ => fail("expected Applied settle outcome for > 2^53-1 fence")
  }
}

///|
async fn run_managed_worker_closure_and_ep_suite(
  raw_driver : &@driver.DatabaseDriver,
) -> Unit raise Error {
  let rec_driver = SqlRecordingDriver::new(raw_driver)
  let db : &@driver.DatabaseDriver = rec_driver
  let schema = build_multi_topic_outbox_schema()
  let clock = @runtime.ManualClock::new(initial_ms=1722000000000L)
  let ctrl = @runtime.Controller::new(schema, db, @kernel.Cap::mint(), clock~)
  let outbox = @async_computations.OutboxEngine::new(schema, clock~)
  outbox.attach(ctrl)
  let ep_eng = @async_computations.ExternalProcessEngine::new(schema, clock~)
  ep_eng.attach(ctrl)
  let trig_eng = @async_computations.ScheduledTriggerEngine::new(schema, clock~)
  trig_eng.attach(ctrl)
  ctrl.register_condition("allow_queue", fn(_cctx) { true })
  ctrl.register_condition("allow_cancel", fn(_cctx) { true })
  ctrl.setup()

  let worker = @async_computations.ManagedWorker::new(
    ctrl,
    outbox=Some(outbox),
    triggers=Some(trig_eng),
    external_processes=Some(ep_eng),
    config=@async_computations.ManagedWorkerConfig::new(
      worker_id="mw-node-1",
      require_topic_closure=true,
    ),
  )

  // 1. Fail-Closed topic closure check MUST fail while any schema topic is unregistered
  assert_eq(worker.unregistered_topics().length(), 5)
  let mut closure_failed = false
  worker.verify_topic_closure() catch {
    @async_computations.AsyncError::InvalidConfiguration(msg) => {
      closure_failed = true
      assert_true(msg.contains("ep.render"))
      assert_true(msg.contains("t.alpha"))
    }
    _ => fail("expected InvalidConfiguration from verify_topic_closure")
  }
  assert_true(closure_failed)

  // poll_outbox_once with require_topic_closure=true MUST also Fail-Closed!
  let mut poll_closure_failed = false
  try {
    let _ = worker.poll_outbox_once()
  } catch {
    @async_computations.AsyncError::Runtime(
      HandlersMissing(needed_by~, missing~),
    ) => {
      assert_eq(needed_by, "ManagedWorker::poll_outbox_once")
      assert_eq(missing.map(it => it.name), [
        "t.alpha", "t.beta", "t.gamma", "t.delta", "mw_render",
      ])
      poll_closure_failed = true
    }
    err => raise err
  }
  assert_true(poll_closure_failed)

  // 2. Register handlers for t.alpha, t.beta, ep.render; explicitly ignore t.gamma and t.delta
  let alpha_bodies : Array[String] = []
  let fail_beta : Ref[Bool] = Ref(true)
  worker.register_outbox_handler("t.alpha", fn(entry) {
    match entry.payload {
      Json::Object(m) =>
        match m.get("body") {
          Some(Json::String(s)) => alpha_bodies.push(s)
          _ => ()
        }
      _ => ()
    }
  })
  worker.register_outbox_handler("t.beta", fn(_entry) raise {
    if fail_beta.val {
      raise @async_computations.AsyncError::InvalidConfiguration(
        "transient beta error",
      )
    }
  })
  worker.ignore_topic("t.gamma")
  worker.ignore_topic("t.delta")
  worker.register_external_process_handler("mw_render", fn(cmd) {
    let url = "https://cdn.example/" + cmd.record_id + ".mp4"
    @async_computations.ExternalProcessOutcome::Completed(
      Map([("url", Json::string(url))]),
    )
  })

  // Now topic closure passes!
  worker.verify_topic_closure()
  assert_eq(worker.unregistered_topics().length(), 0)

  // 3. Seed events across t.alpha, t.beta, t.gamma (ignored), and four MwRenderJobs covering ALL 4 SettleOutcome variants:
  //    - job_ok: stays queued + locked_by_admin=false -> Applied
  //    - job_skipped: locked_by_admin flipped to true before settle -> HostConditionUnsatisfied (acked!)
  //    - job_already: already settled manually before worker polls -> AlreadySettled (acked!)
  //    - job_stale: fence re-triggered (1 -> 2) so first outbox entry (fence=1) -> StaleAttemptIgnored (acked!)
  ctrl.register_action("CancelMwRenderJob", async fn(wctx, ictx) {
    let rid = ictx.payload.get("job_id").unwrap().as_text().unwrap()
    let fence = ictx.payload.get("fence").unwrap().as_int().unwrap()
    let next_status = ictx.payload
      .get("status")
      .unwrap_or(@driver.SqlValue::Text("cancelled"))
      .as_text()
      .unwrap_or("cancelled")
    let _ = wctx.update_fact(
      "MwRenderJob",
      @storage.MatchExp::And(
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
        @storage.MatchExp::Eq("attempt_fence", @driver.SqlValue::Int(fence)),
      ),
      Map([("status", @driver.SqlValue::Text(next_status))]),
    )
  })
  ctrl.register_action("QueueMwRenderJob", async fn(wctx, ictx) {
    let rid = ictx.payload.get("job_id").unwrap().as_text().unwrap()
    let _ = wctx.create_fact(
      "MwRenderJob",
      Map([
        ("id", @driver.SqlValue::Text(rid)),
        ("prompt", @driver.SqlValue::Text("prompt-" + rid)),
        ("status", @driver.SqlValue::Text("queued")),
      ]),
    )
  })
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "MwMessage",
      Map([
        ("channel", @driver.SqlValue::Text("alpha")),
        ("body", @driver.SqlValue::Text("hello-alpha")),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "MwMessage",
      Map([
        ("channel", @driver.SqlValue::Text("beta")),
        ("body", @driver.SqlValue::Text("hello-beta")),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "MwMessage",
      Map([
        ("channel", @driver.SqlValue::Text("gamma")),
        ("body", @driver.SqlValue::Text("ignored-gamma")),
      ]),
    )
  for jid in ["job_ok", "job_skipped", "job_already", "job_stale"] {
    let _ = ctrl.dispatch(
      "QueueMwRenderJob",
      @runtime.InteractionContext::new(
        payload=Map([("job_id", @driver.SqlValue::Text(jid))]),
      ),
    )
  }
  // Flip locked_by_admin=true on job_skipped -> HostConditionUnsatisfied
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "MwRenderJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("job_skipped")),
      Map([("locked_by_admin", @driver.SqlValue::Bool(true))]),
    )
  // Settle job_already out-of-band before worker polls -> AlreadySettled
  let _ = @async_computations.settle_external_process(
    ctrl,
    "mw_render",
    "job_already",
    1L,
    @async_computations.ExternalProcessOutcome::Completed(
      Map([("url", Json::string("https://cdn.example/already.mp4"))]),
    ),
  )
  // Re-trigger job_stale (queued -> paused -> queued) so fence advances 1 -> 2;
  // its first outbox command (fence=1) yields StaleAttemptIgnored, second (fence=2) yields Applied!
  let _ = ctrl.dispatch(
    "CancelMwRenderJob",
    @runtime.InteractionContext::new(
      payload=Map([
        ("job_id", @driver.SqlValue::Text("job_stale")),
        ("fence", @driver.SqlValue::Int(1L)),
        ("status", @driver.SqlValue::Text("paused")),
      ]),
    ),
  )
  let _ = ctrl.dispatch(
    "CancelMwRenderJob",
    @runtime.InteractionContext::new(
      payload=Map([
        ("job_id", @driver.SqlValue::Text("job_stale")),
        ("fence", @driver.SqlValue::Int(1L)),
        ("status", @driver.SqlValue::Text("queued")),
      ]),
    ),
  )

  rec_driver.reset()
  let rep = worker.poll_outbox_once()
  // Claimed 7 entries (t.alpha, t.beta, ep.render x5 [ok, skipped, already, stale#1, stale#2]); t.gamma NOT claimed!
  assert_eq(rep.outbox_claimed, 7)
  // t.alpha + 5 EP entries acked = 6 acked; t.beta failed = 1
  assert_eq(rep.outbox_acked, 6)
  assert_eq(rep.outbox_failed, 1)
  assert_eq(rep.outbox_errors.length(), 1)
  assert_eq(alpha_bodies, ["hello-alpha"])
  assert_eq(rep.external_process_outcomes.length(), 5)
  let mut saw_applied = false
  let mut saw_unsat = false
  let mut saw_already = false
  let mut saw_stale = false
  for out in rep.external_process_outcomes {
    match out {
      @async_computations.SettleOutcome::Applied(record_id="job_ok", ..) =>
        saw_applied = true
      @async_computations.SettleOutcome::HostConditionUnsatisfied(
        record_id="job_skipped",
        ..
      ) => saw_unsat = true
      @async_computations.SettleOutcome::AlreadySettled(
        record_id="job_already",
        ..
      ) => saw_already = true
      @async_computations.SettleOutcome::StaleAttemptIgnored(
        record_id="job_stale",
        expected_fence=1L,
        actual_fence=Some(2L),
        ..
      ) => saw_stale = true
      _ => ()
    }
  }
  assert_true(saw_applied)
  assert_true(saw_unsat)
  assert_true(saw_already)
  assert_true(saw_stale)

  // Verify job_ok settled to done, while job_skipped stayed queued (not overwritten!)
  let ok_rec = ctrl
    .find_one(
      "MwRenderJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("job_ok")),
    )
    .unwrap()
  assert_eq(ok_rec.get("status"), Some(@driver.SqlValue::Text("done")))
  assert_eq(
    ok_rec.get("output_url"),
    Some(@driver.SqlValue::Text("https://cdn.example/job_ok.mp4")),
  )
  let skip_rec = ctrl
    .find_one(
      "MwRenderJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("job_skipped")),
    )
    .unwrap()
  assert_eq(skip_rec.get("status"), Some(@driver.SqlValue::Text("queued")))
  assert_true(
    skip_rec.get("output_url") is None ||
    skip_rec.get("output_url") == Some(@driver.SqlValue::Null),
  )

  // Verify at least one single SQL `WHERE ... "topic" IN (...)` was used for claim & reclaim
  let mut in_sql_count = 0
  for s in rec_driver.recorded_sqls {
    if s.contains("\"topic\" IN (") {
      in_sql_count += 1
    }
  }
  // 1 for reclaim_expired_leases + 1 for claim_outbox_batch = 2
  assert_eq(in_sql_count, 2)
}

///|
fn build_trigger_mutex_schema() -> @core.Schema raise Error {
  let task = @core.Entity::new("MwTimerTask", properties=[
    @core.Property::string("status"),
    @core.Property::int("due_at"),
    @core.Property::int("runs"),
  ])
  let fire_inter = @core.Interaction::internal(
    name="MwFireTimerTask",
    action=@core.Action::new(
      "MwFireTimerTask",
      kind=@core.ActionKind::Custom("MwFireTimerTask"),
    ),
  )
  let trig = @core.ScheduledTriggerSpec::new(
    name="mw_timer_fire",
    host_entity="MwTimerTask",
    due_at_property="due_at",
    match_exp=Some(
      @core.BoolExp::atom("status", @core.MatchOp::eq(Json::string("pending"))),
    ),
    target_interaction=Some("MwFireTimerTask"),
  )
  @core.Schema::compile([
    @core.SchemaModule::new(
      "mw_timer_mutex_mod",
      entities=[task],
      interactions=[fire_inter],
      scheduled_triggers=[trig],
    ),
  ])
}

///|
async test "OutboxEngine multi-topic single SQL interception and big fence E2E (SQLite)" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_multi_topic_sql_interception_suite(db)
  db.close()
}

///|
async test "OutboxEngine multi-topic single SQL interception and big fence E2E (PostgreSQL)" {
  let _ : Unit = @driver.with_isolated_pg_db("v21_mw_sql_pg", async fn(pg) {
    run_multi_topic_sql_interception_suite(pg)
  })
}

///|
async test "ManagedWorker topic closure, multi-topic Outbox, and EP settlement (SQLite + PostgreSQL)" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_managed_worker_closure_and_ep_suite(db)
  db.close()

  let _ : Unit = @driver.with_isolated_pg_db("v21_mw_ep_pg", async fn(pg) {
    run_managed_worker_closure_and_ep_suite(pg)
  })
}

///|
async test "ManagedWorker poll_triggers_once deterministic mutex and error lock release (SQLite)" {
  let sqlite = @driver.SqliteDriver::open_memory()
  let rec_driver = SqlRecordingDriver::new(sqlite)
  let db : &@driver.DatabaseDriver = rec_driver
  let schema = build_trigger_mutex_schema()
  let clock = @runtime.ManualClock::new(initial_ms=10000L)
  let ctrl = @runtime.Controller::new(schema, db, @kernel.Cap::mint(), clock~)
  let trig = @async_computations.ScheduledTriggerEngine::new(schema, clock~)
  trig.attach(ctrl)
  ctrl.setup()

  let entered_gate = @async.Mutex::Mutex()
  entered_gate.acquire()
  let release_gate = @async.Mutex::Mutex()
  release_gate.acquire()
  let run_count : Ref[Int32] = Ref(0)

  ctrl.register_action("MwFireTimerTask", async fn(wctx, ictx) {
    let rid = ictx.payload.get("record_id").unwrap().as_text().unwrap()
    run_count.val = run_count.val + 1
    // Signal test harness deterministically that Worker 1 holds the trigger lock
    entered_gate.release()
    // Block deterministically until Worker 2 has attempted poll_triggers_once
    release_gate.acquire()
    let _ = wctx.update_fact(
      "MwTimerTask",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
      Map([
        ("runs", @driver.SqlValue::Int(1L)),
        ("status", @driver.SqlValue::Text("done")),
      ]),
    )
  })

  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "MwTimerTask",
      Map([
        ("id", @driver.SqlValue::Text("t1")),
        ("status", @driver.SqlValue::Text("pending")),
        ("due_at", @driver.SqlValue::Int(10000L)),
        ("runs", @driver.SqlValue::Int(0L)),
      ]),
    )

  let w1 = @async_computations.ManagedWorker::new(
    ctrl,
    triggers=Some(trig),
    config=@async_computations.ManagedWorkerConfig::new(
      worker_id="sqlite-w1",
      trigger_lock_namespace="ns_shared",
    ),
  )
  let w2 = @async_computations.ManagedWorker::new(
    ctrl,
    triggers=Some(trig),
    config=@async_computations.ManagedWorkerConfig::new(
      worker_id="sqlite-w2",
      trigger_lock_namespace="ns_shared",
    ),
  )
  let w_other_ns = @async_computations.ManagedWorker::new(
    ctrl,
    triggers=Some(trig),
    config=@async_computations.ManagedWorkerConfig::new(
      worker_id="sqlite-w3",
      trigger_lock_namespace="ns_independent",
    ),
  )

  let mut rep1 = @async_computations.ManagedWorkerTickReport::empty()
  let mut rep2 = @async_computations.ManagedWorkerTickReport::empty()
  let mut rep3 = @async_computations.ManagedWorkerTickReport::empty()

  @async.with_task_group(async fn(group) {
    let task1 = group.spawn(async fn() { rep1 = w1.poll_triggers_once() })
    // Deterministically wait until Worker 1 holds the lock inside target_interaction
    entered_gate.acquire()
    assert_eq(sqlite.active_advisory_lock_count(), 1)
    // Worker 2 with same namespace MUST skip immediately due to lock!
    rep2 = w2.poll_triggers_once()
    assert_true(rep2.triggers_skipped_due_to_lock)
    assert_eq(rep2.trigger_outcomes.length(), 0)
    // Release Worker 1
    release_gate.release()
    task1.wait()
  })

  assert_false(rep1.triggers_skipped_due_to_lock)
  assert_eq(rep1.trigger_outcomes.length(), 1)
  assert_eq(run_count.val, 1)
  assert_eq(sqlite.active_advisory_lock_count(), 0)

  // Verify independent namespace is NOT blocked when ns_shared is held
  let held_ns = db
    .try_acquire_advisory_lock(w1.config.resolved_trigger_lock_key())
    .unwrap()
  let rep2_blocked = w2.poll_triggers_once()
  assert_true(rep2_blocked.triggers_skipped_due_to_lock)
  rep3 = w_other_ns.poll_triggers_once()
  assert_false(rep3.triggers_skipped_due_to_lock)
  held_ns.release()
  assert_eq(sqlite.active_advisory_lock_count(), 0)

  // Error-path test: inject SQL failure AFTER lock acquisition -> lock MUST be released unconditionally!
  rec_driver.fail_on_substring = Some("_ScheduledTrigger_")
  let mut saw_err = false
  try {
    let _ = w1.poll_triggers_once()
  } catch {
    @async_computations.AsyncError::Driver(_)
    | @async_computations.AsyncError::Runtime(@runtime.RuntimeError::Driver(_)) =>
      saw_err = true
    _ => fail("expected Driver error on injected trigger SQL failure")
  }
  assert_true(saw_err)
  assert_eq(sqlite.active_advisory_lock_count(), 0)

  // Subsequent poll after clearing fault acquires lock cleanly
  rec_driver.fail_on_substring = None
  let rep_after = w2.poll_triggers_once()
  assert_false(rep_after.triggers_skipped_due_to_lock)
  assert_eq(sqlite.active_advisory_lock_count(), 0)
  db.close()
}

///|
async test "ManagedWorker poll_triggers_once PG Advisory Lock dual-pool deterministic mutex and error release" {
  let _ : Unit = @driver.with_isolated_pg_db("v21_mw_pg_lock", async fn(pg_a) {
    let pg_b = @driver.PostgresDriver::open(pg_a.url(), max_connections=2)
    let rec_a = SqlRecordingDriver::new(pg_a)
    let db_a : &@driver.DatabaseDriver = rec_a
    let db_b : &@driver.DatabaseDriver = pg_b

    let schema = build_trigger_mutex_schema()
    let clock = @runtime.ManualClock::new(initial_ms=20000L)
    let ctrl_a = @runtime.Controller::new(
      schema,
      db_a,
      @kernel.Cap::mint(),
      clock~,
    )
    let trig_a = @async_computations.ScheduledTriggerEngine::new(schema, clock~)
    trig_a.attach(ctrl_a)
    ctrl_a.setup()

    let ctrl_b = @runtime.Controller::new(
      schema,
      db_b,
      @kernel.Cap::mint(),
      clock~,
    )
    let trig_b = @async_computations.ScheduledTriggerEngine::new(schema, clock~)
    trig_b.attach(ctrl_b)

    let entered_gate = @async.Mutex::Mutex()
    entered_gate.acquire()
    let release_gate = @async.Mutex::Mutex()
    release_gate.acquire()
    let exec_count : Ref[Int32] = Ref(0)

    ctrl_a.register_action("MwFireTimerTask", async fn(wctx, ictx) {
      let rid = ictx.payload.get("record_id").unwrap().as_text().unwrap()
      exec_count.val = exec_count.val + 1
      entered_gate.release()
      release_gate.acquire()
      let _ = wctx.update_fact(
        "MwTimerTask",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
        Map([("runs", @driver.SqlValue::Int(1L))]),
      )
    })
    ctrl_b.register_action("MwFireTimerTask", fn(_wctx, _ictx) {
      exec_count.val = exec_count.val + 100
    })

    let _ = ctrl_a
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "MwTimerTask",
        Map([
          ("id", @driver.SqlValue::Text("pg_t1")),
          ("status", @driver.SqlValue::Text("pending")),
          ("due_at", @driver.SqlValue::Int(20000L)),
          ("runs", @driver.SqlValue::Int(0L)),
        ]),
      )

    let worker_a = @async_computations.ManagedWorker::new(
      ctrl_a,
      triggers=Some(trig_a),
      config=@async_computations.ManagedWorkerConfig::new(
        worker_id="pg-worker-a",
        trigger_lock_namespace="pg_shared_triggers",
      ),
    )
    let worker_b = @async_computations.ManagedWorker::new(
      ctrl_b,
      triggers=Some(trig_b),
      config=@async_computations.ManagedWorkerConfig::new(
        worker_id="pg-worker-b",
        trigger_lock_namespace="pg_shared_triggers",
      ),
    )

    let mut rep_a = @async_computations.ManagedWorkerTickReport::empty()
    let mut rep_b = @async_computations.ManagedWorkerTickReport::empty()

    @async.with_task_group(async fn(group) {
      let ta = group.spawn(async fn() { rep_a = worker_a.poll_triggers_once() })
      // Deterministically wait until worker_a holds the real PG session advisory lock
      entered_gate.acquire()
      assert_eq(pg_a.active_advisory_lock_count(), 1)
      // worker_b on an independent PostgresDriver connection pool MUST skip due to PG advisory lock!
      rep_b = worker_b.poll_triggers_once()
      assert_true(rep_b.triggers_skipped_due_to_lock)
      assert_eq(rep_b.trigger_outcomes.length(), 0)
      assert_eq(pg_b.active_advisory_lock_count(), 0)
      // Release worker_a
      release_gate.release()
      ta.wait()
    })

    assert_false(rep_a.triggers_skipped_due_to_lock)
    assert_eq(rep_a.trigger_outcomes.length(), 1)
    assert_eq(exec_count.val, 1)
    assert_eq(pg_a.active_advisory_lock_count(), 0)

    // Error-path test: inject SQL failure on worker_a AFTER PG advisory lock is acquired ->
    // lock MUST be released unconditionally so worker_b immediately acquires it!
    rec_a.fail_on_substring = Some("_ScheduledTrigger_")
    let mut saw_pg_err = false
    try {
      let _ = worker_a.poll_triggers_once()
    } catch {
      @async_computations.AsyncError::Driver(_)
      | @async_computations.AsyncError::Runtime(
        @runtime.RuntimeError::Driver(_),
      ) => saw_pg_err = true
      _ => fail("expected Driver error on injected PG trigger SQL failure")
    }
    assert_true(saw_pg_err)
    assert_eq(pg_a.active_advisory_lock_count(), 0)

    let rep_b_after = worker_b.poll_triggers_once()
    assert_false(rep_b_after.triggers_skipped_due_to_lock)
    assert_eq(pg_b.active_advisory_lock_count(), 0)

    db_b.close()
  })
}
