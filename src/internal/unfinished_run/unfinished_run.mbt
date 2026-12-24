// What the version of an application that was there before a migration has to know
// of the run when it starts and the run has not finished. The package migration
// writes the run and its log. The runtime asks here as well, as a controller can be
// set up without that package.

///|
pub let run_state_table_name : String = "_MigrationRunState_"

///|
pub let op_log_table_name : String = "_MigrationOpLog_"

///|
/// In the log of every run whose steps say what they have changed.
pub let changes_logged_op_key : String = "run:says-what-it-has-changed"

///|
/// The version before has attached since the run last began: rows may be new, or
/// other than they were when a batch read them. The run starts over then.
pub let attached_op_key : String = "run:the-version-before-has-attached"

///|
/// What follows is what has changed, as an error says it.
pub let changed_op_prefix : String = "changed:"

///|
/// A run that has changed what the version before it reads or writes.
pub(all) struct ChangedByRun {
  migration_id : String
  target_model_hash : String
  phase : String
  status : String
  changed : Array[String]
}

///|
/// Whether a run has done something by a version of the framework that does not
/// write down what its steps change. That version logged every step but those that
/// compute, which leave a checkpoint or the phase: with nothing of these the run
/// had stopped before it did anything.
pub fn begun_without_saying(
  op_keys : Array[String],
  has_checkpoint~ : Bool,
  phase~ : String,
) -> Bool {
  !op_keys.contains(changes_logged_op_key) &&
  (
    has_checkpoint ||
    !(phase is ("pending" | "schema-applied")) ||
    op_keys.iter().any(key => key != attached_op_key)
  )
}

///|
/// What an unfinished run has changed of what the version before it reads or
/// writes, by the keys in its log. Tables and columns it has added are none of
/// that, and neither are the values in them.
pub fn changed_by(
  op_keys : Array[String],
  has_checkpoint~ : Bool,
  phase~ : String,
) -> Array[String] {
  let out = op_keys.filter_map(key => {
    key.strip_prefix(changed_op_prefix).map(what => what.to_owned())
  })
  if begun_without_saying(op_keys, has_checkpoint~, phase~) {
    out.push(
      "what an earlier version of the framework, which has begun it, has not written down",
    )
  }
  out
}

///|
/// `refused` is what cannot be done.
pub fn ChangedByRun::message(self : ChangedByRun, refused : String) -> String {
  "\{refused}: the unfinished migration '\{self.migration_id}' to the model '\{self.target_model_hash}' (phase \{self.phase}, status \{self.status}) has already changed \{self.changed.join("; ")}. The version before it would read or write wrong values. Finish the migration by running it again with the version of the framework that began it, or restore the backup made before it."
}

///|
priv struct Found {
  run : ChangedByRun
  updated_at : Int64
}

///|
/// With `lock` until the transaction ends: a step of the run that is on its way is
/// waited for, and what it has logged is seen.
async fn find_unfinished(
  dialect : @driver.Dialect,
  lock~ : Bool,
  query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow] raise @driver.DriverError,
) -> Found? raise @driver.DriverError {
  let runs = dialect.quote_identifier(run_state_table_name)
  // Every column: a table made by an earlier version has no checkpoints.
  let lock = if lock && dialect is Postgres { " FOR UPDATE" } else { "" }
  let rows = query(
    "SELECT * FROM \{runs} WHERE \"status\" <> \{dialect.placeholder(1)} ORDER BY \"updated_at\" DESC, \"id\" DESC LIMIT 1\{lock}",
    [Text("succeeded")],
  )
  guard rows is [row, ..] else { return None }
  let text = (column : String) => {
    row.get(column).bind(@driver.SqlValue::as_text).unwrap_or("")
  }
  // Then the database is of the new version, and only the last mark is missing.
  if text("phase") is ("manifest-written" | "succeeded") {
    return None
  }
  let log = dialect.quote_identifier(op_log_table_name)
  let op_keys = query(
    "SELECT \"op_key\" FROM \{log} WHERE \"migration_id\" = \{dialect.placeholder(1)} ORDER BY \"op_key\"",
    [Text(text("id"))],
  ).filter_map(row => row.get_at(0).bind(@driver.SqlValue::as_text))
  Some({
    run: {
      migration_id: text("id"),
      target_model_hash: text("target_model_hash"),
      phase: text("phase"),
      status: text("status"),
      changed: changed_by(
        op_keys,
        has_checkpoint=row.get("checkpoint_json") is Some(Text(_)),
        phase=text("phase"),
      ),
    },
    updated_at: match row.get("updated_at") {
      Some(Int(at)) => at
      _ => 0L
    },
  })
}

///|
/// Whether the tables of runs are there: both are made together.
async fn runs_are_kept(
  driver : &@driver.DatabaseDriver,
) -> Bool raise @driver.DriverError {
  let names = "('\{run_state_table_name}', '\{op_log_table_name}')"
  driver
  .query(
    match driver.dialect() {
      Sqlite =>
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name IN \{names}"
      Postgres =>
        "SELECT table_name FROM information_schema.tables WHERE table_schema = 'public' AND table_name IN \{names}"
    },
    [],
  )
  .length() ==
  2
}

///|
/// Asked when the version before a migration starts on a database whose migration
/// has not finished. `Some`: the run has changed what that version reads or
/// writes, and it must not start; the manifest still is the one of that version,
/// and says nothing of it. Otherwise the version goes on, and the run is told, so
/// that it starts over when it is run again: it cannot tell which rows are other
/// rows by then. If it is running, its next step finds out.
///
/// A database without an unfinished run is only read.
pub async fn attach_version_before(
  driver : &@driver.DatabaseDriver,
) -> ChangedByRun? {
  guard runs_are_kept(driver) &&
    find_unfinished(driver.dialect(), lock=false, (sql, params) => {
      driver.query(sql, params)
    })
    is Some(found) else {
    return None
  }
  if !found.run.changed.is_empty() {
    return Some(found.run)
  }
  // Each statement is to see what was committed before the lock was given.
  @driver.with_transaction(
    @kernel.Cap::mint(),
    driver,
    isolation=ReadCommitted,
    async fn(tx) {
      let dialect = tx.dialect()
      guard find_unfinished(dialect, lock=true, (sql, params) => {
          tx.query(sql, params)
        })
        is Some(found) else {
        return None
      }
      if !found.run.changed.is_empty() {
        return Some(found.run)
      }
      let log = dialect.quote_identifier(op_log_table_name)
      // It has changed nothing until here, whoever has begun it.
      for key in [changes_logged_op_key, attached_op_key] {
        let _ = tx.execute(
          "INSERT INTO \{log} (\"migration_id\", \"op_key\", \"completed_at\") VALUES (\{dialect.placeholder(1)}, \{dialect.placeholder(2)}, \{dialect.placeholder(3)}) ON CONFLICT (\"migration_id\", \"op_key\") DO NOTHING",
          [Text(found.run.migration_id), Text(key), Int(found.updated_at)],
        )
      }
      let runs = dialect.quote_identifier(run_state_table_name)
      let _ = tx.execute(
        "UPDATE \{runs} SET \"updated_at\" = \"updated_at\" + 1 WHERE \"id\" = \{dialect.placeholder(1)}",
        [Text(found.run.migration_id)],
      )
      None
    },
  )
}
