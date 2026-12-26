// What the version of an application that was there before a migration has to know
// of the run when it starts and the run has not finished. The package migration
// writes the run and its log. The runtime asks here as well, as a controller can be
// set up without that package.

///|
pub let run_state_table_name : String = "_MigrationRunState_"

///|
pub let op_log_table_name : String = "_MigrationOpLog_"

///|
pub let manifest_table_name : String = "_MigrationManifest_"

///|
pub let current_manifest_key : String = "current"

///|
/// In the log of every run whose steps say what they have changed.
pub let changes_logged_op_key : String = "run:says-what-it-has-changed"

///|
/// In the log of a run from its beginning: what follows is the hash of the model
/// the database had then. Runs begun by an earlier version of the framework have
/// none.
pub let from_model_op_prefix : String = "run:from-the-model:"

///|
/// The version before has attached since the run last began: rows may be new, or
/// other than they were when a batch read them. The run starts over then.
pub let attached_op_key : String = "run:the-version-before-has-attached"

///|
/// What follows is what has changed, as an error says it.
pub let changed_op_prefix : String = "changed:"

///|
/// A run because of which a version of the application may not start: it has changed
/// what the version before it reads or writes, or it is superseded.
pub(all) struct ChangedByRun {
  migration_id : String
  target_model_hash : String
  phase : String
  status : String
  changed : Array[String]
  /// `LockedRun::is_superseded`.
  superseded : Bool
  /// The database has no manifest: the hash of the model it has to be of for the run
  /// to go on, or nothing where the run does not say.
  manifest_gone : String??
}

///|
let not_written_down : String = "what an earlier version of the framework, which has begun it, has not written down"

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
    out.push(not_written_down)
  }
  out
}

///|
/// `refused` is what cannot be done. Every way out it names is one that is open:
/// whoever tries it is not told to do what was refused before.
pub fn ChangedByRun::message(self : ChangedByRun, refused : String) -> String {
  let run = "the migration '\{self.migration_id}' to the model '\{self.target_model_hash}' (phase \{self.phase}, status \{self.status})"
  let changed = self.changed.join("; ")
  // Only that version knows what it has done, and goes on from there whatever the
  // manifest is.
  let with_what = if self.changed.contains(not_written_down) {
    " with the version of the framework that began it"
  } else {
    ""
  }
  if self.manifest_gone is Some(model) {
    let of_model = match model {
      Some(hash) => ", which is of the model '\{hash}',"
      None => ""
    }
    let before = match model {
      Some(hash) => ", '\{hash}',"
      None => ""
    }
    return if self.changed.is_empty() {
      "\{refused}: the manifest of the database is gone, and \{run} has not finished. It has changed nothing that was there: discard it with `discard_unfinished_migration_run`, record the model the database had before it\{before} with `create_migration_baseline`, and migrate again. The model it goes to is not to be recorded: what it adds is there and is empty. If an application of that model has written since, copy what it has put into the new columns before you discard: that empties them."
    } else {
      "\{refused}: the manifest of the database is gone, and \{run} has not finished and has already changed \{changed}. So it can neither go on nor be discarded, and no other manifest can be recorded. There are two ways out: restore the backup made before it; or write the row that `\{manifest_table_name}` had\{of_model} back as it was, from a copy of the database, and run the migration again\{with_what}."
    }
  }
  if self.superseded {
    let whose = "\{refused}: the database has got another manifest since \{run} began, and not from the migration, which has not finished"
    return if self.changed.contains(not_written_down) {
      "\{whose}. An earlier version of the framework has begun it, and has not written down what it changed: it cannot be discarded. With that version of the framework, first record the model the database had before the migration with `create_migration_baseline`, and then run the migration again: that finishes it and keeps what the application has written since. Under the manifest there is now, it would say that it is done and leave empty what it has not come to. In rows the application has written since, a column with a default or a generator may stay empty: fill those with SQL."
    } else if self.changed.is_empty() {
      "\{whose} and does not go on. What it adds may be empty in some rows. Discard it with `discard_unfinished_migration_run`, which leaves what is there as it is; then compute what is missing by a migration that gives the computations another version, and fill what has a default or a generator, which no migration does for a column that is there, with SQL."
    } else {
      "\{whose} and does not go on. Some of the values are of its model and some are not, as it was changing \{changed}: it cannot be discarded. Restore the backup made before it."
    }
  }
  "\{refused}: \{run} has not finished and has already changed \{changed}. The version before it would read or write wrong values. Finish the migration by running it again\{with_what}, or restore the backup made before it."
}

///|
/// A run as the transaction that has locked it reads it. Whatever changes the
/// database by the state of a run goes by this, and by nothing read before: until
/// that transaction ends nobody else changes the run, its log or the manifest.
pub struct LockedRun {
  row : @driver.SqlRow
  id : String
  target_model_hash : String
  phase : String
  status : String
  updated_at : Int64
  op_keys : Array[String]
  /// Of the model the database has, as its manifest says.
  model_hash : String?
}

///|
fn text_of(row : @driver.SqlRow, column : String) -> String {
  row.get(column).bind(@driver.SqlValue::as_text).unwrap_or("")
}

///|
/// Locks a run and reads it, its log and the manifest: the run `id`, or the last
/// that has not succeeded. A step of the run that is on its way is waited for.
///
/// To be the first statement of its transaction. One that is `ReadCommitted` then
/// sees what was committed before it was given the lock; one that is stricter
/// fails on PostgreSQL if the run was changed while it waited.
///
/// `has_manifest_table` says whether the table of the manifest is there, which it is
/// for whoever has made it.
pub async fn lock_run(
  tx : &@driver.TransactionConn,
  id? : String,
  has_manifest_table~ : Bool = true,
) -> LockedRun? raise @driver.DriverError {
  let d = tx.dialect()
  let (which, param) : (String, @driver.SqlValue) = match id {
    Some(id) => ("\"id\" = \{d.placeholder(1)}", Text(id))
    None => (unfinished_condition(d), Text("succeeded"))
  }
  // Every column: a table made by an earlier version has no checkpoints.
  let rows = tx.query(
    "SELECT * FROM \{d.quote_identifier(run_state_table_name)} WHERE \{which}\{if d is Postgres { " FOR UPDATE" } else { "" }}",
    [param],
  )
  guard rows is [row, ..] else { return None }
  let id = text_of(row, "id")
  Some({
    row,
    id,
    target_model_hash: text_of(row, "target_model_hash"),
    phase: text_of(row, "phase"),
    status: text_of(row, "status"),
    updated_at: match row.get("updated_at") {
      Some(Int(at)) => at
      _ => 0L
    },
    op_keys: tx
    .query(
      "SELECT \"op_key\" FROM \{d.quote_identifier(op_log_table_name)} WHERE \"migration_id\" = \{d.placeholder(1)} ORDER BY \"op_key\"",
      [Text(id)],
    )
    .filter_map(row => row.get_at(0).bind(@driver.SqlValue::as_text)),
    model_hash: if has_manifest_table {
      model_hash_there(d, (sql, params) => tx.query(sql, params))
    } else {
      None
    },
  })
}

///|
fn unfinished_condition(d : @driver.Dialect) -> String {
  "\"status\" <> \{d.placeholder(1)} ORDER BY \"updated_at\" DESC, \"id\" DESC LIMIT 1"
}

///|
/// The hash in the manifest of the database, which need not have the table of it.
pub async fn manifest_hash(
  driver : &@driver.DatabaseDriver,
) -> String? raise @driver.DriverError {
  let d = driver.dialect()
  let query = (sql, params) => driver.query(sql, params)
  if count_there(d, query, [manifest_table_name]) == 0 {
    return None
  }
  model_hash_there(d, query)
}

///|
/// The hash of the model the database has. Its manifest has to be there.
pub async fn model_hash_there(
  dialect : @driver.Dialect,
  query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow] raise @driver.DriverError,
) -> String? raise @driver.DriverError {
  let rows = query(
    "SELECT \"model_hash\" FROM \{dialect.quote_identifier(manifest_table_name)} WHERE \"key\" = \{dialect.placeholder(1)}",
    [Text(current_manifest_key)],
  )
  rows.get(0).bind(row => row.get_at(0)).bind(@driver.SqlValue::as_text)
}

///|
/// Whether the run has switched the manifest. Then the database is of the new
/// version, and at most the last mark is missing.
fn has_switched(phase : String) -> Bool {
  phase is ("manifest-written" | "succeeded")
}

///|
/// The model the database had when the run began, if the log says.
fn LockedRun::from_model(self : LockedRun) -> String? {
  self.op_keys
  .iter()
  .filter_map(key => key.strip_prefix(from_model_op_prefix))
  .head()
  .map(hash => hash.to_owned())
}

///|
/// Whether somebody else has given the database a manifest since the run began: it
/// is the one of the run, which has not switched it yet, or a third one. The run
/// is over then: what it has filled may be what the application has written since,
/// and is left alone. It may not have filled all, so nobody starts before it is
/// discarded; and if it has changed what was there, it is not.
pub fn LockedRun::is_superseded(self : LockedRun) -> Bool {
  guard self.model_hash is Some(there) && !has_switched(self.phase) else {
    return false
  }
  match self.from_model() {
    Some(from) => from != there
    None => there == self.target_model_hash
  }
}

///|
/// Whether the version before has attached since the run last began.
pub fn LockedRun::is_attached(self : LockedRun) -> Bool {
  self.op_keys.contains(attached_op_key)
}

///|
/// What it has changed of what the version before it reads or writes, and whether it
/// is superseded.
pub fn LockedRun::changed(self : LockedRun) -> ChangedByRun {
  let changed = changed_by(
    self.op_keys,
    has_checkpoint=self.has_checkpoint(),
    phase=self.phase,
  )
  if has_switched(self.phase) {
    changed.push("the manifest")
  }
  {
    migration_id: self.id,
    target_model_hash: self.target_model_hash,
    phase: self.phase,
    status: self.status,
    changed,
    superseded: self.is_superseded(),
    manifest_gone: if self.model_hash is Some(_) {
      None
    } else if has_switched(self.phase) {
      Some(Some(self.target_model_hash))
    } else {
      Some(self.from_model())
    },
  }
}

///|
fn LockedRun::has_checkpoint(self : LockedRun) -> Bool {
  self.row.get("checkpoint_json") is Some(Text(_))
}

///|
/// `begun_without_saying` of this run.
pub fn LockedRun::has_begun_without_saying(self : LockedRun) -> Bool {
  begun_without_saying(
    self.op_keys,
    has_checkpoint=self.has_checkpoint(),
    phase=self.phase,
  )
}

///|
/// How many of the tables `names` the database has.
pub async fn count_there(
  dialect : @driver.Dialect,
  query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow] raise @driver.DriverError,
  names : Array[String],
) -> Int32 raise @driver.DriverError {
  let list = names.map(name => "'\{name}'").join(", ")
  query(
    match dialect {
      Sqlite =>
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name IN (\{list})"
      Postgres =>
        "SELECT table_name FROM information_schema.tables WHERE table_schema = current_schema() AND table_name IN (\{list})"
    },
    [],
  ).length()
}

///|
/// Whether the database has the tables of runs, and that of the manifest, which may
/// be gone while a run has not finished.
async fn tables_there(
  dialect : @driver.Dialect,
  query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow] raise @driver.DriverError,
) -> (Bool, Bool) raise @driver.DriverError {
  let runs = count_there(dialect, query, [
    run_state_table_name, op_log_table_name,
  ])
  (runs == 2, count_there(dialect, query, [manifest_table_name]) == 1)
}

///|
/// For whoever is to write another manifest, in the transaction that does: the run
/// that has not succeeded, locked. A database that was never migrated has none.
pub async fn lock_run_before_manifest(
  tx : &@driver.TransactionConn,
) -> LockedRun? raise @driver.DriverError {
  let (runs, has_manifest_table) = tables_there(tx.dialect(), (sql, params) => {
    tx.query(sql, params)
  })
  if runs {
    lock_run(tx, has_manifest_table~)
  } else {
    None
  }
}

///|
/// Whether there is a run that has neither finished nor switched the manifest. A
/// database without the tables of runs has none.
async fn has_unfinished(
  driver : &@driver.DatabaseDriver,
) -> Bool raise @driver.DriverError {
  let d = driver.dialect()
  let names = [run_state_table_name, op_log_table_name]
  let there = count_there(d, (sql, params) => driver.query(sql, params), names)
  if there < names.length() {
    return false
  }
  let rows = driver.query(
    "SELECT \"phase\" FROM \{d.quote_identifier(run_state_table_name)} WHERE \{unfinished_condition(d)}",
    [Text("succeeded")],
  )
  rows is [row, ..] && !has_switched(text_of(row, "phase"))
}

///|
/// Asked when the version before a migration starts on a database whose migration
/// has not finished. `Some`: the run has changed what that version reads or
/// writes, and it must not start; the manifest still is the one of that version,
/// and says nothing of it. Otherwise the version goes on, and the run is told, so
/// that it starts over when it is run again: it cannot tell which rows are other
/// rows by then. If it is running, its next step finds out.
///
/// `accepted` is the hash in the manifest by which the version was let in. When
/// the manifest is another by now, nothing is done: the caller has to look at it
/// again after this, which it does in any case.
///
/// A database without an unfinished run is only read.
pub async fn attach_version_before(
  driver : &@driver.DatabaseDriver,
  accepted~ : String?,
) -> ChangedByRun? {
  if !has_unfinished(driver) {
    return None
  }
  @driver.with_transaction(
    @kernel.Cap::mint(),
    driver,
    isolation=ReadCommitted,
    async fn(tx) {
      guard lock_run_before_manifest(tx) is Some(run) &&
        !has_switched(run.phase) else {
        return None
      }
      if accepted is Some(_) && accepted != run.model_hash {
        return None
      }
      let found = run.changed()
      if found.superseded || !found.changed.is_empty() {
        return Some(found)
      }
      let d = tx.dialect()
      let log = d.quote_identifier(op_log_table_name)
      // It has changed nothing until here, whoever has begun it.
      for key in [changes_logged_op_key, attached_op_key] {
        let _ = tx.execute(
          "INSERT INTO \{log} (\"migration_id\", \"op_key\", \"completed_at\") VALUES (\{d.placeholder(1)}, \{d.placeholder(2)}, \{d.placeholder(3)}) ON CONFLICT (\"migration_id\", \"op_key\") DO NOTHING",
          [Text(run.id), Text(key), Int(run.updated_at)],
        )
      }
      touch_run(tx, run.id)
      None
    },
  )
}

///|
/// So that whoever goes on with the run finds that somebody was there.
pub async fn touch_run(
  tx : &@driver.TransactionConn,
  id : String,
) -> Unit raise @driver.DriverError {
  let d = tx.dialect()
  let _ = tx.execute(
    "UPDATE \{d.quote_identifier(run_state_table_name)} SET \"updated_at\" = \"updated_at\" + 1 WHERE \"id\" = \{d.placeholder(1)}",
    [Text(id)],
  )
}
