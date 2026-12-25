///|
/// The columns the kernel keeps in the tables of the application. An application can name a thing
/// only with letters, digits and `_`, a letter first, so none of these is ever one of its own.
#derive(Eq, Debug)
pub(all) enum Own {
  /// `"_aside"`: 1 while the row gives up its key to another of the same dispatch.
  Aside
  /// `"_version"`
  Version
  /// `"_event"`: the event that changed the row last.
  Event
}

///|
/// The tables of the kernel.
#derive(Eq, Debug)
pub(all) enum Table {
  Of(String)
  Event
  Request
  Received
  Personal
  Erasing
  /// Every large object: its body until the store has it, and whether anything still points at it.
  Blob
  Access
  Trouble
  /// The last number given out within each group of a sequence.
  Number
  /// Which engine the database belongs to, and the fingerprints: the current one and those before.
  Engine
}

///|
/// Each of these gives the name as it stands in a statement, in quotes. One of more than 63 bytes
/// becomes its beginning and a digest of the whole, the same every time.
pub fn table(table : Table) -> String {
  abort("not written yet")
}

///|
/// `"door_code"` for `door_code`.
pub fn column(name : String) -> String {
  abort("not written yet")
}

///|
/// `"door_code.erased"`: whether what stood there has been erased.
pub fn erased(column : String) -> String {
  abort("not written yet")
}

///|
pub fn own(own : Own) -> String {
  abort("not written yet")
}

///|
/// The index that keeps the key at this place in the keys of the entity.
pub fn key_index(entity : String, key : Int32) -> String {
  abort("not written yet")
}

///|
/// The foreign key of this reference.
pub fn reference(entity : String, column : String) -> String {
  abort("not written yet")
}

///|
/// What is locked for one key with these values: the entity, the place of the key, the values, and
/// for a pair the lesser first. No state is part of it. None where a value is `Null`: such a row
/// has no key.
pub fn key_lock(
  entity : String,
  key : Int32,
  plan : @plan.KeyPlan,
  cells : @plan.Cells,
) -> String? {
  abort("not written yet")
}
