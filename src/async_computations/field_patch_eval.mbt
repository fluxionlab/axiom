///|
/// Pure evaluation context for `@core.FieldPatchExpr` and `@core.ScalarExpr`.
priv struct PatchEvalContext {
  host_fields : Map[String, @driver.SqlValue]
  now_ms : Int64
  outcome_fields : Map[String, @driver.SqlValue]
  outcome_json : Json?
  event_fields : Map[String, @driver.SqlValue]
  event_json : Json?
}

///|
fn PatchEvalContext::new(
  host_fields : Map[String, @driver.SqlValue],
  now_ms : Int64,
  outcome_fields~ : Map[String, @driver.SqlValue] = Map([]),
  outcome_json~ : Json? = None,
  event_fields~ : Map[String, @driver.SqlValue] = Map([]),
  event_json~ : Json? = None,
) -> PatchEvalContext {
  {
    host_fields,
    now_ms,
    outcome_fields,
    outcome_json,
    event_fields,
    event_json,
  }
}

///|
/// The value of an `Int` expression, unless no `Int` column holds it.
fn patch_int(
  what : String,
  value : Int64?,
) -> @driver.SqlValue raise AsyncError {
  match value {
    Some(n) => @driver.SqlValue::Int(n)
    None =>
      raise AsyncError::InvalidConfiguration("integer overflow in " + what)
  }
}

///|
fn int64_of_double_checked(
  number : Double,
  what : String,
) -> Int64 raise AsyncError {
  match @exact_int.from_double(number) {
    Some(n) => n
    None =>
      raise AsyncError::InvalidConfiguration(
        what + " requires an exact Int64, got " + number.to_string(),
      )
  }
}

///|
fn int64_of_decimal_checked(
  number : @core.DecimalValue,
  what : String,
) -> Int64 raise AsyncError {
  let exact = number.normalize()
  match
    (if exact.scale == 0 {
      @exact_int.from_text(exact.to_string())
    } else {
      None
    }) {
    Some(n) => n
    None =>
      raise AsyncError::InvalidConfiguration(
        what + " requires an exact Int64, got " + number.to_string(),
      )
  }
}

///|
fn parse_int64_str_checked(raw : String) -> Int64 raise AsyncError {
  match @exact_int.from_text(raw.trim().to_owned()) {
    Some(n) => n
    None =>
      raise AsyncError::InvalidConfiguration(
        "cannot parse '" + raw + "' as Int64",
      )
  }
}

///|
fn parse_double_str_checked(raw : String) -> Double raise AsyncError {
  let parsed = @text.parse_json(raw.trim().to_owned()) catch {
    _ =>
      raise AsyncError::InvalidConfiguration(
        "cannot parse '" + raw + "' as Float",
      )
  }
  match parsed {
    Number(n, ..) => n
    _ =>
      raise AsyncError::InvalidConfiguration(
        "cannot parse '" + raw + "' as Float",
      )
  }
}

///|
fn decimal_error_message(err : @core.DecimalError) -> String {
  match err {
    @core.DecimalError::InvalidFormat(input~, detail~) =>
      "InvalidFormat(" + input + "): " + detail
    @core.DecimalError::InvalidScale(scale~, detail~) =>
      "InvalidScale(" + scale.to_string() + "): " + detail
    @core.DecimalError::DivisionByZero => "DivisionByZero"
    @core.DecimalError::PrecisionOverflow(detail~) =>
      "PrecisionOverflow: " + detail
  }
}

///|
fn async_error_message(err : AsyncError) -> String {
  match err {
    AsyncError::UnknownComputation(s) => "UnknownComputation(" + s + ")"
    AsyncError::DuplicateComputation(s) => "DuplicateComputation(" + s + ")"
    AsyncError::InvalidConfiguration(s) => "InvalidConfiguration(" + s + ")"
    AsyncError::InvalidCleanupStatus(_) => "InvalidCleanupStatus"
    AsyncError::MaintenanceFailed(operation~, ..) =>
      "MaintenanceFailed(" + operation + ")"
    AsyncError::Runtime(r) => "Runtime(" + Debug::to_repr(r).to_string() + ")"
    AsyncError::Storage(s) => "Storage(" + Debug::to_repr(s).to_string() + ")"
    AsyncError::Driver(d) => "Driver(" + Debug::to_repr(d).to_string() + ")"
  }
}

///|
/// Normalizes any finite fixed-point or scientific-notation numeric string
/// (e.g. `"1e-7"`, `"-2.5E-6"`, `"1.25e+3"`, `"1e21"`, `"42.50"`) into a canonical
/// fixed-point decimal string accepted by `@core.DecimalValue::from_string`.
fn normalize_scientific_decimal_string(raw : String) -> String raise AsyncError {
  let trimmed = raw.trim().to_owned()
  let chars = trimmed.to_array()
  let len = chars.length()
  if len == 0 {
    raise AsyncError::InvalidConfiguration(
      "cannot parse empty string as Decimal",
    )
  }
  let mut idx = 0
  let mut neg = false
  if chars[0] == '-' {
    neg = true
    idx = 1
  } else if chars[0] == '+' {
    idx = 1
  }
  if idx >= len {
    raise AsyncError::InvalidConfiguration(
      "invalid decimal literal '" + raw + "'",
    )
  }
  let digits : Array[Char] = []
  let mut seen_dot = false
  let mut int_digits = 0
  let mut frac_digits = 0
  let mut exp_start = -1
  while idx < len {
    let c = chars[idx]
    if c == 'e' || c == 'E' {
      exp_start = idx + 1
      break
    } else if c == '.' {
      if seen_dot {
        raise AsyncError::InvalidConfiguration(
          "multiple decimal points in '" + raw + "'",
        )
      }
      seen_dot = true
    } else if c >= '0' && c <= '9' {
      digits.push(c)
      if seen_dot {
        frac_digits = frac_digits + 1
      } else {
        int_digits = int_digits + 1
      }
    } else {
      raise AsyncError::InvalidConfiguration(
        "invalid character in decimal literal '" + raw + "'",
      )
    }
    idx = idx + 1
  }
  if digits.length() == 0 {
    raise AsyncError::InvalidConfiguration(
      "decimal literal '" + raw + "' has no digits",
    )
  }
  if seen_dot && frac_digits == 0 && exp_start < 0 {
    raise AsyncError::InvalidConfiguration(
      "decimal literal '" + raw + "' cannot end with '.'",
    )
  }
  let mut exp : Int32 = 0
  if exp_start >= 0 {
    if exp_start >= len {
      raise AsyncError::InvalidConfiguration(
        "empty exponent in decimal literal '" + raw + "'",
      )
    }
    let mut ei = exp_start
    let mut exp_neg = false
    if chars[ei] == '-' {
      exp_neg = true
      ei = ei + 1
    } else if chars[ei] == '+' {
      ei = ei + 1
    }
    if ei >= len {
      raise AsyncError::InvalidConfiguration(
        "invalid exponent in decimal literal '" + raw + "'",
      )
    }
    let mut exp_mag : Int32 = 0
    while ei < len {
      let ec = chars[ei]
      if ec < '0' || ec > '9' {
        raise AsyncError::InvalidConfiguration(
          "invalid exponent digit in decimal literal '" + raw + "'",
        )
      }
      exp_mag = exp_mag * 10 + (ec.to_int() - '0'.to_int())
      if exp_mag > 1000 {
        raise AsyncError::InvalidConfiguration(
          "decimal exponent out of range in '" + raw + "'",
        )
      }
      ei = ei + 1
    }
    exp = if exp_neg { -exp_mag } else { exp_mag }
  }
  // If no exponent was present, preserve exact fixed-point formatting (including trailing scale zeros)
  if exp_start < 0 {
    let buf = StringBuilder()
    if neg {
      buf.write_char('-')
    }
    if int_digits == 0 {
      buf.write_char('0')
    } else {
      for i = 0; i < int_digits; i = i + 1 {
        buf.write_char(digits[i])
      }
    }
    if frac_digits > 0 {
      buf.write_char('.')
      for i = int_digits; i < digits.length(); i = i + 1 {
        buf.write_char(digits[i])
      }
    }
    return buf.to_string()
  }
  // Expand scientific notation to exact fixed-point string
  let mut first_nz = 0
  while first_nz < digits.length() && digits[first_nz] == '0' {
    first_nz = first_nz + 1
  }
  if first_nz >= digits.length() {
    return "0"
  }
  let mut last_nz = digits.length() - 1
  while last_nz > first_nz && digits[last_nz] == '0' {
    last_nz = last_nz - 1
  }
  let sig_len = last_nz - first_nz + 1
  let point_pos = int_digits - first_nz + exp
  let buf = StringBuilder()
  if neg {
    buf.write_char('-')
  }
  if point_pos <= 0 {
    buf.write_string("0.")
    for _z = 0; _z < -point_pos; _z = _z + 1 {
      buf.write_char('0')
    }
    for i = first_nz; i <= last_nz; i = i + 1 {
      buf.write_char(digits[i])
    }
  } else if point_pos >= sig_len {
    for i = first_nz; i <= last_nz; i = i + 1 {
      buf.write_char(digits[i])
    }
    for _z = 0; _z < point_pos - sig_len; _z = _z + 1 {
      buf.write_char('0')
    }
  } else {
    for i = 0; i < point_pos; i = i + 1 {
      buf.write_char(digits[first_nz + i])
    }
    buf.write_char('.')
    for i = point_pos; i < sig_len; i = i + 1 {
      buf.write_char(digits[first_nz + i])
    }
  }
  buf.to_string()
}

///|
fn decimal_from_string_flexible(
  raw : String,
  context : String,
) -> @core.DecimalValue raise AsyncError {
  let fixed = normalize_scientific_decimal_string(raw)
  @core.DecimalValue::from_string(fixed) catch {
    err =>
      raise AsyncError::InvalidConfiguration(
        context +
        ": cannot parse decimal from '" +
        raw +
        "': " +
        decimal_error_message(err),
      )
  }
}

///|
fn decimal_from_double(
  f : Double,
  context : String,
) -> @core.DecimalValue raise AsyncError {
  if f.is_nan() || f.is_inf() {
    raise AsyncError::InvalidConfiguration(
      context + ": cannot convert non-finite float to Decimal",
    )
  }
  // The shortest text of a large float is not the integer it is.
  match @exact_int.from_double(f) {
    Some(n) => decimal_from_string_flexible(n.to_string(), context)
    None => decimal_from_string_flexible(f.to_string(), context)
  }
}

///|
fn decimal_from_sql_value(
  val : @driver.SqlValue,
  context : String,
) -> @core.DecimalValue raise AsyncError {
  match val {
    @driver.SqlValue::Decimal(d) => d
    @driver.SqlValue::Int(i) =>
      @core.DecimalValue::from_int64(i, scale=0) catch {
        err =>
          raise AsyncError::InvalidConfiguration(
            context +
            ": decimal conversion failed: " +
            decimal_error_message(err),
          )
      }
    @driver.SqlValue::Float(f) => decimal_from_double(f, context)
    @driver.SqlValue::Text(s) => decimal_from_string_flexible(s, context)
    _ =>
      raise AsyncError::InvalidConfiguration(
        context + ": expected numeric or decimal value",
      )
  }
}

///|
/// What a JSON number that a patch reads is needed for.
priv enum NumberReading {
  /// The value of the column the patch writes.
  ForColumn
  /// A summand of a decimal.
  AsDecimal
  /// A summand of an integer. It is an integer, and may be beyond `Int64` as long as the sum
  /// is not.
  AsWhole
}

///|
fn json_value_to_sql_value(
  j : Json,
  target_col : @storage.ColumnMapping?,
  reading~ : NumberReading = ForColumn,
) -> @driver.SqlValue raise AsyncError {
  match (reading, j) {
    (AsDecimal, Number(n, repr~)) =>
      return @driver.SqlValue::Decimal(
        match repr {
          Some(r) if r.trim().length() > 0 =>
            decimal_from_string_flexible(r, "numeric literal")
          _ => decimal_from_double(n, "numeric literal")
        },
      )
    (AsWhole, Number(n, repr~)) =>
      match @exact_int.whole_from_json_number(n, repr) {
        Ok(whole) =>
          return @driver.SqlValue::Decimal(
            decimal_from_string_flexible(whole.to_string(), "numeric literal"),
          )
        Err(message) =>
          raise AsyncError::InvalidConfiguration("numeric literal: " + message)
      }
    _ => ()
  }
  match j {
    Null => @driver.SqlValue::Null
    True => @driver.SqlValue::Bool(true)
    False => @driver.SqlValue::Bool(false)
    String(s) =>
      match target_col {
        Some(cm) =>
          match cm.logical_kind {
            @storage.ColumnLogicalKind::Decimal(precision~, scale~) => {
              let dv = decimal_from_string_flexible(s, "decimal literal")
              let scaled = dv.rescale(scale) catch {
                err =>
                  raise AsyncError::InvalidConfiguration(
                    "decimal rescale failed: " + decimal_error_message(err),
                  )
              }
              if !scaled.fits_precision(precision, scale) {
                raise AsyncError::InvalidConfiguration(
                  "decimal literal '" +
                  s +
                  "' exceeds DECIMAL(" +
                  precision.to_string() +
                  "," +
                  scale.to_string() +
                  ")",
                )
              }
              @driver.SqlValue::Decimal(scaled)
            }
            @storage.ColumnLogicalKind::Json =>
              @driver.SqlValue::Text(@core.canonical_json_stringify(j))
            @storage.ColumnLogicalKind::Int =>
              @driver.SqlValue::Int(parse_int64_str_checked(s))
            @storage.ColumnLogicalKind::Float =>
              @driver.SqlValue::Float(parse_double_str_checked(s))
            _ => @driver.SqlValue::Text(s)
          }
        None => @driver.SqlValue::Text(s)
      }
    Number(n, repr~) =>
      match target_col {
        Some(cm) =>
          match cm.logical_kind {
            @storage.ColumnLogicalKind::Int =>
              match @exact_int.from_json_number(n, repr) {
                Ok(i) => @driver.SqlValue::Int(i)
                Err(message) =>
                  raise AsyncError::InvalidConfiguration(
                    "numeric literal: " + message,
                  )
              }
            @storage.ColumnLogicalKind::Float => @driver.SqlValue::Float(n)
            @storage.ColumnLogicalKind::Decimal(precision~, scale~) => {
              let dv = match repr {
                Some(r) if r.trim().length() > 0 =>
                  decimal_from_string_flexible(r, "numeric literal")
                _ => decimal_from_double(n, "numeric literal")
              }
              let scaled = dv.rescale(scale) catch {
                err =>
                  raise AsyncError::InvalidConfiguration(
                    "decimal rescale failed: " + decimal_error_message(err),
                  )
              }
              if !scaled.fits_precision(precision, scale) {
                raise AsyncError::InvalidConfiguration(
                  "numeric literal exceeds DECIMAL(" +
                  precision.to_string() +
                  "," +
                  scale.to_string() +
                  ")",
                )
              }
              @driver.SqlValue::Decimal(scaled)
            }
            @storage.ColumnLogicalKind::Json =>
              @driver.SqlValue::Text(@core.canonical_json_stringify(j))
            @storage.ColumnLogicalKind::Text
            | @storage.ColumnLogicalKind::Custom(_) =>
              @driver.SqlValue::Text(@exact_int.text_from_json_number(n, repr))
            // A number written for one of these is refused.
            Bool | Bytes => @driver.SqlValue::Float(n)
          }
        None => @exact_int.value_from_json_number(n, repr)
      }
    Object(_) | Array(_) =>
      @driver.SqlValue::Text(@core.canonical_json_stringify(j))
  }
}

///|
fn lookup_dotted_in_fields_or_json(
  fields : Map[String, @driver.SqlValue],
  root_json : Json?,
  path : String,
  target_col : @storage.ColumnMapping?,
  reading~ : NumberReading = ForColumn,
) -> @driver.SqlValue raise AsyncError {
  if path.length() == 0 {
    return match root_json {
      Some(j) => json_value_to_sql_value(j, target_col, reading~)
      None => @driver.SqlValue::Null
    }
  }
  // `fields` has the numbers of `root_json` as they are read without regard to what they are for.
  if root_json is Some(Object(map)) &&
    map.get(path) is Some(Number(_) as number) &&
    !(target_col is Some({ logical_kind: Bool | Bytes, .. })) {
    return json_value_to_sql_value(number, target_col, reading~)
  }
  match fields.get(path) {
    Some(sv) => return sv
    None => ()
  }
  let segs = split_dotted_path(path)
  if segs.length() > 1 {
    match fields.get(segs[0]) {
      Some(@driver.SqlValue::Text(raw)) => {
        let parsed = @text.parse_json(raw) catch { _ => Json::null() }
        match lookup_json_dotted_path(parsed, segs, 1) {
          Some(found) =>
            return json_value_to_sql_value(found, target_col, reading~)
          None => ()
        }
      }
      _ => ()
    }
  }
  match root_json {
    Some(j) =>
      if segs.length() == 0 {
        json_value_to_sql_value(j, target_col, reading~)
      } else {
        match lookup_json_dotted_path(j, segs, 0) {
          Some(found) => json_value_to_sql_value(found, target_col, reading~)
          None => @driver.SqlValue::Null
        }
      }
    None => @driver.SqlValue::Null
  }
}

///|
fn compare_patch_sql_values_exact(
  a : @driver.SqlValue,
  b : @driver.SqlValue,
) -> Int32? raise AsyncError {
  match (a, b) {
    (@driver.SqlValue::Null, _) | (_, @driver.SqlValue::Null) => None
    (@driver.SqlValue::Int(x), @driver.SqlValue::Int(y)) =>
      Some(if x < y { -1 } else if x > y { 1 } else { 0 })
    (@driver.SqlValue::Float(x), @driver.SqlValue::Float(y)) =>
      if x.is_nan() || y.is_nan() {
        None
      } else {
        Some(if x < y { -1 } else if x > y { 1 } else { 0 })
      }
    (@driver.SqlValue::Int(x), @driver.SqlValue::Float(y)) =>
      if y.is_nan() {
        None
      } else {
        let xd = x.to_double()
        Some(if xd < y { -1 } else if xd > y { 1 } else { 0 })
      }
    (@driver.SqlValue::Float(x), @driver.SqlValue::Int(y)) =>
      if x.is_nan() {
        None
      } else {
        let yd = y.to_double()
        Some(if x < yd { -1 } else if x > yd { 1 } else { 0 })
      }
    (@driver.SqlValue::Decimal(x), @driver.SqlValue::Decimal(y)) =>
      Some(x.compare(y))
    (@driver.SqlValue::Decimal(x), @driver.SqlValue::Int(y)) => {
      let yd = decimal_from_sql_value(@driver.SqlValue::Int(y), "Compare")
      Some(x.compare(yd))
    }
    (@driver.SqlValue::Int(x), @driver.SqlValue::Decimal(y)) => {
      let xd = decimal_from_sql_value(@driver.SqlValue::Int(x), "Compare")
      Some(xd.compare(y))
    }
    (@driver.SqlValue::Decimal(x), @driver.SqlValue::Float(y)) =>
      if y.is_nan() || y.is_inf() {
        None
      } else {
        let yd = decimal_from_sql_value(@driver.SqlValue::Float(y), "Compare")
        Some(x.compare(yd))
      }
    (@driver.SqlValue::Float(x), @driver.SqlValue::Decimal(y)) =>
      if x.is_nan() || x.is_inf() {
        None
      } else {
        let xd = decimal_from_sql_value(@driver.SqlValue::Float(x), "Compare")
        Some(xd.compare(y))
      }
    (@driver.SqlValue::Text(x), @driver.SqlValue::Text(y)) =>
      Some(x.lexical_compare(y))
    (@driver.SqlValue::Bool(x), @driver.SqlValue::Bool(y)) =>
      Some(
        match (x, y) {
          (false, true) => -1
          (true, false) => 1
          _ => 0
        },
      )
    (@driver.SqlValue::Bytes(x), @driver.SqlValue::Bytes(y)) => {
      let min_len = if x.length() < y.length() {
        x.length()
      } else {
        y.length()
      }
      for i = 0; i < min_len; i = i + 1 {
        if x[i] < y[i] {
          return Some(-1)
        } else if x[i] > y[i] {
          return Some(1)
        }
      }
      Some(
        if x.length() < y.length() {
          -1
        } else if x.length() > y.length() {
          1
        } else {
          0
        },
      )
    }
    _ =>
      raise AsyncError::InvalidConfiguration(
        "incomparable operand types in ScalarExpr::Compare",
      )
  }
}

///|
fn eval_scalar_binary(
  op : @core.ScalarBinaryOp,
  lhs : @driver.SqlValue,
  rhs : @driver.SqlValue,
  target_decimal_scale : Int32?,
) -> @driver.SqlValue raise AsyncError {
  if lhs.is_null() || rhs.is_null() {
    return @driver.SqlValue::Null
  }
  match (lhs, rhs) {
    (@driver.SqlValue::Decimal(_), _) | (_, @driver.SqlValue::Decimal(_)) => {
      let ld = decimal_from_sql_value(lhs, "ScalarExpr::Binary")
      let rd = decimal_from_sql_value(rhs, "ScalarExpr::Binary")
      match op {
        @core.ScalarBinaryOp::Add => @driver.SqlValue::Decimal(ld.add(rd))
        @core.ScalarBinaryOp::Sub => @driver.SqlValue::Decimal(ld.sub(rd))
        @core.ScalarBinaryOp::Mul => @driver.SqlValue::Decimal(ld.mul(rd))
        @core.ScalarBinaryOp::Div => {
          if rd.is_zero() {
            raise AsyncError::InvalidConfiguration(
              "division by zero in ScalarExpr::Binary(Div)",
            )
          }
          let mut div_scale = if ld.scale > rd.scale {
            ld.scale
          } else {
            rd.scale
          }
          match target_decimal_scale {
            Some(ts) if ts > div_scale => div_scale = ts
            _ => ()
          }
          let q = ld.div_trunc(rd, div_scale) catch {
            err =>
              raise AsyncError::InvalidConfiguration(
                "decimal division failed: " + decimal_error_message(err),
              )
          }
          @driver.SqlValue::Decimal(q)
        }
        @core.ScalarBinaryOp::Mod => {
          if rd.is_zero() {
            raise AsyncError::InvalidConfiguration(
              "modulo by zero in ScalarExpr::Binary(Mod)",
            )
          }
          let q = ld.div_trunc(rd, 0) catch {
            err =>
              raise AsyncError::InvalidConfiguration(
                "decimal modulo failed: " + decimal_error_message(err),
              )
          }
          let rem = ld.sub(q.mul(rd))
          @driver.SqlValue::Decimal(rem)
        }
      }
    }
    (@driver.SqlValue::Int(a), @driver.SqlValue::Int(b)) =>
      match op {
        @core.ScalarBinaryOp::Add =>
          patch_int("ScalarExpr::Binary(Add)", @exact_int.add(a, b))
        @core.ScalarBinaryOp::Sub =>
          patch_int("ScalarExpr::Binary(Sub)", @exact_int.sub(a, b))
        @core.ScalarBinaryOp::Mul =>
          patch_int("ScalarExpr::Binary(Mul)", @exact_int.mul(a, b))
        @core.ScalarBinaryOp::Div =>
          if b == 0L {
            raise AsyncError::InvalidConfiguration(
              "integer division by zero in ScalarExpr::Binary(Div)",
            )
          } else {
            patch_int("ScalarExpr::Binary(Div)", @exact_int.div(a, b))
          }
        @core.ScalarBinaryOp::Mod =>
          if b == 0L {
            raise AsyncError::InvalidConfiguration(
              "integer modulo by zero in ScalarExpr::Binary(Mod)",
            )
          } else {
            @driver.SqlValue::Int(if b == -1L { 0L } else { a % b })
          }
      }
    (@driver.SqlValue::Float(a), @driver.SqlValue::Float(b)) =>
      eval_float_binary(op, a, b)
    (@driver.SqlValue::Int(a), @driver.SqlValue::Float(b)) =>
      eval_float_binary(op, a.to_double(), b)
    (@driver.SqlValue::Float(a), @driver.SqlValue::Int(b)) =>
      eval_float_binary(op, a, b.to_double())
    _ =>
      raise AsyncError::InvalidConfiguration(
        "non-numeric operand in ScalarExpr::Binary",
      )
  }
}

///|
fn eval_float_binary(
  op : @core.ScalarBinaryOp,
  a : Double,
  b : Double,
) -> @driver.SqlValue raise AsyncError {
  match op {
    @core.ScalarBinaryOp::Add => @driver.SqlValue::Float(a + b)
    @core.ScalarBinaryOp::Sub => @driver.SqlValue::Float(a - b)
    @core.ScalarBinaryOp::Mul => @driver.SqlValue::Float(a * b)
    @core.ScalarBinaryOp::Div =>
      if b == 0.0 {
        raise AsyncError::InvalidConfiguration(
          "float division by zero in ScalarExpr::Binary(Div)",
        )
      } else {
        @driver.SqlValue::Float(a / b)
      }
    @core.ScalarBinaryOp::Mod =>
      if b == 0.0 {
        raise AsyncError::InvalidConfiguration(
          "float modulo by zero in ScalarExpr::Binary(Mod)",
        )
      } else {
        @driver.SqlValue::Float(a % b)
      }
  }
}

///|
/// Evaluates all 17 variants of `@core.ScalarExpr` with exact `@core.DecimalValue`
/// arithmetic and Kleene 3-valued SQL `NULL` logic.
/// `into_int`: the outcome goes into an `Int` column, so an `Int` and a `Float` are not both
/// computed with as floats where that would give another integer.
fn eval_scalar_expr(
  expr : @core.ScalarExpr,
  host_fields : Map[String, @driver.SqlValue],
  target_decimal_scale~ : Int32? = None,
  into_int~ : Bool = false,
) -> @driver.SqlValue raise AsyncError {
  match expr {
    @core.ScalarExpr::Column(name) =>
      lookup_dotted_in_fields_or_json(host_fields, None, name, None)
    @core.ScalarExpr::IntLit(v) => @driver.SqlValue::Int(v)
    @core.ScalarExpr::FloatLit(v) => @driver.SqlValue::Float(v)
    @core.ScalarExpr::DecimalLit(v) => @driver.SqlValue::Decimal(v)
    @core.ScalarExpr::StringLit(v) => @driver.SqlValue::Text(v)
    @core.ScalarExpr::BoolLit(v) => @driver.SqlValue::Bool(v)
    @core.ScalarExpr::NullLit => @driver.SqlValue::Null
    @core.ScalarExpr::Neg(inner) =>
      match
        eval_scalar_expr(inner, host_fields, target_decimal_scale~, into_int~) {
        @driver.SqlValue::Null => @driver.SqlValue::Null
        @driver.SqlValue::Int(i) =>
          patch_int("ScalarExpr::Neg", @exact_int.neg(i))
        @driver.SqlValue::Float(f) => @driver.SqlValue::Float(-f)
        @driver.SqlValue::Decimal(d) => @driver.SqlValue::Decimal(d.neg())
        _ =>
          raise AsyncError::InvalidConfiguration(
            "non-numeric operand in ScalarExpr::Neg",
          )
      }
    @core.ScalarExpr::Abs(inner) =>
      match
        eval_scalar_expr(inner, host_fields, target_decimal_scale~, into_int~) {
        @driver.SqlValue::Null => @driver.SqlValue::Null
        @driver.SqlValue::Int(i) =>
          patch_int("ScalarExpr::Abs", @exact_int.abs(i))
        @driver.SqlValue::Float(f) =>
          @driver.SqlValue::Float(if f < 0.0 { -f } else { f })
        @driver.SqlValue::Decimal(d) => @driver.SqlValue::Decimal(d.abs())
        _ =>
          raise AsyncError::InvalidConfiguration(
            "non-numeric operand in ScalarExpr::Abs",
          )
      }
    @core.ScalarExpr::Binary(op~, lhs~, rhs~) => {
      // The operands of a sum or a product are summands and factors of the outcome.
      let exactly = into_int && op is (Add | Sub | Mul)
      let lv = eval_scalar_expr(
        lhs,
        host_fields,
        target_decimal_scale~,
        into_int=exactly,
      )
      let rv = eval_scalar_expr(
        rhs,
        host_fields,
        target_decimal_scale~,
        into_int=exactly,
      )
      if into_int {
        match @exact_int.mixed(op, lv, rv) {
          Exactly(n) => return @driver.SqlValue::Int(n)
          Lost =>
            raise AsyncError::InvalidConfiguration(
              "ScalarExpr::Binary of an Int and a Float for an Int column: the outcome is not exact",
            )
          AsFloats => ()
        }
      }
      eval_scalar_binary(op, lv, rv, target_decimal_scale)
    }
    @core.ScalarExpr::Coalesce(items) => {
      for item in items {
        let v = eval_scalar_expr(
          item,
          host_fields,
          target_decimal_scale~,
          into_int~,
        )
        if !v.is_null() {
          return v
        }
      }
      @driver.SqlValue::Null
    }
    @core.ScalarExpr::Compare(op~, lhs~, rhs~) => {
      let lv = eval_scalar_expr(lhs, host_fields, target_decimal_scale~)
      let rv = eval_scalar_expr(rhs, host_fields, target_decimal_scale~)
      if lv.is_null() || rv.is_null() {
        return @driver.SqlValue::Null
      }
      match compare_patch_sql_values_exact(lv, rv) {
        None => @driver.SqlValue::Null
        Some(ord) => {
          let ok = match op {
            @core.ScalarCompareOp::Eq => ord == 0
            @core.ScalarCompareOp::Ne => ord != 0
            @core.ScalarCompareOp::Gt => ord > 0
            @core.ScalarCompareOp::Gte => ord >= 0
            @core.ScalarCompareOp::Lt => ord < 0
            @core.ScalarCompareOp::Lte => ord <= 0
          }
          @driver.SqlValue::Bool(ok)
        }
      }
    }
    @core.ScalarExpr::And(_, _) =>
      expr.fold_terms(
        term => eval_scalar_expr(term, host_fields, target_decimal_scale~),
        (lv, rv) => {
          match (lv, rv) {
            (@driver.SqlValue::Bool(false), @driver.SqlValue::Bool(_))
            | (@driver.SqlValue::Bool(false), @driver.SqlValue::Null)
            | (@driver.SqlValue::Bool(_), @driver.SqlValue::Bool(false))
            | (@driver.SqlValue::Null, @driver.SqlValue::Bool(false)) =>
              @driver.SqlValue::Bool(false)
            (@driver.SqlValue::Bool(true), @driver.SqlValue::Bool(true)) =>
              @driver.SqlValue::Bool(true)
            (@driver.SqlValue::Null, @driver.SqlValue::Bool(true))
            | (@driver.SqlValue::Bool(true), @driver.SqlValue::Null)
            | (@driver.SqlValue::Null, @driver.SqlValue::Null) =>
              @driver.SqlValue::Null
            _ =>
              raise AsyncError::InvalidConfiguration(
                "non-boolean operand in ScalarExpr::And",
              )
          }
        },
      )
    @core.ScalarExpr::Or(_, _) =>
      expr.fold_terms(
        term => eval_scalar_expr(term, host_fields, target_decimal_scale~),
        (lv, rv) => {
          match (lv, rv) {
            (@driver.SqlValue::Bool(true), @driver.SqlValue::Bool(_))
            | (@driver.SqlValue::Bool(true), @driver.SqlValue::Null)
            | (@driver.SqlValue::Bool(_), @driver.SqlValue::Bool(true))
            | (@driver.SqlValue::Null, @driver.SqlValue::Bool(true)) =>
              @driver.SqlValue::Bool(true)
            (@driver.SqlValue::Bool(false), @driver.SqlValue::Bool(false)) =>
              @driver.SqlValue::Bool(false)
            (@driver.SqlValue::Null, @driver.SqlValue::Bool(false))
            | (@driver.SqlValue::Bool(false), @driver.SqlValue::Null)
            | (@driver.SqlValue::Null, @driver.SqlValue::Null) =>
              @driver.SqlValue::Null
            _ =>
              raise AsyncError::InvalidConfiguration(
                "non-boolean operand in ScalarExpr::Or",
              )
          }
        },
      )
    @core.ScalarExpr::Not(inner) =>
      match eval_scalar_expr(inner, host_fields, target_decimal_scale~) {
        @driver.SqlValue::Bool(b) => @driver.SqlValue::Bool(!b)
        @driver.SqlValue::Null => @driver.SqlValue::Null
        _ =>
          raise AsyncError::InvalidConfiguration(
            "non-boolean operand in ScalarExpr::Not",
          )
      }
    @core.ScalarExpr::IsNull(inner) =>
      @driver.SqlValue::Bool(
        eval_scalar_expr(inner, host_fields, target_decimal_scale~).is_null(),
      )
    @core.ScalarExpr::IsNotNull(inner) =>
      @driver.SqlValue::Bool(
        !eval_scalar_expr(inner, host_fields, target_decimal_scale~).is_null(),
      )
    @core.ScalarExpr::If(cond~, then_expr~, else_expr~) =>
      match eval_scalar_expr(cond, host_fields, target_decimal_scale~) {
        @driver.SqlValue::Bool(true) =>
          eval_scalar_expr(
            then_expr,
            host_fields,
            target_decimal_scale~,
            into_int~,
          )
        @driver.SqlValue::Bool(false) | @driver.SqlValue::Null =>
          eval_scalar_expr(
            else_expr,
            host_fields,
            target_decimal_scale~,
            into_int~,
          )
        _ =>
          raise AsyncError::InvalidConfiguration(
            "non-boolean condition in ScalarExpr::If",
          )
      }
  }
}

///|
fn coerce_sql_value_for_column(
  val : @driver.SqlValue,
  target_col : @storage.ColumnMapping?,
) -> @driver.SqlValue raise AsyncError {
  if val.is_null() {
    return @driver.SqlValue::Null
  }
  match target_col {
    None => val
    Some(cm) =>
      match cm.logical_kind {
        @storage.ColumnLogicalKind::Decimal(precision~, scale~) => {
          let dv = decimal_from_sql_value(
            val,
            "column '" + cm.property_name + "'",
          )
          let scaled = dv.rescale(scale) catch {
            err =>
              raise AsyncError::InvalidConfiguration(
                "decimal rescale failed for column '" +
                cm.property_name +
                "': " +
                decimal_error_message(err),
              )
          }
          if !scaled.fits_precision(precision, scale) {
            raise AsyncError::InvalidConfiguration(
              "decimal value exceeds DECIMAL(" +
              precision.to_string() +
              "," +
              scale.to_string() +
              ") for column '" +
              cm.property_name +
              "'",
            )
          }
          @driver.SqlValue::Decimal(scaled)
        }
        @storage.ColumnLogicalKind::Int =>
          match val {
            @driver.SqlValue::Int(i) => @driver.SqlValue::Int(i)
            @driver.SqlValue::Float(f) =>
              @driver.SqlValue::Int(
                int64_of_double_checked(
                  f,
                  "Int column '" + cm.property_name + "'",
                ),
              )
            @driver.SqlValue::Decimal(d) =>
              @driver.SqlValue::Int(
                int64_of_decimal_checked(
                  d,
                  "Int column '" + cm.property_name + "'",
                ),
              )
            @driver.SqlValue::Bool(b) =>
              @driver.SqlValue::Int(if b { 1L } else { 0L })
            @driver.SqlValue::Text(s) =>
              @driver.SqlValue::Int(parse_int64_str_checked(s))
            _ =>
              raise AsyncError::InvalidConfiguration(
                "cannot coerce value to Int column '" + cm.property_name + "'",
              )
          }
        @storage.ColumnLogicalKind::Float => {
          let number = match val {
            @driver.SqlValue::Float(f) => f
            @driver.SqlValue::Int(i) => i.to_double()
            @driver.SqlValue::Decimal(d) =>
              parse_double_str_checked(d.to_string())
            @driver.SqlValue::Text(s) => parse_double_str_checked(s)
            _ =>
              raise AsyncError::InvalidConfiguration(
                "cannot coerce value to Float column '" + cm.property_name + "'",
              )
          }
          if number.is_nan() || number.is_inf() {
            raise AsyncError::InvalidConfiguration(
              "Float column '" +
              cm.property_name +
              "' holds no number as large as the one of its patch",
            )
          }
          @driver.SqlValue::Float(number)
        }
        @storage.ColumnLogicalKind::Bool =>
          match val {
            @driver.SqlValue::Bool(b) => @driver.SqlValue::Bool(b)
            @driver.SqlValue::Int(i) => @driver.SqlValue::Bool(i != 0L)
            _ =>
              raise AsyncError::InvalidConfiguration(
                "cannot coerce value to Bool column '" + cm.property_name + "'",
              )
          }
        @storage.ColumnLogicalKind::Text
        | @storage.ColumnLogicalKind::Custom(_) =>
          match val {
            @driver.SqlValue::Text(s) => @driver.SqlValue::Text(s)
            @driver.SqlValue::Int(i) => @driver.SqlValue::Text(i.to_string())
            @driver.SqlValue::Float(f) => @driver.SqlValue::Text(f.to_string())
            @driver.SqlValue::Decimal(d) =>
              @driver.SqlValue::Text(d.to_string())
            @driver.SqlValue::Bool(b) =>
              @driver.SqlValue::Text(if b { "true" } else { "false" })
            @driver.SqlValue::Bytes(bs) =>
              @driver.SqlValue::Text(bs.to_string())
            @driver.SqlValue::Null => @driver.SqlValue::Null
          }
        @storage.ColumnLogicalKind::Json =>
          match val {
            @driver.SqlValue::Text(s) => {
              let valid = try {
                let _ = @text.parse_json(s)
                true
              } catch {
                // JSON all the same: the column refuses it.
                TooDeep => true
                NotJson(_) => false
              }
              if valid {
                @driver.SqlValue::Text(s)
              } else {
                @driver.SqlValue::Text(
                  @core.canonical_json_stringify(Json::string(s)),
                )
              }
            }
            @driver.SqlValue::Int(i) => @driver.SqlValue::Text(i.to_string())
            @driver.SqlValue::Float(f) => @driver.SqlValue::Text(f.to_string())
            @driver.SqlValue::Decimal(d) =>
              @driver.SqlValue::Text(
                @core.canonical_json_stringify(Json::string(d.to_string())),
              )
            @driver.SqlValue::Bool(b) =>
              @driver.SqlValue::Text(if b { "true" } else { "false" })
            @driver.SqlValue::Bytes(bs) =>
              @driver.SqlValue::Text(
                @core.canonical_json_stringify(
                  outbox_sql_value_to_json(@driver.SqlValue::Bytes(bs)),
                ),
              )
            @driver.SqlValue::Null => @driver.SqlValue::Null
          }
        @storage.ColumnLogicalKind::Bytes =>
          match val {
            @driver.SqlValue::Bytes(b) => @driver.SqlValue::Bytes(b)
            _ =>
              raise AsyncError::InvalidConfiguration(
                "cannot coerce value to Bytes column '" + cm.property_name + "'",
              )
          }
      }
  }
}

///|
/// Evaluates all 10 variants of `@core.FieldPatchExpr`.
fn eval_field_patch_expr(
  expr : @core.FieldPatchExpr,
  ctx : PatchEvalContext,
  target_col~ : @storage.ColumnMapping? = None,
  reading~ : NumberReading = ForColumn,
) -> @driver.SqlValue raise AsyncError {
  let target_decimal_scale : Int32? = match target_col {
    Some(cm) =>
      match cm.logical_kind {
        @storage.ColumnLogicalKind::Decimal(scale~, ..) => Some(scale)
        _ => None
      }
    None => None
  }
  let raw_val = match expr {
    @core.FieldPatchExpr::Literal(j) =>
      json_value_to_sql_value(j.to_json(), target_col, reading~)
    @core.FieldPatchExpr::DecimalLiteral(dv) => @driver.SqlValue::Decimal(dv)
    @core.FieldPatchExpr::Null => @driver.SqlValue::Null
    @core.FieldPatchExpr::NowMs => @driver.SqlValue::Int(ctx.now_ms)
    @core.FieldPatchExpr::OutcomePath(path) =>
      lookup_dotted_in_fields_or_json(
        ctx.outcome_fields,
        ctx.outcome_json,
        path,
        target_col,
        reading~,
      )
    @core.FieldPatchExpr::HostField(path) =>
      lookup_dotted_in_fields_or_json(
        ctx.host_fields,
        None,
        path,
        target_col,
        reading~,
      )
    @core.FieldPatchExpr::EventPath(path) =>
      lookup_dotted_in_fields_or_json(
        ctx.event_fields,
        ctx.event_json,
        path,
        target_col,
        reading~,
      )
    @core.FieldPatchExpr::IncrementInt(field~, delta~) => {
      let cur = match ctx.host_fields.get(field) {
        None | Some(@driver.SqlValue::Null) => 0L
        Some(@driver.SqlValue::Int(i)) => i
        Some(@driver.SqlValue::Float(f)) =>
          int64_of_double_checked(f, "IncrementInt on field '" + field + "'")
        Some(@driver.SqlValue::Decimal(d)) =>
          int64_of_decimal_checked(d, "IncrementInt on field '" + field + "'")
        Some(_) =>
          raise AsyncError::InvalidConfiguration(
            "IncrementInt requires integer field '" + field + "'",
          )
      }
      patch_int(
        "IncrementInt on field '" + field + "'",
        @exact_int.add(cur, delta),
      )
    }
    @core.FieldPatchExpr::AddInt(field~, delta_expr~) => {
      let cur = match ctx.host_fields.get(field) {
        None | Some(@driver.SqlValue::Null) => 0L
        Some(@driver.SqlValue::Int(i)) => i
        Some(_) =>
          raise AsyncError::InvalidConfiguration(
            "AddInt requires integer field '" + field + "'",
          )
      }
      let delta_val = eval_field_patch_expr(
        delta_expr,
        ctx,
        target_col=None,
        reading=AsWhole,
      )
      if delta_val.is_null() {
        @driver.SqlValue::Null
      } else {
        guard @exact_int.whole_from_value(delta_val) is Some(delta) else {
          raise AsyncError::InvalidConfiguration(
            "AddInt delta_expr requires an integer, got " +
            @debug.to_string(delta_val),
          )
        }
        patch_int(
          "AddInt on field '" + field + "'",
          @exact_int.from_whole(@bigint.BigInt::from_int64(cur) + delta),
        )
      }
    }
    @core.FieldPatchExpr::SubInt(field~, delta_expr~) => {
      let cur = match ctx.host_fields.get(field) {
        None | Some(@driver.SqlValue::Null) => 0L
        Some(@driver.SqlValue::Int(i)) => i
        Some(_) =>
          raise AsyncError::InvalidConfiguration(
            "SubInt requires integer field '" + field + "'",
          )
      }
      let delta_val = eval_field_patch_expr(
        delta_expr,
        ctx,
        target_col=None,
        reading=AsWhole,
      )
      if delta_val.is_null() {
        @driver.SqlValue::Null
      } else {
        guard @exact_int.whole_from_value(delta_val) is Some(delta) else {
          raise AsyncError::InvalidConfiguration(
            "SubInt delta_expr requires an integer, got " +
            @debug.to_string(delta_val),
          )
        }
        patch_int(
          "SubInt on field '" + field + "'",
          @exact_int.from_whole(@bigint.BigInt::from_int64(cur) - delta),
        )
      }
    }
    @core.FieldPatchExpr::AddDecimal(field~, delta_expr~) => {
      let base_dec = match ctx.host_fields.get(field) {
        None | Some(@driver.SqlValue::Null) =>
          @core.DecimalValue::zero(scale=target_decimal_scale.unwrap_or(0)) catch {
            err =>
              raise AsyncError::InvalidConfiguration(
                "AddDecimal zero init failed: " + decimal_error_message(err),
              )
          }
        Some(v) => decimal_from_sql_value(v, "AddDecimal field '" + field + "'")
      }
      let delta_val = eval_field_patch_expr(
        delta_expr,
        ctx,
        target_col=None,
        reading=AsDecimal,
      )
      if delta_val.is_null() {
        @driver.SqlValue::Null
      } else {
        let delta_dec = decimal_from_sql_value(
          delta_val, "AddDecimal delta_expr",
        )
        @driver.SqlValue::Decimal(base_dec.add(delta_dec))
      }
    }
    @core.FieldPatchExpr::SubDecimal(field~, delta_expr~) => {
      let base_dec = match ctx.host_fields.get(field) {
        None | Some(@driver.SqlValue::Null) =>
          @core.DecimalValue::zero(scale=target_decimal_scale.unwrap_or(0)) catch {
            err =>
              raise AsyncError::InvalidConfiguration(
                "SubDecimal zero init failed: " + decimal_error_message(err),
              )
          }
        Some(v) => decimal_from_sql_value(v, "SubDecimal field '" + field + "'")
      }
      let delta_val = eval_field_patch_expr(
        delta_expr,
        ctx,
        target_col=None,
        reading=AsDecimal,
      )
      if delta_val.is_null() {
        @driver.SqlValue::Null
      } else {
        let delta_dec = decimal_from_sql_value(
          delta_val, "SubDecimal delta_expr",
        )
        @driver.SqlValue::Decimal(base_dec.sub(delta_dec))
      }
    }
    @core.FieldPatchExpr::If(cond~, then_expr~, else_expr~) =>
      match eval_scalar_expr(cond, ctx.host_fields, target_decimal_scale~) {
        @driver.SqlValue::Bool(true) =>
          eval_field_patch_expr(then_expr, ctx, target_col~, reading~)
        @driver.SqlValue::Bool(false) | @driver.SqlValue::Null =>
          eval_field_patch_expr(else_expr, ctx, target_col~, reading~)
        _ =>
          raise AsyncError::InvalidConfiguration(
            "non-boolean condition in FieldPatchExpr::If",
          )
      }
    @core.FieldPatchExpr::Scalar(se) =>
      eval_scalar_expr(
        se,
        ctx.host_fields,
        target_decimal_scale~,
        into_int=reading is AsWhole ||
          target_col is Some({ logical_kind: Int, .. }),
      )
  }
  coerce_sql_value_for_column(raw_val, target_col)
}

///|
/// Evaluates a list of `@core.FieldPatchSpec` assignments against an entity mapping,
/// returning a column-coerced patch map ready for `ERStorage::compare_and_set_record_in_tx`.
fn eval_field_patches(
  table_map : @storage.EntityToTableMap,
  entity_name : String,
  specs : ArrayView[@core.FieldPatchSpec],
  ctx : PatchEvalContext,
) -> Map[String, @driver.SqlValue] raise AsyncError {
  let base_entity = table_map.resolve_base_entity_name(entity_name)
  let mapping_opt = table_map.get_entity(base_entity)
  let out : Map[String, @driver.SqlValue] = Map([])
  for spec in specs {
    let target_col : @storage.ColumnMapping? = match mapping_opt {
      Some(em) => em.column_by_property.get(spec.property)
      None => None
    }
    let val = eval_field_patch_expr(spec.expr, ctx, target_col~)
    out.set(spec.property, val)
  }
  out
}
