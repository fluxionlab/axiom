///|
/// Until another transaction of this database waits for a lock.
async fn rwf_someone_waits(tx : &@driver.TransactionConn) -> Unit {
  for left = 2000 {
    let waiting = tx.query(
      "SELECT 1 FROM pg_locks l JOIN pg_stat_activity a ON a.pid = l.pid WHERE NOT l.granted AND a.datname = current_database()",
      [],
    )
    if !waiting.is_empty() {
      break
    }
    guard left > 0 else { fail("nobody waited for the run") }
    @async.sleep(5)
    continue left - 1
  }
}

///|
/// On PostgreSQL the transaction waits for the one that has the run. A strict one
/// then fails without having read it, and says what the others say; one that is
/// `ReadCommitted` reads the run as it is by then.
async test "a transaction that has waited for the run finds that it was changed" {
  let _ : Unit = @driver.with_isolated_pg_db("rwf_waited", async fn(pg) {
    let driver : &@driver.DatabaseDriver = pg
    roc_install(driver, None)
    let before = load_migration_manifest(driver).unwrap().model_hash
    let begun = begin_migration_run(driver, None, before, "later", "diff", 1L)
    let cases : Array[(@driver.IsolationLevel, String)] = [
      (Serializable, "changed the migration '\{begun.run.id}' at this moment"),
      (ReadCommitted, "was gone on with elsewhere"),
    ]
    for one in cases {
      let (isolation, says) = one
      let own = claim_unfinished_run(driver, None, begun.run, before)
      let has_it = Ref(false)
      let outcome = Ref("went on")
      @async.with_task_group(group => {
        group.spawn_bg(() => {
          @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(tx) {
            assert_true(@unfinished_run.lock_run(tx) is Some(_))
            @unfinished_run.touch_run(tx, own.run.id)
            has_it.val = true
            rwf_someone_waits(tx)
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
        outcome.val.has_prefix("MigrationRunConflict") &&
        outcome.val.contains(says),
        msg=outcome.val,
      )
    }
  })
}
