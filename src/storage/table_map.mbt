///|
/// Logical scalar kind used for consistent cross-dialect value normalization and decoding.
#derive(Eq, Debug)
pub(all) enum ColumnLogicalKind {
  Text
  Int
  Float
  Bool
  Bytes
  Json
  Custom(String)
}

///|
/// Physical column descriptor for an entity property, primary key, or inline foreign key.
#derive(Eq, Debug)
pub(all) struct ColumnMapping {
  property_name : String
  column_name : String
  sqlite_type : String
  postgres_type : String
  logical_kind : ColumnLogicalKind
  nullable : Bool
  is_primary_key : Bool
  is_foreign_key : Bool
  references_table : String?
  default_value : @driver.SqlValue?
}

///|
/// Traversal direction along a declared relation from an endpoint entity.
#derive(Eq, Debug)
pub(all) enum RelationDirection {
  SourceToTarget
  TargetToSource
}

///|
/// Acyclic per-entity relation navigation entry indexed by logical relation property name.
#derive(Eq, Debug)
pub(all) struct RelationEndpoint {
  relation_name : String
  direction : RelationDirection
  property_name : String
  target_entity : String
  is_to_many : Bool
}

///|
/// Physical table descriptor for an entity (acyclic, string-keyed).
#derive(Eq, Debug)
pub(all) struct EntityMapping {
  entity_name : String
  table_name : String
  columns : Array[ColumnMapping]
  column_by_property : Map[String, ColumnMapping]
  relation_endpoints : Map[String, RelationEndpoint]
  unique_indexes : Array[(String, Array[String])]
  fk_indexes : Array[(String, String)]
  identity : IdentityMapping?
  managed_constraints : Array[ManagedConstraintSpec]
}

///|
/// Physical storage layout descriptor for a declared relation.
#derive(Eq, Debug)
pub(all) enum RelationLayout {
  InlineForeignKey(
    host_entity~ : String,
    fk_property~ : String,
    fk_column~ : String,
    target_entity~ : String,
  )
  JoinTable(
    table_name~ : String,
    source_column~ : String,
    target_column~ : String,
  )
}

///|
/// Acyclic mapping descriptor for a declared relation.
#derive(Eq, Debug)
pub(all) struct RelationMapping {
  relation_name : String
  source_entity : String
  source_property : String
  target_entity : String
  target_property : String
  cardinality : @core.Cardinality
  is_symmetric : Bool
  is_target_reliance : Bool
  layout : RelationLayout
  columns : Array[ColumnMapping]
  column_by_property : Map[String, ColumnMapping]
  managed_constraints : Array[ManagedConstraintSpec]
}

///|
/// Classification of declarative virtual/derived storage views compiled into `EntityToTableMap`.
#derive(Eq, Debug)
pub(all) enum ViewKind {
  FilteredEntity
  FilteredRelation
  MergedEntity
  MergedRelation
}

///|
/// Single reverse-lookup dependency path from a view's physical base record to a trigger entity
/// and the set of attributes whose mutation may alter view membership.
#derive(Eq, Debug)
pub(all) struct ViewDepPath {
  entity_name : String
  path : Array[String]
  attributes : Array[String]
}

///|
/// Compiled, acyclic metadata for a declarative view (`FilteredEntity`, `FilteredRelation`,
/// `MergedEntity`, or `MergedRelation`) with resolved base mapping, combined SQL predicate,
/// and transitive cross-entity / cross-relation dependencies.
#derive(Eq, Debug)
pub(all) struct ViewMapping {
  view_name : String
  kind : ViewKind
  direct_base_name : String
  resolved_base_name : String
  raw_match_exp : MatchExp
  resolved_match_exp : MatchExp
  base_is_relation : Bool
  source_entity : String?
  target_entity : String?
  source_property : String?
  target_property : String?
  cardinality : @core.Cardinality?
  is_symmetric : Bool
  dep_paths : Array[ViewDepPath]
  dep_entities : Array[String]
  dep_relations : Array[String]
  dep_properties : Array[(String, String)]
}

///|
/// Immutable, acyclic entity-to-table physical mapping compiled from `@core.Schema`.
#derive(Eq, Debug)
pub(all) struct EntityToTableMap {
  entities : Map[String, EntityMapping]
  relations : Map[String, RelationMapping]
  entity_order : Array[String]
  relation_order : Array[String]
  views : Map[String, ViewMapping]
  view_order : Array[String]
  views_by_trigger_entity : Map[String, Array[String]]
  views_by_trigger_relation : Map[String, Array[String]]
}

///|
fn sql_types_and_kind_for_property(
  prop : @core.Property,
) -> (String, String, ColumnLogicalKind) {
  match prop.kind {
    @core.PropertyKind::Scalar(@core.ScalarType::String) =>
      ("TEXT", "TEXT", ColumnLogicalKind::Text)
    @core.PropertyKind::Scalar(@core.ScalarType::Id) =>
      ("TEXT", "TEXT", ColumnLogicalKind::Text)
    @core.PropertyKind::Scalar(@core.ScalarType::Int) =>
      ("INTEGER", "BIGINT", ColumnLogicalKind::Int)
    @core.PropertyKind::Scalar(@core.ScalarType::Timestamp) =>
      ("INTEGER", "BIGINT", ColumnLogicalKind::Int)
    @core.PropertyKind::Scalar(@core.ScalarType::Float) =>
      ("REAL", "DOUBLE PRECISION", ColumnLogicalKind::Float)
    @core.PropertyKind::Scalar(@core.ScalarType::Boolean) =>
      ("INTEGER", "BOOLEAN", ColumnLogicalKind::Bool)
    @core.PropertyKind::Scalar(@core.ScalarType::Json) =>
      ("TEXT", "JSONB", ColumnLogicalKind::Json)
    @core.PropertyKind::Scalar(@core.ScalarType::Bytes) =>
      ("BLOB", "BYTEA", ColumnLogicalKind::Bytes)
    @core.PropertyKind::JsonObject => ("TEXT", "JSONB", ColumnLogicalKind::Json)
    @core.PropertyKind::Custom(desc) =>
      (
        desc.sqlite_type,
        desc.postgres_type,
        ColumnLogicalKind::Custom(desc.name),
      )
  }
}

///|
fn default_sql_value_for_property(
  prop : @core.Property,
  logical_kind : ColumnLogicalKind,
) -> @driver.SqlValue? {
  match prop.default_value {
    Some(@core.DefaultValueSpec::Literal(j)) =>
      match j {
        Null => Some(@driver.SqlValue::Null)
        True => Some(@driver.SqlValue::Bool(true))
        False => Some(@driver.SqlValue::Bool(false))
        String(s) => Some(@driver.SqlValue::Text(s))
        Number(n, ..) =>
          match logical_kind {
            ColumnLogicalKind::Int => Some(@driver.SqlValue::Int(n.to_int64()))
            _ => Some(@driver.SqlValue::Float(n))
          }
        _ => Some(@driver.SqlValue::Text(j.stringify()))
      }
    _ => None
  }
}

///|
fn build_property_column(prop : @core.Property) -> ColumnMapping {
  let (sqlite_type, postgres_type, logical_kind) = sql_types_and_kind_for_property(
    prop,
  )
  {
    property_name: prop.name,
    column_name: prop.name,
    sqlite_type,
    postgres_type,
    logical_kind,
    nullable: prop.nullable || prop.is_derived(),
    is_primary_key: false,
    is_foreign_key: false,
    references_table: None,
    default_value: default_sql_value_for_property(prop, logical_kind),
  }
}

///|
fn build_id_column() -> ColumnMapping {
  {
    property_name: "id",
    column_name: "id",
    sqlite_type: "TEXT",
    postgres_type: "TEXT",
    logical_kind: ColumnLogicalKind::Text,
    nullable: false,
    is_primary_key: true,
    is_foreign_key: false,
    references_table: None,
    default_value: None,
  }
}

///|
fn build_entity_mapping(entity : @core.Entity) -> EntityMapping {
  let columns : Array[ColumnMapping] = []
  let col_map : Map[String, ColumnMapping] = Map([])
  let identity_prop_set : Map[String, Bool] = Map([])
  match entity.identity {
    Some(id_spec) =>
      for pname in id_spec.properties {
        identity_prop_set.set(pname, true)
      }
    None => ()
  }
  let id_col = build_id_column()
  columns.push(id_col)
  col_map.set("id", id_col)
  for prop in entity.properties {
    if prop.name == "id" {
      continue
    }
    let raw_col = build_property_column(prop)
    let col = if identity_prop_set.contains(prop.name) {
      { ..raw_col, nullable: false, }
    } else {
      raw_col
    }
    columns.push(col)
    col_map.set(prop.name, col)
  }
  let managed_constraints : Array[ManagedConstraintSpec] = []
  for c in entity.constraints {
    if c.properties.length() > 0 {
      let col_names : Array[String] = []
      let mut all_present = true
      for pname in c.properties {
        match col_map.get(pname) {
          Some(col) => col_names.push(col.column_name)
          None => all_present = false
        }
      }
      if all_present {
        let kind = match c.where_clause {
          Some(_) => ManagedConstraintKind::PartialUnique
          None => ManagedConstraintKind::Unique
        }
        managed_constraints.push({
          kind,
          object_type: ManagedConstraintObjectType::Index,
          record_name: entity.name,
          table_name: entity.name,
          constraint_name: c.name,
          physical_name: managed_unique_index_name(
            entity.name,
            c.name,
            col_names,
          ),
          properties: c.properties.copy(),
          columns: col_names,
          where_clause: c.where_clause,
          violation_code: c.violation_code,
        })
      }
    }
  }
  for nn in entity.non_null_constraints {
    match col_map.get(nn.property) {
      Some(col) =>
        managed_constraints.push({
          kind: ManagedConstraintKind::NonNull,
          object_type: ManagedConstraintObjectType::Check,
          record_name: entity.name,
          table_name: entity.name,
          constraint_name: nn.name,
          physical_name: managed_non_null_check_name(
            entity.name,
            nn.name,
            col.column_name,
          ),
          properties: [nn.property],
          columns: [col.column_name],
          where_clause: None,
          violation_code: nn.violation_code,
        })
      None => ()
    }
  }
  let identity : IdentityMapping? = match entity.identity {
    Some(id_spec) => {
      let id_cols : Array[String] = []
      let mut all_present = id_spec.properties.length() > 0
      for pname in id_spec.properties {
        match col_map.get(pname) {
          Some(col) => id_cols.push(col.column_name)
          None => all_present = false
        }
      }
      if all_present {
        let index_name = managed_identity_index_name(
          entity.name,
          id_spec.properties,
        )
        managed_constraints.push({
          kind: ManagedConstraintKind::EntityIdentity,
          object_type: ManagedConstraintObjectType::Index,
          record_name: entity.name,
          table_name: entity.name,
          constraint_name: id_spec.name,
          physical_name: index_name,
          properties: id_spec.properties.copy(),
          columns: id_cols.copy(),
          where_clause: None,
          violation_code: None,
        })
        Some({
          name: id_spec.name,
          properties: id_spec.properties.copy(),
          columns: id_cols,
          index_name,
        })
      } else {
        None
      }
    }
    None => None
  }
  {
    entity_name: entity.name,
    table_name: entity.name,
    columns,
    column_by_property: col_map,
    relation_endpoints: Map([]),
    unique_indexes: [],
    fk_indexes: [],
    identity,
    managed_constraints,
  }
}

///|
fn build_default_interaction_event_mapping() -> EntityMapping {
  let columns : Array[ColumnMapping] = [
    build_id_column(),
    {
      property_name: "interaction_name",
      column_name: "interaction_name",
      sqlite_type: "TEXT",
      postgres_type: "TEXT",
      logical_kind: ColumnLogicalKind::Text,
      nullable: false,
      is_primary_key: false,
      is_foreign_key: false,
      references_table: None,
      default_value: None,
    },
    {
      property_name: "user_id",
      column_name: "user_id",
      sqlite_type: "TEXT",
      postgres_type: "TEXT",
      logical_kind: ColumnLogicalKind::Text,
      nullable: true,
      is_primary_key: false,
      is_foreign_key: false,
      references_table: None,
      default_value: None,
    },
    {
      property_name: "payload_json",
      column_name: "payload_json",
      sqlite_type: "TEXT",
      postgres_type: "TEXT",
      logical_kind: ColumnLogicalKind::Text,
      nullable: true,
      is_primary_key: false,
      is_foreign_key: false,
      references_table: None,
      default_value: None,
    },
    {
      property_name: "created_at",
      column_name: "created_at",
      sqlite_type: "INTEGER",
      postgres_type: "BIGINT",
      logical_kind: ColumnLogicalKind::Int,
      nullable: false,
      is_primary_key: false,
      is_foreign_key: false,
      references_table: None,
      default_value: None,
    },
  ]
  let col_map : Map[String, ColumnMapping] = Map([])
  for c in columns {
    col_map.set(c.property_name, c)
  }
  {
    entity_name: @core.interaction_event_entity_name,
    table_name: @core.interaction_event_entity_name,
    columns,
    column_by_property: col_map,
    relation_endpoints: Map([]),
    unique_indexes: [],
    fk_indexes: [],
    identity: None,
    managed_constraints: [],
  }
}

///|
fn build_join_table_columns(
  rel : @core.Relation,
  source_table : String,
  target_table : String,
) -> (Array[ColumnMapping], Map[String, ColumnMapping]) {
  let columns : Array[ColumnMapping] = []
  let col_map : Map[String, ColumnMapping] = Map([])
  let id_col = build_id_column()
  let src_col : ColumnMapping = {
    property_name: "source_id",
    column_name: "source_id",
    sqlite_type: "TEXT",
    postgres_type: "TEXT",
    logical_kind: ColumnLogicalKind::Text,
    nullable: false,
    is_primary_key: false,
    is_foreign_key: true,
    references_table: Some(source_table),
    default_value: None,
  }
  let tgt_col : ColumnMapping = {
    property_name: "target_id",
    column_name: "target_id",
    sqlite_type: "TEXT",
    postgres_type: "TEXT",
    logical_kind: ColumnLogicalKind::Text,
    nullable: false,
    is_primary_key: false,
    is_foreign_key: true,
    references_table: Some(target_table),
    default_value: None,
  }
  columns.push(id_col)
  col_map.set("id", id_col)
  columns.push(src_col)
  col_map.set("source_id", src_col)
  columns.push(tgt_col)
  col_map.set("target_id", tgt_col)
  for prop in rel.properties {
    if prop.name == "id" || prop.name == "source_id" || prop.name == "target_id" {
      continue
    }
    let col = build_property_column(prop)
    columns.push(col)
    col_map.set(prop.name, col)
  }
  (columns, col_map)
}

///|
fn json_to_sql_value_for_view(val : Json) -> @driver.SqlValue {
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
/// Compiles a declarative `@core.BoolExp` into a parameterized storage `MatchExp`
/// preserving full three-valued SQL semantics and multi-hop dotted paths.
pub fn bool_exp_to_match_exp(exp : @core.BoolExp) -> MatchExp {
  match exp {
    @core.BoolExp::True => MatchExp::All
    @core.BoolExp::False => MatchExp::Not(MatchExp::All)
    @core.BoolExp::And(l, r) =>
      MatchExp::And(bool_exp_to_match_exp(l), bool_exp_to_match_exp(r))
    @core.BoolExp::Or(l, r) =>
      MatchExp::Or(bool_exp_to_match_exp(l), bool_exp_to_match_exp(r))
    @core.BoolExp::Not(inner) => MatchExp::Not(bool_exp_to_match_exp(inner))
    @core.BoolExp::Atom(atom) =>
      match atom.op {
        @core.MatchOp::Eq(j) =>
          MatchExp::Eq(atom.key, json_to_sql_value_for_view(j))
        @core.MatchOp::Ne(j) =>
          MatchExp::Ne(atom.key, json_to_sql_value_for_view(j))
        @core.MatchOp::Gt(j) =>
          MatchExp::Gt(atom.key, json_to_sql_value_for_view(j))
        @core.MatchOp::Gte(j) =>
          MatchExp::Gte(atom.key, json_to_sql_value_for_view(j))
        @core.MatchOp::Lt(j) =>
          MatchExp::Lt(atom.key, json_to_sql_value_for_view(j))
        @core.MatchOp::Lte(j) =>
          MatchExp::Lte(atom.key, json_to_sql_value_for_view(j))
        @core.MatchOp::In(items) =>
          MatchExp::In(atom.key, items.map(json_to_sql_value_for_view))
        @core.MatchOp::NotIn(items) =>
          MatchExp::NotIn(atom.key, items.map(json_to_sql_value_for_view))
        @core.MatchOp::IsNull => MatchExp::IsNull(atom.key)
        @core.MatchOp::IsNotNull => MatchExp::IsNotNull(atom.key)
        @core.MatchOp::Contains(s) => MatchExp::Contains(atom.key, s)
        @core.MatchOp::StartsWith(s) => MatchExp::StartsWith(atom.key, s)
        @core.MatchOp::EndsWith(s) => MatchExp::EndsWith(atom.key, s)
      }
  }
}

///|
fn push_unique_string(arr : Array[String], val : String) -> Unit {
  if val.length() > 0 && !arr.contains(val) {
    arr.push(val)
  }
}

///|
fn push_unique_prop_pair(
  arr : Array[(String, String)],
  entity_name : String,
  prop_name : String,
) -> Unit {
  let pair = (entity_name, prop_name)
  if !arr.contains(pair) {
    arr.push(pair)
  }
}

///|
fn register_view_trigger(
  table : Map[String, Array[String]],
  trigger_key : String,
  view_name : String,
) -> Unit {
  match table.get(trigger_key) {
    Some(list) => push_unique_string(list, view_name)
    None => table.set(trigger_key, [view_name])
  }
}

///|
fn add_view_dep_path(
  dep_paths : Array[ViewDepPath],
  entity_name : String,
  path : Array[String],
  attribute : String,
) -> Unit {
  for dp in dep_paths {
    if dp.entity_name == entity_name && dp.path == path {
      push_unique_string(dp.attributes, attribute)
      return
    }
  }
  dep_paths.push({
    entity_name,
    path: path.copy(),
    attributes: if attribute.length() > 0 {
      [attribute]
    } else {
      []
    },
  })
}

///|
fn split_dotted_key(path : String) -> Array[String] {
  let parts : Array[String] = []
  for seg in path.split(".") {
    let s = seg.to_owned()
    if s.length() > 0 {
      parts.push(s)
    }
  }
  parts
}

///|
fn collect_match_exp_keys(
  exp : MatchExp,
  prefix : String,
  out : Array[String],
) -> Unit {
  let qualify = fn(k : String) -> String {
    if prefix.length() == 0 {
      k
    } else {
      prefix + "." + k
    }
  }
  match exp {
    MatchExp::All => ()
    MatchExp::Eq(k, _)
    | MatchExp::Ne(k, _)
    | MatchExp::Gt(k, _)
    | MatchExp::Gte(k, _)
    | MatchExp::Lt(k, _)
    | MatchExp::Lte(k, _)
    | MatchExp::IsNull(k)
    | MatchExp::IsNotNull(k)
    | MatchExp::In(k, _)
    | MatchExp::NotIn(k, _)
    | MatchExp::Like(k, _)
    | MatchExp::NotLike(k, _)
    | MatchExp::Contains(k, _)
    | MatchExp::StartsWith(k, _)
    | MatchExp::EndsWith(k, _)
    | MatchExp::Between(k, _, _)
    | MatchExp::CustomOp(k, _, _) => push_unique_string(out, qualify(k))
    MatchExp::FieldRef(l, _, r) => {
      push_unique_string(out, qualify(l))
      push_unique_string(out, qualify(r))
    }
    MatchExp::RelationMatch(rel_prop, inner) => {
      let next_prefix = qualify(rel_prop)
      push_unique_string(out, next_prefix + ".id")
      collect_match_exp_keys(inner, next_prefix, out)
    }
    MatchExp::RelationLinkMatch(rel_prop, link_m, target_m) => {
      let next_prefix = qualify(rel_prop)
      push_unique_string(out, next_prefix + ".id")
      collect_match_exp_keys(link_m, prefix, out)
      collect_match_exp_keys(target_m, next_prefix, out)
    }
    MatchExp::And(l, r) | MatchExp::Or(l, r) => {
      collect_match_exp_keys(l, prefix, out)
      collect_match_exp_keys(r, prefix, out)
    }
    MatchExp::Not(inner) => collect_match_exp_keys(inner, prefix, out)
  }
}

///|
fn extract_entity_path_deps(
  start_entity : String,
  initial_prefix : Array[String],
  key_path : String,
  entities : Map[String, EntityMapping],
  relations : Map[String, RelationMapping],
  views : Map[String, ViewMapping],
  entity_base_of : Map[String, String],
  rel_base_of : Map[String, String],
  view_name : String,
  dep_paths : Array[ViewDepPath],
  dep_entities : Array[String],
  dep_relations : Array[String],
  dep_properties : Array[(String, String)],
  views_by_trigger_entity : Map[String, Array[String]],
  views_by_trigger_relation : Map[String, Array[String]],
) -> Unit {
  let segs = split_dotted_key(key_path)
  if segs.length() == 0 {
    return
  }
  let resolved_start = entity_base_of.get(start_entity).unwrap_or(start_entity)
  if segs.length() == 1 {
    add_view_dep_path(dep_paths, resolved_start, initial_prefix, segs[0])
    push_unique_string(dep_entities, resolved_start)
    push_unique_prop_pair(dep_properties, resolved_start, segs[0])
    register_view_trigger(views_by_trigger_entity, resolved_start, view_name)
    return
  }
  let mut cur_entity = resolved_start
  let prefix = initial_prefix.copy()
  for i = 0; i < segs.length() - 1; i = i + 1 {
    let seg = segs[i]
    add_view_dep_path(dep_paths, cur_entity, prefix, seg)
    push_unique_string(dep_entities, cur_entity)
    push_unique_prop_pair(dep_properties, cur_entity, seg)
    register_view_trigger(views_by_trigger_entity, cur_entity, view_name)
    match entities.get(cur_entity) {
      Some(em) =>
        match em.relation_endpoints.get(seg) {
          Some(ep) => {
            let phys_rel_name = rel_base_of
              .get(ep.relation_name)
              .unwrap_or(ep.relation_name)
            let phys_seg = match relations.get(phys_rel_name) {
              Some(rm) =>
                match ep.direction {
                  RelationDirection::SourceToTarget => rm.source_property
                  RelationDirection::TargetToSource => rm.target_property
                }
              None => seg
            }
            if phys_seg != seg {
              add_view_dep_path(dep_paths, cur_entity, prefix, phys_seg)
              push_unique_prop_pair(dep_properties, cur_entity, phys_seg)
            }
            push_unique_string(dep_relations, phys_rel_name)
            register_view_trigger(
              views_by_trigger_relation, phys_rel_name, view_name,
            )
            match relations.get(phys_rel_name) {
              Some(rm) =>
                match rm.layout {
                  RelationLayout::InlineForeignKey(
                    host_entity~,
                    fk_property~,
                    ..
                  ) => {
                    push_unique_string(dep_entities, host_entity)
                    push_unique_prop_pair(
                      dep_properties, host_entity, fk_property,
                    )
                    register_view_trigger(
                      views_by_trigger_entity, host_entity, view_name,
                    )
                  }
                  RelationLayout::JoinTable(..) => ()
                }
              None => ()
            }
            let next_prefix = prefix.copy()
            next_prefix.push(phys_seg)
            // If this hop traverses a FilteredRelation, inherit both its transitive deps and composed dep_paths
            match views.get(ep.relation_name) {
              Some(fr_view) => {
                for de in fr_view.dep_entities {
                  push_unique_string(dep_entities, de)
                  register_view_trigger(views_by_trigger_entity, de, view_name)
                }
                for dr in fr_view.dep_relations {
                  push_unique_string(dep_relations, dr)
                  register_view_trigger(
                    views_by_trigger_relation, dr, view_name,
                  )
                }
                for dp in fr_view.dep_properties {
                  push_unique_prop_pair(dep_properties, dp.0, dp.1)
                }
                let is_sym_self = fr_view.is_symmetric &&
                  fr_view.source_entity == fr_view.target_entity
                let (near_side, far_side) = match ep.direction {
                  RelationDirection::SourceToTarget => ("source", "target")
                  RelationDirection::TargetToSource => ("target", "source")
                }
                for sub_dp in fr_view.dep_paths {
                  if sub_dp.path.length() > 0 {
                    let head = sub_dp.path[0]
                    if is_sym_self && (head == "source" || head == "target") {
                      let composed_near = prefix.copy()
                      let composed_far = next_prefix.copy()
                      for k = 1; k < sub_dp.path.length(); k = k + 1 {
                        composed_near.push(sub_dp.path[k])
                        composed_far.push(sub_dp.path[k])
                      }
                      for attr in sub_dp.attributes {
                        add_view_dep_path(
                          dep_paths,
                          sub_dp.entity_name,
                          composed_near,
                          attr,
                        )
                        add_view_dep_path(
                          dep_paths,
                          sub_dp.entity_name,
                          composed_far,
                          attr,
                        )
                      }
                    } else if head == far_side {
                      let composed = next_prefix.copy()
                      for k = 1; k < sub_dp.path.length(); k = k + 1 {
                        composed.push(sub_dp.path[k])
                      }
                      for attr in sub_dp.attributes {
                        add_view_dep_path(
                          dep_paths,
                          sub_dp.entity_name,
                          composed,
                          attr,
                        )
                      }
                    } else if head == near_side {
                      let composed = prefix.copy()
                      for k = 1; k < sub_dp.path.length(); k = k + 1 {
                        composed.push(sub_dp.path[k])
                      }
                      for attr in sub_dp.attributes {
                        add_view_dep_path(
                          dep_paths,
                          sub_dp.entity_name,
                          composed,
                          attr,
                        )
                      }
                    }
                  }
                }
              }
              None => ()
            }
            let next_entity = entity_base_of
              .get(ep.target_entity)
              .unwrap_or(ep.target_entity)
            prefix.push(phys_seg)
            cur_entity = next_entity
            push_unique_string(dep_entities, cur_entity)
            register_view_trigger(
              views_by_trigger_entity, cur_entity, view_name,
            )
            // If endpoint target is a FilteredEntity, inherit both its transitive deps and composed dep_paths
            match views.get(ep.target_entity) {
              Some(fe_view) => {
                for de in fe_view.dep_entities {
                  push_unique_string(dep_entities, de)
                  register_view_trigger(views_by_trigger_entity, de, view_name)
                }
                for dr in fe_view.dep_relations {
                  push_unique_string(dep_relations, dr)
                  register_view_trigger(
                    views_by_trigger_relation, dr, view_name,
                  )
                }
                for dp in fe_view.dep_properties {
                  push_unique_prop_pair(dep_properties, dp.0, dp.1)
                }
                for sub_dp in fe_view.dep_paths {
                  let composed = prefix.copy()
                  for seg2 in sub_dp.path {
                    composed.push(seg2)
                  }
                  for attr in sub_dp.attributes {
                    add_view_dep_path(
                      dep_paths,
                      sub_dp.entity_name,
                      composed,
                      attr,
                    )
                  }
                }
              }
              None => ()
            }
          }
          None => break
        }
      None => break
    }
  }
  let leaf = segs[segs.length() - 1]
  add_view_dep_path(dep_paths, cur_entity, prefix, leaf)
  push_unique_string(dep_entities, cur_entity)
  push_unique_prop_pair(dep_properties, cur_entity, leaf)
  register_view_trigger(views_by_trigger_entity, cur_entity, view_name)
}

///|
/// Compiles a validated `@core.Schema` into an acyclic `EntityToTableMap`.
/// Maps `n:1`/`1:1`/`1:n` relations without attached properties to inline foreign key columns
/// on their host entity table, `n:n` or property-bearing relations to join tables `rel_<relationName>`,
/// and all `FilteredEntity` / `FilteredRelation` declarations into stateless `ViewMapping` descriptors.
pub fn EntityToTableMap::from_schema(schema : @core.Schema) -> EntityToTableMap {
  let entities : Map[String, EntityMapping] = Map([])
  let relations : Map[String, RelationMapping] = Map([])
  let entity_order : Array[String] = []
  let relation_order : Array[String] = []
  let views : Map[String, ViewMapping] = Map([])
  let view_order : Array[String] = []
  let views_by_trigger_entity : Map[String, Array[String]] = Map([])
  let views_by_trigger_relation : Map[String, Array[String]] = Map([])

  // 0. Index raw schema declarations and resolve transitive physical base names
  let raw_entities : Map[String, @core.Entity] = Map([])
  for e in schema.entities {
    raw_entities.set(e.name, e)
  }
  let raw_relations : Map[String, @core.Relation] = Map([])
  for r in schema.relations {
    raw_relations.set(r.name, r)
  }
  let entity_base_of : Map[String, String] = Map([])
  for e in schema.entities {
    let mut cur = e.name
    let mut hops = 0
    while hops <= schema.entities.length() {
      match raw_entities.get(cur) {
        Some(ent) =>
          match ent.filtered {
            Some(f) => {
              cur = f.base_entity
              hops = hops + 1
            }
            None => break
          }
        None => break
      }
    }
    entity_base_of.set(e.name, cur)
  }
  let rel_base_of : Map[String, String] = Map([])
  for r in schema.relations {
    let mut cur = r.name
    let mut hops = 0
    while hops <= schema.relations.length() {
      match raw_relations.get(cur) {
        Some(rel) =>
          match rel.filtered {
            Some(f) => {
              cur = f.base_relation
              hops = hops + 1
            }
            None => break
          }
        None => break
      }
    }
    rel_base_of.set(r.name, cur)
  }

  // 1. Physical entities
  for entity in schema.entities {
    if entity.filtered is Some(_) || entity.merged is Some(_) {
      continue
    }
    entities.set(entity.name, build_entity_mapping(entity))
    entity_order.push(entity.name)
  }
  if !entities.contains(@core.interaction_event_entity_name) {
    entities.set(
      @core.interaction_event_entity_name,
      build_default_interaction_event_mapping(),
    )
    entity_order.push(@core.interaction_event_entity_name)
  }

  // 2. Physical relations (resolving physical base entity tables if an endpoint is a FilteredEntity)
  for rel in schema.relations {
    if rel.filtered is Some(_) || rel.merged is Some(_) {
      continue
    }
    let phys_src = entity_base_of.get(rel.source).unwrap_or(rel.source)
    let phys_tgt = entity_base_of.get(rel.target).unwrap_or(rel.target)
    let use_join_table = rel.cardinality == @core.Cardinality::ManyToMany ||
      rel.properties.length() > 0
    let layout = if use_join_table {
      RelationLayout::JoinTable(
        table_name="rel_" + rel.name,
        source_column="source_id",
        target_column="target_id",
      )
    } else {
      match rel.cardinality {
        @core.Cardinality::ManyToOne | @core.Cardinality::OneToOne =>
          RelationLayout::InlineForeignKey(
            host_entity=phys_src,
            fk_property=rel.source_property,
            fk_column="fk_" + rel.source_property + "_id",
            target_entity=phys_tgt,
          )
        @core.Cardinality::OneToMany =>
          RelationLayout::InlineForeignKey(
            host_entity=phys_tgt,
            fk_property=rel.target_property,
            fk_column="fk_" + rel.target_property + "_id",
            target_entity=phys_src,
          )
        @core.Cardinality::ManyToMany =>
          RelationLayout::JoinTable(
            table_name="rel_" + rel.name,
            source_column="source_id",
            target_column="target_id",
          )
      }
    }

    let (rel_columns, rel_col_map) = match layout {
      RelationLayout::InlineForeignKey(
        host_entity~,
        fk_property~,
        fk_column~,
        target_entity~,
      ) => {
        match entities.get(host_entity) {
          Some(host_mapping) => {
            let ref_table = match entities.get(target_entity) {
              Some(tm) => tm.table_name
              None => target_entity
            }
            let fk_col : ColumnMapping = {
              property_name: fk_property,
              column_name: fk_column,
              sqlite_type: "TEXT",
              postgres_type: "TEXT",
              logical_kind: ColumnLogicalKind::Text,
              nullable: true,
              is_primary_key: false,
              is_foreign_key: true,
              references_table: Some(ref_table),
              default_value: None,
            }
            if !host_mapping.column_by_property.contains(fk_property) {
              host_mapping.columns.push(fk_col)
              host_mapping.column_by_property.set(fk_property, fk_col)
              if rel.cardinality == @core.Cardinality::OneToOne {
                host_mapping.unique_indexes.push(
                  (
                    "uq_" + host_mapping.table_name + "_" + fk_column,
                    [fk_column],
                  ),
                )
              } else {
                host_mapping.fk_indexes.push(
                  (
                    "idx_" + host_mapping.table_name + "_" + fk_column,
                    fk_column,
                  ),
                )
              }
            }
          }
          None => ()
        }
        ([], Map([]))
      }
      RelationLayout::JoinTable(..) => {
        let src_table = match entities.get(phys_src) {
          Some(sm) => sm.table_name
          None => phys_src
        }
        let tgt_table = match entities.get(phys_tgt) {
          Some(tm) => tm.table_name
          None => phys_tgt
        }
        build_join_table_columns(rel, src_table, tgt_table)
      }
    }

    let src_to_many = match rel.cardinality {
      @core.Cardinality::OneToMany | @core.Cardinality::ManyToMany => true
      @core.Cardinality::OneToOne | @core.Cardinality::ManyToOne => false
    }
    let tgt_to_many = match rel.cardinality {
      @core.Cardinality::ManyToOne | @core.Cardinality::ManyToMany => true
      @core.Cardinality::OneToOne | @core.Cardinality::OneToMany => false
    }

    match entities.get(phys_src) {
      Some(src_mapping) =>
        src_mapping.relation_endpoints.set(rel.source_property, {
          relation_name: rel.name,
          direction: RelationDirection::SourceToTarget,
          property_name: rel.source_property,
          target_entity: rel.target,
          is_to_many: src_to_many,
        })
      None => ()
    }
    if !(phys_src == phys_tgt && rel.source_property == rel.target_property) {
      match entities.get(phys_tgt) {
        Some(tgt_mapping) =>
          tgt_mapping.relation_endpoints.set(rel.target_property, {
            relation_name: rel.name,
            direction: RelationDirection::TargetToSource,
            property_name: rel.target_property,
            target_entity: rel.source,
            is_to_many: tgt_to_many,
          })
        None => ()
      }
    }

    let rel_managed_constraints : Array[ManagedConstraintSpec] = []
    match layout {
      RelationLayout::JoinTable(table_name~, ..) =>
        for c in rel.constraints {
          if c.properties.length() > 0 {
            let col_names : Array[String] = []
            let mut all_present = true
            for pname in c.properties {
              match rel_col_map.get(pname) {
                Some(col) => col_names.push(col.column_name)
                None => all_present = false
              }
            }
            if all_present {
              let kind = match c.where_clause {
                Some(_) => ManagedConstraintKind::PartialUnique
                None => ManagedConstraintKind::Unique
              }
              rel_managed_constraints.push({
                kind,
                object_type: ManagedConstraintObjectType::Index,
                record_name: rel.name,
                table_name,
                constraint_name: c.name,
                physical_name: managed_unique_index_name(
                  rel.name,
                  c.name,
                  col_names,
                ),
                properties: c.properties.copy(),
                columns: col_names,
                where_clause: c.where_clause,
                violation_code: c.violation_code,
              })
            }
          }
        }
      RelationLayout::InlineForeignKey(..) => ()
    }

    relations.set(rel.name, {
      relation_name: rel.name,
      source_entity: phys_src,
      source_property: rel.source_property,
      target_entity: phys_tgt,
      target_property: rel.target_property,
      cardinality: rel.cardinality,
      is_symmetric: rel.is_symmetric,
      is_target_reliance: rel.is_target_reliance,
      layout,
      columns: rel_columns,
      column_by_property: rel_col_map,
      managed_constraints: rel_managed_constraints,
    })
    relation_order.push(rel.name)
  }

  // 3. Compile FilteredRelation views in topological order (parents before children)
  let pending_frels : Array[@core.Relation] = []
  for r in schema.relations {
    if r.filtered is Some(_) {
      pending_frels.push(r)
    }
  }
  let mut progress = true
  while progress {
    progress = false
    for r in pending_frels {
      if views.contains(r.name) {
        continue
      }
      match r.filtered {
        None => ()
        Some(f) => {
          let base_ready = relations.contains(f.base_relation) ||
            views.contains(f.base_relation)
          if !base_ready {
            continue
          }
          let raw_match = bool_exp_to_match_exp(f.match_exp)
          let (resolved_base, resolved_match) = match
            views.get(f.base_relation) {
            Some(pv) =>
              (
                pv.resolved_base_name,
                MatchExp::And(pv.resolved_match_exp, raw_match),
              )
            None => (f.base_relation, raw_match)
          }
          let base_sym = match relations.get(resolved_base) {
            Some(br) => br.is_symmetric
            None => r.is_symmetric
          }
          let phys_src = entity_base_of.get(r.source).unwrap_or(r.source)
          let phys_tgt = entity_base_of.get(r.target).unwrap_or(r.target)
          let src_to_many = match r.cardinality {
            @core.Cardinality::OneToMany | @core.Cardinality::ManyToMany => true
            @core.Cardinality::OneToOne | @core.Cardinality::ManyToOne => false
          }
          let tgt_to_many = match r.cardinality {
            @core.Cardinality::ManyToOne | @core.Cardinality::ManyToMany => true
            @core.Cardinality::OneToOne | @core.Cardinality::OneToMany => false
          }
          match entities.get(phys_src) {
            Some(src_mapping) =>
              src_mapping.relation_endpoints.set(r.source_property, {
                relation_name: r.name,
                direction: RelationDirection::SourceToTarget,
                property_name: r.source_property,
                target_entity: r.target,
                is_to_many: src_to_many,
              })
            None => ()
          }
          if !(phys_src == phys_tgt && r.source_property == r.target_property) {
            match entities.get(phys_tgt) {
              Some(tgt_mapping) =>
                tgt_mapping.relation_endpoints.set(r.target_property, {
                  relation_name: r.name,
                  direction: RelationDirection::TargetToSource,
                  property_name: r.target_property,
                  target_entity: r.source,
                  is_to_many: tgt_to_many,
                })
              None => ()
            }
          }
          views.set(r.name, {
            view_name: r.name,
            kind: ViewKind::FilteredRelation,
            direct_base_name: f.base_relation,
            resolved_base_name: resolved_base,
            raw_match_exp: raw_match,
            resolved_match_exp: resolved_match,
            base_is_relation: true,
            source_entity: Some(r.source),
            target_entity: Some(r.target),
            source_property: Some(r.source_property),
            target_property: Some(r.target_property),
            cardinality: Some(r.cardinality),
            is_symmetric: base_sym,
            dep_paths: [],
            dep_entities: [],
            dep_relations: [],
            dep_properties: [],
          })
          view_order.push(r.name)
          progress = true
        }
      }
    }
  }

  // 4. Compile FilteredEntity views in topological order (parents before children)
  let pending_fents : Array[@core.Entity] = []
  for e in schema.entities {
    if e.filtered is Some(_) {
      pending_fents.push(e)
    }
  }
  progress = true
  while progress {
    progress = false
    for e in pending_fents {
      if views.contains(e.name) {
        continue
      }
      match e.filtered {
        None => ()
        Some(f) => {
          let base_ready = entities.contains(f.base_entity) ||
            views.contains(f.base_entity)
          if !base_ready {
            continue
          }
          let raw_match = bool_exp_to_match_exp(f.match_exp)
          let (resolved_base, resolved_match) = match views.get(f.base_entity) {
            Some(pv) =>
              (
                pv.resolved_base_name,
                MatchExp::And(pv.resolved_match_exp, raw_match),
              )
            None => (f.base_entity, raw_match)
          }
          views.set(e.name, {
            view_name: e.name,
            kind: ViewKind::FilteredEntity,
            direct_base_name: f.base_entity,
            resolved_base_name: resolved_base,
            raw_match_exp: raw_match,
            resolved_match_exp: resolved_match,
            base_is_relation: false,
            source_entity: None,
            target_entity: None,
            source_property: None,
            target_property: None,
            cardinality: None,
            is_symmetric: false,
            dep_paths: [],
            dep_entities: [],
            dep_relations: [],
            dep_properties: [],
          })
          view_order.push(e.name)
          progress = true
        }
      }
    }
  }

  // 5. Dependency extraction pass across all compiled views (fixed-point loop so arbitrary
  // composition order across FilteredEntity <-> FilteredRelation propagates all transitive dep_paths)
  let total_view_dep_size = fn() -> Int32 {
    let mut total = 0
    for vname in view_order {
      match views.get(vname) {
        Some(v) => {
          total = total +
            v.dep_entities.length() +
            v.dep_relations.length() +
            v.dep_properties.length()
          for dp in v.dep_paths {
            total = total + dp.attributes.length()
          }
        }
        None => ()
      }
    }
    total
  }
  let mut prev_dep_size = -1
  for _pass = 0; _pass <= view_order.length() + 1; _pass = _pass + 1 {
    let cur_size = total_view_dep_size()
    if cur_size == prev_dep_size {
      break
    }
    prev_dep_size = cur_size
    for vname in view_order {
      match views.get(vname) {
        None => ()
        Some(v) => {
          let keys : Array[String] = []
          collect_match_exp_keys(v.resolved_match_exp, "", keys)
          match v.kind {
            ViewKind::FilteredRelation => {
              push_unique_string(v.dep_relations, v.resolved_base_name)
              register_view_trigger(
                views_by_trigger_relation,
                v.resolved_base_name,
                v.view_name,
              )
              match relations.get(v.resolved_base_name) {
                Some(base_rel) => {
                  match base_rel.layout {
                    RelationLayout::InlineForeignKey(
                      host_entity~,
                      fk_property~,
                      ..
                    ) => {
                      push_unique_string(v.dep_entities, host_entity)
                      push_unique_prop_pair(
                        v.dep_properties,
                        host_entity,
                        fk_property,
                      )
                      register_view_trigger(
                        views_by_trigger_entity,
                        host_entity,
                        v.view_name,
                      )
                    }
                    RelationLayout::JoinTable(..) => ()
                  }
                  // Also inherit deps if the relation's declared source or target is a FilteredEntity
                  match v.source_entity {
                    Some(se_name) =>
                      match views.get(se_name) {
                        Some(fe_view) => {
                          for de in fe_view.dep_entities {
                            push_unique_string(v.dep_entities, de)
                            register_view_trigger(
                              views_by_trigger_entity,
                              de,
                              v.view_name,
                            )
                          }
                          for dr in fe_view.dep_relations {
                            push_unique_string(v.dep_relations, dr)
                            register_view_trigger(
                              views_by_trigger_relation,
                              dr,
                              v.view_name,
                            )
                          }
                          for dp in fe_view.dep_properties {
                            push_unique_prop_pair(v.dep_properties, dp.0, dp.1)
                          }
                          for sub_dp in fe_view.dep_paths {
                            let composed = ["source"]
                            for s in sub_dp.path {
                              composed.push(s)
                            }
                            for attr in sub_dp.attributes {
                              add_view_dep_path(
                                v.dep_paths,
                                sub_dp.entity_name,
                                composed,
                                attr,
                              )
                            }
                          }
                        }
                        None => ()
                      }
                    None => ()
                  }
                  match v.target_entity {
                    Some(te_name) =>
                      match views.get(te_name) {
                        Some(fe_view) => {
                          for de in fe_view.dep_entities {
                            push_unique_string(v.dep_entities, de)
                            register_view_trigger(
                              views_by_trigger_entity,
                              de,
                              v.view_name,
                            )
                          }
                          for dr in fe_view.dep_relations {
                            push_unique_string(v.dep_relations, dr)
                            register_view_trigger(
                              views_by_trigger_relation,
                              dr,
                              v.view_name,
                            )
                          }
                          for dp in fe_view.dep_properties {
                            push_unique_prop_pair(v.dep_properties, dp.0, dp.1)
                          }
                          for sub_dp in fe_view.dep_paths {
                            let composed = ["target"]
                            for s in sub_dp.path {
                              composed.push(s)
                            }
                            for attr in sub_dp.attributes {
                              add_view_dep_path(
                                v.dep_paths,
                                sub_dp.entity_name,
                                composed,
                                attr,
                              )
                            }
                          }
                        }
                        None => ()
                      }
                    None => ()
                  }
                  for key in keys {
                    if key.has_prefix("source.") {
                      let sub_key = key[7:].to_owned()
                      extract_entity_path_deps(
                        base_rel.source_entity,
                        ["source"],
                        sub_key,
                        entities,
                        relations,
                        views,
                        entity_base_of,
                        rel_base_of,
                        v.view_name,
                        v.dep_paths,
                        v.dep_entities,
                        v.dep_relations,
                        v.dep_properties,
                        views_by_trigger_entity,
                        views_by_trigger_relation,
                      )
                    } else if key.has_prefix("target.") {
                      let sub_key = key[7:].to_owned()
                      extract_entity_path_deps(
                        base_rel.target_entity,
                        ["target"],
                        sub_key,
                        entities,
                        relations,
                        views,
                        entity_base_of,
                        rel_base_of,
                        v.view_name,
                        v.dep_paths,
                        v.dep_entities,
                        v.dep_relations,
                        v.dep_properties,
                        views_by_trigger_entity,
                        views_by_trigger_relation,
                      )
                    } else {
                      add_view_dep_path(
                        v.dep_paths,
                        v.resolved_base_name,
                        [],
                        key,
                      )
                      push_unique_prop_pair(
                        v.dep_properties,
                        v.resolved_base_name,
                        key,
                      )
                    }
                  }
                }
                None => ()
              }
            }
            ViewKind::FilteredEntity => {
              push_unique_string(v.dep_entities, v.resolved_base_name)
              register_view_trigger(
                views_by_trigger_entity,
                v.resolved_base_name,
                v.view_name,
              )
              for key in keys {
                extract_entity_path_deps(
                  v.resolved_base_name,
                  [],
                  key,
                  entities,
                  relations,
                  views,
                  entity_base_of,
                  rel_base_of,
                  v.view_name,
                  v.dep_paths,
                  v.dep_entities,
                  v.dep_relations,
                  v.dep_properties,
                  views_by_trigger_entity,
                  views_by_trigger_relation,
                )
              }
            }
            ViewKind::MergedEntity | ViewKind::MergedRelation => ()
          }
        }
      }
    }
  }

  {
    entities,
    relations,
    entity_order,
    relation_order,
    views,
    view_order,
    views_by_trigger_entity,
    views_by_trigger_relation,
  }
}

///|
/// Returns all framework-managed constraints compiled across entities and join-table relations.
pub fn EntityToTableMap::managed_constraints(
  self : EntityToTableMap,
) -> Array[ManagedConstraintSpec] {
  let out : Array[ManagedConstraintSpec] = []
  for ename in self.entity_order {
    match self.entities.get(ename) {
      Some(em) =>
        for mc in em.managed_constraints {
          out.push(mc)
        }
      None => ()
    }
  }
  for rname in self.relation_order {
    match self.relations.get(rname) {
      Some(rm) =>
        for mc in rm.managed_constraints {
          out.push(mc)
        }
      None => ()
    }
  }
  out
}

///|
pub fn EntityToTableMap::get_entity(
  self : EntityToTableMap,
  name : String,
) -> EntityMapping? {
  self.entities.get(name)
}

///|
pub fn EntityToTableMap::get_relation(
  self : EntityToTableMap,
  name : String,
) -> RelationMapping? {
  self.relations.get(name)
}

///|
pub fn EntityToTableMap::get_view(
  self : EntityToTableMap,
  name : String,
) -> ViewMapping? {
  self.views.get(name)
}

///|
/// Returns true if `name` is a physical entity or an entity view (`FilteredEntity` / `MergedEntity`).
pub fn EntityToTableMap::is_entity_or_entity_view(
  self : EntityToTableMap,
  name : String,
) -> Bool {
  if self.entities.contains(name) {
    return true
  }
  match self.views.get(name) {
    Some(v) =>
      v.kind == ViewKind::FilteredEntity || v.kind == ViewKind::MergedEntity
    None => false
  }
}

///|
/// Returns true if `name` is a physical relation or a relation view (`FilteredRelation` / `MergedRelation`).
pub fn EntityToTableMap::is_relation_or_relation_view(
  self : EntityToTableMap,
  name : String,
) -> Bool {
  if self.relations.contains(name) {
    return true
  }
  match self.views.get(name) {
    Some(v) =>
      v.kind == ViewKind::FilteredRelation || v.kind == ViewKind::MergedRelation
    None => false
  }
}

///|
/// Resolves an entity or entity view name to its physical base entity name.
pub fn EntityToTableMap::resolve_base_entity_name(
  self : EntityToTableMap,
  name : String,
) -> String {
  match self.views.get(name) {
    Some(v) if v.kind == ViewKind::FilteredEntity => v.resolved_base_name
    _ => name
  }
}

///|
/// Resolves a relation or relation view name to its physical base relation name.
pub fn EntityToTableMap::resolve_base_relation_name(
  self : EntityToTableMap,
  name : String,
) -> String {
  match self.views.get(name) {
    Some(v) if v.kind == ViewKind::FilteredRelation => v.resolved_base_name
    _ => name
  }
}

///|
/// Returns `(dep_entities, dep_relations, dep_properties)` for a compiled view,
/// or `None` if `view_name` is not a view. Used by `runtime` to construct schema-aware
/// topological computation dependency edges across views.
pub fn EntityToTableMap::view_transitive_dependencies(
  self : EntityToTableMap,
  view_name : String,
) -> (Array[String], Array[String], Array[(String, String)])? {
  match self.views.get(view_name) {
    Some(v) =>
      Some(
        (v.dep_entities.copy(), v.dep_relations.copy(), v.dep_properties.copy()),
      )
    None => None
  }
}

///|
pub fn EntityToTableMap::get_relation_endpoint(
  self : EntityToTableMap,
  entity_name : String,
  property_name : String,
) -> RelationEndpoint? {
  let base_name = self.resolve_base_entity_name(entity_name)
  match self.entities.get(base_name) {
    Some(m) => m.relation_endpoints.get(property_name)
    None => None
  }
}
