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
