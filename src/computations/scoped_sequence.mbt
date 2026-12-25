///|
/// Built-in `ScopedSequence` computation handle:
/// - Event-based monotonic sequence allocator mounted on `ComputationTarget::Property`.
/// - Single authoritative host-boundary guard (`is_dynamic_reenterable_view_host` /
///   `ensure_non_reenterable_host`) enforced identically at construction time
///   (`from_table_map`) and at runtime (`compute_full`, `resolve_target_ids`,
///   `apply_event`, `compute_incremental`): allows immutable creation-time hosts
///   (ordinary physical entities/relations, `Transform`-derived entities/relations,
///   concrete `MergedEntity`/`MergedRelation` inputs, and pure discriminator-only
///   top-level or nested `MergedEntity`/`MergedRelation`) while fail-fast rejecting
///   dynamic/re-enterable filtered views and mixed merged views with
///   `RuntimeError::ComputationFailed` (never `Unsupported`).
/// - Phase A (`compute_full`): checks `match_exp`, resolves multi-dimensional `scope`
///   (`ScalarScope` with strict scalar typing & `RefScope` with dotted/relation path
///   resolution), optionally seeds from `initialize_from` on first encounter of a scope,
///   and atomically allocates the next monotonic number via `ERStorage`'s transactional
///   `atomic_compare_and_set_global_in_tx` + `atomic_increment_global_in_tx` primitives
///   under the `SequenceCounter` key of the sequence name and scope (the ONLY persisted state
///   for `ScopedSequence` in `_RealDictionary_`).
/// - Phase B (`resolve_target_ids` + `apply_event`), which comes before Phase A
///   (`applies_creations_first`): inspects the original `Create` event snapshot to enforce
///   `allow_manual_value` (rejecting manual values when false; when true, validating finite
///   numeric manual values and moving the sequence counter up to them, so that no number is
///   allocated that a row was given before or is given in the same propagation) while strictly
///   skipping normal empty-value creates so no double allocation ever occurs.

///|
/// Returns true iff `expr` is composed exclusively of immutable Single Table
/// Inheritance discriminator predicates (`__type = ...` / `__type IN (...)`)
/// combined by `Or`.
///
/// In `EntityToTableMap::from_schema`, a `MergedEntity`/`MergedRelation` with
/// `has_filtered_input == false` compiles its `member_condition` exclusively
/// from `Eq("__type", Text(cname))` combined by `Or` (never `And`), whereas any
/// filtered input wraps a branch in `And(type_atom_or_inner, filter_pred)` —
/// including `BoolExp::True` (`MatchExp::All`), `BoolExp::False` (`Not(All)`),
/// or even a user filter over `__type`. Rejecting `And` therefore makes this
/// predicate an exact equivalence for `has_filtered_input == false`.
fn match_exp_is_pure_discriminator(expr : @storage.MatchExp) -> Bool {
  match expr {
    @storage.MatchExp::Eq(field, _) => field == @storage.merged_type_column_name
    @storage.MatchExp::In(field, _) => field == @storage.merged_type_column_name
    @storage.MatchExp::Or(_, _) =>
      expr.terms().all(match_exp_is_pure_discriminator)
    _ => false
  }
}

///|
/// Single authoritative host-boundary classifier for `ScopedSequence`,
/// shared identically at construction time (`from_table_map`) and at runtime
/// (`compute_full`, `resolve_target_ids`, `apply_event`, `compute_incremental`).
///
/// Returns `false` (allowed — immutable creation-time membership) for:
/// - ordinary physical entities and relations (including `Transform`-derived ones)
/// - concrete inputs of `MergedEntity` / `MergedRelation` (even in mixed groups)
/// - top-level or nested pure concrete `MergedEntity` / `MergedRelation`
///
/// Returns `true` (rejected with `RuntimeError::ComputationFailed`) for:
/// - any non-concrete-input `FilteredEntity` / `FilteredRelation`
/// - any `MergedEntity` / `MergedRelation` containing any filtered input
fn is_dynamic_reenterable_view_host(
  tm : @storage.EntityToTableMap,
  host_entity : String,
) -> Bool {
  if tm.get_merged_entity_input(host_entity) is Some(_) ||
    tm.get_merged_relation_input(host_entity) is Some(_) {
    return false
  }
  match tm.get_view(host_entity) {
    None => false
    Some(v) =>
      match v.kind {
        @storage.ViewKind::MergedEntity | @storage.ViewKind::MergedRelation =>
          !match_exp_is_pure_discriminator(v.resolved_match_exp)
        @storage.ViewKind::FilteredEntity
        | @storage.ViewKind::FilteredRelation => true
      }
  }
}

///|
fn ensure_non_reenterable_host(
  handle_id : String,
  seq_name : String,
  host_entity : String,
  host_property : String,
  tm : @storage.EntityToTableMap,
) -> Unit raise @runtime.RuntimeError {
  if is_dynamic_reenterable_view_host(tm, host_entity) {
    let kind_label = match tm.get_view(host_entity) {
      Some(v) =>
        match v.kind {
          @storage.ViewKind::FilteredEntity => "FilteredEntity"
          @storage.ViewKind::FilteredRelation => "FilteredRelation"
          @storage.ViewKind::MergedEntity =>
            "MergedEntity with filtered input(s)"
          @storage.ViewKind::MergedRelation =>
            "MergedRelation with filtered input(s)"
        }
      None => "dynamic view"
    }
    raise @runtime.RuntimeError::ComputationFailed(
      computation=handle_id,
      message="ScopedSequence '" +
        seq_name +
        "' on " +
        host_entity +
        "." +
        host_property +
        " cannot be mounted on dynamic/re-enterable view host '" +
        host_entity +
        "' (" +
        kind_label +
        "); mount ScopedSequence on the concrete base entity/relation and express conditional numbering via ScopedSequenceSpec.match_exp",
    )
  }
}

///|
/// Contiguous reserved sequence range returned by `reserve_sequence_range*`.
/// Values cover `[start, start + step, ..., end]` with exact length `count` where
/// `end == start + step * (count - 1)`.
#derive(Eq, Debug)
pub(all) struct ReservedSequenceRange {
  sequence_name : String
  scope_key : String
  start : Int64
  end : Int64
  step : Int64
  count : Int32
}

///|
/// Expands this reserved range into its exact ordered list of allocated sequence numbers.
pub fn ReservedSequenceRange::values(
  self : ReservedSequenceRange,
) -> Array[Int64] {
  let out : Array[Int64] = []
  if self.count <= 0 {
    return out
  }
  for i = 0; i < self.count; i = i + 1 {
    out.push(self.start + self.step * i.to_int64())
  }
  out
}

///|
pub struct ScopedSequenceHandle {
  priv handle_id : String
  priv target_scope : @runtime.ComputationTarget
  priv host_entity : String
  priv host_property : String
  priv spec : @core.ScopedSequenceSpec
  trace : ExecutionTrace
}

///|
fn ScopedSequenceHandle::from_table_map(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.ScopedSequenceSpec,
  table_map : @storage.EntityToTableMap?,
  trace : ExecutionTrace,
) -> ScopedSequenceHandle raise @runtime.RuntimeError {
  let (host_entity, host_property) = match target {
    @runtime.ComputationTarget::Property(entity~, property~) =>
      (entity, property)
    _ =>
      raise @runtime.RuntimeError::ComputationFailed(
        computation=id,
        message="ScopedSequence '" +
          spec.name +
          "' must be mounted on a Property target",
      )
  }
  if spec.name.length() == 0 {
    raise @runtime.RuntimeError::ComputationFailed(
      computation=id,
      message="ScopedSequence requires a non-empty name",
    )
  }
  if spec.scope.length() == 0 {
    raise @runtime.RuntimeError::ComputationFailed(
      computation=id,
      message="ScopedSequence '" + spec.name + "' requires a non-empty scope",
    )
  }
  if spec.step <= 0L {
    raise @runtime.RuntimeError::ComputationFailed(
      computation=id,
      message="ScopedSequence '" +
        spec.name +
        "' step must be strictly positive (> 0)",
    )
  }
  match spec.match_exp {
    Some(expr) =>
      for rk in expr.referenced_keys() {
        if top_level_segment(rk) == host_property {
          raise @runtime.RuntimeError::ComputationFailed(
            computation=id,
            message="ScopedSequence.match_exp for " +
              host_entity +
              "." +
              host_property +
              " cannot reference target sequence property '" +
              host_property +
              "'",
          )
        }
      }
    None => ()
  }
  match table_map {
    Some(tm) =>
      ensure_non_reenterable_host(id, spec.name, host_entity, host_property, tm)
    None => ()
  }
  {
    handle_id: id,
    target_scope: target,
    host_entity,
    host_property,
    spec,
    trace,
  }
}

///|
pub fn ScopedSequenceHandle::new(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.ScopedSequenceSpec,
  schema~ : @core.Schema? = None,
  trace~ : ExecutionTrace? = None,
) -> ScopedSequenceHandle raise @runtime.RuntimeError {
  let table_map = match schema {
    Some(s) => Some(@storage.EntityToTableMap::from_schema(s))
    None => None
  }
  let resolved_trace = match trace {
    Some(t) => t
    None => ExecutionTrace::new()
  }
  ScopedSequenceHandle::from_table_map(
    id, target, spec, table_map, resolved_trace,
  )
}

///|
fn canonicalize_json_for_scope(val : Json) -> Json {
  match val {
    Object(map) => {
      let keys : Array[String] = []
      map.each(fn(k, _v) { keys.push(k) })
      keys.sort()
      let sorted : Map[String, Json] = Map([])
      for k in keys {
        match map.get(k) {
          Some(v) => sorted.set(k, canonicalize_json_for_scope(v))
          None => ()
        }
      }
      Json::object(sorted)
    }
    Array(items) => Json::array(items.map(canonicalize_json_for_scope))
    // A number is written by its exact amount: `@text.json_text`.
    other => other
  }
}

///|
fn hex_nibble(n : Int32) -> Char {
  match n {
    0 => '0'
    1 => '1'
    2 => '2'
    3 => '3'
    4 => '4'
    5 => '5'
    6 => '6'
    7 => '7'
    8 => '8'
    9 => '9'
    10 => 'a'
    11 => 'b'
    12 => 'c'
    13 => 'd'
    14 => 'e'
    _ => 'f'
  }
}

///|
fn bytes_to_hex(bs : Bytes) -> String {
  let buf = StringBuilder()
  for b in bs {
    let iv = b.to_int()
    buf.write_char(hex_nibble((iv >> 4) & 0xf))
    buf.write_char(hex_nibble(iv & 0xf))
  }
  buf.to_string()
}

///|
fn extract_ref_scope_value(
  rec : @storage.Record,
  path : String,
) -> @driver.SqlValue? {
  match extract_value_from_hydrated_record(rec, path) {
    Some(v) => return Some(v)
    None => ()
  }
  if !path.has_suffix(".id") {
    match extract_value_from_hydrated_record(rec, path + ".id") {
      Some(v) => return Some(v)
      None => ()
    }
  }
  None
}

///|
fn extract_ref_id_checked(
  handle_id : String,
  scope_name : String,
  raw : @driver.SqlValue?,
) -> String raise @runtime.RuntimeError {
  match raw {
    Some(@driver.SqlValue::Text(s)) => {
      let trimmed = s.trim().to_owned()
      if trimmed.has_prefix("{") {
        let parsed = @text.parse_json(trimmed) catch {
          _ =>
            if s.length() > 0 {
              return s
            } else {
              raise @runtime.RuntimeError::ComputationFailed(
                computation=handle_id,
                message="ScopedSequence ref scope '" +
                  scope_name +
                  "' must be a non-empty id",
              )
            }
        }
        match parsed {
          Object(obj) =>
            match obj.get("id") {
              Some(String(id_s)) if id_s.length() > 0 => return id_s
              Some(Number(n, ..)) => {
                let iv = n.to_int64()
                if iv.to_double() == n {
                  return iv.to_string()
                }
                raise @runtime.RuntimeError::ComputationFailed(
                  computation=handle_id,
                  message="ScopedSequence ref scope '" +
                    scope_name +
                    "' embedded JSON id must be a string or integer",
                )
              }
              _ =>
                raise @runtime.RuntimeError::ComputationFailed(
                  computation=handle_id,
                  message="ScopedSequence ref scope '" +
                    scope_name +
                    "' JSON object is missing a valid id field",
                )
            }
          _ =>
            if s.length() > 0 {
              return s
            } else {
              raise @runtime.RuntimeError::ComputationFailed(
                computation=handle_id,
                message="ScopedSequence ref scope '" +
                  scope_name +
                  "' must be a non-empty id",
              )
            }
        }
      }
      if s.length() == 0 {
        raise @runtime.RuntimeError::ComputationFailed(
          computation=handle_id,
          message="ScopedSequence ref scope '" +
            scope_name +
            "' must be a non-empty id",
        )
      }
      s
    }
    Some(@driver.SqlValue::Int(i)) => i.to_string()
    None | Some(@driver.SqlValue::Null) =>
      raise @runtime.RuntimeError::ComputationFailed(
        computation=handle_id,
        message="ScopedSequence ref scope '" + scope_name + "' is missing",
      )
    Some(_) =>
      raise @runtime.RuntimeError::ComputationFailed(
        computation=handle_id,
        message="ScopedSequence ref scope '" +
          scope_name +
          "' must be an id string or integer",
      )
  }
}

///|
fn seq_parse_finite_double_strict(raw : String) -> Double? {
  let trimmed = raw.trim().to_owned()
  if trimmed.length() == 0 {
    return None
  }
  let normalized = if trimmed.has_prefix("+") {
    let chars = trimmed.to_array()
    let buf = StringBuilder()
    for i = 1; i < chars.length(); i = i + 1 {
      buf.write_char(chars[i])
    }
    buf.to_string()
  } else {
    trimmed
  }
  let parsed = @text.parse_json(normalized) catch { _ => return None }
  match parsed {
    Number(n, ..) =>
      if n.is_nan() || n.is_inf() {
        None
      } else {
        Some(if n == 0.0 { 0.0 } else { n })
      }
    _ => None
  }
}

///|
fn seq_normalize_hex_opt(raw : String) -> String? {
  if raw.length() % 2 != 0 {
    return None
  }
  for ch in raw.to_array() {
    let is_digit = ch >= '0' && ch <= '9'
    let is_lower = ch >= 'a' && ch <= 'f'
    let is_upper = ch >= 'A' && ch <= 'F'
    if !(is_digit || is_lower || is_upper) {
      return None
    }
  }
  Some(raw.to_lower())
}

///|
fn seq_json_number_to_exact_int64(n : Double, repr : String?) -> Int64? {
  match @exact_int.from_json_number(n, repr) {
    Ok(value) => Some(value)
    Err(_) => None
  }
}

///|
fn scope_item_name(item : @core.ScopedSequenceScopeItem) -> String {
  match item {
    @core.ScopedSequenceScopeItem::ScalarScope(name~, ..) => name
    @core.ScopedSequenceScopeItem::RefScope(name~, ..) => name
  }
}

///|
/// Single authoritative encoder from a resolved `SqlValue?` into the canonical
/// typed JSON tuple for one `ScopedSequenceScopeItem`. Shared identically by
/// `resolve_canonical_scope_json` (record extraction) and `encode_scoped_sequence_key`
/// (explicit scope map encoding).
fn encode_scope_item_value_json(
  handle_id : String,
  item : @core.ScopedSequenceScopeItem,
  raw : @driver.SqlValue?,
  path_hint~ : String? = None,
) -> Json raise @runtime.RuntimeError {
  match item {
    @core.ScopedSequenceScopeItem::ScalarScope(name~, scalar_type~, ..) =>
      match raw {
        None | Some(@driver.SqlValue::Null) => {
          let detail = match path_hint {
            Some(p) =>
              "ScopedSequence scalar scope '" +
              name +
              "' at path '" +
              p +
              "' is missing"
            None => "ScopedSequence scalar scope '" + name + "' is missing"
          }
          raise @runtime.RuntimeError::ComputationFailed(
            computation=handle_id,
            message=detail,
          )
        }
        Some(v) =>
          match scalar_type {
            @core.ScalarType::String =>
              match v {
                @driver.SqlValue::Text(s) =>
                  Json::array([
                    Json::string(name),
                    Json::string("string"),
                    Json::string(s),
                  ])
                _ =>
                  raise @runtime.RuntimeError::ComputationFailed(
                    computation=handle_id,
                    message="ScopedSequence scope '" +
                      name +
                      "' must be a string",
                  )
              }
            @core.ScalarType::Id =>
              match v {
                @driver.SqlValue::Text(s) if s.length() > 0 =>
                  Json::array([
                    Json::string(name),
                    Json::string("id"),
                    Json::string(s),
                  ])
                @driver.SqlValue::Int(i) =>
                  Json::array([
                    Json::string(name),
                    Json::string("id"),
                    Json::string(i.to_string()),
                  ])
                _ =>
                  raise @runtime.RuntimeError::ComputationFailed(
                    computation=handle_id,
                    message="ScopedSequence scope '" +
                      name +
                      "' must be a non-empty id",
                  )
              }
            @core.ScalarType::Int | @core.ScalarType::Timestamp =>
              match v {
                @driver.SqlValue::Int(i) =>
                  Json::array([
                    Json::string(name),
                    Json::string(scalar_type.as_str()),
                    Json::string(i.to_string()),
                  ])
                _ =>
                  raise @runtime.RuntimeError::ComputationFailed(
                    computation=handle_id,
                    message="ScopedSequence scope '" +
                      name +
                      "' must be an integer",
                  )
              }
            @core.ScalarType::Float =>
              match v {
                @driver.SqlValue::Float(f) => {
                  if f.is_nan() || f.is_inf() {
                    raise @runtime.RuntimeError::ComputationFailed(
                      computation=handle_id,
                      message="ScopedSequence scope '" +
                        name +
                        "' must be a finite float",
                    )
                  }
                  let norm = if f == 0.0 { 0.0 } else { f }
                  Json::array([
                    Json::string(name),
                    Json::string("float"),
                    Json::number(norm),
                  ])
                }
                @driver.SqlValue::Int(i) => {
                  let f = i.to_double()
                  let norm = if f == 0.0 { 0.0 } else { f }
                  Json::array([
                    Json::string(name),
                    Json::string("float"),
                    Json::number(norm),
                  ])
                }
                _ =>
                  raise @runtime.RuntimeError::ComputationFailed(
                    computation=handle_id,
                    message="ScopedSequence scope '" +
                      name +
                      "' must be a finite number",
                  )
              }
            @core.ScalarType::Boolean =>
              match v {
                @driver.SqlValue::Bool(b) =>
                  Json::array([
                    Json::string(name),
                    Json::string("boolean"),
                    Json::boolean(b),
                  ])
                _ =>
                  raise @runtime.RuntimeError::ComputationFailed(
                    computation=handle_id,
                    message="ScopedSequence scope '" +
                      name +
                      "' must be a boolean",
                  )
              }
            @core.ScalarType::Decimal(..) =>
              match v {
                @driver.SqlValue::Decimal(d) =>
                  Json::array([
                    Json::string(name),
                    Json::string("decimal"),
                    Json::string(d.to_string()),
                  ])
                @driver.SqlValue::Text(s) =>
                  Json::array([
                    Json::string(name),
                    Json::string("decimal"),
                    Json::string(s),
                  ])
                @driver.SqlValue::Int(i) =>
                  Json::array([
                    Json::string(name),
                    Json::string("decimal"),
                    Json::string(i.to_string()),
                  ])
                _ =>
                  raise @runtime.RuntimeError::ComputationFailed(
                    computation=handle_id,
                    message="ScopedSequence scope '" +
                      name +
                      "' must be a decimal value",
                  )
              }
            @core.ScalarType::Json =>
              match v {
                @driver.SqlValue::Text(raw_json) => {
                  let parsed = @text.parse_json(raw_json) catch {
                    _ =>
                      raise @runtime.RuntimeError::ComputationFailed(
                        computation=handle_id,
                        message="ScopedSequence scope '" +
                          name +
                          "' contains invalid JSON",
                      )
                  }
                  let canonical = canonicalize_json_for_scope(parsed)
                  Json::array([
                    Json::string(name),
                    Json::string("json"),
                    canonical,
                  ])
                }
                _ =>
                  raise @runtime.RuntimeError::ComputationFailed(
                    computation=handle_id,
                    message="ScopedSequence scope '" +
                      name +
                      "' must be a JSON value",
                  )
              }
            @core.ScalarType::Bytes =>
              match v {
                @driver.SqlValue::Bytes(bs) =>
                  Json::array([
                    Json::string(name),
                    Json::string("bytes"),
                    Json::string(bytes_to_hex(bs)),
                  ])
                _ =>
                  raise @runtime.RuntimeError::ComputationFailed(
                    computation=handle_id,
                    message="ScopedSequence scope '" + name + "' must be bytes",
                  )
              }
          }
      }
    @core.ScopedSequenceScopeItem::RefScope(name~, base_entity~, ..) => {
      let id_str = extract_ref_id_checked(handle_id, name, raw)
      Json::array([
        Json::string(name),
        Json::string("ref"),
        Json::string(base_entity),
        Json::string(id_str),
      ])
    }
  }
}

///|
fn encode_scope_item_json(
  handle_id : String,
  item : @core.ScopedSequenceScopeItem,
  rec : @storage.Record,
  override_path : String?,
) -> Json raise @runtime.RuntimeError {
  match item {
    @core.ScopedSequenceScopeItem::ScalarScope(path~, ..) => {
      let eff_path = override_path.unwrap_or(path)
      let raw = extract_value_from_hydrated_record(rec, eff_path)
      encode_scope_item_value_json(
        handle_id,
        item,
        raw,
        path_hint=Some(eff_path),
      )
    }
    @core.ScopedSequenceScopeItem::RefScope(path~, ..) => {
      let eff_path = override_path.unwrap_or(path)
      let raw = extract_ref_scope_value(rec, eff_path)
      encode_scope_item_value_json(
        handle_id,
        item,
        raw,
        path_hint=Some(eff_path),
      )
    }
  }
}

///|
/// Whether `rec` has something for every item of the scope. A row that has not
/// is counted in no scope.
fn has_scope(
  scope : ArrayView[@core.ScopedSequenceScopeItem],
  rec : @storage.Record,
) -> Bool {
  scope.all(item => {
    let raw = match item {
      ScalarScope(path~, ..) => extract_value_from_hydrated_record(rec, path)
      RefScope(path~, ..) => extract_ref_scope_value(rec, path)
    }
    !(raw is (None | Some(Null)))
  })
}

///|
fn lookup_scope_override_path(
  scope_paths : Array[(String, String)]?,
  scope_name : String,
) -> String? {
  match scope_paths {
    None => None
    Some(pairs) => {
      for pair in pairs {
        if pair.0 == scope_name {
          return Some(pair.1)
        }
      }
      None
    }
  }
}

///|
fn resolve_canonical_scope_json(
  handle_id : String,
  scope : ArrayView[@core.ScopedSequenceScopeItem],
  rec : @storage.Record,
  scope_paths_override~ : Array[(String, String)]? = None,
) -> String raise @runtime.RuntimeError {
  let encoded : Array[Json] = []
  for item in scope {
    let item_name = scope_item_name(item)
    let ov = lookup_scope_override_path(scope_paths_override, item_name)
    encoded.push(encode_scope_item_json(handle_id, item, rec, ov))
  }
  @text.json_text(Json::array(encoded))
}

///|
fn encode_scoped_sequence_key_with_id(
  handle_id : String,
  spec : @core.ScopedSequenceSpec,
  scope_values : Map[String, @driver.SqlValue],
) -> String raise @runtime.RuntimeError {
  let encoded : Array[Json] = []
  for item in spec.scope {
    let item_name = scope_item_name(item)
    let raw = scope_values.get(item_name)
    encoded.push(encode_scope_item_value_json(handle_id, item, raw))
  }
  @text.json_text(Json::array(encoded))
}

///|
/// Encodes a map of scope dimension values (`scope_name -> SqlValue`) into the
/// exact canonical scope JSON array used by `ScopedSequence` counters.
pub fn encode_scoped_sequence_key(
  spec : @core.ScopedSequenceSpec,
  scope_values : Map[String, @driver.SqlValue],
) -> String raise @runtime.RuntimeError {
  let handle_id = if spec.name.length() > 0 {
    "ScopedSequence:" + spec.name
  } else {
    "ScopedSequence"
  }
  encode_scoped_sequence_key_with_id(handle_id, spec, scope_values)
}

///|
/// Encodes a map of scope dimension values (`scope_name -> SqlValue`) into the
/// exact canonical scope JSON array used by this `ScopedSequenceHandle`.
pub fn ScopedSequenceHandle::encode_scope_key(
  self : ScopedSequenceHandle,
  scope_values : Map[String, @driver.SqlValue],
) -> String raise @runtime.RuntimeError {
  encode_scoped_sequence_key_with_id(self.handle_id, self.spec, scope_values)
}

///|
fn expected_scalar_scope_tag(scalar_type : @core.ScalarType) -> String {
  match scalar_type {
    @core.ScalarType::String => "string"
    @core.ScalarType::Id => "id"
    @core.ScalarType::Int => "int"
    @core.ScalarType::Timestamp => "timestamp"
    @core.ScalarType::Float => "float"
    @core.ScalarType::Boolean => "boolean"
    @core.ScalarType::Decimal(..) => "decimal"
    @core.ScalarType::Json => "json"
    @core.ScalarType::Bytes => "bytes"
  }
}

///|
/// Validates a parsed JSON array as a canonical scope array matching `scope`
/// dimension-by-dimension (scalar scope dimensions). Returns `Ok(canonical_json)` or
/// `Err(diagnostic_message)`.
fn try_validate_canonical_scope_array(
  scope : ArrayView[@core.ScopedSequenceScopeItem],
  arr : Array[Json],
) -> Result[String, String] {
  if arr.length() != scope.length() {
    return Err(
      "canonical scope array dimension count mismatch: expected " +
      scope.length().to_string() +
      ", got " +
      arr.length().to_string(),
    )
  }
  let canonical_items : Array[Json] = []
  for i = 0; i < scope.length(); i = i + 1 {
    let item = scope[i]
    let elem = arr[i]
    match elem {
      Array(tuple) =>
        match item {
          @core.ScopedSequenceScopeItem::ScalarScope(name~, scalar_type~, ..) => {
            if tuple.length() != 3 {
              return Err(
                "canonical scalar scope tuple for '" +
                name +
                "' must have 3 elements",
              )
            }
            match (tuple[0], tuple[1]) {
              (String(t_name), String(t_tag)) => {
                if t_name != name {
                  return Err(
                    "canonical scope dimension mismatch at index " +
                    i.to_string() +
                    ": expected '" +
                    name +
                    "', got '" +
                    t_name +
                    "'",
                  )
                }
                let expected_tag = expected_scalar_scope_tag(scalar_type)
                if t_tag != expected_tag {
                  return Err(
                    "canonical scope type tag mismatch for '" +
                    name +
                    "': expected '" +
                    expected_tag +
                    "', got '" +
                    t_tag +
                    "'",
                  )
                }
                match scalar_type {
                  @core.ScalarType::String =>
                    match tuple[2] {
                      String(s) =>
                        canonical_items.push(
                          Json::array([
                            Json::string(name),
                            Json::string("string"),
                            Json::string(s),
                          ]),
                        )
                      _ =>
                        return Err(
                          "canonical scope value for '" +
                          name +
                          "' must be a JSON string",
                        )
                    }
                  @core.ScalarType::Id =>
                    match tuple[2] {
                      String(s) if s.length() > 0 =>
                        canonical_items.push(
                          Json::array([
                            Json::string(name),
                            Json::string("id"),
                            Json::string(s),
                          ]),
                        )
                      _ =>
                        return Err(
                          "canonical scope value for '" +
                          name +
                          "' must be a non-empty id string",
                        )
                    }
                  @core.ScalarType::Int | @core.ScalarType::Timestamp =>
                    match tuple[2] {
                      String(s) =>
                        match @exact_int.from_text(s) {
                          Some(iv) =>
                            canonical_items.push(
                              Json::array([
                                Json::string(name),
                                Json::string(expected_tag),
                                Json::string(iv.to_string()),
                              ]),
                            )
                          None =>
                            return Err(
                              "canonical scope value for '" +
                              name +
                              "' must be a valid integer string",
                            )
                        }
                      _ =>
                        return Err(
                          "canonical scope value for '" +
                          name +
                          "' must be an integer string",
                        )
                    }
                  @core.ScalarType::Float =>
                    match tuple[2] {
                      Number(n, ..) =>
                        if n.is_nan() || n.is_inf() {
                          return Err(
                            "canonical scope value for '" +
                            name +
                            "' must be a finite float",
                          )
                        } else {
                          let norm = if n == 0.0 { 0.0 } else { n }
                          canonical_items.push(
                            Json::array([
                              Json::string(name),
                              Json::string("float"),
                              Json::number(norm),
                            ]),
                          )
                        }
                      _ =>
                        return Err(
                          "canonical scope value for '" +
                          name +
                          "' must be a JSON number",
                        )
                    }
                  @core.ScalarType::Boolean =>
                    match tuple[2] {
                      True =>
                        canonical_items.push(
                          Json::array([
                            Json::string(name),
                            Json::string("boolean"),
                            Json::boolean(true),
                          ]),
                        )
                      False =>
                        canonical_items.push(
                          Json::array([
                            Json::string(name),
                            Json::string("boolean"),
                            Json::boolean(false),
                          ]),
                        )
                      _ =>
                        return Err(
                          "canonical scope value for '" +
                          name +
                          "' must be a JSON boolean",
                        )
                    }
                  @core.ScalarType::Decimal(..) =>
                    match tuple[2] {
                      String(s) if s.length() > 0 => {
                        let parsed = @core.DecimalValue::from_string(s) catch {
                          _ =>
                            return Err(
                              "canonical scope value for '" +
                              name +
                              "' must be a valid decimal string",
                            )
                        }
                        canonical_items.push(
                          Json::array([
                            Json::string(name),
                            Json::string("decimal"),
                            Json::string(parsed.to_string()),
                          ]),
                        )
                      }
                      _ =>
                        return Err(
                          "canonical scope value for '" +
                          name +
                          "' must be a valid decimal string",
                        )
                    }
                  @core.ScalarType::Json =>
                    canonical_items.push(
                      Json::array([
                        Json::string(name),
                        Json::string("json"),
                        canonicalize_json_for_scope(tuple[2]),
                      ]),
                    )
                  @core.ScalarType::Bytes =>
                    match tuple[2] {
                      String(hex) =>
                        match seq_normalize_hex_opt(hex) {
                          Some(norm_hex) =>
                            canonical_items.push(
                              Json::array([
                                Json::string(name),
                                Json::string("bytes"),
                                Json::string(norm_hex),
                              ]),
                            )
                          None =>
                            return Err(
                              "canonical scope value for '" +
                              name +
                              "' must be a valid hex string",
                            )
                        }
                      _ =>
                        return Err(
                          "canonical scope value for '" +
                          name +
                          "' must be a hex string",
                        )
                    }
                }
              }
              _ =>
                return Err(
                  "canonical scope tuple header for '" +
                  name +
                  "' must be strings",
                )
            }
          }
          @core.ScopedSequenceScopeItem::RefScope(name~, base_entity~, ..) => {
            if tuple.length() != 4 {
              return Err(
                "canonical ref scope tuple for '" +
                name +
                "' must have 4 elements",
              )
            }
            match (tuple[0], tuple[1], tuple[2], tuple[3]) {
              (String(t_name), String(t_tag), String(t_entity), String(t_id)) => {
                if t_name != name {
                  return Err(
                    "canonical ref scope dimension mismatch at index " +
                    i.to_string() +
                    ": expected '" +
                    name +
                    "', got '" +
                    t_name +
                    "'",
                  )
                }
                if t_tag != "ref" {
                  return Err(
                    "canonical ref scope type tag mismatch for '" +
                    name +
                    "': expected 'ref', got '" +
                    t_tag +
                    "'",
                  )
                }
                if t_entity != base_entity {
                  return Err(
                    "canonical ref scope entity mismatch for '" +
                    name +
                    "': expected '" +
                    base_entity +
                    "', got '" +
                    t_entity +
                    "'",
                  )
                }
                if t_id.length() == 0 {
                  return Err(
                    "canonical ref scope id for '" +
                    name +
                    "' must be non-empty",
                  )
                }
                canonical_items.push(
                  Json::array([
                    Json::string(name),
                    Json::string("ref"),
                    Json::string(base_entity),
                    Json::string(t_id),
                  ]),
                )
              }
              _ =>
                return Err(
                  "canonical ref scope tuple for '" +
                  name +
                  "' must contain 4 strings",
                )
            }
          }
        }
      _ =>
        return Err(
          "canonical scope array element at index " +
          i.to_string() +
          " must be a JSON array tuple",
        )
    }
  }
  Ok(@text.json_text(Json::array(canonical_items)))
}

///|
fn encode_scope_item_from_json_value(
  handle_id : String,
  item : @core.ScopedSequenceScopeItem,
  val : Json,
) -> Json raise @runtime.RuntimeError {
  match item {
    @core.ScopedSequenceScopeItem::ScalarScope(name~, scalar_type~, ..) =>
      match scalar_type {
        @core.ScalarType::String =>
          match val {
            String(s) =>
              Json::array([
                Json::string(name),
                Json::string("string"),
                Json::string(s),
              ])
            _ =>
              raise @runtime.RuntimeError::ComputationFailed(
                computation=handle_id,
                message="ScopedSequence scope '" + name + "' must be a string",
              )
          }
        @core.ScalarType::Id =>
          match val {
            String(s) if s.length() > 0 =>
              Json::array([
                Json::string(name),
                Json::string("id"),
                Json::string(s),
              ])
            Number(n, repr~) =>
              match seq_json_number_to_exact_int64(n, repr) {
                Some(iv) =>
                  Json::array([
                    Json::string(name),
                    Json::string("id"),
                    Json::string(iv.to_string()),
                  ])
                None =>
                  raise @runtime.RuntimeError::ComputationFailed(
                    computation=handle_id,
                    message="ScopedSequence scope '" +
                      name +
                      "' must be a non-empty id",
                  )
              }
            _ =>
              raise @runtime.RuntimeError::ComputationFailed(
                computation=handle_id,
                message="ScopedSequence scope '" +
                  name +
                  "' must be a non-empty id",
              )
          }
        @core.ScalarType::Int | @core.ScalarType::Timestamp =>
          match val {
            Number(n, repr~) =>
              match seq_json_number_to_exact_int64(n, repr) {
                Some(iv) =>
                  Json::array([
                    Json::string(name),
                    Json::string(scalar_type.as_str()),
                    Json::string(iv.to_string()),
                  ])
                None =>
                  raise @runtime.RuntimeError::ComputationFailed(
                    computation=handle_id,
                    message="ScopedSequence scope '" +
                      name +
                      "' must be an integer",
                  )
              }
            String(s) =>
              match @exact_int.from_text(s.trim().to_owned()) {
                Some(iv) =>
                  Json::array([
                    Json::string(name),
                    Json::string(scalar_type.as_str()),
                    Json::string(iv.to_string()),
                  ])
                None =>
                  raise @runtime.RuntimeError::ComputationFailed(
                    computation=handle_id,
                    message="ScopedSequence scope '" +
                      name +
                      "' must be an integer",
                  )
              }
            _ =>
              raise @runtime.RuntimeError::ComputationFailed(
                computation=handle_id,
                message="ScopedSequence scope '" + name + "' must be an integer",
              )
          }
        @core.ScalarType::Float =>
          match val {
            Number(n, ..) =>
              if n.is_nan() || n.is_inf() {
                raise @runtime.RuntimeError::ComputationFailed(
                  computation=handle_id,
                  message="ScopedSequence scope '" +
                    name +
                    "' must be a finite float",
                )
              } else {
                let norm = if n == 0.0 { 0.0 } else { n }
                Json::array([
                  Json::string(name),
                  Json::string("float"),
                  Json::number(norm),
                ])
              }
            _ =>
              raise @runtime.RuntimeError::ComputationFailed(
                computation=handle_id,
                message="ScopedSequence scope '" +
                  name +
                  "' must be a finite number",
              )
          }
        @core.ScalarType::Boolean =>
          match val {
            True =>
              Json::array([
                Json::string(name),
                Json::string("boolean"),
                Json::boolean(true),
              ])
            False =>
              Json::array([
                Json::string(name),
                Json::string("boolean"),
                Json::boolean(false),
              ])
            _ =>
              raise @runtime.RuntimeError::ComputationFailed(
                computation=handle_id,
                message="ScopedSequence scope '" + name + "' must be a boolean",
              )
          }
        @core.ScalarType::Decimal(..) =>
          match val {
            String(s) => {
              let parsed = @core.DecimalValue::from_string(s.trim().to_owned()) catch {
                _ =>
                  raise @runtime.RuntimeError::ComputationFailed(
                    computation=handle_id,
                    message="ScopedSequence scope '" +
                      name +
                      "' must be a valid decimal value",
                  )
              }
              Json::array([
                Json::string(name),
                Json::string("decimal"),
                Json::string(parsed.to_string()),
              ])
            }
            Number(n, repr~) =>
              if n.is_nan() || n.is_inf() {
                raise @runtime.RuntimeError::ComputationFailed(
                  computation=handle_id,
                  message="ScopedSequence scope '" +
                    name +
                    "' must be a finite decimal value",
                )
              } else {
                let raw_s = match seq_json_number_to_exact_int64(n, repr) {
                  Some(iv) => iv.to_string()
                  None => n.to_string()
                }
                let parsed = @core.DecimalValue::from_string(raw_s) catch {
                  _ =>
                    raise @runtime.RuntimeError::ComputationFailed(
                      computation=handle_id,
                      message="ScopedSequence scope '" +
                        name +
                        "' must be a valid decimal value",
                    )
                }
                Json::array([
                  Json::string(name),
                  Json::string("decimal"),
                  Json::string(parsed.to_string()),
                ])
              }
            _ =>
              raise @runtime.RuntimeError::ComputationFailed(
                computation=handle_id,
                message="ScopedSequence scope '" +
                  name +
                  "' must be a decimal value",
              )
          }
        @core.ScalarType::Json =>
          match val {
            Null =>
              raise @runtime.RuntimeError::ComputationFailed(
                computation=handle_id,
                message="ScopedSequence scope '" + name + "' is missing",
              )
            other =>
              Json::array([
                Json::string(name),
                Json::string("json"),
                canonicalize_json_for_scope(other),
              ])
          }
        @core.ScalarType::Bytes =>
          match val {
            String(hex) =>
              match seq_normalize_hex_opt(hex) {
                Some(norm_hex) =>
                  Json::array([
                    Json::string(name),
                    Json::string("bytes"),
                    Json::string(norm_hex),
                  ])
                None =>
                  raise @runtime.RuntimeError::ComputationFailed(
                    computation=handle_id,
                    message="ScopedSequence scope '" +
                      name +
                      "' must be a valid hex bytes string",
                  )
              }
            _ =>
              raise @runtime.RuntimeError::ComputationFailed(
                computation=handle_id,
                message="ScopedSequence scope '" + name + "' must be bytes",
              )
          }
      }
    @core.ScopedSequenceScopeItem::RefScope(name~, base_entity~, ..) => {
      let id_str = match val {
        String(s) =>
          extract_ref_id_checked(
            handle_id,
            name,
            Some(@driver.SqlValue::Text(s)),
          )
        Number(n, repr~) =>
          match seq_json_number_to_exact_int64(n, repr) {
            Some(iv) => iv.to_string()
            None =>
              raise @runtime.RuntimeError::ComputationFailed(
                computation=handle_id,
                message="ScopedSequence ref scope '" +
                  name +
                  "' must be an id string or integer",
              )
          }
        Object(_) =>
          extract_ref_id_checked(
            handle_id,
            name,
            Some(@driver.SqlValue::Text(@text.json_text(val))),
          )
        Null =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=handle_id,
            message="ScopedSequence ref scope '" + name + "' is missing",
          )
        _ =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=handle_id,
            message="ScopedSequence ref scope '" +
              name +
              "' must be an id string or integer",
          )
      }
      Json::array([
        Json::string(name),
        Json::string("ref"),
        Json::string(base_entity),
        Json::string(id_str),
      ])
    }
  }
}

///|
fn encode_scope_item_from_raw_text(
  handle_id : String,
  item : @core.ScopedSequenceScopeItem,
  raw_text : String,
) -> Json raise @runtime.RuntimeError {
  match item {
    @core.ScopedSequenceScopeItem::ScalarScope(name~, scalar_type~, ..) =>
      match scalar_type {
        @core.ScalarType::String =>
          Json::array([
            Json::string(name),
            Json::string("string"),
            Json::string(raw_text),
          ])
        @core.ScalarType::Id =>
          if raw_text.length() == 0 {
            raise @runtime.RuntimeError::ComputationFailed(
              computation=handle_id,
              message="ScopedSequence scope '" +
                name +
                "' must be a non-empty id",
            )
          } else {
            Json::array([
              Json::string(name),
              Json::string("id"),
              Json::string(raw_text),
            ])
          }
        @core.ScalarType::Int | @core.ScalarType::Timestamp =>
          match @exact_int.from_text(raw_text.trim().to_owned()) {
            Some(iv) =>
              Json::array([
                Json::string(name),
                Json::string(scalar_type.as_str()),
                Json::string(iv.to_string()),
              ])
            None =>
              raise @runtime.RuntimeError::ComputationFailed(
                computation=handle_id,
                message="ScopedSequence scope '" + name + "' must be an integer",
              )
          }
        @core.ScalarType::Float =>
          match seq_parse_finite_double_strict(raw_text) {
            Some(f) =>
              Json::array([
                Json::string(name),
                Json::string("float"),
                Json::number(f),
              ])
            None =>
              raise @runtime.RuntimeError::ComputationFailed(
                computation=handle_id,
                message="ScopedSequence scope '" +
                  name +
                  "' must be a finite float",
              )
          }
        @core.ScalarType::Boolean => {
          let trimmed = raw_text.trim().to_owned()
          if trimmed == "true" {
            Json::array([
              Json::string(name),
              Json::string("boolean"),
              Json::boolean(true),
            ])
          } else if trimmed == "false" {
            Json::array([
              Json::string(name),
              Json::string("boolean"),
              Json::boolean(false),
            ])
          } else {
            raise @runtime.RuntimeError::ComputationFailed(
              computation=handle_id,
              message="ScopedSequence scope '" + name + "' must be a boolean",
            )
          }
        }
        @core.ScalarType::Decimal(..) => {
          let trimmed = raw_text.trim().to_owned()
          let parsed = @core.DecimalValue::from_string(trimmed) catch {
            _ =>
              raise @runtime.RuntimeError::ComputationFailed(
                computation=handle_id,
                message="ScopedSequence scope '" +
                  name +
                  "' must be a valid decimal value",
              )
          }
          Json::array([
            Json::string(name),
            Json::string("decimal"),
            Json::string(parsed.to_string()),
          ])
        }
        @core.ScalarType::Json => {
          let parsed = @text.parse_json(raw_text) catch {
            _ =>
              raise @runtime.RuntimeError::ComputationFailed(
                computation=handle_id,
                message="ScopedSequence scope '" +
                  name +
                  "' contains invalid JSON",
              )
          }
          Json::array([
            Json::string(name),
            Json::string("json"),
            canonicalize_json_for_scope(parsed),
          ])
        }
        @core.ScalarType::Bytes =>
          match seq_normalize_hex_opt(raw_text.trim().to_owned()) {
            Some(norm_hex) =>
              Json::array([
                Json::string(name),
                Json::string("bytes"),
                Json::string(norm_hex),
              ])
            None =>
              raise @runtime.RuntimeError::ComputationFailed(
                computation=handle_id,
                message="ScopedSequence scope '" +
                  name +
                  "' must be a valid hex bytes string",
              )
          }
      }
    @core.ScopedSequenceScopeItem::RefScope(name~, base_entity~, ..) => {
      if raw_text.length() == 0 {
        raise @runtime.RuntimeError::ComputationFailed(
          computation=handle_id,
          message="ScopedSequence ref scope '" +
            name +
            "' must be a non-empty id",
        )
      }
      Json::array([
        Json::string(name),
        Json::string("ref"),
        Json::string(base_entity),
        Json::string(raw_text),
      ])
    }
  }
}

///|
/// Single authoritative normalizer turning a caller-supplied `scope_key` string
/// into the exact canonical scope JSON array used by `ScopedSequence` counters:
/// 1. Empty scope (`scope.length() == 0`): accepts `""` or `"[]"`, returns `"[]"`.
/// 2. Canonical JSON array (as produced by `encode_scope_key`): validates dimension count,
///    names, type tags, `base_entity`, and value types, returning canonical JSON.
/// 3. JSON object `{"scope_name": value, ...}`: validates exact declared dimensions and
///    types in `scope` order, returning canonical JSON.
/// 4. Single-dimension raw scalar/ID text: encodes per `scope[0]`'s declared type.
/// Any malformed, mistyped, unknown-key, or missing-dimension `scope_key` fails fast
/// with `RuntimeError::ComputationFailed`.
fn normalize_scope_key_for_spec(
  handle_id : String,
  scope : ArrayView[@core.ScopedSequenceScopeItem],
  scope_key : String,
) -> String raise @runtime.RuntimeError {
  let trimmed = scope_key.trim().to_owned()
  // Case 2: empty scope
  if scope.length() == 0 {
    if scope_key == "" || trimmed == "[]" {
      return "[]"
    }
    raise @runtime.RuntimeError::ComputationFailed(
      computation=handle_id,
      message="ScopedSequence with empty scope only accepts \"\" or \"[]\" as scope_key, got '" +
        scope_key +
        "'",
    )
  }
  if scope_key.length() == 0 {
    raise @runtime.RuntimeError::ComputationFailed(
      computation=handle_id,
      message="ScopedSequence scope_key cannot be empty for non-empty scope",
    )
  }

  let is_single_json_scope = match scope {
    [
      @core.ScopedSequenceScopeItem::ScalarScope(
        scalar_type=@core.ScalarType::Json,
        ..
      ),
    ] => true
    _ => false
  }

  // Case 1: canonical JSON array
  if trimmed.has_prefix("[") {
    let parsed_arr : Array[Json]? = match
      (@text.parse_json(trimmed) catch { _ => Json::null() }) {
      Array(arr) => Some(arr)
      _ => None
    }
    match parsed_arr {
      Some(arr) =>
        match try_validate_canonical_scope_array(scope, arr) {
          Ok(canonical) => return canonical
          Err(reason) => {
            if scope.length() > 1 {
              raise @runtime.RuntimeError::ComputationFailed(
                computation=handle_id,
                message="Invalid ScopedSequence scope_key: " + reason,
              )
            }
            if !is_single_json_scope {
              // Reject empty "[]" and malformed canonical array-of-arrays "[[...]]"
              // rather than silently treating them as raw scalar text.
              let looks_like_canonical_array = arr.length() == 0 ||
                (match arr[0] {
                  Array(_) => true
                  _ => false
                })
              if looks_like_canonical_array {
                raise @runtime.RuntimeError::ComputationFailed(
                  computation=handle_id,
                  message="Invalid ScopedSequence scope_key: " + reason,
                )
              }
            } else {
              // Single Json scope: still reject obvious wrong canonical tuple shapes
              // like `[["wrong_name","json",...]]` or multi-element canonical arrays.
              let looks_like_wrong_canonical = arr.length() > 0 &&
                (match arr[0] {
                  Array(inner) if inner.length() == 3 =>
                    match (inner[0], inner[1]) {
                      (String(_), String("json")) => true
                      _ => false
                    }
                  _ => false
                })
              if looks_like_wrong_canonical {
                raise @runtime.RuntimeError::ComputationFailed(
                  computation=handle_id,
                  message="Invalid ScopedSequence scope_key: " + reason,
                )
              }
            }
          }
        }
      None =>
        if scope.length() > 1 {
          raise @runtime.RuntimeError::ComputationFailed(
            computation=handle_id,
            message="Invalid ScopedSequence multi-dimension scope_key JSON array: " +
              scope_key,
          )
        }
    }
  }

  // Case 4: JSON object `{"scope_name": value, ...}`
  if trimmed.has_prefix("{") {
    let parsed_obj : Map[String, Json]? = match
      (@text.parse_json(trimmed) catch { _ => Json::null() }) {
      Object(obj) => Some(obj)
      _ => None
    }
    match parsed_obj {
      Some(obj) => {
        if is_single_json_scope {
          let single_name = scope_item_name(scope[0])
          if obj.length() == 1 && obj.contains(single_name) {
            match obj.get(single_name) {
              Some(v) =>
                return @text.json_text(
                  Json::array([
                    encode_scope_item_from_json_value(handle_id, scope[0], v),
                  ]),
                )
              None => ()
            }
          } else {
            return @text.json_text(
              Json::array([
                Json::array([
                  Json::string(single_name),
                  Json::string("json"),
                  canonicalize_json_for_scope(Json::object(obj)),
                ]),
              ]),
            )
          }
        }
        // Reject unknown keys to fail fast on typos or mismatched scope definitions.
        let allowed_names : Map[String, Bool] = Map([])
        for item in scope {
          allowed_names.set(scope_item_name(item), true)
        }
        let mut unknown_key : String? = None
        obj.each(fn(k, _v) {
          if !allowed_names.contains(k) && unknown_key is None {
            unknown_key = Some(k)
          }
        })
        match unknown_key {
          Some(uk) =>
            raise @runtime.RuntimeError::ComputationFailed(
              computation=handle_id,
              message="ScopedSequence scope_key JSON object contains unknown scope dimension '" +
                uk +
                "'",
            )
          None => ()
        }
        let encoded : Array[Json] = []
        for item in scope {
          let item_name = scope_item_name(item)
          match obj.get(item_name) {
            None | Some(Null) =>
              raise @runtime.RuntimeError::ComputationFailed(
                computation=handle_id,
                message="ScopedSequence scope_key JSON object is missing dimension '" +
                  item_name +
                  "'",
              )
            Some(v) =>
              encoded.push(
                encode_scope_item_from_json_value(handle_id, item, v),
              )
          }
        }
        return @text.json_text(Json::array(encoded))
      }
      None =>
        if scope.length() > 1 {
          raise @runtime.RuntimeError::ComputationFailed(
            computation=handle_id,
            message="Invalid ScopedSequence multi-dimension scope_key JSON object: " +
              scope_key,
          )
        }
    }
  }

  // Case 3: single-dimension raw scalar/ID text
  if scope.length() == 1 {
    return @text.json_text(
      Json::array([
        encode_scope_item_from_raw_text(handle_id, scope[0], scope_key),
      ]),
    )
  }

  raise @runtime.RuntimeError::ComputationFailed(
    computation=handle_id,
    message="ScopedSequence multi-dimension scope_key must be a canonical JSON array or JSON object with all declared scope dimensions",
  )
}

///|
fn collect_scope_hydrate_paths(
  scope : ArrayView[@core.ScopedSequenceScopeItem],
  match_exp : @core.BoolExp?,
  scope_paths_override~ : Array[(String, String)]? = None,
  extra_path~ : String? = None,
) -> Array[String] {
  let paths : Array[String] = []
  for item in scope {
    match item {
      @core.ScopedSequenceScopeItem::ScalarScope(name~, path~, ..) => {
        let eff = lookup_scope_override_path(scope_paths_override, name).unwrap_or(
          path,
        )
        push_unique_str(paths, eff)
      }
      @core.ScopedSequenceScopeItem::RefScope(name~, path~, ..) => {
        let eff = lookup_scope_override_path(scope_paths_override, name).unwrap_or(
          path,
        )
        push_unique_str(paths, eff)
        if !eff.has_suffix(".id") {
          push_unique_str(paths, eff + ".id")
        }
      }
    }
  }
  match match_exp {
    Some(expr) =>
      for rk in expr.referenced_keys() {
        push_unique_str(paths, rk)
      }
    None => ()
  }
  match extra_path {
    Some(p) => push_unique_str(paths, p)
    None => ()
  }
  paths
}

///|
/// Evaluates `expr` against a single persisted record `(record_name, rid)` inside
/// `ctx.tx` with full SQL 3VL fidelity (local columns, JSON dot-paths, to-one/to-many
/// relation hops, relation `source.*`/`target.*`, and ordered `Null` comparisons).
async fn record_matches_bool_exp_in_tx(
  ctx : @runtime.ComputationContext,
  record_name : String,
  hydrated_rec : @storage.Record,
  rid : String,
  expr : @core.BoolExp,
) -> Bool raise @runtime.RuntimeError {
  let tm = ctx.table_map(@kernel.Cap::mint())
  if tm.is_relation_or_relation_view(record_name) {
    let (source_entity, target_entity) = resolve_relation_logical_endpoints(
      tm, record_name,
    )
    let src_ids : Array[String] = match
      record_field_id(hydrated_rec, "source_id") {
      Some(sid) => [sid]
      None => []
    }
    let tgt_ids : Array[String] = match
      record_field_id(hydrated_rec, "target_id") {
      Some(tid) => [tid]
      None => []
    }
    let pre = precompute_unbound_relation_nested_atoms(
      ctx, source_entity, src_ids, target_entity, tgt_ids, expr,
    )
    let sid = if src_ids.length() > 0 { src_ids[0] } else { "" }
    let tid = if tgt_ids.length() > 0 { tgt_ids[0] } else { "" }
    let wrapped = wrap_link_record_prefixes(hydrated_rec)
    let mut atom_idx : Int32 = 0
    eval_bool_exp_with_atom_eval(
      expr,
      fn(atom) {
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
        eval_match_op_tri(extract_field_from_record(wrapped, atom.key), atom.op)
      },
      lookup_field=Some(fn(k) { extract_field_from_record(wrapped, k) }),
    )
  } else if bool_exp_all_atoms_sql_compilable(tm, record_name, expr) {
    let compiled = @storage.bool_exp_to_match_exp(expr)
    let combined = @storage.MatchExp::And(
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
      compiled,
    )
    ctx.find_one(record_name, combined) is Some(_)
  } else {
    let pre = precompute_entity_atoms(ctx, record_name, [rid], expr)
    let mut atom_idx : Int32 = 0
    eval_bool_exp_with_atom_eval(
      expr,
      fn(atom) {
        let cur = atom_idx
        atom_idx = atom_idx + 1
        if cur < pre.length() {
          match pre[cur] {
            Some(sets) => return lookup_precomputed_atom_tri(sets, rid)
            None => ()
          }
        }
        eval_match_op_tri(
          extract_field_from_record(hydrated_rec, atom.key),
          atom.op,
        )
      },
      lookup_field=Some(fn(k) { extract_field_from_record(hydrated_rec, k) }),
    )
  }
}

///|
/// The number a row was given, as the counter counts it: the whole number that
/// is not greater.
fn validate_manual_sequence_value(
  handle_id : String,
  host_entity : String,
  host_property : String,
  val : @driver.SqlValue,
) -> Int64 raise @runtime.RuntimeError {
  match val {
    @driver.SqlValue::Int(n) => n
    @driver.SqlValue::Float(f) =>
      if f.is_nan() || f.is_inf() {
        raise @runtime.RuntimeError::ComputationFailed(
          computation=handle_id,
          message="ScopedSequence property " +
            host_entity +
            "." +
            host_property +
            " manual value must be a finite number",
        )
      } else if f >= 9223372036854775808.0 {
        // 2^63: no number of the sequence would be beyond it.
        raise @runtime.RuntimeError::ComputationFailed(
          computation=handle_id,
          message="ScopedSequence property " +
            host_entity +
            "." +
            host_property +
            " manual value is beyond the numbers a sequence counts",
        )
      } else if f < -9223372036854775808.0 {
        -9223372036854775807L - 1L
      } else {
        f.floor().to_int64()
      }
    _ =>
      raise @runtime.RuntimeError::ComputationFailed(
        computation=handle_id,
        message="ScopedSequence property " +
          host_entity +
          "." +
          host_property +
          " manual value must be a finite number",
      )
  }
}

///|
/// The number of a row that is there already, as the counter counts it. `None`:
/// it is no number. One beyond all numbers of a sequence is the last of them:
/// the row was not refused when it was written, and is not now.
fn number_there(value : @driver.SqlValue) -> Int64? {
  match value {
    Int(n) => Some(n)
    Float(f) if f.is_nan() || f.is_inf() => None
    Float(f) if f >= 9223372036854775808.0 => Some(9223372036854775807L)
    Float(f) if f < -9223372036854775808.0 => Some(-9223372036854775807L - 1L)
    Float(f) => Some(f.floor().to_int64())
    _ => None
  }
}

///|
async fn compute_seed_from_initializer_for_spec(
  handle_id : String,
  spec : @core.ScopedSequenceSpec,
  ctx : @runtime.ComputationContext,
  init : @core.ScopedSequenceInitializer,
  target_scope_json : String,
) -> Int64? raise @runtime.RuntimeError {
  let tm = ctx.table_map(@kernel.Cap::mint())
  let init_paths = collect_scope_hydrate_paths(
    spec.scope,
    init.match_exp,
    scope_paths_override=Some([..init.scope_paths]),
    extra_path=Some(init.value_path),
  )
  let rows = if tm.is_relation_or_relation_view(init.record_name) {
    filter_relation_records_in_tx(
      ctx,
      init.record_name,
      init_paths,
      init.match_exp,
    )
  } else {
    filter_entity_records_in_tx(
      ctx,
      init.record_name,
      init_paths,
      init.match_exp,
    )
  }
  let mut max_val : Int64? = None
  for row in rows {
    let row_scope_opt : String? = Some(
      resolve_canonical_scope_json(
        handle_id,
        spec.scope,
        row,
        scope_paths_override=Some([..init.scope_paths]),
      ),
    ) catch {
      _ => None
    }
    match row_scope_opt {
      Some(row_scope) if row_scope == target_scope_json => {
        let num_opt : Int64? = match
          extract_value_from_hydrated_record(row, init.value_path) {
          Some(value) => number_there(value)
          None => None
        }
        match num_opt {
          Some(v) =>
            match max_val {
              None => max_val = Some(v)
              Some(cur) => if v > cur { max_val = Some(v) }
            }
          None => ()
        }
      }
      _ => ()
    }
  }
  max_val
}

///|
/// Validates `spec` & `count` and returns the overflow-checked `total_delta = spec.step * count`.
fn validate_sequence_reserve_params(
  handle_id : String,
  spec : @core.ScopedSequenceSpec,
  count : Int32,
) -> Int64 raise @runtime.RuntimeError {
  if spec.name.length() == 0 {
    raise @runtime.RuntimeError::ComputationFailed(
      computation=handle_id,
      message="ScopedSequence requires a non-empty name",
    )
  }
  if spec.step <= 0L {
    raise @runtime.RuntimeError::ComputationFailed(
      computation=handle_id,
      message="ScopedSequence '" +
        spec.name +
        "' step must be strictly positive (> 0)",
    )
  }
  if count <= 0 {
    raise @runtime.RuntimeError::ComputationFailed(
      computation=handle_id,
      message="ScopedSequence '" +
        spec.name +
        "' reserve count must be strictly positive (> 0), got " +
        count.to_string(),
    )
  }
  let int64_max : Int64 = 9223372036854775807L
  let int64_min : Int64 = -9223372036854775807L - 1L
  if spec.initial_value < int64_min + spec.step {
    raise @runtime.RuntimeError::ComputationFailed(
      computation=handle_id,
      message="ScopedSequence '" +
        spec.name +
        "' initial_value - step underflows Int64",
    )
  }
  let count64 = count.to_int64()
  if spec.step > int64_max / count64 {
    raise @runtime.RuntimeError::ComputationFailed(
      computation=handle_id,
      message="ScopedSequence '" +
        spec.name +
        "' step * count overflows Int64 (step=" +
        spec.step.to_string() +
        ", count=" +
        count.to_string() +
        ")",
    )
  }
  spec.step * count64
}

///|
/// The sequence `ctx` runs for, which has to be `given`.
fn declared_sequence_of(
  ctx : @runtime.ComputationContext,
  given : @core.ScopedSequenceSpec,
) -> @core.ScopedSequenceSpec raise @runtime.RuntimeError {
  let declared = ctx.declared_sequence()
  guard declared is Some(spec) && declared == Some(given) else {
    raise @runtime.RuntimeError::DerivedFieldWriteForbidden(
      entity=@storage.real_dictionary_table_name,
      field=@storage.internal_state_namespace(SequenceCounter, given.name),
    )
  }
  spec
}

///|
/// What the counter of a scope that has none yet stands at.
async fn seed_of_new_scope(
  handle_id : String,
  spec : @core.ScopedSequenceSpec,
  ctx : @runtime.ComputationContext,
  canonical_scope_json : String,
) -> Int64 raise @runtime.RuntimeError {
  let mut at = spec.initial_value - spec.step
  if spec.initialize_from is Some(init) &&
    compute_seed_from_initializer_for_spec(
      handle_id, spec, ctx, init, canonical_scope_json,
    )
    is Some(max_existing) &&
    max_existing > at {
    at = max_existing
  }
  // The counter earlier versions had for this scope, under another text of its numbers, is there
  // for other scopes too: they are left out some numbers, and none is given twice.
  for scope_json in @text.json_texts_of_earlier_versions(canonical_scope_json) {
    if ctx.get_internal_state(SequenceCounter(scope_json~)) is Some(Int(older)) &&
      older > at {
      at = older
    }
  }
  at
}

///|
/// Moves the counter of a scope up to `number`, which a row was given, so that
/// the numbers allocated from then on are beyond it. A counter that is there
/// already stays; it never goes down.
async fn pass_number_in_tx(
  handle_id : String,
  given : @core.ScopedSequenceSpec,
  ctx : @runtime.ComputationContext,
  canonical_scope_json : String,
  number : Int64,
) -> Unit raise @runtime.RuntimeError {
  let spec = declared_sequence_of(ctx, given)
  ignore(validate_sequence_reserve_params(handle_id, spec, 1))
  let counter = @storage.InternalStateSlot::SequenceCounter(
    scope_json=canonical_scope_json,
  )
  if ctx.get_internal_state(counter) is Some(Int(at)) && at >= number {
    return
  }
  // Another transaction may have moved it since: it is looked at again, and kept
  // from the others until this one ends.
  let next = match ctx.lock_internal_state(counter) {
    Some(Int(at)) if at >= number => return
    Some(Int(_)) => number
    _ => {
      let seed = seed_of_new_scope(handle_id, spec, ctx, canonical_scope_json)
      if seed > number {
        seed
      } else {
        number
      }
    }
  }
  ctx.set_internal_state(@kernel.Cap::mint(), counter, Int(next))
}

///|
/// Shared transactional sequence allocator used identically by single-record creation
/// (`count = 1`) and batch range reservation (`count >= 1`).
/// Returns `(start_val, end_val)` where `end_val == start_val + spec.step * (count - 1)`.
///
/// Every number of a sequence is given out here, so here the sequence must be
/// the one `ctx` runs for and `given` what the schema declares of it: whoever
/// built the handle, or called for the reservation, chose neither. Raises
/// `DerivedFieldWriteForbidden` before anything is read or written otherwise.
/// From there on only the declared one is read: `given` is the caller's, which
/// can still change its arrays.
async fn allocate_steps_in_tx_for_spec(
  handle_id : String,
  given : @core.ScopedSequenceSpec,
  ctx : @runtime.ComputationContext,
  canonical_scope_json : String,
  count : Int32,
) -> (Int64, Int64) raise @runtime.RuntimeError {
  let spec = declared_sequence_of(ctx, given)
  let total_delta = validate_sequence_reserve_params(handle_id, spec, count)
  let int64_max : Int64 = 9223372036854775807L
  let counter = @storage.InternalStateSlot::SequenceCounter(
    scope_json=canonical_scope_json,
  )
  let existing = ctx.get_internal_state(counter)
  let mut seeded_by_concurrent_tx = false
  match existing {
    Some(@driver.SqlValue::Int(cur)) =>
      if cur > int64_max - total_delta {
        raise @runtime.RuntimeError::SequenceExhausted(
          sequence=spec.name,
          scope=canonical_scope_json,
        )
      }
    _ => {
      let seed_before_first = seed_of_new_scope(
        handle_id, spec, ctx, canonical_scope_json,
      )
      if seed_before_first > int64_max - total_delta {
        raise @runtime.RuntimeError::SequenceExhausted(
          sequence=spec.name,
          scope=canonical_scope_json,
        )
      }
      // Step A: Atomic first-write seed via INSERT ... ON CONFLICT ("key") DO NOTHING.
      // Concurrent racers on a brand-new scope block on the PK lock until the first
      // transaction commits (returning false) or rolls back (letting the next racer seed).
      let inserted_seed = ctx.atomic_compare_and_set_internal_state(
        counter,
        @driver.SqlValue::Null,
        @driver.SqlValue::Int(seed_before_first),
        default_value=Some(@driver.SqlValue::Null),
      )
      if !inserted_seed {
        seeded_by_concurrent_tx = true
      }
    }
  }

  // Step B: Single row-locked atomic increment returning the exact end value of the range.
  let next_val = ctx.atomic_increment_internal_state(
    counter,
    @driver.SqlValue::Int(total_delta),
  ) catch {
    @runtime.RuntimeError::Storage(@storage.StorageError::InvalidRecord(msg)) if seeded_by_concurrent_tx =>
      // Under PostgreSQL SERIALIZABLE isolation, a concurrent transaction may have
      // committed the brand-new counter row after this snapshot began, causing Step B's
      // UPDATE to see 0 rows in the stale snapshot. Surface as RetryableWriteConflict
      // so retryable transactions retry cleanly.
      raise @runtime.RuntimeError::RetryableWriteConflict(
        reason="ScopedSequence '" +
          spec.name +
          "' concurrent scope initialization conflict: " +
          msg,
      )
    err => raise err
  }
  match next_val {
    @driver.SqlValue::Int(end_val) => {
      let count64 = count.to_int64()
      let span = spec.step * (count64 - 1L)
      let start_val = end_val - span
      (start_val, end_val)
    }
    _ =>
      raise @runtime.RuntimeError::ComputationFailed(
        computation=handle_id,
        message="ScopedSequence '" +
          spec.name +
          "' atomic increment returned non-integer value",
      )
  }
}

///|
async fn allocate_reserved_range_in_tx(
  handle_id : String,
  spec : @core.ScopedSequenceSpec,
  ctx : @runtime.ComputationContext,
  canonical_scope_json : String,
  count : Int32,
) -> ReservedSequenceRange raise @runtime.RuntimeError {
  let (start_val, end_val) = allocate_steps_in_tx_for_spec(
    handle_id, spec, ctx, canonical_scope_json, count,
  )
  {
    sequence_name: spec.name,
    scope_key: canonical_scope_json,
    start: start_val,
    end: end_val,
    step: spec.step,
    count,
  }
}

///|
fn retryable_sequence_error_detail(err : @runtime.RuntimeError) -> String? {
  match err {
    @runtime.RuntimeError::RetryableWriteConflict(reason~) => Some(reason)
    @runtime.RuntimeError::Driver(
      @driver.DriverError::RetryableConflict(message~, ..),
    ) => Some(message)
    @runtime.RuntimeError::Storage(
      @storage.StorageError::Driver(
        @driver.DriverError::RetryableConflict(message~, ..),
      ),
    ) => Some(message)
    _ => None
  }
}

///|
async fn ScopedSequenceHandle::allocate_next_in_tx(
  self : ScopedSequenceHandle,
  ctx : @runtime.ComputationContext,
  canonical_scope_json : String,
) -> Int64 raise @runtime.RuntimeError {
  let (_start, end_val) = allocate_steps_in_tx_for_spec(
    self.handle_id,
    self.spec,
    ctx,
    canonical_scope_json,
    1,
  )
  end_val
}

///|
/// Reserves a contiguous block of `count` sequence numbers for `scope_key` inside
/// the caller's active transaction. Shares the exact same
/// canonical counter key, `initialize_from` seeding, and atomic increment path as
/// single-record creation so mixed single + batch allocations are contiguous and
/// strictly non-overlapping.
pub async fn ScopedSequenceHandle::reserve_sequence_range_in_tx(
  self : ScopedSequenceHandle,
  ctx : @runtime.ComputationContext,
  scope_key : String,
  count : Int32,
) -> ReservedSequenceRange raise @runtime.RuntimeError {
  ensure_non_reenterable_host(
    self.handle_id,
    self.spec.name,
    self.host_entity,
    self.host_property,
    ctx.table_map(@kernel.Cap::mint()),
  )
  let canonical_scope_json = normalize_scope_key_for_spec(
    self.handle_id,
    self.spec.scope,
    scope_key,
  )
  allocate_reserved_range_in_tx(
    self.handle_id,
    self.spec,
    ctx,
    canonical_scope_json,
    count,
  )
}

///|
/// The computation that numbers by `spec`, for a reservation outside any
/// computation. Raises `ComputationFailed` when the schema declares no sequence
/// of that name or declares it differently.
fn owner_of_declared_sequence(
  handle_id : String,
  schema : @core.Schema,
  spec : @core.ScopedSequenceSpec,
) -> @runtime.ComputationOwner raise @runtime.RuntimeError {
  guard @runtime.ComputationOwner::of_sequence(schema, spec) is Some(owner) else {
    raise @runtime.RuntimeError::ComputationFailed(
      computation=handle_id,
      message="ScopedSequence '" +
        spec.name +
        "' is not declared with this specification in the schema",
    )
  }
  owner
}

///|
/// Reserves a contiguous block of `count` sequence numbers for `scope_key` in a
/// standalone retryable database transaction. The sequence must be one the
/// schema of `storage` declares, exactly as this handle has it.
pub async fn ScopedSequenceHandle::reserve_sequence_range(
  self : ScopedSequenceHandle,
  storage : @storage.ERStorage,
  driver : &@driver.DatabaseDriver,
  scope_key : String,
  count : Int32,
) -> ReservedSequenceRange raise @runtime.RuntimeError {
  ensure_non_reenterable_host(
    self.handle_id,
    self.spec.name,
    self.host_entity,
    self.host_property,
    storage.table_map(@kernel.Cap::mint()),
  )
  let canonical_scope_json = normalize_scope_key_for_spec(
    self.handle_id,
    self.spec.scope,
    scope_key,
  )
  let _ = validate_sequence_reserve_params(self.handle_id, self.spec, count)
  let owner = owner_of_declared_sequence(
    self.handle_id,
    storage.schema,
    self.spec,
  )
  let max_attempts : Int32 = 6
  for attempt = 1; ; attempt = attempt + 1 {
    // `with_transaction` ends the transaction also when this call is cancelled,
    // which no `catch` here would see.
    return @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(tx) {
      let ctx = @runtime.ComputationContext::new(
        @kernel.Cap::mint(),
        storage~,
        tx~,
        now_ms=@driver.current_time_ms(),
        active_owner=Some(owner),
      )
      allocate_reserved_range_in_tx(
        self.handle_id,
        self.spec,
        ctx,
        canonical_scope_json,
        count,
      )
    }) catch {
      err => {
        let rt_err = match err {
          @driver.DriverError::_ as err => @runtime.RuntimeError::Driver(err)
          @runtime.RuntimeError::_ as err => err
          err =>
            @runtime.RuntimeError::ComputationFailed(
              computation=self.handle_id,
              message="\{err}",
            )
        }
        if attempt < max_attempts &&
          retryable_sequence_error_detail(rt_err) is Some(_) {
          continue attempt + 1
        }
        raise rt_err
      }
    }
  }
}

///|
/// Package-level convenience entry reserving a contiguous block of `count` sequence
/// numbers via `controller`'s retryable framework transaction engine. `spec` must
/// be a sequence the controller's schema declares, exactly as it declares it.
pub async fn reserve_sequence_range(
  controller : @runtime.Controller,
  spec : @core.ScopedSequenceSpec,
  scope_key : String,
  count : Int32,
) -> ReservedSequenceRange raise @runtime.RuntimeError {
  let handle_id = if spec.name.length() > 0 {
    "ScopedSequence:" + spec.name
  } else {
    "ScopedSequence"
  }
  let canonical_scope_json = normalize_scope_key_for_spec(
    handle_id,
    spec.scope,
    scope_key,
  )
  let _ = validate_sequence_reserve_params(handle_id, spec, count)
  let storage = controller.storage(@kernel.Cap::mint())
  let owner = owner_of_declared_sequence(handle_id, storage.schema, spec)
  controller
  .run_in_retryable_framework_transaction(
    @kernel.Cap::mint(),
    "reserve_sequence_range:" + spec.name,
    async fn(tx, _iso, _attempt, _records) {
      let ctx = @runtime.ComputationContext::new(
        @kernel.Cap::mint(),
        storage~,
        tx~,
        now_ms=controller.now_ms(),
        active_owner=Some(owner),
      )
      allocate_reserved_range_in_tx(
        handle_id, spec, ctx, canonical_scope_json, count,
      )
    },
  )
  .then(done => done.0)
}

///|
pub impl @runtime.ComputationHandle for ScopedSequenceHandle with fn id(self) {
  self.handle_id
}

///|
pub impl @runtime.ComputationHandle for ScopedSequenceHandle with fn target(
  self,
) {
  self.target_scope
}

///|
pub impl @runtime.ComputationHandle for ScopedSequenceHandle with fn kind(_self) {
  @runtime.ComputationKind::EventBased
}

///|
pub impl @runtime.ComputationHandle for ScopedSequenceHandle with fn data_dep_sources(
  _self,
) {
  []
}

///|
fn event_record_non_null_prop(
  rec_opt : @storage.Record?,
  prop : String,
) -> @driver.SqlValue? {
  match rec_opt {
    Some(rec) =>
      match rec.get(prop) {
        None | Some(@driver.SqlValue::Null) => None
        Some(v) => Some(v)
      }
    None => None
  }
}

///|
pub impl @runtime.ComputationHandle for ScopedSequenceHandle with fn event_dep_sources(
  self,
) {
  [self.host_entity]
}

///|
pub impl @runtime.ComputationHandle for ScopedSequenceHandle with fn plan_incremental(
  _self,
  _event,
) {
  @runtime.IncrementalPlan::Skip(
    "ScopedSequence executes via Phase A compute_full and Phase B apply_event",
  )
}

///|
pub impl @runtime.ComputationHandle for ScopedSequenceHandle with fn resolve_target_ids(
  self,
  ctx,
  event,
) {
  ensure_non_reenterable_host(
    self.handle_id,
    self.spec.name,
    self.host_entity,
    self.host_property,
    ctx.table_map(@kernel.Cap::mint()),
  )
  if event.record_id.length() == 0 {
    return []
  }
  if event.kind == @core.MutationEventKind::Create &&
    event.record_name == self.host_entity {
    return [event.record_id]
  }
  []
}

///|
pub impl @runtime.ComputationHandle for ScopedSequenceHandle with fn compute_full(
  self,
  ctx,
  host_id,
) {
  ensure_non_reenterable_host(
    self.handle_id,
    self.spec.name,
    self.host_entity,
    self.host_property,
    ctx.table_map(@kernel.Cap::mint()),
  )
  let rid = match host_id {
    Some(id) if id.length() > 0 => id
    _ => {
      self.trace.record_skip()
      return @runtime.ComputationOutput::Skip
    }
  }
  let hydrate_paths = collect_scope_hydrate_paths(
    self.spec.scope,
    self.spec.match_exp,
  )
  let host_rec = match
    load_property_host_record(ctx, self.host_entity, rid, hydrate_paths) {
    Some(r) => r
    None => {
      self.trace.record_skip()
      return @runtime.ComputationOutput::Skip
    }
  }
  match self.spec.match_exp {
    Some(expr) => {
      let matched = record_matches_bool_exp_in_tx(
        ctx,
        self.host_entity,
        host_rec,
        rid,
        expr,
      )
      if !matched {
        self.trace.record_skip()
        return @runtime.ComputationOutput::Skip
      }
    }
    None => ()
  }
  let canonical_scope_json = self.scope_of_row(host_rec, rid)
  let allocated = self.allocate_next_in_tx(ctx, canonical_scope_json)
  self.trace.record_full_recompute()
  @runtime.ComputationOutput::Value(@driver.SqlValue::Int(allocated))
}

///|
pub impl @runtime.ComputationHandle for ScopedSequenceHandle with fn compute_incremental(
  self,
  ctx,
  _event,
  _host_id,
  _last_value,
) {
  ensure_non_reenterable_host(
    self.handle_id,
    self.spec.name,
    self.host_entity,
    self.host_property,
    ctx.table_map(@kernel.Cap::mint()),
  )
  self.trace.record_skip()
  @runtime.ComputationOutput::Skip
}

///|
async fn ScopedSequenceHandle::matches_spec_for_event(
  self : ScopedSequenceHandle,
  ctx : @runtime.ComputationContext,
  event : @storage.RecordMutationEvent,
  rid : String,
) -> Bool raise @runtime.RuntimeError {
  match self.spec.match_exp {
    None => true
    Some(expr) => {
      let hydrate_paths = collect_scope_hydrate_paths(
        self.spec.scope,
        self.spec.match_exp,
      )
      match
        load_property_host_record(ctx, self.host_entity, rid, hydrate_paths) {
        Some(db_rec) =>
          record_matches_bool_exp_in_tx(
            ctx,
            self.host_entity,
            db_rec,
            rid,
            expr,
          )
        None =>
          match event.record {
            Some(ev_rec) => eval_record_bool_exp(expr, ev_rec)
            None => false
          }
      }
    }
  }
}

///|
/// The numbers rows were given are passed before any is allocated.
pub impl @runtime.ComputationHandle for ScopedSequenceHandle with fn applies_creations_first(
  _self,
) {
  true
}

///|
/// `rows` with what `paths` names of other rows, those that match the condition
/// of the sequence only.
async fn ScopedSequenceHandle::numbered_rows_of(
  self : ScopedSequenceHandle,
  ctx : @runtime.ComputationContext,
  rows : Array[@storage.Record],
) -> Array[@storage.Record] raise @runtime.RuntimeError {
  let paths = collect_scope_hydrate_paths(self.spec.scope, self.spec.match_exp)
  let host = self.host_entity
  let tm = ctx.table_map(@kernel.Cap::mint())
  let is_relation = tm.is_relation_or_relation_view(host)
  let mut unasked = self.spec.match_exp
  let found = if is_relation {
    hydrate_relation_records_in_tx(ctx, host, rows, paths)
  } else {
    let ids = rows.filter_map(row => {
      row.id().map(id => @driver.SqlValue::Text(id))
    })
    let mut match_exp = @storage.MatchExp::In("id", ids)
    if unasked is Some(condition) &&
      bool_exp_all_atoms_sql_compilable(tm, host, condition) {
      match_exp = And(match_exp, @storage.bool_exp_to_match_exp(condition))
      unasked = None
    }
    let query = build_entity_attribute_query(tm, host, paths)
    ctx.find_records(host, match_exp~, query~)
  }
  guard unasked is Some(condition) else { return found }
  let matching : Array[@storage.Record] = []
  for row in found {
    if row.id() is Some(id) &&
      record_matches_bool_exp_in_tx(ctx, host, row, id, condition) {
      matching.push(row)
    }
  }
  matching
}

///|
/// The scope of a row of the host. What is wrong with it is told with the row.
fn ScopedSequenceHandle::scope_of_row(
  self : ScopedSequenceHandle,
  row : @storage.Record,
  id : String,
) -> String raise @runtime.RuntimeError {
  resolve_canonical_scope_json(self.handle_id, self.spec.scope, row) catch {
    ComputationFailed(computation~, message~) =>
      raise ComputationFailed(
        computation~,
        message="\{message}, in the row '\{id}' of '\{self.host_entity}'",
      )
    err => raise err
  }
}

///|
/// The counter of each scope goes on from the greatest number in it, whoever
/// gave it: `allow_manual_value` is asked when a row is written. A row in no
/// scope moves no counter.
pub impl @runtime.ComputationHandle for ScopedSequenceHandle with fn take_in_rows(
  self,
  ctx,
  rows,
) {
  let greatest : Map[String, Int64] = Map([])
  let number_of = Map::from_array(
    rows.filter_map(row => {
      guard row.id() is Some(id) &&
        row.get(self.host_property) is Some(value) &&
        number_there(value) is Some(number) else {
        return None
      }
      Some((id, number))
    }),
  )
  for row in self.numbered_rows_of(ctx, rows) {
    guard row.id() is Some(id) &&
      number_of.get(id) is Some(number) &&
      has_scope(self.spec.scope, row) else {
      continue
    }
    // A scope no counter is kept for.
    let scope = resolve_canonical_scope_json(
      self.handle_id,
      self.spec.scope,
      row,
    ) catch {
      _ => continue
    }
    if greatest.get(scope) is Some(other) && other >= number {
      continue
    }
    greatest[scope] = number
  }
  for scope, number in greatest {
    pass_number_in_tx(self.handle_id, self.spec, ctx, scope, number)
  }
}

///|
pub impl @runtime.ComputationHandle for ScopedSequenceHandle with fn apply_event(
  self,
  ctx,
  event,
  host_id,
  _current_value,
) {
  ensure_non_reenterable_host(
    self.handle_id,
    self.spec.name,
    self.host_entity,
    self.host_property,
    ctx.table_map(@kernel.Cap::mint()),
  )
  let rid = match host_id {
    Some(id) if id.length() > 0 => id
    _ => event.record_id
  }
  if rid.length() == 0 ||
    event.kind != @core.MutationEventKind::Create ||
    event.record_name != self.host_entity {
    self.trace.record_skip()
    return @runtime.ComputationOutput::Skip
  }

  // Inspect the original Create event snapshot, not `current_value`: only it tells what
  // the writer of the row gave.
  let manual_val_opt = event_record_non_null_prop(
    event.record,
    self.host_property,
  )
  match manual_val_opt {
    None => {
      self.trace.record_skip()
      @runtime.ComputationOutput::Skip
    }
    Some(manual_val) => {
      if !self.matches_spec_for_event(ctx, event, rid) {
        self.trace.record_skip()
        return @runtime.ComputationOutput::Skip
      }
      if !self.spec.allow_manual_value {
        raise @runtime.RuntimeError::ComputationFailed(
          computation=self.handle_id,
          message="ScopedSequence property " +
            self.host_entity +
            "." +
            self.host_property +
            " cannot be set manually (allow_manual_value=false)",
        )
      }
      let number = validate_manual_sequence_value(
        self.handle_id,
        self.host_entity,
        self.host_property,
        manual_val,
      )
      // The value stays as written; the counter goes on from there.
      let paths = collect_scope_hydrate_paths(self.spec.scope, None)
      if load_property_host_record(ctx, self.host_entity, rid, paths)
        is Some(host_rec) &&
        has_scope(self.spec.scope, host_rec) {
        let scope = self.scope_of_row(host_rec, rid)
        pass_number_in_tx(self.handle_id, self.spec, ctx, scope, number)
      }
      self.trace.record_skip()
      @runtime.ComputationOutput::Skip
    }
  }
}
