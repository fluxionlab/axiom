///|
/// Transitional compatibility tests verifying `src/migration/` handles
/// `ColumnLogicalKind::Decimal(18, 6)`, `CheckConstraint` (`axiom_chk_*`), and
/// explicit + Pass 5 + `KeyedProjection` secondary indexes (`idx_*`, `idx_inf_*`, `idx_kp_*`)
/// cleanly with zero false-positive violations on both SQLite and real PostgreSQL 18.4.

///|
fn build_v2_migration_compat_schema(
  include_check~ : Bool = true,
) -> @core.Schema raise @core.SchemaError {
  let checks : Array[@core.CheckConstraint] = if include_check {
    [
      @core.CheckConstraint::new(
        "balance_cap",
        @core.ScalarExpr::lte(
          @core.ScalarExpr::add(
            @core.ScalarExpr::col("reserved"),
            @core.ScalarExpr::col("spent"),
          ),
          @core.ScalarExpr::col("limit_amt"),
        ),
        violation_code=Some("LIMIT_EXCEEDED"),
      ),
      @core.CheckConstraint::new(
        "limit_non_negative",
        @core.ScalarExpr::gte(
          @core.ScalarExpr::col("limit_amt"),
          @core.ScalarExpr::decimal(
            @core.DecimalValue::from_string("0.000000") catch {
              _ => abort("unreachable")
            },
          ),
        ),
      ),
    ]
  } else {
    []
  }
  let wallet = @core.Entity::new(
    "Wallet",
    properties=[
      @core.Property::string("owner_id", nullable=false),
      @core.Property::decimal("reserved", precision=18, scale=6, nullable=false),
      @core.Property::decimal("spent", precision=18, scale=6, nullable=false),
      @core.Property::decimal(
        "limit_amt",
        precision=18,
        scale=6,
        nullable=false,
      ),
      @core.Property::string("status", nullable=false),
    ],
    check_constraints=checks,
    indexes=[
      @core.IndexSpec::new("by_owner_status", ["owner_id", "status"]),
      @core.IndexSpec::new(
        "active_owner_uniq",
        ["owner_id"],
        unique=true,
        where_clause=Some(
          @core.BoolExp::atom(
            "status",
            @core.MatchOp::eq(Json::string("active")),
          ),
        ),
      ),
    ],
  )
  let wallet_summary = @core.Entity::new("WalletSummary", properties=[
    @core.Property::string("owner_id", nullable=false),
    @core.Property::decimal("total_spent", precision=18, scale=6, nullable=true),
  ])
  let mod = @core.SchemaModule::new(
    "v2_compat",
    entities=[wallet, wallet_summary],
    computation_bindings=[
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Entity("WalletSummary"),
        spec=@core.ComputationSpec::KeyedProjection(
          @core.KeyedProjectionSpec::single_source(
            record_name="Wallet",
            key_properties=["owner_id"],
            callback_name="project_wallet_summary",
            attribute_query=["owner_id", "spent"],
          ),
        ),
        id=Some("kp_wallet_summary"),
      ),
    ],
  )
  @core.Schema::compile([mod])
}

///|
async fn run_v2_migration_compat_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let schema_v1 = build_v2_migration_compat_schema(include_check=true)
  let storage_v1 = @storage.ERStorage::new(schema_v1, driver.dialect())
  storage_v1.setup(driver)
  ensure_framework_tables(storage_v1, driver)

  // 1. Setup acceptance & catalog superset check must report 0 violations
  //    (zero false-positive "extra managed index" for idx_*, exact match for axiom_chk_* & Decimal)
  let manifest_v1 = build_migration_manifest(schema_v1)
  let violations_v1 = find_catalog_superset_violations(
    storage_v1, driver, manifest_v1,
  )
  assert_eq(violations_v1, [])

  // 2. Removing the CheckConstraint in schema_v2 must be detected as Extra ManagedConstraintKind::Check
  let schema_v2 = build_v2_migration_compat_schema(include_check=false)
  let storage_v2 = @storage.ERStorage::new(schema_v2, driver.dialect())
  let catalog = introspect_database_catalog(driver)
  let violations_v2 = find_constraint_reconciliation_violations(
    storage_v2, catalog,
  )
  assert_eq(violations_v2.length(), 2)
  for v in violations_v2 {
    assert_eq(v.constraint_status, Some(ConstraintMismatchStatus::Extra))
    assert_eq(v.constraint_kind, Some(@storage.ManagedConstraintKind::Check))
  }
  let phys_names = violations_v2.map(fn(v) { v.physical_name.unwrap_or("") })
  assert_true(
    phys_names.contains(
      @storage.managed_check_constraint_name("Wallet", "balance_cap"),
    ),
  )
  assert_true(
    phys_names.contains(
      @storage.managed_check_constraint_name("Wallet", "limit_non_negative"),
    ),
  )
}

///|
async test "Migration catalog/setup_acceptance transitional compatibility for Decimal, axiom_chk_* & idx_* (SQLite + PG)" {
  let sq : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_v2_migration_compat_suite(sq)
  sq.close()

  let _ : Unit = @driver.with_isolated_pg_db(
    "c01_mig_compat",
    max_connections=4,
    async fn(pg) {
      let pg_drv : &@driver.DatabaseDriver = pg
      run_v2_migration_compat_suite(pg_drv)
    },
  )
}
