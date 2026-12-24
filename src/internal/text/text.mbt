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
    if !text.unsafe_get(i).is_surrogate() {
      continue i + 1
    }
    if !is_pair_at(text, i) {
      return true
    }
    continue i + 2
  }
  false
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
