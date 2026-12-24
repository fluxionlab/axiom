///|
/// Black-box contract test verifying the tightened public API surface of
/// `fluxionlab/axiom/migration` (all 13 exported top-level values + `MigrationEngine`).
async test "migration public API black-box lifecycle (V1->V2)" {
  assert_true(@migration.all_migration_fault_points().length() > 0)
  assert_eq(@migration.migration_manifest_table_name, "_MigrationManifest_")

  let item_v1 = @core.Entity::new("PubItem", properties=[
    @core.Property::string("name", nullable=false),
  ])
  let schema_v1 = @core.Schema::new(entities=[item_v1])

  let item_v2 = @core.Entity::new("PubItem", properties=[
    @core.Property::string("name", nullable=false),
    @core.Property::string(
      "currency",
      default_value=Some(@core.DefaultValueSpec::literal(Json::string("USD"))),
    ),
  ])
  let item_count_dict = @core.RealDictionary::new(
    "pub_item_count",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(@core.CountSpec::new(record_name="PubItem")),
    ),
  )
  let schema_v2 = @core.Schema::new(entities=[item_v2], dictionaries=[
    item_count_dict,
  ])

  let m1 = @migration.build_migration_manifest(schema_v1)
  let m2 = @migration.build_migration_manifest(schema_v2)
  assert_true(m1.model_hash != m2.model_hash)
  let compat_m2 = @migration.declare_migration_compatibility(m2, m1, {
    from_model_hash: m1.model_hash,
    compatible: true,
    reasons: ["additive_column_and_dict"],
  })
  assert_true(compat_m2.compatible_from is Some(_))

  let driver = @driver.SqliteDriver::open_memory()
  let engine = @migration.MigrationEngine::new()

  let ctrl_v1 = @runtime.Controller::new(
    schema_v1,
    driver,
    clock=@runtime.ManualClock::new(initial_ms=1000L),
    registry=@computations.builtin_computation_registry(schema_v1),
  )
  ctrl_v1.setup()
  let baseline = engine.create_migration_baseline(ctrl_v1)
  assert_eq(baseline.model_hash, m1.model_hash)
  @migration.save_migration_manifest(driver, baseline, 1001L)
  let loaded = @migration.load_migration_manifest(driver)
  assert_eq(loaded.map(fn(m) { m.model_hash }), Some(m1.model_hash))

  let _ = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("PubItem", Map([("name", @driver.SqlValue::Text("alpha"))]))

  let ctrl_v2 = @runtime.Controller::new(
    schema_v2,
    driver,
    clock=@runtime.ManualClock::new(initial_ms=2000L),
    registry=@computations.builtin_computation_registry(schema_v2),
  )
  let diff = engine.generate_migration_diff(ctrl_v2)
  assert_eq(@migration.compute_migration_diff_hash(diff), diff.diff_hash)
  let decisions : Array[@migration.MigrationDecision] = []
  for req in diff.required_decisions {
    match req {
      @migration.MigrationDecisionRequirement::Computation(
        id~,
        data_context~,
        recommended_decision~,
        ..
      ) =>
        decisions.push(
          @migration.MigrationDecision::Computation(
            id~,
            data_context~,
            decision=recommended_decision,
            reason="approve additive count dictionary",
          ),
        )
      _ => ()
    }
  }
  let approved = @migration.approve_migration_diff(diff, decisions)
  let _ = engine.validate_approved_diff(ctrl_v2, Some(approved))
  let plan = engine.migrate(
    ctrl_v2,
    options=@migration.MigrationOptions::new(approved_diff=Some(approved)),
  )
  assert_eq(plan.to_model_hash, m2.model_hash)

  let catalog = @migration.introspect_database_catalog(driver)
  assert_true(catalog.tables.contains("PubItem"))
  let runs = @migration.list_migration_runs(driver)
  assert_eq(runs.length(), 1)
  assert_true(@migration.load_latest_migration_run(driver) is Some(_))
  assert_true(@migration.load_unfinished_migration_run(driver) is None)
  let discarded_missing = @migration.discard_unfinished_migration_run(
    driver, "nonexistent-run",
  )
  assert_false(discarded_missing)
  let mut rejected_succeeded_discard = false
  try {
    let _ = @migration.discard_unfinished_migration_run(driver, runs[0].id)
  } catch {
    @migration.MigrationError::InvalidApprovedDiff(..) =>
      rejected_succeeded_discard = true
    _ => ()
  }
  assert_true(rejected_succeeded_discard)

  let rows = ctrl_v2.storage(@kernel.Cap::mint()).find(driver, "PubItem")
  assert_eq(rows.length(), 1)
  assert_eq(rows[0].get("currency"), Some(@driver.SqlValue::Text("USD")))
  assert_eq(
    ctrl_v2.get_global_value("pub_item_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  @driver.DatabaseDriver::close(driver)
}
