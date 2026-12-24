///|
/// Axiom v2.1 cross-entity `MatchExp::Exists` / `MatchExp::NotExists` SQL pushdown tests:
/// - Single parameterized SQL proof via `ExistsCountingDriver` (SQL count = 1)
/// - `find`, `find_page` (`Offset` + `include_total=true`), `count`, `aggregate`, `update`, `delete`
/// - Composite `join_pairs` & SQL `NULL` non-matching semantics
/// - Target `FilteredEntity` and `MergedEntity` (and concrete merged member) view conjunction
/// - Nested `HierarchyMatch` (`WITH RECURSIVE` CTE) inside `Exists.filter`
/// - Multi-level nested `Exists` inside `NotExists`
/// - Cross-scale `Decimal` join alignment on SQLite & PostgreSQL (`Decimal(10, 2)` vs `Decimal(12, 4)`)
/// - `is_local_only_match_exp == false` & storage-layer negative controls

///|
priv struct ExistsSqlCounter {
  mut query_count : Int32
  mut execute_count : Int32
  mut tx_count : Int32
  sql_log : Array[String]
}

///|
fn ExistsSqlCounter::new() -> ExistsSqlCounter {
  { query_count: 0, execute_count: 0, tx_count: 0, sql_log: [], }
}

///|
fn ExistsSqlCounter::reset(self : ExistsSqlCounter) -> Unit {
  self.query_count = 0
  self.execute_count = 0
  self.tx_count = 0
  self.sql_log.clear()
}

///|
fn ExistsSqlCounter::total(self : ExistsSqlCounter) -> Int32 {
  self.query_count + self.execute_count
}

///|
priv struct ExistsCountingDriver {
  inner : &@driver.DatabaseDriver
  counter : ExistsSqlCounter
}

///|
fn ExistsCountingDriver::wrap(
  inner : &@driver.DatabaseDriver,
) -> ExistsCountingDriver {
  { inner, counter: ExistsSqlCounter::new(), }
}

///|
impl @driver.DatabaseDriver for ExistsCountingDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for ExistsCountingDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for ExistsCountingDriver with fn query(
  self,
  sql,
  params,
) {
  self.counter.query_count = self.counter.query_count + 1
  self.counter.sql_log.push(sql)
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for ExistsCountingDriver with fn execute(
  self,
  sql,
  params,
) {
  self.counter.execute_count = self.counter.execute_count + 1
  self.counter.sql_log.push(sql)
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for ExistsCountingDriver with fn begin_transaction(
  self,
  isolation,
) {
  self.counter.tx_count = self.counter.tx_count + 1
  self.inner.begin_transaction(isolation)
}

///|
impl @driver.DatabaseDriver for ExistsCountingDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for ExistsCountingDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for ExistsCountingDriver with fn close(self) {
  self.inner.close()
}

///|
impl @driver.DatabaseDriver for ExistsCountingDriver with fn try_acquire_advisory_lock(
  self,
  lock_key,
) {
  self.inner.try_acquire_advisory_lock(lock_key)
}

///|
fn build_exists_storage_test_schema() -> @core.Schema raise {
  let folder = @core.Entity::new("ExsFolder", properties=[
    @core.Property::string("parent_id", nullable=true),
    @core.Property::string("tenant_id"),
    @core.Property::string("title"),
  ])
  let doc = @core.Entity::new("ExsDoc", properties=[
    @core.Property::string("tenant_id", nullable=true),
    @core.Property::string("folder_id", nullable=true),
    @core.Property::string("owner_id"),
    @core.Property::string("category"),
    @core.Property::int("score"),
    @core.Property::string("status"),
    @core.Property::decimal("price", precision=10, scale=2, nullable=true),
  ])
  let grant = @core.Entity::new("ExsGrant", properties=[
    @core.Property::string("tenant_id", nullable=true),
    @core.Property::string("folder_id", nullable=true),
    @core.Property::string("grantee_id"),
    @core.Property::string("level"),
    @core.Property::boolean("active"),
  ])
  let active_grant = @core.Entity::filtered(
    "ExsActiveGrant",
    base_entity="ExsGrant",
    match_exp=@core.BoolExp::atom(
      "active",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )
  let quota_rule = @core.Entity::new("ExsQuotaRule", properties=[
    @core.Property::string("tenant_id"),
    @core.Property::decimal("threshold", precision=12, scale=4, nullable=true),
    @core.Property::boolean("enabled"),
  ])
  let flag_audit = @core.Entity::new("ExsFlagAudit", properties=[
    @core.Property::string("folder_id"),
    @core.Property::string("severity"),
  ])
  let note_att = @core.Entity::new("ExsNoteAtt", properties=[
    @core.Property::string("doc_id"),
    @core.Property::string("summary"),
  ])
  let video_att = @core.Entity::new("ExsVideoAtt", properties=[
    @core.Property::string("doc_id"),
    @core.Property::int("duration_sec"),
  ])
  let media_att = @core.Entity::merged(
    "ExsMediaAtt",
    input_entities=["ExsNoteAtt", "ExsVideoAtt"],
    common_properties=[@core.Property::string("doc_id")],
  )
  @core.Schema::compile([
    @core.SchemaModule::new("exs_storage_mod", entities=[
      folder, doc, grant, active_grant, quota_rule, flag_audit, note_att, video_att,
      media_att,
    ]),
  ])
}

///|
fn extract_sorted_ids(records : Array[@storage.Record]) -> Array[String] {
  let ids : Array[String] = []
  for r in records {
    match r.id() {
      Some(id) => ids.push(id)
      None => ()
    }
  }
  ids.sort()
  ids
}

///|
async fn run_exists_pushdown_suite(
  raw_driver : &@driver.DatabaseDriver,
) -> Unit {
  let schema = build_exists_storage_test_schema()
  let storage = @storage.ERStorage::new(schema, raw_driver.dialect())
  storage.setup(raw_driver)

  // Verify local match eval rejects Exists/NotExists
  let doc_mapping = storage
    .table_map(@kernel.Cap::mint())
    .get_entity("ExsDoc")
    .unwrap()
  let sample_exists = @storage.MatchExp::exists(target_entity="ExsGrant", join_pairs=[
    @core.KeyEquiJoinPair::new(
      host_property="folder_id",
      source_property="folder_id",
    ),
  ])
  assert_false(@storage.is_local_only_match_exp(doc_mapping, sample_exists))
  assert_false(
    @storage.is_local_only_match_exp(
      doc_mapping,
      @storage.MatchExp::Not(sample_exists),
    ),
  )
  let mut local_rejected = false
  try {
    let _ = storage.eval_local_match_exp_bool(
      doc_mapping,
      sample_exists,
      Map([]),
    )
  } catch {
    @storage.StorageError::InvalidQuery(_) => local_rejected = true
    _ => ()
  }
  assert_true(
    local_rejected,
    msg="eval_local_match_exp must fail closed on MatchExp::Exists",
  )

  // Seed data (zero physical Relations declared!)
  let evs : Array[@storage.RecordMutationEvent] = []
  let seed_folder = async fn(
    id : String,
    parent_id : @driver.SqlValue,
    tenant_id : String,
    title : String,
  ) -> Unit {
    let _ = storage.create(
      @kernel.Cap::mint(),
      raw_driver,
      "ExsFolder",
      Map([
        ("id", @driver.SqlValue::Text(id)),
        ("parent_id", parent_id),
        ("tenant_id", @driver.SqlValue::Text(tenant_id)),
        ("title", @driver.SqlValue::Text(title)),
      ]),
      evs,
    )
  }
  // Tree: f-root -> f-eng -> f-backend; f-root -> f-hr; f-other (separate tree)
  seed_folder("f-root", @driver.SqlValue::Null, "t1", "Root")
  seed_folder("f-eng", @driver.SqlValue::Text("f-root"), "t1", "Engineering")
  seed_folder("f-backend", @driver.SqlValue::Text("f-eng"), "t1", "Backend")
  seed_folder("f-hr", @driver.SqlValue::Text("f-root"), "t1", "HR")
  seed_folder("f-other", @driver.SqlValue::Null, "t2", "Other")

  let seed_doc = async fn(
    id : String,
    tenant_id : @driver.SqlValue,
    folder_id : @driver.SqlValue,
    owner_id : String,
    category : String,
    score : Int64,
    status : String,
    price : @driver.SqlValue,
  ) -> Unit {
    let _ = storage.create(
      @kernel.Cap::mint(),
      raw_driver,
      "ExsDoc",
      Map([
        ("id", @driver.SqlValue::Text(id)),
        ("tenant_id", tenant_id),
        ("folder_id", folder_id),
        ("owner_id", @driver.SqlValue::Text(owner_id)),
        ("category", @driver.SqlValue::Text(category)),
        ("score", @driver.SqlValue::Int(score)),
        ("status", @driver.SqlValue::Text(status)),
        ("price", price),
      ]),
      evs,
    )
  }
  let d1250 = @driver.SqlValue::Decimal(
    @core.DecimalValue::from_string("12.50"),
  )
  let d9999 = @driver.SqlValue::Decimal(
    @core.DecimalValue::from_string("99.99"),
  )
  seed_doc(
    "d1",
    @driver.SqlValue::Text("t1"),
    @driver.SqlValue::Text("f-backend"),
    "u1",
    "spec",
    10L,
    "open",
    d1250,
  )
  seed_doc(
    "d2",
    @driver.SqlValue::Text("t1"),
    @driver.SqlValue::Text("f-eng"),
    "u1",
    "spec",
    20L,
    "open",
    d9999,
  )
  seed_doc(
    "d3",
    @driver.SqlValue::Text("t1"),
    @driver.SqlValue::Text("f-hr"),
    "u2",
    "policy",
    30L,
    "open",
    d1250,
  )
  seed_doc(
    "d4",
    @driver.SqlValue::Text("t2"),
    @driver.SqlValue::Text("f-other"),
    "u2",
    "policy",
    40L,
    "open",
    @driver.SqlValue::Null,
  )
  // d5 has NULL folder_id -> must NEVER match NULL grant folder_id (SQL NULL != NULL)
  seed_doc(
    "d5",
    @driver.SqlValue::Text("t1"),
    @driver.SqlValue::Null,
    "u3",
    "misc",
    5L,
    "open",
    @driver.SqlValue::Null,
  )

  let seed_grant = async fn(
    id : String,
    tenant_id : @driver.SqlValue,
    folder_id : @driver.SqlValue,
    grantee_id : String,
    level : String,
    active : Bool,
  ) -> Unit {
    let _ = storage.create(
      @kernel.Cap::mint(),
      raw_driver,
      "ExsGrant",
      Map([
        ("id", @driver.SqlValue::Text(id)),
        ("tenant_id", tenant_id),
        ("folder_id", folder_id),
        ("grantee_id", @driver.SqlValue::Text(grantee_id)),
        ("level", @driver.SqlValue::Text(level)),
        ("active", @driver.SqlValue::Bool(active)),
      ]),
      evs,
    )
  }
  // Active grant for t1/f-backend (read) and t1/f-eng (read); inactive grant for t1/f-hr; NULL folder_id grant
  seed_grant(
    "g1",
    @driver.SqlValue::Text("t1"),
    @driver.SqlValue::Text("f-backend"),
    "u1",
    "read",
    true,
  )
  seed_grant(
    "g2",
    @driver.SqlValue::Text("t1"),
    @driver.SqlValue::Text("f-eng"),
    "u1",
    "read",
    true,
  )
  seed_grant(
    "g3",
    @driver.SqlValue::Text("t1"),
    @driver.SqlValue::Text("f-hr"),
    "u1",
    "read",
    false,
  )
  seed_grant(
    "g4",
    @driver.SqlValue::Text("t1"),
    @driver.SqlValue::Null,
    "u3",
    "read",
    true,
  )

  // Compliance flag on f-eng (critical) -> d2's folder is flagged
  let _ = storage.create(
    @kernel.Cap::mint(),
    raw_driver,
    "ExsFlagAudit",
    Map([
      ("id", @driver.SqlValue::Text("fl-1")),
      ("folder_id", @driver.SqlValue::Text("f-eng")),
      ("severity", @driver.SqlValue::Text("critical")),
    ]),
    evs,
  )

  // Cross-scale Decimal quota rule: scale=4 matching d1 & d3 (12.50 == 12.5000), non-matching 12.5001
  let _ = storage.create(
    @kernel.Cap::mint(),
    raw_driver,
    "ExsQuotaRule",
    Map([
      ("id", @driver.SqlValue::Text("qr-1")),
      ("tenant_id", @driver.SqlValue::Text("t1")),
      (
        "threshold",
        @driver.SqlValue::Decimal(@core.DecimalValue::from_string("12.5000")),
      ),
      ("enabled", @driver.SqlValue::Bool(true)),
    ]),
    evs,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    raw_driver,
    "ExsQuotaRule",
    Map([
      ("id", @driver.SqlValue::Text("qr-2")),
      ("tenant_id", @driver.SqlValue::Text("t1")),
      (
        "threshold",
        @driver.SqlValue::Decimal(@core.DecimalValue::from_string("99.9901")),
      ),
      ("enabled", @driver.SqlValue::Bool(true)),
    ]),
    evs,
  )

  // MergedEntity attachments: d1 has VideoAtt, d2 has NoteAtt
  let _ = storage.create(
    @kernel.Cap::mint(),
    raw_driver,
    "ExsVideoAtt",
    Map([
      ("id", @driver.SqlValue::Text("va-1")),
      ("doc_id", @driver.SqlValue::Text("d1")),
      ("duration_sec", @driver.SqlValue::Int(120L)),
    ]),
    evs,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    raw_driver,
    "ExsNoteAtt",
    Map([
      ("id", @driver.SqlValue::Text("na-1")),
      ("doc_id", @driver.SqlValue::Text("d2")),
      ("summary", @driver.SqlValue::Text("architecture notes")),
    ]),
    evs,
  )

  let counting = ExistsCountingDriver::wrap(raw_driver)

  // 1. Composite join_pairs targeting FilteredEntity ExsActiveGrant (excludes inactive g3 & NULL g4)
  //    + SQL count = 1 proof across find, find_page, count, aggregate!
  let active_grant_exists = @storage.MatchExp::exists(
    target_entity="ExsActiveGrant",
    join_pairs=[
      @core.KeyEquiJoinPair::new(
        host_property="tenant_id",
        source_property="tenant_id",
      ),
      @core.KeyEquiJoinPair::new(
        host_property="folder_id",
        source_property="folder_id",
      ),
    ],
    filter=@storage.MatchExp::Eq("level", @driver.SqlValue::Text("read")),
  )
  let (compiled_sql, _compiled_params) = storage.compile_find_sql(
    "ExsDoc",
    match_exp=active_grant_exists,
  )
  assert_true(compiled_sql.contains("EXISTS (SELECT 1 FROM"))

  counting.counter.reset()
  let found_active = storage.find(
    counting,
    "ExsDoc",
    match_exp=active_grant_exists,
  )
  assert_eq(counting.counter.total(), 1)
  assert_eq(counting.counter.tx_count, 0)
  assert_eq(extract_sorted_ids(found_active), ["d1", "d2"])

  // find_page (Offset + include_total=true) -> SQL count = 1
  counting.counter.reset()
  let page = storage.find_page(
    counting,
    "ExsDoc",
    match_exp=active_grant_exists,
    order_by=[@storage.OrderBy::asc("id")],
    page=@storage.PageRequest::Offset(limit=1, offset=0),
    include_total=true,
  )
  assert_eq(counting.counter.total(), 1)
  assert_eq(counting.counter.tx_count, 0)
  assert_eq(page.total_count, Some(2L))
  assert_eq(extract_sorted_ids(page.items), ["d1"])
  assert_true(page.has_more)

  // count -> SQL count = 1
  counting.counter.reset()
  let cnt = storage.count(counting, "ExsDoc", match_exp=active_grant_exists)
  assert_eq(counting.counter.total(), 1)
  assert_eq(counting.counter.tx_count, 0)
  assert_eq(cnt, 2L)

  // aggregate (GROUP BY category + SUM(score)) -> SQL count = 1
  counting.counter.reset()
  let agg_rows = storage.aggregate(
    counting,
    "ExsDoc",
    @storage.AggregateRequest::new(
      match_exp=active_grant_exists,
      group_by=["category"],
      metrics=[
        @storage.AggregateMetric::count_all(alias_name="doc_cnt"),
        @storage.AggregateMetric::sum("total_score", "score"),
      ],
    ),
  )
  assert_eq(counting.counter.total(), 1)
  assert_eq(counting.counter.tx_count, 0)
  assert_eq(agg_rows.length(), 1)
  assert_eq(
    agg_rows[0].group_keys.get("category"),
    Some(@driver.SqlValue::Text("spec")),
  )
  assert_eq(agg_rows[0].metrics.get("doc_cnt"), Some(@driver.SqlValue::Int(2L)))
  assert_eq(
    agg_rows[0].metrics.get("total_score"),
    Some(@driver.SqlValue::Int(30L)),
  )

  // 2. NotExists targeting FilteredEntity ExsActiveGrant -> returns d3 (inactive grant), d4 (no grant), d5 (NULL != NULL)
  counting.counter.reset()
  let no_active_grant = @storage.MatchExp::not_exists(
    target_entity="ExsActiveGrant",
    join_pairs=[
      @core.KeyEquiJoinPair::new(
        host_property="tenant_id",
        source_property="tenant_id",
      ),
      @core.KeyEquiJoinPair::new(
        host_property="folder_id",
        source_property="folder_id",
      ),
    ],
  )
  let found_not_exists = storage.find(
    counting,
    "ExsDoc",
    match_exp=no_active_grant,
  )
  assert_eq(counting.counter.total(), 1)
  assert_eq(extract_sorted_ids(found_not_exists), ["d3", "d4", "d5"])

  // 3. Target MergedEntity (top-level STI table ExsMediaAtt) and concrete member view (ExsVideoAtt -> __type discriminator)
  counting.counter.reset()
  let has_any_media = storage.find(
    counting,
    "ExsDoc",
    match_exp=@storage.MatchExp::exists(target_entity="ExsMediaAtt", join_pairs=[
      @core.KeyEquiJoinPair::new(host_property="id", source_property="doc_id"),
    ]),
  )
  assert_eq(counting.counter.total(), 1)
  assert_eq(extract_sorted_ids(has_any_media), ["d1", "d2"])

  counting.counter.reset()
  let has_video_only = storage.find(
    counting,
    "ExsDoc",
    match_exp=@storage.MatchExp::exists(target_entity="ExsVideoAtt", join_pairs=[
      @core.KeyEquiJoinPair::new(host_property="id", source_property="doc_id"),
    ]),
  )
  assert_eq(counting.counter.total(), 1)
  assert_eq(extract_sorted_ids(has_video_only), ["d1"])

  // 4. Nested HierarchyMatch (WITH RECURSIVE CTE) inside Exists.filter:
  //    Docs whose folder is in subtree of "f-eng" (include_self=true -> f-eng & f-backend => d1, d2)
  counting.counter.reset()
  let in_eng_subtree = storage.find(
    counting,
    "ExsDoc",
    match_exp=@storage.MatchExp::exists(
      target_entity="ExsFolder",
      join_pairs=[
        @core.KeyEquiJoinPair::new(
          host_property="folder_id",
          source_property="id",
        ),
      ],
      filter=@storage.MatchExp::hierarchy(
        parent_key="parent_id",
        root_id=@driver.SqlValue::Text("f-eng"),
        direction=@core.HierarchyDirection::Descendants,
        include_self=true,
        max_depth=16,
      ),
    ),
  )
  assert_eq(counting.counter.total(), 1)
  assert_eq(extract_sorted_ids(in_eng_subtree), ["d1", "d2"])

  // 5. Multi-level nested Exists + NotExists:
  //    Docs in f-root subtree that ALSO have an active grant whose folder has NO critical ExsFlagAudit
  //    (f-backend has grant & no flag -> d1; f-eng has grant & critical flag -> excluded; f-hr has inactive grant -> excluded)
  counting.counter.reset()
  let nested_clean_docs = storage.find(
    counting,
    "ExsDoc",
    match_exp=@storage.MatchExp::exists(
      target_entity="ExsActiveGrant",
      join_pairs=[
        @core.KeyEquiJoinPair::new(
          host_property="folder_id",
          source_property="folder_id",
        ),
      ],
      filter=@storage.MatchExp::And(
        @storage.MatchExp::exists(
          target_entity="ExsFolder",
          join_pairs=[
            @core.KeyEquiJoinPair::new(
              host_property="folder_id",
              source_property="id",
            ),
          ],
          filter=@storage.MatchExp::hierarchy(
            parent_key="parent_id",
            root_id=@driver.SqlValue::Text("f-root"),
          ),
        ),
        @storage.MatchExp::not_exists(
          target_entity="ExsFlagAudit",
          join_pairs=[
            @core.KeyEquiJoinPair::new(
              host_property="folder_id",
              source_property="folder_id",
            ),
          ],
          filter=@storage.MatchExp::Eq(
            "severity",
            @driver.SqlValue::Text("critical"),
          ),
        ),
      ),
    ),
  )
  assert_eq(counting.counter.total(), 1)
  assert_eq(extract_sorted_ids(nested_clean_docs), ["d1"])

  // 6. Cross-scale Decimal join (ExsDoc.price scale=2 vs ExsQuotaRule.threshold scale=4)
  //    d1 (12.50) & d3 (12.50) match qr-1 (12.5000); d2 (99.99) does NOT match qr-2 (99.9901); d4/d5 NULL don't match
  counting.counter.reset()
  let decimal_matched = storage.find(
    counting,
    "ExsDoc",
    match_exp=@storage.MatchExp::exists(
      target_entity="ExsQuotaRule",
      join_pairs=[
        @core.KeyEquiJoinPair::new(
          host_property="tenant_id",
          source_property="tenant_id",
        ),
        @core.KeyEquiJoinPair::new(
          host_property="price",
          source_property="threshold",
        ),
      ],
      filter=@storage.MatchExp::Eq("enabled", @driver.SqlValue::Bool(true)),
    ),
  )
  assert_eq(counting.counter.total(), 1)
  assert_eq(extract_sorted_ids(decimal_matched), ["d1", "d3"])

  // 7. Set-level UPDATE with Exists WHERE (updates d1 & d2 status -> "verified")
  let upd_evs : Array[@storage.RecordMutationEvent] = []
  let updated = storage.update(
    @kernel.Cap::mint(),
    raw_driver,
    "ExsDoc",
    active_grant_exists,
    Map([("status", @driver.SqlValue::Text("verified"))]),
    upd_evs,
  )
  assert_eq(extract_sorted_ids(updated), ["d1", "d2"])
  let verified = storage.find(
    raw_driver,
    "ExsDoc",
    match_exp=@storage.MatchExp::Eq(
      "status",
      @driver.SqlValue::Text("verified"),
    ),
  )
  assert_eq(extract_sorted_ids(verified), ["d1", "d2"])

  // 8. DELETE with NotExists WHERE (deletes d3, d4, d5; keeps d1, d2)
  let del_evs : Array[@storage.RecordMutationEvent] = []
  let deleted = storage.delete(
    @kernel.Cap::mint(),
    raw_driver,
    "ExsDoc",
    no_active_grant,
    del_evs,
  )
  assert_eq(extract_sorted_ids(deleted), ["d3", "d4", "d5"])
  let remaining = storage.find(raw_driver, "ExsDoc")
  assert_eq(extract_sorted_ids(remaining), ["d1", "d2"])

  // 9. Storage-layer negative controls
  let mut caught_empty = false
  try {
    let _ = storage.compile_find_sql(
      "ExsDoc",
      match_exp=@storage.MatchExp::exists(target_entity="ExsGrant", join_pairs=[]),
    )
  } catch {
    @storage.StorageError::InvalidQuery(_) => caught_empty = true
    _ => ()
  }
  assert_true(caught_empty, msg="empty join_pairs must fail at storage compile")

  let mut caught_unknown_ent = false
  try {
    let _ = storage.compile_find_sql(
      "ExsDoc",
      match_exp=@storage.MatchExp::exists(target_entity="NoSuchEntity", join_pairs=[
        @core.KeyEquiJoinPair::new(
          host_property="folder_id",
          source_property="folder_id",
        ),
      ]),
    )
  } catch {
    @storage.StorageError::UnknownEntity("NoSuchEntity") =>
      caught_unknown_ent = true
    _ => ()
  }
  assert_true(
    caught_unknown_ent,
    msg="unknown target_entity must fail at storage compile",
  )

  let mut caught_unknown_prop = false
  try {
    let _ = storage.compile_find_sql(
      "ExsDoc",
      match_exp=@storage.MatchExp::not_exists(target_entity="ExsGrant", join_pairs=[
        @core.KeyEquiJoinPair::new(
          host_property="folder_id",
          source_property="no_such_col",
        ),
      ]),
    )
  } catch {
    @storage.StorageError::UnknownProperty(
      entity="ExsGrant",
      property="no_such_col",
    ) => caught_unknown_prop = true
    _ => ()
  }
  assert_true(
    caught_unknown_prop,
    msg="unknown source_property must fail at storage compile",
  )
}

///|
async test "storage: Exists/NotExists single-SQL pushdown, nested HierarchyMatch, views, Decimal alignment on SQLite and PostgreSQL" {
  let sqlite = @driver.SqliteDriver::open_memory()
  run_exists_pushdown_suite(sqlite) catch {
    e => {
      @driver.DatabaseDriver::close(sqlite)
      fail("SQLite failed: " + Debug::to_repr(e).to_string())
    }
  }
  @driver.DatabaseDriver::close(sqlite)

  @driver.with_isolated_pg_db("v21_exists_pushdown_storage", async fn(pg) {
    run_exists_pushdown_suite(pg) catch {
      e => fail("PG failed: " + Debug::to_repr(e).to_string())
    }
  })
}
