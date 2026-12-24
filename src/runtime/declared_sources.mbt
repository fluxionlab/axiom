// What a declaration says a computation depends on, as the source keys a changed record is looked up
// by. The handles of the built-in computations and whoever has to know what is declared without
// having such a handle (an asynchronous definition that names no sources) go by the same functions.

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
/// Checks whether `property_path` should be interpreted as a qualified
/// `RecordName.field` path (versus a host-relative path on `host_entity`).
pub fn is_qualified_property_dep(
  table_map : @storage.EntityToTableMap?,
  host_entity : String?,
  property_path : String,
) -> Bool {
  let segs = split_dotted_path(property_path)
  if segs.length() < 2 {
    return false
  }
  let first = segs[0]
  match host_entity {
    None => true
    Some(he) =>
      match table_map {
        None => false
        Some(tm) => {
          let is_rel_host_alias = tm.is_relation_or_relation_view(he) &&
            (
              first == "source" ||
              first == "target" ||
              first == "link" ||
              first == "&"
            )
          let host_has_col_or_rel = is_rel_host_alias ||
            table_map_entity_has_field(tm, he, first) ||
            table_map_relation_has_field(tm, he, first) ||
            tm.get_relation_endpoint(he, first) is Some(_)
          if host_has_col_or_rel {
            false
          } else {
            tm.is_entity_or_entity_view(first) ||
            tm.is_relation_or_relation_view(first)
          }
        }
      }
  }
}

///|
/// Controls which root-level keys `collect_record_path_dep_sources` subscribes
/// for a record or traversed relation/entity endpoint:
/// - `HostLocalOnly`: subscribes only watched path keys (no root lifecycle keys;
///   host `Create` is handled directly by Scheduler Phase A).
/// - `LifecycleKeys`: subscribes fine-grained `Create`/`Delete`/view-entry/exit
///   lifecycle keys (`<Entity>.id`, `<Relation>.source_id`/`.target_id`, and for
///   `InlineForeignKey` relations `<fk_host>.id` + `<fk_host>.<fk_prop>`) WITHOUT
///   bare record names, ensuring full routing symmetry while never introducing
///   spurious cycles with sibling derived properties on the same entity/relation.
/// - `FullRecord`: subscribes the bare `record_name` (and inline FK host) for
///   whole-record subscriptions (`RecordDep`, `Transform DataTrack`, wildcard `*`).
priv enum RootSubMode {
  HostLocalOnly
  LifecycleKeys
  FullRecord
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
/// Appends dependency source keys for a single `record_name` (entity, entity view,
/// relation, or relation view) + optional dotted paths (including `source.*` /
/// `target.*` endpoint chains on relation sources).
fn collect_record_path_dep_sources(
  target_scope : ComputationTarget,
  table_map : @storage.EntityToTableMap?,
  record_name : String,
  paths : ArrayView[String],
  root_mode : RootSubMode,
  out : Array[String],
) -> Unit {
  let add = fn(k : String) -> Unit {
    if !agg_is_self_target_key(target_scope, k) {
      push_unique_str(out, k)
    }
  }
  match root_mode {
    RootSubMode::FullRecord => {
      add(record_name)
      match inline_fk_host_info(table_map, record_name) {
        Some((host_ent, fk_prop)) => {
          add(host_ent)
          add(host_ent + "." + fk_prop)
        }
        None => ()
      }
    }
    RootSubMode::LifecycleKeys =>
      add_record_lifecycle_keys(target_scope, table_map, record_name, out)
    RootSubMode::HostLocalOnly => ()
  }
  let is_rel = match table_map {
    Some(tm) => tm.is_relation_or_relation_view(record_name)
    None => false
  }
  for raw_path in paths {
    if raw_path == "*" || raw_path.length() == 0 {
      add(record_name)
      match table_map {
        Some(tm) if is_rel => {
          let (src_ent, tgt_ent) = resolve_relation_logical_endpoints(
            tm, record_name,
          )
          if src_ent.length() > 0 {
            add(src_ent)
          }
          if tgt_ent.length() > 0 {
            add(tgt_ent)
          }
        }
        _ => ()
      }
      continue
    }
    let normalized = if is_rel {
      strip_link_field_prefix(raw_path)
    } else {
      raw_path
    }
    let segs = split_dotted_path(normalized)
    if segs.length() == 0 {
      continue
    }
    let seg0 = segs[0]
    match table_map {
      Some(tm) if is_rel && (seg0 == "source" || seg0 == "target") => {
        let (src_ent, tgt_ent) = resolve_relation_logical_endpoints(
          tm, record_name,
        )
        let ep_ent = if seg0 == "source" { src_ent } else { tgt_ent }
        if ep_ent.length() > 0 {
          if segs.length() == 1 {
            collect_record_path_dep_sources(
              target_scope,
              table_map,
              ep_ent,
              ["*"],
              RootSubMode::FullRecord,
              out,
            )
          } else {
            let inner_path = join_segments_from(segs, 1)
            collect_record_path_dep_sources(
              target_scope,
              table_map,
              ep_ent,
              [inner_path],
              RootSubMode::LifecycleKeys,
              out,
            )
          }
        }
        continue
      }
      _ => ()
    }
    add(record_name + "." + seg0)
    match table_map {
      None => ()
      Some(tm) => {
        let mut cur_ent = record_name
        for i = 0; i < segs.length() - 1; i = i + 1 {
          let seg = segs[i]
          match tm.get_relation_endpoint(cur_ent, seg) {
            None => break
            Some(ep) => {
              add_record_lifecycle_keys(
                target_scope,
                table_map,
                ep.relation_name,
                out,
              )
              let next_seg = segs[i + 1]
              if next_seg == "&" || next_seg == "link" {
                if i + 2 < segs.length() {
                  add(ep.relation_name + "." + segs[i + 2])
                }
                break
              }
              add_record_lifecycle_keys(
                target_scope,
                table_map,
                ep.target_entity,
                out,
              )
              add(ep.target_entity + "." + next_seg)
              cur_ent = ep.target_entity
            }
          }
        }
      }
    }
  }
}

///|
/// Collects all `data_dep_sources` for `RealTime`, `RealDictionary`, or `Custom`
/// computations from declarative `data_deps` and `attribute_query`.
pub fn collect_data_dep_sources(
  target_scope : ComputationTarget,
  table_map : @storage.EntityToTableMap?,
  data_deps : ArrayView[@core.DataDepSpec],
  attribute_query : ArrayView[String],
) -> Array[String] {
  let out : Array[String] = []
  let add = fn(k : String) -> Unit {
    if !agg_is_self_target_key(target_scope, k) {
      push_unique_str(out, k)
    }
  }
  let host_entity = target_scope.host_columns().map(host => host.0)
  match host_entity {
    Some(he) =>
      if attribute_query.length() > 0 {
        let root_mode = if attribute_query.contains("*") {
          RootSubMode::FullRecord
        } else {
          RootSubMode::HostLocalOnly
        }
        collect_record_path_dep_sources(
          target_scope, table_map, he, attribute_query, root_mode, out,
        )
      }
    None => ()
  }
  for d in data_deps {
    match d.dep {
      @core.DataDepKind::DictionaryDep(dictionary_name~) =>
        add("global:" + dictionary_name)
      @core.DataDepKind::RecordDep(record_name~, attribute_query~, match_exp~) => {
        let all_paths : Array[String] = []
        for aq in attribute_query {
          push_unique_str(all_paths, aq)
        }
        match match_exp {
          Some(expr) =>
            for rk in expr.referenced_keys() {
              push_unique_str(all_paths, rk)
            }
          None => ()
        }
        collect_record_path_dep_sources(
          target_scope,
          table_map,
          record_name,
          all_paths,
          RootSubMode::FullRecord,
          out,
        )
      }
      @core.DataDepKind::PropertyDep(property_path~) =>
        if is_qualified_property_dep(table_map, host_entity, property_path) {
          let segs = split_dotted_path(property_path)
          let rec_name = segs[0]
          let rest = join_segments_from(segs, 1)
          collect_record_path_dep_sources(
            target_scope,
            table_map,
            rec_name,
            [rest],
            RootSubMode::LifecycleKeys,
            out,
          )
        } else {
          match host_entity {
            Some(he) =>
              collect_record_path_dep_sources(
                target_scope,
                table_map,
                he,
                [property_path],
                RootSubMode::HostLocalOnly,
                out,
              )
            None => add(property_path)
          }
        }
    }
  }
  out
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
  match spec {
    Custom(custom) => {
      guard custom.event_deps.is_empty() || !custom.data_deps.is_empty() else {
        return None
      }
      Some(
        collect_data_dep_sources(
          target,
          table_map,
          custom.data_deps,
          custom.attribute_query,
        ),
      )
    }
    Transform(transform) => {
      guard transform.track is DataTrack(record_name~, attribute_query~) else {
        return None
      }
      let out : Array[String] = []
      collect_record_path_dep_sources(
        target,
        table_map,
        record_name,
        attribute_query,
        RootSubMode::FullRecord,
        out,
      )
      Some(out)
    }
    KeyedProjection(projection) => {
      let out : Array[String] = []
      for src in projection.sources {
        collect_record_path_dep_sources(
          target,
          table_map,
          src.record_name,
          kp_source_watched_paths(src),
          RootSubMode::FullRecord,
          out,
        )
      }
      for
        source in collect_data_dep_sources(
          target,
          table_map,
          projection.data_deps,
          [],
        ) {
        push_unique_str(out, source)
      }
      Some(out)
    }
    _ => None
  }
}
