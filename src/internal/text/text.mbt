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
/// stands without the first next to a character it escapes, and writes some
/// integers beyond 2^53 as others. A half is written as it is, so that the text
/// is refused, like any other that has one, by the driver it is given to.
pub fn json_text(value : Json) -> String {
  if !any_in_json(value, is_written_here) {
    return value.stringify()
  }
  let out = StringBuilder()
  write_json(out, value)
  out.to_string()
}

///|
/// The value of the JSON text `text`. The framework reads JSON by this alone:
/// `@json.parse` ends the process where the second half of a surrogate pair
/// stands without the first outside of a string. No JSON has a half there, so
/// it is refused as other malformed text is. Within a string a half is read as
/// it is, as `json_text` writes it, and a number keeps its value: it has its
/// text with it where a `Double` does not hold it.
pub fn parse_json(text : String) -> Json raise @json.ParseError {
  if has_half_pair(text) && has_half_pair_outside_strings(text) {
    // As malformed with U+FFFD in its place, and reported where it stands.
    return @json.parse(without_half_pairs(text))
  }
  with_one_text_each(@json.parse(text, preserve_number_repr=true))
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
///
/// Like all that goes through a value here it keeps what is left to look at in an
/// array: a call for each level would end the process where JSON is deep, which
/// the core library reads and writes at any depth.
pub fn json_has_half_pair(value : Json) -> Bool {
  any_in_json(value, fn(item) { item is String(text) && has_half_pair(text) })
}

///|
/// Whether `Json::stringify` cannot write the string or the number `item`.
fn is_written_here(item : Json) -> Bool {
  match item {
    String(text) => has_half_pair(text)
    Number(n, repr=None) => text_not_the_shortest(n) is Some(_)
    _ => false
  }
}

///|
/// Whether `found` a string or a number of `value`, at any depth, or a key has
/// half a surrogate pair.
fn any_in_json(value : Json, found : (Json) -> Bool) -> Bool {
  let rest : Array[Json] = []
  if found_or_left(value, rest, found) {
    return true
  }
  while rest.pop() is Some(next) {
    match next {
      Array(items) =>
        for item in items {
          if found_or_left(item, rest, found) {
            return true
          }
        }
      Object(map) =>
        for key, item in map {
          if has_half_pair(key) || found_or_left(item, rest, found) {
            return true
          }
        }
      _ => ()
    }
  }
  false
}

///|
/// Whether `value` is `found`. An array or an object is put in `rest`, to be
/// looked into later.
fn found_or_left(
  value : Json,
  rest : Array[Json],
  found : (Json) -> Bool,
) -> Bool {
  match value {
    Array(_) | Object(_) => {
      rest.push(value)
      false
    }
    _ => found(value)
  }
}

///|
/// An array or an object that is being written, with what is left of it.
priv enum OpenJson {
  Items(Iter[Json], mut first~ : Bool)
  Fields(Iter[(String, Json)], mut first~ : Bool)
}

///|
fn write_json(out : StringBuilder, value : Json) -> Unit {
  let open : Array[OpenJson] = []
  for next = Some(value) {
    match next {
      Some(String(text)) => write_string_with_half_pairs(out, text)
      Some(Array(items)) => {
        out.write_char('[')
        open.push(Items(items.iter(), first=true))
      }
      Some(Object(map)) => {
        out.write_char('{')
        open.push(Fields(map.iter(), first=true))
      }
      Some(Number(n, repr=None)) if text_not_the_shortest(n) is Some(text) =>
        out.write_string(text)
      Some(other) => out.write_string(other.stringify())
      None => ()
    }
    match open {
      [] => break
      [.., Items(items, first~) as top] =>
        match items.next() {
          Some(item) => {
            if !first {
              out.write_char(',')
            }
            top.first = false
            continue Some(item)
          }
          None => {
            out.write_char(']')
            ignore(open.pop())
            continue None
          }
        }
      [.., Fields(fields, first~) as top] =>
        match fields.next() {
          Some((key, item)) => {
            if !first {
              out.write_char(',')
            }
            top.first = false
            write_string_with_half_pairs(out, key)
            out.write_char(':')
            continue Some(item)
          }
          None => {
            out.write_char('}')
            ignore(open.pop())
            continue None
          }
        }
    }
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
/// An array or an object, and the one its content is to be written to.
priv enum CopiedJson {
  Items(Array[Json], to~ : Array[Json])
  Fields(Map[String, Json], to~ : Map[String, Json])
}

///|
/// `value` with `without_half_pairs` for each key and string, at any depth: for
/// what an error carries.
pub fn json_without_half_pairs(value : Json) -> Json {
  let rest : Array[CopiedJson] = []
  let whole = copy_or_leave(value, rest)
  copy_the_rest(rest)
  whole
}

///|
/// `json_without_half_pairs` for the fields of an object.
pub fn fields_without_half_pairs(
  fields : Map[String, Json],
) -> Map[String, Json] {
  let whole : Map[String, Json] = Map([])
  copy_the_rest([Fields(fields, to=whole)])
  whole
}

///|
/// `value` without half a surrogate pair. An array or an object is still empty:
/// it is put in `rest`, to be filled later.
fn copy_or_leave(value : Json, rest : Array[CopiedJson]) -> Json {
  match value {
    String(text) => Json::string(without_half_pairs(text))
    Array(items) => {
      let to = []
      rest.push(Items(items, to~))
      Json::array(to)
    }
    Object(fields) => {
      let to = Map([])
      rest.push(Fields(fields, to~))
      Json::object(to)
    }
    other => other
  }
}

///|
fn copy_the_rest(rest : Array[CopiedJson]) -> Unit {
  while rest.pop() is Some(next) {
    match next {
      Items(items, to~) =>
        for item in items {
          to.push(copy_or_leave(item, rest))
        }
      Fields(fields, to~) =>
        for key, item in fields {
          to.set(without_half_pairs(key), copy_or_leave(item, rest))
        }
    }
  }
}

///|
/// Those of `known` that `name` may have been meant for, the closest first and at most three:
/// the same but for case, or for few letters put in, left out, replaced or swapped with the next.
pub fn similar_names(name : String, known : ArrayView[String]) -> Array[String] {
  let asked = name.to_lower().to_array()
  let near : Array[(Int32, String)] = []
  for candidate in known {
    if candidate == name || near.iter().any(entry => entry.1 == candidate) {
      continue
    }
    let letters = candidate.to_lower().to_array()
    let longer = if asked.length() > letters.length() {
      asked.length()
    } else {
      letters.length()
    }
    let apart = letters_apart(asked, letters)
    if apart * 3 <= longer {
      near.push((apart, candidate))
    }
  }
  near.sort_by((a, b) => {
    let by_distance = a.0.compare(b.0)
    if by_distance != 0 {
      by_distance
    } else {
      a.1.lexical_compare(b.1)
    }
  })
  near.iter().take(3).map(entry => entry.1).collect()
}

///|
/// How many letters are put in, left out, replaced or swapped with the next between two words.
fn letters_apart(a : Array[Char], b : Array[Char]) -> Int32 {
  let mut before : Array[Int32] = []
  let mut last = Array::makei(b.length() + 1, j => j)
  for i in 1..<=a.length() {
    let row = [i]
    for j in 1..<=b.length() {
      let same = a[i - 1] == b[j - 1]
      let mut best = last[j - 1] + (if same { 0 } else { 1 })
      if last[j] + 1 < best {
        best = last[j] + 1
      }
      if row[j - 1] + 1 < best {
        best = row[j - 1] + 1
      }
      if i > 1 &&
        j > 1 &&
        a[i - 1] == b[j - 2] &&
        a[i - 2] == b[j - 1] &&
        before[j - 2] + 1 < best {
        best = before[j - 2] + 1
      }
      row.push(best)
    }
    before = last
    last = row
  }
  last[b.length()]
}
