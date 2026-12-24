///|
/// Axiom v2.1 runtime tests for:
/// - Vector distance projection & iterative scan (`GetQueryOptions.include_distance_as` + `iterative_scan`, `Controller::find_records`/
///   `find_one`/`find_page`/`dispatch`, `DataPolicy.attribute_query` omitting `id` and vector column,
///   `TransactionalAudit` `capture_ids` preservation without leaking `id` or stripping distance,
///   `@secret`/`@secretPii` vector column distance rejection, and SQLite negative controls)
/// - Batch `KeyEquiJoin` lookup hydration (`Controller::hydrate_lookups` + all 6 `RecordReader` runtime contexts
///   `ConditionCheckContext` / `ActionWriteContext` / `AfterDispatchContext` /
///   `BusinessTransactionScope` / `PostCommitContext` / `SideEffectContext` +
///   Pass 4 `@secret`/`@secretPii` automatic redaction + `CountingDriver` constant $K = 3$ SQL count
///   on both SQLite and real PostgreSQL `127.0.0.1:55439`).

///|
priv struct RtHydrateSqlCounter {
  mut query_count : Int32
  mut execute_count : Int32
}

///|
fn RtHydrateSqlCounter::new() -> RtHydrateSqlCounter {
  { query_count: 0, execute_count: 0, }
}

///|
fn RtHydrateSqlCounter::reset(self : RtHydrateSqlCounter) -> Unit {
  self.query_count = 0
  self.execute_count = 0
}

///|
priv struct RtCountingDriver {
  inner : &@driver.DatabaseDriver
  counter : RtHydrateSqlCounter
}

///|
fn RtCountingDriver::wrap(inner : &@driver.DatabaseDriver) -> RtCountingDriver {
  { inner, counter: RtHydrateSqlCounter::new(), }
}

///|
impl @driver.DatabaseDriver for RtCountingDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for RtCountingDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for RtCountingDriver with fn query(
  self,
  sql,
  params,
) {
  self.counter.query_count = self.counter.query_count + 1
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for RtCountingDriver with fn execute(
  self,
  sql,
  params,
) {
  self.counter.execute_count = self.counter.execute_count + 1
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for RtCountingDriver with fn begin_transaction(
  self,
  isolation,
) {
  self.inner.begin_transaction(isolation)
}

///|
impl @driver.DatabaseDriver for RtCountingDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for RtCountingDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for RtCountingDriver with fn close(self) {
  self.inner.close()
}

///|
impl @driver.DatabaseDriver for RtCountingDriver with fn try_acquire_advisory_lock(
  self,
  lock_key,
) {
  self.inner.try_acquire_advisory_lock(lock_key)
}

///|
fn rt_vec_abs(x : Double) -> Double {
  if x < 0.0 {
    -x
  } else {
    x
  }
}

///|
fn build_rt_vector_schema() -> @core.Schema raise {
  let vec3 = @core.CustomPropertyTypeDesc::new(
    "rt_vec3",
    sqlite_type="TEXT",
    postgres_type="vector(3)",
  )
  let article = @core.Entity::new("RtVecArticle", properties=[
    @core.Property::string("owner_id"),
    @core.Property::string("title"),
    @core.Property::string("tag"),
    @core.Property::string(
      "api_secret",
      sensitivity=@core.FieldSensitivity::Secret,
    ),
    @core.Property::custom("embedding", vec3, nullable=true),
    @core.Property::custom(
      "secret_embedding",
      vec3,
      nullable=true,
      sensitivity=@core.FieldSensitivity::Secret,
    ),
    @core.Property::custom(
      "pii_embedding",
      vec3,
      nullable=true,
      sensitivity=@core.FieldSensitivity::SecretPii(
        subject_kind="User",
        subject_key_path="owner_id",
      ),
    ),
  ])

  let search_ro = @core.Interaction::new(
    name="search_articles_ro",
    action=@core.Action::new("search_articles_ro", kind=@core.ActionKind::Get),
    data=Some(
      @core.Data::new(
        "RtVecArticle",
        policy=Some(@core.DataPolicy::new(attribute_query=["title"])),
      ),
    ),
    visibility=@core.InteractionVisibility::Public,
  )

  let search_audited = @core.Interaction::new(
    name="search_articles_audited",
    action=@core.Action::new(
      "search_articles_audited",
      kind=@core.ActionKind::Get,
    ),
    data=Some(
      @core.Data::new(
        "RtVecArticle",
        policy=Some(@core.DataPolicy::new(attribute_query=["title"])),
      ),
    ),
    visibility=@core.InteractionVisibility::Public,
    persistence=@core.EventPersistence::TransactionalAudit(
      capture_result_ids=true,
      retention_ttl_ms=None,
    ),
  )

  @core.Schema::new(
    entities=[article],
    interactions=[search_ro, search_audited],
    custom_property_types=[vec3],
  )
}

///|
async test "v2.1 runtime vector distance: real PG GetQueryOptions include_distance_as + DataPolicy.attribute_query + TransactionalAudit + @secret vector guard + SQLite contract" {
  let schema = build_rt_vector_schema()

  // 1. SQLite runtime contract: iterative_scan safely ignored when no OrderBy::distance;
  //    OrderBy::distance raises RuntimeError::Storage(Unsupported).
  let sq_drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let sq_ctrl = @runtime.Controller::new(schema, sq_drv, @kernel.Cap::mint())
  sq_ctrl.setup()
  let _ = sq_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "RtVecArticle",
      Map([
        ("id", @driver.SqlValue::Text("a1")),
        ("owner_id", @driver.SqlValue::Text("u1")),
        ("title", @driver.SqlValue::Text("Hello")),
        ("tag", @driver.SqlValue::Text("news")),
        ("api_secret", @driver.SqlValue::Text("top-secret")),
        ("embedding", @driver.SqlValue::Text("[1,0,0]")),
      ]),
    )

  let sq_find = sq_ctrl.find_records(
    "RtVecArticle",
    iterative_scan=Some(@storage.HnswIterativeScan::RelaxedOrder),
  )
  assert_eq(sq_find.length(), 1)
  let sq_page = sq_ctrl.find_page(
    "RtVecArticle",
    page=@storage.PageRequest::Offset(limit=5, offset=0),
    include_total=true,
    iterative_scan=Some(@storage.HnswIterativeScan::StrictOrder),
  )
  assert_eq(sq_page.total_count, Some(1L))
  let sq_get = sq_ctrl.dispatch(
    "search_articles_ro",
    @runtime.InteractionContext::new(user_id=Some("u1")),
    options=@runtime.DispatchOptions::new(
      query=Some(
        @runtime.GetQueryOptions::new(
          iterative_scan=Some(@storage.HnswIterativeScan::RelaxedOrder),
        ),
      ),
    ),
  )
  assert_eq(sq_get.data.length(), 1)
  assert_eq(sq_get.data[0].get("title"), Some(@driver.SqlValue::Text("Hello")))
  assert_true(sq_get.data[0].get("api_secret") is None)

  let mut sq_dist_unsupported = false
  try {
    let _ = sq_ctrl.dispatch(
      "search_articles_ro",
      @runtime.InteractionContext::new(user_id=Some("u1")),
      options=@runtime.DispatchOptions::new(
        query=Some(
          @runtime.GetQueryOptions::new(
            modifier=Some(
              @storage.Modifier::new(order_by=[
                @storage.OrderBy::distance("embedding", [1.0, 0.0, 0.0]),
              ]),
            ),
            include_distance_as=Some("dist"),
          ),
        ),
      ),
    )
  } catch {
    @runtime.RuntimeError::Storage(@storage.StorageError::Unsupported(_)) =>
      sq_dist_unsupported = true
    _ => ()
  }
  assert_true(sq_dist_unsupported)
  sq_drv.close()

  // 2. Real PostgreSQL (pgvector 0.8.6) runtime end-to-end verification (virtual distance column alignment & iterative scan)
  let _ : Unit = @driver.with_isolated_pg_db("v21_rt_vec_get", async fn(
    pg_drv,
  ) {
    let drv : &@driver.DatabaseDriver = pg_drv
    let _ = drv.execute("CREATE EXTENSION IF NOT EXISTS vector", [])
    let ctrl = @runtime.Controller::new(schema, drv, @kernel.Cap::mint())
    ctrl.setup()

    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "RtVecArticle",
        Map([
          ("id", @driver.SqlValue::Text("art1")),
          ("owner_id", @driver.SqlValue::Text("u1")),
          ("title", @driver.SqlValue::Text("Exact")),
          ("tag", @driver.SqlValue::Text("tech")),
          ("api_secret", @driver.SqlValue::Text("s1")),
          ("embedding", @driver.SqlValue::Text("[1,0,0]")),
          ("secret_embedding", @driver.SqlValue::Text("[1,0,0]")),
          ("pii_embedding", @driver.SqlValue::Text("[1,0,0]")),
        ]),
      )
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "RtVecArticle",
        Map([
          ("id", @driver.SqlValue::Text("art2")),
          ("owner_id", @driver.SqlValue::Text("u1")),
          ("title", @driver.SqlValue::Text("Near")),
          ("tag", @driver.SqlValue::Text("tech")),
          ("api_secret", @driver.SqlValue::Text("s2")),
          ("embedding", @driver.SqlValue::Text("[0.6,0.8,0]")),
          ("secret_embedding", @driver.SqlValue::Text("[0.6,0.8,0]")),
          ("pii_embedding", @driver.SqlValue::Text("[0.6,0.8,0]")),
        ]),
      )
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "RtVecArticle",
        Map([
          ("id", @driver.SqlValue::Text("art3")),
          ("owner_id", @driver.SqlValue::Text("u1")),
          ("title", @driver.SqlValue::Text("NoVec")),
          ("tag", @driver.SqlValue::Text("tech")),
          ("api_secret", @driver.SqlValue::Text("s3")),
          ("embedding", @driver.SqlValue::Null),
          ("secret_embedding", @driver.SqlValue::Null),
          ("pii_embedding", @driver.SqlValue::Null),
        ]),
      )

    // 2a. ReadOnlyQuery Get with DataPolicy.attribute_query = ["title"] (omits BOTH "id" and "embedding")
    let res_ro = ctrl.dispatch(
      "search_articles_ro",
      @runtime.InteractionContext::new(user_id=Some("u1")),
      options=@runtime.DispatchOptions::new(
        query=Some(
          @runtime.GetQueryOptions::new(
            modifier=Some(
              @storage.Modifier::new(
                order_by=[
                  @storage.OrderBy::distance(
                    "embedding",
                    [1.0, 0.0, 0.0],
                    metric=@storage.DistanceMetric::Cosine,
                  ),
                ],
                limit=Some(3),
              ),
            ),
            include_distance_as=Some("dist"),
            iterative_scan=Some(@storage.HnswIterativeScan::RelaxedOrder),
          ),
        ),
      ),
    )
    assert_eq(res_ro.data.length(), 3)
    assert_eq(
      res_ro.data[0].get("title"),
      Some(@driver.SqlValue::Text("Exact")),
    )
    assert_eq(res_ro.data[1].get("title"), Some(@driver.SqlValue::Text("Near")))
    assert_eq(
      res_ro.data[2].get("title"),
      Some(@driver.SqlValue::Text("NoVec")),
    )
    for rec in res_ro.data {
      assert_true(rec.get("id") is None)
      assert_true(rec.get("embedding") is None)
      assert_true(rec.get("api_secret") is None)
    }
    match res_ro.data[0].get("dist") {
      Some(@driver.SqlValue::Float(v)) =>
        assert_true(rt_vec_abs(v - 0.0) < 0.000001)
      _ => fail("expected Float(0.0) dist in ReadOnlyQuery Get")
    }
    match res_ro.data[1].get("dist") {
      Some(@driver.SqlValue::Float(v)) =>
        assert_true(rt_vec_abs(v - 0.4) < 0.000001)
      _ => fail("expected Float(0.4) dist in ReadOnlyQuery Get")
    }
    assert_eq(res_ro.data[2].get("dist"), Some(@driver.SqlValue::Null))

    // 2b. TransactionalAudit Get (capture_ids=true while DataPolicy omits "id" and "embedding"):
    //     Must keep "dist" intact while stripping internally injected "id" from visible response!
    let res_aud = ctrl.dispatch(
      "search_articles_audited",
      @runtime.InteractionContext::new(user_id=Some("u1")),
      options=@runtime.DispatchOptions::new(
        query=Some(
          @runtime.GetQueryOptions::new(
            modifier=Some(
              @storage.Modifier::new(
                order_by=[
                  @storage.OrderBy::distance(
                    "embedding",
                    [1.0, 0.0, 0.0],
                    metric=@storage.DistanceMetric::Cosine,
                  ),
                ],
                limit=Some(2),
              ),
            ),
            include_distance_as=Some("dist"),
            iterative_scan=Some(@storage.HnswIterativeScan::StrictOrder),
          ),
        ),
      ),
    )
    assert_eq(res_aud.data.length(), 2)
    assert_eq(
      res_aud.data[0].get("title"),
      Some(@driver.SqlValue::Text("Exact")),
    )
    assert_true(res_aud.data[0].get("id") is None)
    assert_true(res_aud.data[0].get("embedding") is None)
    match res_aud.data[1].get("dist") {
      Some(@driver.SqlValue::Float(v)) =>
        assert_true(rt_vec_abs(v - 0.4) < 0.000001)
      _ => fail("expected Float(0.4) dist preserved under TransactionalAudit")
    }
    let aud_ev = ctrl.find_one(
      "_InteractionEvent_",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(res_aud.event_id)),
    )
    match aud_ev {
      Some(ev_rec) =>
        assert_eq(
          ev_rec.get("result_ids_json"),
          Some(@driver.SqlValue::Text("[\"art1\",\"art2\"]")),
        )
      None =>
        fail("expected _InteractionEvent_ audit row for TransactionalAudit Get")
    }

    // 2c. @secret & @secretPii vector columns MUST be rejected with AdmissionDenied on Get distance queries
    let mut secret_denied = false
    try {
      let _ = ctrl.dispatch(
        "search_articles_ro",
        @runtime.InteractionContext::new(user_id=Some("u1")),
        options=@runtime.DispatchOptions::new(
          query=Some(
            @runtime.GetQueryOptions::new(
              modifier=Some(
                @storage.Modifier::new(order_by=[
                  @storage.OrderBy::distance("secret_embedding", [1.0, 0.0, 0.0]),
                ]),
              ),
              include_distance_as=Some("dist"),
            ),
          ),
        ),
      )
    } catch {
      @runtime.RuntimeError::AdmissionDenied(..) => secret_denied = true
      _ => ()
    }
    assert_true(secret_denied)

    let mut pii_denied = false
    try {
      let _ = ctrl.dispatch(
        "search_articles_ro",
        @runtime.InteractionContext::new(user_id=Some("u1")),
        options=@runtime.DispatchOptions::new(
          query=Some(
            @runtime.GetQueryOptions::new(
              modifier=Some(
                @storage.Modifier::new(order_by=[
                  @storage.OrderBy::distance("pii_embedding", [1.0, 0.0, 0.0]),
                ]),
              ),
            ),
          ),
        ),
      )
    } catch {
      @runtime.RuntimeError::AdmissionDenied(..) => pii_denied = true
      _ => ()
    }
    assert_true(pii_denied)

    // 2d. Controller::find_records / find_one / find_page(Offset, include_total=true)
    let ctrl_recs = ctrl.find_records(
      "RtVecArticle",
      query=@storage.AttributeQuery::Fields(["id", "title"]),
      modifier=Some(
        @storage.Modifier::new(order_by=[
          @storage.OrderBy::distance("embedding", [1.0, 0.0, 0.0]),
        ]),
      ),
      include_distance_as=Some("dist"),
      iterative_scan=Some(@storage.HnswIterativeScan::RelaxedOrder),
    )
    assert_eq(ctrl_recs.length(), 3)
    assert_eq(ctrl_recs[0].id(), Some("art1"))
    assert_true(ctrl_recs[0].get("embedding") is None)
    assert_true(ctrl_recs[0].get("dist") is Some(@driver.SqlValue::Float(_)))

    let ctrl_one = ctrl.find_one(
      "RtVecArticle",
      @storage.MatchExp::Eq("tag", @driver.SqlValue::Text("tech")),
      query=@storage.AttributeQuery::Fields(["id"]),
      modifier=Some(
        @storage.Modifier::new(order_by=[
          @storage.OrderBy::distance("embedding", [1.0, 0.0, 0.0]),
        ]),
      ),
      include_distance_as=Some("dist"),
      iterative_scan=Some(@storage.HnswIterativeScan::RelaxedOrder),
    )
    match ctrl_one {
      Some(r) => {
        assert_eq(r.id(), Some("art1"))
        assert_true(r.get("dist") is Some(@driver.SqlValue::Float(_)))
      }
      None => fail("expected Controller::find_one result")
    }

    let ctrl_page = ctrl.find_page(
      "RtVecArticle",
      query=@storage.AttributeQuery::Fields(["id", "title"]),
      order_by=[@storage.OrderBy::distance("embedding", [1.0, 0.0, 0.0])],
      page=@storage.PageRequest::Offset(limit=2, offset=0),
      include_total=true,
      include_distance_as=Some("dist"),
      iterative_scan=Some(@storage.HnswIterativeScan::StrictOrder),
    )
    assert_eq(ctrl_page.total_count, Some(3L))
    assert_eq(ctrl_page.has_more, true)
    assert_eq(ctrl_page.items.length(), 2)
    assert_eq(ctrl_page.items[0].id(), Some("art1"))
    assert_true(
      ctrl_page.items[1].get("dist") is Some(@driver.SqlValue::Float(_)),
    )
  })
}

///|
fn build_rt_hydrate_schema() -> @core.Schema raise {
  let order = @core.Entity::new("RtHydOrder", properties=[
    @core.Property::string("tenant_id"),
    @core.Property::string("cust_code", nullable=true),
    @core.Property::string("sku", nullable=true),
    @core.Property::string("region", nullable=true),
  ])
  let customer = @core.Entity::new("RtHydCustomer", properties=[
    @core.Property::string("tenant_id"),
    @core.Property::string("code"),
    @core.Property::string("display_name"),
    @core.Property::string(
      "api_secret",
      sensitivity=@core.FieldSensitivity::Secret,
    ),
    @core.Property::string(
      "national_id",
      sensitivity=@core.FieldSensitivity::SecretPii(
        subject_kind="Customer",
        subject_key_path="id",
      ),
    ),
  ])
  let sku = @core.Entity::new("RtHydSku", properties=[
    @core.Property::string("sku"),
    @core.Property::string("title"),
    @core.Property::boolean("active"),
    @core.Property::string(
      "internal_cost_secret",
      sensitivity=@core.FieldSensitivity::Secret,
    ),
  ])
  let active_sku = @core.Entity::filtered(
    "RtHydActiveSku",
    base_entity="RtHydSku",
    match_exp=@core.BoolExp::atom(
      "active",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )
  let note = @core.Entity::new("RtHydNote", properties=[
    @core.Property::string("tenant_id"),
    @core.Property::string("region"),
    @core.Property::int("seq"),
    @core.Property::string("body"),
    @core.Property::string(
      "auditor_secret",
      sensitivity=@core.FieldSensitivity::Secret,
    ),
  ])
  let touch_order = @core.Interaction::new(
    name="touch_hyd_order",
    action=@core.Action::new(
      "touch_hyd_order",
      kind=@core.ActionKind::Custom("touch_hyd_order"),
    ),
    conditions=Some(
      @core.Conditions::Single(
        @core.Condition::new(
          "check_lookup_cond",
          handler_name=Some("check_lookup_in_cond"),
        ),
      ),
    ),
    visibility=@core.InteractionVisibility::Protected,
  )
  let se_spec = @core.RecordMutationSideEffect::new(
    name="se_check_lookup",
    record_name="RtHydOrder",
    handler_name="se_check_lookup",
  )
  @core.Schema::new(
    entities=[order, customer, sku, active_sku, note],
    interactions=[touch_order],
    side_effects=[se_spec],
  )
}

///|
async fn run_rt_hydrate_suite(driver : &@driver.DatabaseDriver) -> Unit {
  let schema = build_rt_hydrate_schema()
  let counting_drv = RtCountingDriver::wrap(driver)
  let ctrl = @runtime.Controller::new(schema, counting_drv, @kernel.Cap::mint())
  let lookups_k3 : Array[@storage.EquiJoinLookupSpec] = [
    @storage.EquiJoinLookupSpec::new(
      alias_name="customer",
      target_entity="RtHydCustomer",
      join_pairs=[
        @core.KeyEquiJoinPair::new(
          host_property="tenant_id",
          source_property="tenant_id",
        ),
        @core.KeyEquiJoinPair::new(
          host_property="cust_code",
          source_property="code",
        ),
      ],
      // Deliberately request "*" including @secret & @secretPii to prove Pass 4 strips them!
      fields=["*"],
      many=false,
    ),
    @storage.EquiJoinLookupSpec::new(
      alias_name="active_sku",
      target_entity="RtHydActiveSku",
      join_pairs=[
        @core.KeyEquiJoinPair::new(host_property="sku", source_property="sku"),
      ],
      fields=["title", "internal_cost_secret"],
      many=false,
    ),
    @storage.EquiJoinLookupSpec::new(
      alias_name="notes",
      target_entity="RtHydNote",
      join_pairs=[
        @core.KeyEquiJoinPair::new(
          host_property="tenant_id",
          source_property="tenant_id",
        ),
        @core.KeyEquiJoinPair::new(
          host_property="region",
          source_property="region",
        ),
      ],
      fields=["*"],
      many=true,
      order_by=[@storage.OrderBy::desc("seq")],
    ),
  ]

  let verify_redacted = fn(recs : Array[@storage.Record]) -> Unit raise {
    assert_true(recs.length() > 0)
    match recs[0].relations.get("customer") {
      Some(@storage.HydratedRelation::One(Some(rr))) => {
        assert_eq(
          rr.fields.get("display_name"),
          Some(@driver.SqlValue::Text("Acme")),
        )
        assert_true(rr.fields.get("api_secret") is None)
        assert_true(rr.fields.get("national_id") is None)
      }
      _ => fail("expected hydrated customer with secrets stripped")
    }
    match recs[0].relations.get("active_sku") {
      Some(@storage.HydratedRelation::One(Some(rr))) => {
        assert_eq(
          rr.fields.get("title"),
          Some(@driver.SqlValue::Text("Pro Plan")),
        )
        assert_true(rr.fields.get("internal_cost_secret") is None)
      }
      _ =>
        fail("expected hydrated FilteredEntity active_sku with secret stripped")
    }
    match recs[0].relations.get("notes") {
      Some(@storage.HydratedRelation::Many(list)) => {
        assert_eq(list.length(), 1)
        assert_eq(
          list[0].fields.get("body"),
          Some(@driver.SqlValue::Text("Latest Note")),
        )
        assert_true(list[0].fields.get("auditor_secret") is None)
      }
      _ => fail("expected hydrated notes with auditor_secret stripped")
    }
  }

  let cond_ok : Ref[Bool] = { val: false, }
  let se_ok : Ref[Bool] = { val: false, }

  ctrl.register_condition("check_lookup_in_cond", async fn(ctx) {
    let base = ctx.find_records(
      "RtHydOrder",
      match_exp=@storage.MatchExp::Eq("id", @driver.SqlValue::Text("o00")),
    )
    let h = ctx.hydrate_lookups(base, lookups_k3)
    verify_redacted(h)
    cond_ok.val = true
    true
  })
  ctrl.register_side_effect_handler("se_check_lookup", async fn(ctx, ev) {
    if ev.record_id == "o_new" {
      let base = ctx.find_records(
        "RtHydOrder",
        match_exp=@storage.MatchExp::Eq("id", @driver.SqlValue::Text("o_new")),
      )
      let h = ctx.hydrate_lookups(base, lookups_k3)
      verify_redacted(h)
      se_ok.val = true
    }
    None
  })

  ctrl.setup()

  // Seed targets with @secret & @secretPii fields
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "RtHydCustomer",
      Map([
        ("id", @driver.SqlValue::Text("c1")),
        ("tenant_id", @driver.SqlValue::Text("t1")),
        ("code", @driver.SqlValue::Text("C1")),
        ("display_name", @driver.SqlValue::Text("Acme")),
        ("api_secret", @driver.SqlValue::Text("TOP_SECRET_API")),
        ("national_id", @driver.SqlValue::Text("SSN-999-9999")),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "RtHydSku",
      Map([
        ("id", @driver.SqlValue::Text("s1")),
        ("sku", @driver.SqlValue::Text("SKU-1")),
        ("title", @driver.SqlValue::Text("Pro Plan")),
        ("active", @driver.SqlValue::Bool(true)),
        ("internal_cost_secret", @driver.SqlValue::Text("COST-SECRET")),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "RtHydNote",
      Map([
        ("id", @driver.SqlValue::Text("n1")),
        ("tenant_id", @driver.SqlValue::Text("t1")),
        ("region", @driver.SqlValue::Text("us")),
        ("seq", @driver.SqlValue::Int(2L)),
        ("body", @driver.SqlValue::Text("Latest Note")),
        ("auditor_secret", @driver.SqlValue::Text("AUDIT-SECRET")),
      ]),
    )

  // Seed N = 20 orders
  for i = 0; i < 20; i = i + 1 {
    let oid = if i < 10 { "o0" + i.to_string() } else { "o" + i.to_string() }
    let _ = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "RtHydOrder",
        Map([
          ("id", @driver.SqlValue::Text(oid)),
          ("tenant_id", @driver.SqlValue::Text("t1")),
          ("cust_code", @driver.SqlValue::Text("C1")),
          ("sku", @driver.SqlValue::Text("SKU-1")),
          ("region", @driver.SqlValue::Text("us")),
        ]),
      )
  }

  // 1. Controller::hydrate_lookups on N = 20 records with K = 3 specs -> strictly 3 SQL queries!
  let orders = ctrl.find_records("RtHydOrder")
  assert_eq(orders.length(), 20)
  counting_drv.counter.reset()
  let hydrated = ctrl.hydrate_lookups(orders, lookups_k3)
  assert_eq(counting_drv.counter.query_count, 3)
  assert_eq(counting_drv.counter.execute_count, 0)
  assert_eq(hydrated.length(), 20)
  verify_redacted(hydrated)

  // 2. Verify all 6 runtime contexts (Condition, ActionWrite, AfterDispatch, PostCommit, SideEffect, BusinessTransactionScope)
  let action_ok : Ref[Bool] = { val: false, }
  let after_ok : Ref[Bool] = { val: false, }
  let post_ok : Ref[Bool] = { val: false, }
  ctrl.register_action("touch_hyd_order", async fn(ctx, _ic) {
    let base = ctx.find_records(
      "RtHydOrder",
      match_exp=@storage.MatchExp::Eq("id", @driver.SqlValue::Text("o00")),
    )
    let h = ctx.hydrate_lookups(base, lookups_k3)
    verify_redacted(h)
    let _ = ctx.create_fact(
      "RtHydOrder",
      Map([
        ("id", @driver.SqlValue::Text("o_new")),
        ("tenant_id", @driver.SqlValue::Text("t1")),
        ("cust_code", @driver.SqlValue::Text("C1")),
        ("sku", @driver.SqlValue::Text("SKU-1")),
        ("region", @driver.SqlValue::Text("us")),
      ]),
    )
    action_ok.val = true
  })
  ctrl.register_after_dispatch("touch_hyd_order", async fn(ctx) {
    let base = ctx.find_records(
      "RtHydOrder",
      match_exp=@storage.MatchExp::Eq("id", @driver.SqlValue::Text("o_new")),
    )
    let h = ctx.hydrate_lookups(base, lookups_k3)
    verify_redacted(h)
    after_ok.val = true
    Map([])
  })
  ctrl.register_post_commit("touch_hyd_order", async fn(ctx) {
    let base = ctx.find_records(
      "RtHydOrder",
      match_exp=@storage.MatchExp::Eq("id", @driver.SqlValue::Text("o_new")),
    )
    let h = ctx.hydrate_lookups(base, lookups_k3)
    verify_redacted(h)
    post_ok.val = true
    None
  })
  let _ = ctrl.dispatch(
    "touch_hyd_order",
    @runtime.InteractionContext::new(user_id=Some("u1")),
  )
  assert_true(cond_ok.val)
  assert_true(action_ok.val)
  assert_true(after_ok.val)
  assert_true(post_ok.val)
  assert_true(se_ok.val)

  // BusinessTransactionScope::hydrate_lookups
  let bt_res = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(),
    async fn(scope) {
      let base = scope.find_records(
        "RtHydOrder",
        match_exp=@storage.MatchExp::Eq("id", @driver.SqlValue::Text("o00")),
      )
      let h = scope.hydrate_lookups(base, lookups_k3)
      verify_redacted(h)
      h.length()
    },
  )
  assert_eq(bt_res.value, 1)
}

///|
async test "v2.1 runtime lookup hydration: SQLite Controller & 6 runtime contexts hydrate_lookups constant K=3 SQL and Pass 4 secret redaction" {
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_rt_hydrate_suite(drv)
  drv.close()
}

///|
async test "v2.1 runtime lookup hydration: PostgreSQL Controller & 6 runtime contexts hydrate_lookups constant K=3 SQL and Pass 4 secret redaction" {
  let _ : Unit = @driver.with_isolated_pg_db("v21_rt_hydr", async fn(pg_drv) {
    let drv : &@driver.DatabaseDriver = pg_drv
    run_rt_hydrate_suite(drv)
  })
}
