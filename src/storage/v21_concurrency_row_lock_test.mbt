///|
priv struct V21SqlLog {
  statements : Array[String]
}

///|
fn V21SqlLog::new() -> V21SqlLog {
  { statements: [], }
}

///|
priv struct V21SpyTx {
  inner : &@driver.TransactionConn
  log : V21SqlLog
  drop_root_delete_returning : Bool
}

///|
impl @driver.TransactionConn for V21SpyTx with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for V21SpyTx with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @driver.TransactionConn for V21SpyTx with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for V21SpyTx with fn query(self, sql, params) {
  self.log.statements.push(sql)
  if self.drop_root_delete_returning &&
    sql.has_prefix("DELETE FROM ") &&
    sql.contains(" RETURNING ") {
    return []
  }
  self.inner.query(sql, params)
}

///|
impl @driver.TransactionConn for V21SpyTx with fn execute(self, sql, params) {
  self.log.statements.push(sql)
  self.inner.execute(sql, params)
}

///|
impl @driver.TransactionConn for V21SpyTx with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for V21SpyTx with fn rollback_to_savepoint(
  self,
  name,
) {
  self.inner.rollback_to_savepoint(name)
}

///|
impl @driver.TransactionConn for V21SpyTx with fn release_savepoint(self, name) {
  self.inner.release_savepoint(name)
}

///|
fn build_concurrency_row_lock_schema() -> @core.Schema raise @core.SchemaError {
  let job_ent = @core.Entity::new("ConcJob", properties=[
    @core.Property::string("status", nullable=false),
    @core.Property::string("owner", nullable=false),
    @core.Property::int("priority", nullable=false),
  ])
  let doc_ent = @core.Entity::new("ConcDoc", properties=[
    @core.Property::string("status", nullable=false),
    @core.Property::string("title", nullable=false),
  ])
  let active_job_view = @core.Entity::filtered(
    "PendingConcJob",
    base_entity="ConcJob",
    match_exp=@core.BoolExp::atom(
      "status",
      @core.MatchOp::eq(Json::string("pending")),
    ),
  )
  let folder_ent = @core.Entity::new("ConcFolder", properties=[
    @core.Property::string("kind", nullable=false),
  ])
  let child_item_ent = @core.Entity::new("ConcChildItem", properties=[
    @core.Property::string("label", nullable=false),
  ])
  let profile_ent = @core.Entity::new("ConcProfile", properties=[
    @core.Property::string("bio", nullable=false),
  ])
  let account_ent = @core.Entity::new("ConcAccount", properties=[
    @core.Property::string("name", nullable=false),
  ])
  let folder_self_rel = @core.Relation::new(
    name=Some("ConcFolderTree"),
    source="ConcFolder",
    source_property="children",
    target="ConcFolder",
    target_property="parent",
    cardinality=@core.Cardinality::OneToMany,
    is_target_reliance=true,
  )
  let folder_item_rel = @core.Relation::new(
    name=Some("ConcFolderItems"),
    source="ConcFolder",
    source_property="items",
    target="ConcChildItem",
    target_property="folder",
    cardinality=@core.Cardinality::OneToMany,
    is_target_reliance=true,
  )
  let account_profile_rel = @core.Relation::new(
    name=Some("ConcAccountProfile"),
    source="ConcAccount",
    source_property="profile",
    target="ConcProfile",
    target_property="account",
    cardinality=@core.Cardinality::OneToOne,
    is_target_reliance=true,
  )
  @core.Schema::new(
    entities=[
      job_ent, doc_ent, active_job_view, folder_ent, child_item_ent, profile_ent,
      account_ent,
    ],
    relations=[folder_self_rel, folder_item_rel, account_profile_rel],
  )
}

///|
async fn run_delete_and_recheck_safety_suite(
  drv : &@driver.DatabaseDriver,
  dialect : @driver.Dialect,
) -> Unit {
  let schema = build_concurrency_row_lock_schema()
  let st = @storage.ERStorage::new(schema, dialect)
  st.setup(drv)
  let seed_evs : Array[@storage.RecordMutationEvent] = []

  // 1. Delete with relation predicate (non-local) + self-reliance + child entity cascade
  let _ = st.create(
    @kernel.Cap::mint(),
    drv,
    "ConcFolder",
    Map([
      ("id", @driver.SqlValue::Text("f_root")),
      ("kind", @driver.SqlValue::Text("root")),
    ]),
    seed_evs,
  )
  let _ = st.create(
    @kernel.Cap::mint(),
    drv,
    "ConcFolder",
    Map([
      ("id", @driver.SqlValue::Text("f_child")),
      ("kind", @driver.SqlValue::Text("sub")),
      ("parent", @driver.SqlValue::Text("f_root")),
    ]),
    seed_evs,
  )
  let _ = st.create(
    @kernel.Cap::mint(),
    drv,
    "ConcChildItem",
    Map([
      ("id", @driver.SqlValue::Text("item_1")),
      ("label", @driver.SqlValue::Text("special")),
      ("folder", @driver.SqlValue::Text("f_root")),
    ]),
    seed_evs,
  )
  let rel_del_evs : Array[@storage.RecordMutationEvent] = []
  let del_folders = st.delete(
    @kernel.Cap::mint(),
    drv,
    "ConcFolder",
    @storage.MatchExp::And(
      @storage.MatchExp::Eq("kind", @driver.SqlValue::Text("root")),
      @storage.MatchExp::RelationMatch(
        "items",
        @storage.MatchExp::Eq("label", @driver.SqlValue::Text("special")),
      ),
    ),
    rel_del_evs,
  )
  assert_eq(del_folders.length(), 1)
  assert_eq(st.find(drv, "ConcFolder").length(), 0)
  assert_eq(st.find(drv, "ConcChildItem").length(), 0)

  // 2. Local match_exp on self-reliance tree: child has kind="sub", must still cascade-delete!
  let _ = st.create(
    @kernel.Cap::mint(),
    drv,
    "ConcFolder",
    Map([
      ("id", @driver.SqlValue::Text("f_root2")),
      ("kind", @driver.SqlValue::Text("root")),
    ]),
    seed_evs,
  )
  let _ = st.create(
    @kernel.Cap::mint(),
    drv,
    "ConcFolder",
    Map([
      ("id", @driver.SqlValue::Text("f_child2")),
      ("kind", @driver.SqlValue::Text("sub")),
      ("parent", @driver.SqlValue::Text("f_root2")),
    ]),
    seed_evs,
  )
  let local_tree_evs : Array[@storage.RecordMutationEvent] = []
  let del_folders2 = st.delete(
    @kernel.Cap::mint(),
    drv,
    "ConcFolder",
    @storage.MatchExp::Eq("kind", @driver.SqlValue::Text("root")),
    local_tree_evs,
  )
  assert_eq(del_folders2.length(), 1)
  assert_eq(st.find(drv, "ConcFolder").length(), 0)

  // 3. 1:1 reliance where root holds inline FK `profile`, match_exp checks `IsNotNull("profile")`.
  //    Phase 2c nulls `profile` on root before Phase 3 DELETE -> must NOT reject delete!
  let _ = st.create(
    @kernel.Cap::mint(),
    drv,
    "ConcProfile",
    Map([
      ("id", @driver.SqlValue::Text("prof_1")),
      ("bio", @driver.SqlValue::Text("hi")),
    ]),
    seed_evs,
  )
  let _ = st.create(
    @kernel.Cap::mint(),
    drv,
    "ConcAccount",
    Map([
      ("id", @driver.SqlValue::Text("acc_1")),
      ("name", @driver.SqlValue::Text("alice")),
      ("profile", @driver.SqlValue::Text("prof_1")),
    ]),
    seed_evs,
  )
  let fk_del_evs : Array[@storage.RecordMutationEvent] = []
  let del_accs = st.delete(
    @kernel.Cap::mint(),
    drv,
    "ConcAccount",
    @storage.MatchExp::IsNotNull("profile"),
    fk_del_evs,
  )
  assert_eq(del_accs.length(), 1)
  assert_eq(st.find(drv, "ConcAccount").length(), 0)
  assert_eq(st.find(drv, "ConcProfile").length(), 0)

  // 4. Partial-delete rollback guard: if prior cascade side effects occurred and root DELETE
  //    returns fewer rows than expected, delete_in_tx MUST raise RetryableConflict (40001).
  let _ = st.create(
    @kernel.Cap::mint(),
    drv,
    "ConcFolder",
    Map([
      ("id", @driver.SqlValue::Text("f_guard_root")),
      ("kind", @driver.SqlValue::Text("root")),
    ]),
    seed_evs,
  )
  let _ = st.create(
    @kernel.Cap::mint(),
    drv,
    "ConcChildItem",
    Map([
      ("id", @driver.SqlValue::Text("item_guard")),
      ("label", @driver.SqlValue::Text("must_not_orphan")),
      ("folder", @driver.SqlValue::Text("f_guard_root")),
    ]),
    seed_evs,
  )
  let raw_tx = drv.begin_transaction(@driver.IsolationLevel::ReadCommitted)
  let spy_log = V21SqlLog::new()
  let spy_tx : V21SpyTx = {
    inner: raw_tx,
    log: spy_log,
    drop_root_delete_returning: true,
  }
  let mut saw_retryable_40001 = false
  let guard_evs : Array[@storage.RecordMutationEvent] = []
  try {
    let _ = st.delete_in_tx(
      @kernel.Cap::mint(),
      spy_tx,
      "ConcFolder",
      @storage.MatchExp::Eq("kind", @driver.SqlValue::Text("root")),
      guard_evs,
    )
  } catch {
    @storage.StorageError::Driver(
      @driver.DriverError::RetryableConflict(sqlstate=Some("40001"), ..),
    ) => saw_retryable_40001 = true
    _ => fail("expected RetryableConflict(40001) on partial cascade delete")
  }
  drv.rollback(raw_tx)
  assert_true(saw_retryable_40001)
  // After rollback, neither root nor child was partially deleted!
  assert_eq(st.find(drv, "ConcFolder").length(), 1)
  assert_eq(st.find(drv, "ConcChildItem").length(), 1)

  // 5. SQL spy check on PG: pre-query carries FOR UPDATE and UPDATE/local DELETE re-verify predicate
  if dialect == @driver.Dialect::Postgres {
    let _ = st.create(
      @kernel.Cap::mint(),
      drv,
      "ConcJob",
      Map([
        ("id", @driver.SqlValue::Text("job_spy")),
        ("status", @driver.SqlValue::Text("pending")),
        ("owner", @driver.SqlValue::Text("none")),
        ("priority", @driver.SqlValue::Int(1L)),
      ]),
      seed_evs,
    )
    let tx_u = drv.begin_transaction(@driver.IsolationLevel::ReadCommitted)
    let log_u = V21SqlLog::new()
    let spy_u : V21SpyTx = {
      inner: tx_u,
      log: log_u,
      drop_root_delete_returning: false,
    }
    let spy_evs : Array[@storage.RecordMutationEvent] = []
    let _ = st.update_in_tx(
      @kernel.Cap::mint(),
      spy_u,
      "ConcJob",
      @storage.MatchExp::And(
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("job_spy")),
        @storage.MatchExp::Eq("status", @driver.SqlValue::Text("pending")),
      ),
      Map([("owner", @driver.SqlValue::Text("spy_owner"))]),
      spy_evs,
      old_record_policy=@storage.UpdateOldRecordPolicy::FullSnapshot,
    )
    drv.commit(tx_u)
    assert_true(
      log_u.statements
      .iter()
      .any(fn(s) { s.has_prefix("SELECT ") && s.contains(" FOR UPDATE") }),
    )
    assert_true(
      log_u.statements
      .iter()
      .any(fn(s) {
        s.has_prefix("UPDATE ") &&
        s.contains(" AND (") &&
        s.contains("\"status\"")
      }),
    )

    let tx_d = drv.begin_transaction(@driver.IsolationLevel::ReadCommitted)
    let log_d = V21SqlLog::new()
    let spy_d : V21SpyTx = {
      inner: tx_d,
      log: log_d,
      drop_root_delete_returning: false,
    }
    let _ = st.delete_in_tx(
      @kernel.Cap::mint(),
      spy_d,
      "ConcJob",
      @storage.MatchExp::And(
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("job_spy")),
        @storage.MatchExp::Eq("status", @driver.SqlValue::Text("pending")),
      ),
      spy_evs,
    )
    drv.commit(tx_d)
    assert_true(
      log_d.statements
      .iter()
      .any(fn(s) { s.has_prefix("SELECT ") && s.contains(" FOR UPDATE") }),
    )
    assert_true(
      log_d.statements
      .iter()
      .any(fn(s) {
        s.has_prefix("DELETE FROM ") &&
        s.contains(" AND (") &&
        s.contains("\"status\"") &&
        s.contains(" RETURNING ")
      }),
    )
  }
}

///|
async fn run_pg_concurrency_lost_update_suite(
  pg_drv : &@driver.DatabaseDriver,
) -> Unit {
  let schema = build_concurrency_row_lock_schema()
  let st = @storage.ERStorage::new(schema, @driver.Dialect::Postgres)
  st.setup(pg_drv)
  let seed_evs : Array[@storage.RecordMutationEvent] = []

  // 1. Concurrent PG READ COMMITTED non-blind update_in_tx Lost Update check (FullSnapshot)
  let _ = st.create(
    @kernel.Cap::mint(),
    pg_drv,
    "ConcJob",
    Map([
      ("id", @driver.SqlValue::Text("job_1")),
      ("status", @driver.SqlValue::Text("pending")),
      ("owner", @driver.SqlValue::Text("none")),
      ("priority", @driver.SqlValue::Int(1L)),
    ]),
    seed_evs,
  )
  let tx1 = pg_drv.begin_transaction(@driver.IsolationLevel::ReadCommitted)
  let ev1 : Array[@storage.RecordMutationEvent] = []
  let u1 = st.update_in_tx(
    @kernel.Cap::mint(),
    tx1,
    "ConcJob",
    @storage.MatchExp::And(
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("job_1")),
      @storage.MatchExp::Eq("status", @driver.SqlValue::Text("pending")),
    ),
    Map([
      ("status", @driver.SqlValue::Text("claimed")),
      ("owner", @driver.SqlValue::Text("worker_1")),
    ]),
    ev1,
    old_record_policy=@storage.UpdateOldRecordPolicy::FullSnapshot,
  )
  assert_eq(u1.length(), 1)
  let mut u2_count = -1
  let mut ev2_count = -1
  @async.with_task_group(async fn(group) {
    let t2 = group.spawn(async fn() {
      let tx2 = pg_drv.begin_transaction(@driver.IsolationLevel::ReadCommitted)
      let ev2 : Array[@storage.RecordMutationEvent] = []
      let u2 = st.update_in_tx(
        @kernel.Cap::mint(),
        tx2,
        "ConcJob",
        @storage.MatchExp::And(
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text("job_1")),
          @storage.MatchExp::Eq("status", @driver.SqlValue::Text("pending")),
        ),
        Map([
          ("status", @driver.SqlValue::Text("claimed")),
          ("owner", @driver.SqlValue::Text("worker_2")),
        ]),
        ev2,
        old_record_policy=@storage.UpdateOldRecordPolicy::FullSnapshot,
      )
      pg_drv.commit(tx2)
      (u2.length(), ev2.length())
    })
    @async.sleep(100)
    pg_drv.commit(tx1)
    let (c, ec) = t2.wait()
    u2_count = c
    ev2_count = ec
  })
  assert_eq(u2_count, 0)
  assert_eq(ev2_count, 0)
  let final_job = st.find_one(
    pg_drv,
    "ConcJob",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("job_1")),
  )
  assert_eq(
    final_job.unwrap().get("owner"),
    Some(@driver.SqlValue::Text("worker_1")),
  )

  // 2. Concurrent PG READ COMMITTED non-blind update via FilteredEntity view (also exercises PlanDriven MinimalColumnProjection)
  let _ = st.create(
    @kernel.Cap::mint(),
    pg_drv,
    "ConcJob",
    Map([
      ("id", @driver.SqlValue::Text("job_v")),
      ("status", @driver.SqlValue::Text("pending")),
      ("owner", @driver.SqlValue::Text("none")),
      ("priority", @driver.SqlValue::Int(2L)),
    ]),
    seed_evs,
  )
  let vtx1 = pg_drv.begin_transaction(@driver.IsolationLevel::ReadCommitted)
  let vev1 : Array[@storage.RecordMutationEvent] = []
  let vu1 = st.update_in_tx(
    @kernel.Cap::mint(),
    vtx1,
    "PendingConcJob",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("job_v")),
    Map([
      ("status", @driver.SqlValue::Text("claimed")),
      ("owner", @driver.SqlValue::Text("view_worker_1")),
    ]),
    vev1,
    old_record_policy=@storage.UpdateOldRecordPolicy::PlanDriven,
  )
  assert_eq(vu1.length(), 1)
  let mut vu2_count = -1
  let mut vev2_count = -1
  @async.with_task_group(async fn(group) {
    let t2 = group.spawn(async fn() {
      let vtx2 = pg_drv.begin_transaction(@driver.IsolationLevel::ReadCommitted)
      let vev2 : Array[@storage.RecordMutationEvent] = []
      let vu2 = st.update_in_tx(
        @kernel.Cap::mint(),
        vtx2,
        "PendingConcJob",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("job_v")),
        Map([
          ("status", @driver.SqlValue::Text("claimed")),
          ("owner", @driver.SqlValue::Text("view_worker_2")),
        ]),
        vev2,
        old_record_policy=@storage.UpdateOldRecordPolicy::PlanDriven,
      )
      pg_drv.commit(vtx2)
      (vu2.length(), vev2.length())
    })
    @async.sleep(100)
    pg_drv.commit(vtx1)
    let (c, ec) = t2.wait()
    vu2_count = c
    vev2_count = ec
  })
  assert_eq(vu2_count, 0)
  assert_eq(vev2_count, 0)
  let final_vjob = st.find_one(
    pg_drv,
    "ConcJob",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("job_v")),
  )
  assert_eq(
    final_vjob.unwrap().get("owner"),
    Some(@driver.SqlValue::Text("view_worker_1")),
  )

  // 3. Concurrent PG READ COMMITTED delete_in_tx Lost Update check (must not delete newly published doc)
  let _ = st.create(
    @kernel.Cap::mint(),
    pg_drv,
    "ConcDoc",
    Map([
      ("id", @driver.SqlValue::Text("doc_1")),
      ("status", @driver.SqlValue::Text("draft")),
      ("title", @driver.SqlValue::Text("Draft Spec")),
    ]),
    seed_evs,
  )
  let dtx1 = pg_drv.begin_transaction(@driver.IsolationLevel::ReadCommitted)
  let dev1 : Array[@storage.RecordMutationEvent] = []
  let du1 = st.update_in_tx(
    @kernel.Cap::mint(),
    dtx1,
    "ConcDoc",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("doc_1")),
    Map([("status", @driver.SqlValue::Text("published"))]),
    dev1,
  )
  assert_eq(du1.length(), 1)
  let mut del2_count = -1
  let mut del_ev2_count = -1
  @async.with_task_group(async fn(group) {
    let t2 = group.spawn(async fn() {
      let dtx2 = pg_drv.begin_transaction(@driver.IsolationLevel::ReadCommitted)
      let dev2 : Array[@storage.RecordMutationEvent] = []
      let d2 = st.delete_in_tx(
        @kernel.Cap::mint(),
        dtx2,
        "ConcDoc",
        @storage.MatchExp::And(
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text("doc_1")),
          @storage.MatchExp::Eq("status", @driver.SqlValue::Text("draft")),
        ),
        dev2,
      )
      pg_drv.commit(dtx2)
      (d2.length(), dev2.length())
    })
    @async.sleep(100)
    pg_drv.commit(dtx1)
    let (c, ec) = t2.wait()
    del2_count = c
    del_ev2_count = ec
  })
  assert_eq(del2_count, 0)
  assert_eq(del_ev2_count, 0)
  let surviving_doc = st.find_one(
    pg_drv,
    "ConcDoc",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("doc_1")),
  )
  assert_true(surviving_doc is Some(_))
  assert_eq(
    surviving_doc.unwrap().get("status"),
    Some(@driver.SqlValue::Text("published")),
  )
}

///|
async test "pgvector container: default isolated db has no vector (42704) and on-demand CREATE EXTENSION vector works" {
  let _ : Unit = @driver.with_isolated_pg_db("v21_pgvec", max_connections=4, async fn(
    pg,
  ) {
    let pg_drv : &@driver.DatabaseDriver = pg
    let ext_before = pg_drv.query(
      "SELECT extname FROM pg_extension WHERE extname = 'vector'",
      [],
    )
    assert_eq(ext_before.length(), 0)

    let _ = pg_drv.execute(
      "CREATE TABLE \"VecProbe\" (\"id\" TEXT PRIMARY KEY, \"embedding\" TEXT)",
      [],
    )
    let mut saw_42704 = false
    try {
      let _ = pg_drv.execute(
        "CREATE INDEX \"idx_vec_probe\" ON \"VecProbe\" USING hnsw (\"embedding\" vector_cosine_ops)",
        [],
      )
    } catch {
      @driver.DriverError::QueryFailed(sqlstate=Some("42704"), ..) =>
        saw_42704 = true
      _ => fail("expected 42704 before CREATE EXTENSION vector")
    }
    assert_true(saw_42704)

    let _ = pg_drv.execute("CREATE EXTENSION IF NOT EXISTS vector", [])
    let ext_after = pg_drv.query(
      "SELECT extname FROM pg_extension WHERE extname = 'vector'",
      [],
    )
    assert_eq(ext_after.length(), 1)

    let _ = pg_drv.execute(
      "CREATE TABLE \"VecDocs\" (\"id\" TEXT PRIMARY KEY, \"embedding\" vector(3))",
      [],
    )
    let _ = pg_drv.execute(
      "CREATE INDEX \"idx_vecdocs_hnsw\" ON \"VecDocs\" USING hnsw (\"embedding\" vector_cosine_ops)",
      [],
    )
    let _ = pg_drv.execute(
      "INSERT INTO \"VecDocs\" (\"id\", \"embedding\") VALUES ('far', '[0,1,0]'), ('near', '[0.99,0.1,0]')",
      [],
    )
    let rows = pg_drv.query(
      "SELECT \"id\" FROM \"VecDocs\" ORDER BY \"embedding\" <=> $1::vector ASC",
      [@driver.SqlValue::Text("[1,0,0]")],
    )
    assert_eq(rows.length(), 2)
    assert_eq(rows[0].get_at(0), Some(@driver.SqlValue::Text("near")))
    assert_eq(rows[1].get_at(0), Some(@driver.SqlValue::Text("far")))
  })
}

///|
async test "sqlite + pg delete safety, self-reliance, Phase 2c cleared FK, and partial-delete rollback guard" {
  let sq : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_delete_and_recheck_safety_suite(sq, @driver.Dialect::Sqlite)
  sq.close()

  let _ : Unit = @driver.with_isolated_pg_db(
    "v21_del_safe",
    max_connections=4,
    async fn(pg) {
      let pg_drv : &@driver.DatabaseDriver = pg
      run_delete_and_recheck_safety_suite(pg_drv, @driver.Dialect::Postgres)
    },
  )
}

///|
async test "pg READ COMMITTED non-blind update_in_tx and delete_in_tx eliminate Lost Update" {
  let _ : Unit = @driver.with_isolated_pg_db("v21_rc_lock", max_connections=8, async fn(
    pg,
  ) {
    let pg_drv : &@driver.DatabaseDriver = pg
    run_pg_concurrency_lost_update_suite(pg_drv)
  })
}
