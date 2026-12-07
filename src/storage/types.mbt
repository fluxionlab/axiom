///|
/// Structured errors raised by `ERStorage` mapping, compilation, and execution.
#derive(Eq, Debug)
pub(all) suberror StorageError {
  UnknownEntity(String)
  UnknownProperty(entity~ : String, property~ : String)
  RecordNotFound(entity~ : String, id~ : String)
  Driver(@driver.DriverError)
  InvalidRecord(String)
  InvalidQuery(String)
  Unsupported(String)
}

///|
/// Logical entity record represented as a field map of SQL values.
#derive(Eq, Debug)
pub(all) struct Record {
  fields : Map[String, @driver.SqlValue]
}

///|
pub fn Record::new(fields~ : Map[String, @driver.SqlValue] = Map([])) -> Record {
  { fields, }
}

///|
pub fn Record::get(self : Record, key : String) -> @driver.SqlValue? {
  self.fields.get(key)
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
  let copy : Map[String, @driver.SqlValue] = Map([])
  self.fields.each(fn(k, v) { copy.set(k, v) })
  { fields: copy, }
}

///|
/// Mutation event emitted by `ERStorage` write operations with before/after snapshots.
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
/// Parameterized filter expression compiled to SQL `WHERE` clauses.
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
  And(MatchExp, MatchExp)
  Or(MatchExp, MatchExp)
  Not(MatchExp)
}

///|
/// Projection selector for entity queries.
#derive(Eq, Debug)
pub(all) enum AttributeQuery {
  All
  Fields(Array[String])
}
