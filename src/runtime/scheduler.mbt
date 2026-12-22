///|
/// Internal transactional state table storing global dictionary & global computation values.
/// Single authoritative schema, codecs, and atomic operations live in `fluxionlab/axiom/storage`.
pub let real_dictionary_table_name : String = @storage.real_dictionary_table_name

///|
/// Arena node identifier inside `ComputationSourceMap`.
#derive(Eq, Debug)
pub(all) struct NodeId {
  index : Int32
}

///|
/// Immutable computation vertex descriptor in `ComputationSourceMap`.
#derive(Eq, Debug)
pub(all) struct ComputationNode {
  node_id : NodeId
  computation_id : String
  target : ComputationTarget
  kind : ComputationKind
  data_dep_sources : Array[String]
  event_dep_sources : Array[String]
}

///|
/// Acyclic Arena-indexed computation dependency graph with Kahn topological ordering
/// and four-dimensional `O(1)` event routing indices:
/// - Interaction channel: `(_InteractionEvent_, Create, interaction_name)` via
///   `interaction_event_subscribers` + `wildcard_interaction_subscribers`
/// - Record mutation channel: `(record_name, mutation_kind, changed_fields)` via
///   field-narrowed and wildcard/lifecycle subscriber maps.
/// Represents all edges via integer indices to remain strictly cycle-free under Perceus RC.
#derive(Eq, Debug)
pub(all) struct ComputationSourceMap {
  nodes : Array[ComputationNode]
  node_index : Map[String, Int32]
  edges : Array[Array[Int32]]
  reverse_edges : Array[Array[Int32]]
  topo_order : Array[Int32]
  topo_rank : Array[Int32]
  data_source_subscribers : Map[String, Array[Int32]]
  event_source_subscribers : Map[String, Array[Int32]]
  interaction_event_subscribers : Map[String, Array[Int32]]
  wildcard_interaction_subscribers : Array[Int32]
  data_interaction_event_subscribers : Map[String, Array[Int32]]
  wildcard_data_interaction_subscribers : Array[Int32]
  record_field_data_subscribers : Map[String, Array[Int32]]
  record_wildcard_data_subscribers : Map[String, Array[Int32]]
  record_lifecycle_data_subscribers : Map[String, Array[Int32]]
  record_field_event_subscribers : Map[String, Array[Int32]]
  record_wildcard_event_subscribers : Map[String, Array[Int32]]
  record_lifecycle_event_subscribers : Map[String, Array[Int32]]
}

///|
fn target_is_property_on_record(
  target : ComputationTarget,
  record_name : String,
) -> Bool {
  match target {
    ComputationTarget::Property(entity=ce, ..) => ce == record_name
    ComputationTarget::Properties(record=ce, ..) => ce == record_name
    _ => false
  }
}

///|
fn dep_matches_producer(
  dep : String,
  producer : ComputationNode,
  consumer : ComputationNode,
) -> Bool {
  match producer.target {
    ComputationTarget::Global(g) =>
      dep == "global:" + g || dep == "dict:" + g || dep == g
    ComputationTarget::Entity(e) =>
      dep == e ||
      dep == "entity:" + e ||
      dep.has_prefix(e + ".") ||
      dep.has_prefix("property:" + e + ".")
    ComputationTarget::Relation(r) =>
      dep == r ||
      dep == "relation:" + r ||
      dep.has_prefix(r + ".") ||
      dep.has_prefix("property:" + r + ".")
    ComputationTarget::Property(entity=e, property=p) => {
      if dep == e + "." + p || dep == "property:" + e + "." + p {
        return true
      }
      if p == @core.hard_deletion_property_name &&
        (dep.has_prefix(e + ".") || dep.has_prefix("property:" + e + ".")) {
        return !target_is_property_on_record(consumer.target, e)
      }
      if dep == e || dep == "entity:" + e || dep == "relation:" + e {
        // Avoid false cycles between sibling Property/Properties mounted on the same entity/relation
        // unless one explicitly depends on the other's dotted property key.
        !target_is_property_on_record(consumer.target, e)
      } else {
        false
      }
    }
    ComputationTarget::Properties(record=e, properties=ps) => {
      for p in ps {
        if dep == e + "." + p || dep == "property:" + e + "." + p {
          return true
        }
      }
      if ps.contains(@core.hard_deletion_property_name) &&
        (dep.has_prefix(e + ".") || dep.has_prefix("property:" + e + ".")) {
        return !target_is_property_on_record(consumer.target, e)
      }
      if dep == e || dep == "entity:" + e || dep == "relation:" + e {
        // Exact column-set isolation: sibling Property/Properties on the same record
        // never create false cycles unless one explicitly references a column owned by `ps`.
        !target_is_property_on_record(consumer.target, e)
      } else {
        false
      }
    }
  }
}

///|
fn extract_dep_record_and_prop(dep : String) -> (String, String?) {
  let stripped = if dep.has_prefix("property:") {
    dep[9:].to_owned()
  } else if dep.has_prefix("entity:") {
    dep[7:].to_owned()
  } else if dep.has_prefix("relation:") {
    dep[9:].to_owned()
  } else if dep.has_prefix("global:") {
    dep[7:].to_owned()
  } else if dep.has_prefix("dict:") {
    dep[5:].to_owned()
  } else {
    dep
  }
  let mut dot_idx = -1
  let chars = stripped.to_array()
  for i = 0; i < chars.length(); i = i + 1 {
    if chars[i] == '.' {
      dot_idx = i
      break
    }
  }
  if dot_idx > 0 {
    let rec = stripped[:dot_idx].to_owned()
    let prop = stripped[dot_idx + 1:].to_owned()
    (rec, Some(prop))
  } else {
    (stripped, None)
  }
}

///|
fn view_dep_matches_producer(
  dep : String,
  producer : ComputationNode,
  consumer : ComputationNode,
  table_map : @storage.EntityToTableMap,
) -> Bool {
  let is_same_node = producer.computation_id == consumer.computation_id
  let (rec_name, prop_opt) = extract_dep_record_and_prop(dep)
  // Handle top-level physical MergedEntity / MergedRelation whose concrete inputs produce rows
  let ent_members = table_map.merged_entity_member_names(rec_name)
  if ent_members.length() > 0 {
    match producer.target {
      ComputationTarget::Entity(pe) =>
        if pe == rec_name || ent_members.contains(pe) {
          return true
        }
      ComputationTarget::Property(entity=pe, property=pp) =>
        if pe == rec_name || ent_members.contains(pe) {
          if !is_same_node && pp == @core.hard_deletion_property_name {
            return true
          }
          match prop_opt {
            Some(cp) => if pp == cp { return true }
            None => ()
          }
        }
      ComputationTarget::Properties(record=pe, properties=ps) =>
        if pe == rec_name || ent_members.contains(pe) {
          if !is_same_node && ps.contains(@core.hard_deletion_property_name) {
            return true
          }
          match prop_opt {
            Some(cp) => if ps.contains(cp) { return true }
            None => ()
          }
        }
      _ => ()
    }
  }
  let rel_members = table_map.merged_relation_member_names(rec_name)
  if rel_members.length() > 0 {
    match producer.target {
      ComputationTarget::Relation(pr) =>
        if pr == rec_name || rel_members.contains(pr) {
          return true
        }
      ComputationTarget::Property(entity=pr, property=pp) =>
        if pr == rec_name || rel_members.contains(pr) {
          if !is_same_node && pp == @core.hard_deletion_property_name {
            return true
          }
          match prop_opt {
            Some(cp) => if pp == cp { return true }
            None => ()
          }
        }
      ComputationTarget::Properties(record=pr, properties=ps) =>
        if pr == rec_name || rel_members.contains(pr) {
          if !is_same_node && ps.contains(@core.hard_deletion_property_name) {
            return true
          }
          match prop_opt {
            Some(cp) => if ps.contains(cp) { return true }
            None => ()
          }
        }
      _ => ()
    }
  }
  let view = match table_map.get_view(rec_name) {
    Some(v) => v
    None => return false
  }
  match table_map.view_transitive_dependencies(rec_name) {
    None => false
    Some((dep_entities, dep_relations, dep_properties)) =>
      match producer.target {
        ComputationTarget::Global(_) => false
        ComputationTarget::Entity(pe) => {
          let pe_base = table_map.resolve_base_entity_name(pe)
          dep_entities.contains(pe) || dep_entities.contains(pe_base)
        }
        ComputationTarget::Relation(pr) => {
          let pr_base = table_map.resolve_base_relation_name(pr)
          dep_relations.contains(pr) || dep_relations.contains(pr_base)
        }
        ComputationTarget::Property(entity=pe, property=pp) => {
          let pe_base = if table_map.is_relation_or_relation_view(pe) {
            table_map.resolve_base_relation_name(pe)
          } else {
            table_map.resolve_base_entity_name(pe)
          }
          if !is_same_node && pp == @core.hard_deletion_property_name {
            if dep_entities.contains(pe) ||
              dep_entities.contains(pe_base) ||
              dep_relations.contains(pe) ||
              dep_relations.contains(pe_base) ||
              pe == view.resolved_base_name ||
              pe_base == view.resolved_base_name {
              return true
            }
          }
          if dep_properties.contains((pe, pp)) ||
            dep_properties.contains((pe_base, pp)) {
            return true
          }
          match prop_opt {
            Some(cp) =>
              (
                pe == view.resolved_base_name ||
                pe_base == view.resolved_base_name
              ) &&
              pp == cp
            None => false
          }
        }
        ComputationTarget::Properties(record=pe, properties=ps) => {
          let pe_base = if table_map.is_relation_or_relation_view(pe) {
            table_map.resolve_base_relation_name(pe)
          } else {
            table_map.resolve_base_entity_name(pe)
          }
          if !is_same_node && ps.contains(@core.hard_deletion_property_name) {
            if dep_entities.contains(pe) ||
              dep_entities.contains(pe_base) ||
              dep_relations.contains(pe) ||
              dep_relations.contains(pe_base) ||
              pe == view.resolved_base_name ||
              pe_base == view.resolved_base_name {
              return true
            }
          }
          for pp in ps {
            if dep_properties.contains((pe, pp)) ||
              dep_properties.contains((pe_base, pp)) {
              return true
            }
          }
          match prop_opt {
            Some(cp) =>
              (
                pe == view.resolved_base_name ||
                pe_base == view.resolved_base_name
              ) &&
              ps.contains(cp)
            None => false
          }
        }
      }
  }
}

///|
fn collect_reliance_cascade_targets(
  root_record : String,
  table_map : @storage.EntityToTableMap,
) -> (Array[String], Array[String]) {
  let entities : Array[String] = []
  let relations : Array[String] = []
  if table_map.is_relation_or_relation_view(root_record) {
    let base_rel = table_map.resolve_base_relation_name(root_record)
    relations.push(base_rel)
    if base_rel != root_record {
      relations.push(root_record)
    }
    return (entities, relations)
  }
  let base_ent = table_map.resolve_base_entity_name(root_record)
  let queue : Array[String] = [base_ent]
  let visited : Map[String, Bool] = Map([])
  visited.set(base_ent, true)
  let mut head = 0
  while head < queue.length() {
    let cur = queue[head]
    head = head + 1
    entities.push(cur)
    for rname in table_map.relation_order {
      match table_map.relations.get(rname) {
        Some(rel) => {
          if rel.source_entity == cur || rel.target_entity == cur {
            if !relations.contains(rname) {
              relations.push(rname)
            }
          }
          if rel.is_target_reliance && rel.source_entity == cur {
            let next_ent = rel.target_entity
            if !visited.contains(next_ent) {
              visited.set(next_ent, true)
              queue.push(next_ent)
            }
          }
        }
        None => ()
      }
    }
  }
  (entities, relations)
}

///|
fn hard_deletion_cascade_matches_dep(
  dep : String,
  producer_entity : String,
  consumer : ComputationNode,
  table_map : @storage.EntityToTableMap,
) -> Bool {
  let (casc_entities, casc_relations) = collect_reliance_cascade_targets(
    producer_entity, table_map,
  )
  // Never create an edge back to a property mounted on the deleted host or its
  // reliance-cascaded targets (avoids false cycles when `_isDeleted_` reads child properties).
  match consumer.target {
    ComputationTarget::Property(entity=ce, ..)
    | ComputationTarget::Properties(record=ce, ..) =>
      if ce == producer_entity ||
        casc_entities.contains(ce) ||
        casc_relations.contains(ce) {
        return false
      }
    _ => ()
  }
  let (rec_name, _) = extract_dep_record_and_prop(dep)
  if casc_entities.contains(rec_name) || casc_relations.contains(rec_name) {
    return true
  }
  let ent_members = table_map.merged_entity_member_names(rec_name)
  for em in ent_members {
    if casc_entities.contains(em) {
      return true
    }
  }
  let rel_members = table_map.merged_relation_member_names(rec_name)
  for rm in rel_members {
    if casc_relations.contains(rm) {
      return true
    }
  }
  match table_map.view_transitive_dependencies(rec_name) {
    Some((dep_entities, dep_relations, _)) => {
      for de in dep_entities {
        if casc_entities.contains(de) {
          return true
        }
      }
      for dr in dep_relations {
        if casc_relations.contains(dr) {
          return true
        }
      }
      false
    }
    None => false
  }
}

///|
fn consumer_depends_on_producer(
  consumer : ComputationNode,
  producer : ComputationNode,
  table_map : @storage.EntityToTableMap?,
) -> Bool {
  // Structural ownership edge: an Entity/Relation computation producing rows
  // must always execute before any Property/Properties computation mounted on that Entity/Relation
  // so dynamically created rows undergo Phase A derived-property initialization.
  match (producer.target, consumer.target) {
    (ComputationTarget::Entity(pe), ComputationTarget::Property(entity=ce, ..)) if pe ==
      ce => return true
    (ComputationTarget::Entity(pe), ComputationTarget::Properties(record=ce, ..)
    ) if pe == ce => return true
    (ComputationTarget::Relation(pr), ComputationTarget::Property(entity=ce, ..)
    ) if pr == ce => return true
    (
      ComputationTarget::Relation(pr),
      ComputationTarget::Properties(record=ce, ..),
    ) if pr == ce => return true
    _ => ()
  }
  let is_hard_delete_producer : String? = if producer.computation_id !=
    consumer.computation_id {
    match producer.target {
      ComputationTarget::Property(entity=pe, property=pp) if pp ==
        @core.hard_deletion_property_name => Some(pe)
      ComputationTarget::Properties(record=pe, properties=ps) if ps.contains(
          @core.hard_deletion_property_name,
        ) => Some(pe)
      _ => None
    }
  } else {
    None
  }
  if producer.computation_id != consumer.computation_id {
    match table_map {
      Some(tm) =>
        match consumer.target {
          ComputationTarget::Property(entity=ce, ..)
          | ComputationTarget::Properties(record=ce, ..) =>
            if view_dep_matches_producer(ce, producer, consumer, tm) {
              return true
            }
          _ => ()
        }
      None => ()
    }
  }
  for dep in consumer.data_dep_sources {
    if dep_matches_producer(dep, producer, consumer) {
      return true
    }
    match table_map {
      Some(tm) => {
        if view_dep_matches_producer(dep, producer, consumer, tm) {
          return true
        }
        match is_hard_delete_producer {
          Some(pe) =>
            if hard_deletion_cascade_matches_dep(dep, pe, consumer, tm) {
              return true
            }
          None => ()
        }
      }
      None => ()
    }
  }
  for dep in consumer.event_dep_sources {
    if dep_matches_producer(dep, producer, consumer) {
      return true
    }
    match table_map {
      Some(tm) => {
        if view_dep_matches_producer(dep, producer, consumer, tm) {
          return true
        }
        match is_hard_delete_producer {
          Some(pe) =>
            if hard_deletion_cascade_matches_dep(dep, pe, consumer, tm) {
              return true
            }
          None => ()
        }
      }
      None => ()
    }
  }
  false
}

///|
fn extract_cycle_ids(
  nodes : Array[ComputationNode],
  edges : Array[Array[Int32]],
  in_degree : Array[Int32],
) -> Array[String] {
  let n = nodes.length()
  // 0 = unvisited, 1 = on current DFS stack, 2 = fully explored
  let color : Array[Int32] = Array::make(n, 0)
  let stack : Array[Int32] = []
  let found : Array[String] = []

  fn dfs(u : Int32) -> Bool {
    color[u] = 1
    stack.push(u)
    for v in edges[u] {
      if in_degree[v] <= 0 {
        continue
      }
      if color[v] == 1 {
        let mut start_pos = 0
        for idx = 0; idx < stack.length(); idx = idx + 1 {
          if stack[idx] == v {
            start_pos = idx
            break
          }
        }
        for idx = start_pos; idx < stack.length(); idx = idx + 1 {
          found.push(nodes[stack[idx]].computation_id)
        }
        found.push(nodes[v].computation_id)
        return true
      }
      if color[v] == 0 {
        if dfs(v) {
          return true
        }
      }
    }
    let _ = stack.pop()
    color[u] = 2
    false
  }

  for i = 0; i < n; i = i + 1 {
    if in_degree[i] > 0 && color[i] == 0 {
      if dfs(i) {
        return found
      }
    }
  }
  // Defensive fallback: list all remaining nodes with non-zero in-degree
  for i = 0; i < n; i = i + 1 {
    if in_degree[i] > 0 {
      found.push(nodes[i].computation_id)
    }
  }
  found
}

///|
fn add_subscriber(
  table : Map[String, Array[Int32]],
  source_key : String,
  node_idx : Int32,
) -> Unit {
  match table.get(source_key) {
    Some(list) => if !list.contains(node_idx) { list.push(node_idx) }
    None => table.set(source_key, [node_idx])
  }
}

///|
fn index_record_subscriptions(
  deps : Array[String],
  handle : &ComputationHandle,
  node_idx : Int32,
  field_subs : Map[String, Array[Int32]],
  wildcard_subs : Map[String, Array[Int32]],
  lifecycle_subs : Map[String, Array[Int32]],
) -> Unit {
  let rec_order : Array[String] = []
  let has_whole : Map[String, Bool] = Map([])
  let props_by_rec : Map[String, Array[String]] = Map([])
  for src in deps {
    let (rec, prop_opt) = extract_dep_record_and_prop(src)
    if rec.length() == 0 {
      continue
    }
    if !has_whole.contains(rec) {
      has_whole.set(rec, false)
      props_by_rec.set(rec, [])
      rec_order.push(rec)
    }
    match prop_opt {
      None => has_whole.set(rec, true)
      Some(p) =>
        match props_by_rec.get(rec) {
          Some(ps) => if !ps.contains(p) { ps.push(p) }
          None => props_by_rec.set(rec, [p])
        }
    }
  }
  for rec in rec_order {
    let whole = match has_whole.get(rec) {
      Some(v) => v
      None => false
    }
    let watched = handle.watched_fields_for_source(rec)
    if whole {
      add_subscriber(lifecycle_subs, rec, node_idx)
    }
    if watched.length() > 0 {
      for f in watched {
        if f.length() > 0 {
          add_subscriber(field_subs, rec + "." + f, node_idx)
        }
      }
    } else if whole {
      add_subscriber(wildcard_subs, rec, node_idx)
    } else {
      match props_by_rec.get(rec) {
        Some(ps) =>
          for p in ps {
            add_subscriber(field_subs, rec + "." + p, node_idx)
          }
        None => ()
      }
    }
  }
}

///|
fn deps_touch_record(deps : Array[String], target_record : String) -> Bool {
  for src in deps {
    let (rec, _) = extract_dep_record_and_prop(src)
    if rec == target_record {
      return true
    }
  }
  false
}

///|
fn build_source_map_impl(
  handles : Array[&ComputationHandle],
  table_map : @storage.EntityToTableMap?,
) -> ComputationSourceMap raise RuntimeError {
  let n = handles.length()
  let nodes : Array[ComputationNode] = []
  let node_index : Map[String, Int32] = Map([])
  let edges : Array[Array[Int32]] = []
  let reverse_edges : Array[Array[Int32]] = []
  let in_degree : Array[Int32] = Array::make(n, 0)
  let data_source_subscribers : Map[String, Array[Int32]] = Map([])
  let event_source_subscribers : Map[String, Array[Int32]] = Map([])
  let interaction_event_subscribers : Map[String, Array[Int32]] = Map([])
  let wildcard_interaction_subscribers : Array[Int32] = []
  let data_interaction_event_subscribers : Map[String, Array[Int32]] = Map([])
  let wildcard_data_interaction_subscribers : Array[Int32] = []
  let record_field_data_subscribers : Map[String, Array[Int32]] = Map([])
  let record_wildcard_data_subscribers : Map[String, Array[Int32]] = Map([])
  let record_lifecycle_data_subscribers : Map[String, Array[Int32]] = Map([])
  let record_field_event_subscribers : Map[String, Array[Int32]] = Map([])
  let record_wildcard_event_subscribers : Map[String, Array[Int32]] = Map([])
  let record_lifecycle_event_subscribers : Map[String, Array[Int32]] = Map([])

  for i = 0; i < n; i = i + 1 {
    let h = handles[i]
    let cid = h.id()
    if node_index.contains(cid) {
      raise RuntimeError::DuplicateComputation(cid)
    }
    node_index.set(cid, i)
    let data_deps = h.data_dep_sources()
    let event_deps = h.event_dep_sources()
    let inter_names = h.event_interaction_names()
    let kind = h.kind()
    let node : ComputationNode = {
      node_id: { index: i, },
      computation_id: cid,
      target: h.target(),
      kind,
      data_dep_sources: data_deps,
      event_dep_sources: event_deps,
    }
    nodes.push(node)
    edges.push([])
    reverse_edges.push([])
    for src in data_deps {
      add_subscriber(data_source_subscribers, src, i)
    }
    for src in event_deps {
      add_subscriber(event_source_subscribers, src, i)
    }

    // Four-dimensional O(1) routing indices
    match kind {
      ComputationKind::EventBased => {
        if deps_touch_record(event_deps, @core.interaction_event_entity_name) ||
          inter_names.length() > 0 {
          if inter_names.length() > 0 {
            for iname in inter_names {
              if iname.length() > 0 {
                add_subscriber(interaction_event_subscribers, iname, i)
              }
            }
          } else if !wildcard_interaction_subscribers.contains(i) {
            wildcard_interaction_subscribers.push(i)
          }
        }
        index_record_subscriptions(
          event_deps, h, i, record_field_event_subscribers, record_wildcard_event_subscribers,
          record_lifecycle_event_subscribers,
        )
      }
      ComputationKind::DataBased => {
        if deps_touch_record(data_deps, @core.interaction_event_entity_name) {
          if inter_names.length() > 0 {
            for iname in inter_names {
              if iname.length() > 0 {
                add_subscriber(data_interaction_event_subscribers, iname, i)
              }
            }
          } else if !wildcard_data_interaction_subscribers.contains(i) {
            wildcard_data_interaction_subscribers.push(i)
          }
        }
        index_record_subscriptions(
          data_deps, h, i, record_field_data_subscribers, record_wildcard_data_subscribers,
          record_lifecycle_data_subscribers,
        )
      }
    }
  }

  for u = 0; u < n; u = u + 1 {
    for v = 0; v < n; v = v + 1 {
      if consumer_depends_on_producer(nodes[v], nodes[u], table_map) {
        edges[u].push(v)
        reverse_edges[v].push(u)
        in_degree[v] = in_degree[v] + 1
      }
    }
  }

  // Kahn's topological sort
  let queue : Array[Int32] = []
  for i = 0; i < n; i = i + 1 {
    if in_degree[i] == 0 {
      queue.push(i)
    }
  }
  let topo_order : Array[Int32] = []
  let topo_rank : Array[Int32] = Array::make(n, 0)
  let mut head = 0
  while head < queue.length() {
    let u = queue[head]
    head = head + 1
    topo_rank[u] = topo_order.length()
    topo_order.push(u)
    for v in edges[u] {
      in_degree[v] = in_degree[v] - 1
      if in_degree[v] == 0 {
        queue.push(v)
      }
    }
  }

  if topo_order.length() < n {
    let cycle = extract_cycle_ids(nodes, edges, in_degree)
    raise RuntimeError::CyclicComputationDependency(cycle)
  }

  {
    nodes,
    node_index,
    edges,
    reverse_edges,
    topo_order,
    topo_rank,
    data_source_subscribers,
    event_source_subscribers,
    interaction_event_subscribers,
    wildcard_interaction_subscribers,
    data_interaction_event_subscribers,
    wildcard_data_interaction_subscribers,
    record_field_data_subscribers,
    record_wildcard_data_subscribers,
    record_lifecycle_data_subscribers,
    record_field_event_subscribers,
    record_wildcard_event_subscribers,
    record_lifecycle_event_subscribers,
  }
}

///|
/// Builds and validates an acyclic Arena-indexed `ComputationSourceMap` using
/// Kahn's topological sort. Rejects duplicate computation IDs and raises
/// `RuntimeError::CyclicComputationDependency` on any dependency cycle.
pub fn ComputationSourceMap::build(
  handles : Array[&ComputationHandle],
) -> ComputationSourceMap raise RuntimeError {
  build_source_map_impl(handles, None)
}

///|
/// Builds a schema-aware `ComputationSourceMap` that expands all declarative views
/// (`FilteredEntity`, `FilteredRelation`, `MergedEntity`, `MergedRelation`) to their
/// transitive physical entity/relation/property dependencies when computing topological edges
/// (preserving exact event subscription keys so downstream view consumers always run after
/// any upstream producer of base or cross-entity data).
pub fn ComputationSourceMap::build_with_schema(
  handles : Array[&ComputationHandle],
  schema : @core.Schema,
) -> ComputationSourceMap raise RuntimeError {
  let table_map = @storage.EntityToTableMap::from_schema(schema)
  build_source_map_impl(handles, Some(table_map))
}

///|
/// Returns the total number of computation nodes in this source map.
pub fn ComputationSourceMap::node_count(self : ComputationSourceMap) -> Int32 {
  self.nodes.length()
}

///|
/// Returns the computation IDs in validated Kahn topological execution order.
pub fn ComputationSourceMap::topo_order_ids(
  self : ComputationSourceMap,
) -> Array[String] {
  self.topo_order.map(fn(idx) { self.nodes[idx].computation_id })
}

///|
/// Looks up a computation node by its computation ID.
pub fn ComputationSourceMap::find_node(
  self : ComputationSourceMap,
  computation_id : String,
) -> ComputationNode? {
  match self.node_index.get(computation_id) {
    Some(idx) => Some(self.nodes[idx])
    None => None
  }
}

///|
/// Returns Arena node indices subscribed to a data source key.
pub fn ComputationSourceMap::subscribers_for_data_source(
  self : ComputationSourceMap,
  source_key : String,
) -> Array[Int32] {
  match self.data_source_subscribers.get(source_key) {
    Some(arr) => arr.copy()
    None => []
  }
}

///|
/// Returns Arena node indices subscribed to an event source key.
pub fn ComputationSourceMap::subscribers_for_event_source(
  self : ComputationSourceMap,
  source_key : String,
) -> Array[Int32] {
  match self.event_source_subscribers.get(source_key) {
    Some(arr) => arr.copy()
    None => []
  }
}

///|
/// Returns deduplicated Arena node indices that will be woken for an interaction
/// event `(_InteractionEvent_, Create, interaction_name)` via the `O(1)` interaction
/// index plus any wildcard interaction subscribers.
pub fn ComputationSourceMap::subscribers_for_interaction(
  self : ComputationSourceMap,
  interaction_name : String,
) -> Array[Int32] {
  let out : Array[Int32] = []
  let seen : Map[Int32, Bool] = Map([])
  let add = fn(idx : Int32) -> Unit {
    if !seen.contains(idx) {
      seen.set(idx, true)
      out.push(idx)
    }
  }
  match self.interaction_event_subscribers.get(interaction_name) {
    Some(arr) =>
      for idx in arr {
        add(idx)
      }
    None => ()
  }
  for idx in self.wildcard_interaction_subscribers {
    add(idx)
  }
  match self.data_interaction_event_subscribers.get(interaction_name) {
    Some(arr) =>
      for idx in arr {
        add(idx)
      }
    None => ()
  }
  for idx in self.wildcard_data_interaction_subscribers {
    add(idx)
  }
  out
}

///|
/// Single-source-of-truth four-dimensional `O(1)` routing function returning the exact
/// Arena node indices woken by `event` (used directly by `Scheduler::route_event` and
/// exposed for diagnostic / complexity assertions).
pub fn ComputationSourceMap::route_candidates_for_event(
  self : ComputationSourceMap,
  event : @storage.RecordMutationEvent,
  extra_source_keys~ : Array[String] = [],
) -> Array[Int32] {
  let out : Array[Int32] = []
  let seen : Map[Int32, Bool] = Map([])
  let add_node = fn(node_idx : Int32) -> Unit {
    if !seen.contains(node_idx) {
      seen.set(node_idx, true)
      out.push(node_idx)
    }
  }
  let add_from_map = fn(
    table : Map[String, Array[Int32]],
    key : String,
    expected_kind : ComputationKind,
  ) -> Unit {
    match table.get(key) {
      Some(subs) =>
        for node_idx in subs {
          if self.nodes[node_idx].kind == expected_kind {
            add_node(node_idx)
          }
        }
      None => ()
    }
  }

  let interaction_name_opt : String? = if event.record_name ==
    @core.interaction_event_entity_name &&
    event.kind == @core.MutationEventKind::Create {
    match event.record {
      Some(rec) => rec.get("interaction_name").bind(@driver.SqlValue::as_text)
      None => None
    }
  } else {
    None
  }

  match interaction_name_opt {
    Some(iname) => {
      add_from_map(
        self.interaction_event_subscribers,
        iname,
        ComputationKind::EventBased,
      )
      for node_idx in self.wildcard_interaction_subscribers {
        if self.nodes[node_idx].kind == ComputationKind::EventBased {
          add_node(node_idx)
        }
      }
      add_from_map(
        self.data_interaction_event_subscribers,
        iname,
        ComputationKind::DataBased,
      )
      for node_idx in self.wildcard_data_interaction_subscribers {
        if self.nodes[node_idx].kind == ComputationKind::DataBased {
          add_node(node_idx)
        }
      }
    }
    None => {
      let rec = event.record_name
      if rec == real_dictionary_table_name {
        let dict_keys = [
          "global:" + event.record_id,
          "dict:" + event.record_id,
          event.record_id,
        ]
        for dk in dict_keys {
          add_from_map(
            self.data_source_subscribers,
            dk,
            ComputationKind::DataBased,
          )
          add_from_map(
            self.event_source_subscribers,
            dk,
            ComputationKind::EventBased,
          )
        }
      }
      match event.kind {
        @core.MutationEventKind::Update => {
          add_from_map(
            self.record_wildcard_data_subscribers,
            rec,
            ComputationKind::DataBased,
          )
          add_from_map(
            self.record_wildcard_event_subscribers,
            rec,
            ComputationKind::EventBased,
          )
          for k in event.changed_keys {
            let fkey = rec + "." + k
            add_from_map(
              self.record_field_data_subscribers,
              fkey,
              ComputationKind::DataBased,
            )
            add_from_map(
              self.record_field_event_subscribers,
              fkey,
              ComputationKind::EventBased,
            )
          }
        }
        @core.MutationEventKind::Create => {
          add_from_map(
            self.record_lifecycle_data_subscribers,
            rec,
            ComputationKind::DataBased,
          )
          add_from_map(
            self.record_lifecycle_event_subscribers,
            rec,
            ComputationKind::EventBased,
          )
          for k in event.changed_keys {
            let fkey = rec + "." + k
            add_from_map(
              self.record_field_data_subscribers,
              fkey,
              ComputationKind::DataBased,
            )
            add_from_map(
              self.record_field_event_subscribers,
              fkey,
              ComputationKind::EventBased,
            )
          }
          match event.record {
            Some(r) =>
              r.fields.each(fn(k, _v) {
                let fkey = rec + "." + k
                add_from_map(
                  self.record_field_data_subscribers,
                  fkey,
                  ComputationKind::DataBased,
                )
                add_from_map(
                  self.record_field_event_subscribers,
                  fkey,
                  ComputationKind::EventBased,
                )
              })
            None => ()
          }
        }
        @core.MutationEventKind::Delete => {
          add_from_map(
            self.record_lifecycle_data_subscribers,
            rec,
            ComputationKind::DataBased,
          )
          add_from_map(
            self.record_lifecycle_event_subscribers,
            rec,
            ComputationKind::EventBased,
          )
          for k in event.changed_keys {
            let fkey = rec + "." + k
            add_from_map(
              self.record_field_data_subscribers,
              fkey,
              ComputationKind::DataBased,
            )
            add_from_map(
              self.record_field_event_subscribers,
              fkey,
              ComputationKind::EventBased,
            )
          }
          match event.old_record {
            Some(r) =>
              r.fields.each(fn(k, _v) {
                let fkey = rec + "." + k
                add_from_map(
                  self.record_field_data_subscribers,
                  fkey,
                  ComputationKind::DataBased,
                )
                add_from_map(
                  self.record_field_event_subscribers,
                  fkey,
                  ComputationKind::EventBased,
                )
              })
            None => ()
          }
        }
        @core.MutationEventKind::Any => {
          add_from_map(
            self.record_wildcard_data_subscribers,
            rec,
            ComputationKind::DataBased,
          )
          add_from_map(
            self.record_wildcard_event_subscribers,
            rec,
            ComputationKind::EventBased,
          )
          add_from_map(
            self.record_lifecycle_data_subscribers,
            rec,
            ComputationKind::DataBased,
          )
          add_from_map(
            self.record_lifecycle_event_subscribers,
            rec,
            ComputationKind::EventBased,
          )
          for k in event.changed_keys {
            let fkey = rec + "." + k
            add_from_map(
              self.record_field_data_subscribers,
              fkey,
              ComputationKind::DataBased,
            )
            add_from_map(
              self.record_field_event_subscribers,
              fkey,
              ComputationKind::EventBased,
            )
          }
        }
      }
    }
  }

  for extra in extra_source_keys {
    add_from_map(
      self.data_source_subscribers,
      extra,
      ComputationKind::DataBased,
    )
    add_from_map(
      self.event_source_subscribers,
      extra,
      ComputationKind::EventBased,
    )
  }
  out
}

///|
/// Topological reactive scheduler executing `DataBased` (via 4-branch `plan_incremental`)
/// and `EventBased` computations inside a single database transaction.
pub struct Scheduler {
  source_map : ComputationSourceMap
  priv handles : Array[&ComputationHandle]
  priv mut last_propagation_routed_candidates : Int32
  priv mut last_propagation_routed_ids : Array[String]
}

///|
/// Constructs a `Scheduler` from `handles`, validating topological acyclicity immediately.
pub fn Scheduler::new(
  _cap : @kernel.Cap,
  handles : Array[&ComputationHandle],
) -> Scheduler raise RuntimeError {
  let source_map = ComputationSourceMap::build(handles)
  {
    source_map,
    handles: handles.copy(),
    last_propagation_routed_candidates: 0,
    last_propagation_routed_ids: [],
  }
}

///|
/// Constructs a schema-aware `Scheduler` that expands view dependencies into topological edges.
pub fn Scheduler::new_with_schema(
  _cap : @kernel.Cap,
  handles : Array[&ComputationHandle],
  schema : @core.Schema,
) -> Scheduler raise RuntimeError {
  let source_map = ComputationSourceMap::build_with_schema(handles, schema)
  {
    source_map,
    handles: handles.copy(),
    last_propagation_routed_candidates: 0,
    last_propagation_routed_ids: [],
  }
}

///|
/// Returns the total number of `(event, handle)` candidate wakeups routed during the
/// most recent `propagate` / `propagate_with_async_hooks` execution.
pub fn Scheduler::last_routed_candidate_count(self : Scheduler) -> Int32 {
  self.last_propagation_routed_candidates
}

///|
/// Returns the deduplicated computation IDs woken during the most recent `propagate` execution.
pub fn Scheduler::last_routed_computation_ids(
  self : Scheduler,
) -> Array[String] {
  self.last_propagation_routed_ids.copy()
}

///|
fn Scheduler::has_delete_subscribers(
  self : Scheduler,
  entity_name : String,
  all_property_names : Array[String],
) -> Bool {
  let probe = @storage.RecordMutationEvent::new(
    kind=@core.MutationEventKind::Delete,
    record_name=entity_name,
    record_id="",
    changed_keys=all_property_names,
  )
  self.source_map.route_candidates_for_event(probe).length() > 0
}

///|
fn Scheduler::route_event(
  self : Scheduler,
  event : @storage.RecordMutationEvent,
  min_topo_rank : Int32,
  is_initial_wave : Bool,
  pending : Array[Array[(@storage.RecordMutationEvent, Bool)]],
  extra_source_keys~ : Array[String] = [],
) -> Unit {
  let candidates = self.source_map.route_candidates_for_event(
    event,
    extra_source_keys~,
  )
  for node_idx in candidates {
    if self.source_map.topo_rank[node_idx] >= min_topo_rank {
      pending[node_idx].push((event, is_initial_wave))
      self.last_propagation_routed_candidates = self.last_propagation_routed_candidates +
        1
      let cid = self.source_map.nodes[node_idx].computation_id
      if !self.last_propagation_routed_ids.contains(cid) {
        self.last_propagation_routed_ids.push(cid)
      }
    }
  }
}

///|
async fn read_target_current_value(
  ctx : ComputationContext,
  target : ComputationTarget,
  host_id : String?,
) -> @driver.SqlValue? raise RuntimeError {
  match target {
    ComputationTarget::Global(key) =>
      ctx.storage.get_global_value_in_tx(ctx.tx, key) catch {
        err => raise RuntimeError::Storage(err)
      }
    ComputationTarget::Property(entity~, property~) =>
      match host_id {
        Some(rid) => {
          let row = if ctx.storage.table_map.is_relation_or_relation_view(
              entity,
            ) {
            ctx.storage.find_relation_by_id_in_tx(ctx.tx, entity, rid) catch {
              err => raise RuntimeError::Storage(err)
            }
          } else {
            ctx.storage.find_one_in_tx(
              ctx.tx,
              entity,
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
            ) catch {
              err => raise RuntimeError::Storage(err)
            }
          }
          match row {
            Some(rec) => rec.get(property)
            None => None
          }
        }
        None => None
      }
    ComputationTarget::Properties(..)
    | ComputationTarget::Entity(_)
    | ComputationTarget::Relation(_) => None
  }
}

///|
async fn resolve_target_hosts(
  handle : &ComputationHandle,
  ctx : ComputationContext,
  event : @storage.RecordMutationEvent,
) -> Array[String?] raise RuntimeError {
  match handle.target() {
    ComputationTarget::Property(..) | ComputationTarget::Properties(..) => {
      let ids = handle.resolve_target_ids(ctx, event)
      let out : Array[String?] = []
      let seen : Map[String, Bool] = Map([])
      for rid in ids {
        if rid.length() > 0 && !seen.contains(rid) {
          seen.set(rid, true)
          out.push(Some(rid))
        }
      }
      out
    }
    _ => [None]
  }
}

///|
fn is_hard_deletion_truthy(val : @driver.SqlValue) -> Bool {
  match val {
    @driver.SqlValue::Bool(true) => true
    @driver.SqlValue::Int(n) => n != 0L
    _ => false
  }
}

///|
async fn hard_delete_host_in_tx(
  ctx : ComputationContext,
  record_name : String,
  rid : String,
  emitted_out : Array[@storage.RecordMutationEvent],
) -> Unit raise RuntimeError {
  if ctx.storage.table_map.is_relation_or_relation_view(record_name) {
    let existing = ctx.storage.find_relation_by_id_in_tx(
      ctx.tx,
      record_name,
      rid,
    ) catch {
      err => raise RuntimeError::Storage(err)
    }
    match existing {
      None => ()
      Some(rec) =>
        match
          (
            rec.get("source_id").bind(@driver.SqlValue::as_text),
            rec.get("target_id").bind(@driver.SqlValue::as_text),
          ) {
          (Some(src_id), Some(tgt_id)) => {
            let _ = ctx.storage.delete_relation_in_tx(
              @kernel.Cap::mint(),
              ctx.tx,
              record_name,
              src_id,
              tgt_id,
              emitted_out,
            ) catch {
              err => raise RuntimeError::Storage(err)
            }
          }
          _ => ()
        }
    }
  } else {
    let existing = ctx.storage.find_one_in_tx(
      ctx.tx,
      record_name,
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
    ) catch {
      err => raise RuntimeError::Storage(err)
    }
    match existing {
      None => ()
      Some(_) => {
        let _ = ctx.storage.delete_in_tx(
          @kernel.Cap::mint(),
          ctx.tx,
          record_name,
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
          emitted_out,
        ) catch {
          err => raise RuntimeError::Storage(err)
        }
      }
    }
  }
}

///|
async fn apply_record_patch_in_tx(
  handle : &ComputationHandle,
  ctx : ComputationContext,
  record_name : String,
  allowed_properties : Array[String],
  host_id : String?,
  patch : Map[String, @driver.SqlValue],
  emitted_out : Array[@storage.RecordMutationEvent],
) -> Unit raise RuntimeError {
  let rid = match host_id {
    Some(id) if id.length() > 0 => id
    _ => return
  }
  let keys : Array[String] = []
  patch.each(fn(k, _v) { keys.push(k) })
  // Every key, the hard-deletion property included, must be among the target's
  // declared properties: hard-deleting the host through a patch changes the
  // host's existence, which only a computation declaring that property owns.
  for k in keys {
    if !allowed_properties.contains(k) {
      raise RuntimeError::ComputationFailed(
        computation=handle.id(),
        message="RecordPatch attempted to write unowned property '" +
          k +
          "' on '" +
          record_name +
          "'",
      )
    }
  }
  match patch.get(@core.hard_deletion_property_name) {
    Some(del_val) if is_hard_deletion_truthy(del_val) => {
      hard_delete_host_in_tx(ctx, record_name, rid, emitted_out)
      return
    }
    _ => ()
  }
  if patch.length() == 0 {
    return
  }
  if ctx.storage.table_map.is_relation_or_relation_view(record_name) {
    let existing = ctx.storage.find_relation_by_id_in_tx(
      ctx.tx,
      record_name,
      rid,
    ) catch {
      err => raise RuntimeError::Storage(err)
    }
    match existing {
      None => ()
      Some(rec) => {
        let effective : Map[String, @driver.SqlValue] = Map([])
        for k in keys {
          match patch.get(k) {
            Some(v) if rec.get(k) != Some(v) => effective.set(k, v)
            _ => ()
          }
        }
        if effective.length() > 0 {
          let _ = ctx.storage.update_relation_by_id_in_tx(
            @kernel.Cap::mint(),
            ctx.tx,
            record_name,
            rid,
            effective,
            emitted_out,
          ) catch {
            err => raise RuntimeError::Storage(err)
          }
        }
      }
    }
  } else {
    let existing = ctx.storage.find_one_in_tx(
      ctx.tx,
      record_name,
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
    ) catch {
      err => raise RuntimeError::Storage(err)
    }
    match existing {
      None => ()
      Some(rec) => {
        let effective : Map[String, @driver.SqlValue] = Map([])
        for k in keys {
          match patch.get(k) {
            Some(v) if rec.get(k) != Some(v) => effective.set(k, v)
            _ => ()
          }
        }
        if effective.length() > 0 {
          let _ = ctx.storage.update_in_tx(
            @kernel.Cap::mint(),
            ctx.tx,
            record_name,
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
            effective,
            emitted_out,
            old_record_policy=ctx.update_old_record_policy(record_name),
          ) catch {
            err => raise RuntimeError::Storage(err)
          }
        }
      }
    }
  }
}

///|
/// Writes what `output` leaves to the scheduler and collects into
/// `emitted_out` the events to propagate: first those of the writes the
/// computation made through `ctx`, whatever the variant is, then those of the
/// writes made here (and by the hooks an `AsyncScheduled` output is handed to).
async fn apply_computation_output(
  handle : &ComputationHandle,
  ctx : ComputationContext,
  host_id : String?,
  output : ComputationOutput,
  hooks : Array[&RuntimeHook],
  async_hooks : Array[&AsyncTaskLifecycleHook],
  emitted_out : Array[@storage.RecordMutationEvent],
) -> Unit raise RuntimeError {
  let target = handle.target()
  emitted_out.append(ctx.take_recorded_events(@kernel.Cap::mint()))
  match output {
    ComputationOutput::Skip => ()
    ComputationOutput::FullRecomputeFallback(_) => ()
    ComputationOutput::AsyncScheduled(payload) => {
      for hook in hooks {
        hook.on_async_scheduled(ctx, handle.id(), target, host_id, payload)
      }
      emitted_out.append(ctx.take_recorded_events(@kernel.Cap::mint()))
      for ahook in async_hooks {
        ahook.on_async_scheduled(ctx.tx, handle.id(), target, host_id, payload)
      }
    }
    ComputationOutput::Mutations =>
      for ahook in async_hooks {
        ahook.on_sync_output_produced(ctx.tx, handle.id(), target, host_id)
      }
    ComputationOutput::RecordPatch(patch) => {
      for ahook in async_hooks {
        ahook.on_sync_output_produced(ctx.tx, handle.id(), target, host_id)
      }
      match target {
        ComputationTarget::Properties(record~, properties~) =>
          apply_record_patch_in_tx(
            handle, ctx, record, properties, host_id, patch, emitted_out,
          )
        ComputationTarget::Property(entity~, property~) =>
          apply_record_patch_in_tx(
            handle,
            ctx,
            entity,
            [property],
            host_id,
            patch,
            emitted_out,
          )
        _ =>
          raise RuntimeError::ComputationFailed(
            computation=handle.id(),
            message="ComputationOutput::RecordPatch is only valid for Properties or Property targets",
          )
      }
    }
    ComputationOutput::Value(new_val) => {
      // Unconditionally notify async hooks BEFORE any equal-value short-circuit so
      // pending/success tasks for this data context are physically invalidated even when
      // the newly computed synchronous/resolved value equals the previously stored value.
      for ahook in async_hooks {
        ahook.on_sync_output_produced(ctx.tx, handle.id(), target, host_id)
      }
      match target {
        ComputationTarget::Global(key) => {
          let old_val = ctx.storage.get_global_value_in_tx(ctx.tx, key) catch {
            err => raise RuntimeError::Storage(err)
          }
          if old_val != Some(new_val) {
            ctx.storage.set_global_value_in_tx(
              @kernel.Cap::mint(),
              ctx.tx,
              key,
              new_val,
            ) catch {
              err => raise RuntimeError::Storage(err)
            }
            let new_fields : Map[String, @driver.SqlValue] = Map([])
            new_fields.set("key", @driver.SqlValue::Text(key))
            new_fields.set("value", new_val)
            let old_rec = match old_val {
              Some(ov) => {
                let ofields : Map[String, @driver.SqlValue] = Map([])
                ofields.set("key", @driver.SqlValue::Text(key))
                ofields.set("value", ov)
                Some(@storage.Record::new(fields=ofields))
              }
              None => None
            }
            let kind = match old_val {
              None => @core.MutationEventKind::Create
              Some(_) => @core.MutationEventKind::Update
            }
            emitted_out.push(
              @storage.RecordMutationEvent::new(
                kind~,
                record_name=real_dictionary_table_name,
                record_id=key,
                record=Some(@storage.Record::new(fields=new_fields)),
                old_record=old_rec,
                changed_keys=["value"],
              ),
            )
          }
        }
        ComputationTarget::Property(entity~, property~) =>
          match host_id {
            Some(rid) =>
              if property == @core.hard_deletion_property_name &&
                is_hard_deletion_truthy(new_val) {
                hard_delete_host_in_tx(ctx, entity, rid, emitted_out)
              } else if ctx.storage.table_map.is_relation_or_relation_view(
                  entity,
                ) {
                let existing = ctx.storage.find_relation_by_id_in_tx(
                  ctx.tx,
                  entity,
                  rid,
                ) catch {
                  err => raise RuntimeError::Storage(err)
                }
                match existing {
                  None => ()
                  Some(rec) =>
                    if rec.get(property) != Some(new_val) {
                      let patch : Map[String, @driver.SqlValue] = Map([])
                      patch.set(property, new_val)
                      let _ = ctx.storage.update_relation_by_id_in_tx(
                        @kernel.Cap::mint(),
                        ctx.tx,
                        entity,
                        rid,
                        patch,
                        emitted_out,
                      ) catch {
                        err => raise RuntimeError::Storage(err)
                      }
                    }
                }
              } else {
                let existing = ctx.storage.find_one_in_tx(
                  ctx.tx,
                  entity,
                  @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
                ) catch {
                  err => raise RuntimeError::Storage(err)
                }
                match existing {
                  None => ()
                  Some(rec) =>
                    if rec.get(property) != Some(new_val) {
                      let patch : Map[String, @driver.SqlValue] = Map([])
                      patch.set(property, new_val)
                      let _ = ctx.storage.update_in_tx(
                        @kernel.Cap::mint(),
                        ctx.tx,
                        entity,
                        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
                        patch,
                        emitted_out,
                        old_record_policy=ctx.update_old_record_policy(entity),
                      ) catch {
                        err => raise RuntimeError::Storage(err)
                      }
                    }
                }
              }
            None => ()
          }
        ComputationTarget::Properties(record~, properties~) =>
          if properties.length() == 1 {
            let single_patch : Map[String, @driver.SqlValue] = Map([])
            single_patch.set(properties[0], new_val)
            apply_record_patch_in_tx(
              handle, ctx, record, properties, host_id, single_patch, emitted_out,
            )
          } else {
            raise RuntimeError::ComputationFailed(
              computation=handle.id(),
              message="ComputationTarget::Properties with multiple columns requires ComputationOutput::RecordPatch",
            )
          }
        ComputationTarget::Entity(_) | ComputationTarget::Relation(_) => ()
      }
    }
  }
}

///|
fn any_async_hook_skips_setup(
  async_hooks : Array[&AsyncTaskLifecycleHook],
  computation_id : String,
  target : ComputationTarget,
) -> Bool {
  for ahook in async_hooks {
    if ahook.should_skip_setup_init(computation_id, target) {
      return true
    }
  }
  false
}

///|
/// Initializes all registered computations in Kahn topological order inside `tx`
/// during `Controller::setup`, honoring `AsyncTaskLifecycleHook::should_skip_setup_init`.
pub async fn Scheduler::initialize_all_with_async_hooks(
  self : Scheduler,
  _cap : @kernel.Cap,
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  now_ms : Int64,
  hooks : Array[&RuntimeHook],
  async_hooks : Array[&AsyncTaskLifecycleHook],
) -> Unit raise RuntimeError {
  let ctx = ComputationContext::new(
    @kernel.Cap::mint(),
    storage~,
    tx~,
    now_ms~,
    hooks~,
  )
  for node_idx in self.source_map.topo_order {
    let handle = self.handles[node_idx]
    let target = handle.target()
    let handle_ctx = ctx.with_owner_scope(Some(target))
    let emitted : Array[@storage.RecordMutationEvent] = []
    match target {
      ComputationTarget::Global(key) => {
        if any_async_hook_skips_setup(async_hooks, handle.id(), target) {
          continue
        }
        let existing = storage.get_global_value_in_tx(tx, key) catch {
          err => raise RuntimeError::Storage(err)
        }
        if existing is None {
          let out = handle.compute_full(handle_ctx, None)
          apply_computation_output(
            handle,
            handle_ctx,
            None,
            out,
            hooks,
            async_hooks,
            emitted,
          )
        }
      }
      ComputationTarget::Property(entity~, property~) => {
        let rows = if storage.table_map.is_relation_or_relation_view(entity) {
          storage.find_relations_in_tx(tx, entity) catch {
            err => raise RuntimeError::Storage(err)
          }
        } else {
          storage.find_in_tx(tx, entity) catch {
            err => raise RuntimeError::Storage(err)
          }
        }
        for row in rows {
          match row.id() {
            Some(rid) =>
              match row.get(property) {
                None | Some(@driver.SqlValue::Null) => {
                  let out = handle.compute_full(handle_ctx, Some(rid))
                  apply_computation_output(
                    handle,
                    handle_ctx,
                    Some(rid),
                    out,
                    hooks,
                    async_hooks,
                    emitted,
                  )
                }
                Some(_) => ()
              }
            None => ()
          }
        }
      }
      ComputationTarget::Properties(record~, properties~) => {
        let rows = if storage.table_map.is_relation_or_relation_view(record) {
          storage.find_relations_in_tx(tx, record) catch {
            err => raise RuntimeError::Storage(err)
          }
        } else {
          storage.find_in_tx(tx, record) catch {
            err => raise RuntimeError::Storage(err)
          }
        }
        for row in rows {
          match row.id() {
            Some(rid) => {
              // Initialize only rows where all owned columns are still unset/NULL
              // so repeated `setup()` calls remain idempotent even when some owned
              // columns legitimately hold NULL (e.g. `error_message = NULL`).
              let mut all_unset = properties.length() > 0
              for p in properties {
                match row.get(p) {
                  None | Some(@driver.SqlValue::Null) => ()
                  Some(_) => {
                    all_unset = false
                    break
                  }
                }
              }
              if all_unset {
                let out = handle.compute_full(handle_ctx, Some(rid))
                apply_computation_output(
                  handle,
                  handle_ctx,
                  Some(rid),
                  out,
                  hooks,
                  async_hooks,
                  emitted,
                )
              }
            }
            None => ()
          }
        }
      }
      ComputationTarget::Entity(_) | ComputationTarget::Relation(_) => {
        if any_async_hook_skips_setup(async_hooks, handle.id(), target) {
          continue
        }
        let out = handle.compute_full(handle_ctx, None)
        apply_computation_output(
          handle,
          handle_ctx,
          None,
          out,
          hooks,
          async_hooks,
          emitted,
        )
      }
    }
  }
}

///|
/// Initializes all registered computations in Kahn topological order inside `tx`
/// during `Controller::setup`. Idempotent across repeated `setup` calls.
pub async fn Scheduler::initialize_all(
  self : Scheduler,
  _cap : @kernel.Cap,
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  now_ms : Int64,
  hooks : Array[&RuntimeHook],
) -> Unit raise RuntimeError {
  self.initialize_all_with_async_hooks(
    @kernel.Cap::mint(),
    storage,
    tx,
    now_ms,
    hooks,
    [],
  )
}

///|
/// Propagates all mutation events recorded in `events` forward along the validated
/// topological DAG inside `tx` starting at `start_rank`, invoking `async_hooks` on
/// sync outputs, async task scheduling, and final propagated mutations (even when no
/// computation handles are registered).
pub async fn Scheduler::propagate_with_async_hooks(
  self : Scheduler,
  _cap : @kernel.Cap,
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  now_ms : Int64,
  events : Array[@storage.RecordMutationEvent],
  hooks : Array[&RuntimeHook],
  async_hooks : Array[&AsyncTaskLifecycleHook],
  start_rank~ : Int32 = 0,
  full_old_record_entities~ : Map[String, Bool]? = None,
) -> Unit raise RuntimeError {
  self.propagate_with_insert_clock(
    storage,
    tx,
    now_ms,
    events,
    hooks,
    async_hooks,
    start_rank~,
    full_old_record_entities~,
  )
}

///|
/// `Scheduler::propagate_with_async_hooks` whose computations insert rows with
/// `insert_clock_ms` (default `now_ms`) as the value of `DefaultValueSpec::NowMs`
/// columns. Business and storage transaction scopes pass the reading taken
/// when their transaction started, so that every row of the transaction gets
/// the same value; computations still read `now_ms`.
async fn Scheduler::propagate_with_insert_clock(
  self : Scheduler,
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  now_ms : Int64,
  events : Array[@storage.RecordMutationEvent],
  hooks : Array[&RuntimeHook],
  async_hooks : Array[&AsyncTaskLifecycleHook],
  start_rank~ : Int32 = 0,
  full_old_record_entities~ : Map[String, Bool]? = None,
  insert_clock_ms~ : Int64? = None,
) -> Unit raise RuntimeError {
  let auto_created_events : Array[@storage.RecordMutationEvent] = []
  let ctx = ComputationContext::with_full_old_record_entities(
    storage~,
    tx~,
    now_ms~,
    hooks~,
    full_old_record_entities,
    auto_created_host_events=Some(auto_created_events),
    insert_clock_ms~,
  )
  let n = self.handles.length()
  let effective_start = if start_rank < 0 { 0 } else { start_rank }
  self.last_propagation_routed_candidates = 0
  self.last_propagation_routed_ids = []
  if n > 0 && effective_start < self.source_map.topo_order.length() {
    let initial_count = events.length()

    // Index newly created record IDs by entity name in O(1) so Property computations initialize them.
    let created_by_entity : Map[String, Array[String]] = Map([])
    let created_seen_by_entity : Map[String, Map[String, Bool]] = Map([])
    let record_created = fn(ev : @storage.RecordMutationEvent) -> Unit {
      if ev.kind == @core.MutationEventKind::Create && ev.record_id.length() > 0 {
        let seen_map = match created_seen_by_entity.get(ev.record_name) {
          Some(m) => m
          None => {
            let m : Map[String, Bool] = Map([])
            created_seen_by_entity.set(ev.record_name, m)
            m
          }
        }
        if !seen_map.contains(ev.record_id) {
          seen_map.set(ev.record_id, true)
          match created_by_entity.get(ev.record_name) {
            Some(list) => list.push(ev.record_id)
            None => created_by_entity.set(ev.record_name, [ev.record_id])
          }
        }
      }
    }
    for i = 0; i < initial_count; i = i + 1 {
      record_created(events[i])
    }

    let pending : Array[Array[(@storage.RecordMutationEvent, Bool)]] = []
    let initialized_by_node : Array[Map[String, Bool]] = []
    for i = 0; i < n; i = i + 1 {
      ignore(i)
      pending.push([])
      initialized_by_node.push(Map([]))
    }
    for i = 0; i < initial_count; i = i + 1 {
      self.route_event(events[i], effective_start, true, pending)
    }

    let init_single_host_for_rank = async fn(
      target_rank : Int32,
      rid : String,
    ) -> Bool raise RuntimeError {
      let t_node_idx = self.source_map.topo_order[target_rank]
      if initialized_by_node[t_node_idx].contains(rid) {
        return false
      }
      let t_handle = self.handles[t_node_idx]
      let t_target = t_handle.target()
      let t_ctx = ctx.with_owner_scope(Some(t_target))
      let is_data_based = t_handle.kind() == ComputationKind::DataBased
      match t_target {
        ComputationTarget::Property(entity~, property~) => {
          let existing = if storage.table_map.is_relation_or_relation_view(
              entity,
            ) {
            storage.find_relation_by_id_in_tx(tx, entity, rid) catch {
              err => raise RuntimeError::Storage(err)
            }
          } else {
            storage.find_one_in_tx(
              tx,
              entity,
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
            ) catch {
              err => raise RuntimeError::Storage(err)
            }
          }
          match existing {
            Some(rec) => {
              let needs_init = if is_data_based {
                true
              } else {
                match rec.get(property) {
                  None | Some(@driver.SqlValue::Null) => true
                  Some(_) => false
                }
              }
              if needs_init {
                let out = t_handle.compute_full(t_ctx, Some(rid))
                let emitted : Array[@storage.RecordMutationEvent] = []
                apply_computation_output(
                  t_handle,
                  t_ctx,
                  Some(rid),
                  out,
                  hooks,
                  async_hooks,
                  emitted,
                )
                initialized_by_node[t_node_idx].set(rid, true)
                for em in emitted {
                  events.push(em)
                  record_created(em)
                  self.route_event(em, target_rank + 1, false, pending)
                }
                true
              } else {
                false
              }
            }
            None => false
          }
        }
        ComputationTarget::Properties(record~, properties~) => {
          let existing = if storage.table_map.is_relation_or_relation_view(
              record,
            ) {
            storage.find_relation_by_id_in_tx(tx, record, rid) catch {
              err => raise RuntimeError::Storage(err)
            }
          } else {
            storage.find_one_in_tx(
              tx,
              record,
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
            ) catch {
              err => raise RuntimeError::Storage(err)
            }
          }
          match existing {
            Some(rec) => {
              let mut needs_init = is_data_based
              if !needs_init {
                for p in properties {
                  match rec.get(p) {
                    None | Some(@driver.SqlValue::Null) => {
                      needs_init = true
                      break
                    }
                    Some(_) => ()
                  }
                }
              }
              if needs_init {
                let out = t_handle.compute_full(t_ctx, Some(rid))
                let emitted : Array[@storage.RecordMutationEvent] = []
                apply_computation_output(
                  t_handle,
                  t_ctx,
                  Some(rid),
                  out,
                  hooks,
                  async_hooks,
                  emitted,
                )
                initialized_by_node[t_node_idx].set(rid, true)
                for em in emitted {
                  events.push(em)
                  record_created(em)
                  self.route_event(em, target_rank + 1, false, pending)
                }
                true
              } else {
                false
              }
            }
            None => false
          }
        }
        _ => false
      }
    }

    for rank = effective_start
        rank < self.source_map.topo_order.length()
        rank = rank + 1 {
      let node_idx = self.source_map.topo_order[rank]
      let handle = self.handles[node_idx]
      let target = handle.target()
      let handle_ctx = ctx.with_owner_scope(Some(target))
      let initialized_hosts = initialized_by_node[node_idx]
      let full_recomputed_hosts : Map[String, Bool] = Map([])
      let host_key_of = fn(hid : String?) -> String {
        match hid {
          Some(rid) => rid
          None => "__global__"
        }
      }

      // Phase A: Initialize derived properties on newly created host records.
      match target {
        ComputationTarget::Property(entity~, ..) =>
          match created_by_entity.get(entity) {
            Some(new_ids) =>
              for rid in new_ids {
                if init_single_host_for_rank(rank, rid) {
                  full_recomputed_hosts.set(rid, true)
                }
              }
            None => ()
          }
        ComputationTarget::Properties(record~, ..) =>
          match created_by_entity.get(record) {
            Some(new_ids) =>
              for rid in new_ids {
                if init_single_host_for_rank(rank, rid) {
                  full_recomputed_hosts.set(rid, true)
                }
              }
            None => ()
          }
        _ => ()
      }

      let current_target_entity : String? = match target {
        ComputationTarget::Property(entity~, ..) => Some(entity)
        ComputationTarget::Properties(record~, ..) => Some(record)
        _ => None
      }

      // Events of a derived relation also wake the computations that name it
      // as a relation source.
      let extra_keys = match target {
        ComputationTarget::Relation(rel_name) =>
          [rel_name, "relation:" + rel_name]
        _ => []
      }
      let propagate_own_event = fn(em : @storage.RecordMutationEvent) -> Unit {
        events.push(em)
        record_created(em)
        self.route_event(
          em,
          rank + 1,
          false,
          pending,
          extra_source_keys=extra_keys,
        )
      }

      let resolve_and_drain_auto_created = async fn(
        ev : @storage.RecordMutationEvent,
      ) -> (Array[String?], Map[String, Bool]) raise RuntimeError {
        let auto_start = auto_created_events.length()
        let hosts = resolve_target_hosts(handle, handle_ctx, ev)
        for em in handle_ctx.take_recorded_events(@kernel.Cap::mint()) {
          propagate_own_event(em)
        }
        let newly_auto_created : Map[String, Bool] = Map([])
        if auto_created_events.length() > auto_start {
          let end_len = auto_created_events.length()
          for k = auto_start; k < end_len; k = k + 1 {
            let ac_ev = auto_created_events[k]
            events.push(ac_ev)
            record_created(ac_ev)
            self.route_event(ac_ev, rank + 1, false, pending)
            if ac_ev.kind == @core.MutationEventKind::Create &&
              ac_ev.record_id.length() > 0 {
              match current_target_entity {
                Some(te) if te == ac_ev.record_name =>
                  newly_auto_created.set(ac_ev.record_id, true)
                _ => ()
              }
              for prev_rank = effective_start
                  prev_rank < rank
                  prev_rank = prev_rank + 1 {
                let prev_node = self.source_map.topo_order[prev_rank]
                let matches_prev_host = match self.handles[prev_node].target() {
                  ComputationTarget::Property(entity~, ..) =>
                    entity == ac_ev.record_name
                  ComputationTarget::Properties(record~, ..) =>
                    record == ac_ev.record_name
                  _ => false
                }
                if matches_prev_host {
                  let _ = init_single_host_for_rank(prev_rank, ac_ev.record_id)
                }
              }
            }
          }
        }
        (hosts, newly_auto_created)
      }

      // Phase B: Process routed events for this computation node.
      if handle.kind() == ComputationKind::DataBased &&
        pending[node_idx].length() >= 2 {
        let mut all_initial_wave = true
        let batch_events : Array[@storage.RecordMutationEvent] = []
        for item in pending[node_idx] {
          if !item.1 {
            all_initial_wave = false
          }
          batch_events.push(detached_event(item.0))
        }
        if all_initial_wave || initialized_hosts.is_empty() {
          let skip_hosts : Map[String, Bool] = Map([])
          full_recomputed_hosts.each(fn(k, _v) { skip_hosts.set(k, true) })
          if all_initial_wave {
            initialized_hosts.each(fn(k, _v) { skip_hosts.set(k, true) })
          }
          let processed = handle.compute_batch_incremental(
            handle_ctx, batch_events, skip_hosts,
          )
          for em in handle_ctx.take_recorded_events(@kernel.Cap::mint()) {
            if processed {
              for ahook in async_hooks {
                ahook.on_sync_output_produced(
                  tx,
                  handle.id(),
                  target,
                  Some(em.record_id),
                )
              }
            }
            propagate_own_event(em)
          }
          if processed {
            continue
          }
        }
      }

      for item in pending[node_idx] {
        let (recorded, is_initial_wave) = item
        // The computation gets a copy of its own: what it does to the event
        // reaches neither the other readers nor the outbox.
        let ev = detached_event(recorded)
        let emitted : Array[@storage.RecordMutationEvent] = []
        match handle.kind() {
          ComputationKind::DataBased => {
            let plan = handle.plan_incremental(ev)
            match plan {
              IncrementalPlan::Skip(_) => ()
              IncrementalPlan::Async(payload) => {
                let (hosts, _ac) = resolve_and_drain_auto_created(ev)
                for host_id in hosts {
                  for hook in hooks {
                    hook.on_async_scheduled(
                      handle_ctx,
                      handle.id(),
                      target,
                      host_id,
                      payload,
                    )
                  }
                  emitted.append(
                    handle_ctx.take_recorded_events(@kernel.Cap::mint()),
                  )
                  for ahook in async_hooks {
                    ahook.on_async_scheduled(
                      tx,
                      handle.id(),
                      target,
                      host_id,
                      payload,
                    )
                  }
                }
              }
              IncrementalPlan::FullRecompute(_) => {
                let (hosts, _ac) = resolve_and_drain_auto_created(ev)
                for host_id in hosts {
                  let hk = host_key_of(host_id)
                  if full_recomputed_hosts.contains(hk) {
                    continue
                  }
                  let out = handle.compute_full(handle_ctx, host_id)
                  full_recomputed_hosts.set(hk, true)
                  match host_id {
                    Some(rid) => initialized_hosts.set(rid, true)
                    None => ()
                  }
                  apply_computation_output(
                    handle, handle_ctx, host_id, out, hooks, async_hooks, emitted,
                  )
                }
              }
              IncrementalPlan::Incremental(_dep_keys, needs_last_value) => {
                let (hosts, newly_auto_created) = resolve_and_drain_auto_created(
                  ev,
                )
                for host_id in hosts {
                  match host_id {
                    Some(rid) if newly_auto_created.contains(rid) => {
                      if full_recomputed_hosts.contains(rid) {
                        continue
                      }
                      let out = handle.compute_full(handle_ctx, Some(rid))
                      initialized_hosts.set(rid, true)
                      full_recomputed_hosts.set(rid, true)
                      apply_computation_output(
                        handle,
                        handle_ctx,
                        Some(rid),
                        out,
                        hooks,
                        async_hooks,
                        emitted,
                      )
                      continue
                    }
                    Some(rid) if is_initial_wave &&
                      initialized_hosts.contains(rid) => continue
                    _ => ()
                  }
                  let hk = host_key_of(host_id)
                  if full_recomputed_hosts.contains(hk) {
                    continue
                  }
                  let last_val = if needs_last_value {
                    read_target_current_value(handle_ctx, target, host_id)
                  } else {
                    None
                  }
                  let mut out = handle.compute_incremental(
                    handle_ctx, ev, host_id, last_val,
                  )
                  match out {
                    ComputationOutput::FullRecomputeFallback(_) => {
                      out = handle.compute_full(handle_ctx, host_id)
                      full_recomputed_hosts.set(hk, true)
                    }
                    _ => ()
                  }
                  apply_computation_output(
                    handle, handle_ctx, host_id, out, hooks, async_hooks, emitted,
                  )
                }
              }
            }
          }
          ComputationKind::EventBased => {
            let hosts = resolve_target_hosts(handle, handle_ctx, ev)
            emitted.append(handle_ctx.take_recorded_events(@kernel.Cap::mint()))
            for host_id in hosts {
              let current_val = read_target_current_value(
                handle_ctx, target, host_id,
              )
              let mut out = handle.apply_event(
                handle_ctx, ev, host_id, current_val,
              )
              match out {
                ComputationOutput::FullRecomputeFallback(_) =>
                  out = handle.compute_full(handle_ctx, host_id)
                _ => ()
              }
              apply_computation_output(
                handle, handle_ctx, host_id, out, hooks, async_hooks, emitted,
              )
            }
          }
        }
        for em in emitted {
          propagate_own_event(em)
        }
      }
    }
  }
  for ahook in async_hooks {
    ahook.on_mutations_propagated(tx, events)
  }
}

///|
/// Propagates all mutation events recorded in `events` forward along the validated
/// topological DAG inside `tx`. Appends newly emitted derived mutation events to `events`.
pub async fn Scheduler::propagate(
  self : Scheduler,
  _cap : @kernel.Cap,
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  now_ms : Int64,
  events : Array[@storage.RecordMutationEvent],
  hooks : Array[&RuntimeHook],
) -> Unit raise RuntimeError {
  self.propagate_with_async_hooks(
    @kernel.Cap::mint(),
    storage,
    tx,
    now_ms,
    events,
    hooks,
    [],
  )
}
