///|
/// Lifecycle status of a transactional `_Outbox_` entry.
#derive(Eq, Debug)
pub(all) enum OutboxStatus {
  Pending
  Leased
  Acked
  DeadLetter
}

///|
/// Encodes `OutboxStatus` to its canonical database text representation.
pub fn OutboxStatus::to_db_string(self : OutboxStatus) -> String {
  match self {
    Pending => "pending"
    Leased => "leased"
    Acked => "acked"
    DeadLetter => "dead_letter"
  }
}

///|
/// Decodes a canonical database status string into `OutboxStatus`.
pub fn OutboxStatus::from_db_string(raw : String) -> OutboxStatus? {
  match raw {
    "pending" => Some(Pending)
    "leased" => Some(Leased)
    "acked" => Some(Acked)
    "dead_letter" => Some(DeadLetter)
    _ => None
  }
}

///|
/// Returns true when the outbox status is terminal (`Acked` or `DeadLetter`).
pub fn OutboxStatus::is_terminal(self : OutboxStatus) -> Bool {
  match self {
    Acked | DeadLetter => true
    Pending | Leased => false
  }
}

///|
/// Subject ownership reference recorded alongside an `_Outbox_` entry for exact,
/// prefix-safe `@pii` erasure and pseudonymization.
#derive(Eq, Debug)
pub(all) struct OutboxSubjectRef {
  subject_kind : String
  subject_id : String
  record_name : String
}

///|
/// Persisted row loaded from the transactional `_Outbox_` table.
#derive(Eq, Debug)
pub(all) struct OutboxEntry {
  id : Int64
  spec_name : String
  topic : String
  source_record : String
  record_id : String
  mutation_kind : String
  interaction_name : String?
  payload : Json
  old_record : Json?
  subject_refs : Array[OutboxSubjectRef]
  status : OutboxStatus
  attempts : Int32
  max_retries : Int32
  retry_backoff_ms : Int64
  lease_timeout_ms : Int64
  available_at_ms : Int64
  lease_owner : String?
  lease_expires_at_ms : Int64?
  last_error : String?
  created_at_ms : Int64
  updated_at_ms : Int64
  acked_at_ms : Int64?
}

///|
/// Outcome returned by `OutboxEngine::fail_outbox`.
#derive(Eq, Debug)
pub(all) enum OutboxFailOutcome {
  ScheduledRetry(id~ : Int64, attempts~ : Int32, available_at_ms~ : Int64)
  MovedToDeadLetter(id~ : Int64, attempts~ : Int32, last_error~ : String)
  LeaseLost
}

///|
priv struct OutboxTxErasureGuard {
  subject_kind : String
  subject_id : String
  mode : @runtime.PiiErasureMode
}

///|
/// Transactional `_Outbox_` engine.
/// Strictly cycle-free (never holds a back-reference to `@runtime.Controller`).
pub struct OutboxEngine {
  priv schema : EngineSchema
  priv clock : &@runtime.Clock
  priv tx_timestamps : Map[Int64, Int64]
  priv tx_erasure_guards : Map[Int64, Array[OutboxTxErasureGuard]]
}

///|
/// Creates a standalone `OutboxEngine` bound to a compiled `Schema`. It goes by that very value,
/// not a copy; nothing in it can be changed.
pub fn OutboxEngine::new(
  schema : @core.Schema,
  clock~ : &@runtime.Clock = @runtime.SystemClock::new(),
) -> OutboxEngine {
  {
    schema: EngineSchema::new("OutboxEngine", schema),
    clock,
    tx_timestamps: Map([]),
    tx_erasure_guards: Map([]),
  }
}

///|
/// Attaches this `OutboxEngine` to `controller` as both a `RuntimeHook` (transactional
/// `_Outbox_` setup and commit-time persistence) and a `PiiErasureHook` (atomic cross-outbox
/// `@pii` erasure and pseudonymization).
///
/// The engine must have been built from `controller.schema`, or from a schema
/// that says the same in every detail. Otherwise it is registered to refuse:
/// `setup`, every commit and every erasure of `controller` fail with an error
/// that names the engine, and nothing is written. Attached to several
/// controllers, it works for those of its own schema.
///
/// `attach` gives each controller an engine value of its own. The engine itself
/// can be registered too, with `register_hook` and `register_pii_erasure_hook`:
/// it is then one hook of all these controllers, and once one of them declares
/// something else it refuses at all of them.
pub fn OutboxEngine::attach(
  self : OutboxEngine,
  controller : @runtime.Controller,
) -> Unit {
  let bound = { ..self, schema: self.schema.attached_to(controller.schema), }
  controller.know_engine_errors(@kernel.Cap::mint(), async_error_cause)
  controller.register_engine_hook(@kernel.Cap::mint(), bound)
  controller.register_pii_erasure_hook(bound)
}

///|
/// This engine as it works for `controller` alone.
fn OutboxEngine::bound_to(
  self : OutboxEngine,
  controller : @runtime.Controller,
) -> OutboxEngine {
  { ..self, schema: self.schema.bound_to(controller.schema), }
}

///|
fn mutation_kind_to_db_string(kind : @core.MutationEventKind) -> String {
  match kind {
    @core.MutationEventKind::Create => "create"
    @core.MutationEventKind::Update => "update"
    @core.MutationEventKind::Delete => "delete"
    @core.MutationEventKind::Any => "any"
  }
}

///|
fn outbox_spec_matches_mutation(
  kinds : ArrayView[@core.MutationEventKind],
  actual : @core.MutationEventKind,
) -> Bool {
  for k in kinds {
    if k == @core.MutationEventKind::Any || k == actual {
      return true
    }
  }
  false
}

///|
fn outbox_sql_value_to_json(val : @driver.SqlValue) -> Json {
  match val {
    @driver.SqlValue::Null => Json::null()
    @driver.SqlValue::Int(i) => @text.json_of_int(i)
    @driver.SqlValue::Float(f) => Json::number(f)
    @driver.SqlValue::Decimal(d) => Json::string(d.to_string())
    @driver.SqlValue::Text(s) => Json::string(s)
    @driver.SqlValue::Bool(b) => Json::boolean(b)
    @driver.SqlValue::Bytes(b) => {
      let arr : Array[Json] = []
      for i = 0; i < b.length(); i = i + 1 {
        arr.push(Json::number(b[i].to_int().to_double()))
      }
      Json::array(arr)
    }
  }
}

///|
fn outbox_sql_value_to_string_opt(val : @driver.SqlValue) -> String? {
  match val {
    @driver.SqlValue::Text(s) => if s.length() > 0 { Some(s) } else { None }
    @driver.SqlValue::Int(i) => Some(i.to_string())
    @driver.SqlValue::Decimal(d) => Some(d.to_string())
    @driver.SqlValue::Bool(b) => Some(if b { "true" } else { "false" })
    _ => None
  }
}

///|
fn split_dotted_path(path : String) -> Array[String] {
  let out : Array[String] = []
  for seg in path.split(".") {
    let s = seg.to_owned()
    if s.length() > 0 {
      out.push(s)
    }
  }
  out
}

///|
fn lookup_json_dotted_path(
  root : Json,
  segs : Array[String],
  start : Int32,
) -> Json? {
  let mut cur = root
  for i = start; i < segs.length(); i = i + 1 {
    match cur {
      Object(map) =>
        match map.get(segs[i]) {
          Some(next) => cur = next
          None => return None
        }
      _ => return None
    }
  }
  Some(cur)
}

///|
fn lookup_field_as_json(
  fields : Map[String, @driver.SqlValue],
  path : String,
) -> (Json?, @driver.SqlValue?) {
  match fields.get(path) {
    Some(sv) => (Some(outbox_sql_value_to_json(sv)), Some(sv))
    None => {
      let segs = split_dotted_path(path)
      if segs.length() <= 1 {
        return (None, None)
      }
      match fields.get(segs[0]) {
        Some(@driver.SqlValue::Text(raw)) => {
          let parsed = @text.parse_json(raw) catch { _ => return (None, None) }
          (lookup_json_dotted_path(parsed, segs, 1), None)
        }
        _ => (None, None)
      }
    }
  }
}

///|
fn json_to_decimal_opt(j : Json) -> @core.DecimalValue? {
  match j {
    String(s) => {
      let parsed = decimal_from_string_flexible(s, "json_to_decimal_opt") catch {
        _ => return None
      }
      Some(parsed)
    }
    Number(n, repr~) => {
      let parsed = match repr {
        Some(r) if r.trim().length() > 0 =>
          decimal_from_string_flexible(r, "json_to_decimal_opt") catch {
            _ => return None
          }
        _ =>
          decimal_from_double(n, "json_to_decimal_opt") catch {
            _ => return None
          }
      }
      Some(parsed)
    }
    _ => None
  }
}

///|
fn json_to_float_opt(j : Json) -> Double? {
  match j {
    Number(n, ..) => Some(n)
    _ => None
  }
}

///|
fn sql_value_equals_json(
  sv_opt : @driver.SqlValue?,
  j_opt : Json?,
  target : Json,
) -> Bool {
  match target {
    Null =>
      match sv_opt {
        None =>
          match j_opt {
            None | Some(Null) => true
            _ => false
          }
        Some(@driver.SqlValue::Null) => true
        _ => false
      }
    _ =>
      match sv_opt {
        Some(@driver.SqlValue::Null) => false
        Some(@driver.SqlValue::Int(i)) =>
          match target {
            Number(n, ..) => i.to_double() == n
            String(s) => i.to_string() == s
            _ => false
          }
        Some(@driver.SqlValue::Float(f)) =>
          match target {
            Number(n, ..) => f == n
            _ => false
          }
        Some(@driver.SqlValue::Decimal(d)) =>
          match json_to_decimal_opt(target) {
            Some(td) => d.compare(td) == 0
            None => false
          }
        Some(@driver.SqlValue::Text(s)) =>
          match target {
            String(ts) => s == ts
            _ => false
          }
        Some(@driver.SqlValue::Bool(b)) =>
          match target {
            True => b
            False => !b
            _ => false
          }
        Some(@driver.SqlValue::Bytes(_)) =>
          match j_opt {
            Some(j) => j == target
            None => false
          }
        None =>
          match j_opt {
            None | Some(Null) => false
            Some(j) => j == target
          }
      }
  }
}

///|
/// `sql_value_equals_json` against a value of a declaration. An array or an object is compared in
/// place, and only with the JSON of the record: no other value of a column equals one.
fn sql_value_equals_literal(
  sv_opt : @driver.SqlValue?,
  j_opt : Json?,
  target : @core.JsonLiteral,
) -> Bool {
  if target.is_scalar() {
    return sql_value_equals_json(sv_opt, j_opt, target.to_json())
  }
  match (sv_opt, j_opt) {
    (None | Some(@driver.SqlValue::Bytes(_)), Some(j)) => target.equals_json(j)
    _ => false
  }
}

///|
/// `sql_value_compare_json` against a value of a declaration. An array or an object has no order.
fn sql_value_compare_literal(
  sv_opt : @driver.SqlValue?,
  j_opt : Json?,
  target : @core.JsonLiteral,
) -> Int32? {
  guard target.is_scalar() else { return None }
  sql_value_compare_json(sv_opt, j_opt, target.to_json())
}

///|
fn sql_value_compare_json(
  sv_opt : @driver.SqlValue?,
  j_opt : Json?,
  target : Json,
) -> Int32? {
  match sv_opt {
    Some(@driver.SqlValue::Null) => None
    Some(@driver.SqlValue::Int(i)) =>
      match json_to_float_opt(target) {
        Some(n) => {
          let ni = n.to_int64()
          if ni.to_double() == n {
            Some(i.compare(ni))
          } else {
            Some(i.to_double().compare(n))
          }
        }
        None => None
      }
    Some(@driver.SqlValue::Float(f)) =>
      match json_to_float_opt(target) {
        Some(n) => Some(f.compare(n))
        None => None
      }
    Some(@driver.SqlValue::Decimal(d)) =>
      match json_to_decimal_opt(target) {
        Some(td) => Some(d.compare(td))
        None => None
      }
    Some(@driver.SqlValue::Text(s)) =>
      match target {
        String(ts) => Some(s.lexical_compare(ts))
        _ => None
      }
    Some(@driver.SqlValue::Bool(b)) =>
      match target {
        True => Some(if b { 0 } else { -1 })
        False => Some(if b { 1 } else { 0 })
        _ => None
      }
    Some(@driver.SqlValue::Bytes(_)) => None
    None =>
      match (j_opt, target) {
        (Some(Number(a, ..)), Number(b, ..)) => Some(a.compare(b))
        (Some(String(a)), String(b)) => Some(a.lexical_compare(b))
        _ => None
      }
  }
}

///|
fn eval_bool_exp_on_fields(
  expr : @core.BoolExp,
  fields : Map[String, @driver.SqlValue],
) -> Bool {
  match expr {
    @core.BoolExp::True => true
    @core.BoolExp::False => false
    @core.BoolExp::And(_, _) =>
      expr.terms().all(term => eval_bool_exp_on_fields(term, fields))
    @core.BoolExp::Or(_, _) =>
      expr.terms().any(term => eval_bool_exp_on_fields(term, fields))
    @core.BoolExp::Not(inner) => !eval_bool_exp_on_fields(inner, fields)
    @core.BoolExp::FieldRef(lhs~, op~, rhs~) => {
      let (lj_opt, lsv_opt) = lookup_field_as_json(fields, lhs)
      let (rj_opt, rsv_opt) = lookup_field_as_json(fields, rhs)
      let l_is_null = match lsv_opt {
        Some(@driver.SqlValue::Null) => true
        Some(_) => false
        None =>
          match lj_opt {
            None | Some(Null) => true
            _ => false
          }
      }
      let r_is_null = match rsv_opt {
        Some(@driver.SqlValue::Null) => true
        Some(_) => false
        None =>
          match rj_opt {
            None | Some(Null) => true
            _ => false
          }
      }
      if l_is_null || r_is_null {
        return false
      }
      let cmp_opt : Int32? = match (lsv_opt, rsv_opt) {
        (Some(@driver.SqlValue::Int(a)), Some(@driver.SqlValue::Int(b))) =>
          Some(a.compare(b))
        (Some(@driver.SqlValue::Float(a)), Some(@driver.SqlValue::Float(b))) =>
          if a.is_nan() || b.is_nan() {
            None
          } else {
            Some(a.compare(b))
          }
        (Some(@driver.SqlValue::Int(a)), Some(@driver.SqlValue::Float(b))) =>
          if b.is_nan() {
            None
          } else {
            Some(a.to_double().compare(b))
          }
        (Some(@driver.SqlValue::Float(a)), Some(@driver.SqlValue::Int(b))) =>
          if a.is_nan() {
            None
          } else {
            Some(a.compare(b.to_double()))
          }
        (Some(@driver.SqlValue::Decimal(a)), Some(@driver.SqlValue::Decimal(b))) =>
          Some(a.compare(b))
        (Some(@driver.SqlValue::Decimal(a)), Some(@driver.SqlValue::Int(b))) =>
          match json_to_decimal_opt(Json::string(b.to_string())) {
            Some(bd) => Some(a.compare(bd))
            None => None
          }
        (Some(@driver.SqlValue::Int(a)), Some(@driver.SqlValue::Decimal(b))) =>
          match json_to_decimal_opt(Json::string(a.to_string())) {
            Some(ad) => Some(ad.compare(b))
            None => None
          }
        (Some(@driver.SqlValue::Text(a)), Some(@driver.SqlValue::Text(b))) =>
          Some(a.lexical_compare(b))
        (Some(@driver.SqlValue::Bool(a)), Some(@driver.SqlValue::Bool(b))) =>
          Some(
            match (a, b) {
              (false, true) => -1
              (true, false) => 1
              _ => 0
            },
          )
        _ =>
          match rj_opt {
            Some(rj) => sql_value_compare_json(lsv_opt, lj_opt, rj)
            None => None
          }
      }
      match cmp_opt {
        Some(c) =>
          match op {
            @core.ScalarCompareOp::Eq => c == 0
            @core.ScalarCompareOp::Ne => c != 0
            @core.ScalarCompareOp::Gt => c > 0
            @core.ScalarCompareOp::Gte => c >= 0
            @core.ScalarCompareOp::Lt => c < 0
            @core.ScalarCompareOp::Lte => c <= 0
          }
        None => false
      }
    }
    @core.BoolExp::HierarchyMatch(..)
    | @core.BoolExp::Exists(..)
    | @core.BoolExp::NotExists(..) => false
    @core.BoolExp::Atom(atom) => {
      let (j_opt, sv_opt) = lookup_field_as_json(fields, atom.key)
      let is_null = match sv_opt {
        Some(@driver.SqlValue::Null) => true
        Some(_) => false
        None =>
          match j_opt {
            None | Some(Null) => true
            _ => false
          }
      }
      match atom.op {
        @core.MatchOp::IsNull => is_null
        @core.MatchOp::IsNotNull => !is_null
        @core.MatchOp::Eq(target) =>
          sql_value_equals_literal(sv_opt, j_opt, target)
        @core.MatchOp::Ne(target) =>
          !is_null &&
          (target.is_null() || !sql_value_equals_literal(sv_opt, j_opt, target))
        @core.MatchOp::Gt(target) =>
          match sql_value_compare_literal(sv_opt, j_opt, target) {
            Some(c) => c > 0
            None => false
          }
        @core.MatchOp::Gte(target) =>
          match sql_value_compare_literal(sv_opt, j_opt, target) {
            Some(c) => c >= 0
            None => false
          }
        @core.MatchOp::Lt(target) =>
          match sql_value_compare_literal(sv_opt, j_opt, target) {
            Some(c) => c < 0
            None => false
          }
        @core.MatchOp::Lte(target) =>
          match sql_value_compare_literal(sv_opt, j_opt, target) {
            Some(c) => c <= 0
            None => false
          }
        @core.MatchOp::In(targets) => {
          for t in targets[:] {
            if sql_value_equals_literal(sv_opt, j_opt, t) {
              return true
            }
          }
          false
        }
        @core.MatchOp::NotIn(targets) => {
          if is_null {
            return false
          }
          for t in targets[:] {
            if sql_value_equals_literal(sv_opt, j_opt, t) {
              return false
            }
          }
          true
        }
        @core.MatchOp::Contains(sub) =>
          match (sv_opt, j_opt) {
            (Some(@driver.SqlValue::Text(s)), _) => s.contains(sub)
            (None, Some(String(s))) => s.contains(sub)
            _ => false
          }
        @core.MatchOp::StartsWith(pre) =>
          match (sv_opt, j_opt) {
            (Some(@driver.SqlValue::Text(s)), _) => s.has_prefix(pre)
            (None, Some(String(s))) => s.has_prefix(pre)
            _ => false
          }
        @core.MatchOp::EndsWith(suf) =>
          match (sv_opt, j_opt) {
            (Some(@driver.SqlValue::Text(s)), _) => s.has_suffix(suf)
            (None, Some(String(s))) => s.has_suffix(suf)
            _ => false
          }
      }
    }
  }
}

///|
fn collect_all_schema_secret_keys(schema : @core.Schema) -> Map[String, Bool] {
  let out : Map[String, Bool] = Map([])
  let plan = schema.plan()
  for rp in plan.record_plans {
    for col in rp.redacted_secret_columns {
      out.set(col, true)
    }
  }
  for ip in plan.interaction_plans {
    for item in ip.redacted_payload_items {
      out.set(item, true)
    }
  }
  for inter in schema.interactions {
    match inter.payload {
      Some(ps) =>
        for item in ps.items {
          if item.sensitivity.is_secret() {
            out.set(item.name, true)
          }
        }
      None => ()
    }
  }
  out
}

///|
fn collect_record_secret_columns(
  schema : @core.Schema,
  record_name : String,
  interaction_name : String?,
) -> Map[String, Bool] {
  let out : Map[String, Bool] = Map([])
  let plan = schema.plan()
  match plan.find_record_plan(record_name) {
    Some(rp) =>
      for col in rp.redacted_secret_columns {
        out.set(col, true)
      }
    None => ()
  }
  if record_name == @core.interaction_event_entity_name {
    match interaction_name {
      Some(iname) => {
        match plan.find_interaction_plan(iname) {
          Some(ip) =>
            for item in ip.redacted_payload_items {
              out.set(item, true)
            }
          None => ()
        }
        match schema.find_interaction(iname) {
          Some(inter) =>
            match inter.payload {
              Some(ps) =>
                for item in ps.items {
                  if item.sensitivity.is_secret() {
                    out.set(item.name, true)
                  }
                }
              None => ()
            }
          None => ()
        }
      }
      None => ()
    }
  }
  out
}

///|
fn collect_secret_plaintext_values(
  fields : Map[String, @driver.SqlValue],
  secret_keys : Map[String, Bool],
  out : Array[String],
) -> Unit {
  if secret_keys.is_empty() {
    return
  }
  fields.each(fn(k, v) {
    if secret_keys.contains(k) {
      match v {
        @driver.SqlValue::Text(s) if s.length() > 0 => out.push(s)
        @driver.SqlValue::Decimal(d) => {
          let s = d.to_string()
          if s.length() > 0 {
            out.push(s)
          }
        }
        _ => ()
      }
    }
  })
}

///|
fn redact_json_recursive(
  val : Json,
  secret_keys : Map[String, Bool],
  secret_values : Array[String],
) -> Json {
  match val {
    Object(map) => {
      let clean : Map[String, Json] = Map([])
      map.each(fn(k, v) {
        if !secret_keys.contains(k) {
          clean.set(k, redact_json_recursive(v, secret_keys, secret_values))
        }
      })
      Json::object(clean)
    }
    Array(items) =>
      Json::array(
        items.map(fn(item) {
          redact_json_recursive(item, secret_keys, secret_values)
        }),
      )
    String(s) =>
      if secret_values.length() > 0 {
        Json::string(@storage.sanitize_secret_text(s, secret_values))
      } else {
        val
      }
    other => other
  }
}

///|
fn is_json_column_for_record(
  table_map : @storage.EntityToTableMap,
  record_name : String,
  field_name : String,
) -> Bool {
  if record_name == @core.interaction_event_entity_name &&
    field_name == "payload_json" {
    return true
  }
  let base_ent = table_map.resolve_base_entity_name(record_name)
  match table_map.get_entity(base_ent) {
    Some(em) =>
      match em.column_by_property.get(field_name) {
        Some(cm) => cm.logical_kind == @storage.ColumnLogicalKind::Json
        None => false
      }
    None => {
      let base_rel = table_map.resolve_base_relation_name(record_name)
      match table_map.get_relation(base_rel) {
        Some(rm) =>
          match rm.column_by_property.get(field_name) {
            Some(cm) => cm.logical_kind == @storage.ColumnLogicalKind::Json
            None => false
          }
        None => false
      }
    }
  }
}

///|
fn serialize_redacted_field_value(
  table_map : @storage.EntityToTableMap,
  record_name : String,
  field_name : String,
  sv : @driver.SqlValue,
  nested_secret_keys : Map[String, Bool],
  secret_values : Array[String],
) -> Json {
  match sv {
    @driver.SqlValue::Text(raw) =>
      if is_json_column_for_record(table_map, record_name, field_name) {
        let parsed = @text.parse_json(raw) catch {
          TooDeep if !nested_secret_keys.is_empty() =>
            return Json::string(@text.UNSEARCHED_JSON)
          _ =>
            return Json::string(
              if secret_values.length() > 0 {
                @storage.sanitize_secret_text(raw, secret_values)
              } else {
                raw
              },
            )
        }
        let cleaned = redact_json_recursive(
          parsed, nested_secret_keys, secret_values,
        )
        if record_name == @core.interaction_event_entity_name &&
          field_name == "payload_json" {
          Json::string(@core.canonical_json_stringify(cleaned))
        } else {
          cleaned
        }
      } else if secret_values.length() > 0 {
        Json::string(@storage.sanitize_secret_text(raw, secret_values))
      } else {
        Json::string(raw)
      }
    _ => outbox_sql_value_to_json(sv)
  }
}

///|
fn build_redacted_record_json(
  schema : @core.Schema,
  table_map : @storage.EntityToTableMap,
  record_name : String,
  interaction_name : String?,
  fields : Map[String, @driver.SqlValue],
  payload_fields : ArrayView[String],
  extra_secret_values : ArrayView[String],
) -> Json {
  let rec_secrets = collect_record_secret_columns(
    schema, record_name, interaction_name,
  )
  let nested_secrets = collect_all_schema_secret_keys(schema)
  rec_secrets.each(fn(k, _v) { nested_secrets.set(k, true) })
  let secret_values = [..extra_secret_values]
  collect_secret_plaintext_values(fields, rec_secrets, secret_values)

  let obj : Map[String, Json] = Map([])
  if payload_fields.length() == 0 {
    let keys : Array[String] = []
    fields.each(fn(k, _v) { if !rec_secrets.contains(k) { keys.push(k) } })
    keys.sort_by(fn(a, b) { a.lexical_compare(b) })
    for k in keys {
      match fields.get(k) {
        Some(sv) =>
          obj.set(
            k,
            serialize_redacted_field_value(
              table_map, record_name, k, sv, nested_secrets, secret_values,
            ),
          )
        None => ()
      }
    }
  } else {
    for pf in payload_fields {
      let segs = split_dotted_path(pf)
      if segs.length() == 0 {
        continue
      }
      if segs.length() == 1 {
        let key = segs[0]
        if rec_secrets.contains(key) {
          continue
        }
        match fields.get(key) {
          Some(sv) =>
            obj.set(
              key,
              serialize_redacted_field_value(
                table_map, record_name, key, sv, nested_secrets, secret_values,
              ),
            )
          None => ()
        }
      } else {
        if rec_secrets.contains(segs[0]) {
          continue
        }
        let mut path_has_secret = false
        for i = 1; i < segs.length(); i = i + 1 {
          if nested_secrets.contains(segs[i]) {
            path_has_secret = true
            break
          }
        }
        if path_has_secret {
          continue
        }
        match fields.get(segs[0]) {
          Some(@driver.SqlValue::Text(raw)) => {
            let parsed = @text.parse_json(raw) catch { _ => continue }
            match lookup_json_dotted_path(parsed, segs, 1) {
              Some(v) =>
                obj.set(
                  pf,
                  redact_json_recursive(v, nested_secrets, secret_values),
                )
              None => ()
            }
          }
          _ => ()
        }
      }
    }
  }
  Json::object(obj)
}

///|
fn is_ascii_alnum_cu(cu : UInt16) -> Bool {
  (cu >= 48 && cu <= 57) || // '0'..'9'
  (cu >= 65 && cu <= 90) || // 'A'..'Z'
  (cu >= 97 && cu <= 122) // 'a'..'z'
}

///|
/// Boundary-aware token check preventing prefix collisions (`"u1"` vs `"u10"`).
fn outbox_text_mentions_subject_id(text : String, needle : String) -> Bool {
  let tlen = text.length()
  let nlen = needle.length()
  if nlen == 0 || tlen < nlen {
    return false
  }
  let mut i = 0
  while i + nlen <= tlen {
    let mut matched = true
    for j = 0; j < nlen; j = j + 1 {
      if text.code_unit_at(i + j) != needle.code_unit_at(j) {
        matched = false
        break
      }
    }
    if matched {
      let left_ok = i == 0 || !is_ascii_alnum_cu(text.code_unit_at(i - 1))
      let right_ok = i + nlen == tlen ||
        !is_ascii_alnum_cu(text.code_unit_at(i + nlen))
      if left_ok && right_ok {
        return true
      }
    }
    i = i + 1
  }
  false
}

///|
/// Replaces boundary-aligned occurrences of `needle` inside `text` with `replacement`
/// without corrupting longer identifiers (e.g. `"u1"` does not alter `"u10"`).
fn outbox_replace_subject_token(
  text : String,
  needle : String,
  replacement : String,
) -> String {
  let tlen = text.length()
  let nlen = needle.length()
  if nlen == 0 || tlen < nlen {
    return text
  }
  let buf = StringBuilder()
  let mut i = 0
  while i < tlen {
    let mut matched = false
    if i + nlen <= tlen {
      matched = true
      for j = 0; j < nlen; j = j + 1 {
        if text.code_unit_at(i + j) != needle.code_unit_at(j) {
          matched = false
          break
        }
      }
      if matched {
        let left_ok = i == 0 || !is_ascii_alnum_cu(text.code_unit_at(i - 1))
        let right_ok = i + nlen == tlen ||
          !is_ascii_alnum_cu(text.code_unit_at(i + nlen))
        if !left_ok || !right_ok {
          matched = false
        }
      }
    }
    if matched {
      buf.write_string(replacement)
      i = i + nlen
    } else {
      buf.write_char(text.code_unit_at(i).to_int().unsafe_to_char())
      i = i + 1
    }
  }
  buf.to_string()
}

///|
fn encode_subject_refs_json(refs : Array[OutboxSubjectRef]) -> String {
  let arr : Array[Json] = []
  for r in refs {
    let obj : Map[String, Json] = Map([])
    obj.set("record_name", Json::string(r.record_name))
    obj.set("subject_id", Json::string(r.subject_id))
    obj.set("subject_kind", Json::string(r.subject_kind))
    arr.push(Json::object(obj))
  }
  @core.canonical_json_stringify(Json::array(arr))
}

///|
fn decode_subject_refs_json(raw : String) -> Array[OutboxSubjectRef] {
  let parsed = @text.parse_json(raw) catch { _ => return [] }
  let out : Array[OutboxSubjectRef] = []
  match parsed {
    Array(items) =>
      for item in items {
        match item {
          Object(map) =>
            match
              (
                map.get("subject_kind"),
                map.get("subject_id"),
                map.get("record_name"),
              ) {
              (Some(String(sk)), Some(String(sid)), Some(String(rn))) =>
                out.push({ subject_kind: sk, subject_id: sid, record_name: rn, })
              _ => ()
            }
          _ => ()
        }
      }
    _ => ()
  }
  out
}

///|
fn build_tx_records_fallback(
  table_map : @storage.EntityToTableMap,
  events : Array[@storage.RecordMutationEvent],
) -> Map[String, Map[String, Map[String, @driver.SqlValue]]] {
  let out : Map[String, Map[String, Map[String, @driver.SqlValue]]] = Map([])
  let put = fn(
    base_entity : String,
    rid : String,
    fields : Map[String, @driver.SqlValue],
  ) -> Unit {
    if rid.length() == 0 {
      return
    }
    match out.get(base_entity) {
      Some(by_id) =>
        match by_id.get(rid) {
          Some(existing) =>
            fields.each(fn(k, v) {
              if !existing.contains(k) {
                existing.set(k, v)
              }
            })
          None => by_id.set(rid, fields.copy())
        }
      None => {
        let by_id : Map[String, Map[String, @driver.SqlValue]] = Map([])
        by_id.set(rid, fields.copy())
        out.set(base_entity, by_id)
      }
    }
  }
  for ev in events {
    if !table_map.is_relation_or_relation_view(ev.record_name) {
      let base = table_map.resolve_base_entity_name(ev.record_name)
      match ev.record {
        Some(r) => put(base, ev.record_id, r.fields)
        None => ()
      }
      match ev.old_record {
        Some(old) => put(base, ev.record_id, old.fields)
        None => ()
      }
    }
  }
  out
}

///|
async fn resolve_subject_id_along_path_in_tx(
  table_map : @storage.EntityToTableMap,
  tx : &@driver.TransactionConn,
  record_name : String,
  record_id : String,
  fields : Map[String, @driver.SqlValue],
  raw_path : String,
  tx_records_fallback : Map[String, Map[String, Map[String, @driver.SqlValue]]],
) -> String? raise @runtime.RuntimeError {
  let path = raw_path.trim().to_owned()
  if path.length() == 0 {
    return None
  }
  if path == "id" {
    if record_id.length() > 0 {
      return Some(record_id)
    }
    match fields.get("id") {
      Some(sv) => return outbox_sql_value_to_string_opt(sv)
      None => return None
    }
  }
  let segs = split_dotted_path(path)
  if segs.length() == 0 {
    return None
  }
  // Relation direct source/target aliases
  if table_map.is_relation_or_relation_view(record_name) {
    if path == "source" || path == "source_id" || path == "source.id" {
      match fields.get("source_id") {
        Some(sv) => return outbox_sql_value_to_string_opt(sv)
        None =>
          match fields.get("source") {
            Some(sv) => return outbox_sql_value_to_string_opt(sv)
            None => ()
          }
      }
    } else if path == "target" || path == "target_id" || path == "target.id" {
      match fields.get("target_id") {
        Some(sv) => return outbox_sql_value_to_string_opt(sv)
        None =>
          match fields.get("target") {
            Some(sv) => return outbox_sql_value_to_string_opt(sv)
            None => ()
          }
      }
    }
  }
  if segs.length() == 1 {
    let seg = segs[0]
    match fields.get(seg) {
      Some(sv) => return outbox_sql_value_to_string_opt(sv)
      None => ()
    }
    match table_map.get_relation_endpoint(record_name, seg) {
      Some(ep) => {
        let base_rel = table_map.resolve_base_relation_name(ep.relation_name)
        match table_map.get_relation(base_rel) {
          Some(rm) =>
            match rm.layout {
              @storage.RelationLayout::InlineForeignKey(fk_property~, ..) =>
                match fields.get(fk_property) {
                  Some(sv) => return outbox_sql_value_to_string_opt(sv)
                  None => ()
                }
              _ => ()
            }
          None => ()
        }
      }
      None => ()
    }
    return None
  }

  // Multi-hop path (e.g. `owner.id` or `profile.owner.id`)
  let mut cur_entity = table_map.resolve_base_entity_name(record_name)
  let mut cur_id_opt : String? = None
  let mut cur_fields : Map[String, @driver.SqlValue]? = Some(fields)

  // Relation root segment (`source.*` or `target.*`)
  let mut start_idx = 0
  if table_map.is_relation_or_relation_view(record_name) {
    let base_rel = table_map.resolve_base_relation_name(record_name)
    match table_map.get_relation(base_rel) {
      Some(rm) =>
        if segs[0] == "source" {
          cur_entity = table_map.resolve_base_entity_name(rm.source_entity)
          cur_id_opt = match fields.get("source_id") {
            Some(sv) => outbox_sql_value_to_string_opt(sv)
            None =>
              match fields.get("source") {
                Some(sv) => outbox_sql_value_to_string_opt(sv)
                None => None
              }
          }
          cur_fields = None
          start_idx = 1
        } else if segs[0] == "target" {
          cur_entity = table_map.resolve_base_entity_name(rm.target_entity)
          cur_id_opt = match fields.get("target_id") {
            Some(sv) => outbox_sql_value_to_string_opt(sv)
            None =>
              match fields.get("target") {
                Some(sv) => outbox_sql_value_to_string_opt(sv)
                None => None
              }
          }
          cur_fields = None
          start_idx = 1
        }
      None => ()
    }
  }

  let d = tx.dialect()
  for i = start_idx; i < segs.length(); i = i + 1 {
    let seg = segs[i]
    let is_last = i == segs.length() - 1
    if is_last && seg == "id" {
      match cur_id_opt {
        Some(cid) => return Some(cid)
        None =>
          match cur_fields {
            Some(cf) =>
              match cf.get("id") {
                Some(sv) => return outbox_sql_value_to_string_opt(sv)
                None => return None
              }
            None => return None
          }
      }
    }
    // Resolve next column/FK from `cur_fields` or DB row for `cur_id_opt`
    let prop_name = match table_map.get_relation_endpoint(cur_entity, seg) {
      Some(ep) => {
        let base_rel = table_map.resolve_base_relation_name(ep.relation_name)
        match table_map.get_relation(base_rel) {
          Some(rm) =>
            match rm.layout {
              @storage.RelationLayout::InlineForeignKey(fk_property~, ..) =>
                fk_property
              _ => seg
            }
          None => seg
        }
      }
      None => seg
    }

    let val_opt : String? = match cur_fields {
      Some(cf) =>
        match cf.get(prop_name) {
          Some(sv) => outbox_sql_value_to_string_opt(sv)
          None =>
            match cf.get(seg) {
              Some(sv) => outbox_sql_value_to_string_opt(sv)
              None => None
            }
        }
      None =>
        match cur_id_opt {
          Some(cid) =>
            match table_map.get_entity(cur_entity) {
              Some(em) =>
                match em.column_by_property.get(prop_name) {
                  Some(cm) => {
                    let sql = "SELECT " +
                      d.quote_identifier(cm.column_name) +
                      " FROM " +
                      d.quote_identifier(em.table_name) +
                      " WHERE " +
                      d.quote_identifier("id") +
                      " = " +
                      d.placeholder(1)
                    let rows = tx.query(sql, [@driver.SqlValue::Text(cid)]) catch {
                      err => raise @runtime.RuntimeError::Driver(err)
                    }
                    if rows.length() > 0 {
                      match rows[0].get_at(0) {
                        Some(sv) => outbox_sql_value_to_string_opt(sv)
                        None => None
                      }
                    } else {
                      // Parent row may already have been deleted earlier in the same tx
                      // (e.g. `erase_subject` children-before-parents cascade); fall back to tx event snapshot.
                      match tx_records_fallback.get(cur_entity) {
                        Some(by_id) =>
                          match by_id.get(cid) {
                            Some(fb_fields) =>
                              match fb_fields.get(prop_name) {
                                Some(sv) => outbox_sql_value_to_string_opt(sv)
                                None =>
                                  match fb_fields.get(seg) {
                                    Some(sv) =>
                                      outbox_sql_value_to_string_opt(sv)
                                    None => None
                                  }
                              }
                            None => None
                          }
                        None => None
                      }
                    }
                  }
                  None => None
                }
              None => None
            }
          None => None
        }
    }

    match val_opt {
      None => return None
      Some(v) =>
        if is_last {
          return Some(v)
        } else {
          match table_map.get_relation_endpoint(cur_entity, seg) {
            Some(ep) => {
              cur_entity = table_map.resolve_base_entity_name(ep.target_entity)
              cur_id_opt = Some(v)
              cur_fields = None
            }
            None => return None
          }
        }
    }
  }
  cur_id_opt
}

///|
async fn extract_subject_refs_in_tx(
  schema : @core.Schema,
  table_map : @storage.EntityToTableMap,
  tx : &@driver.TransactionConn,
  ev : @storage.RecordMutationEvent,
  tx_records_fallback : Map[String, Map[String, Map[String, @driver.SqlValue]]],
) -> Array[OutboxSubjectRef] raise @runtime.RuntimeError {
  let refs : Array[OutboxSubjectRef] = []
  let seen : Map[String, Bool] = Map([])
  let add_ref = fn(sk : String, sid : String, rn : String) -> Unit {
    if sk.length() == 0 || sid.length() == 0 {
      return
    }
    let key = sk + "\u0000" + sid + "\u0000" + rn
    if !seen.contains(key) {
      seen.set(key, true)
      refs.push({ subject_kind: sk, subject_id: sid, record_name: rn, })
    }
  }

  if ev.record_name == @core.interaction_event_entity_name {
    match ev.record {
      Some(rec) =>
        match rec.get("user_id") {
          Some(sv) =>
            match outbox_sql_value_to_string_opt(sv) {
              Some(uid) => add_ref("*", uid, ev.record_name)
              None => ()
            }
          None => ()
        }
      None => ()
    }
  }

  match schema.plan().find_record_plan(ev.record_name) {
    Some(rp) =>
      for binding in rp.pii_bindings {
        match ev.record {
          Some(rec) =>
            match
              resolve_subject_id_along_path_in_tx(
                table_map,
                tx,
                ev.record_name,
                ev.record_id,
                rec.fields,
                binding.subject_key_path,
                tx_records_fallback,
              ) {
              Some(sid) => add_ref(binding.subject_kind, sid, ev.record_name)
              None => ()
            }
          None => ()
        }
        match ev.old_record {
          Some(old_rec) =>
            match
              resolve_subject_id_along_path_in_tx(
                table_map,
                tx,
                ev.record_name,
                ev.record_id,
                old_rec.fields,
                binding.subject_key_path,
                tx_records_fallback,
              ) {
              Some(sid) => add_ref(binding.subject_kind, sid, ev.record_name)
              None => ()
            }
          None => ()
        }
      }
    None => ()
  }

  refs.sort_by(fn(a, b) {
    let c1 = a.subject_kind.lexical_compare(b.subject_kind)
    if c1 != 0 {
      return c1
    }
    let c2 = a.subject_id.lexical_compare(b.subject_id)
    if c2 != 0 {
      return c2
    }
    a.record_name.lexical_compare(b.record_name)
  })
  refs
}

///|
fn build_subject_pii_maps(
  schema : @core.Schema,
  subject_kind : String,
) -> (Map[String, Map[String, Bool]], Map[String, Bool], Map[String, Bool]) {
  let by_record : Map[String, Map[String, Bool]] = Map([])
  let all_cols : Map[String, Bool] = Map([])
  let root_records : Map[String, Bool] = Map([])
  root_records.set(subject_kind, true)
  for pair in schema.plan().pii_bindings_for_subject(subject_kind) {
    let (rec_name, binding) = pair
    all_cols.set(binding.column, true)
    match by_record.get(rec_name) {
      Some(m) => m.set(binding.column, true)
      None => {
        let m : Map[String, Bool] = Map([])
        m.set(binding.column, true)
        by_record.set(rec_name, m)
      }
    }
    if binding.subject_key_path.trim().to_owned() == "id" {
      root_records.set(rec_name, true)
    }
  }
  (by_record, all_cols, root_records)
}

///|
fn outbox_row_matches_subject(
  source_record : String,
  record_id : String,
  subject_refs : Array[OutboxSubjectRef],
  payload_json : String,
  old_record_json : String?,
  subject_kind : String,
  subject_id : String,
  root_records : Map[String, Bool],
) -> Bool {
  let mut has_explicit_ref_for_kind = false
  for r in subject_refs {
    if r.subject_kind == subject_kind {
      has_explicit_ref_for_kind = true
      if r.subject_id == subject_id {
        return true
      }
    } else if r.subject_kind == "*" && r.subject_id == subject_id {
      return true
    }
  }
  if root_records.contains(source_record) && record_id == subject_id {
    return true
  }
  if has_explicit_ref_for_kind {
    return false
  }
  if outbox_text_mentions_subject_id(payload_json, subject_id) {
    return true
  }
  match old_record_json {
    Some(oj) => outbox_text_mentions_subject_id(oj, subject_id)
    None => false
  }
}

///|
fn pseudonym_json_value_for_field(
  table_map : @storage.EntityToTableMap,
  record_name : String,
  field_name : String,
  original : Json,
  token : String,
) -> Json {
  let col_opt : @storage.ColumnMapping? = {
    let base_ent = table_map.resolve_base_entity_name(record_name)
    match table_map.get_entity(base_ent) {
      Some(em) => em.column_by_property.get(field_name)
      None => {
        let base_rel = table_map.resolve_base_relation_name(record_name)
        match table_map.get_relation(base_rel) {
          Some(rm) => rm.column_by_property.get(field_name)
          None => None
        }
      }
    }
  }
  match col_opt {
    Some(cm) =>
      match cm.logical_kind {
        @storage.ColumnLogicalKind::Text
        | @storage.ColumnLogicalKind::Custom(_)
        | @storage.ColumnLogicalKind::Json => Json::string(token)
        @storage.ColumnLogicalKind::Int | @storage.ColumnLogicalKind::Float =>
          if cm.nullable {
            Json::null()
          } else {
            Json::number(0.0)
          }
        @storage.ColumnLogicalKind::Decimal(scale~, ..) =>
          if cm.nullable {
            Json::null()
          } else {
            let z = @core.DecimalValue::from_int64(0L, scale~) catch {
              _ => return Json::null()
            }
            Json::string(z.to_string())
          }
        @storage.ColumnLogicalKind::Bool =>
          if cm.nullable {
            Json::null()
          } else {
            Json::boolean(false)
          }
        @storage.ColumnLogicalKind::Bytes =>
          if cm.nullable {
            Json::null()
          } else {
            Json::array([])
          }
      }
    None =>
      match original {
        Null => Json::null()
        String(_) | Object(_) | Array(_) => Json::string(token)
        Number(_, ..) => Json::number(0.0)
        True | False => Json::boolean(false)
      }
  }
}

///|
fn pseudonymize_json_tree(
  table_map : @storage.EntityToTableMap,
  source_record : String,
  val : Json,
  record_pii_cols : Map[String, Bool],
  all_pii_cols : Map[String, Bool],
  subject_id : String,
  token : String,
  is_top_level : Bool,
) -> Json {
  match val {
    Object(map) => {
      let out : Map[String, Json] = Map([])
      map.each(fn(k, v) {
        let is_pii_key = if is_top_level &&
          source_record != @core.interaction_event_entity_name {
          record_pii_cols.contains(k)
        } else {
          record_pii_cols.contains(k) || all_pii_cols.contains(k)
        }
        if is_pii_key {
          out.set(
            k,
            pseudonym_json_value_for_field(
              table_map, source_record, k, v, token,
            ),
          )
        } else if is_top_level &&
          source_record == @core.interaction_event_entity_name &&
          k == "payload_json" {
          match v {
            String(raw_pj) => {
              let parsed_pj = @text.parse_json(raw_pj) catch {
                _ => {
                  out.set(
                    k,
                    Json::string(
                      outbox_replace_subject_token(raw_pj, subject_id, token),
                    ),
                  )
                  return
                }
              }
              let cleaned_pj = pseudonymize_json_tree(
                table_map, source_record, parsed_pj, record_pii_cols, all_pii_cols,
                subject_id, token, false,
              )
              out.set(
                k,
                Json::string(@core.canonical_json_stringify(cleaned_pj)),
              )
            }
            other =>
              out.set(
                k,
                pseudonymize_json_tree(
                  table_map, source_record, other, record_pii_cols, all_pii_cols,
                  subject_id, token, false,
                ),
              )
          }
        } else {
          out.set(
            k,
            pseudonymize_json_tree(
              table_map, source_record, v, record_pii_cols, all_pii_cols, subject_id,
              token, false,
            ),
          )
        }
      })
      Json::object(out)
    }
    Array(items) =>
      Json::array(
        items.map(fn(item) {
          pseudonymize_json_tree(
            table_map, source_record, item, record_pii_cols, all_pii_cols, subject_id,
            token, false,
          )
        }),
      )
    String(s) =>
      if s == subject_id {
        Json::string(token)
      } else if outbox_text_mentions_subject_id(s, subject_id) {
        Json::string(outbox_replace_subject_token(s, subject_id, token))
      } else {
        val
      }
    other => other
  }
}

///|
fn pseudonymize_json_string(
  table_map : @storage.EntityToTableMap,
  source_record : String,
  raw : String,
  record_pii_cols : Map[String, Bool],
  all_pii_cols : Map[String, Bool],
  subject_id : String,
  token : String,
) -> String {
  let parsed = @text.parse_json(raw) catch {
    _ => return outbox_replace_subject_token(raw, subject_id, token)
  }
  let cleaned = pseudonymize_json_tree(
    table_map, source_record, parsed, record_pii_cols, all_pii_cols, subject_id,
    token, true,
  )
  @core.canonical_json_stringify(cleaned)
}

///|
fn pseudonymize_subject_refs(
  refs : Array[OutboxSubjectRef],
  subject_kind : String,
  subject_id : String,
  token : String,
) -> Array[OutboxSubjectRef] {
  let out : Array[OutboxSubjectRef] = []
  for r in refs {
    if (r.subject_kind == subject_kind || r.subject_kind == "*") &&
      r.subject_id == subject_id {
      out.push({
        subject_kind: r.subject_kind,
        subject_id: token,
        record_name: r.record_name,
      })
    } else {
      out.push(r)
    }
  }
  out
}

///|
fn escape_like_pattern_bang(raw : String) -> String {
  let buf = StringBuilder()
  for c in raw.to_array() {
    if c == '!' || c == '%' || c == '_' {
      buf.write_char('!')
    }
    buf.write_char(c)
  }
  "%" + buf.to_string() + "%"
}

///|
fn outbox_select_columns_sql(
  d : @driver.Dialect,
  alias_prefix : String,
) -> String {
  let p = if alias_prefix.length() > 0 { alias_prefix + "." } else { "" }
  p +
  d.quote_identifier("id") +
  ", " +
  p +
  d.quote_identifier("spec_name") +
  ", " +
  p +
  d.quote_identifier("topic") +
  ", " +
  p +
  d.quote_identifier("source_record") +
  ", " +
  p +
  d.quote_identifier("record_id") +
  ", " +
  p +
  d.quote_identifier("mutation_kind") +
  ", " +
  p +
  d.quote_identifier("interaction_name") +
  ", " +
  p +
  d.quote_identifier("payload_json") +
  ", " +
  p +
  d.quote_identifier("old_record_json") +
  ", " +
  p +
  d.quote_identifier("subject_refs_json") +
  ", " +
  p +
  d.quote_identifier("status") +
  ", " +
  p +
  d.quote_identifier("attempts") +
  ", " +
  p +
  d.quote_identifier("max_retries") +
  ", " +
  p +
  d.quote_identifier("retry_backoff_ms") +
  ", " +
  p +
  d.quote_identifier("lease_timeout_ms") +
  ", " +
  p +
  d.quote_identifier("available_at_ms") +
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
  d.quote_identifier("acked_at_ms")
}

///|
fn decode_outbox_row(
  row : @driver.SqlRow,
) -> OutboxEntry raise @storage.StorageError {
  let req_int = fn(col : String) -> Int64 raise @storage.StorageError {
    match row.get(col) {
      Some(@driver.SqlValue::Int(i)) => i
      _ =>
        raise @storage.StorageError::InvalidRecord(
          "outbox row missing integer column '" + col + "'",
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
          "outbox row missing text column '" + col + "'",
        )
    }
  }
  let opt_text = fn(col : String) -> String? {
    match row.get(col) {
      Some(@driver.SqlValue::Text(s)) => Some(s)
      _ => None
    }
  }

  let id = req_int("id")
  let status_raw = req_text("status")
  let status = match OutboxStatus::from_db_string(status_raw) {
    Some(st) => st
    None =>
      raise @storage.StorageError::InvalidRecord(
        "outbox row has unknown status '" + status_raw + "'",
      )
  }
  let payload_raw = req_text("payload_json")
  let payload = parse_json_or_string(payload_raw)
  let old_record : Json? = match opt_text("old_record_json") {
    Some(raw) => Some(parse_json_or_string(raw))
    None => None
  }
  let subject_refs = decode_subject_refs_json(req_text("subject_refs_json"))
  {
    id,
    spec_name: req_text("spec_name"),
    topic: req_text("topic"),
    source_record: req_text("source_record"),
    record_id: req_text("record_id"),
    mutation_kind: req_text("mutation_kind"),
    interaction_name: opt_text("interaction_name"),
    payload,
    old_record,
    subject_refs,
    status,
    attempts: req_int("attempts").to_int(),
    max_retries: req_int("max_retries").to_int(),
    retry_backoff_ms: req_int("retry_backoff_ms"),
    lease_timeout_ms: req_int("lease_timeout_ms"),
    available_at_ms: req_int("available_at_ms"),
    lease_owner: opt_text("lease_owner"),
    lease_expires_at_ms: opt_int("lease_expires_at_ms"),
    last_error: opt_text("last_error"),
    created_at_ms: req_int("created_at_ms"),
    updated_at_ms: req_int("updated_at_ms"),
    acked_at_ms: opt_int("acked_at_ms"),
  }
}

///|
async fn insert_outbox_entry_in_tx(
  tx : &@driver.TransactionConn,
  spec_name~ : String,
  topic~ : String,
  source_record~ : String,
  record_id~ : String,
  mutation_kind~ : String,
  interaction_name~ : String?,
  payload_json~ : String,
  old_record_json~ : String?,
  subject_refs_json~ : String,
  max_retries~ : Int32,
  retry_backoff_ms~ : Int64,
  lease_timeout_ms~ : Int64,
  now_ms~ : Int64,
) -> Unit raise @runtime.RuntimeError {
  let d = tx.dialect()
  let qtable = d.quote_identifier(outbox_table_name)
  let sql = "INSERT INTO " +
    qtable +
    " (" +
    d.quote_identifier("spec_name") +
    ", " +
    d.quote_identifier("topic") +
    ", " +
    d.quote_identifier("source_record") +
    ", " +
    d.quote_identifier("record_id") +
    ", " +
    d.quote_identifier("mutation_kind") +
    ", " +
    d.quote_identifier("interaction_name") +
    ", " +
    d.quote_identifier("payload_json") +
    ", " +
    d.quote_identifier("old_record_json") +
    ", " +
    d.quote_identifier("subject_refs_json") +
    ", " +
    d.quote_identifier("status") +
    ", " +
    d.quote_identifier("attempts") +
    ", " +
    d.quote_identifier("max_retries") +
    ", " +
    d.quote_identifier("retry_backoff_ms") +
    ", " +
    d.quote_identifier("lease_timeout_ms") +
    ", " +
    d.quote_identifier("available_at_ms") +
    ", " +
    d.quote_identifier("created_at_ms") +
    ", " +
    d.quote_identifier("updated_at_ms") +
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
    ", " +
    d.placeholder(10) +
    ", " +
    d.placeholder(11) +
    ", " +
    d.placeholder(12) +
    ", " +
    d.placeholder(13) +
    ", " +
    d.placeholder(14) +
    ", " +
    d.placeholder(15) +
    ", " +
    d.placeholder(16) +
    ", " +
    d.placeholder(17) +
    ")"
  let params : Array[@driver.SqlValue] = [
    @driver.SqlValue::Text(spec_name),
    @driver.SqlValue::Text(topic),
    @driver.SqlValue::Text(source_record),
    @driver.SqlValue::Text(record_id),
    @driver.SqlValue::Text(mutation_kind),
    match interaction_name {
      Some(s) => @driver.SqlValue::Text(s)
      None => @driver.SqlValue::Null
    },
    @driver.SqlValue::Text(payload_json),
    match old_record_json {
      Some(s) => @driver.SqlValue::Text(s)
      None => @driver.SqlValue::Null
    },
    @driver.SqlValue::Text(subject_refs_json),
    @driver.SqlValue::Text(OutboxStatus::Pending.to_db_string()),
    @driver.SqlValue::Int(0L),
    @driver.SqlValue::Int(max_retries.to_int64()),
    @driver.SqlValue::Int(retry_backoff_ms),
    @driver.SqlValue::Int(lease_timeout_ms),
    @driver.SqlValue::Int(now_ms),
    @driver.SqlValue::Int(now_ms),
    @driver.SqlValue::Int(now_ms),
  ]
  let _ = tx.execute(sql, params) catch {
    err => raise @runtime.RuntimeError::Driver(err)
  }
}

///|
/// Overflow-safe exponential backoff: `retry_backoff_ms * 2^(attempts - 1)`,
/// capped cleanly without Int64 overflow.
fn compute_outbox_backoff_ms(
  retry_backoff_ms : Int64,
  attempts : Int32,
) -> Int64 {
  let base = if retry_backoff_ms > 0L { retry_backoff_ms } else { 1L }
  let year_ms = 31_536_000_000L
  let cap = if base > year_ms { base } else { year_ms }
  let mut delay = base
  let steps = if attempts > 1 { attempts - 1 } else { 0 }
  for _i = 0; _i < steps; _i = _i + 1 {
    if delay >= cap / 2L {
      return cap
    }
    delay = delay * 2L
  }
  delay
}

///|
fn encode_structured_outbox_error(
  message : String,
  error_code : String?,
  attempts : Int32,
  failed_at_ms : Int64,
  lease_owner : String,
) -> String {
  let obj : Map[String, Json] = Map([])
  obj.set("attempt", Json::number(attempts.to_double()))
  match error_code {
    Some(code) => obj.set("code", Json::string(code))
    None => ()
  }
  obj.set("failed_at_ms", @text.json_of_int(failed_at_ms))
  obj.set("lease_owner", Json::string(lease_owner))
  obj.set("message", Json::string(message))
  @core.canonical_json_stringify(Json::object(obj))
}

///|
/// Compares the schema of the controller with the one this engine was built from.
pub impl @runtime.RuntimeHook for OutboxEngine with fn on_registered(
  self,
  schema,
) {
  self.schema.registered_at(schema)
}

///|
pub impl @runtime.RuntimeHook for OutboxEngine with fn on_setup(
  self,
  storage,
  driver,
) {
  let _ = self.schema.declared_for(storage.schema)
  setup_outbox_table(storage.schema_dialect, driver)
}

///|
pub impl @runtime.RuntimeHook for OutboxEngine with fn after_propagation_before_finalize(
  self,
  ctx,
  _events,
) {
  let _ = self.schema.declared_for(ctx.schema())
  if self.tx_timestamps.length() > 4096 {
    self.tx_timestamps.clear()
  }
  self.tx_timestamps.set(ctx.tx_id(), ctx.now_ms)
  []
}

///|
/// Explicitly opts out of full `old_record` snapshot forcing so `CompiledSchemaPlan`
/// Pass 3 `PlanDriven` blind set-updates stay intact.
pub impl @runtime.RuntimeHook for OutboxEngine with fn requires_full_old_record(
  _self,
  _record_name,
) {
  false
}

///|
pub impl @runtime.RuntimeHook for OutboxEngine with fn before_commit(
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
  let guards : Array[OutboxTxErasureGuard] = match
    self.tx_erasure_guards.get(tx_id) {
    Some(g) => {
      self.tx_erasure_guards.remove(tx_id)
      g
    }
    None => []
  }

  let specs = schema.outboxes
  if specs.length() == 0 || events.length() == 0 {
    return
  }

  let tx_records_fallback = build_tx_records_fallback(table_map, events)

  // Collect transaction-level interaction names from any persisted `_InteractionEvent_` rows.
  let tx_interaction_names : Array[String] = []
  for ev in events {
    if ev.record_name == @core.interaction_event_entity_name {
      match ev.record {
        Some(rec) =>
          match rec.get("interaction_name") {
            Some(@driver.SqlValue::Text(iname)) if iname.length() > 0 =>
              if !tx_interaction_names.contains(iname) {
                tx_interaction_names.push(iname)
              }
            _ => ()
          }
        None => ()
      }
    }
  }

  for ev in events {
    let ev_interaction_name : String? = if ev.record_name ==
      @core.interaction_event_entity_name {
      match ev.record {
        Some(rec) =>
          match rec.get("interaction_name") {
            Some(@driver.SqlValue::Text(s)) => Some(s)
            _ => None
          }
        None => None
      }
    } else if tx_interaction_names.length() == 1 {
      Some(tx_interaction_names[0])
    } else {
      None
    }

    let mut cached_refs : Array[OutboxSubjectRef]? = None
    for spec in specs {
      if spec.source_record != ev.record_name {
        continue
      }
      if !outbox_spec_matches_mutation(spec.mutation_types, ev.kind) {
        continue
      }
      // Interaction name filter
      let mut matched_iname = ev_interaction_name
      if spec.interaction_names.length() > 0 {
        let mut ok = false
        if ev.record_name == @core.interaction_event_entity_name {
          match ev_interaction_name {
            Some(iname) if spec.interaction_names.contains(iname) => ok = true
            _ => ()
          }
        } else {
          for tin in tx_interaction_names {
            if spec.interaction_names.contains(tin) {
              ok = true
              matched_iname = Some(tin)
              break
            }
          }
        }
        if !ok {
          continue
        }
      }

      // Evaluate optional `match_exp` against the relevant record snapshot
      if spec.trigger_on_enter_match {
        let expr = match spec.match_exp {
          Some(e) => e
          None => continue
        }
        match ev.kind {
          @core.MutationEventKind::Create =>
            match ev.record {
              Some(r) =>
                if !eval_bool_exp_on_fields(expr, r.fields) {
                  continue
                }
              None => continue
            }
          @core.MutationEventKind::Update =>
            match (ev.record, ev.old_record) {
              (Some(r), Some(old)) =>
                if !eval_bool_exp_on_fields(expr, r.fields) ||
                  eval_bool_exp_on_fields(expr, old.fields) {
                  continue
                }
              _ => continue
            }
          @core.MutationEventKind::Delete | @core.MutationEventKind::Any =>
            continue
        }
      } else {
        match spec.match_exp {
          Some(expr) => {
            let eval_fields_opt : Map[String, @driver.SqlValue]? = match
              ev.kind {
              @core.MutationEventKind::Delete =>
                match ev.old_record {
                  Some(old) => Some(old.fields)
                  None =>
                    match ev.record {
                      Some(r) => Some(r.fields)
                      None => None
                    }
                }
              _ =>
                match ev.record {
                  Some(r) => Some(r.fields)
                  None => None
                }
            }
            match eval_fields_opt {
              Some(f) => if !eval_bool_exp_on_fields(expr, f) { continue }
              None => continue
            }
          }
          None => ()
        }
      }

      // Collect secret plaintext values across both `record` and `old_record`
      let rec_secrets = collect_record_secret_columns(
        schema,
        ev.record_name,
        matched_iname,
      )
      let extra_secret_values : Array[String] = []
      match ev.record {
        Some(r) =>
          collect_secret_plaintext_values(
            r.fields,
            rec_secrets,
            extra_secret_values,
          )
        None => ()
      }
      match ev.old_record {
        Some(old) =>
          collect_secret_plaintext_values(
            old.fields,
            rec_secrets,
            extra_secret_values,
          )
        None => ()
      }

      let primary_fields : Map[String, @driver.SqlValue] = match ev.kind {
        @core.MutationEventKind::Delete =>
          match ev.record {
            Some(r) => r.fields
            None =>
              match ev.old_record {
                Some(old) => old.fields
                None => Map([])
              }
          }
        _ =>
          match ev.record {
            Some(r) => r.fields
            None => Map([])
          }
      }

      let payload_val = build_redacted_record_json(
        schema,
        table_map,
        ev.record_name,
        matched_iname,
        primary_fields,
        spec.payload_fields,
        extra_secret_values,
      )
      let mut payload_json = @core.canonical_json_stringify(payload_val)

      let mut old_record_json : String? = if spec.include_old_record {
        match ev.old_record {
          Some(old) => {
            let old_val = build_redacted_record_json(
              schema,
              table_map,
              ev.record_name,
              matched_iname,
              old.fields,
              spec.payload_fields,
              extra_secret_values,
            )
            Some(@core.canonical_json_stringify(old_val))
          }
          None =>
            // Under `PlanDriven` blind set-update, `old_record` is omitted when
            // none of `spec.payload_fields` (registered in Pass 3 `live_old_columns`)
            // were modified; reconstruct the unchanged projected old values directly.
            if ev.kind == @core.MutationEventKind::Update &&
              spec.payload_fields.length() > 0 {
              let mut any_touched = false
              for pf in spec.payload_fields {
                let segs = split_dotted_path(pf)
                if segs.length() > 0 && ev.changed_keys.contains(segs[0]) {
                  any_touched = true
                  break
                }
              }
              if !any_touched {
                match ev.record {
                  Some(r) => {
                    let old_val = build_redacted_record_json(
                      schema,
                      table_map,
                      ev.record_name,
                      matched_iname,
                      r.fields,
                      spec.payload_fields,
                      extra_secret_values,
                    )
                    Some(@core.canonical_json_stringify(old_val))
                  }
                  None => None
                }
              } else {
                None
              }
            } else {
              None
            }
        }
      } else {
        None
      }

      let mut refs = match cached_refs {
        Some(r) => r.copy()
        None => {
          let r = extract_subject_refs_in_tx(
            schema, table_map, tx, ev, tx_records_fallback,
          )
          cached_refs = Some(r)
          r.copy()
        }
      }

      // Same-transaction PII erasure guard: prevent `erase_subject`'s
      // trailing `before_commit(tx, fact_events)` from re-inserting raw PII.
      let mut suppressed = false
      for g in guards {
        let (by_rec, all_cols, root_recs) = build_subject_pii_maps(
          schema,
          g.subject_kind,
        )
        let mut matched_guard = outbox_row_matches_subject(
          ev.record_name,
          ev.record_id,
          refs,
          payload_json,
          old_record_json,
          g.subject_kind,
          g.subject_id,
          root_recs,
        )
        // Fail-closed guard: during `erase_subject` in the same tx, if a fact record
        // declared under `pii_bindings` for `g.subject_kind` is deleted/updated and
        // has no conflicting explicit subject ref, treat it as belonging to the erased subject.
        if !matched_guard && by_rec.contains(ev.record_name) {
          let mut has_other_subject = false
          for sr in refs {
            if sr.subject_kind == g.subject_kind &&
              sr.subject_id != g.subject_id {
              has_other_subject = true
              break
            }
          }
          if !has_other_subject {
            matched_guard = true
          }
        }
        if matched_guard {
          match g.mode {
            @runtime.PiiErasureMode::Erase => {
              suppressed = true
              break
            }
            @runtime.PiiErasureMode::Pseudonymize(token) => {
              let rec_pii = by_rec.get(ev.record_name).unwrap_or(Map([]))
              payload_json = pseudonymize_json_string(
                table_map,
                ev.record_name,
                payload_json,
                rec_pii,
                all_cols,
                g.subject_id,
                token,
              )
              old_record_json = match old_record_json {
                Some(oj) =>
                  Some(
                    pseudonymize_json_string(
                      table_map,
                      ev.record_name,
                      oj,
                      rec_pii,
                      all_cols,
                      g.subject_id,
                      token,
                    ),
                  )
                None => None
              }
              refs = pseudonymize_subject_refs(
                refs,
                g.subject_kind,
                g.subject_id,
                token,
              )
            }
          }
        }
      }
      if suppressed {
        continue
      }

      insert_outbox_entry_in_tx(
        tx,
        spec_name=spec.name,
        topic=spec.topic,
        source_record=ev.record_name,
        record_id=ev.record_id,
        mutation_kind=mutation_kind_to_db_string(ev.kind),
        interaction_name=matched_iname,
        payload_json~,
        old_record_json~,
        subject_refs_json=encode_subject_refs_json(refs),
        max_retries=spec.max_retries,
        retry_backoff_ms=spec.retry_backoff_ms,
        lease_timeout_ms=spec.lease_timeout_ms,
        now_ms~,
      )
    }
  }
}

///|
pub impl @runtime.RuntimeHook for OutboxEngine with fn after_commit(
  _self,
  _op_id,
  _events,
) {
  ()
}

///|
pub impl @runtime.RuntimeHook for OutboxEngine with fn on_async_scheduled(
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
/// Compares the schema of the controller with the one this engine was built from.
pub impl @runtime.PiiErasureHook for OutboxEngine with fn on_registered(
  self,
  schema,
) {
  self.schema.registered_at(schema)
}

///|
/// Participates atomically in `Controller::erase_subject` inside the same SQL transaction
/// (with same-transaction anti-reinsertion guard):
/// - Registers a per-`tx_id` guard so trailing `before_commit(tx, fact_events)` never
///   re-inserts raw PII for erased/pseudonymized subjects;
/// - Under `Erase`, deletes all matching `_Outbox_` entries;
/// - Under `Pseudonymize(token)`, scrubs PII columns, subject identifiers, and
///   `subject_refs_json` across both `payload_json` and `old_record_json`.
pub impl @runtime.PiiErasureHook for OutboxEngine with fn on_erase_subject(
  self,
  tx,
  subject_kind,
  subject_id,
  mode,
) {
  let (schema, table_map) = self.schema.declared()
  let tx_id = tx.tx_id()
  if self.tx_erasure_guards.length() > 4096 {
    self.tx_erasure_guards.clear()
  }
  let guard_entry : OutboxTxErasureGuard = { subject_kind, subject_id, mode, }
  match self.tx_erasure_guards.get(tx_id) {
    Some(list) => list.push(guard_entry)
    None => self.tx_erasure_guards.set(tx_id, [guard_entry])
  }

  let (by_record, all_pii_cols, root_records) = build_subject_pii_maps(
    schema, subject_kind,
  )
  let d = tx.dialect()
  let qtable = d.quote_identifier(outbox_table_name)
  let like_pat = escape_like_pattern_bang(subject_id)
  let select_sql = "SELECT " +
    d.quote_identifier("id") +
    ", " +
    d.quote_identifier("source_record") +
    ", " +
    d.quote_identifier("record_id") +
    ", " +
    d.quote_identifier("payload_json") +
    ", " +
    d.quote_identifier("old_record_json") +
    ", " +
    d.quote_identifier("subject_refs_json") +
    " FROM " +
    qtable +
    " WHERE " +
    d.quote_identifier("record_id") +
    " = " +
    d.placeholder(1) +
    " OR " +
    d.quote_identifier("subject_refs_json") +
    " LIKE " +
    d.placeholder(2) +
    " ESCAPE '!' OR " +
    d.quote_identifier("payload_json") +
    " LIKE " +
    d.placeholder(3) +
    " ESCAPE '!' OR (" +
    d.quote_identifier("old_record_json") +
    " IS NOT NULL AND " +
    d.quote_identifier("old_record_json") +
    " LIKE " +
    d.placeholder(4) +
    " ESCAPE '!')"
  let candidates = tx.query(select_sql, [
    @driver.SqlValue::Text(subject_id),
    @driver.SqlValue::Text(like_pat),
    @driver.SqlValue::Text(like_pat),
    @driver.SqlValue::Text(like_pat),
  ]) catch {
    err => raise @runtime.RuntimeError::Driver(err)
  }

  let now_ms = match self.tx_timestamps.get(tx_id) {
    Some(ts) => ts
    None => self.clock.now_ms()
  }

  let matched_delete_ids : Array[Int64] = []
  let mut affected : Int32 = 0

  for row in candidates {
    let id = match row.get("id") {
      Some(@driver.SqlValue::Int(i)) => i
      _ => continue
    }
    let source_record = match row.get("source_record") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let record_id = match row.get("record_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let payload_json = match row.get("payload_json") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => "{}"
    }
    let old_record_json : String? = match row.get("old_record_json") {
      Some(@driver.SqlValue::Text(s)) => Some(s)
      _ => None
    }
    let refs_raw = match row.get("subject_refs_json") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => "[]"
    }
    let refs = decode_subject_refs_json(refs_raw)

    if !outbox_row_matches_subject(
        source_record, record_id, refs, payload_json, old_record_json, subject_kind,
        subject_id, root_records,
      ) {
      continue
    }

    match mode {
      @runtime.PiiErasureMode::Erase => matched_delete_ids.push(id)
      @runtime.PiiErasureMode::Pseudonymize(token) => {
        let rec_pii = by_record.get(source_record).unwrap_or(Map([]))
        let new_payload = pseudonymize_json_string(
          table_map, source_record, payload_json, rec_pii, all_pii_cols, subject_id,
          token,
        )
        let new_old : @driver.SqlValue = match old_record_json {
          Some(oj) =>
            @driver.SqlValue::Text(
              pseudonymize_json_string(
                table_map, source_record, oj, rec_pii, all_pii_cols, subject_id,
                token,
              ),
            )
          None => @driver.SqlValue::Null
        }
        let new_refs = encode_subject_refs_json(
          pseudonymize_subject_refs(refs, subject_kind, subject_id, token),
        )
        let upd_sql = "UPDATE " +
          qtable +
          " SET " +
          d.quote_identifier("payload_json") +
          " = " +
          d.placeholder(1) +
          ", " +
          d.quote_identifier("old_record_json") +
          " = " +
          d.placeholder(2) +
          ", " +
          d.quote_identifier("subject_refs_json") +
          " = " +
          d.placeholder(3) +
          ", " +
          d.quote_identifier("updated_at_ms") +
          " = " +
          d.placeholder(4) +
          " WHERE " +
          d.quote_identifier("id") +
          " = " +
          d.placeholder(5)
        let res = tx.execute(upd_sql, [
          @driver.SqlValue::Text(new_payload),
          new_old,
          @driver.SqlValue::Text(new_refs),
          @driver.SqlValue::Int(now_ms),
          @driver.SqlValue::Int(id),
        ]) catch {
          err => raise @runtime.RuntimeError::Driver(err)
        }
        affected = affected + res.rows_affected.to_int()
      }
    }
  }

  if matched_delete_ids.length() > 0 {
    let mut idx = 0
    while idx < matched_delete_ids.length() {
      let end = if idx + 200 < matched_delete_ids.length() {
        idx + 200
      } else {
        matched_delete_ids.length()
      }
      let phs : Array[String] = []
      let params : Array[@driver.SqlValue] = []
      for j = idx; j < end; j = j + 1 {
        phs.push(d.placeholder(params.length() + 1))
        params.push(@driver.SqlValue::Int(matched_delete_ids[j]))
      }
      let del_sql = "DELETE FROM " +
        qtable +
        " WHERE " +
        d.quote_identifier("id") +
        " IN (" +
        phs.join(", ") +
        ")"
      let res = tx.execute(del_sql, params) catch {
        err => raise @runtime.RuntimeError::Driver(err)
      }
      affected = affected + res.rows_affected.to_int()
      idx = end
    }
  }

  affected
}

///|
fn sort_outbox_entries_fifo(entries : Array[OutboxEntry]) -> Unit {
  entries.sort_by(fn(a, b) {
    let c = a.available_at_ms.compare(b.available_at_ms)
    if c != 0 {
      c
    } else {
      a.id.compare(b.id)
    }
  })
}

///|
priv enum OutboxTopicFilter {
  All
  Single(String)
  Many(Array[String])
  Empty
}

///|
fn resolve_outbox_topic_filter(
  topic : String?,
  topics : Array[String]?,
  op_name : String,
) -> OutboxTopicFilter raise AsyncError {
  match (topic, topics) {
    (Some(_), Some(_)) =>
      raise AsyncError::InvalidConfiguration(
        op_name + " cannot specify both 'topic' and 'topics'",
      )
    (Some(t), None) => OutboxTopicFilter::Single(t)
    (None, Some(ts)) => {
      let unique : Array[String] = []
      for t in ts {
        if !unique.contains(t) {
          unique.push(t)
        }
      }
      if unique.is_empty() {
        OutboxTopicFilter::Empty
      } else {
        OutboxTopicFilter::Many(unique)
      }
    }
    (None, None) => OutboxTopicFilter::All
  }
}

///|
fn append_outbox_topic_clause(
  d : @driver.Dialect,
  filter : OutboxTopicFilter,
  params : Array[@driver.SqlValue],
) -> String {
  match filter {
    OutboxTopicFilter::All | OutboxTopicFilter::Empty => ""
    OutboxTopicFilter::Single(t) => {
      params.push(@driver.SqlValue::Text(t))
      " AND " +
      d.quote_identifier("topic") +
      " = " +
      d.placeholder(params.length())
    }
    OutboxTopicFilter::Many(ts) => {
      let phs : Array[String] = []
      for t in ts {
        params.push(@driver.SqlValue::Text(t))
        phs.push(d.placeholder(params.length()))
      }
      " AND " + d.quote_identifier("topic") + " IN (" + phs.join(", ") + ")"
    }
  }
}

///|
/// Claims up to `limit` eligible `_Outbox_` entries inside an existing transaction `tx`.
/// - On PostgreSQL (`supports_for_update_skip_locked`), executes a single atomic
///   `WITH candidates AS (... FOR UPDATE SKIP LOCKED) UPDATE ... RETURNING ...` CTE.
/// - On SQLite, executes a single atomic conditional CAS
///   `UPDATE ... WHERE "id" IN (SELECT ... ORDER BY ... LIMIT ?) AND (...) RETURNING ...`.
/// - Supports optional single `topic` OR multi-topic `topics` (mutually exclusive;
///   empty `topics` returns `[]` with zero SQL; non-empty `topics` compiles to a single
///   parameterized `WHERE ... "topic" IN (...)` statement).
pub async fn OutboxEngine::claim_outbox_batch_in_tx(
  self : OutboxEngine,
  tx : &@driver.TransactionConn,
  lease_owner : String,
  topic~ : String? = None,
  topics~ : Array[String]? = None,
  limit~ : Int32 = 10,
  lease_timeout_ms~ : Int64? = None,
  now_ms~ : Int64? = None,
) -> Array[OutboxEntry] raise AsyncError {
  if lease_owner.trim().length() == 0 {
    raise AsyncError::InvalidConfiguration(
      "claim_outbox_batch requires a non-empty lease_owner",
    )
  }
  if limit < 0 {
    raise AsyncError::InvalidConfiguration(
      "claim_outbox_batch limit must be non-negative",
    )
  }
  match lease_timeout_ms {
    Some(ms) if ms <= 0L =>
      raise AsyncError::InvalidConfiguration(
        "claim_outbox_batch lease_timeout_ms must be positive",
      )
    _ => ()
  }
  let topic_filter = resolve_outbox_topic_filter(
    topic, topics, "claim_outbox_batch",
  )
  if limit == 0 || topic_filter is OutboxTopicFilter::Empty {
    return []
  }

  let effective_now = now_ms.unwrap_or(self.clock.now_ms())
  let d = tx.dialect()
  let qtable = d.quote_identifier(outbox_table_name)
  let pending_str = OutboxStatus::Pending.to_db_string()
  let leased_str = OutboxStatus::Leased.to_db_string()

  match d {
    @driver.Dialect::Postgres => {
      // Single atomic `FOR UPDATE SKIP LOCKED` CTE
      let params : Array[@driver.SqlValue] = []
      let p_pending = {
        params.push(@driver.SqlValue::Text(pending_str))
        d.placeholder(params.length())
      }
      let p_now_avail = {
        params.push(@driver.SqlValue::Int(effective_now))
        d.placeholder(params.length())
      }
      let p_leased_cond = {
        params.push(@driver.SqlValue::Text(leased_str))
        d.placeholder(params.length())
      }
      let p_now_lease = {
        params.push(@driver.SqlValue::Int(effective_now))
        d.placeholder(params.length())
      }
      let topic_clause = append_outbox_topic_clause(d, topic_filter, params)
      let p_limit = {
        params.push(@driver.SqlValue::Int(limit.to_int64()))
        d.placeholder(params.length())
      }
      let p_leased_set = {
        params.push(@driver.SqlValue::Text(leased_str))
        d.placeholder(params.length())
      }
      let p_owner = {
        params.push(@driver.SqlValue::Text(lease_owner))
        d.placeholder(params.length())
      }
      let lease_exp_expr = match lease_timeout_ms {
        Some(ms) => {
          params.push(@driver.SqlValue::Int(effective_now + ms))
          d.placeholder(params.length())
        }
        None => {
          params.push(@driver.SqlValue::Int(effective_now))
          d.placeholder(params.length()) +
          "::BIGINT + o." +
          d.quote_identifier("lease_timeout_ms")
        }
      }
      let p_updated = {
        params.push(@driver.SqlValue::Int(effective_now))
        d.placeholder(params.length())
      }

      let cte_sql = "WITH candidates AS (SELECT " +
        d.quote_identifier("id") +
        " FROM " +
        qtable +
        " WHERE ((" +
        d.quote_identifier("status") +
        " = " +
        p_pending +
        " AND " +
        d.quote_identifier("available_at_ms") +
        " <= " +
        p_now_avail +
        ") OR (" +
        d.quote_identifier("status") +
        " = " +
        p_leased_cond +
        " AND " +
        d.quote_identifier("lease_expires_at_ms") +
        " IS NOT NULL AND " +
        d.quote_identifier("lease_expires_at_ms") +
        " <= " +
        p_now_lease +
        "))" +
        topic_clause +
        " ORDER BY " +
        d.quote_identifier("available_at_ms") +
        " ASC, " +
        d.quote_identifier("id") +
        " ASC LIMIT " +
        p_limit +
        " FOR UPDATE SKIP LOCKED) UPDATE " +
        qtable +
        " AS o SET " +
        d.quote_identifier("status") +
        " = " +
        p_leased_set +
        ", " +
        d.quote_identifier("lease_owner") +
        " = " +
        p_owner +
        ", " +
        d.quote_identifier("lease_expires_at_ms") +
        " = " +
        lease_exp_expr +
        ", " +
        d.quote_identifier("updated_at_ms") +
        " = " +
        p_updated +
        " FROM candidates WHERE o." +
        d.quote_identifier("id") +
        " = candidates." +
        d.quote_identifier("id") +
        " RETURNING " +
        outbox_select_columns_sql(d, "o")

      let rows = tx.query(cte_sql, params) catch {
        err => raise AsyncError::Driver(err)
      }
      let claimed : Array[OutboxEntry] = []
      for row in rows {
        let entry = decode_outbox_row(row) catch {
          err => raise AsyncError::Storage(err)
        }
        claimed.push(entry)
      }
      sort_outbox_entries_fifo(claimed)
      claimed
    }
    @driver.Dialect::Sqlite => {
      // Single atomic SQLite conditional CAS `UPDATE ... WHERE "id" IN (SELECT ...) RETURNING ...`
      let params : Array[@driver.SqlValue] = []
      let p_leased_set = {
        params.push(@driver.SqlValue::Text(leased_str))
        d.placeholder(params.length())
      }
      let p_owner = {
        params.push(@driver.SqlValue::Text(lease_owner))
        d.placeholder(params.length())
      }
      let lease_exp_expr = match lease_timeout_ms {
        Some(ms) => {
          params.push(@driver.SqlValue::Int(effective_now + ms))
          d.placeholder(params.length())
        }
        None => {
          params.push(@driver.SqlValue::Int(effective_now))
          "(CASE WHEN " +
          d.quote_identifier("lease_timeout_ms") +
          " > 0 THEN " +
          d.quote_identifier("lease_timeout_ms") +
          " ELSE 30000 END) + " +
          d.placeholder(params.length())
        }
      }
      let p_updated = {
        params.push(@driver.SqlValue::Int(effective_now))
        d.placeholder(params.length())
      }
      let p_sub_pending = {
        params.push(@driver.SqlValue::Text(pending_str))
        d.placeholder(params.length())
      }
      let p_sub_now_avail = {
        params.push(@driver.SqlValue::Int(effective_now))
        d.placeholder(params.length())
      }
      let p_sub_leased = {
        params.push(@driver.SqlValue::Text(leased_str))
        d.placeholder(params.length())
      }
      let p_sub_now_lease = {
        params.push(@driver.SqlValue::Int(effective_now))
        d.placeholder(params.length())
      }
      let topic_clause = append_outbox_topic_clause(d, topic_filter, params)
      let p_limit = {
        params.push(@driver.SqlValue::Int(limit.to_int64()))
        d.placeholder(params.length())
      }
      let p_outer_pending = {
        params.push(@driver.SqlValue::Text(pending_str))
        d.placeholder(params.length())
      }
      let p_outer_now_avail = {
        params.push(@driver.SqlValue::Int(effective_now))
        d.placeholder(params.length())
      }
      let p_outer_leased = {
        params.push(@driver.SqlValue::Text(leased_str))
        d.placeholder(params.length())
      }
      let p_outer_now_lease = {
        params.push(@driver.SqlValue::Int(effective_now))
        d.placeholder(params.length())
      }

      let cas_sql = "UPDATE " +
        qtable +
        " SET " +
        d.quote_identifier("status") +
        " = " +
        p_leased_set +
        ", " +
        d.quote_identifier("lease_owner") +
        " = " +
        p_owner +
        ", " +
        d.quote_identifier("lease_expires_at_ms") +
        " = " +
        lease_exp_expr +
        ", " +
        d.quote_identifier("updated_at_ms") +
        " = " +
        p_updated +
        " WHERE " +
        d.quote_identifier("id") +
        " IN (SELECT " +
        d.quote_identifier("id") +
        " FROM " +
        qtable +
        " WHERE ((" +
        d.quote_identifier("status") +
        " = " +
        p_sub_pending +
        " AND " +
        d.quote_identifier("available_at_ms") +
        " <= " +
        p_sub_now_avail +
        ") OR (" +
        d.quote_identifier("status") +
        " = " +
        p_sub_leased +
        " AND " +
        d.quote_identifier("lease_expires_at_ms") +
        " IS NOT NULL AND " +
        d.quote_identifier("lease_expires_at_ms") +
        " <= " +
        p_sub_now_lease +
        "))" +
        topic_clause +
        " ORDER BY " +
        d.quote_identifier("available_at_ms") +
        " ASC, " +
        d.quote_identifier("id") +
        " ASC LIMIT " +
        p_limit +
        ") AND ((" +
        d.quote_identifier("status") +
        " = " +
        p_outer_pending +
        " AND " +
        d.quote_identifier("available_at_ms") +
        " <= " +
        p_outer_now_avail +
        ") OR (" +
        d.quote_identifier("status") +
        " = " +
        p_outer_leased +
        " AND " +
        d.quote_identifier("lease_expires_at_ms") +
        " IS NOT NULL AND " +
        d.quote_identifier("lease_expires_at_ms") +
        " <= " +
        p_outer_now_lease +
        ")) RETURNING " +
        outbox_select_columns_sql(d, "")

      let updated_rows = tx.query(cas_sql, params) catch {
        err => raise AsyncError::Driver(err)
      }
      let claimed : Array[OutboxEntry] = []
      for ur in updated_rows {
        let entry = decode_outbox_row(ur) catch {
          err => raise AsyncError::Storage(err)
        }
        claimed.push(entry)
      }
      sort_outbox_entries_fifo(claimed)
      claimed
    }
  }
}

///|
fn lift_to_async_error(err : Error) -> AsyncError {
  match err {
    AsyncError::UnknownComputation(s) => AsyncError::UnknownComputation(s)
    AsyncError::DuplicateComputation(s) => AsyncError::DuplicateComputation(s)
    AsyncError::InvalidConfiguration(s) => AsyncError::InvalidConfiguration(s)
    AsyncError::InvalidCleanupStatus(s) => AsyncError::InvalidCleanupStatus(s)
    AsyncError::MaintenanceFailed(operation~, report~, failures~) =>
      AsyncError::MaintenanceFailed(operation~, report~, failures~)
    AsyncError::Runtime(r) => AsyncError::Runtime(r)
    AsyncError::Storage(s) => AsyncError::Storage(s)
    AsyncError::Driver(d) => AsyncError::Driver(d)
    @driver.DriverError::ConnectionFailed(m) =>
      AsyncError::Driver(@driver.DriverError::ConnectionFailed(m))
    @driver.DriverError::QueryFailed(sqlstate~, message~) =>
      AsyncError::Driver(@driver.DriverError::QueryFailed(sqlstate~, message~))
    @driver.DriverError::UniqueViolation(constraint~, message~) =>
      AsyncError::Driver(
        @driver.DriverError::UniqueViolation(constraint~, message~),
      )
    @driver.DriverError::CheckViolation(constraint~, message~) =>
      AsyncError::Driver(
        @driver.DriverError::CheckViolation(constraint~, message~),
      )
    @driver.DriverError::ForeignKeyViolation(message~) =>
      AsyncError::Driver(@driver.DriverError::ForeignKeyViolation(message~))
    @driver.DriverError::NotNullViolation(column~, message~) =>
      AsyncError::Driver(
        @driver.DriverError::NotNullViolation(column~, message~),
      )
    @driver.DriverError::RetryableConflict(sqlstate~, message~) =>
      AsyncError::Driver(
        @driver.DriverError::RetryableConflict(sqlstate~, message~),
      )
    @driver.DriverError::TransactionCapability(m) =>
      AsyncError::Driver(@driver.DriverError::TransactionCapability(m))
    @driver.DriverError::ConnectionBusy(m) =>
      AsyncError::Driver(@driver.DriverError::ConnectionBusy(m))
    @driver.DriverError::Closed =>
      AsyncError::Driver(@driver.DriverError::Closed)
    @driver.DriverError::Unsupported(m) =>
      AsyncError::Driver(@driver.DriverError::Unsupported(m))
    other =>
      AsyncError::Driver(
        @driver.DriverError::QueryFailed(
          sqlstate=None,
          message=other.to_string(),
        ),
      )
  }
}

///|
/// Claims up to `limit` eligible `_Outbox_` entries concurrently safely across replicas.
pub async fn OutboxEngine::claim_outbox_batch(
  self : OutboxEngine,
  driver : &@driver.DatabaseDriver,
  lease_owner : String,
  topic~ : String? = None,
  topics~ : Array[String]? = None,
  limit~ : Int32 = 10,
  lease_timeout_ms~ : Int64? = None,
  now_ms~ : Int64? = None,
) -> Array[OutboxEntry] raise AsyncError {
  // The claim runs later, in a transaction of its own
  let topics = topics.map(named => named.copy())
  if lease_owner.trim().length() == 0 {
    raise AsyncError::InvalidConfiguration(
      "claim_outbox_batch requires a non-empty lease_owner",
    )
  }
  if limit < 0 {
    raise AsyncError::InvalidConfiguration(
      "claim_outbox_batch limit must be non-negative",
    )
  }
  match lease_timeout_ms {
    Some(ms) if ms <= 0L =>
      raise AsyncError::InvalidConfiguration(
        "claim_outbox_batch lease_timeout_ms must be positive",
      )
    _ => ()
  }
  let topic_filter = resolve_outbox_topic_filter(
    topic, topics, "claim_outbox_batch",
  )
  if limit == 0 || topic_filter is OutboxTopicFilter::Empty {
    return []
  }
  @driver.with_transaction(
    @kernel.Cap::mint(),
    driver,
    isolation=@driver.IsolationLevel::ReadCommitted,
    async fn(tx) {
      self.claim_outbox_batch_in_tx(
        tx,
        lease_owner,
        topic~,
        topics~,
        limit~,
        lease_timeout_ms~,
        now_ms~,
      )
    },
  ) catch {
    err => raise lift_to_async_error(err)
  }
}

///|
/// Acknowledges an active `_Outbox_` lease held by `lease_owner`.
/// Returns `false` (with zero mutation) if the lease has expired, been reclaimed by
/// another worker, or the entry is no longer in `Leased` state.
pub async fn OutboxEngine::ack_outbox(
  self : OutboxEngine,
  driver : &@driver.DatabaseDriver,
  entry_id : Int64,
  lease_owner : String,
  now_ms~ : Int64? = None,
) -> Bool raise AsyncError {
  if lease_owner.trim().length() == 0 {
    raise AsyncError::InvalidConfiguration(
      "ack_outbox requires a non-empty lease_owner",
    )
  }
  let effective_now = now_ms.unwrap_or(self.clock.now_ms())
  let d = driver.dialect()
  let qtable = d.quote_identifier(outbox_table_name)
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
    d.quote_identifier("acked_at_ms") +
    " = " +
    d.placeholder(2) +
    ", " +
    d.quote_identifier("updated_at_ms") +
    " = " +
    d.placeholder(3) +
    " WHERE " +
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
    " AND (" +
    d.quote_identifier("lease_expires_at_ms") +
    " IS NULL OR " +
    d.quote_identifier("lease_expires_at_ms") +
    " > " +
    d.placeholder(7) +
    ")"
  let res = driver.execute(sql, [
    @driver.SqlValue::Text(OutboxStatus::Acked.to_db_string()),
    @driver.SqlValue::Int(effective_now),
    @driver.SqlValue::Int(effective_now),
    @driver.SqlValue::Int(entry_id),
    @driver.SqlValue::Text(OutboxStatus::Leased.to_db_string()),
    @driver.SqlValue::Text(lease_owner),
    @driver.SqlValue::Int(effective_now),
  ]) catch {
    err => raise AsyncError::Driver(err)
  }
  res.rows_affected > 0L
}

///|
/// Collects plaintext values of all `@sensitivity(Secret)` / `@sensitivity(SecretPii)`
/// columns for `(record_name, record_id)` directly from the database inside `tx`,
/// so persisted error fields (`_Outbox_.last_error`, `_ScheduledTrigger_.last_error`)
/// can scrub secret substrings even when callers did not manually pass `secret_values`.
async fn collect_target_record_secrets_in_tx(
  schema : @core.Schema,
  table_map : @storage.EntityToTableMap,
  tx : &@driver.TransactionConn,
  record_name : String,
  record_id : String,
  interaction_name : String?,
  out : Array[String],
) -> Unit {
  if record_name.length() == 0 ||
    record_id.length() == 0 ||
    record_name == "__global__" ||
    record_id == "__global__" {
    return
  }
  let secret_cols = collect_record_secret_columns(
    schema, record_name, interaction_name,
  )
  let base_ent = table_map.resolve_base_entity_name(record_name)
  if base_ent != record_name {
    collect_record_secret_columns(schema, base_ent, None).each(fn(k, _v) {
      secret_cols.set(k, true)
    })
  }
  let base_rel = table_map.resolve_base_relation_name(record_name)
  if base_rel != record_name {
    collect_record_secret_columns(schema, base_rel, None).each(fn(k, _v) {
      secret_cols.set(k, true)
    })
  }
  if secret_cols.is_empty() {
    return
  }
  let table_and_cols : (String, Array[@storage.ColumnMapping])? = match
    table_map.get_entity(base_ent) {
    Some(em) => {
      let cols : Array[@storage.ColumnMapping] = []
      secret_cols.each(fn(prop_name, _v) {
        match em.column_by_property.get(prop_name) {
          Some(cm) => cols.push(cm)
          None => ()
        }
      })
      if cols.length() > 0 {
        Some((em.table_name, cols))
      } else {
        None
      }
    }
    None =>
      match table_map.get_relation(base_rel) {
        Some(rm) => {
          let rel_table_opt : String? = match rm.layout {
            @storage.RelationLayout::JoinTable(table_name~, ..) =>
              Some(table_name)
            @storage.RelationLayout::InlineForeignKey(host_entity~, ..) =>
              match table_map.get_entity(host_entity) {
                Some(hem) => Some(hem.table_name)
                None => None
              }
          }
          let cols : Array[@storage.ColumnMapping] = []
          secret_cols.each(fn(prop_name, _v) {
            match rm.column_by_property.get(prop_name) {
              Some(cm) => cols.push(cm)
              None => ()
            }
          })
          match rel_table_opt {
            Some(rel_table) if cols.length() > 0 => Some((rel_table, cols))
            _ => None
          }
        }
        None => None
      }
  }
  match table_and_cols {
    None => ()
    Some((table_name, cols)) => {
      let d = tx.dialect()
      let select_parts : Array[String] = []
      for cm in cols {
        select_parts.push(d.quote_identifier(cm.column_name))
      }
      let sql = "SELECT " +
        select_parts.join(", ") +
        " FROM " +
        d.quote_identifier(table_name) +
        " WHERE " +
        d.quote_identifier("id") +
        " = " +
        d.placeholder(1)
      let rows = tx.query(sql, [@driver.SqlValue::Text(record_id)]) catch {
        _ => return
      }
      for row in rows {
        for cm in cols {
          match row.get(cm.column_name) {
            Some(@driver.SqlValue::Text(s)) if s.length() > 0 => out.push(s)
            Some(@driver.SqlValue::Decimal(dec)) => {
              let s = dec.to_string()
              if s.length() > 0 {
                out.push(s)
              }
            }
            Some(@driver.SqlValue::Int(i)) =>
              match cm.logical_kind {
                @storage.ColumnLogicalKind::Decimal(scale~, ..) => {
                  let dec_opt : @core.DecimalValue? = Some(
                    @core.DecimalValue::from_unscaled_int64(i, scale),
                  ) catch {
                    _ => None
                  }
                  match dec_opt {
                    Some(dec) => {
                      let s = dec.to_string()
                      if s.length() > 0 {
                        out.push(s)
                      }
                    }
                    None => ()
                  }
                }
                _ => ()
              }
            _ => ()
          }
        }
      }
    }
  }
}

///|
/// Marks a leased `_Outbox_` entry as failed:
/// - Rejects stale/mismatched `lease_owner` or expired leases with `OutboxFailOutcome::LeaseLost`;
/// - Increments `attempts` and records structured JSON `last_error` scrubbed of any
///   plaintext `@sensitivity(Secret)` / `@sensitivity(SecretPii)` values (combining
///   caller-supplied `secret_values` with the target record's stored secret columns);
/// - Schedules exponential backoff (`retry_backoff_ms * 2^(attempts - 1)`) when `attempts <= max_retries`,
///   or moves to `DeadLetter` when `attempts > max_retries` (including `max_retries = 0`).
///
/// Which columns are secret is in the engine's schema, so the engine must have
/// been given to a controller, attached to it (`attach`) or registered there as
/// a hook itself, and every controller it was given to must be of its schema.
/// Otherwise this raises `AsyncError::InvalidConfiguration` before it reads or
/// writes anything: the entry, its attempts and the claim stay as they are. If
/// the engine was given to no controller yet, the holder of the claim can report
/// the failure once it has been.
pub async fn OutboxEngine::fail_outbox(
  self : OutboxEngine,
  driver : &@driver.DatabaseDriver,
  entry_id : Int64,
  lease_owner : String,
  error_message : String,
  error_code~ : String? = None,
  now_ms~ : Int64? = None,
  secret_values~ : Array[String] = [],
) -> OutboxFailOutcome raise AsyncError {
  let (schema, table_map) = self.schema.require()
  // The caller can keep the list; what it named is what is scrubbed.
  let all_secrets = secret_values.copy()
  if lease_owner.trim().length() == 0 {
    raise AsyncError::InvalidConfiguration(
      "fail_outbox requires a non-empty lease_owner",
    )
  }
  let effective_now = now_ms.unwrap_or(self.clock.now_ms())
  let supports_for_update = driver.capabilities().supports_for_update
  @driver.with_transaction(
    @kernel.Cap::mint(),
    driver,
    isolation=@driver.IsolationLevel::ReadCommitted,
    async fn(tx) {
      let d = tx.dialect()
      let qtable = d.quote_identifier(outbox_table_name)
      let lock_suffix = if supports_for_update { " FOR UPDATE" } else { "" }
      let sel_sql = "SELECT " +
        d.quote_identifier("status") +
        ", " +
        d.quote_identifier("attempts") +
        ", " +
        d.quote_identifier("max_retries") +
        ", " +
        d.quote_identifier("retry_backoff_ms") +
        ", " +
        d.quote_identifier("lease_owner") +
        ", " +
        d.quote_identifier("lease_expires_at_ms") +
        ", " +
        d.quote_identifier("source_record") +
        ", " +
        d.quote_identifier("record_id") +
        ", " +
        d.quote_identifier("interaction_name") +
        " FROM " +
        qtable +
        " WHERE " +
        d.quote_identifier("id") +
        " = " +
        d.placeholder(1) +
        lock_suffix
      let rows = tx.query(sel_sql, [@driver.SqlValue::Int(entry_id)]) catch {
        err => raise AsyncError::Driver(err)
      }
      if rows.length() == 0 {
        return OutboxFailOutcome::LeaseLost
      }
      let row = rows[0]
      let cur_status = match row.get("status") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => return OutboxFailOutcome::LeaseLost
      }
      let cur_owner = match row.get("lease_owner") {
        Some(@driver.SqlValue::Text(s)) => Some(s)
        _ => None
      }
      let cur_exp = match row.get("lease_expires_at_ms") {
        Some(@driver.SqlValue::Int(i)) => Some(i)
        _ => None
      }
      if cur_status != OutboxStatus::Leased.to_db_string() ||
        cur_owner != Some(lease_owner) {
        return OutboxFailOutcome::LeaseLost
      }
      match cur_exp {
        Some(exp) if exp <= effective_now => return OutboxFailOutcome::LeaseLost
        _ => ()
      }

      let cur_attempts = match row.get("attempts") {
        Some(@driver.SqlValue::Int(i)) => i.to_int()
        _ => 0
      }
      let max_retries = match row.get("max_retries") {
        Some(@driver.SqlValue::Int(i)) => i.to_int()
        _ => 0
      }
      let retry_backoff_ms = match row.get("retry_backoff_ms") {
        Some(@driver.SqlValue::Int(i)) => i
        _ => 1000L
      }
      let source_record = match row.get("source_record") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => ""
      }
      let target_record_id = match row.get("record_id") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => ""
      }
      let interaction_name = match row.get("interaction_name") {
        Some(@driver.SqlValue::Text(s)) => Some(s)
        _ => None
      }
      collect_target_record_secrets_in_tx(
        schema, table_map, tx, source_record, target_record_id, interaction_name,
        all_secrets,
      )
      let sanitized_err_msg = @text.without_half_pairs(
        @storage.sanitize_secret_text(error_message, all_secrets),
      )
      let sanitized_err_code = match error_code {
        Some(c) =>
          Some(
            @text.without_half_pairs(
              @storage.sanitize_secret_text(c, all_secrets),
            ),
          )
        None => None
      }
      let new_attempts = cur_attempts + 1
      let structured_err = encode_structured_outbox_error(
        sanitized_err_msg, sanitized_err_code, new_attempts, effective_now, lease_owner,
      )

      if new_attempts > max_retries {
        let upd_sql = "UPDATE " +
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
          d.placeholder(7)
        let res = tx.execute(upd_sql, [
          @driver.SqlValue::Text(OutboxStatus::DeadLetter.to_db_string()),
          @driver.SqlValue::Int(new_attempts.to_int64()),
          @driver.SqlValue::Text(structured_err),
          @driver.SqlValue::Int(effective_now),
          @driver.SqlValue::Int(entry_id),
          @driver.SqlValue::Text(OutboxStatus::Leased.to_db_string()),
          @driver.SqlValue::Text(lease_owner),
        ]) catch {
          err => raise AsyncError::Driver(err)
        }
        if res.rows_affected == 0L {
          OutboxFailOutcome::LeaseLost
        } else {
          OutboxFailOutcome::MovedToDeadLetter(
            id=entry_id,
            attempts=new_attempts,
            last_error=structured_err,
          )
        }
      } else {
        let delay = compute_outbox_backoff_ms(retry_backoff_ms, new_attempts)
        let next_avail = effective_now + delay
        let upd_sql = "UPDATE " +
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
          d.quote_identifier("available_at_ms") +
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
          d.placeholder(8)
        let res = tx.execute(upd_sql, [
          @driver.SqlValue::Text(OutboxStatus::Pending.to_db_string()),
          @driver.SqlValue::Int(new_attempts.to_int64()),
          @driver.SqlValue::Int(next_avail),
          @driver.SqlValue::Text(structured_err),
          @driver.SqlValue::Int(effective_now),
          @driver.SqlValue::Int(entry_id),
          @driver.SqlValue::Text(OutboxStatus::Leased.to_db_string()),
          @driver.SqlValue::Text(lease_owner),
        ]) catch {
          err => raise AsyncError::Driver(err)
        }
        if res.rows_affected == 0L {
          OutboxFailOutcome::LeaseLost
        } else {
          OutboxFailOutcome::ScheduledRetry(
            id=entry_id,
            attempts=new_attempts,
            available_at_ms=next_avail,
          )
        }
      }
    },
  ) catch {
    err => raise lift_to_async_error(err)
  }
}

///|
/// Explicitly reclaims expired `Leased` entries back to `Pending` so consumers can pick them up.
pub async fn OutboxEngine::reclaim_expired_leases(
  self : OutboxEngine,
  driver : &@driver.DatabaseDriver,
  topic~ : String? = None,
  topics~ : Array[String]? = None,
  now_ms~ : Int64? = None,
) -> Int64 raise AsyncError {
  let topic_filter = resolve_outbox_topic_filter(
    topic, topics, "reclaim_expired_leases",
  )
  if topic_filter is OutboxTopicFilter::Empty {
    return 0L
  }
  let effective_now = now_ms.unwrap_or(self.clock.now_ms())
  let d = driver.dialect()
  let qtable = d.quote_identifier(outbox_table_name)
  let params : Array[@driver.SqlValue] = [
    @driver.SqlValue::Text(OutboxStatus::Pending.to_db_string()),
    @driver.SqlValue::Int(effective_now),
    @driver.SqlValue::Int(effective_now),
    @driver.SqlValue::Text(OutboxStatus::Leased.to_db_string()),
    @driver.SqlValue::Int(effective_now),
  ]
  let topic_clause = append_outbox_topic_clause(d, topic_filter, params)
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
    d.quote_identifier("available_at_ms") +
    " = " +
    d.placeholder(2) +
    ", " +
    d.quote_identifier("updated_at_ms") +
    " = " +
    d.placeholder(3) +
    " WHERE " +
    d.quote_identifier("status") +
    " = " +
    d.placeholder(4) +
    " AND " +
    d.quote_identifier("lease_expires_at_ms") +
    " IS NOT NULL AND " +
    d.quote_identifier("lease_expires_at_ms") +
    " <= " +
    d.placeholder(5) +
    topic_clause
  let res = driver.execute(sql, params) catch {
    err => raise AsyncError::Driver(err)
  }
  res.rows_affected
}

///|
/// Replays `DeadLetter` outbox entries back to `Pending` with `attempts = 0`.
pub async fn OutboxEngine::replay_dead_letter(
  self : OutboxEngine,
  driver : &@driver.DatabaseDriver,
  entry_ids~ : Array[Int64]? = None,
  topic~ : String? = None,
  now_ms~ : Int64? = None,
) -> Int64 raise AsyncError {
  match entry_ids {
    Some(ids) if ids.length() == 0 => return 0L
    _ => ()
  }
  let effective_now = now_ms.unwrap_or(self.clock.now_ms())
  let d = driver.dialect()
  let qtable = d.quote_identifier(outbox_table_name)
  let params : Array[@driver.SqlValue] = [
    @driver.SqlValue::Text(OutboxStatus::Pending.to_db_string()),
    @driver.SqlValue::Int(0L),
    @driver.SqlValue::Int(effective_now),
    @driver.SqlValue::Int(effective_now),
    @driver.SqlValue::Text(OutboxStatus::DeadLetter.to_db_string()),
  ]
  let extra_clauses : Array[String] = []
  match topic {
    Some(t) => {
      params.push(@driver.SqlValue::Text(t))
      extra_clauses.push(
        d.quote_identifier("topic") + " = " + d.placeholder(params.length()),
      )
    }
    None => ()
  }
  match entry_ids {
    Some(ids) => {
      let phs : Array[String] = []
      for id in ids {
        params.push(@driver.SqlValue::Int(id))
        phs.push(d.placeholder(params.length()))
      }
      extra_clauses.push(
        d.quote_identifier("id") + " IN (" + phs.join(", ") + ")",
      )
    }
    None => ()
  }
  let where_extra = if extra_clauses.length() > 0 {
    " AND " + extra_clauses.join(" AND ")
  } else {
    ""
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
    d.quote_identifier("available_at_ms") +
    " = " +
    d.placeholder(3) +
    ", " +
    d.quote_identifier("lease_owner") +
    " = NULL, " +
    d.quote_identifier("lease_expires_at_ms") +
    " = NULL, " +
    d.quote_identifier("last_error") +
    " = NULL, " +
    d.quote_identifier("updated_at_ms") +
    " = " +
    d.placeholder(4) +
    " WHERE " +
    d.quote_identifier("status") +
    " = " +
    d.placeholder(5) +
    where_extra
  let res = driver.execute(sql, params) catch {
    err => raise AsyncError::Driver(err)
  }
  res.rows_affected
}

///|
/// Purges terminal (`Acked` and/or `DeadLetter`) `_Outbox_` entries according to retention bounds.
/// Rejects empty or non-terminal status lists with `AsyncError::InvalidConfiguration`.
pub async fn OutboxEngine::cleanup_terminal_entries(
  self : OutboxEngine,
  driver : &@driver.DatabaseDriver,
  statuses~ : Array[OutboxStatus] = [OutboxStatus::Acked],
  older_than_ms~ : Int64? = None,
  topic~ : String? = None,
  now_ms~ : Int64? = None,
) -> Int64 raise AsyncError {
  // What is looked at is what is deleted
  let statuses = statuses.copy()
  if statuses.length() == 0 {
    raise AsyncError::InvalidConfiguration(
      "cleanup_terminal_entries requires at least one terminal status",
    )
  }
  for st in statuses {
    if !st.is_terminal() {
      raise AsyncError::InvalidConfiguration(
        "cleanup_terminal_entries refuses non-terminal status '" +
        st.to_db_string() +
        "'",
      )
    }
  }
  match older_than_ms {
    Some(age) if age < 0L =>
      raise AsyncError::InvalidConfiguration(
        "cleanup_terminal_entries older_than_ms must be non-negative",
      )
    _ => ()
  }
  let effective_now = now_ms.unwrap_or(self.clock.now_ms())
  let d = driver.dialect()
  let qtable = d.quote_identifier(outbox_table_name)
  let params : Array[@driver.SqlValue] = []
  let status_phs : Array[String] = []
  for st in statuses {
    params.push(@driver.SqlValue::Text(st.to_db_string()))
    status_phs.push(d.placeholder(params.length()))
  }
  let clauses : Array[String] = [
    d.quote_identifier("status") + " IN (" + status_phs.join(", ") + ")",
  ]
  match older_than_ms {
    Some(age) => {
      let cutoff = effective_now - age
      params.push(@driver.SqlValue::Int(cutoff))
      clauses.push(
        d.quote_identifier("updated_at_ms") +
        " <= " +
        d.placeholder(params.length()),
      )
    }
    None => ()
  }
  match topic {
    Some(t) => {
      params.push(@driver.SqlValue::Text(t))
      clauses.push(
        d.quote_identifier("topic") + " = " + d.placeholder(params.length()),
      )
    }
    None => ()
  }
  let sql = "DELETE FROM " + qtable + " WHERE " + clauses.join(" AND ")
  let res = driver.execute(sql, params) catch {
    err => raise AsyncError::Driver(err)
  }
  res.rows_affected
}

///|
/// Loads a single `_Outbox_` entry by numeric primary key `entry_id`.
pub async fn OutboxEngine::find_entry(
  _self : OutboxEngine,
  driver : &@driver.DatabaseDriver,
  entry_id : Int64,
) -> OutboxEntry? raise AsyncError {
  let d = driver.dialect()
  let qtable = d.quote_identifier(outbox_table_name)
  let sql = "SELECT " +
    outbox_select_columns_sql(d, "") +
    " FROM " +
    qtable +
    " WHERE " +
    d.quote_identifier("id") +
    " = " +
    d.placeholder(1)
  let rows = driver.query(sql, [@driver.SqlValue::Int(entry_id)]) catch {
    err => raise AsyncError::Driver(err)
  }
  if rows.length() == 0 {
    return None
  }
  let entry = decode_outbox_row(rows[0]) catch {
    err => raise AsyncError::Storage(err)
  }
  Some(entry)
}

///|
/// Lists `_Outbox_` entries ordered by monotonic `id ASC`, optionally filtered by `topic` and/or `status`.
pub async fn OutboxEngine::list_entries(
  _self : OutboxEngine,
  driver : &@driver.DatabaseDriver,
  topic~ : String? = None,
  status~ : OutboxStatus? = None,
) -> Array[OutboxEntry] raise AsyncError {
  let d = driver.dialect()
  let qtable = d.quote_identifier(outbox_table_name)
  let params : Array[@driver.SqlValue] = []
  let clauses : Array[String] = []
  match topic {
    Some(t) => {
      params.push(@driver.SqlValue::Text(t))
      clauses.push(
        d.quote_identifier("topic") + " = " + d.placeholder(params.length()),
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
    outbox_select_columns_sql(d, "") +
    " FROM " +
    qtable +
    where_sql +
    " ORDER BY " +
    d.quote_identifier("id") +
    " ASC"
  let rows = driver.query(sql, params) catch {
    err => raise AsyncError::Driver(err)
  }
  let out : Array[OutboxEntry] = []
  for row in rows {
    let entry = decode_outbox_row(row) catch {
      err => raise AsyncError::Storage(err)
    }
    out.push(entry)
  }
  out
}
