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
    | "bytes" => true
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
  args : Json?
}

///|
pub fn CustomPropertyTypeDesc::new(
  name : String,
  sqlite_type~ : String,
  postgres_type~ : String,
  args~ : Json? = None,
) -> CustomPropertyTypeDesc {
  { name, sqlite_type, postgres_type, args, }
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
#derive(Eq, Debug)
pub(all) enum DefaultValueSpec {
  Literal(Json)
  NowMs
  NamedGenerator(String)
}

///|
/// Immutable property declaration on an `Entity` or `Relation`.
#derive(Eq, Debug)
pub(all) struct Property {
  name : String
  kind : PropertyKind
  collection : Bool
  nullable : Bool
  default_value : DefaultValueSpec?
  computed_expr : String?
  computation : ComputationSpec?
}

///|
pub fn Property::new(
  name : String,
  kind : PropertyKind,
  collection~ : Bool = false,
  nullable~ : Bool = true,
  default_value~ : DefaultValueSpec? = None,
  computed_expr~ : String? = None,
  computation~ : ComputationSpec? = None,
) -> Property {
  {
    name,
    kind,
    collection,
    nullable,
    default_value,
    computed_expr,
    computation,
  }
}

///|
pub fn Property::string(
  name : String,
  nullable~ : Bool = true,
  default_value~ : DefaultValueSpec? = None,
  computation~ : ComputationSpec? = None,
) -> Property {
  Property::new(
    name,
    PropertyKind::Scalar(ScalarType::String),
    nullable~,
    default_value~,
    computation~,
  )
}

///|
pub fn Property::int(
  name : String,
  nullable~ : Bool = true,
  default_value~ : DefaultValueSpec? = None,
  computation~ : ComputationSpec? = None,
) -> Property {
  Property::new(
    name,
    PropertyKind::Scalar(ScalarType::Int),
    nullable~,
    default_value~,
    computation~,
  )
}

///|
pub fn Property::float(
  name : String,
  nullable~ : Bool = true,
  default_value~ : DefaultValueSpec? = None,
  computation~ : ComputationSpec? = None,
) -> Property {
  Property::new(
    name,
    PropertyKind::Scalar(ScalarType::Float),
    nullable~,
    default_value~,
    computation~,
  )
}

///|
pub fn Property::boolean(
  name : String,
  nullable~ : Bool = true,
  default_value~ : DefaultValueSpec? = None,
  computation~ : ComputationSpec? = None,
) -> Property {
  Property::new(
    name,
    PropertyKind::Scalar(ScalarType::Boolean),
    nullable~,
    default_value~,
    computation~,
  )
}

///|
pub fn Property::timestamp(
  name : String,
  nullable~ : Bool = true,
  default_value~ : DefaultValueSpec? = None,
  computation~ : ComputationSpec? = None,
) -> Property {
  Property::new(
    name,
    PropertyKind::Scalar(ScalarType::Timestamp),
    nullable~,
    default_value~,
    computation~,
  )
}

///|
pub fn Property::json(
  name : String,
  nullable~ : Bool = true,
  default_value~ : DefaultValueSpec? = None,
  computation~ : ComputationSpec? = None,
) -> Property {
  Property::new(
    name,
    PropertyKind::JsonObject,
    nullable~,
    default_value~,
    computation~,
  )
}

///|
pub fn Property::id(
  name : String,
  nullable~ : Bool = true,
  default_value~ : DefaultValueSpec? = None,
) -> Property {
  Property::new(
    name,
    PropertyKind::Scalar(ScalarType::Id),
    nullable~,
    default_value~,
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
) -> Property {
  Property::new(
    name,
    PropertyKind::Custom(desc),
    collection~,
    nullable~,
    default_value~,
    computation~,
  )
}

///|
/// Returns true if this property is derived (owned by a reactive computation or row-local computed expression).
pub fn Property::is_derived(self : Property) -> Bool {
  self.computation is Some(_) || self.computed_expr is Some(_)
}
