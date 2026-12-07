///|
/// Entity-Relation SQL storage engine over an async `&DatabaseDriver`.
pub struct ERStorage {
  schema : @core.Schema
  table_map : EntityToTableMap
  dialect : @driver.Dialect
  priv mut next_id : Int64
}

///|
/// Creates a new `ERStorage` instance compiled from `schema` for `dialect`.
pub fn ERStorage::new(
  schema : @core.Schema,
  dialect : @driver.Dialect,
) -> ERStorage {
  {
    schema,
    table_map: EntityToTableMap::from_schema(schema),
    dialect,
    next_id: 1L,
  }
}

///|
fn ERStorage::allocate_id(self : ERStorage) -> String {
  let id = self.next_id
  self.next_id = id + 1L
  "rec_" + id.to_string()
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
fn col_type_for_dialect(
  col : ColumnMapping,
  dialect : @driver.Dialect,
) -> String {
  match dialect {
    @driver.Dialect::Sqlite => col.sqlite_type
    @driver.Dialect::Postgres => col.postgres_type
  }
}

///|
fn ERStorage::compile_create_table_sql(
  self : ERStorage,
  mapping : EntityMapping,
) -> String {
  let parts : Array[String] = []
  for col in mapping.columns {
    let qcol = self.dialect.quote_identifier(col.column_name)
    let typ = col_type_for_dialect(col, self.dialect)
    let suffix = if col.is_primary_key {
      " PRIMARY KEY"
    } else if !col.nullable {
      " NOT NULL"
    } else {
      ""
    }
    parts.push(qcol + " " + typ + suffix)
  }
  "CREATE TABLE IF NOT EXISTS " +
  self.dialect.quote_identifier(mapping.table_name) +
  " (" +
  parts.join(", ") +
  ")"
}

///|
/// Creates physical tables for all mapped entities and the system interaction event table.
pub async fn ERStorage::setup(
  self : ERStorage,
  driver : &@driver.DatabaseDriver,
) -> Unit raise StorageError {
  let mappings : Array[EntityMapping] = []
  self.table_map.entities.each(fn(_k, m) { mappings.push(m) })
  for m in mappings {
    let ddl = self.compile_create_table_sql(m)
    try {
      let _ = driver.execute(ddl, [])
    } catch {
      err => raise StorageError::Driver(err)
    }
  }
}

///|
fn ERStorage::compile_match_exp(
  self : ERStorage,
  mapping : EntityMapping,
  exp : MatchExp,
  params : Array[@driver.SqlValue],
) -> String raise StorageError {
  match exp {
    MatchExp::All => "1 = 1"
    MatchExp::Eq(field, val) => {
      let col = require_column(mapping, field)
      let qcol = self.dialect.quote_identifier(col.column_name)
      match val {
        @driver.SqlValue::Null => qcol + " IS NULL"
        _ => {
          params.push(val)
          qcol + " = " + self.dialect.placeholder(params.length())
        }
      }
    }
    MatchExp::Ne(field, val) => {
      let col = require_column(mapping, field)
      let qcol = self.dialect.quote_identifier(col.column_name)
      match val {
        @driver.SqlValue::Null => qcol + " IS NOT NULL"
        _ => {
          params.push(val)
          qcol + " <> " + self.dialect.placeholder(params.length())
        }
      }
    }
    MatchExp::Gt(field, val) => {
      let col = require_column(mapping, field)
      params.push(val)
      self.dialect.quote_identifier(col.column_name) +
      " > " +
      self.dialect.placeholder(params.length())
    }
    MatchExp::Gte(field, val) => {
      let col = require_column(mapping, field)
      params.push(val)
      self.dialect.quote_identifier(col.column_name) +
      " >= " +
      self.dialect.placeholder(params.length())
    }
    MatchExp::Lt(field, val) => {
      let col = require_column(mapping, field)
      params.push(val)
      self.dialect.quote_identifier(col.column_name) +
      " < " +
      self.dialect.placeholder(params.length())
    }
    MatchExp::Lte(field, val) => {
      let col = require_column(mapping, field)
      params.push(val)
      self.dialect.quote_identifier(col.column_name) +
      " <= " +
      self.dialect.placeholder(params.length())
    }
    MatchExp::IsNull(field) => {
      let col = require_column(mapping, field)
      self.dialect.quote_identifier(col.column_name) + " IS NULL"
    }
    MatchExp::IsNotNull(field) => {
      let col = require_column(mapping, field)
      self.dialect.quote_identifier(col.column_name) + " IS NOT NULL"
    }
    MatchExp::And(left, right) => {
      let l = self.compile_match_exp(mapping, left, params)
      let r = self.compile_match_exp(mapping, right, params)
      "(" + l + " AND " + r + ")"
    }
    MatchExp::Or(left, right) => {
      let l = self.compile_match_exp(mapping, left, params)
      let r = self.compile_match_exp(mapping, right, params)
      "(" + l + " OR " + r + ")"
    }
    MatchExp::Not(inner) => {
      let s = self.compile_match_exp(mapping, inner, params)
      "(NOT (" + s + "))"
    }
  }
}

///|
fn row_to_record(row : @driver.SqlRow) -> Record {
  let fields : Map[String, @driver.SqlValue] = Map([])
  for i = 0; i < row.columns.length(); i = i + 1 {
    if i < row.values.length() {
      fields.set(row.columns[i], row.values[i])
    }
  }
  Record::new(fields~)
}

///|
fn ERStorage::build_select_sql(
  self : ERStorage,
  mapping : EntityMapping,
  match_exp : MatchExp,
  query : AttributeQuery,
) -> (String, Array[@driver.SqlValue]) raise StorageError {
  let selected_cols : Array[String] = []
  match query {
    AttributeQuery::All =>
      for col in mapping.columns {
        selected_cols.push(self.dialect.quote_identifier(col.column_name))
      }
    AttributeQuery::Fields(fields) => {
      if fields.length() == 0 {
        raise StorageError::InvalidQuery(
          "AttributeQuery::Fields must not be empty",
        )
      }
      for f in fields {
        let col = require_column(mapping, f)
        selected_cols.push(self.dialect.quote_identifier(col.column_name))
      }
    }
  }
  let params : Array[@driver.SqlValue] = []
  let where_sql = self.compile_match_exp(mapping, match_exp, params)
  let sql = "SELECT " +
    selected_cols.join(", ") +
    " FROM " +
    self.dialect.quote_identifier(mapping.table_name) +
    " WHERE " +
    where_sql +
    " ORDER BY " +
    self.dialect.quote_identifier("id") +
    " ASC"
  (sql, params)
}

///|
/// Inserts a new entity record inside an active transaction and appends a `Create` mutation event.
pub async fn ERStorage::create_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  entity_name : String,
  data : Map[String, @driver.SqlValue],
  events : Array[RecordMutationEvent],
) -> Record raise StorageError {
  let mapping = self.require_entity(entity_name)
  let insert_cols : Array[String] = []
  let placeholders : Array[String] = []
  let params : Array[@driver.SqlValue] = []
  let stored_fields : Map[String, @driver.SqlValue] = Map([])
  let changed_keys : Array[String] = []

  // Validate all supplied property names first
  let supplied_keys : Array[String] = []
  data.each(fn(k, _v) { supplied_keys.push(k) })
  for k in supplied_keys {
    let _ = require_column(mapping, k)
  }

  let record_id = match data.get("id") {
    Some(@driver.SqlValue::Text(s)) => s
    Some(@driver.SqlValue::Int(i)) => i.to_string()
    Some(_) =>
      raise StorageError::InvalidRecord(
        "record id must be Text or Int for entity " + entity_name,
      )
    None => self.allocate_id()
  }

  for col in mapping.columns {
    let value = if col.property_name == "id" {
      @driver.SqlValue::Text(record_id)
    } else {
      match data.get(col.property_name) {
        Some(v) => v
        None => @driver.SqlValue::Null
      }
    }
    insert_cols.push(self.dialect.quote_identifier(col.column_name))
    params.push(value)
    placeholders.push(self.dialect.placeholder(params.length()))
    stored_fields.set(col.property_name, value)
    if col.property_name == "id" || data.contains(col.property_name) {
      changed_keys.push(col.property_name)
    }
  }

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
    err => raise StorageError::Driver(err)
  }
  let created = Record::new(fields=stored_fields)
  events.push(
    RecordMutationEvent::new(
      kind=@core.MutationEventKind::Create,
      record_name=entity_name,
      record_id~,
      record=Some(created.clone()),
      old_record=None,
      changed_keys~,
    ),
  )
  created
}

///|
/// Queries records matching `match_exp` inside an active transaction.
pub async fn ERStorage::find_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  entity_name : String,
  match_exp~ : MatchExp = MatchExp::All,
  query~ : AttributeQuery = AttributeQuery::All,
) -> Array[Record] raise StorageError {
  let mapping = self.require_entity(entity_name)
  let (sql, params) = self.build_select_sql(mapping, match_exp, query)
  let rows = tx.query(sql, params) catch {
    err => raise StorageError::Driver(err)
  }
  let out : Array[Record] = []
  for row in rows {
    out.push(row_to_record(row))
  }
  out
}

///|
/// Queries at most one record matching `match_exp` inside an active transaction.
pub async fn ERStorage::find_one_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  entity_name : String,
  match_exp : MatchExp,
  query~ : AttributeQuery = AttributeQuery::All,
) -> Record? raise StorageError {
  let rows = self.find_in_tx(tx, entity_name, match_exp~, query~)
  if rows.length() == 0 {
    None
  } else {
    Some(rows[0])
  }
}

///|
/// Updates matching records inside an active transaction and appends `Update` mutation events.
pub async fn ERStorage::update_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  entity_name : String,
  match_exp : MatchExp,
  patch : Map[String, @driver.SqlValue],
  events : Array[RecordMutationEvent],
) -> Array[Record] raise StorageError {
  let mapping = self.require_entity(entity_name)
  let patch_keys : Array[String] = []
  patch.each(fn(k, _v) { patch_keys.push(k) })
  if patch_keys.length() == 0 {
    return []
  }
  for k in patch_keys {
    if k == "id" {
      raise StorageError::InvalidRecord(
        "cannot mutate primary key 'id' on entity " + entity_name,
      )
    }
    let _ = require_column(mapping, k)
  }
  let existing = self.find_in_tx(tx, entity_name, match_exp~)
  let updated_records : Array[Record] = []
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
    let new_rec = old_rec.clone()
    let changed_keys : Array[String] = []
    for k in patch_keys {
      let col = require_column(mapping, k)
      let new_val = match patch.get(k) {
        Some(v) => v
        None => @driver.SqlValue::Null
      }
      params.push(new_val)
      set_clauses.push(
        self.dialect.quote_identifier(col.column_name) +
        " = " +
        self.dialect.placeholder(params.length()),
      )
      if old_rec.get(k) != Some(new_val) {
        changed_keys.push(k)
      }
      new_rec.fields.set(k, new_val)
    }
    params.push(@driver.SqlValue::Text(rec_id))
    let sql = "UPDATE " +
      self.dialect.quote_identifier(mapping.table_name) +
      " SET " +
      set_clauses.join(", ") +
      " WHERE " +
      self.dialect.quote_identifier("id") +
      " = " +
      self.dialect.placeholder(params.length())
    try {
      let _ = tx.execute(sql, params)
    } catch {
      err => raise StorageError::Driver(err)
    }
    events.push(
      RecordMutationEvent::new(
        kind=@core.MutationEventKind::Update,
        record_name=entity_name,
        record_id=rec_id,
        record=Some(new_rec.clone()),
        old_record=Some(old_rec.clone()),
        changed_keys~,
      ),
    )
    updated_records.push(new_rec)
  }
  updated_records
}

///|
/// Deletes matching records inside an active transaction and appends `Delete` mutation events.
pub async fn ERStorage::delete_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  entity_name : String,
  match_exp : MatchExp,
  events : Array[RecordMutationEvent],
) -> Array[Record] raise StorageError {
  let mapping = self.require_entity(entity_name)
  let existing = self.find_in_tx(tx, entity_name, match_exp~)
  for old_rec in existing {
    let rec_id = match old_rec.id() {
      Some(id) => id
      None =>
        raise StorageError::InvalidRecord(
          "stored record missing id in entity " + entity_name,
        )
    }
    let sql = "DELETE FROM " +
      self.dialect.quote_identifier(mapping.table_name) +
      " WHERE " +
      self.dialect.quote_identifier("id") +
      " = " +
      self.dialect.placeholder(1)
    try {
      let _ = tx.execute(sql, [@driver.SqlValue::Text(rec_id)])
    } catch {
      err => raise StorageError::Driver(err)
    }
    events.push(
      RecordMutationEvent::new(
        kind=@core.MutationEventKind::Delete,
        record_name=entity_name,
        record_id=rec_id,
        record=None,
        old_record=Some(old_rec.clone()),
        changed_keys=[],
      ),
    )
  }
  existing
}

///|
/// Queries records outside an explicit transaction directly on `driver`.
pub async fn ERStorage::find(
  self : ERStorage,
  driver : &@driver.DatabaseDriver,
  entity_name : String,
  match_exp~ : MatchExp = MatchExp::All,
  query~ : AttributeQuery = AttributeQuery::All,
) -> Array[Record] raise StorageError {
  let mapping = self.require_entity(entity_name)
  let (sql, params) = self.build_select_sql(mapping, match_exp, query)
  let rows = driver.query(sql, params) catch {
    err => raise StorageError::Driver(err)
  }
  let out : Array[Record] = []
  for row in rows {
    out.push(row_to_record(row))
  }
  out
}

///|
/// Queries at most one record outside an explicit transaction directly on `driver`.
pub async fn ERStorage::find_one(
  self : ERStorage,
  driver : &@driver.DatabaseDriver,
  entity_name : String,
  match_exp : MatchExp,
  query~ : AttributeQuery = AttributeQuery::All,
) -> Record? raise StorageError {
  let rows = self.find(driver, entity_name, match_exp~, query~)
  if rows.length() == 0 {
    None
  } else {
    Some(rows[0])
  }
}
