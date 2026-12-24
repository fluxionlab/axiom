// Integers of an `Int` column, made of other values or of each other. What does not come out as
// an `Int64` exactly is `None`; nothing wraps around, is cut or is put at the end of the range.

///|
let ten : Int64 = 10L

///|
/// The integer `text` writes in decimal digits, with one sign or none before them.
pub fn from_text(text : String) -> Int64? {
  let negative = text.has_prefix("-")
  let digits = if negative || text.has_prefix("+") { text[1:] } else { text[:] }
  if digits.length() == 0 {
    return None
  }
  // Counted downwards: the range reaches one further there.
  let mut value = 0L
  for digit in digits {
    guard digit is ('0'..<='9') else { return None }
    guard mul(value, ten) is Some(shifted) &&
      sub(shifted, (digit.to_int() - '0'.to_int()).to_int64()) is Some(next) else {
      return None
    }
    value = next
  }
  if negative {
    Some(value)
  } else {
    neg(value)
  }
}

///|
/// The integer `number` is; 2^63 itself is beyond the range.
pub fn from_double(number : Double) -> Int64? {
  guard number >= -9223372036854775808.0 && number < 9223372036854775808.0 else {
    return None
  }
  let value = number.to_int64()
  if value.to_double() == number {
    Some(value)
  } else {
    None
  }
}

///|
pub fn add(a : Int64, b : Int64) -> Int64? {
  let sum = a + b
  if (sum >= a) == (b >= 0L) {
    Some(sum)
  } else {
    None
  }
}

///|
pub fn sub(a : Int64, b : Int64) -> Int64? {
  let difference = a - b
  if (difference <= a) == (b >= 0L) {
    Some(difference)
  } else {
    None
  }
}

///|
pub fn neg(a : Int64) -> Int64? {
  sub(0L, a)
}

///|
pub fn abs(a : Int64) -> Int64? {
  if a < 0L {
    neg(a)
  } else {
    Some(a)
  }
}

///|
pub fn mul(a : Int64, b : Int64) -> Int64? {
  if a == 0L || b == 0L {
    return Some(0L)
  }
  // The quotient below is itself out of range for these two.
  if a == -1L {
    return neg(b)
  }
  if b == -1L {
    return neg(a)
  }
  let product = a * b
  if product / b == a {
    Some(product)
  } else {
    None
  }
}

///|
/// `a / b` cut towards zero; `None` for a `b` of 0.
pub fn div(a : Int64, b : Int64) -> Int64? {
  if b == 0L {
    None
  } else if b == -1L {
    neg(a)
  } else {
    Some(a / b)
  }
}
