///|
/// Read-only snapshot of rows locked before admission condition evaluation (`D-05`).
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
fn lookup_json_nested_string(
  raw_json : String,
  segments : Array[String],
  start_idx : Int32,
) -> String? {
  let parsed = @json.parse(raw_json) catch { _ => return None }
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
  val : @driver.SqlValue,
  rest_segments : Array[String],
  start_idx : Int32,
) -> String? {
  if start_idx < rest_segments.length() {
    match val {
      @driver.SqlValue::Text(s) =>
        lookup_json_nested_string(s, rest_segments, start_idx)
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
  ctx : InteractionContext,
  path : String,
) -> String? {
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
      Some(v) => sql_value_to_path_string(v, segs, 2)
      None => None
    }
  } else if segs[0] == "metadata" && segs.length() >= 2 {
    match ctx.metadata.get(segs[1]) {
      Some(v) => sql_value_to_path_string(v, segs, 2)
      None => None
    }
  } else {
    match ctx.payload.get(segs[0]) {
      Some(v) => sql_value_to_path_string(v, segs, 1)
      None =>
        match ctx.metadata.get(segs[0]) {
          Some(v) => sql_value_to_path_string(v, segs, 1)
          None => None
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
    _ => @driver.SqlValue::Text(val.stringify())
  }
}

///|
fn compile_admission_atom(
  field : String,
  op : @core.MatchOp,
) -> @storage.MatchExp raise RuntimeError {
  match op {
    @core.MatchOp::Eq(j) =>
      @storage.MatchExp::Eq(field, admission_json_to_sql_value(j))
    @core.MatchOp::Ne(j) =>
      @storage.MatchExp::Ne(field, admission_json_to_sql_value(j))
    @core.MatchOp::Gt(j) =>
      @storage.MatchExp::Gt(field, admission_json_to_sql_value(j))
    @core.MatchOp::Gte(j) =>
      @storage.MatchExp::Gte(field, admission_json_to_sql_value(j))
    @core.MatchOp::Lt(j) =>
      @storage.MatchExp::Lt(field, admission_json_to_sql_value(j))
    @core.MatchOp::Lte(j) =>
      @storage.MatchExp::Lte(field, admission_json_to_sql_value(j))
    @core.MatchOp::IsNull => @storage.MatchExp::IsNull(field)
    @core.MatchOp::IsNotNull => @storage.MatchExp::IsNotNull(field)
    @core.MatchOp::In(items) =>
      @storage.MatchExp::In(field, items.map(admission_json_to_sql_value))
    @core.MatchOp::NotIn(items) =>
      @storage.MatchExp::Not(
        @storage.MatchExp::In(field, items.map(admission_json_to_sql_value)),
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
    @core.BoolExp::HierarchyMatch(
      parent_key~,
      root_id~,
      direction~,
      include_self~,
      max_depth~,
    ) =>
      @storage.MatchExp::HierarchyMatch(
        parent_key~,
        root_id=admission_json_to_sql_value(root_id),
        direction~,
        include_self~,
        max_depth~,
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
  attribute_query : Array[String],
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
/// Acquires all declared `AdmissionSnapshot` locks (interaction-level and condition-level)
/// inside the active transaction using `FOR UPDATE` when supported by the driver, and seals
/// the resulting snapshot before condition guards execute.
async fn acquire_admission_snapshot(
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  interaction : @core.Interaction,
  ctx : InteractionContext,
  use_for_update : Bool,
) -> AdmissionSnapshotView raise RuntimeError {
  let snapshot = AdmissionSnapshotView::new()
  let locks = collect_interaction_admission_locks(storage.schema, interaction)
  for lock in locks {
    match lock {
      @core.AdmissionLockMode::RecordLock(
        record_name~,
        id_path~,
        attribute_query~,
      ) =>
        match extract_context_path_string(ctx, id_path) {
          Some(target_id) => {
            let query = build_admission_attribute_query(attribute_query)
            let row = storage.find_one_in_tx(
              tx,
              record_name,
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(target_id)),
              query~,
              for_update=use_for_update,
            ) catch {
              err => raise RuntimeError::Storage(err)
            }
            match row {
              Some(rec) => snapshot.put(record_name, rec)
              None => ()
            }
          }
          None => ()
        }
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
        match extract_context_path_string(ctx, root_id_path) {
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
