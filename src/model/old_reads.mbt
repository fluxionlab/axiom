// What a rule goes by and another of its layer changes. Both go by the rows as the layer has found them, so the
// one that reads finds what was there before. That may be just what is meant, and it may be a mistake. Nothing
// in the rows tells which of the two it is, and so whoever writes the rule says it.

///|
/// Can be another by the time the rest of a dispatch is done. Of the others nobody has to say which value a
/// rule goes by, for there is only one.
pub trait Varies {}

///|
pub impl Varies for Mutable

///|
pub impl Varies for Kept

///|
pub impl Varies for Staged

///|
pub impl Varies for Derived

///|
/// What a rule may go by: a column of an entity, or, given as the entity itself, which rows of it there are.
pub trait Read {
  fn read_plan(Self) -> (String, String?)
}

///|
pub impl[E, T, K : Varies] Read for Field[E, T, K] with fn read_plan(self) {
  (self.of, Some(self.name))
}

///|
pub impl[E] Read for Entity[E] with fn read_plan(self) {
  (self.plan.name, None)
}

///|
/// The value from before is the one that counts for this rule, though another of the same dispatch may go on to
/// change it: `settles(..).as_read(account.f.balance, why="..")`. Given an entity, it is which of its rows
/// there are: `fills_a_seat(..).as_read(seat)`. To say why is better. Nothing asks for it yet.
pub fn[V, R : Read] Step::as_read(
  self : Step[V],
  what : R,
  why? : String,
) -> Step[V] {
  let (entity, column) = R::read_plan(what)
  let as_read = [..self.bag.as_read, { entity, column, why, }]
  { ..self, bag: { ..self.bag, as_read, }, }
}
