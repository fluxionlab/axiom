///|
/// White-box migration tests verifying dual-point `_RealDictionary_` alignment for
/// `Every` and `Any` persisted `__axiom_bool__:` dual counters:
/// 1. `clear_computation_internal_cache_in_tx` clears `__axiom_bool__:<handle_id>:%`
///    without touching unrelated handles.
/// 2. Set-based SQL backfill (`set_backfill.mbt`) for `Every(not_empty=false)`,
///    `Every(not_empty=true)`, and `Any` atomically clears stale `__axiom_bool__:`
///    entries and seeds exact `{"t":total,"m":matched}` counters so immediate
///    post-migration witness-loss deletions and flips run in O(1) with zero
///    full recomputations and zero drift across SQLite and PostgreSQL.

///|
fn bool_mig_as_bool(v : @driver.SqlValue?) -> Bool {
  match v {
    Some(@driver.SqlValue::Bool(b)) => b
    Some(@driver.SqlValue::Int(i)) => i != 0L
    _ => false
  }
}

///|
async fn run_bool_agg_migration_takeover_and_incremental(
  raw_drv : &@driver.DatabaseDriver,
  label : String,
) -> Unit raise Error {
  let fixed_now : Int64 = 1770000000000L
  let engine = MigrationEngine::new()

  // V1 schema: plain fact boolean columns (no derived computations yet)
  let s_v1 = @core.Schema::compile([
    @core.SchemaModule::new("bool_mig_v1", entities=[
      @core.Entity::new("BoolMigBucket", properties=[
        @core.Property::string("code"),
        @core.Property::boolean("all_ok_vac", nullable=true),
        @core.Property::boolean("all_ok_ne", nullable=true),
        @core.Property::boolean("any_ok", nullable=true),
      ]),
      @core.Entity::new("BoolMigItem", properties=[
        @core.Property::string("code"),
        @core.Property::boolean("ok"),
      ]),
    ]),
  ])
  let c1 = @runtime.Controller::new(
    s_v1,
    raw_drv,
    clock=@runtime.ManualClock::new(initial_ms=fixed_now),
  )
  let _ = engine.setup(c1, options=SetupMigrationOptions::install())

  // Seed 2 buckets (b_mix has 1 true + 1 false; b_empty has 0 items)
  let b_mix = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BoolMigBucket",
      Map([
        ("code", @driver.SqlValue::Text("MIX")),
        ("all_ok_vac", @driver.SqlValue::Bool(true)),
        ("all_ok_ne", @driver.SqlValue::Bool(true)),
        ("any_ok", @driver.SqlValue::Bool(false)),
      ]),
    )
  let b_empty = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BoolMigBucket",
      Map([
        ("code", @driver.SqlValue::Text("EMP")),
        ("all_ok_vac", @driver.SqlValue::Bool(false)),
        ("all_ok_ne", @driver.SqlValue::Bool(true)),
        ("any_ok", @driver.SqlValue::Bool(true)),
      ]),
    )
  let b_mix_id = b_mix.id().unwrap()
  let b_empty_id = b_empty.id().unwrap()

  let it_true = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BoolMigItem",
      Map([
        ("code", @driver.SqlValue::Text("MIX")),
        ("ok", @driver.SqlValue::Bool(true)),
      ]),
    )
  let it_false = c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BoolMigItem",
      Map([
        ("code", @driver.SqlValue::Text("MIX")),
        ("ok", @driver.SqlValue::Bool(false)),
      ]),
    )
  let it_true_id = it_true.id().unwrap()
  let it_false_id = it_false.id().unwrap()

  // Inject deliberately poisoned stale `__axiom_bool__:` cache entries AND an unrelated key
  // that must remain untouched.
  let stale_mix_vac = @storage.internal_state_key(
    "bm_all_ok_vac",
    BooleanCounters(host_id=Some(b_mix_id)),
  )
  let stale_mix_ne = @storage.internal_state_key(
    "bm_all_ok_ne",
    BooleanCounters(host_id=Some(b_mix_id)),
  )
  let stale_mix_any = @storage.internal_state_key(
    "bm_any_ok",
    BooleanCounters(host_id=Some(b_mix_id)),
  )
  let stale_ghost = @storage.internal_state_key(
    "bm_all_ok_vac",
    BooleanCounters(host_id=Some("deleted_ghost_host")),
  )
  let unrelated_key = @storage.internal_state_key(
    "other_handle",
    BooleanCounters(host_id=Some(b_mix_id)),
  )
  c1
  .storage(@kernel.Cap::mint())
  .set_global_value(
    @kernel.Cap::mint(),
    raw_drv,
    stale_mix_vac,
    @driver.SqlValue::Text("{\"t\":99,\"m\":99}"),
  )
  c1
  .storage(@kernel.Cap::mint())
  .set_global_value(
    @kernel.Cap::mint(),
    raw_drv,
    stale_mix_ne,
    @driver.SqlValue::Text("{\"t\":99,\"m\":0}"),
  )
  c1
  .storage(@kernel.Cap::mint())
  .set_global_value(
    @kernel.Cap::mint(),
    raw_drv,
    stale_mix_any,
    @driver.SqlValue::Text("{\"t\":99,\"m\":99}"),
  )
  c1
  .storage(@kernel.Cap::mint())
  .set_global_value(
    @kernel.Cap::mint(),
    raw_drv,
    stale_ghost,
    @driver.SqlValue::Text("{\"t\":5,\"m\":5}"),
  )
  c1
  .storage(@kernel.Cap::mint())
  .set_global_value(
    @kernel.Cap::mint(),
    raw_drv,
    unrelated_key,
    @driver.SqlValue::Text("{\"t\":7,\"m\":3}"),
  )

  // Verify clear_computation_internal_cache_in_tx removes __axiom_bool__:<handle_id>: without
  // touching unrelated handles.
  let _ = @driver.with_transaction(@kernel.Cap::mint(), raw_drv, async fn(tx) {
    clear_computation_internal_cache_in_tx(
      c1.storage(@kernel.Cap::mint()),
      tx,
      { id: "bm_all_ok_vac", target: Global("bm_all_ok_vac"), },
    )
  })
  assert_eq(
    c1.storage(@kernel.Cap::mint()).get_global_value(raw_drv, stale_mix_vac),
    None,
  )
  assert_eq(
    c1.storage(@kernel.Cap::mint()).get_global_value(raw_drv, stale_ghost),
    None,
  )
  assert_eq(
    c1.storage(@kernel.Cap::mint()).get_global_value(raw_drv, unrelated_key),
    Some(@driver.SqlValue::Text("{\"t\":7,\"m\":3}")),
  )

  // Re-inject stale key before set-based SQL backfill migration to verify set_backfill.mbt
  // also cleans and reseeds fresh dual counters atomically.
  c1
  .storage(@kernel.Cap::mint())
  .set_global_value(
    @kernel.Cap::mint(),
    raw_drv,
    stale_ghost,
    @driver.SqlValue::Text("{\"t\":88,\"m\":88}"),
  )

  // V2 schema: Computation Takeover promoting the 3 fact columns to KeyEquiJoin Every/Any
  let ok_exp = @core.BoolExp::atom("ok", @core.MatchOp::Eq(Json::boolean(true)))
  let jk = @core.JoinKeySpec::equi_join([
    @core.KeyEquiJoinPair::new(host_property="code", source_property="code"),
  ])
  let s_v2 = @core.Schema::compile([
    @core.SchemaModule::new(
      "bool_mig_v2",
      entities=[
        @core.Entity::new("BoolMigBucket", properties=[
          @core.Property::string("code"),
          @core.Property::boolean("all_ok_vac", nullable=true),
          @core.Property::boolean("all_ok_ne", nullable=true),
          @core.Property::boolean("any_ok", nullable=true),
        ]),
        @core.Entity::new("BoolMigItem", properties=[
          @core.Property::string("code"),
          @core.Property::boolean("ok"),
        ]),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("bm_all_ok_vac"),
          target=@core.BindingTarget::Property(
            record="BoolMigBucket",
            property="all_ok_vac",
          ),
          join_key=Some(jk),
          spec=@core.ComputationSpec::Every(
            @core.EverySpec::new(
              record_name="BoolMigItem",
              match_exp=Some(ok_exp),
              not_empty=false,
            ),
          ),
        ),
        @core.ComputationBinding::new(
          id=Some("bm_all_ok_ne"),
          target=@core.BindingTarget::Property(
            record="BoolMigBucket",
            property="all_ok_ne",
          ),
          join_key=Some(jk),
          spec=@core.ComputationSpec::Every(
            @core.EverySpec::new(
              record_name="BoolMigItem",
              match_exp=Some(ok_exp),
              not_empty=true,
            ),
          ),
        ),
        @core.ComputationBinding::new(
          id=Some("bm_any_ok"),
          target=@core.BindingTarget::Property(
            record="BoolMigBucket",
            property="any_ok",
          ),
          join_key=Some(jk),
          spec=@core.ComputationSpec::Any(
            @core.AnySpec::new(
              record_name="BoolMigItem",
              match_exp=Some(ok_exp),
            ),
          ),
        ),
      ],
    ),
  ])

  let tracer = @computations.ExecutionTraceBook::new()
  let c2 = @runtime.Controller::new(
    s_v2,
    raw_drv,
    clock=@runtime.ManualClock::new(initial_ms=fixed_now),
  )
  @computations.register_builtin_computations_on_controller(
    c2,
    tracer=Some(tracer),
  )
  let diff = engine.generate_migration_diff(c2)
  let approved = approve_migration_diff(
    diff,
    c02_takeover_decisions(
      diff,
      default_strategy=TakeoverStrategy::TakeoverWithBackfill.as_str(),
    ),
  )
  let plan = engine.migrate(
    c2,
    options=MigrationOptions::new(approved_diff=Some(approved)),
  )

  // All 3 boolean aggregations MUST use set-based SQL backfill (zero keyset batches)
  assert_eq(
    plan.execution_stats.set_based_sql_backfills,
    3,
    msg=label + ": expected 3 set-based SQL backfills",
  )
  assert_eq(plan.execution_stats.keyset_batches_executed, 0)

  // Verify backfilled boolean values AND aligned persisted dual counters in _RealDictionary_
  let mix_0 = c2
    .find_one(
      "BoolMigBucket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(b_mix_id)),
    )
    .unwrap()
  let emp_0 = c2
    .find_one(
      "BoolMigBucket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(b_empty_id)),
    )
    .unwrap()
  assert_false(bool_mig_as_bool(mix_0.get("all_ok_vac")))
  assert_false(bool_mig_as_bool(mix_0.get("all_ok_ne")))
  assert_true(bool_mig_as_bool(mix_0.get("any_ok")))
  assert_true(bool_mig_as_bool(emp_0.get("all_ok_vac")))
  assert_false(bool_mig_as_bool(emp_0.get("all_ok_ne")))
  assert_false(bool_mig_as_bool(emp_0.get("any_ok")))

  assert_eq(
    c2.storage(@kernel.Cap::mint()).get_global_value(raw_drv, stale_ghost),
    None,
  )
  assert_eq(
    c2.storage(@kernel.Cap::mint()).get_global_value(raw_drv, stale_mix_vac),
    Some(@driver.SqlValue::Text("{\"t\":2,\"m\":1}")),
  )
  assert_eq(
    c2.storage(@kernel.Cap::mint()).get_global_value(raw_drv, stale_mix_ne),
    Some(@driver.SqlValue::Text("{\"t\":2,\"m\":1}")),
  )
  assert_eq(
    c2.storage(@kernel.Cap::mint()).get_global_value(raw_drv, stale_mix_any),
    Some(@driver.SqlValue::Text("{\"t\":2,\"m\":1}")),
  )
  assert_eq(
    c2
    .storage(@kernel.Cap::mint())
    .get_global_value(
      raw_drv,
      @storage.internal_state_key(
        "bm_all_ok_ne",
        BooleanCounters(host_id=Some(b_empty_id)),
      ),
    ),
    Some(@driver.SqlValue::Text("{\"t\":0,\"m\":0}")),
  )
  assert_eq(
    c2.storage(@kernel.Cap::mint()).get_global_value(raw_drv, unrelated_key),
    Some(@driver.SqlValue::Text("{\"t\":7,\"m\":3}")),
  )

  // Immediate post-migration witness-loss delete of `it_false` MUST restore Every to true
  // with ZERO full recomputes and ZERO drift!
  tracer.reset_all()
  let _ = c2
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "BoolMigItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(it_false_id)),
    )
  let mix_1 = c2
    .find_one(
      "BoolMigBucket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(b_mix_id)),
    )
    .unwrap()
  assert_true(bool_mig_as_bool(mix_1.get("all_ok_vac")))
  assert_true(bool_mig_as_bool(mix_1.get("all_ok_ne")))
  assert_true(bool_mig_as_bool(mix_1.get("any_ok")))

  // Delete remaining `it_true` -> empties MIX (all_ok_ne=false, any_ok=false, all_ok_vac=true), still 0 full recomputes!
  let _ = c2
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "BoolMigItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(it_true_id)),
    )
  let mix_2 = c2
    .find_one(
      "BoolMigBucket",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(b_mix_id)),
    )
    .unwrap()
  assert_true(bool_mig_as_bool(mix_2.get("all_ok_vac")))
  assert_false(bool_mig_as_bool(mix_2.get("all_ok_ne")))
  assert_false(bool_mig_as_bool(mix_2.get("any_ok")))

  for hid in ["bm_all_ok_vac", "bm_all_ok_ne", "bm_any_ok"] {
    let tr = tracer.get(hid).unwrap()
    assert_eq(
      tr.full_recompute_count(),
      0,
      msg=label +
        ": post-migration witness-loss triggered full_recompute on " +
        hid,
    )
    assert_true(
      tr.incremental_count() >= 2,
      msg=label + ": expected >= 2 O(1) incremental updates on " + hid,
    )
  }
}

///|
async test "migration set_backfill aligns persisted Every/Any dual counters for zero-drift post-migration witness-loss on SQLite" {
  let drv : &@driver.DatabaseDriver = (
    @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
  defer @async.protect_from_cancel(async fn() { drv.close() })
  run_bool_agg_migration_takeover_and_incremental(drv, "sqlite")
}

///|
async test "migration set_backfill aligns persisted Every/Any dual counters for zero-drift post-migration witness-loss on PostgreSQL" {
  @driver.with_isolated_pg_db("mig_bool_dual_cnt", async fn(pg) {
    let drv : &@driver.DatabaseDriver = (pg : &@driver.DatabaseDriver)
    run_bool_agg_migration_takeover_and_incremental(drv, "postgres")
  })
}
