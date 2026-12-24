///|
priv struct Rt22SqlEntry {
  kind : String
  sql : String
  rows_returned : Int32
}

///|
priv struct Rt22SqlLog {
  entries : Array[Rt22SqlEntry]
  mut tx_begins : Int32
}

///|
fn Rt22SqlLog::new() -> Rt22SqlLog {
  { entries: [], tx_begins: 0, }
}

///|
fn Rt22SqlLog::clear(self : Rt22SqlLog) -> Unit {
  self.entries.clear()
  self.tx_begins = 0
}

///|
fn rt22_classify_sql(sql : String) -> String {
  let t = sql.trim().to_owned()
  if t.has_prefix("SELECT") || t.has_prefix("WITH") {
    "SELECT"
  } else if t.has_prefix("UPDATE") {
    "UPDATE"
  } else if t.has_prefix("INSERT") {
    "INSERT"
  } else if t.has_prefix("DELETE") {
    "DELETE"
  } else {
    "OTHER"
  }
}

///|
fn Rt22SqlLog::record(
  self : Rt22SqlLog,
  sql : String,
  rows_returned : Int32,
) -> Unit {
  self.entries.push({ kind: rt22_classify_sql(sql), sql, rows_returned, })
}

///|
fn Rt22SqlLog::count_kind(self : Rt22SqlLog, kind : String) -> Int32 {
  let mut c = 0
  for e in self.entries {
    if e.kind == kind {
      c = c + 1
    }
  }
  c
}

///|
fn Rt22SqlLog::max_select_rows(self : Rt22SqlLog) -> Int32 {
  let mut mx = 0
  for e in self.entries {
    if e.kind == "SELECT" && e.rows_returned > mx {
      mx = e.rows_returned
    }
  }
  mx
}

///|
priv struct Rt22SpyTx {
  inner : &@driver.TransactionConn
  log : Rt22SqlLog
}

///|
impl @driver.TransactionConn for Rt22SpyTx with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for Rt22SpyTx with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for Rt22SpyTx with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @driver.TransactionConn for Rt22SpyTx with fn query(self, sql, params) {
  let rows = self.inner.query(sql, params)
  self.log.record(sql, rows.length())
  rows
}

///|
impl @driver.TransactionConn for Rt22SpyTx with fn execute(self, sql, params) {
  let res = self.inner.execute(sql, params)
  self.log.record(sql, 0)
  res
}

///|
impl @driver.TransactionConn for Rt22SpyTx with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for Rt22SpyTx with fn rollback_to_savepoint(
  self,
  name,
) {
  self.inner.rollback_to_savepoint(name)
}

///|
impl @driver.TransactionConn for Rt22SpyTx with fn release_savepoint(self, name) {
  self.inner.release_savepoint(name)
}

///|
priv struct Rt22SpyDriver {
  inner : &@driver.DatabaseDriver
  log : Rt22SqlLog
}

///|
fn Rt22SpyDriver::wrap(
  inner : &@driver.DatabaseDriver,
) -> (&@driver.DatabaseDriver, Rt22SqlLog) {
  let log = Rt22SqlLog::new()
  let drv : Rt22SpyDriver = { inner, log, }
  (drv, log)
}

///|
impl @driver.DatabaseDriver for Rt22SpyDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for Rt22SpyDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for Rt22SpyDriver with fn query(self, sql, params) {
  let rows = self.inner.query(sql, params)
  self.log.record(sql, rows.length())
  rows
}

///|
impl @driver.DatabaseDriver for Rt22SpyDriver with fn execute(self, sql, params) {
  let res = self.inner.execute(sql, params)
  self.log.record(sql, 0)
  res
}

///|
impl @driver.DatabaseDriver for Rt22SpyDriver with fn begin_transaction(
  self,
  isolation,
) {
  self.log.tx_begins = self.log.tx_begins + 1
  let tx = self.inner.begin_transaction(isolation)
  ({ inner: tx, log: self.log, } : Rt22SpyTx)
}

///|
impl @driver.DatabaseDriver for Rt22SpyDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for Rt22SpyDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for Rt22SpyDriver with fn try_acquire_advisory_lock(
  self,
  lock_key,
) {
  self.inner.try_acquire_advisory_lock(lock_key)
}

///|
impl @driver.DatabaseDriver for Rt22SpyDriver with fn close(self) {
  self.inner.close()
}

///|
priv struct Rt22GlobalCountHandle {
  target_key : String
  record_name : String
}

///|
impl @runtime.ComputationHandle for Rt22GlobalCountHandle with fn id(self) {
  "rt22_count:" + self.target_key
}

///|
impl @runtime.ComputationHandle for Rt22GlobalCountHandle with fn target(self) {
  @runtime.ComputationTarget::Global(self.target_key)
}

///|
impl @runtime.ComputationHandle for Rt22GlobalCountHandle with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for Rt22GlobalCountHandle with fn data_dep_sources(
  self,
) {
  ["entity:" + self.record_name]
}

///|
impl @runtime.ComputationHandle for Rt22GlobalCountHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for Rt22GlobalCountHandle with fn plan_incremental(
  _self,
  _ev,
) {
  @runtime.IncrementalPlan::FullRecompute("recount")
}

///|
impl @runtime.ComputationHandle for Rt22GlobalCountHandle with fn resolve_target_ids(
  _self,
  _ctx,
  _ev,
) {
  []
}

///|
impl @runtime.ComputationHandle for Rt22GlobalCountHandle with fn compute_full(
  self,
  ctx,
  _host_id,
) {
  let cnt = ctx.count(self.record_name)
  @runtime.ComputationOutput::Value(@driver.SqlValue::Int(cnt))
}

///|
impl @runtime.ComputationHandle for Rt22GlobalCountHandle with fn compute_incremental(
  self,
  ctx,
  _ev,
  _host_id,
  _current,
) {
  let cnt = ctx.count(self.record_name)
  @runtime.ComputationOutput::Value(@driver.SqlValue::Int(cnt))
}

///|
impl @runtime.ComputationHandle for Rt22GlobalCountHandle with fn apply_event(
  _self,
  _ctx,
  _ev,
  _host_id,
  _current,
) {
  @runtime.ComputationOutput::Skip
}

///|
priv struct Rt22FieldScopedSumHandle {
  target_key : String
  record_name : String
  field_name : String
}

///|
impl @runtime.ComputationHandle for Rt22FieldScopedSumHandle with fn id(self) {
  "rt22_sum:" + self.target_key
}

///|
impl @runtime.ComputationHandle for Rt22FieldScopedSumHandle with fn target(
  self,
) {
  @runtime.ComputationTarget::Global(self.target_key)
}

///|
impl @runtime.ComputationHandle for Rt22FieldScopedSumHandle with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for Rt22FieldScopedSumHandle with fn data_dep_sources(
  self,
) {
  ["entity:" + self.record_name]
}

///|
impl @runtime.ComputationHandle for Rt22FieldScopedSumHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for Rt22FieldScopedSumHandle with fn watched_fields_for_source(
  self,
  source_record,
) {
  if source_record == self.record_name {
    [self.field_name]
  } else {
    []
  }
}

///|
impl @runtime.ComputationHandle for Rt22FieldScopedSumHandle with fn plan_incremental(
  _self,
  _ev,
) {
  @runtime.IncrementalPlan::FullRecompute("resum")
}

///|
impl @runtime.ComputationHandle for Rt22FieldScopedSumHandle with fn resolve_target_ids(
  _self,
  _ctx,
  _ev,
) {
  []
}

///|
impl @runtime.ComputationHandle for Rt22FieldScopedSumHandle with fn compute_full(
  self,
  ctx,
  _host_id,
) {
  let agg = ctx.aggregate(
    self.record_name,
    @storage.AggregateRequest::new(metrics=[
      @storage.AggregateMetric::sum("s", self.field_name),
    ]),
  )
  let total = if agg.length() == 0 {
    @driver.SqlValue::Int(0L)
  } else {
    match agg[0].metrics.get("s") {
      Some(@driver.SqlValue::Int(v)) => @driver.SqlValue::Int(v)
      _ => @driver.SqlValue::Int(0L)
    }
  }
  @runtime.ComputationOutput::Value(total)
}

///|
impl @runtime.ComputationHandle for Rt22FieldScopedSumHandle with fn compute_incremental(
  self,
  ctx,
  _ev,
  _host_id,
  _current,
) {
  @runtime.ComputationHandle::compute_full(self, ctx, None)
}

///|
impl @runtime.ComputationHandle for Rt22FieldScopedSumHandle with fn apply_event(
  _self,
  _ctx,
  _ev,
  _host_id,
  _current,
) {
  @runtime.ComputationOutput::Skip
}

///|
fn rt22_dec(s : String) -> @driver.SqlValue raise {
  @driver.SqlValue::Decimal(@core.DecimalValue::from_string(s))
}

///|
async test "AdmissionSnapshot HierarchyMatch subtree lock (SQLite + PostgreSQL 18.4 concurrent FOR UPDATE serialization)" {
  let build_subtree_schema = fn(root_id : String) -> @core.Schema raise {
    let folder = @core.Entity::new("TreeFolder", properties=[
      @core.Property::string("name"),
      @core.Property::string("parent_id", nullable=true),
      @core.Property::int("touches"),
    ])
    let lock_subtree = @core.Interaction::new(
      name="LockSubtree",
      action=@core.Action::new("lockSubtree", kind=@core.ActionKind::Update),
      data=Some(@core.Data::new("TreeFolder")),
      visibility=@core.InteractionVisibility::Public,
      conditions=Some(
        @core.Conditions::single(
          @core.Condition::new(
            "check_subtree_snapshot",
            handler_name=Some("check_subtree_snapshot"),
          ),
        ),
      ),
      admission_snapshot=Some(
        @core.AdmissionSnapshot::new([
          @core.AdmissionLockMode::MatchLock(
            record_name="TreeFolder",
            match_exp=@core.BoolExp::hierarchy_match(
              parent_key="parent_id",
              root_id=Json::string(root_id),
              direction=@core.HierarchyDirection::Descendants,
              include_self=true,
              max_depth=16,
            ),
            attribute_query=["id", "name", "touches"],
          ),
        ]),
      ),
    )
    @core.Schema::new(entities=[folder], interactions=[lock_subtree])
  }

  // 1. Functional parity on SQLite: AdmissionSnapshotView captures exact locked subtree and excludes siblings
  let sqlite_drv = @driver.SqliteDriver::open(":memory:")
  let sq_schema = build_subtree_schema("root_a")
  let sq_ctrl = @runtime.Controller::new(
    sq_schema,
    sqlite_drv,
    @kernel.Cap::mint(),
  )
  let locked_ids : Array[String] = []
  sq_ctrl.register_condition("check_subtree_snapshot", cctx => {
    assert_true(cctx.snapshot().is_sealed())
    for rec in cctx.snapshot().get_all("TreeFolder") {
      locked_ids.push(rec.id().unwrap())
    }
    cctx.snapshot().get("TreeFolder", "sibling_b") is None &&
    cctx.snapshot().get("TreeFolder", "a_leaf") is Some(_)
  })
  sq_ctrl.setup()
  let _ = sq_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "TreeFolder",
      Map([
        ("id", @driver.SqlValue::Text("root_a")),
        ("name", @driver.SqlValue::Text("RootA")),
        ("parent_id", @driver.SqlValue::Null),
        ("touches", @driver.SqlValue::Int(0L)),
      ]),
    )
  let _ = sq_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "TreeFolder",
      Map([
        ("id", @driver.SqlValue::Text("a_child")),
        ("name", @driver.SqlValue::Text("ChildA")),
        ("parent_id", @driver.SqlValue::Text("root_a")),
        ("touches", @driver.SqlValue::Int(0L)),
      ]),
    )
  let _ = sq_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "TreeFolder",
      Map([
        ("id", @driver.SqlValue::Text("a_leaf")),
        ("name", @driver.SqlValue::Text("LeafA")),
        ("parent_id", @driver.SqlValue::Text("a_child")),
        ("touches", @driver.SqlValue::Int(0L)),
      ]),
    )
  let _ = sq_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "TreeFolder",
      Map([
        ("id", @driver.SqlValue::Text("sibling_b")),
        ("name", @driver.SqlValue::Text("SiblingB")),
        ("parent_id", @driver.SqlValue::Null),
        ("touches", @driver.SqlValue::Int(0L)),
      ]),
    )

  sq_ctrl.register_action("LockSubtree", async fn(wctx, _ictx) {
    let _ = wctx.update_fact(
      "TreeFolder",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("a_leaf")),
      Map([("touches", @driver.SqlValue::Int(1L))]),
    )
  })
  let _ = sq_ctrl.dispatch("LockSubtree", @runtime.InteractionContext::new())
  locked_ids.sort_by(fn(a, b) { a.lexical_compare(b) })
  assert_eq(locked_ids, ["a_child", "a_leaf", "root_a"])
  @driver.DatabaseDriver::close(sqlite_drv)

  // 2. Real PostgreSQL 18.4 concurrent two-connection subtree FOR UPDATE blocking serialization
  let _ : Unit = @driver.with_isolated_pg_db("m022_sublock", async fn(pg_drv) {
    let pg_schema = build_subtree_schema("root_a")
    let ctrl1 = @runtime.Controller::new(pg_schema, pg_drv, @kernel.Cap::mint())
    let timeline : Array[String] = []
    let mut tx1_locked_leaf = false
    let mut tx1_lock_acquired = false
    let mut sibling_done = false
    ctrl1.register_condition("check_subtree_snapshot", async fn(cctx) {
      let tag = match cctx.interaction_ctx.payload.get("tag") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => ""
      }
      if tag == "tx1" {
        tx1_locked_leaf = cctx.snapshot().get("TreeFolder", "a_leaf") is Some(_)
        timeline.push("tx1_locked_subtree")
        tx1_lock_acquired = true
        // Hold FOR UPDATE subtree lock while sibling_tx updates sibling_b unblocked
        // and tx2 enters PostgreSQL FOR UPDATE wait on a_leaf.
        let mut waited = 0
        while !sibling_done && waited < 2000 {
          @async.sleep(10)
          waited = waited + 10
        }
        @async.sleep(150)
      }
      true
    })
    ctrl1.setup()

    let _ = ctrl1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TreeFolder",
        Map([
          ("id", @driver.SqlValue::Text("root_a")),
          ("name", @driver.SqlValue::Text("RootA")),
          ("parent_id", @driver.SqlValue::Null),
          ("touches", @driver.SqlValue::Int(0L)),
        ]),
      )
    let _ = ctrl1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TreeFolder",
        Map([
          ("id", @driver.SqlValue::Text("a_mid")),
          ("name", @driver.SqlValue::Text("MidA")),
          ("parent_id", @driver.SqlValue::Text("root_a")),
          ("touches", @driver.SqlValue::Int(0L)),
        ]),
      )
    let _ = ctrl1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TreeFolder",
        Map([
          ("id", @driver.SqlValue::Text("a_leaf")),
          ("name", @driver.SqlValue::Text("LeafA")),
          ("parent_id", @driver.SqlValue::Text("a_mid")),
          ("touches", @driver.SqlValue::Int(0L)),
        ]),
      )
    let _ = ctrl1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "TreeFolder",
        Map([
          ("id", @driver.SqlValue::Text("sibling_b")),
          ("name", @driver.SqlValue::Text("SiblingB")),
          ("parent_id", @driver.SqlValue::Null),
          ("touches", @driver.SqlValue::Int(0L)),
        ]),
      )

    ctrl1.register_action("LockSubtree", async fn(wctx, ictx) {
      let tag = match ictx.payload.get("tag") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => ""
      }
      if tag == "tx1" {
        let _ = wctx.update_fact(
          "TreeFolder",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text("a_leaf")),
          Map([("touches", @driver.SqlValue::Int(10L))]),
        )
        timeline.push("tx1_updated_before_commit")
      }
    })

    @async.with_task_group(async fn(group) {
      let t1 = group.spawn(async fn() {
        let _ = ctrl1.dispatch(
          "LockSubtree",
          @runtime.InteractionContext::new(
            payload=Map([("tag", @driver.SqlValue::Text("tx1"))]),
          ),
        )
      })
      let t_sibling = group.spawn(async fn() {
        // Starts after tx1 holds subtree lock -> MUST NOT be blocked because sibling_b is outside subtree!
        while !tx1_lock_acquired {
          @async.sleep(5)
        }
        let _ = ctrl1
          .test_writer(@test_support.TestCap::mint())
          .update_fact(
            "TreeFolder",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sibling_b")),
            Map([("touches", @driver.SqlValue::Int(77L))]),
          )
        timeline.push("sibling_updated_unblocked")
        sibling_done = true
      })
      let t2 = group.spawn(async fn() {
        // Starts after tx1 holds subtree lock -> MUST block on a_leaf FOR UPDATE until tx1 commits!
        while !tx1_lock_acquired {
          @async.sleep(5)
        }
        let leaf_touches_seen : Int64 = @driver.with_transaction(
          @kernel.Cap::mint(),
          pg_drv,
          async fn(tx) {
            let row = ctrl1
              .storage(@kernel.Cap::mint())
              .find_one_in_tx(
                tx,
                "TreeFolder",
                @storage.MatchExp::Eq("id", @driver.SqlValue::Text("a_leaf")),
                lock_mode=Some(@storage.RowLockMode::ForUpdate),
              )
            timeline.push("tx2_acquired_leaf")
            match row.unwrap().get("touches") {
              Some(@driver.SqlValue::Int(v)) => v
              _ => -1L
            }
          },
        )
        assert_eq(leaf_touches_seen, 10L)
      })
      t1.wait()
      t_sibling.wait()
      t2.wait()
    })

    assert_true(tx1_locked_leaf)
    // Verify exact serialization:
    // 1. tx1_locked_subtree happened before sibling_updated_unblocked
    // 2. sibling_updated_unblocked completed BEFORE tx1_updated_before_commit (row-level subtree lock, not table lock!)
    // 3. tx2_acquired_leaf happened strictly AFTER tx1_updated_before_commit AND saw committed touches == 10L
    //    (proving PostgreSQL FOR UPDATE blocked tx2 until tx1's SQL COMMIT!)
    let mut idx_lock = -1
    let mut idx_sib = -1
    let mut idx_before_commit = -1
    let mut idx_tx2 = -1
    for i = 0; i < timeline.length(); i = i + 1 {
      if timeline[i] == "tx1_locked_subtree" {
        idx_lock = i
      } else if timeline[i] == "sibling_updated_unblocked" {
        idx_sib = i
      } else if timeline[i] == "tx1_updated_before_commit" {
        idx_before_commit = i
      } else if timeline[i] == "tx2_acquired_leaf" {
        idx_tx2 = i
      }
    }
    assert_true(
      idx_lock >= 0 && idx_sib > idx_lock && idx_before_commit > idx_sib,
    )
    assert_true(idx_tx2 > idx_before_commit)
  })
}

///|
async test "Controller::maintain_entity_retention SQL ROW_NUMBER() window Cap (0-SELECT direct DELETE vs ID-only subscribed propagate + bad-oracle self-check) on SQLite and PostgreSQL 18.4" {
  let run_suite = async fn(raw_driver : &@driver.DatabaseDriver) -> Unit {
    let (spy, log) = Rt22SpyDriver::wrap(raw_driver)
    let unsub_cap = @core.Entity::new(
      "UnsubCapLog",
      retention=Some(
        @core.EntityRetention::Cap(
          partition_by=["tenant"],
          retain_latest=2,
          order_by=["seq"],
          ttl=None,
        ),
      ),
      properties=[
        @core.Property::string("tenant"),
        @core.Property::int("seq", nullable=true),
      ],
    )
    let sub_cap = @core.Entity::new(
      "SubCapLog",
      retention=Some(
        @core.EntityRetention::Cap(
          partition_by=["tenant"],
          retain_latest=2,
          order_by=["seq"],
          ttl=None,
        ),
      ),
      properties=[
        @core.Property::string("tenant"),
        @core.Property::int("seq", nullable=true),
      ],
    )
    let field_sub_cap = @core.Entity::new(
      "FieldSubCapLog",
      retention=Some(
        @core.EntityRetention::Cap(
          partition_by=["tenant"],
          retain_latest=2,
          order_by=["seq"],
          ttl=None,
        ),
      ),
      properties=[
        @core.Property::string("tenant"),
        @core.Property::int("seq", nullable=true),
        @core.Property::int("amount"),
      ],
    )
    let live_count = @core.RealDictionary::new(
      "sub_cap_live_count",
      @core.ScalarType::Int,
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(record_name="SubCapLog"),
        ),
      ),
    )
    let field_sum = @core.RealDictionary::new(
      "field_sub_cap_sum",
      @core.ScalarType::Int,
      computation=Some(
        @core.ComputationSpec::Summation(
          @core.SummationSpec::new(
            record_name="FieldSubCapLog",
            value_field="amount",
          ),
        ),
      ),
    )
    let schema = @core.Schema::new(
      entities=[unsub_cap, sub_cap, field_sub_cap],
      dictionaries=[live_count, field_sum],
    )
    let reg = @runtime.ComputationRegistry::new()
    reg.register_handle(
      @kernel.Cap::mint(),
      (
        { target_key: "sub_cap_live_count", record_name: "SubCapLog", } :
        Rt22GlobalCountHandle),
    )
    reg.register_handle(
      @kernel.Cap::mint(),
      (
        {
          target_key: "field_sub_cap_sum",
          record_name: "FieldSubCapLog",
          field_name: "amount",
        } : Rt22FieldScopedSumHandle),
    )
    let ctrl = @runtime.Controller::new(
      schema,
      spy,
      @kernel.Cap::mint(),
      registry=reg,
    )
    ctrl.setup()

    // Seed 30 rows into UnsubCapLog (3 tenants x 10 rows) and 30 rows into SubCapLog (3 tenants x 10 rows)
    let tenants = ["t1", "t2", "t3"]
    for t in tenants {
      for s = 1; s <= 10; s = s + 1 {
        let _ = ctrl
          .test_writer(@test_support.TestCap::mint())
          .create_fact(
            "UnsubCapLog",
            Map([
              ("id", @driver.SqlValue::Text("u_" + t + "_" + s.to_string())),
              ("tenant", @driver.SqlValue::Text(t)),
              ("seq", @driver.SqlValue::Int(s.to_int64())),
            ]),
          )
        let _ = ctrl
          .test_writer(@test_support.TestCap::mint())
          .create_fact(
            "SubCapLog",
            Map([
              ("id", @driver.SqlValue::Text("s_" + t + "_" + s.to_string())),
              ("tenant", @driver.SqlValue::Text(t)),
              ("seq", @driver.SqlValue::Int(s.to_int64())),
            ]),
          )
        let _ = ctrl
          .test_writer(@test_support.TestCap::mint())
          .create_fact(
            "FieldSubCapLog",
            Map([
              ("id", @driver.SqlValue::Text("f_" + t + "_" + s.to_string())),
              ("tenant", @driver.SqlValue::Text(t)),
              ("seq", @driver.SqlValue::Int(s.to_int64())),
              ("amount", @driver.SqlValue::Int((s * 10).to_int64())),
            ]),
          )
      }
    }
    assert_eq(
      ctrl.get_global_value("sub_cap_live_count"),
      Some(@driver.SqlValue::Int(30L)),
    )
    // 3 tenants * sum(10..100) = 3 * 550 = 1650
    assert_eq(
      ctrl.get_global_value("field_sub_cap_sum"),
      Some(@driver.SqlValue::Int(1650L)),
    )

    // 1. UnsubCapLog: NO downstream Delete subscribers -> strictly 0 SELECTs, 1 SQL ROW_NUMBER() window DELETE!
    log.clear()
    let rep_unsub = ctrl.maintain_entity_retention(
      entity_names=Some(["UnsubCapLog"]),
    )
    assert_eq(rep_unsub.removed, 24)
    assert_eq(log.count_kind("SELECT"), 0)
    assert_eq(log.count_kind("DELETE"), 1)
    assert_true(log.entries[0].sql.contains("ROW_NUMBER() OVER"))
    assert_eq(ctrl.count("UnsubCapLog"), 6L)

    // 2. SubCapLog: HAS downstream Count computation -> SQL ROW_NUMBER() window ID-only SELECT (<= batch_size 5 rows per query, zero full-table read!) + exact Count convergence to 6!
    log.clear()
    let rep_sub = ctrl.maintain_entity_retention(
      entity_names=Some(["SubCapLog"]),
      batch_size=Some(5),
    )
    assert_eq(rep_sub.removed, 24)
    assert_eq(ctrl.count("SubCapLog"), 6L)
    assert_eq(
      ctrl.get_global_value("sub_cap_live_count"),
      Some(@driver.SqlValue::Int(6L)),
    )
    let mut saw_window_select = false
    for e in log.entries {
      if e.kind == "SELECT" && e.sql.contains("ROW_NUMBER() OVER") {
        saw_window_select = true
        assert_true(e.rows_returned <= 5)
      }
    }
    assert_true(saw_window_select)
    assert_true(log.max_select_rows() <= 5)

    // 3. FieldSubCapLog: field-scoped Summation subscriber (watched_fields=["amount"]) MUST NOT take
    // direct 0-SELECT delete shortcut; must propagate and converge sum to 3 * (90 + 100) = 570!
    log.clear()
    let rep_fsub = ctrl.maintain_entity_retention(
      entity_names=Some(["FieldSubCapLog"]),
      batch_size=Some(5),
    )
    assert_eq(rep_fsub.removed, 24)
    assert_eq(
      ctrl.get_global_value("field_sub_cap_sum"),
      Some(@driver.SqlValue::Int(570L)),
    )
    assert_true(log.max_select_rows() <= 5)

    // Bad-oracle sensitivity self-check: if a legacy full-table SELECT had been executed on 30 rows,
    // max_select_rows would be > 5 (e.g., 6 remaining or 30 before delete) and lack ROW_NUMBER() OVER!
    log.clear()
    let all_rem = ctrl.find_records("SubCapLog")
    assert_eq(all_rem.length(), 6)
    assert_true(log.max_select_rows() > 5)
    assert_false(log.entries[0].sql.contains("ROW_NUMBER() OVER"))
  }

  let sqlite_drv = @driver.SqliteDriver::open(":memory:")
  run_suite(sqlite_drv)
  @driver.DatabaseDriver::close(sqlite_drv)

  let _ : Unit = @driver.with_isolated_pg_db("m022_ret_cap", async fn(pg_drv) {
    run_suite(pg_drv)
  })
}

///|
async test "Controller/ReadOnlyQuery rich queries + _InteractionEvent_.result_ids_json + TransactionalAudit.retention_ttl_ms across SQLite and PostgreSQL 18.4" {
  let run_suite = async fn(raw_driver : &@driver.DatabaseDriver) -> Unit {
    let (spy, log) = Rt22SpyDriver::wrap(raw_driver)
    let clock = @runtime.ManualClock::new(initial_ms=1000L)

    let doc = @core.Entity::new("AuditDoc", properties=[
      @core.Property::string("title"),
      @core.Property::string("group_key"),
      @core.Property::decimal("price", precision=18, scale=6),
      @core.Property::int("rank"),
    ])
    let ro_get = @core.Interaction::new(
      name="ReadOnlySummaryGet",
      action=@core.Action::new("roGet", kind=@core.ActionKind::Get),
      data=Some(@core.Data::new("AuditDoc")),
      visibility=@core.InteractionVisibility::Public,
      conditions=Some(
        @core.Conditions::single(
          @core.Condition::new(
            "check_rich_readonly",
            handler_name=Some("check_rich_readonly"),
          ),
        ),
      ),
    )
    let audited_get = @core.Interaction::new(
      name="AuditedGet",
      action=@core.Action::new("audGet", kind=@core.ActionKind::Get),
      data=Some(
        @core.Data::new(
          "AuditDoc",
          policy=Some(
            @core.DataPolicy::new(
              modifier=Some(
                Json::object(
                  Map([
                    (
                      "orderBy",
                      Json::array([
                        Json::array([Json::string("rank"), Json::string("desc")]),
                      ]),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
      visibility=@core.InteractionVisibility::Public,
      persistence=@core.EventPersistence::TransactionalAudit(
        capture_result_ids=true,
        retention_ttl_ms=Some(1000L),
      ),
    )
    let long_audit_get = @core.Interaction::new(
      name="LongAuditGet",
      action=@core.Action::new("longAudGet", kind=@core.ActionKind::Get),
      data=Some(@core.Data::new("AuditDoc")),
      visibility=@core.InteractionVisibility::Public,
      persistence=@core.EventPersistence::TransactionalAudit(
        capture_result_ids=true,
        retention_ttl_ms=Some(5000L),
      ),
    )
    let nocap_audit_get = @core.Interaction::new(
      name="NoCaptureAuditGet",
      action=@core.Action::new("noCapAudGet", kind=@core.ActionKind::Get),
      data=Some(@core.Data::new("AuditDoc")),
      visibility=@core.InteractionVisibility::Public,
      persistence=@core.EventPersistence::TransactionalAudit(
        capture_result_ids=false,
        retention_ttl_ms=None,
      ),
    )
    let audited_create = @core.Interaction::new(
      name="AuditedCreate",
      action=@core.Action::new("audCreate", kind=@core.ActionKind::Create),
      data=Some(@core.Data::new("AuditDoc")),
      visibility=@core.InteractionVisibility::Public,
      persistence=@core.EventPersistence::TransactionalAudit(
        capture_result_ids=true,
        retention_ttl_ms=Some(2000L),
      ),
    )

    // Note: intentionally NOT declaring _InteractionEvent_ explicitly so default mapping is verified!
    let schema = @core.Schema::new(entities=[doc], interactions=[
      ro_get, audited_get, long_audit_get, nocap_audit_get, audited_create,
    ])
    let ctrl = @runtime.Controller::new(
      schema,
      spy,
      @kernel.Cap::mint(),
      clock~,
    )
    let mut cond_saw_count = 0L
    let mut cond_saw_sum : @driver.SqlValue = @driver.SqlValue::Null
    let mut cond_saw_page_total : Int64? = None
    ctrl.register_condition("check_rich_readonly", async fn(cctx) {
      cond_saw_count = cctx.count("AuditDoc")
      let agg = cctx.aggregate(
        "AuditDoc",
        @storage.AggregateRequest::new(
          group_by=["group_key"],
          metrics=[@storage.AggregateMetric::sum("total_price", "price")],
          order_by=[@storage.OrderBy::asc("group_key")],
        ),
      )
      cond_saw_sum = agg[0].metrics.get("total_price").unwrap()
      let pg = cctx.find_page(
        "AuditDoc",
        order_by=[@storage.OrderBy::desc("rank")],
        page=@storage.PageRequest::Keyset(limit=2, cursor=None),
        include_total=true,
      )
      cond_saw_page_total = pg.total_count
      true
    })
    ctrl.setup()

    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "AuditDoc",
        Map([
          ("id", @driver.SqlValue::Text("d1")),
          ("title", @driver.SqlValue::Text("First")),
          ("group_key", @driver.SqlValue::Text("gA")),
          ("price", rt22_dec("9.500000")),
          ("rank", @driver.SqlValue::Int(10L)),
        ]),
      )
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "AuditDoc",
        Map([
          ("id", @driver.SqlValue::Text("d2")),
          ("title", @driver.SqlValue::Text("Second")),
          ("group_key", @driver.SqlValue::Text("gA")),
          ("price", rt22_dec("10.500000")),
          ("rank", @driver.SqlValue::Int(20L)),
        ]),
      )
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "AuditDoc",
        Map([
          ("id", @driver.SqlValue::Text("d3")),
          ("title", @driver.SqlValue::Text("Third")),
          ("group_key", @driver.SqlValue::Text("gB")),
          ("price", rt22_dec("50.000000")),
          ("rank", @driver.SqlValue::Int(30L)),
        ]),
      )

    // 1. Controller & ReadOnlyQuery ConditionCheckContext rich queries (count, aggregate, find_page) with 0 tx begins!
    log.clear()
    let ro_res = ctrl.dispatch(
      "ReadOnlySummaryGet",
      @runtime.InteractionContext::new(),
    )
    assert_true(ro_res.read_only)
    assert_eq(log.tx_begins, 0) // Zero write transactions for ReadOnlyQuery!
    assert_eq(cond_saw_count, 3L)
    assert_eq(cond_saw_sum, rt22_dec("20.000000"))
    assert_eq(cond_saw_page_total, Some(3L))

    // Also verify Controller direct count / aggregate / find_page / find_records(modifier)
    assert_eq(ctrl.count("AuditDoc"), 3L)
    let c_agg = ctrl.aggregate(
      "AuditDoc",
      @storage.AggregateRequest::new(metrics=[
        @storage.AggregateMetric::sum("grand_total", "price"),
      ]),
    )
    assert_eq(c_agg[0].metrics.get("grand_total"), Some(rt22_dec("70.000000")))
    let c_page1 = ctrl.find_page(
      "AuditDoc",
      order_by=[@storage.OrderBy::desc("rank")],
      page=@storage.PageRequest::Keyset(limit=2, cursor=None),
      include_total=true,
    )
    assert_eq(c_page1.total_count, Some(3L))
    assert_eq(c_page1.items.map(fn(r) { r.id().unwrap() }), ["d3", "d2"])
    assert_true(c_page1.has_more)
    let c_page2 = ctrl.find_page(
      "AuditDoc",
      order_by=[@storage.OrderBy::desc("rank")],
      page=@storage.PageRequest::Keyset(limit=2, cursor=c_page1.next_cursor),
    )
    assert_eq(c_page2.items.map(fn(r) { r.id().unwrap() }), ["d1"])
    assert_false(c_page2.has_more)

    // 2. TransactionalAudit result_ids_json capture & per-interaction retention_ttl_ms cleanup
    ctrl.register_action("AuditedCreate", async fn(wctx, _ictx) {
      let _ = wctx.create_fact(
        "AuditDoc",
        Map([
          ("id", @driver.SqlValue::Text("d4")),
          ("title", @driver.SqlValue::Text("Fourth")),
          ("group_key", @driver.SqlValue::Text("gB")),
          ("price", rt22_dec("1.000000")),
          ("rank", @driver.SqlValue::Int(40L)),
        ]),
      )
    })

    // Dispatch all four audited interactions at t = 1000ms
    let r_aud1 = ctrl.dispatch(
      "AuditedGet",
      @runtime.InteractionContext::new(),
      options=@runtime.DispatchOptions::new(
        query=Some(
          @runtime.GetQueryOptions::new(
            match_exp=Some(
              @storage.MatchExp::Eq("group_key", @driver.SqlValue::Text("gA")),
            ),
          ),
        ),
      ),
    )
    assert_false(r_aud1.read_only)
    assert_eq(r_aud1.data.map(fn(r) { r.id().unwrap() }), ["d2", "d1"])

    let r_long = ctrl.dispatch(
      "LongAuditGet",
      @runtime.InteractionContext::new(),
    )
    let r_nocap = ctrl.dispatch(
      "NoCaptureAuditGet",
      @runtime.InteractionContext::new(),
    )
    let r_create = ctrl.dispatch(
      "AuditedCreate",
      @runtime.InteractionContext::new(),
    )

    // Verify _InteractionEvent_.result_ids_json for each row
    let ev_aud1 = ctrl
      .find_one(
        @core.interaction_event_entity_name,
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(r_aud1.event_id)),
      )
      .unwrap()
    assert_eq(
      ev_aud1.get("result_ids_json"),
      Some(@driver.SqlValue::Text("[\"d2\",\"d1\"]")),
    )

    let ev_long = ctrl
      .find_one(
        @core.interaction_event_entity_name,
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(r_long.event_id)),
      )
      .unwrap()
    assert_true(
      ev_long.get("result_ids_json") is Some(@driver.SqlValue::Text(_)),
    )

    let ev_nocap = ctrl
      .find_one(
        @core.interaction_event_entity_name,
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(r_nocap.event_id)),
      )
      .unwrap()
    assert_eq(ev_nocap.get("result_ids_json"), Some(@driver.SqlValue::Null))

    let ev_create = ctrl
      .find_one(
        @core.interaction_event_entity_name,
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(r_create.event_id)),
      )
      .unwrap()
    assert_eq(
      ev_create.get("result_ids_json"),
      Some(@driver.SqlValue::Text("[\"d4\"]")),
    )

    // Dispatch a second AuditedGet at t = 1800ms (expires at 2800ms, NOT at 2100ms!)
    clock.set(1800L)
    let r_aud2 = ctrl.dispatch("AuditedGet", @runtime.InteractionContext::new())
    assert_eq(ctrl.count(@core.interaction_event_entity_name), 5L)

    // Advance to t = 2100ms: ONLY r_aud1 (created 1000, ttl 1000 -> cutoff 1100 >= 1000) expires!
    // r_aud2 (1800 > 1100), r_long (1000, ttl 5000), r_create (1000, ttl 2000), r_nocap (ttl None) remain!
    clock.set(2100L)
    let rep1 = ctrl.maintain_entity_retention(batch_size=Some(1))
    assert_eq(rep1.removed, 1)
    assert_eq(rep1.entities.length(), 1)
    assert_eq(rep1.entities[0].entity_name, @core.interaction_event_entity_name)
    assert_eq(rep1.entities[0].removed, 1)
    assert_eq(ctrl.count(@core.interaction_event_entity_name), 4L)
    assert_true(
      ctrl.find_one(
        @core.interaction_event_entity_name,
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(r_aud1.event_id)),
      )
      is None,
    )
    assert_true(
      ctrl.find_one(
        @core.interaction_event_entity_name,
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(r_aud2.event_id)),
      )
      is Some(_),
    )

    // Advance to t = 6500ms: r_aud2 (ttl 1000), r_create (ttl 2000), r_long (ttl 5000) all expire -> 3 removed;
    // ONLY r_nocap (ttl None) survives!
    clock.set(6500L)
    let rep2 = ctrl.maintain_entity_retention(
      entity_names=Some([@core.interaction_event_entity_name]),
      batch_size=Some(2),
    )
    assert_eq(rep2.removed, 3)
    let surviving = ctrl.find_records(@core.interaction_event_entity_name)
    assert_eq(surviving.length(), 1)
    assert_eq(surviving[0].id(), Some(r_nocap.event_id))
  }

  let sqlite_drv = @driver.SqliteDriver::open(":memory:")
  run_suite(sqlite_drv)
  @driver.DatabaseDriver::close(sqlite_drv)

  let _ : Unit = @driver.with_isolated_pg_db("m022_audit", async fn(pg_drv) {
    run_suite(pg_drv)
  })
}

///|
async test "regression: TransactionalAudit(capture_result_ids=true) captures ordered IDs without leaking 'id' when omitted by DataPolicy, Fields, or Tree across SQLite and PostgreSQL 18.4" {
  let run_suite = async fn(raw_driver : &@driver.DatabaseDriver) -> Unit {
    let doc = @core.Entity::new("SecretAuditDoc", properties=[
      @core.Property::string("title"),
      @core.Property::int("rank"),
      @core.Property::string(
        "secret_code",
        sensitivity=@core.FieldSensitivity::Secret,
      ),
    ])
    let note = @core.Entity::new("SecretAuditNote", properties=[
      @core.Property::string("body"),
      @core.Property::string(
        "note_secret",
        sensitivity=@core.FieldSensitivity::Secret,
      ),
    ])
    let rel = @core.Relation::new(
      name=Some("SecretAuditDoc_notes_doc_SecretAuditNote"),
      source="SecretAuditDoc",
      source_property="notes",
      target="SecretAuditNote",
      target_property="doc",
      cardinality=@core.Cardinality::OneToMany,
    )

    // 1. DataPolicy.attribute_query omits "id" (only allows ["title"])
    let policy_no_id_get = @core.Interaction::new(
      name="PolicyNoIdAuditGet",
      action=@core.Action::new("polGet", kind=@core.ActionKind::Get),
      data=Some(
        @core.Data::new(
          "SecretAuditDoc",
          policy=Some(
            @core.DataPolicy::new(
              attribute_query=["title"],
              modifier=Some(
                Json::object(
                  Map([
                    (
                      "orderBy",
                      Json::array([
                        Json::array([Json::string("rank"), Json::string("desc")]),
                      ]),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
      visibility=@core.InteractionVisibility::Public,
      persistence=@core.EventPersistence::TransactionalAudit(
        capture_result_ids=true,
        retention_ttl_ms=None,
      ),
    )

    // 2. Unrestricted DataPolicy, caller passes Fields(["title"]) or Tree(fields=["title"], relations=[...]) omitting "id"
    let caller_no_id_get = @core.Interaction::new(
      name="CallerNoIdAuditGet",
      action=@core.Action::new("callGet", kind=@core.ActionKind::Get),
      data=Some(@core.Data::new("SecretAuditDoc")),
      visibility=@core.InteractionVisibility::Public,
      persistence=@core.EventPersistence::TransactionalAudit(
        capture_result_ids=true,
        retention_ttl_ms=None,
      ),
    )

    let schema = @core.Schema::new(entities=[doc, note], relations=[rel], interactions=[
      policy_no_id_get, caller_no_id_get,
    ])
    let ctrl = @runtime.Controller::new(schema, raw_driver, @kernel.Cap::mint())
    ctrl.setup()

    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "SecretAuditDoc",
        Map([
          ("id", @driver.SqlValue::Text("doc_1")),
          ("title", @driver.SqlValue::Text("Alpha")),
          ("rank", @driver.SqlValue::Int(10L)),
          ("secret_code", @driver.SqlValue::Text("top_secret_1")),
        ]),
      )
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "SecretAuditDoc",
        Map([
          ("id", @driver.SqlValue::Text("doc_2")),
          ("title", @driver.SqlValue::Text("Beta")),
          ("rank", @driver.SqlValue::Int(20L)),
          ("secret_code", @driver.SqlValue::Text("top_secret_2")),
        ]),
      )
    let n1 = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "SecretAuditNote",
        Map([
          ("body", @driver.SqlValue::Text("Note for doc_2")),
          ("note_secret", @driver.SqlValue::Text("hidden_note_secret")),
        ]),
      )
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_relation(
        "SecretAuditDoc_notes_doc_SecretAuditNote",
        "doc_2",
        n1.id().unwrap(),
      )

    // Case A: DataPolicy.attribute_query = ["title"] omits "id"
    let res_pol = ctrl.dispatch(
      "PolicyNoIdAuditGet",
      @runtime.InteractionContext::new(),
    )
    assert_eq(res_pol.data.length(), 2)
    // Caller MUST NOT receive leaked "id" or "@secret" column!
    for rec in res_pol.data {
      assert_eq(rec.get("id"), None)
      assert_eq(rec.get("secret_code"), None)
      assert_true(rec.get("title") is Some(@driver.SqlValue::Text(_)))
    }
    let ev_pol = ctrl
      .find_one(
        @core.interaction_event_entity_name,
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(res_pol.event_id)),
      )
      .unwrap()
    assert_eq(
      ev_pol.get("result_ids_json"),
      Some(@driver.SqlValue::Text("[\"doc_2\",\"doc_1\"]")),
    )

    // Case B: Caller passes AttributeQuery::Fields(["title"]) omitting "id"
    let res_fields = ctrl.dispatch(
      "CallerNoIdAuditGet",
      @runtime.InteractionContext::new(),
      options=@runtime.DispatchOptions::new(
        query=Some(
          @runtime.GetQueryOptions::new(
            attribute_query=Some(@storage.AttributeQuery::Fields(["title"])),
            modifier=Some(
              @storage.Modifier::new(order_by=[@storage.OrderBy::asc("rank")]),
            ),
          ),
        ),
      ),
    )
    assert_eq(res_fields.data.length(), 2)
    for rec in res_fields.data {
      assert_eq(rec.get("id"), None)
      assert_eq(rec.get("secret_code"), None)
      assert_true(rec.get("title") is Some(@driver.SqlValue::Text(_)))
    }
    let ev_fields = ctrl
      .find_one(
        @core.interaction_event_entity_name,
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(res_fields.event_id)),
      )
      .unwrap()
    assert_eq(
      ev_fields.get("result_ids_json"),
      Some(@driver.SqlValue::Text("[\"doc_1\",\"doc_2\"]")),
    )

    // Case C: Caller passes AttributeQuery::Tree(fields=["title"], relations=[...]) omitting "id"
    let res_tree = ctrl.dispatch(
      "CallerNoIdAuditGet",
      @runtime.InteractionContext::new(),
      options=@runtime.DispatchOptions::new(
        query=Some(
          @runtime.GetQueryOptions::new(
            attribute_query=Some(
              @storage.AttributeQuery::Tree(fields=["title"], relations=[
                @storage.RelationQuery::new("notes", fields=[
                  "body", "note_secret",
                ]),
              ]),
            ),
            modifier=Some(
              @storage.Modifier::new(order_by=[@storage.OrderBy::desc("rank")]),
            ),
          ),
        ),
      ),
    )
    assert_eq(res_tree.data.length(), 2)
    for rec in res_tree.data {
      assert_eq(rec.get("id"), None)
      assert_eq(rec.get("secret_code"), None)
    }
    let doc2_notes = res_tree.data[0].get_related_many("notes").unwrap()
    assert_eq(doc2_notes.length(), 1)
    assert_eq(
      doc2_notes[0].get("body"),
      Some(@driver.SqlValue::Text("Note for doc_2")),
    )
    assert_eq(doc2_notes[0].get("note_secret"), None) // @secret still redacted!
    let ev_tree = ctrl
      .find_one(
        @core.interaction_event_entity_name,
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(res_tree.event_id)),
      )
      .unwrap()
    assert_eq(
      ev_tree.get("result_ids_json"),
      Some(@driver.SqlValue::Text("[\"doc_2\",\"doc_1\"]")),
    )
  }

  let sqlite_drv = @driver.SqliteDriver::open(":memory:")
  run_suite(sqlite_drv)
  @driver.DatabaseDriver::close(sqlite_drv)

  let _ : Unit = @driver.with_isolated_pg_db("m022_c5_03", async fn(pg_drv) {
    run_suite(pg_drv)
  })
}

///|
priv struct DynLockSqlSpyTx {
  inner : &@driver.TransactionConn
  sqls : Array[String]
}

///|
impl @driver.TransactionConn for DynLockSqlSpyTx with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for DynLockSqlSpyTx with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @driver.TransactionConn for DynLockSqlSpyTx with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for DynLockSqlSpyTx with fn query(
  self,
  sql,
  params,
) {
  self.sqls.push(sql)
  self.inner.query(sql, params)
}

///|
impl @driver.TransactionConn for DynLockSqlSpyTx with fn execute(
  self,
  sql,
  params,
) {
  self.sqls.push(sql)
  self.inner.execute(sql, params)
}

///|
impl @driver.TransactionConn for DynLockSqlSpyTx with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for DynLockSqlSpyTx with fn release_savepoint(
  self,
  name,
) {
  self.inner.release_savepoint(name)
}

///|
impl @driver.TransactionConn for DynLockSqlSpyTx with fn rollback_to_savepoint(
  self,
  name,
) {
  self.inner.rollback_to_savepoint(name)
}

///|
priv struct DynLockSqlSpyDriver {
  inner : &@driver.DatabaseDriver
  sqls : Array[String]
}

///|
impl @driver.DatabaseDriver for DynLockSqlSpyDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for DynLockSqlSpyDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for DynLockSqlSpyDriver with fn query(
  self,
  sql,
  params,
) {
  self.sqls.push(sql)
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for DynLockSqlSpyDriver with fn execute(
  self,
  sql,
  params,
) {
  self.sqls.push(sql)
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for DynLockSqlSpyDriver with fn begin_transaction(
  self,
  isolation,
) {
  let tx = self.inner.begin_transaction(isolation)
  let wrapped : DynLockSqlSpyTx = { inner: tx, sqls: self.sqls, }
  (wrapped : &@driver.TransactionConn)
}

///|
impl @driver.DatabaseDriver for DynLockSqlSpyDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for DynLockSqlSpyDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for DynLockSqlSpyDriver with fn close(self) {
  self.inner.close()
}

///|
async test "dynamic_hierarchy_lock_pg_concurrency" {
  let folder = @core.Entity::new("DynTreeFolder", properties=[
    @core.Property::string("name"),
    @core.Property::string("parent_id", nullable=true),
    @core.Property::int("touches"),
  ])
  let lock_dynamic_subtree = @core.Interaction::new(
    name="LockDynamicSubtree",
    action=@core.Action::new(
      "lockDynamicSubtree",
      kind=@core.ActionKind::Update,
    ),
    data=Some(@core.Data::new("DynTreeFolder")),
    visibility=@core.InteractionVisibility::Public,
    conditions=Some(
      @core.Conditions::single(
        @core.Condition::new(
          "check_dynamic_subtree",
          handler_name=Some("check_dynamic_subtree"),
        ),
      ),
    ),
    admission_snapshot=Some(
      @core.AdmissionSnapshot::new([
        @core.AdmissionLockMode::HierarchyLock(
          record_name="DynTreeFolder",
          parent_key="parent_id",
          root_id_path="payload.folder_root_id",
          direction=@core.HierarchyDirection::Descendants,
          include_self=true,
          max_depth=16,
          attribute_query=["id", "name", "touches"],
        ),
      ]),
    ),
  )
  let schema = @core.Schema::compile([
    @core.SchemaModule::new("dyn_lock_mod", entities=[folder], interactions=[
      lock_dynamic_subtree,
    ]),
  ])

  let seed_tree = async fn(ctrl : @runtime.Controller) -> Unit raise Error {
    let rows : Array[(String, String, @driver.SqlValue)] = [
      ("root_a", "RootA", @driver.SqlValue::Null),
      ("a_child", "ChildA", @driver.SqlValue::Text("root_a")),
      ("a_leaf", "LeafA", @driver.SqlValue::Text("a_child")),
      ("root_b", "RootB", @driver.SqlValue::Null),
      ("b_child", "ChildB", @driver.SqlValue::Text("root_b")),
    ]
    for r in rows {
      let (id, name, parent_id) = r
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "DynTreeFolder",
          Map([
            ("id", @driver.SqlValue::Text(id)),
            ("name", @driver.SqlValue::Text(name)),
            ("parent_id", parent_id),
            ("touches", @driver.SqlValue::Int(0L)),
          ]),
        )
    }
  }

  // 1. SQLite: single compiled schema dynamically locks different subtrees based on payload.folder_root_id
  let sq_raw = @driver.SqliteDriver::open(":memory:")
  let sq_spy : DynLockSqlSpyDriver = {
    inner: (sq_raw : &@driver.DatabaseDriver),
    sqls: [],
  }
  let sq_ctrl = @runtime.Controller::new(
    schema,
    (sq_spy : &@driver.DatabaseDriver),
    @kernel.Cap::mint(),
  )
  let captured_ids : Array[String] = []
  sq_ctrl.register_condition("check_dynamic_subtree", cctx => {
    assert_true(cctx.snapshot().is_sealed())
    captured_ids.clear()
    for rec in cctx.snapshot().get_all("DynTreeFolder") {
      captured_ids.push(rec.id().unwrap())
    }
    captured_ids.sort_by(fn(a, b) { a.lexical_compare(b) })
    captured_ids.length() > 0
  })
  sq_ctrl.register_action("LockDynamicSubtree", async fn(wctx, ictx) {
    let target_id = ictx.payload
      .get("target_id")
      .bind(@driver.SqlValue::as_text)
      .unwrap()
    let _ = wctx.update_fact(
      "DynTreeFolder",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(target_id)),
      Map([("touches", @driver.SqlValue::Int(1L))]),
    )
  })

  sq_ctrl.setup()
  seed_tree(sq_ctrl)

  sq_spy.sqls.clear()
  let _ = sq_ctrl.dispatch(
    "LockDynamicSubtree",
    @runtime.InteractionContext::new(
      payload=Map([
        ("folder_root_id", @driver.SqlValue::Text("root_a")),
        ("target_id", @driver.SqlValue::Text("a_leaf")),
      ]),
    ),
  )
  assert_eq(captured_ids, ["a_child", "a_leaf", "root_a"])
  assert_true(
    sq_spy.sqls
    .iter()
    .any(fn(s) { s.contains("WITH RECURSIVE") && s.contains("ORDER BY") }),
  )

  let _ = sq_ctrl.dispatch(
    "LockDynamicSubtree",
    @runtime.InteractionContext::new(
      payload=Map([
        ("folder_root_id", @driver.SqlValue::Text("root_b")),
        ("target_id", @driver.SqlValue::Text("b_child")),
      ]),
    ),
  )
  assert_eq(captured_ids, ["b_child", "root_b"])

  // Missing root_id_path produces empty snapshot -> condition rejects with AdmissionDenied
  let mut missing_denied = false
  try {
    let _ = sq_ctrl.dispatch(
      "LockDynamicSubtree",
      @runtime.InteractionContext::new(),
    )
  } catch {
    @runtime.RuntimeError::AdmissionDenied(interaction="LockDynamicSubtree", ..) =>
      missing_denied = true
    err => raise err
  }
  assert_true(missing_denied)
  @driver.DatabaseDriver::close(sq_raw)

  // 2. Real PostgreSQL dual-connection concurrency:
  //    Conn A holds dynamic HierarchyLock on `root_a` while:
  //    - Conn B dynamically locks disjoint `root_b` and commits UNBLOCKED
  //    - Conn B dynamically locks overlapping `root_a` and MUST wait until Conn A commits
  let _ : Unit = @driver.with_isolated_pg_db("dyn_hier_lock", async fn(pg_a) {
    let pg_b = @driver.PostgresDriver::open(pg_a.url(), max_connections=8)
    let drv_b : &@driver.DatabaseDriver = (pg_b : &@driver.DatabaseDriver)
    defer @async.protect_from_cancel(async fn() {
      @driver.DatabaseDriver::close(drv_b)
    })

    let pg_spy_a : DynLockSqlSpyDriver = {
      inner: (pg_a : &@driver.DatabaseDriver),
      sqls: [],
    }
    let ctrl_a = @runtime.Controller::new(
      schema,
      (pg_spy_a : &@driver.DatabaseDriver),
      @kernel.Cap::mint(),
    )
    let ctrl_b = @runtime.Controller::new(schema, drv_b, @kernel.Cap::mint())
    let timeline : Array[String] = []
    let mut tx_a_locked = false
    let mut sibling_b_done = false

    ctrl_a.register_condition("check_dynamic_subtree", async fn(cctx) {
      let snap = cctx.snapshot()
      assert_true(snap.is_sealed())
      assert_true(snap.get("DynTreeFolder", "a_leaf") is Some(_))
      assert_true(snap.get("DynTreeFolder", "root_b") is None)
      timeline.push("tx_a_locked_root_a")
      tx_a_locked = true
      let mut waited = 0
      while !sibling_b_done && waited < 3000 {
        @async.sleep(10)
        waited = waited + 10
      }
      @async.sleep(120)
      true
    })
    ctrl_a.register_action("LockDynamicSubtree", async fn(wctx, _ictx) {
      let _ = wctx.update_fact(
        "DynTreeFolder",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("a_leaf")),
        Map([("touches", @driver.SqlValue::Int(10L))]),
      )
      timeline.push("tx_a_updated_a_leaf")
    })

    ctrl_b.register_condition("check_dynamic_subtree", cctx => {
      let root = cctx.interaction_ctx.payload
        .get("folder_root_id")
        .bind(@driver.SqlValue::as_text)
        .unwrap()
      if root == "root_b" {
        assert_true(cctx.snapshot().get("DynTreeFolder", "b_child") is Some(_))
        assert_true(cctx.snapshot().get("DynTreeFolder", "a_leaf") is None)
      } else {
        let leaf = cctx.snapshot().get("DynTreeFolder", "a_leaf").unwrap()
        let seen_touches = match leaf.get("touches") {
          Some(@driver.SqlValue::Int(v)) => v
          _ => -1L
        }
        assert_eq(seen_touches, 10L)
        timeline.push("tx_b_acquired_root_a_after_commit")
      }
      true
    })
    ctrl_b.register_action("LockDynamicSubtree", async fn(wctx, ictx) {
      let root = ictx.payload
        .get("folder_root_id")
        .bind(@driver.SqlValue::as_text)
        .unwrap()
      if root == "root_b" {
        let _ = wctx.update_fact(
          "DynTreeFolder",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text("b_child")),
          Map([("touches", @driver.SqlValue::Int(5L))]),
        )
        timeline.push("tx_b_finished_root_b")
      } else {
        let _ = wctx.update_fact(
          "DynTreeFolder",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text("a_leaf")),
          Map([("touches", @driver.SqlValue::Int(11L))]),
        )
      }
    })

    ctrl_a.setup()
    ctrl_b.setup_with_mode(@runtime.SetupMode::Attach)
    seed_tree(ctrl_a)

    pg_spy_a.sqls.clear()
    @async.with_task_group(async fn(group) {
      let t_a = group.spawn(async fn() {
        let _ = ctrl_a.dispatch(
          "LockDynamicSubtree",
          @runtime.InteractionContext::new(
            payload=Map([("folder_root_id", @driver.SqlValue::Text("root_a"))]),
          ),
        )
      })
      let t_sib = group.spawn(async fn() {
        while !tx_a_locked {
          @async.sleep(5)
        }
        let _ = ctrl_b.dispatch(
          "LockDynamicSubtree",
          @runtime.InteractionContext::new(
            payload=Map([("folder_root_id", @driver.SqlValue::Text("root_b"))]),
          ),
        )
        sibling_b_done = true
      })
      let t_overlap = group.spawn(async fn() {
        while !tx_a_locked {
          @async.sleep(5)
        }
        let _ = ctrl_b.dispatch(
          "LockDynamicSubtree",
          @runtime.InteractionContext::new(
            payload=Map([("folder_root_id", @driver.SqlValue::Text("root_a"))]),
          ),
        )
      })
      t_a.wait()
      t_sib.wait()
      t_overlap.wait()
    })

    // Verify parameterized WITH RECURSIVE + deterministic COLLATE "C" ASC + FOR UPDATE on PG
    assert_true(
      pg_spy_a.sqls
      .iter()
      .any(fn(s) {
        s.contains("WITH RECURSIVE") &&
        s.contains("COLLATE \"C\" ASC") &&
        s.has_suffix(" FOR UPDATE")
      }),
    )

    // Verify exact serialization timeline: sibling root_b completes BEFORE tx_a commits,
    // while overlapping root_a waits until AFTER tx_a updates and commits!
    assert_eq(timeline, [
      "tx_a_locked_root_a", "tx_b_finished_root_b", "tx_a_updated_a_leaf", "tx_b_acquired_root_a_after_commit",
    ])

    let final_leaf = ctrl_a
      .find_one(
        "DynTreeFolder",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("a_leaf")),
      )
      .unwrap()
    assert_eq(final_leaf.get("touches"), Some(@driver.SqlValue::Int(11L)))
  })
}
