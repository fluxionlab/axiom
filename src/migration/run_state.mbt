///|
/// Dedicated system table tracking phased migration execution runs.
let migration_run_state_table_name : String = "_MigrationRunState_"

///|
/// Dedicated system table recording idempotent completed DDL/manifest operations per run.
let migration_op_log_table_name : String = "_MigrationOpLog_"

///|
/// Strictly monotonic execution phase of an online schema migration run.
#derive(Eq, Debug)
pub(all) enum MigrationPhase {
  Pending
  SchemaApplied
  ComputationApplied
  ConstraintsApplied
  ManifestWritten
  Succeeded
  Failed
}

///|
pub fn MigrationPhase::as_str(self : MigrationPhase) -> String {
  match self {
    MigrationPhase::Pending => "pending"
    MigrationPhase::SchemaApplied => "schema-applied"
    MigrationPhase::ComputationApplied => "computation-applied"
    MigrationPhase::ConstraintsApplied => "constraints-applied"
    MigrationPhase::ManifestWritten => "manifest-written"
    MigrationPhase::Succeeded => "succeeded"
    MigrationPhase::Failed => "failed"
  }
}

///|
pub fn MigrationPhase::from_str(s : String) -> MigrationPhase? {
  match s {
    "pending" => Some(MigrationPhase::Pending)
    "schema-applied" => Some(MigrationPhase::SchemaApplied)
    "computation-applied" => Some(MigrationPhase::ComputationApplied)
    "constraints-applied" => Some(MigrationPhase::ConstraintsApplied)
    "manifest-written" => Some(MigrationPhase::ManifestWritten)
    "succeeded" => Some(MigrationPhase::Succeeded)
    "failed" => Some(MigrationPhase::Failed)
    _ => None
  }
}

///|
pub fn MigrationPhase::order_rank(self : MigrationPhase) -> Int32 {
  match self {
    MigrationPhase::Pending => 0
    MigrationPhase::SchemaApplied => 1
    MigrationPhase::ComputationApplied => 2
    MigrationPhase::ConstraintsApplied => 3
    MigrationPhase::ManifestWritten => 4
    MigrationPhase::Succeeded => 5
    MigrationPhase::Failed => -1
  }
}

///|
/// Returns true iff `self` has reached or passed `target` along the monotonic phase chain.
pub fn MigrationPhase::reached(
  self : MigrationPhase,
  target : MigrationPhase,
) -> Bool {
  let r1 = self.order_rank()
  let r2 = target.order_rank()
  r1 >= 0 && r2 >= 0 && r1 >= r2
}

///|
/// Lifecycle status of a persisted `_MigrationRunState_` row.
#derive(Eq, Debug)
pub(all) enum MigrationRunStatus {
  Pending
  Running
  Succeeded
  Failed
}

///|
pub fn MigrationRunStatus::as_str(self : MigrationRunStatus) -> String {
  match self {
    MigrationRunStatus::Pending => "pending"
    MigrationRunStatus::Running => "running"
    MigrationRunStatus::Succeeded => "succeeded"
    MigrationRunStatus::Failed => "failed"
  }
}

///|
pub fn MigrationRunStatus::from_str(s : String) -> MigrationRunStatus? {
  match s {
    "pending" => Some(MigrationRunStatus::Pending)
    "running" => Some(MigrationRunStatus::Running)
    "succeeded" => Some(MigrationRunStatus::Succeeded)
    "failed" => Some(MigrationRunStatus::Failed)
    _ => None
  }
}

///|
/// Durable batch progress cursor stored inside `_MigrationRunState_.checkpoint_json`
/// for Keyset batched short-transaction migrations.
#derive(Eq, Debug)
pub(all) struct MigrationBatchCheckpoint {
  stage : String
  item_index : Int32
  last_id : String?
  processed_rows : Int64
  batches_completed : Int32
}

///|
pub fn MigrationBatchCheckpoint::to_json(
  self : MigrationBatchCheckpoint,
) -> Json {
  let obj : Map[String, Json] = Map([
    ("stage", Json::string(self.stage)),
    ("item_index", Json::number(self.item_index.to_double())),
    (
      "last_id",
      match self.last_id {
        Some(s) => Json::string(s)
        None => Json::null()
      },
    ),
    ("processed_rows", Json::string(self.processed_rows.to_string())),
    ("batches_completed", Json::number(self.batches_completed.to_double())),
  ])
  Json::object(obj)
}

///|
pub fn MigrationBatchCheckpoint::to_json_string(
  self : MigrationBatchCheckpoint,
) -> String {
  @text.json_text(self.to_json())
}

///|
pub fn MigrationBatchCheckpoint::from_json(
  j : Json,
) -> MigrationBatchCheckpoint raise MigrationError {
  let obj = match j {
    Json::Object(m) => m
    _ =>
      raise MigrationError::ManifestCorrupted(
        message="_MigrationRunState_.checkpoint_json must be a JSON object",
      )
  }
  let stage = match obj.get("stage") {
    Some(Json::String(s)) if s.length() > 0 => s
    _ =>
      raise MigrationError::ManifestCorrupted(
        message="_MigrationRunState_.checkpoint_json missing 'stage'",
      )
  }
  let item_index = match obj.get("item_index") {
    Some(Json::Number(n, ..)) => n.to_int()
    _ =>
      raise MigrationError::ManifestCorrupted(
        message="_MigrationRunState_.checkpoint_json missing 'item_index'",
      )
  }
  let last_id : String? = match obj.get("last_id") {
    Some(Json::String(s)) => Some(s)
    Some(Json::Null) | None => None
    _ =>
      raise MigrationError::ManifestCorrupted(
        message="_MigrationRunState_.checkpoint_json has invalid 'last_id'",
      )
  }
  let processed_rows : Int64 = match obj.get("processed_rows") {
    Some(Json::String(s)) => parse_ascii_int64(s)
    Some(Json::Number(n, ..)) => n.to_int64()
    None => 0L
    _ =>
      raise MigrationError::ManifestCorrupted(
        message="_MigrationRunState_.checkpoint_json has invalid 'processed_rows'",
      )
  }
  let batches_completed = match obj.get("batches_completed") {
    Some(Json::Number(n, ..)) => n.to_int()
    None => 0
    _ =>
      raise MigrationError::ManifestCorrupted(
        message="_MigrationRunState_.checkpoint_json has invalid 'batches_completed'",
      )
  }
  { stage, item_index, last_id, processed_rows, batches_completed, }
}

///|
pub fn MigrationBatchCheckpoint::from_json_string(
  raw : String,
) -> MigrationBatchCheckpoint raise MigrationError {
  let parsed = @text.parse_json(raw) catch {
    _ =>
      raise MigrationError::ManifestCorrupted(
        message="_MigrationRunState_.checkpoint_json contains malformed JSON",
      )
  }
  MigrationBatchCheckpoint::from_json(parsed)
}

///|
/// Persisted row in `_MigrationRunState_`.
#derive(Eq, Debug)
pub(all) struct MigrationRunState {
  id : String
  target_model_hash : String
  approved_diff_hash : String
  phase : MigrationPhase
  status : MigrationRunStatus
  error_message : String?
  updated_at : Int64
  checkpoint_json : String?
}

///|
/// Persisted row in `_MigrationOpLog_`.
#derive(Eq, Debug)
pub(all) struct MigrationOpLogEntry {
  migration_id : String
  op_key : String
  completed_at : Int64
}

///|
fn compile_run_state_table_ddl(dialect : @driver.Dialect) -> String {
  let ts_ty = match dialect {
    @driver.Dialect::Sqlite => "INTEGER"
    @driver.Dialect::Postgres => "BIGINT"
  }
  "CREATE TABLE IF NOT EXISTS " +
  dialect.quote_identifier(migration_run_state_table_name) +
  " (" +
  dialect.quote_identifier("id") +
  " TEXT PRIMARY KEY, " +
  dialect.quote_identifier("target_model_hash") +
  " TEXT NOT NULL, " +
  dialect.quote_identifier("approved_diff_hash") +
  " TEXT NOT NULL, " +
  dialect.quote_identifier("phase") +
  " TEXT NOT NULL, " +
  dialect.quote_identifier("status") +
  " TEXT NOT NULL, " +
  dialect.quote_identifier("error_message") +
  " TEXT, " +
  dialect.quote_identifier("updated_at") +
  " " +
  ts_ty +
  " NOT NULL, " +
  dialect.quote_identifier("checkpoint_json") +
  " TEXT)"
}

///|
fn compile_op_log_table_ddl(dialect : @driver.Dialect) -> String {
  let ts_ty = match dialect {
    @driver.Dialect::Sqlite => "INTEGER"
    @driver.Dialect::Postgres => "BIGINT"
  }
  "CREATE TABLE IF NOT EXISTS " +
  dialect.quote_identifier(migration_op_log_table_name) +
  " (" +
  dialect.quote_identifier("migration_id") +
  " TEXT NOT NULL, " +
  dialect.quote_identifier("op_key") +
  " TEXT NOT NULL, " +
  dialect.quote_identifier("completed_at") +
  " " +
  ts_ty +
  " NOT NULL, PRIMARY KEY (" +
  dialect.quote_identifier("migration_id") +
  ", " +
  dialect.quote_identifier("op_key") +
  "))"
}

///|
fn catalog_has_run_state_checkpoint_column(catalog : DatabaseCatalog) -> Bool {
  match catalog.tables.get(migration_run_state_table_name) {
    Some(tbl) => tbl.columns.contains("checkpoint_json")
    None => false
  }
}

///|
/// Ensures `_MigrationRunState_` (including `checkpoint_json` auto-upgrade on legacy tables)
/// and `_MigrationOpLog_` exist idempotently.
async fn ensure_migration_control_tables(
  driver : &@driver.DatabaseDriver,
) -> Unit raise MigrationError {
  let d = driver.dialect()
  let _ = driver.execute(compile_run_state_table_ddl(d), []) catch {
    err => raise MigrationError::Driver(err)
  }
  let catalog = introspect_database_catalog(driver)
  if catalog.tables.contains(migration_run_state_table_name) &&
    !catalog_has_run_state_checkpoint_column(catalog) {
    let alter_sql = "ALTER TABLE " +
      d.quote_identifier(migration_run_state_table_name) +
      " ADD COLUMN " +
      d.quote_identifier("checkpoint_json") +
      " TEXT"
    let _ = driver.execute(alter_sql, []) catch {
      err => raise MigrationError::Driver(err)
    }
  }
  let _ = driver.execute(compile_op_log_table_ddl(d), []) catch {
    err => raise MigrationError::Driver(err)
  }
}

///|
fn parse_ascii_int64(s : String) -> Int64 {
  let chars = s.trim().to_owned().to_array()
  if chars.length() == 0 {
    return 0L
  }
  let mut idx = 0
  let mut neg = false
  if chars[0] == '-' {
    neg = true
    idx = 1
  } else if chars[0] == '+' {
    idx = 1
  }
  let mut acc : Int64 = 0L
  while idx < chars.length() {
    let c = chars[idx]
    if c >= '0' && c <= '9' {
      acc = acc * 10L + (c.to_int() - '0'.to_int()).to_int64()
    } else {
      break
    }
    idx = idx + 1
  }
  if neg {
    -acc
  } else {
    acc
  }
}

///|
fn sql_value_to_int64(val : @driver.SqlValue) -> Int64 {
  match val {
    @driver.SqlValue::Int(i) => i
    @driver.SqlValue::Float(f) => f.to_int64()
    @driver.SqlValue::Text(s) => parse_ascii_int64(s)
    _ => 0L
  }
}

///|
fn decode_run_state_row(
  row : @driver.SqlRow,
) -> MigrationRunState raise MigrationError {
  let id = match row.get("id") {
    Some(@driver.SqlValue::Text(s)) => s
    _ =>
      raise MigrationError::ManifestCorrupted(
        message="_MigrationRunState_ row missing id",
      )
  }
  let target_model_hash = match row.get("target_model_hash") {
    Some(@driver.SqlValue::Text(s)) => s
    _ =>
      raise MigrationError::ManifestCorrupted(
        message="_MigrationRunState_ row missing target_model_hash",
      )
  }
  let approved_diff_hash = match row.get("approved_diff_hash") {
    Some(@driver.SqlValue::Text(s)) => s
    _ =>
      raise MigrationError::ManifestCorrupted(
        message="_MigrationRunState_ row missing approved_diff_hash",
      )
  }
  let phase_str = match row.get("phase") {
    Some(@driver.SqlValue::Text(s)) => s
    _ =>
      raise MigrationError::ManifestCorrupted(
        message="_MigrationRunState_ row missing phase",
      )
  }
  let phase = match MigrationPhase::from_str(phase_str) {
    Some(p) => p
    None =>
      raise MigrationError::ManifestCorrupted(
        message="_MigrationRunState_ row has invalid phase '" + phase_str + "'",
      )
  }
  let status_str = match row.get("status") {
    Some(@driver.SqlValue::Text(s)) => s
    _ =>
      raise MigrationError::ManifestCorrupted(
        message="_MigrationRunState_ row missing status",
      )
  }
  let status = match MigrationRunStatus::from_str(status_str) {
    Some(st) => st
    None =>
      raise MigrationError::ManifestCorrupted(
        message="_MigrationRunState_ row has invalid status '" +
          status_str +
          "'",
      )
  }
  let error_message : String? = match row.get("error_message") {
    Some(@driver.SqlValue::Text(s)) => Some(s)
    _ => None
  }
  let updated_at = match row.get("updated_at") {
    Some(v) => sql_value_to_int64(v)
    None => 0L
  }
  let checkpoint_json : String? = match row.get("checkpoint_json") {
    Some(@driver.SqlValue::Text(s)) => Some(s)
    _ => None
  }
  {
    id,
    target_model_hash,
    approved_diff_hash,
    phase,
    status,
    error_message,
    updated_at,
    checkpoint_json,
  }
}

///|
fn compile_run_state_select_cols(
  d : @driver.Dialect,
  include_checkpoint~ : Bool = true,
) -> String {
  let base = d.quote_identifier("id") +
    ", " +
    d.quote_identifier("target_model_hash") +
    ", " +
    d.quote_identifier("approved_diff_hash") +
    ", " +
    d.quote_identifier("phase") +
    ", " +
    d.quote_identifier("status") +
    ", " +
    d.quote_identifier("error_message") +
    ", " +
    d.quote_identifier("updated_at")
  if include_checkpoint {
    base + ", " + d.quote_identifier("checkpoint_json")
  } else {
    base
  }
}

///|
/// Loads the most recently updated `_MigrationRunState_` row, or `None` if no runs exist.
pub async fn load_latest_migration_run(
  driver : &@driver.DatabaseDriver,
) -> MigrationRunState? raise MigrationError {
  let catalog = introspect_database_catalog(driver)
  if !catalog.tables.contains(migration_run_state_table_name) {
    return None
  }
  let d = driver.dialect()
  let include_checkpoint = catalog_has_run_state_checkpoint_column(catalog)
  let sql = "SELECT " +
    compile_run_state_select_cols(d, include_checkpoint~) +
    " FROM " +
    d.quote_identifier(migration_run_state_table_name) +
    " ORDER BY " +
    d.quote_identifier("updated_at") +
    " DESC, " +
    d.quote_identifier("id") +
    " DESC LIMIT 1"
  let rows = driver.query(sql, []) catch {
    err => raise MigrationError::Driver(err)
  }
  if rows.length() == 0 {
    None
  } else {
    Some(decode_run_state_row(rows[0]))
  }
}

///|
/// Loads the most recent unfinished (`status <> 'succeeded'`) `_MigrationRunState_` row,
/// or `None` if all prior runs have succeeded or no runs exist.
pub async fn load_unfinished_migration_run(
  driver : &@driver.DatabaseDriver,
) -> MigrationRunState? raise MigrationError {
  let catalog = introspect_database_catalog(driver)
  if !catalog.tables.contains(migration_run_state_table_name) {
    return None
  }
  let d = driver.dialect()
  let include_checkpoint = catalog_has_run_state_checkpoint_column(catalog)
  let sql = "SELECT " +
    compile_run_state_select_cols(d, include_checkpoint~) +
    " FROM " +
    d.quote_identifier(migration_run_state_table_name) +
    " WHERE " +
    d.quote_identifier("status") +
    " <> " +
    d.placeholder(1) +
    " ORDER BY " +
    d.quote_identifier("updated_at") +
    " DESC, " +
    d.quote_identifier("id") +
    " DESC LIMIT 1"
  let rows = driver.query(sql, [
    @driver.SqlValue::Text(MigrationRunStatus::Succeeded.as_str()),
  ]) catch {
    err => raise MigrationError::Driver(err)
  }
  if rows.length() == 0 {
    None
  } else {
    Some(decode_run_state_row(rows[0]))
  }
}

///|
/// Lists all recorded `_MigrationRunState_` rows ordered newest first.
pub async fn list_migration_runs(
  driver : &@driver.DatabaseDriver,
) -> Array[MigrationRunState] raise MigrationError {
  let catalog = introspect_database_catalog(driver)
  if !catalog.tables.contains(migration_run_state_table_name) {
    return []
  }
  let d = driver.dialect()
  let include_checkpoint = catalog_has_run_state_checkpoint_column(catalog)
  let sql = "SELECT " +
    compile_run_state_select_cols(d, include_checkpoint~) +
    " FROM " +
    d.quote_identifier(migration_run_state_table_name) +
    " ORDER BY " +
    d.quote_identifier("updated_at") +
    " DESC, " +
    d.quote_identifier("id") +
    " DESC"
  let rows = driver.query(sql, []) catch {
    err => raise MigrationError::Driver(err)
  }
  let out : Array[MigrationRunState] = []
  for row in rows {
    out.push(decode_run_state_row(row))
  }
  out
}

///|
fn compile_op_log_check_sql(d : @driver.Dialect) -> String {
  "SELECT 1 FROM " +
  d.quote_identifier(migration_op_log_table_name) +
  " WHERE " +
  d.quote_identifier("migration_id") +
  " = " +
  d.placeholder(1) +
  " AND " +
  d.quote_identifier("op_key") +
  " = " +
  d.placeholder(2) +
  " LIMIT 1"
}

///|
fn compile_op_log_insert_sql(d : @driver.Dialect) -> String {
  "INSERT INTO " +
  d.quote_identifier(migration_op_log_table_name) +
  " (" +
  d.quote_identifier("migration_id") +
  ", " +
  d.quote_identifier("op_key") +
  ", " +
  d.quote_identifier("completed_at") +
  ") VALUES (" +
  d.placeholder(1) +
  ", " +
  d.placeholder(2) +
  ", " +
  d.placeholder(3) +
  ") ON CONFLICT (" +
  d.quote_identifier("migration_id") +
  ", " +
  d.quote_identifier("op_key") +
  ") DO NOTHING"
}

///|
/// Returns true iff `(migration_id, op_key)` is already recorded in `_MigrationOpLog_`.
async fn is_migration_op_complete(
  driver : &@driver.DatabaseDriver,
  migration_id : String,
  op_key : String,
) -> Bool raise MigrationError {
  let sql = compile_op_log_check_sql(driver.dialect())
  let rows = driver.query(sql, [
    @driver.SqlValue::Text(migration_id),
    @driver.SqlValue::Text(op_key),
  ]) catch {
    err => raise MigrationError::Driver(err)
  }
  rows.length() > 0
}

///|
/// Returns true iff `(migration_id, op_key)` is already recorded in `_MigrationOpLog_` inside `tx`.
async fn is_migration_op_complete_in_tx(
  tx : &@driver.TransactionConn,
  migration_id : String,
  op_key : String,
) -> Bool raise MigrationError {
  let sql = compile_op_log_check_sql(tx.dialect())
  let rows = tx.query(sql, [
    @driver.SqlValue::Text(migration_id),
    @driver.SqlValue::Text(op_key),
  ]) catch {
    err => raise MigrationError::Driver(err)
  }
  rows.length() > 0
}

///|
/// Idempotently records `(migration_id, op_key)` in `_MigrationOpLog_` inside `tx`.
async fn mark_migration_op_complete_in_tx(
  tx : &@driver.TransactionConn,
  migration_id : String,
  op_key : String,
  completed_at : Int64,
) -> Unit raise MigrationError {
  let sql = compile_op_log_insert_sql(tx.dialect())
  let _ = tx.execute(sql, [
    @driver.SqlValue::Text(migration_id),
    @driver.SqlValue::Text(op_key),
    @driver.SqlValue::Int(completed_at),
  ]) catch {
    err => raise MigrationError::Driver(err)
  }
}

///|
fn format_padded_seq(n : Int64) -> String {
  let s = n.to_string()
  if s.length() >= 6 {
    s
  } else {
    let buf = StringBuilder()
    for _i = s.length(); _i < 6; _i = _i + 1 {
      buf.write_char('0')
    }
    buf.write_string(s)
    buf.to_string()
  }
}

///|
fn hash_prefix12(h : String) -> String {
  if h.length() <= 12 {
    h
  } else {
    h[:12].to_owned()
  }
}

///|
/// Computes a strictly monotonic timestamp `>= now_ms` relative to existing `_MigrationRunState_` rows.
async fn next_monotonic_run_timestamp(
  driver : &@driver.DatabaseDriver,
  now_ms : Int64,
) -> (Int64, Int64) raise MigrationError {
  let d = driver.dialect()
  let sql = "SELECT COUNT(*) AS \"cnt\", MAX(" +
    d.quote_identifier("updated_at") +
    ") AS \"max_ts\" FROM " +
    d.quote_identifier(migration_run_state_table_name)
  let rows = driver.query(sql, []) catch {
    err => raise MigrationError::Driver(err)
  }
  if rows.length() == 0 {
    return (1L, now_ms)
  }
  let cnt = match rows[0].get_at(0) {
    Some(v) => sql_value_to_int64(v)
    None => 0L
  }
  let max_ts = match rows[0].get_at(1) {
    Some(@driver.SqlValue::Null) | None => now_ms - 1L
    Some(v) => sql_value_to_int64(v)
  }
  let ts = if now_ms > max_ts { now_ms } else { max_ts + 1L }
  (cnt + 1L, ts)
}

///|
/// Begins a new migration run or resumes an existing unfinished run for `target_model_hash`.
/// Raises `MigrationError::MigrationRunConflict` if an unfinished run targets a different
/// `target_model_hash`, preventing silent cross-model `_MigrationOpLog_` mixing.
async fn begin_or_resume_migration_run(
  driver : &@driver.DatabaseDriver,
  target_model_hash : String,
  approved_diff_hash : String,
  now_ms : Int64,
) -> MigrationRunState raise MigrationError {
  ensure_migration_control_tables(driver)
  let d = driver.dialect()
  match load_unfinished_migration_run(driver) {
    Some(existing) => {
      if existing.target_model_hash != target_model_hash {
        raise MigrationError::MigrationRunConflict(
          active_run_id=existing.id,
          active_target_model_hash=existing.target_model_hash,
          active_phase=existing.phase.as_str(),
          requested_target_model_hash=target_model_hash,
          message="Unfinished migration run '" +
            existing.id +
            "' (phase=" +
            existing.phase.as_str() +
            ", status=" +
            existing.status.as_str() +
            ") targets modelHash '" +
            existing.target_model_hash +
            "', which conflicts with requested target modelHash '" +
            target_model_hash +
            "'. Resume the unfinished migration or discard it explicitly before switching targets.",
        )
      }
      let next_ts = if now_ms > existing.updated_at {
        now_ms
      } else {
        existing.updated_at + 1L
      }
      let sql = "UPDATE " +
        d.quote_identifier(migration_run_state_table_name) +
        " SET " +
        d.quote_identifier("approved_diff_hash") +
        " = " +
        d.placeholder(1) +
        ", " +
        d.quote_identifier("status") +
        " = " +
        d.placeholder(2) +
        ", " +
        d.quote_identifier("error_message") +
        " = NULL, " +
        d.quote_identifier("updated_at") +
        " = " +
        d.placeholder(3) +
        " WHERE " +
        d.quote_identifier("id") +
        " = " +
        d.placeholder(4)
      let _ = driver.execute(sql, [
        @driver.SqlValue::Text(approved_diff_hash),
        @driver.SqlValue::Text(MigrationRunStatus::Running.as_str()),
        @driver.SqlValue::Int(next_ts),
        @driver.SqlValue::Text(existing.id),
      ]) catch {
        err => raise MigrationError::Driver(err)
      }
      {
        ..existing,
        approved_diff_hash,
        status: MigrationRunStatus::Running,
        error_message: None,
        updated_at: next_ts,
      }
    }
    None => {
      let (seq, ts) = next_monotonic_run_timestamp(driver, now_ms)
      let run_id = "mig-" +
        format_padded_seq(seq) +
        "-" +
        hash_prefix12(target_model_hash)
      let sql = "INSERT INTO " +
        d.quote_identifier(migration_run_state_table_name) +
        " (" +
        d.quote_identifier("id") +
        ", " +
        d.quote_identifier("target_model_hash") +
        ", " +
        d.quote_identifier("approved_diff_hash") +
        ", " +
        d.quote_identifier("phase") +
        ", " +
        d.quote_identifier("status") +
        ", " +
        d.quote_identifier("error_message") +
        ", " +
        d.quote_identifier("updated_at") +
        ", " +
        d.quote_identifier("checkpoint_json") +
        ") VALUES (" +
        d.placeholder(1) +
        ", " +
        d.placeholder(2) +
        ", " +
        d.placeholder(3) +
        ", " +
        d.placeholder(4) +
        ", " +
        d.placeholder(5) +
        ", NULL, " +
        d.placeholder(6) +
        ", NULL)"
      let _ = driver.execute(sql, [
        @driver.SqlValue::Text(run_id),
        @driver.SqlValue::Text(target_model_hash),
        @driver.SqlValue::Text(approved_diff_hash),
        @driver.SqlValue::Text(MigrationPhase::Pending.as_str()),
        @driver.SqlValue::Text(MigrationRunStatus::Running.as_str()),
        @driver.SqlValue::Int(ts),
      ]) catch {
        err => raise MigrationError::Driver(err)
      }
      {
        id: run_id,
        target_model_hash,
        approved_diff_hash,
        phase: MigrationPhase::Pending,
        status: MigrationRunStatus::Running,
        error_message: None,
        updated_at: ts,
        checkpoint_json: None,
      }
    }
  }
}

///|
fn compile_update_phase_sql(d : @driver.Dialect) -> String {
  "UPDATE " +
  d.quote_identifier(migration_run_state_table_name) +
  " SET " +
  d.quote_identifier("phase") +
  " = " +
  d.placeholder(1) +
  ", " +
  d.quote_identifier("status") +
  " = " +
  d.placeholder(2) +
  ", " +
  d.quote_identifier("error_message") +
  " = NULL, " +
  d.quote_identifier("updated_at") +
  " = " +
  d.placeholder(3) +
  " WHERE " +
  d.quote_identifier("id") +
  " = " +
  d.placeholder(4)
}

///|
/// Advances `_MigrationRunState_.phase` monotonically outside a transaction.
async fn update_migration_run_phase(
  driver : &@driver.DatabaseDriver,
  migration_id : String,
  phase : MigrationPhase,
  status : MigrationRunStatus,
  updated_at : Int64,
) -> Unit raise MigrationError {
  let d = driver.dialect()
  let cur_sql = "SELECT " +
    d.quote_identifier("phase") +
    " FROM " +
    d.quote_identifier(migration_run_state_table_name) +
    " WHERE " +
    d.quote_identifier("id") +
    " = " +
    d.placeholder(1)
  let rows = driver.query(cur_sql, [@driver.SqlValue::Text(migration_id)]) catch {
    err => raise MigrationError::Driver(err)
  }
  if rows.length() > 0 {
    match rows[0].get_at(0) {
      Some(@driver.SqlValue::Text(cur_str)) =>
        match MigrationPhase::from_str(cur_str) {
          Some(cur_p) if cur_p.order_rank() > phase.order_rank() &&
            phase.order_rank() >= 0 => return
          _ => ()
        }
      _ => ()
    }
  }
  let _ = driver.execute(compile_update_phase_sql(d), [
    @driver.SqlValue::Text(phase.as_str()),
    @driver.SqlValue::Text(status.as_str()),
    @driver.SqlValue::Int(updated_at),
    @driver.SqlValue::Text(migration_id),
  ]) catch {
    err => raise MigrationError::Driver(err)
  }
}

///|
/// Advances `_MigrationRunState_.phase` monotonically inside an active transaction `tx`.
async fn update_migration_run_phase_in_tx(
  tx : &@driver.TransactionConn,
  migration_id : String,
  phase : MigrationPhase,
  status : MigrationRunStatus,
  updated_at : Int64,
) -> Unit raise MigrationError {
  let d = tx.dialect()
  let cur_sql = "SELECT " +
    d.quote_identifier("phase") +
    " FROM " +
    d.quote_identifier(migration_run_state_table_name) +
    " WHERE " +
    d.quote_identifier("id") +
    " = " +
    d.placeholder(1)
  let rows = tx.query(cur_sql, [@driver.SqlValue::Text(migration_id)]) catch {
    err => raise MigrationError::Driver(err)
  }
  if rows.length() > 0 {
    match rows[0].get_at(0) {
      Some(@driver.SqlValue::Text(cur_str)) =>
        match MigrationPhase::from_str(cur_str) {
          Some(cur_p) if cur_p.order_rank() > phase.order_rank() &&
            phase.order_rank() >= 0 => return
          _ => ()
        }
      _ => ()
    }
  }
  let _ = tx.execute(compile_update_phase_sql(d), [
    @driver.SqlValue::Text(phase.as_str()),
    @driver.SqlValue::Text(status.as_str()),
    @driver.SqlValue::Int(updated_at),
    @driver.SqlValue::Text(migration_id),
  ]) catch {
    err => raise MigrationError::Driver(err)
  }
}

///|
/// Atomically persists (or clears) `_MigrationRunState_.checkpoint_json` inside an active
/// batch transaction `tx`.
async fn update_migration_run_checkpoint_in_tx(
  tx : &@driver.TransactionConn,
  migration_id : String,
  checkpoint : MigrationBatchCheckpoint?,
  updated_at : Int64,
) -> Unit raise MigrationError {
  let d = tx.dialect()
  let cp_val = match checkpoint {
    Some(cp) => @driver.SqlValue::Text(cp.to_json_string())
    None => @driver.SqlValue::Null
  }
  let sql = "UPDATE " +
    d.quote_identifier(migration_run_state_table_name) +
    " SET " +
    d.quote_identifier("checkpoint_json") +
    " = " +
    d.placeholder(1) +
    ", " +
    d.quote_identifier("updated_at") +
    " = " +
    d.placeholder(2) +
    " WHERE " +
    d.quote_identifier("id") +
    " = " +
    d.placeholder(3)
  let _ = tx.execute(sql, [
    cp_val,
    @driver.SqlValue::Int(updated_at),
    @driver.SqlValue::Text(migration_id),
  ]) catch {
    err => raise MigrationError::Driver(err)
  }
}

///|
/// Marks a migration run as `Succeeded` (advancing `phase` to `succeeded` and clearing
/// `checkpoint_json`) or `Failed` (preserving the furthest durable `phase` and `checkpoint_json`
/// so resume knows what committed prior to failure).
async fn finish_migration_run(
  driver : &@driver.DatabaseDriver,
  migration_id : String,
  status : MigrationRunStatus,
  updated_at : Int64,
  error_message~ : String? = None,
) -> Unit raise MigrationError {
  let d = driver.dialect()
  match status {
    MigrationRunStatus::Succeeded => {
      let sql = "UPDATE " +
        d.quote_identifier(migration_run_state_table_name) +
        " SET " +
        d.quote_identifier("phase") +
        " = " +
        d.placeholder(1) +
        ", " +
        d.quote_identifier("status") +
        " = " +
        d.placeholder(2) +
        ", " +
        d.quote_identifier("error_message") +
        " = NULL, " +
        d.quote_identifier("checkpoint_json") +
        " = NULL, " +
        d.quote_identifier("updated_at") +
        " = " +
        d.placeholder(3) +
        " WHERE " +
        d.quote_identifier("id") +
        " = " +
        d.placeholder(4)
      let _ = driver.execute(sql, [
        @driver.SqlValue::Text(MigrationPhase::Succeeded.as_str()),
        @driver.SqlValue::Text(MigrationRunStatus::Succeeded.as_str()),
        @driver.SqlValue::Int(updated_at),
        @driver.SqlValue::Text(migration_id),
      ]) catch {
        err => raise MigrationError::Driver(err)
      }
    }
    _ => {
      let err_val = match error_message {
        // What the database cannot hold is refused, and the run would stay as
        // it was: the text says what happened, and is no value.
        Some(m) =>
          @driver.SqlValue::Text(
            @text.without_half_pairs(m).replace_all(old="\u{0}", new="\u{FFFD}"),
          )
        None => @driver.SqlValue::Null
      }
      let sql = "UPDATE " +
        d.quote_identifier(migration_run_state_table_name) +
        " SET " +
        d.quote_identifier("status") +
        " = " +
        d.placeholder(1) +
        ", " +
        d.quote_identifier("error_message") +
        " = " +
        d.placeholder(2) +
        ", " +
        d.quote_identifier("updated_at") +
        " = " +
        d.placeholder(3) +
        " WHERE " +
        d.quote_identifier("id") +
        " = " +
        d.placeholder(4)
      let _ = driver.execute(sql, [
        @driver.SqlValue::Text(status.as_str()),
        err_val,
        @driver.SqlValue::Int(updated_at),
        @driver.SqlValue::Text(migration_id),
      ]) catch {
        err => raise MigrationError::Driver(err)
      }
    }
  }
}

///|
/// What the unfinished run `run` has changed of what the earlier version wrote:
/// columns that hold another type by now, and what computations have. Tables and
/// columns it has added are none of that; the earlier version does not see them.
async fn changed_by_unfinished_run(
  dialect : @driver.Dialect,
  run : MigrationRunState,
  query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow] raise @driver.DriverError,
) -> Array[String] raise MigrationError {
  let log = dialect.quote_identifier(migration_op_log_table_name)
  let rows = query(
    "SELECT \"op_key\" FROM \{log} WHERE \"migration_id\" = \{dialect.placeholder(1)} ORDER BY \"op_key\"",
    [Text(run.id)],
  ) catch {
    err => raise MigrationError::Driver(err)
  }
  let logged = rows.filter_map(row => {
    row.get_at(0).bind(@driver.SqlValue::as_text)
  })
  let out : Array[String] = []
  for op_key in logged {
    if table_evolved_by_operation(op_key) is Some(table) &&
      !logged.contains(types_kept_op_key(table)) {
      out.push(
        "the type of columns of the table '\{table}', and with it the numbers in them",
      )
    }
  }
  // The first batch leaves a checkpoint, with what it did before that.
  if run.checkpoint_json is Some(_) ||
    run.phase.reached(MigrationPhase::ComputationApplied) {
    out.push("what computations have written, and what they keep")
  }
  out
}

///|
fn unfinished_migration_error(
  run : MigrationRunState,
  changed : Array[String],
  refused : String,
) -> MigrationError {
  UnfinishedMigration(
    migration_id=run.id,
    target_model_hash=run.target_model_hash,
    phase=run.phase.as_str(),
    changed~,
    message="\{refused}: the unfinished migration '\{run.id}' to the model '\{run.target_model_hash}' (phase \{run.phase.as_str()}, status \{run.status.as_str()}) has already changed \{changed.join("; ")}. The version before it would read wrong values. Finish the migration by running it again, or restore the backup made before it.",
  )
}

///|
/// Raises `MigrationError::UnfinishedMigration` when a migration that has not
/// finished has changed what the version before it wrote. Its manifest still is
/// the one of that version, and says nothing of it. A run that has switched the
/// manifest has all behind it but its last mark.
///
/// Asked when the manifest is accepted. The version the migration leads to is told
/// `MigrationError::ManifestMismatch` before that, as at any other time, and
/// finishes the migration as it would have begun it.
async fn refuse_between_two_versions(
  driver : &@driver.DatabaseDriver,
) -> Unit raise MigrationError {
  guard load_unfinished_migration_run(driver) is Some(run) &&
    !run.phase.reached(MigrationPhase::ManifestWritten) else {
    return
  }
  let changed = changed_by_unfinished_run(driver.dialect(), run, (sql, params) => {
    driver.query(sql, params)
  })
  if !changed.is_empty() {
    raise unfinished_migration_error(run, changed, "Cannot attach")
  }
}

///|
/// Explicitly discards an unfinished (`status <> 'succeeded'`) migration run and its
/// `_MigrationOpLog_` rows so an operator can intentionally switch to a different target model
/// after verifying database consistency. The tables and columns the run made stay,
/// and so does the record of how it made them, so that the next migration may use
/// those it would make in the same way.
///
/// Refuses to delete succeeded runs, and raises
/// `MigrationError::UnfinishedMigration` for a run that has changed what the
/// version before it wrote: nothing of that is changed back.
pub async fn discard_unfinished_migration_run(
  driver : &@driver.DatabaseDriver,
  migration_id : String,
) -> Bool raise MigrationError {
  let catalog = introspect_database_catalog(driver)
  if !catalog.tables.contains(migration_run_state_table_name) {
    return false
  }
  let d = driver.dialect()
  let mut deleted = false
  @driver.with_transaction(
    @kernel.Cap::mint(),
    driver,
    isolation=@driver.IsolationLevel::Serializable,
    async fn(tx) -> Unit {
      let check_sql = "SELECT " +
        compile_run_state_select_cols(
          d,
          include_checkpoint=catalog_has_run_state_checkpoint_column(catalog),
        ) +
        " FROM " +
        d.quote_identifier(migration_run_state_table_name) +
        " WHERE " +
        d.quote_identifier("id") +
        " = " +
        d.placeholder(1)
      let rows = tx.query(check_sql, [@driver.SqlValue::Text(migration_id)]) catch {
        err => raise MigrationError::Driver(err)
      }
      if rows.length() == 0 {
        return
      }
      let run = decode_run_state_row(rows[0])
      if run.status is Succeeded {
        raise MigrationError::InvalidApprovedDiff(
          message="Cannot discard completed migration run '" +
            migration_id +
            "'",
        )
      }
      let changed = changed_by_unfinished_run(d, run, (sql, params) => {
        tx.query(sql, params)
      })
      if !changed.is_empty() {
        raise unfinished_migration_error(run, changed, "Cannot discard")
      }
      if catalog.tables.contains(migration_op_log_table_name) {
        keep_made_by_discarded_run_in_tx(tx, migration_id)
        let del_ops = "DELETE FROM " +
          d.quote_identifier(migration_op_log_table_name) +
          " WHERE " +
          d.quote_identifier("migration_id") +
          " = " +
          d.placeholder(1)
        let _ = tx.execute(del_ops, [@driver.SqlValue::Text(migration_id)]) catch {
          err => raise MigrationError::Driver(err)
        }
      }
      let del_run = "DELETE FROM " +
        d.quote_identifier(migration_run_state_table_name) +
        " WHERE " +
        d.quote_identifier("id") +
        " = " +
        d.placeholder(1)
      let _ = tx.execute(del_run, [@driver.SqlValue::Text(migration_id)]) catch {
        err => raise MigrationError::Driver(err)
      }
      deleted = true
    },
  ) catch {
    err => raise normalize_migration_error(err, "discard")
  }
  deleted
}
