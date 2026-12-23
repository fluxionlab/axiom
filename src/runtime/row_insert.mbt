///|
/// Row-insert entry of the runtime package.
///
/// Every row the runtime inserts goes through a function of this file. Such a
/// row receives the column values the schema declares for a new row, resolved
/// in a fixed order before the storage layer is called:
///
/// 1. clock-resolved column defaults (`DefaultValueSpec::NowMs`) for columns
///    the caller left out, set to the `now_ms` the caller passes: the dispatch's
///    `now_ms` inside an interaction dispatch (including one inside a business
///    transaction); the operation's time for an operation that accepts a caller
///    `now_ms` or spans several transactions; otherwise the `Controller` clock
///    as read when the transaction started (see `DefaultValueSpec::NowMs`);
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
///
/// Every form takes `now_ms` as a required argument, so that no insert of the
/// runtime can leave a clock-resolved default unresolved.

///|
/// Inserts one row into `entity_name` inside `tx` and appends its mutation
/// events to `events`.
async fn insert_entity_row_in_tx(
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  entity_name : String,
  fields : Map[String, @driver.SqlValue],
  events : Array[@storage.RecordMutationEvent],
  now_ms : Int64,
) -> @storage.Record raise RuntimeError {
  let row = resolve_insert_row(storage, entity_name, fields, now_ms)
  storage.create_in_tx(@kernel.Cap::mint(), tx, entity_name, row, events) catch {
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
  now_ms : Int64,
) -> Array[@storage.Record] raise RuntimeError {
  let resolved = resolve_insert_rows(storage, entity_name, rows, now_ms)
  storage.create_batch_in_tx(
    @kernel.Cap::mint(),
    tx,
    entity_name,
    resolved,
    events,
  ) catch {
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
  now_ms : Int64,
) -> @storage.Record raise RuntimeError {
  let resolved = resolve_insert_row(
    storage,
    relation_name,
    properties,
    now_ms,
    extra_eval_fields=[
      ("source_id", @driver.SqlValue::Text(source_id)),
      ("target_id", @driver.SqlValue::Text(target_id)),
    ],
  )
  storage.create_relation_in_tx(
    @kernel.Cap::mint(),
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
/// keys of `fields`; `new_row_only` are more values for a new one.
async fn upsert_entity_row_by_key_in_tx(
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  entity_name : String,
  key_properties : Array[String],
  fields : Map[String, @driver.SqlValue],
  events : Array[@storage.RecordMutationEvent],
  now_ms : Int64,
  new_row_only~ : Map[String, @driver.SqlValue] = Map([]),
) -> @storage.UpsertOutcome raise RuntimeError {
  let given = fields.copy()
  new_row_only.each(fn(k, v) { given.set(k, v) })
  let resolved = resolve_insert_row(storage, entity_name, given, now_ms)
  // The values the entry resolved and those of `new_row_only`, and only those,
  // are insert-only.
  let insert_only_fields : Map[String, @driver.SqlValue] = Map([])
  resolved.each(fn(k, v) {
    if fields.get(k) != Some(v) {
      insert_only_fields.set(k, v)
    }
  })
  storage.upsert_by_key_in_tx(
    @kernel.Cap::mint(),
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
  now_ms : Int64,
) -> (@storage.Record, Bool) raise RuntimeError {
  let resolved = resolve_insert_row(storage, entity_name, fields, now_ms)
  storage.ensure_record_by_key_in_tx(
    @kernel.Cap::mint(),
    tx,
    entity_name,
    key_properties,
    resolved,
    events,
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
  now_ms : Int64,
  extra_eval_fields~ : Array[(String, @driver.SqlValue)] = [],
) -> Map[String, @driver.SqlValue] {
  // 1. Clock-resolved column defaults, ahead of the state machine's
  //    `initial_state_rules`, which must see them. `DefaultValueSpec::Literal`
  //    defaults are applied by the storage layer and are overlaid for rule
  //    evaluation by `materialize_rsm_initial_fields`.
  let with_clock = resolve_clock_defaults(
    clock_default_properties(storage, record_name),
    fields,
    now_ms,
  )
  // 2. State machine initial state and initial version.
  materialize_rsm_initial_fields(
    storage,
    record_name,
    with_clock,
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
  now_ms : Int64,
) -> Array[Map[String, @driver.SqlValue]] {
  // 1. Clock-resolved column defaults (see `resolve_insert_row`); every row of
  //    the batch receives the same `now_ms`.
  let clock_properties = clock_default_properties(storage, record_name)
  let with_clock = rows.map(fn(row) {
    resolve_clock_defaults(clock_properties, row, now_ms)
  })
  // 2. State machine initial state and initial version.
  materialize_rsm_initial_fields_batch(storage, record_name, with_clock)
}

///|
/// Returns `fields` with every property of `clock_properties` the caller left
/// out set to `now_ms`. A key the caller supplied, explicit `Null` included, is
/// kept. `fields` itself is never mutated: without a missing clock property it
/// is returned as is, otherwise a copy is returned.
fn resolve_clock_defaults(
  clock_properties : Array[String],
  fields : Map[String, @driver.SqlValue],
  now_ms : Int64,
) -> Map[String, @driver.SqlValue] {
  let missing = clock_properties.filter(fn(p) { !fields.contains(p) })
  if missing.is_empty() {
    return fields
  }
  let out : Map[String, @driver.SqlValue] = Map([])
  fields.each(fn(k, v) { out.set(k, v) })
  for p in missing {
    out.set(p, @driver.SqlValue::Int(now_ms))
  }
  out
}

///|
/// The properties of `record_name` whose effective declared default is
/// `DefaultValueSpec::NowMs`, i.e. the columns of a new row that the storage
/// layer leaves without a default and the entry resolves from the clock.
///
/// A property's effective default is taken from the same declaration the
/// storage layer takes a `DefaultValueSpec::Literal` default from: the record's
/// own declaration (`declared_properties()`, which includes the
/// `common_properties` of a merged record), and, for a concrete input of a
/// `MergedEntity` or `MergedRelation`, the declarations of the merged records
/// stored in the same physical table, among the input's writable properties.
/// As in the storage layer, the record's own declaration comes first and a
/// declaration without a default does not decide: the first declaration of a
/// property name that carries a default decides.
fn clock_default_properties(
  storage : @storage.ERStorage,
  record_name : String,
) -> Array[String] {
  let decided : Map[String, Bool] = Map([])
  let out : Array[String] = []
  let decide = fn(p : @core.Property) {
    match p.default_value {
      Some(spec) if !decided.contains(p.name) => {
        decided.set(p.name, true)
        if spec == @core.DefaultValueSpec::NowMs {
          out.push(p.name)
        }
      }
      _ => ()
    }
  }
  let schema = storage.schema
  let table_map = storage.table_map(@kernel.Cap::mint())
  match schema.find_entity(record_name) {
    Some(entity) => {
      for p in entity.declared_properties() {
        decide(p)
      }
      match table_map.get_merged_entity_input(record_name) {
        Some(input) =>
          for merged in schema.entities {
            if merged.merged is Some(_) &&
              table_map.resolve_base_entity_name(merged.name) ==
              input.physical_base_name {
              for p in merged.declared_properties() {
                if input.writable_properties.contains(p.name) {
                  decide(p)
                }
              }
            }
          }
        None => ()
      }
    }
    None =>
      match schema.find_relation(record_name) {
        Some(relation) => {
          for p in relation.declared_properties() {
            decide(p)
          }
          match table_map.get_merged_relation_input(record_name) {
            Some(input) =>
              for merged in schema.relations {
                if merged.merged is Some(_) &&
                  table_map.resolve_base_relation_name(merged.name) ==
                  input.physical_base_name {
                  for p in merged.declared_properties() {
                    if input.writable_properties.contains(p.name) {
                      decide(p)
                    }
                  }
                }
              }
            None => ()
          }
        }
        None => ()
      }
  }
  out
}
