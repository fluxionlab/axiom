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
/// The value of this column as the application has it.
pub fn[E, T, K] Field::taken(
  self : Field[E, T, K],
  value : @plan.Value,
  _cap : @kernel.Cap,
) -> T raise BadValue {
  (self.ty.dec)(value)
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

///|
/// What a query is asked with, with its types taken off.
pub fn[Q] Query::args(
  self : Query[Q],
  cells : Array[Cell[Plain, Plain, Q]],
  _cap : @kernel.Cap,
) -> @plan.Cells raise {
  values_of(self.name, cells)
}

///|
pub fn DigestKey::text(self : DigestKey, _cap : @kernel.Cap) -> String {
  self.name
}

///|
/// The entity it is a column of, and its name.
pub fn[E, T, K] Field::place(
  self : Field[E, T, K],
  _cap : @kernel.Cap,
) -> (String, String) {
  (self.of, self.name)
}

///|
pub fn[E] Entity::plan(
  self : Entity[E],
  _cap : @kernel.Cap,
) -> @plan.EntityPlan {
  self.plan
}

///|
pub fn[E, P] Process::plan(
  self : Process[E, P],
  _cap : @kernel.Cap,
) -> @plan.ProcessPlan {
  self.plan
}

///|
/// What `App::content` can be asked for: a large object, be it one that need not be there, that is
/// somebody's, or that not all may see.
pub trait HasBlob {}

///|
pub impl HasBlob for Blob

///|
pub impl[T : HasBlob] HasBlob for T?

///|
pub impl[T : HasBlob] HasBlob for Personal[T]

///|
pub impl[T : HasBlob] HasBlob for Visible[T]
