///|
/// Canonical physical table name for transactional `_Outbox_` persistence.
pub let outbox_table_name : String = @unfinished_work.outbox_table_name

///|
/// Canonical physical table name for durable `_ScheduledTrigger_` persistence.
pub let scheduled_trigger_table_name : String = @unfinished_work.scheduled_trigger_table_name

///|
fn managed_int_sql_type(dialect : @driver.Dialect) -> String {
  match dialect {
    @driver.Dialect::Sqlite => "INTEGER"
    @driver.Dialect::Postgres => "BIGINT"
  }
}

///|
fn managed_pk_column_ddl(dialect : @driver.Dialect) -> String {
  match dialect {
    @driver.Dialect::Sqlite =>
      dialect.quote_identifier("id") + " INTEGER PRIMARY KEY AUTOINCREMENT"
    @driver.Dialect::Postgres =>
      dialect.quote_identifier("id") + " BIGSERIAL PRIMARY KEY"
  }
}

///|
/// Compiles idempotent `CREATE TABLE IF NOT EXISTS` and `CREATE INDEX IF NOT EXISTS`
/// DDL statements for the transactional `_Outbox_` table.
/// All index identifiers are bounded via `bounded_async_index_name` to satisfy
/// `schema_dialect.max_identifier_length` (PostgreSQL 63-byte NAMEDATALEN).
pub fn compile_outbox_ddl(
  schema_dialect : @storage.SchemaDialect,
) -> Array[String] {
  let d = schema_dialect.dialect
  let qtable = d.quote_identifier(outbox_table_name)
  let int_ty = managed_int_sql_type(d)
  let text = @storage.text_column_type(d)
  let create_table = "CREATE TABLE IF NOT EXISTS " +
    qtable +
    " (" +
    managed_pk_column_ddl(d) +
    ", " +
    d.quote_identifier("spec_name") +
    " \{text} NOT NULL, " +
    d.quote_identifier("topic") +
    " \{text} NOT NULL, " +
    d.quote_identifier("source_record") +
    " \{text} NOT NULL, " +
    d.quote_identifier("record_id") +
    " \{text} NOT NULL, " +
    d.quote_identifier("mutation_kind") +
    " \{text} NOT NULL, " +
    d.quote_identifier("interaction_name") +
    " \{text}, " +
    d.quote_identifier("payload_json") +
    " \{text} NOT NULL, " +
    d.quote_identifier("old_record_json") +
    " \{text}, " +
    d.quote_identifier("subject_refs_json") +
    " \{text} NOT NULL, " +
    d.quote_identifier("status") +
    " \{text} NOT NULL, " +
    d.quote_identifier("attempts") +
    " " +
    int_ty +
    " NOT NULL DEFAULT 0, " +
    d.quote_identifier("max_retries") +
    " " +
    int_ty +
    " NOT NULL DEFAULT 5, " +
    d.quote_identifier("retry_backoff_ms") +
    " " +
    int_ty +
    " NOT NULL DEFAULT 1000, " +
    d.quote_identifier("lease_timeout_ms") +
    " " +
    int_ty +
    " NOT NULL DEFAULT 30000, " +
    d.quote_identifier("available_at_ms") +
    " " +
    int_ty +
    " NOT NULL, " +
    d.quote_identifier("lease_owner") +
    " \{text}, " +
    d.quote_identifier("lease_expires_at_ms") +
    " " +
    int_ty +
    ", " +
    d.quote_identifier("last_error") +
    " \{text}, " +
    d.quote_identifier("created_at_ms") +
    " " +
    int_ty +
    " NOT NULL, " +
    d.quote_identifier("updated_at_ms") +
    " " +
    int_ty +
    " NOT NULL, " +
    d.quote_identifier("acked_at_ms") +
    " " +
    int_ty +
    ")"

  let idx_topic_claim = bounded_async_index_name(
    schema_dialect,
    "idx_ob_tc",
    "idx_" + outbox_table_name + "_topic_status_avail_id",
  )
  let idx_status_claim = bounded_async_index_name(
    schema_dialect,
    "idx_ob_sc",
    "idx_" + outbox_table_name + "_status_avail_id",
  )
  let idx_lease = bounded_async_index_name(
    schema_dialect,
    "idx_ob_ls",
    "idx_" + outbox_table_name + "_status_lease_exp",
  )
  let idx_source = bounded_async_index_name(
    schema_dialect,
    "idx_ob_sr",
    "idx_" + outbox_table_name + "_source_record_id",
  )

  let create_idx_topic_claim = "CREATE INDEX IF NOT EXISTS " +
    d.quote_identifier(idx_topic_claim) +
    " ON " +
    qtable +
    " (" +
    d.quote_identifier("topic") +
    ", " +
    d.quote_identifier("status") +
    ", " +
    d.quote_identifier("available_at_ms") +
    ", " +
    d.quote_identifier("id") +
    ")"
  let create_idx_status_claim = "CREATE INDEX IF NOT EXISTS " +
    d.quote_identifier(idx_status_claim) +
    " ON " +
    qtable +
    " (" +
    d.quote_identifier("status") +
    ", " +
    d.quote_identifier("available_at_ms") +
    ", " +
    d.quote_identifier("id") +
    ")"
  let create_idx_lease = "CREATE INDEX IF NOT EXISTS " +
    d.quote_identifier(idx_lease) +
    " ON " +
    qtable +
    " (" +
    d.quote_identifier("status") +
    ", " +
    d.quote_identifier("lease_expires_at_ms") +
    ")"
  let create_idx_source = "CREATE INDEX IF NOT EXISTS " +
    d.quote_identifier(idx_source) +
    " ON " +
    qtable +
    " (" +
    d.quote_identifier("source_record") +
    ", " +
    d.quote_identifier("record_id") +
    ")"

  [
    create_table, create_idx_topic_claim, create_idx_status_claim, create_idx_lease,
    create_idx_source,
  ]
}

///|
/// Compiles idempotent `CREATE TABLE IF NOT EXISTS` and `CREATE INDEX IF NOT EXISTS`
/// DDL statements for the durable `_ScheduledTrigger_` queue table.
/// All index identifiers are bounded via `bounded_async_index_name` to satisfy
/// `schema_dialect.max_identifier_length` (PostgreSQL 63-byte NAMEDATALEN).
pub fn compile_scheduled_trigger_ddl(
  schema_dialect : @storage.SchemaDialect,
) -> Array[String] {
  let d = schema_dialect.dialect
  let qtable = d.quote_identifier(scheduled_trigger_table_name)
  let int_ty = managed_int_sql_type(d)
  let text = @storage.text_column_type(d)
  let create_table = "CREATE TABLE IF NOT EXISTS " +
    qtable +
    " (" +
    managed_pk_column_ddl(d) +
    ", " +
    d.quote_identifier("trigger_key") +
    " \{text} NOT NULL UNIQUE, " +
    d.quote_identifier("trigger_kind") +
    " \{text} NOT NULL, " +
    d.quote_identifier("spec_name") +
    " \{text} NOT NULL, " +
    d.quote_identifier("host_entity") +
    " \{text} NOT NULL, " +
    d.quote_identifier("record_id") +
    " \{text} NOT NULL, " +
    d.quote_identifier("generation_fence") +
    " " +
    int_ty +
    " NOT NULL DEFAULT 0, " +
    d.quote_identifier("due_at_ms") +
    " " +
    int_ty +
    " NOT NULL, " +
    d.quote_identifier("payload_json") +
    " \{text} NOT NULL, " +
    d.quote_identifier("status") +
    " \{text} NOT NULL, " +
    d.quote_identifier("attempts") +
    " " +
    int_ty +
    " NOT NULL DEFAULT 0, " +
    d.quote_identifier("lease_owner") +
    " \{text}, " +
    d.quote_identifier("lease_expires_at_ms") +
    " " +
    int_ty +
    ", " +
    d.quote_identifier("last_error") +
    " \{text}, " +
    d.quote_identifier("dispatch_progress_json") +
    " \{text}, " +
    d.quote_identifier("created_at_ms") +
    " " +
    int_ty +
    " NOT NULL, " +
    d.quote_identifier("updated_at_ms") +
    " " +
    int_ty +
    " NOT NULL, " +
    d.quote_identifier("fired_at_ms") +
    " " +
    int_ty +
    ")"

  let idx_due = bounded_async_index_name(
    schema_dialect,
    "idx_st_due",
    "idx_" + scheduled_trigger_table_name + "_status_due_id",
  )
  let idx_lease = bounded_async_index_name(
    schema_dialect,
    "idx_st_ls",
    "idx_" + scheduled_trigger_table_name + "_status_lease_exp",
  )
  let idx_host = bounded_async_index_name(
    schema_dialect,
    "idx_st_hst",
    "idx_" + scheduled_trigger_table_name + "_kind_spec_host_rec",
  )

  let idx_older = bounded_async_index_name(
    schema_dialect,
    "idx_st_old",
    "idx_" + scheduled_trigger_table_name + "_older_timer_host",
  )

  let create_idx_due = "CREATE INDEX IF NOT EXISTS " +
    d.quote_identifier(idx_due) +
    " ON " +
    qtable +
    " (" +
    d.quote_identifier("status") +
    ", " +
    d.quote_identifier("due_at_ms") +
    ", " +
    d.quote_identifier("id") +
    ")"
  let create_idx_lease = "CREATE INDEX IF NOT EXISTS " +
    d.quote_identifier(idx_lease) +
    " ON " +
    qtable +
    " (" +
    d.quote_identifier("status") +
    ", " +
    d.quote_identifier("lease_expires_at_ms") +
    ")"
  // Every timer a computation sets or cancels asks for older ones on the same
  // row; an upgraded database has none.
  let create_idx_older = "CREATE INDEX IF NOT EXISTS " +
    d.quote_identifier(idx_older) +
    " ON " +
    qtable +
    " (" +
    d.quote_identifier("host_entity") +
    ", " +
    d.quote_identifier("record_id") +
    ") WHERE " +
    older_computation_timer_sql(d)
  let create_idx_host = "CREATE INDEX IF NOT EXISTS " +
    d.quote_identifier(idx_host) +
    " ON " +
    qtable +
    " (" +
    d.quote_identifier("trigger_kind") +
    ", " +
    d.quote_identifier("spec_name") +
    ", " +
    d.quote_identifier("host_entity") +
    ", " +
    d.quote_identifier("record_id") +
    ", " +
    d.quote_identifier("status") +
    ")"

  [
    create_table, create_idx_due, create_idx_lease, create_idx_host, create_idx_older,
  ]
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
