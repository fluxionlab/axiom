// How tables and columns are named in the database. Whoever writes a statement asks here.
//
// A name of an application begins with a letter and has letters, digits and `_` only, so one that
// begins with `_` or has a dot is never one of its own.

///|
/// A column the kernel adds to the table of every entity.
#derive(Eq, Debug)
pub(all) enum Own {
  /// Set while a row gives up a key that another row of the same landing takes. A table has it when
  /// a key of it can change; none has one yet, as a plan has no keys yet.
  Aside
  /// How often the row was changed.
  Version
  /// The event that changed it last. Rows of any kind may have caused one, so the database does not
  /// hold it to a table.
  LastEvent
}

///|
fn quoted(name : String) -> String {
  "\"\{name.replace_all(old="\"", new="\"\"")}\""
}

///|
/// The table of an entity.
pub fn table(entity : String) -> String {
  quoted(entity)
}

///|
/// The column of an entity as its author named it, or `id`.
pub fn column(name : String) -> String {
  quoted(name)
}

///|
pub fn own(which : Own) -> String {
  quoted(own_name(which))
}

///|
fn own_name(which : Own) -> String {
  match which {
    Aside => "_aside"
    Version => "_version"
    LastEvent => "_event"
  }
}

///|
/// Beside personal data that may be absent: whether it is erased, or was never there. Only a column
/// of such a type has one (`Column::has_mark`): of another, no value is an erased one.
pub fn erased_mark(column : String) -> String {
  quoted(mark_name(column))
}

///|
fn mark_name(column : String) -> String {
  name_within(column, "erased")
}

///|
/// The name of something that belongs to `whole`. It is no longer than PostgreSQL takes: one that
/// would be is cut, and ends with digits that tell it from others.
fn name_within(whole : String, part : String) -> String {
  let name = "\{whole}.\{part}"
  let short = @storage.readable_physical_identifier("", name)
  if short == name {
    return name
  }
  // It ends with `_` and 12 digits. The dot is what no application has in a name.
  let digits = short.length() - 12
  "\{short[:digits - 1]}.\{short[digits:]}"
}
