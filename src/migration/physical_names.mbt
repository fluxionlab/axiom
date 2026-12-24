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
/// The key of the operation that makes `table`, in the log of a run.
fn create_table_op_key(table : String) -> String {
  "pre-ddl:create-table:" + table
}

///|
fn create_join_table_op_key(table : String) -> String {
  "pre-ddl:create-join-table:" + table
}

///|
/// Under this instead of the id of a run, the log keeps which tables were made
/// by runs that were discarded, until a migration succeeds that has them.
let discarded_runs_id : String = "discarded-runs"

///|
/// Refuses a migration that would take a table for a new record's that is in the
/// database already and is somebody else's: `CREATE TABLE IF NOT EXISTS` leaves
/// it as it is, and the record's rows would go among the rows in it. A table is
/// the record's own when the previous manifest has it for that record, or when an
/// unfinished migration, or one that was discarded, made it.
async fn require_new_tables_are_not_taken(
  driver : &@driver.DatabaseDriver,
  previous : MigrationManifest,
  next : MigrationManifest,
  catalog : DatabaseCatalog,
) -> Unit raise MigrationError {
  let recorded : Map[String, StorageTableManifest] = Map([])
  for table in previous.storage.tables {
    recorded[@core.table_name_key(table.table_name)] = table
  }
  let new_tables = next.storage.tables.filter(table => {
    !(recorded.get(@core.table_name_key(table.table_name)) is Some(before) &&
    before.table_name == table.table_name &&
    before.kind == table.kind)
  })
  if new_tables.is_empty() {
    return
  }
  let present = live_object_kinds(driver)
  let unfinished = load_unfinished_migration_run(driver)
  let has_log = catalog.tables.contains(migration_op_log_table_name)
  for table in new_tables {
    let name = table.table_name
    let whose = "the table '\{name}' of the new \{if table.kind == "entity" { "entity" } else { "relation" }} \{table.record_names.map(r => "'\{r}'").join(", ")}"
    let key = @core.table_name_key(name)
    if recorded.get(key) is Some(before) {
      raise MigrationError::Storage(
        Unsupported(
          "\{whose} would be the table '\{before.table_name}', which the previous version of the schema has for \{before.record_names.map(r => "'\{r}'").join(", ")} (names are compared without case, and by their first 63 bytes). Give the new one another name",
        ),
      )
    }
    guard present.get(key) is Some((there, kind)) else { continue }
    let op_key = if table.kind == "entity" {
      create_table_op_key(name)
    } else {
      create_join_table_op_key(name)
    }
    let made_by = async fn(run : String) -> Bool raise MigrationError {
      has_log && there == name && is_migration_op_complete(driver, run, op_key)
    }
    // One to another version has to be finished or discarded first, which is
    // refused by itself.
    if unfinished is Some(run) && made_by(run.id) {
      continue
    }
    if !made_by(discarded_runs_id) {
      raise MigrationError::Storage(
        Unsupported(
          "\{whose} cannot be made: the database has the \{kind} '\{there}' already, which the previous version of the schema does not have for it and this migration did not make. Rename or drop the \{kind}, or give the new one another name; to take over a table as it is, record it with create_migration_baseline",
        ),
      )
    }
    // Made by a migration to another version, which was discarded.
    if catalog.tables.get(name) is Some(live) {
      let missing = table.columns
        .filter(column => !live.columns.contains(column.column_name))
        .map(column => "'\{column.column_name}'")
      if !missing.is_empty() {
        raise MigrationError::Storage(
          Unsupported(
            "\{whose} is in the database without the columns \{missing.join(", ")}: a migration that was discarded made it for another version of the schema. Drop it first",
          ),
        )
      }
    }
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
/// Keeps, of the log of a run that is discarded, which tables it made.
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
  for row in rows {
    if row.get_at(0) is Some(Text(op_key)) &&
      (
        op_key.has_prefix(create_table_op_key("")) ||
        op_key.has_prefix(create_join_table_op_key(""))
      ) &&
      row.get_at(1) is Some(at) {
      mark_migration_op_complete_in_tx(
        tx,
        discarded_runs_id,
        op_key,
        sql_value_to_int64(at),
      )
    }
  }
}

///|
/// Forgets that discarded runs made the tables the manifest `next` now has.
async fn settle_tables_of_discarded_runs_in_tx(
  tx : &@driver.TransactionConn,
  next : MigrationManifest,
) -> Unit raise MigrationError {
  let d = tx.dialect()
  let log = d.quote_identifier(migration_op_log_table_name)
  for table in next.storage.tables {
    let name = table.table_name
    let _ = tx.execute(
      "DELETE FROM \{log} WHERE \"migration_id\" = \{d.placeholder(1)} AND \"op_key\" IN (\{d.placeholder(2)}, \{d.placeholder(3)})",
      [
        Text(discarded_runs_id),
        Text(create_table_op_key(name)),
        Text(create_join_table_op_key(name)),
      ],
    ) catch {
      err => raise MigrationError::Driver(err)
    }
  }
}
