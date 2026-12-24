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
let add_column_op_prefix : String = "pre-ddl:add-column:"

///|
/// What a run made, without how.
fn made_table(table : String) -> String {
  create_table_op_prefix + table
}

///|
fn made_column(table : String, column : String) -> String {
  add_column_op_prefix + table + "." + column
}

///|
/// The key, in the log of a run, of the operation that makes `table` by the first
/// of `statements`. The others are what a run commits for the table beside that:
/// its indexes, and references to tables that are made later. Tables made by the
/// same statements are the same. (The constraints that wait for the rows are
/// committed with the manifest, so a run that can be discarded leaves none.)
fn create_table_op_key(table : String, statements : Array[String]) -> String {
  made_table(table) + ":" + @core.sha256_hex(statements.join("\n"))
}

///|
/// The same for a column added to a table that is there.
fn add_column_op_key(
  table : String,
  column : String,
  statements : Array[String],
) -> String {
  made_column(table, column) + ":" + @core.sha256_hex(statements.join("\n"))
}

///|
/// What an operation made, if it made a table or a column.
fn made_by_operation(op_key : String) -> String? {
  guard (
      op_key.has_prefix(create_table_op_prefix) ||
      op_key.has_prefix(add_column_op_prefix)
    ) &&
    op_key.length() > 65 else {
    None
  }
  Some(op_key[:op_key.length() - 65].to_owned())
}

///|
/// Under this instead of the id of a run, the log keeps which tables and
/// columns were made by runs that were discarded, until a migration succeeds that
/// has them.
let discarded_runs_id : String = "discarded-runs"

///|
/// The operations by which the run `migration_id` made tables and columns, by what
/// they made.
async fn made_by_run(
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
      made_by_operation(op_key) is Some(made) {
      out[made] = op_key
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
/// may be used if it was made by the very statements that would make it now, was
/// not changed since, and is empty. The same goes for a column.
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
  let has_log = catalog.tables.contains(migration_op_log_table_name)
  // One to another version has to be finished or discarded first, which is refused
  // by itself.
  let made_now = if has_log &&
    load_unfinished_migration_run(driver) is Some(run) {
    made_by_run(driver, run.id)
  } else {
    Map([])
  }
  let made_before = if has_log {
    made_by_run(driver, discarded_runs_id)
  } else {
    Map([])
  }
  let new_tables : Array[StorageTableManifest] = []
  for table in next.storage.tables {
    if recorded.get(@core.table_name_key(table.table_name)) is Some(before) &&
      before.table_name == table.table_name &&
      before.kind == table.kind {
      require_new_columns_fit(
        driver, storage, before, table, catalog, made_now, made_before,
      )
    } else {
      new_tables.push(table)
    }
  }
  if new_tables.is_empty() {
    return
  }
  let present = live_object_kinds(driver)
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
    if there == name && made_now.contains(made_table(name)) {
      continue
    }
    guard there == name &&
      made_before.get(made_table(name)) is Some(made) &&
      catalog.tables.get(name) is Some(live) else {
      raise refuse(
        "\{whose} cannot be made: the database has the \{kind} '\{there}' already, which the previous version of the schema does not have for it and this migration did not make. Rename or drop the \{kind}, or give the new one another name; to take over a table as it is, record it with create_migration_baseline",
      )
    }
    let would_make = new_table_statements(
      storage,
      previous,
      catalog,
      ignore_unsupported_index_methods~,
    )
    let unlike = columns_unlike(driver, table.columns, live)
    if unlike.is_empty() {
      match would_make.get(name) {
        Some(statements) if create_table_op_key(name, statements) == made =>
          for change in changed_since_made(driver, catalog, live, statements) {
            unlike.push("\{change} was changed since")
          }
        _ =>
          unlike.push(
            "it was made with other columns, constraints, references or indexes",
          )
      }
    }
    if !unlike.is_empty() {
      raise refuse(
        "\{whose} is in the database already, made by a migration that was discarded, and is not what this one would make: \{unlike.join("; ")}. Drop it first",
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
/// The statements that would make each new table, by its name.
fn new_table_statements(
  storage : @storage.ERStorage,
  previous : MigrationManifest,
  catalog : DatabaseCatalog,
  ignore_unsupported_index_methods~ : Bool,
) -> Map[String, Array[String]] raise MigrationError {
  let out : Map[String, Array[String]] = Map([])
  let (entities, _) = compile_new_entity_tables(
    storage,
    previous,
    catalog,
    ignore_unsupported_index_methods~,
  )
  for table in entities {
    out[table.mapping.table_name] = table.statements
  }
  for _, relation in storage.table_map(@kernel.Cap::mint()).relations {
    if relation.layout is JoinTable(table_name~, ..) {
      out[table_name] = compile_migration_join_table_sql(
        storage,
        relation,
        ignore_unsupported_index_methods~,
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
/// already and is not what the schema declares: made by a migration that was
/// discarded, or by hand.
async fn require_new_columns_fit(
  driver : &@driver.DatabaseDriver,
  storage : @storage.ERStorage,
  before : StorageTableManifest,
  table : StorageTableManifest,
  catalog : DatabaseCatalog,
  made_now : Map[String, String],
  made_before : Map[String, String],
) -> Unit raise MigrationError {
  guard catalog.tables.get(table.table_name) is Some(live) else { return }
  let there = table.columns.filter(column => {
    live.columns.contains(column.column_name) &&
    !before.columns.iter().any(c => c.column_name == column.column_name) &&
    !made_now.contains(made_column(table.table_name, column.column_name))
  })
  let unlike = columns_unlike(driver, there, live)
  for column in there {
    let name = column.column_name
    if column.nullable && live.columns.get(name) is Some({ not_null: true, .. }) {
      unlike.push("the column '\{name}' takes no NULL")
    }
    guard made_before.get(made_column(table.table_name, name)) is Some(made) else {
      continue
    }
    let column_type = match storage.dialect {
      Sqlite => column.sqlite_type
      Postgres => column.postgres_type
    }
    let added = compile_added_column(
      storage,
      table.table_name,
      name,
      column_type,
    )
    if added.op_key != made {
      unlike.push(
        "a migration that was discarded made the column '\{name}' with another type, reference or index",
      )
      continue
    }
    if column_changed_since_added(driver, live, name, added.add) {
      unlike.push(
        "the column '\{name}', which a migration that was discarded made, was changed since",
      )
      continue
    }
    let quote = name => storage.dialect.quote_identifier(name)
    let rows = driver.query(
      "SELECT 1 FROM \{quote(table.table_name)} WHERE \{quote(name)} IS NOT NULL LIMIT 1",
      [],
    ) catch {
      err => raise MigrationError::Driver(err)
    }
    if !rows.is_empty() {
      unlike.push(
        "a migration that was discarded made the column '\{name}' and left values in it",
      )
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
/// Forgets that discarded runs made what `made` has.
async fn forget_made_by_discarded_runs_in_tx(
  tx : &@driver.TransactionConn,
  made : Map[String, Bool],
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
      made_by_operation(op_key) is Some(what) &&
      made.contains(what) {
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
/// Keeps, of the log of a run that is discarded, which tables and columns it made,
/// and how. One of these that an earlier run had made was dropped since, or was
/// made in the same way.
async fn keep_made_by_discarded_run_in_tx(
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
  let operations : Array[(String, Int64)] = []
  let made : Map[String, Bool] = Map([])
  for row in rows {
    if row.get_at(0) is Some(Text(op_key)) &&
      row.get_at(1) is Some(at) &&
      made_by_operation(op_key) is Some(what) {
      operations.push((op_key, sql_value_to_int64(at)))
      made[what] = true
    }
  }
  forget_made_by_discarded_runs_in_tx(tx, made)
  for operation in operations {
    mark_migration_op_complete_in_tx(
      tx,
      discarded_runs_id,
      operation.0,
      operation.1,
    )
  }
}

///|
/// Forgets that discarded runs made the tables and columns the manifest `next` now
/// has.
async fn settle_what_discarded_runs_made_in_tx(
  tx : &@driver.TransactionConn,
  next : MigrationManifest,
) -> Unit raise MigrationError {
  let made : Map[String, Bool] = Map([])
  for table in next.storage.tables {
    made[made_table(table.table_name)] = true
    for column in table.columns {
      made[made_column(table.table_name, column.column_name)] = true
    }
  }
  forget_made_by_discarded_runs_in_tx(tx, made)
}
