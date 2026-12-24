///|
/// Lifecycle status of a durable `_ScheduledTrigger_` row.
#derive(Eq, Debug)
pub(all) enum ScheduledTriggerStatus {
  Pending
  Leased
  Fired
  Cancelled
  StaleFenceSkipped
  DeadLetter
}

///|
/// Encodes `ScheduledTriggerStatus` to its canonical database text representation.
pub fn ScheduledTriggerStatus::to_db_string(
  self : ScheduledTriggerStatus,
) -> String {
  match self {
    Pending => "pending"
    Leased => "leased"
    Fired => "fired"
    Cancelled => "cancelled"
    StaleFenceSkipped => "stale_fence_skipped"
    DeadLetter => "dead_letter"
  }
}

///|
/// Decodes a canonical database status string into `ScheduledTriggerStatus`.
/// Unknown strings return `None` so callers fail closed.
pub fn ScheduledTriggerStatus::from_db_string(
  raw : String,
) -> ScheduledTriggerStatus? {
  match raw {
    "pending" => Some(Pending)
    "leased" => Some(Leased)
    "fired" => Some(Fired)
    "cancelled" => Some(Cancelled)
    "stale_fence_skipped" => Some(StaleFenceSkipped)
    "dead_letter" => Some(DeadLetter)
    _ => None
  }
}

///|
/// Returns true when the trigger status is terminal (`Fired`, `Cancelled`,
/// `StaleFenceSkipped`, or `DeadLetter`).
pub fn ScheduledTriggerStatus::is_terminal(
  self : ScheduledTriggerStatus,
) -> Bool {
  match self {
    Fired | Cancelled | StaleFenceSkipped | DeadLetter => true
    Pending | Leased => false
  }
}

///|
/// Unified three-source trigger kind stored in `_ScheduledTrigger_`.
#derive(Eq, Debug)
pub(all) enum ScheduledTriggerKind {
  Spec
  RealTime
  ExternalProcessTimeout
}

///|
/// Encodes `ScheduledTriggerKind` to its canonical database string.
pub fn ScheduledTriggerKind::to_db_string(
  self : ScheduledTriggerKind,
) -> String {
  match self {
    Spec => "spec"
    RealTime => "realtime"
    ExternalProcessTimeout => "external_process_timeout"
  }
}

///|
/// Decodes a canonical database `trigger_kind` string. Unknown strings return `None`.
pub fn ScheduledTriggerKind::from_db_string(
  raw : String,
) -> ScheduledTriggerKind? {
  match raw {
    "spec" => Some(Spec)
    "realtime" => Some(RealTime)
    "external_process_timeout" => Some(ExternalProcessTimeout)
    _ => None
  }
}

///|
/// Persisted row loaded from the durable `_ScheduledTrigger_` table.
#derive(Eq, Debug)
pub(all) struct ScheduledTriggerEntry {
  id : Int64
  trigger_key : String
  trigger_kind : ScheduledTriggerKind
  spec_name : String
  host_entity : String
  record_id : String
  generation_fence : Int64
  due_at_ms : Int64
  payload : Json
  status : ScheduledTriggerStatus
  attempts : Int32
  lease_owner : String?
  lease_expires_at_ms : Int64?
  last_error : String?
  created_at_ms : Int64
  updated_at_ms : Int64
  fired_at_ms : Int64?
}

///|
/// Per-trigger execution outcome returned by `drain_due_triggers`.
#derive(Eq, Debug)
pub(all) enum DrainTriggerOutcome {
  Fired(
    trigger_id~ : Int64,
    trigger_key~ : String,
    trigger_kind~ : ScheduledTriggerKind,
    spec_name~ : String,
    host_entity~ : String,
    record_id~ : String,
    generation_fence~ : Int64,
    mutation_count~ : Int32,
  )
  StaleFenceSkipped(
    trigger_id~ : Int64,
    trigger_key~ : String,
    trigger_kind~ : ScheduledTriggerKind,
    spec_name~ : String,
    host_entity~ : String,
    record_id~ : String,
    expected_fence~ : Int64,
    actual_fence~ : Int64?,
    reason~ : String,
  )
  FailedRetry(
    trigger_id~ : Int64,
    trigger_key~ : String,
    attempts~ : Int32,
    next_due_at_ms~ : Int64,
    error~ : String,
  )
  MovedToDeadLetter(
    trigger_id~ : Int64,
    trigger_key~ : String,
    attempts~ : Int32,
    error~ : String,
  )
  Rescheduled(
    trigger_id~ : Int64,
    trigger_key~ : String,
    trigger_kind~ : ScheduledTriggerKind,
    spec_name~ : String,
    host_entity~ : String,
    record_id~ : String,
    next_due_at_ms~ : Int64,
  )
}

///|
/// Durable `_ScheduledTrigger_` engine.
/// Strictly Perceus cycle-free (never holds a back-reference to `@runtime.Controller`).
pub struct ScheduledTriggerEngine {
  priv schema : EngineSchema
  priv clock : &@runtime.Clock
  priv lease_timeout_ms : Int64
  priv max_retries : Int32
  priv retry_backoff_ms : Int64
  priv tx_timestamps : Map[Int64, Int64]
  priv mut storage_cache : @storage.ERStorage?
}

///|
/// Creates a standalone `ScheduledTriggerEngine` bound to a compiled `Schema`. It goes by that
/// very value, not a copy; nothing in it can be changed.
pub fn ScheduledTriggerEngine::new(
  schema : @core.Schema,
  clock~ : &@runtime.Clock = @runtime.SystemClock::new(),
  lease_timeout_ms~ : Int64 = 30000L,
  max_retries~ : Int32 = 5,
  retry_backoff_ms~ : Int64 = 1000L,
) -> ScheduledTriggerEngine {
  {
    schema: EngineSchema::new("ScheduledTriggerEngine", schema),
    clock,
    lease_timeout_ms: if lease_timeout_ms > 0L {
      lease_timeout_ms
    } else {
      30000L
    },
    max_retries: if max_retries >= 0 {
      max_retries
    } else {
      0
    },
    retry_backoff_ms: if retry_backoff_ms > 0L {
      retry_backoff_ms
    } else {
      1000L
    },
    tx_timestamps: Map([]),
    storage_cache: None,
  }
}

///|
/// Attaches this `ScheduledTriggerEngine` to `controller` as a `@runtime.RuntimeHook`.
/// An engine whose schema does not say the same as `controller.schema` is
/// registered to refuse, as described at `OutboxEngine::attach`.
///
/// While it keeps a timer for a computation, the other writes and reads of that computation wait
/// for it. Given to `register_hook` instead, by itself or in a hook that hands on to it, it is one
/// hook of the application more, and they are refused.
pub fn ScheduledTriggerEngine::attach(
  self : ScheduledTriggerEngine,
  controller : @runtime.Controller,
) -> Unit {
  let bound = { ..self, schema: self.schema.attached_to(controller.schema), }
  controller.register_engine_hook(@kernel.Cap::mint(), bound)
}

///|
/// This engine as it works for `controller` alone.
fn ScheduledTriggerEngine::bound_to(
  self : ScheduledTriggerEngine,
  controller : @runtime.Controller,
) -> ScheduledTriggerEngine {
  { ..self, schema: self.schema.bound_to(controller.schema), }
}

///|
fn scheduled_trigger_spec_key(spec_name : String, record_id : String) -> String {
  "spec:" + spec_name + ":" + record_id
}

///|
fn scheduled_trigger_select_columns_sql(
  d : @driver.Dialect,
  table_alias : String,
) -> String {
  let p = if table_alias.length() > 0 { table_alias + "." } else { "" }
  p +
  d.quote_identifier("id") +
  ", " +
  p +
  d.quote_identifier("trigger_key") +
  ", " +
  p +
  d.quote_identifier("trigger_kind") +
  ", " +
  p +
  d.quote_identifier("spec_name") +
  ", " +
  p +
  d.quote_identifier("host_entity") +
  ", " +
  p +
  d.quote_identifier("record_id") +
  ", " +
  p +
  d.quote_identifier("generation_fence") +
  ", " +
  p +
  d.quote_identifier("due_at_ms") +
  ", " +
  p +
  d.quote_identifier("payload_json") +
  ", " +
  p +
  d.quote_identifier("status") +
  ", " +
  p +
  d.quote_identifier("attempts") +
  ", " +
  p +
  d.quote_identifier("lease_owner") +
  ", " +
  p +
  d.quote_identifier("lease_expires_at_ms") +
  ", " +
  p +
  d.quote_identifier("last_error") +
  ", " +
  p +
  d.quote_identifier("created_at_ms") +
  ", " +
  p +
  d.quote_identifier("updated_at_ms") +
  ", " +
  p +
  d.quote_identifier("fired_at_ms")
}

///|
fn decode_scheduled_trigger_row(
  row : @driver.SqlRow,
) -> ScheduledTriggerEntry raise @storage.StorageError {
  let req_int = fn(col : String) -> Int64 raise @storage.StorageError {
    match row.get(col) {
      Some(@driver.SqlValue::Int(i)) => i
      _ =>
        raise @storage.StorageError::InvalidRecord(
          "scheduled trigger row missing Int column '" + col + "'",
        )
    }
  }
  let opt_int = fn(col : String) -> Int64? {
    match row.get(col) {
      Some(@driver.SqlValue::Int(i)) => Some(i)
      _ => None
    }
  }
  let req_text = fn(col : String) -> String raise @storage.StorageError {
    match row.get(col) {
      Some(@driver.SqlValue::Text(s)) => s
      _ =>
        raise @storage.StorageError::InvalidRecord(
          "scheduled trigger row missing Text column '" + col + "'",
        )
    }
  }
  let opt_text = fn(col : String) -> String? {
    match row.get(col) {
      Some(@driver.SqlValue::Text(s)) => Some(s)
      _ => None
    }
  }
  let kind_raw = req_text("trigger_kind")
  let trigger_kind = match ScheduledTriggerKind::from_db_string(kind_raw) {
    Some(k) => k
    None =>
      raise @storage.StorageError::InvalidRecord(
        "unknown scheduled trigger kind '" + kind_raw + "'",
      )
  }
  let status_raw = req_text("status")
  let status = match ScheduledTriggerStatus::from_db_string(status_raw) {
    Some(st) => st
    None =>
      raise @storage.StorageError::InvalidRecord(
        "unknown scheduled trigger status '" + status_raw + "'",
      )
  }
  let payload_raw = req_text("payload_json")
  let payload = @text.parse_json(payload_raw) catch {
    err =>
      raise @storage.StorageError::InvalidRecord(
        "corrupt scheduled trigger payload_json: " + err.to_string(),
      )
  }
  {
    id: req_int("id"),
    trigger_key: req_text("trigger_key"),
    trigger_kind,
    spec_name: req_text("spec_name"),
    host_entity: req_text("host_entity"),
    record_id: req_text("record_id"),
    generation_fence: req_int("generation_fence"),
    due_at_ms: req_int("due_at_ms"),
    payload,
    status,
    attempts: req_int("attempts").to_int(),
    lease_owner: opt_text("lease_owner"),
    lease_expires_at_ms: opt_int("lease_expires_at_ms"),
    last_error: opt_text("last_error"),
    created_at_ms: req_int("created_at_ms"),
    updated_at_ms: req_int("updated_at_ms"),
    fired_at_ms: opt_int("fired_at_ms"),
  }
}

///|
fn sort_scheduled_triggers_fifo(entries : Array[ScheduledTriggerEntry]) -> Unit {
  entries.sort_by(fn(a, b) {
    let c = a.due_at_ms.compare(b.due_at_ms)
    if c != 0 {
      c
    } else {
      a.id.compare(b.id)
    }
  })
}

///|
/// Idempotently upserts a `_ScheduledTrigger_` row inside an active SQL transaction.
/// On conflict with `trigger_key`, refreshes `due_at_ms`, `generation_fence`, `payload_json`,
/// resets `status` to `'pending'`, `attempts` to `0`, and clears lease/error/fired fields.
async fn upsert_scheduled_trigger_in_tx(
  tx : &@driver.TransactionConn,
  trigger_key~ : String,
  trigger_kind~ : ScheduledTriggerKind,
  spec_name~ : String,
  host_entity~ : String,
  record_id~ : String,
  generation_fence~ : Int64,
  due_at_ms~ : Int64,
  payload_json~ : String,
  now_ms~ : Int64,
) -> Unit raise @runtime.RuntimeError {
  let d = tx.dialect()
  let qtable = d.quote_identifier(scheduled_trigger_table_name)
  let pending_str = ScheduledTriggerStatus::Pending.to_db_string()
  let sql = "INSERT INTO " +
    qtable +
    " (" +
    d.quote_identifier("trigger_key") +
    ", " +
    d.quote_identifier("trigger_kind") +
    ", " +
    d.quote_identifier("spec_name") +
    ", " +
    d.quote_identifier("host_entity") +
    ", " +
    d.quote_identifier("record_id") +
    ", " +
    d.quote_identifier("generation_fence") +
    ", " +
    d.quote_identifier("due_at_ms") +
    ", " +
    d.quote_identifier("payload_json") +
    ", " +
    d.quote_identifier("status") +
    ", " +
    d.quote_identifier("attempts") +
    ", " +
    d.quote_identifier("lease_owner") +
    ", " +
    d.quote_identifier("lease_expires_at_ms") +
    ", " +
    d.quote_identifier("last_error") +
    ", " +
    d.quote_identifier("dispatch_progress_json") +
    ", " +
    d.quote_identifier("created_at_ms") +
    ", " +
    d.quote_identifier("updated_at_ms") +
    ", " +
    d.quote_identifier("fired_at_ms") +
    ") VALUES (" +
    d.placeholder(1) +
    ", " +
    d.placeholder(2) +
    ", " +
    d.placeholder(3) +
    ", " +
    d.placeholder(4) +
    ", " +
    d.placeholder(5) +
    ", " +
    d.placeholder(6) +
    ", " +
    d.placeholder(7) +
    ", " +
    d.placeholder(8) +
    ", " +
    d.placeholder(9) +
    ", 0, NULL, NULL, NULL, NULL, " +
    d.placeholder(10) +
    ", " +
    d.placeholder(11) +
    ", NULL) ON CONFLICT (" +
    d.quote_identifier("trigger_key") +
    ") DO UPDATE SET " +
    d.quote_identifier("trigger_kind") +
    " = EXCLUDED." +
    d.quote_identifier("trigger_kind") +
    ", " +
    d.quote_identifier("spec_name") +
    " = EXCLUDED." +
    d.quote_identifier("spec_name") +
    ", " +
    d.quote_identifier("host_entity") +
    " = EXCLUDED." +
    d.quote_identifier("host_entity") +
    ", " +
    d.quote_identifier("record_id") +
    " = EXCLUDED." +
    d.quote_identifier("record_id") +
    ", " +
    d.quote_identifier("generation_fence") +
    " = EXCLUDED." +
    d.quote_identifier("generation_fence") +
    ", " +
    d.quote_identifier("due_at_ms") +
    " = EXCLUDED." +
    d.quote_identifier("due_at_ms") +
    ", " +
    d.quote_identifier("payload_json") +
    " = EXCLUDED." +
    d.quote_identifier("payload_json") +
    ", " +
    d.quote_identifier("status") +
    " = EXCLUDED." +
    d.quote_identifier("status") +
    ", " +
    d.quote_identifier("attempts") +
    " = 0, " +
    d.quote_identifier("lease_owner") +
    " = NULL, " +
    d.quote_identifier("lease_expires_at_ms") +
    " = NULL, " +
    d.quote_identifier("last_error") +
    " = NULL, " +
    d.quote_identifier("dispatch_progress_json") +
    " = NULL, " +
    d.quote_identifier("updated_at_ms") +
    " = EXCLUDED." +
    d.quote_identifier("updated_at_ms") +
    ", " +
    d.quote_identifier("fired_at_ms") +
    " = NULL"

  let _ = tx.execute(sql, [
    @driver.SqlValue::Text(trigger_key),
    @driver.SqlValue::Text(trigger_kind.to_db_string()),
    @driver.SqlValue::Text(spec_name),
    @driver.SqlValue::Text(host_entity),
    @driver.SqlValue::Text(record_id),
    @driver.SqlValue::Int(generation_fence),
    @driver.SqlValue::Int(due_at_ms),
    @driver.SqlValue::Text(payload_json),
    @driver.SqlValue::Text(pending_str),
    @driver.SqlValue::Int(now_ms),
    @driver.SqlValue::Int(now_ms),
  ]) catch {
    err => raise @runtime.RuntimeError::Driver(err)
  }
}

///|
/// Cancels any `pending` `_ScheduledTrigger_` row matching `trigger_key`.
/// Structurally preserves `leased` rows under exclusive worker ownership (exclusive active-lease ownership):
/// only explicit `ScheduledTriggerEngine::cancel_trigger` revokes an active lease directly,
/// while external concurrent business transactions that invalidate a leased host are
/// resolved authoritatively via in-tx precondition verification in the owning worker.
async fn cancel_scheduled_trigger_by_key_in_tx(
  tx : &@driver.TransactionConn,
  trigger_key : String,
  now_ms : Int64,
) -> Int64 raise @runtime.RuntimeError {
  let d = tx.dialect()
  let qtable = d.quote_identifier(scheduled_trigger_table_name)
  let sql = "UPDATE " +
    qtable +
    " SET " +
    d.quote_identifier("status") +
    " = " +
    d.placeholder(1) +
    ", " +
    d.quote_identifier("lease_owner") +
    " = NULL, " +
    d.quote_identifier("lease_expires_at_ms") +
    " = NULL, " +
    d.quote_identifier("dispatch_progress_json") +
    " = NULL, " +
    d.quote_identifier("updated_at_ms") +
    " = " +
    d.placeholder(2) +
    " WHERE " +
    d.quote_identifier("trigger_key") +
    " = " +
    d.placeholder(3) +
    " AND " +
    d.quote_identifier("status") +
    " = " +
    d.placeholder(4)
  let res = tx.execute(sql, [
    @driver.SqlValue::Text(ScheduledTriggerStatus::Cancelled.to_db_string()),
    @driver.SqlValue::Int(now_ms),
    @driver.SqlValue::Text(trigger_key),
    @driver.SqlValue::Text(ScheduledTriggerStatus::Pending.to_db_string()),
  ]) catch {
    err => raise @runtime.RuntimeError::Driver(err)
  }
  res.rows_affected
}

///|
/// Updates `payload_json` on an already-`pending` trigger row without altering its status or due time.
async fn refresh_pending_trigger_payload_in_tx(
  tx : &@driver.TransactionConn,
  trigger_key : String,
  payload_json : String,
  now_ms : Int64,
) -> Unit raise @runtime.RuntimeError {
  let d = tx.dialect()
  let qtable = d.quote_identifier(scheduled_trigger_table_name)
  let sql = "UPDATE " +
    qtable +
    " SET " +
    d.quote_identifier("payload_json") +
    " = " +
    d.placeholder(1) +
    ", " +
    d.quote_identifier("updated_at_ms") +
    " = " +
    d.placeholder(2) +
    " WHERE " +
    d.quote_identifier("trigger_key") +
    " = " +
    d.placeholder(3) +
    " AND " +
    d.quote_identifier("status") +
    " = " +
    d.placeholder(4)
  let _ = tx.execute(sql, [
    @driver.SqlValue::Text(payload_json),
    @driver.SqlValue::Int(now_ms),
    @driver.SqlValue::Text(trigger_key),
    @driver.SqlValue::Text(ScheduledTriggerStatus::Pending.to_db_string()),
  ]) catch {
    err => raise @runtime.RuntimeError::Driver(err)
  }
}

///|
fn read_int64_field_opt(
  fields : Map[String, @driver.SqlValue],
  prop : String,
) -> Int64? {
  match fields.get(prop) {
    Some(@driver.SqlValue::Int(i)) => Some(i)
    _ => None
  }
}

///|
fn read_fence_field_val(
  fields : Map[String, @driver.SqlValue],
  fence_property : String?,
) -> Int64 {
  match fence_property {
    Some(fp) => read_int64_field_opt(fields, fp).unwrap_or(0L)
    None => 0L
  }
}

///|
fn collect_bool_exp_root_keys(
  expr : @core.BoolExp,
  out : Array[String],
) -> Unit {
  match expr {
    @core.BoolExp::True | @core.BoolExp::False => ()
    @core.BoolExp::And(a, b) | @core.BoolExp::Or(a, b) => {
      collect_bool_exp_root_keys(a, out)
      collect_bool_exp_root_keys(b, out)
    }
    @core.BoolExp::Not(inner) => collect_bool_exp_root_keys(inner, out)
    @core.BoolExp::Atom(atom) => {
      let segs = split_dotted_path(atom.key)
      if segs.length() > 0 && !out.contains(segs[0]) {
        out.push(segs[0])
      }
    }
    @core.BoolExp::FieldRef(lhs~, rhs~, ..) => {
      let lsegs = split_dotted_path(lhs)
      if lsegs.length() > 0 && !out.contains(lsegs[0]) {
        out.push(lsegs[0])
      }
      let rsegs = split_dotted_path(rhs)
      if rsegs.length() > 0 && !out.contains(rsegs[0]) {
        out.push(rsegs[0])
      }
    }
    @core.BoolExp::HierarchyMatch(parent_key~, ..) =>
      if !out.contains(parent_key) {
        out.push(parent_key)
      }
    @core.BoolExp::Exists(join_pairs~, ..)
    | @core.BoolExp::NotExists(join_pairs~, ..) =>
      for pair in join_pairs {
        let segs = split_dotted_path(pair.host_property)
        if segs.length() > 0 && !out.contains(segs[0]) {
          out.push(segs[0])
        }
      }
  }
}

///|
fn ScheduledTriggerEngine::resolve_storage_for_tx(
  self : ScheduledTriggerEngine,
  tx : &@driver.TransactionConn,
  schema : @core.Schema,
) -> @storage.ERStorage {
  match self.storage_cache {
    Some(s) if s.dialect == tx.dialect() => s
    _ => @storage.ERStorage::new(schema, tx.dialect())
  }
}

///|
fn spec_has_non_local_match_exp(
  table_map : @storage.EntityToTableMap,
  spec : @core.ScheduledTriggerSpec,
) -> Bool {
  match spec.match_exp {
    None => false
    Some(expr) => {
      let base_ent = table_map.resolve_base_entity_name(spec.host_entity)
      match table_map.get_entity(base_ent) {
        Some(mapping) =>
          !@storage.is_local_only_match_exp(
            mapping,
            @storage.bool_exp_to_match_exp(expr),
          )
        None => false
      }
    }
  }
}

///|
fn collect_bool_exp_related_entities(
  table_map : @storage.EntityToTableMap,
  host_entity : String,
  expr : @core.BoolExp,
  out : Array[String],
) -> Unit {
  match expr {
    @core.BoolExp::True | @core.BoolExp::False => ()
    @core.BoolExp::And(a, b) | @core.BoolExp::Or(a, b) => {
      collect_bool_exp_related_entities(table_map, host_entity, a, out)
      collect_bool_exp_related_entities(table_map, host_entity, b, out)
    }
    @core.BoolExp::Not(inner) =>
      collect_bool_exp_related_entities(table_map, host_entity, inner, out)
    @core.BoolExp::HierarchyMatch(..) => {
      let base_ent = table_map.resolve_base_entity_name(host_entity)
      if !out.contains(base_ent) {
        out.push(base_ent)
      }
    }
    @core.BoolExp::Exists(target_entity~, join_pairs~, filter~)
    | @core.BoolExp::NotExists(target_entity~, join_pairs~, filter~) => {
      let base_target = table_map.resolve_base_entity_name(target_entity)
      if !out.contains(base_target) {
        out.push(base_target)
      }
      for pair in join_pairs {
        let segs = split_dotted_path(pair.host_property)
        if segs.length() > 1 {
          let mut cur_ent = table_map.resolve_base_entity_name(host_entity)
          for i = 0; i < segs.length() - 1; i = i + 1 {
            match table_map.get_relation_endpoint(cur_ent, segs[i]) {
              Some(ep) => {
                if !out.contains(ep.relation_name) {
                  out.push(ep.relation_name)
                }
                let next_ent = table_map.resolve_base_entity_name(
                  ep.target_entity,
                )
                if !out.contains(next_ent) {
                  out.push(next_ent)
                }
                cur_ent = next_ent
              }
              None => break
            }
          }
        }
      }
      collect_bool_exp_related_entities(table_map, target_entity, filter, out)
    }
    @core.BoolExp::FieldRef(lhs~, rhs~, ..) =>
      for path in [lhs, rhs] {
        let segs = split_dotted_path(path)
        if segs.length() <= 1 {
          continue
        }
        let mut cur_ent = table_map.resolve_base_entity_name(host_entity)
        for i = 0; i < segs.length() - 1; i = i + 1 {
          match table_map.get_relation_endpoint(cur_ent, segs[i]) {
            Some(ep) => {
              if !out.contains(ep.relation_name) {
                out.push(ep.relation_name)
              }
              let target_base = table_map.resolve_base_entity_name(
                ep.target_entity,
              )
              if !out.contains(target_base) {
                out.push(target_base)
              }
              cur_ent = target_base
            }
            None => break
          }
        }
      }
    @core.BoolExp::Atom(atom) => {
      let segs = split_dotted_path(atom.key)
      if segs.length() <= 1 {
        return
      }
      let mut cur_ent = table_map.resolve_base_entity_name(host_entity)
      for i = 0; i < segs.length() - 1; i = i + 1 {
        match table_map.get_relation_endpoint(cur_ent, segs[i]) {
          Some(ep) => {
            if !out.contains(ep.relation_name) {
              out.push(ep.relation_name)
            }
            let target_base = table_map.resolve_base_entity_name(
              ep.target_entity,
            )
            if !out.contains(target_base) {
              out.push(target_base)
            }
            cur_ent = target_base
          }
          None => break
        }
      }
    }
  }
}

///|
fn any_trigger_control_key_changed(
  table_map : @storage.EntityToTableMap,
  spec : @core.ScheduledTriggerSpec,
  changed_keys : Array[String],
) -> Bool {
  if changed_keys.contains(spec.due_at_property) {
    return true
  }
  match spec.fence_property {
    Some(fp) if changed_keys.contains(fp) => return true
    _ => ()
  }
  match spec.match_exp {
    Some(expr) => {
      let base_ent = table_map.resolve_base_entity_name(spec.host_entity)
      let keys : Array[String] = []
      collect_bool_exp_root_keys(expr, keys)
      for k in keys {
        if changed_keys.contains(k) {
          return true
        }
        match table_map.get_relation_endpoint(base_ent, k) {
          Some(ep) => {
            let base_rel = table_map.resolve_base_relation_name(
              ep.relation_name,
            )
            match table_map.get_relation(base_rel) {
              Some(rm) =>
                match rm.layout {
                  @storage.RelationLayout::InlineForeignKey(fk_property~, ..) =>
                    if changed_keys.contains(fk_property) {
                      return true
                    }
                  _ => ()
                }
              None => ()
            }
          }
          None => ()
        }
      }
    }
    None => ()
  }
  false
}

///|
async fn lookup_trigger_status_by_key_in_tx(
  tx : &@driver.TransactionConn,
  trigger_key : String,
) -> ScheduledTriggerStatus? raise @runtime.RuntimeError {
  let d = tx.dialect()
  let qtable = d.quote_identifier(scheduled_trigger_table_name)
  let sql = "SELECT " +
    d.quote_identifier("status") +
    " FROM " +
    qtable +
    " WHERE " +
    d.quote_identifier("trigger_key") +
    " = " +
    d.placeholder(1)
  let rows = tx.query(sql, [@driver.SqlValue::Text(trigger_key)]) catch {
    err => raise @runtime.RuntimeError::Driver(err)
  }
  if rows.length() == 0 {
    return None
  }
  match rows[0].get("status") {
    Some(@driver.SqlValue::Text(s)) => ScheduledTriggerStatus::from_db_string(s)
    _ => None
  }
}

///|
fn any_trigger_payload_key_changed(
  spec : @core.ScheduledTriggerSpec,
  changed_keys : Array[String],
) -> Bool {
  for pf in spec.payload_fields {
    let segs = split_dotted_path(pf)
    if segs.length() > 0 && changed_keys.contains(segs[0]) {
      return true
    }
  }
  false
}

///|
fn build_scheduled_trigger_payload_json(
  schema : @core.Schema,
  table_map : @storage.EntityToTableMap,
  spec : @core.ScheduledTriggerSpec,
  fields : Map[String, @driver.SqlValue],
) -> String {
  if spec.payload_fields.length() == 0 {
    return "{}"
  }
  let rec_secrets = collect_record_secret_columns(
    schema,
    spec.host_entity,
    None,
  )
  let secret_values : Array[String] = []
  collect_secret_plaintext_values(fields, rec_secrets, secret_values)
  let val = build_redacted_record_json(
    schema,
    table_map,
    spec.host_entity,
    None,
    fields,
    spec.payload_fields,
    secret_values,
  )
  @core.canonical_json_stringify(val)
}

///|
fn normalize_json_text_or_empty_obj(raw : String?) -> String {
  match raw {
    None => "{}"
    Some(s) => {
      let trimmed = s.trim().to_owned()
      if trimmed.length() == 0 {
        "{}"
      } else {
        let parsed = @text.parse_json(trimmed) catch {
          _ => return @core.canonical_json_stringify(Json::string(s))
        }
        @core.canonical_json_stringify(parsed)
      }
    }
  }
}

///|
/// Compares the schema of the controller with the one this engine was built from.
pub impl @runtime.RuntimeHook for ScheduledTriggerEngine with fn on_registered(
  self,
  schema,
) {
  self.schema.registered_at(schema)
}

///|
pub impl @runtime.RuntimeHook for ScheduledTriggerEngine with fn on_setup(
  self,
  storage,
  driver,
) {
  let _ = self.schema.declared_for(storage.schema)
  self.storage_cache = Some(storage)
  setup_scheduled_trigger_table(storage.schema_dialect, driver)
}

///|
/// Explicitly opts into `PlanDriven` blind set-update optimization.
/// `CompiledSchemaPlan` Pass 3 statically registers `due_at_property`, `fence_property`,
/// and `match_exp` columns in `live_old_columns`, so unrelated column updates skip pre-SELECT.
pub impl @runtime.RuntimeHook for ScheduledTriggerEngine with fn requires_full_old_record(
  _self,
  _record_name,
) {
  false
}

///|
/// Releases per-transaction timestamp cache entry on rollback without disturbing concurrent transactions.
pub impl @runtime.RuntimeHook for ScheduledTriggerEngine with fn on_rollback(
  self,
  tx_id,
) {
  self.tx_timestamps.remove(tx_id)
}

///|
pub impl @runtime.RuntimeHook for ScheduledTriggerEngine with fn after_propagation_before_finalize(
  self,
  ctx,
  _events,
) {
  let _ = self.schema.declared_for(ctx.schema())
  self.tx_timestamps.set(ctx.tx_id(), ctx.now_ms)
  []
}

///|
/// SQL that holds for the triggers of computations' timers whose key is of the
/// older format, which does not say for certain whose timer it is.
fn older_computation_timer_sql(d : @driver.Dialect) -> String {
  d.quote_identifier("trigger_kind") +
  " = '" +
  ScheduledTriggerKind::RealTime.to_db_string() +
  "' AND " +
  @storage.not_computation_timer_sql(d.quote_identifier("trigger_key"))
}

///|
fn older_computation_timer_error(trigger_key : String) -> @runtime.RuntimeError {
  @runtime.RuntimeError::Storage(
    @storage.StorageError::OlderInternalState(
      key=trigger_key,
      message="a computation's timer is stored under an older key format; upgrade the database before running this version on it",
    ),
  )
}

///|
/// Raises `OlderInternalState` while a timer under the older key format has yet
/// to fire on the row `request` is for. It may be the very timer the request
/// sets or cancels: setting would leave two, and cancelling leave it to fire.
async fn refuse_older_timer_on_host_in_tx(
  tx : &@driver.TransactionConn,
  request : @runtime.TimerScheduleRequest,
) -> Unit raise @runtime.RuntimeError {
  let d = tx.dialect()
  let sql = "SELECT " +
    d.quote_identifier("trigger_key") +
    " FROM " +
    d.quote_identifier(scheduled_trigger_table_name) +
    " WHERE " +
    older_computation_timer_sql(d) +
    " AND " +
    d.quote_identifier("host_entity") +
    " = " +
    d.placeholder(1) +
    " AND " +
    d.quote_identifier("record_id") +
    " = " +
    d.placeholder(2) +
    " AND " +
    d.quote_identifier("status") +
    " IN ('" +
    ScheduledTriggerStatus::Pending.to_db_string() +
    "', '" +
    ScheduledTriggerStatus::Leased.to_db_string() +
    "') LIMIT 1"
  let rows = tx.query(sql, [
    @driver.SqlValue::Text(request.record_name),
    @driver.SqlValue::Text(request.record_id),
  ]) catch {
    err => raise @runtime.RuntimeError::Driver(err)
  }
  for row in rows {
    raise older_computation_timer_error(
      row
      .get("trigger_key")
      .bind(@driver.SqlValue::as_text)
      .unwrap_or("(unreadable)"),
    )
  }
}

///|
/// Persists or cancels, atomically inside `tx`, the timer a computation asks
/// for. The request must be one `ctx` makes for the computation it runs for:
/// anyone who holds the engine can call this.
pub impl @runtime.RuntimeHook for ScheduledTriggerEngine with fn on_schedule_timer(
  self,
  tx,
  ctx,
  request,
) {
  let _ = self.schema.declared_for(ctx.schema())
  ctx.require_own_timer(request)
  refuse_older_timer_on_host_in_tx(tx, request)
  if request.cancel {
    let _ = cancel_scheduled_trigger_by_key_in_tx(
      tx,
      request.trigger_key,
      ctx.now_ms,
    )
    return
  }
  let payload_json = normalize_json_text_or_empty_obj(request.payload_json)
  upsert_scheduled_trigger_in_tx(
    tx,
    trigger_key=request.trigger_key,
    trigger_kind=ScheduledTriggerKind::RealTime,
    spec_name=request.computation_id,
    host_entity=request.record_name,
    record_id=request.record_id,
    generation_fence=request.generation_fence,
    due_at_ms=request.due_at_ms,
    payload_json~,
    now_ms=ctx.now_ms,
  )
}

///|
/// Synchronizes declarative `ScheduledTriggerSpec` entries atomically inside the
/// committing SQL transaction.
/// Evaluates both local-only and relation-path `match_exp` using the single authoritative
/// `@storage.ERStorage` evaluator while preserving `PlanDriven` blind set-updates.
pub impl @runtime.RuntimeHook for ScheduledTriggerEngine with fn before_commit(
  self,
  tx,
  events,
) {
  let (schema, table_map) = self.schema.declared()
  let tx_id = tx.tx_id()
  let now_ms = match self.tx_timestamps.get(tx_id) {
    Some(ts) => {
      self.tx_timestamps.remove(tx_id)
      ts
    }
    None => self.clock.now_ms()
  }
  if schema.scheduled_triggers.length() == 0 || events.length() == 0 {
    return
  }

  let storage = self.resolve_storage_for_tx(tx, schema)

  for ev in events {
    for spec in schema.scheduled_triggers {
      if spec.host_entity != ev.record_name {
        continue
      }
      let trigger_key = scheduled_trigger_spec_key(spec.name, ev.record_id)
      let is_non_local = spec_has_non_local_match_exp(table_map, spec)
      match ev.kind {
        @core.MutationEventKind::Delete => {
          let _ = cancel_scheduled_trigger_by_key_in_tx(tx, trigger_key, now_ms)
        }
        @core.MutationEventKind::Create =>
          match ev.record {
            Some(rec) => {
              let due_opt = read_int64_field_opt(
                rec.fields,
                spec.due_at_property,
              )
              match due_opt {
                Some(due_ms) => {
                  let matches = check_spec_match_exp_in_tx(
                    storage,
                    tx,
                    spec,
                    ev.record_id,
                    rec.fields,
                  )
                  if matches {
                    let fence = read_fence_field_val(
                      rec.fields,
                      spec.fence_property,
                    )
                    let payload_json = build_scheduled_trigger_payload_json(
                      schema,
                      table_map,
                      spec,
                      rec.fields,
                    )
                    upsert_scheduled_trigger_in_tx(
                      tx,
                      trigger_key~,
                      trigger_kind=ScheduledTriggerKind::Spec,
                      spec_name=spec.name,
                      host_entity=spec.host_entity,
                      record_id=ev.record_id,
                      generation_fence=fence,
                      due_at_ms=due_ms,
                      payload_json~,
                      now_ms~,
                    )
                  }
                }
                None => ()
              }
            }
            None => ()
          }
        @core.MutationEventKind::Update | @core.MutationEventKind::Any =>
          match ev.record {
            Some(rec) => {
              let control_changed = any_trigger_control_key_changed(
                table_map,
                spec,
                ev.changed_keys,
              )
              // Fast-path preserving `PlanDriven` blind updates & preventing resurrection
              // of already-`Fired` triggers on unrelated column updates:
              if is_non_local && !control_changed {
                if any_trigger_payload_key_changed(spec, ev.changed_keys) {
                  let payload_json = build_scheduled_trigger_payload_json(
                    schema,
                    table_map,
                    spec,
                    rec.fields,
                  )
                  refresh_pending_trigger_payload_in_tx(
                    tx, trigger_key, payload_json, now_ms,
                  )
                }
                continue
              }
              let cur_due_opt = read_int64_field_opt(
                rec.fields,
                spec.due_at_property,
              )
              let cur_matches = match cur_due_opt {
                None => false
                Some(_) =>
                  check_spec_match_exp_in_tx(
                    storage,
                    tx,
                    spec,
                    ev.record_id,
                    rec.fields,
                  )
              }
              match (cur_matches, cur_due_opt) {
                (false, _) | (_, None) => {
                  let _ = cancel_scheduled_trigger_by_key_in_tx(
                    tx, trigger_key, now_ms,
                  )
                }
                (true, Some(cur_due)) => {
                  let cur_fence = read_fence_field_val(
                    rec.fields,
                    spec.fence_property,
                  )
                  let entered_or_rearmed = if is_non_local {
                    // For non-local relation-path match_exp, `control_changed` is true.
                    // Check if due_at/fence changed, or if existing trigger row is absent/cancelled/pending.
                    let due_or_fence_changed = match ev.old_record {
                      Some(old) =>
                        read_int64_field_opt(old.fields, spec.due_at_property) !=
                        Some(cur_due) ||
                        read_fence_field_val(old.fields, spec.fence_property) !=
                        cur_fence
                      None =>
                        ev.changed_keys.contains(spec.due_at_property) ||
                        (match spec.fence_property {
                          Some(fp) => ev.changed_keys.contains(fp)
                          None => false
                        })
                    }
                    if due_or_fence_changed {
                      true
                    } else {
                      match
                        lookup_trigger_status_by_key_in_tx(tx, trigger_key) {
                        None
                        | Some(ScheduledTriggerStatus::Cancelled)
                        | Some(ScheduledTriggerStatus::Pending) => true
                        _ => false
                      }
                    }
                  } else {
                    let from_diff = match ev.old_record {
                      Some(old) => {
                        let old_matches = check_spec_match_exp_in_tx(
                          storage,
                          tx,
                          spec,
                          ev.record_id,
                          old.fields,
                        )
                        let old_due_opt = read_int64_field_opt(
                          old.fields,
                          spec.due_at_property,
                        )
                        let old_fence = read_fence_field_val(
                          old.fields,
                          spec.fence_property,
                        )
                        !old_matches ||
                        old_due_opt != Some(cur_due) ||
                        old_fence != cur_fence
                      }
                      None => control_changed
                    }
                    if from_diff {
                      true
                    } else if control_changed {
                      match
                        lookup_trigger_status_by_key_in_tx(tx, trigger_key) {
                        None | Some(ScheduledTriggerStatus::Cancelled) => true
                        _ => false
                      }
                    } else {
                      false
                    }
                  }
                  if entered_or_rearmed {
                    let payload_json = build_scheduled_trigger_payload_json(
                      schema,
                      table_map,
                      spec,
                      rec.fields,
                    )
                    upsert_scheduled_trigger_in_tx(
                      tx,
                      trigger_key~,
                      trigger_kind=ScheduledTriggerKind::Spec,
                      spec_name=spec.name,
                      host_entity=spec.host_entity,
                      record_id=ev.record_id,
                      generation_fence=cur_fence,
                      due_at_ms=cur_due,
                      payload_json~,
                      now_ms~,
                    )
                  } else if any_trigger_payload_key_changed(
                      spec,
                      ev.changed_keys,
                    ) {
                    let payload_json = build_scheduled_trigger_payload_json(
                      schema,
                      table_map,
                      spec,
                      rec.fields,
                    )
                    refresh_pending_trigger_payload_in_tx(
                      tx, trigger_key, payload_json, now_ms,
                    )
                  }
                }
              }
            }
            None => ()
          }
      }
    }
  }

  // Reconcile specs with non-local relation-path `match_exp` when a related entity
  // (e.g., `Org` in `org.tier == "vip"`) was mutated in this transaction.
  for spec in schema.scheduled_triggers {
    if !spec_has_non_local_match_exp(table_map, spec) {
      continue
    }
    let expr = match spec.match_exp {
      Some(e) => e
      None => continue
    }
    let related_records : Array[String] = []
    collect_bool_exp_related_entities(
      table_map,
      spec.host_entity,
      expr,
      related_records,
    )
    let mut related_mutated = false
    for ev in events {
      let ev_base = table_map.resolve_base_entity_name(ev.record_name)
      if related_records.contains(ev.record_name) ||
        related_records.contains(ev_base) {
        related_mutated = true
        break
      }
    }
    if !related_mutated {
      continue
    }
    // 1. Cancel any `pending` triggers whose host no longer matches `spec.match_exp` or `due_at`
    //    (structurally preserves `leased` rows under exclusive worker ownership).
    let d = tx.dialect()
    let qtable = d.quote_identifier(scheduled_trigger_table_name)
    let active_sql = "SELECT " +
      d.quote_identifier("trigger_key") +
      ", " +
      d.quote_identifier("record_id") +
      " FROM " +
      qtable +
      " WHERE " +
      d.quote_identifier("trigger_kind") +
      " = " +
      d.placeholder(1) +
      " AND " +
      d.quote_identifier("spec_name") +
      " = " +
      d.placeholder(2) +
      " AND " +
      d.quote_identifier("status") +
      " = " +
      d.placeholder(3)
    let active_rows = tx.query(active_sql, [
      @driver.SqlValue::Text(ScheduledTriggerKind::Spec.to_db_string()),
      @driver.SqlValue::Text(spec.name),
      @driver.SqlValue::Text(ScheduledTriggerStatus::Pending.to_db_string()),
    ]) catch {
      err => raise @runtime.RuntimeError::Driver(err)
    }
    let mexp = @storage.bool_exp_to_match_exp(expr)
    let full_mexp = @storage.MatchExp::And(
      @storage.MatchExp::IsNotNull(spec.due_at_property),
      mexp,
    )
    let matching_hosts = storage.find_in_tx(
      tx,
      spec.host_entity,
      match_exp=full_mexp,
    ) catch {
      err => raise @runtime.RuntimeError::Storage(err)
    }
    let matching_ids : Map[String, Bool] = Map([])
    for h in matching_hosts {
      match h.id() {
        Some(hid) => matching_ids.set(hid, true)
        None => ()
      }
    }
    for ar in active_rows {
      let tk = match ar.get("trigger_key") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => continue
      }
      let rid = match ar.get("record_id") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => continue
      }
      if !matching_ids.contains(rid) {
        let _ = cancel_scheduled_trigger_by_key_in_tx(tx, tk, now_ms)
      }
    }
    // 2. Register newly matching hosts whose trigger row is absent or Cancelled (never resurrect Fired!)
    for h in matching_hosts {
      let rid = match h.id() {
        Some(id) => id
        None => continue
      }
      let due_ms = match read_int64_field_opt(h.fields, spec.due_at_property) {
        Some(ms) => ms
        None => continue
      }
      let tk = scheduled_trigger_spec_key(spec.name, rid)
      match lookup_trigger_status_by_key_in_tx(tx, tk) {
        None | Some(ScheduledTriggerStatus::Cancelled) => {
          let fence = read_fence_field_val(h.fields, spec.fence_property)
          let payload_json = build_scheduled_trigger_payload_json(
            schema,
            table_map,
            spec,
            h.fields,
          )
          upsert_scheduled_trigger_in_tx(
            tx,
            trigger_key=tk,
            trigger_kind=ScheduledTriggerKind::Spec,
            spec_name=spec.name,
            host_entity=spec.host_entity,
            record_id=rid,
            generation_fence=fence,
            due_at_ms=due_ms,
            payload_json~,
            now_ms~,
          )
        }
        _ => ()
      }
    }
  }
}

///|
pub impl @runtime.RuntimeHook for ScheduledTriggerEngine with fn after_commit(
  _self,
  _op_id,
  _events,
) {
  ()
}

///|
pub impl @runtime.RuntimeHook for ScheduledTriggerEngine with fn on_async_scheduled(
  _self,
  _ctx,
  _comp_id,
  _target,
  _host_id,
  _payload,
) {
  ()
}

///|
/// Claims up to `limit` due `_ScheduledTrigger_` entries inside an active transaction.
/// - PostgreSQL (`supports_for_update_skip_locked`): single atomic `FOR UPDATE SKIP LOCKED` CTE.
/// - SQLite: candidate `SELECT` + conditional CAS `UPDATE ... RETURNING ...`.
async fn claim_due_triggers_in_tx(
  tx : &@driver.TransactionConn,
  supports_skip_locked : Bool,
  lease_owner : String,
  effective_now : Int64,
  lease_timeout_ms : Int64,
  limit : Int32,
) -> Array[ScheduledTriggerEntry] raise AsyncError {
  if limit <= 0 {
    return []
  }
  let d = tx.dialect()
  let qtable = d.quote_identifier(scheduled_trigger_table_name)
  let pending_str = ScheduledTriggerStatus::Pending.to_db_string()
  let leased_str = ScheduledTriggerStatus::Leased.to_db_string()
  let lease_expires_at = effective_now + lease_timeout_ms

  if supports_skip_locked && d == @driver.Dialect::Postgres {
    let cte_sql = "WITH candidates AS (SELECT " +
      d.quote_identifier("id") +
      " FROM " +
      qtable +
      " WHERE ((" +
      d.quote_identifier("status") +
      " = " +
      d.placeholder(1) +
      " AND " +
      d.quote_identifier("due_at_ms") +
      " <= " +
      d.placeholder(2) +
      ") OR (" +
      d.quote_identifier("status") +
      " = " +
      d.placeholder(3) +
      " AND " +
      d.quote_identifier("lease_expires_at_ms") +
      " IS NOT NULL AND " +
      d.quote_identifier("lease_expires_at_ms") +
      " <= " +
      d.placeholder(4) +
      ")) ORDER BY " +
      d.quote_identifier("due_at_ms") +
      " ASC, " +
      d.quote_identifier("id") +
      " ASC LIMIT " +
      d.placeholder(5) +
      " FOR UPDATE SKIP LOCKED) UPDATE " +
      qtable +
      " AS t SET " +
      d.quote_identifier("status") +
      " = " +
      d.placeholder(6) +
      ", " +
      d.quote_identifier("lease_owner") +
      " = " +
      d.placeholder(7) +
      ", " +
      d.quote_identifier("lease_expires_at_ms") +
      " = " +
      d.placeholder(8) +
      ", " +
      d.quote_identifier("updated_at_ms") +
      " = " +
      d.placeholder(9) +
      " FROM candidates WHERE t." +
      d.quote_identifier("id") +
      " = candidates." +
      d.quote_identifier("id") +
      " RETURNING " +
      scheduled_trigger_select_columns_sql(d, "t")

    let rows = tx.query(cte_sql, [
      @driver.SqlValue::Text(pending_str),
      @driver.SqlValue::Int(effective_now),
      @driver.SqlValue::Text(leased_str),
      @driver.SqlValue::Int(effective_now),
      @driver.SqlValue::Int(limit.to_int64()),
      @driver.SqlValue::Text(leased_str),
      @driver.SqlValue::Text(lease_owner),
      @driver.SqlValue::Int(lease_expires_at),
      @driver.SqlValue::Int(effective_now),
    ]) catch {
      err => raise AsyncError::Driver(err)
    }
    let out : Array[ScheduledTriggerEntry] = []
    for row in rows {
      let entry = decode_scheduled_trigger_row(row) catch {
        err => raise AsyncError::Storage(err)
      }
      out.push(entry)
    }
    sort_scheduled_triggers_fifo(out)
    out
  } else {
    let sel_sql = "SELECT " +
      d.quote_identifier("id") +
      " FROM " +
      qtable +
      " WHERE ((" +
      d.quote_identifier("status") +
      " = " +
      d.placeholder(1) +
      " AND " +
      d.quote_identifier("due_at_ms") +
      " <= " +
      d.placeholder(2) +
      ") OR (" +
      d.quote_identifier("status") +
      " = " +
      d.placeholder(3) +
      " AND " +
      d.quote_identifier("lease_expires_at_ms") +
      " IS NOT NULL AND " +
      d.quote_identifier("lease_expires_at_ms") +
      " <= " +
      d.placeholder(4) +
      ")) ORDER BY " +
      d.quote_identifier("due_at_ms") +
      " ASC, " +
      d.quote_identifier("id") +
      " ASC LIMIT " +
      d.placeholder(5)
    let cand_rows = tx.query(sel_sql, [
      @driver.SqlValue::Text(pending_str),
      @driver.SqlValue::Int(effective_now),
      @driver.SqlValue::Text(leased_str),
      @driver.SqlValue::Int(effective_now),
      @driver.SqlValue::Int(limit.to_int64()),
    ]) catch {
      err => raise AsyncError::Driver(err)
    }
    let cas_sql = "UPDATE " +
      qtable +
      " SET " +
      d.quote_identifier("status") +
      " = " +
      d.placeholder(1) +
      ", " +
      d.quote_identifier("lease_owner") +
      " = " +
      d.placeholder(2) +
      ", " +
      d.quote_identifier("lease_expires_at_ms") +
      " = " +
      d.placeholder(3) +
      ", " +
      d.quote_identifier("updated_at_ms") +
      " = " +
      d.placeholder(4) +
      " WHERE " +
      d.quote_identifier("id") +
      " = " +
      d.placeholder(5) +
      " AND ((" +
      d.quote_identifier("status") +
      " = " +
      d.placeholder(6) +
      " AND " +
      d.quote_identifier("due_at_ms") +
      " <= " +
      d.placeholder(7) +
      ") OR (" +
      d.quote_identifier("status") +
      " = " +
      d.placeholder(8) +
      " AND " +
      d.quote_identifier("lease_expires_at_ms") +
      " IS NOT NULL AND " +
      d.quote_identifier("lease_expires_at_ms") +
      " <= " +
      d.placeholder(9) +
      ")) RETURNING " +
      scheduled_trigger_select_columns_sql(d, "")
    let out : Array[ScheduledTriggerEntry] = []
    for cand in cand_rows {
      let cid = match cand.get("id") {
        Some(@driver.SqlValue::Int(i)) => i
        _ => continue
      }
      let rows = tx.query(cas_sql, [
        @driver.SqlValue::Text(leased_str),
        @driver.SqlValue::Text(lease_owner),
        @driver.SqlValue::Int(lease_expires_at),
        @driver.SqlValue::Int(effective_now),
        @driver.SqlValue::Int(cid),
        @driver.SqlValue::Text(pending_str),
        @driver.SqlValue::Int(effective_now),
        @driver.SqlValue::Text(leased_str),
        @driver.SqlValue::Int(effective_now),
      ]) catch {
        err => raise AsyncError::Driver(err)
      }
      for row in rows {
        let entry = decode_scheduled_trigger_row(row) catch {
          err => raise AsyncError::Storage(err)
        }
        out.push(entry)
      }
    }
    sort_scheduled_triggers_fifo(out)
    out
  }
}

///|
/// Verifies exclusive lease ownership (`status = 'leased'`, `lease_owner`, and
/// `lease_expires_at_ms` fencing token) inside an active transaction and returns the
/// single authoritative `TriggerDispatchProgress` stored directly on `_ScheduledTrigger_`.
/// Returns `None` if lease ownership was lost.
async fn verify_trigger_lease_and_progress_in_tx(
  tx : &@driver.TransactionConn,
  trigger_id : Int64,
  lease_owner : String,
  expected_lease_expires_at_ms : Int64?,
  supports_for_update : Bool,
) -> TriggerDispatchProgress? raise @runtime.RuntimeError {
  let d = tx.dialect()
  let qtable = d.quote_identifier(scheduled_trigger_table_name)
  let lock_suffix = if supports_for_update { " FOR UPDATE" } else { "" }
  let sql = "SELECT " +
    d.quote_identifier("status") +
    ", " +
    d.quote_identifier("lease_owner") +
    ", " +
    d.quote_identifier("lease_expires_at_ms") +
    ", " +
    d.quote_identifier("dispatch_progress_json") +
    " FROM " +
    qtable +
    " WHERE " +
    d.quote_identifier("id") +
    " = " +
    d.placeholder(1) +
    lock_suffix
  let rows = tx.query(sql, [@driver.SqlValue::Int(trigger_id)]) catch {
    err => raise @runtime.RuntimeError::Driver(err)
  }
  if rows.length() == 0 {
    return None
  }
  let st = match rows[0].get("status") {
    Some(@driver.SqlValue::Text(s)) => s
    _ => return None
  }
  let owner = match rows[0].get("lease_owner") {
    Some(@driver.SqlValue::Text(s)) => Some(s)
    _ => None
  }
  let row_exp = match rows[0].get("lease_expires_at_ms") {
    Some(@driver.SqlValue::Int(i)) => Some(i)
    _ => None
  }
  let exp_ok = match expected_lease_expires_at_ms {
    Some(exp) => row_exp == Some(exp)
    None => true
  }
  if st == ScheduledTriggerStatus::Leased.to_db_string() &&
    owner == Some(lease_owner) &&
    exp_ok {
    Some(
      decode_trigger_dispatch_progress(rows[0].get("dispatch_progress_json")),
    )
  } else {
    None
  }
}

///|
async fn verify_trigger_lease_in_tx(
  tx : &@driver.TransactionConn,
  trigger_id : Int64,
  lease_owner : String,
  expected_lease_expires_at_ms : Int64?,
  supports_for_update : Bool,
) -> Bool raise @runtime.RuntimeError {
  verify_trigger_lease_and_progress_in_tx(
    tx, trigger_id, lease_owner, expected_lease_expires_at_ms, supports_for_update,
  )
  is Some(_)
}

///|
/// Reads lease ownership and authoritative `dispatch_progress_json` from `_ScheduledTrigger_`
/// outside a transaction (Step 1 of multi-stage dispatch).
async fn load_leased_trigger_progress(
  driver : &@driver.DatabaseDriver,
  trigger_id : Int64,
  lease_owner : String,
  expected_lease_expires_at_ms : Int64?,
) -> TriggerDispatchProgress? raise AsyncError {
  let d = driver.dialect()
  let qtable = d.quote_identifier(scheduled_trigger_table_name)
  let sql = "SELECT " +
    d.quote_identifier("status") +
    ", " +
    d.quote_identifier("lease_owner") +
    ", " +
    d.quote_identifier("lease_expires_at_ms") +
    ", " +
    d.quote_identifier("dispatch_progress_json") +
    " FROM " +
    qtable +
    " WHERE " +
    d.quote_identifier("id") +
    " = " +
    d.placeholder(1)
  let rows = driver.query(sql, [@driver.SqlValue::Int(trigger_id)]) catch {
    err => raise AsyncError::Driver(err)
  }
  if rows.length() == 0 {
    return None
  }
  let st = match rows[0].get("status") {
    Some(@driver.SqlValue::Text(s)) => s
    _ => return None
  }
  let owner = match rows[0].get("lease_owner") {
    Some(@driver.SqlValue::Text(s)) => Some(s)
    _ => None
  }
  let row_exp = match rows[0].get("lease_expires_at_ms") {
    Some(@driver.SqlValue::Int(i)) => Some(i)
    _ => None
  }
  let exp_ok = match expected_lease_expires_at_ms {
    Some(exp) => row_exp == Some(exp)
    None => true
  }
  if st == ScheduledTriggerStatus::Leased.to_db_string() &&
    owner == Some(lease_owner) &&
    exp_ok {
    Some(
      decode_trigger_dispatch_progress(rows[0].get("dispatch_progress_json")),
    )
  } else {
    None
  }
}

///|
/// Persists multi-stage dispatch progress directly onto `_ScheduledTrigger_` under strict
/// active lease ownership (`status = 'leased' AND lease_owner = ... AND lease_expires_at_ms = ...`).
/// Returns `false` if the worker lost its lease (cancelled, re-armed, or reclaimed), ensuring
/// an expired worker can never overwrite another worker's progress or a re-armed cycle.
async fn save_trigger_dispatch_progress(
  controller : @runtime.Controller,
  entry : ScheduledTriggerEntry,
  lease_owner : String,
  effective_now : Int64,
  progress : TriggerDispatchProgress,
) -> Bool raise AsyncError {
  let encoded = encode_trigger_dispatch_progress(progress)
  let prog_opts = @runtime.DispatchOptions::new(
    isolation=@driver.IsolationLevel::ReadCommitted,
  )
  let (saved, _att, _iso) = controller.run_in_retryable_framework_transaction(
    @kernel.Cap::mint(),
    "drain_due_triggers:progress:" + entry.trigger_key,
    options=prog_opts,
    async fn(tx, _iso, _attempt) {
      let d = tx.dialect()
      let qtable = d.quote_identifier(scheduled_trigger_table_name)
      let params : Array[@driver.SqlValue] = [
        @driver.SqlValue::Text(encoded),
        @driver.SqlValue::Int(effective_now),
        @driver.SqlValue::Int(entry.id),
        @driver.SqlValue::Text(ScheduledTriggerStatus::Leased.to_db_string()),
        @driver.SqlValue::Text(lease_owner),
      ]
      let exp_clause = match entry.lease_expires_at_ms {
        Some(exp) => {
          params.push(@driver.SqlValue::Int(exp))
          " AND " +
          d.quote_identifier("lease_expires_at_ms") +
          " = " +
          d.placeholder(params.length())
        }
        None => ""
      }
      let sql = "UPDATE " +
        qtable +
        " SET " +
        d.quote_identifier("dispatch_progress_json") +
        " = " +
        d.placeholder(1) +
        ", " +
        d.quote_identifier("updated_at_ms") +
        " = " +
        d.placeholder(2) +
        " WHERE " +
        d.quote_identifier("id") +
        " = " +
        d.placeholder(3) +
        " AND " +
        d.quote_identifier("status") +
        " = " +
        d.placeholder(4) +
        " AND " +
        d.quote_identifier("lease_owner") +
        " = " +
        d.placeholder(5) +
        exp_clause
      let res = tx.execute(sql, params) catch {
        err => raise @runtime.RuntimeError::Driver(err)
      }
      res.rows_affected > 0L
    },
  ) catch {
    err => raise AsyncError::Runtime(err)
  }
  saved
}

///|
async fn mark_trigger_status_in_tx(
  tx : &@driver.TransactionConn,
  trigger_id : Int64,
  lease_owner : String,
  new_status : ScheduledTriggerStatus,
  now_ms : Int64,
  expected_lease_expires_at_ms~ : Int64?,
  fired_at_ms~ : Int64? = None,
  last_error~ : String? = None,
) -> Int64 raise @runtime.RuntimeError {
  let d = tx.dialect()
  let qtable = d.quote_identifier(scheduled_trigger_table_name)
  let fired_sql : @driver.SqlValue = match fired_at_ms {
    Some(ts) => @driver.SqlValue::Int(ts)
    None => @driver.SqlValue::Null
  }
  let err_sql : @driver.SqlValue = match last_error {
    Some(e) => @driver.SqlValue::Text(e)
    None => @driver.SqlValue::Null
  }
  let params : Array[@driver.SqlValue] = [
    @driver.SqlValue::Text(new_status.to_db_string()),
    fired_sql,
    err_sql,
    @driver.SqlValue::Int(now_ms),
    @driver.SqlValue::Int(trigger_id),
    @driver.SqlValue::Text(ScheduledTriggerStatus::Leased.to_db_string()),
    @driver.SqlValue::Text(lease_owner),
  ]
  let exp_clause = match expected_lease_expires_at_ms {
    Some(exp) => {
      params.push(@driver.SqlValue::Int(exp))
      " AND " +
      d.quote_identifier("lease_expires_at_ms") +
      " = " +
      d.placeholder(params.length())
    }
    None => ""
  }
  let sql = "UPDATE " +
    qtable +
    " SET " +
    d.quote_identifier("status") +
    " = " +
    d.placeholder(1) +
    ", " +
    d.quote_identifier("lease_owner") +
    " = NULL, " +
    d.quote_identifier("lease_expires_at_ms") +
    " = NULL, " +
    d.quote_identifier("dispatch_progress_json") +
    " = NULL, " +
    d.quote_identifier("fired_at_ms") +
    " = " +
    d.placeholder(2) +
    ", " +
    d.quote_identifier("last_error") +
    " = " +
    d.placeholder(3) +
    ", " +
    d.quote_identifier("updated_at_ms") +
    " = " +
    d.placeholder(4) +
    " WHERE " +
    d.quote_identifier("id") +
    " = " +
    d.placeholder(5) +
    " AND " +
    d.quote_identifier("status") +
    " = " +
    d.placeholder(6) +
    " AND " +
    d.quote_identifier("lease_owner") +
    " = " +
    d.placeholder(7) +
    exp_clause
  let res = tx.execute(sql, params) catch {
    err => raise @runtime.RuntimeError::Driver(err)
  }
  res.rows_affected
}

///|
async fn check_spec_match_exp_in_tx(
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  spec : @core.ScheduledTriggerSpec,
  record_id : String,
  host_fields : Map[String, @driver.SqlValue],
) -> Bool raise @runtime.RuntimeError {
  match spec.match_exp {
    None => true
    Some(expr) => {
      let base_entity = storage
        .table_map(@kernel.Cap::mint())
        .resolve_base_entity_name(spec.host_entity)
      match storage.table_map(@kernel.Cap::mint()).get_entity(base_entity) {
        Some(mapping) => {
          let mexp = @storage.bool_exp_to_match_exp(expr)
          if @storage.is_local_only_match_exp(mapping, mexp) {
            storage.eval_local_match_exp_bool(mapping, mexp, host_fields) catch {
              err => raise @runtime.RuntimeError::Storage(err)
            }
          } else {
            let found = storage.find_one_in_tx(
              tx,
              spec.host_entity,
              @storage.MatchExp::And(
                @storage.MatchExp::Eq("id", @driver.SqlValue::Text(record_id)),
                mexp,
              ),
            ) catch {
              err => raise @runtime.RuntimeError::Storage(err)
            }
            found is Some(_)
          }
        }
        None => eval_bool_exp_on_fields(expr, host_fields)
      }
    }
  }
}

///|
async fn check_spec_match_exp_outside_tx(
  controller : @runtime.Controller,
  spec : @core.ScheduledTriggerSpec,
  record_id : String,
  host_fields : Map[String, @driver.SqlValue],
) -> Bool raise @runtime.RuntimeError {
  match spec.match_exp {
    None => true
    Some(expr) => {
      let base_entity = controller
        .storage(@kernel.Cap::mint())
        .table_map(@kernel.Cap::mint())
        .resolve_base_entity_name(spec.host_entity)
      match
        controller
        .storage(@kernel.Cap::mint())
        .table_map(@kernel.Cap::mint())
        .get_entity(base_entity) {
        Some(mapping) => {
          let mexp = @storage.bool_exp_to_match_exp(expr)
          if @storage.is_local_only_match_exp(mapping, mexp) {
            controller
            .storage(@kernel.Cap::mint())
            .eval_local_match_exp_bool(mapping, mexp, host_fields) catch {
              err => raise @runtime.RuntimeError::Storage(err)
            }
          } else {
            let found = controller.find_one(
              spec.host_entity,
              @storage.MatchExp::And(
                @storage.MatchExp::Eq("id", @driver.SqlValue::Text(record_id)),
                mexp,
              ),
            )
            found is Some(_)
          }
        }
        None => eval_bool_exp_on_fields(expr, host_fields)
      }
    }
  }
}

///|
fn find_scheduled_trigger_spec(
  schema : @core.Schema,
  name : String,
) -> @core.ScheduledTriggerSpec? {
  for st in schema.scheduled_triggers {
    if st.name == name {
      return Some(st)
    }
  }
  None
}

///|
fn find_external_process_spec(
  schema : @core.Schema,
  name : String,
) -> @core.ExternalProcessSpec? {
  for ep in schema.external_processes {
    if ep.name == name {
      return Some(ep)
    }
  }
  None
}

///|
fn payload_json_to_sql_map(payload : Json) -> Map[String, @driver.SqlValue] {
  let out : Map[String, @driver.SqlValue] = Map([])
  match payload {
    Object(map) =>
      map.each(fn(k, v) {
        let sv = json_value_to_sql_value(v, None) catch {
          _ => @driver.SqlValue::Text(@core.canonical_json_stringify(v))
        }
        out.set(k, sv)
      })
    _ => ()
  }
  out
}

///|
fn build_trigger_interaction_context(
  spec : @core.ScheduledTriggerSpec,
  entry : ScheduledTriggerEntry,
  effective_now : Int64,
) -> @runtime.InteractionContext {
  let payload = payload_json_to_sql_map(entry.payload)
  if !payload.contains("record_id") {
    payload.set("record_id", @driver.SqlValue::Text(entry.record_id))
  }
  if !payload.contains("host_entity") {
    payload.set("host_entity", @driver.SqlValue::Text(entry.host_entity))
  }
  if !payload.contains("trigger_name") {
    payload.set("trigger_name", @driver.SqlValue::Text(spec.name))
  }
  if !payload.contains("generation_fence") {
    payload.set(
      "generation_fence",
      @driver.SqlValue::Int(entry.generation_fence),
    )
  }
  if !payload.contains("due_at_ms") {
    payload.set("due_at_ms", @driver.SqlValue::Int(entry.due_at_ms))
  }
  if !payload.contains("fired_at_ms") {
    payload.set("fired_at_ms", @driver.SqlValue::Int(effective_now))
  }
  let metadata : Map[String, @driver.SqlValue] = Map([])
  metadata.set("trigger_key", @driver.SqlValue::Text(entry.trigger_key))
  metadata.set("trigger_name", @driver.SqlValue::Text(spec.name))
  metadata.set("host_entity", @driver.SqlValue::Text(entry.host_entity))
  metadata.set("record_id", @driver.SqlValue::Text(entry.record_id))
  metadata.set(
    "generation_fence",
    @driver.SqlValue::Int(entry.generation_fence),
  )
  metadata.set("due_at_ms", @driver.SqlValue::Int(entry.due_at_ms))
  metadata.set("fired_at_ms", @driver.SqlValue::Int(effective_now))
  @runtime.InteractionContext::new(payload~, metadata~)
}

///|
fn build_trigger_event_source_context(
  schema : @core.Schema,
  table_map : @storage.EntityToTableMap,
  event_source_name : String,
  spec : @core.ScheduledTriggerSpec,
  entry : ScheduledTriggerEntry,
  effective_now : Int64,
) -> @runtime.InteractionContext raise AsyncError {
  let raw_fields = payload_json_to_sql_map(entry.payload)
  let defaults : Map[String, @driver.SqlValue] = Map([])
  defaults.set("record_id", @driver.SqlValue::Text(entry.record_id))
  defaults.set("host_entity", @driver.SqlValue::Text(entry.host_entity))
  defaults.set("trigger_name", @driver.SqlValue::Text(spec.name))
  defaults.set("trigger_key", @driver.SqlValue::Text(entry.trigger_key))
  defaults.set(
    "generation_fence",
    @driver.SqlValue::Int(entry.generation_fence),
  )
  defaults.set("due_at_ms", @driver.SqlValue::Int(entry.due_at_ms))
  defaults.set("fired_at_ms", @driver.SqlValue::Int(effective_now))

  let payload : Map[String, @driver.SqlValue] = Map([])
  let entity_mapping_opt : @storage.EntityMapping? = match
    schema.find_event_source(event_source_name) {
    Some(es) => {
      let base_ent = table_map.resolve_base_entity_name(es.entity_name)
      table_map.get_entity(base_ent)
    }
    None => None
  }
  match entity_mapping_opt {
    Some(em) =>
      for col in em.columns {
        if col.property_name == "id" {
          continue
        }
        match raw_fields.get(col.property_name) {
          Some(v) =>
            payload.set(
              col.property_name,
              coerce_sql_value_for_column(v, Some(col)),
            )
          None =>
            match defaults.get(col.property_name) {
              Some(dv) =>
                payload.set(
                  col.property_name,
                  coerce_sql_value_for_column(dv, Some(col)),
                )
              None => ()
            }
        }
      }
    None => raw_fields.each(fn(k, v) { payload.set(k, v) })
  }
  let metadata : Map[String, @driver.SqlValue] = Map([])
  defaults.each(fn(k, v) { metadata.set(k, v) })
  @runtime.InteractionContext::new(payload~, metadata~)
}

///|
async fn propagate_trigger_events_in_tx(
  engine : ScheduledTriggerEngine,
  controller : @runtime.Controller,
  tx : &@driver.TransactionConn,
  effective_now : Int64,
  tx_events : Array[@storage.RecordMutationEvent],
  skip_first_for_before_commit~ : Bool = false,
  max_chain_depth~ : Int32 = 8,
) -> Array[@storage.RecordMutationEvent] raise @runtime.RuntimeError {
  controller.propagate_mutations_with_phase1_in_tx(
    @kernel.Cap::mint(),
    tx,
    tx_events,
    now_ms=Some(effective_now),
    max_chain_depth~,
    run_before_commit=false,
  )
  let derived_events : Array[@storage.RecordMutationEvent] = if skip_first_for_before_commit {
    let sliced : Array[@storage.RecordMutationEvent] = []
    for i = 1; i < tx_events.length(); i = i + 1 {
      sliced.push(tx_events[i])
    }
    sliced
  } else {
    tx_events
  }
  if derived_events.length() > 0 {
    engine.tx_timestamps.set(tx.tx_id(), effective_now)
    controller.notify_before_commit_in_tx(
      @kernel.Cap::mint(),
      tx,
      derived_events,
    )
  }
  derived_events
}

///|
/// Authoritative per-trigger multi-stage dispatch progress stored directly inside
/// `_ScheduledTrigger_.dispatch_progress_json` (single authoritative carrier scoped to a
/// single armed cycle and protected by active lease ownership).
priv struct TriggerDispatchProgress {
  mut inter_done : Bool
  mut es_done : Bool
}

///|
fn decode_trigger_dispatch_progress(
  val : @driver.SqlValue?,
) -> TriggerDispatchProgress {
  let out : TriggerDispatchProgress = { inter_done: false, es_done: false, }
  match val {
    Some(@driver.SqlValue::Text(raw)) => {
      let parsed = @text.parse_json(raw) catch { _ => return out }
      match parsed {
        Object(map) => {
          match map.get("inter_done") {
            Some(True) => out.inter_done = true
            _ => ()
          }
          match map.get("es_done") {
            Some(True) => out.es_done = true
            _ => ()
          }
        }
        _ => ()
      }
    }
    _ => ()
  }
  out
}

///|
fn encode_trigger_dispatch_progress(p : TriggerDispatchProgress) -> String {
  let m : Map[String, Json] = Map([])
  m.set("inter_done", Json::boolean(p.inter_done))
  m.set("es_done", Json::boolean(p.es_done))
  @core.canonical_json_stringify(Json::object(m))
}

///|
/// Records a trigger execution failure into `_ScheduledTrigger_` under the single
/// authoritative lease-ownership invariant:
/// - Strictly requires `status = 'leased' AND lease_owner = $lease_owner` (never
///   matches `status = 'cancelled'`, so an external `cancel_trigger` can NEVER be resurrected).
/// - When no self-dispatched stage has committed yet, re-verifies host preconditions
///   in-transaction: if an external concurrent business transaction deleted the host,
///   cleared/postponed `due_at_property`, or caused host/related entities to leave
///   `match_exp`, transitions the leased row to `Cancelled` (or `StaleFenceSkipped` on
///   fence mismatch) rather than resurrecting it for retry.
async fn ScheduledTriggerEngine::record_trigger_failure(
  self : ScheduledTriggerEngine,
  controller : @runtime.Controller,
  entry : ScheduledTriggerEntry,
  lease_owner : String,
  effective_now : Int64,
  err_msg : String,
  secret_values~ : Array[String] = [],
) -> DrainTriggerOutcome? raise AsyncError {
  let new_attempts = entry.attempts + 1
  let supports_for_update = controller.capabilities().supports_for_update
  let fail_opts = @runtime.DispatchOptions::new(
    isolation=@driver.IsolationLevel::ReadCommitted,
  )
  let (outcome_opt, _att, _iso) = controller.run_in_retryable_framework_transaction(
    @kernel.Cap::mint(),
    "drain_due_triggers:fail:" + entry.trigger_key,
    options=fail_opts,
    async fn(tx, _iso, _attempt) {
      let prog = match
        verify_trigger_lease_and_progress_in_tx(
          tx,
          entry.id,
          lease_owner,
          entry.lease_expires_at_ms,
          supports_for_update,
        ) {
        Some(p) => p
        None =>
          // Lease was explicitly revoked (`cancel_trigger`), re-armed, or reclaimed
          // by another active worker: perform ZERO writes so active successor
          // progress and newly armed rows remain strictly untouched.
          return None
      }
      let any_stage_done = prog.inter_done || prog.es_done

      // If failure happened BEFORE any self-dispatched stage committed, verify that an
      // external concurrent business transaction has not invalidated/cancelled the host.
      if !any_stage_done {
        match entry.trigger_kind {
          ScheduledTriggerKind::Spec =>
            match
              find_scheduled_trigger_spec(controller.schema, entry.spec_name) {
              Some(spec) => {
                let host_opt = controller
                  .storage(@kernel.Cap::mint())
                  .find_one_in_tx(
                    tx,
                    spec.host_entity,
                    @storage.MatchExp::Eq(
                      "id",
                      @driver.SqlValue::Text(entry.record_id),
                    ),
                  ) catch {
                    err => raise @runtime.RuntimeError::Storage(err)
                  }
                match host_opt {
                  None => {
                    let _ = mark_trigger_status_in_tx(
                      tx,
                      entry.id,
                      lease_owner,
                      ScheduledTriggerStatus::Cancelled,
                      effective_now,
                      expected_lease_expires_at_ms=entry.lease_expires_at_ms,
                    )
                    return None
                  }
                  Some(host_rec) => {
                    match spec.fence_property {
                      Some(fp) => {
                        let actual_fence = read_int64_field_opt(
                          host_rec.fields,
                          fp,
                        )
                        if actual_fence != Some(entry.generation_fence) {
                          let _ = mark_trigger_status_in_tx(
                            tx,
                            entry.id,
                            lease_owner,
                            ScheduledTriggerStatus::StaleFenceSkipped,
                            effective_now,
                            expected_lease_expires_at_ms=entry.lease_expires_at_ms,
                          )
                          return Some(
                            DrainTriggerOutcome::StaleFenceSkipped(
                              trigger_id=entry.id,
                              trigger_key=entry.trigger_key,
                              trigger_kind=entry.trigger_kind,
                              spec_name=entry.spec_name,
                              host_entity=entry.host_entity,
                              record_id=entry.record_id,
                              expected_fence=entry.generation_fence,
                              actual_fence~,
                              reason="generation_fence changed concurrently during failed dispatch",
                            ),
                          )
                        }
                      }
                      None => ()
                    }
                    let cur_due = read_int64_field_opt(
                      host_rec.fields,
                      spec.due_at_property,
                    )
                    let still_due = match cur_due {
                      Some(d) => d <= effective_now
                      None => false
                    }
                    let still_matches = if still_due {
                      check_spec_match_exp_in_tx(
                        controller.storage(@kernel.Cap::mint()),
                        tx,
                        spec,
                        entry.record_id,
                        host_rec.fields,
                      )
                    } else {
                      false
                    }
                    if !still_due || !still_matches {
                      let _ = mark_trigger_status_in_tx(
                        tx,
                        entry.id,
                        lease_owner,
                        ScheduledTriggerStatus::Cancelled,
                        effective_now,
                        expected_lease_expires_at_ms=entry.lease_expires_at_ms,
                      )
                      return None
                    }
                  }
                }
              }
              None => ()
            }
          ScheduledTriggerKind::RealTime =>
            if entry.host_entity.length() > 0 &&
              entry.host_entity != "__global__" &&
              entry.record_id.length() > 0 &&
              entry.record_id != "__global__" {
              let base_ent = controller
                .storage(@kernel.Cap::mint())
                .table_map(@kernel.Cap::mint())
                .resolve_base_entity_name(entry.host_entity)
              if controller
                .storage(@kernel.Cap::mint())
                .table_map(@kernel.Cap::mint())
                .get_entity(base_ent)
                is Some(_) {
                let host_opt = controller
                  .storage(@kernel.Cap::mint())
                  .find_one_in_tx(
                    tx,
                    entry.host_entity,
                    @storage.MatchExp::Eq(
                      "id",
                      @driver.SqlValue::Text(entry.record_id),
                    ),
                  ) catch {
                    err => raise @runtime.RuntimeError::Storage(err)
                  }
                if host_opt is None {
                  let _ = mark_trigger_status_in_tx(
                    tx,
                    entry.id,
                    lease_owner,
                    ScheduledTriggerStatus::Cancelled,
                    effective_now,
                    expected_lease_expires_at_ms=entry.lease_expires_at_ms,
                  )
                  return None
                }
              }
            }
          ScheduledTriggerKind::ExternalProcessTimeout =>
            match
              find_external_process_spec(controller.schema, entry.spec_name) {
              Some(proc) => {
                let host_opt = controller
                  .storage(@kernel.Cap::mint())
                  .find_one_in_tx(
                    tx,
                    proc.host_entity,
                    @storage.MatchExp::Eq(
                      "id",
                      @driver.SqlValue::Text(entry.record_id),
                    ),
                  ) catch {
                    err => raise @runtime.RuntimeError::Storage(err)
                  }
                match host_opt {
                  None => {
                    let _ = mark_trigger_status_in_tx(
                      tx,
                      entry.id,
                      lease_owner,
                      ScheduledTriggerStatus::Cancelled,
                      effective_now,
                      expected_lease_expires_at_ms=entry.lease_expires_at_ms,
                    )
                    return None
                  }
                  Some(host_rec) => {
                    let actual_fence = read_int64_field_opt(
                      host_rec.fields,
                      proc.attempt_fence_property,
                    )
                    if actual_fence != Some(entry.generation_fence) {
                      let _ = mark_trigger_status_in_tx(
                        tx,
                        entry.id,
                        lease_owner,
                        ScheduledTriggerStatus::StaleFenceSkipped,
                        effective_now,
                        expected_lease_expires_at_ms=entry.lease_expires_at_ms,
                      )
                      return Some(
                        DrainTriggerOutcome::StaleFenceSkipped(
                          trigger_id=entry.id,
                          trigger_key=entry.trigger_key,
                          trigger_kind=entry.trigger_kind,
                          spec_name=entry.spec_name,
                          host_entity=entry.host_entity,
                          record_id=entry.record_id,
                          expected_fence=entry.generation_fence,
                          actual_fence~,
                          reason="external process attempt_fence changed concurrently",
                        ),
                      )
                    }
                    let dict_key = external_process_settled_dict_key(
                      proc.name,
                      entry.record_id,
                    )
                    let settled_val = controller
                      .storage(@kernel.Cap::mint())
                      .get_global_value_in_tx(tx, dict_key) catch {
                        err => raise @runtime.RuntimeError::Storage(err)
                      }
                    if is_external_process_fence_terminally_settled(
                        settled_val,
                        entry.generation_fence,
                      ) ||
                      external_process_host_left_inflight_state(
                        proc,
                        host_rec.fields,
                        settled_val,
                        entry.generation_fence,
                      )
                      is Some(_) {
                      let _ = mark_trigger_status_in_tx(
                        tx,
                        entry.id,
                        lease_owner,
                        ScheduledTriggerStatus::StaleFenceSkipped,
                        effective_now,
                        expected_lease_expires_at_ms=entry.lease_expires_at_ms,
                      )
                      return Some(
                        DrainTriggerOutcome::StaleFenceSkipped(
                          trigger_id=entry.id,
                          trigger_key=entry.trigger_key,
                          trigger_kind=entry.trigger_kind,
                          spec_name=entry.spec_name,
                          host_entity=entry.host_entity,
                          record_id=entry.record_id,
                          expected_fence=entry.generation_fence,
                          actual_fence~,
                          reason="external process attempt already settled or left in-flight state",
                        ),
                      )
                    }
                  }
                }
              }
              None => ()
            }
        }
      }

      let all_secrets = secret_values.copy()
      collect_target_record_secrets_in_tx(
        controller.schema,
        controller.storage(@kernel.Cap::mint()).table_map(@kernel.Cap::mint()),
        tx,
        entry.host_entity,
        entry.record_id,
        None,
        all_secrets,
      )
      let sanitized_err_msg = @text.without_half_pairs(
        @storage.sanitize_secret_text(err_msg, all_secrets),
      )
      let structured_err = encode_structured_outbox_error(
        sanitized_err_msg,
        None,
        new_attempts,
        effective_now,
        lease_owner,
      )

      let d = tx.dialect()
      let qtable = d.quote_identifier(scheduled_trigger_table_name)
      if new_attempts > self.max_retries {
        let params : Array[@driver.SqlValue] = [
          @driver.SqlValue::Text(
            ScheduledTriggerStatus::DeadLetter.to_db_string(),
          ),
          @driver.SqlValue::Int(new_attempts.to_int64()),
          @driver.SqlValue::Text(structured_err),
          @driver.SqlValue::Int(effective_now),
          @driver.SqlValue::Int(entry.id),
          @driver.SqlValue::Text(ScheduledTriggerStatus::Leased.to_db_string()),
          @driver.SqlValue::Text(lease_owner),
        ]
        let exp_clause = match entry.lease_expires_at_ms {
          Some(exp) => {
            params.push(@driver.SqlValue::Int(exp))
            " AND " +
            d.quote_identifier("lease_expires_at_ms") +
            " = " +
            d.placeholder(params.length())
          }
          None => ""
        }
        let sql = "UPDATE " +
          qtable +
          " SET " +
          d.quote_identifier("status") +
          " = " +
          d.placeholder(1) +
          ", " +
          d.quote_identifier("attempts") +
          " = " +
          d.placeholder(2) +
          ", " +
          d.quote_identifier("last_error") +
          " = " +
          d.placeholder(3) +
          ", " +
          d.quote_identifier("lease_owner") +
          " = NULL, " +
          d.quote_identifier("lease_expires_at_ms") +
          " = NULL, " +
          d.quote_identifier("dispatch_progress_json") +
          " = NULL, " +
          d.quote_identifier("updated_at_ms") +
          " = " +
          d.placeholder(4) +
          " WHERE " +
          d.quote_identifier("id") +
          " = " +
          d.placeholder(5) +
          " AND " +
          d.quote_identifier("status") +
          " = " +
          d.placeholder(6) +
          " AND " +
          d.quote_identifier("lease_owner") +
          " = " +
          d.placeholder(7) +
          exp_clause
        let res = tx.execute(sql, params) catch {
          err => raise @runtime.RuntimeError::Driver(err)
        }
        if res.rows_affected == 0L {
          return None
        }
        Some(
          DrainTriggerOutcome::MovedToDeadLetter(
            trigger_id=entry.id,
            trigger_key=entry.trigger_key,
            attempts=new_attempts,
            error=structured_err,
          ),
        )
      } else {
        let delay = compute_outbox_backoff_ms(
          self.retry_backoff_ms,
          new_attempts,
        )
        let next_due = effective_now + delay
        let params : Array[@driver.SqlValue] = [
          @driver.SqlValue::Text(ScheduledTriggerStatus::Pending.to_db_string()),
          @driver.SqlValue::Int(new_attempts.to_int64()),
          @driver.SqlValue::Int(next_due),
          @driver.SqlValue::Text(structured_err),
          @driver.SqlValue::Int(effective_now),
          @driver.SqlValue::Int(entry.id),
          @driver.SqlValue::Text(ScheduledTriggerStatus::Leased.to_db_string()),
          @driver.SqlValue::Text(lease_owner),
        ]
        let exp_clause = match entry.lease_expires_at_ms {
          Some(exp) => {
            params.push(@driver.SqlValue::Int(exp))
            " AND " +
            d.quote_identifier("lease_expires_at_ms") +
            " = " +
            d.placeholder(params.length())
          }
          None => ""
        }
        // Preserve `dispatch_progress_json` across retries within the same armed cycle.
        let sql = "UPDATE " +
          qtable +
          " SET " +
          d.quote_identifier("status") +
          " = " +
          d.placeholder(1) +
          ", " +
          d.quote_identifier("attempts") +
          " = " +
          d.placeholder(2) +
          ", " +
          d.quote_identifier("due_at_ms") +
          " = " +
          d.placeholder(3) +
          ", " +
          d.quote_identifier("last_error") +
          " = " +
          d.placeholder(4) +
          ", " +
          d.quote_identifier("lease_owner") +
          " = NULL, " +
          d.quote_identifier("lease_expires_at_ms") +
          " = NULL, " +
          d.quote_identifier("updated_at_ms") +
          " = " +
          d.placeholder(5) +
          " WHERE " +
          d.quote_identifier("id") +
          " = " +
          d.placeholder(6) +
          " AND " +
          d.quote_identifier("status") +
          " = " +
          d.placeholder(7) +
          " AND " +
          d.quote_identifier("lease_owner") +
          " = " +
          d.placeholder(8) +
          exp_clause
        let res = tx.execute(sql, params) catch {
          err => raise @runtime.RuntimeError::Driver(err)
        }
        if res.rows_affected == 0L {
          return None
        }
        Some(
          DrainTriggerOutcome::FailedRetry(
            trigger_id=entry.id,
            trigger_key=entry.trigger_key,
            attempts=new_attempts,
            next_due_at_ms=next_due,
            error=structured_err,
          ),
        )
      }
    },
  ) catch {
    err => raise AsyncError::Runtime(err)
  }
  outcome_opt
}

///|
async fn ScheduledTriggerEngine::execute_spec_trigger_atomic(
  self : ScheduledTriggerEngine,
  controller : @runtime.Controller,
  spec : @core.ScheduledTriggerSpec,
  entry : ScheduledTriggerEntry,
  lease_owner : String,
  effective_now : Int64,
  options : @runtime.DispatchOptions,
  max_chain_depth : Int32,
) -> DrainTriggerOutcome? raise AsyncError {
  let supports_for_update = controller.capabilities().supports_for_update
  let ((outcome_opt, committed_events), _attempts, _iso) = controller.run_in_retryable_framework_transaction(
    @kernel.Cap::mint(),
    "drain_due_triggers:" + entry.trigger_key,
    options~,
    async fn(tx, _iso, _attempt) {
      let lease_ok = verify_trigger_lease_in_tx(
        tx,
        entry.id,
        lease_owner,
        entry.lease_expires_at_ms,
        supports_for_update,
      )
      if !lease_ok {
        return (None, [])
      }
      let host_opt = controller
        .storage(@kernel.Cap::mint())
        .find_one_in_tx(
          tx,
          spec.host_entity,
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(entry.record_id)),
          for_update=supports_for_update,
        ) catch {
          err => raise @runtime.RuntimeError::Storage(err)
        }
      let host_rec = match host_opt {
        Some(r) => r
        None => {
          let _ = mark_trigger_status_in_tx(
            tx,
            entry.id,
            lease_owner,
            ScheduledTriggerStatus::StaleFenceSkipped,
            effective_now,
            expected_lease_expires_at_ms=entry.lease_expires_at_ms,
          )
          return (
            Some(
              DrainTriggerOutcome::StaleFenceSkipped(
                trigger_id=entry.id,
                trigger_key=entry.trigger_key,
                trigger_kind=entry.trigger_kind,
                spec_name=entry.spec_name,
                host_entity=entry.host_entity,
                record_id=entry.record_id,
                expected_fence=entry.generation_fence,
                actual_fence=None,
                reason="host record not found",
              ),
            ),
            [],
          )
        }
      }
      match spec.fence_property {
        Some(fp) => {
          let actual_fence = read_int64_field_opt(host_rec.fields, fp)
          if actual_fence != Some(entry.generation_fence) {
            let _ = mark_trigger_status_in_tx(
              tx,
              entry.id,
              lease_owner,
              ScheduledTriggerStatus::StaleFenceSkipped,
              effective_now,
              expected_lease_expires_at_ms=entry.lease_expires_at_ms,
            )
            return (
              Some(
                DrainTriggerOutcome::StaleFenceSkipped(
                  trigger_id=entry.id,
                  trigger_key=entry.trigger_key,
                  trigger_kind=entry.trigger_kind,
                  spec_name=entry.spec_name,
                  host_entity=entry.host_entity,
                  record_id=entry.record_id,
                  expected_fence=entry.generation_fence,
                  actual_fence~,
                  reason="generation_fence mismatch",
                ),
              ),
              [],
            )
          }
        }
        None => ()
      }
      let cur_due_opt = read_int64_field_opt(
        host_rec.fields,
        spec.due_at_property,
      )
      match cur_due_opt {
        None => {
          let _ = mark_trigger_status_in_tx(
            tx,
            entry.id,
            lease_owner,
            ScheduledTriggerStatus::StaleFenceSkipped,
            effective_now,
            expected_lease_expires_at_ms=entry.lease_expires_at_ms,
          )
          return (
            Some(
              DrainTriggerOutcome::StaleFenceSkipped(
                trigger_id=entry.id,
                trigger_key=entry.trigger_key,
                trigger_kind=entry.trigger_kind,
                spec_name=entry.spec_name,
                host_entity=entry.host_entity,
                record_id=entry.record_id,
                expected_fence=entry.generation_fence,
                actual_fence=Some(
                  read_fence_field_val(host_rec.fields, spec.fence_property),
                ),
                reason="due_at_property cleared",
              ),
            ),
            [],
          )
        }
        Some(cur_due) if cur_due > effective_now => {
          let _ = mark_trigger_status_in_tx(
            tx,
            entry.id,
            lease_owner,
            ScheduledTriggerStatus::StaleFenceSkipped,
            effective_now,
            expected_lease_expires_at_ms=entry.lease_expires_at_ms,
          )
          return (
            Some(
              DrainTriggerOutcome::StaleFenceSkipped(
                trigger_id=entry.id,
                trigger_key=entry.trigger_key,
                trigger_kind=entry.trigger_kind,
                spec_name=entry.spec_name,
                host_entity=entry.host_entity,
                record_id=entry.record_id,
                expected_fence=entry.generation_fence,
                actual_fence=Some(
                  read_fence_field_val(host_rec.fields, spec.fence_property),
                ),
                reason="deadline rescheduled to future",
              ),
            ),
            [],
          )
        }
        Some(_) => ()
      }
      let still_matches = check_spec_match_exp_in_tx(
        controller.storage(@kernel.Cap::mint()),
        tx,
        spec,
        entry.record_id,
        host_rec.fields,
      )
      if !still_matches {
        let _ = mark_trigger_status_in_tx(
          tx,
          entry.id,
          lease_owner,
          ScheduledTriggerStatus::StaleFenceSkipped,
          effective_now,
          expected_lease_expires_at_ms=entry.lease_expires_at_ms,
        )
        return (
          Some(
            DrainTriggerOutcome::StaleFenceSkipped(
              trigger_id=entry.id,
              trigger_key=entry.trigger_key,
              trigger_kind=entry.trigger_kind,
              spec_name=entry.spec_name,
              host_entity=entry.host_entity,
              record_id=entry.record_id,
              expected_fence=entry.generation_fence,
              actual_fence=Some(
                read_fence_field_val(host_rec.fields, spec.fence_property),
              ),
              reason="host record no longer matches match_exp",
            ),
          ),
          [],
        )
      }

      let event_fields = payload_json_to_sql_map(entry.payload)
      let eval_ctx = PatchEvalContext::new(
        host_rec.fields,
        effective_now,
        event_fields~,
        event_json=Some(entry.payload),
      )
      let patch = eval_field_patches(
        controller.storage(@kernel.Cap::mint()).table_map(@kernel.Cap::mint()),
        spec.host_entity,
        spec.on_due_patches,
        eval_ctx,
      ) catch {
        err =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=entry.spec_name,
            message=async_error_message(err),
          )
      }
      let tx_events : Array[@storage.RecordMutationEvent] = []
      if !patch.is_empty() {
        let expected_fence : (String, @driver.SqlValue)? = match
          spec.fence_property {
          Some(fp) => Some((fp, @driver.SqlValue::Int(entry.generation_fence)))
          None => None
        }
        let cas_out = controller
          .storage(@kernel.Cap::mint())
          .compare_and_set_record_in_tx(
            @kernel.Cap::mint(),
            tx,
            spec.host_entity,
            entry.record_id,
            patch,
            tx_events,
            expected_fence~,
            old_record_policy=controller.effective_update_old_record_policy(
              spec.host_entity,
            ),
          ) catch {
            err => raise @runtime.RuntimeError::Storage(err)
          }
        match cas_out {
          @storage.CasUpdateOutcome::Applied(_) =>
            @runtime.delete_row_if_patched_so_in_tx(
              @kernel.Cap::mint(),
              controller.storage(@kernel.Cap::mint()),
              tx,
              spec.host_entity,
              entry.record_id,
              patch,
              tx_events,
            )
          @storage.CasUpdateOutcome::FenceMismatch(actual~) => {
            let actual_i = match actual {
              @driver.SqlValue::Int(i) => Some(i)
              _ => None
            }
            let _ = mark_trigger_status_in_tx(
              tx,
              entry.id,
              lease_owner,
              ScheduledTriggerStatus::StaleFenceSkipped,
              effective_now,
              expected_lease_expires_at_ms=entry.lease_expires_at_ms,
            )
            return (
              Some(
                DrainTriggerOutcome::StaleFenceSkipped(
                  trigger_id=entry.id,
                  trigger_key=entry.trigger_key,
                  trigger_kind=entry.trigger_kind,
                  spec_name=entry.spec_name,
                  host_entity=entry.host_entity,
                  record_id=entry.record_id,
                  expected_fence=entry.generation_fence,
                  actual_fence=actual_i,
                  reason="CAS fence mismatch",
                ),
              ),
              [],
            )
          }
          @storage.CasUpdateOutcome::NotFound
          | @storage.CasUpdateOutcome::StateMismatch(_)
          | @storage.CasUpdateOutcome::VersionMismatch(_) => {
            let _ = mark_trigger_status_in_tx(
              tx,
              entry.id,
              lease_owner,
              ScheduledTriggerStatus::StaleFenceSkipped,
              effective_now,
              expected_lease_expires_at_ms=entry.lease_expires_at_ms,
            )
            return (
              Some(
                DrainTriggerOutcome::StaleFenceSkipped(
                  trigger_id=entry.id,
                  trigger_key=entry.trigger_key,
                  trigger_kind=entry.trigger_kind,
                  spec_name=entry.spec_name,
                  host_entity=entry.host_entity,
                  record_id=entry.record_id,
                  expected_fence=entry.generation_fence,
                  actual_fence=None,
                  reason="CAS host precondition mismatch",
                ),
              ),
              [],
            )
          }
        }
      }

      // Mark `fired` BEFORE propagation so recurring timers (`due_at` updated in
      // `on_due_patches`) can re-arm to `pending` inside `before_commit`, while
      // leaving `match_exp` keeps `fired` intact (`status IN ('pending','leased')`).
      let _ = mark_trigger_status_in_tx(
        tx,
        entry.id,
        lease_owner,
        ScheduledTriggerStatus::Fired,
        effective_now,
        expected_lease_expires_at_ms=entry.lease_expires_at_ms,
        fired_at_ms=Some(effective_now),
      )

      let committed = if tx_events.length() > 0 {
        propagate_trigger_events_in_tx(
          self,
          controller,
          tx,
          effective_now,
          tx_events,
          skip_first_for_before_commit=false,
          max_chain_depth~,
        )
      } else {
        []
      }
      (
        Some(
          DrainTriggerOutcome::Fired(
            trigger_id=entry.id,
            trigger_key=entry.trigger_key,
            trigger_kind=entry.trigger_kind,
            spec_name=entry.spec_name,
            host_entity=entry.host_entity,
            record_id=entry.record_id,
            generation_fence=entry.generation_fence,
            mutation_count=committed.length(),
          ),
        ),
        committed,
      )
    },
  ) catch {
    err => raise AsyncError::Runtime(err)
  }

  if committed_events.length() > 0 {
    let redacted = controller.redact_mutation_events(committed_events)
    controller.notify_after_commit(
      "drain_due_triggers:" + entry.trigger_key,
      redacted,
    ) catch {
      err => raise AsyncError::Runtime(err)
    }
  }
  outcome_opt
}

///|
/// Inspects `mutations` from a `target_interaction` dispatch and returns:
/// - `mutated_due_at_ms`: the final `due_at_property` value written to `(spec.host_entity, record_id)` (if mutated);
/// - `host_control_rearmed`: `true` if `due_at_property` or `fence_property` was mutated on `(spec.host_entity, record_id)`
///   so `before_commit` may have already upserted the trigger row to `pending`.
fn inspect_target_interaction_host_reschedule(
  mutations : Array[@storage.RecordMutationEvent],
  spec : @core.ScheduledTriggerSpec,
  record_id : String,
) -> (Int64?, Bool) {
  let mut last_due : Int64? = None
  let mut control_rearmed = false
  for ev in mutations {
    if ev.record_name != spec.host_entity || ev.record_id != record_id {
      continue
    }
    match ev.kind {
      @core.MutationEventKind::Update
      | @core.MutationEventKind::Create
      | @core.MutationEventKind::Any =>
        match ev.record {
          Some(rec) => {
            let new_due_opt = read_int64_field_opt(
              rec.fields,
              spec.due_at_property,
            )
            let due_changed = ev.changed_keys.contains(spec.due_at_property) ||
              (match ev.old_record {
                Some(old) =>
                  read_int64_field_opt(old.fields, spec.due_at_property) !=
                  new_due_opt
                None => false
              })
            if due_changed {
              control_rearmed = true
              last_due = new_due_opt
            }
            match spec.fence_property {
              Some(fp) => {
                let fence_changed = ev.changed_keys.contains(fp) ||
                  (match ev.old_record {
                    Some(old) =>
                      read_int64_field_opt(old.fields, fp) !=
                      read_int64_field_opt(rec.fields, fp)
                    None => false
                  })
                if fence_changed {
                  control_rearmed = true
                }
              }
              None => ()
            }
          }
          None => ()
        }
      @core.MutationEventKind::Delete => ()
    }
  }
  (last_due, control_rearmed)
}

///|
/// Atomically reschedules a leased (or same-dispatch `before_commit`-rearmed pending) trigger
/// row to `status = 'pending'`, `due_at_ms = next_due_ms`, `attempts = 0`, clearing lease,
/// error, progress, and fired columns. Returns `false` with zero writes if lease ownership was lost.
async fn reschedule_trigger_via_defer_signal(
  controller : @runtime.Controller,
  entry : ScheduledTriggerEntry,
  lease_owner : String,
  effective_now : Int64,
  next_due_ms : Int64,
  host_control_rearmed : Bool,
  options : @runtime.DispatchOptions,
) -> Bool raise AsyncError {
  let supports_for_update = controller.capabilities().supports_for_update
  let (ok, _att, _iso) = controller.run_in_retryable_framework_transaction(
    @kernel.Cap::mint(),
    "drain_due_triggers:reschedule:" + entry.trigger_key,
    options~,
    async fn(tx, _iso, _attempt) {
      let d = tx.dialect()
      let qtable = d.quote_identifier(scheduled_trigger_table_name)
      let pending_str = ScheduledTriggerStatus::Pending.to_db_string()
      let lease_ok = verify_trigger_lease_in_tx(
        tx,
        entry.id,
        lease_owner,
        entry.lease_expires_at_ms,
        supports_for_update,
      )
      if lease_ok {
        let params : Array[@driver.SqlValue] = [
          @driver.SqlValue::Text(pending_str),
          @driver.SqlValue::Int(next_due_ms),
          @driver.SqlValue::Int(effective_now),
          @driver.SqlValue::Int(entry.id),
          @driver.SqlValue::Text(ScheduledTriggerStatus::Leased.to_db_string()),
          @driver.SqlValue::Text(lease_owner),
        ]
        let exp_clause = match entry.lease_expires_at_ms {
          Some(exp) => {
            params.push(@driver.SqlValue::Int(exp))
            " AND " +
            d.quote_identifier("lease_expires_at_ms") +
            " = " +
            d.placeholder(params.length())
          }
          None => ""
        }
        let sql = "UPDATE " +
          qtable +
          " SET " +
          d.quote_identifier("status") +
          " = " +
          d.placeholder(1) +
          ", " +
          d.quote_identifier("due_at_ms") +
          " = " +
          d.placeholder(2) +
          ", " +
          d.quote_identifier("attempts") +
          " = 0, " +
          d.quote_identifier("lease_owner") +
          " = NULL, " +
          d.quote_identifier("lease_expires_at_ms") +
          " = NULL, " +
          d.quote_identifier("last_error") +
          " = NULL, " +
          d.quote_identifier("dispatch_progress_json") +
          " = NULL, " +
          d.quote_identifier("updated_at_ms") +
          " = " +
          d.placeholder(3) +
          ", " +
          d.quote_identifier("fired_at_ms") +
          " = NULL WHERE " +
          d.quote_identifier("id") +
          " = " +
          d.placeholder(4) +
          " AND " +
          d.quote_identifier("status") +
          " = " +
          d.placeholder(5) +
          " AND " +
          d.quote_identifier("lease_owner") +
          " = " +
          d.placeholder(6) +
          exp_clause
        let res = tx.execute(sql, params) catch {
          err => raise @runtime.RuntimeError::Driver(err)
        }
        return res.rows_affected > 0L
      }
      if host_control_rearmed {
        let qsql = "SELECT " +
          d.quote_identifier("status") +
          ", " +
          d.quote_identifier("attempts") +
          ", " +
          d.quote_identifier("lease_owner") +
          " FROM " +
          qtable +
          " WHERE " +
          d.quote_identifier("id") +
          " = " +
          d.placeholder(1) +
          (if supports_for_update { " FOR UPDATE" } else { "" })
        let rows = tx.query(qsql, [@driver.SqlValue::Int(entry.id)]) catch {
          err => raise @runtime.RuntimeError::Driver(err)
        }
        if rows.length() > 0 {
          let is_pending = match rows[0].get("status") {
            Some(@driver.SqlValue::Text(st)) => st == pending_str
            _ => false
          }
          let att_zero = match rows[0].get("attempts") {
            Some(@driver.SqlValue::Int(a)) => a == 0L
            _ => false
          }
          let no_owner = match rows[0].get("lease_owner") {
            None | Some(@driver.SqlValue::Null) => true
            _ => false
          }
          if is_pending && att_zero && no_owner {
            let usql = "UPDATE " +
              qtable +
              " SET " +
              d.quote_identifier("due_at_ms") +
              " = " +
              d.placeholder(1) +
              ", " +
              d.quote_identifier("attempts") +
              " = 0, " +
              d.quote_identifier("lease_owner") +
              " = NULL, " +
              d.quote_identifier("lease_expires_at_ms") +
              " = NULL, " +
              d.quote_identifier("last_error") +
              " = NULL, " +
              d.quote_identifier("dispatch_progress_json") +
              " = NULL, " +
              d.quote_identifier("updated_at_ms") +
              " = " +
              d.placeholder(2) +
              ", " +
              d.quote_identifier("fired_at_ms") +
              " = NULL WHERE " +
              d.quote_identifier("id") +
              " = " +
              d.placeholder(3) +
              " AND " +
              d.quote_identifier("status") +
              " = " +
              d.placeholder(4) +
              " AND " +
              d.quote_identifier("attempts") +
              " = 0 AND " +
              d.quote_identifier("lease_owner") +
              " IS NULL"
            let ures = tx.execute(usql, [
              @driver.SqlValue::Int(next_due_ms),
              @driver.SqlValue::Int(effective_now),
              @driver.SqlValue::Int(entry.id),
              @driver.SqlValue::Text(pending_str),
            ]) catch {
              err => raise @runtime.RuntimeError::Driver(err)
            }
            return ures.rows_affected > 0L
          }
        }
      }
      false
    },
  ) catch {
    err => raise AsyncError::Runtime(err)
  }
  ok
}

///|
/// Confirms that `_ScheduledTrigger_` row `trigger_id` was atomically upserted by `before_commit`
/// into `status = 'pending'`, `attempts = 0`, `due_at_ms = expected_due_ms`, and `lease_owner IS NULL`.
async fn confirm_trigger_rescheduled_pending(
  driver : &@driver.DatabaseDriver,
  trigger_id : Int64,
  expected_due_ms : Int64,
) -> Bool raise AsyncError {
  let d = driver.dialect()
  let qtable = d.quote_identifier(scheduled_trigger_table_name)
  let sql = "SELECT " +
    d.quote_identifier("status") +
    ", " +
    d.quote_identifier("attempts") +
    ", " +
    d.quote_identifier("due_at_ms") +
    ", " +
    d.quote_identifier("lease_owner") +
    " FROM " +
    qtable +
    " WHERE " +
    d.quote_identifier("id") +
    " = " +
    d.placeholder(1)
  let rows = driver.query(sql, [@driver.SqlValue::Int(trigger_id)]) catch {
    err => raise AsyncError::Driver(err)
  }
  if rows.length() == 0 {
    return false
  }
  let is_pending = match rows[0].get("status") {
    Some(@driver.SqlValue::Text(st)) =>
      st == ScheduledTriggerStatus::Pending.to_db_string()
    _ => false
  }
  let att_zero = match rows[0].get("attempts") {
    Some(@driver.SqlValue::Int(a)) => a == 0L
    _ => false
  }
  let due_ok = match rows[0].get("due_at_ms") {
    Some(@driver.SqlValue::Int(dm)) => dm == expected_due_ms
    _ => false
  }
  let no_owner = match rows[0].get("lease_owner") {
    None | Some(@driver.SqlValue::Null) => true
    _ => false
  }
  is_pending && att_zero && due_ok && no_owner
}

///|
/// Executes a `ScheduledTriggerSpec` that dispatches `target_interaction` and/or
/// `target_event_source` strictly OUTSIDE any active transaction,
/// preventing nested SQLite transactions, PostgreSQL self-deadlocks, lost failure retries,
/// cross-cycle progress leakage, late-worker clobbering, and duplicate non-idempotent
/// patch/dispatch execution across retries:
/// 1. Validates lease (`status = 'leased'`, `lease_owner`, `lease_expires_at_ms`) and reads
///    authoritative `dispatch_progress_json` directly from `_ScheduledTrigger_`;
/// 2. Dispatches `target_interaction` and/or `target_event_source` outside tx, persisting
///    per-stage progress back onto `_ScheduledTrigger_.dispatch_progress_json` under strict
///    active lease ownership (stopping immediately if lease ownership was lost);
/// 3. Applies `on_due_patches` (if configured) and marks `Fired` (atomically clearing
///    `dispatch_progress_json = NULL`) in a SINGLE retryable framework transaction with full
///    in-tx lease, host, fence, deadline, and `match_exp` checks (performing zero writes on `!lease_ok`).
async fn ScheduledTriggerEngine::execute_spec_trigger_with_dispatch(
  self : ScheduledTriggerEngine,
  controller : @runtime.Controller,
  spec : @core.ScheduledTriggerSpec,
  entry : ScheduledTriggerEntry,
  lease_owner : String,
  effective_now : Int64,
  options : @runtime.DispatchOptions,
  max_chain_depth : Int32,
) -> DrainTriggerOutcome? raise AsyncError {
  // Step 1: Verify lease & load authoritative `dispatch_progress_json` from `_ScheduledTrigger_`
  let progress = match
    load_leased_trigger_progress(
      controller.driver(@kernel.Cap::mint()),
      entry.id,
      lease_owner,
      entry.lease_expires_at_ms,
    ) {
    Some(p) => p
    None => return None
  }
  let initial_stage_done = progress.inter_done || progress.es_done

  let host_opt = controller.find_one(
    spec.host_entity,
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(entry.record_id)),
  ) catch {
    err => raise AsyncError::Runtime(err)
  }
  let skip_reason_opt : (Int64?, String)? = match host_opt {
    None => Some((None, "host record not found"))
    Some(host_rec) => {
      let mut mismatch : (Int64?, String)? = None
      match spec.fence_property {
        Some(fp) => {
          let actual_fence = read_int64_field_opt(host_rec.fields, fp)
          if actual_fence != Some(entry.generation_fence) {
            mismatch = Some((actual_fence, "generation_fence mismatch"))
          }
        }
        None => ()
      }
      if mismatch is None && !initial_stage_done {
        let cur_due = read_int64_field_opt(
          host_rec.fields,
          spec.due_at_property,
        )
        match cur_due {
          None =>
            mismatch = Some(
              (
                Some(read_fence_field_val(host_rec.fields, spec.fence_property)),
                "due_at_property cleared",
              ),
            )
          Some(d) if d > effective_now =>
            mismatch = Some(
              (
                Some(read_fence_field_val(host_rec.fields, spec.fence_property)),
                "deadline rescheduled to future",
              ),
            )
          Some(_) => ()
        }
      }
      if mismatch is None && !initial_stage_done {
        let matches = check_spec_match_exp_outside_tx(
          controller,
          spec,
          entry.record_id,
          host_rec.fields,
        ) catch {
          err => raise AsyncError::Runtime(err)
        }
        if !matches {
          mismatch = Some(
            (
              Some(read_fence_field_val(host_rec.fields, spec.fence_property)),
              "host record no longer matches match_exp",
            ),
          )
        }
      }
      mismatch
    }
  }

  match skip_reason_opt {
    Some((actual_fence, reason)) => {
      let (marked, _att, _iso) = controller.run_in_retryable_framework_transaction(
        @kernel.Cap::mint(),
        "drain_due_triggers:skip:" + entry.trigger_key,
        options~,
        async fn(tx, _iso, _attempt) {
          let affected = mark_trigger_status_in_tx(
            tx,
            entry.id,
            lease_owner,
            ScheduledTriggerStatus::StaleFenceSkipped,
            effective_now,
            expected_lease_expires_at_ms=entry.lease_expires_at_ms,
          )
          affected > 0L
        },
      ) catch {
        err => raise AsyncError::Runtime(err)
      }
      if !marked {
        return None
      }
      return Some(
        DrainTriggerOutcome::StaleFenceSkipped(
          trigger_id=entry.id,
          trigger_key=entry.trigger_key,
          trigger_kind=entry.trigger_kind,
          spec_name=entry.spec_name,
          host_entity=entry.host_entity,
          record_id=entry.record_id,
          expected_fence=entry.generation_fence,
          actual_fence~,
          reason~,
        ),
      )
    }
    None => ()
  }

  let mut total_mutations : Int32 = 0

  // Step 2: Dispatch `target_interaction` and/or `target_event_source` OUTSIDE any tx,
  // BEFORE mutating host via `on_due_patches`. Because `before_commit` never cancels `leased`
  // rows, our worker retains authoritative ownership across host AND related-entity edits.
  // Per-stage progress is persisted directly onto `_ScheduledTrigger_.dispatch_progress_json`
  // guarded by active lease ownership.
  match spec.target_interaction {
    Some(iname) if !progress.inter_done => {
      let ictx = build_trigger_interaction_context(spec, entry, effective_now)
      let dispatch_opts = options.with_internal_credential(
        @runtime.InternalDispatchCredential::system(
          "scheduled_trigger:" + spec.name,
        ),
      )
      let res = controller.dispatch(iname, ictx, options=dispatch_opts) catch {
        err => raise AsyncError::Runtime(err)
      }
      let (mutated_due_opt, host_control_rearmed) = inspect_target_interaction_host_reschedule(
        res.mutations,
        spec,
        entry.record_id,
      )
      // Path A: explicit deferral signal emitted by `ActionWriteContext::defer_scheduled_trigger`.
      // Short-circuits immediately before `save_trigger_dispatch_progress`, `target_event_source`,
      // and `on_due_patches`, resetting `attempts = 0` and returning `Rescheduled`.
      match @runtime.extract_deferred_trigger_due_at_ms(res) {
        Some(next_due_ms) => {
          let rescheduled = reschedule_trigger_via_defer_signal(
            controller, entry, lease_owner, effective_now, next_due_ms, host_control_rearmed,
            options,
          )
          if !rescheduled {
            return None
          }
          return Some(
            DrainTriggerOutcome::Rescheduled(
              trigger_id=entry.id,
              trigger_key=entry.trigger_key,
              trigger_kind=entry.trigger_kind,
              spec_name=entry.spec_name,
              host_entity=entry.host_entity,
              record_id=entry.record_id,
              next_due_at_ms=next_due_ms,
            ),
          )
        }
        None => ()
      }
      // Path B: `target_interaction` directly updated host `due_at_property` to future
      // `new_due > effective_now`, which `before_commit` atomically upserted as `pending`
      // with `attempts = 0`. Short-circuits remaining stages and returns `Rescheduled`.
      match mutated_due_opt {
        Some(new_due) if new_due > effective_now => {
          let confirmed = confirm_trigger_rescheduled_pending(
            controller.driver(@kernel.Cap::mint()),
            entry.id,
            new_due,
          )
          if confirmed {
            return Some(
              DrainTriggerOutcome::Rescheduled(
                trigger_id=entry.id,
                trigger_key=entry.trigger_key,
                trigger_kind=entry.trigger_kind,
                spec_name=entry.spec_name,
                host_entity=entry.host_entity,
                record_id=entry.record_id,
                next_due_at_ms=new_due,
              ),
            )
          }
        }
        _ => ()
      }
      total_mutations = total_mutations + res.mutations.length()
      progress.inter_done = true
      if spec.target_event_source is Some(_) || spec.on_due_patches.length() > 0 {
        let saved = save_trigger_dispatch_progress(
          controller, entry, lease_owner, effective_now, progress,
        )
        if !saved {
          return None
        }
      }
    }
    _ => ()
  }
  match spec.target_event_source {
    Some(es_name) if !progress.es_done => {
      let es_ctx = build_trigger_event_source_context(
        controller.schema,
        controller.storage(@kernel.Cap::mint()).table_map(@kernel.Cap::mint()),
        es_name,
        spec,
        entry,
        effective_now,
      )
      let res = controller.dispatch_event_source(es_name, es_ctx, options~) catch {
        err => raise AsyncError::Runtime(err)
      }
      total_mutations = total_mutations + res.mutations.length()
      progress.es_done = true
      if spec.on_due_patches.length() > 0 {
        let saved = save_trigger_dispatch_progress(
          controller, entry, lease_owner, effective_now, progress,
        )
        if !saved {
          return None
        }
      }
    }
    _ => ()
  }

  let any_stage_done = progress.inter_done || progress.es_done

  // Step 3: Atomically apply `on_due_patches` (if any) under strict `leased + lease_owner + lease_expires_at_ms`
  // ownership, mark `Fired` (clearing `dispatch_progress_json = NULL`), and propagate!
  let supports_for_update = controller.capabilities().supports_for_update
  let ((final_outcome_opt, committed_events), _att, _iso) = controller.run_in_retryable_framework_transaction(
    @kernel.Cap::mint(),
    "drain_due_triggers:finalize:" + entry.trigger_key,
    options~,
    async fn(tx, _iso, _attempt) {
      let lease_ok = verify_trigger_lease_in_tx(
        tx,
        entry.id,
        lease_owner,
        entry.lease_expires_at_ms,
        supports_for_update,
      )
      if !lease_ok {
        // Lease was lost (cancelled, re-armed, or reclaimed by another active worker):
        // perform ZERO writes so active successor progress is never wiped.
        // If Step 2 dispatch itself re-armed this trigger to a NEW future `pending` deadline
        // (`attempts = 0`), preserve that `pending` row while reporting `Fired`.
        if any_stage_done && spec.on_due_patches.length() == 0 {
          let d = tx.dialect()
          let qtable = d.quote_identifier(scheduled_trigger_table_name)
          let qsql = "SELECT " +
            d.quote_identifier("status") +
            ", " +
            d.quote_identifier("attempts") +
            ", " +
            d.quote_identifier("due_at_ms") +
            " FROM " +
            qtable +
            " WHERE " +
            d.quote_identifier("id") +
            " = " +
            d.placeholder(1)
          let rows = tx.query(qsql, [@driver.SqlValue::Int(entry.id)]) catch {
            err => raise @runtime.RuntimeError::Driver(err)
          }
          if rows.length() > 0 {
            match
              (
                rows[0].get("status"),
                rows[0].get("attempts"),
                rows[0].get("due_at_ms"),
              ) {
              (
                Some(@driver.SqlValue::Text(st)),
                Some(@driver.SqlValue::Int(att)),
                Some(@driver.SqlValue::Int(nd)),
              ) if st == ScheduledTriggerStatus::Pending.to_db_string() &&
                att == 0L &&
                nd != entry.due_at_ms =>
                return (
                  Some(
                    DrainTriggerOutcome::Fired(
                      trigger_id=entry.id,
                      trigger_key=entry.trigger_key,
                      trigger_kind=entry.trigger_kind,
                      spec_name=entry.spec_name,
                      host_entity=entry.host_entity,
                      record_id=entry.record_id,
                      generation_fence=entry.generation_fence,
                      mutation_count=total_mutations,
                    ),
                  ),
                  [],
                )
              _ => ()
            }
          }
        }
        return (None, [])
      }
      let tx_events : Array[@storage.RecordMutationEvent] = []
      if spec.on_due_patches.length() > 0 {
        let host_in_tx = controller
          .storage(@kernel.Cap::mint())
          .find_one_in_tx(
            tx,
            spec.host_entity,
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(entry.record_id)),
            for_update=supports_for_update,
          ) catch {
            err => raise @runtime.RuntimeError::Storage(err)
          }
        let host_rec = match host_in_tx {
          Some(r) => r
          None => {
            let _ = mark_trigger_status_in_tx(
              tx,
              entry.id,
              lease_owner,
              ScheduledTriggerStatus::StaleFenceSkipped,
              effective_now,
              expected_lease_expires_at_ms=entry.lease_expires_at_ms,
            )
            return (
              Some(
                DrainTriggerOutcome::StaleFenceSkipped(
                  trigger_id=entry.id,
                  trigger_key=entry.trigger_key,
                  trigger_kind=entry.trigger_kind,
                  spec_name=entry.spec_name,
                  host_entity=entry.host_entity,
                  record_id=entry.record_id,
                  expected_fence=entry.generation_fence,
                  actual_fence=None,
                  reason="host record not found",
                ),
              ),
              [],
            )
          }
        }
        match spec.fence_property {
          Some(fp) => {
            let actual_fence = read_int64_field_opt(host_rec.fields, fp)
            if actual_fence != Some(entry.generation_fence) {
              let _ = mark_trigger_status_in_tx(
                tx,
                entry.id,
                lease_owner,
                ScheduledTriggerStatus::StaleFenceSkipped,
                effective_now,
                expected_lease_expires_at_ms=entry.lease_expires_at_ms,
              )
              return (
                Some(
                  DrainTriggerOutcome::StaleFenceSkipped(
                    trigger_id=entry.id,
                    trigger_key=entry.trigger_key,
                    trigger_kind=entry.trigger_kind,
                    spec_name=entry.spec_name,
                    host_entity=entry.host_entity,
                    record_id=entry.record_id,
                    expected_fence=entry.generation_fence,
                    actual_fence~,
                    reason="generation_fence mismatch",
                  ),
                ),
                [],
              )
            }
          }
          None => ()
        }
        if !any_stage_done {
          let cur_due_opt = read_int64_field_opt(
            host_rec.fields,
            spec.due_at_property,
          )
          match cur_due_opt {
            None => {
              let _ = mark_trigger_status_in_tx(
                tx,
                entry.id,
                lease_owner,
                ScheduledTriggerStatus::StaleFenceSkipped,
                effective_now,
                expected_lease_expires_at_ms=entry.lease_expires_at_ms,
              )
              return (
                Some(
                  DrainTriggerOutcome::StaleFenceSkipped(
                    trigger_id=entry.id,
                    trigger_key=entry.trigger_key,
                    trigger_kind=entry.trigger_kind,
                    spec_name=entry.spec_name,
                    host_entity=entry.host_entity,
                    record_id=entry.record_id,
                    expected_fence=entry.generation_fence,
                    actual_fence=Some(
                      read_fence_field_val(host_rec.fields, spec.fence_property),
                    ),
                    reason="due_at_property cleared",
                  ),
                ),
                [],
              )
            }
            Some(cur_due) if cur_due > effective_now => {
              let _ = mark_trigger_status_in_tx(
                tx,
                entry.id,
                lease_owner,
                ScheduledTriggerStatus::StaleFenceSkipped,
                effective_now,
                expected_lease_expires_at_ms=entry.lease_expires_at_ms,
              )
              return (
                Some(
                  DrainTriggerOutcome::StaleFenceSkipped(
                    trigger_id=entry.id,
                    trigger_key=entry.trigger_key,
                    trigger_kind=entry.trigger_kind,
                    spec_name=entry.spec_name,
                    host_entity=entry.host_entity,
                    record_id=entry.record_id,
                    expected_fence=entry.generation_fence,
                    actual_fence=Some(
                      read_fence_field_val(host_rec.fields, spec.fence_property),
                    ),
                    reason="deadline rescheduled to future",
                  ),
                ),
                [],
              )
            }
            Some(_) => ()
          }
          let still_matches = check_spec_match_exp_in_tx(
            controller.storage(@kernel.Cap::mint()),
            tx,
            spec,
            entry.record_id,
            host_rec.fields,
          )
          if !still_matches {
            let _ = mark_trigger_status_in_tx(
              tx,
              entry.id,
              lease_owner,
              ScheduledTriggerStatus::StaleFenceSkipped,
              effective_now,
              expected_lease_expires_at_ms=entry.lease_expires_at_ms,
            )
            return (
              Some(
                DrainTriggerOutcome::StaleFenceSkipped(
                  trigger_id=entry.id,
                  trigger_key=entry.trigger_key,
                  trigger_kind=entry.trigger_kind,
                  spec_name=entry.spec_name,
                  host_entity=entry.host_entity,
                  record_id=entry.record_id,
                  expected_fence=entry.generation_fence,
                  actual_fence=Some(
                    read_fence_field_val(host_rec.fields, spec.fence_property),
                  ),
                  reason="host record no longer matches match_exp",
                ),
              ),
              [],
            )
          }
        }
        let event_fields = payload_json_to_sql_map(entry.payload)
        let eval_ctx = PatchEvalContext::new(
          host_rec.fields,
          effective_now,
          event_fields~,
          event_json=Some(entry.payload),
        )
        let patch = eval_field_patches(
          controller.storage(@kernel.Cap::mint()).table_map(@kernel.Cap::mint()),
          spec.host_entity,
          spec.on_due_patches,
          eval_ctx,
        ) catch {
          err =>
            raise @runtime.RuntimeError::ComputationFailed(
              computation=entry.spec_name,
              message=async_error_message(err),
            )
        }
        if !patch.is_empty() {
          let expected_fence : (String, @driver.SqlValue)? = match
            spec.fence_property {
            Some(fp) =>
              Some((fp, @driver.SqlValue::Int(entry.generation_fence)))
            None => None
          }
          let cas_out = controller
            .storage(@kernel.Cap::mint())
            .compare_and_set_record_in_tx(
              @kernel.Cap::mint(),
              tx,
              spec.host_entity,
              entry.record_id,
              patch,
              tx_events,
              expected_fence~,
              old_record_policy=controller.effective_update_old_record_policy(
                spec.host_entity,
              ),
            ) catch {
              err => raise @runtime.RuntimeError::Storage(err)
            }
          match cas_out {
            @storage.CasUpdateOutcome::Applied(_) =>
              @runtime.delete_row_if_patched_so_in_tx(
                @kernel.Cap::mint(),
                controller.storage(@kernel.Cap::mint()),
                tx,
                spec.host_entity,
                entry.record_id,
                patch,
                tx_events,
              )
            @storage.CasUpdateOutcome::FenceMismatch(actual~) => {
              let actual_i = match actual {
                @driver.SqlValue::Int(i) => Some(i)
                _ => None
              }
              let _ = mark_trigger_status_in_tx(
                tx,
                entry.id,
                lease_owner,
                ScheduledTriggerStatus::StaleFenceSkipped,
                effective_now,
                expected_lease_expires_at_ms=entry.lease_expires_at_ms,
              )
              return (
                Some(
                  DrainTriggerOutcome::StaleFenceSkipped(
                    trigger_id=entry.id,
                    trigger_key=entry.trigger_key,
                    trigger_kind=entry.trigger_kind,
                    spec_name=entry.spec_name,
                    host_entity=entry.host_entity,
                    record_id=entry.record_id,
                    expected_fence=entry.generation_fence,
                    actual_fence=actual_i,
                    reason="CAS fence mismatch",
                  ),
                ),
                [],
              )
            }
            _ => {
              let _ = mark_trigger_status_in_tx(
                tx,
                entry.id,
                lease_owner,
                ScheduledTriggerStatus::StaleFenceSkipped,
                effective_now,
                expected_lease_expires_at_ms=entry.lease_expires_at_ms,
              )
              return (
                Some(
                  DrainTriggerOutcome::StaleFenceSkipped(
                    trigger_id=entry.id,
                    trigger_key=entry.trigger_key,
                    trigger_kind=entry.trigger_kind,
                    spec_name=entry.spec_name,
                    host_entity=entry.host_entity,
                    record_id=entry.record_id,
                    expected_fence=entry.generation_fence,
                    actual_fence=None,
                    reason="CAS host precondition mismatch",
                  ),
                ),
                [],
              )
            }
          }
        }
      }

      // Mark `fired` BEFORE propagation under strict `leased + lease_owner + lease_expires_at_ms`
      // ownership (atomically clearing `dispatch_progress_json = NULL`), so recurring `on_due_patches`
      // can re-arm to `pending`, while leaving `match_exp` keeps `fired` intact.
      let _ = mark_trigger_status_in_tx(
        tx,
        entry.id,
        lease_owner,
        ScheduledTriggerStatus::Fired,
        effective_now,
        expected_lease_expires_at_ms=entry.lease_expires_at_ms,
        fired_at_ms=Some(effective_now),
      )

      let committed = if tx_events.length() > 0 {
        propagate_trigger_events_in_tx(
          self,
          controller,
          tx,
          effective_now,
          tx_events,
          skip_first_for_before_commit=false,
          max_chain_depth~,
        )
      } else {
        []
      }
      (
        Some(
          DrainTriggerOutcome::Fired(
            trigger_id=entry.id,
            trigger_key=entry.trigger_key,
            trigger_kind=entry.trigger_kind,
            spec_name=entry.spec_name,
            host_entity=entry.host_entity,
            record_id=entry.record_id,
            generation_fence=entry.generation_fence,
            mutation_count=total_mutations + committed.length(),
          ),
        ),
        committed,
      )
    },
  ) catch {
    err => raise AsyncError::Runtime(err)
  }

  if committed_events.length() > 0 {
    controller.notify_after_commit(
      "drain_due_triggers:" + entry.trigger_key,
      controller.redact_mutation_events(committed_events),
    ) catch {
      err => raise AsyncError::Runtime(err)
    }
  }
  final_outcome_opt
}

///|
/// Executes a `RealTime` / `on_schedule_timer` due trigger inside a single retryable
/// framework transaction.
async fn ScheduledTriggerEngine::execute_realtime_trigger(
  self : ScheduledTriggerEngine,
  controller : @runtime.Controller,
  entry : ScheduledTriggerEntry,
  lease_owner : String,
  effective_now : Int64,
  options : @runtime.DispatchOptions,
  max_chain_depth : Int32,
) -> DrainTriggerOutcome? raise AsyncError {
  let supports_for_update = controller.capabilities().supports_for_update
  let ((outcome_opt, committed_events), _attempts, _iso) = controller.run_in_retryable_framework_transaction(
    @kernel.Cap::mint(),
    "drain_due_triggers:realtime:" + entry.trigger_key,
    options~,
    async fn(tx, _iso, _attempt) {
      let lease_ok = verify_trigger_lease_in_tx(
        tx,
        entry.id,
        lease_owner,
        entry.lease_expires_at_ms,
        supports_for_update,
      )
      if !lease_ok {
        return (None, [])
      }
      // No computation takes a tick of an older key for its own, so firing it
      // would lose the timer.
      guard @storage.ComputationTimer::from_key(entry.trigger_key)
        is Some(timer) else {
        raise older_computation_timer_error(entry.trigger_key)
      }
      // The row the timer is for must still be there, at the fence the payload
      // names, if it names one.
      let storage = controller.storage(@kernel.Cap::mint())
      let table_map = storage.table_map(@kernel.Cap::mint())
      if timer.host_id is Some(host_id) &&
        (
          table_map.is_entity_or_entity_view(entry.host_entity) ||
          table_map.is_relation_or_relation_view(entry.host_entity)
        ) {
        let host_opt = try {
          if table_map.is_relation_or_relation_view(entry.host_entity) {
            storage.find_relation_by_id_in_tx(tx, entry.host_entity, host_id)
          } else {
            storage.find_one_in_tx(
              tx,
              entry.host_entity,
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(host_id)),
              for_update=supports_for_update,
            )
          }
        } catch {
          err => raise @runtime.RuntimeError::Storage(err)
        }
        match host_opt {
          None => {
            let _ = mark_trigger_status_in_tx(
              tx,
              entry.id,
              lease_owner,
              ScheduledTriggerStatus::StaleFenceSkipped,
              effective_now,
              expected_lease_expires_at_ms=entry.lease_expires_at_ms,
            )
            return (
              Some(
                DrainTriggerOutcome::StaleFenceSkipped(
                  trigger_id=entry.id,
                  trigger_key=entry.trigger_key,
                  trigger_kind=entry.trigger_kind,
                  spec_name=entry.spec_name,
                  host_entity=entry.host_entity,
                  record_id=entry.record_id,
                  expected_fence=entry.generation_fence,
                  actual_fence=None,
                  reason="realtime host record not found",
                ),
              ),
              [],
            )
          }
          Some(host_rec) =>
            match entry.payload {
              Object(map) =>
                match map.get("fence_property") {
                  Some(String(fp)) if fp.length() > 0 => {
                    let actual_fence = read_int64_field_opt(host_rec.fields, fp)
                    if actual_fence != Some(entry.generation_fence) {
                      let _ = mark_trigger_status_in_tx(
                        tx,
                        entry.id,
                        lease_owner,
                        ScheduledTriggerStatus::StaleFenceSkipped,
                        effective_now,
                        expected_lease_expires_at_ms=entry.lease_expires_at_ms,
                      )
                      return (
                        Some(
                          DrainTriggerOutcome::StaleFenceSkipped(
                            trigger_id=entry.id,
                            trigger_key=entry.trigger_key,
                            trigger_kind=entry.trigger_kind,
                            spec_name=entry.spec_name,
                            host_entity=entry.host_entity,
                            record_id=entry.record_id,
                            expected_fence=entry.generation_fence,
                            actual_fence~,
                            reason="realtime generation_fence mismatch",
                          ),
                        ),
                        [],
                      )
                    }
                  }
                  _ => ()
                }
              _ => ()
            }
        }
      }

      // Mark `fired` BEFORE propagation so any computation that sets the same
      // timer again cleanly re-arms the row to `pending` for the next tick.
      let _ = mark_trigger_status_in_tx(
        tx,
        entry.id,
        lease_owner,
        ScheduledTriggerStatus::Fired,
        effective_now,
        expected_lease_expires_at_ms=entry.lease_expires_at_ms,
        fired_at_ms=Some(effective_now),
      )

      let tick_fields : Map[String, @driver.SqlValue] = Map([])
      tick_fields.set("now_ms", @driver.SqlValue::Int(effective_now))
      tick_fields.set("trigger_key", @driver.SqlValue::Text(entry.trigger_key))
      tick_fields.set("spec_name", @driver.SqlValue::Text(entry.spec_name))
      tick_fields.set("host_entity", @driver.SqlValue::Text(entry.host_entity))
      tick_fields.set("record_id", @driver.SqlValue::Text(entry.record_id))
      tick_fields.set(
        "generation_fence",
        @driver.SqlValue::Int(entry.generation_fence),
      )
      let tick_event = @storage.RecordMutationEvent::new(
        kind=@core.MutationEventKind::Update,
        record_name=@runtime.clock_tick_event_record_name,
        record_id=effective_now.to_string(),
        record=Some(@storage.Record::new(fields=tick_fields)),
        old_record=None,
        changed_keys=["now_ms"],
      )
      let tx_events : Array[@storage.RecordMutationEvent] = [tick_event]
      let derived_events = propagate_trigger_events_in_tx(
        self,
        controller,
        tx,
        effective_now,
        tx_events,
        skip_first_for_before_commit=true,
        max_chain_depth~,
      )
      (
        Some(
          DrainTriggerOutcome::Fired(
            trigger_id=entry.id,
            trigger_key=entry.trigger_key,
            trigger_kind=entry.trigger_kind,
            spec_name=entry.spec_name,
            host_entity=entry.host_entity,
            record_id=entry.record_id,
            generation_fence=entry.generation_fence,
            mutation_count=derived_events.length(),
          ),
        ),
        derived_events,
      )
    },
  ) catch {
    err => raise AsyncError::Runtime(err)
  }

  if committed_events.length() > 0 {
    controller.notify_after_commit(
      "drain_due_triggers:" + entry.trigger_key,
      controller.redact_mutation_events(committed_events),
    ) catch {
      err => raise AsyncError::Runtime(err)
    }
  }
  outcome_opt
}

///|
/// Builds the canonical `_RealDictionary_` settlement key for an `ExternalProcess` host.
fn external_process_settled_dict_key(
  process_name : String,
  record_id : String,
) -> String {
  @storage.external_process_settlement_prefix + process_name + ":" + record_id
}

///|
/// Checks whether a `_RealDictionary_` settlement marker indicates a terminal outcome
/// for `attempt_fence`. Delegates to the single authoritative
/// `parse_external_process_settled_marker` parser in `external_process.mbt`.
fn is_external_process_fence_terminally_settled(
  stored : @driver.SqlValue?,
  attempt_fence : Int64,
) -> Bool {
  match parse_external_process_settled_marker(stored, attempt_fence) {
    ExternalProcessSettledMarker::Terminal(_) => true
    _ => false
  }
}

///|
/// Executes an `ExternalProcessTimeout` due trigger atomically inside a single retryable
/// framework transaction, enforcing `attempt_fence == generation_fence` and `_RealDictionary_`
/// terminal idempotency.
async fn ScheduledTriggerEngine::execute_external_process_timeout_trigger(
  self : ScheduledTriggerEngine,
  controller : @runtime.Controller,
  proc : @core.ExternalProcessSpec,
  entry : ScheduledTriggerEntry,
  lease_owner : String,
  effective_now : Int64,
  options : @runtime.DispatchOptions,
  max_chain_depth : Int32,
) -> DrainTriggerOutcome? raise AsyncError {
  let supports_for_update = controller.capabilities().supports_for_update
  let ((outcome_opt, committed_events), _attempts, _iso) = controller.run_in_retryable_framework_transaction(
    @kernel.Cap::mint(),
    "drain_due_triggers:extproc:" + entry.trigger_key,
    options~,
    async fn(tx, _iso, _attempt) {
      let lease_ok = verify_trigger_lease_in_tx(
        tx,
        entry.id,
        lease_owner,
        entry.lease_expires_at_ms,
        supports_for_update,
      )
      if !lease_ok {
        return (None, [])
      }
      let host_opt = controller
        .storage(@kernel.Cap::mint())
        .find_one_in_tx(
          tx,
          proc.host_entity,
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(entry.record_id)),
          for_update=supports_for_update,
        ) catch {
          err => raise @runtime.RuntimeError::Storage(err)
        }
      let host_rec = match host_opt {
        Some(r) => r
        None => {
          let _ = mark_trigger_status_in_tx(
            tx,
            entry.id,
            lease_owner,
            ScheduledTriggerStatus::StaleFenceSkipped,
            effective_now,
            expected_lease_expires_at_ms=entry.lease_expires_at_ms,
          )
          return (
            Some(
              DrainTriggerOutcome::StaleFenceSkipped(
                trigger_id=entry.id,
                trigger_key=entry.trigger_key,
                trigger_kind=entry.trigger_kind,
                spec_name=entry.spec_name,
                host_entity=entry.host_entity,
                record_id=entry.record_id,
                expected_fence=entry.generation_fence,
                actual_fence=None,
                reason="external process host record not found",
              ),
            ),
            [],
          )
        }
      }
      let actual_fence = read_int64_field_opt(
        host_rec.fields,
        proc.attempt_fence_property,
      )
      if entry.generation_fence <= 0L ||
        actual_fence != Some(entry.generation_fence) {
        let _ = mark_trigger_status_in_tx(
          tx,
          entry.id,
          lease_owner,
          ScheduledTriggerStatus::StaleFenceSkipped,
          effective_now,
          expected_lease_expires_at_ms=entry.lease_expires_at_ms,
        )
        return (
          Some(
            DrainTriggerOutcome::StaleFenceSkipped(
              trigger_id=entry.id,
              trigger_key=entry.trigger_key,
              trigger_kind=entry.trigger_kind,
              spec_name=entry.spec_name,
              host_entity=entry.host_entity,
              record_id=entry.record_id,
              expected_fence=entry.generation_fence,
              actual_fence~,
              reason="external process attempt_fence mismatch",
            ),
          ),
          [],
        )
      }

      let dict_key = external_process_settled_dict_key(
        proc.name,
        entry.record_id,
      )
      let settled_val = controller
        .storage(@kernel.Cap::mint())
        .get_global_value_in_tx(tx, dict_key) catch {
          err => raise @runtime.RuntimeError::Storage(err)
        }
      if is_external_process_fence_terminally_settled(
          settled_val,
          entry.generation_fence,
        ) {
        let _ = mark_trigger_status_in_tx(
          tx,
          entry.id,
          lease_owner,
          ScheduledTriggerStatus::StaleFenceSkipped,
          effective_now,
          expected_lease_expires_at_ms=entry.lease_expires_at_ms,
        )
        return (
          Some(
            DrainTriggerOutcome::StaleFenceSkipped(
              trigger_id=entry.id,
              trigger_key=entry.trigger_key,
              trigger_kind=entry.trigger_kind,
              spec_name=entry.spec_name,
              host_entity=entry.host_entity,
              record_id=entry.record_id,
              expected_fence=entry.generation_fence,
              actual_fence~,
              reason="external process attempt already settled",
            ),
          ),
          [],
        )
      }
      match
        external_process_host_left_inflight_state(
          proc,
          host_rec.fields,
          settled_val,
          entry.generation_fence,
        ) {
        Some(cur_state) => {
          let _ = mark_trigger_status_in_tx(
            tx,
            entry.id,
            lease_owner,
            ScheduledTriggerStatus::StaleFenceSkipped,
            effective_now,
            expected_lease_expires_at_ms=entry.lease_expires_at_ms,
          )
          return (
            Some(
              DrainTriggerOutcome::StaleFenceSkipped(
                trigger_id=entry.id,
                trigger_key=entry.trigger_key,
                trigger_kind=entry.trigger_kind,
                spec_name=entry.spec_name,
                host_entity=entry.host_entity,
                record_id=entry.record_id,
                expected_fence=entry.generation_fence,
                actual_fence~,
                reason="external process host left in-flight state (" +
                  cur_state +
                  ")",
              ),
            ),
            [],
          )
        }
        None => ()
      }
      if proc.settle_host_match is Some(_) {
        let settle_ok = check_external_process_settle_host_match_in_tx(
          controller.storage(@kernel.Cap::mint()),
          tx,
          proc,
          entry.record_id,
          host_rec.fields,
        )
        if !settle_ok {
          let _ = mark_trigger_status_in_tx(
            tx,
            entry.id,
            lease_owner,
            ScheduledTriggerStatus::StaleFenceSkipped,
            effective_now,
            expected_lease_expires_at_ms=entry.lease_expires_at_ms,
          )
          return (
            Some(
              DrainTriggerOutcome::StaleFenceSkipped(
                trigger_id=entry.id,
                trigger_key=entry.trigger_key,
                trigger_kind=entry.trigger_kind,
                spec_name=entry.spec_name,
                host_entity=entry.host_entity,
                record_id=entry.record_id,
                expected_fence=entry.generation_fence,
                actual_fence~,
                reason="external process settle_host_match unsatisfied",
              ),
            ),
            [],
          )
        }
      }

      let event_fields = payload_json_to_sql_map(entry.payload)
      let eval_ctx = PatchEvalContext::new(
        host_rec.fields,
        effective_now,
        event_fields~,
        event_json=Some(entry.payload),
      )
      let patch = eval_field_patches(
        controller.storage(@kernel.Cap::mint()).table_map(@kernel.Cap::mint()),
        proc.host_entity,
        proc.on_expired,
        eval_ctx,
      ) catch {
        err =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=proc.name,
            message=async_error_message(err),
          )
      }
      let tx_events : Array[@storage.RecordMutationEvent] = []
      if !patch.is_empty() {
        let cas_out = controller
          .storage(@kernel.Cap::mint())
          .compare_and_set_record_in_tx(
            @kernel.Cap::mint(),
            tx,
            proc.host_entity,
            entry.record_id,
            patch,
            tx_events,
            expected_fence=Some(
              (
                proc.attempt_fence_property,
                @driver.SqlValue::Int(entry.generation_fence),
              ),
            ),
            old_record_policy=controller.effective_update_old_record_policy(
              proc.host_entity,
            ),
          ) catch {
            err => raise @runtime.RuntimeError::Storage(err)
          }
        match cas_out {
          @storage.CasUpdateOutcome::Applied(_) =>
            @runtime.delete_row_if_patched_so_in_tx(
              @kernel.Cap::mint(),
              controller.storage(@kernel.Cap::mint()),
              tx,
              proc.host_entity,
              entry.record_id,
              patch,
              tx_events,
            )
          @storage.CasUpdateOutcome::FenceMismatch(actual~) => {
            let actual_i = match actual {
              @driver.SqlValue::Int(i) => Some(i)
              _ => None
            }
            let _ = mark_trigger_status_in_tx(
              tx,
              entry.id,
              lease_owner,
              ScheduledTriggerStatus::StaleFenceSkipped,
              effective_now,
              expected_lease_expires_at_ms=entry.lease_expires_at_ms,
            )
            return (
              Some(
                DrainTriggerOutcome::StaleFenceSkipped(
                  trigger_id=entry.id,
                  trigger_key=entry.trigger_key,
                  trigger_kind=entry.trigger_kind,
                  spec_name=entry.spec_name,
                  host_entity=entry.host_entity,
                  record_id=entry.record_id,
                  expected_fence=entry.generation_fence,
                  actual_fence=actual_i,
                  reason="external process CAS fence mismatch",
                ),
              ),
              [],
            )
          }
          _ => {
            let _ = mark_trigger_status_in_tx(
              tx,
              entry.id,
              lease_owner,
              ScheduledTriggerStatus::StaleFenceSkipped,
              effective_now,
              expected_lease_expires_at_ms=entry.lease_expires_at_ms,
            )
            return (
              Some(
                DrainTriggerOutcome::StaleFenceSkipped(
                  trigger_id=entry.id,
                  trigger_key=entry.trigger_key,
                  trigger_kind=entry.trigger_kind,
                  spec_name=entry.spec_name,
                  host_entity=entry.host_entity,
                  record_id=entry.record_id,
                  expected_fence=entry.generation_fence,
                  actual_fence=None,
                  reason="external process CAS precondition mismatch",
                ),
              ),
              [],
            )
          }
        }
      }

      controller
      .storage(@kernel.Cap::mint())
      .set_global_value_in_tx(
        @kernel.Cap::mint(),
        tx,
        dict_key,
        @driver.SqlValue::Text(entry.generation_fence.to_string() + ":expired"),
      ) catch {
        err => raise @runtime.RuntimeError::Storage(err)
      }
      let _ = mark_trigger_status_in_tx(
        tx,
        entry.id,
        lease_owner,
        ScheduledTriggerStatus::Fired,
        effective_now,
        expected_lease_expires_at_ms=entry.lease_expires_at_ms,
        fired_at_ms=Some(effective_now),
      )

      let committed = if tx_events.length() > 0 {
        propagate_trigger_events_in_tx(
          self,
          controller,
          tx,
          effective_now,
          tx_events,
          skip_first_for_before_commit=false,
          max_chain_depth~,
        )
      } else {
        []
      }
      (
        Some(
          DrainTriggerOutcome::Fired(
            trigger_id=entry.id,
            trigger_key=entry.trigger_key,
            trigger_kind=entry.trigger_kind,
            spec_name=entry.spec_name,
            host_entity=entry.host_entity,
            record_id=entry.record_id,
            generation_fence=entry.generation_fence,
            mutation_count=committed.length(),
          ),
        ),
        committed,
      )
    },
  ) catch {
    err => raise AsyncError::Runtime(err)
  }

  if committed_events.length() > 0 {
    controller.notify_after_commit(
      "drain_due_triggers:" + entry.trigger_key,
      controller.redact_mutation_events(committed_events),
    ) catch {
      err => raise AsyncError::Runtime(err)
    }
  }
  outcome_opt
}

///|
/// Claims up to `limit` due `_ScheduledTrigger_` entries (`due_at_ms <= now_ms` or
/// expired leases) with multi-replica safety (PostgreSQL `FOR UPDATE SKIP LOCKED`,
/// SQLite atomic CAS) and executes each trigger under generation-fence protection
/// across due trigger rows.
///
/// Raises `AsyncError::InvalidConfiguration`, before anything is claimed, when
/// the engine's schema does not say the same as `controller.schema`.
pub async fn ScheduledTriggerEngine::drain_due_triggers(
  self : ScheduledTriggerEngine,
  controller : @runtime.Controller,
  now_ms~ : Int64? = None,
  limit~ : Int32 = 50,
  lease_owner~ : String = "default-timer-worker",
  lease_timeout_ms~ : Int64? = None,
  options~ : @runtime.DispatchOptions = @runtime.DispatchOptions::default(),
  max_chain_depth~ : Int32 = 8,
) -> Array[DrainTriggerOutcome] raise AsyncError {
  let _ = self.schema.bound_to(controller.schema).require()
  if lease_owner.trim().length() == 0 {
    raise AsyncError::InvalidConfiguration(
      "drain_due_triggers requires a non-empty lease_owner",
    )
  }
  if limit < 0 {
    raise AsyncError::InvalidConfiguration(
      "drain_due_triggers limit must be non-negative",
    )
  }
  if max_chain_depth < 0 {
    raise AsyncError::InvalidConfiguration(
      "drain_due_triggers max_chain_depth must be non-negative",
    )
  }
  match lease_timeout_ms {
    Some(ms) if ms <= 0L =>
      raise AsyncError::InvalidConfiguration(
        "drain_due_triggers lease_timeout_ms must be positive",
      )
    _ => ()
  }
  if limit == 0 {
    return []
  }

  let effective_now = now_ms.unwrap_or(controller.now_ms())
  let eff_lease_timeout = lease_timeout_ms.unwrap_or(self.lease_timeout_ms)
  let supports_skip_locked = controller.capabilities().supports_for_update_skip_locked

  // Phase 1: Atomically claim due triggers in a short retryable ReadCommitted tx
  let claim_options = @runtime.DispatchOptions::new(
    isolation=@driver.IsolationLevel::ReadCommitted,
    max_retries=options.max_retries,
    retry_backoff_ms=options.retry_backoff_ms,
  )
  let (claimed, _claim_attempts, _claim_iso) = controller.run_in_retryable_framework_transaction(
    @kernel.Cap::mint(),
    "drain_due_triggers:claim",
    options=claim_options,
    async fn(tx, _iso, _attempt) {
      claim_due_triggers_in_tx(
        tx, supports_skip_locked, lease_owner, effective_now, eff_lease_timeout,
        limit,
      ) catch {
        AsyncError::Driver(derr) => raise @runtime.RuntimeError::Driver(derr)
        AsyncError::Storage(serr) => raise @runtime.RuntimeError::Storage(serr)
        AsyncError::Runtime(rerr) => raise rerr
        other =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation="ScheduledTriggerEngine::claim",
            message=async_error_message(other),
          )
      }
    },
  ) catch {
    err => raise AsyncError::Runtime(err)
  }

  if claimed.length() == 0 {
    return []
  }

  // Phase 2: Execute each claimed trigger independently with fence verification & failure backoff
  let outcomes : Array[DrainTriggerOutcome] = []
  for entry in claimed {
    let outcome_opt : DrainTriggerOutcome? = try {
      match entry.trigger_kind {
        ScheduledTriggerKind::Spec =>
          match
            find_scheduled_trigger_spec(controller.schema, entry.spec_name) {
            Some(spec) =>
              if spec.target_interaction is Some(_) ||
                spec.target_event_source is Some(_) {
                self.execute_spec_trigger_with_dispatch(
                  controller, spec, entry, lease_owner, effective_now, options, max_chain_depth,
                )
              } else {
                self.execute_spec_trigger_atomic(
                  controller, spec, entry, lease_owner, effective_now, options, max_chain_depth,
                )
              }
            None =>
              raise AsyncError::InvalidConfiguration(
                "unknown ScheduledTriggerSpec '" + entry.spec_name + "'",
              )
          }
        ScheduledTriggerKind::RealTime =>
          self.execute_realtime_trigger(
            controller, entry, lease_owner, effective_now, options, max_chain_depth,
          )
        ScheduledTriggerKind::ExternalProcessTimeout =>
          match find_external_process_spec(controller.schema, entry.spec_name) {
            Some(proc) =>
              self.execute_external_process_timeout_trigger(
                controller, proc, entry, lease_owner, effective_now, options, max_chain_depth,
              )
            None =>
              raise AsyncError::InvalidConfiguration(
                "unknown ExternalProcessSpec '" + entry.spec_name + "'",
              )
          }
      }
    } catch {
      err =>
        self.record_trigger_failure(
          controller,
          entry,
          lease_owner,
          effective_now,
          async_error_message(err),
        )
    }
    match outcome_opt {
      Some(o) => outcomes.push(o)
      None => ()
    }
  }
  outcomes
}

///|
/// Top-level convenience entry point draining due `_ScheduledTrigger_` rows for `controller`.
/// Delegates directly to `ScheduledTriggerEngine::drain_due_triggers`.
pub async fn drain_due_triggers(
  controller : @runtime.Controller,
  now_ms~ : Int64? = None,
  limit~ : Int32 = 50,
  lease_owner~ : String = "default-timer-worker",
  lease_timeout_ms~ : Int64? = None,
  options~ : @runtime.DispatchOptions = @runtime.DispatchOptions::default(),
  max_chain_depth~ : Int32 = 8,
) -> Array[DrainTriggerOutcome] raise AsyncError {
  let engine = ScheduledTriggerEngine::new(controller.schema)
  engine.drain_due_triggers(
    controller,
    now_ms~,
    limit~,
    lease_owner~,
    lease_timeout_ms~,
    options~,
    max_chain_depth~,
  )
}

///|
/// Looks up a single `_ScheduledTrigger_` entry by numeric `id`.
pub async fn ScheduledTriggerEngine::find_trigger(
  self : ScheduledTriggerEngine,
  driver : &@driver.DatabaseDriver,
  trigger_id : Int64,
) -> ScheduledTriggerEntry? raise AsyncError {
  let _ = self
  let d = driver.dialect()
  let qtable = d.quote_identifier(scheduled_trigger_table_name)
  let sql = "SELECT " +
    scheduled_trigger_select_columns_sql(d, "") +
    " FROM " +
    qtable +
    " WHERE " +
    d.quote_identifier("id") +
    " = " +
    d.placeholder(1)
  let rows = driver.query(sql, [@driver.SqlValue::Int(trigger_id)]) catch {
    err => raise AsyncError::Driver(err)
  }
  if rows.length() == 0 {
    None
  } else {
    let entry = decode_scheduled_trigger_row(rows[0]) catch {
      err => raise AsyncError::Storage(err)
    }
    Some(entry)
  }
}

///|
/// Looks up a single `_ScheduledTrigger_` entry by unique `trigger_key`.
pub async fn ScheduledTriggerEngine::find_trigger_by_key(
  self : ScheduledTriggerEngine,
  driver : &@driver.DatabaseDriver,
  trigger_key : String,
) -> ScheduledTriggerEntry? raise AsyncError {
  let _ = self
  let d = driver.dialect()
  let qtable = d.quote_identifier(scheduled_trigger_table_name)
  let sql = "SELECT " +
    scheduled_trigger_select_columns_sql(d, "") +
    " FROM " +
    qtable +
    " WHERE " +
    d.quote_identifier("trigger_key") +
    " = " +
    d.placeholder(1)
  let rows = driver.query(sql, [@driver.SqlValue::Text(trigger_key)]) catch {
    err => raise AsyncError::Driver(err)
  }
  if rows.length() == 0 {
    None
  } else {
    let entry = decode_scheduled_trigger_row(rows[0]) catch {
      err => raise AsyncError::Storage(err)
    }
    Some(entry)
  }
}

///|
/// Lists `_ScheduledTrigger_` entries ordered by `(due_at_ms ASC, id ASC)`,
/// optionally filtered by `trigger_kind`, `spec_name`, and/or `status`.
pub async fn ScheduledTriggerEngine::list_triggers(
  self : ScheduledTriggerEngine,
  driver : &@driver.DatabaseDriver,
  trigger_kind~ : ScheduledTriggerKind? = None,
  spec_name~ : String? = None,
  status~ : ScheduledTriggerStatus? = None,
) -> Array[ScheduledTriggerEntry] raise AsyncError {
  let _ = self
  let d = driver.dialect()
  let qtable = d.quote_identifier(scheduled_trigger_table_name)
  let clauses : Array[String] = []
  let params : Array[@driver.SqlValue] = []
  match trigger_kind {
    Some(k) => {
      params.push(@driver.SqlValue::Text(k.to_db_string()))
      clauses.push(
        d.quote_identifier("trigger_kind") +
        " = " +
        d.placeholder(params.length()),
      )
    }
    None => ()
  }
  match spec_name {
    Some(sn) => {
      params.push(@driver.SqlValue::Text(sn))
      clauses.push(
        d.quote_identifier("spec_name") + " = " + d.placeholder(params.length()),
      )
    }
    None => ()
  }
  match status {
    Some(st) => {
      params.push(@driver.SqlValue::Text(st.to_db_string()))
      clauses.push(
        d.quote_identifier("status") + " = " + d.placeholder(params.length()),
      )
    }
    None => ()
  }
  let where_sql = if clauses.length() > 0 {
    " WHERE " + clauses.join(" AND ")
  } else {
    ""
  }
  let sql = "SELECT " +
    scheduled_trigger_select_columns_sql(d, "") +
    " FROM " +
    qtable +
    where_sql +
    " ORDER BY " +
    d.quote_identifier("due_at_ms") +
    " ASC, " +
    d.quote_identifier("id") +
    " ASC"
  let rows = driver.query(sql, params) catch {
    err => raise AsyncError::Driver(err)
  }
  let out : Array[ScheduledTriggerEntry] = []
  for row in rows {
    let entry = decode_scheduled_trigger_row(row) catch {
      err => raise AsyncError::Storage(err)
    }
    out.push(entry)
  }
  out
}

///|
/// Reclaims expired `_ScheduledTrigger_` leases (`status = 'leased'` and
/// `lease_expires_at_ms <= now_ms`) back to `'pending'`.
pub async fn ScheduledTriggerEngine::reclaim_expired_leases(
  self : ScheduledTriggerEngine,
  driver : &@driver.DatabaseDriver,
  now_ms~ : Int64? = None,
) -> Int64 raise AsyncError {
  let effective_now = now_ms.unwrap_or(self.clock.now_ms())
  let d = driver.dialect()
  let qtable = d.quote_identifier(scheduled_trigger_table_name)
  let sql = "UPDATE " +
    qtable +
    " SET " +
    d.quote_identifier("status") +
    " = " +
    d.placeholder(1) +
    ", " +
    d.quote_identifier("lease_owner") +
    " = NULL, " +
    d.quote_identifier("lease_expires_at_ms") +
    " = NULL, " +
    d.quote_identifier("updated_at_ms") +
    " = " +
    d.placeholder(2) +
    " WHERE " +
    d.quote_identifier("status") +
    " = " +
    d.placeholder(3) +
    " AND " +
    d.quote_identifier("lease_expires_at_ms") +
    " IS NOT NULL AND " +
    d.quote_identifier("lease_expires_at_ms") +
    " <= " +
    d.placeholder(4)
  let res = driver.execute(sql, [
    @driver.SqlValue::Text(ScheduledTriggerStatus::Pending.to_db_string()),
    @driver.SqlValue::Int(effective_now),
    @driver.SqlValue::Text(ScheduledTriggerStatus::Leased.to_db_string()),
    @driver.SqlValue::Int(effective_now),
  ]) catch {
    err => raise AsyncError::Driver(err)
  }
  res.rows_affected
}

///|
/// Explicitly cancels an active (`pending` or `leased`) trigger row by `trigger_key`.
pub async fn ScheduledTriggerEngine::cancel_trigger(
  self : ScheduledTriggerEngine,
  driver : &@driver.DatabaseDriver,
  trigger_key : String,
  now_ms~ : Int64? = None,
) -> Bool raise AsyncError {
  let effective_now = now_ms.unwrap_or(self.clock.now_ms())
  let d = driver.dialect()
  let qtable = d.quote_identifier(scheduled_trigger_table_name)
  let sql = "UPDATE " +
    qtable +
    " SET " +
    d.quote_identifier("status") +
    " = " +
    d.placeholder(1) +
    ", " +
    d.quote_identifier("lease_owner") +
    " = NULL, " +
    d.quote_identifier("lease_expires_at_ms") +
    " = NULL, " +
    d.quote_identifier("dispatch_progress_json") +
    " = NULL, " +
    d.quote_identifier("updated_at_ms") +
    " = " +
    d.placeholder(2) +
    " WHERE " +
    d.quote_identifier("trigger_key") +
    " = " +
    d.placeholder(3) +
    " AND " +
    d.quote_identifier("status") +
    " IN (" +
    d.placeholder(4) +
    ", " +
    d.placeholder(5) +
    ")"
  let res = driver.execute(sql, [
    @driver.SqlValue::Text(ScheduledTriggerStatus::Cancelled.to_db_string()),
    @driver.SqlValue::Int(effective_now),
    @driver.SqlValue::Text(trigger_key),
    @driver.SqlValue::Text(ScheduledTriggerStatus::Pending.to_db_string()),
    @driver.SqlValue::Text(ScheduledTriggerStatus::Leased.to_db_string()),
  ]) catch {
    err => raise AsyncError::Driver(err)
  }
  res.rows_affected > 0L
}

///|
/// Deletes terminal `_ScheduledTrigger_` rows (`Fired`, `Cancelled`, `StaleFenceSkipped`,
/// `DeadLetter`), optionally filtered by retention age (`older_than_ms`).
pub async fn ScheduledTriggerEngine::cleanup_terminal_triggers(
  self : ScheduledTriggerEngine,
  driver : &@driver.DatabaseDriver,
  statuses~ : Array[ScheduledTriggerStatus] = [
    ScheduledTriggerStatus::Fired,
    ScheduledTriggerStatus::Cancelled,
    ScheduledTriggerStatus::StaleFenceSkipped,
    ScheduledTriggerStatus::DeadLetter,
  ],
  older_than_ms~ : Int64? = None,
  now_ms~ : Int64? = None,
) -> Int64 raise AsyncError {
  if statuses.length() == 0 {
    return 0L
  }
  for st in statuses {
    if !st.is_terminal() {
      raise AsyncError::InvalidConfiguration(
        "cleanup_terminal_triggers only allows terminal statuses, got '" +
        st.to_db_string() +
        "'",
      )
    }
  }
  match older_than_ms {
    Some(ms) if ms < 0L =>
      raise AsyncError::InvalidConfiguration(
        "cleanup_terminal_triggers older_than_ms must be non-negative",
      )
    _ => ()
  }
  let d = driver.dialect()
  let qtable = d.quote_identifier(scheduled_trigger_table_name)
  let params : Array[@driver.SqlValue] = []
  let phs : Array[String] = []
  for st in statuses {
    params.push(@driver.SqlValue::Text(st.to_db_string()))
    phs.push(d.placeholder(params.length()))
  }
  let age_clause = match older_than_ms {
    Some(age) => {
      let cutoff = now_ms.unwrap_or(self.clock.now_ms()) - age
      params.push(@driver.SqlValue::Int(cutoff))
      " AND " +
      d.quote_identifier("updated_at_ms") +
      " <= " +
      d.placeholder(params.length())
    }
    None => ""
  }
  let sql = "DELETE FROM " +
    qtable +
    " WHERE " +
    d.quote_identifier("status") +
    " IN (" +
    phs.join(", ") +
    ")" +
    age_clause
  let res = driver.execute(sql, params) catch {
    err => raise AsyncError::Driver(err)
  }
  res.rows_affected
}
