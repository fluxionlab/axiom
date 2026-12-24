///|
/// Maximum integer representable losslessly as an IEEE-754 double (`2^53 - 1`).
let max_safe_json_int64 : Int64 = 9007199254740991L

///|
/// Minimum integer representable losslessly as an IEEE-754 double (`-(2^53 - 1)`).
let min_safe_json_int64 : Int64 = -9007199254740991L

///|
/// Maximum signed 64-bit integer (`2^63 - 1`).
let max_int64_value : Int64 = 9223372036854775807L

///|
/// Minimum signed 64-bit integer (`-2^63`).
let min_int64_value : Int64 = -9223372036854775807L - 1L

///|
/// Controls how 64-bit integer values (`SqlValue::Int`) are encoded into JSON.
/// - `SafeOrString` (default): values within `[-(2^53 - 1), 2^53 - 1]` emit JSON numbers;
///   values outside the IEEE-754 safe integer range emit exact decimal strings.
/// - `AlwaysString`: all `Int64` values emit exact decimal strings.
/// - `LossyNumber`: all `Int64` values emit JSON numbers (`Double`).
#derive(Eq, Debug)
pub(all) enum Int64JsonMode {
  SafeOrString
  AlwaysString
  LossyNumber
}

///|
/// Controls how fixed-point decimal values (`SqlValue::Decimal`) are encoded into JSON.
/// - `AlwaysString` (default): lossless decimal string preserving declared scale.
/// - `Number`: JSON number preserving exact decimal representation when parseable.
#derive(Eq, Debug)
pub(all) enum DecimalJsonMode {
  AlwaysString
  Number
}

///|
/// Options controlling `encode_record_json` output representation.
#derive(Eq, Debug)
pub(all) struct RecordJsonEncodeOptions {
  int64_mode : Int64JsonMode
  decimal_mode : DecimalJsonMode
  include_relations : Bool
  include_null_fields : Bool
}

///|
pub fn RecordJsonEncodeOptions::new(
  int64_mode~ : Int64JsonMode = Int64JsonMode::SafeOrString,
  decimal_mode~ : DecimalJsonMode = DecimalJsonMode::AlwaysString,
  include_relations~ : Bool = true,
  include_null_fields~ : Bool = true,
) -> RecordJsonEncodeOptions {
  { int64_mode, decimal_mode, include_relations, include_null_fields, }
}

///|
pub fn RecordJsonEncodeOptions::default() -> RecordJsonEncodeOptions {
  RecordJsonEncodeOptions::new()
}

///|
/// Options controlling `decode_entity_fields_json` / `decode_entity_patch_json`.
#derive(Eq, Debug)
pub(all) struct JsonDecodeOptions {
  allow_unknown_fields : Bool
  require_non_null_fields : Bool
  allow_id_field : Bool
  accept_int64_strings : Bool
}

///|
pub fn JsonDecodeOptions::new(
  allow_unknown_fields~ : Bool = false,
  require_non_null_fields~ : Bool = false,
  allow_id_field~ : Bool = true,
  accept_int64_strings~ : Bool = true,
) -> JsonDecodeOptions {
  {
    allow_unknown_fields,
    require_non_null_fields,
    allow_id_field,
    accept_int64_strings,
  }
}

///|
pub fn JsonDecodeOptions::default() -> JsonDecodeOptions {
  JsonDecodeOptions::new()
}

///|
fn codec_bigint_pow10(exp : Int32) -> @bigint.BigInt {
  if exp <= 0 {
    return @bigint.BigInt::from_int(1)
  }
  let mut acc = @bigint.BigInt::from_int(1)
  let mut base = @bigint.BigInt::from_int(10)
  let mut e = exp
  while e > 0 {
    if (e & 1) == 1 {
      acc = acc * base
    }
    e = e >> 1
    if e > 0 {
      base = base * base
    }
  }
  acc
}

///|
/// Parses a strict signed decimal integer string (`^-?[0-9]+$`) in `[Int64::min, Int64::max]`.
fn parse_exact_int64_string(raw : String) -> Int64? {
  let chars = raw.to_array()
  let len = chars.length()
  if len == 0 {
    return None
  }
  let mut idx = 0
  let mut neg = false
  if chars[0] == '-' {
    neg = true
    idx = 1
  }
  if idx >= len {
    return None
  }
  let zero = @bigint.BigInt::from_int(0)
  let ten = @bigint.BigInt::from_int(10)
  let mut acc = zero
  while idx < len {
    let c = chars[idx]
    if c < '0' || c > '9' {
      return None
    }
    acc = acc * ten + @bigint.BigInt::from_int(c.to_int() - '0'.to_int())
    idx = idx + 1
  }
  let signed = if neg && acc != zero { -acc } else { acc }
  let max_bi = @bigint.BigInt::from_int64(max_int64_value)
  let min_bi = @bigint.BigInt::from_int64(min_int64_value)
  if signed > max_bi || signed < min_bi {
    return None
  }
  if signed == min_bi {
    return Some(min_int64_value)
  }
  let mag_str = if signed < zero {
    (-signed).to_string()
  } else {
    signed.to_string()
  }
  let mut res = 0L
  for ch in mag_str.to_array() {
    res = res * 10L + (ch.to_int() - '0'.to_int()).to_int64()
  }
  Some(if signed < zero { -res } else { res })
}

///|
/// Parses a JSON numeric representation (including optional scientific notation `e`/`E`)
/// into an exact `@core.DecimalValue` without intermediate float rounding.
fn parse_json_number_decimal(
  raw : String,
  field_name : String,
) -> @core.DecimalValue raise StorageError {
  let chars = raw.to_array()
  let len = chars.length()
  if len == 0 {
    raise StorageError::InvalidRecord(
      "field '" + field_name + "' has empty numeric decimal literal",
    )
  }
  let mut exp_pos = -1
  for i = 0; i < len; i = i + 1 {
    if chars[i] == 'e' || chars[i] == 'E' {
      if exp_pos >= 0 {
        raise StorageError::InvalidRecord(
          "field '" +
          field_name +
          "' has malformed scientific decimal literal '" +
          raw +
          "'",
        )
      }
      exp_pos = i
    }
  }
  if exp_pos < 0 {
    return @core.DecimalValue::from_string(raw) catch {
      err => raise decimal_from_decimal_err(err)
    }
  }
  let mantissa = raw[:exp_pos].to_owned()
  let exp_part = raw[exp_pos + 1:].to_owned()
  let base = @core.DecimalValue::from_string(mantissa) catch {
    err => raise decimal_from_decimal_err(err)
  }
  let exp_chars = exp_part.to_array()
  if exp_chars.length() == 0 {
    raise StorageError::InvalidRecord(
      "field '" +
      field_name +
      "' has missing exponent in decimal literal '" +
      raw +
      "'",
    )
  }
  let mut e_idx = 0
  let mut exp_neg = false
  if exp_chars[0] == '-' {
    exp_neg = true
    e_idx = 1
  } else if exp_chars[0] == '+' {
    e_idx = 1
  }
  if e_idx >= exp_chars.length() {
    raise StorageError::InvalidRecord(
      "field '" +
      field_name +
      "' has empty exponent in decimal literal '" +
      raw +
      "'",
    )
  }
  let mut exp_mag : Int32 = 0
  while e_idx < exp_chars.length() {
    let c = exp_chars[e_idx]
    if c < '0' || c > '9' {
      raise StorageError::InvalidRecord(
        "field '" +
        field_name +
        "' has invalid exponent character in decimal literal '" +
        raw +
        "'",
      )
    }
    exp_mag = exp_mag * 10 + (c.to_int() - '0'.to_int())
    if exp_mag > 120 {
      raise StorageError::InvalidRecord(
        "field '" +
        field_name +
        "' decimal exponent overflows supported range in '" +
        raw +
        "'",
      )
    }
    e_idx = e_idx + 1
  }
  let exp_val = if exp_neg { -exp_mag } else { exp_mag }
  if exp_val >= 0 {
    if exp_val >= base.scale {
      let shift = exp_val - base.scale
      let new_unscaled = base.unscaled * codec_bigint_pow10(shift)
      @core.DecimalValue::new(new_unscaled, 0) catch {
        err => raise decimal_from_decimal_err(err)
      }
    } else {
      @core.DecimalValue::new(base.unscaled, base.scale - exp_val) catch {
        err => raise decimal_from_decimal_err(err)
      }
    }
  } else {
    @core.DecimalValue::new(base.unscaled, base.scale + -exp_val) catch {
      err => raise decimal_from_decimal_err(err)
    }
  }
}

///|
fn encode_bytes_hex_lower(bs : Bytes) -> String {
  let digits = "0123456789abcdef".to_array()
  let buf = StringBuilder()
  for i = 0; i < bs.length(); i = i + 1 {
    let b = bs[i].to_int()
    buf.write_char(digits[(b >> 4) & 0x0f])
    buf.write_char(digits[b & 0x0f])
  }
  buf.to_string()
}

///|
fn decode_hex_bytes_strict(
  hex : String,
  field_name : String,
) -> Bytes raise StorageError {
  let chars = hex.to_array()
  if chars.length() % 2 != 0 {
    raise StorageError::InvalidRecord(
      "field '" + field_name + "' expects even-length hex string for Bytes",
    )
  }
  let out : Array[Byte] = []
  let mut i = 0
  while i < chars.length() {
    let hi = match parse_hex_nibble(chars[i]) {
      Some(v) => v
      None =>
        raise StorageError::InvalidRecord(
          "field '" + field_name + "' contains invalid hex character for Bytes",
        )
    }
    let lo = match parse_hex_nibble(chars[i + 1]) {
      Some(v) => v
      None =>
        raise StorageError::InvalidRecord(
          "field '" + field_name + "' contains invalid hex character for Bytes",
        )
    }
    out.push(((hi << 4) | lo).to_byte())
    i = i + 2
  }
  Bytes::from_array(out)
}

///|
fn validate_finite_json(
  val : Json,
  field_name : String,
) -> Unit raise StorageError {
  match val {
    Number(n, ..) =>
      if n.is_nan() || n.is_inf() {
        raise StorageError::InvalidRecord(
          "field '" + field_name + "' contains non-finite JSON number",
        )
      }
    Array(items) =>
      for item in items {
        validate_finite_json(item, field_name)
      }
    Object(map) =>
      for _, v in map {
        validate_finite_json(v, field_name)
      }
    _ => ()
  }
}

///|
fn parse_vector_custom_dimension(
  desc : @core.CustomPropertyTypeDesc,
) -> (Bool, Int32?) {
  let pg = desc.postgres_type.trim().to_lower()
  if !pg.has_prefix("vector") {
    return (false, None)
  }
  let rest = pg[6:].trim().to_owned()
  if rest.length() == 0 {
    return (true, None)
  }
  if rest.has_prefix("(") && rest.has_suffix(")") && rest.length() >= 3 {
    let inner = rest[1:rest.length() - 1].trim().to_owned()
    match parse_exact_int64_string(inner) {
      Some(d) if d > 0L && d <= 65535L => (true, Some(d.to_int()))
      _ => (true, None)
    }
  } else {
    (false, None)
  }
}

///|
fn decode_vector_array(
  arr : Array[Json],
  expected_dim : Int32?,
  field_name : String,
) -> String raise StorageError {
  if arr.length() == 0 {
    raise StorageError::InvalidRecord(
      "field '" + field_name + "' vector must not be empty",
    )
  }
  match expected_dim {
    Some(dim) if arr.length() != dim =>
      raise StorageError::InvalidRecord(
        "field '" +
        field_name +
        "' expects vector of dimension " +
        dim.to_string() +
        ", got " +
        arr.length().to_string(),
      )
    _ => ()
  }
  let parts : Array[String] = []
  for elem in arr {
    match elem {
      Number(n, repr~) => {
        if n.is_nan() || n.is_inf() {
          raise StorageError::InvalidRecord(
            "field '" + field_name + "' vector elements must be finite numbers",
          )
        }
        match repr {
          Some(r) if r.length() > 0 => parts.push(r)
          _ => parts.push(n.to_string())
        }
      }
      _ =>
        raise StorageError::InvalidRecord(
          "field '" + field_name + "' vector elements must be finite numbers",
        )
    }
  }
  "[" + parts.join(",") + "]"
}

///|
/// Collects all entity names reachable downward from `entity_name` (itself, `FilteredEntity`
/// base chain, and `MergedEntity` input entities).
fn collect_entity_downward_chain(
  schema : @core.Schema,
  entity_name : String,
) -> Array[String] {
  let out : Array[String] = []
  let visited : Map[String, Bool] = Map([])
  let queue : Array[String] = [entity_name]
  let mut head = 0
  while head < queue.length() {
    let cur = queue[head]
    head = head + 1
    if visited.contains(cur) {
      continue
    }
    visited.set(cur, true)
    out.push(cur)
    match schema.find_entity(cur) {
      Some(ent) => {
        match ent.filtered {
          Some(f) => queue.push(f.base_entity)
          None => ()
        }
        match ent.merged {
          Some(m) =>
            for inp in m.input_entities {
              queue.push(inp)
            }
          None => ()
        }
      }
      None => ()
    }
  }
  out
}

///|
/// Collects enclosing `MergedEntity` ancestors that include any entity in `seed_names`
/// as an input entity (without traversing sideways into sibling inputs).
fn collect_enclosing_merged_entities(
  schema : @core.Schema,
  seed_names : Array[String],
) -> Array[String] {
  let enclosing : Array[String] = []
  let seen : Map[String, Bool] = Map([])
  let frontier : Array[String] = seed_names.copy()
  let mut head = 0
  while head < frontier.length() {
    let cur = frontier[head]
    head = head + 1
    for ent in schema.entities {
      match ent.merged {
        Some(ms) =>
          if ms.input_entities.contains(cur) && !seen.contains(ent.name) {
            seen.set(ent.name, true)
            enclosing.push(ent.name)
            frontier.push(ent.name)
          }
        None => ()
      }
    }
  }
  enclosing
}

///|
/// Collects all relation names reachable downward from `relation_name`.
fn collect_relation_downward_chain(
  schema : @core.Schema,
  relation_name : String,
) -> Array[String] {
  let out : Array[String] = []
  let visited : Map[String, Bool] = Map([])
  let queue : Array[String] = [relation_name]
  let mut head = 0
  while head < queue.length() {
    let cur = queue[head]
    head = head + 1
    if visited.contains(cur) {
      continue
    }
    visited.set(cur, true)
    out.push(cur)
    match schema.find_relation(cur) {
      Some(rel) => {
        match rel.filtered {
          Some(f) => queue.push(f.base_relation)
          None => ()
        }
        match rel.merged {
          Some(m) =>
            for inp in m.input_relations {
              queue.push(inp)
            }
          None => ()
        }
      }
      None => ()
    }
  }
  out
}

///|
/// Collects enclosing `MergedRelation` ancestors for `seed_names`.
fn collect_enclosing_merged_relations(
  schema : @core.Schema,
  seed_names : Array[String],
) -> Array[String] {
  let enclosing : Array[String] = []
  let seen : Map[String, Bool] = Map([])
  let frontier : Array[String] = seed_names.copy()
  let mut head = 0
  while head < frontier.length() {
    let cur = frontier[head]
    head = head + 1
    for rel in schema.relations {
      match rel.merged {
        Some(ms) =>
          if ms.input_relations.contains(cur) && !seen.contains(rel.name) {
            seen.set(rel.name, true)
            enclosing.push(rel.name)
            frontier.push(rel.name)
          }
        None => ()
      }
    }
  }
  enclosing
}

///|
/// Collects all Pass 4 `@secret` and `@secretPii` columns for `record_name` (including
/// `FilteredEntity`/`MergedEntity` chains, enclosing `MergedEntity.common_properties`,
/// and an optional relation edge name).
fn collect_codec_secret_columns(
  schema : @core.Schema,
  record_name : String,
  relation_name~ : String? = None,
) -> Map[String, Bool] {
  let plan = schema.plan()
  let secret_set : Map[String, Bool] = Map([])
  let add_plan_secrets = fn(name : String) -> Unit {
    match plan.find_record_plan(name) {
      Some(rp) =>
        for col in rp.redacted_secret_columns {
          secret_set.set(col, true)
        }
      None => ()
    }
  }
  let add_entity_direct_secrets = fn(name : String) -> Unit {
    match schema.find_entity(name) {
      Some(ent) =>
        for p in ent.declared_properties() {
          if p.sensitivity.is_secret() {
            secret_set.set(p.name, true)
          }
        }
      None => ()
    }
  }
  let add_relation_direct_secrets = fn(name : String) -> Unit {
    match schema.find_relation(name) {
      Some(rel) =>
        for p in rel.declared_properties() {
          if p.sensitivity.is_secret() {
            secret_set.set(p.name, true)
          }
        }
      None => ()
    }
  }

  let ent_chain = collect_entity_downward_chain(schema, record_name)
  for ename in ent_chain {
    add_plan_secrets(ename)
    add_entity_direct_secrets(ename)
  }
  for enclosing_m in collect_enclosing_merged_entities(schema, ent_chain) {
    // Only take common/direct declarations on the enclosing MergedEntity,
    // without pulling unrelated sibling input entities' private columns.
    add_entity_direct_secrets(enclosing_m)
  }

  let rel_chain = collect_relation_downward_chain(schema, record_name)
  for rname in rel_chain {
    add_plan_secrets(rname)
    add_relation_direct_secrets(rname)
  }
  for enclosing_mr in collect_enclosing_merged_relations(schema, rel_chain) {
    add_relation_direct_secrets(enclosing_mr)
  }

  match relation_name {
    Some(rn) => {
      let edge_chain = collect_relation_downward_chain(schema, rn)
      for rname in edge_chain {
        add_plan_secrets(rname)
        add_relation_direct_secrets(rname)
      }
      for enclosing_mr in collect_enclosing_merged_relations(schema, edge_chain) {
        add_relation_direct_secrets(enclosing_mr)
      }
    }
    None => ()
  }
  secret_set
}

///|
/// Collects the effective property map (and ordered list + non-null constrained set) for an entity
/// or entity view (`FilteredEntity`, `MergedEntity`, or concrete member of a `MergedEntity`),
/// including inline foreign key properties contributed by relations without join-table properties.
fn collect_entity_properties_and_non_nulls(
  schema : @core.Schema,
  entity_name : String,
) -> (Map[String, @core.Property], Array[@core.Property], Map[String, Bool]) {
  let prop_map : Map[String, @core.Property] = Map([])
  let prop_list : Array[@core.Property] = []
  let non_null_set : Map[String, Bool] = Map([])

  let add_prop = fn(p : @core.Property) -> Unit {
    if !prop_map.contains(p.name) {
      prop_map.set(p.name, p)
      prop_list.push(p)
    }
  }

  let ent_chain = collect_entity_downward_chain(schema, entity_name)
  let enclosing_merged = collect_enclosing_merged_entities(schema, ent_chain)

  for ename in ent_chain {
    match schema.find_entity(ename) {
      Some(ent) => {
        for p in ent.declared_properties() {
          add_prop(p)
        }
        for nnc in ent.non_null_constraints {
          non_null_set.set(nnc.property, true)
        }
      }
      None => ()
    }
  }
  for mname in enclosing_merged {
    match schema.find_entity(mname) {
      Some(ent) => {
        for p in ent.declared_properties() {
          add_prop(p)
        }
        for nnc in ent.non_null_constraints {
          non_null_set.set(nnc.property, true)
        }
      }
      None => ()
    }
  }

  // Include inline foreign-key properties for relations hosted on this entity family.
  let owner_set : Map[String, Bool] = Map([])
  for ename in ent_chain {
    owner_set.set(ename, true)
  }
  for mname in enclosing_merged {
    owner_set.set(mname, true)
  }
  for rel in schema.relations {
    if rel.filtered is Some(_) || rel.merged is Some(_) {
      continue
    }
    if rel.cardinality == @core.Cardinality::ManyToMany ||
      rel.properties.length() > 0 {
      continue
    }
    match rel.cardinality {
      @core.Cardinality::ManyToOne | @core.Cardinality::OneToOne =>
        if owner_set.contains(rel.source) {
          add_prop(@core.Property::id(rel.source_property, nullable=true))
        }
      @core.Cardinality::OneToMany =>
        if owner_set.contains(rel.target) {
          add_prop(@core.Property::id(rel.target_property, nullable=true))
        }
      @core.Cardinality::ManyToMany => ()
    }
  }

  (prop_map, prop_list, non_null_set)
}

///|
/// Collects declared properties (including filtered/merged inheritance) for a `Relation`.
fn collect_relation_properties(
  schema : @core.Schema,
  relation_name : String,
) -> (Map[String, @core.Property], Array[@core.Property]) {
  let prop_map : Map[String, @core.Property] = Map([])
  let prop_list : Array[@core.Property] = []
  let add_prop = fn(p : @core.Property) -> Unit {
    if !prop_map.contains(p.name) {
      prop_map.set(p.name, p)
      prop_list.push(p)
    }
  }
  let rel_chain = collect_relation_downward_chain(schema, relation_name)
  for rname in rel_chain {
    match schema.find_relation(rname) {
      Some(rel) =>
        for p in rel.declared_properties() {
          add_prop(p)
        }
      None => ()
    }
  }
  for mrname in collect_enclosing_merged_relations(schema, rel_chain) {
    match schema.find_relation(mrname) {
      Some(rel) =>
        for p in rel.declared_properties() {
          add_prop(p)
        }
      None => ()
    }
  }
  (prop_map, prop_list)
}

///|
/// Resolves `(target_entity, relation_name_opt)` for a relation property on `owner_entity`.
fn resolve_schema_relation_target(
  schema : @core.Schema,
  owner_entity : String,
  rel_prop : String,
) -> (String, String?) {
  // 1. Exact match on owner_entity first
  for rel in schema.relations {
    if rel.source == owner_entity && rel.source_property == rel_prop {
      return (rel.target, Some(rel.name))
    }
    if rel.target == owner_entity && rel.target_property == rel_prop {
      return (rel.source, Some(rel.name))
    }
  }
  // 2. Match via FilteredEntity / MergedEntity family
  let ent_chain = collect_entity_downward_chain(schema, owner_entity)
  let owner_set : Map[String, Bool] = Map([])
  for e in ent_chain {
    owner_set.set(e, true)
  }
  for m in collect_enclosing_merged_entities(schema, ent_chain) {
    owner_set.set(m, true)
  }
  for rel in schema.relations {
    if owner_set.contains(rel.source) && rel.source_property == rel_prop {
      return (rel.target, Some(rel.name))
    }
    if owner_set.contains(rel.target) && rel.target_property == rel_prop {
      return (rel.source, Some(rel.name))
    }
  }
  // 3. Fallback: if rel_prop directly matches a known entity name
  if schema.find_entity(rel_prop) is Some(_) {
    return (rel_prop, None)
  }
  (rel_prop, Some(rel_prop))
}

///|
fn encode_int64_to_json(val : Int64, mode : Int64JsonMode) -> Json {
  match mode {
    Int64JsonMode::SafeOrString =>
      if val >= min_safe_json_int64 && val <= max_safe_json_int64 {
        Json::number(val.to_double())
      } else {
        Json::string(val.to_string())
      }
    Int64JsonMode::AlwaysString => Json::string(val.to_string())
    Int64JsonMode::LossyNumber => Json::number(val.to_double())
  }
}

///|
fn encode_decimal_to_json(
  d : @core.DecimalValue,
  mode : DecimalJsonMode,
) -> Json {
  let s = d.to_string()
  match mode {
    DecimalJsonMode::AlwaysString => Json::string(s)
    DecimalJsonMode::Number =>
      @text.parse_json(s) catch {
        _ => Json::string(s)
      }
  }
}

///|
fn encode_sql_value_for_property(
  val : @driver.SqlValue,
  prop : @core.Property?,
  options : RecordJsonEncodeOptions,
) -> Json {
  match val {
    @driver.SqlValue::Null => Json::null()
    @driver.SqlValue::Bool(b) => Json::boolean(b)
    @driver.SqlValue::Int(i) =>
      match prop {
        Some(p) if !p.collection &&
          p.kind == @core.PropertyKind::Scalar(@core.ScalarType::Boolean) =>
          Json::boolean(i != 0L)
        _ => encode_int64_to_json(i, options.int64_mode)
      }
    @driver.SqlValue::Float(f) =>
      if f.is_nan() || f.is_inf() {
        Json::null()
      } else {
        Json::number(f)
      }
    @driver.SqlValue::Decimal(d) =>
      encode_decimal_to_json(d, options.decimal_mode)
    @driver.SqlValue::Bytes(bs) => Json::string(encode_bytes_hex_lower(bs))
    @driver.SqlValue::Text(s) =>
      match prop {
        Some(p) if p.collection ||
          p.kind == @core.PropertyKind::JsonObject ||
          p.kind == @core.PropertyKind::Scalar(@core.ScalarType::Json) =>
          @text.parse_json(s) catch {
            _ => Json::string(s)
          }
        _ => Json::string(s)
      }
  }
}

///|
fn collect_record_properties_for_encode(
  schema : @core.Schema,
  record_name : String,
  relation_name : String?,
) -> Map[String, @core.Property] {
  let (prop_map, _, _) = collect_entity_properties_and_non_nulls(
    schema, record_name,
  )
  if prop_map.is_empty() && schema.find_relation(record_name) is Some(_) {
    let (rel_props, _) = collect_relation_properties(schema, record_name)
    rel_props.each(fn(k, v) { prop_map.set(k, v) })
  }
  match relation_name {
    Some(rn) => {
      let (edge_props, _) = collect_relation_properties(schema, rn)
      edge_props.each(fn(k, v) {
        if !prop_map.contains(k) {
          prop_map.set(k, v)
        }
      })
    }
    None => ()
  }
  prop_map
}

///|
fn encode_fields_map_to_json_obj(
  fields : Map[String, @driver.SqlValue],
  prop_map : Map[String, @core.Property],
  secret_set : Map[String, Bool],
  options : RecordJsonEncodeOptions,
) -> Map[String, Json] {
  let obj : Map[String, Json] = Map([])
  fields.each(fn(k, v) {
    if secret_set.contains(k) {
      return
    }
    if v.is_null() && !options.include_null_fields {
      return
    }
    obj.set(k, encode_sql_value_for_property(v, prop_map.get(k), options))
  })
  obj
}

///|
fn encode_hydrated_node_json(
  schema : @core.Schema,
  owner_entity : String,
  relation_name : String?,
  rr : RelatedRecord,
  node_idx : Int32,
  options : RecordJsonEncodeOptions,
  active_path : Map[Int32, Bool],
) -> Json {
  if active_path.contains(node_idx) {
    return Json::object(Map([]))
  }
  let node = match rr.get_nested_node(node_idx) {
    Some(n) => n
    None => return Json::null()
  }
  active_path.set(node_idx, true)
  let secret_set = collect_codec_secret_columns(
    schema,
    owner_entity,
    relation_name~,
  )
  let prop_map = collect_record_properties_for_encode(
    schema, owner_entity, relation_name,
  )
  let obj = encode_fields_map_to_json_obj(
    node.fields,
    prop_map,
    secret_set,
    options,
  )
  if options.include_relations {
    node.links.each(fn(child_prop, link_val) {
      let (child_entity, child_rel) = resolve_schema_relation_target(
        schema, owner_entity, child_prop,
      )
      match link_val {
        HydratedNodeLinks::One(None) =>
          if options.include_null_fields {
            obj.set(child_prop, Json::null())
          }
        HydratedNodeLinks::One(Some(cidx)) =>
          obj.set(
            child_prop,
            encode_hydrated_node_json(
              schema, child_entity, child_rel, rr, cidx, options, active_path,
            ),
          )
        HydratedNodeLinks::Many(indices) => {
          let arr : Array[Json] = []
          for cidx in indices {
            if rr.get_nested_node(cidx) is Some(_) {
              arr.push(
                encode_hydrated_node_json(
                  schema, child_entity, child_rel, rr, cidx, options, active_path,
                ),
              )
            }
          }
          obj.set(child_prop, Json::array(arr))
        }
      }
    })
  }
  active_path.remove(node_idx)
  Json::object(obj)
}

///|
fn encode_related_record_json(
  schema : @core.Schema,
  target_entity : String,
  relation_name : String?,
  rr : RelatedRecord,
  options : RecordJsonEncodeOptions,
) -> Json {
  let secret_set = collect_codec_secret_columns(
    schema,
    target_entity,
    relation_name~,
  )
  let prop_map = collect_record_properties_for_encode(
    schema, target_entity, relation_name,
  )
  let obj = encode_fields_map_to_json_obj(
    rr.fields,
    prop_map,
    secret_set,
    options,
  )
  if options.include_relations {
    let active_path : Map[Int32, Bool] = Map([])
    rr.nested_links.each(fn(child_prop, link_val) {
      let (child_entity, child_rel) = resolve_schema_relation_target(
        schema, target_entity, child_prop,
      )
      match link_val {
        HydratedNodeLinks::One(None) =>
          if options.include_null_fields {
            obj.set(child_prop, Json::null())
          }
        HydratedNodeLinks::One(Some(cidx)) =>
          obj.set(
            child_prop,
            encode_hydrated_node_json(
              schema, child_entity, child_rel, rr, cidx, options, active_path,
            ),
          )
        HydratedNodeLinks::Many(indices) => {
          let arr : Array[Json] = []
          for cidx in indices {
            if rr.get_nested_node(cidx) is Some(_) {
              arr.push(
                encode_hydrated_node_json(
                  schema, child_entity, child_rel, rr, cidx, options, active_path,
                ),
              )
            }
          }
          obj.set(child_prop, Json::array(arr))
        }
      }
    })
  }
  Json::object(obj)
}

///|
/// Deterministically encodes a `Record` into JSON using the compiled `@core.Schema`.
/// Automatically strips all `FieldSensitivity::Secret` and `FieldSensitivity::SecretPii`
/// columns across top-level fields, hydrated `Record.relations`, arbitrary-depth
/// `RelatedRecord.nested_nodes`, and `FilteredEntity`/`MergedEntity` aliases.
pub fn encode_record_json(
  schema : @core.Schema,
  record_name : String,
  record : Record,
  options~ : RecordJsonEncodeOptions = RecordJsonEncodeOptions::default(),
) -> Json {
  let secret_set = collect_codec_secret_columns(schema, record_name)
  let prop_map = collect_record_properties_for_encode(schema, record_name, None)
  let obj = encode_fields_map_to_json_obj(
    record.fields,
    prop_map,
    secret_set,
    options,
  )
  if options.include_relations {
    record.relations.each(fn(rel_prop, hrel) {
      let (target_entity, rel_name) = resolve_schema_relation_target(
        schema, record_name, rel_prop,
      )
      match hrel {
        HydratedRelation::One(None) =>
          if options.include_null_fields {
            obj.set(rel_prop, Json::null())
          }
        HydratedRelation::One(Some(rr)) =>
          obj.set(
            rel_prop,
            encode_related_record_json(
              schema, target_entity, rel_name, rr, options,
            ),
          )
        HydratedRelation::Many(list) =>
          obj.set(
            rel_prop,
            Json::array(
              list.map(fn(rr) {
                encode_related_record_json(
                  schema, target_entity, rel_name, rr, options,
                )
              }),
            ),
          )
      }
    })
  }
  Json::object(obj)
}

///|
fn decode_json_for_scalar(
  field_name : String,
  scalar : @core.ScalarType,
  val : Json,
  nullable : Bool,
  accept_int64_strings : Bool,
) -> @driver.SqlValue raise StorageError {
  if val is Null {
    if nullable {
      return @driver.SqlValue::Null
    } else {
      raise StorageError::InvalidRecord(
        "field '" + field_name + "' cannot be null",
      )
    }
  }
  match scalar {
    @core.ScalarType::String | @core.ScalarType::Id =>
      match val {
        String(s) => @driver.SqlValue::Text(s)
        _ =>
          raise StorageError::InvalidRecord(
            "field '" +
            field_name +
            "' expects JSON string for " +
            scalar.as_str(),
          )
      }
    @core.ScalarType::Boolean =>
      match val {
        True => @driver.SqlValue::Bool(true)
        False => @driver.SqlValue::Bool(false)
        _ =>
          raise StorageError::InvalidRecord(
            "field '" + field_name + "' expects JSON boolean",
          )
      }
    @core.ScalarType::Int | @core.ScalarType::Timestamp =>
      match val {
        Number(n, repr~) => {
          if n.is_nan() || n.is_inf() {
            raise StorageError::InvalidRecord(
              "field '" + field_name + "' expects finite integer",
            )
          }
          match repr {
            Some(r) if r.length() > 0 =>
              match parse_exact_int64_string(r) {
                Some(i) => @driver.SqlValue::Int(i)
                None =>
                  raise StorageError::InvalidRecord(
                    "field '" +
                    field_name +
                    "' expects exact 64-bit integer, got '" +
                    r +
                    "'",
                  )
              }
            _ => {
              if n.trunc() != n ||
                n > max_safe_json_int64.to_double() ||
                n < min_safe_json_int64.to_double() {
                raise StorageError::InvalidRecord(
                  "field '" +
                  field_name +
                  "' expects exact safe integer or string-encoded Int64",
                )
              }
              @driver.SqlValue::Int(n.to_int64())
            }
          }
        }
        String(s) if accept_int64_strings =>
          match parse_exact_int64_string(s) {
            Some(i) => @driver.SqlValue::Int(i)
            None =>
              raise StorageError::InvalidRecord(
                "field '" +
                field_name +
                "' is not a valid 64-bit integer string: '" +
                s +
                "'",
              )
          }
        _ =>
          raise StorageError::InvalidRecord(
            "field '" + field_name + "' expects integer for " + scalar.as_str(),
          )
      }
    @core.ScalarType::Float =>
      match val {
        Number(n, ..) => {
          if n.is_nan() || n.is_inf() {
            raise StorageError::InvalidRecord(
              "field '" + field_name + "' expects finite JSON number for float",
            )
          }
          @driver.SqlValue::Float(n)
        }
        _ =>
          raise StorageError::InvalidRecord(
            "field '" + field_name + "' expects JSON number for float",
          )
      }
    @core.ScalarType::Decimal(precision~, scale~) => {
      if precision < 1 || precision > 38 || scale < 0 || scale > precision {
        raise StorageError::InvalidRecord(
          "field '" +
          field_name +
          "' has invalid Decimal(" +
          precision.to_string() +
          ", " +
          scale.to_string() +
          ") declaration",
        )
      }
      let parsed : @core.DecimalValue = match val {
        String(s) =>
          @core.DecimalValue::from_string(s) catch {
            err => raise decimal_from_decimal_err(err)
          }
        Number(n, repr~) => {
          if n.is_nan() || n.is_inf() {
            raise StorageError::InvalidRecord(
              "field '" + field_name + "' expects finite decimal value",
            )
          }
          match repr {
            Some(r) if r.length() > 0 =>
              parse_json_number_decimal(r, field_name)
            _ => parse_json_number_decimal(n.to_string(), field_name)
          }
        }
        _ =>
          raise StorageError::InvalidRecord(
            "field '" +
            field_name +
            "' expects decimal string or finite number for Decimal(" +
            precision.to_string() +
            ", " +
            scale.to_string() +
            ")",
          )
      }
      let norm = parsed.normalize()
      if norm.scale > scale {
        raise StorageError::InvalidRecord(
          "field '" +
          field_name +
          "' decimal value '" +
          parsed.to_string() +
          "' exceeds scale " +
          scale.to_string(),
        )
      }
      if !parsed.fits_precision(precision, scale) {
        raise StorageError::InvalidRecord(
          "field '" +
          field_name +
          "' decimal value '" +
          parsed.to_string() +
          "' overflows Decimal(" +
          precision.to_string() +
          ", " +
          scale.to_string() +
          ")",
        )
      }
      let rescaled = norm.rescale(scale) catch {
        err => raise decimal_from_decimal_err(err)
      }
      @driver.SqlValue::Decimal(rescaled)
    }
    @core.ScalarType::Json => {
      validate_finite_json(val, field_name)
      @driver.SqlValue::Text(@text.json_text(val))
    }
    @core.ScalarType::Bytes =>
      match val {
        String(s) =>
          @driver.SqlValue::Bytes(decode_hex_bytes_strict(s, field_name))
        _ =>
          raise StorageError::InvalidRecord(
            "field '" + field_name + "' expects hex string for Bytes",
          )
      }
  }
}

///|
fn decode_json_for_property_kind_single(
  field_name : String,
  kind : @core.PropertyKind,
  val : Json,
  nullable : Bool,
  accept_int64_strings : Bool,
) -> @driver.SqlValue raise StorageError {
  if val is Null {
    if nullable {
      return @driver.SqlValue::Null
    } else {
      raise StorageError::InvalidRecord(
        "field '" + field_name + "' cannot be null",
      )
    }
  }
  match kind {
    @core.PropertyKind::Scalar(scalar) =>
      decode_json_for_scalar(
        field_name, scalar, val, nullable, accept_int64_strings,
      )
    @core.PropertyKind::JsonObject => {
      validate_finite_json(val, field_name)
      @driver.SqlValue::Text(@text.json_text(val))
    }
    @core.PropertyKind::Custom(desc) => {
      let (is_vec, expected_dim) = parse_vector_custom_dimension(desc)
      if is_vec {
        match val {
          Array(arr) =>
            @driver.SqlValue::Text(
              decode_vector_array(arr, expected_dim, field_name),
            )
          String(s) => {
            let parsed = @text.parse_json(s) catch {
              _ =>
                raise StorageError::InvalidRecord(
                  "field '" + field_name + "' expects valid vector literal text",
                )
            }
            match parsed {
              Array(arr) =>
                @driver.SqlValue::Text(
                  decode_vector_array(arr, expected_dim, field_name),
                )
              _ =>
                raise StorageError::InvalidRecord(
                  "field '" + field_name + "' expects JSON array vector literal",
                )
            }
          }
          _ =>
            raise StorageError::InvalidRecord(
              "field '" +
              field_name +
              "' expects numeric array or vector text for custom type '" +
              desc.name +
              "'",
            )
        }
      } else {
        match val {
          String(s) => @driver.SqlValue::Text(s)
          Object(_) | Array(_) => {
            validate_finite_json(val, field_name)
            @driver.SqlValue::Text(@text.json_text(val))
          }
          _ =>
            raise StorageError::InvalidRecord(
              "field '" +
              field_name +
              "' expects JSON string or structured JSON for custom type '" +
              desc.name +
              "'",
            )
        }
      }
    }
  }
}

///|
fn canonical_json_for_decoded_element(
  val : @driver.SqlValue,
  kind : @core.PropertyKind,
) -> Json {
  let opts = RecordJsonEncodeOptions::default()
  match val {
    @driver.SqlValue::Text(s) =>
      match kind {
        @core.PropertyKind::JsonObject
        | @core.PropertyKind::Scalar(@core.ScalarType::Json) =>
          @text.parse_json(s) catch {
            _ => Json::string(s)
          }
        _ => Json::string(s)
      }
    _ => encode_sql_value_for_property(val, None, opts)
  }
}

///|
fn decode_json_for_property(
  field_name : String,
  kind : @core.PropertyKind,
  collection : Bool,
  nullable : Bool,
  val : Json,
  accept_int64_strings : Bool,
) -> @driver.SqlValue raise StorageError {
  if val is Null {
    if nullable {
      return @driver.SqlValue::Null
    } else {
      raise StorageError::InvalidRecord(
        "field '" + field_name + "' cannot be null",
      )
    }
  }
  if !collection {
    return decode_json_for_property_kind_single(
      field_name, kind, val, nullable, accept_int64_strings,
    )
  }
  match val {
    Array(items) => {
      let elem_nullable = match kind {
        @core.PropertyKind::JsonObject
        | @core.PropertyKind::Scalar(@core.ScalarType::Json) => true
        _ => false
      }
      let canonical : Array[Json] = []
      for i = 0; i < items.length(); i = i + 1 {
        let elem_name = field_name + "[" + i.to_string() + "]"
        let decoded = decode_json_for_property_kind_single(
          elem_name,
          kind,
          items[i],
          elem_nullable,
          accept_int64_strings,
        )
        canonical.push(canonical_json_for_decoded_element(decoded, kind))
      }
      @driver.SqlValue::Text(@text.json_text(Json::array(canonical)))
    }
    _ =>
      raise StorageError::InvalidRecord(
        "field '" + field_name + "' expects JSON array for collection property",
      )
  }
}

///|
fn decode_non_empty_id_string(
  field_name : String,
  val : Json,
) -> String raise StorageError {
  match val {
    String(s) =>
      if s.length() == 0 {
        raise StorageError::InvalidRecord(
          "field '" + field_name + "' expects non-empty string id",
        )
      } else {
        s
      }
    _ =>
      raise StorageError::InvalidRecord(
        "field '" + field_name + "' expects non-empty string id",
      )
  }
}

///|
fn decode_ref_id_from_json(
  field_name : String,
  val : Json,
) -> String raise StorageError {
  match val {
    String(s) =>
      if s.length() == 0 {
        raise StorageError::InvalidRecord(
          "field '" + field_name + "' reference id must not be empty",
        )
      } else {
        s
      }
    Object(map) =>
      match map.get("id") {
        Some(String(s)) if s.length() > 0 => s
        _ =>
          raise StorageError::InvalidRecord(
            "field '" +
            field_name +
            "' reference object must contain non-empty string 'id'",
          )
      }
    _ =>
      raise StorageError::InvalidRecord(
        "field '" +
        field_name +
        "' expects non-empty string id or object with string 'id'",
      )
  }
}

///|
fn encode_decoded_fields_lossless_json(
  prop_map : Map[String, @core.Property],
  decoded : Map[String, @driver.SqlValue],
) -> Json {
  let opts = RecordJsonEncodeOptions::default()
  let obj : Map[String, Json] = Map([])
  decoded.each(fn(k, v) {
    obj.set(k, encode_sql_value_for_property(v, prop_map.get(k), opts))
  })
  Json::object(obj)
}

///|
fn collect_json_secret_strings(val : Json, out : Array[String]) -> Unit {
  match val {
    String(s) =>
      if s.length() > 0 {
        out.push(s)
        let parsed : @core.DecimalValue? = Some(
          @core.DecimalValue::from_string(s),
        ) catch {
          _ => None
        }
        match parsed {
          Some(d) => {
            let ds = d.to_string()
            if ds.length() > 0 {
              out.push(ds)
            }
            let ns = d.normalize().to_string()
            if ns.length() > 0 {
              out.push(ns)
            }
          }
          None => ()
        }
      }
    Number(n, repr~) => {
      match repr {
        Some(r) if r.length() > 0 => {
          out.push(r)
          let parsed : @core.DecimalValue? = Some(
            parse_json_number_decimal(r, ""),
          ) catch {
            _ => None
          }
          match parsed {
            Some(d) => {
              let ds = d.to_string()
              if ds.length() > 0 {
                out.push(ds)
              }
              let ns = d.normalize().to_string()
              if ns.length() > 0 {
                out.push(ns)
              }
            }
            None => ()
          }
        }
        _ => ()
      }
      if !n.is_nan() && !n.is_inf() {
        let ns_raw = n.to_string()
        if ns_raw.length() > 0 {
          out.push(ns_raw)
          let parsed : @core.DecimalValue? = Some(
            parse_json_number_decimal(ns_raw, ""),
          ) catch {
            _ => None
          }
          match parsed {
            Some(d) => {
              let ds = d.to_string()
              if ds.length() > 0 {
                out.push(ds)
              }
              let ns = d.normalize().to_string()
              if ns.length() > 0 {
                out.push(ns)
              }
            }
            None => ()
          }
        }
      }
    }
    Array(items) =>
      for item in items {
        collect_json_secret_strings(item, out)
      }
    Object(map) =>
      for _, v in map {
        collect_json_secret_strings(v, out)
      }
    _ => ()
  }
}

///|
fn sanitize_codec_decode_error(
  err : StorageError,
  raw_val : Json,
  is_secret : Bool,
) -> StorageError {
  if !is_secret {
    return err
  }
  let secrets : Array[String] = []
  collect_json_secret_strings(raw_val, secrets)
  sanitize_storage_error(err, secrets)
}

///|
fn decode_relation_fields_json_internal(
  schema : @core.Schema,
  relation_name : String,
  raw : Json,
  allow_unknown_fields : Bool,
  accept_int64_strings : Bool,
  extra_idempotency_field~ : String? = None,
) -> Map[String, @driver.SqlValue] raise StorageError {
  if schema.find_relation(relation_name) is None {
    raise StorageError::InvalidRecord(
      "unknown relation '" + relation_name + "'",
    )
  }
  let obj = match raw {
    Object(m) => m
    _ =>
      raise StorageError::InvalidRecord(
        "expected JSON object for relation '" + relation_name + "'",
      )
  }
  let (prop_map, _) = collect_relation_properties(schema, relation_name)
  let secret_set = collect_codec_secret_columns(schema, relation_name)
  let out : Map[String, @driver.SqlValue] = Map([])
  for key, val in obj {
    if key == "id" {
      out.set(
        "id",
        @driver.SqlValue::Text(decode_non_empty_id_string("id", val)),
      )
    } else if key == "source" || key == "target" {
      out.set(key, @driver.SqlValue::Text(decode_ref_id_from_json(key, val)))
    } else {
      match prop_map.get(key) {
        Some(prop) => {
          let is_secret = prop.sensitivity.is_secret() ||
            secret_set.contains(key)
          let decoded = decode_json_for_property(
            key,
            prop.kind,
            prop.collection,
            prop.nullable,
            val,
            accept_int64_strings,
          ) catch {
            err => raise sanitize_codec_decode_error(err, val, is_secret)
          }
          out.set(key, decoded)
        }
        None =>
          match extra_idempotency_field {
            Some(idem_k) if idem_k == key =>
              out.set(
                key,
                @driver.SqlValue::Text(decode_non_empty_id_string(key, val)),
              )
            _ =>
              if !allow_unknown_fields {
                raise StorageError::InvalidRecord(
                  "unknown field '" +
                  key +
                  "' for relation '" +
                  relation_name +
                  "'",
                )
              }
          }
      }
    }
  }
  out
}

///|
fn decode_entity_fields_json_internal(
  schema : @core.Schema,
  entity_name : String,
  raw : Json,
  options : JsonDecodeOptions,
  extra_idempotency_field~ : String? = None,
) -> Map[String, @driver.SqlValue] raise StorageError {
  if schema.find_entity(entity_name) is None {
    raise StorageError::InvalidRecord("unknown entity '" + entity_name + "'")
  }
  let obj = match raw {
    Object(m) => m
    _ =>
      raise StorageError::InvalidRecord(
        "expected JSON object for entity '" + entity_name + "'",
      )
  }
  let (prop_map, prop_list, non_null_set) = collect_entity_properties_and_non_nulls(
    schema, entity_name,
  )
  let secret_set = collect_codec_secret_columns(schema, entity_name)
  let out : Map[String, @driver.SqlValue] = Map([])
  for key, val in obj {
    if key == "id" {
      if !options.allow_id_field {
        raise StorageError::InvalidRecord(
          "field 'id' is not allowed for entity '" + entity_name + "'",
        )
      }
      out.set(
        "id",
        @driver.SqlValue::Text(decode_non_empty_id_string("id", val)),
      )
    } else {
      match prop_map.get(key) {
        Some(prop) => {
          let effective_nullable = prop.nullable &&
            !non_null_set.contains(prop.name)
          let is_secret = prop.sensitivity.is_secret() ||
            secret_set.contains(key)
          let decoded = decode_json_for_property(
            key,
            prop.kind,
            prop.collection,
            effective_nullable,
            val,
            options.accept_int64_strings,
          ) catch {
            err => raise sanitize_codec_decode_error(err, val, is_secret)
          }
          out.set(key, decoded)
        }
        None =>
          match extra_idempotency_field {
            Some(idem_k) if idem_k == key =>
              out.set(
                key,
                @driver.SqlValue::Text(decode_non_empty_id_string(key, val)),
              )
            _ =>
              if !options.allow_unknown_fields {
                raise StorageError::InvalidRecord(
                  "unknown field '" + key + "' for entity '" + entity_name + "'",
                )
              }
          }
      }
    }
  }
  if options.require_non_null_fields {
    for prop in prop_list {
      let is_required = (!prop.nullable || non_null_set.contains(prop.name)) &&
        prop.default_value is None &&
        !schema.is_derived_field(entity_name, prop.name)
      if is_required {
        match out.get(prop.name) {
          None | Some(@driver.SqlValue::Null) =>
            raise StorageError::InvalidRecord(
              "missing required non-null field '" +
              prop.name +
              "' for entity '" +
              entity_name +
              "'",
            )
          Some(_) => ()
        }
      }
    }
  }
  out
}

///|
/// What is decoded goes back to the caller, before any driver would refuse it.
/// Each value in it is looked at again when it is written: a record that was
/// read can be given back, with the levels it has around its values.
fn refuse_unfit_json(name : String, raw : Json) -> Unit raise StorageError {
  if @text.json_has_half_pair(raw) {
    raise StorageError::InvalidRecord(
      "the JSON given for '\{name}' has half a surrogate pair, which cannot be stored",
    )
  }
  if @text.json_is_too_deep(raw, limit=@text.MAX_READ_JSON_DEPTH) {
    raise StorageError::InvalidRecord(
      "the JSON given for '\{name}' \{@text.too_deep_to_read}",
    )
  }
}

///|
/// Decodes a JSON object into typed `SqlValue` entity fields strictly according to
/// the compiled `@core.Schema` declaration for `entity_name` (including `FilteredEntity`
/// and `MergedEntity` property inheritance and inline foreign-key properties).
pub fn decode_entity_fields_json(
  schema : @core.Schema,
  entity_name : String,
  raw : Json,
  options~ : JsonDecodeOptions = JsonDecodeOptions::default(),
) -> Map[String, @driver.SqlValue] raise StorageError {
  (() => {
    refuse_unfit_json(entity_name, raw)
    decode_entity_fields_json_internal(schema, entity_name, raw, options)
  })() catch {
    err => raise sanitize_storage_error(err, [])
  }
}

///|
fn extract_idempotency_payload_field(spec : @core.IdempotencySpec?) -> String? {
  match spec {
    Some(idem) =>
      if idem.key_path.has_prefix("payload.") {
        let rest = idem.key_path[8:].to_owned()
        if rest.length() > 0 && !rest.contains(".") {
          Some(rest)
        } else {
          None
        }
      } else {
        None
      }
    None => None
  }
}

///|
fn decode_payload_item_json(
  schema : @core.Schema,
  item : @core.PayloadItem,
  val : Json,
  allow_unknown_fields : Bool,
) -> @driver.SqlValue raise StorageError {
  let nullable = !item.required
  if val is Null {
    if nullable {
      return @driver.SqlValue::Null
    } else {
      raise StorageError::InvalidRecord(
        "required payload item '" + item.name + "' cannot be null",
      )
    }
  }
  match item.item_type {
    @core.PayloadItemType::Scalar(scalar) =>
      decode_json_for_property(
        item.name,
        @core.PropertyKind::Scalar(scalar),
        item.is_collection,
        nullable,
        val,
        true,
      )
    @core.PayloadItemType::EntityRef(target_entity) =>
      if item.is_ref {
        if !item.is_collection {
          @driver.SqlValue::Text(decode_ref_id_from_json(item.name, val))
        } else {
          match val {
            Array(arr) => {
              let ids : Array[Json] = []
              for i = 0; i < arr.length(); i = i + 1 {
                let id = decode_ref_id_from_json(
                  item.name + "[" + i.to_string() + "]",
                  arr[i],
                )
                ids.push(Json::string(id))
              }
              @driver.SqlValue::Text(@text.json_text(Json::array(ids)))
            }
            _ =>
              raise StorageError::InvalidRecord(
                "payload item '" +
                item.name +
                "' expects JSON array of entity references",
              )
          }
        }
      } else {
        let sub_opts = JsonDecodeOptions::new(
          allow_unknown_fields~,
          require_non_null_fields=false,
          allow_id_field=true,
          accept_int64_strings=true,
        )
        let (target_props, _, _) = collect_entity_properties_and_non_nulls(
          schema, target_entity,
        )
        if !item.is_collection {
          let decoded = decode_entity_fields_json_internal(
            schema, target_entity, val, sub_opts,
          )
          @driver.SqlValue::Text(
            @text.json_text(
              encode_decoded_fields_lossless_json(target_props, decoded),
            ),
          )
        } else {
          match val {
            Array(arr) => {
              let objs : Array[Json] = []
              for elem in arr {
                let decoded = decode_entity_fields_json_internal(
                  schema, target_entity, elem, sub_opts,
                )
                objs.push(
                  encode_decoded_fields_lossless_json(target_props, decoded),
                )
              }
              @driver.SqlValue::Text(@text.json_text(Json::array(objs)))
            }
            _ =>
              raise StorageError::InvalidRecord(
                "payload item '" +
                item.name +
                "' expects JSON array of '" +
                target_entity +
                "' objects",
              )
          }
        }
      }
    @core.PayloadItemType::RelationRef(target_rel) =>
      if item.is_ref {
        if !item.is_collection {
          @driver.SqlValue::Text(decode_ref_id_from_json(item.name, val))
        } else {
          match val {
            Array(arr) => {
              let ids : Array[Json] = []
              for i = 0; i < arr.length(); i = i + 1 {
                let id = decode_ref_id_from_json(
                  item.name + "[" + i.to_string() + "]",
                  arr[i],
                )
                ids.push(Json::string(id))
              }
              @driver.SqlValue::Text(@text.json_text(Json::array(ids)))
            }
            _ =>
              raise StorageError::InvalidRecord(
                "payload item '" +
                item.name +
                "' expects JSON array of relation references",
              )
          }
        }
      } else {
        let (rel_props, _) = collect_relation_properties(schema, target_rel)
        if !item.is_collection {
          let decoded = decode_relation_fields_json_internal(
            schema, target_rel, val, allow_unknown_fields, true,
          )
          @driver.SqlValue::Text(
            @text.json_text(
              encode_decoded_fields_lossless_json(rel_props, decoded),
            ),
          )
        } else {
          match val {
            Array(arr) => {
              let objs : Array[Json] = []
              for elem in arr {
                let decoded = decode_relation_fields_json_internal(
                  schema, target_rel, elem, allow_unknown_fields, true,
                )
                objs.push(
                  encode_decoded_fields_lossless_json(rel_props, decoded),
                )
              }
              @driver.SqlValue::Text(@text.json_text(Json::array(objs)))
            }
            _ =>
              raise StorageError::InvalidRecord(
                "payload item '" +
                item.name +
                "' expects JSON array of '" +
                target_rel +
                "' objects",
              )
          }
        }
      }
  }
}

///|
priv enum CodecDataTarget {
  NoDataTarget
  EntityTarget(
    Map[String, @core.Property],
    Map[String, Bool],
    Map[String, Bool],
  )
  RelationTarget(Map[String, @core.Property], Map[String, Bool])
}

///|
fn codec_data_target_is_secret(target : CodecDataTarget, key : String) -> Bool {
  match target {
    CodecDataTarget::NoDataTarget => false
    CodecDataTarget::EntityTarget(prop_map, _, secret_set) =>
      secret_set.contains(key) ||
      (match prop_map.get(key) {
        Some(prop) => prop.sensitivity.is_secret()
        None => false
      })
    CodecDataTarget::RelationTarget(prop_map, secret_set) =>
      secret_set.contains(key) ||
      (match prop_map.get(key) {
        Some(prop) => prop.sensitivity.is_secret()
        None => false
      })
  }
}

///|
/// Decodes a JSON object into typed `SqlValue` interaction payload fields strictly according
/// to the compiled `@core.Schema` declaration for `interaction_name`.
/// - When both `Interaction.payload` and `Interaction.data` are declared, `Payload.items`
///   take precedence for matching field names (including `required` validation), while remaining
///   fields are decoded against `data.record_name`'s declared `Entity` (including `FilteredEntity`
///   / `MergedEntity` inheritance and `id`) or `Relation` (`id`, `source`, `target`, and edge
///   properties) without enforcing `require_non_null_fields` on omitted `data` fields.
/// - When `Interaction.payload` is `None` and `Interaction.data` is `Some(d)`, falls back to
///   decoding against `d.record_name`'s declared properties.
/// - When `Interaction.idempotency` specifies `key_path = "payload.<field>"` and `<field>` is
///   not explicitly listed in `Payload.items`, accepts `<field>` as a non-empty string.
pub fn decode_interaction_payload_fields_json(
  schema : @core.Schema,
  interaction_name : String,
  raw : Json,
  allow_unknown_fields~ : Bool = false,
) -> Map[String, @driver.SqlValue] raise StorageError {
  (() => {
    refuse_unfit_json(interaction_name, raw)
    decode_interaction_payload_fields_json_internal(
      schema, interaction_name, raw, allow_unknown_fields,
    )
  })() catch {
    err => raise sanitize_storage_error(err, [])
  }
}

///|
fn decode_interaction_payload_fields_json_internal(
  schema : @core.Schema,
  interaction_name : String,
  raw : Json,
  allow_unknown_fields : Bool,
) -> Map[String, @driver.SqlValue] raise StorageError {
  let interaction = match schema.find_interaction(interaction_name) {
    Some(it) => it
    None =>
      raise StorageError::InvalidRecord(
        "unknown interaction '" + interaction_name + "'",
      )
  }
  let obj = match raw {
    Object(m) => m
    _ =>
      raise StorageError::InvalidRecord(
        "expected JSON object for interaction '" +
        interaction_name +
        "' payload",
      )
  }
  let idem_field = extract_idempotency_payload_field(interaction.idempotency)
  match interaction.payload {
    Some(payload_spec) => {
      let item_by_name : Map[String, @core.PayloadItem] = Map([])
      for item in payload_spec.items {
        item_by_name.set(item.name, item)
      }
      let data_target : CodecDataTarget = match interaction.data {
        None => CodecDataTarget::NoDataTarget
        Some(data_spec) =>
          if schema.find_entity(data_spec.record_name) is Some(_) {
            let (prop_map, _, non_null_set) = collect_entity_properties_and_non_nulls(
              schema,
              data_spec.record_name,
            )
            let secret_set = collect_codec_secret_columns(
              schema,
              data_spec.record_name,
            )
            CodecDataTarget::EntityTarget(prop_map, non_null_set, secret_set)
          } else if schema.find_relation(data_spec.record_name) is Some(_) {
            let (prop_map, _) = collect_relation_properties(
              schema,
              data_spec.record_name,
            )
            let secret_set = collect_codec_secret_columns(
              schema,
              data_spec.record_name,
            )
            CodecDataTarget::RelationTarget(prop_map, secret_set)
          } else {
            raise StorageError::InvalidRecord(
              "unknown data target '" +
              data_spec.record_name +
              "' for interaction '" +
              interaction_name +
              "'",
            )
          }
      }
      let out : Map[String, @driver.SqlValue] = Map([])
      for key, val in obj {
        match item_by_name.get(key) {
          Some(item) => {
            let is_secret = item.sensitivity.is_secret() ||
              codec_data_target_is_secret(data_target, key)
            let decoded = decode_payload_item_json(
              schema, item, val, allow_unknown_fields,
            ) catch {
              err => raise sanitize_codec_decode_error(err, val, is_secret)
            }
            out.set(key, decoded)
          }
          None => {
            let mut handled_by_data = false
            match data_target {
              CodecDataTarget::EntityTarget(prop_map, non_null_set, secret_set) =>
                if key == "id" {
                  out.set(
                    "id",
                    @driver.SqlValue::Text(
                      decode_non_empty_id_string("id", val),
                    ),
                  )
                  handled_by_data = true
                } else {
                  match prop_map.get(key) {
                    Some(prop) => {
                      let effective_nullable = prop.nullable &&
                        !non_null_set.contains(prop.name)
                      let is_secret = prop.sensitivity.is_secret() ||
                        secret_set.contains(key)
                      let decoded = decode_json_for_property(
                        key,
                        prop.kind,
                        prop.collection,
                        effective_nullable,
                        val,
                        true,
                      ) catch {
                        err =>
                          raise sanitize_codec_decode_error(err, val, is_secret)
                      }
                      out.set(key, decoded)
                      handled_by_data = true
                    }
                    None => ()
                  }
                }
              CodecDataTarget::RelationTarget(prop_map, secret_set) =>
                if key == "id" {
                  out.set(
                    "id",
                    @driver.SqlValue::Text(
                      decode_non_empty_id_string("id", val),
                    ),
                  )
                  handled_by_data = true
                } else if key == "source" || key == "target" {
                  out.set(
                    key,
                    @driver.SqlValue::Text(decode_ref_id_from_json(key, val)),
                  )
                  handled_by_data = true
                } else {
                  match prop_map.get(key) {
                    Some(prop) => {
                      let is_secret = prop.sensitivity.is_secret() ||
                        secret_set.contains(key)
                      let decoded = decode_json_for_property(
                        key,
                        prop.kind,
                        prop.collection,
                        prop.nullable,
                        val,
                        true,
                      ) catch {
                        err =>
                          raise sanitize_codec_decode_error(err, val, is_secret)
                      }
                      out.set(key, decoded)
                      handled_by_data = true
                    }
                    None => ()
                  }
                }
              CodecDataTarget::NoDataTarget => ()
            }
            if !handled_by_data {
              match idem_field {
                Some(ik) if ik == key =>
                  out.set(
                    key,
                    @driver.SqlValue::Text(decode_non_empty_id_string(key, val)),
                  )
                _ =>
                  if !allow_unknown_fields {
                    raise StorageError::InvalidRecord(
                      "unknown payload field '" +
                      key +
                      "' for interaction '" +
                      interaction_name +
                      "'",
                    )
                  }
              }
            }
          }
        }
      }
      for item in payload_spec.items {
        if item.required {
          match out.get(item.name) {
            None | Some(@driver.SqlValue::Null) =>
              raise StorageError::InvalidRecord(
                "missing required payload item '" +
                item.name +
                "' for interaction '" +
                interaction_name +
                "'",
              )
            Some(_) => ()
          }
        }
      }
      out
    }
    None =>
      match interaction.data {
        Some(data_spec) => {
          let fallback_opts = JsonDecodeOptions::new(
            allow_unknown_fields~,
            require_non_null_fields=false,
            allow_id_field=true,
            accept_int64_strings=true,
          )
          if schema.find_entity(data_spec.record_name) is Some(_) {
            decode_entity_fields_json_internal(
              schema,
              data_spec.record_name,
              raw,
              fallback_opts,
              extra_idempotency_field=idem_field,
            )
          } else if schema.find_relation(data_spec.record_name) is Some(_) {
            decode_relation_fields_json_internal(
              schema,
              data_spec.record_name,
              raw,
              allow_unknown_fields,
              true,
              extra_idempotency_field=idem_field,
            )
          } else {
            raise StorageError::InvalidRecord(
              "unknown data target '" +
              data_spec.record_name +
              "' for interaction '" +
              interaction_name +
              "'",
            )
          }
        }
        None => {
          let out : Map[String, @driver.SqlValue] = Map([])
          for key, val in obj {
            match idem_field {
              Some(ik) if ik == key =>
                out.set(
                  key,
                  @driver.SqlValue::Text(decode_non_empty_id_string(key, val)),
                )
              _ =>
                if !allow_unknown_fields {
                  raise StorageError::InvalidRecord(
                    "unknown payload field '" +
                    key +
                    "' for interaction '" +
                    interaction_name +
                    "'",
                  )
                }
            }
          }
          out
        }
      }
  }
}
