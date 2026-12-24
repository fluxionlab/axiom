///|
priv struct M22SqlSpyEntry {
  kind : String
  sql : String
  rows_returned : Int32
}

///|
priv struct M22SqlSpyLog {
  entries : Array[M22SqlSpyEntry]
}

///|
fn M22SqlSpyLog::new() -> M22SqlSpyLog {
  { entries: [], }
}

///|
fn M22SqlSpyLog::clear(self : M22SqlSpyLog) -> Unit {
  self.entries.clear()
}

///|
fn m22_classify_sql(sql : String) -> String {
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
fn M22SqlSpyLog::record(
  self : M22SqlSpyLog,
  sql : String,
  rows_returned : Int32,
) -> Unit {
  self.entries.push({ kind: m22_classify_sql(sql), sql, rows_returned, })
}

///|
fn M22SqlSpyLog::count_kind(self : M22SqlSpyLog, kind : String) -> Int32 {
  let mut c = 0
  for e in self.entries {
    if e.kind == kind {
      c = c + 1
    }
  }
  c
}

///|
fn M22SqlSpyLog::max_select_rows(self : M22SqlSpyLog) -> Int32 {
  let mut mx = 0
  for e in self.entries {
    if e.kind == "SELECT" && e.rows_returned > mx {
      mx = e.rows_returned
    }
  }
  mx
}

///|
priv struct M22SqlSpyTx {
  inner : &@driver.TransactionConn
  log : M22SqlSpyLog
}

///|
impl @driver.TransactionConn for M22SqlSpyTx with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for M22SqlSpyTx with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for M22SqlSpyTx with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @driver.TransactionConn for M22SqlSpyTx with fn query(self, sql, params) {
  let rows = self.inner.query(sql, params)
  self.log.record(sql, rows.length())
  rows
}

///|
impl @driver.TransactionConn for M22SqlSpyTx with fn execute(self, sql, params) {
  let res = self.inner.execute(sql, params)
  self.log.record(sql, 0)
  res
}

///|
impl @driver.TransactionConn for M22SqlSpyTx with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for M22SqlSpyTx with fn rollback_to_savepoint(
  self,
  name,
) {
  self.inner.rollback_to_savepoint(name)
}

///|
impl @driver.TransactionConn for M22SqlSpyTx with fn release_savepoint(
  self,
  name,
) {
  self.inner.release_savepoint(name)
}

///|
priv struct M22SqlSpyDriver {
  inner : &@driver.DatabaseDriver
  log : M22SqlSpyLog
}

///|
fn M22SqlSpyDriver::wrap(
  inner : &@driver.DatabaseDriver,
) -> (&@driver.DatabaseDriver, M22SqlSpyLog) {
  let log = M22SqlSpyLog::new()
  let d : M22SqlSpyDriver = { inner, log, }
  (d, log)
}

///|
impl @driver.DatabaseDriver for M22SqlSpyDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for M22SqlSpyDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for M22SqlSpyDriver with fn query(self, sql, params) {
  let rows = self.inner.query(sql, params)
  self.log.record(sql, rows.length())
  rows
}

///|
impl @driver.DatabaseDriver for M22SqlSpyDriver with fn execute(
  self,
  sql,
  params,
) {
  let res = self.inner.execute(sql, params)
  self.log.record(sql, 0)
  res
}

///|
impl @driver.DatabaseDriver for M22SqlSpyDriver with fn begin_transaction(
  self,
  isolation,
) {
  let inner_tx = self.inner.begin_transaction(isolation)
  ({ inner: inner_tx, log: self.log, } : M22SqlSpyTx)
}

///|
impl @driver.DatabaseDriver for M22SqlSpyDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for M22SqlSpyDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for M22SqlSpyDriver with fn try_acquire_advisory_lock(
  self,
  lock_key,
) {
  self.inner.try_acquire_advisory_lock(lock_key)
}

///|
impl @driver.DatabaseDriver for M22SqlSpyDriver with fn close(self) {
  self.inner.close()
}

///|
fn m22_dec(s : String) -> @driver.SqlValue raise {
  @driver.SqlValue::Decimal(@core.DecimalValue::from_string(s))
}

///|
fn m22_sorted_names(recs : Array[@storage.Record]) -> Array[String] {
  let out : Array[String] = []
  for r in recs {
    match r.get("name") {
      Some(@driver.SqlValue::Text(s)) => out.push(s)
      _ => ()
    }
  }
  out.sort_by(fn(a, b) { a.lexical_compare(b) })
  out
}

///|
fn m22_build_hierarchy_schema() -> @core.Schema raise {
  let org = @core.Entity::new("OrgNode", properties=[
    @core.Property::string("name"),
    @core.Property::string("parent_id", nullable=true),
    @core.Property::string("kind"),
  ])
  let folder = @core.Entity::new("Folder", properties=[
    @core.Property::string("name"),
  ])
  let folder_parent = @core.Relation::new(
    name=Some("Folder_parent_children"),
    source="Folder",
    source_property="parent",
    target="Folder",
    target_property="children",
    cardinality=@core.Cardinality::ManyToOne,
  )
  @core.Schema::new(entities=[org, folder], relations=[folder_parent])
}

///|
async fn m22_run_hierarchy_suite(
  driver : &@driver.DatabaseDriver,
) -> (
  Array[String],
  Array[String],
  Array[String],
  Array[String],
  Array[String],
  Array[String],
  Array[String],
  Array[String],
  Array[String],
) {
  let (spy, log) = M22SqlSpyDriver::wrap(driver)
  let schema = m22_build_hierarchy_schema()
  let storage = @storage.ERStorage::new(schema, spy.dialect())
  storage.setup(spy)
  let evs : Array[@storage.RecordMutationEvent] = []

  // 1. Deep chain depth 14: n0 -> n1 -> ... -> n14, plus side branches off n2 and n5
  let node_ids : Array[String] = []
  for i = 0; i <= 14; i = i + 1 {
    let parent_val : @driver.SqlValue = if i == 0 {
      @driver.SqlValue::Null
    } else {
      @driver.SqlValue::Text(node_ids[i - 1])
    }
    let rec = storage.create(
      @kernel.Cap::mint(),
      spy,
      "OrgNode",
      Map([
        ("name", @driver.SqlValue::Text("n" + i.to_string())),
        ("parent_id", parent_val),
        (
          "kind",
          @driver.SqlValue::Text(if i % 2 == 0 { "even" } else { "odd" }),
        ),
      ]),
      evs,
    )
    node_ids.push(rec.id().unwrap())
  }
  let b1 = storage.create(
    @kernel.Cap::mint(),
    spy,
    "OrgNode",
    Map([
      ("name", @driver.SqlValue::Text("branch_2a")),
      ("parent_id", @driver.SqlValue::Text(node_ids[2])),
      ("kind", @driver.SqlValue::Text("branch")),
    ]),
    evs,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    spy,
    "OrgNode",
    Map([
      ("name", @driver.SqlValue::Text("branch_2a_leaf")),
      ("parent_id", @driver.SqlValue::Text(b1.id().unwrap())),
      ("kind", @driver.SqlValue::Text("branch")),
    ]),
    evs,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    spy,
    "OrgNode",
    Map([
      ("name", @driver.SqlValue::Text("branch_5a")),
      ("parent_id", @driver.SqlValue::Text(node_ids[5])),
      ("kind", @driver.SqlValue::Text("branch")),
    ]),
    evs,
  )

  // 2. Self-loop node and mutual 3-cycle + hanging child
  let self_loop = storage.create(
    @kernel.Cap::mint(),
    spy,
    "OrgNode",
    Map([
      ("name", @driver.SqlValue::Text("self_loop")),
      ("parent_id", @driver.SqlValue::Null),
      ("kind", @driver.SqlValue::Text("cycle")),
    ]),
    evs,
  )
  let self_id = self_loop.id().unwrap()
  let _ = storage.update(
    @kernel.Cap::mint(),
    spy,
    "OrgNode",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(self_id)),
    Map([("parent_id", @driver.SqlValue::Text(self_id))]),
    evs,
  )

  let c1 = storage.create(
    @kernel.Cap::mint(),
    spy,
    "OrgNode",
    Map([
      ("name", @driver.SqlValue::Text("cyc1")),
      ("parent_id", @driver.SqlValue::Null),
      ("kind", @driver.SqlValue::Text("cycle")),
    ]),
    evs,
  )
  let c2 = storage.create(
    @kernel.Cap::mint(),
    spy,
    "OrgNode",
    Map([
      ("name", @driver.SqlValue::Text("cyc2")),
      ("parent_id", @driver.SqlValue::Text(c1.id().unwrap())),
      ("kind", @driver.SqlValue::Text("cycle")),
    ]),
    evs,
  )
  let c3 = storage.create(
    @kernel.Cap::mint(),
    spy,
    "OrgNode",
    Map([
      ("name", @driver.SqlValue::Text("cyc3")),
      ("parent_id", @driver.SqlValue::Text(c2.id().unwrap())),
      ("kind", @driver.SqlValue::Text("cycle")),
    ]),
    evs,
  )
  let _ = storage.update(
    @kernel.Cap::mint(),
    spy,
    "OrgNode",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1.id().unwrap())),
    Map([("parent_id", @driver.SqlValue::Text(c3.id().unwrap()))]),
    evs,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    spy,
    "OrgNode",
    Map([
      ("name", @driver.SqlValue::Text("cyc_child")),
      ("parent_id", @driver.SqlValue::Text(c2.id().unwrap())),
      ("kind", @driver.SqlValue::Text("cycle")),
    ]),
    evs,
  )

  // 3. Collision-free escaping test: IDs containing '|' and '%'
  let esc_root_id = "org|root%25"
  let esc_mid_id = "org|mid%7C"
  let esc_leaf_id = "org|leaf%25%7C"
  let _ = storage.create(
    @kernel.Cap::mint(),
    spy,
    "OrgNode",
    Map([
      ("id", @driver.SqlValue::Text(esc_root_id)),
      ("name", @driver.SqlValue::Text("esc_root")),
      ("parent_id", @driver.SqlValue::Null),
      ("kind", @driver.SqlValue::Text("esc")),
    ]),
    evs,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    spy,
    "OrgNode",
    Map([
      ("id", @driver.SqlValue::Text(esc_mid_id)),
      ("name", @driver.SqlValue::Text("esc_mid")),
      ("parent_id", @driver.SqlValue::Text(esc_root_id)),
      ("kind", @driver.SqlValue::Text("esc")),
    ]),
    evs,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    spy,
    "OrgNode",
    Map([
      ("id", @driver.SqlValue::Text(esc_leaf_id)),
      ("name", @driver.SqlValue::Text("esc_leaf")),
      ("parent_id", @driver.SqlValue::Text(esc_mid_id)),
      ("kind", @driver.SqlValue::Text("esc")),
    ]),
    evs,
  )

  // Execute hierarchy queries and verify SQL uses WITH RECURSIVE
  log.clear()
  let desc_all = storage.find(
    spy,
    "OrgNode",
    match_exp=@storage.MatchExp::hierarchy(
      parent_key="parent_id",
      root_id=@driver.SqlValue::Text(node_ids[0]),
      direction=@core.HierarchyDirection::Descendants,
      include_self=true,
      max_depth=64,
    ),
  )
  assert_eq(log.count_kind("SELECT"), 1)
  assert_true(log.entries[0].sql.contains("WITH RECURSIVE"))
  let desc_all_names = m22_sorted_names(desc_all)
  assert_eq(desc_all_names.length(), 18) // 15 chain + 3 branch

  let desc_depth3 = storage.find(
    spy,
    "OrgNode",
    match_exp=@storage.MatchExp::hierarchy(
      parent_key="parent_id",
      root_id=@driver.SqlValue::Text(node_ids[0]),
      direction=@core.HierarchyDirection::Descendants,
      include_self=false,
      max_depth=3,
    ),
  )
  let desc_depth3_names = m22_sorted_names(desc_depth3)
  assert_eq(desc_depth3_names, ["branch_2a", "n1", "n2", "n3"])

  let anc_all = storage.find(
    spy,
    "OrgNode",
    match_exp=@storage.MatchExp::hierarchy(
      parent_key="parent_id",
      root_id=@driver.SqlValue::Text(node_ids[14]),
      direction=@core.HierarchyDirection::Ancestors,
      include_self=true,
      max_depth=64,
    ),
  )
  let anc_all_names = m22_sorted_names(anc_all)
  assert_eq(anc_all_names.length(), 15)

  let anc_depth4 = storage.find(
    spy,
    "OrgNode",
    match_exp=@storage.MatchExp::hierarchy(
      parent_key="parent_id",
      root_id=@driver.SqlValue::Text(node_ids[14]),
      direction=@core.HierarchyDirection::Ancestors,
      include_self=false,
      max_depth=4,
    ),
  )
  let anc_depth4_names = m22_sorted_names(anc_depth4)
  assert_eq(anc_depth4_names, ["n10", "n11", "n12", "n13"])

  // Self-loop & 3-cycle protection (zero infinite loop, zero duplicates)
  let self_inc = m22_sorted_names(
    storage.find(
      spy,
      "OrgNode",
      match_exp=@storage.MatchExp::hierarchy(
        parent_key="parent_id",
        root_id=@driver.SqlValue::Text(self_id),
        direction=@core.HierarchyDirection::Descendants,
        include_self=true,
        max_depth=32,
      ),
    ),
  )
  assert_eq(self_inc, ["self_loop"])
  let self_exc = m22_sorted_names(
    storage.find(
      spy,
      "OrgNode",
      match_exp=@storage.MatchExp::hierarchy(
        parent_key="parent_id",
        root_id=@driver.SqlValue::Text(self_id),
        direction=@core.HierarchyDirection::Ancestors,
        include_self=false,
        max_depth=32,
      ),
    ),
  )
  assert_eq(self_exc, [])

  let cyc_desc = m22_sorted_names(
    storage.find(
      spy,
      "OrgNode",
      match_exp=@storage.MatchExp::hierarchy(
        parent_key="parent_id",
        root_id=@driver.SqlValue::Text(c1.id().unwrap()),
        direction=@core.HierarchyDirection::Descendants,
        include_self=true,
        max_depth=32,
      ),
    ),
  )
  assert_eq(cyc_desc, ["cyc1", "cyc2", "cyc3", "cyc_child"])

  let cyc_anc = m22_sorted_names(
    storage.find(
      spy,
      "OrgNode",
      match_exp=@storage.MatchExp::hierarchy(
        parent_key="parent_id",
        root_id=@driver.SqlValue::Text(c2.id().unwrap()),
        direction=@core.HierarchyDirection::Ancestors,
        include_self=false,
        max_depth=32,
      ),
    ),
  )
  assert_eq(cyc_anc, ["cyc1", "cyc3"])

  // Escaped delimiter IDs
  let esc_desc = m22_sorted_names(
    storage.find(
      spy,
      "OrgNode",
      match_exp=@storage.MatchExp::hierarchy(
        parent_key="parent_id",
        root_id=@driver.SqlValue::Text(esc_root_id),
        direction=@core.HierarchyDirection::Descendants,
        include_self=true,
        max_depth=16,
      ),
    ),
  )
  assert_eq(esc_desc, ["esc_leaf", "esc_mid", "esc_root"])

  // Two HierarchyMatch predicates in the same WHERE (path intersection n2..n6)
  let between_2_and_6 = m22_sorted_names(
    storage.find(
      spy,
      "OrgNode",
      match_exp=@storage.MatchExp::And(
        @storage.MatchExp::hierarchy(
          parent_key="parent_id",
          root_id=@driver.SqlValue::Text(node_ids[2]),
          direction=@core.HierarchyDirection::Descendants,
          include_self=true,
          max_depth=32,
        ),
        @storage.MatchExp::hierarchy(
          parent_key="parent_id",
          root_id=@driver.SqlValue::Text(node_ids[6]),
          direction=@core.HierarchyDirection::Ancestors,
          include_self=true,
          max_depth=32,
        ),
      ),
    ),
  )
  assert_eq(between_2_and_6, ["n2", "n3", "n4", "n5", "n6"])

  // 4. Self-referential inline FK relation name (`parent_key="parent"`) via `bool_exp_to_match_exp`
  let f_root = storage.create(
    @kernel.Cap::mint(),
    spy,
    "Folder",
    Map([("name", @driver.SqlValue::Text("root"))]),
    evs,
  )
  let f_a = storage.create(
    @kernel.Cap::mint(),
    spy,
    "Folder",
    Map([("name", @driver.SqlValue::Text("a"))]),
    evs,
  )
  let f_a1 = storage.create(
    @kernel.Cap::mint(),
    spy,
    "Folder",
    Map([("name", @driver.SqlValue::Text("a1"))]),
    evs,
  )
  let f_b = storage.create(
    @kernel.Cap::mint(),
    spy,
    "Folder",
    Map([("name", @driver.SqlValue::Text("b"))]),
    evs,
  )
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    spy,
    "Folder_parent_children",
    f_a.id().unwrap(),
    f_root.id().unwrap(),
    evs,
  )
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    spy,
    "Folder_parent_children",
    f_a1.id().unwrap(),
    f_a.id().unwrap(),
    evs,
  )
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    spy,
    "Folder_parent_children",
    f_b.id().unwrap(),
    f_root.id().unwrap(),
    evs,
  )
  let rel_bool_exp = @core.BoolExp::hierarchy_match(
    parent_key="parent",
    root_id=Json::string(f_root.id().unwrap()),
    direction=@core.HierarchyDirection::Descendants,
    include_self=true,
    max_depth=10,
  )
  let folder_desc = m22_sorted_names(
    storage.find(
      spy,
      "Folder",
      match_exp=@storage.bool_exp_to_match_exp(rel_bool_exp),
    ),
  )
  assert_eq(folder_desc, ["a", "a1", "b", "root"])

  // Null / non-existent root_id -> 0 rows
  assert_eq(
    storage
    .find(
      spy,
      "OrgNode",
      match_exp=@storage.MatchExp::hierarchy(
        parent_key="parent_id",
        root_id=@driver.SqlValue::Null,
      ),
    )
    .length(),
    0,
  )
  assert_eq(
    storage
    .find(
      spy,
      "OrgNode",
      match_exp=@storage.MatchExp::hierarchy(
        parent_key="parent_id",
        root_id=@driver.SqlValue::Text("non-existent-id"),
      ),
    )
    .length(),
    0,
  )

  // Invalid max_depth <= 0 rejected
  let mut bad_depth_err = false
  let _ = storage.find(
    spy,
    "OrgNode",
    match_exp=@storage.MatchExp::hierarchy(
      parent_key="parent_id",
      root_id=@driver.SqlValue::Text(node_ids[0]),
      max_depth=0,
    ),
  ) catch {
    @storage.StorageError::InvalidQuery(_) => {
      bad_depth_err = true
      []
    }
    err => raise err
  }
  assert_true(bad_depth_err)

  (
    desc_all_names, desc_depth3_names, anc_all_names, anc_depth4_names, cyc_desc,
    cyc_anc, esc_desc, between_2_and_6, folder_desc,
  )
}

///|
async test "HierarchyMatch WITH RECURSIVE CTE (deep tree >= 14, cycles, escaped IDs, inline FK relation) parity across SQLite and PostgreSQL 18.4" {
  let sqlite_drv = @driver.SqliteDriver::open(":memory:")
  let sqlite_res = m22_run_hierarchy_suite(sqlite_drv)
  @driver.DatabaseDriver::close(sqlite_drv)

  let pg_res = @driver.with_isolated_pg_db("m022_hier", async fn(pg_drv) {
    m22_run_hierarchy_suite(pg_drv)
  })
  assert_eq(sqlite_res, pg_res)
}

///|
fn m22_build_large_pagination_schema() -> @core.Schema raise {
  let parent = @core.Entity::new("CatalogItem", properties=[
    @core.Property::int("seq"),
    @core.Property::string("label"),
  ])
  let tag = @core.Entity::new("CatalogTag", properties=[
    @core.Property::string("status"),
  ])
  let rel = @core.Relation::new(
    name=Some("CatalogItem_tags_item_CatalogTag"),
    source="CatalogItem",
    source_property="tags",
    target="CatalogTag",
    target_property="item",
    cardinality=@core.Cardinality::OneToMany,
  )
  @core.Schema::new(entities=[parent, tag], relations=[rel])
}

///|
async fn m22_run_large_pagination_suite(
  driver : &@driver.DatabaseDriver,
) -> Array[(Int64, String)] {
  let (spy, log) = M22SqlSpyDriver::wrap(driver)
  let schema = m22_build_large_pagination_schema()
  let storage = @storage.ERStorage::new(schema, spy.dialect())
  storage.setup(spy)

  // Bulk seed 2,200 CatalogItem rows and matching x:n CatalogTag rows in a single tx:
  // seq % 11 != 0 -> 2,000 matching active items (some with 2 active tags to verify EXISTS deduplication!),
  // seq % 11 == 0 -> 200 inactive items.
  let item_tbl = storage.dialect.quote_identifier(
    storage.table_map(@kernel.Cap::mint()).entities.get("CatalogItem").unwrap().table_name,
  )
  let tag_mapping = storage.table_map(@kernel.Cap::mint()).entities
    .get("CatalogTag")
    .unwrap()
  let tag_tbl = storage.dialect.quote_identifier(tag_mapping.table_name)
  let rel_mapping = storage.table_map(@kernel.Cap::mint()).relations
    .get("CatalogItem_tags_item_CatalogTag")
    .unwrap()
  let fk_col = match rel_mapping.layout {
    @storage.RelationLayout::InlineForeignKey(fk_column~, ..) =>
      storage.dialect.quote_identifier(fk_column)
    _ => fail("expected inline FK for 1:n relation")
  }
  let _ : Unit = @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(
    tx,
  ) {
    let p1 = storage.dialect.placeholder(1)
    let p2 = storage.dialect.placeholder(2)
    let p3 = storage.dialect.placeholder(3)
    let ins_item = "INSERT INTO " +
      item_tbl +
      " (\"id\", \"seq\", \"label\") VALUES (" +
      p1 +
      ", " +
      p2 +
      ", " +
      p3 +
      ")"
    let ins_tag = "INSERT INTO " +
      tag_tbl +
      " (\"id\", \"status\", " +
      fk_col +
      ") VALUES (" +
      p1 +
      ", " +
      p2 +
      ", " +
      p3 +
      ")"
    for i = 1; i <= 2200; i = i + 1 {
      let item_id = "it_" + i.to_string()
      let _ = tx.execute(ins_item, [
        @driver.SqlValue::Text(item_id),
        @driver.SqlValue::Int(i.to_int64()),
        @driver.SqlValue::Text("item_" + i.to_string()),
      ])
      if i % 11 != 0 {
        let _ = tx.execute(ins_tag, [
          @driver.SqlValue::Text("tg_" + i.to_string() + "_a"),
          @driver.SqlValue::Text("active"),
          @driver.SqlValue::Text(item_id),
        ])
        if i % 5 == 0 {
          let _ = tx.execute(ins_tag, [
            @driver.SqlValue::Text("tg_" + i.to_string() + "_b"),
            @driver.SqlValue::Text("active"),
            @driver.SqlValue::Text(item_id),
          ])
        }
      } else {
        let _ = tx.execute(ins_tag, [
          @driver.SqlValue::Text("tg_" + i.to_string() + "_x"),
          @driver.SqlValue::Text("inactive"),
          @driver.SqlValue::Text(item_id),
        ])
      }
    }
  })

  log.clear()
  let page_rows = storage.find(
    spy,
    "CatalogItem",
    match_exp=@storage.MatchExp::RelationMatch(
      "tags",
      @storage.MatchExp::Eq("status", @driver.SqlValue::Text("active")),
    ),
    modifier=Some(
      @storage.Modifier::new(
        order_by=[@storage.OrderBy::asc("seq")],
        limit=Some(1000),
        offset=Some(500),
      ),
    ),
  )
  assert_eq(page_rows.length(), 1000)
  assert_eq(log.count_kind("SELECT"), 1)
  assert_true(log.entries[0].sql.contains("EXISTS (SELECT 1 FROM"))
  assert_true(log.entries[0].sql.contains("LIMIT 1000 OFFSET 500"))
  // Crucial SQL EXISTS pushdown pagination invariant: DB returned strictly 1,000 rows (never full 2,000 or 2,200 rows!)
  assert_eq(log.max_select_rows(), 1000)

  // Bad-oracle sensitivity self-check: stripping LIMIT/OFFSET returns 2,000 rows and triggers red failure
  log.clear()
  let bad_rows = storage.find(
    spy,
    "CatalogItem",
    match_exp=@storage.MatchExp::RelationMatch(
      "tags",
      @storage.MatchExp::Eq("status", @driver.SqlValue::Text("active")),
    ),
    modifier=Some(
      @storage.Modifier::new(order_by=[@storage.OrderBy::asc("seq")]),
    ),
  )
  assert_eq(bad_rows.length(), 2000)
  assert_true(log.max_select_rows() > 1000)
  assert_false(log.entries[0].sql.contains("LIMIT 1000 OFFSET 500"))

  let out : Array[(Int64, String)] = []
  for r in page_rows {
    let seq = match r.get("seq") {
      Some(@driver.SqlValue::Int(v)) => v
      _ => -1L
    }
    let lbl = match r.get("label") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    out.push((seq, lbl))
  }
  out
}

///|
async test ">2,000 rows x:n relation-filtered pagination (limit=1000, offset=500) SQL EXISTS pushdown parity across SQLite and PostgreSQL 18.4" {
  let sqlite_drv = @driver.SqliteDriver::open(":memory:")
  let sqlite_out = m22_run_large_pagination_suite(sqlite_drv)
  @driver.DatabaseDriver::close(sqlite_drv)

  let pg_out = @driver.with_isolated_pg_db("m022_page2k", async fn(pg_drv) {
    m22_run_large_pagination_suite(pg_drv)
  })
  assert_eq(sqlite_out.length(), 1000)
  assert_eq(sqlite_out, pg_out)
}

///|
fn m22_build_rich_query_schema() -> @core.Schema raise {
  let ledger = @core.Entity::new("LedgerEntry", properties=[
    @core.Property::string("category"),
    @core.Property::int("priority", nullable=true),
    @core.Property::int("qty"),
    @core.Property::float("score", nullable=true),
    @core.Property::decimal("amount", precision=18, scale=6, nullable=true),
    @core.Property::string("embedding", nullable=true),
  ])
  let note = @core.Entity::new("LedgerNote", properties=[
    @core.Property::string("body"),
  ])
  let rel = @core.Relation::new(
    name=Some("LedgerEntry_notes_entry_LedgerNote"),
    source="LedgerEntry",
    source_property="notes",
    target="LedgerNote",
    target_property="entry",
    cardinality=@core.Cardinality::OneToMany,
  )
  @core.Schema::new(entities=[ledger, note], relations=[rel])
}

///|
async fn m22_run_rich_query_suite(
  driver : &@driver.DatabaseDriver,
) -> (
  Int64,
  Array[@storage.AggregateRow],
  Array[@storage.AggregateRow],
  Array[String],
  Array[String],
) {
  let (spy, log) = M22SqlSpyDriver::wrap(driver)
  let schema = m22_build_rich_query_schema()
  let storage = @storage.ERStorage::new(schema, spy.dialect())
  storage.setup(spy)
  let evs : Array[@storage.RecordMutationEvent] = []

  let seed : Array[(String, Int64?, Int64, Double?, String?)] = [
    ("alpha", Some(2L), 10L, Some(1.5), Some("100000000000.123456")),
    ("alpha", Some(2L), 20L, Some(2.5), Some("100000000000.123456")),
    ("alpha", Some(1L), 30L, Some(3.5), Some("100000000000.123456")),
    ("beta", Some(3L), 5L, Some(4.0), Some("-12.500000")),
    ("beta", None, 15L, Some(6.0), Some("9.500000")),
    ("beta", Some(3L), 25L, Some(8.0), Some("10.000000")),
    ("gamma", None, 4L, None, Some("1.000000")),
    ("gamma", Some(1L), 4L, Some(2.0), Some("2.000000")),
    ("gamma", Some(1L), 8L, Some(4.0), Some("7.000000")),
    ("delta", Some(5L), 1L, Some(1.0), None),
  ]
  for i = 0; i < seed.length(); i = i + 1 {
    let (cat, prio, qty, sc, amt) = seed[i]
    let fields : Map[String, @driver.SqlValue] = Map([
      ("id", @driver.SqlValue::Text("le_" + (100 + i).to_string())),
      ("category", @driver.SqlValue::Text(cat)),
      (
        "priority",
        match prio {
          Some(p) => @driver.SqlValue::Int(p)
          None => @driver.SqlValue::Null
        },
      ),
      ("qty", @driver.SqlValue::Int(qty)),
      (
        "score",
        match sc {
          Some(s) => @driver.SqlValue::Float(s)
          None => @driver.SqlValue::Null
        },
      ),
      (
        "amount",
        match amt {
          Some(a) => m22_dec(a)
          None => @driver.SqlValue::Null
        },
      ),
    ])
    let rec = storage.create(
      @kernel.Cap::mint(),
      spy,
      "LedgerEntry",
      fields,
      evs,
    )
    let note = storage.create(
      @kernel.Cap::mint(),
      spy,
      "LedgerNote",
      Map([("body", @driver.SqlValue::Text("note_" + i.to_string()))]),
      evs,
    )
    let _ = storage.create_relation(
      @kernel.Cap::mint(),
      spy,
      "LedgerEntry_notes_entry_LedgerNote",
      rec.id().unwrap(),
      note.id().unwrap(),
      evs,
    )
  }

  // 1. ERStorage::count (pure SQL SELECT COUNT(*))
  log.clear()
  let total_cnt = storage.count(spy, "LedgerEntry")
  assert_eq(total_cnt, 10L)
  assert_eq(log.count_kind("SELECT"), 1)
  assert_true(log.entries[0].sql.contains("SELECT COUNT(*)"))

  let beta_cnt = storage.count(
    spy,
    "LedgerEntry",
    match_exp=@storage.MatchExp::Eq("category", @driver.SqlValue::Text("beta")),
  )
  assert_eq(beta_cnt, 3L)

  // 2. ERStorage::aggregate with GROUP BY + COUNT/COUNT DISTINCT/SUM/MIN/MAX/AVG + Decimal(18,6) + HAVING + ORDER BY
  log.clear()
  let agg_all = storage.aggregate(
    spy,
    "LedgerEntry",
    @storage.AggregateRequest::new(
      group_by=["category"],
      metrics=[
        @storage.AggregateMetric::count_all(alias_name="n"),
        @storage.AggregateMetric::count("non_null_amt", "amount"),
        @storage.AggregateMetric::count_distinct("distinct_qty", "qty"),
        @storage.AggregateMetric::sum("sum_qty", "qty"),
        @storage.AggregateMetric::sum("sum_amt", "amount"),
        @storage.AggregateMetric::min("min_amt", "amount"),
        @storage.AggregateMetric::max("max_amt", "amount"),
        @storage.AggregateMetric::avg("avg_amt", "amount"),
        @storage.AggregateMetric::avg("avg_qty", "qty"),
      ],
      order_by=[@storage.OrderBy::asc("category")],
    ),
  )
  assert_eq(log.count_kind("SELECT"), 1)
  assert_eq(agg_all.length(), 4)
  // alpha
  assert_eq(
    agg_all[0].group_keys.get("category"),
    Some(@driver.SqlValue::Text("alpha")),
  )
  assert_eq(
    agg_all[0].metrics.get("sum_amt"),
    Some(m22_dec("300000000000.370368")),
  )
  assert_eq(
    agg_all[0].metrics.get("avg_amt"),
    Some(m22_dec("100000000000.123456")),
  )
  // beta: min = -12.500000, max = 10.000000 (not "9.500000"!), sum = 7.000000, avg = 2.333333
  assert_eq(
    agg_all[1].group_keys.get("category"),
    Some(@driver.SqlValue::Text("beta")),
  )
  assert_eq(agg_all[1].metrics.get("min_amt"), Some(m22_dec("-12.500000")))
  assert_eq(agg_all[1].metrics.get("max_amt"), Some(m22_dec("10.000000")))
  assert_eq(agg_all[1].metrics.get("sum_amt"), Some(m22_dec("7.000000")))
  assert_eq(agg_all[1].metrics.get("avg_amt"), Some(m22_dec("2.333333")))
  // delta: amount is all NULL -> non_null_amt=0, sum/min/max/avg = Null
  assert_eq(
    agg_all[2].group_keys.get("category"),
    Some(@driver.SqlValue::Text("delta")),
  )
  assert_eq(
    agg_all[2].metrics.get("non_null_amt"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(agg_all[2].metrics.get("sum_amt"), Some(@driver.SqlValue::Null))
  assert_eq(agg_all[2].metrics.get("avg_amt"), Some(@driver.SqlValue::Null))
  // gamma: distinct_qty = 2 (4, 4, 8), sum_amt = 10.000000, avg_amt = 3.333333
  assert_eq(
    agg_all[3].group_keys.get("category"),
    Some(@driver.SqlValue::Text("gamma")),
  )
  assert_eq(
    agg_all[3].metrics.get("distinct_qty"),
    Some(@driver.SqlValue::Int(2L)),
  )
  assert_eq(agg_all[3].metrics.get("sum_amt"), Some(m22_dec("10.000000")))
  assert_eq(agg_all[3].metrics.get("avg_amt"), Some(m22_dec("3.333333")))

  // HAVING on Decimal SUM + COUNT + ORDER BY metric DESC + LIMIT
  let agg_having = storage.aggregate(
    spy,
    "LedgerEntry",
    @storage.AggregateRequest::new(
      group_by=["category"],
      metrics=[
        @storage.AggregateMetric::count_all(alias_name="n"),
        @storage.AggregateMetric::sum("sum_amt", "amount"),
      ],
      having=Some(
        @storage.HavingExp::And(
          @storage.HavingExp::Gte("n", @driver.SqlValue::Int(3L)),
          @storage.HavingExp::Gt("sum_amt", m22_dec("8.000000")),
        ),
      ),
      order_by=[@storage.OrderBy::desc("sum_amt")],
      limit=Some(2),
    ),
  )
  assert_eq(agg_having.length(), 2)
  assert_eq(
    agg_having[0].group_keys.get("category"),
    Some(@driver.SqlValue::Text("alpha")),
  )
  assert_eq(
    agg_having[1].group_keys.get("category"),
    Some(@driver.SqlValue::Text("gamma")),
  )

  // 3. ERStorage::find_page Offset + single SQL COUNT(*) OVER()
  let sort_spec : Array[@storage.OrderBy] = [
    @storage.OrderBy::desc(
      "priority",
      nulls=Some(@storage.NullsOrder::NullsLast),
    ),
    @storage.OrderBy::asc("amount", nulls=Some(@storage.NullsOrder::NullsFirst)),
  ]
  log.clear()
  let off_page = storage.find_page(
    spy,
    "LedgerEntry",
    order_by=sort_spec,
    page=@storage.PageRequest::Offset(limit=3, offset=2),
    include_total=true,
  )
  assert_eq(log.count_kind("SELECT"), 1)
  assert_true(log.entries[0].sql.contains("COUNT(*) OVER()"))
  assert_eq(off_page.total_count, Some(10L))
  assert_eq(off_page.items.length(), 3)
  assert_true(off_page.has_more)

  // Out-of-bounds offset still reports exact total_count
  let oob_page = storage.find_page(
    spy,
    "LedgerEntry",
    order_by=sort_spec,
    page=@storage.PageRequest::Offset(limit=3, offset=50),
    include_total=true,
  )
  assert_eq(oob_page.items.length(), 0)
  assert_eq(oob_page.total_count, Some(10L))
  assert_false(oob_page.has_more)

  // 4. ERStorage::find_page Keyset walking ALL 10 items (page size 3, with NULLS, ties, Decimal, and Tree hydration!)
  let full_expected = storage.find(
    spy,
    "LedgerEntry",
    modifier=Some(@storage.Modifier::new(order_by=sort_spec)),
  )
  let expected_ids : Array[String] = full_expected.map(fn(r) { r.id().unwrap() })
  let keyset_ids : Array[String] = []
  let mut cursor : String? = None
  let mut page_num = 0
  for ;; {
    page_num = page_num + 1
    log.clear()
    let pg = storage.find_page(
      spy,
      "LedgerEntry",
      query=@storage.AttributeQuery::Tree(
        fields=["id", "category", "priority", "amount"],
        relations=[@storage.RelationQuery::new("notes", fields=["id", "body"])],
      ),
      order_by=sort_spec,
      page=@storage.PageRequest::Keyset(limit=3, cursor~),
      include_total=page_num == 1,
    )
    if page_num == 1 {
      assert_true(log.entries[0].sql.contains("COUNT(*) OVER()"))
      assert_eq(pg.total_count, Some(10L))
    }
    for rec in pg.items {
      keyset_ids.push(rec.id().unwrap())
      assert_eq(rec.get_related_many("notes").unwrap().length(), 1)
    }
    if !pg.has_more {
      assert_eq(pg.next_cursor, None)
      break
    }
    cursor = pg.next_cursor
    assert_true(cursor is Some(_))
    if page_num > 10 {
      fail("keyset pagination did not terminate")
    }
  }
  assert_eq(keyset_ids, expected_ids)

  let off_ids : Array[String] = off_page.items.map(fn(r) { r.id().unwrap() })
  (total_cnt, agg_all, agg_having, off_ids, keyset_ids)
}

///|
async test "count, aggregate (Decimal(18,6) + HAVING + exact AVG), find_page (Offset/Keyset/COUNT(*) OVER()), and OrderByExpr::Distance across SQLite and PostgreSQL 18.4" {
  let sqlite_drv = @driver.SqliteDriver::open(":memory:")
  let sqlite_res = m22_run_rich_query_suite(sqlite_drv)

  // Fixed-point overflow boundary check on SQLite: summing scaled int64 beyond Int64::max (9.22e18) raises
  // clean driver overflow error instead of silently losing precision to float!
  let schema = m22_build_rich_query_schema()
  let sqlite_storage = @storage.ERStorage::new(schema, @driver.Dialect::Sqlite)
  let evs : Array[@storage.RecordMutationEvent] = []
  for _k = 0; _k < 20; _k = _k + 1 {
    let _ = sqlite_storage.create(
      @kernel.Cap::mint(),
      sqlite_drv,
      "LedgerEntry",
      Map([
        ("category", @driver.SqlValue::Text("overflow_bucket")),
        ("qty", @driver.SqlValue::Int(1L)),
        ("amount", m22_dec("900000000000.000000")),
      ]),
      evs,
    )
  }
  let mut overflow_raised = false
  let _ = sqlite_storage.aggregate(
    sqlite_drv,
    "LedgerEntry",
    @storage.AggregateRequest::new(
      match_exp=@storage.MatchExp::Eq(
        "category",
        @driver.SqlValue::Text("overflow_bucket"),
      ),
      metrics=[@storage.AggregateMetric::sum("big_sum", "amount")],
    ),
  ) catch {
    @storage.StorageError::Driver(_) => {
      overflow_raised = true
      []
    }
    err => raise err
  }
  assert_true(overflow_raised)

  // OrderByExpr::Distance on SQLite raises typed StorageError::Unsupported
  let mut dist_sqlite_unsupported = false
  let _ = sqlite_storage.find(
    sqlite_drv,
    "LedgerEntry",
    modifier=Some(
      @storage.Modifier::new(order_by=[
        @storage.OrderBy::distance(
          "embedding",
          [0.1, 0.2, 0.3],
          metric=@storage.DistanceMetric::Cosine,
        ),
      ]),
    ),
  ) catch {
    @storage.StorageError::Unsupported(_) => {
      dist_sqlite_unsupported = true
      []
    }
    err => raise err
  }
  assert_true(dist_sqlite_unsupported)
  @driver.DatabaseDriver::close(sqlite_drv)

  // OrderByExpr::Distance on PostgreSQL compiles exact parameterized <->, <=>, <#> with $k::vector
  let pg_storage_plan = @storage.ERStorage::new(
    schema,
    @driver.Dialect::Postgres,
  )
  let (sql_cos, params_cos) = pg_storage_plan.compile_find_sql(
    "LedgerEntry",
    match_exp=@storage.MatchExp::Eq("category", @driver.SqlValue::Text("alpha")),
    modifier=Some(
      @storage.Modifier::new(
        order_by=[
          @storage.OrderBy::distance(
            "embedding",
            [0.25, 0.5, 0.75],
            metric=@storage.DistanceMetric::Cosine,
          ),
        ],
        limit=Some(5),
      ),
    ),
  )
  assert_true(sql_cos.contains(" <=> $2::vector)"))
  assert_eq(params_cos.length(), 2)
  assert_eq(params_cos[1], @driver.SqlValue::Text("[0.25,0.5,0.75]"))

  let (sql_l2, params_l2) = pg_storage_plan.compile_find_sql(
    "LedgerEntry",
    modifier=Some(
      @storage.Modifier::new(order_by=[
        @storage.OrderBy::distance(
          "embedding",
          [1.0, 2.0],
          metric=@storage.DistanceMetric::L2,
        ),
      ]),
    ),
  )
  assert_true(sql_l2.contains(" <-> $1::vector)"))
  assert_eq(params_l2, [@driver.SqlValue::Text("[1,2]")])

  let (sql_ip, _) = pg_storage_plan.compile_find_sql(
    "LedgerEntry",
    modifier=Some(
      @storage.Modifier::new(order_by=[
        @storage.OrderBy::distance(
          "embedding",
          [1.0, 0.0],
          metric=@storage.DistanceMetric::InnerProduct,
        ),
      ]),
    ),
  )
  assert_true(sql_ip.contains(" <#> $1::vector)"))

  // Full PostgreSQL 18.4 parity check
  let pg_res = @driver.with_isolated_pg_db("m022_rich", async fn(pg_drv) {
    m22_run_rich_query_suite(pg_drv)
  })
  assert_eq(sqlite_res, pg_res)
}

///|
async test "storage layer: SQL ROW_NUMBER() window delete_beyond_cap_window_in_tx & find_beyond_cap_ids_in_tx parity across SQLite and PostgreSQL 18.4" {
  let run_cap_storage = async fn(
    driver : &@driver.DatabaseDriver,
  ) -> (Array[String], Array[String]) {
    let (spy, log) = M22SqlSpyDriver::wrap(driver)
    let cap_ent = @core.Entity::new("WindowLog", properties=[
      @core.Property::string("tenant"),
      @core.Property::int("seq", nullable=true),
    ])
    let schema = @core.Schema::new(entities=[cap_ent])
    let storage = @storage.ERStorage::new(schema, spy.dialect())
    storage.setup(spy)
    let evs : Array[@storage.RecordMutationEvent] = []

    let rows_in : Array[(String, String, Int64?)] = [
      ("a1", "t1", Some(10L)),
      ("a2", "t1", Some(20L)),
      ("a3", "t1", Some(20L)),
      ("a4", "t1", None),
      ("a5", "t1", Some(5L)),
      ("b1", "t2", Some(1L)),
      ("b2", "t2", Some(2L)),
      ("b3", "t2", Some(3L)),
      ("b4", "t2", Some(4L)),
    ]
    for item in rows_in {
      let (id, tenant, seq) = item
      let _ = storage.create(
        @kernel.Cap::mint(),
        spy,
        "WindowLog",
        Map([
          ("id", @driver.SqlValue::Text(id)),
          ("tenant", @driver.SqlValue::Text(tenant)),
          (
            "seq",
            match seq {
              Some(v) => @driver.SqlValue::Int(v)
              None => @driver.SqlValue::Null
            },
          ),
        ]),
        evs,
      )
    }

    // 1. find_beyond_cap_ids_in_tx with limit=3 -> strictly 1 SELECT, <= 3 rows returned, ROW_NUMBER() OVER
    log.clear()
    let first_batch : Array[String] = @driver.with_transaction(
      @kernel.Cap::mint(),
      spy,
      async fn(tx) {
        storage.find_beyond_cap_ids_in_tx(
          tx,
          "WindowLog",
          ["tenant"],
          2,
          ["seq"],
          limit=Some(3),
        )
      },
    )
    assert_eq(log.count_kind("SELECT"), 1)
    assert_true(log.entries[0].sql.contains("ROW_NUMBER() OVER"))
    assert_eq(first_batch.length(), 3)
    assert_eq(log.max_select_rows(), 3)

    // 2. delete_beyond_cap_window_in_tx -> strictly 0 SELECTs, 1 DELETE with ROW_NUMBER() OVER
    log.clear()
    let deleted_cnt : Int32 = @driver.with_transaction(
      @kernel.Cap::mint(),
      spy,
      async fn(tx) {
        storage.delete_beyond_cap_window_in_tx(
          @kernel.Cap::mint(),
          tx,
          "WindowLog",
          ["tenant"],
          2,
          ["seq"],
        )
      },
    )
    assert_eq(deleted_cnt, 5)
    assert_eq(log.count_kind("SELECT"), 0)
    assert_eq(log.count_kind("DELETE"), 1)
    assert_true(log.entries[0].sql.contains("ROW_NUMBER() OVER"))

    let remaining = storage.find(
      spy,
      "WindowLog",
      modifier=Some(
        @storage.Modifier::new(order_by=[@storage.OrderBy::asc("id")]),
      ),
    )
    let rem_ids = remaining.map(fn(r) { r.id().unwrap() })
    assert_eq(rem_ids, ["a2", "a3", "b3", "b4"])
    (first_batch, rem_ids)
  }

  let sqlite_drv = @driver.SqliteDriver::open(":memory:")
  let sq = run_cap_storage(sqlite_drv)
  @driver.DatabaseDriver::close(sqlite_drv)

  let pg = @driver.with_isolated_pg_db("m022_cap_st", async fn(pg_drv) {
    run_cap_storage(pg_drv)
  })
  assert_eq(sq, pg)
}

///|
async test "regression: find_page Offset(limit=0) boundary matrix & Keyset Bytes/all-SqlValue cursor round-trip across SQLite and PostgreSQL 18.4" {
  let run_suite = async fn(
    driver : &@driver.DatabaseDriver,
  ) -> (Array[String], Array[String]) {
    let (spy, log) = M22SqlSpyDriver::wrap(driver)
    let ent = @core.Entity::new("CursorMatrix", properties=[
      @core.Property::new(
        "bin_key",
        @core.PropertyKind::Scalar(@core.ScalarType::Bytes),
        nullable=true,
      ),
      @core.Property::int("num_key", nullable=true),
      @core.Property::float("flt_key", nullable=true),
      @core.Property::decimal("dec_key", precision=12, scale=4, nullable=true),
      @core.Property::boolean("flag_key", nullable=true),
      @core.Property::string("txt_key", nullable=true),
    ])
    let schema = @core.Schema::new(entities=[ent])
    let storage = @storage.ERStorage::new(schema, spy.dialect())
    storage.setup(spy)
    let evs : Array[@storage.RecordMutationEvent] = []

    // --- Empty table Offset boundaries ---
    let empty_0_0_t = storage.find_page(
      spy,
      "CursorMatrix",
      page=@storage.PageRequest::Offset(limit=0, offset=0),
      include_total=true,
    )
    assert_eq(empty_0_0_t.items.length(), 0)
    assert_eq(empty_0_0_t.total_count, Some(0L))
    assert_false(empty_0_0_t.has_more)

    let empty_3_0_t = storage.find_page(
      spy,
      "CursorMatrix",
      page=@storage.PageRequest::Offset(limit=3, offset=0),
      include_total=true,
    )
    assert_eq(empty_3_0_t.items.length(), 0)
    assert_eq(empty_3_0_t.total_count, Some(0L))
    assert_false(empty_3_0_t.has_more)

    let empty_0_0_f = storage.find_page(
      spy,
      "CursorMatrix",
      page=@storage.PageRequest::Offset(limit=0, offset=0),
      include_total=false,
    )
    assert_eq(empty_0_0_f.items.length(), 0)
    assert_eq(empty_0_0_f.total_count, None)
    assert_false(empty_0_0_f.has_more)

    // Seed 5 rows covering empty Bytes, binary 0x00/0x01/0x7f/0xff, Null, and all 7 SqlValue variants
    let rows_data : Array[
      (String, Bytes?, Int64?, Double?, String?, Bool?, String?),
    ] = [
      (
        "r1",
        Some(Bytes::from_array([])),
        Some(1L),
        Some(1.25),
        Some("1.0000"),
        Some(false),
        Some("a"),
      ),
      (
        "r2",
        Some(Bytes::from_array([b'\x00', b'\x01'])),
        Some(2L),
        Some(2.5),
        Some("2.0000"),
        Some(true),
        Some("b"),
      ),
      (
        "r3",
        Some(Bytes::from_array([b'\x00', b'\xff'])),
        Some(2L),
        Some(2.5),
        Some("2.0000"),
        Some(true),
        Some("c"),
      ),
      (
        "r4",
        Some(Bytes::from_array([b'\x7f', b'\x80', b'\xff'])),
        Some(3L),
        Some(3.75),
        Some("3.5000"),
        Some(false),
        Some("d"),
      ),
      ("r5", None, None, None, None, None, None),
    ]
    for item in rows_data {
      let (id, b, n, f, d, fl, t) = item
      let _ = storage.create(
        @kernel.Cap::mint(),
        spy,
        "CursorMatrix",
        Map([
          ("id", @driver.SqlValue::Text(id)),
          (
            "bin_key",
            match b {
              Some(bs) => @driver.SqlValue::Bytes(bs)
              None => @driver.SqlValue::Null
            },
          ),
          (
            "num_key",
            match n {
              Some(v) => @driver.SqlValue::Int(v)
              None => @driver.SqlValue::Null
            },
          ),
          (
            "flt_key",
            match f {
              Some(v) => @driver.SqlValue::Float(v)
              None => @driver.SqlValue::Null
            },
          ),
          (
            "dec_key",
            match d {
              Some(v) => m22_dec(v)
              None => @driver.SqlValue::Null
            },
          ),
          (
            "flag_key",
            match fl {
              Some(v) => @driver.SqlValue::Bool(v)
              None => @driver.SqlValue::Null
            },
          ),
          (
            "txt_key",
            match t {
              Some(v) => @driver.SqlValue::Text(v)
              None => @driver.SqlValue::Null
            },
          ),
        ]),
        evs,
      )
    }

    // --- Non-empty table Offset(limit=0, offset=0/2/5, include_total=true/false) ---
    let ne_0_0_t = storage.find_page(
      spy,
      "CursorMatrix",
      page=@storage.PageRequest::Offset(limit=0, offset=0),
      include_total=true,
    )
    assert_eq(ne_0_0_t.items.length(), 0)
    assert_eq(ne_0_0_t.total_count, Some(5L))
    assert_true(ne_0_0_t.has_more)

    let ne_0_2_t = storage.find_page(
      spy,
      "CursorMatrix",
      page=@storage.PageRequest::Offset(limit=0, offset=2),
      include_total=true,
    )
    assert_eq(ne_0_2_t.items.length(), 0)
    assert_eq(ne_0_2_t.total_count, Some(5L))
    assert_true(ne_0_2_t.has_more)

    let ne_0_5_t = storage.find_page(
      spy,
      "CursorMatrix",
      page=@storage.PageRequest::Offset(limit=0, offset=5),
      include_total=true,
    )
    assert_eq(ne_0_5_t.items.length(), 0)
    assert_eq(ne_0_5_t.total_count, Some(5L))
    assert_false(ne_0_5_t.has_more)

    let ne_0_0_f = storage.find_page(
      spy,
      "CursorMatrix",
      page=@storage.PageRequest::Offset(limit=0, offset=0),
      include_total=false,
    )
    assert_eq(ne_0_0_f.items.length(), 0)
    assert_eq(ne_0_0_f.total_count, None)
    assert_true(ne_0_0_f.has_more)

    let ne_0_5_f = storage.find_page(
      spy,
      "CursorMatrix",
      page=@storage.PageRequest::Offset(limit=0, offset=5),
      include_total=false,
    )
    assert_eq(ne_0_5_f.items.length(), 0)
    assert_eq(ne_0_5_f.total_count, None)
    assert_false(ne_0_5_f.has_more)

    // Non-empty Offset(limit=2, offset=0, include_total=true) still uses strictly 1 SQL COUNT(*) OVER()
    log.clear()
    let ne_2_0_t = storage.find_page(
      spy,
      "CursorMatrix",
      page=@storage.PageRequest::Offset(limit=2, offset=0),
      include_total=true,
    )
    assert_eq(log.count_kind("SELECT"), 1)
    assert_true(log.entries[0].sql.contains("COUNT(*) OVER()"))
    assert_eq(ne_2_0_t.total_count, Some(5L))
    assert_eq(ne_2_0_t.items.length(), 2)
    assert_true(ne_2_0_t.has_more)

    // --- Keyset pagination over Bytes (ASC & DESC) and all 7 SqlValue types ---
    let walk_keyset = async fn(
      order_by : Array[@storage.OrderBy],
    ) -> Array[String] {
      let full = storage.find(
        spy,
        "CursorMatrix",
        modifier=Some(@storage.Modifier::new(order_by~)),
      )
      let expected = full.map(fn(r) { r.id().unwrap() })
      let collected : Array[String] = []
      let mut cur : String? = None
      let mut step = 0
      for ;; {
        step = step + 1
        let pg = storage.find_page(
          spy,
          "CursorMatrix",
          order_by~,
          page=@storage.PageRequest::Keyset(limit=2, cursor=cur),
          include_total=step == 1,
        )
        for rec in pg.items {
          collected.push(rec.id().unwrap())
        }
        if !pg.has_more {
          assert_eq(pg.next_cursor, None)
          break
        }
        cur = pg.next_cursor
        assert_true(cur is Some(_))
        if step > 10 {
          fail("bytes keyset pagination did not terminate")
        }
      }
      assert_eq(collected, expected)
      collected
    }

    let bytes_asc = walk_keyset([
      @storage.OrderBy::asc(
        "bin_key",
        nulls=Some(@storage.NullsOrder::NullsLast),
      ),
      @storage.OrderBy::asc("num_key"),
      @storage.OrderBy::asc("flt_key"),
      @storage.OrderBy::asc("dec_key"),
      @storage.OrderBy::asc("flag_key"),
      @storage.OrderBy::asc("txt_key"),
    ])
    let bytes_desc = walk_keyset([
      @storage.OrderBy::desc(
        "bin_key",
        nulls=Some(@storage.NullsOrder::NullsFirst),
      ),
    ])

    // Invalid hex in bytes cursor rejected cleanly with InvalidQuery
    let mut bad_hex_odd = false
    let _ = storage.find_page(
      spy,
      "CursorMatrix",
      order_by=[@storage.OrderBy::asc("bin_key")],
      page=@storage.PageRequest::Keyset(
        limit=2,
        cursor=Some(
          "[{\"t\":\"bytes\",\"v\":\"abc\"},{\"t\":\"text\",\"v\":\"r1\"}]",
        ),
      ),
    ) catch {
      @storage.StorageError::InvalidQuery(_) => {
        bad_hex_odd = true
        { items: [], total_count: None, next_cursor: None, has_more: false, }
      }
      err => raise err
    }
    assert_true(bad_hex_odd)

    let mut bad_hex_char = false
    let _ = storage.find_page(
      spy,
      "CursorMatrix",
      order_by=[@storage.OrderBy::asc("bin_key")],
      page=@storage.PageRequest::Keyset(
        limit=2,
        cursor=Some(
          "[{\"t\":\"bytes\",\"v\":\"0g\"},{\"t\":\"text\",\"v\":\"r1\"}]",
        ),
      ),
    ) catch {
      @storage.StorageError::InvalidQuery(_) => {
        bad_hex_char = true
        { items: [], total_count: None, next_cursor: None, has_more: false, }
      }
      err => raise err
    }
    assert_true(bad_hex_char)

    (bytes_asc, bytes_desc)
  }

  let sqlite_drv = @driver.SqliteDriver::open(":memory:")
  let sq = run_suite(sqlite_drv)
  @driver.DatabaseDriver::close(sqlite_drv)

  let pg = @driver.with_isolated_pg_db("m022_c5bugs", async fn(pg_drv) {
    run_suite(pg_drv)
  })
  assert_eq(sq, pg)
}
