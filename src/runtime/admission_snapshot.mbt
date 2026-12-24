///|
/// Read-only snapshot of rows locked before admission condition evaluation.
/// Sealed before condition guards run so guards observe a stable, locked read view.
pub struct AdmissionSnapshotView {
  priv by_record : Map[String, Map[String, @storage.Record]]
  priv record_order : Map[String, Array[String]]
  priv mut frozen : Bool
}

///|
pub fn AdmissionSnapshotView::new() -> AdmissionSnapshotView {
  { by_record: Map([]), record_order: Map([]), frozen: false, }
}

///|
/// Inserts a defensive copy of `record` into the snapshot prior to sealing.
/// Raises `RuntimeError::Unsupported` if called after `seal()`.
pub fn AdmissionSnapshotView::put(
  self : AdmissionSnapshotView,
  record_name : String,
  record : @storage.Record,
) -> Unit raise RuntimeError {
  if self.frozen {
    raise RuntimeError::Unsupported(
      "AdmissionSnapshotView is sealed and read-only during condition evaluation",
    )
  }
  let rid = match record.id() {
    Some(id) if id.length() > 0 => id
    _ => return
  }
  match self.by_record.get(record_name) {
    Some(by_id) => {
      if !by_id.contains(rid) {
        match self.record_order.get(record_name) {
          Some(order) => order.push(rid)
          None => self.record_order.set(record_name, [rid])
        }
      }
      by_id.set(rid, record.clone())
    }
    None => {
      let by_id : Map[String, @storage.Record] = Map([])
      by_id.set(rid, record.clone())
      self.by_record.set(record_name, by_id)
      self.record_order.set(record_name, [rid])
    }
  }
}

///|
/// Marks this snapshot read-only before passing it to admission condition evaluators.
pub fn AdmissionSnapshotView::seal(self : AdmissionSnapshotView) -> Unit {
  self.frozen = true
}

///|
pub fn AdmissionSnapshotView::is_sealed(self : AdmissionSnapshotView) -> Bool {
  self.frozen
}

///|
/// Returns a defensive clone of a locked record by entity name and ID.
pub fn AdmissionSnapshotView::get(
  self : AdmissionSnapshotView,
  record_name : String,
  id : String,
) -> @storage.Record? {
  match self.by_record.get(record_name) {
    Some(by_id) =>
      match by_id.get(id) {
        Some(rec) => Some(rec.clone())
        None => None
      }
    None => None
  }
}

///|
/// Returns defensive clones of all locked records for `record_name` in lock acquisition order.
pub fn AdmissionSnapshotView::get_all(
  self : AdmissionSnapshotView,
  record_name : String,
) -> Array[@storage.Record] {
  let out : Array[@storage.Record] = []
  match (self.record_order.get(record_name), self.by_record.get(record_name)) {
    (Some(order), Some(by_id)) =>
      for rid in order {
        match by_id.get(rid) {
          Some(rec) => out.push(rec.clone())
          None => ()
        }
      }
    _ => ()
  }
  out
}

///|
fn split_dotted_path(path : String) -> Array[String] {
  let parts : Array[String] = []
  let chars = path.to_array()
  let mut buf = StringBuilder()
  for c in chars {
    if c == '.' {
      parts.push(buf.to_string())
      buf = StringBuilder()
    } else {
      buf.write_char(c)
    }
  }
  parts.push(buf.to_string())
  parts
}

///|
fn json_value_to_string_key(val : Json) -> String? {
  match val {
    String(s) if s.length() > 0 => Some(s)
    Number(n, ..) => {
      let i = n.to_int64()
      if i.to_double() == n {
        Some(i.to_string())
      } else {
        Some(n.to_string())
      }
    }
    _ => None
  }
}

///|
/// The JSON in the text of an item an operation was given, for a path into it.
/// Text that is not JSON has nothing at any path. What is too deep to be read
/// is not taken for that: what is looked for may be there, and without it no
/// lock would be taken and no repetition known.
fn json_of_context_item(
  operation : String,
  item : String,
  text : String,
) -> Json? raise RuntimeError {
  Some(@text.parse_json(text)) catch {
    NotJson(_) => None
    TooDeep =>
      raise RuntimeError::InvalidPayload(
        interaction=operation,
        detail="'\{@text.without_half_pairs(item)}' \{@text.too_deep_to_read}",
      )
  }
}

///|
fn lookup_json_nested_string(
  parsed : Json,
  segments : Array[String],
  start_idx : Int32,
) -> String? {
  let mut cur = parsed
  let mut idx = start_idx
  while idx < segments.length() {
    match cur {
      Object(map) =>
        match map.get(segments[idx]) {
          Some(next) => cur = next
          None => return None
        }
      _ => return None
    }
    idx = idx + 1
  }
  json_value_to_string_key(cur)
}

///|
fn sql_value_to_path_string(
  operation : String,
  val : @driver.SqlValue,
  rest_segments : Array[String],
  start_idx : Int32,
) -> String? raise RuntimeError {
  if start_idx < rest_segments.length() {
    match val {
      @driver.SqlValue::Text(s) =>
        match json_of_context_item(operation, rest_segments[start_idx - 1], s) {
          Some(parsed) =>
            lookup_json_nested_string(parsed, rest_segments, start_idx)
          None => None
        }
      _ => None
    }
  } else {
    match val {
      @driver.SqlValue::Text(s) if s.length() > 0 => Some(s)
      @driver.SqlValue::Int(i) => Some(i.to_string())
      _ => None
    }
  }
}

///|
/// Extracts a non-empty string value from `InteractionContext` by dotted path
/// (supporting `payload.<k>`, `metadata.<k>`, `user_id`, bare `<k>`, and nested JSON objects).
fn extract_context_path_string(
  operation : String,
  ctx : InteractionContext,
  path : String,
) -> String? raise RuntimeError {
  if path.length() == 0 {
    return None
  }
  if path == "user_id" {
    return match ctx.user_id {
      Some(u) if u.length() > 0 => Some(u)
      _ => None
    }
  }
  let segs = split_dotted_path(path)
  if segs.length() == 0 {
    return None
  }
  if segs[0] == "payload" && segs.length() >= 2 {
    match ctx.payload.get(segs[1]) {
      Some(v) => sql_value_to_path_string(operation, v, segs, 2)
      None => None
    }
  } else if segs[0] == "metadata" && segs.length() >= 2 {
    match ctx.metadata.get(segs[1]) {
      Some(v) => sql_value_to_path_string(operation, v, segs, 2)
      None => None
    }
  } else {
    match ctx.payload.get(segs[0]) {
      Some(v) => sql_value_to_path_string(operation, v, segs, 1)
      None =>
        match ctx.metadata.get(segs[0]) {
          Some(v) => sql_value_to_path_string(operation, v, segs, 1)
          None => None
        }
    }
  }
}

///|
fn lookup_json_nested_strict_string(
  parsed : Json,
  segments : Array[String],
  start_idx : Int32,
) -> String? {
  let mut cur = parsed
  let mut idx = start_idx
  while idx < segments.length() {
    match cur {
      Object(map) =>
        match map.get(segments[idx]) {
          Some(next) => cur = next
          None => return None
        }
      _ => return None
    }
    idx = idx + 1
  }
  match cur {
    String(s) if s.length() > 0 => Some(s)
    _ => None
  }
}

///|
/// Strictly extracts a non-empty text target ID from `ctx.payload` along a
/// `"payload.<field>"` (or nested JSON `"payload.<field>.<sub...>"`) dotted path.
/// Missing keys, empty strings, and non-text values (`Int`, `Float`, `Bool`, `Null`,
/// `Decimal`, `Bytes`, or non-string JSON) all return `None` (Fail-Closed).
fn extract_payload_strict_text_path(
  operation : String,
  ctx : InteractionContext,
  path : String,
) -> String? raise RuntimeError {
  if !path.has_prefix("payload.") || path.length() <= 8 {
    return None
  }
  let segs = split_dotted_path(path)
  if segs.length() < 2 || segs[0] != "payload" {
    return None
  }
  match ctx.payload.get(segs[1]) {
    None => None
    Some(val) =>
      if segs.length() == 2 {
        match val {
          @driver.SqlValue::Text(s) if s.length() > 0 => Some(s)
          _ => None
        }
      } else {
        match val {
          @driver.SqlValue::Text(raw_json) =>
            match json_of_context_item(operation, segs[1], raw_json) {
              Some(parsed) => lookup_json_nested_strict_string(parsed, segs, 2)
              None => None
            }
          _ => None
        }
      }
  }
}

///|
fn admission_json_to_sql_value(val : Json) -> @driver.SqlValue {
  match val {
    Null => @driver.SqlValue::Null
    True => @driver.SqlValue::Bool(true)
    False => @driver.SqlValue::Bool(false)
    String(s) => @driver.SqlValue::Text(s)
    Number(n, ..) => {
      let as_int = n.to_int64()
      if as_int.to_double() == n {
        @driver.SqlValue::Int(as_int)
      } else {
        @driver.SqlValue::Float(n)
      }
    }
    _ => @driver.SqlValue::Text(@text.json_text(val))
  }
}

///|
fn compile_admission_atom(
  field : String,
  op : @core.MatchOp,
) -> @storage.MatchExp raise RuntimeError {
  match op {
    @core.MatchOp::Eq(j) =>
      @storage.MatchExp::Eq(field, admission_json_to_sql_value(j.to_json()))
    @core.MatchOp::Ne(j) =>
      @storage.MatchExp::Ne(field, admission_json_to_sql_value(j.to_json()))
    @core.MatchOp::Gt(j) =>
      @storage.MatchExp::Gt(field, admission_json_to_sql_value(j.to_json()))
    @core.MatchOp::Gte(j) =>
      @storage.MatchExp::Gte(field, admission_json_to_sql_value(j.to_json()))
    @core.MatchOp::Lt(j) =>
      @storage.MatchExp::Lt(field, admission_json_to_sql_value(j.to_json()))
    @core.MatchOp::Lte(j) =>
      @storage.MatchExp::Lte(field, admission_json_to_sql_value(j.to_json()))
    @core.MatchOp::IsNull => @storage.MatchExp::IsNull(field)
    @core.MatchOp::IsNotNull => @storage.MatchExp::IsNotNull(field)
    @core.MatchOp::In(items) =>
      @storage.MatchExp::In(
        field,
        [
          for item in items => admission_json_to_sql_value(item.to_json())
        ],
      )
    @core.MatchOp::NotIn(items) =>
      @storage.MatchExp::Not(
        @storage.MatchExp::In(
          field,
          [
            for item in items => admission_json_to_sql_value(item.to_json())
          ],
        ),
      )
    @core.MatchOp::Contains(_)
    | @core.MatchOp::StartsWith(_)
    | @core.MatchOp::EndsWith(_) =>
      raise RuntimeError::Unsupported(
        "AdmissionSnapshot MatchLock does not support string pattern operator on '" +
        field +
        "'",
      )
  }
}

///|
fn compile_admission_bool_exp(
  exp : @core.BoolExp,
) -> @storage.MatchExp raise RuntimeError {
  match exp {
    @core.BoolExp::True => @storage.MatchExp::All
    @core.BoolExp::False => @storage.MatchExp::Not(@storage.MatchExp::All)
    @core.BoolExp::Not(inner) =>
      @storage.MatchExp::Not(compile_admission_bool_exp(inner))
    @core.BoolExp::And(l, r) =>
      @storage.MatchExp::And(
        compile_admission_bool_exp(l),
        compile_admission_bool_exp(r),
      )
    @core.BoolExp::Or(l, r) =>
      @storage.MatchExp::Or(
        compile_admission_bool_exp(l),
        compile_admission_bool_exp(r),
      )
    @core.BoolExp::Atom(atom) => {
      let segs = split_dotted_path(atom.key)
      if segs.length() == 1 {
        compile_admission_atom(atom.key, atom.op)
      } else {
        let leaf = segs[segs.length() - 1]
        let mut acc = compile_admission_atom(leaf, atom.op)
        let mut idx = segs.length() - 2
        while idx >= 0 {
          acc = @storage.MatchExp::RelationMatch(segs[idx], acc)
          idx = idx - 1
        }
        acc
      }
    }
    @core.BoolExp::FieldRef(lhs~, op~, rhs~) =>
      @storage.MatchExp::FieldRef(
        lhs,
        match op {
          @core.ScalarCompareOp::Eq => @storage.FieldRefOp::Eq
          @core.ScalarCompareOp::Ne => @storage.FieldRefOp::Ne
          @core.ScalarCompareOp::Gt => @storage.FieldRefOp::Gt
          @core.ScalarCompareOp::Gte => @storage.FieldRefOp::Gte
          @core.ScalarCompareOp::Lt => @storage.FieldRefOp::Lt
          @core.ScalarCompareOp::Lte => @storage.FieldRefOp::Lte
        },
        rhs,
      )
    @core.BoolExp::HierarchyMatch(
      parent_key~,
      root_id~,
      direction~,
      include_self~,
      max_depth~,
    ) =>
      @storage.MatchExp::HierarchyMatch(
        parent_key~,
        root_id=admission_json_to_sql_value(root_id.to_json()),
        direction~,
        include_self~,
        max_depth~,
      )
    @core.BoolExp::Exists(target_entity~, join_pairs~, filter~) =>
      @storage.MatchExp::Exists(
        target_entity~,
        join_pairs=[..join_pairs],
        filter=compile_admission_bool_exp(filter),
      )
    @core.BoolExp::NotExists(target_entity~, join_pairs~, filter~) =>
      @storage.MatchExp::NotExists(
        target_entity~,
        join_pairs=[..join_pairs],
        filter=compile_admission_bool_exp(filter),
      )
  }
}

///|
fn collect_condition_admission_locks(
  conds : @core.Conditions,
  out : Array[@core.AdmissionLockMode],
) -> Unit {
  match conds {
    @core.Conditions::Single(cond) =>
      match cond.admission_snapshot {
        Some(snap) =>
          for lock in snap.locks {
            out.push(lock)
          }
        None => ()
      }
    @core.Conditions::And(l, r) | @core.Conditions::Or(l, r) => {
      collect_condition_admission_locks(l, out)
      collect_condition_admission_locks(r, out)
    }
    @core.Conditions::Not(inner) =>
      collect_condition_admission_locks(inner, out)
  }
}

///|
fn collect_interaction_admission_locks(
  schema : @core.Schema,
  interaction : @core.Interaction,
) -> Array[@core.AdmissionLockMode] {
  let out : Array[@core.AdmissionLockMode] = []
  match interaction.admission_snapshot {
    Some(snap) =>
      for lock in snap.locks {
        out.push(lock)
      }
    None => ()
  }
  match schema.effective_conditions(interaction.name) {
    Some(conds) => collect_condition_admission_locks(conds, out)
    None => ()
  }
  out
}

///|
fn build_admission_attribute_query(
  attribute_query : ArrayView[String],
) -> @storage.AttributeQuery {
  if attribute_query.length() == 0 {
    return @storage.AttributeQuery::All
  }
  let fields : Array[String] = []
  let mut has_id = false
  let mut has_star = false
  for f in attribute_query {
    if is_wildcard_attr_token(f) {
      has_star = true
      fields.push("*")
    } else {
      if f == "id" {
        has_id = true
      }
      fields.push(f)
    }
  }
  if !has_id && !has_star {
    fields.push("id")
  }
  @storage.AttributeQuery::Fields(fields)
}

///|
priv struct PendingPointLock {
  topo_index : Int32
  base_entity : String
  query_entity : String
  is_view : Bool
  record_id : String
  mut snapshot_all : Bool
  snapshot_fields : Map[String, Bool]
  extra_verify_fields : Map[String, Bool]
}

///|
priv struct RelatedLockCheck {
  child_record_name : String
  child_id : String
  foreign_key_field : String
  expected_parent_id : String?
  preread_had_row : Bool
}

///|
fn extract_fk_id_from_record(
  rec : @storage.Record,
  fk_field : String,
) -> String? {
  match rec.get(fk_field) {
    Some(@driver.SqlValue::Text(s)) if s.length() > 0 => Some(s)
    Some(@driver.SqlValue::Int(i)) => Some(i.to_string())
    _ => None
  }
}

///|
fn resolve_admission_lock_base_entity(
  storage : @storage.ERStorage,
  record_name : String,
) -> (String, Bool) {
  match storage.table_map(@kernel.Cap::mint()).get_entity(record_name) {
    Some(m) => (m.entity_name, false)
    None =>
      match storage.table_map(@kernel.Cap::mint()).get_view(record_name) {
        Some(v) if v.is_entity_view() => (v.resolved_base_name, true)
        _ => (record_name, false)
      }
  }
}

///|
fn register_pending_point_lock(
  storage : @storage.ERStorage,
  topo_map : Map[String, Int32],
  default_topo_index : Int32,
  pending_map : Map[String, PendingPointLock],
  record_name : String,
  record_id : String,
  attribute_query : ArrayView[String],
  extra_verify_field : String?,
) -> Unit {
  let key = record_name + "\u0000" + record_id
  let entry = match pending_map.get(key) {
    Some(existing) => existing
    None => {
      let (base_entity, is_view) = resolve_admission_lock_base_entity(
        storage, record_name,
      )
      let topo_index = topo_map.get(base_entity).unwrap_or(default_topo_index)
      let created : PendingPointLock = {
        topo_index,
        base_entity,
        query_entity: record_name,
        is_view,
        record_id,
        snapshot_all: false,
        snapshot_fields: Map([]),
        extra_verify_fields: Map([]),
      }
      pending_map.set(key, created)
      created
    }
  }
  if attribute_query.length() == 0 {
    entry.snapshot_all = true
  } else {
    for f in attribute_query {
      if is_wildcard_attr_token(f) {
        entry.snapshot_all = true
      } else {
        entry.snapshot_fields.set(f, true)
      }
    }
    entry.snapshot_fields.set("id", true)
  }
  match extra_verify_field {
    Some(fk) => entry.extra_verify_fields.set(fk, true)
    None => ()
  }
}

///|
/// Acquires all declared `AdmissionSnapshot` locks (interaction-level and condition-level)
/// inside the active transaction using `FOR UPDATE` when supported by the driver, and seals
/// the resulting snapshot before condition guards execute.
///
/// All `RecordLock` and `RelatedRecordLock` targets are merged and locked in a single
/// global `(entity_creation_order, base_entity, record_id)` order matching `lock_records`
/// to prevent PostgreSQL AB-BA deadlocks, followed by post-lock foreign-key TOCTOU
/// re-verification and column projection trimming.
async fn acquire_admission_snapshot(
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  interaction : @core.Interaction,
  ctx : InteractionContext,
  use_for_update : Bool,
) -> AdmissionSnapshotView raise RuntimeError {
  let snapshot = AdmissionSnapshotView::new()
  let locks = collect_interaction_admission_locks(storage.schema, interaction)
  let creation_order = storage.entity_creation_order()
  let topo_map : Map[String, Int32] = Map([])
  for i = 0; i < creation_order.length(); i = i + 1 {
    topo_map.set(creation_order[i], i)
  }
  let default_topo_index = creation_order.length()

  let pending_map : Map[String, PendingPointLock] = Map([])
  let related_checks : Array[RelatedLockCheck] = []

  // Phase 1: Collect direct RecordLock targets and lightweight unlocked pre-read for RelatedRecordLock
  for lock in locks {
    match lock {
      @core.AdmissionLockMode::RecordLock(
        record_name~,
        id_path~,
        attribute_query~,
      ) =>
        match extract_context_path_string(interaction.name, ctx, id_path) {
          Some(target_id) =>
            register_pending_point_lock(
              storage,
              topo_map,
              default_topo_index,
              pending_map,
              record_name,
              target_id,
              attribute_query,
              None,
            )
          None => ()
        }
      @core.AdmissionLockMode::RelatedRecordLock(
        child_record_name~,
        child_id_path~,
        foreign_key_field~,
        parent_record_name~,
        child_attribute_query~,
        parent_attribute_query~,
      ) =>
        match
          extract_context_path_string(interaction.name, ctx, child_id_path) {
          Some(child_id) => {
            let preread_row = storage.find_one_in_tx(
              tx,
              child_record_name,
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(child_id)),
              query=@storage.AttributeQuery::Fields(["id", foreign_key_field]),
              for_update=false,
            ) catch {
              err => raise RuntimeError::Storage(err)
            }
            let (preread_had_row, expected_parent_id) = match preread_row {
              Some(rec) =>
                (true, extract_fk_id_from_record(rec, foreign_key_field))
              None => (false, None)
            }
            register_pending_point_lock(
              storage,
              topo_map,
              default_topo_index,
              pending_map,
              child_record_name,
              child_id,
              child_attribute_query,
              Some(foreign_key_field),
            )
            match expected_parent_id {
              Some(parent_id) =>
                register_pending_point_lock(
                  storage,
                  topo_map,
                  default_topo_index,
                  pending_map,
                  parent_record_name,
                  parent_id,
                  parent_attribute_query,
                  None,
                )
              None => ()
            }
            related_checks.push({
              child_record_name,
              child_id,
              foreign_key_field,
              expected_parent_id,
              preread_had_row,
            })
          }
          None => ()
        }
      @core.AdmissionLockMode::MatchLock(..)
      | @core.AdmissionLockMode::HierarchyLock(..) => ()
    }
  }

  // Phase 2: Sort all merged point-lock targets in global topological lock order and acquire FOR UPDATE
  let ordered_targets : Array[PendingPointLock] = []
  pending_map.each(fn(_k, v) { ordered_targets.push(v) })
  ordered_targets.sort_by(fn(a, b) {
    if a.topo_index != b.topo_index {
      a.topo_index.compare(b.topo_index)
    } else {
      let base_cmp = a.base_entity.lexical_compare(b.base_entity)
      if base_cmp != 0 {
        base_cmp
      } else {
        let id_cmp = a.record_id.lexical_compare(b.record_id)
        if id_cmp != 0 {
          id_cmp
        } else if a.is_view != b.is_view {
          if !a.is_view {
            -1
          } else {
            1
          }
        } else {
          a.query_entity.lexical_compare(b.query_entity)
        }
      }
    }
  })

  let locked_rows : Map[String, @storage.Record] = Map([])
  for target in ordered_targets {
    let fetch_query = if target.snapshot_all {
      @storage.AttributeQuery::All
    } else {
      let fields : Array[String] = []
      let seen : Map[String, Bool] = Map([])
      target.snapshot_fields.each(fn(k, _) {
        if !seen.contains(k) {
          seen.set(k, true)
          fields.push(k)
        }
      })
      target.extra_verify_fields.each(fn(k, _) {
        if !seen.contains(k) {
          seen.set(k, true)
          fields.push(k)
        }
      })
      if !seen.contains("id") {
        fields.push("id")
      }
      @storage.AttributeQuery::Fields(fields)
    }
    let row = storage.find_one_in_tx(
      tx,
      target.query_entity,
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(target.record_id)),
      query=fetch_query,
      for_update=use_for_update,
    ) catch {
      err => raise RuntimeError::Storage(err)
    }
    match row {
      Some(rec) =>
        locked_rows.set(target.query_entity + "\u0000" + target.record_id, rec)
      None => ()
    }
  }

  // Phase 3: Post-lock foreign-key TOCTOU verification
  for chk in related_checks {
    let child_key = chk.child_record_name + "\u0000" + chk.child_id
    match locked_rows.get(child_key) {
      Some(locked_child) => {
        let actual_parent_id = extract_fk_id_from_record(
          locked_child,
          chk.foreign_key_field,
        )
        if actual_parent_id != chk.expected_parent_id {
          raise RuntimeError::RetryableWriteConflict(
            reason="AdmissionSnapshot RelatedRecordLock foreign key drift detected on '" +
              chk.child_record_name +
              "' id='" +
              chk.child_id +
              "' field='" +
              chk.foreign_key_field +
              "'",
          )
        }
      }
      None =>
        if chk.preread_had_row {
          raise RuntimeError::RetryableWriteConflict(
            reason="AdmissionSnapshot RelatedRecordLock child record disappeared concurrently on '" +
              chk.child_record_name +
              "' id='" +
              chk.child_id +
              "'",
          )
        }
    }
  }

  // Phase 4: Trim temporarily fetched FK verification columns and populate snapshot
  for target in ordered_targets {
    let key = target.query_entity + "\u0000" + target.record_id
    match locked_rows.get(key) {
      Some(rec) => {
        let projected = if target.snapshot_all {
          rec
        } else {
          let mut needs_trim = false
          target.extra_verify_fields.each(fn(k, _) {
            if !target.snapshot_fields.contains(k) {
              needs_trim = true
            }
          })
          if needs_trim {
            let trimmed_fields : Map[String, @driver.SqlValue] = Map([])
            rec.fields.each(fn(k, v) {
              if target.snapshot_fields.contains(k) {
                trimmed_fields.set(k, v)
              }
            })
            @storage.Record::new(fields=trimmed_fields, relations=rec.relations)
          } else {
            rec
          }
        }
        snapshot.put(target.query_entity, projected)
      }
      None => ()
    }
  }

  // Phase 5: Execute predicate-based MatchLock and recursive HierarchyLock entries
  for lock in locks {
    match lock {
      @core.AdmissionLockMode::RecordLock(..)
      | @core.AdmissionLockMode::RelatedRecordLock(..) => ()
      @core.AdmissionLockMode::MatchLock(
        record_name~,
        match_exp~,
        attribute_query~,
      ) => {
        let storage_match = compile_admission_bool_exp(match_exp)
        let query = build_admission_attribute_query(attribute_query)
        let lock_mode = if use_for_update {
          Some(@storage.RowLockMode::ForUpdate)
        } else {
          None
        }
        let rows = storage.find_in_tx(
          tx,
          record_name,
          match_exp=storage_match,
          query~,
          for_update=use_for_update,
          lock_mode~,
        ) catch {
          err => raise RuntimeError::Storage(err)
        }
        for rec in rows {
          snapshot.put(record_name, rec)
        }
      }
      @core.AdmissionLockMode::HierarchyLock(
        record_name~,
        parent_key~,
        root_id_path~,
        direction~,
        include_self~,
        max_depth~,
        attribute_query~,
      ) =>
        match extract_context_path_string(interaction.name, ctx, root_id_path) {
          Some(root_id) => {
            let storage_match = @storage.MatchExp::HierarchyMatch(
              parent_key~,
              root_id=@driver.SqlValue::Text(root_id),
              direction~,
              include_self~,
              max_depth~,
            )
            let query = build_admission_attribute_query(attribute_query)
            let lock_mode = if use_for_update {
              Some(@storage.RowLockMode::ForUpdate)
            } else {
              None
            }
            let rows = storage.find_in_tx(
              tx,
              record_name,
              match_exp=storage_match,
              query~,
              for_update=use_for_update,
              lock_mode~,
            ) catch {
              err => raise RuntimeError::Storage(err)
            }
            for rec in rows {
              snapshot.put(record_name, rec)
            }
          }
          None => ()
        }
    }
  }
  snapshot.seal()
  snapshot
}
