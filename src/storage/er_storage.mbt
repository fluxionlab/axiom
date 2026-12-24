///|
/// What automatic record ids (`rec_<n>`) are counted with: a sequence on PostgreSQL, a table with
/// one row on SQLite.
pub let postgres_id_sequence_name : String = "_axiom_id_seq"

///|
/// Entity-Relation SQL storage engine over an async `&DatabaseDriver`.
pub struct ERStorage {
  schema : @core.Schema
  priv table_map : EntityToTableMap
  dialect : @driver.Dialect
  schema_dialect : SchemaDialect
  property_types : PropertyTypeRegistry
  ignore_unsupported_index_methods : Bool
  priv mut blob_store : &ExternalBlobStore?
  /// No id below it is given out any more, whatever the database counts: what
  /// this storage has given out or seen may have been rolled back there.
  priv mut next_id : Int64
  priv mut id_synced : Bool
  /// Whether the table automatic ids are counted in on SQLite was made, or was
  /// there, outside of a transaction.
  priv mut id_table_there : Bool
  /// Whether the database was seen to hold no state under the older key format
  /// (`refuse_older_state`).
  priv mut no_older_state : Bool
}

///|
/// Creates a new `ERStorage` instance compiled from `schema` for `dialect`,
/// optionally injecting a per-instance `PropertyTypeRegistry` and `ExternalBlobStore`.
/// When `blob_store` is omitted and `schema` declares `@storageMode(ExternalBlobRef)`,
/// automatically binds the built-in content-addressed `InMemoryBlobStore`.
pub fn ERStorage::new(
  schema : @core.Schema,
  dialect : @driver.Dialect,
  property_types~ : PropertyTypeRegistry? = None,
  blob_store~ : &ExternalBlobStore? = None,
  ignore_unsupported_index_methods~ : Bool = false,
) -> ERStorage {
  let registry = match property_types {
    Some(r) => r
    None => PropertyTypeRegistry::empty()
  }
  let resolved_blob_store : &ExternalBlobStore? = match blob_store {
    Some(s) => Some(s)
    None =>
      if schema_declares_external_blob_ref(schema) {
        Some((InMemoryBlobStore::new() : &ExternalBlobStore))
      } else {
        None
      }
  }
  {
    schema,
    table_map: EntityToTableMap::from_schema(schema),
    dialect,
    schema_dialect: SchemaDialect::from_dialect(dialect),
    property_types: registry,
    ignore_unsupported_index_methods,
    blob_store: resolved_blob_store,
    next_id: 1L,
    id_synced: false,
    id_table_there: false,
    no_older_state: false,
  }
}

///|
/// The mapping the kernel writes by. It can be changed in place, so it is for the kernel only;
/// `EntityToTableMap::from_schema` makes one that anybody may have.
pub fn ERStorage::table_map(
  self : ERStorage,
  _cap : @kernel.Cap,
) -> EntityToTableMap {
  self.table_map
}

///|
/// Creates a new `ERStorage` instance bound to an explicit `ExternalBlobStore`.
pub fn ERStorage::with_blob_store(
  schema : @core.Schema,
  dialect : @driver.Dialect,
  blob_store : &ExternalBlobStore,
  property_types~ : PropertyTypeRegistry? = None,
  ignore_unsupported_index_methods~ : Bool = false,
) -> ERStorage {
  ERStorage::new(
    schema,
    dialect,
    property_types~,
    blob_store=Some(blob_store),
    ignore_unsupported_index_methods~,
  )
}

///|
/// Returns the currently bound `ExternalBlobStore`, if any.
pub fn ERStorage::blob_store(
  self : ERStorage,
  _cap : @kernel.Cap,
) -> &ExternalBlobStore? {
  self.blob_store
}

///|
/// The number of an id that may have been given out automatically. The numbers go on from the
/// highest there is, so one that none can follow is not of them.
fn parse_auto_id_num(id : String) -> Int64? {
  guard id.strip_prefix("rec_") is Some(['0'..<='9', ..] as digits) else {
    return None
  }
  guard @exact_int.from_text(digits.to_owned()) is Some(n) && n < AUTO_ID_END else {
    return None
  }
  Some(n)
}

///|
/// The number after the last one that is given out automatically.
const AUTO_ID_END : Int64 = 9223372036854775807L

///|
/// The id with the number `n`, which is the next one of the sequence.
fn auto_id(n : Int64) -> String raise StorageError {
  guard n < AUTO_ID_END else { raise no_auto_id_left() }
  "rec_" + n.to_string()
}

///|
fn no_auto_id_left() -> StorageError {
  InvalidRecord(
    "no automatic id is left: the last one, 'rec_" +
    (AUTO_ID_END - 1L).to_string() +
    "', is taken",
  )
}

///|
/// What PostgreSQL said when it was asked for the next number of the sequence.
fn lift_sequence_error(err : @driver.DriverError) -> StorageError {
  match err {
    // The sequence has reached its end.
    QueryFailed(sqlstate=Some("2200H"), ..) => no_auto_id_left()
    _ => Driver(err)
  }
}

///|
/// Central mutation-event emission gate: suppresses internal synthetic base-table names
/// (`__<Name>_base`) so public `RecordMutationEvent` streams only ever contain schema-declared names.
fn ERStorage::push_mutation_event(
  self : ERStorage,
  events : Array[RecordMutationEvent],
  event : RecordMutationEvent,
) -> Unit {
  if !self.table_map.is_synthetic_record(event.record_name) {
    events.push(event)
  }
}

///|
/// Unified per-row `__type` anti-pollution guard for updates targeting a discriminator-bearing
/// physical table (including abstract `MergedEntity` and arbitrary-depth `FilteredEntity` chains).
/// Validates BOTH scalar `patch` properties AND `relation_keys` (InlineFK + JoinTable) against
/// each matched row's concrete input whitelist BEFORE any physical mutation executes.
fn ERStorage::validate_matched_entity_rows_anti_pollution(
  self : ERStorage,
  mapping : EntityMapping,
  matched_rows : Array[Record],
  patch : Map[String, @driver.SqlValue],
  relation_keys : Array[String],
) -> Unit raise StorageError {
  if !mapping.has_discriminator {
    return
  }
  let patch_keys : Array[String] = []
  patch.each(fn(k, _v) { patch_keys.push(k) })
  for old_rec in matched_rows {
    match old_rec.get(merged_type_column_name) {
      Some(@driver.SqlValue::Text(row_type)) =>
        match self.table_map.resolve_merged_entity_input(row_type) {
          Some(row_inp) => {
            for k in patch_keys {
              if !row_inp.writable_properties.contains(k) {
                raise StorageError::UnknownProperty(entity=row_type, property=k)
              }
              if row_inp.required_properties.contains(k) {
                match patch.get(k) {
                  Some(@driver.SqlValue::Null) =>
                    raise StorageError::InvalidRecord(
                      "cannot set required property '" +
                      k +
                      "' to null on entity '" +
                      row_type +
                      "'",
                    )
                  _ => ()
                }
              }
            }
            for rel_prop in relation_keys {
              if !row_inp.writable_relations.contains(rel_prop) {
                raise StorageError::UnknownRelation(
                  owner=row_type,
                  relation=rel_prop,
                )
              }
            }
          }
          None => ()
        }
      _ => ()
    }
  }
}

///|
fn ERStorage::all_physical_table_names(self : ERStorage) -> Array[String] {
  let tables : Array[String] = []
  self.table_map.entities.each(fn(_k, m) { tables.push(m.table_name) })
  self.table_map.relations.each(fn(_k, rel) {
    match rel.layout {
      RelationLayout::JoinTable(table_name~, ..) => tables.push(table_name)
      RelationLayout::InlineForeignKey(..) => ()
    }
  })
  tables
}

///|
async fn ERStorage::scan_max_auto_id(
  self : ERStorage,
  run_query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow],
) -> Int64 raise StorageError {
  let tables = self.all_physical_table_names()
  let mut max_num = 0L
  for table_name in tables {
    let sql = "SELECT " +
      self.dialect.quote_identifier("id") +
      " FROM " +
      self.dialect.quote_identifier(table_name)
    let rows = run_query(sql, []) catch {
      err => raise lift_driver_or_storage_error(err)
    }
    for row in rows {
      match row.get_at(0) {
        Some(@driver.SqlValue::Text(s)) =>
          match parse_auto_id_num(s) {
            Some(n) => if n > max_num { max_num = n }
            None => ()
          }
        _ => ()
      }
    }
  }
  max_num
}

///|
async fn ERStorage::sync_next_id_with_query(
  self : ERStorage,
  run_query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow],
) -> Unit raise StorageError {
  let max_num = self.scan_max_auto_id(run_query)
  if max_num + 1L > self.next_id {
    self.next_id = max_num + 1L
  }
  self.id_synced = true
}

///|
async fn ERStorage::advance_pg_sequence_if_needed(
  self : ERStorage,
  run_query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow],
  min_val : Int64,
) -> Unit raise StorageError {
  if self.dialect != @driver.Dialect::Postgres || min_val < 1L {
    return
  }
  let qseq = self.dialect.quote_identifier(postgres_id_sequence_name)
  let sql = "SELECT CASE WHEN NOT is_called OR last_value < $1::bigint THEN setval('" +
    qseq +
    "', $1::bigint, true) ELSE last_value END AS \"val\" FROM " +
    qseq
  let _ = run_query(sql, [@driver.SqlValue::Int(min_val)]) catch {
    err => raise lift_driver_or_storage_error(err)
  }
}

///|
/// Counts `count` more automatic ids on SQLite, all of them after `above`, and gives the number of
/// the last one. The count is in the database, as the one of PostgreSQL is, and not worked out from
/// the records there are: an id stays given when its record is deleted and the application starts
/// again. Nothing where no number is left.
async fn ERStorage::count_ids_on_sqlite(
  self : ERStorage,
  run_query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow],
  above : Int64,
  count : Int64,
) -> Int64? raise StorageError {
  let run = async fn(
    sql : String,
    params : Array[@driver.SqlValue],
  ) -> Array[@driver.SqlRow] raise StorageError {
    run_query(sql, params) catch {
      err => raise lift_driver_or_storage_error(err)
    }
  }
  let end = AUTO_ID_END - 1L
  guard above <= end - count else { return None }
  let table = self.dialect.quote_identifier(postgres_id_sequence_name)
  if !self.id_table_there {
    ignore(
      run(
        "CREATE TABLE IF NOT EXISTS \{table} (\"one\" INTEGER PRIMARY KEY CHECK (\"one\" = 1), \"last\" INTEGER NOT NULL)",
        [],
      ),
    )
  }
  let rows = run(
    "INSERT INTO \{table} (\"one\", \"last\") VALUES (1, ?) " +
    "ON CONFLICT (\"one\") DO UPDATE SET \"last\" = MAX(\"last\", ?) + ? " +
    "WHERE MAX(\"last\", ?) <= ? RETURNING \"last\"",
    [Int(above + count), Int(above), Int(count), Int(above), Int(end - count)],
  )
  match rows {
    [row, ..] if row.get_at(0) is Some(Int(last)) => Some(last)
    _ => None
  }
}

///|
/// The first of `count` numbers in a row that SQLite has given to no record.
async fn ERStorage::reserve_auto_id_nums(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  count : Int64,
) -> Int64 raise StorageError {
  let run_query = async fn(sql, params) { tx.query(sql, params) }
  if !self.id_synced {
    self.sync_next_id_with_query(run_query)
  }
  // `above` is what this storage has seen. That may have been rolled back, so that the numbers
  // may end for it and not in the database, which alone tells then.
  let run = async fn(above : Int64) raise StorageError {
    self.count_ids_on_sqlite(run_query, above, count)
  }
  let last = match run(self.next_id - 1L) {
    Some(last) => last
    None => {
      self.next_id = 1L
      self.sync_next_id_with_query(run_query)
      match run(self.next_id - 1L) {
        Some(last) => last
        None => raise no_auto_id_left()
      }
    }
  }
  self.next_id = last + 1L
  last - count + 1L
}

///|
async fn ERStorage::allocate_id_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
) -> String raise StorageError {
  match self.dialect {
    @driver.Dialect::Postgres => {
      let qseq = self.dialect.quote_identifier(postgres_id_sequence_name)
      let sql = "SELECT nextval('" + qseq + "') AS \"id\""
      let rows = tx.query(sql, []) catch {
        err => raise lift_sequence_error(err)
      }
      if rows.length() == 0 {
        raise StorageError::InvalidRecord(
          "PostgreSQL sequence '" +
          postgres_id_sequence_name +
          "' returned no rows",
        )
      }
      match rows[0].get_at(0) {
        Some(@driver.SqlValue::Int(n)) => auto_id(n)
        _ =>
          raise StorageError::InvalidRecord(
            "PostgreSQL sequence '" +
            postgres_id_sequence_name +
            "' returned non-integer value",
          )
      }
    }
    @driver.Dialect::Sqlite => auto_id(self.reserve_auto_id_nums(tx, 1L))
  }
}

///|
/// Allocates `count` unique automatic record IDs inside `tx` in a single database round-trip
/// on PostgreSQL (`generate_series`), and with a single statement on SQLite.
async fn ERStorage::allocate_ids_batch_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  count : Int32,
) -> Array[String] raise StorageError {
  if count <= 0 {
    return []
  }
  match self.dialect {
    @driver.Dialect::Postgres => {
      let qseq = self.dialect.quote_identifier(postgres_id_sequence_name)
      let sql = "SELECT nextval('" +
        qseq +
        "') AS \"id\" FROM generate_series(1, $1::int)"
      let rows = tx.query(sql, [@driver.SqlValue::Int(count.to_int64())]) catch {
        err => raise lift_sequence_error(err)
      }
      if rows.length() != count {
        raise StorageError::InvalidRecord(
          "PostgreSQL sequence '" +
          postgres_id_sequence_name +
          "' returned " +
          rows.length().to_string() +
          " ids, expected " +
          count.to_string(),
        )
      }
      let out : Array[String] = []
      for r in rows {
        match r.get_at(0) {
          Some(@driver.SqlValue::Int(n)) => out.push(auto_id(n))
          _ =>
            raise StorageError::InvalidRecord(
              "PostgreSQL sequence '" +
              postgres_id_sequence_name +
              "' returned non-integer value",
            )
        }
      }
      out
    }
    @driver.Dialect::Sqlite => {
      let first = self.reserve_auto_id_nums(tx, count.to_int64())
      Array::makei(count, i => auto_id(first + i.to_int64()))
    }
  }
}

///|
async fn ERStorage::observe_explicit_id_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  id : String,
) -> Unit raise StorageError {
  match parse_auto_id_num(id) {
    Some(n) => {
      if n >= self.next_id {
        self.next_id = n + 1L
      }
      let run_query = async fn(sql, params) { tx.query(sql, params) }
      match self.dialect {
        Postgres => self.advance_pg_sequence_if_needed(run_query, n)
        Sqlite => ignore(self.count_ids_on_sqlite(run_query, n, 0L))
      }
    }
    None => ()
  }
}

///|
fn lift_driver_or_storage_error(err : Error) -> StorageError {
  match err {
    StorageError::UnknownEntity(s) => StorageError::UnknownEntity(s)
    StorageError::UnknownProperty(entity~, property~) =>
      StorageError::UnknownProperty(entity~, property~)
    StorageError::UnknownRelation(owner~, relation~) =>
      StorageError::UnknownRelation(owner~, relation~)
    StorageError::RecordNotFound(entity~, id~) =>
      StorageError::RecordNotFound(entity~, id~)
    StorageError::UniqueConstraintViolation(
      entity~,
      constraint~,
      violation_code~,
      message~,
    ) =>
      StorageError::UniqueConstraintViolation(
        entity~,
        constraint~,
        violation_code~,
        message~,
      )
    StorageError::NonNullConstraintViolation(
      entity~,
      constraint~,
      property~,
      violation_code~,
      message~,
    ) =>
      StorageError::NonNullConstraintViolation(
        entity~,
        constraint~,
        property~,
        violation_code~,
        message~,
      )
    StorageError::CheckConstraintViolation(
      entity~,
      constraint~,
      violation_code~,
      message~,
    ) =>
      StorageError::CheckConstraintViolation(
        entity~,
        constraint~,
        violation_code~,
        message~,
      )
    StorageError::Driver(d) => StorageError::Driver(d)
    StorageError::OlderInternalState(key~, message~) =>
      StorageError::OlderInternalState(key~, message~)
    StorageError::InvalidRecord(s) => StorageError::InvalidRecord(s)
    StorageError::InvalidQuery(s) => StorageError::InvalidQuery(s)
    StorageError::Unsupported(s) => StorageError::Unsupported(s)
    @driver.DriverError::ConnectionFailed(s) =>
      StorageError::Driver(@driver.DriverError::ConnectionFailed(s))
    @driver.DriverError::QueryFailed(sqlstate~, message~) =>
      StorageError::Driver(
        @driver.DriverError::QueryFailed(sqlstate~, message~),
      )
    @driver.DriverError::UniqueViolation(constraint~, message~) =>
      StorageError::Driver(
        @driver.DriverError::UniqueViolation(constraint~, message~),
      )
    @driver.DriverError::CheckViolation(constraint~, message~) =>
      StorageError::Driver(
        @driver.DriverError::CheckViolation(constraint~, message~),
      )
    @driver.DriverError::ForeignKeyViolation(message~) =>
      StorageError::Driver(@driver.DriverError::ForeignKeyViolation(message~))
    @driver.DriverError::NotNullViolation(column~, message~) =>
      StorageError::Driver(
        @driver.DriverError::NotNullViolation(column~, message~),
      )
    @driver.DriverError::RetryableConflict(sqlstate~, message~) =>
      StorageError::Driver(
        @driver.DriverError::RetryableConflict(sqlstate~, message~),
      )
    @driver.DriverError::TransactionCapability(s) =>
      StorageError::Driver(@driver.DriverError::TransactionCapability(s))
    @driver.DriverError::ConnectionBusy(s) =>
      StorageError::Driver(@driver.DriverError::ConnectionBusy(s))
    @driver.DriverError::Closed =>
      StorageError::Driver(@driver.DriverError::Closed)
    @driver.DriverError::Unsupported(s) =>
      StorageError::Driver(@driver.DriverError::Unsupported(s))
    other =>
      StorageError::Driver(
        @driver.DriverError::QueryFailed(
          sqlstate=None,
          message=other.to_string(),
        ),
      )
  }
}

///|
fn ERStorage::require_entity(
  self : ERStorage,
  entity_name : String,
) -> EntityMapping raise StorageError {
  match self.table_map.get_entity(entity_name) {
    Some(m) => m
    None => raise StorageError::UnknownEntity(entity_name)
  }
}

///|
fn ERStorage::require_relation(
  self : ERStorage,
  relation_name : String,
) -> RelationMapping raise StorageError {
  match self.table_map.get_relation(relation_name) {
    Some(r) => r
    None =>
      raise StorageError::UnknownRelation(
        owner="schema",
        relation=relation_name,
      )
  }
}

///|
fn ERStorage::require_relation_endpoint(
  self : ERStorage,
  entity_name : String,
  property_name : String,
) -> RelationEndpoint raise StorageError {
  let (mapping, _) = self.resolve_entity_target(entity_name)
  match mapping.relation_endpoints.get(property_name) {
    Some(ep) => ep
    None =>
      raise StorageError::UnknownRelation(
        owner=entity_name,
        relation=property_name,
      )
  }
}

///|
fn require_column(
  mapping : EntityMapping,
  prop_name : String,
) -> ColumnMapping raise StorageError {
  match mapping.column_by_property.get(prop_name) {
    Some(col) => col
    None =>
      raise StorageError::UnknownProperty(
        entity=mapping.entity_name,
        property=prop_name,
      )
  }
}

///|
/// Creates physical tables in foreign-key topological order, inline/deferred foreign keys,
/// managed constraints (unique, partial unique, non-null CHECK, and `Entity.identity` indexes),
/// join tables, and synchronizes the auto-ID sequence against any pre-existing persisted records.
pub async fn ERStorage::setup(
  self : ERStorage,
  driver : &@driver.DatabaseDriver,
  ignore_unsupported_index_methods~ : Bool = false,
) -> Unit raise StorageError {
  let _ = self.physical_names()
  let ordered_names = self.entity_creation_order()
  let entity_mappings : Array[EntityMapping] = []
  for ename in ordered_names {
    match self.table_map.entities.get(ename) {
      Some(m) => entity_mappings.push(m)
      None => ()
    }
  }
  let created_tables : Map[String, Bool] = Map([])
  let deferred_fks : Array[(String, String, String)] = []
  for m in entity_mappings {
    let ddl = self.compile_create_table_sql(m, created_tables, deferred_fks)
    try {
      let _ = driver.execute(ddl, [])
    } catch {
      err => raise StorageError::Driver(err)
    }
    created_tables.set(m.table_name, true)
  }
  for fk in deferred_fks {
    let (table_name, col_name, ref_table) = fk
    let fk_ddl = self.compile_deferred_fk_sql(table_name, col_name, ref_table)
    try {
      let _ = driver.execute(fk_ddl, [])
    } catch {
      err => raise StorageError::Driver(err)
    }
  }
  for m in entity_mappings {
    for
      idx_ddl in self.compile_entity_indexes_sql(
        m,
        ignore_unsupported_index_methods~,
      ) {
      try {
        let _ = driver.execute(idx_ddl, [])
      } catch {
        err => raise StorageError::Driver(err)
      }
    }
  }
  for rname in self.table_map.relation_order {
    match self.table_map.relations.get(rname) {
      Some(r) =>
        for
          ddl in self.compile_join_table_sql(
            r,
            ignore_unsupported_index_methods~,
          ) {
          try {
            let _ = driver.execute(ddl, [])
          } catch {
            err => raise StorageError::Driver(err)
          }
        }
      None => ()
    }
  }
  setup_real_dictionary_table(driver)
  setup_dispatch_idempotency_table(driver)
  match self.dialect {
    @driver.Dialect::Postgres => {
      let seq_ddl = "CREATE SEQUENCE IF NOT EXISTS " +
        self.dialect.quote_identifier(postgres_id_sequence_name) +
        " START WITH 1 INCREMENT BY 1"
      try {
        let _ = driver.execute(seq_ddl, [])
      } catch {
        err => raise StorageError::Driver(err)
      }
      let max_existing = self.scan_max_auto_id(async fn(sql, params) {
        driver.query(sql, params)
      })
      if max_existing >= 1L {
        self.advance_pg_sequence_if_needed(
          async fn(sql, params) { driver.query(sql, params) },
          max_existing,
        )
      }
      self.id_synced = true
    }
    @driver.Dialect::Sqlite => {
      let run_query = async fn(sql, params) { driver.query(sql, params) }
      self.sync_next_id_with_query(run_query)
      ignore(self.count_ids_on_sqlite(run_query, self.next_id - 1L, 0L))
      self.id_table_there = true
    }
  }
}

///|
/// Inserts a new entity record inside an active transaction and appends a `Create` mutation event.
/// For entities declaring `Entity.identity`, compiles an explicit target
/// `INSERT ... ON CONFLICT (<identity_cols>) DO NOTHING`:
/// - `rows_affected == 1`: emits `Create` and returns the newly inserted record.
/// - `rows_affected == 0`: re-selects the existing record by natural key in the same transaction
///   and returns it WITHOUT emitting a duplicate `Create` event.
/// Declared `UniqueConstraint` / `NonNullConstraint` violations always raise typed errors without being swallowed.
pub async fn ERStorage::create_in_tx(
  self : ERStorage,
  _cap : @kernel.Cap,
  tx : &@driver.TransactionConn,
  entity_name : String,
  data : Map[String, @driver.SqlValue],
  events : Array[RecordMutationEvent],
) -> Record raise StorageError {
  self.create_in_tx_with_ledger(
    tx,
    entity_name,
    data,
    events,
    MembershipLedger::new(),
  ) catch {
    err => raise self.sanitize_write_error(entity_name, data, err)
  }
}

///|
async fn ERStorage::create_in_tx_with_ledger(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  entity_name : String,
  data : Map[String, @driver.SqlValue],
  events : Array[RecordMutationEvent],
  ledger : MembershipLedger,
) -> Record raise StorageError {
  if self.table_map.is_abstract_entity(entity_name) {
    raise StorageError::InvalidRecord(
      "cannot directly create record on merged (abstract) entity '" +
      entity_name +
      "'; create via a concrete input entity instead",
    )
  }
  let merged_input_opt = self.table_map.get_merged_entity_input(entity_name)
  let mapping = match merged_input_opt {
    Some(inp) => self.require_entity(inp.physical_base_name)
    None => {
      match self.table_map.get_view(entity_name) {
        Some(v) if v.is_entity_view() =>
          raise StorageError::InvalidRecord(
            "cannot directly create record on filtered entity '" +
            entity_name +
            "'; create on base entity '" +
            v.resolved_base_name +
            "' instead",
          )
        _ => ()
      }
      self.require_entity(entity_name)
    }
  }
  let phys_entity_name = mapping.entity_name
  let insert_cols : Array[String] = []
  let placeholders : Array[String] = []
  let params : Array[@driver.SqlValue] = []
  let stored_fields : Map[String, @driver.SqlValue] = Map([])
  let changed_keys : Array[String] = []

  // Validate all supplied property names up front (including discriminator & sibling-column guards)
  let supplied_keys : Array[String] = []
  data.each(fn(k, _v) { supplied_keys.push(k) })
  for k in supplied_keys {
    if mapping.has_discriminator && k == merged_type_column_name {
      raise StorageError::InvalidRecord(
        "cannot explicitly set discriminator column '" +
        merged_type_column_name +
        "' on entity '" +
        entity_name +
        "'",
      )
    }
    match merged_input_opt {
      Some(inp) =>
        if !inp.writable_properties.contains(k) {
          raise StorageError::UnknownProperty(entity=entity_name, property=k)
        }
      None => ()
    }
    let _ = require_column(mapping, k)
  }

  let data = self.offload_external_blob_fields(
    entity_name,
    phys_entity_name,
    mapping.columns,
    data,
  )

  let (record_id, has_explicit_id) = match data.get("id") {
    Some(@driver.SqlValue::Text(s)) => {
      if s.length() == 0 {
        raise StorageError::InvalidRecord(
          "record id must not be empty for entity " + entity_name,
        )
      }
      (s, true)
    }
    Some(@driver.SqlValue::Int(i)) => (i.to_string(), true)
    Some(_) =>
      raise StorageError::InvalidRecord(
        "record id must be Text or Int for entity " + entity_name,
      )
    None => (self.allocate_id_in_tx(tx), false)
  }

  for col in mapping.columns {
    let (raw_value, was_populated) = if col.property_name == "id" {
      (@driver.SqlValue::Text(record_id), true)
    } else if mapping.has_discriminator &&
      col.property_name == merged_type_column_name {
      match merged_input_opt {
        Some(inp) => (@driver.SqlValue::Text(inp.discriminator_value), true)
        None => (@driver.SqlValue::Text(entity_name), true)
      }
    } else {
      match data.get(col.property_name) {
        Some(v) => (v, true)
        None =>
          match merged_input_opt {
            Some(inp) =>
              match inp.default_values.get(col.property_name) {
                Some(dv) => (dv, true)
                None => (@driver.SqlValue::Null, false)
              }
            None =>
              match col.default_value {
                Some(dv) => (dv, true)
                None => (@driver.SqlValue::Null, false)
              }
          }
      }
    }
    let db_val = self.encode_value_for_column(
      col,
      raw_value,
      of=entity_name,
      id=record_id,
    )
    let logical_val = self.decode_value_for_column(col, db_val)
    insert_cols.push(self.dialect.quote_identifier(col.column_name))
    params.push(db_val)
    placeholders.push(self.dialect.placeholder(params.length()))
    stored_fields.set(col.property_name, logical_val)
    if was_populated {
      changed_keys.push(col.property_name)
    }
  }

  // Enforce per-concrete-input required (non-nullable) properties on STI tables
  match merged_input_opt {
    Some(inp) =>
      for req_prop in inp.required_properties {
        match stored_fields.get(req_prop) {
          None | Some(@driver.SqlValue::Null) =>
            raise StorageError::InvalidRecord(
              "missing required property '" +
              req_prop +
              "' on entity '" +
              entity_name +
              "'",
            )
          Some(_) => ()
        }
      }
    None => ()
  }

  // Enforce declared CheckConstraints using exact BigInt/Decimal pre-write evaluation
  validate_check_constraints_for_row(
    phys_entity_name,
    mapping.managed_constraints,
    stored_fields,
  )

  // Collect cross-entity view before-checks for any populated inline FKs pointing to existing records
  let before_fk_checks = BeforeViewChecks::empty()
  for rname in self.table_map.relation_order {
    match self.table_map.get_relation(rname) {
      Some(rel) =>
        match rel.layout {
          RelationLayout::InlineForeignKey(host_entity~, fk_property~, ..) if host_entity ==
            phys_entity_name =>
            match stored_fields.get(fk_property) {
              Some(@driver.SqlValue::Text(ref_id)) if ref_id.length() > 0 => {
                let (src_ids, tgt_ids) = if rel.cardinality ==
                  @core.Cardinality::OneToMany {
                  ([ref_id], [])
                } else {
                  ([], [ref_id])
                }
                before_fk_checks.append_from(
                  self.collect_link_endpoint_checks_in_tx(
                    tx, rel, src_ids, tgt_ids,
                  ),
                )
              }
              _ => ()
            }
          _ => ()
        }
      None => ()
    }
  }

  match mapping.identity {
    Some(ident) => {
      for pname in ident.properties {
        match stored_fields.get(pname) {
          None | Some(@driver.SqlValue::Null) =>
            raise StorageError::InvalidRecord(
              "entity identity property '" +
              pname +
              "' must not be null on " +
              entity_name,
            )
          Some(_) => ()
        }
      }
      let qident_cols = ident.columns.map(fn(c) {
        self.dialect.quote_identifier(c)
      })
      let sql = "INSERT INTO " +
        self.dialect.quote_identifier(mapping.table_name) +
        " (" +
        insert_cols.join(", ") +
        ") VALUES (" +
        placeholders.join(", ") +
        ") ON CONFLICT (" +
        qident_cols.join(", ") +
        ") DO NOTHING"
      let exec_res = tx.execute(sql, params) catch {
        err =>
          raise classify_managed_write_error(
            self.dialect,
            phys_entity_name,
            mapping.managed_constraints,
            err,
            stored_fields,
          )
      }
      if exec_res.rows_affected > 0L {
        if has_explicit_id {
          self.observe_explicit_id_in_tx(tx, record_id)
        }
        let created = Record::new(fields=stored_fields)
        self.push_mutation_event(
          events,
          RecordMutationEvent::new(
            kind=@core.MutationEventKind::Create,
            record_name=phys_entity_name,
            record_id~,
            record=Some(created.clone()),
            old_record=None,
            changed_keys~,
          ),
        )
        self.emit_creation_view_events_in_tx(
          tx, phys_entity_name, record_id, created, events, ledger,
        )
        self.settle_before_view_checks_in_tx(
          tx, before_fk_checks, events, ledger,
        )
        created
      } else {
        // Set-semantic observe hit existing row: re-select in same transaction, no Create event
        let mut match_exp = MatchExp::All
        for i = 0; i < ident.properties.length(); i = i + 1 {
          let pname = ident.properties[i]
          let val = stored_fields.get(pname).unwrap_or(@driver.SqlValue::Null)
          let atom = MatchExp::Eq(pname, val)
          match_exp = if i == 0 { atom } else { MatchExp::And(match_exp, atom) }
        }
        match self.find_one_in_tx(tx, phys_entity_name, match_exp) {
          Some(existing) => existing
          None =>
            raise StorageError::InvalidRecord(
              "entity identity observe conflict did not find existing record for " +
              entity_name,
            )
        }
      }
    }
    None => {
      let sql = "INSERT INTO " +
        self.dialect.quote_identifier(mapping.table_name) +
        " (" +
        insert_cols.join(", ") +
        ") VALUES (" +
        placeholders.join(", ") +
        ")"
      try {
        let _ = tx.execute(sql, params)
      } catch {
        err =>
          raise classify_managed_write_error(
            self.dialect,
            phys_entity_name,
            mapping.managed_constraints,
            err,
            stored_fields,
          )
      }
      if has_explicit_id {
        self.observe_explicit_id_in_tx(tx, record_id)
      }
      let created = Record::new(fields=stored_fields)
      self.push_mutation_event(
        events,
        RecordMutationEvent::new(
          kind=@core.MutationEventKind::Create,
          record_name=phys_entity_name,
          record_id~,
          record=Some(created.clone()),
          old_record=None,
          changed_keys~,
        ),
      )
      self.emit_creation_view_events_in_tx(
        tx, phys_entity_name, record_id, created, events, ledger,
      )
      self.settle_before_view_checks_in_tx(tx, before_fk_checks, events, ledger)
      created
    }
  }
}

///|
priv struct PreparedBatchCreateRow {
  record_id : String
  db_values : Array[@driver.SqlValue]
  stored_fields : Map[String, @driver.SqlValue]
  changed_keys : Array[String]
}

///|
/// Inserts a batch of entity records inside a single active transaction using chunked
/// multi-row parameterized `INSERT INTO ... VALUES (...), (...)` statements while
/// preserving full property validation, default values, `CheckConstraint` checks,
/// `@storageMode(ExternalBlobRef)` offloading, view membership events, and secret-sanitized
/// constraint classification.
pub async fn ERStorage::create_batch_in_tx(
  self : ERStorage,
  _cap : @kernel.Cap,
  tx : &@driver.TransactionConn,
  entity_name : String,
  rows : Array[Map[String, @driver.SqlValue]],
  events : Array[RecordMutationEvent],
) -> Array[Record] raise StorageError {
  self.create_batch_in_tx_with_ledger(
    tx,
    entity_name,
    rows,
    events,
    MembershipLedger::new(),
  ) catch {
    err => {
      let all_secrets : Array[String] = []
      for row in rows {
        for sv in self.collect_record_secret_values(entity_name, row) {
          all_secrets.push(sv)
        }
      }
      raise sanitize_storage_error(err, all_secrets)
    }
  }
}

///|
async fn ERStorage::create_batch_in_tx_with_ledger(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  entity_name : String,
  rows : Array[Map[String, @driver.SqlValue]],
  events : Array[RecordMutationEvent],
  ledger : MembershipLedger,
) -> Array[Record] raise StorageError {
  if self.table_map.is_abstract_entity(entity_name) {
    raise StorageError::InvalidRecord(
      "cannot directly create record on merged (abstract) entity '" +
      entity_name +
      "'; create via a concrete input entity instead",
    )
  }
  let merged_input_opt = self.table_map.get_merged_entity_input(entity_name)
  let mapping = match merged_input_opt {
    Some(inp) => self.require_entity(inp.physical_base_name)
    None => {
      match self.table_map.get_view(entity_name) {
        Some(v) if v.is_entity_view() =>
          raise StorageError::InvalidRecord(
            "cannot directly create record on filtered entity '" +
            entity_name +
            "'; create on base entity '" +
            v.resolved_base_name +
            "' instead",
          )
        _ => ()
      }
      self.require_entity(entity_name)
    }
  }
  if rows.length() == 0 {
    return []
  }

  // Entities with natural-key `Entity.identity` require per-row set-semantic observe
  // (handling intra-batch and pre-existing duplicate keys deterministically in the same tx).
  if mapping.identity is Some(_) {
    let created_rows : Array[Record] = []
    for row_data in rows {
      created_rows.push(
        self.create_in_tx_with_ledger(tx, entity_name, row_data, events, ledger),
      )
    }
    return created_rows
  }

  let phys_entity_name = mapping.entity_name
  // Count rows needing auto-allocated IDs and allocate them in one batch round-trip
  let mut auto_id_needed = 0
  for row_data in rows {
    if !row_data.contains("id") {
      auto_id_needed = auto_id_needed + 1
    }
  }
  let allocated_ids = self.allocate_ids_batch_in_tx(tx, auto_id_needed)
  let mut auto_id_cursor = 0

  // Pre-collect inline FK relations hosted on this physical entity once for the whole batch
  let hosted_inline_fks : Array[(RelationMapping, String)] = []
  for rname in self.table_map.relation_order {
    match self.table_map.get_relation(rname) {
      Some(rel) =>
        match rel.layout {
          RelationLayout::InlineForeignKey(host_entity~, fk_property~, ..) if host_entity ==
            phys_entity_name => hosted_inline_fks.push((rel, fk_property))
          _ => ()
        }
      None => ()
    }
  }

  let prepared : Array[PreparedBatchCreateRow] = []
  let before_fk_checks = BeforeViewChecks::empty()
  let mut max_explicit_auto_id : Int64? = None

  for row_data in rows {
    let supplied_keys : Array[String] = []
    row_data.each(fn(k, _v) { supplied_keys.push(k) })
    for k in supplied_keys {
      if mapping.has_discriminator && k == merged_type_column_name {
        raise StorageError::InvalidRecord(
          "cannot explicitly set discriminator column '" +
          merged_type_column_name +
          "' on entity '" +
          entity_name +
          "'",
        )
      }
      match merged_input_opt {
        Some(inp) =>
          if !inp.writable_properties.contains(k) {
            raise StorageError::UnknownProperty(entity=entity_name, property=k)
          }
        None => ()
      }
      let _ = require_column(mapping, k)
    }

    let data = self.offload_external_blob_fields(
      entity_name,
      phys_entity_name,
      mapping.columns,
      row_data,
    )

    let (record_id, has_explicit_id) = match data.get("id") {
      Some(@driver.SqlValue::Text(s)) => {
        if s.length() == 0 {
          raise StorageError::InvalidRecord(
            "record id must not be empty for entity " + entity_name,
          )
        }
        (s, true)
      }
      Some(@driver.SqlValue::Int(i)) => (i.to_string(), true)
      Some(_) =>
        raise StorageError::InvalidRecord(
          "record id must be Text or Int for entity " + entity_name,
        )
      None => {
        let id = allocated_ids[auto_id_cursor]
        auto_id_cursor = auto_id_cursor + 1
        (id, false)
      }
    }

    if has_explicit_id {
      match parse_auto_id_num(record_id) {
        Some(n) =>
          match max_explicit_auto_id {
            Some(prev) => if n > prev { max_explicit_auto_id = Some(n) }
            None => max_explicit_auto_id = Some(n)
          }
        None => ()
      }
    }

    let db_values : Array[@driver.SqlValue] = []
    let stored_fields : Map[String, @driver.SqlValue] = Map([])
    let changed_keys : Array[String] = []

    for col in mapping.columns {
      let (raw_value, was_populated) = if col.property_name == "id" {
        (@driver.SqlValue::Text(record_id), true)
      } else if mapping.has_discriminator &&
        col.property_name == merged_type_column_name {
        match merged_input_opt {
          Some(inp) => (@driver.SqlValue::Text(inp.discriminator_value), true)
          None => (@driver.SqlValue::Text(entity_name), true)
        }
      } else {
        match data.get(col.property_name) {
          Some(v) => (v, true)
          None =>
            match merged_input_opt {
              Some(inp) =>
                match inp.default_values.get(col.property_name) {
                  Some(dv) => (dv, true)
                  None => (@driver.SqlValue::Null, false)
                }
              None =>
                match col.default_value {
                  Some(dv) => (dv, true)
                  None => (@driver.SqlValue::Null, false)
                }
            }
        }
      }
      let db_val = self.encode_value_for_column(
        col,
        raw_value,
        of=entity_name,
        id=record_id,
      )
      let logical_val = self.decode_value_for_column(col, db_val)
      db_values.push(db_val)
      stored_fields.set(col.property_name, logical_val)
      if was_populated {
        changed_keys.push(col.property_name)
      }
    }

    match merged_input_opt {
      Some(inp) =>
        for req_prop in inp.required_properties {
          match stored_fields.get(req_prop) {
            None | Some(@driver.SqlValue::Null) =>
              raise StorageError::InvalidRecord(
                "missing required property '" +
                req_prop +
                "' on entity '" +
                entity_name +
                "'",
              )
            Some(_) => ()
          }
        }
      None => ()
    }

    validate_check_constraints_for_row(
      phys_entity_name,
      mapping.managed_constraints,
      stored_fields,
    )

    for pair in hosted_inline_fks {
      let (rel, fk_property) = pair
      match stored_fields.get(fk_property) {
        Some(@driver.SqlValue::Text(ref_id)) if ref_id.length() > 0 => {
          let (src_ids, tgt_ids) = if rel.cardinality ==
            @core.Cardinality::OneToMany {
            ([ref_id], [])
          } else {
            ([], [ref_id])
          }
          before_fk_checks.append_from(
            self.collect_link_endpoint_checks_in_tx(tx, rel, src_ids, tgt_ids),
          )
        }
        _ => ()
      }
    }

    prepared.push({ record_id, db_values, stored_fields, changed_keys, })
  }

  let insert_cols : Array[String] = []
  for col in mapping.columns {
    insert_cols.push(self.dialect.quote_identifier(col.column_name))
  }
  let cols_per_row = mapping.columns.length()
  let max_params = match self.dialect {
    @driver.Dialect::Sqlite => 900
    @driver.Dialect::Postgres => 4000
  }
  let chunk_size = if cols_per_row <= 0 {
    1
  } else {
    let c = max_params / cols_per_row
    if c < 1 {
      1
    } else {
      c
    }
  }
  let sql_prefix = "INSERT INTO " +
    self.dialect.quote_identifier(mapping.table_name) +
    " (" +
    insert_cols.join(", ") +
    ") VALUES "

  let mut start = 0
  while start < prepared.length() {
    let end = if start + chunk_size < prepared.length() {
      start + chunk_size
    } else {
      prepared.length()
    }
    let chunk_params : Array[@driver.SqlValue] = []
    let value_tuples : Array[String] = []
    for i = start; i < end; i = i + 1 {
      let row_ph : Array[String] = []
      for v in prepared[i].db_values {
        chunk_params.push(v)
        row_ph.push(self.dialect.placeholder(chunk_params.length()))
      }
      value_tuples.push("(" + row_ph.join(", ") + ")")
    }
    let sql = sql_prefix + value_tuples.join(", ")
    try {
      let _ = tx.execute(sql, chunk_params)
    } catch {
      err => {
        let mut classified = classify_managed_write_error(
          self.dialect,
          phys_entity_name,
          mapping.managed_constraints,
          err,
          prepared[start].stored_fields,
        )
        // If SQLite partial unique constraint needs per-row predicate evaluation, check chunk rows
        match classified {
          StorageError::Driver(_) =>
            for i = start + 1; i < end; i = i + 1 {
              let candidate = classify_managed_write_error(
                self.dialect,
                phys_entity_name,
                mapping.managed_constraints,
                err,
                prepared[i].stored_fields,
              )
              match candidate {
                StorageError::Driver(_) => ()
                _ => {
                  classified = candidate
                  break
                }
              }
            }
          _ => ()
        }
        raise classified
      }
    }
    start = end
  }

  match max_explicit_auto_id {
    Some(n) => self.observe_explicit_id_in_tx(tx, "rec_" + n.to_string())
    None => ()
  }

  let created_records : Array[Record] = []
  for item in prepared {
    let created = Record::new(fields=item.stored_fields)
    self.push_mutation_event(
      events,
      RecordMutationEvent::new(
        kind=@core.MutationEventKind::Create,
        record_name=phys_entity_name,
        record_id=item.record_id,
        record=Some(created.clone()),
        old_record=None,
        changed_keys=item.changed_keys,
      ),
    )
    self.emit_creation_view_events_in_tx(
      tx,
      phys_entity_name,
      item.record_id,
      created,
      events,
      ledger,
    )
    created_records.push(created)
  }
  self.settle_before_view_checks_in_tx(tx, before_fk_checks, events, ledger)
  created_records
}

///|
fn extract_visible_fields(
  full_fields : Map[String, @driver.SqlValue],
  visible_props : Array[String],
) -> Map[String, @driver.SqlValue] {
  let out : Map[String, @driver.SqlValue] = Map([])
  for p in visible_props {
    match full_fields.get(p) {
      Some(v) => out.set(p, v)
      None => ()
    }
  }
  out
}

///|
fn append_unique_str(list : Array[String], item : String) -> Unit {
  if !list.contains(item) {
    list.push(item)
  }
}

///|
fn[T] slice_with_modifier(items : Array[T], modifier : Modifier?) -> Array[T] {
  match modifier {
    None => items
    Some(m) => {
      let start = match m.offset {
        Some(o) if o > 0 => o
        _ => 0
      }
      if start >= items.length() {
        return []
      }
      let end = match m.limit {
        Some(l) => {
          if l <= 0 {
            return []
          }
          let candidate = start + l
          if candidate < items.length() {
            candidate
          } else {
            items.length()
          }
        }
        None => items.length()
      }
      let out : Array[T] = []
      for i = start; i < end; i = i + 1 {
        out.push(items[i])
      }
      out
    }
  }
}

///|
fn ERStorage::validate_nested_query_tree(
  self : ERStorage,
  parent_entity : String,
  sub_nodes : Array[NestedRelationQueryNode],
  child_indices : Array[Int32],
  visiting : Map[Int32, Bool],
) -> Array[String] raise StorageError {
  let needed_parent_fks : Array[String] = []
  for idx in child_indices {
    if idx < 0 || idx >= sub_nodes.length() {
      raise StorageError::InvalidQuery(
        "RelationQuery child index " +
        idx.to_string() +
        " out of bounds (sub_nodes length " +
        sub_nodes.length().to_string() +
        ")",
      )
    }
    if visiting.contains(idx) {
      raise StorageError::InvalidQuery(
        "RelationQuery sub_nodes contains a cycle at index " + idx.to_string(),
      )
    }
    visiting.set(idx, true)
    let node = sub_nodes[idx]
    let endpoint = self.require_relation_endpoint(parent_entity, node.property)
    let (rel_mapping, _) = self.resolve_relation_target(endpoint.relation_name)
    let (target_mapping, _) = self.resolve_entity_target(endpoint.target_entity)
    let _ = expand_field_list(
      target_mapping,
      node.fields,
      "NestedRelationQueryNode.fields(" + node.property + ")",
    )
    let dummy_params : Array[@driver.SqlValue] = []
    let _ = self.compile_match_exp_with_alias(
      target_mapping,
      node.match_exp,
      "t0",
      dummy_params,
      1,
    )
    self.validate_modifier(target_mapping, node.modifier)
    match rel_mapping.layout {
      RelationLayout::InlineForeignKey(fk_property~, ..) =>
        if is_fk_on_outer(rel_mapping, endpoint.direction) {
          append_unique_str(needed_parent_fks, fk_property)
        }
      RelationLayout::JoinTable(..) => ()
    }
    if node.child_indices.length() > 0 {
      let _ = self.validate_nested_query_tree(
        endpoint.target_entity,
        sub_nodes,
        node.child_indices,
        visiting,
      )
    }
    visiting.remove(idx)
  }
  needed_parent_fks
}

///|
fn ERStorage::collect_child_fk_props(
  self : ERStorage,
  parent_entity : String,
  sub_nodes : Array[NestedRelationQueryNode],
  child_indices : Array[Int32],
) -> Array[String] raise StorageError {
  let out : Array[String] = []
  for idx in child_indices {
    let node = sub_nodes[idx]
    let endpoint = self.require_relation_endpoint(parent_entity, node.property)
    let (rel_mapping, _) = self.resolve_relation_target(endpoint.relation_name)
    match rel_mapping.layout {
      RelationLayout::InlineForeignKey(fk_property~, ..) =>
        if is_fk_on_outer(rel_mapping, endpoint.direction) {
          append_unique_str(out, fk_property)
        }
      RelationLayout::JoinTable(..) => ()
    }
  }
  out
}

///|
/// Maximum parent/FK IDs bound per `IN (...)` chunk during batch relation hydration.
/// Chosen as 400 so even self-symmetric `UNION ALL` (which binds each chunk twice = 800)
/// stays safely below SQLite's 999 variable limit while keeping SQL count O(levels * ceil(N/400)).
let hydration_in_chunk_size : Int32 = 400

///|
/// Fetches related target rows for a batch of parent internal records, preserving cross-dialect SQL `ORDER BY`
/// and applying per-parent `offset`/`limit` from `modifier`.
/// Returns an array aligned 1-to-1 with `parent_internals`, where each element is a list of
/// `(visible_fields, full_internal_fields)` pairs.
async fn ERStorage::fetch_relation_batch(
  self : ERStorage,
  run_query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow],
  parent_entity : String,
  parent_internals : Array[Map[String, @driver.SqlValue]],
  rel_prop : String,
  fields : Array[String],
  extra_internal_props : Array[String],
  match_exp : MatchExp,
  modifier : Modifier?,
) -> (
  RelationEndpoint,
  Array[Array[(Map[String, @driver.SqlValue], Map[String, @driver.SqlValue])]],
) raise StorageError {
  let (parent_mapping, _) = self.resolve_entity_target(parent_entity)
  let endpoint = self.require_relation_endpoint(parent_entity, rel_prop)
  let (rel_mapping, rel_view_opt) = self.resolve_relation_target(
    endpoint.relation_name,
  )
  let (target_mapping, target_view_match_opt) = self.resolve_entity_target(
    endpoint.target_entity,
  )
  let effective_match = match target_view_match_opt {
    Some(tvm) => MatchExp::And(tvm, match_exp)
    None => match_exp
  }
  let target_visible_props = expand_field_list(
    target_mapping,
    fields,
    "RelationQuery.fields(" + rel_prop + ")",
  )
  let per_parent_out : Array[
    Array[(Map[String, @driver.SqlValue], Map[String, @driver.SqlValue])],
  ] = []
  if parent_internals.length() == 0 {
    return (endpoint, per_parent_out)
  }

  let target_select_props : Array[String] = []
  for p in target_visible_props {
    target_select_props.push(p)
  }
  append_unique_str(target_select_props, "id")
  for ep in extra_internal_props {
    append_unique_str(target_select_props, ep)
  }
  let order_by = match modifier {
    Some(m) => m.order_by
    None => []
  }

  match rel_mapping.layout {
    RelationLayout::InlineForeignKey(fk_property~, fk_column~, ..) =>
      match rel_view_opt {
        Some(rv) => {
          // FilteredRelation over InlineForeignKey: join parent + target so source.*/target.* predicates compile in single SQL per chunk
          let parent_ids : Array[String] = []
          for pf in parent_internals {
            match pf.get("id") {
              Some(@driver.SqlValue::Text(pid)) =>
                append_unique_str(parent_ids, pid)
              _ => ()
            }
          }
          if parent_ids.length() == 0 {
            for _i = 0; _i < parent_internals.length(); _i = _i + 1 {
              per_parent_out.push([])
            }
            return (endpoint, per_parent_out)
          }
          let parent_alias = "p0"
          let target_alias = "t0"
          let parent_key_col = "__axiom_parent_id"
          let cols : Array[String] = [
            self.qualified_col(parent_alias, "id") +
            " AS " +
            self.dialect.quote_identifier(parent_key_col),
          ]
          for prop_name in target_select_props {
            let col = require_column(target_mapping, prop_name)
            cols.push(
              self.qualified_col(target_alias, col.column_name) +
              " AS " +
              self.dialect.quote_identifier(col.property_name),
            )
          }
          let src_m = self.require_entity(rel_mapping.source_entity)
          let tgt_m = self.require_entity(rel_mapping.target_entity)
          let (src_a, tgt_a) = match endpoint.direction {
            RelationDirection::SourceToTarget => (parent_alias, target_alias)
            RelationDirection::TargetToSource => (target_alias, parent_alias)
          }
          let join_cond = if is_fk_on_outer(rel_mapping, endpoint.direction) {
            self.qualified_col(target_alias, "id") +
            " = " +
            self.qualified_col(parent_alias, fk_column)
          } else {
            self.qualified_col(target_alias, fk_column) +
            " = " +
            self.qualified_col(parent_alias, "id")
          }
          let grouped : Map[
            String,
            Array[
              (Map[String, @driver.SqlValue], Map[String, @driver.SqlValue]),
            ],
          ] = Map([])
          for pid_chunk in chunk_strings(parent_ids, hydration_in_chunk_size) {
            let params : Array[@driver.SqlValue] = []
            let in_ph : Array[String] = []
            for pid in pid_chunk {
              params.push(@driver.SqlValue::Text(pid))
              in_ph.push(self.dialect.placeholder(params.length()))
            }
            let (rv_sql, na1) = self.compile_relation_match_exp_with_aliases(
              rel_mapping,
              src_m,
              tgt_m,
              rv.resolved_match_exp,
              None,
              src_a,
              tgt_a,
              params,
              1,
            )
            let (inner_sql, na2) = self.compile_match_exp_with_alias(
              target_mapping, effective_match, target_alias, params, na1,
            )
            let (order_sql, _) = self.compile_order_by_sql(
              target_mapping, order_by, target_alias, params, na2,
            )
            let sql = "SELECT " +
              cols.join(", ") +
              " FROM " +
              self.dialect.quote_identifier(parent_mapping.table_name) +
              " AS " +
              self.dialect.quote_identifier(parent_alias) +
              " INNER JOIN " +
              self.dialect.quote_identifier(target_mapping.table_name) +
              " AS " +
              self.dialect.quote_identifier(target_alias) +
              " ON " +
              join_cond +
              " WHERE " +
              self.qualified_col(parent_alias, "id") +
              " IN (" +
              in_ph.join(", ") +
              ") AND (" +
              rv_sql +
              ") AND (" +
              inner_sql +
              ")" +
              order_sql
            let rows = self.checked_run_query(run_query, sql, params)
            for row in rows {
              let decoded = self.decode_row_to_fields(
                target_mapping.column_by_property,
                row,
              )
              match decoded.get(parent_key_col) {
                Some(@driver.SqlValue::Text(pid)) => {
                  let vis = extract_visible_fields(
                    decoded, target_visible_props,
                  )
                  let bucket = match grouped.get(pid) {
                    Some(arr) => arr
                    None => {
                      let arr : Array[
                        (
                          Map[String, @driver.SqlValue],
                          Map[String, @driver.SqlValue],
                        ),
                      ] = []
                      grouped.set(pid, arr)
                      arr
                    }
                  }
                  bucket.push((vis, decoded))
                }
                _ => ()
              }
            }
          }
          for i = 0; i < parent_internals.length(); i = i + 1 {
            let list : Array[
              (Map[String, @driver.SqlValue], Map[String, @driver.SqlValue]),
            ] = match parent_internals[i].get("id") {
              Some(@driver.SqlValue::Text(pid)) =>
                match grouped.get(pid) {
                  Some(arr) =>
                    arr.map(fn(pair) {
                      let vis_copy : Map[String, @driver.SqlValue] = Map([])
                      pair.0.each(fn(k, v) { vis_copy.set(k, v) })
                      let full_copy : Map[String, @driver.SqlValue] = Map([])
                      pair.1.each(fn(k, v) { full_copy.set(k, v) })
                      (vis_copy, full_copy)
                    })
                  None => []
                }
              _ => []
            }
            per_parent_out.push(slice_with_modifier(list, modifier))
          }
        }
        None =>
          if is_fk_on_outer(rel_mapping, endpoint.direction) {
            let distinct_fk_ids : Array[String] = []
            for pf in parent_internals {
              match pf.get(fk_property) {
                Some(@driver.SqlValue::Text(fk_id)) =>
                  append_unique_str(distinct_fk_ids, fk_id)
                _ => ()
              }
            }
            if distinct_fk_ids.length() == 0 {
              for _i = 0; _i < parent_internals.length(); _i = _i + 1 {
                per_parent_out.push([])
              }
              return (endpoint, per_parent_out)
            }
            let order_only_mod : Modifier? = if order_by.length() > 0 {
              Some(Modifier::new(order_by~))
            } else {
              None
            }
            let by_id : Map[
              String,
              (Map[String, @driver.SqlValue], Map[String, @driver.SqlValue]),
            ] = Map([])
            for
              fk_chunk in chunk_strings(
                distinct_fk_ids, hydration_in_chunk_size,
              ) {
              let id_vals = fk_chunk.map(fn(s) { @driver.SqlValue::Text(s) })
              let combined_match = MatchExp::And(
                MatchExp::In("id", id_vals),
                effective_match,
              )
              let (sql, params) = self.build_select_sql_for_props(
                target_mapping,
                target_select_props,
                combined_match,
                modifier=order_only_mod,
              )
              let rows = run_query(sql, params) catch {
                err => raise lift_driver_or_storage_error(err)
              }
              for row in rows {
                let decoded = self.decode_row_to_fields(
                  target_mapping.column_by_property,
                  row,
                )
                match decoded.get("id") {
                  Some(@driver.SqlValue::Text(tid)) => {
                    let vis = extract_visible_fields(
                      decoded, target_visible_props,
                    )
                    by_id.set(tid, (vis, decoded))
                  }
                  _ => ()
                }
              }
            }
            for i = 0; i < parent_internals.length(); i = i + 1 {
              let single_list : Array[
                (Map[String, @driver.SqlValue], Map[String, @driver.SqlValue]),
              ] = match parent_internals[i].get(fk_property) {
                Some(@driver.SqlValue::Text(fk_id)) =>
                  match by_id.get(fk_id) {
                    Some((vis, full)) => {
                      let vis_copy : Map[String, @driver.SqlValue] = Map([])
                      vis.each(fn(k, v) { vis_copy.set(k, v) })
                      let full_copy : Map[String, @driver.SqlValue] = Map([])
                      full.each(fn(k, v) { full_copy.set(k, v) })
                      [(vis_copy, full_copy)]
                    }
                    None => []
                  }
                _ => []
              }
              per_parent_out.push(slice_with_modifier(single_list, modifier))
            }
          } else {
            let parent_ids : Array[String] = []
            for pf in parent_internals {
              match pf.get("id") {
                Some(@driver.SqlValue::Text(pid)) =>
                  append_unique_str(parent_ids, pid)
                _ => ()
              }
            }
            if parent_ids.length() == 0 {
              for _i = 0; _i < parent_internals.length(); _i = _i + 1 {
                per_parent_out.push([])
              }
              return (endpoint, per_parent_out)
            }
            append_unique_str(target_select_props, fk_property)
            let order_only_mod : Modifier? = if order_by.length() > 0 {
              Some(Modifier::new(order_by~))
            } else {
              None
            }
            let grouped : Map[
              String,
              Array[
                (Map[String, @driver.SqlValue], Map[String, @driver.SqlValue]),
              ],
            ] = Map([])
            for pid_chunk in chunk_strings(parent_ids, hydration_in_chunk_size) {
              let id_vals = pid_chunk.map(fn(s) { @driver.SqlValue::Text(s) })
              let combined_match = MatchExp::And(
                MatchExp::In(fk_property, id_vals),
                effective_match,
              )
              let (sql, params) = self.build_select_sql_for_props(
                target_mapping,
                target_select_props,
                combined_match,
                modifier=order_only_mod,
              )
              let rows = run_query(sql, params) catch {
                err => raise lift_driver_or_storage_error(err)
              }
              for row in rows {
                let decoded = self.decode_row_to_fields(
                  target_mapping.column_by_property,
                  row,
                )
                match decoded.get(fk_property) {
                  Some(@driver.SqlValue::Text(pid)) => {
                    let vis = extract_visible_fields(
                      decoded, target_visible_props,
                    )
                    let bucket = match grouped.get(pid) {
                      Some(arr) => arr
                      None => {
                        let arr : Array[
                          (
                            Map[String, @driver.SqlValue],
                            Map[String, @driver.SqlValue],
                          ),
                        ] = []
                        grouped.set(pid, arr)
                        arr
                      }
                    }
                    bucket.push((vis, decoded))
                  }
                  _ => ()
                }
              }
            }
            for i = 0; i < parent_internals.length(); i = i + 1 {
              let list : Array[
                (Map[String, @driver.SqlValue], Map[String, @driver.SqlValue]),
              ] = match parent_internals[i].get("id") {
                Some(@driver.SqlValue::Text(pid)) =>
                  match grouped.get(pid) {
                    Some(arr) =>
                      arr.map(fn(pair) {
                        let vis_copy : Map[String, @driver.SqlValue] = Map([])
                        pair.0.each(fn(k, v) { vis_copy.set(k, v) })
                        let full_copy : Map[String, @driver.SqlValue] = Map([])
                        pair.1.each(fn(k, v) { full_copy.set(k, v) })
                        (vis_copy, full_copy)
                      })
                    None => []
                  }
                _ => []
              }
              per_parent_out.push(slice_with_modifier(list, modifier))
            }
          }
      }
    RelationLayout::JoinTable(table_name~, source_column~, target_column~) => {
      let parent_ids : Array[String] = []
      for pf in parent_internals {
        match pf.get("id") {
          Some(@driver.SqlValue::Text(pid)) =>
            append_unique_str(parent_ids, pid)
          _ => ()
        }
      }
      if parent_ids.length() == 0 {
        for _i = 0; _i < parent_internals.length(); _i = _i + 1 {
          per_parent_out.push([])
        }
        return (endpoint, per_parent_out)
      }
      let target_alias = "t0"
      let join_alias = "j0"
      let parent_alias = "p0"
      let parent_key_col = "__axiom_parent_id"
      let is_sym_self = rel_mapping.is_symmetric &&
        rel_mapping.source_entity == rel_mapping.target_entity

      let grouped : Map[
        String,
        Array[(Map[String, @driver.SqlValue], Map[String, @driver.SqlValue])],
      ] = Map([])
      let seen_per_parent : Map[String, Map[String, Bool]] = Map([])

      for pid_chunk in chunk_strings(parent_ids, hydration_in_chunk_size) {
        let rows = if is_sym_self {
          let params : Array[@driver.SqlValue] = []
          let ob_is_text : Array[Bool] = Array::make(order_by.length(), false)
          let build_branch = fn(
            outer_join_col : String,
            target_join_col : String,
            is_forward : Bool,
          ) -> String raise StorageError {
            let cols : Array[String] = [
              self.qualified_col(join_alias, outer_join_col) +
              " AS " +
              self.dialect.quote_identifier(parent_key_col),
            ]
            for prop_name in target_select_props {
              let col = require_column(target_mapping, prop_name)
              cols.push(
                self.qualified_col(target_alias, col.column_name) +
                " AS " +
                self.dialect.quote_identifier(col.property_name),
              )
            }
            let mut next_a = 1
            for k = 0; k < order_by.length(); k = k + 1 {
              let ob = order_by[k]
              let ob_prop = match ob.expr {
                OrderByExpr::Property(p) => p
                OrderByExpr::Distance(..) =>
                  raise StorageError::Unsupported(
                    "OrderByExpr::Distance is not supported inside nested relation hydration modifier",
                  )
              }
              let (expr_sql, col, na) = match
                self.resolve_scalar_path(
                  target_mapping, ob_prop, target_alias, params, next_a,
                ) {
                ResolvedScalarPath::DirectOrToOne(
                  sql_expr~,
                  col~,
                  next_alias=n,
                  ..
                ) => (sql_expr, col, n)
                ResolvedScalarPath::ToManyChain(..) =>
                  raise StorageError::InvalidQuery(
                    "OrderBy does not support to-many relation path '" +
                    ob_prop +
                    "'",
                  )
              }
              ob_is_text[k] = col.logical_kind == ColumnLogicalKind::Text
              next_a = na
              cols.push(
                expr_sql +
                " AS " +
                self.dialect.quote_identifier("__axiom_ob_" + k.to_string()),
              )
            }
            let in_placeholders : Array[String] = []
            for pid in pid_chunk {
              params.push(@driver.SqlValue::Text(pid))
              in_placeholders.push(self.dialect.placeholder(params.length()))
            }
            let (parent_join_sql, view_clause) = match rel_view_opt {
              Some(rv) => {
                let src_m = self.require_entity(rel_mapping.source_entity)
                let tgt_m = self.require_entity(rel_mapping.target_entity)
                let (src_a, tgt_a) = if is_forward {
                  (parent_alias, target_alias)
                } else {
                  (target_alias, parent_alias)
                }
                let (rv_sql, na) = self.compile_relation_match_exp_with_aliases(
                  rel_mapping,
                  src_m,
                  tgt_m,
                  rv.resolved_match_exp,
                  Some(join_alias),
                  src_a,
                  tgt_a,
                  params,
                  next_a,
                )
                next_a = na
                (
                  " INNER JOIN " +
                  self.dialect.quote_identifier(parent_mapping.table_name) +
                  " AS " +
                  self.dialect.quote_identifier(parent_alias) +
                  " ON " +
                  self.qualified_col(parent_alias, "id") +
                  " = " +
                  self.qualified_col(join_alias, outer_join_col),
                  " AND (" + rv_sql + ")",
                )
              }
              None => ("", "")
            }
            let (inner_sql, _) = self.compile_match_exp_with_alias(
              target_mapping, effective_match, target_alias, params, next_a,
            )
            "SELECT " +
            cols.join(", ") +
            " FROM " +
            self.dialect.quote_identifier(table_name) +
            " AS " +
            self.dialect.quote_identifier(join_alias) +
            parent_join_sql +
            " INNER JOIN " +
            self.dialect.quote_identifier(target_mapping.table_name) +
            " AS " +
            self.dialect.quote_identifier(target_alias) +
            " ON " +
            self.qualified_col(target_alias, "id") +
            " = " +
            self.qualified_col(join_alias, target_join_col) +
            " WHERE " +
            self.qualified_col(join_alias, outer_join_col) +
            " IN (" +
            in_placeholders.join(", ") +
            ")" +
            view_clause +
            " AND (" +
            inner_sql +
            ")"
          }
          let b1 = build_branch(source_column, target_column, true)
          let b2 = build_branch(target_column, source_column, false)
          let outer_ob_clauses : Array[String] = []
          for k = 0; k < order_by.length(); k = k + 1 {
            let ob_expr = if self.dialect == @driver.Dialect::Postgres &&
              ob_is_text[k] {
              self.qualified_col("u0", "__axiom_ob_" + k.to_string()) +
              " COLLATE \"C\""
            } else {
              self.qualified_col("u0", "__axiom_ob_" + k.to_string())
            }
            outer_ob_clauses.push(
              ob_expr + " " + order_by_direction_and_nulls_sql(order_by[k]),
            )
          }
          let needs_tiebreaker = order_by.length() == 0 ||
            order_by[order_by.length() - 1].property != "id"
          if needs_tiebreaker {
            outer_ob_clauses.push(self.collated_id_expr("u0") + " ASC")
          }
          let sql = "SELECT * FROM (" +
            b1 +
            " UNION ALL " +
            b2 +
            ") AS " +
            self.dialect.quote_identifier("u0") +
            " ORDER BY " +
            outer_ob_clauses.join(", ")
          self.checked_run_query(run_query, sql, params)
        } else {
          let (outer_join_col, target_join_col) = match endpoint.direction {
            RelationDirection::SourceToTarget => (source_column, target_column)
            RelationDirection::TargetToSource => (target_column, source_column)
          }
          let cols : Array[String] = [
            self.qualified_col(join_alias, outer_join_col) +
            " AS " +
            self.dialect.quote_identifier(parent_key_col),
          ]
          for prop_name in target_select_props {
            let col = require_column(target_mapping, prop_name)
            cols.push(
              self.qualified_col(target_alias, col.column_name) +
              " AS " +
              self.dialect.quote_identifier(col.property_name),
            )
          }
          let params : Array[@driver.SqlValue] = []
          let in_placeholders : Array[String] = []
          for pid in pid_chunk {
            params.push(@driver.SqlValue::Text(pid))
            in_placeholders.push(self.dialect.placeholder(params.length()))
          }
          let mut cur_a = 1
          let (parent_join_sql, view_clause) = match rel_view_opt {
            Some(rv) => {
              let src_m = self.require_entity(rel_mapping.source_entity)
              let tgt_m = self.require_entity(rel_mapping.target_entity)
              let (src_a, tgt_a) = match endpoint.direction {
                RelationDirection::SourceToTarget =>
                  (parent_alias, target_alias)
                RelationDirection::TargetToSource =>
                  (target_alias, parent_alias)
              }
              let (rv_sql, na) = self.compile_relation_match_exp_with_aliases(
                rel_mapping,
                src_m,
                tgt_m,
                rv.resolved_match_exp,
                Some(join_alias),
                src_a,
                tgt_a,
                params,
                cur_a,
              )
              cur_a = na
              (
                " INNER JOIN " +
                self.dialect.quote_identifier(parent_mapping.table_name) +
                " AS " +
                self.dialect.quote_identifier(parent_alias) +
                " ON " +
                self.qualified_col(parent_alias, "id") +
                " = " +
                self.qualified_col(join_alias, outer_join_col),
                " AND (" + rv_sql + ")",
              )
            }
            None => ("", "")
          }
          let (inner_sql, after_where_alias) = self.compile_match_exp_with_alias(
            target_mapping, effective_match, target_alias, params, cur_a,
          )
          cur_a = after_where_alias
          let (order_sql, _) = self.compile_order_by_sql(
            target_mapping, order_by, target_alias, params, cur_a,
          )
          let sql = "SELECT " +
            cols.join(", ") +
            " FROM " +
            self.dialect.quote_identifier(table_name) +
            " AS " +
            self.dialect.quote_identifier(join_alias) +
            parent_join_sql +
            " INNER JOIN " +
            self.dialect.quote_identifier(target_mapping.table_name) +
            " AS " +
            self.dialect.quote_identifier(target_alias) +
            " ON " +
            self.qualified_col(target_alias, "id") +
            " = " +
            self.qualified_col(join_alias, target_join_col) +
            " WHERE " +
            self.qualified_col(join_alias, outer_join_col) +
            " IN (" +
            in_placeholders.join(", ") +
            ")" +
            view_clause +
            " AND (" +
            inner_sql +
            ")" +
            order_sql
          self.checked_run_query(run_query, sql, params)
        }

        for row in rows {
          let decoded = self.decode_row_to_fields(
            target_mapping.column_by_property,
            row,
          )
          match (decoded.get(parent_key_col), decoded.get("id")) {
            (
              Some(@driver.SqlValue::Text(pid)),
              Some(@driver.SqlValue::Text(tid)),
            ) => {
              let seen_map = match seen_per_parent.get(pid) {
                Some(m) => m
                None => {
                  let m : Map[String, Bool] = Map([])
                  seen_per_parent.set(pid, m)
                  m
                }
              }
              if !seen_map.contains(tid) {
                seen_map.set(tid, true)
                let vis = extract_visible_fields(decoded, target_visible_props)
                let bucket = match grouped.get(pid) {
                  Some(arr) => arr
                  None => {
                    let arr : Array[
                      (
                        Map[String, @driver.SqlValue],
                        Map[String, @driver.SqlValue],
                      ),
                    ] = []
                    grouped.set(pid, arr)
                    arr
                  }
                }
                bucket.push((vis, decoded))
              }
            }
            _ => ()
          }
        }
      }

      for i = 0; i < parent_internals.length(); i = i + 1 {
        let list : Array[
          (Map[String, @driver.SqlValue], Map[String, @driver.SqlValue]),
        ] = match parent_internals[i].get("id") {
          Some(@driver.SqlValue::Text(pid)) =>
            match grouped.get(pid) {
              Some(arr) =>
                arr.map(fn(pair) {
                  let vis_copy : Map[String, @driver.SqlValue] = Map([])
                  pair.0.each(fn(k, v) { vis_copy.set(k, v) })
                  let full_copy : Map[String, @driver.SqlValue] = Map([])
                  pair.1.each(fn(k, v) { full_copy.set(k, v) })
                  (vis_copy, full_copy)
                })
              None => []
            }
          _ => []
        }
        per_parent_out.push(slice_with_modifier(list, modifier))
      }
    }
  }
  (endpoint, per_parent_out)
}

///|
/// Hydrates arbitrary-depth descendant nodes into each top-level `RelatedRecord`'s flat Arena.
async fn ERStorage::hydrate_children_into_arenas(
  self : ERStorage,
  run_query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow],
  parent_entity : String,
  sub_nodes : Array[NestedRelationQueryNode],
  child_indices : Array[Int32],
  owners : Array[(RelatedRecord, Int32?, Map[String, @driver.SqlValue])],
) -> Unit raise StorageError {
  if owners.length() == 0 || child_indices.length() == 0 {
    return
  }
  let parent_internals = owners.map(fn(o) { o.2 })
  for child_idx in child_indices {
    let child_node = sub_nodes[child_idx]
    let child_ep = self.require_relation_endpoint(
      parent_entity,
      child_node.property,
    )
    let grandchild_fk_props = self.collect_child_fk_props(
      child_ep.target_entity,
      sub_nodes,
      child_node.child_indices,
    )
    let (ep, batches) = self.fetch_relation_batch(
      run_query,
      parent_entity,
      parent_internals,
      child_node.property,
      child_node.fields,
      grandchild_fk_props,
      child_node.match_exp,
      child_node.modifier,
    )
    let next_owners : Array[
      (RelatedRecord, Int32?, Map[String, @driver.SqlValue]),
    ] = []
    for i = 0; i < owners.length(); i = i + 1 {
      let (root_rel_rec, owner_node_idx, _) = owners[i]
      let child_rows = batches[i]
      let new_indices : Array[Int32] = []
      for pair in child_rows {
        let (vis_fields, full_fields) = pair
        let arena_idx = root_rel_rec.nested_nodes.length()
        root_rel_rec.nested_nodes.push(HydratedNode::new(fields=vis_fields))
        new_indices.push(arena_idx)
        if child_node.child_indices.length() > 0 {
          next_owners.push((root_rel_rec, Some(arena_idx), full_fields))
        }
      }
      let link_val = if ep.is_to_many {
        HydratedNodeLinks::Many(new_indices)
      } else if new_indices.length() > 0 {
        HydratedNodeLinks::One(Some(new_indices[0]))
      } else {
        HydratedNodeLinks::One(None)
      }
      match owner_node_idx {
        None => root_rel_rec.nested_links.set(child_node.property, link_val)
        Some(node_idx) =>
          root_rel_rec.nested_nodes[node_idx].links.set(
            child_node.property,
            link_val,
          )
      }
    }
    if child_node.child_indices.length() > 0 && next_owners.length() > 0 {
      self.hydrate_children_into_arenas(
        run_query,
        ep.target_entity,
        sub_nodes,
        child_node.child_indices,
        next_owners,
      )
    }
  }
}

///|
async fn ERStorage::hydrate_relation(
  self : ERStorage,
  run_query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow],
  parent_entity : String,
  parent_internals : Array[Map[String, @driver.SqlValue]],
  records : Array[Record],
  rq : RelationQuery,
) -> Unit raise StorageError {
  if parent_internals.length() == 0 {
    return
  }
  let endpoint = self.require_relation_endpoint(parent_entity, rq.property)
  let child_fk_props = self.collect_child_fk_props(
    endpoint.target_entity,
    rq.sub_nodes,
    rq.child_indices,
  )
  let (ep, batches) = self.fetch_relation_batch(
    run_query,
    parent_entity,
    parent_internals,
    rq.property,
    rq.fields,
    child_fk_props,
    rq.match_exp,
    rq.modifier,
  )
  let level1_owners : Array[
    (RelatedRecord, Int32?, Map[String, @driver.SqlValue]),
  ] = []
  for i = 0; i < records.length(); i = i + 1 {
    let rows_for_parent = batches[i]
    if ep.is_to_many {
      let rel_recs : Array[RelatedRecord] = []
      for pair in rows_for_parent {
        let rr = RelatedRecord::new(fields=pair.0)
        rel_recs.push(rr)
        if rq.child_indices.length() > 0 {
          level1_owners.push((rr, None, pair.1))
        }
      }
      records[i].relations.set(rq.property, HydratedRelation::Many(rel_recs))
    } else if rows_for_parent.length() > 0 {
      let rr = RelatedRecord::new(fields=rows_for_parent[0].0)
      if rq.child_indices.length() > 0 {
        level1_owners.push((rr, None, rows_for_parent[0].1))
      }
      records[i].relations.set(rq.property, HydratedRelation::One(Some(rr)))
    } else {
      records[i].relations.set(rq.property, HydratedRelation::One(None))
    }
  }
  if rq.child_indices.length() > 0 && level1_owners.length() > 0 {
    self.hydrate_children_into_arenas(
      run_query,
      ep.target_entity,
      rq.sub_nodes,
      rq.child_indices,
      level1_owners,
    )
  }
}

///|
async fn ERStorage::find_with_query_fn(
  self : ERStorage,
  run_query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow],
  entity_name : String,
  match_exp : MatchExp,
  query : AttributeQuery,
  limit~ : Int32? = None,
  modifier~ : Modifier? = None,
  for_update~ : Bool = false,
  lock_mode~ : RowLockMode? = None,
  include_distance_as~ : String? = None,
  before_query~ : (async () -> Unit)? = None,
) -> Array[Record] raise StorageError {
  let (mapping, view_match_opt) = self.resolve_entity_target(entity_name)
  let effective_match = match view_match_opt {
    Some(vm) => MatchExp::And(vm, match_exp)
    None => match_exp
  }
  let (visible_props, rel_queries) : (Array[String], Array[RelationQuery]) = match
    query {
    AttributeQuery::All =>
      (expand_field_list(mapping, ["*"], "AttributeQuery"), [])
    AttributeQuery::Fields(fields) =>
      (expand_field_list(mapping, fields, "AttributeQuery::Fields"), [])
    AttributeQuery::Tree(fields~, relations~) =>
      (
        expand_field_list(mapping, fields, "AttributeQuery::Tree.fields"),
        relations,
      )
  }

  // Up-front validation of include_distance_as, modifier, and every requested relation query
  match include_distance_as {
    Some(alias_name) => {
      validate_distance_alias(mapping, alias_name)
      let ob_list = match modifier {
        Some(m) => m.order_by
        None => []
      }
      if find_first_distance_order_by(ob_list) is None {
        raise StorageError::InvalidQuery(
          "include_distance_as requires an OrderByExpr::Distance in order_by",
        )
      }
    }
    None => ()
  }
  self.validate_modifier(mapping, modifier)
  let internal_select_props : Array[String] = []
  for p in visible_props {
    internal_select_props.push(p)
  }
  if rel_queries.length() > 0 {
    append_unique_str(internal_select_props, "id")
    for rq in rel_queries {
      let endpoint = self.require_relation_endpoint(entity_name, rq.property)
      let (rel_mapping, _) = self.resolve_relation_target(
        endpoint.relation_name,
      )
      let (target_mapping, _) = self.resolve_entity_target(
        endpoint.target_entity,
      )
      let _ = expand_field_list(
        target_mapping,
        rq.fields,
        "RelationQuery.fields(" + rq.property + ")",
      )
      // Validate inner match_exp and modifier against target_mapping
      let dummy_params : Array[@driver.SqlValue] = []
      let _ = self.compile_match_exp_with_alias(
        target_mapping,
        rq.match_exp,
        "t0",
        dummy_params,
        1,
      )
      self.validate_modifier(target_mapping, rq.modifier)
      if rq.child_indices.length() > 0 {
        let visiting : Map[Int32, Bool] = Map([])
        let _ = self.validate_nested_query_tree(
          endpoint.target_entity,
          rq.sub_nodes,
          rq.child_indices,
          visiting,
        )
      }
      match rel_mapping.layout {
        RelationLayout::InlineForeignKey(fk_property~, ..) =>
          if is_fk_on_outer(rel_mapping, endpoint.direction) {
            append_unique_str(internal_select_props, fk_property)
          }
        RelationLayout::JoinTable(..) => ()
      }
    }
  }

  let (sql, params) = self.build_select_sql_for_props(
    mapping,
    internal_select_props,
    effective_match,
    limit~,
    modifier~,
    for_update~,
    lock_mode~,
    include_distance_as~,
  )
  match before_query {
    Some(f) => f() catch { err => raise lift_driver_or_storage_error(err) }
    None => ()
  }
  let rows = run_query(sql, params) catch {
    err => raise lift_driver_or_storage_error(err)
  }
  let dist_col_idx = internal_select_props.length()
  let parent_internals : Array[Map[String, @driver.SqlValue]] = []
  let out : Array[Record] = []
  for row in rows {
    let decoded = self.decode_row_to_fields(mapping.column_by_property, row)
    parent_internals.push(decoded)
    let visible = extract_visible_fields(decoded, visible_props)
    match include_distance_as {
      Some(alias_name) => {
        let raw_dist = if dist_col_idx < row.values.length() {
          row.values[dist_col_idx]
        } else {
          @driver.SqlValue::Null
        }
        visible.set(alias_name, decode_virtual_distance_value(raw_dist))
      }
      None => ()
    }
    out.push(Record::new(fields=visible))
  }
  for rq in rel_queries {
    self.hydrate_relation(run_query, entity_name, parent_internals, out, rq)
  }
  out
}

///|
/// Queries records matching `match_exp` inside an active transaction,
/// supporting `All`, `Fields`, and multi-level Arena `Tree` relation hydration,
/// cross-dialect `Modifier` sorting/pagination, optional virtual vector distance projection
/// (`include_distance_as`), PostgreSQL `HnswIterativeScan` (`SET LOCAL hnsw.iterative_scan`),
/// and optional PostgreSQL row locking
/// (`lock_mode`: `ForUpdate`, `ForShare`, `ForUpdateSkipLocked`; `for_update` kept for backward compatibility).
pub async fn ERStorage::find_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  entity_name : String,
  match_exp~ : MatchExp = MatchExp::All,
  query~ : AttributeQuery = AttributeQuery::All,
  limit~ : Int32? = None,
  modifier~ : Modifier? = None,
  for_update~ : Bool = false,
  lock_mode~ : RowLockMode? = None,
  include_distance_as~ : String? = None,
  iterative_scan~ : HnswIterativeScan? = None,
) -> Array[Record] raise StorageError {
  self.find_with_query_fn(
    async fn(sql, params) { tx.query(sql, params) },
    entity_name,
    match_exp,
    query,
    limit~,
    modifier~,
    for_update~,
    lock_mode~,
    include_distance_as~,
    before_query=match (self.dialect, iterative_scan) {
      (@driver.Dialect::Postgres, Some(mode)) =>
        Some(async fn() {
          let _ = tx.execute(hnsw_iterative_scan_sql(mode), []) catch {
            err => raise StorageError::Driver(err)
          }
        })
      _ => None
    },
  ) catch {
    err => raise sanitize_storage_error(err, [])
  }
}

///|
/// Queries at most one record matching `match_exp` inside an active transaction,
/// with optional `Modifier` ordering, virtual distance projection, HNSW iterative scan,
/// and PostgreSQL row locking (`lock_mode` / `for_update`).
pub async fn ERStorage::find_one_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  entity_name : String,
  match_exp : MatchExp,
  query~ : AttributeQuery = AttributeQuery::All,
  modifier~ : Modifier? = None,
  for_update~ : Bool = false,
  lock_mode~ : RowLockMode? = None,
  include_distance_as~ : String? = None,
  iterative_scan~ : HnswIterativeScan? = None,
) -> Record? raise StorageError {
  let rows = self.find_in_tx(
    tx,
    entity_name,
    match_exp~,
    query~,
    limit=Some(1),
    modifier~,
    for_update~,
    lock_mode~,
    include_distance_as~,
    iterative_scan~,
  )
  if rows.length() == 0 {
    None
  } else {
    Some(rows[0])
  }
}

///|
priv enum UpdateExecutionPlan {
  BlindSetUpdate
  MinimalColumnProjection(Array[String])
  FullSnapshot
}

///|
fn ERStorage::patch_touches_inline_fk(
  self : ERStorage,
  base_entity_name : String,
  patch_keys : Array[String],
) -> Bool {
  for rname in self.table_map.relation_order {
    match self.table_map.get_relation(rname) {
      Some(rel) =>
        match rel.layout {
          RelationLayout::InlineForeignKey(host_entity~, fk_property~, ..) if host_entity ==
            base_entity_name &&
            patch_keys.contains(fk_property) => return true
          _ => ()
        }
      None => ()
    }
  }
  false
}

///|
fn ERStorage::has_ambiguous_sqlite_partial_unique(
  self : ERStorage,
  mapping : EntityMapping,
  patch_keys : Array[String],
) -> Bool {
  if self.dialect != @driver.Dialect::Sqlite {
    return false
  }
  let counts : Map[String, Int32] = Map([])
  for mc in mapping.managed_constraints {
    match mc.kind {
      ManagedConstraintKind::Unique | ManagedConstraintKind::PartialUnique => {
        let mut touches = false
        for p in mc.properties {
          if patch_keys.contains(p) {
            touches = true
            break
          }
        }
        if touches {
          let sig = mc.columns.join("\u0000")
          let next = counts.get(sig).unwrap_or(0) + 1
          counts.set(sig, next)
          if next > 1 {
            return true
          }
        }
      }
      _ => ()
    }
  }
  false
}

///|
fn ERStorage::resolve_update_execution_plan(
  self : ERStorage,
  entity_name : String,
  mapping : EntityMapping,
  target_input_opt : MergedInputMapping?,
  patch_keys : Array[String],
  policy : UpdateOldRecordPolicy,
) -> UpdateExecutionPlan {
  if policy != UpdateOldRecordPolicy::PlanDriven {
    return UpdateExecutionPlan::FullSnapshot
  }
  let base_entity_name = mapping.entity_name
  let plan_names : Array[String] = [base_entity_name]
  append_unique_str(plan_names, entity_name)
  match target_input_opt {
    Some(inp) => append_unique_str(plan_names, inp.input_name)
    None =>
      if mapping.has_discriminator {
        self.table_map.merged_entity_inputs.each(fn(_k, inp) {
          if inp.physical_base_name == base_entity_name {
            append_unique_str(plan_names, inp.input_name)
          }
        })
      }
  }
  let effective_live_old : Array[String] = []
  let mut found_any_plan = false
  for pname in plan_names {
    match self.schema.plan().find_record_plan(pname) {
      Some(rp) => {
        found_any_plan = true
        if rp.requires_full_old_record_snapshot {
          return UpdateExecutionPlan::FullSnapshot
        }
        for lc in rp.live_old_columns {
          append_unique_str(effective_live_old, lc)
        }
      }
      None =>
        if !(pname == base_entity_name && mapping.is_synthetic_base) {
          return UpdateExecutionPlan::FullSnapshot
        }
    }
  }
  if !found_any_plan {
    return UpdateExecutionPlan::FullSnapshot
  }
  let touches_identity = match mapping.identity {
    Some(ident) => {
      let mut hit = false
      for k in patch_keys {
        if ident.properties.contains(k) {
          hit = true
          break
        }
      }
      hit
    }
    None => false
  }
  let touches_inline_fk = self.patch_touches_inline_fk(
    base_entity_name, patch_keys,
  )
  let touches_live_old = {
    let mut hit = false
    for k in patch_keys {
      if effective_live_old.contains(k) {
        hit = true
        break
      }
    }
    hit
  }
  let has_views = self.has_affected_views_for_entity_update(
    base_entity_name, patch_keys,
  )
  let has_ambig_uniq = self.has_ambiguous_sqlite_partial_unique(
    mapping, patch_keys,
  )
  let abstract_merged_guard = mapping.has_discriminator &&
    target_input_opt is None

  if !abstract_merged_guard &&
    !touches_identity &&
    !touches_inline_fk &&
    !touches_live_old &&
    !has_views &&
    !has_ambig_uniq {
    return UpdateExecutionPlan::BlindSetUpdate
  }

  let has_non_local_views = self.has_non_local_affected_views_for_entity_update(
    mapping, patch_keys,
  )
  if !has_non_local_views && !has_ambig_uniq {
    let minimal_props : Array[String] = ["id"]
    for k in patch_keys {
      append_unique_str(minimal_props, k)
    }
    for lc in effective_live_old {
      if mapping.column_by_property.contains(lc) {
        append_unique_str(minimal_props, lc)
      }
    }
    if mapping.has_discriminator {
      append_unique_str(minimal_props, merged_type_column_name)
    }
    collect_check_constraint_columns(mapping.managed_constraints, minimal_props)
    self.collect_local_view_columns_for_entity(mapping, minimal_props)
    if minimal_props.length() < mapping.columns.length() {
      return UpdateExecutionPlan::MinimalColumnProjection(minimal_props)
    }
  }
  UpdateExecutionPlan::FullSnapshot
}

///|
/// Updates matching records inside an active transaction and appends `Update` mutation events.
/// - With `old_record_policy = FullSnapshot` (default): pre-selects full rows and emits normalized
///   before/after snapshots with exact diff `changed_keys`.
/// - With `old_record_policy = PlanDriven`: consults `CompiledSchemaPlan` Pass 3 (`live_old_columns`
///   & `requires_full_old_record_snapshot`) to push down a single blind set-level
///   `UPDATE ... RETURNING` (0 pre-SELECTs) when safe, or project only the minimal active column set.
pub async fn ERStorage::update_in_tx(
  self : ERStorage,
  _cap : @kernel.Cap,
  tx : &@driver.TransactionConn,
  entity_name : String,
  match_exp : MatchExp,
  patch : Map[String, @driver.SqlValue],
  events : Array[RecordMutationEvent],
  old_record_policy~ : UpdateOldRecordPolicy = UpdateOldRecordPolicy::FullSnapshot,
) -> Array[Record] raise StorageError {
  self.update_in_tx_with_ledger(
    tx,
    entity_name,
    match_exp,
    patch,
    events,
    MembershipLedger::new(),
    old_record_policy~,
  ) catch {
    err => raise self.sanitize_write_error(entity_name, patch, err)
  }
}

///|
async fn ERStorage::update_in_tx_with_ledger(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  entity_name : String,
  match_exp : MatchExp,
  patch : Map[String, @driver.SqlValue],
  events : Array[RecordMutationEvent],
  ledger : MembershipLedger,
  old_record_policy~ : UpdateOldRecordPolicy = UpdateOldRecordPolicy::FullSnapshot,
) -> Array[Record] raise StorageError {
  let (mapping, view_match_opt) = self.resolve_entity_target(entity_name)
  let base_entity_name = mapping.entity_name
  let patch_keys : Array[String] = []
  patch.each(fn(k, _v) { patch_keys.push(k) })
  if patch_keys.length() == 0 {
    return []
  }
  let target_input_opt = self.table_map.resolve_merged_entity_input(entity_name)
  for k in patch_keys {
    if k == "id" {
      raise StorageError::InvalidRecord(
        "cannot mutate primary key 'id' on entity " + entity_name,
      )
    }
    if mapping.has_discriminator && k == merged_type_column_name {
      raise StorageError::InvalidRecord(
        "cannot mutate discriminator column '" +
        merged_type_column_name +
        "' on entity '" +
        entity_name +
        "'",
      )
    }
    match target_input_opt {
      Some(inp) => {
        if !inp.writable_properties.contains(k) {
          raise StorageError::UnknownProperty(entity=entity_name, property=k)
        }
        if inp.required_properties.contains(k) {
          match patch.get(k) {
            Some(@driver.SqlValue::Null) =>
              raise StorageError::InvalidRecord(
                "cannot set required property '" +
                k +
                "' to null on entity '" +
                entity_name +
                "'",
              )
            _ => ()
          }
        }
      }
      None => ()
    }
    let _ = require_column(mapping, k)
  }

  let patch = self.offload_external_blob_fields(
    entity_name,
    base_entity_name,
    mapping.columns,
    patch,
  )

  let exec_plan = self.resolve_update_execution_plan(
    entity_name, mapping, target_input_opt, patch_keys, old_record_policy,
  )

  match exec_plan {
    UpdateExecutionPlan::BlindSetUpdate => {
      let set_clauses : Array[String] = []
      let params : Array[@driver.SqlValue] = []
      let ordered_patch_keys : Array[String] = []
      let encoded_logical_patch : Map[String, @driver.SqlValue] = Map([])
      for col in mapping.columns {
        let k = col.property_name
        match patch.get(k) {
          Some(raw_val) => {
            let db_val = self.encode_value_for_column(
              col,
              raw_val,
              of=entity_name,
              id=id_asked_for(match_exp),
            )
            let logical_val = self.decode_value_for_column(col, db_val)
            params.push(db_val)
            set_clauses.push(
              self.dialect.quote_identifier(col.column_name) +
              " = " +
              self.dialect.placeholder(params.length()),
            )
            ordered_patch_keys.push(k)
            encoded_logical_patch.set(k, logical_val)
          }
          None => ()
        }
      }
      let effective_match = match view_match_opt {
        Some(vm) => MatchExp::And(vm, match_exp)
        None => match_exp
      }
      let root_alias = "t0"
      let (where_sql, _) = self.compile_match_exp_with_alias(
        mapping, effective_match, root_alias, params, 1,
      )
      let returning_sql = compile_returning_columns_sql(self.dialect, mapping)
      let sql = "UPDATE " +
        self.dialect.quote_identifier(mapping.table_name) +
        " AS " +
        self.dialect.quote_identifier(root_alias) +
        " SET " +
        set_clauses.join(", ") +
        " WHERE " +
        where_sql +
        " RETURNING " +
        returning_sql
      validate_compiled_sql(self.dialect, sql, params)
      let rows = tx.query(sql, params) catch {
        err =>
          raise classify_managed_write_error(
            self.dialect,
            base_entity_name,
            mapping.managed_constraints,
            err,
            encoded_logical_patch,
          )
      }
      let updated_records : Array[Record] = []
      for row in rows {
        let decoded = self.decode_row_to_fields(mapping.column_by_property, row)
        updated_records.push(Record::new(fields=decoded))
      }
      updated_records.sort_by(fn(a, b) {
        let aid = a.id().unwrap_or("")
        let bid = b.id().unwrap_or("")
        aid.lexical_compare(bid)
      })
      for new_rec in updated_records {
        let rec_id = match new_rec.id() {
          Some(id) => id
          None =>
            raise StorageError::InvalidRecord(
              "stored record missing id in entity " + entity_name,
            )
        }
        self.push_mutation_event(
          events,
          RecordMutationEvent::new(
            kind=@core.MutationEventKind::Update,
            record_name=base_entity_name,
            record_id=rec_id,
            record=Some(new_rec.clone()),
            old_record=None,
            changed_keys=ordered_patch_keys.copy(),
          ),
        )
      }
      return updated_records
    }
    _ => ()
  }

  let effective_match = match view_match_opt {
    Some(vm) => MatchExp::And(vm, match_exp)
    None => match_exp
  }
  let (pre_query, use_returning_full) = match exec_plan {
    UpdateExecutionPlan::MinimalColumnProjection(min_props) =>
      (AttributeQuery::Fields(min_props), true)
    _ => (AttributeQuery::All, false)
  }
  let pre_lock_mode : RowLockMode? = if self.dialect ==
    @driver.Dialect::Postgres {
    Some(RowLockMode::ForUpdate)
  } else {
    None
  }
  let existing = self.find_in_tx(
    tx,
    entity_name,
    match_exp~,
    query=pre_query,
    lock_mode=pre_lock_mode,
  )
  if existing.length() == 0 {
    return []
  }
  // When updating through an abstract MergedEntity (or any-depth FilteredEntity over one),
  // enforce each matched row's concrete input writable/required whitelist before mutating.
  self.validate_matched_entity_rows_anti_pollution(mapping, existing, patch, [])
  let existing_ids : Array[String] = []
  let local_before_map : Map[String, Record] = Map([])
  for r in existing {
    match r.id() {
      Some(id) => {
        existing_ids.push(id)
        local_before_map.set(id, r)
      }
      None => ()
    }
  }
  let before_checks = self.collect_entity_trigger_checks_in_tx(
    tx,
    base_entity_name,
    existing_ids,
    Some(patch_keys),
    include_self_stay=true,
    local_before_records=Some(local_before_map),
  )
  let (fk_transitions, fk_endpoint_checks) = self.collect_inline_fk_transition_checks_in_tx(
    tx, base_entity_name, existing, patch,
  )
  let direct_entity_updates : Map[
    String,
    (String, Record, Record, Array[String]),
  ] = Map([])
  let updated_records : Array[Record] = []
  let local_after_map : Map[String, Record] = Map([])
  let returning_sql_opt : String? = if use_returning_full {
    Some(compile_returning_columns_sql(self.dialect, mapping))
  } else {
    None
  }
  for old_rec in existing {
    let rec_id = match old_rec.id() {
      Some(id) => id
      None =>
        raise StorageError::InvalidRecord(
          "stored record missing id in entity " + entity_name,
        )
    }
    let set_clauses : Array[String] = []
    let params : Array[@driver.SqlValue] = []
    let new_rec_candidate = old_rec.clone()
    let changed_keys : Array[String] = []
    for col in mapping.columns {
      let k = col.property_name
      match patch.get(k) {
        Some(raw_val) => {
          let db_val = self.encode_value_for_column(
            col,
            raw_val,
            of=entity_name,
            id=rec_id,
          )
          let new_val = self.decode_value_for_column(col, db_val)
          params.push(db_val)
          set_clauses.push(
            self.dialect.quote_identifier(col.column_name) +
            " = " +
            self.dialect.placeholder(params.length()),
          )
          let old_val = match old_rec.get(k) {
            Some(ov) => ov
            None => @driver.SqlValue::Null
          }
          if old_val != new_val {
            match mapping.identity {
              Some(ident) =>
                if ident.properties.contains(k) {
                  raise StorageError::InvalidRecord(
                    "cannot mutate immutable identity property '" +
                    k +
                    "' on entity " +
                    entity_name,
                  )
                }
              None => ()
            }
            changed_keys.push(k)
          }
          new_rec_candidate.fields.set(k, new_val)
        }
        None => ()
      }
    }
    validate_check_constraints_for_row(
      base_entity_name,
      mapping.managed_constraints,
      new_rec_candidate.fields,
    )
    let root_alias = "t0"
    params.push(@driver.SqlValue::Text(rec_id))
    let id_placeholder = self.dialect.placeholder(params.length())
    let (recheck_where_sql, _) = self.compile_match_exp_with_alias(
      mapping, effective_match, root_alias, params, 1,
    )
    let where_clause = self.qualified_col(root_alias, "id") +
      " = " +
      id_placeholder +
      " AND (" +
      recheck_where_sql +
      ")"
    let new_rec_opt : Record? = match returning_sql_opt {
      Some(ret_sql) => {
        let sql = "UPDATE " +
          self.dialect.quote_identifier(mapping.table_name) +
          " AS " +
          self.dialect.quote_identifier(root_alias) +
          " SET " +
          set_clauses.join(", ") +
          " WHERE " +
          where_clause +
          " RETURNING " +
          ret_sql
        validate_compiled_sql(self.dialect, sql, params)
        let rows = tx.query(sql, params) catch {
          err =>
            raise classify_managed_write_error(
              self.dialect,
              base_entity_name,
              mapping.managed_constraints,
              err,
              new_rec_candidate.fields,
            )
        }
        if rows.length() > 0 {
          Some(
            Record::new(
              fields=self.decode_row_to_fields(
                mapping.column_by_property,
                rows[0],
              ),
            ),
          )
        } else {
          None
        }
      }
      None => {
        let sql = "UPDATE " +
          self.dialect.quote_identifier(mapping.table_name) +
          " AS " +
          self.dialect.quote_identifier(root_alias) +
          " SET " +
          set_clauses.join(", ") +
          " WHERE " +
          where_clause
        validate_compiled_sql(self.dialect, sql, params)
        let exec_res = tx.execute(sql, params) catch {
          err =>
            raise classify_managed_write_error(
              self.dialect,
              base_entity_name,
              mapping.managed_constraints,
              err,
              new_rec_candidate.fields,
            )
        }
        if exec_res.rows_affected > 0L {
          Some(new_rec_candidate)
        } else {
          None
        }
      }
    }
    let new_rec = match new_rec_opt {
      Some(r) => r
      None => continue
    }
    self.push_mutation_event(
      events,
      RecordMutationEvent::new(
        kind=@core.MutationEventKind::Update,
        record_name=base_entity_name,
        record_id=rec_id,
        record=Some(new_rec.clone()),
        old_record=Some(old_rec.clone()),
        changed_keys~,
      ),
    )
    if changed_keys.length() > 0 {
      direct_entity_updates.set(
        rec_id,
        (base_entity_name, old_rec.clone(), new_rec.clone(), changed_keys),
      )
    }
    local_after_map.set(rec_id, new_rec)
    updated_records.push(new_rec)
  }
  if updated_records.length() == 0 {
    return []
  }
  self.settle_before_view_checks_in_tx(
    tx,
    before_checks,
    events,
    ledger,
    direct_entity_updates~,
    local_after_records=Some(local_after_map),
  )
  let applied_fk_transitions = if updated_records.length() == existing.length() {
    fk_transitions
  } else {
    fk_transitions.filter(fn(tr) { local_after_map.contains(tr.host_record_id) })
  }
  self.settle_inline_fk_transitions_in_tx(
    tx, applied_fk_transitions, events, ledger,
  )
  self.settle_before_view_checks_in_tx(tx, fk_endpoint_checks, events, ledger)
  updated_records
}

///|
fn dying_record_key(entity_name : String, record_id : String) -> String {
  entity_name + "\u0000" + record_id
}

///|
fn chunk_strings(
  items : Array[String],
  chunk_size : Int32,
) -> Array[Array[String]] {
  let chunks : Array[Array[String]] = []
  let mut i = 0
  while i < items.length() {
    let end = if i + chunk_size < items.length() {
      i + chunk_size
    } else {
      items.length()
    }
    let chunk : Array[String] = []
    for j = i; j < end; j = j + 1 {
      chunk.push(items[j])
    }
    chunks.push(chunk)
    i = end
  }
  chunks
}

///|
/// Deletes matching records inside an active transaction, iteratively discovering and
/// cascade-deleting multi-hop `is_target_reliance` dependents (with cycle termination and
/// O(1) call-stack depth), cleaning up join-table links and referencing inline foreign keys,
/// and appending relation unlink/delete events followed by view and base `Delete` events.
pub async fn ERStorage::delete_in_tx(
  self : ERStorage,
  _cap : @kernel.Cap,
  tx : &@driver.TransactionConn,
  entity_name : String,
  match_exp : MatchExp,
  events : Array[RecordMutationEvent],
) -> Array[Record] raise StorageError {
  self.delete_in_tx_with_ledger(
    tx,
    entity_name,
    match_exp,
    events,
    MembershipLedger::new(),
  )
}

///|
async fn ERStorage::delete_in_tx_with_ledger(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  entity_name : String,
  match_exp : MatchExp,
  events : Array[RecordMutationEvent],
  ledger : MembershipLedger,
) -> Array[Record] raise StorageError {
  let (root_mapping, view_match_opt) = self.resolve_entity_target(entity_name)
  let base_entity_name = root_mapping.entity_name
  let effective_match = match view_match_opt {
    Some(vm) => MatchExp::And(vm, match_exp)
    None => match_exp
  }
  let pre_lock_mode : RowLockMode? = if self.dialect ==
    @driver.Dialect::Postgres {
    Some(RowLockMode::ForUpdate)
  } else {
    None
  }
  let existing = self.find_in_tx(
    tx,
    entity_name,
    match_exp~,
    lock_mode=pre_lock_mode,
  )
  if existing.length() == 0 {
    return []
  }

  // Phase 1: Iterative BFS discovery of all records to delete via `is_target_reliance`.
  let queue : Array[(String, String)] = []
  let visited : Map[String, Bool] = Map([])
  let root_ids : Array[String] = []
  for initial_rec in existing {
    let rec_id = match initial_rec.id() {
      Some(id) => id
      None =>
        raise StorageError::InvalidRecord(
          "stored record missing id in entity " + entity_name,
        )
    }
    root_ids.push(rec_id)
    let key = dying_record_key(base_entity_name, rec_id)
    if !visited.contains(key) {
      visited.set(key, true)
      queue.push((base_entity_name, rec_id))
    }
  }

  let reliance_by_source : Map[String, Array[RelationMapping]] = Map([])
  for rname in self.table_map.relation_order {
    match self.table_map.relations.get(rname) {
      Some(rel) if rel.is_target_reliance => {
        let bucket = match reliance_by_source.get(rel.source_entity) {
          Some(arr) => arr
          None => {
            let arr : Array[RelationMapping] = []
            reliance_by_source.set(rel.source_entity, arr)
            arr
          }
        }
        bucket.push(rel)
      }
      _ => ()
    }
  }

  let ordered_targets : Array[(String, String)] = []
  let mut head = 0
  while head < queue.length() {
    let (cur_entity, cur_id) = queue[head]
    head = head + 1
    ordered_targets.push((cur_entity, cur_id))
    match reliance_by_source.get(cur_entity) {
      None => ()
      Some(rel_list) =>
        for rel in rel_list {
          let dependent_ids : Array[String] = []
          match rel.layout {
            RelationLayout::InlineForeignKey(host_entity~, fk_property~, ..) =>
              if rel.cardinality == @core.Cardinality::OneToMany {
                dependent_ids.append(
                  self.foreign_key_host_ids_in_tx(
                    tx,
                    rel,
                    host_entity,
                    fk_property,
                    [cur_id],
                  ),
                )
              } else {
                let hosts = self.find_in_tx(
                  tx,
                  host_entity,
                  match_exp=self.match_foreign_key_hosts(
                    rel,
                    MatchExp::Eq("id", @driver.SqlValue::Text(cur_id)),
                  ),
                  query=AttributeQuery::Fields(["id", fk_property]),
                )
                for host in hosts {
                  match host.get(fk_property) {
                    Some(@driver.SqlValue::Text(tid)) => dependent_ids.push(tid)
                    _ => ()
                  }
                }
              }
            RelationLayout::JoinTable(
              table_name~,
              source_column~,
              target_column~,
            ) =>
              if rel.has_discriminator {
                if rel.reliance_input_types.length() > 0 {
                  let q_params : Array[@driver.SqlValue] = [
                    @driver.SqlValue::Text(cur_id),
                  ]
                  let type_phs : Array[String] = []
                  for rtype in rel.reliance_input_types {
                    q_params.push(@driver.SqlValue::Text(rtype))
                    type_phs.push(self.dialect.placeholder(q_params.length()))
                  }
                  let q = "SELECT " +
                    self.dialect.quote_identifier(target_column) +
                    " FROM " +
                    self.dialect.quote_identifier(table_name) +
                    " WHERE " +
                    self.dialect.quote_identifier(source_column) +
                    " = " +
                    self.dialect.placeholder(1) +
                    " AND " +
                    self.dialect.quote_identifier(merged_type_column_name) +
                    " IN (" +
                    type_phs.join(", ") +
                    ") ORDER BY " +
                    self.dialect.quote_identifier("id") +
                    " ASC"
                  let rows = self.checked_query_tx(tx, q, q_params)
                  for row in rows {
                    match row.get_at(0) {
                      Some(@driver.SqlValue::Text(tid)) =>
                        dependent_ids.push(tid)
                      _ => ()
                    }
                  }
                }
              } else {
                let q = "SELECT " +
                  self.dialect.quote_identifier(target_column) +
                  " FROM " +
                  self.dialect.quote_identifier(table_name) +
                  " WHERE " +
                  self.dialect.quote_identifier(source_column) +
                  " = " +
                  self.dialect.placeholder(1) +
                  " ORDER BY " +
                  self.dialect.quote_identifier("id") +
                  " ASC"
                let rows = self.checked_query_tx(tx, q, [
                  @driver.SqlValue::Text(cur_id),
                ])
                for row in rows {
                  match row.get_at(0) {
                    Some(@driver.SqlValue::Text(tid)) => dependent_ids.push(tid)
                    _ => ()
                  }
                }
              }
          }
          for tid in dependent_ids {
            let tkey = dying_record_key(rel.target_entity, tid)
            if !visited.contains(tkey) {
              visited.set(tkey, true)
              queue.push((rel.target_entity, tid))
            }
          }
        }
    }
  }

  let dying_ids_by_entity : Map[String, Array[String]] = Map([])
  let dying_entity_order : Array[String] = []
  for pair in ordered_targets {
    let (ent, id) = pair
    match dying_ids_by_entity.get(ent) {
      Some(arr) => arr.push(id)
      None => {
        dying_ids_by_entity.set(ent, [id])
        dying_entity_order.push(ent)
      }
    }
  }

  // Phase 1b: Capture pre-delete view memberships (dying entities, dying inline-FK links,
  // and surviving cross-entity views) BEFORE any join rows, FKs, or entity rows are modified.
  // For local-only `FilteredEntity` views on already-fetched root records, evaluate in memory (0 extra SQL).
  let existing_root_map : Map[String, Record] = Map([])
  for r in existing {
    match r.id() {
      Some(rid) => existing_root_map.set(rid, r)
      None => ()
    }
  }
  let dying_entity_view_members : Map[String, Array[String]] = Map([])
  let before_surviving_checks = BeforeViewChecks::empty()
  for ent in dying_entity_order {
    let ids = dying_ids_by_entity.get(ent).unwrap_or([])
    let ent_mapping = self.require_entity(ent)
    for vname in self.table_map.view_order {
      match self.table_map.get_view(vname) {
        Some(v) if v.is_entity_view() && v.resolved_base_name == ent => {
          let use_local = ent == base_entity_name &&
            is_local_only_match_exp(ent_mapping, v.resolved_match_exp) &&
            map_has_all_ids(existing_root_map, ids)
          let matched : Map[String, Bool] = if use_local {
            let m : Map[String, Bool] = Map([])
            for id in ids {
              match existing_root_map.get(id) {
                Some(rec) =>
                  if self.eval_local_match_exp_bool(
                      ent_mapping,
                      v.resolved_match_exp,
                      rec.fields,
                    ) {
                    m.set(id, true)
                  }
                None => ()
              }
            }
            m
          } else {
            self.check_entity_ids_match_view_in_tx(tx, v, ids)
          }
          for id in ids {
            if matched.contains(id) {
              let k = dying_record_key(ent, id)
              match dying_entity_view_members.get(k) {
                Some(list) => list.push(v.view_name)
                None => dying_entity_view_members.set(k, [v.view_name])
              }
            }
          }
        }
        _ => ()
      }
    }
    before_surviving_checks.append_from(
      self.collect_entity_trigger_checks_in_tx(
        tx,
        ent,
        ids,
        None,
        skip_dying_self_views=true,
      ),
    )
  }

  // Capture pre-delete FilteredRelation memberships for dying-host InlineForeignKey links
  let dying_inline_rel_events : Array[(String, String, Record, String, String)] = []
  let skip_link_keys : Map[String, Bool] = Map([])
  for rname in self.table_map.relation_order {
    let rel = match self.table_map.get_relation(rname) {
      Some(r) => r
      None => continue
    }
    match rel.layout {
      RelationLayout::InlineForeignKey(host_entity~, fk_property~, ..) => {
        let dying_hosts = dying_ids_by_entity.get(host_entity).unwrap_or([])
        if dying_hosts.length() == 0 {
          continue
        }
        let rel_views : Array[ViewMapping] = []
        for vname in self.table_map.view_order {
          match self.table_map.get_view(vname) {
            Some(rv) if rv.is_relation_view() &&
              rv.resolved_base_name == rel.relation_name => rel_views.push(rv)
            _ => ()
          }
        }
        if rel_views.length() == 0 {
          continue
        }
        let dying_pairs : Array[(String, String)] = []
        for chunk in chunk_strings(dying_hosts, 200) {
          let id_vals = chunk.map(fn(s) { @driver.SqlValue::Text(s) })
          let hrows = self.find_in_tx(
            tx,
            host_entity,
            match_exp=MatchExp::And(
              MatchExp::In("id", id_vals),
              MatchExp::IsNotNull(fk_property),
            ),
            query=AttributeQuery::Fields(["id", fk_property]),
          )
          for hr in hrows {
            match (hr.get("id"), hr.get(fk_property)) {
              (
                Some(@driver.SqlValue::Text(hid)),
                Some(@driver.SqlValue::Text(ref_id)),
              ) => {
                let pair = if rel.cardinality == @core.Cardinality::OneToMany {
                  (ref_id, hid)
                } else {
                  (hid, ref_id)
                }
                dying_pairs.push(pair)
                skip_link_keys.set(
                  dying_record_key(
                    rel.relation_name,
                    inline_link_key(pair.0, pair.1),
                  ),
                  true,
                )
              }
              _ => ()
            }
          }
        }
        if dying_pairs.length() > 0 {
          for rv in rel_views {
            let matched = self.check_inline_links_match_view_in_tx(
              tx, rv, rel, dying_pairs,
            )
            for pair in dying_pairs {
              let lk = inline_link_key(pair.0, pair.1)
              if matched.contains(lk) {
                let dying_host_id = if rel.cardinality ==
                  @core.Cardinality::OneToMany {
                  pair.1
                } else {
                  pair.0
                }
                dying_inline_rel_events.push(
                  (
                    rv.view_name,
                    lk,
                    make_inline_link_record(pair.0, pair.1),
                    host_entity,
                    dying_host_id,
                  ),
                )
              }
            }
          }
        }
      }
      RelationLayout::JoinTable(..) => ()
    }
  }

  // Phase 2a: Clean up all join-table links and surviving inline FK references touching dying records.
  // Dying-to-dying inline FKs are collected to be cleared after pre-delete snapshots are captured.
  let mut has_prior_side_effects = ordered_targets.length() > root_ids.length()
  let dying_fk_clears : Map[String, (String, String, Array[String])] = Map([])
  let dying_fk_clear_keys : Array[String] = []
  let chunk_sz : Int32 = 200

  for rname in self.table_map.relation_order {
    let rel = match self.table_map.relations.get(rname) {
      Some(r) => r
      None => continue
    }
    match rel.layout {
      RelationLayout::JoinTable(table_name~, source_column~, target_column~) => {
        let src_ids = dying_ids_by_entity.get(rel.source_entity).unwrap_or([])
        let tgt_ids = dying_ids_by_entity.get(rel.target_entity).unwrap_or([])
        if src_ids.length() == 0 && tgt_ids.length() == 0 {
          continue
        }
        let select_cols = rel.columns.map(fn(c) {
          self.dialect.quote_identifier(c.column_name) +
          " AS " +
          self.dialect.quote_identifier(c.property_name)
        })
        let seen_link_ids : Map[String, Bool] = Map([])
        let to_delete_links : Array[(String, Record)] = []

        let collect_links_for_col = async fn(
          col_name : String,
          ids : Array[String],
        ) -> Unit raise StorageError {
          for chunk in chunk_strings(ids, chunk_sz) {
            let params : Array[@driver.SqlValue] = []
            let placeholders : Array[String] = []
            for id in chunk {
              params.push(@driver.SqlValue::Text(id))
              placeholders.push(self.dialect.placeholder(params.length()))
            }
            let sel_sql = "SELECT " +
              select_cols.join(", ") +
              " FROM " +
              self.dialect.quote_identifier(table_name) +
              " WHERE " +
              self.dialect.quote_identifier(col_name) +
              " IN (" +
              placeholders.join(", ") +
              ") ORDER BY " +
              self.dialect.quote_identifier("id") +
              " ASC"
            let rows = tx.query(sel_sql, params) catch {
              err => raise StorageError::Driver(err)
            }
            for row in rows {
              let decoded = self.decode_row_to_fields(
                rel.column_by_property,
                row,
              )
              let link_rec = Record::new(fields=decoded)
              let link_id = link_rec.id().unwrap_or("")
              if !seen_link_ids.contains(link_id) {
                seen_link_ids.set(link_id, true)
                to_delete_links.push((link_id, link_rec))
              }
            }
          }
        }

        if src_ids.length() > 0 {
          collect_links_for_col(source_column, src_ids)
        }
        if tgt_ids.length() > 0 {
          collect_links_for_col(target_column, tgt_ids)
        }
        to_delete_links.sort_by(fn(a, b) { a.0.compare(b.0) })
        let all_link_ids = to_delete_links.map(fn(p) { p.0 })
        let link_before_map : Map[String, Record] = Map([])
        let surviving_src_ids : Array[String] = []
        let surviving_tgt_ids : Array[String] = []
        for pair in to_delete_links {
          let (lid, lrec) = pair
          link_before_map.set(lid, lrec)
          skip_link_keys.set(dying_record_key(rel.relation_name, lid), true)
          match lrec.get("source_id") {
            Some(@driver.SqlValue::Text(sid)) if !visited.contains(
                dying_record_key(rel.source_entity, sid),
              ) => append_unique_str(surviving_src_ids, sid)
            _ => ()
          }
          match lrec.get("target_id") {
            Some(@driver.SqlValue::Text(tid)) if !visited.contains(
                dying_record_key(rel.target_entity, tid),
              ) => append_unique_str(surviving_tgt_ids, tid)
            _ => ()
          }
        }
        let direct_rel_checks = self.collect_direct_join_rel_view_checks_in_tx(
          tx, rel, all_link_ids, link_before_map,
        )
        if surviving_src_ids.length() > 0 || surviving_tgt_ids.length() > 0 {
          before_surviving_checks.append_from(
            self.collect_link_endpoint_checks_in_tx(
              tx, rel, surviving_src_ids, surviving_tgt_ids,
            ),
          )
        }
        if all_link_ids.length() > 0 {
          has_prior_side_effects = true
        }
        for chunk in chunk_strings(all_link_ids, chunk_sz) {
          let params : Array[@driver.SqlValue] = []
          let placeholders : Array[String] = []
          for lid in chunk {
            params.push(@driver.SqlValue::Text(lid))
            placeholders.push(self.dialect.placeholder(params.length()))
          }
          let del_sql = "DELETE FROM " +
            self.dialect.quote_identifier(table_name) +
            " WHERE " +
            self.dialect.quote_identifier("id") +
            " IN (" +
            placeholders.join(", ") +
            ")"
          try {
            let _ = tx.execute(del_sql, params)
          } catch {
            err => raise StorageError::Driver(err)
          }
        }
        for pair in to_delete_links {
          let (link_id, link_rec) = pair
          self.emit_deleted_join_rel_view_events(
            direct_rel_checks, link_id, link_rec, events, ledger,
          )
          self.push_mutation_event(
            events,
            RecordMutationEvent::new(
              kind=@core.MutationEventKind::Delete,
              record_name=rel.relation_name,
              record_id=link_id,
              record=None,
              old_record=Some(link_rec),
              changed_keys=[],
            ),
          )
        }
      }
      RelationLayout::InlineForeignKey(
        host_entity~,
        fk_property~,
        fk_column~,
        target_entity~,
      ) => {
        let tgt_ids = dying_ids_by_entity.get(target_entity).unwrap_or([])
        if tgt_ids.length() == 0 {
          continue
        }
        let host_mapping = self.require_entity(host_entity)
        // A property of the same name may have given the column its own.
        let fk_column = match host_mapping.column_by_property.get(fk_property) {
          Some(column) => column.column_name
          None => fk_column
        }
        let surviving_host_ids : Array[String] = []
        let dying_host_ids : Array[String] = []
        let seen_hosts : Map[String, Bool] = Map([])
        for chunk in chunk_strings(tgt_ids, chunk_sz) {
          for
            hid in self.foreign_key_host_ids_in_tx(
              tx, rel, host_entity, fk_property, chunk,
            ) {
            if !seen_hosts.contains(hid) {
              seen_hosts.set(hid, true)
              if visited.contains(dying_record_key(host_entity, hid)) {
                dying_host_ids.push(hid)
              } else {
                surviving_host_ids.push(hid)
              }
            }
          }
        }
        if surviving_host_ids.length() > 0 {
          has_prior_side_effects = true
          let patch : Map[String, @driver.SqlValue] = Map([])
          patch.set(fk_property, @driver.SqlValue::Null)
          for chunk in chunk_strings(surviving_host_ids, chunk_sz) {
            let id_vals = chunk.map(fn(s) { @driver.SqlValue::Text(s) })
            let _ = self.update_in_tx_with_ledger(
              tx,
              host_entity,
              MatchExp::In("id", id_vals),
              patch,
              events,
              ledger,
            )
          }
        }
        if dying_host_ids.length() > 0 {
          let ck = host_mapping.table_name + "\u0000" + fk_column
          match dying_fk_clears.get(ck) {
            Some((_, _, arr)) =>
              for hid in dying_host_ids {
                append_unique_str(arr, hid)
              }
            None => {
              dying_fk_clears.set(
                ck,
                (host_mapping.table_name, fk_column, dying_host_ids),
              )
              dying_fk_clear_keys.push(ck)
            }
          }
        }
      }
    }
  }

  // Phase 2b: Capture exact pre-delete snapshots of all dying records before breaking dying-to-dying FKs.
  // Root records were already fetched in `existing` and are unmodified by Phase 2a (which only updates
  // surviving hosts), so reuse `existing_root_map` directly without a redundant SELECT.
  let snapshots : Map[String, Record] = Map([])
  for ent in dying_entity_order {
    let ids = dying_ids_by_entity.get(ent).unwrap_or([])
    if ent == base_entity_name && map_has_all_ids(existing_root_map, ids) {
      for id in ids {
        match existing_root_map.get(id) {
          Some(r) => snapshots.set(dying_record_key(ent, id), r)
          None => ()
        }
      }
      continue
    }
    for chunk in chunk_strings(ids, chunk_sz) {
      let id_vals = chunk.map(fn(s) { @driver.SqlValue::Text(s) })
      let recs = self.find_in_tx(tx, ent, match_exp=MatchExp::In("id", id_vals))
      for r in recs {
        match r.id() {
          Some(rid) => snapshots.set(dying_record_key(ent, rid), r)
          None => ()
        }
      }
    }
  }

  // Phase 2c: Silently null dying-to-dying inline FKs so physical DELETE cannot fail on FK constraints
  // (covers 1:1 reliance where source holds FK, deep self-chains, and mutual reliance cycles).
  let cleared_root_columns : Map[String, Bool] = Map([])
  for ck in dying_fk_clear_keys {
    match dying_fk_clears.get(ck) {
      Some((table_name, fk_column, host_ids)) => {
        if host_ids.length() > 0 {
          has_prior_side_effects = true
          if table_name == root_mapping.table_name {
            cleared_root_columns.set(fk_column, true)
          }
        }
        for chunk in chunk_strings(host_ids, chunk_sz) {
          let params : Array[@driver.SqlValue] = []
          let placeholders : Array[String] = []
          for hid in chunk {
            params.push(@driver.SqlValue::Text(hid))
            placeholders.push(self.dialect.placeholder(params.length()))
          }
          let clear_sql = "UPDATE " +
            self.dialect.quote_identifier(table_name) +
            " SET " +
            self.dialect.quote_identifier(fk_column) +
            " = NULL WHERE " +
            self.dialect.quote_identifier("id") +
            " IN (" +
            placeholders.join(", ") +
            ")"
          try {
            let _ = tx.execute(clear_sql, params)
          } catch {
            err => raise StorageError::Driver(err)
          }
        }
      }
      None => ()
    }
  }

  // Phase 3: Execute physical DELETEs and emit Delete events in reverse discovery order (dependents first, roots last).
  // Re-verify `effective_match` on root rows only when it is a pure local scalar predicate whose columns
  // do not intersect with root columns cleared in Phase 2c; protect cascading deletes against partial deletion.
  let mut can_reverify_root_delete = is_local_only_match_exp(
    root_mapping, effective_match,
  )
  if can_reverify_root_delete && cleared_root_columns.length() > 0 {
    let match_props : Array[String] = []
    collect_local_match_columns(root_mapping, effective_match, match_props)
    for prop in match_props {
      match root_mapping.column_by_property.get(prop) {
        Some(col) if cleared_root_columns.contains(col.column_name) => {
          can_reverify_root_delete = false
          break
        }
        _ => ()
      }
    }
  }
  let root_id_set : Map[String, Bool] = Map([])
  for rid in root_ids {
    root_id_set.set(rid, true)
  }
  let actually_deleted_root_ids : Map[String, Bool] = Map([])
  for ent in dying_entity_order {
    let ent_mapping = self.require_entity(ent)
    let ids = dying_ids_by_entity.get(ent).unwrap_or([])
    if ent == base_entity_name {
      let ent_root_ids : Array[String] = []
      let self_cascade_ids : Array[String] = []
      for id in ids {
        if root_id_set.contains(id) {
          ent_root_ids.push(id)
        } else {
          self_cascade_ids.push(id)
        }
      }
      for chunk in chunk_strings(ent_root_ids, chunk_sz) {
        let params : Array[@driver.SqlValue] = []
        let placeholders : Array[String] = []
        for id in chunk {
          params.push(@driver.SqlValue::Text(id))
          placeholders.push(self.dialect.placeholder(params.length()))
        }
        let del_sql = if can_reverify_root_delete {
          let root_alias = "t0"
          let (recheck_where_sql, _) = self.compile_match_exp_with_alias(
            root_mapping, effective_match, root_alias, params, 1,
          )
          "DELETE FROM " +
          self.dialect.quote_identifier(root_mapping.table_name) +
          " AS " +
          self.dialect.quote_identifier(root_alias) +
          " WHERE " +
          self.qualified_col(root_alias, "id") +
          " IN (" +
          placeholders.join(", ") +
          ") AND (" +
          recheck_where_sql +
          ") RETURNING " +
          self.dialect.quote_identifier("id")
        } else {
          "DELETE FROM " +
          self.dialect.quote_identifier(root_mapping.table_name) +
          " WHERE " +
          self.dialect.quote_identifier("id") +
          " IN (" +
          placeholders.join(", ") +
          ") RETURNING " +
          self.dialect.quote_identifier("id")
        }
        validate_compiled_sql(self.dialect, del_sql, params)
        let del_rows = tx.query(del_sql, params) catch {
          err => raise StorageError::Driver(err)
        }
        let mut deleted_count = 0
        for dr in del_rows {
          match dr.get_at(0) {
            Some(@driver.SqlValue::Text(did)) => {
              deleted_count = deleted_count + 1
              actually_deleted_root_ids.set(did, true)
            }
            _ => ()
          }
        }
        if deleted_count < chunk.length() && has_prior_side_effects {
          raise StorageError::Driver(
            @driver.DriverError::RetryableConflict(
              sqlstate=Some("40001"),
              message="concurrent modification detected during cascading delete on entity '" +
                base_entity_name +
                "'; rolling back to prevent partial deletion",
            ),
          )
        }
      }
      for chunk in chunk_strings(self_cascade_ids, chunk_sz) {
        let params : Array[@driver.SqlValue] = []
        let placeholders : Array[String] = []
        for id in chunk {
          params.push(@driver.SqlValue::Text(id))
          placeholders.push(self.dialect.placeholder(params.length()))
        }
        let del_sql = "DELETE FROM " +
          self.dialect.quote_identifier(ent_mapping.table_name) +
          " WHERE " +
          self.dialect.quote_identifier("id") +
          " IN (" +
          placeholders.join(", ") +
          ")"
        try {
          let _ = tx.execute(del_sql, params)
        } catch {
          err => raise StorageError::Driver(err)
        }
      }
    } else {
      for chunk in chunk_strings(ids, chunk_sz) {
        let params : Array[@driver.SqlValue] = []
        let placeholders : Array[String] = []
        for id in chunk {
          params.push(@driver.SqlValue::Text(id))
          placeholders.push(self.dialect.placeholder(params.length()))
        }
        let del_sql = "DELETE FROM " +
          self.dialect.quote_identifier(ent_mapping.table_name) +
          " WHERE " +
          self.dialect.quote_identifier("id") +
          " IN (" +
          placeholders.join(", ") +
          ")"
        try {
          let _ = tx.execute(del_sql, params)
        } catch {
          err => raise StorageError::Driver(err)
        }
      }
    }
  }

  if !has_prior_side_effects && actually_deleted_root_ids.length() == 0 {
    return []
  }

  for item in dying_inline_rel_events {
    let (vname, lk, old_rec, dying_ent, dying_host_id) = item
    if dying_ent == base_entity_name &&
      root_id_set.contains(dying_host_id) &&
      !actually_deleted_root_ids.contains(dying_host_id) {
      continue
    }
    let was_member = ledger.get(vname, lk).unwrap_or(true)
    if was_member {
      self.push_mutation_event(
        events,
        RecordMutationEvent::new(
          kind=@core.MutationEventKind::Delete,
          record_name=vname,
          record_id=lk,
          record=None,
          old_record=Some(old_rec),
          changed_keys=[],
        ),
      )
    }
    ledger.set(vname, lk, false)
  }

  for i = ordered_targets.length() - 1; i >= 0; i = i - 1 {
    let (dying_ent, dying_id) = ordered_targets[i]
    if dying_ent == base_entity_name &&
      root_id_set.contains(dying_id) &&
      !actually_deleted_root_ids.contains(dying_id) {
      continue
    }
    let dkey = dying_record_key(dying_ent, dying_id)
    match snapshots.get(dkey) {
      Some(snap) => {
        match dying_entity_view_members.get(dkey) {
          Some(vnames) =>
            for vname in vnames {
              let was_member = ledger.get(vname, dying_id).unwrap_or(true)
              if was_member {
                self.push_mutation_event(
                  events,
                  RecordMutationEvent::new(
                    kind=@core.MutationEventKind::Delete,
                    record_name=vname,
                    record_id=dying_id,
                    record=None,
                    old_record=Some(snap.clone()),
                    changed_keys=[],
                  ),
                )
              }
              ledger.set(vname, dying_id, false)
            }
          None => ()
        }
        self.push_mutation_event(
          events,
          RecordMutationEvent::new(
            kind=@core.MutationEventKind::Delete,
            record_name=dying_ent,
            record_id=dying_id,
            record=None,
            old_record=Some(snap.clone()),
            changed_keys=[],
          ),
        )
      }
      None => ()
    }
  }

  let deleted_visited : Map[String, Bool] = if actually_deleted_root_ids.length() ==
    root_ids.length() {
    visited
  } else {
    let filtered : Map[String, Bool] = Map([])
    visited.each(fn(k, v) { filtered.set(k, v) })
    for rid in root_ids {
      if !actually_deleted_root_ids.contains(rid) {
        filtered.remove(dying_record_key(base_entity_name, rid))
      }
    }
    filtered
  }
  self.settle_before_view_checks_in_tx(
    tx,
    before_surviving_checks,
    events,
    ledger,
    skip_entity_keys=deleted_visited,
    skip_link_keys~,
  )

  let deleted_snapshots : Array[Record] = []
  for rid in root_ids {
    if !actually_deleted_root_ids.contains(rid) {
      continue
    }
    match snapshots.get(dying_record_key(base_entity_name, rid)) {
      Some(snap) => deleted_snapshots.push(snap)
      None => ()
    }
  }
  deleted_snapshots
}

///|
/// Creates a link in `relation_name` between `source_id` and `target_id` inside an active transaction.
/// For `ManyToMany` / property-bearing join tables, inserts the join row and emits a `Create` event
/// with `record_name = relation_name` plus stateless view diff events.
/// For `InlineForeignKey` relations, updates the host entity's FK column and emits `Update` + view events.
pub async fn ERStorage::create_relation_in_tx(
  self : ERStorage,
  _cap : @kernel.Cap,
  tx : &@driver.TransactionConn,
  relation_name : String,
  source_id : String,
  target_id : String,
  events : Array[RecordMutationEvent],
  properties~ : Map[String, @driver.SqlValue] = Map([]),
) -> Record raise StorageError {
  self.create_relation_in_tx_with_ledger(
    tx,
    relation_name,
    source_id,
    target_id,
    events,
    MembershipLedger::new(),
    properties~,
  ) catch {
    err => raise self.sanitize_write_error(relation_name, properties, err)
  }
}

///|
async fn ERStorage::create_relation_in_tx_with_ledger(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  relation_name : String,
  source_id : String,
  target_id : String,
  events : Array[RecordMutationEvent],
  ledger : MembershipLedger,
  properties~ : Map[String, @driver.SqlValue] = Map([]),
) -> Record raise StorageError {
  if self.table_map.is_abstract_relation(relation_name) {
    raise StorageError::InvalidRecord(
      "cannot directly create link on merged (abstract) relation '" +
      relation_name +
      "'; create via a concrete input relation instead",
    )
  }
  let merged_rel_input_opt = self.table_map.get_merged_relation_input(
    relation_name,
  )
  let rel = match merged_rel_input_opt {
    Some(inp) => self.require_relation(inp.physical_base_name)
    None => {
      match self.table_map.get_view(relation_name) {
        Some(v) if v.is_relation_view() =>
          raise StorageError::InvalidRecord(
            "cannot directly create link on filtered relation '" +
            relation_name +
            "'; create on base relation '" +
            v.resolved_base_name +
            "' instead",
          )
        _ => ()
      }
      self.require_relation(relation_name)
    }
  }
  let phys_rel_name = rel.relation_name
  // Enforce logical endpoint membership when declared source/target is a concrete merged input
  // or filtered entity view (prevents sibling-type pollution via direct create_relation).
  match self.schema.find_relation(relation_name) {
    Some(decl_rel) => {
      if self.table_map.get_view(decl_rel.source) is Some(_) {
        if self.find_one_in_tx(
            tx,
            decl_rel.source,
            MatchExp::Eq("id", @driver.SqlValue::Text(source_id)),
          )
          is None {
          raise StorageError::InvalidRecord(
            "source record '" +
            source_id +
            "' does not belong to declared source entity '" +
            decl_rel.source +
            "' of relation '" +
            relation_name +
            "'",
          )
        }
      }
      if self.table_map.get_view(decl_rel.target) is Some(_) {
        if self.find_one_in_tx(
            tx,
            decl_rel.target,
            MatchExp::Eq("id", @driver.SqlValue::Text(target_id)),
          )
          is None {
          raise StorageError::InvalidRecord(
            "target record '" +
            target_id +
            "' does not belong to declared target entity '" +
            decl_rel.target +
            "' of relation '" +
            relation_name +
            "'",
          )
        }
      }
    }
    None => ()
  }
  match rel.layout {
    RelationLayout::InlineForeignKey(host_entity~, fk_property~, ..) => {
      let extra_keys : Array[String] = []
      properties.each(fn(k, _v) { extra_keys.push(k) })
      if extra_keys.length() > 0 {
        raise StorageError::UnknownProperty(
          entity=relation_name,
          property=extra_keys[0],
        )
      }
      let (host_id, ref_id) = match rel.cardinality {
        @core.Cardinality::OneToMany => (target_id, source_id)
        _ => (source_id, target_id)
      }
      let patch : Map[String, @driver.SqlValue] = Map([])
      patch.set(fk_property, @driver.SqlValue::Text(ref_id))
      let updated = self.update_in_tx_with_ledger(
        tx,
        host_entity,
        MatchExp::Eq("id", @driver.SqlValue::Text(host_id)),
        patch,
        events,
        ledger,
      )
      if updated.length() == 0 {
        raise StorageError::RecordNotFound(entity=host_entity, id=host_id)
      }
      updated[0]
    }
    RelationLayout::JoinTable(table_name~, source_column~, target_column~) => {
      let supplied_keys : Array[String] = []
      properties.each(fn(k, _v) { supplied_keys.push(k) })
      for k in supplied_keys {
        if k == "id" || k == "source_id" || k == "target_id" {
          raise StorageError::InvalidRecord(
            "cannot override reserved join-table column '" +
            k +
            "' via properties on relation " +
            relation_name,
          )
        }
        if rel.has_discriminator && k == merged_type_column_name {
          raise StorageError::InvalidRecord(
            "cannot explicitly set discriminator column '" +
            merged_type_column_name +
            "' on relation '" +
            relation_name +
            "'",
          )
        }
        match merged_rel_input_opt {
          Some(inp) =>
            if !inp.writable_properties.contains(k) {
              raise StorageError::UnknownProperty(
                entity=relation_name,
                property=k,
              )
            }
          None => ()
        }
        if !rel.column_by_property.contains(k) {
          raise StorageError::UnknownProperty(entity=relation_name, property=k)
        }
      }
      let properties = self.offload_external_blob_fields(
        relation_name,
        phys_rel_name,
        rel.columns,
        properties,
      )
      if rel.is_symmetric && rel.source_entity == rel.target_entity {
        let dup_params : Array[@driver.SqlValue] = [
          @driver.SqlValue::Text(source_id),
          @driver.SqlValue::Text(target_id),
          @driver.SqlValue::Text(target_id),
          @driver.SqlValue::Text(source_id),
        ]
        let type_filter_sql = match merged_rel_input_opt {
          Some(inp) => {
            dup_params.push(@driver.SqlValue::Text(inp.discriminator_value))
            " AND " +
            self.dialect.quote_identifier(merged_type_column_name) +
            " = " +
            self.dialect.placeholder(dup_params.length())
          }
          None => ""
        }
        let dup_sql = "SELECT " +
          self.dialect.quote_identifier("id") +
          " FROM " +
          self.dialect.quote_identifier(table_name) +
          " WHERE ((" +
          self.dialect.quote_identifier(source_column) +
          " = " +
          self.dialect.placeholder(1) +
          " AND " +
          self.dialect.quote_identifier(target_column) +
          " = " +
          self.dialect.placeholder(2) +
          ") OR (" +
          self.dialect.quote_identifier(source_column) +
          " = " +
          self.dialect.placeholder(3) +
          " AND " +
          self.dialect.quote_identifier(target_column) +
          " = " +
          self.dialect.placeholder(4) +
          "))" +
          type_filter_sql +
          " LIMIT 1"
        let dup_rows = self.checked_query_tx(tx, dup_sql, dup_params)
        if dup_rows.length() > 0 {
          raise StorageError::Driver(
            @driver.DriverError::UniqueViolation(
              constraint=Some("uq_sym_" + table_name),
              message="duplicate symmetric relation link between '" +
                source_id +
                "' and '" +
                target_id +
                "' in " +
                relation_name,
            ),
          )
        }
      }
      let before_ep_checks = self.collect_link_endpoint_checks_in_tx(
        tx,
        rel,
        [source_id],
        [target_id],
      )
      let link_id = self.allocate_id_in_tx(tx)
      let insert_cols : Array[String] = []
      let placeholders : Array[String] = []
      let params : Array[@driver.SqlValue] = []
      let stored_fields : Map[String, @driver.SqlValue] = Map([])
      let changed_keys : Array[String] = []
      for col in rel.columns {
        let (raw_value, was_populated) = if col.property_name == "id" {
          (@driver.SqlValue::Text(link_id), true)
        } else if col.property_name == "source_id" {
          (@driver.SqlValue::Text(source_id), true)
        } else if col.property_name == "target_id" {
          (@driver.SqlValue::Text(target_id), true)
        } else if rel.has_discriminator &&
          col.property_name == merged_type_column_name {
          match merged_rel_input_opt {
            Some(inp) => (@driver.SqlValue::Text(inp.discriminator_value), true)
            None => (@driver.SqlValue::Text(relation_name), true)
          }
        } else {
          match properties.get(col.property_name) {
            Some(v) => (v, true)
            None =>
              match merged_rel_input_opt {
                Some(inp) =>
                  match inp.default_values.get(col.property_name) {
                    Some(dv) => (dv, true)
                    None => (@driver.SqlValue::Null, false)
                  }
                None =>
                  match col.default_value {
                    Some(dv) => (dv, true)
                    None => (@driver.SqlValue::Null, false)
                  }
              }
          }
        }
        let db_val = self.encode_value_for_column(
          col,
          raw_value,
          of=relation_name,
          id=link_id,
        )
        let logical_val = self.decode_value_for_column(col, db_val)
        insert_cols.push(self.dialect.quote_identifier(col.column_name))
        params.push(db_val)
        placeholders.push(self.dialect.placeholder(params.length()))
        stored_fields.set(col.property_name, logical_val)
        if was_populated {
          changed_keys.push(col.property_name)
        }
      }
      match merged_rel_input_opt {
        Some(inp) =>
          for req_prop in inp.required_properties {
            match stored_fields.get(req_prop) {
              None | Some(@driver.SqlValue::Null) =>
                raise StorageError::InvalidRecord(
                  "missing required property '" +
                  req_prop +
                  "' on relation '" +
                  relation_name +
                  "'",
                )
              Some(_) => ()
            }
          }
        None => ()
      }
      validate_check_constraints_for_row(
        phys_rel_name,
        rel.managed_constraints,
        stored_fields,
      )
      let sql = "INSERT INTO " +
        self.dialect.quote_identifier(table_name) +
        " (" +
        insert_cols.join(", ") +
        ") VALUES (" +
        placeholders.join(", ") +
        ")"
      try {
        let _ = tx.execute(sql, params)
      } catch {
        err =>
          raise classify_managed_write_error(
            self.dialect,
            phys_rel_name,
            rel.managed_constraints,
            err,
            stored_fields,
          )
      }
      let link_rec = Record::new(fields=stored_fields)
      self.push_mutation_event(
        events,
        RecordMutationEvent::new(
          kind=@core.MutationEventKind::Create,
          record_name=phys_rel_name,
          record_id=link_id,
          record=Some(link_rec.clone()),
          old_record=None,
          changed_keys~,
        ),
      )
      self.emit_creation_join_rel_view_events_in_tx(
        tx, rel, link_id, link_rec, events, ledger,
      )
      self.settle_before_view_checks_in_tx(tx, before_ep_checks, events, ledger)
      link_rec
    }
  }
}

///|
/// Removes a link in `relation_name` between `source_id` and `target_id` inside an active transaction.
/// For `ManyToMany` / property-bearing join tables, deletes matching link row(s) and emits `Delete` events.
/// For `InlineForeignKey` relations, sets the host FK column to `NULL` if currently linked and emits `Update` + view events.
pub async fn ERStorage::delete_relation_in_tx(
  self : ERStorage,
  _cap : @kernel.Cap,
  tx : &@driver.TransactionConn,
  relation_name : String,
  source_id : String,
  target_id : String,
  events : Array[RecordMutationEvent],
) -> Array[Record] raise StorageError {
  self.delete_relation_in_tx_with_ledger(
    tx,
    relation_name,
    source_id,
    target_id,
    events,
    MembershipLedger::new(),
  )
}

///|
async fn ERStorage::delete_relation_in_tx_with_ledger(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  relation_name : String,
  source_id : String,
  target_id : String,
  events : Array[RecordMutationEvent],
  ledger : MembershipLedger,
) -> Array[Record] raise StorageError {
  let (rel, rel_view_opt) = self.resolve_relation_target(relation_name)
  match rel.layout {
    RelationLayout::InlineForeignKey(host_entity~, fk_property~, ..) => {
      match rel_view_opt {
        Some(rv) => {
          let matched = self.check_inline_links_match_view_in_tx(tx, rv, rel, [
            (source_id, target_id),
          ])
          if !matched.contains(inline_link_key(source_id, target_id)) {
            return []
          }
        }
        None => ()
      }
      let (host_id, ref_id) = match rel.cardinality {
        @core.Cardinality::OneToMany => (target_id, source_id)
        _ => (source_id, target_id)
      }
      let patch : Map[String, @driver.SqlValue] = Map([])
      patch.set(fk_property, @driver.SqlValue::Null)
      self.update_in_tx_with_ledger(
        tx,
        host_entity,
        self.match_foreign_key_hosts(
          rel,
          MatchExp::And(
            MatchExp::Eq("id", @driver.SqlValue::Text(host_id)),
            MatchExp::Eq(fk_property, @driver.SqlValue::Text(ref_id)),
          ),
        ),
        patch,
        events,
        ledger,
      )
    }
    RelationLayout::JoinTable(table_name~, source_column~, target_column~) => {
      let join_alias = "j0"
      let select_cols = rel.columns.map(fn(c) {
        self.qualified_col(join_alias, c.column_name) +
        " AS " +
        self.dialect.quote_identifier(c.property_name)
      })
      let params : Array[@driver.SqlValue] = []
      let where_sql = if rel.is_symmetric &&
        rel.source_entity == rel.target_entity {
        params.push(@driver.SqlValue::Text(source_id))
        let p1 = self.dialect.placeholder(params.length())
        params.push(@driver.SqlValue::Text(target_id))
        let p2 = self.dialect.placeholder(params.length())
        params.push(@driver.SqlValue::Text(target_id))
        let p3 = self.dialect.placeholder(params.length())
        params.push(@driver.SqlValue::Text(source_id))
        let p4 = self.dialect.placeholder(params.length())
        "((" +
        self.qualified_col(join_alias, source_column) +
        " = " +
        p1 +
        " AND " +
        self.qualified_col(join_alias, target_column) +
        " = " +
        p2 +
        ") OR (" +
        self.qualified_col(join_alias, source_column) +
        " = " +
        p3 +
        " AND " +
        self.qualified_col(join_alias, target_column) +
        " = " +
        p4 +
        "))"
      } else {
        params.push(@driver.SqlValue::Text(source_id))
        let p1 = self.dialect.placeholder(params.length())
        params.push(@driver.SqlValue::Text(target_id))
        let p2 = self.dialect.placeholder(params.length())
        self.qualified_col(join_alias, source_column) +
        " = " +
        p1 +
        " AND " +
        self.qualified_col(join_alias, target_column) +
        " = " +
        p2
      }
      let (join_clauses, view_clause) = match rel_view_opt {
        Some(rv) => {
          let src_m = self.require_entity(rel.source_entity)
          let tgt_m = self.require_entity(rel.target_entity)
          let (rv_sql, _) = self.compile_relation_match_exp_with_aliases(
            rel,
            src_m,
            tgt_m,
            rv.resolved_match_exp,
            Some(join_alias),
            "s0",
            "t0",
            params,
            1,
          )
          (
            " INNER JOIN " +
            self.dialect.quote_identifier(src_m.table_name) +
            " AS " +
            self.dialect.quote_identifier("s0") +
            " ON " +
            self.qualified_col("s0", "id") +
            " = " +
            self.qualified_col(join_alias, source_column) +
            " INNER JOIN " +
            self.dialect.quote_identifier(tgt_m.table_name) +
            " AS " +
            self.dialect.quote_identifier("t0") +
            " ON " +
            self.qualified_col("t0", "id") +
            " = " +
            self.qualified_col(join_alias, target_column),
            " AND (" + rv_sql + ")",
          )
        }
        None => ("", "")
      }
      let sel_sql = "SELECT " +
        select_cols.join(", ") +
        " FROM " +
        self.dialect.quote_identifier(table_name) +
        " AS " +
        self.dialect.quote_identifier(join_alias) +
        join_clauses +
        " WHERE " +
        where_sql +
        view_clause +
        " ORDER BY " +
        self.qualified_col(join_alias, "id") +
        " ASC"
      let rows = self.checked_query_tx(tx, sel_sql, params)
      if rows.length() == 0 {
        return []
      }
      let deleted : Array[Record] = []
      let link_ids : Array[String] = []
      let link_before_map : Map[String, Record] = Map([])
      let src_ids : Array[String] = []
      let tgt_ids : Array[String] = []
      for row in rows {
        let decoded = self.decode_row_to_fields(rel.column_by_property, row)
        let old_link = Record::new(fields=decoded)
        let link_id = old_link.id().unwrap_or("")
        deleted.push(old_link)
        link_ids.push(link_id)
        link_before_map.set(link_id, old_link)
        match old_link.get("source_id") {
          Some(@driver.SqlValue::Text(sid)) => append_unique_str(src_ids, sid)
          _ => ()
        }
        match old_link.get("target_id") {
          Some(@driver.SqlValue::Text(tid)) => append_unique_str(tgt_ids, tid)
          _ => ()
        }
      }
      let direct_rel_checks = self.collect_direct_join_rel_view_checks_in_tx(
        tx, rel, link_ids, link_before_map,
      )
      let before_ep_checks = self.collect_link_endpoint_checks_in_tx(
        tx, rel, src_ids, tgt_ids,
      )
      for old_link in deleted {
        let link_id = old_link.id().unwrap_or("")
        let del_sql = "DELETE FROM " +
          self.dialect.quote_identifier(table_name) +
          " WHERE " +
          self.dialect.quote_identifier("id") +
          " = " +
          self.dialect.placeholder(1)
        try {
          let _ = tx.execute(del_sql, [@driver.SqlValue::Text(link_id)])
        } catch {
          err => raise StorageError::Driver(err)
        }
        self.emit_deleted_join_rel_view_events(
          direct_rel_checks, link_id, old_link, events, ledger,
        )
        self.push_mutation_event(
          events,
          RecordMutationEvent::new(
            kind=@core.MutationEventKind::Delete,
            record_name=rel.relation_name,
            record_id=link_id,
            record=None,
            old_record=Some(old_link.clone()),
            changed_keys=[],
          ),
        )
      }
      self.settle_before_view_checks_in_tx(tx, before_ep_checks, events, ledger)
      deleted
    }
  }
}

///|
async fn ERStorage::find_relations_with_query_fn(
  self : ERStorage,
  run_query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow],
  relation_name : String,
  source_id : String?,
  target_id : String?,
) -> Array[Record] raise StorageError {
  let (rel, rel_view_opt) = self.resolve_relation_target(relation_name)
  match rel.layout {
    RelationLayout::JoinTable(table_name~, source_column~, target_column~) => {
      let join_alias = "j0"
      let select_cols = rel.columns.map(fn(c) {
        self.qualified_col(join_alias, c.column_name) +
        " AS " +
        self.dialect.quote_identifier(c.property_name)
      })
      let params : Array[@driver.SqlValue] = []
      let is_sym_self = rel.is_symmetric &&
        rel.source_entity == rel.target_entity
      let where_sql = if is_sym_self {
        match (source_id, target_id) {
          (Some(sid), Some(tid)) => {
            params.push(@driver.SqlValue::Text(sid))
            let p1 = self.dialect.placeholder(params.length())
            params.push(@driver.SqlValue::Text(tid))
            let p2 = self.dialect.placeholder(params.length())
            params.push(@driver.SqlValue::Text(tid))
            let p3 = self.dialect.placeholder(params.length())
            params.push(@driver.SqlValue::Text(sid))
            let p4 = self.dialect.placeholder(params.length())
            "((" +
            self.qualified_col(join_alias, source_column) +
            " = " +
            p1 +
            " AND " +
            self.qualified_col(join_alias, target_column) +
            " = " +
            p2 +
            ") OR (" +
            self.qualified_col(join_alias, source_column) +
            " = " +
            p3 +
            " AND " +
            self.qualified_col(join_alias, target_column) +
            " = " +
            p4 +
            "))"
          }
          (Some(sid), None) => {
            params.push(@driver.SqlValue::Text(sid))
            let p1 = self.dialect.placeholder(params.length())
            params.push(@driver.SqlValue::Text(sid))
            let p2 = self.dialect.placeholder(params.length())
            "(" +
            self.qualified_col(join_alias, source_column) +
            " = " +
            p1 +
            " OR " +
            self.qualified_col(join_alias, target_column) +
            " = " +
            p2 +
            ")"
          }
          (None, Some(tid)) => {
            params.push(@driver.SqlValue::Text(tid))
            let p1 = self.dialect.placeholder(params.length())
            params.push(@driver.SqlValue::Text(tid))
            let p2 = self.dialect.placeholder(params.length())
            "(" +
            self.qualified_col(join_alias, target_column) +
            " = " +
            p1 +
            " OR " +
            self.qualified_col(join_alias, source_column) +
            " = " +
            p2 +
            ")"
          }
          (None, None) => "1 = 1"
        }
      } else {
        let conds : Array[String] = []
        match source_id {
          Some(sid) => {
            params.push(@driver.SqlValue::Text(sid))
            conds.push(
              self.qualified_col(join_alias, source_column) +
              " = " +
              self.dialect.placeholder(params.length()),
            )
          }
          None => ()
        }
        match target_id {
          Some(tid) => {
            params.push(@driver.SqlValue::Text(tid))
            conds.push(
              self.qualified_col(join_alias, target_column) +
              " = " +
              self.dialect.placeholder(params.length()),
            )
          }
          None => ()
        }
        if conds.length() == 0 {
          "1 = 1"
        } else {
          conds.join(" AND ")
        }
      }
      let (join_clauses, view_clause) = match rel_view_opt {
        Some(rv) => {
          let src_m = self.require_entity(rel.source_entity)
          let tgt_m = self.require_entity(rel.target_entity)
          let (rv_sql, _) = self.compile_relation_match_exp_with_aliases(
            rel,
            src_m,
            tgt_m,
            rv.resolved_match_exp,
            Some(join_alias),
            "s0",
            "t0",
            params,
            1,
          )
          (
            " INNER JOIN " +
            self.dialect.quote_identifier(src_m.table_name) +
            " AS " +
            self.dialect.quote_identifier("s0") +
            " ON " +
            self.qualified_col("s0", "id") +
            " = " +
            self.qualified_col(join_alias, source_column) +
            " INNER JOIN " +
            self.dialect.quote_identifier(tgt_m.table_name) +
            " AS " +
            self.dialect.quote_identifier("t0") +
            " ON " +
            self.qualified_col("t0", "id") +
            " = " +
            self.qualified_col(join_alias, target_column),
            " AND (" + rv_sql + ")",
          )
        }
        None => ("", "")
      }
      let sql = "SELECT " +
        select_cols.join(", ") +
        " FROM " +
        self.dialect.quote_identifier(table_name) +
        " AS " +
        self.dialect.quote_identifier(join_alias) +
        join_clauses +
        " WHERE " +
        where_sql +
        view_clause +
        " ORDER BY " +
        self.qualified_col(join_alias, "id") +
        " ASC"
      let rows = self.checked_run_query(run_query, sql, params)
      let out : Array[Record] = []
      for row in rows {
        out.push(
          Record::new(
            fields=self.decode_row_to_fields(rel.column_by_property, row),
          ),
        )
      }
      out
    }
    RelationLayout::InlineForeignKey(host_entity~, fk_property~, fk_column~, ..) =>
      match rel_view_opt {
        Some(rv) => {
          let src_m = self.require_entity(rel.source_entity)
          let tgt_m = self.require_entity(rel.target_entity)
          let params : Array[@driver.SqlValue] = []
          let conds : Array[String] = []
          match source_id {
            Some(sid) => {
              params.push(@driver.SqlValue::Text(sid))
              conds.push(
                self.qualified_col("s0", "id") +
                " = " +
                self.dialect.placeholder(params.length()),
              )
            }
            None => ()
          }
          match target_id {
            Some(tid) => {
              params.push(@driver.SqlValue::Text(tid))
              conds.push(
                self.qualified_col("t0", "id") +
                " = " +
                self.dialect.placeholder(params.length()),
              )
            }
            None => ()
          }
          let (rv_sql, _) = self.compile_relation_match_exp_with_aliases(
            rel,
            src_m,
            tgt_m,
            rv.resolved_match_exp,
            None,
            "s0",
            "t0",
            params,
            1,
          )
          conds.push("(" + rv_sql + ")")
          let (from_sql, order_col) = if rel.cardinality ==
            @core.Cardinality::OneToMany {
            (
              "FROM " +
              self.dialect.quote_identifier(tgt_m.table_name) +
              " AS " +
              self.dialect.quote_identifier("t0") +
              " INNER JOIN " +
              self.dialect.quote_identifier(src_m.table_name) +
              " AS " +
              self.dialect.quote_identifier("s0") +
              " ON " +
              self.qualified_col("s0", "id") +
              " = " +
              self.qualified_col("t0", fk_column),
              self.qualified_col("t0", "id"),
            )
          } else {
            (
              "FROM " +
              self.dialect.quote_identifier(src_m.table_name) +
              " AS " +
              self.dialect.quote_identifier("s0") +
              " INNER JOIN " +
              self.dialect.quote_identifier(tgt_m.table_name) +
              " AS " +
              self.dialect.quote_identifier("t0") +
              " ON " +
              self.qualified_col("t0", "id") +
              " = " +
              self.qualified_col("s0", fk_column),
              self.qualified_col("s0", "id"),
            )
          }
          let sql = "SELECT " +
            self.qualified_col("s0", "id") +
            " AS \"source_id\", " +
            self.qualified_col("t0", "id") +
            " AS \"target_id\" " +
            from_sql +
            " WHERE " +
            conds.join(" AND ") +
            " ORDER BY " +
            order_col +
            " ASC"
          let rows = self.checked_run_query(run_query, sql, params)
          let out : Array[Record] = []
          for row in rows {
            match (row.get_at(0), row.get_at(1)) {
              (
                Some(@driver.SqlValue::Text(sid)),
                Some(@driver.SqlValue::Text(tid)),
              ) => out.push(make_inline_link_record(sid, tid))
              _ => ()
            }
          }
          out
        }
        None => {
          let mut m = MatchExp::IsNotNull(fk_property)
          match rel.cardinality {
            @core.Cardinality::OneToMany => {
              match source_id {
                Some(sid) =>
                  m = MatchExp::And(
                    m,
                    MatchExp::Eq(fk_property, @driver.SqlValue::Text(sid)),
                  )
                None => ()
              }
              match target_id {
                Some(tid) =>
                  m = MatchExp::And(
                    m,
                    MatchExp::Eq("id", @driver.SqlValue::Text(tid)),
                  )
                None => ()
              }
            }
            _ => {
              match source_id {
                Some(sid) =>
                  m = MatchExp::And(
                    m,
                    MatchExp::Eq("id", @driver.SqlValue::Text(sid)),
                  )
                None => ()
              }
              match target_id {
                Some(tid) =>
                  m = MatchExp::And(
                    m,
                    MatchExp::Eq(fk_property, @driver.SqlValue::Text(tid)),
                  )
                None => ()
              }
            }
          }
          let host_rows = self.find_with_query_fn(
            run_query,
            host_entity,
            m,
            AttributeQuery::Fields(["id", fk_property]),
          )
          let out : Array[Record] = []
          for hr in host_rows {
            let fields : Map[String, @driver.SqlValue] = Map([])
            match rel.cardinality {
              @core.Cardinality::OneToMany => {
                fields.set(
                  "source_id",
                  hr.get(fk_property).unwrap_or(@driver.SqlValue::Null),
                )
                fields.set(
                  "target_id",
                  hr.get("id").unwrap_or(@driver.SqlValue::Null),
                )
              }
              _ => {
                fields.set(
                  "source_id",
                  hr.get("id").unwrap_or(@driver.SqlValue::Null),
                )
                fields.set(
                  "target_id",
                  hr.get(fk_property).unwrap_or(@driver.SqlValue::Null),
                )
              }
            }
            out.push(Record::new(fields~))
          }
          out
        }
      }
  }
}

///|
/// Queries links of a relation inside an active transaction.
pub async fn ERStorage::find_relations_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  relation_name : String,
  source_id~ : String? = None,
  target_id~ : String? = None,
) -> Array[Record] raise StorageError {
  self.find_relations_with_query_fn(
    async fn(sql, params) { tx.query(sql, params) },
    relation_name,
    source_id,
    target_id,
  ) catch {
    err => raise sanitize_storage_error(err, [])
  }
}

///|
/// Queries links of a relation directly on `driver`.
pub async fn ERStorage::find_relations(
  self : ERStorage,
  driver : &@driver.DatabaseDriver,
  relation_name : String,
  source_id~ : String? = None,
  target_id~ : String? = None,
) -> Array[Record] raise StorageError {
  self.find_relations_with_query_fn(
    async fn(sql, params) { driver.query(sql, params) },
    relation_name,
    source_id,
    target_id,
  ) catch {
    err => raise sanitize_storage_error(err, [])
  }
}

///|
/// Queries records outside an explicit transaction directly on `driver`.
/// On PostgreSQL when `iterative_scan` is set, wraps execution in a short transaction so
/// `SET LOCAL hnsw.iterative_scan` takes effect without polluting the connection pool.
pub async fn ERStorage::find(
  self : ERStorage,
  driver : &@driver.DatabaseDriver,
  entity_name : String,
  match_exp~ : MatchExp = MatchExp::All,
  query~ : AttributeQuery = AttributeQuery::All,
  limit~ : Int32? = None,
  modifier~ : Modifier? = None,
  include_distance_as~ : String? = None,
  iterative_scan~ : HnswIterativeScan? = None,
) -> Array[Record] raise StorageError {
  match (self.dialect, iterative_scan) {
    (@driver.Dialect::Postgres, Some(_)) =>
      @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(tx) {
        self.find_in_tx(
          tx,
          entity_name,
          match_exp~,
          query~,
          limit~,
          modifier~,
          include_distance_as~,
          iterative_scan~,
        )
      }) catch {
        err => raise lift_driver_or_storage_error(err)
      }
    _ =>
      self.find_with_query_fn(
        async fn(sql, params) { driver.query(sql, params) },
        entity_name,
        match_exp,
        query,
        limit~,
        modifier~,
        include_distance_as~,
      ) catch {
        err => raise sanitize_storage_error(err, [])
      }
  }
}

///|
/// Queries at most one record outside an explicit transaction directly on `driver`.
pub async fn ERStorage::find_one(
  self : ERStorage,
  driver : &@driver.DatabaseDriver,
  entity_name : String,
  match_exp : MatchExp,
  query~ : AttributeQuery = AttributeQuery::All,
  modifier~ : Modifier? = None,
  include_distance_as~ : String? = None,
  iterative_scan~ : HnswIterativeScan? = None,
) -> Record? raise StorageError {
  let rows = self.find(
    driver,
    entity_name,
    match_exp~,
    query~,
    limit=Some(1),
    modifier~,
    include_distance_as~,
    iterative_scan~,
  )
  if rows.length() == 0 {
    None
  } else {
    Some(rows[0])
  }
}

///|
/// Inserts a new entity record in an atomic transaction on `driver`.
/// Mutation events are appended to `events` only after the transaction commits.
pub async fn ERStorage::create(
  self : ERStorage,
  _cap : @kernel.Cap,
  driver : &@driver.DatabaseDriver,
  entity_name : String,
  data : Map[String, @driver.SqlValue],
  events : Array[RecordMutationEvent],
) -> Record raise StorageError {
  let (rec, tx_events) = @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(
    tx,
  ) {
    let local_events : Array[RecordMutationEvent] = []
    let created = self.create_in_tx(
      @kernel.Cap::mint(),
      tx,
      entity_name,
      data,
      local_events,
    )
    (created, local_events)
  }) catch {
    err => raise lift_driver_or_storage_error(err)
  }
  for ev in tx_events {
    events.push(ev)
  }
  rec
}

///|
/// Inserts a batch of entity records in a single atomic transaction on `driver`.
/// Mutation events are appended to `events` only after the transaction commits.
pub async fn ERStorage::create_batch(
  self : ERStorage,
  _cap : @kernel.Cap,
  driver : &@driver.DatabaseDriver,
  entity_name : String,
  rows : Array[Map[String, @driver.SqlValue]],
  events : Array[RecordMutationEvent],
) -> Array[Record] raise StorageError {
  let (recs, tx_events) = @driver.with_transaction(
    @kernel.Cap::mint(),
    driver,
    async fn(tx) {
      let local_events : Array[RecordMutationEvent] = []
      let created = self.create_batch_in_tx(
        @kernel.Cap::mint(),
        tx,
        entity_name,
        rows,
        local_events,
      )
      (created, local_events)
    },
  ) catch {
    err => raise lift_driver_or_storage_error(err)
  }
  for ev in tx_events {
    events.push(ev)
  }
  recs
}

///|
/// Updates matching entity records in an atomic transaction on `driver`.
/// Mutation events are appended to `events` only after the transaction commits.
pub async fn ERStorage::update(
  self : ERStorage,
  _cap : @kernel.Cap,
  driver : &@driver.DatabaseDriver,
  entity_name : String,
  match_exp : MatchExp,
  patch : Map[String, @driver.SqlValue],
  events : Array[RecordMutationEvent],
  old_record_policy~ : UpdateOldRecordPolicy = UpdateOldRecordPolicy::FullSnapshot,
) -> Array[Record] raise StorageError {
  let (recs, tx_events) = @driver.with_transaction(
    @kernel.Cap::mint(),
    driver,
    async fn(tx) {
      let local_events : Array[RecordMutationEvent] = []
      let updated = self.update_in_tx(
        @kernel.Cap::mint(),
        tx,
        entity_name,
        match_exp,
        patch,
        local_events,
        old_record_policy~,
      )
      (updated, local_events)
    },
  ) catch {
    err => raise lift_driver_or_storage_error(err)
  }
  for ev in tx_events {
    events.push(ev)
  }
  recs
}

///|
/// Deletes matching entity records in an atomic transaction on `driver`.
/// Mutation events are appended to `events` only after the transaction commits.
pub async fn ERStorage::delete(
  self : ERStorage,
  _cap : @kernel.Cap,
  driver : &@driver.DatabaseDriver,
  entity_name : String,
  match_exp : MatchExp,
  events : Array[RecordMutationEvent],
) -> Array[Record] raise StorageError {
  let (recs, tx_events) = @driver.with_transaction(
    @kernel.Cap::mint(),
    driver,
    async fn(tx) {
      let local_events : Array[RecordMutationEvent] = []
      let deleted = self.delete_in_tx(
        @kernel.Cap::mint(),
        tx,
        entity_name,
        match_exp,
        local_events,
      )
      (deleted, local_events)
    },
  ) catch {
    err => raise lift_driver_or_storage_error(err)
  }
  for ev in tx_events {
    events.push(ev)
  }
  recs
}

///|
/// Creates a relation link in an atomic transaction on `driver`.
pub async fn ERStorage::create_relation(
  self : ERStorage,
  _cap : @kernel.Cap,
  driver : &@driver.DatabaseDriver,
  relation_name : String,
  source_id : String,
  target_id : String,
  events : Array[RecordMutationEvent],
  properties~ : Map[String, @driver.SqlValue] = Map([]),
) -> Record raise StorageError {
  let (rec, tx_events) = @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(
    tx,
  ) {
    let local_events : Array[RecordMutationEvent] = []
    let created = self.create_relation_in_tx(
      @kernel.Cap::mint(),
      tx,
      relation_name,
      source_id,
      target_id,
      local_events,
      properties~,
    )
    (created, local_events)
  }) catch {
    err => raise lift_driver_or_storage_error(err)
  }
  for ev in tx_events {
    events.push(ev)
  }
  rec
}

///|
/// Removes a relation link in an atomic transaction on `driver`.
pub async fn ERStorage::delete_relation(
  self : ERStorage,
  _cap : @kernel.Cap,
  driver : &@driver.DatabaseDriver,
  relation_name : String,
  source_id : String,
  target_id : String,
  events : Array[RecordMutationEvent],
) -> Array[Record] raise StorageError {
  let (recs, tx_events) = @driver.with_transaction(
    @kernel.Cap::mint(),
    driver,
    async fn(tx) {
      let local_events : Array[RecordMutationEvent] = []
      let deleted = self.delete_relation_in_tx(
        @kernel.Cap::mint(),
        tx,
        relation_name,
        source_id,
        target_id,
        local_events,
      )
      (deleted, local_events)
    },
  ) catch {
    err => raise lift_driver_or_storage_error(err)
  }
  for ev in tx_events {
    events.push(ev)
  }
  recs
}
