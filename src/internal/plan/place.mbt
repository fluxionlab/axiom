///|
/// The cells of a row, or the items of a payload, by the name the author gave each.
pub type Cells = Map[String, Value]

///|
/// One row of one entity.
#derive(Eq, Hash, Debug)
pub(all) struct RowKey {
  entity : String
  id : String
}

///|
/// The one order in which rows are locked: by the name of the entity, then by the id, both by their
/// code units. `String` compares by length first, so its own order is never used for this.
pub fn RowKey::before(self : RowKey, other : RowKey) -> Bool {
  match by_units(self.entity, other.entity) {
    0 => by_units(self.id, other.id) < 0
    n => n < 0
  }
}

///|
fn by_units(a : String, b : String) -> Int32 {
  let least = if a.length() < b.length() { a.length() } else { b.length() }
  for i in 0..<least {
    let order = a.code_unit_at(i).compare(b.code_unit_at(i))
    if order != 0 {
      return order
    }
  }
  a.length().compare(b.length())
}

///|
/// A row as it was read: all its columns, those of the kernel apart.
#derive(Eq, Debug)
pub(all) struct Stored {
  key : RowKey
  cells : Cells
  version : Int32
  /// The event that changed it last.
  event : String
}
