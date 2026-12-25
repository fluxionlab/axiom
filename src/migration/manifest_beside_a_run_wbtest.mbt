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
      (
        "an install, when the table of the manifest is gone",
        () => {
          let _ = driver.execute("DROP TABLE \"_MigrationManifest_\"", [])
          let _ = engine.setup(
            roc_controller(driver, "other"),
            options=SetupMigrationOptions::install(),
          )
        },
      ),
      (
        "an install by a controller, when the table of the manifest is gone",
        () => {
          let _ = driver.execute("DROP TABLE \"_MigrationManifest_\"", [])
          let ctrl = roc_controller(driver, "other")
          let hook = engine.as_setup_hook(
            options=SetupMigrationOptions::install(),
          )
          ctrl.register_setup_hook(hook)
          ctrl.setup_with_mode(Install) catch {
            _ => ()
          }
          if hook.last_error() is Some(told) {
            raise told
          }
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

///|
/// Whatever can be tried on a run that has stopped, each with what it is told.
async fn mbr_tries(
  driver : &@driver.DatabaseDriver,
  half : String,
) -> Array[(String, String)] raise Error {
  let engine = MigrationEngine::new()
  let next = roc_controller(driver, half)
  let tries = [
    ("discard", btv_discard(driver)),
    (
      "baseline",
      mbr_outcome(() => {
        let _ = engine.create_migration_baseline(next)
      }),
    ),
    (
      "install",
      mbr_outcome(() => {
        let _ = engine.setup(next, options=SetupMigrationOptions::install())
      }),
    ),
    ("migrate", btv_migrate(engine, next, batch_size=1)),
    (
      "generate a diff",
      mbr_outcome(() => {
        let _ = engine.generate_migration_diff(next)
      }),
    ),
    (
      "validate a diff",
      mbr_outcome(() => {
        let _ = engine.validate_approved_diff(next, None)
      }),
    ),
  ]
  for way in btv_ways {
    tries.push((@debug.to_string(way), btv_attach_by(way, next)))
  }
  tries
}

///|
/// Of the log: what an earlier version of the framework has not written into it.
let mbr_only_now : String = "\"op_key\" LIKE 'run:%' OR \"op_key\" LIKE 'changed:%' OR \"op_key\" LIKE 'filled:%' OR \"op_key\" LIKE 'recompute:plan:%'"

///|
async fn mbr_record(
  driver : &@driver.DatabaseDriver,
  model : String,
) -> Unit raise Error {
  let manifest = MigrationEngine::new().build_manifest(
    roc_controller(driver, model).schema,
  )
  with_migration_tx(driver, ReadCommitted, "test", async fn(tx) {
    save_migration_manifest_in_tx(tx, manifest, 1L)
  })
}

///|
async fn mbr_put_back(
  driver : &@driver.DatabaseDriver,
  table : String,
  columns : Array[String],
  rows : Array[@driver.SqlRow],
) -> Unit raise Error {
  let d = driver.dialect()
  let names = columns.map(c => "\"\{c}\"").join(", ")
  let places = columns.mapi((i, _) => d.placeholder(i + 1)).join(", ")
  for row in rows {
    let _ = driver.execute(
      "INSERT INTO \"\{table}\" (\{names}) VALUES (\{places})",
      columns.map(c => row.get(c).unwrap()),
    )
  }
}

///|
/// Such a run goes on when the manifest is again the one it began from, and keeps what
/// the application has written. The backup is from before all of that. An earlier version
/// records a manifest beside its run, and does not look for what it has not written into
/// the log: here that is taken out for as long as the version of now is asked, and put
/// back for the earlier one, which then does the same. With the earlier one itself it was
/// tried at `d54ba94d`; the card has what came of it.
async test "a run of an earlier framework under another manifest is finished the way that is told" {
  iskm_on_both("mbr_earlier", async fn(driver) {
    for half in ["adds", "changes"] {
      mbr_half(driver, half)
      let log = driver.query(
        "SELECT * FROM \"_MigrationOpLog_\" WHERE \{mbr_only_now}",
        [],
      )
      assert_true(log.length() > 0)
      let _ = driver.execute(
        "DELETE FROM \"_MigrationOpLog_\" WHERE \{mbr_only_now}",
        [],
      )
      mbr_record(driver, half)
      let has = "version \{roc_version(half)} of int 9"
      let _ = driver.execute(
        "INSERT INTO \"Aa\" (\"id\", \"n\", \"c\", \"added\") VALUES ('new', 9, '\{has}', '\{has}')",
        [],
      )
      let there = roc_all(driver)
      for one in mbr_tries(driver, half) {
        let (way, told) = one
        if way is ("generate a diff" | "validate a diff") {
          continue
        }
        assert_true(
          told.contains(
            "With that version of the framework, first record the model the database had before the migration with `create_migration_baseline`, and then run the migration again",
          ) &&
          !told.contains("backup"),
          msg="\{half}, \{way}: \{told}",
        )
      }
      assert_eq((half, roc_all(driver)), (half, there))
      // One of the rows is not done, whatever the manifest says.
      assert_true(roc_wrong(driver, half).length() > 0, msg=half)
      mbr_put_back(
        driver,
        "_MigrationOpLog_",
        ["migration_id", "op_key", "completed_at"],
        log,
      )
      mbr_record(driver, "before")
      let next = roc_controller(driver, half)
      let finished = btv_migrate(MigrationEngine::new(), next, batch_size=1)
      assert_eq((half, finished), (half, "ok"))
      assert_eq((half, roc_wrong(driver, half)), (half, []))
      let ids = driver
        .query("SELECT \"id\" FROM \"Aa\" ORDER BY \"id\"", [])
        .map(row => btr_text(row.get("id")))
      assert_eq((half, ids), (half, ["a0", "a1", "new"]))
      assert_eq((half, btv_attach(next)), (half, "Some(Exact)"))
    }
  })
}

///|
async test "a manifest that is gone beside a run that has changed nothing is made again the way that is told" {
  iskm_on_both("mbr_gone_early", async fn(driver) {
    for whole_table in [false, true] {
      mbr_half(driver, "adds")
      let hash = load_migration_manifest(driver).unwrap().model_hash
      let _ = driver.execute(
        if whole_table {
          "DROP TABLE \"_MigrationManifest_\""
        } else {
          "DELETE FROM \"_MigrationManifest_\""
        },
        [],
      )
      let engine = MigrationEngine::new()
      let baseline = async fn(model : String) {
        mbr_outcome(() => {
          let _ = engine.create_migration_baseline(
            roc_controller(driver, model),
          )
        })
      }
      let told = baseline("adds")
      assert_true(
        told.contains(
          "discard it with `discard_unfinished_migration_run`, record the model the database had before it, '\{hash}', with `create_migration_baseline`, and migrate again",
        ),
        msg=told,
      )
      assert_eq(btv_discard(driver), "true")
      assert_eq(baseline("before"), "ok")
      assert_eq(
        load_migration_manifest(driver).map(m => m.model_hash),
        Some(hash),
      )
      let next = roc_controller(driver, "adds")
      assert_eq(btv_migrate(engine, next, batch_size=1), "ok")
      assert_eq(roc_wrong(driver, "adds"), [])
    }
  })
}

///|
async test "a manifest that is gone beside a run that has changed values is told the same by all" {
  iskm_on_both("mbr_gone", async fn(driver) {
    for whole_table in [false, true] {
      mbr_half(driver, "changes")
      let kept = driver.query("SELECT * FROM \"_MigrationManifest_\"", [])[0]
      let hash = load_migration_manifest(driver).unwrap().model_hash
      let _ = driver.execute(
        if whole_table {
          "DROP TABLE \"_MigrationManifest_\""
        } else {
          "DELETE FROM \"_MigrationManifest_\""
        },
        [],
      )
      for one in mbr_tries(driver, "changes") {
        let (way, told) = one
        assert_true(
          told.contains(
            "There are two ways out: restore the backup made before it; or write the row that `_MigrationManifest_` had, which is of the model '\{hash}', back as it was",
          ),
          msg="table \{whole_table}, \{way}: \{told}",
        )
      }
      ensure_migration_manifest_table(driver)
      mbr_put_back(
        driver,
        "_MigrationManifest_",
        [
          "key", "model_hash", "generator_version", "manifest_json", "updated_at",
        ],
        [kept],
      )
      let next = roc_controller(driver, "changes")
      let finished = btv_migrate(MigrationEngine::new(), next, batch_size=1)
      assert_eq(finished, "ok")
      assert_eq(roc_wrong(driver, "changes"), [])
    }
  })
}
