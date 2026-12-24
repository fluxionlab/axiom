///|
/// Resolves the physical SQL task table name for an asynchronous computation.
/// Uses `config.task_record_name` when non-empty; otherwise generates a deterministic
/// scope-qualified `_AsyncTask_*` table name.
///
/// The name is a function of the target's identity (`source_key`) and the
/// config: for `Properties` it is built from the canonical column list
/// (`@core.canonical_target_properties`, the list `source_key` is built from),
/// so the engine's definition, the schema's binding and the migration manifest
/// name one table for one target however each of them lists the columns.
pub fn resolve_task_table_name(
  target : @runtime.ComputationTarget,
  config : @core.AsyncConfig,
) -> String {
  if config.task_record_name.length() > 0 {
    return config.task_record_name
  }
  match target {
    @runtime.ComputationTarget::Property(entity~, property~) =>
      "_AsyncTask_" + entity + "_" + property
    @runtime.ComputationTarget::Properties(record~, properties~) =>
      "_AsyncTask_" +
      record +
      "_" +
      @core.canonical_target_properties(properties).join("_")
    @runtime.ComputationTarget::Global(name) => "_AsyncTask_" + name
    @runtime.ComputationTarget::Entity(name) => "_AsyncTask_entity_" + name
    @runtime.ComputationTarget::Relation(name) => "_AsyncTask_relation_" + name
  }
}

///|
/// Physical names of the framework tables that live in the same database as the
/// asynchronous task tables, and the PostgreSQL id sequence (sequences share the
/// table namespace there). Found with
/// `git grep -nE 'CREATE (TABLE|VIEW|SEQUENCE)' -- 'src/*.mbt'`. The four
/// migration tables are named by value because the migration package depends on
/// this one; a white-box test in the migration package checks them against that
/// package's constants.
let framework_table_names : Array[String] = [
  @storage.postgres_id_sequence_name, @core.interaction_event_entity_name, @storage.real_dictionary_table_name,
  @storage.dispatch_idempotency_table_name, outbox_table_name, scheduled_trigger_table_name,
  "_MigrationLock_", "_MigrationManifest_", "_MigrationOpLog_", "_MigrationRunState_",
]

///|
/// The key under which two table names are compared: names with the same key
/// may be one table in a database, names with different keys never are. The
/// engine and the migration engine quote every identifier and never qualify it
/// with a database or schema name, so a quoted name is resolved by two rules
/// only: PostgreSQL truncates an identifier to 63 bytes, at a character
/// boundary, and keeps its case; SQLite keeps its length and ignores ASCII
/// case in table names. The key applies both: the longest prefix of whole
/// characters within 63 UTF-8 bytes, in ASCII lower case. Names that are one
/// table on either database therefore have one key; two names that differ only
/// in case (one table on SQLite only) or only past byte 63 (one table on
/// PostgreSQL only) are treated as one table on both, which refuses more than
/// either database needs and never less.
///
/// This is the only place the comparison is defined: the engine's admission
/// (`task_table_collision`, `admission_refusal`), its check that a task table is
/// not already claimed, and the migration engine's checks all compare these
/// keys.
pub fn table_name_key(name : String) -> String {
  let buf = StringBuilder()
  let mut bytes : Int32 = 0
  for c in name {
    let cp = c.to_int()
    let width : Int32 = if cp <= 0x7f {
      1
    } else if cp <= 0x7ff {
      2
    } else if cp <= 0xffff {
      3
    } else {
      4
    }
    if bytes + width > 63 {
      break
    }
    bytes = bytes + width
    if c >= 'A' && c <= 'Z' {
      buf.write_char((cp + 32).unsafe_to_char())
    } else {
      buf.write_char(c)
    }
  }
  buf.to_string()
}

///|
/// Describes the table whose physical name `task_table` would also be: the table
/// of an entity, the join table of a relation (both from `table_map`), a
/// framework table, or a transient table of a migration; `None` when it is none
/// of them. Names are compared by `table_name_key`. The engine and the
/// migration engine refuse an asynchronous task table for which this is `Some`,
/// before any DDL.
pub fn task_table_collision(
  table_map : @storage.EntityToTableMap,
  task_table : String,
) -> String? {
  collision_with_tables(other_table_names(table_map), task_table)
}

///|
/// The tables of `table_map`'s database that are not asynchronous task tables:
/// entity tables, relation join tables and the framework tables, keyed by
/// `table_name_key` of the physical name and described for an error message.
/// When two of them share a key the first one (in that order) describes it.
fn other_table_names(
  table_map : @storage.EntityToTableMap,
) -> Map[String, String] {
  let names : Map[String, String] = Map([])
  fn add(physical : String, description : String) {
    let key = table_name_key(physical)
    if !names.contains(key) {
      names.set(key, description)
    }
  }

  for name, mapping in table_map.entities {
    add(mapping.table_name, "the table of entity '" + name + "'")
  }
  for name, mapping in table_map.relations {
    match mapping.layout {
      @storage.RelationLayout::JoinTable(table_name~, ..) =>
        add(table_name, "the join table of relation '" + name + "'")
      _ => ()
    }
  }
  for name in framework_table_names {
    add(name, "the framework table '" + name + "'")
  }
  names
}

///|
/// `task_table_collision` over the tables `names` (as `other_table_names` keys
/// and describes them).
fn collision_with_tables(
  names : Map[String, String],
  task_table : String,
) -> String? {
  let key = table_name_key(task_table)
  match names.get(key) {
    Some(description) => return Some(description)
    None => ()
  }
  if key.has_prefix(table_name_key(migration_shadow_table_prefix)) {
    return Some(
      "a transient table of a migration's SQLite rebuild ('" +
      migration_shadow_table_prefix +
      "<table>')",
    )
  }
  None
}

///|
/// The names under which an event tells of something other than a task: the
/// records of `schema` (every entity and relation, views and merged ones among
/// them, and the base of a merged one that `table_map` adds), its dictionaries,
/// whose dependents are found under the same names, and the tick of the clock.
/// Each is described for an error message.
fn other_event_names(
  schema : @core.Schema,
  table_map : @storage.EntityToTableMap,
) -> Map[String, String] {
  let names : Map[String, String] = Map([])
  for d in schema.dictionaries {
    names.set(d.name, "dictionary '" + d.name + "'")
  }
  for name, _ in table_map.relations {
    names.set(name, "relation '" + name + "'")
  }
  for r in schema.relations {
    names.set(r.name, "relation '" + r.name + "'")
  }
  for name, _ in table_map.entities {
    names.set(name, "entity '" + name + "'")
  }
  for e in schema.entities {
    names.set(e.name, "entity '" + e.name + "'")
  }
  names.set(@runtime.clock_tick_event_record_name, "the tick of the clock")
  names
}

///|
/// Describes what of `schema` has the name `task_table` in events
/// (`other_event_names`); `None` when nothing has. A cleanup tells of the tasks
/// it deletes by events under the name of their table, so what reads the other
/// would take them for its own. Events are told apart by the whole name and its
/// case, unlike tables (`table_name_key`). The engine refuses such a name
/// wherever it refuses the name of another table, and the migration engine
/// refuses to make such a table.
pub fn task_table_event_name_collision(
  _cap : @kernel.Cap,
  schema : @core.Schema,
  task_table : String,
) -> String? {
  other_event_names(schema, @storage.EntityToTableMap::from_schema(schema)).get(
    task_table,
  )
}

///|
/// Prefix of the transient tables of the migration engine's SQLite column
/// rebuild, which drops such a table if it exists. Named by value for the same
/// reason as the migration tables above.
let migration_shadow_table_prefix : String = "__axiom_shadow_"

///|
fn async_utf8_byte_length(s : String) -> Int32 {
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
fn async_hex_nibble(n : Int32) -> Char {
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
fn async_fnv1a64_hex(input : String) -> String {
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
    buf.write_char(async_hex_nibble(nib))
  }
  buf.to_string()
}

///|
/// Builds a deterministic index identifier guaranteed to fit within `schema_dialect.max_identifier_length`
/// (preventing PostgreSQL 63-byte NAMEDATALEN truncation or collision for long task table names).
pub fn bounded_async_index_name(
  schema_dialect : @storage.SchemaDialect,
  short_prefix : String,
  raw_name : String,
) -> String {
  if async_utf8_byte_length(raw_name) <= schema_dialect.max_identifier_length {
    raw_name
  } else {
    short_prefix + "_" + async_fnv1a64_hex(raw_name)
  }
}

///|
fn scope_context_column_name(target : @runtime.ComputationTarget) -> String {
  match target {
    @runtime.ComputationTarget::Property(..)
    | @runtime.ComputationTarget::Properties(..) => "host_record_id"
    @runtime.ComputationTarget::Global(_) => "global_key"
    @runtime.ComputationTarget::Entity(_) => "entity_name"
    @runtime.ComputationTarget::Relation(_) => "relation_name"
  }
}

///|
fn scope_context_column_ddl(
  d : @driver.Dialect,
  target : @runtime.ComputationTarget,
) -> String {
  let col = d.quote_identifier(scope_context_column_name(target))
  match target {
    @runtime.ComputationTarget::Property(..)
    | @runtime.ComputationTarget::Properties(..) => col + " TEXT"
    @runtime.ComputationTarget::Global(_)
    | @runtime.ComputationTarget::Entity(_)
    | @runtime.ComputationTarget::Relation(_) => col + " TEXT NOT NULL"
  }
}

///|
/// Creates the dedicated SQL task table and indexes for an asynchronous computation
/// with strictly monotonic numeric primary keys (`INTEGER PRIMARY KEY AUTOINCREMENT` on SQLite,
/// `BIGSERIAL PRIMARY KEY` on PostgreSQL).
async fn setup_async_task_table(
  schema_dialect : @storage.SchemaDialect,
  driver : &@driver.DatabaseDriver,
  target : @runtime.ComputationTarget,
  task_table_name : String,
) -> Unit raise @runtime.RuntimeError {
  schema_dialect.validate_identifier_length("async task table", task_table_name) catch {
    err => raise @runtime.RuntimeError::Storage(err)
  }
  let d = driver.dialect()
  let qtable = d.quote_identifier(task_table_name)
  let id_col_ddl = match d {
    @driver.Dialect::Sqlite =>
      d.quote_identifier("id") + " INTEGER PRIMARY KEY AUTOINCREMENT"
    @driver.Dialect::Postgres =>
      d.quote_identifier("id") + " BIGSERIAL PRIMARY KEY"
  }
  let create_sql = "CREATE TABLE IF NOT EXISTS " +
    qtable +
    " (" +
    id_col_ddl +
    ", " +
    d.quote_identifier("status") +
    " TEXT NOT NULL, " +
    d.quote_identifier("args") +
    " TEXT NOT NULL, " +
    d.quote_identifier("result") +
    " TEXT, " +
    d.quote_identifier("freshness_key") +
    " TEXT NOT NULL, " +
    scope_context_column_ddl(d, target) +
    ")"
  let _ = driver.execute(create_sql, []) catch {
    err => raise @runtime.RuntimeError::Driver(err)
  }

  let freshness_idx = bounded_async_index_name(
    schema_dialect,
    "idx_atf",
    "idx_" + task_table_name + "_freshness_id",
  )
  schema_dialect.validate_identifier_length("async task index", freshness_idx) catch {
    err => raise @runtime.RuntimeError::Storage(err)
  }
  let freshness_idx_sql = "CREATE INDEX IF NOT EXISTS " +
    d.quote_identifier(freshness_idx) +
    " ON " +
    qtable +
    " (" +
    d.quote_identifier("freshness_key") +
    ", " +
    d.quote_identifier("id") +
    " DESC)"
  let _ = driver.execute(freshness_idx_sql, []) catch {
    err => raise @runtime.RuntimeError::Driver(err)
  }

  let status_idx = bounded_async_index_name(
    schema_dialect,
    "idx_ats",
    "idx_" + task_table_name + "_status_fk",
  )
  schema_dialect.validate_identifier_length("async task index", status_idx) catch {
    err => raise @runtime.RuntimeError::Storage(err)
  }
  let status_idx_sql = "CREATE INDEX IF NOT EXISTS " +
    d.quote_identifier(status_idx) +
    " ON " +
    qtable +
    " (" +
    d.quote_identifier("status") +
    ", " +
    d.quote_identifier("freshness_key") +
    ")"
  let _ = driver.execute(status_idx_sql, []) catch {
    err => raise @runtime.RuntimeError::Driver(err)
  }

  match target {
    @runtime.ComputationTarget::Property(..)
    | @runtime.ComputationTarget::Properties(..) => {
      let host_idx = bounded_async_index_name(
        schema_dialect,
        "idx_ath",
        "idx_" + task_table_name + "_host_status",
      )
      schema_dialect.validate_identifier_length("async task index", host_idx) catch {
        err => raise @runtime.RuntimeError::Storage(err)
      }
      let host_idx_sql = "CREATE INDEX IF NOT EXISTS " +
        d.quote_identifier(host_idx) +
        " ON " +
        qtable +
        " (" +
        d.quote_identifier("host_record_id") +
        ", " +
        d.quote_identifier("status") +
        ")"
      let _ = driver.execute(host_idx_sql, []) catch {
        err => raise @runtime.RuntimeError::Driver(err)
      }
    }
    _ => ()
  }
}

///|
fn json_value_as_freshness_key(v : Json) -> String? {
  match v {
    String(s) => Some(s)
    Number(n, ..) => {
      let i = n.to_int64()
      if i.to_double() == n {
        Some(i.to_string())
      } else {
        Some(n.to_string())
      }
    }
    True => Some("true")
    False => Some("false")
    Null | Array(_) | Object(_) => None
  }
}

///|
/// Resolves the `freshness_key` for an async task:
/// 1. Explicit `freshness_key` argument on `AsyncComputeOutcome::Async`;
/// 2. `args["freshnessKey"]` property when `args` is a JSON object;
/// 3. `AsyncConfig.freshness_strategy` (`CustomKey`, `ByComputationGlobal`, `ByRecordAndComputation`).
///
/// The `ByComputationGlobal` key names the target; for `Properties` it is
/// built from the canonical column list (`@core.canonical_target_properties`),
/// as the task table name is, so one target has one key however its columns
/// are listed.
fn resolve_freshness_key(
  target : @runtime.ComputationTarget,
  config : @core.AsyncConfig,
  host_id : String?,
  args : Json,
  explicit_freshness_key : String?,
) -> String {
  match explicit_freshness_key {
    Some(k) => return k
    None => ()
  }
  match args {
    Object(map) =>
      match map.get("freshnessKey") {
        Some(v) =>
          match json_value_as_freshness_key(v) {
            Some(k) => return k
            None => ()
          }
        None => ()
      }
    _ => ()
  }
  let target_global_key = match target {
    @runtime.ComputationTarget::Property(entity~, property~) =>
      entity + "." + property
    @runtime.ComputationTarget::Properties(record~, properties~) =>
      record +
      ".[" +
      @core.canonical_target_properties(properties).join(",") +
      "]"
    @runtime.ComputationTarget::Global(name) => name
    @runtime.ComputationTarget::Entity(name) => name
    @runtime.ComputationTarget::Relation(name) => name
  }
  match config.freshness_strategy {
    @core.AsyncFreshnessStrategy::CustomKey(k) if k.length() > 0 => k
    @core.AsyncFreshnessStrategy::ByComputationGlobal => target_global_key
    @core.AsyncFreshnessStrategy::CustomKey(_)
    | @core.AsyncFreshnessStrategy::ByRecordAndComputation =>
      match target {
        @runtime.ComputationTarget::Property(..)
        | @runtime.ComputationTarget::Properties(..) =>
          host_id.unwrap_or("default")
        @runtime.ComputationTarget::Global(name) => name
        @runtime.ComputationTarget::Entity(name) => name
        @runtime.ComputationTarget::Relation(name) => name
      }
  }
}

///|
fn encode_async_schedule_envelope(args : Json, freshness_key : String) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("args", args)
  obj.set("freshnessKey", Json::string(freshness_key))
  Json::object(obj)
}

///|
fn decode_async_schedule_envelope(
  payload : Json,
  target : @runtime.ComputationTarget,
  config : @core.AsyncConfig,
  host_id : String?,
) -> (Json, String) {
  match payload {
    Object(map) =>
      match (map.get("args"), map.get("freshnessKey")) {
        (Some(args), Some(String(fk))) => (args, fk)
        _ => {
          let fk = resolve_freshness_key(target, config, host_id, payload, None)
          (payload, fk)
        }
      }
    _ => {
      let fk = resolve_freshness_key(target, config, host_id, payload, None)
      (payload, fk)
    }
  }
}

///|
fn parse_json_or_string(raw : String) -> Json {
  @text.parse_json(raw) catch {
    _ => Json::string(raw)
  }
}

///|
fn decode_async_task_row(
  target : @runtime.ComputationTarget,
  row : @driver.SqlRow,
) -> AsyncTaskRecord raise @storage.StorageError {
  let id = match row.get("id") {
    Some(@driver.SqlValue::Int(i)) => i
    _ =>
      raise @storage.StorageError::InvalidRecord(
        "async task row missing integer id",
      )
  }
  let status = match row.get("status") {
    Some(@driver.SqlValue::Text(s)) =>
      match AsyncTaskStatus::from_db_string(s) {
        Some(st) => st
        None =>
          raise @storage.StorageError::InvalidRecord(
            "async task row has unknown status '" + s + "'",
          )
      }
    _ =>
      raise @storage.StorageError::InvalidRecord(
        "async task row missing text status",
      )
  }
  let args = match row.get("args") {
    Some(@driver.SqlValue::Text(s)) => parse_json_or_string(s)
    Some(@driver.SqlValue::Null) | None => Json::null()
    _ => Json::null()
  }
  let result : Json? = match row.get("result") {
    None | Some(@driver.SqlValue::Null) => None
    Some(@driver.SqlValue::Text(s)) => Some(parse_json_or_string(s))
    _ => None
  }
  let freshness_key = match row.get("freshness_key") {
    Some(@driver.SqlValue::Text(s)) => s
    _ =>
      raise @storage.StorageError::InvalidRecord(
        "async task row missing text freshness_key",
      )
  }
  let mut host_record_id : String? = None
  let mut global_key : String? = None
  let mut entity_name : String? = None
  let mut relation_name : String? = None
  match target {
    @runtime.ComputationTarget::Property(..)
    | @runtime.ComputationTarget::Properties(..) =>
      match row.get("host_record_id") {
        Some(@driver.SqlValue::Text(s)) => host_record_id = Some(s)
        _ => ()
      }
    @runtime.ComputationTarget::Global(_) =>
      match row.get("global_key") {
        Some(@driver.SqlValue::Text(s)) => global_key = Some(s)
        _ => ()
      }
    @runtime.ComputationTarget::Entity(_) =>
      match row.get("entity_name") {
        Some(@driver.SqlValue::Text(s)) => entity_name = Some(s)
        _ => ()
      }
    @runtime.ComputationTarget::Relation(_) =>
      match row.get("relation_name") {
        Some(@driver.SqlValue::Text(s)) => relation_name = Some(s)
        _ => ()
      }
  }
  {
    id,
    status,
    args,
    result,
    freshness_key,
    host_record_id,
    global_key,
    entity_name,
    relation_name,
  }
}
