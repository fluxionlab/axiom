///|
/// Shared semilattice extremum incremental engine powering `MinHandle`,
/// `MaxHandle`, and `LatestByHandle` across `JoinKeySpec::KeyEquiJoin`,
/// `JoinKeySpec::RelationPath` (inline FK and join table), legacy `property_name`,
/// and `Global` scopes.
///
/// Algorithmic invariants:
/// - Exact total ordering over `Int`, `Float`, `Decimal(p, s)` (via `@core.DecimalValue::compare`,
///   zero `Double` truncation), `Text` (UTF-8 codepoint order matching SQLite `BINARY` and
///   PostgreSQL `COLLATE "C"`), and `Bool`, ignoring rows where `order_field` is `NULL`.
/// - `LatestBy` strictly orders by `(order_field DESC, tie_breaker_field DESC NULLS LAST, id DESC)`
///   and projects `value_field` (supporting arbitrary scalar values including `NULL`).
/// - On PostgreSQL, acquires `RowLockMode::ForUpdate` on entity host rows before reading or
///   updating persisted winner metadata or host values to serialize concurrent extremum updates.
/// - Optimal-direction insert/update and `LatestBy` value-only updates on the active winner run
///   in O(1) with 0 source-table `SELECT`s; non-winner deletion/departure runs with 0 source-table
///   `SELECT`s and 0 host writes; winner deletion/departure/downgrade executes exactly 1
///   `ORDER BY ... LIMIT 1` SQL query backed by the Pass 5 `(group_key..., order_col)` index.

///|
priv enum ExtremumMode {
  Min
  Max
  LatestBy
}

///|
priv struct ExtremumCandidate {
  winner_id : String
  order_val : @driver.SqlValue
  tie_val : @driver.SqlValue?
  output_val : @driver.SqlValue
  other_id : String?
}

///|
priv enum WinnerState {
  Uninitialized
  Empty
  Winner(ExtremumCandidate)
}

///|
fn extremum_parse_int64_exact(raw : String) -> Int64? {
  if raw.length() == 0 {
    return None
  }
  let mut neg = false
  let mut idx = 0
  let chars = raw.to_array()
  if chars[0] == '-' {
    neg = true
    idx = 1
  } else if chars[0] == '+' {
    idx = 1
  }
  if idx >= chars.length() {
    return None
  }
  // Accumulate negatively so Int64::min_value (-9223372036854775808) parses without overflow.
  let mut acc : Int64 = 0L
  for i = idx; i < chars.length(); i = i + 1 {
    let ch = chars[i]
    if ch < '0' || ch > '9' {
      return None
    }
    let d = (ch.to_int() - '0'.to_int()).to_int64()
    acc = acc * 10L - d
  }
  if neg {
    Some(acc)
  } else {
    Some(-acc)
  }
}

///|
/// Deterministic Unicode codepoint comparison matching SQLite `BINARY` and
/// PostgreSQL `COLLATE "C"` UTF-8 byte order.
fn compare_text_codepoint(a : String, b : String) -> Int32 {
  let xs = a.to_array()
  let ys = b.to_array()
  let n = if xs.length() < ys.length() { xs.length() } else { ys.length() }
  for i = 0; i < n; i = i + 1 {
    let cx = xs[i].to_int()
    let cy = ys[i].to_int()
    if cx < cy {
      return -1
    } else if cx > cy {
      return 1
    }
  }
  if xs.length() < ys.length() {
    -1
  } else if xs.length() > ys.length() {
    1
  } else {
    0
  }
}

///|
fn sql_value_type_rank(v : @driver.SqlValue) -> Int32 {
  match v {
    @driver.SqlValue::Null => 0
    @driver.SqlValue::Bool(_) => 1
    @driver.SqlValue::Int(_) => 2
    @driver.SqlValue::Float(_) => 3
    @driver.SqlValue::Decimal(_) => 4
    @driver.SqlValue::Text(_) => 5
    @driver.SqlValue::Bytes(_) => 6
  }
}

///|
/// Exact total-order comparison between two non-null `SqlValue`s.
/// Uses `@core.DecimalValue::compare` whenever either operand is `Decimal`
/// so high-precision decimals never suffer IEEE 754 `Double` truncation.
fn compare_scalar_values(a : @driver.SqlValue, b : @driver.SqlValue) -> Int32 {
  match (a, b) {
    (@driver.SqlValue::Int(x), @driver.SqlValue::Int(y)) =>
      if x < y {
        -1
      } else if x > y {
        1
      } else {
        0
      }
    (@driver.SqlValue::Float(x), @driver.SqlValue::Float(y)) => {
      let sx = sanitize_double(x)
      let sy = sanitize_double(y)
      if sx < sy {
        -1
      } else if sx > sy {
        1
      } else {
        0
      }
    }
    (@driver.SqlValue::Decimal(x), @driver.SqlValue::Decimal(y)) => x.compare(y)
    (@driver.SqlValue::Decimal(x), @driver.SqlValue::Int(y)) =>
      x.compare(sql_value_to_exact_decimal(Some(@driver.SqlValue::Int(y))))
    (@driver.SqlValue::Int(x), @driver.SqlValue::Decimal(y)) =>
      sql_value_to_exact_decimal(Some(@driver.SqlValue::Int(x))).compare(y)
    (@driver.SqlValue::Decimal(x), @driver.SqlValue::Float(y)) =>
      x.compare(sql_value_to_exact_decimal(Some(@driver.SqlValue::Float(y))))
    (@driver.SqlValue::Float(x), @driver.SqlValue::Decimal(y)) =>
      sql_value_to_exact_decimal(Some(@driver.SqlValue::Float(x))).compare(y)
    (@driver.SqlValue::Int(x), @driver.SqlValue::Float(y)) => {
      let xf = sanitize_double(x.to_double())
      let yf = sanitize_double(y)
      if xf < yf {
        -1
      } else if xf > yf {
        1
      } else {
        0
      }
    }
    (@driver.SqlValue::Float(x), @driver.SqlValue::Int(y)) => {
      let xf = sanitize_double(x)
      let yf = sanitize_double(y.to_double())
      if xf < yf {
        -1
      } else if xf > yf {
        1
      } else {
        0
      }
    }
    (@driver.SqlValue::Text(x), @driver.SqlValue::Text(y)) =>
      compare_text_codepoint(x, y)
    (@driver.SqlValue::Bool(x), @driver.SqlValue::Bool(y)) =>
      if x == y {
        0
      } else if !x {
        -1
      } else {
        1
      }
    (@driver.SqlValue::Bytes(xs), @driver.SqlValue::Bytes(ys)) => {
      let n = if xs.length() < ys.length() { xs.length() } else { ys.length() }
      for i = 0; i < n; i = i + 1 {
        let bx = xs[i].to_int()
        let by = ys[i].to_int()
        if bx < by {
          return -1
        } else if bx > by {
          return 1
        }
      }
      if xs.length() < ys.length() {
        -1
      } else if xs.length() > ys.length() {
        1
      } else {
        0
      }
    }
    (@driver.SqlValue::Null, @driver.SqlValue::Null) => 0
    _ => {
      let rx = sql_value_type_rank(a)
      let ry = sql_value_type_rank(b)
      if rx < ry {
        -1
      } else if rx > ry {
        1
      } else {
        0
      }
    }
  }
}

///|
/// Compares two optional tie-breaker values under `DESC NULLS LAST` semantics:
/// returns `> 0` if `a` outranks `b`, `< 0` if `b` outranks `a`, `0` if tied.
fn compare_tie_breaker_desc_nulls_last(
  a : @driver.SqlValue?,
  b : @driver.SqlValue?,
) -> Int32 {
  match (a, b) {
    (None, None)
    | (None, Some(@driver.SqlValue::Null))
    | (Some(@driver.SqlValue::Null), None)
    | (Some(@driver.SqlValue::Null), Some(@driver.SqlValue::Null)) => 0
    (Some(av), None) | (Some(av), Some(@driver.SqlValue::Null)) =>
      if av.is_null() {
        0
      } else {
        1
      }
    (None, Some(bv)) | (Some(@driver.SqlValue::Null), Some(bv)) =>
      if bv.is_null() {
        0
      } else {
        -1
      }
    (Some(av), Some(bv)) => compare_scalar_values(av, bv)
  }
}

///|
/// Strict total-order comparison for `LatestBy`:
/// `(order_field DESC, tie_breaker_field DESC NULLS LAST, id DESC)`.
/// Returns `> 0` if `a` outranks `b`, `< 0` if `b` outranks `a`, `0` if identical rank.
fn compare_latest_by_rank(
  a : ExtremumCandidate,
  b : ExtremumCandidate,
  has_tie_breaker : Bool,
) -> Int32 {
  let c1 = compare_scalar_values(a.order_val, b.order_val)
  if c1 != 0 {
    return c1
  }
  if has_tie_breaker {
    let c2 = compare_tie_breaker_desc_nulls_last(a.tie_val, b.tie_val)
    if c2 != 0 {
      return c2
    }
  }
  compare_text_codepoint(a.winner_id, b.winner_id)
}

///|
/// Full-scan election tie-breaking matching SQL `ORDER BY ... LIMIT 1`:
/// - `Min`: `(order_val ASC, id ASC)`
/// - `Max`: `(order_val DESC, id DESC)`
/// - `LatestBy`: `(order_val DESC, tie_breaker DESC NULLS LAST, id DESC)`
fn candidate_wins_full_election(
  mode : ExtremumMode,
  has_tie_breaker : Bool,
  cand : ExtremumCandidate,
  best : ExtremumCandidate,
) -> Bool {
  match mode {
    ExtremumMode::Min => {
      let c = compare_scalar_values(cand.order_val, best.order_val)
      if c != 0 {
        c < 0
      } else {
        compare_text_codepoint(cand.winner_id, best.winner_id) < 0
      }
    }
    ExtremumMode::Max => {
      let c = compare_scalar_values(cand.order_val, best.order_val)
      if c != 0 {
        c > 0
      } else {
        compare_text_codepoint(cand.winner_id, best.winner_id) > 0
      }
    }
    ExtremumMode::LatestBy =>
      compare_latest_by_rank(cand, best, has_tie_breaker) > 0
  }
}

///|
/// Incremental challenger comparison against an existing active winner:
/// - For `Min`/`Max`: only replaces the active winner on a STRICT improvement in
///   `order_val` (tied values keep the existing winner with 0 writes and 0 queries).
/// - For `LatestBy`: replaces whenever `(order_val, tie_val, id)` strictly outranks.
fn candidate_beats_existing_winner(
  mode : ExtremumMode,
  has_tie_breaker : Bool,
  challenger : ExtremumCandidate,
  current : ExtremumCandidate,
) -> Bool {
  match mode {
    ExtremumMode::Min =>
      compare_scalar_values(challenger.order_val, current.order_val) < 0
    ExtremumMode::Max =>
      compare_scalar_values(challenger.order_val, current.order_val) > 0
    ExtremumMode::LatestBy =>
      compare_latest_by_rank(challenger, current, has_tie_breaker) > 0
  }
}

///|
/// Checks whether an in-place update to the active winner still guarantees it
/// dominates all other rows without re-querying the source table.
fn winner_self_update_still_dominant(
  mode : ExtremumMode,
  has_tie_breaker : Bool,
  updated : ExtremumCandidate,
  previous : ExtremumCandidate,
) -> Bool {
  match mode {
    ExtremumMode::Min =>
      compare_scalar_values(updated.order_val, previous.order_val) <= 0
    ExtremumMode::Max =>
      compare_scalar_values(updated.order_val, previous.order_val) >= 0
    ExtremumMode::LatestBy =>
      compare_latest_by_rank(updated, previous, has_tie_breaker) >= 0
  }
}

///|
fn sql_value_exact_eq(a : @driver.SqlValue, b : @driver.SqlValue) -> Bool {
  match (a, b) {
    (@driver.SqlValue::Null, @driver.SqlValue::Null) => true
    (@driver.SqlValue::Decimal(x), @driver.SqlValue::Decimal(y)) =>
      x.numeric_eq(y) && x.scale == y.scale
    _ => a == b
  }
}

///|
fn extremum_candidate_eq(a : ExtremumCandidate, b : ExtremumCandidate) -> Bool {
  if a.winner_id != b.winner_id || a.other_id != b.other_id {
    return false
  }
  if !sql_value_exact_eq(a.order_val, b.order_val) {
    return false
  }
  if !sql_value_exact_eq(a.output_val, b.output_val) {
    return false
  }
  match (a.tie_val, b.tie_val) {
    (None, None) => true
    (Some(x), Some(y)) => sql_value_exact_eq(x, y)
    _ => false
  }
}

///|
fn encode_typed_sql_value_json(v : @driver.SqlValue) -> Json {
  let obj : Map[String, Json] = Map([])
  match v {
    @driver.SqlValue::Null => obj.set("t", Json::string("null"))
    @driver.SqlValue::Bool(b) => {
      obj.set("t", Json::string("bool"))
      obj.set("v", Json::boolean(b))
    }
    @driver.SqlValue::Int(i) => {
      obj.set("t", Json::string("int"))
      obj.set("v", Json::string(i.to_string()))
    }
    @driver.SqlValue::Float(f) => {
      obj.set("t", Json::string("float"))
      obj.set("v", Json::number(sanitize_double(f)))
    }
    @driver.SqlValue::Decimal(d) => {
      obj.set("t", Json::string("dec"))
      obj.set("v", Json::string(d.to_string()))
    }
    @driver.SqlValue::Text(s) => {
      obj.set("t", Json::string("text"))
      obj.set("v", Json::string(s))
    }
    @driver.SqlValue::Bytes(bs) => {
      obj.set("t", Json::string("bytes"))
      let arr : Array[Json] = []
      for b in bs {
        arr.push(Json::number(b.to_int().to_double()))
      }
      obj.set("v", Json::array(arr))
    }
  }
  Json::object(obj)
}

///|
fn decode_typed_sql_value_json(j : Json) -> @driver.SqlValue? {
  match j {
    Object(obj) =>
      match obj.get("t") {
        Some(String("null")) => Some(@driver.SqlValue::Null)
        Some(String("bool")) =>
          match obj.get("v") {
            Some(True) => Some(@driver.SqlValue::Bool(true))
            Some(False) => Some(@driver.SqlValue::Bool(false))
            _ => None
          }
        Some(String("int")) =>
          match obj.get("v") {
            Some(String(s)) =>
              match extremum_parse_int64_exact(s) {
                Some(i) => Some(@driver.SqlValue::Int(i))
                None => None
              }
            Some(Number(n, ..)) => Some(@driver.SqlValue::Int(n.to_int64()))
            _ => None
          }
        Some(String("float")) =>
          match obj.get("v") {
            Some(Number(n, ..)) =>
              Some(@driver.SqlValue::Float(sanitize_double(n)))
            _ => None
          }
        Some(String("dec")) =>
          match obj.get("v") {
            Some(String(s)) => {
              let d = @core.DecimalValue::from_string(s) catch {
                _ => return None
              }
              Some(@driver.SqlValue::Decimal(d))
            }
            _ => None
          }
        Some(String("text")) =>
          match obj.get("v") {
            Some(String(s)) => Some(@driver.SqlValue::Text(s))
            _ => None
          }
        Some(String("bytes")) =>
          match obj.get("v") {
            Some(Array(items)) => {
              let out : Array[Byte] = []
              for item in items {
                match item {
                  Number(n, ..) => out.push(n.to_int().to_byte())
                  _ => return None
                }
              }
              Some(@driver.SqlValue::Bytes(Bytes::from_array(out)))
            }
            _ => None
          }
        _ => None
      }
    _ => None
  }
}

///|
fn extremum_state_key(handle_id : String, host_id : String?) -> String {
  let hk = match host_id {
    Some(id) => id
    None => "__global__"
  }
  "__axiom_ext__:" + handle_id + ":" + hk
}

///|
fn serialize_winner_state_json(state : WinnerState) -> String {
  let obj : Map[String, Json] = Map([])
  match state {
    WinnerState::Uninitialized => obj.set("s", Json::string("uninit"))
    WinnerState::Empty => obj.set("s", Json::string("empty"))
    WinnerState::Winner(c) => {
      obj.set("s", Json::string("winner"))
      obj.set("id", Json::string(c.winner_id))
      obj.set("o", encode_typed_sql_value_json(c.order_val))
      match c.tie_val {
        Some(tv) if !tv.is_null() =>
          obj.set("t", encode_typed_sql_value_json(tv))
        _ => obj.set("t", Json::null())
      }
      obj.set("v", encode_typed_sql_value_json(c.output_val))
      match c.other_id {
        Some(oid) => obj.set("oid", Json::string(oid))
        None => ()
      }
    }
  }
  Json::object(obj).stringify()
}

///|
fn parse_winner_state_json(raw : String) -> WinnerState {
  let parsed = @json.parse(raw) catch { _ => return WinnerState::Uninitialized }
  match parsed {
    Object(obj) =>
      match obj.get("s") {
        Some(String("empty")) => WinnerState::Empty
        Some(String("winner")) => {
          let wid = match obj.get("id") {
            Some(String(s)) => s
            _ => return WinnerState::Uninitialized
          }
          let order_val = match obj.get("o") {
            Some(j) =>
              match decode_typed_sql_value_json(j) {
                Some(v) if !v.is_null() => v
                _ => return WinnerState::Uninitialized
              }
            None => return WinnerState::Uninitialized
          }
          let tie_val : @driver.SqlValue? = match obj.get("t") {
            None | Some(Null) => None
            Some(j) =>
              match decode_typed_sql_value_json(j) {
                Some(v) if !v.is_null() => Some(v)
                _ => None
              }
          }
          let output_val = match obj.get("v") {
            Some(j) =>
              match decode_typed_sql_value_json(j) {
                Some(v) => v
                None => return WinnerState::Uninitialized
              }
            None => return WinnerState::Uninitialized
          }
          let other_id : String? = match obj.get("oid") {
            Some(String(s)) if s.length() > 0 => Some(s)
            _ => None
          }
          WinnerState::Winner({
            winner_id: wid,
            order_val,
            tie_val,
            output_val,
            other_id,
          })
        }
        _ => WinnerState::Uninitialized
      }
    _ => WinnerState::Uninitialized
  }
}

///|
async fn read_winner_state(
  ctx : @runtime.ComputationContext,
  handle_id : String,
  host_id : String?,
) -> WinnerState raise @runtime.RuntimeError {
  let key = extremum_state_key(handle_id, host_id)
  let raw_opt = ctx.get_global_value(key)
  match raw_opt {
    Some(@driver.SqlValue::Text(s)) => parse_winner_state_json(s)
    _ => WinnerState::Uninitialized
  }
}

///|
async fn write_winner_state(
  ctx : @runtime.ComputationContext,
  handle_id : String,
  host_id : String?,
  state : WinnerState,
) -> Unit raise @runtime.RuntimeError {
  let key = extremum_state_key(handle_id, host_id)
  set_internal_state_in_tx(
    ctx,
    key,
    @driver.SqlValue::Text(serialize_winner_state_json(state)),
  )
}

///|
fn extract_scalar_field(
  rec : @storage.Record,
  field : String,
) -> @driver.SqlValue? {
  match extract_field_from_record(rec, field) {
    Some(v) => return Some(v)
    None => ()
  }
  let (side, inner) = parse_field_prefix(field)
  if side == "link" {
    extract_field_from_record(rec, inner)
  } else {
    None
  }
}

///|
fn resolve_extremum_target_meta(
  target : @runtime.ComputationTarget,
  table_map : @storage.EntityToTableMap?,
  schema : @core.Schema?,
) -> (@driver.SqlValue, @storage.ColumnLogicalKind?) {
  match (target, table_map) {
    (@runtime.ComputationTarget::Property(entity~, property~), Some(tm)) => {
      let col_opt = if tm.is_relation_or_relation_view(entity) {
        let base_rel = tm.resolve_base_relation_name(entity)
        match tm.get_relation(base_rel) {
          Some(rm) => rm.column_by_property.get(property)
          None => None
        }
      } else {
        let base_ent = tm.resolve_base_entity_name(entity)
        match tm.get_entity(base_ent) {
          Some(em) => em.column_by_property.get(property)
          None => None
        }
      }
      match col_opt {
        Some(col) =>
          (
            col.default_value.unwrap_or(@driver.SqlValue::Null),
            Some(col.logical_kind),
          )
        None => (@driver.SqlValue::Null, None)
      }
    }
    (@runtime.ComputationTarget::Global(name), _) =>
      match schema {
        Some(s) => {
          for d in s.dictionaries {
            if d.name == name {
              let kind : @storage.ColumnLogicalKind = match d.scalar_type {
                @core.ScalarType::String | @core.ScalarType::Id =>
                  @storage.ColumnLogicalKind::Text
                @core.ScalarType::Int | @core.ScalarType::Timestamp =>
                  @storage.ColumnLogicalKind::Int
                @core.ScalarType::Float => @storage.ColumnLogicalKind::Float
                @core.ScalarType::Decimal(precision~, scale~) =>
                  @storage.ColumnLogicalKind::Decimal(precision~, scale~)
                @core.ScalarType::Boolean => @storage.ColumnLogicalKind::Bool
                @core.ScalarType::Json => @storage.ColumnLogicalKind::Json
                @core.ScalarType::Bytes => @storage.ColumnLogicalKind::Bytes
              }
              let def_val : @driver.SqlValue = match d.default_value {
                Some(@core.DefaultValueSpec::Literal(j)) =>
                  match (j, kind) {
                    (Null, _) => @driver.SqlValue::Null
                    (True, _) => @driver.SqlValue::Bool(true)
                    (False, _) => @driver.SqlValue::Bool(false)
                    (
                      String(str),
                      @storage.ColumnLogicalKind::Decimal(scale~, ..),
                    ) => {
                      let parsed = @core.DecimalValue::from_string(str) catch {
                        _ => return (@driver.SqlValue::Text(str), Some(kind))
                      }
                      let rescaled = parsed.normalize().rescale(scale) catch {
                          _ => parsed
                        }
                      @driver.SqlValue::Decimal(rescaled)
                    }
                    (String(str), _) => @driver.SqlValue::Text(str)
                    (Number(n, ..), @storage.ColumnLogicalKind::Int) =>
                      @driver.SqlValue::Int(n.to_int64())
                    (
                      Number(n, ..),
                      @storage.ColumnLogicalKind::Decimal(scale~, ..),
                    ) => {
                      let parsed = @core.DecimalValue::from_string(
                        n.to_string(),
                      ) catch {
                        _ => return (@driver.SqlValue::Float(n), Some(kind))
                      }
                      let rescaled = parsed.normalize().rescale(scale) catch {
                          _ => parsed
                        }
                      @driver.SqlValue::Decimal(rescaled)
                    }
                    (Number(n, ..), _) =>
                      @driver.SqlValue::Float(sanitize_double(n))
                    _ => @driver.SqlValue::Text(j.stringify())
                  }
                _ => @driver.SqlValue::Null
              }
              return (def_val, Some(kind))
            }
          }
          (@driver.SqlValue::Null, None)
        }
        None => (@driver.SqlValue::Null, None)
      }
    _ => (@driver.SqlValue::Null, None)
  }
}

///|
fn is_direct_entity_column_path(
  tm : @storage.EntityToTableMap,
  entity_name : String,
  field : String,
) -> Bool {
  let (side, inner) = parse_field_prefix(field)
  if side != "" || inner.length() == 0 {
    return false
  }
  classify_entity_dotted_path(tm, entity_name, inner)
  is EntityPathKind::DirectColumn
}

///|
fn resolve_extremum_sql_limit1_eligible(
  binding : AggRelationBinding,
  record_name : String,
  order_field : String,
  tie_breaker_field : String?,
  match_exp : @core.BoolExp?,
  table_map : @storage.EntityToTableMap?,
) -> Bool {
  let tm = match table_map {
    Some(m) => m
    None => return false
  }
  let src_entity : String = match binding {
    AggRelationBinding::KeyEquiJoin(source_entity~, ..) => source_entity
    AggRelationBinding::InlineFkChild(child_entity~, ..) => child_entity
    AggRelationBinding::Unbound =>
      if tm.is_relation_or_relation_view(record_name) {
        return false
      } else {
        record_name
      }
    _ => return false
  }
  if tm.is_relation_or_relation_view(src_entity) {
    return false
  }
  if !is_direct_entity_column_path(tm, src_entity, order_field) {
    return false
  }
  match tie_breaker_field {
    Some(tb) =>
      if !is_direct_entity_column_path(tm, src_entity, tb) {
        return false
      }
    None => ()
  }
  match match_exp {
    Some(expr) => bool_exp_all_atoms_sql_compilable(tm, src_entity, expr)
    None => true
  }
}

///|
priv struct ExtremumCore {
  handle_id : String
  target_scope : @runtime.ComputationTarget
  mode : ExtremumMode
  record_name : String
  order_field : String
  value_field : String
  tie_breaker_field : String?
  match_exp : @core.BoolExp?
  attribute_query : Array[String]
  binding : AggRelationBinding
  local_filter_keys : Array[String]
  local_value_fields : Array[String]
  filter_is_local : Bool
  nested_filter_deps : Array[NestedDepRule]
  empty_value : @driver.SqlValue
  target_logical_kind : @storage.ColumnLogicalKind?
  sql_limit1_eligible : Bool
  trace : ExecutionTrace
}

///|
fn ExtremumCore::new(
  id : String,
  target : @runtime.ComputationTarget,
  mode : ExtremumMode,
  record_name : String,
  property_name : String?,
  join_key : @core.JoinKeySpec?,
  order_field : String,
  value_field : String,
  tie_breaker_field : String?,
  match_exp : @core.BoolExp?,
  attribute_query : Array[String],
  table_map : @storage.EntityToTableMap?,
  schema : @core.Schema?,
  trace : ExecutionTrace,
  auto_create_host~ : Bool = false,
) -> ExtremumCore {
  let value_fields : Array[String] = [order_field]
  if value_field != order_field {
    value_fields.push(value_field)
  }
  match tie_breaker_field {
    Some(tb) if !value_fields.contains(tb) => value_fields.push(tb)
    _ => ()
  }
  let binding = resolve_agg_binding(
    target,
    record_name,
    property_name,
    match_exp,
    value_fields,
    attribute_query,
    false,
    table_map,
    join_key~,
    auto_create_host~,
  )
  let (local_filter_keys, filter_is_local, nested_filter_deps) = analyze_agg_filter(
    binding, record_name, match_exp, table_map,
  )
  let local_value_fields = extract_local_keys_from_fields(
    value_fields, attribute_query,
  )
  let (empty_value, target_logical_kind) = resolve_extremum_target_meta(
    target, table_map, schema,
  )
  let sql_limit1_eligible = resolve_extremum_sql_limit1_eligible(
    binding, record_name, order_field, tie_breaker_field, match_exp, table_map,
  )
  {
    handle_id: id,
    target_scope: target,
    mode,
    record_name,
    order_field,
    value_field,
    tie_breaker_field,
    match_exp,
    attribute_query,
    binding,
    local_filter_keys,
    local_value_fields,
    filter_is_local,
    nested_filter_deps,
    empty_value,
    target_logical_kind,
    sql_limit1_eligible,
    trace,
  }
}

///|
fn ExtremumCore::has_tie_breaker(self : ExtremumCore) -> Bool {
  self.tie_breaker_field is Some(_)
}

///|
fn ExtremumCore::normalize_output(
  self : ExtremumCore,
  val : @driver.SqlValue,
) -> @driver.SqlValue raise @runtime.RuntimeError {
  if val.is_null() {
    return @driver.SqlValue::Null
  }
  match self.target_logical_kind {
    Some(@storage.ColumnLogicalKind::Decimal(precision~, scale~)) => {
      let dec = match val {
        @driver.SqlValue::Decimal(d) => d
        @driver.SqlValue::Int(i) =>
          @core.DecimalValue::from_int64(i) catch {
            err =>
              raise @runtime.RuntimeError::ComputationFailed(
                computation=self.handle_id,
                message="failed to convert int extremum output to decimal: " +
                  decimal_error_message(err),
              )
          }
        @driver.SqlValue::Float(f) =>
          @core.DecimalValue::from_string(sanitize_double(f).to_string()) catch {
            err =>
              raise @runtime.RuntimeError::ComputationFailed(
                computation=self.handle_id,
                message="failed to convert float extremum output to decimal: " +
                  decimal_error_message(err),
              )
          }
        _ => return val
      }
      encode_decimal_output(self.handle_id, dec, precision, scale)
    }
    Some(@storage.ColumnLogicalKind::Float) =>
      match val {
        @driver.SqlValue::Int(i) =>
          @driver.SqlValue::Float(sanitize_double(i.to_double()))
        @driver.SqlValue::Float(f) =>
          @driver.SqlValue::Float(sanitize_double(f))
        _ => val
      }
    _ => val
  }
}

///|
fn ExtremumCore::extract_candidate(
  self : ExtremumCore,
  rec : @storage.Record,
  fallback_id : String,
  other_id~ : String? = None,
) -> ExtremumCandidate? {
  let order_val = match extract_scalar_field(rec, self.order_field) {
    None | Some(@driver.SqlValue::Null) => return None
    Some(v) => v
  }
  let tie_val : @driver.SqlValue? = match self.tie_breaker_field {
    Some(tb) =>
      match extract_scalar_field(rec, tb) {
        None | Some(@driver.SqlValue::Null) => None
        Some(v) => Some(v)
      }
    None => None
  }
  let output_val : @driver.SqlValue = match self.mode {
    ExtremumMode::Min | ExtremumMode::Max => order_val
    ExtremumMode::LatestBy =>
      match extract_scalar_field(rec, self.value_field) {
        Some(v) => v
        None => @driver.SqlValue::Null
      }
  }
  let wid = if fallback_id.length() > 0 {
    fallback_id
  } else {
    rec.id().unwrap_or("")
  }
  Some({ winner_id: wid, order_val, tie_val, output_val, other_id, })
}

///|
fn ExtremumCore::matches_local_filter(
  self : ExtremumCore,
  rec : @storage.Record,
) -> Bool {
  match self.match_exp {
    None => true
    Some(expr) => eval_record_bool_exp(expr, rec)
  }
}

///|
fn ExtremumCore::data_dep_sources(self : ExtremumCore) -> Array[String] {
  let deps = collect_agg_data_dep_sources(
    self.target_scope,
    self.record_name,
    self.binding,
    self.local_filter_keys,
    self.local_value_fields,
    self.attribute_query,
    self.nested_filter_deps,
    true,
  )
  // If a KeyEquiJoin host only joins on `id` and has a non-null column default,
  // Scheduler Phase A skips compute_full on host creation; register `host.id` so
  // host creation is routed to Phase B to initialize against pre-existing source rows.
  match self.binding {
    AggRelationBinding::KeyEquiJoin(host_entity~, host_key_fields~, ..) =>
      if !self.empty_value.is_null() &&
        host_key_fields.length() == 1 &&
        host_key_fields[0] == "id" {
        let key = host_entity + ".id"
        if !deps.contains(key) {
          deps.push(key)
        }
      }
    _ => ()
  }
  deps
}

///|
fn ExtremumCore::watched_fields_for_source(
  self : ExtremumCore,
  source_record : String,
) -> Array[String] {
  if !self.filter_is_local {
    return []
  }
  match self.binding {
    AggRelationBinding::KeyEquiJoin(
      host_entity~,
      source_entity~,
      host_key_fields~,
      source_key_fields~,
      ..
    ) => {
      let is_src = source_record == source_entity
      let is_host = source_record == host_entity
      if !is_src && !is_host {
        return []
      }
      let out : Array[String] = []
      if is_src {
        for sk in source_key_fields {
          push_unique_str(out, sk)
        }
        for fk in self.local_filter_keys {
          push_unique_str(out, fk)
        }
        for vf in self.local_value_fields {
          push_unique_str(out, vf)
        }
        for aq in self.attribute_query {
          let (_s, inner) = parse_field_prefix(aq)
          push_unique_str(out, top_level_segment(inner))
        }
      }
      if is_host {
        for hk in host_key_fields {
          if hk != "id" {
            push_unique_str(out, hk)
          }
        }
        if !self.empty_value.is_null() &&
          host_key_fields.length() == 1 &&
          host_key_fields[0] == "id" {
          push_unique_str(out, "id")
        }
      }
      out
    }
    AggRelationBinding::InlineFkChild(child_entity~, fk_property~, ..) =>
      if source_record == child_entity {
        let out : Array[String] = [fk_property]
        for fk in self.local_filter_keys {
          push_unique_str(out, fk)
        }
        for vf in self.local_value_fields {
          push_unique_str(out, vf)
        }
        for aq in self.attribute_query {
          let (_s, inner) = parse_field_prefix(aq)
          push_unique_str(out, top_level_segment(inner))
        }
        out
      } else {
        []
      }
    AggRelationBinding::Unbound =>
      if source_record == self.record_name {
        let out : Array[String] = []
        for fk in self.local_filter_keys {
          push_unique_str(out, fk)
        }
        for vf in self.local_value_fields {
          push_unique_str(out, vf)
        }
        for aq in self.attribute_query {
          let (_s, inner) = parse_field_prefix(aq)
          push_unique_str(out, top_level_segment(inner))
        }
        out
      } else {
        []
      }
    AggRelationBinding::JoinTableLink(
      relation_name~,
      target_entity~,
      needs_target_record~,
      link_watched_fields~,
      target_watched_fields~,
      ..
    ) =>
      if source_record == relation_name {
        let out : Array[String] = ["source_id", "target_id"]
        for lf in link_watched_fields {
          push_unique_str(out, lf)
        }
        out
      } else if needs_target_record && source_record == target_entity {
        target_watched_fields.copy()
      } else {
        []
      }
    _ => []
  }
}

///|
fn ExtremumCore::plan_incremental(
  self : ExtremumCore,
  event : @storage.RecordMutationEvent,
) -> @runtime.IncrementalPlan {
  // Handle KeyEquiJoin host creation with a non-null declared default value.
  match self.binding {
    AggRelationBinding::KeyEquiJoin(host_entity~, ..) =>
      if event.record_name == host_entity &&
        event.kind == @core.MutationEventKind::Create &&
        !self.empty_value.is_null() {
        return @runtime.IncrementalPlan::FullRecompute(
          "key equi-join host created with non-null default",
        )
      }
    _ => ()
  }
  plan_agg_incremental(
    self.record_name,
    self.binding,
    self.local_filter_keys,
    self.local_value_fields,
    self.attribute_query,
    false,
    self.filter_is_local,
    self.nested_filter_deps,
    true,
    self.trace,
    event,
    needs_last_value=false,
  )
}

///|
async fn ExtremumCore::resolve_target_ids(
  self : ExtremumCore,
  ctx : @runtime.ComputationContext,
  event : @storage.RecordMutationEvent,
) -> Array[String] raise @runtime.RuntimeError {
  match self.binding {
    AggRelationBinding::KeyEquiJoin(host_entity~, ..) =>
      if event.record_name == host_entity &&
        event.kind == @core.MutationEventKind::Create &&
        !self.empty_value.is_null() &&
        event.record_id.length() > 0 {
        let ids = resolve_agg_target_ids(
          self.target_scope,
          self.binding,
          self.nested_filter_deps,
          ctx,
          event,
        )
        push_unique_str(ids, event.record_id)
        return ids
      }
    _ => ()
  }
  resolve_agg_target_ids(
    self.target_scope,
    self.binding,
    self.nested_filter_deps,
    ctx,
    event,
  )
}

///|
/// Executes exactly 1 parameterized `SELECT ... WHERE ... ORDER BY ... LIMIT 1`
/// query against `entity_name`, hitting the Pass 5 `(group_key..., order_col)` index.
async fn ExtremumCore::query_extremum_limit1(
  self : ExtremumCore,
  ctx : @runtime.ComputationContext,
  entity_name : String,
  group_match_opt : @storage.MatchExp?,
) -> ExtremumCandidate? raise @runtime.RuntimeError {
  let parts : Array[@storage.MatchExp] = []
  match group_match_opt {
    Some(@storage.MatchExp::All) | None => ()
    Some(gm) => parts.push(gm)
  }
  parts.push(@storage.MatchExp::IsNotNull(self.order_field))
  match self.match_exp {
    Some(expr) => parts.push(@storage.bool_exp_to_match_exp(expr))
    None => ()
  }
  let combined = if parts.length() == 1 {
    parts[0]
  } else {
    let mut acc = parts[0]
    for i = 1; i < parts.length(); i = i + 1 {
      acc = @storage.MatchExp::And(acc, parts[i])
    }
    acc
  }
  let order_by : Array[@storage.OrderBy] = match self.mode {
    ExtremumMode::Min =>
      [
        @storage.OrderBy::asc(
          self.order_field,
          nulls=Some(@storage.NullsOrder::NullsLast),
        ),
        @storage.OrderBy::asc("id"),
      ]
    ExtremumMode::Max =>
      [
        @storage.OrderBy::desc(
          self.order_field,
          nulls=Some(@storage.NullsOrder::NullsLast),
        ),
        @storage.OrderBy::desc("id"),
      ]
    ExtremumMode::LatestBy => {
      let obs : Array[@storage.OrderBy] = [
        @storage.OrderBy::desc(
          self.order_field,
          nulls=Some(@storage.NullsOrder::NullsLast),
        ),
      ]
      match self.tie_breaker_field {
        Some(tb) =>
          obs.push(
            @storage.OrderBy::desc(
              tb,
              nulls=Some(@storage.NullsOrder::NullsLast),
            ),
          )
        None => ()
      }
      obs.push(@storage.OrderBy::desc("id"))
      obs
    }
  }
  let rows = ctx.find_records(
    entity_name,
    match_exp=combined,
    modifier=Some(@storage.Modifier::new(order_by~, limit=Some(1))),
  )
  if rows.length() == 0 {
    None
  } else {
    let row = rows[0]
    self.extract_candidate(row, row.id().unwrap_or(""))
  }
}

///|
/// Resolves the host join-key tuple for a `KeyEquiJoin` binding, avoiding any
/// host-table query on SQLite when the sole host join column is `"id"`.
async fn resolve_equi_join_host_key_values(
  ctx : @runtime.ComputationContext,
  host_entity : String,
  pairs : Array[@core.KeyEquiJoinPair],
  host_id : String,
  locked_host_rec : @storage.Record?,
) -> Array[@driver.SqlValue]? raise @runtime.RuntimeError {
  if pairs.length() == 1 && pairs[0].host_property == "id" {
    return Some([@driver.SqlValue::Text(host_id)])
  }
  let host_rec_opt : @storage.Record? = match locked_host_rec {
    Some(r) => Some(r)
    None =>
      if ctx.table_map().is_relation_or_relation_view(host_entity) {
        ctx.find_relation_by_id(host_entity, host_id)
      } else {
        ctx.find_one(
          host_entity,
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(host_id)),
        )
      }
  }
  match host_rec_opt {
    None => None
    Some(hrec) => {
      let host_cols : Array[String] = []
      for p in pairs {
        host_cols.push(p.host_property)
      }
      extract_non_null_key_values(hrec, host_cols)
    }
  }
}

///|
fn source_matches_equi_join_key_values(
  src_rec : @storage.Record,
  pairs : Array[@core.KeyEquiJoinPair],
  host_vals : Array[@driver.SqlValue],
) -> Bool {
  for i = 0; i < pairs.length(); i = i + 1 {
    match src_rec.get(pairs[i].source_property) {
      Some(sv) if sql_join_key_eq(host_vals[i], sv) => ()
      _ => return false
    }
  }
  true
}

///|
async fn ExtremumCore::fold_entity_rows_with_filter(
  self : ExtremumCore,
  ctx : @runtime.ComputationContext,
  entity_name : String,
  rows : Array[@storage.Record],
) -> ExtremumCandidate? raise @runtime.RuntimeError {
  let atom_sets_opt : Array[(Map[String, Bool], Map[String, Bool]?)?]? = match
    self.match_exp {
    Some(expr) if !self.filter_is_local => {
      let row_ids : Array[String] = []
      for r in rows {
        match r.id() {
          Some(id) => row_ids.push(id)
          None => ()
        }
      }
      Some(precompute_entity_atoms(ctx, entity_name, row_ids, expr))
    }
    _ => None
  }
  let has_tb = self.has_tie_breaker()
  let mut best : ExtremumCandidate? = None
  for row in rows {
    let matched = match (self.match_exp, atom_sets_opt) {
      (None, _) => true
      (Some(expr), None) => eval_record_bool_exp(expr, row)
      (Some(expr), Some(atom_sets)) => {
        let rid = row.id().unwrap_or("")
        let mut idx = 0
        eval_bool_exp_with_atom_eval(
          expr,
          fn(atom) {
            let cur = idx
            idx = idx + 1
            if cur < atom_sets.length() {
              match atom_sets[cur] {
                Some(sets) => return lookup_precomputed_atom_tri(sets, rid)
                None => ()
              }
            }
            eval_match_op_tri(extract_field_from_record(row, atom.key), atom.op)
          },
          lookup_field=Some(fn(k) { extract_field_from_record(row, k) }),
        )
      }
    }
    if !matched {
      continue
    }
    match self.extract_candidate(row, row.id().unwrap_or("")) {
      Some(cand) =>
        match best {
          None => best = Some(cand)
          Some(cur) =>
            if candidate_wins_full_election(self.mode, has_tb, cand, cur) {
              best = Some(cand)
            }
        }
      None => ()
    }
  }
  best
}

///|
async fn ExtremumCore::elect_winner_for_host(
  self : ExtremumCore,
  ctx : @runtime.ComputationContext,
  host_id : String?,
  locked_host_rec : @storage.Record?,
) -> ExtremumCandidate? raise @runtime.RuntimeError {
  let has_tb = self.has_tie_breaker()
  match self.binding {
    AggRelationBinding::KeyEquiJoin(host_entity~, source_entity~, pairs~, ..) => {
      let hid = match host_id {
        Some(id) => id
        None => return None
      }
      let host_vals = match
        resolve_equi_join_host_key_values(
          ctx, host_entity, pairs, hid, locked_host_rec,
        ) {
        Some(vs) => vs
        None => return None
      }
      let src_cols : Array[String] = []
      for p in pairs {
        src_cols.push(p.source_property)
      }
      let gm = build_equi_join_match_exp(src_cols, host_vals)
      if self.sql_limit1_eligible {
        self.query_extremum_limit1(ctx, source_entity, Some(gm))
      } else {
        let rows = ctx.find_records(source_entity, match_exp=gm)
        self.fold_entity_rows_with_filter(ctx, source_entity, rows)
      }
    }
    AggRelationBinding::InlineFkChild(child_entity~, fk_property~, ..) => {
      let hid = match host_id {
        Some(id) => id
        None => return None
      }
      let gm = @storage.MatchExp::Eq(fk_property, @driver.SqlValue::Text(hid))
      if self.sql_limit1_eligible {
        self.query_extremum_limit1(ctx, child_entity, Some(gm))
      } else {
        let rows = ctx.find_records(child_entity, match_exp=gm)
        self.fold_entity_rows_with_filter(ctx, child_entity, rows)
      }
    }
    AggRelationBinding::InlineFkHost(
      host_entity~,
      fk_property~,
      target_entity~,
      ..
    ) => {
      let hid = match host_id {
        Some(id) => id
        None => return None
      }
      let host_rec = match locked_host_rec {
        Some(r) => Some(r)
        None =>
          ctx.find_one(
            host_entity,
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(hid)),
          )
      }
      let fk_id = match host_rec {
        Some(hr) => record_field_id(hr, fk_property)
        None => None
      }
      match fk_id {
        None => None
        Some(tid) =>
          match
            ctx.find_one(
              target_entity,
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tid)),
            ) {
            None => None
            Some(trec) =>
              self.fold_entity_rows_with_filter(ctx, target_entity, [trec])
          }
      }
    }
    AggRelationBinding::JoinTableLink(
      relation_name~,
      direction~,
      target_entity~,
      is_symmetric~,
      needs_target_record~,
      prefer_target_fields~,
      ..
    ) => {
      let hid = match host_id {
        Some(id) => id
        None => return None
      }
      let links = fetch_join_links_for_host(
        ctx, relation_name, direction, is_symmetric, hid,
      )
      if links.length() == 0 {
        return None
      }
      let other_by_id : Map[String, @storage.Record] = Map([])
      if needs_target_record {
        let id_vals : Array[@driver.SqlValue] = []
        let seen : Map[String, Bool] = Map([])
        for link in links {
          match link_other_endpoint_id(link, hid, direction, is_symmetric) {
            Some(oid) if !seen.contains(oid) => {
              seen.set(oid, true)
              id_vals.push(@driver.SqlValue::Text(oid))
            }
            _ => ()
          }
        }
        if id_vals.length() > 0 {
          let targets = ctx.find_records(
            target_entity,
            match_exp=@storage.MatchExp::In("id", id_vals),
          )
          for tr in targets {
            match tr.id() {
              Some(tid) => other_by_id.set(tid, tr)
              None => ()
            }
          }
        }
      }
      let atom_sets_opt : Array[(Map[String, Bool], Map[String, Bool]?)?]? = match
        self.match_exp {
        Some(expr) if !self.filter_is_local => {
          let other_ids : Array[String] = []
          other_by_id.each(fn(k, _v) { other_ids.push(k) })
          Some(
            precompute_join_nested_atoms(
              ctx, target_entity, other_ids, direction, is_symmetric, expr,
            ),
          )
        }
        _ => None
      }
      let mut best : ExtremumCandidate? = None
      for link in links {
        let lid = canonical_link_id(link, "")
        let oid_opt = link_other_endpoint_id(link, hid, direction, is_symmetric)
        let merged_opt : @storage.Record? = if needs_target_record {
          match oid_opt {
            Some(oid) =>
              match other_by_id.get(oid) {
                Some(other) =>
                  Some(
                    merge_link_and_target_record(
                      link, other, direction, is_symmetric, prefer_target_fields,
                    ),
                  )
                None => None
              }
            None => None
          }
        } else {
          Some(wrap_link_record_prefixes(link))
        }
        match merged_opt {
          None => ()
          Some(merged) => {
            let matched = match (self.match_exp, atom_sets_opt) {
              (None, _) => true
              (Some(expr), None) => eval_record_bool_exp(expr, merged)
              (Some(expr), Some(atom_sets)) => {
                let oid = oid_opt.unwrap_or("")
                let mut idx = 0
                eval_bool_exp_with_atom_eval(
                  expr,
                  fn(atom) {
                    let cur = idx
                    idx = idx + 1
                    if cur < atom_sets.length() {
                      match atom_sets[cur] {
                        Some(sets) =>
                          return lookup_precomputed_atom_tri(sets, oid)
                        None => ()
                      }
                    }
                    eval_match_op_tri(
                      extract_field_from_record(merged, atom.key),
                      atom.op,
                    )
                  },
                  lookup_field=Some(fn(k) {
                    extract_field_from_record(merged, k)
                  }),
                )
              }
            }
            if matched {
              match self.extract_candidate(merged, lid, other_id=oid_opt) {
                Some(cand) =>
                  match best {
                    None => best = Some(cand)
                    Some(cur) =>
                      if candidate_wins_full_election(
                          self.mode,
                          has_tb,
                          cand,
                          cur,
                        ) {
                        best = Some(cand)
                      }
                  }
                None => ()
              }
            }
          }
        }
      }
      best
    }
    AggRelationBinding::Unbound =>
      if !ctx.table_map().is_relation_or_relation_view(self.record_name) {
        if self.sql_limit1_eligible {
          self.query_extremum_limit1(ctx, self.record_name, None)
        } else {
          let rows = ctx.find_records(self.record_name)
          self.fold_entity_rows_with_filter(ctx, self.record_name, rows)
        }
      } else {
        let links = ctx.find_relations(self.record_name)
        let mut best : ExtremumCandidate? = None
        for link in links {
          let wrapped = wrap_link_record_prefixes(link)
          if !self.matches_local_filter(wrapped) {
            continue
          }
          let lid = canonical_link_id(link, "")
          match self.extract_candidate(wrapped, lid) {
            Some(cand) =>
              match best {
                None => best = Some(cand)
                Some(cur) =>
                  if candidate_wins_full_election(self.mode, has_tb, cand, cur) {
                    best = Some(cand)
                  }
              }
            None => ()
          }
        }
        best
      }
    AggRelationBinding::UnboundRelation(
      relation_name~,
      is_view~,
      is_inline_fk~,
      inline_fk_owner~,
      inline_fk_property~,
      inline_fk_cardinality~,
      source_entity~,
      target_entity~,
      needs_source_record~,
      needs_target_record~,
      ..
    ) => {
      let links : Array[@storage.Record] = if is_inline_fk &&
        !is_view &&
        inline_fk_owner.length() > 0 {
        let owners = ctx.find_records(inline_fk_owner)
        let out : Array[@storage.Record] = []
        for owner in owners {
          match
            extract_inline_link_record(
              owner, inline_fk_property, inline_fk_cardinality,
            ) {
            Some(l) => out.push(l)
            None => ()
          }
        }
        out
      } else {
        ctx.find_relations(relation_name)
      }
      if links.length() == 0 {
        return None
      }
      let src_by_id : Map[String, @storage.Record] = Map([])
      let tgt_by_id : Map[String, @storage.Record] = Map([])
      if needs_source_record && source_entity.length() > 0 {
        let sids : Array[@driver.SqlValue] = []
        let seen : Map[String, Bool] = Map([])
        for l in links {
          match record_field_id(l, "source_id") {
            Some(sid) if !seen.contains(sid) => {
              seen.set(sid, true)
              sids.push(@driver.SqlValue::Text(sid))
            }
            _ => ()
          }
        }
        if sids.length() > 0 {
          for
            r in ctx.find_records(
              source_entity,
              match_exp=@storage.MatchExp::In("id", sids),
            ) {
            match r.id() {
              Some(id) => src_by_id.set(id, r)
              None => ()
            }
          }
        }
      }
      if needs_target_record && target_entity.length() > 0 {
        let tids : Array[@driver.SqlValue] = []
        let seen : Map[String, Bool] = Map([])
        for l in links {
          match record_field_id(l, "target_id") {
            Some(tid) if !seen.contains(tid) => {
              seen.set(tid, true)
              tids.push(@driver.SqlValue::Text(tid))
            }
            _ => ()
          }
        }
        if tids.length() > 0 {
          for
            r in ctx.find_records(
              target_entity,
              match_exp=@storage.MatchExp::In("id", tids),
            ) {
            match r.id() {
              Some(id) => tgt_by_id.set(id, r)
              None => ()
            }
          }
        }
      }
      let nested_atom_sets_opt : Array[
        (String, (Map[String, Bool], Map[String, Bool]?))?,
      ]? = match self.match_exp {
        Some(expr) if !self.filter_is_local => {
          let src_ids : Array[String] = []
          src_by_id.each(fn(k, _v) { src_ids.push(k) })
          let tgt_ids : Array[String] = []
          tgt_by_id.each(fn(k, _v) { tgt_ids.push(k) })
          Some(
            precompute_unbound_relation_nested_atoms(
              ctx, source_entity, src_ids, target_entity, tgt_ids, expr,
            ),
          )
        }
        _ => None
      }
      let mut best : ExtremumCandidate? = None
      for link in links {
        let sid_opt = record_field_id(link, "source_id")
        let tid_opt = record_field_id(link, "target_id")
        let srec_opt = match sid_opt {
          Some(sid) => src_by_id.get(sid)
          None => None
        }
        let trec_opt = match tid_opt {
          Some(tid) => tgt_by_id.get(tid)
          None => None
        }
        if (needs_source_record && srec_opt is None) ||
          (needs_target_record && trec_opt is None) {
          continue
        }
        let merged = merge_unbound_relation_record(link, srec_opt, trec_opt)
        let matched = match (self.match_exp, nested_atom_sets_opt) {
          (None, _) => true
          (Some(expr), None) => eval_record_bool_exp(expr, merged)
          (Some(expr), Some(nested_atom_sets)) => {
            let sid = sid_opt.unwrap_or("")
            let tid = tid_opt.unwrap_or("")
            let mut idx = 0
            eval_bool_exp_with_atom_eval(
              expr,
              fn(atom) {
                let cur = idx
                idx = idx + 1
                if cur < nested_atom_sets.length() {
                  match nested_atom_sets[cur] {
                    Some((side, sets)) => {
                      let ep_id = if side == "source" { sid } else { tid }
                      return lookup_precomputed_atom_tri(sets, ep_id)
                    }
                    None => ()
                  }
                }
                eval_match_op_tri(
                  extract_field_from_record(merged, atom.key),
                  atom.op,
                )
              },
              lookup_field=Some(fn(k) { extract_field_from_record(merged, k) }),
            )
          }
        }
        if !matched {
          continue
        }
        let lid = canonical_link_id(link, "")
        match self.extract_candidate(merged, lid) {
          Some(cand) =>
            match best {
              None => best = Some(cand)
              Some(cur) =>
                if candidate_wins_full_election(self.mode, has_tb, cand, cur) {
                  best = Some(cand)
                }
            }
          None => ()
        }
      }
      best
    }
  }
}

///|
async fn ExtremumCore::compute_full(
  self : ExtremumCore,
  ctx : @runtime.ComputationContext,
  host_id : String?,
) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
  let locked_host_rec : @storage.Record? = match
    lock_entity_host_for_update_if_pg(ctx, self.target_scope, host_id) {
    HostLockOutcome::Missing => {
      self.trace.record_skip()
      return @runtime.ComputationOutput::Skip
    }
    HostLockOutcome::Locked(rec) => Some(rec)
    HostLockOutcome::NotApplicable => None
  }
  self.trace.record_full_recompute()
  let winner_opt = self.elect_winner_for_host(ctx, host_id, locked_host_rec)
  match winner_opt {
    Some(w) => {
      write_winner_state(ctx, self.handle_id, host_id, WinnerState::Winner(w))
      @runtime.ComputationOutput::Value(self.normalize_output(w.output_val))
    }
    None => {
      write_winner_state(ctx, self.handle_id, host_id, WinnerState::Empty)
      @runtime.ComputationOutput::Value(self.empty_value)
    }
  }
}

///|
/// Core semilattice incremental state transition shared across `KeyEquiJoin`,
/// `InlineFkChild`, `Unbound`, and `JoinTableLink`:
/// - Non-winner removal/departure -> 0 source queries, 0 writes (`Skip`).
/// - Winner removal/departure/downgrade -> 1 `ORDER BY ... LIMIT 1` election query.
/// - Optimal insert/update or `LatestBy` value-only update on winner -> O(1), 0 source queries.
async fn ExtremumCore::apply_candidate_transition(
  self : ExtremumCore,
  ctx : @runtime.ComputationContext,
  host_id : String?,
  locked_host_rec : @storage.Record?,
  prev_state : WinnerState,
  candidate_id : String,
  new_cand : ExtremumCandidate?,
) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
  let has_tb = self.has_tie_breaker()
  match prev_state {
    WinnerState::Uninitialized =>
      @runtime.ComputationOutput::FullRecomputeFallback(
        "uninitialized extremum winner state",
      )
    WinnerState::Empty =>
      match new_cand {
        None => {
          self.trace.record_skip()
          @runtime.ComputationOutput::Skip
        }
        Some(nc) => {
          write_winner_state(
            ctx,
            self.handle_id,
            host_id,
            WinnerState::Winner(nc),
          )
          self.trace.record_incremental()
          @runtime.ComputationOutput::Value(
            self.normalize_output(nc.output_val),
          )
        }
      }
    WinnerState::Winner(w) => {
      let was_winner = w.winner_id == candidate_id
      match new_cand {
        None =>
          if !was_winner {
            self.trace.record_skip()
            @runtime.ComputationOutput::Skip
          } else {
            let next_opt = self.elect_winner_for_host(
              ctx, host_id, locked_host_rec,
            )
            match next_opt {
              Some(nw) => {
                write_winner_state(
                  ctx,
                  self.handle_id,
                  host_id,
                  WinnerState::Winner(nw),
                )
                self.trace.record_incremental()
                @runtime.ComputationOutput::Value(
                  self.normalize_output(nw.output_val),
                )
              }
              None => {
                write_winner_state(
                  ctx,
                  self.handle_id,
                  host_id,
                  WinnerState::Empty,
                )
                self.trace.record_incremental()
                @runtime.ComputationOutput::Value(self.empty_value)
              }
            }
          }
        Some(nc) =>
          if !was_winner {
            if candidate_beats_existing_winner(self.mode, has_tb, nc, w) {
              write_winner_state(
                ctx,
                self.handle_id,
                host_id,
                WinnerState::Winner(nc),
              )
              self.trace.record_incremental()
              @runtime.ComputationOutput::Value(
                self.normalize_output(nc.output_val),
              )
            } else {
              self.trace.record_skip()
              @runtime.ComputationOutput::Skip
            }
          } else if winner_self_update_still_dominant(self.mode, has_tb, nc, w) {
            if !extremum_candidate_eq(nc, w) {
              write_winner_state(
                ctx,
                self.handle_id,
                host_id,
                WinnerState::Winner(nc),
              )
            }
            let prev_out = self.normalize_output(w.output_val)
            let next_out = self.normalize_output(nc.output_val)
            if sql_value_exact_eq(prev_out, next_out) {
              self.trace.record_skip()
              @runtime.ComputationOutput::Skip
            } else {
              self.trace.record_incremental()
              @runtime.ComputationOutput::Value(next_out)
            }
          } else {
            let next_opt = self.elect_winner_for_host(
              ctx, host_id, locked_host_rec,
            )
            match next_opt {
              Some(nw) => {
                write_winner_state(
                  ctx,
                  self.handle_id,
                  host_id,
                  WinnerState::Winner(nw),
                )
                self.trace.record_incremental()
                @runtime.ComputationOutput::Value(
                  self.normalize_output(nw.output_val),
                )
              }
              None => {
                write_winner_state(
                  ctx,
                  self.handle_id,
                  host_id,
                  WinnerState::Empty,
                )
                self.trace.record_incremental()
                @runtime.ComputationOutput::Value(self.empty_value)
              }
            }
          }
      }
    }
  }
}

///|
async fn ExtremumCore::compute_incremental(
  self : ExtremumCore,
  ctx : @runtime.ComputationContext,
  event : @storage.RecordMutationEvent,
  host_id : String?,
  _last_value : @driver.SqlValue?,
) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
  // Always acquire PostgreSQL `FOR UPDATE` on entity host BEFORE reading `_RealDictionary_`
  // winner state so concurrent deletes/inserts on the same host serialize cleanly.
  let locked_host_rec : @storage.Record? = match
    lock_entity_host_for_update_if_pg(ctx, self.target_scope, host_id) {
    HostLockOutcome::Missing => {
      self.trace.record_skip()
      return @runtime.ComputationOutput::Skip
    }
    HostLockOutcome::Locked(rec) => Some(rec)
    HostLockOutcome::NotApplicable => None
  }
  match self.binding {
    AggRelationBinding::KeyEquiJoin(host_entity~, source_entity~, pairs~, ..) => {
      if event.record_name != source_entity {
        self.trace.record_skip()
        return @runtime.ComputationOutput::Skip
      }
      let hid = match host_id {
        Some(id) => id
        None =>
          return @runtime.ComputationOutput::FullRecomputeFallback(
            "missing host id for KeyEquiJoin extremum",
          )
      }
      let prev_state = read_winner_state(ctx, self.handle_id, host_id)
      if prev_state is WinnerState::Uninitialized {
        return @runtime.ComputationOutput::FullRecomputeFallback(
          "uninitialized KeyEquiJoin extremum winner state",
        )
      }
      let host_vals_opt = resolve_equi_join_host_key_values(
        ctx, host_entity, pairs, hid, locked_host_rec,
      )
      let src_id = if event.record_id.length() > 0 {
        event.record_id
      } else {
        match event.record {
          Some(r) => r.id().unwrap_or("")
          None =>
            match event.old_record {
              Some(r) => r.id().unwrap_or("")
              None => ""
            }
        }
      }
      let new_cand : ExtremumCandidate? = match
        (event.kind, event.record, host_vals_opt) {
        (@core.MutationEventKind::Delete, _, _) => None
        (_, Some(rec), Some(hvals)) =>
          if source_matches_equi_join_key_values(rec, pairs, hvals) &&
            self.matches_local_filter(rec) {
            self.extract_candidate(rec, src_id)
          } else {
            None
          }
        _ => None
      }
      self.apply_candidate_transition(
        ctx, host_id, locked_host_rec, prev_state, src_id, new_cand,
      )
    }
    AggRelationBinding::InlineFkChild(child_entity~, fk_property~, ..) => {
      if event.record_name != child_entity {
        self.trace.record_skip()
        return @runtime.ComputationOutput::Skip
      }
      let hid = match host_id {
        Some(id) => id
        None =>
          return @runtime.ComputationOutput::FullRecomputeFallback(
            "missing host id for InlineFkChild extremum",
          )
      }
      let prev_state = read_winner_state(ctx, self.handle_id, host_id)
      if prev_state is WinnerState::Uninitialized {
        return @runtime.ComputationOutput::FullRecomputeFallback(
          "uninitialized InlineFkChild extremum winner state",
        )
      }
      let src_id = if event.record_id.length() > 0 {
        event.record_id
      } else {
        match event.record {
          Some(r) => r.id().unwrap_or("")
          None =>
            match event.old_record {
              Some(r) => r.id().unwrap_or("")
              None => ""
            }
        }
      }
      let new_cand : ExtremumCandidate? = match (event.kind, event.record) {
        (@core.MutationEventKind::Delete, _) => None
        (_, Some(rec)) =>
          if record_field_equals_id(rec, fk_property, hid) &&
            self.matches_local_filter(rec) {
            self.extract_candidate(rec, src_id)
          } else {
            None
          }
        _ => None
      }
      self.apply_candidate_transition(
        ctx, host_id, locked_host_rec, prev_state, src_id, new_cand,
      )
    }
    AggRelationBinding::InlineFkHost(..) => {
      // Host has at most 1 linked target row; O(1) single-row point evaluation.
      let winner_opt = self.elect_winner_for_host(ctx, host_id, locked_host_rec)
      self.trace.record_incremental()
      match winner_opt {
        Some(w) => {
          write_winner_state(
            ctx,
            self.handle_id,
            host_id,
            WinnerState::Winner(w),
          )
          @runtime.ComputationOutput::Value(self.normalize_output(w.output_val))
        }
        None => {
          write_winner_state(ctx, self.handle_id, host_id, WinnerState::Empty)
          @runtime.ComputationOutput::Value(self.empty_value)
        }
      }
    }
    AggRelationBinding::Unbound => {
      if event.record_name != self.record_name {
        self.trace.record_skip()
        return @runtime.ComputationOutput::Skip
      }
      let prev_state = read_winner_state(ctx, self.handle_id, host_id)
      if prev_state is WinnerState::Uninitialized {
        return @runtime.ComputationOutput::FullRecomputeFallback(
          "uninitialized Global extremum winner state",
        )
      }
      let is_rel = ctx
        .table_map()
        .is_relation_or_relation_view(self.record_name)
      let src_id = if is_rel {
        match event.record {
          Some(r) => canonical_link_id(r, event.record_id)
          None =>
            match event.old_record {
              Some(r) => canonical_link_id(r, event.record_id)
              None => event.record_id
            }
        }
      } else if event.record_id.length() > 0 {
        event.record_id
      } else {
        match event.record {
          Some(r) => r.id().unwrap_or("")
          None =>
            match event.old_record {
              Some(r) => r.id().unwrap_or("")
              None => ""
            }
        }
      }
      let new_cand : ExtremumCandidate? = match (event.kind, event.record) {
        (@core.MutationEventKind::Delete, _) => None
        (_, Some(rec)) => {
          let eval_rec = if is_rel {
            wrap_link_record_prefixes(rec)
          } else {
            rec
          }
          if self.matches_local_filter(eval_rec) {
            self.extract_candidate(eval_rec, src_id)
          } else {
            None
          }
        }
        _ => None
      }
      self.apply_candidate_transition(
        ctx, host_id, locked_host_rec, prev_state, src_id, new_cand,
      )
    }
    AggRelationBinding::JoinTableLink(
      relation_name~,
      direction~,
      target_entity~,
      is_symmetric~,
      needs_target_record~,
      prefer_target_fields~,
      ..
    ) => {
      let hid = match host_id {
        Some(id) => id
        None =>
          return @runtime.ComputationOutput::FullRecomputeFallback(
            "missing host id for JoinTableLink extremum",
          )
      }
      let prev_state = read_winner_state(ctx, self.handle_id, host_id)
      if prev_state is WinnerState::Uninitialized {
        return @runtime.ComputationOutput::FullRecomputeFallback(
          "uninitialized JoinTableLink extremum winner state",
        )
      }
      if event.record_name == relation_name {
        let lid = match event.record {
          Some(r) => canonical_link_id(r, event.record_id)
          None =>
            match event.old_record {
              Some(r) => canonical_link_id(r, event.record_id)
              None => event.record_id
            }
        }
        let new_cand : ExtremumCandidate? = match (event.kind, event.record) {
          (@core.MutationEventKind::Delete, _) => None
          (_, Some(link)) =>
            if !link_belongs_to_host(link, hid, direction, is_symmetric) {
              None
            } else {
              let oid_opt = link_other_endpoint_id(
                link, hid, direction, is_symmetric,
              )
              let merged_opt : @storage.Record? = if needs_target_record {
                match oid_opt {
                  Some(oid) =>
                    match
                      ctx.find_one(
                        target_entity,
                        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(oid)),
                      ) {
                      Some(other) =>
                        Some(
                          merge_link_and_target_record(
                            link, other, direction, is_symmetric, prefer_target_fields,
                          ),
                        )
                      None => None
                    }
                  None => None
                }
              } else {
                Some(wrap_link_record_prefixes(link))
              }
              match merged_opt {
                Some(merged) if self.matches_local_filter(merged) =>
                  self.extract_candidate(merged, lid, other_id=oid_opt)
                _ => None
              }
            }
          _ => None
        }
        self.apply_candidate_transition(
          ctx, host_id, locked_host_rec, prev_state, lid, new_cand,
        )
      } else if needs_target_record && event.record_name == target_entity {
        let tid = event.record_id
        if event.kind == @core.MutationEventKind::Delete {
          match prev_state {
            WinnerState::Winner(w) if w.other_id == Some(tid) =>
              self.apply_candidate_transition(
                ctx,
                host_id,
                locked_host_rec,
                prev_state,
                w.winner_id,
                None,
              )
            _ => {
              self.trace.record_skip()
              @runtime.ComputationOutput::Skip
            }
          }
        } else {
          let links = fetch_join_links_between(
            ctx, relation_name, direction, is_symmetric, hid, tid,
          )
          if links.length() == 0 {
            self.trace.record_skip()
            return @runtime.ComputationOutput::Skip
          }
          let mut cur_state = prev_state
          let mut final_out : @runtime.ComputationOutput = @runtime.ComputationOutput::Skip
          for link in links {
            let lid = canonical_link_id(link, "")
            let new_cand : ExtremumCandidate? = match event.record {
              Some(other) => {
                let merged = merge_link_and_target_record(
                  link, other, direction, is_symmetric, prefer_target_fields,
                )
                if self.matches_local_filter(merged) {
                  self.extract_candidate(merged, lid, other_id=Some(tid))
                } else {
                  None
                }
              }
              None => None
            }
            let out = self.apply_candidate_transition(
              ctx, host_id, locked_host_rec, cur_state, lid, new_cand,
            )
            match out {
              @runtime.ComputationOutput::Skip => ()
              _ => final_out = out
            }
            cur_state = read_winner_state(ctx, self.handle_id, host_id)
          }
          final_out
        }
      } else {
        self.trace.record_skip()
        @runtime.ComputationOutput::Skip
      }
    }
    AggRelationBinding::UnboundRelation(..) =>
      @runtime.ComputationOutput::FullRecomputeFallback(
        "UnboundRelation extremum recomputation",
      )
  }
}

///|
/// Data-based `Min` semilattice computation handle.
pub struct MinHandle {
  priv core : ExtremumCore
  trace : ExecutionTrace
}

///|
fn MinHandle::from_table_map(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.MinSpec,
  table_map : @storage.EntityToTableMap?,
  trace : ExecutionTrace,
  join_key~ : @core.JoinKeySpec? = None,
  schema~ : @core.Schema? = None,
  auto_create_host~ : Bool = false,
) -> MinHandle {
  let effective_jk = match spec.join_key {
    Some(jk) => Some(jk)
    None => join_key
  }
  let core = ExtremumCore::new(
    id,
    target,
    ExtremumMode::Min,
    spec.record_name,
    spec.property_name,
    effective_jk,
    spec.value_field,
    spec.value_field,
    None,
    spec.match_exp,
    spec.attribute_query,
    table_map,
    schema,
    trace,
    auto_create_host~,
  )
  { core, trace, }
}

///|
pub fn MinHandle::new(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.MinSpec,
  schema~ : @core.Schema? = None,
  trace~ : ExecutionTrace? = None,
  callbacks~ : ComputationCallbacks? = None,
) -> MinHandle {
  ignore(callbacks)
  let table_map = match schema {
    Some(s) => Some(@storage.EntityToTableMap::from_schema(s))
    None => None
  }
  let t = match trace {
    Some(existing) => existing
    None => ExecutionTrace::new()
  }
  MinHandle::from_table_map(id, target, spec, table_map, t, schema~)
}

///|
pub impl @runtime.ComputationHandle for MinHandle with fn id(self) {
  self.core.handle_id
}

///|
pub impl @runtime.ComputationHandle for MinHandle with fn target(self) {
  self.core.target_scope
}

///|
pub impl @runtime.ComputationHandle for MinHandle with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
pub impl @runtime.ComputationHandle for MinHandle with fn data_dep_sources(self) {
  self.core.data_dep_sources()
}

///|
pub impl @runtime.ComputationHandle for MinHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
pub impl @runtime.ComputationHandle for MinHandle with fn watched_fields_for_source(
  self,
  source_record,
) {
  self.core.watched_fields_for_source(source_record)
}

///|
pub impl @runtime.ComputationHandle for MinHandle with fn plan_incremental(
  self,
  event,
) {
  self.core.plan_incremental(event)
}

///|
pub impl @runtime.ComputationHandle for MinHandle with fn resolve_target_ids(
  self,
  ctx,
  event,
) {
  self.core.resolve_target_ids(ctx, event)
}

///|
pub impl @runtime.ComputationHandle for MinHandle with fn compute_full(
  self,
  ctx,
  host_id,
) {
  self.core.compute_full(ctx, host_id)
}

///|
pub impl @runtime.ComputationHandle for MinHandle with fn compute_incremental(
  self,
  ctx,
  event,
  host_id,
  last_value,
) {
  self.core.compute_incremental(ctx, event, host_id, last_value)
}

///|
pub impl @runtime.ComputationHandle for MinHandle with fn apply_event(
  self,
  _ctx,
  _event,
  _host_id,
  _current_value,
) {
  self.trace.record_skip()
  @runtime.ComputationOutput::Skip
}

///|
/// Data-based `Max` semilattice computation handle.
pub struct MaxHandle {
  priv core : ExtremumCore
  trace : ExecutionTrace
}

///|
fn MaxHandle::from_table_map(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.MaxSpec,
  table_map : @storage.EntityToTableMap?,
  trace : ExecutionTrace,
  join_key~ : @core.JoinKeySpec? = None,
  schema~ : @core.Schema? = None,
  auto_create_host~ : Bool = false,
) -> MaxHandle {
  let effective_jk = match spec.join_key {
    Some(jk) => Some(jk)
    None => join_key
  }
  let core = ExtremumCore::new(
    id,
    target,
    ExtremumMode::Max,
    spec.record_name,
    spec.property_name,
    effective_jk,
    spec.value_field,
    spec.value_field,
    None,
    spec.match_exp,
    spec.attribute_query,
    table_map,
    schema,
    trace,
    auto_create_host~,
  )
  { core, trace, }
}

///|
pub fn MaxHandle::new(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.MaxSpec,
  schema~ : @core.Schema? = None,
  trace~ : ExecutionTrace? = None,
  callbacks~ : ComputationCallbacks? = None,
) -> MaxHandle {
  ignore(callbacks)
  let table_map = match schema {
    Some(s) => Some(@storage.EntityToTableMap::from_schema(s))
    None => None
  }
  let t = match trace {
    Some(existing) => existing
    None => ExecutionTrace::new()
  }
  MaxHandle::from_table_map(id, target, spec, table_map, t, schema~)
}

///|
pub impl @runtime.ComputationHandle for MaxHandle with fn id(self) {
  self.core.handle_id
}

///|
pub impl @runtime.ComputationHandle for MaxHandle with fn target(self) {
  self.core.target_scope
}

///|
pub impl @runtime.ComputationHandle for MaxHandle with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
pub impl @runtime.ComputationHandle for MaxHandle with fn data_dep_sources(self) {
  self.core.data_dep_sources()
}

///|
pub impl @runtime.ComputationHandle for MaxHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
pub impl @runtime.ComputationHandle for MaxHandle with fn watched_fields_for_source(
  self,
  source_record,
) {
  self.core.watched_fields_for_source(source_record)
}

///|
pub impl @runtime.ComputationHandle for MaxHandle with fn plan_incremental(
  self,
  event,
) {
  self.core.plan_incremental(event)
}

///|
pub impl @runtime.ComputationHandle for MaxHandle with fn resolve_target_ids(
  self,
  ctx,
  event,
) {
  self.core.resolve_target_ids(ctx, event)
}

///|
pub impl @runtime.ComputationHandle for MaxHandle with fn compute_full(
  self,
  ctx,
  host_id,
) {
  self.core.compute_full(ctx, host_id)
}

///|
pub impl @runtime.ComputationHandle for MaxHandle with fn compute_incremental(
  self,
  ctx,
  event,
  host_id,
  last_value,
) {
  self.core.compute_incremental(ctx, event, host_id, last_value)
}

///|
pub impl @runtime.ComputationHandle for MaxHandle with fn apply_event(
  self,
  _ctx,
  _event,
  _host_id,
  _current_value,
) {
  self.trace.record_skip()
  @runtime.ComputationOutput::Skip
}

///|
/// Data-based `LatestBy` semilattice computation handle selecting `value_field`
/// from the row maximizing `(order_field DESC, tie_breaker_field DESC NULLS LAST, id DESC)`.
pub struct LatestByHandle {
  priv core : ExtremumCore
  trace : ExecutionTrace
}

///|
fn LatestByHandle::from_table_map(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.LatestBySpec,
  table_map : @storage.EntityToTableMap?,
  trace : ExecutionTrace,
  join_key~ : @core.JoinKeySpec? = None,
  schema~ : @core.Schema? = None,
  auto_create_host~ : Bool = false,
) -> LatestByHandle {
  let effective_jk = match spec.join_key {
    Some(jk) => Some(jk)
    None => join_key
  }
  let core = ExtremumCore::new(
    id,
    target,
    ExtremumMode::LatestBy,
    spec.record_name,
    spec.property_name,
    effective_jk,
    spec.order_field,
    spec.value_field,
    spec.tie_breaker_field,
    spec.match_exp,
    spec.attribute_query,
    table_map,
    schema,
    trace,
    auto_create_host~,
  )
  { core, trace, }
}

///|
pub fn LatestByHandle::new(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.LatestBySpec,
  schema~ : @core.Schema? = None,
  trace~ : ExecutionTrace? = None,
  callbacks~ : ComputationCallbacks? = None,
) -> LatestByHandle {
  ignore(callbacks)
  let table_map = match schema {
    Some(s) => Some(@storage.EntityToTableMap::from_schema(s))
    None => None
  }
  let t = match trace {
    Some(existing) => existing
    None => ExecutionTrace::new()
  }
  LatestByHandle::from_table_map(id, target, spec, table_map, t, schema~)
}

///|
pub impl @runtime.ComputationHandle for LatestByHandle with fn id(self) {
  self.core.handle_id
}

///|
pub impl @runtime.ComputationHandle for LatestByHandle with fn target(self) {
  self.core.target_scope
}

///|
pub impl @runtime.ComputationHandle for LatestByHandle with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
pub impl @runtime.ComputationHandle for LatestByHandle with fn data_dep_sources(
  self,
) {
  self.core.data_dep_sources()
}

///|
pub impl @runtime.ComputationHandle for LatestByHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
pub impl @runtime.ComputationHandle for LatestByHandle with fn watched_fields_for_source(
  self,
  source_record,
) {
  self.core.watched_fields_for_source(source_record)
}

///|
pub impl @runtime.ComputationHandle for LatestByHandle with fn plan_incremental(
  self,
  event,
) {
  self.core.plan_incremental(event)
}

///|
pub impl @runtime.ComputationHandle for LatestByHandle with fn resolve_target_ids(
  self,
  ctx,
  event,
) {
  self.core.resolve_target_ids(ctx, event)
}

///|
pub impl @runtime.ComputationHandle for LatestByHandle with fn compute_full(
  self,
  ctx,
  host_id,
) {
  self.core.compute_full(ctx, host_id)
}

///|
pub impl @runtime.ComputationHandle for LatestByHandle with fn compute_incremental(
  self,
  ctx,
  event,
  host_id,
  last_value,
) {
  self.core.compute_incremental(ctx, event, host_id, last_value)
}

///|
pub impl @runtime.ComputationHandle for LatestByHandle with fn apply_event(
  self,
  _ctx,
  _event,
  _host_id,
  _current_value,
) {
  self.trace.record_skip()
  @runtime.ComputationOutput::Skip
}
