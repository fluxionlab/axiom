///|
/// Axiom v2.1 vector distance virtual column projection (`include_distance_as`) and
/// PostgreSQL `pgvector` HNSW iterative scan (`HnswIterativeScan`) tests:
/// - `compile_find_sql` sequential `$1..$N` placeholder order & zero raw vector projection
/// - Negative controls: invalid/colliding/reserved alias, missing `OrderByExpr::Distance`,
///   `PageRequest::Keyset` rejection, SQLite `OrderBy::distance -> Unsupported` & safe ignore
/// - Real PostgreSQL (`127.0.0.1:55439`, `pgvector 0.8.6`, `native` + `js`):
///   exact Cosine/L2/InnerProduct distances, `NULL` vector handling,
///   `find`/`find_in_tx`/`find_one`/`find_one_in_tx`/`find_page(Offset, include_total=true/false)`,
///   HNSW 2% selectivity recall cliff (`Off` vs `RelaxedOrder` vs `StrictOrder`),
///   and non-tx short-transaction wrapping with zero connection-pool GUC pollution.

///|
priv struct VecSqlSpy {
  mut query_count : Int32
  mut execute_count : Int32
  mut tx_count : Int32
  sql_log : Array[String]
}

///|
fn VecSqlSpy::new() -> VecSqlSpy {
  { query_count: 0, execute_count: 0, tx_count: 0, sql_log: [], }
}

///|
fn VecSqlSpy::reset(self : VecSqlSpy) -> Unit {
  self.query_count = 0
  self.execute_count = 0
  self.tx_count = 0
  self.sql_log.clear()
}

///|
priv struct VecCountingDriver {
  inner : &@driver.DatabaseDriver
  spy : VecSqlSpy
}

///|
fn VecCountingDriver::wrap(
  inner : &@driver.DatabaseDriver,
) -> VecCountingDriver {
  { inner, spy: VecSqlSpy::new(), }
}

///|
impl @driver.DatabaseDriver for VecCountingDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for VecCountingDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for VecCountingDriver with fn query(
  self,
  sql,
  params,
) {
  self.spy.query_count = self.spy.query_count + 1
  self.spy.sql_log.push(sql)
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for VecCountingDriver with fn execute(
  self,
  sql,
  params,
) {
  self.spy.execute_count = self.spy.execute_count + 1
  self.spy.sql_log.push(sql)
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for VecCountingDriver with fn begin_transaction(
  self,
  isolation,
) {
  self.spy.tx_count = self.spy.tx_count + 1
  self.inner.begin_transaction(isolation)
}

///|
impl @driver.DatabaseDriver for VecCountingDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for VecCountingDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for VecCountingDriver with fn close(self) {
  self.inner.close()
}

///|
impl @driver.DatabaseDriver for VecCountingDriver with fn try_acquire_advisory_lock(
  self,
  lock_key,
) {
  self.inner.try_acquire_advisory_lock(lock_key)
}

///|
fn vec_abs(x : Double) -> Double {
  if x < 0.0 {
    -x
  } else {
    x
  }
}

///|
fn build_vec_test_schema() -> @core.Schema raise {
  let vec3_desc = @core.CustomPropertyTypeDesc::new(
    "pgvector3",
    sqlite_type="TEXT",
    postgres_type="vector(3)",
  )
  let doc = @core.Entity::new("VecDoc", properties=[
    @core.Property::string("title"),
    @core.Property::string("tag"),
    @core.Property::custom("embedding", vec3_desc, nullable=true),
  ])
  let hnsw_item = @core.Entity::new(
    "HnswItem",
    properties=[
      @core.Property::string("tag"),
      @core.Property::custom("embedding", vec3_desc),
    ],
    indexes=[
      @core.IndexSpec::new(
        "idx_hnsw_item_emb",
        ["embedding"],
        index_method=@core.IndexMethod::Hnsw(
          metric=@core.VectorMetric::Cosine,
          m=8,
          ef_construction=32,
        ),
        skip_if_unsupported=true,
      ),
    ],
  )
  @core.Schema::new(entities=[doc, hnsw_item], custom_property_types=[vec3_desc])
}

///|
async test "v2.1 vector distance: compile_find_sql projection, alias/order negative controls, and SQLite contract" {
  let schema = build_vec_test_schema()

  // 1. PostgreSQL SQL compilation: sequential $1..$3, zero raw vector column projected
  let pg_storage = @storage.ERStorage::new(schema, @driver.Dialect::Postgres)
  let (sql_cos, params_cos) = pg_storage.compile_find_sql(
    "VecDoc",
    match_exp=@storage.MatchExp::Eq("tag", @driver.SqlValue::Text("rare")),
    query=@storage.AttributeQuery::Fields(["id", "title"]),
    modifier=Some(
      @storage.Modifier::new(
        order_by=[
          @storage.OrderBy::distance(
            "embedding",
            [1.0, 0.0, 0.0],
            metric=@storage.DistanceMetric::Cosine,
          ),
        ],
        limit=Some(10),
      ),
    ),
    include_distance_as=Some("dist"),
    iterative_scan=Some(@storage.HnswIterativeScan::RelaxedOrder),
  )
  assert_true(
    sql_cos.contains("(\"t0\".\"embedding\" <=> $1::vector) AS \"dist\""),
  )
  assert_true(!sql_cos.contains("\"t0\".\"embedding\" AS \"embedding\""))
  assert_true(sql_cos.contains("\"t0\".\"tag\" = $2"))
  assert_true(
    sql_cos.contains("ORDER BY (\"t0\".\"embedding\" <=> $3::vector)"),
  )
  assert_eq(params_cos.length(), 3)
  assert_eq(params_cos[0], @driver.SqlValue::Text("[1,0,0]"))
  assert_eq(params_cos[1], @driver.SqlValue::Text("rare"))
  assert_eq(params_cos[2], @driver.SqlValue::Text("[1,0,0]"))

  let (sql_l2, params_l2) = pg_storage.compile_find_sql(
    "VecDoc",
    query=@storage.AttributeQuery::Fields(["id"]),
    modifier=Some(
      @storage.Modifier::new(order_by=[
        @storage.OrderBy::distance(
          "embedding",
          [0.0, 1.0, 0.0],
          metric=@storage.DistanceMetric::L2,
        ),
      ]),
    ),
    include_distance_as=Some("l2_dist"),
  )
  assert_true(
    sql_l2.contains("(\"t0\".\"embedding\" <-> $1::vector) AS \"l2_dist\""),
  )
  assert_true(sql_l2.contains("ORDER BY (\"t0\".\"embedding\" <-> $2::vector)"))
  assert_eq(params_l2.length(), 2)

  let (sql_ip, params_ip) = pg_storage.compile_find_sql(
    "VecDoc",
    query=@storage.AttributeQuery::Fields(["id"]),
    modifier=Some(
      @storage.Modifier::new(order_by=[
        @storage.OrderBy::distance(
          "embedding",
          [0.0, 0.0, 1.0],
          metric=@storage.DistanceMetric::InnerProduct,
        ),
      ]),
    ),
    include_distance_as=Some("ip_dist"),
  )
  assert_true(
    sql_ip.contains("(\"t0\".\"embedding\" <#> $1::vector) AS \"ip_dist\""),
  )
  assert_true(sql_ip.contains("ORDER BY (\"t0\".\"embedding\" <#> $2::vector)"))
  assert_eq(params_ip.length(), 2)

  // 2. Negative controls on alias validity, conflict, and missing OrderByExpr::Distance
  let invalid_aliases = [
    "", "bad-alias", "id", "title", "__axiom_total_count", "__axiom_ck_0",
  ]
  for bad in invalid_aliases {
    let mut got_invalid = false
    try {
      let _ = pg_storage.compile_find_sql(
        "VecDoc",
        modifier=Some(
          @storage.Modifier::new(order_by=[
            @storage.OrderBy::distance("embedding", [1.0, 0.0, 0.0]),
          ]),
        ),
        include_distance_as=Some(bad),
      )
    } catch {
      @storage.StorageError::InvalidQuery(_) => got_invalid = true
      _ => ()
    }
    assert_true(got_invalid)
  }

  let mut got_missing_dist = false
  try {
    let _ = pg_storage.compile_find_sql(
      "VecDoc",
      modifier=Some(
        @storage.Modifier::new(order_by=[@storage.OrderBy::asc("title")]),
      ),
      include_distance_as=Some("dist"),
    )
  } catch {
    @storage.StorageError::InvalidQuery(_) => got_missing_dist = true
    _ => ()
  }
  assert_true(got_missing_dist)

  // 3. SQLite runtime contract:
  //    - iterative_scan is safely ignored when no OrderBy::distance is present
  //    - OrderBy::distance still raises StorageError::Unsupported (with or without include_distance_as)
  //    - PageRequest::Keyset with OrderBy::distance or include_distance_as raises InvalidQuery
  let sqlite_drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let sqlite_storage = @storage.ERStorage::new(schema, @driver.Dialect::Sqlite)
  sqlite_storage.setup(sqlite_drv)
  let evs : Array[@storage.RecordMutationEvent] = []
  let _ = sqlite_storage.create(
    @kernel.Cap::mint(),
    sqlite_drv,
    "VecDoc",
    Map([
      ("id", @driver.SqlValue::Text("d1")),
      ("title", @driver.SqlValue::Text("Alpha")),
      ("tag", @driver.SqlValue::Text("t")),
      ("embedding", @driver.SqlValue::Text("[1,0,0]")),
    ]),
    evs,
  )

  let sq_rows = sqlite_storage.find(
    sqlite_drv,
    "VecDoc",
    query=@storage.AttributeQuery::Fields(["id", "title"]),
    iterative_scan=Some(@storage.HnswIterativeScan::RelaxedOrder),
  )
  assert_eq(sq_rows.length(), 1)
  assert_eq(sq_rows[0].get("title"), Some(@driver.SqlValue::Text("Alpha")))

  let sq_one = sqlite_storage.find_one(
    sqlite_drv,
    "VecDoc",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("d1")),
    iterative_scan=Some(@storage.HnswIterativeScan::StrictOrder),
  )
  assert_true(sq_one is Some(_))

  let sq_page = sqlite_storage.find_page(
    sqlite_drv,
    "VecDoc",
    order_by=[@storage.OrderBy::asc("title")],
    page=@storage.PageRequest::Offset(limit=10, offset=0),
    include_total=true,
    iterative_scan=Some(@storage.HnswIterativeScan::RelaxedOrder),
  )
  assert_eq(sq_page.items.length(), 1)
  assert_eq(sq_page.total_count, Some(1L))

  let mut sq_find_unsupported = false
  try {
    let _ = sqlite_storage.find(
      sqlite_drv,
      "VecDoc",
      modifier=Some(
        @storage.Modifier::new(order_by=[
          @storage.OrderBy::distance("embedding", [1.0, 0.0, 0.0]),
        ]),
      ),
      include_distance_as=Some("dist"),
      iterative_scan=Some(@storage.HnswIterativeScan::RelaxedOrder),
    )
  } catch {
    @storage.StorageError::Unsupported(_) => sq_find_unsupported = true
    _ => ()
  }
  assert_true(sq_find_unsupported)

  let mut sq_page_unsupported = false
  try {
    let _ = sqlite_storage.find_page(
      sqlite_drv,
      "VecDoc",
      order_by=[@storage.OrderBy::distance("embedding", [1.0, 0.0, 0.0])],
      page=@storage.PageRequest::Offset(limit=5, offset=0),
      include_total=true,
      include_distance_as=Some("dist"),
    )
  } catch {
    @storage.StorageError::Unsupported(_) => sq_page_unsupported = true
    _ => ()
  }
  assert_true(sq_page_unsupported)

  let mut sq_keyset_invalid = false
  try {
    let _ = sqlite_storage.find_page(
      sqlite_drv,
      "VecDoc",
      order_by=[@storage.OrderBy::asc("title")],
      page=@storage.PageRequest::Keyset(limit=5, cursor=None),
      include_distance_as=Some("dist"),
    )
  } catch {
    @storage.StorageError::InvalidQuery(_) => sq_keyset_invalid = true
    _ => ()
  }
  assert_true(sq_keyset_invalid)
  sqlite_drv.close()
}

///|
async test "v2.1 pgvector real PostgreSQL: include_distance_as exactness, NULL vector, find_page(Offset + include_total), and HNSW iterative_scan recall" {
  let schema = build_vec_test_schema()
  let _ : Unit = @driver.with_isolated_pg_db("v21_vec_dist_iter", async fn(
    pg_drv,
  ) {
    let drv : &@driver.DatabaseDriver = pg_drv
    let _ = drv.execute("CREATE EXTENSION IF NOT EXISTS vector", [])
    let storage = @storage.ERStorage::new(schema, @driver.Dialect::Postgres)
    storage.setup(drv)
    let evs : Array[@storage.RecordMutationEvent] = []

    // --- Part A: Exact distance projection (Cosine, L2, InnerProduct), zero raw vector returned, NULL vector, find_page(Offset, include_total) ---
    let docs : Array[(String, String, @driver.SqlValue)] = [
      ("d1", "ExactMatch", @driver.SqlValue::Text("[1,0,0]")),
      ("d2", "AngleCos06", @driver.SqlValue::Text("[0.6,0.8,0]")),
      ("d3", "Orthogonal", @driver.SqlValue::Text("[0,1,0]")),
      ("d4", "MissingVec", @driver.SqlValue::Null),
    ]
    for d in docs {
      let _ = storage.create(
        @kernel.Cap::mint(),
        drv,
        "VecDoc",
        Map([
          ("id", @driver.SqlValue::Text(d.0)),
          ("title", @driver.SqlValue::Text(d.1)),
          ("tag", @driver.SqlValue::Text("suite")),
          ("embedding", d.2),
        ]),
        evs,
      )
    }

    // 1. ERStorage::find with Fields(["id", "title"]) — zero raw embedding column returned
    let cos_rows = storage.find(
      drv,
      "VecDoc",
      query=@storage.AttributeQuery::Fields(["id", "title"]),
      modifier=Some(
        @storage.Modifier::new(order_by=[
          @storage.OrderBy::distance(
            "embedding",
            [1.0, 0.0, 0.0],
            metric=@storage.DistanceMetric::Cosine,
          ),
        ]),
      ),
      include_distance_as=Some("dist"),
    )
    assert_eq(cos_rows.length(), 4)
    assert_eq(cos_rows[0].id(), Some("d1"))
    assert_eq(cos_rows[1].id(), Some("d2"))
    assert_eq(cos_rows[2].id(), Some("d3"))
    assert_eq(cos_rows[3].id(), Some("d4"))
    for r in cos_rows {
      assert_true(r.get("embedding") is None)
    }
    match cos_rows[0].get("dist") {
      Some(@driver.SqlValue::Float(v)) =>
        assert_true(vec_abs(v - 0.0) < 0.000001)
      _ => fail("expected Float(0.0) for d1 cosine dist")
    }
    match cos_rows[1].get("dist") {
      Some(@driver.SqlValue::Float(v)) =>
        assert_true(vec_abs(v - 0.4) < 0.000001)
      _ => fail("expected Float(0.4) for d2 cosine dist")
    }
    match cos_rows[2].get("dist") {
      Some(@driver.SqlValue::Float(v)) =>
        assert_true(vec_abs(v - 1.0) < 0.000001)
      _ => fail("expected Float(1.0) for d3 cosine dist")
    }
    assert_eq(cos_rows[3].get("dist"), Some(@driver.SqlValue::Null))

    // 2. L2 and InnerProduct distance exactness via find & find_one
    let l2_rows = storage.find(
      drv,
      "VecDoc",
      match_exp=@storage.MatchExp::Eq("id", @driver.SqlValue::Text("d2")),
      query=@storage.AttributeQuery::Fields(["id"]),
      modifier=Some(
        @storage.Modifier::new(order_by=[
          @storage.OrderBy::distance(
            "embedding",
            [1.0, 0.0, 0.0],
            metric=@storage.DistanceMetric::L2,
          ),
        ]),
      ),
      include_distance_as=Some("l2_score"),
    )
    assert_eq(l2_rows.length(), 1)
    assert_true(l2_rows[0].get("embedding") is None)
    match l2_rows[0].get("l2_score") {
      Some(@driver.SqlValue::Float(v)) =>
        // sqrt((0.6 - 1.0)^2 + 0.8^2) = sqrt(0.8) ~= 0.894427191
        assert_true(vec_abs(v - 0.8944271909999159) < 0.00001)
      _ => fail("expected Float L2 distance")
    }

    let ip_one = storage.find_one(
      drv,
      "VecDoc",
      @storage.MatchExp::Eq("tag", @driver.SqlValue::Text("suite")),
      query=@storage.AttributeQuery::Fields(["id", "title"]),
      modifier=Some(
        @storage.Modifier::new(order_by=[
          @storage.OrderBy::distance(
            "embedding",
            [1.0, 0.0, 0.0],
            metric=@storage.DistanceMetric::InnerProduct,
          ),
        ]),
      ),
      include_distance_as=Some("ip_dist"),
    )
    match ip_one {
      Some(rec) => {
        assert_eq(rec.id(), Some("d1"))
        assert_true(rec.get("embedding") is None)
        match rec.get("ip_dist") {
          Some(@driver.SqlValue::Float(v)) =>
            assert_true(vec_abs(v - -1.0) < 0.000001)
          _ => fail("expected Float(-1.0) IP dist")
        }
      }
      None => fail("expected find_one result")
    }

    // 3. find_page(PageRequest::Offset, include_total=true & false, limit=0) — verifies virtual distance and total_count column offset alignment
    let page1 = storage.find_page(
      drv,
      "VecDoc",
      query=@storage.AttributeQuery::Fields(["id", "title"]),
      order_by=[
        @storage.OrderBy::distance(
          "embedding",
          [1.0, 0.0, 0.0],
          metric=@storage.DistanceMetric::Cosine,
        ),
      ],
      page=@storage.PageRequest::Offset(limit=2, offset=0),
      include_total=true,
      include_distance_as=Some("dist"),
    )
    assert_eq(page1.total_count, Some(4L))
    assert_eq(page1.has_more, true)
    assert_eq(page1.items.length(), 2)
    assert_eq(page1.items[0].id(), Some("d1"))
    assert_eq(page1.items[1].id(), Some("d2"))
    assert_true(page1.items[0].get("embedding") is None)
    match page1.items[1].get("dist") {
      Some(@driver.SqlValue::Float(v)) =>
        assert_true(vec_abs(v - 0.4) < 0.000001)
      _ => fail("expected Float(0.4) in page1")
    }

    let page2 = storage.find_page(
      drv,
      "VecDoc",
      query=@storage.AttributeQuery::Fields(["id", "title"]),
      order_by=[
        @storage.OrderBy::distance(
          "embedding",
          [1.0, 0.0, 0.0],
          metric=@storage.DistanceMetric::Cosine,
        ),
      ],
      page=@storage.PageRequest::Offset(limit=2, offset=2),
      include_total=true,
      include_distance_as=Some("dist"),
    )
    assert_eq(page2.total_count, Some(4L))
    assert_eq(page2.has_more, false)
    assert_eq(page2.items.length(), 2)
    assert_eq(page2.items[0].id(), Some("d3"))
    assert_eq(page2.items[1].id(), Some("d4"))
    match page2.items[0].get("dist") {
      Some(@driver.SqlValue::Float(v)) =>
        assert_true(vec_abs(v - 1.0) < 0.000001)
      _ => fail("expected Float(1.0) in page2")
    }
    assert_eq(page2.items[1].get("dist"), Some(@driver.SqlValue::Null))

    let page_no_total = storage.find_page(
      drv,
      "VecDoc",
      query=@storage.AttributeQuery::Fields(["id"]),
      order_by=[
        @storage.OrderBy::distance(
          "embedding",
          [1.0, 0.0, 0.0],
          metric=@storage.DistanceMetric::Cosine,
        ),
      ],
      page=@storage.PageRequest::Offset(limit=2, offset=0),
      include_total=false,
      include_distance_as=Some("dist"),
    )
    assert_eq(page_no_total.total_count, None)
    assert_eq(page_no_total.has_more, true)
    assert_eq(page_no_total.items.length(), 2)
    match page_no_total.items[0].get("dist") {
      Some(@driver.SqlValue::Float(v)) =>
        assert_true(vec_abs(v - 0.0) < 0.000001)
      _ => fail("expected Float(0.0) in page_no_total")
    }

    let page_zero = storage.find_page(
      drv,
      "VecDoc",
      order_by=[
        @storage.OrderBy::distance(
          "embedding",
          [1.0, 0.0, 0.0],
          metric=@storage.DistanceMetric::Cosine,
        ),
      ],
      page=@storage.PageRequest::Offset(limit=0, offset=0),
      include_total=true,
      include_distance_as=Some("dist"),
    )
    assert_eq(page_zero.total_count, Some(4L))
    assert_eq(page_zero.items.length(), 0)
    assert_eq(page_zero.has_more, true)

    // Keyset negative control with OrderBy::distance + include_distance_as on PG
    let mut pg_keyset_invalid = false
    try {
      let _ = storage.find_page(
        drv,
        "VecDoc",
        order_by=[
          @storage.OrderBy::distance(
            "embedding",
            [1.0, 0.0, 0.0],
            metric=@storage.DistanceMetric::Cosine,
          ),
        ],
        page=@storage.PageRequest::Keyset(limit=2, cursor=None),
        include_distance_as=Some("dist"),
      )
    } catch {
      @storage.StorageError::InvalidQuery(_) => pg_keyset_invalid = true
      _ => ()
    }
    assert_true(pg_keyset_invalid)

    // --- Part B: HNSW 2% selectivity recall cliff (Off vs RelaxedOrder vs StrictOrder) + zero pool GUC pollution ---
    let batch_rows : Array[Map[String, @driver.SqlValue]] = []
    for i = 0; i < 490; i = i + 1 {
      let eps = (i + 1).to_double() * 0.0001
      let vec_str = "[1," + eps.to_string() + ",0]"
      batch_rows.push(
        Map([
          ("id", @driver.SqlValue::Text("c_" + i.to_string())),
          ("tag", @driver.SqlValue::Text("common")),
          ("embedding", @driver.SqlValue::Text(vec_str)),
        ]),
      )
    }
    for i = 0; i < 10; i = i + 1 {
      let eps = (i + 1).to_double() * 0.01
      let vec_str = "[" + eps.to_string() + ",1,0]"
      batch_rows.push(
        Map([
          ("id", @driver.SqlValue::Text("r_" + i.to_string())),
          ("tag", @driver.SqlValue::Text("rare")),
          ("embedding", @driver.SqlValue::Text(vec_str)),
        ]),
      )
    }
    let _ = storage.create_batch(
      @kernel.Cap::mint(),
      drv,
      "HnswItem",
      batch_rows,
      evs,
    )
    let _ = drv.execute("ANALYZE \"HnswItem\"", [])

    // Inside a tx with enable_seqscan=off & hnsw.ef_search=10: reproduce recall cliff with Off, restore 10/10 with RelaxedOrder & StrictOrder
    let (cnt_off, cnt_relaxed, cnt_strict, page_total_relaxed) : (
      Int32,
      Int32,
      Int32,
      Int64?,
    ) = @driver.with_transaction(@kernel.Cap::mint(), drv, async fn(tx) {
      let _ = tx.execute("SET LOCAL enable_seqscan = off", [])
      let _ = tx.execute("SET LOCAL hnsw.ef_search = 10", [])

      let res_off = storage.find_in_tx(
        tx,
        "HnswItem",
        match_exp=@storage.MatchExp::Eq("tag", @driver.SqlValue::Text("rare")),
        query=@storage.AttributeQuery::Fields(["id", "tag"]),
        modifier=Some(
          @storage.Modifier::new(
            order_by=[
              @storage.OrderBy::distance(
                "embedding",
                [1.0, 0.0, 0.0],
                metric=@storage.DistanceMetric::Cosine,
              ),
            ],
            limit=Some(10),
          ),
        ),
        include_distance_as=Some("dist"),
        iterative_scan=Some(@storage.HnswIterativeScan::Off),
      )

      let res_relaxed = storage.find_in_tx(
        tx,
        "HnswItem",
        match_exp=@storage.MatchExp::Eq("tag", @driver.SqlValue::Text("rare")),
        query=@storage.AttributeQuery::Fields(["id", "tag"]),
        modifier=Some(
          @storage.Modifier::new(
            order_by=[
              @storage.OrderBy::distance(
                "embedding",
                [1.0, 0.0, 0.0],
                metric=@storage.DistanceMetric::Cosine,
              ),
            ],
            limit=Some(10),
          ),
        ),
        include_distance_as=Some("dist"),
        iterative_scan=Some(@storage.HnswIterativeScan::RelaxedOrder),
      )
      for r in res_relaxed {
        assert_eq(r.get("tag"), Some(@driver.SqlValue::Text("rare")))
        assert_true(r.get("embedding") is None)
        assert_true(r.get("dist") is Some(@driver.SqlValue::Float(_)))
      }

      let res_strict = storage.find_in_tx(
        tx,
        "HnswItem",
        match_exp=@storage.MatchExp::Eq("tag", @driver.SqlValue::Text("rare")),
        query=@storage.AttributeQuery::Fields(["id", "tag"]),
        modifier=Some(
          @storage.Modifier::new(
            order_by=[
              @storage.OrderBy::distance(
                "embedding",
                [1.0, 0.0, 0.0],
                metric=@storage.DistanceMetric::Cosine,
              ),
            ],
            limit=Some(10),
          ),
        ),
        include_distance_as=Some("dist"),
        iterative_scan=Some(@storage.HnswIterativeScan::StrictOrder),
      )
      // Verify strict non-decreasing distance order
      let mut prev_dist = -1.0
      for r in res_strict {
        assert_true(r.get("embedding") is None)
        match r.get("dist") {
          Some(@driver.SqlValue::Float(d)) => {
            assert_true(d + 0.000001 >= prev_dist)
            prev_dist = d
          }
          _ => fail("expected Float dist in strict_order")
        }
      }

      let paged_relaxed = storage.find_page_in_tx(
        tx,
        "HnswItem",
        match_exp=@storage.MatchExp::Eq("tag", @driver.SqlValue::Text("rare")),
        query=@storage.AttributeQuery::Fields(["id", "tag"]),
        order_by=[
          @storage.OrderBy::distance(
            "embedding",
            [1.0, 0.0, 0.0],
            metric=@storage.DistanceMetric::Cosine,
          ),
        ],
        page=@storage.PageRequest::Offset(limit=5, offset=0),
        include_total=true,
        include_distance_as=Some("dist"),
        iterative_scan=Some(@storage.HnswIterativeScan::RelaxedOrder),
      )
      assert_eq(paged_relaxed.items.length(), 5)
      assert_eq(paged_relaxed.has_more, true)
      (
        res_off.length(),
        res_relaxed.length(),
        res_strict.length(),
        paged_relaxed.total_count,
      )
    })
    assert_true(cnt_off < 10)
    assert_eq(cnt_relaxed, 10)
    assert_eq(cnt_strict, 10)
    assert_eq(page_total_relaxed, Some(10L))

    // Non-tx ERStorage::find & find_page with iterative_scan wrap in short tx and leave zero GUC pollution
    let spy_drv = VecCountingDriver::wrap(drv)
    let non_tx_rows = storage.find(
      spy_drv,
      "HnswItem",
      match_exp=@storage.MatchExp::Eq("tag", @driver.SqlValue::Text("rare")),
      query=@storage.AttributeQuery::Fields(["id"]),
      modifier=Some(
        @storage.Modifier::new(
          order_by=[
            @storage.OrderBy::distance(
              "embedding",
              [1.0, 0.0, 0.0],
              metric=@storage.DistanceMetric::Cosine,
            ),
          ],
          limit=Some(10),
        ),
      ),
      include_distance_as=Some("dist"),
      iterative_scan=Some(@storage.HnswIterativeScan::RelaxedOrder),
    )
    assert_eq(non_tx_rows.length(), 10)
    assert_eq(spy_drv.spy.tx_count, 1)

    spy_drv.spy.reset()
    let non_tx_page = storage.find_page(
      spy_drv,
      "HnswItem",
      match_exp=@storage.MatchExp::Eq("tag", @driver.SqlValue::Text("rare")),
      query=@storage.AttributeQuery::Fields(["id"]),
      order_by=[
        @storage.OrderBy::distance(
          "embedding",
          [1.0, 0.0, 0.0],
          metric=@storage.DistanceMetric::Cosine,
        ),
      ],
      page=@storage.PageRequest::Offset(limit=5, offset=0),
      include_total=true,
      include_distance_as=Some("dist"),
      iterative_scan=Some(@storage.HnswIterativeScan::StrictOrder),
    )
    assert_eq(non_tx_page.items.length(), 5)
    assert_eq(non_tx_page.total_count, Some(10L))
    assert_eq(spy_drv.spy.tx_count, 1)

    // Verify session GUC on connection pool remains 'off' (zero connection-pool leakage)
    let guc_rows = drv.query("SHOW hnsw.iterative_scan", [])
    assert_eq(guc_rows.length(), 1)
    assert_eq(guc_rows[0].values[0], @driver.SqlValue::Text("off"))
  })
}
