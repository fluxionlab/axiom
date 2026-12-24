// Who writes a manifest beside a migration that has not finished. On SQLite and on
// PostgreSQL.

///|
/// The database of the model `before`, with a migration to `half` that has stopped
/// when one row of two was done.
async fn mbr_half(
  driver : &@driver.DatabaseDriver,
  half : String,
) -> Unit raise Error {
  if driver.dialect() is Postgres {
    rrk_empty(driver)
  } else {
    for table in introspect_database_catalog(driver).tables.keys() {
      let _ = driver.execute("DROP TABLE \"\{table}\"", [])
    }
  }
  roc_install(driver, Some(half))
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
      mbr_half(driver, "adds")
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
/// clear; and what the migration has not come to is not there, so that nobody may
/// be told that all is well before the run is discarded. That is refused as ever
/// when it has changed values that were there.
async test "a run whose manifest somebody else has written is over, and clears nothing" {
  iskm_on_both("mbr_over", async fn(driver) {
    for half in ["adds", "changes"] {
      for model in [half, "other"] {
        for from_before in [true, false] {
          if model == "other" && !from_before {
            // Such a run does not say which model it began from.
            continue
          }
          let here = "\{half}, then \{model}, it says from where: \{from_before}"
          mbr_half(driver, half)
          let has_changed = roc_all(driver)
            .iter()
            .any(row => row.contains("\"changed:"))
          assert_eq((here, has_changed), (here, half == "changes"))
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
          for way in btv_ways {
            let new = btv_attach_by(way, roc_controller(driver, model))
            assert_true(new.contains("another manifest"), msg="\{here}: \{new}")
          }
          let again = btv_migrate(
            MigrationEngine::new(),
            roc_controller(driver, half),
            batch_size=1,
          )
          assert_true(again != "ok", msg=here)
          if model == half {
            assert_true(
              again.has_prefix("MigrationRunConflict"),
              msg="\{here}: \{again}",
            )
          }
          assert_eq((here, roc_all(driver)), (here, there))
          let discarded = btv_discard(driver)
          if has_changed {
            assert_true(
              discarded.has_prefix("UnfinishedMigration") &&
              discarded.contains("another manifest"),
              msg="\{here}: \{discarded}",
            )
            assert_eq((here, roc_all(driver)), (here, there))
            continue
          }
          assert_eq((here, discarded), (here, "true"))
          let rows = (all : Array[String]) => {
            all.filter(row => {
              row.has_prefix("Aa:") || row.has_prefix("_MigrationManifest_")
            })
          }
          assert_eq((here, rows(roc_all(driver))), (here, rows(there)))
          assert_true(load_unfinished_migration_run(driver) is None, msg=here)
          let attached = btv_attach(ctrl)
          if model != half {
            // Its manifest is there, its column is not.
            assert_true(
              attached.has_prefix("SchemaSuperset") &&
              attached.contains("MissingColumn"),
              msg="\{here}: \{attached}",
            )
          } else {
            assert_eq((here, attached), (here, "Some(Exact)"))
            // What it had made is the model's by now, and in the way of nothing.
            let next = btv_migrate(
              MigrationEngine::new(),
              roc_controller(driver, "other"),
            )
            assert_eq((here, next), (here, "ok"))
          }
        }
      }
    }
  })
}
