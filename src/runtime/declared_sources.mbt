// The source keys a changed record is looked up by. What a declaration depends on is told by
// `@core.RecordShapes`, for the plan and for these keys alike; what is added here is how the
// relations are stored.

///|
pub fn agg_is_self_target_key(target : ComputationTarget, key : String) -> Bool {
  match target {
    ComputationTarget::Property(entity~, property~) =>
      key == entity + "." + property ||
      key == "property:" + entity + "." + property
    ComputationTarget::Properties(record~, properties~) => {
      for property in properties {
        if key == record + "." + property ||
          key == "property:" + record + "." + property {
          return true
        }
      }
      false
    }
    ComputationTarget::Global(name) =>
      key == name || key == "global:" + name || key == "dict:" + name
    ComputationTarget::Entity(name) => key == name || key == "entity:" + name
    ComputationTarget::Relation(name) =>
      key == name || key == "relation:" + name
  }
}

///|
/// Adds `item` unless it is empty or already there.
pub fn push_unique_str(list : Array[String], item : String) -> Unit {
  if item.length() > 0 && !list.contains(item) {
    list.push(item)
  }
}

///|
/// The part of a dotted path before its first dot.
pub fn top_level_segment(path : String) -> String {
  if path.contains(".") {
    let segs = split_dotted_path(path)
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
/// Whether the relation, or the one a view of relations is of, has a column for `field`.
pub fn table_map_relation_has_field(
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
/// Whether the entity, or the one a view is of, has a column for `field`.
pub fn table_map_entity_has_field(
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
/// Resolves the logical (view-preserving) `(source_entity, target_entity)` pair for
/// a physical relation or relation view (`FilteredRelation` / `MergedRelation`).
pub fn resolve_relation_logical_endpoints(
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
/// Returns `Some((host_entity, fk_property))` when `rel_name` resolves to an
/// inline foreign-key relation layout, resolving synthetic `MergedEntity`
/// physical base tables back to the logical owner entity, or `None` otherwise.
pub fn inline_fk_host_info(
  table_map : @storage.EntityToTableMap?,
  rel_name : String,
) -> (String, String)? {
  match table_map {
    None => None
    Some(tm) => {
      let base_rel = tm.resolve_base_relation_name(rel_name)
      match tm.get_relation(base_rel) {
        Some(rel_map) =>
          match rel_map.layout {
            @storage.RelationLayout::InlineForeignKey(
              host_entity=fk_owner_phys,
              fk_property~,
              ..
            ) => {
              let eff_owner = if tm.is_synthetic_record(fk_owner_phys) {
                let (src_ent, tgt_ent) = resolve_relation_logical_endpoints(
                  tm, rel_name,
                )
                if rel_map.cardinality == @core.Cardinality::OneToMany {
                  tgt_ent
                } else {
                  src_ent
                }
              } else {
                fk_owner_phys
              }
              Some((eff_owner, fk_property))
            }
            _ => None
          }
        None => None
      }
    }
  }
}

///|
/// Joins a slice of dotted segments starting at `start_idx`.
pub fn join_segments_from(segs : Array[String], start_idx : Int32) -> String {
  let buf = StringBuilder()
  for i = start_idx; i < segs.length(); i = i + 1 {
    if i > start_idx {
      buf.write_char('.')
    }
    buf.write_string(segs[i])
  }
  buf.to_string()
}

///|
/// Strips leading `"link."` or `"&."` relation-field aliases from a dotted path.
pub fn strip_link_field_prefix(path : String) -> String {
  if path.has_prefix("link.") {
    path[5:].to_owned()
  } else if path.has_prefix("&.") {
    path[2:].to_owned()
  } else {
    path
  }
}

///|
fn shapes_of(table_map : @storage.EntityToTableMap?) -> @core.RecordShapes {
  match table_map {
    Some(tm) => tm.shapes
    None => @core.RecordShapes::empty()
  }
}

///|
/// Whether `property_path` names the record it is of (`RecordName.field`) and does not lead from
/// `host_entity`.
pub fn is_qualified_property_dep(
  table_map : @storage.EntityToTableMap?,
  host_entity : String?,
  property_path : String,
) -> Bool {
  shapes_of(table_map).is_qualified(host_entity, property_path)
}

///|
/// Appends fine-grained lifecycle routing keys for `record_name` that match
/// `Create`, `Delete`, and view entry/exit events emitted by `ERStorage` +
/// `Scheduler::collect_event_source_keys` without matching unrelated sibling
/// derived properties in `ComputationSourceMap`.
fn add_record_lifecycle_keys(
  target_scope : ComputationTarget,
  table_map : @storage.EntityToTableMap?,
  record_name : String,
  out : Array[String],
) -> Unit {
  let add = fn(k : String) -> Unit {
    if !agg_is_self_target_key(target_scope, k) {
      push_unique_str(out, k)
    }
  }
  let is_rel = match table_map {
    Some(tm) => tm.is_relation_or_relation_view(record_name)
    None => false
  }
  if is_rel {
    add(record_name + ".source_id")
    add(record_name + ".target_id")
    match inline_fk_host_info(table_map, record_name) {
      Some((fk_host, fk_prop)) => {
        add(fk_host + ".id")
        add(fk_host + "." + fk_prop)
      }
      None => ()
    }
  } else {
    add(record_name + ".id")
  }
}

///|
/// The keys of what has the computation of `target` run again, less those of what it computes.
/// Triggers have none here: what follows events has its own.
fn source_keys(
  target : ComputationTarget,
  table_map : @storage.EntityToTableMap?,
  sources : ArrayView[@core.ComputationSource],
) -> Array[String] {
  let out : Array[String] = []
  let add = fn(k : String) -> Unit {
    if !agg_is_self_target_key(target, k) {
      push_unique_str(out, k)
    }
  }
  for source in sources {
    match source {
      Rows(record~, ..) => {
        add(record)
        if inline_fk_host_info(table_map, record) is Some((holder, column)) {
          add(holder)
          add(holder + "." + column)
        }
      }
      Passed(record~) =>
        add_record_lifecycle_keys(target, table_map, record, out)
      Column(record~, column~) => add(record + "." + column)
      Dictionary(name~) => add("global:" + name)
      // The scheduler computes for a new row without being told to by a key.
      OwnRow(_) | Trigger(_) => ()
    }
  }
  out
}

///|
/// The source keys of `RealTime`, `RealDictionary` and `Custom` computations.
pub fn collect_data_dep_sources(
  target_scope : ComputationTarget,
  table_map : @storage.EntityToTableMap?,
  data_deps : ArrayView[@core.DataDepSpec],
  attribute_query : ArrayView[String],
) -> Array[String] {
  source_keys(
    target_scope,
    table_map,
    shapes_of(table_map).sources_of_data_deps(
      target_scope.host_columns().map(host => host.0),
      data_deps,
      attribute_query,
    ),
  )
}

///|
/// The paths of its record that a source of a `KeyedProjection` reads.
pub fn kp_source_watched_paths(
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
/// The data sources that `spec`, declared on `target`, says the computation depends on: what the
/// handle built from it subscribes to. An empty array says that it declares none. `None` says that
/// the declaration does not tell: it declares events only, or it is of a kind that cannot be
/// asynchronous, whose handle alone knows.
pub fn declared_data_dep_sources(
  target : ComputationTarget,
  spec : @core.ComputationSpec,
  table_map : @storage.EntityToTableMap?,
) -> Array[String]? {
  let declares_data = match spec {
    Custom(custom) =>
      custom.event_deps.is_empty() || !custom.data_deps.is_empty()
    Transform(transform) => transform.track is DataTrack(..)
    KeyedProjection(_) => true
    _ => false
  }
  guard declares_data else { return None }
  Some(
    source_keys(
      target,
      table_map,
      shapes_of(table_map).sources(
        target.host_columns().map(host => host.0),
        spec,
        None,
      ),
    ),
  )
}

///|
/// Of which interactions a new row of `event_entity` has the computation that `spec` declares on
/// `target` run again: `None` for all of them.
pub fn declared_interactions_heard(
  target : ComputationTarget,
  spec : @core.ComputationSpec,
  table_map : @storage.EntityToTableMap?,
  event_entity : String,
) -> ReadOnlyArray[String]? {
  @core.interactions_that_reach(
    shapes_of(table_map).sources(
      target.host_columns().map(host => host.0),
      spec,
      None,
    ),
    event_entity,
  )
}

///|
/// Refuses a handle that is woken by what its binding, whose route this is, does not declare.
/// The columns of a record it follows as a whole are not compared: the plan goes by the record.
fn check_declared_sources(
  handle : &ComputationHandle,
  route : @core.ComputationRoutingPlan,
  shapes : @core.RecordShapes,
  event_entities : Map[String, Bool],
) -> Unit raise RuntimeError {
  let refuse = fn(source : String, remedy : String) -> Unit raise RuntimeError {
    raise RuntimeError::UndeclaredComputationSource(
      computation=route.binding_id,
      source~,
      remedy~,
    )
  }
  let keys = match handle.kind() {
    DataBased => handle.data_dep_sources()
    EventBased => handle.event_dep_sources()
  }
  let records : Map[String, Bool] = Map([])
  for key in keys {
    let (record, column) = extract_dep_record_and_prop(key)
    if key.has_prefix("global:") || key.has_prefix("dict:") {
      let name = key[key.find(":").unwrap() + 1:].to_owned()
      if !route.sources.iter().any(s => s is Dictionary(name=of) && of == name) {
        refuse(key, "DataDepSpec with DictionaryDep(\"\{name}\")")
      }
      continue
    }
    // The tick of the clock, and the tables of the kernel, are in no schema to declare them by.
    if key == clock_tick_event_record_name || !shapes.has_record(record) {
      continue
    }
    let watches = route.record_watches
      .iter()
      .filter(w => w.record_name == record)
      .to_array()
    if watches.is_empty() {
      refuse(
        key,
        match handle.kind() {
          DataBased => "DataDepSpec with RecordDep(\"\{record}\")"
          EventBased => "EventDepSpec of \"\{record}\""
        },
      )
    }
    // Of what follows events the key does not tell for which kinds of change the column counts.
    if handle.kind() is DataBased &&
      column is Some(column) &&
      !(column is ("*" | "id" | "source_id" | "target_id")) &&
      !watches
      .iter()
      .any(w => {
        w.mutation_kind is (Update | Any) &&
        (w.watched_fields.is_empty() || w.watched_fields.contains(column))
      }) {
      refuse(
        key,
        "\"\{column}\" in the attribute_query of the dependency on \"\{record}\"",
      )
    }
    records[record] = true
  }
  for record, _ in records {
    if !event_entities.contains(record) {
      continue
    }
    guard @core.interactions_that_reach(route.sources, record) is Some(declared) else {
      continue
    }
    let more = match handle.interactions_heard(record) {
      None => Some("every interaction")
      Some(names) =>
        names
        .iter()
        .find_first(name => !declared.contains(name))
        .map(name => "interaction '\{name}'")
    }
    if more is Some(more) {
      refuse(
        "\{record} of \{more}",
        "the dependency on \"\{record}\" without a condition on interaction_name, or with one that has it",
      )
    }
  }
}
