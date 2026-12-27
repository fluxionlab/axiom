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
#warnings("-unused_field")
pub struct Field[E, T, K] {
  /// The entity the walk begins at.
  priv of : String
  priv hops : Array[@plan.Hop]
  priv name : String
  priv ty : Type[T]
  /// The ways a named row can be found to belong to the caller; only `Way[P]` has them.
  priv kept : K?
  /// Said to be written once.
  priv once : Bool
}

///|
fn[E, T, K] Field::path(self : Field[E, T, K]) -> @plan.Path {
  { from: self.of, hops: self.hops, column: self.name, ty: self.ty.plan, }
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
/// The way to the row this reference points at.
fn[E, R, K] Field::up(self : Field[E, Id[R], K]) -> Array[@plan.Hop] {
  let to = self.ty.plan.points_to().unwrap_or("")
  [..self.hops, { via: self.name, to, maybe: false, now: false, }]
}

///|
/// One step along a reference: `booking.f.slot.then(slot.f.title)` is the title of the slot of this
/// booking. It is only read, never written.
pub fn[E, R, T, K : Anchor, L : InRule] Field::then(
  self : Field[E, Id[R], K],
  next : Field[R, T, L],
) -> Field[E, T, Walked[L]] {
  let (hops, ty) = self.walk(next, next.ty, maybe=false, now=false)
  { of: self.of, hops, name: next.name, ty, kept: None, once: false, }
}

///|
/// The same along a reference that may be absent. Where it is, so is the value.
pub fn[E, R, T, K : Anchor, L : InRule] Field::maybe_then(
  self : Field[E, Id[R]?, K],
  next : Field[R, T, L],
) -> Field[E, T?, Walked[L]] {
  let (hops, ty) = self.walk(next, opt(next.ty), maybe=true, now=false)
  { of: self.of, hops, name: next.name, ty, kept: None, once: false, }
}

///|
/// The same where the column there may be empty too. No row and no value count as one.
pub fn[E, R, T, K : Anchor, L : InRule] Field::maybe_then_opt(
  self : Field[E, Id[R]?, K],
  next : Field[R, T?, L],
) -> Field[E, T?, Walked[L]] {
  let (hops, ty) = self.walk(next, next.ty, maybe=true, now=false)
  { of: self.of, hops, name: next.name, ty, kept: None, once: false, }
}

///|
/// The same where the column there is personal data that may be empty. No row and no value count as one;
/// `Some(Erased)` is a value that was there and is erased.
pub fn[E, R, T, K : Anchor, L : InRule] Field::maybe_then_personal_opt(
  self : Field[E, Id[R]?, K],
  next : Field[R, Personal[T?], L],
) -> Field[E, Personal[T]?, Walked[L]] {
  let (hops, ty) = self.walk(next, apart(next.ty), maybe=true, now=false)
  { of: self.of, hops, name: next.name, ty, kept: None, once: false, }
}

///|
/// The column of the row a changeable reference points at now.
pub fn[E, R, T, K : Readable, L : Readable] Field::now_then(
  self : Field[E, Points[R], K],
  next : Field[R, T, L],
) -> Field[E, T, WalkedNow] {
  let (hops, ty) = self.walk(next, next.ty, maybe=false, now=true)
  { of: self.of, hops, name: next.name, ty, kept: None, once: false, }
}

///|
/// The same along one that may point at none. Where it does, there is no value.
pub fn[E, R, T, K : Readable, L : Readable] Field::maybe_now_then(
  self : Field[E, Points[R]?, K],
  next : Field[R, T, L],
) -> Field[E, T?, WalkedNow] {
  let (hops, ty) = self.walk(next, opt(next.ty), maybe=true, now=true)
  { of: self.of, hops, name: next.name, ty, kept: None, once: false, }
}

///|
/// The same where the column there may be empty too. No row and no value count as one.
pub fn[E, R, T, K : Readable, L : Readable] Field::maybe_now_then_opt(
  self : Field[E, Points[R]?, K],
  next : Field[R, T?, L],
) -> Field[E, T?, WalkedNow] {
  let (hops, ty) = self.walk(next, next.ty, maybe=true, now=true)
  { of: self.of, hops, name: next.name, ty, kept: None, once: false, }
}

///|
/// The same where the column there is personal data that may be empty. No row and no value count as one;
/// `Some(Erased)` is a value that was there and is erased.
pub fn[E, R, T, K : Readable, L : Readable] Field::maybe_now_then_personal_opt(
  self : Field[E, Points[R]?, K],
  next : Field[R, Personal[T?], L],
) -> Field[E, Personal[T]?, WalkedNow] {
  let (hops, ty) = self.walk(next, apart(next.ty), maybe=true, now=true)
  { of: self.of, hops, name: next.name, ty, kept: None, once: false, }
}

///|
/// The row a changeable reference points at, as the one its own row is counted to: when it is moved, it is taken
/// from the one and added to the other.
pub fn[E, R, K : Settable] Field::pointed(
  self : Field[E, Points[R], K],
) -> Field[E, Id[R], Pointed] {
  self.to_row()
}

///|
/// The same of one that may point at none. Then it is counted to none.
pub fn[E, R, K : Settable] Field::maybe_pointed(
  self : Field[E, Points[R]?, K],
) -> Field[E, Id[R], Pointed] {
  self.to_row()
}

///|
fn[E, R, T, K, L] Field::to_row(self : Field[E, T, K]) -> Field[E, Id[R], L] {
  {
    of: self.of,
    hops: self.hops,
    name: self.name,
    ty: id_type(self.ty.plan.points_to().unwrap_or("")),
    kept: None,
    once: false,
  }
}

///|
/// A reference that may be absent, taken where it is there.
pub fn[E, R, K : Anchor] Field::present(
  self : Field[E, Id[R]?, K],
) -> Field[E, Id[R], Present[K]] {
  self.to_row()
}

///|
/// One of the columns of `E` itself, its type taken off.
pub struct Col[E] {
  priv name : String
  /// Why the value a decision has read is the one that is meant, whatever becomes of it.
  priv as_read : String?
}

///|
pub fn[E, T, K : Own] Field::col(self : Field[E, T, K]) -> Col[E] {
  { name: self.name, as_read: None, }
}

///|
/// An id, or a changeable reference, that may be absent or not.
pub trait Refers {}

///|
pub impl[R] Refers for Id[R]

///|
pub impl[R] Refers for Points[R]

///|
pub impl[T : Refers] Refers for T?

///|
/// A changeable reference that is written once: optional, and written when the row is made or later, but
/// not twice. Every rule that writes it asks under `when(..)`, or in the `where_` of `each`, that it is
/// still empty, and an application in which one does not is not opened. Only the last step is written
/// once: those before it are fixed at birth.
pub fn[E, T : Refers, K : InRule] Field::written_once(
  self : Field[E, T, K],
) -> Field[E, Id[Unit], Once] {
  {
    of: self.of,
    hops: self.hops,
    name: self.name,
    ty: id_type(self.ty.plan.points_to().unwrap_or("")),
    kept: None,
    once: true,
  }
}
