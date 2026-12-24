// The numbers among the secrets. One number is written in many ways: `1e+20` by PostgreSQL and by
// native, `1.0e+20` by SQLite, in plain digits by js, and with zeros and an exponent as anybody
// likes. So a number is looked for in a text by what it is, and not by how it is written.

///|
/// Two numbers that differ by less, of the number itself, are the same one to who writes 15 digits
/// of it, as older versions of SQLite do.
const AS_ONE_IN_FIFTEEN_DIGITS : Double = 5.0e-15

///|
priv struct NearNumber {
  value : Double
  stands : Stands
  /// Only what is written with an exponent is taken for it. The number has more digits than a
  /// `Double` holds, and one next to it is another number where all digits are written.
  only_with_exponent : Bool
}

///|
priv struct Numbers {
  /// By the digits without the zeros around them, and the places the point is moved to the right.
  exact : Map[(String, Int64), Stands]
  near : Array[NearNumber]
}

///|
/// A number of fewer than four digits, all written, may be anything.
fn stands_of(digits : Int64) -> Stands {
  if digits < 4L {
    AsWord
  } else {
    AsNumber
  }
}

///|
/// Without the sign, which is told.
fn Numbers::note(self : Numbers, text : String) -> Unit {
  guard @text.number_of_text(text) is Some((_, digits, shift)) else { return }
  let length = digits.length().to_int64()
  let stands = stands_of(
    if shift >= 0L {
      length + shift
    } else if 1L - shift > length {
      1L - shift
    } else {
      length
    },
  )
  self.exact.set((digits, shift), stands)
  if length > 15L && double_of(text) is Some(value) {
    self.near.push({ value: value.abs(), stands, only_with_exponent: true, })
  }
}

///|
fn Numbers::note_double(self : Numbers, value : Double) -> Unit {
  let text = value.to_string()
  self.note(text)
  if value.floor() != value {
    let stands = match @text.number_of_text(text) {
      Some((_, digits, shift)) => self.exact.get((digits, shift))
      None => None
    }
    self.near.push({
      value: value.abs(),
      stands: stands.unwrap_or(AsNumber),
      only_with_exponent: false,
    })
  }
}

///|
fn double_of(text : String) -> Double? {
  Some(@string.parse_double(text)) catch {
    _ => None
  }
}

///|
/// How the secret that `text` writes has to stand, if it writes one.
fn Numbers::get(self : Numbers, text : String) -> Stands? {
  guard @text.number_of_text(text) is Some((_, digits, shift)) else {
    return None
  }
  if self.exact.get((digits, shift)) is Some(stands) {
    return Some(stands)
  }
  guard !self.near.is_empty() && double_of(text) is Some(value) else {
    return None
  }
  let value = value.abs()
  let exponent = text.contains("e") || text.contains("E")
  for near in self.near {
    if (exponent || !near.only_with_exponent) &&
      (value - near.value).abs() <= near.value * AS_ONE_IN_FIFTEEN_DIGITS {
      return Some(near.stands)
    }
  }
  None
}

///|
/// Where the digits of `text` from `start` on end.
fn end_of_digits(text : String, start : Int32) -> Int32 {
  let mut at = start
  while at < text.length() && is_digit(text.code_unit_at(at)) {
    at += 1
  }
  at
}

///|
/// Where the number at `start` ends without its exponent and with it.
fn ends_of_number(text : String, start : Int32) -> (Int32, Int32) {
  let mut end = end_of_digits(text, start)
  if end < text.length() && text.code_unit_at(end) is '.' {
    let after = end_of_digits(text, end + 1)
    if after > end + 1 {
      end = after
    }
  }
  guard end < text.length() && text.code_unit_at(end) is ('e' | 'E') else {
    return (end, end)
  }
  let digits = if end + 1 < text.length() &&
    text.code_unit_at(end + 1) is ('+' | '-') {
    end + 2
  } else {
    end + 1
  }
  let after = end_of_digits(text, digits)
  (end, if after > digits { after } else { end })
}

///|
/// Adds where a secret number is written in `text`.
fn Numbers::find(
  self : Numbers,
  text : String,
  found : Array[(Int32, Int32)],
) -> Unit {
  if self.exact.is_empty() {
    return
  }
  let mut start = 0
  while start < text.length() {
    let unit = text.code_unit_at(start)
    let starts = is_digit(unit) ||
      (
        unit is '.' &&
        start + 1 < text.length() &&
        is_digit(text.code_unit_at(start + 1))
      )
    if !starts {
      start += 1
      continue
    }
    let (plain, whole) = ends_of_number(text, start)
    // An `e` with digits after it may also be the next word.
    for end in (if whole > plain { [whole, plain] } else { [plain] }) {
      let written = text.unsafe_substring(start~, end~)
      guard self.get(written) is Some(stands) else { continue }
      let digits = written.iter().filter(c => c is ('0'..<='9')).count()
      let stands = if stands_of(digits.to_int64()) is AsWord {
        AsWord
      } else {
        stands
      }
      if stands.holds(text, start, end) {
        found.push((start, end))
        break
      }
    }
    start = whole
  }
}
