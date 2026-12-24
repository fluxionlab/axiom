// Whoever changes the database by the state of a run does it here: a step of the
// migration, the one that goes on with it, begins or finishes it, and the one that
// discards it. Each locks the run in its own transaction, reads it again with its
// log and the manifest, and only then decides; what it has read before may have
// changed. `@unfinished_run.attach_version_before` does the same for a version of
// the application that starts, with `@unfinished_run.lock_run` as well.

///|
/// The run a migration works on, as the last transaction of it has left it. No
/// other may change it: the version before can attach meanwhile, and once the
/// lock of the migration has expired somebody can discard it or go on with it.
priv struct RunOwnership {
  driver : &@driver.DatabaseDriver
  lock : MigrationLockGuard?
  mut run : MigrationRunState
  /// Of the model the database has: that of the manifest, until the run switches it.
  mut model_hash : String
}

///|
fn RunOwnership::conflict(
  self : RunOwnership,
  message : String,
) -> MigrationError {
  run_conflict(self.run, message)
}

///|
fn run_conflict(run : MigrationRunState, message : String) -> MigrationError {
  MigrationRunConflict(
    active_run_id=run.id,
    active_target_model_hash=run.target_model_hash,
    active_phase=run.phase.as_str(),
    requested_target_model_hash=run.target_model_hash,
    message~,
  )
}

///|
/// `@unfinished_run.lock_run`. On PostgreSQL a strict transaction fails when the
/// run was changed while it waited for it, and so does this.
async fn lock_run_in_tx(
  tx : &@driver.TransactionConn,
  run : MigrationRunState,
) -> @unfinished_run.LockedRun? raise MigrationError {
  @unfinished_run.lock_run(tx, id=run.id) catch {
    RetryableConflict(sqlstate=Some("40001"), ..) =>
      raise run_conflict(
        run,
        "Somebody else changed the migration '\{run.id}' at this moment: the version before attached, or another went on with it or discarded it. Run it again",
      )
    err => raise MigrationError::Driver(err)
  }
}

///|
/// The run, locked until the transaction ends, if it still is there, is not
/// finished, and the lock of the migration and the manifest are as they were.
async fn RunOwnership::lock_in_tx(
  self : RunOwnership,
  tx : &@driver.TransactionConn,
) -> @unfinished_run.LockedRun raise MigrationError {
  let run = lock_run_in_tx(tx, self.run)
  if self.lock is Some(lock) {
    lock.require_held_in_tx(tx)
  }
  guard run is Some(run) else {
    raise self.conflict(
      "The migration '\{self.run.id}' was discarded while it ran. Generate the diff and run it again",
    )
  }
  if run.status == MigrationRunStatus::Succeeded.as_str() {
    raise self.conflict(
      "The migration '\{self.run.id}' was finished elsewhere while it ran here. The database has the new model",
    )
  }
  if run.model_hash != Some(self.model_hash) {
    raise self.conflict(
      "The database got another model while the migration '\{self.run.id}' ran: it had '\{self.model_hash}', and has '\{run.model_hash.unwrap_or("none")}'. Generate the diff and run it again",
    )
  }
  run
}

///|
/// Runs `body` in the transaction that `transact` makes. It begins with this: the
/// run has to be as the last transaction here has left it.
async fn[T] RunOwnership::in_transaction(
  self : RunOwnership,
  transact : async (async (&@driver.TransactionConn) -> T) -> T,
  body : async (&@driver.TransactionConn, @unfinished_run.LockedRun) -> T,
) -> T {
  let mut left = None
  let result = transact(async fn(tx) {
    let run = self.lock_in_tx(tx)
    if run.is_attached() {
      raise self.conflict(
        "The version before attached to the database while the migration '\{self.run.id}' ran, and may have written rows that the migration had done with. Stop it, and run the migration again: it computes everything anew",
      )
    }
    if run.updated_at != self.run.updated_at {
      raise self.conflict(
        "The migration '\{self.run.id}' was gone on with elsewhere while it ran here. Leave it to the other one, or run it again when that has stopped",
      )
    }
    let result = body(tx, run)
    left = self.read_in_tx(tx)
    result
  })
  if left is Some(run) {
    self.run = run
  }
  result
}

///|
async fn RunOwnership::read_in_tx(
  self : RunOwnership,
  tx : &@driver.TransactionConn,
) -> MigrationRunState? raise MigrationError {
  let d = tx.dialect()
  let runs = d.quote_identifier(migration_run_state_table_name)
  let rows = tx.query(
    "SELECT * FROM \{runs} WHERE \"id\" = \{d.placeholder(1)}",
    [Text(self.run.id)],
  ) catch {
    err => raise MigrationError::Driver(err)
  }
  rows.get(0).map(decode_run_state_row)
}

///|
/// A transaction of its own. What it reads was committed before it had the run.
async fn[T] RunOwnership::step(
  self : RunOwnership,
  phase_label : String,
  body : async (&@driver.TransactionConn, @unfinished_run.LockedRun) -> T,
) -> T raise MigrationError {
  self.in_transaction(
    async fn(f) {
      with_migration_tx(self.driver, ReadCommitted, phase_label, f)
    },
    body,
  ) catch {
    err => raise normalize_migration_error(err, phase_label)
  }
}

///|
/// Takes over the unfinished run `run`: from here on, whoever worked on it before
/// finds that it is no longer theirs. It goes back to the beginning if the version
/// before has attached since. One that an earlier version of the framework began
/// is refused, as it does not say which tables it has converted, unless only the
/// last mark is missing.
async fn claim_unfinished_run(
  driver : &@driver.DatabaseDriver,
  lock : MigrationLockGuard?,
  run : MigrationRunState,
  model_hash : String,
) -> RunOwnership raise MigrationError {
  let own : RunOwnership = { driver, lock, run, model_hash, }
  with_migration_tx(driver, ReadCommitted, "pre-run", async fn(tx) -> Unit {
    let found = own.lock_in_tx(tx)
    if found.is_superseded() {
      raise own.conflict(
        "The database has got another manifest since the migration '\{run.id}' began, and not from the migration, which has not finished: it does not go on. Discard it with `discard_unfinished_migration_run`, which leaves what is there as it is",
      )
    }
    let changed = found.changed()
    if found.phase != ManifestWritten.as_str() &&
      found.has_begun_without_saying() {
      raise changed_by_run_error(changed, "Cannot go on")
    }
    if found.is_attached() {
      start_over_in_tx(
        tx,
        run.id,
        found.op_keys,
        changed=!changed.changed.is_empty(),
      )
      let d = tx.dialect()
      let log = d.quote_identifier(migration_op_log_table_name)
      let _ = tx.execute(
        "DELETE FROM \{log} WHERE \"migration_id\" = \{d.placeholder(1)} AND \"op_key\" = \{d.placeholder(2)}",
        [Text(run.id), Text(@unfinished_run.attached_op_key)],
      )
    }
    @unfinished_run.touch_run(tx, run.id)
    if own.read_in_tx(tx) is Some(run) {
      own.run = run
    }
  })
  own
}

///|
/// Records why the migration failed, if the run is still the one that failed. That
/// the version before has attached does not matter to it.
async fn RunOwnership::record_failure(
  self : RunOwnership,
  updated_at : Int64,
  message : String,
) -> Unit raise MigrationError {
  with_migration_tx(self.driver, ReadCommitted, "failed", async fn(tx) -> Unit {
    let run = self.lock_in_tx(tx)
    if run.is_attached() || run.updated_at == self.run.updated_at {
      finish_migration_run_in_tx(
        tx,
        self.run.id,
        Failed,
        updated_at,
        error_message=Some(message),
      )
    }
  })
}

///|
/// The last mark, when the manifest has been switched.
async fn RunOwnership::succeed(
  self : RunOwnership,
  updated_at : Int64,
) -> Unit raise MigrationError {
  self.step("manifest-written", async fn(tx, run) -> Unit {
    finish_migration_run_in_tx(tx, run.id, Succeeded, updated_at)
  })
}
