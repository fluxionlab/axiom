///|
/// Returns `Some((host_entity, fk_property))` when `rel_name` resolves to an
/// inline foreign-key relation layout, or `None` otherwise.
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
              host_entity~,
              fk_property~,
              ..
            ) => Some((host_entity, fk_property))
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
          let host_has_col_or_rel = table_map_entity_has_field(tm, he, first) ||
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
fn build_entity_attribute_query(
  table_map : @storage.EntityToTableMap,
  entity_name : String,
  paths : Array[String],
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
        // Hydrate deeper relation hops (if segs[1] is itself a relation endpoint on ep1.target_entity)
        let mut cur_ent = ep1.target_entity
        let mut parent_sub_idx : Int32? = None
        for hop = 1; hop < segs.length() - 1; hop = hop + 1 {
          let seg = segs[hop]
          match table_map.get_relation_endpoint(cur_ent, seg) {
            None => break
            Some(next_ep) => {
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
              parent_sub_idx = Some(added_idx)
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
/// Extracts a scalar or JSON value from a hydrated `@storage.Record`, supporting
/// local fields, JSON dotted paths, and hydrated to-one relation hops.
fn extract_value_from_hydrated_record(
  rec : @storage.Record,
  path : String,
) -> @driver.SqlValue? {
  match extract_field_from_record(rec, path) {
    Some(v) => return Some(v)
    None => ()
  }
  if !path.contains(".") {
    return None
  }
  let segs = split_dotted(path)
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
/// Appends dependency source keys for a single `record_name` + optional dotted paths.
fn collect_record_path_dep_sources(
  target_scope : @runtime.ComputationTarget,
  table_map : @storage.EntityToTableMap?,
  record_name : String,
  paths : Array[String],
  include_record_root : Bool,
  out : Array[String],
) -> Unit {
  let add = fn(k : String) -> Unit {
    if !agg_is_self_target_key(target_scope, k) {
      push_unique_str(out, k)
    }
  }
  if include_record_root {
    add(record_name)
    match inline_fk_host_info(table_map, record_name) {
      Some((host_ent, fk_prop)) => {
        add(host_ent)
        add(host_ent + "." + fk_prop)
      }
      None => ()
    }
  }
  for raw_path in paths {
    if raw_path == "*" || raw_path.length() == 0 {
      add(record_name)
      continue
    }
    let segs = split_dotted(raw_path)
    if segs.length() == 0 {
      continue
    }
    let seg0 = segs[0]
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
              add(ep.relation_name)
              match inline_fk_host_info(table_map, ep.relation_name) {
                Some((fk_host, fk_prop)) => {
                  add(fk_host)
                  add(fk_host + "." + fk_prop)
                }
                None => ()
              }
              add(ep.target_entity)
              let next_seg = segs[i + 1]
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
  data_deps : Array[@core.DataDepSpec],
  attribute_query : Array[String],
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
        let has_star = attribute_query.contains("*")
        collect_record_path_dep_sources(
          target_scope, table_map, he, attribute_query, has_star, out,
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
          target_scope, table_map, record_name, all_paths, true, out,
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
            false,
            out,
          )
          match inline_fk_host_info(table_map, rec_name) {
            Some((fk_host, fk_prop)) => {
              add(fk_host)
              add(fk_host + "." + fk_prop)
            }
            None => ()
          }
        } else {
          match host_entity {
            Some(he) =>
              collect_record_path_dep_sources(
                target_scope,
                table_map,
                he,
                [property_path],
                false,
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
/// in `watched_paths` (or matches wildcard `"*"` / empty `changed_keys`).
fn changed_keys_match_paths(
  changed_keys : Array[String],
  watched_paths : Array[String],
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
  for wp in watched_paths {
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
/// Checks whether a mutation event hits any relation hop traversed by `paths` starting at `root_entity`.
fn event_hits_path_relation_hop(
  table_map : @storage.EntityToTableMap?,
  root_entity : String,
  paths : Array[String],
  event : @storage.RecordMutationEvent,
) -> Bool {
  match table_map {
    None => false
    Some(tm) => {
      for raw_path in paths {
        if raw_path == "*" || !raw_path.contains(".") {
          continue
        }
        let segs = split_dotted(raw_path)
        let mut cur_ent = root_entity
        for i = 0; i < segs.length() - 1; i = i + 1 {
          match tm.get_relation_endpoint(cur_ent, segs[i]) {
            None => break
            Some(ep) => {
              if event.record_name == ep.relation_name {
                return true
              }
              match inline_fk_host_info(table_map, ep.relation_name) {
                Some((fk_host, fk_prop)) if event.record_name == fk_host =>
                  if event.kind != @core.MutationEventKind::Update ||
                    event.changed_keys.length() == 0 ||
                    event.changed_keys.contains(fk_prop) {
                    return true
                  }
                _ => ()
              }
              if event.record_name == ep.target_entity {
                if event.kind != @core.MutationEventKind::Update ||
                  event.changed_keys.length() == 0 {
                  return true
                }
                let next_seg = segs[i + 1]
                if event.changed_keys.contains(next_seg) ||
                  event.changed_keys.contains(top_level_segment(next_seg)) {
                  return true
                }
              }
              cur_ent = ep.target_entity
            }
          }
        }
      }
      false
    }
  }
}

///|
/// Determines whether `event` is relevant to `data_deps` or host `attribute_query`.
fn data_deps_event_relevant(
  target_scope : @runtime.ComputationTarget,
  table_map : @storage.EntityToTableMap?,
  data_deps : Array[@core.DataDepSpec],
  attribute_query : Array[String],
  event : @storage.RecordMutationEvent,
) -> Bool {
  let (host_entity, self_prop) = match target_scope {
    @runtime.ComputationTarget::Property(entity~, property~) =>
      (Some(entity), Some(property))
    _ => (None, None)
  }
  match host_entity {
    Some(he) =>
      if attribute_query.length() > 0 {
        if event.record_name == he {
          match event.kind {
            @core.MutationEventKind::Create => return true
            @core.MutationEventKind::Delete => ()
            @core.MutationEventKind::Update =>
              if changed_keys_match_paths(
                  event.changed_keys,
                  attribute_query,
                  self_prop,
                ) {
                return true
              }
            @core.MutationEventKind::Any => return true
          }
        } else if event_hits_path_relation_hop(
            table_map, he, attribute_query, event,
          ) {
          return true
        }
      }
    None => ()
  }
  for d in data_deps {
    match d.dep {
      @core.DataDepKind::DictionaryDep(dictionary_name~) =>
        if event.record_name == @runtime.real_dictionary_table_name &&
          event.record_id == dictionary_name {
          return true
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
            return true
          }
          if attribute_query.length() == 0 || attribute_query.contains("*") {
            return true
          }
          if changed_keys_match_paths(event.changed_keys, watched, None) {
            return true
          }
        }
        match inline_fk_host_info(table_map, record_name) {
          Some((fk_host, fk_prop)) if event.record_name == fk_host =>
            if event.kind != @core.MutationEventKind::Update ||
              event.changed_keys.length() == 0 ||
              event.changed_keys.contains(fk_prop) {
              return true
            }
          _ => ()
        }
        if event_hits_path_relation_hop(table_map, record_name, watched, event) {
          return true
        }
      }
      @core.DataDepKind::PropertyDep(property_path~) =>
        if is_qualified_property_dep(table_map, host_entity, property_path) {
          let segs = split_dotted(property_path)
          let rec_name = segs[0]
          let rest = join_segments_from(segs, 1)
          if event.record_name == rec_name {
            if event.kind != @core.MutationEventKind::Update {
              return true
            }
            if changed_keys_match_paths(event.changed_keys, [rest], None) {
              return true
            }
          }
          if event_hits_path_relation_hop(table_map, rec_name, [rest], event) {
            return true
          }
        } else {
          match host_entity {
            Some(he) =>
              if event.record_name == he {
                match event.kind {
                  @core.MutationEventKind::Create => return true
                  @core.MutationEventKind::Delete => ()
                  @core.MutationEventKind::Update =>
                    if changed_keys_match_paths(
                        event.changed_keys,
                        [property_path],
                        self_prop,
                      ) {
                      return true
                    }
                  @core.MutationEventKind::Any => return true
                }
              } else if event_hits_path_relation_hop(
                  table_map,
                  he,
                  [property_path],
                  event,
                ) {
                return true
              }
            None => ()
          }
        }
    }
  }
  false
}

///|
/// Loads the host record for a `Property` computation, handling both Entity and
/// Relation hosts and hydrating any relation hops referenced by `paths`.
async fn load_property_host_record(
  ctx : @runtime.ComputationContext,
  entity : String,
  host_id : String,
  paths : Array[String],
) -> @storage.Record? raise @runtime.RuntimeError {
  if ctx.storage.table_map.is_relation_or_relation_view(entity) {
    ctx.find_relation_by_id(entity, host_id)
  } else {
    let q = build_entity_attribute_query(ctx.storage.table_map, entity, paths)
    ctx.find_one(
      entity,
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(host_id)),
      query=q,
    )
  }
}

///|
/// Resolves all (or a selected subset of) declarative `data_deps` inside `ctx.tx`,
/// plus the host record when targeting a `Property` scope.
async fn resolve_data_deps_in_tx(
  ctx : @runtime.ComputationContext,
  target_scope : @runtime.ComputationTarget,
  host_id : String?,
  data_deps : Array[@core.DataDepSpec],
  attribute_query : Array[String],
  selected_aliases : Array[String]?,
) -> ResolvedDataDeps raise @runtime.RuntimeError {
  let tm = ctx.storage.table_map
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
          let links = ctx.find_relations(record_name)
          let filtered = match match_exp {
            None => links
            Some(expr) => {
              let kept : Array[@storage.Record] = []
              for link in links {
                let wrapped = wrap_link_record_prefixes(link)
                if eval_record_bool_exp(expr, wrapped) {
                  kept.push(link)
                }
              }
              kept
            }
          }
          entries.set(d.alias_name, ResolvedDataDep::Records(filtered))
        } else {
          let compiled_match = match match_exp {
            Some(expr) => @storage.bool_exp_to_match_exp(expr)
            None => @storage.MatchExp::All
          }
          let q = build_entity_attribute_query(tm, record_name, attribute_query)
          let rows = ctx.find_records(
            record_name,
            match_exp=compiled_match,
            query=q,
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
            ctx.find_relations(rec_name)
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
  event_deps : Array[@core.EventDepSpec],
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
  deps : Array[@core.EventDepSpec],
  event : @storage.RecordMutationEvent,
) -> Bool {
  for dep in deps {
    if event_matches_dep(dep, event) {
      return true
    }
  }
  false
}
