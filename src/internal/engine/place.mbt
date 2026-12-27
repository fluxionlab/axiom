// What a dispatch speaks of: the rows, and what can be asked of them or written.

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
fn Place::text(self : Place) -> String {
  match self {
    There(row) => "\{row.entity} \{row.id}"
    Cell(row, column) => "\{row.entity} \{row.id}.\{column}"
    Key(entity, key, _) => "the \{entity} with key \{key}"
    Next(entity, column, _) => "the next number of \{entity}.\{column}"
  }
}

///|
/// The row it stands in; None where it is no row's.
fn Place::row(self : Place) -> @plan.RowKey? {
  match self {
    There(row) | Cell(row, _) => Some(row)
    Key(_, _, _) | Next(_, _, _) => None
  }
}

///|
/// One row an expression can speak of.
priv enum At {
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
fn At::id(self : At) -> String {
  match self {
    Row(key) | Caused(key, _) | Kept(key, _) => key.id
    Given(_, id, _) => id
  }
}

///|
/// Whether the two are one row.
fn At::same_row(self : At, other : At) -> Bool {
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
priv struct Stand {
  event : At
  was : At?
}

///|
fn group_name(group : Array[String], cells : @plan.Cells) -> String {
  "of " + group.map(c => @names.spelled(cells.get(c).unwrap_or(Null))).join("")
}

///|
/// What the declarations say, whatever the rows are.
fn Work::facts(self : Work) -> Facts {
  self.run.engine.index.facts
}

///|
fn by_payload(work : Work, event : Kind) -> Bool {
  event is Start && work.start is Given(_, _, _)
}
