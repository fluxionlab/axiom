///|
/// The value of a column or of an item of a payload.
#derive(Eq, Debug)
pub(all) enum Value {
  Null
  Text(String)
  Int(Int64)
  Real(Double)
  Bool(Bool)
  Many(Array[Value])
  One(Map[String, Value])
  Floats(Array[Double])
  /// Erased. Not the same as `Null`: there was something, and it is gone for good.
  Gone
}

///|
/// The same value, of which nothing is shared: whoever changes the one does not change the other.
pub fn Value::copy(self : Value) -> Value {
  match self {
    Null | Text(_) | Int(_) | Real(_) | Bool(_) | Gone => self
    Many(all) => Many(all.map(v => v.copy()))
    One(all) => One(Map::from_iter(all.iter().map(x => (x.0, x.1.copy()))))
    Floats(all) => Floats(all.copy())
  }
}
