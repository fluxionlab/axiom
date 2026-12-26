///|
/// A table of the framework, and what makes it and its indexes if they are absent: the statement that
/// makes the table first. They may be executed again and again.
pub struct FrameworkTable {
  name : String
  statements : ReadOnlyArray[String]
}

///|
pub fn FrameworkTable::new(
  name : String,
  statements : ArrayView[String],
) -> FrameworkTable {
  { name, statements: ReadOnlyArray::from_array(statements), }
}

///|
/// The tables that the framework needs in every database, whatever the model. Who sets up a database,
/// migrates one or attaches to one takes them from here, so that none of them can miss one. Those of
/// the queues are made for the models that need them.
pub fn framework_tables(dialect : @driver.Dialect) -> Array[FrameworkTable] {
  [
    FrameworkTable::new(real_dictionary_table_name, [
      create_real_dictionary_table_sql(dialect),
    ]),
    FrameworkTable::new(dispatch_idempotency_table_name, [
      create_dispatch_idempotency_table_sql(dialect),
    ]),
    FrameworkTable::new(
      external_blob_table_name,
      create_external_blob_table_statements(dialect),
    ),
    FrameworkTable::new(external_blob_place_table_name, [
      create_blob_place_table_sql(dialect),
    ]),
    FrameworkTable::new(postgres_id_sequence_name, [
      create_id_sequence_sql(dialect),
    ]),
  ]
}

///|
/// Whether a database without `table` cannot be worked on. The ids are counted in a table that SQLite
/// makes when the first is given, and in a sequence of PostgreSQL that is not among the tables; an
/// earlier version has not made the tables of the contents outside the database, and only who has a
/// store for them needs those.
pub fn ERStorage::needs_framework_table(
  self : ERStorage,
  table : FrameworkTable,
) -> Bool {
  if table.name == postgres_id_sequence_name {
    false
  } else if table.name == external_blob_table_name ||
    table.name == external_blob_place_table_name {
    self.blob_store is Some(_)
  } else {
    true
  }
}

///|
/// What the automatic ids are counted in: a table with one row on SQLite.
fn create_id_sequence_sql(dialect : @driver.Dialect) -> String {
  let name = dialect.quote_identifier(postgres_id_sequence_name)
  match dialect {
    Postgres =>
      "CREATE SEQUENCE IF NOT EXISTS \{name} START WITH 1 INCREMENT BY 1"
    Sqlite =>
      "CREATE TABLE IF NOT EXISTS \{name} (\"one\" INTEGER PRIMARY KEY CHECK (\"one\" = 1), \"last\" INTEGER NOT NULL)"
  }
}
