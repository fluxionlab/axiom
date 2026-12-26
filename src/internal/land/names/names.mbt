///|
/// The columns the kernel keeps in the tables of the application. An application can name a thing
/// only with letters, digits and `_`, a letter first, so none of these is ever one of its own.
#derive(Eq, Debug)
pub(all) enum Own {
  /// `"_aside"`: 1 while the row gives up its key to another of the same dispatch. A table has it
  /// when the entity has a key.
  Aside
  /// `"_version"`
  Version
  /// `"_event"`: the event that changed the row last.
  LastEvent
  /// `"_born"`: the moment of the dispatch that put the row there. A table has it when the entity has
  /// a key that says `replays`.
  Born
  /// `"_born_as"`: what stood in the row at that moment, of the columns that may have become something
  /// else since. A table has it when it has `Born` and such a column.
  BornAs
}

///|
/// The tables of the kernel.
#derive(Eq, Debug)
pub(all) enum KernelTable {
  Event
  /// What has become of each row, and of each cell of it.
  Change
  Request
  Received
  Personal
  Erasing
  /// Every large object: who handed it in, its size, type and digest, and whether it is to be taken
  /// away. The content is in the store.
  Blob
  Access
  Trouble
  /// The last number given out within each group of a sequence.
  Number
  /// Which engine the database belongs to, and the fingerprints: the current one and those before.
  Engine
}

///|
/// The most bytes PostgreSQL takes for a name. It cuts a longer one and says nothing, and two that
/// begin alike would be one.
const Longest : Int32 = 63

///|
/// The name in quotes. Every name is ASCII, so its length is its bytes. What is cut has a dot, which
/// no name of an application has.
fn quoted(name : String) -> String {
  if name.length() <= Longest {
    return "\"\{name}\""
  }
  let digest = @digest.sha256_hex(name)
  "\"\{name[:Longest - 13]}.\{digest[:12]}\""
}

///|
/// The table of an entity. Each of these gives the name as it stands in a statement, in quotes. One
/// of more than 63 bytes becomes its beginning and a digest of the whole, the same every time.
pub fn table(entity : String) -> String {
  quoted(entity)
}

///|
pub fn kernel_table(table : KernelTable) -> String {
  match table {
    Event => "\"_Event_\""
    Change => "\"_Change_\""
    Request => "\"_Request_\""
    Received => "\"_Received_\""
    Personal => "\"_Personal_\""
    Erasing => "\"_Erasing_\""
    Blob => "\"_Blob_\""
    Access => "\"_Access_\""
    Trouble => "\"_Trouble_\""
    Number => "\"_Number_\""
    Engine => "\"_Engine_\""
  }
}

///|
/// `"door_code"` for `door_code`.
pub fn column(name : String) -> String {
  quoted(name)
}

///|
/// `"door_code.erased"`: whether what stood there has been erased. Only personal data that may be
/// absent has it (`Tables::has_mark`); where a value must be there, none means that it was erased.
pub fn erased_mark(column : String) -> String {
  quoted("\{column}.erased")
}

///|
pub fn own(own : Own) -> String {
  match own {
    Aside => "\"_aside\""
    Version => "\"_version\""
    LastEvent => "\"_event\""
    Born => "\"_born\""
    BornAs => "\"_born_as\""
  }
}

///|
/// The index that keeps the key at this place in the keys of the entity.
pub fn key_index(entity : String, key : Int32) -> String {
  quoted("\{entity}.key.\{key}")
}

///|
/// The foreign key of this reference, and the index of its column.
pub fn reference(entity : String, column : String) -> String {
  quoted("\{entity}.\{column}")
}

///|
/// The index by which the rows are found for which this timer has not gone off yet.
pub fn due_index(entity : String, timer : String) -> String {
  quoted("\{entity}.\{timer}.due")
}

///|
/// The index of the line this column is taken from.
pub fn line_index(entity : String, column : String) -> String {
  quoted("\{entity}.\{column}.line")
}

///|
/// The constraint that nothing stands beside the mark of an erased value.
pub fn erased_check(entity : String, column : String) -> String {
  quoted("\{entity}.\{column}.erased")
}

///|
/// What always holds of a row of this entity.
pub fn row_check(entity : String, check : Int32) -> String {
  quoted("\{entity}.check.\{check}")
}

///|
/// What keeps the rows of this entity from overlapping: on PostgreSQL the constraint, and on SQLite the
/// index by which the others with the same values are found.
pub fn apart(entity : String, place : Int32) -> String {
  quoted("\{entity}.apart.\{place}")
}

///|
/// The constraint that none of them ends before it begins.
pub fn apart_order(entity : String, place : Int32) -> String {
  quoted("\{entity}.apart.\{place}.order")
}

///|
pub fn primary_key(entity : String) -> String {
  quoted("\{entity}.id")
}

///|
/// What is locked for one key with these values: the entity, the place of the key, the values, and
/// for a pair the lesser first. No state is part of it. None where a value is `Null` or erased: such
/// a row has no key.
///
/// The values stand in it as a digest, for they may be personal data, and a lock is named in logs.
/// Every column of the key has to be among `cells`: without one it would go unlocked, so that ends
/// the program.
pub fn key_lock(
  entity : String,
  key : Int32,
  plan : @plan.KeyPlan,
  cells : @plan.Cells,
) -> String? {
  let values = []
  for c in plan.columns {
    match cells.get(c) {
      None => abort("a key of \{entity} is asked for without its column \{c}")
      Some(Null | Gone) => return None
      Some(v) => values.push(spelled(v))
    }
  }
  if plan.pair && values is [a, b] && before(b, a) {
    values[0] = b
    values[1] = a
  }
  Some("\{entity}.key.\{key} \{@digest.sha256_hex(values.join(""))}")
}

///|
/// What is locked for a row with these values, for as long as it is asked whether it overlaps with
/// another that has the same: the values stand in it as in `key_lock`. None where the row does not count.
pub fn apart_lock(
  entity : String,
  place : Int32,
  plan : @plan.ApartPlan,
  cells : @plan.Cells,
) -> String? {
  if plan.while_ is Some((column, states)) &&
    !(cells.get(column) is Some(Text(s)) && states.contains(s)) {
    return None
  }
  let values = []
  for c in plan.columns {
    match cells.get(c) {
      None | Some(Null | Gone) => return None
      Some(v) => values.push(spelled(v))
    }
  }
  Some("\{entity}.apart.\{place} \{@digest.sha256_hex(values.join(""))}")
}

///|
fn before(a : String, b : String) -> Bool {
  let as_row = id => @plan.RowKey::{ entity: "", id, }
  as_row(a).before(as_row(b))
}

///|
/// No two values, and no two rows of values, are spelled alike.
pub fn spelled(value : @plan.Value) -> String {
  match value {
    Null => "n;"
    Gone => "g;"
    Text(s) => "t\{s.length()}:\{s}"
    Int(n) => "i\{n};"
    Real(x) => "r\{x};"
    Bool(b) => "b\{b};"
    Many(all) => "m\{all.length()}:\{all.map(spelled).join("")}"
    Floats(all) => "f\{all.length()}:\{all.map(x => "\{x};").join("")}"
    One(cells) => {
      let names = cells.keys().collect()
      names.sort()
      "o\{names.length()}:\{names.map(n => spelled(Text(n)) + spelled(cells[n])).join("")}"
    }
  }
}

///|
/// Beside a row: for which moment the timer has gone off last.
pub fn fired(timer : String) -> String {
  quoted("\{timer}.fired")
}
