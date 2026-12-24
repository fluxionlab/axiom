// A migration, the version before that starts, somebody who discards the migration,
// and another migration, two at a time: the second does what it does before each
// transaction of the first, and after each. Of the two, none may say that it has
// succeeded when the values are not those of the version the database then has.
//
// Every pair on SQLite and on PostgreSQL. The second is another process: it has no
// part in what the first keeps in memory.

///|
/// `Aa` with `c` computed from `n`, in the version `computed`, and `added`, if there
/// is one, likewise. By name, as the manifest is told apart by it.
fn roc_controller(
  driver : &@driver.DatabaseDriver,
  model : String,
) -> @runtime.Controller raise Error {
  let properties = [
    @core.Property::int("n"),
    @core.Property::string("c", nullable=true),
  ]
  let binding = (property : String, version : String) => {
    @core.ComputationBinding::new(
      id=Some("of_\{property}"),
      version=Some(version),
      target=Property(record="Aa", property~),
      spec=Custom(
        @core.CustomComputationSpec::new(name="of_n", data_deps=[
          @core.DataDepSpec::new(
            "a",
            RecordDep(
              record_name="Aa",
              attribute_query=["id", "n"],
              match_exp=None,
            ),
          ),
        ]),
      ),
    )
  }
  let computation_bindings = [binding("c", roc_version(model))]
  for name in roc_added(model) {
    properties.push(@core.Property::string(name, nullable=true))
    computation_bindings.push(binding(name, "1"))
  }
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "roc",
      entities=[@core.Entity::new("Aa", properties~)],
      computation_bindings~,
    ),
  ])
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_custom_handlers(
    "of_n",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(async fn(
        ctx,
        host,
        _,
      ) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
        let row = ctx.find_one(
          "Aa",
          @storage.MatchExp::Eq("id", Text(host.unwrap_or(""))),
        )
        Value(
          Text(
            "version \{roc_version(model)} of \{btr_text(row.bind(r => r.get("n")))}",
          ),
        )
      }),
    ),
  )
  @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(callbacks),
    ),
  )
}

///|
fn roc_version(model : String) -> String {
  if model == "changes" {
    "2"
  } else {
    "1"
  }
}

///|
/// The computed columns that `before` does not have.
fn roc_added(model : String) -> Array[String] {
  match model {
    "before" => []
    "other" => ["added", "more"]
    _ => ["added"]
  }
}

///|
/// The rows of `Aa` that are not as `model` has them.
async fn roc_wrong(
  driver : &@driver.DatabaseDriver,
  model : String,
) -> Array[String] raise Error {
  let columns = ["c", ..roc_added(model)]
  let names = columns.map(name => "\"\{name}\"").join(", ")
  let out : Array[String] = []
  for row in driver.query("SELECT \"id\", \"n\", \{names} FROM \"Aa\"", []) {
    let n = btr_text(row.get("n"))
    for name in columns {
      let has = btr_text(row.get(name))
      if has != "version \{roc_version(model)} of \{n}" {
        out.push("\{btr_text(row.get("id"))} with \{n}: \{name} is \{has}")
      }
    }
  }
  out
}

///|
async fn roc_write(
  driver : &@driver.DatabaseDriver,
  id : String,
) -> Unit raise Error {
  let writer = roc_controller(driver, "before").test_writer(
    @test_support.TestCap::mint(),
  )
  let _ = writer.update_fact("Aa", Eq("id", Text("a0")), Map([("n", Int(70L))]))
  let _ = writer.create_fact("Aa", Map([("id", Text(id)), ("n", Int(60L))]))
}

///|
/// Which model the manifest is of.
async fn roc_model(driver : &@driver.DatabaseDriver) -> String raise Error {
  let there = load_migration_manifest(driver).map(m => m.model_hash)
  for model in ["before", "adds", "changes", "other"] {
    let of = MigrationEngine::new().build_manifest(
      roc_controller(driver, model).schema,
    )
    if there == Some(of.model_hash) {
      return model
    }
  }
  "none"
}

///|
/// Another process on the same database: on SQLite it has none of the locks that
/// are kept in memory, and only the lease keeps it out.
priv struct RocElsewhere {
  inner : &@driver.DatabaseDriver
  locks : &@driver.DatabaseDriver
}

///|
fn roc_elsewhere(
  inner : &@driver.DatabaseDriver,
) -> &@driver.DatabaseDriver raise Error {
  if inner.dialect() is Postgres {
    return inner
  }
  let locks : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let elsewhere : RocElsewhere = { inner, locks, }
  elsewhere
}

///|
impl @driver.DatabaseDriver for RocElsewhere with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for RocElsewhere with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for RocElsewhere with fn query(self, sql, params) {
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for RocElsewhere with fn execute(self, sql, params) {
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for RocElsewhere with fn begin_transaction(
  self,
  isolation,
) {
  self.inner.begin_transaction(isolation)
}

///|
impl @driver.DatabaseDriver for RocElsewhere with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for RocElsewhere with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for RocElsewhere with fn try_acquire_advisory_lock(
  self,
  key,
) {
  self.locks.try_acquire_advisory_lock(key)
}

///|
impl @driver.DatabaseDriver for RocElsewhere with fn close(self) {
  self.locks.close()
}

///|
/// Does `meanwhile` at the point `at`, of which there are two for each transaction:
/// before it begins, and after it is committed.
priv struct RocPoints {
  inner : &@driver.DatabaseDriver
  mut met : Int32
  at : Int32
  meanwhile : async () -> Unit raise Error
  mut failed : String?
}

///|
async fn RocPoints::meet(self : RocPoints) -> Unit noraise {
  self.met = self.met + 1
  if self.met == self.at {
    (self.meanwhile)() catch {
      err => self.failed = Some(@debug.to_string(err))
    }
  }
}

///|
impl @driver.DatabaseDriver for RocPoints with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for RocPoints with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for RocPoints with fn query(self, sql, params) {
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for RocPoints with fn execute(self, sql, params) {
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for RocPoints with fn begin_transaction(
  self,
  isolation,
) {
  self.meet()
  self.inner.begin_transaction(isolation)
}

///|
impl @driver.DatabaseDriver for RocPoints with fn commit(self, tx) {
  self.inner.commit(tx)
  self.meet()
}

///|
impl @driver.DatabaseDriver for RocPoints with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for RocPoints with fn try_acquire_advisory_lock(
  self,
  key,
) {
  self.inner.try_acquire_advisory_lock(key)
}

///|
impl @driver.DatabaseDriver for RocPoints with fn close(self) {
  self.inner.close()
}

///|
/// As if the process that has the lock of the migration had stopped for longer than
/// its lease on SQLite, or had lost its session on PostgreSQL.
async fn roc_expire(driver : &@driver.DatabaseDriver) -> Unit raise Error {
  if driver.dialect() is Sqlite {
    if introspect_database_catalog(driver).tables.contains(
        migration_lock_table_name,
      ) {
      let _ = driver.execute(
        "UPDATE \"_MigrationLock_\" SET \"expires_at\" = 0",
        [],
      )
    }
    return
  }
  let held = "FROM pg_locks WHERE locktype = 'advisory' AND database = (SELECT oid FROM pg_database WHERE datname = current_database())"
  let _ = driver.query("SELECT pg_terminate_backend(pid) \{held}", [])
  for _ in 0..<200 {
    if driver.query("SELECT 1 \{held}", []).is_empty() {
      return
    }
    @async.sleep(5)
  }
  fail("the lock is still there")
}

///|
/// One of the things that are done to a migration, or by one: `migrate <model>`,
/// `migrate <model> in batches`, `attach`, `discard`, and `expire`, which is no
/// answer. Several, one after the other, with ", then ".
/// The version before then writes by `direct`.
async fn roc_do(
  driver : &@driver.DatabaseDriver,
  direct : &@driver.DatabaseDriver,
  what : String,
  id : String,
) -> Array[String] raise Error {
  let out : Array[String] = []
  for one in what.split(", then ") {
    let outcome = match one.split(" ").map(word => word.to_owned()).collect() {
      ["expire"] => {
        roc_expire(driver)
        continue
      }
      ["attach"] => {
        let attached = btv_attach(roc_controller(driver, "before"))
        if attached == "Some(Exact)" && roc_model(direct) == "before" {
          roc_write(direct, id)
        }
        attached
      }
      ["discard"] => btv_discard(driver)
      ["migrate", model, .. batches] =>
        btv_migrate(
          MigrationEngine::new(),
          roc_controller(driver, model),
          batch_size?=if batches.is_empty() { None } else { Some(1) },
        )
      _ => fail("unknown: \{one}")
    }
    out.push("\{one}: \{roc_short(outcome)}")
  }
  out
}

///|
fn roc_short(outcome : String) -> String {
  for
    kind in ["MigrationRunConflict", "MigrationLockBusy", "InvalidApprovedDiff"] {
    if outcome.has_prefix(kind) {
      return kind
    }
  }
  outcome
}

///|
/// The run, its log and the rows, to see that nothing has changed them.
async fn roc_all(driver : &@driver.DatabaseDriver) -> Array[String] raise Error {
  let out = []
  for
    table in [
      "_MigrationRunState_", "_MigrationOpLog_", "_MigrationManifest_", "Aa",
    ] {
    for row in driver.query("SELECT * FROM \"\{table}\"", []) {
      out.push("\{table}: \{@debug.to_string(row)}")
    }
  }
  out.sort()
  out
}

///|
async fn roc_install(
  driver : &@driver.DatabaseDriver,
  half : String?,
) -> Unit raise Error {
  let ctrl = roc_controller(driver, "before")
  let engine = MigrationEngine::new()
  let _ = engine.setup(ctrl, options=SetupMigrationOptions::install())
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  for i in 0..<2 {
    let _ = writer.create_fact(
      "Aa",
      Map([("id", Text("a\{i}")), ("n", Int(i.to_int64()))]),
    )
  }
  if half is Some(model) {
    // With the first of the two rows done.
    let fault = MigrationFaultInjector::at_recompute_batch(batch_index=1)
    let next = roc_controller(driver, model)
    assert_eq(btv_migrate(engine, next, batch_size=1, fault~), "stopped")
  }
}

///|
/// What is wrong when both have ended, and when somebody then finishes what is left.
async fn roc_problems(
  driver : &@driver.DatabaseDriver,
  done : Array[String],
) -> Array[String] raise Error {
  let problems = []
  let model = roc_model(driver)
  // The values of an unfinished migration are asked after below.
  let unfinished = btv_attach(roc_controller(driver, "before")).has_prefix(
    "unfinished",
  )
  if !unfinished {
    problems.append(roc_wrong(driver, model))
  }
  let migrated = done.filter(one => {
    one.has_prefix("migrate") && one.has_suffix(": ok")
  })
  if !migrated.is_empty() && !migrated.iter().any(one => one.contains(model)) {
    problems.push("the database is of the model '\{model}'")
  }
  if model == "before" {
    let mut end = "adds"
    if load_unfinished_migration_run(driver) is Some(run) {
      for model in ["adds", "changes", "other"] {
        let next = roc_controller(driver, model)
        let of = MigrationEngine::new().build_manifest(next.schema)
        if of.model_hash == run.target_model_hash {
          end = model
        }
      }
    }
    let outcome = btv_migrate(
      MigrationEngine::new(),
      roc_controller(driver, end),
      batch_size=1,
    )
    if outcome != "ok" {
      problems.push("cannot be finished: \{outcome}")
    } else {
      problems.append(roc_wrong(driver, end))
    }
  }
  problems
}

///|
/// `first` with each of `seconds` at each of its points. PostgreSQL takes every
/// third pair of a point and a second, beginning elsewhere for each `first`.
async fn roc_every_pair(
  name : String,
  first : String,
  seconds : Array[String],
  half? : String,
  at_least~ : Int32,
) -> Unit raise Error {
  let problems : Array[String] = []
  let run = async fn(
    driver : &@driver.DatabaseDriver,
    second : String,
    at : Int32,
  ) -> Bool raise Error {
    roc_install(driver, half)
    let elsewhere = roc_elsewhere(driver)
    let mut seconds_done = []
    let points : RocPoints = {
      inner: driver,
      met: 0,
      at,
      meanwhile: () => {
        seconds_done = roc_do(elsewhere, driver, second, "a00")
        // What it says is so when it says it.
        if seconds_done.last() is Some("attach: Some(Exact)") &&
          roc_model(driver) != "before" {
          fail("attached to another model")
        }
      },
      failed: None,
    }
    let done = roc_do(points, driver, first, "a01")
    if driver.dialect() is Sqlite {
      elsewhere.close()
    }
    let here = "\{@debug.to_string(driver.dialect())}, \{first} at \{at}: \{done.join(", ")}; meanwhile \{seconds_done.join(", ")}"
    if points.met < at {
      assert_eq((here, roc_problems(driver, done)), (here, []))
      return false
    }
    let found = roc_problems(driver, [..seconds_done, ..done])
    if points.failed is Some(failed) {
      found.push(failed)
    }
    if done.contains("attach: Some(Exact)") &&
      seconds_done
      .iter()
      .any(one => one.has_prefix("migrate") && one.has_suffix(": ok")) {
      found.push("attached to another model")
    }
    if !found.is_empty() {
      problems.push("\{here}: \{found.join("; ")}")
    }
    true
  }
  let count_on = async fn(
    stride : Int32,
    fresh : async () -> &@driver.DatabaseDriver raise Error,
  ) -> Int32 raise Error {
    let mut met = 0
    for i, second in seconds {
      let mut at = 1 + (i + name.length()) % stride
      while run(fresh(), second, at) {
        met = met + 1
        at = at + stride
      }
    }
    met
  }
  let on_sqlite = count_on(1, () => {
    let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    driver
  })
  let mut on_postgres = None
  let _ : Unit = @driver.with_isolated_pg_db(name, async fn(pg) {
    on_postgres = Some(
      count_on(3, () => {
        rrk_empty(pg)
        pg
      }),
    )
  })
  assert_eq(problems, [])
  let here = "\{first}: \{on_sqlite}, \{@debug.to_string(on_postgres)}"
  assert_true(on_sqlite >= at_least, msg=here)
  assert_true(on_postgres is Some(met) && met >= at_least / 4, msg=here)
}

///|
let roc_seconds : Array[String] = [
  "attach", "discard, then migrate other", "attach, then expire, then migrate adds in batches",
  "expire, then migrate adds in batches", "expire, then discard, then migrate other",
  "expire, then discard, then migrate adds in batches",
]

///|
async test "a migration in batches, and what is done to it meanwhile" {
  roc_every_pair(
    "roc_batches",
    "migrate adds in batches",
    roc_seconds,
    at_least=150,
  )
}

///|
async test "a migration in batches that changes values, and what is done to it meanwhile" {
  roc_every_pair(
    "roc_changes",
    "migrate changes in batches",
    [
      "attach", "expire, then discard", "expire, then migrate changes in batches",
    ],
    at_least=70,
  )
}

///|
async test "a migration in one transaction, and what is done to it meanwhile" {
  roc_every_pair("roc_one", "migrate adds", roc_seconds, at_least=90)
}

///|
async test "a migration that is gone on with, and what is done to it meanwhile" {
  roc_every_pair(
    "roc_goes_on",
    "migrate adds in batches",
    [
      "attach", "expire, then migrate adds in batches", "expire, then discard, then migrate other",
    ],
    half="adds",
    at_least=70,
  )
}

///|
async test "the version before starts, or somebody discards, and what is done meanwhile" {
  for first in ["attach", "discard"] {
    roc_every_pair(
      "roc_" + first,
      first,
      [
        "attach", "discard", "expire, then discard", "expire, then migrate adds in batches",
        "expire, then migrate adds", "expire, then discard, then migrate other",
      ],
      half="adds",
      at_least=12,
    )
  }
}

///|
/// Whoever has taken the lock over is still reading what is there, and has not
/// touched the run. The one that had it before changes nothing more.
async test "a migration whose lock somebody has taken over stops at its next transaction" {
  for first in ["migrate adds in batches", "migrate adds"] {
    for half in [None, Some("adds")] {
      iskm_on_both("roc_taken", async fn(pg_or_sqlite) {
        let driver = pg_or_sqlite
        let mut at = 1
        let mut met = 0
        while at < 200 {
          if driver.dialect() is Postgres {
            rrk_empty(driver)
          } else {
            for table in introspect_database_catalog(driver).tables.keys() {
              let _ = driver.execute("DROP TABLE \"\{table}\"", [])
            }
          }
          roc_install(driver, half)
          let elsewhere = roc_elsewhere(driver)
          let mut taken : MigrationLockGuard? = None
          let mut there = []
          let points : RocPoints = {
            inner: driver,
            met: 0,
            at,
            meanwhile: () => {
              roc_expire(driver)
              taken = Some(
                acquire_migration_lock(
                  elsewhere,
                  @driver.current_time_ms(),
                  owner_id=Some("the other"),
                ),
              )
              there = roc_all(driver)
            },
            failed: None,
          }
          let done = roc_do(points, driver, first, "a01")
          let here = "\{first} at \{at}: \{done.join(", ")}"
          assert_eq((here, points.failed), (here, None))
          guard taken is Some(taken) else {
            assert_true(done[0].has_suffix(": ok"), msg=here)
            break
          }
          met = met + 1
          // After its last transaction there is nothing left to do for it.
          let finished = load_unfinished_migration_run(driver) is None &&
            roc_model(driver) == "adds"
          assert_true(
            done[0].has_suffix(
              if finished {
                ": ok"
              } else {
                "MigrationLockBusy"
              },
            ),
            msg=here,
          )
          assert_eq((here, roc_all(driver)), (here, there))
          taken.release(elsewhere)
          let end = btv_migrate(
            MigrationEngine::new(),
            roc_controller(elsewhere, "adds"),
            batch_size=1,
          )
          if roc_model(driver) != "adds" || !finished {
            assert_eq((here, end), (here, "ok"))
          }
          assert_eq((here, roc_wrong(driver, "adds")), (here, []))
          if driver.dialect() is Sqlite {
            elsewhere.close()
          }
          at = at + 1
        }
        assert_true(met > 10, msg="\{first}: \{met}")
      })
    }
  }
}

///|
/// Who has it, and until when.
async test "a migration that is on its way is not discarded" {
  iskm_on_both("roc_busy", async fn(driver) {
    roc_install(driver, Some("adds"))
    guard load_unfinished_migration_run(driver) is Some(run) else {
      fail("no run")
    }
    let lock = acquire_migration_lock(
      driver,
      @driver.current_time_ms(),
      owner_id=Some("the one that migrates"),
    )
    let elsewhere = roc_elsewhere(driver)
    let refused = try {
      let _ = discard_unfinished_migration_run(elsewhere, run.id)
      "discarded"
    } catch {
      MigrationLockBusy(message~, ..) => message
      err => @debug.to_string(err)
    }
    if driver.dialect() is Sqlite {
      let until = load_migration_lock_lease(driver).unwrap().expires_at
      assert_true(
        refused.contains(
          "(holder='the one that migrates', lease expires at \{until})",
        ),
        msg=refused,
      )
    } else {
      assert_true(
        refused.contains("(the server process \{lock.session.unwrap()}"),
        msg=refused,
      )
    }
    lock.release(driver)
    assert_true(discard_unfinished_migration_run(elsewhere, run.id))
    if driver.dialect() is Sqlite {
      elsewhere.close()
    }
  })
}

///|
/// On PostgreSQL the transaction waits for the one that has the run, and a strict
/// one then fails without having read it. It says what the others say.
async test "a transaction that has waited for the run finds that it was changed" {
  let _ : Unit = @driver.with_isolated_pg_db("roc_waited", async fn(pg) {
    let driver : &@driver.DatabaseDriver = pg
    roc_install(driver, None)
    let before = load_migration_manifest(driver).unwrap().model_hash
    let own = begin_migration_run(driver, None, before, "later", "diff", 1L)
    for isolation in [@driver.IsolationLevel::Serializable, ReadCommitted] {
      let has_it = Ref(false)
      let outcome = Ref("went on")
      @async.with_task_group(group => {
        group.spawn_bg(() => {
          @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(tx) {
            assert_true(@unfinished_run.lock_run(tx) is Some(_))
            @unfinished_run.touch_run(tx, own.run.id)
            has_it.val = true
            @async.sleep(200)
          })
        })
        while !has_it.val {
          @async.sleep(5)
        }
        own.in_transaction(
          async fn(f) { with_migration_tx(driver, isolation, "waits", f) },
          (_, _) => (),
        ) catch {
          err => outcome.val = @debug.to_string(err)
        }
      })
      assert_true(
        outcome.val.has_prefix("MigrationRunConflict"),
        msg=outcome.val,
      )
    }
  })
}
