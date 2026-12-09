///|
/// Axiom v2 Set-Based Parameterized SQL Backfill & Keyset Resume Contract Suite (`M-03`):
/// - `[C02-07]` (`M-03.1`): Set-based parameterized SQL backfill for newly added fact defaults
///   (`Literal` incl. `Decimal`, `NowMs`) and white-box AST derived operators (`Lookup` single &
///   multi-column `Properties`, `Keyed GroupBy` `Count`/`Summation`/`WeightedSummation`/`Average`/
///   `Every`/`Any`, and semilattice `Min`/`Max`/`LatestBy`) with `MigrationExecutionStats` white-box
///   tracking, SQL spy proof of zero host full-table scan, 3VL `NULL`/`Decimal`/empty-group/
///   `FilteredEntity` parity against a fresh-DB oracle, internal `_RealDictionary_` cache invalidation
///   & post-migration incremental write convergence, and `R-05` explicit fallback safety (SQLite + PG 18.4).

///|
priv struct C0207SqlSpyState {
  queries : Array[(String, Int32)]
  executes : Array[String]
  mut active : Bool
}

///|
priv struct C0207SqlSpyDriver {
  inner : &@driver.DatabaseDriver
  state : C0207SqlSpyState
}

///|
priv struct C0207SqlSpyTxConn {
  inner : &@driver.TransactionConn
  state : C0207SqlSpyState
}

///|
fn C0207SqlSpyDriver::wrap(
  inner : &@driver.DatabaseDriver,
) -> C0207SqlSpyDriver {
  { inner, state: { queries: [], executes: [], active: false, }, }
}

///|
fn C0207SqlSpyDriver::start_capture(self : C0207SqlSpyDriver) -> Unit {
  self.state.queries.clear()
  self.state.executes.clear()
  self.state.active = true
}

///|
fn C0207SqlSpyDriver::stop_capture(self : C0207SqlSpyDriver) -> Unit {
  self.state.active = false
}

///|
fn C0207SqlSpyDriver::count_row_scan_selects_on_table(
  self : C0207SqlSpyDriver,
  table_name : String,
) -> Int32 {
  let needle = "FROM \"" + table_name + "\""
  let mut cnt : Int32 = 0
  for pair in self.state.queries {
    let sql = pair.0
    if sql.has_prefix("SELECT") &&
      sql.contains(needle) &&
      !sql.has_prefix("SELECT COUNT(") {
      cnt = cnt + 1
    }
  }
  cnt
}

///|
fn C0207SqlSpyDriver::count_selects_on_table(
  self : C0207SqlSpyDriver,
  table_name : String,
) -> Int32 {
  let needle = "FROM \"" + table_name + "\""
  let mut cnt : Int32 = 0
  for pair in self.state.queries {
    let sql = pair.0
    if sql.has_prefix("SELECT") && sql.contains(needle) {
      cnt = cnt + 1
    }
  }
  cnt
}

///|
fn C0207SqlSpyDriver::count_updates_on_table(
  self : C0207SqlSpyDriver,
  table_name : String,
) -> Int32 {
  let needle = "UPDATE \"" + table_name + "\""
  let mut cnt : Int32 = 0
  for sql in self.state.executes {
    if sql.has_prefix(needle) {
      cnt = cnt + 1
    }
  }
  cnt
}

///|
impl @driver.TransactionConn for C0207SqlSpyTxConn with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for C0207SqlSpyTxConn with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for C0207SqlSpyTxConn with fn query(
  self,
  sql,
  params,
) {
  let rows = self.inner.query(sql, params)
  if self.state.active {
    self.state.queries.push((sql, rows.length()))
  }
  rows
}

///|
impl @driver.TransactionConn for C0207SqlSpyTxConn with fn execute(
  self,
  sql,
  params,
) {
  let res = self.inner.execute(sql, params)
  if self.state.active {
    self.state.executes.push(sql)
  }
  res
}

///|
impl @driver.TransactionConn for C0207SqlSpyTxConn with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for C0207SqlSpyTxConn with fn release_savepoint(
  self,
  name,
) {
  self.inner.release_savepoint(name)
}

///|
impl @driver.TransactionConn for C0207SqlSpyTxConn with fn rollback_to_savepoint(
  self,
  name,
) {
  self.inner.rollback_to_savepoint(name)
}

///|
impl @driver.DatabaseDriver for C0207SqlSpyDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for C0207SqlSpyDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for C0207SqlSpyDriver with fn query(
  self,
  sql,
  params,
) {
  let rows = self.inner.query(sql, params)
  if self.state.active {
    self.state.queries.push((sql, rows.length()))
  }
  rows
}

///|
impl @driver.DatabaseDriver for C0207SqlSpyDriver with fn execute(
  self,
  sql,
  params,
) {
  let res = self.inner.execute(sql, params)
  if self.state.active {
    self.state.executes.push(sql)
  }
  res
}

///|
impl @driver.DatabaseDriver for C0207SqlSpyDriver with fn begin_transaction(
  self,
  isolation,
) {
  let inner_tx = self.inner.begin_transaction(isolation)
  C0207SqlSpyTxConn::{ inner: inner_tx, state: self.state, }
}

///|
impl @driver.DatabaseDriver for C0207SqlSpyDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for C0207SqlSpyDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for C0207SqlSpyDriver with fn close(self) {
  self.inner.close()
}

///|
impl @driver.DatabaseDriver for C0207SqlSpyDriver with fn try_acquire_advisory_lock(
  self,
  key,
) {
  self.inner.try_acquire_advisory_lock(key)
}

///|
fn c0207_dec(s : String) -> @core.DecimalValue {
  @core.DecimalValue::from_string(s) catch {
    _ => abort("invalid decimal literal in C02-07 test: " + s)
  }
}

///|
fn c0207_approve_all(diff : MigrationDiff) -> MigrationDiff {
  let decisions : Array[MigrationDecision] = []
  for req in diff.required_decisions {
    match req {
      MigrationDecisionRequirement::Computation(
        id~,
        data_context~,
        recommended_decision~,
        ..
      ) =>
        decisions.push(
          MigrationDecision::Computation(
            id~,
            data_context~,
            decision=match recommended_decision {
              ComputationDecisionKind::Unrebuildable =>
                ComputationDecisionKind::Unrebuildable
              _ => ComputationDecisionKind::Changed
            },
            reason="C02-07 approved",
          ),
        )
      _ => ()
    }
  }
  approve_migration_diff(diff, decisions)
}

///|
/// Canonicalizes a `@driver.SqlValue` into a deterministic string representation for
/// strict cross-DB / migrated-vs-fresh-oracle field-by-field assertions.
fn c0207_canon_val(v : @driver.SqlValue?) -> String {
  match v {
    None | Some(@driver.SqlValue::Null) => "NULL"
    Some(@driver.SqlValue::Bool(b)) => "B:" + b.to_string()
    Some(@driver.SqlValue::Int(i)) => "I:" + i.to_string()
    Some(@driver.SqlValue::Float(f)) => {
      let clean = if f == 0.0 { 0.0 } else { f }
      "F:" + clean.to_string()
    }
    Some(@driver.SqlValue::Decimal(d)) => "D:" + d.to_string()
    Some(@driver.SqlValue::Text(s)) => "T:" + s
    Some(@driver.SqlValue::Bytes(bs)) => "X:" + bs.length().to_string()
  }
}

///|
async fn c0207_snapshot_entity(
  ctrl : @runtime.Controller,
  entity_name : String,
  fields : Array[String],
) -> Array[String] {
  let rows = ctrl.find_records(
    entity_name,
    modifier=Some(
      @storage.Modifier::new(order_by=[@storage.OrderBy::asc("id")]),
    ),
  )
  let out : Array[String] = []
  for r in rows {
    let parts : Array[String] = []
    for f in fields {
      parts.push(f + "=" + c0207_canon_val(r.get(f)))
    }
    out.push(parts.join("|"))
  }
  out
}

///|
fn c0207_build_defaults_v1_schema() -> @core.Schema {
  let account = @core.Entity::new("Account", properties=[
    @core.Property::new(
      "code",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
  ])
  let order = @core.Entity::new("Order", properties=[
    @core.Property::new(
      "account_id",
      @core.PropertyKind::Scalar(@core.ScalarType::Id),
    ),
    @core.Property::new(
      "subtotal",
      @core.PropertyKind::Scalar(
        @core.ScalarType::Decimal(precision=12, scale=2),
      ),
    ),
  ])
  @core.Schema::new(entities=[account, order]) catch {
    err =>
      abort("c0207_build_defaults_v1_schema failed: " + @debug.to_string(err))
  }
}

///|
fn c0207_build_defaults_v2_schema() -> @core.Schema {
  let account_join = @core.JoinKeySpec::equi_join([
    @core.KeyEquiJoinPair::new(host_property="id", source_property="account_id"),
  ])
  let account = @core.Entity::new("Account", properties=[
    @core.Property::new(
      "code",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    @core.Property::new(
      "us_eligible_count",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      default_value=Some(@core.DefaultValueSpec::Literal(Json::number(0.0))),
    ),
    @core.Property::new(
      "total_tax_rate",
      @core.PropertyKind::Scalar(
        @core.ScalarType::Decimal(precision=10, scale=4),
      ),
      default_value=Some(
        @core.DefaultValueSpec::Literal(Json::string("0.0000")),
      ),
    ),
  ])
  let order = @core.Entity::new("Order", properties=[
    @core.Property::new(
      "account_id",
      @core.PropertyKind::Scalar(@core.ScalarType::Id),
    ),
    @core.Property::new(
      "subtotal",
      @core.PropertyKind::Scalar(
        @core.ScalarType::Decimal(precision=12, scale=2),
      ),
    ),
    @core.Property::new(
      "tax_rate",
      @core.PropertyKind::Scalar(
        @core.ScalarType::Decimal(precision=6, scale=4),
      ),
      default_value=Some(
        @core.DefaultValueSpec::Literal(Json::string("0.0825")),
      ),
    ),
    @core.Property::new(
      "region",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      default_value=Some(@core.DefaultValueSpec::Literal(Json::string("US"))),
    ),
    @core.Property::new(
      "migrated_at",
      @core.PropertyKind::Scalar(@core.ScalarType::Timestamp),
      default_value=Some(@core.DefaultValueSpec::NowMs),
    ),
    @core.Property::new(
      "is_eligible",
      @core.PropertyKind::Scalar(@core.ScalarType::Boolean),
      default_value=Some(@core.DefaultValueSpec::Literal(Json::boolean(true))),
    ),
  ])
  let base_mod = @core.SchemaModule::new("base", entities=[account, order])
  let metrics_mod = @core.SchemaModule::new("metrics", computation_bindings=[
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Property(
        record="Account",
        property="us_eligible_count",
      ),
      spec=@core.ComputationSpec::Count(
        @core.CountSpec::new(
          record_name="Order",
          match_exp=Some(
            @core.BoolExp::and_(
              @core.BoolExp::atom(
                "region",
                @core.MatchOp::Eq(Json::string("US")),
              ),
              @core.BoolExp::atom(
                "is_eligible",
                @core.MatchOp::Eq(Json::boolean(true)),
              ),
            ),
          ),
        ),
      ),
      join_key=Some(account_join),
    ),
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Property(
        record="Account",
        property="total_tax_rate",
      ),
      spec=@core.ComputationSpec::Summation(
        @core.SummationSpec::new(record_name="Order", value_field="tax_rate"),
      ),
      join_key=Some(account_join),
    ),
  ])
  @core.Schema::compile([base_mod, metrics_mod]) catch {
    err =>
      abort("c0207_build_defaults_v2_schema failed: " + @debug.to_string(err))
  }
}

///|
async fn run_c02_07_fact_defaults_on_driver(
  mig_raw : &@driver.DatabaseDriver,
  fresh_raw : &@driver.DatabaseDriver,
) -> Unit {
  let fixed_now : Int64 = 1700001234567L
  let engine = MigrationEngine::new()

  // 1. Setup V1 on migrated DB and seed rows
  let spy = C0207SqlSpyDriver::wrap(mig_raw)
  let s_v1 = c0207_build_defaults_v1_schema()
  let c_v1 = @runtime.Controller::new(
    s_v1,
    spy,
    clock=@runtime.ManualClock::new(initial_ms=fixed_now),
  )
  let _ = engine.setup(c_v1, options=SetupMigrationOptions::install())
  let _ = c_v1.create_fact(
    "Account",
    Map([
      ("id", @driver.SqlValue::Text("a1")),
      ("code", @driver.SqlValue::Text("A1")),
    ]),
  )
  let _ = c_v1.create_fact(
    "Account",
    Map([
      ("id", @driver.SqlValue::Text("a2")),
      ("code", @driver.SqlValue::Text("A2")),
    ]),
  )
  let _ = c_v1.create_fact(
    "Account",
    Map([
      ("id", @driver.SqlValue::Text("a3")),
      ("code", @driver.SqlValue::Text("A3")),
    ]),
  )
  let seed_orders : Array[(String, String, String)] = [
    ("o1", "a1", "100.00"),
    ("o2", "a1", "250.50"),
    ("o3", "a1", "15.25"),
    ("o4", "a2", "99.99"),
    ("o5", "a2", "42.00"),
  ]
  for item in seed_orders {
    let _ = c_v1.create_fact(
      "Order",
      Map([
        ("id", @driver.SqlValue::Text(item.0)),
        ("account_id", @driver.SqlValue::Text(item.1)),
        ("subtotal", @driver.SqlValue::Decimal(c0207_dec(item.2))),
      ]),
    )
  }

  // 2. Migrate V1 -> V2 under SQL spy capture
  let s_v2 = c0207_build_defaults_v2_schema()
  let c_v2 = @runtime.Controller::new(
    s_v2,
    spy,
    clock=@runtime.ManualClock::new(initial_ms=fixed_now),
  )
  @computations.register_builtin_computations_on_controller(c_v2)
  let diff = engine.generate_migration_diff(c_v2)
  let approved = c0207_approve_all(diff)

  spy.start_capture()
  let plan = engine.migrate(
    c_v2,
    options=MigrationOptions::new(approved_diff=Some(approved)),
  )
  spy.stop_capture()

  // 4 fact default backfills (tax_rate, region, migrated_at, is_eligible) + 2 downstream aggregates
  assert_eq(plan.fact_property_backfills.length(), 4)
  assert_eq(plan.execution_stats.set_based_sql_backfills, 6)
  assert_eq(plan.execution_stats.keyset_batches_executed, 0)
  assert_eq(plan.execution_stats.used_batched_short_tx, false)
  // Prove zero full-table row-scan SELECTs against Order or Account during set-based SQL backfill!
  assert_eq(spy.count_row_scan_selects_on_table("Order"), 0)
  assert_eq(spy.count_selects_on_table("Account"), 0)
  assert_eq(spy.count_updates_on_table("Order"), 4)
  assert_eq(spy.count_updates_on_table("Account"), 2)

  // 3. Build independent fresh-DB V2 oracle with identical fact rows
  let c_fresh = @runtime.Controller::new(
    s_v2,
    fresh_raw,
    clock=@runtime.ManualClock::new(initial_ms=fixed_now),
  )
  @computations.register_builtin_computations_on_controller(c_fresh)
  let _ = engine.setup(c_fresh, options=SetupMigrationOptions::install())
  let _ = c_fresh.create_fact(
    "Account",
    Map([
      ("id", @driver.SqlValue::Text("a1")),
      ("code", @driver.SqlValue::Text("A1")),
    ]),
  )
  let _ = c_fresh.create_fact(
    "Account",
    Map([
      ("id", @driver.SqlValue::Text("a2")),
      ("code", @driver.SqlValue::Text("A2")),
    ]),
  )
  let _ = c_fresh.create_fact(
    "Account",
    Map([
      ("id", @driver.SqlValue::Text("a3")),
      ("code", @driver.SqlValue::Text("A3")),
    ]),
  )
  for item in seed_orders {
    let _ = c_fresh.create_fact(
      "Order",
      Map([
        ("id", @driver.SqlValue::Text(item.0)),
        ("account_id", @driver.SqlValue::Text(item.1)),
        ("subtotal", @driver.SqlValue::Decimal(c0207_dec(item.2))),
        ("tax_rate", @driver.SqlValue::Decimal(c0207_dec("0.0825"))),
        ("region", @driver.SqlValue::Text("US")),
        ("migrated_at", @driver.SqlValue::Int(fixed_now)),
        ("is_eligible", @driver.SqlValue::Bool(true)),
      ]),
    )
  }

  let order_fields = [
    "id", "account_id", "subtotal", "tax_rate", "region", "migrated_at", "is_eligible",
  ]
  let acct_fields = ["id", "code", "us_eligible_count", "total_tax_rate"]
  assert_eq(
    c0207_snapshot_entity(c_v2, "Order", order_fields),
    c0207_snapshot_entity(c_fresh, "Order", order_fields),
  )
  assert_eq(
    c0207_snapshot_entity(c_v2, "Account", acct_fields),
    c0207_snapshot_entity(c_fresh, "Account", acct_fields),
  )

  // Verify exact expected values explicitly (not just equality against empty/zero)
  let a1_post = c_v2
    .find_one(
      "Account",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("a1")),
    )
    .unwrap()
  assert_eq(a1_post.get("us_eligible_count"), Some(@driver.SqlValue::Int(3L)))
  assert_eq(
    a1_post.get("total_tax_rate"),
    Some(@driver.SqlValue::Decimal(c0207_dec("0.2475"))),
  )
  let a3_post = c_v2
    .find_one(
      "Account",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("a3")),
    )
    .unwrap()
  assert_eq(a3_post.get("us_eligible_count"), Some(@driver.SqlValue::Int(0L)))
  assert_eq(
    a3_post.get("total_tax_rate"),
    Some(@driver.SqlValue::Decimal(c0207_dec("0.0000"))),
  )

  // 4. Post-migration live incremental writes on BOTH migrated and fresh controllers
  for ctrl in [c_v2, c_fresh] {
    let _ = ctrl.create_fact(
      "Order",
      Map([
        ("id", @driver.SqlValue::Text("o6")),
        ("account_id", @driver.SqlValue::Text("a3")),
        ("subtotal", @driver.SqlValue::Decimal(c0207_dec("50.00"))),
        ("tax_rate", @driver.SqlValue::Decimal(c0207_dec("0.1000"))),
        ("region", @driver.SqlValue::Text("US")),
        ("migrated_at", @driver.SqlValue::Int(fixed_now + 100L)),
        ("is_eligible", @driver.SqlValue::Bool(true)),
      ]),
    )
    let _ = ctrl.update_fact(
      "Order",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("o1")),
      Map([
        ("region", @driver.SqlValue::Text("EU")),
        ("tax_rate", @driver.SqlValue::Decimal(c0207_dec("0.2000"))),
      ]),
    )
    let _ = ctrl.delete_fact(
      "Order",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("o4")),
    )
  }
  assert_eq(
    c0207_snapshot_entity(c_v2, "Order", order_fields),
    c0207_snapshot_entity(c_fresh, "Order", order_fields),
  )
  assert_eq(
    c0207_snapshot_entity(c_v2, "Account", acct_fields),
    c0207_snapshot_entity(c_fresh, "Account", acct_fields),
  )
}

///|
/// Builds the V1 schema (fact tables only) for the full 10-operator white-box set-based SQL
/// backfill matrix: `Lookup` (multi-column `Properties` + single `Property` `RelationPath`),
/// `Keyed GroupBy` (`Count`, `Summation`, `WeightedSummation`, `Average` Decimal + Float,
/// `Every` `not_empty=false/true`, `Any`), and semilattice `Min` / `Max` / `LatestBy`.
fn c0207_build_whitebox_matrix_v1_schema() -> @core.Schema {
  let catalog_item = @core.Entity::new("CatalogItem", properties=[
    @core.Property::new(
      "code",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    @core.Property::new(
      "label",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      nullable=true,
    ),
    @core.Property::new(
      "discount",
      @core.PropertyKind::Scalar(
        @core.ScalarType::Decimal(precision=8, scale=2),
      ),
      nullable=true,
    ),
    @core.Property::new(
      "note",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      nullable=true,
    ),
  ])
  let account = @core.Entity::new("Account", properties=[
    @core.Property::new(
      "name",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    @core.Property::new(
      "tier_code",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      nullable=true,
    ),
  ])
  let ledger_entry = @core.Entity::new("LedgerEntry", properties=[
    @core.Property::new(
      "account_id",
      @core.PropertyKind::Scalar(@core.ScalarType::Id),
    ),
    @core.Property::new(
      "status",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    @core.Property::new(
      "qty",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      nullable=true,
    ),
    @core.Property::new(
      "unit_price",
      @core.PropertyKind::Scalar(
        @core.ScalarType::Decimal(precision=12, scale=2),
      ),
      nullable=true,
    ),
    @core.Property::new(
      "amount",
      @core.PropertyKind::Scalar(
        @core.ScalarType::Decimal(precision=12, scale=2),
      ),
      nullable=true,
    ),
    @core.Property::new(
      "score",
      @core.PropertyKind::Scalar(@core.ScalarType::Float),
      nullable=true,
    ),
    @core.Property::new(
      "verified",
      @core.PropertyKind::Scalar(@core.ScalarType::Boolean),
      nullable=true,
    ),
    @core.Property::new(
      "flagged",
      @core.PropertyKind::Scalar(@core.ScalarType::Boolean),
      nullable=true,
    ),
    @core.Property::new(
      "seq",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      nullable=true,
    ),
    @core.Property::new(
      "priority",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      nullable=true,
    ),
    @core.Property::new(
      "tag",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      nullable=true,
    ),
    @core.Property::new(
      "label",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      nullable=true,
    ),
  ])
  let acct_catalog = @core.Relation::new(
    name=Some("AccountPrimaryCatalog"),
    source="Account",
    source_property="primaryCatalog",
    target="CatalogItem",
    target_property="primaryAccounts",
    cardinality=@core.Cardinality::ManyToOne,
  )
  @core.Schema::new(entities=[catalog_item, account, ledger_entry], relations=[
    acct_catalog,
  ]) catch {
    err =>
      abort(
        "c0207_build_whitebox_matrix_v1_schema failed: " + @debug.to_string(err),
      )
  }
}

///|
fn c0207_build_whitebox_matrix_v2_schema() -> @core.Schema {
  let acct_join = @core.JoinKeySpec::equi_join([
    @core.KeyEquiJoinPair::new(host_property="id", source_property="account_id"),
  ])
  let catalog_item = @core.Entity::new("CatalogItem", properties=[
    @core.Property::new(
      "code",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    @core.Property::new(
      "label",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      nullable=true,
    ),
    @core.Property::new(
      "discount",
      @core.PropertyKind::Scalar(
        @core.ScalarType::Decimal(precision=8, scale=2),
      ),
      nullable=true,
    ),
    @core.Property::new(
      "note",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      nullable=true,
    ),
  ])
  let account = @core.Entity::new("Account", properties=[
    @core.Property::new(
      "name",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    @core.Property::new(
      "tier_code",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      nullable=true,
    ),
    // 1. Multi-column Properties Lookup (with defaults & NULL default)
    @core.Property::new(
      "cur_tier_label",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      nullable=true,
    ),
    @core.Property::new(
      "cur_discount",
      @core.PropertyKind::Scalar(
        @core.ScalarType::Decimal(precision=8, scale=2),
      ),
      nullable=true,
    ),
    @core.Property::new(
      "cur_note",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      nullable=true,
    ),
    // 2. Single-column RelationPath Lookup (inline FK ManyToOne)
    @core.Property::new(
      "primary_catalog_label",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      nullable=true,
    ),
    // 3. Keyed GroupBy Count over FilteredEntity ActiveEntry with match_exp
    @core.Property::new(
      "active_high_count",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      default_value=Some(@core.DefaultValueSpec::Literal(Json::number(0.0))),
    ),
    // 4. Keyed GroupBy Summation (Decimal(12,2) -> Decimal(18,4) widening) over ActiveEntry
    @core.Property::new(
      "active_total_amount",
      @core.PropertyKind::Scalar(
        @core.ScalarType::Decimal(precision=18, scale=4),
      ),
      default_value=Some(
        @core.DefaultValueSpec::Literal(Json::string("0.0000")),
      ),
    ),
    // 5. Keyed GroupBy WeightedSummation (Int * Decimal(12,2) -> Decimal(18,4)) over ActiveEntry
    @core.Property::new(
      "active_weighted_value",
      @core.PropertyKind::Scalar(
        @core.ScalarType::Decimal(precision=18, scale=4),
      ),
      default_value=Some(
        @core.DefaultValueSpec::Literal(Json::string("0.0000")),
      ),
    ),
    // 6. Keyed GroupBy Average (Decimal(12,2) -> Decimal(18,4), negative + NULL in denom + div_trunc)
    @core.Property::new(
      "avg_entry_amount",
      @core.PropertyKind::Scalar(
        @core.ScalarType::Decimal(precision=18, scale=4),
      ),
      default_value=Some(
        @core.DefaultValueSpec::Literal(Json::string("0.0000")),
      ),
    ),
    // 7. Keyed GroupBy Average (Float with NULL in denom)
    @core.Property::new(
      "avg_entry_score",
      @core.PropertyKind::Scalar(@core.ScalarType::Float),
      default_value=Some(@core.DefaultValueSpec::Literal(Json::number(0.0))),
    ),
    // 8. Keyed GroupBy Every (not_empty=false) over ActiveEntry with 3VL NULL
    @core.Property::new(
      "all_verified",
      @core.PropertyKind::Scalar(@core.ScalarType::Boolean),
      default_value=Some(@core.DefaultValueSpec::Literal(Json::boolean(true))),
    ),
    // 9. Keyed GroupBy Every (not_empty=true) over ActiveEntry with 3VL NULL
    @core.Property::new(
      "all_verified_non_empty",
      @core.PropertyKind::Scalar(@core.ScalarType::Boolean),
      default_value=Some(@core.DefaultValueSpec::Literal(Json::boolean(false))),
    ),
    // 10. Keyed GroupBy Any over ActiveEntry with 3VL NULL
    @core.Property::new(
      "any_flagged",
      @core.PropertyKind::Scalar(@core.ScalarType::Boolean),
      default_value=Some(@core.DefaultValueSpec::Literal(Json::boolean(false))),
    ),
    // 11. Semilattice Min (Decimal, empty -> NULL)
    @core.Property::new(
      "min_unit_price",
      @core.PropertyKind::Scalar(
        @core.ScalarType::Decimal(precision=12, scale=2),
      ),
      nullable=true,
    ),
    // 12. Semilattice Max (Text COLLATE "C", empty -> NULL)
    @core.Property::new(
      "max_tag",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      nullable=true,
    ),
    // 13. Semilattice LatestBy with tie_breaker DESC NULLS LAST & non-null empty default
    @core.Property::new(
      "latest_label",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      nullable=true,
      default_value=Some(
        @core.DefaultValueSpec::Literal(Json::string("NO_ENTRIES")),
      ),
    ),
  ])
  let ledger_entry = @core.Entity::new("LedgerEntry", properties=[
    @core.Property::new(
      "account_id",
      @core.PropertyKind::Scalar(@core.ScalarType::Id),
    ),
    @core.Property::new(
      "status",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    @core.Property::new(
      "qty",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      nullable=true,
    ),
    @core.Property::new(
      "unit_price",
      @core.PropertyKind::Scalar(
        @core.ScalarType::Decimal(precision=12, scale=2),
      ),
      nullable=true,
    ),
    @core.Property::new(
      "amount",
      @core.PropertyKind::Scalar(
        @core.ScalarType::Decimal(precision=12, scale=2),
      ),
      nullable=true,
    ),
    @core.Property::new(
      "score",
      @core.PropertyKind::Scalar(@core.ScalarType::Float),
      nullable=true,
    ),
    @core.Property::new(
      "verified",
      @core.PropertyKind::Scalar(@core.ScalarType::Boolean),
      nullable=true,
    ),
    @core.Property::new(
      "flagged",
      @core.PropertyKind::Scalar(@core.ScalarType::Boolean),
      nullable=true,
    ),
    @core.Property::new(
      "seq",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      nullable=true,
    ),
    @core.Property::new(
      "priority",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      nullable=true,
    ),
    @core.Property::new(
      "tag",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      nullable=true,
    ),
    @core.Property::new(
      "label",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      nullable=true,
    ),
  ])
  let active_entry = @core.Entity::filtered(
    "ActiveEntry",
    base_entity="LedgerEntry",
    match_exp=@core.BoolExp::atom(
      "status",
      @core.MatchOp::Eq(Json::string("active")),
    ),
  )
  let acct_catalog = @core.Relation::new(
    name=Some("AccountPrimaryCatalog"),
    source="Account",
    source_property="primaryCatalog",
    target="CatalogItem",
    target_property="primaryAccounts",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let base_mod = @core.SchemaModule::new(
    "base",
    entities=[catalog_item, account, ledger_entry, active_entry],
    relations=[acct_catalog],
  )
  let derived_mod = @core.SchemaModule::new("derived", computation_bindings=[
    @core.ComputationBinding::new(
      id=Some("Account.tier_lookup"),
      target=@core.BindingTarget::Properties(record="Account", properties=[
        "cur_tier_label", "cur_discount", "cur_note",
      ]),
      spec=@core.ComputationSpec::Lookup(
        @core.LookupSpec::new(
          pointer_property="tier_code",
          target_entity="CatalogItem",
          target_key="code",
          projections=[
            @core.LookupProjectionField::new(
              host_property="cur_tier_label",
              target_property="label",
              default_value=Some(Json::string("BASIC")),
            ),
            @core.LookupProjectionField::new(
              host_property="cur_discount",
              target_property="discount",
              default_value=Some(Json::string("0.00")),
            ),
            @core.LookupProjectionField::new(
              host_property="cur_note",
              target_property="note",
              default_value=None,
            ),
          ],
        ),
      ),
    ),
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Property(
        record="Account",
        property="primary_catalog_label",
      ),
      spec=@core.ComputationSpec::Lookup(
        @core.LookupSpec::new(
          pointer_property="primaryCatalog",
          target_entity="CatalogItem",
          projections=[
            @core.LookupProjectionField::new(
              host_property="primary_catalog_label",
              target_property="label",
              default_value=Some(Json::string("NO_PRIMARY")),
            ),
          ],
          join_key=Some(
            @core.JoinKeySpec::relation_path("AccountPrimaryCatalog"),
          ),
        ),
      ),
    ),
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Property(
        record="Account",
        property="active_high_count",
      ),
      spec=@core.ComputationSpec::Count(
        @core.CountSpec::new(
          record_name="ActiveEntry",
          match_exp=Some(
            @core.BoolExp::atom(
              "unit_price",
              @core.MatchOp::Gte(Json::string("10.00")),
            ),
          ),
        ),
      ),
      join_key=Some(acct_join),
    ),
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Property(
        record="Account",
        property="active_total_amount",
      ),
      spec=@core.ComputationSpec::Summation(
        @core.SummationSpec::new(
          record_name="ActiveEntry",
          value_field="amount",
        ),
      ),
      join_key=Some(acct_join),
    ),
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Property(
        record="Account",
        property="active_weighted_value",
      ),
      spec=@core.ComputationSpec::WeightedSummation(
        @core.WeightedSummationSpec::new(
          record_name="ActiveEntry",
          weight_field="qty",
          value_field="unit_price",
        ),
      ),
      join_key=Some(acct_join),
    ),
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Property(
        record="Account",
        property="avg_entry_amount",
      ),
      spec=@core.ComputationSpec::Average(
        @core.AverageSpec::new(record_name="LedgerEntry", value_field="amount"),
      ),
      join_key=Some(acct_join),
    ),
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Property(
        record="Account",
        property="avg_entry_score",
      ),
      spec=@core.ComputationSpec::Average(
        @core.AverageSpec::new(record_name="LedgerEntry", value_field="score"),
      ),
      join_key=Some(acct_join),
    ),
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Property(
        record="Account",
        property="all_verified",
      ),
      spec=@core.ComputationSpec::Every(
        @core.EverySpec::new(
          record_name="ActiveEntry",
          match_exp=Some(
            @core.BoolExp::atom(
              "verified",
              @core.MatchOp::Eq(Json::boolean(true)),
            ),
          ),
          not_empty=false,
        ),
      ),
      join_key=Some(acct_join),
    ),
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Property(
        record="Account",
        property="all_verified_non_empty",
      ),
      spec=@core.ComputationSpec::Every(
        @core.EverySpec::new(
          record_name="ActiveEntry",
          match_exp=Some(
            @core.BoolExp::atom(
              "verified",
              @core.MatchOp::Eq(Json::boolean(true)),
            ),
          ),
          not_empty=true,
        ),
      ),
      join_key=Some(acct_join),
    ),
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Property(
        record="Account",
        property="any_flagged",
      ),
      spec=@core.ComputationSpec::Any(
        @core.AnySpec::new(
          record_name="ActiveEntry",
          match_exp=Some(
            @core.BoolExp::atom(
              "flagged",
              @core.MatchOp::Eq(Json::boolean(true)),
            ),
          ),
        ),
      ),
      join_key=Some(acct_join),
    ),
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Property(
        record="Account",
        property="min_unit_price",
      ),
      spec=@core.ComputationSpec::Min(
        @core.MinSpec::new(
          record_name="ActiveEntry",
          value_field="unit_price",
          join_key=Some(acct_join),
        ),
      ),
    ),
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Property(record="Account", property="max_tag"),
      spec=@core.ComputationSpec::Max(
        @core.MaxSpec::new(
          record_name="ActiveEntry",
          value_field="tag",
          join_key=Some(acct_join),
        ),
      ),
    ),
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Property(
        record="Account",
        property="latest_label",
      ),
      spec=@core.ComputationSpec::LatestBy(
        @core.LatestBySpec::new(
          record_name="ActiveEntry",
          order_field="seq",
          value_field="label",
          tie_breaker_field=Some("priority"),
          join_key=Some(acct_join),
        ),
      ),
    ),
  ])
  @core.Schema::compile([base_mod, derived_mod]) catch {
    err =>
      abort(
        "c0207_build_whitebox_matrix_v2_schema failed: " + @debug.to_string(err),
      )
  }
}

///|
async fn c0207_seed_whitebox_matrix_data(ctrl : @runtime.Controller) -> Unit {
  // CatalogItems:
  // - c_b & c_a share non-unique code "PRO" -> deterministic tie-break picks c_a (id ASC)!
  // - c_null has code "NULLS" with NULL label/discount/note -> Lookup must apply defaults!
  let _ = ctrl.create_fact(
    "CatalogItem",
    Map([
      ("id", @driver.SqlValue::Text("c_b")),
      ("code", @driver.SqlValue::Text("PRO")),
      ("label", @driver.SqlValue::Text("Pro-B")),
      ("discount", @driver.SqlValue::Decimal(c0207_dec("25.00"))),
      ("note", @driver.SqlValue::Text("from-b")),
    ]),
  )
  let _ = ctrl.create_fact(
    "CatalogItem",
    Map([
      ("id", @driver.SqlValue::Text("c_a")),
      ("code", @driver.SqlValue::Text("PRO")),
      ("label", @driver.SqlValue::Text("Pro-A")),
      ("discount", @driver.SqlValue::Decimal(c0207_dec("12.50"))),
      ("note", @driver.SqlValue::Text("from-a")),
    ]),
  )
  let _ = ctrl.create_fact(
    "CatalogItem",
    Map([
      ("id", @driver.SqlValue::Text("c_null")),
      ("code", @driver.SqlValue::Text("NULLS")),
      ("label", @driver.SqlValue::Null),
      ("discount", @driver.SqlValue::Null),
      ("note", @driver.SqlValue::Null),
    ]),
  )

  // Accounts:
  // - a_neg: negative Decimal average with NULL denominator + tied LatestBy with tie_breaker DESC NULLS LAST + id DESC
  // - a_null_win: winning LatestBy row has label=NULL (MUST produce NULL, NOT "NO_ENTRIES"!), Lookup points to "NULLS"
  // - a_empty: 0 ActiveEntry rows (only archived row!), NULL tier_code -> Lookup defaults, Every(false)=true, Every(true)=false, LatestBy="NO_ENTRIES"
  // - a_missing: tier_code points to non-existent "GHOST", all-true verified, COLLATE "C" tag case test ("Z" vs "a")
  let _ = ctrl.create_fact(
    "Account",
    Map([
      ("id", @driver.SqlValue::Text("a_neg")),
      ("name", @driver.SqlValue::Text("NegAvg")),
      ("tier_code", @driver.SqlValue::Text("PRO")),
    ]),
  )
  let _ = ctrl.create_relation("AccountPrimaryCatalog", "a_neg", "c_b")
  let _ = ctrl.create_fact(
    "Account",
    Map([
      ("id", @driver.SqlValue::Text("a_null_win")),
      ("name", @driver.SqlValue::Text("NullWinner")),
      ("tier_code", @driver.SqlValue::Text("NULLS")),
    ]),
  )
  let _ = ctrl.create_fact(
    "Account",
    Map([
      ("id", @driver.SqlValue::Text("a_empty")),
      ("name", @driver.SqlValue::Text("EmptyActive")),
      ("tier_code", @driver.SqlValue::Null),
    ]),
  )
  let _ = ctrl.create_fact(
    "Account",
    Map([
      ("id", @driver.SqlValue::Text("a_missing")),
      ("name", @driver.SqlValue::Text("MissingTarget")),
      ("tier_code", @driver.SqlValue::Text("GHOST")),
    ]),
  )

  // Entries for a_neg:
  // avg_entry_amount over LedgerEntry = (-10.00 + NULL(0) + 0.00) / 3 = -3.3333 (trunc toward zero!)
  // avg_entry_score over LedgerEntry = (10.0 + NULL(0) + 2.0) / 3 = 4.0
  // LatestBy tie-break: e1 (seq=10, prio=NULL), e2 (seq=10, prio=5), e3 (seq=10, prio=5) -> e3 wins ("win-e3")!
  // Every: verified = true, NULL, true -> FALSE (3VL NULL fails!)
  // Any: flagged = NULL, false, true -> TRUE
  let _ = ctrl.create_fact(
    "LedgerEntry",
    Map([
      ("id", @driver.SqlValue::Text("e1")),
      ("account_id", @driver.SqlValue::Text("a_neg")),
      ("status", @driver.SqlValue::Text("active")),
      ("qty", @driver.SqlValue::Int(2L)),
      ("unit_price", @driver.SqlValue::Decimal(c0207_dec("15.50"))),
      ("amount", @driver.SqlValue::Decimal(c0207_dec("-10.00"))),
      ("score", @driver.SqlValue::Float(10.0)),
      ("verified", @driver.SqlValue::Bool(true)),
      ("flagged", @driver.SqlValue::Null),
      ("seq", @driver.SqlValue::Int(10L)),
      ("priority", @driver.SqlValue::Null),
      ("tag", @driver.SqlValue::Text("beta")),
      ("label", @driver.SqlValue::Text("lose-null-prio")),
    ]),
  )
  let _ = ctrl.create_fact(
    "LedgerEntry",
    Map([
      ("id", @driver.SqlValue::Text("e2")),
      ("account_id", @driver.SqlValue::Text("a_neg")),
      ("status", @driver.SqlValue::Text("active")),
      ("qty", @driver.SqlValue::Null),
      ("unit_price", @driver.SqlValue::Decimal(c0207_dec("5.25"))),
      ("amount", @driver.SqlValue::Null),
      ("score", @driver.SqlValue::Null),
      ("verified", @driver.SqlValue::Null),
      ("flagged", @driver.SqlValue::Bool(false)),
      ("seq", @driver.SqlValue::Int(10L)),
      ("priority", @driver.SqlValue::Int(5L)),
      ("tag", @driver.SqlValue::Text("Zeta")),
      ("label", @driver.SqlValue::Text("lose-lower-id")),
    ]),
  )
  let _ = ctrl.create_fact(
    "LedgerEntry",
    Map([
      ("id", @driver.SqlValue::Text("e3")),
      ("account_id", @driver.SqlValue::Text("a_neg")),
      ("status", @driver.SqlValue::Text("active")),
      ("qty", @driver.SqlValue::Int(3L)),
      ("unit_price", @driver.SqlValue::Decimal(c0207_dec("10.00"))),
      ("amount", @driver.SqlValue::Decimal(c0207_dec("0.00"))),
      ("score", @driver.SqlValue::Float(2.0)),
      ("verified", @driver.SqlValue::Bool(true)),
      ("flagged", @driver.SqlValue::Bool(true)),
      ("seq", @driver.SqlValue::Int(10L)),
      ("priority", @driver.SqlValue::Int(5L)),
      ("tag", @driver.SqlValue::Text("alpha")),
      ("label", @driver.SqlValue::Text("win-e3")),
    ]),
  )

  // Entries for a_null_win:
  // e4 (seq=1, label="old") and e5 (seq=2, label=NULL) -> winner is e5, output MUST be NULL (not "NO_ENTRIES")!
  // Also tests e6 with seq=NULL (ignored by LatestBy!)
  let _ = ctrl.create_fact(
    "LedgerEntry",
    Map([
      ("id", @driver.SqlValue::Text("e4")),
      ("account_id", @driver.SqlValue::Text("a_null_win")),
      ("status", @driver.SqlValue::Text("active")),
      ("qty", @driver.SqlValue::Int(1L)),
      ("unit_price", @driver.SqlValue::Null),
      ("amount", @driver.SqlValue::Decimal(c0207_dec("10.00"))),
      ("score", @driver.SqlValue::Float(6.0)),
      ("verified", @driver.SqlValue::Bool(true)),
      ("flagged", @driver.SqlValue::Null),
      ("seq", @driver.SqlValue::Int(1L)),
      ("priority", @driver.SqlValue::Int(1L)),
      ("tag", @driver.SqlValue::Null),
      ("label", @driver.SqlValue::Text("old")),
    ]),
  )
  let _ = ctrl.create_fact(
    "LedgerEntry",
    Map([
      ("id", @driver.SqlValue::Text("e5")),
      ("account_id", @driver.SqlValue::Text("a_null_win")),
      ("status", @driver.SqlValue::Text("active")),
      ("qty", @driver.SqlValue::Int(4L)),
      ("unit_price", @driver.SqlValue::Decimal(c0207_dec("2.50"))),
      ("amount", @driver.SqlValue::Decimal(c0207_dec("20.00"))),
      ("score", @driver.SqlValue::Float(9.0)),
      ("verified", @driver.SqlValue::Bool(true)),
      ("flagged", @driver.SqlValue::Null),
      ("seq", @driver.SqlValue::Int(2L)),
      ("priority", @driver.SqlValue::Int(1L)),
      ("tag", @driver.SqlValue::Null),
      ("label", @driver.SqlValue::Null),
    ]),
  )
  let _ = ctrl.create_fact(
    "LedgerEntry",
    Map([
      ("id", @driver.SqlValue::Text("e6")),
      ("account_id", @driver.SqlValue::Text("a_null_win")),
      ("status", @driver.SqlValue::Text("active")),
      ("qty", @driver.SqlValue::Int(1L)),
      ("unit_price", @driver.SqlValue::Decimal(c0207_dec("99.00"))),
      ("amount", @driver.SqlValue::Decimal(c0207_dec("0.00"))),
      ("score", @driver.SqlValue::Float(0.0)),
      ("verified", @driver.SqlValue::Bool(true)),
      ("flagged", @driver.SqlValue::Null),
      ("seq", @driver.SqlValue::Null),
      ("priority", @driver.SqlValue::Int(99L)),
      ("tag", @driver.SqlValue::Null),
      ("label", @driver.SqlValue::Text("ignored-null-seq")),
    ]),
  )

  // Entries for a_empty: ONLY an archived row -> FilteredEntity ActiveEntry is EMPTY!
  // Yet avg_entry_amount (over LedgerEntry) sees 1 row (amount=7.50)!
  let _ = ctrl.create_fact(
    "LedgerEntry",
    Map([
      ("id", @driver.SqlValue::Text("e7")),
      ("account_id", @driver.SqlValue::Text("a_empty")),
      ("status", @driver.SqlValue::Text("archived")),
      ("qty", @driver.SqlValue::Int(10L)),
      ("unit_price", @driver.SqlValue::Decimal(c0207_dec("50.00"))),
      ("amount", @driver.SqlValue::Decimal(c0207_dec("7.50"))),
      ("score", @driver.SqlValue::Float(5.0)),
      ("verified", @driver.SqlValue::Bool(false)),
      ("flagged", @driver.SqlValue::Bool(true)),
      ("seq", @driver.SqlValue::Int(100L)),
      ("priority", @driver.SqlValue::Int(10L)),
      ("tag", @driver.SqlValue::Text("zzz")),
      ("label", @driver.SqlValue::Text("archived-not-active")),
    ]),
  )

  // Entries for a_missing: tests ASCII/UTF-8 codepoint COLLATE "C" ("a" > "Z"!) & all_verified=true
  let _ = ctrl.create_fact(
    "LedgerEntry",
    Map([
      ("id", @driver.SqlValue::Text("e8")),
      ("account_id", @driver.SqlValue::Text("a_missing")),
      ("status", @driver.SqlValue::Text("active")),
      ("qty", @driver.SqlValue::Int(2L)),
      ("unit_price", @driver.SqlValue::Decimal(c0207_dec("12.00"))),
      ("amount", @driver.SqlValue::Decimal(c0207_dec("10.00"))),
      ("score", @driver.SqlValue::Float(8.0)),
      ("verified", @driver.SqlValue::Bool(true)),
      ("flagged", @driver.SqlValue::Bool(false)),
      ("seq", @driver.SqlValue::Int(5L)),
      ("priority", @driver.SqlValue::Int(1L)),
      ("tag", @driver.SqlValue::Text("Z")),
      ("label", @driver.SqlValue::Text("first")),
    ]),
  )
  let _ = ctrl.create_fact(
    "LedgerEntry",
    Map([
      ("id", @driver.SqlValue::Text("e9")),
      ("account_id", @driver.SqlValue::Text("a_missing")),
      ("status", @driver.SqlValue::Text("active")),
      ("qty", @driver.SqlValue::Int(1L)),
      ("unit_price", @driver.SqlValue::Decimal(c0207_dec("20.00"))),
      ("amount", @driver.SqlValue::Decimal(c0207_dec("0.00"))),
      ("score", @driver.SqlValue::Float(2.0)),
      ("verified", @driver.SqlValue::Bool(true)),
      ("flagged", @driver.SqlValue::Bool(false)),
      ("seq", @driver.SqlValue::Int(6L)),
      ("priority", @driver.SqlValue::Int(1L)),
      ("tag", @driver.SqlValue::Text("a")),
      ("label", @driver.SqlValue::Text("second")),
    ]),
  )
}

///|
async fn run_c02_07_whitebox_matrix_on_driver(
  mig_raw : &@driver.DatabaseDriver,
  fresh_raw : &@driver.DatabaseDriver,
) -> Unit {
  let fixed_now : Int64 = 1700002000000L
  let engine = MigrationEngine::new()

  // 1. Setup V1 and seed data
  let spy = C0207SqlSpyDriver::wrap(mig_raw)
  let s_v1 = c0207_build_whitebox_matrix_v1_schema()
  let c_v1 = @runtime.Controller::new(
    s_v1,
    spy,
    clock=@runtime.ManualClock::new(initial_ms=fixed_now),
  )
  let _ = engine.setup(c_v1, options=SetupMigrationOptions::install())
  c0207_seed_whitebox_matrix_data(c_v1)

  // 2. Migrate V1 -> V2 under SQL spy capture
  let s_v2 = c0207_build_whitebox_matrix_v2_schema()
  let c_v2 = @runtime.Controller::new(
    s_v2,
    spy,
    clock=@runtime.ManualClock::new(initial_ms=fixed_now),
  )
  @computations.register_builtin_computations_on_controller(c_v2)
  let diff = engine.generate_migration_diff(c_v2)
  let approved = c0207_approve_all(diff)

  spy.start_capture()
  let plan = engine.migrate(
    c_v2,
    options=MigrationOptions::new(approved_diff=Some(approved)),
  )
  spy.stop_capture()

  // All 13 white-box AST computations MUST hit set-based SQL backfill (zero host full-table SELECT)!
  assert_eq(plan.execution_stats.set_based_sql_backfills, 13)
  assert_eq(plan.execution_stats.keyset_batches_executed, 0)
  assert_eq(plan.execution_stats.used_batched_short_tx, false)
  assert_eq(spy.count_selects_on_table("Account"), 0)
  assert_eq(spy.count_updates_on_table("Account"), 13)

  // 3. Build independent fresh-DB V2 oracle
  let c_fresh = @runtime.Controller::new(
    s_v2,
    fresh_raw,
    clock=@runtime.ManualClock::new(initial_ms=fixed_now),
  )
  @computations.register_builtin_computations_on_controller(c_fresh)
  let _ = engine.setup(c_fresh, options=SetupMigrationOptions::install())
  c0207_seed_whitebox_matrix_data(c_fresh)

  let acct_fields = [
    "id", "name", "tier_code", "cur_tier_label", "cur_discount", "cur_note", "primary_catalog_label",
    "active_high_count", "active_total_amount", "active_weighted_value", "avg_entry_amount",
    "avg_entry_score", "all_verified", "all_verified_non_empty", "any_flagged", "min_unit_price",
    "max_tag", "latest_label",
  ]
  assert_eq(
    c0207_snapshot_entity(c_v2, "Account", acct_fields),
    c0207_snapshot_entity(c_fresh, "Account", acct_fields),
  )

  // Explicit spot-checks on critical semantic invariants:
  let a_neg = c_v2
    .find_one(
      "Account",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("a_neg")),
    )
    .unwrap()
  assert_eq(a_neg.get("cur_tier_label"), Some(@driver.SqlValue::Text("Pro-A")))
  assert_eq(
    a_neg.get("cur_discount"),
    Some(@driver.SqlValue::Decimal(c0207_dec("12.50"))),
  )
  assert_eq(
    a_neg.get("primary_catalog_label"),
    Some(@driver.SqlValue::Text("Pro-B")),
  )
  assert_eq(a_neg.get("active_high_count"), Some(@driver.SqlValue::Int(2L)))
  assert_eq(
    a_neg.get("active_total_amount"),
    Some(@driver.SqlValue::Decimal(c0207_dec("-10.0000"))),
  )
  // 2*15.50 + NULL*5.25(0) + 3*10.00 = 61.0000
  assert_eq(
    a_neg.get("active_weighted_value"),
    Some(@driver.SqlValue::Decimal(c0207_dec("61.0000"))),
  )
  // (-10.00 + NULL(0) + 0.00) / 3 = -3.3333 (div_trunc toward zero!)
  assert_eq(
    a_neg.get("avg_entry_amount"),
    Some(@driver.SqlValue::Decimal(c0207_dec("-3.3333"))),
  )
  assert_eq(a_neg.get("avg_entry_score"), Some(@driver.SqlValue::Float(4.0)))
  assert_eq(a_neg.get("all_verified"), Some(@driver.SqlValue::Bool(false)))
  assert_eq(
    a_neg.get("all_verified_non_empty"),
    Some(@driver.SqlValue::Bool(false)),
  )
  assert_eq(a_neg.get("any_flagged"), Some(@driver.SqlValue::Bool(true)))
  assert_eq(
    a_neg.get("min_unit_price"),
    Some(@driver.SqlValue::Decimal(c0207_dec("5.25"))),
  )
  assert_eq(a_neg.get("max_tag"), Some(@driver.SqlValue::Text("beta")))
  assert_eq(a_neg.get("latest_label"), Some(@driver.SqlValue::Text("win-e3")))

  let a_null_win = c_v2
    .find_one(
      "Account",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("a_null_win")),
    )
    .unwrap()
  assert_eq(
    a_null_win.get("cur_tier_label"),
    Some(@driver.SqlValue::Text("BASIC")),
  )
  assert_eq(
    a_null_win.get("cur_discount"),
    Some(@driver.SqlValue::Decimal(c0207_dec("0.00"))),
  )
  assert_eq(a_null_win.get("cur_note"), Some(@driver.SqlValue::Null))
  // Winning row e5 has label=NULL -> MUST be NULL, NOT "NO_ENTRIES"!
  assert_eq(a_null_win.get("latest_label"), Some(@driver.SqlValue::Null))

  let a_empty = c_v2
    .find_one(
      "Account",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("a_empty")),
    )
    .unwrap()
  assert_eq(a_empty.get("all_verified"), Some(@driver.SqlValue::Bool(true)))
  assert_eq(
    a_empty.get("all_verified_non_empty"),
    Some(@driver.SqlValue::Bool(false)),
  )
  assert_eq(a_empty.get("any_flagged"), Some(@driver.SqlValue::Bool(false)))
  assert_eq(a_empty.get("min_unit_price"), Some(@driver.SqlValue::Null))
  assert_eq(a_empty.get("max_tag"), Some(@driver.SqlValue::Null))
  assert_eq(
    a_empty.get("latest_label"),
    Some(@driver.SqlValue::Text("NO_ENTRIES")),
  )

  let a_missing = c_v2
    .find_one(
      "Account",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("a_missing")),
    )
    .unwrap()
  assert_eq(
    a_missing.get("cur_tier_label"),
    Some(@driver.SqlValue::Text("BASIC")),
  )
  assert_eq(a_missing.get("all_verified"), Some(@driver.SqlValue::Bool(true)))
  assert_eq(
    a_missing.get("all_verified_non_empty"),
    Some(@driver.SqlValue::Bool(true)),
  )
  // UTF-8 codepoint order: 'a' (97) > 'Z' (90) on BOTH SQLite and PG COLLATE "C"!
  assert_eq(a_missing.get("max_tag"), Some(@driver.SqlValue::Text("a")))

  // 4. Post-migration live incremental writes (exercising cleared __axiom_avg__ / __axiom_ext__ caches!)
  for ctrl in [c_v2, c_fresh] {
    // 4a. Delete winning LatestBy entry e3 on a_neg -> triggers __axiom_ext__ fallback & re-election of e2!
    let _ = ctrl.delete_fact(
      "LedgerEntry",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("e3")),
    )
    // 4b. Activate archived e7 on a_empty -> transitions empty group to non-empty across all aggs & extrema!
    let _ = ctrl.update_fact(
      "LedgerEntry",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("e7")),
      Map([("status", @driver.SqlValue::Text("active"))]),
    )
    // 4c. Create new entry on a_neg -> triggers __axiom_avg__ fallback + summation/weighted/min/max/latest incremental!
    let _ = ctrl.create_fact(
      "LedgerEntry",
      Map([
        ("id", @driver.SqlValue::Text("e10")),
        ("account_id", @driver.SqlValue::Text("a_neg")),
        ("status", @driver.SqlValue::Text("active")),
        ("qty", @driver.SqlValue::Int(5L)),
        ("unit_price", @driver.SqlValue::Decimal(c0207_dec("1.00"))),
        ("amount", @driver.SqlValue::Decimal(c0207_dec("25.00"))),
        ("score", @driver.SqlValue::Float(14.0)),
        ("verified", @driver.SqlValue::Bool(true)),
        ("flagged", @driver.SqlValue::Bool(false)),
        ("seq", @driver.SqlValue::Int(20L)),
        ("priority", @driver.SqlValue::Int(1L)),
        ("tag", @driver.SqlValue::Text("omega")),
        ("label", @driver.SqlValue::Text("newest-e10")),
      ]),
    )
    // 4d. Update Lookup target c_a and switch a_missing.tier_code to "PRO"
    let _ = ctrl.update_fact(
      "CatalogItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("c_a")),
      Map([
        ("label", @driver.SqlValue::Text("Pro-A-Updated")),
        ("discount", @driver.SqlValue::Decimal(c0207_dec("15.00"))),
      ]),
    )
    let _ = ctrl.update_fact(
      "Account",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("a_missing")),
      Map([("tier_code", @driver.SqlValue::Text("PRO"))]),
    )
  }

  assert_eq(
    c0207_snapshot_entity(c_v2, "Account", acct_fields),
    c0207_snapshot_entity(c_fresh, "Account", acct_fields),
  )
}

///|
/// Builds schemas verifying `R-05` explicit fallback safety:
/// - `NamedGenerator` fact default (cannot push down -> fallback)
/// - `Count` with custom `callback_name` (cannot push down -> fallback)
/// - `Count` over a `FilteredEntity` with a relation-hop `RelationMatch` predicate (non-local -> fallback)
/// - White-box `Summation` (MUST push down -> `set_based_sql_backfills == 1`)
fn c0207_build_fallback_v1_schema() -> @core.Schema {
  let org = @core.Entity::new("Org", properties=[
    @core.Property::new(
      "tier",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
  ])
  let team = @core.Entity::new("Team", properties=[
    @core.Property::new(
      "name",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
  ])
  let task = @core.Entity::new("Task", properties=[
    @core.Property::new(
      "team_id",
      @core.PropertyKind::Scalar(@core.ScalarType::Id),
    ),
    @core.Property::new(
      "points",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
    ),
  ])
  let task_org = @core.Relation::new(
    name=Some("TaskOrg"),
    source="Task",
    source_property="org",
    target="Org",
    target_property="tasks",
    cardinality=@core.Cardinality::ManyToOne,
  )
  @core.Schema::new(entities=[org, team, task], relations=[task_org]) catch {
    err =>
      abort("c0207_build_fallback_v1_schema failed: " + @debug.to_string(err))
  }
}

///|
fn c0207_build_fallback_v2_schema() -> @core.Schema {
  let team_join = @core.JoinKeySpec::equi_join([
    @core.KeyEquiJoinPair::new(host_property="id", source_property="team_id"),
  ])
  let org = @core.Entity::new("Org", properties=[
    @core.Property::new(
      "tier",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
  ])
  let team = @core.Entity::new("Team", properties=[
    @core.Property::new(
      "name",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    // NamedGenerator fact default -> MUST NOT increment set_based_sql_backfills
    @core.Property::new(
      "slug",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      default_value=Some(@core.DefaultValueSpec::NamedGenerator("slug_gen")),
    ),
    // Callback Count -> MUST fall back
    @core.Property::new(
      "even_point_tasks",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      default_value=Some(@core.DefaultValueSpec::Literal(Json::number(0.0))),
    ),
    // Non-local FilteredEntity (relation-hop predicate) Count -> MUST fall back
    @core.Property::new(
      "vip_org_tasks",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      default_value=Some(@core.DefaultValueSpec::Literal(Json::number(0.0))),
    ),
    // White-box Summation -> MUST hit set-based SQL pushdown (`set_based_sql_backfills == 1`)
    @core.Property::new(
      "total_points",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      default_value=Some(@core.DefaultValueSpec::Literal(Json::number(0.0))),
    ),
  ])
  let task = @core.Entity::new("Task", properties=[
    @core.Property::new(
      "team_id",
      @core.PropertyKind::Scalar(@core.ScalarType::Id),
    ),
    @core.Property::new(
      "points",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
    ),
  ])
  let vip_task = @core.Entity::filtered(
    "VipOrgTask",
    base_entity="Task",
    match_exp=@core.BoolExp::atom(
      "org.tier",
      @core.MatchOp::Eq(Json::string("VIP")),
    ),
  )
  let task_org = @core.Relation::new(
    name=Some("TaskOrg"),
    source="Task",
    source_property="org",
    target="Org",
    target_property="tasks",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let base_mod = @core.SchemaModule::new(
    "base",
    entities=[org, team, task, vip_task],
    relations=[task_org],
  )
  let rules_mod = @core.SchemaModule::new("rules", computation_bindings=[
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Property(
        record="Team",
        property="even_point_tasks",
      ),
      spec=@core.ComputationSpec::Count(
        @core.CountSpec::new(
          record_name="Task",
          callback_name=Some("is_even_points"),
        ),
      ),
      join_key=Some(team_join),
    ),
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Property(
        record="Team",
        property="vip_org_tasks",
      ),
      spec=@core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="VipOrgTask"),
      ),
      join_key=Some(team_join),
    ),
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Property(
        record="Team",
        property="total_points",
      ),
      spec=@core.ComputationSpec::Summation(
        @core.SummationSpec::new(record_name="Task", value_field="points"),
      ),
      join_key=Some(team_join),
    ),
  ])
  @core.Schema::compile([base_mod, rules_mod]) catch {
    err =>
      abort("c0207_build_fallback_v2_schema failed: " + @debug.to_string(err))
  }
}

///|
async fn run_c02_07_fallback_safety_on_driver(
  mig_raw : &@driver.DatabaseDriver,
  fresh_raw : &@driver.DatabaseDriver,
) -> Unit {
  let fixed_now : Int64 = 1700003000000L
  let engine = MigrationEngine::new()
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_count_predicate("is_even_points", fn(rec) {
    match rec.get("points") {
      Some(@driver.SqlValue::Int(p)) => p % 2L == 0L
      _ => false
    }
  })

  // 1. Setup V1 and seed data
  let s_v1 = c0207_build_fallback_v1_schema()
  let c_v1 = @runtime.Controller::new(
    s_v1,
    mig_raw,
    clock=@runtime.ManualClock::new(initial_ms=fixed_now),
  )
  let _ = engine.setup(c_v1, options=SetupMigrationOptions::install())
  let _ = c_v1.create_fact(
    "Org",
    Map([
      ("id", @driver.SqlValue::Text("o_vip")),
      ("tier", @driver.SqlValue::Text("VIP")),
    ]),
  )
  let _ = c_v1.create_fact(
    "Org",
    Map([
      ("id", @driver.SqlValue::Text("o_std")),
      ("tier", @driver.SqlValue::Text("STD")),
    ]),
  )
  let _ = c_v1.create_fact(
    "Team",
    Map([
      ("id", @driver.SqlValue::Text("t1")),
      ("name", @driver.SqlValue::Text("Alpha")),
    ]),
  )
  let _ = c_v1.create_fact(
    "Team",
    Map([
      ("id", @driver.SqlValue::Text("t2")),
      ("name", @driver.SqlValue::Text("Beta")),
    ]),
  )
  let _ = c_v1.create_fact(
    "Task",
    Map([
      ("id", @driver.SqlValue::Text("k1")),
      ("team_id", @driver.SqlValue::Text("t1")),
      ("points", @driver.SqlValue::Int(4L)),
    ]),
  )
  let _ = c_v1.create_relation("TaskOrg", "k1", "o_vip")
  let _ = c_v1.create_fact(
    "Task",
    Map([
      ("id", @driver.SqlValue::Text("k2")),
      ("team_id", @driver.SqlValue::Text("t1")),
      ("points", @driver.SqlValue::Int(3L)),
    ]),
  )
  let _ = c_v1.create_relation("TaskOrg", "k2", "o_std")
  let _ = c_v1.create_fact(
    "Task",
    Map([
      ("id", @driver.SqlValue::Text("k3")),
      ("team_id", @driver.SqlValue::Text("t1")),
      ("points", @driver.SqlValue::Int(6L)),
    ]),
  )
  let _ = c_v1.create_relation("TaskOrg", "k3", "o_vip")

  // 2. Migrate V1 -> V2 with NamedGenerator handler
  let s_v2 = c0207_build_fallback_v2_schema()
  let c_v2 = @runtime.Controller::new(
    s_v2,
    mig_raw,
    clock=@runtime.ManualClock::new(initial_ms=fixed_now),
  )
  @computations.register_builtin_computations_on_controller(
    c_v2,
    callbacks=Some(cbs),
  )
  let handlers = MigrationHandlers::new(
    default_generators=Map([
      (
        "slug_gen",
        fn(_rec_name, _prop, rec, _now) {
          let nm = rec.get("name").bind(@driver.SqlValue::as_text).unwrap_or("")
          @driver.SqlValue::Text("team-" + nm)
        },
      ),
    ]),
  )
  let diff = engine.generate_migration_diff(c_v2, handlers~)
  let approved = c0207_approve_all(diff)
  let plan = engine.migrate(
    c_v2,
    options=MigrationOptions::new(approved_diff=Some(approved), handlers~),
  )

  // ONLY total_points (white-box Summation) uses set-based SQL!
  // NamedGenerator + callback Count + relation-hop FilteredEntity Count MUST explicitly fall back!
  assert_eq(plan.execution_stats.set_based_sql_backfills, 1)

  // 3. Compare byte-for-byte against fresh V2 oracle
  let c_fresh = @runtime.Controller::new(
    s_v2,
    fresh_raw,
    clock=@runtime.ManualClock::new(initial_ms=fixed_now),
  )
  @computations.register_builtin_computations_on_controller(
    c_fresh,
    callbacks=Some(cbs),
  )
  let _ = engine.setup(c_fresh, options=SetupMigrationOptions::install())
  let _ = c_fresh.create_fact(
    "Org",
    Map([
      ("id", @driver.SqlValue::Text("o_vip")),
      ("tier", @driver.SqlValue::Text("VIP")),
    ]),
  )
  let _ = c_fresh.create_fact(
    "Org",
    Map([
      ("id", @driver.SqlValue::Text("o_std")),
      ("tier", @driver.SqlValue::Text("STD")),
    ]),
  )
  let _ = c_fresh.create_fact(
    "Team",
    Map([
      ("id", @driver.SqlValue::Text("t1")),
      ("name", @driver.SqlValue::Text("Alpha")),
      ("slug", @driver.SqlValue::Text("team-Alpha")),
    ]),
  )
  let _ = c_fresh.create_fact(
    "Team",
    Map([
      ("id", @driver.SqlValue::Text("t2")),
      ("name", @driver.SqlValue::Text("Beta")),
      ("slug", @driver.SqlValue::Text("team-Beta")),
    ]),
  )
  let _ = c_fresh.create_fact(
    "Task",
    Map([
      ("id", @driver.SqlValue::Text("k1")),
      ("team_id", @driver.SqlValue::Text("t1")),
      ("points", @driver.SqlValue::Int(4L)),
    ]),
  )
  let _ = c_fresh.create_relation("TaskOrg", "k1", "o_vip")
  let _ = c_fresh.create_fact(
    "Task",
    Map([
      ("id", @driver.SqlValue::Text("k2")),
      ("team_id", @driver.SqlValue::Text("t1")),
      ("points", @driver.SqlValue::Int(3L)),
    ]),
  )
  let _ = c_fresh.create_relation("TaskOrg", "k2", "o_std")
  let _ = c_fresh.create_fact(
    "Task",
    Map([
      ("id", @driver.SqlValue::Text("k3")),
      ("team_id", @driver.SqlValue::Text("t1")),
      ("points", @driver.SqlValue::Int(6L)),
    ]),
  )
  let _ = c_fresh.create_relation("TaskOrg", "k3", "o_vip")

  let team_fields = [
    "id", "name", "slug", "even_point_tasks", "vip_org_tasks", "total_points",
  ]
  assert_eq(
    c0207_snapshot_entity(c_v2, "Team", team_fields),
    c0207_snapshot_entity(c_fresh, "Team", team_fields),
  )
  let t1 = c_v2
    .find_one("Team", @storage.MatchExp::Eq("id", @driver.SqlValue::Text("t1")))
    .unwrap()
  assert_eq(t1.get("slug"), Some(@driver.SqlValue::Text("team-Alpha")))
  assert_eq(t1.get("even_point_tasks"), Some(@driver.SqlValue::Int(2L)))
  assert_eq(t1.get("vip_org_tasks"), Some(@driver.SqlValue::Int(2L)))
  assert_eq(t1.get("total_points"), Some(@driver.SqlValue::Int(13L)))
}

///|
/// Builds V1/V2 schemas testing:
/// - `ManyToMany` `JoinTable` `RelationPath` (`Lookup`, `Count`, `Summation`, `Max`) +
///   post-migration target-update & link-delete convergence after `__axiom_agg_item__:` clear;
/// - Case-sensitive `Contains`/`StartsWith`/`EndsWith` + 3VL `Not` in `match_exp`;
/// - `TakeoverWithBackfill` overwriting stale fact values via set-based SQL (SQLite + PG 18.4).
fn c0207_build_m2m_takeover_v1_schema() -> @core.Schema {
  let tag = @core.Entity::new("Tag", properties=[
    @core.Property::new(
      "code",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      nullable=true,
    ),
    @core.Property::new(
      "weight",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      nullable=true,
    ),
  ])
  let project = @core.Entity::new("Project", properties=[
    @core.Property::new(
      "name",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    // Fact property in V1 with stale values -> taken over via TakeoverWithBackfill in V2!
    @core.Property::new(
      "pro_tag_count",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      nullable=true,
    ),
  ])
  let proj_tags = @core.Relation::new(
    name=Some("ProjectTags"),
    source="Project",
    source_property="tags",
    target="Tag",
    target_property="projects",
    cardinality=@core.Cardinality::ManyToMany,
  )
  @core.Schema::new(entities=[tag, project], relations=[proj_tags]) catch {
    err =>
      abort(
        "c0207_build_m2m_takeover_v1_schema failed: " + @debug.to_string(err),
      )
  }
}

///|
fn c0207_build_m2m_takeover_v2_schema() -> @core.Schema {
  let rel_jk = @core.JoinKeySpec::relation_path("ProjectTags")
  let tag = @core.Entity::new("Tag", properties=[
    @core.Property::new(
      "code",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      nullable=true,
    ),
    @core.Property::new(
      "weight",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      nullable=true,
    ),
  ])
  let project = @core.Entity::new("Project", properties=[
    @core.Property::new(
      "name",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    // Taken over by Count with case-sensitive StartsWith("Pro") & Not(Contains("Beta"))!
    @core.Property::new(
      "pro_tag_count",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      nullable=true,
      default_value=Some(@core.DefaultValueSpec::Literal(Json::number(0.0))),
    ),
    @core.Property::new(
      "total_tag_weight",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      default_value=Some(@core.DefaultValueSpec::Literal(Json::number(0.0))),
    ),
    @core.Property::new(
      "max_tag_weight",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      nullable=true,
    ),
    @core.Property::new(
      "first_tag_code",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      nullable=true,
    ),
  ])
  let proj_tags = @core.Relation::new(
    name=Some("ProjectTags"),
    source="Project",
    source_property="tags",
    target="Tag",
    target_property="projects",
    cardinality=@core.Cardinality::ManyToMany,
  )
  let base_mod = @core.SchemaModule::new("base", entities=[tag, project], relations=[
    proj_tags,
  ])
  let rules_mod = @core.SchemaModule::new("rules", computation_bindings=[
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Property(
        record="Project",
        property="pro_tag_count",
      ),
      spec=@core.ComputationSpec::Count(
        @core.CountSpec::new(
          record_name="Tag",
          match_exp=Some(
            @core.BoolExp::and_(
              @core.BoolExp::atom("code", @core.MatchOp::StartsWith("Pro")),
              @core.BoolExp::not_(
                @core.BoolExp::atom("code", @core.MatchOp::Contains("Beta")),
              ),
            ),
          ),
        ),
      ),
      join_key=Some(rel_jk),
    ),
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Property(
        record="Project",
        property="total_tag_weight",
      ),
      spec=@core.ComputationSpec::Summation(
        @core.SummationSpec::new(record_name="Tag", value_field="weight"),
      ),
      join_key=Some(rel_jk),
    ),
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Property(
        record="Project",
        property="max_tag_weight",
      ),
      spec=@core.ComputationSpec::Max(
        @core.MaxSpec::new(
          record_name="Tag",
          value_field="weight",
          join_key=Some(rel_jk),
        ),
      ),
    ),
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Property(
        record="Project",
        property="first_tag_code",
      ),
      spec=@core.ComputationSpec::Lookup(
        @core.LookupSpec::new(
          pointer_property="tags",
          target_entity="Tag",
          projections=[
            @core.LookupProjectionField::new(
              host_property="first_tag_code",
              target_property="code",
              default_value=Some(Json::string("NONE")),
            ),
          ],
          join_key=Some(rel_jk),
        ),
      ),
    ),
  ])
  @core.Schema::compile([base_mod, rules_mod]) catch {
    err =>
      abort(
        "c0207_build_m2m_takeover_v2_schema failed: " + @debug.to_string(err),
      )
  }
}

///|
async fn run_c02_07_m2m_and_takeover_on_driver(
  mig_raw : &@driver.DatabaseDriver,
  fresh_raw : &@driver.DatabaseDriver,
) -> Unit {
  let fixed_now : Int64 = 1700004000000L
  let engine = MigrationEngine::new()
  let spy = C0207SqlSpyDriver::wrap(mig_raw)

  // 1. Seed V1 with stale fact values in pro_tag_count and case-sensitive / NULL tags
  let s_v1 = c0207_build_m2m_takeover_v1_schema()
  let c_v1 = @runtime.Controller::new(
    s_v1,
    spy,
    clock=@runtime.ManualClock::new(initial_ms=fixed_now),
  )
  let _ = engine.setup(c_v1, options=SetupMigrationOptions::install())
  let seed_tags_and_projects = async fn(
    ctrl : @runtime.Controller,
    set_stale_fact : Bool,
  ) -> Unit {
    // g1="ProCore" (matches), g2="proLower" (lowercase -> MUST NOT match case-sensitive StartsWith("Pro")!),
    // g3="ProBeta" (excluded by Not(Contains("Beta"))), g4=NULL (3VL UNKNOWN -> MUST NOT match!)
    let _ = ctrl.create_fact(
      "Tag",
      Map([
        ("id", @driver.SqlValue::Text("g1")),
        ("code", @driver.SqlValue::Text("ProCore")),
        ("weight", @driver.SqlValue::Int(10L)),
      ]),
    )
    let _ = ctrl.create_fact(
      "Tag",
      Map([
        ("id", @driver.SqlValue::Text("g2")),
        ("code", @driver.SqlValue::Text("proLower")),
        ("weight", @driver.SqlValue::Int(25L)),
      ]),
    )
    let _ = ctrl.create_fact(
      "Tag",
      Map([
        ("id", @driver.SqlValue::Text("g3")),
        ("code", @driver.SqlValue::Text("ProBeta")),
        ("weight", @driver.SqlValue::Int(15L)),
      ]),
    )
    let _ = ctrl.create_fact(
      "Tag",
      Map([
        ("id", @driver.SqlValue::Text("g4")),
        ("code", @driver.SqlValue::Null),
        ("weight", @driver.SqlValue::Null),
      ]),
    )
    let p1_fields : Map[String, @driver.SqlValue] = Map([
      ("id", @driver.SqlValue::Text("p1")),
      ("name", @driver.SqlValue::Text("Apollo")),
    ])
    let p2_fields : Map[String, @driver.SqlValue] = Map([
      ("id", @driver.SqlValue::Text("p2")),
      ("name", @driver.SqlValue::Text("EmptyProj")),
    ])
    if set_stale_fact {
      p1_fields.set("pro_tag_count", @driver.SqlValue::Int(999L))
      p2_fields.set("pro_tag_count", @driver.SqlValue::Int(888L))
    }
    let _ = ctrl.create_fact("Project", p1_fields)
    let _ = ctrl.create_fact("Project", p2_fields)
    let _ = ctrl.create_relation("ProjectTags", "p1", "g1")
    let _ = ctrl.create_relation("ProjectTags", "p1", "g2")
    let _ = ctrl.create_relation("ProjectTags", "p1", "g3")
    let _ = ctrl.create_relation("ProjectTags", "p1", "g4")
  }
  seed_tags_and_projects(c_v1, true)

  // 2. Migrate V1 -> V2 approving TakeoverWithBackfill on Project.pro_tag_count
  let s_v2 = c0207_build_m2m_takeover_v2_schema()
  let c_v2 = @runtime.Controller::new(
    s_v2,
    spy,
    clock=@runtime.ManualClock::new(initial_ms=fixed_now),
  )
  @computations.register_builtin_computations_on_controller(c_v2)
  let diff = engine.generate_migration_diff(c_v2)
  let decisions : Array[MigrationDecision] = []
  for req in diff.required_decisions {
    match req {
      MigrationDecisionRequirement::ComputationTakeover(
        data_context~,
        computation_id~,
        target_type~,
        expected_existing_count~,
        expected_host_count~,
        destructive_scope_ref~,
        ..
      ) =>
        decisions.push(
          MigrationDecision::ComputationTakeover(
            data_context~,
            computation_id~,
            target_type~,
            old_data_strategy="takeover-with-backfill",
            expected_existing_count~,
            expected_host_count~,
            destructive_scope_ref~,
            reason="C02-07 takeover backfill",
          ),
        )
      MigrationDecisionRequirement::Computation(
        id~,
        data_context~,
        recommended_decision~,
        ..
      ) =>
        decisions.push(
          MigrationDecision::Computation(
            id~,
            data_context~,
            decision=match recommended_decision {
              ComputationDecisionKind::Unrebuildable =>
                ComputationDecisionKind::Unrebuildable
              _ => ComputationDecisionKind::Changed
            },
            reason="C02-07 approved",
          ),
        )
      _ => ()
    }
  }
  let approved = approve_migration_diff(diff, decisions)

  spy.start_capture()
  let plan = engine.migrate(
    c_v2,
    options=MigrationOptions::new(approved_diff=Some(approved)),
  )
  spy.stop_capture()

  // All 4 JoinTable RelationPath operators (incl. TakeoverWithBackfill!) hit set-based SQL!
  assert_eq(plan.execution_stats.set_based_sql_backfills, 4)
  assert_eq(spy.count_updates_on_table("Project"), 4)

  // 3. Compare byte-for-byte against fresh V2 oracle
  let c_fresh = @runtime.Controller::new(
    s_v2,
    fresh_raw,
    clock=@runtime.ManualClock::new(initial_ms=fixed_now),
  )
  @computations.register_builtin_computations_on_controller(c_fresh)
  let _ = engine.setup(c_fresh, options=SetupMigrationOptions::install())
  seed_tags_and_projects(c_fresh, false)

  let proj_fields = [
    "id", "name", "pro_tag_count", "total_tag_weight", "max_tag_weight", "first_tag_code",
  ]
  assert_eq(
    c0207_snapshot_entity(c_v2, "Project", proj_fields),
    c0207_snapshot_entity(c_fresh, "Project", proj_fields),
  )
  let p1 = c_v2
    .find_one(
      "Project",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p1")),
    )
    .unwrap()
  assert_eq(p1.get("pro_tag_count"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(p1.get("total_tag_weight"), Some(@driver.SqlValue::Int(50L)))
  assert_eq(p1.get("max_tag_weight"), Some(@driver.SqlValue::Int(25L)))
  assert_eq(p1.get("first_tag_code"), Some(@driver.SqlValue::Text("ProCore")))

  // 4. Post-migration live incremental writes on JoinTable links & target Tag (tests cleared __axiom_agg_item__!)
  for ctrl in [c_v2, c_fresh] {
    let _ = ctrl.update_fact(
      "Tag",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("g2")),
      Map([
        ("code", @driver.SqlValue::Text("ProFixed")),
        ("weight", @driver.SqlValue::Int(40L)),
      ]),
    )
    let _ = ctrl.delete_relation("ProjectTags", "p1", "g1")
    let _ = ctrl.create_relation("ProjectTags", "p2", "g2")
  }
  assert_eq(
    c0207_snapshot_entity(c_v2, "Project", proj_fields),
    c0207_snapshot_entity(c_fresh, "Project", proj_fields),
  )
}

///|
async test "[C02-07] Set-based SQL backfill for Literal (Decimal) & NowMs fact defaults + downstream parity (SQLite + PG)" {
  let sq_mig : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let sq_fresh : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_c02_07_fact_defaults_on_driver(sq_mig, sq_fresh)

  @driver.with_isolated_pg_db("c0207_defaults_mig", async fn(pg_mig) {
    @driver.with_isolated_pg_db("c0207_defaults_fresh", async fn(pg_fresh) {
      run_c02_07_fact_defaults_on_driver(pg_mig, pg_fresh)
    })
  })
}

///|
async test "[C02-07] Set-based SQL backfill for white-box Lookup, Keyed GroupBy, Min/Max/LatestBy + cache clear & incremental convergence (SQLite + PG)" {
  let sq_mig : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let sq_fresh : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_c02_07_whitebox_matrix_on_driver(sq_mig, sq_fresh)

  @driver.with_isolated_pg_db("c0207_matrix_mig", async fn(pg_mig) {
    @driver.with_isolated_pg_db("c0207_matrix_fresh", async fn(pg_fresh) {
      run_c02_07_whitebox_matrix_on_driver(pg_mig, pg_fresh)
    })
  })
}

///|
async test "[C02-07][R-05] Explicit fallback for NamedGenerator, callback Count & non-local FilteredEntity predicate (SQLite + PG)" {
  let sq_mig : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let sq_fresh : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_c02_07_fallback_safety_on_driver(sq_mig, sq_fresh)

  @driver.with_isolated_pg_db("c0207_fallback_mig", async fn(pg_mig) {
    @driver.with_isolated_pg_db("c0207_fallback_fresh", async fn(pg_fresh) {
      run_c02_07_fallback_safety_on_driver(pg_mig, pg_fresh)
    })
  })
}

///|
async test "[C02-07] Set-based SQL backfill for ManyToMany JoinTable RelationPath, case-sensitive string/3VL predicates & TakeoverWithBackfill (SQLite + PG)" {
  let sq_mig : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let sq_fresh : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_c02_07_m2m_and_takeover_on_driver(sq_mig, sq_fresh)

  @driver.with_isolated_pg_db("c0207_m2m_mig", async fn(pg_mig) {
    @driver.with_isolated_pg_db("c0207_m2m_fresh", async fn(pg_fresh) {
      run_c02_07_m2m_and_takeover_on_driver(pg_mig, pg_fresh)
    })
  })
}

///|
/// Regression `[C02-07][DEF-03]`: PostgreSQL `Average` `Decimal(hp, hs)` set-based SQL
/// exact truncation toward zero on large numerators (`Decimal(18, 4)` ±20000000000000.00 / 3),
/// high-scale PG decimals (`Decimal(24, 20)` 2.00 / 3, `Decimal(28, 22)` 1.00 / 3), and
/// zero-scale `Decimal(10, 0)` (±10 / 3), matching SQLite & fresh-DB `DecimalValue::div_trunc`.
async fn run_c02_07_def03_large_dec_avg_on_driver(
  mig_raw : &@driver.DatabaseDriver,
  fresh_raw : &@driver.DatabaseDriver,
) -> Unit {
  let fixed_now : Int64 = 1700005000000L
  let engine = MigrationEngine::new()
  let spy = C0207SqlSpyDriver::wrap(mig_raw)
  let jk = @core.JoinKeySpec::equi_join([
    @core.KeyEquiJoinPair::new(host_property="id", source_property="bucket_id"),
  ])
  let s_v1 = @core.Schema::new(entities=[
    @core.Entity::new("Bucket", properties=[
      @core.Property::new(
        "name",
        @core.PropertyKind::Scalar(@core.ScalarType::String),
      ),
    ]),
    @core.Entity::new("Sample", properties=[
      @core.Property::new(
        "bucket_id",
        @core.PropertyKind::Scalar(@core.ScalarType::Id),
      ),
      @core.Property::new(
        "val",
        @core.PropertyKind::Scalar(
          @core.ScalarType::Decimal(precision=18, scale=2),
        ),
        nullable=true,
      ),
    ]),
  ]) catch {
    err => abort("DEF-03 v1 schema failed: " + @debug.to_string(err))
  }
  let s_v2 = @core.Schema::compile([
    @core.SchemaModule::new("base", entities=[
      @core.Entity::new("Bucket", properties=[
        @core.Property::new(
          "name",
          @core.PropertyKind::Scalar(@core.ScalarType::String),
        ),
        @core.Property::new(
          "avg_val",
          @core.PropertyKind::Scalar(
            @core.ScalarType::Decimal(precision=18, scale=4),
          ),
          default_value=Some(
            @core.DefaultValueSpec::Literal(Json::string("0.0000")),
          ),
        ),
      ]),
      @core.Entity::new("Sample", properties=[
        @core.Property::new(
          "bucket_id",
          @core.PropertyKind::Scalar(@core.ScalarType::Id),
        ),
        @core.Property::new(
          "val",
          @core.PropertyKind::Scalar(
            @core.ScalarType::Decimal(precision=18, scale=2),
          ),
          nullable=true,
        ),
      ]),
    ]),
    @core.SchemaModule::new("rules", computation_bindings=[
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Property(
          record="Bucket",
          property="avg_val",
        ),
        spec=@core.ComputationSpec::Average(
          @core.AverageSpec::new(record_name="Sample", value_field="val"),
        ),
        join_key=Some(jk),
      ),
    ]),
  ]) catch {
    err => abort("DEF-03 v2 schema failed: " + @debug.to_string(err))
  }

  let seed = async fn(ctrl : @runtime.Controller) -> Unit {
    let _ = ctrl.create_fact(
      "Bucket",
      Map([
        ("id", @driver.SqlValue::Text("b_pos")),
        ("name", @driver.SqlValue::Text("PosLarge")),
      ]),
    )
    let _ = ctrl.create_fact(
      "Bucket",
      Map([
        ("id", @driver.SqlValue::Text("b_neg")),
        ("name", @driver.SqlValue::Text("NegLarge")),
      ]),
    )
    // 20000000000000.00 / 3 = 6666666666666.6666 (trunc toward zero, NOT .6667!)
    let _ = ctrl.create_fact(
      "Sample",
      Map([
        ("id", @driver.SqlValue::Text("sp1")),
        ("bucket_id", @driver.SqlValue::Text("b_pos")),
        ("val", @driver.SqlValue::Decimal(c0207_dec("20000000000000.00"))),
      ]),
    )
    let _ = ctrl.create_fact(
      "Sample",
      Map([
        ("id", @driver.SqlValue::Text("sp2")),
        ("bucket_id", @driver.SqlValue::Text("b_pos")),
        ("val", @driver.SqlValue::Null),
      ]),
    )
    let _ = ctrl.create_fact(
      "Sample",
      Map([
        ("id", @driver.SqlValue::Text("sp3")),
        ("bucket_id", @driver.SqlValue::Text("b_pos")),
        ("val", @driver.SqlValue::Decimal(c0207_dec("0.00"))),
      ]),
    )
    // -20000000000000.00 / 3 = -6666666666666.6666 (trunc toward zero, NOT -.6667!)
    let _ = ctrl.create_fact(
      "Sample",
      Map([
        ("id", @driver.SqlValue::Text("sn1")),
        ("bucket_id", @driver.SqlValue::Text("b_neg")),
        ("val", @driver.SqlValue::Decimal(c0207_dec("-20000000000000.00"))),
      ]),
    )
    let _ = ctrl.create_fact(
      "Sample",
      Map([
        ("id", @driver.SqlValue::Text("sn2")),
        ("bucket_id", @driver.SqlValue::Text("b_neg")),
        ("val", @driver.SqlValue::Null),
      ]),
    )
    let _ = ctrl.create_fact(
      "Sample",
      Map([
        ("id", @driver.SqlValue::Text("sn3")),
        ("bucket_id", @driver.SqlValue::Text("b_neg")),
        ("val", @driver.SqlValue::Decimal(c0207_dec("0.00"))),
      ]),
    )
  }

  let c_v1 = @runtime.Controller::new(
    s_v1,
    spy,
    clock=@runtime.ManualClock::new(initial_ms=fixed_now),
  )
  let _ = engine.setup(c_v1, options=SetupMigrationOptions::install())
  seed(c_v1)

  let c_v2 = @runtime.Controller::new(
    s_v2,
    spy,
    clock=@runtime.ManualClock::new(initial_ms=fixed_now),
  )
  @computations.register_builtin_computations_on_controller(c_v2)
  let diff = engine.generate_migration_diff(c_v2)
  let approved = c0207_approve_all(diff)
  spy.start_capture()
  let plan = engine.migrate(
    c_v2,
    options=MigrationOptions::new(approved_diff=Some(approved)),
  )
  spy.stop_capture()

  assert_eq(plan.execution_stats.set_based_sql_backfills, 1)
  assert_eq(spy.count_selects_on_table("Bucket"), 0)

  let c_fresh = @runtime.Controller::new(
    s_v2,
    fresh_raw,
    clock=@runtime.ManualClock::new(initial_ms=fixed_now),
  )
  @computations.register_builtin_computations_on_controller(c_fresh)
  let _ = engine.setup(c_fresh, options=SetupMigrationOptions::install())
  seed(c_fresh)

  let fields = ["id", "name", "avg_val"]
  assert_eq(
    c0207_snapshot_entity(c_v2, "Bucket", fields),
    c0207_snapshot_entity(c_fresh, "Bucket", fields),
  )
  let pos = c_v2
    .find_one(
      "Bucket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("b_pos")),
    )
    .unwrap()
  let neg = c_v2
    .find_one(
      "Bucket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("b_neg")),
    )
    .unwrap()
  assert_eq(
    pos.get("avg_val"),
    Some(@driver.SqlValue::Decimal(c0207_dec("6666666666666.6666"))),
  )
  assert_eq(
    neg.get("avg_val"),
    Some(@driver.SqlValue::Decimal(c0207_dec("-6666666666666.6666"))),
  )
}

///|
async test "[C02-07][DEF-03] PG Average Decimal exact div_trunc on large Decimal(18,4) & high-scale Decimal(24,20)/(28,22)/(10,0) (SQLite + PG)" {
  // 1. Decimal(18, 4) large +/-20000000000000.00 / 3 on SQLite AND real PG 18.4
  let sq_mig : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let sq_fresh : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_c02_07_def03_large_dec_avg_on_driver(sq_mig, sq_fresh)

  @driver.with_isolated_pg_db("c0207_def03_18_4_mig", async fn(pg_mig) {
    @driver.with_isolated_pg_db("c0207_def03_18_4_fresh", async fn(pg_fresh) {
      run_c02_07_def03_large_dec_avg_on_driver(pg_mig, pg_fresh)
    })
  })

  // 2. PG-only high-scale precision > 18: Decimal(24, 20), Decimal(28, 22), and zero-scale Decimal(10, 0)
  @driver.with_isolated_pg_db("c0207_def03_hi_mig", async fn(pg_mig) {
    @driver.with_isolated_pg_db("c0207_def03_hi_fresh", async fn(pg_fresh) {
      let fixed_now : Int64 = 1700005100000L
      let engine = MigrationEngine::new()
      let spy = C0207SqlSpyDriver::wrap(pg_mig)
      let jk = @core.JoinKeySpec::equi_join([
        @core.KeyEquiJoinPair::new(
          host_property="id",
          source_property="bucket_id",
        ),
      ])
      let s_v1 = @core.Schema::new(entities=[
        @core.Entity::new("HiBucket", properties=[
          @core.Property::new(
            "name",
            @core.PropertyKind::Scalar(@core.ScalarType::String),
          ),
        ]),
        @core.Entity::new("HiSample", properties=[
          @core.Property::new(
            "bucket_id",
            @core.PropertyKind::Scalar(@core.ScalarType::Id),
          ),
          @core.Property::new(
            "v",
            @core.PropertyKind::Scalar(
              @core.ScalarType::Decimal(precision=12, scale=2),
            ),
            nullable=true,
          ),
          @core.Property::new(
            "iv",
            @core.PropertyKind::Scalar(@core.ScalarType::Int),
            nullable=true,
          ),
        ]),
      ]) catch {
        err => abort("DEF-03 hi v1 failed: " + @debug.to_string(err))
      }
      let s_v2 = @core.Schema::compile([
        @core.SchemaModule::new("base", entities=[
          @core.Entity::new("HiBucket", properties=[
            @core.Property::new(
              "name",
              @core.PropertyKind::Scalar(@core.ScalarType::String),
            ),
            @core.Property::new(
              "avg_24_20",
              @core.PropertyKind::Scalar(
                @core.ScalarType::Decimal(precision=24, scale=20),
              ),
              default_value=Some(
                @core.DefaultValueSpec::Literal(
                  Json::string("0.00000000000000000000"),
                ),
              ),
            ),
            @core.Property::new(
              "avg_28_22",
              @core.PropertyKind::Scalar(
                @core.ScalarType::Decimal(precision=28, scale=22),
              ),
              default_value=Some(
                @core.DefaultValueSpec::Literal(
                  Json::string("0.0000000000000000000000"),
                ),
              ),
            ),
            @core.Property::new(
              "avg_10_0",
              @core.PropertyKind::Scalar(
                @core.ScalarType::Decimal(precision=10, scale=0),
              ),
              default_value=Some(
                @core.DefaultValueSpec::Literal(Json::string("0")),
              ),
            ),
          ]),
          @core.Entity::new("HiSample", properties=[
            @core.Property::new(
              "bucket_id",
              @core.PropertyKind::Scalar(@core.ScalarType::Id),
            ),
            @core.Property::new(
              "v",
              @core.PropertyKind::Scalar(
                @core.ScalarType::Decimal(precision=12, scale=2),
              ),
              nullable=true,
            ),
            @core.Property::new(
              "iv",
              @core.PropertyKind::Scalar(@core.ScalarType::Int),
              nullable=true,
            ),
          ]),
        ]),
        @core.SchemaModule::new("rules", computation_bindings=[
          @core.ComputationBinding::new(
            target=@core.BindingTarget::Property(
              record="HiBucket",
              property="avg_24_20",
            ),
            spec=@core.ComputationSpec::Average(
              @core.AverageSpec::new(record_name="HiSample", value_field="v"),
            ),
            join_key=Some(jk),
          ),
          @core.ComputationBinding::new(
            target=@core.BindingTarget::Property(
              record="HiBucket",
              property="avg_28_22",
            ),
            spec=@core.ComputationSpec::Average(
              @core.AverageSpec::new(record_name="HiSample", value_field="v"),
            ),
            join_key=Some(jk),
          ),
          @core.ComputationBinding::new(
            target=@core.BindingTarget::Property(
              record="HiBucket",
              property="avg_10_0",
            ),
            spec=@core.ComputationSpec::Average(
              @core.AverageSpec::new(record_name="HiSample", value_field="iv"),
            ),
            join_key=Some(jk),
          ),
        ]),
      ]) catch {
        err => abort("DEF-03 hi v2 failed: " + @debug.to_string(err))
      }

      let seed = async fn(ctrl : @runtime.Controller) -> Unit {
        let _ = ctrl.create_fact(
          "HiBucket",
          Map([
            ("id", @driver.SqlValue::Text("h1")),
            ("name", @driver.SqlValue::Text("TwoThirds")),
          ]),
        )
        let _ = ctrl.create_fact(
          "HiBucket",
          Map([
            ("id", @driver.SqlValue::Text("h2")),
            ("name", @driver.SqlValue::Text("OneThirdNeg")),
          ]),
        )
        // h1: v sum = 2.00 over 3 rows -> 0.66666666666666666666 / 0.6666666666666666666666; iv sum = 10 over 3 -> 3
        let _ = ctrl.create_fact(
          "HiSample",
          Map([
            ("id", @driver.SqlValue::Text("s1")),
            ("bucket_id", @driver.SqlValue::Text("h1")),
            ("v", @driver.SqlValue::Decimal(c0207_dec("2.00"))),
            ("iv", @driver.SqlValue::Int(10L)),
          ]),
        )
        let _ = ctrl.create_fact(
          "HiSample",
          Map([
            ("id", @driver.SqlValue::Text("s2")),
            ("bucket_id", @driver.SqlValue::Text("h1")),
            ("v", @driver.SqlValue::Null),
            ("iv", @driver.SqlValue::Null),
          ]),
        )
        let _ = ctrl.create_fact(
          "HiSample",
          Map([
            ("id", @driver.SqlValue::Text("s3")),
            ("bucket_id", @driver.SqlValue::Text("h1")),
            ("v", @driver.SqlValue::Decimal(c0207_dec("0.00"))),
            ("iv", @driver.SqlValue::Int(0L)),
          ]),
        )
        // h2: v sum = -1.00 over 3 rows -> -0.33333333333333333333 / -0.3333333333333333333333; iv sum = -10 over 3 -> -3
        let _ = ctrl.create_fact(
          "HiSample",
          Map([
            ("id", @driver.SqlValue::Text("s4")),
            ("bucket_id", @driver.SqlValue::Text("h2")),
            ("v", @driver.SqlValue::Decimal(c0207_dec("-1.00"))),
            ("iv", @driver.SqlValue::Int(-10L)),
          ]),
        )
        let _ = ctrl.create_fact(
          "HiSample",
          Map([
            ("id", @driver.SqlValue::Text("s5")),
            ("bucket_id", @driver.SqlValue::Text("h2")),
            ("v", @driver.SqlValue::Null),
            ("iv", @driver.SqlValue::Null),
          ]),
        )
        let _ = ctrl.create_fact(
          "HiSample",
          Map([
            ("id", @driver.SqlValue::Text("s6")),
            ("bucket_id", @driver.SqlValue::Text("h2")),
            ("v", @driver.SqlValue::Decimal(c0207_dec("0.00"))),
            ("iv", @driver.SqlValue::Int(0L)),
          ]),
        )
      }

      let c_v1 = @runtime.Controller::new(
        s_v1,
        spy,
        clock=@runtime.ManualClock::new(initial_ms=fixed_now),
      )
      let _ = engine.setup(c_v1, options=SetupMigrationOptions::install())
      seed(c_v1)

      let c_v2 = @runtime.Controller::new(
        s_v2,
        spy,
        clock=@runtime.ManualClock::new(initial_ms=fixed_now),
      )
      @computations.register_builtin_computations_on_controller(c_v2)
      let diff = engine.generate_migration_diff(c_v2)
      let approved = c0207_approve_all(diff)
      spy.start_capture()
      let plan = engine.migrate(
        c_v2,
        options=MigrationOptions::new(approved_diff=Some(approved)),
      )
      spy.stop_capture()

      assert_eq(plan.execution_stats.set_based_sql_backfills, 3)
      assert_eq(spy.count_selects_on_table("HiBucket"), 0)

      let c_fresh = @runtime.Controller::new(
        s_v2,
        pg_fresh,
        clock=@runtime.ManualClock::new(initial_ms=fixed_now),
      )
      @computations.register_builtin_computations_on_controller(c_fresh)
      let _ = engine.setup(c_fresh, options=SetupMigrationOptions::install())
      seed(c_fresh)

      let fields = ["id", "name", "avg_24_20", "avg_28_22", "avg_10_0"]
      assert_eq(
        c0207_snapshot_entity(c_v2, "HiBucket", fields),
        c0207_snapshot_entity(c_fresh, "HiBucket", fields),
      )
      let h1 = c_v2
        .find_one(
          "HiBucket",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text("h1")),
        )
        .unwrap()
      assert_eq(
        h1.get("avg_24_20"),
        Some(@driver.SqlValue::Decimal(c0207_dec("0.66666666666666666666"))),
      )
      assert_eq(
        h1.get("avg_28_22"),
        Some(@driver.SqlValue::Decimal(c0207_dec("0.6666666666666666666666"))),
      )
      assert_eq(
        h1.get("avg_10_0"),
        Some(@driver.SqlValue::Decimal(c0207_dec("3"))),
      )
      let h2 = c_v2
        .find_one(
          "HiBucket",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text("h2")),
        )
        .unwrap()
      assert_eq(
        h2.get("avg_24_20"),
        Some(@driver.SqlValue::Decimal(c0207_dec("-0.33333333333333333333"))),
      )
      assert_eq(
        h2.get("avg_28_22"),
        Some(@driver.SqlValue::Decimal(c0207_dec("-0.3333333333333333333333"))),
      )
      assert_eq(
        h2.get("avg_10_0"),
        Some(@driver.SqlValue::Decimal(c0207_dec("-3"))),
      )
    })
  })
}

///|
/// Regression `[C02-07][DEF-04]`: SQLite `Decimal(hp, hs)` precision bounds must NEVER
/// silently write out-of-range values across `Average` (`Int -> Decimal(10, 4)`),
/// `Lookup`, `Min`, `Max`, and `LatestBy` (`Int -> Decimal(6, 0)` where `scale_factor == 1L`),
/// failing and rolling back just like PG / fresh DB while keeping in-bounds cases on set-based SQL.
async test "[C02-07][DEF-04] SQLite Decimal(hp,hs) precision overflow guard across Average, Lookup, Min, Max & LatestBy" {
  let fixed_now : Int64 = 1700005200000L
  let engine = MigrationEngine::new()
  let jk = @core.JoinKeySpec::equi_join([
    @core.KeyEquiJoinPair::new(host_property="id", source_property="owner_id"),
  ])

  // Part 1: Average Int(2000000) -> Decimal(10, 4) (max 999999.9999) MUST reject & roll back;
  // in-bounds Int(500) MUST succeed via set-based SQL!
  let build_avg_schemas = fn() -> (@core.Schema, @core.Schema) {
    let v1 = @core.Schema::new(entities=[
      @core.Entity::new("Owner", properties=[
        @core.Property::new(
          "name",
          @core.PropertyKind::Scalar(@core.ScalarType::String),
        ),
      ]),
      @core.Entity::new("Reading", properties=[
        @core.Property::new(
          "owner_id",
          @core.PropertyKind::Scalar(@core.ScalarType::Id),
        ),
        @core.Property::new(
          "raw_int",
          @core.PropertyKind::Scalar(@core.ScalarType::Int),
        ),
      ]),
    ]) catch {
      err => abort("DEF-04 avg v1 failed: " + @debug.to_string(err))
    }
    let v2 = @core.Schema::compile([
      @core.SchemaModule::new("base", entities=[
        @core.Entity::new("Owner", properties=[
          @core.Property::new(
            "name",
            @core.PropertyKind::Scalar(@core.ScalarType::String),
          ),
          @core.Property::new(
            "avg_dec",
            @core.PropertyKind::Scalar(
              @core.ScalarType::Decimal(precision=10, scale=4),
            ),
            default_value=Some(
              @core.DefaultValueSpec::Literal(Json::string("0.0000")),
            ),
          ),
        ]),
        @core.Entity::new("Reading", properties=[
          @core.Property::new(
            "owner_id",
            @core.PropertyKind::Scalar(@core.ScalarType::Id),
          ),
          @core.Property::new(
            "raw_int",
            @core.PropertyKind::Scalar(@core.ScalarType::Int),
          ),
        ]),
      ]),
      @core.SchemaModule::new("rules", computation_bindings=[
        @core.ComputationBinding::new(
          target=@core.BindingTarget::Property(
            record="Owner",
            property="avg_dec",
          ),
          spec=@core.ComputationSpec::Average(
            @core.AverageSpec::new(record_name="Reading", value_field="raw_int"),
          ),
          join_key=Some(jk),
        ),
      ]),
    ]) catch {
      err => abort("DEF-04 avg v2 failed: " + @debug.to_string(err))
    }
    (v1, v2)
  }
  let (avg_v1, avg_v2) = build_avg_schemas()

  // 1a. Overflow case: Int(2000000) into Decimal(10, 4) -> MUST fail (not silently write!)
  let sq_avg_ov : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let c1_ov = @runtime.Controller::new(
    avg_v1,
    sq_avg_ov,
    clock=@runtime.ManualClock::new(initial_ms=fixed_now),
  )
  let _ = engine.setup(c1_ov, options=SetupMigrationOptions::install())
  let _ = c1_ov.create_fact(
    "Owner",
    Map([
      ("id", @driver.SqlValue::Text("o1")),
      ("name", @driver.SqlValue::Text("Ov")),
    ]),
  )
  let _ = c1_ov.create_fact(
    "Reading",
    Map([
      ("id", @driver.SqlValue::Text("r1")),
      ("owner_id", @driver.SqlValue::Text("o1")),
      ("raw_int", @driver.SqlValue::Int(2000000L)),
    ]),
  )
  let c2_ov = @runtime.Controller::new(
    avg_v2,
    sq_avg_ov,
    clock=@runtime.ManualClock::new(initial_ms=fixed_now),
  )
  @computations.register_builtin_computations_on_controller(c2_ov)
  let diff_ov = engine.generate_migration_diff(c2_ov)
  let approved_ov = c0207_approve_all(diff_ov)
  let mut avg_ov_rejected = false
  try {
    let _ = engine.migrate(
      c2_ov,
      options=MigrationOptions::new(approved_diff=Some(approved_ov)),
    )
  } catch {
    _ => avg_ov_rejected = true
  }
  assert_true(avg_ov_rejected)

  // 1b. In-bounds case: Int(500) into Decimal(10, 4) -> MUST succeed via set-based SQL!
  let sq_avg_ok : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let c1_ok = @runtime.Controller::new(
    avg_v1,
    sq_avg_ok,
    clock=@runtime.ManualClock::new(initial_ms=fixed_now),
  )
  let _ = engine.setup(c1_ok, options=SetupMigrationOptions::install())
  let _ = c1_ok.create_fact(
    "Owner",
    Map([
      ("id", @driver.SqlValue::Text("o1")),
      ("name", @driver.SqlValue::Text("Ok")),
    ]),
  )
  let _ = c1_ok.create_fact(
    "Reading",
    Map([
      ("id", @driver.SqlValue::Text("r1")),
      ("owner_id", @driver.SqlValue::Text("o1")),
      ("raw_int", @driver.SqlValue::Int(500L)),
    ]),
  )
  let c2_ok = @runtime.Controller::new(
    avg_v2,
    sq_avg_ok,
    clock=@runtime.ManualClock::new(initial_ms=fixed_now),
  )
  @computations.register_builtin_computations_on_controller(c2_ok)
  let diff_ok = engine.generate_migration_diff(c2_ok)
  let approved_ok = c0207_approve_all(diff_ok)
  let plan_ok = engine.migrate(
    c2_ok,
    options=MigrationOptions::new(approved_diff=Some(approved_ok)),
  )
  assert_eq(plan_ok.execution_stats.set_based_sql_backfills, 1)
  let o1_ok = c2_ok
    .find_one(
      "Owner",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("o1")),
    )
    .unwrap()
  assert_eq(
    o1_ok.get("avg_dec"),
    Some(@driver.SqlValue::Decimal(c0207_dec("500.0000"))),
  )

  // Part 2: scale_factor == 1L (`Int -> Decimal(6, 0)`, max 999999) across Lookup, Min, Max, LatestBy
  let build_scale0_v1 = fn() -> @core.Schema {
    @core.Schema::new(entities=[
      @core.Entity::new("Host", properties=[
        @core.Property::new(
          "ref_id",
          @core.PropertyKind::Scalar(@core.ScalarType::Id),
          nullable=true,
        ),
      ]),
      @core.Entity::new("Source", properties=[
        @core.Property::new(
          "owner_id",
          @core.PropertyKind::Scalar(@core.ScalarType::Id),
        ),
        @core.Property::new(
          "seq",
          @core.PropertyKind::Scalar(@core.ScalarType::Int),
        ),
        @core.Property::new(
          "raw_int",
          @core.PropertyKind::Scalar(@core.ScalarType::Int),
        ),
      ]),
    ]) catch {
      err => abort("DEF-04 scale0 v1 failed: " + @debug.to_string(err))
    }
  }
  let build_scale0_v2 = fn(op_kind : String) -> @core.Schema {
    let binding = match op_kind {
      "lookup" =>
        @core.ComputationBinding::new(
          target=@core.BindingTarget::Property(
            record="Host",
            property="out_dec",
          ),
          spec=@core.ComputationSpec::Lookup(
            @core.LookupSpec::new(
              pointer_property="ref_id",
              target_entity="Source",
              projections=[
                @core.LookupProjectionField::new(
                  host_property="out_dec",
                  target_property="raw_int",
                ),
              ],
            ),
          ),
        )
      "min" =>
        @core.ComputationBinding::new(
          target=@core.BindingTarget::Property(
            record="Host",
            property="out_dec",
          ),
          spec=@core.ComputationSpec::Min(
            @core.MinSpec::new(
              record_name="Source",
              value_field="raw_int",
              join_key=Some(jk),
            ),
          ),
        )
      "max" =>
        @core.ComputationBinding::new(
          target=@core.BindingTarget::Property(
            record="Host",
            property="out_dec",
          ),
          spec=@core.ComputationSpec::Max(
            @core.MaxSpec::new(
              record_name="Source",
              value_field="raw_int",
              join_key=Some(jk),
            ),
          ),
        )
      _ =>
        @core.ComputationBinding::new(
          target=@core.BindingTarget::Property(
            record="Host",
            property="out_dec",
          ),
          spec=@core.ComputationSpec::LatestBy(
            @core.LatestBySpec::new(
              record_name="Source",
              order_field="seq",
              value_field="raw_int",
              join_key=Some(jk),
            ),
          ),
        )
    }
    @core.Schema::compile([
      @core.SchemaModule::new("base", entities=[
        @core.Entity::new("Host", properties=[
          @core.Property::new(
            "ref_id",
            @core.PropertyKind::Scalar(@core.ScalarType::Id),
            nullable=true,
          ),
          @core.Property::new(
            "out_dec",
            @core.PropertyKind::Scalar(
              @core.ScalarType::Decimal(precision=6, scale=0),
            ),
            nullable=true,
          ),
        ]),
        @core.Entity::new("Source", properties=[
          @core.Property::new(
            "owner_id",
            @core.PropertyKind::Scalar(@core.ScalarType::Id),
          ),
          @core.Property::new(
            "seq",
            @core.PropertyKind::Scalar(@core.ScalarType::Int),
          ),
          @core.Property::new(
            "raw_int",
            @core.PropertyKind::Scalar(@core.ScalarType::Int),
          ),
        ]),
      ]),
      @core.SchemaModule::new("rules", computation_bindings=[binding]),
    ]) catch {
      err => abort("DEF-04 scale0 v2 failed: " + @debug.to_string(err))
    }
  }

  for op_kind in ["lookup", "min", "max", "latest_by"] {
    let s1 = build_scale0_v1()
    let s2 = build_scale0_v2(op_kind)
    // 2a. Overflowing Int(9999999) into Decimal(6, 0) MUST reject!
    let sq_ov : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    let c1 = @runtime.Controller::new(
      s1,
      sq_ov,
      clock=@runtime.ManualClock::new(initial_ms=fixed_now),
    )
    let _ = engine.setup(c1, options=SetupMigrationOptions::install())
    let _ = c1.create_fact(
      "Source",
      Map([
        ("id", @driver.SqlValue::Text("s1")),
        ("owner_id", @driver.SqlValue::Text("h1")),
        ("seq", @driver.SqlValue::Int(1L)),
        ("raw_int", @driver.SqlValue::Int(9999999L)),
      ]),
    )
    let _ = c1.create_fact(
      "Host",
      Map([
        ("id", @driver.SqlValue::Text("h1")),
        ("ref_id", @driver.SqlValue::Text("s1")),
      ]),
    )
    let c2 = @runtime.Controller::new(
      s2,
      sq_ov,
      clock=@runtime.ManualClock::new(initial_ms=fixed_now),
    )
    @computations.register_builtin_computations_on_controller(c2)
    let d = engine.generate_migration_diff(c2)
    let app = c0207_approve_all(d)
    let mut rejected = false
    try {
      let _ = engine.migrate(
        c2,
        options=MigrationOptions::new(approved_diff=Some(app)),
      )
    } catch {
      _ => rejected = true
    }
    assert_true(rejected)

    // 2b. In-bounds Int(123456) into Decimal(6, 0) MUST succeed via set-based SQL!
    let sq_ok : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    let c1b = @runtime.Controller::new(
      s1,
      sq_ok,
      clock=@runtime.ManualClock::new(initial_ms=fixed_now),
    )
    let _ = engine.setup(c1b, options=SetupMigrationOptions::install())
    let _ = c1b.create_fact(
      "Source",
      Map([
        ("id", @driver.SqlValue::Text("s1")),
        ("owner_id", @driver.SqlValue::Text("h1")),
        ("seq", @driver.SqlValue::Int(1L)),
        ("raw_int", @driver.SqlValue::Int(123456L)),
      ]),
    )
    let _ = c1b.create_fact(
      "Host",
      Map([
        ("id", @driver.SqlValue::Text("h1")),
        ("ref_id", @driver.SqlValue::Text("s1")),
      ]),
    )
    let c2b = @runtime.Controller::new(
      s2,
      sq_ok,
      clock=@runtime.ManualClock::new(initial_ms=fixed_now),
    )
    @computations.register_builtin_computations_on_controller(c2b)
    let d2 = engine.generate_migration_diff(c2b)
    let app2 = c0207_approve_all(d2)
    let plan2 = engine.migrate(
      c2b,
      options=MigrationOptions::new(approved_diff=Some(app2)),
    )
    assert_eq(plan2.execution_stats.set_based_sql_backfills, 1)
    let h1b = c2b
      .find_one(
        "Host",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("h1")),
      )
      .unwrap()
    assert_eq(
      h1b.get("out_dec"),
      Some(@driver.SqlValue::Decimal(c0207_dec("123456"))),
    )
  }
}

///|
/// Regression `[C02-07][DEF-05]`: `Lookup` via `ManyToMany` `JoinTable` `RelationPath`
/// targeting a `FilteredEntity` (`ActiveTag`) MUST match read-only upstream
/// `LookupHandle::evaluate_host_lookup` / fresh-DB oracle 100% (selecting min link `oid` first,
/// then checking view membership — NOT pre-filtering before `ORDER BY id ASC LIMIT 1`).
async fn run_c02_07_def05_lookup_jt_filtered_on_driver(
  mig_raw : &@driver.DatabaseDriver,
  fresh_raw : &@driver.DatabaseDriver,
) -> Unit {
  let fixed_now : Int64 = 1700005300000L
  let engine = MigrationEngine::new()
  let tag_ent = @core.Entity::new("Tag", properties=[
    @core.Property::new(
      "active",
      @core.PropertyKind::Scalar(@core.ScalarType::Boolean),
    ),
    @core.Property::new(
      "label",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
  ])
  let active_tag = @core.Entity::filtered(
    "ActiveTag",
    base_entity="Tag",
    match_exp=@core.BoolExp::atom(
      "active",
      @core.MatchOp::Eq(Json::boolean(true)),
    ),
  )
  let item_v1 = @core.Entity::new("Item", properties=[
    @core.Property::new(
      "name",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
  ])
  let item_v2 = @core.Entity::new("Item", properties=[
    @core.Property::new(
      "name",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    @core.Property::new(
      "first_active_label",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      nullable=true,
    ),
  ])
  let rel = @core.Relation::new(
    name=Some("ItemTags"),
    source="Item",
    source_property="tags",
    target="Tag",
    target_property="items",
    cardinality=@core.Cardinality::ManyToMany,
  )
  let s_v1 = @core.Schema::new(entities=[tag_ent, item_v1], relations=[rel]) catch {
    err => abort("DEF-05 v1 schema failed: " + @debug.to_string(err))
  }
  let s_v2 = @core.Schema::compile([
    @core.SchemaModule::new("base", entities=[tag_ent, active_tag, item_v2], relations=[
      rel,
    ]),
    @core.SchemaModule::new("rules", computation_bindings=[
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Property(
          record="Item",
          property="first_active_label",
        ),
        spec=@core.ComputationSpec::Lookup(
          @core.LookupSpec::new(
            pointer_property="tags",
            target_entity="ActiveTag",
            projections=[
              @core.LookupProjectionField::new(
                host_property="first_active_label",
                target_property="label",
                default_value=Some(Json::string("NONE")),
              ),
            ],
            join_key=Some(@core.JoinKeySpec::relation_path("ItemTags")),
          ),
        ),
      ),
    ]),
  ]) catch {
    err => abort("DEF-05 v2 schema failed: " + @debug.to_string(err))
  }

  let seed = async fn(ctrl : @runtime.Controller) -> Unit {
    let _ = ctrl.create_fact(
      "Tag",
      Map([
        ("id", @driver.SqlValue::Text("tag_1")),
        ("active", @driver.SqlValue::Bool(false)),
        ("label", @driver.SqlValue::Text("InactiveMin")),
      ]),
    )
    let _ = ctrl.create_fact(
      "Tag",
      Map([
        ("id", @driver.SqlValue::Text("tag_2")),
        ("active", @driver.SqlValue::Bool(true)),
        ("label", @driver.SqlValue::Text("ActiveOne")),
      ]),
    )
    // i_filtered_min: links to tag_1 (inactive, min id) AND tag_2 (active) -> LookupHandle yields "NONE"!
    let _ = ctrl.create_fact(
      "Item",
      Map([
        ("id", @driver.SqlValue::Text("i_filtered_min")),
        ("name", @driver.SqlValue::Text("MinFiltered")),
      ]),
    )
    // i_active_min: links ONLY to tag_2 (active) -> LookupHandle yields "ActiveOne"!
    let _ = ctrl.create_fact(
      "Item",
      Map([
        ("id", @driver.SqlValue::Text("i_active_min")),
        ("name", @driver.SqlValue::Text("MinActive")),
      ]),
    )
    let _ = ctrl.create_relation("ItemTags", "i_filtered_min", "tag_1")
    let _ = ctrl.create_relation("ItemTags", "i_filtered_min", "tag_2")
    let _ = ctrl.create_relation("ItemTags", "i_active_min", "tag_2")
  }

  let c_v1 = @runtime.Controller::new(
    s_v1,
    mig_raw,
    clock=@runtime.ManualClock::new(initial_ms=fixed_now),
  )
  let _ = engine.setup(c_v1, options=SetupMigrationOptions::install())
  seed(c_v1)

  let c_v2 = @runtime.Controller::new(
    s_v2,
    mig_raw,
    clock=@runtime.ManualClock::new(initial_ms=fixed_now),
  )
  @computations.register_builtin_computations_on_controller(c_v2)
  let diff = engine.generate_migration_diff(c_v2)
  let approved = c0207_approve_all(diff)
  let plan = engine.migrate(
    c_v2,
    options=MigrationOptions::new(approved_diff=Some(approved)),
  )
  // Must explicitly fall back (0 set-based SQL pushdown) to stay 100% faithful to LookupHandle!
  assert_eq(plan.execution_stats.set_based_sql_backfills, 0)

  let c_fresh = @runtime.Controller::new(
    s_v2,
    fresh_raw,
    clock=@runtime.ManualClock::new(initial_ms=fixed_now),
  )
  @computations.register_builtin_computations_on_controller(c_fresh)
  let _ = engine.setup(c_fresh, options=SetupMigrationOptions::install())
  seed(c_fresh)

  let fields = ["id", "name", "first_active_label"]
  assert_eq(
    c0207_snapshot_entity(c_v2, "Item", fields),
    c0207_snapshot_entity(c_fresh, "Item", fields),
  )
  let i1 = c_v2
    .find_one(
      "Item",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("i_filtered_min")),
    )
    .unwrap()
  let i2 = c_v2
    .find_one(
      "Item",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("i_active_min")),
    )
    .unwrap()
  assert_eq(i1.get("first_active_label"), Some(@driver.SqlValue::Text("NONE")))
  assert_eq(
    i2.get("first_active_label"),
    Some(@driver.SqlValue::Text("ActiveOne")),
  )
}

///|
async test "[C02-07][DEF-05] Lookup over JoinTable RelationPath targeting FilteredEntity parity (SQLite + PG)" {
  let sq_mig : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let sq_fresh : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_c02_07_def05_lookup_jt_filtered_on_driver(sq_mig, sq_fresh)

  @driver.with_isolated_pg_db("c0207_def05_mig", async fn(pg_mig) {
    @driver.with_isolated_pg_db("c0207_def05_fresh", async fn(pg_fresh) {
      run_c02_07_def05_lookup_jt_filtered_on_driver(pg_mig, pg_fresh)
    })
  })
}
