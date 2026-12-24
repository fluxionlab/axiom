// Who writes a manifest beside a migration that has not finished. On SQLite and on
// PostgreSQL.

///|
/// `roc_controller` with everything the migration `half` has made in the database
/// and one row of two filled.
async fn mbr_half(driver : &@driver.DatabaseDriver) -> Unit raise Error {
  if driver.dialect() is Postgres {
    rrk_empty(driver)
  } else {
    for table in introspect_database_catalog(driver).tables.keys() {
      let _ = driver.execute("DROP TABLE \"\{table}\"", [])
    }
  }
  roc_install(driver, Some("adds"))
}

///|
async fn mbr_outcome(f : async () -> Unit) -> String {
  try {
    f()
    "ok"
  } catch {
    MigrationError::UnfinishedMigration(message~, ..) =>
      "unfinished: \{message}"
    err => @debug.to_string(err)
  }
}

///|
async test "nobody but the migration writes a manifest while it has not finished" {
  iskm_on_both("mbr_refused", async fn(driver) {
    let engine = MigrationEngine::new()
    let ways : Array[(String, async () -> Unit)] = [
      (
        "the baseline of the new model",
        () => {
          let _ = engine.create_migration_baseline(
            roc_controller(driver, "adds"),
          )
        },
      ),
      (
        "the baseline of the model that is there",
        () => {
          let _ = engine.create_migration_baseline(
            roc_controller(driver, "before"),
          )
        },
      ),
      (
        "save_migration_manifest",
        () => {
          save_migration_manifest(
            driver,
            engine.build_manifest(roc_controller(driver, "other").schema),
            1L,
          )
        },
      ),
      (
        "an install, when the manifest is gone",
        () => {
          let _ = driver.execute("DELETE FROM \"_MigrationManifest_\"", [])
          let _ = engine.setup(
            roc_controller(driver, "other"),
            options=SetupMigrationOptions::install(),
          )
        },
      ),
    ]
    for one in ways {
      let (way, f) = one
      mbr_half(driver)
      let there = roc_all(driver)
      let outcome = mbr_outcome(f)
      assert_true(
        outcome.has_prefix(
          "unfinished: Cannot write down which model the database has",
        ) &&
        outcome.contains("discard_unfinished_migration_run"),
        msg="\{way}: \{outcome}",
      )
      if way.has_prefix("an install") {
        assert_false(
          introspect_database_catalog(driver).tables["Aa"].columns.contains(
            "more",
          ),
          msg=way,
        )
        assert_true(load_migration_manifest(driver) is None, msg=way)
        continue
      }
      assert_eq((way, roc_all(driver)), (way, there))
      // It goes on as if nobody had been there, and then a baseline is taken.
      let next = roc_controller(driver, "adds")
      assert_eq((way, btv_migrate(engine, next, batch_size=1)), (way, "ok"))
      assert_eq((way, roc_wrong(driver, "adds")), (way, []))
      let after = mbr_outcome(() => {
        let _ = engine.create_migration_baseline(next)
      })
      assert_eq((way, after), (way, "ok"))
    }
  })
}

///|
/// An earlier version of the framework took a baseline all the same, and there is
/// SQL. What the application of that manifest has written is not the migration's to
/// clear.
async test "a run whose manifest somebody else has written is over, and clears nothing" {
  iskm_on_both("mbr_over", async fn(driver) {
    for model in ["adds", "other"] {
      for from_before in [true, false] {
        if model == "other" && !from_before {
          // Such a run does not say which model it began from.
          continue
        }
        for last in ["migrate", "discard"] {
          let here = "\{model}, \{last}, it says from where: \{from_before}"
          mbr_half(driver)
          if !from_before {
            let _ = driver.execute(
              "DELETE FROM \"_MigrationOpLog_\" WHERE \"op_key\" LIKE 'run:from-the-model:%'",
              [],
            )
          }
          let ctrl = roc_controller(driver, model)
          let manifest = MigrationEngine::new().build_manifest(ctrl.schema)
          with_migration_tx(driver, ReadCommitted, "test", async fn(tx) {
            save_migration_manifest_in_tx(tx, manifest, 1L)
          })
          let _ = driver.execute(
            "UPDATE \"Aa\" SET \"added\" = 'written by the application' WHERE \"id\" = 'a1'",
            [],
          )
          let there = roc_all(driver)
          let old = btv_attach(roc_controller(driver, "before"))
          assert_eq((here, old), (here, "another model"))
          assert_eq((here, btv_attach(ctrl)), (here, "Some(Exact)"))
          assert_eq((here, roc_all(driver)), (here, there))
          if last == "migrate" {
            let again = btv_migrate(
              MigrationEngine::new(),
              roc_controller(driver, "adds"),
              batch_size=1,
            )
            assert_true(again != "ok", msg=here)
            if model == "adds" {
              assert_true(
                again.has_prefix("MigrationRunConflict") &&
                again.contains("discard_unfinished_migration_run"),
                msg="\{here}: \{again}",
              )
            }
            assert_eq((here, roc_all(driver)), (here, there))
          }
          assert_eq((here, btv_discard(driver)), (here, "true"))
          let rows = (all : Array[String]) => {
            all.filter(row => {
              row.has_prefix("Aa:") || row.has_prefix("_MigrationManifest_")
            })
          }
          assert_eq((here, rows(roc_all(driver))), (here, rows(there)))
          assert_true(load_unfinished_migration_run(driver) is None, msg=here)
          assert_eq((here, btv_attach(ctrl)), (here, "Some(Exact)"))
        }
      }
    }
  })
}
