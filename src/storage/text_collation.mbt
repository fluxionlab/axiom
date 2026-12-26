///|
/// The collation that text is ordered and compared by in every statement on
/// PostgreSQL, whatever that of the database is: the order of the bytes, which
/// is also that of SQLite and of the rules that are evaluated in memory.
pub let text_collation : String = "C"

///|
/// The type of a column for text, in the statement that makes it. PostgreSQL
/// uses an index only for a statement of the same collation, and compares two
/// columns by one, so that all of them have it, those of the framework too. Only
/// a property type of the application has the type that is written there.
pub fn text_column_type(dialect : @driver.Dialect) -> String {
  match dialect {
    Sqlite => "TEXT"
    Postgres => "TEXT COLLATE \"\{text_collation}\""
  }
}

///|
/// The type of the column in the statement that makes it.
pub fn ColumnMapping::column_type(
  self : ColumnMapping,
  dialect : @driver.Dialect,
) -> String {
  match dialect {
    Sqlite => self.sqlite_type
    Postgres =>
      if self.is_postgres_text() {
        text_column_type(dialect)
      } else {
        self.postgres_type
      }
  }
}

///|
/// Whether the column is one for text on PostgreSQL. That of a property type of
/// the application is not: the application writes its type, and answers for the
/// collation.
fn ColumnMapping::is_postgres_text(self : ColumnMapping) -> Bool {
  !(self.logical_kind is Custom(_)) && self.postgres_type == "TEXT"
}

///|
/// A column for text that a PostgreSQL database has.
#derive(Eq, Debug)
pub(all) struct LiveTextColumn {
  table_name : String
  column_name : String
  /// `None` is that of the database, also where this is `"C"`.
  collation : String?
}

///|
/// Which of `live` this schema or the framework keeps text in and have another
/// collation than `text_collation`, by table and column. Tables and columns
/// that others have made in the database are not among them, nor are columns of
/// a property type of the application.
pub fn ERStorage::text_columns_of_other_collation(
  self : ERStorage,
  live : ArrayView[LiveTextColumn],
) -> Array[LiveTextColumn] {
  let declared : Map[String, Bool] = Map([])
  let add = (table : String, columns : Array[ColumnMapping]) => {
    for column in columns {
      if column.is_postgres_text() {
        declared.set(table + "\u0000" + column.column_name, true)
      }
    }
  }
  for _, entity in self.table_map.entities {
    add(entity.table_name, entity.columns)
  }
  for _, relation in self.table_map.relations {
    if relation.layout is JoinTable(table_name~, ..) {
      add(table_name, relation.columns)
    }
  }
  let task_tables : Map[String, Bool] = Map([])
  for binding in self.schema.resolved_bindings() {
    if binding.spec.async_config() is Some(config) {
      task_tables.set(config.task_record_name, true)
    }
  }
  let out = []
  for column in live {
    let { table_name, column_name, collation, } = column
    if collation != Some(text_collation) &&
      (
        declared.contains(table_name + "\u0000" + column_name) ||
        @core.framework_table_names.contains(table_name) ||
        table_name.has_prefix("_AsyncTask_") ||
        task_tables.contains(table_name)
      ) {
      out.push(column)
    }
  }
  out.sort_by((a, b) => {
    let by_table = a.table_name.lexical_compare(b.table_name)
    if by_table != 0 {
      by_table
    } else {
      a.column_name.lexical_compare(b.column_name)
    }
  })
  out
}

///|
/// The statement that gives `columns` of `table` the collation of text. The
/// server makes the indexes, keys and checks that have them anew.
pub fn text_collation_statement(
  table : String,
  columns : ArrayView[String],
) -> String {
  let d : @driver.Dialect = Postgres
  let changes = columns.map(column => {
    "ALTER COLUMN \{d.quote_identifier(column)} TYPE \{text_column_type(d)}"
  })
  "ALTER TABLE \{d.quote_identifier(table)} \{changes.join(", ")}"
}

///|
/// `text_collation_statement` for all of `columns`, one for each table.
pub fn text_collation_statements(
  columns : ArrayView[LiveTextColumn],
) -> Array[String] {
  let by_table : Map[String, Array[String]] = Map([])
  for column in columns {
    by_table.get_or_init(column.table_name, () => []).push(column.column_name)
  }
  let out = []
  for table, names in by_table {
    out.push(text_collation_statement(table, names))
  }
  out
}

///|
/// What to do about columns of another collation: `statements`, or a migration.
pub fn text_collation_advice(statements : ArrayView[String]) -> String {
  "Every statement orders text by \"\{text_collation}\", and an index of another collation is of no use to it. With no other writer, run the following, or let a migration do it: \{statements.map(s => s + ";").join(" ")}"
}

///|
/// Refuses a PostgreSQL database that has text in columns of another collation
/// than `text_collation`, which versions before this rule have made; names all
/// of them and the statements that change them.
pub async fn ERStorage::require_text_collation(
  self : ERStorage,
  driver : &@driver.DatabaseDriver,
) -> Unit raise StorageError {
  guard driver.dialect() is Postgres else { return }
  let rows = driver.query(
    "SELECT c.table_name, c.column_name, c.collation_name FROM information_schema.columns AS c JOIN information_schema.tables AS t ON t.table_schema = c.table_schema AND t.table_name = c.table_name WHERE c.table_schema = current_schema() AND t.table_type = 'BASE TABLE' AND c.data_type = 'text'",
    [],
  ) catch {
    err => raise Driver(err)
  }
  let live = rows.map(row => {
    let text = (name : String) => row.get(name).bind(@driver.SqlValue::as_text)
    {
      table_name: text("table_name").unwrap_or(""),
      column_name: text("column_name").unwrap_or(""),
      collation: text("collation_name"),
    }
  })
  let other = self.text_columns_of_other_collation(live)
  guard !other.is_empty() else { return }
  let names = other.map(c => "'\{c.table_name}.\{c.column_name}'").join(", ")
  raise Unsupported(
    "The database has \{other.length()} column(s) for text with another collation than \"\{text_collation}\": \{names}. \{text_collation_advice(text_collation_statements(other))}",
  )
}
