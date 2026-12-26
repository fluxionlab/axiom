// The framework's own tables. `@storage.framework_tables` has those of every database, and what is
// here adds those of the queues, which follow from the model. Whoever installs, migrates or
// attaches takes them from here, and what is looked for in a database is read from the statements
// that make it.

///|
/// The tables of the queues that the model of `storage` needs: of asynchronous computations, of the
/// outbox and of the timers. Beside others, where the `search_path` goes on to another schema, it
/// needs the outbox and the timers whatever it declares: a worker looks into them, and would find
/// those of the application there.
fn queue_tables_of(
  storage : @storage.ERStorage,
  beside_others : Bool,
) -> Array[@storage.FrameworkTable] raise MigrationError {
  let dialect = storage.schema_dialect
  let tables : Array[@storage.FrameworkTable] = []
  for pair in collect_schema_async_task_targets(storage.schema) {
    let (target, name) = pair
    let statements = @async_computations.async_task_setup_statements(
      dialect, target, name,
    ) catch {
      err => raise MigrationError::Storage(err)
    }
    tables.push(@storage.FrameworkTable::new(name, statements))
  }
  if beside_others || schema_needs_outbox_table(storage.schema) {
    tables.push(
      @storage.FrameworkTable::new(
        @async_computations.outbox_table_name,
        @async_computations.outbox_setup_statements(dialect),
      ),
    )
  }
  if beside_others || schema_needs_scheduled_trigger_table(storage.schema) {
    tables.push(
      @storage.FrameworkTable::new(
        @async_computations.scheduled_trigger_table_name,
        @async_computations.scheduled_trigger_setup_statements(dialect),
      ),
    )
  }
  tables
}

///|
/// The tables of the framework for the model of `storage`, those of the queues included.
fn framework_tables_of(
  storage : @storage.ERStorage,
  beside_others~ : Bool = false,
) -> Array[@storage.FrameworkTable] raise MigrationError {
  @storage.framework_tables(storage.dialect)..append(
    queue_tables_of(storage, beside_others),
  )
}

///|
/// The columns that `statement`, which makes a table of the framework, gives it, each with what adds
/// it to a table that is there. A column that needs a value in every row cannot be added.
fn columns_made_by(
  dialect : @driver.Dialect,
  statement : String,
) -> Array[(String, String?)] {
  let chars = statement.to_array()
  guard sql_tokens(chars, dialect~) is Some(tokens) &&
    tokens.search_by(t => t.kind is Symbol('(')) is Some(open) &&
    sql_group_end(tokens, open) is Some(end) else {
    return []
  }
  sql_table_parts(tokens[open + 1:end]).filter_map(part => {
    guard part.column is Some(column) else { return None }
    let has = (word : String) => {
      part.tokens.iter().any(token => token.is_keyword([word]))
    }
    let added = if has("PRIMARY") || (has("NULL") && !has("DEFAULT")) {
      None
    } else {
      let last = part.tokens[part.tokens.length() - 1]
      Some(sql_text(chars[part.tokens[0].start:last.end]))
    }
    Some((column, added))
  })
}

///|
/// The indexes that `table` has, each with the statement that makes it.
fn indexes_made_by(table : @storage.FrameworkTable) -> Array[(String, String)] {
  table.statements
  .iter()
  .filter_map(statement => {
    if (
        statement.has_prefix("CREATE INDEX ") ||
        statement.has_prefix("CREATE UNIQUE INDEX ")
      ) &&
      statement.split("\"").collect() is [_, name, ..] {
      Some((name.to_owned(), statement))
    } else {
      None
    }
  })
  .collect()
}

///|
/// What is to be done so that `catalog` has the tables of the framework for the model of `storage` as
/// they are now: each statement with what it is known by in the log of a run, and whether what it
/// makes is there already. An earlier version may have made a table that has got columns since.
fn framework_table_steps(
  storage : @storage.ERStorage,
  catalog : DatabaseCatalog,
) -> Array[(String, Bool, String)] raise MigrationError {
  let steps : Array[(String, Bool, String)] = []
  let tables = framework_tables_of(storage, beside_others=catalog.goes_on)
  for table in tables {
    let there = catalog.tables.get(table.name)
    if there is Some(there) {
      for column in columns_made_by(storage.dialect, table.statements[0]) {
        if column is (name, Some(definition)) && !there.columns.contains(name) {
          steps.push(
            (
              "pre-ddl:framework-column:\{table.name}:\{name}",
              false,
              "ALTER TABLE \{storage.dialect.quote_identifier(table.name)} ADD COLUMN \{definition}",
            ),
          )
        }
      }
    }
    for i, sql in table.statements {
      steps.push(
        (
          "pre-ddl:framework:\{table.name}:\{i}",
          i == 0 && there is Some(_),
          sql,
        ),
      )
    }
  }
  // A queue that the model does not have is there with its entries all the same.
  let made = tables.map(table => table.name)
  let there = Map::from_iter(
    catalog.tables
    .iter()
    .map(table => (table.0, table.1.columns.keys().collect())),
  )
  for name in @storage.queue_tables_among(there.iter2()) {
    if !made.contains(name) {
      for
        i, sql in @async_computations.queue_note_statements(
          storage.dialect,
          name,
        ) {
        steps.push(("pre-ddl:framework-note:\{name}:\{i}", false, sql))
      }
    }
  }
  steps
}

///|
/// What of the framework's tables the model of `storage` cannot do without and `catalog` has not,
/// each with what makes it. A manifest does not tell of these tables. With `to_migrate`, only what a
/// migration cannot make: a column that needs a value in every row.
fn framework_tables_less(
  storage : @storage.ERStorage,
  catalog : DatabaseCatalog,
  to_migrate~ : Bool = false,
) -> Array[SchemaSupersetViolation] raise MigrationError {
  let out : Array[SchemaSupersetViolation] = []
  let task_tables = collect_schema_async_task_targets(storage.schema).map(t => {
    t.1
  })
  for table in framework_tables_of(storage) {
    let { name, statements, } = table
    if !storage.needs_framework_table(table) {
      continue
    }
    let all = statements.iter().join("; ")
    guard catalog.tables.get(name) is Some(there) else {
      if !to_migrate {
        let missing = SchemaSupersetViolation::missing_table(name, [])
        let how = if task_tables.contains(name) {
          ". It holds the tasks of an asynchronous computation. If they are in a table of another name, as an earlier version gave it, rename that one; if there have been none, make it: "
        } else {
          ". To make it: "
        }
        out.push({ ..missing, reason: missing.reason + how + all, })
      }
      continue
    }
    for column in columns_made_by(storage.dialect, statements[0]) {
      let (column, definition) = column
      if there.columns.contains(column) || (to_migrate && definition is Some(_)) {
        continue
      }
      let missing = SchemaSupersetViolation::missing_column(name, column)
      let how = match definition {
        Some(definition) =>
          ". The table is the framework's. To add it: ALTER TABLE \{storage.dialect.quote_identifier(name)} ADD COLUMN \{definition}"
        None =>
          ". The table is the framework's, and this column cannot be added to a table with rows: when its entries are finished, drop the table. To make it then: \{all}"
      }
      out.push({ ..missing, reason: missing.reason + how, })
    }
    // The indexes of a table that has been renamed keep the names they had.
    if !to_migrate && !task_tables.contains(name) {
      for index in indexes_made_by(table) {
        let (index, statement) = index
        if !there.indexes.contains(index) {
          out.push(
            make_managed_index_violation(
              "missing-framework-index",
              name,
              index,
              name,
              "the framework's table '\{name}' has no index '\{index}'. To make it: \{statement}",
            ),
          )
        }
      }
    }
  }
  out
}

///|
/// The sequence of PostgreSQL that the ids are counted in, which is not among the tables of a catalog.
/// Without it they would be counted in that of another application, if the `search_path` goes on to one.
async fn id_sequence_violations(
  storage : @storage.ERStorage,
  driver : &@driver.DatabaseDriver,
) -> Array[SchemaSupersetViolation] raise MigrationError {
  guard storage.dialect is Postgres else { return [] }
  let there = live_object_kinds(Postgres, (sql, params) => {
    driver.query(sql, params)
  })
  framework_tables_of(storage)
  .filter(table => {
    table.name == @storage.postgres_id_sequence_name &&
    !there.contains(@core.table_name_key(table.name))
  })
  .map(table => {
    ..SchemaSupersetViolation::missing_table(table.name, []),
    reason: "missing sequence \"\{table.name}\". To make it: \{table.statements.iter().join("; ")}",
  })
}

///|
/// `framework_tables_less`, with the sequence of the ids, and the queues that are not noted in
/// `_ExternalBlobPlace_`. Where the model has large objects, that is missing too: as long as it is,
/// none of them is deleted.
async fn framework_table_violations(
  storage : @storage.ERStorage,
  driver : &@driver.DatabaseDriver,
  catalog : DatabaseCatalog,
) -> Array[SchemaSupersetViolation] raise MigrationError {
  let out = framework_tables_less(storage, catalog)
  out.append(id_sequence_violations(storage, driver))
  let columns = catalog.tables
    .iter()
    .map(table => (table.0, table.1.columns.keys().collect()))
  let not_noted = storage.queue_tables_not_noted(
    driver,
    Map::from_iter(columns),
  ) catch {
    err => raise MigrationError::Storage(err)
  }
  for table in not_noted {
    let statements = @async_computations.queue_note_statements(
      storage.dialect,
      table,
    )
    out.push(
      make_managed_index_violation(
        "queue-not-noted",
        table,
        table,
        table,
        "missing note of the queue \"\{table}\" in \"_ExternalBlobPlace_\". To make it: \{statements.join("; ")}",
      ),
    )
  }
  out
}
