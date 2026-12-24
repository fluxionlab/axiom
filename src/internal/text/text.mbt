///|
/// Whether `text` has half of a surrogate pair without the other half. Such
/// text has no form in UTF-8, so no database holds it, and `@utf8.encode` ends
/// a native process on it.
#cfg(target="js")
pub fn has_half_pair(text : String) -> Bool {
  !js_is_well_formed(text)
}

///|
#cfg(target="js")
extern "js" fn js_is_well_formed(text : String) -> Bool =
  #| (text) => text.isWellFormed()

///|
/// Whether `text` has half of a surrogate pair without the other half. Such
/// text has no form in UTF-8, so no database holds it, and `@utf8.encode` ends
/// a native process on it.
#cfg(not(target="js"))
pub fn has_half_pair(text : String) -> Bool {
  let end = text.length()
  for i = 0; i < end; {
    let block_end = i + SCANNED_BLOCK
    if block_end <= end && !block_has_surrogate(text, i) {
      continue block_end
    }
    // A pair may reach over the end of a block: the next begins after it.
    let stop = if block_end < end { block_end } else { end }
    let next = for j = i; j < stop; {
      if !text.unsafe_get(j).is_surrogate() {
        continue j + 1
      }
      if !is_pair_at(text, j) {
        return true
      }
      continue j + 2
    } nobreak {
      j
    }
    continue next
  }
  false
}

///|
#cfg(not(target="js"))
const SCANNED_BLOCK : Int32 = 64

///|
/// Whether any of the `SCANNED_BLOCK` code units from `start` is a surrogate. It
/// looks at all of them whatever it finds: with no way out of the loop the C
/// compiler tests several at once, ten times as fast as one after the other.
#cfg(not(target="js"))
fn block_has_surrogate(text : String, start : Int32) -> Bool {
  let mut found = 0
  for i in 0..<SCANNED_BLOCK {
    let is_surrogate = (text.unsafe_get(start + i).to_int() & 0xF800) == 0xD800
    found = found | (if is_surrogate { 1 } else { 0 })
  }
  found != 0
}

///|
/// Whether a whole surrogate pair begins at `i`.
fn is_pair_at(text : String, i : Int32) -> Bool {
  i >= 0 &&
  i + 1 < text.length() &&
  text.unsafe_get(i).is_leading_surrogate() &&
  text.unsafe_get(i + 1).is_trailing_surrogate()
}

///|
/// Whether the code unit at `i` is half of a surrogate pair without the other.
pub fn is_half_pair_at(text : String, i : Int32) -> Bool {
  text.unsafe_get(i).is_surrogate() &&
  !is_pair_at(text, i) &&
  !is_pair_at(text, i - 1)
}

///|
/// `text` with U+FFFD for each half of a surrogate pair. For the text of an
/// error, which is written to logs and to the database to tell what happened;
/// never for a value, which would become another.
pub fn without_half_pairs(text : String) -> String {
  if !has_half_pair(text) {
    return text
  }
  let out = StringBuilder()
  let mut from = 0
  for i in 0..<text.length() {
    if is_half_pair_at(text, i) {
      out.write_string(text.unsafe_substring(start=from, end=i))
      out.write_char('\u{FFFD}')
      from = i + 1
    }
  }
  out.write_string(text.unsafe_substring(start=from, end=text.length()))
  out.to_string()
}

///|
/// The JSON text of `value`. The framework writes JSON by this alone:
/// `Json::stringify` ends the process where the second half of a surrogate pair
/// stands without the first next to a character it escapes. A half is written as
/// it is, so that the text is refused, like any other that has one, by the
/// driver it is given to.
pub fn json_text(value : Json) -> String {
  if !json_has_half_pair(value) {
    return value.stringify()
  }
  let out = StringBuilder()
  write_json_with_half_pairs(out, value)
  out.to_string()
}

///|
/// The value of the JSON text `text`. The framework reads JSON by this alone:
/// `@json.parse` ends the process where the second half of a surrogate pair
/// stands without the first outside of a string. No JSON has a half there, so
/// it is refused as other malformed text is. Within a string a half is read as
/// it is, as `json_text` writes it.
pub fn parse_json(text : String) -> Json raise @json.ParseError {
  if has_half_pair(text) && has_half_pair_outside_strings(text) {
    // As malformed with U+FFFD in its place, and reported where it stands.
    return @json.parse(without_half_pairs(text))
  }
  @json.parse(text)
}

///|
/// Whether half a surrogate pair is in no string of the JSON text `text`. In
/// text that is not JSON a string may be taken to begin or end elsewhere than it
/// does; `@json.parse` stops before that.
fn has_half_pair_outside_strings(text : String) -> Bool {
  let mut in_string = false
  for i = 0; i < text.length(); {
    let unit = text.unsafe_get(i)
    if unit == '"' {
      in_string = !in_string
    } else if in_string && unit == '\\' {
      continue i + 2
    } else if !in_string && is_half_pair_at(text, i) {
      return true
    }
    continue i + 1
  }
  false
}

///|
/// Whether a key or a string of `value`, at any depth, has half a surrogate pair.
/// To ask where the text of a value is not given to a driver, which would refuse
/// it: where it goes elsewhere, or back to the caller.
pub fn json_has_half_pair(value : Json) -> Bool {
  match value {
    String(text) => has_half_pair(text)
    Array(items) => items.iter().any(json_has_half_pair)
    Object(map) =>
      map
      .iter()
      .any(entry => has_half_pair(entry.0) || json_has_half_pair(entry.1))
    _ => false
  }
}

///|
fn write_json_with_half_pairs(out : StringBuilder, value : Json) -> Unit {
  match value {
    String(text) => write_string_with_half_pairs(out, text)
    Array(items) => {
      out.write_char('[')
      for i, item in items {
        if i > 0 {
          out.write_char(',')
        }
        write_json_with_half_pairs(out, item)
      }
      out.write_char(']')
    }
    Object(map) => {
      out.write_char('{')
      let mut first = true
      for key, item in map {
        if !first {
          out.write_char(',')
        }
        first = false
        write_string_with_half_pairs(out, key)
        out.write_char(':')
        write_json_with_half_pairs(out, item)
      }
      out.write_char('}')
    }
    other => out.write_string(other.stringify())
  }
}

///|
/// `text` as a JSON string: what is between two halves is written by
/// `Json::stringify`, without the quotes it puts around it.
fn write_string_with_half_pairs(out : StringBuilder, text : String) -> Unit {
  let write_whole = fn(start : Int32, end : Int32) {
    let quoted = Json::string(text.unsafe_substring(start~, end~)).stringify()
    out.write_string(quoted.unsafe_substring(start=1, end=quoted.length() - 1))
  }
  out.write_char('"')
  let mut from = 0
  for i in 0..<text.length() {
    if is_half_pair_at(text, i) {
      write_whole(from, i)
      out.write_string(text.unsafe_substring(start=i, end=i + 1))
      from = i + 1
    }
  }
  write_whole(from, text.length())
  out.write_char('"')
}

///|
/// `value` with `without_half_pairs` for each key and string, at any depth: for
/// what an error carries.
pub fn json_without_half_pairs(value : Json) -> Json {
  match value {
    String(text) => Json::string(without_half_pairs(text))
    Array(items) => Json::array(items.map(json_without_half_pairs))
    Object(map) => Json::object(fields_without_half_pairs(map))
    other => other
  }
}

///|
/// `json_without_half_pairs` for the fields of an object.
pub fn fields_without_half_pairs(
  fields : Map[String, Json],
) -> Map[String, Json] {
  let out : Map[String, Json] = Map([])
  for key, item in fields {
    out.set(without_half_pairs(key), json_without_half_pairs(item))
  }
  out
}
