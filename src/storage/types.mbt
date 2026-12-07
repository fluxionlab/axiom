///|
/// Structured errors raised by `ERStorage` mapping, compilation, and execution.
#derive(Eq, Debug)
pub(all) suberror StorageError {
  UnknownEntity(String)
  UnknownProperty(entity~ : String, property~ : String)
  UnknownRelation(owner~ : String, relation~ : String)
  RecordNotFound(entity~ : String, id~ : String)
  UniqueConstraintViolation(
    entity~ : String,
    constraint~ : String,
    violation_code~ : String?,
    message~ : String,
  )
  NonNullConstraintViolation(
    entity~ : String,
    constraint~ : String,
    property~ : String,
    violation_code~ : String?,
    message~ : String,
  )
  Driver(@driver.DriverError)
  InvalidRecord(String)
  InvalidQuery(String)
  Unsupported(String)
}

///|
/// Leaf-level hydrated related entity record (acyclic by construction for Perceus safety).
#derive(Eq, Debug)
pub(all) struct RelatedRecord {
  fields : Map[String, @driver.SqlValue]
}

///|
pub fn RelatedRecord::new(
  fields~ : Map[String, @driver.SqlValue] = Map([]),
) -> RelatedRecord {
  { fields, }
}

///|
pub fn RelatedRecord::get(
  self : RelatedRecord,
  key : String,
) -> @driver.SqlValue? {
  self.fields.get(key)
}

///|
pub fn RelatedRecord::id(self : RelatedRecord) -> String? {
  match self.fields.get("id") {
    Some(@driver.SqlValue::Text(s)) => Some(s)
    Some(@driver.SqlValue::Int(i)) => Some(i.to_string())
    _ => None
  }
}

///|
pub fn RelatedRecord::clone(self : RelatedRecord) -> RelatedRecord {
  let copy : Map[String, @driver.SqlValue] = Map([])
  self.fields.each(fn(k, v) { copy.set(k, v) })
  { fields: copy, }
}

///|
/// Hydrated relation payload attached to a queried `Record`.
#derive(Eq, Debug)
pub(all) enum HydratedRelation {
  One(RelatedRecord?)
  Many(Array[RelatedRecord])
}

///|
fn clone_hydrated_relation(rel : HydratedRelation) -> HydratedRelation {
  match rel {
    HydratedRelation::One(opt) =>
      HydratedRelation::One(opt.map(fn(r) { r.clone() }))
    HydratedRelation::Many(items) =>
      HydratedRelation::Many(items.map(fn(r) { r.clone() }))
  }
}

///|
/// Logical entity record represented as scalar field values plus optional hydrated relations.
#derive(Eq, Debug)
pub(all) struct Record {
  fields : Map[String, @driver.SqlValue]
  relations : Map[String, HydratedRelation]
}

///|
pub fn Record::new(
  fields~ : Map[String, @driver.SqlValue] = Map([]),
  relations~ : Map[String, HydratedRelation] = Map([]),
) -> Record {
  { fields, relations, }
}

///|
pub fn Record::get(self : Record, key : String) -> @driver.SqlValue? {
  self.fields.get(key)
}

///|
pub fn Record::get_relation(self : Record, key : String) -> HydratedRelation? {
  self.relations.get(key)
}

///|
pub fn Record::get_related_one(self : Record, key : String) -> RelatedRecord? {
  match self.relations.get(key) {
    Some(HydratedRelation::One(rec)) => rec
    _ => None
  }
}

///|
pub fn Record::get_related_many(
  self : Record,
  key : String,
) -> Array[RelatedRecord]? {
  match self.relations.get(key) {
    Some(HydratedRelation::Many(recs)) => Some(recs)
    _ => None
  }
}

///|
pub fn Record::id(self : Record) -> String? {
  match self.fields.get("id") {
    Some(@driver.SqlValue::Text(s)) => Some(s)
    Some(@driver.SqlValue::Int(i)) => Some(i.to_string())
    _ => None
  }
}

///|
pub fn Record::clone(self : Record) -> Record {
  let copy_fields : Map[String, @driver.SqlValue] = Map([])
  self.fields.each(fn(k, v) { copy_fields.set(k, v) })
  let copy_rels : Map[String, HydratedRelation] = Map([])
  self.relations.each(fn(k, v) { copy_rels.set(k, clone_hydrated_relation(v)) })
  { fields: copy_fields, relations: copy_rels, }
}

///|
/// Mutation event emitted by `ERStorage` write operations with exact before/after snapshots.
#derive(Eq, Debug)
pub(all) struct RecordMutationEvent {
  kind : @core.MutationEventKind
  record_name : String
  record_id : String
  record : Record?
  old_record : Record?
  changed_keys : Array[String]
}

///|
pub fn RecordMutationEvent::new(
  kind~ : @core.MutationEventKind,
  record_name~ : String,
  record_id~ : String,
  record~ : Record? = None,
  old_record~ : Record? = None,
  changed_keys~ : Array[String] = [],
) -> RecordMutationEvent {
  { kind, record_name, record_id, record, old_record, changed_keys, }
}

///|
/// Parameterized filter expression compiled to SQL `WHERE` clauses (including `IN` and correlated `EXISTS`).
#derive(Eq, Debug)
pub(all) enum MatchExp {
  All
  Eq(String, @driver.SqlValue)
  Ne(String, @driver.SqlValue)
  Gt(String, @driver.SqlValue)
  Gte(String, @driver.SqlValue)
  Lt(String, @driver.SqlValue)
  Lte(String, @driver.SqlValue)
  IsNull(String)
  IsNotNull(String)
  In(String, Array[@driver.SqlValue])
  RelationMatch(String, MatchExp)
  And(MatchExp, MatchExp)
  Or(MatchExp, MatchExp)
  Not(MatchExp)
}

///|
/// One-level relation hydration descriptor inside `AttributeQuery::Tree`.
#derive(Eq, Debug)
pub(all) struct RelationQuery {
  property : String
  fields : Array[String]
  match_exp : MatchExp
}

///|
pub fn RelationQuery::new(
  property : String,
  fields~ : Array[String] = ["*"],
  match_exp~ : MatchExp = MatchExp::All,
) -> RelationQuery {
  { property, fields, match_exp, }
}

///|
/// Projection and one-level relation hydration selector for entity queries.
#derive(Eq, Debug)
pub(all) enum AttributeQuery {
  All
  Fields(Array[String])
  Tree(fields~ : Array[String], relations~ : Array[RelationQuery])
}

///|
/// Specifies how a single relation endpoint is bound, created, rebound, or unlinked
/// during `create_with_relations*` or `update_with_relations*`.
#derive(Eq, Debug)
pub(all) enum RelationWriteOp {
  LinkId(id~ : String, properties~ : Map[String, @driver.SqlValue])
  LinkManyIds(Array[(String, Map[String, @driver.SqlValue])])
  CreateNested(node_index~ : Int32, properties~ : Map[String, @driver.SqlValue])
  CreateNestedMany(Array[(Int32, Map[String, @driver.SqlValue])])
  Unlink
}

///|
pub fn RelationWriteOp::link(
  id : String,
  properties~ : Map[String, @driver.SqlValue] = Map([]),
) -> RelationWriteOp {
  RelationWriteOp::LinkId(id~, properties~)
}

///|
pub fn RelationWriteOp::link_many(ids : Array[String]) -> RelationWriteOp {
  RelationWriteOp::LinkManyIds(ids.map(fn(id) { (id, Map([])) }))
}

///|
pub fn RelationWriteOp::link_many_with_props(
  entries : Array[(String, Map[String, @driver.SqlValue])],
) -> RelationWriteOp {
  RelationWriteOp::LinkManyIds(entries)
}

///|
pub fn RelationWriteOp::create_nested(
  node_index : Int32,
  properties~ : Map[String, @driver.SqlValue] = Map([]),
) -> RelationWriteOp {
  RelationWriteOp::CreateNested(node_index~, properties~)
}

///|
pub fn RelationWriteOp::create_nested_many(
  entries : Array[(Int32, Map[String, @driver.SqlValue])],
) -> RelationWriteOp {
  RelationWriteOp::CreateNestedMany(entries)
}

///|
/// A single node in an acyclic Arena-encoded nested entity write tree.
#derive(Eq, Debug)
pub(all) struct NestedWriteNode {
  fields : Map[String, @driver.SqlValue]
  relations : Map[String, RelationWriteOp]
}

///|
pub fn NestedWriteNode::new(
  fields~ : Map[String, @driver.SqlValue] = Map([]),
  relations~ : Map[String, RelationWriteOp] = Map([]),
) -> NestedWriteNode {
  { fields, relations, }
}

///|
/// Acyclic Arena representation of an entity create/update payload with arbitrary-depth nested relations.
#derive(Eq, Debug)
pub(all) struct WriteWithRelations {
  fields : Map[String, @driver.SqlValue]
  relations : Map[String, RelationWriteOp]
  nested_nodes : Array[NestedWriteNode]
}

///|
pub fn WriteWithRelations::new(
  fields~ : Map[String, @driver.SqlValue] = Map([]),
  relations~ : Map[String, RelationWriteOp] = Map([]),
  nested_nodes~ : Array[NestedWriteNode] = [],
) -> WriteWithRelations {
  { fields, relations, nested_nodes, }
}

///|
pub fn WriteWithRelations::add_nested(
  self : WriteWithRelations,
  node : NestedWriteNode,
) -> Int32 {
  let idx = self.nested_nodes.length()
  self.nested_nodes.push(node)
  idx
}
