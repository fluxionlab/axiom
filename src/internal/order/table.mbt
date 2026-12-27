// What a dispatch is told of the rules beforehand. It never works out for itself whether two of them have to do with each
// other: that is asked once, when the application is opened, of what is declared. What it does instead is to hold against
// that what each rule has really read and written, and of which rows. Whatever was left out there, or told of the wrong
// rows, then ends the dispatch, and nothing wrong is stored.

///|
/// It is worked out when the application is opened, and never changes.
pub struct Table {
  priv rules : Map[String, Told]
  /// Of which two rules it has to be said which is first, and is not. In service there are none, for no such application is
  /// opened.
  priv asked : Array[(String, String)]
  priv never_both : Map[(String, String), Unit]
  priv never_for_one : Map[(String, String), Unit]
  /// Of whatever a dispatch begins with, layer by layer, who is said to come first.
  priv seats : Map[@plan.RootKey, Array[Seats]]
  /// Of each rule the others before whose changes it goes by what was there, as it is said of it.
  priv as_it_was : Map[String, Map[String, Unit]]
}

///|
/// Of which two it is not asked who is first, though they have to do with each other. That is told by how the one leads to
/// the other or not, and so a dispatch in which it is otherwise is not done.
pub(all) struct Never {
  /// Both never have their turns in one layer. Of a rule and itself: it never has two.
  both : Array[(String, String)]
  /// One row never causes both in one layer. The order they have goes by what causes them, and tells nothing then.
  for_one : Array[(String, String)]
}

///|
/// What one rule goes by and what it changes.
pub(all) struct Told {
  touches : @plan.Touches
  /// The computed columns it moves.
  moves : Map[(String, String), Unit]
  /// It is always about the row that has caused it.
  own_row : Bool
}

///|
/// `asked`, `seats` and `as_it_was`: see `Table`.
pub fn Table::new(
  rules : Map[String, Told],
  asked~ : Array[(String, String)],
  never~ : Never,
  seats~ : Map[@plan.RootKey, Array[Seats]] = Map([]),
  as_it_was~ : Map[String, Map[String, Unit]] = Map([]),
) -> Table {
  let either = (all : Array[(String, String)]) => {
    let out : Map[(String, String), Unit] = Map([])
    for two in all {
      out[two] = ()
      out[(two.1, two.0)] = ()
    }
    out
  }
  {
    rules: rules.copy(),
    asked: asked.copy(),
    never_both: either(never.both),
    never_for_one: either(never.for_one),
    seats: seats.copy(),
    as_it_was: as_it_was.copy(),
  }
}

///|
/// The rules of which this one finds nothing, as it goes by what was there before; itself, where that is said of the rows of
/// its set or of its causes.
pub fn Table::as_it_was(self : Table, rule : String) -> Map[String, Unit]? {
  self.as_it_was.get(rule)
}

///|
/// Who is said to come first in this layer, the first being 0.
pub fn Table::seats(self : Table, root : @plan.RootKey, layer : Int32) -> Seats {
  match self.seats.get(root) {
    Some(all) if layer < all.length() => all[layer]
    _ => Seats::none()
  }
}

///|
/// Whether it has to be said of any two which is first, and is not.
pub fn Table::asks(self : Table) -> Bool {
  self.asked is [_, ..]
}

///|
/// What was told of this rule.
pub fn Table::told(self : Table, rule : String) -> Told? {
  self.rules.get(rule)
}

///|
/// See `Never::both`.
pub fn Table::never_both(self : Table, a : String, b : String) -> Bool {
  self.never_both.contains((a, b))
}

///|
/// See `Never::for_one`.
pub fn Table::never_for_one(self : Table, a : String, b : String) -> Bool {
  self.never_for_one.contains((a, b))
}

///|
/// Whether it may go by what stands in this column. `own`, `cause`: it is the row the rule is about, or the one that has
/// caused it.
pub fn Told::may_read(
  self : Told,
  entity : String,
  column : String,
  own~ : Bool,
  cause~ : Bool,
) -> Bool {
  self.touches.asks.get(Cell(entity, column)) is Some(asks) &&
  asks.may_be_of(own~, cause~)
}

///|
/// Whether it may go by whether such a row is there.
pub fn Told::may_find(
  self : Told,
  entity : String,
  own~ : Bool,
  cause~ : Bool,
) -> Bool {
  self.touches.asks.get(There(entity)) is Some(asks) &&
  asks.may_be_of(own~, cause~)
}

///|
/// Whether it may go by which rows there are with something in these columns, whichever these are.
pub fn Told::may_look_for(
  self : Told,
  entity : String,
  columns : Array[String],
) -> Bool {
  self.touches.asks.get(There(entity)) is Some({ which: true, other: true, .. }) &&
  columns.iter().all(c => self.may_read(entity, c, own=false, cause=false))
}

///|
/// Whether it may go through a set: those that have the same in this column, and in line by these. `with_new`: a new row
/// may be of it.
pub fn Told::may_go_through(
  self : Told,
  entity : String,
  within : String,
  with_new~ : Bool,
  by~ : Array[String],
) -> Bool {
  self.may_find(entity, own=true, cause=false) &&
  (
    !with_new ||
    self.touches.asks.get(There(entity)) is Some({ which: true, .. })
  ) &&
  [within, ..by]
  .iter()
  .all(c => self.may_read(entity, c, own=true, cause=false))
}

///|
/// Whether it may add to what stands in this column: it goes by that then, and writes it. What a computed one goes by is
/// told of whoever reads it.
pub fn Told::may_add(
  self : Told,
  entity : String,
  column : String,
  own~ : Bool,
) -> Bool {
  self.moves.contains((entity, column)) ||
  self.may_read(entity, column, own~, cause=false)
}

///|
/// Whether it may write this column of the row it is about. A computed one may be that of any row.
pub fn Told::may_write(
  self : Told,
  entity : String,
  column : String,
  own~ : Bool,
) -> Bool {
  self.moves.contains((entity, column)) ||
  (own && self.touches.does.contains(Cell(entity, column)))
}

///|
pub fn Told::may_bear(self : Told, entity : String) -> Bool {
  self.touches.does.get(There(entity)) is Some(does) &&
  (does.comes || does.stands)
}

///|
/// Whether it may take such a row away: the one it is about, or another along with that.
pub fn Told::may_remove(self : Told, entity : String, own~ : Bool) -> Bool {
  guard self.touches.does.get(There(entity)) is Some(does) else { return false }
  does.stands || (if own { does.goes } else { does.along })
}

///|
/// Whether a row it bears may be given a number in this column.
pub fn Told::may_number(self : Told, entity : String, column : String) -> Bool {
  self.touches.does.contains(Next(entity, column))
}

///|
/// The first two of which it has to be said which is first, and is not. `both`: whether both have their turns.
pub fn Table::unsaid(
  self : Table,
  both : (String, String) -> Bool,
) -> (String, String)? {
  self.asked.iter().find_first(two => both(two.0, two.1))
}

///|
/// The other one, where what meets with a rule is a row that the decision hands over.
pub const WHAT_IS_HANDED_OVER : String = "what the decision hands over"
