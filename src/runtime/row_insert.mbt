///|
/// Row-insert entry of the runtime package.
///
/// A row the runtime inserts through a function of this file receives the
/// column values the schema declares for a new row, resolved in a fixed order
/// before the storage layer is called:
///
/// 1. clock-resolved column defaults for columns the caller left out;
/// 2. `RecordStateMachine` initial state and initial version
///    (`materialize_rsm_initial_fields`), evaluated against the row exactly as
///    it is about to be inserted;
/// 3. the storage-layer insert.
///
/// The resolved values are insert-only: they are part of the inserted row and
/// of its `Create` mutation event, and they never alter a row that already
/// exists. The caller's `fields` map is not mutated.
///
/// Write guards (`DerivedFieldGuard`) are not part of the entry: callers run
/// them on the fields they were given, before the entry adds the columns a
/// state machine owns.
///
/// Inserts one row into `entity_name` inside `tx` and appends its mutation
/// events to `events`.
async fn insert_entity_row_in_tx(
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  entity_name : String,
  fields : Map[String, @driver.SqlValue],
  events : Array[@storage.RecordMutationEvent],
) -> @storage.Record raise RuntimeError {
  // 1. Position of clock-resolved column defaults: ahead of the state
  //    machine's `initial_state_rules`, which must see them. No such default is
  //    resolved by the runtime yet; `DefaultValueSpec::Literal` defaults are
  //    applied by the storage layer and are overlaid for rule evaluation by
  //    `materialize_rsm_initial_fields`.
  // 2. State machine initial state and initial version.
  let row = materialize_rsm_initial_fields(storage, entity_name, fields)
  // 3. Storage-layer insert.
  storage.create_in_tx(tx, entity_name, row, events) catch {
    err => raise RuntimeError::Storage(err)
  }
}
