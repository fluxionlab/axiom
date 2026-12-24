// A migration that stopped after it had changed what the version before wrote
// leaves a database that belongs to neither version. The version before does not
// attach to it, and the run cannot be discarded: it is finished, and the values are right.
//
// Every scenario runs on SQLite and on PostgreSQL.

///|
/// `Aa` with the column `n` and, with `added`, another one; `Bb` with `m`; and a
/// column of `Aa` computed from `n` in the version `computed`.
fn btv_controller(
  driver : &@driver.DatabaseDriver,
  n : @core.Property,
  m~ : @core.Property = @core.Property::int("m"),
  added~ : Bool = false,
  computed~ : String = "1",
  checks~ : Array[@core.CheckConstraint] = [],
) -> @runtime.Controller raise Error {
  let properties = [n, @core.Property::string("c", nullable=true)]
  if added {
    properties.push(@core.Property::string("added", nullable=true))
  }
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "btv",
      entities=[
        @core.Entity::new("Aa", properties~, check_constraints=checks),
        @core.Entity::new("Bb", properties=[m]),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("c"),
          version=Some(computed),
          target=Property(record="Aa", property="c"),
          spec=Custom(
            @core.CustomComputationSpec::new(name="c", data_deps=[
              @core.DataDepSpec::new(
                "a",
                RecordDep(
                  record_name="Aa",
                  attribute_query=["id"],
                  match_exp=None,
                ),
              ),
            ]),
          ),
        ),
      ],
    ),
  ])
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_custom_handlers(
    "c",
    @computations.CustomComputationHandlers::new(
      compute_full=Some((_, _, _) => Value(Text("version " + computed))),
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
async fn btv_migrate(
  engine : MigrationEngine,
  ctrl : @runtime.Controller,
  batch_size? : Int32,
  fault? : MigrationFaultInjector,
) -> String {
  try {
    let diff = engine.generate_migration_diff(ctrl)
    let _ = engine.migrate(
      ctrl,
      options=MigrationOptions::new(
        approved_diff=Some(
          approve_migration_diff(diff, exec_test_build_decisions(diff)),
        ),
        batch_size~,
        fault_injector=fault,
      ),
    )
    "ok"
  } catch {
    err => btv_error(err)
  }
}

///|
/// By the names in the text: at a commit without this error the scenarios then
/// fail by what they find, not to compile.
fn btv_error(err : Error) -> String {
  let text = @debug.to_string(err)
  if text.contains("has already changed ") {
    let between = text.split("has already changed ").collect()
    guard between is [_, rest, ..] else { return text }
    "unfinished, changed " + rest.split(". The version").collect()[0].to_owned()
  } else if text.has_prefix("FaultInjected") {
    "stopped"
  } else if text.has_prefix("ManifestMismatch") {
    "another model"
  } else {
    text
  }
}

///|
async fn btv_attach(ctrl : @runtime.Controller) -> String {
  try {
    let outcome = MigrationEngine::new().setup(ctrl)
    @debug.to_string(outcome.mode)
  } catch {
    err => btv_error(err)
  }
}

///|
/// The ways an application starts on a database that is there: by the engine, by
/// the controller with the hook of the engine, with none, or with one that knows
/// nothing of migrations.
let btv_ways : ReadOnlyArray[String] = [
  "engine", "hook", "hook, attach", "plain", "plain, attach", "other hook", "other hook, attach",
]

///|
priv struct BtvOtherHook {
  action : @runtime.SetupAction
}

///|
impl @runtime.SetupAcceptanceHook for BtvOtherHook with fn before_setup(
  self,
  _schema,
  _storage,
  _driver,
  _mode,
) {
  self.action
}

///|
impl @runtime.SetupAcceptanceHook for BtvOtherHook with fn after_setup(
  _self,
  _schema,
  _storage,
  _driver,
  _mode,
) {

}

///|
async fn btv_attach_by(way : String, ctrl : @runtime.Controller) -> String {
  if way == "engine" {
    let attached = btv_attach(ctrl)
    return if attached == "Some(Exact)" { "ok" } else { attached }
  }
  let attach = way.has_suffix("attach")
  if way.has_prefix("hook") {
    ctrl.register_setup_hook(MigrationEngine::new().as_setup_hook())
  } else if way.has_prefix("other hook") {
    ctrl.register_setup_hook(BtvOtherHook::{
      action: if attach {
        SkipInit
      } else {
        Proceed
      },
    })
  }
  try {
    ctrl.setup_with_mode(if attach { Attach } else { Default })
    "ok"
  } catch {
    err => btv_error(err)
  }
}

///|
async fn btv_discard(driver : &@driver.DatabaseDriver) -> String {
  try {
    guard load_unfinished_migration_run(driver) is Some(run) else { "no run" }
    @debug.to_string(discard_unfinished_migration_run(driver, run.id))
  } catch {
    err => btv_error(err)
  }
}

///|
/// `n` of the rows of `Aa`, as the version `ctrl` reads it, and `c`.
async fn btv_rows(ctrl : @runtime.Controller) -> String raise Error {
  ctrl
  .find_records("Aa")
  .map(row => {
    let n = match row.get("n") {
      Some(Int(n)) => "int " + n.to_string()
      Some(Float(n)) => "float " + n.to_string()
      Some(Decimal(n)) => "decimal " + n.to_string()
      other => @debug.to_string(other)
    }
    let c = row.get("c").bind(@driver.SqlValue::as_text).unwrap_or("-")
    n + ", " + c
  })
  .join("; ")
}

///|
async fn btv_install(
  ctrl : @runtime.Controller,
  n : @driver.SqlValue,
  rows~ : Int32 = 1,
) -> Unit raise Error {
  let _ = MigrationEngine::new().setup(
    ctrl,
    options=SetupMigrationOptions::install(),
  )
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  for i in 0..<rows {
    let _ = writer.create_fact("Aa", Map([("id", Text("a\{i}")), ("n", n)]))
  }
  // More than `Decimal(5, 2)` holds.
  let _ = writer.create_fact("Bb", Map([("m", Int(99999999L))]))
}

///|
/// The numbers of a converted column would be wrong to the version before, so they
/// are converted in the one transaction that has the rest.
async test "a migration that converts a column leaves the version before all of it until it is done" {
  let int = @core.Property::int("n")
  let decimal = (precision, scale) => {
    @core.Property::decimal("n", precision~, scale~)
  }
  let tenths : @driver.SqlValue = Decimal(c02_dec("7.5"))
  let cases : Array[
    (@core.Property, @driver.SqlValue, String, @core.Property, String),
  ] = [
    (int, Int(7L), "int 7", decimal(10, 2), "decimal 7.00"),
    (int, Int(7L), "int 7", @core.Property::float("n"), "float 7"),
    (decimal(10, 1), tenths, "decimal 7.5", decimal(14, 3), "decimal 7.500"),
  ]
  for i, case in cases {
    let (before, value, as_before, after, expected) = case
    for point in [AfterSchemaApplied, BeforeManifestWritten] {
      for batch_size in rwa_batch_sizes {
        iskm_on_both("btv_converted", async fn(driver) {
          let engine = MigrationEngine::new()
          btv_install(btv_controller(driver, before), value)
          let next = () => btv_controller(driver, after, computed="2")
          for discarded in [false, true] {
            let fault = MigrationFaultInjector::at_point(point)
            assert_eq(
              (i, btv_migrate(engine, next(), batch_size?, fault~)),
              (i, "stopped"),
            )
            let ctrl = btv_controller(driver, before)
            assert_eq((i, btv_attach(ctrl)), (i, "Some(Exact)"))
            assert_eq((i, btv_rows(ctrl)), (i, as_before + ", version 1"))
            if discarded {
              assert_eq((i, btv_discard(driver)), (i, "true"))
            }
          }
          assert_eq((i, btv_migrate(engine, next(), batch_size?)), (i, "ok"))
          let ctrl = next()
          assert_eq((i, btv_attach(ctrl)), (i, "Some(Exact)"))
          assert_eq((i, btv_rows(ctrl)), (i, expected + ", version 2"))
        })
      }
    }
  }
}

///|
/// A run of an earlier version of the framework may have converted columns, and
/// has not said so where this one looks.
async test "a migration that an earlier version of the framework began is finished with that version" {
  let int = @core.Property::int("n")
  let refused = "unfinished, changed what an earlier version of the framework, which has begun it, has not written down"
  iskm_on_both("btv_earlier", async fn(driver) {
    let engine = MigrationEngine::new()
    btv_install(btv_controller(driver, int), Int(7L))
    let fault = MigrationFaultInjector::at_point(AfterSchemaApplied)
    let next = btv_controller(driver, @core.Property::float("n"), added=true)
    assert_eq(btv_migrate(engine, next, fault~), "stopped")
    let _ = driver.execute(
      "DELETE FROM \"_MigrationOpLog_\" WHERE \"op_key\" = 'run:says-what-it-has-changed'",
      [],
    )
    for _ in 0..<2 {
      assert_eq(btv_attach(btv_controller(driver, int)), refused)
      assert_eq(btv_discard(driver), refused)
      assert_eq(btv_migrate(engine, next), refused)
    }
  })
}

///|
/// Batches change what the version before keeps from their first step on: it is
/// said, and what.
async test "a migration that has cleared the state of a computation says so" {
  let removed = "what computations kept that are no more, or are on another target: it is cleared"
  iskm_on_both("btv_cleared", async fn(driver) {
    let engine = MigrationEngine::new()
    let target = @core.BindingTarget::Global("g1")
    let before = () => {
      crp_controller(driver, [crp_bind("t", target, crp_own())])
    }
    let _ = engine.setup(before(), options=SetupMigrationOptions::install())
    let after = () => crp_controller(driver, [])
    let stop = () => {
      let fault = MigrationFaultInjector::at_point(AfterComputationApplied)
      btv_migrate(engine, after(), batch_size=1, fault~)
    }
    // There was nothing to clear.
    assert_eq(stop(), "stopped")
    assert_eq(btv_attach(before()), "Some(Exact)")
    assert_eq(btv_discard(driver), "true")
    for slot in crp_kinds {
      let _ = iskm_plant(driver, "t", slot)
    }
    assert_eq(stop(), "stopped")
    let refused = "unfinished, changed " + removed
    assert_eq(btv_attach(before()), refused)
    assert_eq(btv_discard(driver), refused)
    assert_eq(btv_migrate(engine, after(), batch_size=1), "ok")
    assert_eq(btv_attach(after()), "Some(Exact)")
  })
}

///|
async test "of two tables to convert, none is when one cannot be" {
  let small = @core.Property::decimal("m", precision=5, scale=2)
  let afters = [
    @core.Property::decimal("n", precision=10, scale=2),
    @core.Property::float("n"),
  ]
  for i, after in afters {
    iskm_on_both("btv_two", async fn(driver) {
      let before = () => btv_controller(driver, @core.Property::int("n"))
      btv_install(before(), Int(7L))
      let outcome = btv_migrate(
        MigrationEngine::new(),
        btv_controller(driver, after, m=small),
      )
      assert_true(outcome.contains("'m' as Decimal(5,2)"), msg=outcome)
      for discarded in ["no run", "no run"] {
        let ctrl = before()
        assert_eq((i, btv_attach(ctrl)), (i, "Some(Exact)"))
        assert_eq((i, btv_rows(ctrl)), (i, "int 7, version 1"))
        assert_eq((i, btv_discard(driver)), (i, discarded))
      }
    })
  }
}

///|
async test "a migration that has only added can be discarded" {
  iskm_on_both("btv_added", async fn(driver) {
    let int = @core.Property::int("n")
    btv_install(btv_controller(driver, int), Int(7L))
    let fault = MigrationFaultInjector::at_point(AfterSchemaApplied)
    let next = btv_controller(driver, int, added=true)
    assert_eq(btv_migrate(MigrationEngine::new(), next, fault~), "stopped")
    for discarded in ["true", "no run"] {
      let ctrl = btv_controller(driver, int)
      assert_eq(btv_attach(ctrl), "Some(Exact)")
      assert_eq(btv_rows(ctrl), "int 7, version 1")
      assert_eq(btv_discard(driver), discarded)
    }
  })
}

///|
async test "a migration that has computed some of the rows is finished, and nothing else" {
  let int = @core.Property::int("n")
  let refused = "unfinished, changed what the computation 'c' has written"
  // After the second of three rows, and with all of them done.
  let faults = [
    () => MigrationFaultInjector::at_recompute_batch(batch_index=2),
    () => MigrationFaultInjector::at_point(AfterComputationApplied),
    () => MigrationFaultInjector::at_point(BeforeManifestWritten),
  ]
  for i, fault in faults {
    iskm_on_both("btv_computed", async fn(driver) {
      let engine = MigrationEngine::new()
      btv_install(btv_controller(driver, int), Int(7L), rows=3)
      let next = btv_controller(driver, int, computed="2")
      assert_eq(
        (i, btv_migrate(engine, next, batch_size=1, fault=fault())),
        (i, "stopped"),
      )
      assert_eq((i, btv_attach(btv_controller(driver, int))), (i, refused))
      assert_eq((i, btv_discard(driver)), (i, refused))
      assert_eq((i, btv_migrate(engine, next, batch_size=1)), (i, "ok"))
      let next = btv_controller(driver, int, computed="2")
      assert_eq((i, btv_attach(next)), (i, "Some(Exact)"))
      assert_eq(
        (i, btv_rows(next)),
        (i, "int 7, version 2; int 7, version 2; int 7, version 2"),
      )
    })
  }
}

///|
/// In one transaction nothing is left of what it computed. And when it has
/// switched the manifest, only the last mark is missing.
async test "a migration that has computed nothing, or all, leaves one version" {
  let int = @core.Property::int("n")
  let decimal = @core.Property::decimal("n", precision=10, scale=2)
  iskm_on_both("btv_nothing", async fn(driver) {
    btv_install(btv_controller(driver, int), Int(7L))
    let fault = MigrationFaultInjector::at_point(BeforeManifestWritten)
    let next = btv_controller(driver, int, computed="2")
    assert_eq(btv_migrate(MigrationEngine::new(), next, fault~), "stopped")
    let ctrl = btv_controller(driver, int)
    assert_eq(btv_attach(ctrl), "Some(Exact)")
    assert_eq(btv_rows(ctrl), "int 7, version 1")
    assert_eq(btv_discard(driver), "true")
  })
  for batch_size in rwa_batch_sizes {
    iskm_on_both("btv_all", async fn(driver) {
      let engine = MigrationEngine::new()
      btv_install(btv_controller(driver, int), Int(7L))
      let fault = MigrationFaultInjector::at_point(
        AfterManifestWrittenPostCommit,
      )
      let next = () => btv_controller(driver, decimal, computed="2")
      assert_eq(btv_migrate(engine, next(), batch_size?, fault~), "stopped")
      assert_true(load_unfinished_migration_run(driver) is Some(_))
      assert_eq(btv_attach(btv_controller(driver, int)), "another model")
      let ctrl = next()
      assert_eq(btv_attach(ctrl), "Some(Exact)")
      assert_eq(btv_rows(ctrl), "decimal 7.00, version 2")
      assert_true(btv_discard(driver).has_prefix("unfinished"))
    })
  }
}

///|
/// Not only the engine looks for it.
async test "the version before is refused in every way it can start" {
  let int = @core.Property::int("n")
  for way in btv_ways {
    iskm_on_both("btv_ways", async fn(driver) {
      let engine = MigrationEngine::new()
      btv_install(btv_controller(driver, int), Int(7L), rows=3)
      let next = btv_controller(driver, int, computed="2")
      let fault = MigrationFaultInjector::at_recompute_batch(batch_index=2)
      assert_eq(btv_migrate(engine, next, batch_size=1, fault~), "stopped")
      assert_eq(
        (way, btv_attach_by(way, btv_controller(driver, int))),
        (way, "unfinished, changed what the computation 'c' has written"),
      )
    })
  }
}

///|
let btv_before : BtrModel = {
  n: 0,
  m: 0,
  w: 0,
  declared: 0,
  one_to_one: false,
  computed: "1",
  added: 0,
  check: 0,
  relation: 0,
}

///|
/// `added` of `Aa` when `btr_write_on` has been, by the version `computed`.
fn btv_added_after_writing(computed : String) -> Array[String] {
  ["10", "60", "70"].map(n => "version \{computed} of int \{n}")
}

///|
async fn btv_added(
  driver : &@driver.DatabaseDriver,
) -> Array[String] raise Error {
  rar_ids(driver, "SELECT \"added\" FROM \"Aa\"")
}

///|
/// The rows it writes then are among those that a batch had done with.
async test "what the version before writes is migrated, whatever way it has started" {
  for way in btv_ways {
    iskm_on_both("btv_ways_added", async fn(driver) {
      let after = { ..btv_before, added: 3, }
      btr_install(btr_controller(driver, btv_before), btv_before)
      let next = btr_controller(driver, after)
      let fault = MigrationFaultInjector::at_recompute_batch(batch_index=2)
      let engine = MigrationEngine::new()
      assert_eq(btv_migrate(engine, next, batch_size=1, fault~), "stopped")
      let ctrl = btr_controller(driver, btv_before)
      assert_eq((way, btv_attach_by(way, ctrl)), (way, "ok"))
      btr_write_on(ctrl, btv_before)
      let next = btr_controller(driver, after)
      assert_eq((way, btv_migrate(engine, next, batch_size=1)), (way, "ok"))
      assert_eq((way, btv_added(driver)), (way, btv_added_after_writing("1")))
    })
  }
}

///|
/// Does `meanwhile` before the transaction `at` begins.
priv struct BtvBeside {
  inner : &@driver.DatabaseDriver
  mut begun : Int32
  at : Int32
  meanwhile : async () -> Unit noraise
}

///|
impl @driver.DatabaseDriver for BtvBeside with fn begin_transaction(
  self,
  isolation,
) {
  self.begun = self.begun + 1
  if self.begun == self.at {
    (self.meanwhile)()
  }
  self.inner.begin_transaction(isolation)
}

///|
impl @driver.DatabaseDriver for BtvBeside with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for BtvBeside with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for BtvBeside with fn query(self, sql, params) {
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for BtvBeside with fn execute(self, sql, params) {
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for BtvBeside with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for BtvBeside with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for BtvBeside with fn try_acquire_advisory_lock(
  self,
  key,
) {
  self.inner.try_acquire_advisory_lock(key)
}

///|
impl @driver.DatabaseDriver for BtvBeside with fn close(self) {
  self.inner.close()
}

///|
/// The next step of the run finds that somebody was there. Nothing it has filled
/// is left when it is discarded then, and another version can be migrated to.
async test "a migration that somebody meddles with while it runs stops at its next step" {
  let engine = MigrationEngine::new()
  for what in ["attached", "discarded"] {
    // How often on each kind of database, before each transaction in turn.
    let met : Map[String, Int32] = Map([])
    let ended : Map[String, Bool] = Map([])
    rrk_on_each("btv_beside", 60, async fn(driver, i) {
      let on = @debug.to_string(driver.dialect())
      if ended.contains(on) {
        return
      }
      let here = "\{what} before the transaction \{i + 1} on \{on}"
      btr_install(btr_controller(driver, btv_before), btv_before)
      let mut done = None
      let elsewhere = roc_elsewhere(driver)
      let beside : BtvBeside = {
        inner: driver,
        begun: 0,
        at: i + 1,
        meanwhile: () => {
          done = try {
            guard load_unfinished_migration_run(driver) is Some(run) &&
              !run.phase.reached(ManifestWritten) else {
              return
            }
            if what == "attached" {
              Some(btv_attach_by("plain", btr_controller(driver, btv_before)))
            } else {
              roc_expire(driver)
              Some(btv_discard(elsewhere))
            }
          } catch {
            err => Some(@debug.to_string(err))
          }
        },
      }
      let next = btr_controller(beside, { ..btv_before, added: 3, })
      let outcome = btv_migrate(engine, next, batch_size=1)
      if beside.begun < i + 1 {
        ended[on] = true
      }
      guard done is Some(done) else {
        assert_eq((here, outcome), (here, "ok"))
        return
      }
      met[on] = met.get(on).unwrap_or(0) + 1
      assert_eq(
        (here, done),
        (here, if what == "attached" { "ok" } else { "true" }),
      )
      // It is discarded by one who has taken the lock over, and told so first.
      let stopped = if what == "attached" {
        "MigrationRunConflict"
      } else {
        "MigrationLockBusy"
      }
      assert_true(outcome.has_prefix(stopped), msg="\{here}: \{outcome}")
      let before = btr_controller(driver, btv_before)
      assert_eq((here, btv_attach(before)), (here, "Some(Exact)"))
      btr_write_on(before, btv_before)
      let left = if what == "attached" { "true" } else { "no run" }
      assert_eq((here, btv_discard(driver)), (here, left))
      let other = { ..btv_before, added: 3, computed: "3", }
      let next = btr_controller(driver, other)
      assert_eq((here, btv_migrate(engine, next, batch_size=1)), (here, "ok"))
      assert_eq((here, btv_added(driver)), (here, btv_added_after_writing("3")))
    })
    for on, times in met {
      assert_true(
        ended.contains(on) && times > 5,
        msg="\{what}, \{on}: \{times}",
      )
    }
    assert_true(!met.is_empty())
  }
}

///|
/// As the framework did before it wrote down what its steps change.
async fn btv_forget_the_note(
  driver : &@driver.DatabaseDriver,
) -> Unit raise Error {
  let _ = driver.execute(
    "DELETE FROM \"_MigrationOpLog_\" WHERE \"op_key\" LIKE 'run:%'",
    [],
  )
}

///|
/// It had been refused by its first statement, say.
async test "a run of an earlier version of the framework that has done nothing leaves the database whole" {
  let engine = MigrationEngine::new()
  let after = { ..btv_before, added: 3, }
  for goes_on in [false, true] {
    iskm_on_both("btv_earlier_nothing", async fn(driver) {
      btr_install(btr_controller(driver, btv_before), btv_before)
      let fault = MigrationFaultInjector::at_point(AfterPending)
      let next = btr_controller(driver, after)
      assert_eq(btv_migrate(engine, next, fault~), "stopped")
      btv_forget_the_note(driver)
      if goes_on {
        let fault = MigrationFaultInjector::at_recompute_batch(batch_index=2)
        let next = btr_controller(driver, after)
        assert_eq(btv_migrate(engine, next, batch_size=1, fault~), "stopped")
      }
      for _ in 0..<2 {
        let ctrl = btr_controller(driver, btv_before)
        assert_eq((goes_on, btv_attach(ctrl)), (goes_on, "Some(Exact)"))
      }
      btr_write_on(btr_controller(driver, btv_before), btv_before)
      if goes_on {
        assert_eq(btv_discard(driver), "true")
      }
      let next = btr_controller(driver, after)
      assert_eq((goes_on, btv_migrate(engine, next)), (goes_on, "ok"))
      assert_eq(btv_added(driver), btv_added_after_writing("1"))
    })
  }
  // It has computed, and left nothing in the log for that.
  iskm_on_both("btv_earlier_computed", async fn(driver) {
    let int = @core.Property::int("n")
    btv_install(btv_controller(driver, int), Int(7L), rows=3)
    let next = btv_controller(driver, int, computed="2")
    let fault = MigrationFaultInjector::at_point(AfterComputationApplied)
    assert_eq(btv_migrate(engine, next, batch_size=1, fault~), "stopped")
    let _ = driver.execute("DELETE FROM \"_MigrationOpLog_\"", [])
    for _ in 0..<2 {
      let attached = btv_attach(btv_controller(driver, int))
      assert_true(attached.has_prefix("unfinished"), msg=attached)
    }
  })
}

///|
/// Rows of `Bill`, and in the version after a sequence that numbers them, or their
/// average.
fn btv_bills(
  driver : &@driver.DatabaseDriver,
  numbered~ : Bool = false,
  averaged~ : Bool = false,
) -> @runtime.Controller raise Error {
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "btv",
      entities=[
        @core.Entity::new(
          "Bill",
          properties=[
            @core.Property::string("name"),
            @core.Property::string("book"),
            @core.Property::float("due", nullable=true),
            ..if numbered {
              [@core.Property::int("no", nullable=true)]
            } else {
              []
            },
          ],
        ),
      ],
      dictionaries=if averaged {
        [@core.RealDictionary::new("mean", @core.ScalarType::Float)]
      } else {
        []
      },
      computation_bindings=if averaged {
        [
          crp_bind(
            "avg",
            Global("mean"),
            Average(
              @core.AverageSpec::new(record_name="Bill", value_field="due"),
            ),
          ),
        ]
      } else if numbered {
        [
          @core.ComputationBinding::new(
            id=Some("numbers"),
            target=Property(record="Bill", property="no"),
            spec=ScopedSequence(
              @core.ScopedSequenceSpec::new(
                name="bills",
                scope=[
                  ScalarScope(name="book", scalar_type=String, path="book"),
                ],
                initialize_from=Some(
                  @core.ScopedSequenceInitializer::new(
                    record_name="Bill",
                    value_path="no",
                  ),
                ),
              ),
            ),
          ),
        ]
      } else {
        []
      },
    ),
  ])
  @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(schema),
  )
}

///|
/// The counters are under the name of the sequence. They go with the numbers the
/// migration gave, but for those of a sequence of that name there was before: which
/// numbers it gave is known from them alone.
async test "the counters of a new sequence begin anew after the version before was there" {
  let engine = MigrationEngine::new()
  for discards in [false, true] {
    for had_counters in [false, true] {
      iskm_on_both("btv_sequence", async fn(driver) {
        let before = btv_bills(driver)
        let _ = engine.setup(before, options=SetupMigrationOptions::install())
        let write = async fn(name : String) -> Unit raise Error {
          let _ = btv_bills(driver)
            .test_writer(@test_support.TestCap::mint())
            .create_fact(
              "Bill",
              Map([("name", Text(name)), ("book", Text("b"))]),
            )
        }
        for name in ["r1", "r2", "r3"] {
          write(name)
        }
        let keys = @storage.internal_state_namespace(SequenceCounter, "bills")
        let counters = async fn() -> Array[String] raise Error {
          let d = driver.dialect()
          driver
          .query(
            "SELECT \"value_int\" FROM \"_RealDictionary_\" WHERE \{key_begins_with(d)}",
            [Text(keys)],
          )
          .map(row => btr_text(row.get_at(0)))
        }
        if had_counters {
          // As a sequence of this name that is no more has left them.
          let other : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
          let ctrl = btv_bills(other, numbered=true)
          let _ = engine.setup(ctrl, options=SetupMigrationOptions::install())
          let _ = ctrl
            .test_writer(@test_support.TestCap::mint())
            .create_fact(
              "Bill",
              Map([("name", Text("r")), ("book", Text("b"))]),
            )
          let key = other.query(
            "SELECT \"key\" FROM \"_RealDictionary_\" WHERE \{key_begins_with(Sqlite)}",
            [Text(keys)],
          )[0].get_at(0)
          other.close()
          guard key is Some(Text(key)) else { fail("no counter") }
          iskm_store_row(driver, key, "value_int", Int(3L))
        }
        let kept = counters()
        assert_eq(kept.length(), if had_counters { 1 } else { 0 })
        let fault = MigrationFaultInjector::at_point(AfterComputationApplied)
        let next = btv_bills(driver, numbered=true)
        assert_eq(btv_migrate(engine, next, batch_size=2, fault~), "stopped")
        assert_eq(btv_attach(btv_bills(driver)), "Some(Exact)")
        write("r4")
        if discards {
          assert_eq(btv_discard(driver), "true")
          if !had_counters {
            assert_eq(counters(), kept)
          }
        }
        let next = btv_bills(driver, numbered=true)
        assert_eq(btv_migrate(engine, next, batch_size=2), "ok")
        let numbers = next
          .find_records("Bill")
          .map(row => {
            match row.get("no") {
              Some(Int(n)) => n
              _ => -1L
            }
          })
        numbers.sort()
        assert_eq(
          numbers,
          if had_counters {
            [7L, 8L, 9L, 10L]
          } else {
            [1L, 2L, 3L, 4L]
          },
        )
      })
    }
  }
}

///|
/// State under the id of a new computation is asked about when somebody else has
/// left it, not when the migration that stopped has. What is kept of it is not
/// the migration's to take away.
async test "the state a stopped migration wrote is its own, and what was there is not" {
  let engine = MigrationEngine::new()
  for was_there in [false, true] {
    iskm_on_both("btv_state", async fn(driver) {
      let before = btv_bills(driver)
      let _ = engine.setup(before, options=SetupMigrationOptions::install())
      for due in [2.0, 4.0] {
        let _ = before
          .test_writer(@test_support.TestCap::mint())
          .create_fact(
            "Bill",
            Map([("name", Text("r")), ("book", Text("b")), ("due", Float(due))]),
          )
      }
      let kept = if was_there {
        Some(iskm_plant(driver, "avg", Application(name="own")))
      } else {
        None
      }
      let approve = async fn() -> MigrationDiff raise Error {
        let diff = engine.generate_migration_diff(
          btv_bills(driver, averaged=true),
        )
        let asked = diff.required_decisions
          .iter()
          .any(d => d is UnclaimedComputationState(..))
        assert_eq(asked, was_there)
        approve_migration_diff(
          diff,
          exec_test_build_decisions(diff, unclaimed=Keep),
        )
      }
      let migrate = async fn(fault : MigrationFaultInjector?) -> String {
        try {
          let approved_diff = Some(approve())
          let _ = engine.migrate(
            btv_bills(driver, averaged=true),
            options=MigrationOptions::new(
              approved_diff~,
              batch_size=Some(1),
              fault_injector=fault,
            ),
          )
          "ok"
        } catch {
          err => btv_error(err)
        }
      }
      let fault = MigrationFaultInjector::at_point(AfterComputationApplied)
      assert_eq(migrate(Some(fault)), "stopped")
      assert_eq(
        btv_attach(btv_bills(driver)),
        if was_there {
          "unfinished, changed what the computation 'avg' keeps"
        } else {
          "Some(Exact)"
        },
      )
      assert_eq(migrate(None), "ok")
      let mean = btv_bills(driver, averaged=true).get_global_value("mean")
      assert_eq(mean, Some(Float(3.0)))
      if kept is Some(key) {
        let rows = driver.query(
          "SELECT \"value_text\" FROM \"_RealDictionary_\" WHERE \"key\" = \{driver.dialect().placeholder(1)}",
          [Text(key)],
        )
        assert_eq(rows.map(row => btr_text(row.get_at(0))), ["x"])
      }
    })
  }
}
