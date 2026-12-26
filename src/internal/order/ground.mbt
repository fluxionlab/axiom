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
/// All else here only says what there is; what a rule may do with it, and where two of them meet, is told in this
/// package and nowhere else.
pub(open) trait Ground {
  /// Whether the two names, both of rows of one entity, of one key or of groups of one column, are of the same. None
  /// where that cannot be told.
  fn same(Self, String, String) -> Bool?
  /// Whether two names that have been told and are not alike are always of two. Then a place is looked up by its name
  /// and need not be held against each of the others.
  fn told_apart(Self) -> Bool
  fn facts(Self) -> Facts
  /// Who calls.
  fn by(Self) -> @plan.ByPlan?
  /// The row as the layer has found it. None where there is no such row.
  fn row(Self, @plan.RowKey) -> @plan.Cells? raise @eval.Short
  /// The rows of this entity that point at the row with this id by this column, as the layer has found them.
  fn children(Self, String, String, String) -> Array[String] raise @eval.Short
  /// The rows that have this key as the layer finds it.
  fn with_key(Self, String, Int32, @plan.Cells) -> Array[String] raise @eval.Short
  /// Whether this dispatch has made the row.
  fn made(Self, @plan.RowKey) -> Bool
  /// What the expression comes to as the layer has found the rows.
  fn value(Self, @plan.Ast, Stand) -> @plan.Value raise @eval.Short
  /// What the column of this entity is given, for this host.
  fn cell(Self, String, @plan.CellPlan, Stand, At?) -> @plan.Value raise @eval.Short
  /// What a key with these values is called. None where one of them is not there: then there is no key.
  fn key_name(Self, String, Int32, @plan.KeyPlan, @plan.Cells) -> String?
  /// What the group is called that has these values in its columns.
  fn group_name(Self, Array[String], @plan.Cells) -> String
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
/// Two rows of one set of which nothing can be told but that they are two.
let any_two : Array[String] = ["*1", "*2"]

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
