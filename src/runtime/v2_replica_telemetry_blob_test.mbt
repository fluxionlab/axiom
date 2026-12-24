///|
priv suberror TelemetryTestFault {
  SinkDown(String)
}

///|
/// SQL-intercepting wrapper driver counting every query, execute, and transaction
/// routed to a primary or read-replica driver.
priv struct ReplicaCountingDriver {
  inner : &@driver.DatabaseDriver
  mut query_count : Int32
  mut execute_count : Int32
  mut tx_count : Int32
  sqls : Array[String]
}

///|
fn ReplicaCountingDriver::wrap(
  inner : &@driver.DatabaseDriver,
) -> ReplicaCountingDriver {
  { inner, query_count: 0, execute_count: 0, tx_count: 0, sqls: [], }
}

///|
fn ReplicaCountingDriver::reset(self : ReplicaCountingDriver) -> Unit {
  self.query_count = 0
  self.execute_count = 0
  self.tx_count = 0
  self.sqls.clear()
}

///|
fn ReplicaCountingDriver::total_ops(self : ReplicaCountingDriver) -> Int32 {
  self.query_count + self.execute_count + self.tx_count
}

///|
impl @driver.DatabaseDriver for ReplicaCountingDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for ReplicaCountingDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for ReplicaCountingDriver with fn query(
  self,
  sql,
  params,
) {
  self.query_count = self.query_count + 1
  self.sqls.push(sql)
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for ReplicaCountingDriver with fn execute(
  self,
  sql,
  params,
) {
  self.execute_count = self.execute_count + 1
  self.sqls.push(sql)
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for ReplicaCountingDriver with fn begin_transaction(
  self,
  iso,
) {
  self.tx_count = self.tx_count + 1
  self.inner.begin_transaction(iso)
}

///|
impl @driver.DatabaseDriver for ReplicaCountingDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for ReplicaCountingDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for ReplicaCountingDriver with fn close(self) {
  self.inner.close()
}

///|
impl @driver.DatabaseDriver for ReplicaCountingDriver with fn try_acquire_advisory_lock(
  self,
  key,
) {
  self.inner.try_acquire_advisory_lock(key)
}

///|
priv struct FailingTelemetrySink {
  mut attempts : Int32
}

///|
fn FailingTelemetrySink::new() -> FailingTelemetrySink {
  { attempts: 0, }
}

///|
impl @runtime.TelemetrySink for FailingTelemetrySink with fn emit(self, _event) {
  self.attempts = self.attempts + 1
  raise TelemetryTestFault::SinkDown("simulated telemetry backend outage")
}

///|
fn make_rt_random_key(seed : UInt32, target_bytes : Int32) -> String {
  let alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
  let mut state = seed
  let buf = StringBuilder()
  for _i = 0; _i < target_bytes; _i = _i + 1 {
    state = state + 0x6D2B79F5U
    let mut t = state
    t = (t ^ (t >> 15)) * (t | 1U)
    t = t ^ (t + (t ^ (t >> 7)) * (t | 61U))
    let r = t ^ (t >> 14)
    let idx = (r & 63U).reinterpret_as_int()
    buf.write_char(alphabet.code_unit_at(idx).to_int().unsafe_to_char())
  }
  buf.to_string()
}

///|
fn assert_replica_routing_oracle(
  primary_ops : Int32,
  replica_queries : Int32,
  replica_txs : Int32,
  expect_replica : Bool,
) -> Unit raise {
  if expect_replica {
    if primary_ops != 0 {
      fail(
        "replica routing oracle violation: expected primary_ops == 0, got " +
        primary_ops.to_string(),
      )
    }
    if replica_queries < 2 {
      fail(
        "replica routing oracle violation: expected replica_queries >= 2 (condition + data query), got " +
        replica_queries.to_string(),
      )
    }
    if replica_txs != 0 {
      fail(
        "replica routing oracle violation: expected zero transactions on replica, got " +
        replica_txs.to_string(),
      )
    }
  } else if replica_queries != 0 || replica_txs != 0 {
    fail(
      "replica routing oracle violation: expected 0 replica ops for strong/write path, got queries=" +
      replica_queries.to_string() +
      ", txs=" +
      replica_txs.to_string(),
    )
  }
}

///|
fn assert_telemetry_event_oracle(
  events : Array[@runtime.TelemetryEvent],
  expected_count : Int32,
  forbidden_secrets : Array[String],
) -> Unit raise {
  if events.length() != expected_count {
    fail(
      "telemetry oracle violation: expected " +
      expected_count.to_string() +
      " telemetry events, got " +
      events.length().to_string(),
    )
  }
  for ev in events {
    for secret in forbidden_secrets {
      if ev.payload_json.contains(secret) {
        fail(
          "telemetry oracle violation: @secret token '" +
          secret +
          "' leaked into TelemetryEvent.payload_json",
        )
      }
    }
  }
}

///|
async fn verify_controller_long_idempotency(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let item = @core.Entity::new("LongIdemItem", properties=[
    @core.Property::string("code"),
  ])
  let create_inter = @core.Interaction::public(
    name="create_long_idem_item",
    action=@core.Action::new(
      "create_long_idem_item",
      kind=@core.ActionKind::Create,
    ),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "req_key",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
        ),
        @core.PayloadItem::new(
          "code",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
        ),
      ]),
    ),
    idempotency=Some(
      @core.IdempotencySpec::new(
        "payload.req_key",
        scope=@core.IdempotencyScope::InteractionScope,
      ),
    ),
  )
  let webhook_es = @core.EventSource::new(
    "long_key_webhook",
    @core.interaction_event_entity_name,
    idempotency=Some(
      @core.IdempotencySpec::new(
        "payload.req_key",
        scope=@core.IdempotencyScope::EventSourceScope,
      ),
    ),
  )
  let schema = @core.Schema::new(entities=[item], interactions=[create_inter], event_sources=[
    webhook_es,
  ])
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    clock=@runtime.ManualClock::new(initial_ms=50_000L),
  )
  ctrl.setup()

  let mut action_runs = 0
  ctrl.register_action("create_long_idem_item", async fn(wctx, ctx) {
    action_runs = action_runs + 1
    let code = match ctx.payload.get("code") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let _ = wctx.create_fact(
      "LongIdemItem",
      Map([("code", @driver.SqlValue::Text(code))]),
    )
  })
  ctrl.register_after_dispatch("create_long_idem_item", async fn(actx) {
    let _ = actx.count("LongIdemItem")
    Map([("receipt", Json::string("ok-9kb"))])
  })

  // 9,000-byte uncompressible random business idempotency key
  let key_9kb = make_rt_random_key(0xC301U, 9000) + "-tail"
  let r1 = ctrl.dispatch(
    "create_long_idem_item",
    @runtime.InteractionContext::new(
      payload=Map([
        ("req_key", @driver.SqlValue::Text(key_9kb)),
        ("code", @driver.SqlValue::Text("ITEM-1")),
      ]),
    ),
  )
  assert_eq(r1.outcome, Some(@runtime.DispatchOutcome::Applied))
  assert_eq(action_runs, 1)
  assert_eq(
    r1.after_dispatch_context.get("receipt"),
    Some(Json::string("ok-9kb")),
  )

  // Replay with identical 9KB key -> short-circuits cleanly without re-running action
  let r2 = ctrl.dispatch(
    "create_long_idem_item",
    @runtime.InteractionContext::new(
      payload=Map([
        ("req_key", @driver.SqlValue::Text(key_9kb)),
        ("code", @driver.SqlValue::Text("ITEM-DUPLICATE")),
      ]),
    ),
  )
  assert_eq(r2.outcome, Some(@runtime.DispatchOutcome::Replayed))
  assert_eq(r2.event_id, r1.event_id)
  assert_eq(action_runs, 1)
  assert_eq(
    r2.after_dispatch_context.get("receipt"),
    Some(Json::string("ok-9kb")),
  )

  // Pre-claimed InFlight 9KB key -> raises typed Idempotency(InFlight)
  let inflight_9kb = make_rt_random_key(0xC302U, 9100)
  @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(tx) {
    ctrl.claim_idempotency_in_tx(
      @kernel.Cap::mint(),
      tx,
      "interaction:create_long_idem_item",
      inflight_9kb,
    )
  })
  let mut got_inflight = false
  let _ = ctrl.dispatch(
    "create_long_idem_item",
    @runtime.InteractionContext::new(
      payload=Map([
        ("req_key", @driver.SqlValue::Text(inflight_9kb)),
        ("code", @driver.SqlValue::Text("ITEM-BLOCKED")),
      ]),
    ),
  ) catch {
    @runtime.RuntimeError::Idempotency(
      code=@runtime.IdempotencyErrorCode::InFlight,
      ..
    ) => {
      got_inflight = true
      r1
    }
    _ => fail("expected Idempotency(InFlight)")
  }
  assert_true(got_inflight)

  // EventSource with 9KB key apply + replay
  let es_key_9kb = make_rt_random_key(0xC303U, 9200)
  let es1 = ctrl.dispatch_event_source(
    "long_key_webhook",
    @runtime.InteractionContext::new(
      payload=Map([("req_key", @driver.SqlValue::Text(es_key_9kb))]),
    ),
  )
  assert_eq(es1.outcome, Some(@runtime.DispatchOutcome::Applied))
  let es2 = ctrl.dispatch_event_source(
    "long_key_webhook",
    @runtime.InteractionContext::new(
      payload=Map([("req_key", @driver.SqlValue::Text(es_key_9kb))]),
    ),
  )
  assert_eq(es2.outcome, Some(@runtime.DispatchOutcome::Replayed))
  assert_eq(es2.event_id, es1.event_id)
}

///|
async test "Controller >8KB idempotency dispatch/replay/in-flight (SQLite + PG 18.4)" {
  let sqlite = @driver.SqliteDriver::open_memory()
  verify_controller_long_idempotency(sqlite)
  @driver.DatabaseDriver::close(sqlite)

  @driver.with_isolated_pg_db("m03_c03_01_ctrl_idem", max_connections=6, async fn(
    pg,
  ) {
    verify_controller_long_idempotency(pg)
  })
}

///|
async fn verify_read_replica_routing(
  base_driver : &@driver.DatabaseDriver,
) -> Unit {
  // Confirm ControllerConfig remains pure #derive(Eq, Debug)
  assert_eq(
    @runtime.ControllerConfig::default(),
    @runtime.ControllerConfig::new(),
  )

  let article = @core.Entity::new("Article", properties=[
    @core.Property::string("title"),
    @core.Property::boolean("published"),
  ])
  let get_replica = @core.Interaction::new(
    name="get_articles_replica",
    action=@core.Action::new("get_articles_replica", kind=@core.ActionKind::Get),
    conditions=Some(
      @core.Conditions::single(
        @core.Condition::new(
          "allow_replica_reader",
          handler_name=Some("allow_replica_reader"),
        ),
      ),
    ),
    data=Some(@core.Data::new("Article")),
    persistence=@core.EventPersistence::TelemetryStream,
    read_consistency=@core.ReadConsistency::Replica(
      max_staleness_ms=Some(5000L),
    ),
  )
  let get_strong = @core.Interaction::public(
    name="get_articles_strong",
    action=@core.Action::new("get_articles_strong", kind=@core.ActionKind::Get),
    data=Some(@core.Data::new("Article")),
    read_consistency=@core.ReadConsistency::Primary,
  )
  let create_article = @core.Interaction::public(
    name="create_article",
    action=@core.Action::new("create_article", kind=@core.ActionKind::Create),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "title",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
        ),
      ]),
    ),
  )
  let schema = @core.Schema::new(entities=[article], interactions=[
    get_replica, get_strong, create_article,
  ])
  assert_eq(
    schema.plan().find_interaction_plan("get_articles_replica").unwrap().route_to_read_replica,
    true,
  )
  assert_eq(
    schema.plan().find_interaction_plan("get_articles_strong").unwrap().route_to_read_replica,
    false,
  )

  let primary_proxy = ReplicaCountingDriver::wrap(base_driver)
  let replica_proxy = ReplicaCountingDriver::wrap(base_driver)
  let rep_sink = @runtime.InMemoryTelemetrySink::new()
  let ctrl = @runtime.Controller::new(
    schema,
    primary_proxy,
    @kernel.Cap::mint(),
    read_replica_driver=Some(replica_proxy),
    telemetry_sink=Some(rep_sink),
  )
  ctrl.register_condition("allow_replica_reader", async fn(cctx) {
    // Performs a DB query inside admission condition -> MUST also execute on replica_proxy!
    let cnt = cctx.count("Article")
    cnt >= 1L
  })
  ctrl.setup()
  ctrl.register_action("create_article", async fn(wctx, ctx) {
    let title = match ctx.payload.get("title") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let _ = wctx.create_fact(
      "Article",
      Map([
        ("title", @driver.SqlValue::Text(title)),
        ("published", @driver.SqlValue::Bool(true)),
      ]),
    )
  })

  // 1. Write interaction MUST go to primary (replica == 0)
  primary_proxy.reset()
  replica_proxy.reset()
  let _ = ctrl.dispatch(
    "create_article",
    @runtime.InteractionContext::new(
      payload=Map([("title", @driver.SqlValue::Text("Axiom v2 Replica"))]),
    ),
  )
  assert_true(primary_proxy.tx_count >= 1)
  assert_replica_routing_oracle(
    primary_proxy.total_ops(),
    replica_proxy.query_count,
    replica_proxy.tx_count,
    false,
  )

  // 2. ReadOnlyQuery + ReadConsistency::Replica + TelemetryStream + replica configured -> primary == 0, replica >= 2, telemetry == 1
  primary_proxy.reset()
  replica_proxy.reset()
  rep_sink.clear()
  let res_rep = ctrl.dispatch(
    "get_articles_replica",
    @runtime.InteractionContext::new(),
  )
  assert_eq(res_rep.read_only, true)
  assert_eq(res_rep.data.length(), 1)
  assert_eq(rep_sink.events().length(), 1)
  assert_eq(rep_sink.events()[0].interaction_name, "get_articles_replica")
  assert_eq(rep_sink.events()[0].read_only, true)
  assert_replica_routing_oracle(
    primary_proxy.total_ops(),
    replica_proxy.query_count,
    replica_proxy.tx_count,
    true,
  )

  // 3. ReadOnlyQuery + ReadConsistency::Strong -> primary >= 1, replica == 0
  primary_proxy.reset()
  replica_proxy.reset()
  let res_strong = ctrl.dispatch(
    "get_articles_strong",
    @runtime.InteractionContext::new(),
  )
  assert_eq(res_strong.read_only, true)
  assert_eq(res_strong.data.length(), 1)
  assert_true(primary_proxy.query_count >= 1)
  assert_replica_routing_oracle(
    primary_proxy.total_ops(),
    replica_proxy.query_count,
    replica_proxy.tx_count,
    false,
  )

  // 4. Clearing read_replica_driver safely falls back to primary
  ctrl.set_read_replica_driver(None)
  assert_true(ctrl.read_replica_driver(@kernel.Cap::mint()) is None)
  primary_proxy.reset()
  replica_proxy.reset()
  let res_fallback = ctrl.dispatch(
    "get_articles_replica",
    @runtime.InteractionContext::new(),
  )
  assert_eq(res_fallback.read_only, true)
  assert_eq(res_fallback.data.length(), 1)
  assert_true(primary_proxy.query_count >= 2)
  assert_eq(replica_proxy.total_ops(), 0)
}

///|
async test "Controller read_replica_driver routing + SQL interceptor + bad-truth self-check (SQLite + PG 18.4)" {
  let sqlite = @driver.SqliteDriver::open_memory()
  verify_read_replica_routing(sqlite)
  @driver.DatabaseDriver::close(sqlite)

  @driver.with_isolated_pg_db("m03_c03_03_replica", max_connections=6, async fn(
    pg,
  ) {
    verify_read_replica_routing(pg)
  })

  // Bad-truth sensitivity self-check: if a broken router sends Replica queries to primary,
  // our oracle MUST turn RED immediately!
  let mut caught_bad_route = false
  assert_replica_routing_oracle(2, 0, 0, true) catch {
    _ => caught_bad_route = true
  }
  assert_true(caught_bad_route)

  let mut caught_strong_leak = false
  assert_replica_routing_oracle(0, 1, 0, false) catch {
    _ => caught_strong_leak = true
  }
  assert_true(caught_strong_leak)
}

///|
async fn verify_telemetry_sink_contract(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let metric = @core.Entity::new("MetricItem", properties=[
    @core.Property::string("label"),
  ])
  let get_tel = @core.Interaction::public(
    name="get_metrics_telemetry",
    action=@core.Action::new(
      "get_metrics_telemetry",
      kind=@core.ActionKind::Get,
    ),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "query_tag",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
        ),
        @core.PayloadItem::new(
          "api_secret",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          sensitivity=@core.FieldSensitivity::Secret,
        ),
      ]),
    ),
    data=Some(@core.Data::new("MetricItem")),
    persistence=@core.EventPersistence::TelemetryStream,
  )
  let create_tel = @core.Interaction::public(
    name="create_metric_telemetry",
    action=@core.Action::new(
      "create_metric_telemetry",
      kind=@core.ActionKind::Create,
    ),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "label",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
        ),
        @core.PayloadItem::new(
          "admin_pin",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          sensitivity=@core.FieldSensitivity::Secret,
        ),
      ]),
    ),
    persistence=@core.EventPersistence::TelemetryStream,
  )
  let es_tel = @core.EventSource::new(
    "ping_telemetry_es",
    @core.interaction_event_entity_name,
    persistence=@core.EventPersistence::TelemetryStream,
  )
  let schema = @core.Schema::new(
    entities=[metric],
    interactions=[get_tel, create_tel],
    event_sources=[es_tel],
  )
  assert_eq(
    schema.plan().find_interaction_plan("get_metrics_telemetry").unwrap().emit_telemetry,
    true,
  )
  assert_eq(
    schema.plan().find_interaction_plan("create_metric_telemetry").unwrap().persist_interaction_event,
    false,
  )

  let sink = @runtime.InMemoryTelemetrySink::new()
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    clock=@runtime.ManualClock::new(initial_ms=70_000L),
    telemetry_sink=Some(sink),
  )
  ctrl.setup()
  ctrl.register_action("create_metric_telemetry", async fn(wctx, ctx) {
    let label = match ctx.payload.get("label") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let _ = wctx.create_fact(
      "MetricItem",
      Map([("label", @driver.SqlValue::Text(label))]),
    )
  })

  // 1. Write interaction with TelemetryStream -> commits fact, writes 0 _InteractionEvent_, emits redacted telemetry
  let wres = ctrl.dispatch(
    "create_metric_telemetry",
    @runtime.InteractionContext::new(
      user_id=Some("u_tel"),
      payload=Map([
        ("label", @driver.SqlValue::Text("cpu")),
        ("admin_pin", @driver.SqlValue::Text("SUPER_SECRET_PIN_999")),
      ]),
    ),
  )
  assert_eq(wres.read_only, false)
  assert_eq(ctrl.count("MetricItem"), 1L)
  assert_eq(ctrl.count(@core.interaction_event_entity_name), 0L)
  let evs1 = sink.events()
  assert_telemetry_event_oracle(evs1, 1, ["admin_pin", "SUPER_SECRET_PIN_999"])
  assert_eq(evs1[0].interaction_name, "create_metric_telemetry")
  assert_eq(evs1[0].is_event_source, false)
  assert_eq(evs1[0].user_id, Some("u_tel"))
  assert_eq(evs1[0].read_only, false)
  assert_true(evs1[0].mutation_count >= 1)
  assert_true(evs1[0].payload_json.contains("cpu"))

  // 2. Read-only Get with TelemetryStream -> returns data, writes 0 _InteractionEvent_, emits redacted telemetry
  let rres = ctrl.dispatch(
    "get_metrics_telemetry",
    @runtime.InteractionContext::new(
      user_id=Some("u_reader"),
      payload=Map([
        ("query_tag", @driver.SqlValue::Text("dashboard")),
        ("api_secret", @driver.SqlValue::Text("TOP_SECRET_API_KEY")),
      ]),
    ),
  )
  assert_eq(rres.read_only, true)
  assert_eq(rres.data.length(), 1)
  assert_eq(ctrl.count(@core.interaction_event_entity_name), 0L)
  let evs2 = sink.events()
  assert_telemetry_event_oracle(evs2, 2, [
    "admin_pin", "SUPER_SECRET_PIN_999", "api_secret", "TOP_SECRET_API_KEY",
  ])
  assert_eq(evs2[1].interaction_name, "get_metrics_telemetry")
  assert_eq(evs2[1].read_only, true)
  assert_eq(evs2[1].result_count, 1)
  assert_eq(evs2[1].mutation_count, 0)
  assert_true(evs2[1].payload_json.contains("dashboard"))

  // 3. EventSource with TelemetryStream -> emits telemetry with is_event_source == true
  let _ = ctrl.dispatch_event_source(
    "ping_telemetry_es",
    @runtime.InteractionContext::new(
      payload=Map([("source", @driver.SqlValue::Text("heartbeat"))]),
    ),
  )
  assert_eq(ctrl.count(@core.interaction_event_entity_name), 0L)
  let evs3 = sink.events()
  assert_eq(evs3.length(), 3)
  assert_eq(evs3[2].interaction_name, "ping_telemetry_es")
  assert_eq(evs3[2].is_event_source, true)
  assert_true(evs3[2].payload_json.contains("heartbeat"))

  // 4. BusinessTransactionScope: deferred telemetry emitted ONLY on commit, NEVER on rollback
  sink.clear()
  let mut bt_rolled_back = false
  let _ = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::default(),
    async fn(bt) {
      let _ = bt.dispatch(
        "create_metric_telemetry",
        @runtime.InteractionContext::new(
          payload=Map([
            ("label", @driver.SqlValue::Text("should_rollback")),
            ("admin_pin", @driver.SqlValue::Text("SECRET_RB")),
          ]),
        ),
      )
      raise TelemetryTestFault::SinkDown("force rollback")
    },
  ) catch {
    _ => {
      bt_rolled_back = true
      { value: (), dispatch_results: [], entity_retention: None, }
    }
  }
  assert_true(bt_rolled_back)
  assert_eq(sink.events().length(), 0)
  assert_eq(ctrl.count("MetricItem"), 1L)

  let _ = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::default(),
    async fn(bt) {
      let _ = bt.dispatch(
        "create_metric_telemetry",
        @runtime.InteractionContext::new(
          payload=Map([
            ("label", @driver.SqlValue::Text("bt_committed")),
            ("admin_pin", @driver.SqlValue::Text("SECRET_BT_COMMIT")),
          ]),
        ),
      )
    },
  )
  assert_eq(ctrl.count("MetricItem"), 2L)
  assert_telemetry_event_oracle(sink.events(), 1, [
    "admin_pin", "SECRET_BT_COMMIT",
  ])

  // 5. Fault isolation: throwing TelemetrySink::emit MUST NOT roll back committed write tx!
  let bad_sink = FailingTelemetrySink::new()
  ctrl.set_telemetry_sink(Some(bad_sink))
  let res_after_sink_err = ctrl.dispatch(
    "create_metric_telemetry",
    @runtime.InteractionContext::new(
      payload=Map([
        ("label", @driver.SqlValue::Text("survived_sink_failure")),
        ("admin_pin", @driver.SqlValue::Text("PIN_HIDDEN")),
      ]),
    ),
  )
  assert_eq(res_after_sink_err.read_only, false)
  assert_eq(bad_sink.attempts, 1)
  assert_eq(ctrl.count("MetricItem"), 3L)

  // Read-only dispatch also succeeds cleanly when TelemetrySink raises
  let ro_after_sink_err = ctrl.dispatch(
    "get_metrics_telemetry",
    @runtime.InteractionContext::new(
      payload=Map([
        ("query_tag", @driver.SqlValue::Text("still_works")),
        ("api_secret", @driver.SqlValue::Text("KEY_HIDDEN")),
      ]),
    ),
  )
  assert_eq(ro_after_sink_err.data.length(), 3)
  assert_eq(bad_sink.attempts, 2)
}

///|
async test "Pluggable TelemetrySink delivery, @secret redaction & fault isolation (SQLite + PG 18.4 + bad-truth self-check)" {
  let sqlite = @driver.SqliteDriver::open_memory()
  verify_telemetry_sink_contract(sqlite)
  @driver.DatabaseDriver::close(sqlite)

  @driver.with_isolated_pg_db("m03_c03_04_telemetry", max_connections=6, async fn(
    pg,
  ) {
    verify_telemetry_sink_contract(pg)
  })

  // Bad-truth sensitivity self-check: leaking a secret into TelemetryEvent.payload_json
  // MUST fail our oracle immediately!
  let leaked_event : @runtime.TelemetryEvent = {
    interaction_name: "leaky",
    is_event_source: false,
    event_id: "",
    user_id: None,
    payload_json: "{\"api_secret\":\"TOP_SECRET_API_KEY\"}",
    read_only: true,
    result_count: 1,
    mutation_count: 0,
    occurred_at_ms: 1L,
  }
  let mut caught_secret_leak = false
  assert_telemetry_event_oracle([leaked_event], 1, [
    "api_secret", "TOP_SECRET_API_KEY",
  ]) catch {
    _ => caught_secret_leak = true
  }
  assert_true(caught_secret_leak)
}

///|
async fn verify_controller_blob_offloading(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let canvas = @core.Entity::new("CanvasDoc", properties=[
    @core.Property::string("name"),
    @core.Property::string(
      "snapshot",
      storage_mode=@core.StorageMode::ExternalBlobRef(max_inline_bytes=64),
    ),
  ])
  let upload_inter = @core.Interaction::public(
    name="upload_canvas_snapshot",
    action=@core.Action::new(
      "upload_canvas_snapshot",
      kind=@core.ActionKind::Create,
    ),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "name",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
        ),
        @core.PayloadItem::new(
          "raw_snapshot",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          storage_mode=@core.StorageMode::ExternalBlobRef(max_inline_bytes=64),
        ),
        @core.PayloadItem::new(
          "secret_blob",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          sensitivity=@core.FieldSensitivity::Secret,
          storage_mode=@core.StorageMode::ExternalBlobRef(max_inline_bytes=16),
        ),
      ]),
    ),
  )
  let schema = @core.Schema::new(entities=[canvas], interactions=[upload_inter])
  assert_eq(
    schema.plan().find_interaction_plan("upload_canvas_snapshot").unwrap().external_blob_payload_items,
    ["raw_snapshot", "secret_blob"],
  )

  // 1. Default auto-provisioned InMemoryBlobStore when blob_store is omitted
  let default_ctrl = @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
  )
  assert_true(default_ctrl.blob_store(@kernel.Cap::mint()) is Some(_))

  // 2. Explicit InMemoryBlobStore wired through Controller::new
  let store = @storage.InMemoryBlobStore::new()
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    clock=@runtime.ManualClock::new(initial_ms=80_000L),
    blob_store=Some(store),
  )
  ctrl.setup()
  ctrl.register_action("upload_canvas_snapshot", async fn(wctx, ctx) {
    let name = match ctx.payload.get("name") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let snap = match ctx.payload.get("raw_snapshot") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let _ = wctx.create_fact(
      "CanvasDoc",
      Map([
        ("name", @driver.SqlValue::Text(name)),
        ("snapshot", @driver.SqlValue::Text(snap)),
      ]),
    )
  })

  // 2a. Small payload (<= 64 bytes) stays inline in BOTH _InteractionEvent_.payload_json AND CanvasDoc.snapshot
  let small_snap = "small-canvas-payload"
  let secret_val = "SECRET_NEVER_OFFLOAD_OR_PERSIST_0123456789"
  let r_small = ctrl.dispatch(
    "upload_canvas_snapshot",
    @runtime.InteractionContext::new(
      payload=Map([
        ("name", @driver.SqlValue::Text("small")),
        ("raw_snapshot", @driver.SqlValue::Text(small_snap)),
        ("secret_blob", @driver.SqlValue::Text(secret_val)),
      ]),
    ),
  )
  assert_eq(store.len(), 0)
  let ev_small = ctrl
    .find_one(
      @core.interaction_event_entity_name,
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(r_small.event_id)),
    )
    .unwrap()
  let ev_small_json = match ev_small.get("payload_json") {
    Some(@driver.SqlValue::Text(s)) => s
    _ => fail("expected payload_json")
  }
  assert_true(ev_small_json.contains(small_snap))
  assert_true(!ev_small_json.contains("secret_blob"))
  assert_true(!ev_small_json.contains(secret_val))

  // 2b. Oversized payload (> 64 bytes) offloads in BOTH _InteractionEvent_.payload_json AND CanvasDoc.snapshot,
  //     and content-addressed InMemoryBlobStore deduplicates identical bytes to 1 blob entry!
  let big_snap = make_rt_random_key(0xB501U, 180)
  let r_big = ctrl.dispatch(
    "upload_canvas_snapshot",
    @runtime.InteractionContext::new(
      payload=Map([
        ("name", @driver.SqlValue::Text("big")),
        ("raw_snapshot", @driver.SqlValue::Text(big_snap)),
        ("secret_blob", @driver.SqlValue::Text(secret_val)),
      ]),
    ),
  )
  // Both payload_json and CanvasDoc.snapshot stored the same 180-byte content -> deduplicated to 1 URI;
  // secret_blob was stripped BEFORE blob offload -> NEVER stored in ExternalBlobStore!
  assert_eq(store.len(), 1)
  let secret_uri = @storage.external_blob_uri_prefix +
    @core.sha256_hex(secret_val)
  assert_eq(store.contains(secret_uri), false)

  // Verify _InteractionEvent_.payload_json contains ExternalBlobDescriptor JSON for raw_snapshot
  let ev_big = ctrl
    .find_one(
      @core.interaction_event_entity_name,
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(r_big.event_id)),
    )
    .unwrap()
  let ev_big_json = match ev_big.get("payload_json") {
    Some(@driver.SqlValue::Text(s)) => s
    _ => fail("expected payload_json")
  }
  assert_true(!ev_big_json.contains(big_snap))
  assert_true(!ev_big_json.contains(secret_val))
  let parsed_payload = @json.parse(ev_big_json)
  let raw_snap_json = match parsed_payload {
    Object(map) =>
      match map.get("raw_snapshot") {
        Some(v) => v
        None => fail("missing raw_snapshot in payload_json")
      }
    _ => fail("expected JSON object payload_json")
  }
  let payload_desc = @storage.ExternalBlobDescriptor::from_json(raw_snap_json).unwrap()
  assert_eq(payload_desc.byte_length, 180)
  assert_eq(payload_desc.sha256, @core.sha256_hex(big_snap))
  let loaded_from_payload = @storage.ExternalBlobStore::get(
    store,
    payload_desc.uri,
  ).unwrap()
  assert_eq(@storage.utf8_decode_bytes(loaded_from_payload), Some(big_snap))

  // Verify CanvasDoc.snapshot persisted column also holds canonical ExternalBlobDescriptor
  let doc_big = ctrl
    .find_one(
      "CanvasDoc",
      @storage.MatchExp::Eq("name", @driver.SqlValue::Text("big")),
    )
    .unwrap()
  let doc_snap_text = match doc_big.get("snapshot") {
    Some(@driver.SqlValue::Text(s)) => s
    _ => fail("expected snapshot text")
  }
  let col_desc = @storage.ExternalBlobDescriptor::parse(doc_snap_text).unwrap()
  assert_eq(col_desc, payload_desc)
}

///|
async test "Controller ExternalBlobStore column & _InteractionEvent_.payload_json offloading (SQLite + PG 18.4 + bad-truth self-check)" {
  let sqlite = @driver.SqliteDriver::open_memory()
  verify_controller_blob_offloading(sqlite)
  @driver.DatabaseDriver::close(sqlite)

  @driver.with_isolated_pg_db("m03_c03_05_ctrl_blob", max_connections=6, async fn(
    pg,
  ) {
    verify_controller_blob_offloading(pg)
  })

  // Bad-truth sensitivity self-check: if payload_json kept raw_snapshot inline as a String,
  // ExternalBlobDescriptor::from_json MUST reject it (None)
  let bad_payload_json = @json.parse(
    "{\"raw_snapshot\":\"inline-unoffloaded-giant-string\"}",
  )
  let raw_val = match bad_payload_json {
    Object(m) => m.get("raw_snapshot").unwrap()
    _ => fail("expected object")
  }
  assert_true(@storage.ExternalBlobDescriptor::from_json(raw_val) is None)
}
