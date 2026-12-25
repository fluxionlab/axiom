///|
/// Single authoritative transactional state table storing global dictionary,
/// global computation values, and global atomic state.
pub let real_dictionary_table_name : String = "_RealDictionary_"

///|
/// What makes the transactional `_RealDictionary_` 6-column typed state table if it is absent.
fn create_real_dictionary_table_sql(d : @driver.Dialect) -> String {
  let (int_ty, float_ty, bytes_ty) = match d {
    @driver.Dialect::Sqlite => ("INTEGER", "REAL", "BLOB")
    @driver.Dialect::Postgres => ("BIGINT", "DOUBLE PRECISION", "BYTEA")
  }
  let text = text_column_type(d)
  "CREATE TABLE IF NOT EXISTS " +
  d.quote_identifier(real_dictionary_table_name) +
  " (" +
  d.quote_identifier("key") +
  " \{text} PRIMARY KEY, " +
  d.quote_identifier("value_type") +
  " \{text} NOT NULL, " +
  d.quote_identifier("value_int") +
  " " +
  int_ty +
  ", " +
  d.quote_identifier("value_float") +
  " " +
  float_ty +
  ", " +
  d.quote_identifier("value_text") +
  " \{text}, " +
  d.quote_identifier("value_bytes") +
  " " +
  bytes_ty +
  ")"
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
/// Selects the row of a key, or with `or_older` the rows of two keys.
fn build_select_global_sql(
  d : @driver.Dialect,
  for_update~ : Bool = false,
  or_older~ : Bool = false,
) -> String {
  let base = "SELECT " +
    d.quote_identifier("key") +
    ", " +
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
    (if or_older {
      " IN (" + d.placeholder(1) + ", " + d.placeholder(2) + ")"
    } else {
      " = " + d.placeholder(1)
    })
  if for_update {
    base + " FOR UPDATE"
  } else {
    base
  }
}

///|
/// The row stored under `key`. Refuses when the older key format holds a row
/// for the same state, whether or not there is one under `key`.
async fn ERStorage::select_global_row(
  self : ERStorage,
  query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow] raise @driver.DriverError,
  d : @driver.Dialect,
  key : String,
  for_update~ : Bool = false,
) -> @driver.SqlRow? raise StorageError {
  let older = self.admit_key(query, d, key)
  let params = [@driver.SqlValue::Text(key)]
  if older is Some(older_key) {
    params.push(@driver.SqlValue::Text(older_key))
  }
  let rows = query(
    build_select_global_sql(d, for_update~, or_older=older is Some(_)),
    params,
  ) catch {
    err => raise StorageError::Driver(err)
  }
  if older is Some(older_key) {
    for row in rows {
      if row.get("key") != Some(@driver.SqlValue::Text(key)) {
        raise older_format_error(older_key)
      }
    }
  }
  rows.get(0)
}

///|
/// What `encode_value_for_column` refuses for a column of JSON.
fn ERStorage::refuse_deep_global(
  self : ERStorage,
  key : String,
  value : @driver.SqlValue,
) -> Unit raise StorageError {
  if value is Text(text) &&
    self.schema.find_dictionary(key) is Some({ scalar_type: Json, .. }) &&
    @text.json_text_is_too_deep(text) {
    raise StorageError::InvalidRecord(
      "the JSON given for '\{key}' \{@text.too_deep}",
    )
  }
}

///|
/// Stores `val` under `key`. Refuses, storing nothing, when the older key
/// format holds a row for the same state.
async fn ERStorage::upsert_global_row(
  self : ERStorage,
  query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow] raise @driver.DriverError,
  execute : async (String, Array[@driver.SqlValue]) -> @driver.ExecResult raise @driver.DriverError,
  d : @driver.Dialect,
  key : String,
  val : @driver.SqlValue,
) -> Unit raise StorageError {
  self.refuse_deep_global(key, val)
  let older = self.admit_key(query, d, key)
  self.refuse_blob_uri_in_global(key, val)
  let params = encode_global_params(key, val)
  if older is Some(older_key) {
    params.push(@driver.SqlValue::Text(older_key))
  }
  let result = execute(
    build_upsert_global_sql(d, unless_older=older is Some(_)),
    params,
  ) catch {
    err => raise StorageError::Driver(err)
  }
  if older is Some(older_key) && result.rows_affected == 0L {
    raise older_format_error(older_key)
  }
}

///|
/// As `ERStorage::refuse_external_blob_reference`, for an entry of the dictionary. The state a computation keeps for
/// itself may have copies of rows: what it writes from them into a row is looked at there.
fn ERStorage::refuse_blob_uri_in_global(
  self : ERStorage,
  key : String,
  value : @driver.SqlValue,
) -> Unit raise StorageError {
  if !key.has_prefix("__axiom_") {
    self.refuse_external_blob_reference(@kernel.Cap::mint(), key, value)
  }
}

///|
fn build_upsert_global_sql(
  d : @driver.Dialect,
  unless_older~ : Bool = false,
) -> String {
  let columns = [
    ("key", "TEXT"),
    ("value_type", "TEXT"),
    ("value_int", "BIGINT"),
    ("value_float", "DOUBLE PRECISION"),
    ("value_text", "TEXT"),
    ("value_bytes", "BYTEA"),
  ]
  let names = columns.map(c => d.quote_identifier(c.0))
  let values = columns.mapi((i, c) => {
    match d {
      // A parameter of a SELECT takes no type from the column it goes to.
      @driver.Dialect::Postgres if unless_older =>
        "CAST(" + d.placeholder(i + 1) + " AS " + c.1 + ")"
      _ => d.placeholder(i + 1)
    }
  })
  let source = if unless_older {
    "SELECT " +
    values.join(", ") +
    " WHERE " +
    no_older_row_sql(d, d.placeholder(values.length() + 1))
  } else {
    "VALUES (" + values.join(", ") + ")"
  }
  "INSERT INTO " +
  d.quote_identifier(real_dictionary_table_name) +
  " (" +
  names.join(", ") +
  ") " +
  source +
  " ON CONFLICT (" +
  names[0] +
  ") DO UPDATE SET " +
  names[1:].to_owned().map(n => n + " = excluded." + n).join(", ")
}

///|
fn build_ensure_global_placeholder_sql(
  d : @driver.Dialect,
  unless_older~ : Bool,
) -> String {
  let k = d.quote_identifier("key")
  "INSERT INTO " +
  d.quote_identifier(real_dictionary_table_name) +
  " (" +
  k +
  ", " +
  d.quote_identifier("value_type") +
  ") SELECT " +
  d.placeholder(1) +
  ", 'null' WHERE " +
  (if unless_older { no_older_row_sql(d, d.placeholder(2)) } else { "1 = 1" }) +
  " ON CONFLICT (" +
  k +
  ") DO NOTHING"
}

///|
/// Stores `val` under `key` unless there is a row, and says whether it did.
async fn insert_global_row(
  tx : &@driver.TransactionConn,
  key : String,
  val : @driver.SqlValue,
) -> Bool raise StorageError {
  let d = tx.dialect()
  let columns = [
    "key", "value_type", "value_int", "value_float", "value_text", "value_bytes",
  ]
  let inserted = tx.query(
    "INSERT INTO " +
    d.quote_identifier(real_dictionary_table_name) +
    " (" +
    columns.map(c => d.quote_identifier(c)).join(", ") +
    ") VALUES (" +
    columns.mapi((i, _) => d.placeholder(i + 1)).join(", ") +
    ") ON CONFLICT (" +
    d.quote_identifier("key") +
    ") DO NOTHING RETURNING " +
    d.quote_identifier("key"),
    encode_global_params(key, val),
  ) catch {
    err => raise StorageError::Driver(err)
  }
  !inserted.is_empty()
}

///|
/// Acquires an exclusive row lock (`FOR UPDATE` on PostgreSQL) on a `_RealDictionary_`
/// key inside an active transaction. When the key does not yet exist on PostgreSQL,
/// idempotently inserts a `'null'` placeholder row (`ON CONFLICT ("key") DO NOTHING`)
/// before locking with `SELECT ... FOR UPDATE` so concurrent transactions serialize
/// cleanly even on initial creation.
///
/// It is for the state computations keep: the placeholder would take the place of the default a
/// dictionary declares.
pub async fn ERStorage::lock_global_key_in_tx(
  self : ERStorage,
  _cap : @kernel.Cap,
  tx : &@driver.TransactionConn,
  key : String,
) -> @driver.SqlValue? raise StorageError {
  let d = tx.dialect()
  if d == @driver.Dialect::Postgres {
    let older = self.admit_key(
      async fn(sql, params) raise @driver.DriverError { tx.query(sql, params) },
      d,
      key,
    )
    let params = [@driver.SqlValue::Text(key)]
    if older is Some(older_key) {
      params.push(@driver.SqlValue::Text(older_key))
    }
    let _ = tx.execute(
      build_ensure_global_placeholder_sql(d, unless_older=older is Some(_)),
      params,
    ) catch {
      err => raise StorageError::Driver(err)
    }
    self
    .select_global_row(
      async fn(sql, params) raise @driver.DriverError { tx.query(sql, params) },
      d,
      key,
      for_update=true,
    )
    .map(decode_global_row)
  } else {
    self.get_global_value_in_tx(tx, key)
  }
}

///|
/// What the dictionary `key` has while nothing is stored under it: the default it declares. `None`
/// for a dictionary that a computation gives its value, and for the state computations keep.
fn ERStorage::default_of_global(
  self : ERStorage,
  key : String,
) -> @driver.SqlValue? {
  self.dictionary_defaults.get(key)
}

///|
/// The default the dictionary declares, as a value of its type is stored, and what kind of value
/// that is. `None` without a default.
pub fn dictionary_default(
  dictionary : @core.RealDictionary,
) -> (@driver.SqlValue?, ColumnLogicalKind) {
  let (_, _, kind) = sql_types_and_kind(Scalar(dictionary.scalar_type))
  let value = match dictionary.default_value {
    // There is no column that would take the text of a string for JSON, or a list.
    Some(Literal(literal)) if kind == Json || dictionary.collection =>
      Some(@driver.SqlValue::Text(@text.json_text(literal.to_json())))
    default_value => default_sql_value(default_value, kind)
  }
  (value, kind)
}

///|
/// The defaults that `ERStorage::default_of_global` gives.
fn dictionary_defaults(schema : @core.Schema) -> Map[String, @driver.SqlValue] {
  let defaults : Map[String, @driver.SqlValue] = Map([])
  for dictionary in schema.dictionaries {
    if dictionary_default(dictionary).0 is Some(value) {
      defaults[dictionary.name] = value
    }
  }
  for binding in schema.resolved_bindings() {
    if binding.target is Global(name) {
      defaults.remove(name)
    }
  }
  defaults
}

///|
/// Reads a global state value from `_RealDictionary_` inside an active transaction: what is stored
/// under `key`, a null included, or else the default of the dictionary.
pub async fn ERStorage::get_global_value_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  key : String,
) -> @driver.SqlValue? raise StorageError {
  let row = self.select_global_row(
    async fn(sql, params) raise @driver.DriverError { tx.query(sql, params) },
    tx.dialect(),
    key,
  )
  match row {
    Some(row) => Some(decode_global_row(row))
    None => self.default_of_global(key)
  }
}

///|
/// Reads a global state value from `_RealDictionary_` directly on `driver`, as
/// `get_global_value_in_tx` does.
pub async fn ERStorage::get_global_value(
  self : ERStorage,
  driver : &@driver.DatabaseDriver,
  key : String,
) -> @driver.SqlValue? raise StorageError {
  let row = self.select_global_row(
    async fn(sql, params) raise @driver.DriverError {
      driver.query(sql, params)
    },
    driver.dialect(),
    key,
  )
  match row {
    Some(row) => Some(decode_global_row(row))
    None => self.default_of_global(key)
  }
}

///|
/// Gives the dictionary entry `key` the value `value` inside the transaction
/// and returns the event of the change; when that is its value already, writes
/// nothing and returns `None`.
pub async fn ERStorage::change_global_value_in_tx(
  self : ERStorage,
  cap : @kernel.Cap,
  tx : &@driver.TransactionConn,
  key : String,
  value : @driver.SqlValue,
) -> RecordMutationEvent? raise StorageError {
  let old_value = self.get_global_value_in_tx(tx, key)
  if old_value == Some(value) {
    return None
  }
  self.set_global_value_in_tx(cap, tx, key, value)
  global_change_event(key, old_value, value)
}

///|
/// The event of the dictionary entry `key` going from `old_value`, `None` where
/// it had no value, to `value`; `None` when that is no change. The one place that
/// says what a change of a global value is, so every writer of one propagates alike.
fn global_change_event(
  key : String,
  old_value : @driver.SqlValue?,
  value : @driver.SqlValue,
) -> RecordMutationEvent? {
  if old_value == Some(value) {
    return None
  }
  let entry = fn(v : @driver.SqlValue) {
    Record::new(
      fields=Map([("key", @driver.SqlValue::Text(key)), ("value", v)]),
    )
  }
  Some(
    RecordMutationEvent::new(
      kind=if old_value is None {
        @core.MutationEventKind::Create
      } else {
        @core.MutationEventKind::Update
      },
      record_name=real_dictionary_table_name,
      record_id=key,
      record=Some(entry(value)),
      old_record=old_value.map(entry),
      changed_keys=["value"],
    ),
  )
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
  self.upsert_global_row(
    async fn(sql, params) raise @driver.DriverError { tx.query(sql, params) },
    async fn(sql, params) raise @driver.DriverError { tx.execute(sql, params) },
    tx.dialect(),
    key,
    val,
  )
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
  self.upsert_global_row(
    async fn(sql, params) raise @driver.DriverError {
      driver.query(sql, params)
    },
    async fn(sql, params) raise @driver.DriverError {
      driver.execute(sql, params)
    },
    driver.dialect(),
    key,
    val,
  )
}
