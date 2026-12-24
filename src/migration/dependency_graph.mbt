///|
/// Single authoritative property-level dependency graph built purely from `MigrationManifest`.
/// Shared by both:
/// - `diff.mbt` (`build_affected_rebuild_plan_from_seeds`) for dirty propagation;
/// - `recompute_executor.mbt` (`sort_rebuild_plan_topologically`) for topological execution ordering.
///
/// Explicitly separates three disjoint logical channels:
/// - `lifecycle:<Record>`   : row creation/deletion or view membership enter/leave on `<Record>`
/// - `prop:<Record>.<Prop>` : value mutation of property `<Prop>` on `<Record>`
/// - `allprops:<Record>`    : consumer-side wildcard matching any `prop:<Record>.*` or `lifecycle:<Record>`
/// - `dict:<Dictionary>`    : value mutation of global dictionary `<Dictionary>`

///|
priv struct ChannelClosure {
  channels : Map[String, Bool]
  dirty_prop_records : Map[String, Bool]
  deleting_records : Map[String, Bool]
}

///|
fn ChannelClosure::new() -> ChannelClosure {
  { channels: Map([]), dirty_prop_records: Map([]), deleting_records: Map([]), }
}

///|
fn ChannelClosure::add_channel(self : ChannelClosure, ch : String) -> Bool {
  if ch.length() == 0 || self.channels.contains(ch) {
    return false
  }
  self.channels.set(ch, true)
  if ch.has_prefix("prop:") {
    let rest = ch[5:].to_owned()
    let parts = rest.split(".").collect()
    if parts.length() >= 2 {
      let rec_name = parts[0].to_owned()
      if rec_name.length() > 0 {
        self.dirty_prop_records.set(rec_name, true)
      }
    }
  }
  true
}

///|
fn ChannelClosure::add_deleting_record(
  self : ChannelClosure,
  rec_name : String,
) -> Bool {
  if rec_name.length() == 0 {
    return false
  }
  let mut changed = self.add_channel("lifecycle:" + rec_name)
  if !self.deleting_records.contains(rec_name) {
    self.deleting_records.set(rec_name, true)
    changed = true
  }
  changed
}

///|
/// Matches a consumer channel (`lifecycle:*`, `prop:*.*`, `allprops:*`, `dict:*`)
/// against this producer/dirty closure without conflating ordinary properties with
/// record lifecycle.
fn ChannelClosure::matches(
  self : ChannelClosure,
  consumer_channel : String,
) -> Bool {
  if self.channels.contains(consumer_channel) {
    return true
  }
  if consumer_channel.has_prefix("allprops:") {
    let rec_name = consumer_channel[9:].to_owned()
    if self.channels.contains("lifecycle:" + rec_name) ||
      self.dirty_prop_records.contains(rec_name) {
      return true
    }
  }
  false
}

///|
priv struct ComputationChannelConsumption {
  data_channels : Array[String]
  host_record : String?
}

///|
priv struct MigrationDependencyGraph {
  manifest : MigrationManifest
  view_parents : Map[String, Array[String]]
  view_children : Map[String, Array[String]]
  filtered_trigger_channels : Array[(String, Array[String])]
  merged_sources : Array[(String, Array[String])]
  comp_consumes : Map[String, ComputationChannelConsumption]
}

///|
fn dep_graph_push_unique(arr : Array[String], val : String) -> Unit {
  if val.length() > 0 && !arr.contains(val) {
    arr.push(val)
  }
}

///|
fn dep_graph_map_push_unique(
  m : Map[String, Array[String]],
  key : String,
  val : String,
) -> Unit {
  if key.length() == 0 || val.length() == 0 {
    return
  }
  match m.get(key) {
    Some(arr) => if !arr.contains(val) { arr.push(val) }
    None => m.set(key, [val])
  }
}

///|
/// Extracts all `BoolExp::Atom.key` paths from canonical encoded `BoolExp` JSON
/// (matching `manifest.mbt::encode_bool_exp`).
fn extract_bool_exp_atom_keys(json : Json, out : Array[String]) -> Unit {
  if flat_parts(json) is Some((_, terms, _)) {
    for term in terms {
      extract_bool_exp_atom_keys(term, out)
    }
    return
  }
  match json {
    Json::Object(obj) =>
      match obj.get("tag") {
        Some(Json::String("Atom")) =>
          match obj.get("key") {
            Some(Json::String(k)) => dep_graph_push_unique(out, k)
            _ => ()
          }
        Some(Json::String("And")) | Some(Json::String("Or")) => {
          match obj.get("left") {
            Some(l) => extract_bool_exp_atom_keys(l, out)
            None => ()
          }
          match obj.get("right") {
            Some(r) => extract_bool_exp_atom_keys(r, out)
            None => ()
          }
        }
        Some(Json::String("Not")) =>
          match obj.get("inner") {
            Some(inner) => extract_bool_exp_atom_keys(inner, out)
            None => ()
          }
        Some(Json::String("HierarchyMatch")) =>
          match obj.get("parent_key") {
            Some(Json::String(pk)) => dep_graph_push_unique(out, pk)
            _ => ()
          }
        Some(Json::String("FieldRef")) => {
          match obj.get("lhs") {
            Some(Json::String(l)) => dep_graph_push_unique(out, l)
            _ => ()
          }
          match obj.get("rhs") {
            Some(Json::String(r)) => dep_graph_push_unique(out, r)
            _ => ()
          }
        }
        Some(Json::String("Exists")) | Some(Json::String("NotExists")) =>
          match obj.get("join_pairs") {
            Some(Json::Array(pairs)) =>
              for pair in pairs {
                match pair {
                  Json::Object(po) =>
                    match po.get("host_property") {
                      Some(Json::String(hp)) if hp.length() > 0 =>
                        dep_graph_push_unique(out, hp)
                      _ => ()
                    }
                  _ => ()
                }
              }
            _ => ()
          }
        _ => ()
      }
    _ => ()
  }
}

///|
fn dep_graph_collect_view_ancestors(
  view_parents : Map[String, Array[String]],
  record_name : String,
) -> Array[String] {
  let out : Array[String] = [record_name]
  let mut idx = 0
  while idx < out.length() {
    let cur = out[idx]
    idx = idx + 1
    match view_parents.get(cur) {
      Some(parents) =>
        for p in parents {
          if !out.contains(p) {
            out.push(p)
          }
        }
      None => ()
    }
  }
  out
}

///|
fn dep_graph_find_relation_endpoints(
  manifest : MigrationManifest,
  view_parents : Map[String, Array[String]],
  relation_by_name : Map[String, RelationManifest],
  host_record : String,
  seg : String,
) -> Array[(RelationManifest, String)] {
  let out : Array[(RelationManifest, String)] = []
  if host_record.length() == 0 || seg.length() == 0 {
    return out
  }
  // If host_record is a relation (or relation view), `source` / `target` traverse to its endpoints.
  match relation_by_name.get(host_record) {
    Some(rel) => {
      if seg == "source" {
        out.push((rel, rel.source))
        return out
      }
      if seg == "target" {
        out.push((rel, rel.target))
        return out
      }
    }
    None => ()
  }
  let host_candidates = dep_graph_collect_view_ancestors(
    view_parents, host_record,
  )
  for r in manifest.relations {
    let matches_source = host_candidates.contains(r.source) &&
      r.source_property == seg
    let matches_target = host_candidates.contains(r.target) &&
      r.target_property == seg
    let matches_symmetric = r.is_symmetric &&
      (host_candidates.contains(r.source) || host_candidates.contains(r.target)) &&
      (r.source_property == seg || r.target_property == seg)
    if matches_source {
      out.push((r, r.target))
    }
    if matches_target {
      out.push((r, r.source))
    }
    if matches_symmetric && !matches_source && !matches_target {
      out.push((r, r.source))
      if r.target != r.source {
        out.push((r, r.target))
      }
    }
  }
  out
}

///|
fn dep_graph_strip_link_alias(path : String) -> (Bool, String) {
  if path.has_prefix("&.") {
    (true, path[2:].to_owned())
  } else if path.has_prefix("link.") {
    (true, path[5:].to_owned())
  } else {
    (false, path)
  }
}

///|
fn dep_graph_split_path(path : String) -> Array[String] {
  let out : Array[String] = []
  for part in path.split(".") {
    let s = part.to_owned()
    if s.length() > 0 {
      out.push(s)
    }
  }
  out
}

///|
fn dep_graph_join_from(segs : Array[String], start : Int32) -> String {
  let buf = StringBuilder()
  for i = start; i < segs.length(); i = i + 1 {
    if i > start {
      buf.write_char('.')
    }
    buf.write_string(segs[i])
  }
  buf.to_string()
}

///|
fn dep_graph_record_has_prop(
  entity_props_by_name : Map[String, Map[String, Bool]],
  relation_props_by_name : Map[String, Map[String, Bool]],
  view_parents : Map[String, Array[String]],
  record_name : String,
  prop_name : String,
) -> Bool {
  let ancestors = dep_graph_collect_view_ancestors(view_parents, record_name)
  for rec in ancestors {
    match entity_props_by_name.get(rec) {
      Some(pm) if pm.contains(prop_name) => return true
      _ => ()
    }
    match relation_props_by_name.get(rec) {
      Some(pm) if pm.contains(prop_name) => return true
      _ => ()
    }
  }
  false
}

///|
/// Resolves a dotted property / relation traversal path starting at `root_record`
/// into exact `lifecycle:<R>`, `prop:<R>.<P>`, and `allprops:<R>` channels.
fn dep_graph_resolve_path(
  manifest : MigrationManifest,
  view_parents : Map[String, Array[String]],
  relation_by_name : Map[String, RelationManifest],
  root_record : String,
  raw_path : String,
  add : (String) -> Unit,
  depth~ : Int32 = 0,
) -> Unit {
  if root_record.length() == 0 || raw_path.length() == 0 || depth > 8 {
    return
  }
  if raw_path == "*" {
    add("allprops:" + root_record)
    return
  }
  let (is_link_alias, stripped) = dep_graph_strip_link_alias(raw_path)
  if is_link_alias {
    dep_graph_resolve_path(
      manifest,
      view_parents,
      relation_by_name,
      root_record,
      stripped,
      add,
      depth=depth + 1,
    )
    return
  }
  let segs = dep_graph_split_path(raw_path)
  if segs.length() == 0 {
    return
  }
  let seg = segs[0]
  if seg == "*" {
    add("allprops:" + root_record)
    return
  }
  let endpoints = dep_graph_find_relation_endpoints(
    manifest, view_parents, relation_by_name, root_record, seg,
  )
  if endpoints.length() > 0 {
    for pair in endpoints {
      let (rel, opp) = pair
      add("lifecycle:" + rel.name)
      add("lifecycle:" + opp)
      if segs.length() == 1 {
        // Bare relation endpoint reference
        add("prop:" + root_record + "." + seg)
      } else {
        let next_seg = segs[1]
        if (next_seg == "&" || next_seg == "link") && segs.length() >= 3 {
          let rel_rest = dep_graph_join_from(segs, 2)
          dep_graph_resolve_path(
            manifest,
            view_parents,
            relation_by_name,
            rel.name,
            rel_rest,
            add,
            depth=depth + 1,
          )
        } else {
          let opp_rest = dep_graph_join_from(segs, 1)
          dep_graph_resolve_path(
            manifest,
            view_parents,
            relation_by_name,
            opp,
            opp_rest,
            add,
            depth=depth + 1,
          )
        }
      }
    }
  } else {
    // Direct scalar/JSON property on `root_record`
    add("prop:" + root_record + "." + seg)
  }
}

///|
/// Resolves a field/path inside a property-level aggregation bound to `(rel, opp_entity)`
/// (handling both opposite-entity properties and relation-owned properties via `&.`/`link.`
/// or declared relation property names).
fn dep_graph_resolve_rel_agg_field(
  manifest : MigrationManifest,
  view_parents : Map[String, Array[String]],
  relation_by_name : Map[String, RelationManifest],
  entity_props_by_name : Map[String, Map[String, Bool]],
  relation_props_by_name : Map[String, Map[String, Bool]],
  rel : RelationManifest,
  opp_entity : String,
  field_path : String,
  add : (String) -> Unit,
) -> Unit {
  if field_path.length() == 0 {
    return
  }
  if field_path == "*" {
    add("allprops:" + opp_entity)
    return
  }
  let (is_link_alias, stripped) = dep_graph_strip_link_alias(field_path)
  if is_link_alias {
    dep_graph_resolve_path(
      manifest,
      view_parents,
      relation_by_name,
      rel.name,
      stripped,
      add,
    )
    return
  }
  dep_graph_resolve_path(
    manifest, view_parents, relation_by_name, opp_entity, field_path, add,
  )
  let segs = dep_graph_split_path(field_path)
  if segs.length() > 0 &&
    dep_graph_record_has_prop(
      entity_props_by_name,
      relation_props_by_name,
      view_parents,
      rel.name,
      segs[0],
    ) {
    dep_graph_resolve_path(
      manifest,
      view_parents,
      relation_by_name,
      rel.name,
      field_path,
      add,
    )
  }
}

///|
fn extract_string_array_field(
  obj : Map[String, Json],
  key : String,
) -> Array[String] {
  let out : Array[String] = []
  match obj.get(key) {
    Some(Json::Array(arr)) =>
      for item in arr {
        match item {
          Json::String(s) => out.push(s)
          _ => ()
        }
      }
    _ => ()
  }
  out
}

///|
fn extract_non_empty_string_field(
  obj : Map[String, Json],
  key : String,
) -> String? {
  match obj.get(key) {
    Some(Json::String(s)) if s.length() > 0 => Some(s)
    _ => None
  }
}

///|
fn dep_graph_resolve_data_deps_array(
  manifest : MigrationManifest,
  entity_names : Map[String, Bool],
  relation_by_name : Map[String, RelationManifest],
  entity_props_by_name : Map[String, Map[String, Bool]],
  relation_props_by_name : Map[String, Map[String, Bool]],
  view_parents : Map[String, Array[String]],
  comp : ComputationManifest,
  host_record : String?,
  dd : Map[String, Json],
  add : (String) -> Unit,
) -> Unit {
  match dd.get("data_deps") {
    Some(Json::Array(arr)) =>
      for item in arr {
        match item {
          Json::Object(dep_obj) =>
            match dep_obj.get("dep") {
              Some(Json::Object(kind_obj)) =>
                match kind_obj.get("tag") {
                  Some(Json::String("RecordDep")) =>
                    match
                      extract_non_empty_string_field(kind_obj, "record_name") {
                      Some(rn) => {
                        add("lifecycle:" + rn)
                        let dep_aq = extract_string_array_field(
                          kind_obj, "attribute_query",
                        )
                        if dep_aq.length() == 0 || dep_aq.contains("*") {
                          add("allprops:" + rn)
                        } else {
                          for p in dep_aq {
                            dep_graph_resolve_path(
                              manifest, view_parents, relation_by_name, rn, p, add,
                            )
                          }
                        }
                        match kind_obj.get("match_exp") {
                          Some(me) => {
                            let dep_mkeys : Array[String] = []
                            extract_bool_exp_atom_keys(me, dep_mkeys)
                            for mk in dep_mkeys {
                              dep_graph_resolve_path(
                                manifest, view_parents, relation_by_name, rn, mk,
                                add,
                              )
                            }
                          }
                          None => ()
                        }
                      }
                      None => ()
                    }
                  Some(Json::String("PropertyDep")) =>
                    match
                      extract_non_empty_string_field(kind_obj, "property_path") {
                      Some(pp) => {
                        let segs = dep_graph_split_path(pp)
                        if segs.length() >= 2 {
                          let first = segs[0]
                          let host_is_rel = (
                              comp.target_kind == "property" ||
                              comp.target_kind == "properties"
                            ) &&
                            relation_by_name.contains(comp.target_record)
                          let is_host_relative = match host_record {
                            Some(hr) => {
                              let is_rel_alias = host_is_rel &&
                                (
                                  first == "source" ||
                                  first == "target" ||
                                  first == "link" ||
                                  first == "&"
                                )
                              let host_has = is_rel_alias ||
                                dep_graph_record_has_prop(
                                  entity_props_by_name, relation_props_by_name, view_parents,
                                  hr, first,
                                ) ||
                                dep_graph_find_relation_endpoints(
                                  manifest, view_parents, relation_by_name, hr, first,
                                ).length() >
                                0
                              if host_has {
                                true
                              } else {
                                !(entity_names.contains(first) ||
                                relation_by_name.contains(first))
                              }
                            }
                            None => false
                          }
                          if is_host_relative {
                            match host_record {
                              Some(hr) =>
                                dep_graph_resolve_path(
                                  manifest, view_parents, relation_by_name, hr, pp,
                                  add,
                                )
                              None => ()
                            }
                          } else {
                            add("lifecycle:" + first)
                            let rest = dep_graph_join_from(segs, 1)
                            dep_graph_resolve_path(
                              manifest, view_parents, relation_by_name, first, rest,
                              add,
                            )
                          }
                        } else if segs.length() == 1 {
                          let seg = segs[0]
                          match host_record {
                            Some(hr) =>
                              dep_graph_resolve_path(
                                manifest, view_parents, relation_by_name, hr, seg,
                                add,
                              )
                            None => ()
                          }
                          if (
                              entity_names.contains(seg) ||
                              relation_by_name.contains(seg)
                            ) &&
                            host_record != Some(seg) {
                            add("lifecycle:" + seg)
                            add("allprops:" + seg)
                          }
                        }
                      }
                      None => ()
                    }
                  Some(Json::String("DictionaryDep")) =>
                    match
                      extract_non_empty_string_field(
                        kind_obj, "dictionary_name",
                      ) {
                      Some(dn) => add("dict:" + dn)
                      None => ()
                    }
                  _ => ()
                }
              _ => ()
            }
          _ => ()
        }
      }
    _ => ()
  }
}

///|
fn extract_computation_consumption(
  manifest : MigrationManifest,
  entity_names : Map[String, Bool],
  relation_by_name : Map[String, RelationManifest],
  entity_props_by_name : Map[String, Map[String, Bool]],
  relation_props_by_name : Map[String, Map[String, Bool]],
  view_parents : Map[String, Array[String]],
  comp : ComputationManifest,
) -> ComputationChannelConsumption {
  let host_record : String? = if comp.target_kind == "property" ||
    comp.target_kind == "properties" {
    Some(comp.target_record)
  } else {
    None
  }
  let data_channels : Array[String] = []
  let add = fn(ch : String) -> Unit { dep_graph_push_unique(data_channels, ch) }
  // What the scope and the condition of a sequence read is there before it gives
  // numbers. A change of it gives none anew (`is_computation_dirtied`).
  if comp.computation_type == "ScopedSequence" {
    let paths : Array[String] = []
    if comp.spec_json is { "args": { "allocation": allocation, .. }, .. } {
      if allocation is { "scope": Array(items), .. } {
        for item in items {
          if item is { "path": String(path), .. } {
            paths.push(path)
          }
        }
      }
      if allocation is { "match_exp": condition, .. } {
        extract_bool_exp_atom_keys(condition, paths)
      }
    }
    for path in paths {
      dep_graph_resolve_path(
        manifest,
        view_parents,
        relation_by_name,
        comp.target_record,
        path,
        add,
      )
    }
    return { data_channels, host_record, }
  }
  // Event-based computations consume no data channels.
  if comp.is_event_based {
    return { data_channels: [], host_record, }
  }

  let spec_obj = match comp.spec_json {
    Json::Object(o) => o
    _ => return { data_channels, host_record, }
  }
  let dd = match spec_obj.get("data_deps") {
    Some(Json::Object(o)) => o
    _ => Map([])
  }
  let args_obj = match spec_obj.get("args") {
    Some(Json::Object(o)) => o
    _ => Map([])
  }
  let fn_obj = match spec_obj.get("function") {
    Some(Json::Object(o)) => o
    _ => Map([])
  }

  let match_keys : Array[String] = []
  match args_obj.get("match_exp") {
    Some(me) => extract_bool_exp_atom_keys(me, match_keys)
    None => ()
  }
  let aq = extract_string_array_field(dd, "attribute_query")
  let has_callback = extract_non_empty_string_field(fn_obj, "callback_name")
    is Some(_)
  let value_field_opt = extract_non_empty_string_field(args_obj, "value_field")
  let weight_field_opt = extract_non_empty_string_field(
    args_obj, "weight_field",
  )
  let order_field_opt = extract_non_empty_string_field(args_obj, "order_field")
  let tie_breaker_opt = extract_non_empty_string_field(
    args_obj, "tie_breaker_field",
  )

  let resolve_agg_fields_on_record = fn(rn : String) -> Unit {
    add("lifecycle:" + rn)
    match value_field_opt {
      Some(vf) =>
        dep_graph_resolve_path(
          manifest, view_parents, relation_by_name, rn, vf, add,
        )
      None => ()
    }
    match weight_field_opt {
      Some(wf) =>
        dep_graph_resolve_path(
          manifest, view_parents, relation_by_name, rn, wf, add,
        )
      None => ()
    }
    match order_field_opt {
      Some(of) =>
        dep_graph_resolve_path(
          manifest, view_parents, relation_by_name, rn, of, add,
        )
      None => ()
    }
    match tie_breaker_opt {
      Some(tf) =>
        dep_graph_resolve_path(
          manifest, view_parents, relation_by_name, rn, tf, add,
        )
      None => ()
    }
    for mk in match_keys {
      dep_graph_resolve_path(
        manifest, view_parents, relation_by_name, rn, mk, add,
      )
    }
    if has_callback && (aq.length() == 0 || aq.contains("*")) {
      add("allprops:" + rn)
    } else {
      for p in aq {
        dep_graph_resolve_path(
          manifest, view_parents, relation_by_name, rn, p, add,
        )
      }
    }
  }

  let resolve_agg_fields_on_rel = fn(
    rel : RelationManifest,
    opp : String,
  ) -> Unit {
    add("lifecycle:" + rel.name)
    add("lifecycle:" + opp)
    match value_field_opt {
      Some(vf) =>
        dep_graph_resolve_rel_agg_field(
          manifest, view_parents, relation_by_name, entity_props_by_name, relation_props_by_name,
          rel, opp, vf, add,
        )
      None => ()
    }
    match weight_field_opt {
      Some(wf) =>
        dep_graph_resolve_rel_agg_field(
          manifest, view_parents, relation_by_name, entity_props_by_name, relation_props_by_name,
          rel, opp, wf, add,
        )
      None => ()
    }
    match order_field_opt {
      Some(of) =>
        dep_graph_resolve_rel_agg_field(
          manifest, view_parents, relation_by_name, entity_props_by_name, relation_props_by_name,
          rel, opp, of, add,
        )
      None => ()
    }
    match tie_breaker_opt {
      Some(tf) =>
        dep_graph_resolve_rel_agg_field(
          manifest, view_parents, relation_by_name, entity_props_by_name, relation_props_by_name,
          rel, opp, tf, add,
        )
      None => ()
    }
    for mk in match_keys {
      dep_graph_resolve_rel_agg_field(
        manifest, view_parents, relation_by_name, entity_props_by_name, relation_props_by_name,
        rel, opp, mk, add,
      )
    }
    if has_callback && (aq.length() == 0 || aq.contains("*")) {
      add("allprops:" + opp)
    } else {
      for p in aq {
        dep_graph_resolve_rel_agg_field(
          manifest, view_parents, relation_by_name, entity_props_by_name, relation_props_by_name,
          rel, opp, p, add,
        )
      }
    }
  }

  match comp.computation_type {
    "Count"
    | "Summation"
    | "WeightedSummation"
    | "Average"
    | "Every"
    | "Any"
    | "Min"
    | "Max"
    | "LatestBy" => {
      let mut handled_join_key = false
      match dd.get("join_key") {
        Some(Json::Object(jk_obj)) =>
          match jk_obj.get("tag") {
            Some(Json::String("KeyEquiJoin")) => {
              handled_join_key = true
              let rn = extract_non_empty_string_field(dd, "record_name").unwrap_or(
                "",
              )
              if rn.length() > 0 {
                resolve_agg_fields_on_record(rn)
              }
              match jk_obj.get("pairs") {
                Some(Json::Array(pairs)) =>
                  for p in pairs {
                    match p {
                      Json::Object(po) => {
                        match
                          (
                            host_record,
                            extract_non_empty_string_field(po, "host_property"),
                          ) {
                          (Some(hr), Some(hp)) => add("prop:" + hr + "." + hp)
                          _ => ()
                        }
                        match
                          extract_non_empty_string_field(po, "source_property") {
                          Some(sp) if rn.length() > 0 =>
                            add("prop:" + rn + "." + sp)
                          _ => ()
                        }
                      }
                      _ => ()
                    }
                  }
                _ => ()
              }
            }
            Some(Json::String("RelationPath")) => {
              handled_join_key = true
              match extract_non_empty_string_field(jk_obj, "relation_name") {
                Some(rel_name) =>
                  match relation_by_name.get(rel_name) {
                    Some(rel) => {
                      let dir = extract_non_empty_string_field(
                        jk_obj, "direction",
                      ).unwrap_or("FromSource")
                      let opp = if dir == "FromTarget" {
                        rel.source
                      } else {
                        rel.target
                      }
                      resolve_agg_fields_on_rel(rel, opp)
                    }
                    None => add("lifecycle:" + rel_name)
                  }
                None => ()
              }
            }
            _ => ()
          }
        _ => ()
      }
      if !handled_join_key {
        let prop_name_opt = extract_non_empty_string_field(dd, "property_name")
        match prop_name_opt {
          Some(pn) => {
            let endpoints = dep_graph_find_relation_endpoints(
              manifest,
              view_parents,
              relation_by_name,
              comp.target_record,
              pn,
            )
            if endpoints.length() > 0 {
              for pair in endpoints {
                resolve_agg_fields_on_rel(pair.0, pair.1)
              }
            } else {
              add("prop:" + comp.target_record + "." + pn)
            }
          }
          None => {
            let rn = extract_non_empty_string_field(dd, "record_name").unwrap_or(
              "",
            )
            if rn.length() > 0 {
              resolve_agg_fields_on_record(rn)
            }
          }
        }
      }
    }
    "Lookup" => {
      let ptr_opt = match
        extract_non_empty_string_field(dd, "pointer_property") {
        Some(p) => Some(p)
        None => extract_non_empty_string_field(args_obj, "pointer_property")
      }
      match (host_record, ptr_opt) {
        (Some(hr), Some(ptr)) => add("prop:" + hr + "." + ptr)
        _ => ()
      }
      let target_ent = extract_non_empty_string_field(dd, "target_entity").unwrap_or(
        "",
      )
      if target_ent.length() > 0 {
        add("lifecycle:" + target_ent)
        match extract_non_empty_string_field(dd, "target_key") {
          Some(tk) => add("prop:" + target_ent + "." + tk)
          None => ()
        }
        match args_obj.get("projections") {
          Some(Json::Array(projs)) =>
            for item in projs {
              match item {
                Json::Object(po) =>
                  match extract_non_empty_string_field(po, "target_property") {
                    Some(tp) =>
                      dep_graph_resolve_path(
                        manifest, view_parents, relation_by_name, target_ent, tp,
                        add,
                      )
                    None => ()
                  }
                _ => ()
              }
            }
          _ => ()
        }
      }
      match dd.get("join_key") {
        Some(Json::Object(jk_obj)) =>
          match jk_obj.get("tag") {
            Some(Json::String("KeyEquiJoin")) =>
              match jk_obj.get("pairs") {
                Some(Json::Array(pairs)) =>
                  for p in pairs {
                    match p {
                      Json::Object(po) => {
                        match
                          (
                            host_record,
                            extract_non_empty_string_field(po, "host_property"),
                          ) {
                          (Some(hr), Some(hp)) => add("prop:" + hr + "." + hp)
                          _ => ()
                        }
                        match
                          extract_non_empty_string_field(po, "source_property") {
                          Some(sp) if target_ent.length() > 0 =>
                            add("prop:" + target_ent + "." + sp)
                          _ => ()
                        }
                      }
                      _ => ()
                    }
                  }
                _ => ()
              }
            Some(Json::String("RelationPath")) =>
              match extract_non_empty_string_field(jk_obj, "relation_name") {
                Some(rel_name) => add("lifecycle:" + rel_name)
                None => ()
              }
            _ => ()
          }
        _ => ()
      }
    }
    "KeyedProjection" => {
      match dd.get("sources") {
        Some(Json::Array(srcs)) =>
          for item in srcs {
            match item {
              Json::Object(sobj) =>
                match extract_non_empty_string_field(sobj, "record_name") {
                  Some(rn) => {
                    add("lifecycle:" + rn)
                    let src_aq = extract_string_array_field(
                      sobj, "attribute_query",
                    )
                    if src_aq.length() == 0 || src_aq.contains("*") {
                      add("allprops:" + rn)
                    } else {
                      for p in src_aq {
                        dep_graph_resolve_path(
                          manifest, view_parents, relation_by_name, rn, p, add,
                        )
                      }
                    }
                    match sobj.get("match_exp") {
                      Some(me) => {
                        let mkeys : Array[String] = []
                        extract_bool_exp_atom_keys(me, mkeys)
                        for mk in mkeys {
                          dep_graph_resolve_path(
                            manifest, view_parents, relation_by_name, rn, mk, add,
                          )
                        }
                      }
                      None => ()
                    }
                  }
                  None => ()
                }
              Json::String(rn) if rn.length() > 0 => {
                add("lifecycle:" + rn)
                add("allprops:" + rn)
              }
              _ => ()
            }
          }
        _ => ()
      }
      dep_graph_resolve_data_deps_array(
        manifest, entity_names, relation_by_name, entity_props_by_name, relation_props_by_name,
        view_parents, comp, host_record, dd, add,
      )
    }
    "Transform" =>
      match extract_non_empty_string_field(dd, "record_name") {
        Some(rn) => {
          add("lifecycle:" + rn)
          if aq.length() == 0 || aq.contains("*") {
            add("allprops:" + rn)
          } else {
            for p in aq {
              dep_graph_resolve_path(
                manifest, view_parents, relation_by_name, rn, p, add,
              )
            }
          }
        }
        None => ()
      }
    _ => {
      // RealTime, RealDictionary, Custom (and any future data-dep spec)
      dep_graph_resolve_data_deps_array(
        manifest, entity_names, relation_by_name, entity_props_by_name, relation_props_by_name,
        view_parents, comp, host_record, dd, add,
      )
      if comp.target_kind == "property" || comp.target_kind == "properties" {
        for p in aq {
          dep_graph_resolve_path(
            manifest,
            view_parents,
            relation_by_name,
            comp.target_record,
            p,
            add,
          )
        }
      }
    }
  }

  { data_channels, host_record, }
}

///|
fn MigrationDependencyGraph::from_manifest(
  manifest : MigrationManifest,
) -> MigrationDependencyGraph {
  let entity_names : Map[String, Bool] = Map([])
  let relation_by_name : Map[String, RelationManifest] = Map([])
  let entity_props_by_name : Map[String, Map[String, Bool]] = Map([])
  let relation_props_by_name : Map[String, Map[String, Bool]] = Map([])
  let view_parents : Map[String, Array[String]] = Map([])
  let view_children : Map[String, Array[String]] = Map([])
  let merged_sources : Array[(String, Array[String])] = []

  for e in manifest.entities {
    entity_names.set(e.name, true)
    let pm : Map[String, Bool] = Map([])
    for p in e.properties {
      pm.set(p.name, true)
    }
    entity_props_by_name.set(e.name, pm)
    match e.filtered_json {
      Some(Json::Object(obj)) =>
        match extract_non_empty_string_field(obj, "base_entity") {
          Some(base) => {
            dep_graph_map_push_unique(view_parents, e.name, base)
            dep_graph_map_push_unique(view_children, base, e.name)
          }
          None => ()
        }
      _ => ()
    }
    match e.merged_json {
      Some(Json::Object(obj)) => {
        let inputs = extract_string_array_field(obj, "input_entities")
        if inputs.length() > 0 {
          merged_sources.push((e.name, inputs))
          for inp in inputs {
            dep_graph_map_push_unique(view_parents, e.name, inp)
            dep_graph_map_push_unique(view_children, inp, e.name)
          }
        }
      }
      _ => ()
    }
  }

  for r in manifest.relations {
    relation_by_name.set(r.name, r)
    let pm : Map[String, Bool] = Map([])
    for p in r.properties {
      pm.set(p.name, true)
    }
    relation_props_by_name.set(r.name, pm)
    match r.filtered_json {
      Some(Json::Object(obj)) =>
        match extract_non_empty_string_field(obj, "base_relation") {
          Some(base) => {
            dep_graph_map_push_unique(view_parents, r.name, base)
            dep_graph_map_push_unique(view_children, base, r.name)
          }
          None => ()
        }
      _ => ()
    }
    match r.merged_json {
      Some(Json::Object(obj)) => {
        let inputs = extract_string_array_field(obj, "input_relations")
        if inputs.length() > 0 {
          merged_sources.push((r.name, inputs))
          for inp in inputs {
            dep_graph_map_push_unique(view_parents, r.name, inp)
            dep_graph_map_push_unique(view_children, inp, r.name)
          }
        }
      }
      _ => ()
    }
  }

  // Compile exact membership trigger channels for every FilteredEntity and FilteredRelation:
  // lifecycle of base record + only the specific properties/paths referenced in `match_exp`.
  let filtered_trigger_channels : Array[(String, Array[String])] = []
  for e in manifest.entities {
    match e.filtered_json {
      Some(Json::Object(obj)) =>
        match extract_non_empty_string_field(obj, "base_entity") {
          Some(base) => {
            let triggers : Array[String] = []
            let add_t = fn(ch : String) -> Unit {
              dep_graph_push_unique(triggers, ch)
            }
            add_t("lifecycle:" + base)
            match obj.get("match_exp") {
              Some(me) => {
                let mkeys : Array[String] = []
                extract_bool_exp_atom_keys(me, mkeys)
                for mk in mkeys {
                  dep_graph_resolve_path(
                    manifest, view_parents, relation_by_name, base, mk, add_t,
                  )
                }
              }
              None => ()
            }
            filtered_trigger_channels.push((e.name, triggers))
          }
          None => ()
        }
      _ => ()
    }
  }
  for r in manifest.relations {
    match r.filtered_json {
      Some(Json::Object(obj)) =>
        match extract_non_empty_string_field(obj, "base_relation") {
          Some(base) => {
            let triggers : Array[String] = []
            let add_t = fn(ch : String) -> Unit {
              dep_graph_push_unique(triggers, ch)
            }
            add_t("lifecycle:" + base)
            match obj.get("match_exp") {
              Some(me) => {
                let mkeys : Array[String] = []
                extract_bool_exp_atom_keys(me, mkeys)
                for mk in mkeys {
                  dep_graph_resolve_path(
                    manifest, view_parents, relation_by_name, base, mk, add_t,
                  )
                }
              }
              None => ()
            }
            filtered_trigger_channels.push((r.name, triggers))
          }
          None => ()
        }
      _ => ()
    }
  }

  let comp_consumes : Map[String, ComputationChannelConsumption] = Map([])
  for c in manifest.computations {
    comp_consumes.set(
      c.id,
      extract_computation_consumption(
        manifest, entity_names, relation_by_name, entity_props_by_name, relation_props_by_name,
        view_parents, c,
      ),
    )
  }

  {
    manifest,
    view_parents,
    view_children,
    filtered_trigger_channels,
    merged_sources,
    comp_consumes,
  }
}

///|
/// Seeds the direct output channels of `comp` into `closure`, performing ONE-SHOT upward
/// physical-target resolution (`view_parents` ancestors of `comp.target_record`) ONLY for
/// the computation's own direct target:
/// - Targeting a physical input `A`: seeds only `A` (never rebounds across `Merged*` to sibling `B`);
/// - Targeting `Filtered*(V, base=B)` directly: seeds both `V` and `B`;
/// - Targeting `Merged*(M, inputs=[A, B])` (or a `Filtered*` over `M`) directly: seeds `M` and its
///   underlying physical inputs `A`, `B`;
/// - Ordinary `property(T, P)` NEVER seeds `lifecycle:<T>`.
fn MigrationDependencyGraph::seed_computation_output(
  self : MigrationDependencyGraph,
  comp : ComputationManifest,
  closure : ChannelClosure,
  include_deleting~ : Bool = true,
) -> Bool {
  let mut changed = false
  match comp.target_kind {
    "global" =>
      if closure.add_channel("dict:" + comp.target_record) {
        changed = true
      }
    "entity" => {
      let direct_targets = dep_graph_collect_view_ancestors(
        self.view_parents,
        comp.target_record,
      )
      for t in direct_targets {
        if closure.add_channel("lifecycle:" + t) {
          changed = true
        }
        if include_deleting && closure.add_deleting_record(t) {
          changed = true
        }
      }
    }
    "relation" => {
      let direct_targets = dep_graph_collect_view_ancestors(
        self.view_parents,
        comp.target_record,
      )
      for t in direct_targets {
        if closure.add_channel("lifecycle:" + t) {
          changed = true
        }
      }
    }
    "property" => {
      let direct_targets = dep_graph_collect_view_ancestors(
        self.view_parents,
        comp.target_record,
      )
      let emitted_props : Array[String] = []
      match comp.target_property {
        Some(p) => dep_graph_push_unique(emitted_props, p)
        None => ()
      }
      // For RecordStateMachine / Lookup declared on a single property target, also emit any
      // additional owned properties declared in `spec_json.state.owned_properties` / `args.owned_properties`.
      if comp.computation_type == "RecordStateMachine" ||
        comp.computation_type == "Lookup" {
        match comp.spec_json {
          Json::Object(so) => {
            match so.get("state") {
              Some(Json::Object(st)) =>
                for op in extract_string_array_field(st, "owned_properties") {
                  dep_graph_push_unique(emitted_props, op)
                }
              _ => ()
            }
            match so.get("args") {
              Some(Json::Object(ao)) =>
                for op in extract_string_array_field(ao, "owned_properties") {
                  dep_graph_push_unique(emitted_props, op)
                }
              _ => ()
            }
          }
          _ => ()
        }
      }
      for p in emitted_props {
        for t in direct_targets {
          if closure.add_channel("prop:" + t + "." + p) {
            changed = true
          }
          if p == @core.hard_deletion_property_name {
            if closure.add_channel("lifecycle:" + t) {
              changed = true
            }
            if include_deleting && closure.add_deleting_record(t) {
              changed = true
            }
          }
        }
      }
    }
    "properties" => {
      let direct_targets = dep_graph_collect_view_ancestors(
        self.view_parents,
        comp.target_record,
      )
      for p in comp.target_properties {
        for t in direct_targets {
          if closure.add_channel("prop:" + t + "." + p) {
            changed = true
          }
          if p == @core.hard_deletion_property_name {
            if closure.add_channel("lifecycle:" + t) {
              changed = true
            }
            if include_deleting && closure.add_deleting_record(t) {
              changed = true
            }
          }
        }
      }
    }
    _ => ()
  }
  changed
}

///|
/// Strictly-downward fixpoint expansion over:
/// 1. Multi-hop `is_target_reliance` cascade targets (resolving direct `rel.target` ancestors)
///    & connected relation unlinks, propagating strictly DOWNWARD to `view_children`;
/// 2. `FilteredEntity` / `FilteredRelation` membership triggers (`lifecycle` + `match_exp` properties);
/// 3. `MergedEntity` / `MergedRelation` lifecycle propagation (`inputs -> merged`);
/// 4. Property-level view projection (`prop:<R>.<P> -> prop:<child>.<P>`) strictly DOWNWARD via
///    `view_children`, never rebounding across `MergedEntity`/`MergedRelation` into sibling inputs
///    and never leaking into `lifecycle:*`.
fn MigrationDependencyGraph::expand_channel_closure(
  self : MigrationDependencyGraph,
  closure : ChannelClosure,
) -> Unit {
  let mut progress = true
  while progress {
    progress = false

    // 1. Deleting-record cascades (multi-hop `is_target_reliance`, connected relation unlinks,
    //    and strictly-downward `view_children` propagation — zero `view_parents` rebound!).
    let del_snapshot : Array[String] = []
    closure.deleting_records.each(fn(k, _v) { del_snapshot.push(k) })
    for rec in del_snapshot {
      for rel in self.manifest.relations {
        if rel.is_target_reliance && rel.source == rec {
          if closure.add_channel("lifecycle:" + rel.name) {
            progress = true
          }
          let cascade_targets = dep_graph_collect_view_ancestors(
            self.view_parents,
            rel.target,
          )
          for ct in cascade_targets {
            if closure.add_deleting_record(ct) {
              progress = true
            }
          }
        }
        if rel.source == rec || rel.target == rec {
          if closure.add_channel("lifecycle:" + rel.name) {
            progress = true
          }
        }
      }
      match self.view_children.get(rec) {
        Some(children) =>
          for child in children {
            if closure.add_deleting_record(child) {
              progress = true
            }
          }
        None => ()
      }
    }

    // 2. FilteredEntity / FilteredRelation membership triggers
    for pair in self.filtered_trigger_channels {
      let (view_name, triggers) = pair
      let view_lc = "lifecycle:" + view_name
      if !closure.channels.contains(view_lc) {
        for tc in triggers {
          if closure.matches(tc) {
            if closure.add_channel(view_lc) {
              progress = true
            }
            break
          }
        }
      }
    }

    // 3. MergedEntity / MergedRelation lifecycle propagation (strictly inputs -> merged)
    for pair in self.merged_sources {
      let (merged_name, inputs) = pair
      let merged_lc = "lifecycle:" + merged_name
      if !closure.channels.contains(merged_lc) {
        for inp in inputs {
          if closure.channels.contains("lifecycle:" + inp) {
            if closure.add_channel(merged_lc) {
              progress = true
            }
            break
          }
        }
      }
    }

    // 4. Property projection strictly DOWNWARD to derived views (`view_children` only;
    //    never rebounds across `Merged*` to disjoint siblings, never leaks into `lifecycle:*`).
    let prop_snapshot : Array[(String, String)] = []
    closure.channels.each(fn(ch, _v) {
      if ch.has_prefix("prop:") {
        let rest = ch[5:].to_owned()
        let parts = rest.split(".").collect()
        if parts.length() >= 2 {
          let rec = parts[0].to_owned()
          let prop_name = rest[rec.length() + 1:].to_owned()
          prop_snapshot.push((rec, prop_name))
        }
      }
    })
    for pair in prop_snapshot {
      let (rec, prop_name) = pair
      match self.view_children.get(rec) {
        Some(children) =>
          for child in children {
            if closure.add_channel("prop:" + child + "." + prop_name) {
              progress = true
            }
          }
        None => ()
      }
    }
  }
}

///|
fn MigrationDependencyGraph::computation_output_closure(
  self : MigrationDependencyGraph,
  comp : ComputationManifest,
) -> ChannelClosure {
  let closure = ChannelClosure::new()
  let _ = self.seed_computation_output(comp, closure, include_deleting=true)
  self.expand_channel_closure(closure)
  closure
}

///|
fn MigrationDependencyGraph::consumption_of(
  self : MigrationDependencyGraph,
  comp_id : String,
) -> ComputationChannelConsumption {
  match self.comp_consumes.get(comp_id) {
    Some(c) => c
    None => { data_channels: [], host_record: None, }
  }
}

///|
/// Returns true when data-based computation `comp` is dirtied by any channel in `closure`
/// (or by lifecycle mutation of its host record when `target_kind == "property"`).
/// Event-based computations are never dirtied by data channels. A `ScopedSequence` is by the
/// rows of its host only: those the migration writes may bring numbers, or need them.
fn MigrationDependencyGraph::is_computation_dirtied(
  self : MigrationDependencyGraph,
  comp : ComputationManifest,
  closure : ChannelClosure,
) -> Bool {
  if comp.computation_type == "ScopedSequence" {
    return closure.channels.contains("lifecycle:" + comp.target_record)
  }
  if comp.is_event_based {
    return false
  }
  let cons = self.consumption_of(comp.id)
  for ch in cons.data_channels {
    if closure.matches(ch) {
      return true
    }
  }
  match cons.host_record {
    Some(hr) => closure.channels.contains("lifecycle:" + hr)
    None => false
  }
}

///|
/// Authoritative directed dependency edge `ca -> cb` for topological sorting:
/// 1. Data-channel edge: `reach_a` satisfies any channel in `cons_b.data_channels`;
/// 2. Structural ownership edge: `Entity`/`Relation` `ca` precedes any `Property` `cb`
///    mounted on a record in `reach_a`'s `lifecycle:*` closure (including views & reliance targets);
/// 3. Cross-record `_isDeleted_` host-lifecycle edge: hard-deleting `ca` precedes properties
///    on a different record `cb.target_record` in `reach_a`'s `lifecycle:*` closure, unless `cb`
///    itself feeds `ca` via data channels.
fn MigrationDependencyGraph::has_data_edge(
  _self : MigrationDependencyGraph,
  reach_a : ChannelClosure,
  cons_b : ComputationChannelConsumption,
) -> Bool {
  for ch in cons_b.data_channels {
    if reach_a.matches(ch) {
      return true
    }
  }
  false
}

///|
fn MigrationDependencyGraph::has_dependency_edge(
  self : MigrationDependencyGraph,
  ca : ComputationManifest,
  reach_a : ChannelClosure,
  cons_a : ComputationChannelConsumption,
  _cb : ComputationManifest,
  reach_b : ChannelClosure,
  cons_b : ComputationChannelConsumption,
) -> Bool {
  if self.has_data_edge(reach_a, cons_b) {
    return true
  }
  match cons_b.host_record {
    Some(hr) =>
      if (ca.target_kind == "entity" || ca.target_kind == "relation") &&
        reach_a.channels.contains("lifecycle:" + hr) {
        return true
      } else if ca.decides_existence() &&
        ca.target_record != hr &&
        reach_a.channels.contains("lifecycle:" + hr) &&
        !self.has_data_edge(reach_b, cons_a) {
        return true
      }
    None => ()
  }
  false
}
