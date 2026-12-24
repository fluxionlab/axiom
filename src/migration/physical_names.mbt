///|
/// Refuses a schema of which two things would have one name in the database,
/// before any statement: the tables, indexes and constraints of the records, the
/// framework's tables, and the task tables of asynchronous computations, those
/// of `previous` included.
fn require_distinct_physical_names(
  storage : @storage.ERStorage,
  previous? : MigrationManifest,
) -> Unit raise MigrationError {
  let schema = storage.schema
  require_distinct_async_task_tables(schema, previous?)
  try {
    let names = storage.physical_names()
    // The two indexes of a join table have other names when a migration makes it.
    // On SQLite they are not cut to 63 bytes, and one that is longer is like no
    // other name: those are.
    for name, relation in storage.table_map(@kernel.Cap::mint()).relations {
      let made = compile_migration_join_table_sql(
        storage,
        relation,
        ignore_unsupported_index_methods=true,
      ) catch {
        // Refused by what makes it.
        MigrationError::Storage(Unsupported(_))
        | MigrationError::DialectCapability(..) => []
        err => raise err
      }
      if made is [_, by_source, by_target, ..] {
        for sql in [by_source, by_target] {
          if sql.split("\"").collect() is [_, index, ..] && index.length() <= 63 {
            names.claim_statement(sql, "relation '\{name}'")
          }
        }
      }
    }
    for task in collect_schema_async_task_targets(schema) {
      let (target, table) = task
      for
        sql in compile_migration_async_task_table_ddl(
          storage.schema_dialect,
          storage.dialect,
          target,
          table,
        ) {
        names.claim_statement(
          sql,
          "the asynchronous computation on '\{target.source_key()}'",
        )
      }
    }
    // The two tables themselves are claimed with the framework's.
    if schema_needs_outbox_table(schema) {
      for
        sql in @async_computations.compile_outbox_ddl(storage.schema_dialect)[1:] {
        names.claim_statement(sql, "the framework's outbox")
      }
    }
    if schema_needs_scheduled_trigger_table(schema) {
      for
        sql in @async_computations.compile_scheduled_trigger_ddl(
          storage.schema_dialect,
        )[1:] {
        names.claim_statement(sql, "the framework's scheduled triggers")
      }
    }
  } catch {
    MigrationError::Storage(_) as err => raise err
    @storage.StorageError::Unsupported(_) as err =>
      raise MigrationError::Storage(err)
    err => raise normalize_migration_error(err, "pre-run")
  }
}

///|
let create_table_op_prefix : String = "pre-ddl:create-table:"

///|
/// The key of the operation that makes `table` by the first of `statements`, in
/// the log of a run. The others make its indexes. Tables made by the same
/// statements are the same: their columns, constraints and references are.
fn create_table_op_key(table : String, statements : Array[String]) -> String {
  create_table_op_prefix + table + ":" + @core.sha256_hex(statements.join("\n"))
}

///|
/// The table a key made by `create_table_op_key` is of.
fn table_of_op_key(op_key : String) -> String? {
  guard op_key.strip_prefix(create_table_op_prefix) is Some(rest) &&
    rest.length() > 65 else {
    None
  }
  Some(rest[:rest.length() - 65].to_owned())
}

///|
/// Under this instead of the id of a run, the log keeps which tables were made
/// by runs that were discarded, until a migration succeeds that has them.
let discarded_runs_id : String = "discarded-runs"

///|
/// The operations by which the run `migration_id` made tables, by table.
async fn tables_made_by_run(
  driver : &@driver.DatabaseDriver,
  migration_id : String,
) -> Map[String, String] raise MigrationError {
  let d = driver.dialect()
  let rows = driver.query(
    "SELECT \"op_key\" FROM \{d.quote_identifier(migration_op_log_table_name)} WHERE \"migration_id\" = \{d.placeholder(1)}",
    [Text(migration_id)],
  ) catch {
    err => raise MigrationError::Driver(err)
  }
  let out : Map[String, String] = Map([])
  for row in rows {
    if row.get_at(0) is Some(Text(op_key)) &&
      table_of_op_key(op_key) is Some(table) {
      out[table] = op_key
    }
  }
  out
}

///|
/// Refuses a migration that would take something for a new record's or a new
/// property's that is in the database already and is another thing: `CREATE TABLE
/// IF NOT EXISTS` leaves a table as it is, and the record's rows would go among
/// the rows in it; a column that is there is not added.
///
/// A table is the record's own when the previous manifest has it for that record,
/// or when an unfinished migration made it. One that a discarded migration made
/// may be used if it was made by the very statements that would make it now, and
/// is empty.
async fn require_new_tables_are_not_taken(
  driver : &@driver.DatabaseDriver,
  storage : @storage.ERStorage,
  previous : MigrationManifest,
  next : MigrationManifest,
  catalog : DatabaseCatalog,
  ignore_unsupported_index_methods~ : Bool,
) -> Unit raise MigrationError {
  let refuse = (reason : String) => MigrationError::Storage(Unsupported(reason))
  let recorded : Map[String, StorageTableManifest] = Map([])
  for table in previous.storage.tables {
    recorded[@core.table_name_key(table.table_name)] = table
  }
  let new_tables : Array[StorageTableManifest] = []
  for table in next.storage.tables {
    if recorded.get(@core.table_name_key(table.table_name)) is Some(before) &&
      before.table_name == table.table_name &&
      before.kind == table.kind {
      require_new_columns_fit(driver, before, table, catalog)
    } else {
      new_tables.push(table)
    }
  }
  if new_tables.is_empty() {
    return
  }
  let present = live_object_kinds(driver)
  let has_log = catalog.tables.contains(migration_op_log_table_name)
  // One to another version has to be finished or discarded first, which is refused
  // by itself.
  let made_now = if has_log &&
    load_unfinished_migration_run(driver) is Some(run) {
    tables_made_by_run(driver, run.id)
  } else {
    Map([])
  }
  let made_before = if has_log {
    tables_made_by_run(driver, discarded_runs_id)
  } else {
    Map([])
  }
  for table in new_tables {
    let name = table.table_name
    let whose = "the table '\{name}' of the new \{if table.kind == "entity" { "entity" } else { "relation" }} \{table.record_names.map(r => "'\{r}'").join(", ")}"
    let key = @core.table_name_key(name)
    if recorded.get(key) is Some(before) {
      raise refuse(
        "\{whose} would be the table '\{before.table_name}', which the previous version of the schema has for \{before.record_names.map(r => "'\{r}'").join(", ")} (names are compared without case, and by their first 63 bytes). Give the new one another name",
      )
    }
    guard present.get(key) is Some((there, kind)) else { continue }
    if there == name && made_now.contains(name) {
      continue
    }
    guard there == name && made_before.get(name) is Some(made) else {
      raise refuse(
        "\{whose} cannot be made: the database has the \{kind} '\{there}' already, which the previous version of the schema does not have for it and this migration did not make. Rename or drop the \{kind}, or give the new one another name; to take over a table as it is, record it with create_migration_baseline",
      )
    }
    let would_make = new_table_op_keys(
      storage,
      previous,
      catalog,
      ignore_unsupported_index_methods~,
    )
    let unlike = match catalog.tables.get(name) {
      Some(live) => columns_unlike(driver, table.columns, live)
      None => []
    }
    if unlike.is_empty() && would_make.get(name) != Some(made) {
      unlike.push(
        "it was made with other columns, constraints, references or indexes",
      )
    }
    if !unlike.is_empty() {
      raise refuse(
        "\{whose} is in the database already, made by a migration that was discarded, for another version of the schema: \{unlike.join("; ")}. Drop it first",
      )
    }
    let rows = driver.query(
      "SELECT 1 FROM \{driver.dialect().quote_identifier(name)} LIMIT 1",
      [],
    ) catch {
      err => raise MigrationError::Driver(err)
    }
    if !rows.is_empty() {
      raise refuse(
        "\{whose} is in the database already, made by a migration that was discarded, and has rows in it. Drop it or empty it first",
      )
    }
  }
}

///|
/// The operation that would make each new table, by its name.
fn new_table_op_keys(
  storage : @storage.ERStorage,
  previous : MigrationManifest,
  catalog : DatabaseCatalog,
  ignore_unsupported_index_methods~ : Bool,
) -> Map[String, String] raise MigrationError {
  let out : Map[String, String] = Map([])
  let (entities, _) = compile_new_entity_tables(
    storage,
    previous,
    catalog,
    ignore_unsupported_index_methods~,
  )
  for table in entities {
    out[table.mapping.table_name] = table.op_key
  }
  for _, relation in storage.table_map(@kernel.Cap::mint()).relations {
    if relation.layout is JoinTable(table_name~, ..) {
      out[table_name] = create_table_op_key(
        table_name,
        compile_migration_join_table_sql(
          storage,
          relation,
          ignore_unsupported_index_methods~,
        ),
      )
    }
  }
  out
}

///|
/// What is wrong with the columns of `live` for `columns`: which are not there,
/// and which have another type.
async fn columns_unlike(
  driver : &@driver.DatabaseDriver,
  columns : ArrayView[StorageColumnManifest],
  live : CatalogTable,
) -> Array[String] raise MigrationError {
  let out : Array[String] = []
  for column in columns {
    guard live.columns.get(column.column_name) is Some(there) else {
      out.push("the column '\{column.column_name}' is missing")
      continue
    }
    let expected = match driver.dialect() {
      Sqlite => canonical_sqlite_column_type(column.sqlite_type)
      Postgres => resolve_pg_regtype(driver, column.postgres_type)
    }
    if there.normalized_type != expected {
      out.push(
        "the column '\{column.column_name}' has the type \{there.normalized_type}, not \{expected}",
      )
    }
  }
  out
}

///|
/// Refuses a new property of a table that stays whose column is in the database
/// already with another type, or is required there and not in the schema: made by
/// a migration that was discarded, or by hand.
async fn require_new_columns_fit(
  driver : &@driver.DatabaseDriver,
  before : StorageTableManifest,
  table : StorageTableManifest,
  catalog : DatabaseCatalog,
) -> Unit raise MigrationError {
  guard catalog.tables.get(table.table_name) is Some(live) else { return }
  let there = table.columns.filter(column => {
    live.columns.contains(column.column_name) &&
    !before.columns.iter().any(c => c.column_name == column.column_name)
  })
  let unlike = columns_unlike(driver, there, live)
  for column in there {
    if column.nullable &&
      live.columns.get(column.column_name) is Some({ not_null: true, .. }) {
      unlike.push("the column '\{column.column_name}' takes no NULL")
    }
  }
  if !unlike.is_empty() {
    raise MigrationError::Storage(
      Unsupported(
        "the table '\{table.table_name}' has columns already for new properties of \{table.record_names.map(r => "'\{r}'").join(", ")}, and they are not what the schema declares: \{unlike.join("; ")}. Drop or rename these columns, or give the properties other names",
      ),
    )
  }
}

///|
/// The name and the kind of everything in the database that shares the space of
/// names of the tables, under `@core.table_name_key`.
async fn live_object_kinds(
  driver : &@driver.DatabaseDriver,
) -> Map[String, (String, String)] raise MigrationError {
  let sql = match driver.dialect() {
    Sqlite =>
      "SELECT name, type FROM sqlite_master WHERE type IN ('table', 'view', 'index')"
    Postgres =>
      "SELECT c.relname, CASE c.relkind WHEN 'v' THEN 'view' WHEN 'm' THEN 'view' WHEN 'S' THEN 'sequence' WHEN 'i' THEN 'index' WHEN 'I' THEN 'index' ELSE 'table' END FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE n.nspname = 'public'"
  }
  let rows = driver.query(sql, []) catch {
    err => raise MigrationError::Driver(err)
  }
  let out : Map[String, (String, String)] = Map([])
  for row in rows {
    if row.get_at(0) is Some(Text(name)) && row.get_at(1) is Some(Text(kind)) {
      let key = @core.table_name_key(name)
      // Of two names that differ in case, the table counts.
      if !(out.get(key) is Some((_, "table"))) {
        out[key] = (name, kind)
      }
    }
  }
  out
}

///|
/// Forgets that discarded runs made `tables`.
async fn forget_discarded_tables_in_tx(
  tx : &@driver.TransactionConn,
  tables : Map[String, Bool],
) -> Unit raise MigrationError {
  let d = tx.dialect()
  let log = d.quote_identifier(migration_op_log_table_name)
  let rows = tx.query(
    "SELECT \"op_key\" FROM \{log} WHERE \"migration_id\" = \{d.placeholder(1)}",
    [Text(discarded_runs_id)],
  ) catch {
    err => raise MigrationError::Driver(err)
  }
  for row in rows {
    if row.get_at(0) is Some(Text(op_key)) &&
      table_of_op_key(op_key) is Some(table) &&
      tables.contains(table) {
      let _ = tx.execute(
        "DELETE FROM \{log} WHERE \"migration_id\" = \{d.placeholder(1)} AND \"op_key\" = \{d.placeholder(2)}",
        [Text(discarded_runs_id), Text(op_key)],
      ) catch {
        err => raise MigrationError::Driver(err)
      }
    }
  }
}

///|
/// Keeps, of the log of a run that is discarded, which tables it made, and how. A
/// table an earlier one had made was dropped since.
async fn keep_tables_made_by_discarded_run_in_tx(
  tx : &@driver.TransactionConn,
  migration_id : String,
) -> Unit raise MigrationError {
  let d = tx.dialect()
  let log = d.quote_identifier(migration_op_log_table_name)
  let rows = tx.query(
    "SELECT \"op_key\", \"completed_at\" FROM \{log} WHERE \"migration_id\" = \{d.placeholder(1)}",
    [Text(migration_id)],
  ) catch {
    err => raise MigrationError::Driver(err)
  }
  let made : Array[(String, Int64)] = []
  let tables : Map[String, Bool] = Map([])
  for row in rows {
    if row.get_at(0) is Some(Text(op_key)) &&
      row.get_at(1) is Some(at) &&
      table_of_op_key(op_key) is Some(table) {
      made.push((op_key, sql_value_to_int64(at)))
      tables[table] = true
    }
  }
  forget_discarded_tables_in_tx(tx, tables)
  for operation in made {
    mark_migration_op_complete_in_tx(
      tx,
      discarded_runs_id,
      operation.0,
      operation.1,
    )
  }
}

///|
/// Forgets that discarded runs made the tables the manifest `next` now has.
async fn settle_tables_of_discarded_runs_in_tx(
  tx : &@driver.TransactionConn,
  next : MigrationManifest,
) -> Unit raise MigrationError {
  let tables : Map[String, Bool] = Map([])
  for table in next.storage.tables {
    tables[table.table_name] = true
  }
  forget_discarded_tables_in_tx(tx, tables)
}
