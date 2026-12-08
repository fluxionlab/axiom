///|
/// Shared aggregation binding and strict incremental execution engine used across
/// `Count`, `Summation`, `WeightedSummation`, `Average`, `Every`, and `Any`.

///|
priv enum AggRelationBinding {
  Unbound
  InlineFkChild(
    child_entity~ : String,
    fk_property~ : String,
    relation_name~ : String,
  )
  InlineFkHost(
    host_entity~ : String,
    fk_property~ : String,
    target_entity~ : String,
    relation_name~ : String,
    target_is_view~ : Bool,
  )
  JoinTableLink(
    relation_name~ : String,
    direction~ : @storage.RelationDirection,
    target_entity~ : String,
    is_symmetric~ : Bool,
    needs_target_record~ : Bool,
    prefer_target_fields~ : Bool,
    link_watched_fields~ : Array[String],
    target_watched_fields~ : Array[String],
  )
}

///|
/// Structural and leaf-field dependency rule derived from nested relation paths
/// in an aggregation's `match_exp`.
#derive(Eq)
priv enum NestedDepRule {
  RelationRecord(String)
  EntityField(entity~ : String, field~ : String)
}

///|
fn push_unique_nested_rule(
  rules : Array[NestedDepRule],
  rule : NestedDepRule,
) -> Unit {
  if !rules.contains(rule) {
    rules.push(rule)
  }
}

///|
/// Sanitizes a floating-point value according to Axiom/`interaqt` numeric aggregation semantics:
/// `NaN`, `+Infinity`, `-Infinity`, and `-0.0` normalize to `0.0`.
fn sanitize_double(v : Double) -> Double {
  if v.is_nan() || v.is_inf() {
    0.0
  } else if v == 0.0 {
    0.0
  } else {
    v
  }
}

///|
/// Converts an optional `SqlValue` to a finite `Double`, returning `0.0` for `None`,
/// `Null`, non-numeric values, `NaN`, or `Infinity`.
fn sql_value_to_finite_double(val : @driver.SqlValue?) -> Double {
  match val {
    Some(@driver.SqlValue::Int(i)) => sanitize_double(i.to_double())
    Some(@driver.SqlValue::Float(f)) => sanitize_double(f)
    _ => 0.0
  }
}

///|
/// Encodes a numeric aggregation result to match the target column's logical kind
/// (`Int` column -> `SqlValue::Int`; `Float` column or `Global` -> `SqlValue::Float`).
fn encode_numeric_output(v : Double, output_is_int : Bool) -> @driver.SqlValue {
  let clean = sanitize_double(v)
  if output_is_int {
    @driver.SqlValue::Int(clean.to_int64())
  } else {
    @driver.SqlValue::Float(clean)
  }
}

///|
/// Determines whether a target `Property` column has logical kind `Int` so numeric
/// aggregates match PostgreSQL `BIGINT` vs `DOUBLE PRECISION` storage types cleanly.
fn resolve_target_column_is_int(
  target : @runtime.ComputationTarget,
  table_map : @storage.EntityToTableMap?,
) -> Bool {
  match (target, table_map) {
    (@runtime.ComputationTarget::Property(entity~, property~), Some(tm)) =>
      if tm.is_relation_or_relation_view(entity) {
        let base_rel = tm.resolve_base_relation_name(entity)
        match tm.get_relation(base_rel) {
          Some(rm) =>
            match rm.column_by_property.get(property) {
              Some(col) => col.logical_kind == @storage.ColumnLogicalKind::Int
              None => false
            }
          None => false
        }
      } else {
        let base_ent = tm.resolve_base_entity_name(entity)
        match tm.get_entity(base_ent) {
          Some(em) =>
            match em.column_by_property.get(property) {
              Some(col) => col.logical_kind == @storage.ColumnLogicalKind::Int
              None => false
            }
          None => false
        }
      }
    _ => false
  }
}

///|
/// Compares two entity/view names by their underlying physical base table name.
fn same_physical_entity(
  tm : @storage.EntityToTableMap,
  a : String,
  b : String,
) -> Bool {
  tm.resolve_base_entity_name(a) == tm.resolve_base_entity_name(b)
}

///|
/// Resolves the logical entity/view name to subscribe to and query for a relation endpoint,
/// preserving view/merged-input specificity.
fn choose_logical_entity(
  tm : @storage.EntityToTableMap,
  spec_record_name : String,
  endpoint_entity : String,
  physical_name : String,
) -> String {
  if same_physical_entity(tm, spec_record_name, physical_name) {
    if tm.get_view(spec_record_name) is Some(_) {
      spec_record_name
    } else if tm.get_view(endpoint_entity) is Some(_) {
      endpoint_entity
    } else {
      spec_record_name
    }
  } else {
    endpoint_entity
  }
}

///|
fn agg_is_self_target_key(
  target : @runtime.ComputationTarget,
  key : String,
) -> Bool {
  match target {
    @runtime.ComputationTarget::Property(entity~, property~) =>
      key == entity + "." + property ||
      key == "property:" + entity + "." + property
    @runtime.ComputationTarget::Global(name) =>
      key == name || key == "global:" + name || key == "dict:" + name
    @runtime.ComputationTarget::Entity(name) =>
      key == name || key == "entity:" + name
    @runtime.ComputationTarget::Relation(name) =>
      key == name || key == "relation:" + name
  }
}

///|
/// Strips explicit join-table field prefixes (`&.`, `link.`, `target.`, `source.`) and returns
/// `(explicit_side, raw_field_path)` where `explicit_side` is `"link"`, `"target"`, `"source"`, or `""`.
fn parse_field_prefix(field : String) -> (String, String) {
  if field.has_prefix("&.") {
    ("link", field[2:].to_owned())
  } else if field.has_prefix("link.") {
    ("link", field[5:].to_owned())
  } else if field.has_prefix("target.") {
    ("target", field[7:].to_owned())
  } else if field.has_prefix("source.") {
    ("source", field[7:].to_owned())
  } else {
    ("", field)
  }
}

///|
fn other_endpoint_prefix(direction : @storage.RelationDirection) -> String {
  match direction {
    @storage.RelationDirection::SourceToTarget => "target"
    @storage.RelationDirection::TargetToSource => "source"
  }
}

///|
fn is_other_endpoint_prefix(
  side : String,
  direction : @storage.RelationDirection,
  is_symmetric : Bool,
) -> Bool {
  if is_symmetric {
    side == "target" || side == "source"
  } else {
    side == other_endpoint_prefix(direction)
  }
}

///|
fn top_level_segment(path : String) -> String {
  if path.contains(".") {
    let segs = split_dotted(path)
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
fn table_map_relation_has_field(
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
fn table_map_entity_has_field(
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
/// Single authoritative field classifier for `JoinTableLink` across all aggregation operators.
/// Handles direction-aware `target.*` / `source.*` / `link.*` / `&.` prefixes, mixed link+other
/// predicates, nested relation hops on the opposite endpoint, `FilteredEntity` targets, and callbacks.
fn classify_join_table_fields(
  tm : @storage.EntityToTableMap,
  relation_name : String,
  direction : @storage.RelationDirection,
  target_entity : String,
  is_symmetric : Bool,
  spec_record_name : String,
  target_is_view : Bool,
  match_exp : @core.BoolExp?,
  value_fields : Array[String],
  attribute_query : Array[String],
  has_callback : Bool,
) -> (Bool, Bool, Array[String], Array[String]) {
  // Keep two orthogonal dimensions strictly separate:
  // - `needs_target`: whether the opposite endpoint row must be fetched/subscribed (always true when
  //   `target_is_view` is true to enforce view membership, or when any field/prefix/callback targets it).
  // - `prefer_target`: whether unprefixed colliding field names belong to the opposite endpoint entity
  //   rather than the link table (true ONLY when `spec_record_name` refers to the opposite entity/view,
  //   never merely because `target_is_view` is true while `spec_record_name` names the relation itself).
  let prefer_target = !tm.is_relation_or_relation_view(spec_record_name) &&
    (
      spec_record_name == target_entity ||
      same_physical_entity(tm, spec_record_name, target_entity)
    )
  let link_watched : Array[String] = []
  let target_watched : Array[String] = []
  let mut needs_target = target_is_view

  let classify_one = fn(raw_field : String) -> Unit {
    if raw_field.length() == 0 {
      return
    }
    let (explicit_side, inner) = parse_field_prefix(raw_field)
    let root = top_level_segment(inner)
    if explicit_side == "link" {
      push_unique_str(link_watched, root)
      return
    }
    if is_other_endpoint_prefix(explicit_side, direction, is_symmetric) {
      needs_target = true
      if !inner.contains(".") ||
        tm.get_relation_endpoint(target_entity, root) is None {
        push_unique_str(target_watched, root)
      }
      return
    }
    let on_link = table_map_relation_has_field(tm, relation_name, root)
    let on_target_col = table_map_entity_has_field(tm, target_entity, root)
    let on_target_rel = inner.contains(".") &&
      tm.get_relation_endpoint(target_entity, root) is Some(_)
    if (on_target_col || on_target_rel) && !on_link {
      needs_target = true
      if !on_target_rel {
        push_unique_str(target_watched, root)
      }
    } else if on_link && !on_target_col && !on_target_rel {
      push_unique_str(link_watched, root)
    } else if prefer_target {
      needs_target = true
      if !on_target_rel {
        push_unique_str(target_watched, root)
      }
    } else {
      push_unique_str(link_watched, root)
    }
  }

  match match_exp {
    Some(expr) =>
      for k in expr.referenced_keys() {
        classify_one(k)
      }
    None => ()
  }
  for vf in value_fields {
    classify_one(vf)
  }
  for aq in attribute_query {
    classify_one(aq)
  }
  if has_callback && prefer_target {
    needs_target = true
  }
  (needs_target, prefer_target, link_watched, target_watched)
}

///|
fn resolve_agg_binding(
  target : @runtime.ComputationTarget,
  record_name : String,
  property_name : String?,
  match_exp : @core.BoolExp?,
  value_fields : Array[String],
  attribute_query : Array[String],
  has_callback : Bool,
  table_map : @storage.EntityToTableMap?,
) -> AggRelationBinding {
  match (target, property_name, table_map) {
    (
      @runtime.ComputationTarget::Property(entity=host_entity, ..),
      Some(rel_prop),
      Some(tm),
    ) =>
      match tm.get_relation_endpoint(host_entity, rel_prop) {
        None => AggRelationBinding::Unbound
        Some(ep) =>
          match tm.get_relation(ep.relation_name) {
            Some(rel_map) =>
              match rel_map.layout {
                @storage.RelationLayout::InlineForeignKey(
                  host_entity=fk_owner,
                  fk_property~,
                  target_entity=fk_target,
                  ..
                ) =>
                  if same_physical_entity(tm, fk_owner, host_entity) &&
                    fk_property == rel_prop {
                    let eff_target = choose_logical_entity(
                      tm,
                      record_name,
                      ep.target_entity,
                      fk_target,
                    )
                    let target_is_view = tm.get_view(eff_target) is Some(_)
                    AggRelationBinding::InlineFkHost(
                      host_entity~,
                      fk_property~,
                      target_entity=eff_target,
                      relation_name=ep.relation_name,
                      target_is_view~,
                    )
                  } else {
                    let eff_child = choose_logical_entity(
                      tm,
                      record_name,
                      ep.target_entity,
                      fk_owner,
                    )
                    AggRelationBinding::InlineFkChild(
                      child_entity=eff_child,
                      fk_property~,
                      relation_name=ep.relation_name,
                    )
                  }
                @storage.RelationLayout::JoinTable(..) => {
                  let is_sym = rel_map.is_symmetric &&
                    same_physical_entity(
                      tm,
                      rel_map.source_entity,
                      rel_map.target_entity,
                    )
                  let eff_target = choose_logical_entity(
                    tm,
                    record_name,
                    ep.target_entity,
                    ep.target_entity,
                  )
                  let target_is_view = tm.get_view(eff_target) is Some(_)
                  let (
                    needs_target_record,
                    prefer_target_fields,
                    link_watched_fields,
                    target_watched_fields,
                  ) = classify_join_table_fields(
                    tm,
                    ep.relation_name,
                    ep.direction,
                    eff_target,
                    is_sym,
                    record_name,
                    target_is_view,
                    match_exp,
                    value_fields,
                    attribute_query,
                    has_callback,
                  )
                  AggRelationBinding::JoinTableLink(
                    relation_name=ep.relation_name,
                    direction=ep.direction,
                    target_entity=eff_target,
                    is_symmetric=is_sym,
                    needs_target_record~,
                    prefer_target_fields~,
                    link_watched_fields~,
                    target_watched_fields~,
                  )
                }
              }
            None =>
              match tm.get_view(ep.relation_name) {
                Some(rv) if rv.is_relation_view() => {
                  let same_ends = match (rv.source_entity, rv.target_entity) {
                    (Some(se), Some(te)) => same_physical_entity(tm, se, te)
                    _ => false
                  }
                  let is_sym = rv.is_symmetric && same_ends
                  let eff_target = choose_logical_entity(
                    tm,
                    record_name,
                    ep.target_entity,
                    ep.target_entity,
                  )
                  let target_is_view = tm.get_view(eff_target) is Some(_)
                  let (
                    needs_target_record,
                    prefer_target_fields,
                    link_watched_fields,
                    target_watched_fields,
                  ) = classify_join_table_fields(
                    tm,
                    ep.relation_name,
                    ep.direction,
                    eff_target,
                    is_sym,
                    record_name,
                    target_is_view,
                    match_exp,
                    value_fields,
                    attribute_query,
                    has_callback,
                  )
                  AggRelationBinding::JoinTableLink(
                    relation_name=ep.relation_name,
                    direction=ep.direction,
                    target_entity=eff_target,
                    is_symmetric=is_sym,
                    needs_target_record~,
                    prefer_target_fields~,
                    link_watched_fields~,
                    target_watched_fields~,
                  )
                }
                _ => AggRelationBinding::Unbound
              }
          }
      }
    _ => AggRelationBinding::Unbound
  }
}

///|
fn walk_nested_relation_path(
  tm : @storage.EntityToTableMap,
  start_entity : String,
  path : String,
  out : Array[NestedDepRule],
) -> Bool {
  let segs = split_dotted(path)
  if segs.length() < 2 {
    return false
  }
  let mut cur_entity = start_entity
  let mut walked_hops = 0
  for i = 0; i < segs.length() - 1; i = i + 1 {
    match tm.get_relation_endpoint(cur_entity, segs[i]) {
      Some(ep) => {
        match tm.get_relation(ep.relation_name) {
          Some(rel_map) =>
            match rel_map.layout {
              @storage.RelationLayout::JoinTable(..) =>
                push_unique_nested_rule(
                  out,
                  NestedDepRule::RelationRecord(ep.relation_name),
                )
              @storage.RelationLayout::InlineForeignKey(
                host_entity=fk_owner,
                fk_property~,
                ..
              ) => {
                let logical_fk_owner = if same_physical_entity(
                    tm, cur_entity, fk_owner,
                  ) {
                  cur_entity
                } else {
                  ep.target_entity
                }
                push_unique_nested_rule(
                  out,
                  NestedDepRule::EntityField(
                    entity=logical_fk_owner,
                    field=fk_property,
                  ),
                )
                push_unique_nested_rule(
                  out,
                  NestedDepRule::RelationRecord(ep.relation_name),
                )
              }
            }
          None =>
            match tm.get_view(ep.relation_name) {
              Some(rv) if rv.is_relation_view() =>
                push_unique_nested_rule(
                  out,
                  NestedDepRule::RelationRecord(ep.relation_name),
                )
              _ => ()
            }
        }
        cur_entity = ep.target_entity
        walked_hops = walked_hops + 1
      }
      None => break
    }
  }
  if walked_hops > 0 {
    let leaf = segs[segs.length() - 1]
    push_unique_nested_rule(
      out,
      NestedDepRule::EntityField(entity=cur_entity, field=leaf),
    )
    true
  } else {
    false
  }
}

///|
/// Single authoritative filter analyzer for all aggregation handles.
/// Returns `(local_filter_keys, filter_is_local, nested_filter_deps)`.
fn analyze_agg_filter(
  binding : AggRelationBinding,
  record_name : String,
  match_exp : @core.BoolExp?,
  table_map : @storage.EntityToTableMap?,
) -> (Array[String], Bool, Array[NestedDepRule]) {
  let locals : Array[String] = []
  let nested : Array[NestedDepRule] = []
  let mut all_local = true
  match match_exp {
    None => ()
    Some(expr) =>
      for key in expr.referenced_keys() {
        let (side, inner) = parse_field_prefix(key)
        if !inner.contains(".") {
          push_unique_str(locals, inner)
          continue
        }
        // Dotted inner path: distinguish nested relation traversal vs JSON column path.
        match (binding, table_map) {
          (
            AggRelationBinding::JoinTableLink(
              target_entity~,
              direction~,
              is_symmetric~,
              ..
            ),
            Some(tm),
          ) => {
            let check_on_target = is_other_endpoint_prefix(
                side, direction, is_symmetric,
              ) ||
              side == ""
            if check_on_target &&
              walk_nested_relation_path(tm, target_entity, inner, nested) {
              all_local = false
            } else {
              push_unique_str(locals, top_level_segment(inner))
            }
          }
          (_, Some(tm)) => {
            let base = match binding {
              AggRelationBinding::InlineFkChild(child_entity~, ..) =>
                child_entity
              AggRelationBinding::InlineFkHost(target_entity~, ..) =>
                target_entity
              _ => record_name
            }
            if walk_nested_relation_path(tm, base, inner, nested) {
              all_local = false
            } else {
              all_local = false
            }
          }
          (_, None) => all_local = false
        }
      }
  }
  (locals, all_local, nested)
}

///|
fn nested_deps_trigger_event(
  rules : Array[NestedDepRule],
  event : @storage.RecordMutationEvent,
) -> Bool {
  for rule in rules {
    match rule {
      NestedDepRule::RelationRecord(rel_name) =>
        if event.record_name == rel_name {
          return true
        }
      NestedDepRule::EntityField(entity~, field~) =>
        if event.record_name == entity {
          match event.kind {
            @core.MutationEventKind::Update =>
              if event.changed_keys.length() == 0 ||
                event.changed_keys.contains(field) {
                return true
              }
            _ => return true
          }
        }
    }
  }
  false
}

///|
fn collect_join_link_host_ids(
  rec_opt : @storage.Record?,
  direction : @storage.RelationDirection,
  is_symmetric : Bool,
  out : Array[String],
) -> Unit {
  match rec_opt {
    None => ()
    Some(rec) =>
      if is_symmetric {
        match record_field_id(rec, "source_id") {
          Some(id) => push_unique_str(out, id)
          None => ()
        }
        match record_field_id(rec, "target_id") {
          Some(id) => push_unique_str(out, id)
          None => ()
        }
      } else {
        let field = match direction {
          @storage.RelationDirection::SourceToTarget => "source_id"
          @storage.RelationDirection::TargetToSource => "target_id"
        }
        match record_field_id(rec, field) {
          Some(id) => push_unique_str(out, id)
          None => ()
        }
      }
  }
}

///|
/// Queries all host record IDs for an entity, entity view, relation, or relation view.
async fn find_all_host_ids(
  ctx : @runtime.ComputationContext,
  host_name : String,
) -> Array[String] raise @runtime.RuntimeError {
  let rows = if ctx.storage.table_map.is_relation_or_relation_view(host_name) {
    ctx.find_relations(host_name)
  } else {
    ctx.find_records(host_name, query=@storage.AttributeQuery::Fields(["id"]))
  }
  let ids : Array[String] = []
  for row in rows {
    match row.id() {
      Some(rid) => push_unique_str(ids, rid)
      None => ()
    }
  }
  ids
}

///|
/// Shared `resolve_target_ids` across all aggregation operators (`Count`, `Summation`,
/// `WeightedSummation`, `Average`, `Every`, `Any`), supporting both entity and relation hosts.
async fn resolve_agg_target_ids(
  target_scope : @runtime.ComputationTarget,
  binding : AggRelationBinding,
  nested_filter_deps : Array[NestedDepRule],
  ctx : @runtime.ComputationContext,
  event : @storage.RecordMutationEvent,
) -> Array[String] raise @runtime.RuntimeError {
  let host_entity = match target_scope {
    @runtime.ComputationTarget::Property(entity~, ..) => entity
    _ => return []
  }

  if nested_deps_trigger_event(nested_filter_deps, event) {
    return find_all_host_ids(ctx, host_entity)
  }

  match binding {
    AggRelationBinding::InlineFkChild(fk_property~, ..) => {
      let ids : Array[String] = []
      match event.old_record {
        Some(rec) =>
          match record_field_id(rec, fk_property) {
            Some(hid) => push_unique_str(ids, hid)
            None => ()
          }
        None => ()
      }
      match event.record {
        Some(rec) =>
          match record_field_id(rec, fk_property) {
            Some(hid) => push_unique_str(ids, hid)
            None => ()
          }
        None => ()
      }
      ids
    }
    AggRelationBinding::InlineFkHost(
      host_entity=logical_host,
      fk_property~,
      target_entity~,
      ..
    ) => {
      let ids : Array[String] = []
      if event.record_name == logical_host && event.record_id.length() > 0 {
        push_unique_str(ids, event.record_id)
      }
      if event.record_name == target_entity && event.record_id.length() > 0 {
        let rows = ctx.find_records(
          logical_host,
          match_exp=@storage.MatchExp::Eq(
            fk_property,
            @driver.SqlValue::Text(event.record_id),
          ),
          query=@storage.AttributeQuery::Fields(["id"]),
        )
        for r in rows {
          match r.id() {
            Some(rid) => push_unique_str(ids, rid)
            None => ()
          }
        }
      }
      ids
    }
    AggRelationBinding::JoinTableLink(
      relation_name~,
      direction~,
      target_entity~,
      is_symmetric~,
      ..
    ) =>
      if event.record_name == relation_name {
        let ids : Array[String] = []
        collect_join_link_host_ids(
          event.old_record,
          direction,
          is_symmetric,
          ids,
        )
        collect_join_link_host_ids(event.record, direction, is_symmetric, ids)
        ids
      } else if event.record_name == target_entity &&
        event.record_id.length() > 0 {
        let ids : Array[String] = []
        if is_symmetric {
          let fwd = ctx.find_relations(
            relation_name,
            source_id=Some(event.record_id),
          )
          for l in fwd {
            match record_field_id(l, "target_id") {
              Some(hid) => push_unique_str(ids, hid)
              None => ()
            }
          }
          let rev = ctx.find_relations(
            relation_name,
            target_id=Some(event.record_id),
          )
          for l in rev {
            match record_field_id(l, "source_id") {
              Some(hid) => push_unique_str(ids, hid)
              None => ()
            }
          }
        } else {
          match direction {
            @storage.RelationDirection::SourceToTarget => {
              let links = ctx.find_relations(
                relation_name,
                target_id=Some(event.record_id),
              )
              for l in links {
                match record_field_id(l, "source_id") {
                  Some(hid) => push_unique_str(ids, hid)
                  None => ()
                }
              }
            }
            @storage.RelationDirection::TargetToSource => {
              let links = ctx.find_relations(
                relation_name,
                source_id=Some(event.record_id),
              )
              for l in links {
                match record_field_id(l, "target_id") {
                  Some(hid) => push_unique_str(ids, hid)
                  None => ()
                }
              }
            }
          }
        }
        ids
      } else {
        []
      }
    AggRelationBinding::Unbound => find_all_host_ids(ctx, host_entity)
  }
}

///|
/// Shared `data_dep_sources` builder for aggregation handles.
fn collect_agg_data_dep_sources(
  target_scope : @runtime.ComputationTarget,
  record_name : String,
  binding : AggRelationBinding,
  local_filter_keys : Array[String],
  local_value_fields : Array[String],
  attribute_query : Array[String],
  nested_filter_deps : Array[NestedDepRule],
  inline_host_needs_target : Bool,
) -> Array[String] {
  let deps : Array[String] = []
  let add_dep = fn(k : String) -> Unit {
    if !agg_is_self_target_key(target_scope, k) {
      push_unique_str(deps, k)
    }
  }
  match binding {
    AggRelationBinding::Unbound => {
      add_dep(record_name)
      for fk in local_filter_keys {
        add_dep(record_name + "." + fk)
      }
      for vf in local_value_fields {
        add_dep(record_name + "." + vf)
      }
      for aq in attribute_query {
        let (_s, inner) = parse_field_prefix(aq)
        add_dep(record_name + "." + top_level_segment(inner))
      }
    }
    AggRelationBinding::InlineFkChild(
      child_entity~,
      fk_property~,
      relation_name~,
    ) => {
      add_dep(child_entity)
      add_dep(relation_name)
      add_dep(child_entity + "." + fk_property)
      for fk in local_filter_keys {
        add_dep(child_entity + "." + fk)
      }
      for vf in local_value_fields {
        add_dep(child_entity + "." + vf)
      }
      for aq in attribute_query {
        let (_s, inner) = parse_field_prefix(aq)
        add_dep(child_entity + "." + top_level_segment(inner))
      }
    }
    AggRelationBinding::InlineFkHost(
      host_entity~,
      fk_property~,
      target_entity~,
      relation_name~,
      target_is_view~,
    ) => {
      add_dep(host_entity)
      add_dep(relation_name)
      add_dep(host_entity + "." + fk_property)
      if inline_host_needs_target || target_is_view {
        add_dep(target_entity)
        for fk in local_filter_keys {
          add_dep(target_entity + "." + fk)
        }
        for vf in local_value_fields {
          add_dep(target_entity + "." + vf)
        }
        for aq in attribute_query {
          let (_s, inner) = parse_field_prefix(aq)
          add_dep(target_entity + "." + top_level_segment(inner))
        }
      }
    }
    AggRelationBinding::JoinTableLink(
      relation_name~,
      target_entity~,
      needs_target_record~,
      link_watched_fields~,
      target_watched_fields~,
      ..
    ) => {
      add_dep(relation_name)
      for lf in link_watched_fields {
        add_dep(relation_name + "." + lf)
      }
      if needs_target_record {
        add_dep(target_entity)
        for tf in target_watched_fields {
          add_dep(target_entity + "." + tf)
        }
      }
    }
  }
  for rule in nested_filter_deps {
    match rule {
      NestedDepRule::RelationRecord(rel_name) => add_dep(rel_name)
      NestedDepRule::EntityField(entity~, field~) => {
        add_dep(entity)
        add_dep(entity + "." + field)
      }
    }
  }
  deps
}

///|
/// Merges a join-table link record with its opposite-endpoint record so filters, field
/// extractors, and callbacks can inspect link fields, unprefixed fields, and direction-aware
/// `target.*` / `source.*` / `link.*` / `&.` prefixed fields consistently.
fn merge_link_and_target_record(
  link : @storage.Record,
  other_rec : @storage.Record,
  direction : @storage.RelationDirection,
  is_symmetric : Bool,
  prefer_target : Bool,
) -> @storage.Record {
  let fields : Map[String, @driver.SqlValue] = Map([])
  if prefer_target {
    link.fields.each(fn(k, v) { fields.set(k, v) })
    other_rec.fields.each(fn(k, v) { fields.set(k, v) })
  } else {
    other_rec.fields.each(fn(k, v) { fields.set(k, v) })
    link.fields.each(fn(k, v) { fields.set(k, v) })
  }
  link.fields.each(fn(k, v) {
    fields.set("&." + k, v)
    fields.set("link." + k, v)
  })
  if is_symmetric {
    other_rec.fields.each(fn(k, v) {
      fields.set("target." + k, v)
      fields.set("source." + k, v)
    })
  } else {
    let ep_prefix = other_endpoint_prefix(direction) + "."
    other_rec.fields.each(fn(k, v) { fields.set(ep_prefix + k, v) })
  }
  @storage.Record::new(fields~)
}

///|
/// Extracts a numeric field from a record, supporting `&.`/`link.`/`target.`/`source.`
/// prefixes and normalizing `Null`/missing/non-finite values to `0.0`.
fn extract_numeric_field(rec : @storage.Record, field : String) -> Double {
  match extract_field_from_record(rec, field) {
    Some(v) => return sql_value_to_finite_double(Some(v))
    None => ()
  }
  let (_side, inner) = parse_field_prefix(field)
  sql_value_to_finite_double(extract_field_from_record(rec, inner))
}

///|
fn extract_local_keys_from_fields(
  value_fields : Array[String],
  attribute_query : Array[String],
) -> Array[String] {
  let out : Array[String] = []
  for f in value_fields {
    if f.length() > 0 {
      let (_s, inner) = parse_field_prefix(f)
      push_unique_str(out, top_level_segment(inner))
    }
  }
  for aq in attribute_query {
    if aq.length() > 0 {
      let (_s, inner) = parse_field_prefix(aq)
      push_unique_str(out, top_level_segment(inner))
    }
  }
  out
}

///|
fn link_belongs_to_host(
  rec : @storage.Record,
  hid : String,
  direction : @storage.RelationDirection,
  is_symmetric : Bool,
) -> Bool {
  if is_symmetric {
    record_field_equals_id(rec, "source_id", hid) ||
    record_field_equals_id(rec, "target_id", hid)
  } else {
    match direction {
      @storage.RelationDirection::SourceToTarget =>
        record_field_equals_id(rec, "source_id", hid)
      @storage.RelationDirection::TargetToSource =>
        record_field_equals_id(rec, "target_id", hid)
    }
  }
}

///|
fn link_other_endpoint_id(
  rec : @storage.Record,
  hid : String,
  direction : @storage.RelationDirection,
  is_symmetric : Bool,
) -> String? {
  if is_symmetric {
    let s = record_field_id(rec, "source_id")
    let t = record_field_id(rec, "target_id")
    if s == Some(hid) {
      t
    } else {
      s
    }
  } else {
    match direction {
      @storage.RelationDirection::SourceToTarget =>
        record_field_id(rec, "target_id")
      @storage.RelationDirection::TargetToSource =>
        record_field_id(rec, "source_id")
    }
  }
}

///|
/// Queries all join-table links incident to `hid` (deduplicating symmetric self-loops).
async fn fetch_join_links_for_host(
  ctx : @runtime.ComputationContext,
  relation_name : String,
  direction : @storage.RelationDirection,
  is_symmetric : Bool,
  hid : String,
) -> Array[@storage.Record] raise @runtime.RuntimeError {
  if is_symmetric {
    let fwd = ctx.find_relations(relation_name, source_id=Some(hid))
    let rev = ctx.find_relations(relation_name, target_id=Some(hid))
    let seen_links : Map[String, Bool] = Map([])
    let merged : Array[@storage.Record] = []
    for l in fwd {
      let lid = l.id().unwrap_or("")
      if lid.length() == 0 || !seen_links.contains(lid) {
        if lid.length() > 0 {
          seen_links.set(lid, true)
        }
        merged.push(l)
      }
    }
    for l in rev {
      let lid = l.id().unwrap_or("")
      if lid.length() == 0 || !seen_links.contains(lid) {
        if lid.length() > 0 {
          seen_links.set(lid, true)
        }
        merged.push(l)
      }
    }
    merged
  } else {
    match direction {
      @storage.RelationDirection::SourceToTarget =>
        ctx.find_relations(relation_name, source_id=Some(hid))
      @storage.RelationDirection::TargetToSource =>
        ctx.find_relations(relation_name, target_id=Some(hid))
    }
  }
}

///|
/// Point lookup of join-table edge(s) connecting a single `(hid, other_id)` pair.
async fn fetch_join_links_between(
  ctx : @runtime.ComputationContext,
  relation_name : String,
  direction : @storage.RelationDirection,
  is_symmetric : Bool,
  hid : String,
  other_id : String,
) -> Array[@storage.Record] raise @runtime.RuntimeError {
  if is_symmetric {
    let fwd = ctx.find_relations(
      relation_name,
      source_id=Some(hid),
      target_id=Some(other_id),
    )
    if hid == other_id {
      return fwd
    }
    let rev = ctx.find_relations(
      relation_name,
      source_id=Some(other_id),
      target_id=Some(hid),
    )
    let seen : Map[String, Bool] = Map([])
    let merged : Array[@storage.Record] = []
    for l in fwd {
      let lid = l.id().unwrap_or("")
      if lid.length() == 0 || !seen.contains(lid) {
        if lid.length() > 0 {
          seen.set(lid, true)
        }
        merged.push(l)
      }
    }
    for l in rev {
      let lid = l.id().unwrap_or("")
      if lid.length() == 0 || !seen.contains(lid) {
        if lid.length() > 0 {
          seen.set(lid, true)
        }
        merged.push(l)
      }
    }
    merged
  } else {
    match direction {
      @storage.RelationDirection::SourceToTarget =>
        ctx.find_relations(
          relation_name,
          source_id=Some(hid),
          target_id=Some(other_id),
        )
      @storage.RelationDirection::TargetToSource =>
        ctx.find_relations(
          relation_name,
          source_id=Some(other_id),
          target_id=Some(hid),
        )
    }
  }
}

///|
/// Persists a `SqlValue` into `_RealDictionary_` inside `ctx.tx` (no mutation events emitted).
async fn set_internal_state_in_tx(
  ctx : @runtime.ComputationContext,
  key : String,
  val : @driver.SqlValue,
) -> Unit raise @runtime.RuntimeError {
  ctx.storage.set_global_value_in_tx(ctx.tx, key, val) catch {
    err => raise @runtime.RuntimeError::Storage(err)
  }
}

///|
fn serialize_sum_count_json(sum : Double, count : Int64) -> String {
  let obj : Map[String, Json] = Map([
    ("sum", Json::number(sanitize_double(sum))),
    ("count", Json::number(count.to_double())),
  ])
  Json::object(obj).stringify()
}

///|
fn parse_sum_count_json(raw : String) -> (Double, Int64)? {
  let parsed = @json.parse(raw) catch { _ => return None }
  match parsed {
    Object(map) =>
      match (map.get("sum"), map.get("count")) {
        (Some(Number(s, ..)), Some(Number(c, ..))) =>
          Some((sanitize_double(s), c.to_int64()))
        _ => None
      }
    _ => None
  }
}

///|
fn agg_item_state_key(
  handle_id : String,
  host_id : String,
  link_id : String,
) -> String {
  "__axiom_agg_item__:" + handle_id + ":" + host_id + ":" + link_id
}

///|
async fn read_sum_count_state(
  ctx : @runtime.ComputationContext,
  key : String,
) -> (Double, Int64)? raise @runtime.RuntimeError {
  match ctx.get_global_value(key) {
    Some(@driver.SqlValue::Text(raw)) => parse_sum_count_json(raw)
    _ => None
  }
}

///|
async fn write_sum_count_state(
  ctx : @runtime.ComputationContext,
  key : String,
  sum : Double,
  count : Int64,
) -> Unit raise @runtime.RuntimeError {
  let encoded = serialize_sum_count_json(sum, count)
  set_internal_state_in_tx(ctx, key, @driver.SqlValue::Text(encoded))
}

///|
fn collect_bool_exp_atoms(
  exp : @core.BoolExp,
  out : Array[@core.MatchAtom],
) -> Unit {
  match exp {
    @core.BoolExp::True | @core.BoolExp::False => ()
    @core.BoolExp::Not(inner) => collect_bool_exp_atoms(inner, out)
    @core.BoolExp::And(l, r) | @core.BoolExp::Or(l, r) => {
      collect_bool_exp_atoms(l, out)
      collect_bool_exp_atoms(r, out)
    }
    @core.BoolExp::Atom(atom) => out.push(atom)
  }
}

///|
/// Pre-evaluates any nested relation-path atoms targeting `target_entity` across `other_ids`
/// via one batched SQL `IN` query per nested atom, returning a parallel array indexed in
/// deterministic pre-order so mixed link + local target + nested target `BoolExp` trees
/// evaluate cleanly with exact 3VL semantics and zero invalid cross-table SQL pushes.
async fn precompute_join_nested_atoms(
  ctx : @runtime.ComputationContext,
  target_entity : String,
  other_ids : Array[String],
  direction : @storage.RelationDirection,
  is_symmetric : Bool,
  expr : @core.BoolExp,
) -> Array[Map[String, Bool]?] raise @runtime.RuntimeError {
  let atoms : Array[@core.MatchAtom] = []
  collect_bool_exp_atoms(expr, atoms)
  let results : Array[Map[String, Bool]?] = []
  let in_vals = other_ids.map(fn(s) { @driver.SqlValue::Text(s) })
  let in_match = @storage.MatchExp::In("id", in_vals)
  let tm = ctx.storage.table_map
  for atom in atoms {
    let (side, inner) = parse_field_prefix(atom.key)
    let is_target_side = is_other_endpoint_prefix(side, direction, is_symmetric) ||
      side == ""
    if is_target_side && inner.contains(".") {
      let root = top_level_segment(inner)
      if tm.get_relation_endpoint(target_entity, root) is Some(_) {
        let stripped_exp = @core.BoolExp::Atom({ key: inner, op: atom.op, })
        match compile_bool_exp_to_match_exp(stripped_exp) {
          Some(sql_atom) => {
            let matched_rows = ctx.find_records(
              target_entity,
              match_exp=@storage.MatchExp::And(in_match, sql_atom),
              query=@storage.AttributeQuery::Fields(["id"]),
            )
            let mset : Map[String, Bool] = Map([])
            for r in matched_rows {
              match r.id() {
                Some(id) => mset.set(id, true)
                None => ()
              }
            }
            results.push(Some(mset))
            continue
          }
          None => ()
        }
      }
    }
    results.push(None)
  }
  results
}

///|
/// Single authoritative `plan_incremental` shared across `Count`, `Summation`,
/// `WeightedSummation`, and `Average`.
fn plan_agg_incremental(
  record_name : String,
  binding : AggRelationBinding,
  local_filter_keys : Array[String],
  local_value_fields : Array[String],
  attribute_query : Array[String],
  has_callback : Bool,
  filter_is_local : Bool,
  nested_filter_deps : Array[NestedDepRule],
  inline_host_needs_target : Bool,
  trace : ExecutionTrace,
  event : @storage.RecordMutationEvent,
) -> @runtime.IncrementalPlan {
  let record_skip = fn(reason : String) -> @runtime.IncrementalPlan {
    trace.record_skip()
    @runtime.IncrementalPlan::Skip(reason)
  }
  if nested_deps_trigger_event(nested_filter_deps, event) {
    return @runtime.IncrementalPlan::FullRecompute(
      "nested relation filter dependency changed",
    )
  }

  let watched_local : Array[String] = []
  for fk in local_filter_keys {
    push_unique_str(watched_local, fk)
  }
  for vf in local_value_fields {
    push_unique_str(watched_local, vf)
  }
  for aq in attribute_query {
    let (_s, inner) = parse_field_prefix(aq)
    push_unique_str(watched_local, top_level_segment(inner))
  }
  let callback_unbounded_fields = has_callback && attribute_query.length() == 0

  match binding {
    AggRelationBinding::Unbound => {
      if event.record_name != record_name {
        return record_skip("unrelated record")
      }
      if !filter_is_local {
        return match event.kind {
          @core.MutationEventKind::Update if !callback_unbounded_fields &&
            (
              watched_local.length() == 0 ||
              (
                event.changed_keys.length() > 0 &&
                !keys_intersect(event.changed_keys, watched_local)
              )
            ) =>
            record_skip(
              "update does not affect nested aggregate filter or value",
            )
          _ =>
            @runtime.IncrementalPlan::FullRecompute(
              "aggregate filter references nested relation path",
            )
        }
      }
      match event.kind {
        @core.MutationEventKind::Create | @core.MutationEventKind::Delete =>
          @runtime.IncrementalPlan::Incremental([], true)
        @core.MutationEventKind::Update =>
          if !callback_unbounded_fields &&
            (
              watched_local.length() == 0 ||
              (
                event.changed_keys.length() > 0 &&
                !keys_intersect(event.changed_keys, watched_local)
              )
            ) {
            record_skip(
              "update does not affect aggregate filter or value field",
            )
          } else {
            @runtime.IncrementalPlan::Incremental(watched_local, true)
          }
        @core.MutationEventKind::Any =>
          @runtime.IncrementalPlan::FullRecompute("generic mutation event")
      }
    }
    AggRelationBinding::InlineFkChild(child_entity~, fk_property~, ..) => {
      if event.record_name != child_entity {
        return record_skip("unrelated record")
      }
      if !filter_is_local {
        return match event.kind {
          @core.MutationEventKind::Update if !callback_unbounded_fields &&
            event.changed_keys.length() > 0 &&
            !event.changed_keys.contains(fk_property) &&
            !keys_intersect(event.changed_keys, watched_local) =>
            record_skip(
              "update does not affect relation fk, nested filter, or value field",
            )
          _ =>
            @runtime.IncrementalPlan::FullRecompute(
              "aggregate filter references nested relation path",
            )
        }
      }
      match event.kind {
        @core.MutationEventKind::Create | @core.MutationEventKind::Delete =>
          @runtime.IncrementalPlan::Incremental([fk_property], true)
        @core.MutationEventKind::Update => {
          let touches_fk = event.changed_keys.length() == 0 ||
            event.changed_keys.contains(fk_property)
          let touches_val_or_filter = callback_unbounded_fields ||
            (
              watched_local.length() > 0 &&
              (
                event.changed_keys.length() == 0 ||
                keys_intersect(event.changed_keys, watched_local)
              )
            )
          if !touches_fk && !touches_val_or_filter {
            record_skip(
              "update does not affect relation fk, filter, or value field",
            )
          } else {
            @runtime.IncrementalPlan::Incremental([fk_property], true)
          }
        }
        @core.MutationEventKind::Any =>
          @runtime.IncrementalPlan::FullRecompute("generic mutation event")
      }
    }
    AggRelationBinding::InlineFkHost(
      host_entity~,
      fk_property~,
      target_entity~,
      target_is_view~,
      ..
    ) => {
      let needs_target = inline_host_needs_target || target_is_view
      let is_host = event.record_name == host_entity
      let is_target = needs_target && event.record_name == target_entity
      if !is_host && !is_target {
        return record_skip("unrelated record")
      }
      if !filter_is_local {
        return @runtime.IncrementalPlan::FullRecompute(
          "inline host aggregate filter references nested relation path",
        )
      }
      match event.kind {
        @core.MutationEventKind::Create | @core.MutationEventKind::Delete =>
          @runtime.IncrementalPlan::Incremental([fk_property], true)
        @core.MutationEventKind::Update => {
          let touches_host_fk = is_host &&
            (
              event.changed_keys.length() == 0 ||
              event.changed_keys.contains(fk_property)
            )
          let touches_target = is_target &&
            (
              callback_unbounded_fields ||
              (
                watched_local.length() > 0 &&
                (
                  event.changed_keys.length() == 0 ||
                  keys_intersect(event.changed_keys, watched_local)
                )
              )
            )
          if !touches_host_fk && !touches_target {
            record_skip(
              "update does not affect inline host fk, filter, or target value field",
            )
          } else {
            @runtime.IncrementalPlan::Incremental([fk_property], true)
          }
        }
        @core.MutationEventKind::Any =>
          @runtime.IncrementalPlan::FullRecompute("generic mutation event")
      }
    }
    AggRelationBinding::JoinTableLink(
      relation_name~,
      target_entity~,
      needs_target_record~,
      link_watched_fields~,
      target_watched_fields~,
      ..
    ) => {
      let is_rel = event.record_name == relation_name
      let is_target = needs_target_record && event.record_name == target_entity
      if !is_rel && !is_target {
        return record_skip("unrelated record")
      }
      if !filter_is_local {
        match event.kind {
          @core.MutationEventKind::Update if !callback_unbounded_fields &&
            event.changed_keys.length() > 0 => {
            let rel_hit = is_rel &&
              link_watched_fields.length() > 0 &&
              keys_intersect(event.changed_keys, link_watched_fields)
            let tgt_hit = is_target &&
              target_watched_fields.length() > 0 &&
              keys_intersect(event.changed_keys, target_watched_fields)
            if !rel_hit && !tgt_hit {
              return record_skip(
                "update does not affect nested join-table aggregate fields",
              )
            }
          }
          _ => ()
        }
        return @runtime.IncrementalPlan::FullRecompute(
          "join-table aggregate filter references nested relation path",
        )
      }
      if is_rel {
        match event.kind {
          @core.MutationEventKind::Create | @core.MutationEventKind::Delete =>
            @runtime.IncrementalPlan::Incremental([], true)
          @core.MutationEventKind::Update => {
            let link_relevant = callback_unbounded_fields ||
              (
                link_watched_fields.length() > 0 &&
                (
                  event.changed_keys.length() == 0 ||
                  keys_intersect(event.changed_keys, link_watched_fields)
                )
              )
            if !link_relevant {
              record_skip(
                "join-table link update does not affect aggregate fields",
              )
            } else {
              @runtime.IncrementalPlan::Incremental(
                link_watched_fields.copy(),
                true,
              )
            }
          }
          @core.MutationEventKind::Any =>
            @runtime.IncrementalPlan::FullRecompute("generic mutation event")
        }
      } else {
        match event.kind {
          @core.MutationEventKind::Create | @core.MutationEventKind::Delete =>
            @runtime.IncrementalPlan::Incremental([], true)
          @core.MutationEventKind::Update => {
            let target_relevant = callback_unbounded_fields ||
              (
                target_watched_fields.length() > 0 &&
                (
                  event.changed_keys.length() == 0 ||
                  keys_intersect(event.changed_keys, target_watched_fields)
                )
              )
            if !target_relevant {
              record_skip(
                "join-table target update does not affect aggregate fields",
              )
            } else {
              @runtime.IncrementalPlan::Incremental(
                target_watched_fields.copy(),
                true,
              )
            }
          }
          @core.MutationEventKind::Any =>
            @runtime.IncrementalPlan::FullRecompute("generic mutation event")
        }
      }
    }
  }
}

///|
/// Unified `compute_full` engine shared across `Count`, `Summation`, `WeightedSummation`,
/// and `Average`. Returns `(sum, count)` over all matching items, and for `JoinTableLink`
/// with `needs_target_record` initializes per-link item states in `_RealDictionary_`.
async fn compute_agg_full(
  handle_id : String,
  record_name : String,
  binding : AggRelationBinding,
  match_exp : @core.BoolExp?,
  filter_is_local : Bool,
  inline_host_needs_target : Bool,
  ctx : @runtime.ComputationContext,
  host_id : String?,
  item_predicate : (@storage.Record) -> Bool,
  eval_value : (@storage.Record) -> Double,
) -> (Double, Int64) raise @runtime.RuntimeError {
  let eval_rows = fn(
    rows : Array[@storage.Record],
    in_memory_filter : @core.BoolExp?,
  ) -> (Double, Int64) {
    let mut total = 0.0
    let mut cnt = 0L
    for row in rows {
      let ok_filter = match in_memory_filter {
        None => true
        Some(expr) => eval_record_bool_exp(expr, row)
      }
      if ok_filter && item_predicate(row) {
        total = sanitize_double(total + sanitize_double(eval_value(row)))
        cnt = cnt + 1L
      }
    }
    (total, cnt)
  }

  match binding {
    AggRelationBinding::Unbound =>
      if ctx.storage.table_map.is_entity_or_entity_view(record_name) {
        match match_exp {
          None => eval_rows(ctx.find_records(record_name), None)
          Some(expr) =>
            match compile_bool_exp_to_match_exp(expr) {
              Some(sql_match) =>
                eval_rows(
                  ctx.find_records(record_name, match_exp=sql_match),
                  None,
                )
              None => eval_rows(ctx.find_records(record_name), Some(expr))
            }
        }
      } else if ctx.storage.table_map.is_relation_or_relation_view(record_name) {
        eval_rows(ctx.find_relations(record_name), match_exp)
      } else {
        raise @runtime.RuntimeError::ComputationFailed(
          computation=handle_id,
          message="unknown aggregation source record: " + record_name,
        )
      }
    AggRelationBinding::InlineFkChild(child_entity~, fk_property~, ..) =>
      match host_id {
        None => (0.0, 0L)
        Some(hid) => {
          let fk_match = @storage.MatchExp::Eq(
            fk_property,
            @driver.SqlValue::Text(hid),
          )
          match match_exp {
            None =>
              eval_rows(
                ctx.find_records(child_entity, match_exp=fk_match),
                None,
              )
            Some(expr) =>
              match compile_bool_exp_to_match_exp(expr) {
                Some(sql_filter) =>
                  eval_rows(
                    ctx.find_records(
                      child_entity,
                      match_exp=@storage.MatchExp::And(fk_match, sql_filter),
                    ),
                    None,
                  )
                None =>
                  eval_rows(
                    ctx.find_records(child_entity, match_exp=fk_match),
                    Some(expr),
                  )
              }
          }
        }
      }
    AggRelationBinding::InlineFkHost(
      host_entity~,
      fk_property~,
      target_entity~,
      target_is_view~,
      ..
    ) =>
      match host_id {
        None => (0.0, 0L)
        Some(hid) =>
          match
            ctx.find_one(
              host_entity,
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(hid)),
            ) {
            None => (0.0, 0L)
            Some(host_rec) =>
              match record_field_id(host_rec, fk_property) {
                None => (0.0, 0L)
                Some(target_id) =>
                  if !inline_host_needs_target && !target_is_view {
                    (1.0, 1L)
                  } else {
                    let id_match = @storage.MatchExp::Eq(
                      "id",
                      @driver.SqlValue::Text(target_id),
                    )
                    match match_exp {
                      None =>
                        eval_rows(
                          ctx.find_records(target_entity, match_exp=id_match),
                          None,
                        )
                      Some(expr) =>
                        match compile_bool_exp_to_match_exp(expr) {
                          Some(sql_filter) =>
                            eval_rows(
                              ctx.find_records(
                                target_entity,
                                match_exp=@storage.MatchExp::And(
                                  id_match, sql_filter,
                                ),
                              ),
                              None,
                            )
                          None =>
                            eval_rows(
                              ctx.find_records(
                                target_entity,
                                match_exp=id_match,
                              ),
                              Some(expr),
                            )
                        }
                    }
                  }
              }
          }
      }
    AggRelationBinding::JoinTableLink(
      relation_name~,
      direction~,
      target_entity~,
      is_symmetric~,
      needs_target_record~,
      prefer_target_fields~,
      ..
    ) =>
      match host_id {
        None => (0.0, 0L)
        Some(hid) => {
          let links = fetch_join_links_for_host(
            ctx, relation_name, direction, is_symmetric, hid,
          )
          if !needs_target_record {
            eval_rows(links, match_exp)
          } else if links.length() == 0 {
            (0.0, 0L)
          } else {
            let other_ids : Array[String] = []
            for l in links {
              match link_other_endpoint_id(l, hid, direction, is_symmetric) {
                Some(oid) => push_unique_str(other_ids, oid)
                None => ()
              }
            }
            let targets_by_id : Map[String, @storage.Record] = Map([])
            let mut nested_atom_sets : Array[Map[String, Bool]?] = []
            if other_ids.length() > 0 {
              let in_vals = other_ids.map(fn(s) { @driver.SqlValue::Text(s) })
              let in_match = @storage.MatchExp::In("id", in_vals)
              // Fetch all linked target rows without pushing link/prefixed predicates onto target SQL.
              let fetched_targets = ctx.find_records(
                target_entity,
                match_exp=in_match,
              )
              for t in fetched_targets {
                match t.id() {
                  Some(tid) => targets_by_id.set(tid, t)
                  None => ()
                }
              }
              if !filter_is_local {
                match match_exp {
                  Some(expr) =>
                    nested_atom_sets = precompute_join_nested_atoms(
                      ctx, target_entity, other_ids, direction, is_symmetric, expr,
                    )
                  None => ()
                }
              }
            }
            let mut total = 0.0
            let mut cnt = 0L
            for l in links {
              let (item_v, item_c) : (Double, Int64) = match
                link_other_endpoint_id(l, hid, direction, is_symmetric) {
                Some(oid) =>
                  match targets_by_id.get(oid) {
                    Some(t_rec) => {
                      let merged = merge_link_and_target_record(
                        l, t_rec, direction, is_symmetric, prefer_target_fields,
                      )
                      let ok_filter = match match_exp {
                        None => true
                        Some(expr) =>
                          if filter_is_local {
                            eval_record_bool_exp(expr, merged)
                          } else {
                            let mut idx = 0
                            eval_bool_exp_with_atom_eval(expr, fn(atom) {
                              let cur = idx
                              idx = idx + 1
                              if cur < nested_atom_sets.length() {
                                match nested_atom_sets[cur] {
                                  Some(mset) =>
                                    if mset.contains(oid) {
                                      return TriBool::True
                                    } else {
                                      return TriBool::False
                                    }
                                  None => ()
                                }
                              }
                              eval_match_op_tri(
                                extract_field_from_record(merged, atom.key),
                                atom.op,
                              )
                            })
                          }
                      }
                      if ok_filter && item_predicate(merged) {
                        (sanitize_double(eval_value(merged)), 1L)
                      } else {
                        (0.0, 0L)
                      }
                    }
                    None => (0.0, 0L)
                  }
                None => (0.0, 0L)
              }
              match l.id() {
                Some(lid) if lid.length() > 0 =>
                  write_sum_count_state(
                    ctx,
                    agg_item_state_key(handle_id, hid, lid),
                    item_v,
                    item_c,
                  )
                _ => ()
              }
              total = sanitize_double(total + item_v)
              cnt = cnt + item_c
            }
            (total, cnt)
          }
        }
      }
  }
}

///|
/// Outcome of attempting an O(1) incremental delta update.
priv enum NumericIncrementalDelta {
  Delta(sum_delta~ : Double, count_delta~ : Int64)
  ExactSingle(sum~ : Double, count~ : Int64)
  Fallback(String)
}

///|
/// Unified O(1) incremental delta engine shared across `Count`, `Summation`,
/// `WeightedSummation`, and `Average`. Never performs a table scan.
async fn compute_agg_delta(
  handle_id : String,
  binding : AggRelationBinding,
  match_exp : @core.BoolExp?,
  inline_host_needs_target : Bool,
  ctx : @runtime.ComputationContext,
  event : @storage.RecordMutationEvent,
  host_id : String?,
  item_predicate : (@storage.Record) -> Bool,
  eval_value : (@storage.Record) -> Double,
) -> NumericIncrementalDelta raise @runtime.RuntimeError {
  let matches_local = fn(rec : @storage.Record) -> Bool {
    let ok_filter = match match_exp {
      None => true
      Some(expr) => eval_record_bool_exp(expr, rec)
    }
    ok_filter && item_predicate(rec)
  }

  match binding {
    AggRelationBinding::Unbound =>
      match event.kind {
        @core.MutationEventKind::Create =>
          match event.record {
            Some(rec) =>
              if matches_local(rec) {
                NumericIncrementalDelta::Delta(
                  sum_delta=sanitize_double(eval_value(rec)),
                  count_delta=1L,
                )
              } else {
                NumericIncrementalDelta::Delta(sum_delta=0.0, count_delta=0L)
              }
            None =>
              if match_exp is None && !inline_host_needs_target {
                NumericIncrementalDelta::Delta(sum_delta=1.0, count_delta=1L)
              } else {
                NumericIncrementalDelta::Fallback(
                  "missing created record snapshot",
                )
              }
          }
        @core.MutationEventKind::Delete =>
          match event.old_record {
            Some(rec) =>
              if matches_local(rec) {
                NumericIncrementalDelta::Delta(
                  sum_delta=-sanitize_double(eval_value(rec)),
                  count_delta=-1L,
                )
              } else {
                NumericIncrementalDelta::Delta(sum_delta=0.0, count_delta=0L)
              }
            None =>
              if match_exp is None && !inline_host_needs_target {
                NumericIncrementalDelta::Delta(sum_delta=-1.0, count_delta=-1L)
              } else {
                NumericIncrementalDelta::Fallback(
                  "missing deleted record snapshot",
                )
              }
          }
        @core.MutationEventKind::Update =>
          match (event.old_record, event.record) {
            (Some(old_rec), Some(new_rec)) => {
              let old_in = matches_local(old_rec)
              let new_in = matches_local(new_rec)
              let old_v = if old_in {
                sanitize_double(eval_value(old_rec))
              } else {
                0.0
              }
              let new_v = if new_in {
                sanitize_double(eval_value(new_rec))
              } else {
                0.0
              }
              let dc = (if new_in { 1L } else { 0L }) -
                (if old_in { 1L } else { 0L })
              NumericIncrementalDelta::Delta(
                sum_delta=sanitize_double(new_v - old_v),
                count_delta=dc,
              )
            }
            _ =>
              NumericIncrementalDelta::Fallback(
                "missing before/after snapshots for update",
              )
          }
        @core.MutationEventKind::Any =>
          NumericIncrementalDelta::Fallback("generic mutation event")
      }
    AggRelationBinding::InlineFkChild(fk_property~, ..) => {
      let hid = match host_id {
        Some(h) => h
        None =>
          return NumericIncrementalDelta::Fallback(
            "missing host_id for InlineFkChild",
          )
      }
      let check_in = fn(rec : @storage.Record) -> Bool {
        record_field_equals_id(rec, fk_property, hid) && matches_local(rec)
      }
      match event.kind {
        @core.MutationEventKind::Create =>
          match event.record {
            Some(rec) =>
              if check_in(rec) {
                NumericIncrementalDelta::Delta(
                  sum_delta=sanitize_double(eval_value(rec)),
                  count_delta=1L,
                )
              } else {
                NumericIncrementalDelta::Delta(sum_delta=0.0, count_delta=0L)
              }
            None =>
              NumericIncrementalDelta::Fallback(
                "missing created child snapshot",
              )
          }
        @core.MutationEventKind::Delete =>
          match event.old_record {
            Some(rec) =>
              if check_in(rec) {
                NumericIncrementalDelta::Delta(
                  sum_delta=-sanitize_double(eval_value(rec)),
                  count_delta=-1L,
                )
              } else {
                NumericIncrementalDelta::Delta(sum_delta=0.0, count_delta=0L)
              }
            None =>
              NumericIncrementalDelta::Fallback(
                "missing deleted child snapshot",
              )
          }
        @core.MutationEventKind::Update =>
          match (event.old_record, event.record) {
            (Some(old_rec), Some(new_rec)) => {
              let old_in = check_in(old_rec)
              let new_in = check_in(new_rec)
              let old_v = if old_in {
                sanitize_double(eval_value(old_rec))
              } else {
                0.0
              }
              let new_v = if new_in {
                sanitize_double(eval_value(new_rec))
              } else {
                0.0
              }
              let dc = (if new_in { 1L } else { 0L }) -
                (if old_in { 1L } else { 0L })
              NumericIncrementalDelta::Delta(
                sum_delta=sanitize_double(new_v - old_v),
                count_delta=dc,
              )
            }
            _ =>
              NumericIncrementalDelta::Fallback(
                "missing before/after child snapshots",
              )
          }
        @core.MutationEventKind::Any =>
          NumericIncrementalDelta::Fallback("generic mutation event")
      }
    }
    AggRelationBinding::InlineFkHost(
      host_entity~,
      fk_property~,
      target_entity~,
      target_is_view~,
      ..
    ) => {
      if !inline_host_needs_target && !target_is_view {
        // Pure zero-query FK presence delta (unfiltered non-view Count on InlineFkHost).
        let has_fk = fn(rec : @storage.Record) -> Bool {
          record_field_id(rec, fk_property) is Some(_)
        }
        let (was_in, is_in) : (Bool, Bool) = match event.kind {
          @core.MutationEventKind::Create =>
            match event.record {
              Some(r) => (false, has_fk(r))
              None =>
                return NumericIncrementalDelta::Fallback(
                  "missing created host snapshot",
                )
            }
          @core.MutationEventKind::Delete =>
            match event.old_record {
              Some(r) => (has_fk(r), false)
              None =>
                return NumericIncrementalDelta::Fallback(
                  "missing deleted host snapshot",
                )
            }
          @core.MutationEventKind::Update =>
            match (event.old_record, event.record) {
              (Some(o), Some(n)) => (has_fk(o), has_fk(n))
              _ =>
                return NumericIncrementalDelta::Fallback(
                  "missing before/after host snapshots",
                )
            }
          @core.MutationEventKind::Any =>
            return NumericIncrementalDelta::Fallback("generic mutation event")
        }
        let dc = (if is_in { 1L } else { 0L }) - (if was_in { 1L } else { 0L })
        return NumericIncrementalDelta::Delta(
          sum_delta=dc.to_double(),
          count_delta=dc,
        )
      }
      let hid = match host_id {
        Some(h) => h
        None =>
          return NumericIncrementalDelta::Fallback(
            "missing host_id for InlineFkHost",
          )
      }
      // At most ONE related target exists per host: resolve via 1-2 O(1) PK lookups.
      let host_rec_opt = if event.record_name == host_entity &&
        event.record_id == hid {
        match event.kind {
          @core.MutationEventKind::Delete => None
          _ =>
            match event.record {
              Some(r) => Some(r)
              None =>
                ctx.find_one(
                  host_entity,
                  @storage.MatchExp::Eq("id", @driver.SqlValue::Text(hid)),
                )
            }
        }
      } else {
        ctx.find_one(
          host_entity,
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(hid)),
        )
      }
      match host_rec_opt {
        None => NumericIncrementalDelta::ExactSingle(sum=0.0, count=0L)
        Some(host_rec) =>
          match record_field_id(host_rec, fk_property) {
            None => NumericIncrementalDelta::ExactSingle(sum=0.0, count=0L)
            Some(tid) => {
              let target_rec_opt = if event.record_name == target_entity &&
                event.record_id == tid {
                match event.kind {
                  @core.MutationEventKind::Delete => None
                  _ =>
                    match event.record {
                      Some(r) => Some(r)
                      None =>
                        ctx.find_one(
                          target_entity,
                          @storage.MatchExp::Eq(
                            "id",
                            @driver.SqlValue::Text(tid),
                          ),
                        )
                    }
                }
              } else {
                ctx.find_one(
                  target_entity,
                  @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tid)),
                )
              }
              match target_rec_opt {
                Some(t_rec) if matches_local(t_rec) =>
                  NumericIncrementalDelta::ExactSingle(
                    sum=sanitize_double(eval_value(t_rec)),
                    count=1L,
                  )
                _ => NumericIncrementalDelta::ExactSingle(sum=0.0, count=0L)
              }
            }
          }
      }
    }
    AggRelationBinding::JoinTableLink(
      relation_name~,
      direction~,
      target_entity~,
      is_symmetric~,
      needs_target_record~,
      prefer_target_fields~,
      ..
    ) => {
      let hid = match host_id {
        Some(h) => h
        None =>
          return NumericIncrementalDelta::Fallback(
            "missing host_id for JoinTableLink",
          )
      }
      if !needs_target_record {
        // Pure zero-DB-query link snapshot delta.
        let check_link = fn(rec : @storage.Record) -> Bool {
          link_belongs_to_host(rec, hid, direction, is_symmetric) &&
          matches_local(rec)
        }
        match event.kind {
          @core.MutationEventKind::Create =>
            match event.record {
              Some(rec) =>
                if check_link(rec) {
                  NumericIncrementalDelta::Delta(
                    sum_delta=sanitize_double(eval_value(rec)),
                    count_delta=1L,
                  )
                } else {
                  NumericIncrementalDelta::Delta(sum_delta=0.0, count_delta=0L)
                }
              None =>
                NumericIncrementalDelta::Fallback(
                  "missing created link snapshot",
                )
            }
          @core.MutationEventKind::Delete =>
            match event.old_record {
              Some(rec) =>
                if check_link(rec) {
                  NumericIncrementalDelta::Delta(
                    sum_delta=-sanitize_double(eval_value(rec)),
                    count_delta=-1L,
                  )
                } else {
                  NumericIncrementalDelta::Delta(sum_delta=0.0, count_delta=0L)
                }
              None =>
                NumericIncrementalDelta::Fallback(
                  "missing deleted link snapshot",
                )
            }
          @core.MutationEventKind::Update =>
            match (event.old_record, event.record) {
              (Some(old_rec), Some(new_rec)) => {
                let old_in = check_link(old_rec)
                let new_in = check_link(new_rec)
                let old_v = if old_in {
                  sanitize_double(eval_value(old_rec))
                } else {
                  0.0
                }
                let new_v = if new_in {
                  sanitize_double(eval_value(new_rec))
                } else {
                  0.0
                }
                let dc = (if new_in { 1L } else { 0L }) -
                  (if old_in { 1L } else { 0L })
                NumericIncrementalDelta::Delta(
                  sum_delta=sanitize_double(new_v - old_v),
                  count_delta=dc,
                )
              }
              _ =>
                NumericIncrementalDelta::Fallback(
                  "missing before/after link snapshots",
                )
            }
          @core.MutationEventKind::Any =>
            NumericIncrementalDelta::Fallback("generic mutation event")
        }
      } else if event.record_name == relation_name {
        // Cross-entity JoinTableLink: O(1) per-link item state + single-row target PK lookup.
        let link_id = if event.record_id.length() > 0 {
          event.record_id
        } else {
          match event.record {
            Some(r) => r.id().unwrap_or("")
            None =>
              match event.old_record {
                Some(r) => r.id().unwrap_or("")
                None => ""
              }
          }
        }
        if link_id.length() == 0 {
          return NumericIncrementalDelta::Fallback(
            "missing link_id for cross-entity join incremental update",
          )
        }
        let item_key = agg_item_state_key(handle_id, hid, link_id)
        let (old_v, old_c) = match read_sum_count_state(ctx, item_key) {
          Some(prev) => prev
          None =>
            if event.kind == @core.MutationEventKind::Create {
              (0.0, 0L)
            } else {
              return NumericIncrementalDelta::Fallback(
                "missing persisted join-item state",
              )
            }
        }
        let (new_v, new_c) : (Double, Int64) = match event.kind {
          @core.MutationEventKind::Delete => (0.0, 0L)
          @core.MutationEventKind::Create | @core.MutationEventKind::Update =>
            match event.record {
              Some(link_rec) =>
                if !link_belongs_to_host(link_rec, hid, direction, is_symmetric) {
                  (0.0, 0L)
                } else {
                  match
                    link_other_endpoint_id(
                      link_rec, hid, direction, is_symmetric,
                    ) {
                    Some(oid) =>
                      match
                        ctx.find_one(
                          target_entity,
                          @storage.MatchExp::Eq(
                            "id",
                            @driver.SqlValue::Text(oid),
                          ),
                        ) {
                        Some(t_rec) => {
                          let merged = merge_link_and_target_record(
                            link_rec, t_rec, direction, is_symmetric, prefer_target_fields,
                          )
                          if matches_local(merged) {
                            (sanitize_double(eval_value(merged)), 1L)
                          } else {
                            (0.0, 0L)
                          }
                        }
                        None => (0.0, 0L)
                      }
                    None => (0.0, 0L)
                  }
                }
              None =>
                return NumericIncrementalDelta::Fallback(
                  "missing link snapshot",
                )
            }
          @core.MutationEventKind::Any =>
            return NumericIncrementalDelta::Fallback("generic mutation event")
        }
        write_sum_count_state(ctx, item_key, new_v, new_c)
        NumericIncrementalDelta::Delta(
          sum_delta=sanitize_double(new_v - old_v),
          count_delta=new_c - old_c,
        )
      } else if event.record_name == target_entity &&
        event.record_id.length() > 0 {
        // Target entity mutated: O(1) single-edge lookup between (hid, target_id).
        let edges = fetch_join_links_between(
          ctx,
          relation_name,
          direction,
          is_symmetric,
          hid,
          event.record_id,
        )
        let target_rec_opt = match event.kind {
          @core.MutationEventKind::Delete => None
          _ =>
            match event.record {
              Some(r) => Some(r)
              None =>
                ctx.find_one(
                  target_entity,
                  @storage.MatchExp::Eq(
                    "id",
                    @driver.SqlValue::Text(event.record_id),
                  ),
                )
            }
        }
        let mut total_dsum = 0.0
        let mut total_dcnt = 0L
        for edge in edges {
          let lid = edge.id().unwrap_or("")
          if lid.length() == 0 {
            return NumericIncrementalDelta::Fallback(
              "missing edge id during target incremental update",
            )
          }
          let item_key = agg_item_state_key(handle_id, hid, lid)
          let (old_v, old_c) = match read_sum_count_state(ctx, item_key) {
            Some(prev) => prev
            None =>
              if event.kind == @core.MutationEventKind::Create {
                (0.0, 0L)
              } else {
                return NumericIncrementalDelta::Fallback(
                  "missing persisted join-item state on target update",
                )
              }
          }
          let (new_v, new_c) : (Double, Int64) = match target_rec_opt {
            Some(t_rec) => {
              let merged = merge_link_and_target_record(
                edge, t_rec, direction, is_symmetric, prefer_target_fields,
              )
              if matches_local(merged) {
                (sanitize_double(eval_value(merged)), 1L)
              } else {
                (0.0, 0L)
              }
            }
            None => (0.0, 0L)
          }
          write_sum_count_state(ctx, item_key, new_v, new_c)
          total_dsum = sanitize_double(total_dsum + (new_v - old_v))
          total_dcnt = total_dcnt + (new_c - old_c)
        }
        NumericIncrementalDelta::Delta(
          sum_delta=total_dsum,
          count_delta=total_dcnt,
        )
      } else {
        NumericIncrementalDelta::Delta(sum_delta=0.0, count_delta=0L)
      }
    }
  }
}
