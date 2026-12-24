///|
/// External worker callback / lifecycle outcome for a declarative `ExternalProcessSpec`
/// with generation-fenced idempotent settlement.
#derive(Eq, Debug)
pub(all) enum ExternalProcessOutcome {
  Started
  Completed(Map[String, Json])
  Failed(Map[String, Json])
  Cancelled
  Expired
}

///|
/// Returns the canonical database/marker kind string for an `ExternalProcessOutcome`.
pub fn ExternalProcessOutcome::to_kind_string(
  self : ExternalProcessOutcome,
) -> String {
  match self {
    Started => "started"
    Completed(_) => "completed"
    Failed(_) => "failed"
    Cancelled => "cancelled"
    Expired => "expired"
  }
}

///|
/// What the outcome is when it is handed over to be settled. The application
/// can keep the fields it gave; from here on it cannot change what is settled.
/// Why a process failed is told with U+FFFD for half a surrogate pair, as any
/// error is: refused, the failure would never be settled.
fn ExternalProcessOutcome::handed_over(
  self : ExternalProcessOutcome,
) -> ExternalProcessOutcome {
  let own = fn(fields : Map[String, Json]) -> Map[String, Json] {
    let copied : Map[String, Json] = Map([])
    fields.each((key, value) => copied.set(key, @text.copied_json(value)))
    copied
  }
  match self {
    Completed(fields) => Completed(own(fields))
    Failed(fields) => Failed(@text.fields_to_tell(own(fields)))
    Started | Cancelled | Expired => self
  }
}

///|
/// Returns `true` when this outcome terminally settles the current attempt fence.
/// `Started` is non-terminal (allows subsequent terminal settlement while blocking
/// duplicate `Started` calls).
pub fn ExternalProcessOutcome::is_terminal(
  self : ExternalProcessOutcome,
) -> Bool {
  match self {
    Started => false
    Completed(_) | Failed(_) | Cancelled | Expired => true
  }
}

///|
/// Idempotent settlement outcome returned by `settle_external_process` with generation-fenced idempotent settlement.
/// Stale zombie workers and duplicate deliveries return `StaleAttemptIgnored` / `AlreadySettled`
/// with zero side effects rather than raising exceptions.
///
/// `post_commit_failures` of `Applied` are the errors of the hooks that were told of the commit.
/// The attempt is settled all the same.
#derive(Eq, Debug)
pub(all) enum SettleOutcome {
  Applied(
    process_name~ : String,
    host_entity~ : String,
    record_id~ : String,
    attempt_fence~ : Int64,
    mutation_count~ : Int32,
    post_commit_failures~ : Array[@runtime.PostCommitPhaseFailure],
  )
  StaleAttemptIgnored(
    process_name~ : String,
    host_entity~ : String,
    record_id~ : String,
    expected_fence~ : Int64,
    actual_fence~ : Int64?,
  )
  AlreadySettled(
    process_name~ : String,
    host_entity~ : String,
    record_id~ : String,
    attempt_fence~ : Int64,
    settled_as~ : String,
  )
  HostNotFound(
    process_name~ : String,
    host_entity~ : String,
    record_id~ : String,
  )
  HostConditionUnsatisfied(
    process_name~ : String,
    host_entity~ : String,
    record_id~ : String,
    attempt_fence~ : Int64,
  )
}

///|
let max_safe_json_int64 : Int64 = 9007199254740991L

///|
let min_safe_json_int64 : Int64 = -9007199254740991L

///|
/// Strongly typed `_Outbox_` command envelope emitted when a declarative
/// `ExternalProcessSpec` is triggered. Supports lossless `Int64` generation-fence
/// encoding and decoding across both safe IEEE-754 integers and values beyond `2^53 - 1`.
#derive(Eq, Debug)
pub(all) struct ExternalProcessCommand {
  process_name : String
  host_entity : String
  record_id : String
  attempt_fence : Int64
  input : Json
}

///|
pub fn ExternalProcessCommand::new(
  process_name~ : String,
  host_entity~ : String,
  record_id~ : String,
  attempt_fence~ : Int64,
  input~ : Json = Json::object(Map([])),
) -> ExternalProcessCommand {
  { process_name, host_entity, record_id, attempt_fence, input, }
}

///|
fn parse_json_int64_field(
  val : Json,
  field_name : String,
) -> Int64 raise AsyncError {
  match val {
    Json::String(s) =>
      match @exact_int.from_text(s) {
        Some(v) => v
        None =>
          raise AsyncError::InvalidConfiguration(
            "ExternalProcessCommand field '" +
            field_name +
            "' is not a valid Int64 string: '" +
            @text.without_half_pairs(s) +
            "'",
          )
      }
    Json::Number(n, repr~) =>
      match repr {
        Some(r) if r.trim().length() > 0 =>
          match @exact_int.from_text(r.trim().to_owned()) {
            Some(v) => v
            None =>
              raise AsyncError::InvalidConfiguration(
                "ExternalProcessCommand field '" +
                field_name +
                "' is not an exact Int64 number: '" +
                r +
                "'",
              )
          }
        _ => {
          if n.is_nan() ||
            n.is_inf() ||
            n.trunc() != n ||
            n > max_safe_json_int64.to_double() ||
            n < min_safe_json_int64.to_double() {
            raise AsyncError::InvalidConfiguration(
              "ExternalProcessCommand field '" +
              field_name +
              "' must be an exact safe integer or string-encoded Int64",
            )
          }
          n.to_int64()
        }
      }
    _ =>
      raise AsyncError::InvalidConfiguration(
        "ExternalProcessCommand field '" +
        field_name +
        "' must be an integer or decimal string",
      )
  }
}

///|
/// Encodes this `ExternalProcessCommand` to JSON.
/// Writes `"attempt_fence"` as a JSON number when within IEEE-754 safe integer range
/// (`|n| <= 2^53 - 1`) and `stringify_fence == false`; otherwise encodes `"attempt_fence"`
/// as an exact decimal string alongside `"attempt_fence_str"` for lossless `Int64` transport.
pub fn ExternalProcessCommand::to_json(
  self : ExternalProcessCommand,
  stringify_fence~ : Bool = false,
) -> Json {
  let obj : Map[String, Json] = Map([
    ("process_name", Json::string(self.process_name)),
    ("host_entity", Json::string(self.host_entity)),
    ("record_id", Json::string(self.record_id)),
  ])
  let is_safe = self.attempt_fence >= min_safe_json_int64 &&
    self.attempt_fence <= max_safe_json_int64
  if stringify_fence || !is_safe {
    let fence_str = self.attempt_fence.to_string()
    obj.set("attempt_fence", Json::string(fence_str))
    obj.set("attempt_fence_str", Json::string(fence_str))
  } else {
    obj.set("attempt_fence", @text.json_of_int(self.attempt_fence))
  }
  obj.set("input", self.input)
  Json::object(obj)
}

///|
/// Decodes and validates an `ExternalProcessCommand` from its JSON envelope,
/// prioritizing `"attempt_fence_str"` and lossless `Json::String` / `Json::Number(repr~)`
/// parsing for exact `Int64` fidelity beyond `2^53 - 1`.
pub fn ExternalProcessCommand::from_json(
  json : Json,
) -> ExternalProcessCommand raise AsyncError {
  let obj = match json {
    Json::Object(m) => m
    _ =>
      raise AsyncError::InvalidConfiguration(
        "ExternalProcessCommand payload must be a JSON object",
      )
  }
  let process_name = match obj.get("process_name") {
    Some(Json::String(s)) if s.trim().length() > 0 => s
    _ =>
      raise AsyncError::InvalidConfiguration(
        "ExternalProcessCommand requires a non-empty string 'process_name'",
      )
  }
  let host_entity = match obj.get("host_entity") {
    Some(Json::String(s)) if s.trim().length() > 0 => s
    _ =>
      raise AsyncError::InvalidConfiguration(
        "ExternalProcessCommand requires a non-empty string 'host_entity'",
      )
  }
  let record_id = match obj.get("record_id") {
    Some(Json::String(s)) if s.trim().length() > 0 => s
    _ =>
      raise AsyncError::InvalidConfiguration(
        "ExternalProcessCommand requires a non-empty string 'record_id'",
      )
  }
  let attempt_fence = match obj.get("attempt_fence_str") {
    Some(Json::String(s)) => {
      let from_str = match @exact_int.from_text(s) {
        Some(v) => v
        None =>
          raise AsyncError::InvalidConfiguration(
            "ExternalProcessCommand field 'attempt_fence_str' is not a valid Int64 string: '" +
            @text.without_half_pairs(s) +
            "'",
          )
      }
      match obj.get("attempt_fence") {
        Some(Json::String(raw_s)) =>
          match @exact_int.from_text(raw_s) {
            Some(v) if v != from_str =>
              raise AsyncError::InvalidConfiguration(
                "ExternalProcessCommand conflicting 'attempt_fence' and 'attempt_fence_str'",
              )
            None =>
              raise AsyncError::InvalidConfiguration(
                "ExternalProcessCommand field 'attempt_fence' is not a valid Int64 string: '" +
                @text.without_half_pairs(raw_s) +
                "'",
              )
            _ => ()
          }
        _ => ()
      }
      from_str
    }
    Some(Json::Null) | None =>
      match obj.get("attempt_fence") {
        Some(v) => parse_json_int64_field(v, "attempt_fence")
        None =>
          raise AsyncError::InvalidConfiguration(
            "ExternalProcessCommand requires 'attempt_fence' or 'attempt_fence_str'",
          )
      }
    Some(_) =>
      raise AsyncError::InvalidConfiguration(
        "ExternalProcessCommand field 'attempt_fence_str' must be a decimal string",
      )
  }
  let input = match obj.get("input") {
    // The framework made it of the columns of a record.
    Some(v) if @text.json_is_too_deep(v, limit=@text.MAX_READ_JSON_DEPTH) =>
      raise AsyncError::InvalidConfiguration(
        "ExternalProcessCommand field 'input' \{@text.too_deep_to_read}",
      )
    Some(v) => v
    None =>
      raise AsyncError::InvalidConfiguration(
        "ExternalProcessCommand requires an 'input' field",
      )
  }
  { process_name, host_entity, record_id, attempt_fence, input, }
}

///|
/// Parses an `ExternalProcessCommand` directly from a claimed `_Outbox_` entry's `payload`.
pub fn ExternalProcessCommand::from_outbox_entry(
  entry : OutboxEntry,
) -> ExternalProcessCommand raise AsyncError {
  ExternalProcessCommand::from_json(entry.payload)
}

///|
/// Convenience top-level parser for an `ExternalProcessCommand` JSON envelope.
pub fn parse_external_process_command(
  json : Json,
) -> ExternalProcessCommand raise AsyncError {
  ExternalProcessCommand::from_json(json)
}

///|
priv struct StagedExternalProcessCommand {
  process_name : String
  host_entity : String
  record_id : String
  attempt_fence : Int64
  host_fields : Map[String, @driver.SqlValue]
  interaction_name : String?
}

///|
priv struct CoalescedHostEvent {
  host_entity : String
  record_id : String
  mut had_create : Bool
  mut ended_deleted : Bool
  mut first_old_record : @storage.Record?
  mut latest_record : @storage.Record?
  changed_keys : Array[String]
}

///|
/// Process-wide ephemeral map of active `settle_external_process(..., Started)` transactions
/// (`tx_id -> Array["proc_name\u0000record_id"]`) so `ExternalProcessEngine::before_commit`
/// never cancels an active timeout when `on_started` mutates fields referenced by `trigger_match`.
/// Strictly bounded and cleaned up on commit or transaction exit.
let active_started_settlement_txs : Map[Int64, Array[String]] = Map([])

///|
fn started_settlement_tag(process_name : String, record_id : String) -> String {
  process_name + "\u0000" + record_id
}

///|
fn mark_active_started_settlement_tx(
  tx_id : Int64,
  process_name : String,
  record_id : String,
) -> Unit {
  let tag = started_settlement_tag(process_name, record_id)
  match active_started_settlement_txs.get(tx_id) {
    Some(list) => if !list.contains(tag) { list.push(tag) }
    None => active_started_settlement_txs.set(tx_id, [tag])
  }
}

///|
fn is_active_started_settlement_tx(
  tx_id : Int64,
  process_name : String,
  record_id : String,
) -> Bool {
  match active_started_settlement_txs.get(tx_id) {
    Some(list) => list.contains(started_settlement_tag(process_name, record_id))
    None => false
  }
}

///|
fn clear_active_started_settlement_tx(tx_id : Int64) -> Unit {
  active_started_settlement_txs.remove(tx_id)
}

///|
/// Declarative `ExternalProcess` runtime engine.
/// Strictly Perceus cycle-free (never holds a back-reference to `@runtime.Controller`).
pub struct ExternalProcessEngine {
  priv schema : EngineSchema
  priv clock : &@runtime.Clock
  priv outbox_max_retries : Int32
  priv outbox_retry_backoff_ms : Int64
  priv outbox_lease_timeout_ms : Int64
  priv tx_timestamps : Map[Int64, Int64]
  priv pending_by_tx : Map[Int64, Array[StagedExternalProcessCommand]]
  priv mut storage_cache : @storage.ERStorage?
}

///|
/// Creates a standalone `ExternalProcessEngine` bound to a compiled `Schema`. It goes by that
/// very value, not a copy; nothing in it can be changed.
pub fn ExternalProcessEngine::new(
  schema : @core.Schema,
  clock~ : &@runtime.Clock = @runtime.SystemClock::new(),
  outbox_max_retries~ : Int32 = 5,
  outbox_retry_backoff_ms~ : Int64 = 1000L,
  outbox_lease_timeout_ms~ : Int64 = 30000L,
) -> ExternalProcessEngine {
  {
    schema: EngineSchema::new("ExternalProcessEngine", schema),
    clock,
    outbox_max_retries: if outbox_max_retries >= 0 {
      outbox_max_retries
    } else {
      0
    },
    outbox_retry_backoff_ms: if outbox_retry_backoff_ms > 0L {
      outbox_retry_backoff_ms
    } else {
      1000L
    },
    outbox_lease_timeout_ms: if outbox_lease_timeout_ms > 0L {
      outbox_lease_timeout_ms
    } else {
      30000L
    },
    tx_timestamps: Map([]),
    pending_by_tx: Map([]),
    storage_cache: None,
  }
}

///|
/// Attaches this `ExternalProcessEngine` to `controller` as a `@runtime.RuntimeHook`.
/// An engine whose schema does not say the same as `controller.schema` is
/// registered to refuse, as described at `OutboxEngine::attach`.
pub fn ExternalProcessEngine::attach(
  self : ExternalProcessEngine,
  controller : @runtime.Controller,
) -> Unit {
  let bound = { ..self, schema: self.schema.attached_to(controller.schema), }
  controller.register_engine_hook(@kernel.Cap::mint(), bound)
}

///|
/// This engine as it works for `controller` alone.
fn ExternalProcessEngine::bound_to(
  self : ExternalProcessEngine,
  controller : @runtime.Controller,
) -> ExternalProcessEngine {
  { ..self, schema: self.schema.bound_to(controller.schema), }
}

///|
fn ExternalProcessEngine::resolve_storage_for_tx(
  self : ExternalProcessEngine,
  tx : &@driver.TransactionConn,
  schema : @core.Schema,
) -> @storage.ERStorage {
  match self.storage_cache {
    Some(s) if s.dialect == tx.dialect() => s
    _ => @storage.ERStorage::new(schema, tx.dialect())
  }
}

///|
/// Builds the canonical `_ScheduledTrigger_.trigger_key` for an `ExternalProcess` attempt timeout.
fn external_process_timeout_key(
  process_name : String,
  record_id : String,
  attempt_fence : Int64,
) -> String {
  "extproc:" + process_name + ":" + record_id + ":" + attempt_fence.to_string()
}

///|
/// Parsed per-attempt `_RealDictionary_` settlement marker for an `ExternalProcess` host
/// tracking the active attempt fence and state column.
/// Canonical wire formats:
/// - Terminal outcome: `"<fence>:<completed|failed|cancelled|expired>"`
/// - Non-terminal `Started` with `state_property`: `"<fence>:started:<actual_state>"`
/// - Non-terminal `Started` without `state_property`: `"<fence>:started"`
priv enum ExternalProcessSettledMarker {
  NotForFence
  Started(actual_state~ : String?)
  Terminal(kind~ : String)
}

///|
/// Encodes a non-terminal `Started` settlement marker carrying the exact post-`on_started`
/// runtime value of `state_property` (when present).
fn encode_external_process_started_marker(
  attempt_fence : Int64,
  actual_state : String?,
) -> String {
  match actual_state {
    Some(st) if st.length() > 0 => attempt_fence.to_string() + ":started:" + st
    _ => attempt_fence.to_string() + ":started"
  }
}

///|
/// The one parser of the settlement markers in `_RealDictionary_`. It raises where what is stored
/// tells of `attempt_fence`, or of an attempt that cannot be read, and is none of the known forms:
/// whether the attempt is settled is then not known, and may not be taken for "it is not".
fn parse_external_process_settled_marker(
  stored : @driver.SqlValue?,
  attempt_fence : Int64,
) -> ExternalProcessSettledMarker raise @runtime.RuntimeError {
  guard stored is Some(value) else { return NotForFence }
  if value is Text(raw) &&
    raw.find(":") is Some(at) &&
    at > 0 &&
    raw[:at].iter().all(c => c.is_ascii_digit()) {
    if raw[:at] != attempt_fence.to_string() {
      return NotForFence
    }
    match raw[at + 1:] {
      "completed" | "failed" | "cancelled" | "expired" as kind =>
        return Terminal(kind=kind.to_owned())
      "started" => return Started(actual_state=None)
      [.. "started:", .. state] =>
        return Started(
          actual_state=if state.is_empty() {
            None
          } else {
            Some(state.to_owned())
          },
        )
      _ => ()
    }
  }
  raise @runtime.RuntimeError::ComputationFailed(
    computation="external_process",
    message="what is stored of the settlement of attempt \{attempt_fence} cannot be read",
  )
}

///|
/// Extracts all literal state values assigned to `proc.state_property` in `proc.on_started`,
/// along with a boolean flag indicating whether `on_started` contains any dynamic (non-literal)
/// assignment to `proc.state_property` (preserving dynamic `on_started` state transitions).
fn extract_external_process_started_states(
  proc : @core.ExternalProcessSpec,
) -> (Array[String], Bool) {
  let out : Array[String] = []
  let mut has_dynamic = false
  match proc.state_property {
    None => (out, false)
    Some(sp) => {
      for pf in proc.on_started {
        if pf.property == sp {
          let state = match pf.expr {
            @core.FieldPatchExpr::Literal(literal) =>
              match literal.to_json() {
                Json::String(s) => Some(s)
                _ => None
              }
            @core.FieldPatchExpr::Scalar(@core.ScalarExpr::StringLit(s)) =>
              Some(s)
            _ => None
          }
          match state {
            Some(s) => if !out.contains(s) { out.push(s) }
            None => has_dynamic = true
          }
        }
      }
      (out, has_dynamic)
    }
  }
}

///|
/// Single authoritative in-flight state check shared by `settle_external_process`,
/// `ExternalProcessEngine::before_commit`, `ScheduledTriggerEngine::execute_external_process_timeout_trigger`,
/// and `ScheduledTriggerEngine::record_trigger_failure` tracking the active attempt fence and state column.
/// Returns `Some(current_state)` when `proc.state_property` + `proc.trigger_state` are configured
/// and the host has left all valid in-flight states (`trigger_state`, static `on_started` states,
/// and the exact runtime `actual_state` recorded when `Started` ran for `attempt_fence`).
fn external_process_host_left_inflight_state(
  proc : @core.ExternalProcessSpec,
  host_fields : Map[String, @driver.SqlValue],
  settled_val : @driver.SqlValue?,
  attempt_fence : Int64,
) -> String? raise @runtime.RuntimeError {
  match (proc.state_property, proc.trigger_state) {
    (Some(sp), Some(ts)) => {
      let (static_started_states, _) = extract_external_process_started_states(
        proc,
      )
      let recorded_started_state : String? = match
        parse_external_process_settled_marker(settled_val, attempt_fence) {
        ExternalProcessSettledMarker::Started(actual_state~) => actual_state
        _ => None
      }
      match host_fields.get(sp) {
        Some(@driver.SqlValue::Text(st)) => {
          if st == ts || static_started_states.contains(st) {
            return None
          }
          match recorded_started_state {
            Some(rs) if rs == st => return None
            _ => ()
          }
          Some(st)
        }
        _ => Some("null")
      }
    }
    _ => None
  }
}

///|
/// Returns `true` when `proc.trigger_match` contains a non-local relation path or hierarchy predicate.
fn external_process_has_non_local_trigger_match(
  table_map : @storage.EntityToTableMap,
  proc : @core.ExternalProcessSpec,
) -> Bool {
  match proc.trigger_match {
    None => false
    Some(expr) => {
      let base_ent = table_map.resolve_base_entity_name(proc.host_entity)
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
/// Returns `true` when any column controlling `proc`'s trigger state or `trigger_match`
/// appears in `changed_keys`. Used to protect `PlanDriven` blind updates on unrelated columns.
fn any_external_process_control_key_changed(
  table_map : @storage.EntityToTableMap,
  proc : @core.ExternalProcessSpec,
  changed_keys : Array[String],
) -> Bool {
  match (proc.state_property, proc.trigger_state) {
    (Some(sp), Some(_)) => if changed_keys.contains(sp) { return true }
    _ => ()
  }
  match proc.trigger_match {
    None => false
    Some(expr) => {
      let roots : Array[String] = []
      collect_bool_exp_root_keys(expr, roots)
      for r in roots {
        if changed_keys.contains(r) {
          return true
        }
        match table_map.get_entity(proc.host_entity) {
          Some(mapping) =>
            match mapping.column_by_property.get(r) {
              Some(cm) =>
                if changed_keys.contains(cm.column_name) {
                  return true
                }
              None => ()
            }
          None => ()
        }
      }
      false
    }
  }
}

///|
fn external_process_state_matches_trigger(
  proc : @core.ExternalProcessSpec,
  fields : Map[String, @driver.SqlValue],
) -> Bool {
  match (proc.state_property, proc.trigger_state) {
    (Some(sp), Some(ts)) =>
      match fields.get(sp) {
        Some(@driver.SqlValue::Text(cur)) => cur == ts
        _ => false
      }
    _ => true
  }
}

///|
async fn check_external_process_trigger_match_in_ctx(
  ctx : @runtime.ComputationContext,
  proc : @core.ExternalProcessSpec,
  record_id : String,
  fields : Map[String, @driver.SqlValue],
) -> Bool raise @runtime.RuntimeError {
  match proc.trigger_match {
    None => true
    Some(expr) => {
      let match_exp = @storage.bool_exp_to_match_exp(expr)
      let tm = ctx.table_map(@kernel.Cap::mint())
      let base_ent = tm.resolve_base_entity_name(proc.host_entity)
      match tm.get_entity(base_ent) {
        Some(mapping) =>
          if @storage.is_local_only_match_exp(mapping, match_exp) {
            eval_bool_exp_on_fields(expr, fields)
          } else {
            let combined = @storage.MatchExp::And(
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(record_id)),
              match_exp,
            )
            let found = ctx.find_one(
              proc.host_entity,
              combined,
              for_update=false,
            )
            found is Some(_)
          }
        None => eval_bool_exp_on_fields(expr, fields)
      }
    }
  }
}

///|
async fn check_external_process_match_exp_in_tx(
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  host_entity : String,
  expr_opt : @core.BoolExp?,
  record_id : String,
  fields : Map[String, @driver.SqlValue],
) -> Bool raise @runtime.RuntimeError {
  match expr_opt {
    None => true
    Some(expr) => {
      let match_exp = @storage.bool_exp_to_match_exp(expr)
      let base_ent = storage
        .table_map(@kernel.Cap::mint())
        .resolve_base_entity_name(host_entity)
      match storage.table_map(@kernel.Cap::mint()).get_entity(base_ent) {
        Some(mapping) =>
          if @storage.is_local_only_match_exp(mapping, match_exp) {
            eval_bool_exp_on_fields(expr, fields)
          } else {
            let combined = @storage.MatchExp::And(
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(record_id)),
              match_exp,
            )
            let found = storage.find_one_in_tx(
              tx,
              host_entity,
              combined,
              for_update=false,
            ) catch {
              err => raise @runtime.RuntimeError::Storage(err)
            }
            found is Some(_)
          }
        None => eval_bool_exp_on_fields(expr, fields)
      }
    }
  }
}

///|
async fn check_external_process_trigger_match_in_tx(
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  proc : @core.ExternalProcessSpec,
  record_id : String,
  fields : Map[String, @driver.SqlValue],
) -> Bool raise @runtime.RuntimeError {
  check_external_process_match_exp_in_tx(
    storage,
    tx,
    proc.host_entity,
    proc.trigger_match,
    record_id,
    fields,
  )
}

///|
async fn check_external_process_settle_host_match_in_tx(
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  proc : @core.ExternalProcessSpec,
  record_id : String,
  fields : Map[String, @driver.SqlValue],
) -> Bool raise @runtime.RuntimeError {
  check_external_process_match_exp_in_tx(
    storage,
    tx,
    proc.host_entity,
    proc.settle_host_match,
    record_id,
    fields,
  )
}

///|
/// Collects all distinct interaction names persisted in `events` (across `_InteractionEvent_`
/// and any custom interaction event entities declared in `schema`).
fn collect_tx_interaction_names(
  schema : @core.Schema,
  events : Array[@storage.RecordMutationEvent],
) -> Array[String] {
  let out : Array[String] = []
  let event_entities : Map[String, Bool] = Map([
    (@core.interaction_event_entity_name, true),
  ])
  for it in schema.interactions {
    event_entities.set(it.event_entity_name, true)
  }
  for ev in events {
    if event_entities.contains(ev.record_name) {
      match ev.record {
        Some(rec) =>
          match rec.get("interaction_name") {
            Some(@driver.SqlValue::Text(iname)) if iname.length() > 0 =>
              if !out.contains(iname) {
                out.push(iname)
              }
            _ => ()
          }
        None => ()
      }
    }
  }
  out
}

///|
/// Coalesces multiple mutations on the same `(record_name, record_id)` within a single
/// transaction, preserving the earliest `old_record` and the latest `record`.
fn coalesce_host_events(
  events : Array[@storage.RecordMutationEvent],
) -> Array[CoalescedHostEvent] {
  let order : Array[String] = []
  let by_key : Map[String, CoalescedHostEvent] = Map([])
  for ev in events {
    if ev.record_id.length() == 0 {
      continue
    }
    let key = ev.record_name + "\u0000" + ev.record_id
    match by_key.get(key) {
      None => {
        let entry : CoalescedHostEvent = {
          host_entity: ev.record_name,
          record_id: ev.record_id,
          had_create: ev.kind == @core.MutationEventKind::Create,
          ended_deleted: ev.kind == @core.MutationEventKind::Delete,
          first_old_record: if ev.kind == @core.MutationEventKind::Create {
            None
          } else {
            ev.old_record
          },
          latest_record: if ev.kind == @core.MutationEventKind::Delete {
            None
          } else {
            ev.record
          },
          changed_keys: ev.changed_keys.copy(),
        }
        order.push(key)
        by_key.set(key, entry)
      }
      Some(entry) => {
        match ev.kind {
          @core.MutationEventKind::Create => {
            entry.had_create = true
            entry.ended_deleted = false
            entry.latest_record = ev.record
          }
          @core.MutationEventKind::Delete => {
            entry.ended_deleted = true
            entry.latest_record = None
          }
          @core.MutationEventKind::Update | @core.MutationEventKind::Any => {
            if !entry.had_create && entry.first_old_record is None {
              entry.first_old_record = ev.old_record
            }
            entry.ended_deleted = false
            entry.latest_record = ev.record
          }
        }
        for ck in ev.changed_keys {
          if !entry.changed_keys.contains(ck) {
            entry.changed_keys.push(ck)
          }
        }
      }
    }
  }
  let out : Array[CoalescedHostEvent] = []
  for k in order {
    match by_key.get(k) {
      Some(e) => out.push(e)
      None => ()
    }
  }
  out
}

///|
/// Cancels all `pending` `ExternalProcessTimeout` rows for `(process_name, host_entity, record_id)`
/// inside `tx`. Structurally preserves `leased` rows under exclusive worker ownership (exclusive active-lease ownership);
/// any concurrently leased worker resolves via authoritative in-tx fence/settlement/state verification.
async fn cancel_pending_external_process_timeouts_in_tx(
  tx : &@driver.TransactionConn,
  process_name : String,
  host_entity : String,
  record_id : String,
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
    d.quote_identifier("trigger_kind") +
    " = " +
    d.placeholder(3) +
    " AND " +
    d.quote_identifier("spec_name") +
    " = " +
    d.placeholder(4) +
    " AND " +
    d.quote_identifier("host_entity") +
    " = " +
    d.placeholder(5) +
    " AND " +
    d.quote_identifier("record_id") +
    " = " +
    d.placeholder(6) +
    " AND " +
    d.quote_identifier("status") +
    " = " +
    d.placeholder(7)
  let res = tx.execute(sql, [
    @driver.SqlValue::Text(ScheduledTriggerStatus::Cancelled.to_db_string()),
    @driver.SqlValue::Int(now_ms),
    @driver.SqlValue::Text(
      ScheduledTriggerKind::ExternalProcessTimeout.to_db_string(),
    ),
    @driver.SqlValue::Text(process_name),
    @driver.SqlValue::Text(host_entity),
    @driver.SqlValue::Text(record_id),
    @driver.SqlValue::Text(ScheduledTriggerStatus::Pending.to_db_string()),
  ]) catch {
    err => raise @runtime.RuntimeError::Driver(err)
  }
  res.rows_affected
}

///|
fn external_process_outbox_spec_name(process_name : String) -> String {
  "external_process:" + process_name
}

///|
/// Builds the redacted `_Outbox_` command JSON payload for an `ExternalProcess` dispatch.
fn build_external_process_command_payload_json(
  schema : @core.Schema,
  table_map : @storage.EntityToTableMap,
  proc : @core.ExternalProcessSpec,
  record_id : String,
  attempt_fence : Int64,
  host_fields : Map[String, @driver.SqlValue],
  interaction_name : String?,
) -> String {
  let input_json = build_redacted_record_json(
    schema,
    table_map,
    proc.host_entity,
    interaction_name,
    host_fields,
    proc.input_projection,
    [],
  )
  @text.json_text(
    ExternalProcessCommand::new(
      process_name=proc.name,
      host_entity=proc.host_entity,
      record_id~,
      attempt_fence~,
      input=input_json,
    ).to_json(),
  )
}

///|
/// Builds the `_ScheduledTrigger_` payload JSON for an `ExternalProcess` timeout row.
fn build_external_process_timeout_payload_json(
  proc : @core.ExternalProcessSpec,
  record_id : String,
  attempt_fence : Int64,
  timeout_ms : Int64,
) -> String {
  let obj : Map[String, Json] = Map([
    ("process_name", Json::string(proc.name)),
    ("host_entity", Json::string(proc.host_entity)),
    ("record_id", Json::string(record_id)),
    ("attempt_fence", @text.json_of_int(attempt_fence)),
    ("timeout_ms", @text.json_of_int(timeout_ms)),
  ])
  @text.json_text(Json::object(obj))
}

///|
/// Compares the schema of the controller with the one this engine was built from.
pub impl @runtime.RuntimeHook for ExternalProcessEngine with fn on_registered(
  self,
  schema,
) {
  self.schema.registered_at(schema)
}

///|
pub impl @runtime.RuntimeHook for ExternalProcessEngine with fn on_setup(
  self,
  storage,
  driver,
) {
  let _ = self.schema.declared_for(storage.schema)
  self.storage_cache = Some(storage)
  setup_outbox_table(storage.schema_dialect, driver)
  setup_scheduled_trigger_table(storage.schema_dialect, driver)
}

///|
/// Opts into `CompiledSchemaPlan` Pass 3 column-level old-record liveness,
/// preserving `PlanDriven` blind set-updates on unrelated columns.
pub impl @runtime.RuntimeHook for ExternalProcessEngine with fn requires_full_old_record(
  _self,
  _record_name,
) {
  false
}

///|
/// Releases all per-transaction staged commands, timestamps, and settlement markers
/// when a transaction or savepoint attempt rolls back, preventing map leakage without
/// ever disturbing concurrent in-flight transactions.
pub impl @runtime.RuntimeHook for ExternalProcessEngine with fn on_rollback(
  self,
  tx_id,
) {
  self.pending_by_tx.remove(tx_id)
  self.tx_timestamps.remove(tx_id)
  clear_active_started_settlement_tx(tx_id)
}

///|
/// Phase 1 transactional hook:
/// Detects legally triggered `ExternalProcessSpec` hosts, atomically increments
/// `attempt_fence_property` in-tx, stages Phase 2 Outbox/Timeout commands keyed by `tx_id`,
/// and returns the controlled `Update` events, which the caller propagates next.
pub impl @runtime.RuntimeHook for ExternalProcessEngine with fn after_propagation_before_finalize(
  self,
  ctx,
  snapshot_events,
) {
  let (schema, table_map) = self.schema.declared_for(ctx.schema())
  let tx_id = ctx.tx_id()
  self.tx_timestamps.set(tx_id, ctx.now_ms)

  let procs = schema.external_processes
  if procs.length() == 0 || snapshot_events.length() == 0 {
    return []
  }

  let tx_interaction_names = collect_tx_interaction_names(
    schema, snapshot_events,
  )
  let coalesced = coalesce_host_events(snapshot_events)
  if coalesced.length() == 0 {
    return []
  }

  let extra_events : Array[@storage.RecordMutationEvent] = []
  let staged : Array[StagedExternalProcessCommand] = []

  for entry in coalesced {
    if entry.ended_deleted {
      continue
    }
    let rec = match entry.latest_record {
      Some(r) => r
      None => continue
    }
    let mut working_fields = rec.fields

    for proc in procs {
      if proc.host_entity != entry.host_entity {
        continue
      }
      // Check interaction match for explicit retry / interaction-triggered specs
      let mut matched_iname : String? = None
      let mut interaction_hit = false
      if proc.trigger_interaction_names.length() > 0 {
        for tin in tx_interaction_names {
          if proc.trigger_interaction_names.contains(tin) {
            interaction_hit = true
            matched_iname = Some(tin)
            break
          }
        }
      } else if tx_interaction_names.length() == 1 {
        matched_iname = Some(tx_interaction_names[0])
      }

      let has_state_cond = proc.state_property is Some(_) &&
        proc.trigger_state is Some(_)
      let has_match_cond = proc.trigger_match is Some(_)
      let has_state_or_match = has_state_cond || has_match_cond

      // Fast-path preserving `PlanDriven` blind updates: on an Update with no Create,
      // no trigger interaction hit, and no control column changed, never re-trigger or query DB.
      let control_changed = any_external_process_control_key_changed(
        table_map,
        proc,
        entry.changed_keys,
      )
      if !entry.had_create && !interaction_hit && !control_changed {
        continue
      }

      // Evaluate current state & match condition
      if !external_process_state_matches_trigger(proc, working_fields) {
        continue
      }
      let cur_match_ok = check_external_process_trigger_match_in_ctx(
        ctx,
        proc,
        entry.record_id,
        working_fields,
      )
      if !cur_match_ok {
        continue
      }

      // Determine whether this mutation legally triggers a new attempt
      let should_trigger = if !has_state_or_match {
        if proc.trigger_interaction_names.length() > 0 {
          interaction_hit
        } else {
          entry.had_create
        }
      } else if entry.had_create {
        true
      } else if interaction_hit {
        true
      } else {
        // Update without explicit retry interaction: must have newly entered trigger condition.
        let is_non_local = external_process_has_non_local_trigger_match(
          table_map, proc,
        )
        match entry.first_old_record {
          Some(old_rec) => {
            let old_state_ok = external_process_state_matches_trigger(
              proc,
              old_rec.fields,
            )
            if !old_state_ok {
              true
            } else if !is_non_local {
              let old_match_ok = match proc.trigger_match {
                None => true
                Some(expr) => eval_bool_exp_on_fields(expr, old_rec.fields)
              }
              !old_match_ok
            } else {
              // Non-local `trigger_match`: only re-trigger if a `trigger_match` root column
              // actually changed value between `old_rec` and `working_fields` (avoiding spurious
              // re-triggers on no-op `state_property` updates like `"queued" -> "queued"`).
              match proc.trigger_match {
                None => false
                Some(expr) => {
                  let roots : Array[String] = []
                  collect_bool_exp_root_keys(expr, roots)
                  let mut any_diff = false
                  for r in roots {
                    if old_rec.fields.get(r) != working_fields.get(r) {
                      any_diff = true
                      break
                    }
                    match table_map.get_entity(proc.host_entity) {
                      Some(mapping) =>
                        match mapping.column_by_property.get(r) {
                          Some(cm) =>
                            if old_rec.fields.get(cm.column_name) !=
                              working_fields.get(cm.column_name) {
                              any_diff = true
                              break
                            }
                          None => ()
                        }
                      None => ()
                    }
                  }
                  any_diff
                }
              }
            }
          }
          None => control_changed
        }
      }

      if !should_trigger {
        continue
      }

      // Monotonically advance `attempt_fence_property` inside the active transaction
      let current_fence = read_int64_field_opt(
        working_fields,
        proc.attempt_fence_property,
      ).unwrap_or(0L)
      let next_fence = current_fence + 1L
      let updated_recs = ctx.advance_external_process_fence(
        @kernel.Cap::mint(),
        proc.name,
        entry.record_id,
        next_fence,
        extra_events,
      )
      if updated_recs.length() > 0 {
        working_fields = updated_recs[0].fields
      } else {
        let copy_fields = working_fields.copy()
        copy_fields.set(
          proc.attempt_fence_property,
          @driver.SqlValue::Int(next_fence),
        )
        working_fields = copy_fields
      }

      staged.push({
        process_name: proc.name,
        host_entity: proc.host_entity,
        record_id: entry.record_id,
        attempt_fence: next_fence,
        host_fields: working_fields.copy(),
        interaction_name: matched_iname,
      })
    }
  }

  if staged.length() > 0 {
    let merged : Array[StagedExternalProcessCommand] = match
      self.pending_by_tx.get(tx_id) {
      Some(existing) => existing
      None => []
    }
    for cmd in staged {
      let mut replaced = false
      for i = 0; i < merged.length(); i = i + 1 {
        if merged[i].process_name == cmd.process_name &&
          merged[i].record_id == cmd.record_id {
          merged[i] = cmd
          replaced = true
          break
        }
      }
      if !replaced {
        merged.push(cmd)
      }
    }
    self.pending_by_tx.set(tx_id, merged)
  }
  extra_events
}

///|
/// Phase 2 transactional hook:
/// Consumes staged Phase 1 commands to atomically write redacted `_Outbox_` dispatch commands,
/// cancel prior pending attempt timeouts, register new `ExternalProcessTimeout` rows when
/// `timeout_ms` is configured, and cancel active timeouts for deleted or non-in-flight hosts.
pub impl @runtime.RuntimeHook for ExternalProcessEngine with fn before_commit(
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
  let staged : Array[StagedExternalProcessCommand] = match
    self.pending_by_tx.get(tx_id) {
    Some(list) => {
      self.pending_by_tx.remove(tx_id)
      list
    }
    None => []
  }

  let procs = schema.external_processes
  if procs.length() == 0 {
    clear_active_started_settlement_tx(tx_id)
    return
  }

  let coalesced = coalesce_host_events(events)
  let coalesced_map : Map[String, CoalescedHostEvent] = Map([])
  for c in coalesced {
    coalesced_map.set(c.host_entity + "\u0000" + c.record_id, c)
  }
  let tx_records_fallback = build_tx_records_fallback(table_map, events)
  let triggered_keys : Map[String, Bool] = Map([])

  // 1. Emit staged Phase 1 commands & manage per-attempt timeout rows
  for cmd in staged {
    let proc = match find_external_process_spec(schema, cmd.process_name) {
      Some(p) => p
      None => continue
    }
    let host_key = cmd.host_entity + "\u0000" + cmd.record_id
    let commit_state = match coalesced_map.get(host_key) {
      Some(c) => c
      None =>
        // Double defense against SAVEPOINT rollback leakage: if this host is not present
        // in the committing `events`, never emit a stale command.
        continue
    }
    if commit_state.ended_deleted {
      if proc.timeout_ms is Some(_) {
        let _ = cancel_pending_external_process_timeouts_in_tx(
          tx,
          proc.name,
          proc.host_entity,
          cmd.record_id,
          now_ms,
        )
      }
      triggered_keys.set(proc.name + "\u0000" + cmd.record_id, true)
      continue
    }
    // Verify the committing host record carries the staged `attempt_fence`
    let final_fields = match commit_state.latest_record {
      Some(r) => {
        if read_int64_field_opt(r.fields, proc.attempt_fence_property) !=
          Some(cmd.attempt_fence) {
          continue
        }
        r.fields
      }
      None => cmd.host_fields
    }

    triggered_keys.set(proc.name + "\u0000" + cmd.record_id, true)
    let payload_json = build_external_process_command_payload_json(
      schema,
      table_map,
      proc,
      cmd.record_id,
      cmd.attempt_fence,
      final_fields,
      cmd.interaction_name,
    )
    let synthetic_ev : @storage.RecordMutationEvent = {
      kind: @core.MutationEventKind::Update,
      record_name: proc.host_entity,
      record_id: cmd.record_id,
      record: Some(@storage.Record::new(fields=final_fields)),
      old_record: None,
      changed_keys: [proc.attempt_fence_property],
    }
    let subject_refs = extract_subject_refs_in_tx(
      schema, table_map, tx, synthetic_ev, tx_records_fallback,
    )
    let subject_refs_json = encode_subject_refs_json(subject_refs)

    insert_outbox_entry_in_tx(
      tx,
      spec_name=external_process_outbox_spec_name(proc.name),
      topic=proc.outbox_topic,
      source_record=proc.host_entity,
      record_id=cmd.record_id,
      mutation_kind="external_process_dispatch",
      interaction_name=cmd.interaction_name,
      payload_json~,
      old_record_json=None,
      subject_refs_json~,
      max_retries=self.outbox_max_retries,
      retry_backoff_ms=self.outbox_retry_backoff_ms,
      lease_timeout_ms=self.outbox_lease_timeout_ms,
      now_ms~,
    )

    // Invalidate all prior pending attempt timeouts and register the new attempt's timeout
    if proc.timeout_ms is Some(t_ms) {
      let _ = cancel_pending_external_process_timeouts_in_tx(
        tx,
        proc.name,
        proc.host_entity,
        cmd.record_id,
        now_ms,
      )
      let timeout_key = external_process_timeout_key(
        proc.name,
        cmd.record_id,
        cmd.attempt_fence,
      )
      let timeout_payload = build_external_process_timeout_payload_json(
        proc,
        cmd.record_id,
        cmd.attempt_fence,
        t_ms,
      )
      upsert_scheduled_trigger_in_tx(
        tx,
        trigger_key=timeout_key,
        trigger_kind=ScheduledTriggerKind::ExternalProcessTimeout,
        spec_name=proc.name,
        host_entity=proc.host_entity,
        record_id=cmd.record_id,
        generation_fence=cmd.attempt_fence,
        due_at_ms=now_ms + t_ms,
        payload_json=timeout_payload,
        now_ms~,
      )
    }
  }

  // 2. Cancel active pending timeouts for non-triggered hosts that were deleted or left in-flight state
  let mut storage_opt : @storage.ERStorage? = None
  for entry in coalesced {
    for proc in procs {
      if proc.host_entity != entry.host_entity {
        continue
      }
      if proc.timeout_ms is None {
        continue
      }
      if triggered_keys.contains(proc.name + "\u0000" + entry.record_id) {
        continue
      }
      if is_active_started_settlement_tx(tx_id, proc.name, entry.record_id) {
        continue
      }
      if entry.ended_deleted {
        let _ = cancel_pending_external_process_timeouts_in_tx(
          tx,
          proc.name,
          proc.host_entity,
          entry.record_id,
          now_ms,
        )
        continue
      }
      let rec = match entry.latest_record {
        Some(r) => r
        None => continue
      }
      let control_changed = any_external_process_control_key_changed(
        table_map,
        proc,
        entry.changed_keys,
      )
      if !control_changed {
        continue
      }
      let current_fence = read_int64_field_opt(
        rec.fields,
        proc.attempt_fence_property,
      ).unwrap_or(0L)
      let mut left_active = match
        external_process_host_left_inflight_state(
          proc,
          rec.fields,
          None,
          current_fence,
        ) {
        None => false
        Some(_) => {
          let (_, has_dynamic_started) = extract_external_process_started_states(
            proc,
          )
          if has_dynamic_started && current_fence > 0L {
            let storage = match storage_opt {
              Some(s) => s
              None => {
                let s = self.resolve_storage_for_tx(tx, schema)
                storage_opt = Some(s)
                s
              }
            }
            let dict_key = external_process_settled_dict_key(
              proc.name,
              entry.record_id,
            )
            let settled_val = storage.get_global_value_in_tx(tx, dict_key) catch {
              err => raise @runtime.RuntimeError::Storage(err)
            }
            external_process_host_left_inflight_state(
              proc,
              rec.fields,
              settled_val,
              current_fence,
            )
            is Some(_)
          } else {
            true
          }
        }
      }
      if !left_active && proc.trigger_match is Some(_) {
        let storage = match storage_opt {
          Some(s) => s
          None => {
            let s = self.resolve_storage_for_tx(tx, schema)
            storage_opt = Some(s)
            s
          }
        }
        let match_ok = check_external_process_trigger_match_in_tx(
          storage,
          tx,
          proc,
          entry.record_id,
          rec.fields,
        )
        if !match_ok {
          left_active = true
        }
      }
      if left_active {
        let _ = cancel_pending_external_process_timeouts_in_tx(
          tx,
          proc.name,
          proc.host_entity,
          entry.record_id,
          now_ms,
        )
      }
    }
  }

  clear_active_started_settlement_tx(tx_id)
}

///|
pub impl @runtime.RuntimeHook for ExternalProcessEngine with fn after_commit(
  _self,
  _event_id,
  _events,
) {
  ()
}

///|
pub impl @runtime.RuntimeHook for ExternalProcessEngine with fn on_async_scheduled(
  _self,
  _ctx,
  _comp_id,
  _target,
  _host_id,
  _args,
) {
  ()
}

///|
priv enum ExternalProcessAttempt {
  /// Whatever its handler answers, it is told this and nothing is written.
  Over(SettleOutcome)
  Open(host~ : @storage.Record, settled_val~ : @driver.SqlValue?)
}

///|
/// Whether an attempt is over: it is settled, replaced by a later one, its host is gone, or the
/// host has left the states in which it is under way. The settlement and the worker, before it
/// calls a handler, both ask here.
async fn external_process_attempt_in_tx(
  controller : @runtime.Controller,
  tx : &@driver.TransactionConn,
  proc : @core.ExternalProcessSpec,
  record_id : String,
  attempt_fence : Int64,
  for_update~ : Bool,
) -> ExternalProcessAttempt raise @runtime.RuntimeError {
  let host = controller
    .storage(@kernel.Cap::mint())
    .find_one_in_tx(
      tx,
      proc.host_entity,
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(record_id)),
      for_update~,
    ) catch {
      err => raise @runtime.RuntimeError::Storage(err)
    }
  guard host is Some(host) else {
    return Over(
      HostNotFound(
        process_name=proc.name,
        host_entity=proc.host_entity,
        record_id~,
      ),
    )
  }
  let actual_fence = read_int64_field_opt(
    host.fields,
    proc.attempt_fence_property,
  )
  if attempt_fence <= 0L || actual_fence != Some(attempt_fence) {
    return Over(
      StaleAttemptIgnored(
        process_name=proc.name,
        host_entity=proc.host_entity,
        record_id~,
        expected_fence=attempt_fence,
        actual_fence~,
      ),
    )
  }
  let settled_val = controller
    .storage(@kernel.Cap::mint())
    .get_global_value_in_tx(
      tx,
      external_process_settled_dict_key(proc.name, record_id),
    ) catch {
      err => raise @runtime.RuntimeError::Storage(err)
    }
  let settled_as = match
    parse_external_process_settled_marker(settled_val, attempt_fence) {
    Terminal(kind~) => Some(kind)
    Started(..) | NotForFence =>
      external_process_host_left_inflight_state(
        proc,
        host.fields,
        settled_val,
        attempt_fence,
      )
  }
  match settled_as {
    Some(settled_as) =>
      Over(
        AlreadySettled(
          process_name=proc.name,
          host_entity=proc.host_entity,
          record_id~,
          attempt_fence~,
          settled_as~,
        ),
      )
    None => Open(host~, settled_val~)
  }
}

///|
/// What became of the attempt `entry` hands out, where it is over. `None`: it is not, or `entry` is
/// not one of an external process.
async fn external_process_entry_over(
  controller : @runtime.Controller,
  entry : OutboxEntry,
  options : @runtime.DispatchOptions,
) -> SettleOutcome? raise AsyncError {
  // An entry that cannot be read is told of by what goes on to run it.
  let command = ExternalProcessCommand::from_outbox_entry(entry) catch {
    _ => return None
  }
  guard entry.spec_name ==
    external_process_outbox_spec_name(command.process_name) &&
    find_external_process_spec(controller.schema, command.process_name)
    is Some(proc) else {
    return None
  }
  let committed = controller.run_in_retryable_framework_transaction(
    @kernel.Cap::mint(),
    "external_process_attempt:" + proc.name + ":" + command.record_id,
    options~,
    async fn(tx, _iso, _attempt) {
      external_process_attempt_in_tx(
        controller,
        tx,
        proc,
        command.record_id,
        command.attempt_fence,
        for_update=false,
      )
    },
  ) catch {
    err => raise AsyncError::Runtime(err)
  }
  committed.then(done => {
    match done.0 {
      Over(outcome) => Some(outcome)
      Open(..) => None
    }
  })
}

///|
/// Single authoritative transactional implementation of `settle_external_process`
/// with generation-fenced atomic settlement.
async fn settle_external_process_impl(
  controller : @runtime.Controller,
  process_name : String,
  record_id : String,
  attempt_fence : Int64,
  outcome : ExternalProcessOutcome,
  now_ms : Int64?,
  options : @runtime.DispatchOptions,
  max_chain_depth : Int32,
) -> SettleOutcome raise AsyncError {
  let outcome = outcome.handed_over()
  let proc = match find_external_process_spec(controller.schema, process_name) {
    Some(p) => p
    None =>
      raise AsyncError::InvalidConfiguration(
        "unknown ExternalProcessSpec '" +
        @text.without_half_pairs(process_name) +
        "'",
      )
  }
  // Refused as a whole, also where no declared patch reads it.
  if outcome is Completed(fields) {
    for name, value in fields {
      if @text.json_is_too_deep(value) {
        raise AsyncError::Storage(
          InvalidRecord(
            "'\{@text.without_half_pairs(name)}' in the answer of ExternalProcess '\{proc.name}' \{@text.too_deep}",
          ),
        )
      }
    }
  }
  if outcome is Completed(fields) &&
    @text.json_has_half_pair(Json::object(fields)) {
    raise AsyncError::Driver(
      @driver.DriverError::QueryFailed(
        sqlstate=Some("22021"),
        message="the answer of ExternalProcess '" +
          proc.name +
          "' has half a surrogate pair, which the database cannot hold",
      ),
    )
  }
  controller.require_ready(
    @kernel.Cap::mint(),
    "settle_external_process",
    Compute,
  ) catch {
    err => raise AsyncError::Runtime(err)
  }
  let effective_now = match now_ms {
    Some(t) => t
    None => controller.now_ms()
  }
  let supports_for_update = controller.capabilities().supports_for_update
  let outcome_kind = outcome.to_kind_string()
  let is_terminal = outcome.is_terminal()

  let committed = controller.run_in_retryable_framework_transaction(
    @kernel.Cap::mint(),
    "settle_external_process:" + proc.name + ":" + record_id,
    options~,
    async fn(tx, _iso, _attempt) {
      let (host_rec, settled_val) = match
        external_process_attempt_in_tx(
          controller,
          tx,
          proc,
          record_id,
          attempt_fence,
          for_update=supports_for_update,
        ) {
        Over(outcome) => return (outcome, [])
        Open(host~, settled_val~) => (host, settled_val)
      }
      if outcome == ExternalProcessOutcome::Started &&
        parse_external_process_settled_marker(settled_val, attempt_fence)
        is Started(..) {
        return (
          SettleOutcome::AlreadySettled(
            process_name=proc.name,
            host_entity=proc.host_entity,
            record_id~,
            attempt_fence~,
            settled_as="started",
          ),
          [],
        )
      }
      // Also guard duplicate `Started` if host state already reflects a distinct `on_started` state
      if outcome == ExternalProcessOutcome::Started {
        match (proc.state_property, proc.trigger_state) {
          (Some(sp), Some(ts)) => {
            let (started_states, _) = extract_external_process_started_states(
              proc,
            )
            match host_rec.fields.get(sp) {
              Some(@driver.SqlValue::Text(st)) if st != ts &&
                started_states.contains(st) =>
                return (
                  SettleOutcome::AlreadySettled(
                    process_name=proc.name,
                    host_entity=proc.host_entity,
                    record_id~,
                    attempt_fence~,
                    settled_as=st,
                  ),
                  [],
                )
              _ => ()
            }
          }
          _ => ()
        }
      }

      // Check declarative settlement host precondition (`settle_host_match`):
      // when unsatisfied, skip with zero writes so admin/user state updates are never overwritten.
      if proc.settle_host_match is Some(_) {
        let settle_ok = check_external_process_settle_host_match_in_tx(
          controller.storage(@kernel.Cap::mint()),
          tx,
          proc,
          record_id,
          host_rec.fields,
        )
        if !settle_ok {
          return (
            SettleOutcome::HostConditionUnsatisfied(
              process_name=proc.name,
              host_entity=proc.host_entity,
              record_id~,
              attempt_fence~,
            ),
            [],
          )
        }
      }

      let (patch_specs, outcome_json) : (Array[@core.FieldPatchSpec], Json?) = match
        outcome {
        ExternalProcessOutcome::Started => ([..proc.on_started], None)
        ExternalProcessOutcome::Completed(fields) =>
          ([..proc.on_completed], Some(Json::object(fields)))
        ExternalProcessOutcome::Failed(fields) =>
          ([..proc.on_failed], Some(Json::object(fields)))
        ExternalProcessOutcome::Cancelled => ([..proc.on_cancelled], None)
        ExternalProcessOutcome::Expired => ([..proc.on_expired], None)
      }
      let outcome_fields = match outcome_json {
        Some(j) => payload_json_to_sql_map(j)
        None => Map([])
      }
      let event_obj : Map[String, Json] = Map([
        ("process_name", Json::string(proc.name)),
        ("host_entity", Json::string(proc.host_entity)),
        ("record_id", Json::string(record_id)),
        ("attempt_fence", @text.json_of_int(attempt_fence)),
        ("outcome", Json::string(outcome_kind)),
      ])
      let event_json = Json::object(event_obj)
      let event_fields = payload_json_to_sql_map(event_json)
      let eval_ctx = PatchEvalContext::new(
        host_rec.fields,
        effective_now,
        outcome_fields~,
        outcome_json~,
        event_fields~,
        event_json=Some(event_json),
      )
      let patch = eval_field_patches(
        controller.storage(@kernel.Cap::mint()).table_map(@kernel.Cap::mint()),
        proc.host_entity,
        patch_specs,
        eval_ctx,
      ) catch {
        err =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=proc.name,
            message=async_error_message(err),
          )
      }

      // Empty-patch guard: skip `compare_and_set_record_in_tx` when `patch` is empty
      let tx_events : Array[@storage.RecordMutationEvent] = []
      if !patch.is_empty() {
        let cas_out = controller
          .storage(@kernel.Cap::mint())
          .compare_and_set_record_in_tx(
            @kernel.Cap::mint(),
            tx,
            proc.host_entity,
            record_id,
            patch,
            tx_events,
            expected_fence=Some(
              (
                proc.attempt_fence_property,
                @driver.SqlValue::Int(attempt_fence),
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
              record_id,
              patch,
              tx_events,
            )
          @storage.CasUpdateOutcome::NotFound =>
            return (
              SettleOutcome::HostNotFound(
                process_name=proc.name,
                host_entity=proc.host_entity,
                record_id~,
              ),
              [],
            )
          @storage.CasUpdateOutcome::FenceMismatch(actual~) => {
            let actual_i = match actual {
              @driver.SqlValue::Int(i) => Some(i)
              _ => None
            }
            return (
              SettleOutcome::StaleAttemptIgnored(
                process_name=proc.name,
                host_entity=proc.host_entity,
                record_id~,
                expected_fence=attempt_fence,
                actual_fence=actual_i,
              ),
              [],
            )
          }
          _ =>
            return (
              SettleOutcome::StaleAttemptIgnored(
                process_name=proc.name,
                host_entity=proc.host_entity,
                record_id~,
                expected_fence=attempt_fence,
                actual_fence=None,
              ),
              [],
            )
        }
      }

      let dict_key = external_process_settled_dict_key(proc.name, record_id)
      // Persist settlement marker atomically in `_RealDictionary_` tracking the active attempt fence and state column.
      // For `Started`, record the exact post-`on_started` runtime value of `state_property`
      // so dynamic `FieldPatchExpr`/`ScalarExpr` states remain uniquely distinguishable from
      // external cancellation across `settle_external_process`, `drain_due_triggers`, and `before_commit`.
      let marker_text = if outcome == ExternalProcessOutcome::Started {
        let actual_state : String? = match proc.state_property {
          Some(sp) =>
            match patch.get(sp) {
              Some(@driver.SqlValue::Text(s)) => Some(s)
              Some(_) => None
              None =>
                match host_rec.fields.get(sp) {
                  Some(@driver.SqlValue::Text(s)) => Some(s)
                  _ => None
                }
            }
          None => None
        }
        encode_external_process_started_marker(attempt_fence, actual_state)
      } else {
        attempt_fence.to_string() + ":" + outcome_kind
      }
      controller
      .storage(@kernel.Cap::mint())
      .set_global_value_in_tx(
        @kernel.Cap::mint(),
        tx,
        dict_key,
        @driver.SqlValue::Text(marker_text),
      ) catch {
        err => raise @runtime.RuntimeError::Storage(err)
      }

      // On terminal settlement, atomically cancel any pending attempt timeouts
      if is_terminal && proc.timeout_ms is Some(_) {
        let _ = cancel_pending_external_process_timeouts_in_tx(
          tx,
          proc.name,
          proc.host_entity,
          record_id,
          effective_now,
        )
      }

      // Propagate mutations to downstream computations and cascading `_Outbox_` hooks
      let tx_id = tx.tx_id()
      if outcome == ExternalProcessOutcome::Started {
        mark_active_started_settlement_tx(tx_id, proc.name, record_id)
      }
      if tx_events.length() > 0 {
        let prop_res : Result[Unit, @runtime.RuntimeError] = try {
          controller.propagate_mutations_with_phase1_in_tx(
            @kernel.Cap::mint(),
            tx,
            tx_events,
            now_ms=Some(effective_now),
            max_chain_depth~,
            run_before_commit=true,
          )
          Ok(())
        } catch {
          err => Err(err)
        }
        clear_active_started_settlement_tx(tx_id)
        match prop_res {
          Ok(_) => ()
          Err(err) => raise err
        }
      } else {
        clear_active_started_settlement_tx(tx_id)
      }

      (
        SettleOutcome::Applied(
          process_name=proc.name,
          host_entity=proc.host_entity,
          record_id~,
          attempt_fence~,
          mutation_count=tx_events.length(),
          post_commit_failures=[],
        ),
        tx_events,
      )
    },
  ) catch {
    err => raise AsyncError::Runtime(err)
  }

  committed.then(async fn(done) noraise {
    let ((outcome, events), _, _) = done
    if outcome is Applied(post_commit_failures~, ..) && !events.is_empty() {
      post_commit_failures.append(
        controller.notify_after_commit(
          "settle_external_process:" + proc.name + ":" + record_id,
          @kept_events.KeptEvents::new(events),
        ),
      )
    }
    outcome
  })
}

///|
/// Settles an active `ExternalProcess` attempt under generation-fence protection.
/// Delegates to the single authoritative transactional implementation.
///
/// Raises `AsyncError::InvalidConfiguration`, before anything is read, when the
/// engine's schema does not say the same as `controller.schema`.
pub async fn ExternalProcessEngine::settle_external_process(
  self : ExternalProcessEngine,
  controller : @runtime.Controller,
  process_name : String,
  record_id : String,
  attempt_fence : Int64,
  outcome : ExternalProcessOutcome,
  now_ms~ : Int64? = None,
  options~ : @runtime.DispatchOptions = @runtime.DispatchOptions::default(),
  max_chain_depth~ : Int32 = 8,
) -> SettleOutcome raise AsyncError {
  let _ = self.schema.bound_to(controller.schema).require()
  settle_external_process_impl(
    controller, process_name, record_id, attempt_fence, outcome, now_ms, options,
    max_chain_depth,
  )
}

///|
/// Top-level convenience entry point settling an `ExternalProcess` attempt under
/// generation-fence protection.
pub async fn settle_external_process(
  controller : @runtime.Controller,
  process_name : String,
  record_id : String,
  attempt_fence : Int64,
  outcome : ExternalProcessOutcome,
  now_ms~ : Int64? = None,
  options~ : @runtime.DispatchOptions = @runtime.DispatchOptions::default(),
  max_chain_depth~ : Int32 = 8,
) -> SettleOutcome raise AsyncError {
  settle_external_process_impl(
    controller, process_name, record_id, attempt_fence, outcome, now_ms, options,
    max_chain_depth,
  )
}
