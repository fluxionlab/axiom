///|
/// Returns `Some((host_entity, fk_property))` when `rel_name` resolves to an
/// inline foreign-key relation layout, resolving synthetic `MergedEntity`
/// physical base tables back to the logical owner entity, or `None` otherwise.
fn inline_fk_host_info(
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
fn join_segments_from(segs : Array[String], start_idx : Int32) -> String {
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
fn strip_link_field_prefix(path : String) -> String {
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
fn is_qualified_property_dep(
  table_map : @storage.EntityToTableMap?,
  host_entity : String?,
  property_path : String,
) -> Bool {
  let segs = split_dotted(property_path)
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
/// Builds an `@storage.AttributeQuery` for `entity_name` that preserves all local
/// columns while hydrating any relation endpoints referenced in dotted `paths`.
/// Deduplicates shared prefixes at every hop depth so deep and shallow paths
/// sharing a multi-hop prefix (regardless of declaration order or sibling branches)
/// never overwrite deeper hydrated children.
fn build_entity_attribute_query(
  table_map : @storage.EntityToTableMap,
  entity_name : String,
  paths : ArrayView[String],
) -> @storage.AttributeQuery {
  if paths.length() == 0 {
    return @storage.AttributeQuery::All
  }
  let base_ent_name = table_map.resolve_base_entity_name(entity_name)
  let local_fields : Array[String] = []
  match table_map.get_entity(base_ent_name) {
    Some(em) =>
      for col in em.columns {
        push_unique_str(local_fields, col.property_name)
      }
    None => push_unique_str(local_fields, "id")
  }
  let rel_queries : Array[@storage.RelationQuery] = []
  let rel_idx_by_prop : Map[String, Int32] = Map([])
  // Deduplicates sub-nodes across all depths: key = "<rq_idx>:<parent_key>:<seg>"
  let sub_idx_by_key : Map[String, Int32] = Map([])
  for raw_path in paths {
    if raw_path == "*" || raw_path.length() == 0 {
      continue
    }
    let segs = split_dotted(raw_path)
    if segs.length() < 2 {
      continue
    }
    let first = segs[0]
    match table_map.get_relation_endpoint(entity_name, first) {
      None => ()
      Some(ep1) => {
        let rq_idx = match rel_idx_by_prop.get(first) {
          Some(idx) => idx
          None => {
            let t1_fields : Array[String] = []
            let t1_base = table_map.resolve_base_entity_name(ep1.target_entity)
            match table_map.get_entity(t1_base) {
              Some(tem) =>
                for col in tem.columns {
                  push_unique_str(t1_fields, col.property_name)
                }
              None => push_unique_str(t1_fields, "id")
            }
            let idx = rel_queries.length()
            rel_queries.push(
              @storage.RelationQuery::new(first, fields=t1_fields),
            )
            rel_idx_by_prop.set(first, idx)
            idx
          }
        }
        // Hydrate deeper relation hops with prefix-tree deduplication at every depth
        let mut cur_ent = ep1.target_entity
        let mut parent_sub_idx : Int32? = None
        for hop = 1; hop < segs.length() - 1; hop = hop + 1 {
          let seg = segs[hop]
          match table_map.get_relation_endpoint(cur_ent, seg) {
            None => break
            Some(next_ep) => {
              let parent_key = match parent_sub_idx {
                None => "root"
                Some(pidx) => pidx.to_string()
              }
              let dedup_key = rq_idx.to_string() + ":" + parent_key + ":" + seg
              let node_idx = match sub_idx_by_key.get(dedup_key) {
                Some(existing_idx) => existing_idx
                None => {
                  let next_fields : Array[String] = []
                  let next_base = table_map.resolve_base_entity_name(
                    next_ep.target_entity,
                  )
                  match table_map.get_entity(next_base) {
                    Some(nem) =>
                      for col in nem.columns {
                        push_unique_str(next_fields, col.property_name)
                      }
                    None => push_unique_str(next_fields, "id")
                  }
                  let node = @storage.NestedRelationQueryNode::new(
                    seg,
                    fields=next_fields,
                  )
                  let rq = rel_queries[rq_idx]
                  let added_idx = match parent_sub_idx {
                    None => rq.add_child(node)
                    Some(pidx) =>
                      rq.add_nested_child(pidx, node) catch {
                        _ => break
                      }
                  }
                  sub_idx_by_key.set(dedup_key, added_idx)
                  added_idx
                }
              }
              parent_sub_idx = Some(node_idx)
              cur_ent = next_ep.target_entity
            }
          }
        }
      }
    }
  }
  if rel_queries.length() == 0 {
    @storage.AttributeQuery::All
  } else {
    @storage.AttributeQuery::Tree(fields=local_fields, relations=rel_queries)
  }
}

///|
/// Shifts all Arena indices in a `HydratedNodeLinks` value by `offset`.
fn shift_hydrated_node_links(
  links : @storage.HydratedNodeLinks,
  offset : Int32,
) -> @storage.HydratedNodeLinks {
  match links {
    @storage.HydratedNodeLinks::One(None) =>
      @storage.HydratedNodeLinks::One(None)
    @storage.HydratedNodeLinks::One(Some(i)) =>
      @storage.HydratedNodeLinks::One(Some(i + offset))
    @storage.HydratedNodeLinks::Many(arr) =>
      @storage.HydratedNodeLinks::Many(arr.map(fn(i) { i + offset }))
  }
}

///|
/// Appends a hydrated `RelatedRecord` (and all of its nested descendants) into
/// `nodes` as an acyclic `HydratedNode` subtree and returns the root node index.
fn append_related_as_hydrated_node(
  nodes : Array[@storage.HydratedNode],
  child : @storage.RelatedRecord,
) -> Int32 {
  let base_offset = nodes.length()
  for n in child.nested_nodes {
    let nf : Map[String, @driver.SqlValue] = Map([])
    n.fields.each(fn(k, v) { nf.set(k, v) })
    let nl : Map[String, @storage.HydratedNodeLinks] = Map([])
    n.links.each(fn(k, l) {
      nl.set(k, shift_hydrated_node_links(l, base_offset))
    })
    nodes.push(@storage.HydratedNode::new(fields=nf, links=nl))
  }
  let cf : Map[String, @driver.SqlValue] = Map([])
  child.fields.each(fn(k, v) { cf.set(k, v) })
  let cl : Map[String, @storage.HydratedNodeLinks] = Map([])
  child.nested_links.each(fn(k, l) {
    cl.set(k, shift_hydrated_node_links(l, base_offset))
  })
  let my_idx = nodes.length()
  nodes.push(@storage.HydratedNode::new(fields=cf, links=cl))
  my_idx
}

///|
/// Converts a hydrated `@storage.Record` (with its `fields` and `relations`
/// tree) into an acyclic `@storage.RelatedRecord` suitable for attaching under
/// `"source"` or `"target"` on a hydrated relation link record.
fn record_to_related_record(rec : @storage.Record) -> @storage.RelatedRecord {
  let fields : Map[String, @driver.SqlValue] = Map([])
  rec.fields.each(fn(k, v) { fields.set(k, v) })
  let nested_nodes : Array[@storage.HydratedNode] = []
  let nested_links : Map[String, @storage.HydratedNodeLinks] = Map([])
  rec.relations.each(fn(rel_prop, hrel) {
    match hrel {
      @storage.HydratedRelation::One(None) =>
        nested_links.set(rel_prop, @storage.HydratedNodeLinks::One(None))
      @storage.HydratedRelation::One(Some(child)) => {
        let idx = append_related_as_hydrated_node(nested_nodes, child)
        nested_links.set(rel_prop, @storage.HydratedNodeLinks::One(Some(idx)))
      }
      @storage.HydratedRelation::Many(children) => {
        let idxs : Array[Int32] = []
        for child in children {
          idxs.push(append_related_as_hydrated_node(nested_nodes, child))
        }
        nested_links.set(rel_prop, @storage.HydratedNodeLinks::Many(idxs))
      }
    }
  })
  @storage.RelatedRecord::new(fields~, nested_nodes~, nested_links~)
}

///|
/// Hydrates `source.*` and `target.*` (including arbitrary deeper endpoint hops
/// and JSON columns) onto relation link records for `Relation`, `FilteredRelation`,
/// and `MergedRelation` (both `JoinTable` and `InlineForeignKey`).
/// Populates both prefixed flat fields (`"source.<k>"`, `"target.<k>"`) and
/// structured relations (`relations["source"]`, `relations["target"]`).
async fn hydrate_relation_records_in_tx(
  ctx : @runtime.ComputationContext,
  rel_name : String,
  links : ArrayView[@storage.Record],
  paths : ArrayView[String],
) -> Array[@storage.Record] raise @runtime.RuntimeError {
  if links.length() == 0 {
    return [..links]
  }
  let tm = ctx.table_map(@kernel.Cap::mint())
  let mut needs_source = false
  let mut needs_target = false
  let source_paths : Array[String] = []
  let target_paths : Array[String] = []
  for raw_path in paths {
    if raw_path == "*" {
      needs_source = true
      needs_target = true
    } else if raw_path == "source" {
      needs_source = true
    } else if raw_path == "target" {
      needs_target = true
    } else if raw_path.has_prefix("source.") {
      needs_source = true
      push_unique_str(source_paths, raw_path[7:].to_owned())
    } else if raw_path.has_prefix("target.") {
      needs_target = true
      push_unique_str(target_paths, raw_path[7:].to_owned())
    }
  }
  if !needs_source && !needs_target {
    return [..links]
  }
  let (source_entity, target_entity) = resolve_relation_logical_endpoints(
    tm, rel_name,
  )
  let src_by_id : Map[String, @storage.Record] = Map([])
  if needs_source && source_entity.length() > 0 {
    let src_ids : Array[String] = []
    for link in links {
      match record_field_id(link, "source_id") {
        Some(sid) => push_unique_str(src_ids, sid)
        None => ()
      }
    }
    if src_ids.length() > 0 {
      let src_q = build_entity_attribute_query(tm, source_entity, source_paths)
      let in_vals = src_ids.map(fn(s) { @driver.SqlValue::Text(s) })
      let src_rows = ctx.find_records(
        source_entity,
        match_exp=@storage.MatchExp::In("id", in_vals),
        query=src_q,
      )
      for sr in src_rows {
        match sr.id() {
          Some(id) => src_by_id.set(id, sr)
          None => ()
        }
      }
    }
  }
  let tgt_by_id : Map[String, @storage.Record] = Map([])
  if needs_target && target_entity.length() > 0 {
    let tgt_ids : Array[String] = []
    for link in links {
      match record_field_id(link, "target_id") {
        Some(tid) => push_unique_str(tgt_ids, tid)
        None => ()
      }
    }
    if tgt_ids.length() > 0 {
      let tgt_q = build_entity_attribute_query(tm, target_entity, target_paths)
      let in_vals = tgt_ids.map(fn(s) { @driver.SqlValue::Text(s) })
      let tgt_rows = ctx.find_records(
        target_entity,
        match_exp=@storage.MatchExp::In("id", in_vals),
        query=tgt_q,
      )
      for tr in tgt_rows {
        match tr.id() {
          Some(id) => tgt_by_id.set(id, tr)
          None => ()
        }
      }
    }
  }
  let out : Array[@storage.Record] = []
  for link in links {
    let fields : Map[String, @driver.SqlValue] = Map([])
    link.fields.each(fn(k, v) { fields.set(k, v) })
    let relations : Map[String, @storage.HydratedRelation] = Map([])
    link.relations.each(fn(k, v) { relations.set(k, v) })
    if needs_source {
      let src_opt = match record_field_id(link, "source_id") {
        Some(sid) => src_by_id.get(sid)
        None => None
      }
      match src_opt {
        Some(src) => {
          src.fields.each(fn(k, v) { fields.set("source." + k, v) })
          relations.set(
            "source",
            @storage.HydratedRelation::One(Some(record_to_related_record(src))),
          )
        }
        None => relations.set("source", @storage.HydratedRelation::One(None))
      }
    }
    if needs_target {
      let tgt_opt = match record_field_id(link, "target_id") {
        Some(tid) => tgt_by_id.get(tid)
        None => None
      }
      match tgt_opt {
        Some(tgt) => {
          tgt.fields.each(fn(k, v) { fields.set("target." + k, v) })
          relations.set(
            "target",
            @storage.HydratedRelation::One(Some(record_to_related_record(tgt))),
          )
        }
        None => relations.set("target", @storage.HydratedRelation::One(None))
      }
    }
    out.push(@storage.Record::new(fields~, relations~))
  }
  out
}

///|
/// Extracts a scalar or JSON value from a hydrated `@storage.Record`, supporting
/// local fields, `link.*`/`&.*` aliases, JSON dotted paths, and arbitrary-depth
/// hydrated to-one relation hops (including `source.*`/`target.*` on relation rows).
fn extract_value_from_hydrated_record(
  rec : @storage.Record,
  path : String,
) -> @driver.SqlValue? {
  let clean_path = strip_link_field_prefix(path)
  match extract_field_from_record(rec, clean_path) {
    Some(v) => return Some(v)
    None => ()
  }
  if !clean_path.contains(".") {
    return None
  }
  let segs = split_dotted(clean_path)
  if segs.length() < 2 {
    return None
  }
  match rec.get_related_one(segs[0]) {
    None => None
    Some(rel_rec) => {
      if segs.length() == 2 {
        return rel_rec.get(segs[1])
      }
      // Check if remaining path is a JSON path directly on rel_rec
      let direct_rest = join_segments_from(segs, 1)
      match
        extract_field_from_record(
          @storage.Record::new(fields=rel_rec.fields),
          direct_rest,
        ) {
        Some(v) => return Some(v)
        None => ()
      }
      // Walk nested hydrated relation nodes
      match rel_rec.get_nested_one(segs[1]) {
        None => None
        Some(first_node) => {
          let mut cur = first_node
          for i = 2; i < segs.length() - 1; i = i + 1 {
            match rel_rec.get_child_one(cur, segs[i]) {
              Some(next_node) => cur = next_node
              None => {
                let tail = join_segments_from(segs, i)
                return extract_field_from_record(
                  @storage.Record::new(fields=cur.fields),
                  tail,
                )
              }
            }
          }
          cur.get(segs[segs.length() - 1])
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
  target_scope : @runtime.ComputationTarget,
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
  target_scope : @runtime.ComputationTarget,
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
    let segs = split_dotted(normalized)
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
fn collect_data_dep_sources(
  target_scope : @runtime.ComputationTarget,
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
  let host_entity = match target_scope {
    @runtime.ComputationTarget::Property(entity~, ..) => Some(entity)
    _ => None
  }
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
          let segs = split_dotted(property_path)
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
/// Checks whether an update event's `changed_keys` intersects any top-level segment
/// in `watched_paths` (or matches wildcard `"*"` / empty `changed_keys`), normalizing
/// `"link."` and `"&."` aliases on relation link fields.
fn changed_keys_match_paths(
  changed_keys : ArrayView[String],
  watched_paths : ArrayView[String],
  ignored_self_prop : String?,
) -> Bool {
  if watched_paths.contains("*") {
    if changed_keys.length() == 0 {
      return true
    }
    match ignored_self_prop {
      None => return true
      Some(sp) => {
        for ck in changed_keys {
          if ck != sp {
            return true
          }
        }
        return false
      }
    }
  }
  if watched_paths.length() == 0 {
    return true
  }
  if changed_keys.length() == 0 {
    return true
  }
  for raw_wp in watched_paths {
    let wp = strip_link_field_prefix(raw_wp)
    let top = top_level_segment(wp)
    match ignored_self_prop {
      Some(sp) if top == sp => continue
      _ => ()
    }
    if changed_keys.contains(wp) || changed_keys.contains(top) {
      return true
    }
  }
  false
}

///|
/// Single authoritative impact classification for `DataBased` dependency events
/// shared across `Transform`, `RealTime`, `RealDictionary`, and `Custom`.
/// - `Irrelevant`: event cannot affect any target host (or only self-local fields
///   were depended on and the host row itself was deleted).
/// - `SingleHost(id)`: event exclusively affects the single host row `id` via its
///   own local columns or hop-0 non-self-referencing inline FK column.
/// - `AllHosts`: event affects a cross-row dependency (relation hop, self-referencing
///   hop, `RecordDep`, qualified `PropertyDep`, or `DictionaryDep`) and may impact
///   any surviving host (including peer deletes / view exits).
#derive(Eq)
priv enum DataDepEventImpact {
  Irrelevant
  SingleHost(String)
  AllHosts
}

///|
/// Single authoritative relation-hop impact analyzer for both Entity/EntityView
/// roots and Relation/RelationView (`source.*`/`target.*`) roots.
/// Always checks deeper hops non-exclusively so self-referencing entities
/// (e.g. `Emp.mgr -> Emp`, `Task.parent -> Task`) are never shadowed.
fn classify_path_relation_hop_impact(
  table_map : @storage.EntityToTableMap?,
  root_name : String,
  paths : ArrayView[String],
  event : @storage.RecordMutationEvent,
) -> DataDepEventImpact {
  match table_map {
    None => DataDepEventImpact::Irrelevant
    Some(tm) => {
      if tm.is_relation_or_relation_view(root_name) {
        let (src_ent, tgt_ent) = resolve_relation_logical_endpoints(
          tm, root_name,
        )
        for raw_path in paths {
          if raw_path == "*" {
            if (src_ent.length() > 0 && event.record_name == src_ent) ||
              (tgt_ent.length() > 0 && event.record_name == tgt_ent) {
              return DataDepEventImpact::AllHosts
            }
            continue
          }
          let segs = split_dotted(raw_path)
          if segs.length() == 0 {
            continue
          }
          let seg0 = segs[0]
          if seg0 == "source" || seg0 == "target" {
            let ep_ent = if seg0 == "source" { src_ent } else { tgt_ent }
            if ep_ent.length() == 0 {
              continue
            }
            if segs.length() == 1 {
              if event.record_name == ep_ent {
                return DataDepEventImpact::AllHosts
              }
            } else {
              let inner_path = join_segments_from(segs, 1)
              if event.record_name == ep_ent {
                if event.kind != @core.MutationEventKind::Update ||
                  event.changed_keys.length() == 0 ||
                  changed_keys_match_paths(
                    event.changed_keys,
                    [inner_path],
                    None,
                  ) {
                  return DataDepEventImpact::AllHosts
                }
              }
              // Non-exclusive check for deeper hops starting at `ep_ent`
              // (covers `source.customer.org.name` and self-ref `source.mgr.tier`).
              if inner_path.contains(".") {
                match
                  classify_path_relation_hop_impact(
                    table_map,
                    ep_ent,
                    [inner_path],
                    event,
                  ) {
                  DataDepEventImpact::Irrelevant => ()
                  _ => return DataDepEventImpact::AllHosts
                }
              }
            }
          }
        }
        return DataDepEventImpact::Irrelevant
      }
      let mut hit_single = false
      for raw_path in paths {
        if raw_path == "*" || !raw_path.contains(".") {
          continue
        }
        let segs = split_dotted(raw_path)
        let mut cur_ent = root_name
        for i = 0; i < segs.length() - 1; i = i + 1 {
          match tm.get_relation_endpoint(cur_ent, segs[i]) {
            None => break
            Some(ep) => {
              let next_seg = segs[i + 1]
              let is_link_prop = next_seg == "&" || next_seg == "link"
              if event.record_name == ep.relation_name {
                if event.kind != @core.MutationEventKind::Update ||
                  event.changed_keys.length() == 0 ||
                  event.changed_keys.contains("source_id") ||
                  event.changed_keys.contains("target_id") {
                  return DataDepEventImpact::AllHosts
                }
                if is_link_prop && i + 2 < segs.length() {
                  let link_field = segs[i + 2]
                  if event.changed_keys.contains(link_field) ||
                    event.changed_keys.contains(top_level_segment(link_field)) {
                    return DataDepEventImpact::AllHosts
                  }
                }
              }
              match inline_fk_host_info(table_map, ep.relation_name) {
                Some((fk_host, fk_prop)) if event.record_name == fk_host =>
                  if event.kind != @core.MutationEventKind::Update ||
                    event.changed_keys.length() == 0 ||
                    event.changed_keys.contains(fk_prop) {
                    if i == 0 &&
                      fk_host == root_name &&
                      !same_physical_entity(tm, ep.target_entity, root_name) {
                      if event.kind != @core.MutationEventKind::Delete {
                        hit_single = true
                      }
                    } else {
                      return DataDepEventImpact::AllHosts
                    }
                  }
                _ => ()
              }
              if is_link_prop {
                break
              }
              if event.record_name == ep.target_entity {
                if event.kind != @core.MutationEventKind::Update ||
                  event.changed_keys.length() == 0 {
                  return DataDepEventImpact::AllHosts
                }
                if event.changed_keys.contains(next_seg) ||
                  event.changed_keys.contains(top_level_segment(next_seg)) {
                  return DataDepEventImpact::AllHosts
                }
              }
              cur_ent = ep.target_entity
            }
          }
        }
      }
      if hit_single {
        if event.record_id.length() > 0 {
          DataDepEventImpact::SingleHost(event.record_id)
        } else {
          DataDepEventImpact::AllHosts
        }
      } else {
        DataDepEventImpact::Irrelevant
      }
    }
  }
}

///|
/// Single authoritative event-impact classifier across all `DataBased` computations
/// (`Transform`, `RealTime`, `RealDictionary`, `Custom`). Evaluates host-local
/// paths, relation hops (non-exclusively for self-references), `DictionaryDep`,
/// `RecordDep` (including same-entity / same-physical-table `FilteredEntity` views),
/// and qualified/unqualified `PropertyDep` (including symmetric `InlineForeignKey`
/// relation host events) without prematurely pruning to `SingleHost` or skipping
/// `Delete` when any cross-row dependency matches.
fn classify_data_dep_event_impact(
  target_scope : @runtime.ComputationTarget,
  table_map : @storage.EntityToTableMap?,
  data_deps : ArrayView[@core.DataDepSpec],
  attribute_query : ArrayView[String],
  event : @storage.RecordMutationEvent,
) -> DataDepEventImpact {
  let (host_entity, self_prop) = match target_scope {
    @runtime.ComputationTarget::Property(entity~, property~) =>
      (Some(entity), Some(property))
    _ => (None, None)
  }
  let mut hits_single = false
  let mut hits_all = false

  // 1. Host-relative `attribute_query` (local check + NON-EXCLUSIVE relation-hop check)
  match host_entity {
    Some(he) =>
      if attribute_query.length() > 0 {
        if event.record_name == he {
          match event.kind {
            @core.MutationEventKind::Create => hits_single = true
            @core.MutationEventKind::Delete => ()
            @core.MutationEventKind::Update =>
              if changed_keys_match_paths(
                  event.changed_keys,
                  attribute_query,
                  self_prop,
                ) {
                hits_single = true
              }
            @core.MutationEventKind::Any => hits_all = true
          }
        }
        match
          classify_path_relation_hop_impact(
            table_map, he, attribute_query, event,
          ) {
          DataDepEventImpact::AllHosts => hits_all = true
          DataDepEventImpact::SingleHost(_) => hits_single = true
          DataDepEventImpact::Irrelevant => ()
        }
      }
    None => ()
  }

  // 2. Declarative `data_deps`
  for d in data_deps {
    match d.dep {
      @core.DataDepKind::DictionaryDep(dictionary_name~) =>
        if event.record_name == @runtime.real_dictionary_table_name &&
          event.record_id == dictionary_name {
          hits_all = true
        }
      @core.DataDepKind::RecordDep(record_name~, attribute_query~, match_exp~) => {
        let watched : Array[String] = []
        for aq in attribute_query {
          push_unique_str(watched, aq)
        }
        match match_exp {
          Some(expr) =>
            for rk in expr.referenced_keys() {
              push_unique_str(watched, rk)
            }
          None => ()
        }
        if event.record_name == record_name {
          if event.kind != @core.MutationEventKind::Update {
            hits_all = true
          } else if attribute_query.length() == 0 ||
            attribute_query.contains("*") {
            hits_all = true
          } else if changed_keys_match_paths(event.changed_keys, watched, None) {
            hits_all = true
          }
        }
        match inline_fk_host_info(table_map, record_name) {
          Some((fk_host, fk_prop)) if event.record_name == fk_host =>
            if event.kind != @core.MutationEventKind::Update ||
              event.changed_keys.length() == 0 ||
              event.changed_keys.contains(fk_prop) {
              hits_all = true
            }
          _ => ()
        }
        match
          classify_path_relation_hop_impact(
            table_map, record_name, watched, event,
          ) {
          DataDepEventImpact::Irrelevant => ()
          _ => hits_all = true
        }
      }
      @core.DataDepKind::PropertyDep(property_path~) =>
        if is_qualified_property_dep(table_map, host_entity, property_path) {
          let segs = split_dotted(property_path)
          let rec_name = segs[0]
          let rest = join_segments_from(segs, 1)
          if event.record_name == rec_name {
            if event.kind != @core.MutationEventKind::Update {
              hits_all = true
            } else if changed_keys_match_paths(event.changed_keys, [rest], None) {
              hits_all = true
            }
          }
          // Symmetric with `collect_data_dep_sources`: InlineForeignKey relation
          // link mutations emit on `fk_host` / `fk_prop`.
          match inline_fk_host_info(table_map, rec_name) {
            Some((fk_host, fk_prop)) if event.record_name == fk_host =>
              if event.kind != @core.MutationEventKind::Update ||
                event.changed_keys.length() == 0 ||
                event.changed_keys.contains(fk_prop) {
                hits_all = true
              }
            _ => ()
          }
          match
            classify_path_relation_hop_impact(
              table_map,
              rec_name,
              [rest],
              event,
            ) {
            DataDepEventImpact::Irrelevant => ()
            _ => hits_all = true
          }
        } else {
          match host_entity {
            Some(he) => {
              if event.record_name == he {
                match event.kind {
                  @core.MutationEventKind::Create => hits_single = true
                  @core.MutationEventKind::Delete => ()
                  @core.MutationEventKind::Update =>
                    if changed_keys_match_paths(
                        event.changed_keys,
                        [property_path],
                        self_prop,
                      ) {
                      hits_single = true
                    }
                  @core.MutationEventKind::Any => hits_all = true
                }
              }
              // Non-exclusive check so self-referencing host PropertyDep
              // (e.g. `parent.name` on `Task`) escalates to `AllHosts`.
              match
                classify_path_relation_hop_impact(
                  table_map,
                  he,
                  [property_path],
                  event,
                ) {
                DataDepEventImpact::AllHosts => hits_all = true
                DataDepEventImpact::SingleHost(_) => hits_single = true
                DataDepEventImpact::Irrelevant => ()
              }
            }
            None => ()
          }
        }
    }
  }

  if hits_all {
    DataDepEventImpact::AllHosts
  } else if hits_single {
    if event.record_id.length() > 0 {
      DataDepEventImpact::SingleHost(event.record_id)
    } else {
      DataDepEventImpact::AllHosts
    }
  } else {
    DataDepEventImpact::Irrelevant
  }
}

///|
/// Determines whether `event` is relevant to `data_deps` or host `attribute_query`.
fn data_deps_event_relevant(
  target_scope : @runtime.ComputationTarget,
  table_map : @storage.EntityToTableMap?,
  data_deps : ArrayView[@core.DataDepSpec],
  attribute_query : ArrayView[String],
  event : @storage.RecordMutationEvent,
) -> Bool {
  classify_data_dep_event_impact(
    target_scope, table_map, data_deps, attribute_query, event,
  ) !=
  DataDepEventImpact::Irrelevant
}

///|
/// Normalizes a `DataTrack` `Transform` (`record_name`, `attribute_query`) into
/// the unified `(data_deps, host_attribute_query)` representation so `Transform`,
/// `RealTime`, and `Custom` share a single authoritative dependency impact &
/// host-scope derivation.
fn transform_data_track_as_deps(
  target_scope : @runtime.ComputationTarget,
  record_name : String,
  attribute_query : ArrayView[String],
) -> (Array[@core.DataDepSpec], Array[String]) {
  match target_scope {
    @runtime.ComputationTarget::Property(entity~, ..) if record_name == entity =>
      (
        [],
        if attribute_query.length() == 0 {
          ["*"]
        } else {
          [..attribute_query]
        },
      )
    _ =>
      (
        [
          @core.DataDepSpec::new(
            "__source__",
            @core.DataDepKind::RecordDep(
              record_name~,
              attribute_query=ReadOnlyArray::from_array(attribute_query),
              match_exp=None,
            ),
          ),
        ],
        [],
      )
  }
}

///|
/// Returns the host-relative hydration paths for a `Property`-scoped `Transform`
/// `DataTrack` when `record_name` shares the host's physical entity or matches
/// the host name directly.
fn transform_host_attribute_query(
  tm : @storage.EntityToTableMap,
  host_entity : String,
  record_name : String,
  attribute_query : ArrayView[String],
) -> Array[String] {
  if record_name == host_entity ||
    same_physical_entity(tm, record_name, host_entity) {
    [..attribute_query]
  } else {
    []
  }
}

///|
/// Single authoritative `resolve_target_ids` implementation for ALL `DataBased`
/// `Property` computations (`Transform`, `RealTime`, `Custom`).
async fn resolve_property_data_dep_target_ids(
  ctx : @runtime.ComputationContext,
  target_scope : @runtime.ComputationTarget,
  data_deps : ArrayView[@core.DataDepSpec],
  attribute_query : ArrayView[String],
  event : @storage.RecordMutationEvent,
  fallback_all_on_irrelevant~ : Bool = false,
) -> Array[String] raise @runtime.RuntimeError {
  match target_scope {
    @runtime.ComputationTarget::Property(entity~, ..) => {
      if data_deps.length() == 0 && attribute_query.length() == 0 {
        if event.record_name == entity {
          if event.kind == @core.MutationEventKind::Delete {
            return []
          } else if event.record_id.length() > 0 {
            return [event.record_id]
          }
        }
        return find_all_host_ids(ctx, entity)
      }
      match
        classify_data_dep_event_impact(
          target_scope,
          Some(ctx.table_map(@kernel.Cap::mint())),
          data_deps,
          attribute_query,
          event,
        ) {
        DataDepEventImpact::SingleHost(rid) => [rid]
        DataDepEventImpact::AllHosts => find_all_host_ids(ctx, entity)
        DataDepEventImpact::Irrelevant =>
          if fallback_all_on_irrelevant {
            find_all_host_ids(ctx, entity)
          } else {
            []
          }
      }
    }
    _ => []
  }
}

///|
/// Shared default `resolve_target_ids` for `EventBased` `Property` computations
/// (`Transform` `EventTrack` and `Custom` `EventBased`) when no custom target
/// resolver callback is registered.
async fn resolve_event_property_default_target_ids(
  ctx : @runtime.ComputationContext,
  entity : String,
  event : @storage.RecordMutationEvent,
) -> Array[String] raise @runtime.RuntimeError {
  let tm = ctx.table_map(@kernel.Cap::mint())
  if event.record_name == entity ||
    same_physical_entity(tm, event.record_name, entity) {
    if event.kind == @core.MutationEventKind::Delete {
      []
    } else if event.record_id.length() > 0 {
      [event.record_id]
    } else {
      []
    }
  } else if tm.is_relation_or_relation_view(event.record_name) {
    let base_rel = tm.resolve_base_relation_name(event.record_name)
    match tm.get_relation(base_rel) {
      Some(rm) => {
        let ids : Array[String] = []
        let rec_opt = match event.record {
          Some(r) => Some(r)
          None => event.old_record
        }
        match rec_opt {
          Some(rec) => {
            if rm.source_entity == entity ||
              same_physical_entity(tm, rm.source_entity, entity) {
              match record_field_id(rec, "source_id") {
                Some(sid) => push_unique_str(ids, sid)
                None => ()
              }
            }
            if rm.target_entity == entity ||
              same_physical_entity(tm, rm.target_entity, entity) {
              match record_field_id(rec, "target_id") {
                Some(tid) => push_unique_str(ids, tid)
                None => ()
              }
            }
          }
          None => ()
        }
        ids
      }
      None => find_all_host_ids(ctx, entity)
    }
  } else {
    find_all_host_ids(ctx, entity)
  }
}

///|
/// Loads the host record for a `Property` computation, handling both Entity and
/// Relation hosts and hydrating any relation hops (or `source.*`/`target.*`
/// endpoints on relation hosts) referenced by `paths`.
async fn load_property_host_record(
  ctx : @runtime.ComputationContext,
  entity : String,
  host_id : String,
  paths : Array[String],
) -> @storage.Record? raise @runtime.RuntimeError {
  if ctx.table_map(@kernel.Cap::mint()).is_relation_or_relation_view(entity) {
    match ctx.find_relation_by_id(entity, host_id) {
      Some(link) => {
        let hydrated = hydrate_relation_records_in_tx(
          ctx,
          entity,
          [link],
          paths,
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
      entity,
      paths,
    )
    ctx.find_one(
      entity,
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(host_id)),
      query=q,
    )
  }
}

///|
/// Filters entity/view records for a `RecordDep` with full SQL 3VL fidelity:
/// pushes down to `@storage.bool_exp_to_match_exp` when every atom is SQL-compilable,
/// and falls back to exact 3VL precomputation (`precompute_entity_atoms` +
/// `eval_bool_exp_with_atom_eval`) for local JSON dot-paths, relation-plus-JSON
/// paths, and ordered `Null` comparisons (`Gt/Gte/Lt/Lte(Null)`).
async fn filter_entity_records_in_tx(
  ctx : @runtime.ComputationContext,
  record_name : String,
  attribute_query : ArrayView[String],
  match_exp : @core.BoolExp?,
) -> Array[@storage.Record] raise @runtime.RuntimeError {
  let tm = ctx.table_map(@kernel.Cap::mint())
  let q = build_entity_attribute_query(tm, record_name, attribute_query)
  match match_exp {
    None => ctx.find_records(record_name, query=q)
    Some(expr) =>
      if bool_exp_all_atoms_sql_compilable(tm, record_name, expr) {
        let compiled_match = @storage.bool_exp_to_match_exp(expr)
        ctx.find_records(record_name, match_exp=compiled_match, query=q)
      } else {
        let all_rows = ctx.find_records(record_name, query=q)
        if all_rows.length() == 0 {
          return []
        }
        let ids : Array[String] = []
        for r in all_rows {
          match r.id() {
            Some(rid) => push_unique_str(ids, rid)
            None => ()
          }
        }
        let pre = precompute_entity_atoms(ctx, record_name, ids, expr)
        let kept : Array[@storage.Record] = []
        for r in all_rows {
          let rid = r.id().unwrap_or("")
          let mut atom_idx : Int32 = 0
          let matched = eval_bool_exp_with_atom_eval(
            expr,
            fn(atom) {
              let cur = atom_idx
              atom_idx = atom_idx + 1
              if cur < pre.length() {
                match pre[cur] {
                  Some(sets) => return lookup_precomputed_atom_tri(sets, rid)
                  None => ()
                }
              }
              eval_match_op_tri(extract_field_from_record(r, atom.key), atom.op)
            },
            lookup_field=Some(fn(k) { extract_field_from_record(r, k) }),
          )
          if matched {
            kept.push(r)
          }
        }
        kept
      }
  }
}

///|
/// Loads, hydrates (`source.*`/`target.*` and deeper endpoint hops), and filters
/// relation/relation-view records for a `RecordDep` with exact SQL 3VL semantics.
async fn filter_relation_records_in_tx(
  ctx : @runtime.ComputationContext,
  record_name : String,
  attribute_query : ArrayView[String],
  match_exp : @core.BoolExp?,
) -> Array[@storage.Record] raise @runtime.RuntimeError {
  let tm = ctx.table_map(@kernel.Cap::mint())
  let links = ctx.find_relations(record_name)
  if links.length() == 0 {
    return []
  }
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
  let hydrated_links = hydrate_relation_records_in_tx(
    ctx, record_name, links, all_paths,
  )
  match match_exp {
    None => hydrated_links
    Some(expr) => {
      let (source_entity, target_entity) = resolve_relation_logical_endpoints(
        tm, record_name,
      )
      let src_ids : Array[String] = []
      let tgt_ids : Array[String] = []
      for link in hydrated_links {
        match record_field_id(link, "source_id") {
          Some(sid) => push_unique_str(src_ids, sid)
          None => ()
        }
        match record_field_id(link, "target_id") {
          Some(tid) => push_unique_str(tgt_ids, tid)
          None => ()
        }
      }
      let pre = precompute_unbound_relation_nested_atoms(
        ctx, source_entity, src_ids, target_entity, tgt_ids, expr,
      )
      let kept : Array[@storage.Record] = []
      for hlink in hydrated_links {
        let sid = record_field_id(hlink, "source_id").unwrap_or("")
        let tid = record_field_id(hlink, "target_id").unwrap_or("")
        let wrapped = wrap_link_record_prefixes(hlink)
        let mut atom_idx : Int32 = 0
        let matched = eval_bool_exp_with_atom_eval(
          expr,
          fn(atom) {
            let cur = atom_idx
            atom_idx = atom_idx + 1
            if cur < pre.length() {
              match pre[cur] {
                Some((side, sets)) => {
                  let ep_id = if side == "source" { sid } else { tid }
                  return lookup_precomputed_atom_tri(sets, ep_id)
                }
                None => ()
              }
            }
            eval_match_op_tri(
              extract_field_from_record(wrapped, atom.key),
              atom.op,
            )
          },
          lookup_field=Some(fn(k) { extract_field_from_record(wrapped, k) }),
        )
        if matched {
          kept.push(hlink)
        }
      }
      kept
    }
  }
}

///|
/// Resolves all (or a selected subset of) declarative `data_deps` inside `ctx.tx`,
/// plus the host record when targeting a `Property` scope.
async fn resolve_data_deps_in_tx(
  ctx : @runtime.ComputationContext,
  target_scope : @runtime.ComputationTarget,
  host_id : String?,
  data_deps : ArrayView[@core.DataDepSpec],
  attribute_query : ArrayView[String],
  selected_aliases : Array[String]?,
) -> ResolvedDataDeps raise @runtime.RuntimeError {
  let tm = ctx.table_map(@kernel.Cap::mint())
  let host_entity = match target_scope {
    @runtime.ComputationTarget::Property(entity~, ..) => Some(entity)
    _ => None
  }
  let host_paths : Array[String] = []
  for aq in attribute_query {
    push_unique_str(host_paths, aq)
  }
  for d in data_deps {
    match d.dep {
      @core.DataDepKind::PropertyDep(property_path~) =>
        if !is_qualified_property_dep(Some(tm), host_entity, property_path) {
          push_unique_str(host_paths, property_path)
        }
      _ => ()
    }
  }
  let host_rec = match (host_entity, host_id) {
    (Some(he), Some(rid)) => load_property_host_record(ctx, he, rid, host_paths)
    _ => None
  }
  let entries : Map[String, ResolvedDataDep] = Map([])
  for d in data_deps {
    match selected_aliases {
      Some(keys) if !keys.contains(d.alias_name) => continue
      _ => ()
    }
    match d.dep {
      @core.DataDepKind::DictionaryDep(dictionary_name~) => {
        let v = ctx.get_global_value(dictionary_name)
        entries.set(d.alias_name, ResolvedDataDep::Value(v))
      }
      @core.DataDepKind::RecordDep(record_name~, attribute_query~, match_exp~) =>
        if tm.is_relation_or_relation_view(record_name) {
          let filtered = filter_relation_records_in_tx(
            ctx, record_name, attribute_query, match_exp,
          )
          entries.set(d.alias_name, ResolvedDataDep::Records(filtered))
        } else {
          let rows = filter_entity_records_in_tx(
            ctx, record_name, attribute_query, match_exp,
          )
          entries.set(d.alias_name, ResolvedDataDep::Records(rows))
        }
      @core.DataDepKind::PropertyDep(property_path~) =>
        if !is_qualified_property_dep(Some(tm), host_entity, property_path) {
          let val = match host_rec {
            Some(hrec) =>
              extract_value_from_hydrated_record(hrec, property_path)
            None => None
          }
          entries.set(d.alias_name, ResolvedDataDep::Value(val))
        } else {
          let segs = split_dotted(property_path)
          let rec_name = segs[0]
          let field_path = join_segments_from(segs, 1)
          let rows = if tm.is_relation_or_relation_view(rec_name) {
            let links = ctx.find_relations(rec_name)
            hydrate_relation_records_in_tx(ctx, rec_name, links, [field_path])
          } else {
            let q = build_entity_attribute_query(tm, rec_name, [field_path])
            ctx.find_records(rec_name, query=q)
          }
          let values : Array[@driver.SqlValue?] = []
          for r in rows {
            values.push(extract_value_from_hydrated_record(r, field_path))
          }
          entries.set(
            d.alias_name,
            ResolvedDataDep::PropertyValues(records=rows, values~),
          )
        }
    }
  }
  ResolvedDataDeps::new(entries, host=host_rec)
}

///|
/// Collects event source subscription keys from declarative `@core.EventDepSpec` list.
fn collect_event_dep_sources(
  event_deps : ArrayView[@core.EventDepSpec],
) -> Array[String] {
  let out : Array[String] = []
  for dep in event_deps {
    if dep.mutation_type == @core.MutationEventKind::Update &&
      dep.keys.length() > 0 {
      for k in dep.keys {
        push_unique_str(out, dep.record_name + "." + top_level_segment(k))
      }
    } else {
      push_unique_str(out, dep.record_name)
      for k in dep.keys {
        push_unique_str(out, dep.record_name + "." + top_level_segment(k))
      }
    }
  }
  out
}

///|
/// Extracts deduplicated exact interaction names for `_InteractionEvent_` dependencies.
/// Returns an empty array if no `_InteractionEvent_` dependency is present or if any
/// `_InteractionEvent_` dependency omits `interaction_names` (wildcard fallback).
fn collect_event_dep_interaction_names(
  event_deps : ArrayView[@core.EventDepSpec],
) -> Array[String] {
  let names : Array[String] = []
  let mut has_interaction_dep = false
  for dep in event_deps {
    if dep.record_name == @core.interaction_event_entity_name {
      has_interaction_dep = true
      if dep.interaction_names.length() == 0 {
        return []
      }
      for iname in dep.interaction_names {
        push_unique_str(names, iname)
      }
    }
  }
  if has_interaction_dep {
    names
  } else {
    []
  }
}

///|
/// Tests whether a single `@storage.RecordMutationEvent` matches `dep`.
fn event_matches_dep(
  dep : @core.EventDepSpec,
  event : @storage.RecordMutationEvent,
) -> Bool {
  if dep.record_name != event.record_name {
    return false
  }
  let kind_ok = dep.mutation_type == @core.MutationEventKind::Any ||
    dep.mutation_type == event.kind
  if !kind_ok {
    return false
  }
  if dep.interaction_names.length() > 0 {
    let ev_interaction = match event.record {
      Some(rec) => rec.get("interaction_name").bind(@driver.SqlValue::as_text)
      None => None
    }
    match ev_interaction {
      Some(iname) if dep.interaction_names.contains(iname) => ()
      _ => return false
    }
  }
  if dep.keys.length() == 0 {
    return true
  }
  match event.kind {
    @core.MutationEventKind::Update => {
      for k in dep.keys {
        let top = top_level_segment(k)
        if event.changed_keys.contains(k) || event.changed_keys.contains(top) {
          return true
        }
      }
      false
    }
    @core.MutationEventKind::Create =>
      if event.changed_keys.length() > 0 {
        for k in dep.keys {
          let top = top_level_segment(k)
          if event.changed_keys.contains(k) || event.changed_keys.contains(top) {
            return true
          }
        }
        false
      } else {
        match event.record {
          Some(rec) => {
            for k in dep.keys {
              match extract_field_from_record(rec, k) {
                Some(@driver.SqlValue::Null) | None => ()
                Some(_) => return true
              }
            }
            false
          }
          None => false
        }
      }
    @core.MutationEventKind::Delete =>
      match event.old_record {
        Some(rec) => {
          for k in dep.keys {
            match extract_field_from_record(rec, k) {
              Some(@driver.SqlValue::Null) | None => ()
              Some(_) => return true
            }
          }
          false
        }
        None => true
      }
    @core.MutationEventKind::Any => true
  }
}

///|
/// Returns true if `event` matches at least one `EventDepSpec` (short-circuiting
/// on first match so overlapping event dependencies never trigger duplicate fires).
fn event_matches_any_dep(
  deps : ArrayView[@core.EventDepSpec],
  event : @storage.RecordMutationEvent,
) -> Bool {
  for dep in deps {
    if event_matches_dep(dep, event) {
      return true
    }
  }
  false
}
