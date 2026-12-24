// Integers of numbers that are written or held in another form: JSON numbers, floats, decimals
// and texts. An integer beyond `Int64` is a `BigInt` until the one that uses it asks whether the
// outcome fits.

///|
/// More digits than any number has whose sum with an `Int64` is an `Int64`.
let max_digits : Int64 = 40L

///|
/// The largest integer below which no two integers are the same `Double`.
let max_safe : Double = 9007199254740991.0

///|
/// The `Int64` that `value` is.
pub fn from_whole(value : @bigint.BigInt) -> Int64? {
  if value.compare_int64(9223372036854775807L) > 0 ||
    value.compare_int64(-9223372036854775808L) < 0 {
    None
  } else {
    Some(value.to_int64())
  }
}

///|
/// The integer `text` writes in decimal digits, with one sign or none before them.
pub fn whole_from_text(text : String) -> @bigint.BigInt? {
  guard split_sign(text) is (negative, digits) &&
    digits.length() > 0 &&
    digits.iter().all(c => c is ('0'..<='9')) else {
    return None
  }
  whole_from_digits(negative, digits.to_owned(), 0L)
}

///|
fn split_sign(text : String) -> (Bool, StringView) {
  if text.has_prefix("-") {
    (true, text[1:])
  } else if text.has_prefix("+") {
    (false, text[1:])
  } else {
    (false, text[:])
  }
}

///|
/// The integer of `digits` with the point moved `shift` places to the right.
fn whole_from_digits(
  negative : Bool,
  digits : String,
  shift : Int64,
) -> @bigint.BigInt? {
  let significant = digits.trim_start(chars="0")
  let trimmed = significant.trim_end(chars="0")
  if trimmed.length() == 0 {
    return Some(@bigint.BigInt::from_int64(0L))
  }
  let zeros = (significant.length() - trimmed.length()).to_int64()
  guard add(shift, zeros) is Some(zeros) &&
    zeros >= 0L &&
    zeros <= max_digits &&
    trimmed.length().to_int64() + zeros <= max_digits else {
    return None
  }
  let ten = @bigint.BigInt::from_int64(10L)
  let mut value = @bigint.BigInt::from_int64(0L)
  for digit in trimmed {
    value = value * ten +
      @bigint.BigInt::from_int64((digit.to_int() - '0'.to_int()).to_int64())
  }
  for _ in 0L..<zeros {
    value = value * ten
  }
  Some(if negative { -value } else { value })
}

///|
/// The sign, the digits and the places the point is moved to the right, of a number written in
/// decimal: `-1.50e3` is `(true, "150", 1)`.
fn split_written(text : String) -> (Bool, String, Int64)? {
  let (negative, rest) = split_sign(text)
  let (mantissa, exponent) = match rest.find("e") {
    Some(i) => (rest[:i], Some(rest[i + 1:]))
    None =>
      match rest.find("E") {
        Some(i) => (rest[:i], Some(rest[i + 1:]))
        None => (rest, None)
      }
  }
  let (before, after) = match mantissa.find(".") {
    Some(i) => (mantissa[:i].to_owned(), mantissa[i + 1:].to_owned())
    None => (mantissa.to_owned(), "")
  }
  let digits = before + after
  guard digits.length() > 0 && digits.iter().all(c => c is ('0'..<='9')) else {
    return None
  }
  if digits.iter().all(c => c == '0') {
    return Some((false, "0", 0L))
  }
  // An exponent that no `Int64` holds makes a fraction or a number far beyond every range.
  let moved = match exponent {
    Some(e) =>
      match from_text(e.to_owned()) {
        Some(n) => n
        None => return None
      }
    None => 0L
  }
  sub(moved, after.length().to_int64()).map(shift => (negative, digits, shift))
}

///|
/// The integer a number of JSON writes, whatever way it is written: `1`, `1.0`, `10e-1`. `None`
/// for one that is no integer, however close it comes to one.
fn whole_from_written(text : String) -> @bigint.BigInt? {
  guard split_written(text) is Some((negative, digits, shift)) else {
    return None
  }
  whole_from_digits(negative, digits, shift)
}

///|
/// The decimal `text` writes, with or without an exponent; none that moves the point more than
/// 1000 places.
pub fn decimal_from_written(text : String) -> @core.DecimalValue? {
  let fixed = if text.contains("e") || text.contains("E") {
    guard split_written(text) is Some((negative, digits, shift)) &&
      shift >= -1000L &&
      shift <= 1000L else {
      return None
    }
    let sign = if negative { "-" } else { "" }
    let places = shift.to_int()
    if places >= 0 {
      sign + digits + "0".repeat(places)
    } else {
      let padded = "0".repeat(1 - places) + digits
      let point = padded.length() + places
      sign +
      padded[:point].trim_start(chars="0").to_owned().pad_start(1, '0') +
      "." +
      padded[point:].to_owned()
    }
  } else {
    text
  }
  Some(@core.DecimalValue::from_string(fixed)) catch {
    _ => None
  }
}

///|
/// The integer a JSON number is. `repr` is its text, where it was kept, and decides alone. A
/// number without its text may have been rounded when it was parsed: beyond 2^53 - 1, where
/// that can make another integer of it, it is refused.
///
/// The error says what is wrong with the number.
pub fn whole_from_json_number(
  number : Double,
  repr : String?,
) -> Result[@bigint.BigInt, String] {
  if repr is Some(text) && text.trim().length() > 0 {
    return match whole_from_written(text.trim().to_owned()) {
      Some(value) => Ok(value)
      None => Err("'" + text + "' is no Int64")
    }
  }
  match from_double(number) {
    Some(value) if number.abs() <= max_safe =>
      Ok(@bigint.BigInt::from_int64(value))
    Some(_) =>
      Err(
        "'" +
        number.to_string() +
        "' may have been rounded when it was parsed: keep the text of the number (`preserve_number_repr=true`) or write it as a string",
      )
    None => Err("'" + number.to_string() + "' is no Int64")
  }
}

///|
/// `whole_from_json_number` for an `Int` column.
pub fn from_json_number(
  number : Double,
  repr : String?,
) -> Result[Int64, String] {
  match whole_from_json_number(number, repr) {
    Ok(value) =>
      match from_whole(value) {
        Some(n) => Ok(n)
        None => Err("'" + value.to_string() + "' is no Int64")
      }
    Err(message) => Err(message)
  }
}

///|
/// A JSON number that is read without regard to a column: the integer its text writes, or a
/// `Float`. One without its text is the number the float is.
pub fn value_from_json_number(
  number : Double,
  repr : String?,
) -> @driver.SqlValue {
  if from_json_number(number, repr) is Ok(n) {
    return Int(n)
  }
  if repr is None && from_double(number) is Some(n) {
    return Int(n)
  }
  Float(number)
}

///|
/// A JSON number for a column of text: as `value_from_json_number` reads it, except that one
/// which a float has no place for keeps the text it is written in.
pub fn text_from_json_number(number : Double, repr : String?) -> String {
  match (value_from_json_number(number, repr), repr) {
    (Int(n), _) => n.to_string()
    (_, Some(text)) if number.abs() > max_safe => text.trim().to_owned()
    _ => number.to_string()
  }
}

///|
/// The integer `value` is; `None` for a value that is no integer. A text is one of digits.
pub fn whole_from_value(value : @driver.SqlValue) -> @bigint.BigInt? {
  match value {
    Int(n) => Some(@bigint.BigInt::from_int64(n))
    Float(number) => whole_from_double(number)
    Decimal(number) => {
      let shortest = number.normalize()
      if shortest.scale == 0 {
        whole_from_text(shortest.to_string())
      } else {
        None
      }
    }
    Text(text) => whole_from_text(text.trim().to_owned())
    _ => None
  }
}

///|
/// The integer `number` is, up to 2^65, which is beyond every sum with an `Int64` that fits.
fn whole_from_double(number : Double) -> @bigint.BigInt? {
  match from_double(number) {
    Some(n) => Some(@bigint.BigInt::from_int64(n))
    None =>
      // A number this large is a multiple of 8.
      if number.abs() >= 9223372036854775808.0 &&
        from_double(number / 8.0) is Some(eighth) {
        Some(
          @bigint.BigInt::from_int64(eighth) * @bigint.BigInt::from_int64(8L),
        )
      } else {
        None
      }
  }
}

///|
/// The outcome of an operation on an `Int` and a `Float` that goes into an `Int` column.
#derive(Eq, Debug)
pub(all) enum Mixed {
  /// This integer, exactly.
  Exactly(Int64)
  /// What the floats give: nothing is lost by turning the `Int` into one.
  AsFloats
  /// The outcome is no `Int64`, or the `Int` is one no `Float` holds.
  Lost
}

///|
/// How to compute `lhs op rhs`, one of which is an `Int` and the other a `Float`.
pub fn mixed(
  op : @core.ScalarBinaryOp,
  lhs : @driver.SqlValue,
  rhs : @driver.SqlValue,
) -> Mixed {
  let int = match (lhs, rhs) {
    (Int(n), Float(_)) | (Float(_), Int(n)) => n
    _ => return AsFloats
  }
  if op is (Add | Sub | Mul) &&
    whole_from_value(lhs) is Some(a) &&
    whole_from_value(rhs) is Some(b) {
    let outcome = match op {
      Add => a + b
      Sub => a - b
      _ => a * b
    }
    return match from_whole(outcome) {
      Some(n) => Exactly(n)
      None => Lost
    }
  }
  if from_double(int.to_double()) == Some(int) {
    AsFloats
  } else {
    Lost
  }
}
