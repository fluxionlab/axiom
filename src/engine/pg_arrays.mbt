///|
fn pg_escape_array_elem(s : String) -> String {
  let buf = StringBuilder()
  buf.write_char('"')
  for ch in s {
    if ch == '"' || ch == '\\' {
      buf.write_char('\\')
    }
    buf.write_char(ch)
  }
  buf.write_char('"')
  buf.to_string()
}

///|
fn encode_pg_text_array(vals : Array[String]) -> String {
  let buf = StringBuilder()
  buf.write_char('{')
  for i = 0; i < vals.length(); i = i + 1 {
    if i > 0 {
      buf.write_char(',')
    }
    buf.write_string(pg_escape_array_elem(vals[i]))
  }
  buf.write_char('}')
  buf.to_string()
}

///|
fn encode_pg_text_ro_array(vals : ReadOnlyArray[String]) -> String {
  let buf = StringBuilder()
  buf.write_char('{')
  for i = 0; i < vals.length(); i = i + 1 {
    if i > 0 {
      buf.write_char(',')
    }
    buf.write_string(pg_escape_array_elem(vals[i]))
  }
  buf.write_char('}')
  buf.to_string()
}

///|
/// Strict decoder for PG text array literals produced by `encode_pg_text_array` (`{}` or
/// `{"elem1","elem2",...}` with `\"` / `\\` escapes). Returns `None` on any malformed token
/// so mechanical lock-footprint verification fails closed.
fn decode_pg_text_array(raw : String) -> Array[String]? {
  let n = raw.length()
  if n < 2 || raw.code_unit_at(0) != '{' || raw.code_unit_at(n - 1) != '}' {
    return None
  }
  if n == 2 {
    return Some([])
  }
  let out : Array[String] = []
  let mut i = 1
  while i < n - 1 {
    if raw.code_unit_at(i) != '"' {
      return None
    }
    i = i + 1
    let buf = StringBuilder()
    let mut closed = false
    while i < n - 1 {
      let cu = raw.code_unit_at(i)
      if cu == '\\' {
        if i + 1 >= n - 1 {
          return None
        }
        let nxt = raw.code_unit_at(i + 1)
        buf.write_char(Int32::unsafe_to_char(nxt.to_int()))
        i = i + 2
      } else if cu == '"' {
        closed = true
        i = i + 1
        break
      } else {
        buf.write_char(Int32::unsafe_to_char(cu.to_int()))
        i = i + 1
      }
    }
    if !closed {
      return None
    }
    out.push(buf.to_string())
    if i < n - 1 {
      if raw.code_unit_at(i) != ',' {
        return None
      }
      i = i + 1
      if i >= n - 1 {
        return None
      }
    }
  }
  Some(out)
}

///|
fn encode_pg_int64_array(vals : Array[Int64]) -> String {
  let buf = StringBuilder()
  buf.write_char('{')
  for i = 0; i < vals.length(); i = i + 1 {
    if i > 0 {
      buf.write_char(',')
    }
    buf.write_string(vals[i].to_string())
  }
  buf.write_char('}')
  buf.to_string()
}

///|
fn encode_pg_int64_ro_array(vals : ReadOnlyArray[Int64]) -> String {
  let buf = StringBuilder()
  buf.write_char('{')
  for i = 0; i < vals.length(); i = i + 1 {
    if i > 0 {
      buf.write_char(',')
    }
    buf.write_string(vals[i].to_string())
  }
  buf.write_char('}')
  buf.to_string()
}

///|
fn encode_pg_bool_array(vals : Array[Bool]) -> String {
  let buf = StringBuilder()
  buf.write_char('{')
  for i = 0; i < vals.length(); i = i + 1 {
    if i > 0 {
      buf.write_char(',')
    }
    buf.write_string(if vals[i] { "t" } else { "f" })
  }
  buf.write_char('}')
  buf.to_string()
}

///|
fn encode_pg_int32_array(vals : Array[Int32]) -> String {
  let buf = StringBuilder()
  buf.write_char('{')
  for i = 0; i < vals.length(); i = i + 1 {
    if i > 0 {
      buf.write_char(',')
    }
    buf.write_string(vals[i].to_string())
  }
  buf.write_char('}')
  buf.to_string()
}

///|
fn decimal_unscaled_to_pg_string(
  unscaled : @bigint.BigInt,
  scale : Int32,
) -> String {
  if scale <= 0 {
    return unscaled.to_string()
  }
  let raw = unscaled.to_string()
  let neg = raw.has_prefix("-")
  let digits = if neg { raw.clamped_view(start=1).to_owned() } else { raw }
  let buf = StringBuilder()
  if neg {
    buf.write_char('-')
  }
  let s = scale.to_int()
  if digits.length() <= s {
    buf.write_string("0.")
    for _i = 0; _i < s - digits.length(); _i = _i + 1 {
      buf.write_char('0')
    }
    buf.write_string(digits)
  } else {
    let split = digits.length() - s
    buf.write_string(digits.clamped_view(end=split).to_owned())
    buf.write_char('.')
    buf.write_string(digits.clamped_view(start=split).to_owned())
  }
  buf.to_string()
}

///|
fn hex_nibble_lower(n : Int32) -> Char {
  if n < 10 {
    Int32::unsafe_to_char('0'.to_int() + n)
  } else {
    Int32::unsafe_to_char('a'.to_int() + (n - 10))
  }
}

///|
fn bytes_to_lower_hex(bs : Bytes) -> String {
  let buf = StringBuilder()
  for i = 0; i < bs.length(); i = i + 1 {
    let b = bs[i].to_int() & 0xff
    buf.write_char(hex_nibble_lower((b >> 4) & 0x0f))
    buf.write_char(hex_nibble_lower(b & 0x0f))
  }
  buf.to_string()
}

///|
fn encode_bytes_pg_hex(bs : Bytes) -> String {
  let buf = StringBuilder()
  buf.write_string("\\x")
  for i = 0; i < bs.length(); i = i + 1 {
    let b = bs[i].to_int() & 0xff
    buf.write_char(hex_nibble_lower((b >> 4) & 0x0f))
    buf.write_char(hex_nibble_lower(b & 0x0f))
  }
  buf.to_string()
}

///|
fn compare_bytes_lex(a : Bytes, b : Bytes) -> Int32 {
  let n = if a.length() < b.length() { a.length() } else { b.length() }
  for i = 0; i < n; i = i + 1 {
    let xa = a[i].to_int() & 0xff
    let xb = b[i].to_int() & 0xff
    if xa < xb {
      return -1
    } else if xa > xb {
      return 1
    }
  }
  a.length().compare(b.length())
}

///|
fn encode_pg_sql_value_array(
  vals : Array[@driver.SqlValue],
  ty : @ontology.ColumnValueType,
) -> String {
  let buf = StringBuilder()
  buf.write_char('{')
  for i = 0; i < vals.length(); i = i + 1 {
    if i > 0 {
      buf.write_char(',')
    }
    let v = vals[i]
    match v {
      @driver.SqlValue::Null => buf.write_string("NULL")
      @driver.SqlValue::Text(s) =>
        match ty {
          @ontology.ColumnValueType::Int64
          | @ontology.ColumnValueType::TimestampMs
          | @ontology.ColumnValueType::Decimal(..) => buf.write_string(s)
          _ => buf.write_string(pg_escape_array_elem(s))
        }
      @driver.SqlValue::Int(n) =>
        match ty {
          @ontology.ColumnValueType::Text =>
            buf.write_string(pg_escape_array_elem(n.to_string()))
          _ => buf.write_string(n.to_string())
        }
      @driver.SqlValue::Bool(b) =>
        match ty {
          @ontology.ColumnValueType::Text =>
            buf.write_string(
              pg_escape_array_elem(if b { "true" } else { "false" }),
            )
          _ => buf.write_string(if b { "t" } else { "f" })
        }
      @driver.SqlValue::Float(f) => buf.write_string(f.to_string())
      @driver.SqlValue::Bytes(bs) =>
        buf.write_string(pg_escape_array_elem(encode_bytes_pg_hex(bs)))
      _ =>
        match v.as_decimal_unscaled() {
          Some((u, sc)) =>
            match ty {
              @ontology.ColumnValueType::Int64
              | @ontology.ColumnValueType::TimestampMs =>
                if sc == 0 {
                  buf.write_string(u.to_string())
                } else {
                  let rounded = decimal_div_round_bigint(
                    u,
                    sc,
                    1L,
                    0,
                    @ontology.RoundingMode::HalfUp,
                  )
                  match rounded.as_decimal_unscaled() {
                    Some((ru, _)) => buf.write_string(ru.to_string())
                    None => buf.write_string("NULL")
                  }
                }
              @ontology.ColumnValueType::Text =>
                buf.write_string(
                  pg_escape_array_elem(decimal_unscaled_to_pg_string(u, sc)),
                )
              _ => buf.write_string(decimal_unscaled_to_pg_string(u, sc))
            }
          None => buf.write_string("NULL")
        }
    }
  }
  buf.write_char('}')
  buf.to_string()
}

///|
fn sql_value_as_string(v : @driver.SqlValue) -> String? {
  match v {
    @driver.SqlValue::Null => None
    @driver.SqlValue::Text(s) => Some(s)
    @driver.SqlValue::Int(n) => Some(n.to_string())
    @driver.SqlValue::Bool(b) => Some(if b { "true" } else { "false" })
    @driver.SqlValue::Float(f) => Some(f.to_string())
    @driver.SqlValue::Bytes(bs) => Some(encode_bytes_pg_hex(bs))
    _ =>
      match v.as_decimal_unscaled() {
        Some((u, sc)) => Some(decimal_unscaled_to_pg_string(u, sc))
        None => None
      }
  }
}

///|
/// Formats a `SqlValue` into its canonical key string aligned with PostgreSQL's `col::text`
/// representation for `col_ty`: in particular, `ColumnValueType::Decimal(scale~)` values are
/// rescaled to the column's declared `scale` (e.g. `10` at scale 0 -> `"10.00"` at scale 2,
/// `-0` -> `"0.00"`), guaranteeing bit-for-bit Mode C / Mode D hash parity (`DEF-C29-05`).
fn sql_value_as_canonical_key_string(
  v : @driver.SqlValue,
  col_ty : @ontology.ColumnValueType?,
) -> String? {
  if v.is_null() {
    return None
  }
  match col_ty {
    Some(@ontology.ColumnValueType::Decimal(scale~, ..)) =>
      match sql_value_as_decimal_pair(v) {
        Some((u, s)) => {
          let zero = @bigint.BigInt::from_int(0)
          let norm = if s == scale {
            let u_norm = if u == zero { zero } else { u }
            @driver.SqlValue::decimal_from_unscaled(u_norm, scale~)
          } else {
            decimal_div_round_bigint(
              u,
              s,
              1L,
              scale,
              @ontology.RoundingMode::HalfUp,
            )
          }
          match norm.as_decimal_unscaled() {
            Some((nu, ns)) => Some(decimal_unscaled_to_pg_string(nu, ns))
            None => sql_value_as_string(norm)
          }
        }
        None => sql_value_as_string(v)
      }
    _ => sql_value_as_string(v)
  }
}

///|
fn sql_value_as_int64(v : @driver.SqlValue) -> Int64? {
  match v {
    @driver.SqlValue::Int(n) => Some(n)
    @driver.SqlValue::Text(s) => Some(parse_int64_simple(s))
    _ =>
      match v.as_decimal_unscaled() {
        Some((u, sc)) =>
          if sc == 0 {
            Some(parse_int64_simple(u.to_string()))
          } else {
            None
          }
        None => None
      }
  }
}

///|
fn sql_value_as_bool(v : @driver.SqlValue) -> Bool? {
  match v {
    @driver.SqlValue::Bool(b) => Some(b)
    @driver.SqlValue::Text(s) =>
      if s == "true" || s == "t" || s == "TRUE" {
        Some(true)
      } else if s == "false" || s == "f" || s == "FALSE" {
        Some(false)
      } else {
        None
      }
    _ => None
  }
}

///|
fn sql_value_eq_semantic(a : @driver.SqlValue, b : @driver.SqlValue) -> Bool {
  match (a, b) {
    (@driver.SqlValue::Null, @driver.SqlValue::Null) => true
    (@driver.SqlValue::Null, _) | (_, @driver.SqlValue::Null) => false
    (@driver.SqlValue::Int(x), @driver.SqlValue::Int(y)) => x == y
    (@driver.SqlValue::Bool(x), @driver.SqlValue::Bool(y)) => x == y
    (@driver.SqlValue::Text(x), @driver.SqlValue::Text(y)) => x == y
    (@driver.SqlValue::Float(x), @driver.SqlValue::Float(y)) => x == y
    _ =>
      match (sql_value_as_decimal_pair(a), sql_value_as_decimal_pair(b)) {
        (Some((ua, sa)), Some((ub, sb))) => decimal_compare(ua, sa, ub, sb) == 0
        _ => a == b
      }
  }
}

///|
fn pow10_bigint(exp : Int32) -> @bigint.BigInt {
  let mut res = @bigint.BigInt::from_int(1)
  let ten = @bigint.BigInt::from_int(10)
  for _i = 0; _i < exp; _i = _i + 1 {
    res = res * ten
  }
  res
}

///|
fn decimal_compare(
  ua : @bigint.BigInt,
  sa : Int32,
  ub : @bigint.BigInt,
  sb : Int32,
) -> Int32 {
  if sa == sb {
    ua.compare(ub)
  } else if sa < sb {
    (ua * pow10_bigint(sb - sa)).compare(ub)
  } else {
    ua.compare(ub * pow10_bigint(sa - sb))
  }
}

///|
fn decimal_add(
  ua : @bigint.BigInt,
  sa : Int32,
  ub : @bigint.BigInt,
  sb : Int32,
) -> (@bigint.BigInt, Int32) {
  if sa == sb {
    (ua + ub, sa)
  } else if sa < sb {
    (ua * pow10_bigint(sb - sa) + ub, sb)
  } else {
    (ua + ub * pow10_bigint(sa - sb), sa)
  }
}

///|
fn decimal_sub(
  ua : @bigint.BigInt,
  sa : Int32,
  ub : @bigint.BigInt,
  sb : Int32,
) -> (@bigint.BigInt, Int32) {
  if sa == sb {
    (ua - ub, sa)
  } else if sa < sb {
    (ua * pow10_bigint(sb - sa) - ub, sb)
  } else {
    (ua - ub * pow10_bigint(sa - sb), sa)
  }
}

///|
fn parse_decimal_bigint(unscaled_str : String) -> @bigint.BigInt {
  let mut neg = false
  let mut started = false
  let mut acc = @bigint.BigInt::from_int(0)
  let ten = @bigint.BigInt::from_int(10)
  for ch in unscaled_str {
    if !started && ch == '-' {
      neg = true
      started = true
    } else if ch >= '0' && ch <= '9' {
      started = true
      acc = acc * ten + @bigint.BigInt::from_int(ch.to_int() - '0'.to_int())
    }
  }
  if neg {
    -acc
  } else {
    acc
  }
}

///|
/// Exact 5-mode signed integer `DIV/MOD` rounding mirroring PostgreSQL 18 `compile_decimal_round_div_sql`
/// bit-for-bit (`0-ULP`) across positive/negative values, `NUMERIC(18, 17)`, and `20 * 9e17`.
fn decimal_div_round_bigint(
  u_int : @bigint.BigInt,
  s_in : Int32,
  cnt : Int64,
  out_scale : Int32,
  rounding : @ontology.RoundingMode,
) -> @driver.SqlValue {
  if cnt <= 0L {
    return @driver.SqlValue::Null
  }
  let zero = @bigint.BigInt::from_int(0)
  let one = @bigint.BigInt::from_int(1)
  let two = @bigint.BigInt::from_int(2)
  let delta_s = out_scale - s_in
  let (num_i, den_i) = if delta_s > 0 {
    (u_int * pow10_bigint(delta_s), @bigint.BigInt::from_int64(cnt))
  } else if delta_s < 0 {
    (u_int, @bigint.BigInt::from_int64(cnt) * pow10_bigint(-delta_s))
  } else {
    (u_int, @bigint.BigInt::from_int64(cnt))
  }
  let is_neg = num_i < zero
  let abs_n = if is_neg { -num_i } else { num_i }
  let q = abs_n / den_i
  let r = abs_n % den_i
  let mag = match rounding {
    @ontology.RoundingMode::HalfUp => if r * two >= den_i { q + one } else { q }
    @ontology.RoundingMode::HalfEven => {
      let r2 = r * two
      if r2 > den_i || (r2 == den_i && q % two != zero) {
        q + one
      } else {
        q
      }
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
  let signed_res = if is_neg { -mag } else { mag }
  @driver.SqlValue::decimal_from_unscaled(signed_res, scale=out_scale)
}

///|
/// Exact decimal division `a / b` rounded to `out_scale` using `HalfUp` (returns `Null` on div-by-zero).
fn decimal_div_exact(
  ua : @bigint.BigInt,
  sa : Int32,
  ub : @bigint.BigInt,
  sb : Int32,
  out_scale : Int32,
  rounding : @ontology.RoundingMode,
) -> @driver.SqlValue {
  let zero = @bigint.BigInt::from_int(0)
  if ub == zero {
    return @driver.SqlValue::Null
  }
  // (ua / 10^sa) / (ub / 10^sb) * 10^out_scale = (ua * 10^(out_scale + sb - sa)) / ub
  let shift = out_scale + sb - sa
  let (raw_num, raw_den) = if shift >= 0 {
    (ua * pow10_bigint(shift), ub)
  } else {
    (ua, ub * pow10_bigint(-shift))
  }
  let (num_i, den_i) = if raw_den < zero {
    (-raw_num, -raw_den)
  } else {
    (raw_num, raw_den)
  }
  let one = @bigint.BigInt::from_int(1)
  let two = @bigint.BigInt::from_int(2)
  let is_neg = num_i < zero
  let abs_n = if is_neg { -num_i } else { num_i }
  let q = abs_n / den_i
  let r = abs_n % den_i
  let mag = match rounding {
    @ontology.RoundingMode::HalfUp => if r * two >= den_i { q + one } else { q }
    @ontology.RoundingMode::HalfEven => {
      let r2 = r * two
      if r2 > den_i || (r2 == den_i && q % two != zero) {
        q + one
      } else {
        q
      }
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
  let signed_res = if is_neg { -mag } else { mag }
  @driver.SqlValue::decimal_from_unscaled(signed_res, scale=out_scale)
}

///|
/// Extracts an arbitrary-precision `(unscaled, scale)` pair from a numeric `SqlValue` (`Decimal` or `Int`).
fn sql_value_as_decimal_pair(v : @driver.SqlValue) -> (@bigint.BigInt, Int32)? {
  match v {
    @driver.SqlValue::Int(n) => Some((@bigint.BigInt::from_int64(n), 0))
    _ => v.as_decimal_unscaled()
  }
}

///|
fn sql_value_type_rank(v : @driver.SqlValue) -> Int32 {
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
/// Semantic ordering comparison for two `SqlValue`s matching PG 18 `COLLATE "C"` / numeric order,
/// with fixed cross-type `type_rank` (`Int|Decimal < Float < Text < Bool < Bytes < Null`) so the
/// relation is always a strict total order (anti-symmetric and transitive with zero 3-cycles).
fn sql_value_compare_semantic(
  a : @driver.SqlValue,
  b : @driver.SqlValue,
) -> Int32 {
  let ra = sql_value_type_rank(a)
  let rb = sql_value_type_rank(b)
  if ra != rb {
    return if ra < rb { -1 } else { 1 }
  }
  match (a, b) {
    (@driver.SqlValue::Int(x), @driver.SqlValue::Int(y)) => x.compare(y)
    (@driver.SqlValue::Float(x), @driver.SqlValue::Float(y)) => x.compare(y)
    (@driver.SqlValue::Text(x), @driver.SqlValue::Text(y)) =>
      x.lexical_compare(y)
    (@driver.SqlValue::Bool(x), @driver.SqlValue::Bool(y)) => x.compare(y)
    (@driver.SqlValue::Bytes(x), @driver.SqlValue::Bytes(y)) =>
      compare_bytes_lex(x, y)
    (@driver.SqlValue::Null, @driver.SqlValue::Null) => 0
    _ =>
      match (sql_value_as_decimal_pair(a), sql_value_as_decimal_pair(b)) {
        (Some((ua, sa)), Some((ub, sb))) => decimal_compare(ua, sa, ub, sb)
        _ => 0
      }
  }
}

///|
/// Injective tuple encoder (`\` -> `\\`, `|` -> `\|`, joined by `|`) matching PG 18 `pg_escaped_tuple_expr`.
fn encode_escaped_tuple(parts : Array[String]) -> String {
  let buf = StringBuilder()
  for i = 0; i < parts.length(); i = i + 1 {
    if i > 0 {
      buf.write_char('|')
    }
    for ch in parts[i] {
      if ch == '\\' || ch == '|' {
        buf.write_char('\\')
      }
      buf.write_char(ch)
    }
  }
  buf.to_string()
}

///|
/// Inverse decoder for `encode_escaped_tuple`.
fn decode_escaped_tuple(encoded : String) -> Array[String] {
  let out : Array[String] = []
  let cur = StringBuilder()
  let mut esc = false
  for ch in encoded {
    if esc {
      cur.write_char(ch)
      esc = false
    } else if ch == '\\' {
      esc = true
    } else if ch == '|' {
      out.push(cur.to_string())
      cur.reset()
    } else {
      cur.write_char(ch)
    }
  }
  out.push(cur.to_string())
  out
}

///|
/// Computes SHA-256 hex anchor hash matching PG 18 `encode(sha256(convert_to(tuple, 'UTF8')), 'hex')`.
fn hash_group_key_tuple(parts : Array[String]) -> String {
  @digest.sha256_hex(encode_escaped_tuple(parts))
}

///|
/// Deterministic xorshift64* PRNG for shuffle-invariance testing.
priv struct DetRng {
  mut state : UInt64
}

///|
fn DetRng::new(seed : Int64) -> DetRng {
  let s = seed.reinterpret_as_uint64()
  let init = if s == 0UL { 0x9E3779B97F4A7C15UL } else { s }
  { state: init, }
}

///|
fn DetRng::next_u64(self : DetRng) -> UInt64 {
  let mut x = self.state
  x = x ^ (x >> 12)
  x = x ^ (x << 25)
  x = x ^ (x >> 27)
  self.state = x
  x * 0x2545F4914F6CDD1DUL
}

///|
fn[T] det_shuffle(arr : Array[T], seed : Int64) -> Unit {
  let rng = DetRng::new(seed)
  let n = arr.length()
  if n <= 1 {
    return
  }
  for i = n - 1; i > 0; i = i - 1 {
    let j = (rng.next_u64() % (i + 1).to_uint64()).to_int()
    let tmp = arr[i]
    arr[i] = arr[j]
    arr[j] = tmp
  }
}
