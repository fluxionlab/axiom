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
  @text.json_text(Json::array(arr))
}

///|
fn parse_string_array_json(raw : String) -> Array[String] {
  let parsed = @text.parse_json(raw) catch { _ => return [] }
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
  @text.json_text(Json::array(arr))
}

///|
fn parse_tf_entity_entries(raw : String) -> Array[TfTrackedEntityEntry] {
  let parsed = @text.parse_json(raw) catch { _ => return [] }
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
  @text.json_text(Json::array(arr))
}

///|
fn parse_tf_relation_entries(raw : String) -> Array[TfTrackedRelationEntry] {
  let parsed = @text.parse_json(raw) catch { _ => return [] }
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
) -> Array[String] raise @runtime.RuntimeError {
  match ctx.get_internal_state(TransformIndex) {
    Some(@driver.SqlValue::Text(raw)) => parse_string_array_json(raw)
    _ => []
  }
}

///|
async fn write_tf_source_index(
  ctx : @runtime.ComputationContext,
  source_ids : Array[String],
) -> Unit raise @runtime.RuntimeError {
  let val = if source_ids.length() == 0 {
    @driver.SqlValue::Null
  } else {
    @driver.SqlValue::Text(serialize_string_array_json(source_ids))
  }
  set_internal_state_in_tx(ctx, TransformIndex, val)
}

///|
async fn update_tf_source_index_entry(
  ctx : @runtime.ComputationContext,
  source_id : String,
  present : Bool,
) -> Unit raise @runtime.RuntimeError {
  let cur = read_tf_source_index(ctx)
  if present {
    if !cur.contains(source_id) {
      cur.push(source_id)
      write_tf_source_index(ctx, cur)
    }
  } else if cur.contains(source_id) {
    let next : Array[String] = []
    for s in cur {
      if s != source_id {
        next.push(s)
      }
    }
    write_tf_source_index(ctx, next)
  }
}

///|
async fn read_tf_entity_entries(
  ctx : @runtime.ComputationContext,
  source_id : String,
) -> Array[TfTrackedEntityEntry] raise @runtime.RuntimeError {
  match ctx.get_internal_state(TransformSource(source_id~)) {
    Some(@driver.SqlValue::Text(raw)) => parse_tf_entity_entries(raw)
    _ => []
  }
}

///|
async fn write_tf_entity_entries(
  ctx : @runtime.ComputationContext,
  source_id : String,
  entries : Array[TfTrackedEntityEntry],
) -> Unit raise @runtime.RuntimeError {
  let val = if entries.length() == 0 {
    @driver.SqlValue::Null
  } else {
    @driver.SqlValue::Text(serialize_tf_entity_entries(entries))
  }
  set_internal_state_in_tx(ctx, TransformSource(source_id~), val)
}

///|
async fn read_tf_relation_entries(
  ctx : @runtime.ComputationContext,
  source_id : String,
) -> Array[TfTrackedRelationEntry] raise @runtime.RuntimeError {
  match ctx.get_internal_state(TransformSource(source_id~)) {
    Some(@driver.SqlValue::Text(raw)) => parse_tf_relation_entries(raw)
    _ => []
  }
}

///|
async fn write_tf_relation_entries(
  ctx : @runtime.ComputationContext,
  source_id : String,
  entries : Array[TfTrackedRelationEntry],
) -> Unit raise @runtime.RuntimeError {
  let val = if entries.length() == 0 {
    @driver.SqlValue::Null
  } else {
    @driver.SqlValue::Text(serialize_tf_relation_entries(entries))
  }
  set_internal_state_in_tx(ctx, TransformSource(source_id~), val)
}

///|
/// The rows as a callback returned them. Each is written by statements of its
/// own; the callback can keep the array and the maps, but from here on it cannot
/// change what is asked about and written.
fn settled_transform_rows(
  rows : Array[TransformRowOutput],
) -> Array[TransformRowOutput] {
  rows.map(fn(row) {
    match row {
      EntityRow(fields) => TransformRowOutput::EntityRow(fields.copy())
      RelationLink(source_id~, target_id~, properties~) =>
        TransformRowOutput::RelationLink(
          source_id~,
          target_id~,
          properties=properties.copy(),
        )
    }
  })
}

///|
fn TransformHandle::require_data_fn(
  self : TransformHandle,
) -> TransformDataFn raise @runtime.RuntimeError {
  match self.callbacks {
    Some(cbs) =>
      match cbs.get_transform_data(self.spec.callback_name) {
        Some(f) =>
          async fn(ctx, record) raise @runtime.RuntimeError {
            settled_transform_rows(f(ctx, record))
          }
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
        Some(f) =>
          async fn(ctx, event) raise @runtime.RuntimeError {
            settled_transform_rows(f(ctx, event))
          }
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
/// What the callback makes of one source.
priv struct TfSourceOutputs {
  source_id : String
  outputs : Array[TransformRowOutput]
}

///|
/// `fields` without the id: a row that stays keeps the one it has.
fn fields_beside_id(
  fields : Map[String, @driver.SqlValue],
) -> Map[String, @driver.SqlValue] {
  let patch : Map[String, @driver.SqlValue] = Map([])
  fields.each(fn(name, value) { if name != "id" { patch.set(name, value) } })
  patch
}

///|
/// The condition for the row with the natural key that `fields` have; `None` if a
/// part of the key is not among them.
fn natural_key_match(
  key : ArrayView[String],
  fields : Map[String, @driver.SqlValue],
) -> @storage.MatchExp? {
  let mut out : @storage.MatchExp? = None
  for name in key {
    guard fields.get(name) is Some(value) && !(value is Null) else {
      return None
    }
    let part = @storage.MatchExp::Eq(name, value)
    out = match out {
      Some(before) => Some(And(before, part))
      None => Some(part)
    }
  }
  out
}

///|
/// `err` of writing what the source `source_id` gave.
fn TransformHandle::made_of(
  self : TransformHandle,
  err : @runtime.RuntimeError,
  source_id : String,
) -> @runtime.RuntimeError {
  guard self.spec.track is DataTrack(record_name~, ..) else { return err }
  made_of(err, record_name, source_id)
}

///|
/// Makes the rows of `sources` what the callback made of them, and says of each
/// source whether it has any row now.
///
/// All sources are aligned together. Which of the rows made earlier are still
/// there is read before the first write: one source after the other, a row just
/// made for one would be taken for the earlier row of the next when it has its
/// id. A row that is still wanted stays: the one the callback names, whichever
/// source it was of, or else the one the source had at the same place. The
/// others are deleted before anything is made.
///
/// A natural key is what a row of an entity that has one is, and never changes:
/// there a row stays if one with its key is wanted, and another key is another
/// row. Whether nobody else wants the old one is known only when `sources` are
/// `all` there are; for some of them, a row that would get another key is an
/// error.
async fn TransformHandle::align_entity_sources(
  self : TransformHandle,
  ctx : @runtime.ComputationContext,
  target_entity : String,
  sources : Array[TfSourceOutputs],
  emitted : Array[@storage.RecordMutationEvent],
  all~ : Bool,
) -> Array[Bool] raise @runtime.RuntimeError {
  let desired : Array[Array[Map[String, @driver.SqlValue]]] = sources.map(source => {
    source.outputs.map(item => {
      match item {
        EntityRow(fields) => fields
        RelationLink(..) =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=self.handle_id,
            message="Transform targeting Entity '" +
              target_entity +
              "' received RelationLink output",
          )
      }
    })
  })
  let same_row = fn(id : String) {
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(id))
  }
  let live : Map[String, @storage.Record] = Map([])
  let earlier : Array[Map[Int32, String]] = []
  for source in sources {
    let by_index : Map[Int32, String] = Map([])
    for entry in read_tf_entity_entries(ctx, source.source_id) {
      by_index.set(entry.index, entry.id)
      if ctx.find_one(target_entity, same_row(entry.id)) is Some(row) {
        live.set(entry.id, row)
      }
    }
    earlier.push(by_index)
  }
  let tm = ctx.table_map(@kernel.Cap::mint())
  let identity = match
    tm.get_entity(tm.resolve_base_entity_name(target_entity)) {
    Some(target) => target.identity
    None => None
  }
  let taken : Map[String, Bool] = Map([])
  let retained : Array[Array[String?]] = []
  for rows in desired {
    let ids : Array[String?] = []
    for fields in rows {
      let id = match identity {
        Some(key) if all =>
          match natural_key_match(key.properties, fields) {
            Some(same_key) =>
              match ctx.find_one(target_entity, same_key) {
                Some(row) => row.id()
                None => None
              }
            None => None
          }
        _ =>
          if fields.get("id") is Some(Text(id)) && !taken.contains(id) {
            Some(id)
          } else {
            None
          }
      }
      if id is Some(id) && live.contains(id) {
        taken.set(id, true)
        ids.push(Some(id))
      } else {
        ids.push(None)
      }
    }
    retained.push(ids)
  }
  if !(all && identity is Some(_)) {
    for i, ids in retained {
      for index, id in ids {
        // Two sources have one row only where a natural key makes them share it.
        if id is None &&
          earlier[i].get(index) is Some(id) &&
          live.contains(id) &&
          (identity is Some(_) || !taken.contains(id)) {
          taken.set(id, true)
          ids[index] = Some(id)
        }
      }
    }
  }
  for id in live.keys().collect() {
    if !taken.contains(id) {
      let _ = ctx.delete_owned_entity(target_entity, same_row(id), emitted)
    }
  }
  let kept : Array[Bool] = []
  for i, source in sources {
    let entries : Array[TfTrackedEntityEntry] = []
    for index, fields in desired[i] {
      let id = match retained[i][index] {
        Some(id) if live.get(id) is Some(row) => {
          let patch = fields_beside_id(fields)
          if patch.length() > 0 && map_differs_from_record(patch, row) {
            let updated = ctx.update_owned_entity(
              target_entity,
              same_row(id),
              patch,
              emitted,
            ) catch {
              err => raise self.made_of(err, source.source_id)
            }
            for written in updated {
              live.set(id, written)
            }
          }
          id
        }
        _ => {
          let created = ctx.create_owned_entity(target_entity, fields, emitted) catch {
            err => raise self.made_of(err, source.source_id)
          }
          created.id().unwrap_or("")
        }
      }
      entries.push({ index, id, })
    }
    write_tf_entity_entries(ctx, source.source_id, entries)
    kept.push(!entries.is_empty())
  }
  kept
}

///|
/// Makes the links of `sources` what the callback made of them, for relations in
/// a table of their own and in a column of an entity, and says of each source
/// whether it has any link now.
///
/// A link that is still wanted stays, whichever source wants it now: matched by
/// its two ends, first within a source, at the same place, then at any, then
/// between sources. What no source wants any more is deleted before anything is
/// made, so that no two links are ever in each other's way.
async fn TransformHandle::align_relation_sources(
  self : TransformHandle,
  ctx : @runtime.ComputationContext,
  target_relation : String,
  sources : Array[TfSourceOutputs],
  emitted : Array[@storage.RecordMutationEvent],
) -> Array[Bool] raise @runtime.RuntimeError {
  let desired : Array[Array[(String, String, Map[String, @driver.SqlValue])]] = sources.map(source => {
      source.outputs.map(item => {
        match item {
          RelationLink(source_id=s, target_id=t, properties=p) => (s, t, p)
          EntityRow(_) =>
            raise @runtime.RuntimeError::ComputationFailed(
              computation=self.handle_id,
              message="Transform targeting Relation '" +
                target_relation +
                "' received EntityRow output",
            )
        }
      })
    },
  )
  let tm = ctx.table_map(@kernel.Cap::mint())
  let is_inline_fk = inline_fk_host_info(Some(tm), target_relation) is Some(_)
  let base_rel = tm.resolve_base_relation_name(target_relation)
  let is_symmetric = match tm.get_relation(base_rel) {
    Some(rm) => rm.is_symmetric && rm.source_entity == rm.target_entity
    None => false
  }
  let ends = fn(s : String, t : String) -> (String, String) {
    if is_symmetric && t < s {
      (t, s)
    } else {
      (s, t)
    }
  }
  let retained : Array[Array[TfTrackedRelationEntry?]] = []
  // Links of an earlier version that their own source does not want any more.
  let left : Map[(String, String), Array[TfTrackedRelationEntry]] = Map([])
  for i, source in sources {
    let links = desired[i]
    let entries = read_tf_relation_entries(ctx, source.source_id)
    let taken = Array::make(entries.length(), false)
    let mine : Array[TfTrackedRelationEntry?] = Array::make(
      links.length(),
      None,
    )
    for same_place in [true, false] {
      for index, link in links {
        if mine[index] is Some(_) {
          continue
        }
        for j, entry in entries {
          if !taken[j] &&
            (!same_place || entry.index == index) &&
            relation_endpoints_match(
              entry.source_id,
              entry.target_id,
              link.0,
              link.1,
              is_symmetric,
            ) {
            taken[j] = true
            mine[index] = Some(entry)
            break
          }
        }
      }
    }
    for j, entry in entries {
      if !taken[j] {
        let key = ends(entry.source_id, entry.target_id)
        match left.get(key) {
          Some(others) => others.push(entry)
          None => left.set(key, [entry])
        }
      }
    }
    retained.push(mine)
  }
  let wanted : Map[(String, String), Bool] = Map([])
  for i, links in desired {
    for index, link in links {
      let key = ends(link.0, link.1)
      wanted.set(key, true)
      if retained[i][index] is None && left.get(key) is Some(others) {
        retained[i][index] = others.pop()
      }
    }
  }
  for key, others in left {
    if !wanted.contains(key) {
      for old in others {
        let _ = ctx.delete_owned_relation(
          target_relation,
          old.source_id,
          old.target_id,
          emitted,
        )
      }
    }
  }
  let kept : Array[Bool] = []
  for i, source in sources {
    let next : Array[TfTrackedRelationEntry] = []
    for index, link in desired[i] {
      let (source_id, target_id, properties) = link
      let live_id : String? = match retained[i][index] {
        None => None
        Some(_) if is_inline_fk =>
          if ctx
            .find_relations(
              target_relation,
              source_id=Some(source_id),
              target_id=Some(target_id),
            )
            .is_empty() {
            None
          } else {
            Some("")
          }
        Some(old) if old.link_id.length() > 0 =>
          match ctx.find_relation_by_id(target_relation, old.link_id) {
            Some(row) => {
              let patch = fields_beside_id(properties)
              if patch.length() > 0 && map_differs_from_record(patch, row) {
                let _ = ctx.update_owned_relation_by_id(
                  target_relation,
                  old.link_id,
                  patch,
                  emitted,
                ) catch {
                  err => raise self.made_of(err, source.source_id)
                }
              }
              Some(old.link_id)
            }
            None => None
          }
        Some(_) => None
      }
      let link_id = match live_id {
        Some(id) => id
        None => {
          let created = ctx.create_owned_relation(
            target_relation,
            source_id,
            target_id,
            emitted,
            properties~,
          ) catch {
            err => raise self.made_of(err, source.source_id)
          }
          if is_inline_fk {
            ""
          } else {
            created.id().unwrap_or("")
          }
        }
      }
      next.push({ index, link_id, source_id, target_id, })
    }
    write_tf_relation_entries(ctx, source.source_id, next)
    kept.push(!next.is_empty())
  }
  kept
}

///|
/// Makes all rows or links of the target what the callback makes of the sources
/// there are now.
async fn TransformHandle::align_all_sources(
  self : TransformHandle,
  ctx : @runtime.ComputationContext,
  record_name : String,
  attribute_query : ArrayView[String],
  align : async (Array[TfSourceOutputs], Array[@storage.RecordMutationEvent]) -> Array[
    Bool,
  ] raise @runtime.RuntimeError,
) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
  let data_fn = self.require_data_fn()
  let sources : Array[TfSourceOutputs] = []
  let present : Map[String, Bool] = Map([])
  for record in self.load_data_source_records(ctx, record_name, attribute_query) {
    let source_id = canonical_link_id(record, "")
    if source_id.length() > 0 {
      present.set(source_id, true)
      sources.push({ source_id, outputs: data_fn(ctx, record), })
    }
  }
  for source_id in read_tf_source_index(ctx) {
    if !present.contains(source_id) {
      sources.push({ source_id, outputs: [], })
    }
  }
  let emitted : Array[@storage.RecordMutationEvent] = []
  let kept = align(sources, emitted) catch {
    err => raise @runtime.output_write_error(self.handle_id, err)
  }
  let index : Array[String] = []
  for i, source in sources {
    if kept[i] {
      push_unique_str(index, source.source_id)
    }
  }
  write_tf_source_index(ctx, index)
  self.trace.record_full_recompute()
  if emitted.is_empty() {
    Skip
  } else {
    Mutations
  }
}

///|
async fn TransformHandle::load_data_source_records(
  _self : TransformHandle,
  ctx : @runtime.ComputationContext,
  record_name : String,
  attribute_query : ArrayView[String],
) -> Array[@storage.Record] raise @runtime.RuntimeError {
  if ctx
    .table_map(@kernel.Cap::mint())
    .is_relation_or_relation_view(record_name) {
    let links = ctx.find_relations(record_name)
    hydrate_relation_records_in_tx(ctx, record_name, links, attribute_query)
  } else {
    let q = build_entity_attribute_query(
      ctx.table_map(@kernel.Cap::mint()),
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
  attribute_query : ArrayView[String],
) -> @storage.Record? raise @runtime.RuntimeError {
  if ctx
    .table_map(@kernel.Cap::mint())
    .is_relation_or_relation_view(record_name) {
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
      ctx.table_map(@kernel.Cap::mint()),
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
pub impl @runtime.ComputationHandle for TransformHandle with fn missing_callbacks(
  self,
) {
  callbacks_not_given(
    self.handle_id,
    self.target_scope,
    Transform(self.spec),
    self.callbacks,
  )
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
  @runtime.declared_data_dep_sources(
    self.target_scope,
    Transform(self.spec),
    self.table_map,
  ).unwrap_or([])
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
              !changed_keys_match_paths(event.changed_keys, attribute_query, []) {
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
                Some(resolver) =>
                  return resolver(ctx, event_for_callback(event))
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
        @runtime.ComputationTarget::Entity(target) =>
          self.align_all_sources(ctx, record_name, attribute_query, (
            sources,
            emitted,
          ) => {
            self.align_entity_sources(ctx, target, sources, emitted, all=true)
          })
        @runtime.ComputationTarget::Relation(target) =>
          self.align_all_sources(ctx, record_name, attribute_query, (
            sources,
            emitted,
          ) => self.align_relation_sources(ctx, target, sources, emitted))
        @runtime.ComputationTarget::Property(entity~, ..) => {
          let prop_fn = self.require_property_fn()
          let host_rec = match host_id {
            Some(rid) => {
              let aq = transform_host_attribute_query(
                ctx.table_map(@kernel.Cap::mint()),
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
          let kept = self.align_entity_sources(
            ctx,
            target_entity,
            [{ source_id, outputs, }],
            emitted,
            all=false,
          ) catch {
            err => raise @runtime.output_write_error(self.handle_id, err)
          }
          update_tf_source_index_entry(ctx, source_id, kept[0])
          self.trace.record_incremental()
          if emitted.length() > 0 {
            @runtime.ComputationOutput::Mutations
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
          let kept = self.align_relation_sources(
            ctx,
            target_relation,
            [{ source_id, outputs, }],
            emitted,
          ) catch {
            err => raise @runtime.output_write_error(self.handle_id, err)
          }
          update_tf_source_index_entry(ctx, source_id, kept[0])
          self.trace.record_incremental()
          if emitted.length() > 0 {
            @runtime.ComputationOutput::Mutations
          } else {
            @runtime.ComputationOutput::Skip
          }
        }
        @runtime.ComputationTarget::Property(entity~, ..) => {
          let prop_fn = self.require_property_fn()
          let host_rec = match host_id {
            Some(rid) => {
              let aq = transform_host_attribute_query(
                ctx.table_map(@kernel.Cap::mint()),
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
          let items = ev_fn(ctx, event_for_callback(event))
          if items.length() == 0 {
            self.trace.record_skip()
            return @runtime.ComputationOutput::Skip
          }
          let emitted : Array[@storage.RecordMutationEvent] = []
          for item in items {
            match item {
              TransformRowOutput::EntityRow(fields) => {
                let _ = ctx.create_owned_entity(target_entity, fields, emitted) catch {
                  err => raise @runtime.output_write_error(self.handle_id, err)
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
          @runtime.ComputationOutput::Mutations
        }
        @runtime.ComputationTarget::Relation(target_relation) => {
          let ev_fn = self.require_event_fn()
          let items = ev_fn(ctx, event_for_callback(event))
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
                let _ = ctx.create_owned_relation(
                  target_relation,
                  source_id,
                  target_id,
                  emitted,
                  properties~,
                ) catch {
                  err => raise @runtime.output_write_error(self.handle_id, err)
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
          @runtime.ComputationOutput::Mutations
        }
        @runtime.ComputationTarget::Property(..)
        | @runtime.ComputationTarget::Global(_) => {
          let ev_prop_fn = self.require_event_property_fn()
          match
            ev_prop_fn(ctx, event_for_callback(event), host_id, current_value) {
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
