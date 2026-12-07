///|
/// Physical column descriptor for an entity property or primary key.
#derive(Eq, Debug)
pub(all) struct ColumnMapping {
  property_name : String
  column_name : String
  sqlite_type : String
  postgres_type : String
  nullable : Bool
  is_primary_key : Bool
}

///|
/// Physical table descriptor for an entity (acyclic, string-keyed).
#derive(Eq, Debug)
pub(all) struct EntityMapping {
  entity_name : String
  table_name : String
  columns : Array[ColumnMapping]
  column_by_property : Map[String, ColumnMapping]
}

///|
/// Physical storage layout descriptor for a relation (expanded in M-02).
#derive(Eq, Debug)
pub(all) enum RelationLayout {
  InlineForeignKey(host_entity~ : String, fk_column~ : String)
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
  layout : RelationLayout
}

///|
/// Immutable, acyclic entity-to-table physical mapping compiled from `@core.Schema`.
#derive(Eq, Debug)
pub(all) struct EntityToTableMap {
  entities : Map[String, EntityMapping]
  relations : Map[String, RelationMapping]
}

///|
fn sql_types_for_property(prop : @core.Property) -> (String, String) {
  match prop.kind {
    @core.PropertyKind::Scalar(@core.ScalarType::String) => ("TEXT", "TEXT")
    @core.PropertyKind::Scalar(@core.ScalarType::Id) => ("TEXT", "TEXT")
    @core.PropertyKind::Scalar(@core.ScalarType::Int) => ("INTEGER", "BIGINT")
    @core.PropertyKind::Scalar(@core.ScalarType::Timestamp) =>
      ("INTEGER", "BIGINT")
    @core.PropertyKind::Scalar(@core.ScalarType::Float) =>
      ("REAL", "DOUBLE PRECISION")
    @core.PropertyKind::Scalar(@core.ScalarType::Boolean) =>
      ("INTEGER", "BOOLEAN")
    @core.PropertyKind::Scalar(@core.ScalarType::Json) => ("TEXT", "JSONB")
    @core.PropertyKind::Scalar(@core.ScalarType::Bytes) => ("BLOB", "BYTEA")
    @core.PropertyKind::JsonObject => ("TEXT", "JSONB")
    @core.PropertyKind::Custom(desc) => (desc.sqlite_type, desc.postgres_type)
  }
}

///|
fn build_entity_mapping(entity : @core.Entity) -> EntityMapping {
  let columns : Array[ColumnMapping] = []
  let col_map : Map[String, ColumnMapping] = Map([])
  let id_col : ColumnMapping = {
    property_name: "id",
    column_name: "id",
    sqlite_type: "TEXT",
    postgres_type: "TEXT",
    nullable: false,
    is_primary_key: true,
  }
  columns.push(id_col)
  col_map.set("id", id_col)
  for prop in entity.properties {
    if prop.name == "id" {
      continue
    }
    let (sqlite_type, postgres_type) = sql_types_for_property(prop)
    let col : ColumnMapping = {
      property_name: prop.name,
      column_name: prop.name,
      sqlite_type,
      postgres_type,
      nullable: prop.nullable || prop.is_derived(),
      is_primary_key: false,
    }
    columns.push(col)
    col_map.set(prop.name, col)
  }
  {
    entity_name: entity.name,
    table_name: entity.name,
    columns,
    column_by_property: col_map,
  }
}

///|
fn build_default_interaction_event_mapping() -> EntityMapping {
  let columns : Array[ColumnMapping] = [
    {
      property_name: "id",
      column_name: "id",
      sqlite_type: "TEXT",
      postgres_type: "TEXT",
      nullable: false,
      is_primary_key: true,
    },
    {
      property_name: "interaction_name",
      column_name: "interaction_name",
      sqlite_type: "TEXT",
      postgres_type: "TEXT",
      nullable: false,
      is_primary_key: false,
    },
    {
      property_name: "user_id",
      column_name: "user_id",
      sqlite_type: "TEXT",
      postgres_type: "TEXT",
      nullable: true,
      is_primary_key: false,
    },
    {
      property_name: "payload_json",
      column_name: "payload_json",
      sqlite_type: "TEXT",
      postgres_type: "TEXT",
      nullable: true,
      is_primary_key: false,
    },
    {
      property_name: "created_at",
      column_name: "created_at",
      sqlite_type: "INTEGER",
      postgres_type: "BIGINT",
      nullable: false,
      is_primary_key: false,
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
  }
}

///|
/// Compiles a validated `@core.Schema` into an acyclic `EntityToTableMap`.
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
          fk_column="fk_" + rel.source_property + "_id",
        )
      @core.Cardinality::OneToMany =>
        RelationLayout::InlineForeignKey(
          host_entity=rel.target,
          fk_column="fk_" + rel.target_property + "_id",
        )
      @core.Cardinality::ManyToMany =>
        RelationLayout::JoinTable(
          table_name="rel_" + rel.name,
          source_column="source_id",
          target_column="target_id",
        )
    }
    relations.set(rel.name, {
      relation_name: rel.name,
      source_entity: rel.source,
      source_property: rel.source_property,
      target_entity: rel.target,
      target_property: rel.target_property,
      cardinality: rel.cardinality,
      layout,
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
