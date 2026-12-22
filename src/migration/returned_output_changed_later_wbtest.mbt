// What a rebuilt computation returned is settled when it is returned, and the
// decisions a migration runs with are those it checked. The application may
// keep the maps and the arrays it handed over and change them while the
// migration is still running: the columns that are asked about, the rows that
// are deleted and the values that are written are those of what was handed
// over.
//
// A returned patch is changed by the driver of the test, right before the
// first statement that runs after the return, so that no case depends on
// timing. Every case runs on SQLite and on PostgreSQL, in one transaction and
// in short ones.

///|
/// A change the application makes at the next statement, once.
priv struct MclLater {
  mut change : (() -> Unit)?
}

///|
fn MclLater::fire(self : MclLater) -> Unit {
  if self.change is Some(change) {
    self.change = None
    change()
  }
}

///|
priv struct MclTx {
  inner : &@driver.TransactionConn
  later : MclLater
}

///|
impl @driver.TransactionConn for MclTx with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for MclTx with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for MclTx with fn query(self, sql, params) {
  self.later.fire()
  self.inner.query(sql, params)
}

///|
impl @driver.TransactionConn for MclTx with fn execute(self, sql, params) {
  self.later.fire()
  self.inner.execute(sql, params)
}

///|
impl @driver.TransactionConn for MclTx with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for MclTx with fn release_savepoint(self, name) {
  self.inner.release_savepoint(name)
}

///|
impl @driver.TransactionConn for MclTx with fn rollback_to_savepoint(self, name) {
  self.inner.rollback_to_savepoint(name)
}

///|
priv struct MclDriver {
  inner : &@driver.DatabaseDriver
  later : MclLater
}

///|
impl @driver.DatabaseDriver for MclDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for MclDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for MclDriver with fn query(self, sql, params) {
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for MclDriver with fn execute(self, sql, params) {
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for MclDriver with fn begin_transaction(
  self,
  isolation,
) {
  let tx : MclTx = {
    inner: self.inner.begin_transaction(isolation),
    later: self.later,
  }
  tx
}

///|
impl @driver.DatabaseDriver for MclDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for MclDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for MclDriver with fn close(self) {
  self.inner.close()
}

///|
impl @driver.DatabaseDriver for MclDriver with fn try_acquire_advisory_lock(
  self,
  key,
) {
  self.inner.try_acquire_advisory_lock(key)
}

///|
/// `w` of version 2 returns a patch of its own column `code`; at the next
/// statement the application sets `column` in it. Gives the outcome and the
/// rows.
async fn mcl_patch_run(
  inner : &@driver.DatabaseDriver,
  column : String,
  value : @driver.SqlValue,
  batch_size : Int32?,
) -> String raise Error {
  let engine = MigrationEngine::new()
  let later : MclLater = { change: None, }
  let driver : MclDriver = { inner, later, }
  hdo_install(engine, driver, ["code"])
  let changes : Ref[Int32] = { val: 0, }
  let ctrl = rwa_controller(driver, "2", ["code"], _ => {
    let patch : Map[String, @driver.SqlValue] = Map([
      ("code", @driver.SqlValue::Text("returned")),
    ])
    later.change = Some(() => {
      changes.val += 1
      patch[column] = value
    })
    RecordPatch(patch)
  })
  let diff = engine.generate_migration_diff(ctrl)
  let outcome = match hdo_migrate(engine, ctrl, diff, batch_size, true) {
    Some(err) => @debug.to_string(err)
    None => "migrated"
  }
  let changed = if changes.val > 0 { "" } else { "NOT CHANGED " }
  let rows = inner
    .query("SELECT \"id\", \"fact\", \"code\" FROM \"Out\" ORDER BY \"id\"", [])
    .map(r => {
      ["id", "fact", "code"]
      .map(c => r.get(c).bind(@driver.SqlValue::as_text).unwrap_or("-"))
      .join("/")
    })
  changed + outcome + ": " + rows.join(" ")
}

///|
async test "columns added to a patch after a rebuilt computation returned it are not written" {
  let wrong : Array[String] = []
  for
    given in [
      ("fact", @driver.SqlValue::Text("later")),
      ("_isDeleted_", @driver.SqlValue::Bool(true)),
    ] {
    let (column, value) = given
    for batch_size in rwa_batch_sizes {
      iskm_on_both("mcl_added", async fn(driver) {
        let actual = mcl_patch_run(driver, column, value, batch_size)
        if actual !=
          "migrated: a/given/returned x1/given/returned y1/given/returned" {
          wrong.push(
            "\{@debug.to_string(driver.dialect())}, \{column}, batch \{@debug.to_string(batch_size)}: \{actual}",
          )
        }
      })
    }
  }
  assert_eq(wrong.join("\n"), "")
}

///|
/// The rebuild deletes `x1`, which is approved. After the decisions were
/// checked, `w` returns the deletion of `y1` too, and the application adds
/// `y1` to the ids it had approved.
async test "a deletion added to the approved ones after they were checked is refused" {
  let wrong : Array[String] = []
  for batch_size in rwa_batch_sizes {
    iskm_on_both("mcl_approved", async fn(driver) {
      let target = ["_isDeleted_"]
      let engine = MigrationEngine::new()
      hdo_install(engine, driver, target)
      let checked : Ref[Bool] = { val: false, }
      let ctrl = rwa_controller(
        driver,
        "2",
        target,
        hdo_output(target, host => host == "x1" || (checked.val && host == "y1")),
      )
      let diff = engine.generate_migration_diff(ctrl)
      let decisions = sm_test_build_decisions(diff)
      let outcome = try {
        let _ = engine.migrate(
          ctrl,
          options=MigrationOptions::new(
            approved_diff=Some(approve_migration_diff(diff, decisions)),
            batch_size~,
            fault_injector=Some(
              MigrationFaultInjector::with_callback(point => {
                if point is AfterPending {
                  checked.val = true
                  for decision in decisions {
                    if decision is DestructiveScope(ids~, ..) {
                      ids.push("y1")
                    }
                  }
                }
                None
              }),
            ),
          ),
        )
        "migrated"
      } catch {
        DestructiveComputedOutput(unexpected_ids~, ..) =>
          "refused " + unexpected_ids.join(",")
        err => @debug.to_string(err)
      }
      let left = hdo_ids(driver)
      if outcome != "refused y1" || !left.contains("y1") {
        wrong.push(
          "\{@debug.to_string(driver.dialect())}, batch \{@debug.to_string(batch_size)}: \{outcome}, left \{left.join(",")}",
        )
      }
    })
  }
  assert_eq(wrong.join("\n"), "")
}
