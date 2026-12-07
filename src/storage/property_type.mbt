///|
/// Context passed to a custom property type's parameterized match operator compiler.
#derive(Eq, Debug)
pub(all) struct PropertyTypeMatchContext {
  entity_name : String
  property_name : String
  type_name : String
  column_sql : String
  dialect : @driver.Dialect
  op : String
  value : @driver.SqlValue
  first_param_index : Int32
}

///|
/// Returns the dialect-appropriate SQL placeholder for the `param_offset`-th
/// parameter (0-based) emitted by this custom match operator.
pub fn PropertyTypeMatchContext::placeholder(
  self : PropertyTypeMatchContext,
  param_offset : Int32,
) -> String {
  self.dialect.placeholder(self.first_param_index + param_offset)
}

///|
/// Parameterized SQL fragment and bound parameters returned by a custom match operator compiler.
#derive(Eq, Debug)
pub(all) struct CompiledCustomMatch {
  sql : String
  params : Array[@driver.SqlValue]
}

///|
pub fn CompiledCustomMatch::new(
  sql : String,
  params~ : Array[@driver.SqlValue] = [],
) -> CompiledCustomMatch {
  { sql, params, }
}

///|
/// Per-type codec and explicit parameterized match operator table for a custom `PropertyKind::Custom`.
/// Both `to_db` and `from_db` must be provided together, or both omitted (opaque pass-through);
/// half-wired codecs are rejected at construction and registration time.
pub struct PropertyTypeCodec {
  type_name : String
  to_db : ((@driver.SqlValue, @driver.Dialect) -> @driver.SqlValue raise StorageError)?
  from_db : ((@driver.SqlValue, @driver.Dialect) -> @driver.SqlValue raise StorageError)?
  match_ops : Map[
    String,
    (PropertyTypeMatchContext) -> CompiledCustomMatch raise StorageError,
  ]
}

///|
fn validate_property_type_codec(
  codec : PropertyTypeCodec,
) -> Unit raise StorageError {
  if codec.type_name.length() == 0 {
    raise StorageError::InvalidRecord(
      "custom property type name must not be empty",
    )
  }
  if @core.is_reserved_property_type_name(codec.type_name) {
    raise StorageError::InvalidRecord(
      "custom property type name '" +
      codec.type_name +
      "' collides with a reserved built-in property type",
    )
  }
  let has_to = codec.to_db is Some(_)
  let has_from = codec.from_db is Some(_)
  if has_to != has_from {
    raise StorageError::InvalidRecord(
      "custom property type '" +
      codec.type_name +
      "' registers only one of to_db/from_db; provide both codecs or neither",
    )
  }
}

///|
/// Constructs and validates a `PropertyTypeCodec`.
/// Rejects empty/reserved type names and half-wired codecs (`to_db` without `from_db` or vice versa).
pub fn PropertyTypeCodec::new(
  type_name : String,
  to_db~ : ((@driver.SqlValue, @driver.Dialect) -> @driver.SqlValue raise StorageError)? = None,
  from_db~ : ((@driver.SqlValue, @driver.Dialect) -> @driver.SqlValue raise StorageError)? = None,
  match_ops~ : Map[
    String,
    (PropertyTypeMatchContext) -> CompiledCustomMatch raise StorageError,
  ] = Map([]),
) -> PropertyTypeCodec raise StorageError {
  let ops_copy : Map[
    String,
    (PropertyTypeMatchContext) -> CompiledCustomMatch raise StorageError,
  ] = Map([])
  match_ops.each(fn(k, v) { ops_copy.set(k, v) })
  let codec : PropertyTypeCodec = {
    type_name,
    to_db,
    from_db,
    match_ops: ops_copy,
  }
  validate_property_type_codec(codec)
  codec
}

///|
/// Immutable per-instance registry of custom `PropertyTypeCodec` bindings injected into `ERStorage`.
/// Never uses global mutable state.
pub struct PropertyTypeRegistry {
  priv codecs : Map[String, PropertyTypeCodec]
}

///|
/// Returns an empty `PropertyTypeRegistry`.
pub fn PropertyTypeRegistry::empty() -> PropertyTypeRegistry {
  { codecs: Map([]), }
}

///|
/// Returns a new `PropertyTypeRegistry` with `codec` registered.
/// Rejects half-wired codecs and duplicate registrations for the same `type_name`.
pub fn PropertyTypeRegistry::register(
  self : PropertyTypeRegistry,
  codec : PropertyTypeCodec,
) -> PropertyTypeRegistry raise StorageError {
  validate_property_type_codec(codec)
  if self.codecs.contains(codec.type_name) {
    raise StorageError::InvalidRecord(
      "custom property type '" +
      codec.type_name +
      "' is already registered in this PropertyTypeRegistry",
    )
  }
  let next : Map[String, PropertyTypeCodec] = Map([])
  self.codecs.each(fn(k, v) { next.set(k, v) })
  next.set(codec.type_name, codec)
  { codecs: next, }
}

///|
/// Looks up a registered `PropertyTypeCodec` by logical `type_name`.
pub fn PropertyTypeRegistry::get(
  self : PropertyTypeRegistry,
  type_name : String,
) -> PropertyTypeCodec? {
  self.codecs.get(type_name)
}

///|
/// Returns true if `type_name` is registered in this registry.
pub fn PropertyTypeRegistry::has(
  self : PropertyTypeRegistry,
  type_name : String,
) -> Bool {
  self.codecs.contains(type_name)
}
