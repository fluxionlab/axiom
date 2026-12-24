///|
priv struct RetentionHookSpy {
  mut commit_count : Int32
  mut delete_commit_count : Int32
  mut fail_on_delete : Bool
}

///|
fn RetentionHookSpy::new(fail_on_delete~ : Bool = false) -> RetentionHookSpy {
  { commit_count: 0, delete_commit_count: 0, fail_on_delete, }
}

///|
impl @runtime.RuntimeHook for RetentionHookSpy with fn on_setup(
  _self,
  _storage,
  _driver,
) {
  ()
}

///|
impl @runtime.RuntimeHook for RetentionHookSpy with fn before_commit(
  self,
  _tx,
  events,
) {
  self.commit_count = self.commit_count + 1
  let mut has_delete = false
  for ev in events {
    if ev.kind == @core.MutationEventKind::Delete {
      has_delete = true
      break
    }
  }
  if has_delete {
    if self.fail_on_delete {
      raise @runtime.RuntimeError::ActionFailed(
        interaction="retention_hook_spy",
        message="simulated retention commit failure",
      )
    }
    self.delete_commit_count = self.delete_commit_count + 1
  }
}

///|
impl @runtime.RuntimeHook for RetentionHookSpy with fn after_commit(
  _self,
  _event_id,
  _events,
) {
  ()
}

///|
impl @runtime.RuntimeHook for RetentionHookSpy with fn on_async_scheduled(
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
fn build_retention_schema() -> @core.Schema raise @core.SchemaError {
  let bucket = @core.Entity::new("Bucket", properties=[
    @core.Property::string("name"),
    @core.Property::int(
      "ttl_count",
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="TtlEvent",
            property_name=Some("ttl_events"),
          ),
        ),
      ),
    ),
    @core.Property::int(
      "cap_count",
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="CapLog",
            property_name=Some("cap_logs"),
          ),
        ),
      ),
    ),
  ])
  let permanent = @core.Entity::new(
    "PermanentNote",
    retention=Some(@core.EntityRetention::Forever),
    properties=[
      @core.Property::string("body"),
      @core.Property::timestamp("created_at", nullable=true),
    ],
  )
  let ttl_event = @core.Entity::new(
    "TtlEvent",
    retention=Some(
      @core.EntityRetention::Ttl(
        partition_by=[],
        ttl=@core.RetentionTtl::new(
          timestamp_property="created_at",
          max_age_ms=1000L,
        ),
      ),
    ),
    properties=[
      @core.Property::string("label"),
      @core.Property::timestamp("created_at", nullable=true),
    ],
  )
  let cap_log = @core.Entity::new(
    "CapLog",
    retention=Some(
      @core.EntityRetention::Cap(
        partition_by=["tenant"],
        retain_latest=2,
        order_by=["seq"],
        ttl=Some(
          @core.RetentionTtl::new(
            timestamp_property="created_at",
            max_age_ms=5000L,
          ),
        ),
      ),
    ),
    properties=[
      @core.Property::string("tenant"),
      @core.Property::int("seq", nullable=true),
      @core.Property::timestamp("created_at", nullable=true),
      @core.Property::string("label"),
    ],
  )
  let global_cap = @core.Entity::new(
    "GlobalCapEntry",
    retention=Some(
      @core.EntityRetention::Cap(
        partition_by=[],
        retain_latest=2,
        order_by=["priority", "seq"],
        ttl=None,
      ),
    ),
    properties=[
      @core.Property::int("priority"),
      @core.Property::int("seq"),
      @core.Property::string("label"),
    ],
  )
  let ttl_rel = @core.Relation::new(
    name=Some("TtlEvent_bucket_ttlEvents_Bucket"),
    source="TtlEvent",
    source_property="bucket",
    target="Bucket",
    target_property="ttl_events",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let cap_rel = @core.Relation::new(
    name=Some("CapLog_bucket_capLogs_Bucket"),
    source="CapLog",
    source_property="bucket",
    target="Bucket",
    target_property="cap_logs",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let total_ttl = @core.RealDictionary::new(
    "total_ttl_events",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(@core.CountSpec::new(record_name="TtlEvent")),
    ),
  )
  let total_cap = @core.RealDictionary::new(
    "total_cap_logs",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(@core.CountSpec::new(record_name="CapLog")),
    ),
  )
  let total_global_cap = @core.RealDictionary::new(
    "total_global_cap",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="GlobalCapEntry"),
      ),
    ),
  )
  let record_ttl = @core.Interaction::new(
    name="RecordTtlEvent",
    action=@core.Action::new("record_ttl_event"),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "label",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
        @core.PayloadItem::new(
          "created_at",
          @core.PayloadItemType::Scalar(@core.ScalarType::Timestamp),
          required=true,
        ),
        @core.PayloadItem::new(
          "bucket_id",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
      ]),
    ),
  )
  @core.Schema::new(
    entities=[bucket, permanent, ttl_event, cap_log, global_cap],
    relations=[ttl_rel, cap_rel],
    dictionaries=[total_ttl, total_cap, total_global_cap],
    interactions=[record_ttl],
  )
}

///|
fn configure_retention_controller(ctrl : @runtime.Controller) -> Unit raise {
  @computations.register_builtin_computations_on_controller(ctrl)
  ctrl.register_action("RecordTtlEvent", async fn(write_ctx, ictx) {
    let label = ictx.payload.get("label").unwrap()
    let created_at = ictx.payload.get("created_at").unwrap()
    let bucket_id = ictx.payload.get("bucket_id").unwrap()
    let _ = write_ctx.create_fact(
      "TtlEvent",
      Map([("label", label), ("created_at", created_at), ("bucket", bucket_id)]),
    )
  })
}

///|
async fn run_retention_suite_on_driver(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let schema = build_retention_schema()
  let clock = @runtime.ManualClock::new(initial_ms=10_000L)
  let ctrl = @runtime.Controller::new(schema, driver, clock~)
  let spy = RetentionHookSpy::new()
  ctrl.register_hook(spy)
  configure_retention_controller(ctrl)
  ctrl.setup()

  let bucket = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Bucket", Map([("name", @driver.SqlValue::Text("main"))]))
  let bucket_id = bucket.id().unwrap()

  // 1. Forever entity row is never pruned even with very old timestamp
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "PermanentNote",
      Map([
        ("body", @driver.SqlValue::Text("keep-forever")),
        ("created_at", @driver.SqlValue::Int(1L)),
      ]),
    )

  // 2. TTL policy: 7 expired rows (including exact cutoff 10_000 - 1_000 = 9_000),
  //    2 fresh rows (> 9_000), and 1 NULL-timestamp row (never expired).
  for i = 0; i < 6; i = i + 1 {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TtlEvent",
        Map([
          ("label", @driver.SqlValue::Text("old_" + i.to_string())),
          ("created_at", @driver.SqlValue::Int(8_000L + i.to_int64() * 100L)),
          ("bucket", @driver.SqlValue::Text(bucket_id)),
        ]),
      )
  }
  // Exact boundary: created_at == now_ms - max_age_ms (9_000L) -> MUST be deleted (<=)
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "TtlEvent",
      Map([
        ("label", @driver.SqlValue::Text("exact_boundary")),
        ("created_at", @driver.SqlValue::Int(9_000L)),
        ("bucket", @driver.SqlValue::Text(bucket_id)),
      ]),
    )
  // Fresh rows: 9_001L and 9_800L -> MUST survive at now_ms = 10_000L
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "TtlEvent",
      Map([
        ("label", @driver.SqlValue::Text("fresh_edge")),
        ("created_at", @driver.SqlValue::Int(9_001L)),
        ("bucket", @driver.SqlValue::Text(bucket_id)),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "TtlEvent",
      Map([
        ("label", @driver.SqlValue::Text("fresh_new")),
        ("created_at", @driver.SqlValue::Int(9_800L)),
        ("bucket", @driver.SqlValue::Text(bucket_id)),
      ]),
    )
  // NULL timestamp row -> MUST survive
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "TtlEvent",
      Map([
        ("label", @driver.SqlValue::Text("null_ts")),
        ("created_at", @driver.SqlValue::Null),
        ("bucket", @driver.SqlValue::Text(bucket_id)),
      ]),
    )

  // Verify initial counts before retention
  assert_eq(
    ctrl.get_global_value("total_ttl_events"),
    Some(@driver.SqlValue::Int(10L)),
  )
  assert_eq(
    ctrl
    .find_one(
      "Bucket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(bucket_id)),
    )
    .unwrap()
    .get("ttl_count"),
    Some(@driver.SqlValue::Int(10L)),
  )

  // 3. Cap + optional TTL policy across 3 partitions (retain_latest=2, order_by=["seq"], ttl=5000ms)
  // Partition "t1": 2 TTL-expired (ts=1000, 5000) + 4 fresh (seq=10, 20, 30, 40) -> keeps seq=40, 30 (removes 4)
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "CapLog",
      Map([
        ("tenant", @driver.SqlValue::Text("t1")),
        ("seq", @driver.SqlValue::Int(999L)),
        ("created_at", @driver.SqlValue::Int(1_000L)),
        ("label", @driver.SqlValue::Text("t1_ttl_old")),
        ("bucket", @driver.SqlValue::Text(bucket_id)),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "CapLog",
      Map([
        ("tenant", @driver.SqlValue::Text("t1")),
        ("seq", @driver.SqlValue::Int(998L)),
        ("created_at", @driver.SqlValue::Int(5_000L)),
        ("label", @driver.SqlValue::Text("t1_ttl_boundary")),
        ("bucket", @driver.SqlValue::Text(bucket_id)),
      ]),
    )
  for s in [10L, 20L, 30L, 40L] {
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "CapLog",
        Map([
          ("tenant", @driver.SqlValue::Text("t1")),
          ("seq", @driver.SqlValue::Int(s)),
          ("created_at", @driver.SqlValue::Int(9_500L)),
          ("label", @driver.SqlValue::Text("t1_seq_" + s.to_string())),
          ("bucket", @driver.SqlValue::Text(bucket_id)),
        ]),
      )
  }
  // Partition "t2": 3 equal-seq rows (tie-break by id DESC) + 1 NULL-seq row (sorts last/oldest) -> keeps top 2 ids (removes 2)
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "CapLog",
      Map([
        ("id", @driver.SqlValue::Text("cap_t2_a")),
        ("tenant", @driver.SqlValue::Text("t2")),
        ("seq", @driver.SqlValue::Int(5L)),
        ("created_at", @driver.SqlValue::Int(9_500L)),
        ("label", @driver.SqlValue::Text("t2_a")),
        ("bucket", @driver.SqlValue::Text(bucket_id)),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "CapLog",
      Map([
        ("id", @driver.SqlValue::Text("cap_t2_b")),
        ("tenant", @driver.SqlValue::Text("t2")),
        ("seq", @driver.SqlValue::Int(5L)),
        ("created_at", @driver.SqlValue::Int(9_500L)),
        ("label", @driver.SqlValue::Text("t2_b")),
        ("bucket", @driver.SqlValue::Text(bucket_id)),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "CapLog",
      Map([
        ("id", @driver.SqlValue::Text("cap_t2_c")),
        ("tenant", @driver.SqlValue::Text("t2")),
        ("seq", @driver.SqlValue::Int(5L)),
        ("created_at", @driver.SqlValue::Int(9_500L)),
        ("label", @driver.SqlValue::Text("t2_c")),
        ("bucket", @driver.SqlValue::Text(bucket_id)),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "CapLog",
      Map([
        ("id", @driver.SqlValue::Text("cap_t2_null")),
        ("tenant", @driver.SqlValue::Text("t2")),
        ("seq", @driver.SqlValue::Null),
        ("created_at", @driver.SqlValue::Int(9_500L)),
        ("label", @driver.SqlValue::Text("t2_null")),
        ("bucket", @driver.SqlValue::Text(bucket_id)),
      ]),
    )
  // Partition "t3": 1 fresh row (<= retain_latest) -> kept untouched
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "CapLog",
      Map([
        ("tenant", @driver.SqlValue::Text("t3")),
        ("seq", @driver.SqlValue::Int(1L)),
        ("created_at", @driver.SqlValue::Int(9_500L)),
        ("label", @driver.SqlValue::Text("t3_only")),
        ("bucket", @driver.SqlValue::Text(bucket_id)),
      ]),
    )

  assert_eq(
    ctrl.get_global_value("total_cap_logs"),
    Some(@driver.SqlValue::Int(11L)),
  )

  // Unpartitioned pure Cap (ttl=None, multi-column order_by=["priority", "seq"], retain_latest=2)
  for
    item in [
      (1L, 100L, "p1_s100"),
      (2L, 10L, "p2_s10"),
      (2L, 20L, "p2_s20"),
      (2L, 30L, "p2_s30"),
    ] {
    let (prio, seq, lbl) = item
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "GlobalCapEntry",
        Map([
          ("priority", @driver.SqlValue::Int(prio)),
          ("seq", @driver.SqlValue::Int(seq)),
          ("label", @driver.SqlValue::Text(lbl)),
        ]),
      )
  }
  assert_eq(
    ctrl.get_global_value("total_global_cap"),
    Some(@driver.SqlValue::Int(4L)),
  )

  // Validate unknown entity name & non-positive batch_size fail fast
  let mut saw_unknown = false
  try {
    let _ = ctrl.maintain_entity_retention(entity_names=Some(["NoSuchEntity"]))
  } catch {
    @runtime.RuntimeError::Storage(
      @storage.StorageError::UnknownEntity("NoSuchEntity"),
    ) => saw_unknown = true
    _ => ()
  }
  assert_true(saw_unknown)

  let mut saw_bad_batch = false
  try {
    let _ = ctrl.maintain_entity_retention(batch_size=Some(0))
  } catch {
    @runtime.RuntimeError::Storage(@storage.StorageError::InvalidQuery(_)) =>
      saw_bad_batch = true
    _ => ()
  }
  assert_true(saw_bad_batch)

  // Run batched TTL retention ONLY for TtlEvent with batch_size=3 -> 7 expired rows = 3 batches (3 + 3 + 1)
  spy.delete_commit_count = 0
  let ttl_report = ctrl.maintain_entity_retention(
    entity_names=Some(["TtlEvent"]),
    batch_size=Some(3),
  )
  assert_eq(ttl_report.removed, 7)
  assert_eq(ttl_report.entities.length(), 1)
  assert_eq(ttl_report.entities[0].entity_name, "TtlEvent")
  assert_eq(ttl_report.entities[0].removed, 7)
  assert_eq(spy.delete_commit_count, 3)

  // Verify TtlEvent surviving rows and converged downstream Counts (global + property)
  let remaining_ttl = ctrl.find_records("TtlEvent")
  assert_eq(remaining_ttl.length(), 3)
  let ttl_labels = remaining_ttl.map(fn(r) {
    r.get("label").unwrap().as_text().unwrap()
  })
  ttl_labels.sort_by(fn(a, b) { a.lexical_compare(b) })
  assert_eq(ttl_labels, ["fresh_edge", "fresh_new", "null_ts"])
  assert_eq(
    ctrl.get_global_value("total_ttl_events"),
    Some(@driver.SqlValue::Int(3L)),
  )
  assert_eq(
    ctrl
    .find_one(
      "Bucket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(bucket_id)),
    )
    .unwrap()
    .get("ttl_count"),
    Some(@driver.SqlValue::Int(3L)),
  )

  // CapLog must still be untouched because entity_names filtered to ["TtlEvent"]
  assert_eq(ctrl.find_records("CapLog").length(), 11)

  // Now run retention across all entities with batch_size=2
  // (CapLog removes 2 TTL + 4 Cap = 6; GlobalCapEntry removes 2 pure Cap -> total 8)
  spy.delete_commit_count = 0
  let full_report = ctrl.maintain_entity_retention(batch_size=Some(2))
  assert_eq(full_report.removed, 8)
  // Forever entity is not included in report.entities
  assert_eq(full_report.entities.length(), 3)
  assert_eq(full_report.entities[0], { entity_name: "TtlEvent", removed: 0, })
  assert_eq(full_report.entities[1], { entity_name: "CapLog", removed: 6, })
  assert_eq(full_report.entities[2], {
    entity_name: "GlobalCapEntry",
    removed: 2,
  })
  assert_true(spy.delete_commit_count >= 4)

  // Verify GlobalCapEntry kept top 2 by (priority DESC, seq DESC): p2_s30, p2_s20
  let remaining_gcap = ctrl.find_records("GlobalCapEntry")
  assert_eq(remaining_gcap.length(), 2)
  let gcap_labels = remaining_gcap.map(fn(r) {
    r.get("label").unwrap().as_text().unwrap()
  })
  gcap_labels.sort_by(fn(a, b) { a.lexical_compare(b) })
  assert_eq(gcap_labels, ["p2_s20", "p2_s30"])
  assert_eq(
    ctrl.get_global_value("total_global_cap"),
    Some(@driver.SqlValue::Int(2L)),
  )

  // Forever row untouched
  assert_eq(ctrl.find_records("PermanentNote").length(), 1)

  // Verify CapLog surviving rows: t1=[seq 40, seq 30], t2=[cap_t2_c, cap_t2_b], t3=[t3_only] -> total 5
  let remaining_cap = ctrl.find_records("CapLog")
  assert_eq(remaining_cap.length(), 5)
  let cap_labels = remaining_cap.map(fn(r) {
    r.get("label").unwrap().as_text().unwrap()
  })
  cap_labels.sort_by(fn(a, b) { a.lexical_compare(b) })
  assert_eq(cap_labels, ["t1_seq_30", "t1_seq_40", "t2_b", "t2_c", "t3_only"])
  assert_eq(
    ctrl.get_global_value("total_cap_logs"),
    Some(@driver.SqlValue::Int(5L)),
  )
  assert_eq(
    ctrl
    .find_one(
      "Bucket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(bucket_id)),
    )
    .unwrap()
    .get("cap_count"),
    Some(@driver.SqlValue::Int(5L)),
  )

  // Advance injected ManualClock by 1ms -> fresh_edge (9_001L) now hits <= 9_001L cutoff and expires!
  clock.advance(1L)
  let adv_report = ctrl.maintain_entity_retention(
    entity_names=Some(["TtlEvent"]),
  )
  assert_eq(adv_report.removed, 1)
  assert_eq(
    ctrl.get_global_value("total_ttl_events"),
    Some(@driver.SqlValue::Int(2L)),
  )

  // Explicit now_ms override expires fresh_new (9_800L) without changing clock
  let override_report = ctrl.maintain_entity_retention(
    now_ms=Some(10_800L),
    entity_names=Some(["TtlEvent"]),
  )
  assert_eq(override_report.removed, 1)
  assert_eq(
    ctrl.get_global_value("total_ttl_events"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // Default dispatch config has run_retention_after_dispatch == false -> entity_retention is None
  let default_res = ctrl.dispatch(
    "RecordTtlEvent",
    @runtime.InteractionContext::new(
      payload=Map([
        ("label", @driver.SqlValue::Text("disp_default")),
        ("created_at", @driver.SqlValue::Int(1L)),
        ("bucket_id", @driver.SqlValue::Text(bucket_id)),
      ]),
    ),
  )
  assert_eq(default_res.entity_retention, None)
  // Expired row stays until maintenance runs
  assert_eq(
    ctrl.get_global_value("total_ttl_events"),
    Some(@driver.SqlValue::Int(2L)),
  )

  // 4. Optional ControllerConfig::run_retention_after_dispatch == true (success & failure isolation)
  let auto_ctrl = @runtime.Controller::new(
    schema,
    driver,
    clock~,
    config=@runtime.ControllerConfig::new(
      run_retention_after_dispatch=true,
      retention_batch_size=2,
    ),
  )
  let auto_spy = RetentionHookSpy::new(fail_on_delete=false)
  auto_ctrl.register_hook(auto_spy)
  configure_retention_controller(auto_ctrl)
  auto_ctrl.setup()

  // Success path: dispatches a fresh row, and post-commit retention automatically removes the stale "disp_default" row
  let auto_ok_res = auto_ctrl.dispatch(
    "RecordTtlEvent",
    @runtime.InteractionContext::new(
      payload=Map([
        ("label", @driver.SqlValue::Text("disp_fresh_auto")),
        ("created_at", @driver.SqlValue::Int(10_000L)),
        ("bucket_id", @driver.SqlValue::Text(bucket_id)),
      ]),
    ),
  )
  match auto_ok_res.entity_retention {
    Some(@runtime.EntityRetentionHookOutcome::Complete(rep)) =>
      assert_eq(rep.removed, 1)
    _ => fail("expected Complete retention outcome")
  }
  assert_eq(
    auto_ctrl.get_global_value("total_ttl_events"),
    Some(@driver.SqlValue::Int(2L)),
  )

  // Failure path: insert an expired row directly, arm hook to fail on Delete commit,
  // then dispatch a fresh fact -> main transaction MUST commit and NOT roll back,
  // and DispatchResult.entity_retention MUST record Failed(...)!
  let _ = auto_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "TtlEvent",
      Map([
        ("label", @driver.SqlValue::Text("will_fail_prune")),
        ("created_at", @driver.SqlValue::Int(1L)),
        ("bucket", @driver.SqlValue::Text(bucket_id)),
      ]),
    )
  auto_spy.fail_on_delete = true
  let auto_fail_res = auto_ctrl.dispatch(
    "RecordTtlEvent",
    @runtime.InteractionContext::new(
      payload=Map([
        ("label", @driver.SqlValue::Text("committed_despite_ret_fail")),
        ("created_at", @driver.SqlValue::Int(10_000L)),
        ("bucket_id", @driver.SqlValue::Text(bucket_id)),
      ]),
    ),
  )
  match auto_fail_res.entity_retention {
    Some(
      @runtime.EntityRetentionHookOutcome::Failed(
        error=@runtime.RuntimeError::ActionFailed(
          interaction="retention_hook_spy",
          ..
        ),
        ..
      ),
    ) => ()
    _ => fail("expected Failed retention outcome")
  }
  // Main fact committed and persisted despite retention failure!
  assert_true(
    auto_ctrl.find_one(
      "TtlEvent",
      @storage.MatchExp::Eq(
        "label",
        @driver.SqlValue::Text("committed_despite_ret_fail"),
      ),
    )
    is Some(_),
  )
  // Failed retention transaction rolled back cleanly so "will_fail_prune" and count remain consistent
  assert_true(
    auto_ctrl.find_one(
      "TtlEvent",
      @storage.MatchExp::Eq("label", @driver.SqlValue::Text("will_fail_prune")),
    )
    is Some(_),
  )
  assert_eq(
    auto_ctrl.get_global_value("total_ttl_events"),
    Some(@driver.SqlValue::Int(4L)),
  )
}

///|
async test "Entity.retention (Forever, Ttl, Cap+Ttl, batched deletion with injected Clock, downstream Count convergence, post-dispatch hook) on SQLite & PostgreSQL" {
  // 1. SQLite
  let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_retention_suite_on_driver(sqlite)
  sqlite.close()

  // 2. Real PostgreSQL
  let _ : Unit = @driver.with_isolated_pg_db("c2_s5", max_connections=6, async fn(
    pg,
  ) {
    let pg_drv : &@driver.DatabaseDriver = pg
    run_retention_suite_on_driver(pg_drv)
  })
}

///|
async fn run_real_dict_interop_on_driver(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let item = @core.Entity::new("Item", properties=[
    @core.Property::string("name"),
    @core.Property::int("version", nullable=true),
  ])
  let item_count = @core.RealDictionary::new(
    "item_count",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(@core.CountSpec::new(record_name="Item")),
    ),
  )
  let cas_global_seq = @core.Interaction::new(
    name="CasGlobalSeq",
    action=@core.Action::new("cas_global_seq", kind=@core.ActionKind::Update),
    visibility=@core.InteractionVisibility::Public,
  )
  let bump_item_version = @core.Interaction::new(
    name="BumpItemVersion",
    action=@core.Action::new("bump_item_version", kind=@core.ActionKind::Update),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "item_id",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
      ]),
    ),
    visibility=@core.InteractionVisibility::Public,
  )
  let schema = @core.Schema::new(entities=[item], dictionaries=[item_count], interactions=[
    cas_global_seq, bump_item_version,
  ])
  let ctrl = @runtime.Controller::new(schema, driver)
  @computations.register_builtin_computations_on_controller(ctrl)
  // Results of the atomic writes performed by the interaction handlers.
  let cas_results : Array[Bool] = []
  let increment_results : Array[@driver.SqlValue] = []
  ctrl.register_action("CasGlobalSeq", async fn(wctx, _ictx) {
    cas_results.push(
      wctx.atomic_compare_and_set(
        @storage.AtomicTarget::GlobalKey("global_seq"),
        @driver.SqlValue::Int(3L),
        @driver.SqlValue::Int(10L),
      ),
    )
  })
  ctrl.register_action("BumpItemVersion", async fn(wctx, ictx) {
    increment_results.push(
      wctx.atomic_increment(
        @storage.AtomicTarget::RecordField(
          entity="Item",
          record_id=ictx.payload.get("item_id").unwrap().as_text().unwrap(),
          property="version",
        ),
        @driver.SqlValue::Int(4L),
      ),
    )
  })
  ctrl.setup()

  // Confirm runtime & storage share the single authoritative _RealDictionary_ table
  assert_eq(
    @runtime.real_dictionary_table_name, @storage.real_dictionary_table_name,
  )

  // Global Count written by Scheduler is readable via storage.get_global_value AND ctrl.get_global_value
  let rec = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Item",
      Map([
        ("name", @driver.SqlValue::Text("book")),
        ("version", @driver.SqlValue::Int(1L)),
      ]),
    )
  assert_eq(
    ctrl.get_global_value("item_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    ctrl.storage(@kernel.Cap::mint()).get_global_value(driver, "item_count"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // Global value written via storage.atomic_increment_global is readable via ctrl.get_global_value
  assert_eq(
    ctrl
    .storage(@kernel.Cap::mint())
    .atomic_increment_global(
      @kernel.Cap::mint(),
      driver,
      "global_seq",
      @driver.SqlValue::Int(3L),
    ),
    @driver.SqlValue::Int(3L),
  )
  assert_eq(
    ctrl.get_global_value("global_seq"),
    Some(@driver.SqlValue::Int(3L)),
  )

  // ActionWriteContext::atomic_compare_and_set & ActionWriteContext::atomic_increment share the exact same table & rows
  let cas_res = ctrl.dispatch(
    "CasGlobalSeq",
    @runtime.InteractionContext::new(payload=Map([])),
  )
  assert_true(cas_res.error is None)
  assert_eq(cas_results, [true])
  assert_eq(
    ctrl.storage(@kernel.Cap::mint()).get_global_value(driver, "global_seq"),
    Some(@driver.SqlValue::Int(10L)),
  )
  let bump_res = ctrl.dispatch(
    "BumpItemVersion",
    @runtime.InteractionContext::new(
      payload=Map([("item_id", @driver.SqlValue::Text(rec.id().unwrap()))]),
    ),
  )
  assert_true(bump_res.error is None)
  assert_eq(increment_results, [@driver.SqlValue::Int(5L)])
  assert_eq(
    ctrl
    .find_one(
      "Item",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rec.id().unwrap())),
    )
    .unwrap()
    .get("version"),
    Some(@driver.SqlValue::Int(5L)),
  )
}

///|
async test "single authoritative _RealDictionary_ interop between storage.atomic, Controller::get_global_value, and global Count on SQLite & PostgreSQL" {
  let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_real_dict_interop_on_driver(sqlite)
  sqlite.close()

  let _ : Unit = @driver.with_isolated_pg_db(
    "c2_s6_interop",
    max_connections=6,
    async fn(pg) {
      let pg_drv : &@driver.DatabaseDriver = pg
      run_real_dict_interop_on_driver(pg_drv)
    },
  )
}
