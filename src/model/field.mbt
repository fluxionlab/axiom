///|
/// The name of an entity. It is had apart from the entity, so that two entities can refer to each
/// other.
pub struct Name[E] {
  priv raw : String
}

///|
pub fn[E] name(raw : String) -> Name[E] {
  { raw, }
}

///|
/// A column of `E`: `T` is the type of its value, `K` the mark of how it gets it.
///
/// It holds where the column is and nothing that the entity says of it later: whose it is, what it
/// is computed from. Those are looked up when the application is opened.
pub struct Field[E, T, K] {
  /// The entity the walk begins at.
  priv of : String
  priv hops : Array[@plan.Hop]
  priv name : String
  priv ty : Type[T]
  /// The ways a named row can be found to belong to the caller; only `Way[P]` has them.
  priv kept : K?
}

///|
fn[E, T, K] Field::path(self : Field[E, T, K]) -> @plan.Path {
  { hops: self.hops, column: self.name, }
}

///|
fn[E, R, T, K, L, U, M] Field::walk(
  self : Field[E, U, K],
  next : Field[R, T, L],
  ty : Type[M],
  maybe~ : Bool,
  now~ : Bool,
) -> (Array[@plan.Hop], Type[M]) {
  let hop : @plan.Hop = { via: self.name, to: next.of, maybe, now, }
  ([..self.hops, hop, ..next.hops], ty)
}

///|
/// One step along a reference: `booking.f.slot.then(slot.f.title)` is the title of the slot of this
/// booking. It is only read, never written.
pub fn[E, R, T, K : Anchor, L : InRule] Field::then(
  self : Field[E, Id[R], K],
  next : Field[R, T, L],
) -> Field[E, T, Walked[L]] {
  let (hops, ty) = self.walk(next, next.ty, maybe=false, now=false)
  { of: self.of, hops, name: next.name, ty, kept: None, }
}

///|
/// The same along a reference that may be absent. Where it is, so is the value.
pub fn[E, R, T, K : Anchor, L : InRule] Field::maybe_then(
  self : Field[E, Id[R]?, K],
  next : Field[R, T, L],
) -> Field[E, T?, Walked[L]] {
  let (hops, ty) = self.walk(next, opt(next.ty), maybe=true, now=false)
  { of: self.of, hops, name: next.name, ty, kept: None, }
}

///|
/// The same where the column there may be empty too. No row and no value count as one.
pub fn[E, R, T, K : Anchor, L : InRule] Field::maybe_then_opt(
  self : Field[E, Id[R]?, K],
  next : Field[R, T?, L],
) -> Field[E, T?, Walked[L]] {
  let (hops, ty) = self.walk(next, next.ty, maybe=true, now=false)
  { of: self.of, hops, name: next.name, ty, kept: None, }
}

///|
/// The column of the row a changeable reference points at now. Empty when it points at none.
pub fn[E, R, T, K : Readable, L : Readable] Field::now_then(
  self : Field[E, Points[R]?, K],
  next : Field[R, T, L],
) -> Field[E, T?, WalkedNow] {
  let (hops, ty) = self.walk(next, opt(next.ty), maybe=true, now=true)
  { of: self.of, hops, name: next.name, ty, kept: None, }
}

///|
/// A reference that may be absent, taken where it is there.
pub fn[E, R, K : Anchor] Field::present(
  self : Field[E, Id[R]?, K],
) -> Field[E, Id[R], Present[K]] {
  {
    of: self.of,
    hops: self.hops,
    name: self.name,
    ty: id_type(self.ty.points.unwrap_or("")),
    kept: None,
  }
}

///|
/// One of the columns of `E` itself, its type taken off.
pub struct Col[E] {
  priv name : String
}

///|
pub fn[E, T, K : Own] Field::col(self : Field[E, T, K]) -> Col[E] {
  { name: self.name, }
}

///|
/// Declares the columns of `E`. It is had only while the entity is declared.
pub struct Columns[E] {
  priv of : String
}

///|
fn[E, T, K] Columns::add(
  self : Columns[E],
  name : String,
  ty : Type[T],
) -> Field[E, T, K] {
  { of: self.of, hops: [], name, ty, kept: None, }
}

///|
pub fn[E, T] Columns::col(
  self : Columns[E],
  name : String,
  ty : Type[T],
) -> Field[E, T, Fixed] {
  self.add(name, ty)
}

///|
pub fn[E, T] Columns::mutable(
  self : Columns[E],
  name : String,
  ty : Type[T],
) -> Field[E, T, Mutable] {
  self.add(name, ty)
}

///|
pub fn[E, R] Columns::refers(
  self : Columns[E],
  name : String,
  to : Name[R],
) -> Field[E, Id[R], Link] {
  self.add(name, id_type(to.raw))
}

///|
pub fn[E, R] Columns::refers_opt(
  self : Columns[E],
  name : String,
  to : Name[R],
) -> Field[E, Id[R]?, Link] {
  self.add(name, opt(id_type(to.raw)))
}

///|
/// A kind of row. `f` holds its columns.
pub struct Entity[E] {
  name : Name[E]
  f : E
}

///|
pub fn[E] entity(name : Name[E], columns : (Columns[E]) -> E) -> Entity[E] {
  { name, f: columns({ of: name.raw, }), }
}
