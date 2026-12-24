// The numbers of JSON the framework writes. A number of JSON is held as a `Double` and, where it was
// kept, its text; what the `Double` does not hold is only in the text. So every number made of a
// value of a row is made here, and `canonical_json_stringify` writes what the text says.

///|
/// The largest integer below which no two integers are the same `Double`.
let max_safe_integer : Int64 = 9007199254740991L

///|
/// The sign, the digits and the places the point is moved to the right, of a number written in
/// decimal: `-1.50e3` is `(true, "150", 1)`, and zero is `(false, "0", 0)`.
pub fn split_written_number(text : String) -> (Bool, String, Int64)? {
  let (negative, rest) = if text.has_prefix("-") {
    (true, text[1:])
  } else if text.has_prefix("+") {
    (false, text[1:])
  } else {
    (false, text[:])
  }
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
  let moved = match exponent {
    Some(e) =>
      match written_exponent(e) {
        Some(n) => n
        None => return None
      }
    None => 0L
  }
  Some((negative, digits, moved - after.length().to_int64()))
}

///|
/// The exponent `text` writes. One of more than 15 digits is that of no number anything reads.
fn written_exponent(text : StringView) -> Int64? {
  let (negative, digits) = if text.has_prefix("-") {
    (true, text[1:])
  } else if text.has_prefix("+") {
    (false, text[1:])
  } else {
    (false, text)
  }
  let significant = digits.trim_start(chars="0")
  guard digits.length() > 0 &&
    digits.iter().all(c => c is ('0'..<='9')) &&
    significant.length() <= 15 else {
    return None
  }
  let mut value = 0L
  for digit in significant {
    value = value * 10L + (digit.to_int() - '0'.to_int()).to_int64()
  }
  Some(if negative { -value } else { value })
}

///|
/// `split_written_number` with no zero at either end of the digits: two texts of one number have
/// the same.
fn number_of_text(text : String) -> (Bool, String, Int64)? {
  guard split_written_number(text) is Some((negative, digits, shift)) else {
    return None
  }
  if digits == "0" {
    return Some((negative, digits, shift))
  }
  let started = digits.trim_start(chars="0")
  let trimmed = started.trim_end(chars="0")
  Some(
    (
      negative,
      trimmed.to_owned(),
      shift + (started.length() - trimmed.length()).to_int64(),
    ),
  )
}

///|
/// The one text of the number `number_of_text` gives: in plain digits, or with an exponent where
/// that would take more than 40 zeros or places.
fn text_of_number(number : (Bool, String, Int64)) -> String {
  let (negative, digits, shift) = number
  let sign = if negative { "-" } else { "" }
  let point = digits.length().to_int64() + shift
  if shift >= 0L && point <= 40L {
    sign + digits + "0".repeat(shift.to_int())
  } else if shift < 0L && point > 0L {
    let at = point.to_int()
    sign + digits[:at].to_owned() + "." + digits[at:].to_owned()
  } else if shift < 0L && point > -40L {
    sign + "0." + "0".repeat(-point.to_int()) + digits
  } else {
    sign + digits + "e" + shift.to_string()
  }
}

///|
/// The JSON number `value` is. A `Double` does not hold every integer beyond 2^53, so one there
/// has its text with it.
pub fn json_of_int(value : Int64) -> Json {
  if value >= -max_safe_integer && value <= max_safe_integer {
    Json::number(value.to_double())
  } else {
    Json::number(value.to_double(), repr=value.to_string())
  }
}

///|
/// The integer a `Double` beyond 2^53 is, up to 2^65, which is beyond every sum with an `Int64`
/// that fits. The shortest text of one there may be that of another integer: 2^60 is written
/// 1152921504606847000. A `Double` beyond 2^65 is written in its shortest text, which reads back as
/// the same `Double` but is not all the digits of the integer it is.
fn whole_double_text(value : Double) -> String? {
  // NaN is in neither range.
  guard value.abs() > max_safe_integer.to_double() &&
    value.abs() < 36893488147419103232.0 else {
    return None
  }
  if value.abs() < 9223372036854775808.0 {
    Some(value.to_int64().to_string())
  } else {
    // A number this large is a multiple of 8.
    let eighth = @bigint.BigInt::from_int64((value / 8.0).to_int64())
    Some((eighth * @bigint.BigInt::from_int64(8L)).to_string())
  }
}

///|
/// The JSON number `value` is, with its text where the shortest one is that of another integer.
pub fn json_of_float(value : Double) -> Json {
  match whole_double_text(value) {
    Some(whole) if whole != value.to_string() => Json::number(value, repr=whole)
    _ => Json::number(value)
  }
}

///|
/// Parses JSON so that every number keeps its value: one that is not the `Double` it is read as,
/// or that is beyond 2^53, has its text with it, written in the one way
/// `canonical_json_stringify` writes it. So `stringify` writes `1`, `1.0` and `1e0` alike, as it
/// does after `@json.parse`. Whatever the framework stored is read here, where a number may be
/// given to a column or stored again.
pub fn parse_json(text : String) -> Json raise @json.ParseError {
  with_canonical_numbers(@json.parse(text, preserve_number_repr=true))
}

///|
fn with_canonical_numbers(value : Json) -> Json {
  match value {
    Number(n, repr=Some(text)) => {
      // An exponent no one can compute with: the text is all there is.
      guard split_written_number(text) is Some(_) else { return value }
      let canonical = canonical_number_text(n, Some(text))
      if n.abs() <= max_safe_integer.to_double() &&
        canonical == canonical_double_text(n) {
        Json::number(n)
      } else {
        Json::number(n, repr=canonical)
      }
    }
    Array(items) => Json::array(items.map(with_canonical_numbers))
    Object(map) => {
      let out : Map[String, Json] = Map([])
      map.each((k, v) => out.set(k, with_canonical_numbers(v)))
      Json::object(out)
    }
    _ => value
  }
}

///|
/// The canonical text of a JSON number. It is that of the `Double`, except for a number that has
/// its text with it and is another one: then the text says which, in one way for one number.
fn canonical_number_text(value : Double, repr : String?) -> String {
  let of_double = canonical_double_text(value)
  guard repr is Some(text) &&
    number_of_text(text.trim().to_owned()) is Some(written) &&
    number_of_text(of_double) != Some(written) else {
    return of_double
  }
  text_of_number(written)
}

///|
fn canonical_double_text(n : Double) -> String {
  if n.is_nan() {
    "\"[NaN]\""
  } else if n.is_inf() {
    if n > 0.0 {
      "\"[Infinity]\""
    } else {
      "\"[-Infinity]\""
    }
  } else if n == 0.0 {
    "0"
  } else if n.floor() == n && n.abs() <= max_safe_integer.to_double() {
    n.to_int64().to_string()
  } else {
    whole_double_text(n).unwrap_or(n.to_string())
  }
}
