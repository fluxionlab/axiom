///|
/// Row-insert entry of the runtime package.
///
/// Every row the runtime inserts goes through a function of this file. Such a
/// row receives the column values the schema declares for a new row, resolved
/// in a fixed order before the storage layer is called:
///
/// 1. clock-resolved column defaults for columns the caller left out;
/// 2. `RecordStateMachine` initial state and initial version
///    (`materialize_rsm_initial_fields`), evaluated against the row exactly as
///    it is about to be inserted;
/// 3. the storage-layer insert.
///
/// The resolved values are insert-only: they are part of the inserted row and
/// of its `Create` mutation event, and they never alter a row that already
/// exists. The caller's `fields` map is not mutated. Per form:
///
/// - single row and batch: a row that already exists under the entity's
///   `Entity.identity` is returned unchanged by the storage layer;
/// - relation link: every call inserts a new link, so the values apply to it;
/// - natural-key ensure: an existing row is returned unchanged by the storage
///   layer;
/// - natural-key upsert: the resolved values are passed as the storage layer's
///   insert-only fields and never enter the update of an existing row.
///
/// Write guards (`DerivedFieldGuard`) are not part of the entry: callers run
/// them on the fields they were given, before the entry adds the columns a
/// state machine owns.

///|
/// Inserts one row into `entity_name` inside `tx` and appends its mutation
/// events to `events`.
async fn insert_entity_row_in_tx(
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  entity_name : String,
  fields : Map[String, @driver.SqlValue],
  events : Array[@storage.RecordMutationEvent],
) -> @storage.Record raise RuntimeError {
  let row = resolve_insert_row(storage, entity_name, fields)
  storage.create_in_tx(tx, entity_name, row, events) catch {
    err => raise RuntimeError::Storage(err)
  }
}

///|
/// Inserts `rows` into `entity_name` inside `tx` and appends their mutation
/// events to `events`. An empty `rows` inserts nothing; the storage layer still
/// validates `entity_name`.
async fn insert_entity_rows_in_tx(
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  entity_name : String,
  rows : Array[Map[String, @driver.SqlValue]],
  events : Array[@storage.RecordMutationEvent],
) -> Array[@storage.Record] raise RuntimeError {
  let resolved = resolve_insert_rows(storage, entity_name, rows)
  storage.create_batch_in_tx(tx, entity_name, resolved, events) catch {
    err => raise RuntimeError::Storage(err)
  }
}

///|
/// Inserts a link of `relation_name` between `source_id` and `target_id`
/// inside `tx` and appends its mutation events to `events`. The link's
/// endpoints are visible to `initial_state_rules` as `source_id` and
/// `target_id`.
async fn insert_relation_link_in_tx(
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  relation_name : String,
  source_id : String,
  target_id : String,
  properties : Map[String, @driver.SqlValue],
  events : Array[@storage.RecordMutationEvent],
) -> @storage.Record raise RuntimeError {
  let resolved = resolve_insert_row(storage, relation_name, properties, extra_eval_fields=[
    ("source_id", @driver.SqlValue::Text(source_id)),
    ("target_id", @driver.SqlValue::Text(target_id)),
  ])
  storage.create_relation_in_tx(
    tx,
    relation_name,
    source_id,
    target_id,
    events,
    properties=resolved,
  ) catch {
    err => raise RuntimeError::Storage(err)
  }
}

///|
/// Upserts a row of `entity_name` by `key_properties` inside `tx` and appends
/// its mutation events to `events`. An existing row is updated only with the
/// keys of `fields`.
async fn upsert_entity_row_by_key_in_tx(
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  entity_name : String,
  key_properties : Array[String],
  fields : Map[String, @driver.SqlValue],
  events : Array[@storage.RecordMutationEvent],
) -> @storage.UpsertOutcome raise RuntimeError {
  let resolved = resolve_insert_row(storage, entity_name, fields)
  // The values the entry resolved, and only those, are insert-only.
  let insert_only_fields : Map[String, @driver.SqlValue] = Map([])
  resolved.each(fn(k, v) {
    if fields.get(k) != Some(v) {
      insert_only_fields.set(k, v)
    }
  })
  storage.upsert_by_key_in_tx(
    tx,
    entity_name,
    key_properties,
    fields,
    events,
    insert_only_fields~,
  ) catch {
    err => raise RuntimeError::Storage(err)
  }
}

///|
/// Ensures a row of `entity_name` exists for `key_properties` inside `tx`.
/// Returns the row and whether this call inserted it; only an inserted row
/// appends mutation events to `events`.
async fn ensure_entity_row_by_key_in_tx(
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  entity_name : String,
  key_properties : Array[String],
  fields : Map[String, @driver.SqlValue],
  events : Array[@storage.RecordMutationEvent],
) -> (@storage.Record, Bool) raise RuntimeError {
  let resolved = resolve_insert_row(storage, entity_name, fields)
  storage.ensure_record_by_key_in_tx(
    tx, entity_name, key_properties, resolved, events,
  ) catch {
    err => raise RuntimeError::Storage(err)
  }
}

///|
/// Resolves the column values the schema declares for a new row of
/// `record_name` on top of the caller's `fields`, in the order of the entry.
fn resolve_insert_row(
  storage : @storage.ERStorage,
  record_name : String,
  fields : Map[String, @driver.SqlValue],
  extra_eval_fields~ : Array[(String, @driver.SqlValue)] = [],
) -> Map[String, @driver.SqlValue] {
  // 1. Position of clock-resolved column defaults: ahead of the state
  //    machine's `initial_state_rules`, which must see them. No such default is
  //    resolved by the runtime yet; `DefaultValueSpec::Literal` defaults are
  //    applied by the storage layer and are overlaid for rule evaluation by
  //    `materialize_rsm_initial_fields`.
  // 2. State machine initial state and initial version.
  materialize_rsm_initial_fields(
    storage,
    record_name,
    fields,
    extra_eval_fields~,
  )
}

///|
/// `resolve_insert_row` over a batch of rows of one record, with the state
/// machine bindings of `record_name` looked up once for the whole batch.
fn resolve_insert_rows(
  storage : @storage.ERStorage,
  record_name : String,
  rows : Array[Map[String, @driver.SqlValue]],
) -> Array[Map[String, @driver.SqlValue]] {
  // 1. Position of clock-resolved column defaults (see `resolve_insert_row`).
  // 2. State machine initial state and initial version.
  materialize_rsm_initial_fields_batch(storage, record_name, rows)
}
