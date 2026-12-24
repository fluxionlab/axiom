///|
/// Built-in scalar logical property types supported by Axiom.
#derive(Eq, Debug)
pub(all) enum ScalarType {
  String
  Int
  Float
  Boolean
  Timestamp
  Id
  Json
  Bytes
  Decimal(precision~ : Int32, scale~ : Int32)
}

///|
pub fn ScalarType::as_str(self : ScalarType) -> String {
  match self {
    String => "string"
    Int => "int"
    Float => "float"
    Boolean => "boolean"
    Timestamp => "timestamp"
    Id => "id"
    Json => "json"
    Bytes => "bytes"
    Decimal(precision~, scale~) => "decimal(\{precision},\{scale})"
  }
}

///|
/// Checks whether `name` collides with a built-in scalar type or reserved `pk` type name.
pub fn is_reserved_property_type_name(name : String) -> Bool {
  match name {
    "pk"
    | "string"
    | "int"
    | "float"
    | "number"
    | "boolean"
    | "timestamp"
    | "id"
    | "json"
    | "object"
    | "bytes"
    | "decimal" => true
    _ => false
  }
}

///|
/// Declarative descriptor for an extended custom property type (e.g. vector, decimal, enum).
/// Dialect column mapping and codec live in `storage`; `core` holds pure immutable metadata.
#derive(Eq, Debug)
pub(all) struct CustomPropertyTypeDesc {
  name : String
  sqlite_type : String
  postgres_type : String
  args : JsonLiteral?
}

///|
pub fn CustomPropertyTypeDesc::new(
  name : String,
  sqlite_type~ : String,
  postgres_type~ : String,
  args~ : Json? = None,
) -> CustomPropertyTypeDesc {
  { name, sqlite_type, postgres_type, args: args.map(JsonLiteral::new), }
}

///|
/// Logical property kind: built-in scalar, structured JSON object, or custom property type.
#derive(Eq, Debug)
pub(all) enum PropertyKind {
  Scalar(ScalarType)
  JsonObject
  Custom(CustomPropertyTypeDesc)
}

///|
/// Declarative default value specification for a property or dictionary.
///
/// - `Literal`: the literal value, applied to a new row whose writer leaves the
///   key out (by the storage layer, on every insert), and to existing rows by
///   schema migration backfill.
/// - `NowMs`: the clock value of the write, applied to a new row whose writer
///   leaves the key out. Every row insert of the runtime resolves it, to:
///   - the dispatch's `now_ms`, for rows inserted by an interaction dispatch,
///     including a dispatch inside a business transaction;
///   - the operation's time, for rows inserted by an operation that accepts a
///     caller `now_ms` or spans several transactions (entity retention
///     maintenance, a due-trigger drain, external process settlement, a
///     scheduled trigger run): the caller's `now_ms`, or else the clock as read
///     once when the operation starts, shared by all of its transactions;
///   - otherwise, the `Controller` clock as read when the transaction started.
///
///   A supplied value, explicit `Null` included, is kept. On a concrete input of
///   a merged record, the input's own declaration of the property takes
///   precedence over the merged record's common declaration, as for `Literal`.
///   The storage layer has no clock, so the runtime resolves it before the
///   insert. Schema migration backfills existing rows with the migration clock.
///
/// Rows that exist when the column is added can be given a value by a function instead:
/// `Property::backfilled_by`.
#derive(Eq, Debug)
pub(all) enum DefaultValueSpec {
  Literal(JsonLiteral)
  NowMs
}

///|
pub fn DefaultValueSpec::literal(value : Json) -> DefaultValueSpec {
  DefaultValueSpec::Literal(JsonLiteral::new(value))
}

///|
/// Property declaration on an `Entity` or `Relation`.
#derive(Eq, Debug)
pub(all) struct Property {
  name : String
  kind : PropertyKind
  collection : Bool
  nullable : Bool
  default_value : DefaultValueSpec?
  computation : ComputationSpec?
  sensitivity : FieldSensitivity
  storage_mode : StorageMode
  join_key : JoinKeySpec?
  computation_version : String?
  /// Names the function that gives the rows that exist when a migration adds this column their
  /// value (`Property::backfilled_by`). Nothing but that migration goes by it.
  backfill_generator : String?
}

///|
pub fn Property::new(
  name : String,
  kind : PropertyKind,
  collection~ : Bool = false,
  nullable~ : Bool = true,
  default_value~ : DefaultValueSpec? = None,
  computation~ : ComputationSpec? = None,
  sensitivity~ : FieldSensitivity = FieldSensitivity::Public,
  storage_mode~ : StorageMode = StorageMode::Inline,
  join_key~ : JoinKeySpec? = None,
  computation_version~ : String? = None,
) -> Property {
  {
    name,
    kind,
    collection,
    nullable,
    default_value,
    computation,
    sensitivity,
    storage_mode,
    join_key,
    computation_version,
    backfill_generator: None,
  }
}

///|
/// The property, with the function a migration that adds its column calls for each row that is
/// there: the one registered under `generator` in `MigrationHandlers.default_generators`. It is
/// used in place of the `default_value`, which stays what a new row without a value gets. A row
/// that is made later never gets its value from the function, and once the column is there the
/// declaration has no more to do. A column that another declaration writes, or that is part of
/// the `identity` of its entity, is refused by `Schema::compile`.
pub fn Property::backfilled_by(self : Property, generator : String) -> Property {
  { ..self, backfill_generator: Some(generator), }
}

///|
pub fn Property::string(
  name : String,
  nullable~ : Bool = true,
  default_value~ : DefaultValueSpec? = None,
  computation~ : ComputationSpec? = None,
  sensitivity~ : FieldSensitivity = FieldSensitivity::Public,
  storage_mode~ : StorageMode = StorageMode::Inline,
) -> Property {
  Property::new(
    name,
    PropertyKind::Scalar(ScalarType::String),
    nullable~,
    default_value~,
    computation~,
    sensitivity~,
    storage_mode~,
  )
}

///|
pub fn Property::int(
  name : String,
  nullable~ : Bool = true,
  default_value~ : DefaultValueSpec? = None,
  computation~ : ComputationSpec? = None,
  sensitivity~ : FieldSensitivity = FieldSensitivity::Public,
  storage_mode~ : StorageMode = StorageMode::Inline,
) -> Property {
  Property::new(
    name,
    PropertyKind::Scalar(ScalarType::Int),
    nullable~,
    default_value~,
    computation~,
    sensitivity~,
    storage_mode~,
  )
}

///|
pub fn Property::float(
  name : String,
  nullable~ : Bool = true,
  default_value~ : DefaultValueSpec? = None,
  computation~ : ComputationSpec? = None,
  sensitivity~ : FieldSensitivity = FieldSensitivity::Public,
  storage_mode~ : StorageMode = StorageMode::Inline,
) -> Property {
  Property::new(
    name,
    PropertyKind::Scalar(ScalarType::Float),
    nullable~,
    default_value~,
    computation~,
    sensitivity~,
    storage_mode~,
  )
}

///|
pub fn Property::decimal(
  name : String,
  precision~ : Int32 = 18,
  scale~ : Int32 = 2,
  nullable~ : Bool = true,
  default_value~ : DefaultValueSpec? = None,
  computation~ : ComputationSpec? = None,
  sensitivity~ : FieldSensitivity = FieldSensitivity::Public,
  storage_mode~ : StorageMode = StorageMode::Inline,
) -> Property {
  Property::new(
    name,
    PropertyKind::Scalar(ScalarType::Decimal(precision~, scale~)),
    nullable~,
    default_value~,
    computation~,
    sensitivity~,
    storage_mode~,
  )
}

///|
pub fn Property::boolean(
  name : String,
  nullable~ : Bool = true,
  default_value~ : DefaultValueSpec? = None,
  computation~ : ComputationSpec? = None,
  sensitivity~ : FieldSensitivity = FieldSensitivity::Public,
  storage_mode~ : StorageMode = StorageMode::Inline,
) -> Property {
  Property::new(
    name,
    PropertyKind::Scalar(ScalarType::Boolean),
    nullable~,
    default_value~,
    computation~,
    sensitivity~,
    storage_mode~,
  )
}

///|
pub fn Property::timestamp(
  name : String,
  nullable~ : Bool = true,
  default_value~ : DefaultValueSpec? = None,
  computation~ : ComputationSpec? = None,
  sensitivity~ : FieldSensitivity = FieldSensitivity::Public,
  storage_mode~ : StorageMode = StorageMode::Inline,
) -> Property {
  Property::new(
    name,
    PropertyKind::Scalar(ScalarType::Timestamp),
    nullable~,
    default_value~,
    computation~,
    sensitivity~,
    storage_mode~,
  )
}

///|
pub fn Property::json(
  name : String,
  nullable~ : Bool = true,
  default_value~ : DefaultValueSpec? = None,
  computation~ : ComputationSpec? = None,
  sensitivity~ : FieldSensitivity = FieldSensitivity::Public,
  storage_mode~ : StorageMode = StorageMode::Inline,
) -> Property {
  Property::new(
    name,
    PropertyKind::JsonObject,
    nullable~,
    default_value~,
    computation~,
    sensitivity~,
    storage_mode~,
  )
}

///|
pub fn Property::bytes(
  name : String,
  nullable~ : Bool = true,
  default_value~ : DefaultValueSpec? = None,
  computation~ : ComputationSpec? = None,
  sensitivity~ : FieldSensitivity = FieldSensitivity::Public,
  storage_mode~ : StorageMode = StorageMode::Inline,
) -> Property {
  Property::new(
    name,
    PropertyKind::Scalar(ScalarType::Bytes),
    nullable~,
    default_value~,
    computation~,
    sensitivity~,
    storage_mode~,
  )
}

///|
pub fn Property::id(
  name : String,
  nullable~ : Bool = true,
  default_value~ : DefaultValueSpec? = None,
  sensitivity~ : FieldSensitivity = FieldSensitivity::Public,
) -> Property {
  Property::new(
    name,
    PropertyKind::Scalar(ScalarType::Id),
    nullable~,
    default_value~,
    sensitivity~,
  )
}

///|
pub fn Property::custom(
  name : String,
  desc : CustomPropertyTypeDesc,
  collection~ : Bool = false,
  nullable~ : Bool = true,
  default_value~ : DefaultValueSpec? = None,
  computation~ : ComputationSpec? = None,
  sensitivity~ : FieldSensitivity = FieldSensitivity::Public,
  storage_mode~ : StorageMode = StorageMode::Inline,
) -> Property {
  Property::new(
    name,
    PropertyKind::Custom(desc),
    collection~,
    nullable~,
    default_value~,
    computation~,
    sensitivity~,
    storage_mode~,
  )
}

///|
/// Returns true if this property is derived (owned by a reactive computation).
pub fn Property::is_derived(self : Property) -> Bool {
  self.computation is Some(_)
}
