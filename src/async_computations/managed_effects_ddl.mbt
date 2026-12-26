///|
/// Canonical physical table name for transactional `_Outbox_` persistence.
pub let outbox_table_name : String = @unfinished_work.outbox_table_name

///|
/// Canonical physical table name for durable `_ScheduledTrigger_` persistence.
pub let scheduled_trigger_table_name : String = @unfinished_work.scheduled_trigger_table_name

///|
/// Compiles idempotent `CREATE TABLE IF NOT EXISTS` and `CREATE INDEX IF NOT EXISTS`
/// DDL statements for the transactional `_Outbox_` table.
/// All index identifiers are bounded via `bounded_async_index_name` to satisfy
/// `schema_dialect.max_identifier_length` (PostgreSQL 63-byte NAMEDATALEN).
pub fn compile_outbox_ddl(
  schema_dialect : @storage.SchemaDialect,
) -> Array[String] {
  @own_tables.outbox_ddl(schema_dialect)
}

///|
/// Compiles idempotent `CREATE TABLE IF NOT EXISTS` and `CREATE INDEX IF NOT EXISTS`
/// DDL statements for the durable `_ScheduledTrigger_` queue table.
/// All index identifiers are bounded via `bounded_async_index_name` to satisfy
/// `schema_dialect.max_identifier_length` (PostgreSQL 63-byte NAMEDATALEN).
pub fn compile_scheduled_trigger_ddl(
  schema_dialect : @storage.SchemaDialect,
) -> Array[String] {
  @own_tables.scheduled_trigger_ddl(schema_dialect)
}

///|
async fn execute_managed_ddl(
  driver : &@driver.DatabaseDriver,
  stmts : Array[String],
) -> Unit raise @runtime.RuntimeError {
  for sql in stmts {
    let _ = driver.execute(sql, []) catch {
      err => raise @runtime.RuntimeError::Driver(err)
    }
  }
}

///|
async fn setup_outbox_table(
  schema_dialect : @storage.SchemaDialect,
  driver : &@driver.DatabaseDriver,
) -> Unit raise @runtime.RuntimeError {
  execute_managed_ddl(driver, outbox_setup_statements(schema_dialect))
}

///|
async fn setup_scheduled_trigger_table(
  schema_dialect : @storage.SchemaDialect,
  driver : &@driver.DatabaseDriver,
) -> Unit raise @runtime.RuntimeError {
  execute_managed_ddl(
    driver,
    scheduled_trigger_setup_statements(schema_dialect),
  )
}
