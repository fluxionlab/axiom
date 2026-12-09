///|
/// Errors raised by exact fixed-point decimal parsing, scaling, and arithmetic.
#derive(Eq, Debug)
pub(all) suberror DecimalError {
  InvalidFormat(input~ : String, detail~ : String)
  InvalidScale(scale~ : Int32, detail~ : String)
  DivisionByZero
  PrecisionOverflow(detail~ : String)
}

///|
/// Exact arbitrary-precision fixed-point decimal value backed by `@bigint.BigInt`.
/// Represents the rational number `unscaled * 10^(-scale)` with `scale >= 0`.
/// Eliminates IEEE-754 floating-point drift and `Int64` intermediate multiplication overflow.
#derive(Eq, Debug)
pub(all) struct DecimalValue {
  unscaled : @bigint.BigInt
  scale : Int32
}

///|
fn bigint_zero() -> @bigint.BigInt {
  @bigint.BigInt::from_int(0)
}

///|
fn bigint_ten() -> @bigint.BigInt {
  @bigint.BigInt::from_int(10)
}

///|
fn bigint_pow10(exp : Int32) -> @bigint.BigInt {
  if exp <= 0 {
    return @bigint.BigInt::from_int(1)
  }
  let mut acc = @bigint.BigInt::from_int(1)
  let mut base = bigint_ten()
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
/// Constructs a `DecimalValue` from a `@bigint.BigInt` unscaled integer and non-negative `scale`.
pub fn DecimalValue::new(
  unscaled : @bigint.BigInt,
  scale : Int32,
) -> DecimalValue raise DecimalError {
  if scale < 0 {
    raise DecimalError::InvalidScale(
      scale~,
      detail="decimal scale must be non-negative",
    )
  }
  { unscaled, scale, }
}

///|
/// Constructs zero at the requested non-negative scale (default `0`).
pub fn DecimalValue::zero(
  scale~ : Int32 = 0,
) -> DecimalValue raise DecimalError {
  DecimalValue::new(bigint_zero(), scale)
}

///|
/// Constructs a `DecimalValue` representing `value` at the requested non-negative `scale`.
/// For example, `from_int64(42L, scale=2)` represents `42.00`.
pub fn DecimalValue::from_int64(
  value : Int64,
  scale~ : Int32 = 0,
) -> DecimalValue raise DecimalError {
  if scale < 0 {
    raise DecimalError::InvalidScale(
      scale~,
      detail="decimal scale must be non-negative",
    )
  }
  let raw = @bigint.BigInt::from_int64(value)
  let unscaled = if scale == 0 { raw } else { raw * bigint_pow10(scale) }
  { unscaled, scale, }
}

///|
/// Constructs a `DecimalValue` directly from a pre-scaled `Int64` integer and scale
/// (e.g., `from_unscaled_int64(12345L, scale=2)` represents `123.45`).
pub fn DecimalValue::from_unscaled_int64(
  unscaled : Int64,
  scale : Int32,
) -> DecimalValue raise DecimalError {
  DecimalValue::new(@bigint.BigInt::from_int64(unscaled), scale)
}

///|
/// Parses a strict decimal string (`[+-]?[0-9]+(\.[0-9]+)?`) without passing through `Double`.
pub fn DecimalValue::from_string(
  input : String,
) -> DecimalValue raise DecimalError {
  let chars = input.to_array()
  let len = chars.length()
  if len == 0 {
    raise DecimalError::InvalidFormat(
      input~,
      detail="decimal string cannot be empty",
    )
  }
  let mut idx = 0
  let mut negative = false
  if chars[idx] == '-' {
    negative = true
    idx = idx + 1
  } else if chars[idx] == '+' {
    idx = idx + 1
  }
  if idx >= len {
    raise DecimalError::InvalidFormat(
      input~,
      detail="decimal string has sign without digits",
    )
  }
  let mut int_digits = 0
  let mut frac_digits = 0
  let mut seen_dot = false
  let mut acc = bigint_zero()
  let ten = bigint_ten()
  while idx < len {
    let c = chars[idx]
    if c == '.' {
      if seen_dot {
        raise DecimalError::InvalidFormat(
          input~,
          detail="decimal string contains multiple decimal points",
        )
      }
      if int_digits == 0 {
        raise DecimalError::InvalidFormat(
          input~,
          detail="decimal string must have at least one digit before '.'",
        )
      }
      seen_dot = true
    } else if c >= '0' && c <= '9' {
      let digit = c.to_int() - '0'.to_int()
      acc = acc * ten + @bigint.BigInt::from_int(digit)
      if seen_dot {
        frac_digits = frac_digits + 1
      } else {
        int_digits = int_digits + 1
      }
    } else {
      raise DecimalError::InvalidFormat(
        input~,
        detail="invalid character in decimal literal",
      )
    }
    idx = idx + 1
  }
  if int_digits == 0 {
    raise DecimalError::InvalidFormat(
      input~,
      detail="decimal string must contain digits",
    )
  }
  if seen_dot && frac_digits == 0 {
    raise DecimalError::InvalidFormat(
      input~,
      detail="decimal string cannot end with trailing '.'",
    )
  }
  let signed_unscaled = if negative && acc != bigint_zero() {
    -acc
  } else {
    acc
  }
  { unscaled: signed_unscaled, scale: frac_digits, }
}

///|
/// Formats this `DecimalValue` as an exact decimal string preserving its declared `scale`.
pub fn DecimalValue::to_string(self : DecimalValue) -> String {
  let zero = bigint_zero()
  let is_neg = self.unscaled < zero
  let mag = if is_neg { -self.unscaled } else { self.unscaled }
  let digits = mag.to_string()
  let buf = StringBuilder()
  if is_neg {
    buf.write_char('-')
  }
  if self.scale <= 0 {
    buf.write_string(digits)
    return buf.to_string()
  }
  let dlen = digits.length()
  if dlen <= self.scale {
    buf.write_string("0.")
    for _i = 0; _i < self.scale - dlen; _i = _i + 1 {
      buf.write_char('0')
    }
    buf.write_string(digits)
  } else {
    let split = dlen - self.scale
    let arr = digits.to_array()
    for i = 0; i < split; i = i + 1 {
      buf.write_char(arr[i])
    }
    buf.write_char('.')
    for i = split; i < dlen; i = i + 1 {
      buf.write_char(arr[i])
    }
  }
  buf.to_string()
}

///|
pub fn DecimalValue::is_zero(self : DecimalValue) -> Bool {
  self.unscaled == bigint_zero()
}

///|
pub fn DecimalValue::signum(self : DecimalValue) -> Int32 {
  let z = bigint_zero()
  if self.unscaled > z {
    1
  } else if self.unscaled < z {
    -1
  } else {
    0
  }
}

///|
pub fn DecimalValue::neg(self : DecimalValue) -> DecimalValue {
  { unscaled: -self.unscaled, scale: self.scale, }
}

///|
pub fn DecimalValue::abs(self : DecimalValue) -> DecimalValue {
  let z = bigint_zero()
  if self.unscaled < z {
    { unscaled: -self.unscaled, scale: self.scale, }
  } else {
    self
  }
}

///|
/// Rescales this decimal to `target_scale` (multiplying by powers of 10 when upscaling,
/// truncating toward zero when downscaling).
pub fn DecimalValue::rescale(
  self : DecimalValue,
  target_scale : Int32,
) -> DecimalValue raise DecimalError {
  if target_scale < 0 {
    raise DecimalError::InvalidScale(
      scale=target_scale,
      detail="target scale must be non-negative",
    )
  }
  if target_scale == self.scale {
    return self
  }
  if target_scale > self.scale {
    let factor = bigint_pow10(target_scale - self.scale)
    { unscaled: self.unscaled * factor, scale: target_scale, }
  } else {
    let divisor = bigint_pow10(self.scale - target_scale)
    { unscaled: self.unscaled / divisor, scale: target_scale, }
  }
}

///|
/// Strips trailing fractional zeros while keeping `scale >= 0` (zero normalizes to `0` at scale `0`).
pub fn DecimalValue::normalize(self : DecimalValue) -> DecimalValue {
  let zero = bigint_zero()
  if self.unscaled == zero {
    return { unscaled: zero, scale: 0, }
  }
  let ten = bigint_ten()
  let mut u = self.unscaled
  let mut s = self.scale
  while s > 0 && u % ten == zero {
    u = u / ten
    s = s - 1
  }
  { unscaled: u, scale: s, }
}

///|
fn align_pair(
  lhs : DecimalValue,
  rhs : DecimalValue,
) -> (@bigint.BigInt, @bigint.BigInt, Int32) {
  if lhs.scale == rhs.scale {
    (lhs.unscaled, rhs.unscaled, lhs.scale)
  } else if lhs.scale > rhs.scale {
    let factor = bigint_pow10(lhs.scale - rhs.scale)
    (lhs.unscaled, rhs.unscaled * factor, lhs.scale)
  } else {
    let factor = bigint_pow10(rhs.scale - lhs.scale)
    (lhs.unscaled * factor, rhs.unscaled, rhs.scale)
  }
}

///|
/// Mathematically compares two `DecimalValue`s regardless of differing scales (`1.50` == `1.5`).
/// Returns `-1`, `0`, or `1`.
pub fn DecimalValue::compare(
  self : DecimalValue,
  other : DecimalValue,
) -> Int32 {
  let (a, b, _s) = align_pair(self, other)
  if a < b {
    -1
  } else if a > b {
    1
  } else {
    0
  }
}

///|
/// Returns true if two `DecimalValue`s represent the exact same mathematical number.
pub fn DecimalValue::numeric_eq(
  self : DecimalValue,
  other : DecimalValue,
) -> Bool {
  self.compare(other) == 0
}

///|
/// Exact addition, preserving `max(self.scale, other.scale)`.
pub fn DecimalValue::add(
  self : DecimalValue,
  other : DecimalValue,
) -> DecimalValue {
  let (a, b, s) = align_pair(self, other)
  { unscaled: a + b, scale: s, }
}

///|
/// Exact subtraction, preserving `max(self.scale, other.scale)`.
pub fn DecimalValue::sub(
  self : DecimalValue,
  other : DecimalValue,
) -> DecimalValue {
  let (a, b, s) = align_pair(self, other)
  { unscaled: a - b, scale: s, }
}

///|
/// Exact multiplication, producing `scale = self.scale + other.scale` without `Int64` overflow.
pub fn DecimalValue::mul(
  self : DecimalValue,
  other : DecimalValue,
) -> DecimalValue {
  { unscaled: self.unscaled * other.unscaled, scale: self.scale + other.scale, }
}

///|
/// Exact truncating division to `target_scale` decimal places (truncated toward zero).
pub fn DecimalValue::div_trunc(
  self : DecimalValue,
  other : DecimalValue,
  target_scale : Int32,
) -> DecimalValue raise DecimalError {
  if target_scale < 0 {
    raise DecimalError::InvalidScale(
      scale=target_scale,
      detail="division target_scale must be non-negative",
    )
  }
  if other.is_zero() {
    raise DecimalError::DivisionByZero
  }
  let shift = target_scale + other.scale - self.scale
  let quotient = if shift >= 0 {
    self.unscaled * bigint_pow10(shift) / other.unscaled
  } else {
    self.unscaled / (other.unscaled * bigint_pow10(-shift))
  }
  { unscaled: quotient, scale: target_scale, }
}

///|
/// Checks whether this decimal fits within SQL `DECIMAL(precision, scale)` without overflow
/// or fractional truncation.
pub fn DecimalValue::fits_precision(
  self : DecimalValue,
  precision : Int32,
  scale : Int32,
) -> Bool {
  if precision < 1 || precision > 38 || scale < 0 || scale > precision {
    return false
  }
  let norm = self.normalize()
  if norm.scale > scale {
    return false
  }
  let scaled_mag = {
    let mag = if norm.unscaled < bigint_zero() {
      -norm.unscaled
    } else {
      norm.unscaled
    }
    if scale == norm.scale {
      mag
    } else {
      mag * bigint_pow10(scale - norm.scale)
    }
  }
  scaled_mag < bigint_pow10(precision)
}
