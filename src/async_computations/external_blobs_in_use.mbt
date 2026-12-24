///|
/// Those of `uris` that a row of `table` has in one of its `columns`, unless its status is one of
/// `finished`. A dead letter is not finished: it may be sent again as long as it is there.
async fn external_blobs_in_unfinished(
  tx : &@driver.TransactionConn,
  table : String,
  columns : ArrayView[String],
  finished : ArrayView[String],
  uris : Array[String],
) -> Array[String] raise @runtime.RuntimeError {
  let d = tx.dialect()
  let params : Array[@driver.SqlValue] = []
  let conditions : Array[String] = []
  for column in columns {
    for uri in uris {
      params.push(Text("%\{uri}%"))
      conditions.push(
        "\{d.quote_identifier(column)} LIKE \{d.placeholder(params.length())}",
      )
    }
  }
  let statuses = finished.map(status => {
    params.push(Text(status))
    d.placeholder(params.length())
  })
  let shown = columns.map(column => d.quote_identifier(column)).join(", ")
  let rows = tx.query(
    "SELECT \{shown} FROM \{d.quote_identifier(table)} WHERE (\{conditions.join(" OR ")}) " +
    "AND \"status\" NOT IN (\{statuses.join(", ")})",
    params,
  ) catch {
    err => raise @runtime.RuntimeError::Driver(err)
  }
  let found : Array[String] = []
  for row in rows {
    for column in columns {
      guard row.get(column) is Some(Text(text)) else { continue }
      for uri in @storage.external_blob_uris_in(text) {
        if uris.contains(uri) && !found.contains(uri) {
          found.push(uri)
        }
      }
    }
  }
  found
}

///|
async fn external_blobs_in_outbox(
  tx : &@driver.TransactionConn,
  uris : Array[String],
) -> Array[String] raise @runtime.RuntimeError {
  external_blobs_in_unfinished(
    tx,
    outbox_table_name,
    ["payload_json", "old_record_json"],
    [OutboxStatus::Acked.to_db_string()],
    uris,
  )
}

///|
async fn external_blobs_in_triggers(
  tx : &@driver.TransactionConn,
  uris : Array[String],
) -> Array[String] raise @runtime.RuntimeError {
  external_blobs_in_unfinished(
    tx,
    scheduled_trigger_table_name,
    ["payload_json", "dispatch_progress_json"],
    [ScheduledTriggerStatus::Fired, Cancelled, StaleFenceSkipped].map(
      ScheduledTriggerStatus::to_db_string,
    ),
    uris,
  )
}

///|
pub impl @runtime.RuntimeHook for OutboxEngine with fn external_blobs_in_use(
  _self,
  tx,
  uris,
) {
  external_blobs_in_outbox(tx, uris)
}

///|
pub impl @runtime.RuntimeHook for ScheduledTriggerEngine with fn external_blobs_in_use(
  _self,
  tx,
  uris,
) {
  external_blobs_in_triggers(tx, uris)
}

///|
/// Its commands are in the outbox, and its timeouts among the triggers.
pub impl @runtime.RuntimeHook for ExternalProcessEngine with fn external_blobs_in_use(
  _self,
  tx,
  uris,
) {
  [..external_blobs_in_outbox(tx, uris), ..external_blobs_in_triggers(tx, uris)]
}

///|
impl @runtime.AsyncTaskLifecycleHook for ControllerBoundHook with fn external_blobs_in_use(
  hook,
  tx,
  uris,
) {
  let found : Array[String] = []
  for entry in hook.engine.entries {
    admit_for_hook(entry, hook.declared)
    found.append(
      external_blobs_in_unfinished(
        tx,
        entry.task_table_name,
        ["args", "result"],
        [AsyncTaskStatus::Applied, Skipped].map(AsyncTaskStatus::to_db_string),
        uris,
      ),
    )
  }
  found
}
