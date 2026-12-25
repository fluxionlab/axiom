///|
/// The contents kept outside the database, one row for each. The row is written in the transaction
/// that writes the content into a record, and has the content until it has been given to the
/// external store. It goes when the content has been deleted there.
let external_blob_table_name : String = "_ExternalBlob_"

///|
/// The columns in which a row has ever referred to an external content, by table and column. They
/// are what is searched before a content is deleted, whatever the model of the process that does
/// it: it may be an older or a newer one than that of the process which wrote the row. The columns of
/// the queues are there too (`external_blob_queue_statements`).
let external_blob_place_table_name : String = "_ExternalBlobPlace_"

///|
/// The index of `_ExternalBlob_` that finds what is left to do.
let external_blob_due_index_name : String = "idx_ExternalBlob_due"

///|
/// The content is in the row, and is still to be given to the external store.
let blob_waiting : String = "waiting"

///|
/// The external store has the content.
let blob_stored : String = "stored"

///|
/// The content is being deleted from the external store: nothing may refer to it any more.
let blob_deleting : String = "deleting"

///|
/// How long one try at the external store has the content for itself. Another one follows then, as
/// the process of the first may have ended.
let blob_try_ms : Int64 = 300_000L

///|
/// The longest wait before what failed, or what a queue still refers to, is looked at again.
let longest_blob_wait_ms : Int64 = 3_600_000L

///|
/// The number of random digits, of 16, at the end of a URI.
let blob_uri_digits : Int32 = 32

///|
/// What the external store has refused.
#derive(Eq, Debug)
pub(all) struct ExternalBlobFailure {
  uri : String
  /// Whether it was to be deleted there, and not to be given to it
  deleting : Bool
  message : String
}

///|
/// What one round of work on the contents kept outside the database has done, and what it left.
#derive(Eq, Debug)
pub(all) struct ExternalBlobReport {
  /// Contents given to the external store.
  uploaded : Int32
  /// Contents deleted from it.
  deleted : Int32
  /// Contents that are still to be given to the store or to be deleted from it: a later round tries
  /// them again.
  left : Int64
  /// Those of them that failed in this round.
  errors : Array[ExternalBlobFailure]
  /// Why nothing that rows have let go of is deleted: the queues in the database of which it is not
  /// known where their entries refer to contents, and what to do. Contents are given to the store all
  /// the same, and what was erased is deleted.
  queues_not_known : Array[String]
}

///|
pub fn ExternalBlobReport::empty() -> ExternalBlobReport {
  { uploaded: 0, deleted: 0, left: 0L, errors: [], queues_not_known: [], }
}

///|
/// What makes `_ExternalBlob_` and its index if they are absent.
fn create_external_blob_table_statements(
  dialect : @driver.Dialect,
) -> Array[String] {
  let (bytes, integer) = match dialect {
    Sqlite => ("BLOB", "INTEGER")
    Postgres => ("BYTEA", "BIGINT")
  }
  let text = text_column_type(dialect)
  [
    "CREATE TABLE IF NOT EXISTS \"\{external_blob_table_name}\" (" +
    "\"uri\" \{text} PRIMARY KEY, \"state\" \{text} NOT NULL, \"content\" \{bytes}, " +
    "\"sha256\" \{text} NOT NULL, \"byte_length\" \{integer} NOT NULL, " +
    // Whether it is to be found out if a row refers to it: 1 where a row has let go of it, or none
    // was seen to have it yet, and 2 where an erasure has had a row let go of it
    "\"let_go\" \{integer} NOT NULL DEFAULT 1, " +
    // Whether the payload of an event has ever referred to it
    "\"in_event\" \{integer} NOT NULL DEFAULT 0, " +
    "\"tries\" \{integer} NOT NULL DEFAULT 0, \"due_ms\" \{integer} NOT NULL DEFAULT 0)",
    "CREATE INDEX IF NOT EXISTS \"\{external_blob_due_index_name}\" ON \"\{external_blob_table_name}\" " +
    "(\"due_ms\") WHERE \{blob_to_do}",
  ]
}

///|
fn create_blob_place_table_sql(dialect : @driver.Dialect) -> String {
  let integer = match dialect {
    Sqlite => "INTEGER"
    Postgres => "BIGINT"
  }
  let text = text_column_type(dialect)
  "CREATE TABLE IF NOT EXISTS \"\{external_blob_place_table_name}\" (" +
  "\"table_name\" \{text} NOT NULL, \"column_name\" \{text} NOT NULL, " +
  "\"in_event\" \{integer} NOT NULL, \"in_bytes\" \{integer} NOT NULL, " +
  // Of a queue alone (`BlobPlace::finished`), with commas between them
  "\"finished\" \{text}, PRIMARY KEY (\"table_name\", \"column_name\"))"
}

///|
/// What notes in the database that the entries of the queue in `table` may refer to external contents
/// in `columns`, until the "status" of an entry is one of `finished`. A content is not deleted while
/// an entry refers to it, whatever process does the work, and whether or not it knows the queue. To
/// be executed with what makes `table`, as often as that is. A queue of the application can be noted
/// so too: a table or a view, with these columns and a "status". One of the statements reads them, so
/// that a name that is not there is refused, and nothing noted.
pub fn external_blob_queue_statements(
  dialect : @driver.Dialect,
  table : String,
  columns : ArrayView[String],
  finished~ : ArrayView[String],
) -> Array[String] {
  let text = sql_text_literal
  let read = ["status", ..columns].map(column => {
    "\"queue\".\{dialect.quote_identifier(column)}"
  })
  let rows = columns.map(column => {
    "(\{text(table)}, \{text(column)}, 0, 0, \{text(finished.join(","))})"
  })
  [
    create_blob_place_table_sql(dialect),
    "SELECT \{read.join(", ")} FROM \{dialect.quote_identifier(table)} AS \"queue\" WHERE 1 = 0",
    // Nothing is written, and no row locked, where it is noted already.
    "INSERT INTO \"\{external_blob_place_table_name}\" " +
    "(\"table_name\", \"column_name\", \"in_event\", \"in_bytes\", \"finished\") " +
    "SELECT * FROM (VALUES \{rows.join(", ")}) AS \"new\" WHERE NOT EXISTS (" +
    "SELECT 1 FROM \"\{external_blob_place_table_name}\" AS \"old\" WHERE \"old\".\"table_name\" = \"new\".\"column1\" " +
    "AND \"old\".\"column_name\" = \"new\".\"column2\" AND \"old\".\"finished\" = \"new\".\"column5\") " +
    "ON CONFLICT (\"table_name\", \"column_name\") DO UPDATE SET \"finished\" = excluded.\"finished\"",
  ]
}

///|
fn sql_text_literal(text : String) -> String {
  "'\{text.replace_all(old="'", new="''")}'"
}

///|
/// Of the rows of `_ExternalBlob_`, those with something left to do.
let blob_to_do : String = "(\"state\" <> 'stored' OR \"let_go\" > 0)"

///|
/// The URIs in `text` that the framework has made for contents outside the database, each once.
pub fn external_blob_uris_in(text : String) -> Array[String] {
  uris_in(text, external_blob_uri_prefix, blob_uri_digits)
}

///|
/// What is in `text` of `prefix` and just so many hexadecimal digits, each once.
fn uris_in(text : String, prefix : String, length : Int32) -> Array[String] {
  let found : Array[String] = []
  let mut rest = text[:]
  while rest.find(prefix) is Some(at) {
    rest = rest[at + prefix.length():]
    let digits = StringBuilder()
    for c in rest {
      guard c is ('0'..<='9' | 'a'..<='f') else { break }
      digits.write_char(c)
    }
    let digits = digits.to_string()
    let uri = prefix + digits
    if digits.length() == length && !found.contains(uri) {
      found.push(uri)
    }
  }
  found
}

///|
/// Which of the external contents whose URIs are `uris` (placeholders) the texts in `column` of
/// `table` refer to: what to read, as "held", up to the conditions on the row, which follow after an
/// `AND`. Both are quoted already. A text may refer to several, anywhere in it. Each is read once,
/// however many `uris` there are: it is taken apart where a URI begins.
pub fn external_blob_uris_held_sql(
  dialect : @driver.Dialect,
  table : String,
  column : String,
  uris : String,
) -> String {
  let prefix = "'\{external_blob_uri_prefix}'"
  let text = "\{table}.\{column}"
  let (parts, digits) = match dialect {
    Postgres =>
      (
        "unnest(string_to_array(CASE WHEN position(\{prefix} IN \{text}) > 0 THEN \{text} END, \{prefix}))",
        "left(\"part\".\"value\", \{blob_uri_digits})",
      )
    // It has no function that takes a text apart, but one for the items of a list.
    Sqlite =>
      (
        "json_each('[' || replace(json_quote(CASE WHEN instr(\{text}, \{prefix}) > 0 THEN \{text} END), \{prefix}, '\",\"') || ']')",
        "substr(\"part\".\"value\", 1, \{blob_uri_digits})",
      )
  }
  let part = if dialect == Postgres {
    "\"part\"(\"value\")"
  } else {
    "\"part\""
  }
  "SELECT DISTINCT \{prefix} || \{digits} AS \"held\" FROM \{table}, \{parts} AS \{part} " +
  "WHERE \{prefix} || \{digits} IN (\{uris})"
}

///|
fn blob_uris_of_value(value : @driver.SqlValue) -> Array[String] {
  match value {
    Text(text) => external_blob_uris_in(text)
    Bytes(bytes) =>
      external_blob_uris_in(utf8_decode_bytes(bytes).unwrap_or(""))
    _ => []
  }
}

///|
/// The URIs of the external contents that `record` refers to.
fn blob_uris_of(
  record : Record?,
  of_value : (@driver.SqlValue) -> Array[String],
) -> Array[String] {
  let found : Array[String] = []
  if record is Some(record) {
    for _, value in record.fields {
      for uri in of_value(value) {
        if !found.contains(uri) {
          found.push(uri)
        }
      }
    }
  }
  found
}

///|
/// The URIs that `events` have taken out of a row (`old`), or put into one.
fn blob_uris_moved(
  events : ArrayView[RecordMutationEvent],
  old~ : Bool,
  of_value~ : (@driver.SqlValue) -> Array[String] = blob_uris_of_value,
) -> Array[String] {
  let moved : Array[String] = []
  for event in events {
    let (of, without) = if old {
      (event.old_record, event.record)
    } else {
      (event.record, event.old_record)
    }
    let uris = blob_uris_of(of, of_value)
    if uris.is_empty() {
      continue
    }
    let without = blob_uris_of(without, of_value)
    for uri in uris {
      if !without.contains(uri) && !moved.contains(uri) {
        moved.push(uri)
      }
    }
  }
  moved
}

///|
/// The URIs of the external contents that rows have let go of by `events`: deleted with the row, or
/// replaced in it. Other rows may still refer to them. Those that an earlier version has kept are
/// among them (`is_earlier_blob_uri`).
pub fn external_blobs_let_go(
  events : ArrayView[RecordMutationEvent],
) -> Array[String] {
  [
    ..blob_uris_moved(events, old=true),
    ..blob_uris_moved(events, old=true, of_value=earlier_blob_uris_of_value),
  ]
}

///|
/// What the URIs of an earlier version begin with. The digest of the content follows, so that rows
/// with the same content have the same one. They are not in `_ExternalBlob_`: the framework reads
/// them, and does not delete them.
let earlier_blob_uri_prefix : String = external_blob_uri_prefix + "sha256/"

///|
/// Whether an earlier version has kept the content of `uri`, which the framework does not delete.
pub fn is_earlier_blob_uri(uri : String) -> Bool {
  uri.has_prefix(earlier_blob_uri_prefix)
}

///|
/// Whether a row has the content of an earlier version in `column` already. One with the same content
/// has the same URI, so it need not be the row that is written. It is read through the whole table.
/// What says another digest than its URI has not been read from a row.
async fn ERStorage::has_earlier_blob_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  physical_name : String,
  column : ColumnMapping,
  descriptor : ExternalBlobDescriptor,
) -> Bool raise StorageError {
  let uri = descriptor.uri
  if uri != earlier_blob_uri_prefix + descriptor.sha256 {
    return false
  }
  guard self.table_of(physical_name) is Some(table) else { return false }
  let name = self.dialect.quote_identifier(column.column_name)
  let at = self.dialect.placeholder(1)
  let is_in = match (column.logical_kind is Bytes, self.dialect) {
    (true, Postgres) => "position(\{at} IN \{name}) > 0"
    (true, Sqlite) => "instr(\{name}, \{at}) > 0"
    (false, Postgres) => "position(\{at} IN \{name}::text) > 0"
    (false, Sqlite) => "instr(CAST(\{name} AS TEXT), \{at}) > 0"
  }
  let uri = if column.logical_kind is Bytes {
    @driver.SqlValue::Bytes(utf8_encode_string(uri))
  } else {
    Text(uri)
  }
  let rows = tx.query(
    "SELECT 1 AS \"n\" FROM \{self.dialect.quote_identifier(table)} WHERE \{is_in} LIMIT 1",
    [uri],
  ) catch {
    err => raise StorageError::Driver(err)
  }
  !rows.is_empty()
}

///|
fn earlier_blob_uris_of_value(value : @driver.SqlValue) -> Array[String] {
  let text = match value {
    Text(text) => text
    Bytes(bytes) => utf8_decode_bytes(bytes).unwrap_or("")
    _ => ""
  }
  uris_in(text, earlier_blob_uri_prefix, 64)
}

///|
/// The URIs of the external contents that rows have come to refer to by `events`.
pub fn external_blobs_referred_to(
  events : ArrayView[RecordMutationEvent],
) -> Array[String] {
  blob_uris_moved(events, old=false)
}

///|
/// Runs `write`, and notes in `_ExternalBlob_` which contents rows have come to refer to, and which
/// they have let go of, by its events.
///
/// A content is taken for let go of until a row is seen to have it, so that one that was kept for a
/// write that then changed nothing does not stay.
async fn[T] ERStorage::noting_blobs(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  events : Array[RecordMutationEvent],
  write : async () -> T raise StorageError,
) -> T raise StorageError {
  if self.blob_store is None {
    return write()
  }
  let before = events.length()
  let written = write()
  let events = events[before:]
  let in_payloads : Array[String] = []
  for event in events {
    if self.is_event_table(event.record_name) &&
      event.record is Some(record) &&
      record.get(event_payload_property) is Some(payload) {
      in_payloads.append(blob_uris_of_value(payload))
    }
  }
  self.set_on_blobs(tx, in_payloads, "\"in_event\" = 1")
  self.set_on_blobs(tx, external_blobs_referred_to(events), "\"let_go\" = 0")
  self.set_on_blobs(
    tx,
    external_blobs_let_go(events),
    "\"let_go\" = CASE WHEN \"let_go\" = 2 THEN 2 ELSE 1 END",
  )
  written
}

///|
/// Notes that an erasure has had rows let go of `uris` in this transaction. They are deleted unless
/// another row refers to them: what a queue still refers to is not asked, or an entry that nobody
/// ever does would keep what was to be erased.
pub async fn ERStorage::note_external_blobs_erased_in_tx(
  self : ERStorage,
  _cap : @kernel.Cap,
  tx : &@driver.TransactionConn,
  uris : Array[String],
) -> Unit raise StorageError {
  if self.blob_store is Some(_) {
    self.set_on_blobs(
      tx, uris, "\"let_go\" = CASE WHEN \"let_go\" = 1 THEN 2 ELSE \"let_go\" END",
    )
  }
}

///|
async fn ERStorage::set_on_blobs(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  uris : Array[String],
  change : String,
) -> Unit raise StorageError {
  for some in chunk_strings(uris, 200) {
    let params : Array[@driver.SqlValue] = []
    let uris = self.placeholders(some, params)
    ignore(
      tx.execute(
        "UPDATE \"\{external_blob_table_name}\" SET \{change} WHERE \"uri\" IN (\{uris})",
        params,
      ),
    ) catch {
      err => raise StorageError::Driver(err)
    }
  }
}

///|
/// The property of an event that has the payload.
let event_payload_property : String = "payload_json"

///|
/// Whether the rows of `record_name` are events, whose payload may refer to external contents.
fn ERStorage::is_event_table(self : ERStorage, record_name : String) -> Bool {
  record_name == @core.interaction_event_entity_name ||
  self.schema.interactions
  .iter()
  .any(interaction => interaction.event_entity_name == record_name) ||
  self.schema.event_sources
  .iter()
  .any(source => source.entity_name == record_name)
}

///|
/// Refuses a `value` that refers to an external content in a `field` that is not declared
/// `ExternalBlobRef`: nobody looks for references there before a content is deleted.
pub fn ERStorage::refuse_external_blob_reference(
  self : ERStorage,
  _cap : @kernel.Cap,
  field : String,
  value : @driver.SqlValue,
) -> Unit raise StorageError {
  if self.blob_store is Some(_) && blob_uris_told_by(value) is [uri, ..] {
    raise StorageError::InvalidRecord(
      "'\{field}' is not declared ExternalBlobRef and cannot refer to the external content '\{uri}', which would be deleted all the same",
    )
  }
}

///|
/// Adds `texts` to `params`, and gives their places in the statement.
fn ERStorage::placeholders(
  self : ERStorage,
  texts : ArrayView[String],
  params : Array[@driver.SqlValue],
) -> String {
  texts
  .map(text => {
    params.push(Text(text))
    self.dialect.placeholder(params.length())
  })
  .join(", ")
}

///|
/// Keeps `content` outside the database, and gives what stands for it in a row. It is given to the
/// external store after the transaction has committed; until then it is in `_ExternalBlob_`, so that
/// nothing is left in the store by a transaction that is taken back.
///
/// The URI is random: it tells nothing of the content or of the row, and two writes of the same
/// content have one each.
pub async fn ERStorage::keep_external_blob_in_tx(
  self : ERStorage,
  _cap : @kernel.Cap,
  tx : &@driver.TransactionConn,
  content : Bytes,
) -> ExternalBlobDescriptor raise StorageError {
  let random = match self.dialect {
    Sqlite => "lower(hex(randomblob(16)))"
    Postgres => "replace(gen_random_uuid()::text, '-', '')"
  }
  let sha256 = sha256_bytes_hex(content)
  let byte_length = content.length()
  let params : Array[@driver.SqlValue] = [
    Text(external_blob_uri_prefix),
    Text(blob_waiting),
    Bytes(content),
    Text(sha256),
    Int(byte_length.to_int64()),
  ]
  let at = i => self.dialect.placeholder(i)
  let rows = tx.query(
    "INSERT INTO \"\{external_blob_table_name}\" (\"uri\", \"state\", \"content\", \"sha256\", \"byte_length\") " +
    "VALUES (\{at(1)} || \{random}, \{at(2)}, \{at(3)}, \{at(4)}, \{at(5)}) RETURNING \"uri\"",
    params,
  ) catch {
    err => raise StorageError::Driver(err)
  }
  guard rows is [row] && row.get("uri") is Some(Text(uri)) else {
    raise StorageError::InvalidRecord("no row of \{external_blob_table_name}")
  }
  { uri, sha256, byte_length, }
}

///|
/// Lets another row refer to what `descriptor` stands for. The row of `_ExternalBlob_` is locked
/// until the transaction ends, so that the content is not deleted before the new reference can be
/// seen; what is gone, or was never kept here, is refused.
pub async fn ERStorage::refer_to_external_blob_in_tx(
  self : ERStorage,
  _cap : @kernel.Cap,
  tx : &@driver.TransactionConn,
  descriptor : ExternalBlobDescriptor,
) -> Unit raise StorageError {
  let rows = tx.query(
    "UPDATE \"\{external_blob_table_name}\" SET \"uri\" = \"uri\" WHERE \"uri\" = \{self.dialect.placeholder(1)} " +
    "RETURNING \"state\", \"sha256\", \"byte_length\"",
    [Text(descriptor.uri)],
  ) catch {
    err => raise StorageError::Driver(err)
  }
  if rows is [row] &&
    row.get("sha256") == Some(Text(descriptor.sha256)) &&
    row.get("byte_length") == Some(Int(descriptor.byte_length.to_int64())) {
    if row.get("state") != Some(Text(blob_deleting)) {
      return
    }
    // The row it was read from has just let go of it: a new attempt reads what is there now.
    raise StorageError::Driver(
      RetryableConflict(
        sqlstate=None,
        message="the external content '\{descriptor.uri}' is being deleted",
      ),
    )
  }
  raise StorageError::InvalidRecord(
    "there is no external content '\{descriptor.uri}' to refer to (any more, if it was read from a row that has since been deleted): write the content itself, or read the row again",
  )
}

///|
/// What `_ExternalBlob_` has of a content.
priv enum NotedBlob {
  /// It has not been given to the external store yet.
  Waiting(Bytes)
  /// It is being deleted.
  Deleting
  /// It is in the external store, or was never noted.
  Elsewhere
}

///|
async fn ERStorage::noted_external_blob(
  self : ERStorage,
  query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow] raise @driver.DriverError,
  uri : String,
) -> NotedBlob raise StorageError {
  let rows = query(
    "SELECT \"state\", \"content\" FROM \"\{external_blob_table_name}\" WHERE \"uri\" = \{self.dialect.placeholder(1)}",
    [Text(uri)],
  ) catch {
    err => raise StorageError::Driver(err)
  }
  guard rows is [row] else { return Elsewhere }
  if row.get("state") == Some(Text(blob_deleting)) {
    return Deleting
  }
  if row.get("content") is Some(Bytes(content)) {
    Waiting(content)
  } else {
    Elsewhere
  }
}

///|
/// A column in which a row has referred to an external content (`_ExternalBlobPlace_`).
priv struct BlobPlace {
  table : String
  column : String
  /// In the payload of an event a reference is a part of the text.
  in_event : Bool
  in_bytes : Bool
  /// The table is that of a queue: an entry refers to nothing any more when its "status" is one of
  /// these.
  finished : Array[String]?
}

///|
/// The table that has the rows of `physical_name`, an entity or a relation of the table map.
fn ERStorage::table_of(self : ERStorage, physical_name : String) -> String? {
  if self.table_map.get_entity(physical_name) is Some(mapping) {
    return Some(mapping.table_name)
  }
  if self.table_map.get_relation(physical_name) is Some(relation) &&
    relation_as_entity_mapping(relation) is Some(mapping) {
    return Some(mapping.table_name)
  }
  None
}

///|
/// Notes that rows of `physical_name` refer to external contents in `column`, before one does.
async fn ERStorage::note_blob_place_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  physical_name : String,
  column : ColumnMapping,
  in_event~ : Bool,
) -> Unit raise StorageError {
  // To go on without it would be to delete what it refers to.
  guard self.table_of(physical_name) is Some(table) else {
    raise StorageError::UnknownEntity(physical_name)
  }
  let flag = (on : Bool) => @driver.SqlValue::Int(if on { 1L } else { 0L })
  let at = i => self.dialect.placeholder(i)
  ignore(
    tx.execute(
      "INSERT INTO \"\{external_blob_place_table_name}\" (\"table_name\", \"column_name\", \"in_event\", \"in_bytes\") " +
      "VALUES (\{at(1)}, \{at(2)}, \{at(3)}, \{at(4)}) ON CONFLICT DO NOTHING",
      [
        Text(table),
        Text(column.column_name),
        flag(in_event),
        flag(column.logical_kind is Bytes),
      ],
    ),
  ) catch {
    err => raise StorageError::Driver(err)
  }
}

///|
/// The columns noted by `note_blob_place_in_tx`: of `table` alone, or of all tables.
async fn ERStorage::blob_places_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  table? : String,
) -> Array[BlobPlace] raise StorageError {
  let (of, params) : (String, Array[@driver.SqlValue]) = match table {
    Some(table) =>
      (" WHERE \"table_name\" = \{self.dialect.placeholder(1)}", [Text(table)])
    None => ("", [])
  }
  let rows = tx.query(
    "SELECT * FROM \"\{external_blob_place_table_name}\"\{of} ORDER BY \"table_name\", \"column_name\"",
    params,
  ) catch {
    err => raise StorageError::Driver(err)
  }
  rows.map(row => {
    guard row.get("table_name") is Some(Text(table)) &&
      row.get("column_name") is Some(Text(column)) else {
      raise StorageError::InvalidRecord(
        "a row of \{external_blob_place_table_name} names no column",
      )
    }
    {
      table,
      column,
      in_event: row.get("in_event") == Some(Int(1L)),
      in_bytes: row.get("in_bytes") == Some(Int(1L)),
      finished: match row.get("finished") {
        Some(Text(finished)) =>
          Some(finished.split(",").map(status => status.to_owned()).collect())
        _ => None
      },
    }
  })
}

///|
/// Forgets the columns of `table`, which is dropped in the same transaction.
pub async fn ERStorage::forget_external_blob_places_in_tx(
  self : ERStorage,
  _cap : @kernel.Cap,
  tx : &@driver.TransactionConn,
  table : String,
) -> Unit raise StorageError {
  ignore(
    tx.execute(
      "DELETE FROM \"\{external_blob_place_table_name}\" WHERE \"table_name\" = \{self.dialect.placeholder(1)}",
      [Text(table)],
    ),
  ) catch {
    err => raise StorageError::Driver(err)
  }
}

///|
/// Whether a row of `table` refers to an external content in `column`.
pub async fn ERStorage::column_refers_to_external_blobs_in_tx(
  self : ERStorage,
  _cap : @kernel.Cap,
  tx : &@driver.TransactionConn,
  table : String,
  column : String,
) -> Bool raise StorageError {
  for place in self.blob_places_in_tx(tx, table~) {
    if place.column == column {
      let rows = tx.query(
        "SELECT 1 AS \"one\" FROM \{self.dialect.quote_identifier(table)} WHERE \{self.blob_uri_at(place)} > 0 LIMIT 1",
        [],
      ) catch {
        err => raise StorageError::Driver(err)
      }
      return !rows.is_empty()
    }
  }
  false
}

///|
/// Where the first reference begins in the column of `place`, in SQL: 0 is nowhere.
fn ERStorage::blob_uri_at(self : ERStorage, place : BlobPlace) -> String {
  let column = self.dialect.quote_identifier(place.column)
  let prefix = "'\{external_blob_uri_prefix}'"
  match (place.in_bytes, self.dialect) {
    (true, Postgres) => "position(\{prefix}::bytea IN \{column})"
    (true, Sqlite) => "instr(\{column}, CAST(\{prefix} AS BLOB))"
    (false, Postgres) => "position(\{prefix} IN \{column}::text)"
    (false, Sqlite) => "instr(CAST(\{column} AS TEXT), \{prefix})"
  }
}

///|
/// Whether a row of `entity_name` may refer to an external content.
pub fn ERStorage::may_refer_to_external_blobs(
  self : ERStorage,
  _cap : @kernel.Cap,
  entity_name : String,
) -> Bool {
  guard self.blob_store is Some(_) else { return false }
  let table_of = name => {
    let (mapping, _) = self.resolve_entity_target(name)
    mapping.table_name
  }
  try {
    let table = table_of(entity_name)
    self.is_event_table(entity_name) ||
    self.schema.plan().record_plans
    .iter()
    .any(plan => {
      !plan.is_relation &&
      !plan.external_blob_columns.is_empty() &&
      table_of(plan.record_name) == table
    })
  } catch {
    _ => true
  }
}

///|
/// Those of `uris` that a row refers to. `in_events` are those that the payload of an event may
/// refer to.
async fn ERStorage::blobs_referred_to_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  uris : Array[String],
  in_events : Array[String],
) -> Array[String] raise StorageError {
  let found : Array[String] = []
  let length = external_blob_uri_prefix.length() + blob_uri_digits
  for place in self.blob_places_in_tx(tx) {
    if place.finished is Some(_) {
      continue
    }
    let asked = if place.in_event { in_events } else { uris }
    if asked.is_empty() {
      continue
    }
    let params : Array[@driver.SqlValue] = []
    let table = self.dialect.quote_identifier(place.table)
    let column = self.dialect.quote_identifier(place.column)
    let sql = if place.in_event {
      // There may be several in one payload.
      external_blob_uris_held_sql(
        self.dialect,
        table,
        column,
        self.placeholders(asked, params),
      )
    } else {
      // What stands for a content has one
      let from = self.blob_uri_at(place)
      let uri = match (place.in_bytes, self.dialect) {
        (true, Postgres) =>
          "encode(substring(\{column} FROM \{from} FOR \{length}), 'escape')"
        (true, Sqlite) => "CAST(substr(\{column}, \{from}, \{length}) AS TEXT)"
        (false, Postgres) => "substr(\{column}::text, \{from}, \{length})"
        (false, Sqlite) => "substr(CAST(\{column} AS TEXT), \{from}, \{length})"
      }
      "SELECT DISTINCT \{uri} AS \"held\" FROM \{table} WHERE \{uri} IN (\{self.placeholders(asked, params)})"
    }
    let rows = tx.query(sql, params) catch {
      err => raise StorageError::Driver(err)
    }
    for row in rows {
      for uri in blob_uris_of_value(row.get("held").unwrap_or(Null)) {
        if asked.contains(uri) && !found.contains(uri) {
          found.push(uri)
        }
      }
    }
  }
  found
}

///|
/// The tables of the framework's queues with a name of their own. Those of the tasks of asynchronous
/// computations, which an application can name, have the columns `task_columns`.
let queue_table_names : ReadOnlyArray[String] = [
  "_Outbox_", "_ScheduledTrigger_",
]

///|
let task_columns : ReadOnlyArray[String] = [
  "status", "args", "result", "freshness_key",
]

///|
/// The columns in which an entry of a queue of the framework may refer to external contents: those of
/// the table of the outbox, of the scheduled triggers, or else of the tasks of a computation.
pub fn queue_reference_columns(table : String) -> ReadOnlyArray[String] {
  let named = (name : String) => {
    @core.table_name_key(table) == @core.table_name_key(name)
  }
  if named("_Outbox_") {
    ["payload_json", "old_record_json"]
  } else if named("_ScheduledTrigger_") {
    ["payload_json"]
  } else {
    ["args", "result"]
  }
}

///|
/// Whether `table`, which has `columns`, is a queue of the framework, whatever the model.
fn is_queue_table(table : String, columns : Array[String]) -> Bool {
  queue_table_names
  .iter()
  .any(name => @core.table_name_key(name) == @core.table_name_key(table)) ||
  task_columns.iter().all(column => columns.contains(column))
}

///|
/// Those of the tables in `found`, each with its columns, that are queues of the framework, whatever
/// the model. One that lacks a column in which it may refer to external contents, as one of another
/// version, is left out: it cannot be noted.
pub fn queue_tables_among(
  found : Iter2[String, Array[String]],
) -> Array[String] {
  let queues : Array[String] = []
  for table, columns in found {
    if is_queue_table(table, columns) &&
      columns.contains("status") &&
      queue_reference_columns(table)
      .iter()
      .all(column => columns.contains(column)) {
      queues.push(table)
    }
  }
  queues.sort_by((a, b) => a.lexical_compare(b))
  queues
}

///|
/// Those of `queue_tables_among(found)` of which it is not noted in the database where their entries
/// refer to external contents; none if there is no store for these.
pub async fn ERStorage::queue_tables_not_noted(
  self : ERStorage,
  driver : &@driver.DatabaseDriver,
  found : Map[String, Array[String]],
) -> Array[String] raise StorageError {
  let queues = queue_tables_among(found.iter2())
  if self.blob_store is None || queues.is_empty() {
    return []
  }
  let rows = if found.contains(external_blob_place_table_name) {
    driver.query(
      "SELECT \"table_name\", \"column_name\" FROM \"\{external_blob_place_table_name}\" WHERE \"finished\" IS NOT NULL",
      [],
    ) catch {
      err => raise StorageError::Driver(err)
    }
  } else {
    []
  }
  queues.filter(table => {
    !queue_reference_columns(table)
    .iter()
    .all(column => {
      rows
      .iter()
      .any(row => {
        row.get("table_name") is Some(Text(noted)) &&
        @core.table_name_key(noted) == @core.table_name_key(table) &&
        row.get("column_name") == Some(Text(column))
      })
    })
  })
}

///|
/// Where the entries of the queues in the database may refer to external contents, and what is wrong
/// with that: a queue that is not noted, as an earlier version has made it, or not as it is.
async fn ERStorage::blob_queues_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
) -> (Array[BlobPlace], Array[String]) raise StorageError {
  let places = self
    .blob_places_in_tx(tx)
    .filter(place => place.finished is Some(_))
  let params : Array[@driver.SqlValue] = []
  let columns = self.placeholders(
    [..task_columns, ..places.map(place => place.column)],
    params,
  )
  let rows = tx.query(
    match self.dialect {
      Sqlite =>
        "SELECT \"m\".\"name\" AS \"t\", \"p\".\"name\" AS \"c\", upper(\"p\".\"type\") <> 'BLOB' AS \"text\" FROM \"sqlite_master\" AS \"m\", " +
        "pragma_table_info(\"m\".\"name\") AS \"p\" WHERE \"m\".\"type\" = 'table' AND \"p\".\"name\" IN (\{columns})"
      Postgres =>
        "SELECT \"r\".\"relname\"::text AS \"t\", CASE WHEN \"r\".\"relkind\" IN ('r', 'p') THEN 1 ELSE 0 END AS \"table\", \"a\".\"attname\"::text AS \"c\", CASE WHEN \"y\".\"typcategory\" = 'S' THEN 1 ELSE 0 END AS \"text\" " +
        "FROM \"pg_catalog\".\"pg_class\" AS \"r\" " +
        "JOIN \"pg_catalog\".\"pg_attribute\" AS \"a\" ON \"a\".\"attrelid\" = \"r\".\"oid\" " +
        "JOIN \"pg_catalog\".\"pg_type\" AS \"y\" ON \"y\".\"oid\" = \"a\".\"atttypid\" " +
        "WHERE \"r\".\"relkind\" IN ('r', 'p', 'v', 'm', 'f') AND \"a\".\"attnum\" > 0 AND NOT \"a\".\"attisdropped\" " +
        "AND \"r\".\"relnamespace\" = (SELECT \"oid\" FROM \"pg_catalog\".\"pg_namespace\" WHERE \"nspname\" = current_schema()) AND \"a\".\"attname\"::text IN (\{columns})"
    },
    params,
  ) catch {
    err => raise StorageError::Driver(err)
  }
  let there : Map[String, (String, Array[String])] = Map([])
  let not_text : Array[(String, String)] = []
  let views : Array[String] = []
  for row in rows {
    if row.get("t") is Some(Text(table)) && row.get("c") is Some(Text(column)) {
      let key = @core.table_name_key(table)
      if row.get("text") == Some(Int(0L)) {
        not_text.push((key, column))
      }
      if row.get("table") == Some(Int(0L)) {
        views.push(key)
      }
      match there.get(key) {
        Some((_, columns)) => columns.push(column)
        None => there[key] = (table, [column])
      }
    }
  }
  let known : Array[BlobPlace] = []
  let wrong : Array[String] = []
  let gone : Array[String] = []
  let remedy = (table : String) => {
    "nothing that rows have let go of is deleted before it is: set the database up once with the engine of this queue attached, or, where a migration engine only attaches to the database, execute what `queue_note_statements` gives for '\{table}'"
  }
  for place in places {
    guard there.get(@core.table_name_key(place.table)) is Some((_, columns)) else {
      // It may be a view, of which the catalog of SQLite does not tell the columns alike.
      let read = queue_question(
        tx,
        "SELECT \"queue\".\"status\", \"queue\".\{self.dialect.quote_identifier(place.column)} FROM \{self.dialect.quote_identifier(place.table)} AS \"queue\" WHERE 1 = 0",
        [],
      )
      match read {
        Ok(_) if self.dialect is Sqlite => known.push(place)
        // A table is told of once, whatever the number of its columns.
        _ if gone.contains(place.table) => ()
        read => {
          let why = match read {
            Ok(_) => "it is not in the schema of the application"
            Err(why) => why
          }
          gone.push(place.table)
          wrong.push(
            "the queue in the table '\{place.table}' is noted and cannot be read: \{why}; nothing that rows have let go of is deleted as long as it is noted: if the table has another name now, first execute what `external_blob_queue_statements` gives for that name, or its entries keep nothing any more; then, or if the table is gone for good, or its name was a wrong one, execute DELETE FROM \"\{external_blob_place_table_name}\" WHERE \"table_name\" = \{sql_text_literal(place.table)}",
          )
        }
      }
      continue
    }
    let key = @core.table_name_key(place.table)
    if columns.contains(place.column) && columns.contains("status") {
      if not_text
        .iter()
        .any(it => it.0 == key && (it.1 == place.column || it.1 == "status")) {
        wrong.push(queue_not_searched(place, "it is of another type"))
      } else {
        known.push(place)
      }
    } else {
      let what = "the queue in the table '\{place.table}' is noted with a column '\{place.column}' and a \"status\" and has not both"
      let forget = "execute DELETE FROM \"\{external_blob_place_table_name}\" WHERE \"table_name\" = \{sql_text_literal(place.table)} AND \"column_name\" = \{sql_text_literal(place.column)}"
      wrong.push(
        if is_queue_table(place.table, columns) ||
          place.table.has_prefix("_AsyncTask_") {
          "\{what}, as a table of another version; nothing that rows have let go of is deleted before it has: when its entries are finished, drop it and set the database up again"
        } else if columns.contains("status") {
          "\{what}; nothing that rows have let go of is deleted as long as it is so: if the references are in another column now, first execute what `external_blob_queue_statements` gives for the columns the table has now, or its entries keep nothing any more; then, or if its entries have no references any more, \{forget}"
        } else {
          "\{what}; nothing that rows have let go of is deleted as long as it is so: give the table its \"status\" again; or first execute what `external_blob_queue_statements` gives for a view of the table that has one, or its entries keep nothing any more; then, \{forget}"
        },
      )
    }
  }
  for key, found in there {
    let (table, columns) = found
    guard is_queue_table(table, columns) && !views.contains(key) else {
      continue
    }
    // What has noted it may be a version that had fewer columns.
    let not_noted = queue_reference_columns(table)
      .iter()
      .filter(column => {
        !places
        .iter()
        .any(place => {
          @core.table_name_key(place.table) == key && place.column == column
        })
      })
      .collect()
    if !not_noted.is_empty() {
      wrong.push(
        "the queue in the table '\{table}' is not noted in the database with \{not_noted.map(c => "'\{c}'").join(" and ")}; \{remedy(table)}",
      )
    }
  }
  wrong.sort_by((a, b) => a.lexical_compare(b))
  (known, wrong)
}

///|
fn queue_not_searched(place : BlobPlace, why : String) -> String {
  "the queue in the table '\{place.table}' cannot be searched, its column '\{place.column}' and its \"status\" are to be text: \{why}; nothing that rows have let go of is deleted before it can"
}

///|
let blob_queue_savepoint : String = "axiom_blob_queue"

///|
/// The rows that `sql` gives, or why the database refuses it. The transaction goes on after that:
/// PostgreSQL would end it.
async fn queue_question(
  tx : &@driver.TransactionConn,
  sql : String,
  params : Array[@driver.SqlValue],
) -> Result[Array[@driver.SqlRow], String] raise StorageError {
  try {
    tx.savepoint(blob_queue_savepoint)
    let rows = Ok(tx.query(sql, params)) catch {
      QueryFailed(message~, ..) => {
        tx.rollback_to_savepoint(blob_queue_savepoint)
        Err(message)
      }
      err => raise err
    }
    tx.release_savepoint(blob_queue_savepoint)
    rows
  } catch {
    err => raise StorageError::Driver(err)
  }
}

///|
/// Which of `uris` the texts in `column` of `table`, both quoted already, refer to whose "status" is
/// not among `finished`: what to read, as "held", and its parameters.
///
/// The framework refuses to write an entry in which it would not find a URI again, but the queue may
/// be written by others, who escape the slashes in it or write it in another way still. So the digits
/// are looked for, wherever they are: a content that is kept for too long is a lesser harm than one
/// that is gone. To look for each takes a while, so it is done in those texts alone that have as many
/// digits in a row. `GLOB` ends at a NUL, which SQLite may have in a text.
fn ERStorage::queued_uris_sql(
  self : ERStorage,
  table : String,
  column : String,
  uris : Array[String],
  finished : Array[String],
) -> (String, Array[@driver.SqlValue]) {
  let params : Array[@driver.SqlValue] = []
  let asked = uris
    .map(uri => "(CAST(\{self.placeholders([uri], params)} AS TEXT))")
    .join(", ")
  let uri = "\"asked\".\"column1\""
  let digits = "substr(\{uri}, \{external_blob_uri_prefix.length() + 1})"
  let text = "\"queue\".\{column}"
  let has = match self.dialect {
    Postgres =>
      "\{text}::text COLLATE \"C\" ~ '[0-9a-f]{\{blob_uri_digits}}' AND strpos(\{text}::text COLLATE \"C\", \{digits} COLLATE \"C\") > 0"
    Sqlite => {
      let some_digits = "'*\{"[0-9a-f]".repeat(blob_uri_digits)}*'"
      // A value of another type in the column is compared as the text it is.
      let text = "CAST(\{text} AS TEXT)"
      "(instr(\{text}, char(0)) > 0 OR \{text} GLOB \{some_digits}) AND instr(\{text}, \{digits}) > 0"
    }
  }
  let status = "\"queue\".\"status\""
  let sql = "SELECT DISTINCT \{uri} AS \"held\" FROM \{table} AS \"queue\" CROSS JOIN (VALUES \{asked}) AS \"asked\" " +
    "WHERE (\{status} IS NULL OR \{status} NOT IN (\{self.placeholders(finished, params)})) AND \{has}"
  (sql, params)
}

///|
/// Those of `uris` that an entry of a queue refers to which is not finished, and what is wrong with
/// the queues: as long as anything is, there may be more. An entry with no status is not finished. A
/// queue of the application may be a table that cannot be searched, as one whose entries are not text.
async fn ERStorage::blobs_queued_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  uris : Array[String],
) -> (Array[String], Array[String]) raise StorageError {
  let (queues, wrong) = self.blob_queues_in_tx(tx)
  let found : Array[String] = []
  for place in queues {
    let ended = match place.finished {
      Some([..] as finished) if !finished.is_empty() => finished
      _ => [""]
    }
    let (sql, params) = self.queued_uris_sql(
      self.dialect.quote_identifier(place.table),
      self.dialect.quote_identifier(place.column),
      uris,
      ended,
    )
    let rows = match queue_question(tx, sql, params) {
      Ok(rows) => rows
      Err(why) => {
        wrong.push(queue_not_searched(place, why))
        []
      }
    }
    for row in rows {
      if row.get("held") is Some(Text(uri)) && !found.contains(uri) {
        found.push(uri)
      }
    }
  }
  (found, wrong)
}

///|
/// What one try has to do. `tries` is what makes the try that has the row for itself known.
priv struct BlobTry {
  uri : String
  tries : Int64
  delete : Bool
}

///|
/// Takes up to `batch_size` rows with something to do, for a try of its own each. A content that
/// rows have let go of is looked for in all of them first: one that is still referred to stays, and
/// a later row that lets go of it brings it back here. One that an entry of a queue refers to, or
/// something of the application (`queued`), is looked at again later; of what was erased that is not
/// asked.
///
/// The rows are locked while the references are looked for, as they are by who writes a new one.
async fn ERStorage::take_blobs_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  now_ms : Int64,
  batch_size : Int32,
  only : ArrayView[String]?,
  queued : async (&@driver.TransactionConn, Array[String]) -> Array[String],
) -> (Array[BlobTry], Array[String]?) {
  let params : Array[@driver.SqlValue] = [Int(now_ms)]
  let due = "\{blob_to_do} AND \"due_ms\" <= \{self.dialect.placeholder(1)}"
  let of = match only {
    Some(uris) => " AND \"uri\" IN (\{self.placeholders(uris, params)})"
    None => ""
  }
  params.push(Int(batch_size.to_int64()))
  let limit = self.dialect.placeholder(params.length())
  let lock = if self.dialect == Postgres {
    " FOR UPDATE SKIP LOCKED"
  } else {
    ""
  }
  let rows = tx.query(
    "SELECT \"uri\", \"state\", \"let_go\", \"in_event\", \"tries\" FROM \"\{external_blob_table_name}\" " +
    "WHERE \{due}\{of} ORDER BY \"due_ms\", \"uri\" LIMIT \{limit}\{lock}",
    params,
  ) catch {
    err => raise StorageError::Driver(err)
  }
  let let_go : Array[String] = []
  let erased : Array[String] = []
  let in_events : Array[String] = []
  for row in rows {
    if row.get("let_go") is Some(Int(1L | 2L as how)) &&
      row.get("state") != Some(Text(blob_deleting)) &&
      row.get("uri") is Some(Text(uri)) {
      let_go.push(uri)
      if how == 2L {
        erased.push(uri)
      }
      if row.get("in_event") == Some(Int(1L)) {
        in_events.push(uri)
      }
    }
  }
  let referred_to = self.blobs_referred_to_in_tx(tx, let_go, in_events)
  let asked = let_go.filter(uri => {
    !referred_to.contains(uri) && !erased.contains(uri)
  })
  let (queued, queues_not_known) : (Array[String], Array[String]?) = if asked.is_empty() {
    ([], None)
  } else {
    let (found, wrong) = self.blobs_queued_in_tx(tx, asked)
    (
      if wrong.is_empty() {
        [..found, ..queued(tx, asked)]
      } else {
        asked
      },
      Some(wrong),
    )
  }
  let taken : Array[BlobTry] = []
  for row in rows {
    guard row.get("uri") is Some(Text(uri)) &&
      row.get("tries") is Some(Int(tries)) else {
      continue
    }
    let tries = tries + 1L
    let waiting = row.get("state") == Some(Text(blob_waiting))
    let deleting = row.get("state") == Some(Text(blob_deleting))
    let (state, let_go, due_ms, taken_for) : (String?, Bool, Int64, Bool?) = if deleting ||
      (
        let_go.contains(uri) &&
        !referred_to.contains(uri) &&
        !queued.contains(uri)
      ) {
      (Some(blob_deleting), true, now_ms + blob_try_ms, Some(true))
    } else if waiting {
      (None, queued.contains(uri), now_ms + blob_try_ms, Some(false))
    } else if queued.contains(uri) {
      (None, true, now_ms + blob_wait_ms(tries), None)
    } else {
      (None, false, 0L, None)
    }
    let params : Array[@driver.SqlValue] = [
      Int(if let_go { 1L } else { 0L }),
      Int(due_ms),
      Int(if taken_for is None && !let_go { 0L } else { tries }),
    ]
    let at = i => self.dialect.placeholder(i)
    let state = match state {
      Some(state) => {
        params.push(Text(state))
        // What is being deleted is not to be kept here either
        ", \"content\" = NULL, \"state\" = \{at(4)}"
      }
      None => ""
    }
    params.push(Text(uri))
    ignore(
      tx.execute(
        "UPDATE \"\{external_blob_table_name}\" SET \"let_go\" = \{at(1)}, \"due_ms\" = \{at(2)}, " +
        "\"tries\" = \{at(3)}\{state} WHERE \"uri\" = \{at(params.length())}",
        params,
      ),
    ) catch {
      err => raise StorageError::Driver(err)
    }
    if taken_for is Some(delete) {
      taken.push({ uri, tries, delete, })
    }
  }
  (taken, queues_not_known)
}

///|
/// How long to wait before the next try after `tries` of them.
fn blob_wait_ms(tries : Int64) -> Int64 {
  let mut wait = 1_000L
  for _ in 1L..<tries {
    wait = wait * 2L
    if wait >= longest_blob_wait_ms {
      return longest_blob_wait_ms
    }
  }
  wait
}

///|
/// Gives the content to the external store. Gives `false` where the row was no longer there for it.
async fn ERStorage::upload_blob(
  self : ERStorage,
  driver : &@driver.DatabaseDriver,
  store : &ExternalBlobStore,
  taken : BlobTry,
  told : @secret_values.SecretValues,
) -> Bool raise StorageError {
  let at = i => self.dialect.placeholder(i)
  guard self.noted_external_blob(
      (sql, params) => driver.query(sql, params),
      taken.uri,
    )
    is Waiting(content) else {
    return false
  }
  // The store may tell what it was given, and that may be secret.
  {
    errdefer told.add(
      match utf8_decode_bytes(content) {
        Some(text) => Text(text)
        None => Bytes(content)
      },
    )
    store.put(taken.uri, content)
  }
  let done = driver.execute(
    "UPDATE \"\{external_blob_table_name}\" SET \"state\" = \{at(1)}, \"content\" = NULL, \"tries\" = 0, " +
    "\"due_ms\" = 0 WHERE \"uri\" = \{at(2)} AND \"state\" = \{at(3)}",
    [Text(blob_stored), Text(taken.uri), Text(blob_waiting)],
  ) catch {
    err => raise StorageError::Driver(err)
  }
  if done.rows_affected > 0L {
    return true
  }
  // This try took so long that others have followed it. Where one of them has deleted the content,
  // it may have done so before the content came.
  let rows = driver.query(
    "SELECT \"state\" FROM \"\{external_blob_table_name}\" WHERE \"uri\" = \{at(1)}",
    [Text(taken.uri)],
  ) catch {
    err => raise StorageError::Driver(err)
  }
  if !(rows is [row] && row.get("state") == Some(Text(blob_stored))) {
    ignore(store.delete(taken.uri))
  }
  false
}

///|
/// Does what is left to do on the contents kept outside the database (`external_blob_table_name`),
/// for up to `batch_size` of them, or for those of `only`. The external store is called outside any
/// transaction. What it refuses is in `errors`, and is tried again after a while.
pub async fn ERStorage::maintain_external_blobs(
  self : ERStorage,
  _cap : @kernel.Cap,
  driver : &@driver.DatabaseDriver,
  now_ms : Int64,
  batch_size : Int32,
  queued : async (&@driver.TransactionConn, Array[String]) -> Array[String],
  only~ : ArrayView[String]? = None,
) -> ExternalBlobReport {
  guard self.blob_store is Some(store) else {
    return ExternalBlobReport::empty()
  }
  let (taken, queues_not_known) = @driver.with_transaction(
    @kernel.Cap::mint(),
    driver,
    isolation=ReadCommitted,
    async fn(tx) { self.take_blobs_in_tx(tx, now_ms, batch_size, only, queued) },
  ) catch {
    err => raise lift_driver_or_storage_error(err)
  }
  let at = i => self.dialect.placeholder(i)
  let mut uploaded = 0
  let mut deleted = 0
  let errors : Array[ExternalBlobFailure] = []
  for one in taken {
    let secrets = @secret_values.SecretValues::new()
    try {
      if one.delete {
        ignore(store.delete(one.uri))
        ignore(
          driver.execute(
            "DELETE FROM \"\{external_blob_table_name}\" WHERE \"uri\" = \{at(1)} AND \"state\" = \{at(2)}",
            [Text(one.uri), Text(blob_deleting)],
          ),
        ) catch {
          err => raise StorageError::Driver(err)
        }
        deleted = deleted + 1
      } else if self.upload_blob(driver, store, one, secrets) {
        uploaded = uploaded + 1
      }
    } catch {
      err => {
        errors.push({
          uri: one.uri,
          deleting: one.delete,
          message: redact_error_text(blob_error_text(err), secrets),
        })
        // Only to try again sooner than after `blob_try_ms`
        ignore(
          driver.execute(
            "UPDATE \"\{external_blob_table_name}\" SET \"due_ms\" = \{at(1)} WHERE \"uri\" = \{at(2)} AND \"tries\" = \{at(3)}",
            [
              Int(now_ms + blob_wait_ms(one.tries)),
              Text(one.uri),
              Int(one.tries),
            ],
          ),
        ) catch {
          _ => ()
        }
      }
    }
  }
  let left = driver.query(
    "SELECT COUNT(*) AS \"n\" FROM \"\{external_blob_table_name}\" WHERE \{blob_to_do}",
    [],
  ) catch {
    err => raise StorageError::Driver(err)
  }
  let left = if left is [row] && row.get("n") is Some(Int(n)) { n } else { 0L }
  let queues_not_known = if left == 0L || only is Some(_) {
    []
  } else if queues_not_known is Some(told) {
    told
  } else {
    // Nothing was looked for in them this time, and they are not read only to tell.
    @driver.with_transaction(
      @kernel.Cap::mint(),
      driver,
      isolation=ReadCommitted,
      async fn(tx) { self.blob_queues_in_tx(tx).1 },
    ) catch {
      err => raise lift_driver_or_storage_error(err)
    }
  }
  { uploaded, deleted, left, errors, queues_not_known, }
}

///|
/// Which error it was, and what it says.
fn blob_error_text(err : StorageError) -> String {
  let (kind, message) = match err {
    InvalidRecord(message) => ("InvalidRecord", message)
    InvalidQuery(message) => ("InvalidQuery", message)
    Unsupported(message) => ("Unsupported", message)
    Driver(ConnectionFailed(message)) => ("ConnectionFailed", message)
    Driver(QueryFailed(message~, ..)) => ("QueryFailed", message)
    Driver(RetryableConflict(message~, ..)) => ("RetryableConflict", message)
    Driver(TransactionCapability(message)) => ("TransactionCapability", message)
    Driver(ConnectionBusy(message)) => ("ConnectionBusy", message)
    Driver(Unsupported(message)) => ("Unsupported", message)
    _ => {
      let error : Error = err
      return error.to_string()
    }
  }
  "\{kind}: \{message}"
}

///|
/// How many of `uris` the external store or the database still has although rows have let go of them.
/// Those of an earlier version are, whatever has become of them: the framework does not delete them.
pub async fn ERStorage::count_blobs_let_go(
  self : ERStorage,
  _cap : @kernel.Cap,
  driver : &@driver.DatabaseDriver,
  uris : Array[String],
) -> Int32 raise StorageError {
  let mut count = Set::from_iter(uris.iter().filter(is_earlier_blob_uri)).length()
  for some in chunk_strings(uris, 200) {
    let params : Array[@driver.SqlValue] = []
    let rows = driver.query(
      "SELECT \"uri\" FROM \"\{external_blob_table_name}\" WHERE \"let_go\" > 0 AND \"uri\" IN (\{self.placeholders(some, params)})",
      params,
    ) catch {
      err => raise StorageError::Driver(err)
    }
    count = count + rows.length()
  }
  count
}
