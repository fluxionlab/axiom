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
  layout : RelationLayout
  columns : Array[ColumnMapping]
  column_by_property : Map[String, ColumnMapping]
}

///|
/// Immutable, acyclic entity-to-table physical mapping compiled from `@core.Schema`.
#derive(Eq, Debug)
pub(all) struct EntityToTableMap {
  entities : Map[String, EntityMapping]
  relations : Map[String, RelationMapping]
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
      (desc.sqlite_type, desc.postgres_type, ColumnLogicalKind::Text)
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
  let id_col = build_id_column()
  columns.push(id_col)
  col_map.set("id", id_col)
  for prop in entity.properties {
    if prop.name == "id" {
      continue
    }
    let col = build_property_column(prop)
    columns.push(col)
    col_map.set(prop.name, col)
  }
  let unique_indexes : Array[(String, Array[String])] = []
  for c in entity.constraints {
    if c.where_clause is None && c.properties.length() > 0 {
      let col_names : Array[String] = []
      let mut all_present = true
      for pname in c.properties {
        match col_map.get(pname) {
          Some(col) => col_names.push(col.column_name)
          None => all_present = false
        }
      }
      if all_present {
        unique_indexes.push(("uq_" + entity.name + "_" + c.name, col_names))
      }
    }
  }
  {
    entity_name: entity.name,
    table_name: entity.name,
    columns,
    column_by_property: col_map,
    relation_endpoints: Map([]),
    unique_indexes,
    fk_indexes: [],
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
/// Compiles a validated `@core.Schema` into an acyclic `EntityToTableMap`.
/// Maps `n:1`/`1:1`/`1:n` relations to inline foreign key columns on their host entity table
/// and `n:n` relations to dedicated join tables `rel_<relationName>`.
pub fn EntityToTableMap::from_schema(schema : @core.Schema) -> EntityToTableMap {
  let entities : Map[String, EntityMapping] = Map([])
  let relations : Map[String, RelationMapping] = Map([])
  for entity in schema.entities {
    if entity.filtered is Some(_) || entity.merged is Some(_) {
      continue
    }
    entities.set(entity.name, build_entity_mapping(entity))
  }
  if !entities.contains(@core.interaction_event_entity_name) {
    entities.set(
      @core.interaction_event_entity_name,
      build_default_interaction_event_mapping(),
    )
  }
  for rel in schema.relations {
    if rel.filtered is Some(_) || rel.merged is Some(_) {
      continue
    }
    let layout = match rel.cardinality {
      @core.Cardinality::ManyToOne | @core.Cardinality::OneToOne =>
        RelationLayout::InlineForeignKey(
          host_entity=rel.source,
          fk_property=rel.source_property,
          fk_column="fk_" + rel.source_property + "_id",
          target_entity=rel.target,
        )
      @core.Cardinality::OneToMany =>
        RelationLayout::InlineForeignKey(
          host_entity=rel.target,
          fk_property=rel.target_property,
          fk_column="fk_" + rel.target_property + "_id",
          target_entity=rel.source,
        )
      @core.Cardinality::ManyToMany =>
        RelationLayout::JoinTable(
          table_name="rel_" + rel.name,
          source_column="source_id",
          target_column="target_id",
        )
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
        let src_table = match entities.get(rel.source) {
          Some(sm) => sm.table_name
          None => rel.source
        }
        let tgt_table = match entities.get(rel.target) {
          Some(tm) => tm.table_name
          None => rel.target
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

    match entities.get(rel.source) {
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
    if !(rel.source == rel.target && rel.source_property == rel.target_property) {
      match entities.get(rel.target) {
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

    relations.set(rel.name, {
      relation_name: rel.name,
      source_entity: rel.source,
      source_property: rel.source_property,
      target_entity: rel.target,
      target_property: rel.target_property,
      cardinality: rel.cardinality,
      is_symmetric: rel.is_symmetric,
      layout,
      columns: rel_columns,
      column_by_property: rel_col_map,
    })
  }
  { entities, relations, }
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
pub fn EntityToTableMap::get_relation_endpoint(
  self : EntityToTableMap,
  entity_name : String,
  property_name : String,
) -> RelationEndpoint? {
  match self.entities.get(entity_name) {
    Some(m) => m.relation_endpoints.get(property_name)
    None => None
  }
}
