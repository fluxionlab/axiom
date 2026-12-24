///|
/// Validates that a `Decimal(precision, scale)` column specification is valid and
/// supported by `dialect` according to `@driver.DriverCapability::max_decimal_precision`.
pub fn check_decimal_dialect_support(
  dialect : @driver.Dialect,
  precision : Int32,
  scale : Int32,
) -> Unit raise StorageError {
  if precision < 1 || precision > 38 || scale < 0 || scale > precision {
    raise StorageError::InvalidQuery(
      "invalid Decimal(" +
      precision.to_string() +
      ", " +
      scale.to_string() +
      ") specification",
    )
  }
  let cap = match dialect {
    @driver.Dialect::Sqlite => @driver.DriverCapability::sqlite()
    @driver.Dialect::Postgres => @driver.DriverCapability::postgres()
  }
  cap.check_decimal_precision(precision) catch {
    @driver.DriverError::Unsupported(msg) =>
      raise StorageError::Unsupported(msg)
    err => raise StorageError::Driver(err)
  }
}

///|
fn bigint_to_int64_checked(v : @bigint.BigInt) -> Int64 raise StorageError {
  let max_i64 = 9223372036854775807L
  let min_i64 = -9223372036854775807L - 1L
  let max_bi = @bigint.BigInt::from_int64(max_i64)
  let min_bi = @bigint.BigInt::from_int64(min_i64)
  if v > max_bi || v < min_bi {
    raise StorageError::InvalidRecord(
      "scaled decimal integer '" +
      v.to_string() +
      "' overflows 64-bit signed integer range",
    )
  }
  if v == min_bi {
    return min_i64
  }
  let s = v.to_string()
  let chars = s.to_array()
  let mut idx = 0
  let mut neg = false
  if chars.length() > 0 && chars[0] == '-' {
    neg = true
    idx = 1
  }
  let mut acc = 0L
  while idx < chars.length() {
    let d = (chars[idx].to_int() - '0'.to_int()).to_int64()
    acc = acc * 10L + d
    idx = idx + 1
  }
  if neg {
    -acc
  } else {
    acc
  }
}

///|
fn int64_pow10_checked(exp : Int32) -> Int64 raise StorageError {
  if exp < 0 || exp > 18 {
    raise StorageError::InvalidRecord(
      "decimal integer scale shift 10^" +
      exp.to_string() +
      " overflows 64-bit signed integer",
    )
  }
  let mut acc = 1L
  for _i = 0; _i < exp; _i = _i + 1 {
    acc = acc * 10L
  }
  acc
}

///|
fn decimal_from_decimal_err(err : @core.DecimalError) -> StorageError {
  match err {
    @core.DecimalError::InvalidFormat(input~, detail~) =>
      StorageError::InvalidRecord(
        "invalid decimal literal '" + input + "': " + detail,
      )
    @core.DecimalError::InvalidScale(scale~, detail~) =>
      StorageError::InvalidRecord(
        "invalid decimal scale " + scale.to_string() + ": " + detail,
      )
    @core.DecimalError::DivisionByZero =>
      StorageError::InvalidRecord("decimal division by zero")
    @core.DecimalError::PrecisionOverflow(detail~) =>
      StorageError::InvalidRecord("decimal precision overflow: " + detail)
  }
}

///|
fn decimal_from_sql_value(
  val : @driver.SqlValue,
) -> @core.DecimalValue raise StorageError {
  match val {
    @driver.SqlValue::Decimal(d) => d
    @driver.SqlValue::Int(i) =>
      @core.DecimalValue::from_int64(i, scale=0) catch {
        err => raise decimal_from_decimal_err(err)
      }
    @driver.SqlValue::Text(s) =>
      @core.DecimalValue::from_string(s) catch {
        err => raise decimal_from_decimal_err(err)
      }
    @driver.SqlValue::Float(f) => {
      if f.is_nan() || f.is_inf() {
        raise StorageError::InvalidRecord(
          "non-finite float cannot be converted to Decimal",
        )
      }
      @core.DecimalValue::from_string(f.to_string()) catch {
        err => raise decimal_from_decimal_err(err)
      }
    }
    _ =>
      raise StorageError::InvalidRecord(
        "expected Decimal, Int, or numeric Text value for Decimal column",
      )
  }
}

///|
fn decimal_from_json(val : Json) -> @core.DecimalValue raise StorageError {
  match val {
    String(s) =>
      @core.DecimalValue::from_string(s) catch {
        err => raise decimal_from_decimal_err(err)
      }
    Number(n, ..) => {
      if n.is_nan() || n.is_inf() {
        raise StorageError::InvalidQuery(
          "non-finite numeric literal for Decimal column",
        )
      }
      let fits_int = n >= -9007199254740992.0 &&
        n <= 9007199254740992.0 &&
        n.to_int64().to_double() == n
      if fits_int {
        @core.DecimalValue::from_int64(n.to_int64(), scale=0) catch {
          err => raise decimal_from_decimal_err(err)
        }
      } else {
        @core.DecimalValue::from_string(n.to_string()) catch {
          err => raise decimal_from_decimal_err(err)
        }
      }
    }
    _ =>
      raise StorageError::InvalidQuery(
        "expected string or numeric JSON literal for Decimal column",
      )
  }
}

///|
fn decimal_to_scaled_int64(
  val : @core.DecimalValue,
  target_scale : Int32,
) -> Int64 raise StorageError {
  let norm = val.normalize()
  if norm.scale > target_scale {
    raise StorageError::InvalidRecord(
      "decimal value '" +
      val.to_string() +
      "' exceeds target scale " +
      target_scale.to_string(),
    )
  }
  let rescaled = norm.rescale(target_scale) catch {
    err => raise decimal_from_decimal_err(err)
  }
  bigint_to_int64_checked(rescaled.unscaled)
}

///|
/// Single authoritative encoder for `ColumnLogicalKind::Decimal(precision~, scale~)`:
/// - On SQLite (`1 <= precision <= 18`): rescales to `10^scale` fixed-point 64-bit `SqlValue::Int`.
/// - On SQLite (`precision > 18`): raises `StorageError::Unsupported`.
/// - On PostgreSQL: rescales to `scale` and returns `SqlValue::Decimal` for `NUMERIC(p, s)`.
///
/// An error does not show the value: a computation may have made it from a secret, and then
/// nothing knows it as one.
pub fn encode_decimal_for_column(
  dialect : @driver.Dialect,
  val : @driver.SqlValue,
  precision : Int32,
  scale : Int32,
) -> @driver.SqlValue raise StorageError {
  if val.is_null() {
    return @driver.SqlValue::Null
  }
  check_decimal_dialect_support(dialect, precision, scale)
  let d = decimal_from_sql_value(val)
  if !d.fits_precision(precision, scale) {
    raise StorageError::InvalidRecord(
      "decimal value does not fit Decimal(" +
      precision.to_string() +
      ", " +
      scale.to_string() +
      ")",
    )
  }
  let rescaled = d.normalize().rescale(scale) catch {
      err => raise decimal_from_decimal_err(err)
    }
  match dialect {
    @driver.Dialect::Sqlite =>
      @driver.SqlValue::Int(bigint_to_int64_checked(rescaled.unscaled))
    @driver.Dialect::Postgres => @driver.SqlValue::Decimal(rescaled)
  }
}

///|
/// Single authoritative decoder for `ColumnLogicalKind::Decimal(precision~, scale~)`:
/// - On SQLite (`1 <= precision <= 18`): decodes 64-bit scaled `INTEGER` back to exact `DecimalValue` at `scale`.
/// - On PostgreSQL: normalizes `NUMERIC(p, s)` value to exact `DecimalValue` at `scale`.
pub fn decode_decimal_for_column(
  dialect : @driver.Dialect,
  val : @driver.SqlValue,
  precision : Int32,
  scale : Int32,
) -> @driver.SqlValue raise StorageError {
  if val.is_null() {
    return @driver.SqlValue::Null
  }
  check_decimal_dialect_support(dialect, precision, scale)
  match (dialect, val) {
    (@driver.Dialect::Sqlite, @driver.SqlValue::Int(unscaled)) => {
      let dec = @core.DecimalValue::from_unscaled_int64(unscaled, scale) catch {
        err => raise decimal_from_decimal_err(err)
      }
      @driver.SqlValue::Decimal(dec)
    }
    (@driver.Dialect::Sqlite, @driver.SqlValue::Decimal(d)) => {
      let rescaled = d.normalize().rescale(scale) catch {
          err => raise decimal_from_decimal_err(err)
        }
      @driver.SqlValue::Decimal(rescaled)
    }
    (@driver.Dialect::Postgres, @driver.SqlValue::Decimal(d)) => {
      let rescaled = d.normalize().rescale(scale) catch {
          err => raise decimal_from_decimal_err(err)
        }
      @driver.SqlValue::Decimal(rescaled)
    }
    (@driver.Dialect::Postgres, @driver.SqlValue::Text(s)) => {
      let parsed = @core.DecimalValue::from_string(s) catch {
        err => raise decimal_from_decimal_err(err)
      }
      let rescaled = parsed.normalize().rescale(scale) catch {
          err => raise decimal_from_decimal_err(err)
        }
      @driver.SqlValue::Decimal(rescaled)
    }
    (@driver.Dialect::Postgres, @driver.SqlValue::Int(i)) => {
      let dec = @core.DecimalValue::from_int64(i, scale~) catch {
        err => raise decimal_from_decimal_err(err)
      }
      @driver.SqlValue::Decimal(dec)
    }
    _ =>
      raise StorageError::InvalidRecord(
        "unexpected physical value for Decimal(" +
        precision.to_string() +
        ", " +
        scale.to_string() +
        ") column",
      )
  }
}

///|
/// Encodes a `DecimalValue` as a dialect-appropriate SQL literal for DDL predicates and `CHECK` constraints.
fn encode_decimal_literal_sql(
  dialect : @driver.Dialect,
  val : @core.DecimalValue,
  precision : Int32,
  scale : Int32,
) -> String raise StorageError {
  check_decimal_dialect_support(dialect, precision, scale)
  let norm = val.normalize()
  if norm.scale > scale {
    raise StorageError::InvalidQuery(
      "decimal literal '" +
      val.to_string() +
      "' exceeds column scale " +
      scale.to_string(),
    )
  }
  match dialect {
    @driver.Dialect::Sqlite => decimal_to_scaled_int64(val, scale).to_string()
    @driver.Dialect::Postgres => {
      let rescaled = norm.rescale(scale) catch {
        err => raise decimal_from_decimal_err(err)
      }
      let s = rescaled.to_string()
      if s.has_prefix("-") {
        "(" + s + ")"
      } else {
        s
      }
    }
  }
}
