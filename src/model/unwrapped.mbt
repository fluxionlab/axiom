// What the packages that open an application need of the values it hands over. Only a package of the
// framework can ask.

///|
pub fn[E] Id::text(self : Id[E], _cap : @kernel.Cap) -> String {
  self.raw
}

///|
/// The name of the column, and the value as it is kept or what the type takes.
pub fn[E, T, K] Field::holding(
  self : Field[E, T, K],
  value : T,
  _cap : @kernel.Cap,
) -> (String, Result[@plan.Value, String]) {
  (self.name, self.ty.told(value))
}

///|
/// The name of what a query hands over.
pub fn[Q, T] Field::shown(
  self : Field[Q, T, Shown],
  _cap : @kernel.Cap,
) -> String {
  self.name
}

///|
pub fn Blob::of(value : @plan.Value, _cap : @kernel.Cap) -> Blob raise BadValue {
  (blob.dec)(value)
}
