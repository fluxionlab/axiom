///|
/// A JSON value written in a declaration: the default of a column, the value a condition
/// compares with, the arguments of a property type.
///
/// `Json` holds its arrays and objects in containers that can be changed in place. This type
/// takes a copy of what it is given and gives a copy of what it holds, so nothing changes it
/// after it was made.
#derive(Eq)
pub struct JsonLiteral {
  priv value : Json
}

///|
pub fn JsonLiteral::new(value : Json) -> JsonLiteral {
  { value: detached_json(value), }
}

///|
/// The JSON it stands for. An array or object is the caller's own copy.
pub fn JsonLiteral::to_json(self : JsonLiteral) -> Json {
  detached_json(self.value)
}

///|
/// Whether it is JSON `null`.
pub fn JsonLiteral::is_null(self : JsonLiteral) -> Bool {
  self.value is Null
}

///|
/// Shown as the JSON it stands for.
pub impl Debug for JsonLiteral with fn to_repr(self) {
  Debug::to_repr(self.value)
}

///|
fn detached_json(value : Json) -> Json {
  match value {
    Array(items) => Json::array(items.map(detached_json))
    Object(fields) => {
      let copy : Map[String, Json] = Map([])
      for key, field in fields {
        copy[key] = detached_json(field)
      }
      Json::object(copy)
    }
    Null | True | False | Number(_) | String(_) => value
  }
}
