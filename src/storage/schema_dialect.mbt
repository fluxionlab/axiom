///|
/// Dialect-specific physical schema compilation rules and constraint capabilities.
#derive(Eq, Debug)
pub(all) struct SchemaDialect {
  dialect : @driver.Dialect
  max_identifier_length : Int32
  enforce_max_identifier_length : Bool
  supports_create_index_if_not_exists : Bool
  supports_unique_constraints : Bool
  supports_filtered_unique_constraints : Bool
  supports_non_null_constraints : Bool
}

///|
pub fn SchemaDialect::sqlite() -> SchemaDialect {
  {
    dialect: @driver.Dialect::Sqlite,
    max_identifier_length: 63,
    enforce_max_identifier_length: false,
    supports_create_index_if_not_exists: true,
    supports_unique_constraints: true,
    supports_filtered_unique_constraints: true,
    supports_non_null_constraints: true,
  }
}

///|
pub fn SchemaDialect::postgres() -> SchemaDialect {
  {
    dialect: @driver.Dialect::Postgres,
    max_identifier_length: 63,
    enforce_max_identifier_length: true,
    supports_create_index_if_not_exists: true,
    supports_unique_constraints: true,
    supports_filtered_unique_constraints: true,
    supports_non_null_constraints: true,
  }
}

///|
pub fn SchemaDialect::from_dialect(dialect : @driver.Dialect) -> SchemaDialect {
  match dialect {
    @driver.Dialect::Sqlite => SchemaDialect::sqlite()
    @driver.Dialect::Postgres => SchemaDialect::postgres()
  }
}

///|
pub fn SchemaDialect::quote_identifier(
  self : SchemaDialect,
  name : String,
) -> String {
  self.dialect.quote_identifier(name)
}

///|
pub fn SchemaDialect::placeholder(
  self : SchemaDialect,
  index : Int32,
) -> String {
  self.dialect.placeholder(index)
}

///|
fn utf8_byte_length(s : String) -> Int32 {
  let mut total : Int32 = 0
  for c in s.to_array() {
    let cp = c.to_int()
    if cp <= 0x7f {
      total = total + 1
    } else if cp <= 0x7ff {
      total = total + 2
    } else if cp <= 0xffff {
      total = total + 3
    } else {
      total = total + 4
    }
  }
  total
}

///|
fn hex_nibble(n : Int32) -> Char {
  match n {
    0 => '0'
    1 => '1'
    2 => '2'
    3 => '3'
    4 => '4'
    5 => '5'
    6 => '6'
    7 => '7'
    8 => '8'
    9 => '9'
    10 => 'a'
    11 => 'b'
    12 => 'c'
    13 => 'd'
    14 => 'e'
    _ => 'f'
  }
}

///|
/// Deterministic 64-bit FNV-1a hash encoded as 16 lowercase hex chars over UTF-8 bytes.
fn fnv1a64_hex(input : String) -> String {
  let mut h : UInt64 = 0xcbf29ce484222325UL
  let prime : UInt64 = 0x100000001b3UL
  let feed = fn(b : Int32) -> Unit { h = (h ^ (b & 0xff).to_uint64()) * prime }
  for c in input.to_array() {
    let cp = c.to_int()
    if cp <= 0x7f {
      feed(cp)
    } else if cp <= 0x7ff {
      feed(0xc0 | (cp >> 6))
      feed(0x80 | (cp & 0x3f))
    } else if cp <= 0xffff {
      feed(0xe0 | (cp >> 12))
      feed(0x80 | ((cp >> 6) & 0x3f))
      feed(0x80 | (cp & 0x3f))
    } else {
      feed(0xf0 | (cp >> 18))
      feed(0x80 | ((cp >> 12) & 0x3f))
      feed(0x80 | ((cp >> 6) & 0x3f))
      feed(0x80 | (cp & 0x3f))
    }
  }
  let buf = StringBuilder()
  for shift = 60; shift >= 0; shift = shift - 4 {
    let nib = ((h >> shift) & 0x0fUL).to_int()
    buf.write_char(hex_nibble(nib))
  }
  buf.to_string()
}

///|
/// Fails fast on dialects that enforce `max_identifier_length` (such as PostgreSQL's 63-byte NAMEDATALEN).
pub fn SchemaDialect::validate_identifier_length(
  self : SchemaDialect,
  kind : String,
  name : String,
) -> Unit raise StorageError {
  if self.enforce_max_identifier_length &&
    utf8_byte_length(name) > self.max_identifier_length {
    raise StorageError::InvalidQuery(
      kind +
      " identifier '" +
      name +
      "' exceeds dialect max length " +
      self.max_identifier_length.to_string() +
      " bytes",
    )
  }
}

///|
/// Produces a human-readable physical SQL identifier bounded to `max_bytes` UTF-8 bytes
/// (PostgreSQL NAMEDATALEN = 63).
/// - When `<= max_bytes`: returns the exact readable identifier unchanged.
/// - When `> max_bytes`: preserves a valid UTF-8 prefix (`<= max_bytes - 13` bytes) plus
///   `"_"` and a deterministic 12-character SHA-256 hex suffix over the full name.
pub fn readable_physical_identifier(
  prefix : String,
  semantic_body : String,
  max_bytes~ : Int32 = 63,
) -> String {
  @core.readable_physical_identifier(prefix, semantic_body, max_bytes~)
}

///|
/// Produces a dialect-bounded readable physical SQL identifier using `self.max_identifier_length`.
pub fn SchemaDialect::readable_physical_identifier(
  self : SchemaDialect,
  prefix : String,
  semantic_body : String,
) -> String {
  readable_physical_identifier(
    prefix,
    semantic_body,
    max_bytes=self.max_identifier_length,
  )
}

///|
/// Ensures an auto-generated index identifier fits within `max_identifier_length` by
/// preserving a readable UTF-8 prefix plus a deterministic 12-character short hash suffix.
fn SchemaDialect::bounded_index_name(
  self : SchemaDialect,
  prefix : String,
  raw_name : String,
) -> String {
  if utf8_byte_length(raw_name) <= self.max_identifier_length {
    raw_name
  } else if prefix.length() > 0 && raw_name.has_prefix(prefix + "_") {
    self.readable_physical_identifier("", raw_name)
  } else {
    self.readable_physical_identifier(prefix, raw_name)
  }
}

///|
/// Encodes a scalar JSON literal for DDL predicates (such as partial unique index `WHERE` clauses).
pub fn SchemaDialect::encode_literal(
  self : SchemaDialect,
  value : Json,
  logical_kind~ : ColumnLogicalKind? = None,
) -> String raise StorageError {
  match value {
    Null => "NULL"
    True =>
      match self.dialect {
        @driver.Dialect::Sqlite => "1"
        @driver.Dialect::Postgres => "TRUE"
      }
    False =>
      match self.dialect {
        @driver.Dialect::Sqlite => "0"
        @driver.Dialect::Postgres => "FALSE"
      }
    Number(n, repr~) => {
      if n.is_nan() || n.is_inf() {
        raise StorageError::InvalidQuery(
          "non-finite numeric literal in schema predicate",
        )
      }
      match logical_kind {
        Some(ColumnLogicalKind::Decimal(precision~, scale~)) => {
          let dec = decimal_from_json(value)
          return encode_decimal_literal_sql(self.dialect, dec, precision, scale)
        }
        // The float that the number is read as, as a query and a row in memory are asked for it.
        // SQLite compares an integer and a float as the numbers they are.
        Some(ColumnLogicalKind::Float) => return @text.number_text(n, None)
        _ => ()
      }
      match @exact_int.value_from_json_number(n, repr) {
        Int(whole) => whole.to_string()
        _ => @text.number_text(n, repr)
      }
    }
    String(s) =>
      match logical_kind {
        Some(ColumnLogicalKind::Decimal(precision~, scale~)) => {
          let dec = decimal_from_json(value)
          encode_decimal_literal_sql(self.dialect, dec, precision, scale)
        }
        _ => "'" + s.replace_all(old="'", new="''") + "'"
      }
    Array(_) | Object(_) =>
      raise StorageError::InvalidQuery(
        "complex JSON array/object literal is not supported in DDL constraint predicate",
      )
  }
}

///|
fn escape_like_pattern(raw : String) -> String {
  let buf = StringBuilder()
  for c in raw.to_array() {
    if c == '\\' || c == '%' || c == '_' {
      buf.write_char('\\')
    }
    buf.write_char(c)
  }
  buf.to_string()
}

///|
/// Compiles a declarative `@core.BoolExp` into a literal SQL predicate for partial unique indexes.
fn compile_constraint_bool_exp(
  dialect : SchemaDialect,
  col_by_prop : Map[String, ColumnMapping],
  owner_name : String,
  exp : @core.BoolExp,
) -> String raise StorageError {
  match exp {
    @core.BoolExp::True =>
      match dialect.dialect {
        @driver.Dialect::Sqlite => "1 = 1"
        @driver.Dialect::Postgres => "TRUE"
      }
    @core.BoolExp::False =>
      match dialect.dialect {
        @driver.Dialect::Sqlite => "1 = 0"
        @driver.Dialect::Postgres => "FALSE"
      }
    @core.BoolExp::And(l, r) => {
      let ls = compile_constraint_bool_exp(dialect, col_by_prop, owner_name, l)
      let rs = compile_constraint_bool_exp(dialect, col_by_prop, owner_name, r)
      "(" + ls + " AND " + rs + ")"
    }
    @core.BoolExp::Or(l, r) => {
      let ls = compile_constraint_bool_exp(dialect, col_by_prop, owner_name, l)
      let rs = compile_constraint_bool_exp(dialect, col_by_prop, owner_name, r)
      "(" + ls + " OR " + rs + ")"
    }
    @core.BoolExp::Not(inner) => {
      let s = compile_constraint_bool_exp(
        dialect, col_by_prop, owner_name, inner,
      )
      "(NOT (" + s + "))"
    }
    @core.BoolExp::FieldRef(lhs~, op~, rhs~) => {
      let lcol = match col_by_prop.get(lhs) {
        Some(c) => c
        None =>
          raise StorageError::UnknownProperty(entity=owner_name, property=lhs)
      }
      let rcol = match col_by_prop.get(rhs) {
        Some(c) => c
        None =>
          raise StorageError::UnknownProperty(entity=owner_name, property=rhs)
      }
      let ql = dialect.quote_identifier(lcol.column_name)
      let qr = dialect.quote_identifier(rcol.column_name)
      let op_sql = match op {
        @core.ScalarCompareOp::Eq => "="
        @core.ScalarCompareOp::Ne => "<>"
        @core.ScalarCompareOp::Gt => ">"
        @core.ScalarCompareOp::Gte => ">="
        @core.ScalarCompareOp::Lt => "<"
        @core.ScalarCompareOp::Lte => "<="
      }
      ql + " " + op_sql + " " + qr
    }
    @core.BoolExp::HierarchyMatch(..) =>
      raise StorageError::InvalidQuery(
        "HierarchyMatch is not supported in DDL constraint predicate on " +
        owner_name,
      )
    @core.BoolExp::Exists(..) | @core.BoolExp::NotExists(..) =>
      raise StorageError::InvalidQuery(
        "Exists/NotExists is not supported in DDL constraint predicate on " +
        owner_name,
      )
    @core.BoolExp::Atom(atom) => {
      let col = match col_by_prop.get(atom.key) {
        Some(c) => c
        None =>
          raise StorageError::UnknownProperty(
            entity=owner_name,
            property=atom.key,
          )
      }
      let qcol = dialect.quote_identifier(col.column_name)
      let lk = Some(col.logical_kind)
      match atom.op {
        @core.MatchOp::IsNull => qcol + " IS NULL"
        @core.MatchOp::IsNotNull => qcol + " IS NOT NULL"
        @core.MatchOp::Eq(v) if v.is_null() => qcol + " IS NULL"
        @core.MatchOp::Eq(v) =>
          qcol + " = " + dialect.encode_literal(v.to_json(), logical_kind=lk)
        @core.MatchOp::Ne(v) if v.is_null() => qcol + " IS NOT NULL"
        @core.MatchOp::Ne(v) =>
          qcol + " <> " + dialect.encode_literal(v.to_json(), logical_kind=lk)
        @core.MatchOp::Gt(v) if v.is_null() =>
          raise StorageError::InvalidQuery(
            "Gt does not accept Null in constraint predicate on " +
            owner_name +
            "." +
            atom.key,
          )
        @core.MatchOp::Gt(v) =>
          qcol + " > " + dialect.encode_literal(v.to_json(), logical_kind=lk)
        @core.MatchOp::Gte(v) if v.is_null() =>
          raise StorageError::InvalidQuery(
            "Gte does not accept Null in constraint predicate on " +
            owner_name +
            "." +
            atom.key,
          )
        @core.MatchOp::Gte(v) =>
          qcol + " >= " + dialect.encode_literal(v.to_json(), logical_kind=lk)
        @core.MatchOp::Lt(v) if v.is_null() =>
          raise StorageError::InvalidQuery(
            "Lt does not accept Null in constraint predicate on " +
            owner_name +
            "." +
            atom.key,
          )
        @core.MatchOp::Lt(v) =>
          qcol + " < " + dialect.encode_literal(v.to_json(), logical_kind=lk)
        @core.MatchOp::Lte(v) if v.is_null() =>
          raise StorageError::InvalidQuery(
            "Lte does not accept Null in constraint predicate on " +
            owner_name +
            "." +
            atom.key,
          )
        @core.MatchOp::Lte(v) =>
          qcol + " <= " + dialect.encode_literal(v.to_json(), logical_kind=lk)
        @core.MatchOp::In(vals) => {
          if vals.length() == 0 {
            return match dialect.dialect {
              @driver.Dialect::Sqlite => "1 = 0"
              @driver.Dialect::Postgres => "FALSE"
            }
          }
          let non_null : Array[String] = []
          let mut has_null = false
          for v in vals {
            if v.is_null() {
              has_null = true
            } else {
              non_null.push(
                dialect.encode_literal(v.to_json(), logical_kind=lk),
              )
            }
          }
          if non_null.length() == 0 {
            qcol + " IS NULL"
          } else if has_null {
            "((" +
            qcol +
            " IN (" +
            non_null.join(", ") +
            ")) OR (" +
            qcol +
            " IS NULL))"
          } else {
            qcol + " IN (" + non_null.join(", ") + ")"
          }
        }
        @core.MatchOp::NotIn(vals) => {
          if vals.length() == 0 {
            return match dialect.dialect {
              @driver.Dialect::Sqlite => "1 = 1"
              @driver.Dialect::Postgres => "TRUE"
            }
          }
          let non_null : Array[String] = []
          let mut has_null = false
          for v in vals {
            if v.is_null() {
              has_null = true
            } else {
              non_null.push(
                dialect.encode_literal(v.to_json(), logical_kind=lk),
              )
            }
          }
          if non_null.length() == 0 {
            qcol + " IS NOT NULL"
          } else if has_null {
            "((" +
            qcol +
            " NOT IN (" +
            non_null.join(", ") +
            ")) AND (" +
            qcol +
            " IS NOT NULL))"
          } else {
            qcol + " NOT IN (" + non_null.join(", ") + ")"
          }
        }
        @core.MatchOp::Contains(sub) => {
          let pat = dialect.encode_literal(
            Json::string("%" + escape_like_pattern(sub) + "%"),
          )
          qcol + " LIKE " + pat + " ESCAPE '\\'"
        }
        @core.MatchOp::StartsWith(pre) => {
          let pat = dialect.encode_literal(
            Json::string(escape_like_pattern(pre) + "%"),
          )
          qcol + " LIKE " + pat + " ESCAPE '\\'"
        }
        @core.MatchOp::EndsWith(suf) => {
          let pat = dialect.encode_literal(
            Json::string("%" + escape_like_pattern(suf)),
          )
          qcol + " LIKE " + pat + " ESCAPE '\\'"
        }
      }
    }
  }
}

///|
/// Whether a column that is not null is less than what a constraint compares it with (below 0),
/// the same, or more; `None` if the two cannot be compared.
fn compare_with_literal(
  val : @driver.SqlValue?,
  target : @core.JsonLiteral,
) -> Int32? {
  // An array or an object equals no value of a column, and is not copied to find that out.
  guard val is Some(val) && target.is_scalar() else { return None }
  @exact_int.compare_with_json(val, target.to_json())
}

///|
fn sql_value_eq_json(
  val : @driver.SqlValue?,
  target : @core.JsonLiteral,
) -> Bool {
  guard target.is_scalar() else { return false }
  match (val, target.to_json()) {
    (None, Null) | (Some(@driver.SqlValue::Null), Null) => true
    (Some(@driver.SqlValue::Text(s)), String(e)) => s == e
    (Some(@driver.SqlValue::Bool(b)), True) => b
    (Some(@driver.SqlValue::Bool(b)), False) => !b
    (Some(@driver.SqlValue::Int(1L)), True) => true
    (Some(@driver.SqlValue::Int(0L)), False) => true
    _ => compare_with_literal(val, target) == Some(0)
  }
}

///|
/// Evaluates a constraint `BoolExp` against a row's field map (used to disambiguate
/// overlapping SQLite partial unique indexes on the same column list).
fn eval_constraint_bool_exp(
  exp : @core.BoolExp,
  fields : Map[String, @driver.SqlValue],
) -> Bool {
  match exp {
    @core.BoolExp::True => true
    @core.BoolExp::False => false
    @core.BoolExp::And(l, r) =>
      eval_constraint_bool_exp(l, fields) && eval_constraint_bool_exp(r, fields)
    @core.BoolExp::Or(l, r) =>
      eval_constraint_bool_exp(l, fields) || eval_constraint_bool_exp(r, fields)
    @core.BoolExp::Not(inner) => !eval_constraint_bool_exp(inner, fields)
    @core.BoolExp::FieldRef(lhs~, op~, rhs~) =>
      match (fields.get(lhs), fields.get(rhs)) {
        (Some(lv), Some(rv)) if !lv.is_null() && !rv.is_null() => {
          let cmp = compare_sql_values_exact(lv, rv) catch { _ => None }
          match cmp {
            Some(ord) =>
              match op {
                @core.ScalarCompareOp::Eq => ord == 0
                @core.ScalarCompareOp::Ne => ord != 0
                @core.ScalarCompareOp::Gt => ord > 0
                @core.ScalarCompareOp::Gte => ord >= 0
                @core.ScalarCompareOp::Lt => ord < 0
                @core.ScalarCompareOp::Lte => ord <= 0
              }
            None => false
          }
        }
        _ => false
      }
    @core.BoolExp::HierarchyMatch(..)
    | @core.BoolExp::Exists(..)
    | @core.BoolExp::NotExists(..) => false
    @core.BoolExp::Atom(atom) => {
      let actual = fields.get(atom.key)
      match atom.op {
        @core.MatchOp::IsNull =>
          match actual {
            None | Some(@driver.SqlValue::Null) => true
            _ => false
          }
        @core.MatchOp::IsNotNull =>
          match actual {
            None | Some(@driver.SqlValue::Null) => false
            _ => true
          }
        @core.MatchOp::Eq(v) => sql_value_eq_json(actual, v)
        @core.MatchOp::Ne(v) if v.is_null() =>
          match actual {
            None | Some(@driver.SqlValue::Null) => false
            _ => true
          }
        @core.MatchOp::Ne(v) =>
          match actual {
            None | Some(@driver.SqlValue::Null) => false
            _ => !sql_value_eq_json(actual, v)
          }
        @core.MatchOp::Gt(v) =>
          compare_with_literal(actual, v) is Some(order) && order > 0
        @core.MatchOp::Gte(v) =>
          compare_with_literal(actual, v) is Some(order) && order >= 0
        @core.MatchOp::Lt(v) =>
          compare_with_literal(actual, v) is Some(order) && order < 0
        @core.MatchOp::Lte(v) =>
          compare_with_literal(actual, v) is Some(order) && order <= 0
        @core.MatchOp::In(vals) => {
          for v in vals[:] {
            if sql_value_eq_json(actual, v) {
              return true
            }
          }
          false
        }
        @core.MatchOp::NotIn(vals) => {
          let mut has_null = false
          for v in vals[:] {
            if v.is_null() {
              has_null = true
            } else if sql_value_eq_json(actual, v) {
              return false
            }
          }
          match actual {
            None | Some(@driver.SqlValue::Null) =>
              !has_null && vals.length() == 0
            _ => true
          }
        }
        @core.MatchOp::Contains(sub) =>
          match actual {
            Some(@driver.SqlValue::Text(s)) => s.contains(sub)
            _ => false
          }
        @core.MatchOp::StartsWith(pre) =>
          match actual {
            Some(@driver.SqlValue::Text(s)) => s.has_prefix(pre)
            _ => false
          }
        @core.MatchOp::EndsWith(suf) =>
          match actual {
            Some(@driver.SqlValue::Text(s)) => s.has_suffix(suf)
            _ => false
          }
      }
    }
  }
}
