///|
/// Built-in `Transform` computation handle supporting both `DataTrack`
/// (stateful projection with transactional `_RealDictionary_` alignment and
/// orphan cleanup across `Entity`, `Relation` (`JoinTable` & `InlineForeignKey`),
/// and `Property` scopes) and `EventTrack` (deduplicated event-driven projection).
pub struct TransformHandle {
  priv handle_id : String
  priv target_scope : @runtime.ComputationTarget
  priv spec : @core.TransformSpec
  priv table_map : @storage.EntityToTableMap?
  trace : ExecutionTrace
  priv callbacks : ComputationCallbacks?
}

///|
fn TransformHandle::from_table_map(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.TransformSpec,
  table_map : @storage.EntityToTableMap?,
  trace : ExecutionTrace,
  callbacks : ComputationCallbacks?,
) -> TransformHandle {
  { handle_id: id, target_scope: target, spec, table_map, trace, callbacks, }
}

///|
pub fn TransformHandle::new(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.TransformSpec,
  schema~ : @core.Schema? = None,
  trace~ : ExecutionTrace? = None,
  callbacks~ : ComputationCallbacks? = None,
) -> TransformHandle {
  let table_map = match schema {
    Some(s) => Some(@storage.EntityToTableMap::from_schema(s))
    None => None
  }
  let resolved_trace = match trace {
    Some(t) => t
    None => ExecutionTrace::new()
  }
  TransformHandle::from_table_map(
    id, target, spec, table_map, resolved_trace, callbacks,
  )
}

///|
fn tf_source_state_key(handle_id : String, source_id : String) -> String {
  "__axiom_tf__:" + handle_id + ":" + source_id
}

///|
fn tf_source_index_key(handle_id : String) -> String {
  "__axiom_tf_idx__:" + handle_id
}

///|
priv struct TfTrackedEntityEntry {
  index : Int32
  id : String
}

///|
priv struct TfTrackedRelationEntry {
  index : Int32
  link_id : String
  source_id : String
  target_id : String
}

///|
fn serialize_string_array_json(items : Array[String]) -> String {
  let arr : Array[Json] = []
  for item in items {
    arr.push(Json::string(item))
  }
  Json::array(arr).stringify()
}

///|
fn parse_string_array_json(raw : String) -> Array[String] {
  let parsed = @json.parse(raw) catch { _ => return [] }
  match parsed {
    Array(items) => {
      let out : Array[String] = []
      for item in items {
        match item {
          String(s) if s.length() > 0 => push_unique_str(out, s)
          _ => ()
        }
      }
      out
    }
    _ => []
  }
}

///|
fn serialize_tf_entity_entries(entries : Array[TfTrackedEntityEntry]) -> String {
  let arr : Array[Json] = []
  for e in entries {
    let obj : Map[String, Json] = Map([
      ("index", Json::number(e.index.to_double())),
      ("id", Json::string(e.id)),
    ])
    arr.push(Json::object(obj))
  }
  Json::array(arr).stringify()
}

///|
fn parse_tf_entity_entries(raw : String) -> Array[TfTrackedEntityEntry] {
  let parsed = @json.parse(raw) catch { _ => return [] }
  match parsed {
    Array(items) => {
      let out : Array[TfTrackedEntityEntry] = []
      for item in items {
        match item {
          Object(obj) =>
            match (obj.get("index"), obj.get("id")) {
              (Some(Number(idx, ..)), Some(String(id))) if id.length() > 0 =>
                out.push({ index: idx.to_int(), id, })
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
fn serialize_tf_relation_entries(
  entries : Array[TfTrackedRelationEntry],
) -> String {
  let arr : Array[Json] = []
  for e in entries {
    let obj : Map[String, Json] = Map([
      ("index", Json::number(e.index.to_double())),
      ("link_id", Json::string(e.link_id)),
      ("source_id", Json::string(e.source_id)),
      ("target_id", Json::string(e.target_id)),
    ])
    arr.push(Json::object(obj))
  }
  Json::array(arr).stringify()
}

///|
fn parse_tf_relation_entries(raw : String) -> Array[TfTrackedRelationEntry] {
  let parsed = @json.parse(raw) catch { _ => return [] }
  match parsed {
    Array(items) => {
      let out : Array[TfTrackedRelationEntry] = []
      for item in items {
        match item {
          Object(obj) =>
            match
              (
                obj.get("index"),
                obj.get("link_id"),
                obj.get("source_id"),
                obj.get("target_id"),
              ) {
              (
                Some(Number(idx, ..)),
                Some(String(link_id)),
                Some(String(source_id)),
                Some(String(target_id)),
              ) =>
                out.push({ index: idx.to_int(), link_id, source_id, target_id, })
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
async fn read_tf_source_index(
  ctx : @runtime.ComputationContext,
  handle_id : String,
) -> Array[String] raise @runtime.RuntimeError {
  match ctx.get_global_value(tf_source_index_key(handle_id)) {
    Some(@driver.SqlValue::Text(raw)) => parse_string_array_json(raw)
    _ => []
  }
}

///|
async fn write_tf_source_index(
  ctx : @runtime.ComputationContext,
  handle_id : String,
  source_ids : Array[String],
) -> Unit raise @runtime.RuntimeError {
  let val = if source_ids.length() == 0 {
    @driver.SqlValue::Null
  } else {
    @driver.SqlValue::Text(serialize_string_array_json(source_ids))
  }
  set_internal_state_in_tx(ctx, tf_source_index_key(handle_id), val)
}

///|
async fn update_tf_source_index_entry(
  ctx : @runtime.ComputationContext,
  handle_id : String,
  source_id : String,
  present : Bool,
) -> Unit raise @runtime.RuntimeError {
  let cur = read_tf_source_index(ctx, handle_id)
  if present {
    if !cur.contains(source_id) {
      cur.push(source_id)
      write_tf_source_index(ctx, handle_id, cur)
    }
  } else if cur.contains(source_id) {
    let next : Array[String] = []
    for s in cur {
      if s != source_id {
        next.push(s)
      }
    }
    write_tf_source_index(ctx, handle_id, next)
  }
}

///|
async fn read_tf_entity_entries(
  ctx : @runtime.ComputationContext,
  handle_id : String,
  source_id : String,
) -> Array[TfTrackedEntityEntry] raise @runtime.RuntimeError {
  match ctx.get_global_value(tf_source_state_key(handle_id, source_id)) {
    Some(@driver.SqlValue::Text(raw)) => parse_tf_entity_entries(raw)
    _ => []
  }
}

///|
async fn write_tf_entity_entries(
  ctx : @runtime.ComputationContext,
  handle_id : String,
  source_id : String,
  entries : Array[TfTrackedEntityEntry],
) -> Unit raise @runtime.RuntimeError {
  let val = if entries.length() == 0 {
    @driver.SqlValue::Null
  } else {
    @driver.SqlValue::Text(serialize_tf_entity_entries(entries))
  }
  set_internal_state_in_tx(ctx, tf_source_state_key(handle_id, source_id), val)
}

///|
async fn read_tf_relation_entries(
  ctx : @runtime.ComputationContext,
  handle_id : String,
  source_id : String,
) -> Array[TfTrackedRelationEntry] raise @runtime.RuntimeError {
  match ctx.get_global_value(tf_source_state_key(handle_id, source_id)) {
    Some(@driver.SqlValue::Text(raw)) => parse_tf_relation_entries(raw)
    _ => []
  }
}

///|
async fn write_tf_relation_entries(
  ctx : @runtime.ComputationContext,
  handle_id : String,
  source_id : String,
  entries : Array[TfTrackedRelationEntry],
) -> Unit raise @runtime.RuntimeError {
  let val = if entries.length() == 0 {
    @driver.SqlValue::Null
  } else {
    @driver.SqlValue::Text(serialize_tf_relation_entries(entries))
  }
  set_internal_state_in_tx(ctx, tf_source_state_key(handle_id, source_id), val)
}

///|
fn TransformHandle::require_data_fn(
  self : TransformHandle,
) -> TransformDataFn raise @runtime.RuntimeError {
  match self.callbacks {
    Some(cbs) =>
      match cbs.get_transform_data(self.spec.callback_name) {
        Some(f) => f
        None =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=self.handle_id,
            message="unregistered Transform DataTrack callback: " +
              self.spec.callback_name,
          )
      }
    None =>
      raise @runtime.RuntimeError::ComputationFailed(
        computation=self.handle_id,
        message="unregistered Transform DataTrack callback: " +
          self.spec.callback_name,
      )
  }
}

///|
fn TransformHandle::require_property_fn(
  self : TransformHandle,
) -> TransformPropertyFn raise @runtime.RuntimeError {
  match self.callbacks {
    Some(cbs) =>
      match cbs.get_transform_property(self.spec.callback_name) {
        Some(f) => f
        None =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=self.handle_id,
            message="unregistered Transform DataTrack property callback: " +
              self.spec.callback_name,
          )
      }
    None =>
      raise @runtime.RuntimeError::ComputationFailed(
        computation=self.handle_id,
        message="unregistered Transform DataTrack property callback: " +
          self.spec.callback_name,
      )
  }
}

///|
fn TransformHandle::require_event_fn(
  self : TransformHandle,
) -> TransformEventFn raise @runtime.RuntimeError {
  match self.callbacks {
    Some(cbs) =>
      match cbs.get_transform_event(self.spec.callback_name) {
        Some(f) => f
        None =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=self.handle_id,
            message="unregistered Transform EventTrack callback: " +
              self.spec.callback_name,
          )
      }
    None =>
      raise @runtime.RuntimeError::ComputationFailed(
        computation=self.handle_id,
        message="unregistered Transform EventTrack callback: " +
          self.spec.callback_name,
      )
  }
}

///|
fn TransformHandle::require_event_property_fn(
  self : TransformHandle,
) -> TransformEventPropertyFn raise @runtime.RuntimeError {
  match self.callbacks {
    Some(cbs) =>
      match cbs.get_transform_event_property(self.spec.callback_name) {
        Some(f) => f
        None =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=self.handle_id,
            message="unregistered Transform EventTrack property callback: " +
              self.spec.callback_name,
          )
      }
    None =>
      raise @runtime.RuntimeError::ComputationFailed(
        computation=self.handle_id,
        message="unregistered Transform EventTrack property callback: " +
          self.spec.callback_name,
      )
  }
}

///|
fn map_differs_from_record(
  patch : Map[String, @driver.SqlValue],
  existing : @storage.Record,
) -> Bool {
  let mut diff = false
  patch.each(fn(k, v) { if existing.get(k) != Some(v) { diff = true } })
  diff
}

///|
async fn TransformHandle::align_entity_source(
  self : TransformHandle,
  ctx : @runtime.ComputationContext,
  target_entity : String,
  source_id : String,
  outputs : Array[TransformRowOutput],
  emitted : Array[@storage.RecordMutationEvent],
) -> Bool raise @runtime.RuntimeError {
  let desired_rows : Array[Map[String, @driver.SqlValue]] = []
  for item in outputs {
    match item {
      TransformRowOutput::EntityRow(fields) => desired_rows.push(fields)
      TransformRowOutput::RelationLink(..) =>
        raise @runtime.RuntimeError::ComputationFailed(
          computation=self.handle_id,
          message="Transform targeting Entity '" +
            target_entity +
            "' received RelationLink output",
        )
    }
  }
  let old_entries = read_tf_entity_entries(ctx, self.handle_id, source_id)
  let old_by_idx : Map[Int32, String] = Map([])
  for e in old_entries {
    old_by_idx.set(e.index, e.id)
  }
  let next_entries : Array[TfTrackedEntityEntry] = []
  for i = 0; i < desired_rows.length(); i = i + 1 {
    let fields = desired_rows[i]
    match old_by_idx.get(i) {
      Some(existing_id) => {
        old_by_idx.remove(i)
        let existing_rec = ctx.find_one(
          target_entity,
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(existing_id)),
        )
        match existing_rec {
          Some(rec) => {
            // Identity is preserved on in-place update; strip top-level `id`.
            let patch : Map[String, @driver.SqlValue] = Map([])
            fields.each(fn(k, v) { if k != "id" { patch.set(k, v) } })
            if patch.length() > 0 && map_differs_from_record(patch, rec) {
              let _ = ctx.storage.update_in_tx(
                ctx.tx,
                target_entity,
                @storage.MatchExp::Eq("id", @driver.SqlValue::Text(existing_id)),
                patch,
                emitted,
              ) catch {
                err => raise @runtime.RuntimeError::Storage(err)
              }
            }
            next_entries.push({ index: i, id: existing_id, })
          }
          None => {
            let created = ctx.storage.create_in_tx(
              ctx.tx,
              target_entity,
              fields,
              emitted,
            ) catch {
              err => raise @runtime.RuntimeError::Storage(err)
            }
            next_entries.push({ index: i, id: created.id().unwrap_or(""), })
          }
        }
      }
      None => {
        let created = ctx.storage.create_in_tx(
          ctx.tx,
          target_entity,
          fields,
          emitted,
        ) catch {
          err => raise @runtime.RuntimeError::Storage(err)
        }
        next_entries.push({ index: i, id: created.id().unwrap_or(""), })
      }
    }
  }
  // Delete all orphan derived rows no longer produced by this source
  let orphan_ids : Array[String] = []
  for e in old_entries {
    if old_by_idx.contains(e.index) {
      orphan_ids.push(e.id)
    }
  }
  for oid in orphan_ids {
    let _ = ctx.storage.delete_in_tx(
      ctx.tx,
      target_entity,
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(oid)),
      emitted,
    ) catch {
      err => raise @runtime.RuntimeError::Storage(err)
    }
  }
  write_tf_entity_entries(ctx, self.handle_id, source_id, next_entries)
  next_entries.length() > 0
}

///|
fn relation_endpoints_match(
  s1 : String,
  t1 : String,
  s2 : String,
  t2 : String,
  is_symmetric : Bool,
) -> Bool {
  (s1 == s2 && t1 == t2) || (is_symmetric && s1 == t2 && t1 == s2)
}

///|
/// 3-phase alignment for `Relation`-targeted `DataTrack` `Transform` supporting
/// both `JoinTable` and `InlineForeignKey` layouts (`N-01`):
/// 1. Match retained edges by endpoints (preferring same index),
/// 2. Delete all removed/orphan edges first via `delete_relation_in_tx(s, t)`,
/// 3. Update retained join-table edge properties in place or create new edges.
async fn TransformHandle::align_relation_source(
  self : TransformHandle,
  ctx : @runtime.ComputationContext,
  target_relation : String,
  source_id : String,
  outputs : Array[TransformRowOutput],
  emitted : Array[@storage.RecordMutationEvent],
) -> Bool raise @runtime.RuntimeError {
  let desired_links : Array[(String, String, Map[String, @driver.SqlValue])] = []
  for item in outputs {
    match item {
      TransformRowOutput::RelationLink(source_id=s, target_id=t, properties=p) =>
        desired_links.push((s, t, p))
      TransformRowOutput::EntityRow(_) =>
        raise @runtime.RuntimeError::ComputationFailed(
          computation=self.handle_id,
          message="Transform targeting Relation '" +
            target_relation +
            "' received EntityRow output",
        )
    }
  }
  let tm = ctx.storage.table_map
  let is_inline_fk = inline_fk_host_info(Some(tm), target_relation) is Some(_)
  let base_rel = tm.resolve_base_relation_name(target_relation)
  let is_symmetric = match tm.get_relation(base_rel) {
    Some(rm) => rm.is_symmetric && rm.source_entity == rm.target_entity
    None => false
  }
  let old_entries = read_tf_relation_entries(ctx, self.handle_id, source_id)
  let old_matched : Array[Bool] = Array::make(old_entries.length(), false)
  let retained_for_new : Array[TfTrackedRelationEntry?] = Array::make(
    desired_links.length(),
    None,
  )

  // Phase 1a: exact index + endpoint match
  for i = 0; i < desired_links.length(); i = i + 1 {
    let (ns, nt, _np) = desired_links[i]
    for j = 0; j < old_entries.length(); j = j + 1 {
      if !old_matched[j] &&
        old_entries[j].index == i &&
        relation_endpoints_match(
          old_entries[j].source_id,
          old_entries[j].target_id,
          ns,
          nt,
          is_symmetric,
        ) {
        old_matched[j] = true
        retained_for_new[i] = Some(old_entries[j])
        break
      }
    }
  }
  // Phase 1b: any remaining unmatched endpoint match (handles array reordering cleanly)
  for i = 0; i < desired_links.length(); i = i + 1 {
    if retained_for_new[i] is Some(_) {
      continue
    }
    let (ns, nt, _np) = desired_links[i]
    for j = 0; j < old_entries.length(); j = j + 1 {
      if !old_matched[j] &&
        relation_endpoints_match(
          old_entries[j].source_id,
          old_entries[j].target_id,
          ns,
          nt,
          is_symmetric,
        ) {
        old_matched[j] = true
        retained_for_new[i] = Some(old_entries[j])
        break
      }
    }
  }

  // Phase 2: delete removed / orphan edges first (prevents FK overwrite collisions on InlineForeignKey)
  for j = 0; j < old_entries.length(); j = j + 1 {
    if !old_matched[j] {
      let old = old_entries[j]
      let _ = ctx.storage.delete_relation_in_tx(
        ctx.tx,
        target_relation,
        old.source_id,
        old.target_id,
        emitted,
      ) catch {
        err => raise @runtime.RuntimeError::Storage(err)
      }
    }
  }

  // Phase 3: update retained edges or insert new edges
  let next_entries : Array[TfTrackedRelationEntry] = []
  for i = 0; i < desired_links.length(); i = i + 1 {
    let (ns, nt, nprops) = desired_links[i]
    match retained_for_new[i] {
      Some(old) =>
        if is_inline_fk {
          let existing = ctx.find_relations(
            target_relation,
            source_id=Some(ns),
            target_id=Some(nt),
          )
          if existing.length() == 0 {
            let _ = ctx.storage.create_relation_in_tx(
              ctx.tx,
              target_relation,
              ns,
              nt,
              emitted,
              properties=nprops,
            ) catch {
              err => raise @runtime.RuntimeError::Storage(err)
            }
          }
          next_entries.push({
            index: i,
            link_id: "",
            source_id: ns,
            target_id: nt,
          })
        } else {
          let existing_opt = if old.link_id.length() > 0 {
            ctx.find_relation_by_id(target_relation, old.link_id)
          } else {
            None
          }
          match existing_opt {
            Some(existing_link) => {
              if nprops.length() > 0 &&
                map_differs_from_record(nprops, existing_link) {
                let _ = ctx.storage.update_relation_by_id_in_tx(
                  ctx.tx,
                  target_relation,
                  old.link_id,
                  nprops,
                  emitted,
                ) catch {
                  err => raise @runtime.RuntimeError::Storage(err)
                }
              }
              next_entries.push({
                index: i,
                link_id: old.link_id,
                source_id: ns,
                target_id: nt,
              })
            }
            None => {
              let created = ctx.storage.create_relation_in_tx(
                ctx.tx,
                target_relation,
                ns,
                nt,
                emitted,
                properties=nprops,
              ) catch {
                err => raise @runtime.RuntimeError::Storage(err)
              }
              next_entries.push({
                index: i,
                link_id: created.id().unwrap_or(""),
                source_id: ns,
                target_id: nt,
              })
            }
          }
        }
      None => {
        let created = ctx.storage.create_relation_in_tx(
          ctx.tx,
          target_relation,
          ns,
          nt,
          emitted,
          properties=nprops,
        ) catch {
          err => raise @runtime.RuntimeError::Storage(err)
        }
        let lid = if is_inline_fk { "" } else { created.id().unwrap_or("") }
        next_entries.push({
          index: i,
          link_id: lid,
          source_id: ns,
          target_id: nt,
        })
      }
    }
  }

  write_tf_relation_entries(ctx, self.handle_id, source_id, next_entries)
  next_entries.length() > 0
}

///|
async fn TransformHandle::load_data_source_records(
  _self : TransformHandle,
  ctx : @runtime.ComputationContext,
  record_name : String,
  attribute_query : Array[String],
) -> Array[@storage.Record] raise @runtime.RuntimeError {
  if ctx.storage.table_map.is_relation_or_relation_view(record_name) {
    let links = ctx.find_relations(record_name)
    hydrate_relation_records_in_tx(ctx, record_name, links, attribute_query)
  } else {
    let q = build_entity_attribute_query(
      ctx.storage.table_map,
      record_name,
      attribute_query,
    )
    ctx.find_records(record_name, query=q)
  }
}

///|
async fn TransformHandle::load_single_data_source_record(
  _self : TransformHandle,
  ctx : @runtime.ComputationContext,
  record_name : String,
  record_id : String,
  attribute_query : Array[String],
) -> @storage.Record? raise @runtime.RuntimeError {
  if ctx.storage.table_map.is_relation_or_relation_view(record_name) {
    match ctx.find_relation_by_id(record_name, record_id) {
      Some(link) => {
        let hydrated = hydrate_relation_records_in_tx(
          ctx,
          record_name,
          [link],
          attribute_query,
        )
        if hydrated.length() > 0 {
          Some(hydrated[0])
        } else {
          None
        }
      }
      None => None
    }
  } else {
    let q = build_entity_attribute_query(
      ctx.storage.table_map,
      record_name,
      attribute_query,
    )
    ctx.find_one(
      record_name,
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(record_id)),
      query=q,
    )
  }
}

///|
pub impl @runtime.ComputationHandle for TransformHandle with fn id(self) {
  self.handle_id
}

///|
pub impl @runtime.ComputationHandle for TransformHandle with fn target(self) {
  self.target_scope
}

///|
pub impl @runtime.ComputationHandle for TransformHandle with fn kind(self) {
  match self.spec.track {
    @core.TransformTrack::DataTrack(..) => @runtime.ComputationKind::DataBased
    @core.TransformTrack::EventTrack(..) => @runtime.ComputationKind::EventBased
  }
}

///|
pub impl @runtime.ComputationHandle for TransformHandle with fn data_dep_sources(
  self,
) {
  match self.spec.track {
    @core.TransformTrack::EventTrack(..) => []
    @core.TransformTrack::DataTrack(record_name~, attribute_query~) => {
      let out : Array[String] = []
      collect_record_path_dep_sources(
        self.target_scope,
        self.table_map,
        record_name,
        attribute_query,
        RootSubMode::FullRecord,
        out,
      )
      out
    }
  }
}

///|
pub impl @runtime.ComputationHandle for TransformHandle with fn event_dep_sources(
  self,
) {
  match self.spec.track {
    @core.TransformTrack::DataTrack(..) => []
    @core.TransformTrack::EventTrack(event_deps~) =>
      collect_event_dep_sources(event_deps)
  }
}

///|
pub impl @runtime.ComputationHandle for TransformHandle with fn event_interaction_names(
  self,
) {
  match self.spec.track {
    @core.TransformTrack::DataTrack(..) => []
    @core.TransformTrack::EventTrack(event_deps~) =>
      collect_event_dep_interaction_names(event_deps)
  }
}

///|
pub impl @runtime.ComputationHandle for TransformHandle with fn plan_incremental(
  self,
  event,
) {
  match self.spec.track {
    @core.TransformTrack::EventTrack(..) => {
      self.trace.record_skip()
      @runtime.IncrementalPlan::Skip(
        "EventTrack Transform executes via apply_event",
      )
    }
    @core.TransformTrack::DataTrack(record_name~, attribute_query~) =>
      match self.target_scope {
        @runtime.ComputationTarget::Property(..)
        | @runtime.ComputationTarget::Properties(..) => {
          let (eff_deps, eff_aq) = transform_data_track_as_deps(
            self.target_scope,
            record_name,
            attribute_query,
          )
          match
            classify_data_dep_event_impact(
              self.target_scope,
              self.table_map,
              eff_deps,
              eff_aq,
              event,
            ) {
            DataDepEventImpact::Irrelevant => {
              self.trace.record_skip()
              @runtime.IncrementalPlan::Skip("unrelated event for Transform")
            }
            DataDepEventImpact::SingleHost(_) =>
              @runtime.IncrementalPlan::Incremental([], false)
            DataDepEventImpact::AllHosts =>
              @runtime.IncrementalPlan::FullRecompute(
                "Transform property dependency affects multiple hosts",
              )
          }
        }
        @runtime.ComputationTarget::Global(_) => {
          let (eff_deps, eff_aq) = transform_data_track_as_deps(
            self.target_scope,
            record_name,
            attribute_query,
          )
          match
            classify_data_dep_event_impact(
              self.target_scope,
              self.table_map,
              eff_deps,
              eff_aq,
              event,
            ) {
            DataDepEventImpact::Irrelevant => {
              self.trace.record_skip()
              @runtime.IncrementalPlan::Skip("unrelated record mutation")
            }
            DataDepEventImpact::SingleHost(_) | DataDepEventImpact::AllHosts =>
              @runtime.IncrementalPlan::FullRecompute(
                "Global DataTrack Transform recomputes full value",
              )
          }
        }
        @runtime.ComputationTarget::Entity(_)
        | @runtime.ComputationTarget::Relation(_) => {
          if inline_fk_host_info(self.table_map, record_name) is Some(_) {
            let (eff_deps, eff_aq) = transform_data_track_as_deps(
              self.target_scope,
              record_name,
              attribute_query,
            )
            match
              classify_data_dep_event_impact(
                self.target_scope,
                self.table_map,
                eff_deps,
                eff_aq,
                event,
              ) {
              DataDepEventImpact::Irrelevant => {
                self.trace.record_skip()
                return @runtime.IncrementalPlan::Skip(
                  "unrelated record mutation",
                )
              }
              _ =>
                return @runtime.IncrementalPlan::FullRecompute(
                  "InlineForeignKey relation source uses compute_full",
                )
            }
          }
          // Non-exclusive relation-hop check FIRST: hitting any cross-row
          // relation hop (including self-referencing entities or relation
          // `source.*`/`target.*` endpoints) MUST fall back to FullRecompute.
          let hop_impact = classify_path_relation_hop_impact(
            self.table_map,
            record_name,
            attribute_query,
            event,
          )
          match hop_impact {
            DataDepEventImpact::AllHosts =>
              return @runtime.IncrementalPlan::FullRecompute(
                "related attribute_query dependency changed",
              )
            _ => ()
          }
          if event.record_name == record_name {
            if event.kind == @core.MutationEventKind::Update &&
              attribute_query.length() > 0 &&
              !changed_keys_match_paths(
                event.changed_keys,
                attribute_query,
                None,
              ) {
              match hop_impact {
                DataDepEventImpact::SingleHost(_) =>
                  return @runtime.IncrementalPlan::Incremental([], false)
                _ => {
                  self.trace.record_skip()
                  return @runtime.IncrementalPlan::Skip(
                    "unrelated source fields updated",
                  )
                }
              }
            }
            @runtime.IncrementalPlan::Incremental([], false)
          } else {
            match hop_impact {
              DataDepEventImpact::SingleHost(_) =>
                @runtime.IncrementalPlan::FullRecompute(
                  "related attribute_query dependency changed",
                )
              _ => {
                self.trace.record_skip()
                @runtime.IncrementalPlan::Skip("unrelated record mutation")
              }
            }
          }
        }
      }
  }
}

///|
pub impl @runtime.ComputationHandle for TransformHandle with fn resolve_target_ids(
  self,
  ctx,
  event,
) {
  match self.target_scope {
    @runtime.ComputationTarget::Property(entity~, ..) =>
      match self.spec.track {
        @core.TransformTrack::DataTrack(record_name~, attribute_query~) => {
          let (eff_deps, eff_aq) = transform_data_track_as_deps(
            self.target_scope,
            record_name,
            attribute_query,
          )
          resolve_property_data_dep_target_ids(
            ctx,
            self.target_scope,
            eff_deps,
            eff_aq,
            event,
          )
        }
        @core.TransformTrack::EventTrack(event_deps~) => {
          if !event_matches_any_dep(event_deps, event) {
            self.trace.record_skip()
            return []
          }
          match self.callbacks {
            Some(cbs) =>
              match cbs.get_transform_event_target(self.spec.callback_name) {
                Some(resolver) => return resolver(ctx, event)
                None => ()
              }
            None => ()
          }
          resolve_event_property_default_target_ids(ctx, entity, event)
        }
      }
    _ => []
  }
}

///|
pub impl @runtime.ComputationHandle for TransformHandle with fn compute_full(
  self,
  ctx,
  host_id,
) {
  match self.spec.track {
    @core.TransformTrack::EventTrack(..) => {
      // EventTrack does not project on initialize_all or Phase A host creation.
      self.trace.record_skip()
      @runtime.ComputationOutput::Skip
    }
    @core.TransformTrack::DataTrack(record_name~, attribute_query~) =>
      match self.target_scope {
        @runtime.ComputationTarget::Entity(target_entity) => {
          let data_fn = self.require_data_fn()
          let sources = self.load_data_source_records(
            ctx, record_name, attribute_query,
          )
          let prev_source_ids = read_tf_source_index(ctx, self.handle_id)
          let cur_source_set : Map[String, Bool] = Map([])
          let source_pairs : Array[(String, @storage.Record)] = []
          for rec in sources {
            let sid = canonical_link_id(rec, "")
            if sid.length() > 0 {
              cur_source_set.set(sid, true)
              source_pairs.push((sid, rec))
            }
          }
          let emitted : Array[@storage.RecordMutationEvent] = []
          for old_sid in prev_source_ids {
            if !cur_source_set.contains(old_sid) {
              let _ = self.align_entity_source(
                ctx,
                target_entity,
                old_sid,
                [],
                emitted,
              )
            }
          }
          let next_index : Array[String] = []
          for pair in source_pairs {
            let (sid, rec) = pair
            let outputs = data_fn(ctx, rec)
            let kept = self.align_entity_source(
              ctx, target_entity, sid, outputs, emitted,
            )
            if kept {
              push_unique_str(next_index, sid)
            }
          }
          write_tf_source_index(ctx, self.handle_id, next_index)
          self.trace.record_full_recompute()
          if emitted.length() > 0 {
            @runtime.ComputationOutput::Mutations(emitted)
          } else {
            @runtime.ComputationOutput::Skip
          }
        }
        @runtime.ComputationTarget::Relation(target_relation) => {
          let data_fn = self.require_data_fn()
          let sources = self.load_data_source_records(
            ctx, record_name, attribute_query,
          )
          let prev_source_ids = read_tf_source_index(ctx, self.handle_id)
          let cur_source_set : Map[String, Bool] = Map([])
          let source_pairs : Array[(String, @storage.Record)] = []
          for rec in sources {
            let sid = canonical_link_id(rec, "")
            if sid.length() > 0 {
              cur_source_set.set(sid, true)
              source_pairs.push((sid, rec))
            }
          }
          let emitted : Array[@storage.RecordMutationEvent] = []
          for old_sid in prev_source_ids {
            if !cur_source_set.contains(old_sid) {
              let _ = self.align_relation_source(
                ctx,
                target_relation,
                old_sid,
                [],
                emitted,
              )
            }
          }
          let next_index : Array[String] = []
          for pair in source_pairs {
            let (sid, rec) = pair
            let outputs = data_fn(ctx, rec)
            let kept = self.align_relation_source(
              ctx, target_relation, sid, outputs, emitted,
            )
            if kept {
              push_unique_str(next_index, sid)
            }
          }
          write_tf_source_index(ctx, self.handle_id, next_index)
          self.trace.record_full_recompute()
          if emitted.length() > 0 {
            @runtime.ComputationOutput::Mutations(emitted)
          } else {
            @runtime.ComputationOutput::Skip
          }
        }
        @runtime.ComputationTarget::Property(entity~, ..) => {
          let prop_fn = self.require_property_fn()
          let host_rec = match host_id {
            Some(rid) => {
              let aq = transform_host_attribute_query(
                ctx.storage.table_map,
                entity,
                record_name,
                attribute_query,
              )
              load_property_host_record(ctx, entity, rid, aq)
            }
            None => None
          }
          self.trace.record_full_recompute()
          match prop_fn(ctx, host_rec) {
            Some(v) => @runtime.ComputationOutput::Value(v)
            None => @runtime.ComputationOutput::Skip
          }
        }
        @runtime.ComputationTarget::Global(_) => {
          let prop_fn = self.require_property_fn()
          self.trace.record_full_recompute()
          match prop_fn(ctx, None) {
            Some(v) => @runtime.ComputationOutput::Value(v)
            None => @runtime.ComputationOutput::Skip
          }
        }
        @runtime.ComputationTarget::Properties(..) =>
          raise @runtime.RuntimeError::Unsupported(
            "TransformHandle does not support ComputationTarget::Properties",
          )
      }
  }
}

///|
pub impl @runtime.ComputationHandle for TransformHandle with fn compute_incremental(
  self,
  ctx,
  event,
  host_id,
  _last_value,
) {
  match self.spec.track {
    @core.TransformTrack::EventTrack(..) => {
      self.trace.record_skip()
      @runtime.ComputationOutput::Skip
    }
    @core.TransformTrack::DataTrack(record_name~, attribute_query~) =>
      match self.target_scope {
        @runtime.ComputationTarget::Entity(target_entity) => {
          let data_fn = self.require_data_fn()
          let source_id = match event.old_record {
            Some(old_rec) if event.kind == @core.MutationEventKind::Delete =>
              canonical_link_id(old_rec, event.record_id)
            _ =>
              match event.record {
                Some(rec) => canonical_link_id(rec, event.record_id)
                None => event.record_id
              }
          }
          let outputs : Array[TransformRowOutput] = if event.kind ==
            @core.MutationEventKind::Delete {
            []
          } else {
            match
              self.load_single_data_source_record(
                ctx, record_name, source_id, attribute_query,
              ) {
              Some(src_rec) => data_fn(ctx, src_rec)
              None => []
            }
          }
          let emitted : Array[@storage.RecordMutationEvent] = []
          let kept = self.align_entity_source(
            ctx, target_entity, source_id, outputs, emitted,
          )
          update_tf_source_index_entry(ctx, self.handle_id, source_id, kept)
          self.trace.record_incremental()
          if emitted.length() > 0 {
            @runtime.ComputationOutput::Mutations(emitted)
          } else {
            @runtime.ComputationOutput::Skip
          }
        }
        @runtime.ComputationTarget::Relation(target_relation) => {
          let data_fn = self.require_data_fn()
          let source_id = match event.old_record {
            Some(old_rec) if event.kind == @core.MutationEventKind::Delete =>
              canonical_link_id(old_rec, event.record_id)
            _ =>
              match event.record {
                Some(rec) => canonical_link_id(rec, event.record_id)
                None => event.record_id
              }
          }
          let outputs : Array[TransformRowOutput] = if event.kind ==
            @core.MutationEventKind::Delete {
            []
          } else {
            match
              self.load_single_data_source_record(
                ctx, record_name, source_id, attribute_query,
              ) {
              Some(src_rec) => data_fn(ctx, src_rec)
              None => []
            }
          }
          let emitted : Array[@storage.RecordMutationEvent] = []
          let kept = self.align_relation_source(
            ctx, target_relation, source_id, outputs, emitted,
          )
          update_tf_source_index_entry(ctx, self.handle_id, source_id, kept)
          self.trace.record_incremental()
          if emitted.length() > 0 {
            @runtime.ComputationOutput::Mutations(emitted)
          } else {
            @runtime.ComputationOutput::Skip
          }
        }
        @runtime.ComputationTarget::Property(entity~, ..) => {
          let prop_fn = self.require_property_fn()
          let host_rec = match host_id {
            Some(rid) => {
              let aq = transform_host_attribute_query(
                ctx.storage.table_map,
                entity,
                record_name,
                attribute_query,
              )
              load_property_host_record(ctx, entity, rid, aq)
            }
            None => None
          }
          self.trace.record_incremental()
          match prop_fn(ctx, host_rec) {
            Some(v) => @runtime.ComputationOutput::Value(v)
            None => @runtime.ComputationOutput::Skip
          }
        }
        @runtime.ComputationTarget::Global(_) =>
          @runtime.ComputationOutput::FullRecomputeFallback(
            "Global DataTrack Transform uses compute_full",
          )
        @runtime.ComputationTarget::Properties(..) =>
          raise @runtime.RuntimeError::Unsupported(
            "TransformHandle does not support ComputationTarget::Properties",
          )
      }
  }
}

///|
pub impl @runtime.ComputationHandle for TransformHandle with fn apply_event(
  self,
  ctx,
  event,
  host_id,
  current_value,
) {
  match self.spec.track {
    @core.TransformTrack::DataTrack(..) => {
      self.trace.record_skip()
      @runtime.ComputationOutput::Skip
    }
    @core.TransformTrack::EventTrack(event_deps~) => {
      // Short-circuit on first matching EventDepSpec so overlapping event_deps
      // strictly invoke the callback at most once per event.
      if !event_matches_any_dep(event_deps, event) {
        self.trace.record_skip()
        return @runtime.ComputationOutput::Skip
      }
      match self.target_scope {
        @runtime.ComputationTarget::Entity(target_entity) => {
          let ev_fn = self.require_event_fn()
          let items = ev_fn(ctx, event)
          if items.length() == 0 {
            self.trace.record_skip()
            return @runtime.ComputationOutput::Skip
          }
          let emitted : Array[@storage.RecordMutationEvent] = []
          for item in items {
            match item {
              TransformRowOutput::EntityRow(fields) => {
                let _ = ctx.storage.create_in_tx(
                  ctx.tx,
                  target_entity,
                  fields,
                  emitted,
                ) catch {
                  err => raise @runtime.RuntimeError::Storage(err)
                }
              }
              TransformRowOutput::RelationLink(..) =>
                raise @runtime.RuntimeError::ComputationFailed(
                  computation=self.handle_id,
                  message="EventTrack Transform targeting Entity '" +
                    target_entity +
                    "' received RelationLink output",
                )
            }
          }
          self.trace.record_incremental()
          @runtime.ComputationOutput::Mutations(emitted)
        }
        @runtime.ComputationTarget::Relation(target_relation) => {
          let ev_fn = self.require_event_fn()
          let items = ev_fn(ctx, event)
          if items.length() == 0 {
            self.trace.record_skip()
            return @runtime.ComputationOutput::Skip
          }
          let emitted : Array[@storage.RecordMutationEvent] = []
          for item in items {
            match item {
              TransformRowOutput::RelationLink(
                source_id~,
                target_id~,
                properties~,
              ) => {
                let _ = ctx.storage.create_relation_in_tx(
                  ctx.tx,
                  target_relation,
                  source_id,
                  target_id,
                  emitted,
                  properties~,
                ) catch {
                  err => raise @runtime.RuntimeError::Storage(err)
                }
              }
              TransformRowOutput::EntityRow(_) =>
                raise @runtime.RuntimeError::ComputationFailed(
                  computation=self.handle_id,
                  message="EventTrack Transform targeting Relation '" +
                    target_relation +
                    "' received EntityRow output",
                )
            }
          }
          self.trace.record_incremental()
          @runtime.ComputationOutput::Mutations(emitted)
        }
        @runtime.ComputationTarget::Property(..)
        | @runtime.ComputationTarget::Global(_) => {
          let ev_prop_fn = self.require_event_property_fn()
          match ev_prop_fn(ctx, event, host_id, current_value) {
            Some(v) => {
              self.trace.record_incremental()
              @runtime.ComputationOutput::Value(v)
            }
            None => {
              self.trace.record_skip()
              @runtime.ComputationOutput::Skip
            }
          }
        }
        @runtime.ComputationTarget::Properties(..) =>
          raise @runtime.RuntimeError::Unsupported(
            "TransformHandle does not support ComputationTarget::Properties",
          )
      }
    }
  }
}
