///|
/// Bad-truth sensitivity qualification for both migration fuzz oracles (`14` injected
/// fault classes = 8 v1 + 6 Axiom v2 across `migration_generative_fuzz`,
/// `migration_v2_modular_generative_fuzz`, and `migration_destructive_fuzz`,
/// every one failing immediately with `seed=` and `step=` diagnostics on SQLite + real
/// PostgreSQL 18.4 × `native`/`js`), plus `AXIOM_MIGRATION_FUZZ_SEEDS` parser verification and
/// `src/runtime` backward-compatibility hygiene smoke.

///|
async fn q1_assert_bad_truth_fails(
  label : String,
  run : async () -> Unit,
) -> Unit {
  let mut caught_msg : String? = None
  run() catch {
    err => caught_msg = Some(@debug.to_string(err))
  }
  match caught_msg {
    None =>
      fail(
        "[bad-truth-qualification] fault '" +
        label +
        "' unexpectedly PASSED (oracle blind spot!)",
      )
    Some(msg) => {
      if !msg.contains("seed=") {
        fail(
          "[bad-truth-qualification] fault '" +
          label +
          "' failed without printing 'seed=': " +
          msg,
        )
      }
      if !msg.contains("step=") {
        fail(
          "[bad-truth-qualification] fault '" +
          label +
          "' failed without printing 'step=': " +
          msg,
        )
      }
    }
  }
}

///|
async fn q1_run_qualification_on_backend(
  backend_label : String,
  sqlite_path : String?,
  pg_url : String?,
) -> Unit {
  // 1. Positive controls: all three fuzz runners pass cleanly with NoFault
  run_generative_fuzz_seed(
    backend_label,
    sqlite_path,
    pg_url,
    2,
    bad_truth=GenFuzzBadTruth::NoFault,
  )
  run_v2_modular_generative_fuzz_seed(
    backend_label,
    sqlite_path,
    pg_url,
    2,
    bad_truth=GenV2BadTruth::NoFault,
  )
  run_destructive_fuzz_seed(
    backend_label,
    sqlite_path,
    pg_url,
    1,
    bad_truth=DestrFuzzBadTruth::NoFault,
  )

  // 2. Eight injected bad-truth fault classes across both fuzz oracles
  // (a) Generative fuzz oracle: MissingDefaultBackfill
  q1_assert_bad_truth_fails(backend_label + "/Gen:MissingDefaultBackfill", async fn() {
    run_generative_fuzz_seed(
      backend_label,
      sqlite_path,
      pg_url,
      1,
      bad_truth=GenFuzzBadTruth::MissingDefaultBackfill,
    )
  })
  // (b) Generative fuzz oracle: AggregateCountDrift
  q1_assert_bad_truth_fails(backend_label + "/Gen:AggregateCountDrift", async fn() {
    run_generative_fuzz_seed(
      backend_label,
      sqlite_path,
      pg_url,
      3,
      bad_truth=GenFuzzBadTruth::AggregateCountDrift,
    )
  })
  // (c) Generative fuzz oracle: DataFidelityMutation
  q1_assert_bad_truth_fails(backend_label + "/Gen:DataFidelityMutation", async fn() {
    run_generative_fuzz_seed(
      backend_label,
      sqlite_path,
      pg_url,
      5,
      bad_truth=GenFuzzBadTruth::DataFidelityMutation,
    )
  })
  // (d) Generative fuzz oracle: KillResumeIncompleteConvergence (seed=2 triggers deterministic phase fault)
  q1_assert_bad_truth_fails(
    backend_label + "/Gen:KillResumeIncompleteConvergence",
    async fn() {
      run_generative_fuzz_seed(
        backend_label,
        sqlite_path,
        pg_url,
        2,
        bad_truth=GenFuzzBadTruth::KillResumeIncompleteConvergence,
      )
    },
  )
  // (e) Destructive fuzz oracle: StaleTransformRowLeftBehind
  q1_assert_bad_truth_fails(
    backend_label + "/Destr:StaleTransformRowLeftBehind",
    async fn() {
      run_destructive_fuzz_seed(
        backend_label,
        sqlite_path,
        pg_url,
        1,
        bad_truth=DestrFuzzBadTruth::StaleTransformRowLeftBehind,
      )
    },
  )
  // (f) Destructive fuzz oracle: FilteredExitMissedDownstream
  q1_assert_bad_truth_fails(
    backend_label + "/Destr:FilteredExitMissedDownstream",
    async fn() {
      run_destructive_fuzz_seed(
        backend_label,
        sqlite_path,
        pg_url,
        3,
        bad_truth=DestrFuzzBadTruth::FilteredExitMissedDownstream,
      )
    },
  )
  // (g) Destructive fuzz oracle: SpuriousApprovalForNewHost
  q1_assert_bad_truth_fails(
    backend_label + "/Destr:SpuriousApprovalForNewHost",
    async fn() {
      run_destructive_fuzz_seed(
        backend_label,
        sqlite_path,
        pg_url,
        7,
        bad_truth=DestrFuzzBadTruth::SpuriousApprovalForNewHost,
      )
    },
  )
  // (h) Destructive fuzz oracle: StateOnlyUnexpectedDeletion
  q1_assert_bad_truth_fails(
    backend_label + "/Destr:StateOnlyUnexpectedDeletion",
    async fn() {
      run_destructive_fuzz_seed(
        backend_label,
        sqlite_path,
        pg_url,
        9,
        bad_truth=DestrFuzzBadTruth::StateOnlyUnexpectedDeletion,
      )
    },
  )

  // 2B. Six new Axiom v2 bad-truth fault classes (total = 14 >= 12 classes!)
  // (i) Generative v2 oracle: CrossModuleSignatureDrift (Open Schema module relocation AST signature drift)
  q1_assert_bad_truth_fails(
    backend_label + "/GenV2:CrossModuleSignatureDrift",
    async fn() {
      run_v2_modular_generative_fuzz_seed(
        backend_label,
        sqlite_path,
        pg_url,
        3,
        bad_truth=GenV2BadTruth::CrossModuleSignatureDrift,
      )
    },
  )
  // (j) Generative v2 oracle: MissingManagedIndex (dropped explicit or Pass 5 inferred secondary index)
  q1_assert_bad_truth_fails(backend_label + "/GenV2:MissingManagedIndex", async fn() {
    run_v2_modular_generative_fuzz_seed(
      backend_label,
      sqlite_path,
      pg_url,
      4,
      bad_truth=GenV2BadTruth::MissingManagedIndex,
    )
  })
  // (k) Generative v2 oracle: ColumnPromotionScaleDrift (Int -> Decimal(18,4) scale corruption)
  q1_assert_bad_truth_fails(
    backend_label + "/GenV2:ColumnPromotionScaleDrift",
    async fn() {
      run_v2_modular_generative_fuzz_seed(
        backend_label,
        sqlite_path,
        pg_url,
        5,
        bad_truth=GenV2BadTruth::ColumnPromotionScaleDrift,
      )
    },
  )
  // (l) Generative v2 oracle: KeysetBatchResumeRowOmitted (small batch_size Keyset kill-resume row omission)
  q1_assert_bad_truth_fails(
    backend_label + "/GenV2:KeysetBatchResumeRowOmitted",
    async fn() {
      run_v2_modular_generative_fuzz_seed(
        backend_label,
        sqlite_path,
        pg_url,
        6,
        bad_truth=GenV2BadTruth::KeysetBatchResumeRowOmitted,
      )
    },
  )
  // (m) Destructive v2 oracle: LossyNarrowingFailOpen (lossy column narrowing fails to block)
  q1_assert_bad_truth_fails(backend_label + "/DestrV2:LossyNarrowingFailOpen", async fn() {
    run_destructive_fuzz_seed(
      backend_label,
      sqlite_path,
      pg_url,
      27,
      bad_truth=DestrFuzzBadTruth::LossyNarrowingFailOpen,
    )
  })
  // (n) Destructive v2 oracle: TakeoverOrAtomicGuardViolation (guarded batch_size rollback leaks checkpoint_json)
  q1_assert_bad_truth_fails(
    backend_label + "/DestrV2:TakeoverOrAtomicGuardViolation",
    async fn() {
      run_destructive_fuzz_seed(
        backend_label,
        sqlite_path,
        pg_url,
        37,
        bad_truth=DestrFuzzBadTruth::TakeoverOrAtomicGuardViolation,
      )
    },
  )

  // 3. src/runtime backward-compatibility smoke (plain Controller::setup without hooks + SetupAcceptanceHook)
  match (sqlite_path, pg_url) {
    (Some(p), None) => mig_fuzz_reset_sqlite_file(p)
    (None, Some(u)) => mig_fuzz_reset_pg(u)
    _ => fail("invalid backend")
  }
  let drv : &@driver.DatabaseDriver = match (sqlite_path, pg_url) {
    (Some(p), None) => mig_fuzz_open_sqlite_file(p)
    (None, Some(u)) => @driver.PostgresDriver::open(u)
    _ => fail("invalid backend")
  }
  let compat_schema = @core.Schema::new(
    entities=[
      @core.Entity::new("CompatItem", properties=[
        @core.Property::string("name", nullable=false),
      ]),
    ],
    dictionaries=[
      @core.RealDictionary::new(
        "compat_cnt",
        @core.ScalarType::Int,
        computation=Some(
          @core.ComputationSpec::Count(
            @core.CountSpec::new(record_name="CompatItem"),
          ),
        ),
      ),
    ],
  )
  let clock = @runtime.ManualClock::new(initial_ms=1720000000000L)
  // Legacy Controller::setup() with NO setup hook registered behaves identically to baseline
  let legacy_ctrl = @runtime.Controller::new(compat_schema, drv, clock~)
  @computations.register_builtin_computations_on_controller(legacy_ctrl)
  legacy_ctrl.setup()
  let row1 = legacy_ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "CompatItem",
      Map([("name", @driver.SqlValue::Text("legacy-1"))]),
    )
  assert_true(row1.id() is Some(_))
  assert_eq(
    legacy_ctrl.get_global_value("compat_cnt"),
    Some(@driver.SqlValue::Int(1L)),
  )
  // The tables that setup has made are not those of an installation by the hook: it does not take
  // them, and what is there is recorded as a baseline.
  let engine = MigrationEngine::new()
  let hooked = fn(options : SetupMigrationOptions) {
    let ctrl = @runtime.Controller::new(compat_schema, drv, clock~)
    @computations.register_builtin_computations_on_controller(ctrl)
    let hook = engine.as_setup_hook(options~)
    ctrl.register_setup_hook(hook)
    (ctrl, hook)
  }
  let (installing, refused) = hooked(SetupMigrationOptions::install())
  try {
    installing.setup_with_mode(@runtime.SetupMode::Install)
    fail("tables of a setup without the hook were taken")
  } catch {
    @runtime.RuntimeError::Unsupported(message) =>
      assert_true(message.contains("create_migration_baseline"), msg=message)
    err => raise err
  }
  assert_true(refused.last_error() is Some(_))
  assert_true(load_migration_manifest(drv) is None)
  // The engine wants a table for timers where anything is computed.
  ensure_framework_tables(legacy_ctrl.storage(@kernel.Cap::mint()), drv)
  let _ = engine.create_migration_baseline(legacy_ctrl)
  let (hooked_ctrl, hook) = hooked(SetupMigrationOptions::attach())
  hooked_ctrl.setup_with_mode(@runtime.SetupMode::Attach)
  assert_eq(hook.last_error(), None)
  let manifest_opt = load_migration_manifest(drv)
  assert_true(manifest_opt is Some(_))
  drv.close()
}

///|
async test "bad-truth sensitivity qualification (14 injected v1+v2 faults with seed+step) across both fuzz oracles, AXIOM_MIGRATION_FUZZ_SEEDS parsing, and src/runtime backward-compatibility smoke on SQLite and real PostgreSQL" {
  // 1. Verify AXIOM_MIGRATION_FUZZ_SEEDS parser behavior & env integration
  assert_eq(mig_fuzz_parse_seed_count(None, 40), 40)
  assert_eq(mig_fuzz_parse_seed_count(Some(""), 40), 40)
  assert_eq(mig_fuzz_parse_seed_count(Some("   "), 40), 40)
  assert_eq(mig_fuzz_parse_seed_count(Some("0"), 40), 40)
  assert_eq(mig_fuzz_parse_seed_count(Some("-5"), 40), 40)
  assert_eq(mig_fuzz_parse_seed_count(Some("abc"), 40), 40)
  assert_eq(mig_fuzz_parse_seed_count(Some("40"), 40), 40)
  assert_eq(mig_fuzz_parse_seed_count(Some("100"), 40), 100)
  assert_eq(mig_fuzz_parse_seed_count(Some(" 120 "), 40), 120)
  let live_seeds = mig_fuzz_seed_count()
  assert_true(live_seeds >= 1)
  match @driver.get_env("AXIOM_MIGRATION_FUZZ_SEEDS") {
    Some(raw) => assert_eq(live_seeds, mig_fuzz_parse_seed_count(Some(raw), 40))
    None => assert_eq(live_seeds, 40)
  }

  // 2. Run 8 bad-truth qualifications + positive control + runtime compat smoke on SQLite
  let sqlite_path = "/tmp/axiom_q07_q1_" + @driver.test_pg_wt_hash() + ".db"
  q1_run_qualification_on_backend("sqlite", Some(sqlite_path), None)
  mig_fuzz_reset_sqlite_file(sqlite_path)

  // 3. Run 8 bad-truth qualifications + positive control + runtime compat smoke on real PostgreSQL
  @driver.with_isolated_pg_db("q07_q1", async fn(pg_driver) {
    let url = pg_driver.url()
    q1_run_qualification_on_backend("postgres", None, Some(url))
  })
}
