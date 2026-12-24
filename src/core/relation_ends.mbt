///|
/// A property of an entity that leads along a relation.
#derive(Eq, Debug)
pub(all) struct RelationEnd {
  relation : String
  /// The entity the relation is declared on at this end.
  entity : String
  property : String
  /// The entity the relation is declared on at the other end.
  leads_to : String
  /// Whether `entity` is the source of the relation.
  from_source : Bool
  is_to_many : Bool
}

///|
/// For each entity the one that stands for its table. Entities share a table where one is a view or an
/// input of the other, however many lie between them. Storage knows a relation by its property under
/// every name of the table, whichever of them it is declared on.
pub fn Schema::entity_tables(self : Schema) -> Map[String, String] {
  let entities : Map[String, Entity] = Map([])
  for entity in self.entities {
    entities[entity.name] = entity
  }
  record_roots(entities.keys(), entity_wholes(entities))
}

///|
/// The properties by which `self` is known, given the `Schema::entity_tables` of its schema. A relation
/// of a table to itself that has the same property at both ends is known by its source.
pub fn Relation::ends(
  self : Relation,
  tables : Map[String, String],
) -> Array[RelationEnd] {
  let source : RelationEnd = {
    relation: self.name,
    entity: self.source,
    property: self.source_property,
    leads_to: self.target,
    from_source: true,
    is_to_many: self.cardinality is (OneToMany | ManyToMany),
  }
  if self.source_property == self.target_property &&
    tables.get_or_default(self.source, self.source) ==
    tables.get_or_default(self.target, self.target) {
    return [source]
  }
  [
    source,
    {
      relation: self.name,
      entity: self.target,
      property: self.target_property,
      leads_to: self.source,
      from_source: false,
      is_to_many: self.cardinality is (ManyToOne | ManyToMany),
    },
  ]
}
