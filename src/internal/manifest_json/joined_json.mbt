// Conditions in the manifest. What is joined by `And` or `Or` is an object with a `left` and a
// `right`, so a list of a thousand is a thousand objects in one another: more than JSON is read
// with, and more than js compares. One of more than `MAX_JOINED_LEVELS` is written flat, with
// the terms in an array. What is signed is the first form always, whichever is in the manifest,
// so that a manifest from before there was a second has the signature it had.

///|
/// How many may be in one another before they are written flat. An expression of
/// a schema has up to `@core.MAX_NESTED_EXPRESSIONS` in one another, and each may
/// be a list: with all of them it is less than JSON is read with.
const MAX_JOINED_LEVELS = 4

///|
/// The fields that hold JSON of the application, and no condition. It may look
/// like one, and is left as it is.
fn holds_given_json(key : String) -> Bool {
  key
  is ("value"
  | "values"
  | "root_id"
  | "default_value"
  | "config"
  | "custom_property_types")
}

///|
/// The flat form has the terms in `$terms`, from the first to the last, and in `$shape`
/// how they are joined: `t` takes the next term, `j` joins the last two that there are.
struct JoinedJson {
  tag : String
  terms : Array[Json]
  shape : StringBuilder
}

///|
pub fn JoinedJson::new(tag : String) -> JoinedJson {
  { tag, terms: [], shape: StringBuilder(), }
}

///|
/// Takes the next term. Gives how many levels it has of those joined here: none.
pub fn JoinedJson::term(self : JoinedJson, term : Json) -> Int32 {
  self.terms.push(term)
  self.shape.write_char('t')
  0
}

///|
pub fn JoinedJson::join(
  self : JoinedJson,
  left : Int32,
  right : Int32,
) -> Int32 {
  self.shape.write_char('j')
  1 + (if left > right { left } else { right })
}

///|
pub fn JoinedJson::to_json(self : JoinedJson, levels : Int32) -> Json {
  let shape = self.shape.to_string()
  if levels > MAX_JOINED_LEVELS {
    return {
      "tag": self.tag,
      "$terms": Json::array(self.terms),
      "$shape": Json::string(shape),
    }
  }
  join_in_shape(self.terms, shape, (left, right) => {
    "tag": self.tag,
    "left": left,
    "right": right,
  }).unwrap()
}

///|
/// `None` if `shape` is none of so many terms.
pub fn[T] join_in_shape(
  terms : ArrayView[T],
  shape : String,
  join : (T, T) -> T,
) -> T? {
  let made : Array[T] = []
  let mut next = 0
  for step in shape {
    if step == 't' {
      guard next < terms.length() else { return None }
      made.push(terms[next])
      next += 1
    } else {
      guard step == 'j' && made.length() >= 2 else { return None }
      let right = made.unsafe_pop()
      let left = made.unsafe_pop()
      made.push(join(left, right))
    }
  }
  if made is [whole] && next == terms.length() {
    Some(whole)
  } else {
    None
  }
}

///|
/// The tag, the terms and the shape of what is written flat.
pub fn flat_parts(value : Json) -> (String, Array[Json], String)? {
  match value {
    {
      "tag": String("And" | "Or" as tag),
      "$terms": Array(terms),
      "$shape": String(shape),
      ..
    } => Some((tag, terms, shape))
    _ => None
  }
}

///|
/// The two sides of what is written as an object with both and joined by `tag`.
fn joined_sides(value : Json, tag : String) -> (Json, Json)? {
  match value {
    { "tag": String(own), "left": left, "right": right, .. } if own == tag =>
      Some((left, right))
    _ => None
  }
}

///|
/// `value` with `change` made to each of its parts that may have conditions.
fn json_with_parts(value : Json, change : (Json) -> Json) -> Json {
  match value {
    Array(items) => Json::array(items.map(change))
    Object(fields) => {
      let changed : Map[String, Json] = Map([])
      for key, field in fields {
        changed[key] = if holds_given_json(key) { field } else { change(field) }
      }
      Json::object(changed)
    }
    _ => value
  }
}

///|
/// A manifest as it is written now, of one that may be from before.
pub fn flat_where_deep(value : Json) -> Json {
  match value {
    { "tag": String("And" | "Or" as tag), "left": _, "right": _, .. } => {
      let joined = JoinedJson::new(tag)
      let levels = @joined.fold(
        value,
        value => joined_sides(value, tag),
        term => joined.term(flat_where_deep(term)),
        (left, right) => joined.join(left, right),
      )
      joined.to_json(levels)
    }
    _ => json_with_parts(value, flat_where_deep)
  }
}

///|
/// What is signed for `value`.
pub fn as_signed(value : Json) -> Json {
  if flat_parts(value) is Some((tag, terms, shape)) &&
    join_in_shape(terms.map(as_signed), shape, (left, right) => {
      "tag": tag,
      "left": left,
      "right": right,
    })
    is Some(whole) {
    return whole
  }
  json_with_parts(value, as_signed)
}

///|
/// Whether more than `MAX_READ_JSON_DEPTH` arrays and objects are in one another,
/// what is joined being on one level however it is written. Nothing else here may
/// go through a manifest that was read before this has.
pub fn is_nested_too_deep(value : Json) -> Bool {
  // With each, whether it is JSON of the application.
  let mut level = [(value, false)]
  for depth = 0; !level.is_empty(); depth = depth + 1 {
    if depth > @text.MAX_READ_JSON_DEPTH {
      return true
    }
    let next : Array[(Json, Bool)] = []
    for item in level {
      let (value, given) = item
      match value {
        { "tag": String("And" | "Or" as tag), "left": _, "right": _, .. } if !given =>
          for term in @joined.terms(value, value => joined_sides(value, tag)) {
            next.push((term, false))
          }
        Array(items) =>
          for item in items {
            next.push((item, given))
          }
        Object(fields) =>
          for key, field in fields {
            next.push((field, given || holds_given_json(key)))
          }
        _ => ()
      }
    }
    level = next
  }
  false
}
