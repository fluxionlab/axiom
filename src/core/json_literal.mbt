///|
/// A JSON value written in a declaration: the default of a column, the value a condition
/// compares with, the arguments of a property type.
///
/// `Json` holds its arrays and objects in containers that can be changed in place. This type
/// takes a copy of what it is given and gives a copy of what it holds, so nothing changes it
/// after it was made.
pub struct JsonLiteral {
  priv value : Json
}

///|
pub fn JsonLiteral::new(value : Json) -> JsonLiteral {
  { value: @text.copied_json(value), }
}

///|
/// The JSON it stands for. An array or object is the caller's own copy.
pub fn JsonLiteral::to_json(self : JsonLiteral) -> Json {
  match self.value {
    // A scalar is given here, not by the recursive function, so that this can be inlined into a
    // comparison made for each row.
    Null | True | False | Number(_) | String(_) => self.value
    Array(_) | Object(_) => @text.copied_json(self.value)
  }
}

///|
/// Whether it is JSON `null`.
pub fn JsonLiteral::is_null(self : JsonLiteral) -> Bool {
  self.value is Null
}

///|
/// Whether it is a scalar: `null`, a boolean, a number or a string. `to_json` gives a scalar
/// without a copy, so a comparison made for each row asks this first and never copies an array
/// or an object.
pub fn JsonLiteral::is_scalar(self : JsonLiteral) -> Bool {
  match self.value {
    Array(_) | Object(_) => false
    Null | True | False | Number(_) | String(_) => true
  }
}

///|
/// Whether it stands for this JSON. Compares in place, without a copy, and numbers by their exact
/// amount.
pub fn JsonLiteral::equals_json(self : JsonLiteral, json : Json) -> Bool {
  @text.is_same_json(self.value, json)
}

///|
/// Whether both stand for the same JSON. What holds one, such as a condition, a default or the
/// specification of a computation, is compared by this.
pub impl Eq for JsonLiteral with fn equal(self, other) {
  self.equals_json(other.value)
}

///|
/// Shown as the JSON it stands for.
pub impl Debug for JsonLiteral with fn to_repr(self) {
  Debug::to_repr(self.value)
}
