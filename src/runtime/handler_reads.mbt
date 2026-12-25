// What a function of the application may read through the context it is given. The secret values in
// the rows it has read are noted, so that they are taken out of an error it raises. The contexts that
// only read hold a `HandlerReads` and nothing else to read by; an action, a business transaction and
// a computation, which read between their own writes, note by the same functions.

///|
/// The reads of one function, or of several whose errors are told to the same one.
pub struct HandlerReads {
  priv reader : ReadExecutor
  priv storage : @storage.ERStorage
  /// Those of the dispatch or the transaction, by which its errors are redacted.
  priv secret_values : @secret_values.SecretValues
}

///|
/// For a callback of another package that is called in `tx`. `redact` is for the errors it raises.
pub fn HandlerReads::within(
  _cap : @kernel.Cap,
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
) -> HandlerReads {
  {
    reader: Tx(tx),
    storage,
    secret_values: @secret_values.SecretValues::new(),
  }
}

///|
/// `err` without the secrets that were read.
pub fn HandlerReads::redact(
  self : HandlerReads,
  _cap : @kernel.Cap,
  err : RuntimeError,
) -> RuntimeError {
  redact_runtime_error(err, self.secret_values)
}

///|
pub async fn HandlerReads::find_records(
  self : HandlerReads,
  entity_name : String,
  match_exp : @storage.MatchExp,
  query : @storage.AttributeQuery,
) -> Array[@storage.Record] raise RuntimeError {
  let rows = self.reader.find_records(
    self.storage,
    entity_name,
    match_exp~,
    query~,
  )
  note_rows_read(self.storage, entity_name, rows, self.secret_values)
  rows
}

///|
pub async fn HandlerReads::find_one(
  self : HandlerReads,
  entity_name : String,
  match_exp : @storage.MatchExp,
  query : @storage.AttributeQuery,
) -> @storage.Record? raise RuntimeError {
  let row = self.reader.find_one(self.storage, entity_name, match_exp, query~)
  if row is Some(row) {
    note_rows_read(self.storage, entity_name, [row], self.secret_values)
  }
  row
}

///|
pub async fn HandlerReads::find_relations(
  self : HandlerReads,
  relation_name : String,
  source_id : String?,
  target_id : String?,
) -> Array[@storage.Record] raise RuntimeError {
  let rows = self.reader.find_relations(
    self.storage,
    relation_name,
    source_id~,
    target_id~,
  )
  note_rows_read(self.storage, relation_name, rows, self.secret_values)
  rows
}

///|
/// Of the page its rows are noted, and not its cursor.
async fn HandlerReads::find_page(
  self : HandlerReads,
  entity_name : String,
  match_exp~ : @storage.MatchExp,
  query~ : @storage.AttributeQuery,
  order_by~ : Array[@storage.OrderBy],
  page~ : @storage.PageRequest,
  include_total~ : Bool,
  include_distance_as~ : String?,
  iterative_scan~ : @storage.HnswIterativeScan?,
) -> @storage.PageResult raise RuntimeError {
  let read = self.reader.find_page(
    self.storage,
    entity_name,
    match_exp~,
    query~,
    order_by~,
    page~,
    include_total~,
    include_distance_as~,
    iterative_scan~,
  )
  note_rows_read(self.storage, entity_name, read.items, self.secret_values)
  read
}

///|
/// What it gives is not noted.
async fn HandlerReads::aggregate(
  self : HandlerReads,
  entity_name : String,
  request : @storage.AggregateRequest,
) -> Array[@storage.AggregateRow] raise RuntimeError {
  self.reader.aggregate(self.storage, entity_name, request)
}

///|
async fn HandlerReads::count(
  self : HandlerReads,
  entity_name : String,
  match_exp : @storage.MatchExp,
) -> Int64 raise RuntimeError {
  self.reader.count(self.storage, entity_name, match_exp~)
}

///|
async fn HandlerReads::get_global_value(
  self : HandlerReads,
  key : String,
) -> @driver.SqlValue? raise RuntimeError {
  self.reader.get_global_value(self.storage, key)
}

///|
/// Its secret columns are not in what it gives.
async fn HandlerReads::hydrate_lookups(
  self : HandlerReads,
  records : Array[@storage.Record],
  lookups : Array[@storage.EquiJoinLookupSpec],
) -> Array[@storage.Record] raise RuntimeError {
  self.reader.hydrate_lookups(self.storage, records, lookups)
}

///|
pub async fn HandlerReads::read_external_blob(
  self : HandlerReads,
  descriptor : @storage.ExternalBlobDescriptor,
) -> Bytes raise @storage.ExternalBlobReadError {
  read_noted_blob(
    self.storage,
    (sql, params) => {
      match self.reader {
        Driver(driver) => driver.query(sql, params)
        Tx(tx) => tx.query(sql, params)
      }
    },
    descriptor,
    self.secret_values,
  )
}

///|
/// Whether the descriptor is of a secret column is known only when an error is told: the row it is
/// in may be noted after this, as one that a dispatch has written is. So the content is kept until
/// then, unless the schema has no secret at all.
///
/// `query` asks the database as the other reads of the context do: a content that the transaction
/// itself has written is there for it alone.
async fn read_noted_blob(
  storage : @storage.ERStorage,
  query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow] raise @driver.DriverError,
  descriptor : @storage.ExternalBlobDescriptor,
  out : @secret_values.SecretValues,
) -> Bytes raise @storage.ExternalBlobReadError {
  let content = storage.read_external_blob_by(
    @kernel.Cap::mint(),
    query,
    descriptor,
  )
  if !collect_all_schema_secret_keys(storage.schema).is_empty() {
    // A column of bytes has the descriptor as the bytes of its text, which is not looked into.
    out.add_kept_elsewhere(
      [descriptor.uri, descriptor.to_json_string()],
      content,
    )
  }
  content
}

///|
/// `err`, which kept a context from asking the database, as the error of a driver.
fn as_driver_error(err : RuntimeError) -> @driver.DriverError {
  match err {
    Driver(err) => err
    BusinessTransactionBoundary(message~, ..) => TransactionCapability(message)
    err => TransactionCapability((err : Error).to_string())
  }
}

///|
fn note_rows_read(
  storage : @storage.ERStorage,
  record_name : String,
  rows : Array[@storage.Record],
  out : @secret_values.SecretValues,
) -> Unit {
  let plan = storage.schema.plan()
  let table_map = storage.table_map(@kernel.Cap::mint())
  for row in rows {
    append_record_secret_values(plan, table_map, record_name, row, out)
  }
}
