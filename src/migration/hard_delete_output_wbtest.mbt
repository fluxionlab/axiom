// A rebuilt computation whose target has `_isDeleted_` decides whether the rows
// it is on exist. A value it gives there deletes the row, as at run time, and
// the migration deletes the rows that were approved, all of them and no others.
//
// Every scenario runs on SQLite and on PostgreSQL, asked for in one transaction
// and in short ones.

///|
/// `Out` with the rows `a`, `x1` and `y1`, filled by the first version of `w`.
async fn hdo_install(
  engine : MigrationEngine,
  driver : &@driver.DatabaseDriver,
  target : Array[String],
) -> Unit raise Error {
  let first = target
    .filter(column => column != "_isDeleted_")
    .map(column => (column, @driver.SqlValue::Text("first")))
  let ctrl = rwa_controller(driver, "1", target, _ => {
    if first.is_empty() {
      Skip
    } else {
      RecordPatch(Map::from_array(first))
    }
  })
  let _ = engine.setup(ctrl, options=SetupMigrationOptions::install())
  for id in ["a", "x1", "y1"] {
    hdo_add(ctrl, id)
  }
}

///|
async fn hdo_add(ctrl : @runtime.Controller, id : String) -> Unit raise Error {
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Out",
      Map([
        ("id", @driver.SqlValue::Text(id)),
        ("fact", @driver.SqlValue::Text("given")),
      ]),
    )
}

///|
/// What `w` returns for `host`: `_isDeleted_`, set for the hosts `doomed` says,
/// and `code`, when the target has it.
fn hdo_output(
  target : Array[String],
  doomed : (String) -> Bool,
) -> (String) -> @runtime.ComputationOutput {
  host => {
    let patch : Map[String, @driver.SqlValue] = Map([])
    for column in target {
      patch[column] = if column == "_isDeleted_" {
        Bool(doomed(host))
      } else {
        Text("second")
      }
    }
    RecordPatch(patch)
  }
}

///|
async fn hdo_ids(driver : &@driver.DatabaseDriver) -> Array[String] raise Error {
  driver
  .query("SELECT \"id\" FROM \"Out\" ORDER BY \"id\"", [])
  .map(fn(r) { r.get("id").bind(@driver.SqlValue::as_text).unwrap_or("") })
}

///|
/// The rows the diff asks to approve the deletion of.
fn hdo_asked(diff : MigrationDiff) -> Array[(String, Array[String])] {
  let out = []
  for requirement in diff.required_decisions {
    if requirement
      is MigrationDecisionRequirement::DestructiveScope(record_name~, ids~, ..) {
      out.push((record_name.unwrap_or("?"), sorted_strings(ids)))
    }
  }
  out
}

///|
/// Migrates with the decisions of `diff`, those on deletions only if
/// `deletions`; gives the error.
async fn hdo_migrate(
  engine : MigrationEngine,
  ctrl : @runtime.Controller,
  diff : MigrationDiff,
  batch_size : Int32?,
  deletions : Bool,
) -> MigrationError? {
  let decisions = sm_test_build_decisions(diff).filter(decision => {
    deletions || !(decision is MigrationDecision::DestructiveScope(..))
  })
  try {
    let _ = engine.migrate(
      ctrl,
      options=MigrationOptions::new(
        approved_diff=Some(approve_migration_diff(diff, decisions)),
        batch_size~,
      ),
    )
    None
  } catch {
    err => Some(err)
  }
}

///|
let hdo_targets : Array[Array[String]] = [
  ["_isDeleted_"],
  ["_isDeleted_", "code"],
  ["size", "_isDeleted_", "code"],
]

///|
async test "a rebuild that gives _isDeleted_ asks for the rows it deletes, and deletes them once approved" {
  let wrong : Array[String] = []
  for target in hdo_targets {
    for batch_size in rwa_batch_sizes {
      iskm_on_both("hdo_approved", async fn(driver) {
        let label = target.join("+")
        let engine = MigrationEngine::new()
        hdo_install(engine, driver, target)
        let before = rwa_rows(driver, "Out")
        let ctrl = rwa_controller(
          driver,
          "2",
          target,
          hdo_output(target, host => host != "a"),
        )
        let diff = engine.generate_migration_diff(ctrl)
        let asked = hdo_asked(diff)
        if asked != [("Out", ["x1", "y1"])] {
          wrong.push("\{label}: asked for \{@debug.to_string(asked)}")
        }
        let unapproved = hdo_migrate(engine, ctrl, diff, batch_size, false)
        if !(unapproved is Some(DestructiveComputedOutput(..))) ||
          rwa_rows(driver, "Out") != before {
          wrong.push(
            "\{label}: not approved, but \{@debug.to_string(unapproved)}, rows left \{hdo_ids(driver).join(",")}",
          )
          return
        }
        let approved = hdo_migrate(engine, ctrl, diff, batch_size, true)
        let left = hdo_ids(driver)
        if !(approved is None) || left != ["a"] {
          wrong.push(
            "\{label}: approved, but \{@debug.to_string(approved)}, rows left \{left.join(",")}",
          )
          return
        }
        let row = driver.query("SELECT * FROM \"Out\"", [])[0]
        for column in target {
          if column != "_isDeleted_" {
            assert_eq(row.get(column), Some(Text("second")))
          }
        }
      })
    }
  }
  assert_eq(wrong, [])
}

///|
async test "a rebuild that would delete a row nobody approved deletes nothing" {
  let wrong : Array[String] = []
  for target in hdo_targets {
    for batch_size in rwa_batch_sizes {
      // The row appears after the approval, or is deleted only by the run that
      // counts: the diff and the check of the approval each run `w` once more.
      for late in [false, true] {
        iskm_on_both("hdo_extra", async fn(driver) {
          let label = "\{target.join("+")}, late \{late}"
          let engine = MigrationEngine::new()
          hdo_install(engine, driver, target)
          let runs = Ref(0)
          let output = hdo_output(target, host => {
            if host == "y1" {
              runs.val += 1
              late && runs.val > 2
            } else {
              host != "a"
            }
          })
          let ctrl = rwa_controller(driver, "2", target, output)
          let diff = engine.generate_migration_diff(ctrl)
          if !late {
            // Written by the version that is installed.
            hdo_add(rwa_controller(driver, "1", target, _ => Skip), "x2")
          }
          let before = rwa_rows(driver, "Out")
          let outcome = hdo_migrate(engine, ctrl, diff, batch_size, true)
          // Named as executed and not approved, or as expected and not approved.
          let refused = match outcome {
            Some(DestructiveComputedOutput(unexpected_ids~, missing_ids~, ..)) =>
              [..unexpected_ids, ..missing_ids] ==
              [if late { "y1" } else { "x2" }]
            _ => false
          }
          if !refused || rwa_rows(driver, "Out") != before {
            wrong.push(
              "\{label}: \{@debug.to_string(outcome)}, rows left \{hdo_ids(driver).join(",")}",
            )
          }
        })
      }
    }
  }
  assert_eq(wrong, [])
}
