///|
/// Writes `patch` for `owner` into the row `id` of `record`, an entity or a
/// relation: a patch that sets `_isDeleted_` deletes the row, any other changes
/// the columns whose value differs. A row that is gone is left alone.
///
/// Every column a computation is given a value of is written here: what it
/// returned at a dispatch, what an asynchronous one returned later, what it
/// writes itself through `update_owned_property`, and what a migration rebuilds.
/// A column `owner` may not write is refused as `authorize_computation_write`
/// says; `output_write_error` makes that the failure of the computation.
pub async fn write_computation_columns_in_tx(
  cap : @kernel.Cap,
  storage~ : @storage.ERStorage,
  tx~ : &@driver.TransactionConn,
  owner~ : ComputationOwner?,
  record~ : String,
  id~ : String,
  patch~ : Map[String, @driver.SqlValue],
  emitted~ : Array[@storage.RecordMutationEvent],
  old_record_policy~ : @storage.UpdateOldRecordPolicy,
) -> Unit raise RuntimeError {
  if patch.is_empty() {
    return
  }
  // What is asked about is what is written, whatever the caller does to its map
  // while this waits for the database.
  let patch = patch.copy()
  let table_map = storage.table_map(cap)
  authorize_computation_write(
    cap,
    schema=storage.schema,
    table_map~,
    owner~,
    request=RecordColumns(record~, columns=given_columns(patch)),
  )
  if settle_deletion(storage, record, patch) {
    let _ = hard_delete_host_in_tx(storage, tx, record, id, emitted)
    return
  }
  let is_relation = table_map.is_relation_or_relation_view(record)
  let by_id = @storage.MatchExp::Eq("id", @driver.SqlValue::Text(id))
  try {
    let found = if is_relation {
      storage.find_relation_by_id_in_tx(tx, record, id)
    } else {
      storage.find_one_in_tx(tx, record, by_id)
    }
    guard found is Some(row) else { return }
    let changed : Map[String, @driver.SqlValue] = Map([])
    for column, value in patch {
      if row.get(column) != Some(value) {
        changed[column] = value
      }
    }
    if changed.is_empty() {
      return
    }
    if is_relation {
      let _ = storage.update_relation_by_id_in_tx(
        cap, tx, record, id, changed, emitted,
      )
    } else {
      let _ = storage.update_in_tx(
        cap,
        tx,
        record,
        by_id,
        changed,
        emitted,
        old_record_policy~,
      )
    }
  } catch {
    err => raise RuntimeError::Storage(err)
  }
}
