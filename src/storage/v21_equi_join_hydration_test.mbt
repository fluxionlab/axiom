///|
/// Axiom v2.1 cross-entity batch `KeyEquiJoin` lookup hydration (`ERStorage::hydrate_equi_joins` /
/// `ERStorage::hydrate_equi_joins_in_tx`) tests on SQLite & real PostgreSQL (`127.0.0.1:55439`):
/// - Constant $K = 3$ SQL count proof for $N = 24$ parent records via `HydrateCountingDriver`
/// - Strictly 0 SQL queries when all join keys are `NULL`/missing or `records` is empty
/// - Single-column `IN (...)` and composite multi-column `(<c1>, <c2>) IN ((...), ...)`
/// - SQL `NULL != NULL` non-matching semantics even when target rows contain `NULL`
/// - Target `FilteredEntity` and `MergedEntity` view conjunction
/// - `filter`, `order_by`, `fields` projection (hiding join columns not listed in `fields`)
/// - Cross-scale `Decimal` equi-join (`Decimal(10, 2)` vs `Decimal(12, 4)`)
/// - Non-mutation of input `records` & Fail-Fast validation even when `records` is empty.

///|
priv struct HydrateSqlCounter {
  mut query_count : Int32
  mut execute_count : Int32
  sql_log : Array[String]
}

///|
fn HydrateSqlCounter::new() -> HydrateSqlCounter {
  { query_count: 0, execute_count: 0, sql_log: [], }
}

///|
fn HydrateSqlCounter::reset(self : HydrateSqlCounter) -> Unit {
  self.query_count = 0
  self.execute_count = 0
  self.sql_log.clear()
}

///|
fn HydrateSqlCounter::total(self : HydrateSqlCounter) -> Int32 {
  self.query_count + self.execute_count
}

///|
priv struct HydrateCountingDriver {
  inner : &@driver.DatabaseDriver
  counter : HydrateSqlCounter
}

///|
fn HydrateCountingDriver::wrap(
  inner : &@driver.DatabaseDriver,
) -> HydrateCountingDriver {
  { inner, counter: HydrateSqlCounter::new(), }
}

///|
impl @driver.DatabaseDriver for HydrateCountingDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for HydrateCountingDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for HydrateCountingDriver with fn query(
  self,
  sql,
  params,
) {
  self.counter.query_count = self.counter.query_count + 1
  self.counter.sql_log.push(sql)
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for HydrateCountingDriver with fn execute(
  self,
  sql,
  params,
) {
  self.counter.execute_count = self.counter.execute_count + 1
  self.counter.sql_log.push(sql)
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for HydrateCountingDriver with fn begin_transaction(
  self,
  isolation,
) {
  self.inner.begin_transaction(isolation)
}

///|
impl @driver.DatabaseDriver for HydrateCountingDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for HydrateCountingDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for HydrateCountingDriver with fn close(self) {
  self.inner.close()
}

///|
impl @driver.DatabaseDriver for HydrateCountingDriver with fn try_acquire_advisory_lock(
  self,
  lock_key,
) {
  self.inner.try_acquire_advisory_lock(lock_key)
}

///|
fn build_equi_join_storage_schema() -> @core.Schema raise {
  let order_doc = @core.Entity::new("EjOrder", properties=[
    @core.Property::string("tenant_id", nullable=true),
    @core.Property::string("customer_code", nullable=true),
    @core.Property::string("region", nullable=true),
    @core.Property::string("sku", nullable=true),
    @core.Property::int("tier_seq", nullable=true),
    @core.Property::decimal("amount", precision=10, scale=2, nullable=true),
    @core.Property::boolean("is_active", nullable=true),
    @core.Property::string("asset_key", nullable=true),
  ])
  let customer = @core.Entity::new("EjCustomer", properties=[
    @core.Property::string("tenant_id", nullable=true),
    @core.Property::string("code", nullable=true),
    @core.Property::string("display_name"),
    @core.Property::string("tier"),
    @core.Property::string(
      "secret_token",
      sensitivity=@core.FieldSensitivity::Secret,
    ),
  ])
  let sku_catalog = @core.Entity::new("EjSku", properties=[
    @core.Property::string("sku"),
    @core.Property::string("title"),
    @core.Property::decimal("unit_price", precision=12, scale=4),
    @core.Property::boolean("active"),
  ])
  let active_sku_view = @core.Entity::filtered(
    "EjActiveSku",
    base_entity="EjSku",
    match_exp=@core.BoolExp::atom(
      "active",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )
  let region_note = @core.Entity::new("EjRegionNote", properties=[
    @core.Property::string("tenant_id", nullable=true),
    @core.Property::string("region", nullable=true),
    @core.Property::int("seq"),
    @core.Property::string("note"),
  ])
  let price_tier = @core.Entity::new("EjPriceTier", properties=[
    @core.Property::string("tenant_id"),
    @core.Property::int("tier_seq"),
    @core.Property::decimal("exact_amount", precision=12, scale=4),
    @core.Property::boolean("active"),
    @core.Property::string("label"),
  ])
  let asset_img = @core.Entity::new("EjAssetImg", properties=[
    @core.Property::string("asset_key"),
    @core.Property::string("label"),
  ])
  let asset_vid = @core.Entity::new("EjAssetVid", properties=[
    @core.Property::string("asset_key"),
    @core.Property::string("label"),
  ])
  let union_asset = @core.Entity::merged("EjUnionAsset", input_entities=[
    "EjAssetImg", "EjAssetVid",
  ])
  @core.Schema::new(entities=[
    order_doc, customer, sku_catalog, active_sku_view, region_note, price_tier, asset_img,
    asset_vid, union_asset,
  ])
}

///|
async fn run_equi_join_storage_suite(
  driver : &@driver.DatabaseDriver,
  dialect : @driver.Dialect,
) -> Unit {
  let schema = build_equi_join_storage_schema()
  let storage = @storage.ERStorage::new(schema, dialect)
  storage.setup(driver)
  let evs : Array[@storage.RecordMutationEvent] = []

  // Seed customers (including same code across two tenants AND a NULL-code row for NULL != NULL check)
  let cust_rows : Array[Map[String, @driver.SqlValue]] = [
    Map([
      ("id", @driver.SqlValue::Text("cust_a1")),
      ("tenant_id", @driver.SqlValue::Text("tA")),
      ("code", @driver.SqlValue::Text("C1")),
      ("display_name", @driver.SqlValue::Text("Alice-A")),
      ("tier", @driver.SqlValue::Text("gold")),
      ("secret_token", @driver.SqlValue::Text("sec-a1")),
    ]),
    Map([
      ("id", @driver.SqlValue::Text("cust_b1")),
      ("tenant_id", @driver.SqlValue::Text("tB")),
      ("code", @driver.SqlValue::Text("C1")),
      ("display_name", @driver.SqlValue::Text("Bob-B")),
      ("tier", @driver.SqlValue::Text("silver")),
      ("secret_token", @driver.SqlValue::Text("sec-b1")),
    ]),
    Map([
      ("id", @driver.SqlValue::Text("cust_a2")),
      ("tenant_id", @driver.SqlValue::Text("tA")),
      ("code", @driver.SqlValue::Text("C2")),
      ("display_name", @driver.SqlValue::Text("Carol-A")),
      ("tier", @driver.SqlValue::Text("bronze")),
      ("secret_token", @driver.SqlValue::Text("sec-a2")),
    ]),
    Map([
      ("id", @driver.SqlValue::Text("cust_null")),
      ("tenant_id", @driver.SqlValue::Text("tA")),
      ("code", @driver.SqlValue::Null),
      ("display_name", @driver.SqlValue::Text("NullCodeRow")),
      ("tier", @driver.SqlValue::Text("none")),
      ("secret_token", @driver.SqlValue::Text("sec-null")),
    ]),
  ]
  let _ = storage.create_batch(
    @kernel.Cap::mint(),
    driver,
    "EjCustomer",
    cust_rows,
    evs,
  )

  // Seed SKUs (1 active, 1 inactive)
  let p_sku1 = @core.DecimalValue::from_string("12.5000")
  let p_sku2 = @core.DecimalValue::from_string("99.0000")
  let _ = storage.create_batch(
    @kernel.Cap::mint(),
    driver,
    "EjSku",
    [
      Map([
        ("id", @driver.SqlValue::Text("sku_1")),
        ("sku", @driver.SqlValue::Text("SKU-ACTIVE")),
        ("title", @driver.SqlValue::Text("Active Widget")),
        ("unit_price", @driver.SqlValue::Decimal(p_sku1)),
        ("active", @driver.SqlValue::Bool(true)),
      ]),
      Map([
        ("id", @driver.SqlValue::Text("sku_2")),
        ("sku", @driver.SqlValue::Text("SKU-RETIRED")),
        ("title", @driver.SqlValue::Text("Retired Widget")),
        ("unit_price", @driver.SqlValue::Decimal(p_sku2)),
        ("active", @driver.SqlValue::Bool(false)),
      ]),
    ],
    evs,
  )

  // Seed region notes (multiple per (tenant, region) with varying seq for filter + order_by)
  let _ = storage.create_batch(
    @kernel.Cap::mint(),
    driver,
    "EjRegionNote",
    [
      Map([
        ("id", @driver.SqlValue::Text("rn1")),
        ("tenant_id", @driver.SqlValue::Text("tA")),
        ("region", @driver.SqlValue::Text("us")),
        ("seq", @driver.SqlValue::Int(1L)),
        ("note", @driver.SqlValue::Text("filtered-out-seq-1")),
      ]),
      Map([
        ("id", @driver.SqlValue::Text("rn2")),
        ("tenant_id", @driver.SqlValue::Text("tA")),
        ("region", @driver.SqlValue::Text("us")),
        ("seq", @driver.SqlValue::Int(2L)),
        ("note", @driver.SqlValue::Text("us-note-2")),
      ]),
      Map([
        ("id", @driver.SqlValue::Text("rn3")),
        ("tenant_id", @driver.SqlValue::Text("tA")),
        ("region", @driver.SqlValue::Text("us")),
        ("seq", @driver.SqlValue::Int(5L)),
        ("note", @driver.SqlValue::Text("us-note-5")),
      ]),
      Map([
        ("id", @driver.SqlValue::Text("rn4")),
        ("tenant_id", @driver.SqlValue::Text("tB")),
        ("region", @driver.SqlValue::Text("us")),
        ("seq", @driver.SqlValue::Int(3L)),
        ("note", @driver.SqlValue::Text("tB-us-note-3")),
      ]),
      Map([
        ("id", @driver.SqlValue::Text("rn_null")),
        ("tenant_id", @driver.SqlValue::Text("tA")),
        ("region", @driver.SqlValue::Null),
        ("seq", @driver.SqlValue::Int(9L)),
        ("note", @driver.SqlValue::Text("null-region-never-matches")),
      ]),
    ],
    evs,
  )

  // Seed mixed-type (Text, Int, Decimal(12,4), Bool) target & MergedEntity members
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "EjPriceTier",
    Map([
      ("id", @driver.SqlValue::Text("pt1")),
      ("tenant_id", @driver.SqlValue::Text("tA")),
      ("tier_seq", @driver.SqlValue::Int(7L)),
      (
        "exact_amount",
        @driver.SqlValue::Decimal(@core.DecimalValue::from_string("12.5000")),
      ),
      ("active", @driver.SqlValue::Bool(true)),
      ("label", @driver.SqlValue::Text("TwelveFifty")),
    ]),
    evs,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "EjAssetImg",
    Map([
      ("id", @driver.SqlValue::Text("img1")),
      ("asset_key", @driver.SqlValue::Text("ak-img")),
      ("label", @driver.SqlValue::Text("HeroImage")),
    ]),
    evs,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "EjAssetVid",
    Map([
      ("id", @driver.SqlValue::Text("vid1")),
      ("asset_key", @driver.SqlValue::Text("ak-vid")),
      ("label", @driver.SqlValue::Text("IntroVideo")),
    ]),
    evs,
  )

  // Seed N = 24 parent orders covering duplicates, cross-tenant same code, inactive SKU, NULLs, unmatched keys
  let amt_12_50 = @core.DecimalValue::from_string("12.50")
  let order_rows : Array[Map[String, @driver.SqlValue]] = []
  for i = 0; i < 24; i = i + 1 {
    let oid = if i < 10 {
      "ord_0" + i.to_string()
    } else {
      "ord_" + i.to_string()
    }
    let (tenant, cust_code, region, sku, amt, akey) : (
      @driver.SqlValue,
      @driver.SqlValue,
      @driver.SqlValue,
      @driver.SqlValue,
      @driver.SqlValue,
      @driver.SqlValue,
    ) = if i == 0 {
      (
        @driver.SqlValue::Text("tA"),
        @driver.SqlValue::Text("C1"),
        @driver.SqlValue::Text("us"),
        @driver.SqlValue::Text("SKU-ACTIVE"),
        @driver.SqlValue::Decimal(amt_12_50),
        @driver.SqlValue::Text("ak-img"),
      )
    } else if i == 1 {
      (
        @driver.SqlValue::Text("tB"),
        @driver.SqlValue::Text("C1"),
        @driver.SqlValue::Text("us"),
        @driver.SqlValue::Text("SKU-RETIRED"),
        @driver.SqlValue::Null,
        @driver.SqlValue::Text("ak-vid"),
      )
    } else if i == 2 {
      // NULL in composite customer_code & region: must NOT match cust_null or rn_null!
      (
        @driver.SqlValue::Text("tA"),
        @driver.SqlValue::Null,
        @driver.SqlValue::Null,
        @driver.SqlValue::Null,
        @driver.SqlValue::Null,
        @driver.SqlValue::Null,
      )
    } else if i == 3 {
      // Unmatched keys
      (
        @driver.SqlValue::Text("tA"),
        @driver.SqlValue::Text("NO_SUCH"),
        @driver.SqlValue::Text("eu"),
        @driver.SqlValue::Text("SKU-MISSING"),
        @driver.SqlValue::Null,
        @driver.SqlValue::Text("ak-none"),
      )
    } else if i % 2 == 0 {
      (
        @driver.SqlValue::Text("tA"),
        @driver.SqlValue::Text("C2"),
        @driver.SqlValue::Text("us"),
        @driver.SqlValue::Text("SKU-ACTIVE"),
        @driver.SqlValue::Decimal(amt_12_50),
        @driver.SqlValue::Text("ak-img"),
      )
    } else {
      (
        @driver.SqlValue::Text("tB"),
        @driver.SqlValue::Text("C1"),
        @driver.SqlValue::Text("us"),
        @driver.SqlValue::Text("SKU-ACTIVE"),
        @driver.SqlValue::Null,
        @driver.SqlValue::Text("ak-vid"),
      )
    }
    order_rows.push(
      Map([
        ("id", @driver.SqlValue::Text(oid)),
        ("tenant_id", tenant),
        ("customer_code", cust_code),
        ("region", region),
        ("sku", sku),
        ("tier_seq", @driver.SqlValue::Int(7L)),
        ("amount", amt),
        ("is_active", @driver.SqlValue::Bool(true)),
        ("asset_key", akey),
      ]),
    )
  }
  let _ = storage.create_batch(
    @kernel.Cap::mint(),
    driver,
    "EjOrder",
    order_rows,
    evs,
  )

  let parent_records = storage.find(
    driver,
    "EjOrder",
    modifier=Some(
      @storage.Modifier::new(order_by=[@storage.OrderBy::asc("id")]),
    ),
  )
  assert_eq(parent_records.length(), 24)

  // Define K = 3 lookup specs
  let lookups_k3 : Array[@storage.EquiJoinLookupSpec] = [
    @storage.EquiJoinLookupSpec::new(
      alias_name="customer",
      target_entity="EjCustomer",
      join_pairs=[
        @core.KeyEquiJoinPair::new(
          host_property="tenant_id",
          source_property="tenant_id",
        ),
        @core.KeyEquiJoinPair::new(
          host_property="customer_code",
          source_property="code",
        ),
      ],
      fields=["display_name", "tier"],
      many=false,
    ),
    @storage.EquiJoinLookupSpec::new(
      alias_name="active_sku",
      target_entity="EjActiveSku",
      join_pairs=[
        @core.KeyEquiJoinPair::new(host_property="sku", source_property="sku"),
      ],
      fields=["title", "unit_price"],
      many=false,
    ),
    @storage.EquiJoinLookupSpec::new(
      alias_name="notes",
      target_entity="EjRegionNote",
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
      fields=["seq", "note"],
      filter=@storage.MatchExp::Gt("seq", @driver.SqlValue::Int(1L)),
      many=true,
      order_by=[@storage.OrderBy::desc("seq")],
    ),
  ]

  // 1. Constant K = 3 SQL count proof for N = 24 records
  let counting_drv = HydrateCountingDriver::wrap(driver)
  let hydrated = storage.hydrate_equi_joins(
    counting_drv, parent_records, lookups_k3,
  )
  assert_eq(counting_drv.counter.query_count, 3)
  assert_eq(counting_drv.counter.execute_count, 0)
  assert_eq(hydrated.length(), 24)

  // Verify caller's input records were NOT mutated
  assert_true(parent_records[0].relations.is_empty())

  // ord_00: tA + C1 -> Alice-A, Active Widget, notes [seq=5, seq=2] (seq=1 filtered out!)
  match hydrated[0].relations.get("customer") {
    Some(@storage.HydratedRelation::One(Some(rr))) => {
      assert_eq(
        rr.fields.get("display_name"),
        Some(@driver.SqlValue::Text("Alice-A")),
      )
      assert_eq(rr.fields.get("tier"), Some(@driver.SqlValue::Text("gold")))
      // Join columns not listed in `fields` must NOT leak into visible fields
      assert_true(rr.fields.get("tenant_id") is None)
      assert_true(rr.fields.get("code") is None)
    }
    _ => fail("expected Alice-A customer on ord_00")
  }
  match hydrated[0].relations.get("active_sku") {
    Some(@storage.HydratedRelation::One(Some(rr))) => {
      assert_eq(
        rr.fields.get("title"),
        Some(@driver.SqlValue::Text("Active Widget")),
      )
      assert_true(rr.fields.get("sku") is None)
    }
    _ => fail("expected Active Widget on ord_00")
  }
  match hydrated[0].relations.get("notes") {
    Some(@storage.HydratedRelation::Many(list)) => {
      assert_eq(list.length(), 2)
      assert_eq(list[0].fields.get("seq"), Some(@driver.SqlValue::Int(5L)))
      assert_eq(
        list[0].fields.get("note"),
        Some(@driver.SqlValue::Text("us-note-5")),
      )
      assert_eq(list[1].fields.get("seq"), Some(@driver.SqlValue::Int(2L)))
      assert_eq(
        list[1].fields.get("note"),
        Some(@driver.SqlValue::Text("us-note-2")),
      )
    }
    _ => fail("expected 2 DESC-ordered notes on ord_00")
  }

  // ord_01: tB + C1 -> Bob-B (cross-tenant composite isolation!), SKU-RETIRED excluded by FilteredEntity, tB note [seq=3]
  match hydrated[1].relations.get("customer") {
    Some(@storage.HydratedRelation::One(Some(rr))) =>
      assert_eq(
        rr.fields.get("display_name"),
        Some(@driver.SqlValue::Text("Bob-B")),
      )
    _ => fail("expected Bob-B customer on ord_01")
  }
  match hydrated[1].relations.get("active_sku") {
    Some(@storage.HydratedRelation::One(None)) => ()
    _ =>
      fail(
        "expected FilteredEntity EjActiveSku to exclude retired SKU on ord_01",
      )
  }
  match hydrated[1].relations.get("notes") {
    Some(@storage.HydratedRelation::Many(list)) => {
      assert_eq(list.length(), 1)
      assert_eq(
        list[0].fields.get("note"),
        Some(@driver.SqlValue::Text("tB-us-note-3")),
      )
    }
    _ => fail("expected 1 tB note on ord_01")
  }

  // ord_02: NULL keys must NOT match cust_null or rn_null (SQL NULL != NULL)
  match hydrated[2].relations.get("customer") {
    Some(@storage.HydratedRelation::One(None)) => ()
    _ => fail("expected One(None) for NULL customer_code on ord_02")
  }
  match hydrated[2].relations.get("active_sku") {
    Some(@storage.HydratedRelation::One(None)) => ()
    _ => fail("expected One(None) for NULL sku on ord_02")
  }
  match hydrated[2].relations.get("notes") {
    Some(@storage.HydratedRelation::Many(list)) => assert_eq(list.length(), 0)
    _ => fail("expected Many([]) for NULL region on ord_02")
  }

  // ord_03: unmatched keys -> One(None) / Many([])
  match hydrated[3].relations.get("customer") {
    Some(@storage.HydratedRelation::One(None)) => ()
    _ => fail("expected One(None) for unmatched customer on ord_03")
  }
  match hydrated[3].relations.get("notes") {
    Some(@storage.HydratedRelation::Many(list)) => assert_eq(list.length(), 0)
    _ => fail("expected Many([]) for unmatched region on ord_03")
  }

  // 2. 0 valid keys -> strictly 0 SQL queries executed!
  counting_drv.counter.reset()
  let only_null_parent = [parent_records[2]]
  let hydrated_null = storage.hydrate_equi_joins(
    counting_drv, only_null_parent, lookups_k3,
  )
  assert_eq(counting_drv.counter.total(), 0)
  assert_eq(hydrated_null.length(), 1)
  match hydrated_null[0].relations.get("customer") {
    Some(@storage.HydratedRelation::One(None)) => ()
    _ => fail("expected One(None) on 0-key hydration")
  }
  match hydrated_null[0].relations.get("notes") {
    Some(@storage.HydratedRelation::Many(list)) => assert_eq(list.length(), 0)
    _ => fail("expected Many([]) on 0-key hydration")
  }

  // 3. Empty `records = []` -> 0 SQL queries for valid specs, Fail-Fast for invalid specs!
  counting_drv.counter.reset()
  let empty_out = storage.hydrate_equi_joins(counting_drv, [], lookups_k3)
  assert_eq(empty_out.length(), 0)
  assert_eq(counting_drv.counter.total(), 0)

  let bad_specs_list : Array[Array[@storage.EquiJoinLookupSpec]] = [
    // invalid alias
    [
      @storage.EquiJoinLookupSpec::new(
        alias_name="bad-alias",
        target_entity="EjCustomer",
        join_pairs=[
          @core.KeyEquiJoinPair::new(
            host_property="tenant_id",
            source_property="tenant_id",
          ),
        ],
      ),
    ],
    // duplicate alias
    [
      @storage.EquiJoinLookupSpec::new(
        alias_name="dup",
        target_entity="EjSku",
        join_pairs=[
          @core.KeyEquiJoinPair::new(host_property="sku", source_property="sku"),
        ],
      ),
      @storage.EquiJoinLookupSpec::new(
        alias_name="dup",
        target_entity="EjSku",
        join_pairs=[
          @core.KeyEquiJoinPair::new(host_property="sku", source_property="sku"),
        ],
      ),
    ],
    // unknown target entity
    [
      @storage.EquiJoinLookupSpec::new(
        alias_name="missing_ent",
        target_entity="NoSuchEntity",
        join_pairs=[
          @core.KeyEquiJoinPair::new(host_property="sku", source_property="sku"),
        ],
      ),
    ],
    // empty join_pairs
    [
      @storage.EquiJoinLookupSpec::new(
        alias_name="empty_pairs",
        target_entity="EjSku",
        join_pairs=[],
      ),
    ],
    // unknown source_property on target
    [
      @storage.EquiJoinLookupSpec::new(
        alias_name="bad_src",
        target_entity="EjSku",
        join_pairs=[
          @core.KeyEquiJoinPair::new(
            host_property="sku",
            source_property="no_such_col",
          ),
        ],
      ),
    ],
    // unknown field in fields
    [
      @storage.EquiJoinLookupSpec::new(
        alias_name="bad_field",
        target_entity="EjSku",
        join_pairs=[
          @core.KeyEquiJoinPair::new(host_property="sku", source_property="sku"),
        ],
        fields=["nonexistent"],
      ),
    ],
    // unknown property in filter
    [
      @storage.EquiJoinLookupSpec::new(
        alias_name="bad_filter",
        target_entity="EjSku",
        join_pairs=[
          @core.KeyEquiJoinPair::new(host_property="sku", source_property="sku"),
        ],
        filter=@storage.MatchExp::Eq("bad_col", @driver.SqlValue::Text("x")),
      ),
    ],
    // unknown property in order_by
    [
      @storage.EquiJoinLookupSpec::new(
        alias_name="bad_order",
        target_entity="EjSku",
        join_pairs=[
          @core.KeyEquiJoinPair::new(host_property="sku", source_property="sku"),
        ],
        order_by=[@storage.OrderBy::asc("bad_col")],
      ),
    ],
  ]
  for bad_specs in bad_specs_list {
    let mut failed_fast = false
    try {
      let _ = storage.hydrate_equi_joins(driver, [], bad_specs)
    } catch {
      _ => failed_fast = true
    }
    assert_true(failed_fast)
  }

  // 4. Cross-scale Decimal (10,2 -> 12,4), MergedEntity target, and hydrate_equi_joins_in_tx
  let tx_hydrated : Array[@storage.Record] = @driver.with_transaction(
    @kernel.Cap::mint(),
    driver,
    async fn(tx) {
      storage.hydrate_equi_joins_in_tx(
        tx,
        [parent_records[0], parent_records[1]],
        [
          @storage.EquiJoinLookupSpec::new(
            alias_name="price_tier",
            target_entity="EjPriceTier",
            join_pairs=[
              @core.KeyEquiJoinPair::new(
                host_property="tenant_id",
                source_property="tenant_id",
              ),
              @core.KeyEquiJoinPair::new(
                host_property="tier_seq",
                source_property="tier_seq",
              ),
              @core.KeyEquiJoinPair::new(
                host_property="amount",
                source_property="exact_amount",
              ),
              @core.KeyEquiJoinPair::new(
                host_property="is_active",
                source_property="active",
              ),
            ],
            fields=["label"],
            many=false,
          ),
          @storage.EquiJoinLookupSpec::new(
            alias_name="asset",
            target_entity="EjUnionAsset",
            join_pairs=[
              @core.KeyEquiJoinPair::new(
                host_property="asset_key",
                source_property="asset_key",
              ),
            ],
            fields=["label"],
            many=false,
          ),
        ],
      )
    },
  )
  match tx_hydrated[0].relations.get("price_tier") {
    Some(@storage.HydratedRelation::One(Some(rr))) =>
      assert_eq(
        rr.fields.get("label"),
        Some(@driver.SqlValue::Text("TwelveFifty")),
      )
    _ => fail("expected cross-scale Decimal match TwelveFifty on ord_00")
  }
  match tx_hydrated[0].relations.get("asset") {
    Some(@storage.HydratedRelation::One(Some(rr))) =>
      assert_eq(
        rr.fields.get("label"),
        Some(@driver.SqlValue::Text("HeroImage")),
      )
    _ => fail("expected MergedEntity EjUnionAsset HeroImage on ord_00")
  }
  match tx_hydrated[1].relations.get("asset") {
    Some(@storage.HydratedRelation::One(Some(rr))) =>
      assert_eq(
        rr.fields.get("label"),
        Some(@driver.SqlValue::Text("IntroVideo")),
      )
    _ => fail("expected MergedEntity EjUnionAsset IntroVideo on ord_01")
  }
}

///|
async test "v2.1 equi-join batch hydration: SQLite constant K=3 SQL, composite IN, NULL, views, cross-scale Decimal, Fail-Fast" {
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_equi_join_storage_suite(drv, @driver.Dialect::Sqlite)
  drv.close()
}

///|
async test "v2.1 equi-join batch hydration: PostgreSQL constant K=3 SQL, composite IN, NULL, views, cross-scale Decimal, Fail-Fast" {
  let _ : Unit = @driver.with_isolated_pg_db("v21_equi_join_hydr", async fn(
    pg_drv,
  ) {
    let drv : &@driver.DatabaseDriver = pg_drv
    run_equi_join_storage_suite(drv, @driver.Dialect::Postgres)
  })
}
