///|
/// Axiom v2 extremum contracts:
/// - Factory registration: `"Min"`, `"Max"`, `"LatestBy"` factory registration (binding-aware & legacy)
/// - Semilattice operators: Semilattice extremum operators (`MinHandle`, `MaxHandle`, `LatestByHandle`)
///   across `KeyEquiJoin`, `RelationPath` (inline FK & JoinTable), legacy `property_name`, and
///   `Global` scopes; exact `Int`/`Float`/`Decimal(18,6)`/`Text`/`Bool` total ordering;
///   `LatestBy` `(order_field DESC, tie_breaker_field DESC NULLS LAST, id DESC)` with nullable
///   `value_field` and declared empty-group default fallback; O(1) optimal insert/update and
///   value-only winner update (0 source SELECTs); 0-SELECT non-winner deletion; exact 1-query
///   `ORDER BY ... LIMIT 1` winner deletion/downgrade fallback; PostgreSQL `FOR UPDATE` host lock.
/// - Differential oracle: Independent full relational evaluation oracle + fresh-DB reconciliation +
///   `CompSqlSpyDriver` white-box assertions + bad-truth injection self-check on SQLite & Postgres.

///|
fn ext_dec(s : String) -> @core.DecimalValue {
  @core.DecimalValue::from_string(s) catch {
    _ => abort("invalid decimal literal: " + s)
  }
}

///|
fn ext_dec_sql(s : String) -> @driver.SqlValue {
  @driver.SqlValue::Decimal(ext_dec(s))
}

///|
fn ext_dec_to_double(d : @core.DecimalValue) -> Double {
  let parsed = @json.parse(d.to_string()) catch { _ => return 0.0 }
  match parsed {
    Number(n, ..) => n
    _ => 0.0
  }
}

///|
fn ext_compare_text(a : String, b : String) -> Int32 {
  let xs = a.to_array()
  let ys = b.to_array()
  let n = if xs.length() < ys.length() { xs.length() } else { ys.length() }
  for i = 0; i < n; i = i + 1 {
    let cx = xs[i].to_int()
    let cy = ys[i].to_int()
    if cx < cy {
      return -1
    } else if cx > cy {
      return 1
    }
  }
  if xs.length() < ys.length() {
    -1
  } else if xs.length() > ys.length() {
    1
  } else {
    0
  }
}

///|
/// Builds a focused single-operator-per-column schema for white-box SQL spy tests
/// so each mutation's exact SQL count on source and host tables is directly measurable.
fn build_v2_extremum_spy_schema() -> @core.Schema raise Error {
  let host = @core.Entity::new("Portfolio", properties=[
    @core.Property::string("tenant_id"),
    @core.Property::string("bucket"),
    @core.Property::int("min_score", nullable=true),
    @core.Property::int("max_score", nullable=true),
    @core.Property::decimal("max_price", precision=18, scale=6, nullable=true),
    @core.Property::string(
      "latest_status",
      nullable=true,
      default_value=Some(@core.DefaultValueSpec::Literal(Json::string("EMPTY"))),
    ),
  ])
  let item = @core.Entity::new("Quote", properties=[
    @core.Property::string("tenant_id", nullable=true),
    @core.Property::string("bucket", nullable=true),
    @core.Property::int("score", nullable=true),
    @core.Property::decimal("price", precision=18, scale=6, nullable=true),
    @core.Property::int("ts", nullable=true),
    @core.Property::int("seq", nullable=true),
    @core.Property::string("status", nullable=true),
    @core.Property::boolean("active"),
    @core.Property::string("memo", nullable=true),
  ])
  let jk = @core.JoinKeySpec::equi_join([
    @core.KeyEquiJoinPair::new(
      host_property="tenant_id",
      source_property="tenant_id",
    ),
    @core.KeyEquiJoinPair::new(host_property="bucket", source_property="bucket"),
  ])
  let active_filter = @core.BoolExp::atom(
    "active",
    @core.MatchOp::Eq(Json::boolean(true)),
  )
  let global_peak_price = @core.RealDictionary::new(
    "global_peak_portfolio_price",
    @core.ScalarType::Decimal(precision=18, scale=6),
  )
  let base_mod = @core.SchemaModule::new(
    "ext_spy_base",
    entities=[host, item],
    dictionaries=[global_peak_price],
  )
  let rules_mod = @core.SchemaModule::new("ext_spy_rules", computation_bindings=[
    @core.ComputationBinding::new(
      id=Some("port_min_score"),
      target=@core.BindingTarget::Property(
        record="Portfolio",
        property="min_score",
      ),
      spec=@core.ComputationSpec::Min(
        @core.MinSpec::new(
          record_name="Quote",
          value_field="score",
          match_exp=Some(active_filter),
        ),
      ),
      join_key=Some(jk),
    ),
    @core.ComputationBinding::new(
      id=Some("port_max_score"),
      target=@core.BindingTarget::Property(
        record="Portfolio",
        property="max_score",
      ),
      spec=@core.ComputationSpec::Max(
        @core.MaxSpec::new(
          record_name="Quote",
          value_field="score",
          match_exp=Some(active_filter),
        ),
      ),
      join_key=Some(jk),
    ),
    @core.ComputationBinding::new(
      id=Some("port_max_price"),
      target=@core.BindingTarget::Property(
        record="Portfolio",
        property="max_price",
      ),
      spec=@core.ComputationSpec::Max(
        @core.MaxSpec::new(
          record_name="Quote",
          value_field="price",
          match_exp=Some(active_filter),
        ),
      ),
      join_key=Some(jk),
    ),
    @core.ComputationBinding::new(
      id=Some("port_latest_status"),
      target=@core.BindingTarget::Property(
        record="Portfolio",
        property="latest_status",
      ),
      spec=@core.ComputationSpec::LatestBy(
        @core.LatestBySpec::new(
          record_name="Quote",
          order_field="ts",
          value_field="status",
          tie_breaker_field=Some("seq"),
          match_exp=Some(active_filter),
        ),
      ),
      join_key=Some(jk),
    ),
    // Downstream extremum-over-extremum cascade reading derived `Portfolio.max_price`
    @core.ComputationBinding::new(
      id=Some("global_peak_portfolio_price_comp"),
      target=@core.BindingTarget::Global("global_peak_portfolio_price"),
      spec=@core.ComputationSpec::Max(
        @core.MaxSpec::new(record_name="Portfolio", value_field="max_price"),
      ),
    ),
  ])
  @core.Schema::compile([base_mod, rules_mod])
}

///|
/// Single-operator `Max` schema (isolated 1-handle) so exact `LIMIT 1` query count = 1
/// can be asserted with zero interference from sibling handles on the same source entity.
fn build_v2_single_max_spy_schema() -> @core.Schema raise Error {
  let bucket = @core.Entity::new("Bucket", properties=[
    @core.Property::int(
      "peak",
      nullable=true,
      default_value=Some(@core.DefaultValueSpec::Literal(Json::number(-1.0))),
    ),
  ])
  let sample = @core.Entity::new("Sample", properties=[
    @core.Property::string("bucket_id", nullable=true),
    @core.Property::int("val", nullable=true),
    @core.Property::boolean("valid"),
    @core.Property::string("note", nullable=true),
  ])
  let jk = @core.JoinKeySpec::equi_join([
    @core.KeyEquiJoinPair::new(host_property="id", source_property="bucket_id"),
  ])
  let m = @core.SchemaModule::new("single_max_spy", entities=[bucket, sample], computation_bindings=[
    @core.ComputationBinding::new(
      id=Some("bucket_peak"),
      target=@core.BindingTarget::Property(record="Bucket", property="peak"),
      spec=@core.ComputationSpec::Max(
        @core.MaxSpec::new(
          record_name="Sample",
          value_field="val",
          match_exp=Some(
            @core.BoolExp::atom("valid", @core.MatchOp::Eq(Json::boolean(true))),
          ),
        ),
      ),
      join_key=Some(jk),
    ),
  ])
  @core.Schema::compile([m])
}

///|
/// Single-operator `Min` schema for isolated `MinHandle` SQL spy verification
/// (`order_field -> Null`, `match_exp -> false`, non-winner delete = 0 SELECT,
/// winner delete = 1 `LIMIT 1` SELECT, and PG `FOR UPDATE`).
fn build_v2_single_min_spy_schema() -> @core.Schema raise Error {
  let pool = @core.Entity::new("Pool", properties=[
    @core.Property::int("floor_val", nullable=true),
  ])
  let bid = @core.Entity::new("Bid", properties=[
    @core.Property::string("pool_id", nullable=true),
    @core.Property::int("val", nullable=true),
    @core.Property::boolean("eligible"),
  ])
  let jk = @core.JoinKeySpec::equi_join([
    @core.KeyEquiJoinPair::new(host_property="id", source_property="pool_id"),
  ])
  let m = @core.SchemaModule::new("single_min_spy", entities=[pool, bid], computation_bindings=[
    @core.ComputationBinding::new(
      id=Some("pool_floor_val"),
      target=@core.BindingTarget::Property(record="Pool", property="floor_val"),
      spec=@core.ComputationSpec::Min(
        @core.MinSpec::new(
          record_name="Bid",
          value_field="val",
          match_exp=Some(
            @core.BoolExp::atom(
              "eligible",
              @core.MatchOp::Eq(Json::boolean(true)),
            ),
          ),
        ),
      ),
      join_key=Some(jk),
    ),
  ])
  @core.Schema::compile([m])
}

///|
/// Single-operator `LatestBy` schema for exact 0-SELECT value-only update and 1-LIMIT-1
/// winner delete SQL spy assertions.
fn build_v2_single_latest_by_spy_schema() -> @core.Schema raise Error {
  let doc = @core.Entity::new("Doc", properties=[
    @core.Property::string(
      "latest_label",
      nullable=true,
      default_value=Some(@core.DefaultValueSpec::Literal(Json::string("NONE"))),
    ),
  ])
  let rev = @core.Entity::new("DocRev", properties=[
    @core.Property::string("doc_id", nullable=true),
    @core.Property::int("rev_no", nullable=true),
    @core.Property::int("sub_no", nullable=true),
    @core.Property::string("label", nullable=true),
    @core.Property::string("comment", nullable=true),
  ])
  let jk = @core.JoinKeySpec::equi_join([
    @core.KeyEquiJoinPair::new(host_property="id", source_property="doc_id"),
  ])
  let m = @core.SchemaModule::new("single_latest_spy", entities=[doc, rev], computation_bindings=[
    @core.ComputationBinding::new(
      id=Some("doc_latest_label"),
      target=@core.BindingTarget::Property(
        record="Doc",
        property="latest_label",
      ),
      spec=@core.ComputationSpec::LatestBy(
        @core.LatestBySpec::new(
          record_name="DocRev",
          order_field="rev_no",
          value_field="label",
          tie_breaker_field=Some("sub_no"),
        ),
      ),
      join_key=Some(jk),
    ),
  ])
  @core.Schema::compile([m])
}

///|
/// Runs the full white-box `CompSqlSpyDriver` contract suite on any driver
/// (both SQLite and real PostgreSQL `127.0.0.1:55439`).
async fn run_v2_extremum_spy_suite(
  raw_drv : &@driver.DatabaseDriver,
  expect_for_update : Bool,
) -> Unit raise Error {
  let spy = CompSqlSpyDriver::new(raw_drv)
  let drv : &@driver.DatabaseDriver = (spy : &@driver.DatabaseDriver)

  // --- Part A: Isolated `Max` exact SQL spy counts ---
  let max_schema = build_v2_single_max_spy_schema()
  let max_tracer = @computations.ExecutionTraceBook::new()
  let max_ctrl = @runtime.Controller::new(max_schema, drv)
  @computations.register_builtin_computations_on_controller(
    max_ctrl,
    tracer=Some(max_tracer),
  )
  max_ctrl.setup()

  // Pre-existing sample created BEFORE host `b1` (with non-null default `-1`) is created!
  let b1 = max_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Bucket", Map([]))
  let b1_id = b1.id().unwrap()
  let b2 = max_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Bucket", Map([]))
  let b2_id = b2.id().unwrap()
  assert_eq(
    max_ctrl
    .find_one(
      "Bucket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(b1_id)),
    )
    .unwrap()
    .get("peak"),
    Some(@driver.SqlValue::Int(-1L)),
  )

  // 1. Optimal insert into empty group -> 0 source SELECTs, 1 host UPDATE, PG FOR UPDATE >= 1
  spy.reset()
  let s1 = max_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Sample",
      Map([
        ("bucket_id", @driver.SqlValue::Text(b1_id)),
        ("val", @driver.SqlValue::Int(50L)),
        ("valid", @driver.SqlValue::Bool(true)),
        ("note", @driver.SqlValue::Text("first")),
      ]),
    )
  let s1_id = s1.id().unwrap()
  assert_eq(spy.count_selects_on("Sample"), 0)
  assert_eq(spy.count_updates_on("Bucket"), 1)
  if expect_for_update {
    assert_true(spy.count_for_update_on("Bucket") >= 1)
  }
  assert_eq(
    max_ctrl
    .find_one(
      "Bucket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(b1_id)),
    )
    .unwrap()
    .get("peak"),
    Some(@driver.SqlValue::Int(50L)),
  )

  // 2. Non-optimal insert (val = 30 < 50) -> 0 source SELECTs, 0 host UPDATEs
  spy.reset()
  let s_low = max_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Sample",
      Map([
        ("bucket_id", @driver.SqlValue::Text(b1_id)),
        ("val", @driver.SqlValue::Int(30L)),
        ("valid", @driver.SqlValue::Bool(true)),
        ("note", @driver.SqlValue::Text("low")),
      ]),
    )
  let s_low_id = s_low.id().unwrap()
  assert_eq(spy.count_selects_on("Sample"), 0)
  assert_eq(spy.count_updates_on("Bucket"), 0)

  // 3. Strictly better insert (val = 100 > 50) -> 0 source SELECTs, 1 host UPDATE
  spy.reset()
  let s_high1 = max_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Sample",
      Map([
        ("bucket_id", @driver.SqlValue::Text(b1_id)),
        ("val", @driver.SqlValue::Int(100L)),
        ("valid", @driver.SqlValue::Bool(true)),
        ("note", @driver.SqlValue::Text("high1")),
      ]),
    )
  let s_high1_id = s_high1.id().unwrap()
  assert_eq(spy.count_selects_on("Sample"), 0)
  assert_eq(spy.count_updates_on("Bucket"), 1)
  if expect_for_update {
    assert_true(spy.count_for_update_on("Bucket") >= 1)
  }

  // 4. Tied extremum insert (val = 100 == 100) -> 0 source SELECTs, 0 host UPDATEs
  spy.reset()
  let s_high2 = max_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Sample",
      Map([
        ("bucket_id", @driver.SqlValue::Text(b1_id)),
        ("val", @driver.SqlValue::Int(100L)),
        ("valid", @driver.SqlValue::Bool(true)),
        ("note", @driver.SqlValue::Text("high2")),
      ]),
    )
  let s_high2_id = s_high2.id().unwrap()
  assert_eq(spy.count_selects_on("Sample"), 0)
  assert_eq(spy.count_updates_on("Bucket"), 0)

  // 5. Unrelated column update (`note`) -> 4D routing pruned: 0 post-write source SELECTs, 0 host UPDATEs, not routed
  spy.reset()
  let _ = max_ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Sample",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(s_high1_id)),
      Map([("note", @driver.SqlValue::Text("edited-memo"))]),
    )
  assert_eq(spy.count_selects_after_write_on("Sample"), 0)
  assert_eq(spy.count_updates_on("Bucket"), 0)
  assert_false(max_ctrl.last_routed_computation_ids().contains("bucket_peak"))

  // 6. Non-winner delete (`s_low`) -> 0 post-write source SELECTs, 0 host UPDATEs
  spy.reset()
  let _ = max_ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "Sample",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(s_low_id)),
    )
  assert_eq(spy.count_selects_after_write_on("Sample"), 0)
  assert_eq(spy.count_updates_on("Bucket"), 0)

  // 7. Non-winner tied-value delete (`s_high2`, while `s_high1` is winner) -> 0 post-write source SELECTs, 0 host UPDATEs
  spy.reset()
  let _ = max_ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "Sample",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(s_high2_id)),
    )
  assert_eq(spy.count_selects_after_write_on("Sample"), 0)
  assert_eq(spy.count_updates_on("Bucket"), 0)

  // Re-insert a tied 100 (`s_high3`), then delete the ACTIVE WINNER (`s_high1`)!
  let s_high3 = max_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Sample",
      Map([
        ("bucket_id", @driver.SqlValue::Text(b1_id)),
        ("val", @driver.SqlValue::Int(100L)),
        ("valid", @driver.SqlValue::Bool(true)),
        ("note", @driver.SqlValue::Text("high3")),
      ]),
    )
  let s_high3_id = s_high3.id().unwrap()

  // 8. Winner delete with tied survivor (`s_high1` deleted, `s_high3` survives at 100):
  //    EXACTLY 1 post-write source SELECT with LIMIT 1, elects `s_high3`, 0 host UPDATE (value stays 100)!
  spy.reset()
  let _ = max_ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "Sample",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(s_high1_id)),
    )
  assert_eq(spy.count_selects_after_write_on("Sample"), 1)
  assert_eq(spy.count_selects_with_limit_1_after_write_on("Sample"), 1)
  assert_eq(spy.count_updates_on("Bucket"), 0)
  assert_eq(
    max_ctrl
    .find_one(
      "Bucket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(b1_id)),
    )
    .unwrap()
    .get("peak"),
    Some(@driver.SqlValue::Int(100L)),
  )

  // 9. Cross-group migration of ACTIVE WINNER `s_high3` from `b1` -> `b2`:
  //    EXACTLY 1 post-write `LIMIT 1` SELECT (for `b1` to elect `50`), 0 SELECT for `b2` (O(1) optimal insert to `100`)!
  spy.reset()
  let _ = max_ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Sample",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(s_high3_id)),
      Map([("bucket_id", @driver.SqlValue::Text(b2_id))]),
    )
  assert_eq(spy.count_selects_after_write_on("Sample"), 1)
  assert_eq(spy.count_selects_with_limit_1_after_write_on("Sample"), 1)
  assert_eq(
    max_ctrl
    .find_one(
      "Bucket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(b1_id)),
    )
    .unwrap()
    .get("peak"),
    Some(@driver.SqlValue::Int(50L)),
  )
  assert_eq(
    max_ctrl
    .find_one(
      "Bucket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(b2_id)),
    )
    .unwrap()
    .get("peak"),
    Some(@driver.SqlValue::Int(100L)),
  )

  // 10. Delete last item `s1` in `b1` -> EXACTLY 1 post-write `LIMIT 1` SELECT, resets `b1.peak` to default `-1`!
  spy.reset()
  let _ = max_ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "Sample",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(s1_id)),
    )
  assert_eq(spy.count_selects_after_write_on("Sample"), 1)
  assert_eq(spy.count_selects_with_limit_1_after_write_on("Sample"), 1)
  assert_eq(spy.count_updates_on("Bucket"), 1)
  assert_eq(
    max_ctrl
    .find_one(
      "Bucket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(b1_id)),
    )
    .unwrap()
    .get("peak"),
    Some(@driver.SqlValue::Int(-1L)),
  )

  // 11. Winner downgrade (`s_high3` on `b2` lowered from 100 -> 20 after inserting 60) ->
  //     EXACTLY 1 post-write `LIMIT 1` SELECT elects 60!
  let _ = max_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Sample",
      Map([
        ("bucket_id", @driver.SqlValue::Text(b2_id)),
        ("val", @driver.SqlValue::Int(60L)),
        ("valid", @driver.SqlValue::Bool(true)),
      ]),
    )
  spy.reset()
  let _ = max_ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Sample",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(s_high3_id)),
      Map([("val", @driver.SqlValue::Int(20L))]),
    )
  assert_eq(spy.count_selects_after_write_on("Sample"), 1)
  assert_eq(spy.count_selects_with_limit_1_after_write_on("Sample"), 1)
  assert_eq(
    max_ctrl
    .find_one(
      "Bucket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(b2_id)),
    )
    .unwrap()
    .get("peak"),
    Some(@driver.SqlValue::Int(60L)),
  )

  // 12. Host created AFTER pre-existing matching source rows even with non-null default `-1`!
  let _ = max_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Sample",
      Map([
        ("bucket_id", @driver.SqlValue::Text("pre-bucket")),
        ("val", @driver.SqlValue::Int(777L)),
        ("valid", @driver.SqlValue::Bool(true)),
      ]),
    )
  let b_pre = max_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Bucket", Map([("id", @driver.SqlValue::Text("pre-bucket"))]))
  assert_eq(b_pre.id(), Some("pre-bucket"))
  assert_eq(
    max_ctrl
    .find_one(
      "Bucket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("pre-bucket")),
    )
    .unwrap()
    .get("peak"),
    Some(@driver.SqlValue::Int(777L)),
  )

  // --- Part B: Isolated `LatestBy` value-only update (0 source SELECT) & winner delete (1 LIMIT 1) ---
  let lb_schema = build_v2_single_latest_by_spy_schema()
  let lb_ctrl = @runtime.Controller::new(lb_schema, drv)
  @computations.register_builtin_computations_on_controller(lb_ctrl)
  lb_ctrl.setup()

  let d1 = lb_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Doc", Map([]))
  let d1_id = d1.id().unwrap()
  assert_eq(
    lb_ctrl
    .find_one("Doc", @storage.MatchExp::Eq("id", @driver.SqlValue::Text(d1_id)))
    .unwrap()
    .get("latest_label"),
    Some(@driver.SqlValue::Text("NONE")),
  )
  let r1 = lb_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "DocRev",
      Map([
        ("doc_id", @driver.SqlValue::Text(d1_id)),
        ("rev_no", @driver.SqlValue::Int(1L)),
        ("sub_no", @driver.SqlValue::Int(1L)),
        ("label", @driver.SqlValue::Text("v1")),
        ("comment", @driver.SqlValue::Text("init")),
      ]),
    )
  let r1_id = r1.id().unwrap()
  let r2 = lb_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "DocRev",
      Map([
        ("doc_id", @driver.SqlValue::Text(d1_id)),
        ("rev_no", @driver.SqlValue::Int(2L)),
        ("sub_no", @driver.SqlValue::Int(1L)),
        ("label", @driver.SqlValue::Text("v2")),
        ("comment", @driver.SqlValue::Text("second")),
      ]),
    )
  let r2_id = r2.id().unwrap()
  assert_eq(
    lb_ctrl
    .find_one("Doc", @storage.MatchExp::Eq("id", @driver.SqlValue::Text(d1_id)))
    .unwrap()
    .get("latest_label"),
    Some(@driver.SqlValue::Text("v2")),
  )

  // Value-only update on active winner `r2` (`label`: "v2" -> "v2-final", order unchanged):
  // 0 post-write source SELECTs, 1 host UPDATE!
  spy.reset()
  let _ = lb_ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "DocRev",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(r2_id)),
      Map([("label", @driver.SqlValue::Text("v2-final"))]),
    )
  assert_eq(spy.count_selects_after_write_on("DocRev"), 0)
  assert_eq(spy.count_updates_on("Doc"), 1)
  if expect_for_update {
    assert_true(spy.count_for_update_on("Doc") >= 1)
  }
  assert_eq(
    lb_ctrl
    .find_one("Doc", @storage.MatchExp::Eq("id", @driver.SqlValue::Text(d1_id)))
    .unwrap()
    .get("latest_label"),
    Some(@driver.SqlValue::Text("v2-final")),
  )

  // Value-only update to `Null` on active winner `r2`: LatestBy returns `Null` (NOT default `"NONE"`)!
  spy.reset()
  let _ = lb_ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "DocRev",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(r2_id)),
      Map([("label", @driver.SqlValue::Null)]),
    )
  assert_eq(spy.count_selects_after_write_on("DocRev"), 0)
  assert_eq(spy.count_updates_on("Doc"), 1)
  assert_eq(
    lb_ctrl
    .find_one("Doc", @storage.MatchExp::Eq("id", @driver.SqlValue::Text(d1_id)))
    .unwrap()
    .get("latest_label"),
    Some(@driver.SqlValue::Null),
  )

  // Delete non-winner `r1` -> 0 post-write source SELECTs, 0 host UPDATEs
  spy.reset()
  let _ = lb_ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "DocRev",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(r1_id)),
    )
  assert_eq(spy.count_selects_after_write_on("DocRev"), 0)
  assert_eq(spy.count_updates_on("Doc"), 0)

  // Delete active winner `r2` -> group becomes empty -> 1 post-write `LIMIT 1` SELECT, resets to default `"NONE"`!
  spy.reset()
  let _ = lb_ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "DocRev",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(r2_id)),
    )
  assert_eq(spy.count_selects_after_write_on("DocRev"), 1)
  assert_eq(spy.count_selects_with_limit_1_after_write_on("DocRev"), 1)
  assert_eq(spy.count_updates_on("Doc"), 1)
  assert_eq(
    lb_ctrl
    .find_one("Doc", @storage.MatchExp::Eq("id", @driver.SqlValue::Text(d1_id)))
    .unwrap()
    .get("latest_label"),
    Some(@driver.SqlValue::Text("NONE")),
  )

  // --- Part C: Isolated `Min` spy (0-SELECT insert/non-winner delete, 1-LIMIT-1 on winner delete / Null / match_exp false) ---
  let min_schema = build_v2_single_min_spy_schema()
  let min_ctrl = @runtime.Controller::new(min_schema, drv)
  @computations.register_builtin_computations_on_controller(min_ctrl)
  min_ctrl.setup()
  let p1 = min_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Pool", Map([]))
  let p1_id = p1.id().unwrap()

  spy.reset()
  let bid1 = min_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Bid",
      Map([
        ("pool_id", @driver.SqlValue::Text(p1_id)),
        ("val", @driver.SqlValue::Int(200L)),
        ("eligible", @driver.SqlValue::Bool(true)),
      ]),
    )
  let bid1_id = bid1.id().unwrap()
  assert_eq(spy.count_selects_on("Bid"), 0)
  if expect_for_update {
    assert_true(spy.count_for_update_on("Pool") >= 1)
  }

  spy.reset()
  let bid2 = min_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Bid",
      Map([
        ("pool_id", @driver.SqlValue::Text(p1_id)),
        ("val", @driver.SqlValue::Int(50L)),
        ("eligible", @driver.SqlValue::Bool(true)),
      ]),
    )
  let bid2_id = bid2.id().unwrap()
  assert_eq(spy.count_selects_on("Bid"), 0)
  assert_eq(
    min_ctrl
    .find_one(
      "Pool",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
    .get("floor_val"),
    Some(@driver.SqlValue::Int(50L)),
  )

  // Non-winner `bid1` becomes ineligible -> 0 post-write source SELECTs, 0 host UPDATEs
  spy.reset()
  let _ = min_ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Bid",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(bid1_id)),
      Map([("eligible", @driver.SqlValue::Bool(false))]),
    )
  assert_eq(spy.count_selects_after_write_on("Bid"), 0)
  assert_eq(spy.count_updates_on("Pool"), 0)

  // Re-enable `bid1` (200 > 50, still non-winner) -> 0 post-write SELECTs, 0 host UPDATEs
  spy.reset()
  let _ = min_ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Bid",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(bid1_id)),
      Map([("eligible", @driver.SqlValue::Bool(true))]),
    )
  assert_eq(spy.count_selects_after_write_on("Bid"), 0)
  assert_eq(spy.count_updates_on("Pool"), 0)

  // Winner `bid2` sets `val = Null` -> 1 post-write `LIMIT 1` SELECT elects `bid1` (200)!
  spy.reset()
  let _ = min_ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Bid",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(bid2_id)),
      Map([("val", @driver.SqlValue::Null)]),
    )
  assert_eq(spy.count_selects_after_write_on("Bid"), 1)
  assert_eq(spy.count_selects_with_limit_1_after_write_on("Bid"), 1)
  assert_eq(
    min_ctrl
    .find_one(
      "Pool",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
    .get("floor_val"),
    Some(@driver.SqlValue::Int(200L)),
  )

  // Winner `bid1` deleted -> 1 post-write `LIMIT 1` SELECT, resets to `Null`!
  spy.reset()
  let _ = min_ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "Bid",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(bid1_id)),
    )
  assert_eq(spy.count_selects_after_write_on("Bid"), 1)
  assert_eq(spy.count_selects_with_limit_1_after_write_on("Bid"), 1)
  assert_eq(
    min_ctrl
    .find_one(
      "Pool",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
    .get("floor_val"),
    Some(@driver.SqlValue::Null),
  )

  // Direct `plan_incremental` unit check: unrelated column update returns `Skip`
  let direct_min_handle = @computations.build_computation_handle_from_binding(
    "direct_min_plan",
    @runtime.ComputationTarget::Property(entity="Pool", property="floor_val"),
    min_schema.resolved_bindings()[0],
    schema=Some(min_schema),
  )
  let unrelated_ev = @storage.RecordMutationEvent::new(
    kind=@core.MutationEventKind::Update,
    record_name="Bid",
    record_id="b-1",
    changed_keys=["unrelated_col"],
  )
  assert_true(
    direct_min_handle.plan_incremental(unrelated_ev)
    is @runtime.IncrementalPlan::Skip(_),
  )
}

///|
async test "v2 Extremum: CompSqlSpyDriver O(1) pushdown, 0-SELECT non-winner delete, 1-LIMIT-1 winner delete, 4D routing (SQLite)" {
  let raw : &@driver.DatabaseDriver = (
    @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
  run_v2_extremum_spy_suite(raw, false)
  raw.close()
}

///|
async test "v2 Extremum: CompSqlSpyDriver O(1) pushdown, 0-SELECT non-winner delete, 1-LIMIT-1 winner delete, & FOR UPDATE (Postgres)" {
  @driver.with_isolated_pg_db("v2_ext_spy", async fn(pg) {
    let raw : &@driver.DatabaseDriver = (pg : &@driver.DatabaseDriver)
    run_v2_extremum_spy_suite(raw, true)
  })
}

///|
/// Verifies factory registration (`build_computation_handle_from_binding`,
/// `build_computation_handle`, `register_builtin_computations`) and all binding
/// modes: `KeyEquiJoin` (including host rekeying & pre-existing source rows),
/// `RelationPath` (inline FK 1:n AND JoinTable n:n), legacy `property_name`,
/// and `Global` (`RealDictionary` with `Decimal` & default value).
async fn run_v2_extremum_bindings_and_types_suite(
  drv : &@driver.DatabaseDriver,
) -> Unit raise Error {
  let team = @core.Entity::new("Team", properties=[
    @core.Property::string("code"),
    @core.Property::int("min_task_prio", nullable=true),
    @core.Property::int("max_task_prio", nullable=true),
    @core.Property::string("latest_task_name", nullable=true),
    @core.Property::decimal(
      "max_tag_weight",
      precision=18,
      scale=6,
      nullable=true,
    ),
    @core.Property::string("min_tag_code", nullable=true),
    @core.Property::boolean("max_flag", nullable=true),
    @core.Property::float("min_ratio", nullable=true),
    @core.Property::decimal("max_big_dec", precision=18, scale=6, nullable=true),
  ])
  let task = @core.Entity::new("Task", properties=[
    @core.Property::string("name", nullable=true),
    @core.Property::int("prio", nullable=true),
    @core.Property::int("created_ms", nullable=true),
    @core.Property::int("tie_seq", nullable=true),
    @core.Property::boolean("flag", nullable=true),
    @core.Property::float("ratio", nullable=true),
    @core.Property::decimal("big_dec", precision=18, scale=6, nullable=true),
  ])
  let tag = @core.Entity::new("Tag", properties=[
    @core.Property::string("code", nullable=true),
    @core.Property::decimal("weight", precision=18, scale=6, nullable=true),
  ])
  let team_tasks = @core.Relation::new(
    name=Some("TeamTasks"),
    source="Team",
    source_property="tasks",
    target="Task",
    target_property="team",
    cardinality=@core.Cardinality::OneToMany,
  )
  let team_tags = @core.Relation::new(
    name=Some("TeamTags"),
    source="Team",
    source_property="tags",
    target="Tag",
    target_property="teams",
    cardinality=@core.Cardinality::ManyToMany,
  )
  let global_max_dec = @core.RealDictionary::new(
    "global_max_big_dec",
    @core.ScalarType::Decimal(precision=18, scale=6),
    default_value=Some(
      @core.DefaultValueSpec::Literal(Json::string("0.000000")),
    ),
  )
  let global_latest_task = @core.RealDictionary::new(
    "global_latest_task",
    @core.ScalarType::String,
  )
  let rel_path_tasks = @core.JoinKeySpec::relation_path("TeamTasks")
  let rel_path_tags = @core.JoinKeySpec::relation_path("TeamTags")
  let base_mod = @core.SchemaModule::new(
    "ext_bind_base",
    entities=[team, task, tag],
    relations=[team_tasks, team_tags],
    dictionaries=[global_max_dec, global_latest_task],
  )
  let rules_mod = @core.SchemaModule::new("ext_bind_rules", computation_bindings=[
    // RelationPath (InlineFkChild 1:n)
    @core.ComputationBinding::new(
      id=Some("team_min_prio"),
      target=@core.BindingTarget::Property(
        record="Team",
        property="min_task_prio",
      ),
      spec=@core.ComputationSpec::Min(
        @core.MinSpec::new(record_name="Task", value_field="prio"),
      ),
      join_key=Some(rel_path_tasks),
    ),
    // Legacy `property_name` (InlineFkChild 1:n)
    @core.ComputationBinding::new(
      id=Some("team_max_prio"),
      target=@core.BindingTarget::Property(
        record="Team",
        property="max_task_prio",
      ),
      spec=@core.ComputationSpec::Max(
        @core.MaxSpec::new(
          record_name="Task",
          property_name=Some("tasks"),
          value_field="prio",
        ),
      ),
    ),
    // LatestBy over RelationPath (InlineFkChild 1:n) with tie_breaker
    @core.ComputationBinding::new(
      id=Some("team_latest_task"),
      target=@core.BindingTarget::Property(
        record="Team",
        property="latest_task_name",
      ),
      spec=@core.ComputationSpec::LatestBy(
        @core.LatestBySpec::new(
          record_name="Task",
          order_field="created_ms",
          value_field="name",
          tie_breaker_field=Some("tie_seq"),
        ),
      ),
      join_key=Some(rel_path_tasks),
    ),
    // Bool Max & Float Min & high-precision Decimal(18,6) Max (> 2^53)
    @core.ComputationBinding::new(
      id=Some("team_max_flag"),
      target=@core.BindingTarget::Property(record="Team", property="max_flag"),
      spec=@core.ComputationSpec::Max(
        @core.MaxSpec::new(record_name="Task", value_field="flag"),
      ),
      join_key=Some(rel_path_tasks),
    ),
    @core.ComputationBinding::new(
      id=Some("team_min_ratio"),
      target=@core.BindingTarget::Property(record="Team", property="min_ratio"),
      spec=@core.ComputationSpec::Min(
        @core.MinSpec::new(record_name="Task", value_field="ratio"),
      ),
      join_key=Some(rel_path_tasks),
    ),
    @core.ComputationBinding::new(
      id=Some("team_max_big_dec"),
      target=@core.BindingTarget::Property(
        record="Team",
        property="max_big_dec",
      ),
      spec=@core.ComputationSpec::Max(
        @core.MaxSpec::new(record_name="Task", value_field="big_dec"),
      ),
      join_key=Some(rel_path_tasks),
    ),
    // RelationPath (JoinTable n:n) Max(Decimal) & Min(Text)
    @core.ComputationBinding::new(
      id=Some("team_max_tag_weight"),
      target=@core.BindingTarget::Property(
        record="Team",
        property="max_tag_weight",
      ),
      spec=@core.ComputationSpec::Max(
        @core.MaxSpec::new(record_name="Tag", value_field="weight"),
      ),
      join_key=Some(rel_path_tags),
    ),
    @core.ComputationBinding::new(
      id=Some("team_min_tag_code"),
      target=@core.BindingTarget::Property(
        record="Team",
        property="min_tag_code",
      ),
      spec=@core.ComputationSpec::Min(
        @core.MinSpec::new(
          record_name="Tag",
          property_name=Some("tags"),
          value_field="code",
        ),
      ),
    ),
    // Global Max(Decimal) with default_value & Global LatestBy(Text)
    @core.ComputationBinding::new(
      id=Some("g_max_big_dec"),
      target=@core.BindingTarget::Global("global_max_big_dec"),
      spec=@core.ComputationSpec::Max(
        @core.MaxSpec::new(record_name="Task", value_field="big_dec"),
      ),
    ),
    @core.ComputationBinding::new(
      id=Some("g_latest_task"),
      target=@core.BindingTarget::Global("global_latest_task"),
      spec=@core.ComputationSpec::LatestBy(
        @core.LatestBySpec::new(
          record_name="Task",
          order_field="created_ms",
          value_field="name",
          tie_breaker_field=Some("tie_seq"),
        ),
      ),
    ),
  ])
  let schema = @core.Schema::compile([base_mod, rules_mod])

  // Verify direct factory builders work for Min, Max, LatestBy (binding & legacy)
  let direct_min = @computations.build_computation_handle(
    "direct_min",
    @runtime.ComputationTarget::Global("global_latest_task"),
    @core.ComputationSpec::Min(
      @core.MinSpec::new(record_name="Task", value_field="prio"),
    ),
    schema=Some(schema),
  )
  assert_eq(direct_min.id(), "direct_min")
  let direct_max = @computations.build_computation_handle_from_binding(
    "direct_max",
    @runtime.ComputationTarget::Property(entity="Team", property="max_big_dec"),
    rules_mod.computation_bindings[5],
    schema=Some(schema),
  )
  assert_eq(direct_max.id(), "direct_max")
  let direct_lb = @computations.build_computation_handle_from_binding(
    "direct_lb",
    @runtime.ComputationTarget::Global("global_latest_task"),
    rules_mod.computation_bindings[9],
    schema=Some(schema),
  )
  assert_eq(direct_lb.id(), "direct_lb")

  let registry = @computations.builtin_computation_registry(schema)
  let ctrl = @runtime.Controller::new(schema, drv, registry~)
  ctrl.setup()

  // Initial Global values: default `"0.000000"` and `Null`
  assert_eq(
    ctrl
    .storage(@kernel.Cap::mint())
    .get_global_value(drv, "global_max_big_dec"),
    Some(ext_dec_sql("0.000000")),
  )
  assert_eq(
    ctrl
    .storage(@kernel.Cap::mint())
    .get_global_value(drv, "global_latest_task"),
    Some(@driver.SqlValue::Null),
  )

  let t1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Team", Map([("code", @driver.SqlValue::Text("A"))]))
  let t1_id = t1.id().unwrap()

  // Insert tasks testing:
  // - NULL order_field ignored
  // - Decimal(18,6) > 2^53 (`999999999999.000001` vs `999999999999.000002`, identical as Double!)
  // - LatestBy tie_breaker: Null vs non-null (`DESC NULLS LAST`) and `id DESC`
  // - Bool `false` -> `true` -> `false`
  // - Float negative vs positive
  let k_null = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Task",
      Map([
        ("team", @driver.SqlValue::Text(t1_id)),
        ("name", @driver.SqlValue::Text("ignored-null")),
        ("prio", @driver.SqlValue::Null),
        ("created_ms", @driver.SqlValue::Null),
        ("tie_seq", @driver.SqlValue::Null),
        ("flag", @driver.SqlValue::Null),
        ("ratio", @driver.SqlValue::Null),
        ("big_dec", @driver.SqlValue::Null),
      ]),
    )
  let _ = k_null
  let t1_row0 = ctrl
    .find_one(
      "Team",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
    )
    .unwrap()
  assert_eq(t1_row0.get("min_task_prio"), Some(@driver.SqlValue::Null))
  assert_eq(t1_row0.get("max_task_prio"), Some(@driver.SqlValue::Null))
  assert_eq(t1_row0.get("latest_task_name"), Some(@driver.SqlValue::Null))
  assert_eq(t1_row0.get("max_big_dec"), Some(@driver.SqlValue::Null))

  // Task A: created_ms=9007199254740993 (> 2^53 to prove lossless 64-bit Int64 metadata!),
  // tie_seq=NULL, big_dec=999999999999.000001, flag=false, ratio=2.5
  let ka = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Task",
      Map([
        ("id", @driver.SqlValue::Text("task-z")),
        ("team", @driver.SqlValue::Text(t1_id)),
        ("name", @driver.SqlValue::Text("alpha-null-tb")),
        ("prio", @driver.SqlValue::Int(10L)),
        ("created_ms", @driver.SqlValue::Int(9007199254740993L)),
        ("tie_seq", @driver.SqlValue::Null),
        ("flag", @driver.SqlValue::Bool(false)),
        ("ratio", @driver.SqlValue::Float(2.5)),
        ("big_dec", ext_dec_sql("999999999999.000001")),
      ]),
    )
  let _ = ka
  // Task B: created_ms=9007199254740993, tie_seq=5 (NON-NULL tie-breaker must beat NULL even though "task-a" < "task-z"!)
  let kb = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Task",
      Map([
        ("id", @driver.SqlValue::Text("task-a")),
        ("team", @driver.SqlValue::Text(t1_id)),
        ("name", @driver.SqlValue::Text("beta-tb5")),
        ("prio", @driver.SqlValue::Int(-5L)),
        ("created_ms", @driver.SqlValue::Int(9007199254740993L)),
        ("tie_seq", @driver.SqlValue::Int(5L)),
        ("flag", @driver.SqlValue::Bool(true)),
        ("ratio", @driver.SqlValue::Float(-1.25)),
        ("big_dec", ext_dec_sql("999999999999.000002")),
      ]),
    )
  let _ = kb
  // Task C: created_ms=9007199254740993, tie_seq=5, id="task-m" > "task-a" -> id DESC breaks tie in favor of "task-m"!
  let kc = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Task",
      Map([
        ("id", @driver.SqlValue::Text("task-m")),
        ("team", @driver.SqlValue::Text(t1_id)),
        ("name", @driver.SqlValue::Text("gamma-id-win")),
        ("prio", @driver.SqlValue::Int(25L)),
        ("created_ms", @driver.SqlValue::Int(9007199254740993L)),
        ("tie_seq", @driver.SqlValue::Int(5L)),
        ("flag", @driver.SqlValue::Bool(false)),
        ("ratio", @driver.SqlValue::Float(0.5)),
        ("big_dec", ext_dec_sql("-500.123456")),
      ]),
    )
  let _ = kc

  let t1_row1 = ctrl
    .find_one(
      "Team",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
    )
    .unwrap()
  assert_eq(t1_row1.get("min_task_prio"), Some(@driver.SqlValue::Int(-5L)))
  assert_eq(t1_row1.get("max_task_prio"), Some(@driver.SqlValue::Int(25L)))
  assert_eq(
    t1_row1.get("latest_task_name"),
    Some(@driver.SqlValue::Text("gamma-id-win")),
  )
  assert_eq(t1_row1.get("max_flag"), Some(@driver.SqlValue::Bool(true)))
  assert_eq(t1_row1.get("min_ratio"), Some(@driver.SqlValue::Float(-1.25)))
  assert_eq(
    t1_row1.get("max_big_dec"),
    Some(ext_dec_sql("999999999999.000002")),
  )
  assert_eq(
    ctrl
    .storage(@kernel.Cap::mint())
    .get_global_value(drv, "global_max_big_dec"),
    Some(ext_dec_sql("999999999999.000002")),
  )
  assert_eq(
    ctrl
    .storage(@kernel.Cap::mint())
    .get_global_value(drv, "global_latest_task"),
    Some(@driver.SqlValue::Text("gamma-id-win")),
  )

  // Delete `task-m` -> `LIMIT 1` must elect `task-a` ("beta-tb5", tie_seq=5 > NULL)!
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "Task",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("task-m")),
    )
  let t1_row2 = ctrl
    .find_one(
      "Team",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
    )
    .unwrap()
  assert_eq(
    t1_row2.get("latest_task_name"),
    Some(@driver.SqlValue::Text("beta-tb5")),
  )
  assert_eq(
    ctrl
    .storage(@kernel.Cap::mint())
    .get_global_value(drv, "global_latest_task"),
    Some(@driver.SqlValue::Text("beta-tb5")),
  )

  // Delete `task-a` -> `LIMIT 1` must elect `task-z` (big_dec drops to `999999999999.000001`, flag drops to `false`)!
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "Task",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("task-a")),
    )
  let t1_row3 = ctrl
    .find_one(
      "Team",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
    )
    .unwrap()
  assert_eq(
    t1_row3.get("latest_task_name"),
    Some(@driver.SqlValue::Text("alpha-null-tb")),
  )
  assert_eq(t1_row3.get("max_flag"), Some(@driver.SqlValue::Bool(false)))
  assert_eq(
    t1_row3.get("max_big_dec"),
    Some(ext_dec_sql("999999999999.000001")),
  )
  assert_eq(
    ctrl
    .storage(@kernel.Cap::mint())
    .get_global_value(drv, "global_max_big_dec"),
    Some(ext_dec_sql("999999999999.000001")),
  )

  // Delete `task-z` -> group becomes empty (only `k_null` remains) -> Global resets to `"0.000000"` & `Null`!
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "Task",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("task-z")),
    )
  assert_eq(
    ctrl
    .storage(@kernel.Cap::mint())
    .get_global_value(drv, "global_max_big_dec"),
    Some(ext_dec_sql("0.000000")),
  )
  assert_eq(
    ctrl
    .storage(@kernel.Cap::mint())
    .get_global_value(drv, "global_latest_task"),
    Some(@driver.SqlValue::Null),
  )

  // --- JoinTable n:n (`TeamTags`) Max(Decimal) & Min(Text `COLLATE "C"` / `BINARY`) ---
  let tag1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Tag",
      Map([
        ("code", @driver.SqlValue::Text("alpha")),
        ("weight", ext_dec_sql("12.345678")),
      ]),
    )
  let tag2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Tag",
      Map([
        ("code", @driver.SqlValue::Text("Zebra")), // ASCII 'Z'(90) < 'a'(97) in BINARY / COLLATE "C"!
        ("weight", ext_dec_sql("99.999999")),
      ]),
    )
  let tag1_id = tag1.id().unwrap()
  let tag2_id = tag2.id().unwrap()
  let l1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation("TeamTags", t1_id, tag1_id)
  let _ = l1
  let l2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation("TeamTags", t1_id, tag2_id)
  let _ = l2
  let t1_tags1 = ctrl
    .find_one(
      "Team",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
    )
    .unwrap()
  assert_eq(t1_tags1.get("max_tag_weight"), Some(ext_dec_sql("99.999999")))
  assert_eq(t1_tags1.get("min_tag_code"), Some(@driver.SqlValue::Text("Zebra")))

  // Update target `tag2.weight` downward (99.999999 -> 5.000000) -> re-elects `tag1` (12.345678)!
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Tag",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tag2_id)),
      Map([("weight", ext_dec_sql("5.000000"))]),
    )
  assert_eq(
    ctrl
    .find_one(
      "Team",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
    )
    .unwrap()
    .get("max_tag_weight"),
    Some(ext_dec_sql("12.345678")),
  )

  // Delete join link `l2` -> `min_tag_code` re-elects `"alpha"`!
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_relation("TeamTags", t1_id, tag2_id)
  assert_eq(
    ctrl
    .find_one(
      "Team",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
    )
    .unwrap()
    .get("min_tag_code"),
    Some(@driver.SqlValue::Text("alpha")),
  )
}

///|
async test "v2 Extremum: bindings (RelationPath inline FK & JoinTable, legacy property_name, Global) & exact scalar total ordering (SQLite)" {
  let drv : &@driver.DatabaseDriver = (
    @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
  run_v2_extremum_bindings_and_types_suite(drv)
  drv.close()
}

///|
async test "v2 Extremum: bindings (RelationPath inline FK & JoinTable, legacy property_name, Global) & exact scalar total ordering (Postgres)" {
  @driver.with_isolated_pg_db("v2_ext_bind", async fn(pg) {
    let drv : &@driver.DatabaseDriver = (pg : &@driver.DatabaseDriver)
    run_v2_extremum_bindings_and_types_suite(drv)
  })
}

///|
/// Independent pure-memory reference oracle row for `Portfolio`.
priv struct OracleExtHost {
  id : String
  mut tenant_id : String
  mut bucket : String
}

///|
/// Independent pure-memory reference oracle row for `Quote`.
priv struct OracleExtQuote {
  id : String
  mut tenant_id : String?
  mut bucket : String?
  mut score : Int64?
  mut price : @core.DecimalValue?
  mut ts : Int64?
  mut seq : Int64?
  mut status : String?
  mut active : Bool
}

///|
priv struct OracleExtHostDerived {
  min_score : @driver.SqlValue
  max_score : @driver.SqlValue
  max_price : @driver.SqlValue
  latest_status : @driver.SqlValue
}

///|
/// Independent pure-memory full relational evaluation oracle for `Portfolio` x `Quote`.
/// Supports controlled fault injection (`inject_fault`) for bad-truth sensitivity self-check.
fn eval_v2_extremum_oracle(
  hosts : Array[OracleExtHost],
  quotes : Array[OracleExtQuote],
  inject_decimal_double_trunc~ : Bool = false,
) -> Map[String, OracleExtHostDerived] {
  let out : Map[String, OracleExtHostDerived] = Map([])
  for h in hosts {
    let mut min_s : Int64? = None
    let mut max_s : Int64? = None
    let mut max_p : @core.DecimalValue? = None
    let mut best_lb : (Int64, Int64?, String, String?)? = None
    for q in quotes {
      if !q.active {
        continue
      }
      match (q.tenant_id, q.bucket) {
        (Some(qt), Some(qb)) if qt == h.tenant_id && qb == h.bucket => ()
        _ => continue
      }
      match q.score {
        Some(sc) => {
          match min_s {
            None => min_s = Some(sc)
            Some(cur) => if sc < cur { min_s = Some(sc) }
          }
          match max_s {
            None => max_s = Some(sc)
            Some(cur) => if sc > cur { max_s = Some(sc) }
          }
        }
        None => ()
      }
      match q.price {
        Some(pr) =>
          match max_p {
            None => max_p = Some(pr)
            Some(cur) =>
              if inject_decimal_double_trunc {
                let pf = ext_dec_to_double(pr)
                let cf = ext_dec_to_double(cur)
                if pf > cf {
                  max_p = Some(pr)
                }
              } else if pr.compare(cur) > 0 {
                max_p = Some(pr)
              }
          }
        None => ()
      }
      match q.ts {
        Some(ts) => {
          let cand = (ts, q.seq, q.id, q.status)
          match best_lb {
            None => best_lb = Some(cand)
            Some((bts, bseq, bid, _)) => {
              let better = if ts != bts {
                ts > bts
              } else {
                let c_seq = match (q.seq, bseq) {
                  (Some(a), Some(b)) =>
                    if a > b {
                      1
                    } else if a < b {
                      -1
                    } else {
                      0
                    }
                  (Some(_), None) => 1
                  (None, Some(_)) => -1
                  (None, None) => 0
                }
                if c_seq != 0 {
                  c_seq > 0
                } else {
                  ext_compare_text(q.id, bid) > 0
                }
              }
              if better {
                best_lb = Some(cand)
              }
            }
          }
        }
        None => ()
      }
    }
    let min_val = match min_s {
      Some(v) => @driver.SqlValue::Int(v)
      None => @driver.SqlValue::Null
    }
    let max_val = match max_s {
      Some(v) => @driver.SqlValue::Int(v)
      None => @driver.SqlValue::Null
    }
    let max_p_val = match max_p {
      Some(d) => @driver.SqlValue::Decimal(d)
      None => @driver.SqlValue::Null
    }
    let lb_val = match best_lb {
      Some((_, _, _, Some(st))) => @driver.SqlValue::Text(st)
      Some((_, _, _, None)) => @driver.SqlValue::Null
      None => @driver.SqlValue::Text("EMPTY")
    }
    out.set(h.id, {
      min_score: min_val,
      max_score: max_val,
      max_price: max_p_val,
      latest_status: lb_val,
    })
  }
  out
}

///|
fn assert_extremum_oracle_matches(
  actual_rows : Array[@storage.Record],
  expected : Map[String, OracleExtHostDerived],
  context : String,
) -> Unit raise Error {
  if actual_rows.length() != expected.length() {
    fail(
      context +
      ": host count mismatch actual=" +
      actual_rows.length().to_string() +
      " expected=" +
      expected.length().to_string(),
    )
  }
  for row in actual_rows {
    let hid = row.id().unwrap()
    let exp = expected.get(hid).unwrap()
    let check_col = fn(col : String, exp_v : @driver.SqlValue) raise Error {
      let act_v = row.get(col).unwrap_or(@driver.SqlValue::Null)
      if !comp_fuzz_sql_eq(Some(act_v), Some(exp_v)) {
        fail(
          context +
          " host=" +
          hid +
          " col=" +
          col +
          " actual=" +
          comp_fuzz_sql_fmt(Some(act_v)) +
          " expected=" +
          comp_fuzz_sql_fmt(Some(exp_v)),
        )
      }
    }
    check_col("min_score", exp.min_score)
    check_col("max_score", exp.max_score)
    check_col("max_price", exp.max_price)
    check_col("latest_status", exp.latest_status)
  }
}

///|
/// Runs deterministic randomized operation sequences over `Portfolio` x `Quote`
/// verifying EVERY step against the independent full relational oracle and
/// reconciling the final state against a fresh from-zero DB initialization!
async fn run_v2_extremum_oracle_seed(
  drv : &@driver.DatabaseDriver,
  seed : Int32,
  steps : Int32,
) -> Unit raise Error {
  let schema = build_v2_extremum_spy_schema()
  let ctrl = @runtime.Controller::new(schema, drv)
  @computations.register_builtin_computations_on_controller(ctrl)
  ctrl.setup()

  let rng = CompFuzzRng::new(seed)
  let tenants = ["T1", "T2"]
  let buckets = ["B1", "B2"]
  let prices = [
    "999999999999.000001", "999999999999.000002", "100.500000", "100.500000", "-25.125000",
    "0.000001", "5000.000000",
  ]
  let statuses : Array[String?] = [
    Some("OPEN"),
    Some("FILLED"),
    Some("CANCELLED"),
    None,
  ]

  let hosts : Array[OracleExtHost] = []
  let quotes : Array[OracleExtQuote] = []
  let mut next_q = 1

  // Seed 4 hosts covering all (tenant, bucket) combinations
  for t in tenants {
    for b in buckets {
      let hrec = ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "Portfolio",
          Map([
            ("tenant_id", @driver.SqlValue::Text(t)),
            ("bucket", @driver.SqlValue::Text(b)),
          ]),
        )
      hosts.push({ id: hrec.id().unwrap(), tenant_id: t, bucket: b, })
    }
  }

  let pick_opt_str = fn(arr : Array[String]) -> String? {
    let r = rng.next_int(arr.length() + 1)
    if r == arr.length() {
      None
    } else {
      Some(arr[r])
    }
  }
  let pick_opt_score = fn() -> Int64? {
    let r = rng.next_int(7)
    if r == 0 {
      None
    } else {
      Some((r - 3).to_int64() * 10L)
    }
  }
  let pick_opt_price = fn() -> @core.DecimalValue? {
    let r = rng.next_int(prices.length() + 1)
    if r == prices.length() {
      None
    } else {
      Some(ext_dec(prices[r]))
    }
  }
  let pick_opt_ts = fn() -> Int64? {
    let r = rng.next_int(5)
    if r == 0 {
      None
    } else {
      Some(r.to_int64() * 100L)
    }
  }
  let pick_opt_seq = fn() -> Int64? {
    let r = rng.next_int(4)
    if r == 0 {
      None
    } else {
      Some(r.to_int64())
    }
  }

  for step = 0; step < steps; step = step + 1 {
    let op = if quotes.length() == 0 { 0 } else { rng.next_int(10) }
    if op <= 3 {
      // Create Quote
      let qt = pick_opt_str(tenants)
      let qb = pick_opt_str(buckets)
      let sc = pick_opt_score()
      let pr = pick_opt_price()
      let ts = pick_opt_ts()
      let sq = pick_opt_seq()
      let st = statuses[rng.next_int(statuses.length())]
      let act = rng.chance(1, 2)
      let qid = "q-" + next_q.to_string()
      next_q = next_q + 1
      let fields : Map[String, @driver.SqlValue] = Map([
        ("id", @driver.SqlValue::Text(qid)),
        (
          "tenant_id",
          match qt {
            Some(s) => @driver.SqlValue::Text(s)
            None => @driver.SqlValue::Null
          },
        ),
        (
          "bucket",
          match qb {
            Some(s) => @driver.SqlValue::Text(s)
            None => @driver.SqlValue::Null
          },
        ),
        (
          "score",
          match sc {
            Some(v) => @driver.SqlValue::Int(v)
            None => @driver.SqlValue::Null
          },
        ),
        (
          "price",
          match pr {
            Some(d) => @driver.SqlValue::Decimal(d)
            None => @driver.SqlValue::Null
          },
        ),
        (
          "ts",
          match ts {
            Some(v) => @driver.SqlValue::Int(v)
            None => @driver.SqlValue::Null
          },
        ),
        (
          "seq",
          match sq {
            Some(v) => @driver.SqlValue::Int(v)
            None => @driver.SqlValue::Null
          },
        ),
        (
          "status",
          match st {
            Some(s) => @driver.SqlValue::Text(s)
            None => @driver.SqlValue::Null
          },
        ),
        ("active", @driver.SqlValue::Bool(act)),
        ("memo", @driver.SqlValue::Text("m-" + step.to_string())),
      ])
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact("Quote", fields)
      quotes.push({
        id: qid,
        tenant_id: qt,
        bucket: qb,
        score: sc,
        price: pr,
        ts,
        seq: sq,
        status: st,
        active: act,
      })
    } else if op <= 6 {
      // Update Quote (cross-group move, value change, null toggle, active toggle, or unrelated memo)
      let idx = rng.next_int(quotes.length())
      let q = quotes[idx]
      let sub = rng.next_int(6)
      if sub == 0 {
        // Cross-group migration
        let nt = pick_opt_str(tenants)
        let nb = pick_opt_str(buckets)
        let _ = ctrl
          .test_writer(@test_support.TestCap::mint())
          .update_fact(
            "Quote",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(q.id)),
            Map([
              (
                "tenant_id",
                match nt {
                  Some(s) => @driver.SqlValue::Text(s)
                  None => @driver.SqlValue::Null
                },
              ),
              (
                "bucket",
                match nb {
                  Some(s) => @driver.SqlValue::Text(s)
                  None => @driver.SqlValue::Null
                },
              ),
            ]),
          )
        q.tenant_id = nt
        q.bucket = nb
      } else if sub == 1 {
        // Score & Price change
        let nsc = pick_opt_score()
        let npr = pick_opt_price()
        let _ = ctrl
          .test_writer(@test_support.TestCap::mint())
          .update_fact(
            "Quote",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(q.id)),
            Map([
              (
                "score",
                match nsc {
                  Some(v) => @driver.SqlValue::Int(v)
                  None => @driver.SqlValue::Null
                },
              ),
              (
                "price",
                match npr {
                  Some(d) => @driver.SqlValue::Decimal(d)
                  None => @driver.SqlValue::Null
                },
              ),
            ]),
          )
        q.score = nsc
        q.price = npr
      } else if sub == 2 {
        // LatestBy value-only update (`status`)
        let nst = statuses[rng.next_int(statuses.length())]
        let _ = ctrl
          .test_writer(@test_support.TestCap::mint())
          .update_fact(
            "Quote",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(q.id)),
            Map([
              (
                "status",
                match nst {
                  Some(s) => @driver.SqlValue::Text(s)
                  None => @driver.SqlValue::Null
                },
              ),
            ]),
          )
        q.status = nst
      } else if sub == 3 {
        // LatestBy order & tie-breaker update
        let nts = pick_opt_ts()
        let nsq = pick_opt_seq()
        let _ = ctrl
          .test_writer(@test_support.TestCap::mint())
          .update_fact(
            "Quote",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(q.id)),
            Map([
              (
                "ts",
                match nts {
                  Some(v) => @driver.SqlValue::Int(v)
                  None => @driver.SqlValue::Null
                },
              ),
              (
                "seq",
                match nsq {
                  Some(v) => @driver.SqlValue::Int(v)
                  None => @driver.SqlValue::Null
                },
              ),
            ]),
          )
        q.ts = nts
        q.seq = nsq
      } else if sub == 4 {
        // Toggle `active` filter
        let nact = !q.active
        let _ = ctrl
          .test_writer(@test_support.TestCap::mint())
          .update_fact(
            "Quote",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(q.id)),
            Map([("active", @driver.SqlValue::Bool(nact))]),
          )
        q.active = nact
      } else {
        // Unrelated `memo` update (4D pruned!)
        let _ = ctrl
          .test_writer(@test_support.TestCap::mint())
          .update_fact(
            "Quote",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(q.id)),
            Map([("memo", @driver.SqlValue::Text("u-" + step.to_string()))]),
          )
      }
    } else if op <= 8 {
      // Delete Quote
      let idx = rng.next_int(quotes.length())
      let removed = quotes.remove(idx)
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .delete_fact(
          "Quote",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(removed.id)),
        )
    } else {
      // Host rekey (`Portfolio.tenant_id` / `bucket` changed -> FullRecompute + refresh winner metadata!)
      let hidx = rng.next_int(hosts.length())
      let h = hosts[hidx]
      let nt = tenants[rng.next_int(tenants.length())]
      let nb = buckets[rng.next_int(buckets.length())]
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .update_fact(
          "Portfolio",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(h.id)),
          Map([
            ("tenant_id", @driver.SqlValue::Text(nt)),
            ("bucket", @driver.SqlValue::Text(nb)),
          ]),
        )
      h.tenant_id = nt
      h.bucket = nb
    }

    let expected = eval_v2_extremum_oracle(hosts, quotes)
    let actual_rows = ctrl.find_records("Portfolio")
    assert_extremum_oracle_matches(
      actual_rows,
      expected,
      "extremum-oracle seed=" + seed.to_string() + " step=" + step.to_string(),
    )
    // Verify downstream Global Max cascade over derived `Portfolio.max_price`
    let mut exp_global_peak : @core.DecimalValue? = None
    expected.each(fn(_hid, d) {
      match d.max_price {
        @driver.SqlValue::Decimal(v) =>
          match exp_global_peak {
            None => exp_global_peak = Some(v)
            Some(cur) => if v.compare(cur) > 0 { exp_global_peak = Some(v) }
          }
        _ => ()
      }
    })
    let exp_global_sql : @driver.SqlValue = match exp_global_peak {
      Some(v) => @driver.SqlValue::Decimal(v)
      None => @driver.SqlValue::Null
    }
    let act_global_sql = ctrl
      .storage(@kernel.Cap::mint())
      .get_global_value(drv, "global_peak_portfolio_price")
    if !comp_fuzz_sql_eq(act_global_sql, Some(exp_global_sql)) {
      fail(
        "extremum-global-cascade seed=" +
        seed.to_string() +
        " step=" +
        step.to_string() +
        " actual=" +
        comp_fuzz_sql_fmt(act_global_sql) +
        " expected=" +
        comp_fuzz_sql_fmt(Some(exp_global_sql)),
      )
    }
  }

  // Fresh-DB from-zero full initialization reconciliation!
  let fresh_drv : &@driver.DatabaseDriver = (
    @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
  let fresh_storage = @storage.ERStorage::new(schema, @driver.Dialect::Sqlite)
  fresh_storage.setup(fresh_drv)
  let dummy_events : Array[@storage.RecordMutationEvent] = []
  for h in hosts {
    let _ = fresh_storage.create(
      @kernel.Cap::mint(),
      fresh_drv,
      "Portfolio",
      Map([
        ("id", @driver.SqlValue::Text(h.id)),
        ("tenant_id", @driver.SqlValue::Text(h.tenant_id)),
        ("bucket", @driver.SqlValue::Text(h.bucket)),
        ("latest_status", @driver.SqlValue::Null),
      ]),
      dummy_events,
    )
  }
  for q in quotes {
    let _ = fresh_storage.create(
      @kernel.Cap::mint(),
      fresh_drv,
      "Quote",
      Map([
        ("id", @driver.SqlValue::Text(q.id)),
        (
          "tenant_id",
          match q.tenant_id {
            Some(s) => @driver.SqlValue::Text(s)
            None => @driver.SqlValue::Null
          },
        ),
        (
          "bucket",
          match q.bucket {
            Some(s) => @driver.SqlValue::Text(s)
            None => @driver.SqlValue::Null
          },
        ),
        (
          "score",
          match q.score {
            Some(v) => @driver.SqlValue::Int(v)
            None => @driver.SqlValue::Null
          },
        ),
        (
          "price",
          match q.price {
            Some(d) => @driver.SqlValue::Decimal(d)
            None => @driver.SqlValue::Null
          },
        ),
        (
          "ts",
          match q.ts {
            Some(v) => @driver.SqlValue::Int(v)
            None => @driver.SqlValue::Null
          },
        ),
        (
          "seq",
          match q.seq {
            Some(v) => @driver.SqlValue::Int(v)
            None => @driver.SqlValue::Null
          },
        ),
        (
          "status",
          match q.status {
            Some(s) => @driver.SqlValue::Text(s)
            None => @driver.SqlValue::Null
          },
        ),
        ("active", @driver.SqlValue::Bool(q.active)),
      ]),
      dummy_events,
    )
  }
  let fresh_ctrl = @runtime.Controller::new(schema, fresh_drv)
  @computations.register_builtin_computations_on_controller(fresh_ctrl)
  fresh_ctrl.setup()
  let fresh_rows = fresh_ctrl.find_records("Portfolio")
  let final_expected = eval_v2_extremum_oracle(hosts, quotes)
  assert_extremum_oracle_matches(
    fresh_rows,
    final_expected,
    "extremum-fresh-db seed=" + seed.to_string(),
  )
  fresh_drv.close()
}

///|
async test "v2 Extremum: independent full relational oracle + fresh-DB reconciliation (SQLite, 10 seeds x 40 steps)" {
  for seed = 1; seed <= 10; seed = seed + 1 {
    let drv : &@driver.DatabaseDriver = (
      @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
    run_v2_extremum_oracle_seed(drv, seed, 40)
    drv.close()
  }
}

///|
async test "v2 Extremum: independent full relational oracle + fresh-DB reconciliation (Postgres, 4 seeds x 35 steps)" {
  for i = 1; i <= 4; i = i + 1 {
    let seed = 100 + i
    @driver.with_isolated_pg_db("v2_ext_oracle_" + i.to_string(), async fn(pg) {
      let drv : &@driver.DatabaseDriver = (pg : &@driver.DatabaseDriver)
      run_v2_extremum_oracle_seed(drv, seed, 35)
    })
  }
}

///|
/// Bad-truth sensitivity self-check:
/// Proves the extremum oracle and `CompSqlSpyDriver` immediately reject:
/// 1. Stale winner left behind on winner deletion (omitted re-election);
/// 2. Spurious source-table `SELECT` on non-winner deletion;
/// 3. `Decimal(18, 6)` precision truncation via IEEE 754 `Double`.
async test "v2 Extremum: bad-truth injection self-check (stale delete, spurious non-winner SELECT, Decimal Double truncation)" {
  // --- Fault 1: Stale winner on delete (old max 100 remains after deleting 100 while 40 survives) ---
  let hosts : Array[OracleExtHost] = [
    { id: "h1", tenant_id: "T1", bucket: "B1", },
  ]
  let quotes_after_delete : Array[OracleExtQuote] = [
    {
      id: "q1",
      tenant_id: Some("T1"),
      bucket: Some("B1"),
      score: Some(40L),
      price: Some(ext_dec("999999999999.000001")),
      ts: Some(100L),
      seq: Some(1L),
      status: Some("OPEN"),
      active: true,
    },
  ]
  let true_expected = eval_v2_extremum_oracle(hosts, quotes_after_delete)
  let stale_actual : Array[@storage.Record] = [
    @storage.Record::new(
      fields=Map([
        ("id", @driver.SqlValue::Text("h1")),
        ("min_score", @driver.SqlValue::Int(40L)),
        ("max_score", @driver.SqlValue::Int(100L)), // injected stale winner!
        ("max_price", ext_dec_sql("999999999999.000001")),
        ("latest_status", @driver.SqlValue::Text("OPEN")),
      ]),
    ),
  ]
  let mut caught_stale = false
  assert_extremum_oracle_matches(stale_actual, true_expected, "fault-stale") catch {
    _ => caught_stale = true
  }
  assert_true(caught_stale)

  // --- Fault 2: Spurious source-table SELECT on non-winner delete ---
  let raw : &@driver.DatabaseDriver = (
    @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
  let spy = CompSqlSpyDriver::new(raw)
  let drv : &@driver.DatabaseDriver = (spy : &@driver.DatabaseDriver)
  let schema = build_v2_single_max_spy_schema()
  let ctrl = @runtime.Controller::new(schema, drv)
  @computations.register_builtin_computations_on_controller(ctrl)
  ctrl.setup()
  let b = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Bucket", Map([]))
  let bid = b.id().unwrap()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Sample",
      Map([
        ("bucket_id", @driver.SqlValue::Text(bid)),
        ("val", @driver.SqlValue::Int(100L)),
        ("valid", @driver.SqlValue::Bool(true)),
      ]),
    )
  let low = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Sample",
      Map([
        ("bucket_id", @driver.SqlValue::Text(bid)),
        ("val", @driver.SqlValue::Int(10L)),
        ("valid", @driver.SqlValue::Bool(true)),
      ]),
    )
  spy.reset()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "Sample",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(low.id().unwrap())),
    )
  // Real implementation: 0 post-write source SELECTs on non-winner delete
  assert_eq(spy.count_selects_after_write_on("Sample"), 0)
  // Inject spurious post-write source SELECT (simulating pseudo-incremental scan on non-winner delete)
  spy.entries.push({
    sql: "SELECT \"id\", \"val\" FROM \"Sample\" WHERE \"bucket_id\" = ?",
    in_tx: true,
  })
  assert_true(spy.count_selects_after_write_on("Sample") > 0)
  drv.close()

  // --- Fault 3: Decimal(18,6) Double truncation loses `.000002 > .000001` ---
  let quotes_dec : Array[OracleExtQuote] = [
    {
      id: "q1",
      tenant_id: Some("T1"),
      bucket: Some("B1"),
      score: Some(10L),
      price: Some(ext_dec("999999999999.000001")),
      ts: Some(100L),
      seq: Some(1L),
      status: Some("A"),
      active: true,
    },
    {
      id: "q2",
      tenant_id: Some("T1"),
      bucket: Some("B1"),
      score: Some(20L),
      price: Some(ext_dec("999999999999.000002")),
      ts: Some(200L),
      seq: Some(1L),
      status: Some("B"),
      active: true,
    },
  ]
  let exact_exp = eval_v2_extremum_oracle(hosts, quotes_dec)
  let faulty_exp = eval_v2_extremum_oracle(
    hosts,
    quotes_dec,
    inject_decimal_double_trunc=true,
  )
  // Exact oracle picks .000002; Double-truncated oracle stays stuck at .000001!
  assert_eq(
    exact_exp.get("h1").unwrap().max_price,
    ext_dec_sql("999999999999.000002"),
  )
  assert_eq(
    faulty_exp.get("h1").unwrap().max_price,
    ext_dec_sql("999999999999.000001"),
  )
  let faulty_row : Array[@storage.Record] = [
    @storage.Record::new(
      fields=Map([
        ("id", @driver.SqlValue::Text("h1")),
        ("min_score", @driver.SqlValue::Int(10L)),
        ("max_score", @driver.SqlValue::Int(20L)),
        ("max_price", faulty_exp.get("h1").unwrap().max_price),
        ("latest_status", @driver.SqlValue::Text("B")),
      ]),
    ),
  ]
  let mut caught_dec = false
  assert_extremum_oracle_matches(faulty_row, exact_exp, "fault-dec-trunc") catch {
    _ => caught_dec = true
  }
  assert_true(caught_dec)
}
