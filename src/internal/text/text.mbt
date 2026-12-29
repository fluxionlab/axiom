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
/// How many arrays and objects may stand in one another in JSON the application
/// hands over, `[]` being 1. What goes through a value by calling itself, the
/// framework in places and the core library to compare or to show one, ends the
/// process where the stack is used up. The least that was measured to do so is
/// 1200 levels, on js, with the stack of a main thread to itself (native: 36000
/// of 8 MiB). SQLite's own functions read 1000.
pub const MAX_JSON_DEPTH : Int32 = 256

///|
/// How many arrays and objects of its own the framework puts around a value at
/// most, the manifest of a schema with a default of JSON being the deepest.
pub const MAX_WRAPPED_JSON_DEPTH : Int32 = 8

///|
/// The deepest value a database may have from before there was a limit that
/// still goes wherever the framework takes it by itself.
pub const MAX_KEPT_JSON_DEPTH : Int32 = 512

///|
/// How many `parse_json` reads, and the limit of all that the framework has
/// written itself. What was taken or kept is never too deep once the framework
/// has put it in objects of its own. The part of the stack that is used at most
/// is under a half.
pub const MAX_READ_JSON_DEPTH : Int32 = MAX_KEPT_JSON_DEPTH +
  MAX_WRAPPED_JSON_DEPTH

///|
/// What is wrong with JSON beyond `MAX_JSON_DEPTH`, to be told after its name.
pub let too_deep : String = "has more than \{MAX_JSON_DEPTH} arrays and objects in one another"

///|
/// The same for `MAX_READ_JSON_DEPTH`.
pub let too_deep_to_read : String = "has more than \{MAX_READ_JSON_DEPTH} arrays and objects in one another"

///|
/// Stands for what is too deep to be looked into, where a secret may be in it.
/// Text in JSON may be JSON again, so that together they can be deeper than
/// either may be.
pub const UNSEARCHED_JSON : String = "[too deep to be searched for secrets]"

///|
/// Whether more than `limit` arrays and objects stand in one another in `value`.
/// It goes through a level after the other, and calls nothing for each: it is
/// there for the values that must not be gone through otherwise.
pub fn json_is_too_deep(value : Json, limit~ : Int32 = MAX_JSON_DEPTH) -> Bool {
  let mut level = [value].filter(is_nested)
  for depth = 1; !level.is_empty(); depth = depth + 1 {
    if depth > limit {
      return true
    }
    let next : Array[Json] = []
    for container in level {
      match container {
        Array(items) =>
          for item in items {
            if is_nested(item) {
              next.push(item)
            }
          }
        Object(fields) =>
          for _, item in fields {
            if is_nested(item) {
              next.push(item)
            }
          }
        _ => ()
      }
    }
    level = next
  }
  false
}

///|
fn is_nested(value : Json) -> Bool {
  value is (Array(_) | Object(_))
}

///|
/// The same of JSON text, without reading it. Of text that is not JSON it tells
/// nothing that is of use.
pub fn json_text_is_too_deep(
  text : String,
  limit~ : Int32 = MAX_JSON_DEPTH,
) -> Bool {
  // Each level takes a character to begin and one to end.
  if text.length() <= 2 * limit {
    return false
  }
  let mut depth = 0
  let mut in_string = false
  for i = 0; i < text.length(); {
    let unit = text.unsafe_get(i)
    if in_string {
      if unit == '\\' {
        continue i + 2
      }
      if unit == '"' {
        in_string = false
      }
    } else if unit == '"' {
      in_string = true
    } else if unit == '[' || unit == '{' {
      depth += 1
      if depth > limit {
        return true
      }
    } else if unit == ']' || unit == '}' {
      depth -= 1
    }
    continue i + 1
  }
  false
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
/// Why `parse_json` gives no value.
pub(all) suberror JsonTextError {
  NotJson(@json.ParseError)
  TooDeep
}

///|
pub fn JsonTextError::to_string(self : JsonTextError) -> String {
  match self {
    NotJson(err) => err.to_string()
    TooDeep => "the text " + too_deep_to_read
  }
}

///|
/// The value of the JSON text `text`. The framework reads JSON by this alone:
/// `@json.parse` ends the process where the second half of a surrogate pair
/// stands without the first outside of a string. No JSON has a half there, so
/// it is refused as other malformed text is. Within a string a half is read as
/// it is, as `json_text` writes it, and a number keeps its value: it has its
/// text with it where a `Double` does not hold it. Text beyond
/// `MAX_READ_JSON_DEPTH` is refused; `@json.parse` itself reads any depth.
pub fn parse_json(text : String) -> Json raise JsonTextError {
  let value = parse_json_of_any_depth(text)
  if text.length() > 2 * MAX_READ_JSON_DEPTH &&
    json_is_too_deep(value, limit=MAX_READ_JSON_DEPTH) {
    raise TooDeep
  }
  value
}

///|
/// The same without the limit, for a reader that has its own.
pub fn parse_json_of_any_depth(text : String) -> Json raise JsonTextError {
  if has_half_pair(text) && has_half_pair_outside_strings(text) {
    // As malformed with U+FFFD in its place, and reported where it stands.
    return @json.parse(without_half_pairs(text)) catch {
      err => raise NotJson(err)
    }
  }
  let value = @json.parse(text, preserve_number_repr=true) catch {
    err => raise NotJson(err)
  }
  with_one_text_each(value)
}

///|
/// Strict JSON parser for the target-owned engine.
/// Enables `preserve_number_repr=true` and `reject_duplicate_keys=true` (rejecting
/// top-level, nested, and Unicode-escape-equivalent duplicate object keys), guards
/// against unpaired UTF-16 surrogates outside string literals without aborting, and
/// enforces the nesting depth bound `limit` (default `MAX_JSON_DEPTH`).
pub fn parse_json_strict(
  text : String,
  limit~ : Int32 = MAX_JSON_DEPTH,
  preserve_number_repr~ : Bool = false,
) -> Json raise JsonTextError {
  if text.length() > 2 * limit && json_text_is_too_deep(text, limit~) {
    raise TooDeep
  }
  if has_half_pair(text) && has_half_pair_outside_strings(text) {
    return @json.parse(without_half_pairs(text), reject_duplicate_keys=true) catch {
      err => raise NotJson(err)
    }
  }
  let value = @json.parse(
    text,
    preserve_number_repr=true,
    reject_duplicate_keys=true,
  ) catch {
    err => raise NotJson(err)
  }
  let normalized = if preserve_number_repr {
    value
  } else {
    with_one_text_each(value)
  }
  if text.length() > 2 * limit && json_is_too_deep(normalized, limit~) {
    raise TooDeep
  }
  normalized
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
/// array: a call for each level would end the process where JSON is deeper than
/// `MAX_JSON_DEPTH`, and that may not have been looked at yet.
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
/// A copy of `value` that shares no array and no object with it, at any depth.
pub fn copied_json(value : Json) -> Json {
  copy_json(value, text => text, None)
}

///|
/// `value` for what an error carries, at any depth: a copy with
/// `without_half_pairs` for each key and string, and with a text in place of an
/// array or an object that is beyond `MAX_JSON_DEPTH`. An error is not refused
/// for what it tells: the application would not learn what happened.
pub fn json_to_tell(value : Json) -> Json {
  copy_json(value, without_half_pairs, Some(MAX_JSON_DEPTH))
}

///|
/// `value` with a text in place of what is beyond `MAX_JSON_DEPTH`, as in
/// `json_to_tell`, and with its texts as they are.
pub fn json_within_depth(value : Json) -> Json {
  copy_json(value, text => text, Some(MAX_JSON_DEPTH))
}

///|
/// `json_to_tell` for the fields of an object.
pub fn fields_to_tell(fields : Map[String, Json]) -> Map[String, Json] {
  let told : Map[String, Json] = Map([])
  for key, item in fields {
    told.set(without_half_pairs(key), json_to_tell(item))
  }
  told
}

///|
fn copy_json(
  value : Json,
  copy_text : (String) -> String,
  limit : Int32?,
) -> Json {
  // Those of one level at a time, still empty where they are to be written.
  let mut level : Array[CopiedJson] = []
  let mut next : Array[CopiedJson] = []
  let mut depth = 0
  let copy = fn(value : Json) -> Json {
    match value {
      String(text) => Json::string(copy_text(text))
      Array(_) | Object(_) if limit is Some(limit) && depth >= limit =>
        Json::string("[beyond \{limit} arrays and objects in one another]")
      Array(items) => {
        let to = []
        next.push(Items(items, to~))
        Json::array(to)
      }
      Object(fields) => {
        let to = Map([])
        next.push(Fields(fields, to~))
        Json::object(to)
      }
      other => other
    }
  }
  let whole = copy(value)
  while !next.is_empty() {
    level = next
    next = []
    depth += 1
    for container in level {
      match container {
        Items(items, to~) =>
          for item in items {
            to.push(copy(item))
          }
        Fields(fields, to~) =>
          for key, item in fields {
            to.set(copy_text(key), copy(item))
          }
      }
    }
  }
  whole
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
