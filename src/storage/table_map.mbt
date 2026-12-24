///|
/// Logical scalar kind used for consistent cross-dialect value normalization and decoding.
#derive(Eq, Debug)
pub(all) enum ColumnLogicalKind {
  Text
  Int
  Float
  Decimal(precision~ : Int32, scale~ : Int32)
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
/// Framework-managed Single Table Inheritance (STI) discriminator column name
/// for `MergedEntity` and `MergedRelation` physical tables.
pub let merged_type_column_name : String = "__type"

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
  indexes : Array[ManagedIndexSpec]
  has_discriminator : Bool
  is_synthetic_base : Bool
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
  indexes : Array[ManagedIndexSpec]
  has_discriminator : Bool
  is_synthetic_base : Bool
  reliance_input_types : Array[String]
}

///|
/// Acyclic per-concrete-input metadata for an entity or relation participating in a
/// Single Table Inheritance `MergedEntity` / `MergedRelation` physical table.
#derive(Eq, Debug)
pub(all) struct MergedInputMapping {
  input_name : String
  physical_base_name : String
  discriminator_value : String
  is_relation : Bool
  writable_properties : Array[String]
  writable_relations : Array[String]
  required_properties : Array[String]
  default_values : Map[String, @driver.SqlValue]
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
pub fn ViewMapping::is_entity_view(self : ViewMapping) -> Bool {
  self.kind == ViewKind::FilteredEntity || self.kind == ViewKind::MergedEntity
}

///|
pub fn ViewMapping::is_relation_view(self : ViewMapping) -> Bool {
  self.kind == ViewKind::FilteredRelation ||
  self.kind == ViewKind::MergedRelation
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
  abstract_entities : Map[String, Bool]
  abstract_relations : Map[String, Bool]
  merged_entity_inputs : Map[String, MergedInputMapping]
  merged_relation_inputs : Map[String, MergedInputMapping]
  merged_entity_members : Map[String, Array[String]]
  merged_relation_members : Map[String, Array[String]]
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
    @core.PropertyKind::Scalar(@core.ScalarType::Decimal(precision~, scale~)) => {
      let pg_ty = "NUMERIC(\{precision}, \{scale})"
      ("INTEGER", pg_ty, ColumnLogicalKind::Decimal(precision~, scale~))
    }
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
        String(s) =>
          match logical_kind {
            ColumnLogicalKind::Decimal(scale~, ..) => {
              let parsed = @core.DecimalValue::from_string(s) catch {
                _ => return Some(@driver.SqlValue::Text(s))
              }
              let rescaled = parsed.normalize().rescale(scale) catch {
                  _ => parsed
                }
              Some(@driver.SqlValue::Decimal(rescaled))
            }
            _ => Some(@driver.SqlValue::Text(s))
          }
        Number(n, ..) =>
          match logical_kind {
            ColumnLogicalKind::Int => Some(@driver.SqlValue::Int(n.to_int64()))
            ColumnLogicalKind::Decimal(scale~, ..) => {
              let parsed = @core.DecimalValue::from_string(n.to_string()) catch {
                _ => return Some(@driver.SqlValue::Float(n))
              }
              let rescaled = parsed.normalize().rescale(scale) catch {
                  _ => parsed
                }
              Some(@driver.SqlValue::Decimal(rescaled))
            }
            _ => Some(@driver.SqlValue::Float(n))
          }
        _ => Some(@driver.SqlValue::Text(j.stringify()))
      }
    _ => None
  }
}

///|
fn build_property_column(
  prop : @core.Property,
  is_derived~ : Bool = false,
) -> ColumnMapping {
  let (sqlite_type, postgres_type, logical_kind) = sql_types_and_kind_for_property(
    prop,
  )
  {
    property_name: prop.name,
    column_name: readable_physical_identifier("", prop.name),
    sqlite_type,
    postgres_type,
    logical_kind,
    nullable: prop.nullable || is_derived,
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
fn build_discriminator_column() -> ColumnMapping {
  {
    property_name: merged_type_column_name,
    column_name: merged_type_column_name,
    sqlite_type: "TEXT",
    postgres_type: "TEXT",
    logical_kind: ColumnLogicalKind::Text,
    nullable: false,
    is_primary_key: false,
    is_foreign_key: false,
    references_table: None,
    default_value: None,
  }
}

///|
fn build_entity_mapping(
  entity : @core.Entity,
  derived_field_set : Map[String, Bool],
) -> EntityMapping {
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
    let raw_col = build_property_column(
      prop,
      is_derived=derived_field_set.contains(entity.name + "." + prop.name),
    )
    let col = if identity_prop_set.contains(prop.name) {
      { ..raw_col, nullable: false, }
    } else {
      raw_col
    }
    columns.push(col)
    col_map.set(prop.name, col)
  }
  let table_name = readable_physical_identifier("", entity.name)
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
          table_name,
          constraint_name: c.name,
          physical_name: managed_unique_index_name(
            entity.name,
            c.name,
            col_names,
          ),
          properties: c.properties.copy(),
          columns: col_names,
          where_clause: c.where_clause,
          check_expr: None,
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
          table_name,
          constraint_name: nn.name,
          physical_name: managed_non_null_check_name(
            entity.name,
            nn.name,
            col.column_name,
          ),
          properties: [nn.property],
          columns: [col.column_name],
          where_clause: None,
          check_expr: None,
          violation_code: nn.violation_code,
        })
      None => ()
    }
  }
  for chk in entity.check_constraints {
    let ref_props = chk.expr.referenced_columns()
    let col_names : Array[String] = []
    let mut all_present = true
    for pname in ref_props {
      match col_map.get(pname) {
        Some(col) => col_names.push(col.column_name)
        None => all_present = false
      }
    }
    if all_present {
      managed_constraints.push({
        kind: ManagedConstraintKind::Check,
        object_type: ManagedConstraintObjectType::Check,
        record_name: entity.name,
        table_name,
        constraint_name: chk.name,
        physical_name: managed_check_constraint_name(entity.name, chk.name),
        properties: ref_props,
        columns: col_names,
        where_clause: None,
        check_expr: Some(chk.expr),
        violation_code: chk.violation_code,
      })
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
          table_name,
          constraint_name: id_spec.name,
          physical_name: index_name,
          properties: id_spec.properties.copy(),
          columns: id_cols.copy(),
          where_clause: None,
          check_expr: None,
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
    table_name,
    columns,
    column_by_property: col_map,
    relation_endpoints: Map([]),
    unique_indexes: [],
    fk_indexes: [],
    identity,
    managed_constraints,
    indexes: [],
    has_discriminator: false,
    is_synthetic_base: false,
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
    {
      property_name: "result_ids_json",
      column_name: "result_ids_json",
      sqlite_type: "TEXT",
      postgres_type: "TEXT",
      logical_kind: ColumnLogicalKind::Text,
      nullable: true,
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
    indexes: [],
    has_discriminator: false,
    is_synthetic_base: false,
  }
}

///|
fn build_join_table_columns(
  rel : @core.Relation,
  source_table : String,
  target_table : String,
  derived_field_set : Map[String, Bool],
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
    let col = build_property_column(
      prop,
      is_derived=derived_field_set.contains(rel.name + "." + prop.name),
    )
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
/// preserving full three-valued SQL semantics and multi-hop dotted paths. The two share nothing
/// that can be changed in place.
pub fn bool_exp_to_match_exp(exp : @core.BoolExp) -> MatchExp {
  match exp {
    @core.BoolExp::True => MatchExp::All
    @core.BoolExp::False => MatchExp::Not(MatchExp::All)
    @core.BoolExp::And(l, r) =>
      MatchExp::And(bool_exp_to_match_exp(l), bool_exp_to_match_exp(r))
    @core.BoolExp::Or(l, r) =>
      MatchExp::Or(bool_exp_to_match_exp(l), bool_exp_to_match_exp(r))
    @core.BoolExp::Not(inner) => MatchExp::Not(bool_exp_to_match_exp(inner))
    @core.BoolExp::FieldRef(lhs~, op~, rhs~) =>
      MatchExp::FieldRef(
        lhs,
        match op {
          @core.ScalarCompareOp::Eq => FieldRefOp::Eq
          @core.ScalarCompareOp::Ne => FieldRefOp::Ne
          @core.ScalarCompareOp::Gt => FieldRefOp::Gt
          @core.ScalarCompareOp::Gte => FieldRefOp::Gte
          @core.ScalarCompareOp::Lt => FieldRefOp::Lt
          @core.ScalarCompareOp::Lte => FieldRefOp::Lte
        },
        rhs,
      )
    @core.BoolExp::HierarchyMatch(
      parent_key~,
      root_id~,
      direction~,
      include_self~,
      max_depth~,
    ) =>
      MatchExp::HierarchyMatch(
        parent_key~,
        root_id=json_to_sql_value_for_view(root_id),
        direction~,
        include_self~,
        max_depth~,
      )
    @core.BoolExp::Exists(target_entity~, join_pairs~, filter~) =>
      MatchExp::Exists(
        target_entity~,
        join_pairs=join_pairs.copy(),
        filter=bool_exp_to_match_exp(filter),
      )
    @core.BoolExp::NotExists(target_entity~, join_pairs~, filter~) =>
      MatchExp::NotExists(
        target_entity~,
        join_pairs=join_pairs.copy(),
        filter=bool_exp_to_match_exp(filter),
      )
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
    | MatchExp::HierarchyMatch(parent_key=k, ..)
    | MatchExp::CustomOp(k, _, _) => push_unique_string(out, qualify(k))
    MatchExp::FieldRef(l, _, r) => {
      push_unique_string(out, qualify(l))
      push_unique_string(out, qualify(r))
    }
    MatchExp::Exists(join_pairs~, ..) | MatchExp::NotExists(join_pairs~, ..) =>
      for pair in join_pairs {
        push_unique_string(out, qualify(pair.host_property))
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
priv struct CompiledMergedGroup {
  has_filtered_input : Bool
  member_condition : MatchExp
  concrete_roots : Array[String]
  filtered_inputs : Array[(String, String, MatchExp)]
  merged_descendants : Array[String]
}

///|
fn unwrap_entity_filter_chain(
  name : String,
  raw_entities : Map[String, @core.Entity],
) -> (String, MatchExp?) {
  let preds : Array[MatchExp] = []
  let mut cur = name
  let mut hops = 0
  let max_hops = raw_entities.length() + 1
  while hops <= max_hops {
    match raw_entities.get(cur) {
      Some(ent) =>
        match ent.filtered {
          Some(f) => {
            preds.push(bool_exp_to_match_exp(f.match_exp))
            cur = f.base_entity
            hops = hops + 1
          }
          None => break
        }
      None => break
    }
  }
  if preds.length() == 0 {
    (cur, None)
  } else {
    let mut acc = preds[preds.length() - 1]
    for i = preds.length() - 2; i >= 0; i = i - 1 {
      acc = MatchExp::And(acc, preds[i])
    }
    (cur, Some(acc))
  }
}

///|
fn unwrap_relation_filter_chain(
  name : String,
  raw_relations : Map[String, @core.Relation],
) -> (String, MatchExp?) {
  let preds : Array[MatchExp] = []
  let mut cur = name
  let mut hops = 0
  let max_hops = raw_relations.length() + 1
  while hops <= max_hops {
    match raw_relations.get(cur) {
      Some(rel) =>
        match rel.filtered {
          Some(f) => {
            preds.push(bool_exp_to_match_exp(f.match_exp))
            cur = f.base_relation
            hops = hops + 1
          }
          None => break
        }
      None => break
    }
  }
  if preds.length() == 0 {
    (cur, None)
  } else {
    let mut acc = preds[preds.length() - 1]
    for i = preds.length() - 2; i >= 0; i = i - 1 {
      acc = MatchExp::And(acc, preds[i])
    }
    (cur, Some(acc))
  }
}

///|
fn combine_match_or(items : Array[MatchExp]) -> MatchExp {
  if items.length() == 0 {
    return MatchExp::Not(MatchExp::All)
  }
  let mut acc = items[0]
  for i = 1; i < items.length(); i = i + 1 {
    acc = MatchExp::Or(acc, items[i])
  }
  acc
}

///|
/// The inputs of a merged entity whose rows are rows of `entity`, which is no
/// view: `entity` itself when it is an input, all of them below it when it is a
/// merged entity, and none when it has a table of its own.
fn merged_inputs_of(
  entity : String,
  merged_entity_inputs : Map[String, MergedInputMapping],
  merged_entity_members : Map[String, Array[String]],
) -> Array[String] {
  match merged_entity_members.get(entity) {
    Some(members) => members.copy()
    None => if merged_entity_inputs.contains(entity) { [entity] } else { [] }
  }
}

///|
fn register_input_relation_prop_for_entity(
  decl_entity : String,
  rel_prop : String,
  is_inline_fk : Bool,
  raw_entities : Map[String, @core.Entity],
  merged_entity_inputs : Map[String, MergedInputMapping],
  merged_entity_members : Map[String, Array[String]],
) -> Unit {
  let (root_name, _) = unwrap_entity_filter_chain(decl_entity, raw_entities)
  let targets = merged_inputs_of(
    root_name, merged_entity_inputs, merged_entity_members,
  )
  for t in targets {
    match merged_entity_inputs.get(t) {
      Some(inp) => {
        push_unique_string(inp.writable_relations, rel_prop)
        if is_inline_fk {
          push_unique_string(inp.writable_properties, rel_prop)
        }
      }
      None => ()
    }
  }
}

///|
/// `value` with arrays and objects of its own.
fn own_json(value : Json) -> Json {
  match value {
    Array(items) => Json::array(items.map(own_json))
    Object(fields) => {
      let own : Map[String, Json] = Map([])
      for name, field in fields {
        own.set(name, own_json(field))
      }
      Json::object(own)
    }
    Null | True | False | Number(_, ..) | String(_) => value
  }
}

///|
/// `exp` with arrays and objects of its own. Every case is written out, as in `own_scalar_expr`:
/// one that is added has to be thought of here.
fn own_bool_exp(exp : @core.BoolExp) -> @core.BoolExp {
  match exp {
    True | False | FieldRef(..) => exp
    And(l, r) => And(own_bool_exp(l), own_bool_exp(r))
    Or(l, r) => Or(own_bool_exp(l), own_bool_exp(r))
    Not(inner) => Not(own_bool_exp(inner))
    HierarchyMatch(parent_key~, root_id~, direction~, include_self~, max_depth~) =>
      HierarchyMatch(
        parent_key~,
        root_id=own_json(root_id),
        direction~,
        include_self~,
        max_depth~,
      )
    Exists(target_entity~, join_pairs~, filter~) =>
      Exists(
        target_entity~,
        join_pairs=join_pairs.copy(),
        filter=own_bool_exp(filter),
      )
    NotExists(target_entity~, join_pairs~, filter~) =>
      NotExists(
        target_entity~,
        join_pairs=join_pairs.copy(),
        filter=own_bool_exp(filter),
      )
    Atom({ key, op, }) => {
      let op : @core.MatchOp = match op {
        Eq(value) => Eq(own_json(value))
        Ne(value) => Ne(own_json(value))
        Gt(value) => Gt(own_json(value))
        Gte(value) => Gte(own_json(value))
        Lt(value) => Lt(own_json(value))
        Lte(value) => Lte(own_json(value))
        In(values) => In(values.map(own_json))
        NotIn(values) => NotIn(values.map(own_json))
        IsNull | IsNotNull | Contains(_) | StartsWith(_) | EndsWith(_) => op
      }
      Atom({ key, op, })
    }
  }
}

///|
/// `expr` with arrays of its own.
fn own_scalar_expr(expr : @core.ScalarExpr) -> @core.ScalarExpr {
  match expr {
    Column(_)
    | IntLit(_)
    | FloatLit(_)
    | DecimalLit(_)
    | StringLit(_)
    | BoolLit(_)
    | NullLit => expr
    Neg(inner) => Neg(own_scalar_expr(inner))
    Abs(inner) => Abs(own_scalar_expr(inner))
    Binary(op~, lhs~, rhs~) =>
      Binary(op~, lhs=own_scalar_expr(lhs), rhs=own_scalar_expr(rhs))
    Coalesce(items) => Coalesce(items.map(own_scalar_expr))
    Compare(op~, lhs~, rhs~) =>
      Compare(op~, lhs=own_scalar_expr(lhs), rhs=own_scalar_expr(rhs))
    And(l, r) => And(own_scalar_expr(l), own_scalar_expr(r))
    Or(l, r) => Or(own_scalar_expr(l), own_scalar_expr(r))
    Not(inner) => Not(own_scalar_expr(inner))
    IsNull(inner) => IsNull(own_scalar_expr(inner))
    IsNotNull(inner) => IsNotNull(own_scalar_expr(inner))
    If(cond~, then_expr~, else_expr~) =>
      If(
        cond=own_scalar_expr(cond),
        then_expr=own_scalar_expr(then_expr),
        else_expr=own_scalar_expr(else_expr),
      )
  }
}

///|
/// Gives the constraints and the indexes of one table conditions of their own, in place of those of
/// the schema they were compiled from.
fn own_conditions(
  managed_constraints : Array[ManagedConstraintSpec],
  indexes : Array[ManagedIndexSpec],
) -> Unit {
  for i, spec in managed_constraints {
    managed_constraints[i] = {
      ..spec,
      where_clause: spec.where_clause.map(own_bool_exp),
      check_expr: spec.check_expr.map(own_scalar_expr),
    }
  }
  for i, spec in indexes {
    indexes[i] = { ..spec, where_clause: spec.where_clause.map(own_bool_exp), }
  }
}

///|
/// Compiles a validated `@core.Schema` into an acyclic `EntityToTableMap`.
/// Maps `n:1`/`1:1`/`1:n` relations without attached properties to inline foreign key columns
/// on their host entity table, `n:n` or property-bearing relations to join tables `rel_<relationName>`,
/// `MergedEntity` / `MergedRelation` groups to Single Table Inheritance (`__type` discriminator),
/// and all `FilteredEntity` / `FilteredRelation` / `Merged*` views into stateless `ViewMapping` descriptors.
///
/// Each call makes a mapping that shares nothing that can be changed in place with `schema` or with
/// another mapping: who changes one changes that one only.
pub fn EntityToTableMap::from_schema(schema : @core.Schema) -> EntityToTableMap {
  let entities : Map[String, EntityMapping] = Map([])
  let relations : Map[String, RelationMapping] = Map([])
  let entity_order : Array[String] = []
  let relation_order : Array[String] = []
  let views : Map[String, ViewMapping] = Map([])
  let view_order : Array[String] = []
  let views_by_trigger_entity : Map[String, Array[String]] = Map([])
  let views_by_trigger_relation : Map[String, Array[String]] = Map([])
  let abstract_entities : Map[String, Bool] = Map([])
  let abstract_relations : Map[String, Bool] = Map([])
  let merged_entity_inputs : Map[String, MergedInputMapping] = Map([])
  let merged_relation_inputs : Map[String, MergedInputMapping] = Map([])
  let merged_entity_members : Map[String, Array[String]] = Map([])
  let merged_relation_members : Map[String, Array[String]] = Map([])

  // 0. Index raw schema declarations and compiled authoritative derived-field set.
  // Insert-materialized `RecordStateMachine` `state_property` and `version_property`
  // columns honor declared `nullable=false` in physical DB `CREATE TABLE` DDL while
  // all other derived columns remain physically nullable.
  let insert_materialized_rsm_set : Map[String, Bool] = Map([])
  for pair in schema.insert_materialized_rsm_fields() {
    let (rec_name, prop_name) = pair
    insert_materialized_rsm_set.set(rec_name + "." + prop_name, true)
  }
  let derived_field_set : Map[String, Bool] = Map([])
  for pair in schema.derived_fields() {
    let (rec_name, prop_name) = pair
    let key = rec_name + "." + prop_name
    if !insert_materialized_rsm_set.contains(key) {
      derived_field_set.set(key, true)
    }
  }
  let is_compiled_derived_field = fn(
    rec_name : String,
    prop_name : String,
  ) -> Bool {
    derived_field_set.contains(rec_name + "." + prop_name)
  }
  let raw_entities : Map[String, @core.Entity] = Map([])
  for e in schema.entities {
    raw_entities.set(e.name, e)
  }
  let raw_relations : Map[String, @core.Relation] = Map([])
  for r in schema.relations {
    raw_relations.set(r.name, r)
  }

  // 0a. Compile MergedEntity groups in topological order (inner merged before outer merged)
  let merged_ent_list : Array[@core.Entity] = []
  let merged_ent_has_parent : Map[String, Bool] = Map([])
  for e in schema.entities {
    if e.merged is Some(_) {
      merged_ent_list.push(e)
    }
  }
  let compiled_merged_ents : Map[String, CompiledMergedGroup] = Map([])
  let merged_ent_order : Array[String] = []
  let mut progress = true
  while progress {
    progress = false
    for e in merged_ent_list {
      if compiled_merged_ents.contains(e.name) {
        continue
      }
      match e.merged {
        None => ()
        Some(m) => {
          let mut ready = true
          for inp in m.input_entities {
            let (root_name, _) = unwrap_entity_filter_chain(inp, raw_entities)
            match raw_entities.get(root_name) {
              Some(re) if re.merged is Some(_) &&
                !compiled_merged_ents.contains(root_name) => ready = false
              _ => ()
            }
          }
          if !ready {
            continue
          }
          let mut has_filtered_input = false
          let conds : Array[MatchExp] = []
          let concrete_roots : Array[String] = []
          let filtered_inputs : Array[(String, String, MatchExp)] = []
          let merged_descendants : Array[String] = [e.name]
          for inp in m.input_entities {
            let (root_name, filter_opt) = unwrap_entity_filter_chain(
              inp, raw_entities,
            )
            match compiled_merged_ents.get(root_name) {
              Some(inner) => {
                merged_ent_has_parent.set(root_name, true)
                if inner.has_filtered_input || filter_opt is Some(_) {
                  has_filtered_input = true
                }
                for cr in inner.concrete_roots {
                  push_unique_string(concrete_roots, cr)
                }
                for fi in inner.filtered_inputs {
                  filtered_inputs.push(fi)
                }
                for md in inner.merged_descendants {
                  push_unique_string(merged_descendants, md)
                }
                let mc = match filter_opt {
                  Some(fp) => {
                    let combined = MatchExp::And(inner.member_condition, fp)
                    filtered_inputs.push((inp, root_name, combined))
                    combined
                  }
                  None => inner.member_condition
                }
                conds.push(mc)
              }
              None => {
                push_unique_string(concrete_roots, root_name)
                let type_atom = MatchExp::Eq(
                  merged_type_column_name,
                  @driver.SqlValue::Text(root_name),
                )
                match filter_opt {
                  Some(fp) => {
                    has_filtered_input = true
                    let combined = MatchExp::And(type_atom, fp)
                    filtered_inputs.push((inp, root_name, combined))
                    conds.push(combined)
                  }
                  None => conds.push(type_atom)
                }
              }
            }
          }
          compiled_merged_ents.set(e.name, {
            has_filtered_input,
            member_condition: combine_match_or(conds),
            concrete_roots,
            filtered_inputs,
            merged_descendants,
          })
          merged_ent_order.push(e.name)
          progress = true
        }
      }
    }
  }

  let entity_base_of : Map[String, String] = Map([])
  let absorbed_concrete_entities : Map[String, Bool] = Map([])

  // Build physical STI table + concrete input views + nested/filtered merged views for each top-level MergedEntity
  for top_name in merged_ent_order {
    if merged_ent_has_parent.contains(top_name) {
      continue
    }
    let grp = match compiled_merged_ents.get(top_name) {
      Some(g) => g
      None => continue
    }
    let phys_name = if grp.has_filtered_input {
      "__" + top_name + "_base"
    } else {
      top_name
    }
    let table_name = readable_physical_identifier("", top_name)

    // Collect merged columns, per-input required/defaults, and common properties
    let columns : Array[ColumnMapping] = []
    let col_map : Map[String, ColumnMapping] = Map([])
    let id_col = build_id_column()
    columns.push(id_col)
    col_map.set("id", id_col)
    let disc_col = build_discriminator_column()
    columns.push(disc_col)
    col_map.set(merged_type_column_name, disc_col)

    // Collect common_properties + merged properties across all merged entities in this group
    let group_common_props : Map[String, @core.Property] = Map([])
    let group_common_prop_order : Array[String] = []
    for mname in grp.merged_descendants {
      match raw_entities.get(mname) {
        Some(me) => {
          match me.merged {
            Some(ms) =>
              for cp in ms.common_properties {
                if !group_common_props.contains(cp.name) {
                  group_common_props.set(cp.name, cp)
                  group_common_prop_order.push(cp.name)
                }
              }
            None => ()
          }
          for p in me.properties {
            if !group_common_props.contains(p.name) {
              group_common_props.set(p.name, p)
              group_common_prop_order.push(p.name)
            }
          }
        }
        None => ()
      }
    }

    // Track property presence & non-nullability across all concrete inputs
    let prop_decl_count : Map[String, Int32] = Map([])
    let prop_non_null_count : Map[String, Int32] = Map([])
    let prop_sample : Map[String, @core.Property] = Map([])
    let prop_order : Array[String] = []
    for pname in group_common_prop_order {
      match group_common_props.get(pname) {
        Some(cp) => {
          prop_sample.set(pname, cp)
          prop_order.push(pname)
        }
        None => ()
      }
    }
    for cname in grp.concrete_roots {
      match raw_entities.get(cname) {
        Some(ce) =>
          for prop in ce.properties {
            if prop.name == "id" || prop.name == merged_type_column_name {
              continue
            }
            if !prop_sample.contains(prop.name) {
              prop_sample.set(prop.name, prop)
              prop_order.push(prop.name)
            }
            prop_decl_count.set(
              prop.name,
              prop_decl_count.get(prop.name).unwrap_or(0) + 1,
            )
            if !prop.nullable && !is_compiled_derived_field(cname, prop.name) {
              prop_non_null_count.set(
                prop.name,
                prop_non_null_count.get(prop.name).unwrap_or(0) + 1,
              )
            }
          }
        None => ()
      }
    }
    let num_concrete = grp.concrete_roots.length()
    for pname in prop_order {
      match prop_sample.get(pname) {
        Some(prop) => {
          let raw_col = build_property_column(
            prop,
            is_derived=is_compiled_derived_field(phys_name, pname) ||
              is_compiled_derived_field(top_name, pname),
          )
          let all_non_null = num_concrete > 0 &&
            prop_decl_count.get(pname).unwrap_or(0) == num_concrete &&
            prop_non_null_count.get(pname).unwrap_or(0) == num_concrete
          // Non-common or nullable sibling columns are physically nullable; defaults are dispatched per input.
          let col : ColumnMapping = {
            ..raw_col,
            nullable: !all_non_null,
            default_value: None,
          }
          columns.push(col)
          col_map.set(pname, col)
        }
        None => ()
      }
    }

    // Compile per-concrete-input UniqueConstraints as partial unique indexes scoped by `__type = cname`
    let managed_constraints : Array[ManagedConstraintSpec] = []
    for cname in grp.concrete_roots {
      match raw_entities.get(cname) {
        Some(ce) => {
          for c in ce.constraints {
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
                let type_pred = @core.BoolExp::atom(
                  merged_type_column_name,
                  @core.MatchOp::Eq(Json::string(cname)),
                )
                let combined_where = match c.where_clause {
                  Some(w) => @core.BoolExp::and_(type_pred, w)
                  None => type_pred
                }
                managed_constraints.push({
                  kind: ManagedConstraintKind::PartialUnique,
                  object_type: ManagedConstraintObjectType::Index,
                  record_name: phys_name,
                  table_name,
                  constraint_name: cname + "_" + c.name,
                  physical_name: managed_unique_index_name(
                    table_name,
                    cname + "_" + c.name,
                    col_names,
                  ),
                  properties: c.properties.copy(),
                  columns: col_names,
                  where_clause: Some(combined_where),
                  check_expr: None,
                  violation_code: c.violation_code,
                })
              }
            }
          }
          for chk in ce.check_constraints {
            let ref_props = chk.expr.referenced_columns()
            let col_names : Array[String] = []
            let mut all_present = true
            for pname in ref_props {
              match col_map.get(pname) {
                Some(col) => col_names.push(col.column_name)
                None => all_present = false
              }
            }
            if all_present {
              let scoped_expr = @core.ScalarExpr::or_(
                @core.ScalarExpr::ne(
                  @core.ScalarExpr::col(merged_type_column_name),
                  @core.ScalarExpr::str(cname),
                ),
                chk.expr,
              )
              managed_constraints.push({
                kind: ManagedConstraintKind::Check,
                object_type: ManagedConstraintObjectType::Check,
                record_name: phys_name,
                table_name,
                constraint_name: cname + "_" + chk.name,
                physical_name: managed_check_constraint_name(
                  table_name,
                  cname + "_" + chk.name,
                ),
                properties: ref_props,
                columns: col_names,
                where_clause: None,
                check_expr: Some(scoped_expr),
                violation_code: chk.violation_code,
              })
            }
          }
        }
        None => ()
      }
    }

    entities.set(phys_name, {
      entity_name: phys_name,
      table_name,
      columns,
      column_by_property: col_map,
      relation_endpoints: Map([]),
      unique_indexes: [],
      fk_indexes: [
        (
          "idx_" + table_name + "_" + merged_type_column_name,
          merged_type_column_name,
        ),
      ],
      identity: None,
      managed_constraints,
      indexes: [],
      has_discriminator: true,
      is_synthetic_base: phys_name != top_name,
    })
    entity_order.push(phys_name)
    entity_base_of.set(phys_name, phys_name)
    if phys_name != top_name {
      abstract_entities.set(phys_name, true)
    }

    // Register every concrete root entity as a merged input + STI view (`__type = cname`)
    for cname in grp.concrete_roots {
      absorbed_concrete_entities.set(cname, true)
      entity_base_of.set(cname, phys_name)
      let writable_properties : Array[String] = ["id"]
      let required_properties : Array[String] = []
      let default_values : Map[String, @driver.SqlValue] = Map([])
      match raw_entities.get(cname) {
        Some(ce) => {
          for prop in ce.properties {
            if prop.name == "id" || prop.name == merged_type_column_name {
              continue
            }
            push_unique_string(writable_properties, prop.name)
            let (_, _, lk) = sql_types_and_kind_for_property(prop)
            match default_sql_value_for_property(prop, lk) {
              Some(dv) => default_values.set(prop.name, dv)
              None =>
                if !prop.nullable &&
                  !is_compiled_derived_field(cname, prop.name) {
                  push_unique_string(required_properties, prop.name)
                }
            }
          }
          for nn in ce.non_null_constraints {
            push_unique_string(required_properties, nn.property)
          }
        }
        None => ()
      }
      for pname in group_common_prop_order {
        push_unique_string(writable_properties, pname)
        if !default_values.contains(pname) {
          match group_common_props.get(pname) {
            Some(cp) => {
              let (_, _, lk) = sql_types_and_kind_for_property(cp)
              match default_sql_value_for_property(cp, lk) {
                Some(dv) => default_values.set(pname, dv)
                None => ()
              }
            }
            None => ()
          }
        }
      }
      merged_entity_inputs.set(cname, {
        input_name: cname,
        physical_base_name: phys_name,
        discriminator_value: cname,
        is_relation: false,
        writable_properties,
        writable_relations: [],
        required_properties,
        default_values,
      })
      let type_match = MatchExp::Eq(
        merged_type_column_name,
        @driver.SqlValue::Text(cname),
      )
      views.set(cname, {
        view_name: cname,
        kind: ViewKind::FilteredEntity,
        direct_base_name: phys_name,
        resolved_base_name: phys_name,
        raw_match_exp: type_match,
        resolved_match_exp: type_match,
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
      view_order.push(cname)
    }

    // Register filtered inputs used directly inside this merge tree
    for fi in grp.filtered_inputs {
      let (fi_name, fi_base, fi_cond) = fi
      entity_base_of.set(fi_name, phys_name)
      if !views.contains(fi_name) {
        let raw_match = match raw_entities.get(fi_name) {
          Some(fe) =>
            match fe.filtered {
              Some(f) => bool_exp_to_match_exp(f.match_exp)
              None => fi_cond
            }
          None => fi_cond
        }
        views.set(fi_name, {
          view_name: fi_name,
          kind: ViewKind::FilteredEntity,
          direct_base_name: fi_base,
          resolved_base_name: phys_name,
          raw_match_exp: raw_match,
          resolved_match_exp: fi_cond,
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
        view_order.push(fi_name)
      }
    }

    // Register abstract metadata & views for all MergedEntities in this tree (including top_name)
    for mname in grp.merged_descendants {
      abstract_entities.set(mname, true)
      entity_base_of.set(mname, phys_name)
      match compiled_merged_ents.get(mname) {
        Some(mg) => {
          merged_entity_members.set(mname, mg.concrete_roots.copy())
          if mname != phys_name && !views.contains(mname) {
            views.set(mname, {
              view_name: mname,
              kind: ViewKind::MergedEntity,
              direct_base_name: phys_name,
              resolved_base_name: phys_name,
              raw_match_exp: mg.member_condition,
              resolved_match_exp: mg.member_condition,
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
            view_order.push(mname)
          }
        }
        None => ()
      }
    }
  }

  // Resolve transitive physical base names for all remaining entities (ordinary + FilteredEntity)
  for e in schema.entities {
    if entity_base_of.contains(e.name) {
      continue
    }
    let (root_name, _) = unwrap_entity_filter_chain(e.name, raw_entities)
    let phys = entity_base_of.get(root_name).unwrap_or(root_name)
    entity_base_of.set(e.name, phys)
  }

  // 1. Ordinary physical entities (excluding filtered, merged, and merged-absorbed concrete inputs)
  for entity in schema.entities {
    if entity.filtered is Some(_) ||
      entity.merged is Some(_) ||
      absorbed_concrete_entities.contains(entity.name) {
      continue
    }
    entities.set(entity.name, build_entity_mapping(entity, derived_field_set))
    entity_order.push(entity.name)
  }
  if !entities.contains(@core.interaction_event_entity_name) {
    entities.set(
      @core.interaction_event_entity_name,
      build_default_interaction_event_mapping(),
    )
    entity_order.push(@core.interaction_event_entity_name)
  } else {
    match entities.get(@core.interaction_event_entity_name) {
      Some(ev_mapping) =>
        if !ev_mapping.column_by_property.contains("result_ids_json") {
          let result_ids_col : ColumnMapping = {
            property_name: "result_ids_json",
            column_name: "result_ids_json",
            sqlite_type: "TEXT",
            postgres_type: "TEXT",
            logical_kind: ColumnLogicalKind::Text,
            nullable: true,
            is_primary_key: false,
            is_foreign_key: false,
            references_table: None,
            default_value: None,
          }
          ev_mapping.columns.push(result_ids_col)
          ev_mapping.column_by_property.set("result_ids_json", result_ids_col)
        }
      None => ()
    }
  }

  // 1b. Compile MergedRelation groups in topological order (inner merged before outer merged)
  let merged_rel_list : Array[@core.Relation] = []
  let merged_rel_has_parent : Map[String, Bool] = Map([])
  for r in schema.relations {
    if r.merged is Some(_) {
      merged_rel_list.push(r)
    }
  }
  let compiled_merged_rels : Map[String, CompiledMergedGroup] = Map([])
  let merged_rel_order : Array[String] = []
  progress = true
  while progress {
    progress = false
    for r in merged_rel_list {
      if compiled_merged_rels.contains(r.name) {
        continue
      }
      match r.merged {
        None => ()
        Some(m) => {
          let mut ready = true
          for inp in m.input_relations {
            let (root_name, _) = unwrap_relation_filter_chain(
              inp, raw_relations,
            )
            match raw_relations.get(root_name) {
              Some(rr) if rr.merged is Some(_) &&
                !compiled_merged_rels.contains(root_name) => ready = false
              _ => ()
            }
          }
          if !ready {
            continue
          }
          let mut has_filtered_input = false
          let conds : Array[MatchExp] = []
          let concrete_roots : Array[String] = []
          let filtered_inputs : Array[(String, String, MatchExp)] = []
          let merged_descendants : Array[String] = [r.name]
          for inp in m.input_relations {
            let (root_name, filter_opt) = unwrap_relation_filter_chain(
              inp, raw_relations,
            )
            match compiled_merged_rels.get(root_name) {
              Some(inner) => {
                merged_rel_has_parent.set(root_name, true)
                if inner.has_filtered_input || filter_opt is Some(_) {
                  has_filtered_input = true
                }
                for cr in inner.concrete_roots {
                  push_unique_string(concrete_roots, cr)
                }
                for fi in inner.filtered_inputs {
                  filtered_inputs.push(fi)
                }
                for md in inner.merged_descendants {
                  push_unique_string(merged_descendants, md)
                }
                let mc = match filter_opt {
                  Some(fp) => {
                    let combined = MatchExp::And(inner.member_condition, fp)
                    filtered_inputs.push((inp, root_name, combined))
                    combined
                  }
                  None => inner.member_condition
                }
                conds.push(mc)
              }
              None => {
                push_unique_string(concrete_roots, root_name)
                let type_atom = MatchExp::Eq(
                  merged_type_column_name,
                  @driver.SqlValue::Text(root_name),
                )
                match filter_opt {
                  Some(fp) => {
                    has_filtered_input = true
                    let combined = MatchExp::And(type_atom, fp)
                    filtered_inputs.push((inp, root_name, combined))
                    conds.push(combined)
                  }
                  None => conds.push(type_atom)
                }
              }
            }
          }
          compiled_merged_rels.set(r.name, {
            has_filtered_input,
            member_condition: combine_match_or(conds),
            concrete_roots,
            filtered_inputs,
            merged_descendants,
          })
          merged_rel_order.push(r.name)
          progress = true
        }
      }
    }
  }

  let rel_base_of : Map[String, String] = Map([])
  let absorbed_concrete_relations : Map[String, Bool] = Map([])

  // Helper to register relation endpoints on physical source/target entities
  let bind_rel_endpoints = fn(
    rel_name : String,
    decl_rel : @core.Relation,
  ) -> Unit {
    let phys_src = entity_base_of
      .get(decl_rel.source)
      .unwrap_or(decl_rel.source)
    let phys_tgt = entity_base_of
      .get(decl_rel.target)
      .unwrap_or(decl_rel.target)
    let src_to_many = match decl_rel.cardinality {
      @core.Cardinality::OneToMany | @core.Cardinality::ManyToMany => true
      @core.Cardinality::OneToOne | @core.Cardinality::ManyToOne => false
    }
    let tgt_to_many = match decl_rel.cardinality {
      @core.Cardinality::ManyToOne | @core.Cardinality::ManyToMany => true
      @core.Cardinality::OneToOne | @core.Cardinality::OneToMany => false
    }
    match entities.get(phys_src) {
      Some(src_mapping) =>
        src_mapping.relation_endpoints.set(decl_rel.source_property, {
          relation_name: rel_name,
          direction: RelationDirection::SourceToTarget,
          property_name: decl_rel.source_property,
          target_entity: decl_rel.target,
          is_to_many: src_to_many,
        })
      None => ()
    }
    if !(phys_src == phys_tgt &&
      decl_rel.source_property == decl_rel.target_property) {
      match entities.get(phys_tgt) {
        Some(tgt_mapping) =>
          tgt_mapping.relation_endpoints.set(decl_rel.target_property, {
            relation_name: rel_name,
            direction: RelationDirection::TargetToSource,
            property_name: decl_rel.target_property,
            target_entity: decl_rel.source,
            is_to_many: tgt_to_many,
          })
        None => ()
      }
    }
    register_input_relation_prop_for_entity(
      decl_rel.source,
      decl_rel.source_property,
      false,
      raw_entities,
      merged_entity_inputs,
      merged_entity_members,
    )
    register_input_relation_prop_for_entity(
      decl_rel.target,
      decl_rel.target_property,
      false,
      raw_entities,
      merged_entity_inputs,
      merged_entity_members,
    )
  }

  // Build physical STI JoinTable + concrete input relation views + merged relation views for each top-level MergedRelation
  for top_name in merged_rel_order {
    if merged_rel_has_parent.contains(top_name) {
      continue
    }
    let grp = match compiled_merged_rels.get(top_name) {
      Some(g) => g
      None => continue
    }
    let top_rel = match raw_relations.get(top_name) {
      Some(r) => r
      None => continue
    }
    let phys_rel_name = if grp.has_filtered_input {
      "__" + top_name + "_base"
    } else {
      top_name
    }
    let table_name = readable_physical_identifier("rel", top_name)
    let phys_src = entity_base_of.get(top_rel.source).unwrap_or(top_rel.source)
    let phys_tgt = entity_base_of.get(top_rel.target).unwrap_or(top_rel.target)
    let src_table = match entities.get(phys_src) {
      Some(sm) => sm.table_name
      None => phys_src
    }
    let tgt_table = match entities.get(phys_tgt) {
      Some(tm) => tm.table_name
      None => phys_tgt
    }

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
      references_table: Some(src_table),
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
      references_table: Some(tgt_table),
      default_value: None,
    }
    let disc_col = build_discriminator_column()
    columns.push(id_col)
    col_map.set("id", id_col)
    columns.push(src_col)
    col_map.set("source_id", src_col)
    columns.push(tgt_col)
    col_map.set("target_id", tgt_col)
    columns.push(disc_col)
    col_map.set(merged_type_column_name, disc_col)

    let group_common_props : Map[String, @core.Property] = Map([])
    let group_common_prop_order : Array[String] = []
    for mname in grp.merged_descendants {
      match raw_relations.get(mname) {
        Some(mr) => {
          match mr.merged {
            Some(ms) =>
              for cp in ms.common_properties {
                if !group_common_props.contains(cp.name) {
                  group_common_props.set(cp.name, cp)
                  group_common_prop_order.push(cp.name)
                }
              }
            None => ()
          }
          for p in mr.properties {
            if !group_common_props.contains(p.name) {
              group_common_props.set(p.name, p)
              group_common_prop_order.push(p.name)
            }
          }
        }
        None => ()
      }
    }
    let prop_decl_count : Map[String, Int32] = Map([])
    let prop_non_null_count : Map[String, Int32] = Map([])
    let prop_sample : Map[String, @core.Property] = Map([])
    let prop_order : Array[String] = []
    for pname in group_common_prop_order {
      match group_common_props.get(pname) {
        Some(cp) => {
          prop_sample.set(pname, cp)
          prop_order.push(pname)
        }
        None => ()
      }
    }
    for cname in grp.concrete_roots {
      match raw_relations.get(cname) {
        Some(cr) =>
          for prop in cr.properties {
            if prop.name == "id" ||
              prop.name == "source_id" ||
              prop.name == "target_id" ||
              prop.name == merged_type_column_name {
              continue
            }
            if !prop_sample.contains(prop.name) {
              prop_sample.set(prop.name, prop)
              prop_order.push(prop.name)
            }
            prop_decl_count.set(
              prop.name,
              prop_decl_count.get(prop.name).unwrap_or(0) + 1,
            )
            if !prop.nullable && !is_compiled_derived_field(cname, prop.name) {
              prop_non_null_count.set(
                prop.name,
                prop_non_null_count.get(prop.name).unwrap_or(0) + 1,
              )
            }
          }
        None => ()
      }
    }
    let num_concrete = grp.concrete_roots.length()
    for pname in prop_order {
      match prop_sample.get(pname) {
        Some(prop) => {
          let raw_col = build_property_column(
            prop,
            is_derived=is_compiled_derived_field(phys_rel_name, pname) ||
              is_compiled_derived_field(top_name, pname),
          )
          let all_non_null = num_concrete > 0 &&
            prop_decl_count.get(pname).unwrap_or(0) == num_concrete &&
            prop_non_null_count.get(pname).unwrap_or(0) == num_concrete
          let col : ColumnMapping = {
            ..raw_col,
            nullable: !all_non_null,
            default_value: None,
          }
          columns.push(col)
          col_map.set(pname, col)
        }
        None => ()
      }
    }

    let rel_managed_constraints : Array[ManagedConstraintSpec] = []
    for cname in grp.concrete_roots {
      match raw_relations.get(cname) {
        Some(cr) => {
          for c in cr.constraints {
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
                let type_pred = @core.BoolExp::atom(
                  merged_type_column_name,
                  @core.MatchOp::Eq(Json::string(cname)),
                )
                let combined_where = match c.where_clause {
                  Some(w) => @core.BoolExp::and_(type_pred, w)
                  None => type_pred
                }
                rel_managed_constraints.push({
                  kind: ManagedConstraintKind::PartialUnique,
                  object_type: ManagedConstraintObjectType::Index,
                  record_name: phys_rel_name,
                  table_name,
                  constraint_name: cname + "_" + c.name,
                  physical_name: managed_unique_index_name(
                    table_name,
                    cname + "_" + c.name,
                    col_names,
                  ),
                  properties: c.properties.copy(),
                  columns: col_names,
                  where_clause: Some(combined_where),
                  check_expr: None,
                  violation_code: c.violation_code,
                })
              }
            }
          }
          for chk in cr.check_constraints {
            let ref_props = chk.expr.referenced_columns()
            let col_names : Array[String] = []
            let mut all_present = true
            for pname in ref_props {
              match col_map.get(pname) {
                Some(col) => col_names.push(col.column_name)
                None => all_present = false
              }
            }
            if all_present {
              let scoped_expr = @core.ScalarExpr::or_(
                @core.ScalarExpr::ne(
                  @core.ScalarExpr::col(merged_type_column_name),
                  @core.ScalarExpr::str(cname),
                ),
                chk.expr,
              )
              rel_managed_constraints.push({
                kind: ManagedConstraintKind::Check,
                object_type: ManagedConstraintObjectType::Check,
                record_name: phys_rel_name,
                table_name,
                constraint_name: cname + "_" + chk.name,
                physical_name: managed_check_constraint_name(
                  table_name,
                  cname + "_" + chk.name,
                ),
                properties: ref_props,
                columns: col_names,
                where_clause: None,
                check_expr: Some(scoped_expr),
                violation_code: chk.violation_code,
              })
            }
          }
        }
        None => ()
      }
    }

    let reliance_input_types : Array[String] = []
    for cname in grp.concrete_roots {
      match raw_relations.get(cname) {
        Some(cr) if cr.is_target_reliance || top_rel.is_target_reliance =>
          push_unique_string(reliance_input_types, cname)
        _ => ()
      }
    }

    relations.set(phys_rel_name, {
      relation_name: phys_rel_name,
      source_entity: phys_src,
      source_property: top_rel.source_property,
      target_entity: phys_tgt,
      target_property: top_rel.target_property,
      cardinality: top_rel.cardinality,
      is_symmetric: top_rel.is_symmetric,
      is_target_reliance: top_rel.is_target_reliance ||
      reliance_input_types.length() > 0,
      layout: RelationLayout::JoinTable(
        table_name~,
        source_column="source_id",
        target_column="target_id",
      ),
      columns,
      column_by_property: col_map,
      managed_constraints: rel_managed_constraints,
      indexes: [],
      has_discriminator: true,
      is_synthetic_base: phys_rel_name != top_name,
      reliance_input_types,
    })
    relation_order.push(phys_rel_name)
    rel_base_of.set(phys_rel_name, phys_rel_name)
    if phys_rel_name != top_name {
      abstract_relations.set(phys_rel_name, true)
    }

    // Register every concrete input relation as merged input + view + endpoint
    for cname in grp.concrete_roots {
      absorbed_concrete_relations.set(cname, true)
      rel_base_of.set(cname, phys_rel_name)
      let writable_properties : Array[String] = []
      let required_properties : Array[String] = []
      let default_values : Map[String, @driver.SqlValue] = Map([])
      match raw_relations.get(cname) {
        Some(cr) => {
          for prop in cr.properties {
            if prop.name == "id" ||
              prop.name == "source_id" ||
              prop.name == "target_id" ||
              prop.name == merged_type_column_name {
              continue
            }
            push_unique_string(writable_properties, prop.name)
            let (_, _, lk) = sql_types_and_kind_for_property(prop)
            match default_sql_value_for_property(prop, lk) {
              Some(dv) => default_values.set(prop.name, dv)
              None =>
                if !prop.nullable &&
                  !is_compiled_derived_field(cname, prop.name) {
                  push_unique_string(required_properties, prop.name)
                }
            }
          }
          bind_rel_endpoints(cname, cr)
        }
        None => ()
      }
      for pname in group_common_prop_order {
        push_unique_string(writable_properties, pname)
        if !default_values.contains(pname) {
          match group_common_props.get(pname) {
            Some(cp) => {
              let (_, _, lk) = sql_types_and_kind_for_property(cp)
              match default_sql_value_for_property(cp, lk) {
                Some(dv) => default_values.set(pname, dv)
                None => ()
              }
            }
            None => ()
          }
        }
      }
      merged_relation_inputs.set(cname, {
        input_name: cname,
        physical_base_name: phys_rel_name,
        discriminator_value: cname,
        is_relation: true,
        writable_properties,
        writable_relations: [],
        required_properties,
        default_values,
      })
      let type_match = MatchExp::Eq(
        merged_type_column_name,
        @driver.SqlValue::Text(cname),
      )
      match raw_relations.get(cname) {
        Some(cr) => {
          views.set(cname, {
            view_name: cname,
            kind: ViewKind::FilteredRelation,
            direct_base_name: phys_rel_name,
            resolved_base_name: phys_rel_name,
            raw_match_exp: type_match,
            resolved_match_exp: type_match,
            base_is_relation: true,
            source_entity: Some(cr.source),
            target_entity: Some(cr.target),
            source_property: Some(cr.source_property),
            target_property: Some(cr.target_property),
            cardinality: Some(cr.cardinality),
            is_symmetric: cr.is_symmetric,
            dep_paths: [],
            dep_entities: [],
            dep_relations: [],
            dep_properties: [],
          })
          view_order.push(cname)
        }
        None => ()
      }
    }

    // Register filtered relation inputs used directly in this merge tree
    for fi in grp.filtered_inputs {
      let (fi_name, fi_base, fi_cond) = fi
      rel_base_of.set(fi_name, phys_rel_name)
      match raw_relations.get(fi_name) {
        Some(fr) => {
          bind_rel_endpoints(fi_name, fr)
          if !views.contains(fi_name) {
            let raw_match = match fr.filtered {
              Some(f) => bool_exp_to_match_exp(f.match_exp)
              None => fi_cond
            }
            views.set(fi_name, {
              view_name: fi_name,
              kind: ViewKind::FilteredRelation,
              direct_base_name: fi_base,
              resolved_base_name: phys_rel_name,
              raw_match_exp: raw_match,
              resolved_match_exp: fi_cond,
              base_is_relation: true,
              source_entity: Some(fr.source),
              target_entity: Some(fr.target),
              source_property: Some(fr.source_property),
              target_property: Some(fr.target_property),
              cardinality: Some(fr.cardinality),
              is_symmetric: fr.is_symmetric,
              dep_paths: [],
              dep_entities: [],
              dep_relations: [],
              dep_properties: [],
            })
            view_order.push(fi_name)
          }
        }
        None => ()
      }
    }

    // Register abstract metadata, endpoints, and views for all MergedRelations in this tree
    for mname in grp.merged_descendants {
      abstract_relations.set(mname, true)
      rel_base_of.set(mname, phys_rel_name)
      match (compiled_merged_rels.get(mname), raw_relations.get(mname)) {
        (Some(mg), Some(mr)) => {
          merged_relation_members.set(mname, mg.concrete_roots.copy())
          bind_rel_endpoints(mname, mr)
          if mname != phys_rel_name && !views.contains(mname) {
            views.set(mname, {
              view_name: mname,
              kind: ViewKind::MergedRelation,
              direct_base_name: phys_rel_name,
              resolved_base_name: phys_rel_name,
              raw_match_exp: mg.member_condition,
              resolved_match_exp: mg.member_condition,
              base_is_relation: true,
              source_entity: Some(mr.source),
              target_entity: Some(mr.target),
              source_property: Some(mr.source_property),
              target_property: Some(mr.target_property),
              cardinality: Some(mr.cardinality),
              is_symmetric: mr.is_symmetric,
              dep_paths: [],
              dep_entities: [],
              dep_relations: [],
              dep_properties: [],
            })
            view_order.push(mname)
          }
        }
        _ => ()
      }
    }
  }

  // Resolve transitive physical base names for remaining relations
  for r in schema.relations {
    if rel_base_of.contains(r.name) {
      continue
    }
    let (root_name, _) = unwrap_relation_filter_chain(r.name, raw_relations)
    let phys = rel_base_of.get(root_name).unwrap_or(root_name)
    rel_base_of.set(r.name, phys)
  }

  // 2. Ordinary physical relations (resolving physical base entity tables if endpoints are views/merged)
  for rel in schema.relations {
    if rel.filtered is Some(_) ||
      rel.merged is Some(_) ||
      absorbed_concrete_relations.contains(rel.name) {
      continue
    }
    let phys_src = entity_base_of.get(rel.source).unwrap_or(rel.source)
    let phys_tgt = entity_base_of.get(rel.target).unwrap_or(rel.target)
    let use_join_table = rel.cardinality == @core.Cardinality::ManyToMany ||
      rel.properties.length() > 0
    let layout = if use_join_table {
      RelationLayout::JoinTable(
        table_name=readable_physical_identifier("rel", rel.name),
        source_column="source_id",
        target_column="target_id",
      )
    } else {
      match rel.cardinality {
        @core.Cardinality::ManyToOne | @core.Cardinality::OneToOne =>
          RelationLayout::InlineForeignKey(
            host_entity=phys_src,
            fk_property=rel.source_property,
            fk_column=readable_physical_identifier(
              "fk",
              rel.source_property + "_id",
            ),
            target_entity=phys_tgt,
          )
        @core.Cardinality::OneToMany =>
          RelationLayout::InlineForeignKey(
            host_entity=phys_tgt,
            fk_property=rel.target_property,
            fk_column=readable_physical_identifier(
              "fk",
              rel.target_property + "_id",
            ),
            target_entity=phys_src,
          )
        @core.Cardinality::ManyToMany =>
          RelationLayout::JoinTable(
            table_name=readable_physical_identifier("rel", rel.name),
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
        build_join_table_columns(rel, src_table, tgt_table, derived_field_set)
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
      RelationLayout::JoinTable(table_name~, ..) => {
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
                check_expr: None,
                violation_code: c.violation_code,
              })
            }
          }
        }
        for chk in rel.check_constraints {
          let ref_props = chk.expr.referenced_columns()
          let col_names : Array[String] = []
          let mut all_present = true
          for pname in ref_props {
            match rel_col_map.get(pname) {
              Some(col) => col_names.push(col.column_name)
              None => all_present = false
            }
          }
          if all_present {
            rel_managed_constraints.push({
              kind: ManagedConstraintKind::Check,
              object_type: ManagedConstraintObjectType::Check,
              record_name: rel.name,
              table_name,
              constraint_name: chk.name,
              physical_name: managed_check_constraint_name(rel.name, chk.name),
              properties: ref_props,
              columns: col_names,
              where_clause: None,
              check_expr: Some(chk.expr),
              violation_code: chk.violation_code,
            })
          }
        }
      }
      RelationLayout::InlineForeignKey(..) => ()
    }

    // Record relation properties & inline FK properties on any merged input endpoint entities
    let is_src_inline = match layout {
      RelationLayout::InlineForeignKey(..) =>
        rel.cardinality == @core.Cardinality::OneToOne ||
        rel.cardinality == @core.Cardinality::ManyToOne
      RelationLayout::JoinTable(..) => false
    }
    let is_tgt_inline = match layout {
      RelationLayout::InlineForeignKey(..) =>
        rel.cardinality == @core.Cardinality::OneToMany
      RelationLayout::JoinTable(..) => false
    }
    register_input_relation_prop_for_entity(
      rel.source,
      rel.source_property,
      is_src_inline,
      raw_entities,
      merged_entity_inputs,
      merged_entity_members,
    )
    register_input_relation_prop_for_entity(
      rel.target,
      rel.target_property,
      is_tgt_inline,
      raw_entities,
      merged_entity_inputs,
      merged_entity_members,
    )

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
      indexes: [],
      has_discriminator: false,
      is_synthetic_base: false,
      reliance_input_types: [],
    })
    relation_order.push(rel.name)
  }

  // 2.5. Secondary index synthesis & deduplication across explicit IndexSpec,
  //      KeyedProjectionSpec.key_properties automatic unique indexes (idx_kp_*),
  //      and CompiledSchemaPlan Pass 5 inferred indexes (idx_inf_*).
  let used_index_names : Map[String, Bool] = Map([])
  let alloc_index_physical_name = fn(
    table_name : String,
    index_name : String,
  ) -> String {
    let base = managed_index_name(table_name, index_name)
    if !used_index_names.contains(base) {
      used_index_names.set(base, true)
      return base
    }
    let mut seq = 2
    while true {
      let cand = managed_index_name(
        table_name,
        index_name + "_" + seq.to_string(),
      )
      if !used_index_names.contains(cand) {
        used_index_names.set(cand, true)
        return cand
      }
      seq = seq + 1
    }
    base
  }
  let is_btree_prefix = fn(
    shorter : Array[String],
    longer : Array[String],
  ) -> Bool {
    if shorter.length() > longer.length() {
      return false
    }
    for i = 0; i < shorter.length(); i = i + 1 {
      if shorter[i] != longer[i] {
        return false
      }
    }
    true
  }
  let resolve_cols = fn(
    col_by_prop : Map[String, ColumnMapping],
    props : Array[String],
  ) -> Array[String]? {
    if props.length() == 0 {
      return None
    }
    let cols : Array[String] = []
    for p in props {
      match col_by_prop.get(p) {
        Some(col) => cols.push(col.column_name)
        None => return None
      }
    }
    Some(cols)
  }
  let entity_index_covered = fn(
    em : EntityMapping,
    cols : Array[String],
    unique : Bool,
    where_clause : @core.BoolExp?,
    index_method : @core.IndexMethod,
  ) -> Bool {
    // 1. Check already-registered secondary indexes on this entity
    for ex in em.indexes {
      if ex.index_method == index_method && ex.where_clause == where_clause {
        if ex.columns == cols && (ex.unique || !unique) {
          return true
        }
        if !unique &&
          index_method == @core.IndexMethod::BTree &&
          where_clause is None &&
          is_btree_prefix(cols, ex.columns) {
          return true
        }
      }
    }
    // 2. For B-Tree indexes, also check PK, managed unique/identity constraints, unique_indexes, and fk_indexes
    if index_method == @core.IndexMethod::BTree {
      if where_clause is None && cols == ["id"] {
        return true
      }
      for mc in em.managed_constraints {
        if mc.object_type == ManagedConstraintObjectType::Index {
          if mc.where_clause == where_clause && mc.columns == cols {
            return true
          }
          if !unique &&
            where_clause is None &&
            mc.where_clause is None &&
            is_btree_prefix(cols, mc.columns) {
            return true
          }
        }
      }
      if where_clause is None {
        for pair in em.unique_indexes {
          let (_uname, ucols) = pair
          if ucols == cols || (!unique && is_btree_prefix(cols, ucols)) {
            return true
          }
        }
        if !unique {
          for pair in em.fk_indexes {
            let (_fname, fcol) = pair
            if cols == [fcol] {
              return true
            }
          }
        }
      }
    }
    false
  }
  let rel_index_covered = fn(
    rm : RelationMapping,
    cols : Array[String],
    unique : Bool,
    where_clause : @core.BoolExp?,
    index_method : @core.IndexMethod,
  ) -> Bool {
    for ex in rm.indexes {
      if ex.index_method == index_method && ex.where_clause == where_clause {
        if ex.columns == cols && (ex.unique || !unique) {
          return true
        }
        if !unique &&
          index_method == @core.IndexMethod::BTree &&
          where_clause is None &&
          is_btree_prefix(cols, ex.columns) {
          return true
        }
      }
    }
    if index_method == @core.IndexMethod::BTree {
      if where_clause is None && cols == ["id"] {
        return true
      }
      for mc in rm.managed_constraints {
        if mc.object_type == ManagedConstraintObjectType::Index {
          if mc.where_clause == where_clause && mc.columns == cols {
            return true
          }
          if !unique &&
            where_clause is None &&
            mc.where_clause is None &&
            is_btree_prefix(cols, mc.columns) {
            return true
          }
        }
      }
      if where_clause is None {
        let builtin_unique = if rm.has_discriminator {
          [merged_type_column_name, "source_id", "target_id"]
        } else {
          ["source_id", "target_id"]
        }
        if cols == builtin_unique ||
          (!unique && is_btree_prefix(cols, builtin_unique)) {
          return true
        }
        if !unique {
          if cols == ["source_id"] ||
            cols == ["target_id"] ||
            (rm.has_discriminator && cols == [merged_type_column_name]) {
            return true
          }
        }
      }
    }
    false
  }

  // 2.5a. Source 1: Explicit Entity.indexes & Relation.indexes
  for e in schema.entities {
    if e.indexes.length() == 0 {
      continue
    }
    let phys_name = entity_base_of.get(e.name).unwrap_or(e.name)
    match entities.get(phys_name) {
      Some(em) => {
        let scope_pred : @core.BoolExp? = if merged_entity_inputs.contains(
            e.name,
          ) {
          Some(
            @core.BoolExp::atom(
              merged_type_column_name,
              @core.MatchOp::Eq(Json::string(e.name)),
            ),
          )
        } else {
          None
        }
        for idx in e.indexes {
          match resolve_cols(em.column_by_property, idx.columns) {
            Some(cols) => {
              let eff_where = match (scope_pred, idx.where_clause) {
                (Some(sp), Some(w)) => Some(@core.BoolExp::and_(sp, w))
                (Some(sp), None) => Some(sp)
                (None, w) => w
              }
              if !entity_index_covered(
                  em,
                  cols,
                  idx.unique,
                  eff_where,
                  idx.index_method,
                ) {
                let raw_name = if scope_pred is Some(_) {
                  e.name + "_" + idx.name
                } else {
                  idx.name
                }
                let phys_idx_name = alloc_index_physical_name(
                  em.table_name,
                  raw_name,
                )
                em.indexes.push({
                  record_name: em.entity_name,
                  table_name: em.table_name,
                  index_name: raw_name,
                  physical_name: phys_idx_name,
                  properties: idx.columns.copy(),
                  columns: cols,
                  unique: idx.unique,
                  where_clause: eff_where,
                  index_method: idx.index_method,
                  source: ManagedIndexSource::Explicit,
                  skip_if_unsupported: idx.skip_if_unsupported,
                })
              }
            }
            None => ()
          }
        }
      }
      None => ()
    }
  }
  for r in schema.relations {
    if r.indexes.length() == 0 {
      continue
    }
    let phys_name = rel_base_of.get(r.name).unwrap_or(r.name)
    match relations.get(phys_name) {
      Some(rm) =>
        match rm.layout {
          RelationLayout::JoinTable(table_name~, ..) => {
            let scope_pred : @core.BoolExp? = if merged_relation_inputs.contains(
                r.name,
              ) {
              Some(
                @core.BoolExp::atom(
                  merged_type_column_name,
                  @core.MatchOp::Eq(Json::string(r.name)),
                ),
              )
            } else {
              None
            }
            for idx in r.indexes {
              match resolve_cols(rm.column_by_property, idx.columns) {
                Some(cols) => {
                  let eff_where = match (scope_pred, idx.where_clause) {
                    (Some(sp), Some(w)) => Some(@core.BoolExp::and_(sp, w))
                    (Some(sp), None) => Some(sp)
                    (None, w) => w
                  }
                  if !rel_index_covered(
                      rm,
                      cols,
                      idx.unique,
                      eff_where,
                      idx.index_method,
                    ) {
                    let raw_name = if scope_pred is Some(_) {
                      r.name + "_" + idx.name
                    } else {
                      idx.name
                    }
                    let phys_idx_name = alloc_index_physical_name(
                      table_name, raw_name,
                    )
                    rm.indexes.push({
                      record_name: rm.relation_name,
                      table_name,
                      index_name: raw_name,
                      physical_name: phys_idx_name,
                      properties: idx.columns.copy(),
                      columns: cols,
                      unique: idx.unique,
                      where_clause: eff_where,
                      index_method: idx.index_method,
                      source: ManagedIndexSource::Explicit,
                      skip_if_unsupported: idx.skip_if_unsupported,
                    })
                  }
                }
                None => ()
              }
            }
          }
          RelationLayout::InlineForeignKey(..) => ()
        }
      None => ()
    }
  }

  // 2.5b. Source 2: KeyedProjectionSpec.key_properties automatic physical unique index (idx_kp_*)
  for binding in schema.resolved_bindings() {
    match binding.spec {
      @core.ComputationSpec::KeyedProjection(kp) =>
        match binding.target {
          @core.BindingTarget::Entity(target_ent) => {
            let phys_name = entity_base_of.get(target_ent).unwrap_or(target_ent)
            match entities.get(phys_name) {
              Some(em) =>
                match resolve_cols(em.column_by_property, kp.key_properties) {
                  Some(cols) => {
                    let eff_where : @core.BoolExp? = if merged_entity_inputs.contains(
                        target_ent,
                      ) {
                      Some(
                        @core.BoolExp::atom(
                          merged_type_column_name,
                          @core.MatchOp::Eq(Json::string(target_ent)),
                        ),
                      )
                    } else {
                      None
                    }
                    if !entity_index_covered(
                        em,
                        cols,
                        true,
                        eff_where,
                        @core.IndexMethod::BTree,
                      ) {
                      let kp_name = "idx_kp_" +
                        em.table_name +
                        "_" +
                        cols.join("_")
                      let phys_idx_name = alloc_index_physical_name(
                        em.table_name,
                        kp_name,
                      )
                      em.indexes.push({
                        record_name: em.entity_name,
                        table_name: em.table_name,
                        index_name: kp_name,
                        physical_name: phys_idx_name,
                        properties: kp.key_properties.copy(),
                        columns: cols,
                        unique: true,
                        where_clause: eff_where,
                        index_method: @core.IndexMethod::BTree,
                        source: ManagedIndexSource::KeyedProjection(
                          binding_id=binding.id,
                        ),
                        skip_if_unsupported: false,
                      })
                    }
                  }
                  None => ()
                }
              None => ()
            }
          }
          @core.BindingTarget::Relation(target_rel) => {
            let phys_name = rel_base_of.get(target_rel).unwrap_or(target_rel)
            match relations.get(phys_name) {
              Some(rm) =>
                match rm.layout {
                  RelationLayout::JoinTable(table_name~, ..) =>
                    match
                      resolve_cols(rm.column_by_property, kp.key_properties) {
                      Some(cols) => {
                        let eff_where : @core.BoolExp? = if merged_relation_inputs.contains(
                            target_rel,
                          ) {
                          Some(
                            @core.BoolExp::atom(
                              merged_type_column_name,
                              @core.MatchOp::Eq(Json::string(target_rel)),
                            ),
                          )
                        } else {
                          None
                        }
                        if !rel_index_covered(
                            rm,
                            cols,
                            true,
                            eff_where,
                            @core.IndexMethod::BTree,
                          ) {
                          let kp_name = "idx_kp_" +
                            table_name +
                            "_" +
                            cols.join("_")
                          let phys_idx_name = alloc_index_physical_name(
                            table_name, kp_name,
                          )
                          rm.indexes.push({
                            record_name: rm.relation_name,
                            table_name,
                            index_name: kp_name,
                            physical_name: phys_idx_name,
                            properties: kp.key_properties.copy(),
                            columns: cols,
                            unique: true,
                            where_clause: eff_where,
                            index_method: @core.IndexMethod::BTree,
                            source: ManagedIndexSource::KeyedProjection(
                              binding_id=binding.id,
                            ),
                            skip_if_unsupported: false,
                          })
                        }
                      }
                      None => ()
                    }
                  RelationLayout::InlineForeignKey(..) => ()
                }
              None => ()
            }
          }
          _ => ()
        }
      _ => ()
    }
  }

  // 2.5c. Source 3: CompiledSchemaPlan Pass 5 inferred indexes (deduplicated against explicit/KP/FK/unique)
  for inf in schema.plan().inferred_indexes {
    if !inf.is_relation {
      let phys_name = entity_base_of
        .get(inf.owner_record)
        .unwrap_or(inf.owner_record)
      match entities.get(phys_name) {
        Some(em) =>
          match resolve_cols(em.column_by_property, inf.index.columns) {
            Some(cols) =>
              if !entity_index_covered(
                  em,
                  cols,
                  inf.index.unique,
                  inf.index.where_clause,
                  inf.index.index_method,
                ) {
                let phys_idx_name = alloc_index_physical_name(
                  em.table_name,
                  inf.index.name,
                )
                em.indexes.push({
                  record_name: em.entity_name,
                  table_name: em.table_name,
                  index_name: inf.index.name,
                  physical_name: phys_idx_name,
                  properties: inf.index.columns.copy(),
                  columns: cols,
                  unique: inf.index.unique,
                  where_clause: inf.index.where_clause,
                  index_method: inf.index.index_method,
                  source: ManagedIndexSource::Inferred(reason=inf.reason),
                  skip_if_unsupported: inf.index.skip_if_unsupported,
                })
              }
            None => ()
          }
        None => ()
      }
    } else {
      let phys_name = rel_base_of
        .get(inf.owner_record)
        .unwrap_or(inf.owner_record)
      match relations.get(phys_name) {
        Some(rm) =>
          match rm.layout {
            RelationLayout::JoinTable(table_name~, ..) =>
              match resolve_cols(rm.column_by_property, inf.index.columns) {
                Some(cols) =>
                  if !rel_index_covered(
                      rm,
                      cols,
                      inf.index.unique,
                      inf.index.where_clause,
                      inf.index.index_method,
                    ) {
                    let phys_idx_name = alloc_index_physical_name(
                      table_name,
                      inf.index.name,
                    )
                    rm.indexes.push({
                      record_name: rm.relation_name,
                      table_name,
                      index_name: inf.index.name,
                      physical_name: phys_idx_name,
                      properties: inf.index.columns.copy(),
                      columns: cols,
                      unique: inf.index.unique,
                      where_clause: inf.index.where_clause,
                      index_method: inf.index.index_method,
                      source: ManagedIndexSource::Inferred(reason=inf.reason),
                      skip_if_unsupported: inf.index.skip_if_unsupported,
                    })
                  }
                None => ()
              }
            RelationLayout::InlineForeignKey(..) => ()
          }
        None => ()
      }
    }
  }

  // 3. Compile FilteredRelation views in topological order (parents before children)
  let pending_frels : Array[@core.Relation] = []
  for r in schema.relations {
    if r.filtered is Some(_) {
      pending_frels.push(r)
    }
  }
  progress = true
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
          if abstract_relations.contains(f.base_relation) {
            abstract_relations.set(r.name, true)
          }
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
          if abstract_entities.contains(f.base_entity) {
            abstract_entities.set(e.name, true)
          }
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
            ViewKind::FilteredRelation | ViewKind::MergedRelation => {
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
            ViewKind::FilteredEntity | ViewKind::MergedEntity => {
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
          }
        }
      }
    }
  }

  for _, mapping in entities {
    own_conditions(mapping.managed_constraints, mapping.indexes)
  }
  for _, mapping in relations {
    own_conditions(mapping.managed_constraints, mapping.indexes)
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
    abstract_entities,
    abstract_relations,
    merged_entity_inputs,
    merged_relation_inputs,
    merged_entity_members,
    merged_relation_members,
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
/// Returns all compiled secondary indexes (explicit, Pass 5 inferred, and KeyedProjection
/// natural-key unique indexes) across entities and join-table relations.
pub fn EntityToTableMap::managed_indexes(
  self : EntityToTableMap,
) -> Array[ManagedIndexSpec] {
  let out : Array[ManagedIndexSpec] = []
  for ename in self.entity_order {
    match self.entities.get(ename) {
      Some(em) =>
        for idx in em.indexes {
          out.push(idx)
        }
      None => ()
    }
  }
  for rname in self.relation_order {
    match self.relations.get(rname) {
      Some(rm) =>
        for idx in rm.indexes {
          out.push(idx)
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
    Some(v) if v.is_entity_view() => v.resolved_base_name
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
    Some(v) if v.is_relation_view() => v.resolved_base_name
    _ => name
  }
}

///|
/// Returns true if `name` is an abstract entity (`MergedEntity` or a `FilteredEntity`
/// over a `MergedEntity`) that forbids direct record creation.
pub fn EntityToTableMap::is_abstract_entity(
  self : EntityToTableMap,
  name : String,
) -> Bool {
  self.abstract_entities.contains(name)
}

///|
/// Returns true if `name` is an abstract relation (`MergedRelation` or a `FilteredRelation`
/// over a `MergedRelation`) that forbids direct link creation.
pub fn EntityToTableMap::is_abstract_relation(
  self : EntityToTableMap,
  name : String,
) -> Bool {
  self.abstract_relations.contains(name)
}

///|
/// Returns true if `name` is an internal synthetic physical base table (`__<Name>_base`)
/// created for a `MergedEntity` / `MergedRelation` with filtered inputs. Synthetic names
/// are never declared in `Schema` and MUST NOT be emitted in public `RecordMutationEvent`s.
pub fn EntityToTableMap::is_synthetic_record(
  self : EntityToTableMap,
  name : String,
) -> Bool {
  match self.entities.get(name) {
    Some(em) => if em.is_synthetic_base { return true }
    None => ()
  }
  match self.relations.get(name) {
    Some(rm) => rm.is_synthetic_base
    None => false
  }
}

///|
/// Returns the `MergedInputMapping` if `name` is a concrete input entity of a `MergedEntity`.
pub fn EntityToTableMap::get_merged_entity_input(
  self : EntityToTableMap,
  name : String,
) -> MergedInputMapping? {
  self.merged_entity_inputs.get(name)
}

///|
/// Single authoritative transitive resolver: maps a concrete merged input entity OR any
/// arbitrary-depth `FilteredEntity` chain over a concrete merged input entity to its
/// `MergedInputMapping`. Returns `None` for ordinary entities, abstract `MergedEntity`,
/// or any `FilteredEntity` chain whose base is an abstract `MergedEntity`.
pub fn EntityToTableMap::resolve_merged_entity_input(
  self : EntityToTableMap,
  name : String,
) -> MergedInputMapping? {
  let mut curr = name
  let max_steps = self.views.length() + 1
  for _step = 0; _step < max_steps; _step = _step + 1 {
    match self.merged_entity_inputs.get(curr) {
      Some(inp) => return Some(inp)
      None =>
        match self.views.get(curr) {
          Some(v) if v.is_entity_view() && v.direct_base_name != curr =>
            curr = v.direct_base_name
          _ => return None
        }
    }
  }
  None
}

///|
/// Returns the `MergedInputMapping` if `name` is a concrete input relation of a `MergedRelation`.
pub fn EntityToTableMap::get_merged_relation_input(
  self : EntityToTableMap,
  name : String,
) -> MergedInputMapping? {
  self.merged_relation_inputs.get(name)
}

///|
/// Single authoritative transitive resolver: maps a concrete merged input relation OR any
/// arbitrary-depth `FilteredRelation` chain over a concrete merged input relation to its
/// `MergedInputMapping`. Returns `None` for ordinary relations, abstract `MergedRelation`,
/// or any `FilteredRelation` chain whose base is an abstract `MergedRelation`.
pub fn EntityToTableMap::resolve_merged_relation_input(
  self : EntityToTableMap,
  name : String,
) -> MergedInputMapping? {
  let mut curr = name
  let max_steps = self.views.length() + 1
  for _step = 0; _step < max_steps; _step = _step + 1 {
    match self.merged_relation_inputs.get(curr) {
      Some(inp) => return Some(inp)
      None =>
        match self.views.get(curr) {
          Some(v) if v.is_relation_view() && v.direct_base_name != curr =>
            curr = v.direct_base_name
          _ => return None
        }
    }
  }
  None
}

///|
/// Returns concrete input entity names belonging to `MergedEntity` `name`, or empty array.
pub fn EntityToTableMap::merged_entity_member_names(
  self : EntityToTableMap,
  name : String,
) -> Array[String] {
  match self.merged_entity_members.get(name) {
    Some(arr) => arr.copy()
    None => []
  }
}

///|
/// Returns concrete input relation names belonging to `MergedRelation` `name`, or empty array.
pub fn EntityToTableMap::merged_relation_member_names(
  self : EntityToTableMap,
  name : String,
) -> Array[String] {
  match self.merged_relation_members.get(name) {
    Some(arr) => arr.copy()
    None => []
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
