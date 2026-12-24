// What a migration that commits in steps has changed for the version before it.
//
// Until a step has changed something that version reads or writes, the migration
// can be left as if it had not begun: the version before attaches, and goes on.
// From then on the database is between two versions. Each step says which of the
// two it was, in the transaction that has its writes; nothing is concluded from
// how far the migration has come.

///|
/// What follows is a column, a key of the dictionary, or an id of a computation,
/// that only the new version has, and that the run has given values.
let filled_column_op_prefix : String = "filled:column:"

///|
let filled_global_op_prefix : String = "filled:global:"

///|
/// Of a state: that there was none, or that it has been decided to discard it.
let filled_state_op_prefix : String = "filled:state:"

///|
/// The name of a sequence that only the new version has, and that had no counters.
let filled_sequence_op_prefix : String = "filled:sequence:"

///|
/// What the second phase notes to do once.
let recompute_op_prefix : String = "recompute:"

///|
let recompute_plan_op_prefix : String = "recompute:plan:"

///|
/// The writes of a step, as far as its body says them.
priv struct StepWrites {
  events : Array[@storage.RecordMutationEvent]
  /// The record and the property of a column that one statement has written for
  /// all rows, which gives no events.
  whole_columns : Array[(String, String)]
  /// The step numbers rows of a sequence that had counters before it. They tell
  /// which numbers were ever given, and stay.
  mut had_counters : Bool
}

///|
/// A transaction that notes the tables whose rows its statements have written.
priv struct WatchedTx {
  inner : &@driver.TransactionConn
  /// How many statements have written rows of each table.
  written : Map[String, Int32]
}

///|
/// The table that a statement writes rows of, if it is one that does.
fn table_written_by(sql : String) -> String? {
  let sql = sql.trim_start()
  guard ["INSERT", "UPDATE", "DELETE", "WITH"]
    .iter()
    .any(word => sql.has_prefix(word)) else {
    return None
  }
  match sql.split("\"").collect() {
    [_, table, ..] => Some(table.to_owned())
    _ => Some("")
  }
}

///|
fn WatchedTx::note(self : WatchedTx, sql : String, rows : Int64) -> Unit {
  if rows > 0L && table_written_by(sql) is Some(table) {
    self.written[table] = self.written.get(table).unwrap_or(0) + 1
  }
}

///|
impl @driver.TransactionConn for WatchedTx with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for WatchedTx with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for WatchedTx with fn query(self, sql, params) {
  let rows = self.inner.query(sql, params)
  self.note(sql, rows.length().to_int64())
  rows
}

///|
impl @driver.TransactionConn for WatchedTx with fn execute(self, sql, params) {
  let result = self.inner.execute(sql, params)
  self.note(sql, result.rows_affected)
  result
}

///|
impl @driver.TransactionConn for WatchedTx with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for WatchedTx with fn release_savepoint(self, name) {
  self.inner.release_savepoint(name)
}

///|
impl @driver.TransactionConn for WatchedTx with fn rollback_to_savepoint(
  self,
  name,
) {
  self.inner.rollback_to_savepoint(name)
}

///|
/// The steps of a run that commits them one by one.
priv struct RunSteps {
  driver : &@driver.DatabaseDriver
  storage : @storage.ERStorage
  previous : MigrationManifest
  /// Those of the new version.
  sequences : Array[ScopedSequenceManifest]
  /// Computations only the new version has, for which state is kept that was there.
  keep_state : Array[String]
  next_ts : () -> Int64
  own : RunOwnership
}

///|
/// Tells whether the run is as its last step has left it. The version before can
/// attach while it runs, or somebody can discard it or go on with it elsewhere.
priv struct RunOwnership {
  run : MigrationRunState
  /// `updated_at` of the run, as the last step has committed it.
  mut left_at : Int64?
}

///|
/// At the beginning of the transaction of a step: keeps others from the run until
/// it ends, and refuses to go on when one was there. Gives the keys in its log.
async fn RunOwnership::enter_step(
  self : RunOwnership,
  tx : &@driver.TransactionConn,
) -> Array[String] raise MigrationError {
  let there = self.updated_at_in_tx(tx, lock=true)
  let op_keys = op_keys_of_run(tx.dialect(), self.run.id, (sql, params) => {
    tx.query(sql, params)
  })
  let what = if there is None {
    "The migration '\{self.run.id}' was discarded while it ran. Generate the diff and run it again"
  } else if op_keys.contains(@unfinished_run.attached_op_key) {
    "The version before attached to the database while the migration '\{self.run.id}' ran, and may have written rows that the migration had done with. Stop it, and run the migration again: it computes everything anew"
  } else if self.left_at is Some(_) && there != self.left_at {
    "The migration '\{self.run.id}' was gone on with elsewhere while it ran here. Leave it to the other one, or run it again when that has stopped"
  } else {
    return op_keys
  }
  raise MigrationError::MigrationRunConflict(
    active_run_id=self.run.id,
    active_target_model_hash=self.run.target_model_hash,
    active_phase=self.run.phase.as_str(),
    requested_target_model_hash=self.run.target_model_hash,
    message=what,
  )
}

///|
async fn RunOwnership::updated_at_in_tx(
  self : RunOwnership,
  tx : &@driver.TransactionConn,
  lock~ : Bool,
) -> Int64? raise MigrationError {
  let d = tx.dialect()
  let runs = d.quote_identifier(migration_run_state_table_name)
  let lock = if lock && d is Postgres { " FOR UPDATE" } else { "" }
  let rows = tx.query(
    "SELECT \"updated_at\" FROM \{runs} WHERE \"id\" = \{d.placeholder(1)}\{lock}",
    [Text(self.run.id)],
  ) catch {
    err => raise MigrationError::Driver(err)
  }
  rows.get(0).bind(row => row.get_at(0)).map(sql_value_to_int64)
}

///|
/// Runs `body` as a step, for the computation `by` if it is one's, and logs with
/// it what it has changed for the version before.
async fn[T] RunSteps::step(
  self : RunSteps,
  by~ : ComputationManifest? = None,
  body : async (&@driver.TransactionConn, StepWrites) -> T,
) -> T raise MigrationError {
  let mut left_at = None
  let result = with_migration_tx(
    self.driver,
    @driver.IsolationLevel::ReadCommitted,
    "schema-applied",
    async fn(tx) {
      let logged = self.own.enter_step(tx)
      let writes : StepWrites = {
        events: [],
        whole_columns: [],
        had_counters: false,
      }
      let watched : WatchedTx = { inner: tx, written: Map([]), }
      let result = body(watched, writes)
      for key in self.op_keys_of(by, watched.written, writes) {
        if !logged.contains(key) {
          mark_migration_op_complete_in_tx(
            tx,
            self.own.run.id,
            key,
            (self.next_ts)(),
          )
        }
      }
      left_at = self.own.updated_at_in_tx(tx, lock=false)
      result
    },
  )
  self.own.left_at = left_at
  result
}

///|
fn RunSteps::op_keys_of(
  self : RunSteps,
  by : ComputationManifest?,
  written : Map[String, Int32],
  writes : StepWrites,
) -> Array[String] {
  let keys : Map[String, Bool] = Map([])
  let changed = (what : String) => {
    keys[@unfinished_run.changed_op_prefix + what] = true
  }
  let column = (record : String, property : String) => {
    match self.column_of(record, property) {
      Some((table, column)) if !self.previous_has_column(table, column) =>
        keys[filled_column_op_prefix +
        @text.json_text(
          Json::array([Json::string(table), Json::string(column)]),
        )] = true
      _ =>
        match by {
          Some(c) => changed("what the computation '\{c.id}' has written")
          None => changed("the values of '\{record}.\{property}'")
        }
    }
  }
  let mut globals = 0
  for event in writes.events {
    if event.record_name == @storage.real_dictionary_table_name {
      globals = globals + 1
      if self.previous.dictionaries.iter().any(d => d.name == event.record_id) {
        changed("the global value '\{event.record_id}'")
      } else {
        keys[filled_global_op_prefix + event.record_id] = true
      }
    } else if event.kind is Update {
      for property in event.changed_keys {
        column(event.record_name, property)
      }
    } else {
      changed("the rows of '\{event.record_name}'")
    }
  }
  let declared = self.storage.table_map(@kernel.Cap::mint())
  for table, count in written {
    if table == migration_run_state_table_name ||
      table == migration_op_log_table_name {
      continue
    }
    let is_state = table == @storage.real_dictionary_table_name
    if is_state && count <= globals {
      continue
    }
    if is_state && by is Some(c) && self.next_sequence_of(c) is Some(name) {
      if self.previous.sequences.iter().any(s => s.sequence_name == name) {
        changed("the counters of the sequence '\{name}'")
      } else if !writes.had_counters {
        keys[filled_sequence_op_prefix + name] = true
      }
    } else if is_state ||
      table == @async_computations.scheduled_trigger_table_name {
      match by {
        Some(c) if !self.keep_state.contains(c.id) &&
          !self.previous.computations.iter().any(earlier => earlier.id == c.id) =>
          keys[filled_state_op_prefix + c.id] = true
        Some(c) =>
          changed(
            if is_state {
              "what the computation '\{c.id}' keeps"
            } else {
              "the timers of the computation '\{c.id}'"
            },
          )
        None =>
          changed(
            if is_state {
              "what computations kept that are no more, or are on another target: it is cleared"
            } else {
              "the timers of computations that are no more, or are on another target: they are cleared"
            },
          )
      }
    } else if find_entity_mapping_by_table(declared, table) is None &&
      find_join_relation_mapping_by_table(declared, table) is None {
      changed(
        "the tasks in '\{table}' that had not been applied: they are deleted",
      )
    } else {
      for pair in writes.whole_columns {
        column(pair.0, pair.1)
      }
    }
  }
  keys.keys().collect()
}

///|
/// The name of the sequence that `computation` is. Its counters are kept under it,
/// not under the id of the computation.
fn RunSteps::next_sequence_of(
  self : RunSteps,
  computation : ComputationManifest,
) -> String? {
  self.sequences
  .iter()
  .find_first(s => s.id == computation.id)
  .map(s => s.sequence_name)
}

///|
/// The table and the column of a property of an entity or a relation.
fn RunSteps::column_of(
  self : RunSteps,
  record : String,
  property : String,
) -> (String, String)? {
  guard resolve_host_table_and_columns(self.storage, record)
    is Some((table, columns)) &&
    columns.get(property) is Some(column) else {
    return None
  }
  Some((table, column.column_name))
}

///|
/// A condition on the keys of the dictionary: they begin with the parameter.
fn key_begins_with(d : @driver.Dialect) -> String {
  match d {
    Postgres => "starts_with(\"key\", \{d.placeholder(1)})"
    Sqlite => "instr(\"key\", \{d.placeholder(1)}) = 1"
  }
}

///|
/// Whether the sequence of `computation` has counters.
async fn RunSteps::has_counters_in_tx(
  self : RunSteps,
  tx : &@driver.TransactionConn,
  computation : ComputationManifest,
) -> Bool raise MigrationError {
  guard self.next_sequence_of(computation) is Some(name) else { return false }
  let d = tx.dialect()
  let dictionary = d.quote_identifier(@storage.real_dictionary_table_name)
  let rows = tx.query(
    "SELECT 1 FROM \{dictionary} WHERE \{key_begins_with(d)} LIMIT 1",
    [Text(@storage.internal_state_namespace(SequenceCounter, name))],
  ) catch {
    err => raise MigrationError::Driver(err)
  }
  !rows.is_empty()
}

///|
fn RunSteps::previous_has_column(
  self : RunSteps,
  table : String,
  column : String,
) -> Bool {
  self.previous.storage.tables
  .iter()
  .any(t => {
    t.table_name == table && t.columns.iter().any(c => c.column_name == column)
  })
}

///|
async fn op_keys_of_run(
  dialect : @driver.Dialect,
  run_id : String,
  query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow] raise @driver.DriverError,
) -> Array[String] raise MigrationError {
  let log = dialect.quote_identifier(migration_op_log_table_name)
  let rows = query(
    "SELECT \"op_key\" FROM \{log} WHERE \"migration_id\" = \{dialect.placeholder(1)} ORDER BY \"op_key\"",
    [Text(run_id)],
  ) catch {
    err => raise MigrationError::Driver(err)
  }
  rows.filter_map(row => row.get_at(0).bind(@driver.SqlValue::as_text))
}

///|
/// What the unfinished run `run` has changed of what the version before it reads
/// or writes, by the keys in its log.
fn changed_by_unfinished_run(
  run : MigrationRunState,
  op_keys : Array[String],
) -> Array[String] {
  let out = @unfinished_run.changed_by(
    op_keys,
    has_checkpoint=run.checkpoint_json is Some(_),
    phase=run.phase.as_str(),
  )
  // Then the database is of the new version, and only the last mark is missing.
  if run.phase.reached(MigrationPhase::ManifestWritten) {
    out.push("the manifest")
  }
  out
}

///|
/// Takes a run back to where nothing has been computed. If it has changed nothing
/// for the version before, the values it gave to what only the new version has are
/// taken out as well: they may be of rows that are other rows by now.
async fn start_over_in_tx(
  tx : &@driver.TransactionConn,
  run_id : String,
  op_keys : Array[String],
  changed~ : Bool,
) -> Unit raise MigrationError {
  let d = tx.dialect()
  let run = async fn(
    sql : String,
    params : Array[@driver.SqlValue],
  ) -> Unit raise MigrationError {
    let _ = tx.execute(sql, params) catch {
      err => raise MigrationError::Driver(err)
    }
  }
  let dictionary = d.quote_identifier(@storage.real_dictionary_table_name)
  let log = d.quote_identifier(migration_op_log_table_name)
  let states : Array[String] = []
  let delete_state = async fn(
    family : @storage.InternalStateFamily,
    owner : String,
  ) -> Unit raise MigrationError {
    run("DELETE FROM \{dictionary} WHERE \{key_begins_with(d)}", [
      Text(@storage.internal_state_namespace(family, owner)),
    ])
  }
  for key in op_keys {
    let filled = if changed {
      false
    } else if key.strip_prefix(filled_column_op_prefix) is Some(rest) {
      let named = @text.parse_json(rest.to_owned()) catch { _ => Json::null() }
      if named is Array([String(table), String(column)]) {
        let column = d.quote_identifier(column)
        run(
          "UPDATE \{d.quote_identifier(table)} SET \{column} = NULL WHERE \{column} IS NOT NULL",
          [],
        )
      }
      true
    } else if key.strip_prefix(filled_global_op_prefix) is Some(name) {
      run("DELETE FROM \{dictionary} WHERE \"key\" = \{d.placeholder(1)}", [
        Text(name.to_owned()),
      ])
      true
    } else if key.strip_prefix(filled_state_op_prefix) is Some(id) {
      states.push(id.to_owned())
      true
    } else if key.strip_prefix(filled_sequence_op_prefix) is Some(name) {
      delete_state(SequenceCounter, name.to_owned())
      true
    } else {
      key.has_prefix(recompute_op_prefix)
    }
    if filled || key.has_prefix(recompute_plan_op_prefix) {
      run(
        "DELETE FROM \{log} WHERE \"migration_id\" = \{d.placeholder(1)} AND \"op_key\" = \{d.placeholder(2)}",
        [Text(run_id), Text(key)],
      )
    }
  }
  for id in states {
    for family in computation_state_families() {
      delete_state(family, id)
    }
  }
  if !states.is_empty() {
    clear_waiting_timers_in_tx(
      tx,
      introspect_database_catalog_in_tx(tx),
      states,
    )
  }
  run(
    "UPDATE \{d.quote_identifier(migration_run_state_table_name)} SET \"checkpoint_json\" = NULL, \"phase\" = CASE WHEN \"phase\" = \{d.placeholder(1)} THEN \{d.placeholder(2)} ELSE \"phase\" END WHERE \"id\" = \{d.placeholder(3)}",
    [
      Text(MigrationPhase::ComputationApplied.as_str()),
      Text(MigrationPhase::SchemaApplied.as_str()),
      Text(run_id),
    ],
  )
}

///|
/// Before a run goes on: from the beginning, if the version before has attached
/// since. One that an earlier version of the framework began is refused, as it does
/// not say which tables it has converted.
async fn prepare_to_resume(
  driver : &@driver.DatabaseDriver,
  run : MigrationRunState,
) -> Unit raise MigrationError {
  let op_keys = op_keys_of_run(driver.dialect(), run.id, (sql, params) => {
    driver.query(sql, params)
  })
  if @unfinished_run.begun_without_saying(
      op_keys,
      has_checkpoint=run.checkpoint_json is Some(_),
      phase=run.phase.as_str(),
    ) {
    raise unfinished_migration_error(
      run,
      changed_by_unfinished_run(run, op_keys),
      "Cannot go on",
    )
  }
  if !op_keys.contains(@unfinished_run.attached_op_key) {
    return
  }
  with_migration_tx(driver, Serializable, "pre-run", async fn(tx) -> Unit {
    start_over_in_tx(
      tx,
      run.id,
      op_keys,
      changed=!changed_by_unfinished_run(run, op_keys).is_empty(),
    )
    let d = tx.dialect()
    let log = d.quote_identifier(migration_op_log_table_name)
    let _ = tx.execute(
      "DELETE FROM \{log} WHERE \"migration_id\" = \{d.placeholder(1)} AND \"op_key\" = \{d.placeholder(2)}",
      [Text(run.id), Text(@unfinished_run.attached_op_key)],
    ) catch {
      err => raise MigrationError::Driver(err)
    }
  })
}

///|
fn unfinished_migration_error(
  run : MigrationRunState,
  changed : Array[String],
  refused : String,
) -> MigrationError {
  changed_by_run_error(
    {
      migration_id: run.id,
      target_model_hash: run.target_model_hash,
      phase: run.phase.as_str(),
      status: run.status.as_str(),
      changed,
    },
    refused,
  )
}

///|
fn changed_by_run_error(
  run : @unfinished_run.ChangedByRun,
  refused : String,
) -> MigrationError {
  UnfinishedMigration(
    migration_id=run.migration_id,
    target_model_hash=run.target_model_hash,
    phase=run.phase,
    changed=run.changed,
    message=run.message(refused),
  )
}

///|
/// Raises `MigrationError::UnfinishedMigration` when a migration that has not
/// finished has changed what the version before it reads or writes. Otherwise the
/// version before goes on, and the run starts over when it is run again.
///
/// Asked when the manifest is accepted. The version the migration leads to is told
/// `MigrationError::ManifestMismatch` before that, as at any other time, and
/// finishes the migration as it would have begun it.
async fn refuse_between_two_versions(
  driver : &@driver.DatabaseDriver,
) -> Unit raise MigrationError {
  let refused = @unfinished_run.attach_version_before(driver) catch {
    err => raise normalize_migration_error(err, "attach")
  }
  if refused is Some(run) {
    raise changed_by_run_error(run, "Cannot attach")
  }
}
