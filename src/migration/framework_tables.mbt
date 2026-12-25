///|
/// A table that is the framework's and no record's, by the statements that make it:
/// its columns and indexes are read from them, so that what is looked for in a
/// database is what is made in one.
priv struct FrameworkTable {
  name : String
  /// Each `CREATE … IF NOT EXISTS`, the table's first.
  statements : Array[String]
  /// Of an asynchronous computation: its name follows from the declaration, and the
  /// indexes of a table renamed to it keep the names they had.
  is_task_table : Bool
}

///|
/// The framework's tables that a database of `storage`'s schema has.
fn framework_tables(
  storage : @storage.ERStorage,
) -> Array[FrameworkTable] raise MigrationError {
  let tables : Array[FrameworkTable] = [
    {
      name: @storage.real_dictionary_table_name,
      statements: [@storage.compile_real_dictionary_ddl(storage.dialect)],
      is_task_table: false,
    },
    {
      name: @storage.dispatch_idempotency_table_name,
      statements: [@storage.compile_dispatch_idempotency_ddl(storage.dialect)],
      is_task_table: false,
    },
  ]
  for pair in collect_schema_async_task_targets(storage.schema) {
    let (target, name) = pair
    let statements = @async_computations.compile_async_task_table_ddl(
      storage.schema_dialect,
      target,
      name,
    ) catch {
      err => raise MigrationError::Storage(err)
    }
    tables.push({ name, statements, is_task_table: true, })
  }
  if schema_needs_outbox_table(storage.schema) {
    tables.push({
      name: @async_computations.outbox_table_name,
      statements: @async_computations.compile_outbox_ddl(storage.schema_dialect),
      is_task_table: false,
    })
  }
  if schema_needs_scheduled_trigger_table(storage.schema) {
    tables.push({
      name: @async_computations.scheduled_trigger_table_name,
      statements: @async_computations.compile_scheduled_trigger_ddl(
        storage.schema_dialect,
      ),
      is_task_table: false,
    })
  }
  tables
}

///|
/// The names in the statement that makes the table, of its columns.
fn FrameworkTable::columns(self : FrameworkTable) -> Array[String] {
  guard sql_tokens(self.statements[0].to_array()) is Some(tokens) &&
    tokens.search_by(token => token.kind is Symbol('(')) is Some(open) else {
    return []
  }
  // Every column is written in quotes, and no other part of the table begins so.
  sql_split_at_commas(tokens[open + 1:tokens.length() - 1]).filter_map(part => {
    if part[0].kind is Quoted(name) {
      Some(name)
    } else {
      None
    }
  })
}

///|
/// The names of the indexes the other statements make, each with its statement.
fn FrameworkTable::indexes(self : FrameworkTable) -> Array[(String, String)] {
  let out = []
  for statement in self.statements[1:] {
    if sql_tokens(statement.to_array()) is Some(tokens) &&
      tokens.iter().find_first(token => token.kind is Quoted(_)) is Some(token) &&
      token.kind is Quoted(name) {
      out.push((name, statement))
    }
  }
  out
}

///|
/// Where the framework's tables in the database are not those of `storage`'s schema.
/// Those that are not there are told if `absent_too`: a migration makes them.
fn framework_table_violations(
  storage : @storage.ERStorage,
  catalog : DatabaseCatalog,
  absent_too~ : Bool,
) -> Array[SchemaSupersetViolation] raise MigrationError {
  let out : Array[SchemaSupersetViolation] = []
  for table in framework_tables(storage) {
    let make = table.statements[0]
    match catalog.tables.get(table.name) {
      None =>
        if absent_too {
          let missing = SchemaSupersetViolation::missing_table(table.name, [])
          let how = if table.is_task_table {
            ". It holds the tasks of an asynchronous computation. If they are in a table of another name, as an earlier version gave it, rename that one; if there have been none, make it: "
          } else {
            ". To make it: "
          }
          // With its indexes, which would be asked for next.
          out.push({
            ..missing,
            reason: missing.reason + how + table.statements.join("; "),
          })
        }
      Some(there) => {
        for column in table.columns() {
          if !there.columns.contains(column) {
            let missing = SchemaSupersetViolation::missing_column(
              table.name,
              column,
            )
            out.push({
              ..missing,
              reason: missing.reason +
              ". The table is the framework's, which makes it by: " +
              make,
            })
          }
        }
        if absent_too && !table.is_task_table {
          for index in table.indexes() {
            let (name, statement) = index
            if !there.indexes.contains(name) {
              out.push(
                make_managed_index_violation(
                  "missing-framework-index",
                  table.name,
                  name,
                  table.name,
                  "the framework's table '\{table.name}' has no index '\{name}'. To make it: \{statement}",
                ),
              )
            }
          }
        }
      }
    }
  }
  out
}
