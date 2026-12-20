///|
/// Aggregated per-record mutation delta delivered to a `TransactionalAudit` callback
/// immediately before transaction `COMMIT`.
/// Multiple in-transaction frames on the same `(record_name, record_id)` are coalesced
/// into a single first-frame `old_record` to final-frame `record` view with all
/// `@secret` and `SecretPii` fields redacted.
#derive(Eq, Debug)
pub(all) struct AuditRecordDelta {
  record_name : String
  record_id : String
  is_relation : Bool
  kind : @core.MutationEventKind
  old_record : @storage.Record?
  record : @storage.Record?
  changed_keys : Array[String]
}

///|
/// Internal registration entry for a `TransactionalAudit` batch callback.
priv struct TransactionalAuditHandlerEntry {
  name : String
  handler : async (TransactionalAuditContext) -> Unit
}

///|
/// Context passed once before SQL `COMMIT` to each registered `TransactionalAudit`
/// callback. Implements `RecordReader` against the live transaction connection,
/// allows same-transaction `create_fact` / `create_facts_batch` into independent
/// audit tables without recursive audit re-entry, and strictly forbids `NestedDispatch`.
/// Strictly Perceus cycle-free (holds no reference to `Controller`).
pub struct TransactionalAuditContext {
  priv tx : &@driver.TransactionConn
  priv reader : ReadExecutor
  priv storage : @storage.ERStorage
  priv derived_guard : DerivedFieldGuard
  priv touched_secret_values : Array[String]
  interaction_name : String
  event_id : String
  user_id : String?
  interaction_ctx : InteractionContext
  occurred_at_ms : Int64
  /// Clock value for `DefaultValueSpec::NowMs` columns of the rows this context
  /// inserts: `occurred_at_ms` for a dispatch, the reading taken when the
  /// transaction started for a business transaction.
  priv insert_clock_ms : Int64
  isolation : @driver.IsolationLevel
  deltas : Array[AuditRecordDelta]
  interaction_names : Array[String]
  event_ids : Array[String]
  business_transaction_name : String?
}

///|
pub fn TransactionalAuditContext::now_ms(
  self : TransactionalAuditContext,
) -> Int64 {
  self.occurred_at_ms
}

///|
pub fn TransactionalAuditContext::current_isolation(
  self : TransactionalAuditContext,
) -> @driver.IsolationLevel {
  self.isolation
}

///|
pub async fn TransactionalAuditContext::find_one(
  self : TransactionalAuditContext,
  entity_name : String,
  match_exp : @storage.MatchExp,
  query~ : @storage.AttributeQuery = @storage.AttributeQuery::All,
) -> @storage.Record? raise RuntimeError {
  self.reader.find_one(self.storage, entity_name, match_exp, query~)
}

///|
pub async fn TransactionalAuditContext::find_records(
  self : TransactionalAuditContext,
  entity_name : String,
  match_exp~ : @storage.MatchExp = @storage.MatchExp::All,
  query~ : @storage.AttributeQuery = @storage.AttributeQuery::All,
) -> Array[@storage.Record] raise RuntimeError {
  self.reader.find_records(self.storage, entity_name, match_exp~, query~)
}

///|
pub async fn TransactionalAuditContext::find_page(
  self : TransactionalAuditContext,
  entity_name : String,
  match_exp~ : @storage.MatchExp = @storage.MatchExp::All,
  query~ : @storage.AttributeQuery = @storage.AttributeQuery::All,
  order_by~ : Array[@storage.OrderBy] = [],
  page~ : @storage.PageRequest,
  include_total~ : Bool = false,
  include_distance_as~ : String? = None,
  iterative_scan~ : @storage.HnswIterativeScan? = None,
) -> @storage.PageResult raise RuntimeError {
  self.reader.find_page(
    self.storage,
    entity_name,
    match_exp~,
    query~,
    order_by~,
    page~,
    include_total~,
    include_distance_as~,
    iterative_scan~,
  )
}

///|
/// Batch-hydrates cross-entity equi-join lookups onto cloned `records` inside the audit
/// transaction using constant $K$ parameterized SQL queries and automatic Pass 4
/// `@secret`/`@secretPii` redaction.
pub async fn TransactionalAuditContext::hydrate_lookups(
  self : TransactionalAuditContext,
  records : Array[@storage.Record],
  lookups : Array[@storage.EquiJoinLookupSpec],
) -> Array[@storage.Record] raise RuntimeError {
  self.reader.hydrate_lookups(self.storage, records, lookups)
}

///|
pub async fn TransactionalAuditContext::find_relations(
  self : TransactionalAuditContext,
  relation_name : String,
  source_id~ : String? = None,
  target_id~ : String? = None,
) -> Array[@storage.Record] raise RuntimeError {
  self.reader.find_relations(
    self.storage,
    relation_name,
    source_id~,
    target_id~,
  )
}

///|
pub async fn TransactionalAuditContext::count(
  self : TransactionalAuditContext,
  entity_name : String,
  match_exp~ : @storage.MatchExp = @storage.MatchExp::All,
) -> Int64 raise RuntimeError {
  self.reader.count(self.storage, entity_name, match_exp~)
}

///|
pub async fn TransactionalAuditContext::aggregate(
  self : TransactionalAuditContext,
  entity_name : String,
  request : @storage.AggregateRequest,
) -> Array[@storage.AggregateRow] raise RuntimeError {
  self.reader.aggregate(self.storage, entity_name, request)
}

///|
pub async fn TransactionalAuditContext::get_global_value(
  self : TransactionalAuditContext,
  key : String,
) -> @driver.SqlValue? raise RuntimeError {
  self.reader.get_global_value(self.storage, key)
}

///|
/// Inserts a fact row (such as an audit log record) atomically inside the active
/// transaction without recursively re-triggering transactional audit callbacks.
pub async fn TransactionalAuditContext::create_fact(
  self : TransactionalAuditContext,
  entity_name : String,
  data : Map[String, @driver.SqlValue],
) -> @storage.Record raise RuntimeError {
  for
    sv in collect_secret_values_from_fields(
      self.storage.schema.plan(),
      self.storage.table_map,
      entity_name,
      data,
    ) {
    self.touched_secret_values.push(sv)
  }
  self.derived_guard.check_write(entity_name, data)
  let local_events : Array[@storage.RecordMutationEvent] = []
  insert_entity_row_in_tx(
    self.storage,
    self.tx,
    entity_name,
    data,
    local_events,
    self.insert_clock_ms,
  )
}

///|
/// Batch-inserts fact rows (such as audit log entries) atomically inside the active
/// transaction without recursively re-triggering transactional audit callbacks.
pub async fn TransactionalAuditContext::create_facts_batch(
  self : TransactionalAuditContext,
  entity_name : String,
  rows : Array[Map[String, @driver.SqlValue]],
) -> Array[@storage.Record] raise RuntimeError {
  for row in rows {
    for
      sv in collect_secret_values_from_fields(
        self.storage.schema.plan(),
        self.storage.table_map,
        entity_name,
        row,
      ) {
      self.touched_secret_values.push(sv)
    }
    self.derived_guard.check_write(entity_name, row)
  }
  if rows.is_empty() {
    return []
  }
  let local_events : Array[@storage.RecordMutationEvent] = []
  insert_entity_rows_in_tx(
    self.storage,
    self.tx,
    entity_name,
    rows,
    local_events,
    self.insert_clock_ms,
  )
}

///|
/// Explicitly rejects nested `dispatch` calls from within `TransactionalAudit` callbacks.
pub fn TransactionalAuditContext::dispatch(
  self : TransactionalAuditContext,
  nested_interaction_name : String,
  _ctx : InteractionContext,
) -> DispatchResult raise RuntimeError {
  raise RuntimeError::NestedDispatch(
    outer_interaction=self.interaction_name,
    nested_interaction=nested_interaction_name,
    message="Nested dispatch is not supported inside transactional audit callbacks (outer=" +
      self.interaction_name +
      ", nested=" +
      nested_interaction_name +
      ")",
  )
}

///|
pub impl RecordReader for TransactionalAuditContext with fn find_one(
  self,
  entity_name,
  match_exp,
  query~,
) {
  TransactionalAuditContext::find_one(self, entity_name, match_exp, query~)
}

///|
pub impl RecordReader for TransactionalAuditContext with fn find_records(
  self,
  entity_name,
  match_exp~,
  query~,
) {
  TransactionalAuditContext::find_records(self, entity_name, match_exp~, query~)
}

///|
pub impl RecordReader for TransactionalAuditContext with fn find_page(
  self,
  entity_name,
  match_exp~,
  query~,
  order_by~,
  page~,
  include_total~,
) {
  TransactionalAuditContext::find_page(
    self,
    entity_name,
    match_exp~,
    query~,
    order_by~,
    page~,
    include_total~,
  )
}

///|
pub impl RecordReader for TransactionalAuditContext with fn find_relations(
  self,
  relation_name,
  source_id~,
  target_id~,
) {
  TransactionalAuditContext::find_relations(
    self,
    relation_name,
    source_id~,
    target_id~,
  )
}

///|
pub impl RecordReader for TransactionalAuditContext with fn count(
  self,
  entity_name,
  match_exp~,
) {
  TransactionalAuditContext::count(self, entity_name, match_exp~)
}

///|
pub impl RecordReader for TransactionalAuditContext with fn aggregate(
  self,
  entity_name,
  request,
) {
  TransactionalAuditContext::aggregate(self, entity_name, request)
}

///|
pub impl RecordReader for TransactionalAuditContext with fn get_global_value(
  self,
  key,
) {
  TransactionalAuditContext::get_global_value(self, key)
}

///|
pub impl RecordReader for TransactionalAuditContext with fn now_ms(self) {
  TransactionalAuditContext::now_ms(self)
}

///|
/// Registers a transaction-level batch audit callback invoked once immediately before
/// SQL `COMMIT` for any `EventPersistence::TransactionalAudit` interaction dispatch
/// (or any `run_in_business_transaction` containing at least one committed
/// `TransactionalAudit` interaction).
pub fn Controller::register_transactional_audit_callback(
  self : Controller,
  handler : async (TransactionalAuditContext) -> Unit,
  name~ : String = "__transactionalAudit",
) -> Unit {
  self.transactional_audit_callbacks.push({ name, handler, })
}

///|
fn is_transactional_audit_persistence(
  persistence : @core.EventPersistence,
) -> Bool {
  match persistence {
    @core.EventPersistence::TransactionalAudit(..) => true
    _ => false
  }
}

///|
fn is_internal_audit_ignored_record(
  record_name : String,
  extra_ignored : Array[String],
) -> Bool {
  if record_name == @core.interaction_event_entity_name ||
    record_name == @storage.dispatch_idempotency_table_name ||
    record_name == @storage.real_dictionary_table_name ||
    record_name == "_Outbox_" ||
    record_name == "_ScheduledTrigger_" ||
    record_name == "_MigrationManifest_" ||
    record_name == "_MigrationRunState_" ||
    record_name == "_MigrationLock_" {
    return true
  }
  extra_ignored.contains(record_name)
}

///|
fn is_relation_audit_record(
  storage : @storage.ERStorage,
  record_name : String,
) -> Bool {
  if storage.table_map.relations.contains(record_name) {
    return true
  }
  match storage.table_map.views.get(record_name) {
    Some(v) =>
      v.kind
      is (@storage.ViewKind::FilteredRelation
      | @storage.ViewKind::MergedRelation)
    None => false
  }
}

///|
priv enum CoalescedAuditDeltaState {
  Created(@storage.Record?, Array[String])
  Updated(@storage.Record?, @storage.Record?, Array[String])
  Deleted(@storage.Record?)
  Eliminated
}

///|
priv struct CoalescedAuditEntry {
  record_name : String
  record_id : String
  is_relation : Bool
  mut state : CoalescedAuditDeltaState
}

///|
fn append_unique_keys(dst : Array[String], src : Array[String]) -> Unit {
  for k in src {
    if !dst.contains(k) {
      dst.push(k)
    }
  }
}

///|
fn collect_diff_keys_between_records(
  old_rec : @storage.Record?,
  new_rec : @storage.Record?,
  hint_keys : Array[String],
) -> Array[String] {
  let keys : Array[String] = []
  append_unique_keys(keys, hint_keys)
  match (old_rec, new_rec) {
    (Some(o), Some(n)) => {
      o.fields.each(fn(k, ov) {
        if n.fields.get(k) != Some(ov) && !keys.contains(k) {
          keys.push(k)
        }
      })
      n.fields.each(fn(k, nv) {
        if o.fields.get(k) != Some(nv) && !keys.contains(k) {
          keys.push(k)
        }
      })
    }
    _ => ()
  }
  keys
}

///|
/// Coalesces multi-frame in-transaction mutations by `(record_name, record_id)` in
/// first-appearance order after filtering internal framework records and applying
/// `@secret`/`SecretPii` redaction:
/// - `Create + Update -> Create(None, final)`
/// - `Create + Delete -> net eliminate`
/// - `Update + Update -> Update(first_old, final, union_keys)`
/// - `Update + Delete -> Delete(first_old, None)`
fn Controller::aggregate_audit_deltas(
  self : Controller,
  raw_events : Array[@storage.RecordMutationEvent],
  extra_ignored_record_names~ : Array[String] = [],
) -> Array[AuditRecordDelta] {
  let redacted = self.redact_mutation_events(raw_events)
  let order : Array[String] = []
  let by_key : Map[String, CoalescedAuditEntry] = Map([])
  for ev in redacted {
    if is_internal_audit_ignored_record(
        ev.record_name,
        extra_ignored_record_names,
      ) {
      continue
    }
    let key = ev.record_name + "\u0000" + ev.record_id
    match by_key.get(key) {
      None => {
        let init_state : CoalescedAuditDeltaState = match ev.kind {
          @core.MutationEventKind::Create =>
            CoalescedAuditDeltaState::Created(ev.record, ev.changed_keys.copy())
          @core.MutationEventKind::Update | @core.MutationEventKind::Any =>
            CoalescedAuditDeltaState::Updated(
              ev.old_record,
              ev.record,
              ev.changed_keys.copy(),
            )
          @core.MutationEventKind::Delete =>
            CoalescedAuditDeltaState::Deleted(ev.old_record)
        }
        order.push(key)
        by_key.set(key, {
          record_name: ev.record_name,
          record_id: ev.record_id,
          is_relation: is_relation_audit_record(self.storage, ev.record_name),
          state: init_state,
        })
      }
      Some(entry) =>
        entry.state = match (entry.state, ev.kind) {
          (
            CoalescedAuditDeltaState::Created(_, keys),
            @core.MutationEventKind::Update
            | @core.MutationEventKind::Any,
          ) => {
            append_unique_keys(keys, ev.changed_keys)
            CoalescedAuditDeltaState::Created(ev.record, keys)
          }
          (
            CoalescedAuditDeltaState::Created(_, _),
            @core.MutationEventKind::Delete,
          ) => CoalescedAuditDeltaState::Eliminated
          (
            CoalescedAuditDeltaState::Created(_, keys),
            @core.MutationEventKind::Create,
          ) => {
            append_unique_keys(keys, ev.changed_keys)
            CoalescedAuditDeltaState::Created(ev.record, keys)
          }
          (
            CoalescedAuditDeltaState::Updated(first_old, _, keys),
            @core.MutationEventKind::Update
            | @core.MutationEventKind::Any
            | @core.MutationEventKind::Create,
          ) => {
            append_unique_keys(keys, ev.changed_keys)
            CoalescedAuditDeltaState::Updated(first_old, ev.record, keys)
          }
          (
            CoalescedAuditDeltaState::Updated(first_old, _, _),
            @core.MutationEventKind::Delete,
          ) => CoalescedAuditDeltaState::Deleted(first_old)
          (
            CoalescedAuditDeltaState::Deleted(first_old),
            @core.MutationEventKind::Create
            | @core.MutationEventKind::Update
            | @core.MutationEventKind::Any,
          ) => {
            let keys = collect_diff_keys_between_records(
              first_old,
              ev.record,
              ev.changed_keys,
            )
            CoalescedAuditDeltaState::Updated(first_old, ev.record, keys)
          }
          (
            CoalescedAuditDeltaState::Deleted(first_old),
            @core.MutationEventKind::Delete,
          ) => CoalescedAuditDeltaState::Deleted(first_old)
          (
            CoalescedAuditDeltaState::Eliminated,
            @core.MutationEventKind::Create
            | @core.MutationEventKind::Update
            | @core.MutationEventKind::Any,
          ) =>
            CoalescedAuditDeltaState::Created(ev.record, ev.changed_keys.copy())
          (CoalescedAuditDeltaState::Eliminated, @core.MutationEventKind::Delete
          ) => CoalescedAuditDeltaState::Eliminated
        }
    }
  }
  let out : Array[AuditRecordDelta] = []
  for key in order {
    match by_key.get(key) {
      Some(entry) =>
        match entry.state {
          CoalescedAuditDeltaState::Created(rec, keys) =>
            out.push({
              record_name: entry.record_name,
              record_id: entry.record_id,
              is_relation: entry.is_relation,
              kind: @core.MutationEventKind::Create,
              old_record: None,
              record: rec,
              changed_keys: keys,
            })
          CoalescedAuditDeltaState::Updated(first_old, rec, keys) =>
            out.push({
              record_name: entry.record_name,
              record_id: entry.record_id,
              is_relation: entry.is_relation,
              kind: @core.MutationEventKind::Update,
              old_record: first_old,
              record: rec,
              changed_keys: keys,
            })
          CoalescedAuditDeltaState::Deleted(first_old) =>
            out.push({
              record_name: entry.record_name,
              record_id: entry.record_id,
              is_relation: entry.is_relation,
              kind: @core.MutationEventKind::Delete,
              old_record: first_old,
              record: None,
              changed_keys: [],
            })
          CoalescedAuditDeltaState::Eliminated => ()
        }
      None => ()
    }
  }
  out
}

///|
async fn Controller::run_transactional_audit_callbacks_in_tx(
  self : Controller,
  tx : &@driver.TransactionConn,
  interaction_name : String,
  event_id : String,
  user_id : String?,
  interaction_ctx : InteractionContext,
  occurred_at_ms : Int64,
  isolation : @driver.IsolationLevel,
  raw_events : Array[@storage.RecordMutationEvent],
  secret_keys : Map[String, Bool],
  secret_values : Array[String],
  extra_ignored_record_names~ : Array[String] = [],
  interaction_names~ : Array[String] = [],
  event_ids~ : Array[String] = [],
  business_transaction_name~ : String? = None,
  insert_clock_ms~ : Int64? = None,
) -> Unit raise RuntimeError {
  if self.transactional_audit_callbacks.is_empty() {
    return
  }
  let deltas = self.aggregate_audit_deltas(
    raw_events,
    extra_ignored_record_names~,
  )
  let clean_ctx = redact_interaction_context_secrets(
    interaction_ctx, secret_keys,
  )
  let eff_names = if interaction_names.is_empty() {
    [interaction_name]
  } else {
    interaction_names.copy()
  }
  let eff_event_ids = if event_ids.is_empty() {
    if event_id.length() > 0 {
      [event_id]
    } else {
      []
    }
  } else {
    event_ids.copy()
  }
  let audit_ctx : TransactionalAuditContext = {
    tx,
    reader: ReadExecutor::Tx(tx),
    storage: self.storage,
    derived_guard: self.derived_guard,
    touched_secret_values: secret_values,
    interaction_name,
    event_id,
    user_id,
    interaction_ctx: clean_ctx,
    occurred_at_ms,
    insert_clock_ms: insert_clock_ms.unwrap_or(occurred_at_ms),
    isolation,
    deltas,
    interaction_names: eff_names,
    event_ids: eff_event_ids,
    business_transaction_name,
  }
  for entry in self.transactional_audit_callbacks {
    let _ = entry.name
    (entry.handler)(audit_ctx) catch {
      err => {
        collect_secret_values_from_events(
          self.schema.plan(),
          self.storage.table_map,
          raw_events,
          secret_values,
        )
        raise sanitize_runtime_error_with_keys(
          lift_runtime_error(interaction_name, err),
          secret_keys,
          secret_values,
        )
      }
    }
  }
}
