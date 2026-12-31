///|
fn sql_value_to_cursor_json(v : @driver.SqlValue) -> @json.Json {
  let obj : Map[String, @json.Json] = Map([])
  match v {
    @driver.SqlValue::Null => obj["t"] = @json.Json::string("null")
    @driver.SqlValue::Text(s) => {
      obj["t"] = @json.Json::string("text")
      obj["v"] = @json.Json::string(s)
    }
    @driver.SqlValue::Int(n) => {
      obj["t"] = @json.Json::string("int")
      obj["v"] = @json.Json::string(n.to_string())
    }
    @driver.SqlValue::Bool(b) => {
      obj["t"] = @json.Json::string("bool")
      obj["v"] = @json.Json::boolean(b)
    }
    @driver.SqlValue::Float(f) => {
      obj["t"] = @json.Json::string("float")
      obj["v"] = @json.Json::number(f)
    }
    @driver.SqlValue::Decimal(_) =>
      match v.as_decimal_unscaled() {
        Some((unscaled, scale)) => {
          obj["t"] = @json.Json::string("dec")
          obj["u"] = @json.Json::string(unscaled.to_string())
          obj["s"] = @json.Json::number(scale.to_double())
        }
        None => obj["t"] = @json.Json::string("null")
      }
    @driver.SqlValue::Bytes(bs) => {
      obj["t"] = @json.Json::string("bytes")
      obj["v"] = @json.Json::string(bytes_to_lower_hex(bs))
    }
  }
  @json.Json::object(obj)
}

///|

///|
fn parse_int64_strict(s : String) -> Int64 raise EngineError {
  if s.length() == 0 {
    raise EngineError::InvalidCursor(reason="empty int cursor value")
  }
  let mut neg = false
  let mut idx = 0
  let mut has_digit = false
  let mut acc : Int64 = 0L
  for ch in s {
    if idx == 0 && ch == '-' {
      neg = true
      idx = idx + 1
      continue
    }
    if ch < '0' || ch > '9' {
      raise EngineError::InvalidCursor(
        reason="invalid int cursor character in '\{s}'",
      )
    }
    has_digit = true
    let d = ch.to_int() - '0'.to_int()
    if neg {
      if acc < -922337203685477580L || (acc == -922337203685477580L && d > 8) {
        raise EngineError::InvalidCursor(
          reason="int64 cursor value underflow: '\{s}'",
        )
      }
      acc = acc * 10L - d.to_int64()
    } else {
      if acc > 922337203685477580L || (acc == 922337203685477580L && d > 7) {
        raise EngineError::InvalidCursor(
          reason="int64 cursor value overflow: '\{s}'",
        )
      }
      acc = acc * 10L + d.to_int64()
    }
    idx = idx + 1
  }
  if !has_digit {
    raise EngineError::InvalidCursor(
      reason="int cursor value has no digits: '\{s}'",
    )
  }
  acc
}

///|
fn parse_decimal_bigint_strict(s : String) -> @bigint.BigInt raise EngineError {
  if s.length() == 0 {
    raise EngineError::InvalidCursor(reason="empty decimal cursor value")
  }
  if s.length() > 1001 {
    raise EngineError::InvalidCursor(
      reason="decimal cursor unscaled integer exceeds max 1000 digits",
    )
  }
  let mut neg = false
  let mut idx = 0
  let mut digits = 0
  let mut acc = @bigint.BigInt::from_int(0)
  let ten = @bigint.BigInt::from_int(10)
  for ch in s {
    if idx == 0 && ch == '-' {
      neg = true
      idx = idx + 1
      continue
    }
    if ch < '0' || ch > '9' {
      raise EngineError::InvalidCursor(
        reason="invalid decimal cursor unscaled integer: '\{s}'",
      )
    }
    digits = digits + 1
    if digits > 1000 {
      raise EngineError::InvalidCursor(
        reason="decimal cursor unscaled integer exceeds max 1000 digits",
      )
    }
    acc = acc * ten + @bigint.BigInt::from_int(ch.to_int() - '0'.to_int())
    idx = idx + 1
  }
  if digits == 0 {
    raise EngineError::InvalidCursor(
      reason="decimal cursor value has no digits: '\{s}'",
    )
  }
  if neg {
    -acc
  } else {
    acc
  }
}

///|
fn parse_decimal_scale_strict(s : Double) -> Int32 raise EngineError {
  if s.is_nan() || s.is_inf() || s < 0.0 || s > 100.0 || s.floor() != s {
    raise EngineError::InvalidCursor(
      reason="invalid decimal cursor scale: \{s}",
    )
  }
  s.to_int()
}

///|
fn validate_cursor_vector_text(s : String, dims : Int32) -> Bool {
  if dims <= 0 {
    return false
  }
  let j = @text.parse_json_strict(s) catch { _ => return false }
  match j {
    @json.Json::Array(arr) => {
      if arr.length() != dims {
        return false
      }
      for item in arr {
        match item {
          @json.Json::Number(f, ..) =>
            if f.is_nan() ||
              f.is_inf() ||
              f < -3.4028234663852886e+38 ||
              f > 3.4028234663852886e+38 {
              return false
            }
          _ => return false
        }
      }
      true
    }
    _ => false
  }
}

///|
fn string_contains_nul(s : String) -> Bool {
  for ch in s {
    if ch == '\u0000' {
      return true
    }
  }
  false
}

///|
fn string_has_invalid_pg_text(s : String) -> Bool {
  string_contains_nul(s) || @text.has_half_pair(s)
}

///|
/// Scans raw JSON text `s` (already validated by `@text.parse_json_strict`) for
/// every JSON numeric lexeme outside string literals (strictly handling `\"` and
/// `\\` escapes) and verifies PostgreSQL 18 `numeric_in` (`set_var_from_str`)
/// exact boundaries:
///   - |exp| <= 1073741823 (PG_INT32_MAX / 2, with overflow detection)
///   - dscale = frac_len - exp <= 16383 (NUMERIC_DSCALE_MAX, including zero mantissa)
///   - non-zero mantissa: dweight = dweight_before_exp + exp <= 131071
fn json_text_has_invalid_pg_numeric(s : String) -> Bool {
  let len = s.length()
  let mut i = 0
  let mut in_string = false
  while i < len {
    let u = s.unsafe_get(i).to_int()
    if in_string {
      if u == 0x5C {
        // Skip escaped code unit (`\"`, `\\`, `\uXXXX`, etc.)
        i = i + 2
      } else {
        if u == 0x22 {
          in_string = false
        }
        i = i + 1
      }
      continue
    }
    if u == 0x22 {
      in_string = true
      i = i + 1
      continue
    }
    // Outside strings, valid JSON numbers begin with '-' (0x2D) or '0'..'9' (0x30..0x39).
    if u == 0x2D || (u >= 0x30 && u <= 0x39) {
      if u == 0x2D {
        i = i + 1
      }
      let int_start = i
      let mut first_nz_int = -1
      while i < len {
        let d = s.unsafe_get(i).to_int()
        if d >= 0x30 && d <= 0x39 {
          if first_nz_int < 0 && d != 0x30 {
            first_nz_int = i
          }
          i = i + 1
        } else {
          break
        }
      }
      let int_len = i - int_start
      let mut frac_len = 0
      let mut first_nz_frac = -1
      if i < len && s.unsafe_get(i).to_int() == 0x2E {
        i = i + 1
        let frac_start = i
        while i < len {
          let d = s.unsafe_get(i).to_int()
          if d >= 0x30 && d <= 0x39 {
            if first_nz_frac < 0 && d != 0x30 {
              first_nz_frac = i - frac_start
            }
            i = i + 1
          } else {
            break
          }
        }
        frac_len = i - frac_start
      }
      let mut exp_val : Int64 = 0L
      if i < len {
        let eu = s.unsafe_get(i).to_int()
        if eu == 0x65 || eu == 0x45 {
          i = i + 1
          let mut exp_neg = false
          if i < len {
            let su = s.unsafe_get(i).to_int()
            if su == 0x2D {
              exp_neg = true
              i = i + 1
            } else if su == 0x2B {
              i = i + 1
            }
          }
          let mut exp_abs : Int64 = 0L
          while i < len {
            let d = s.unsafe_get(i).to_int()
            if d >= 0x30 && d <= 0x39 {
              let digit = (d - 0x30).to_int64()
              exp_abs = exp_abs * 10L + digit
              if exp_abs > 1073741823L {
                return true
              }
              i = i + 1
            } else {
              break
            }
          }
          exp_val = if exp_neg { -exp_abs } else { exp_abs }
        }
      }
      let dscale : Int64 = frac_len.to_int64() - exp_val
      if dscale > 16383L {
        return true
      }
      if first_nz_int >= 0 {
        let dweight_before_exp : Int64 = (int_len -
        1 -
        (first_nz_int - int_start)).to_int64()
        let dweight : Int64 = dweight_before_exp + exp_val
        if dweight > 131071L {
          return true
        }
      } else if first_nz_frac >= 0 {
        let dweight_before_exp : Int64 = -(first_nz_frac + 1).to_int64()
        let dweight : Int64 = dweight_before_exp + exp_val
        if dweight > 131071L {
          return true
        }
      }
      continue
    }
    i = i + 1
  }
  false
}

///|
fn json_has_invalid_pg_jsonb(j : @json.Json) -> Bool {
  match j {
    @json.Json::String(sv) => string_has_invalid_pg_text(sv)
    @json.Json::Array(arr) => {
      for item in arr {
        if json_has_invalid_pg_jsonb(item) {
          return true
        }
      }
      false
    }
    @json.Json::Object(obj) => {
      for k, v in obj {
        if string_has_invalid_pg_text(k) || json_has_invalid_pg_jsonb(v) {
          return true
        }
      }
      false
    }
    @json.Json::Number(_, ..)
    | @json.Json::Null
    | @json.Json::True
    | @json.Json::False => false
  }
}

///|
fn validate_cursor_value_matches_type(
  val : @driver.SqlValue,
  col_name : String,
  value_type : @ontology.ColumnValueType,
  nullable : Bool,
) -> Unit raise EngineError {
  match val {
    @driver.SqlValue::Null =>
      if !nullable {
        raise EngineError::InvalidCursor(
          reason="null cursor value not allowed for non-nullable column '\{col_name}'",
        )
      }
    _ =>
      match (value_type, val) {
        (@ontology.ColumnValueType::Text, @driver.SqlValue::Text(s)) =>
          if string_has_invalid_pg_text(s) {
            raise EngineError::InvalidCursor(
              reason="NUL byte or unpaired UTF-16 surrogate not allowed in text cursor value for column '\{col_name}'",
            )
          }
        (
          @ontology.ColumnValueType::Int64
          | @ontology.ColumnValueType::TimestampMs,
          @driver.SqlValue::Int(_),
        ) => ()
        (@ontology.ColumnValueType::Bool, @driver.SqlValue::Bool(_)) => ()
        (@ontology.ColumnValueType::Decimal(..), @driver.SqlValue::Decimal(_)) =>
          match val.as_decimal_unscaled() {
            None =>
              raise EngineError::InvalidCursor(
                reason="invalid decimal cursor value for column '\{col_name}'",
              )
            Some((unscaled, scale)) => {
              if scale < 0 || scale > 100 {
                raise EngineError::InvalidCursor(
                  reason="decimal cursor scale \{scale} out of range [0, 100] for column '\{col_name}'",
                )
              }
              let u_str = unscaled.to_string()
              let digits = if u_str.has_prefix("-") {
                u_str.length() - 1
              } else {
                u_str.length()
              }
              if digits > 1000 {
                raise EngineError::InvalidCursor(
                  reason="decimal cursor unscaled digits (\{digits}) exceeds max 1000 for column '\{col_name}'",
                )
              }
            }
          }
        (@ontology.ColumnValueType::Bytes, @driver.SqlValue::Bytes(_)) => ()
        (@ontology.ColumnValueType::Json, @driver.SqlValue::Text(s)) => {
          if string_has_invalid_pg_text(s) {
            raise EngineError::InvalidCursor(
              reason="NUL byte or unpaired UTF-16 surrogate not allowed in JSON cursor value for column '\{col_name}'",
            )
          }
          let parsed_json = @text.parse_json_strict(s) catch {
            err =>
              raise EngineError::InvalidCursor(
                reason="invalid JSON cursor value for column '\{col_name}': \{err.to_string()}",
              )
          }
          if json_has_invalid_pg_jsonb(parsed_json) ||
            json_text_has_invalid_pg_numeric(s) {
            raise EngineError::InvalidCursor(
              reason="JSON cursor value violates PostgreSQL jsonb/numeric bounds or UTF-16 scalar rules for column '\{col_name}'",
            )
          }
        }
        (@ontology.ColumnValueType::Vector(dims~), @driver.SqlValue::Text(s)) =>
          if string_has_invalid_pg_text(s) ||
            !validate_cursor_vector_text(s, dims) {
            raise EngineError::InvalidCursor(
              reason="invalid vector(\{dims}) cursor value for column '\{col_name}'",
            )
          }
        _ =>
          raise EngineError::InvalidCursor(
            reason="cursor value type mismatch for column '\{col_name}'",
          )
      }
  }
}

///|
fn hex_nibble_decode(cu : UInt16) -> Int32? {
  let c = cu.to_int()
  if c >= '0'.to_int() && c <= '9'.to_int() {
    Some(c - '0'.to_int())
  } else if c >= 'a'.to_int() && c <= 'f'.to_int() {
    Some(10 + (c - 'a'.to_int()))
  } else if c >= 'A'.to_int() && c <= 'F'.to_int() {
    Some(10 + (c - 'A'.to_int()))
  } else {
    None
  }
}

///|
fn parse_hex_bytes_strict(s : String) -> Bytes raise EngineError {
  let n = s.length()
  if n % 2 != 0 {
    raise EngineError::InvalidCursor(reason="odd-length hex bytes cursor value")
  }
  let out : Array[Byte] = []
  let mut i = 0
  while i < n {
    let hi = match hex_nibble_decode(s.code_unit_at(i)) {
      Some(v) => v
      None =>
        raise EngineError::InvalidCursor(
          reason="invalid hex character in bytes cursor value",
        )
    }
    let lo = match hex_nibble_decode(s.code_unit_at(i + 1)) {
      Some(v) => v
      None =>
        raise EngineError::InvalidCursor(
          reason="invalid hex character in bytes cursor value",
        )
    }
    out.push(((hi << 4) | lo).to_byte())
    i = i + 2
  }
  Bytes::from_array(out)
}

///|
fn cursor_json_to_sql_value(
  j : @json.Json,
) -> @driver.SqlValue raise EngineError {
  match j {
    @json.Json::Object(obj) =>
      match obj.get("t") {
        Some(@json.Json::String("null")) => @driver.SqlValue::Null
        Some(@json.Json::String("text")) =>
          match obj.get("v") {
            Some(@json.Json::String(s)) => @driver.SqlValue::Text(s)
            _ =>
              raise EngineError::InvalidCursor(
                reason="invalid text cursor value",
              )
          }
        Some(@json.Json::String("int")) =>
          match obj.get("v") {
            Some(@json.Json::String(s)) =>
              @driver.SqlValue::Int(parse_int64_strict(s))
            _ =>
              raise EngineError::InvalidCursor(
                reason="invalid int cursor value",
              )
          }
        Some(@json.Json::String("bool")) =>
          match obj.get("v") {
            Some(@json.Json::True) => @driver.SqlValue::Bool(true)
            Some(@json.Json::False) => @driver.SqlValue::Bool(false)
            _ =>
              raise EngineError::InvalidCursor(
                reason="invalid bool cursor value",
              )
          }
        Some(@json.Json::String("float")) =>
          match obj.get("v") {
            Some(@json.Json::Number(f, ..)) =>
              if f.is_nan() || f.is_inf() {
                raise EngineError::InvalidCursor(
                  reason="non-finite float cursor value",
                )
              } else {
                @driver.SqlValue::Float(f)
              }
            _ =>
              raise EngineError::InvalidCursor(
                reason="invalid float cursor value",
              )
          }
        Some(@json.Json::String("dec")) =>
          match (obj.get("u"), obj.get("s")) {
            (Some(@json.Json::String(u)), Some(@json.Json::Number(s, ..))) => {
              let unscaled = parse_decimal_bigint_strict(u)
              let scale = parse_decimal_scale_strict(s)
              @driver.SqlValue::decimal_from_unscaled(unscaled, scale~)
            }
            _ =>
              raise EngineError::InvalidCursor(
                reason="invalid decimal cursor value",
              )
          }
        Some(@json.Json::String("bytes")) =>
          match obj.get("v") {
            Some(@json.Json::String(s)) =>
              @driver.SqlValue::Bytes(parse_hex_bytes_strict(s))
            _ =>
              raise EngineError::InvalidCursor(
                reason="invalid bytes cursor value",
              )
          }
        _ => raise EngineError::InvalidCursor(reason="unknown cursor value tag")
      }
    _ =>
      raise EngineError::InvalidCursor(
        reason="cursor value must be JSON object",
      )
  }
}

///|
/// Encodes a `KeysetCursor` into a canonical opaque JSON string via `@text.json_text`.
pub fn KeysetCursor::encode_token(self : KeysetCursor) -> String {
  let root : Map[String, @json.Json] = Map([])
  root["anchor_id"] = @json.Json::string(self.anchor_id)
  root["anchor_only"] = @json.Json::boolean(self.anchor_only)
  let vals : Array[@json.Json] = []
  for pair in self.values {
    let entry : Map[String, @json.Json] = Map([])
    entry["c"] = @json.Json::string(pair.0)
    entry["val"] = sql_value_to_cursor_json(pair.1)
    vals.push(@json.Json::object(entry))
  }
  root["values"] = @json.Json::array(vals)
  @text.json_text(@text.json_with_sorted_keys(@json.Json::object(root)))
}

///|
/// Decodes an opaque cursor token string via `@text.parse_json_strict`.
pub fn KeysetCursor::decode_token(
  token : String,
) -> KeysetCursor raise EngineError {
  let j = @text.parse_json_strict(token) catch {
    err => raise EngineError::InvalidCursor(reason=err.to_string())
  }
  match j {
    @json.Json::Object(root) => {
      let anchor_id = match root.get("anchor_id") {
        Some(@json.Json::String(s)) => s
        _ => raise EngineError::InvalidCursor(reason="missing anchor_id")
      }
      let anchor_only = match root.get("anchor_only") {
        Some(@json.Json::True) => true
        Some(@json.Json::False) => false
        _ => raise EngineError::InvalidCursor(reason="missing anchor_only")
      }
      let values : Array[(String, @driver.SqlValue)] = []
      match root.get("values") {
        Some(@json.Json::Array(arr)) =>
          for item in arr {
            match item {
              @json.Json::Object(entry) => {
                let col = match entry.get("c") {
                  Some(@json.Json::String(s)) => s
                  _ =>
                    raise EngineError::InvalidCursor(
                      reason="missing cursor column name",
                    )
                }
                let v = match entry.get("val") {
                  Some(vj) => cursor_json_to_sql_value(vj)
                  None =>
                    raise EngineError::InvalidCursor(
                      reason="missing cursor column value",
                    )
                }
                values.push((col, v))
              }
              _ =>
                raise EngineError::InvalidCursor(
                  reason="cursor value entry must be object",
                )
            }
          }
        _ => raise EngineError::InvalidCursor(reason="missing values array")
      }
      { values: ReadOnlyArray::from_array(values), anchor_id, anchor_only, }
    }
    _ =>
      raise EngineError::InvalidCursor(
        reason="cursor token must be JSON object",
      )
  }
}

///|
/// Evaluates a pure caller/parameter-only `Expr` WITHOUT touching any database table rows
/// (returns `None` when the expression depends on row columns so Q12 stays `sql_count == 0`).
fn eval_pure_caller_expr(
  expr : @ontology.Expr,
  input : QueryInput,
) -> @driver.SqlValue? {
  match expr {
    @ontology.Expr::LitInt(n) => Some(@driver.SqlValue::Int(n))
    @ontology.Expr::LitString(s) => Some(@driver.SqlValue::Text(s))
    @ontology.Expr::LitBool(b) => Some(@driver.SqlValue::Bool(b))
    @ontology.Expr::LitNull => Some(@driver.SqlValue::Null)
    @ontology.Expr::LitDecimal(unscaled~, scale~) =>
      Some(
        @driver.SqlValue::decimal_from_unscaled(
          parse_decimal_bigint(unscaled),
          scale~,
        ),
      )
    @ontology.Expr::CallerId =>
      match input.caller_id {
        Some(cid) => Some(@driver.SqlValue::Text(cid))
        None => Some(@driver.SqlValue::Null)
      }
    @ontology.Expr::NowMs => Some(@driver.SqlValue::Int(input.now_ms))
    @ontology.Expr::Param(name) =>
      Some(input.params.get(name).unwrap_or(@driver.SqlValue::Null))
    @ontology.Expr::TargetCol(..)
    | @ontology.Expr::CauseCol(..)
    | @ontology.Expr::EntityCol(..)
    | @ontology.Expr::JoinCol(..)
    | @ontology.Expr::ArgField(_)
    | @ontology.Expr::TargetPk
    | @ontology.Expr::TargetVersion
    | @ontology.Expr::CausePk
    | @ontology.Expr::VisibleOr(..)
    | @ontology.Expr::RoundDiv(..)
    | @ontology.Expr::JsonObject(..) => None
    @ontology.Expr::Unary(op, inner) =>
      match eval_pure_caller_expr(inner, input) {
        None => None
        Some(v) =>
          match op {
            @ontology.UnaryOp::IsNull =>
              Some(@driver.SqlValue::Bool(v.is_null()))
            @ontology.UnaryOp::IsNotNull =>
              Some(@driver.SqlValue::Bool(!v.is_null()))
            @ontology.UnaryOp::Not =>
              match v {
                @driver.SqlValue::Bool(b) => Some(@driver.SqlValue::Bool(!b))
                @driver.SqlValue::Null => Some(@driver.SqlValue::Null)
                _ => None
              }
            @ontology.UnaryOp::Neg
            | @ontology.UnaryOp::Abs
            | @ontology.UnaryOp::Substring(..) => None
          }
      }
    @ontology.Expr::Binary(op, lhs, rhs) =>
      match op {
        @ontology.BinaryOp::And =>
          match
            (
              eval_pure_caller_expr(lhs, input),
              eval_pure_caller_expr(rhs, input),
            ) {
            (Some(@driver.SqlValue::Bool(false)), _)
            | (_, Some(@driver.SqlValue::Bool(false))) =>
              Some(@driver.SqlValue::Bool(false))
            (
              Some(@driver.SqlValue::Bool(true)),
              Some(@driver.SqlValue::Bool(true)),
            ) => Some(@driver.SqlValue::Bool(true))
            (Some(@driver.SqlValue::Bool(true)), Some(@driver.SqlValue::Null))
            | (Some(@driver.SqlValue::Null), Some(@driver.SqlValue::Bool(true)))
            | (Some(@driver.SqlValue::Null), Some(@driver.SqlValue::Null)) =>
              Some(@driver.SqlValue::Null)
            _ => None
          }
        @ontology.BinaryOp::Or =>
          match
            (
              eval_pure_caller_expr(lhs, input),
              eval_pure_caller_expr(rhs, input),
            ) {
            (Some(@driver.SqlValue::Bool(true)), _)
            | (_, Some(@driver.SqlValue::Bool(true))) =>
              Some(@driver.SqlValue::Bool(true))
            (
              Some(@driver.SqlValue::Bool(false)),
              Some(@driver.SqlValue::Bool(false)),
            ) => Some(@driver.SqlValue::Bool(false))
            (Some(@driver.SqlValue::Bool(false)), Some(@driver.SqlValue::Null))
            | (Some(@driver.SqlValue::Null), Some(@driver.SqlValue::Bool(false))
            )
            | (Some(@driver.SqlValue::Null), Some(@driver.SqlValue::Null)) =>
              Some(@driver.SqlValue::Null)
            _ => None
          }
        @ontology.BinaryOp::Eq =>
          match
            (
              eval_pure_caller_expr(lhs, input),
              eval_pure_caller_expr(rhs, input),
            ) {
            (Some(@driver.SqlValue::Null), _)
            | (_, Some(@driver.SqlValue::Null)) => Some(@driver.SqlValue::Null)
            (Some(lv), Some(rv)) => Some(@driver.SqlValue::Bool(lv == rv))
            _ => None
          }
        @ontology.BinaryOp::Neq =>
          match
            (
              eval_pure_caller_expr(lhs, input),
              eval_pure_caller_expr(rhs, input),
            ) {
            (Some(@driver.SqlValue::Null), _)
            | (_, Some(@driver.SqlValue::Null)) => Some(@driver.SqlValue::Null)
            (Some(lv), Some(rv)) => Some(@driver.SqlValue::Bool(lv != rv))
            _ => None
          }
        @ontology.BinaryOp::Lt
        | @ontology.BinaryOp::Lte
        | @ontology.BinaryOp::Gt
        | @ontology.BinaryOp::Gte =>
          match
            (
              eval_pure_caller_expr(lhs, input),
              eval_pure_caller_expr(rhs, input),
            ) {
            (Some(@driver.SqlValue::Null), _)
            | (_, Some(@driver.SqlValue::Null)) => Some(@driver.SqlValue::Null)
            _ => None
          }
        @ontology.BinaryOp::Add
        | @ontology.BinaryOp::Sub
        | @ontology.BinaryOp::Mul
        | @ontology.BinaryOp::Div
        | @ontology.BinaryOp::Mod
        | @ontology.BinaryOp::Min
        | @ontology.BinaryOp::Max
        | @ontology.BinaryOp::Coalesce => None
      }
    @ontology.Expr::IfElse(..) => None
    @ontology.Expr::InParam(expr=inner, param~) =>
      match input.array_params.get(param) {
        None => Some(@driver.SqlValue::Null)
        Some(ArrayParam::TextArray(arr)) =>
          if arr.length() == 0 {
            Some(@driver.SqlValue::Bool(false))
          } else {
            match eval_pure_caller_expr(inner, input) {
              None => None
              Some(v) =>
                if v.is_null() {
                  Some(@driver.SqlValue::Null)
                } else {
                  match v {
                    @driver.SqlValue::Text(s) => {
                      let mut hit = false
                      for item in arr {
                        if item == s {
                          hit = true
                          break
                        }
                      }
                      Some(@driver.SqlValue::Bool(hit))
                    }
                    _ => Some(@driver.SqlValue::Bool(false))
                  }
                }
            }
          }
        Some(ArrayParam::IntArray(arr)) =>
          if arr.length() == 0 {
            Some(@driver.SqlValue::Bool(false))
          } else {
            match eval_pure_caller_expr(inner, input) {
              None => None
              Some(v) =>
                if v.is_null() {
                  Some(@driver.SqlValue::Null)
                } else {
                  match v {
                    @driver.SqlValue::Int(n) => {
                      let mut hit = false
                      for item in arr {
                        if item == n {
                          hit = true
                          break
                        }
                      }
                      Some(@driver.SqlValue::Bool(hit))
                    }
                    _ => Some(@driver.SqlValue::Bool(false))
                  }
                }
            }
          }
      }
    @ontology.Expr::NotInParam(expr=inner, param~) =>
      match input.array_params.get(param) {
        None => Some(@driver.SqlValue::Null)
        Some(ArrayParam::TextArray(arr)) =>
          if arr.length() == 0 {
            Some(@driver.SqlValue::Bool(true))
          } else {
            match eval_pure_caller_expr(inner, input) {
              None => None
              Some(v) =>
                if v.is_null() {
                  Some(@driver.SqlValue::Null)
                } else {
                  match v {
                    @driver.SqlValue::Text(s) => {
                      let mut hit = false
                      for item in arr {
                        if item == s {
                          hit = true
                          break
                        }
                      }
                      Some(@driver.SqlValue::Bool(!hit))
                    }
                    _ => Some(@driver.SqlValue::Bool(true))
                  }
                }
            }
          }
        Some(ArrayParam::IntArray(arr)) =>
          if arr.length() == 0 {
            Some(@driver.SqlValue::Bool(true))
          } else {
            match eval_pure_caller_expr(inner, input) {
              None => None
              Some(v) =>
                if v.is_null() {
                  Some(@driver.SqlValue::Null)
                } else {
                  match v {
                    @driver.SqlValue::Int(n) => {
                      let mut hit = false
                      for item in arr {
                        if item == n {
                          hit = true
                          break
                        }
                      }
                      Some(@driver.SqlValue::Bool(!hit))
                    }
                    _ => Some(@driver.SqlValue::Bool(true))
                  }
                }
            }
          }
      }
    @ontology.Expr::StartsWith(expr=inner, prefix~) =>
      match
        (
          eval_pure_caller_expr(inner, input),
          eval_pure_caller_expr(prefix, input),
        ) {
        (Some(lv), Some(rv)) =>
          if lv.is_null() || rv.is_null() {
            Some(@driver.SqlValue::Null)
          } else {
            match (lv, rv) {
              (@driver.SqlValue::Text(s), @driver.SqlValue::Text(p)) =>
                Some(@driver.SqlValue::Bool(s.has_prefix(p)))
              _ => None
            }
          }
        _ => None
      }
  }
}

///|
/// Strictly parses and validates a JSON text payload for `ColumnValueType::Json`
/// parameters, optional filters, and Mode D `Expr::JsonObject` JSON-typed fields (`#72`):
/// - Rejects raw NUL bytes and unpaired UTF-16 surrogates (`string_has_invalid_pg_text`);
/// - Enforces RFC 8259 syntax, depth <= `@text.MAX_JSON_DEPTH` (256), and no duplicate keys
///   (`@text.parse_json_strict(..., preserve_number_repr=true)`);
/// - Rejects decoded NUL bytes and unpaired UTF-16 surrogates in strings/keys
///   (`json_has_invalid_pg_jsonb`, catching `\u0000` and `\uD800`..`\uDFFF` escapes);
/// - Enforces PostgreSQL 18 `numeric_in` boundaries (`json_text_has_invalid_pg_numeric`).
fn parse_and_validate_json_param_strict(
  s : String,
  name : String,
  context : String,
) -> @json.Json raise EngineError {
  if string_has_invalid_pg_text(s) {
    raise EngineError::InvalidParam(
      name~,
      reason="NUL byte or unpaired UTF-16 surrogate not allowed in Json parameter '\{name}' for '\{context}'",
    )
  }
  let parsed = @text.parse_json_strict(s, preserve_number_repr=true) catch {
    err =>
      raise EngineError::InvalidParam(
        name~,
        reason="invalid Json parameter '\{name}' for '\{context}': \{err.to_string()}",
      )
  }
  if json_has_invalid_pg_jsonb(parsed) || json_text_has_invalid_pg_numeric(s) {
    raise EngineError::InvalidParam(
      name~,
      reason="Json parameter '\{name}' violates PostgreSQL jsonb/numeric bounds or UTF-16 scalar rules for '\{context}'",
    )
  }
  parsed
}

///|
fn validate_json_sql_value_strict(
  val : @driver.SqlValue,
  name : String,
  required : Bool,
  context : String,
) -> Unit raise EngineError {
  match val {
    @driver.SqlValue::Null =>
      if required {
        raise EngineError::InvalidParam(
          name~,
          reason="required parameter missing or null for '\{context}'",
        )
      }
    @driver.SqlValue::Text(s) => {
      let _ = parse_and_validate_json_param_strict(s, name, context)
    }
    _ =>
      raise EngineError::InvalidParam(
        name~,
        reason="Json parameter '\{name}' must be supplied as Text (valid JSON) or Null for '\{context}'",
      )
  }
}

///|
/// Validates runtime scalar (`ColumnValueType::Json` strict RFC 8259 / depth / surrogate / NUL /
/// PG numeric bounds, `#72`) and `ArrayParam` payloads against declared `ColumnValueType`
/// (rejecting NUL bytes and unpaired UTF-16 surrogates via `string_has_invalid_pg_text`, `F-03`).
fn validate_declared_params_and_arrays(
  decls : ReadOnlyArray[@ontology.ParamDecl],
  params : Map[String, @driver.SqlValue],
  array_params : Map[String, ArrayParam],
  context : String,
) -> Unit raise EngineError {
  let decl_types : Map[String, @ontology.ColumnValueType] = Map([])
  for p in decls {
    decl_types[p.name] = p.value_type
    match p.value_type {
      @ontology.ColumnValueType::TextArray => {
        if params.contains(p.name) {
          raise EngineError::InvalidParam(
            name=p.name,
            reason="TextArray parameter '\{p.name}' must be supplied in array_params, not scalar params for '\{context}'",
          )
        }
        match array_params.get(p.name) {
          None =>
            if p.required {
              raise EngineError::InvalidParam(
                name=p.name,
                reason="required TextArray parameter missing for '\{context}'",
              )
            }
          Some(ArrayParam::TextArray(vals)) =>
            for s in vals {
              if string_has_invalid_pg_text(s) {
                raise EngineError::InvalidParam(
                  name=p.name,
                  reason="NUL byte or unpaired UTF-16 surrogate not allowed in TextArray parameter '\{p.name}'",
                )
              }
            }
          Some(ArrayParam::IntArray(_)) =>
            raise EngineError::InvalidParam(
              name=p.name,
              reason="parameter '\{p.name}' expects TextArray, got IntArray",
            )
        }
      }
      @ontology.ColumnValueType::IntArray => {
        if params.contains(p.name) {
          raise EngineError::InvalidParam(
            name=p.name,
            reason="IntArray parameter '\{p.name}' must be supplied in array_params, not scalar params for '\{context}'",
          )
        }
        match array_params.get(p.name) {
          None =>
            if p.required {
              raise EngineError::InvalidParam(
                name=p.name,
                reason="required IntArray parameter missing for '\{context}'",
              )
            }
          Some(ArrayParam::IntArray(_)) => ()
          Some(ArrayParam::TextArray(_)) =>
            raise EngineError::InvalidParam(
              name=p.name,
              reason="parameter '\{p.name}' expects IntArray, got TextArray",
            )
        }
      }
      @ontology.ColumnValueType::Json => {
        if array_params.contains(p.name) {
          raise EngineError::InvalidParam(
            name=p.name,
            reason="scalar parameter '\{p.name}' cannot be supplied in array_params for '\{context}'",
          )
        }
        match params.get(p.name) {
          None =>
            if p.required {
              raise EngineError::InvalidParam(
                name=p.name,
                reason="required parameter missing or null for '\{context}'",
              )
            }
          Some(v) =>
            validate_json_sql_value_strict(v, p.name, p.required, context)
        }
      }
      _ => {
        if array_params.contains(p.name) {
          raise EngineError::InvalidParam(
            name=p.name,
            reason="scalar parameter '\{p.name}' cannot be supplied in array_params for '\{context}'",
          )
        }
        if p.required {
          match params.get(p.name) {
            None | Some(@driver.SqlValue::Null) =>
              raise EngineError::InvalidParam(
                name=p.name,
                reason="required parameter missing or null for '\{context}'",
              )
            _ => ()
          }
        }
      }
    }
  }
  // Belt-and-suspenders: validate every `TextArray` element in `array_params` even if undeclared
  for k, ap in array_params {
    match ap {
      ArrayParam::TextArray(vals) =>
        for s in vals {
          if string_has_invalid_pg_text(s) {
            raise EngineError::InvalidParam(
              name=k,
              reason="NUL byte or unpaired UTF-16 surrogate not allowed in TextArray parameter '\{k}'",
            )
          }
        }
      ArrayParam::IntArray(_) => ()
    }
  }
  let _ = decl_types
}

///|
/// Five-state Kleene 3VL abstract domain for zero-SQL policy pre-evaluation (`R3-D-05`):
/// - `TriTrue` (`{T}`), `TriFalse` (`{F}`), `TriUnknown` (`{U}`): exact caller-only 3VL outcomes (`NOT U = U`);
/// - `TriNotTrue` (`{F, U}`): provably never `True` (e.g. `NULL AND row_pred`), so rejected at top-level
///   while `Not(TriNotTrue)` widens safely to `TriIndeterminate`;
/// - `TriIndeterminate` (`{T, F, U}`): row-dependent predicates that cannot be ruled out without SQL.
priv enum PreSqlTriBool {
  TriTrue
  TriFalse
  TriUnknown
  TriNotTrue
  TriIndeterminate
}

///|
fn eval_pre_sql_and(a : PreSqlTriBool, b : PreSqlTriBool) -> PreSqlTriBool {
  match (a, b) {
    (TriFalse, _) | (_, TriFalse) => TriFalse
    (TriTrue, TriTrue) => TriTrue
    (TriTrue, TriUnknown) | (TriUnknown, TriTrue) | (TriUnknown, TriUnknown) =>
      TriUnknown
    (TriNotTrue, _)
    | (_, TriNotTrue)
    | (TriUnknown, TriIndeterminate)
    | (TriIndeterminate, TriUnknown) => TriNotTrue
    _ => TriIndeterminate
  }
}

///|
fn eval_pre_sql_or(a : PreSqlTriBool, b : PreSqlTriBool) -> PreSqlTriBool {
  match (a, b) {
    (TriTrue, _) | (_, TriTrue) => TriTrue
    (TriFalse, TriFalse) => TriFalse
    (TriFalse, TriUnknown)
    | (TriUnknown, TriFalse)
    | (TriUnknown, TriUnknown) => TriUnknown
    (TriNotTrue, TriFalse)
    | (TriFalse, TriNotTrue)
    | (TriNotTrue, TriUnknown)
    | (TriUnknown, TriNotTrue)
    | (TriNotTrue, TriNotTrue) => TriNotTrue
    _ => TriIndeterminate
  }
}

///|
fn eval_pre_sql_not(v : PreSqlTriBool) -> PreSqlTriBool {
  match v {
    TriTrue => TriFalse
    TriFalse => TriTrue
    TriUnknown => TriUnknown
    TriNotTrue | TriIndeterminate => TriIndeterminate
  }
}

///|
fn eval_predicate_expr_pre_sql(
  expr : @ontology.Expr,
  input : QueryInput,
) -> PreSqlTriBool {
  match expr {
    @ontology.Expr::Binary(@ontology.BinaryOp::And, a, b) =>
      eval_pre_sql_and(
        eval_predicate_expr_pre_sql(a, input),
        eval_predicate_expr_pre_sql(b, input),
      )
    @ontology.Expr::Binary(@ontology.BinaryOp::Or, a, b) =>
      eval_pre_sql_or(
        eval_predicate_expr_pre_sql(a, input),
        eval_predicate_expr_pre_sql(b, input),
      )
    @ontology.Expr::Unary(@ontology.UnaryOp::Not, inner) =>
      eval_pre_sql_not(eval_predicate_expr_pre_sql(inner, input))
    _ =>
      match eval_pure_caller_expr(expr, input) {
        Some(@driver.SqlValue::Bool(true)) => TriTrue
        Some(@driver.SqlValue::Bool(false)) => TriFalse
        Some(@driver.SqlValue::Null) => TriUnknown
        Some(_) => TriFalse
        None => TriIndeterminate
      }
  }
}

///|
fn expr_references_caller_pre_sql(expr : @ontology.Expr) -> Bool {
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
      expr_references_caller_pre_sql(row_id_expr)
    @ontology.Expr::Unary(_, inner) => expr_references_caller_pre_sql(inner)
    @ontology.Expr::Binary(_, lhs, rhs) =>
      expr_references_caller_pre_sql(lhs) || expr_references_caller_pre_sql(rhs)
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) =>
      expr_references_caller_pre_sql(cond) ||
      expr_references_caller_pre_sql(then_expr) ||
      expr_references_caller_pre_sql(else_expr)
    @ontology.Expr::VisibleOr(col_expr~, fallback~) =>
      expr_references_caller_pre_sql(col_expr) ||
      expr_references_caller_pre_sql(fallback)
    @ontology.Expr::RoundDiv(lhs~, rhs~, ..) =>
      expr_references_caller_pre_sql(lhs) || expr_references_caller_pre_sql(rhs)
    @ontology.Expr::JsonObject(fields~) => {
      for kv in fields {
        if expr_references_caller_pre_sql(kv.1) {
          return true
        }
      }
      false
    }
    @ontology.Expr::InParam(expr~, ..)
    | @ontology.Expr::NotInParam(expr~, ..) =>
      expr_references_caller_pre_sql(expr)
    @ontology.Expr::StartsWith(expr~, prefix~) =>
      expr_references_caller_pre_sql(expr) ||
      expr_references_caller_pre_sql(prefix)
  }
}

///|
fn policy_expr_references_caller_pre_sql(
  pe : @ontology.PolicyExpr,
  onlyby_param_map~ : Map[String, String] = Map([]),
  strict_onlyby_map~ : Bool = true,
) -> Bool {
  match pe {
    @ontology.PolicyExpr::AllowAll
    | @ontology.PolicyExpr::DenyAll
    | @ontology.PolicyExpr::OnlyToExclude => false
    @ontology.PolicyExpr::Predicate(expr) =>
      expr_references_caller_pre_sql(expr)
    @ontology.PolicyExpr::IsLive(subject_expr~, ..)
    | @ontology.PolicyExpr::IsLiveEntity(subject_expr~, ..) =>
      expr_references_caller_pre_sql(subject_expr)
    @ontology.PolicyExpr::OnlyBy(col~) => {
      let resolved_param : String? = match onlyby_param_map.get(col) {
        Some(p) => Some(p)
        None => if strict_onlyby_map { None } else { Some(col) }
      }
      resolved_param == Some("__caller_id")
    }
    @ontology.PolicyExpr::Has(predicate~, ..) =>
      policy_expr_references_caller_pre_sql(
        predicate,
        onlyby_param_map~,
        strict_onlyby_map~,
      )
    @ontology.PolicyExpr::And(a, b) | @ontology.PolicyExpr::Or(a, b) =>
      policy_expr_references_caller_pre_sql(
        a,
        onlyby_param_map~,
        strict_onlyby_map~,
      ) ||
      policy_expr_references_caller_pre_sql(
        b,
        onlyby_param_map~,
        strict_onlyby_map~,
      )
    @ontology.PolicyExpr::Not(inner) =>
      policy_expr_references_caller_pre_sql(
        inner,
        onlyby_param_map~,
        strict_onlyby_map~,
      )
  }
}

///|
/// Statically evaluates whether a `PolicyExpr` is definitely `False`, `Unknown` (`NULL`), or
/// `NotTrue` (`{False, Unknown}`) for the current caller BEFORE touching any database row
/// (`sql_count == 0`, `D-09.2` Q12, `R3-D-05`, Plan 2A).
fn eval_policy_branch_for_caller_pre_sql(
  pe : @ontology.PolicyExpr,
  input : QueryInput,
  onlyby_param_map~ : Map[String, String] = Map([]),
) -> PreSqlTriBool {
  match pe {
    @ontology.PolicyExpr::AllowAll => TriTrue
    @ontology.PolicyExpr::DenyAll => TriFalse
    @ontology.PolicyExpr::OnlyToExclude => TriUnknown
    @ontology.PolicyExpr::OnlyBy(..) => TriIndeterminate
    @ontology.PolicyExpr::Has(predicate~, ..) =>
      if input.caller_id is None &&
        policy_expr_references_caller_pre_sql(
          predicate,
          onlyby_param_map~,
          strict_onlyby_map=true,
        ) {
        match
          eval_policy_branch_for_caller_pre_sql(
            predicate,
            input,
            onlyby_param_map~,
          ) {
          TriFalse | TriUnknown | TriNotTrue => TriUnknown
          TriTrue | TriIndeterminate => TriIndeterminate
        }
      } else {
        TriIndeterminate
      }
    @ontology.PolicyExpr::IsLive(subject_expr~, ..)
    | @ontology.PolicyExpr::IsLiveEntity(subject_expr~, ..) =>
      match eval_pure_caller_expr(subject_expr, input) {
        Some(@driver.SqlValue::Null) => TriUnknown
        _ => TriIndeterminate
      }
    @ontology.PolicyExpr::Predicate(expr) =>
      eval_predicate_expr_pre_sql(expr, input)
    @ontology.PolicyExpr::And(a, b) =>
      eval_pre_sql_and(
        eval_policy_branch_for_caller_pre_sql(a, input, onlyby_param_map~),
        eval_policy_branch_for_caller_pre_sql(b, input, onlyby_param_map~),
      )
    @ontology.PolicyExpr::Or(a, b) =>
      eval_pre_sql_or(
        eval_policy_branch_for_caller_pre_sql(a, input, onlyby_param_map~),
        eval_policy_branch_for_caller_pre_sql(b, input, onlyby_param_map~),
      )
    @ontology.PolicyExpr::Not(inner) =>
      eval_pre_sql_not(
        eval_policy_branch_for_caller_pre_sql(inner, input, onlyby_param_map~),
      )
  }
}

///|
/// Checks whether `col` on `entity` is authorized for runtime optional filtering or
/// caller-chosen sorting BEFORE touching any table row (`sql_count == 0`, `D-09.2` Q12).
/// Rejects unknown columns, `Secret` columns, `CountOnly` entities, and any column not
/// authorized across the caller's potentially-active policy branches -> `FilterNotAllowed`.
fn Engine::authorize_optional_query_col_pre_sql(
  self : Engine,
  entity : String,
  cqp : @plan.CompiledQueryPlan,
  col : String,
  input : QueryInput,
) -> @ontology.ColumnValueType raise EngineError {
  if cqp.is_count_only {
    raise EngineError::FilterNotAllowed(col~)
  }
  if col == "id" {
    return @ontology.ColumnValueType::Text
  }
  let cr = @ontology.ColRef::new(entity, col)
  let cty = match self.entity_map.get(entity) {
    None => raise EngineError::FilterNotAllowed(col~)
    Some(spec) => {
      let mut found : @ontology.ColumnDecl? = None
      for c in spec.columns() {
        if c.name == col {
          found = Some(c)
          break
        }
      }
      match found {
        None => raise EngineError::FilterNotAllowed(col~)
        Some(cdecl) => {
          match cdecl.sensitivity {
            @ontology.FieldSensitivity::Secret
            | @ontology.FieldSensitivity::SecretPersonal(..) =>
              raise EngineError::FilterNotAllowed(col~)
            @ontology.FieldSensitivity::Public
            | @ontology.FieldSensitivity::Personal(..) => ()
          }
          cdecl.value_type
        }
      }
    }
  }

  // Evaluate caller-active policies with ZERO SQL (`sql_count == 0`):
  // Keep every Allow/OnlyBy policy whose predicate is NOT provably `false` for this caller.
  let onlyby_param_map : Map[String, String] = Map([])
  for pair in cqp.onlyby_param_bindings {
    onlyby_param_map[pair.0] = pair.1
  }
  let active_allow : Array[@ontology.PolicySpec] = []
  let mut has_any_allow_policy = false
  for pol in cqp.applicable_policies {
    match pol.mode {
      @ontology.PolicyMode::Allow | @ontology.PolicyMode::OnlyBy(..) => {
        has_any_allow_policy = true
        match
          eval_policy_branch_for_caller_pre_sql(
            pol.predicate,
            input,
            onlyby_param_map~,
          ) {
          TriFalse | TriUnknown | TriNotTrue => ()
          TriTrue | TriIndeterminate => active_allow.push(pol)
        }
      }
      @ontology.PolicyMode::CountOnly | @ontology.PolicyMode::OnlyToExclude =>
        ()
    }
  }
  if has_any_allow_policy {
    if active_allow.length() == 0 {
      raise EngineError::FilterNotAllowed(col~)
    }
    let mut any_shows_restricted = false
    for pol in active_allow {
      if pol.shows_cols.length() > 0 {
        any_shows_restricted = true
        break
      }
    }
    if any_shows_restricted {
      // Column MUST be present in the intersection of `shows_cols` of all active allow policies
      for pol in active_allow {
        if pol.shows_cols.length() == 0 {
          continue
        }
        let mut allowed = false
        for sc in pol.shows_cols {
          if sc == col {
            allowed = true
            break
          }
        }
        if !allowed {
          raise EngineError::FilterNotAllowed(col~)
        }
      }
    }
  }
  let _ = cr
  cty
}

///|
fn Engine::compile_and_bind_query(
  self : Engine,
  query_name : String,
  input : QueryInput,
) -> (
  @sql_compiler.CompiledReadQuery,
  Array[@driver.SqlValue],
  @ontology.QuerySpec,
  @plan.CompiledQueryPlan,
) raise EngineError {
  let q = match self.plan.query_spec(query_name) {
    Some(spec) => spec
    None => raise EngineError::UnknownQuery(name=query_name)
  }
  let cqp = match self.plan.compiled_query(query_name) {
    Some(cp) => cp
    None => raise EngineError::UnknownQuery(name=query_name)
  }

  // Q9 runtime belt-and-suspenders: CountOnly queries forbid cursor tokens, limit, and offset pagination (sql_count == 0)
  if cqp.is_count_only {
    if input.cursor is Some(_) {
      raise EngineError::InvalidCursor(
        reason="CountOnly query '\{query_name}' forbids cursor pagination (Q9)",
      )
    }
    if input.limit_override is Some(_) {
      raise EngineError::InvalidParam(
        name="limit",
        reason="CountOnly query '\{query_name}' forbids limit pagination (Q9)",
      )
    }
    if input.offset is Some(_) {
      raise EngineError::InvalidParam(
        name="offset",
        reason="CountOnly query '\{query_name}' forbids offset pagination (Q9)",
      )
    }
  }
  // F-03: Validate `offset` (`>= 0`, mutually exclusive with `cursor`, sql_count == 0)
  match input.offset {
    Some(off) => {
      if off < 0 {
        raise EngineError::InvalidParam(
          name="offset",
          reason="query offset must be >= 0",
        )
      }
      if input.cursor is Some(_) {
        raise EngineError::InvalidParam(
          name="offset",
          reason="query offset and cursor pagination are mutually exclusive for '\{query_name}'",
        )
      }
    }
    None => ()
  }
  // D-03: Nearest and GROUP BY / aggregate queries do not support keyset cursor pagination (sql_count == 0)
  if input.cursor is Some(_) {
    if q.nearest is Some(_) {
      raise EngineError::InvalidCursor(
        reason="Nearest query '\{query_name}' does not support keyset cursor pagination",
      )
    }
    if q.group_by.length() > 0 || q.aggregates.length() > 0 {
      raise EngineError::InvalidCursor(
        reason="GROUP BY / aggregate query '\{query_name}' does not support keyset cursor pagination",
      )
    }
  }

  // Q12: Validate optional runtime filters and caller-chosen sort columns BEFORE touching any
  // table row (`sql_count == 0`, zero existence oracle!).
  let opt_filter_cols : Array[(String, @ontology.ColumnValueType)] = []
  let opt_filter_names : Array[String] = []
  for k, _ in input.optional_filters {
    opt_filter_names.push(k)
  }
  opt_filter_names.sort_by(String::lexical_compare)
  for col in opt_filter_names {
    let cty = self.authorize_optional_query_col_pre_sql(
      q.entity,
      cqp,
      col,
      input,
    )
    if cty == @ontology.ColumnValueType::Json {
      match input.optional_filters.get(col) {
        Some(v) => validate_json_sql_value_strict(v, col, false, query_name)
        None => ()
      }
    }
    opt_filter_cols.push((col, cty))
  }
  let order_by_override : ReadOnlyArray[(String, @ontology.SortDir)]? = if input.optional_order_by.length() >
    0 {
    for ob in input.optional_order_by {
      let _ = self.authorize_optional_query_col_pre_sql(
        q.entity,
        cqp,
        ob.0,
        input,
      )
    }
    Some(ReadOnlyArray::from_array(input.optional_order_by))
  } else {
    None
  }

  // Validate required scalar & array query parameters (`F-03`), OnlyBy non-null credential binding (Q6), & limit_override > 0
  validate_declared_params_and_arrays(
    q.params,
    input.params,
    input.array_params,
    query_name,
  )
  // Q6 + DEF-C40-04: Enforce non-null `OnlyBy` credential parameter ONLY when no disjunctive
  // non-OnlyBy `Allow` branch exists, using the exact resolved parameter name from `CompiledQueryPlan`.
  if !cqp.has_non_onlyby_allow {
    let ob_map : Map[String, String] = Map([])
    for pair in cqp.onlyby_param_bindings {
      ob_map[pair.0] = pair.1
    }
    for pol in cqp.applicable_policies {
      match pol.mode {
        @ontology.PolicyMode::OnlyBy(col~) => {
          let pname = ob_map.get(col).unwrap_or(col)
          match input.params.get(pname) {
            None | Some(@driver.SqlValue::Null) =>
              raise EngineError::InvalidParam(
                name=pname,
                reason="OnlyBy credential parameter '\{pname}' (for column '\{col}') must be provided and non-null (Q6)",
              )
            _ => ()
          }
        }
        @ontology.PolicyMode::Allow
        | @ontology.PolicyMode::OnlyToExclude
        | @ontology.PolicyMode::CountOnly => ()
      }
    }
  }
  match input.limit_override {
    Some(lim) =>
      if lim <= 0 {
        raise EngineError::InvalidParam(
          name="limit",
          reason="query limit must be > 0",
        )
      }
    None => ()
  }

  // D-03: Mirror `query_sql.mbt` to compute `expected_anchor_only` & `expected_order_cols`,
  // and strictly validate `cur.anchor_only`, column names/order, and 1-to-1 `SqlValue` types.
  let mut override_has_personal = false
  match order_by_override {
    Some(ov) =>
      match self.entity_map.get(q.entity) {
        Some(spec) =>
          for ob in ov {
            for c in spec.columns() {
              if c.name == ob.0 {
                match c.sensitivity {
                  @ontology.FieldSensitivity::Personal(..)
                  | @ontology.FieldSensitivity::SecretPersonal(..) =>
                    override_has_personal = true
                  @ontology.FieldSensitivity::Public
                  | @ontology.FieldSensitivity::Secret => ()
                }
              }
            }
          }
        None => ()
      }
    None => ()
  }
  let expected_anchor_only = cqp.cursor_fallback_to_immutable_anchor ||
    override_has_personal
  let base_order = match order_by_override {
    Some(ov) => ov
    None => cqp.effective_order_by
  }
  let expected_order_cols : Array[String] = []
  if !expected_anchor_only {
    for ob in base_order {
      if ob.0 != "id" {
        expected_order_cols.push(ob.0)
      }
    }
  }
  let cursor_null_mask : ReadOnlyArray[Bool]? = match input.cursor {
    None => None
    Some(cur) => {
      if string_has_invalid_pg_text(cur.anchor_id) {
        raise EngineError::InvalidCursor(
          reason="NUL byte or unpaired UTF-16 surrogate not allowed in cursor anchor_id",
        )
      }
      if cur.anchor_only != expected_anchor_only {
        raise EngineError::InvalidCursor(
          reason="cursor anchor_only (\{cur.anchor_only}) does not match query '\{query_name}' expected anchor_only (\{expected_anchor_only})",
        )
      }
      if expected_anchor_only {
        let valid_anchor_vals = cur.values.length() == 0 ||
          (
            cur.values.length() == 1 &&
            cur.values[0].0 == "_erased" &&
            cur.values[0].1 is @driver.SqlValue::Bool(_)
          )
        if !valid_anchor_vals {
          raise EngineError::InvalidCursor(
            reason="invalid anchor_only cursor values shape for query '\{query_name}'",
          )
        }
        Some(ReadOnlyArray::from_array([]))
      } else {
        if cur.values.length() != expected_order_cols.length() {
          raise EngineError::InvalidCursor(
            reason="cursor has \{cur.values.length()} sort values, expected \{expected_order_cols.length()} for query '\{query_name}'",
          )
        }
        let col_meta : Map[String, (@ontology.ColumnValueType, Bool)] = Map([])
        col_meta["_version"] = (@ontology.ColumnValueType::Int64, false)
        match self.entity_map.get(q.entity) {
          Some(spec) =>
            for c in spec.columns() {
              col_meta[c.name] = (c.value_type, c.nullable)
            }
          None => ()
        }
        let mask : Array[Bool] = []
        for i = 0; i < expected_order_cols.length(); i = i + 1 {
          let exp_col = expected_order_cols[i]
          let (act_col, act_val) = cur.values[i]
          if act_col != exp_col {
            raise EngineError::InvalidCursor(
              reason="cursor column at index \{i} is '\{act_col}', expected '\{exp_col}' for query '\{query_name}'",
            )
          }
          match col_meta.get(exp_col) {
            Some((cty, nullable)) =>
              validate_cursor_value_matches_type(
                act_val, exp_col, cty, nullable,
              )
            None =>
              raise EngineError::InvalidCursor(
                reason="unknown sort column '\{exp_col}' in cursor for query '\{query_name}'",
              )
          }
          mask.push(act_val == @driver.SqlValue::Null)
        }
        Some(ReadOnlyArray::from_array(mask))
      }
    }
  }

  let compiled = @sql_compiler.compile_read_query(
    self.plan,
    q,
    cqp,
    cursor_null_mask~,
    limit_override=input.limit_override,
    offset=input.offset,
    optional_eq_filters=ReadOnlyArray::from_array(opt_filter_cols),
    order_by_override~,
  )

  // Bind every slot in exact `$1..$k` order produced by `compile_read_query`
  let bound : Array[@driver.SqlValue] = []
  for b in compiled.bindings {
    match b {
      @sql_compiler.QueryParamBinding::UserParam(name~, value_type~) =>
        match value_type {
          @ontology.ColumnValueType::TextArray =>
            match input.array_params.get(name) {
              Some(ArrayParam::TextArray(vals)) =>
                bound.push(
                  @driver.SqlValue::Text(encode_pg_text_ro_array(vals)),
                )
              None => bound.push(@driver.SqlValue::Null)
              Some(ArrayParam::IntArray(_)) =>
                raise EngineError::InvalidParam(
                  name~,
                  reason="parameter '\{name}' expects TextArray, got IntArray",
                )
            }
          @ontology.ColumnValueType::IntArray =>
            match input.array_params.get(name) {
              Some(ArrayParam::IntArray(vals)) =>
                bound.push(
                  @driver.SqlValue::Text(encode_pg_int64_ro_array(vals)),
                )
              None => bound.push(@driver.SqlValue::Null)
              Some(ArrayParam::TextArray(_)) =>
                raise EngineError::InvalidParam(
                  name~,
                  reason="parameter '\{name}' expects IntArray, got TextArray",
                )
            }
          _ =>
            bound.push(input.params.get(name).unwrap_or(@driver.SqlValue::Null))
        }
      @sql_compiler.QueryParamBinding::OptionalFilterParam(col~, ..) =>
        bound.push(
          input.optional_filters.get(col).unwrap_or(@driver.SqlValue::Null),
        )
      @sql_compiler.QueryParamBinding::CallerId =>
        match input.caller_id {
          Some(cid) => bound.push(@driver.SqlValue::Text(cid))
          None => bound.push(@driver.SqlValue::Null)
        }
      @sql_compiler.QueryParamBinding::NowMs =>
        bound.push(@driver.SqlValue::Int(input.now_ms))
      @sql_compiler.QueryParamBinding::CursorCol(col_index~, ..) =>
        match input.cursor {
          Some(cur) =>
            if col_index >= 0 && col_index < cur.values.length() {
              bound.push(cur.values[col_index].1)
            } else {
              raise EngineError::InvalidCursor(
                reason="cursor column index \{col_index} out of bounds",
              )
            }
          None =>
            raise EngineError::InvalidCursor(
              reason="CursorCol binding without cursor",
            )
        }
      @sql_compiler.QueryParamBinding::CursorAnchorId =>
        match input.cursor {
          Some(cur) => bound.push(@driver.SqlValue::Text(cur.anchor_id))
          None =>
            raise EngineError::InvalidCursor(
              reason="CursorAnchorId binding without cursor",
            )
        }
      @sql_compiler.QueryParamBinding::QueryLimit(default_limit~) => {
        let lim = input.limit_override.unwrap_or(default_limit)
        if lim <= 0 {
          raise EngineError::InvalidParam(
            name="limit",
            reason="query limit must be > 0",
          )
        }
        bound.push(@driver.SqlValue::Int(lim.to_int64()))
      }
      @sql_compiler.QueryParamBinding::QueryOffset(offset~) =>
        bound.push(@driver.SqlValue::Int(offset.to_int64()))
      @sql_compiler.QueryParamBinding::NearestVector(param_name~) =>
        match input.params.get(param_name) {
          Some(@driver.SqlValue::Text(vtxt)) =>
            bound.push(@driver.SqlValue::Text(vtxt))
          _ =>
            raise EngineError::InvalidParam(
              name=param_name,
              reason="Nearest query requires Text vector parameter '\{param_name}' (e.g. \"[0.1,0.2,...]\")",
            )
        }
      @sql_compiler.QueryParamBinding::NearestAnnK(ann_k~) => {
        if ann_k <= 0L {
          raise EngineError::InvalidParam(
            name="ann_k",
            reason="Nearest query ann_k must be > 0",
          )
        }
        bound.push(@driver.SqlValue::Int(ann_k))
      }
      @sql_compiler.QueryParamBinding::NearestLimit(limit~) => {
        if limit <= 0 {
          raise EngineError::InvalidParam(
            name="limit",
            reason="Nearest query limit must be > 0",
          )
        }
        bound.push(@driver.SqlValue::Int(limit.to_int64()))
      }
    }
  }

  (compiled, bound, q, cqp)
}

///|
/// Compiles a read query and returns its exact `SqlPlanOp` and bound parameter array
/// without executing it (useful for `EXPLAIN (COSTS OFF)` and `PlanOpTag` verification).
pub fn Engine::compile_query_sql(
  self : Engine,
  query_name : String,
  input~ : QueryInput = QueryInput::new(),
) -> (@sql_compiler.SqlPlanOp, Array[@driver.SqlValue]) raise EngineError {
  let (compiled, bound, _, _) = self.compile_and_bind_query(query_name, input)
  (compiled.op, bound)
}

///|
/// Executes a declarative read-only query as a single parameterized `WITH ... SELECT`
/// directly on the non-transactional read connection (`tx_attempts == 0`,
/// `committed_tx == 0`, `sql_count == 1`, zero `_Change_` writes, `D-07.1..2`).
pub async fn Engine::query(
  self : Engine,
  query_name : String,
  input~ : QueryInput = QueryInput::new(),
) -> QueryResult raise EngineError {
  let (compiled, bound, q, cqp) = self.compile_and_bind_query(query_name, input)
  let raw_rows = self.driver.query(compiled.sql, bound) catch {
    err => raise map_non_tx_driver_error(err)
  }

  let out_count = compiled.output_cols.length()
  let out_rows : Array[ReadOnlyArray[(String, @driver.SqlValue)]] = []
  let mut last_cursor : KeysetCursor? = None

  for r_idx = 0; r_idx < raw_rows.length(); r_idx = r_idx + 1 {
    let r = raw_rows[r_idx]
    let pairs : Array[(String, @driver.SqlValue)] = []
    let limit_cols = if out_count <= r.values.length() {
      out_count
    } else {
      r.values.length()
    }
    for i = 0; i < limit_cols; i = i + 1 {
      pairs.push((compiled.output_cols[i], r.values[i]))
    }
    out_rows.push(ReadOnlyArray::from_array(pairs))

    // Construct next cursor from hidden `_cur_0 .. _cur_{m-1}, _cur_id[, _cur_erased]`
    // Never emit a cursor on CountOnly queries (`D-09.2` Q9).
    if !cqp.is_count_only &&
      r_idx == raw_rows.length() - 1 &&
      compiled.cursor_hidden_cols > 0 {
      let cur_vals : Array[(String, @driver.SqlValue)] = []
      let m = compiled.cursor_col_names.length()
      for i = 0; i < m; i = i + 1 {
        let v = r.get_at(out_count + i).unwrap_or(@driver.SqlValue::Null)
        cur_vals.push((compiled.cursor_col_names[i], v))
      }
      let anchor_id = match r.get_at(out_count + m) {
        Some(@driver.SqlValue::Text(s)) => s
        _ => ""
      }
      // Q13: Under Personal sort column fallback (`anchor_only`), preserve `(id, _erased)` anchor
      if compiled.cursor_has_erased {
        let erased_val = r
          .get_at(out_count + m + 1)
          .unwrap_or(@driver.SqlValue::Bool(false))
        cur_vals.push(("_erased", erased_val))
      }
      last_cursor = Some({
        values: ReadOnlyArray::from_array(cur_vals),
        anchor_id,
        anchor_only: compiled.anchor_only,
      })
    }
  }

  let eff_limit : Int32? = match input.limit_override {
    Some(l) => Some(l)
    None => q.limit
  }
  let next_cursor : KeysetCursor? = if cqp.is_count_only {
    None
  } else {
    match eff_limit {
      Some(lim) =>
        if out_rows.length() == lim && compiled.cursor_hidden_cols > 0 {
          last_cursor
        } else {
          None
        }
      None => None
    }
  }

  self.record_executed_op_tag(compiled.op.op_tag())
  {
    rows: ReadOnlyArray::from_array(out_rows),
    next_cursor,
    compiled_sql: compiled.sql,
    op_tag: compiled.op.op_tag(),
  }
}
