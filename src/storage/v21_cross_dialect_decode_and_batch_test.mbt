///|
/// Dual-database (SQLite + real PostgreSQL) storage tests for:
/// 1. Cross-dialect logical `SqlValue` decoding parity across `create`, `create_batch`,
///    `find`, `find_page` (`Offset` & `Keyset`), `update`, `delete`, `find_relations`,
///    `hydrate_relation`, and `aggregate`.
/// 2. `ERStorage::create_batch_in_tx` / `create_batch` contracts (empty batch, defaults,
///    `CheckConstraint` & `UniqueConstraint` atomic rollback, secret sanitization,
///    `ExternalBlobRef` offloading, `FilteredEntity` view events, `Entity.identity`).
/// 3. Unsupported index method graceful degradation (`IndexSpec.skip_if_unsupported`
///    and `ERStorage` `ignore_unsupported_index_methods`) plus default strict negative control.

///|
priv struct CrossDialectDecodeSnapshot {
  created_single : Map[String, @driver.SqlValue]
  created_batch : Array[Map[String, @driver.SqlValue]]
  found_all : Array[Map[String, @driver.SqlValue]]
  page_offset : Array[Map[String, @driver.SqlValue]]
  page_keyset : Array[Map[String, @driver.SqlValue]]
  updated : Array[Map[String, @driver.SqlValue]]
  rel_links : Array[Map[String, @driver.SqlValue]]
  hydrated_child_fields : Array[Map[String, @driver.SqlValue]]
  agg_rows : Array[@storage.AggregateRow]
  deleted : Array[Map[String, @driver.SqlValue]]
}

///|
async fn run_cross_dialect_decode_workload(
  drv : &@driver.DatabaseDriver,
) -> CrossDialectDecodeSnapshot {
  let parent = @core.Entity::new("CdParent", properties=[
    @core.Property::string("groupKey"),
    @core.Property::boolean("isActive"),
    @core.Property::decimal("amount", precision=12, scale=2),
    @core.Property::float("ratio"),
    @core.Property::int("rank"),
    @core.Property::boolean("optFlag", nullable=true),
    @core.Property::decimal("optDec", precision=10, scale=2, nullable=true),
  ])
  let child = @core.Entity::new("CdChild", properties=[
    @core.Property::string("label"),
    @core.Property::boolean("verified"),
    @core.Property::decimal("fee", precision=10, scale=2),
    @core.Property::float("weight"),
  ])
  let rel = @core.Relation::new(
    source="CdParent",
    source_property="items",
    target="CdChild",
    target_property="owners",
    cardinality=@core.Cardinality::ManyToMany,
    name=Some("CdLink"),
    properties=[
      @core.Property::boolean("primaryEdge"),
      @core.Property::decimal("edgeCost", precision=10, scale=2),
      @core.Property::float("edgeFactor"),
    ],
  )
  let schema = @core.Schema::new(entities=[parent, child], relations=[rel])
  let storage = @storage.ERStorage::new(schema, drv.dialect())
  storage.setup(drv)

  let events : Array[@storage.RecordMutationEvent] = []
  let d10 = @driver.SqlValue::Decimal(@core.DecimalValue::from_string("10.50"))
  let d25 = @driver.SqlValue::Decimal(@core.DecimalValue::from_string("25.00"))
  let d40 = @driver.SqlValue::Decimal(@core.DecimalValue::from_string("40.25"))
  let d99 = @driver.SqlValue::Decimal(@core.DecimalValue::from_string("99.75"))

  // 1. Single create
  let p1 = storage.create(
    @kernel.Cap::mint(),
    drv,
    "CdParent",
    Map([
      ("id", @driver.SqlValue::Text("p1")),
      ("groupKey", @driver.SqlValue::Text("gA")),
      ("isActive", @driver.SqlValue::Bool(true)),
      ("amount", d10),
      ("ratio", @driver.SqlValue::Float(2.0)),
      ("rank", @driver.SqlValue::Int(1L)),
      ("optFlag", @driver.SqlValue::Null),
      ("optDec", @driver.SqlValue::Null),
    ]),
    events,
  )

  // 2. Batch create
  let batch_parents = storage.create_batch(
    @kernel.Cap::mint(),
    drv,
    "CdParent",
    [
      Map([
        ("id", @driver.SqlValue::Text("p2")),
        ("groupKey", @driver.SqlValue::Text("gA")),
        ("isActive", @driver.SqlValue::Bool(false)),
        ("amount", d25),
        ("ratio", @driver.SqlValue::Float(3.0)),
        ("rank", @driver.SqlValue::Int(2L)),
        ("optFlag", @driver.SqlValue::Bool(true)),
        ("optDec", d10),
      ]),
      Map([
        ("id", @driver.SqlValue::Text("p3")),
        ("groupKey", @driver.SqlValue::Text("gB")),
        ("isActive", @driver.SqlValue::Bool(true)),
        ("amount", d40),
        ("ratio", @driver.SqlValue::Float(4.5)),
        ("rank", @driver.SqlValue::Int(3L)),
        ("optFlag", @driver.SqlValue::Bool(false)),
        ("optDec", @driver.SqlValue::Null),
      ]),
    ],
    events,
  )

  let _ = storage.create_batch(
    @kernel.Cap::mint(),
    drv,
    "CdChild",
    [
      Map([
        ("id", @driver.SqlValue::Text("c1")),
        ("label", @driver.SqlValue::Text("alpha")),
        ("verified", @driver.SqlValue::Bool(true)),
        (
          "fee",
          @driver.SqlValue::Decimal(@core.DecimalValue::from_string("3.50")),
        ),
        ("weight", @driver.SqlValue::Float(5.0)),
      ]),
      Map([
        ("id", @driver.SqlValue::Text("c2")),
        ("label", @driver.SqlValue::Text("beta")),
        ("verified", @driver.SqlValue::Bool(false)),
        (
          "fee",
          @driver.SqlValue::Decimal(@core.DecimalValue::from_string("7.25")),
        ),
        ("weight", @driver.SqlValue::Float(8.0)),
      ]),
    ],
    events,
  )

  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    drv,
    "CdLink",
    "p1",
    "c1",
    events,
    properties=Map([
      ("primaryEdge", @driver.SqlValue::Bool(true)),
      (
        "edgeCost",
        @driver.SqlValue::Decimal(@core.DecimalValue::from_string("1.25")),
      ),
      ("edgeFactor", @driver.SqlValue::Float(2.0)),
    ]),
  )
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    drv,
    "CdLink",
    "p1",
    "c2",
    events,
    properties=Map([
      ("primaryEdge", @driver.SqlValue::Bool(false)),
      (
        "edgeCost",
        @driver.SqlValue::Decimal(@core.DecimalValue::from_string("4.00")),
      ),
      ("edgeFactor", @driver.SqlValue::Float(6.0)),
    ]),
  )

  // 3. find + hydrate_relation
  let found = storage.find(
    drv,
    "CdParent",
    query=@storage.AttributeQuery::Tree(
      fields=[
        "id", "groupKey", "isActive", "amount", "ratio", "rank", "optFlag", "optDec",
      ],
      relations=[
        @storage.RelationQuery::new(
          "items",
          fields=["id", "label", "verified", "fee", "weight"],
          modifier=Some(
            @storage.Modifier::new(order_by=[@storage.OrderBy::asc("id")]),
          ),
        ),
      ],
    ),
    modifier=Some(
      @storage.Modifier::new(order_by=[@storage.OrderBy::asc("id")]),
    ),
  )
  let hydrated_children : Array[Map[String, @driver.SqlValue]] = match
    found[0].relations.get("items") {
    Some(@storage.HydratedRelation::Many(list)) => list.map(fn(r) { r.fields })
    _ => abort("expected hydrated many relation on CdParent p1")
  }

  // 4. find_page (Offset & Keyset)
  let page_off = storage.find_page(
    drv,
    "CdParent",
    page=@storage.PageRequest::Offset(limit=2, offset=1),
    order_by=[@storage.OrderBy::asc("rank")],
    include_total=true,
  )
  let page_ks1 = storage.find_page(
    drv,
    "CdParent",
    page=@storage.PageRequest::Keyset(limit=2, cursor=None),
    order_by=[@storage.OrderBy::asc("rank")],
  )
  let page_ks2 = storage.find_page(
    drv,
    "CdParent",
    page=@storage.PageRequest::Keyset(limit=2, cursor=page_ks1.next_cursor),
    order_by=[@storage.OrderBy::asc("rank")],
  )
  let ks_combined : Array[Map[String, @driver.SqlValue]] = []
  for r in page_ks1.items {
    ks_combined.push(r.fields)
  }
  for r in page_ks2.items {
    ks_combined.push(r.fields)
  }

  // 5. find_relations
  let rel_links = storage.find_relations(drv, "CdLink", source_id=Some("p1"))

  // 6. aggregate (GROUP BY groupKey + Bool group + Decimal SUM/AVG/MIN/MAX + Float MAX)
  let agg_rows = storage.aggregate(
    drv,
    "CdParent",
    @storage.AggregateRequest::new(
      group_by=["groupKey", "isActive"],
      metrics=[
        @storage.AggregateMetric::count_all(alias_name="cnt"),
        @storage.AggregateMetric::sum("sum_amt", "amount"),
        @storage.AggregateMetric::avg("avg_amt", "amount"),
        @storage.AggregateMetric::min("min_amt", "amount"),
        @storage.AggregateMetric::max("max_ratio", "ratio"),
      ],
      order_by=[
        @storage.OrderBy::asc("groupKey"),
        @storage.OrderBy::asc("isActive"),
      ],
    ),
  )

  // 7. update
  let updated = storage.update(
    @kernel.Cap::mint(),
    drv,
    "CdParent",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p2")),
    Map([
      ("isActive", @driver.SqlValue::Bool(true)),
      ("amount", d99),
      ("ratio", @driver.SqlValue::Float(9.0)),
    ]),
    events,
  )

  // 8. delete
  let deleted = storage.delete(
    @kernel.Cap::mint(),
    drv,
    "CdParent",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p3")),
    events,
  )

  {
    created_single: p1.fields,
    created_batch: batch_parents.map(fn(r) { r.fields }),
    found_all: found.map(fn(r) { r.fields }),
    page_offset: page_off.items.map(fn(r) { r.fields }),
    page_keyset: ks_combined,
    updated: updated.map(fn(r) { r.fields }),
    rel_links: rel_links.map(fn(r) { r.fields }),
    hydrated_child_fields: hydrated_children,
    agg_rows,
    deleted: deleted.map(fn(r) { r.fields }),
  }
}

///|
async test "cross-dialect ERStorage row decoding produces identical logical SqlValue across SQLite and PostgreSQL" {
  let sqlite = @driver.SqliteDriver::open_memory()
  let sdrv : &@driver.DatabaseDriver = (sqlite : &@driver.DatabaseDriver)
  defer @async.protect_from_cancel(async fn() { sdrv.close() })
  let sq = run_cross_dialect_decode_workload(sdrv)

  @driver.with_isolated_pg_db("v21_cross_dialect_decode", async fn(pg) {
    let pg_res = run_cross_dialect_decode_workload(
      (pg : &@driver.DatabaseDriver),
    )
    assert_eq(sq.created_single, pg_res.created_single)
    assert_eq(sq.created_batch, pg_res.created_batch)
    assert_eq(sq.found_all, pg_res.found_all)
    assert_eq(sq.page_offset, pg_res.page_offset)
    assert_eq(sq.page_keyset, pg_res.page_keyset)
    assert_eq(sq.updated, pg_res.updated)
    assert_eq(sq.rel_links, pg_res.rel_links)
    assert_eq(sq.hydrated_child_fields, pg_res.hydrated_child_fields)
    assert_eq(sq.agg_rows, pg_res.agg_rows)
    assert_eq(sq.deleted, pg_res.deleted)

    // Verify logical types directly (not raw SQLite Int(0/1) or scaled Int)
    assert_eq(
      sq.found_all[0].get("isActive"),
      Some(@driver.SqlValue::Bool(true)),
    )
    assert_eq(
      sq.found_all[1].get("isActive"),
      Some(@driver.SqlValue::Bool(false)),
    )
    assert_eq(
      sq.found_all[0].get("amount"),
      Some(@driver.SqlValue::Decimal(@core.DecimalValue::from_string("10.50"))),
    )
    assert_eq(sq.found_all[0].get("ratio"), Some(@driver.SqlValue::Float(2.0)))
    assert_eq(
      sq.rel_links[0].get("primaryEdge"),
      Some(@driver.SqlValue::Bool(true)),
    )
    assert_eq(
      sq.hydrated_child_fields[0].get("verified"),
      Some(@driver.SqlValue::Bool(true)),
    )
  })
}

///|
async fn run_create_batch_storage_contracts(
  drv : &@driver.DatabaseDriver,
) -> Unit {
  let blob_store = @storage.InMemoryBlobStore::new()
  let item = @core.Entity::new(
    "BatchItem",
    properties=[
      @core.Property::string("code"),
      @core.Property::int(
        "qty",
        default_value=Some(@core.DefaultValueSpec::literal(Json::number(1.0))),
      ),
      @core.Property::string(
        "secretToken",
        nullable=true,
        sensitivity=@core.FieldSensitivity::Secret,
      ),
      @core.Property::string(
        "payload",
        nullable=true,
        storage_mode=@core.StorageMode::ExternalBlobRef(max_inline_bytes=8),
      ),
    ],
    constraints=[@core.UniqueConstraint::new("uq_batch_code", ["code"])],
    check_constraints=[
      @core.CheckConstraint::new(
        "chk_qty_pos",
        @core.ScalarExpr::Compare(
          op=@core.ScalarCompareOp::Gte,
          lhs=@core.ScalarExpr::Column("qty"),
          rhs=@core.ScalarExpr::IntLit(1L),
        ),
      ),
    ],
  )
  let big_view = @core.Entity::filtered(
    "BigBatchItem",
    base_entity="BatchItem",
    match_exp=@core.BoolExp::atom("qty", @core.MatchOp::gte(Json::number(10.0))),
  )
  let natural_item = @core.Entity::new(
    "BatchNatural",
    properties=[@core.Property::string("natKey"), @core.Property::int("val")],
    identity=Some(@core.EntityIdentity::new("id_nat_key", ["natKey"])),
  )
  let schema = @core.Schema::new(entities=[item, big_view, natural_item])
  let storage = @storage.ERStorage::new(
    schema,
    drv.dialect(),
    blob_store=Some((blob_store : &@storage.ExternalBlobStore)),
  )
  storage.setup(drv)

  // 1. Empty batch is a safe no-op and still validates target entity
  let empty_events : Array[@storage.RecordMutationEvent] = []
  let empty_res = storage.create_batch(
    @kernel.Cap::mint(),
    drv,
    "BatchItem",
    [],
    empty_events,
  )
  assert_eq(empty_res.length(), 0)
  assert_eq(empty_events.length(), 0)

  let mut rejected_view = false
  let _ = storage.create_batch(
    @kernel.Cap::mint(),
    drv,
    "BigBatchItem",
    [],
    empty_events,
  ) catch {
    @storage.StorageError::InvalidRecord(_) => {
      rejected_view = true
      []
    }
    _ => abort("expected InvalidRecord for view batch")
  }
  assert_true(rejected_view)

  // 2. CheckConstraint violation rolls back entire batch (zero partial rows)
  let bad_events : Array[@storage.RecordMutationEvent] = []
  let mut got_chk = false
  let _ = storage.create_batch(
    @kernel.Cap::mint(),
    drv,
    "BatchItem",
    [
      Map([
        ("code", @driver.SqlValue::Text("ok-1")),
        ("qty", @driver.SqlValue::Int(5L)),
      ]),
      Map([
        ("code", @driver.SqlValue::Text("bad-2")),
        ("qty", @driver.SqlValue::Int(0L)),
      ]),
    ],
    bad_events,
  ) catch {
    @storage.StorageError::CheckConstraintViolation(..) => {
      got_chk = true
      []
    }
    _ => abort("expected CheckConstraintViolation")
  }
  assert_true(got_chk)
  assert_eq(bad_events.length(), 0)
  assert_eq(storage.find(drv, "BatchItem").length(), 0)

  // 3. Valid batch with defaults, ExternalBlobRef offloading, and FilteredEntity view events
  let ok_events : Array[@storage.RecordMutationEvent] = []
  let created = storage.create_batch(
    @kernel.Cap::mint(),
    drv,
    "BatchItem",
    [
      Map([
        ("code", @driver.SqlValue::Text("c-1")),
        ("payload", @driver.SqlValue::Text("this-payload-exceeds-eight-bytes")),
      ]),
      Map([
        ("code", @driver.SqlValue::Text("c-2")),
        ("qty", @driver.SqlValue::Int(12L)),
      ]),
    ],
    ok_events,
  )
  assert_eq(created.length(), 2)
  assert_eq(created[0].get("qty"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(created[1].get("qty"), Some(@driver.SqlValue::Int(12L)))
  finish_blobs(storage, drv)
  assert_eq(blob_store.len(), 1)
  // 2 base Create events + 1 BigBatchItem view Create event (for c-2)
  assert_eq(ok_events.length(), 3)
  assert_eq(
    ok_events.filter(fn(e) { e.record_name == "BigBatchItem" }).length(),
    1,
  )

  // 4. UniqueConstraint violation rolls back entire batch AND redacts secret values from error
  let secret_val = "sk_batch_secret_987654"
  let mut got_uq_redacted = false
  let _ = storage.create_batch(
    @kernel.Cap::mint(),
    drv,
    "BatchItem",
    [
      Map([
        ("code", @driver.SqlValue::Text("c-new")),
        ("qty", @driver.SqlValue::Int(3L)),
        ("secretToken", @driver.SqlValue::Text(secret_val)),
      ]),
      Map([
        ("code", @driver.SqlValue::Text("c-1")),
        ("qty", @driver.SqlValue::Int(4L)),
        ("secretToken", @driver.SqlValue::Text(secret_val)),
      ]),
    ],
    bad_events,
  ) catch {
    @storage.StorageError::UniqueConstraintViolation(message~, ..) => {
      assert_false(message.contains(secret_val))
      got_uq_redacted = true
      []
    }
    _ => abort("expected UniqueConstraintViolation")
  }
  assert_true(got_uq_redacted)
  assert_eq(storage.find(drv, "BatchItem").length(), 2)

  // 5. Entity.identity intra-batch & pre-existing duplicate convergence
  let nat_events : Array[@storage.RecordMutationEvent] = []
  let nat_recs = storage.create_batch(
    @kernel.Cap::mint(),
    drv,
    "BatchNatural",
    [
      Map([
        ("natKey", @driver.SqlValue::Text("nk-1")),
        ("val", @driver.SqlValue::Int(10L)),
      ]),
      Map([
        ("natKey", @driver.SqlValue::Text("nk-1")),
        ("val", @driver.SqlValue::Int(20L)),
      ]),
      Map([
        ("natKey", @driver.SqlValue::Text("nk-2")),
        ("val", @driver.SqlValue::Int(30L)),
      ]),
    ],
    nat_events,
  )
  assert_eq(nat_recs.length(), 3)
  assert_eq(nat_recs[0].id(), nat_recs[1].id())
  assert_eq(nat_events.length(), 2)
  assert_eq(storage.find(drv, "BatchNatural").length(), 2)
}

///|
async test "ERStorage create_batch enforces constraints, defaults, blobs, views, and identity (SQLite & Postgres)" {
  let sqlite = @driver.SqliteDriver::open_memory()
  let sdrv : &@driver.DatabaseDriver = (sqlite : &@driver.DatabaseDriver)
  defer @async.protect_from_cancel(async fn() { sdrv.close() })
  run_create_batch_storage_contracts(sdrv)

  @driver.with_isolated_pg_db("v21_storage_create_batch", async fn(pg) {
    run_create_batch_storage_contracts((pg : &@driver.DatabaseDriver))
  })
}

///|
async test "unsupported index method graceful degradation on SQLite vs strict default negative control and PG creation" {
  let vec_type = @core.CustomPropertyTypeDesc::new(
    "vec3",
    sqlite_type="TEXT",
    postgres_type="vector(3)",
  )
  let build_schema = fn(
    skip_flag : Bool,
  ) -> @core.Schema raise @core.SchemaError {
    @core.Schema::compile([
      @core.SchemaModule::new(
        "idx_deg_mod",
        entities=[
          @core.Entity::new(
            "SearchDoc",
            properties=[
              @core.Property::string("title"),
              @core.Property::json("tags", nullable=true),
              @core.Property::custom("embedding", vec_type, nullable=true),
            ],
            indexes=[
              @core.IndexSpec::new("idx_title", ["title"]),
              @core.IndexSpec::new(
                "idx_tags_gin",
                ["tags"],
                index_method=@core.IndexMethod::Gin,
                skip_if_unsupported=skip_flag,
              ),
              @core.IndexSpec::new(
                "idx_emb_hnsw",
                ["embedding"],
                index_method=@core.IndexMethod::Hnsw(
                  metric=@core.VectorMetric::Cosine,
                  m=16,
                  ef_construction=64,
                ),
                skip_if_unsupported=skip_flag,
              ),
            ],
          ),
        ],
        custom_property_types=[vec_type],
      ),
    ])
  }

  // 1. Negative control: default skip_if_unsupported=false & ignore_unsupported_index_methods=false MUST fail on SQLite
  let strict_schema = build_schema(false)
  let sq1 = @driver.SqliteDriver::open_memory()
  let drv1 : &@driver.DatabaseDriver = (sq1 : &@driver.DatabaseDriver)
  defer @async.protect_from_cancel(async fn() { drv1.close() })
  let strict_storage = @storage.ERStorage::new(
    strict_schema,
    @driver.Dialect::Sqlite,
  )
  let mut got_unsupported = false
  strict_storage.setup(drv1) catch {
    @storage.StorageError::Unsupported(_) => got_unsupported = true
    _ => abort("expected StorageError::Unsupported")
  }
  assert_true(got_unsupported)

  // 2. Per-index skip_if_unsupported=true succeeds on SQLite and still creates BTree index
  let graceful_schema = build_schema(true)
  let sq2 = @driver.SqliteDriver::open_memory()
  let drv2 : &@driver.DatabaseDriver = (sq2 : &@driver.DatabaseDriver)
  defer @async.protect_from_cancel(async fn() { drv2.close() })
  let graceful_storage = @storage.ERStorage::new(
    graceful_schema,
    @driver.Dialect::Sqlite,
  )
  graceful_storage.setup(drv2)
  let tbl_name = graceful_storage
    .table_map(@kernel.Cap::mint())
    .get_entity("SearchDoc")
    .unwrap().table_name
  let expected_btree_idx = @storage.managed_index_name(tbl_name, "idx_title")
  let expected_gin_idx = @storage.managed_index_name(tbl_name, "idx_tags_gin")
  let expected_hnsw_idx = @storage.managed_index_name(tbl_name, "idx_emb_hnsw")
  let idx_rows2 = drv2.query(
    "SELECT name FROM sqlite_master WHERE type = 'index' AND tbl_name = ?",
    [@driver.SqlValue::Text(tbl_name)],
  )
  assert_true(
    idx_rows2
    .iter()
    .any(fn(r) {
      match r.get_at(0) {
        Some(@driver.SqlValue::Text(n)) => n == expected_btree_idx
        _ => false
      }
    }),
  )
  assert_false(
    idx_rows2
    .iter()
    .any(fn(r) {
      match r.get_at(0) {
        Some(@driver.SqlValue::Text(n)) =>
          n == expected_gin_idx || n == expected_hnsw_idx
        _ => false
      }
    }),
  )

  // 3. Storage-level ignore_unsupported_index_methods=true succeeds on SQLite even with strict_schema
  let sq3 = @driver.SqliteDriver::open_memory()
  let drv3 : &@driver.DatabaseDriver = (sq3 : &@driver.DatabaseDriver)
  defer @async.protect_from_cancel(async fn() { drv3.close() })
  let ignore_storage = @storage.ERStorage::new(
    strict_schema,
    @driver.Dialect::Sqlite,
    ignore_unsupported_index_methods=true,
  )
  ignore_storage.setup(drv3)

  // 4. On PostgreSQL (with vector extension enabled), Gin and Hnsw ARE created even with skip_if_unsupported=true
  @driver.with_isolated_pg_db("v21_pg_skip_idx_creates", async fn(pg) {
    let pg_drv : &@driver.DatabaseDriver = (pg : &@driver.DatabaseDriver)
    let _ = pg_drv.execute("CREATE EXTENSION IF NOT EXISTS vector", [])
    let pg_storage = @storage.ERStorage::new(
      graceful_schema,
      @driver.Dialect::Postgres,
      ignore_unsupported_index_methods=true,
    )
    pg_storage.setup(pg_drv)
    let pg_tbl_name = pg_storage
      .table_map(@kernel.Cap::mint())
      .get_entity("SearchDoc")
      .unwrap().table_name
    let pg_gin_idx = @storage.managed_index_name(pg_tbl_name, "idx_tags_gin")
    let pg_hnsw_idx = @storage.managed_index_name(pg_tbl_name, "idx_emb_hnsw")
    let pg_idxs = pg_drv.query(
      "SELECT indexname FROM pg_indexes WHERE schemaname = 'public' AND tablename = $1",
      [@driver.SqlValue::Text(pg_tbl_name)],
    )
    assert_true(
      pg_idxs
      .iter()
      .any(fn(r) {
        match r.get_at(0) {
          Some(@driver.SqlValue::Text(n)) => n == pg_gin_idx
          _ => false
        }
      }),
    )
    assert_true(
      pg_idxs
      .iter()
      .any(fn(r) {
        match r.get_at(0) {
          Some(@driver.SqlValue::Text(n)) => n == pg_hnsw_idx
          _ => false
        }
      }),
    )
  })
}
