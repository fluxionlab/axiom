// The numbers of JSON the framework reads and writes. A number of JSON is held as a `Double` and,
// where it was kept, its text; what the `Double` does not hold is only in the text. `parse_json`
// keeps the text, `json_text` and `canonical_json_stringify` write it, and an `Int64` becomes a
// number of JSON by `json_of_int` alone.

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
pub fn number_of_text(text : String) -> (Bool, String, Int64)? {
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
/// The text of `value`, where `Json::stringify` would write that of another integer.
fn text_not_the_shortest(value : Double) -> String? {
  match whole_double_text(value) {
    Some(whole) if whole != value.to_string() => Some(whole)
    _ => None
  }
}

///|
/// Gives every number of `value`, which was parsed with the texts of its numbers, the one text
/// `number_text` has for it, and none to a number that is the `Double` it was read as, up to
/// 2^53. `value` is changed in place. What is left to look into is kept in an array, not on the
/// stack: JSON may be nested deeper than that is.
fn with_one_text_each(value : Json) -> Json {
  let rest : Array[Json] = []
  let whole = number_or_left(value, rest)
  while rest.pop() is Some(next) {
    match next {
      Array(items) =>
        for i, item in items {
          if item is (Number(_) | Array(_) | Object(_)) {
            items[i] = number_or_left(item, rest)
          }
        }
      Object(map) => {
        let numbers : Array[(String, Json)] = []
        for key, item in map {
          match item {
            Number(_) => numbers.push((key, number_or_left(item, rest)))
            Array(_) | Object(_) => rest.push(item)
            _ => ()
          }
        }
        for number in numbers {
          map[number.0] = number.1
        }
      }
      _ => ()
    }
  }
  whole
}

///|
/// Whether `text` is a number of at most 15 digits without an exponent. No two such numbers are
/// the same `Double`, so the shortest text of the one it is read as is that of the number: there
/// is nothing to keep. Nearly every number is one, and is told from the others at a glance.
fn is_held_by_double(text : String) -> Bool {
  let mut digits = 0
  for i in 0..<text.length() {
    match text.unsafe_get(i) {
      '0'..<='9' => digits += 1
      '.' | '-' => ()
      _ => return false
    }
  }
  digits <= 15
}

///|
fn number_or_left(value : Json, rest : Array[Json]) -> Json {
  match value {
    Number(n, repr=Some(text)) => {
      if is_held_by_double(text) {
        return Json::number(n)
      }
      // An exponent no one can compute with: the text is all there is.
      guard split_written_number(text) is Some(_) else { return value }
      let one = number_text(n, Some(text))
      if n.abs() <= max_safe_integer.to_double() && one == double_text(n) {
        Json::number(n)
      } else {
        Json::number(n, repr=one)
      }
    }
    Array(_) | Object(_) => {
      rest.push(value)
      value
    }
    _ => value
  }
}

///|
/// The text of a JSON number in canonical JSON. It is that of the `Double`, except for a number that has
/// its text with it and is another one: then the text says which, in one way for one number.
pub fn number_text(value : Double, repr : String?) -> String {
  let of_double = double_text(value)
  guard repr is Some(text) &&
    number_of_text(text.trim().to_owned()) is Some(written) &&
    number_of_text(of_double) != Some(written) else {
    return of_double
  }
  text_of_number(written)
}

///|
fn double_text(n : Double) -> String {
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

///|
/// `text`, a number written with or without an exponent, without one. `None` for an exponent that
/// moves the point more than 1000 places.
pub fn without_exponent(text : String) -> String? {
  if !text.contains("e") && !text.contains("E") {
    return Some(text)
  }
  guard split_written_number(text) is Some((negative, digits, shift)) &&
    shift >= -1000L &&
    shift <= 1000L else {
    return None
  }
  let sign = if negative { "-" } else { "" }
  let places = shift.to_int()
  if places >= 0 {
    return Some(sign + digits + "0".repeat(places))
  }
  let padded = "0".repeat(1 - places) + digits
  let point = padded.length() + places
  Some(
    sign +
    padded[:point].trim_start(chars="0").to_owned().pad_start(1, '0') +
    "." +
    padded[point:].to_owned(),
  )
}

///|
/// Whether `value`, a number of JSON without its text, may be another integer than the one that
/// was written: a `Double` beyond 2^53 - 1 is read from more integers than one.
pub fn may_be_rounded(value : Double, repr : String?) -> Bool {
  repr.map(text => text.trim().length() > 0) != Some(true) &&
  value.abs() > max_safe_integer.to_double()
}

///|
/// Whether two pieces of JSON stand for the same value: numbers by their exact amount, however they
/// are written, objects in whatever order their keys are, and the rest letter by letter. `Json`
/// compares its numbers as floats, to which 9007199254740992 and 9007199254740993 are one. What is
/// left to compare is kept in an array, not on the stack: JSON may be nested deeper than that is.
pub fn is_same_json(a : Json, b : Json) -> Bool {
  let rest = [(a, b)]
  while rest.pop() is Some((a, b)) {
    let is_same = match (a, b) {
      (Null, Null) | (True, True) | (False, False) => true
      (String(a), String(b)) => a == b
      (Number(a, repr=written_a), Number(b, repr=written_b)) =>
        number_text(a, written_a) == number_text(b, written_b)
      (Array(a), Array(b)) => {
        for i, item in a {
          if b.get(i) is Some(other) {
            rest.push((item, other))
          }
        }
        a.length() == b.length()
      }
      (Object(a), Object(b)) => {
        let mut found = 0
        for key, field in a {
          if b.get(key) is Some(other) {
            rest.push((field, other))
            found += 1
          }
        }
        found == a.length() && found == b.length()
      }
      _ => false
    }
    if !is_same {
      return false
    }
  }
  true
}

///|
/// `value` with the keys of its objects sorted: `json_text` then writes one text for one value,
/// numbers by their exact amount. The counters of sequences are stored under it.
pub fn json_with_sorted_keys(value : Json) -> Json {
  match value {
    Object(fields) => {
      let keys = fields.keys().to_array()
      keys.sort()
      let sorted : Map[String, Json] = Map([])
      for key in keys {
        if fields.get(key) is Some(field) {
          sorted[key] = json_with_sorted_keys(field)
        }
      }
      Json::object(sorted)
    }
    Array(items) => Json::array(items.map(json_with_sorted_keys))
    other => other
  }
}

///|
/// The texts earlier versions wrote for the JSON `text`, which `json_text` wrote; those that are
/// `text` itself are left out. They read every number as a float, and wrote an integer beyond 2^53
/// at first in the shortest text of the float and later as the integer the float is. What is stored
/// under such a text belongs to every number that is the same float.
pub fn json_texts_of_earlier_versions(text : String) -> Array[String] {
  let value = parse_json_of_any_depth(text) catch { _ => return [] }
  let texts : Array[String] = []
  for
    number in [
      (n : Double) => Json::number(n),
      n => {
        if n.is_inf() {
          Json::number(n)
        } else {
          Json::number(n, repr=n.to_string())
        }
      },
    ] {
    let before = json_text(with_numbers(value, number))
    if before != text && !texts.contains(before) {
      texts.push(before)
    }
  }
  texts
}

///|
/// `value` with each of its numbers as `number` makes it of the float.
fn with_numbers(value : Json, number : (Double) -> Json) -> Json {
  match value {
    Number(n, ..) => number(n)
    Array(items) => Json::array(items.map(item => with_numbers(item, number)))
    Object(fields) =>
      Json::object(fields.map((_, field) => with_numbers(field, number)))
    other => other
  }
}
