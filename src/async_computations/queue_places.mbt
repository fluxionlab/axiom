// What stands for a content outside the database may be in an entry that is still to be worked on.
// Who deletes such contents asks the database where: it may be a process without the engine of the
// queue, or whose model does not declare it. So each table of a queue is noted there with it.

///|
/// The framework may still give a finished entry to nobody. A dead letter is not finished: it may be
/// sent again as long as it is there.
fn OutboxStatus::is_finished(self : OutboxStatus) -> Bool {
  match self {
    Acked => true
    Pending | Leased | DeadLetter => false
  }
}

///|
/// As `OutboxStatus::is_finished`.
fn ScheduledTriggerStatus::is_finished(self : ScheduledTriggerStatus) -> Bool {
  match self {
    Fired | Cancelled | StaleFenceSkipped => true
    Pending | Leased | DeadLetter => false
  }
}

///|
/// As `OutboxStatus::is_finished`. The result of a task that has one is still to be applied.
fn AsyncTaskStatus::is_finished(self : AsyncTaskStatus) -> Bool {
  match self {
    Applied | Skipped => true
    Pending | Success => false
  }
}

///|
/// What notes in the database where the entries of the queue in `table` refer to contents outside it:
/// the outbox, the scheduled triggers, or else the tasks of an asynchronous computation.
pub fn queue_note_statements(
  dialect : @driver.Dialect,
  table : String,
) -> Array[String] {
  let named = (name : String) => {
    @core.table_name_key(table) == @core.table_name_key(name)
  }
  let finished = if named(outbox_table_name) {
    let statuses : Array[OutboxStatus] = [Pending, Leased, Acked, DeadLetter]
    statuses.filter(OutboxStatus::is_finished).map(OutboxStatus::to_db_string)
  } else if named(scheduled_trigger_table_name) {
    let statuses : Array[ScheduledTriggerStatus] = [
      Pending,
      Leased,
      Fired,
      Cancelled,
      StaleFenceSkipped,
      DeadLetter,
    ]
    statuses
    .filter(ScheduledTriggerStatus::is_finished)
    .map(ScheduledTriggerStatus::to_db_string)
  } else {
    let statuses : Array[AsyncTaskStatus] = [Pending, Success, Applied, Skipped]
    statuses
    .filter(AsyncTaskStatus::is_finished)
    .map(AsyncTaskStatus::to_db_string)
  }
  @storage.external_blob_queue_statements(
    dialect,
    table,
    @storage.queue_reference_columns(table),
    finished~,
  )
}

///|
/// What makes the table of the outbox, and notes in the database where its entries refer to contents
/// outside it.
pub fn outbox_setup_statements(
  schema_dialect : @storage.SchemaDialect,
) -> Array[String] {
  [
    ..compile_outbox_ddl(schema_dialect),
    ..queue_note_statements(schema_dialect.dialect, outbox_table_name),
  ]
}

///|
/// As `outbox_setup_statements`, for the scheduled triggers.
pub fn scheduled_trigger_setup_statements(
  schema_dialect : @storage.SchemaDialect,
) -> Array[String] {
  [
    ..compile_scheduled_trigger_ddl(schema_dialect),
    ..queue_note_statements(
      schema_dialect.dialect,
      scheduled_trigger_table_name,
    ),
  ]
}

///|
/// As `outbox_setup_statements`, for the tasks on `target`.
pub fn async_task_setup_statements(
  schema_dialect : @storage.SchemaDialect,
  target : @runtime.ComputationTarget,
  task_table_name : String,
) -> Array[String] raise @storage.StorageError {
  [
    ..compile_async_task_ddl(schema_dialect, target, task_table_name),
    ..queue_note_statements(schema_dialect.dialect, task_table_name),
  ]
}

///|
/// Refuses the text `what` of an entry if a reference in it would not be found.
fn refuse_blob_uri_not_found(
  what : String,
  text : String,
) -> Unit raise @runtime.RuntimeError {
  @storage.refuse_blob_uri_written_otherwise(what, text) catch {
    err => raise @runtime.RuntimeError::Storage(err)
  }
}
