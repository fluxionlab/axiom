///|
/// What the body of a transaction gave, once the transaction has committed.
///
/// It is only had by a step that cannot raise. What is written stays written, so an error from here
/// on is not one of the operation: the step has to put it where the caller is told of what came
/// after the commit, and has to go on.
pub struct Committed[T] {
  priv value : T
}

///|
/// For whoever has just committed the transaction.
pub fn[T] Committed::new(value : T) -> Committed[T] {
  { value, }
}

///|
pub async fn[T, U] Committed::then(
  self : Committed[T],
  step : async (T) -> U noraise,
) -> U noraise {
  step(self.value)
}
