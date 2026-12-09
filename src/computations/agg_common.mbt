///|
/// Shared aggregation binding and strict incremental execution engine used across
/// `Count`, `Summation`, `WeightedSummation`, `Average`, `Every`, and `Any`.

///|
priv enum AggRelationBinding {
  Unbound
  UnboundRelation(
    relation_name~ : String,
    is_view~ : Bool,
    is_inline_fk~ : Bool,
    inline_fk_owner~ : String,
    inline_fk_property~ : String,
    inline_fk_cardinality~ : @core.Cardinality,
    source_entity~ : String,
    target_entity~ : String,
    needs_source_record~ : Bool,
    needs_target_record~ : Bool,
    link_watched_fields~ : Array[String],
    source_watched_fields~ : Array[String],
    target_watched_fields~ : Array[String],
  )
  InlineFkChild(
    child_entity~ : String,
    fk_property~ : String,
    relation_name~ : String,
  )
  InlineFkHost(
    host_entity~ : String,
    fk_property~ : String,
    target_entity~ : String,
    relation_name~ : String,
    target_is_view~ : Bool,
  )
  JoinTableLink(
    relation_name~ : String,
    direction~ : @storage.RelationDirection,
    target_entity~ : String,
    is_symmetric~ : Bool,
    needs_target_record~ : Bool,
    prefer_target_fields~ : Bool,
    link_watched_fields~ : Array[String],
    target_watched_fields~ : Array[String],
  )
  KeyEquiJoin(
    host_entity~ : String,
    source_entity~ : String,
    pairs~ : Array[@core.KeyEquiJoinPair],
    host_key_fields~ : Array[String],
    source_key_fields~ : Array[String],
  )
}

///|
/// Logical numeric output kind for `Summation`, `WeightedSummation`, and `Average`.
#derive(Eq)
priv enum AggNumericOutputKind {
  Int
  Float
  Decimal(precision~ : Int32, scale~ : Int32)
}

///|
/// Outcome of acquiring a PostgreSQL `FOR UPDATE` row lock on an entity host.
priv enum HostLockOutcome {
  NotApplicable
  Missing
  Locked(@storage.Record)
}

///|
/// Structural and leaf-field dependency rule derived from nested relation paths
/// in an aggregation's `match_exp`.
#derive(Eq)
priv enum NestedDepRule {
  RelationRecord(String)
  EntityLifecycle(String)
  EntityField(entity~ : String, field~ : String)
}

///|
/// Classification of a dotted field path starting from a logical entity/view.
priv enum EntityPathKind {
  DirectColumn
  LocalJsonPath
  RelationScalar(
    hop_segs~ : Array[String],
    leaf_column~ : String,
    has_to_many~ : Bool,
  )
  RelationJsonPath(
    hop_segs~ : Array[String],
    leaf_column~ : String,
    leaf_json_path~ : String,
    has_to_many~ : Bool,
  )
}

///|
fn classify_entity_dotted_path(
  tm : @storage.EntityToTableMap,
  start_entity : String,
  path : String,
) -> EntityPathKind {
  let segs = split_dotted(path)
  if segs.length() <= 1 {
    return EntityPathKind::DirectColumn
  }
  let hop_segs : Array[String] = []
  let mut cur = start_entity
  let mut has_to_many = false
  for i = 0; i < segs.length() - 1; i = i + 1 {
    match tm.get_relation_endpoint(cur, segs[i]) {
      Some(ep) => {
        if ep.is_to_many {
          has_to_many = true
        }
        hop_segs.push(segs[i])
        cur = ep.target_entity
      }
      None => break
    }
  }
  let n_hops = hop_segs.length()
  if n_hops == 0 {
    EntityPathKind::LocalJsonPath
  } else if n_hops == segs.length() - 1 {
    EntityPathKind::RelationScalar(
      hop_segs~,
      leaf_column=segs[n_hops],
      has_to_many~,
    )
  } else {
    let tail : Array[String] = []
    for j = n_hops; j < segs.length(); j = j + 1 {
      tail.push(segs[j])
    }
    EntityPathKind::RelationJsonPath(
      hop_segs~,
      leaf_column=segs[n_hops],
      leaf_json_path=tail.join("."),
      has_to_many~,
    )
  }
}

///|
fn bool_exp_all_atoms_sql_compilable(
  tm : @storage.EntityToTableMap,
  entity_name : String,
  exp : @core.BoolExp,
) -> Bool {
  if bool_exp_has_null_order_cmp(exp) {
    return false
  }
  for key in exp.referenced_keys() {
    match classify_entity_dotted_path(tm, entity_name, key) {
      EntityPathKind::LocalJsonPath | EntityPathKind::RelationJsonPath(..) =>
        return false
      EntityPathKind::DirectColumn | EntityPathKind::RelationScalar(..) => ()
    }
  }
  true
}

///|
fn push_unique_nested_rule(
  rules : Array[NestedDepRule],
  rule : NestedDepRule,
) -> Unit {
  if !rules.contains(rule) {
    rules.push(rule)
  }
}

///|
/// Sanitizes a floating-point value according to Axiom/`interaqt` numeric aggregation semantics:
/// `NaN`, `+Infinity`, `-Infinity`, and `-0.0` normalize to `0.0`.
fn sanitize_double(v : Double) -> Double {
  if v.is_nan() || v.is_inf() {
    0.0
  } else if v == 0.0 {
    0.0
  } else {
    v
  }
}

///|
fn decimal_zero(scale~ : Int32 = 0) -> @core.DecimalValue {
  let s = if scale < 0 { 0 } else { scale }
  @core.DecimalValue::zero(scale=s) catch {
    _ =>
      @core.DecimalValue::from_string("0") catch {
        _ => abort("unreachable")
      }
  }
}

///|
fn decimal_to_double_approx(d : @core.DecimalValue) -> Double {
  let parsed = @json.parse(d.to_string()) catch { _ => return 0.0 }
  match parsed {
    Number(n, ..) => sanitize_double(n)
    _ => 0.0
  }
}

///|
/// Converts an optional `SqlValue` to a finite `Double`, returning `0.0` for `None`,
/// `Null`, non-numeric values, `NaN`, or `Infinity`.
fn sql_value_to_finite_double(val : @driver.SqlValue?) -> Double {
  match val {
    Some(@driver.SqlValue::Int(i)) => sanitize_double(i.to_double())
    Some(@driver.SqlValue::Float(f)) => sanitize_double(f)
    Some(@driver.SqlValue::Decimal(d)) => decimal_to_double_approx(d)
    _ => 0.0
  }
}

///|
/// Converts an optional `SqlValue` to an exact `@core.DecimalValue`, returning `0`
/// for `None`, `Null`, or non-numeric values. Never truncates `Decimal` via `Double`.
fn sql_value_to_exact_decimal(val : @driver.SqlValue?) -> @core.DecimalValue {
  match val {
    Some(@driver.SqlValue::Decimal(d)) => d
    Some(@driver.SqlValue::Int(i)) =>
      @core.DecimalValue::from_int64(i) catch {
        _ => decimal_zero()
      }
    Some(@driver.SqlValue::Float(f)) =>
      if f.is_nan() || f.is_inf() {
        decimal_zero()
      } else {
        @core.DecimalValue::from_string(f.to_string()) catch {
          _ => decimal_zero()
        }
      }
    _ => decimal_zero()
  }
}

///|
/// Extracts an exact `@core.DecimalValue` field from a record, supporting
/// `&.`/`link.`/`target.`/`source.` prefixes and normalizing `Null`/missing to `0`.
fn extract_decimal_field(
  rec : @storage.Record,
  field : String,
) -> @core.DecimalValue {
  match extract_field_from_record(rec, field) {
    Some(v) => return sql_value_to_exact_decimal(Some(v))
    None => ()
  }
  let (side, inner) = parse_field_prefix(field)
  if side == "link" {
    sql_value_to_exact_decimal(extract_field_from_record(rec, inner))
  } else {
    decimal_zero()
  }
}

///|
/// Encodes a numeric aggregation result to match the target column's logical kind
/// (`Int` column -> `SqlValue::Int`; `Float` column or `Global` -> `SqlValue::Float`).
fn encode_numeric_output(v : Double, output_is_int : Bool) -> @driver.SqlValue {
  let clean = sanitize_double(v)
  if output_is_int {
    @driver.SqlValue::Int(clean.to_int64())
  } else {
    @driver.SqlValue::Float(clean)
  }
}

///|
fn decimal_error_message(err : @core.DecimalError) -> String {
  match err {
    @core.DecimalError::InvalidFormat(input~, detail~) =>
      "invalid decimal format '" + input + "': " + detail
    @core.DecimalError::InvalidScale(scale~, detail~) =>
      "invalid decimal scale " + scale.to_string() + ": " + detail
    @core.DecimalError::DivisionByZero => "decimal division by zero"
    @core.DecimalError::PrecisionOverflow(detail~) =>
      "decimal precision overflow: " + detail
  }
}

///|
/// Rescales an exact `DecimalValue` to the target column's declared `(precision, scale)`
/// and wraps it in `SqlValue::Decimal`.
fn encode_decimal_output(
  handle_id : String,
  v : @core.DecimalValue,
  precision : Int32,
  scale : Int32,
) -> @driver.SqlValue raise @runtime.RuntimeError {
  let rescaled = v.rescale(scale) catch {
    err =>
      raise @runtime.RuntimeError::ComputationFailed(
        computation=handle_id,
        message="failed to rescale decimal output: " +
          decimal_error_message(err),
      )
  }
  if !rescaled.fits_precision(precision, scale) {
    raise @runtime.RuntimeError::ComputationFailed(
      computation=handle_id,
      message="decimal output '" +
        rescaled.to_string() +
        "' overflows Decimal(" +
        precision.to_string() +
        ", " +
        scale.to_string() +
        ")",
    )
  }
  @driver.SqlValue::Decimal(rescaled)
}

///|
/// Determines the logical numeric output kind (`Int`, `Float`, or `Decimal(precision, scale)`)
/// for a numeric aggregation target column or global dictionary.
fn resolve_target_column_numeric_kind(
  target : @runtime.ComputationTarget,
  table_map : @storage.EntityToTableMap?,
  schema : @core.Schema?,
) -> AggNumericOutputKind {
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
          match col.logical_kind {
            @storage.ColumnLogicalKind::Int => AggNumericOutputKind::Int
            @storage.ColumnLogicalKind::Decimal(precision~, scale~) =>
              AggNumericOutputKind::Decimal(precision~, scale~)
            _ => AggNumericOutputKind::Float
          }
        None => AggNumericOutputKind::Float
      }
    }
    (@runtime.ComputationTarget::Global(name), _) =>
      match schema {
        Some(s) => {
          for d in s.dictionaries {
            if d.name == name {
              match d.scalar_type {
                @core.ScalarType::Decimal(precision~, scale~) =>
                  return AggNumericOutputKind::Decimal(precision~, scale~)
                _ => return AggNumericOutputKind::Float
              }
            }
          }
          AggNumericOutputKind::Float
        }
        None => AggNumericOutputKind::Float
      }
    _ => AggNumericOutputKind::Float
  }
}

///|
/// Checks whether all named value fields on the aggregation source are exact `Int` columns,
/// enabling direct SQL `atomic_delta_in_tx` pushdown for `Int -> Int` summations without
/// fractional-truncation shadow state.
fn resolve_source_fields_are_exact_int(
  record_name : String,
  binding : AggRelationBinding,
  fields : Array[String],
  has_callback : Bool,
  table_map : @storage.EntityToTableMap?,
) -> Bool {
  if has_callback || fields.length() == 0 {
    return false
  }
  let tm = match table_map {
    Some(m) => m
    None => return false
  }
  let check_entity_col = fn(entity : String, field : String) -> Bool {
    if field.contains(".") {
      return false
    }
    let base = tm.resolve_base_entity_name(entity)
    match tm.get_entity(base) {
      Some(em) =>
        match em.column_by_property.get(field) {
          Some(col) => col.logical_kind == @storage.ColumnLogicalKind::Int
          None => false
        }
      None => false
    }
  }
  let check_relation_col = fn(rel : String, field : String) -> Bool {
    if field.contains(".") {
      return false
    }
    let base = tm.resolve_base_relation_name(rel)
    match tm.get_relation(base) {
      Some(rm) =>
        match rm.column_by_property.get(field) {
          Some(col) => col.logical_kind == @storage.ColumnLogicalKind::Int
          None => false
        }
      None => false
    }
  }
  for raw in fields {
    let (side, inner) = parse_field_prefix(raw)
    let ok = match binding {
      AggRelationBinding::KeyEquiJoin(source_entity~, ..) =>
        side == "" && check_entity_col(source_entity, inner)
      AggRelationBinding::InlineFkChild(child_entity~, ..) =>
        side == "" && check_entity_col(child_entity, inner)
      AggRelationBinding::InlineFkHost(target_entity~, ..) =>
        side == "" && check_entity_col(target_entity, inner)
      AggRelationBinding::Unbound =>
        side == "" &&
        (if tm.is_relation_or_relation_view(record_name) {
          check_relation_col(record_name, inner)
        } else {
          check_entity_col(record_name, inner)
        })
      AggRelationBinding::JoinTableLink(
        relation_name~,
        target_entity~,
        prefer_target_fields~,
        ..
      ) =>
        if side == "link" {
          check_relation_col(relation_name, inner)
        } else if side == "target" || side == "source" {
          check_entity_col(target_entity, inner)
        } else if prefer_target_fields {
          check_entity_col(target_entity, inner)
        } else {
          check_relation_col(relation_name, inner)
        }
      AggRelationBinding::UnboundRelation(
        relation_name~,
        source_entity~,
        target_entity~,
        ..
      ) =>
        if side == "source" {
          check_entity_col(source_entity, inner)
        } else if side == "target" {
          check_entity_col(target_entity, inner)
        } else {
          check_relation_col(relation_name, inner)
        }
    }
    if !ok {
      return false
    }
  }
  true
}

///|
/// Checks statically whether the sum/product of `fields` on the aggregation source is
/// guaranteed to have fractional scale `<= target_scale`. For `Summation` (`is_product=false`),
/// requires every field's declared scale `<= target_scale`; for `WeightedSummation`
/// (`is_product=true`), requires the sum of both fields' declared scales `<= target_scale`.
/// When `true`, direct SQL `atomic_delta_in_tx` is guaranteed never to mix with fine-scale
/// `_RealDictionary_` shadow state.
fn resolve_source_fields_decimal_fit_scale(
  record_name : String,
  binding : AggRelationBinding,
  fields : Array[String],
  is_product : Bool,
  has_callback : Bool,
  target_scale : Int32,
  table_map : @storage.EntityToTableMap?,
) -> Bool {
  if has_callback || fields.length() == 0 {
    return false
  }
  let tm = match table_map {
    Some(m) => m
    None => return false
  }
  let kind_scale = fn(kind : @storage.ColumnLogicalKind) -> Int32? {
    match kind {
      @storage.ColumnLogicalKind::Int => Some(0)
      @storage.ColumnLogicalKind::Decimal(scale~, ..) => Some(scale)
      _ => None
    }
  }
  let entity_col_scale = fn(entity : String, field : String) -> Int32? {
    if field.contains(".") {
      return None
    }
    let base = tm.resolve_base_entity_name(entity)
    match tm.get_entity(base) {
      Some(em) =>
        match em.column_by_property.get(field) {
          Some(col) => kind_scale(col.logical_kind)
          None => None
        }
      None => None
    }
  }
  let relation_col_scale = fn(rel : String, field : String) -> Int32? {
    if field.contains(".") {
      return None
    }
    let base = tm.resolve_base_relation_name(rel)
    match tm.get_relation(base) {
      Some(rm) =>
        match rm.column_by_property.get(field) {
          Some(col) => kind_scale(col.logical_kind)
          None => None
        }
      None => None
    }
  }
  let mut total_scale = 0
  let mut max_scale = 0
  for raw in fields {
    let (side, inner) = parse_field_prefix(raw)
    let sc_opt = match binding {
      AggRelationBinding::KeyEquiJoin(source_entity~, ..) =>
        if side == "" {
          entity_col_scale(source_entity, inner)
        } else {
          None
        }
      AggRelationBinding::InlineFkChild(child_entity~, ..) =>
        if side == "" {
          entity_col_scale(child_entity, inner)
        } else {
          None
        }
      AggRelationBinding::InlineFkHost(target_entity~, ..) =>
        if side == "" {
          entity_col_scale(target_entity, inner)
        } else {
          None
        }
      AggRelationBinding::Unbound =>
        if side == "" {
          if tm.is_relation_or_relation_view(record_name) {
            relation_col_scale(record_name, inner)
          } else {
            entity_col_scale(record_name, inner)
          }
        } else {
          None
        }
      AggRelationBinding::JoinTableLink(
        relation_name~,
        target_entity~,
        prefer_target_fields~,
        ..
      ) =>
        if side == "link" {
          relation_col_scale(relation_name, inner)
        } else if side == "target" || side == "source" {
          entity_col_scale(target_entity, inner)
        } else if prefer_target_fields {
          entity_col_scale(target_entity, inner)
        } else {
          relation_col_scale(relation_name, inner)
        }
      AggRelationBinding::UnboundRelation(
        relation_name~,
        source_entity~,
        target_entity~,
        ..
      ) =>
        if side == "source" {
          entity_col_scale(source_entity, inner)
        } else if side == "target" {
          entity_col_scale(target_entity, inner)
        } else {
          relation_col_scale(relation_name, inner)
        }
    }
    match sc_opt {
      Some(s) => {
        total_scale = total_scale + s
        if s > max_scale {
          max_scale = s
        }
      }
      None => return false
    }
  }
  if is_product {
    total_scale <= target_scale
  } else {
    max_scale <= target_scale
  }
}

///|
/// SQL equijoin key equality (`NULL != NULL`; exact numeric equality for `Decimal`).
fn sql_join_key_eq(a : @driver.SqlValue, b : @driver.SqlValue) -> Bool {
  match (a, b) {
    (@driver.SqlValue::Null, _) | (_, @driver.SqlValue::Null) => false
    (@driver.SqlValue::Int(x), @driver.SqlValue::Int(y)) => x == y
    (@driver.SqlValue::Float(x), @driver.SqlValue::Float(y)) => x == y
    (@driver.SqlValue::Decimal(x), @driver.SqlValue::Decimal(y)) =>
      x.numeric_eq(y)
    (@driver.SqlValue::Text(x), @driver.SqlValue::Text(y)) => x == y
    (@driver.SqlValue::Bool(x), @driver.SqlValue::Bool(y)) => x == y
    (@driver.SqlValue::Bytes(x), @driver.SqlValue::Bytes(y)) => x == y
    _ => a == b
  }
}

///|
/// Optional key equality for detecting whether a key column value actually changed
/// between `old_record` and `record` (treats `None` and `Some(Null)` as equal).
fn sql_opt_key_eq(a : @driver.SqlValue?, b : @driver.SqlValue?) -> Bool {
  match (a, b) {
    (None, None)
    | (None, Some(@driver.SqlValue::Null))
    | (Some(@driver.SqlValue::Null), None)
    | (Some(@driver.SqlValue::Null), Some(@driver.SqlValue::Null)) => true
    (Some(x), Some(y)) => sql_join_key_eq(x, y)
    _ => false
  }
}

///|
/// Extracts all join key values from `rec`. Returns `None` if any key column is
/// missing or `NULL` (SQL `NULL != NULL` semantics: cannot match any row).
fn extract_non_null_key_values(
  rec : @storage.Record,
  fields : Array[String],
) -> Array[@driver.SqlValue]? {
  let out : Array[@driver.SqlValue] = []
  for f in fields {
    match rec.get(f) {
      None | Some(@driver.SqlValue::Null) => return None
      Some(v) => out.push(v)
    }
  }
  Some(out)
}

///|
fn key_value_arrays_equal(
  a : Array[@driver.SqlValue]?,
  b : Array[@driver.SqlValue]?,
) -> Bool {
  match (a, b) {
    (None, None) => true
    (Some(xs), Some(ys)) => {
      if xs.length() != ys.length() {
        return false
      }
      for i = 0; i < xs.length(); i = i + 1 {
        if !sql_join_key_eq(xs[i], ys[i]) {
          return false
        }
      }
      true
    }
    _ => false
  }
}

///|
fn build_equi_join_match_exp(
  fields : Array[String],
  vals : Array[@driver.SqlValue],
) -> @storage.MatchExp {
  let mut acc = @storage.MatchExp::Eq(fields[0], vals[0])
  for i = 1; i < fields.length(); i = i + 1 {
    acc = @storage.MatchExp::And(acc, @storage.MatchExp::Eq(fields[i], vals[i]))
  }
  acc
}

///|
fn record_matches_equi_join_host(
  source_rec : @storage.Record,
  host_rec : @storage.Record,
  pairs : Array[@core.KeyEquiJoinPair],
) -> Bool {
  for pair in pairs {
    match
      (host_rec.get(pair.host_property), source_rec.get(pair.source_property)) {
      (Some(hv), Some(sv)) => if !sql_join_key_eq(hv, sv) { return false }
      _ => return false
    }
  }
  true
}

///|
fn equi_join_fields_changed(
  old_rec : @storage.Record,
  new_rec : @storage.Record,
  fields : Array[String],
) -> Bool {
  for f in fields {
    if !sql_opt_key_eq(old_rec.get(f), new_rec.get(f)) {
      return true
    }
  }
  false
}

///|
fn binding_uses_join_edge_state(binding : AggRelationBinding) -> Bool {
  match binding {
    AggRelationBinding::JoinTableLink(needs_target_record=true, ..) => true
    _ => false
  }
}

///|
/// Returns `true` when an entity `Property` aggregate can push additive deltas directly
/// via `ERStorage::atomic_delta_in_tx` (zero pre-SELECT on leaf hosts, row-atomic on PG).
fn can_use_sql_delta_pushdown(
  target_scope : @runtime.ComputationTarget,
  binding : AggRelationBinding,
  table_map : @storage.EntityToTableMap?,
) -> Bool {
  match (target_scope, binding) {
    (@runtime.ComputationTarget::Property(entity~, ..), _) => {
      if binding is AggRelationBinding::InlineFkHost(..) {
        return false
      }
      match table_map {
        Some(tm) => !tm.is_relation_or_relation_view(entity)
        None => false
      }
    }
    _ => false
  }
}

///|
/// On PostgreSQL, acquires an exclusive `FOR UPDATE` row lock on an entity host record
/// before reading or mutating composite aggregate state (`_RealDictionary_`, `Average`,
/// `Every`, `Any`, `Int`-shadow `Summation`, or cross-entity join per-edge state).
async fn lock_entity_host_for_update_if_pg(
  ctx : @runtime.ComputationContext,
  target_scope : @runtime.ComputationTarget,
  host_id : String?,
) -> HostLockOutcome raise @runtime.RuntimeError {
  if ctx.storage.dialect != @driver.Dialect::Postgres {
    return HostLockOutcome::NotApplicable
  }
  match (target_scope, host_id) {
    (@runtime.ComputationTarget::Property(entity~, ..), Some(rid)) => {
      if ctx.storage.table_map.is_relation_or_relation_view(entity) {
        return HostLockOutcome::NotApplicable
      }
      let locked = ctx.storage.find_one_in_tx(
        ctx.tx,
        entity,
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
        lock_mode=Some(@storage.RowLockMode::ForUpdate),
      ) catch {
        err => raise @runtime.RuntimeError::Storage(err)
      }
      match locked {
        Some(rec) => HostLockOutcome::Locked(rec)
        None => HostLockOutcome::Missing
      }
    }
    _ => HostLockOutcome::NotApplicable
  }
}

///|
/// Pushes down a single-column additive delta via `ERStorage::atomic_delta_in_tx`
/// (`SET col = COALESCE(col, 0) + $delta WHERE id = $rid RETURNING *`) using
/// `UpdateOldRecordPolicy::PlanDriven`.
async fn apply_sql_atomic_delta_in_tx(
  ctx : @runtime.ComputationContext,
  entity : String,
  property : String,
  rid : String,
  delta_val : @driver.SqlValue,
) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
  let deltas : Map[String, @driver.SqlValue] = Map([])
  deltas.set(property, delta_val)
  let events : Array[@storage.RecordMutationEvent] = []
  let updated = ctx.storage.atomic_delta_in_tx(
    ctx.tx,
    entity,
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
    deltas,
    events,
    old_record_policy=@storage.UpdateOldRecordPolicy::PlanDriven,
  ) catch {
    err => raise @runtime.RuntimeError::Storage(err)
  }
  if updated.length() == 0 || events.length() == 0 {
    @runtime.ComputationOutput::Skip
  } else {
    @runtime.ComputationOutput::Mutations(events)
  }
}

///|
/// Compares two entity/view names by their underlying physical base table name.
fn same_physical_entity(
  tm : @storage.EntityToTableMap,
  a : String,
  b : String,
) -> Bool {
  tm.resolve_base_entity_name(a) == tm.resolve_base_entity_name(b)
}

///|
/// Resolves the logical entity/view name to subscribe to and query for a relation endpoint,
/// preserving view/merged-input specificity.
fn choose_logical_entity(
  tm : @storage.EntityToTableMap,
  spec_record_name : String,
  endpoint_entity : String,
  physical_name : String,
) -> String {
  if same_physical_entity(tm, spec_record_name, physical_name) {
    if tm.get_view(spec_record_name) is Some(_) {
      spec_record_name
    } else if tm.get_view(endpoint_entity) is Some(_) {
      endpoint_entity
    } else {
      spec_record_name
    }
  } else {
    endpoint_entity
  }
}

///|
fn agg_is_self_target_key(
  target : @runtime.ComputationTarget,
  key : String,
) -> Bool {
  match target {
    @runtime.ComputationTarget::Property(entity~, property~) =>
      key == entity + "." + property ||
      key == "property:" + entity + "." + property
    @runtime.ComputationTarget::Properties(record~, properties~) => {
      for property in properties {
        if key == record + "." + property ||
          key == "property:" + record + "." + property {
          return true
        }
      }
      false
    }
    @runtime.ComputationTarget::Global(name) =>
      key == name || key == "global:" + name || key == "dict:" + name
    @runtime.ComputationTarget::Entity(name) =>
      key == name || key == "entity:" + name
    @runtime.ComputationTarget::Relation(name) =>
      key == name || key == "relation:" + name
  }
}

///|
/// Strips explicit join-table field prefixes (`&.`, `link.`, `target.`, `source.`) and returns
/// `(explicit_side, raw_field_path)` where `explicit_side` is `"link"`, `"target"`, `"source"`, or `""`.
fn parse_field_prefix(field : String) -> (String, String) {
  if field.has_prefix("&.") {
    ("link", field[2:].to_owned())
  } else if field.has_prefix("link.") {
    ("link", field[5:].to_owned())
  } else if field.has_prefix("target.") {
    ("target", field[7:].to_owned())
  } else if field.has_prefix("source.") {
    ("source", field[7:].to_owned())
  } else {
    ("", field)
  }
}

///|
fn other_endpoint_prefix(direction : @storage.RelationDirection) -> String {
  match direction {
    @storage.RelationDirection::SourceToTarget => "target"
    @storage.RelationDirection::TargetToSource => "source"
  }
}

///|
fn is_other_endpoint_prefix(
  side : String,
  direction : @storage.RelationDirection,
  is_symmetric : Bool,
) -> Bool {
  if is_symmetric {
    side == "target" || side == "source"
  } else {
    side == other_endpoint_prefix(direction)
  }
}

///|
fn top_level_segment(path : String) -> String {
  if path.contains(".") {
    let segs = split_dotted(path)
    if segs.length() > 0 {
      segs[0]
    } else {
      path
    }
  } else {
    path
  }
}

///|
fn table_map_relation_has_field(
  tm : @storage.EntityToTableMap,
  relation_name : String,
  field : String,
) -> Bool {
  let base_rel = tm.resolve_base_relation_name(relation_name)
  match tm.get_relation(base_rel) {
    Some(rm) => rm.column_by_property.contains(top_level_segment(field))
    None => false
  }
}

///|
fn table_map_entity_has_field(
  tm : @storage.EntityToTableMap,
  entity_name : String,
  field : String,
) -> Bool {
  let base_ent = tm.resolve_base_entity_name(entity_name)
  match tm.get_entity(base_ent) {
    Some(em) => em.column_by_property.contains(top_level_segment(field))
    None => false
  }
}

///|
/// Single authoritative field classifier for `JoinTableLink` across all aggregation operators.
/// Handles direction-aware `target.*` / `source.*` / `link.*` / `&.` prefixes, mixed link+other
/// predicates, nested relation hops on the opposite endpoint, `FilteredEntity` targets, and callbacks.
fn classify_join_table_fields(
  tm : @storage.EntityToTableMap,
  relation_name : String,
  direction : @storage.RelationDirection,
  target_entity : String,
  is_symmetric : Bool,
  spec_record_name : String,
  target_is_view : Bool,
  match_exp : @core.BoolExp?,
  value_fields : Array[String],
  attribute_query : Array[String],
  has_callback : Bool,
) -> (Bool, Bool, Array[String], Array[String]) {
  // Keep two orthogonal dimensions strictly separate:
  // - `needs_target`: whether the opposite endpoint row must be fetched/subscribed (always true when
  //   `target_is_view` is true to enforce view membership, or when any field/prefix/callback targets it).
  // - `prefer_target`: whether unprefixed colliding field names belong to the opposite endpoint entity
  //   rather than the link table (true ONLY when `spec_record_name` refers to the opposite entity/view,
  //   never merely because `target_is_view` is true while `spec_record_name` names the relation itself).
  let prefer_target = !tm.is_relation_or_relation_view(spec_record_name) &&
    (
      spec_record_name == target_entity ||
      same_physical_entity(tm, spec_record_name, target_entity)
    )
  let link_watched : Array[String] = []
  let target_watched : Array[String] = []
  let mut needs_target = target_is_view

  let classify_one = fn(raw_field : String) -> Unit {
    if raw_field.length() == 0 {
      return
    }
    let (explicit_side, inner) = parse_field_prefix(raw_field)
    let root = top_level_segment(inner)
    if explicit_side == "link" {
      push_unique_str(link_watched, root)
      return
    }
    if is_other_endpoint_prefix(explicit_side, direction, is_symmetric) {
      needs_target = true
      if !inner.contains(".") ||
        tm.get_relation_endpoint(target_entity, root) is None {
        push_unique_str(target_watched, root)
      }
      return
    }
    let on_link = table_map_relation_has_field(tm, relation_name, root)
    let on_target_col = table_map_entity_has_field(tm, target_entity, root)
    let on_target_rel = inner.contains(".") &&
      tm.get_relation_endpoint(target_entity, root) is Some(_)
    if (on_target_col || on_target_rel) && !on_link {
      needs_target = true
      if !on_target_rel {
        push_unique_str(target_watched, root)
      }
    } else if on_link && !on_target_col && !on_target_rel {
      push_unique_str(link_watched, root)
    } else if prefer_target {
      needs_target = true
      if !on_target_rel {
        push_unique_str(target_watched, root)
      }
    } else {
      push_unique_str(link_watched, root)
    }
  }

  match match_exp {
    Some(expr) =>
      for k in expr.referenced_keys() {
        classify_one(k)
      }
    None => ()
  }
  for vf in value_fields {
    classify_one(vf)
  }
  for aq in attribute_query {
    classify_one(aq)
  }
  if has_callback && prefer_target {
    needs_target = true
  }
  (needs_target, prefer_target, link_watched, target_watched)
}

///|
/// Resolves the logical (view-preserving) `(source_entity, target_entity)` pair for
/// a physical relation or relation view (`FilteredRelation` / `MergedRelation`).
fn resolve_relation_logical_endpoints(
  tm : @storage.EntityToTableMap,
  relation_name : String,
) -> (String, String) {
  let base_rel_name = tm.resolve_base_relation_name(relation_name)
  let base_src = match tm.get_relation(base_rel_name) {
    Some(rm) => rm.source_entity
    None => ""
  }
  let base_tgt = match tm.get_relation(base_rel_name) {
    Some(rm) => rm.target_entity
    None => ""
  }
  match tm.get_view(relation_name) {
    Some(rv) if rv.is_relation_view() =>
      (
        rv.source_entity.unwrap_or(base_src),
        rv.target_entity.unwrap_or(base_tgt),
      )
    _ =>
      match tm.get_relation(relation_name) {
        Some(rm) => {
          let logical_tgt = match
            tm.get_relation_endpoint(rm.source_entity, rm.source_property) {
            Some(ep) if ep.relation_name == relation_name => ep.target_entity
            _ => rm.target_entity
          }
          let logical_src = if rm.source_entity == rm.target_entity &&
            rm.source_property == rm.target_property {
            logical_tgt
          } else {
            match
              tm.get_relation_endpoint(rm.target_entity, rm.target_property) {
              Some(ep) if ep.relation_name == relation_name => ep.target_entity
              _ => rm.source_entity
            }
          }
          (logical_src, logical_tgt)
        }
        None => (base_src, base_tgt)
      }
  }
}

///|
/// Classifies fields referenced by an unbound (`Global` or `Property(property_name=None)`)
/// aggregation over a relation (`JoinTable`, `InlineForeignKey`, `FilteredRelation`,
/// `MergedRelation`) into link, source-endpoint, and target-endpoint watch sets.
fn classify_unbound_relation_fields(
  tm : @storage.EntityToTableMap,
  source_entity : String,
  target_entity : String,
  source_is_view : Bool,
  target_is_view : Bool,
  is_inline_fk : Bool,
  match_exp : @core.BoolExp?,
  value_fields : Array[String],
  attribute_query : Array[String],
  has_callback : Bool,
) -> (Bool, Bool, Array[String], Array[String], Array[String]) {
  let mut needs_source = source_is_view
  let mut needs_target = target_is_view
  let link_watched : Array[String] = []
  let source_watched : Array[String] = []
  let target_watched : Array[String] = []

  let classify_one = fn(raw_field : String) -> Unit {
    if raw_field.length() == 0 {
      return
    }
    let (explicit_side, inner) = parse_field_prefix(raw_field)
    let root = top_level_segment(inner)
    if explicit_side == "source" {
      needs_source = true
      if !inner.contains(".") ||
        tm.get_relation_endpoint(source_entity, root) is None {
        push_unique_str(source_watched, root)
      }
    } else if explicit_side == "target" {
      needs_target = true
      if !inner.contains(".") ||
        tm.get_relation_endpoint(target_entity, root) is None {
        push_unique_str(target_watched, root)
      }
    } else {
      push_unique_str(link_watched, root)
    }
  }

  match match_exp {
    Some(expr) =>
      for k in expr.referenced_keys() {
        classify_one(k)
      }
    None => ()
  }
  for vf in value_fields {
    classify_one(vf)
  }
  for aq in attribute_query {
    classify_one(aq)
  }
  if is_inline_fk && has_callback && attribute_query.length() == 0 {
    needs_source = true
    needs_target = true
  }
  (needs_source, needs_target, link_watched, source_watched, target_watched)
}

///|
/// Builds an `UnboundRelation` binding if `record_name` names a relation or relation view,
/// or `Unbound` for an entity/entity-view.
fn resolve_unbound_binding(
  record_name : String,
  match_exp : @core.BoolExp?,
  value_fields : Array[String],
  attribute_query : Array[String],
  has_callback : Bool,
  table_map : @storage.EntityToTableMap?,
) -> AggRelationBinding {
  match table_map {
    Some(tm) if tm.is_relation_or_relation_view(record_name) => {
      let base_rel_name = tm.resolve_base_relation_name(record_name)
      match tm.get_relation(base_rel_name) {
        None => AggRelationBinding::Unbound
        Some(base_rel) => {
          let is_view = tm.get_view(record_name) is Some(_)
          let (source_entity, target_entity) = resolve_relation_logical_endpoints(
            tm, record_name,
          )
          let source_is_view = tm.get_view(source_entity) is Some(_)
          let target_is_view = tm.get_view(target_entity) is Some(_)
          let (
            is_inline_fk,
            inline_fk_owner,
            inline_fk_property,
            inline_fk_cardinality,
          ) = match base_rel.layout {
            @storage.RelationLayout::InlineForeignKey(
              host_entity=fk_owner_phys,
              fk_property~,
              ..
            ) => {
              let eff_owner = if tm.is_synthetic_record(fk_owner_phys) {
                if base_rel.cardinality == @core.Cardinality::OneToMany {
                  target_entity
                } else {
                  source_entity
                }
              } else {
                fk_owner_phys
              }
              (true, eff_owner, fk_property, base_rel.cardinality)
            }
            @storage.RelationLayout::JoinTable(..) =>
              (false, "", "", base_rel.cardinality)
          }
          let (
            needs_source_record,
            needs_target_record,
            link_watched_fields,
            source_watched_fields,
            target_watched_fields,
          ) = classify_unbound_relation_fields(
            tm, source_entity, target_entity, source_is_view, target_is_view, is_inline_fk,
            match_exp, value_fields, attribute_query, has_callback,
          )
          AggRelationBinding::UnboundRelation(
            relation_name=record_name,
            is_view~,
            is_inline_fk~,
            inline_fk_owner~,
            inline_fk_property~,
            inline_fk_cardinality~,
            source_entity~,
            target_entity~,
            needs_source_record~,
            needs_target_record~,
            link_watched_fields~,
            source_watched_fields~,
            target_watched_fields~,
          )
        }
      }
    }
    _ => AggRelationBinding::Unbound
  }
}

///|
fn resolve_agg_relation_path_binding(
  host_entity : String,
  relation_name : String,
  direction : @core.JoinDirection,
  record_name : String,
  match_exp : @core.BoolExp?,
  value_fields : Array[String],
  attribute_query : Array[String],
  has_callback : Bool,
  tm : @storage.EntityToTableMap,
) -> AggRelationBinding? {
  let rel_dir = match direction {
    @core.JoinDirection::FromSource =>
      @storage.RelationDirection::SourceToTarget
    @core.JoinDirection::FromTarget =>
      @storage.RelationDirection::TargetToSource
  }
  match tm.get_relation(relation_name) {
    Some(rel_map) => {
      let (logical_src, logical_tgt) = resolve_relation_logical_endpoints(
        tm, relation_name,
      )
      let ep_target = match direction {
        @core.JoinDirection::FromSource => logical_tgt
        @core.JoinDirection::FromTarget => logical_src
      }
      match rel_map.layout {
        @storage.RelationLayout::InlineForeignKey(
          host_entity=fk_owner,
          fk_property~,
          target_entity=fk_target,
          ..
        ) => {
          let host_owns_fk = match rel_map.cardinality {
            @core.Cardinality::OneToOne | @core.Cardinality::ManyToOne =>
              direction == @core.JoinDirection::FromSource &&
              same_physical_entity(tm, fk_owner, host_entity)
            @core.Cardinality::OneToMany =>
              direction == @core.JoinDirection::FromTarget &&
              same_physical_entity(tm, fk_owner, host_entity)
            @core.Cardinality::ManyToMany => false
          }
          if host_owns_fk {
            let eff_target = choose_logical_entity(
              tm, record_name, ep_target, fk_target,
            )
            let target_is_view = tm.get_view(eff_target) is Some(_)
            Some(
              AggRelationBinding::InlineFkHost(
                host_entity~,
                fk_property~,
                target_entity=eff_target,
                relation_name~,
                target_is_view~,
              ),
            )
          } else {
            let eff_child = choose_logical_entity(
              tm, record_name, ep_target, fk_owner,
            )
            Some(
              AggRelationBinding::InlineFkChild(
                child_entity=eff_child,
                fk_property~,
                relation_name~,
              ),
            )
          }
        }
        @storage.RelationLayout::JoinTable(..) => {
          let is_sym = rel_map.is_symmetric &&
            same_physical_entity(
              tm,
              rel_map.source_entity,
              rel_map.target_entity,
            )
          let eff_target = choose_logical_entity(
            tm, record_name, ep_target, ep_target,
          )
          let target_is_view = tm.get_view(eff_target) is Some(_)
          let (
            needs_target_record,
            prefer_target_fields,
            link_watched_fields,
            target_watched_fields,
          ) = classify_join_table_fields(
            tm, relation_name, rel_dir, eff_target, is_sym, record_name, target_is_view,
            match_exp, value_fields, attribute_query, has_callback,
          )
          Some(
            AggRelationBinding::JoinTableLink(
              relation_name~,
              direction=rel_dir,
              target_entity=eff_target,
              is_symmetric=is_sym,
              needs_target_record~,
              prefer_target_fields~,
              link_watched_fields~,
              target_watched_fields~,
            ),
          )
        }
      }
    }
    None =>
      match tm.get_view(relation_name) {
        Some(rv) if rv.is_relation_view() => {
          let (logical_src, logical_tgt) = resolve_relation_logical_endpoints(
            tm, relation_name,
          )
          let ep_target = match direction {
            @core.JoinDirection::FromSource => logical_tgt
            @core.JoinDirection::FromTarget => logical_src
          }
          let same_ends = match (rv.source_entity, rv.target_entity) {
            (Some(se), Some(te)) => same_physical_entity(tm, se, te)
            _ => false
          }
          let is_sym = rv.is_symmetric && same_ends
          let eff_target = choose_logical_entity(
            tm, record_name, ep_target, ep_target,
          )
          let target_is_view = tm.get_view(eff_target) is Some(_)
          let (
            needs_target_record,
            prefer_target_fields,
            link_watched_fields,
            target_watched_fields,
          ) = classify_join_table_fields(
            tm, relation_name, rel_dir, eff_target, is_sym, record_name, target_is_view,
            match_exp, value_fields, attribute_query, has_callback,
          )
          Some(
            AggRelationBinding::JoinTableLink(
              relation_name~,
              direction=rel_dir,
              target_entity=eff_target,
              is_symmetric=is_sym,
              needs_target_record~,
              prefer_target_fields~,
              link_watched_fields~,
              target_watched_fields~,
            ),
          )
        }
        _ => None
      }
  }
}

///|
fn resolve_agg_binding(
  target : @runtime.ComputationTarget,
  record_name : String,
  property_name : String?,
  match_exp : @core.BoolExp?,
  value_fields : Array[String],
  attribute_query : Array[String],
  has_callback : Bool,
  table_map : @storage.EntityToTableMap?,
  join_key~ : @core.JoinKeySpec? = None,
) -> AggRelationBinding {
  match (target, join_key) {
    (
      @runtime.ComputationTarget::Property(entity=host_entity, ..),
      Some(@core.JoinKeySpec::KeyEquiJoin(pairs~)),
    ) if pairs.length() > 0 => {
      let host_key_fields : Array[String] = []
      let source_key_fields : Array[String] = []
      for p in pairs {
        push_unique_str(host_key_fields, p.host_property)
        push_unique_str(source_key_fields, p.source_property)
      }
      return AggRelationBinding::KeyEquiJoin(
        host_entity~,
        source_entity=record_name,
        pairs=pairs.copy(),
        host_key_fields~,
        source_key_fields~,
      )
    }
    (
      @runtime.ComputationTarget::Property(entity=host_entity, ..),
      Some(@core.JoinKeySpec::RelationPath(relation_name~, direction~)),
    ) =>
      match table_map {
        Some(tm) =>
          match
            resolve_agg_relation_path_binding(
              host_entity, relation_name, direction, record_name, match_exp, value_fields,
              attribute_query, has_callback, tm,
            ) {
            Some(b) => return b
            None => ()
          }
        None => ()
      }
    _ => ()
  }
  match (target, property_name, table_map) {
    (
      @runtime.ComputationTarget::Property(entity=host_entity, ..),
      Some(rel_prop),
      Some(tm),
    ) =>
      match tm.get_relation_endpoint(host_entity, rel_prop) {
        None =>
          resolve_unbound_binding(
            record_name, match_exp, value_fields, attribute_query, has_callback,
            table_map,
          )
        Some(ep) =>
          match tm.get_relation(ep.relation_name) {
            Some(rel_map) =>
              match rel_map.layout {
                @storage.RelationLayout::InlineForeignKey(
                  host_entity=fk_owner,
                  fk_property~,
                  target_entity=fk_target,
                  ..
                ) =>
                  if same_physical_entity(tm, fk_owner, host_entity) &&
                    fk_property == rel_prop {
                    let eff_target = choose_logical_entity(
                      tm,
                      record_name,
                      ep.target_entity,
                      fk_target,
                    )
                    let target_is_view = tm.get_view(eff_target) is Some(_)
                    AggRelationBinding::InlineFkHost(
                      host_entity~,
                      fk_property~,
                      target_entity=eff_target,
                      relation_name=ep.relation_name,
                      target_is_view~,
                    )
                  } else {
                    let eff_child = choose_logical_entity(
                      tm,
                      record_name,
                      ep.target_entity,
                      fk_owner,
                    )
                    AggRelationBinding::InlineFkChild(
                      child_entity=eff_child,
                      fk_property~,
                      relation_name=ep.relation_name,
                    )
                  }
                @storage.RelationLayout::JoinTable(..) => {
                  let is_sym = rel_map.is_symmetric &&
                    same_physical_entity(
                      tm,
                      rel_map.source_entity,
                      rel_map.target_entity,
                    )
                  let eff_target = choose_logical_entity(
                    tm,
                    record_name,
                    ep.target_entity,
                    ep.target_entity,
                  )
                  let target_is_view = tm.get_view(eff_target) is Some(_)
                  let (
                    needs_target_record,
                    prefer_target_fields,
                    link_watched_fields,
                    target_watched_fields,
                  ) = classify_join_table_fields(
                    tm,
                    ep.relation_name,
                    ep.direction,
                    eff_target,
                    is_sym,
                    record_name,
                    target_is_view,
                    match_exp,
                    value_fields,
                    attribute_query,
                    has_callback,
                  )
                  AggRelationBinding::JoinTableLink(
                    relation_name=ep.relation_name,
                    direction=ep.direction,
                    target_entity=eff_target,
                    is_symmetric=is_sym,
                    needs_target_record~,
                    prefer_target_fields~,
                    link_watched_fields~,
                    target_watched_fields~,
                  )
                }
              }
            None =>
              match tm.get_view(ep.relation_name) {
                Some(rv) if rv.is_relation_view() => {
                  let same_ends = match (rv.source_entity, rv.target_entity) {
                    (Some(se), Some(te)) => same_physical_entity(tm, se, te)
                    _ => false
                  }
                  let is_sym = rv.is_symmetric && same_ends
                  let eff_target = choose_logical_entity(
                    tm,
                    record_name,
                    ep.target_entity,
                    ep.target_entity,
                  )
                  let target_is_view = tm.get_view(eff_target) is Some(_)
                  let (
                    needs_target_record,
                    prefer_target_fields,
                    link_watched_fields,
                    target_watched_fields,
                  ) = classify_join_table_fields(
                    tm,
                    ep.relation_name,
                    ep.direction,
                    eff_target,
                    is_sym,
                    record_name,
                    target_is_view,
                    match_exp,
                    value_fields,
                    attribute_query,
                    has_callback,
                  )
                  AggRelationBinding::JoinTableLink(
                    relation_name=ep.relation_name,
                    direction=ep.direction,
                    target_entity=eff_target,
                    is_symmetric=is_sym,
                    needs_target_record~,
                    prefer_target_fields~,
                    link_watched_fields~,
                    target_watched_fields~,
                  )
                }
                _ =>
                  resolve_unbound_binding(
                    record_name, match_exp, value_fields, attribute_query, has_callback,
                    table_map,
                  )
              }
          }
      }
    _ =>
      resolve_unbound_binding(
        record_name, match_exp, value_fields, attribute_query, has_callback, table_map,
      )
  }
}

///|
fn walk_nested_relation_path(
  tm : @storage.EntityToTableMap,
  start_entity : String,
  path : String,
  out : Array[NestedDepRule],
) -> Bool {
  let segs = split_dotted(path)
  if segs.length() < 2 {
    return false
  }
  let mut cur_entity = start_entity
  let mut walked_hops = 0
  for i = 0; i < segs.length() - 1; i = i + 1 {
    match tm.get_relation_endpoint(cur_entity, segs[i]) {
      Some(ep) => {
        match tm.get_relation(ep.relation_name) {
          Some(rel_map) =>
            match rel_map.layout {
              @storage.RelationLayout::JoinTable(..) =>
                push_unique_nested_rule(
                  out,
                  NestedDepRule::RelationRecord(ep.relation_name),
                )
              @storage.RelationLayout::InlineForeignKey(
                host_entity=fk_owner,
                fk_property~,
                ..
              ) => {
                let logical_fk_owner = if same_physical_entity(
                    tm, cur_entity, fk_owner,
                  ) {
                  cur_entity
                } else {
                  ep.target_entity
                }
                push_unique_nested_rule(
                  out,
                  NestedDepRule::EntityField(
                    entity=logical_fk_owner,
                    field=fk_property,
                  ),
                )
                push_unique_nested_rule(
                  out,
                  NestedDepRule::RelationRecord(ep.relation_name),
                )
              }
            }
          None =>
            match tm.get_view(ep.relation_name) {
              Some(rv) if rv.is_relation_view() =>
                push_unique_nested_rule(
                  out,
                  NestedDepRule::RelationRecord(ep.relation_name),
                )
              _ => ()
            }
        }
        // Record lifecycle (`Create`/`Delete`) dependency on every traversed hop target
        // (closes D-C8-01 intermediate FilteredEntity/MergedEntity/Entity hops).
        push_unique_nested_rule(
          out,
          NestedDepRule::EntityLifecycle(ep.target_entity),
        )
        cur_entity = ep.target_entity
        walked_hops = walked_hops + 1
      }
      None => break
    }
  }
  if walked_hops > 0 {
    // Use `segs[walked_hops]` (the actual column on `cur_entity`) rather than
    // `segs[segs.length() - 1]` so relation hops ending in a JSON column path
    // (e.g. `customer.meta.tag`) track the top-level JSON column `meta` (closes N-04(1)).
    let leaf = segs[walked_hops]
    push_unique_nested_rule(
      out,
      NestedDepRule::EntityField(entity=cur_entity, field=leaf),
    )
    true
  } else {
    false
  }
}

///|
/// Single authoritative filter analyzer for all aggregation handles.
/// Returns `(local_filter_keys, filter_is_local, nested_filter_deps)`.
fn analyze_agg_filter(
  binding : AggRelationBinding,
  record_name : String,
  match_exp : @core.BoolExp?,
  table_map : @storage.EntityToTableMap?,
) -> (Array[String], Bool, Array[NestedDepRule]) {
  let locals : Array[String] = []
  let nested : Array[NestedDepRule] = []
  let mut all_local = true
  match match_exp {
    None => ()
    Some(expr) =>
      for key in expr.referenced_keys() {
        let (side, inner) = parse_field_prefix(key)
        match (binding, table_map) {
          (
            AggRelationBinding::UnboundRelation(
              source_entity~,
              target_entity~,
              ..
            ),
            Some(tm),
          ) =>
            if side == "source" {
              if inner.contains(".") &&
                walk_nested_relation_path(tm, source_entity, inner, nested) {
                all_local = false
              }
            } else if side == "target" {
              if inner.contains(".") &&
                walk_nested_relation_path(tm, target_entity, inner, nested) {
                all_local = false
              }
            } else {
              push_unique_str(locals, top_level_segment(inner))
            }
          (
            AggRelationBinding::JoinTableLink(
              target_entity~,
              direction~,
              is_symmetric~,
              ..
            ),
            Some(tm),
          ) =>
            if !inner.contains(".") {
              push_unique_str(locals, inner)
            } else {
              let check_on_target = is_other_endpoint_prefix(
                  side, direction, is_symmetric,
                ) ||
                side == ""
              if check_on_target &&
                walk_nested_relation_path(tm, target_entity, inner, nested) {
                all_local = false
              } else {
                push_unique_str(locals, top_level_segment(inner))
              }
            }
          (_, Some(tm)) =>
            if !inner.contains(".") {
              push_unique_str(locals, inner)
            } else {
              let base = match binding {
                AggRelationBinding::InlineFkChild(child_entity~, ..) =>
                  child_entity
                AggRelationBinding::InlineFkHost(target_entity~, ..) =>
                  target_entity
                AggRelationBinding::KeyEquiJoin(source_entity~, ..) =>
                  source_entity
                _ => record_name
              }
              if walk_nested_relation_path(tm, base, inner, nested) {
                all_local = false
              } else {
                // Local JSON dot path (e.g. `meta.tag` on `base`): watch its top-level column
                // and remain local for O(1) incremental evaluation (closes N-04(2)).
                push_unique_str(locals, top_level_segment(inner))
              }
            }
          (_, None) => {
            push_unique_str(locals, top_level_segment(inner))
            if inner.contains(".") {
              all_local = false
            }
          }
        }
      }
  }
  (locals, all_local, nested)
}

///|
fn nested_deps_trigger_event(
  rules : Array[NestedDepRule],
  event : @storage.RecordMutationEvent,
) -> Bool {
  for rule in rules {
    match rule {
      NestedDepRule::RelationRecord(rel_name) =>
        if event.record_name == rel_name {
          return true
        }
      NestedDepRule::EntityLifecycle(entity) =>
        if event.record_name == entity {
          match event.kind {
            @core.MutationEventKind::Update => ()
            _ => return true
          }
        }
      NestedDepRule::EntityField(entity~, field~) =>
        if event.record_name == entity {
          match event.kind {
            @core.MutationEventKind::Update =>
              if event.changed_keys.length() == 0 ||
                event.changed_keys.contains(field) {
                return true
              }
            _ => return true
          }
        }
    }
  }
  false
}

///|
fn collect_join_link_host_ids(
  rec_opt : @storage.Record?,
  direction : @storage.RelationDirection,
  is_symmetric : Bool,
  out : Array[String],
) -> Unit {
  match rec_opt {
    None => ()
    Some(rec) =>
      if is_symmetric {
        match record_field_id(rec, "source_id") {
          Some(id) => push_unique_str(out, id)
          None => ()
        }
        match record_field_id(rec, "target_id") {
          Some(id) => push_unique_str(out, id)
          None => ()
        }
      } else {
        let field = match direction {
          @storage.RelationDirection::SourceToTarget => "source_id"
          @storage.RelationDirection::TargetToSource => "target_id"
        }
        match record_field_id(rec, field) {
          Some(id) => push_unique_str(out, id)
          None => ()
        }
      }
  }
}

///|
/// Queries all host record IDs for an entity, entity view, relation, or relation view.
async fn find_all_host_ids(
  ctx : @runtime.ComputationContext,
  host_name : String,
) -> Array[String] raise @runtime.RuntimeError {
  let rows = if ctx.storage.table_map.is_relation_or_relation_view(host_name) {
    ctx.find_relations(host_name)
  } else {
    ctx.find_records(host_name, query=@storage.AttributeQuery::Fields(["id"]))
  }
  let ids : Array[String] = []
  for row in rows {
    match row.id() {
      Some(rid) => push_unique_str(ids, rid)
      None => ()
    }
  }
  ids
}

///|
/// Shared `resolve_target_ids` across all aggregation operators (`Count`, `Summation`,
/// `WeightedSummation`, `Average`, `Every`, `Any`), supporting both entity and relation hosts.
async fn resolve_agg_target_ids(
  target_scope : @runtime.ComputationTarget,
  binding : AggRelationBinding,
  nested_filter_deps : Array[NestedDepRule],
  ctx : @runtime.ComputationContext,
  event : @storage.RecordMutationEvent,
) -> Array[String] raise @runtime.RuntimeError {
  let host_entity = match target_scope {
    @runtime.ComputationTarget::Property(entity~, ..) => entity
    _ => return []
  }

  if nested_deps_trigger_event(nested_filter_deps, event) {
    return find_all_host_ids(ctx, host_entity)
  }

  match binding {
    AggRelationBinding::InlineFkChild(fk_property~, ..) => {
      let ids : Array[String] = []
      match event.old_record {
        Some(rec) =>
          match record_field_id(rec, fk_property) {
            Some(hid) => push_unique_str(ids, hid)
            None => ()
          }
        None => ()
      }
      match event.record {
        Some(rec) =>
          match record_field_id(rec, fk_property) {
            Some(hid) => push_unique_str(ids, hid)
            None => ()
          }
        None => ()
      }
      ids
    }
    AggRelationBinding::InlineFkHost(
      host_entity=logical_host,
      fk_property~,
      target_entity~,
      ..
    ) => {
      let ids : Array[String] = []
      if event.record_name == logical_host && event.record_id.length() > 0 {
        push_unique_str(ids, event.record_id)
      }
      if event.record_name == target_entity && event.record_id.length() > 0 {
        let rows = ctx.find_records(
          logical_host,
          match_exp=@storage.MatchExp::Eq(
            fk_property,
            @driver.SqlValue::Text(event.record_id),
          ),
          query=@storage.AttributeQuery::Fields(["id"]),
        )
        for r in rows {
          match r.id() {
            Some(rid) => push_unique_str(ids, rid)
            None => ()
          }
        }
      }
      ids
    }
    AggRelationBinding::JoinTableLink(
      relation_name~,
      direction~,
      target_entity~,
      is_symmetric~,
      ..
    ) =>
      if event.record_name == relation_name {
        let ids : Array[String] = []
        collect_join_link_host_ids(
          event.old_record,
          direction,
          is_symmetric,
          ids,
        )
        collect_join_link_host_ids(event.record, direction, is_symmetric, ids)
        ids
      } else if event.record_name == target_entity &&
        event.record_id.length() > 0 {
        let ids : Array[String] = []
        if is_symmetric {
          let fwd = ctx.find_relations(
            relation_name,
            source_id=Some(event.record_id),
          )
          for l in fwd {
            match record_field_id(l, "target_id") {
              Some(hid) => push_unique_str(ids, hid)
              None => ()
            }
          }
          let rev = ctx.find_relations(
            relation_name,
            target_id=Some(event.record_id),
          )
          for l in rev {
            match record_field_id(l, "source_id") {
              Some(hid) => push_unique_str(ids, hid)
              None => ()
            }
          }
        } else {
          match direction {
            @storage.RelationDirection::SourceToTarget => {
              let links = ctx.find_relations(
                relation_name,
                target_id=Some(event.record_id),
              )
              for l in links {
                match record_field_id(l, "source_id") {
                  Some(hid) => push_unique_str(ids, hid)
                  None => ()
                }
              }
            }
            @storage.RelationDirection::TargetToSource => {
              let links = ctx.find_relations(
                relation_name,
                source_id=Some(event.record_id),
              )
              for l in links {
                match record_field_id(l, "target_id") {
                  Some(hid) => push_unique_str(ids, hid)
                  None => ()
                }
              }
            }
          }
        }
        ids
      } else {
        []
      }
    AggRelationBinding::KeyEquiJoin(
      host_entity=logical_host,
      source_entity~,
      pairs~,
      host_key_fields~,
      source_key_fields~,
    ) => {
      let ids : Array[String] = []
      if event.record_name == logical_host && event.record_id.length() > 0 {
        if event.kind == @core.MutationEventKind::Update {
          let touches_hk = event.changed_keys.length() == 0 ||
            keys_intersect(event.changed_keys, host_key_fields)
          if touches_hk {
            push_unique_str(ids, event.record_id)
          }
        }
      }
      if event.record_name == source_entity {
        let host_is_rel = ctx.storage.table_map.is_relation_or_relation_view(
          logical_host,
        )
        let find_hosts_for_vals = async fn(
          vals : Array[@driver.SqlValue],
        ) -> Unit raise @runtime.RuntimeError {
          if !host_is_rel &&
            pairs.length() == 1 &&
            pairs[0].host_property == "id" {
            match sql_value_to_id_string(vals[0]) {
              Some(hid) => push_unique_str(ids, hid)
              None => ()
            }
            return
          }
          if host_is_rel {
            let rels = ctx.find_relations(logical_host)
            for r in rels {
              let mut ok = true
              for i = 0; i < pairs.length(); i = i + 1 {
                match r.get(pairs[i].host_property) {
                  Some(hv) if sql_join_key_eq(hv, vals[i]) => ()
                  _ => {
                    ok = false
                    break
                  }
                }
              }
              if ok {
                match r.id() {
                  Some(rid) => push_unique_str(ids, rid)
                  None => ()
                }
              }
            }
          } else {
            let pair_host_cols : Array[String] = []
            for p in pairs {
              pair_host_cols.push(p.host_property)
            }
            let m = build_equi_join_match_exp(pair_host_cols, vals)
            let rows = ctx.find_records(
              logical_host,
              match_exp=m,
              query=@storage.AttributeQuery::Fields(["id"]),
            )
            for r in rows {
              match r.id() {
                Some(rid) => push_unique_str(ids, rid)
                None => ()
              }
            }
          }
        }
        let pair_src_cols : Array[String] = []
        for p in pairs {
          pair_src_cols.push(p.source_property)
        }
        let old_vals = match event.old_record {
          Some(rec) => extract_non_null_key_values(rec, pair_src_cols)
          None => None
        }
        let new_vals = match event.record {
          Some(rec) => extract_non_null_key_values(rec, pair_src_cols)
          None => None
        }
        match old_vals {
          Some(ov) => find_hosts_for_vals(ov)
          None => ()
        }
        if !key_value_arrays_equal(old_vals, new_vals) {
          match new_vals {
            Some(nv) => find_hosts_for_vals(nv)
            None => ()
          }
        }
        ignore(source_key_fields)
      }
      ids
    }
    AggRelationBinding::Unbound | AggRelationBinding::UnboundRelation(..) =>
      find_all_host_ids(ctx, host_entity)
  }
}

///|
/// Shared `data_dep_sources` builder for aggregation handles.
fn collect_agg_data_dep_sources(
  target_scope : @runtime.ComputationTarget,
  record_name : String,
  binding : AggRelationBinding,
  local_filter_keys : Array[String],
  local_value_fields : Array[String],
  attribute_query : Array[String],
  nested_filter_deps : Array[NestedDepRule],
  inline_host_needs_target : Bool,
) -> Array[String] {
  let deps : Array[String] = []
  let add_dep = fn(k : String) -> Unit {
    if !agg_is_self_target_key(target_scope, k) {
      push_unique_str(deps, k)
    }
  }
  match binding {
    AggRelationBinding::Unbound => {
      add_dep(record_name)
      for fk in local_filter_keys {
        add_dep(record_name + "." + fk)
      }
      for vf in local_value_fields {
        add_dep(record_name + "." + vf)
      }
      for aq in attribute_query {
        let (_s, inner) = parse_field_prefix(aq)
        add_dep(record_name + "." + top_level_segment(inner))
      }
    }
    AggRelationBinding::UnboundRelation(
      relation_name~,
      is_view~,
      is_inline_fk~,
      inline_fk_owner~,
      inline_fk_property~,
      source_entity~,
      target_entity~,
      needs_source_record~,
      needs_target_record~,
      link_watched_fields~,
      source_watched_fields~,
      target_watched_fields~,
      ..
    ) => {
      add_dep(relation_name)
      for lf in link_watched_fields {
        add_dep(relation_name + "." + lf)
      }
      if is_inline_fk && !is_view && inline_fk_owner.length() > 0 {
        add_dep(inline_fk_owner)
        if inline_fk_property.length() > 0 {
          add_dep(inline_fk_owner + "." + inline_fk_property)
        }
      }
      if needs_source_record && source_entity.length() > 0 {
        add_dep(source_entity)
        for sf in source_watched_fields {
          add_dep(source_entity + "." + sf)
        }
      }
      if needs_target_record && target_entity.length() > 0 {
        add_dep(target_entity)
        for tf in target_watched_fields {
          add_dep(target_entity + "." + tf)
        }
      }
    }
    AggRelationBinding::InlineFkChild(
      child_entity~,
      fk_property~,
      relation_name~,
    ) => {
      add_dep(child_entity)
      add_dep(relation_name)
      add_dep(child_entity + "." + fk_property)
      for fk in local_filter_keys {
        add_dep(child_entity + "." + fk)
      }
      for vf in local_value_fields {
        add_dep(child_entity + "." + vf)
      }
      for aq in attribute_query {
        let (_s, inner) = parse_field_prefix(aq)
        add_dep(child_entity + "." + top_level_segment(inner))
      }
    }
    AggRelationBinding::InlineFkHost(
      host_entity~,
      fk_property~,
      target_entity~,
      relation_name~,
      target_is_view~,
    ) => {
      add_dep(host_entity)
      add_dep(relation_name)
      add_dep(host_entity + "." + fk_property)
      if inline_host_needs_target || target_is_view {
        add_dep(target_entity)
        for fk in local_filter_keys {
          add_dep(target_entity + "." + fk)
        }
        for vf in local_value_fields {
          add_dep(target_entity + "." + vf)
        }
        for aq in attribute_query {
          let (_s, inner) = parse_field_prefix(aq)
          add_dep(target_entity + "." + top_level_segment(inner))
        }
      }
    }
    AggRelationBinding::JoinTableLink(
      relation_name~,
      target_entity~,
      needs_target_record~,
      link_watched_fields~,
      target_watched_fields~,
      ..
    ) => {
      add_dep(relation_name)
      for lf in link_watched_fields {
        add_dep(relation_name + "." + lf)
      }
      if needs_target_record {
        add_dep(target_entity)
        for tf in target_watched_fields {
          add_dep(target_entity + "." + tf)
        }
      }
    }
    AggRelationBinding::KeyEquiJoin(
      host_entity~,
      source_entity~,
      host_key_fields~,
      source_key_fields~,
      ..
    ) => {
      add_dep(source_entity)
      for sk in source_key_fields {
        add_dep(source_entity + "." + sk)
      }
      for fk in local_filter_keys {
        add_dep(source_entity + "." + fk)
      }
      for vf in local_value_fields {
        add_dep(source_entity + "." + vf)
      }
      for aq in attribute_query {
        let (_s, inner) = parse_field_prefix(aq)
        add_dep(source_entity + "." + top_level_segment(inner))
      }
      for hk in host_key_fields {
        if hk != "id" {
          add_dep(host_entity + "." + hk)
        }
      }
    }
  }
  for rule in nested_filter_deps {
    match rule {
      NestedDepRule::RelationRecord(rel_name) => add_dep(rel_name)
      NestedDepRule::EntityLifecycle(entity) => add_dep(entity)
      NestedDepRule::EntityField(entity~, field~) => {
        add_dep(entity)
        add_dep(entity + "." + field)
      }
    }
  }
  deps
}

///|
/// Shared 4D O(1) routing watched-field extractor for aggregation handles.
/// For `KeyEquiJoin`, exposes exact watched fields on both `source_entity` and
/// `host_entity` so updates to unrelated columns are pruned before invoking the handle.
fn collect_agg_watched_fields_for_source(
  binding : AggRelationBinding,
  local_filter_keys : Array[String],
  local_value_fields : Array[String],
  attribute_query : Array[String],
  has_callback : Bool,
  source_record : String,
) -> Array[String] {
  match binding {
    AggRelationBinding::KeyEquiJoin(
      host_entity~,
      source_entity~,
      host_key_fields~,
      source_key_fields~,
      ..
    ) => {
      let callback_unbounded = has_callback && attribute_query.length() == 0
      let is_src = source_record == source_entity
      let is_host = source_record == host_entity
      if !is_src && !is_host {
        return []
      }
      if is_src && callback_unbounded {
        return []
      }
      let out : Array[String] = []
      if is_src {
        for sk in source_key_fields {
          push_unique_str(out, sk)
        }
        for fk in local_filter_keys {
          push_unique_str(out, fk)
        }
        for vf in local_value_fields {
          push_unique_str(out, vf)
        }
        for aq in attribute_query {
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
      }
      out
    }
    _ => []
  }
}

///|
/// Canonical edge identifier matching both physical JoinTable `id` and `ERStorage`
/// inline-FK relation view keys (`source_id->target_id`).
fn canonical_link_id(rec : @storage.Record, fallback_id : String) -> String {
  match rec.id() {
    Some(id) if id.length() > 0 => id
    _ =>
      match
        (record_field_id(rec, "source_id"), record_field_id(rec, "target_id")) {
        (Some(sid), Some(tid)) => sid + "->" + tid
        _ => fallback_id
      }
  }
}

///|
/// Wraps a pure link record with `&.` and `link.` field aliases so explicit link prefixes
/// (including link JSON paths such as `link.meta.tag`) evaluate identically whether or not
/// endpoint records are hydrated.
fn wrap_link_record_prefixes(link : @storage.Record) -> @storage.Record {
  let fields : Map[String, @driver.SqlValue] = Map([])
  link.fields.each(fn(k, v) {
    fields.set(k, v)
    fields.set("&." + k, v)
    fields.set("link." + k, v)
  })
  @storage.Record::new(fields~)
}

///|
/// Builds a synthetic wrapped link record (`source_id`, `target_id`) from a physical
/// `InlineForeignKey` owner entity row when its FK column is non-null.
fn extract_inline_link_record(
  owner_rec : @storage.Record,
  fk_property : String,
  cardinality : @core.Cardinality,
) -> @storage.Record? {
  match (owner_rec.id(), record_field_id(owner_rec, fk_property)) {
    (Some(owner_id), Some(ref_id)) => {
      let (sid, tid) = if cardinality == @core.Cardinality::OneToMany {
        (ref_id, owner_id)
      } else {
        (owner_id, ref_id)
      }
      let fields : Map[String, @driver.SqlValue] = Map([])
      let sv = @driver.SqlValue::Text(sid)
      let tv = @driver.SqlValue::Text(tid)
      fields.set("source_id", sv)
      fields.set("target_id", tv)
      fields.set("&.source_id", sv)
      fields.set("&.target_id", tv)
      fields.set("link.source_id", sv)
      fields.set("link.target_id", tv)
      Some(@storage.Record::new(fields~))
    }
    _ => None
  }
}

///|
/// Merges a relation link record with optional hydrated `source` and `target` endpoint
/// records for unbound (`Global` / `Property(property_name=None)`) relation aggregations.
fn merge_unbound_relation_record(
  link : @storage.Record,
  src_opt : @storage.Record?,
  tgt_opt : @storage.Record?,
) -> @storage.Record {
  let fields : Map[String, @driver.SqlValue] = Map([])
  link.fields.each(fn(k, v) {
    fields.set(k, v)
    fields.set("&." + k, v)
    fields.set("link." + k, v)
  })
  match src_opt {
    Some(src) => src.fields.each(fn(k, v) { fields.set("source." + k, v) })
    None => ()
  }
  match tgt_opt {
    Some(tgt) => tgt.fields.each(fn(k, v) { fields.set("target." + k, v) })
    None => ()
  }
  @storage.Record::new(fields~)
}

///|
/// Merges a join-table link record with its opposite-endpoint record so filters, field
/// extractors, and callbacks can inspect link fields, unprefixed fields, and direction-aware
/// `target.*` / `source.*` / `link.*` / `&.` prefixed fields consistently.
fn merge_link_and_target_record(
  link : @storage.Record,
  other_rec : @storage.Record,
  direction : @storage.RelationDirection,
  is_symmetric : Bool,
  prefer_target : Bool,
) -> @storage.Record {
  let fields : Map[String, @driver.SqlValue] = Map([])
  if prefer_target {
    link.fields.each(fn(k, v) { fields.set(k, v) })
    other_rec.fields.each(fn(k, v) { fields.set(k, v) })
  } else {
    other_rec.fields.each(fn(k, v) { fields.set(k, v) })
    link.fields.each(fn(k, v) { fields.set(k, v) })
  }
  link.fields.each(fn(k, v) {
    fields.set("&." + k, v)
    fields.set("link." + k, v)
  })
  if is_symmetric {
    other_rec.fields.each(fn(k, v) {
      fields.set("target." + k, v)
      fields.set("source." + k, v)
    })
  } else {
    let ep_prefix = other_endpoint_prefix(direction) + "."
    other_rec.fields.each(fn(k, v) { fields.set(ep_prefix + k, v) })
  }
  @storage.Record::new(fields~)
}

///|
/// Extracts a numeric field from a record, supporting `&.`/`link.`/`target.`/`source.`
/// prefixes and normalizing `Null`/missing/non-finite values to `0.0`.
fn extract_numeric_field(rec : @storage.Record, field : String) -> Double {
  match extract_field_from_record(rec, field) {
    Some(v) => return sql_value_to_finite_double(Some(v))
    None => ()
  }
  let (side, inner) = parse_field_prefix(field)
  if side == "link" {
    sql_value_to_finite_double(extract_field_from_record(rec, inner))
  } else {
    0.0
  }
}

///|
fn extract_local_keys_from_fields(
  value_fields : Array[String],
  attribute_query : Array[String],
) -> Array[String] {
  let out : Array[String] = []
  for f in value_fields {
    if f.length() > 0 {
      let (_s, inner) = parse_field_prefix(f)
      push_unique_str(out, top_level_segment(inner))
    }
  }
  for aq in attribute_query {
    if aq.length() > 0 {
      let (_s, inner) = parse_field_prefix(aq)
      push_unique_str(out, top_level_segment(inner))
    }
  }
  out
}

///|
fn link_belongs_to_host(
  rec : @storage.Record,
  hid : String,
  direction : @storage.RelationDirection,
  is_symmetric : Bool,
) -> Bool {
  if is_symmetric {
    record_field_equals_id(rec, "source_id", hid) ||
    record_field_equals_id(rec, "target_id", hid)
  } else {
    match direction {
      @storage.RelationDirection::SourceToTarget =>
        record_field_equals_id(rec, "source_id", hid)
      @storage.RelationDirection::TargetToSource =>
        record_field_equals_id(rec, "target_id", hid)
    }
  }
}

///|
fn link_other_endpoint_id(
  rec : @storage.Record,
  hid : String,
  direction : @storage.RelationDirection,
  is_symmetric : Bool,
) -> String? {
  if is_symmetric {
    let s = record_field_id(rec, "source_id")
    let t = record_field_id(rec, "target_id")
    if s == Some(hid) {
      t
    } else {
      s
    }
  } else {
    match direction {
      @storage.RelationDirection::SourceToTarget =>
        record_field_id(rec, "target_id")
      @storage.RelationDirection::TargetToSource =>
        record_field_id(rec, "source_id")
    }
  }
}

///|
/// Queries all join-table links incident to `hid` (deduplicating symmetric self-loops).
async fn fetch_join_links_for_host(
  ctx : @runtime.ComputationContext,
  relation_name : String,
  direction : @storage.RelationDirection,
  is_symmetric : Bool,
  hid : String,
) -> Array[@storage.Record] raise @runtime.RuntimeError {
  if is_symmetric {
    let fwd = ctx.find_relations(relation_name, source_id=Some(hid))
    let rev = ctx.find_relations(relation_name, target_id=Some(hid))
    let seen_links : Map[String, Bool] = Map([])
    let merged : Array[@storage.Record] = []
    for l in fwd {
      let lid = l.id().unwrap_or("")
      if lid.length() == 0 || !seen_links.contains(lid) {
        if lid.length() > 0 {
          seen_links.set(lid, true)
        }
        merged.push(l)
      }
    }
    for l in rev {
      let lid = l.id().unwrap_or("")
      if lid.length() == 0 || !seen_links.contains(lid) {
        if lid.length() > 0 {
          seen_links.set(lid, true)
        }
        merged.push(l)
      }
    }
    merged
  } else {
    match direction {
      @storage.RelationDirection::SourceToTarget =>
        ctx.find_relations(relation_name, source_id=Some(hid))
      @storage.RelationDirection::TargetToSource =>
        ctx.find_relations(relation_name, target_id=Some(hid))
    }
  }
}

///|
/// Point lookup of join-table edge(s) connecting a single `(hid, other_id)` pair.
async fn fetch_join_links_between(
  ctx : @runtime.ComputationContext,
  relation_name : String,
  direction : @storage.RelationDirection,
  is_symmetric : Bool,
  hid : String,
  other_id : String,
) -> Array[@storage.Record] raise @runtime.RuntimeError {
  if is_symmetric {
    let fwd = ctx.find_relations(
      relation_name,
      source_id=Some(hid),
      target_id=Some(other_id),
    )
    if hid == other_id {
      return fwd
    }
    let rev = ctx.find_relations(
      relation_name,
      source_id=Some(other_id),
      target_id=Some(hid),
    )
    let seen : Map[String, Bool] = Map([])
    let merged : Array[@storage.Record] = []
    for l in fwd {
      let lid = l.id().unwrap_or("")
      if lid.length() == 0 || !seen.contains(lid) {
        if lid.length() > 0 {
          seen.set(lid, true)
        }
        merged.push(l)
      }
    }
    for l in rev {
      let lid = l.id().unwrap_or("")
      if lid.length() == 0 || !seen.contains(lid) {
        if lid.length() > 0 {
          seen.set(lid, true)
        }
        merged.push(l)
      }
    }
    merged
  } else {
    match direction {
      @storage.RelationDirection::SourceToTarget =>
        ctx.find_relations(
          relation_name,
          source_id=Some(hid),
          target_id=Some(other_id),
        )
      @storage.RelationDirection::TargetToSource =>
        ctx.find_relations(
          relation_name,
          source_id=Some(other_id),
          target_id=Some(hid),
        )
    }
  }
}

///|
/// Persists a `SqlValue` into `_RealDictionary_` inside `ctx.tx` (no mutation events emitted).
async fn set_internal_state_in_tx(
  ctx : @runtime.ComputationContext,
  key : String,
  val : @driver.SqlValue,
) -> Unit raise @runtime.RuntimeError {
  ctx.storage.set_global_value_in_tx(ctx.tx, key, val) catch {
    err => raise @runtime.RuntimeError::Storage(err)
  }
}

///|
fn serialize_sum_count_json(sum : Double, count : Int64) -> String {
  let obj : Map[String, Json] = Map([
    ("sum", Json::number(sanitize_double(sum))),
    ("count", Json::number(count.to_double())),
  ])
  Json::object(obj).stringify()
}

///|
fn parse_sum_count_json(raw : String) -> (Double, Int64)? {
  let parsed = @json.parse(raw) catch { _ => return None }
  match parsed {
    Object(map) =>
      match (map.get("sum"), map.get("count")) {
        (Some(Number(s, ..)), Some(Number(c, ..))) =>
          Some((sanitize_double(s), c.to_int64()))
        _ => None
      }
    _ => None
  }
}

///|
/// Unified transactional per-edge state persisted in `_RealDictionary_` under
/// `__axiom_agg_item__:<handle_id>:<host_id>:<link_id>` for ALL cross-entity
/// `JoinTableLink` (`needs_target_record == true`) aggregation operators
/// (`Count`, `Summation`, `WeightedSummation`, `Average`, `Every`, `Any`).
/// Keeping `present`, `matched`, and `value` in a single authoritative state
/// record lets numeric and boolean aggregations share one exact write/read path
/// with zero cross-table DB snapshot stitching drift under single-transaction
/// multi-table updates and atomic rollback.
priv struct AggJoinItemState {
  present : Bool
  matched : Bool
  value : Double
  decimal_value : @core.DecimalValue?
}

///|
fn absent_agg_join_item_state() -> AggJoinItemState {
  { present: false, matched: false, value: 0.0, decimal_value: None, }
}

///|
fn agg_join_item_to_bool_state(state : AggJoinItemState) -> Bool? {
  if !state.present {
    None
  } else {
    Some(state.matched)
  }
}

///|
fn serialize_agg_join_item_json(state : AggJoinItemState) -> String {
  let clean_val = if state.matched { sanitize_double(state.value) } else { 0.0 }
  let obj : Map[String, Json] = Map([
    ("present", Json::boolean(state.present)),
    ("matched", Json::boolean(state.matched)),
    ("value", Json::number(clean_val)),
  ])
  if state.matched {
    match state.decimal_value {
      Some(d) => obj.set("decimal", Json::string(d.to_string()))
      None => ()
    }
  }
  Json::object(obj).stringify()
}

///|
fn parse_agg_join_item_json(raw : String) -> AggJoinItemState? {
  let parsed = @json.parse(raw) catch { _ => return None }
  match parsed {
    Object(map) =>
      match (map.get("present"), map.get("matched"), map.get("value")) {
        (Some(True), Some(True), Some(Number(v, ..))) => {
          let dec_opt : @core.DecimalValue? = match map.get("decimal") {
            Some(String(ds)) =>
              Some(@core.DecimalValue::from_string(ds)) catch {
                _ => None
              }
            _ => None
          }
          Some({
            present: true,
            matched: true,
            value: sanitize_double(v),
            decimal_value: dec_opt,
          })
        }
        (Some(True), Some(False), _) =>
          Some({
            present: true,
            matched: false,
            value: 0.0,
            decimal_value: None,
          })
        (Some(False), _, _) => Some(absent_agg_join_item_state())
        _ => None
      }
    _ => None
  }
}

///|
fn serialize_decimal_sum_count_json(
  sum : @core.DecimalValue,
  count : Int64,
) -> String {
  let obj : Map[String, Json] = Map([
    ("decimal_sum", Json::string(sum.to_string())),
    ("count", Json::number(count.to_double())),
  ])
  Json::object(obj).stringify()
}

///|
fn parse_decimal_sum_count_json(raw : String) -> (@core.DecimalValue, Int64)? {
  let parsed = @json.parse(raw) catch { _ => return None }
  match parsed {
    Object(map) =>
      match (map.get("decimal_sum"), map.get("count")) {
        (Some(String(ds)), Some(Number(c, ..))) => {
          let d = @core.DecimalValue::from_string(ds) catch { _ => return None }
          Some((d, c.to_int64()))
        }
        _ => None
      }
    _ => None
  }
}

///|
async fn read_decimal_sum_count_state(
  ctx : @runtime.ComputationContext,
  key : String,
) -> (@core.DecimalValue, Int64)? raise @runtime.RuntimeError {
  match ctx.get_global_value(key) {
    Some(@driver.SqlValue::Text(raw)) => parse_decimal_sum_count_json(raw)
    _ => None
  }
}

///|
async fn write_decimal_sum_count_state(
  ctx : @runtime.ComputationContext,
  key : String,
  sum : @core.DecimalValue,
  count : Int64,
) -> Unit raise @runtime.RuntimeError {
  let encoded = serialize_decimal_sum_count_json(sum, count)
  set_internal_state_in_tx(ctx, key, @driver.SqlValue::Text(encoded))
}

///|
fn agg_item_state_key(
  handle_id : String,
  host_id : String,
  link_id : String,
) -> String {
  "__axiom_agg_item__:" + handle_id + ":" + host_id + ":" + link_id
}

///|
async fn read_agg_join_item_state(
  ctx : @runtime.ComputationContext,
  handle_id : String,
  host_id : String,
  link_id : String,
) -> AggJoinItemState? raise @runtime.RuntimeError {
  let key = agg_item_state_key(handle_id, host_id, link_id)
  match ctx.get_global_value(key) {
    Some(@driver.SqlValue::Text(raw)) => parse_agg_join_item_json(raw)
    _ => None
  }
}

///|
async fn write_agg_join_item_state(
  ctx : @runtime.ComputationContext,
  handle_id : String,
  host_id : String,
  link_id : String,
  state : AggJoinItemState,
) -> Unit raise @runtime.RuntimeError {
  let key = agg_item_state_key(handle_id, host_id, link_id)
  let encoded = serialize_agg_join_item_json(state)
  set_internal_state_in_tx(ctx, key, @driver.SqlValue::Text(encoded))
}

///|
async fn read_sum_count_state(
  ctx : @runtime.ComputationContext,
  key : String,
) -> (Double, Int64)? raise @runtime.RuntimeError {
  match ctx.get_global_value(key) {
    Some(@driver.SqlValue::Text(raw)) => parse_sum_count_json(raw)
    _ => None
  }
}

///|
async fn write_sum_count_state(
  ctx : @runtime.ComputationContext,
  key : String,
  sum : Double,
  count : Int64,
) -> Unit raise @runtime.RuntimeError {
  let encoded = serialize_sum_count_json(sum, count)
  set_internal_state_in_tx(ctx, key, @driver.SqlValue::Text(encoded))
}

///|
fn collect_bool_exp_atoms(
  exp : @core.BoolExp,
  under_not : Bool,
  out : Array[(@core.MatchAtom, Bool)],
) -> Unit {
  match exp {
    @core.BoolExp::True | @core.BoolExp::False => ()
    @core.BoolExp::Not(inner) => collect_bool_exp_atoms(inner, true, out)
    @core.BoolExp::And(l, r) | @core.BoolExp::Or(l, r) => {
      collect_bool_exp_atoms(l, under_not, out)
      collect_bool_exp_atoms(r, under_not, out)
    }
    @core.BoolExp::Atom(atom) => out.push((atom, under_not))
    @core.BoolExp::HierarchyMatch(..) => ()
  }
}

///|
/// Hydrates a relation chain `hop_segs` ending in `leaf_column` via `AttributeQuery::Tree`
/// (which natively respects `FilteredEntity` / `FilteredRelation` / `Merged*` at every hop)
/// and evaluates `leaf_json_path <op>` with exact SQL 3VL semantics (`DirectOrToOne`
/// LEFT JOIN 3VL when all hops are to-one; 2-valued SQL `EXISTS` when any hop is to-many).
async fn hydrate_relation_path_atom(
  ctx : @runtime.ComputationContext,
  entity_name : String,
  ids : Array[String],
  hop_segs : Array[String],
  leaf_column : String,
  leaf_json_path : String,
  has_to_many : Bool,
  op : @core.MatchOp,
  under_not : Bool,
) -> (Map[String, Bool], Map[String, Bool]?) raise @runtime.RuntimeError {
  let true_set : Map[String, Bool] = Map([])
  let false_set : Map[String, Bool] = Map([])
  if ids.length() == 0 || hop_segs.length() == 0 {
    return (true_set, if under_not { Some(false_set) } else { None })
  }
  let k = hop_segs.length()
  let rq = if k == 1 {
    @storage.RelationQuery::new(hop_segs[0], fields=["id", leaf_column])
  } else {
    let q = @storage.RelationQuery::new(hop_segs[0], fields=["id"])
    let mut parent_idx : Int32 = -1
    for i = 1; i < k; i = i + 1 {
      let flds = if i == k - 1 { ["id", leaf_column] } else { ["id"] }
      let node = @storage.NestedRelationQueryNode::new(hop_segs[i], fields=flds)
      if parent_idx < 0 {
        parent_idx = q.add_child(node)
      } else {
        parent_idx = q.add_nested_child(parent_idx, node) catch {
          err => raise @runtime.RuntimeError::Storage(err)
        }
      }
    }
    q
  }
  let in_vals = ids.map(fn(s) { @driver.SqlValue::Text(s) })
  let hydrated = ctx.find_records(
    entity_name,
    match_exp=@storage.MatchExp::In("id", in_vals),
    query=@storage.AttributeQuery::Tree(fields=["id"], relations=[rq]),
  )
  for r in hydrated {
    let rid = match r.id() {
      Some(id) => id
      None => continue
    }
    let hop0_recs : Array[@storage.RelatedRecord] = match
      r.get_relation(hop_segs[0]) {
      Some(@storage.HydratedRelation::One(Some(rr))) => [rr]
      Some(@storage.HydratedRelation::Many(rrs)) => rrs
      _ => []
    }
    let leaf_maps : Array[Map[String, @driver.SqlValue]] = []
    if k == 1 {
      for rr in hop0_recs {
        leaf_maps.push(rr.fields)
      }
    } else {
      for rr in hop0_recs {
        let mut cur_nodes : Array[@storage.HydratedNode] = match
          rr.nested_links.get(hop_segs[1]) {
          Some(@storage.HydratedNodeLinks::One(Some(idx))) =>
            match rr.get_nested_node(idx) {
              Some(n) => [n]
              None => []
            }
          Some(@storage.HydratedNodeLinks::Many(indices)) => {
            let acc : Array[@storage.HydratedNode] = []
            for idx in indices {
              match rr.get_nested_node(idx) {
                Some(n) => acc.push(n)
                None => ()
              }
            }
            acc
          }
          _ => []
        }
        for i = 2; i < k; i = i + 1 {
          let next_nodes : Array[@storage.HydratedNode] = []
          for cn in cur_nodes {
            match cn.links.get(hop_segs[i]) {
              Some(@storage.HydratedNodeLinks::One(Some(idx))) =>
                match rr.get_nested_node(idx) {
                  Some(n) => next_nodes.push(n)
                  None => ()
                }
              Some(@storage.HydratedNodeLinks::Many(indices)) =>
                for idx in indices {
                  match rr.get_nested_node(idx) {
                    Some(n) => next_nodes.push(n)
                    None => ()
                  }
                }
              _ => ()
            }
          }
          cur_nodes = next_nodes
        }
        for leaf_node in cur_nodes {
          leaf_maps.push(leaf_node.fields)
        }
      }
    }
    if has_to_many {
      let mut any_true = false
      for fm in leaf_maps {
        let leaf_rec = @storage.Record::new(fields=fm)
        if eval_match_op_tri(
            extract_field_from_record(leaf_rec, leaf_json_path),
            op,
          )
          is TriBool::True {
          any_true = true
          break
        }
      }
      if any_true {
        true_set.set(rid, true)
      } else if under_not {
        false_set.set(rid, true)
      }
    } else {
      let tri = if leaf_maps.length() == 0 {
        eval_match_op_tri(None, op)
      } else {
        let leaf_rec = @storage.Record::new(fields=leaf_maps[0])
        eval_match_op_tri(
          extract_field_from_record(leaf_rec, leaf_json_path),
          op,
        )
      }
      match tri {
        TriBool::True => true_set.set(rid, true)
        TriBool::False => if under_not { false_set.set(rid, true) }
        TriBool::Unknown => ()
      }
    }
  }
  (true_set, if under_not { Some(false_set) } else { None })
}

///|
/// Unified per-atom nested relation precomputer shared across `eval_entity_rows`,
/// `JoinTableLink`, and `UnboundRelation`. Handles both SQL-compilable relation-scalar
/// paths (delegating to `@storage.bool_exp_to_match_exp`) and relation-plus-JSON paths
/// (via `hydrate_relation_path_atom`). Returns `None` for direct/local-JSON atoms.
async fn precompute_single_entity_atom(
  ctx : @runtime.ComputationContext,
  entity_name : String,
  ids : Array[String],
  inner_key : String,
  op : @core.MatchOp,
  under_not : Bool,
) -> (Map[String, Bool], Map[String, Bool]?)? raise @runtime.RuntimeError {
  if ids.length() == 0 {
    return None
  }
  let tm = ctx.storage.table_map
  match classify_entity_dotted_path(tm, entity_name, inner_key) {
    EntityPathKind::DirectColumn | EntityPathKind::LocalJsonPath => None
    EntityPathKind::RelationScalar(hop_segs~, leaf_column~, has_to_many~) => {
      let stripped_exp = @core.BoolExp::Atom({ key: inner_key, op, })
      match compile_bool_exp_to_match_exp(stripped_exp) {
        Some(sql_atom) => {
          let in_vals = ids.map(fn(s) { @driver.SqlValue::Text(s) })
          let in_match = @storage.MatchExp::In("id", in_vals)
          let matched_rows = ctx.find_records(
            entity_name,
            match_exp=@storage.MatchExp::And(in_match, sql_atom),
            query=@storage.AttributeQuery::Fields(["id"]),
          )
          let true_set : Map[String, Bool] = Map([])
          for r in matched_rows {
            match r.id() {
              Some(id) => true_set.set(id, true)
              None => ()
            }
          }
          let false_set_opt : Map[String, Bool]? = if under_not {
            let negated_rows = ctx.find_records(
              entity_name,
              match_exp=@storage.MatchExp::And(
                in_match,
                @storage.MatchExp::Not(sql_atom),
              ),
              query=@storage.AttributeQuery::Fields(["id"]),
            )
            let fset : Map[String, Bool] = Map([])
            for r in negated_rows {
              match r.id() {
                Some(id) => fset.set(id, true)
                None => ()
              }
            }
            Some(fset)
          } else {
            None
          }
          Some((true_set, false_set_opt))
        }
        None =>
          Some(
            hydrate_relation_path_atom(
              ctx, entity_name, ids, hop_segs, leaf_column, leaf_column, has_to_many,
              op, under_not,
            ),
          )
      }
    }
    EntityPathKind::RelationJsonPath(
      hop_segs~,
      leaf_column~,
      leaf_json_path~,
      has_to_many~,
    ) =>
      Some(
        hydrate_relation_path_atom(
          ctx, entity_name, ids, hop_segs, leaf_column, leaf_json_path, has_to_many,
          op, under_not,
        ),
      )
  }
}

///|
/// Pre-evaluates all nested relation atoms in `expr` for entity `entity_name` across `ids`.
async fn precompute_entity_atoms(
  ctx : @runtime.ComputationContext,
  entity_name : String,
  ids : Array[String],
  expr : @core.BoolExp,
) -> Array[(Map[String, Bool], Map[String, Bool]?)?] raise @runtime.RuntimeError {
  let atoms : Array[(@core.MatchAtom, Bool)] = []
  collect_bool_exp_atoms(expr, false, atoms)
  let results : Array[(Map[String, Bool], Map[String, Bool]?)?] = []
  for entry in atoms {
    let (atom, under_not) = entry
    results.push(
      precompute_single_entity_atom(
        ctx,
        entity_name,
        ids,
        atom.key,
        atom.op,
        under_not,
      ),
    )
  }
  results
}

///|
/// Pre-evaluates any nested relation-path atoms targeting `target_entity` across `other_ids`
/// (both pure SQL relation paths and relation-plus-JSON paths) indexed in deterministic pre-order.
async fn precompute_join_nested_atoms(
  ctx : @runtime.ComputationContext,
  target_entity : String,
  other_ids : Array[String],
  direction : @storage.RelationDirection,
  is_symmetric : Bool,
  expr : @core.BoolExp,
) -> Array[(Map[String, Bool], Map[String, Bool]?)?] raise @runtime.RuntimeError {
  let atoms : Array[(@core.MatchAtom, Bool)] = []
  collect_bool_exp_atoms(expr, false, atoms)
  let results : Array[(Map[String, Bool], Map[String, Bool]?)?] = []
  for entry in atoms {
    let (atom, under_not) = entry
    let (side, inner) = parse_field_prefix(atom.key)
    let is_target_side = is_other_endpoint_prefix(side, direction, is_symmetric) ||
      side == ""
    if is_target_side && inner.contains(".") {
      results.push(
        precompute_single_entity_atom(
          ctx,
          target_entity,
          other_ids,
          inner,
          atom.op,
          under_not,
        ),
      )
    } else {
      results.push(None)
    }
  }
  results
}

///|
/// Pre-evaluates nested relation-path atoms on `source.*` and `target.*` endpoints
/// for `UnboundRelation`, tagging each entry with its endpoint side (`"source"` / `"target"`).
async fn precompute_unbound_relation_nested_atoms(
  ctx : @runtime.ComputationContext,
  source_entity : String,
  src_ids : Array[String],
  target_entity : String,
  tgt_ids : Array[String],
  expr : @core.BoolExp,
) -> Array[(String, (Map[String, Bool], Map[String, Bool]?))?] raise @runtime.RuntimeError {
  let atoms : Array[(@core.MatchAtom, Bool)] = []
  collect_bool_exp_atoms(expr, false, atoms)
  let results : Array[(String, (Map[String, Bool], Map[String, Bool]?))?] = []
  for entry in atoms {
    let (atom, under_not) = entry
    let (side, inner) = parse_field_prefix(atom.key)
    if side == "source" && inner.contains(".") {
      match
        precompute_single_entity_atom(
          ctx,
          source_entity,
          src_ids,
          inner,
          atom.op,
          under_not,
        ) {
        Some(pair) => results.push(Some(("source", pair)))
        None => results.push(None)
      }
    } else if side == "target" && inner.contains(".") {
      match
        precompute_single_entity_atom(
          ctx,
          target_entity,
          tgt_ids,
          inner,
          atom.op,
          under_not,
        ) {
        Some(pair) => results.push(Some(("target", pair)))
        None => results.push(None)
      }
    } else {
      results.push(None)
    }
  }
  results
}

///|
fn lookup_precomputed_atom_tri(
  sets : (Map[String, Bool], Map[String, Bool]?),
  id : String,
) -> TriBool {
  let (true_set, false_set_opt) = sets
  if true_set.contains(id) {
    TriBool::True
  } else {
    match false_set_opt {
      Some(false_set) =>
        if false_set.contains(id) {
          TriBool::False
        } else {
          TriBool::Unknown
        }
      None => TriBool::False
    }
  }
}

///|
/// Single authoritative `plan_incremental` router for `AggRelationBinding::UnboundRelation`
/// shared across ALL 6 aggregation operators (`Count`, `Summation`, `WeightedSummation`,
/// `Average`, `Every`, `Any`). Evaluates relation-row, physical inline-FK owner, source
/// endpoint, and target endpoint roles independently so shared/self-relation endpoints never
/// drop updates. Keeps pure link-table / pure inline-FK-presence aggregations on strict O(1)
/// `Incremental`, while explicitly returning `IncrementalPlan::FullRecompute` whenever endpoint
/// hydration or nested paths are required (`D-02`, `REQ-01`, `REQ-02`).
fn plan_unbound_relation_incremental(
  relation_name : String,
  is_view : Bool,
  is_inline_fk : Bool,
  inline_fk_owner : String,
  inline_fk_property : String,
  inline_fk_cardinality : @core.Cardinality,
  source_entity : String,
  target_entity : String,
  needs_source_record : Bool,
  needs_target_record : Bool,
  link_watched_fields : Array[String],
  source_watched_fields : Array[String],
  target_watched_fields : Array[String],
  filter_is_local : Bool,
  callback_unbounded_fields : Bool,
  bool_mode_and_pred : (BoolAggMode, ((@storage.Record) -> Bool)?)?,
  trace : ExecutionTrace,
  event : @storage.RecordMutationEvent,
) -> @runtime.IncrementalPlan {
  let record_skip = fn(reason : String) -> @runtime.IncrementalPlan {
    trace.record_skip()
    @runtime.IncrementalPlan::Skip(reason)
  }
  let is_rel_ev = event.record_name == relation_name
  let is_inline_owner_ev = is_inline_fk &&
    !is_view &&
    inline_fk_owner.length() > 0 &&
    event.record_name == inline_fk_owner
  let is_src_ev = needs_source_record &&
    source_entity.length() > 0 &&
    event.record_name == source_entity
  let is_tgt_ev = needs_target_record &&
    target_entity.length() > 0 &&
    event.record_name == target_entity
  if !is_rel_ev && !is_inline_owner_ev && !is_src_ev && !is_tgt_ev {
    return record_skip("unrelated record")
  }

  let rel_relevant = if !is_rel_ev {
    false
  } else {
    match event.kind {
      @core.MutationEventKind::Create
      | @core.MutationEventKind::Delete
      | @core.MutationEventKind::Any => true
      @core.MutationEventKind::Update => {
        let endpoints_changed = match (event.old_record, event.record) {
          (Some(o), Some(n)) =>
            record_field_id(o, "source_id") != record_field_id(n, "source_id") ||
            record_field_id(o, "target_id") != record_field_id(n, "target_id")
          _ => false
        }
        endpoints_changed ||
        callback_unbounded_fields ||
        (
          link_watched_fields.length() > 0 &&
          (
            event.changed_keys.length() == 0 ||
            keys_intersect(event.changed_keys, link_watched_fields)
          )
        )
      }
    }
  }

  let inline_fk_relevant = if !is_inline_owner_ev {
    false
  } else {
    match event.kind {
      @core.MutationEventKind::Create =>
        match event.record {
          Some(r) => record_field_id(r, inline_fk_property) is Some(_)
          None => true
        }
      @core.MutationEventKind::Delete =>
        match event.old_record {
          Some(r) => record_field_id(r, inline_fk_property) is Some(_)
          None => true
        }
      @core.MutationEventKind::Update => {
        let touches_fk = event.changed_keys.length() == 0 ||
          event.changed_keys.contains(inline_fk_property)
        if !touches_fk {
          false
        } else {
          match (event.old_record, event.record) {
            (Some(o), Some(n)) =>
              record_field_id(o, inline_fk_property) !=
              record_field_id(n, inline_fk_property)
            _ => true
          }
        }
      }
      @core.MutationEventKind::Any => true
    }
  }

  let src_relevant = if !is_src_ev {
    false
  } else {
    match event.kind {
      @core.MutationEventKind::Create
      | @core.MutationEventKind::Delete
      | @core.MutationEventKind::Any => true
      @core.MutationEventKind::Update =>
        callback_unbounded_fields ||
        (
          source_watched_fields.length() > 0 &&
          (
            event.changed_keys.length() == 0 ||
            keys_intersect(event.changed_keys, source_watched_fields)
          )
        )
    }
  }

  let tgt_relevant = if !is_tgt_ev {
    false
  } else {
    match event.kind {
      @core.MutationEventKind::Create
      | @core.MutationEventKind::Delete
      | @core.MutationEventKind::Any => true
      @core.MutationEventKind::Update =>
        callback_unbounded_fields ||
        (
          target_watched_fields.length() > 0 &&
          (
            event.changed_keys.length() == 0 ||
            keys_intersect(event.changed_keys, target_watched_fields)
          )
        )
    }
  }

  if !rel_relevant && !inline_fk_relevant && !src_relevant && !tgt_relevant {
    return record_skip("update does not affect unbound relation aggregate")
  }

  if needs_source_record || needs_target_record || !filter_is_local {
    return @runtime.IncrementalPlan::FullRecompute(
      "unbound relation aggregate requires endpoint hydration or nested path",
    )
  }

  if event.kind == @core.MutationEventKind::Any {
    return @runtime.IncrementalPlan::FullRecompute("generic mutation event")
  }

  // Pure link-level or pure physical inline-FK presence aggregation: strict O(1) Incremental!
  if is_inline_fk && !is_view {
    match bool_mode_and_pred {
      None => @runtime.IncrementalPlan::Incremental([inline_fk_property], true)
      Some((_, None)) =>
        @runtime.IncrementalPlan::FullRecompute(
          "unregistered bool aggregate callback",
        )
      Some((mode, Some(pred))) => {
        let eval_owner_bool = fn(rec_opt : @storage.Record?) -> Bool? {
          match rec_opt {
            None => None
            Some(r) =>
              match
                extract_inline_link_record(
                  r, inline_fk_property, inline_fk_cardinality,
                ) {
                Some(lrec) => Some(pred(lrec))
                None => None
              }
          }
        }
        let (old_st, new_st) : (Bool?, Bool?) = match event.kind {
          @core.MutationEventKind::Create =>
            match event.record {
              None =>
                return @runtime.IncrementalPlan::FullRecompute(
                  "missing created inline-fk owner snapshot",
                )
              Some(_) => (None, eval_owner_bool(event.record))
            }
          @core.MutationEventKind::Delete =>
            match event.old_record {
              None =>
                return @runtime.IncrementalPlan::FullRecompute(
                  "missing deleted inline-fk owner snapshot",
                )
              Some(_) => (eval_owner_bool(event.old_record), None)
            }
          @core.MutationEventKind::Update =>
            match (event.old_record, event.record) {
              (Some(_), Some(_)) =>
                (
                  eval_owner_bool(event.old_record),
                  eval_owner_bool(event.record),
                )
              _ =>
                return @runtime.IncrementalPlan::FullRecompute(
                  "missing before/after inline-fk owner snapshots",
                )
            }
          @core.MutationEventKind::Any =>
            return @runtime.IncrementalPlan::FullRecompute(
              "generic mutation event",
            )
        }
        match (old_st, new_st) {
          (None, None) =>
            record_skip("inline relation edge absent before and after")
          (Some(true), Some(true)) | (Some(false), Some(false)) =>
            record_skip("inline relation member predicate unchanged")
          (None, Some(false)) =>
            match mode {
              BoolAggMode::Every(_) =>
                @runtime.IncrementalPlan::Incremental(
                  [inline_fk_property],
                  true,
                )
              BoolAggMode::Any =>
                record_skip("Any: created false inline link cannot flip result")
            }
          (Some(true), Some(false)) =>
            match mode {
              BoolAggMode::Every(_) =>
                @runtime.IncrementalPlan::Incremental(
                  [inline_fk_property],
                  true,
                )
              BoolAggMode::Any =>
                @runtime.IncrementalPlan::FullRecompute(
                  "Any: inline link transitioned true -> false",
                )
            }
          (None, Some(true)) =>
            @runtime.IncrementalPlan::Incremental([inline_fk_property], true)
          (Some(false), Some(true)) =>
            match mode {
              BoolAggMode::Every(_) =>
                @runtime.IncrementalPlan::FullRecompute(
                  "Every: inline link transitioned false -> true",
                )
              BoolAggMode::Any =>
                @runtime.IncrementalPlan::Incremental(
                  [inline_fk_property],
                  true,
                )
            }
          (Some(true), None) =>
            match mode {
              BoolAggMode::Every(not_empty~) =>
                if not_empty {
                  @runtime.IncrementalPlan::FullRecompute(
                    "Every(not_empty): removed true inline link may empty collection",
                  )
                } else {
                  @runtime.IncrementalPlan::Incremental(
                    [inline_fk_property],
                    true,
                  )
                }
              BoolAggMode::Any =>
                @runtime.IncrementalPlan::FullRecompute(
                  "Any: removed true inline link may clear match",
                )
            }
          (Some(false), None) =>
            match mode {
              BoolAggMode::Every(_) =>
                @runtime.IncrementalPlan::FullRecompute(
                  "Every: removed false inline link may restore truth",
                )
              BoolAggMode::Any =>
                record_skip("Any: removed false inline link cannot flip result")
            }
        }
      }
    }
  } else {
    let dep_keys = if event.kind == @core.MutationEventKind::Update {
      link_watched_fields.copy()
    } else {
      []
    }
    match bool_mode_and_pred {
      None => @runtime.IncrementalPlan::Incremental(dep_keys, true)
      Some((_, None)) =>
        @runtime.IncrementalPlan::FullRecompute(
          "unregistered bool aggregate callback",
        )
      Some((mode, Some(pred))) => {
        let wrapped_pred = fn(rec : @storage.Record) -> Bool {
          pred(wrap_link_record_prefixes(rec))
        }
        plan_single_bool_event(mode, dep_keys, wrapped_pred, trace, event)
      }
    }
  }
}

///|
/// Single authoritative `plan_incremental` router for `AggRelationBinding::InlineFkHost`
/// shared across ALL 6 aggregation operators (`Count`, `Summation`, `WeightedSummation`,
/// `Average`, `Every`, `Any`). Evaluates host-FK relevance and target-field relevance
/// independently (never a mutually exclusive `if is_host / else` fork) so self-referencing
/// `InlineFkHost` (`host_entity == target_entity`, including self-loops) handles host FK
/// mutations, target predicate/value mutations, and combined updates consistently across
/// all 6 operators while preserving `REQ-02` short-circuit vs explicit `FullRecompute`.
fn plan_inline_fk_host_incremental(
  host_entity : String,
  fk_property : String,
  target_entity : String,
  target_is_view : Bool,
  inline_host_needs_target : Bool,
  filter_is_local : Bool,
  watched_local : Array[String],
  callback_unbounded_fields : Bool,
  bool_mode_and_pred : (BoolAggMode, ((@storage.Record) -> Bool)?)?,
  trace : ExecutionTrace,
  event : @storage.RecordMutationEvent,
) -> @runtime.IncrementalPlan {
  let record_skip = fn(reason : String) -> @runtime.IncrementalPlan {
    trace.record_skip()
    @runtime.IncrementalPlan::Skip(reason)
  }
  let needs_target = inline_host_needs_target || target_is_view
  let is_host = event.record_name == host_entity
  let is_target = needs_target && event.record_name == target_entity
  if !is_host && !is_target {
    return record_skip("unrelated record")
  }
  if !filter_is_local {
    return @runtime.IncrementalPlan::FullRecompute(
      "inline host aggregate filter references nested relation path",
    )
  }
  let plan_target_only_event = fn() -> @runtime.IncrementalPlan {
    match bool_mode_and_pred {
      Some((mode, Some(pred))) =>
        plan_single_bool_event(mode, [fk_property], pred, trace, event)
      Some((_, None)) =>
        @runtime.IncrementalPlan::FullRecompute(
          "unregistered bool aggregate callback",
        )
      None => @runtime.IncrementalPlan::Incremental([fk_property], true)
    }
  }
  match event.kind {
    @core.MutationEventKind::Any =>
      @runtime.IncrementalPlan::FullRecompute("generic mutation event")
    @core.MutationEventKind::Create | @core.MutationEventKind::Delete =>
      if !is_host && is_target {
        plan_target_only_event()
      } else {
        @runtime.IncrementalPlan::Incremental([fk_property], true)
      }
    @core.MutationEventKind::Update => {
      let touches_host_fk = is_host &&
        (
          event.changed_keys.length() == 0 ||
          event.changed_keys.contains(fk_property)
        )
      let host_fk_actually_changed = if !touches_host_fk {
        false
      } else {
        match (event.old_record, event.record) {
          (Some(o), Some(n)) =>
            record_field_id(o, fk_property) != record_field_id(n, fk_property)
          _ => true
        }
      }
      let touches_target = is_target &&
        (
          callback_unbounded_fields ||
          (
            watched_local.length() > 0 &&
            (
              event.changed_keys.length() == 0 ||
              keys_intersect(event.changed_keys, watched_local)
            )
          )
        )
      if !host_fk_actually_changed && !touches_target {
        record_skip(
          "update does not affect inline host fk, filter, or target value field",
        )
      } else if !host_fk_actually_changed && touches_target {
        plan_target_only_event()
      } else {
        @runtime.IncrementalPlan::Incremental([fk_property], true)
      }
    }
  }
}

///|
/// Single authoritative `plan_incremental` shared across `Count`, `Summation`,
/// `WeightedSummation`, and `Average`.
fn plan_agg_incremental(
  record_name : String,
  binding : AggRelationBinding,
  local_filter_keys : Array[String],
  local_value_fields : Array[String],
  attribute_query : Array[String],
  has_callback : Bool,
  filter_is_local : Bool,
  nested_filter_deps : Array[NestedDepRule],
  inline_host_needs_target : Bool,
  trace : ExecutionTrace,
  event : @storage.RecordMutationEvent,
  needs_last_value~ : Bool = true,
) -> @runtime.IncrementalPlan {
  let record_skip = fn(reason : String) -> @runtime.IncrementalPlan {
    trace.record_skip()
    @runtime.IncrementalPlan::Skip(reason)
  }
  if nested_deps_trigger_event(nested_filter_deps, event) {
    return @runtime.IncrementalPlan::FullRecompute(
      "nested relation filter dependency changed",
    )
  }

  let watched_local : Array[String] = []
  for fk in local_filter_keys {
    push_unique_str(watched_local, fk)
  }
  for vf in local_value_fields {
    push_unique_str(watched_local, vf)
  }
  for aq in attribute_query {
    let (_s, inner) = parse_field_prefix(aq)
    push_unique_str(watched_local, top_level_segment(inner))
  }
  let callback_unbounded_fields = has_callback && attribute_query.length() == 0

  match binding {
    AggRelationBinding::Unbound => {
      if event.record_name != record_name {
        return record_skip("unrelated record")
      }
      if !filter_is_local {
        return match event.kind {
          @core.MutationEventKind::Update if !callback_unbounded_fields &&
            (
              watched_local.length() == 0 ||
              (
                event.changed_keys.length() > 0 &&
                !keys_intersect(event.changed_keys, watched_local)
              )
            ) =>
            record_skip(
              "update does not affect nested aggregate filter or value",
            )
          _ =>
            @runtime.IncrementalPlan::FullRecompute(
              "aggregate filter references nested relation path",
            )
        }
      }
      match event.kind {
        @core.MutationEventKind::Create | @core.MutationEventKind::Delete =>
          @runtime.IncrementalPlan::Incremental([], needs_last_value)
        @core.MutationEventKind::Update =>
          if !callback_unbounded_fields &&
            (
              watched_local.length() == 0 ||
              (
                event.changed_keys.length() > 0 &&
                !keys_intersect(event.changed_keys, watched_local)
              )
            ) {
            record_skip(
              "update does not affect aggregate filter or value field",
            )
          } else {
            @runtime.IncrementalPlan::Incremental(
              watched_local, needs_last_value,
            )
          }
        @core.MutationEventKind::Any =>
          @runtime.IncrementalPlan::FullRecompute("generic mutation event")
      }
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
      link_watched_fields~,
      source_watched_fields~,
      target_watched_fields~,
    ) =>
      match
        plan_unbound_relation_incremental(
          relation_name,
          is_view,
          is_inline_fk,
          inline_fk_owner,
          inline_fk_property,
          inline_fk_cardinality,
          source_entity,
          target_entity,
          needs_source_record,
          needs_target_record,
          link_watched_fields,
          source_watched_fields,
          target_watched_fields,
          filter_is_local,
          callback_unbounded_fields,
          None,
          trace,
          event,
        ) {
        @runtime.IncrementalPlan::Incremental(keys, _) =>
          @runtime.IncrementalPlan::Incremental(keys, needs_last_value)
        other => other
      }
    AggRelationBinding::InlineFkChild(child_entity~, fk_property~, ..) => {
      if event.record_name != child_entity {
        return record_skip("unrelated record")
      }
      if !filter_is_local {
        return match event.kind {
          @core.MutationEventKind::Update if !callback_unbounded_fields &&
            event.changed_keys.length() > 0 &&
            !event.changed_keys.contains(fk_property) &&
            !keys_intersect(event.changed_keys, watched_local) =>
            record_skip(
              "update does not affect relation fk, nested filter, or value field",
            )
          _ =>
            @runtime.IncrementalPlan::FullRecompute(
              "aggregate filter references nested relation path",
            )
        }
      }
      match event.kind {
        @core.MutationEventKind::Create | @core.MutationEventKind::Delete =>
          @runtime.IncrementalPlan::Incremental([fk_property], needs_last_value)
        @core.MutationEventKind::Update => {
          let touches_fk = event.changed_keys.length() == 0 ||
            event.changed_keys.contains(fk_property)
          let touches_val_or_filter = callback_unbounded_fields ||
            (
              watched_local.length() > 0 &&
              (
                event.changed_keys.length() == 0 ||
                keys_intersect(event.changed_keys, watched_local)
              )
            )
          if !touches_fk && !touches_val_or_filter {
            record_skip(
              "update does not affect relation fk, filter, or value field",
            )
          } else {
            @runtime.IncrementalPlan::Incremental(
              [fk_property],
              needs_last_value,
            )
          }
        }
        @core.MutationEventKind::Any =>
          @runtime.IncrementalPlan::FullRecompute("generic mutation event")
      }
    }
    AggRelationBinding::InlineFkHost(
      host_entity~,
      fk_property~,
      target_entity~,
      target_is_view~,
      ..
    ) =>
      plan_inline_fk_host_incremental(
        host_entity,
        fk_property,
        target_entity,
        target_is_view,
        inline_host_needs_target,
        filter_is_local,
        watched_local,
        callback_unbounded_fields,
        None,
        trace,
        event,
      )
    AggRelationBinding::JoinTableLink(
      relation_name~,
      target_entity~,
      needs_target_record~,
      link_watched_fields~,
      target_watched_fields~,
      ..
    ) => {
      let is_rel = event.record_name == relation_name
      let is_target = needs_target_record && event.record_name == target_entity
      if !is_rel && !is_target {
        return record_skip("unrelated record")
      }
      if !filter_is_local {
        match event.kind {
          @core.MutationEventKind::Update if !callback_unbounded_fields &&
            event.changed_keys.length() > 0 => {
            let rel_hit = is_rel &&
              link_watched_fields.length() > 0 &&
              keys_intersect(event.changed_keys, link_watched_fields)
            let tgt_hit = is_target &&
              target_watched_fields.length() > 0 &&
              keys_intersect(event.changed_keys, target_watched_fields)
            if !rel_hit && !tgt_hit {
              return record_skip(
                "update does not affect nested join-table aggregate fields",
              )
            }
          }
          _ => ()
        }
        return @runtime.IncrementalPlan::FullRecompute(
          "join-table aggregate filter references nested relation path",
        )
      }
      if is_rel {
        match event.kind {
          @core.MutationEventKind::Create | @core.MutationEventKind::Delete =>
            @runtime.IncrementalPlan::Incremental([], needs_last_value)
          @core.MutationEventKind::Update => {
            let endpoints_changed = match (event.old_record, event.record) {
              (Some(o), Some(n)) =>
                record_field_id(o, "source_id") !=
                record_field_id(n, "source_id") ||
                record_field_id(o, "target_id") !=
                record_field_id(n, "target_id")
              _ => false
            }
            if endpoints_changed {
              return @runtime.IncrementalPlan::FullRecompute(
                "join-table link endpoints changed",
              )
            }
            let link_relevant = callback_unbounded_fields ||
              (
                link_watched_fields.length() > 0 &&
                (
                  event.changed_keys.length() == 0 ||
                  keys_intersect(event.changed_keys, link_watched_fields)
                )
              )
            if !link_relevant {
              record_skip(
                "join-table link update does not affect aggregate fields",
              )
            } else {
              @runtime.IncrementalPlan::Incremental(
                link_watched_fields.copy(),
                needs_last_value,
              )
            }
          }
          @core.MutationEventKind::Any =>
            @runtime.IncrementalPlan::FullRecompute("generic mutation event")
        }
      } else {
        match event.kind {
          @core.MutationEventKind::Create | @core.MutationEventKind::Delete =>
            @runtime.IncrementalPlan::Incremental([], needs_last_value)
          @core.MutationEventKind::Update => {
            let target_relevant = callback_unbounded_fields ||
              (
                target_watched_fields.length() > 0 &&
                (
                  event.changed_keys.length() == 0 ||
                  keys_intersect(event.changed_keys, target_watched_fields)
                )
              )
            if !target_relevant {
              record_skip(
                "join-table target update does not affect aggregate fields",
              )
            } else {
              @runtime.IncrementalPlan::Incremental(
                target_watched_fields.copy(),
                needs_last_value,
              )
            }
          }
          @core.MutationEventKind::Any =>
            @runtime.IncrementalPlan::FullRecompute("generic mutation event")
        }
      }
    }
    AggRelationBinding::KeyEquiJoin(
      host_entity~,
      source_entity~,
      host_key_fields~,
      source_key_fields~,
      ..
    ) => {
      let is_host = event.record_name == host_entity
      let is_source = event.record_name == source_entity
      if !is_host && !is_source {
        return record_skip("unrelated record")
      }
      if is_host && event.kind == @core.MutationEventKind::Update {
        let touches_hk = event.changed_keys.length() == 0 ||
          keys_intersect(event.changed_keys, host_key_fields)
        let host_key_changed = if !touches_hk {
          false
        } else {
          match (event.old_record, event.record) {
            (Some(o), Some(n)) =>
              equi_join_fields_changed(o, n, host_key_fields)
            _ => true
          }
        }
        if host_key_changed {
          return @runtime.IncrementalPlan::FullRecompute(
            "key equi-join host key changed",
          )
        }
      }
      if !is_source {
        return record_skip("host mutation does not change equi-join key")
      }
      if !filter_is_local {
        return match event.kind {
          @core.MutationEventKind::Update if !callback_unbounded_fields &&
            event.changed_keys.length() > 0 &&
            !keys_intersect(event.changed_keys, source_key_fields) &&
            !keys_intersect(event.changed_keys, watched_local) =>
            record_skip(
              "update does not affect equi-join key, nested filter, or value field",
            )
          _ =>
            @runtime.IncrementalPlan::FullRecompute(
              "key equi-join aggregate filter references nested relation path",
            )
        }
      }
      match event.kind {
        @core.MutationEventKind::Create | @core.MutationEventKind::Delete =>
          @runtime.IncrementalPlan::Incremental(
            source_key_fields.copy(),
            needs_last_value,
          )
        @core.MutationEventKind::Update => {
          let touches_jk = event.changed_keys.length() == 0 ||
            keys_intersect(event.changed_keys, source_key_fields)
          let touches_val_or_filter = callback_unbounded_fields ||
            (
              watched_local.length() > 0 &&
              (
                event.changed_keys.length() == 0 ||
                keys_intersect(event.changed_keys, watched_local)
              )
            )
          if !touches_jk && !touches_val_or_filter {
            record_skip(
              "update does not affect equi-join key, filter, or value field",
            )
          } else {
            @runtime.IncrementalPlan::Incremental(
              source_key_fields.copy(),
              needs_last_value,
            )
          }
        }
        @core.MutationEventKind::Any =>
          @runtime.IncrementalPlan::FullRecompute("generic mutation event")
      }
    }
  }
}

///|
/// Boolean aggregation mode shared between `EveryHandle` and `AnyHandle`.
priv enum BoolAggMode {
  Every(not_empty~ : Bool)
  Any
}

///|
/// Plans a single-entity local mutation event where `event.record` / `event.old_record`
/// directly hold all fields needed to evaluate the local boolean predicate.
fn plan_single_bool_event(
  mode : BoolAggMode,
  dep_keys : Array[String],
  pred : (@storage.Record) -> Bool,
  trace : ExecutionTrace,
  event : @storage.RecordMutationEvent,
) -> @runtime.IncrementalPlan {
  let record_skip = fn(reason : String) -> @runtime.IncrementalPlan {
    trace.record_skip()
    @runtime.IncrementalPlan::Skip(reason)
  }
  match event.kind {
    @core.MutationEventKind::Create =>
      match event.record {
        None =>
          @runtime.IncrementalPlan::FullRecompute(
            "missing created record snapshot",
          )
        Some(rec) => {
          let p = pred(rec)
          match mode {
            BoolAggMode::Every(_) =>
              @runtime.IncrementalPlan::Incremental(dep_keys, true)
            BoolAggMode::Any =>
              if p {
                @runtime.IncrementalPlan::Incremental(dep_keys, true)
              } else {
                record_skip("Any: created false member cannot flip result")
              }
          }
        }
      }
    @core.MutationEventKind::Delete =>
      match event.old_record {
        None =>
          @runtime.IncrementalPlan::FullRecompute(
            "missing deleted record snapshot",
          )
        Some(rec) => {
          let p = pred(rec)
          match mode {
            BoolAggMode::Every(not_empty~) =>
              if !p {
                @runtime.IncrementalPlan::FullRecompute(
                  "Every: deleted false member may restore truth",
                )
              } else if not_empty {
                @runtime.IncrementalPlan::FullRecompute(
                  "Every(not_empty): deleted true member may empty collection",
                )
              } else {
                @runtime.IncrementalPlan::Incremental(dep_keys, true)
              }
            BoolAggMode::Any =>
              if p {
                @runtime.IncrementalPlan::FullRecompute(
                  "Any: deleted true member may clear match",
                )
              } else {
                record_skip("Any: deleted false member cannot flip result")
              }
          }
        }
      }
    @core.MutationEventKind::Update =>
      match (event.old_record, event.record) {
        (Some(old_rec), Some(new_rec)) => {
          let old_p = pred(old_rec)
          let new_p = pred(new_rec)
          match mode {
            BoolAggMode::Every(_) =>
              if old_p && !new_p {
                @runtime.IncrementalPlan::Incremental(dep_keys, true)
              } else if !old_p && new_p {
                @runtime.IncrementalPlan::FullRecompute(
                  "Every: member transitioned false -> true",
                )
              } else {
                record_skip("Every: member predicate unchanged")
              }
            BoolAggMode::Any =>
              if !old_p && new_p {
                @runtime.IncrementalPlan::Incremental(dep_keys, true)
              } else if old_p && !new_p {
                @runtime.IncrementalPlan::FullRecompute(
                  "Any: member transitioned true -> false",
                )
              } else {
                record_skip("Any: member predicate unchanged")
              }
          }
        }
        _ =>
          @runtime.IncrementalPlan::FullRecompute(
            "missing before/after snapshots for update",
          )
      }
    @core.MutationEventKind::Any =>
      @runtime.IncrementalPlan::FullRecompute("generic mutation event")
  }
}

///|
/// Single authoritative `plan_incremental` for boolean aggregations (`Every`, `Any`),
/// co-located with `AggRelationBinding` in `agg_common.mbt` so all relation-binding
/// dispatch remains encapsulated in one authoritative module.
fn plan_bool_agg_incremental(
  mode : BoolAggMode,
  record_name : String,
  binding : AggRelationBinding,
  match_exp : @core.BoolExp?,
  local_filter_keys : Array[String],
  attribute_query : Array[String],
  has_callback : Bool,
  opt_callback : ((@storage.Record) -> Bool)?,
  filter_is_local : Bool,
  nested_filter_deps : Array[NestedDepRule],
  inline_host_needs_target : Bool,
  trace : ExecutionTrace,
  event : @storage.RecordMutationEvent,
) -> @runtime.IncrementalPlan {
  let record_skip = fn(reason : String) -> @runtime.IncrementalPlan {
    trace.record_skip()
    @runtime.IncrementalPlan::Skip(reason)
  }
  if nested_deps_trigger_event(nested_filter_deps, event) {
    return @runtime.IncrementalPlan::FullRecompute(
      "nested relation filter dependency changed",
    )
  }

  let watched_local : Array[String] = []
  for fk in local_filter_keys {
    push_unique_str(watched_local, fk)
  }
  for aq in attribute_query {
    let (_s, inner) = parse_field_prefix(aq)
    push_unique_str(watched_local, top_level_segment(inner))
  }
  let callback_unbounded_fields = has_callback && attribute_query.length() == 0

  let local_pred_opt : ((@storage.Record) -> Bool)? = if !has_callback {
    Some(fn(rec) {
      match match_exp {
        None => true
        Some(expr) => eval_record_bool_exp(expr, rec)
      }
    })
  } else {
    match opt_callback {
      Some(cb) =>
        Some(fn(rec) {
          let ok_exp = match match_exp {
            None => true
            Some(expr) => eval_record_bool_exp(expr, rec)
          }
          ok_exp && cb(rec)
        })
      None => None
    }
  }

  match binding {
    AggRelationBinding::Unbound => {
      if event.record_name != record_name {
        return record_skip("unrelated record")
      }
      if !filter_is_local {
        return match event.kind {
          @core.MutationEventKind::Update if !callback_unbounded_fields &&
            (
              watched_local.length() == 0 ||
              (
                event.changed_keys.length() > 0 &&
                !keys_intersect(event.changed_keys, watched_local)
              )
            ) =>
            record_skip(
              "update does not affect nested bool aggregate predicate",
            )
          _ =>
            @runtime.IncrementalPlan::FullRecompute(
              "bool aggregate predicate references nested relation path",
            )
        }
      }
      if event.kind == @core.MutationEventKind::Update &&
        !callback_unbounded_fields &&
        (
          watched_local.length() == 0 ||
          (
            event.changed_keys.length() > 0 &&
            !keys_intersect(event.changed_keys, watched_local)
          )
        ) {
        return record_skip("update does not affect bool aggregate predicate")
      }
      match local_pred_opt {
        None =>
          @runtime.IncrementalPlan::FullRecompute(
            "unregistered bool aggregate callback",
          )
        Some(pred) => {
          let dep_keys = if event.kind == @core.MutationEventKind::Update {
            watched_local
          } else {
            []
          }
          plan_single_bool_event(mode, dep_keys, pred, trace, event)
        }
      }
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
      link_watched_fields~,
      source_watched_fields~,
      target_watched_fields~,
    ) =>
      plan_unbound_relation_incremental(
        relation_name,
        is_view,
        is_inline_fk,
        inline_fk_owner,
        inline_fk_property,
        inline_fk_cardinality,
        source_entity,
        target_entity,
        needs_source_record,
        needs_target_record,
        link_watched_fields,
        source_watched_fields,
        target_watched_fields,
        filter_is_local,
        callback_unbounded_fields,
        Some((mode, local_pred_opt)),
        trace,
        event,
      )
    AggRelationBinding::InlineFkChild(child_entity~, fk_property~, ..) => {
      if event.record_name != child_entity {
        return record_skip("unrelated record")
      }
      if !filter_is_local {
        return match event.kind {
          @core.MutationEventKind::Update if !callback_unbounded_fields &&
            event.changed_keys.length() > 0 &&
            !event.changed_keys.contains(fk_property) &&
            !keys_intersect(event.changed_keys, watched_local) =>
            record_skip(
              "update does not affect relation fk or nested bool predicate",
            )
          _ =>
            @runtime.IncrementalPlan::FullRecompute(
              "bool aggregate predicate references nested relation path",
            )
        }
      }
      let pred = match local_pred_opt {
        Some(p) => p
        None =>
          return @runtime.IncrementalPlan::FullRecompute(
            "unregistered bool aggregate callback",
          )
      }
      match event.kind {
        @core.MutationEventKind::Create =>
          match event.record {
            None =>
              @runtime.IncrementalPlan::FullRecompute(
                "missing created child snapshot",
              )
            Some(rec) =>
              if record_field_id(rec, fk_property) is None {
                record_skip("created child has null fk")
              } else {
                plan_single_bool_event(mode, [fk_property], pred, trace, event)
              }
          }
        @core.MutationEventKind::Delete =>
          match event.old_record {
            None =>
              @runtime.IncrementalPlan::FullRecompute(
                "missing deleted child snapshot",
              )
            Some(rec) =>
              if record_field_id(rec, fk_property) is None {
                record_skip("deleted child had null fk")
              } else {
                plan_single_bool_event(mode, [fk_property], pred, trace, event)
              }
          }
        @core.MutationEventKind::Update => {
          let touches_fk = event.changed_keys.length() == 0 ||
            event.changed_keys.contains(fk_property)
          let touches_filter = callback_unbounded_fields ||
            (
              watched_local.length() > 0 &&
              (
                event.changed_keys.length() == 0 ||
                keys_intersect(event.changed_keys, watched_local)
              )
            )
          if !touches_fk && !touches_filter {
            return record_skip(
              "update does not affect relation fk or bool aggregate predicate",
            )
          }
          match (event.old_record, event.record) {
            (Some(old_rec), Some(new_rec)) => {
              let old_fk = record_field_id(old_rec, fk_property)
              let new_fk = record_field_id(new_rec, fk_property)
              if old_fk == new_fk {
                if old_fk is None {
                  record_skip("child unattached before and after update")
                } else {
                  plan_single_bool_event(
                    mode,
                    [fk_property],
                    pred,
                    trace,
                    event,
                  )
                }
              } else {
                let old_p = pred(old_rec)
                let new_p = pred(new_rec)
                match mode {
                  BoolAggMode::Every(not_empty~) =>
                    if old_fk is Some(_) && (!old_p || not_empty) {
                      @runtime.IncrementalPlan::FullRecompute(
                        "Every: fk rebind removed false member or may empty not_empty host",
                      )
                    } else {
                      @runtime.IncrementalPlan::Incremental([fk_property], true)
                    }
                  BoolAggMode::Any =>
                    if old_fk is Some(_) && old_p {
                      @runtime.IncrementalPlan::FullRecompute(
                        "Any: fk rebind removed true member from host",
                      )
                    } else if new_fk is Some(_) && new_p {
                      @runtime.IncrementalPlan::Incremental([fk_property], true)
                    } else {
                      record_skip("Any: fk rebind only moved false member")
                    }
                }
              }
            }
            _ =>
              @runtime.IncrementalPlan::FullRecompute(
                "missing before/after child snapshots",
              )
          }
        }
        @core.MutationEventKind::Any =>
          @runtime.IncrementalPlan::FullRecompute("generic mutation event")
      }
    }
    AggRelationBinding::InlineFkHost(
      host_entity~,
      fk_property~,
      target_entity~,
      target_is_view~,
      ..
    ) =>
      plan_inline_fk_host_incremental(
        host_entity,
        fk_property,
        target_entity,
        target_is_view,
        inline_host_needs_target,
        filter_is_local,
        watched_local,
        callback_unbounded_fields,
        Some((mode, local_pred_opt)),
        trace,
        event,
      )
    AggRelationBinding::JoinTableLink(
      relation_name~,
      target_entity~,
      needs_target_record~,
      link_watched_fields~,
      target_watched_fields~,
      ..
    ) => {
      let is_rel = event.record_name == relation_name
      let is_target = needs_target_record && event.record_name == target_entity
      if !is_rel && !is_target {
        return record_skip("unrelated record")
      }
      if !filter_is_local {
        match event.kind {
          @core.MutationEventKind::Update if !callback_unbounded_fields &&
            event.changed_keys.length() > 0 => {
            let rel_hit = is_rel &&
              link_watched_fields.length() > 0 &&
              keys_intersect(event.changed_keys, link_watched_fields)
            let tgt_hit = is_target &&
              target_watched_fields.length() > 0 &&
              keys_intersect(event.changed_keys, target_watched_fields)
            if !rel_hit && !tgt_hit {
              return record_skip(
                "update does not affect nested join-table bool predicate",
              )
            }
          }
          _ => ()
        }
        return @runtime.IncrementalPlan::FullRecompute(
          "join-table bool aggregate predicate references nested relation path",
        )
      }
      if !needs_target_record {
        // Pure link-table predicate: link snapshot contains all fields needed by plan_incremental.
        let pred = match local_pred_opt {
          Some(p) => p
          None =>
            return @runtime.IncrementalPlan::FullRecompute(
              "unregistered bool aggregate callback",
            )
        }
        if event.kind == @core.MutationEventKind::Update {
          let endpoints_changed = match (event.old_record, event.record) {
            (Some(o), Some(n)) =>
              record_field_id(o, "source_id") != record_field_id(n, "source_id") ||
              record_field_id(o, "target_id") != record_field_id(n, "target_id")
            _ => false
          }
          if endpoints_changed {
            return @runtime.IncrementalPlan::FullRecompute(
              "join-table link endpoints changed",
            )
          }
          let link_relevant = callback_unbounded_fields ||
            (
              link_watched_fields.length() > 0 &&
              (
                event.changed_keys.length() == 0 ||
                keys_intersect(event.changed_keys, link_watched_fields)
              )
            )
          if !link_relevant {
            return record_skip(
              "join-table link update does not affect bool predicate",
            )
          }
        }
        let wrapped_pred = fn(rec : @storage.Record) -> Bool {
          pred(wrap_link_record_prefixes(rec))
        }
        plan_single_bool_event(
          mode,
          link_watched_fields.copy(),
          wrapped_pred,
          trace,
          event,
        )
      } else if is_rel {
        match event.kind {
          @core.MutationEventKind::Create | @core.MutationEventKind::Delete =>
            @runtime.IncrementalPlan::Incremental([], true)
          @core.MutationEventKind::Update => {
            let endpoints_changed = match (event.old_record, event.record) {
              (Some(o), Some(n)) =>
                record_field_id(o, "source_id") !=
                record_field_id(n, "source_id") ||
                record_field_id(o, "target_id") !=
                record_field_id(n, "target_id")
              _ => false
            }
            if endpoints_changed {
              return @runtime.IncrementalPlan::FullRecompute(
                "join-table link endpoints changed",
              )
            }
            let link_relevant = callback_unbounded_fields ||
              (
                link_watched_fields.length() > 0 &&
                (
                  event.changed_keys.length() == 0 ||
                  keys_intersect(event.changed_keys, link_watched_fields)
                )
              )
            if !link_relevant {
              record_skip(
                "join-table link update does not affect bool predicate",
              )
            } else {
              @runtime.IncrementalPlan::Incremental(
                link_watched_fields.copy(),
                true,
              )
            }
          }
          @core.MutationEventKind::Any =>
            @runtime.IncrementalPlan::FullRecompute("generic mutation event")
        }
      } else {
        match event.kind {
          @core.MutationEventKind::Create | @core.MutationEventKind::Delete =>
            @runtime.IncrementalPlan::Incremental([], true)
          @core.MutationEventKind::Update => {
            let target_relevant = callback_unbounded_fields ||
              (
                target_watched_fields.length() > 0 &&
                (
                  event.changed_keys.length() == 0 ||
                  keys_intersect(event.changed_keys, target_watched_fields)
                )
              )
            if !target_relevant {
              record_skip(
                "join-table target update does not affect bool predicate",
              )
            } else {
              @runtime.IncrementalPlan::Incremental(
                target_watched_fields.copy(),
                true,
              )
            }
          }
          @core.MutationEventKind::Any =>
            @runtime.IncrementalPlan::FullRecompute("generic mutation event")
        }
      }
    }
    AggRelationBinding::KeyEquiJoin(
      host_entity~,
      source_entity~,
      pairs~,
      host_key_fields~,
      source_key_fields~,
    ) => {
      let is_host = event.record_name == host_entity
      let is_source = event.record_name == source_entity
      if !is_host && !is_source {
        return record_skip("unrelated record")
      }
      if is_host && event.kind == @core.MutationEventKind::Update {
        let touches_hk = event.changed_keys.length() == 0 ||
          keys_intersect(event.changed_keys, host_key_fields)
        let host_key_changed = if !touches_hk {
          false
        } else {
          match (event.old_record, event.record) {
            (Some(o), Some(n)) =>
              equi_join_fields_changed(o, n, host_key_fields)
            _ => true
          }
        }
        if host_key_changed {
          return @runtime.IncrementalPlan::FullRecompute(
            "key equi-join host key changed",
          )
        }
      }
      if !is_source {
        return record_skip("host mutation does not change equi-join key")
      }
      if !filter_is_local {
        return match event.kind {
          @core.MutationEventKind::Update if !callback_unbounded_fields &&
            event.changed_keys.length() > 0 &&
            !keys_intersect(event.changed_keys, source_key_fields) &&
            !keys_intersect(event.changed_keys, watched_local) =>
            record_skip(
              "update does not affect equi-join key or nested bool predicate",
            )
          _ =>
            @runtime.IncrementalPlan::FullRecompute(
              "bool aggregate predicate references nested relation path",
            )
        }
      }
      let pred = match local_pred_opt {
        Some(p) => p
        None =>
          return @runtime.IncrementalPlan::FullRecompute(
            "unregistered bool aggregate callback",
          )
      }
      let pair_src_cols : Array[String] = []
      for p in pairs {
        pair_src_cols.push(p.source_property)
      }
      match event.kind {
        @core.MutationEventKind::Create =>
          match event.record {
            None =>
              @runtime.IncrementalPlan::FullRecompute(
                "missing created source snapshot",
              )
            Some(rec) =>
              if extract_non_null_key_values(rec, pair_src_cols) is None {
                record_skip("created source has null equi-join key")
              } else {
                plan_single_bool_event(
                  mode,
                  source_key_fields.copy(),
                  pred,
                  trace,
                  event,
                )
              }
          }
        @core.MutationEventKind::Delete =>
          match event.old_record {
            None =>
              @runtime.IncrementalPlan::FullRecompute(
                "missing deleted source snapshot",
              )
            Some(rec) =>
              if extract_non_null_key_values(rec, pair_src_cols) is None {
                record_skip("deleted source had null equi-join key")
              } else {
                plan_single_bool_event(
                  mode,
                  source_key_fields.copy(),
                  pred,
                  trace,
                  event,
                )
              }
          }
        @core.MutationEventKind::Update => {
          let touches_jk = event.changed_keys.length() == 0 ||
            keys_intersect(event.changed_keys, source_key_fields)
          let touches_filter = callback_unbounded_fields ||
            (
              watched_local.length() > 0 &&
              (
                event.changed_keys.length() == 0 ||
                keys_intersect(event.changed_keys, watched_local)
              )
            )
          if !touches_jk && !touches_filter {
            return record_skip(
              "update does not affect equi-join key or bool aggregate predicate",
            )
          }
          match (event.old_record, event.record) {
            (Some(old_rec), Some(new_rec)) => {
              let old_vals = extract_non_null_key_values(old_rec, pair_src_cols)
              let new_vals = extract_non_null_key_values(new_rec, pair_src_cols)
              if key_value_arrays_equal(old_vals, new_vals) {
                if old_vals is None {
                  record_skip("source unattached before and after update")
                } else {
                  plan_single_bool_event(
                    mode,
                    source_key_fields.copy(),
                    pred,
                    trace,
                    event,
                  )
                }
              } else {
                let old_p = pred(old_rec)
                let new_p = pred(new_rec)
                match mode {
                  BoolAggMode::Every(not_empty~) =>
                    if old_vals is Some(_) && (!old_p || not_empty) {
                      @runtime.IncrementalPlan::FullRecompute(
                        "Every: equi-join rebind removed false member or may empty not_empty host",
                      )
                    } else {
                      @runtime.IncrementalPlan::Incremental(
                        source_key_fields.copy(),
                        true,
                      )
                    }
                  BoolAggMode::Any =>
                    if old_vals is Some(_) && old_p {
                      @runtime.IncrementalPlan::FullRecompute(
                        "Any: equi-join rebind removed true member from host",
                      )
                    } else if new_vals is Some(_) && new_p {
                      @runtime.IncrementalPlan::Incremental(
                        source_key_fields.copy(),
                        true,
                      )
                    } else {
                      record_skip(
                        "Any: equi-join rebind only moved false member",
                      )
                    }
                }
              }
            }
            _ =>
              @runtime.IncrementalPlan::FullRecompute(
                "missing before/after source snapshots",
              )
          }
        }
        @core.MutationEventKind::Any =>
          @runtime.IncrementalPlan::FullRecompute("generic mutation event")
      }
    }
  }
}

///|
/// Unified full-recompute summary returned by the single authoritative full engine
/// (`compute_agg_full_summary`) for ALL 6 aggregation operators:
/// `Count`, `Summation`, `WeightedSummation`, `Average`, `Every`, and `Any`.
priv struct AggFullSummary {
  sum : Double
  decimal_sum : @core.DecimalValue
  total_count : Int64
  matched_count : Int64
}

///|
/// Single authoritative `compute_full` engine shared across ALL 6 aggregation
/// operators (`Count`, `Summation`, `WeightedSummation`, `Average`, `Every`, `Any`).
/// For `JoinTableLink` with `needs_target_record == true`, persists exact per-edge
/// `AggJoinItemState` (`present`, `matched`, `value`, `decimal_value`) into `_RealDictionary_`
/// inside `ctx.tx` (`__axiom_agg_item__:<handle_id>:<host_id>:<link_id>`).
async fn compute_agg_full_summary(
  handle_id : String,
  record_name : String,
  binding : AggRelationBinding,
  match_exp : @core.BoolExp?,
  filter_is_local : Bool,
  inline_host_needs_target : Bool,
  count_all_members : Bool,
  ctx : @runtime.ComputationContext,
  host_id : String?,
  item_predicate : (@storage.Record) -> Bool,
  eval_value : (@storage.Record) -> Double,
  eval_decimal_opt~ : ((@storage.Record) -> @core.DecimalValue)? = None,
) -> AggFullSummary raise @runtime.RuntimeError {
  let eval_rows = fn(
    rows : Array[@storage.Record],
    in_memory_filter : @core.BoolExp?,
  ) -> AggFullSummary {
    let mut sum = 0.0
    let mut decimal_sum = decimal_zero()
    let mut total_count = 0L
    let mut matched_count = 0L
    for row in rows {
      total_count = total_count + 1L
      let ok_filter = match in_memory_filter {
        None => true
        Some(expr) => eval_record_bool_exp(expr, row)
      }
      if ok_filter && item_predicate(row) {
        match eval_decimal_opt {
          Some(eval_dec) => decimal_sum = decimal_sum.add(eval_dec(row))
          None => sum = sanitize_double(sum + sanitize_double(eval_value(row)))
        }
        matched_count = matched_count + 1L
      }
    }
    { sum, decimal_sum, total_count, matched_count, }
  }

  let eval_entity_rows = async fn(
    entity_name : String,
    scope_match : @storage.MatchExp,
  ) -> AggFullSummary raise @runtime.RuntimeError {
    let tm = ctx.storage.table_map
    let eval_with_precomputed_atoms = async fn(
      all_rows : Array[@storage.Record],
      expr : @core.BoolExp,
    ) -> AggFullSummary raise @runtime.RuntimeError {
      let row_ids : Array[String] = []
      for r in all_rows {
        match r.id() {
          Some(rid) => push_unique_str(row_ids, rid)
          None => ()
        }
      }
      let atom_sets = precompute_entity_atoms(ctx, entity_name, row_ids, expr)
      let mut sum = 0.0
      let mut decimal_sum = decimal_zero()
      let mut total_count = 0L
      let mut matched_count = 0L
      for row in all_rows {
        total_count = total_count + 1L
        let rid = row.id().unwrap_or("")
        let mut idx = 0
        let ok_filter = eval_bool_exp_with_atom_eval(expr, fn(atom) {
          let cur = idx
          idx = idx + 1
          if cur < atom_sets.length() {
            match atom_sets[cur] {
              Some(sets) => return lookup_precomputed_atom_tri(sets, rid)
              None => ()
            }
          }
          eval_match_op_tri(extract_field_from_record(row, atom.key), atom.op)
        })
        if ok_filter && item_predicate(row) {
          match eval_decimal_opt {
            Some(eval_dec) => decimal_sum = decimal_sum.add(eval_dec(row))
            None =>
              sum = sanitize_double(sum + sanitize_double(eval_value(row)))
          }
          matched_count = matched_count + 1L
        }
      }
      { sum, decimal_sum, total_count, matched_count, }
    }
    if !count_all_members {
      match match_exp {
        None =>
          eval_rows(ctx.find_records(entity_name, match_exp=scope_match), None)
        Some(expr) =>
          if bool_exp_all_atoms_sql_compilable(tm, entity_name, expr) {
            match compile_bool_exp_to_match_exp(expr) {
              Some(sql_filter) => {
                let combined = match scope_match {
                  @storage.MatchExp::All => sql_filter
                  _ => @storage.MatchExp::And(scope_match, sql_filter)
                }
                eval_rows(
                  ctx.find_records(entity_name, match_exp=combined),
                  None,
                )
              }
              None =>
                eval_rows(
                  ctx.find_records(entity_name, match_exp=scope_match),
                  Some(expr),
                )
            }
          } else {
            let all_rows = ctx.find_records(entity_name, match_exp=scope_match)
            if all_rows.length() == 0 {
              {
                sum: 0.0,
                decimal_sum: decimal_zero(),
                total_count: 0L,
                matched_count: 0L,
              }
            } else if filter_is_local {
              eval_rows(all_rows, Some(expr))
            } else {
              eval_with_precomputed_atoms(all_rows, expr)
            }
          }
      }
    } else {
      let all_rows = ctx.find_records(entity_name, match_exp=scope_match)
      if all_rows.length() == 0 {
        return {
          sum: 0.0,
          decimal_sum: decimal_zero(),
          total_count: 0L,
          matched_count: 0L,
        }
      }
      match match_exp {
        None => eval_rows(all_rows, None)
        Some(expr) =>
          if filter_is_local {
            eval_rows(all_rows, Some(expr))
          } else if bool_exp_all_atoms_sql_compilable(tm, entity_name, expr) {
            match compile_bool_exp_to_match_exp(expr) {
              Some(sql_filter) => {
                let combined = match scope_match {
                  @storage.MatchExp::All => sql_filter
                  _ => @storage.MatchExp::And(scope_match, sql_filter)
                }
                let matched_rows = ctx.find_records(
                  entity_name,
                  match_exp=combined,
                  query=@storage.AttributeQuery::Fields(["id"]),
                )
                let matched_ids : Map[String, Bool] = Map([])
                for mr in matched_rows {
                  match mr.id() {
                    Some(mid) => matched_ids.set(mid, true)
                    None => ()
                  }
                }
                let mut sum = 0.0
                let mut decimal_sum = decimal_zero()
                let mut total_count = 0L
                let mut matched_count = 0L
                for row in all_rows {
                  total_count = total_count + 1L
                  let ok_exp = match row.id() {
                    Some(rid) => matched_ids.contains(rid)
                    None => false
                  }
                  if ok_exp && item_predicate(row) {
                    match eval_decimal_opt {
                      Some(eval_dec) =>
                        decimal_sum = decimal_sum.add(eval_dec(row))
                      None =>
                        sum = sanitize_double(
                          sum + sanitize_double(eval_value(row)),
                        )
                    }
                    matched_count = matched_count + 1L
                  }
                }
                { sum, decimal_sum, total_count, matched_count, }
              }
              None => eval_rows(all_rows, Some(expr))
            }
          } else {
            eval_with_precomputed_atoms(all_rows, expr)
          }
      }
    }
  }

  let zero_summary : AggFullSummary = {
    sum: 0.0,
    decimal_sum: decimal_zero(),
    total_count: 0L,
    matched_count: 0L,
  }

  match binding {
    AggRelationBinding::Unbound =>
      if ctx.storage.table_map.is_entity_or_entity_view(record_name) {
        eval_entity_rows(record_name, @storage.MatchExp::All)
      } else if ctx.storage.table_map.is_relation_or_relation_view(record_name) {
        let wrapped = ctx
          .find_relations(record_name)
          .map(fn(l) { wrap_link_record_prefixes(l) })
        eval_rows(wrapped, match_exp)
      } else {
        raise @runtime.RuntimeError::ComputationFailed(
          computation=handle_id,
          message="unknown aggregation source record: " + record_name,
        )
      }
    AggRelationBinding::UnboundRelation(
      relation_name~,
      source_entity~,
      target_entity~,
      needs_source_record~,
      needs_target_record~,
      ..
    ) => {
      let links = ctx.find_relations(relation_name)
      if links.length() == 0 {
        return zero_summary
      }
      if !needs_source_record && !needs_target_record && filter_is_local {
        let wrapped = links.map(fn(l) { wrap_link_record_prefixes(l) })
        return eval_rows(wrapped, match_exp)
      }
      let src_ids : Array[String] = []
      let tgt_ids : Array[String] = []
      for l in links {
        if needs_source_record {
          match record_field_id(l, "source_id") {
            Some(sid) => push_unique_str(src_ids, sid)
            None => ()
          }
        }
        if needs_target_record {
          match record_field_id(l, "target_id") {
            Some(tid) => push_unique_str(tgt_ids, tid)
            None => ()
          }
        }
      }
      let sources_by_id : Map[String, @storage.Record] = Map([])
      if needs_source_record && src_ids.length() > 0 {
        let vals = src_ids.map(fn(s) { @driver.SqlValue::Text(s) })
        let rows = ctx.find_records(
          source_entity,
          match_exp=@storage.MatchExp::In("id", vals),
        )
        for r in rows {
          match r.id() {
            Some(id) => sources_by_id.set(id, r)
            None => ()
          }
        }
      }
      let targets_by_id : Map[String, @storage.Record] = Map([])
      if needs_target_record && tgt_ids.length() > 0 {
        let vals = tgt_ids.map(fn(s) { @driver.SqlValue::Text(s) })
        let rows = ctx.find_records(
          target_entity,
          match_exp=@storage.MatchExp::In("id", vals),
        )
        for r in rows {
          match r.id() {
            Some(id) => targets_by_id.set(id, r)
            None => ()
          }
        }
      }
      let mut nested_atom_sets : Array[
        (String, (Map[String, Bool], Map[String, Bool]?))?,
      ] = []
      if !filter_is_local {
        match match_exp {
          Some(expr) =>
            nested_atom_sets = precompute_unbound_relation_nested_atoms(
              ctx, source_entity, src_ids, target_entity, tgt_ids, expr,
            )
          None => ()
        }
      }
      let mut sum = 0.0
      let mut decimal_sum = decimal_zero()
      let mut total_count = 0L
      let mut matched_count = 0L
      for l in links {
        let sid_opt = record_field_id(l, "source_id")
        let tid_opt = record_field_id(l, "target_id")
        let src_rec_opt : @storage.Record? = if needs_source_record {
          match sid_opt {
            Some(sid) =>
              match sources_by_id.get(sid) {
                Some(sr) => Some(sr)
                None => continue
              }
            None => continue
          }
        } else {
          None
        }
        let tgt_rec_opt : @storage.Record? = if needs_target_record {
          match tid_opt {
            Some(tid) =>
              match targets_by_id.get(tid) {
                Some(tr) => Some(tr)
                None => continue
              }
            None => continue
          }
        } else {
          None
        }
        total_count = total_count + 1L
        let merged = merge_unbound_relation_record(l, src_rec_opt, tgt_rec_opt)
        let ok_filter = match match_exp {
          None => true
          Some(expr) =>
            if filter_is_local {
              eval_record_bool_exp(expr, merged)
            } else {
              let sid = sid_opt.unwrap_or("")
              let tid = tid_opt.unwrap_or("")
              let mut idx = 0
              eval_bool_exp_with_atom_eval(expr, fn(atom) {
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
              })
            }
        }
        if ok_filter && item_predicate(merged) {
          match eval_decimal_opt {
            Some(eval_dec) => decimal_sum = decimal_sum.add(eval_dec(merged))
            None =>
              sum = sanitize_double(sum + sanitize_double(eval_value(merged)))
          }
          matched_count = matched_count + 1L
        }
      }
      { sum, decimal_sum, total_count, matched_count, }
    }
    AggRelationBinding::InlineFkChild(child_entity~, fk_property~, ..) =>
      match host_id {
        None => zero_summary
        Some(hid) => {
          let fk_match = @storage.MatchExp::Eq(
            fk_property,
            @driver.SqlValue::Text(hid),
          )
          eval_entity_rows(child_entity, fk_match)
        }
      }
    AggRelationBinding::InlineFkHost(
      host_entity~,
      fk_property~,
      target_entity~,
      target_is_view~,
      ..
    ) =>
      match host_id {
        None => zero_summary
        Some(hid) =>
          match
            ctx.find_one(
              host_entity,
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(hid)),
            ) {
            None => zero_summary
            Some(host_rec) =>
              match record_field_id(host_rec, fk_property) {
                None => zero_summary
                Some(target_id) =>
                  if !inline_host_needs_target && !target_is_view {
                    {
                      sum: 1.0,
                      decimal_sum: @core.DecimalValue::from_int64(1L) catch {
                        _ => decimal_zero()
                      },
                      total_count: 1L,
                      matched_count: 1L,
                    }
                  } else {
                    let id_match = @storage.MatchExp::Eq(
                      "id",
                      @driver.SqlValue::Text(target_id),
                    )
                    eval_entity_rows(target_entity, id_match)
                  }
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
    ) =>
      match host_id {
        None => zero_summary
        Some(hid) => {
          let links = fetch_join_links_for_host(
            ctx, relation_name, direction, is_symmetric, hid,
          )
          if !needs_target_record {
            let wrapped = links.map(fn(l) { wrap_link_record_prefixes(l) })
            eval_rows(wrapped, match_exp)
          } else if links.length() == 0 {
            zero_summary
          } else {
            let other_ids : Array[String] = []
            for l in links {
              match link_other_endpoint_id(l, hid, direction, is_symmetric) {
                Some(oid) => push_unique_str(other_ids, oid)
                None => ()
              }
            }
            let targets_by_id : Map[String, @storage.Record] = Map([])
            let mut nested_atom_sets : Array[
              (Map[String, Bool], Map[String, Bool]?)?,
            ] = []
            if other_ids.length() > 0 {
              let in_vals = other_ids.map(fn(s) { @driver.SqlValue::Text(s) })
              let in_match = @storage.MatchExp::In("id", in_vals)
              // Fetch all linked target rows without pushing link/prefixed predicates onto target SQL.
              let fetched_targets = ctx.find_records(
                target_entity,
                match_exp=in_match,
              )
              for t in fetched_targets {
                match t.id() {
                  Some(tid) => targets_by_id.set(tid, t)
                  None => ()
                }
              }
              if !filter_is_local {
                match match_exp {
                  Some(expr) =>
                    nested_atom_sets = precompute_join_nested_atoms(
                      ctx, target_entity, other_ids, direction, is_symmetric, expr,
                    )
                  None => ()
                }
              }
            }
            let mut sum = 0.0
            let mut decimal_sum = decimal_zero()
            let mut total_count = 0L
            let mut matched_count = 0L
            for l in links {
              let item_state : AggJoinItemState = match
                link_other_endpoint_id(l, hid, direction, is_symmetric) {
                Some(oid) =>
                  match targets_by_id.get(oid) {
                    Some(t_rec) => {
                      let merged = merge_link_and_target_record(
                        l, t_rec, direction, is_symmetric, prefer_target_fields,
                      )
                      let ok_filter = match match_exp {
                        None => true
                        Some(expr) =>
                          if filter_is_local {
                            eval_record_bool_exp(expr, merged)
                          } else {
                            let mut idx = 0
                            eval_bool_exp_with_atom_eval(expr, fn(atom) {
                              let cur = idx
                              idx = idx + 1
                              if cur < nested_atom_sets.length() {
                                match nested_atom_sets[cur] {
                                  Some((true_set, false_set_opt)) =>
                                    if true_set.contains(oid) {
                                      return TriBool::True
                                    } else {
                                      match false_set_opt {
                                        Some(false_set) =>
                                          if false_set.contains(oid) {
                                            return TriBool::False
                                          } else {
                                            return TriBool::Unknown
                                          }
                                        None => return TriBool::False
                                      }
                                    }
                                  None => ()
                                }
                              }
                              eval_match_op_tri(
                                extract_field_from_record(merged, atom.key),
                                atom.op,
                              )
                            })
                          }
                      }
                      if ok_filter && item_predicate(merged) {
                        match eval_decimal_opt {
                          Some(eval_dec) => {
                            let dv = eval_dec(merged)
                            {
                              present: true,
                              matched: true,
                              value: 0.0,
                              decimal_value: Some(dv),
                            }
                          }
                          None =>
                            {
                              present: true,
                              matched: true,
                              value: sanitize_double(eval_value(merged)),
                              decimal_value: None,
                            }
                        }
                      } else {
                        {
                          present: true,
                          matched: false,
                          value: 0.0,
                          decimal_value: None,
                        }
                      }
                    }
                    None => absent_agg_join_item_state()
                  }
                None => absent_agg_join_item_state()
              }
              let lid = canonical_link_id(l, "")
              if lid.length() > 0 {
                write_agg_join_item_state(ctx, handle_id, hid, lid, item_state)
              }
              if item_state.present {
                total_count = total_count + 1L
              }
              if item_state.matched {
                match item_state.decimal_value {
                  Some(dv) => decimal_sum = decimal_sum.add(dv)
                  None => sum = sanitize_double(sum + item_state.value)
                }
                matched_count = matched_count + 1L
              }
            }
            { sum, decimal_sum, total_count, matched_count, }
          }
        }
      }
    AggRelationBinding::KeyEquiJoin(host_entity~, source_entity~, pairs~, ..) =>
      match host_id {
        None => zero_summary
        Some(hid) =>
          if !ctx.storage.table_map.is_relation_or_relation_view(host_entity) &&
            pairs.length() == 1 &&
            pairs[0].host_property == "id" {
            let scope_match = @storage.MatchExp::Eq(
              pairs[0].source_property,
              @driver.SqlValue::Text(hid),
            )
            eval_entity_rows(source_entity, scope_match)
          } else {
            let host_rec_opt = if ctx.storage.table_map.is_relation_or_relation_view(
                host_entity,
              ) {
              ctx.find_relation_by_id(host_entity, hid)
            } else {
              ctx.find_one(
                host_entity,
                @storage.MatchExp::Eq("id", @driver.SqlValue::Text(hid)),
              )
            }
            match host_rec_opt {
              None => zero_summary
              Some(host_rec) => {
                let pair_host_cols : Array[String] = []
                let pair_src_cols : Array[String] = []
                for p in pairs {
                  pair_host_cols.push(p.host_property)
                  pair_src_cols.push(p.source_property)
                }
                match extract_non_null_key_values(host_rec, pair_host_cols) {
                  None => zero_summary
                  Some(host_vals) => {
                    let scope_match = build_equi_join_match_exp(
                      pair_src_cols, host_vals,
                    )
                    eval_entity_rows(source_entity, scope_match)
                  }
                }
              }
            }
          }
      }
  }
}

///|
/// Exact `Decimal` projection of `compute_agg_full_summary` shared across `Summation`,
/// `WeightedSummation`, and `Average` when targeting a `Decimal(precision, scale)` column.
async fn compute_agg_decimal_full(
  handle_id : String,
  record_name : String,
  binding : AggRelationBinding,
  match_exp : @core.BoolExp?,
  filter_is_local : Bool,
  inline_host_needs_target : Bool,
  ctx : @runtime.ComputationContext,
  host_id : String?,
  item_predicate : (@storage.Record) -> Bool,
  eval_decimal : (@storage.Record) -> @core.DecimalValue,
) -> (@core.DecimalValue, Int64) raise @runtime.RuntimeError {
  let summary = compute_agg_full_summary(
    handle_id,
    record_name,
    binding,
    match_exp,
    filter_is_local,
    inline_host_needs_target,
    false,
    ctx,
    host_id,
    item_predicate,
    fn(_rec) { 0.0 },
    eval_decimal_opt=Some(eval_decimal),
  )
  (summary.decimal_sum, summary.matched_count)
}

///|
/// Numeric projection of `compute_agg_full_summary` shared across `Count`,
/// `Summation`, `WeightedSummation`, and `Average`.
async fn compute_agg_full(
  handle_id : String,
  record_name : String,
  binding : AggRelationBinding,
  match_exp : @core.BoolExp?,
  filter_is_local : Bool,
  inline_host_needs_target : Bool,
  ctx : @runtime.ComputationContext,
  host_id : String?,
  item_predicate : (@storage.Record) -> Bool,
  eval_value : (@storage.Record) -> Double,
) -> (Double, Int64) raise @runtime.RuntimeError {
  let summary = compute_agg_full_summary(
    handle_id, record_name, binding, match_exp, filter_is_local, inline_host_needs_target,
    false, ctx, host_id, item_predicate, eval_value,
  )
  (summary.sum, summary.matched_count)
}

///|
/// Unified O(1) incremental step outcome shared across ALL 6 aggregation
/// operators (`Count`, `Summation`, `WeightedSummation`, `Average`, `Every`, `Any`).
priv enum AggIncrementalStep {
  Transitions(Array[(AggJoinItemState, AggJoinItemState)])
  ExactSingle(AggJoinItemState)
  Fallback(String)
}

///|
/// Single authoritative O(1) incremental derivation & per-edge state writer
/// shared across ALL 6 aggregation operators (`Count`, `Summation`,
/// `WeightedSummation`, `Average`, `Every`, `Any`). Never performs a table scan.
/// For cross-entity `JoinTableLink` (`needs_target_record == true`), reads and
/// updates transactional per-edge `AggJoinItemState` in `_RealDictionary_`
/// (`__axiom_agg_item__`) so single-transaction multi-table mutations never suffer
/// cross-table snapshot-stitching drift.
async fn compute_agg_incremental_step(
  handle_id : String,
  binding : AggRelationBinding,
  match_exp : @core.BoolExp?,
  inline_host_needs_target : Bool,
  ctx : @runtime.ComputationContext,
  event : @storage.RecordMutationEvent,
  host_id : String?,
  item_predicate : (@storage.Record) -> Bool,
  eval_value : (@storage.Record) -> Double,
  eval_decimal_opt~ : ((@storage.Record) -> @core.DecimalValue)? = None,
  locked_host_rec~ : @storage.Record? = None,
) -> AggIncrementalStep raise @runtime.RuntimeError {
  let matches_local = fn(rec : @storage.Record) -> Bool {
    let ok_filter = match match_exp {
      None => true
      Some(expr) => eval_record_bool_exp(expr, rec)
    }
    ok_filter && item_predicate(rec)
  }
  let eval_present = fn(rec : @storage.Record) -> AggJoinItemState {
    if matches_local(rec) {
      match eval_decimal_opt {
        Some(eval_dec) =>
          {
            present: true,
            matched: true,
            value: 0.0,
            decimal_value: Some(eval_dec(rec)),
          }
        None =>
          {
            present: true,
            matched: true,
            value: sanitize_double(eval_value(rec)),
            decimal_value: None,
          }
      }
    } else {
      { present: true, matched: false, value: 0.0, decimal_value: None, }
    }
  }
  let absent = absent_agg_join_item_state()

  match binding {
    AggRelationBinding::Unbound =>
      match event.kind {
        @core.MutationEventKind::Create =>
          match event.record {
            Some(rec) =>
              AggIncrementalStep::Transitions([(absent, eval_present(rec))])
            None =>
              if match_exp is None && !inline_host_needs_target {
                AggIncrementalStep::Transitions([
                  (
                    absent,
                    {
                      present: true,
                      matched: true,
                      value: 1.0,
                      decimal_value: None,
                    },
                  ),
                ])
              } else {
                AggIncrementalStep::Fallback("missing created record snapshot")
              }
          }
        @core.MutationEventKind::Delete =>
          match event.old_record {
            Some(rec) =>
              AggIncrementalStep::Transitions([(eval_present(rec), absent)])
            None =>
              if match_exp is None && !inline_host_needs_target {
                AggIncrementalStep::Transitions([
                  (
                    {
                      present: true,
                      matched: true,
                      value: 1.0,
                      decimal_value: None,
                    },
                    absent,
                  ),
                ])
              } else {
                AggIncrementalStep::Fallback("missing deleted record snapshot")
              }
          }
        @core.MutationEventKind::Update =>
          match (event.old_record, event.record) {
            (Some(old_rec), Some(new_rec)) =>
              AggIncrementalStep::Transitions([
                (eval_present(old_rec), eval_present(new_rec)),
              ])
            _ =>
              AggIncrementalStep::Fallback(
                "missing before/after snapshots for update",
              )
          }
        @core.MutationEventKind::Any =>
          AggIncrementalStep::Fallback("generic mutation event")
      }
    AggRelationBinding::UnboundRelation(
      is_view~,
      is_inline_fk~,
      inline_fk_property~,
      inline_fk_cardinality~,
      needs_source_record~,
      needs_target_record~,
      ..
    ) => {
      if needs_source_record || needs_target_record {
        return AggIncrementalStep::Fallback(
          "unbound relation requires endpoint hydration",
        )
      }
      if is_inline_fk && !is_view {
        let eval_owner_link = fn(rec : @storage.Record) -> AggJoinItemState {
          match
            extract_inline_link_record(
              rec, inline_fk_property, inline_fk_cardinality,
            ) {
            Some(lrec) => eval_present(lrec)
            None => absent
          }
        }
        match event.kind {
          @core.MutationEventKind::Create =>
            match event.record {
              Some(rec) =>
                AggIncrementalStep::Transitions([(absent, eval_owner_link(rec))])
              None =>
                AggIncrementalStep::Fallback(
                  "missing created inline-fk owner snapshot",
                )
            }
          @core.MutationEventKind::Delete =>
            match event.old_record {
              Some(rec) =>
                AggIncrementalStep::Transitions([(eval_owner_link(rec), absent)])
              None =>
                AggIncrementalStep::Fallback(
                  "missing deleted inline-fk owner snapshot",
                )
            }
          @core.MutationEventKind::Update =>
            match (event.old_record, event.record) {
              (Some(old_rec), Some(new_rec)) =>
                AggIncrementalStep::Transitions([
                  (eval_owner_link(old_rec), eval_owner_link(new_rec)),
                ])
              _ =>
                AggIncrementalStep::Fallback(
                  "missing before/after inline-fk owner snapshots",
                )
            }
          @core.MutationEventKind::Any =>
            AggIncrementalStep::Fallback("generic mutation event")
        }
      } else {
        match event.kind {
          @core.MutationEventKind::Create =>
            match event.record {
              Some(rec) =>
                AggIncrementalStep::Transitions([
                  (absent, eval_present(wrap_link_record_prefixes(rec))),
                ])
              None =>
                AggIncrementalStep::Fallback(
                  "missing created unbound relation link snapshot",
                )
            }
          @core.MutationEventKind::Delete =>
            match event.old_record {
              Some(rec) =>
                AggIncrementalStep::Transitions([
                  (eval_present(wrap_link_record_prefixes(rec)), absent),
                ])
              None =>
                AggIncrementalStep::Fallback(
                  "missing deleted unbound relation link snapshot",
                )
            }
          @core.MutationEventKind::Update =>
            match (event.old_record, event.record) {
              (Some(old_rec), Some(new_rec)) =>
                AggIncrementalStep::Transitions([
                  (
                    eval_present(wrap_link_record_prefixes(old_rec)),
                    eval_present(wrap_link_record_prefixes(new_rec)),
                  ),
                ])
              _ =>
                AggIncrementalStep::Fallback(
                  "missing before/after unbound relation link snapshots",
                )
            }
          @core.MutationEventKind::Any =>
            AggIncrementalStep::Fallback("generic mutation event")
        }
      }
    }
    AggRelationBinding::InlineFkChild(fk_property~, ..) => {
      let hid = match host_id {
        Some(h) => h
        None =>
          return AggIncrementalStep::Fallback(
            "missing host_id for InlineFkChild",
          )
      }
      let eval_for_host = fn(rec : @storage.Record) -> AggJoinItemState {
        if record_field_equals_id(rec, fk_property, hid) {
          eval_present(rec)
        } else {
          absent
        }
      }
      match event.kind {
        @core.MutationEventKind::Create =>
          match event.record {
            Some(rec) =>
              AggIncrementalStep::Transitions([(absent, eval_for_host(rec))])
            None =>
              AggIncrementalStep::Fallback("missing created child snapshot")
          }
        @core.MutationEventKind::Delete =>
          match event.old_record {
            Some(rec) =>
              AggIncrementalStep::Transitions([(eval_for_host(rec), absent)])
            None =>
              AggIncrementalStep::Fallback("missing deleted child snapshot")
          }
        @core.MutationEventKind::Update =>
          match (event.old_record, event.record) {
            (Some(old_rec), Some(new_rec)) =>
              AggIncrementalStep::Transitions([
                (eval_for_host(old_rec), eval_for_host(new_rec)),
              ])
            _ =>
              AggIncrementalStep::Fallback(
                "missing before/after child snapshots",
              )
          }
        @core.MutationEventKind::Any =>
          AggIncrementalStep::Fallback("generic mutation event")
      }
    }
    AggRelationBinding::InlineFkHost(
      host_entity~,
      fk_property~,
      target_entity~,
      target_is_view~,
      ..
    ) => {
      if !inline_host_needs_target && !target_is_view {
        // Pure zero-query FK presence check (unfiltered non-view Count/Every/Any on InlineFkHost).
        // Under self-referencing InlineFkHost (`host_entity == target_entity`), only apply the
        // event snapshot to its own host record (never falsely attribute a manager's FK change
        // to its reports).
        match host_id {
          Some(hid) if event.record_id.length() > 0 && hid != event.record_id =>
            return AggIncrementalStep::Transitions([])
          _ => ()
        }
        let has_fk = fn(rec : @storage.Record) -> AggJoinItemState {
          if record_field_id(rec, fk_property) is Some(_) {
            { present: true, matched: true, value: 1.0, decimal_value: None, }
          } else {
            absent
          }
        }
        return match event.kind {
          @core.MutationEventKind::Create =>
            match event.record {
              Some(r) => AggIncrementalStep::Transitions([(absent, has_fk(r))])
              None =>
                AggIncrementalStep::Fallback("missing created host snapshot")
            }
          @core.MutationEventKind::Delete =>
            match event.old_record {
              Some(r) => AggIncrementalStep::Transitions([(has_fk(r), absent)])
              None =>
                AggIncrementalStep::Fallback("missing deleted host snapshot")
            }
          @core.MutationEventKind::Update =>
            match (event.old_record, event.record) {
              (Some(o), Some(n)) =>
                AggIncrementalStep::Transitions([(has_fk(o), has_fk(n))])
              _ =>
                AggIncrementalStep::Fallback(
                  "missing before/after host snapshots",
                )
            }
          @core.MutationEventKind::Any =>
            AggIncrementalStep::Fallback("generic mutation event")
        }
      }
      let hid = match host_id {
        Some(h) => h
        None =>
          return AggIncrementalStep::Fallback(
            "missing host_id for InlineFkHost",
          )
      }
      // Single authoritative InlineFkHost resolver shared across ALL 6 aggregation operators:
      // at most ONE related target exists per host, resolved via 1-2 O(1) PK lookups (works
      // uniformly for both cross-entity and self-referencing InlineFkHost including self-loops).
      let host_rec_opt = if event.record_name == host_entity &&
        event.record_id == hid {
        match event.kind {
          @core.MutationEventKind::Delete => None
          _ =>
            match event.record {
              Some(r) => Some(r)
              None =>
                ctx.find_one(
                  host_entity,
                  @storage.MatchExp::Eq("id", @driver.SqlValue::Text(hid)),
                )
            }
        }
      } else {
        ctx.find_one(
          host_entity,
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(hid)),
        )
      }
      match host_rec_opt {
        None => AggIncrementalStep::ExactSingle(absent)
        Some(host_rec) =>
          match record_field_id(host_rec, fk_property) {
            None => AggIncrementalStep::ExactSingle(absent)
            Some(tid) => {
              let target_rec_opt = if event.record_name == target_entity &&
                event.record_id == tid {
                match event.kind {
                  @core.MutationEventKind::Delete => None
                  _ =>
                    match event.record {
                      Some(r) => Some(r)
                      None =>
                        ctx.find_one(
                          target_entity,
                          @storage.MatchExp::Eq(
                            "id",
                            @driver.SqlValue::Text(tid),
                          ),
                        )
                    }
                }
              } else {
                ctx.find_one(
                  target_entity,
                  @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tid)),
                )
              }
              match target_rec_opt {
                Some(t_rec) =>
                  AggIncrementalStep::ExactSingle(eval_present(t_rec))
                None => AggIncrementalStep::ExactSingle(absent)
              }
            }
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
        Some(h) => h
        None =>
          return AggIncrementalStep::Fallback(
            "missing host_id for JoinTableLink",
          )
      }
      if !needs_target_record {
        // Pure zero-DB-query link snapshot evaluation.
        let eval_link = fn(rec : @storage.Record) -> AggJoinItemState {
          if link_belongs_to_host(rec, hid, direction, is_symmetric) {
            eval_present(wrap_link_record_prefixes(rec))
          } else {
            absent
          }
        }
        match event.kind {
          @core.MutationEventKind::Create =>
            match event.record {
              Some(rec) =>
                AggIncrementalStep::Transitions([(absent, eval_link(rec))])
              None =>
                AggIncrementalStep::Fallback("missing created link snapshot")
            }
          @core.MutationEventKind::Delete =>
            match event.old_record {
              Some(rec) =>
                AggIncrementalStep::Transitions([(eval_link(rec), absent)])
              None =>
                AggIncrementalStep::Fallback("missing deleted link snapshot")
            }
          @core.MutationEventKind::Update =>
            match (event.old_record, event.record) {
              (Some(old_rec), Some(new_rec)) =>
                AggIncrementalStep::Transitions([
                  (eval_link(old_rec), eval_link(new_rec)),
                ])
              _ =>
                AggIncrementalStep::Fallback(
                  "missing before/after link snapshots",
                )
            }
          @core.MutationEventKind::Any =>
            AggIncrementalStep::Fallback("generic mutation event")
        }
      } else if event.record_name == relation_name {
        // Cross-entity JoinTableLink: O(1) persisted per-edge item state + single-row target PK lookup.
        let link_id = if event.record_id.length() > 0 {
          event.record_id
        } else {
          match event.record {
            Some(r) => canonical_link_id(r, "")
            None =>
              match event.old_record {
                Some(r) => canonical_link_id(r, "")
                None => ""
              }
          }
        }
        if link_id.length() == 0 {
          return AggIncrementalStep::Fallback(
            "missing link_id for cross-entity join incremental update",
          )
        }
        let old_state = match
          read_agg_join_item_state(ctx, handle_id, hid, link_id) {
          Some(prev) => prev
          None =>
            if event.kind == @core.MutationEventKind::Create {
              absent
            } else {
              return AggIncrementalStep::Fallback(
                "missing persisted join-item state",
              )
            }
        }
        let new_state : AggJoinItemState = match event.kind {
          @core.MutationEventKind::Delete => absent
          @core.MutationEventKind::Create | @core.MutationEventKind::Update =>
            match event.record {
              Some(link_rec) =>
                if !link_belongs_to_host(link_rec, hid, direction, is_symmetric) {
                  absent
                } else {
                  match
                    link_other_endpoint_id(
                      link_rec, hid, direction, is_symmetric,
                    ) {
                    Some(oid) =>
                      match
                        ctx.find_one(
                          target_entity,
                          @storage.MatchExp::Eq(
                            "id",
                            @driver.SqlValue::Text(oid),
                          ),
                        ) {
                        Some(t_rec) => {
                          let merged = merge_link_and_target_record(
                            link_rec, t_rec, direction, is_symmetric, prefer_target_fields,
                          )
                          eval_present(merged)
                        }
                        None => absent
                      }
                    None => absent
                  }
                }
              None =>
                return AggIncrementalStep::Fallback("missing link snapshot")
            }
          @core.MutationEventKind::Any =>
            return AggIncrementalStep::Fallback("generic mutation event")
        }
        write_agg_join_item_state(ctx, handle_id, hid, link_id, new_state)
        AggIncrementalStep::Transitions([(old_state, new_state)])
      } else if event.record_name == target_entity &&
        event.record_id.length() > 0 {
        // Target entity mutated: O(1) single-edge lookup between (hid, target_id) + persisted per-edge state.
        let edges = fetch_join_links_between(
          ctx,
          relation_name,
          direction,
          is_symmetric,
          hid,
          event.record_id,
        )
        let target_rec_opt = match event.kind {
          @core.MutationEventKind::Delete => None
          _ =>
            match event.record {
              Some(r) => Some(r)
              None =>
                ctx.find_one(
                  target_entity,
                  @storage.MatchExp::Eq(
                    "id",
                    @driver.SqlValue::Text(event.record_id),
                  ),
                )
            }
        }
        let transitions : Array[(AggJoinItemState, AggJoinItemState)] = []
        for edge in edges {
          let lid = canonical_link_id(edge, "")
          if lid.length() == 0 {
            return AggIncrementalStep::Fallback(
              "missing edge id during target incremental update",
            )
          }
          let old_state = match
            read_agg_join_item_state(ctx, handle_id, hid, lid) {
            Some(prev) => prev
            None =>
              if event.kind == @core.MutationEventKind::Create {
                absent
              } else {
                return AggIncrementalStep::Fallback(
                  "missing persisted join-item state on target update",
                )
              }
          }
          let new_state : AggJoinItemState = match target_rec_opt {
            Some(t_rec) => {
              let merged = merge_link_and_target_record(
                edge, t_rec, direction, is_symmetric, prefer_target_fields,
              )
              eval_present(merged)
            }
            None => absent
          }
          write_agg_join_item_state(ctx, handle_id, hid, lid, new_state)
          transitions.push((old_state, new_state))
        }
        AggIncrementalStep::Transitions(transitions)
      } else {
        AggIncrementalStep::Transitions([])
      }
    }
    AggRelationBinding::KeyEquiJoin(host_entity~, source_entity~, pairs~, ..) => {
      let hid = match host_id {
        Some(h) => h
        None =>
          return AggIncrementalStep::Fallback("missing host_id for KeyEquiJoin")
      }
      if event.record_name != source_entity {
        return AggIncrementalStep::Transitions([])
      }
      let host_is_rel = ctx.storage.table_map.is_relation_or_relation_view(
        host_entity,
      )
      let host_rec_opt : @storage.Record? = if !host_is_rel &&
        pairs.length() == 1 &&
        pairs[0].host_property == "id" {
        None
      } else {
        match locked_host_rec {
          Some(r) => Some(r)
          None =>
            if host_is_rel {
              ctx.find_relation_by_id(host_entity, hid)
            } else {
              ctx.find_one(
                host_entity,
                @storage.MatchExp::Eq("id", @driver.SqlValue::Text(hid)),
              )
            }
        }
      }
      let use_id_fast_path = !host_is_rel &&
        pairs.length() == 1 &&
        pairs[0].host_property == "id"
      if !use_id_fast_path && host_rec_opt is None {
        return AggIncrementalStep::Transitions([])
      }
      let eval_for_host = fn(rec : @storage.Record) -> AggJoinItemState {
        let belongs = if use_id_fast_path {
          record_field_equals_id(rec, pairs[0].source_property, hid)
        } else {
          match host_rec_opt {
            Some(hrec) => record_matches_equi_join_host(rec, hrec, pairs)
            None => false
          }
        }
        if belongs {
          eval_present(rec)
        } else {
          absent
        }
      }
      match event.kind {
        @core.MutationEventKind::Create =>
          match event.record {
            Some(rec) =>
              AggIncrementalStep::Transitions([(absent, eval_for_host(rec))])
            None =>
              AggIncrementalStep::Fallback("missing created source snapshot")
          }
        @core.MutationEventKind::Delete =>
          match event.old_record {
            Some(rec) =>
              AggIncrementalStep::Transitions([(eval_for_host(rec), absent)])
            None =>
              AggIncrementalStep::Fallback("missing deleted source snapshot")
          }
        @core.MutationEventKind::Update =>
          match (event.old_record, event.record) {
            (Some(old_rec), Some(new_rec)) =>
              AggIncrementalStep::Transitions([
                (eval_for_host(old_rec), eval_for_host(new_rec)),
              ])
            _ =>
              AggIncrementalStep::Fallback(
                "missing before/after source snapshots",
              )
          }
        @core.MutationEventKind::Any =>
          AggIncrementalStep::Fallback("generic mutation event")
      }
    }
  }
}

///|
/// Outcome of attempting an O(1) numeric incremental delta update.
priv enum NumericIncrementalDelta {
  Delta(sum_delta~ : Double, count_delta~ : Int64)
  ExactSingle(sum~ : Double, count~ : Int64)
  Fallback(String)
}

///|
/// Outcome of attempting an O(1) exact `Decimal` incremental delta update.
priv enum DecimalIncrementalDelta {
  Delta(sum_delta~ : @core.DecimalValue, count_delta~ : Int64)
  ExactSingle(sum~ : @core.DecimalValue, count~ : Int64)
  Fallback(String)
}

///|
/// Numeric projection of `compute_agg_incremental_step` shared across `Count`,
/// `Summation`, `WeightedSummation`, and `Average`. Never performs a table scan.
async fn compute_agg_delta(
  handle_id : String,
  binding : AggRelationBinding,
  match_exp : @core.BoolExp?,
  inline_host_needs_target : Bool,
  ctx : @runtime.ComputationContext,
  event : @storage.RecordMutationEvent,
  host_id : String?,
  item_predicate : (@storage.Record) -> Bool,
  eval_value : (@storage.Record) -> Double,
  locked_host_rec~ : @storage.Record? = None,
) -> NumericIncrementalDelta raise @runtime.RuntimeError {
  match
    compute_agg_incremental_step(
      handle_id,
      binding,
      match_exp,
      inline_host_needs_target,
      ctx,
      event,
      host_id,
      item_predicate,
      eval_value,
      locked_host_rec~,
    ) {
    AggIncrementalStep::Fallback(reason) =>
      NumericIncrementalDelta::Fallback(reason)
    AggIncrementalStep::ExactSingle(item) =>
      if item.matched {
        NumericIncrementalDelta::ExactSingle(sum=item.value, count=1L)
      } else {
        NumericIncrementalDelta::ExactSingle(sum=0.0, count=0L)
      }
    AggIncrementalStep::Transitions(list) => {
      let mut total_dsum = 0.0
      let mut total_dcnt = 0L
      for pair in list {
        let (old_st, new_st) = pair
        let old_v = if old_st.matched { old_st.value } else { 0.0 }
        let new_v = if new_st.matched { new_st.value } else { 0.0 }
        let old_c = if old_st.matched { 1L } else { 0L }
        let new_c = if new_st.matched { 1L } else { 0L }
        total_dsum = sanitize_double(total_dsum + (new_v - old_v))
        total_dcnt = total_dcnt + (new_c - old_c)
      }
      NumericIncrementalDelta::Delta(
        sum_delta=total_dsum,
        count_delta=total_dcnt,
      )
    }
  }
}

///|
/// Exact `Decimal` projection of `compute_agg_incremental_step` shared across
/// `Summation`, `WeightedSummation`, and `Average` when targeting a `Decimal` column.
async fn compute_agg_decimal_delta(
  handle_id : String,
  binding : AggRelationBinding,
  match_exp : @core.BoolExp?,
  inline_host_needs_target : Bool,
  ctx : @runtime.ComputationContext,
  event : @storage.RecordMutationEvent,
  host_id : String?,
  item_predicate : (@storage.Record) -> Bool,
  eval_decimal : (@storage.Record) -> @core.DecimalValue,
  locked_host_rec~ : @storage.Record? = None,
) -> DecimalIncrementalDelta raise @runtime.RuntimeError {
  match
    compute_agg_incremental_step(
      handle_id,
      binding,
      match_exp,
      inline_host_needs_target,
      ctx,
      event,
      host_id,
      item_predicate,
      fn(_rec) { 0.0 },
      eval_decimal_opt=Some(eval_decimal),
      locked_host_rec~,
    ) {
    AggIncrementalStep::Fallback(reason) =>
      DecimalIncrementalDelta::Fallback(reason)
    AggIncrementalStep::ExactSingle(item) =>
      if item.matched {
        DecimalIncrementalDelta::ExactSingle(
          sum=item.decimal_value.unwrap_or(decimal_zero()),
          count=1L,
        )
      } else {
        DecimalIncrementalDelta::ExactSingle(sum=decimal_zero(), count=0L)
      }
    AggIncrementalStep::Transitions(list) => {
      let mut total_dsum = decimal_zero()
      let mut total_dcnt = 0L
      for pair in list {
        let (old_st, new_st) = pair
        let old_v = if old_st.matched {
          match old_st.decimal_value {
            Some(d) => d
            None =>
              return DecimalIncrementalDelta::Fallback(
                "missing persisted decimal value in join-item state",
              )
          }
        } else {
          decimal_zero()
        }
        let new_v = if new_st.matched {
          match new_st.decimal_value {
            Some(d) => d
            None =>
              return DecimalIncrementalDelta::Fallback(
                "missing evaluated decimal value in incremental delta",
              )
          }
        } else {
          decimal_zero()
        }
        let old_c = if old_st.matched { 1L } else { 0L }
        let new_c = if new_st.matched { 1L } else { 0L }
        total_dsum = total_dsum.add(new_v.sub(old_v))
        total_dcnt = total_dcnt + (new_c - old_c)
      }
      DecimalIncrementalDelta::Delta(
        sum_delta=total_dsum,
        count_delta=total_dcnt,
      )
    }
  }
}
