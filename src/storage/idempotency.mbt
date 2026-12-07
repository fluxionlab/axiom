///|
/// Internal transactional ledger table coordinating dispatch idempotency across
/// SQLite and PostgreSQL (`D-05`).
pub let dispatch_idempotency_table_name : String = "_DispatchIdempotency_"

///|
/// Lifecycle state of an entry in `_DispatchIdempotency_`.
#derive(Eq, Debug)
pub(all) enum DispatchIdempotencyState {
  InFlight
  Succeeded
}

///|
/// Persisted row in `_DispatchIdempotency_`.
#derive(Eq, Debug)
pub(all) struct DispatchIdempotencyRow {
  scope_namespace : String
  idempotency_key : String
  state : DispatchIdempotencyState
  result_json : String?
  context_json : String?
  created_at : Int64
}

///|
/// Structured outcome of attempting to claim an idempotency key inside a transaction.
#derive(Eq, Debug)
pub(all) enum DispatchIdempotencyClaimOutcome {
  Claimed
  AlreadyInFlight(DispatchIdempotencyRow)
  AlreadySucceeded(DispatchIdempotencyRow)
}

///|
/// Creates the `_DispatchIdempotency_` ledger table if absent.
async fn setup_dispatch_idempotency_table(
  driver : &@driver.DatabaseDriver,
) -> Unit raise StorageError {
  let d = driver.dialect()
  let ts_ty = match d {
    @driver.Dialect::Sqlite => "INTEGER"
    @driver.Dialect::Postgres => "BIGINT"
  }
  let qns = d.quote_identifier("namespace")
  let qkey = d.quote_identifier("idempotency_key")
  let sql = "CREATE TABLE IF NOT EXISTS " +
    d.quote_identifier(dispatch_idempotency_table_name) +
    " (" +
    qns +
    " TEXT NOT NULL, " +
    qkey +
    " TEXT NOT NULL, " +
    d.quote_identifier("state") +
    " TEXT NOT NULL, " +
    d.quote_identifier("result_json") +
    " TEXT, " +
    d.quote_identifier("context_json") +
    " TEXT, " +
    d.quote_identifier("created_at") +
    " " +
    ts_ty +
    " NOT NULL, PRIMARY KEY (" +
    qns +
    ", " +
    qkey +
    "))"
  let _ = driver.execute(sql, []) catch {
    err => raise StorageError::Driver(err)
  }
}

///|
fn decode_dispatch_idempotency_row(
  row : @driver.SqlRow,
) -> DispatchIdempotencyRow raise StorageError {
  let scope_namespace = match row.get("namespace") {
    Some(@driver.SqlValue::Text(s)) => s
    _ =>
      raise StorageError::InvalidRecord(
        "_DispatchIdempotency_ row missing text namespace",
      )
  }
  let idempotency_key = match row.get("idempotency_key") {
    Some(@driver.SqlValue::Text(s)) => s
    _ =>
      raise StorageError::InvalidRecord(
        "_DispatchIdempotency_ row missing text idempotency_key",
      )
  }
  let state = match row.get("state") {
    Some(@driver.SqlValue::Text("in_flight")) =>
      DispatchIdempotencyState::InFlight
    Some(@driver.SqlValue::Text("succeeded")) =>
      DispatchIdempotencyState::Succeeded
    Some(@driver.SqlValue::Text(other)) =>
      raise StorageError::InvalidRecord(
        "unexpected _DispatchIdempotency_ state '" +
        other +
        "' for " +
        scope_namespace +
        "/" +
        idempotency_key,
      )
    _ =>
      raise StorageError::InvalidRecord(
        "_DispatchIdempotency_ row missing state",
      )
  }
  let result_json = match row.get("result_json") {
    Some(@driver.SqlValue::Text(s)) => Some(s)
    _ => None
  }
  let context_json = match row.get("context_json") {
    Some(@driver.SqlValue::Text(s)) => Some(s)
    _ => None
  }
  let created_at = match row.get("created_at") {
    Some(@driver.SqlValue::Int(i)) => i
    Some(@driver.SqlValue::Float(f)) => f.to_int64()
    _ => 0L
  }
  {
    scope_namespace,
    idempotency_key,
    state,
    result_json,
    context_json,
    created_at,
  }
}

///|
/// Loads a `_DispatchIdempotency_` ledger entry inside an active transaction,
/// optionally locking the row with `FOR UPDATE` on PostgreSQL.
pub async fn ERStorage::load_dispatch_idempotency_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  scope_namespace : String,
  idempotency_key : String,
  supports_for_update~ : Bool? = None,
) -> DispatchIdempotencyRow? raise StorageError {
  let _ = self
  let d = tx.dialect()
  let use_for_update = match supports_for_update {
    Some(v) => v && d == @driver.Dialect::Postgres
    None => d == @driver.Dialect::Postgres
  }
  let lock_sql = if use_for_update { " FOR UPDATE" } else { "" }
  let sql = "SELECT " +
    d.quote_identifier("namespace") +
    ", " +
    d.quote_identifier("idempotency_key") +
    ", " +
    d.quote_identifier("state") +
    ", " +
    d.quote_identifier("result_json") +
    ", " +
    d.quote_identifier("context_json") +
    ", " +
    d.quote_identifier("created_at") +
    " FROM " +
    d.quote_identifier(dispatch_idempotency_table_name) +
    " WHERE " +
    d.quote_identifier("namespace") +
    " = " +
    d.placeholder(1) +
    " AND " +
    d.quote_identifier("idempotency_key") +
    " = " +
    d.placeholder(2) +
    lock_sql
  let rows = tx.query(sql, [
    @driver.SqlValue::Text(scope_namespace),
    @driver.SqlValue::Text(idempotency_key),
  ]) catch {
    err => raise StorageError::Driver(err)
  }
  if rows.length() == 0 {
    None
  } else {
    Some(decode_dispatch_idempotency_row(rows[0]))
  }
}

///|
/// Attempts to claim `(scope_namespace, idempotency_key)` as `'in_flight'` using conflict-safe
/// `INSERT ... ON CONFLICT ("namespace", "idempotency_key") DO NOTHING` so PostgreSQL
/// transactions are never aborted by a unique violation before inspecting the winning row.
pub async fn ERStorage::claim_dispatch_idempotency_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  scope_namespace : String,
  idempotency_key : String,
  created_at : Int64,
  supports_for_update~ : Bool? = None,
) -> DispatchIdempotencyClaimOutcome raise StorageError {
  let d = tx.dialect()
  let qns = d.quote_identifier("namespace")
  let qkey = d.quote_identifier("idempotency_key")
  let sql = "INSERT INTO " +
    d.quote_identifier(dispatch_idempotency_table_name) +
    " (" +
    qns +
    ", " +
    qkey +
    ", " +
    d.quote_identifier("state") +
    ", " +
    d.quote_identifier("result_json") +
    ", " +
    d.quote_identifier("context_json") +
    ", " +
    d.quote_identifier("created_at") +
    ") VALUES (" +
    d.placeholder(1) +
    ", " +
    d.placeholder(2) +
    ", 'in_flight', NULL, NULL, " +
    d.placeholder(3) +
    ") ON CONFLICT (" +
    qns +
    ", " +
    qkey +
    ") DO NOTHING"
  let exec_res = tx.execute(sql, [
    @driver.SqlValue::Text(scope_namespace),
    @driver.SqlValue::Text(idempotency_key),
    @driver.SqlValue::Int(created_at),
  ]) catch {
    err => raise StorageError::Driver(err)
  }
  if exec_res.rows_affected > 0L {
    return DispatchIdempotencyClaimOutcome::Claimed
  }
  match
    self.load_dispatch_idempotency_in_tx(
      tx,
      scope_namespace,
      idempotency_key,
      supports_for_update~,
    ) {
    Some(row) =>
      match row.state {
        DispatchIdempotencyState::Succeeded =>
          DispatchIdempotencyClaimOutcome::AlreadySucceeded(row)
        DispatchIdempotencyState::InFlight =>
          DispatchIdempotencyClaimOutcome::AlreadyInFlight(row)
      }
    None =>
      raise StorageError::Driver(
        @driver.DriverError::RetryableConflict(
          sqlstate=Some("40001"),
          message="concurrent idempotency claim row disappeared before reload for " +
            scope_namespace +
            "/" +
            idempotency_key,
        ),
      )
  }
}

///|
/// Transitions a claimed `'in_flight'` ledger entry to `'succeeded'` with archived JSON
/// result and context payloads. Returns `true` if the entry transitioned cleanly.
pub async fn ERStorage::finish_dispatch_idempotency_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  scope_namespace : String,
  idempotency_key : String,
  result_json : String?,
  context_json : String?,
  created_at : Int64,
) -> Bool raise StorageError {
  let _ = self
  let d = tx.dialect()
  let sql = "UPDATE " +
    d.quote_identifier(dispatch_idempotency_table_name) +
    " SET " +
    d.quote_identifier("state") +
    " = 'succeeded', " +
    d.quote_identifier("result_json") +
    " = " +
    d.placeholder(1) +
    ", " +
    d.quote_identifier("context_json") +
    " = " +
    d.placeholder(2) +
    ", " +
    d.quote_identifier("created_at") +
    " = " +
    d.placeholder(3) +
    " WHERE " +
    d.quote_identifier("namespace") +
    " = " +
    d.placeholder(4) +
    " AND " +
    d.quote_identifier("idempotency_key") +
    " = " +
    d.placeholder(5) +
    " AND " +
    d.quote_identifier("state") +
    " = 'in_flight'"
  let res_val = match result_json {
    Some(s) => @driver.SqlValue::Text(s)
    None => @driver.SqlValue::Null
  }
  let ctx_val = match context_json {
    Some(s) => @driver.SqlValue::Text(s)
    None => @driver.SqlValue::Null
  }
  let exec_res = tx.execute(sql, [
    res_val,
    ctx_val,
    @driver.SqlValue::Int(created_at),
    @driver.SqlValue::Text(scope_namespace),
    @driver.SqlValue::Text(idempotency_key),
  ]) catch {
    err => raise StorageError::Driver(err)
  }
  exec_res.rows_affected > 0L
}
