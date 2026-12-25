// The tables of the outbox and of the timers. They are made for the models that declare such work, by
// the package that does it; and for the others where an application would otherwise find those of
// another one, which whoever sets up a database must be able to do without that package.

///|
/// The statuses of an entry of the outbox that the framework gives to nobody any more. A dead letter is
/// not among them: it may be sent again as long as it is there.
pub let finished_outbox_statuses : ReadOnlyArray[String] = ["acked"]

///|
/// As `finished_outbox_statuses`, for the timers.
pub let finished_timer_statuses : ReadOnlyArray[String] = [
  "fired", "cancelled", "stale_fence_skipped",
]

///|
/// The kind of the timers that computations set.
pub let computation_timer_kind : String = "realtime"

///|
/// SQL that holds for the triggers of computations' timers whose key is of the older format, which does
/// not say for certain whose timer it is.
pub fn older_computation_timer_sql(d : @driver.Dialect) -> String {
  d.quote_identifier("trigger_kind") +
  " = '\{computation_timer_kind}' AND " +
  @storage.not_computation_timer_sql(d.quote_identifier("trigger_key"))
}

///|
fn int_sql_type(dialect : @driver.Dialect) -> String {
  match dialect {
    @driver.Dialect::Sqlite => "INTEGER"
    @driver.Dialect::Postgres => "BIGINT"
  }
}

///|
pub fn pk_column_ddl(dialect : @driver.Dialect) -> String {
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
/// All index identifiers are bounded via `bounded_index_name` to satisfy
/// `schema_dialect.max_identifier_length` (PostgreSQL 63-byte NAMEDATALEN).
pub fn outbox_ddl(schema_dialect : @storage.SchemaDialect) -> Array[String] {
  let d = schema_dialect.dialect
  let qtable = d.quote_identifier(@unfinished_work.outbox_table_name)
  let int_ty = int_sql_type(d)
  let text = @storage.text_column_type(d)
  let create_table = "CREATE TABLE IF NOT EXISTS " +
    qtable +
    " (" +
    pk_column_ddl(d) +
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

  let idx_topic_claim = bounded_index_name(
    schema_dialect,
    "idx_ob_tc",
    "idx_" + @unfinished_work.outbox_table_name + "_topic_status_avail_id",
  )
  let idx_status_claim = bounded_index_name(
    schema_dialect,
    "idx_ob_sc",
    "idx_" + @unfinished_work.outbox_table_name + "_status_avail_id",
  )
  let idx_lease = bounded_index_name(
    schema_dialect,
    "idx_ob_ls",
    "idx_" + @unfinished_work.outbox_table_name + "_status_lease_exp",
  )
  let idx_source = bounded_index_name(
    schema_dialect,
    "idx_ob_sr",
    "idx_" + @unfinished_work.outbox_table_name + "_source_record_id",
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
/// All index identifiers are bounded via `bounded_index_name` to satisfy
/// `schema_dialect.max_identifier_length` (PostgreSQL 63-byte NAMEDATALEN).
pub fn scheduled_trigger_ddl(
  schema_dialect : @storage.SchemaDialect,
) -> Array[String] {
  let d = schema_dialect.dialect
  let qtable = d.quote_identifier(@unfinished_work.scheduled_trigger_table_name)
  let int_ty = int_sql_type(d)
  let text = @storage.text_column_type(d)
  let create_table = "CREATE TABLE IF NOT EXISTS " +
    qtable +
    " (" +
    pk_column_ddl(d) +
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

  let idx_due = bounded_index_name(
    schema_dialect,
    "idx_st_due",
    "idx_" + @unfinished_work.scheduled_trigger_table_name + "_status_due_id",
  )
  let idx_lease = bounded_index_name(
    schema_dialect,
    "idx_st_ls",
    "idx_" + @unfinished_work.scheduled_trigger_table_name + "_status_lease_exp",
  )
  let idx_host = bounded_index_name(
    schema_dialect,
    "idx_st_hst",
    "idx_" +
    @unfinished_work.scheduled_trigger_table_name +
    "_kind_spec_host_rec",
  )

  let idx_older = bounded_index_name(
    schema_dialect,
    "idx_st_old",
    "idx_" + @unfinished_work.scheduled_trigger_table_name + "_older_timer_host",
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
fn utf8_byte_length(s : String) -> Int32 {
  let mut total : Int32 = 0
  for c in s.to_array() {
    let cp = c.to_int()
    if cp <= 0x7f {
      total = total + 1
    } else if cp <= 0x7ff {
      total = total + 2
    } else if cp <= 0xffff {
      total = total + 3
    } else {
      total = total + 4
    }
  }
  total
}

///|
fn hex_nibble(n : Int32) -> Char {
  match n {
    0 => '0'
    1 => '1'
    2 => '2'
    3 => '3'
    4 => '4'
    5 => '5'
    6 => '6'
    7 => '7'
    8 => '8'
    9 => '9'
    10 => 'a'
    11 => 'b'
    12 => 'c'
    13 => 'd'
    14 => 'e'
    _ => 'f'
  }
}

///|
fn fnv1a64_hex(input : String) -> String {
  let mut h : UInt64 = 0xcbf29ce484222325UL
  let prime : UInt64 = 0x100000001b3UL
  let feed = fn(b : Int32) -> Unit { h = (h ^ (b & 0xff).to_uint64()) * prime }
  for c in input.to_array() {
    let cp = c.to_int()
    if cp <= 0x7f {
      feed(cp)
    } else if cp <= 0x7ff {
      feed(0xc0 | (cp >> 6))
      feed(0x80 | (cp & 0x3f))
    } else if cp <= 0xffff {
      feed(0xe0 | (cp >> 12))
      feed(0x80 | ((cp >> 6) & 0x3f))
      feed(0x80 | (cp & 0x3f))
    } else {
      feed(0xf0 | (cp >> 18))
      feed(0x80 | ((cp >> 12) & 0x3f))
      feed(0x80 | ((cp >> 6) & 0x3f))
      feed(0x80 | (cp & 0x3f))
    }
  }
  let buf = StringBuilder()
  for shift = 60; shift >= 0; shift = shift - 4 {
    let nib = ((h >> shift) & 0x0fUL).to_int()
    buf.write_char(hex_nibble(nib))
  }
  buf.to_string()
}

///|
/// Builds a deterministic index identifier guaranteed to fit within `schema_dialect.max_identifier_length`
/// (preventing PostgreSQL 63-byte NAMEDATALEN truncation or collision for long task table names).
pub fn bounded_index_name(
  schema_dialect : @storage.SchemaDialect,
  short_prefix : String,
  raw_name : String,
) -> String {
  if utf8_byte_length(raw_name) <= schema_dialect.max_identifier_length {
    raw_name
  } else {
    short_prefix + "_" + fnv1a64_hex(raw_name)
  }
}

///|
/// The two tables, each with what makes it, its indexes, and the note of where its entries refer to
/// contents outside the database.
pub fn queues(
  schema_dialect : @storage.SchemaDialect,
) -> Array[@storage.FrameworkTable] {
  let table = (
    name : String,
    ddl : Array[String],
    finished : ReadOnlyArray[String],
  ) => {
    @storage.FrameworkTable::new(
      name,
      [
        ..ddl,
        ..@storage.external_blob_queue_statements(
          schema_dialect.dialect,
          name,
          @storage.queue_reference_columns(name),
          finished~,
        ),
      ],
    )
  }
  [
    table(
      @unfinished_work.outbox_table_name,
      outbox_ddl(schema_dialect),
      finished_outbox_statuses,
    ),
    table(
      @unfinished_work.scheduled_trigger_table_name,
      scheduled_trigger_ddl(schema_dialect),
      finished_timer_statuses,
    ),
  ]
}
