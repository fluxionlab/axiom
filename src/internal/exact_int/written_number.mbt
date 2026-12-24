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
/// The integer a number of JSON writes, whatever way it is written: `1`, `1.0`, `10e-1`. `None`
/// for one that is no integer, however close it comes to one.
fn whole_from_written(text : String) -> @bigint.BigInt? {
  guard @text.split_written_number(text) is Some((negative, digits, shift)) else {
    return None
  }
  whole_from_digits(negative, digits, shift)
}

///|
/// The decimal `text` writes, with or without an exponent; none that moves the point more than
/// 1000 places.
pub fn decimal_from_written(text : String) -> @core.DecimalValue? {
  guard @text.without_exponent(text) is Some(fixed) else { return None }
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
/// which no float is keeps the digits it is written in.
pub fn text_from_json_number(number : Double, repr : String?) -> String {
  match (value_from_json_number(number, repr), repr) {
    (Int(n), _) => n.to_string()
    (_, Some(text)) => {
      let text = text.trim().to_owned()
      // An exponent no one can compute with: the text is all there is.
      if @text.split_written_number(text) is None {
        text
      } else {
        @text.number_text(number, Some(text))
      }
    }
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

///|
/// A number that a declaration writes, for a column it is compared with: an integer, or else the
/// `Float` it is read as, or the decimal it writes where no `Float` is that.
pub fn literal_from_json_number(
  number : Double,
  repr : String?,
) -> @driver.SqlValue {
  match (value_from_json_number(number, repr), repr) {
    (Float(number), Some(text)) =>
      match
        (
          decimal_from_written(text.trim().to_owned()),
          decimal_from_written(@text.number_text(number, None)),
        ) {
        (Some(written), Some(held)) if written.compare(held) != 0 =>
          Decimal(written)
        _ => Float(number)
      }
    (value, _) => value
  }
}

///|
/// Whether `value`, an `Int`, a `Float` or a `Decimal`, is less than the number or the text of
/// JSON it is compared with (below 0), the same, or more. A `Float` is compared with the `Float`
/// that the number is read as, the others with the number as it is written. `None` if the two
/// cannot be compared.
pub fn compare_with_json(value : @driver.SqlValue, json : Json) -> Int32? {
  match (value, json) {
    (Float(a), Number(b, ..)) => compare(Float(a), Float(b))
    (Int(_) | Decimal(_), Number(n, repr~)) =>
      compare(value, literal_from_json_number(n, repr))
    (Decimal(a), String(text)) =>
      Some(a.compare(@core.DecimalValue::from_string(text))) catch {
        _ => None
      }
    _ => None
  }
}

///|
/// Compares two numbers, exactly: neither is turned into a `Float` first. `None` for what is no
/// number.
pub fn compare(a : @driver.SqlValue, b : @driver.SqlValue) -> Int32? {
  match (a, b) {
    (Int(x), Int(y)) => Some(x.compare(y))
    (Decimal(x), Decimal(y)) => Some(x.compare(y))
    (Float(x), Float(y)) =>
      if x.is_nan() || y.is_nan() {
        None
      } else {
        Some(x.compare(y))
      }
    (Float(x), Int(_) | Decimal(_)) => compare_float(x, b)
    (Int(_) | Decimal(_), Float(y)) => compare_float(y, a).map(order => -order)
    (Int(x), Decimal(y)) => exact_decimal(Int(x)).map(x => x.compare(y))
    (Decimal(x), Int(y)) => exact_decimal(Int(y)).map(y => x.compare(y))
    _ => None
  }
}

///|
/// Compares a float with an `Int` or a `Decimal`.
fn compare_float(number : Double, other : @driver.SqlValue) -> Int32? {
  if number.is_nan() {
    return None
  }
  if number.is_inf() {
    return Some(if number > 0.0 { 1 } else { -1 })
  }
  match (exact_decimal(Float(number)), exact_decimal(other)) {
    (Some(x), Some(y)) => Some(x.compare(y))
    _ => None
  }
}

///|
/// A number as a decimal. A `Float` that is no integer is the number of its shortest text.
fn exact_decimal(value : @driver.SqlValue) -> @core.DecimalValue? {
  match value {
    Int(n) => Some(@core.DecimalValue::from_int64(n)) catch { _ => None }
    Float(number) => decimal_from_written(@text.number_text(number, None))
    Decimal(number) => Some(number)
    _ => None
  }
}
