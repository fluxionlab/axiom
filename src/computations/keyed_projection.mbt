///|
/// Natural-key identity data projection view (`KeyedProjectionHandle`) supporting
/// single-source and multi-source fan-in onto a derived `Entity` or `Relation`
/// (`D-05`, `REQ-04`).
///
/// Algorithmic & concurrency invariants:
/// - Entity targets converge new natural keys via `ERStorage::upsert_by_key_in_tx`
///   (backed by `idx_kp_*` physical unique indexes) with bounded in-tx retry (`<= 4`)
///   for PostgreSQL `READ COMMITTED` concurrent-delete `StorageError::InvalidRecord`
///   races and escalation to `RuntimeError::RetryableWriteConflict`.
/// - Existing natural keys are locked (`RowLockMode::ForUpdate` on PG) and updated
///   in place strictly preserving primary key `id` (or relation `link_id`), emitting
///   0 writes and 0 events when normalized fields are unchanged.
/// - Per-key contributor sets (`__axiom_kp_key__:<handle_id>:<canonical_key>`) and
///   per-source key lists (`__axiom_kp_src__:<handle_id>:<alias>:<source_id>`) are
///   maintained inside `ctx.tx` with ZERO shared global index row on incremental paths,
///   so disjoint keys never contend and same-key writers serialize on the target row lock.
/// - Deterministic canonical precedence `(source_index DESC, source_id DESC)` matches
///   `compute_full` iteration order (`sources` declaration order, `id ASC`, last writer
///   wins), guaranteeing order-independent equivalence with full recomputation.
/// - Multiplicity-safe withdrawal: before deleting any withdrawn natural key, locks
///   the target row (`ForUpdate` on PG), removes the withdrawing source, and verifies
///   remaining contributors against live DB state & `match_exp`. When multiplicity > 0,
///   NEVER deletes — refreshes in place with the highest-precedence surviving source
///   (0 `DELETE`, PK `id` preserved). Deletes ONLY when verified multiplicity reaches 0.
pub struct KeyedProjectionHandle {
  priv handle_id : String
  priv target_scope : @runtime.ComputationTarget
  priv spec : @core.KeyedProjectionSpec
  priv table_map : @storage.EntityToTableMap?
  trace : ExecutionTrace
  priv callbacks : ComputationCallbacks?
}

///|
fn KeyedProjectionHandle::from_table_map(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.KeyedProjectionSpec,
  table_map : @storage.EntityToTableMap?,
  trace : ExecutionTrace,
  callbacks : ComputationCallbacks?,
) -> KeyedProjectionHandle {
  { handle_id: id, target_scope: target, spec, table_map, trace, callbacks, }
}

///|
pub fn KeyedProjectionHandle::new(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.KeyedProjectionSpec,
  schema~ : @core.Schema? = None,
  trace~ : ExecutionTrace? = None,
  callbacks~ : ComputationCallbacks? = None,
) -> KeyedProjectionHandle {
  let table_map = match schema {
    Some(s) => Some(@storage.EntityToTableMap::from_schema(s))
    None => None
  }
  let resolved_trace = match trace {
    Some(t) => t
    None => ExecutionTrace::new()
  }
  KeyedProjectionHandle::from_table_map(
    id, target, spec, table_map, resolved_trace, callbacks,
  )
}

///|
let kp_max_upsert_race_retries : Int32 = 4

///|
fn kp_is_upsert_concurrent_delete_race(err : @storage.StorageError) -> Bool {
  match err {
    @storage.StorageError::InvalidRecord(msg) =>
      msg.contains("upsert_by_key_in_tx conflict did not find existing record")
    _ => false
  }
}

///|
async fn[T] kp_run_with_upsert_race_retry(
  op : async () -> T raise @storage.StorageError,
) -> T raise @runtime.RuntimeError {
  let mut attempt : Int32 = 0
  while true {
    let outcome : Result[T, @storage.StorageError] = Ok(op()) catch {
      err => Err(err)
    }
    match outcome {
      Ok(val) => return val
      Err(err) =>
        if kp_is_upsert_concurrent_delete_race(err) {
          if attempt < kp_max_upsert_race_retries {
            attempt = attempt + 1
            continue
          }
          match err {
            @storage.StorageError::InvalidRecord(msg) =>
              raise @runtime.RuntimeError::RetryableWriteConflict(reason=msg)
            _ => raise @runtime.RuntimeError::Storage(err)
          }
        } else {
          raise @runtime.RuntimeError::Storage(err)
        }
    }
  }
  abort("unreachable")
}

///|
fn kp_source_state_key(
  handle_id : String,
  source_alias : String,
  source_id : String,
) -> String {
  "__axiom_kp_src__:" + handle_id + ":" + source_alias + ":" + source_id
}

///|
fn kp_key_state_key(handle_id : String, canonical_key_id : String) -> String {
  "__axiom_kp_key__:" + handle_id + ":" + canonical_key_id
}

///|
fn kp_source_token(source_alias : String, source_id : String) -> String {
  source_alias + ":" + source_id
}

///|
fn kp_split_source_token(token : String) -> (String, String)? {
  let mut colon_idx : Int32 = -1
  let mut idx : Int32 = 0
  for ch in token {
    if ch == ':' {
      colon_idx = idx
      break
    }
    idx = idx + 1
  }
  if colon_idx <= 0 || colon_idx + 1 >= token.length() {
    return None
  }
  Some((token[:colon_idx].to_owned(), token[colon_idx + 1:].to_owned()))
}

///|
priv struct KpNormalizedKey {
  key_id : String
  key_fields : Map[String, @driver.SqlValue]
}

///|
priv struct KpEntityEntry {
  key : KpNormalizedKey
  fields : Map[String, @driver.SqlValue]
}

///|
priv struct KpRelationEntry {
  key : KpNormalizedKey
  source_id : String
  target_id : String
  properties : Map[String, @driver.SqlValue]
}

///|
priv struct KpKeyContributorsState {
  contributors : Array[String]
  key_fields : Map[String, @driver.SqlValue]
  link_id : String?
}

///|
fn kp_encode_canonical_key_id(
  key_properties : Array[String],
  key_fields : Map[String, @driver.SqlValue],
) -> String {
  let arr : Array[Json] = []
  for kp in key_properties {
    let v = key_fields.get(kp).unwrap_or(@driver.SqlValue::Null)
    arr.push(Json::array([Json::string(kp), encode_typed_sql_value_json(v)]))
  }
  Json::array(arr).stringify()
}

///|
fn kp_encode_key_fields_json(
  key_properties : Array[String],
  key_fields : Map[String, @driver.SqlValue],
) -> Json {
  let obj : Map[String, Json] = Map([])
  for kp in key_properties {
    match key_fields.get(kp) {
      Some(v) => obj.set(kp, encode_typed_sql_value_json(v))
      None => ()
    }
  }
  Json::object(obj)
}

///|
fn kp_decode_key_fields_json(j : Json) -> Map[String, @driver.SqlValue]? {
  match j {
    Object(obj) => {
      let out : Map[String, @driver.SqlValue] = Map([])
      let mut ok = true
      obj.each(fn(k, v) {
        match decode_typed_sql_value_json(v) {
          Some(sv) => out.set(k, sv)
          None => ok = false
        }
      })
      if ok {
        Some(out)
      } else {
        None
      }
    }
    _ => None
  }
}

///|
fn kp_serialize_source_keys(
  key_properties : Array[String],
  keys : Array[KpNormalizedKey],
) -> String {
  let arr : Array[Json] = []
  for k in keys {
    let obj : Map[String, Json] = Map([
      ("key_id", Json::string(k.key_id)),
      ("key_fields", kp_encode_key_fields_json(key_properties, k.key_fields)),
    ])
    arr.push(Json::object(obj))
  }
  Json::array(arr).stringify()
}

///|
fn kp_parse_source_keys(raw : String) -> Array[KpNormalizedKey] {
  let parsed = @json.parse(raw) catch { _ => return [] }
  match parsed {
    Array(items) => {
      let out : Array[KpNormalizedKey] = []
      for item in items {
        match item {
          Object(obj) =>
            match (obj.get("key_id"), obj.get("key_fields")) {
              (Some(String(key_id)), Some(kf_json)) if key_id.length() > 0 =>
                match kp_decode_key_fields_json(kf_json) {
                  Some(key_fields) => out.push({ key_id, key_fields, })
                  None => ()
                }
              _ => ()
            }
          _ => ()
        }
      }
      out
    }
    _ => []
  }
}

///|
fn kp_serialize_key_state(
  key_properties : Array[String],
  state : KpKeyContributorsState,
) -> String {
  let contribs : Array[Json] = []
  for c in state.contributors {
    contribs.push(Json::string(c))
  }
  let obj : Map[String, Json] = Map([
    ("contributors", Json::array(contribs)),
    ("key_fields", kp_encode_key_fields_json(key_properties, state.key_fields)),
  ])
  match state.link_id {
    Some(lid) if lid.length() > 0 => obj.set("link_id", Json::string(lid))
    _ => ()
  }
  Json::object(obj).stringify()
}

///|
fn kp_parse_key_state(raw : String) -> KpKeyContributorsState? {
  let parsed = @json.parse(raw) catch { _ => return None }
  match parsed {
    Object(obj) => {
      let contributors : Array[String] = []
      match obj.get("contributors") {
        Some(Array(items)) =>
          for item in items {
            match item {
              String(s) if s.length() > 0 => push_unique_str(contributors, s)
              _ => ()
            }
          }
        _ => ()
      }
      let key_fields = match obj.get("key_fields") {
        Some(kf) => kp_decode_key_fields_json(kf).unwrap_or(Map([]))
        None => Map([])
      }
      let link_id = match obj.get("link_id") {
        Some(String(s)) if s.length() > 0 => Some(s)
        _ => None
      }
      Some({ contributors, key_fields, link_id, })
    }
    Array(items) => {
      // Fallback for bare string array format
      let contributors : Array[String] = []
      for item in items {
        match item {
          String(s) if s.length() > 0 => push_unique_str(contributors, s)
          _ => ()
        }
      }
      Some({ contributors, key_fields: Map([]), link_id: None, })
    }
    _ => None
  }
}

///|
async fn kp_read_source_keys(
  ctx : @runtime.ComputationContext,
  handle_id : String,
  source_alias : String,
  source_id : String,
) -> Array[KpNormalizedKey] raise @runtime.RuntimeError {
  match
    ctx.get_global_value(
      kp_source_state_key(handle_id, source_alias, source_id),
    ) {
    Some(@driver.SqlValue::Text(raw)) => kp_parse_source_keys(raw)
    _ => []
  }
}

///|
async fn kp_write_source_keys(
  ctx : @runtime.ComputationContext,
  handle_id : String,
  source_alias : String,
  source_id : String,
  key_properties : Array[String],
  keys : Array[KpNormalizedKey],
) -> Unit raise @runtime.RuntimeError {
  let val = if keys.length() == 0 {
    @driver.SqlValue::Null
  } else {
    @driver.SqlValue::Text(kp_serialize_source_keys(key_properties, keys))
  }
  set_internal_state_in_tx(
    ctx,
    kp_source_state_key(handle_id, source_alias, source_id),
    val,
  )
}

///|
async fn kp_read_key_state(
  ctx : @runtime.ComputationContext,
  handle_id : String,
  canonical_key_id : String,
) -> KpKeyContributorsState? raise @runtime.RuntimeError {
  match ctx.get_global_value(kp_key_state_key(handle_id, canonical_key_id)) {
    Some(@driver.SqlValue::Text(raw)) => kp_parse_key_state(raw)
    _ => None
  }
}

///|
async fn kp_write_key_state(
  ctx : @runtime.ComputationContext,
  handle_id : String,
  canonical_key_id : String,
  key_properties : Array[String],
  state : KpKeyContributorsState?,
) -> Unit raise @runtime.RuntimeError {
  let val = match state {
    None => @driver.SqlValue::Null
    Some(st) =>
      if st.contributors.length() == 0 {
        @driver.SqlValue::Null
      } else {
        @driver.SqlValue::Text(kp_serialize_key_state(key_properties, st))
      }
  }
  set_internal_state_in_tx(
    ctx,
    kp_key_state_key(handle_id, canonical_key_id),
    val,
  )
}

///|
fn kp_normalize_value_for_column(
  handle_id : String,
  val : @driver.SqlValue,
  col_opt : @storage.ColumnMapping?,
) -> @driver.SqlValue raise @runtime.RuntimeError {
  match (val, col_opt) {
    (@driver.SqlValue::Null, _) => @driver.SqlValue::Null
    (_, Some(col)) =>
      match col.logical_kind {
        @storage.ColumnLogicalKind::Decimal(precision~, scale~) =>
          match val {
            @driver.SqlValue::Decimal(d) =>
              encode_decimal_output(handle_id, d, precision, scale)
            @driver.SqlValue::Int(i) => {
              let dec = @core.DecimalValue::from_int64(i) catch {
                err =>
                  raise @runtime.RuntimeError::ComputationFailed(
                    computation=handle_id,
                    message="invalid KeyedProjection integer decimal value: " +
                      decimal_error_message(err),
                  )
              }
              encode_decimal_output(handle_id, dec, precision, scale)
            }
            @driver.SqlValue::Float(f) => {
              let parsed = @core.DecimalValue::from_string(
                sanitize_double(f).to_string(),
              ) catch {
                err =>
                  raise @runtime.RuntimeError::ComputationFailed(
                    computation=handle_id,
                    message="invalid KeyedProjection decimal value: " +
                      decimal_error_message(err),
                  )
              }
              encode_decimal_output(handle_id, parsed, precision, scale)
            }
            @driver.SqlValue::Text(s) => {
              let parsed = @core.DecimalValue::from_string(s) catch {
                err =>
                  raise @runtime.RuntimeError::ComputationFailed(
                    computation=handle_id,
                    message="invalid KeyedProjection decimal string '" +
                      s +
                      "': " +
                      decimal_error_message(err),
                  )
              }
              encode_decimal_output(handle_id, parsed, precision, scale)
            }
            _ => val
          }
        @storage.ColumnLogicalKind::Float =>
          match val {
            @driver.SqlValue::Int(i) => @driver.SqlValue::Float(i.to_double())
            @driver.SqlValue::Float(f) =>
              @driver.SqlValue::Float(sanitize_double(f))
            _ => val
          }
        _ => val
      }
    (_, None) =>
      match val {
        @driver.SqlValue::Float(f) =>
          @driver.SqlValue::Float(sanitize_double(f))
        _ => val
      }
  }
}

///|
fn kp_build_key_match_exp(
  key_properties : Array[String],
  key_fields : Map[String, @driver.SqlValue],
) -> @storage.MatchExp {
  let mut expr = @storage.MatchExp::All
  for i = 0; i < key_properties.length(); i = i + 1 {
    let kp = key_properties[i]
    let kv = key_fields.get(kp).unwrap_or(@driver.SqlValue::Null)
    let atom = @storage.MatchExp::Eq(kp, kv)
    expr = if i == 0 { atom } else { @storage.MatchExp::And(expr, atom) }
  }
  expr
}

///|
fn KeyedProjectionHandle::require_callback(
  self : KeyedProjectionHandle,
) -> KeyedProjectionFn raise @runtime.RuntimeError {
  match self.callbacks {
    Some(cbs) =>
      match cbs.get_keyed_projection(self.spec.callback_name) {
        Some(f) => f
        None =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=self.handle_id,
            message="unregistered KeyedProjection callback: " +
              self.spec.callback_name,
          )
      }
    None =>
      raise @runtime.RuntimeError::ComputationFailed(
        computation=self.handle_id,
        message="unregistered KeyedProjection callback: " +
          self.spec.callback_name,
      )
  }
}

///|
fn KeyedProjectionHandle::source_index_by_alias(
  self : KeyedProjectionHandle,
  alias_name : String,
) -> Int32 {
  for i = 0; i < self.spec.sources.length(); i = i + 1 {
    if self.spec.sources[i].alias_name == alias_name {
      return i
    }
  }
  -1
}

///|
fn KeyedProjectionHandle::find_source_by_alias(
  self : KeyedProjectionHandle,
  alias_name : String,
) -> @core.KeyedProjectionSourceSpec? {
  for src in self.spec.sources {
    if src.alias_name == alias_name {
      return Some(src)
    }
  }
  None
}

///|
/// Deterministic precedence comparison for contributor tokens matching `compute_full`
/// iteration order (`sources` declaration order, then `source_id ASC`, last writer wins).
/// Returns > 0 when `a` has strictly higher precedence than `b`.
fn KeyedProjectionHandle::compare_contributor_precedence(
  self : KeyedProjectionHandle,
  a : String,
  b : String,
) -> Int32 {
  match (kp_split_source_token(a), kp_split_source_token(b)) {
    (Some((alias_a, id_a)), Some((alias_b, id_b))) => {
      let idx_a = self.source_index_by_alias(alias_a)
      let idx_b = self.source_index_by_alias(alias_b)
      if idx_a != idx_b {
        idx_a - idx_b
      } else {
        id_a.lexical_compare(id_b)
      }
    }
    _ => a.lexical_compare(b)
  }
}

///|
fn KeyedProjectionHandle::highest_precedence_token(
  self : KeyedProjectionHandle,
  tokens : Array[String],
) -> String? {
  if tokens.length() == 0 {
    return None
  }
  let mut best = tokens[0]
  for i = 1; i < tokens.length(); i = i + 1 {
    if self.compare_contributor_precedence(tokens[i], best) > 0 {
      best = tokens[i]
    }
  }
  Some(best)
}

///|
fn KeyedProjectionHandle::sort_tokens_desc(
  self : KeyedProjectionHandle,
  tokens : Array[String],
) -> Array[String] {
  let out : Array[String] = []
  for t in tokens {
    push_unique_str(out, t)
  }
  out.sort_by(fn(a, b) { -self.compare_contributor_precedence(a, b) })
  out
}

///|
fn kp_entity_column_mapping(
  tm : @storage.EntityToTableMap,
  target_entity : String,
  prop_name : String,
) -> @storage.ColumnMapping? {
  let base = tm.resolve_base_entity_name(target_entity)
  match tm.get_entity(base) {
    Some(em) => em.column_by_property.get(prop_name)
    None => None
  }
}

///|
fn kp_entity_default_value(
  tm : @storage.EntityToTableMap,
  target_entity : String,
  prop_name : String,
) -> @driver.SqlValue? {
  match tm.get_merged_entity_input(target_entity) {
    Some(inp) =>
      match inp.default_values.get(prop_name) {
        Some(v) => Some(v)
        None => None
      }
    None =>
      match kp_entity_column_mapping(tm, target_entity, prop_name) {
        Some(col) => col.default_value
        None => None
      }
  }
}

///|
fn kp_relation_column_mapping(
  tm : @storage.EntityToTableMap,
  target_relation : String,
  prop_name : String,
) -> @storage.ColumnMapping? {
  let base = tm.resolve_base_relation_name(target_relation)
  match tm.get_relation(base) {
    Some(rm) => rm.column_by_property.get(prop_name)
    None => None
  }
}

///|
fn KeyedProjectionHandle::extract_entity_entry(
  self : KeyedProjectionHandle,
  tm : @storage.EntityToTableMap,
  target_entity : String,
  fields : Map[String, @driver.SqlValue],
) -> KpEntityEntry raise @runtime.RuntimeError {
  let key_fields : Map[String, @driver.SqlValue] = Map([])
  for kp in self.spec.key_properties {
    let raw_opt = match fields.get(kp) {
      Some(v) => Some(v)
      None => kp_entity_default_value(tm, target_entity, kp)
    }
    let raw = match raw_opt {
      Some(@driver.SqlValue::Null) | None =>
        raise @runtime.RuntimeError::ComputationFailed(
          computation=self.handle_id,
          message="KeyedProjection targeting Entity '" +
            target_entity +
            "' produced output missing non-null natural key property '" +
            kp +
            "'",
        )
      Some(v) => v
    }
    let col_opt = kp_entity_column_mapping(tm, target_entity, kp)
    let norm = kp_normalize_value_for_column(self.handle_id, raw, col_opt)
    key_fields.set(kp, norm)
  }
  let norm_fields : Map[String, @driver.SqlValue] = Map([])
  fields.each(fn(k, v) { norm_fields.set(k, v) })
  // Ensure normalized key values are written back cleanly (e.g. Decimal scale).
  for kp in self.spec.key_properties {
    match key_fields.get(kp) {
      Some(v) => norm_fields.set(kp, v)
      None => ()
    }
  }
  let key_id = kp_encode_canonical_key_id(self.spec.key_properties, key_fields)
  { key: { key_id, key_fields, }, fields: norm_fields, }
}

///|
fn KeyedProjectionHandle::extract_entity_key_from_record(
  self : KeyedProjectionHandle,
  tm : @storage.EntityToTableMap,
  target_entity : String,
  rec : @storage.Record,
) -> KpNormalizedKey? raise @runtime.RuntimeError {
  let key_fields : Map[String, @driver.SqlValue] = Map([])
  for kp in self.spec.key_properties {
    match rec.get(kp) {
      None | Some(@driver.SqlValue::Null) => return None
      Some(v) => {
        let col_opt = kp_entity_column_mapping(tm, target_entity, kp)
        let norm = kp_normalize_value_for_column(self.handle_id, v, col_opt)
        key_fields.set(kp, norm)
      }
    }
  }
  let key_id = kp_encode_canonical_key_id(self.spec.key_properties, key_fields)
  Some({ key_id, key_fields, })
}

///|
fn kp_is_symmetric_self_relation(
  tm : @storage.EntityToTableMap,
  target_relation : String,
) -> Bool {
  let base = tm.resolve_base_relation_name(target_relation)
  match tm.get_relation(base) {
    Some(rm) => rm.is_symmetric && rm.source_entity == rm.target_entity
    None => false
  }
}

///|
fn kp_is_rel_source_key(kp : String) -> Bool {
  kp == "source" || kp == "source_id"
}

///|
fn kp_is_rel_target_key(kp : String) -> Bool {
  kp == "target" || kp == "target_id"
}

///|
fn kp_has_both_rel_endpoint_keys(key_properties : Array[String]) -> Bool {
  let mut has_s = false
  let mut has_t = false
  for kp in key_properties {
    if kp_is_rel_source_key(kp) {
      has_s = true
    } else if kp_is_rel_target_key(kp) {
      has_t = true
    }
  }
  has_s && has_t
}

///|
fn kp_key_fields_rel_source_id(
  key_fields : Map[String, @driver.SqlValue],
) -> String? {
  match key_fields.get("source") {
    Some(@driver.SqlValue::Text(s)) if s.length() > 0 => Some(s)
    _ =>
      match key_fields.get("source_id") {
        Some(@driver.SqlValue::Text(s)) if s.length() > 0 => Some(s)
        _ => None
      }
  }
}

///|
fn kp_key_fields_rel_target_id(
  key_fields : Map[String, @driver.SqlValue],
) -> String? {
  match key_fields.get("target") {
    Some(@driver.SqlValue::Text(t)) if t.length() > 0 => Some(t)
    _ =>
      match key_fields.get("target_id") {
        Some(@driver.SqlValue::Text(t)) if t.length() > 0 => Some(t)
        _ => None
      }
  }
}

///|
fn kp_rel_column_for_key_prop(
  rm : @storage.RelationMapping,
  kp : String,
) -> @storage.ColumnMapping? {
  if kp_is_rel_source_key(kp) {
    rm.column_by_property.get("source_id")
  } else if kp_is_rel_target_key(kp) {
    rm.column_by_property.get("target_id")
  } else {
    rm.column_by_property.get(kp)
  }
}

///|
fn KeyedProjectionHandle::extract_relation_entry(
  self : KeyedProjectionHandle,
  tm : @storage.EntityToTableMap,
  target_relation : String,
  source_id : String,
  target_id : String,
  properties : Map[String, @driver.SqlValue],
) -> KpRelationEntry raise @runtime.RuntimeError {
  let is_sym = kp_is_symmetric_self_relation(tm, target_relation)
  let has_both_ep_keys = kp_has_both_rel_endpoint_keys(self.spec.key_properties)
  let (canon_s, canon_t) = if is_sym &&
    has_both_ep_keys &&
    source_id.lexical_compare(target_id) > 0 {
    (target_id, source_id)
  } else {
    (source_id, target_id)
  }
  let key_fields : Map[String, @driver.SqlValue] = Map([])
  for kp in self.spec.key_properties {
    if kp_is_rel_source_key(kp) {
      if canon_s.length() == 0 {
        raise @runtime.RuntimeError::ComputationFailed(
          computation=self.handle_id,
          message="KeyedProjection targeting Relation '" +
            target_relation +
            "' produced empty source_id",
        )
      }
      key_fields.set(kp, @driver.SqlValue::Text(canon_s))
    } else if kp_is_rel_target_key(kp) {
      if canon_t.length() == 0 {
        raise @runtime.RuntimeError::ComputationFailed(
          computation=self.handle_id,
          message="KeyedProjection targeting Relation '" +
            target_relation +
            "' produced empty target_id",
        )
      }
      key_fields.set(kp, @driver.SqlValue::Text(canon_t))
    } else {
      let col_opt = kp_relation_column_mapping(tm, target_relation, kp)
      let raw_opt = match properties.get(kp) {
        Some(v) => Some(v)
        None =>
          match col_opt {
            Some(c) => c.default_value
            None => None
          }
      }
      let raw = match raw_opt {
        Some(@driver.SqlValue::Null) | None =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=self.handle_id,
            message="KeyedProjection targeting Relation '" +
              target_relation +
              "' produced output missing non-null natural key property '" +
              kp +
              "'",
          )
        Some(v) => v
      }
      let norm = kp_normalize_value_for_column(self.handle_id, raw, col_opt)
      key_fields.set(kp, norm)
    }
  }
  let norm_props : Map[String, @driver.SqlValue] = Map([])
  properties.each(fn(k, v) { norm_props.set(k, v) })
  for kp in self.spec.key_properties {
    if !kp_is_rel_source_key(kp) && !kp_is_rel_target_key(kp) {
      match key_fields.get(kp) {
        Some(v) => norm_props.set(kp, v)
        None => ()
      }
    }
  }
  let key_id = kp_encode_canonical_key_id(self.spec.key_properties, key_fields)
  {
    key: { key_id, key_fields, },
    source_id,
    target_id,
    properties: norm_props,
  }
}

///|
fn KeyedProjectionHandle::extract_relation_key_from_record(
  self : KeyedProjectionHandle,
  tm : @storage.EntityToTableMap,
  target_relation : String,
  rec : @storage.Record,
) -> KpNormalizedKey? raise @runtime.RuntimeError {
  let is_sym = kp_is_symmetric_self_relation(tm, target_relation)
  let has_both_ep_keys = kp_has_both_rel_endpoint_keys(self.spec.key_properties)
  let raw_s = record_field_id(rec, "source_id").unwrap_or("")
  let raw_t = record_field_id(rec, "target_id").unwrap_or("")
  let (canon_s, canon_t) = if is_sym &&
    has_both_ep_keys &&
    raw_s.lexical_compare(raw_t) > 0 {
    (raw_t, raw_s)
  } else {
    (raw_s, raw_t)
  }
  let key_fields : Map[String, @driver.SqlValue] = Map([])
  for kp in self.spec.key_properties {
    if kp_is_rel_source_key(kp) {
      if canon_s.length() == 0 {
        return None
      }
      key_fields.set(kp, @driver.SqlValue::Text(canon_s))
    } else if kp_is_rel_target_key(kp) {
      if canon_t.length() == 0 {
        return None
      }
      key_fields.set(kp, @driver.SqlValue::Text(canon_t))
    } else {
      match rec.get(kp) {
        None | Some(@driver.SqlValue::Null) => return None
        Some(v) => {
          let col_opt = kp_relation_column_mapping(tm, target_relation, kp)
          let norm = kp_normalize_value_for_column(self.handle_id, v, col_opt)
          key_fields.set(kp, norm)
        }
      }
    }
  }
  let key_id = kp_encode_canonical_key_id(self.spec.key_properties, key_fields)
  Some({ key_id, key_fields, })
}

///|
fn KeyedProjectionHandle::normalize_entity_outputs(
  self : KeyedProjectionHandle,
  tm : @storage.EntityToTableMap,
  target_entity : String,
  outputs : Array[TransformRowOutput],
) -> Map[String, KpEntityEntry] raise @runtime.RuntimeError {
  let by_key : Map[String, KpEntityEntry] = Map([])
  for item in outputs {
    match item {
      TransformRowOutput::EntityRow(fields) => {
        let entry = self.extract_entity_entry(tm, target_entity, fields)
        by_key.set(entry.key.key_id, entry)
      }
      TransformRowOutput::RelationLink(..) =>
        raise @runtime.RuntimeError::ComputationFailed(
          computation=self.handle_id,
          message="KeyedProjection targeting Entity '" +
            target_entity +
            "' received RelationLink output",
        )
    }
  }
  by_key
}

///|
fn KeyedProjectionHandle::normalize_relation_outputs(
  self : KeyedProjectionHandle,
  tm : @storage.EntityToTableMap,
  target_relation : String,
  outputs : Array[TransformRowOutput],
) -> Map[String, KpRelationEntry] raise @runtime.RuntimeError {
  let by_key : Map[String, KpRelationEntry] = Map([])
  for item in outputs {
    match item {
      TransformRowOutput::RelationLink(source_id~, target_id~, properties~) => {
        let entry = self.extract_relation_entry(
          tm, target_relation, source_id, target_id, properties,
        )
        by_key.set(entry.key.key_id, entry)
      }
      TransformRowOutput::EntityRow(_) =>
        raise @runtime.RuntimeError::ComputationFailed(
          computation=self.handle_id,
          message="KeyedProjection targeting Relation '" +
            target_relation +
            "' received EntityRow output",
        )
    }
  }
  by_key
}

///|
/// Loads a single driving source record by `source_id` and validates it against
/// `src.match_exp` with exact SQL 3VL fidelity (pushing compilable predicates into
/// the PK point lookup and falling back to 3VL precomputation only for JSON/ordered-Null).
async fn kp_load_single_matching_source_record(
  ctx : @runtime.ComputationContext,
  src : @core.KeyedProjectionSourceSpec,
  source_id : String,
) -> @storage.Record? raise @runtime.RuntimeError {
  let tm = ctx.storage.table_map
  if tm.is_relation_or_relation_view(src.record_name) {
    let link = match ctx.find_relation_by_id(src.record_name, source_id) {
      Some(l) => l
      None => return None
    }
    let all_paths : Array[String] = []
    for aq in src.attribute_query {
      push_unique_str(all_paths, aq)
    }
    match src.match_exp {
      Some(expr) =>
        for rk in expr.referenced_keys() {
          push_unique_str(all_paths, rk)
        }
      None => ()
    }
    let hydrated = hydrate_relation_records_in_tx(
      ctx,
      src.record_name,
      [link],
      all_paths,
    )
    if hydrated.length() == 0 {
      return None
    }
    let hlink = hydrated[0]
    match src.match_exp {
      None => Some(hlink)
      Some(expr) => {
        let (source_entity, target_entity) = resolve_relation_logical_endpoints(
          tm,
          src.record_name,
        )
        let sid = record_field_id(hlink, "source_id").unwrap_or("")
        let tid = record_field_id(hlink, "target_id").unwrap_or("")
        let src_ids = if sid.length() > 0 { [sid] } else { [] }
        let tgt_ids = if tid.length() > 0 { [tid] } else { [] }
        let pre = precompute_unbound_relation_nested_atoms(
          ctx, source_entity, src_ids, target_entity, tgt_ids, expr,
        )
        let wrapped = wrap_link_record_prefixes(hlink)
        let mut atom_idx : Int32 = 0
        let matched = eval_bool_exp_with_atom_eval(expr, fn(atom) {
          let cur = atom_idx
          atom_idx = atom_idx + 1
          if cur < pre.length() {
            match pre[cur] {
              Some((side, sets)) => {
                let ep_id = if side == "source" { sid } else { tid }
                return lookup_precomputed_atom_tri(sets, ep_id)
              }
              None => ()
            }
          }
          eval_match_op_tri(
            extract_field_from_record(wrapped, atom.key),
            atom.op,
          )
        })
        if matched {
          Some(hlink)
        } else {
          None
        }
      }
    }
  } else {
    let q = build_entity_attribute_query(
      tm,
      src.record_name,
      src.attribute_query,
    )
    match src.match_exp {
      None =>
        ctx.find_one(
          src.record_name,
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(source_id)),
          query=q,
        )
      Some(expr) =>
        if bool_exp_all_atoms_sql_compilable(tm, src.record_name, expr) {
          let combined = @storage.MatchExp::And(
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(source_id)),
            @storage.bool_exp_to_match_exp(expr),
          )
          ctx.find_one(src.record_name, combined, query=q)
        } else {
          let rec = match
            ctx.find_one(
              src.record_name,
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(source_id)),
              query=q,
            ) {
            Some(r) => r
            None => return None
          }
          let pre = precompute_entity_atoms(
            ctx,
            src.record_name,
            [source_id],
            expr,
          )
          let mut atom_idx : Int32 = 0
          let matched = eval_bool_exp_with_atom_eval(expr, fn(atom) {
            let cur = atom_idx
            atom_idx = atom_idx + 1
            if cur < pre.length() {
              match pre[cur] {
                Some(sets) =>
                  return lookup_precomputed_atom_tri(sets, source_id)
                None => ()
              }
            }
            eval_match_op_tri(extract_field_from_record(rec, atom.key), atom.op)
          })
          if matched {
            Some(rec)
          } else {
            None
          }
        }
    }
  }
}

///|
async fn kp_load_all_matching_source_records(
  ctx : @runtime.ComputationContext,
  src : @core.KeyedProjectionSourceSpec,
) -> Array[@storage.Record] raise @runtime.RuntimeError {
  let rows = if ctx.storage.table_map.is_relation_or_relation_view(
      src.record_name,
    ) {
    filter_relation_records_in_tx(
      ctx,
      src.record_name,
      src.attribute_query,
      src.match_exp,
    )
  } else {
    filter_entity_records_in_tx(
      ctx,
      src.record_name,
      src.attribute_query,
      src.match_exp,
    )
  }
  rows.sort_by(fn(a, b) {
    canonical_link_id(a, "").lexical_compare(canonical_link_id(b, ""))
  })
  rows
}

///|
async fn KeyedProjectionHandle::resolve_deps_lazy(
  self : KeyedProjectionHandle,
  ctx : @runtime.ComputationContext,
  cache : Ref[ResolvedDataDeps?],
) -> ResolvedDataDeps raise @runtime.RuntimeError {
  match cache.val {
    Some(d) => d
    None => {
      let resolved = if self.spec.data_deps.length() == 0 {
        ResolvedDataDeps::empty()
      } else {
        resolve_data_deps_in_tx(
          ctx,
          self.target_scope,
          None,
          self.spec.data_deps,
          [],
          None,
        )
      }
      cache.val = Some(resolved)
      resolved
    }
  }
}

///|
/// Updates an already-locked (`FOR UPDATE`) entity row in place ONLY for fields
/// whose normalized values differ from `existing`, strictly preserving primary key `id`.
async fn KeyedProjectionHandle::update_locked_entity_if_changed(
  self : KeyedProjectionHandle,
  ctx : @runtime.ComputationContext,
  target_entity : String,
  existing : @storage.Record,
  fields : Map[String, @driver.SqlValue],
  emitted : Array[@storage.RecordMutationEvent],
) -> @storage.Record raise @runtime.RuntimeError {
  let tm = ctx.storage.table_map
  let existing_id = match existing.id() {
    Some(id) if id.length() > 0 => id
    _ =>
      raise @runtime.RuntimeError::ComputationFailed(
        computation=self.handle_id,
        message="KeyedProjection existing record missing id on entity '" +
          target_entity +
          "'",
      )
  }
  let base_name = tm.resolve_base_entity_name(target_entity)
  let has_disc = match tm.get_entity(base_name) {
    Some(em) => em.has_discriminator
    None => false
  }
  let patch : Map[String, @driver.SqlValue] = Map([])
  let field_keys : Array[String] = []
  fields.each(fn(k, _v) { field_keys.push(k) })
  for k in field_keys {
    if k == "id" || (has_disc && k == "__merged_type__") {
      continue
    }
    match fields.get(k) {
      Some(raw_v) => {
        let col_opt = kp_entity_column_mapping(tm, target_entity, k)
        let norm_new = kp_normalize_value_for_column(
          self.handle_id,
          raw_v,
          col_opt,
        )
        let cur_raw = existing.get(k).unwrap_or(@driver.SqlValue::Null)
        let norm_old = kp_normalize_value_for_column(
          self.handle_id,
          cur_raw,
          col_opt,
        )
        if !sql_value_exact_eq(norm_old, norm_new) {
          patch.set(k, norm_new)
        }
      }
      None => ()
    }
  }
  if patch.length() == 0 {
    return existing
  }
  let updated = ctx.storage.update_in_tx(
    ctx.tx,
    target_entity,
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(existing_id)),
    patch,
    emitted,
    old_record_policy=@storage.UpdateOldRecordPolicy::FullSnapshot,
  ) catch {
    err => raise @runtime.RuntimeError::Storage(err)
  }
  if updated.length() > 0 {
    updated[0]
  } else {
    existing
  }
}

///|
/// Entity upsert with bounded immediate retry (`<= 4`) for PG `READ COMMITTED`
/// concurrent-delete `StorageError::InvalidRecord` races and escalation to
/// `RuntimeError::RetryableWriteConflict` (`D-05`, `R-06`).
async fn KeyedProjectionHandle::upsert_entity_with_retry(
  self : KeyedProjectionHandle,
  ctx : @runtime.ComputationContext,
  target_entity : String,
  fields : Map[String, @driver.SqlValue],
  emitted : Array[@storage.RecordMutationEvent],
) -> @storage.UpsertOutcome raise @runtime.RuntimeError {
  kp_run_with_upsert_race_retry(async fn() raise @storage.StorageError {
    ctx.storage.upsert_by_key_in_tx(
      ctx.tx,
      target_entity,
      self.spec.key_properties,
      fields,
      emitted,
    )
  })
}

///|
/// Verifies remaining contributor tokens in descending precedence order for an
/// Entity target until the highest-precedence live contributor still producing
/// `target_key_id` is found (pruning any stale/deleted tokens along the way).
async fn KeyedProjectionHandle::resolve_surviving_entity_winner(
  self : KeyedProjectionHandle,
  ctx : @runtime.ComputationContext,
  target_entity : String,
  target_key_id : String,
  candidates : Array[String],
  current_override : (String, KpEntityEntry)?,
  deps_cache : Ref[ResolvedDataDeps?],
) -> (Array[String], KpEntityEntry?) raise @runtime.RuntimeError {
  let ordered = self.sort_tokens_desc(candidates)
  let cb = self.require_callback()
  let tm = ctx.storage.table_map
  for i = 0; i < ordered.length(); i = i + 1 {
    let tok = ordered[i]
    match current_override {
      Some((cur_tok, cur_entry)) if cur_tok == tok => {
        let remaining : Array[String] = []
        for j = i; j < ordered.length(); j = j + 1 {
          remaining.push(ordered[j])
        }
        return (remaining, Some(cur_entry))
      }
      _ => ()
    }
    match kp_split_source_token(tok) {
      None => continue
      Some((alias_name, sid)) =>
        match self.find_source_by_alias(alias_name) {
          None => continue
          Some(src) =>
            match kp_load_single_matching_source_record(ctx, src, sid) {
              None => continue
              Some(src_rec) => {
                let deps = self.resolve_deps_lazy(ctx, deps_cache)
                let outs = cb(ctx, src.alias_name, src_rec, deps)
                let by_key = self.normalize_entity_outputs(
                  tm, target_entity, outs,
                )
                match by_key.get(target_key_id) {
                  Some(entry) => {
                    let remaining : Array[String] = []
                    for j = i; j < ordered.length(); j = j + 1 {
                      remaining.push(ordered[j])
                    }
                    return (remaining, Some(entry))
                  }
                  None => continue
                }
              }
            }
        }
    }
  }
  ([], None)
}

///|
/// Reconciles a single Entity target natural key during incremental upsert for `cur_token`.
async fn KeyedProjectionHandle::upsert_entity_key_for_source(
  self : KeyedProjectionHandle,
  ctx : @runtime.ComputationContext,
  target_entity : String,
  cur_token : String,
  entry : KpEntityEntry,
  deps_cache : Ref[ResolvedDataDeps?],
  emitted : Array[@storage.RecordMutationEvent],
) -> Unit raise @runtime.RuntimeError {
  let key_id = entry.key.key_id
  let key_match = kp_build_key_match_exp(
    self.spec.key_properties,
    entry.key.key_fields,
  )
  let existing_opt = ctx.storage.find_one_in_tx(
    ctx.tx,
    target_entity,
    key_match,
    lock_mode=Some(@storage.RowLockMode::ForUpdate),
  ) catch {
    err => raise @runtime.RuntimeError::Storage(err)
  }
  match existing_opt {
    Some(existing) => {
      // Holding FOR UPDATE lock on existing row; read contributor set inside critical section.
      let contributors : Array[String] = match
        kp_read_key_state(ctx, self.handle_id, key_id) {
        Some(st) => st.contributors.copy()
        None => []
      }
      push_unique_str(contributors, cur_token)
      let best = self.highest_precedence_token(contributors)
      match best {
        Some(b) if b == cur_token => {
          let _ = self.update_locked_entity_if_changed(
            ctx,
            target_entity,
            existing,
            entry.fields,
            emitted,
          )
          kp_write_key_state(
            ctx,
            self.handle_id,
            key_id,
            self.spec.key_properties,
            Some({
              contributors,
              key_fields: entry.key.key_fields,
              link_id: None,
            }),
          )
        }
        _ => {
          let (surviving, winner_opt) = self.resolve_surviving_entity_winner(
            ctx,
            target_entity,
            key_id,
            contributors,
            Some((cur_token, entry)),
            deps_cache,
          )
          match winner_opt {
            Some(win_entry) => {
              let _ = self.update_locked_entity_if_changed(
                ctx,
                target_entity,
                existing,
                win_entry.fields,
                emitted,
              )
            }
            None => ()
          }
          kp_write_key_state(
            ctx,
            self.handle_id,
            key_id,
            self.spec.key_properties,
            Some({
              contributors: surviving,
              key_fields: entry.key.key_fields,
              link_id: None,
            }),
          )
        }
      }
    }
    None => {
      // New key (or concurrent insert race): converge atomically via upsert_by_key_in_tx.
      let outcome = self.upsert_entity_with_retry(
        ctx,
        target_entity,
        entry.fields,
        emitted,
      )
      let locked_rec = match outcome {
        @storage.UpsertOutcome::Inserted(r)
        | @storage.UpsertOutcome::Updated(r)
        | @storage.UpsertOutcome::Unchanged(r) => r
      }
      let contributors : Array[String] = match
        kp_read_key_state(ctx, self.handle_id, key_id) {
        Some(st) => st.contributors.copy()
        None => []
      }
      push_unique_str(contributors, cur_token)
      let best = self.highest_precedence_token(contributors)
      match best {
        Some(b) if b != cur_token => {
          // Concurrent higher-precedence contributor inserted first; reconcile deterministically.
          let (surviving, winner_opt) = self.resolve_surviving_entity_winner(
            ctx,
            target_entity,
            key_id,
            contributors,
            Some((cur_token, entry)),
            deps_cache,
          )
          match winner_opt {
            Some(win_entry) => {
              let _ = self.update_locked_entity_if_changed(
                ctx,
                target_entity,
                locked_rec,
                win_entry.fields,
                emitted,
              )
            }
            None => ()
          }
          kp_write_key_state(
            ctx,
            self.handle_id,
            key_id,
            self.spec.key_properties,
            Some({
              contributors: surviving,
              key_fields: entry.key.key_fields,
              link_id: None,
            }),
          )
        }
        _ =>
          kp_write_key_state(
            ctx,
            self.handle_id,
            key_id,
            self.spec.key_properties,
            Some({
              contributors,
              key_fields: entry.key.key_fields,
              link_id: None,
            }),
          )
      }
    }
  }
}

///|
/// Multiplicity-safe withdrawal of `old_key` for `cur_token` on an Entity target.
async fn KeyedProjectionHandle::withdraw_entity_key_for_source(
  self : KeyedProjectionHandle,
  ctx : @runtime.ComputationContext,
  target_entity : String,
  cur_token : String,
  old_key : KpNormalizedKey,
  deps_cache : Ref[ResolvedDataDeps?],
  emitted : Array[@storage.RecordMutationEvent],
) -> Unit raise @runtime.RuntimeError {
  let key_id = old_key.key_id
  let key_match = kp_build_key_match_exp(
    self.spec.key_properties,
    old_key.key_fields,
  )
  // Step 1: Lock target derived row (FOR UPDATE on PG) to serialize with concurrent Upserts.
  let existing_opt = ctx.storage.find_one_in_tx(
    ctx.tx,
    target_entity,
    key_match,
    lock_mode=Some(@storage.RowLockMode::ForUpdate),
  ) catch {
    err => raise @runtime.RuntimeError::Storage(err)
  }
  // Step 2: Read contributors and remove `cur_token`.
  let remaining : Array[String] = []
  match kp_read_key_state(ctx, self.handle_id, key_id) {
    Some(st) =>
      for c in st.contributors {
        if c != cur_token {
          push_unique_str(remaining, c)
        }
      }
    None => ()
  }
  // Step 3: Multiplicity check against live surviving sources.
  let (surviving, winner_opt) = self.resolve_surviving_entity_winner(
    ctx,
    target_entity,
    key_id,
    remaining,
    None,
    deps_cache,
  )
  match winner_opt {
    Some(win_entry) => {
      // Multiplicity > 0: NEVER delete! Refresh in place preserving PK `id`.
      match existing_opt {
        Some(existing) => {
          let _ = self.update_locked_entity_if_changed(
            ctx,
            target_entity,
            existing,
            win_entry.fields,
            emitted,
          )
        }
        None => {
          let _ = self.upsert_entity_with_retry(
            ctx,
            target_entity,
            win_entry.fields,
            emitted,
          )
        }
      }
      kp_write_key_state(
        ctx,
        self.handle_id,
        key_id,
        self.spec.key_properties,
        Some({
          contributors: surviving,
          key_fields: old_key.key_fields,
          link_id: None,
        }),
      )
    }
    None => {
      // Verified multiplicity == 0: safe to DELETE derived row and clear key state.
      match existing_opt {
        Some(existing) =>
          match existing.id() {
            Some(eid) if eid.length() > 0 => {
              let _ = ctx.storage.delete_in_tx(
                ctx.tx,
                target_entity,
                @storage.MatchExp::Eq("id", @driver.SqlValue::Text(eid)),
                emitted,
              ) catch {
                err => raise @runtime.RuntimeError::Storage(err)
              }
            }
            _ => ()
          }
        None => ()
      }
      kp_write_key_state(
        ctx,
        self.handle_id,
        key_id,
        self.spec.key_properties,
        None,
      )
    }
  }
}

///|
fn kp_relation_record_matches_key(
  tm : @storage.EntityToTableMap,
  target_relation : String,
  key_properties : Array[String],
  key_fields : Map[String, @driver.SqlValue],
  rec : @storage.Record,
  handle_id : String,
) -> Bool raise @runtime.RuntimeError {
  let is_sym = kp_is_symmetric_self_relation(tm, target_relation)
  let has_both_ep = kp_has_both_rel_endpoint_keys(key_properties)
  if is_sym && has_both_ep {
    let ks = match kp_key_fields_rel_source_id(key_fields) {
      Some(s) => s
      None => return false
    }
    let kt = match kp_key_fields_rel_target_id(key_fields) {
      Some(t) => t
      None => return false
    }
    let rs = record_field_id(rec, "source_id").unwrap_or("")
    let rt = record_field_id(rec, "target_id").unwrap_or("")
    if !relation_endpoints_match(ks, kt, rs, rt, true) {
      return false
    }
  }
  for kp in key_properties {
    if is_sym &&
      has_both_ep &&
      (kp_is_rel_source_key(kp) || kp_is_rel_target_key(kp)) {
      continue
    }
    let expected = match key_fields.get(kp) {
      Some(v) => v
      None => return false
    }
    let actual_opt = if kp_is_rel_source_key(kp) {
      match record_field_id(rec, "source_id") {
        Some(s) => Some(@driver.SqlValue::Text(s))
        None => None
      }
    } else if kp_is_rel_target_key(kp) {
      match record_field_id(rec, "target_id") {
        Some(s) => Some(@driver.SqlValue::Text(s))
        None => None
      }
    } else {
      rec.get(kp)
    }
    match actual_opt {
      None => return false
      Some(actual) => {
        let col_opt = kp_relation_column_mapping(tm, target_relation, kp)
        let norm_actual = kp_normalize_value_for_column(
          handle_id, actual, col_opt,
        )
        if !sql_value_exact_eq(norm_actual, expected) {
          return false
        }
      }
    }
  }
  true
}

///|
/// Finds (and on PostgreSQL `JoinTable` targets, locks with `FOR UPDATE`) an existing
/// relation row matching `kp_key`.
async fn KeyedProjectionHandle::find_and_lock_relation_by_key(
  self : KeyedProjectionHandle,
  ctx : @runtime.ComputationContext,
  target_relation : String,
  kp_key : KpNormalizedKey,
  hint_link_id : String?,
) -> @storage.Record? raise @runtime.RuntimeError {
  let tm = ctx.storage.table_map
  let base_rel = tm.resolve_base_relation_name(target_relation)
  let rel_map_opt = tm.get_relation(base_rel)
  match rel_map_opt {
    Some(rm) =>
      match rm.layout {
        @storage.RelationLayout::JoinTable(table_name~, ..) => {
          // On PostgreSQL, acquire FOR UPDATE lock on the physical join-table row first.
          if ctx.storage.dialect == @driver.Dialect::Postgres {
            let is_sym = rm.is_symmetric && rm.source_entity == rm.target_entity
            let has_both_ep = kp_has_both_rel_endpoint_keys(
              self.spec.key_properties,
            )
            let dialect = ctx.storage.dialect
            let params : Array[@driver.SqlValue] = []
            let clauses : Array[String] = []
            let mut all_cols_ok = true
            if is_sym && has_both_ep {
              match
                (
                  rm.column_by_property.get("source_id"),
                  rm.column_by_property.get("target_id"),
                  kp_key_fields_rel_source_id(kp_key.key_fields),
                  kp_key_fields_rel_target_id(kp_key.key_fields),
                ) {
                (Some(sc), Some(tc), Some(sv), Some(tv)) => {
                  params.push(@driver.SqlValue::Text(sv))
                  let p1 = dialect.placeholder(params.length())
                  params.push(@driver.SqlValue::Text(tv))
                  let p2 = dialect.placeholder(params.length())
                  params.push(@driver.SqlValue::Text(tv))
                  let p3 = dialect.placeholder(params.length())
                  params.push(@driver.SqlValue::Text(sv))
                  let p4 = dialect.placeholder(params.length())
                  clauses.push(
                    "((" +
                    dialect.quote_identifier(sc.column_name) +
                    " = " +
                    p1 +
                    " AND " +
                    dialect.quote_identifier(tc.column_name) +
                    " = " +
                    p2 +
                    ") OR (" +
                    dialect.quote_identifier(sc.column_name) +
                    " = " +
                    p3 +
                    " AND " +
                    dialect.quote_identifier(tc.column_name) +
                    " = " +
                    p4 +
                    "))",
                  )
                }
                _ => all_cols_ok = false
              }
            }
            for kp in self.spec.key_properties {
              if is_sym &&
                has_both_ep &&
                (kp_is_rel_source_key(kp) || kp_is_rel_target_key(kp)) {
                continue
              }
              match
                (kp_rel_column_for_key_prop(rm, kp), kp_key.key_fields.get(kp)) {
                (Some(col), Some(v)) => {
                  params.push(v)
                  let ph = dialect.placeholder(params.length())
                  clauses.push(
                    dialect.quote_identifier(col.column_name) + " = " + ph,
                  )
                }
                _ => all_cols_ok = false
              }
            }
            match tm.get_merged_relation_input(target_relation) {
              Some(inp) =>
                match rm.column_by_property.get("__merged_type__") {
                  Some(dcol) => {
                    params.push(@driver.SqlValue::Text(inp.discriminator_value))
                    let ph = dialect.placeholder(params.length())
                    clauses.push(
                      dialect.quote_identifier(dcol.column_name) + " = " + ph,
                    )
                  }
                  None => ()
                }
              None => ()
            }
            if all_cols_ok && clauses.length() > 0 {
              let sql = "SELECT " +
                dialect.quote_identifier("id") +
                " FROM " +
                dialect.quote_identifier(table_name) +
                " WHERE " +
                clauses.join(" AND ") +
                " ORDER BY " +
                dialect.quote_identifier("id") +
                " ASC LIMIT 1 FOR UPDATE"
              let rows = ctx.tx.query(sql, params) catch {
                err => raise @runtime.RuntimeError::Driver(err)
              }
              if rows.length() == 0 {
                return None
              }
              match rows[0].get("id") {
                Some(@driver.SqlValue::Text(lid)) if lid.length() > 0 =>
                  return ctx.find_relation_by_id(target_relation, lid)
                _ => ()
              }
            }
          }
          // Fast point lookup by cached link_id if available.
          match hint_link_id {
            Some(lid) if lid.length() > 0 =>
              match ctx.find_relation_by_id(target_relation, lid) {
                Some(rec) =>
                  if kp_relation_record_matches_key(
                      tm,
                      target_relation,
                      self.spec.key_properties,
                      kp_key.key_fields,
                      rec,
                      self.handle_id,
                    ) {
                    return Some(rec)
                  }
                None => ()
              }
            _ => ()
          }
          let src_filter = kp_key_fields_rel_source_id(kp_key.key_fields)
          let tgt_filter = kp_key_fields_rel_target_id(kp_key.key_fields)
          let candidates = ctx.find_relations(
            target_relation,
            source_id=src_filter,
            target_id=tgt_filter,
          )
          for rec in candidates {
            if kp_relation_record_matches_key(
                tm,
                target_relation,
                self.spec.key_properties,
                kp_key.key_fields,
                rec,
                self.handle_id,
              ) {
              return Some(rec)
            }
          }
          None
        }
        @storage.RelationLayout::InlineForeignKey(..) => {
          let src_filter = kp_key_fields_rel_source_id(kp_key.key_fields)
          let tgt_filter = kp_key_fields_rel_target_id(kp_key.key_fields)
          let candidates = ctx.find_relations(
            target_relation,
            source_id=src_filter,
            target_id=tgt_filter,
          )
          for rec in candidates {
            if kp_relation_record_matches_key(
                tm,
                target_relation,
                self.spec.key_properties,
                kp_key.key_fields,
                rec,
                self.handle_id,
              ) {
              return Some(rec)
            }
          }
          None
        }
      }
    None => None
  }
}

///|
/// Updates an existing relation row in place strictly preserving `link_id` when
/// endpoints match, or creates a new relation row when absent.
async fn KeyedProjectionHandle::apply_relation_entry(
  self : KeyedProjectionHandle,
  ctx : @runtime.ComputationContext,
  target_relation : String,
  existing_opt : @storage.Record?,
  entry : KpRelationEntry,
  emitted : Array[@storage.RecordMutationEvent],
) -> String? raise @runtime.RuntimeError {
  let tm = ctx.storage.table_map
  let is_inline_fk = inline_fk_host_info(Some(tm), target_relation) is Some(_)
  let is_sym = kp_is_symmetric_self_relation(tm, target_relation)
  match existing_opt {
    Some(existing) => {
      if is_inline_fk {
        return None
      }
      let ex_s = record_field_id(existing, "source_id").unwrap_or("")
      let ex_t = record_field_id(existing, "target_id").unwrap_or("")
      let lid = existing.id().unwrap_or("")
      if lid.length() > 0 &&
        relation_endpoints_match(
          ex_s,
          ex_t,
          entry.source_id,
          entry.target_id,
          is_sym,
        ) {
        let diff_patch : Map[String, @driver.SqlValue] = Map([])
        let prop_keys : Array[String] = []
        entry.properties.each(fn(k, _v) { prop_keys.push(k) })
        for k in prop_keys {
          if k == "id" ||
            k == "source_id" ||
            k == "target_id" ||
            k == "__merged_type__" {
            continue
          }
          match entry.properties.get(k) {
            Some(raw_v) => {
              let col_opt = kp_relation_column_mapping(tm, target_relation, k)
              let norm_new = kp_normalize_value_for_column(
                self.handle_id,
                raw_v,
                col_opt,
              )
              let cur_raw = existing.get(k).unwrap_or(@driver.SqlValue::Null)
              let norm_old = kp_normalize_value_for_column(
                self.handle_id,
                cur_raw,
                col_opt,
              )
              if !sql_value_exact_eq(norm_old, norm_new) {
                diff_patch.set(k, norm_new)
              }
            }
            None => ()
          }
        }
        if diff_patch.length() > 0 {
          let _ = ctx.storage.update_relation_by_id_in_tx(
            ctx.tx,
            target_relation,
            lid,
            diff_patch,
            emitted,
          ) catch {
            err => raise @runtime.RuntimeError::Storage(err)
          }
        }
        return Some(lid)
      }
      // Endpoints changed for the same custom key: delete old edge and create new edge.
      if ex_s.length() > 0 && ex_t.length() > 0 {
        let _ = ctx.storage.delete_relation_in_tx(
          ctx.tx,
          target_relation,
          ex_s,
          ex_t,
          emitted,
        ) catch {
          err => raise @runtime.RuntimeError::Storage(err)
        }
      }
      let created = ctx.storage.create_relation_in_tx(
        ctx.tx,
        target_relation,
        entry.source_id,
        entry.target_id,
        emitted,
        properties=entry.properties,
      ) catch {
        err => raise @runtime.RuntimeError::Storage(err)
      }
      created.id()
    }
    None => {
      let created = ctx.storage.create_relation_in_tx(
        ctx.tx,
        target_relation,
        entry.source_id,
        entry.target_id,
        emitted,
        properties=entry.properties,
      ) catch {
        err => raise @runtime.RuntimeError::Storage(err)
      }
      if is_inline_fk {
        None
      } else {
        created.id()
      }
    }
  }
}

///|
async fn KeyedProjectionHandle::resolve_surviving_relation_winner(
  self : KeyedProjectionHandle,
  ctx : @runtime.ComputationContext,
  target_relation : String,
  target_key_id : String,
  candidates : Array[String],
  current_override : (String, KpRelationEntry)?,
  deps_cache : Ref[ResolvedDataDeps?],
) -> (Array[String], KpRelationEntry?) raise @runtime.RuntimeError {
  let ordered = self.sort_tokens_desc(candidates)
  let cb = self.require_callback()
  let tm = ctx.storage.table_map
  for i = 0; i < ordered.length(); i = i + 1 {
    let tok = ordered[i]
    match current_override {
      Some((cur_tok, cur_entry)) if cur_tok == tok => {
        let remaining : Array[String] = []
        for j = i; j < ordered.length(); j = j + 1 {
          remaining.push(ordered[j])
        }
        return (remaining, Some(cur_entry))
      }
      _ => ()
    }
    match kp_split_source_token(tok) {
      None => continue
      Some((alias_name, sid)) =>
        match self.find_source_by_alias(alias_name) {
          None => continue
          Some(src) =>
            match kp_load_single_matching_source_record(ctx, src, sid) {
              None => continue
              Some(src_rec) => {
                let deps = self.resolve_deps_lazy(ctx, deps_cache)
                let outs = cb(ctx, src.alias_name, src_rec, deps)
                let by_key = self.normalize_relation_outputs(
                  tm, target_relation, outs,
                )
                match by_key.get(target_key_id) {
                  Some(entry) => {
                    let remaining : Array[String] = []
                    for j = i; j < ordered.length(); j = j + 1 {
                      remaining.push(ordered[j])
                    }
                    return (remaining, Some(entry))
                  }
                  None => continue
                }
              }
            }
        }
    }
  }
  ([], None)
}

///|
async fn KeyedProjectionHandle::upsert_relation_key_for_source(
  self : KeyedProjectionHandle,
  ctx : @runtime.ComputationContext,
  target_relation : String,
  cur_token : String,
  entry : KpRelationEntry,
  deps_cache : Ref[ResolvedDataDeps?],
  emitted : Array[@storage.RecordMutationEvent],
) -> Unit raise @runtime.RuntimeError {
  let key_id = entry.key.key_id
  let prev_state = kp_read_key_state(ctx, self.handle_id, key_id)
  let hint_lid = match prev_state {
    Some(st) => st.link_id
    None => None
  }
  let existing_opt = self.find_and_lock_relation_by_key(
    ctx,
    target_relation,
    entry.key,
    hint_lid,
  )
  // Re-read contributors after row lock on PG.
  let contributors : Array[String] = match
    kp_read_key_state(ctx, self.handle_id, key_id) {
    Some(st) => st.contributors.copy()
    None => []
  }
  push_unique_str(contributors, cur_token)
  let best = self.highest_precedence_token(contributors)
  match best {
    Some(b) if b == cur_token => {
      let lid = self.apply_relation_entry(
        ctx, target_relation, existing_opt, entry, emitted,
      )
      kp_write_key_state(
        ctx,
        self.handle_id,
        key_id,
        self.spec.key_properties,
        Some({ contributors, key_fields: entry.key.key_fields, link_id: lid, }),
      )
    }
    _ => {
      let (surviving, winner_opt) = self.resolve_surviving_relation_winner(
        ctx,
        target_relation,
        key_id,
        contributors,
        Some((cur_token, entry)),
        deps_cache,
      )
      let lid = match winner_opt {
        Some(win_entry) =>
          self.apply_relation_entry(
            ctx, target_relation, existing_opt, win_entry, emitted,
          )
        None => hint_lid
      }
      kp_write_key_state(
        ctx,
        self.handle_id,
        key_id,
        self.spec.key_properties,
        Some({
          contributors: surviving,
          key_fields: entry.key.key_fields,
          link_id: lid,
        }),
      )
    }
  }
}

///|
async fn KeyedProjectionHandle::withdraw_relation_key_for_source(
  self : KeyedProjectionHandle,
  ctx : @runtime.ComputationContext,
  target_relation : String,
  cur_token : String,
  old_key : KpNormalizedKey,
  deps_cache : Ref[ResolvedDataDeps?],
  emitted : Array[@storage.RecordMutationEvent],
) -> Unit raise @runtime.RuntimeError {
  let key_id = old_key.key_id
  let prev_state = kp_read_key_state(ctx, self.handle_id, key_id)
  let hint_lid = match prev_state {
    Some(st) => st.link_id
    None => None
  }
  let existing_opt = self.find_and_lock_relation_by_key(
    ctx, target_relation, old_key, hint_lid,
  )
  let remaining : Array[String] = []
  match kp_read_key_state(ctx, self.handle_id, key_id) {
    Some(st) =>
      for c in st.contributors {
        if c != cur_token {
          push_unique_str(remaining, c)
        }
      }
    None => ()
  }
  let (surviving, winner_opt) = self.resolve_surviving_relation_winner(
    ctx,
    target_relation,
    key_id,
    remaining,
    None,
    deps_cache,
  )
  match winner_opt {
    Some(win_entry) => {
      let lid = self.apply_relation_entry(
        ctx, target_relation, existing_opt, win_entry, emitted,
      )
      kp_write_key_state(
        ctx,
        self.handle_id,
        key_id,
        self.spec.key_properties,
        Some({
          contributors: surviving,
          key_fields: old_key.key_fields,
          link_id: lid,
        }),
      )
    }
    None => {
      match existing_opt {
        Some(existing) => {
          let ex_s = record_field_id(existing, "source_id").unwrap_or("")
          let ex_t = record_field_id(existing, "target_id").unwrap_or("")
          if ex_s.length() > 0 && ex_t.length() > 0 {
            let _ = ctx.storage.delete_relation_in_tx(
              ctx.tx,
              target_relation,
              ex_s,
              ex_t,
              emitted,
            ) catch {
              err => raise @runtime.RuntimeError::Storage(err)
            }
          }
        }
        None => ()
      }
      kp_write_key_state(
        ctx,
        self.handle_id,
        key_id,
        self.spec.key_properties,
        None,
      )
    }
  }
}

///|
fn kp_keys_list_equal(
  a : Array[KpNormalizedKey],
  b : Array[KpNormalizedKey],
) -> Bool {
  if a.length() != b.length() {
    return false
  }
  for i = 0; i < a.length(); i = i + 1 {
    if a[i].key_id != b[i].key_id {
      return false
    }
  }
  true
}

///|
async fn KeyedProjectionHandle::reconcile_source_incremental_entity(
  self : KeyedProjectionHandle,
  ctx : @runtime.ComputationContext,
  target_entity : String,
  src : @core.KeyedProjectionSourceSpec,
  source_id : String,
  is_delete : Bool,
  deps_cache : Ref[ResolvedDataDeps?],
  emitted : Array[@storage.RecordMutationEvent],
) -> Unit raise @runtime.RuntimeError {
  let tm = ctx.storage.table_map
  let cur_token = kp_source_token(src.alias_name, source_id)
  let old_keys = kp_read_source_keys(
    ctx,
    self.handle_id,
    src.alias_name,
    source_id,
  )
  let new_by_key : Map[String, KpEntityEntry] = if is_delete {
    Map([])
  } else {
    match kp_load_single_matching_source_record(ctx, src, source_id) {
      None => Map([])
      Some(src_rec) => {
        let cb = self.require_callback()
        let deps = self.resolve_deps_lazy(ctx, deps_cache)
        let outs = cb(ctx, src.alias_name, src_rec, deps)
        self.normalize_entity_outputs(tm, target_entity, outs)
      }
    }
  }
  let old_by_key : Map[String, KpNormalizedKey] = Map([])
  let all_key_ids : Array[String] = []
  for ok in old_keys {
    old_by_key.set(ok.key_id, ok)
    push_unique_str(all_key_ids, ok.key_id)
  }
  new_by_key.each(fn(kid, _entry) { push_unique_str(all_key_ids, kid) })
  // Canonical sorted key order eliminates lock-order inversion deadlocks on key migrations.
  all_key_ids.sort_by(fn(a, b) { a.lexical_compare(b) })
  let new_keys_sorted : Array[KpNormalizedKey] = []
  for kid in all_key_ids {
    match new_by_key.get(kid) {
      Some(entry) => {
        self.upsert_entity_key_for_source(
          ctx, target_entity, cur_token, entry, deps_cache, emitted,
        )
        new_keys_sorted.push(entry.key)
      }
      None =>
        match old_by_key.get(kid) {
          Some(old_k) =>
            self.withdraw_entity_key_for_source(
              ctx, target_entity, cur_token, old_k, deps_cache, emitted,
            )
          None => ()
        }
    }
  }
  if !kp_keys_list_equal(old_keys, new_keys_sorted) {
    kp_write_source_keys(
      ctx,
      self.handle_id,
      src.alias_name,
      source_id,
      self.spec.key_properties,
      new_keys_sorted,
    )
  }
}

///|
async fn KeyedProjectionHandle::reconcile_source_incremental_relation(
  self : KeyedProjectionHandle,
  ctx : @runtime.ComputationContext,
  target_relation : String,
  src : @core.KeyedProjectionSourceSpec,
  source_id : String,
  is_delete : Bool,
  deps_cache : Ref[ResolvedDataDeps?],
  emitted : Array[@storage.RecordMutationEvent],
) -> Unit raise @runtime.RuntimeError {
  let tm = ctx.storage.table_map
  let cur_token = kp_source_token(src.alias_name, source_id)
  let old_keys = kp_read_source_keys(
    ctx,
    self.handle_id,
    src.alias_name,
    source_id,
  )
  let new_by_key : Map[String, KpRelationEntry] = if is_delete {
    Map([])
  } else {
    match kp_load_single_matching_source_record(ctx, src, source_id) {
      None => Map([])
      Some(src_rec) => {
        let cb = self.require_callback()
        let deps = self.resolve_deps_lazy(ctx, deps_cache)
        let outs = cb(ctx, src.alias_name, src_rec, deps)
        self.normalize_relation_outputs(tm, target_relation, outs)
      }
    }
  }
  let old_by_key : Map[String, KpNormalizedKey] = Map([])
  let all_key_ids : Array[String] = []
  for ok in old_keys {
    old_by_key.set(ok.key_id, ok)
    push_unique_str(all_key_ids, ok.key_id)
  }
  new_by_key.each(fn(kid, _entry) { push_unique_str(all_key_ids, kid) })
  all_key_ids.sort_by(fn(a, b) { a.lexical_compare(b) })
  let new_keys_sorted : Array[KpNormalizedKey] = []
  for kid in all_key_ids {
    match new_by_key.get(kid) {
      Some(entry) => {
        self.upsert_relation_key_for_source(
          ctx, target_relation, cur_token, entry, deps_cache, emitted,
        )
        new_keys_sorted.push(entry.key)
      }
      None =>
        match old_by_key.get(kid) {
          Some(old_k) =>
            self.withdraw_relation_key_for_source(
              ctx, target_relation, cur_token, old_k, deps_cache, emitted,
            )
          None => ()
        }
    }
  }
  if !kp_keys_list_equal(old_keys, new_keys_sorted) {
    kp_write_source_keys(
      ctx,
      self.handle_id,
      src.alias_name,
      source_id,
      self.spec.key_properties,
      new_keys_sorted,
    )
  }
}

///|
/// Reconciles multiple `sources` aliases driven by the same `record_name` (e.g.
/// `primary_src` + `fallback_src` with disjoint `match_exp` filters) in two phases
/// — all upserts first, then all withdrawals — so a single source record transitioning
/// between aliases while keeping the same natural key `k` NEVER transiently drops
/// multiplicity to 0 or recreates the derived row with a new PK `id`.
async fn KeyedProjectionHandle::reconcile_sources_incremental_entity(
  self : KeyedProjectionHandle,
  ctx : @runtime.ComputationContext,
  target_entity : String,
  matching_sources : Array[@core.KeyedProjectionSourceSpec],
  source_id : String,
  is_delete : Bool,
  deps_cache : Ref[ResolvedDataDeps?],
  emitted : Array[@storage.RecordMutationEvent],
) -> Unit raise @runtime.RuntimeError {
  if matching_sources.length() == 1 {
    self.reconcile_source_incremental_entity(
      ctx,
      target_entity,
      matching_sources[0],
      source_id,
      is_delete,
      deps_cache,
      emitted,
    )
    return
  }
  let tm = ctx.storage.table_map
  let plans : Array[
    (
      @core.KeyedProjectionSourceSpec,
      String,
      Array[KpNormalizedKey],
      Map[String, KpEntityEntry],
    ),
  ] = []
  for src in matching_sources {
    let cur_token = kp_source_token(src.alias_name, source_id)
    let old_keys = kp_read_source_keys(
      ctx,
      self.handle_id,
      src.alias_name,
      source_id,
    )
    let new_by_key : Map[String, KpEntityEntry] = if is_delete {
      Map([])
    } else {
      match kp_load_single_matching_source_record(ctx, src, source_id) {
        None => Map([])
        Some(src_rec) => {
          let cb = self.require_callback()
          let deps = self.resolve_deps_lazy(ctx, deps_cache)
          let outs = cb(ctx, src.alias_name, src_rec, deps)
          self.normalize_entity_outputs(tm, target_entity, outs)
        }
      }
    }
    plans.push((src, cur_token, old_keys, new_by_key))
  }
  // Phase 1: apply all upserts across all aliases in sorted key order so handover
  // aliases register as contributors before retiring aliases withdraw.
  let upserts : Array[(String, String, KpEntityEntry)] = []
  for plan in plans {
    let (_src, cur_token, _old_keys, new_by_key) = plan
    new_by_key.each(fn(kid, entry) { upserts.push((kid, cur_token, entry)) })
  }
  upserts.sort_by(fn(a, b) {
    let c = a.0.lexical_compare(b.0)
    if c != 0 {
      c
    } else {
      a.1.lexical_compare(b.1)
    }
  })
  for u in upserts {
    let (_kid, cur_token, entry) = u
    self.upsert_entity_key_for_source(
      ctx, target_entity, cur_token, entry, deps_cache, emitted,
    )
  }
  // Phase 2: apply all withdrawals across all aliases in sorted key order.
  let withdrawals : Array[(String, String, KpNormalizedKey)] = []
  for plan in plans {
    let (_src, cur_token, old_keys, new_by_key) = plan
    for ok in old_keys {
      if !new_by_key.contains(ok.key_id) {
        withdrawals.push((ok.key_id, cur_token, ok))
      }
    }
  }
  withdrawals.sort_by(fn(a, b) {
    let c = a.0.lexical_compare(b.0)
    if c != 0 {
      c
    } else {
      a.1.lexical_compare(b.1)
    }
  })
  for w in withdrawals {
    let (_kid, cur_token, old_k) = w
    self.withdraw_entity_key_for_source(
      ctx, target_entity, cur_token, old_k, deps_cache, emitted,
    )
  }
  // Phase 3: persist per-source key manifests.
  for plan in plans {
    let (src, _cur_token, old_keys, new_by_key) = plan
    let new_ids : Array[String] = []
    new_by_key.each(fn(kid, _e) { new_ids.push(kid) })
    new_ids.sort_by(fn(a, b) { a.lexical_compare(b) })
    let new_keys_sorted : Array[KpNormalizedKey] = []
    for kid in new_ids {
      match new_by_key.get(kid) {
        Some(entry) => new_keys_sorted.push(entry.key)
        None => ()
      }
    }
    if !kp_keys_list_equal(old_keys, new_keys_sorted) {
      kp_write_source_keys(
        ctx,
        self.handle_id,
        src.alias_name,
        source_id,
        self.spec.key_properties,
        new_keys_sorted,
      )
    }
  }
}

///|
async fn KeyedProjectionHandle::reconcile_sources_incremental_relation(
  self : KeyedProjectionHandle,
  ctx : @runtime.ComputationContext,
  target_relation : String,
  matching_sources : Array[@core.KeyedProjectionSourceSpec],
  source_id : String,
  is_delete : Bool,
  deps_cache : Ref[ResolvedDataDeps?],
  emitted : Array[@storage.RecordMutationEvent],
) -> Unit raise @runtime.RuntimeError {
  if matching_sources.length() == 1 {
    self.reconcile_source_incremental_relation(
      ctx,
      target_relation,
      matching_sources[0],
      source_id,
      is_delete,
      deps_cache,
      emitted,
    )
    return
  }
  let tm = ctx.storage.table_map
  let plans : Array[
    (
      @core.KeyedProjectionSourceSpec,
      String,
      Array[KpNormalizedKey],
      Map[String, KpRelationEntry],
    ),
  ] = []
  for src in matching_sources {
    let cur_token = kp_source_token(src.alias_name, source_id)
    let old_keys = kp_read_source_keys(
      ctx,
      self.handle_id,
      src.alias_name,
      source_id,
    )
    let new_by_key : Map[String, KpRelationEntry] = if is_delete {
      Map([])
    } else {
      match kp_load_single_matching_source_record(ctx, src, source_id) {
        None => Map([])
        Some(src_rec) => {
          let cb = self.require_callback()
          let deps = self.resolve_deps_lazy(ctx, deps_cache)
          let outs = cb(ctx, src.alias_name, src_rec, deps)
          self.normalize_relation_outputs(tm, target_relation, outs)
        }
      }
    }
    plans.push((src, cur_token, old_keys, new_by_key))
  }
  let upserts : Array[(String, String, KpRelationEntry)] = []
  for plan in plans {
    let (_src, cur_token, _old_keys, new_by_key) = plan
    new_by_key.each(fn(kid, entry) { upserts.push((kid, cur_token, entry)) })
  }
  upserts.sort_by(fn(a, b) {
    let c = a.0.lexical_compare(b.0)
    if c != 0 {
      c
    } else {
      a.1.lexical_compare(b.1)
    }
  })
  for u in upserts {
    let (_kid, cur_token, entry) = u
    self.upsert_relation_key_for_source(
      ctx, target_relation, cur_token, entry, deps_cache, emitted,
    )
  }
  let withdrawals : Array[(String, String, KpNormalizedKey)] = []
  for plan in plans {
    let (_src, cur_token, old_keys, new_by_key) = plan
    for ok in old_keys {
      if !new_by_key.contains(ok.key_id) {
        withdrawals.push((ok.key_id, cur_token, ok))
      }
    }
  }
  withdrawals.sort_by(fn(a, b) {
    let c = a.0.lexical_compare(b.0)
    if c != 0 {
      c
    } else {
      a.1.lexical_compare(b.1)
    }
  })
  for w in withdrawals {
    let (_kid, cur_token, old_k) = w
    self.withdraw_relation_key_for_source(
      ctx, target_relation, cur_token, old_k, deps_cache, emitted,
    )
  }
  for plan in plans {
    let (src, _cur_token, old_keys, new_by_key) = plan
    let new_ids : Array[String] = []
    new_by_key.each(fn(kid, _e) { new_ids.push(kid) })
    new_ids.sort_by(fn(a, b) { a.lexical_compare(b) })
    let new_keys_sorted : Array[KpNormalizedKey] = []
    for kid in new_ids {
      match new_by_key.get(kid) {
        Some(entry) => new_keys_sorted.push(entry.key)
        None => ()
      }
    }
    if !kp_keys_list_equal(old_keys, new_keys_sorted) {
      kp_write_source_keys(
        ctx,
        self.handle_id,
        src.alias_name,
        source_id,
        self.spec.key_properties,
        new_keys_sorted,
      )
    }
  }
}

///|
async fn KeyedProjectionHandle::compute_full_entity(
  self : KeyedProjectionHandle,
  ctx : @runtime.ComputationContext,
  target_entity : String,
) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
  let cb = self.require_callback()
  let tm = ctx.storage.table_map
  let deps = if self.spec.data_deps.length() == 0 {
    ResolvedDataDeps::empty()
  } else {
    resolve_data_deps_in_tx(
      ctx,
      self.target_scope,
      None,
      self.spec.data_deps,
      [],
      None,
    )
  }
  let existing_rows = ctx.find_records(target_entity)
  let existing_by_key : Map[String, @storage.Record] = Map([])
  let unkeyed_orphan_ids : Array[String] = []
  let prev_tokens : Array[String] = []
  for row in existing_rows {
    match self.extract_entity_key_from_record(tm, target_entity, row) {
      Some(k) => {
        existing_by_key.set(k.key_id, row)
        match kp_read_key_state(ctx, self.handle_id, k.key_id) {
          Some(st) =>
            for t in st.contributors {
              push_unique_str(prev_tokens, t)
            }
          None => ()
        }
      }
      None =>
        match row.id() {
          Some(rid) if rid.length() > 0 => unkeyed_orphan_ids.push(rid)
          _ => ()
        }
    }
  }

  let desired_by_key : Map[String, KpEntityEntry] = Map([])
  let contributors_by_key : Map[String, Array[String]] = Map([])
  let keys_by_token : Map[String, Array[KpNormalizedKey]] = Map([])
  let active_tokens : Map[String, Bool] = Map([])

  for src in self.spec.sources {
    let rows = kp_load_all_matching_source_records(ctx, src)
    for rec in rows {
      let sid = canonical_link_id(rec, "")
      if sid.length() == 0 {
        continue
      }
      let tok = kp_source_token(src.alias_name, sid)
      active_tokens.set(tok, true)
      let outs = cb(ctx, src.alias_name, rec, deps)
      let by_key = self.normalize_entity_outputs(tm, target_entity, outs)
      let src_key_ids : Array[String] = []
      by_key.each(fn(kid, _e) { src_key_ids.push(kid) })
      src_key_ids.sort_by(fn(a, b) { a.lexical_compare(b) })
      let src_keys : Array[KpNormalizedKey] = []
      for kid in src_key_ids {
        match by_key.get(kid) {
          Some(entry) => {
            src_keys.push(entry.key)
            // Ascending (source_index, source_id) order: later writer wins.
            desired_by_key.set(kid, entry)
            match contributors_by_key.get(kid) {
              Some(list) => push_unique_str(list, tok)
              None => contributors_by_key.set(kid, [tok])
            }
          }
          None => ()
        }
      }
      keys_by_token.set(tok, src_keys)
    }
  }

  let emitted : Array[@storage.RecordMutationEvent] = []

  // Delete unkeyed orphan rows and orphan keyed rows no longer produced by any source.
  for oid in unkeyed_orphan_ids {
    let _ = ctx.storage.delete_in_tx(
      ctx.tx,
      target_entity,
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(oid)),
      emitted,
    ) catch {
      err => raise @runtime.RuntimeError::Storage(err)
    }
  }
  let orphan_key_ids : Array[String] = []
  existing_by_key.each(fn(kid, _row) {
    if !desired_by_key.contains(kid) {
      orphan_key_ids.push(kid)
    }
  })
  orphan_key_ids.sort_by(fn(a, b) { a.lexical_compare(b) })
  for kid in orphan_key_ids {
    match existing_by_key.get(kid) {
      Some(row) =>
        match row.id() {
          Some(oid) if oid.length() > 0 => {
            let _ = ctx.storage.delete_in_tx(
              ctx.tx,
              target_entity,
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(oid)),
              emitted,
            ) catch {
              err => raise @runtime.RuntimeError::Storage(err)
            }
          }
          _ => ()
        }
      None => ()
    }
    kp_write_key_state(ctx, self.handle_id, kid, self.spec.key_properties, None)
  }

  // Upsert / in-place update desired keys in deterministic sorted order.
  let desired_key_ids : Array[String] = []
  desired_by_key.each(fn(kid, _entry) { desired_key_ids.push(kid) })
  desired_key_ids.sort_by(fn(a, b) { a.lexical_compare(b) })
  for kid in desired_key_ids {
    match desired_by_key.get(kid) {
      Some(entry) => {
        match existing_by_key.get(kid) {
          Some(existing) => {
            let _ = self.update_locked_entity_if_changed(
              ctx,
              target_entity,
              existing,
              entry.fields,
              emitted,
            )
          }
          None => {
            let _ = self.upsert_entity_with_retry(
              ctx,
              target_entity,
              entry.fields,
              emitted,
            )
          }
        }
        let contribs = contributors_by_key.get(kid).unwrap_or([])
        kp_write_key_state(
          ctx,
          self.handle_id,
          kid,
          self.spec.key_properties,
          Some({
            contributors: contribs,
            key_fields: entry.key.key_fields,
            link_id: None,
          }),
        )
      }
      None => ()
    }
  }

  // Sync per-source key indexes and clear stale deleted source entries.
  for old_tok in prev_tokens {
    if !active_tokens.contains(old_tok) {
      match kp_split_source_token(old_tok) {
        Some((alias_name, sid)) =>
          kp_write_source_keys(
            ctx,
            self.handle_id,
            alias_name,
            sid,
            self.spec.key_properties,
            [],
          )
        None => ()
      }
    }
  }
  let active_token_list : Array[String] = []
  active_tokens.each(fn(tok, _v) { active_token_list.push(tok) })
  active_token_list.sort_by(fn(a, b) { a.lexical_compare(b) })
  for tok in active_token_list {
    match kp_split_source_token(tok) {
      Some((alias_name, sid)) => {
        let src_keys = keys_by_token.get(tok).unwrap_or([])
        kp_write_source_keys(
          ctx,
          self.handle_id,
          alias_name,
          sid,
          self.spec.key_properties,
          src_keys,
        )
      }
      None => ()
    }
  }

  self.trace.record_full_recompute()
  if emitted.length() > 0 {
    @runtime.ComputationOutput::Mutations(emitted)
  } else {
    @runtime.ComputationOutput::Skip
  }
}

///|
async fn KeyedProjectionHandle::compute_full_relation(
  self : KeyedProjectionHandle,
  ctx : @runtime.ComputationContext,
  target_relation : String,
) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
  let cb = self.require_callback()
  let tm = ctx.storage.table_map
  let deps = if self.spec.data_deps.length() == 0 {
    ResolvedDataDeps::empty()
  } else {
    resolve_data_deps_in_tx(
      ctx,
      self.target_scope,
      None,
      self.spec.data_deps,
      [],
      None,
    )
  }
  let existing_links = ctx.find_relations(target_relation)
  let existing_by_key : Map[String, @storage.Record] = Map([])
  let unkeyed_orphans : Array[(String, String)] = []
  let prev_tokens : Array[String] = []
  for link in existing_links {
    match self.extract_relation_key_from_record(tm, target_relation, link) {
      Some(k) => {
        existing_by_key.set(k.key_id, link)
        match kp_read_key_state(ctx, self.handle_id, k.key_id) {
          Some(st) =>
            for t in st.contributors {
              push_unique_str(prev_tokens, t)
            }
          None => ()
        }
      }
      None => {
        let es = record_field_id(link, "source_id").unwrap_or("")
        let et = record_field_id(link, "target_id").unwrap_or("")
        if es.length() > 0 && et.length() > 0 {
          unkeyed_orphans.push((es, et))
        }
      }
    }
  }

  let desired_by_key : Map[String, KpRelationEntry] = Map([])
  let contributors_by_key : Map[String, Array[String]] = Map([])
  let keys_by_token : Map[String, Array[KpNormalizedKey]] = Map([])
  let active_tokens : Map[String, Bool] = Map([])

  for src in self.spec.sources {
    let rows = kp_load_all_matching_source_records(ctx, src)
    for rec in rows {
      let sid = canonical_link_id(rec, "")
      if sid.length() == 0 {
        continue
      }
      let tok = kp_source_token(src.alias_name, sid)
      active_tokens.set(tok, true)
      let outs = cb(ctx, src.alias_name, rec, deps)
      let by_key = self.normalize_relation_outputs(tm, target_relation, outs)
      let src_key_ids : Array[String] = []
      by_key.each(fn(kid, _e) { src_key_ids.push(kid) })
      src_key_ids.sort_by(fn(a, b) { a.lexical_compare(b) })
      let src_keys : Array[KpNormalizedKey] = []
      for kid in src_key_ids {
        match by_key.get(kid) {
          Some(entry) => {
            src_keys.push(entry.key)
            desired_by_key.set(kid, entry)
            match contributors_by_key.get(kid) {
              Some(list) => push_unique_str(list, tok)
              None => contributors_by_key.set(kid, [tok])
            }
          }
          None => ()
        }
      }
      keys_by_token.set(tok, src_keys)
    }
  }

  let emitted : Array[@storage.RecordMutationEvent] = []

  // Delete orphan relation edges first (prevents InlineForeignKey overwrite collisions).
  for pair in unkeyed_orphans {
    let (es, et) = pair
    let _ = ctx.storage.delete_relation_in_tx(
      ctx.tx,
      target_relation,
      es,
      et,
      emitted,
    ) catch {
      err => raise @runtime.RuntimeError::Storage(err)
    }
  }
  let orphan_key_ids : Array[String] = []
  existing_by_key.each(fn(kid, _link) {
    if !desired_by_key.contains(kid) {
      orphan_key_ids.push(kid)
    }
  })
  orphan_key_ids.sort_by(fn(a, b) { a.lexical_compare(b) })
  for kid in orphan_key_ids {
    match existing_by_key.get(kid) {
      Some(link) => {
        let es = record_field_id(link, "source_id").unwrap_or("")
        let et = record_field_id(link, "target_id").unwrap_or("")
        if es.length() > 0 && et.length() > 0 {
          let _ = ctx.storage.delete_relation_in_tx(
            ctx.tx,
            target_relation,
            es,
            et,
            emitted,
          ) catch {
            err => raise @runtime.RuntimeError::Storage(err)
          }
        }
      }
      None => ()
    }
    kp_write_key_state(ctx, self.handle_id, kid, self.spec.key_properties, None)
  }

  let desired_key_ids : Array[String] = []
  desired_by_key.each(fn(kid, _entry) { desired_key_ids.push(kid) })
  desired_key_ids.sort_by(fn(a, b) { a.lexical_compare(b) })
  for kid in desired_key_ids {
    match desired_by_key.get(kid) {
      Some(entry) => {
        let existing_opt = existing_by_key.get(kid)
        let lid = self.apply_relation_entry(
          ctx, target_relation, existing_opt, entry, emitted,
        )
        let contribs = contributors_by_key.get(kid).unwrap_or([])
        kp_write_key_state(
          ctx,
          self.handle_id,
          kid,
          self.spec.key_properties,
          Some({
            contributors: contribs,
            key_fields: entry.key.key_fields,
            link_id: lid,
          }),
        )
      }
      None => ()
    }
  }

  for old_tok in prev_tokens {
    if !active_tokens.contains(old_tok) {
      match kp_split_source_token(old_tok) {
        Some((alias_name, sid)) =>
          kp_write_source_keys(
            ctx,
            self.handle_id,
            alias_name,
            sid,
            self.spec.key_properties,
            [],
          )
        None => ()
      }
    }
  }
  let active_token_list : Array[String] = []
  active_tokens.each(fn(tok, _v) { active_token_list.push(tok) })
  active_token_list.sort_by(fn(a, b) { a.lexical_compare(b) })
  for tok in active_token_list {
    match kp_split_source_token(tok) {
      Some((alias_name, sid)) => {
        let src_keys = keys_by_token.get(tok).unwrap_or([])
        kp_write_source_keys(
          ctx,
          self.handle_id,
          alias_name,
          sid,
          self.spec.key_properties,
          src_keys,
        )
      }
      None => ()
    }
  }

  self.trace.record_full_recompute()
  if emitted.length() > 0 {
    @runtime.ComputationOutput::Mutations(emitted)
  } else {
    @runtime.ComputationOutput::Skip
  }
}

///|
fn kp_source_watched_paths(
  src : @core.KeyedProjectionSourceSpec,
) -> Array[String] {
  let out : Array[String] = []
  for aq in src.attribute_query {
    push_unique_str(out, aq)
  }
  match src.match_exp {
    Some(expr) =>
      for rk in expr.referenced_keys() {
        push_unique_str(out, rk)
      }
    None => ()
  }
  out
}

///|
pub impl @runtime.ComputationHandle for KeyedProjectionHandle with fn id(self) {
  self.handle_id
}

///|
pub impl @runtime.ComputationHandle for KeyedProjectionHandle with fn target(
  self,
) {
  self.target_scope
}

///|
pub impl @runtime.ComputationHandle for KeyedProjectionHandle with fn kind(
  _self,
) {
  @runtime.ComputationKind::DataBased
}

///|
pub impl @runtime.ComputationHandle for KeyedProjectionHandle with fn data_dep_sources(
  self,
) {
  let out : Array[String] = []
  for src in self.spec.sources {
    let paths = kp_source_watched_paths(src)
    collect_record_path_dep_sources(
      self.target_scope,
      self.table_map,
      src.record_name,
      paths,
      RootSubMode::FullRecord,
      out,
    )
  }
  if self.spec.data_deps.length() > 0 {
    let dep_sources = collect_data_dep_sources(
      self.target_scope,
      self.table_map,
      self.spec.data_deps,
      [],
    )
    for ds in dep_sources {
      push_unique_str(out, ds)
    }
  }
  out
}

///|
pub impl @runtime.ComputationHandle for KeyedProjectionHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
pub impl @runtime.ComputationHandle for KeyedProjectionHandle with fn watched_fields_for_source(
  self,
  source_record,
) {
  // If `source_record` is referenced in `data_deps` or as an InlineForeignKey host
  // or via a relation hop with wildcard/non-explicit fields, return [] (wildcard) so
  // 4D routing never misses an event.
  for d in self.spec.data_deps {
    match d.dep {
      @core.DataDepKind::RecordDep(record_name~, ..) if record_name ==
        source_record => return []
      @core.DataDepKind::PropertyDep(property_path~) => {
        let segs = split_dotted(property_path)
        if segs.length() >= 2 && segs[0] == source_record {
          return []
        }
      }
      _ => ()
    }
  }
  let fields : Array[String] = []
  let mut matched_direct_src = false
  for src in self.spec.sources {
    match inline_fk_host_info(self.table_map, src.record_name) {
      Some((fk_host, _)) if fk_host == source_record => return []
      _ => ()
    }
    let paths = kp_source_watched_paths(src)
    if src.record_name == source_record {
      matched_direct_src = true
      if src.attribute_query.length() == 0 || src.attribute_query.contains("*") {
        return []
      }
      for raw_p in paths {
        let clean = strip_link_field_prefix(raw_p)
        let top = top_level_segment(clean)
        if top == "*" || top.length() == 0 {
          return []
        }
        if clean.contains(".") {
          match self.table_map {
            None => return []
            Some(tm) =>
              if tm.get_relation_endpoint(src.record_name, top) is Some(_) {
                return []
              }
          }
        }
        push_unique_str(fields, top)
      }
    } else {
      // Check if `source_record` is a relation-hop target of `src`; keep wildcard safe.
      for raw_p in paths {
        if raw_p.contains(".") {
          return []
        }
      }
    }
  }
  if matched_direct_src {
    fields
  } else {
    []
  }
}

///|
pub impl @runtime.ComputationHandle for KeyedProjectionHandle with fn plan_incremental(
  self,
  event,
) {
  if self.spec.data_deps.length() > 0 {
    match
      classify_data_dep_event_impact(
        self.target_scope,
        self.table_map,
        self.spec.data_deps,
        [],
        event,
      ) {
      DataDepEventImpact::Irrelevant => ()
      DataDepEventImpact::SingleHost(_) | DataDepEventImpact::AllHosts =>
        return @runtime.IncrementalPlan::FullRecompute(
          "KeyedProjection data_deps changed",
        )
    }
  }
  let mut matched_incremental = false
  for src in self.spec.sources {
    let watched = kp_source_watched_paths(src)
    if inline_fk_host_info(self.table_map, src.record_name) is Some(_) {
      let (eff_deps, eff_aq) = transform_data_track_as_deps(
        self.target_scope,
        src.record_name,
        watched,
      )
      match
        classify_data_dep_event_impact(
          self.target_scope,
          self.table_map,
          eff_deps,
          eff_aq,
          event,
        ) {
        DataDepEventImpact::Irrelevant => ()
        _ =>
          return @runtime.IncrementalPlan::FullRecompute(
            "InlineForeignKey relation source uses compute_full",
          )
      }
      continue
    }
    let hop_impact = classify_path_relation_hop_impact(
      self.table_map,
      src.record_name,
      watched,
      event,
    )
    match hop_impact {
      DataDepEventImpact::AllHosts =>
        return @runtime.IncrementalPlan::FullRecompute(
          "related attribute_query or match_exp hop changed",
        )
      _ => ()
    }
    if event.record_name == src.record_name {
      if event.kind == @core.MutationEventKind::Update &&
        src.attribute_query.length() > 0 &&
        !src.attribute_query.contains("*") &&
        !changed_keys_match_paths(event.changed_keys, watched, None) {
        match hop_impact {
          DataDepEventImpact::SingleHost(_) => matched_incremental = true
          _ => ()
        }
      } else {
        matched_incremental = true
      }
    } else {
      match hop_impact {
        DataDepEventImpact::SingleHost(_) =>
          return @runtime.IncrementalPlan::FullRecompute(
            "related attribute_query or match_exp hop changed",
          )
        _ => ()
      }
    }
  }
  if matched_incremental {
    @runtime.IncrementalPlan::Incremental([], false)
  } else {
    self.trace.record_skip()
    @runtime.IncrementalPlan::Skip("unrelated event for KeyedProjection")
  }
}

///|
pub impl @runtime.ComputationHandle for KeyedProjectionHandle with fn resolve_target_ids(
  _self,
  _ctx,
  _event,
) {
  []
}

///|
pub impl @runtime.ComputationHandle for KeyedProjectionHandle with fn compute_full(
  self,
  ctx,
  _host_id,
) {
  match self.target_scope {
    @runtime.ComputationTarget::Entity(target_entity) =>
      self.compute_full_entity(ctx, target_entity)
    @runtime.ComputationTarget::Relation(target_relation) =>
      self.compute_full_relation(ctx, target_relation)
    _ =>
      raise @runtime.RuntimeError::Unsupported(
        "KeyedProjectionHandle only supports ComputationTarget::Entity or ComputationTarget::Relation",
      )
  }
}

///|
pub impl @runtime.ComputationHandle for KeyedProjectionHandle with fn compute_incremental(
  self,
  ctx,
  event,
  _host_id,
  _last_value,
) {
  let matching_sources : Array[@core.KeyedProjectionSourceSpec] = []
  for src in self.spec.sources {
    if src.record_name == event.record_name {
      if event.kind == @core.MutationEventKind::Update &&
        src.attribute_query.length() > 0 &&
        !src.attribute_query.contains("*") {
        let watched = kp_source_watched_paths(src)
        let hop_single = match
          classify_path_relation_hop_impact(
            self.table_map,
            src.record_name,
            watched,
            event,
          ) {
          DataDepEventImpact::SingleHost(_) => true
          _ => false
        }
        if !hop_single &&
          !changed_keys_match_paths(event.changed_keys, watched, None) {
          continue
        }
      }
      matching_sources.push(src)
    }
  }
  if matching_sources.length() == 0 {
    return @runtime.ComputationOutput::FullRecomputeFallback(
      "event does not match direct KeyedProjection driving source",
    )
  }
  let source_id = match event.old_record {
    Some(old_rec) if event.kind == @core.MutationEventKind::Delete =>
      canonical_link_id(old_rec, event.record_id)
    _ =>
      match event.record {
        Some(rec) => canonical_link_id(rec, event.record_id)
        None => event.record_id
      }
  }
  if source_id.length() == 0 {
    self.trace.record_skip()
    return @runtime.ComputationOutput::Skip
  }
  let is_delete = event.kind == @core.MutationEventKind::Delete
  let deps_cache : Ref[ResolvedDataDeps?] = Ref(None)
  let emitted : Array[@storage.RecordMutationEvent] = []
  match self.target_scope {
    @runtime.ComputationTarget::Entity(target_entity) =>
      self.reconcile_sources_incremental_entity(
        ctx, target_entity, matching_sources, source_id, is_delete, deps_cache, emitted,
      )
    @runtime.ComputationTarget::Relation(target_relation) =>
      self.reconcile_sources_incremental_relation(
        ctx, target_relation, matching_sources, source_id, is_delete, deps_cache,
        emitted,
      )
    _ =>
      raise @runtime.RuntimeError::Unsupported(
        "KeyedProjectionHandle only supports ComputationTarget::Entity or ComputationTarget::Relation",
      )
  }
  self.trace.record_incremental()
  if emitted.length() > 0 {
    @runtime.ComputationOutput::Mutations(emitted)
  } else {
    @runtime.ComputationOutput::Skip
  }
}

///|
pub impl @runtime.ComputationHandle for KeyedProjectionHandle with fn apply_event(
  self,
  _ctx,
  _event,
  _host_id,
  _current_value,
) {
  self.trace.record_skip()
  @runtime.ComputationOutput::Skip
}
