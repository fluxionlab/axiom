// What the rules are held against: the rows there are, and what they are called.

///|
/// Two answer this. A **dispatch** has the rows before it. The **check at the start** has no row at all: it goes through
/// every dispatch there could be, and gives each row, each key and each value a name.
///
/// In one thing they differ, and it is asked in one place: **whether two names are of one row** (`same`).
///
/// * In a dispatch a row that is there goes by its id, a key and a group by the values they have. So two names that are
///   not alike are of two; and only of a name that has not been told (`ANY`) it cannot be said.
/// * At the start two arguments may name one row or two, and so may an argument and what a column points at. It is so
///   where the plan says it: where a row was found by its key, where a column that never changes says which of two it
///   is, where the two are of one set. Else it cannot be said, and it is gone through both ways.
///
/// And in what follows from it: a dispatch looks at every row there is, and the check at one or two of a set, in the
/// place of all (`every_row`); a dispatch has the values themselves, and the check often only what they are called
/// (`told`), so that it goes through a condition both ways where it speaks of these (`decides`).
///
/// All else here only says what there is; what a rule may do with it, and where two of them meet, is told in this
/// package and nowhere else.
pub(open) trait Ground {
  /// Whether the two names, both of rows of one entity, of one key or of groups of one column, are of the same. None
  /// where that cannot be told.
  fn same(Self, String, String) -> Bool?
  /// Whether two names that have been told and are not alike are always of two. Then a place is looked up by its name
  /// and need not be held against each of the others.
  fn told_apart(Self) -> Bool
  /// Whether each row of a set is looked at by itself, and not one or two in the place of all.
  fn every_row(Self) -> Bool
  fn facts(Self) -> Facts
  /// Who calls, himself first and then what he acts as: the entity of his row, what he is called, and his id.
  fn callers(Self) -> Array[(String, String, String)]
  /// The row by the name it goes by.
  fn key(Self, String, String) -> @plan.RowKey
  /// The row as the layer has found it. None where there is no such row, and of one that is only made in the layer.
  fn row(Self, @plan.RowKey) -> @plan.Cells? raise @eval.Short
  /// Whether the layer finds it there. None where it may be and need not.
  fn there(Self, @plan.RowKey) -> Bool? raise @eval.Short
  /// The rows of this entity that point at the row with this id by this column, as the layer has found them.
  fn children(Self, String, String, String) -> Array[String] raise @eval.Short
  /// Those a rule about a set looks at, as the layer has found them: the set, its entity, and the id of its anchor.
  fn members(Self, @plan.EachPlan, String, String) -> Array[String] raise @eval.Short
  /// The rows that have this key as the layer finds it, or may have it; and whether there certainly is one.
  fn with_key(Self, String, Int32, @plan.KeyPlan, @plan.Cells) -> (
    Array[String],
    Bool,
  ) raise @eval.Short
  /// Whether this dispatch has made the row, before this layer or in it. None where that cannot be told.
  fn newborn(Self, @plan.RowKey) -> Bool? raise @eval.Short
  /// What the expression comes to as the layer has found the rows.
  fn value(Self, @plan.Ast, Stand) -> @plan.Value raise @eval.Short
  /// What the column of this entity is given, for this host.
  fn cell(Self, String, @plan.CellPlan, Stand, At?) -> @plan.Value raise @eval.Short
  /// Whether the value is that there is none.
  fn is_none(Self, @plan.Value) -> Bool?
  /// Whether it is the value itself, and not only what it is called.
  fn told(Self, @plan.Value) -> Bool = _
  /// Whether this part of a condition holds, where more can be said of it than that its values are not told. The last
  /// tells what may be gone by of what stands in it.
  fn decides(Self, @plan.Ast, (@plan.Ast) -> @plan.Value?) -> Bool? = _
  /// What a key with these values is called. None where one of them is not there: then there is no key.
  fn key_name(Self, String, Int32, @plan.KeyPlan, @plan.Cells) -> String?
  /// What the group is called that has these values in its columns.
  fn group_name(Self, Array[String], @plan.Cells) -> String
  /// What a row is called that a rule may make: by who makes it, and where it has a key by which key that is and what
  /// it is called.
  fn new_row(Self, String) -> String
  fn new_with_key(Self, String, Int32, String) -> String
  /// The same of a row that stands for all that have this key: whoever brings it about, it is this one.
  fn stands_as(Self, String, Int32, String) -> String = _
  /// A rule goes by something of which nobody has said here what that is.
  fn strange(Self, String) -> Unit = _
  /// For whoever counts what is met with: of these two at one place this has been told.
  fn saw(Self, Told, (Place, Does)?, (Place, Does)?) -> Unit = _
}

///|
impl Ground with fn stands_as(self, entity, key, name) {
  self.new_with_key(entity, key, name)
}

///|
impl Ground with fn told(_, _) {
  true
}

///|
impl Ground with fn decides(_, _, _) {
  None
}

///|
impl Ground with fn strange(_, _) {
  ()
}

///|
impl Ground with fn saw(_, _, _, _) {
  ()
}

///|
/// What has been told of two rules at one place.
pub(all) enum Told {
  Meets
  /// It need not be said which is first, by this one of the five cases.
  LetOff(Int32)
  /// By the third or the fourth, but for something else that one of them reads.
  AllBut
  /// A row that is made is nothing to a set: it takes only those that were there before.
  OnlyOld
  /// It is not chosen.
  NotChosen
  /// Nothing is done to it.
  PassedBy
  /// A new row is looked at as it is born, though whoever makes it writes this column of it at once.
  AsBorn(String)
}

///|
/// What the others of its layer may have done by the time a rule has its turn. The answers are worked out in one place
/// (`Layer`).
pub(open) trait Others {
  /// What may stand in this column of a row of the entity, where one of those has written it whom it finds.
  fn loose(Self, String, String) -> Loose
  /// Whether somebody may write it at all of whom it is not said that he comes after it.
  fn shifting(Self, String, String) -> Bool
  /// Whether one of those whom it finds may have taken a row away.
  fn goes(Self) -> Bool
  /// What may have been written into this column of a row that one of the others makes, by whoever finds that row and
  /// does not come after this rule. None: something of which it is not known what it is. The first is the rule as it
  /// asks: whoever has only names to go by lets it say what a value comes to (`Guess::written_by`).
  fn later(Self, Guess, Coming, String) -> Array[Holding?]
  /// Whether nobody before this layer makes a row of the entity.
  fn none_made(Self, String) -> Bool
  /// A new row is looked at only as whoever makes it leaves it, and not as it is born. It is asked to say why two meet.
  fn as_left(Self) -> Bool
}

///|
/// What may stand in a column by the turn of a rule.
#derive(Eq)
pub(all) enum Loose {
  /// Nobody has written it.
  Kept
  /// What stood there, or one of these states.
  To(Array[String])
  Unknown
}

///|
/// What somebody can have asked about, or written.
#derive(Eq, Hash)
pub(all) enum Place {
  /// Whether the row is there.
  There(@plan.RowKey)
  Cell(@plan.RowKey, String)
  /// Which row has this key: the entity, the place of the key, and its name.
  Key(String, Int32, String)
  /// The next number of a group: the entity, the column, and the group. Every birth that is given one
  /// goes by it and changes it.
  Next(String, String, String)
}

///|
/// For errors: no value stands in it, only which place it is.
pub fn Place::text(self : Place) -> String {
  match self {
    There(row) => "\{row.entity} \{row.id}"
    Cell(row, column) => "\{row.entity} \{row.id}.\{column}"
    Key(entity, key, _) => "the \{entity} with key \{key}"
    Next(entity, column, _) => "the next number of \{entity}.\{column}"
  }
}

///|
/// One row an expression can speak of.
pub(all) enum At {
  /// As it is at this point of the dispatch.
  Row(@plan.RowKey)
  /// The row that caused the rule: as it is now, and once it is gone what never changed of it.
  Caused(@plan.RowKey, @plan.Cells)
  /// As it was then.
  Kept(@plan.RowKey, @plan.Cells)
  /// Not a row: a payload, an answer, or one still to be born. The entity, the id and the cells. Of one
  /// that is foretold, the id is the name it goes by until it has one.
  Given(String, String, @plan.Cells)
}

///|
pub fn At::id(self : At) -> String {
  match self {
    Row(key) | Caused(key, _) | Kept(key, _) => key.id
    Given(_, id, _) => id
  }
}

///|
/// Whether the two are one row.
pub fn At::same_row(self : At, other : At) -> Bool {
  match (self, other) {
    (Given(a, x, cells), Given(b, y, others)) =>
      a == b && x == y && (x != "" || cells == others)
    (Row(a) | Caused(a, _) | Kept(a, _), Row(b) | Caused(b, _) | Kept(b, _)) =>
      a == b
    _ => false
  }
}

///|
/// A row of a node: what the lines of the plan speak of when they say `Event`.
pub(all) struct Stand {
  event : At
  was : At?
}

///|
/// It cannot be told which row, which key or which group.
pub const ANY : String = "*"

///|
/// Neither can it be told of this one, but that it is a row the layer has found or that somebody has made whom the rule
/// comes after. It is none that is only made beside the rule.
pub const ANY_THERE : String = "*there"

///|
/// Whether one of the two is any row there is, and the other one that is only made beside the rule. `is_new`: whether a
/// name is given to such a one.
pub fn is_beside_all(a : String, b : String, is_new : (String) -> Bool) -> Bool {
  let is_new = (id : String) => is_new(id) || is_crowd(id)
  (a == ANY_THERE && is_new(b)) || (b == ANY_THERE && is_new(a))
}

///|
/// Two rows of one set of which nothing can be told but that they are two.
pub let any_two : Array[String] = ["*1", "*2"]

///|
pub fn is_any(name : String) -> Bool {
  name.has_prefix(ANY)
}

///|
pub fn Place::any(self : Place) -> Bool {
  match self {
    There(row) | Cell(row, _) => is_any(row.id)
    Key(_, _, name) | Next(_, _, name) => is_any(name)
  }
}

///|
/// Whether the two are of one kind: of the same column, say, or the same key. Only then can they be one place.
pub fn Place::is_like(self : Place, other : Place) -> Bool {
  self.beside(other) is Some(_)
}

///|
/// The names of the two, where they are of one kind.
fn Place::beside(self : Place, other : Place) -> (String, String)? {
  match (self, other) {
    (There(a), There(b)) if a.entity == b.entity => Some((a.id, b.id))
    (Cell(a, c), Cell(b, d)) if a.entity == b.entity && c == d =>
      Some((a.id, b.id))
    (Key(a, i, x), Key(b, j, y)) if a == b && i == j => Some((x, y))
    (Next(a, c, x), Next(b, d, y)) if a == b && c == d => Some((x, y))
    _ => None
  }
}

///|
/// Whether both may be one place.
pub fn may_be_one(ground : &Ground, a : Place, b : Place) -> Bool {
  a.beside(b) is Some((x, y)) && ground.same(x, y) != Some(false)
}

///|
/// Whether both are certainly one place.
fn are_one(ground : &Ground, a : Place, b : Place) -> Bool {
  a.beside(b) is Some((x, y)) && ground.same(x, y) == Some(true)
}

///|
/// Whether the two are certainly one row.
fn one_row(ground : &Ground, a : @plan.RowKey, b : @plan.RowKey) -> Bool {
  a.entity == b.entity && ground.same(a.id, b.id) == Some(true)
}

///|
/// Whether the place is certainly a cell of that row, or whether that row is there.
fn is_of(ground : &Ground, at : Place, row : @plan.RowKey) -> Bool {
  at is (Cell(r, _) | There(r)) && one_row(ground, r, row)
}

///|
/// Whether the place is told by the very name of this row: one of a set has a name of its own there, also where nothing
/// is known of it.
fn at_row(at : Place, row : @plan.RowKey?) -> Bool {
  at is (Cell(r, _) | There(r)) && row == Some(r)
}
