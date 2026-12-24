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
  if text.has_prefix("UnfinishedMigration") {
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
