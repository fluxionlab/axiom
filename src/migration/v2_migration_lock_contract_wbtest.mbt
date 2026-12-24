///|
/// Axiom v2 Session-Pinned Concurrency Lock Contracts across SQLite and PostgreSQL.
/// Covers:
/// - PostgreSQL advisory lock: Real PostgreSQL 18.4 dual-connection `pg_try_advisory_lock` contention,
///   in-flight `MigrationEngine::migrate` concurrency rejection (`MigrationLockBusy`),
///   `dry_run` non-blocking bypass, abnormal-exit lock release, physical disconnect
///   (OOM/crash simulation without `release()`) immediate auto-release + takeover migration,
///   and unrelated-key negative control;
/// - SQLite dual-layer mutex: SQLite dual-layer mutex (`SqliteDriver` in-process advisory lock + `_MigrationLock_`
///   persistent TTL lease), cross-process active lease contention with zero Layer 1 leak,
///   in-flight phase heartbeat renewal, TTL expiration boundary takeover (`expires_at <= now_ms`),
///   fenced `owner_id` heartbeat/release (stale holder cannot clobber or delete new owner's lease),
///   abnormal-exit cleanup, `_MigrationLock_` exclusion from `has_existing_database_state`,
///   and invalid lock option rejection;
/// - Cross-dialect determinism: Cross-dialect SQLite vs PostgreSQL `run.updated_at` determinism (lock heartbeats
///   never consume `_MigrationRunState_` `next_ts()`).

///|
priv struct LockProbeHook {
  sql_substring : String
  mut fired : Bool
  callback : async () -> Unit raise Error
}

///|
/// Lightweight test-only `DatabaseDriver` wrapper that invokes async hooks when matching
/// SQL statements execute during an in-flight `MigrationEngine::migrate`, enabling
/// deterministic concurrency assertions without race flakiness.
priv struct LockProbeDriver {
  inner : &@driver.DatabaseDriver
  hooks : Array[LockProbeHook]
}

///|
impl @driver.DatabaseDriver for LockProbeDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for LockProbeDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for LockProbeDriver with fn query(self, sql, params) {
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for LockProbeDriver with fn execute(
  self,
  sql,
  params,
) {
  let res = self.inner.execute(sql, params)
  for h in self.hooks {
    if !h.fired && sql.contains(h.sql_substring) {
      h.fired = true
      (h.callback)() catch {
        err =>
          raise @driver.DriverError::QueryFailed(
            sqlstate=None,
            message="LockProbeDriver hook failed: " + @debug.to_string(err),
          )
      }
    }
  }
  res
}

///|
impl @driver.DatabaseDriver for LockProbeDriver with fn begin_transaction(
  self,
  isolation,
) {
  self.inner.begin_transaction(isolation)
}

///|
impl @driver.DatabaseDriver for LockProbeDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for LockProbeDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for LockProbeDriver with fn try_acquire_advisory_lock(
  self,
  key,
) {
  self.inner.try_acquire_advisory_lock(key)
}

///|
impl @driver.DatabaseDriver for LockProbeDriver with fn close(self) {
  self.inner.close()
}

///|
fn build_lock_contract_v1_schema() -> @core.Schema raise @core.SchemaError {
  let item = @core.Entity::new("LockItem", properties=[
    @core.Property::string("name", nullable=false),
    @core.Property::int("amount", nullable=false),
  ])
  @core.Schema::new(entities=[item])
}

///|
fn build_lock_contract_v2_schema() -> @core.Schema raise @core.SchemaError {
  let item = @core.Entity::new("LockItem", properties=[
    @core.Property::string("name", nullable=false),
    @core.Property::int("amount", nullable=false),
    @core.Property::string(
      "note",
      nullable=false,
      default_value=Some(@core.DefaultValueSpec::literal(Json::string("v2"))),
    ),
  ])
  let item_count = @core.RealDictionary::new(
    "lock_item_count",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="LockItem", attribute_query=["amount"]),
      ),
    ),
  )
  @core.Schema::new(entities=[item], dictionaries=[item_count])
}

///|
fn build_lock_contract_v3_schema() -> @core.Schema raise @core.SchemaError {
  let item = @core.Entity::new("LockItem", properties=[
    @core.Property::string("name", nullable=false),
    @core.Property::int("amount", nullable=false),
    @core.Property::string(
      "note",
      nullable=false,
      default_value=Some(@core.DefaultValueSpec::literal(Json::string("v2"))),
    ),
    @core.Property::string(
      "tag",
      nullable=false,
      default_value=Some(@core.DefaultValueSpec::literal(Json::string("v3"))),
    ),
  ])
  let item_count = @core.RealDictionary::new(
    "lock_item_count",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="LockItem", attribute_query=["amount"]),
      ),
    ),
  )
  @core.Schema::new(entities=[item], dictionaries=[item_count])
}

///|
fn build_lock_contract_controller(
  schema : @core.Schema,
  driver : &@driver.DatabaseDriver,
  clock : @runtime.ManualClock,
) -> @runtime.Controller {
  let ctrl = @runtime.Controller::new(schema, driver, clock~)
  @computations.register_builtin_computations_on_controller(ctrl)
  ctrl
}

///|
async fn lock_test_reset_sqlite_file_db(db_path : String) -> Unit {
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open(db_path)
  let _ = drv.execute("PRAGMA foreign_keys = OFF", [])
  let rows = drv.query(
    "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'",
    [],
  )
  for r in rows {
    match r.get_at(0) {
      Some(@driver.SqlValue::Text(tname)) => {
        let _ = drv.execute(
          "DROP TABLE IF EXISTS " +
          @driver.Dialect::Sqlite.quote_identifier(tname),
          [],
        )
      }
      _ => ()
    }
  }
  let _ = drv.execute("PRAGMA foreign_keys = ON", [])
  drv.close()
}

///|
async test "PostgreSQL 18.4 session-pinned Advisory Lock concurrency, dry_run bypass, abnormal-exit release, disconnect auto-release & unrelated-key negative control" {
  let _ : Unit = @driver.with_isolated_pg_db(
    "c01_05_pg_lock",
    max_connections=4,
    async fn(pg_a) {
      let clock = @runtime.ManualClock::new(initial_ms=10000L)
      let engine = MigrationEngine::new()
      let s1 = build_lock_contract_v1_schema()
      let s2 = build_lock_contract_v2_schema()
      let s3 = build_lock_contract_v3_schema()
      let v1_hash = engine.build_manifest(s1).model_hash
      let v2_hash = engine.build_manifest(s2).model_hash
      let v3_hash = engine.build_manifest(s3).model_hash

      let drv_a : &@driver.DatabaseDriver = pg_a
      let ctrl_a_v1 = build_lock_contract_controller(s1, drv_a, clock)
      let _ = engine.setup(ctrl_a_v1, options=SetupMigrationOptions::install())
      let _ = ctrl_a_v1
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "LockItem",
          Map([
            ("name", @driver.SqlValue::Text("alpha")),
            ("amount", @driver.SqlValue::Int(10L)),
          ]),
        )
      let _ = ctrl_a_v1
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "LockItem",
          Map([
            ("name", @driver.SqlValue::Text("beta")),
            ("amount", @driver.SqlValue::Int(20L)),
          ]),
        )

      let pg_b = @driver.PostgresDriver::open(pg_a.url(), max_connections=4)
      let drv_b : &@driver.DatabaseDriver = pg_b
      let ctrl_b_v2 = build_lock_contract_controller(s2, drv_b, clock)
      let diff_12 = engine.generate_migration_diff(ctrl_b_v2)
      let approved_12 = approve_migration_diff(
        diff_12,
        v2_c01_default_decisions(diff_12),
      )

      // 1. Peer session holds advisory lock -> dry_run succeeds, real migrate fails with MigrationLockBusy
      let manual_lock = match
        drv_a.try_acquire_advisory_lock(migration_advisory_lock_key) {
        Some(h) => h
        None => fail("expected pg_a to acquire migration advisory lock")
      }
      assert_eq(pg_a.active_advisory_lock_count(), 1)

      let dry_plan = engine.migrate(
        ctrl_b_v2,
        options=MigrationOptions::new(
          approved_diff=Some(approved_12),
          dry_run=true,
        ),
      )
      assert_true(dry_plan.dry_run)
      assert_eq(pg_b.active_advisory_lock_count(), 0)

      let mut saw_lock_busy_1 = false
      try {
        let _ = engine.migrate(
          ctrl_b_v2,
          options=MigrationOptions::new(approved_diff=Some(approved_12)),
        )
      } catch {
        MigrationError::MigrationLockBusy(lock_key~, holder_id~, ..) => {
          assert_eq(lock_key, migration_advisory_lock_key)
          assert_eq(holder_id, None)
          saw_lock_busy_1 = true
        }
        err => fail("expected MigrationLockBusy, got " + err.message())
      }
      assert_true(saw_lock_busy_1)
      assert_eq(pg_b.active_advisory_lock_count(), 0)
      assert_eq(load_migration_manifest(drv_b).unwrap().model_hash, v1_hash)
      assert_eq(load_latest_migration_run(drv_b), None)

      manual_lock.release()
      assert_eq(pg_a.active_advisory_lock_count(), 0)

      // 2. True in-flight MigrationEngine::migrate concurrency contention + abnormal-exit lock release
      let mut observed_inflight_busy = false
      let mut observed_inflight_dry_run = false
      let probe_a : &@driver.DatabaseDriver = LockProbeDriver::{
        inner: drv_a,
        hooks: [
          LockProbeHook::{
            sql_substring: "CREATE TABLE IF NOT EXISTS \"_MigrationRunState_\"",
            fired: false,
            callback: async fn() {
              assert_eq(pg_a.active_advisory_lock_count(), 1)
              // Concurrent dry_run succeeds while pg_a is mid-migration
              let dplan = engine.migrate(
                ctrl_b_v2,
                options=MigrationOptions::new(
                  approved_diff=Some(approved_12),
                  dry_run=true,
                ),
              )
              if dplan.dry_run {
                observed_inflight_dry_run = true
              }
              // Concurrent non-dry-run migrate on pg_b MUST hit MigrationLockBusy
              try {
                let _ = engine.migrate(
                  ctrl_b_v2,
                  options=MigrationOptions::new(approved_diff=Some(approved_12)),
                )
              } catch {
                MigrationError::MigrationLockBusy(lock_key~, ..) => {
                  assert_eq(lock_key, migration_advisory_lock_key)
                  observed_inflight_busy = true
                }
                err =>
                  fail(
                    "expected in-flight MigrationLockBusy on pg_b, got " +
                    err.message(),
                  )
              }
            },
          },
        ],
      }
      let ctrl_a_v2 = build_lock_contract_controller(s2, probe_a, clock)
      let mut saw_injected_fault = false
      try {
        let _ = engine.migrate(
          ctrl_a_v2,
          options=MigrationOptions::new(
            approved_diff=Some(approved_12),
            fault_injector=Some(
              MigrationFaultInjector::at_point(
                MigrationFaultPoint::BeforeSchemaApplied,
              ),
            ),
          ),
        )
      } catch {
        MigrationError::FaultInjected(..) => saw_injected_fault = true
        err => fail("expected FaultInjected on pg_a, got " + err.message())
      }
      assert_true(saw_injected_fault)
      assert_true(observed_inflight_busy)
      assert_true(observed_inflight_dry_run)
      // Abnormal exit MUST release the PG advisory lock immediately (zero leak)
      assert_eq(pg_a.active_advisory_lock_count(), 0)
      assert_eq(pg_b.active_advisory_lock_count(), 0)

      // 3. Physical disconnect (OOM / crash without release()) auto-releases PG session lock
      let pg_crash = @driver.PostgresDriver::open(pg_a.url(), max_connections=2)
      let drv_crash : &@driver.DatabaseDriver = pg_crash
      let crash_lock = match
        drv_crash.try_acquire_advisory_lock(migration_advisory_lock_key) {
        Some(h) => h
        None => fail("expected pg_crash to acquire migration advisory lock")
      }
      assert_true(crash_lock.is_held())
      assert_eq(pg_crash.active_advisory_lock_count(), 1)

      let mut saw_crash_busy = false
      try {
        let _ = engine.migrate(
          ctrl_b_v2,
          options=MigrationOptions::new(approved_diff=Some(approved_12)),
        )
      } catch {
        MigrationError::MigrationLockBusy(lock_key~, ..) => {
          assert_eq(lock_key, migration_advisory_lock_key)
          saw_crash_busy = true
        }
        err =>
          fail(
            "expected MigrationLockBusy against pg_crash, got " + err.message(),
          )
      }
      assert_true(saw_crash_busy)

      // Simulate process OOM/disconnect: close connection WITHOUT calling crash_lock.release()
      drv_crash.close()
      assert_false(crash_lock.is_held())
      assert_eq(pg_crash.active_advisory_lock_count(), 0)

      // Peer immediately acquires the auto-released lock and converges v1 -> v2
      let plan_12 = engine.migrate(
        ctrl_b_v2,
        options=MigrationOptions::new(approved_diff=Some(approved_12)),
      )
      assert_false(plan_12.dry_run)
      assert_eq(pg_b.active_advisory_lock_count(), 0)
      assert_eq(load_migration_manifest(drv_b).unwrap().model_hash, v2_hash)
      assert_eq(
        load_latest_migration_run(drv_b).unwrap().status,
        MigrationRunStatus::Succeeded,
      )
      assert_eq(
        ctrl_b_v2.get_global_value("lock_item_count"),
        Some(@driver.SqlValue::Int(2L)),
      )

      // 4. Negative control: holding an unrelated advisory lock key does NOT block migrate
      let ctrl_b_v3 = build_lock_contract_controller(s3, drv_b, clock)
      let diff_23 = engine.generate_migration_diff(ctrl_b_v3)
      let approved_23 = approve_migration_diff(
        diff_23,
        v2_c01_default_decisions(diff_23),
      )
      let unrelated_lock = match
        drv_a.try_acquire_advisory_lock(migration_advisory_lock_key + 1L) {
        Some(h) => h
        None => fail("expected pg_a to acquire unrelated advisory lock")
      }
      let plan_23 = engine.migrate(
        ctrl_b_v3,
        options=MigrationOptions::new(approved_diff=Some(approved_23)),
      )
      assert_false(plan_23.dry_run)
      assert_eq(load_migration_manifest(drv_b).unwrap().model_hash, v3_hash)
      assert_eq(pg_b.active_advisory_lock_count(), 0)

      unrelated_lock.release()
      assert_eq(pg_a.active_advisory_lock_count(), 0)
      drv_b.close()
    },
  )
}

///|
async test "SQLite dual-layer mutex & _MigrationLock_ TTL lease: contention, heartbeat, expiry takeover, fenced owner_id release, abnormal exit & cross-dialect run.updated_at parity" {
  let db_path = "/tmp/axiom_c01_06_lock_" + @driver.test_pg_wt_hash() + ".db"
  lock_test_reset_sqlite_file_db(db_path)

  // It stands still all along, as the one of `Controller::new` does: the lease is by
  // the time of the machine.
  let clock = @runtime.ManualClock::new(initial_ms=10000L)
  let engine = MigrationEngine::new()
  let s1 = build_lock_contract_v1_schema()
  let s2 = build_lock_contract_v2_schema()
  let s3 = build_lock_contract_v3_schema()
  let v1_hash = engine.build_manifest(s1).model_hash
  let v2_hash = engine.build_manifest(s2).model_hash
  let v3_hash = engine.build_manifest(s3).model_hash

  let sqlite_a = @driver.SqliteDriver::open(db_path)
  let drv_a : &@driver.DatabaseDriver = sqlite_a

  // 1. Empty DB containing `_MigrationLock_` MUST be excluded from `has_existing_database_state`
  let _ = drv_a.execute(
    compile_migration_lock_table_ddl(@driver.Dialect::Sqlite),
    [],
  )
  let empty_cat = introspect_database_catalog(drv_a)
  assert_true(empty_cat.tables.contains(migration_lock_table_name))
  assert_false(has_existing_database_state(empty_cat))

  let ctrl_a_v1 = build_lock_contract_controller(s1, drv_a, clock)
  let install_out = engine.setup(
    ctrl_a_v1,
    options=SetupMigrationOptions::attach(),
  )
  assert_true(install_out.installed)
  assert_eq(install_out.model_hash, v1_hash)
  let _ = ctrl_a_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "LockItem",
      Map([
        ("name", @driver.SqlValue::Text("alpha")),
        ("amount", @driver.SqlValue::Int(10L)),
      ]),
    )
  let _ = ctrl_a_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "LockItem",
      Map([
        ("name", @driver.SqlValue::Text("beta")),
        ("amount", @driver.SqlValue::Int(20L)),
      ]),
    )

  let ctrl_a_v2_plain = build_lock_contract_controller(s2, drv_a, clock)
  let diff_12 = engine.generate_migration_diff(ctrl_a_v2_plain)
  let approved_12 = approve_migration_diff(
    diff_12,
    v2_c01_default_decisions(diff_12),
  )

  // 2. Invalid lock options are rejected fail-closed
  let mut saw_bad_ttl = false
  try {
    let _ = engine.migrate(
      ctrl_a_v2_plain,
      options=MigrationOptions::new(
        approved_diff=Some(approved_12),
        lock_lease_ttl_ms=0L,
      ),
    )
  } catch {
    MigrationError::InvalidSetupOptions(..) => saw_bad_ttl = true
    err => fail("expected InvalidSetupOptions for ttl=0, got " + err.message())
  }
  assert_true(saw_bad_ttl)

  let mut saw_bad_owner = false
  try {
    let _ = engine.migrate(
      ctrl_a_v2_plain,
      options=MigrationOptions::new(
        approved_diff=Some(approved_12),
        lock_owner_id=Some(""),
      ),
    )
  } catch {
    MigrationError::InvalidSetupOptions(..) => saw_bad_owner = true
    err =>
      fail(
        "expected InvalidSetupOptions for empty owner_id, got " + err.message(),
      )
  }
  assert_true(saw_bad_owner)

  // 3. Cross-process active lease contention (Layer 2 blocks without Layer 1 held) & zero Layer 1 leak
  let there_since = @driver.current_time_ms()
  let _ = drv_a.execute(
    "INSERT INTO \"_MigrationLock_\" (\"lock_key\", \"owner_id\", \"acquired_at\", \"heartbeat_at\", \"expires_at\") VALUES (?, ?, ?, ?, ?)",
    [
      @driver.SqlValue::Int(migration_advisory_lock_key),
      @driver.SqlValue::Text("remote-pod-alpha"),
      @driver.SqlValue::Int(there_since),
      @driver.SqlValue::Int(there_since),
      @driver.SqlValue::Int(there_since + 3600000L),
    ],
  )
  // dry_run does NOT block on active lease
  let dry_plan = engine.migrate(
    ctrl_a_v2_plain,
    options=MigrationOptions::new(approved_diff=Some(approved_12), dry_run=true),
  )
  assert_true(dry_plan.dry_run)
  assert_eq(sqlite_a.active_advisory_lock_count(), 0)

  // Non-dry-run hits Layer 2 contention -> releases Layer 1 and raises MigrationLockBusy(holder_id=Some("remote-pod-alpha"))
  let mut saw_lease_busy = false
  try {
    let _ = engine.migrate(
      ctrl_a_v2_plain,
      options=MigrationOptions::new(
        approved_diff=Some(approved_12),
        lock_owner_id=Some("pod-beta"),
      ),
    )
  } catch {
    MigrationError::MigrationLockBusy(lock_key~, holder_id~, ..) => {
      assert_eq(lock_key, migration_advisory_lock_key)
      assert_eq(holder_id, Some("remote-pod-alpha"))
      saw_lease_busy = true
    }
    err =>
      fail("expected MigrationLockBusy on SQLite lease, got " + err.message())
  }
  assert_true(saw_lease_busy)
  assert_eq(sqlite_a.active_advisory_lock_count(), 0)
  assert_eq(
    load_migration_lock_lease(drv_a).unwrap().owner_id,
    "remote-pod-alpha",
  )

  // 4. TTL expiration takeover + in-flight Layer 1 contention + heartbeat renewal
  let expired_at = @driver.current_time_ms()
  let _ = drv_a.execute("UPDATE \"_MigrationLock_\" SET \"expires_at\" = ?", [
    @driver.SqlValue::Int(expired_at),
  ])
  let mut taken_at = 0L
  let sqlite_b = @driver.SqliteDriver::open(db_path)
  let drv_b : &@driver.DatabaseDriver = sqlite_b
  let ctrl_b_v2 = build_lock_contract_controller(s2, drv_b, clock)

  let mut observed_initial_lease = false
  let mut observed_layer1_busy = false
  let mut observed_inflight_dry_run = false
  let mut observed_heartbeat_renewed = false

  let probe_a : &@driver.DatabaseDriver = LockProbeDriver::{
    inner: drv_a,
    hooks: [
      LockProbeHook::{
        sql_substring: "CREATE TABLE IF NOT EXISTS \"_MigrationRunState_\"",
        fired: false,
        callback: async fn() {
          // Verify lease was taken over by pod-beta with TTL=60000
          let lease1 = load_migration_lock_lease(drv_b).unwrap()
          assert_eq(lease1.owner_id, "pod-beta")
          taken_at = lease1.acquired_at
          assert_true(
            taken_at >= expired_at && taken_at <= @driver.current_time_ms(),
          )
          assert_eq(lease1.expires_at, lease1.heartbeat_at + 60000L)
          observed_initial_lease = true

          // dry_run on sqlite_b succeeds concurrently
          let dplan = engine.migrate(
            ctrl_b_v2,
            options=MigrationOptions::new(
              approved_diff=Some(approved_12),
              dry_run=true,
            ),
          )
          if dplan.dry_run {
            observed_inflight_dry_run = true
          }

          // Non-dry-run on sqlite_b hits Layer 1 contention and populates holder_id="pod-beta"
          try {
            let _ = engine.migrate(
              ctrl_b_v2,
              options=MigrationOptions::new(
                approved_diff=Some(approved_12),
                lock_owner_id=Some("pod-gamma"),
              ),
            )
          } catch {
            MigrationError::MigrationLockBusy(lock_key~, holder_id~, ..) => {
              assert_eq(lock_key, migration_advisory_lock_key)
              assert_eq(holder_id, Some("pod-beta"))
              observed_layer1_busy = true
            }
            err =>
              fail(
                "expected Layer 1 MigrationLockBusy on sqlite_b, got " +
                err.message(),
              )
          }
          assert_eq(sqlite_b.active_advisory_lock_count(), 0)

          // So that the post-DDL heartbeat visibly extends heartbeat_at and expires_at
          @async.sleep(5)
        },
      },
      LockProbeHook::{
        sql_substring: "UPDATE \"_MigrationLock_\"",
        fired: false,
        callback: async fn() {
          let lease2 = load_migration_lock_lease(drv_b).unwrap()
          assert_eq(lease2.owner_id, "pod-beta")
          assert_eq(lease2.acquired_at, taken_at)
          assert_true(lease2.heartbeat_at > taken_at)
          assert_eq(lease2.expires_at, lease2.heartbeat_at + 60000L)
          observed_heartbeat_renewed = true
        },
      },
    ],
  }
  let ctrl_a_v2 = build_lock_contract_controller(s2, probe_a, clock)
  let plan_12 = engine.migrate(
    ctrl_a_v2,
    options=MigrationOptions::new(
      approved_diff=Some(approved_12),
      lock_lease_ttl_ms=60000L,
      lock_owner_id=Some("pod-beta"),
    ),
  )
  assert_false(plan_12.dry_run)
  assert_true(observed_initial_lease)
  assert_true(observed_layer1_busy)
  assert_true(observed_inflight_dry_run)
  assert_true(observed_heartbeat_renewed)
  assert_eq(load_migration_lock_lease(drv_a), None)
  assert_eq(sqlite_a.active_advisory_lock_count(), 0)
  assert_eq(sqlite_b.active_advisory_lock_count(), 0)
  assert_eq(load_migration_manifest(drv_a).unwrap().model_hash, v2_hash)
  assert_eq(
    ctrl_a_v2.get_global_value("lock_item_count"),
    Some(@driver.SqlValue::Int(2L)),
  )

  // 5. Fenced `owner_id` heartbeat & release (stale holder CANNOT extend or delete new owner's lease)
  let guard_old = acquire_migration_lock(
    drv_a,
    now_ms=50000L,
    lease_ttl_ms=1000L,
    owner_id=Some("pod-old"),
  )
  assert_eq(sqlite_a.active_advisory_lock_count(), 1)
  // Simulate pod-old process stall/partition releasing OS/in-process lock without deleting `_MigrationLock_`
  guard_old.advisory_handle.release()
  assert_eq(sqlite_a.active_advisory_lock_count(), 0)

  // Before expiry (50500 < 51000): pod-new is blocked and leaks 0 Layer 1 handles
  let mut saw_pre_expiry_busy = false
  try {
    let _ = acquire_migration_lock(
      drv_b,
      now_ms=50500L,
      lease_ttl_ms=5000L,
      owner_id=Some("pod-new"),
    )
  } catch {
    MigrationError::MigrationLockBusy(lock_key~, holder_id~, ..) => {
      assert_eq(lock_key, migration_advisory_lock_key)
      assert_eq(holder_id, Some("pod-old"))
      saw_pre_expiry_busy = true
    }
    err => fail("expected pre-expiry MigrationLockBusy, got " + err.message())
  }
  assert_true(saw_pre_expiry_busy)
  assert_eq(sqlite_b.active_advisory_lock_count(), 0)

  // At expiry (51000 >= 51000): pod-new atomically takes over `_MigrationLock_`
  let guard_new = acquire_migration_lock(
    drv_b,
    now_ms=51000L,
    lease_ttl_ms=5000L,
    owner_id=Some("pod-new"),
  )
  assert_eq(sqlite_b.active_advisory_lock_count(), 1)
  let new_lease = load_migration_lock_lease(drv_b).unwrap()
  assert_eq(new_lease.owner_id, "pod-new")
  assert_eq(new_lease.expires_at, 56000L)

  // Stale pod-old wakes up: fenced heartbeat MUST fail with MigrationLockBusy and NOT touch pod-new's lease
  let mut saw_stale_hb_busy = false
  guard_old.heartbeat(drv_a, now_ms=51500L) catch {
    MigrationError::MigrationLockBusy(lock_key~, holder_id~, ..) => {
      assert_eq(lock_key, migration_advisory_lock_key)
      assert_eq(holder_id, Some("pod-new"))
      saw_stale_hb_busy = true
    }
    err =>
      fail("expected stale heartbeat MigrationLockBusy, got " + err.message())
  }
  assert_true(saw_stale_hb_busy)
  assert_eq(load_migration_lock_lease(drv_b).unwrap(), new_lease)

  // Stale pod-old calls release(): fenced DELETE WHERE owner_id='pod-old' MUST NOT delete pod-new's lease!
  guard_old.release(drv_a)
  assert_eq(load_migration_lock_lease(drv_b).unwrap(), new_lease)
  assert_eq(sqlite_b.active_advisory_lock_count(), 1)

  // Legitimate pod-new releases cleanly
  guard_new.release(drv_b)
  assert_eq(load_migration_lock_lease(drv_b), None)
  assert_eq(sqlite_b.active_advisory_lock_count(), 0)

  // 6. Abnormal exit during `engine.migrate` cleanly releases both `_MigrationLock_` and Layer 1
  let ctrl_a_v3 = build_lock_contract_controller(s3, drv_a, clock)
  let diff_23 = engine.generate_migration_diff(ctrl_a_v3)
  let approved_23 = approve_migration_diff(
    diff_23,
    v2_c01_default_decisions(diff_23),
  )
  let mut saw_fault_23 = false
  try {
    let _ = engine.migrate(
      ctrl_a_v3,
      options=MigrationOptions::new(
        approved_diff=Some(approved_23),
        fault_injector=Some(
          MigrationFaultInjector::at_point(
            MigrationFaultPoint::BeforeSchemaApplied,
          ),
        ),
        lock_owner_id=Some("pod-fault"),
      ),
    )
  } catch {
    MigrationError::FaultInjected(..) => saw_fault_23 = true
    err => fail("expected FaultInjected on v2->v3, got " + err.message())
  }
  assert_true(saw_fault_23)
  assert_eq(load_migration_lock_lease(drv_a), None)
  assert_eq(sqlite_a.active_advisory_lock_count(), 0)

  // 6b. End-to-end mid-migration lease steal: if another owner takes over `_MigrationLock_`
  // while `pod-stalled` is paused, post-DDL heartbeat raises `MigrationLockBusy`, does NOT
  // overwrite `_MigrationRunState_` to `Failed`, and fenced exit does NOT delete stealer's lease!
  let steal_probe_a : &@driver.DatabaseDriver = LockProbeDriver::{
    inner: drv_a,
    hooks: [
      LockProbeHook::{
        sql_substring: "UPDATE \"_MigrationLock_\"",
        fired: false,
        callback: async fn() {
          let _ = drv_b.execute(
            "UPDATE \"_MigrationLock_\" SET \"owner_id\" = ?, \"heartbeat_at\" = ?, \"expires_at\" = ? WHERE \"lock_key\" = ?",
            [
              @driver.SqlValue::Text("stealer-pod"),
              @driver.SqlValue::Int(@driver.current_time_ms()),
              @driver.SqlValue::Int(@driver.current_time_ms() + 3600000L),
              @driver.SqlValue::Int(migration_advisory_lock_key),
            ],
          )
        },
      },
    ],
  }
  let ctrl_steal_a = build_lock_contract_controller(s3, steal_probe_a, clock)
  let mut saw_mid_steal_busy = false
  try {
    let _ = engine.migrate(
      ctrl_steal_a,
      options=MigrationOptions::new(
        approved_diff=Some(approved_23),
        lock_owner_id=Some("pod-stalled"),
      ),
    )
  } catch {
    MigrationError::MigrationLockBusy(lock_key~, holder_id~, ..) => {
      assert_eq(lock_key, migration_advisory_lock_key)
      assert_eq(holder_id, Some("stealer-pod"))
      saw_mid_steal_busy = true
    }
    err =>
      fail(
        "expected mid-migration MigrationLockBusy after lease steal, got " +
        err.message(),
      )
  }
  assert_true(saw_mid_steal_busy)
  // Stalled holder released its own Layer 1 handle, did NOT delete stealer's row,
  // and did NOT clobber `_MigrationRunState_` to `Failed`!
  assert_eq(sqlite_a.active_advisory_lock_count(), 0)
  assert_eq(load_migration_lock_lease(drv_b).unwrap().owner_id, "stealer-pod")
  assert_eq(
    load_latest_migration_run(drv_b).unwrap().status,
    MigrationRunStatus::Running,
  )
  // The stealer's lease expires, so peer cleanly takes over and finishes v2->v3
  let _ = drv_b.execute("UPDATE \"_MigrationLock_\" SET \"expires_at\" = ?", [
    @driver.SqlValue::Int(@driver.current_time_ms()),
  ])
  let ctrl_b_v3 = build_lock_contract_controller(s3, drv_b, clock)
  let plan_23 = engine.migrate(
    ctrl_b_v3,
    options=MigrationOptions::new(approved_diff=Some(approved_23)),
  )
  assert_false(plan_23.dry_run)
  assert_eq(load_migration_manifest(drv_b).unwrap().model_hash, v3_hash)
  assert_eq(load_migration_lock_lease(drv_b), None)
  assert_eq(sqlite_b.active_advisory_lock_count(), 0)

  drv_b.close()
  drv_a.close()
  lock_test_reset_sqlite_file_db(db_path)

  // 7. Cross-dialect SQLite vs PostgreSQL `run.updated_at` determinism
  let sq_mem = @driver.SqliteDriver::open_memory()
  let sq_drv : &@driver.DatabaseDriver = sq_mem
  let sq_clock = @runtime.ManualClock::new(initial_ms=20000L)
  let sq_c1 = build_lock_contract_controller(s1, sq_drv, sq_clock)
  let _ = engine.setup(sq_c1, options=SetupMigrationOptions::install())
  let _ = sq_c1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "LockItem",
      Map([
        ("name", @driver.SqlValue::Text("parity")),
        ("amount", @driver.SqlValue::Int(42L)),
      ]),
    )
  let sq_c2 = build_lock_contract_controller(s2, sq_drv, sq_clock)
  let sq_diff = engine.generate_migration_diff(sq_c2)
  let sq_appr = approve_migration_diff(
    sq_diff,
    v2_c01_default_decisions(sq_diff),
  )
  let _ = engine.migrate(
    sq_c2,
    options=MigrationOptions::new(approved_diff=Some(sq_appr)),
  )
  let sq_run = load_latest_migration_run(sq_drv).unwrap()
  assert_eq(sq_mem.active_advisory_lock_count(), 0)
  assert_eq(load_migration_lock_lease(sq_drv), None)
  sq_drv.close()

  let _ : Unit = @driver.with_isolated_pg_db("c01_06_r03_parity", async fn(pg) {
    let pg_drv : &@driver.DatabaseDriver = pg
    let pg_clock = @runtime.ManualClock::new(initial_ms=20000L)
    let pg_c1 = build_lock_contract_controller(s1, pg_drv, pg_clock)
    let _ = engine.setup(pg_c1, options=SetupMigrationOptions::install())
    let _ = pg_c1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "LockItem",
        Map([
          ("name", @driver.SqlValue::Text("parity")),
          ("amount", @driver.SqlValue::Int(42L)),
        ]),
      )
    let pg_c2 = build_lock_contract_controller(s2, pg_drv, pg_clock)
    let pg_diff = engine.generate_migration_diff(pg_c2)
    let pg_appr = approve_migration_diff(
      pg_diff,
      v2_c01_default_decisions(pg_diff),
    )
    let _ = engine.migrate(
      pg_c2,
      options=MigrationOptions::new(approved_diff=Some(pg_appr)),
    )
    let pg_run = load_latest_migration_run(pg_drv).unwrap()
    assert_eq(pg.active_advisory_lock_count(), 0)
    // Exact byte-for-byte parity of run metadata & updated_at timestamp across SQLite & PG
    assert_eq(sq_run.updated_at, pg_run.updated_at)
    assert_eq(sq_run.phase, pg_run.phase)
    assert_eq(sq_run.status, pg_run.status)
    assert_eq(sq_run.target_model_hash, pg_run.target_model_hash)
    assert_eq(sq_run.approved_diff_hash, pg_run.approved_diff_hash)
  })
}
