///|
/// Independent in-memory semantic reference evaluator & 4-way differential referee (`M-02-S2`, `D-04`, `D-05`).
///
/// Architectural isolation guarantees:
/// - Lives in a black-box `*_test.mbt` file so MoonBit package visibility physically blocks
///   access to all private internals of `src/engine/{eval,fold,set_pushdown,query,dispatch}.mbt`.
/// - Zero calls to any `@sql_compiler` compilation function (never imports or calls SQL codegen).
/// - Interprets `@ontology.SchemaModule` AST directly according to GitHub Issue #63's
///   eight-rule "stratified row-by-row folding" formal semantics and PostgreSQL 18 Kleene 3VL.
/// - Fail-closed "unknown-is-failure": any unsupported AST/query/constraint variant raises
///   `RefOracleError::UnsupportedFeature` instead of silently skipping.

///|
priv suberror RefOracleError {
  UnsupportedFeature(String)
  EvalFailure(String)
  InvalidParam(String)
  Refused(String)
  ConstraintRefused(String)
  SafetyViolation(String)
}

///|
fn ref_oracle_err_str(e : RefOracleError) -> String {
  match e {
    RefOracleError::UnsupportedFeature(s) => "UnsupportedFeature(\{s})"
    RefOracleError::EvalFailure(s) => "EvalFailure(\{s})"
    RefOracleError::InvalidParam(s) => "InvalidParam(\{s})"
    RefOracleError::Refused(s) => "Refused(\{s})"
    RefOracleError::ConstraintRefused(s) => "ConstraintRefused(\{s})"
    RefOracleError::SafetyViolation(s) => "SafetyViolation(\{s})"
  }
}

///|
#derive(Eq)
priv enum RefTri {
  TriTrue
  TriFalse
  TriUnknown
}

///|
fn ref_tri_not(v : RefTri) -> RefTri {
  match v {
    TriTrue => TriFalse
    TriFalse => TriTrue
    TriUnknown => TriUnknown
  }
}

///|
fn ref_tri_and(a : RefTri, b : RefTri) -> RefTri {
  match (a, b) {
    (TriFalse, _) | (_, TriFalse) => TriFalse
    (TriTrue, TriTrue) => TriTrue
    _ => TriUnknown
  }
}

///|
fn ref_tri_or(a : RefTri, b : RefTri) -> RefTri {
  match (a, b) {
    (TriTrue, _) | (_, TriTrue) => TriTrue
    (TriFalse, TriFalse) => TriFalse
    _ => TriUnknown
  }
}

///|
fn ref_sql_to_tri(v : @driver.SqlValue) -> RefTri raise RefOracleError {
  match v {
    @driver.SqlValue::Bool(true) => TriTrue
    @driver.SqlValue::Bool(false) => TriFalse
    @driver.SqlValue::Null => TriUnknown
    _ =>
      raise RefOracleError::EvalFailure(
        "expected boolean or null for 3VL predicate, got \{ref_val_debug(v)}",
      )
  }
}

///|
fn ref_tri_to_sql(t : RefTri) -> @driver.SqlValue {
  match t {
    TriTrue => @driver.SqlValue::Bool(true)
    TriFalse => @driver.SqlValue::Bool(false)
    TriUnknown => @driver.SqlValue::Null
  }
}

///|
fn ref_pow10(exp : Int32) -> @bigint.BigInt {
  let mut acc = @bigint.BigInt::from_int(1)
  let ten = @bigint.BigInt::from_int(10)
  for _i = 0; _i < exp; _i = _i + 1 {
    acc = acc * ten
  }
  acc
}

///|
/// Unicode scalar order comparison, which is bit-for-bit identical to UTF-8 byte order (`COLLATE "C"`).
fn ref_utf8_c_compare(a : String, b : String) -> Int32 {
  let ca = a.to_array()
  let cb = b.to_array()
  let la = ca.length()
  let lb = cb.length()
  let min_len = if la < lb { la } else { lb }
  for i = 0; i < min_len; i = i + 1 {
    let va = ca[i].to_int()
    let vb = cb[i].to_int()
    if va < vb {
      return -1
    } else if va > vb {
      return 1
    }
  }
  if la < lb {
    -1
  } else if la > lb {
    1
  } else {
    0
  }
}

///|
fn ref_parse_bigint(s : String) -> @bigint.BigInt raise RefOracleError {
  let chars = s.to_array()
  if chars.length() == 0 {
    raise RefOracleError::EvalFailure("empty bigint string")
  }
  let mut idx = 0
  let mut neg = false
  if chars[0] == '-' {
    neg = true
    idx = 1
  } else if chars[0] == '+' {
    idx = 1
  }
  let ten = @bigint.BigInt::from_int(10)
  let mut acc = @bigint.BigInt::from_int(0)
  for i = idx; i < chars.length(); i = i + 1 {
    let ch = chars[i]
    if ch < '0' || ch > '9' {
      raise RefOracleError::EvalFailure("invalid bigint digit in \{s}")
    }
    acc = acc * ten + @bigint.BigInt::from_int(ch.to_int() - '0'.to_int())
  }
  if neg {
    -acc
  } else {
    acc
  }
}

///|
fn ref_format_decimal(u : @bigint.BigInt, scale : Int32) -> String {
  let zero = @bigint.BigInt::from_int(0)
  let is_neg = u < zero
  let abs_u = if is_neg { -u } else { u }
  let raw = abs_u.to_string()
  let sign = if is_neg { "-" } else { "" }
  if scale <= 0 {
    return "\{sign}\{raw}"
  }
  let s = scale
  if raw.length() <= s {
    let buf = StringBuilder()
    buf.write_string(sign)
    buf.write_string("0.")
    for _i = 0; _i < s - raw.length(); _i = _i + 1 {
      buf.write_char('0')
    }
    buf.write_string(raw)
    buf.to_string()
  } else {
    let split = raw.length() - s
    let buf = StringBuilder()
    buf.write_string(sign)
    let chars = raw.to_array()
    for i = 0; i < split; i = i + 1 {
      buf.write_char(chars[i])
    }
    buf.write_char('.')
    for i = split; i < chars.length(); i = i + 1 {
      buf.write_char(chars[i])
    }
    buf.to_string()
  }
}

///|
fn ref_val_debug(v : @driver.SqlValue) -> String {
  match v {
    @driver.SqlValue::Null => "NULL"
    @driver.SqlValue::Int(n) => "Int(\{n})"
    @driver.SqlValue::Float(f) => "Float(\{f})"
    @driver.SqlValue::Decimal(_) =>
      match v.as_decimal_unscaled() {
        Some((u, s)) => "Decimal(\{ref_format_decimal(u, s)})"
        None => "Decimal(?)"
      }
    @driver.SqlValue::Text(s) => "Text(\{s})"
    @driver.SqlValue::Bool(b) => "Bool(\{b})"
    @driver.SqlValue::Bytes(bs) => "Bytes(len=\{bs.length()})"
  }
}

///|
/// Formats a non-null SqlValue to PostgreSQL `::text` representation (matching `_Change_` and KP key hashing).
fn ref_pg_text_of_val(
  v : @driver.SqlValue,
  col_type : @ontology.ColumnValueType?,
) -> String? {
  match v {
    @driver.SqlValue::Null => None
    @driver.SqlValue::Int(n) => Some(n.to_string())
    @driver.SqlValue::Bool(b) => Some(if b { "true" } else { "false" })
    @driver.SqlValue::Text(s) => Some(s)
    @driver.SqlValue::Float(f) => Some(f.to_string())
    @driver.SqlValue::Decimal(_) =>
      match v.as_decimal_unscaled() {
        Some((u, s)) => {
          let target_scale = match col_type {
            Some(@ontology.ColumnValueType::Decimal(scale~, ..)) => scale
            _ => s
          }
          let norm_u = ref_rescale_bigint(u, s, target_scale)
          Some(ref_format_decimal(norm_u, target_scale))
        }
        None => None
      }
    @driver.SqlValue::Bytes(bs) => {
      let hex = "0123456789abcdef".to_array()
      let buf = StringBuilder()
      buf.write_string("\\x")
      for i = 0; i < bs.length(); i = i + 1 {
        let b = bs[i].to_int()
        buf.write_char(hex[(b >> 4) & 0xF])
        buf.write_char(hex[b & 0xF])
      }
      Some(buf.to_string())
    }
  }
}

///|
fn ref_rescale_bigint(
  u : @bigint.BigInt,
  from_scale : Int32,
  to_scale : Int32,
) -> @bigint.BigInt {
  if from_scale == to_scale {
    u
  } else if to_scale > from_scale {
    u * ref_pow10(to_scale - from_scale)
  } else {
    u / ref_pow10(from_scale - to_scale)
  }
}

///|
/// Exact BigInt 5-mode rounded division: `(num_u * 10^-num_s) / (den_u * 10^-den_s)` rounded to `out_scale`.
fn ref_round_div_bigint(
  num_u : @bigint.BigInt,
  num_s : Int32,
  den_u : @bigint.BigInt,
  den_s : Int32,
  out_scale : Int32,
  mode : @ontology.RoundingMode,
) -> @bigint.BigInt raise RefOracleError {
  let zero = @bigint.BigInt::from_int(0)
  if den_u == zero {
    raise RefOracleError::EvalFailure("division by zero")
  }
  let shift = out_scale + den_s - num_s
  let (scaled_num, scaled_den) = if shift >= 0 {
    (num_u * ref_pow10(shift), den_u)
  } else {
    (num_u, den_u * ref_pow10(-shift))
  }
  let is_neg = (scaled_num < zero && scaled_den > zero) ||
    (scaled_num > zero && scaled_den < zero)
  let abs_num = if scaled_num < zero { -scaled_num } else { scaled_num }
  let abs_den = if scaled_den < zero { -scaled_den } else { scaled_den }
  let q = abs_num / abs_den
  let r = abs_num % abs_den
  let one = @bigint.BigInt::from_int(1)
  let two = @bigint.BigInt::from_int(2)
  let mag = match mode {
    @ontology.RoundingMode::HalfUp =>
      if r * two >= abs_den {
        q + one
      } else {
        q
      }
    @ontology.RoundingMode::HalfEven =>
      if r * two > abs_den || (r * two == abs_den && q % two != zero) {
        q + one
      } else {
        q
      }
    @ontology.RoundingMode::Floor =>
      if is_neg && r > zero {
        q + one
      } else {
        q
      }
    @ontology.RoundingMode::Ceil =>
      if !is_neg && r > zero {
        q + one
      } else {
        q
      }
    @ontology.RoundingMode::Truncate => q
  }
  if is_neg && mag != zero {
    -mag
  } else {
    mag
  }
}

///|
/// Normalizes a value when storing into a declared column type (e.g. Decimal scale coercion).
fn ref_coerce_for_col(
  v : @driver.SqlValue,
  ty : @ontology.ColumnValueType,
) -> @driver.SqlValue raise RefOracleError {
  if v == @driver.SqlValue::Null {
    return @driver.SqlValue::Null
  }
  match ty {
    @ontology.ColumnValueType::Decimal(precision~, scale~) =>
      match v {
        @driver.SqlValue::Int(n) => {
          let u = @bigint.BigInt::from_int64(n) * ref_pow10(scale)
          let limit = ref_pow10(precision)
          let abs_u = if u < @bigint.BigInt::from_int(0) { -u } else { u }
          if abs_u >= limit {
            raise RefOracleError::ConstraintRefused("numeric field overflow")
          }
          @driver.SqlValue::decimal_from_unscaled(u, scale~)
        }
        @driver.SqlValue::Decimal(_) =>
          match v.as_decimal_unscaled() {
            Some((u, s)) => {
              let nu = if s == scale {
                u
              } else if scale > s {
                u * ref_pow10(scale - s)
              } else {
                // PG NUMERIC rounds half-away-from-zero when casting to smaller scale
                ref_round_div_bigint(
                  u,
                  s,
                  @bigint.BigInt::from_int(1),
                  0,
                  scale,
                  @ontology.RoundingMode::HalfUp,
                )
              }
              let limit = ref_pow10(precision)
              let abs_u = if nu < @bigint.BigInt::from_int(0) {
                -nu
              } else {
                nu
              }
              if abs_u >= limit {
                raise RefOracleError::ConstraintRefused(
                  "numeric field overflow",
                )
              }
              @driver.SqlValue::decimal_from_unscaled(nu, scale~)
            }
            None => raise RefOracleError::EvalFailure("invalid decimal value")
          }
        _ =>
          raise RefOracleError::EvalFailure(
            "type mismatch for Decimal column: \{ref_val_debug(v)}",
          )
      }
    @ontology.ColumnValueType::Int64 | @ontology.ColumnValueType::TimestampMs =>
      match v {
        @driver.SqlValue::Int(_) => v
        _ =>
          raise RefOracleError::EvalFailure(
            "type mismatch for Int64/TimestampMs column: \{ref_val_debug(v)}",
          )
      }
    @ontology.ColumnValueType::Text =>
      match v {
        @driver.SqlValue::Text(_) => v
        _ =>
          raise RefOracleError::EvalFailure(
            "type mismatch for Text column: \{ref_val_debug(v)}",
          )
      }
    @ontology.ColumnValueType::Json =>
      match v {
        @driver.SqlValue::Text(s) => {
          let parsed = @text.parse_json_strict(s) catch {
            e =>
              raise RefOracleError::InvalidParam(
                "invalid json text: \{e.to_string()}",
              )
          }
          @driver.SqlValue::Text(
            @text.json_text(@text.json_with_sorted_keys(parsed)),
          )
        }
        _ =>
          raise RefOracleError::EvalFailure(
            "type mismatch for Json column: \{ref_val_debug(v)}",
          )
      }
    @ontology.ColumnValueType::Bool =>
      match v {
        @driver.SqlValue::Bool(_) => v
        _ =>
          raise RefOracleError::EvalFailure(
            "type mismatch for Bool column: \{ref_val_debug(v)}",
          )
      }
    @ontology.ColumnValueType::Bytes =>
      match v {
        @driver.SqlValue::Bytes(_) => v
        _ =>
          raise RefOracleError::EvalFailure(
            "type mismatch for Bytes column: \{ref_val_debug(v)}",
          )
      }
    @ontology.ColumnValueType::Vector(..)
    | @ontology.ColumnValueType::TextArray
    | @ontology.ColumnValueType::IntArray =>
      raise RefOracleError::UnsupportedFeature(
        "column type Vector/TextArray/IntArray not supported in reference evaluator",
      )
  }
}

///|
/// Semantic value equality (handling Decimal scale normalization and Json canonicalization).
fn ref_values_equal(a : @driver.SqlValue, b : @driver.SqlValue) -> Bool {
  match (a, b) {
    (@driver.SqlValue::Null, @driver.SqlValue::Null) => true
    (@driver.SqlValue::Int(x), @driver.SqlValue::Int(y)) => x == y
    (@driver.SqlValue::Bool(x), @driver.SqlValue::Bool(y)) => x == y
    (@driver.SqlValue::Text(x), @driver.SqlValue::Text(y)) => x == y
    (@driver.SqlValue::Bytes(x), @driver.SqlValue::Bytes(y)) => x == y
    (@driver.SqlValue::Float(x), @driver.SqlValue::Float(y)) => x == y
    (@driver.SqlValue::Decimal(_), @driver.SqlValue::Decimal(_)) =>
      match (a.as_decimal_unscaled(), b.as_decimal_unscaled()) {
        (Some((ua, sa)), Some((ub, sb))) =>
          if sa == sb {
            ua == ub
          } else if sa > sb {
            ua == ub * ref_pow10(sa - sb)
          } else {
            ua * ref_pow10(sb - sa) == ub
          }
        _ => false
      }
    (@driver.SqlValue::Int(x), @driver.SqlValue::Decimal(_)) =>
      match b.as_decimal_unscaled() {
        Some((ub, sb)) => @bigint.BigInt::from_int64(x) * ref_pow10(sb) == ub
        None => false
      }
    (@driver.SqlValue::Decimal(_), @driver.SqlValue::Int(y)) =>
      match a.as_decimal_unscaled() {
        Some((ua, sa)) => ua == @bigint.BigInt::from_int64(y) * ref_pow10(sa)
        None => false
      }
    _ => false
  }
}

///|
/// Semantic value ordering (non-null values only): returns <0, 0, >0.
fn ref_values_compare(
  a : @driver.SqlValue,
  b : @driver.SqlValue,
) -> Int32 raise RefOracleError {
  match (a, b) {
    (@driver.SqlValue::Int(x), @driver.SqlValue::Int(y)) =>
      if x < y {
        -1
      } else if x > y {
        1
      } else {
        0
      }
    (@driver.SqlValue::Bool(x), @driver.SqlValue::Bool(y)) =>
      match (x, y) {
        (false, true) => -1
        (true, false) => 1
        _ => 0
      }
    (@driver.SqlValue::Text(x), @driver.SqlValue::Text(y)) =>
      ref_utf8_c_compare(x, y)
    (@driver.SqlValue::Decimal(_), @driver.SqlValue::Decimal(_)) =>
      match (a.as_decimal_unscaled(), b.as_decimal_unscaled()) {
        (Some((ua, sa)), Some((ub, sb))) => {
          let (na, nb) = if sa == sb {
            (ua, ub)
          } else if sa > sb {
            (ua, ub * ref_pow10(sa - sb))
          } else {
            (ua * ref_pow10(sb - sa), ub)
          }
          if na < nb {
            -1
          } else if na > nb {
            1
          } else {
            0
          }
        }
        _ => raise RefOracleError::EvalFailure("invalid decimal comparison")
      }
    (@driver.SqlValue::Int(x), @driver.SqlValue::Decimal(_)) =>
      match b.as_decimal_unscaled() {
        Some((ub, sb)) => {
          let na = @bigint.BigInt::from_int64(x) * ref_pow10(sb)
          if na < ub {
            -1
          } else if na > ub {
            1
          } else {
            0
          }
        }
        None => raise RefOracleError::EvalFailure("invalid decimal comparison")
      }
    (@driver.SqlValue::Decimal(_), @driver.SqlValue::Int(y)) =>
      match a.as_decimal_unscaled() {
        Some((ua, sa)) => {
          let nb = @bigint.BigInt::from_int64(y) * ref_pow10(sa)
          if ua < nb {
            -1
          } else if ua > nb {
            1
          } else {
            0
          }
        }
        None => raise RefOracleError::EvalFailure("invalid decimal comparison")
      }
    _ =>
      raise RefOracleError::EvalFailure(
        "cannot compare values \{ref_val_debug(a)} and \{ref_val_debug(b)}",
      )
  }
}

///|
fn ref_priority_type_rank(v : @driver.SqlValue) -> Int32 {
  match v {
    @driver.SqlValue::Int(_) | @driver.SqlValue::Decimal(_) => 0
    @driver.SqlValue::Float(_) => 1
    @driver.SqlValue::Text(_) => 2
    @driver.SqlValue::Bool(_) => 3
    @driver.SqlValue::Bytes(_) => 4
    @driver.SqlValue::Null => 5
  }
}

///|
fn ref_compare_bytes_lex(a : Bytes, b : Bytes) -> Int32 {
  let la = a.length()
  let lb = b.length()
  let min_len = if la < lb { la } else { lb }
  for i = 0; i < min_len; i = i + 1 {
    let ba = a[i].to_int()
    let bb = b[i].to_int()
    if ba < bb {
      return -1
    } else if ba > bb {
      return 1
    }
  }
  if la < lb {
    -1
  } else if la > lb {
    1
  } else {
    0
  }
}

///|
/// Total-order priority comparator isomorphic to `sql_value_compare_semantic` (`F-05`):
/// compares fixed `type_rank` first (`Int|Decimal < Float < Text < Bool < Bytes < Null`),
/// preserving strict `ref_values_compare` checks for regular query/filter expressions.
fn ref_priority_values_compare(
  a : @driver.SqlValue,
  b : @driver.SqlValue,
) -> Int32 raise RefOracleError {
  let ra = ref_priority_type_rank(a)
  let rb = ref_priority_type_rank(b)
  if ra != rb {
    return if ra < rb { -1 } else { 1 }
  }
  match (a, b) {
    (@driver.SqlValue::Float(x), @driver.SqlValue::Float(y)) =>
      if x < y {
        -1
      } else if x > y {
        1
      } else {
        0
      }
    (@driver.SqlValue::Bytes(x), @driver.SqlValue::Bytes(y)) =>
      ref_compare_bytes_lex(x, y)
    (@driver.SqlValue::Null, @driver.SqlValue::Null) => 0
    _ => ref_values_compare(a, b)
  }
}

///|
fn ref_as_numeric_decimal(
  v : @driver.SqlValue,
) -> (@bigint.BigInt, Int32) raise RefOracleError {
  match v {
    @driver.SqlValue::Int(n) => (@bigint.BigInt::from_int64(n), 0)
    @driver.SqlValue::Decimal(_) =>
      match v.as_decimal_unscaled() {
        Some(pair) => pair
        None => raise RefOracleError::EvalFailure("invalid decimal")
      }
    _ =>
      raise RefOracleError::EvalFailure(
        "expected numeric value, got \{ref_val_debug(v)}",
      )
  }
}

///|
fn ref_numeric_add(
  a : @driver.SqlValue,
  b : @driver.SqlValue,
) -> @driver.SqlValue raise RefOracleError {
  match (a, b) {
    (@driver.SqlValue::Null, _) | (_, @driver.SqlValue::Null) =>
      @driver.SqlValue::Null
    (@driver.SqlValue::Text(sa), @driver.SqlValue::Text(sb)) =>
      @driver.SqlValue::Text("\{sa}\{sb}")
    (@driver.SqlValue::Int(x), @driver.SqlValue::Int(y)) =>
      @driver.SqlValue::Int(x + y)
    _ => {
      let (ua, sa) = ref_as_numeric_decimal(a)
      let (ub, sb) = ref_as_numeric_decimal(b)
      let s = if sa >= sb { sa } else { sb }
      let na = if sa < s { ua * ref_pow10(s - sa) } else { ua }
      let nb = if sb < s { ub * ref_pow10(s - sb) } else { ub }
      @driver.SqlValue::decimal_from_unscaled(na + nb, scale=s)
    }
  }
}

///|
fn ref_numeric_sub(
  a : @driver.SqlValue,
  b : @driver.SqlValue,
) -> @driver.SqlValue raise RefOracleError {
  match (a, b) {
    (@driver.SqlValue::Null, _) | (_, @driver.SqlValue::Null) =>
      @driver.SqlValue::Null
    (@driver.SqlValue::Int(x), @driver.SqlValue::Int(y)) =>
      @driver.SqlValue::Int(x - y)
    _ => {
      let (ua, sa) = ref_as_numeric_decimal(a)
      let (ub, sb) = ref_as_numeric_decimal(b)
      let s = if sa >= sb { sa } else { sb }
      let na = if sa < s { ua * ref_pow10(s - sa) } else { ua }
      let nb = if sb < s { ub * ref_pow10(s - sb) } else { ub }
      @driver.SqlValue::decimal_from_unscaled(na - nb, scale=s)
    }
  }
}

///|
fn ref_numeric_mul(
  a : @driver.SqlValue,
  b : @driver.SqlValue,
) -> @driver.SqlValue raise RefOracleError {
  match (a, b) {
    (@driver.SqlValue::Null, _) | (_, @driver.SqlValue::Null) =>
      @driver.SqlValue::Null
    (@driver.SqlValue::Int(x), @driver.SqlValue::Int(y)) =>
      @driver.SqlValue::Int(x * y)
    _ => {
      let (ua, sa) = ref_as_numeric_decimal(a)
      let (ub, sb) = ref_as_numeric_decimal(b)
      @driver.SqlValue::decimal_from_unscaled(ua * ub, scale=sa + sb)
    }
  }
}

///|
fn ref_numeric_div(
  a : @driver.SqlValue,
  b : @driver.SqlValue,
) -> @driver.SqlValue raise RefOracleError {
  match (a, b) {
    (@driver.SqlValue::Null, _) | (_, @driver.SqlValue::Null) =>
      @driver.SqlValue::Null
    (@driver.SqlValue::Int(x), @driver.SqlValue::Int(y)) => {
      if y == 0L {
        raise RefOracleError::EvalFailure("division by zero")
      }
      @driver.SqlValue::Int(x / y)
    }
    _ => {
      let (ua, sa) = ref_as_numeric_decimal(a)
      let (ub, sb) = ref_as_numeric_decimal(b)
      let out_s = if sa >= sb { sa } else { sb }
      let q = ref_round_div_bigint(
        ua,
        sa,
        ub,
        sb,
        out_s,
        @ontology.RoundingMode::Truncate,
      )
      @driver.SqlValue::decimal_from_unscaled(q, scale=out_s)
    }
  }
}

///|
fn ref_numeric_mod(
  a : @driver.SqlValue,
  b : @driver.SqlValue,
) -> @driver.SqlValue raise RefOracleError {
  match (a, b) {
    (@driver.SqlValue::Null, _) | (_, @driver.SqlValue::Null) =>
      @driver.SqlValue::Null
    (@driver.SqlValue::Int(x), @driver.SqlValue::Int(y)) => {
      if y == 0L {
        raise RefOracleError::EvalFailure("modulo by zero")
      }
      @driver.SqlValue::Int(x % y)
    }
    _ => {
      let (ua, sa) = ref_as_numeric_decimal(a)
      let (ub, sb) = ref_as_numeric_decimal(b)
      if ub == @bigint.BigInt::from_int(0) {
        raise RefOracleError::EvalFailure("modulo by zero")
      }
      let s = if sa >= sb { sa } else { sb }
      let na = if sa < s { ua * ref_pow10(s - sa) } else { ua }
      let nb = if sb < s { ub * ref_pow10(s - sb) } else { ub }
      @driver.SqlValue::decimal_from_unscaled(na % nb, scale=s)
    }
  }
}

///|
/// PG 1-based `SUBSTRING(str FROM start FOR length)`.
fn ref_pg_substring(s : String, start_0based : Int32, length : Int32) -> String {
  if length <= 0 {
    return ""
  }
  let chars = s.to_array()
  let n = chars.length()
  let idx = if start_0based < 0 { 0 } else { start_0based }
  if idx >= n {
    return ""
  }
  let end = if idx + length < n { idx + length } else { n }
  let buf = StringBuilder()
  for i = idx; i < end; i = i + 1 {
    buf.write_char(chars[i])
  }
  buf.to_string()
}

///|
fn ref_val_to_json(v : @driver.SqlValue) -> @json.Json raise RefOracleError {
  match v {
    @driver.SqlValue::Null => @json.Json::null()
    @driver.SqlValue::Bool(b) => @json.Json::boolean(b)
    @driver.SqlValue::Int(n) => @json.Json::number(n.to_double())
    @driver.SqlValue::Float(f) => @json.Json::number(f)
    @driver.SqlValue::Text(s) => @json.Json::string(s)
    @driver.SqlValue::Decimal(_) =>
      match v.as_decimal_unscaled() {
        Some((u, s)) => @json.Json::string(ref_format_decimal(u, s))
        None => raise RefOracleError::EvalFailure("invalid decimal in json")
      }
    @driver.SqlValue::Bytes(_) =>
      raise RefOracleError::UnsupportedFeature("Bytes inside JsonObject")
  }
}

///|
priv struct RefRow {
  id : String
  mut version : Int64
  cols : Map[String, @driver.SqlValue]
  mut kp_multiplicity : Int64?
}

///|
fn RefRow::clone(self : RefRow) -> RefRow {
  let c : Map[String, @driver.SqlValue] = Map([])
  for k, v in self.cols {
    c[k] = v
  }
  {
    id: self.id,
    version: self.version,
    cols: c,
    kp_multiplicity: self.kp_multiplicity,
  }
}

///|
#derive(Eq)
priv struct RefChangeRecord {
  layer : Int32
  entity : String
  row_id : String
  col_name : String
  old_val : String?
  new_val : String?
}

///|
fn ref_change_debug(c : RefChangeRecord) -> String {
  let ov = match c.old_val {
    Some(s) => "'\{s}'"
    None => "NULL"
  }
  let nv = match c.new_val {
    Some(s) => "'\{s}'"
    None => "NULL"
  }
  "(L\{c.layer} \{c.entity}(\{c.row_id}).\{c.col_name}: \{ov} -> \{nv})"
}

///|
fn ref_changes_debug(cs : Array[RefChangeRecord]) -> String {
  let buf = StringBuilder()
  buf.write_char('[')
  for i = 0; i < cs.length(); i = i + 1 {
    if i > 0 {
      buf.write_string(", ")
    }
    buf.write_string(ref_change_debug(cs[i]))
  }
  buf.write_char(']')
  buf.to_string()
}

///|
fn ref_change_compare(a : RefChangeRecord, b : RefChangeRecord) -> Int32 {
  if a.layer != b.layer {
    return if a.layer < b.layer { -1 } else { 1 }
  }
  let ce = ref_utf8_c_compare(a.entity, b.entity)
  if ce != 0 {
    return ce
  }
  let cr = ref_utf8_c_compare(a.row_id, b.row_id)
  if cr != 0 {
    return cr
  }
  let cc = ref_utf8_c_compare(a.col_name, b.col_name)
  if cc != 0 {
    return cc
  }
  let co = match (a.old_val, b.old_val) {
    (None, None) => 0
    (None, Some(_)) => -1
    (Some(_), None) => 1
    (Some(x), Some(y)) => ref_utf8_c_compare(x, y)
  }
  if co != 0 {
    return co
  }
  match (a.new_val, b.new_val) {
    (None, None) => 0
    (None, Some(_)) => -1
    (Some(_), None) => 1
    (Some(x), Some(y)) => ref_utf8_c_compare(x, y)
  }
}

///|
#derive(Eq)
priv enum RefOutcomeStatus {
  Ok(@engine.DispatchOutcome)
  Refused(String)
  ConstraintRefused
  SafetyViolation(String)
  InvalidParam
}

///|
fn ref_outcome_debug(o : @engine.DispatchOutcome) -> String {
  match o {
    @engine.DispatchOutcome::Unit => "Unit"
    @engine.DispatchOutcome::CreatedIds(entity~, ids~) => {
      let buf = StringBuilder()
      buf.write_string("CreatedIds(\{entity}, [")
      for i = 0; i < ids.length(); i = i + 1 {
        if i > 0 {
          buf.write_string(", ")
        }
        buf.write_string(ids[i])
      }
      buf.write_string("])")
      buf.to_string()
    }
    @engine.DispatchOutcome::UpdatedVersion(entity~, version~) =>
      "UpdatedVersion(\{entity}, \{version})"
    @engine.DispatchOutcome::Projected(entity~, rows~) =>
      "Projected(\{entity}, rows=\{rows.length()})"
  }
}

///|
fn ref_status_debug(s : RefOutcomeStatus) -> String {
  match s {
    RefOutcomeStatus::Ok(o) => "Ok(\{ref_outcome_debug(o)})"
    RefOutcomeStatus::Refused(c) => "Refused(\{c})"
    RefOutcomeStatus::ConstraintRefused => "ConstraintRefused"
    RefOutcomeStatus::SafetyViolation(k) => "SafetyViolation(\{k})"
    RefOutcomeStatus::InvalidParam => "InvalidParam"
  }
}

///|
fn ref_opt_i64_debug(v : Int64?) -> String {
  match v {
    Some(n) => "Some(\{n})"
    None => "None"
  }
}

///|
priv struct RefDispatchResult {
  status : RefOutcomeStatus
  changes : Array[RefChangeRecord]
  prev_versions : Map[(String, String), Int64]
  direct_write_layers : Map[(String, String), Int64]
  host_ivm_refresh_ops : Map[(String, String), Int64]
  lookup_anchor_hits : Map[(String, String), Int64]
  ivm_mutated : Map[(String, String), Bool]
  extremum_refreshed : Map[(String, String), Bool]
  ivm_refreshed : Map[(String, String), Bool]
  surviving_touched_by_ent : Map[String, Array[String]]
}

///|
/// Independent in-memory database state + AST metadata compiled directly from `@ontology.SchemaModule`.
priv struct RefOracleDb {
  entities : Map[String, @ontology.EntitySpec]
  entity_order : Array[String]
  col_map : Map[(String, String), @ontology.ColumnDecl]
  state_cols : Map[String, Array[String]]
  interactions : Map[String, @ontology.InteractionDecl]
  cascade_rules : Array[@ontology.CascadeRuleDecl]
  policies_by_ent : Map[String, Array[@ontology.PolicySpec]]
  queries : Map[String, @ontology.QuerySpec]
  derived_topo : Array[@ontology.DerivedColumnDecl]
  kp_entities : Map[String, Bool]
  subject_entity_list : Array[String]
  fk_targets : Map[@ontology.ColRef, String]
  // Live tables: entity -> row_id -> RefRow
  tables : Map[String, Map[String, RefRow]]
}

///|
fn ref_clone_tables(
  tables : Map[String, Map[String, RefRow]],
) -> Map[String, Map[String, RefRow]] {
  let out : Map[String, Map[String, RefRow]] = Map([])
  for ent, rows in tables {
    let m : Map[String, RefRow] = Map([])
    for rid, r in rows {
      m[rid] = r.clone()
    }
    out[ent] = m
  }
  out
}

///|
fn ref_collect_derived_dep_entities_cols(
  d : @ontology.DerivedColumnDecl,
) -> Array[@ontology.ColRef] {
  let deps : Array[@ontology.ColRef] = []
  let ent = d.entity()
  match d.def() {
    @ontology.DerivedDef::SameRowScalar(expr~) =>
      for cr in @ontology.extract_expr_reads(expr) {
        deps.push(cr)
      }
    @ontology.DerivedDef::GroupAggregate(
      source_entity~,
      group_by_fks~,
      agg~,
      filter~,
    ) => {
      for fk in group_by_fks {
        deps.push(@ontology.ColRef::new(source_entity, fk.child_fk_col))
        deps.push(@ontology.ColRef::new(ent, fk.parent_ref_col))
      }
      match agg {
        @ontology.AggOp::Count => ()
        @ontology.AggOp::Sum(e)
        | @ontology.AggOp::Average(expr=e, ..)
        | @ontology.AggOp::Any(e)
        | @ontology.AggOp::Every(e) =>
          for cr in @ontology.extract_expr_reads(e) {
            deps.push(cr)
          }
        @ontology.AggOp::WeightedSum(value~, weight~) => {
          for cr in @ontology.extract_expr_reads(value) {
            deps.push(cr)
          }
          for cr in @ontology.extract_expr_reads(weight) {
            deps.push(cr)
          }
        }
      }
      match filter {
        Some(f) =>
          for cr in @ontology.extract_expr_reads(f) {
            deps.push(cr)
          }
        None => ()
      }
    }
    @ontology.DerivedDef::Extremum(
      source_entity~,
      group_by_fks~,
      order_col~,
      value_col~,
      filter~,
      ..
    ) => {
      for fk in group_by_fks {
        deps.push(@ontology.ColRef::new(source_entity, fk.child_fk_col))
        deps.push(@ontology.ColRef::new(ent, fk.parent_ref_col))
      }
      deps.push(@ontology.ColRef::new(source_entity, order_col))
      deps.push(@ontology.ColRef::new(source_entity, value_col))
      match filter {
        Some(f) =>
          for cr in @ontology.extract_expr_reads(f) {
            deps.push(cr)
          }
        None => ()
      }
    }
    @ontology.DerivedDef::Lookup(pointer_fk~, target_entity~, target_col~) => {
      deps.push(@ontology.ColRef::new(ent, pointer_fk.child_fk_col))
      deps.push(@ontology.ColRef::new(target_entity, pointer_fk.parent_ref_col))
      deps.push(@ontology.ColRef::new(target_entity, target_col))
    }
    @ontology.DerivedDef::KeyedProjection(
      source_entity~,
      key_cols~,
      value_expr~,
      reducer~,
      filter~,
      extra_sources~,
    ) => {
      for kc in key_cols {
        deps.push(@ontology.ColRef::new(source_entity, kc))
      }
      for cr in @ontology.extract_expr_reads(value_expr) {
        deps.push(cr)
      }
      match reducer {
        Some(@ontology.ProjectionReducer::Sum(e)) =>
          for cr in @ontology.extract_expr_reads(e) {
            deps.push(cr)
          }
        _ => ()
      }
      match filter {
        Some(f) =>
          for cr in @ontology.extract_expr_reads(f) {
            deps.push(cr)
          }
        None => ()
      }
      for es in extra_sources {
        for kc in es.key_cols {
          deps.push(@ontology.ColRef::new(es.source_entity, kc))
        }
        for cr in @ontology.extract_expr_reads(es.value_expr) {
          deps.push(cr)
        }
        match es.reducer {
          Some(@ontology.ProjectionReducer::Sum(e)) =>
            for cr in @ontology.extract_expr_reads(e) {
              deps.push(cr)
            }
          _ => ()
        }
        match es.filter {
          Some(f) =>
            for cr in @ontology.extract_expr_reads(f) {
              deps.push(cr)
            }
          None => ()
        }
      }
    }
  }
  deps
}

///|
fn RefOracleDb::new(
  modules : Array[@ontology.SchemaModule],
) -> RefOracleDb raise RefOracleError {
  let entities : Map[String, @ontology.EntitySpec] = Map([])
  let entity_order : Array[String] = []
  let col_map : Map[(String, String), @ontology.ColumnDecl] = Map([])
  let state_cols : Map[String, Array[String]] = Map([])
  let interactions : Map[String, @ontology.InteractionDecl] = Map([])
  let cascade_rules : Array[@ontology.CascadeRuleDecl] = []
  let policies_by_ent : Map[String, Array[@ontology.PolicySpec]] = Map([])
  let queries : Map[String, @ontology.QuerySpec] = Map([])
  let all_derived : Array[@ontology.DerivedColumnDecl] = []
  let kp_entities : Map[String, Bool] = Map([])
  let subject_entities : Map[String, Bool] = Map([])
  let fk_targets : Map[@ontology.ColRef, String] = Map([])
  let tables : Map[String, Map[String, RefRow]] = Map([])

  for m in modules {
    for e in m.entities {
      let ename = e.name()
      entities[ename] = e
      entity_order.push(ename)
      tables[ename] = Map([])
      let scs : Array[String] = []
      for c in e.columns() {
        col_map[(ename, c.name)] = c
        let cr = @ontology.ColRef::new(ename, c.name)
        match c.role {
          @ontology.ColumnRoleKind::State(..) => scs.push(c.name)
          @ontology.ColumnRoleKind::ImmutableRef(target_entity~, ..) =>
            fk_targets[cr] = target_entity
          _ => ()
        }
        match c.mutable_ref_target {
          Some((te, _)) => fk_targets[cr] = te
          None => ()
        }
        match c.sensitivity {
          @ontology.FieldSensitivity::Personal(subject_entity~, ..)
          | @ontology.FieldSensitivity::SecretPersonal(subject_entity~, ..) =>
            subject_entities[subject_entity] = true
          _ => ()
        }
      }
      for fk in e.foreign_keys() {
        fk_targets[@ontology.ColRef::new(ename, fk.child_fk_col)] = fk.target_entity
      }
      state_cols[ename] = scs
      for d in e.derived() {
        all_derived.push(d)
        match d.def() {
          @ontology.DerivedDef::KeyedProjection(..) => kp_entities[ename] = true
          _ => ()
        }
      }
    }
    for inter in m.interactions {
      interactions[inter.name] = inter
    }
    for cr in m.cascade_rules {
      cascade_rules.push(cr)
    }
    for p in m.policies {
      match policies_by_ent.get(p.entity) {
        Some(arr) => arr.push(p)
        None => policies_by_ent[p.entity] = [p]
      }
    }
    for q in m.queries {
      queries[q.name] = q
    }
  }
  entity_order.sort_by(ref_utf8_c_compare)

  // Topological sort of derived columns independently from `@plan`
  let derived_by_key : Map[@ontology.ColRef, Int32] = Map([])
  for i = 0; i < all_derived.length(); i = i + 1 {
    let d = all_derived[i]
    derived_by_key[@ontology.ColRef::new(d.entity(), d.col())] = i
  }
  let n = all_derived.length()
  let adj : Array[Array[Int32]] = Array::makei(n, fn(_) { [] })
  let indeg : Array[Int32] = Array::make(n, 0)
  for i = 0; i < n; i = i + 1 {
    let d = all_derived[i]
    let deps = ref_collect_derived_dep_entities_cols(d)
    let seen : Map[Int32, Bool] = Map([])
    for dep in deps {
      match derived_by_key.get(dep) {
        Some(dep_idx) =>
          if dep_idx != i && !seen.contains(dep_idx) {
            seen[dep_idx] = true
            adj[dep_idx].push(i)
            indeg[i] = indeg[i] + 1
          }
        None => ()
      }
    }
    // Also ensure any derived col reading a KP entity's key/non-derived col runs AFTER that KP entity's KP cols
    for dep in deps {
      if kp_entities.contains(dep.entity) && dep.entity != d.entity() {
        for j = 0; j < n; j = j + 1 {
          if all_derived[j].entity() == dep.entity && !seen.contains(j) {
            match all_derived[j].def() {
              @ontology.DerivedDef::KeyedProjection(..) => {
                seen[j] = true
                adj[j].push(i)
                indeg[i] = indeg[i] + 1
              }
              _ => ()
            }
          }
        }
      }
    }
  }
  let queue : Array[Int32] = []
  for i = 0; i < n; i = i + 1 {
    if indeg[i] == 0 {
      queue.push(i)
    }
  }
  let derived_topo : Array[@ontology.DerivedColumnDecl] = []
  let mut q_idx = 0
  while q_idx < queue.length() {
    let u = queue[q_idx]
    q_idx = q_idx + 1
    derived_topo.push(all_derived[u])
    for v in adj[u] {
      indeg[v] = indeg[v] - 1
      if indeg[v] == 0 {
        queue.push(v)
      }
    }
  }
  if derived_topo.length() != n {
    raise RefOracleError::EvalFailure("derived column dependency cycle")
  }

  let subject_entity_list : Array[String] = []
  for subj_ent, _ in subject_entities {
    subject_entity_list.push(subj_ent)
  }
  subject_entity_list.sort_by(ref_utf8_c_compare)

  {
    entities,
    entity_order,
    col_map,
    state_cols,
    interactions,
    cascade_rules,
    policies_by_ent,
    queries,
    derived_topo,
    kp_entities,
    subject_entity_list,
    fk_targets,
    tables,
  }
}

///|
fn RefOracleDb::reset(self : RefOracleDb) -> Unit {
  for ent in self.entity_order {
    self.tables[ent] = Map([])
  }
}

///|
fn RefOracleDb::col_val(
  self : RefOracleDb,
  row : RefRow,
  col : String,
) -> @driver.SqlValue {
  let _ = self
  if col == "id" {
    @driver.SqlValue::Text(row.id)
  } else if col == "_version" {
    @driver.SqlValue::Int(row.version)
  } else if col == "_kp_multiplicity" {
    match row.kp_multiplicity {
      Some(m) => @driver.SqlValue::Int(m)
      None => @driver.SqlValue::Null
    }
  } else {
    row.cols.get(col).unwrap_or(@driver.SqlValue::Null)
  }
}

///|
/// Evaluation context for expressions & policies.
priv struct RefEvalCtx {
  db : RefOracleDb
  s0 : Map[String, Map[String, RefRow]]
  target_ent : String?
  target_row : RefRow?
  cause_ent : String?
  cause_row : RefRow?
  join_rows : Map[String, (String, RefRow?)]
  params : Map[String, @driver.SqlValue]
  array_params : Map[String, @engine.ArrayParam]
  arg_fields : Map[String, @driver.SqlValue]
  caller_id : String?
  now_ms : Int64
  onlyby_param_map : Map[String, String]
  strict_onlyby_map : Bool
}

///|
/// Axiom `D-07.2` / `DEF-C31-04` / `R2-C-06` 3VL join-path existence witness:
/// returns `true` iff every joined hop referenced along the evaluated path of `expr`
/// is present (`Some(row)` in `self.join_rows`), except explicit hop-absence checks
/// `IsNull(JoinCol(alias, "id"))` / `IsNotNull(JoinCol(alias, "id"))`.
fn RefEvalCtx::expr_join_witness_ok(
  self : RefEvalCtx,
  expr : @ontology.Expr,
  is_filter_context~ : Bool = false,
) -> Bool raise RefOracleError {
  match expr {
    @ontology.Expr::JoinCol(join_alias~, ..) =>
      match self.join_rows.get(join_alias) {
        Some((_, Some(_))) => true
        _ => false
      }
    @ontology.Expr::EntityCol(row_id_expr~, ..) =>
      self.expr_join_witness_ok(row_id_expr, is_filter_context~)
    @ontology.Expr::Unary(op, inner) =>
      match (op, inner) {
        (
          @ontology.UnaryOp::IsNull
          | @ontology.UnaryOp::IsNotNull,
          @ontology.Expr::JoinCol(col="id", ..),
        ) => true
        _ => self.expr_join_witness_ok(inner, is_filter_context~)
      }
    @ontology.Expr::Binary(@ontology.BinaryOp::And, l, r) => {
      let lv = self.eval_expr(l, join_witness=true, is_filter_context~)
      if lv == @driver.SqlValue::Bool(false) {
        return true
      }
      let rv = self.eval_expr(r, join_witness=true, is_filter_context~)
      if rv == @driver.SqlValue::Bool(false) {
        return true
      }
      self.expr_join_witness_ok(l, is_filter_context~) &&
      self.expr_join_witness_ok(r, is_filter_context~)
    }
    @ontology.Expr::Binary(@ontology.BinaryOp::Or, l, r) => {
      let lv = self.eval_expr(l, join_witness=true, is_filter_context~)
      if lv == @driver.SqlValue::Bool(true) {
        return true
      }
      let rv = self.eval_expr(r, join_witness=true, is_filter_context~)
      if rv == @driver.SqlValue::Bool(true) {
        return true
      }
      self.expr_join_witness_ok(l, is_filter_context~) &&
      self.expr_join_witness_ok(r, is_filter_context~)
    }
    @ontology.Expr::Binary(@ontology.BinaryOp::Coalesce, l, r) => {
      if !self.expr_join_witness_ok(l, is_filter_context~) {
        return false
      }
      let lv = self.eval_expr(l, join_witness=true, is_filter_context~)
      if lv != @driver.SqlValue::Null {
        true
      } else {
        self.expr_join_witness_ok(r, is_filter_context~)
      }
    }
    @ontology.Expr::Binary(_, l, r) =>
      self.expr_join_witness_ok(l, is_filter_context~) &&
      self.expr_join_witness_ok(r, is_filter_context~)
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) => {
      if !self.expr_join_witness_ok(cond, is_filter_context~) {
        return false
      }
      let cv = ref_sql_to_tri(
        self.eval_expr(cond, join_witness=true, is_filter_context~),
      )
      if cv == TriTrue {
        self.expr_join_witness_ok(then_expr, is_filter_context~)
      } else {
        self.expr_join_witness_ok(else_expr, is_filter_context~)
      }
    }
    @ontology.Expr::VisibleOr(col_expr~, ..) =>
      if is_filter_context {
        self.expr_join_witness_ok(col_expr, is_filter_context~)
      } else {
        true
      }
    @ontology.Expr::RoundDiv(lhs~, rhs~, ..) =>
      self.expr_join_witness_ok(lhs, is_filter_context~) &&
      self.expr_join_witness_ok(rhs, is_filter_context~)
    @ontology.Expr::JsonObject(fields~) => {
      for pair in fields {
        if !self.expr_join_witness_ok(pair.1, is_filter_context~) {
          return false
        }
      }
      true
    }
    @ontology.Expr::InParam(expr=inner, ..)
    | @ontology.Expr::NotInParam(expr=inner, ..) =>
      self.expr_join_witness_ok(inner, is_filter_context~)
    @ontology.Expr::StartsWith(expr=inner, prefix~) =>
      self.expr_join_witness_ok(inner, is_filter_context~) &&
      self.expr_join_witness_ok(prefix, is_filter_context~)
    _ => true
  }
}

///|
fn RefEvalCtx::eval_expr(
  self : RefEvalCtx,
  expr : @ontology.Expr,
  join_witness~ : Bool = false,
  is_filter_context~ : Bool = false,
) -> @driver.SqlValue raise RefOracleError {
  match expr {
    @ontology.Expr::LitInt(n) => @driver.SqlValue::Int(n)
    @ontology.Expr::LitDecimal(unscaled~, scale~) =>
      @driver.SqlValue::decimal_from_unscaled(
        ref_parse_bigint(unscaled),
        scale~,
      )
    @ontology.Expr::LitString(s) => @driver.SqlValue::Text(s)
    @ontology.Expr::LitBool(b) => @driver.SqlValue::Bool(b)
    @ontology.Expr::LitNull => @driver.SqlValue::Null
    @ontology.Expr::TargetCol(entity~, col~) =>
      match self.target_row {
        Some(r) => {
          match self.target_ent {
            Some(te) =>
              if te != entity {
                raise RefOracleError::EvalFailure(
                  "TargetCol entity mismatch: expected \{te}, got \{entity}",
                )
              }
            None => ()
          }
          self.db.col_val(r, col)
        }
        None =>
          raise RefOracleError::EvalFailure(
            "TargetCol(\{entity}.\{col}) evaluated without target row",
          )
      }
    @ontology.Expr::CauseCol(entity~, col~) =>
      match self.cause_row {
        Some(r) => {
          match self.cause_ent {
            Some(ce) =>
              if ce != entity {
                raise RefOracleError::EvalFailure(
                  "CauseCol entity mismatch: expected \{ce}, got \{entity}",
                )
              }
            None => ()
          }
          self.db.col_val(r, col)
        }
        None =>
          raise RefOracleError::EvalFailure(
            "CauseCol(\{entity}.\{col}) evaluated without cause row",
          )
      }
    @ontology.Expr::EntityCol(entity~, row_id_expr~, col~) => {
      let rid_v = self.eval_expr(row_id_expr, join_witness~, is_filter_context~)
      match rid_v {
        @driver.SqlValue::Null => @driver.SqlValue::Null
        @driver.SqlValue::Text(rid) =>
          match self.s0.get(entity) {
            Some(tbl) =>
              match tbl.get(rid) {
                Some(r) => self.db.col_val(r, col)
                None => @driver.SqlValue::Null
              }
            None =>
              raise RefOracleError::EvalFailure("unknown entity \{entity}")
          }
        _ =>
          raise RefOracleError::EvalFailure(
            "EntityCol row_id_expr must evaluate to Text or Null, got \{ref_val_debug(rid_v)}",
          )
      }
    }
    @ontology.Expr::JoinCol(join_alias~, col~) =>
      match self.join_rows.get(join_alias) {
        Some((_, Some(r))) => self.db.col_val(r, col)
        Some((_, None)) => @driver.SqlValue::Null
        None =>
          raise RefOracleError::EvalFailure("unknown join alias \{join_alias}")
      }
    @ontology.Expr::Param(name) =>
      self.params.get(name).unwrap_or(@driver.SqlValue::Null)
    @ontology.Expr::ArgField(name) =>
      self.arg_fields.get(name).unwrap_or(@driver.SqlValue::Null)
    @ontology.Expr::TargetPk =>
      match self.target_row {
        Some(r) => @driver.SqlValue::Text(r.id)
        None =>
          raise RefOracleError::EvalFailure(
            "TargetPk evaluated without target row",
          )
      }
    @ontology.Expr::TargetVersion =>
      match self.target_row {
        Some(r) => @driver.SqlValue::Int(r.version)
        None =>
          raise RefOracleError::EvalFailure(
            "TargetVersion evaluated without target row",
          )
      }
    @ontology.Expr::CausePk =>
      match self.cause_row {
        Some(r) => @driver.SqlValue::Text(r.id)
        None =>
          raise RefOracleError::EvalFailure(
            "CausePk evaluated without cause row",
          )
      }
    @ontology.Expr::CallerId =>
      match self.caller_id {
        Some(c) => @driver.SqlValue::Text(c)
        None => @driver.SqlValue::Null
      }
    @ontology.Expr::NowMs => @driver.SqlValue::Int(self.now_ms)
    @ontology.Expr::Unary(op, inner) => {
      let v = self.eval_expr(inner, join_witness~, is_filter_context~)
      match op {
        @ontology.UnaryOp::Not => ref_tri_to_sql(ref_tri_not(ref_sql_to_tri(v)))
        @ontology.UnaryOp::Neg =>
          match v {
            @driver.SqlValue::Null => @driver.SqlValue::Null
            @driver.SqlValue::Int(n) => @driver.SqlValue::Int(-n)
            @driver.SqlValue::Decimal(_) =>
              match v.as_decimal_unscaled() {
                Some((u, s)) =>
                  @driver.SqlValue::decimal_from_unscaled(-u, scale=s)
                None => raise RefOracleError::EvalFailure("invalid decimal")
              }
            _ =>
              raise RefOracleError::EvalFailure(
                "Neg expects numeric, got \{ref_val_debug(v)}",
              )
          }
        @ontology.UnaryOp::IsNull => {
          let is_explicit_hop_id = match inner {
            @ontology.Expr::JoinCol(col="id", ..) => true
            _ => false
          }
          if join_witness &&
            !is_explicit_hop_id &&
            !self.expr_join_witness_ok(inner, is_filter_context~) {
            @driver.SqlValue::Null
          } else {
            @driver.SqlValue::Bool(v == @driver.SqlValue::Null)
          }
        }
        @ontology.UnaryOp::IsNotNull => {
          let is_explicit_hop_id = match inner {
            @ontology.Expr::JoinCol(col="id", ..) => true
            _ => false
          }
          if join_witness &&
            !is_explicit_hop_id &&
            !self.expr_join_witness_ok(inner, is_filter_context~) {
            @driver.SqlValue::Null
          } else {
            @driver.SqlValue::Bool(v != @driver.SqlValue::Null)
          }
        }
        @ontology.UnaryOp::Abs =>
          match v {
            @driver.SqlValue::Null => @driver.SqlValue::Null
            @driver.SqlValue::Int(n) =>
              @driver.SqlValue::Int(if n < 0L { -n } else { n })
            @driver.SqlValue::Decimal(_) =>
              match v.as_decimal_unscaled() {
                Some((u, s)) => {
                  let z = @bigint.BigInt::from_int(0)
                  @driver.SqlValue::decimal_from_unscaled(
                    if u < z {
                      -u
                    } else {
                      u
                    },
                    scale=s,
                  )
                }
                None => raise RefOracleError::EvalFailure("invalid decimal")
              }
            _ =>
              raise RefOracleError::EvalFailure(
                "Abs expects numeric, got \{ref_val_debug(v)}",
              )
          }
        @ontology.UnaryOp::Substring(start~, length~) =>
          match v {
            @driver.SqlValue::Null => @driver.SqlValue::Null
            @driver.SqlValue::Text(s) =>
              @driver.SqlValue::Text(ref_pg_substring(s, start, length))
            _ =>
              raise RefOracleError::EvalFailure(
                "Substring expects text, got \{ref_val_debug(v)}",
              )
          }
      }
    }
    @ontology.Expr::Binary(op, lhs, rhs) =>
      match op {
        @ontology.BinaryOp::And => {
          let lv = ref_sql_to_tri(
            self.eval_expr(lhs, join_witness~, is_filter_context~),
          )
          let rv = ref_sql_to_tri(
            self.eval_expr(rhs, join_witness~, is_filter_context~),
          )
          ref_tri_to_sql(ref_tri_and(lv, rv))
        }
        @ontology.BinaryOp::Or => {
          let lv = ref_sql_to_tri(
            self.eval_expr(lhs, join_witness~, is_filter_context~),
          )
          let rv = ref_sql_to_tri(
            self.eval_expr(rhs, join_witness~, is_filter_context~),
          )
          ref_tri_to_sql(ref_tri_or(lv, rv))
        }
        @ontology.BinaryOp::Coalesce => {
          if join_witness &&
            !self.expr_join_witness_ok(expr, is_filter_context~) {
            return @driver.SqlValue::Null
          }
          let lv = self.eval_expr(lhs, join_witness~, is_filter_context~)
          if lv != @driver.SqlValue::Null {
            lv
          } else {
            self.eval_expr(rhs, join_witness~, is_filter_context~)
          }
        }
        @ontology.BinaryOp::Min => {
          if join_witness &&
            !self.expr_join_witness_ok(expr, is_filter_context~) {
            return @driver.SqlValue::Null
          }
          let lv = self.eval_expr(lhs, join_witness~, is_filter_context~)
          let rv = self.eval_expr(rhs, join_witness~, is_filter_context~)
          match (lv, rv) {
            (@driver.SqlValue::Null, @driver.SqlValue::Null) =>
              @driver.SqlValue::Null
            (@driver.SqlValue::Null, x) | (x, @driver.SqlValue::Null) => x
            _ => if ref_values_compare(lv, rv) <= 0 { lv } else { rv }
          }
        }
        @ontology.BinaryOp::Max => {
          if join_witness &&
            !self.expr_join_witness_ok(expr, is_filter_context~) {
            return @driver.SqlValue::Null
          }
          let lv = self.eval_expr(lhs, join_witness~, is_filter_context~)
          let rv = self.eval_expr(rhs, join_witness~, is_filter_context~)
          match (lv, rv) {
            (@driver.SqlValue::Null, @driver.SqlValue::Null) =>
              @driver.SqlValue::Null
            (@driver.SqlValue::Null, x) | (x, @driver.SqlValue::Null) => x
            _ => if ref_values_compare(lv, rv) >= 0 { lv } else { rv }
          }
        }
        @ontology.BinaryOp::Add =>
          ref_numeric_add(
            self.eval_expr(lhs, join_witness~, is_filter_context~),
            self.eval_expr(rhs, join_witness~, is_filter_context~),
          )
        @ontology.BinaryOp::Sub =>
          ref_numeric_sub(
            self.eval_expr(lhs, join_witness~, is_filter_context~),
            self.eval_expr(rhs, join_witness~, is_filter_context~),
          )
        @ontology.BinaryOp::Mul =>
          ref_numeric_mul(
            self.eval_expr(lhs, join_witness~, is_filter_context~),
            self.eval_expr(rhs, join_witness~, is_filter_context~),
          )
        @ontology.BinaryOp::Div =>
          ref_numeric_div(
            self.eval_expr(lhs, join_witness~, is_filter_context~),
            self.eval_expr(rhs, join_witness~, is_filter_context~),
          )
        @ontology.BinaryOp::Mod =>
          ref_numeric_mod(
            self.eval_expr(lhs, join_witness~, is_filter_context~),
            self.eval_expr(rhs, join_witness~, is_filter_context~),
          )
        @ontology.BinaryOp::Eq => {
          let lv = self.eval_expr(lhs, join_witness~, is_filter_context~)
          let rv = self.eval_expr(rhs, join_witness~, is_filter_context~)
          if lv == @driver.SqlValue::Null || rv == @driver.SqlValue::Null {
            @driver.SqlValue::Null
          } else {
            @driver.SqlValue::Bool(ref_values_equal(lv, rv))
          }
        }
        @ontology.BinaryOp::Neq => {
          let lv = self.eval_expr(lhs, join_witness~, is_filter_context~)
          let rv = self.eval_expr(rhs, join_witness~, is_filter_context~)
          if lv == @driver.SqlValue::Null || rv == @driver.SqlValue::Null {
            @driver.SqlValue::Null
          } else {
            @driver.SqlValue::Bool(!ref_values_equal(lv, rv))
          }
        }
        @ontology.BinaryOp::Lt => {
          let lv = self.eval_expr(lhs, join_witness~, is_filter_context~)
          let rv = self.eval_expr(rhs, join_witness~, is_filter_context~)
          if lv == @driver.SqlValue::Null || rv == @driver.SqlValue::Null {
            @driver.SqlValue::Null
          } else {
            @driver.SqlValue::Bool(ref_values_compare(lv, rv) < 0)
          }
        }
        @ontology.BinaryOp::Lte => {
          let lv = self.eval_expr(lhs, join_witness~, is_filter_context~)
          let rv = self.eval_expr(rhs, join_witness~, is_filter_context~)
          if lv == @driver.SqlValue::Null || rv == @driver.SqlValue::Null {
            @driver.SqlValue::Null
          } else {
            @driver.SqlValue::Bool(ref_values_compare(lv, rv) <= 0)
          }
        }
        @ontology.BinaryOp::Gt => {
          let lv = self.eval_expr(lhs, join_witness~, is_filter_context~)
          let rv = self.eval_expr(rhs, join_witness~, is_filter_context~)
          if lv == @driver.SqlValue::Null || rv == @driver.SqlValue::Null {
            @driver.SqlValue::Null
          } else {
            @driver.SqlValue::Bool(ref_values_compare(lv, rv) > 0)
          }
        }
        @ontology.BinaryOp::Gte => {
          let lv = self.eval_expr(lhs, join_witness~, is_filter_context~)
          let rv = self.eval_expr(rhs, join_witness~, is_filter_context~)
          if lv == @driver.SqlValue::Null || rv == @driver.SqlValue::Null {
            @driver.SqlValue::Null
          } else {
            @driver.SqlValue::Bool(ref_values_compare(lv, rv) >= 0)
          }
        }
      }
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) => {
      let cv = ref_sql_to_tri(
        self.eval_expr(cond, join_witness~, is_filter_context~),
      )
      if cv == TriTrue {
        self.eval_expr(then_expr, join_witness~, is_filter_context~)
      } else {
        self.eval_expr(else_expr, join_witness~, is_filter_context~)
      }
    }
    @ontology.Expr::VisibleOr(col_expr~, fallback~) => {
      if join_witness &&
        is_filter_context &&
        !self.expr_join_witness_ok(col_expr, is_filter_context~) {
        return @driver.SqlValue::Null
      }
      let ref_cols : Array[@ontology.ColRef] = []
      let ref_joins : Array[(String, String)] = []
      ref_collect_visible_or_refs(col_expr, ref_cols, ref_joins)
      let mut visible = true
      for cr in ref_cols {
        let col_ok = match self.target_row {
          Some(r) =>
            match self.target_ent {
              Some(te) if te == cr.entity =>
                self.is_col_visible_on_row(cr.entity, r, cr.col)
              _ => false
            }
          None => false
        }
        if !col_ok {
          visible = false
          break
        }
      }
      if visible {
        for jr in ref_joins {
          let join_ok = match self.join_rows.get(jr.0) {
            Some((jent, Some(r))) => {
              let jctx : RefEvalCtx = {
                ..self,
                onlyby_param_map: Map([]),
                strict_onlyby_map: true,
              }
              jctx.is_col_visible_on_row(jent, r, jr.1)
            }
            _ => false
          }
          if !join_ok {
            visible = false
            break
          }
        }
      }
      if visible {
        self.eval_expr(col_expr, join_witness~, is_filter_context~)
      } else {
        self.eval_expr(fallback, join_witness~, is_filter_context~)
      }
    }
    @ontology.Expr::RoundDiv(lhs~, rhs~, rounding~, out_scale~) => {
      let lv = self.eval_expr(lhs, join_witness~, is_filter_context~)
      let rv = self.eval_expr(rhs, join_witness~, is_filter_context~)
      if lv == @driver.SqlValue::Null || rv == @driver.SqlValue::Null {
        @driver.SqlValue::Null
      } else {
        let (ua, sa) = ref_as_numeric_decimal(lv)
        let (ub, sb) = ref_as_numeric_decimal(rv)
        let q = ref_round_div_bigint(ua, sa, ub, sb, out_scale, rounding)
        @driver.SqlValue::decimal_from_unscaled(q, scale=out_scale)
      }
    }
    @ontology.Expr::JsonObject(fields~) => {
      if join_witness && !self.expr_join_witness_ok(expr, is_filter_context~) {
        return @driver.SqlValue::Null
      }
      let obj : Map[String, @json.Json] = Map([])
      for pair in fields {
        let val = self.eval_expr(pair.1, join_witness~, is_filter_context~)
        obj[pair.0] = ref_val_to_json(val)
      }
      @driver.SqlValue::Text(
        @text.json_text(@text.json_with_sorted_keys(@json.Json::object(obj))),
      )
    }
    @ontology.Expr::InParam(expr=inner, param~) => {
      if join_witness && !self.expr_join_witness_ok(inner, is_filter_context~) {
        return @driver.SqlValue::Null
      }
      let lv = self.eval_expr(inner, join_witness~, is_filter_context~)
      match self.array_params.get(param) {
        Some(@engine.ArrayParam::TextArray(arr)) => {
          if arr.length() == 0 {
            return @driver.SqlValue::Bool(false)
          }
          if lv == @driver.SqlValue::Null {
            return @driver.SqlValue::Null
          }
          for s in arr {
            if ref_values_equal(lv, @driver.SqlValue::Text(s)) {
              return @driver.SqlValue::Bool(true)
            }
          }
          @driver.SqlValue::Bool(false)
        }
        Some(@engine.ArrayParam::IntArray(arr)) => {
          if arr.length() == 0 {
            return @driver.SqlValue::Bool(false)
          }
          if lv == @driver.SqlValue::Null {
            return @driver.SqlValue::Null
          }
          for n in arr {
            if ref_values_equal(lv, @driver.SqlValue::Int(n)) {
              return @driver.SqlValue::Bool(true)
            }
          }
          @driver.SqlValue::Bool(false)
        }
        None => @driver.SqlValue::Null
      }
    }
    @ontology.Expr::NotInParam(expr=inner, param~) => {
      if join_witness && !self.expr_join_witness_ok(inner, is_filter_context~) {
        return @driver.SqlValue::Null
      }
      let in_res = self.eval_expr(
        @ontology.Expr::InParam(expr=inner, param~),
        join_witness~,
        is_filter_context~,
      )
      ref_tri_to_sql(ref_tri_not(ref_sql_to_tri(in_res)))
    }
    @ontology.Expr::StartsWith(expr=inner, prefix~) => {
      if join_witness && !self.expr_join_witness_ok(expr, is_filter_context~) {
        return @driver.SqlValue::Null
      }
      let lv = self.eval_expr(inner, join_witness~, is_filter_context~)
      let pv = self.eval_expr(prefix, join_witness~, is_filter_context~)
      match (lv, pv) {
        (@driver.SqlValue::Null, _) | (_, @driver.SqlValue::Null) =>
          @driver.SqlValue::Null
        (@driver.SqlValue::Text(s), @driver.SqlValue::Text(p)) =>
          @driver.SqlValue::Bool(s.has_prefix(p))
        _ =>
          raise RefOracleError::EvalFailure("StartsWith expects text arguments")
      }
    }
  }
}

///|
fn ref_expr_references_caller(expr : @ontology.Expr) -> Bool {
  match expr {
    @ontology.Expr::CallerId => true
    @ontology.Expr::LitInt(_)
    | @ontology.Expr::LitDecimal(..)
    | @ontology.Expr::LitString(_)
    | @ontology.Expr::LitBool(_)
    | @ontology.Expr::LitNull
    | @ontology.Expr::TargetCol(..)
    | @ontology.Expr::CauseCol(..)
    | @ontology.Expr::JoinCol(..)
    | @ontology.Expr::Param(_)
    | @ontology.Expr::ArgField(_)
    | @ontology.Expr::TargetPk
    | @ontology.Expr::TargetVersion
    | @ontology.Expr::CausePk
    | @ontology.Expr::NowMs => false
    @ontology.Expr::EntityCol(row_id_expr~, ..) =>
      ref_expr_references_caller(row_id_expr)
    @ontology.Expr::Unary(_, inner) => ref_expr_references_caller(inner)
    @ontology.Expr::Binary(_, lhs, rhs) =>
      ref_expr_references_caller(lhs) || ref_expr_references_caller(rhs)
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) =>
      ref_expr_references_caller(cond) ||
      ref_expr_references_caller(then_expr) ||
      ref_expr_references_caller(else_expr)
    @ontology.Expr::VisibleOr(col_expr~, fallback~) =>
      ref_expr_references_caller(col_expr) ||
      ref_expr_references_caller(fallback)
    @ontology.Expr::RoundDiv(lhs~, rhs~, ..) =>
      ref_expr_references_caller(lhs) || ref_expr_references_caller(rhs)
    @ontology.Expr::JsonObject(fields~) => {
      for kv in fields {
        if ref_expr_references_caller(kv.1) {
          return true
        }
      }
      false
    }
    @ontology.Expr::InParam(expr~, ..)
    | @ontology.Expr::NotInParam(expr~, ..) => ref_expr_references_caller(expr)
    @ontology.Expr::StartsWith(expr~, prefix~) =>
      ref_expr_references_caller(expr) || ref_expr_references_caller(prefix)
  }
}

///|
fn ref_policy_expr_references_caller(
  pol : @ontology.PolicyExpr,
  onlyby_param_map~ : Map[String, String] = Map([]),
  strict_onlyby_map~ : Bool = false,
) -> Bool {
  match pol {
    @ontology.PolicyExpr::AllowAll
    | @ontology.PolicyExpr::DenyAll
    | @ontology.PolicyExpr::OnlyToExclude => false
    @ontology.PolicyExpr::Predicate(e) => ref_expr_references_caller(e)
    @ontology.PolicyExpr::IsLive(subject_expr~, ..)
    | @ontology.PolicyExpr::IsLiveEntity(subject_expr~, ..) =>
      ref_expr_references_caller(subject_expr)
    @ontology.PolicyExpr::OnlyBy(col~) => {
      let resolved_param : String? = match onlyby_param_map.get(col) {
        Some(p) => Some(p)
        None => if strict_onlyby_map { None } else { Some(col) }
      }
      resolved_param == Some("__caller_id")
    }
    @ontology.PolicyExpr::Has(predicate~, ..) =>
      ref_policy_expr_references_caller(
        predicate,
        onlyby_param_map~,
        strict_onlyby_map~,
      )
    @ontology.PolicyExpr::And(a, b) | @ontology.PolicyExpr::Or(a, b) =>
      ref_policy_expr_references_caller(
        a,
        onlyby_param_map~,
        strict_onlyby_map~,
      ) ||
      ref_policy_expr_references_caller(
        b,
        onlyby_param_map~,
        strict_onlyby_map~,
      )
    @ontology.PolicyExpr::Not(inner) =>
      ref_policy_expr_references_caller(
        inner,
        onlyby_param_map~,
        strict_onlyby_map~,
      )
  }
}

///|
/// Kleene 3VL policy expression evaluation (handles all 11 PolicyExpr variants, Plan 2A).
fn RefEvalCtx::eval_policy_expr(
  self : RefEvalCtx,
  pol : @ontology.PolicyExpr,
) -> RefTri raise RefOracleError {
  match pol {
    @ontology.PolicyExpr::AllowAll => TriTrue
    @ontology.PolicyExpr::DenyAll => TriFalse
    @ontology.PolicyExpr::Predicate(e) => ref_sql_to_tri(self.eval_expr(e))
    @ontology.PolicyExpr::Has(entity~, predicate~) =>
      match self.s0.get(entity) {
        Some(tbl) => {
          for _, row in tbl {
            let sub : RefEvalCtx = {
              ..self,
              target_ent: Some(entity),
              target_row: Some(row),
            }
            if sub.eval_policy_expr(predicate) == TriTrue {
              return TriTrue
            }
          }
          if self.caller_id is None &&
            ref_policy_expr_references_caller(
              predicate,
              onlyby_param_map=self.onlyby_param_map,
              strict_onlyby_map=self.strict_onlyby_map,
            ) {
            TriUnknown
          } else {
            TriFalse
          }
        }
        None =>
          raise RefOracleError::EvalFailure("Has unknown entity \{entity}")
      }
    @ontology.PolicyExpr::IsLive(subject_expr~, ..) => {
      let sv = self.eval_expr(subject_expr)
      match sv {
        @driver.SqlValue::Null => TriUnknown
        @driver.SqlValue::Text(sid) =>
          match subject_expr {
            @ontology.Expr::TargetCol(entity~, col~) =>
              match self.db.fk_targets.get(@ontology.ColRef::new(entity, col)) {
                Some(tgt_ent) =>
                  match self.s0.get(tgt_ent) {
                    Some(tbl) =>
                      if tbl.contains(sid) {
                        TriTrue
                      } else {
                        TriFalse
                      }
                    None => TriFalse
                  }
                None => TriUnknown
              }
            @ontology.Expr::CallerId =>
              // Fail-closed: only valid when exactly one Personal subject entity is declared
              if self.db.subject_entity_list.length() == 1 {
                let subj_ent = self.db.subject_entity_list[0]
                match self.s0.get(subj_ent) {
                  Some(tbl) =>
                    if tbl.contains(sid) {
                      TriTrue
                    } else {
                      TriFalse
                    }
                  None => TriFalse
                }
              } else {
                TriUnknown
              }
            _ => TriUnknown
          }
        _ => TriUnknown
      }
    }
    @ontology.PolicyExpr::IsLiveEntity(
      subject_entity~,
      subject_expr~,
      live_col~,
      live_states~,
    ) => {
      let sv = self.eval_expr(subject_expr)
      match sv {
        @driver.SqlValue::Null => TriUnknown
        @driver.SqlValue::Text(sid) =>
          match self.s0.get(subject_entity) {
            Some(tbl) =>
              match tbl.get(sid) {
                Some(row) =>
                  match live_col {
                    Some(lc) =>
                      match self.db.col_val(row, lc) {
                        @driver.SqlValue::Text(st) => {
                          for ls in live_states {
                            if st == ls {
                              return TriTrue
                            }
                          }
                          TriFalse
                        }
                        _ => TriFalse
                      }
                    None => TriTrue
                  }
                None => TriFalse
              }
            None =>
              raise RefOracleError::EvalFailure(
                "IsLiveEntity unknown entity \{subject_entity}",
              )
          }
        _ => TriUnknown
      }
    }
    @ontology.PolicyExpr::OnlyBy(col~) => {
      // Kleene 3VL fail-closed: unmapped or NULL param -> TriUnknown (so Not(OnlyBy) stays TriUnknown!)
      let param_name_opt : String? = match self.onlyby_param_map.get(col) {
        Some(p) => Some(p)
        None => if self.strict_onlyby_map { None } else { Some(col) }
      }
      let param_name = match param_name_opt {
        Some(p) => p
        None => return TriUnknown
      }
      match self.params.get(param_name) {
        None | Some(@driver.SqlValue::Null) => TriUnknown
        Some(pv) =>
          match self.target_row {
            Some(r) => {
              let rv = self.db.col_val(r, col)
              if rv == @driver.SqlValue::Null {
                TriUnknown
              } else if ref_values_equal(rv, pv) {
                TriTrue
              } else {
                TriFalse
              }
            }
            None => TriUnknown
          }
      }
    }
    @ontology.PolicyExpr::OnlyToExclude => TriUnknown
    @ontology.PolicyExpr::And(a, b) =>
      ref_tri_and(self.eval_policy_expr(a), self.eval_policy_expr(b))
    @ontology.PolicyExpr::Or(a, b) =>
      ref_tri_or(self.eval_policy_expr(a), self.eval_policy_expr(b))
    @ontology.PolicyExpr::Not(inner) =>
      ref_tri_not(self.eval_policy_expr(inner))
  }
}

///|
/// Evaluates all `PolicySpec`s on `entity` for `row`: returns true iff `row` is visible.
fn RefEvalCtx::is_row_visible(
  self : RefEvalCtx,
  entity : String,
  row : RefRow,
  is_count_query~ : Bool = false,
) -> Bool raise RefOracleError {
  let pols = match self.db.policies_by_ent.get(entity) {
    Some(p) => p
    None => return true
  }
  if pols.length() == 0 {
    return true
  }
  let sub : RefEvalCtx = {
    ..self,
    target_ent: Some(entity),
    target_row: Some(row),
  }
  let mut has_positive_policy = false
  let mut any_allow = false
  for p in pols {
    match p.mode {
      @ontology.PolicyMode::Allow => {
        has_positive_policy = true
        if sub.eval_policy_expr(p.predicate) == TriTrue {
          any_allow = true
        }
      }
      @ontology.PolicyMode::OnlyBy(col~) => {
        has_positive_policy = true
        let ob = sub.eval_policy_expr(@ontology.PolicyExpr::OnlyBy(col~))
        let pr = sub.eval_policy_expr(p.predicate)
        if ref_tri_and(ob, pr) == TriTrue {
          any_allow = true
        }
      }
      @ontology.PolicyMode::CountOnly => {
        has_positive_policy = true
        if is_count_query && sub.eval_policy_expr(p.predicate) == TriTrue {
          any_allow = true
        }
      }
      @ontology.PolicyMode::OnlyToExclude =>
        if sub.eval_policy_expr(p.predicate) == TriTrue {
          return false
        }
    }
  }
  if has_positive_policy {
    any_allow
  } else {
    true
  }
}

///|
/// Evaluates column-level visibility for `Expr::VisibleOr` under `PolicySpec.shows_cols`.
fn RefEvalCtx::is_col_visible_on_row(
  self : RefEvalCtx,
  entity : String,
  row : RefRow,
  col : String,
) -> Bool raise RefOracleError {
  let pols = match self.db.policies_by_ent.get(entity) {
    Some(p) => p
    None => return true
  }
  if pols.length() == 0 {
    return true
  }
  let sub : RefEvalCtx = {
    ..self,
    target_ent: Some(entity),
    target_row: Some(row),
  }
  // Check exclusions first
  for p in pols {
    match p.mode {
      @ontology.PolicyMode::OnlyToExclude =>
        if sub.eval_policy_expr(p.predicate) == TriTrue {
          return false
        }
      _ => ()
    }
  }
  let mut has_positive = false
  for p in pols {
    let grants = match p.mode {
      @ontology.PolicyMode::Allow =>
        sub.eval_policy_expr(p.predicate) == TriTrue
      @ontology.PolicyMode::OnlyBy(col=ocol) =>
        ref_tri_and(
          sub.eval_policy_expr(@ontology.PolicyExpr::OnlyBy(col=ocol)),
          sub.eval_policy_expr(p.predicate),
        ) ==
        TriTrue
      @ontology.PolicyMode::CountOnly => false
      @ontology.PolicyMode::OnlyToExclude => false
    }
    match p.mode {
      @ontology.PolicyMode::Allow
      | @ontology.PolicyMode::OnlyBy(..)
      | @ontology.PolicyMode::CountOnly => has_positive = true
      @ontology.PolicyMode::OnlyToExclude => ()
    }
    if grants {
      if p.shows_cols.length() == 0 {
        return true
      }
      for sc in p.shows_cols {
        if sc == col {
          return true
        }
      }
    }
  }
  !has_positive
}

///|
/// Unified internal representation of an active rule (ActionDecl in Layer 0 or CascadeRuleDecl in Layer L>=1).
priv struct RefRuleSpec {
  target_ent : String
  match_spec : @ontology.MatchSpec
  body : @ontology.TransitionStmt
  from_states : ReadOnlyArray[String]?
  valid_from_states : ReadOnlyArray[String]?
  transition_tag : String?
  reached_state : String?
  param_expr : @ontology.Expr?
  order : @ontology.OrderSpec?
  binding_ordinal : Int32
  decl_ordinal : Int32
  decl_name : String
  on_zero_match_refuse : String?
  cause_ent : String?
  cause_row : RefRow?
  payload_index : Int32
  batch_args : Map[String, @driver.SqlValue]
}

///|
/// Concrete rule firing on a specific `(target_ent, target_pk)` in a layer.
priv struct RefRuleApp {
  rule : RefRuleSpec
  target_pk : String
  order_val : @driver.SqlValue?
}

///|
fn ref_extract_state_col_for_rule(
  db : RefOracleDb,
  ent : String,
  from_states : ReadOnlyArray[String]?,
  valid_from_states : ReadOnlyArray[String]?,
  body : @ontology.TransitionStmt,
) -> String? {
  let scs = db.state_cols.get(ent).unwrap_or([])
  if scs.length() == 0 {
    return None
  }
  if scs.length() == 1 {
    return Some(scs[0])
  }
  // Multiple state columns: prefer the state column written by `body`, or matching `from_states`/`valid_from_states`
  let written = ref_stmt_written_cols(body)
  for sc in scs {
    if written.contains(sc) {
      return Some(sc)
    }
  }
  let check_states = match from_states {
    Some(fs) => Some(fs)
    None => valid_from_states
  }
  match check_states {
    Some(fs) =>
      for sc in scs {
        match db.col_map.get((ent, sc)) {
          Some({ role: @ontology.ColumnRoleKind::State(states~, ..), .. }) => {
            let mut all_in = true
            for s in fs {
              let mut found = false
              for st in states {
                if st == s {
                  found = true
                  break
                }
              }
              if !found {
                all_in = false
                break
              }
            }
            if all_in {
              return Some(sc)
            }
          }
          _ => ()
        }
      }
    None => ()
  }
  Some(scs[0])
}

///|
fn ref_stmt_written_cols(stmt : @ontology.TransitionStmt) -> Map[String, Bool] {
  let out : Map[String, Bool] = Map([])
  fn walk(s : @ontology.TransitionStmt) {
    match s {
      @ontology.TransitionStmt::Skip | @ontology.TransitionStmt::Refuse(..) =>
        ()
      @ontology.TransitionStmt::Delete(_) => out["__delete__"] = true
      @ontology.TransitionStmt::Patch(ps) =>
        for p in ps {
          out[p.col()] = true
        }
      @ontology.TransitionStmt::Branch(then_branch~, else_branch~, ..) => {
        walk(then_branch)
        walk(else_branch)
      }
      @ontology.TransitionStmt::KeyOrBornBranch(on_born~, on_existing~) => {
        walk(on_born)
        walk(on_existing)
      }
    }
  }

  walk(stmt)
  out
}

///|
fn ref_stmt_read_cols(
  stmt : @ontology.TransitionStmt,
) -> Map[@ontology.ColRef, Bool] {
  let out : Map[@ontology.ColRef, Bool] = Map([])
  fn add_expr(e : @ontology.Expr) {
    for cr in @ontology.extract_expr_reads(e) {
      out[cr] = true
    }
  }

  fn walk(s : @ontology.TransitionStmt) {
    match s {
      @ontology.TransitionStmt::Skip
      | @ontology.TransitionStmt::Refuse(..)
      | @ontology.TransitionStmt::Delete(_) => ()
      @ontology.TransitionStmt::Patch(ps) =>
        for p in ps {
          match p.kind() {
            @ontology.FieldPatchKind::Set(expr~, ..) => add_expr(expr)
            @ontology.FieldPatchKind::AddDelta(delta~) => add_expr(delta)
            @ontology.FieldPatchKind::SetState(..) => ()
          }
        }
      @ontology.TransitionStmt::Branch(cond~, then_branch~, else_branch~) => {
        add_expr(cond)
        walk(then_branch)
        walk(else_branch)
      }
      @ontology.TransitionStmt::KeyOrBornBranch(on_born~, on_existing~) => {
        walk(on_born)
        walk(on_existing)
      }
    }
  }

  walk(stmt)
  out
}

///|
/// Computes the collision predicate `(wa & wb) | ((fa & fb) & (ra | rb))` per Issue #63.
fn ref_rules_collide_on_row(
  db : RefOracleDb,
  a : RefRuleApp,
  b : RefRuleApp,
) -> Bool {
  if a.rule.target_ent != b.rule.target_ent || a.target_pk != b.target_pk {
    return false
  }
  let ent = a.rule.target_ent
  let wa = ref_stmt_written_cols(a.rule.body)
  let wb = ref_stmt_written_cols(b.rule.body)
  // Direct write-write overlap (including delete)
  for c, _ in wa {
    if wb.contains(c) {
      return true
    }
  }
  // Check if either rule reads a column written by the other on the same row
  let ra = ref_stmt_read_cols(a.rule.body)
  let rb = ref_stmt_read_cols(b.rule.body)
  for c, _ in wa {
    if rb.contains(@ontology.ColRef::new(ent, c)) {
      return true
    }
  }
  for c, _ in wb {
    if ra.contains(@ontology.ColRef::new(ent, c)) {
      return true
    }
  }
  // Derived transitive footprint `(fa & fb) & (ra | rb)`
  let fa = ref_derived_footprint(db, ent, wa)
  let fb = ref_derived_footprint(db, ent, wb)
  for cr, _ in fa {
    if fb.contains(cr) && (ra.contains(cr) || rb.contains(cr)) {
      return true
    }
  }
  false
}

///|
fn ref_derived_footprint(
  db : RefOracleDb,
  ent : String,
  written_cols : Map[String, Bool],
) -> Map[@ontology.ColRef, Bool] {
  let fp : Map[@ontology.ColRef, Bool] = Map([])
  for c, _ in written_cols {
    if c != "__delete__" {
      fp[@ontology.ColRef::new(ent, c)] = true
    }
  }
  let mut changed = true
  while changed {
    changed = false
    for d in db.derived_topo {
      let target_cr = @ontology.ColRef::new(d.entity(), d.col())
      if fp.contains(target_cr) {
        continue
      }
      let deps = ref_collect_derived_dep_entities_cols(d)
      for dep in deps {
        if fp.contains(dep) {
          fp[target_cr] = true
          changed = true
          break
        }
      }
    }
  }
  fp
}

///|
fn ref_rule_app_sort_compare(
  a : RefRuleApp,
  b : RefRuleApp,
) -> Int32 raise RefOracleError {
  // Primary: OrderSpec value if present
  match (a.order_val, b.order_val) {
    (Some(va), Some(vb)) =>
      if va == @driver.SqlValue::Null && vb != @driver.SqlValue::Null {
        return 1
      } else if va != @driver.SqlValue::Null && vb == @driver.SqlValue::Null {
        return -1
      } else if va != @driver.SqlValue::Null && vb != @driver.SqlValue::Null {
        let c = ref_priority_values_compare(va, vb)
        if c != 0 {
          return c
        }
      }
    (Some(_), None) => return -1
    (None, Some(_)) => return 1
    (None, None) => ()
  }
  if a.rule.binding_ordinal != b.rule.binding_ordinal {
    return if a.rule.binding_ordinal < b.rule.binding_ordinal { -1 } else { 1 }
  }
  if a.rule.decl_ordinal != b.rule.decl_ordinal {
    return if a.rule.decl_ordinal < b.rule.decl_ordinal { -1 } else { 1 }
  }
  let dn = ref_utf8_c_compare(a.rule.decl_name, b.rule.decl_name)
  if dn != 0 {
    return dn
  }
  if a.rule.payload_index != b.rule.payload_index {
    return if a.rule.payload_index < b.rule.payload_index { -1 } else { 1 }
  }
  let ca = match a.rule.cause_row {
    Some(r) => r.id
    None => ""
  }
  let cb = match b.rule.cause_row {
    Some(r) => r.id
    None => ""
  }
  let cc = ref_utf8_c_compare(ca, cb)
  if cc != 0 {
    return cc
  }
  ref_utf8_c_compare(a.target_pk, b.target_pk)
}

///|
priv struct RefFoldRowState {
  row : RefRow
  is_born : Bool
  mut deleted : Bool
  mut modified : Bool
  // Tracks AddDelta(NULL) poisoning per column (Phase 3 R2-B-05 commutativity rule)
  null_delta_poisoned : Map[String, Bool]
}

///|
priv struct RefRefusalKey {
  decl_ordinal : Int32
  decl_name : String
  branch_ordinal : Int32
  payload_index : Int32
  code : String
}

///|
priv struct RefEvalEffect {
  mut refused : RefRefusalKey?
  mut deleted : Bool
  mut writes_state : Bool
  ops : Array[(String, Bool, @driver.SqlValue)] // (col, is_add_delta, val)
}

///|
fn ref_eval_stmt_on_row(
  ctx : RefEvalCtx,
  stmt : @ontology.TransitionStmt,
  is_born_branch : Bool,
  rule : RefRuleSpec,
) -> RefEvalEffect raise RefOracleError {
  let eff : RefEvalEffect = {
    refused: None,
    deleted: false,
    writes_state: false,
    ops: [],
  }
  fn walk(s : @ontology.TransitionStmt) -> Unit raise RefOracleError {
    match s {
      @ontology.TransitionStmt::Skip => ()
      @ontology.TransitionStmt::Refuse(code~, branch_ordinal~) =>
        eff.refused = Some({
          decl_ordinal: rule.decl_ordinal,
          decl_name: rule.decl_name,
          branch_ordinal,
          payload_index: rule.payload_index,
          code,
        })
      @ontology.TransitionStmt::Delete(_) => eff.deleted = true
      @ontology.TransitionStmt::Patch(patches) =>
        for p in patches {
          let col = p.col()
          let is_state = match ctx.db.col_map.get((rule.target_ent, col)) {
            Some({ role: @ontology.ColumnRoleKind::State(..), .. }) => true
            _ => false
          }
          if is_state {
            eff.writes_state = true
          }
          match p.kind() {
            @ontology.FieldPatchKind::Set(expr~, ..) => {
              let v = ctx.eval_expr(expr)
              eff.ops.push((col, false, v))
            }
            @ontology.FieldPatchKind::AddDelta(delta~) => {
              let v = ctx.eval_expr(delta)
              eff.ops.push((col, true, v))
            }
            @ontology.FieldPatchKind::SetState(state~) =>
              eff.ops.push((col, false, @driver.SqlValue::Text(state)))
          }
        }
      @ontology.TransitionStmt::Branch(cond~, then_branch~, else_branch~) => {
        let cv = ref_sql_to_tri(ctx.eval_expr(cond))
        if cv == TriTrue {
          walk(then_branch)
        } else {
          walk(else_branch)
        }
      }
      @ontology.TransitionStmt::KeyOrBornBranch(on_born~, on_existing~) =>
        if is_born_branch {
          walk(on_born)
        } else {
          walk(on_existing)
        }
    }
  }

  walk(stmt)
  eff
}

///|
fn ref_better_refusal(
  cur : RefRefusalKey?,
  cand : RefRefusalKey,
) -> RefRefusalKey {
  match cur {
    None => cand
    Some(prev) =>
      if cand.decl_ordinal != prev.decl_ordinal {
        if cand.decl_ordinal < prev.decl_ordinal {
          cand
        } else {
          prev
        }
      } else {
        let cn = ref_utf8_c_compare(cand.decl_name, prev.decl_name)
        if cn != 0 {
          if cn < 0 {
            cand
          } else {
            prev
          }
        } else if cand.branch_ordinal != prev.branch_ordinal {
          if cand.branch_ordinal < prev.branch_ordinal {
            cand
          } else {
            prev
          }
        } else if cand.payload_index != prev.payload_index {
          if cand.payload_index < prev.payload_index {
            cand
          } else {
            prev
          }
        } else if ref_utf8_c_compare(cand.code, prev.code) < 0 {
          cand
        } else {
          prev
        }
      }
  }
}

///|
fn ref_inc_map_i64(
  m : Map[(String, String), Int64],
  key : (String, String),
) -> Unit {
  m[key] = m.get(key).unwrap_or(0L) + 1L
}

///|
/// Checks whether any changed/deleted source row in this layer shares `group_by_fks` with `hrow`
/// (checked against both pre-layer `s0` and post-layer `tables` so FK re-parenting covers both old & new parent).
fn RefOracleDb::group_has_changed_source_row(
  self : RefOracleDb,
  s0 : Map[String, Map[String, RefRow]],
  tables : Map[String, Map[String, RefRow]],
  hrow : RefRow,
  source_entity : String,
  group_by_fks : ReadOnlyArray[@ontology.FkPair],
  changed_pks_by_ent : Map[String, Map[String, Bool]],
  watched_src_cols : Array[String],
  written_cols_by_ent_pk : Map[(String, String), Map[String, Bool]],
) -> Bool {
  let changed_pks = match changed_pks_by_ent.get(source_entity) {
    Some(m) => m
    None => return false
  }
  if changed_pks.length() == 0 {
    return false
  }
  let s0_src = s0[source_entity]
  let cur_src = tables[source_entity]
  for spk, _ in changed_pks {
    let old_opt = s0_src.get(spk)
    let new_opt = cur_src.get(spk)
    // Check if any watched dependency column changed or was written (births/deletes always trigger)
    let dep_triggered : Bool = match (old_opt, new_opt) {
      (Some(old_s), Some(new_s)) => {
        let wset = written_cols_by_ent_pk.get((source_entity, spk))
        let mut hit = false
        for wc in watched_src_cols {
          let was_written = match wset {
            Some(m) => m.contains(wc)
            None => false
          }
          if was_written ||
            !ref_values_equal(self.col_val(old_s, wc), self.col_val(new_s, wc)) {
            hit = true
            break
          }
        }
        hit
      }
      _ => true
    }
    if !dep_triggered {
      continue
    }
    // Check old row in s0
    match old_opt {
      Some(old_s) => {
        let mut ok = true
        for fk in group_by_fks {
          let sv = self.col_val(old_s, fk.child_fk_col)
          let hv = self.col_val(hrow, fk.parent_ref_col)
          if sv == @driver.SqlValue::Null ||
            hv == @driver.SqlValue::Null ||
            !ref_values_equal(sv, hv) {
            ok = false
            break
          }
        }
        if ok {
          return true
        }
      }
      None => ()
    }
    // Check new row in tables
    match new_opt {
      Some(new_s) => {
        let mut ok = true
        for fk in group_by_fks {
          let sv = self.col_val(new_s, fk.child_fk_col)
          let hv = self.col_val(hrow, fk.parent_ref_col)
          if sv == @driver.SqlValue::Null ||
            hv == @driver.SqlValue::Null ||
            !ref_values_equal(sv, hv) {
            ok = false
            break
          }
        }
        if ok {
          return true
        }
      }
      None => ()
    }
  }
  false
}

///|
/// Recomputes all derived columns across all entities in Graph-1 topological order.
/// Returns `(created_kp_ids, deleted_kp_ids, ivm_mutated_ids, extremum_refreshed_ids, ivm_refreshed_ids)` by entity,
/// and accumulates per-row `host_ivm_refresh_ops` & `lookup_anchor_hits` upper bounds (`D-10`).
fn RefOracleDb::recompute_all_derived(
  self : RefOracleDb,
  s0 : Map[String, Map[String, RefRow]],
  tables : Map[String, Map[String, RefRow]],
  already_bumped_this_layer : Map[(String, String), Bool],
  changed_pks_by_ent : Map[String, Map[String, Bool]],
  written_cols_by_ent_pk : Map[(String, String), Map[String, Bool]],
  host_ivm_refresh_ops : Map[(String, String), Int64],
  lookup_anchor_hits : Map[(String, String), Int64],
  now_ms : Int64,
) -> (
  Map[String, Array[String]],
  Map[String, Array[String]],
  Map[String, Array[String]],
  Map[String, Array[String]],
  Map[String, Array[String]],
) raise RefOracleError {
  let kp_created : Map[String, Array[String]] = Map([])
  let kp_deleted : Map[String, Array[String]] = Map([])
  let ivm_touched : Map[String, Array[String]] = Map([])
  let ext_refreshed : Map[String, Array[String]] = Map([])
  let ivm_refreshed : Map[String, Array[String]] = Map([])

  fn mark_ivm_touched(ent : String, rid : String) {
    match ivm_touched.get(ent) {
      Some(arr) => arr.push(rid)
      None => ivm_touched[ent] = [rid]
    }
    match ivm_refreshed.get(ent) {
      Some(arr) => arr.push(rid)
      None => ivm_refreshed[ent] = [rid]
    }
  }

  fn mark_ivm_refreshed(ent : String, rid : String) {
    match ivm_refreshed.get(ent) {
      Some(arr) => arr.push(rid)
      None => ivm_refreshed[ent] = [rid]
    }
  }

  fn mark_ext_refreshed(ent : String, rid : String) {
    match ext_refreshed.get(ent) {
      Some(arr) => arr.push(rid)
      None => ext_refreshed[ent] = [rid]
    }
    mark_ivm_refreshed(ent, rid)
  }

  // Group KeyedProjection entities so all KP columns on the same host entity are merged together
  let kp_done : Map[String, Bool] = Map([])

  for d in self.derived_topo {
    let ent = d.entity()
    let col = d.col()
    let col_decl = self.col_map.get((ent, col))
    let col_ty = match col_decl {
      Some(cd) => cd.value_type
      None =>
        raise RefOracleError::EvalFailure("missing col decl \{ent}.\{col}")
    }
    match d.def() {
      @ontology.DerivedDef::SameRowScalar(expr~) => {
        let tbl = tables[ent]
        for rid, row in tbl {
          let ctx : RefEvalCtx = {
            db: self,
            s0: tables,
            target_ent: Some(ent),
            target_row: Some(row),
            cause_ent: None,
            cause_row: None,
            join_rows: Map([]),
            params: Map([]),
            array_params: Map([]),
            arg_fields: Map([]),
            caller_id: None,
            now_ms,
            onlyby_param_map: Map([]),
            strict_onlyby_map: false,
          }
          let old_v = row.cols.get(col).unwrap_or(@driver.SqlValue::Null)
          let new_v = ref_coerce_for_col(ctx.eval_expr(expr), col_ty)
          if !ref_values_equal(old_v, new_v) {
            row.cols[col] = new_v
            if !already_bumped_this_layer.contains((ent, rid)) {
              row.version = row.version + 1L
              already_bumped_this_layer[(ent, rid)] = true
            }
          }
        }
      }
      @ontology.DerivedDef::Lookup(pointer_fk~, target_entity~, target_col~) => {
        let host_tbl = tables[ent]
        let tgt_tbl = tables[target_entity]
        let host_changed_pks = changed_pks_by_ent.get(ent).unwrap_or(Map([]))
        let tgt_changed_pks = changed_pks_by_ent
          .get(target_entity)
          .unwrap_or(Map([]))
        for rid, hrow in host_tbl {
          let ptr_v = self.col_val(hrow, pointer_fk.child_fk_col)
          let mut found_v = @driver.SqlValue::Null
          if ptr_v != @driver.SqlValue::Null {
            if pointer_fk.parent_ref_col == "id" {
              match ptr_v {
                @driver.SqlValue::Text(tid) =>
                  match tgt_tbl.get(tid) {
                    Some(trow) => {
                      found_v = self.col_val(trow, target_col)
                      if host_changed_pks.contains(rid) {
                        mark_ivm_refreshed(target_entity, tid)
                        ref_inc_map_i64(
                          lookup_anchor_hits,
                          (target_entity, tid),
                        )
                      }
                      if tgt_changed_pks.contains(tid) {
                        mark_ivm_refreshed(ent, rid)
                        ref_inc_map_i64(host_ivm_refresh_ops, (ent, rid))
                      }
                    }
                    None =>
                      if tgt_changed_pks.contains(tid) {
                        mark_ivm_refreshed(ent, rid)
                        ref_inc_map_i64(host_ivm_refresh_ops, (ent, rid))
                      }
                  }
                _ => ()
              }
            } else {
              for tid, trow in tgt_tbl {
                let tv = self.col_val(trow, pointer_fk.parent_ref_col)
                if tv != @driver.SqlValue::Null && ref_values_equal(ptr_v, tv) {
                  found_v = self.col_val(trow, target_col)
                  if host_changed_pks.contains(rid) {
                    mark_ivm_refreshed(target_entity, tid)
                    ref_inc_map_i64(lookup_anchor_hits, (target_entity, tid))
                  }
                  if tgt_changed_pks.contains(tid) {
                    mark_ivm_refreshed(ent, rid)
                    ref_inc_map_i64(host_ivm_refresh_ops, (ent, rid))
                  }
                  break
                }
              }
            }
          }
          let old_v = hrow.cols.get(col).unwrap_or(@driver.SqlValue::Null)
          let new_v = ref_coerce_for_col(found_v, col_ty)
          if !ref_values_equal(old_v, new_v) {
            hrow.cols[col] = new_v
            if !already_bumped_this_layer.contains((ent, rid)) {
              hrow.version = hrow.version + 1L
              already_bumped_this_layer[(ent, rid)] = true
            }
            mark_ivm_touched(ent, rid)
            ref_inc_map_i64(host_ivm_refresh_ops, (ent, rid))
          }
        }
      }
      @ontology.DerivedDef::GroupAggregate(
        source_entity~,
        group_by_fks~,
        agg~,
        filter~,
      ) => {
        let host_tbl = tables[ent]
        let src_tbl = tables[source_entity]
        for rid, hrow in host_tbl {
          // Collect matching source rows
          let matched : Array[RefRow] = []
          for _, srow in src_tbl {
            let mut fk_ok = true
            for fk in group_by_fks {
              let sv = self.col_val(srow, fk.child_fk_col)
              let hv = self.col_val(hrow, fk.parent_ref_col)
              if sv == @driver.SqlValue::Null ||
                hv == @driver.SqlValue::Null ||
                !ref_values_equal(sv, hv) {
                fk_ok = false
                break
              }
            }
            if !fk_ok {
              continue
            }
            match filter {
              Some(fexpr) => {
                let fctx : RefEvalCtx = {
                  db: self,
                  s0: tables,
                  target_ent: Some(source_entity),
                  target_row: Some(srow),
                  cause_ent: None,
                  cause_row: None,
                  join_rows: Map([]),
                  params: Map([]),
                  array_params: Map([]),
                  arg_fields: Map([]),
                  caller_id: None,
                  now_ms,
                  onlyby_param_map: Map([]),
                  strict_onlyby_map: false,
                }
                if ref_sql_to_tri(fctx.eval_expr(fexpr)) != TriTrue {
                  continue
                }
              }
              None => ()
            }
            matched.push(srow)
          }

          let raw_v : @driver.SqlValue = match agg {
            @ontology.AggOp::Count =>
              @driver.SqlValue::Int(matched.length().to_int64())
            @ontology.AggOp::Sum(expr) => {
              let is_dec = match col_ty {
                @ontology.ColumnValueType::Decimal(..) => true
                _ => false
              }
              if is_dec {
                let mut acc = @bigint.BigInt::from_int(0)
                let mut acc_s : Int32 = match col_ty {
                  @ontology.ColumnValueType::Decimal(scale~, ..) => scale
                  _ => 0
                }
                for srow in matched {
                  let sctx : RefEvalCtx = {
                    db: self,
                    s0: tables,
                    target_ent: Some(source_entity),
                    target_row: Some(srow),
                    cause_ent: None,
                    cause_row: None,
                    join_rows: Map([]),
                    params: Map([]),
                    array_params: Map([]),
                    arg_fields: Map([]),
                    caller_id: None,
                    now_ms,
                    onlyby_param_map: Map([]),
                    strict_onlyby_map: false,
                  }
                  let ev = sctx.eval_expr(expr)
                  if ev != @driver.SqlValue::Null {
                    let (u, s) = ref_as_numeric_decimal(ev)
                    if s > acc_s {
                      acc = acc * ref_pow10(s - acc_s) + u
                      acc_s = s
                    } else {
                      acc = acc + u * ref_pow10(acc_s - s)
                    }
                  }
                }
                @driver.SqlValue::decimal_from_unscaled(acc, scale=acc_s)
              } else {
                let mut acc : Int64 = 0L
                for srow in matched {
                  let sctx : RefEvalCtx = {
                    db: self,
                    s0: tables,
                    target_ent: Some(source_entity),
                    target_row: Some(srow),
                    cause_ent: None,
                    cause_row: None,
                    join_rows: Map([]),
                    params: Map([]),
                    array_params: Map([]),
                    arg_fields: Map([]),
                    caller_id: None,
                    now_ms,
                    onlyby_param_map: Map([]),
                    strict_onlyby_map: false,
                  }
                  let ev = sctx.eval_expr(expr)
                  match ev {
                    @driver.SqlValue::Int(n) => acc = acc + n
                    @driver.SqlValue::Null => ()
                    _ =>
                      raise RefOracleError::EvalFailure(
                        "Sum on Int64 col got non-int",
                      )
                  }
                }
                @driver.SqlValue::Int(acc)
              }
            }
            @ontology.AggOp::WeightedSum(value~, weight~) => {
              let is_dec = match col_ty {
                @ontology.ColumnValueType::Decimal(..) => true
                _ => false
              }
              if is_dec {
                let mut acc = @bigint.BigInt::from_int(0)
                let mut acc_s : Int32 = match col_ty {
                  @ontology.ColumnValueType::Decimal(scale~, ..) => scale
                  _ => 0
                }
                for srow in matched {
                  let sctx : RefEvalCtx = {
                    db: self,
                    s0: tables,
                    target_ent: Some(source_entity),
                    target_row: Some(srow),
                    cause_ent: None,
                    cause_row: None,
                    join_rows: Map([]),
                    params: Map([]),
                    array_params: Map([]),
                    arg_fields: Map([]),
                    caller_id: None,
                    now_ms,
                    onlyby_param_map: Map([]),
                    strict_onlyby_map: false,
                  }
                  let vv = sctx.eval_expr(value)
                  let wv = sctx.eval_expr(weight)
                  if vv != @driver.SqlValue::Null &&
                    wv != @driver.SqlValue::Null {
                    let (uv, sv) = ref_as_numeric_decimal(vv)
                    let (uw, sw) = ref_as_numeric_decimal(wv)
                    let prod_u = uv * uw
                    let prod_s = sv + sw
                    if prod_s > acc_s {
                      acc = acc * ref_pow10(prod_s - acc_s) + prod_u
                      acc_s = prod_s
                    } else {
                      acc = acc + prod_u * ref_pow10(acc_s - prod_s)
                    }
                  }
                }
                @driver.SqlValue::decimal_from_unscaled(acc, scale=acc_s)
              } else {
                let mut acc : Int64 = 0L
                for srow in matched {
                  let sctx : RefEvalCtx = {
                    db: self,
                    s0: tables,
                    target_ent: Some(source_entity),
                    target_row: Some(srow),
                    cause_ent: None,
                    cause_row: None,
                    join_rows: Map([]),
                    params: Map([]),
                    array_params: Map([]),
                    arg_fields: Map([]),
                    caller_id: None,
                    now_ms,
                    onlyby_param_map: Map([]),
                    strict_onlyby_map: false,
                  }
                  let vv = sctx.eval_expr(value)
                  let wv = sctx.eval_expr(weight)
                  match (vv, wv) {
                    (@driver.SqlValue::Int(a), @driver.SqlValue::Int(b)) =>
                      acc = acc + a * b
                    _ => ()
                  }
                }
                @driver.SqlValue::Int(acc)
              }
            }
            @ontology.AggOp::Average(expr~, rounding~, out_scale~, ..) => {
              let mut acc = @bigint.BigInt::from_int(0)
              let mut acc_s : Int32 = 0
              let mut cnt : Int64 = 0L
              for srow in matched {
                let sctx : RefEvalCtx = {
                  db: self,
                  s0: tables,
                  target_ent: Some(source_entity),
                  target_row: Some(srow),
                  cause_ent: None,
                  cause_row: None,
                  join_rows: Map([]),
                  params: Map([]),
                  array_params: Map([]),
                  arg_fields: Map([]),
                  caller_id: None,
                  now_ms,
                  onlyby_param_map: Map([]),
                  strict_onlyby_map: false,
                }
                let ev = sctx.eval_expr(expr)
                if ev != @driver.SqlValue::Null {
                  let (u, s) = ref_as_numeric_decimal(ev)
                  if cnt == 0L {
                    acc = u
                    acc_s = s
                  } else if s > acc_s {
                    acc = acc * ref_pow10(s - acc_s) + u
                    acc_s = s
                  } else {
                    acc = acc + u * ref_pow10(acc_s - s)
                  }
                  cnt = cnt + 1L
                }
              }
              if cnt == 0L {
                @driver.SqlValue::Null
              } else {
                let q = ref_round_div_bigint(
                  acc,
                  acc_s,
                  @bigint.BigInt::from_int64(cnt),
                  0,
                  out_scale,
                  rounding,
                )
                @driver.SqlValue::decimal_from_unscaled(q, scale=out_scale)
              }
            }
            @ontology.AggOp::Any(expr) => {
              let mut any_t = false
              for srow in matched {
                let sctx : RefEvalCtx = {
                  db: self,
                  s0: tables,
                  target_ent: Some(source_entity),
                  target_row: Some(srow),
                  cause_ent: None,
                  cause_row: None,
                  join_rows: Map([]),
                  params: Map([]),
                  array_params: Map([]),
                  arg_fields: Map([]),
                  caller_id: None,
                  now_ms,
                  onlyby_param_map: Map([]),
                  strict_onlyby_map: false,
                }
                if ref_sql_to_tri(sctx.eval_expr(expr)) == TriTrue {
                  any_t = true
                  break
                }
              }
              @driver.SqlValue::Bool(any_t)
            }
            @ontology.AggOp::Every(expr) => {
              let mut all_t = true
              for srow in matched {
                let sctx : RefEvalCtx = {
                  db: self,
                  s0: tables,
                  target_ent: Some(source_entity),
                  target_row: Some(srow),
                  cause_ent: None,
                  cause_row: None,
                  join_rows: Map([]),
                  params: Map([]),
                  array_params: Map([]),
                  arg_fields: Map([]),
                  caller_id: None,
                  now_ms,
                  onlyby_param_map: Map([]),
                  strict_onlyby_map: false,
                }
                if ref_sql_to_tri(sctx.eval_expr(expr)) != TriTrue {
                  all_t = false
                  break
                }
              }
              @driver.SqlValue::Bool(all_t)
            }
          }
          let old_v = hrow.cols.get(col).unwrap_or(@driver.SqlValue::Null)
          let new_v = ref_coerce_for_col(raw_v, col_ty)
          let agg_watched : Array[String] = []
          for dep in ref_collect_derived_dep_entities_cols(d) {
            if dep.entity == source_entity {
              agg_watched.push(dep.col)
            }
          }
          let group_touched = self.group_has_changed_source_row(
            s0, tables, hrow, source_entity, group_by_fks, changed_pks_by_ent, agg_watched,
            written_cols_by_ent_pk,
          )
          if group_touched {
            mark_ivm_refreshed(ent, rid)
            ref_inc_map_i64(host_ivm_refresh_ops, (ent, rid))
          }
          if !ref_values_equal(old_v, new_v) {
            hrow.cols[col] = new_v
            if !already_bumped_this_layer.contains((ent, rid)) {
              hrow.version = hrow.version + 1L
              already_bumped_this_layer[(ent, rid)] = true
            }
            mark_ivm_touched(ent, rid)
            if !group_touched {
              ref_inc_map_i64(host_ivm_refresh_ops, (ent, rid))
            }
          }
        }
      }
      @ontology.DerivedDef::Extremum(
        source_entity~,
        group_by_fks~,
        kind~,
        order_col~,
        value_col~,
        filter~,
      ) => {
        let host_tbl = tables[ent]
        let src_tbl = tables[source_entity]
        for rid, hrow in host_tbl {
          let matched : Array[RefRow] = []
          for _, srow in src_tbl {
            let mut fk_ok = true
            for fk in group_by_fks {
              let sv = self.col_val(srow, fk.child_fk_col)
              let hv = self.col_val(hrow, fk.parent_ref_col)
              if sv == @driver.SqlValue::Null ||
                hv == @driver.SqlValue::Null ||
                !ref_values_equal(sv, hv) {
                fk_ok = false
                break
              }
            }
            if !fk_ok {
              continue
            }
            match filter {
              Some(fexpr) => {
                let fctx : RefEvalCtx = {
                  db: self,
                  s0: tables,
                  target_ent: Some(source_entity),
                  target_row: Some(srow),
                  cause_ent: None,
                  cause_row: None,
                  join_rows: Map([]),
                  params: Map([]),
                  array_params: Map([]),
                  arg_fields: Map([]),
                  caller_id: None,
                  now_ms,
                  onlyby_param_map: Map([]),
                  strict_onlyby_map: false,
                }
                if ref_sql_to_tri(fctx.eval_expr(fexpr)) != TriTrue {
                  continue
                }
              }
              None => ()
            }
            matched.push(srow)
          }
          let mut best_v = @driver.SqlValue::Null
          if matched.length() > 0 {
            let mut best = matched[0]
            for i = 1; i < matched.length(); i = i + 1 {
              let cand = matched[i]
              let bo = self.col_val(best, order_col)
              let co = self.col_val(cand, order_col)
              let cand_better = match kind {
                // Latest: ORDER BY order_col DESC NULLS LAST, id ASC
                @ontology.ExtremumKind::Latest =>
                  match (bo, co) {
                    (@driver.SqlValue::Null, @driver.SqlValue::Null) =>
                      ref_utf8_c_compare(cand.id, best.id) < 0
                    (@driver.SqlValue::Null, _) => true
                    (_, @driver.SqlValue::Null) => false
                    _ => {
                      let cmp = ref_values_compare(co, bo)
                      if cmp > 0 {
                        true
                      } else if cmp < 0 {
                        false
                      } else {
                        ref_utf8_c_compare(cand.id, best.id) < 0
                      }
                    }
                  }
                // Earliest: ORDER BY order_col ASC NULLS FIRST, id ASC
                @ontology.ExtremumKind::Earliest =>
                  match (bo, co) {
                    (@driver.SqlValue::Null, @driver.SqlValue::Null) =>
                      ref_utf8_c_compare(cand.id, best.id) < 0
                    (@driver.SqlValue::Null, _) => false
                    (_, @driver.SqlValue::Null) => true
                    _ => {
                      let cmp = ref_values_compare(co, bo)
                      if cmp < 0 {
                        true
                      } else if cmp > 0 {
                        false
                      } else {
                        ref_utf8_c_compare(cand.id, best.id) < 0
                      }
                    }
                  }
              }
              if cand_better {
                best = cand
              }
            }
            best_v = self.col_val(best, value_col)
          }
          let old_v = hrow.cols.get(col).unwrap_or(@driver.SqlValue::Null)
          let new_v = ref_coerce_for_col(best_v, col_ty)
          let ext_watched : Array[String] = []
          for dep in ref_collect_derived_dep_entities_cols(d) {
            if dep.entity == source_entity {
              ext_watched.push(dep.col)
            }
          }
          let ext_group_touched = self.group_has_changed_source_row(
            s0, tables, hrow, source_entity, group_by_fks, changed_pks_by_ent, ext_watched,
            written_cols_by_ent_pk,
          )
          if ext_group_touched {
            mark_ext_refreshed(ent, rid)
            ref_inc_map_i64(host_ivm_refresh_ops, (ent, rid))
          }
          if !ref_values_equal(old_v, new_v) {
            hrow.cols[col] = new_v
            if !already_bumped_this_layer.contains((ent, rid)) {
              hrow.version = hrow.version + 1L
              already_bumped_this_layer[(ent, rid)] = true
            }
            mark_ivm_touched(ent, rid)
            if !ext_group_touched {
              ref_inc_map_i64(host_ivm_refresh_ops, (ent, rid))
            }
          }
        }
      }
      @ontology.DerivedDef::KeyedProjection(..) => {
        if kp_done.contains(ent) {
          continue
        }
        kp_done[ent] = true
        self.recompute_kp_entity(
          ent, tables, already_bumped_this_layer, host_ivm_refresh_ops, kp_created,
          kp_deleted, ivm_touched, now_ms,
        )
      }
    }
  }
  (kp_created, kp_deleted, ivm_touched, ext_refreshed, ivm_refreshed)
}

///|
/// Computes deterministic natural-key PK (`kp:<sha256>`) matching Axiom's KP natural-key identity spec.
fn ref_kp_natural_pk(
  key_vals : Array[(@driver.SqlValue, @ontology.ColumnValueType)],
) -> String {
  if key_vals.length() == 1 {
    let txt = ref_pg_text_of_val(key_vals[0].0, Some(key_vals[0].1)).unwrap_or(
      "",
    )
    return "kp:\{@digest.sha256_hex(txt)}"
  }
  let buf = StringBuilder()
  for i = 0; i < key_vals.length(); i = i + 1 {
    if i > 0 {
      buf.write_char('|')
    }
    let txt = ref_pg_text_of_val(key_vals[i].0, Some(key_vals[i].1)).unwrap_or(
      "",
    )
    let len_str = txt.length().to_string()
    buf.write_string("\{len_str}:\{txt}")
  }
  "kp:\{@digest.sha256_hex(buf.to_string())}"
}

///|
fn RefOracleDb::recompute_kp_entity(
  self : RefOracleDb,
  ent : String,
  tables : Map[String, Map[String, RefRow]],
  already_bumped_this_layer : Map[(String, String), Bool],
  host_ivm_refresh_ops : Map[(String, String), Int64],
  kp_created : Map[String, Array[String]],
  kp_deleted : Map[String, Array[String]],
  ivm_touched : Map[String, Array[String]],
  now_ms : Int64,
) -> Unit raise RefOracleError {
  let spec = self.entities[ent]
  let kp_cols : Array[
    (String, @ontology.ColumnValueType, Array[@ontology.KeyedProjectionSource]),
  ] = []
  let mut host_key_cols : ReadOnlyArray[String] = ReadOnlyArray::from_array([])
  for d in spec.derived() {
    match d.def() {
      @ontology.DerivedDef::KeyedProjection(
        source_entity~,
        key_cols~,
        value_expr~,
        reducer~,
        filter~,
        extra_sources~,
      ) => {
        if host_key_cols.length() == 0 {
          host_key_cols = key_cols
        }
        let srcs : Array[@ontology.KeyedProjectionSource] = [
          @ontology.KeyedProjectionSource::new(
            source_entity~,
            key_cols~,
            value_expr~,
            reducer~,
            filter~,
          ),
        ]
        for es in extra_sources {
          srcs.push(es)
        }
        let cty = self.col_map[(ent, d.col())].value_type
        kp_cols.push((d.col(), cty, srcs))
      }
      _ => ()
    }
  }

  // Group all contributing source rows by KP natural PK
  // For each PK: store key values, multiplicity, and per-col accumulator
  let key_vals_by_pk : Map[String, Array[(String, @driver.SqlValue)]] = Map([])
  let mult_by_pk : Map[String, Int64] = Map([])
  let col_vals_by_pk : Map[(String, String), @driver.SqlValue] = Map([])

  for kc_idx = 0; kc_idx < kp_cols.length(); kc_idx = kc_idx + 1 {
    let (dcol, cty, srcs) = kp_cols[kc_idx]
    for src in srcs {
      let src_tbl = tables[src.source_entity]
      for _, srow in src_tbl {
        match src.filter {
          Some(fexpr) => {
            let fctx : RefEvalCtx = {
              db: self,
              s0: tables,
              target_ent: Some(src.source_entity),
              target_row: Some(srow),
              cause_ent: None,
              cause_row: None,
              join_rows: Map([]),
              params: Map([]),
              array_params: Map([]),
              arg_fields: Map([]),
              caller_id: None,
              now_ms,
              onlyby_param_map: Map([]),
              strict_onlyby_map: false,
            }
            if ref_sql_to_tri(fctx.eval_expr(fexpr)) != TriTrue {
              continue
            }
          }
          None => ()
        }
        // Extract key tuple (skip if any key col is NULL)
        let kpairs : Array[(@driver.SqlValue, @ontology.ColumnValueType)] = []
        let hkpairs : Array[(String, @driver.SqlValue)] = []
        let mut any_null_key = false
        for ki = 0; ki < src.key_cols.length(); ki = ki + 1 {
          let skc = src.key_cols[ki]
          let hkc = host_key_cols[ki]
          let hty = self.col_map[(ent, hkc)].value_type
          let raw_kv = self.col_val(srow, skc)
          if raw_kv == @driver.SqlValue::Null {
            any_null_key = true
            break
          }
          let norm_kv = ref_coerce_for_col(raw_kv, hty)
          kpairs.push((norm_kv, hty))
          hkpairs.push((hkc, norm_kv))
        }
        if any_null_key {
          continue
        }
        let pk = ref_kp_natural_pk(kpairs)
        if !key_vals_by_pk.contains(pk) {
          key_vals_by_pk[pk] = hkpairs
        }
        mult_by_pk[pk] = mult_by_pk.get(pk).unwrap_or(0L) + 1L

        let vctx : RefEvalCtx = {
          db: self,
          s0: tables,
          target_ent: Some(src.source_entity),
          target_row: Some(srow),
          cause_ent: None,
          cause_row: None,
          join_rows: Map([]),
          params: Map([]),
          array_params: Map([]),
          arg_fields: Map([]),
          caller_id: None,
          now_ms,
          onlyby_param_map: Map([]),
          strict_onlyby_map: false,
        }
        match src.reducer {
          Some(@ontology.ProjectionReducer::Count) => {
            let cur = match col_vals_by_pk.get((pk, dcol)) {
              Some(@driver.SqlValue::Int(n)) => n
              _ => 0L
            }
            col_vals_by_pk[(pk, dcol)] = @driver.SqlValue::Int(cur + 1L)
          }
          Some(@ontology.ProjectionReducer::Sum(sum_expr)) => {
            let ev = vctx.eval_expr(sum_expr)
            let is_dec = match cty {
              @ontology.ColumnValueType::Decimal(..) => true
              _ => false
            }
            if is_dec {
              let scale = match cty {
                @ontology.ColumnValueType::Decimal(scale~, ..) => scale
                _ => 0
              }
              let cur = col_vals_by_pk
                .get((pk, dcol))
                .unwrap_or(
                  @driver.SqlValue::decimal_from_unscaled(
                    @bigint.BigInt::from_int(0),
                    scale~,
                  ),
                )
              let added = if ev == @driver.SqlValue::Null {
                cur
              } else {
                ref_numeric_add(cur, ev)
              }
              col_vals_by_pk[(pk, dcol)] = ref_coerce_for_col(added, cty)
            } else {
              let cur = match col_vals_by_pk.get((pk, dcol)) {
                Some(@driver.SqlValue::Int(n)) => n
                _ => 0L
              }
              let delta = match ev {
                @driver.SqlValue::Int(n) => n
                @driver.SqlValue::Null => 0L
                _ =>
                  raise RefOracleError::EvalFailure(
                    "KP Sum on Int64 got non-int",
                  )
              }
              col_vals_by_pk[(pk, dcol)] = @driver.SqlValue::Int(cur + delta)
            }
          }
          None => {
            let ev = vctx.eval_expr(src.value_expr)
            col_vals_by_pk[(pk, dcol)] = ref_coerce_for_col(ev, cty)
          }
        }
      }
    }
  }

  let host_tbl = tables[ent]
  // Delete zero-multiplicity existing KP rows
  let to_del : Array[String] = []
  for pk, _ in host_tbl {
    if !mult_by_pk.contains(pk) {
      to_del.push(pk)
    }
  }
  for pk in to_del {
    host_tbl.remove(pk)
    match kp_deleted.get(ent) {
      Some(arr) => arr.push(pk)
      None => kp_deleted[ent] = [pk]
    }
  }

  // Upsert live KP rows
  for pk, hkpairs in key_vals_by_pk {
    let mult = mult_by_pk[pk]
    let new_cols : Map[String, @driver.SqlValue] = Map([])
    for pair in hkpairs {
      new_cols[pair.0] = pair.1
    }
    for kc in kp_cols {
      let (dcol, cty, _) = kc
      let dv = match col_vals_by_pk.get((pk, dcol)) {
        Some(v) => v
        None =>
          match cty {
            @ontology.ColumnValueType::Int64 => @driver.SqlValue::Int(0L)
            @ontology.ColumnValueType::Decimal(scale~, ..) =>
              @driver.SqlValue::decimal_from_unscaled(
                @bigint.BigInt::from_int(0),
                scale~,
              )
            _ => @driver.SqlValue::Null
          }
      }
      new_cols[dcol] = dv
    }
    match host_tbl.get(pk) {
      Some(existing) => {
        let mut changed = existing.kp_multiplicity != Some(mult)
        for k, nv in new_cols {
          let ov = existing.cols.get(k).unwrap_or(@driver.SqlValue::Null)
          if !ref_values_equal(ov, nv) {
            changed = true
          }
          existing.cols[k] = nv
        }
        existing.kp_multiplicity = Some(mult)
        if changed {
          if !already_bumped_this_layer.contains((ent, pk)) {
            existing.version = existing.version + 1L
            already_bumped_this_layer[(ent, pk)] = true
          }
          ref_inc_map_i64(host_ivm_refresh_ops, (ent, pk))
          match ivm_touched.get(ent) {
            Some(arr) => arr.push(pk)
            None => ivm_touched[ent] = [pk]
          }
        }
      }
      None => {
        // Initialize any non-KP SameRowScalar derived cols to Null (filled by subsequent topo step)
        for c in spec.columns() {
          if !new_cols.contains(c.name) {
            new_cols[c.name] = @driver.SqlValue::Null
          }
        }
        host_tbl[pk] = {
          id: pk,
          version: 1L,
          cols: new_cols,
          kp_multiplicity: Some(mult),
        }
        already_bumped_this_layer[(ent, pk)] = true
        match kp_created.get(ent) {
          Some(arr) => arr.push(pk)
          None => kp_created[ent] = [pk]
        }
        match ivm_touched.get(ent) {
          Some(arr) => arr.push(pk)
          None => ivm_touched[ent] = [pk]
        }
      }
    }
  }
}

///|
/// Validates all transaction-end constraints (`NOT NULL`, `CheckConstraint`, `UniqueConstraint`, `ForeignKeyConstraint`).
fn RefOracleDb::validate_all_constraints(
  self : RefOracleDb,
  tables : Map[String, Map[String, RefRow]],
  now_ms : Int64,
) -> Unit raise RefOracleError {
  for ent in self.entity_order {
    let spec = self.entities[ent]
    let tbl = tables[ent]

    // 1. NOT NULL on non-derived columns
    for c in spec.columns() {
      match c.role {
        @ontology.ColumnRoleKind::Derived => continue
        _ => ()
      }
      if !c.nullable {
        for rid, row in tbl {
          if row.cols.get(c.name).unwrap_or(@driver.SqlValue::Null) ==
            @driver.SqlValue::Null {
            raise RefOracleError::ConstraintRefused(
              "NOT NULL violation on \{ent}(\{rid}).\{c.name}",
            )
          }
        }
      }
    }

    // 2. CheckConstraint
    for chk in spec.checks() {
      match chk {
        @ontology.CheckConstraint::NeqCols(name~, col_a~, col_b~) =>
          for rid, row in tbl {
            let va = self.col_val(row, col_a)
            let vb = self.col_val(row, col_b)
            if va != @driver.SqlValue::Null &&
              vb != @driver.SqlValue::Null &&
              ref_values_equal(va, vb) {
              raise RefOracleError::ConstraintRefused(
                "CHECK \{name} violated on \{ent}(\{rid})",
              )
            }
          }
        @ontology.CheckConstraint::Predicate(name~, expr~) =>
          for rid, row in tbl {
            let ctx : RefEvalCtx = {
              db: self,
              s0: tables,
              target_ent: Some(ent),
              target_row: Some(row),
              cause_ent: None,
              cause_row: None,
              join_rows: Map([]),
              params: Map([]),
              array_params: Map([]),
              arg_fields: Map([]),
              caller_id: None,
              now_ms,
              onlyby_param_map: Map([]),
              strict_onlyby_map: false,
            }
            // SQL CHECK fails ONLY when predicate evaluates to FALSE (NULL passes)
            if ref_sql_to_tri(ctx.eval_expr(expr)) == TriFalse {
              raise RefOracleError::ConstraintRefused(
                "CHECK \{name} violated on \{ent}(\{rid})",
              )
            }
          }
      }
    }

    // 3. UniqueConstraint
    for uq in spec.uniques() {
      match uq {
        @ontology.UniqueConstraint::UniqueCols(name~, cols~) => {
          let seen : Array[Array[@driver.SqlValue]] = []
          for _, row in tbl {
            let tup : Array[@driver.SqlValue] = []
            let mut any_null = false
            for c in cols {
              let v = self.col_val(row, c)
              if v == @driver.SqlValue::Null {
                any_null = true
                break
              }
              tup.push(v)
            }
            if any_null {
              continue
            }
            for prev in seen {
              let mut eq = true
              for i = 0; i < tup.length(); i = i + 1 {
                if !ref_values_equal(prev[i], tup[i]) {
                  eq = false
                  break
                }
              }
              if eq {
                raise RefOracleError::ConstraintRefused(
                  "UNIQUE \{name} violated on \{ent}",
                )
              }
            }
            seen.push(tup)
          }
        }
        @ontology.UniqueConstraint::SymmetricUnique(name~, col_a~, col_b~) => {
          let seen : Array[(@driver.SqlValue, @driver.SqlValue)] = []
          for _, row in tbl {
            let va = self.col_val(row, col_a)
            let vb = self.col_val(row, col_b)
            if va == @driver.SqlValue::Null || vb == @driver.SqlValue::Null {
              continue
            }
            let pair = if ref_values_compare(va, vb) <= 0 {
              (va, vb)
            } else {
              (vb, va)
            }
            for prev in seen {
              if ref_values_equal(prev.0, pair.0) &&
                ref_values_equal(prev.1, pair.1) {
                raise RefOracleError::ConstraintRefused(
                  "SYMMETRIC UNIQUE \{name} violated on \{ent}",
                )
              }
            }
            seen.push(pair)
          }
        }
        @ontology.UniqueConstraint::PartialUnique(name~, cols~, where_expr~) => {
          let seen : Array[Array[@driver.SqlValue]] = []
          for _, row in tbl {
            let ctx : RefEvalCtx = {
              db: self,
              s0: tables,
              target_ent: Some(ent),
              target_row: Some(row),
              cause_ent: None,
              cause_row: None,
              join_rows: Map([]),
              params: Map([]),
              array_params: Map([]),
              arg_fields: Map([]),
              caller_id: None,
              now_ms,
              onlyby_param_map: Map([]),
              strict_onlyby_map: false,
            }
            if ref_sql_to_tri(ctx.eval_expr(where_expr)) != TriTrue {
              continue
            }
            let tup : Array[@driver.SqlValue] = []
            let mut any_null = false
            for c in cols {
              let v = self.col_val(row, c)
              if v == @driver.SqlValue::Null {
                any_null = true
                break
              }
              tup.push(v)
            }
            if any_null {
              continue
            }
            for prev in seen {
              let mut eq = true
              for i = 0; i < tup.length(); i = i + 1 {
                if !ref_values_equal(prev[i], tup[i]) {
                  eq = false
                  break
                }
              }
              if eq {
                raise RefOracleError::ConstraintRefused(
                  "PARTIAL UNIQUE \{name} violated on \{ent}",
                )
              }
            }
            seen.push(tup)
          }
        }
      }
    }

    // 4. ForeignKeyConstraint (explicit + ImmutableRef implicit FK)
    let fks : Array[(String, String, String, String)] = []
    for fk in spec.foreign_keys() {
      fks.push((fk.name, fk.child_fk_col, fk.target_entity, fk.parent_ref_col))
    }
    for c in spec.columns() {
      match c.role {
        @ontology.ColumnRoleKind::ImmutableRef(target_entity~, parent_ref_col~) =>
          fks.push(
            ("fk_\{ent}_\{c.name}", c.name, target_entity, parent_ref_col),
          )
        _ => ()
      }
    }
    for fk in fks {
      let (fk_name, child_col, tgt_ent, parent_col) = fk
      let tgt_tbl = tables[tgt_ent]
      for rid, row in tbl {
        let fv = self.col_val(row, child_col)
        if fv == @driver.SqlValue::Null {
          continue
        }
        let mut found = false
        if parent_col == "id" {
          match fv {
            @driver.SqlValue::Text(tid) => found = tgt_tbl.contains(tid)
            _ => ()
          }
        } else {
          for _, trow in tgt_tbl {
            let pv = self.col_val(trow, parent_col)
            if pv != @driver.SqlValue::Null && ref_values_equal(fv, pv) {
              found = true
              break
            }
          }
        }
        if !found {
          raise RefOracleError::ConstraintRefused(
            "FK \{fk_name} violated on \{ent}(\{rid}).\{child_col}",
          )
        }
      }
    }
  }
}

///|
/// Main Issue #63 stratified row-by-row folding dispatch reference evaluator.
/// On any refusal / constraint / safety violation, `self.tables` remains UNCHANGED (atomic rollback).
fn RefOracleDb::dispatch(
  self : RefOracleDb,
  interaction_name : String,
  input~ : @engine.DispatchInput = @engine.DispatchInput::new(),
) -> RefDispatchResult raise RefOracleError {
  let inter = match self.interactions.get(interaction_name) {
    Some(i) => i
    None =>
      raise RefOracleError::EvalFailure(
        "unknown interaction \{interaction_name}",
      )
  }

  // Work on a cloned transaction snapshot; commit only on complete success!
  let prev_versions : Map[(String, String), Int64] = Map([])
  for ent, tbl in self.tables {
    for rid, r in tbl {
      prev_versions[(ent, rid)] = r.version
    }
  }
  let work_tables = ref_clone_tables(self.tables)
  let res = self.dispatch_in_tx(inter, input, work_tables, prev_versions) catch {
    RefOracleError::Refused(code) =>
      return {
        status: RefOutcomeStatus::Refused(code),
        changes: [],
        prev_versions,
        direct_write_layers: Map([]),
        host_ivm_refresh_ops: Map([]),
        lookup_anchor_hits: Map([]),
        ivm_mutated: Map([]),
        extremum_refreshed: Map([]),
        ivm_refreshed: Map([]),
        surviving_touched_by_ent: Map([]),
      }
    RefOracleError::ConstraintRefused(_) =>
      return {
        status: RefOutcomeStatus::ConstraintRefused,
        changes: [],
        prev_versions,
        direct_write_layers: Map([]),
        host_ivm_refresh_ops: Map([]),
        lookup_anchor_hits: Map([]),
        ivm_mutated: Map([]),
        extremum_refreshed: Map([]),
        ivm_refreshed: Map([]),
        surviving_touched_by_ent: Map([]),
      }
    RefOracleError::SafetyViolation(kind) =>
      return {
        status: RefOutcomeStatus::SafetyViolation(kind),
        changes: [],
        prev_versions,
        direct_write_layers: Map([]),
        host_ivm_refresh_ops: Map([]),
        lookup_anchor_hits: Map([]),
        ivm_mutated: Map([]),
        extremum_refreshed: Map([]),
        ivm_refreshed: Map([]),
        surviving_touched_by_ent: Map([]),
      }
    RefOracleError::InvalidParam(_) =>
      return {
        status: RefOutcomeStatus::InvalidParam,
        changes: [],
        prev_versions,
        direct_write_layers: Map([]),
        host_ivm_refresh_ops: Map([]),
        lookup_anchor_hits: Map([]),
        ivm_mutated: Map([]),
        extremum_refreshed: Map([]),
        ivm_refreshed: Map([]),
        surviving_touched_by_ent: Map([]),
      }
    other => raise other
  }
  // Commit atomic snapshot
  for ent in self.entity_order {
    self.tables[ent] = work_tables[ent]
  }
  res
}

///|
fn RefOracleDb::dispatch_in_tx(
  self : RefOracleDb,
  inter : @ontology.InteractionDecl,
  input : @engine.DispatchInput,
  work_tables : Map[String, Map[String, RefRow]],
  prev_versions : Map[(String, String), Int64],
) -> RefDispatchResult raise RefOracleError {
  // 0. Validate required parameters and JSON param strictness (Issue #72 parity)
  let norm_params : Map[String, @driver.SqlValue] = Map([])
  for k, v in input.params {
    norm_params[k] = v
  }
  for pd in inter.params {
    match pd.value_type {
      @ontology.ColumnValueType::TextArray =>
        match input.array_params.get(pd.name) {
          None =>
            if pd.required {
              raise RefOracleError::InvalidParam(
                "missing required TextArray param \{pd.name}",
              )
            }
          Some(@engine.ArrayParam::TextArray(_)) => ()
          Some(@engine.ArrayParam::IntArray(_)) =>
            raise RefOracleError::InvalidParam(
              "param \{pd.name} expects TextArray",
            )
        }
      @ontology.ColumnValueType::IntArray =>
        match input.array_params.get(pd.name) {
          None =>
            if pd.required {
              raise RefOracleError::InvalidParam(
                "missing required IntArray param \{pd.name}",
              )
            }
          Some(@engine.ArrayParam::IntArray(_)) => ()
          Some(@engine.ArrayParam::TextArray(_)) =>
            raise RefOracleError::InvalidParam(
              "param \{pd.name} expects IntArray",
            )
        }
      _ =>
        match norm_params.get(pd.name) {
          None | Some(@driver.SqlValue::Null) =>
            if pd.required {
              raise RefOracleError::InvalidParam(
                "missing required param \{pd.name}",
              )
            }
          Some(v) => norm_params[pd.name] = ref_coerce_for_col(v, pd.value_type)
        }
    }
  }

  // 1. Caller policy & caller guards (evaluated on initial snapshot before Layer 0)
  if inter.reverify_caller_in_tx && input.caller_id is None {
    raise RefOracleError::Refused("CALLER_UNAUTHENTICATED")
  }
  let base_ctx : RefEvalCtx = {
    db: self,
    s0: work_tables,
    target_ent: None,
    target_row: None,
    cause_ent: None,
    cause_row: None,
    join_rows: Map([]),
    params: norm_params,
    array_params: input.array_params,
    arg_fields: Map([]),
    caller_id: input.caller_id,
    now_ms: input.now_ms,
    onlyby_param_map: Map([]),
    strict_onlyby_map: false,
  }
  match inter.caller_policy {
    Some(cp) =>
      if base_ctx.eval_policy_expr(cp) != TriTrue {
        raise RefOracleError::Refused("CALLER_POLICY_DENIED")
      }
    None => ()
  }
  for cg in inter.caller_guards {
    if base_ctx.eval_policy_expr(cg.1) != TriTrue {
      raise RefOracleError::Refused(cg.0)
    }
  }

  // Per-dispatch tracking for Rule 6, outcomes, and `_Change_` audit
  let reached_set : Map[(String, String, String, String), Bool] = Map([]) // (transition_name, ent, row_id, target_state)
  let created_ids_by_ent : Map[String, Map[String, Bool]] = Map([])
  let touched_ids_by_ent : Map[String, Map[String, Bool]] = Map([])
  let direct_write_layers : Map[(String, String), Int64] = Map([])
  let host_ivm_refresh_ops : Map[(String, String), Int64] = Map([])
  let lookup_anchor_hits : Map[(String, String), Int64] = Map([])
  let ivm_mutated : Map[(String, String), Bool] = Map([])
  let extremum_refreshed : Map[(String, String), Bool] = Map([])
  let ivm_refreshed : Map[(String, String), Bool] = Map([])
  let all_changes : Array[RefChangeRecord] = []

  fn record_created(ent : String, rid : String) {
    match created_ids_by_ent.get(ent) {
      Some(m) => m[rid] = true
      None => created_ids_by_ent[ent] = Map([(rid, true)])
    }
    match touched_ids_by_ent.get(ent) {
      Some(m) => m[rid] = true
      None => touched_ids_by_ent[ent] = Map([(rid, true)])
    }
  }

  fn record_touched(ent : String, rid : String) {
    match touched_ids_by_ent.get(ent) {
      Some(m) => m[rid] = true
      None => touched_ids_by_ent[ent] = Map([(rid, true)])
    }
  }

  fn record_deleted(ent : String, rid : String) {
    match created_ids_by_ent.get(ent) {
      Some(m) => m.remove(rid)
      None => ()
    }
    match touched_ids_by_ent.get(ent) {
      Some(m) => m.remove(rid)
      None => ()
    }
  }

  // Build Layer 0 active rules from InteractionDecl.actions
  let mut active_rules : Array[RefRuleSpec] = []
  for act in inter.actions {
    if act.is_batch() {
      let items = input.batch_items.get(act.name()).unwrap_or([])
      for idx = 0; idx < items.length(); idx = idx + 1 {
        active_rules.push({
          target_ent: act.target_ent(),
          match_spec: act.match_spec(),
          body: act.body(),
          from_states: act.from_states(),
          valid_from_states: act.valid_from_states(),
          transition_tag: act.transition_tag(),
          reached_state: act.reached_state(),
          param_expr: act.param_expr(),
          order: act.order(),
          binding_ordinal: act.binding_ordinal(),
          decl_ordinal: act.decl_ordinal(),
          decl_name: act.name(),
          on_zero_match_refuse: act.on_zero_match_refuse(),
          cause_ent: None,
          cause_row: None,
          payload_index: idx,
          batch_args: items[idx],
        })
      }
    } else {
      active_rules.push({
        target_ent: act.target_ent(),
        match_spec: act.match_spec(),
        body: act.body(),
        from_states: act.from_states(),
        valid_from_states: act.valid_from_states(),
        transition_tag: act.transition_tag(),
        reached_state: act.reached_state(),
        param_expr: act.param_expr(),
        order: act.order(),
        binding_ordinal: act.binding_ordinal(),
        decl_ordinal: act.decl_ordinal(),
        decl_name: act.name(),
        on_zero_match_refuse: act.on_zero_match_refuse(),
        cause_ent: None,
        cause_row: None,
        payload_index: 0,
        batch_args: Map([]),
      })
    }
  }

  let mut layer : Int32 = 0
  while active_rules.length() > 0 {
    if layer > 64 {
      raise RefOracleError::EvalFailure("cascade exceeded max layer bound 64")
    }
    // Snapshot s0 at the beginning of this layer (Rule 1)
    let s0 = ref_clone_tables(work_tables)

    // Resolve matched target rows for each active rule against s0
    let apps_by_ent : Map[String, Array[RefRuleApp]] = Map([])
    let mut layer_refusal : RefRefusalKey? = None

    for rule in active_rules {
      let tent = rule.target_ent
      let rule_args = self.eval_rule_args(
        s0,
        rule,
        norm_params,
        input.array_params,
        input.caller_id,
        input.now_ms,
      )
      let eval_rule : RefRuleSpec = { ..rule, batch_args: rule_args, }
      let rule_ctx : RefEvalCtx = {
        db: self,
        s0,
        target_ent: None,
        target_row: None,
        cause_ent: eval_rule.cause_ent,
        cause_row: eval_rule.cause_row,
        join_rows: Map([]),
        params: norm_params,
        array_params: input.array_params,
        arg_fields: eval_rule.batch_args,
        caller_id: input.caller_id,
        now_ms: input.now_ms,
        onlyby_param_map: Map([]),
        strict_onlyby_map: false,
      }
      let matched_targets : Array[(String, Bool)] = [] // (pk, is_birth)
      let mut dup_born_in_s0 = false
      match eval_rule.match_spec {
        @ontology.MatchSpec::MatchBorn(id_expr~) => {
          let id_v = rule_ctx.eval_expr(id_expr)
          match id_v {
            @driver.SqlValue::Text(pk) =>
              if s0[tent].contains(pk) {
                dup_born_in_s0 = true
                layer_refusal = Some(
                  ref_better_refusal(layer_refusal, {
                    decl_ordinal: eval_rule.decl_ordinal,
                    decl_name: eval_rule.decl_name,
                    branch_ordinal: 0,
                    payload_index: eval_rule.payload_index,
                    code: "DUPLICATE_PRIMARY_KEY:\{tent}",
                  }),
                )
              } else {
                matched_targets.push((pk, true))
              }
            _ =>
              raise RefOracleError::InvalidParam(
                "MatchBorn id_expr evaluated to non-text",
              )
          }
        }
        @ontology.MatchSpec::MatchKeyOrBorn(id_expr~) => {
          let id_v = rule_ctx.eval_expr(id_expr)
          match id_v {
            @driver.SqlValue::Text(pk) => {
              let exists = s0[tent].contains(pk)
              matched_targets.push((pk, !exists))
            }
            _ =>
              raise RefOracleError::InvalidParam(
                "MatchKeyOrBorn id_expr evaluated to non-text",
              )
          }
        }
        @ontology.MatchSpec::MatchConst(const_pk~) =>
          if s0[tent].contains(const_pk) {
            matched_targets.push((const_pk, false))
          }
        @ontology.MatchSpec::MatchSelf =>
          match eval_rule.cause_row {
            Some(crow) =>
              if s0[tent].contains(crow.id) {
                matched_targets.push((crow.id, false))
              }
            None =>
              raise RefOracleError::EvalFailure("MatchSelf without cause row")
          }
        @ontology.MatchSpec::MatchUpFk(fk_col~, parent_ref_col~) =>
          match eval_rule.cause_row {
            Some(crow) => {
              let fk_v = self.col_val(crow, fk_col)
              if fk_v != @driver.SqlValue::Null {
                if parent_ref_col == "id" {
                  match fk_v {
                    @driver.SqlValue::Text(pk) =>
                      if s0[tent].contains(pk) {
                        matched_targets.push((pk, false))
                      }
                    _ => ()
                  }
                } else {
                  let pks : Array[String] = []
                  for pk, trow in s0[tent] {
                    let pv = self.col_val(trow, parent_ref_col)
                    if pv != @driver.SqlValue::Null &&
                      ref_values_equal(fk_v, pv) {
                      pks.push(pk)
                    }
                  }
                  pks.sort_by(ref_utf8_c_compare)
                  for pk in pks {
                    matched_targets.push((pk, false))
                  }
                }
              }
            }
            None =>
              raise RefOracleError::EvalFailure("MatchUpFk without cause row")
          }
        @ontology.MatchSpec::MatchByColEq(target_col~, scalar~, extra_filter~) => {
          let sv : @driver.SqlValue = match scalar {
            @ontology.ScalarRef::ParamScalar(pname) =>
              norm_params.get(pname).unwrap_or(@driver.SqlValue::Null)
            @ontology.ScalarRef::ConstScalar(c) => @driver.SqlValue::Text(c)
            @ontology.ScalarRef::CausePkScalar =>
              match eval_rule.cause_row {
                Some(cr) => @driver.SqlValue::Text(cr.id)
                None =>
                  raise RefOracleError::EvalFailure(
                    "CausePkScalar without cause row",
                  )
              }
          }
          if sv != @driver.SqlValue::Null {
            let pks : Array[String] = []
            for pk, trow in s0[tent] {
              let tv = self.col_val(trow, target_col)
              if tv == @driver.SqlValue::Null || !ref_values_equal(tv, sv) {
                continue
              }
              match extra_filter {
                Some(ef) => {
                  let ectx : RefEvalCtx = {
                    ..rule_ctx,
                    target_ent: Some(tent),
                    target_row: Some(trow),
                  }
                  if ref_sql_to_tri(ectx.eval_expr(ef)) != TriTrue {
                    continue
                  }
                }
                None => ()
              }
              pks.push(pk)
            }
            pks.sort_by(ref_utf8_c_compare)
            for pk in pks {
              matched_targets.push((pk, false))
            }
          }
        }
      }

      if matched_targets.length() == 0 && !dup_born_in_s0 {
        match eval_rule.on_zero_match_refuse {
          Some(code) =>
            layer_refusal = Some(
              ref_better_refusal(layer_refusal, {
                decl_ordinal: eval_rule.decl_ordinal,
                decl_name: eval_rule.decl_name,
                branch_ordinal: 0,
                payload_index: eval_rule.payload_index,
                code,
              }),
            )
          None => ()
        }
      }

      for mt in matched_targets {
        let (pk, _is_birth) = mt
        let order_val : @driver.SqlValue? = match eval_rule.order {
          None => None
          Some(@ontology.OrderSpec::ConstOrder(n)) =>
            Some(@driver.SqlValue::Int(n))
          Some(@ontology.OrderSpec::TargetColOrder(col~)) =>
            match s0[tent].get(pk) {
              Some(tr) => Some(self.col_val(tr, col))
              None => Some(@driver.SqlValue::Null)
            }
          Some(@ontology.OrderSpec::CauseColOrder(col~)) =>
            match eval_rule.cause_row {
              Some(cr) => Some(self.col_val(cr, col))
              None => Some(@driver.SqlValue::Null)
            }
          Some(@ontology.OrderSpec::ArgOrder(expr~)) => {
            let octx : RefEvalCtx = {
              ..rule_ctx,
              target_ent: Some(tent),
              target_row: s0[tent].get(pk),
            }
            Some(octx.eval_expr(expr))
          }
        }
        let app : RefRuleApp = { rule: eval_rule, target_pk: pk, order_val, }
        match apps_by_ent.get(tent) {
          Some(arr) => arr.push(app)
          None => apps_by_ent[tent] = [app]
        }
      }
    }

    // Track per-layer births, state entries, bumped rows, and per-entity changed PKs
    let born_in_layer : Array[(String, String)] = []
    let entered_states_in_layer : Array[(String, String, String)] = [] // (ent, pk, state)
    let bumped_in_layer : Map[(String, String), Bool] = Map([])
    let changed_pks_by_ent : Map[String, Map[String, Bool]] = Map([])
    let written_cols_by_ent_pk : Map[(String, String), Map[String, Bool]] = Map([],
    )
    fn mark_changed_pk(e : String, p : String) {
      match changed_pks_by_ent.get(e) {
        Some(m) => m[p] = true
        None => changed_pks_by_ent[e] = Map([(p, true)])
      }
    }
    fn mark_written_col(e : String, p : String, c : String) {
      match written_cols_by_ent_pk.get((e, p)) {
        Some(m) => m[c] = true
        None => written_cols_by_ent_pk[(e, p)] = Map([(c, true)])
      }
    }
    let entities_in_layer : Array[String] = []
    for ent, _ in apps_by_ent {
      entities_in_layer.push(ent)
    }
    entities_in_layer.sort_by(ref_utf8_c_compare)

    // Execute per-entity, per-PK sequential folding (Rule 2, 3, 4, 6)
    for ent in entities_in_layer {
      let spec = self.entities[ent]
      let ent_apps = apps_by_ent[ent]
      let by_pk : Map[String, Array[RefRuleApp]] = Map([])
      for app in ent_apps {
        match by_pk.get(app.target_pk) {
          Some(arr) => arr.push(app)
          None => by_pk[app.target_pk] = [app]
        }
      }
      let pks : Array[String] = []
      for pk, _ in by_pk {
        pks.push(pk)
      }
      pks.sort_by(ref_utf8_c_compare)

      for pk in pks {
        let row_apps = by_pk[pk]
        // Sort row_apps by formal declaration/order total order
        // Simple insertion sort to allow `raise RefOracleError`
        for i = 1; i < row_apps.length(); i = i + 1 {
          let key = row_apps[i]
          let mut j = i - 1
          while j >= 0 && ref_rule_app_sort_compare(row_apps[j], key) > 0 {
            row_apps[j + 1] = row_apps[j]
            j = j - 1
          }
          row_apps[j + 1] = key
        }

        // Check duplicate birth in same layer (`F-04` / `D-04`):
        // Defer into `layer_refusal` using Issue #63 `RefusalKey` arbitration rather than
        // raising immediately, aligning with `fold.mbt:1495-1513, 1600-1645`.
        let born_apps : Array[RefRuleApp] = []
        for app in row_apps {
          match app.rule.match_spec {
            @ontology.MatchSpec::MatchBorn(..) => born_apps.push(app)
            _ => ()
          }
        }
        if born_apps.length() > 1 {
          let dup_code = "DUPLICATE_PRIMARY_KEY:\{ent}"
          fn max_born_ref_app(a : RefRuleApp, b : RefRuleApp) -> RefRuleApp {
            let cmp_ord = a.rule.decl_ordinal.compare(b.rule.decl_ordinal)
            let cmp_ab = if cmp_ord != 0 {
              cmp_ord
            } else {
              let cmp_name = ref_utf8_c_compare(
                a.rule.decl_name,
                b.rule.decl_name,
              )
              if cmp_name != 0 {
                cmp_name
              } else {
                a.rule.payload_index.compare(b.rule.payload_index)
              }
            }
            if cmp_ab >= 0 {
              a
            } else {
              b
            }
          }
          let mut has_unordered_pair = false
          for bi = 0; bi < born_apps.length(); bi = bi + 1 {
            for bj = bi + 1; bj < born_apps.length(); bj = bj + 1 {
              let ba = born_apps[bi]
              let bb = born_apps[bj]
              if ba.order_val is None || bb.order_val is None {
                has_unordered_pair = true
                let hi = max_born_ref_app(ba, bb)
                layer_refusal = Some(
                  ref_better_refusal(layer_refusal, {
                    decl_ordinal: hi.rule.decl_ordinal,
                    decl_name: hi.rule.decl_name,
                    branch_ordinal: 0,
                    payload_index: hi.rule.payload_index,
                    code: dup_code,
                  }),
                )
              }
            }
          }
          if !has_unordered_pair {
            let prev_owner = born_apps[0]
            for bi = 1; bi < born_apps.length(); bi = bi + 1 {
              let hi = max_born_ref_app(prev_owner, born_apps[bi])
              layer_refusal = Some(
                ref_better_refusal(layer_refusal, {
                  decl_ordinal: hi.rule.decl_ordinal,
                  decl_name: hi.rule.decl_name,
                  branch_ordinal: 0,
                  payload_index: hi.rule.payload_index,
                  code: dup_code,
                }),
              )
            }
          }
          continue
        }

        // Initialize fold row state from s0 (or empty new row if born)
        let existed_in_s0 = s0[ent].contains(pk)
        let fold_st : RefFoldRowState = match s0[ent].get(pk) {
          Some(orig) =>
            {
              row: orig.clone(),
              is_born: false,
              deleted: false,
              modified: false,
              null_delta_poisoned: Map([]),
            }
          None => {
            let init_cols : Map[String, @driver.SqlValue] = Map([])
            for c in spec.columns() {
              init_cols[c.name] = @driver.SqlValue::Null
            }
            {
              row: {
                id: pk,
                version: 1L,
                cols: init_cols,
                kp_multiplicity: None,
              },
              is_born: true,
              deleted: false,
              modified: true,
              null_delta_poisoned: Map([]),
            }
          }
        }

        // Track whether any pair of rules on this row collides (if no collision, each reads s0; if colliding, sequential fold reads cur)
        let mut has_collision_on_row = false
        for i = 0; i < row_apps.length(); i = i + 1 {
          for j = i + 1; j < row_apps.length(); j = j + 1 {
            if ref_rules_collide_on_row(self, row_apps[i], row_apps[j]) {
              has_collision_on_row = true
              break
            }
          }
          if has_collision_on_row {
            break
          }
        }
        let _ = has_collision_on_row

        let mut any_rule_applied = false
        let row_reached_this_layer : Array[(String, String)] = [] // (tr_tag, target_state)

        for app in row_apps {
          if fold_st.deleted {
            continue
          }
          let rule = app.rule
          let st_col_opt = ref_extract_state_col_for_rule(
            self,
            ent,
            rule.from_states,
            rule.valid_from_states,
            rule.body,
          )
          let cur_state_opt : String? = match st_col_opt {
            Some(sc) =>
              match fold_st.row.cols.get(sc) {
                Some(@driver.SqlValue::Text(s)) => Some(s)
                _ => None
              }
            None => None
          }

          // Rule 6 already-reached idempotency check (record occurrence-level `_reached_cause` even when idempotently skipped!)
          match (rule.transition_tag, rule.reached_state) {
            (Some(ttag), Some(rstate)) =>
              if reached_set.contains((ttag, ent, pk, rstate)) &&
                cur_state_opt == Some(rstate) {
                if spec.record_changes() {
                  all_changes.push({
                    layer,
                    entity: ent,
                    row_id: pk,
                    col_name: "_reached_cause",
                    old_val: None,
                    new_val: Some(rstate),
                  })
                }
                continue
              }
            _ => ()
          }

          // `from_states` guard (skip if current state is not in `from_states`)
          match rule.from_states {
            Some(fs) =>
              if !fold_st.is_born || any_rule_applied {
                let mut ok = false
                match cur_state_opt {
                  Some(cs) =>
                    for f in fs {
                      if f == cs {
                        ok = true
                        break
                      }
                    }
                  None => ()
                }
                if !ok {
                  continue
                }
              }
            None => ()
          }

          // Evaluate TransitionStmt: target row is `fold_st.row` (sequential fold), cross-row/EntityCol/CauseCol read `s0`
          let eff_ctx : RefEvalCtx = {
            db: self,
            s0,
            target_ent: Some(ent),
            target_row: Some(fold_st.row),
            cause_ent: rule.cause_ent,
            cause_row: rule.cause_row,
            join_rows: Map([]),
            params: norm_params,
            array_params: input.array_params,
            arg_fields: rule.batch_args,
            caller_id: input.caller_id,
            now_ms: input.now_ms,
            onlyby_param_map: Map([]),
            strict_onlyby_map: false,
          }
          let is_born_arm = fold_st.is_born && !any_rule_applied
          let eff = ref_eval_stmt_on_row(eff_ctx, rule.body, is_born_arm, rule)

          match eff.refused {
            Some(rf) => {
              layer_refusal = Some(ref_better_refusal(layer_refusal, rf))
              continue
            }
            None => ()
          }

          // `valid_from_states` check (Issue #73): enforce ONLY when `!is_born_arm && eff.writes_state`!
          match rule.valid_from_states {
            Some(vfs) =>
              if !is_born_arm && eff.writes_state {
                let mut ok = false
                match cur_state_opt {
                  Some(cs) =>
                    for v in vfs {
                      if v == cs {
                        ok = true
                        break
                      }
                    }
                  None => ()
                }
                if !ok {
                  raise RefOracleError::SafetyViolation(
                    "VALID_FROM_STATES_VIOLATION",
                  )
                }
              }
            None => ()
          }

          if eff.deleted {
            fold_st.deleted = true
            fold_st.modified = true
            any_rule_applied = true
            continue
          }

          // Apply patch operations in order
          if eff.ops.length() > 0 || is_born_arm {
            any_rule_applied = true
          }
          for op in eff.ops {
            let (col, is_add_delta, val) = op
            mark_written_col(ent, pk, col)
            let cty = match self.col_map.get((ent, col)) {
              Some(cd) => cd.value_type
              None =>
                raise RefOracleError::EvalFailure("unknown col \{ent}.\{col}")
            }
            if is_add_delta {
              if val == @driver.SqlValue::Null {
                // Phase 3 R2-B-05: AddDelta(NULL) poisons column to NULL
                fold_st.null_delta_poisoned[col] = true
                fold_st.row.cols[col] = @driver.SqlValue::Null
                fold_st.modified = true
              } else if fold_st.null_delta_poisoned.contains(col) {
                // Already poisoned by AddDelta(NULL) in this layer
                fold_st.row.cols[col] = @driver.SqlValue::Null
                fold_st.modified = true
              } else {
                let cur_v = fold_st.row.cols
                  .get(col)
                  .unwrap_or(@driver.SqlValue::Null)
                let base_v = if cur_v == @driver.SqlValue::Null {
                  match cty {
                    @ontology.ColumnValueType::Decimal(scale~, ..) =>
                      @driver.SqlValue::decimal_from_unscaled(
                        @bigint.BigInt::from_int(0),
                        scale~,
                      )
                    _ => @driver.SqlValue::Int(0L)
                  }
                } else {
                  cur_v
                }
                let summed = ref_coerce_for_col(
                  ref_numeric_add(base_v, val),
                  cty,
                )
                fold_st.row.cols[col] = summed
                fold_st.modified = true
              }
            } else {
              // Set / SetState clears AddDelta(NULL) poison on this column
              fold_st.null_delta_poisoned.remove(col)
              let norm_v = ref_coerce_for_col(val, cty)
              fold_st.row.cols[col] = norm_v
              fold_st.modified = true
            }
          }

          // Record Rule 6 reached state & occurrence-level `_reached_cause` if rule transitioned into reached_state
          match (rule.transition_tag, rule.reached_state, st_col_opt) {
            (Some(ttag), Some(rstate), Some(sc)) =>
              if cur_state_opt != Some(rstate) &&
                fold_st.row.cols.get(sc) == Some(@driver.SqlValue::Text(rstate)) {
                row_reached_this_layer.push((ttag, rstate))
                reached_set[(ttag, ent, pk, rstate)] = true
                if spec.record_changes() {
                  all_changes.push({
                    layer,
                    entity: ent,
                    row_id: pk,
                    col_name: "_reached_cause",
                    old_val: None,
                    new_val: Some(rstate),
                  })
                }
              }
            _ => ()
          }
        }

        if layer_refusal is Some(_) {
          continue
        }

        if !any_rule_applied {
          continue
        }

        // Write back row to `work_tables` and emit `_Change_` audit records
        if fold_st.deleted {
          if existed_in_s0 {
            let orig = s0[ent][pk]
            work_tables[ent].remove(pk)
            mark_changed_pk(ent, pk)
            record_deleted(ent, pk)
            if spec.record_changes() {
              for c in spec.columns() {
                if !ref_col_auditable(c) {
                  continue
                }
                let ov = ref_pg_text_of_val(
                  orig.cols.get(c.name).unwrap_or(@driver.SqlValue::Null),
                  Some(c.value_type),
                )
                if ov is Some(_) {
                  all_changes.push({
                    layer,
                    entity: ent,
                    row_id: pk,
                    col_name: c.name,
                    old_val: ov,
                    new_val: None,
                  })
                }
              }
            }
          }
        } else if fold_st.is_born {
          work_tables[ent][pk] = fold_st.row
          bumped_in_layer[(ent, pk)] = true
          mark_changed_pk(ent, pk)
          ref_inc_map_i64(direct_write_layers, (ent, pk))
          record_created(ent, pk)
          born_in_layer.push((ent, pk))
          // Check state entries on birth
          for sc in self.state_cols.get(ent).unwrap_or([]) {
            match fold_st.row.cols.get(sc) {
              Some(@driver.SqlValue::Text(st)) =>
                entered_states_in_layer.push((ent, pk, st))
              _ => ()
            }
          }
          if spec.record_changes() {
            for c in spec.columns() {
              if !ref_col_auditable(c) {
                continue
              }
              let nv = ref_pg_text_of_val(
                fold_st.row.cols.get(c.name).unwrap_or(@driver.SqlValue::Null),
                Some(c.value_type),
              )
              if nv is Some(_) {
                all_changes.push({
                  layer,
                  entity: ent,
                  row_id: pk,
                  col_name: c.name,
                  old_val: None,
                  new_val: nv,
                })
              }
            }
          }
        } else if fold_st.modified {
          let orig = s0[ent][pk]
          fold_st.row.version = orig.version + 1L
          work_tables[ent][pk] = fold_st.row
          bumped_in_layer[(ent, pk)] = true
          mark_changed_pk(ent, pk)
          ref_inc_map_i64(direct_write_layers, (ent, pk))
          record_touched(ent, pk)
          // Check state entries (old_state != new_state)
          for sc in self.state_cols.get(ent).unwrap_or([]) {
            let old_s = orig.cols.get(sc).unwrap_or(@driver.SqlValue::Null)
            let new_s = fold_st.row.cols
              .get(sc)
              .unwrap_or(@driver.SqlValue::Null)
            if !ref_values_equal(old_s, new_s) {
              match new_s {
                @driver.SqlValue::Text(st) =>
                  entered_states_in_layer.push((ent, pk, st))
                _ => ()
              }
            }
          }
          if spec.record_changes() {
            for c in spec.columns() {
              if !ref_col_auditable(c) {
                continue
              }
              let ov = orig.cols.get(c.name).unwrap_or(@driver.SqlValue::Null)
              let nv = fold_st.row.cols
                .get(c.name)
                .unwrap_or(@driver.SqlValue::Null)
              if !ref_values_equal(ov, nv) {
                all_changes.push({
                  layer,
                  entity: ent,
                  row_id: pk,
                  col_name: c.name,
                  old_val: ref_pg_text_of_val(ov, Some(c.value_type)),
                  new_val: ref_pg_text_of_val(nv, Some(c.value_type)),
                })
              }
            }
          }
        }

        for rr in row_reached_this_layer {
          reached_set[(rr.0, ent, pk, rr.1)] = true
        }
      }
    }

    // Check layer-level refusal (lowest RefRefusalKey wins across all declarations in layer)
    match layer_refusal {
      Some(rf) => raise RefOracleError::Refused(rf.code)
      None => ()
    }

    // Rule 5: Layer-end full derived recomputation in Graph-1 topological order
    let (kp_created, kp_deleted, ivm_touched, ext_ref_layer, ivm_ref_layer) = self.recompute_all_derived(
      s0,
      work_tables,
      bumped_in_layer,
      changed_pks_by_ent,
      written_cols_by_ent_pk,
      host_ivm_refresh_ops,
      lookup_anchor_hits,
      input.now_ms,
    )
    for ent, ids in kp_created {
      for id in ids {
        record_created(ent, id)
        born_in_layer.push((ent, id))
      }
    }
    for ent, ids in ivm_touched {
      for id in ids {
        ivm_mutated[(ent, id)] = true
        record_touched(ent, id)
      }
    }
    for ent, ids in ext_ref_layer {
      for id in ids {
        extremum_refreshed[(ent, id)] = true
        record_touched(ent, id)
      }
    }
    for ent, ids in ivm_ref_layer {
      for id in ids {
        ivm_refreshed[(ent, id)] = true
      }
    }
    for ent, ids in kp_deleted {
      for id in ids {
        record_deleted(ent, id)
      }
    }

    // Rule 6: Layer-end GateDecl checks (ordered by decl_ordinal ASC, name ASC)
    let entered_by_ent_state : Map[(String, String), Array[String]] = Map([])
    for es in entered_states_in_layer {
      let key = (es.0, es.2)
      match entered_by_ent_state.get(key) {
        Some(arr) => arr.push(es.1)
        None => entered_by_ent_state[key] = [es.1]
      }
    }
    for ent in self.entity_order {
      let spec = self.entities[ent]
      let gates : Array[@ontology.GateDecl] = []
      for g in spec.gates() {
        gates.push(g)
      }
      gates.sort_by(fn(a, b) {
        if a.decl_ordinal() != b.decl_ordinal() {
          if a.decl_ordinal() < b.decl_ordinal() {
            -1
          } else {
            1
          }
        } else {
          ref_utf8_c_compare(a.name(), b.name())
        }
      })
      for g in gates {
        match entered_by_ent_state.get((ent, g.entered_state())) {
          Some(pks) => {
            pks.sort_by(ref_utf8_c_compare)
            for pk in pks {
              match work_tables[ent].get(pk) {
                Some(row) => {
                  let gctx : RefEvalCtx = {
                    db: self,
                    s0: work_tables,
                    target_ent: Some(ent),
                    target_row: Some(row),
                    cause_ent: None,
                    cause_row: None,
                    join_rows: Map([]),
                    params: norm_params,
                    array_params: input.array_params,
                    arg_fields: Map([]),
                    caller_id: input.caller_id,
                    now_ms: input.now_ms,
                    onlyby_param_map: Map([]),
                    strict_onlyby_map: false,
                  }
                  if ref_sql_to_tri(gctx.eval_expr(g.predicate())) != TriTrue {
                    raise RefOracleError::Refused(g.refusal_code())
                  }
                }
                None => ()
              }
            }
          }
          None => ()
        }
      }
    }

    // Rule 7: Collect CascadeRuleDecl triggers for Layer L+1
    let next_rules : Array[RefRuleSpec] = []
    for cr in self.cascade_rules {
      if cr.cause_on_born() {
        for b in born_in_layer {
          if b.0 == cr.cause_ent() {
            match work_tables[b.0].get(b.1) {
              Some(crow) =>
                next_rules.push({
                  target_ent: cr.target_ent(),
                  match_spec: cr.match_spec(),
                  body: cr.body(),
                  from_states: cr.from_states(),
                  valid_from_states: cr.valid_from_states(),
                  transition_tag: cr.transition_tag(),
                  reached_state: cr.reached_state(),
                  param_expr: cr.param_expr(),
                  order: cr.order(),
                  binding_ordinal: cr.binding_ordinal(),
                  decl_ordinal: cr.decl_ordinal(),
                  decl_name: cr.name(),
                  on_zero_match_refuse: None,
                  cause_ent: Some(b.0),
                  cause_row: Some(crow.clone()),
                  payload_index: 0,
                  batch_args: Map([]),
                })
              None => ()
            }
          }
        }
      } else {
        for es in entered_states_in_layer {
          if es.0 == cr.cause_ent() && es.2 == cr.cause_state() {
            match work_tables[es.0].get(es.1) {
              Some(crow) =>
                next_rules.push({
                  target_ent: cr.target_ent(),
                  match_spec: cr.match_spec(),
                  body: cr.body(),
                  from_states: cr.from_states(),
                  valid_from_states: cr.valid_from_states(),
                  transition_tag: cr.transition_tag(),
                  reached_state: cr.reached_state(),
                  param_expr: cr.param_expr(),
                  order: cr.order(),
                  binding_ordinal: cr.binding_ordinal(),
                  decl_ordinal: cr.decl_ordinal(),
                  decl_name: cr.name(),
                  on_zero_match_refuse: None,
                  cause_ent: Some(es.0),
                  cause_row: Some(crow.clone()),
                  payload_index: 0,
                  batch_args: Map([]),
                })
              None => ()
            }
          }
        }
      }
    }
    active_rules = next_rules
    layer = layer + 1
  }

  // Rule 8: Transaction-end constraints check
  self.validate_all_constraints(work_tables, input.now_ms)

  // Materialize DispatchOutcome
  let outcome : @engine.DispatchOutcome = match inter.outcome {
    @ontology.OutcomeSpec::Unit => @engine.DispatchOutcome::Unit
    @ontology.OutcomeSpec::CreatedIds(entity~) => {
      let ids : Array[String] = []
      match created_ids_by_ent.get(entity) {
        Some(m) =>
          for id, _ in m {
            if work_tables[entity].contains(id) {
              ids.push(id)
            }
          }
        None => ()
      }
      ids.sort_by(ref_utf8_c_compare)
      @engine.DispatchOutcome::CreatedIds(
        entity~,
        ids=ReadOnlyArray::from_array(ids),
      )
    }
    @ontology.OutcomeSpec::UpdatedVersion(entity~) => {
      let mut max_ver : Int64 = 0L
      match touched_ids_by_ent.get(entity) {
        Some(m) =>
          for id, _ in m {
            match work_tables[entity].get(id) {
              Some(row) => if row.version > max_ver { max_ver = row.version }
              None => ()
            }
          }
        None => ()
      }
      @engine.DispatchOutcome::UpdatedVersion(entity~, version=max_ver)
    }
    @ontology.OutcomeSpec::Projected(entity~, cols~) => {
      let ids : Array[String] = []
      match touched_ids_by_ent.get(entity) {
        Some(m) =>
          for id, _ in m {
            if work_tables[entity].contains(id) {
              ids.push(id)
            }
          }
        None => ()
      }
      ids.sort_by(ref_utf8_c_compare)
      let pctx : RefEvalCtx = {
        db: self,
        s0: work_tables,
        target_ent: None,
        target_row: None,
        cause_ent: None,
        cause_row: None,
        join_rows: Map([]),
        params: norm_params,
        array_params: input.array_params,
        arg_fields: Map([]),
        caller_id: input.caller_id,
        now_ms: input.now_ms,
        onlyby_param_map: Map([]),
        strict_onlyby_map: false,
      }
      let out_rows : Array[ReadOnlyArray[(String, @driver.SqlValue)]] = []
      for id in ids {
        let row = work_tables[entity][id]
        if !pctx.is_row_visible(entity, row) {
          continue
        }
        let pairs : Array[(String, @driver.SqlValue)] = [
          ("id", @driver.SqlValue::Text(id)),
        ]
        for pc in cols {
          pairs.push((pc.col(), self.col_val(row, pc.col())))
        }
        out_rows.push(ReadOnlyArray::from_array(pairs))
      }
      @engine.DispatchOutcome::Projected(
        entity~,
        rows=ReadOnlyArray::from_array(out_rows),
      )
    }
  }

  all_changes.sort_by(ref_change_compare)
  let surviving_touched_by_ent : Map[String, Array[String]] = Map([])
  for ent, m in touched_ids_by_ent {
    let arr : Array[String] = []
    for id, _ in m {
      if work_tables[ent].contains(id) {
        arr.push(id)
      }
    }
    arr.sort_by(ref_utf8_c_compare)
    surviving_touched_by_ent[ent] = arr
  }
  {
    status: RefOutcomeStatus::Ok(outcome),
    changes: all_changes,
    prev_versions,
    direct_write_layers,
    host_ivm_refresh_ops,
    lookup_anchor_hits,
    ivm_mutated,
    extremum_refreshed,
    ivm_refreshed,
    surviving_touched_by_ent,
  }
}

///|
fn ref_col_auditable(c : @ontology.ColumnDecl) -> Bool {
  match c.role {
    @ontology.ColumnRoleKind::Derived => return false
    _ => ()
  }
  match c.sensitivity {
    @ontology.FieldSensitivity::Secret
    | @ontology.FieldSensitivity::SecretPersonal(..) => false
    @ontology.FieldSensitivity::Public
    | @ontology.FieldSensitivity::Personal(..) => true
  }
}

///|
fn RefOracleDb::eval_rule_args(
  self : RefOracleDb,
  s0 : Map[String, Map[String, RefRow]],
  rule : RefRuleSpec,
  params : Map[String, @driver.SqlValue],
  array_params : Map[String, @engine.ArrayParam],
  caller_id : String?,
  now_ms : Int64,
) -> Map[String, @driver.SqlValue] raise RefOracleError {
  let out : Map[String, @driver.SqlValue] = Map([])
  for k, v in rule.batch_args {
    out[k] = v
  }
  match rule.param_expr {
    Some(@ontology.Expr::JsonObject(fields~)) => {
      let ctx : RefEvalCtx = {
        db: self,
        s0,
        target_ent: None,
        target_row: None,
        cause_ent: rule.cause_ent,
        cause_row: rule.cause_row,
        join_rows: Map([]),
        params,
        array_params,
        arg_fields: out,
        caller_id,
        now_ms,
        onlyby_param_map: Map([]),
        strict_onlyby_map: false,
      }
      for f in fields {
        out[f.0] = ctx.eval_expr(f.1)
      }
    }
    Some(other) => {
      let ctx : RefEvalCtx = {
        db: self,
        s0,
        target_ent: None,
        target_row: None,
        cause_ent: rule.cause_ent,
        cause_row: rule.cause_row,
        join_rows: Map([]),
        params,
        array_params,
        arg_fields: out,
        caller_id,
        now_ms,
        onlyby_param_map: Map([]),
        strict_onlyby_map: false,
      }
      let v = ctx.eval_expr(other)
      match v {
        @driver.SqlValue::Text(js) => {
          let parsed = @text.parse_json_strict(js) catch {
            _ =>
              raise RefOracleError::UnsupportedFeature(
                "param_expr produced non-JSON object",
              )
          }
          match parsed {
            @json.Json::Object(m) =>
              for k, jv in m {
                out[k] = ref_json_to_sql(jv)
              }
            _ => ()
          }
        }
        _ => ()
      }
    }
    None => ()
  }
  out
}

///|
fn ref_json_to_sql(jv : @json.Json) -> @driver.SqlValue raise RefOracleError {
  match jv {
    @json.Json::Null => @driver.SqlValue::Null
    @json.Json::True => @driver.SqlValue::Bool(true)
    @json.Json::False => @driver.SqlValue::Bool(false)
    @json.Json::String(s) => @driver.SqlValue::Text(s)
    @json.Json::Number(n, ..) => @driver.SqlValue::Int(n.to_int64())
    _ => raise RefOracleError::UnsupportedFeature("nested json in param_expr")
  }
}

///|
fn ref_collect_onlyby_cols_from_policy_expr(
  pe : @ontology.PolicyExpr,
  out : Array[String],
) -> Unit {
  match pe {
    @ontology.PolicyExpr::OnlyBy(col~) =>
      if !out.contains(col) {
        out.push(col)
      }
    @ontology.PolicyExpr::AllowAll
    | @ontology.PolicyExpr::DenyAll
    | @ontology.PolicyExpr::Predicate(_)
    | @ontology.PolicyExpr::OnlyToExclude
    | @ontology.PolicyExpr::IsLive(..)
    | @ontology.PolicyExpr::IsLiveEntity(..) => ()
    @ontology.PolicyExpr::Has(predicate~, ..) =>
      ref_collect_onlyby_cols_from_policy_expr(predicate, out)
    @ontology.PolicyExpr::And(a, b) | @ontology.PolicyExpr::Or(a, b) => {
      ref_collect_onlyby_cols_from_policy_expr(a, out)
      ref_collect_onlyby_cols_from_policy_expr(b, out)
    }
    @ontology.PolicyExpr::Not(inner) =>
      ref_collect_onlyby_cols_from_policy_expr(inner, out)
  }
}

///|
fn ref_find_filter_bound_param_for_col(
  expr : @ontology.Expr,
  entity : String,
  col : String,
  allowed_params : Map[String, Bool],
) -> String? {
  match expr {
    @ontology.Expr::Binary(@ontology.BinaryOp::And, l, r) =>
      match
        ref_find_filter_bound_param_for_col(l, entity, col, allowed_params) {
        Some(p) => Some(p)
        None =>
          ref_find_filter_bound_param_for_col(r, entity, col, allowed_params)
      }
    @ontology.Expr::Binary(@ontology.BinaryOp::Eq, l, r) =>
      match (l, r) {
        (@ontology.Expr::TargetCol(entity=e, col=c), @ontology.Expr::Param(p))
        | (@ontology.Expr::Param(p), @ontology.Expr::TargetCol(entity=e, col=c)) =>
          if e == entity && c == col && allowed_params.contains(p) {
            Some(p)
          } else {
            None
          }
        _ => None
      }
    _ => None
  }
}

///|
/// Independent read-query evaluator supporting `LEFT JOIN` 3VL, `PolicySpec`, `VisibleOr`,
/// `QueryRelFilter`, `computed_projections`, `group_by` + all 6 `QueryAggOp`, `order_by`, `limit`.
fn RefOracleDb::query(
  self : RefOracleDb,
  query_name : String,
  input~ : @engine.QueryInput = @engine.QueryInput::new(),
) -> Array[Array[(String, @driver.SqlValue)]] raise RefOracleError {
  let q = match self.queries.get(query_name) {
    Some(spec) => spec
    None => raise RefOracleError::EvalFailure("unknown query \{query_name}")
  }
  if q.nearest is Some(_) {
    raise RefOracleError::UnsupportedFeature(
      "QuerySpec.nearest vector search is not supported in reference evaluator",
    )
  }
  if input.cursor is Some(_) {
    raise RefOracleError::UnsupportedFeature(
      "QueryInput.cursor pagination is not yet supported in reference evaluator",
    )
  }

  // Validate required params
  let norm_params : Map[String, @driver.SqlValue] = Map([])
  for k, v in input.params {
    norm_params[k] = v
  }
  let declared_params : Map[String, Bool] = Map([])
  for pd in q.params {
    declared_params[pd.name] = true
    match pd.value_type {
      @ontology.ColumnValueType::TextArray =>
        match input.array_params.get(pd.name) {
          None =>
            if pd.required {
              raise RefOracleError::InvalidParam(
                "missing required query TextArray param \{pd.name}",
              )
            }
          Some(@engine.ArrayParam::TextArray(_)) => ()
          Some(@engine.ArrayParam::IntArray(_)) =>
            raise RefOracleError::InvalidParam(
              "query param \{pd.name} expects TextArray",
            )
        }
      @ontology.ColumnValueType::IntArray =>
        match input.array_params.get(pd.name) {
          None =>
            if pd.required {
              raise RefOracleError::InvalidParam(
                "missing required query IntArray param \{pd.name}",
              )
            }
          Some(@engine.ArrayParam::IntArray(_)) => ()
          Some(@engine.ArrayParam::TextArray(_)) =>
            raise RefOracleError::InvalidParam(
              "query param \{pd.name} expects IntArray",
            )
        }
      _ =>
        match norm_params.get(pd.name) {
          None | Some(@driver.SqlValue::Null) =>
            if pd.required {
              raise RefOracleError::InvalidParam(
                "missing required query param \{pd.name}",
              )
            }
          Some(v) => norm_params[pd.name] = ref_coerce_for_col(v, pd.value_type)
        }
    }
  }

  // Build onlyby_param_map strictly mirroring `src/plan/query_plan.mbt:2010-2100` (`F-06` / `D-06`):
  // Collect PolicyMode::OnlyBy and nested PolicyExpr::OnlyBy columns on root entity, resolve
  // top-level conjunctive `TargetCol == Param` alias bindings from `q.filter`, then fall back
  // to same-name scalar parameter.
  let onlyby_map : Map[String, String] = Map([])
  let mut has_non_onlyby_allow = false
  let onlyby_cols : Array[String] = []
  match self.policies_by_ent.get(q.entity) {
    Some(pols) =>
      for pol in pols {
        let nested_ob : Array[String] = []
        ref_collect_onlyby_cols_from_policy_expr(pol.predicate, nested_ob)
        for nc in nested_ob {
          if !onlyby_cols.contains(nc) {
            onlyby_cols.push(nc)
          }
        }
        match pol.mode {
          @ontology.PolicyMode::Allow =>
            if nested_ob.length() == 0 {
              has_non_onlyby_allow = true
            }
          @ontology.PolicyMode::OnlyBy(col~) =>
            if !onlyby_cols.contains(col) {
              onlyby_cols.push(col)
            }
          @ontology.PolicyMode::CountOnly
          | @ontology.PolicyMode::OnlyToExclude => ()
        }
      }
    None => ()
  }
  if onlyby_cols.length() > 0 {
    let all_scalar_params : Map[String, Bool] = Map([])
    let req_scalar_params : Map[String, Bool] = Map([])
    for pd in q.params {
      let is_arr = match pd.value_type {
        @ontology.ColumnValueType::TextArray
        | @ontology.ColumnValueType::IntArray => true
        _ => false
      }
      if !is_arr {
        all_scalar_params[pd.name] = true
        if pd.required {
          req_scalar_params[pd.name] = true
        }
      }
    }
    let allowed = if has_non_onlyby_allow {
      all_scalar_params
    } else {
      req_scalar_params
    }
    for ob_col in onlyby_cols {
      let filter_param = match q.filter {
        Some(qf) =>
          ref_find_filter_bound_param_for_col(
            qf.expr(),
            q.entity,
            ob_col,
            allowed,
          )
        None => None
      }
      match filter_param {
        Some(pname) => onlyby_map[ob_col] = pname
        None =>
          if !has_non_onlyby_allow {
            if req_scalar_params.contains(ob_col) {
              onlyby_map[ob_col] = ob_col
            }
          } else if all_scalar_params.contains(ob_col) {
            onlyby_map[ob_col] = ob_col
          }
      }
    }
  }
  let _ = declared_params

  let mut all_count_all = q.aggregates.length() > 0
  for agg in q.aggregates {
    match agg.op {
      @ontology.QueryAggOp::CountAll => ()
      _ => {
        all_count_all = false
        break
      }
    }
  }
  let is_count_query = all_count_all &&
    q.projections.length() == 0 &&
    q.join_projections.length() == 0 &&
    q.computed_projections.length() == 0 &&
    q.group_by.length() == 0 &&
    q.nearest is None

  let root_ent = q.entity
  let root_tbl = self.tables[root_ent]
  let root_ids : Array[String] = []
  for id, _ in root_tbl {
    root_ids.push(id)
  }
  root_ids.sort_by(ref_utf8_c_compare)

  // Step 1: Root visibility + LEFT JOIN chain (with joined-entity policy inside ON) + filter + rel_filters + optional_filters
  let matched_rows : Array[(RefRow, Map[String, (String, RefRow?)])] = []
  for rid in root_ids {
    let rrow = root_tbl[rid]
    let base_ctx : RefEvalCtx = {
      db: self,
      s0: self.tables,
      target_ent: Some(root_ent),
      target_row: Some(rrow),
      cause_ent: None,
      cause_row: None,
      join_rows: Map([]),
      params: norm_params,
      array_params: input.array_params,
      arg_fields: Map([]),
      caller_id: input.caller_id,
      now_ms: input.now_ms,
      onlyby_param_map: onlyby_map,
      strict_onlyby_map: true,
    }
    let join_pol_ctx : RefEvalCtx = {
      ..base_ctx,
      onlyby_param_map: Map([]),
      strict_onlyby_map: true,
    }
    if !base_ctx.is_row_visible(root_ent, rrow, is_count_query~) {
      continue
    }

    // Evaluate LEFT JOIN hops sequentially (producing Cartesian fan-out if multi-match, or 1 NULL join row if 0 match)
    let mut join_states : Array[Map[String, (String, RefRow?)]] = [Map([])]
    for hop in q.joins {
      let next_states : Array[Map[String, (String, RefRow?)]] = []
      let tgt_tbl = self.tables[hop.target_entity]
      for st in join_states {
        let from_val : @driver.SqlValue = if hop.from_alias == "t" ||
          hop.from_alias == "" ||
          hop.from_alias == root_ent {
          self.col_val(rrow, hop.from_fk_col)
        } else {
          match st.get(hop.from_alias) {
            Some((_, Some(fr))) => self.col_val(fr, hop.from_fk_col)
            _ => @driver.SqlValue::Null
          }
        }
        let mut matched_any = false
        if from_val != @driver.SqlValue::Null {
          let tid_list : Array[String] = []
          for tid, _ in tgt_tbl {
            tid_list.push(tid)
          }
          tid_list.sort_by(ref_utf8_c_compare)
          for tid in tid_list {
            let trow = tgt_tbl[tid]
            let tv = self.col_val(trow, hop.target_ref_col)
            if tv == @driver.SqlValue::Null || !ref_values_equal(from_val, tv) {
              continue
            }
            // Policy on joined entity lives in LEFT JOIN ON clause (unauthorized joined row becomes NULL)
            // Joined entities do NOT inherit root OnlyBy token bindings (strict_onlyby_map with empty map)
            if !join_pol_ctx.is_row_visible(hop.target_entity, trow) {
              continue
            }
            matched_any = true
            let cloned : Map[String, (String, RefRow?)] = Map([])
            for k, v in st {
              cloned[k] = v
            }
            cloned[hop.join_alias] = (hop.target_entity, Some(trow))
            next_states.push(cloned)
          }
        }
        if !matched_any {
          let cloned : Map[String, (String, RefRow?)] = Map([])
          for k, v in st {
            cloned[k] = v
          }
          cloned[hop.join_alias] = (hop.target_entity, None)
          next_states.push(cloned)
        }
      }
      join_states = next_states
    }

    for jst in join_states {
      let row_ctx : RefEvalCtx = { ..base_ctx, join_rows: jst, }
      // WHERE filter (3VL IS TRUE with D-07.2 / DEF-C31-04 join-path existence witnesses)
      match q.filter {
        Some(qf) =>
          if ref_sql_to_tri(
              row_ctx.eval_expr(
                qf.expr(),
                join_witness=true,
                is_filter_context=true,
              ),
            ) !=
            TriTrue {
            continue
          }
        None => ()
      }
      // optional_filters
      let mut opt_ok = true
      for fk, fv in input.optional_filters {
        let rv = self.col_val(rrow, fk)
        if rv == @driver.SqlValue::Null ||
          fv == @driver.SqlValue::Null ||
          !ref_values_equal(rv, fv) {
          opt_ok = false
          break
        }
      }
      if !opt_ok {
        continue
      }
      // rel_filters
      let mut rel_ok = true
      for rf in q.rel_filters {
        match rf {
          @ontology.QueryRelFilter::RelExists(
            target_entity~,
            target_fk_col~,
            root_ref_col~,
            predicate~,
          ) => {
            let rv = self.col_val(rrow, root_ref_col)
            let mut exists = false
            if rv != @driver.SqlValue::Null {
              for _, trow in self.tables[target_entity] {
                let tv = self.col_val(trow, target_fk_col)
                if tv == @driver.SqlValue::Null || !ref_values_equal(tv, rv) {
                  continue
                }
                if !join_pol_ctx.is_row_visible(target_entity, trow) {
                  continue
                }
                match predicate {
                  Some(pe) => {
                    let pctx : RefEvalCtx = {
                      ..row_ctx,
                      target_ent: Some(target_entity),
                      target_row: Some(trow),
                      onlyby_param_map: Map([]),
                      strict_onlyby_map: true,
                    }
                    if ref_sql_to_tri(pctx.eval_expr(pe)) != TriTrue {
                      continue
                    }
                  }
                  None => ()
                }
                exists = true
                break
              }
            }
            if !exists {
              rel_ok = false
              break
            }
          }
          @ontology.QueryRelFilter::RelCountCmp(
            target_entity~,
            target_fk_col~,
            root_ref_col~,
            predicate~,
            op~,
            rhs~,
          ) => {
            let rv = self.col_val(rrow, root_ref_col)
            let mut cnt : Int64 = 0L
            if rv != @driver.SqlValue::Null {
              for _, trow in self.tables[target_entity] {
                let tv = self.col_val(trow, target_fk_col)
                if tv == @driver.SqlValue::Null || !ref_values_equal(tv, rv) {
                  continue
                }
                if !join_pol_ctx.is_row_visible(target_entity, trow) {
                  continue
                }
                match predicate {
                  Some(pe) => {
                    let pctx : RefEvalCtx = {
                      ..row_ctx,
                      target_ent: Some(target_entity),
                      target_row: Some(trow),
                      onlyby_param_map: Map([]),
                      strict_onlyby_map: true,
                    }
                    if ref_sql_to_tri(pctx.eval_expr(pe)) != TriTrue {
                      continue
                    }
                  }
                  None => ()
                }
                cnt = cnt + 1L
              }
            }
            let rhs_v = row_ctx.eval_expr(rhs)
            let cmp_val = row_ctx.eval_expr(
              @ontology.Expr::Binary(
                op,
                @ontology.Expr::LitInt(cnt),
                @ontology.Expr::LitInt(0L),
              ),
            )
            let _ = cmp_val
            if rhs_v == @driver.SqlValue::Null {
              rel_ok = false
              break
            }
            let c = ref_values_compare(@driver.SqlValue::Int(cnt), rhs_v)
            let pass = match op {
              @ontology.BinaryOp::Eq => c == 0
              @ontology.BinaryOp::Neq => c != 0
              @ontology.BinaryOp::Lt => c < 0
              @ontology.BinaryOp::Lte => c <= 0
              @ontology.BinaryOp::Gt => c > 0
              @ontology.BinaryOp::Gte => c >= 0
              _ =>
                raise RefOracleError::UnsupportedFeature(
                  "RelCountCmp non-comparison op",
                )
            }
            if !pass {
              rel_ok = false
              break
            }
          }
        }
      }
      if !rel_ok {
        continue
      }
      matched_rows.push((rrow, jst))
    }
  }

  // Step 2: GROUP BY / Aggregates mode vs Row Select mode
  let eff_order = if input.optional_order_by.length() > 0 {
    input.optional_order_by
  } else {
    let arr : Array[(String, @ontology.SortDir)] = []
    for o in q.order_by {
      arr.push(o)
    }
    arr
  }

  if q.group_by.length() > 0 || q.aggregates.length() > 0 {
    // Group rows by `q.group_by`
    let groups : Array[(Array[@driver.SqlValue], Array[RefRow])] = []
    for pair in matched_rows {
      let rrow = pair.0
      let gkey : Array[@driver.SqlValue] = []
      for gc in q.group_by {
        gkey.push(self.col_val(rrow, gc))
      }
      let mut found_idx = -1
      for gi = 0; gi < groups.length(); gi = gi + 1 {
        let pk = groups[gi].0
        let mut eq = true
        for k = 0; k < gkey.length(); k = k + 1 {
          if !ref_values_equal(pk[k], gkey[k]) {
            eq = false
            break
          }
        }
        if eq {
          found_idx = gi
          break
        }
      }
      if found_idx >= 0 {
        groups[found_idx].1.push(rrow)
      } else {
        groups.push((gkey, [rrow]))
      }
    }
    // Global aggregate with 0 rows still yields 1 row in SQL when `group_by` is empty!
    if q.group_by.length() == 0 && groups.length() == 0 {
      groups.push(([], []))
    }
    let out_rows : Array[Array[(String, @driver.SqlValue)]] = []
    for g in groups {
      let (gkey, grows) = g
      let cols : Array[(String, @driver.SqlValue)] = []
      for i = 0; i < q.group_by.length(); i = i + 1 {
        cols.push((q.group_by[i], gkey[i]))
      }
      for agg_col in q.aggregates {
        let av = self.eval_query_agg(root_ent, grows, agg_col.op)
        cols.push((agg_col.output_name, av))
      }
      out_rows.push(cols)
    }
    // Sort grouped rows by eff_order (or group_by cols ASC NULLS FIRST as deterministic default)
    let sort_cols : Array[(String, @ontology.SortDir)] = if eff_order.length() >
      0 {
      eff_order
    } else {
      let d : Array[(String, @ontology.SortDir)] = []
      for gc in q.group_by {
        d.push((gc, @ontology.SortDir::AscNullsFirst))
      }
      d
    }
    ref_sort_result_rows(out_rows, sort_cols)
    return ref_apply_offset_limit(
      out_rows,
      input.offset,
      input.limit_override,
      q.limit,
    )
  }

  // Row select mode: sort first using root/projected columns + id ASC tie-break
  let projected_with_sort : Array[
    (Array[(String, @driver.SqlValue)], RefRow, Map[String, @driver.SqlValue]),
  ] = []
  for pair in matched_rows {
    let (rrow, jst) = pair
    let row_ctx : RefEvalCtx = {
      db: self,
      s0: self.tables,
      target_ent: Some(root_ent),
      target_row: Some(rrow),
      cause_ent: None,
      cause_row: None,
      join_rows: jst,
      params: norm_params,
      array_params: input.array_params,
      arg_fields: Map([]),
      caller_id: input.caller_id,
      now_ms: input.now_ms,
      onlyby_param_map: onlyby_map,
      strict_onlyby_map: true,
    }
    let out : Array[(String, @driver.SqlValue)] = []
    let val_map : Map[String, @driver.SqlValue] = Map([])
    let seen_out : Map[String, Bool] = Map([])
    let mut has_id = false
    for pc in q.projections {
      if pc.col() == "id" {
        has_id = true
        break
      }
    }
    if !has_id {
      let id_v = @driver.SqlValue::Text(rrow.id)
      out.push(("id", id_v))
      val_map["id"] = id_v
      seen_out["id"] = true
    }
    for pc in q.projections {
      let cname = pc.col()
      if !seen_out.contains(cname) {
        seen_out[cname] = true
        let v = self.col_val(rrow, cname)
        out.push((cname, v))
        val_map[cname] = v
      }
    }
    for jp in q.join_projections {
      let (alias_name, jcol, out_name) = jp
      if !seen_out.contains(out_name) {
        seen_out[out_name] = true
        let v = match jst.get(alias_name) {
          Some((_, Some(jr))) => self.col_val(jr, jcol)
          _ => @driver.SqlValue::Null
        }
        out.push((out_name, v))
        val_map[out_name] = v
      }
    }
    for cp in q.computed_projections {
      let (out_name, cexpr) = cp
      if !seen_out.contains(out_name) {
        seen_out[out_name] = true
        let v = row_ctx.eval_expr(
          cexpr,
          join_witness=true,
          is_filter_context=false,
        )
        out.push((out_name, v))
        val_map[out_name] = v
      }
    }
    projected_with_sort.push((out, rrow, val_map))
  }

  // Insertion sort with exact SQL NULLS FIRST / NULLS LAST and id COLLATE "C" ASC tie-breaker
  for i = 1; i < projected_with_sort.length(); i = i + 1 {
    let key = projected_with_sort[i]
    let mut j = i - 1
    while j >= 0 &&
          self.compare_projected_rows(projected_with_sort[j], key, eff_order) >
          0 {
      projected_with_sort[j + 1] = projected_with_sort[j]
      j = j - 1
    }
    projected_with_sort[j + 1] = key
  }

  let out_rows : Array[Array[(String, @driver.SqlValue)]] = []
  for item in projected_with_sort {
    out_rows.push(item.0)
  }
  ref_apply_offset_limit(out_rows, input.offset, input.limit_override, q.limit)
}

///|
fn ref_collect_visible_or_refs(
  expr : @ontology.Expr,
  out_cols : Array[@ontology.ColRef],
  out_joins : Array[(String, String)],
) -> Unit {
  match expr {
    @ontology.Expr::LitInt(_)
    | @ontology.Expr::LitDecimal(..)
    | @ontology.Expr::LitString(_)
    | @ontology.Expr::LitBool(_)
    | @ontology.Expr::LitNull
    | @ontology.Expr::Param(_)
    | @ontology.Expr::ArgField(_)
    | @ontology.Expr::TargetPk
    | @ontology.Expr::TargetVersion
    | @ontology.Expr::CausePk
    | @ontology.Expr::CallerId
    | @ontology.Expr::NowMs => ()
    @ontology.Expr::TargetCol(entity~, col~)
    | @ontology.Expr::CauseCol(entity~, col~) =>
      out_cols.push(@ontology.ColRef::new(entity, col))
    @ontology.Expr::JoinCol(join_alias~, col~) =>
      out_joins.push((join_alias, col))
    @ontology.Expr::EntityCol(entity~, row_id_expr~, col~) => {
      out_cols.push(@ontology.ColRef::new(entity, col))
      ref_collect_visible_or_refs(row_id_expr, out_cols, out_joins)
    }
    @ontology.Expr::Unary(_, inner) =>
      ref_collect_visible_or_refs(inner, out_cols, out_joins)
    @ontology.Expr::Binary(_, lhs, rhs) => {
      ref_collect_visible_or_refs(lhs, out_cols, out_joins)
      ref_collect_visible_or_refs(rhs, out_cols, out_joins)
    }
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) => {
      ref_collect_visible_or_refs(cond, out_cols, out_joins)
      ref_collect_visible_or_refs(then_expr, out_cols, out_joins)
      ref_collect_visible_or_refs(else_expr, out_cols, out_joins)
    }
    @ontology.Expr::VisibleOr(col_expr~, fallback~) => {
      ref_collect_visible_or_refs(col_expr, out_cols, out_joins)
      ref_collect_visible_or_refs(fallback, out_cols, out_joins)
    }
    @ontology.Expr::RoundDiv(lhs~, rhs~, ..) => {
      ref_collect_visible_or_refs(lhs, out_cols, out_joins)
      ref_collect_visible_or_refs(rhs, out_cols, out_joins)
    }
    @ontology.Expr::JsonObject(fields~) =>
      for kv in fields {
        ref_collect_visible_or_refs(kv.1, out_cols, out_joins)
      }
    @ontology.Expr::InParam(expr~, ..)
    | @ontology.Expr::NotInParam(expr~, ..) =>
      ref_collect_visible_or_refs(expr, out_cols, out_joins)
    @ontology.Expr::StartsWith(expr~, prefix~) => {
      ref_collect_visible_or_refs(expr, out_cols, out_joins)
      ref_collect_visible_or_refs(prefix, out_cols, out_joins)
    }
  }
}

///|
fn RefOracleDb::compare_projected_rows(
  self : RefOracleDb,
  a : (Array[(String, @driver.SqlValue)], RefRow, Map[String, @driver.SqlValue]),
  b : (Array[(String, @driver.SqlValue)], RefRow, Map[String, @driver.SqlValue]),
  order_by : Array[(String, @ontology.SortDir)],
) -> Int32 raise RefOracleError {
  for ob in order_by {
    let (col, dir) = ob
    let va = match a.2.get(col) {
      Some(v) => v
      None => self.col_val(a.1, col)
    }
    let vb = match b.2.get(col) {
      Some(v) => v
      None => self.col_val(b.1, col)
    }
    let c = ref_compare_nullable_with_dir(va, vb, dir)
    if c != 0 {
      return c
    }
  }
  ref_utf8_c_compare(a.1.id, b.1.id)
}

///|
fn ref_compare_nullable_with_dir(
  va : @driver.SqlValue,
  vb : @driver.SqlValue,
  dir : @ontology.SortDir,
) -> Int32 raise RefOracleError {
  match dir {
    @ontology.SortDir::AscNullsFirst =>
      match (va, vb) {
        (@driver.SqlValue::Null, @driver.SqlValue::Null) => 0
        (@driver.SqlValue::Null, _) => -1
        (_, @driver.SqlValue::Null) => 1
        _ => ref_values_compare(va, vb)
      }
    @ontology.SortDir::DescNullsLast =>
      match (va, vb) {
        (@driver.SqlValue::Null, @driver.SqlValue::Null) => 0
        (@driver.SqlValue::Null, _) => 1
        (_, @driver.SqlValue::Null) => -1
        _ => -ref_values_compare(va, vb)
      }
  }
}

///|
fn ref_sort_result_rows(
  rows : Array[Array[(String, @driver.SqlValue)]],
  order_by : Array[(String, @ontology.SortDir)],
) -> Unit raise RefOracleError {
  fn lookup(
    r : Array[(String, @driver.SqlValue)],
    col : String,
  ) -> @driver.SqlValue {
    for p in r {
      if p.0 == col {
        return p.1
      }
    }
    @driver.SqlValue::Null
  }

  for i = 1; i < rows.length(); i = i + 1 {
    let key = rows[i]
    let mut j = i - 1
    while j >= 0 {
      let mut cmp : Int32 = 0
      for ob in order_by {
        cmp = ref_compare_nullable_with_dir(
          lookup(rows[j], ob.0),
          lookup(key, ob.0),
          ob.1,
        )
        if cmp != 0 {
          break
        }
      }
      if cmp > 0 {
        rows[j + 1] = rows[j]
        j = j - 1
      } else {
        break
      }
    }
    rows[j + 1] = key
  }
}

///|
fn ref_apply_offset_limit(
  rows : Array[Array[(String, @driver.SqlValue)]],
  offset : Int32?,
  limit_override : Int32?,
  spec_limit : Int32?,
) -> Array[Array[(String, @driver.SqlValue)]] {
  let off = match offset {
    Some(o) => if o > 0 { o } else { 0 }
    None => 0
  }
  let lim_opt = match limit_override {
    Some(l) => Some(l)
    None => spec_limit
  }
  let out : Array[Array[(String, @driver.SqlValue)]] = []
  for i = off; i < rows.length(); i = i + 1 {
    match lim_opt {
      Some(lim) => if out.length() >= lim { break }
      None => ()
    }
    out.push(rows[i])
  }
  out
}

///|
fn RefOracleDb::eval_query_agg(
  self : RefOracleDb,
  ent : String,
  rows : Array[RefRow],
  op : @ontology.QueryAggOp,
) -> @driver.SqlValue raise RefOracleError {
  match op {
    @ontology.QueryAggOp::CountAll =>
      @driver.SqlValue::Int(rows.length().to_int64())
    @ontology.QueryAggOp::CountCol(col~) => {
      let mut cnt : Int64 = 0L
      for r in rows {
        if self.col_val(r, col) != @driver.SqlValue::Null {
          cnt = cnt + 1L
        }
      }
      @driver.SqlValue::Int(cnt)
    }
    @ontology.QueryAggOp::Sum(col~, out_scale~, ..) => {
      let col_ty = self.col_map.get((ent, col)).map(fn(c) { c.value_type })
      let is_dec = match col_ty {
        Some(@ontology.ColumnValueType::Decimal(..)) => true
        _ => out_scale is Some(_)
      }
      let mut any_non_null = false
      if is_dec {
        let mut acc = @bigint.BigInt::from_int(0)
        let mut acc_s : Int32 = match out_scale {
          Some(s) => s
          None =>
            match col_ty {
              Some(@ontology.ColumnValueType::Decimal(scale~, ..)) => scale
              _ => 0
            }
        }
        for r in rows {
          let v = self.col_val(r, col)
          if v != @driver.SqlValue::Null {
            any_non_null = true
            let (u, s) = ref_as_numeric_decimal(v)
            if s > acc_s {
              acc = acc * ref_pow10(s - acc_s) + u
              acc_s = s
            } else {
              acc = acc + u * ref_pow10(acc_s - s)
            }
          }
        }
        if !any_non_null {
          @driver.SqlValue::Null
        } else {
          @driver.SqlValue::decimal_from_unscaled(acc, scale=acc_s)
        }
      } else {
        let mut acc : Int64 = 0L
        for r in rows {
          let v = self.col_val(r, col)
          match v {
            @driver.SqlValue::Int(n) => {
              any_non_null = true
              acc = acc + n
            }
            @driver.SqlValue::Null => ()
            _ =>
              raise RefOracleError::EvalFailure("QueryAggOp::Sum non-int value")
          }
        }
        if !any_non_null {
          @driver.SqlValue::Null
        } else {
          @driver.SqlValue::Int(acc)
        }
      }
    }
    @ontology.QueryAggOp::Min(col~) => {
      let mut best = @driver.SqlValue::Null
      for r in rows {
        let v = self.col_val(r, col)
        if v == @driver.SqlValue::Null {
          continue
        }
        if best == @driver.SqlValue::Null || ref_values_compare(v, best) < 0 {
          best = v
        }
      }
      best
    }
    @ontology.QueryAggOp::Max(col~) => {
      let mut best = @driver.SqlValue::Null
      for r in rows {
        let v = self.col_val(r, col)
        if v == @driver.SqlValue::Null {
          continue
        }
        if best == @driver.SqlValue::Null || ref_values_compare(v, best) > 0 {
          best = v
        }
      }
      best
    }
    @ontology.QueryAggOp::Avg(col~, rounding~, out_scale~, ..) => {
      let mut acc = @bigint.BigInt::from_int(0)
      let mut acc_s : Int32 = 0
      let mut cnt : Int64 = 0L
      for r in rows {
        let v = self.col_val(r, col)
        if v != @driver.SqlValue::Null {
          let (u, s) = ref_as_numeric_decimal(v)
          if cnt == 0L {
            acc = u
            acc_s = s
          } else if s > acc_s {
            acc = acc * ref_pow10(s - acc_s) + u
            acc_s = s
          } else {
            acc = acc + u * ref_pow10(acc_s - s)
          }
          cnt = cnt + 1L
        }
      }
      if cnt == 0L {
        @driver.SqlValue::Null
      } else {
        let q = ref_round_div_bigint(
          acc,
          acc_s,
          @bigint.BigInt::from_int64(cnt),
          0,
          out_scale,
          rounding,
        )
        @driver.SqlValue::decimal_from_unscaled(q, scale=out_scale)
      }
    }
  }
}

///|
/// ============================================================================
/// Four-Way Equality Differential Referee (`D-05`, Contract 2)
/// ============================================================================
/// Captures actual Engine observations so both real PG runs and fault-injection
/// qualification tests pass through the exact same comparison code path.
priv struct ObservedStepSnapshot {
  status : RefOutcomeStatus
  tables : Map[String, Map[String, RefRow]]
  changes : Array[RefChangeRecord]
  query_results : Array[(String, Array[Array[(String, @driver.SqlValue)]])]
}

///|
fn ref_engine_err_to_status(
  err : @engine.EngineError,
) -> RefOutcomeStatus raise RefOracleError {
  match err {
    @engine.EngineError::Refused(code~) => RefOutcomeStatus::Refused(code)
    @engine.EngineError::ConstraintRefused(..) =>
      RefOutcomeStatus::ConstraintRefused
    @engine.EngineError::SafetyViolation(kind~, ..) =>
      RefOutcomeStatus::SafetyViolation(kind)
    @engine.EngineError::InvalidParam(..) => RefOutcomeStatus::InvalidParam
    other =>
      raise RefOracleError::EvalFailure(
        "unexpected non-semantic EngineError: \{other}",
      )
  }
}

///|
fn ref_sql_row_to_ref_row(
  spec : @ontology.EntitySpec,
  row : @driver.SqlRow,
  is_kp : Bool,
) -> RefRow {
  let id = match row.get("id") {
    Some(@driver.SqlValue::Text(s)) => s
    _ => ""
  }
  let version = match row.get("_version") {
    Some(@driver.SqlValue::Int(v)) => v
    _ => 0L
  }
  let cols : Map[String, @driver.SqlValue] = Map([])
  for c in spec.columns() {
    cols[c.name] = row.get(c.name).unwrap_or(@driver.SqlValue::Null)
  }
  let kp_mult = if is_kp {
    match row.get("_kp_multiplicity") {
      Some(@driver.SqlValue::Int(m)) => Some(m)
      _ => None
    }
  } else {
    None
  }
  { id, version, cols, kp_multiplicity: kp_mult, }
}

///|
fn ref_sql_rows_to_changes(
  rows : Array[@driver.SqlRow],
) -> Array[RefChangeRecord] {
  let out : Array[RefChangeRecord] = []
  for r in rows {
    let layer = match r.get("layer") {
      Some(@driver.SqlValue::Int(n)) => n.to_int()
      _ => 0
    }
    let entity = match r.get("entity") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let row_id = match r.get("row_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let col_name = match r.get("col_name") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let old_val = match r.get("old_val") {
      Some(@driver.SqlValue::Text(s)) => Some(s)
      _ => None
    }
    let new_val = match r.get("new_val") {
      Some(@driver.SqlValue::Text(s)) => Some(s)
      _ => None
    }
    out.push({ layer, entity, row_id, col_name, old_val, new_val, })
  }
  out.sort_by(ref_change_compare)
  out
}

///|
fn ref_outcome_equal(
  a : @engine.DispatchOutcome,
  b : @engine.DispatchOutcome,
) -> Bool {
  match (a, b) {
    (@engine.DispatchOutcome::Unit, @engine.DispatchOutcome::Unit) => true
    (
      @engine.DispatchOutcome::CreatedIds(entity=ea, ids=ia),
      @engine.DispatchOutcome::CreatedIds(entity=eb, ids=ib),
    ) => {
      if ea != eb || ia.length() != ib.length() {
        return false
      }
      for i = 0; i < ia.length(); i = i + 1 {
        if ia[i] != ib[i] {
          return false
        }
      }
      true
    }
    (
      @engine.DispatchOutcome::UpdatedVersion(entity=ea, version=va),
      @engine.DispatchOutcome::UpdatedVersion(entity=eb, version=vb),
    ) => ea == eb && va == vb
    (
      @engine.DispatchOutcome::Projected(entity=ea, rows=ra),
      @engine.DispatchOutcome::Projected(entity=eb, rows=rb),
    ) => {
      if ea != eb || ra.length() != rb.length() {
        return false
      }
      for i = 0; i < ra.length(); i = i + 1 {
        if ra[i].length() != rb[i].length() {
          return false
        }
        for j = 0; j < ra[i].length(); j = j + 1 {
          if ra[i][j].0 != rb[i][j].0 ||
            !ref_values_equal(ra[i][j].1, rb[i][j].1) {
            return false
          }
        }
      }
      true
    }
    _ => false
  }
}

///|
/// Compares all 4 referee items and returns `Ok(())` or `Err(detailed_diagnostic)`
/// containing exact `seed`, `step`, category tag, and expected vs actual mismatch.
fn ref_compare_four_way(
  seed : Int32,
  step : Int32,
  oracle : RefOracleDb,
  expected_dispatch : RefDispatchResult,
  expected_queries : Array[(String, Array[Array[(String, @driver.SqlValue)]])],
  actual : ObservedStepSnapshot,
) -> Result[Unit, String] {
  let prefix = "[seed=\{seed} step=\{step}]"

  // Item 1 & Item 2: Ok vs Refused(code) AND all 4 DispatchOutcome variants
  match (expected_dispatch.status, actual.status) {
    (RefOutcomeStatus::Ok(exp_out), RefOutcomeStatus::Ok(act_out)) =>
      match (exp_out, act_out) {
        (
          @engine.DispatchOutcome::UpdatedVersion(entity=ea, version=ev),
          @engine.DispatchOutcome::UpdatedVersion(entity=eb, version=av),
        ) => {
          if ea != eb {
            return Err(
              "\{prefix} [DISPATCH_OUTCOME] UpdatedVersion entity mismatch: expected=\{ea} actual=\{eb}",
            )
          }
          // Compute exact expected UpdatedVersion against actual surviving touched rows' DB `_version`
          let touched = expected_dispatch.surviving_touched_by_ent
            .get(ea)
            .unwrap_or([])
          if touched.length() == 0 {
            if av != 0L {
              return Err(
                "\{prefix} [DISPATCH_OUTCOME] UpdatedVersion(\{ea}) expected 0L (no surviving touched rows), actual=\{av}",
              )
            }
          } else {
            let mut has_ivm_multi = false
            let mut max_actual_touched_ver : Int64 = 0L
            let act_tbl = actual.tables.get(ea).unwrap_or(Map([]))
            for tid in touched {
              if expected_dispatch.ivm_refreshed.contains((ea, tid)) {
                has_ivm_multi = true
              }
              match act_tbl.get(tid) {
                Some(r) =>
                  if r.version > max_actual_touched_ver {
                    max_actual_touched_ver = r.version
                  }
                None => ()
              }
            }
            if has_ivm_multi {
              if av != max_actual_touched_ver || av <= 0L {
                return Err(
                  "\{prefix} [DISPATCH_OUTCOME] UpdatedVersion(\{ea}) mismatch against surviving touched DB max _version: expected=\{max_actual_touched_ver} actual=\{av}",
                )
              }
            } else if av != ev {
              return Err(
                "\{prefix} [DISPATCH_OUTCOME] UpdatedVersion(\{ea}) mismatch: expected=\{ev} actual=\{av}",
              )
            }
          }
        }
        _ =>
          if !ref_outcome_equal(exp_out, act_out) {
            return Err(
              "\{prefix} [DISPATCH_OUTCOME] mismatch: expected=\{ref_outcome_debug(exp_out)} actual=\{ref_outcome_debug(act_out)}",
            )
          }
      }
    (RefOutcomeStatus::Refused(ec), RefOutcomeStatus::Refused(ac)) =>
      if ec != ac {
        return Err(
          "\{prefix} [OUTCOME_STATUS] Refused code mismatch: expected=\{ec} actual=\{ac}",
        )
      }
    (RefOutcomeStatus::ConstraintRefused, RefOutcomeStatus::ConstraintRefused) =>
      ()
    (
      RefOutcomeStatus::SafetyViolation(ek),
      RefOutcomeStatus::SafetyViolation(ak),
    ) =>
      if ek != ak {
        return Err(
          "\{prefix} [OUTCOME_STATUS] SafetyViolation kind mismatch: expected=\{ek} actual=\{ak}",
        )
      }
    (RefOutcomeStatus::InvalidParam, RefOutcomeStatus::InvalidParam) => ()
    (exp_s, act_s) =>
      return Err(
        "\{prefix} [OUTCOME_STATUS] mismatch: expected=\{ref_status_debug(exp_s)} actual=\{ref_status_debug(act_s)}",
      )
  }

  // Item 3a: All business tables, columns, `_version`, and `_kp_multiplicity`
  for ent in oracle.entity_order {
    let spec = oracle.entities[ent]
    let exp_tbl = oracle.tables[ent]
    let act_tbl = match actual.tables.get(ent) {
      Some(t) => t
      None =>
        return Err(
          "\{prefix} [TABLE_ROWS_AND_VERSION] missing actual table \{ent}",
        )
    }
    if exp_tbl.length() != act_tbl.length() {
      return Err(
        "\{prefix} [TABLE_ROWS_AND_VERSION] \{ent} row count mismatch: expected=\{exp_tbl.length()} actual=\{act_tbl.length()}",
      )
    }
    let pks : Array[String] = []
    for pk, _ in exp_tbl {
      pks.push(pk)
    }
    pks.sort_by(ref_utf8_c_compare)
    for pk in pks {
      let er = exp_tbl[pk]
      let ar = match act_tbl.get(pk) {
        Some(r) => r
        None =>
          return Err(
            "\{prefix} [TABLE_ROWS_AND_VERSION] \{ent} missing row id=\{pk}",
          )
      }
      let key = (ent, pk)
      let is_ivm_ref = expected_dispatch.ivm_refreshed.contains(key)
      let is_ivm_mut = expected_dispatch.ivm_mutated.contains(key)
      let is_ext_ref = expected_dispatch.extremum_refreshed.contains(key)
      let dir_layers = expected_dispatch.direct_write_layers
        .get(key)
        .unwrap_or(0L)
      let ivm_ops = expected_dispatch.host_ivm_refresh_ops
        .get(key)
        .unwrap_or(0L)
      let anchor_hits = expected_dispatch.lookup_anchor_hits
        .get(key)
        .unwrap_or(0L)
      if is_ivm_ref {
        match expected_dispatch.prev_versions.get(key) {
          None => {
            let min_born = if dir_layers > 1L { dir_layers } else { 1L }
            let upper = min_born + ivm_ops + anchor_hits
            if ar.version < min_born || ar.version > upper {
              return Err(
                "\{prefix} [TABLE_ROWS_AND_VERSION] \{ent}(\{pk})._version born IVM row out of bounds [\{min_born}, \{upper}], actual=\{ar.version}",
              )
            }
          }
          Some(pv) => {
            let upper = pv + dir_layers + ivm_ops + anchor_hits
            let must_strictly_increase = is_ivm_mut ||
              dir_layers > 0L ||
              is_ext_ref
            if must_strictly_increase {
              let min_inc = if dir_layers > 1L { dir_layers } else { 1L }
              let lower = pv + min_inc
              if ar.version < lower || ar.version > upper {
                return Err(
                  "\{prefix} [TABLE_ROWS_AND_VERSION] \{ent}(\{pk})._version out of bounds [\{lower}, \{upper}] on IVM/direct mutation (dir_layers=\{dir_layers}): actual=\{ar.version}",
                )
              }
            } else if ar.version < pv || ar.version > upper {
              return Err(
                "\{prefix} [TABLE_ROWS_AND_VERSION] \{ent}(\{pk})._version out of bounds [\{pv}, \{upper}] on lock-anchor/no-op refresh: actual=\{ar.version}",
              )
            }
          }
        }
      } else if er.version != ar.version {
        return Err(
          "\{prefix} [TABLE_ROWS_AND_VERSION] \{ent}(\{pk})._version mismatch: expected=\{er.version} actual=\{ar.version}",
        )
      }
      if er.kp_multiplicity != ar.kp_multiplicity {
        return Err(
          "\{prefix} [TABLE_ROWS_AND_VERSION] \{ent}(\{pk})._kp_multiplicity mismatch: expected=\{ref_opt_i64_debug(er.kp_multiplicity)} actual=\{ref_opt_i64_debug(ar.kp_multiplicity)}",
        )
      }
      for c in spec.columns() {
        let ev = er.cols.get(c.name).unwrap_or(@driver.SqlValue::Null)
        let av = ar.cols.get(c.name).unwrap_or(@driver.SqlValue::Null)
        if !ref_values_equal(ev, av) {
          return Err(
            "\{prefix} [TABLE_ROWS_AND_VERSION] \{ent}(\{pk}).\{c.name} mismatch: expected=\{ref_val_debug(ev)} actual=\{ref_val_debug(av)}",
          )
        }
      }
    }
  }

  // Item 3b: `_Change_` audit set (for committed Ok steps; refused steps have 0 changes)
  let exp_changes = expected_dispatch.changes
  let act_changes = actual.changes
  if exp_changes.length() != act_changes.length() {
    return Err(
      "\{prefix} [CHANGE_AUDIT] count mismatch: expected=\{exp_changes.length()} actual=\{act_changes.length()} expected=\{ref_changes_debug(exp_changes)} actual=\{ref_changes_debug(act_changes)}",
    )
  }
  for i = 0; i < exp_changes.length(); i = i + 1 {
    if exp_changes[i] != act_changes[i] {
      return Err(
        "\{prefix} [CHANGE_AUDIT] entry #\{i} mismatch: expected=\{ref_change_debug(exp_changes[i])} actual=\{ref_change_debug(act_changes[i])}",
      )
    }
  }

  // Item 4: Read queries `QuerySpec` (including LEFT JOIN 3VL & PolicySpec)
  if expected_queries.length() != actual.query_results.length() {
    return Err(
      "\{prefix} [READ_QUERY] query count mismatch: expected=\{expected_queries.length()} actual=\{actual.query_results.length()}",
    )
  }
  for qi = 0; qi < expected_queries.length(); qi = qi + 1 {
    let (qname, exp_qrows) = expected_queries[qi]
    let (aqname, act_qrows) = actual.query_results[qi]
    if qname != aqname {
      return Err(
        "\{prefix} [READ_QUERY] query name mismatch: expected=\{qname} actual=\{aqname}",
      )
    }
    if exp_qrows.length() != act_qrows.length() {
      return Err(
        "\{prefix} [READ_QUERY] \{qname} row count mismatch: expected=\{exp_qrows.length()} actual=\{act_qrows.length()}",
      )
    }
    for ri = 0; ri < exp_qrows.length(); ri = ri + 1 {
      let erow = exp_qrows[ri]
      let arow = act_qrows[ri]
      if erow.length() != arow.length() {
        return Err(
          "\{prefix} [READ_QUERY] \{qname} row #\{ri} col count mismatch: expected=\{erow.length()} actual=\{arow.length()}",
        )
      }
      for ci = 0; ci < erow.length(); ci = ci + 1 {
        if erow[ci].0 != arow[ci].0 || !ref_values_equal(erow[ci].1, arow[ci].1) {
          return Err(
            "\{prefix} [READ_QUERY] \{qname} row #\{ri} col \{erow[ci].0} mismatch: expected=\{ref_val_debug(erow[ci].1)} actual=(\{arow[ci].0}, \{ref_val_debug(arow[ci].1)})",
          )
        }
      }
    }
  }
  Ok(())
}

///|
/// Executes one step against BOTH the live PG `Engine` and the independent `RefOracleDb`,
/// reads all business tables, `_Change_`, and all specified read queries, and runs the 4-way referee.
async fn ref_run_and_verify_step(
  seed : Int32,
  step : Int32,
  eng : @engine.Engine,
  oracle : RefOracleDb,
  interaction_name : String,
  input : @engine.DispatchInput,
  queries_to_check : Array[(String, @engine.QueryInput)],
) -> Unit {
  let exp_dispatch = oracle.dispatch(interaction_name, input~) catch {
    err =>
      fail(
        "[seed=\{seed} step=\{step}] oracle error: \{ref_oracle_err_str(err)}",
      )
  }
  let mut actual_tx_id : Int64? = None
  let act_status : RefOutcomeStatus = try {
    let res = eng.dispatch(interaction_name, input~)
    actual_tx_id = Some(res.tx_id)
    RefOutcomeStatus::Ok(res.outcome)
  } catch {
    err =>
      ref_engine_err_to_status(err) catch {
        e2 =>
          fail(
            "[seed=\{seed} step=\{step}] engine error classify: \{ref_oracle_err_str(e2)}",
          )
      }
  }

  let act_tables : Map[String, Map[String, RefRow]] = Map([])
  for ent in oracle.entity_order {
    let spec = oracle.entities[ent]
    let is_kp = oracle.kp_entities.contains(ent)
    let raw_rows = eng.read_table(ent)
    let m : Map[String, RefRow] = Map([])
    for r in raw_rows {
      let rr = ref_sql_row_to_ref_row(spec, r, is_kp)
      m[rr.id] = rr
    }
    act_tables[ent] = m
  }

  let act_changes : Array[RefChangeRecord] = match actual_tx_id {
    Some(tx_id) => ref_sql_rows_to_changes(eng.read_changes(tx_id))
    None => []
  }

  let exp_queries : Array[(String, Array[Array[(String, @driver.SqlValue)]])] = []
  let act_queries : Array[(String, Array[Array[(String, @driver.SqlValue)]])] = []
  for qc in queries_to_check {
    let (qname, qin) = qc
    let eq_rows = oracle.query(qname, input=qin) catch {
      err =>
        fail(
          "[seed=\{seed} step=\{step}] oracle query \{qname} error: \{ref_oracle_err_str(err)}",
        )
    }
    exp_queries.push((qname, eq_rows))
    let aq = eng.query(qname, input=qin)
    let aq_rows : Array[Array[(String, @driver.SqlValue)]] = []
    for r in aq.rows {
      let row_arr : Array[(String, @driver.SqlValue)] = []
      for p in r {
        row_arr.push(p)
      }
      aq_rows.push(row_arr)
    }
    act_queries.push((qname, aq_rows))
  }

  let observed : ObservedStepSnapshot = {
    status: act_status,
    tables: act_tables,
    changes: act_changes,
    query_results: act_queries,
  }
  match
    ref_compare_four_way(
      seed, step, oracle, exp_dispatch, exp_queries, observed,
    ) {
    Ok(_) =>
      // Sync oracle's committed `_version` for IVM-refreshed rows so subsequent steps check exact deltas
      for key, _ in exp_dispatch.ivm_refreshed {
        match (oracle.tables.get(key.0), observed.tables.get(key.0)) {
          (Some(ot), Some(at)) =>
            match (ot.get(key.1), at.get(key.1)) {
              (Some(orow), Some(arow)) => orow.version = arow.version
              _ => ()
            }
          _ => ()
        }
      }
    Err(msg) => fail(msg)
  }
}
