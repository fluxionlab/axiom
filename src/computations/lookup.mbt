///|
/// Bilateral incremental join-derivative engine (`LookupHandle`) implementing
/// cross-entity pointer / foreign-key dereference and multi-column projection
/// onto a host record (`ComputationTarget::Properties` or single `Property`).
///
/// Algorithmic & concurrency invariants (D-04 / REQ-03):
/// - Exact bilateral join derivative:
///   `Delta(A join B) = (Delta A join B) (+) (A_after join Delta B)`.
/// - Forward leg (host Create Phase A, host pointer/join-key switch `v1 -> v2`,
///   or pointer reset to `NULL`): on PostgreSQL acquires `RowLockMode::ForUpdate`
///   on the host row and `RowLockMode::ForShare` on the referenced target row;
///   emits a single atomic multi-column `ComputationOutput::RecordPatch` covering
///   every projected host property (writing declared `default_value` or `Null`
///   whenever the pointer is `Null`, the target is absent, or a projected target
///   column is `Null` — eliminating stale field bleed from prior versions).
/// - Reverse leg (target Create, projected-column Update, Delete, or `target_key`
///   migration `k_old -> k_new`): queries `host(pointer_property)` (hitting Pass 5
///   synthesized secondary index) to locate ONLY hosts currently pointing to the
///   affected key(s); updates to unreferenced historical targets return `[]` with
///   strictly 0 host locks and 0 host `UPDATE`s. For each matching host on PG,
///   acquires `ForUpdate` on the host, re-reads its current pointer post-lock,
///   acquires `ForShare` on its current target, and emits an atomic `RecordPatch`.
/// - 4D routing: `watched_fields_for_source` watches only join columns on the host
///   and `target_key` + `projections[*].target_property` on the target, pruning
///   unrelated target column updates before `resolve_target_ids` is ever called.

///|
priv enum LookupJoinMode {
  EquiJoin(Array[(String, String)])
  JoinTable(String, @storage.RelationDirection, Bool)
}

///|
priv struct LookupProjectionMeta {
  host_property : String
  target_property : String
  default_json : Json?
  logical_kind : @storage.ColumnLogicalKind?
  default_sql_value : @driver.SqlValue?
}

///|
pub struct LookupHandle {
  handle_id : String
  target_scope : @runtime.ComputationTarget
  host_record : String
  spec : @core.LookupSpec
  effective_join_key : @core.JoinKeySpec?
  priv join_mode : LookupJoinMode
  priv extra_host_watch_fields : Array[String]
  priv projections : Array[LookupProjectionMeta]
  priv is_self_lookup : Bool
  priv all_proj_have_non_null_col_default : Bool
  trace : ExecutionTrace
}

///|
fn lookup_extract_host_record(target : @runtime.ComputationTarget) -> String {
  match target {
    @runtime.ComputationTarget::Properties(record~, ..) => record
    @runtime.ComputationTarget::Property(entity~, ..) => entity
    @runtime.ComputationTarget::Entity(name) => name
    @runtime.ComputationTarget::Relation(name) => name
    @runtime.ComputationTarget::Global(name) => name
  }
}

///|
fn lookup_find_host_column_mapping(
  tm : @storage.EntityToTableMap,
  host_record : String,
  host_property : String,
) -> @storage.ColumnMapping? {
  if tm.is_relation_or_relation_view(host_record) {
    let base_rel = tm.resolve_base_relation_name(host_record)
    match tm.get_relation(base_rel) {
      Some(rm) => rm.column_by_property.get(host_property)
      None => None
    }
  } else {
    let base_ent = tm.resolve_base_entity_name(host_record)
    match tm.get_entity(base_ent) {
      Some(em) => em.column_by_property.get(host_property)
      None => None
    }
  }
}

///|
fn lookup_convert_json_default(
  handle_id : String,
  j : Json,
  logical_kind : @storage.ColumnLogicalKind?,
) -> @driver.SqlValue raise @runtime.RuntimeError {
  match j {
    Null => @driver.SqlValue::Null
    True => @driver.SqlValue::Bool(true)
    False => @driver.SqlValue::Bool(false)
    String(s) =>
      match logical_kind {
        Some(@storage.ColumnLogicalKind::Decimal(precision~, scale~)) => {
          let parsed = @core.DecimalValue::from_string(s) catch {
            err =>
              raise @runtime.RuntimeError::ComputationFailed(
                computation=handle_id,
                message="invalid Lookup default_value decimal string '" +
                  s +
                  "': " +
                  decimal_error_message(err),
              )
          }
          encode_decimal_output(handle_id, parsed, precision, scale)
        }
        _ => @driver.SqlValue::Text(s)
      }
    Number(n, ..) =>
      match logical_kind {
        Some(@storage.ColumnLogicalKind::Int) =>
          @driver.SqlValue::Int(n.to_int64())
        Some(@storage.ColumnLogicalKind::Decimal(precision~, scale~)) => {
          let parsed = @core.DecimalValue::from_string(
            sanitize_double(n).to_string(),
          ) catch {
            err =>
              raise @runtime.RuntimeError::ComputationFailed(
                computation=handle_id,
                message="invalid Lookup default_value decimal number: " +
                  decimal_error_message(err),
              )
          }
          encode_decimal_output(handle_id, parsed, precision, scale)
        }
        Some(@storage.ColumnLogicalKind::Float) =>
          @driver.SqlValue::Float(sanitize_double(n))
        None => {
          let i = n.to_int64()
          if i.to_double() == n {
            @driver.SqlValue::Int(i)
          } else {
            @driver.SqlValue::Float(sanitize_double(n))
          }
        }
        _ => @driver.SqlValue::Float(sanitize_double(n))
      }
    _ => @driver.SqlValue::Text(j.stringify())
  }
}

///|
fn lookup_convert_json_default_best_effort(
  j : Json,
  logical_kind : @storage.ColumnLogicalKind?,
) -> @driver.SqlValue? {
  match j {
    Null => Some(@driver.SqlValue::Null)
    True => Some(@driver.SqlValue::Bool(true))
    False => Some(@driver.SqlValue::Bool(false))
    String(s) =>
      match logical_kind {
        Some(@storage.ColumnLogicalKind::Decimal(precision~, scale~)) => {
          let parsed = @core.DecimalValue::from_string(s) catch {
            _ => return None
          }
          let rescaled = parsed.normalize().rescale(scale) catch {
              _ => return None
            }
          if !rescaled.fits_precision(precision, scale) {
            return None
          }
          Some(@driver.SqlValue::Decimal(rescaled))
        }
        Some(_) => Some(@driver.SqlValue::Text(s))
        None => None
      }
    Number(n, ..) =>
      match logical_kind {
        Some(@storage.ColumnLogicalKind::Int) =>
          Some(@driver.SqlValue::Int(n.to_int64()))
        Some(@storage.ColumnLogicalKind::Decimal(precision~, scale~)) => {
          let parsed = @core.DecimalValue::from_string(
            sanitize_double(n).to_string(),
          ) catch {
            _ => return None
          }
          let rescaled = parsed.normalize().rescale(scale) catch {
              _ => return None
            }
          if !rescaled.fits_precision(precision, scale) {
            return None
          }
          Some(@driver.SqlValue::Decimal(rescaled))
        }
        Some(@storage.ColumnLogicalKind::Float) =>
          Some(@driver.SqlValue::Float(sanitize_double(n)))
        _ => None
      }
    _ =>
      match logical_kind {
        Some(_) => Some(@driver.SqlValue::Text(j.stringify()))
        None => None
      }
  }
}

///|
fn lookup_normalize_value_for_kind(
  handle_id : String,
  val : @driver.SqlValue,
  logical_kind : @storage.ColumnLogicalKind?,
) -> @driver.SqlValue raise @runtime.RuntimeError {
  if val.is_null() {
    return @driver.SqlValue::Null
  }
  match logical_kind {
    Some(@storage.ColumnLogicalKind::Decimal(precision~, scale~)) => {
      let dec = match val {
        @driver.SqlValue::Decimal(d) => d
        @driver.SqlValue::Int(i) =>
          @core.DecimalValue::from_int64(i) catch {
            err =>
              raise @runtime.RuntimeError::ComputationFailed(
                computation=handle_id,
                message="failed to convert int Lookup value to decimal: " +
                  decimal_error_message(err),
              )
          }
        @driver.SqlValue::Float(f) =>
          @core.DecimalValue::from_string(sanitize_double(f).to_string()) catch {
            err =>
              raise @runtime.RuntimeError::ComputationFailed(
                computation=handle_id,
                message="failed to convert float Lookup value to decimal: " +
                  decimal_error_message(err),
              )
          }
        @driver.SqlValue::Text(s) =>
          @core.DecimalValue::from_string(s) catch {
            err =>
              raise @runtime.RuntimeError::ComputationFailed(
                computation=handle_id,
                message="failed to convert text Lookup value to decimal: " +
                  decimal_error_message(err),
              )
          }
        _ => return val
      }
      encode_decimal_output(handle_id, dec, precision, scale)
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
fn lookup_dedup_pairs(
  pairs : Array[(String, String)],
) -> Array[(String, String)] {
  let out : Array[(String, String)] = []
  for pair in pairs {
    let (h, t) = pair
    let mut exists = false
    for cur in out {
      if cur.0 == h && cur.1 == t {
        exists = true
        break
      }
    }
    if !exists {
      out.push((h, t))
    }
  }
  out
}

///|
fn resolve_lookup_join_mode(
  host_record : String,
  spec : @core.LookupSpec,
  effective_jk : @core.JoinKeySpec?,
  table_map : @storage.EntityToTableMap?,
) -> (LookupJoinMode, Array[String]) {
  let base_pair = (spec.pointer_property, spec.target_key)
  match effective_jk {
    None => (LookupJoinMode::EquiJoin([base_pair]), [])
    Some(@core.JoinKeySpec::KeyEquiJoin(pairs~)) => {
      let combined : Array[(String, String)] = [base_pair]
      for p in pairs {
        combined.push((p.host_property, p.source_property))
      }
      (LookupJoinMode::EquiJoin(lookup_dedup_pairs(combined)), [])
    }
    Some(@core.JoinKeySpec::RelationPath(relation_name~, direction~)) => {
      let rel_dir = match direction {
        @core.JoinDirection::FromSource =>
          @storage.RelationDirection::SourceToTarget
        @core.JoinDirection::FromTarget =>
          @storage.RelationDirection::TargetToSource
      }
      match table_map {
        Some(tm) =>
          match tm.get_relation(relation_name) {
            Some(rel_map) =>
              match rel_map.layout {
                @storage.RelationLayout::InlineForeignKey(
                  host_entity=fk_owner,
                  fk_property~,
                  ..
                ) => {
                  let host_owns_fk = match rel_map.cardinality {
                    @core.Cardinality::OneToOne
                    | @core.Cardinality::ManyToOne =>
                      direction == @core.JoinDirection::FromSource &&
                      same_physical_entity(tm, fk_owner, host_record)
                    @core.Cardinality::OneToMany =>
                      direction == @core.JoinDirection::FromTarget &&
                      same_physical_entity(tm, fk_owner, host_record)
                    @core.Cardinality::ManyToMany => false
                  }
                  if host_owns_fk {
                    let extras : Array[String] = []
                    if spec.pointer_property != fk_property {
                      extras.push(spec.pointer_property)
                    }
                    (LookupJoinMode::EquiJoin([(fk_property, "id")]), extras)
                  } else {
                    (LookupJoinMode::EquiJoin([("id", fk_property)]), [])
                  }
                }
                @storage.RelationLayout::JoinTable(..) => {
                  let is_sym = rel_map.is_symmetric &&
                    same_physical_entity(
                      tm,
                      rel_map.source_entity,
                      rel_map.target_entity,
                    )
                  (
                    LookupJoinMode::JoinTable(relation_name, rel_dir, is_sym),
                    [],
                  )
                }
              }
            None =>
              match tm.get_view(relation_name) {
                Some(rv) if rv.is_relation_view() => {
                  let same_ends = match (rv.source_entity, rv.target_entity) {
                    (Some(se), Some(te)) => same_physical_entity(tm, se, te)
                    _ => false
                  }
                  let is_sym = rv.is_symmetric && same_ends
                  (
                    LookupJoinMode::JoinTable(relation_name, rel_dir, is_sym),
                    [],
                  )
                }
                _ => (LookupJoinMode::EquiJoin([base_pair]), [])
              }
          }
        None => (LookupJoinMode::EquiJoin([base_pair]), [])
      }
    }
  }
}

///|
fn LookupHandle::from_table_map(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.LookupSpec,
  table_map : @storage.EntityToTableMap?,
  trace : ExecutionTrace,
  join_key~ : @core.JoinKeySpec? = None,
  schema~ : @core.Schema? = None,
) -> LookupHandle {
  ignore(schema)
  let host_record = lookup_extract_host_record(target)
  let effective_jk = match spec.join_key {
    Some(jk) => Some(jk)
    None => join_key
  }
  let (join_mode, extra_host_watch_fields) = resolve_lookup_join_mode(
    host_record, spec, effective_jk, table_map,
  )
  let is_self_lookup = match table_map {
    Some(tm) =>
      host_record == spec.target_entity ||
      same_physical_entity(tm, host_record, spec.target_entity)
    None => host_record == spec.target_entity
  }
  let projections : Array[LookupProjectionMeta] = []
  let mut all_non_null_col_default = spec.projections.length() > 0
  match table_map {
    Some(tm) =>
      for proj in spec.projections {
        let col_opt = lookup_find_host_column_mapping(
          tm,
          host_record,
          proj.host_property,
        )
        let logical_kind = match col_opt {
          Some(c) => Some(c.logical_kind)
          None => None
        }
        let col_has_non_null_default = match col_opt {
          Some(c) =>
            match c.default_value {
              Some(dv) => !dv.is_null()
              None => false
            }
          None => false
        }
        if !col_has_non_null_default {
          all_non_null_col_default = false
        }
        let default_sql_value = match proj.default_value {
          Some(j) => lookup_convert_json_default_best_effort(j, logical_kind)
          None => Some(@driver.SqlValue::Null)
        }
        projections.push({
          host_property: proj.host_property,
          target_property: proj.target_property,
          default_json: proj.default_value,
          logical_kind,
          default_sql_value,
        })
      }
    None => {
      // Without table_map we cannot know whether host columns declare non-null defaults;
      // treat conservatively so Phase B still initializes if Phase A skipped.
      all_non_null_col_default = true
      for proj in spec.projections {
        let default_sql_value = match proj.default_value {
          Some(_) => None
          None => Some(@driver.SqlValue::Null)
        }
        projections.push({
          host_property: proj.host_property,
          target_property: proj.target_property,
          default_json: proj.default_value,
          logical_kind: None,
          default_sql_value,
        })
      }
    }
  }
  {
    handle_id: id,
    target_scope: target,
    host_record,
    spec,
    effective_join_key: effective_jk,
    join_mode,
    extra_host_watch_fields,
    projections,
    is_self_lookup,
    all_proj_have_non_null_col_default: all_non_null_col_default,
    trace,
  }
}

///|
pub fn LookupHandle::new(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.LookupSpec,
  schema~ : @core.Schema? = None,
  trace~ : ExecutionTrace? = None,
  callbacks~ : ComputationCallbacks? = None,
) -> LookupHandle {
  ignore(callbacks)
  let table_map = match schema {
    Some(s) => Some(@storage.EntityToTableMap::from_schema(s))
    None => None
  }
  let t = match trace {
    Some(existing) => existing
    None => ExecutionTrace::new()
  }
  LookupHandle::from_table_map(id, target, spec, table_map, t, schema~)
}

///|
fn LookupHandle::host_watched_fields(self : LookupHandle) -> Array[String] {
  let out : Array[String] = []
  match self.join_mode {
    LookupJoinMode::EquiJoin(pairs) =>
      for pair in pairs {
        push_unique_str(out, pair.0)
      }
    LookupJoinMode::JoinTable(_, _, _) => ()
  }
  for f in self.extra_host_watch_fields {
    push_unique_str(out, f)
  }
  if out.length() == 0 {
    push_unique_str(out, self.spec.pointer_property)
  }
  out
}

///|
fn LookupHandle::target_watched_fields(self : LookupHandle) -> Array[String] {
  let out : Array[String] = []
  match self.join_mode {
    LookupJoinMode::EquiJoin(pairs) =>
      for pair in pairs {
        push_unique_str(out, pair.1)
      }
    LookupJoinMode::JoinTable(_, _, _) =>
      push_unique_str(out, self.spec.target_key)
  }
  for proj in self.projections {
    push_unique_str(out, proj.target_property)
  }
  out
}

///|
fn lookup_any_watched_field_changed(
  event : @storage.RecordMutationEvent,
  watched : Array[String],
) -> Bool {
  if watched.length() == 0 {
    return false
  }
  if event.changed_keys.length() > 0 {
    let mut touched_any = false
    for f in watched {
      if event.changed_keys.contains(f) {
        touched_any = true
        match (event.old_record, event.record) {
          (Some(old_rec), Some(new_rec)) =>
            match (old_rec.get(f), new_rec.get(f)) {
              (Some(ov), Some(nv)) =>
                if !sql_value_exact_eq(ov, nv) {
                  return true
                }
              _ => return true
            }
          _ => return true
        }
      }
    }
    if !touched_any {
      return false
    }
    return false
  }
  match (event.old_record, event.record) {
    (Some(old_rec), Some(new_rec)) => {
      for f in watched {
        if !sql_opt_key_eq(old_rec.get(f), new_rec.get(f)) {
          return true
        }
      }
      false
    }
    _ => true
  }
}

///|
fn lookup_any_non_id_key_in_changed(
  keys : Array[String],
  changed_keys : Array[String],
) -> Bool {
  if changed_keys.length() == 0 {
    return true
  }
  for k in keys {
    if k != "id" && changed_keys.contains(k) {
      return true
    }
  }
  false
}

///|
fn lookup_extract_record_tuple(
  cols : Array[String],
  rec_opt : @storage.Record?,
  fallback_id : String,
) -> Array[@driver.SqlValue]? {
  let out : Array[@driver.SqlValue] = []
  for col in cols {
    let v_opt = match rec_opt {
      Some(rec) =>
        match rec.get(col) {
          Some(v) => Some(v)
          None =>
            if col == "id" && fallback_id.length() > 0 {
              Some(@driver.SqlValue::Text(fallback_id))
            } else {
              None
            }
        }
      None =>
        if col == "id" && fallback_id.length() > 0 {
          Some(@driver.SqlValue::Text(fallback_id))
        } else {
          None
        }
    }
    match v_opt {
      Some(v) if !v.is_null() => out.push(v)
      _ => return None
    }
  }
  if out.length() == cols.length() && out.length() > 0 {
    Some(out)
  } else {
    None
  }
}

///|
fn lookup_push_unique_tuple(
  tuples : Array[Array[@driver.SqlValue]],
  candidate : Array[@driver.SqlValue],
) -> Unit {
  for existing in tuples {
    if key_value_arrays_equal(Some(existing), Some(candidate)) {
      return
    }
  }
  tuples.push(candidate)
}

///|
fn lookup_extract_target_event_join_tuples(
  pairs : Array[(String, String)],
  event : @storage.RecordMutationEvent,
) -> Array[Array[@driver.SqlValue]] {
  let target_cols = pairs.map(fn(p) { p.1 })
  let tuples : Array[Array[@driver.SqlValue]] = []
  match event.kind {
    @core.MutationEventKind::Create =>
      match
        lookup_extract_record_tuple(target_cols, event.record, event.record_id) {
        Some(t) => lookup_push_unique_tuple(tuples, t)
        None => ()
      }
    @core.MutationEventKind::Delete => {
      let src = match event.old_record {
        Some(_) => event.old_record
        None => event.record
      }
      match lookup_extract_record_tuple(target_cols, src, event.record_id) {
        Some(t) => lookup_push_unique_tuple(tuples, t)
        None => ()
      }
    }
    @core.MutationEventKind::Update | @core.MutationEventKind::Any => {
      match
        lookup_extract_record_tuple(
          target_cols,
          event.old_record,
          event.record_id,
        ) {
        Some(t) => lookup_push_unique_tuple(tuples, t)
        None => ()
      }
      match
        lookup_extract_record_tuple(target_cols, event.record, event.record_id) {
        Some(t) => lookup_push_unique_tuple(tuples, t)
        None => ()
      }
    }
  }
  tuples
}

///|
fn lookup_build_match_exp(
  cols : Array[String],
  vals : Array[@driver.SqlValue],
) -> @storage.MatchExp {
  let conds : Array[@storage.MatchExp] = []
  for i = 0; i < cols.length(); i = i + 1 {
    conds.push(@storage.MatchExp::Eq(cols[i], vals[i]))
  }
  let mut acc = conds[0]
  for i = 1; i < conds.length(); i = i + 1 {
    acc = @storage.MatchExp::And(acc, conds[i])
  }
  acc
}

///|
async fn lookup_find_hosts_matching_tuple(
  ctx : @runtime.ComputationContext,
  host_record : String,
  host_is_relation : Bool,
  pairs : Array[(String, String)],
  tuple : Array[@driver.SqlValue],
) -> Array[String] raise @runtime.RuntimeError {
  let host_cols = pairs.map(fn(p) { p.0 })
  let out : Array[String] = []
  if host_is_relation {
    let mut src_filter : String? = None
    let mut tgt_filter : String? = None
    for i = 0; i < host_cols.length(); i = i + 1 {
      if host_cols[i] == "source_id" {
        src_filter = tuple[i].as_text()
      } else if host_cols[i] == "target_id" {
        tgt_filter = tuple[i].as_text()
      }
    }
    let rels = ctx.storage.find_relations_in_tx(
      ctx.tx,
      host_record,
      source_id=src_filter,
      target_id=tgt_filter,
    ) catch {
      err => raise @runtime.RuntimeError::Storage(err)
    }
    for rel in rels {
      let mut all_match = true
      for i = 0; i < host_cols.length(); i = i + 1 {
        match rel.get(host_cols[i]) {
          Some(v) if !v.is_null() && sql_join_key_eq(v, tuple[i]) => ()
          _ => {
            all_match = false
            break
          }
        }
      }
      if all_match {
        match rel.id() {
          Some(id) => push_unique_str(out, id)
          None => ()
        }
      }
    }
  } else {
    let match_exp = lookup_build_match_exp(host_cols, tuple)
    // Reverse lookup hits Pass 5 synthesized `host(pointer_property)` secondary index.
    // Deliberately NO row lock here: if 0 hosts point to this target (e.g. historical version),
    // we return `[]` with strictly 0 host locks and 0 host writes.
    let rows = ctx.storage.find_in_tx(
      ctx.tx,
      host_record,
      match_exp~,
      query=@storage.AttributeQuery::Fields(["id"]),
    ) catch {
      err => raise @runtime.RuntimeError::Storage(err)
    }
    for row in rows {
      match row.id() {
        Some(id) => push_unique_str(out, id)
        None => ()
      }
    }
  }
  out
}

///|
fn LookupHandle::resolve_projection_kind_and_default(
  self : LookupHandle,
  ctx : @runtime.ComputationContext,
  proj : LookupProjectionMeta,
) -> (@storage.ColumnLogicalKind?, @driver.SqlValue) raise @runtime.RuntimeError {
  let logical_kind = match proj.logical_kind {
    Some(k) => Some(k)
    None =>
      match
        lookup_find_host_column_mapping(
          ctx.storage.table_map,
          self.host_record,
          proj.host_property,
        ) {
        Some(col) => Some(col.logical_kind)
        None => None
      }
  }
  let def_val = match proj.default_sql_value {
    Some(v) => v
    None =>
      match proj.default_json {
        Some(j) => lookup_convert_json_default(self.handle_id, j, logical_kind)
        None => @driver.SqlValue::Null
      }
  }
  (logical_kind, def_val)
}

///|
/// Core bilateral lookup evaluation for a single host record `rid`:
/// 1. Locks the entity host row `FOR UPDATE` on PostgreSQL and reads its latest fields
///    (re-reading the current pointer after acquiring the lock to defeat concurrent
///    pointer-switch vs target-update races).
/// 2. Looks up the currently pointed target row, acquiring `FOR SHARE` on PostgreSQL
///    to serialize against concurrent target updates/deletes.
/// 3. Builds a complete multi-column `RecordPatch` across every projection field
///    (substituting `default_value` or `Null` when pointer is `Null`, target is absent,
///    or the target column is `Null`) and returns `Skip` only if all host columns
///    already hold the exact target values.
async fn LookupHandle::evaluate_host_lookup(
  self : LookupHandle,
  ctx : @runtime.ComputationContext,
  rid : String,
) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
  let is_pg = ctx.storage.dialect == @driver.Dialect::Postgres
  let host_is_rel = ctx.storage.table_map.is_relation_or_relation_view(
    self.host_record,
  )
  let target_is_rel = ctx.storage.table_map.is_relation_or_relation_view(
    self.spec.target_entity,
  )
  // Step 1: Lock and read latest host row
  let host_rec_opt = if host_is_rel {
    ctx.storage.find_relation_by_id_in_tx(ctx.tx, self.host_record, rid) catch {
      err => raise @runtime.RuntimeError::Storage(err)
    }
  } else {
    let host_lock = if is_pg {
      Some(@storage.RowLockMode::ForUpdate)
    } else {
      None
    }
    ctx.storage.find_one_in_tx(
      ctx.tx,
      self.host_record,
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
      lock_mode=host_lock,
    ) catch {
      err => raise @runtime.RuntimeError::Storage(err)
    }
  }
  let host_rec = match host_rec_opt {
    Some(r) => r
    None => return @runtime.ComputationOutput::Skip
  }
  // Step 2: Resolve currently referenced target row (with FOR SHARE on PostgreSQL)
  let target_lock = if is_pg {
    Some(@storage.RowLockMode::ForShare)
  } else {
    None
  }
  let target_rec_opt : @storage.Record? = match self.join_mode {
    LookupJoinMode::EquiJoin(pairs) => {
      let host_cols = pairs.map(fn(p) { p.0 })
      let target_cols = pairs.map(fn(p) { p.1 })
      match lookup_extract_record_tuple(host_cols, Some(host_rec), rid) {
        None => None
        Some(join_vals) =>
          if target_is_rel {
            let mut src_filter : String? = None
            let mut tgt_filter : String? = None
            for i = 0; i < target_cols.length(); i = i + 1 {
              if target_cols[i] == "source_id" {
                src_filter = join_vals[i].as_text()
              } else if target_cols[i] == "target_id" {
                tgt_filter = join_vals[i].as_text()
              }
            }
            let rels = ctx.storage.find_relations_in_tx(
              ctx.tx,
              self.spec.target_entity,
              source_id=src_filter,
              target_id=tgt_filter,
            ) catch {
              err => raise @runtime.RuntimeError::Storage(err)
            }
            let mut best : @storage.Record? = None
            let mut best_id = ""
            for rel in rels {
              let mut ok = true
              for i = 0; i < target_cols.length(); i = i + 1 {
                match rel.get(target_cols[i]) {
                  Some(v) if !v.is_null() && sql_join_key_eq(v, join_vals[i]) =>
                    ()
                  _ => {
                    ok = false
                    break
                  }
                }
              }
              if ok {
                let cid = rel.id().unwrap_or("")
                match best {
                  None => {
                    best = Some(rel)
                    best_id = cid
                  }
                  Some(_) =>
                    if compare_text_codepoint(cid, best_id) < 0 {
                      best = Some(rel)
                      best_id = cid
                    }
                }
              }
            }
            best
          } else {
            let match_exp = lookup_build_match_exp(target_cols, join_vals)
            let modifier : @storage.Modifier? = if target_cols.length() == 1 &&
              target_cols[0] == "id" {
              None
            } else {
              // Deterministic tie-breaking on non-unique target_key across SQLite & Postgres
              Some(
                @storage.Modifier::new(order_by=[@storage.OrderBy::asc("id")]),
              )
            }
            ctx.storage.find_one_in_tx(
              ctx.tx,
              self.spec.target_entity,
              match_exp,
              modifier~,
              lock_mode=target_lock,
            ) catch {
              err => raise @runtime.RuntimeError::Storage(err)
            }
          }
      }
    }
    LookupJoinMode::JoinTable(rel_name, dir, is_sym) => {
      let links = fetch_join_links_for_host(ctx, rel_name, dir, is_sym, rid)
      let mut best_other_id : String? = None
      for link in links {
        match link_other_endpoint_id(link, rid, dir, is_sym) {
          Some(oid) if oid.length() > 0 =>
            match best_other_id {
              None => best_other_id = Some(oid)
              Some(cur) =>
                if compare_text_codepoint(oid, cur) < 0 {
                  best_other_id = Some(oid)
                }
            }
          _ => ()
        }
      }
      match best_other_id {
        None => None
        Some(tid) =>
          if target_is_rel {
            ctx.storage.find_relation_by_id_in_tx(
              ctx.tx,
              self.spec.target_entity,
              tid,
            ) catch {
              err => raise @runtime.RuntimeError::Storage(err)
            }
          } else {
            ctx.storage.find_one_in_tx(
              ctx.tx,
              self.spec.target_entity,
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tid)),
              lock_mode=target_lock,
            ) catch {
              err => raise @runtime.RuntimeError::Storage(err)
            }
          }
      }
    }
  }
  // Step 3: Assemble full multi-column atomic RecordPatch (zero stale fields)
  let patch : Map[String, @driver.SqlValue] = Map([])
  let mut any_diff = false
  for proj in self.projections {
    let (logical_kind, default_val) = self.resolve_projection_kind_and_default(
      ctx, proj,
    )
    let resolved_val = match target_rec_opt {
      Some(trec) =>
        match trec.get(proj.target_property) {
          Some(v) if !v.is_null() =>
            lookup_normalize_value_for_kind(self.handle_id, v, logical_kind)
          _ => default_val
        }
      None => default_val
    }
    patch.set(proj.host_property, resolved_val)
    if !any_diff {
      match host_rec.get(proj.host_property) {
        Some(cur) =>
          if !sql_value_exact_eq(cur, resolved_val) {
            any_diff = true
          }
        None => any_diff = true
      }
    }
  }
  if !any_diff {
    @runtime.ComputationOutput::Skip
  } else {
    @runtime.ComputationOutput::RecordPatch(patch)
  }
}

///|
pub impl @runtime.ComputationHandle for LookupHandle with fn id(self) {
  self.handle_id
}

///|
pub impl @runtime.ComputationHandle for LookupHandle with fn target(self) {
  self.target_scope
}

///|
pub impl @runtime.ComputationHandle for LookupHandle with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
pub impl @runtime.ComputationHandle for LookupHandle with fn data_dep_sources(
  self,
) {
  let out : Array[String] = []
  // Host entity + watched host join columns (sibling properties on same host never form cycles)
  push_unique_str(out, self.host_record)
  for hf in self.host_watched_fields() {
    push_unique_str(out, self.host_record + "." + hf)
  }
  // Join-table relation dependency if applicable
  match self.join_mode {
    LookupJoinMode::JoinTable(rel_name, _, _) => push_unique_str(out, rel_name)
    _ => ()
  }
  // Target entity (Create/Delete lifecycle) + target key + projected target columns
  push_unique_str(out, self.spec.target_entity)
  for tf in self.target_watched_fields() {
    push_unique_str(out, self.spec.target_entity + "." + tf)
  }
  out
}

///|
pub impl @runtime.ComputationHandle for LookupHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
pub impl @runtime.ComputationHandle for LookupHandle with fn watched_fields_for_source(
  self,
  source_record,
) {
  let out : Array[String] = []
  if source_record == self.host_record {
    for hf in self.host_watched_fields() {
      push_unique_str(out, hf)
    }
  }
  if source_record == self.spec.target_entity {
    for tf in self.target_watched_fields() {
      push_unique_str(out, tf)
    }
  }
  match self.join_mode {
    LookupJoinMode::JoinTable(rel_name, _, _) =>
      if source_record == rel_name {
        push_unique_str(out, "source")
        push_unique_str(out, "target")
        push_unique_str(out, "source_id")
        push_unique_str(out, "target_id")
      }
    _ => ()
  }
  out
}

///|
pub impl @runtime.ComputationHandle for LookupHandle with fn plan_incremental(
  self,
  event,
) {
  let host_match = event.record_name == self.host_record
  let target_match = event.record_name == self.spec.target_entity
  let join_rel_match = match self.join_mode {
    LookupJoinMode::JoinTable(rel_name, _, _) => event.record_name == rel_name
    _ => false
  }
  if !host_match && !target_match && !join_rel_match {
    self.trace.record_skip()
    return @runtime.IncrementalPlan::Skip("unrelated record for Lookup")
  }
  if join_rel_match {
    return @runtime.IncrementalPlan::Incremental([], false)
  }
  match event.kind {
    @core.MutationEventKind::Create => {
      if target_match {
        return @runtime.IncrementalPlan::Incremental([], false)
      }
      if host_match && self.all_proj_have_non_null_col_default {
        return @runtime.IncrementalPlan::Incremental([], false)
      }
      self.trace.record_skip()
      @runtime.IncrementalPlan::Skip("host create handled in Phase A")
    }
    @core.MutationEventKind::Delete =>
      if target_match {
        @runtime.IncrementalPlan::Incremental([], false)
      } else {
        self.trace.record_skip()
        @runtime.IncrementalPlan::Skip("host record deleted")
      }
    @core.MutationEventKind::Update | @core.MutationEventKind::Any => {
      let host_changed = host_match &&
        lookup_any_watched_field_changed(event, self.host_watched_fields())
      let target_changed = target_match &&
        lookup_any_watched_field_changed(event, self.target_watched_fields())
      if host_changed || target_changed {
        @runtime.IncrementalPlan::Incremental([], false)
      } else {
        self.trace.record_skip()
        @runtime.IncrementalPlan::Skip("no Lookup watched fields changed")
      }
    }
  }
}

///|
pub impl @runtime.ComputationHandle for LookupHandle with fn resolve_target_ids(
  self,
  ctx,
  event,
) {
  let out : Array[String] = []
  let host_is_rel = ctx.storage.table_map.is_relation_or_relation_view(
    self.host_record,
  )
  // 1. Forward leg: host created (non-null col default / self-lookup) or host join cols changed
  if event.record_name == self.host_record {
    match event.kind {
      @core.MutationEventKind::Create =>
        if (self.all_proj_have_non_null_col_default || self.is_self_lookup) &&
          event.record_id.length() > 0 {
          push_unique_str(out, event.record_id)
        }
      @core.MutationEventKind::Update | @core.MutationEventKind::Any =>
        if lookup_any_watched_field_changed(event, self.host_watched_fields()) &&
          event.record_id.length() > 0 {
          push_unique_str(out, event.record_id)
        }
      @core.MutationEventKind::Delete => ()
    }
  }
  // 2. Join-table relation leg
  match self.join_mode {
    LookupJoinMode::JoinTable(rel_name, dir, is_sym) =>
      if event.record_name == rel_name {
        collect_join_link_host_ids(event.record, dir, is_sym, out)
        collect_join_link_host_ids(event.old_record, dir, is_sym, out)
      }
    _ => ()
  }
  // 3. Reverse leg: target created / updated on watched fields / deleted
  if event.record_name == self.spec.target_entity {
    let target_relevant = match event.kind {
      @core.MutationEventKind::Create
      | @core.MutationEventKind::Delete
      | @core.MutationEventKind::Any => true
      @core.MutationEventKind::Update =>
        lookup_any_watched_field_changed(event, self.target_watched_fields())
    }
    if target_relevant {
      match self.join_mode {
        LookupJoinMode::EquiJoin(pairs) => {
          let target_join_cols = pairs.map(fn(p) { p.1 })
          let key_changed_without_old = event.kind ==
            @core.MutationEventKind::Update &&
            event.old_record is None &&
            lookup_any_non_id_key_in_changed(
              target_join_cols,
              event.changed_keys,
            )
          if key_changed_without_old {
            let all_hosts = find_all_host_ids(ctx, self.host_record)
            for hid in all_hosts {
              push_unique_str(out, hid)
            }
          } else {
            let tuples = lookup_extract_target_event_join_tuples(pairs, event)
            for tuple in tuples {
              let matched = lookup_find_hosts_matching_tuple(
                ctx,
                self.host_record,
                host_is_rel,
                pairs,
                tuple,
              )
              for hid in matched {
                push_unique_str(out, hid)
              }
            }
          }
        }
        LookupJoinMode::JoinTable(rel_name, dir, is_sym) =>
          if event.record_id.length() > 0 {
            let rev_dir = match dir {
              @storage.RelationDirection::SourceToTarget =>
                @storage.RelationDirection::TargetToSource
              @storage.RelationDirection::TargetToSource =>
                @storage.RelationDirection::SourceToTarget
            }
            let links = fetch_join_links_for_host(
              ctx,
              rel_name,
              rev_dir,
              is_sym,
              event.record_id,
            )
            for link in links {
              match
                link_other_endpoint_id(link, event.record_id, rev_dir, is_sym) {
                Some(hid) => push_unique_str(out, hid)
                None => ()
              }
            }
          }
      }
    }
  }
  out
}

///|
pub impl @runtime.ComputationHandle for LookupHandle with fn compute_full(
  self,
  ctx,
  host_id,
) {
  self.trace.record_full_recompute()
  match host_id {
    Some(rid) if rid.length() > 0 => self.evaluate_host_lookup(ctx, rid)
    _ => @runtime.ComputationOutput::Skip
  }
}

///|
pub impl @runtime.ComputationHandle for LookupHandle with fn compute_incremental(
  self,
  ctx,
  _event,
  host_id,
  _last_value,
) {
  self.trace.record_incremental()
  match host_id {
    Some(rid) if rid.length() > 0 => self.evaluate_host_lookup(ctx, rid)
    _ => @runtime.ComputationOutput::Skip
  }
}

///|
pub impl @runtime.ComputationHandle for LookupHandle with fn apply_event(
  self,
  _ctx,
  _event,
  _host_id,
  _current_value,
) {
  self.trace.record_skip()
  @runtime.ComputationOutput::Skip
}
