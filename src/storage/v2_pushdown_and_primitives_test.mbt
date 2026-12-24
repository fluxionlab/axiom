///|
priv struct SqlSpyEntry {
  kind : String
  sql : String
}

///|
priv struct SqlSpyLog {
  entries : Array[SqlSpyEntry]
}

///|
fn SqlSpyLog::new() -> SqlSpyLog {
  { entries: [], }
}

///|
fn SqlSpyLog::clear(self : SqlSpyLog) -> Unit {
  self.entries.clear()
}

///|
fn classify_sql_kind(sql : String) -> String {
  let trimmed = sql.trim().to_owned()
  if trimmed.has_prefix("SELECT") || trimmed.has_prefix("WITH") {
    "SELECT"
  } else if trimmed.has_prefix("UPDATE") {
    "UPDATE"
  } else if trimmed.has_prefix("INSERT") {
    "INSERT"
  } else if trimmed.has_prefix("DELETE") {
    "DELETE"
  } else {
    "OTHER"
  }
}

///|
fn SqlSpyLog::record(self : SqlSpyLog, sql : String) -> Unit {
  self.entries.push({ kind: classify_sql_kind(sql), sql, })
}

///|
fn SqlSpyLog::count_kind(self : SqlSpyLog, kind : String) -> Int32 {
  let mut c = 0
  for e in self.entries {
    if e.kind == kind {
      c = c + 1
    }
  }
  c
}

///|
fn SqlSpyLog::sqls_of_kind(self : SqlSpyLog, kind : String) -> Array[String] {
  let out : Array[String] = []
  for e in self.entries {
    if e.kind == kind {
      out.push(e.sql)
    }
  }
  out
}

///|
priv struct SqlSpyTx {
  inner : &@driver.TransactionConn
  log : SqlSpyLog
}

///|
impl @driver.TransactionConn for SqlSpyTx with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for SqlSpyTx with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for SqlSpyTx with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @driver.TransactionConn for SqlSpyTx with fn query(self, sql, params) {
  let rows = self.inner.query(sql, params)
  self.log.record(sql)
  rows
}

///|
impl @driver.TransactionConn for SqlSpyTx with fn execute(self, sql, params) {
  let res = self.inner.execute(sql, params)
  self.log.record(sql)
  res
}

///|
impl @driver.TransactionConn for SqlSpyTx with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for SqlSpyTx with fn rollback_to_savepoint(
  self,
  name,
) {
  self.inner.rollback_to_savepoint(name)
}

///|
impl @driver.TransactionConn for SqlSpyTx with fn release_savepoint(self, name) {
  self.inner.release_savepoint(name)
}

///|
priv struct SqlSpyDriver {
  inner : &@driver.DatabaseDriver
  log : SqlSpyLog
}

///|
fn SqlSpyDriver::wrap(
  inner : &@driver.DatabaseDriver,
) -> (SqlSpyDriver, SqlSpyLog) {
  let log = SqlSpyLog::new()
  ({ inner, log, }, log)
}

///|
impl @driver.DatabaseDriver for SqlSpyDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for SqlSpyDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for SqlSpyDriver with fn query(self, sql, params) {
  let rows = self.inner.query(sql, params)
  self.log.record(sql)
  rows
}

///|
impl @driver.DatabaseDriver for SqlSpyDriver with fn execute(self, sql, params) {
  let res = self.inner.execute(sql, params)
  self.log.record(sql)
  res
}

///|
impl @driver.DatabaseDriver for SqlSpyDriver with fn begin_transaction(
  self,
  isolation,
) {
  let inner_tx = self.inner.begin_transaction(isolation)
  ({ inner: inner_tx, log: self.log, } : SqlSpyTx)
}

///|
impl @driver.DatabaseDriver for SqlSpyDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for SqlSpyDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for SqlSpyDriver with fn try_acquire_advisory_lock(
  self,
  lock_key,
) {
  self.inner.try_acquire_advisory_lock(lock_key)
}

///|
impl @driver.DatabaseDriver for SqlSpyDriver with fn close(self) {
  self.inner.close()
}

///|
fn dec_val(s : String) -> @driver.SqlValue raise {
  @driver.SqlValue::Decimal(@core.DecimalValue::from_string(s))
}

///|
async fn run_c02_01_blind_update_and_fallback_suite(
  raw_driver : &@driver.DatabaseDriver,
) -> Unit {
  let (spy_drv, log) = SqlSpyDriver::wrap(raw_driver)
  let drv : &@driver.DatabaseDriver = spy_drv
  let dialect = drv.dialect()

  let ledger_item = @core.Entity::new(
    "LedgerItem",
    properties=[
      @core.Property::decimal("amount", precision=18, scale=6),
      @core.Property::string("memo", nullable=true),
      @core.Property::string("large_payload", nullable=true),
      @core.Property::string("status"),
    ],
    check_constraints=[
      @core.CheckConstraint::new(
        "non_neg_amount",
        @core.ScalarExpr::Compare(
          op=@core.ScalarCompareOp::Gte,
          lhs=@core.ScalarExpr::Column("amount"),
          rhs=@core.ScalarExpr::IntLit(0L),
        ),
      ),
    ],
  )
  let plain_checked = @core.Entity::new(
    "PlainChecked",
    properties=[
      @core.Property::decimal("balance", precision=18, scale=6),
      @core.Property::string("label", nullable=true),
    ],
    check_constraints=[
      @core.CheckConstraint::new(
        "balance_non_neg",
        @core.ScalarExpr::Compare(
          op=@core.ScalarCompareOp::Gte,
          lhs=@core.ScalarExpr::Column("balance"),
          rhs=@core.ScalarExpr::IntLit(0L),
        ),
      ),
    ],
  )
  let audited_item = @core.Entity::new("AuditedItem", properties=[
    @core.Property::string("title"),
    @core.Property::string("notes", nullable=true),
  ])
  let ident_item = @core.Entity::new(
    "IdentItem",
    properties=[
      @core.Property::string("tenant"),
      @core.Property::string("code"),
      @core.Property::string("note", nullable=true),
    ],
    identity=Some(
      @core.EntityIdentity::new("ident_tenant_code", ["tenant", "code"]),
    ),
  )
  let owner = @core.Entity::new("TaskOwner", properties=[
    @core.Property::string("name"),
  ])
  let task = @core.Entity::new("OwnedTask", properties=[
    @core.Property::string("title"),
    @core.Property::int("priority"),
  ])
  let task_owner_rel = @core.Relation::new(
    name=Some("OwnedTask_owner"),
    source="OwnedTask",
    target="TaskOwner",
    source_property="owner",
    target_property="tasks",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let cat_owner = @core.Entity::new("CatOwner", properties=[
    @core.Property::string("name"),
    @core.Property::int(
      "total_lives",
      computation=Some(
        @core.ComputationSpec::Summation(
          @core.SummationSpec::new(
            record_name="Cat",
            property_name=Some("cats"),
            value_field="lives",
          ),
        ),
      ),
    ),
  ])
  let cat = @core.Entity::new("Cat", properties=[
    @core.Property::string("name"),
    @core.Property::int("lives"),
    @core.Property::string("fur_notes", nullable=true),
  ])
  let dog = @core.Entity::new("Dog", properties=[
    @core.Property::string("name"),
    @core.Property::string("breed"),
  ])
  let animal = @core.Entity::merged("Animal", input_entities=["Cat", "Dog"], common_properties=[
    @core.Property::string("name"),
  ])
  let cat_owner_rel = @core.Relation::new(
    name=Some("CatOwner_cats"),
    source="CatOwner",
    target="Cat",
    source_property="cats",
    target_property="cat_owner",
    cardinality=@core.Cardinality::OneToMany,
  )

  let sum_dict = @core.RealDictionary::new(
    "total_ledger_amount",
    @core.ScalarType::Decimal(precision=18, scale=6),
    computation=Some(
      @core.ComputationSpec::Summation(
        @core.SummationSpec::new(record_name="LedgerItem", value_field="amount"),
      ),
    ),
  )
  let audited_se = @core.RecordMutationSideEffect::new(
    name="audit_update_se",
    record_name="AuditedItem",
    handler_name="noop",
    mutation_types=[@core.MutationEventKind::Update],
  )

  let schema = @core.Schema::new(
    entities=[
      ledger_item, plain_checked, audited_item, ident_item, owner, task, cat_owner,
      cat, dog, animal,
    ],
    relations=[task_owner_rel, cat_owner_rel],
    dictionaries=[sum_dict],
    side_effects=[audited_se],
  )

  // Verify Pass 3 compiled expectations
  let rp_ledger = schema.plan().find_record_plan("LedgerItem").unwrap()
  assert_eq(rp_ledger.requires_full_old_record_snapshot, false)
  assert_eq(rp_ledger.live_old_columns, ["amount"])
  let rp_plain = schema.plan().find_record_plan("PlainChecked").unwrap()
  assert_eq(rp_plain.requires_full_old_record_snapshot, false)
  assert_eq(rp_plain.live_old_columns, [])
  let rp_audited = schema.plan().find_record_plan("AuditedItem").unwrap()
  assert_eq(rp_audited.requires_full_old_record_snapshot, true)

  let storage = @storage.ERStorage::new(schema, dialect)
  storage.setup(drv)

  // Seed data
  let evs : Array[@storage.RecordMutationEvent] = []
  let l1 = storage.create(
    @kernel.Cap::mint(),
    drv,
    "LedgerItem",
    Map([
      ("id", @driver.SqlValue::Text("l1")),
      ("amount", dec_val("10.500000")),
      ("memo", @driver.SqlValue::Text("m1")),
      ("large_payload", @driver.SqlValue::Text("BIG_BLOB_1")),
      ("status", @driver.SqlValue::Text("open")),
    ]),
    evs,
  )
  let l2 = storage.create(
    @kernel.Cap::mint(),
    drv,
    "LedgerItem",
    Map([
      ("id", @driver.SqlValue::Text("l2")),
      ("amount", dec_val("20.250000")),
      ("memo", @driver.SqlValue::Text("m2")),
      ("large_payload", @driver.SqlValue::Text("BIG_BLOB_2")),
      ("status", @driver.SqlValue::Text("open")),
    ]),
    evs,
  )
  assert_eq(l1.id(), Some("l1"))
  assert_eq(l2.id(), Some("l2"))

  // 1. BLIND SET-LEVEL UPDATE: patch={"memo": "updated"} disjoint from live_old_columns=["amount"]
  log.clear()
  let blind_evs : Array[@storage.RecordMutationEvent] = []
  let blind_updated = storage.update(
    @kernel.Cap::mint(),
    drv,
    "LedgerItem",
    @storage.MatchExp::Eq("status", @driver.SqlValue::Text("open")),
    Map([("memo", @driver.SqlValue::Text("batch_memo"))]),
    blind_evs,
    old_record_policy=@storage.UpdateOldRecordPolicy::PlanDriven,
  )
  assert_eq(log.count_kind("SELECT"), 0)
  assert_eq(log.count_kind("UPDATE"), 1)
  assert_eq(blind_updated.length(), 2)
  assert_eq(blind_updated[0].id(), Some("l1"))
  assert_eq(blind_updated[1].id(), Some("l2"))
  assert_eq(
    blind_updated[0].get("memo"),
    Some(@driver.SqlValue::Text("batch_memo")),
  )
  assert_eq(
    blind_updated[0].get("large_payload"),
    Some(@driver.SqlValue::Text("BIG_BLOB_1")),
  )
  assert_eq(blind_evs.length(), 2)
  assert_eq(blind_evs[0].old_record, None)
  assert_eq(blind_evs[0].changed_keys, ["memo"])

  // 2. BLIND SET-LEVEL UPDATE enforcing DB CheckConstraint & rolling back with 0 pre-SELECTs
  let _ = storage.create(
    @kernel.Cap::mint(),
    drv,
    "PlainChecked",
    Map([
      ("id", @driver.SqlValue::Text("pc1")),
      ("balance", dec_val("50.000000")),
      ("label", @driver.SqlValue::Text("ok")),
    ]),
    evs,
  )
  log.clear()
  let mut saw_chk_err = false
  try {
    let _ = storage.update(
      @kernel.Cap::mint(),
      drv,
      "PlainChecked",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("pc1")),
      Map([("balance", dec_val("-1.000000"))]),
      evs,
      old_record_policy=@storage.UpdateOldRecordPolicy::PlanDriven,
    )
  } catch {
    @storage.StorageError::CheckConstraintViolation(
      entity="PlainChecked",
      constraint="balance_non_neg",
      ..
    ) => saw_chk_err = true
    _ => fail("expected CheckConstraintViolation on PlainChecked")
  }
  assert_true(saw_chk_err)
  assert_eq(log.count_kind("SELECT"), 0)
  let pc_after = storage
    .find_one(
      drv,
      "PlainChecked",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("pc1")),
    )
    .unwrap()
  assert_eq(pc_after.get("balance"), Some(dec_val("50.000000")))

  // 3. MINIMAL COLUMN PROJECTION: patch={"amount": ...} intersects live_old_columns=["amount"]
  log.clear()
  let min_evs : Array[@storage.RecordMutationEvent] = []
  let min_updated = storage.update(
    @kernel.Cap::mint(),
    drv,
    "LedgerItem",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("l1")),
    Map([("amount", dec_val("15.750000"))]),
    min_evs,
    old_record_policy=@storage.UpdateOldRecordPolicy::PlanDriven,
  )
  assert_eq(log.count_kind("SELECT"), 1)
  let min_sel_sql = log.sqls_of_kind("SELECT")[0]
  assert_true(min_sel_sql.contains("\"id\""))
  assert_true(min_sel_sql.contains("\"amount\""))
  assert_false(min_sel_sql.contains("large_payload"))
  assert_false(min_sel_sql.contains("memo"))
  assert_false(min_sel_sql.contains("status"))
  assert_eq(min_updated.length(), 1)
  assert_eq(min_updated[0].get("amount"), Some(dec_val("15.750000")))
  assert_eq(
    min_updated[0].get("large_payload"),
    Some(@driver.SqlValue::Text("BIG_BLOB_1")),
  )
  assert_eq(min_evs.length(), 1)
  assert_eq(
    min_evs[0].old_record.unwrap().get("amount"),
    Some(dec_val("10.500000")),
  )
  assert_eq(
    min_evs[0].record.unwrap().get("large_payload"),
    Some(@driver.SqlValue::Text("BIG_BLOB_1")),
  )
  assert_eq(min_evs[0].changed_keys, ["amount"])

  // 4. DEFAULT BACKWARD-COMPATIBLE FullSnapshot on low-level ERStorage::update
  log.clear()
  let compat_evs : Array[@storage.RecordMutationEvent] = []
  let _ = storage.update(
    @kernel.Cap::mint(),
    drv,
    "LedgerItem",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("l1")),
    Map([("memo", @driver.SqlValue::Text("batch_memo"))]),
    compat_evs,
  )
  assert_eq(log.count_kind("SELECT"), 1)
  assert_eq(compat_evs.length(), 1)
  assert_true(compat_evs[0].old_record is Some(_))
  assert_eq(
    compat_evs[0].old_record.unwrap().get("large_payload"),
    Some(@driver.SqlValue::Text("BIG_BLOB_1")),
  )
  // No-op value change in FullSnapshot -> empty changed_keys
  assert_eq(compat_evs[0].changed_keys, [])

  // 5. requires_full_old_record_snapshot == true (static SideEffect) -> FullSnapshot fallback
  let _ = storage.create(
    @kernel.Cap::mint(),
    drv,
    "AuditedItem",
    Map([
      ("id", @driver.SqlValue::Text("a1")),
      ("title", @driver.SqlValue::Text("t1")),
      ("notes", @driver.SqlValue::Text("n1")),
    ]),
    evs,
  )
  log.clear()
  let aud_evs : Array[@storage.RecordMutationEvent] = []
  let _ = storage.update(
    @kernel.Cap::mint(),
    drv,
    "AuditedItem",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("a1")),
    Map([("notes", @driver.SqlValue::Text("n2"))]),
    aud_evs,
    old_record_policy=@storage.UpdateOldRecordPolicy::PlanDriven,
  )
  assert_eq(log.count_kind("SELECT"), 1)
  assert_eq(
    aud_evs[0].old_record.unwrap().get("title"),
    Some(@driver.SqlValue::Text("t1")),
  )

  // 6. Entity.identity conservative fallback: non-identity column is blind (0 SELECT),
  //    mutating identity column falls back & rejects different value
  let _ = storage.create(
    @kernel.Cap::mint(),
    drv,
    "IdentItem",
    Map([
      ("id", @driver.SqlValue::Text("id1")),
      ("tenant", @driver.SqlValue::Text("t1")),
      ("code", @driver.SqlValue::Text("c1")),
      ("note", @driver.SqlValue::Text("v1")),
    ]),
    evs,
  )
  log.clear()
  let _ = storage.update(
    @kernel.Cap::mint(),
    drv,
    "IdentItem",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("id1")),
    Map([("note", @driver.SqlValue::Text("v2"))]),
    evs,
    old_record_policy=@storage.UpdateOldRecordPolicy::PlanDriven,
  )
  assert_eq(log.count_kind("SELECT"), 0)

  let mut saw_ident_err = false
  try {
    let _ = storage.update(
      @kernel.Cap::mint(),
      drv,
      "IdentItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("id1")),
      Map([("code", @driver.SqlValue::Text("c2"))]),
      evs,
      old_record_policy=@storage.UpdateOldRecordPolicy::PlanDriven,
    )
  } catch {
    @storage.StorageError::InvalidRecord(msg) if msg.contains(
        "immutable identity",
      ) => saw_ident_err = true
    _ => fail("expected immutable identity error")
  }
  assert_true(saw_ident_err)

  // 7. Inline FK conservative fallback: non-FK column is blind (0 SELECT), FK column falls back
  let _ = storage.create(
    @kernel.Cap::mint(),
    drv,
    "TaskOwner",
    Map([
      ("id", @driver.SqlValue::Text("o1")),
      ("name", @driver.SqlValue::Text("Alice")),
    ]),
    evs,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    drv,
    "TaskOwner",
    Map([
      ("id", @driver.SqlValue::Text("o2")),
      ("name", @driver.SqlValue::Text("Bob")),
    ]),
    evs,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    drv,
    "OwnedTask",
    Map([
      ("id", @driver.SqlValue::Text("t1")),
      ("title", @driver.SqlValue::Text("orig")),
      ("priority", @driver.SqlValue::Int(1L)),
      ("owner", @driver.SqlValue::Text("o1")),
    ]),
    evs,
  )
  log.clear()
  let _ = storage.update(
    @kernel.Cap::mint(),
    drv,
    "OwnedTask",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("t1")),
    Map([("title", @driver.SqlValue::Text("renamed"))]),
    evs,
    old_record_policy=@storage.UpdateOldRecordPolicy::PlanDriven,
  )
  assert_eq(log.count_kind("SELECT"), 0)

  log.clear()
  let fk_evs : Array[@storage.RecordMutationEvent] = []
  let _ = storage.update(
    @kernel.Cap::mint(),
    drv,
    "OwnedTask",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("t1")),
    Map([("owner", @driver.SqlValue::Text("o2"))]),
    fk_evs,
    old_record_policy=@storage.UpdateOldRecordPolicy::PlanDriven,
  )
  assert_eq(log.count_kind("SELECT"), 1)
  assert_eq(
    fk_evs[0].old_record.unwrap().get("owner"),
    Some(@driver.SqlValue::Text("o1")),
  )

  // 8. MergedEntity concrete-input live_old_columns union (e.g. inline FK + Summation on Cat)
  //    AND abstract MergedEntity conservative fallback (enforces per-row __type anti-pollution)
  let _ = storage.create(
    @kernel.Cap::mint(),
    drv,
    "CatOwner",
    Map([
      ("id", @driver.SqlValue::Text("co1")),
      ("name", @driver.SqlValue::Text("Carol")),
    ]),
    evs,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    drv,
    "Cat",
    Map([
      ("id", @driver.SqlValue::Text("cat1")),
      ("name", @driver.SqlValue::Text("Mittens")),
      ("lives", @driver.SqlValue::Int(9L)),
      ("fur_notes", @driver.SqlValue::Text("VERY_WIDE_UNWATCHED_NOTES")),
      ("cat_owner", @driver.SqlValue::Text("co1")),
    ]),
    evs,
  )
  log.clear()
  let cat_evs : Array[@storage.RecordMutationEvent] = []
  let cat_upd = storage.update(
    @kernel.Cap::mint(),
    drv,
    "Cat",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("cat1")),
    Map([("lives", @driver.SqlValue::Int(8L))]),
    cat_evs,
    old_record_policy=@storage.UpdateOldRecordPolicy::PlanDriven,
  )
  // MinimalColumnProjection must include Cat's inline FK `cat_owner` and `lives`,
  // while omitting dead wide column `fur_notes` from the pre-SELECT!
  assert_eq(log.count_kind("SELECT"), 1)
  let cat_sel = log.sqls_of_kind("SELECT")[0]
  assert_true(cat_sel.contains("cat_owner"))
  assert_true(cat_sel.contains("lives"))
  assert_false(cat_sel.contains("fur_notes"))
  assert_eq(
    cat_upd[0].get("fur_notes"),
    Some(@driver.SqlValue::Text("VERY_WIDE_UNWATCHED_NOTES")),
  )
  // Verify emitted Cat event carries old_record.cat_owner == "co1" and old_record.lives == 9
  let mut saw_cat_ev = false
  for ev in cat_evs {
    if ev.record_name == "Cat" {
      saw_cat_ev = true
      assert_eq(
        ev.old_record.unwrap().get("cat_owner"),
        Some(@driver.SqlValue::Text("co1")),
      )
      assert_eq(
        ev.old_record.unwrap().get("lives"),
        Some(@driver.SqlValue::Int(9L)),
      )
    }
  }
  assert_true(saw_cat_ev)

  let mut saw_pollute = false
  try {
    let _ = storage.update(
      @kernel.Cap::mint(),
      drv,
      "Animal",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("cat1")),
      Map([("breed", @driver.SqlValue::Text("Husky"))]),
      evs,
      old_record_policy=@storage.UpdateOldRecordPolicy::PlanDriven,
    )
  } catch {
    @storage.StorageError::UnknownProperty(entity="Cat", property="breed") =>
      saw_pollute = true
    _ => fail("expected UnknownProperty on Cat.breed")
  }
  assert_true(saw_pollute)
}

///|
async test "Pass 3 blind set-level UPDATE (0 pre-SELECT), minimal column projection, and conservative fallback matrix on SQLite & PostgreSQL" {
  let sqlite = @driver.SqliteDriver::open_memory()
  let sqlite_drv : &@driver.DatabaseDriver = sqlite
  run_c02_01_blind_update_and_fallback_suite(sqlite_drv)
  sqlite_drv.close()

  let _ : Unit = @driver.with_isolated_pg_db("v2_c02_01", async fn(pg) {
    run_c02_01_blind_update_and_fallback_suite(pg)
  })
}

///|
async fn run_c02_06_local_filtered_entity_suite(
  raw_driver : &@driver.DatabaseDriver,
) -> Unit {
  let (spy_drv, log) = SqlSpyDriver::wrap(raw_driver)
  let drv : &@driver.DatabaseDriver = spy_drv
  let dialect = drv.dialect()

  // Part A: Entity with ONLY local-only FilteredEntity views (including chained view,
  // 3-valued NULL logic, Decimal exact comparisons, StartsWith, Lte, Gte).
  let order = @core.Entity::new("LocalOrder", properties=[
    @core.Property::string("status", nullable=true),
    @core.Property::decimal("amount", precision=18, scale=6, nullable=true),
    @core.Property::decimal("cap", precision=18, scale=6, nullable=true),
    @core.Property::string("code", nullable=true),
  ])
  let active_high = @core.Entity::filtered(
    "ActiveHighOrder",
    base_entity="LocalOrder",
    match_exp=@core.BoolExp::all([
      @core.BoolExp::atom("status", @core.MatchOp::eq(Json::string("active"))),
      @core.BoolExp::atom("amount", @core.MatchOp::gt(Json::string("9.500000"))),
      @core.BoolExp::not_(
        @core.BoolExp::atom("code", @core.MatchOp::StartsWith("TEST_")),
      ),
      @core.BoolExp::atom(
        "amount",
        @core.MatchOp::lte(Json::string("1000.000000")),
      ),
    ]),
  )
  let vip_order = @core.Entity::filtered(
    "VipHighOrder",
    base_entity="ActiveHighOrder",
    match_exp=@core.BoolExp::atom(
      "amount",
      @core.MatchOp::gte(Json::string("100.000000")),
    ),
  )

  let schema_local = @core.Schema::new(entities=[order, active_high, vip_order])
  let storage_local = @storage.ERStorage::new(schema_local, dialect)
  storage_local.setup(drv)

  let order_mapping = storage_local
    .table_map(@kernel.Cap::mint())
    .get_entity("LocalOrder")
    .unwrap()
  let active_view = storage_local
    .table_map(@kernel.Cap::mint())
    .get_view("ActiveHighOrder")
    .unwrap()
  let vip_view = storage_local
    .table_map(@kernel.Cap::mint())
    .get_view("VipHighOrder")
    .unwrap()
  assert_true(
    @storage.is_local_only_match_exp(
      order_mapping,
      active_view.resolved_match_exp,
    ),
  )
  assert_true(
    @storage.is_local_only_match_exp(order_mapping, vip_view.resolved_match_exp),
  )

  // 1. CREATE: 0 SELECTs! Verify Decimal "10.000000" > "9.500000" enters ActiveHighOrder (not Vip)
  log.clear()
  let c1_evs : Array[@storage.RecordMutationEvent] = []
  let _ = storage_local.create(
    @kernel.Cap::mint(),
    drv,
    "LocalOrder",
    Map([
      ("id", @driver.SqlValue::Text("o1")),
      ("status", @driver.SqlValue::Text("active")),
      ("amount", dec_val("10.000000")),
      ("cap", dec_val("500.000000")),
      ("code", @driver.SqlValue::Text("ORD_1")),
    ]),
    c1_evs,
  )
  assert_eq(log.count_kind("SELECT"), 0)
  let c1_views = c1_evs
    .filter(fn(e) { e.record_name != "LocalOrder" })
    .map(fn(e) { (e.record_name, e.kind) })
  assert_eq(c1_views, [("ActiveHighOrder", @core.MutationEventKind::Create)])

  // 2. CREATE with NULL code: NOT (NULL LIKE 'TEST_%') is UNKNOWN -> must NOT enter! (0 SELECTs!)
  log.clear()
  let c2_evs : Array[@storage.RecordMutationEvent] = []
  let _ = storage_local.create(
    @kernel.Cap::mint(),
    drv,
    "LocalOrder",
    Map([
      ("id", @driver.SqlValue::Text("o_null")),
      ("status", @driver.SqlValue::Text("active")),
      ("amount", dec_val("250.000000")),
      ("cap", dec_val("500.000000")),
      ("code", @driver.SqlValue::Null),
    ]),
    c2_evs,
  )
  assert_eq(log.count_kind("SELECT"), 0)
  assert_eq(c2_evs.filter(fn(e) { e.record_name != "LocalOrder" }).length(), 0)
  // Parity check against real SQL query
  let sql_active = storage_local.find(drv, "ActiveHighOrder")
  assert_eq(sql_active.map(fn(r) { r.id().unwrap() }), ["o1"])

  // 3. UPDATE: o1 amount 10.0 -> 150.0 (stays in ActiveHighOrder, enters VipHighOrder) -> strictly 1 SELECT!
  log.clear()
  let u1_evs : Array[@storage.RecordMutationEvent] = []
  let _ = storage_local.update(
    @kernel.Cap::mint(),
    drv,
    "LocalOrder",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("o1")),
    Map([("amount", dec_val("150.000000"))]),
    u1_evs,
  )
  assert_eq(log.count_kind("SELECT"), 1)
  let u1_views = u1_evs
    .filter(fn(e) { e.record_name != "LocalOrder" })
    .map(fn(e) { (e.record_name, e.kind) })
  assert_eq(u1_views, [
    ("ActiveHighOrder", @core.MutationEventKind::Update),
    ("VipHighOrder", @core.MutationEventKind::Create),
  ])

  // 4. UPDATE: o1 amount 150.0 -> 9.500000 (leaves BOTH ActiveHighOrder & VipHighOrder) -> strictly 1 SELECT!
  log.clear()
  let u2_evs : Array[@storage.RecordMutationEvent] = []
  let _ = storage_local.update(
    @kernel.Cap::mint(),
    drv,
    "LocalOrder",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("o1")),
    Map([("amount", dec_val("9.500000"))]),
    u2_evs,
  )
  assert_eq(log.count_kind("SELECT"), 1)
  let u2_views = u2_evs
    .filter(fn(e) { e.record_name != "LocalOrder" })
    .map(fn(e) { (e.record_name, e.kind) })
  assert_eq(u2_views, [
    ("ActiveHighOrder", @core.MutationEventKind::Delete),
    ("VipHighOrder", @core.MutationEventKind::Delete),
  ])
  assert_eq(storage_local.find(drv, "ActiveHighOrder").length(), 0)
  assert_eq(storage_local.find(drv, "VipHighOrder").length(), 0)

  // 5. UPDATE o_null code NULL -> "VIP_1" -> enters BOTH ActiveHighOrder & VipHighOrder -> strictly 1 SELECT!
  log.clear()
  let u3_evs : Array[@storage.RecordMutationEvent] = []
  let _ = storage_local.update(
    @kernel.Cap::mint(),
    drv,
    "LocalOrder",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("o_null")),
    Map([("code", @driver.SqlValue::Text("VIP_1"))]),
    u3_evs,
  )
  assert_eq(log.count_kind("SELECT"), 1)
  let u3_views = u3_evs
    .filter(fn(e) { e.record_name != "LocalOrder" })
    .map(fn(e) { (e.record_name, e.kind) })
  assert_eq(u3_views, [
    ("ActiveHighOrder", @core.MutationEventKind::Create),
    ("VipHighOrder", @core.MutationEventKind::Create),
  ])

  // 6. DELETE o_null -> strictly 1 SELECT (initial delete lookup), 0 extra view snapshot SELECTs!
  log.clear()
  let d1_evs : Array[@storage.RecordMutationEvent] = []
  let _ = storage_local.delete(
    @kernel.Cap::mint(),
    drv,
    "LocalOrder",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("o_null")),
    d1_evs,
  )
  assert_eq(log.count_kind("SELECT"), 1)
  let d1_views = d1_evs
    .filter(fn(e) { e.record_name != "LocalOrder" })
    .map(fn(e) { (e.record_name, e.kind) })
  assert_eq(d1_views, [
    ("ActiveHighOrder", @core.MutationEventKind::Delete),
    ("VipHighOrder", @core.MutationEventKind::Delete),
  ])

  // Part B: Cross-table FilteredEntity (RelationMatch) MUST return is_local_only = false and stay on SQL snapshot path
  let cust = @core.Entity::new("XCustomer", properties=[
    @core.Property::string("tier"),
  ])
  let xord = @core.Entity::new("XOrder", properties=[
    @core.Property::int("total"),
  ])
  let xrel = @core.Relation::new(
    name=Some("XOrder_customer"),
    source="XOrder",
    target="XCustomer",
    source_property="customer",
    target_property="orders",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let gold_ord = @core.Entity::filtered(
    "GoldXOrder",
    base_entity="XOrder",
    match_exp=@core.BoolExp::atom(
      "customer.tier",
      @core.MatchOp::eq(Json::string("gold")),
    ),
  )
  let schema_cross = @core.Schema::new(entities=[cust, xord, gold_ord], relations=[
    xrel,
  ])
  let storage_cross = @storage.ERStorage::new(schema_cross, dialect)
  storage_cross.setup(drv)
  let xord_mapping = storage_cross
    .table_map(@kernel.Cap::mint())
    .get_entity("XOrder")
    .unwrap()
  let gold_view = storage_cross
    .table_map(@kernel.Cap::mint())
    .get_view("GoldXOrder")
    .unwrap()
  assert_false(
    @storage.is_local_only_match_exp(xord_mapping, gold_view.resolved_match_exp),
  )

  let cevs : Array[@storage.RecordMutationEvent] = []
  let _ = storage_cross.create(
    @kernel.Cap::mint(),
    drv,
    "XCustomer",
    Map([
      ("id", @driver.SqlValue::Text("c1")),
      ("tier", @driver.SqlValue::Text("silver")),
    ]),
    cevs,
  )
  let _ = storage_cross.create(
    @kernel.Cap::mint(),
    drv,
    "XOrder",
    Map([
      ("id", @driver.SqlValue::Text("xo1")),
      ("total", @driver.SqlValue::Int(100L)),
      ("customer", @driver.SqlValue::Text("c1")),
    ]),
    cevs,
  )
  let prom_evs : Array[@storage.RecordMutationEvent] = []
  let _ = storage_cross.update(
    @kernel.Cap::mint(),
    drv,
    "XCustomer",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("c1")),
    Map([("tier", @driver.SqlValue::Text("gold"))]),
    prom_evs,
  )
  let gold_enters = prom_evs.filter(fn(e) {
    e.record_name == "GoldXOrder" && e.kind == @core.MutationEventKind::Create
  })
  assert_eq(gold_enters.length(), 1)
  assert_eq(gold_enters[0].record_id, "xo1")

  // Part C: Differential parity of eval_local_match_exp_bool vs real SQL (SQLite & PG) across
  // Eq(Null), Ne(Null), In([]), NotIn([]), In([..., Null]), NotIn([..., Null]), Like escape (\_, \%),
  // Contains, EndsWith, Between (Decimal & Text), and cross-scale Decimal FieldRef!
  let parity_ent = @core.Entity::new("ParityRec", properties=[
    @core.Property::string("tag", nullable=true),
    @core.Property::decimal("a", precision=10, scale=2, nullable=true),
    @core.Property::decimal("b", precision=18, scale=6, nullable=true),
  ])
  let schema_p = @core.Schema::new(entities=[parity_ent])
  let st_p = @storage.ERStorage::new(schema_p, dialect)
  st_p.setup(drv)
  let p_mapping = st_p
    .table_map(@kernel.Cap::mint())
    .get_entity("ParityRec")
    .unwrap()
  let seed_rows : Array[Map[String, @driver.SqlValue]] = [
    Map([
      ("id", @driver.SqlValue::Text("p1")),
      ("tag", @driver.SqlValue::Text("a_b%c")),
      ("a", dec_val("9.50")),
      ("b", dec_val("9.500000")),
    ]),
    Map([
      ("id", @driver.SqlValue::Text("p2")),
      ("tag", @driver.SqlValue::Text("axbZc")),
      ("a", dec_val("10.00")),
      ("b", dec_val("9.999999")),
    ]),
    Map([
      ("id", @driver.SqlValue::Text("p3")),
      ("tag", @driver.SqlValue::Null),
      ("a", @driver.SqlValue::Null),
      ("b", dec_val("-12.500000")),
    ]),
  ]
  let materialized : Array[@storage.Record] = []
  for row_data in seed_rows {
    materialized.push(
      st_p.create(@kernel.Cap::mint(), drv, "ParityRec", row_data, []),
    )
  }
  let probes : Array[@storage.MatchExp] = [
    @storage.MatchExp::Eq("tag", @driver.SqlValue::Null),
    @storage.MatchExp::Ne("tag", @driver.SqlValue::Null),
    @storage.MatchExp::In("tag", []),
    @storage.MatchExp::NotIn("tag", []),
    @storage.MatchExp::In("tag", [
      @driver.SqlValue::Text("zzz"),
      @driver.SqlValue::Null,
    ]),
    @storage.MatchExp::NotIn("tag", [
      @driver.SqlValue::Text("zzz"),
      @driver.SqlValue::Null,
    ]),
    @storage.MatchExp::Like("tag", "a\\_b\\%c"),
    @storage.MatchExp::NotLike("tag", "a\\_b\\%c"),
    @storage.MatchExp::Contains("tag", "_b%"),
    @storage.MatchExp::EndsWith("tag", "%c"),
    @storage.MatchExp::Between("a", dec_val("9.50"), dec_val("10.00")),
    @storage.MatchExp::FieldRef("a", @storage.FieldRefOp::Eq, "b"),
    @storage.MatchExp::FieldRef("a", @storage.FieldRefOp::Gt, "b"),
    @storage.MatchExp::Not(
      @storage.MatchExp::FieldRef("a", @storage.FieldRefOp::Gt, "b"),
    ),
  ]
  for exp in probes {
    assert_true(@storage.is_local_only_match_exp(p_mapping, exp))
    let sql_ids = st_p
      .find(drv, "ParityRec", match_exp=exp)
      .map(fn(r) { r.id().unwrap() })
    let mem_ids : Array[String] = []
    for rec in materialized {
      if st_p.eval_local_match_exp_bool(p_mapping, exp, rec.fields) {
        mem_ids.push(rec.id().unwrap())
      }
    }
    assert_eq(mem_ids, sql_ids)
  }
}

///|
async test "Local-only FilteredEntity single-pass in-memory evaluation (0 extra snapshot SQL) and cross-table fallback on SQLite & PostgreSQL" {
  let sqlite = @driver.SqliteDriver::open_memory()
  let sqlite_drv : &@driver.DatabaseDriver = sqlite
  run_c02_06_local_filtered_entity_suite(sqlite_drv)
  sqlite_drv.close()

  let _ : Unit = @driver.with_isolated_pg_db("v2_c02_06", async fn(pg) {
    run_c02_06_local_filtered_entity_suite(pg)
  })
}

///|
async fn run_batch_hydration_chunking_suite(
  raw_driver : &@driver.DatabaseDriver,
) -> Unit {
  let (spy_drv, log) = SqlSpyDriver::wrap(raw_driver)
  let drv : &@driver.DatabaseDriver = spy_drv
  let dialect = drv.dialect()

  let node = @core.Entity::new("HydNode", properties=[
    @core.Property::int("seq"),
  ])
  let tag = @core.Entity::new("HydTag", properties=[
    @core.Property::string("label"),
  ])
  let node_tag = @core.Relation::new(
    name=Some("HydNode_tags"),
    source="HydNode",
    target="HydTag",
    source_property="tags",
    target_property="nodes",
    cardinality=@core.Cardinality::ManyToMany,
  )
  let peer_rel = @core.Relation::new(
    name=Some("HydNode_peers"),
    source="HydNode",
    target="HydNode",
    source_property="peers",
    target_property="peers",
    cardinality=@core.Cardinality::ManyToMany,
    is_symmetric=true,
  )
  let schema = @core.Schema::new(entities=[node, tag], relations=[
    node_tag, peer_rel,
  ])
  let storage = @storage.ERStorage::new(schema, dialect)
  storage.setup(drv)

  // Insert 560 nodes (>500 parent IDs) + 2 tags + n:n & self-symmetric links spanning chunk boundary
  let _ : Unit = @driver.with_transaction(@kernel.Cap::mint(), drv, async fn(
    tx,
  ) {
    let evs : Array[@storage.RecordMutationEvent] = []
    let _ = storage.create_in_tx(
      @kernel.Cap::mint(),
      tx,
      "HydTag",
      Map([
        ("id", @driver.SqlValue::Text("tag_a")),
        ("label", @driver.SqlValue::Text("A")),
      ]),
      evs,
    )
    let _ = storage.create_in_tx(
      @kernel.Cap::mint(),
      tx,
      "HydTag",
      Map([
        ("id", @driver.SqlValue::Text("tag_b")),
        ("label", @driver.SqlValue::Text("B")),
      ]),
      evs,
    )
    for i = 0; i < 560; i = i + 1 {
      let nid = "n_" + i.to_string()
      let _ = storage.create_in_tx(
        @kernel.Cap::mint(),
        tx,
        "HydNode",
        Map([
          ("id", @driver.SqlValue::Text(nid)),
          ("seq", @driver.SqlValue::Int(i.to_int64())),
        ]),
        evs,
      )
    }
    let _ = storage.create_relation_in_tx(
      @kernel.Cap::mint(),
      tx,
      "HydNode_tags",
      "n_0",
      "tag_a",
      evs,
    )
    let _ = storage.create_relation_in_tx(
      @kernel.Cap::mint(),
      tx,
      "HydNode_tags",
      "n_399",
      "tag_a",
      evs,
    )
    let _ = storage.create_relation_in_tx(
      @kernel.Cap::mint(),
      tx,
      "HydNode_tags",
      "n_400",
      "tag_b",
      evs,
    )
    let _ = storage.create_relation_in_tx(
      @kernel.Cap::mint(),
      tx,
      "HydNode_tags",
      "n_559",
      "tag_b",
      evs,
    )
    let _ = storage.create_relation_in_tx(
      @kernel.Cap::mint(),
      tx,
      "HydNode_peers",
      "n_0",
      "n_559",
      evs,
    )
    let _ = storage.create_relation_in_tx(
      @kernel.Cap::mint(),
      tx,
      "HydNode_peers",
      "n_399",
      "n_400",
      evs,
    )
  })

  log.clear()
  let hydrated = storage.find(
    drv,
    "HydNode",
    query=@storage.AttributeQuery::Tree(fields=["id", "seq"], relations=[
      @storage.RelationQuery::new("tags", fields=["id", "label"]),
      @storage.RelationQuery::new("peers", fields=["id", "seq"]),
    ]),
    modifier=Some(
      @storage.Modifier::new(order_by=[@storage.OrderBy::asc("seq")]),
    ),
  )
  assert_eq(hydrated.length(), 560)
  // 1 root SELECT + 2 chunks (400 + 160) for n:n tags + 2 chunks (400 + 160) for symmetric peers = 5 SELECTs total!
  assert_eq(log.count_kind("SELECT"), 5)

  assert_eq(
    hydrated[0].get_related_many("tags").unwrap().map(fn(r) { r.id().unwrap() }),
    ["tag_a"],
  )
  assert_eq(
    hydrated[0]
    .get_related_many("peers")
    .unwrap()
    .map(fn(r) { r.id().unwrap() }),
    ["n_559"],
  )
  assert_eq(
    hydrated[399]
    .get_related_many("peers")
    .unwrap()
    .map(fn(r) { r.id().unwrap() }),
    ["n_400"],
  )
  assert_eq(
    hydrated[400]
    .get_related_many("tags")
    .unwrap()
    .map(fn(r) { r.id().unwrap() }),
    ["tag_b"],
  )
  assert_eq(
    hydrated[400]
    .get_related_many("peers")
    .unwrap()
    .map(fn(r) { r.id().unwrap() }),
    ["n_399"],
  )
  assert_eq(
    hydrated[559]
    .get_related_many("peers")
    .unwrap()
    .map(fn(r) { r.id().unwrap() }),
    ["n_0"],
  )
}

///|
async test "Batch relation hydration >500 parent IDs chunking (n:n & self-symmetric, zero N+1) on SQLite & PostgreSQL" {
  let sqlite = @driver.SqliteDriver::open_memory()
  let sqlite_drv : &@driver.DatabaseDriver = sqlite
  run_batch_hydration_chunking_suite(sqlite_drv)
  sqlite_drv.close()

  let _ : Unit = @driver.with_isolated_pg_db("v2_hyd_chunk", async fn(pg) {
    run_batch_hydration_chunking_suite(pg)
  })
}

///|
async fn run_c02_02_to_05_primitives_suite(
  raw_driver : &@driver.DatabaseDriver,
  is_pg : Bool,
) -> Unit {
  let (spy_drv, log) = SqlSpyDriver::wrap(raw_driver)
  let drv : &@driver.DatabaseDriver = spy_drv
  let dialect = drv.dialect()

  let job = @core.Entity::new("Job", properties=[
    @core.Property::string("state"),
    @core.Property::int("version"),
    @core.Property::int("fence"),
    @core.Property::string("result", nullable=true),
  ])
  let running_job = @core.Entity::filtered(
    "RunningJob",
    base_entity="Job",
    match_exp=@core.BoolExp::atom(
      "state",
      @core.MatchOp::eq(Json::string("running")),
    ),
  )
  let plain_cas = @core.Entity::new("PlainCas", properties=[
    @core.Property::string("state"),
    @core.Property::int("version"),
    @core.Property::int("fence"),
    @core.Property::string("output", nullable=true),
  ])
  let proj_item = @core.Entity::new(
    "ProjItem",
    properties=[
      @core.Property::string("tenant"),
      @core.Property::string("code"),
      @core.Property::string("title"),
      @core.Property::int("count"),
    ],
    constraints=[@core.UniqueConstraint::new("uq_proj_key", ["tenant", "code"])],
  )
  let wallet = @core.Entity::new(
    "Wallet",
    properties=[
      @core.Property::int("points", nullable=true),
      @core.Property::float("ratio", nullable=true),
      @core.Property::decimal("balance", precision=18, scale=6, nullable=true),
      @core.Property::decimal("small_cap", precision=5, scale=2, nullable=true),
    ],
    check_constraints=[
      @core.CheckConstraint::new(
        "wallet_balance_non_neg",
        @core.ScalarExpr::Compare(
          op=@core.ScalarCompareOp::Gte,
          lhs=@core.ScalarExpr::Column("balance"),
          rhs=@core.ScalarExpr::IntLit(0L),
        ),
      ),
    ],
  )
  let viewed_wallet = @core.Entity::new("ViewedWallet", properties=[
    @core.Property::decimal("balance", precision=18, scale=6),
  ])
  let rich_wallet = @core.Entity::filtered(
    "RichWallet",
    base_entity="ViewedWallet",
    match_exp=@core.BoolExp::atom(
      "balance",
      @core.MatchOp::gte(Json::string("100.000000")),
    ),
  )
  let kp_src = @core.Entity::new("KpRawSrc", properties=[
    @core.Property::string("slug"),
  ])
  let kp_target = @core.Entity::new(
    "KpAutoTarget",
    properties=[
      @core.Property::string("tenant"),
      @core.Property::string("slug"),
      @core.Property::int("rank"),
    ],
    computation=Some(
      @core.ComputationSpec::KeyedProjection(
        @core.KeyedProjectionSpec::single_source(
          record_name="KpRawSrc",
          key_properties=["tenant", "slug"],
          callback_name="kp_proj",
        ),
      ),
    ),
  )
  let schema = @core.Schema::new(entities=[
    job, running_job, plain_cas, proj_item, wallet, viewed_wallet, rich_wallet, kp_src,
    kp_target,
  ])
  let storage = @storage.ERStorage::new(schema, dialect)
  storage.setup(drv)

  let evs : Array[@storage.RecordMutationEvent] = []
  let _ = storage.create(
    @kernel.Cap::mint(),
    drv,
    "PlainCas",
    Map([
      ("id", @driver.SqlValue::Text("p1")),
      ("state", @driver.SqlValue::Text("pending")),
      ("version", @driver.SqlValue::Int(1L)),
      ("fence", @driver.SqlValue::Int(10L)),
    ]),
    evs,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    drv,
    "Job",
    Map([
      ("id", @driver.SqlValue::Text("j1")),
      ("state", @driver.SqlValue::Text("queued")),
      ("version", @driver.SqlValue::Int(1L)),
      ("fence", @driver.SqlValue::Int(1L)),
    ]),
    evs,
  )

  // --- RowLockMode locking reads ---
  let _ : Unit = @driver.with_transaction(@kernel.Cap::mint(), drv, async fn(
    tx,
  ) {
    log.clear()
    let r_upd = storage.find_in_tx(
      tx,
      "PlainCas",
      lock_mode=Some(@storage.RowLockMode::ForUpdate),
    )
    let r_shr = storage.find_one_in_tx(
      tx,
      "PlainCas",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p1")),
      lock_mode=Some(@storage.RowLockMode::ForShare),
    )
    let r_skip = storage.find_in_tx(
      tx,
      "PlainCas",
      lock_mode=Some(@storage.RowLockMode::ForUpdateSkipLocked),
    )
    assert_eq(r_upd.length(), 1)
    assert_true(r_shr is Some(_))
    assert_eq(r_skip.length(), 1)
    let sels = log.sqls_of_kind("SELECT")
    assert_eq(sels.length(), 3)
    if is_pg {
      assert_true(sels[0].has_suffix(" FOR UPDATE"))
      assert_true(sels[1].has_suffix(" FOR SHARE"))
      assert_true(sels[2].has_suffix(" FOR UPDATE SKIP LOCKED"))
    } else {
      assert_false(sels[0].contains("FOR UPDATE"))
      assert_false(sels[1].contains("FOR SHARE"))
      assert_false(sels[2].contains("SKIP LOCKED"))
    }
  })

  // --- compare_and_set_record_in_tx ---
  log.clear()
  let cas_evs : Array[@storage.RecordMutationEvent] = []
  let cas_ok = storage.compare_and_set_record(
    @kernel.Cap::mint(),
    drv,
    "PlainCas",
    "p1",
    Map([
      ("state", @driver.SqlValue::Text("running")),
      ("version", @driver.SqlValue::Int(2L)),
      ("fence", @driver.SqlValue::Int(11L)),
      ("output", @driver.SqlValue::Text("started")),
    ]),
    cas_evs,
    expected_state=Some(("state", @driver.SqlValue::Text("pending"))),
    expected_version=Some(("version", @driver.SqlValue::Int(1L))),
    expected_fence=Some(("fence", @driver.SqlValue::Int(10L))),
  )
  assert_eq(log.count_kind("SELECT"), 0)
  assert_eq(log.count_kind("UPDATE"), 1)
  match cas_ok {
    @storage.CasUpdateOutcome::Applied(rec) => {
      assert_eq(rec.get("state"), Some(@driver.SqlValue::Text("running")))
      assert_eq(rec.get("version"), Some(@driver.SqlValue::Int(2L)))
      assert_eq(rec.get("fence"), Some(@driver.SqlValue::Int(11L)))
    }
    _ => fail("expected Applied")
  }
  assert_eq(cas_evs.length(), 1)
  assert_eq(cas_evs[0].changed_keys, ["state", "version", "fence", "output"])

  let cas_state_miss = storage.compare_and_set_record(
    @kernel.Cap::mint(),
    drv,
    "PlainCas",
    "p1",
    Map([("state", @driver.SqlValue::Text("done"))]),
    [],
    expected_state=Some(("state", @driver.SqlValue::Text("pending"))),
  )
  assert_eq(
    cas_state_miss,
    @storage.CasUpdateOutcome::StateMismatch(
      actual=@driver.SqlValue::Text("running"),
    ),
  )
  let cas_ver_miss = storage.compare_and_set_record(
    @kernel.Cap::mint(),
    drv,
    "PlainCas",
    "p1",
    Map([("version", @driver.SqlValue::Int(3L))]),
    [],
    expected_state=Some(("state", @driver.SqlValue::Text("running"))),
    expected_version=Some(("version", @driver.SqlValue::Int(99L))),
  )
  assert_eq(
    cas_ver_miss,
    @storage.CasUpdateOutcome::VersionMismatch(actual=@driver.SqlValue::Int(2L)),
  )
  let cas_fence_miss = storage.compare_and_set_record(
    @kernel.Cap::mint(),
    drv,
    "PlainCas",
    "p1",
    Map([("fence", @driver.SqlValue::Int(12L))]),
    [],
    expected_state=Some(("state", @driver.SqlValue::Text("running"))),
    expected_version=Some(("version", @driver.SqlValue::Int(2L))),
    expected_fence=Some(("fence", @driver.SqlValue::Int(10L))),
  )
  assert_eq(
    cas_fence_miss,
    @storage.CasUpdateOutcome::FenceMismatch(actual=@driver.SqlValue::Int(11L)),
  )
  let cas_nf = storage.compare_and_set_record(
    @kernel.Cap::mint(),
    drv,
    "PlainCas",
    "missing_id",
    Map([("state", @driver.SqlValue::Text("done"))]),
    [],
    expected_state=Some(("state", @driver.SqlValue::Text("pending"))),
  )
  assert_eq(cas_nf, @storage.CasUpdateOutcome::NotFound)

  // CAS on entity with local-only FilteredEntity (`RunningJob`) emits base Update + view Create
  let job_evs : Array[@storage.RecordMutationEvent] = []
  let job_cas = storage.compare_and_set_record(
    @kernel.Cap::mint(),
    drv,
    "Job",
    "j1",
    Map([
      ("state", @driver.SqlValue::Text("running")),
      ("version", @driver.SqlValue::Int(2L)),
    ]),
    job_evs,
    expected_state=Some(("state", @driver.SqlValue::Text("queued"))),
  )
  assert_true(job_cas is @storage.CasUpdateOutcome::Applied(_))
  assert_eq(job_evs.map(fn(e) { (e.record_name, e.kind) }), [
    ("Job", @core.MutationEventKind::Update),
    ("RunningJob", @core.MutationEventKind::Create),
  ])

  // --- upsert_by_key_in_tx (Inserted / Unchanged / Updated with strictly stable PK id) ---
  let u_evs1 : Array[@storage.RecordMutationEvent] = []
  let up1 = storage.upsert_by_key(
    @kernel.Cap::mint(),
    drv,
    "ProjItem",
    ["tenant", "code"],
    Map([
      ("tenant", @driver.SqlValue::Text("t1")),
      ("code", @driver.SqlValue::Text("k1")),
      ("title", @driver.SqlValue::Text("First")),
      ("count", @driver.SqlValue::Int(1L)),
    ]),
    u_evs1,
  )
  let stable_id = match up1 {
    @storage.UpsertOutcome::Inserted(r) => r.id().unwrap()
    _ => fail("expected Inserted")
  }
  assert_eq(u_evs1.length(), 1)
  assert_eq(u_evs1[0].kind, @core.MutationEventKind::Create)

  let u_evs2 : Array[@storage.RecordMutationEvent] = []
  let up2 = storage.upsert_by_key(
    @kernel.Cap::mint(),
    drv,
    "ProjItem",
    ["tenant", "code"],
    Map([
      ("tenant", @driver.SqlValue::Text("t1")),
      ("code", @driver.SqlValue::Text("k1")),
      ("title", @driver.SqlValue::Text("First")),
      ("count", @driver.SqlValue::Int(1L)),
    ]),
    u_evs2,
  )
  match up2 {
    @storage.UpsertOutcome::Unchanged(r) => assert_eq(r.id(), Some(stable_id))
    _ => fail("expected Unchanged")
  }
  assert_eq(u_evs2.length(), 0)

  let u_evs3 : Array[@storage.RecordMutationEvent] = []
  let up3 = storage.upsert_by_key(
    @kernel.Cap::mint(),
    drv,
    "ProjItem",
    ["tenant", "code"],
    Map([
      ("id", @driver.SqlValue::Text("should_not_replace_pk")),
      ("tenant", @driver.SqlValue::Text("t1")),
      ("code", @driver.SqlValue::Text("k1")),
      ("title", @driver.SqlValue::Text("Second")),
      ("count", @driver.SqlValue::Int(2L)),
    ]),
    u_evs3,
  )
  match up3 {
    @storage.UpsertOutcome::Updated(r) => {
      assert_eq(r.id(), Some(stable_id))
      assert_eq(r.get("title"), Some(@driver.SqlValue::Text("Second")))
      assert_eq(r.get("count"), Some(@driver.SqlValue::Int(2L)))
    }
    _ => fail("expected Updated")
  }
  assert_eq(u_evs3.length(), 1)
  assert_eq(u_evs3[0].kind, @core.MutationEventKind::Update)
  assert_eq(u_evs3[0].record_id, stable_id)

  // --- atomic_delta_in_tx (Int, Float, Decimal(18, 6), NULL COALESCE, CheckConstraint, overflow) ---
  let _ = storage.create(
    @kernel.Cap::mint(),
    drv,
    "Wallet",
    Map([
      ("id", @driver.SqlValue::Text("w1")),
      ("points", @driver.SqlValue::Null),
      ("ratio", @driver.SqlValue::Float(1.5)),
      ("balance", dec_val("100.000001")),
      ("small_cap", dec_val("950.00")),
    ]),
    evs,
  )
  log.clear()
  let d_evs : Array[@storage.RecordMutationEvent] = []
  let d_res = storage.atomic_delta(
    @kernel.Cap::mint(),
    drv,
    "Wallet",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("w1")),
    Map([
      ("points", @driver.SqlValue::Int(7L)),
      ("ratio", @driver.SqlValue::Float(0.25)),
      ("balance", dec_val("-0.000002")),
    ]),
    d_evs,
  )
  assert_eq(log.count_kind("SELECT"), 0)
  assert_eq(log.count_kind("UPDATE"), 1)
  assert_eq(d_res.length(), 1)
  assert_eq(d_res[0].get("points"), Some(@driver.SqlValue::Int(7L)))
  assert_eq(d_res[0].get("ratio"), Some(@driver.SqlValue::Float(1.75)))
  assert_eq(d_res[0].get("balance"), Some(dec_val("99.999999")))
  assert_eq(d_evs.length(), 1)
  assert_eq(d_evs[0].changed_keys, ["points", "ratio", "balance"])

  let mut saw_wallet_chk = false
  try {
    let _ = storage.atomic_delta(
      @kernel.Cap::mint(),
      drv,
      "Wallet",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("w1")),
      Map([("balance", dec_val("-200.000000"))]),
      [],
    )
  } catch {
    @storage.StorageError::CheckConstraintViolation(
      entity="Wallet",
      constraint="wallet_balance_non_neg",
      ..
    ) => saw_wallet_chk = true
    _ => fail("expected CheckConstraintViolation on Wallet")
  }
  assert_true(saw_wallet_chk)

  let mut saw_overflow = false
  try {
    let _ = storage.atomic_delta(
      @kernel.Cap::mint(),
      drv,
      "Wallet",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("w1")),
      Map([("small_cap", dec_val("100.00"))]),
      [],
    )
  } catch {
    @storage.StorageError::InvalidRecord(_)
    | @storage.StorageError::Driver(_) => saw_overflow = true
    _ => fail("expected overflow error on small_cap")
  }
  assert_true(saw_overflow)
  let w_after = storage
    .find_one(
      drv,
      "Wallet",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("w1")),
    )
    .unwrap()
  assert_eq(w_after.get("balance"), Some(dec_val("99.999999")))
  assert_eq(w_after.get("small_cap"), Some(dec_val("950.00")))

  // Upsert backed ONLY by KeyedProjectionSpec.key_properties automatic physical unique index (no explicit UniqueConstraint)
  let kp_up1 = storage.upsert_by_key(
    @kernel.Cap::mint(),
    drv,
    "KpAutoTarget",
    ["tenant", "slug"],
    Map([
      ("tenant", @driver.SqlValue::Text("org1")),
      ("slug", @driver.SqlValue::Text("doc-1")),
      ("rank", @driver.SqlValue::Int(1L)),
    ]),
    [],
  )
  let kp_id = match kp_up1 {
    @storage.UpsertOutcome::Inserted(r) => r.id().unwrap()
    _ => fail("expected Inserted on KpAutoTarget")
  }
  let kp_up2 = storage.upsert_by_key(
    @kernel.Cap::mint(),
    drv,
    "KpAutoTarget",
    ["tenant", "slug"],
    Map([
      ("tenant", @driver.SqlValue::Text("org1")),
      ("slug", @driver.SqlValue::Text("doc-1")),
      ("rank", @driver.SqlValue::Int(2L)),
    ]),
    [],
  )
  match kp_up2 {
    @storage.UpsertOutcome::Updated(r) => {
      assert_eq(r.id(), Some(kp_id))
      assert_eq(r.get("rank"), Some(@driver.SqlValue::Int(2L)))
    }
    _ => fail("expected Updated on KpAutoTarget with preserved PK id")
  }

  // atomic_delta on entity with local-only FilteredEntity (`RichWallet`):
  // uses single pre-read SELECT (FOR UPDATE on PG), 0 extra view snapshot SELECTs, emits view enter & leave!
  let _ = storage.create(
    @kernel.Cap::mint(),
    drv,
    "ViewedWallet",
    Map([
      ("id", @driver.SqlValue::Text("vw1")),
      ("balance", dec_val("90.000000")),
    ]),
    [],
  )
  log.clear()
  let vw_evs1 : Array[@storage.RecordMutationEvent] = []
  let _ = storage.atomic_delta(
    @kernel.Cap::mint(),
    drv,
    "ViewedWallet",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("vw1")),
    Map([("balance", dec_val("15.500000"))]),
    vw_evs1,
  )
  assert_eq(log.count_kind("SELECT"), 1)
  if is_pg {
    assert_true(log.sqls_of_kind("SELECT")[0].has_suffix(" FOR UPDATE"))
  }
  assert_eq(vw_evs1.map(fn(e) { (e.record_name, e.kind) }), [
    ("ViewedWallet", @core.MutationEventKind::Update),
    ("RichWallet", @core.MutationEventKind::Create),
  ])
  assert_eq(
    vw_evs1[0].old_record.unwrap().get("balance"),
    Some(dec_val("90.000000")),
  )

  log.clear()
  let vw_evs2 : Array[@storage.RecordMutationEvent] = []
  let _ = storage.atomic_delta(
    @kernel.Cap::mint(),
    drv,
    "ViewedWallet",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("vw1")),
    Map([("balance", dec_val("-20.000000"))]),
    vw_evs2,
  )
  assert_eq(log.count_kind("SELECT"), 1)
  assert_eq(vw_evs2.map(fn(e) { (e.record_name, e.kind) }), [
    ("ViewedWallet", @core.MutationEventKind::Update),
    ("RichWallet", @core.MutationEventKind::Delete),
  ])
}

///|
async test "Concurrency-safe ERStorage primitives + PG dual-connection concurrency on SQLite & PostgreSQL" {
  let sqlite = @driver.SqliteDriver::open_memory()
  let sqlite_drv : &@driver.DatabaseDriver = sqlite
  run_c02_02_to_05_primitives_suite(sqlite_drv, false)
  sqlite_drv.close()

  let _ : Unit = @driver.with_isolated_pg_db("v2_c02_prim", max_connections=8, async fn(
    pg,
  ) {
    let pg_drv : &@driver.DatabaseDriver = pg
    run_c02_02_to_05_primitives_suite(pg_drv, true)

    let cas_ent = @core.Entity::new("PgRaceCas", properties=[
      @core.Property::string("state"),
      @core.Property::int("version"),
    ])
    let up_ent = @core.Entity::new(
      "PgRaceUpsert",
      properties=[@core.Property::string("k"), @core.Property::int("v")],
      constraints=[@core.UniqueConstraint::new("uq_k", ["k"])],
    )
    let delta_ent = @core.Entity::new("PgRaceWallet", properties=[
      @core.Property::decimal("balance", precision=18, scale=6),
    ])
    let lock_ent = @core.Entity::new("PgLockItem", properties=[
      @core.Property::string("name"),
    ])
    let schema = @core.Schema::new(entities=[
      cas_ent, up_ent, delta_ent, lock_ent,
    ])
    let st = @storage.ERStorage::new(schema, @driver.Dialect::Postgres)
    st.setup(pg_drv)
    let evs : Array[@storage.RecordMutationEvent] = []
    let _ = st.create(
      @kernel.Cap::mint(),
      pg_drv,
      "PgRaceCas",
      Map([
        ("id", @driver.SqlValue::Text("r1")),
        ("state", @driver.SqlValue::Text("pending")),
        ("version", @driver.SqlValue::Int(1L)),
      ]),
      evs,
    )
    let _ = st.create(
      @kernel.Cap::mint(),
      pg_drv,
      "PgRaceWallet",
      Map([
        ("id", @driver.SqlValue::Text("w1")),
        ("balance", dec_val("0.000000")),
      ]),
      evs,
    )
    let _ = st.create(
      @kernel.Cap::mint(),
      pg_drv,
      "PgLockItem",
      Map([
        ("id", @driver.SqlValue::Text("lk1")),
        ("name", @driver.SqlValue::Text("first")),
      ]),
      evs,
    )
    let _ = st.create(
      @kernel.Cap::mint(),
      pg_drv,
      "PgLockItem",
      Map([
        ("id", @driver.SqlValue::Text("lk2")),
        ("name", @driver.SqlValue::Text("second")),
      ]),
      evs,
    )

    // 1. FOR UPDATE SKIP LOCKED & FOR SHARE across two simultaneous PG transactions
    let tx1 = pg_drv.begin_transaction(@driver.IsolationLevel::ReadCommitted)
    let locked1 = st.find_in_tx(
      tx1,
      "PgLockItem",
      match_exp=@storage.MatchExp::Eq("id", @driver.SqlValue::Text("lk1")),
      lock_mode=Some(@storage.RowLockMode::ForUpdate),
    )
    assert_eq(locked1.length(), 1)
    let tx2 = pg_drv.begin_transaction(@driver.IsolationLevel::ReadCommitted)
    let skipped = st.find_in_tx(
      tx2,
      "PgLockItem",
      lock_mode=Some(@storage.RowLockMode::ForUpdateSkipLocked),
    )
    assert_eq(skipped.map(fn(r) { r.id().unwrap() }), ["lk2"])
    pg_drv.commit(tx2)
    pg_drv.commit(tx1)

    let sh1 = pg_drv.begin_transaction(@driver.IsolationLevel::ReadCommitted)
    let _ = st.find_one_in_tx(
      sh1,
      "PgLockItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("lk1")),
      lock_mode=Some(@storage.RowLockMode::ForShare),
    )
    let sh2 = pg_drv.begin_transaction(@driver.IsolationLevel::ReadCommitted)
    let shared_rec = st.find_one_in_tx(
      sh2,
      "PgLockItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("lk1")),
      lock_mode=Some(@storage.RowLockMode::ForShare),
    )
    assert_eq(shared_rec.unwrap().id(), Some("lk1"))
    pg_drv.commit(sh2)
    pg_drv.commit(sh1)

    // 2. Concurrent CAS race: 4 connections race pending -> running -> strictly 1 Applied, 3 StateMismatch!
    let mut cas_applied = 0
    let mut cas_state_miss = 0
    @async.with_task_group(async fn(group) {
      let tasks = []
      for _i = 0; _i < 4; _i = _i + 1 {
        tasks.push(
          group.spawn(async fn() {
            st.compare_and_set_record(
              @kernel.Cap::mint(),
              pg_drv,
              "PgRaceCas",
              "r1",
              Map([
                ("state", @driver.SqlValue::Text("running")),
                ("version", @driver.SqlValue::Int(2L)),
              ]),
              [],
              expected_state=Some(("state", @driver.SqlValue::Text("pending"))),
              expected_version=Some(("version", @driver.SqlValue::Int(1L))),
            )
          }),
        )
      }
      for t in tasks {
        match t.wait() {
          @storage.CasUpdateOutcome::Applied(_) => cas_applied = cas_applied + 1
          @storage.CasUpdateOutcome::StateMismatch(
            actual=@driver.SqlValue::Text("running"),
          ) => cas_state_miss = cas_state_miss + 1
          _ => fail("unexpected concurrent CAS outcome")
        }
      }
    })
    assert_eq(cas_applied, 1)
    assert_eq(cas_state_miss, 3)

    // 3. Concurrent Upsert race: 6 connections upsert same natural key -> 1 row, identical stable PK id!
    let mut up_inserted = 0
    let returned_ids : Array[String] = []
    @async.with_task_group(async fn(group) {
      let tasks = []
      for i = 0; i < 6; i = i + 1 {
        let idx = i
        tasks.push(
          group.spawn(async fn() {
            st.upsert_by_key(
              @kernel.Cap::mint(),
              pg_drv,
              "PgRaceUpsert",
              ["k"],
              Map([
                ("k", @driver.SqlValue::Text("hot_key")),
                ("v", @driver.SqlValue::Int(idx.to_int64())),
              ]),
              [],
            )
          }),
        )
      }
      for t in tasks {
        match t.wait() {
          @storage.UpsertOutcome::Inserted(r) => {
            up_inserted = up_inserted + 1
            returned_ids.push(r.id().unwrap())
          }
          @storage.UpsertOutcome::Updated(r)
          | @storage.UpsertOutcome::Unchanged(r) =>
            returned_ids.push(r.id().unwrap())
        }
      }
    })
    assert_eq(up_inserted, 1)
    let all_up = st.find(pg_drv, "PgRaceUpsert")
    assert_eq(all_up.length(), 1)
    let canonical_id = all_up[0].id().unwrap()
    for rid in returned_ids {
      assert_eq(rid, canonical_id)
    }

    // 4. Concurrent atomic_delta_in_tx on Decimal(18, 6): 8 tasks * 12.345678 = 98.765424 exact!
    @async.with_task_group(async fn(group) {
      let tasks = []
      for _i = 0; _i < 8; _i = _i + 1 {
        tasks.push(
          group.spawn(async fn() {
            let _ = st.atomic_delta(
              @kernel.Cap::mint(),
              pg_drv,
              "PgRaceWallet",
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text("w1")),
              Map([("balance", dec_val("12.345678"))]),
              [],
            )
          }),
        )
      }
      for t in tasks {
        t.wait()
      }
    })
    let w_final = st
      .find_one(
        pg_drv,
        "PgRaceWallet",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("w1")),
      )
      .unwrap()
    assert_eq(w_final.get("balance"), Some(dec_val("98.765424")))
  })
}

///|
priv enum C02OracleFault {
  NoFault
  DegeneratePreSelectOnBlindUpdate
  ExtraViewSnapshotSelect
  UpsertChangesPrimaryKey
  UnscaledSqliteDecimalDelta
}

///|
async fn run_c02_oracle_with_fault(fault : C02OracleFault) -> Unit {
  let sqlite = @driver.SqliteDriver::open_memory()
  let sqlite_drv : &@driver.DatabaseDriver = sqlite
  let (spy_drv, log) = SqlSpyDriver::wrap(sqlite_drv)
  let drv : &@driver.DatabaseDriver = spy_drv

  let item = @core.Entity::new(
    "QualItem",
    properties=[
      @core.Property::string("code"),
      @core.Property::string("status"),
      @core.Property::decimal("amount", precision=18, scale=6),
    ],
    constraints=[@core.UniqueConstraint::new("uq_code", ["code"])],
  )
  let plain = @core.Entity::new("QualPlain", properties=[
    @core.Property::string("note"),
    @core.Property::decimal("bal", precision=18, scale=6),
  ])
  let active_item = @core.Entity::filtered(
    "QualActiveItem",
    base_entity="QualItem",
    match_exp=@core.BoolExp::atom(
      "status",
      @core.MatchOp::eq(Json::string("active")),
    ),
  )
  let schema = @core.Schema::new(entities=[item, plain, active_item])
  let storage = @storage.ERStorage::new(schema, @driver.Dialect::Sqlite)
  storage.setup(drv)

  let _ = storage.create(
    @kernel.Cap::mint(),
    drv,
    "QualPlain",
    Map([
      ("id", @driver.SqlValue::Text("p1")),
      ("note", @driver.SqlValue::Text("a")),
      ("bal", dec_val("10.000000")),
    ]),
    [],
  )

  // Oracle 1: Blind UPDATE must execute strictly 0 pre-SELECTs
  log.clear()
  let policy = match fault {
    C02OracleFault::DegeneratePreSelectOnBlindUpdate =>
      @storage.UpdateOldRecordPolicy::FullSnapshot
    _ => @storage.UpdateOldRecordPolicy::PlanDriven
  }
  let _ = storage.update(
    @kernel.Cap::mint(),
    drv,
    "QualPlain",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p1")),
    Map([("note", @driver.SqlValue::Text("b"))]),
    [],
    old_record_policy=policy,
  )
  if log.count_kind("SELECT") != 0 {
    fail(
      "Oracle 1 failed: expected 0 pre-SELECTs on blind update, got " +
      log.count_kind("SELECT").to_string(),
    )
  }

  // Oracle 2: Local-only FilteredEntity create must execute strictly 0 extra view snapshot SELECTs
  log.clear()
  let _ = storage.create(
    @kernel.Cap::mint(),
    drv,
    "QualItem",
    Map([
      ("id", @driver.SqlValue::Text("q1")),
      ("code", @driver.SqlValue::Text("k1")),
      ("status", @driver.SqlValue::Text("active")),
      ("amount", dec_val("5.000000")),
    ]),
    [],
  )
  match fault {
    C02OracleFault::ExtraViewSnapshotSelect => {
      let _ = drv.query("SELECT \"id\" FROM \"QualItem\"", [])
    }
    _ => ()
  }
  if log.count_kind("SELECT") != 0 {
    fail(
      "Oracle 2 failed: expected 0 extra view snapshot SELECTs on local FilteredEntity create",
    )
  }

  // Oracle 3: Upsert must preserve primary key id on update
  let up_res = storage.upsert_by_key(
    @kernel.Cap::mint(),
    drv,
    "QualItem",
    ["code"],
    Map([
      ("code", @driver.SqlValue::Text("k1")),
      ("status", @driver.SqlValue::Text("active")),
      ("amount", dec_val("6.000000")),
    ]),
    [],
  )
  let observed_id = match (up_res, fault) {
    (@storage.UpsertOutcome::Updated(_), C02OracleFault::UpsertChangesPrimaryKey
    ) => "mutated_pk"
    (@storage.UpsertOutcome::Updated(r), _) => r.id().unwrap()
    _ => fail("Oracle 3 failed: expected Updated outcome")
  }
  if observed_id != "q1" {
    fail("Oracle 3 failed: upsert mutated primary key id to " + observed_id)
  }

  // Oracle 4: SQLite atomic Decimal delta must scale by 10^6 (10.000000 + 2.500000 = 12.500000)
  let delta_res = match fault {
    C02OracleFault::UnscaledSqliteDecimalDelta => {
      let _ = drv.execute(
        "UPDATE \"QualPlain\" SET \"bal\" = \"bal\" + 2 WHERE \"id\" = 'p1'",
        [],
      )
      [
        storage
        .find_one(
          drv,
          "QualPlain",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p1")),
        )
        .unwrap(),
      ]
    }
    _ =>
      storage.atomic_delta(
        @kernel.Cap::mint(),
        drv,
        "QualPlain",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p1")),
        Map([("bal", dec_val("2.500000"))]),
        [],
      )
  }
  if delta_res[0].get("bal") != Some(dec_val("12.500000")) {
    sqlite_drv.close()
    fail("Oracle 4 failed: Decimal delta mismatch")
  }
  sqlite_drv.close()
}

///|
async test "Bad-truth sensitivity self-check for SQL interception & concurrency-safe ERStorage primitive oracles" {
  run_c02_oracle_with_fault(C02OracleFault::NoFault)

  let faults : Array[C02OracleFault] = [
    C02OracleFault::DegeneratePreSelectOnBlindUpdate,
    C02OracleFault::ExtraViewSnapshotSelect,
    C02OracleFault::UpsertChangesPrimaryKey,
    C02OracleFault::UnscaledSqliteDecimalDelta,
  ]
  for f in faults {
    let mut caught = false
    run_c02_oracle_with_fault(f) catch {
      _ => caught = true
    }
    assert_true(caught)
  }
}
