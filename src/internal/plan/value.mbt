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
/// Alike for two that are alike. Two that are not may be alike in this all the same: so it only tells where to look.
pub fn Value::mark(self : Value) -> Int32 {
  match self {
    Text(s) => s.hash()
    Int(n) => n.hash()
    Bool(b) => b.hash()
    Null | Real(_) | Many(_) | One(_) | Floats(_) | Gone => 0
  }
}

///|
/// The same of what stands in several columns, in whichever order.
pub fn[T] mark_of(cells : Map[String, T], value : (T) -> Value) -> Int32 {
  let mut out = 0
  for column, one in cells {
    out = out ^ (column, value(one).mark()).hash()
  }
  out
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
