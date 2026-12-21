///|
/// Single authoritative transactional state table storing global dictionary,
/// global computation values, and global atomic state.
pub let real_dictionary_table_name : String = "_RealDictionary_"

///|
/// Creates the transactional `_RealDictionary_` 6-column typed state table if absent.
async fn setup_real_dictionary_table(
  driver : &@driver.DatabaseDriver,
) -> Unit raise StorageError {
  let d = driver.dialect()
  let (int_ty, float_ty, bytes_ty) = match d {
    @driver.Dialect::Sqlite => ("INTEGER", "REAL", "BLOB")
    @driver.Dialect::Postgres => ("BIGINT", "DOUBLE PRECISION", "BYTEA")
  }
  let sql = "CREATE TABLE IF NOT EXISTS " +
    d.quote_identifier(real_dictionary_table_name) +
    " (" +
    d.quote_identifier("key") +
    " TEXT PRIMARY KEY, " +
    d.quote_identifier("value_type") +
    " TEXT NOT NULL, " +
    d.quote_identifier("value_int") +
    " " +
    int_ty +
    ", " +
    d.quote_identifier("value_float") +
    " " +
    float_ty +
    ", " +
    d.quote_identifier("value_text") +
    " TEXT, " +
    d.quote_identifier("value_bytes") +
    " " +
    bytes_ty +
    ")"
  let _ = driver.execute(sql, []) catch {
    err => raise StorageError::Driver(err)
  }
}

///|
fn decode_global_row(row : @driver.SqlRow) -> @driver.SqlValue {
  match row.get("value_type") {
    Some(@driver.SqlValue::Text("int")) =>
      match row.get("value_int") {
        Some(@driver.SqlValue::Int(i)) => @driver.SqlValue::Int(i)
        _ => @driver.SqlValue::Null
      }
    Some(@driver.SqlValue::Text("float")) =>
      match row.get("value_float") {
        Some(@driver.SqlValue::Float(f)) => @driver.SqlValue::Float(f)
        Some(@driver.SqlValue::Int(i)) => @driver.SqlValue::Float(i.to_double())
        _ => @driver.SqlValue::Null
      }
    Some(@driver.SqlValue::Text("decimal")) =>
      match row.get("value_text") {
        Some(@driver.SqlValue::Text(s)) =>
          @driver.SqlValue::Decimal(@core.DecimalValue::from_string(s)) catch {
            _ => @driver.SqlValue::Text(s)
          }
        _ => @driver.SqlValue::Null
      }
    Some(@driver.SqlValue::Text("text")) =>
      match row.get("value_text") {
        Some(@driver.SqlValue::Text(s)) => @driver.SqlValue::Text(s)
        _ => @driver.SqlValue::Null
      }
    Some(@driver.SqlValue::Text("bool")) =>
      match row.get("value_int") {
        Some(@driver.SqlValue::Int(i)) => @driver.SqlValue::Bool(i != 0L)
        Some(@driver.SqlValue::Bool(b)) => @driver.SqlValue::Bool(b)
        _ => @driver.SqlValue::Null
      }
    Some(@driver.SqlValue::Text("bytes")) =>
      match row.get("value_bytes") {
        Some(@driver.SqlValue::Bytes(b)) => @driver.SqlValue::Bytes(b)
        _ => @driver.SqlValue::Null
      }
    _ => @driver.SqlValue::Null
  }
}

///|
fn encode_global_params(
  key : String,
  val : @driver.SqlValue,
) -> Array[@driver.SqlValue] {
  match val {
    @driver.SqlValue::Null =>
      [
        @driver.SqlValue::Text(key),
        @driver.SqlValue::Text("null"),
        @driver.SqlValue::Null,
        @driver.SqlValue::Null,
        @driver.SqlValue::Null,
        @driver.SqlValue::Null,
      ]
    @driver.SqlValue::Int(i) =>
      [
        @driver.SqlValue::Text(key),
        @driver.SqlValue::Text("int"),
        @driver.SqlValue::Int(i),
        @driver.SqlValue::Null,
        @driver.SqlValue::Null,
        @driver.SqlValue::Null,
      ]
    @driver.SqlValue::Float(f) =>
      [
        @driver.SqlValue::Text(key),
        @driver.SqlValue::Text("float"),
        @driver.SqlValue::Null,
        @driver.SqlValue::Float(f),
        @driver.SqlValue::Null,
        @driver.SqlValue::Null,
      ]
    @driver.SqlValue::Decimal(d) =>
      [
        @driver.SqlValue::Text(key),
        @driver.SqlValue::Text("decimal"),
        @driver.SqlValue::Null,
        @driver.SqlValue::Null,
        @driver.SqlValue::Text(d.to_string()),
        @driver.SqlValue::Null,
      ]
    @driver.SqlValue::Text(s) =>
      [
        @driver.SqlValue::Text(key),
        @driver.SqlValue::Text("text"),
        @driver.SqlValue::Null,
        @driver.SqlValue::Null,
        @driver.SqlValue::Text(s),
        @driver.SqlValue::Null,
      ]
    @driver.SqlValue::Bool(b) =>
      [
        @driver.SqlValue::Text(key),
        @driver.SqlValue::Text("bool"),
        @driver.SqlValue::Int(if b { 1L } else { 0L }),
        @driver.SqlValue::Null,
        @driver.SqlValue::Null,
        @driver.SqlValue::Null,
      ]
    @driver.SqlValue::Bytes(bs) =>
      [
        @driver.SqlValue::Text(key),
        @driver.SqlValue::Text("bytes"),
        @driver.SqlValue::Null,
        @driver.SqlValue::Null,
        @driver.SqlValue::Null,
        @driver.SqlValue::Bytes(bs),
      ]
  }
}

///|
fn build_select_global_sql(
  d : @driver.Dialect,
  for_update~ : Bool = false,
) -> String {
  let base = "SELECT " +
    d.quote_identifier("value_type") +
    ", " +
    d.quote_identifier("value_int") +
    ", " +
    d.quote_identifier("value_float") +
    ", " +
    d.quote_identifier("value_text") +
    ", " +
    d.quote_identifier("value_bytes") +
    " FROM " +
    d.quote_identifier(real_dictionary_table_name) +
    " WHERE " +
    d.quote_identifier("key") +
    " = " +
    d.placeholder(1)
  if for_update {
    base + " FOR UPDATE"
  } else {
    base
  }
}

///|
fn build_upsert_global_sql(d : @driver.Dialect) -> String {
  let k = d.quote_identifier("key")
  let vt = d.quote_identifier("value_type")
  let vi = d.quote_identifier("value_int")
  let vf = d.quote_identifier("value_float")
  let vs = d.quote_identifier("value_text")
  let vb = d.quote_identifier("value_bytes")
  "INSERT INTO " +
  d.quote_identifier(real_dictionary_table_name) +
  " (" +
  k +
  ", " +
  vt +
  ", " +
  vi +
  ", " +
  vf +
  ", " +
  vs +
  ", " +
  vb +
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
  ", " +
  d.placeholder(6) +
  ") ON CONFLICT (" +
  k +
  ") DO UPDATE SET " +
  vt +
  " = excluded." +
  vt +
  ", " +
  vi +
  " = excluded." +
  vi +
  ", " +
  vf +
  " = excluded." +
  vf +
  ", " +
  vs +
  " = excluded." +
  vs +
  ", " +
  vb +
  " = excluded." +
  vb
}

///|
fn build_ensure_global_placeholder_sql(d : @driver.Dialect) -> String {
  let k = d.quote_identifier("key")
  let vt = d.quote_identifier("value_type")
  let vi = d.quote_identifier("value_int")
  let vf = d.quote_identifier("value_float")
  let vs = d.quote_identifier("value_text")
  let vb = d.quote_identifier("value_bytes")
  "INSERT INTO " +
  d.quote_identifier(real_dictionary_table_name) +
  " (" +
  k +
  ", " +
  vt +
  ", " +
  vi +
  ", " +
  vf +
  ", " +
  vs +
  ", " +
  vb +
  ") VALUES (" +
  d.placeholder(1) +
  ", 'null', NULL, NULL, NULL, NULL) ON CONFLICT (" +
  k +
  ") DO NOTHING"
}

///|
/// Acquires an exclusive row lock (`FOR UPDATE` on PostgreSQL) on a `_RealDictionary_`
/// key inside an active transaction. When the key does not yet exist on PostgreSQL,
/// idempotently inserts a `'null'` placeholder row (`ON CONFLICT ("key") DO NOTHING`)
/// before locking with `SELECT ... FOR UPDATE` so concurrent transactions serialize
/// cleanly even on initial creation.
pub async fn ERStorage::lock_global_key_in_tx(
  self : ERStorage,
  _cap : @kernel.Cap,
  tx : &@driver.TransactionConn,
  key : String,
) -> @driver.SqlValue? raise StorageError {
  let _ = self
  let d = tx.dialect()
  if d == @driver.Dialect::Postgres {
    let ensure_sql = build_ensure_global_placeholder_sql(d)
    let _ = tx.execute(ensure_sql, [@driver.SqlValue::Text(key)]) catch {
      err => raise StorageError::Driver(err)
    }
    let select_sql = build_select_global_sql(d, for_update=true)
    let rows = tx.query(select_sql, [@driver.SqlValue::Text(key)]) catch {
      err => raise StorageError::Driver(err)
    }
    if rows.length() == 0 {
      None
    } else {
      Some(decode_global_row(rows[0]))
    }
  } else {
    self.get_global_value_in_tx(tx, key)
  }
}

///|
/// Reads a global state value from `_RealDictionary_` inside an active transaction.
pub async fn ERStorage::get_global_value_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  key : String,
) -> @driver.SqlValue? raise StorageError {
  let _ = self
  let sql = build_select_global_sql(tx.dialect())
  let rows = tx.query(sql, [@driver.SqlValue::Text(key)]) catch {
    err => raise StorageError::Driver(err)
  }
  if rows.length() == 0 {
    None
  } else {
    Some(decode_global_row(rows[0]))
  }
}

///|
/// Reads a global state value from `_RealDictionary_` directly on `driver`.
pub async fn ERStorage::get_global_value(
  self : ERStorage,
  driver : &@driver.DatabaseDriver,
  key : String,
) -> @driver.SqlValue? raise StorageError {
  let _ = self
  let sql = build_select_global_sql(driver.dialect())
  let rows = driver.query(sql, [@driver.SqlValue::Text(key)]) catch {
    err => raise StorageError::Driver(err)
  }
  if rows.length() == 0 {
    None
  } else {
    Some(decode_global_row(rows[0]))
  }
}

///|
/// Upserts a global state value into `_RealDictionary_` inside an active transaction.
pub async fn ERStorage::set_global_value_in_tx(
  self : ERStorage,
  _cap : @kernel.Cap,
  tx : &@driver.TransactionConn,
  key : String,
  val : @driver.SqlValue,
) -> Unit raise StorageError {
  let _ = self
  let sql = build_upsert_global_sql(tx.dialect())
  let _ = tx.execute(sql, encode_global_params(key, val)) catch {
    err => raise StorageError::Driver(err)
  }
}

///|
/// Upserts a global state value into `_RealDictionary_` directly on `driver`.
pub async fn ERStorage::set_global_value(
  self : ERStorage,
  _cap : @kernel.Cap,
  driver : &@driver.DatabaseDriver,
  key : String,
  val : @driver.SqlValue,
) -> Unit raise StorageError {
  let _ = self
  let sql = build_upsert_global_sql(driver.dialect())
  let _ = driver.execute(sql, encode_global_params(key, val)) catch {
    err => raise StorageError::Driver(err)
  }
}
