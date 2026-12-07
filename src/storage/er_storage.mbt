///|
/// PostgreSQL sequence name used for concurrent-safe automatic record ID allocation (`rec_<n>`).
pub let postgres_id_sequence_name : String = "_axiom_id_seq"

///|
/// Entity-Relation SQL storage engine over an async `&DatabaseDriver`.
pub struct ERStorage {
  schema : @core.Schema
  table_map : EntityToTableMap
  dialect : @driver.Dialect
  schema_dialect : SchemaDialect
  priv mut next_id : Int64
  priv mut id_synced : Bool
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
    schema_dialect: SchemaDialect::from_dialect(dialect),
    next_id: 1L,
    id_synced: false,
  }
}

///|
fn parse_auto_id_num(id : String) -> Int64? {
  if !id.has_prefix("rec_") {
    return None
  }
  let rest = id[4:].to_owned()
  if rest.length() == 0 {
    return None
  }
  let chars = rest.to_array()
  let mut acc = 0L
  for c in chars {
    if c < '0' || c > '9' {
      return None
    }
    acc = acc * 10L + (c.to_int() - '0'.to_int()).to_int64()
  }
  Some(acc)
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
async fn ERStorage::allocate_id_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
) -> String raise StorageError {
  match self.dialect {
    @driver.Dialect::Postgres => {
      let qseq = self.dialect.quote_identifier(postgres_id_sequence_name)
      let sql = "SELECT nextval('" + qseq + "') AS \"id\""
      let rows = tx.query(sql, []) catch {
        err => raise StorageError::Driver(err)
      }
      if rows.length() == 0 {
        raise StorageError::InvalidRecord(
          "PostgreSQL sequence '" +
          postgres_id_sequence_name +
          "' returned no rows",
        )
      }
      match rows[0].get_at(0) {
        Some(@driver.SqlValue::Int(n)) => "rec_" + n.to_string()
        Some(@driver.SqlValue::Text(s)) => "rec_" + s
        _ =>
          raise StorageError::InvalidRecord(
            "PostgreSQL sequence '" +
            postgres_id_sequence_name +
            "' returned non-integer value",
          )
      }
    }
    @driver.Dialect::Sqlite => {
      if !self.id_synced {
        self.sync_next_id_with_query(async fn(sql, params) {
          tx.query(sql, params)
        })
      }
      let id = self.next_id
      self.next_id = id + 1L
      "rec_" + id.to_string()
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
      if self.dialect == @driver.Dialect::Postgres && n >= 1L {
        self.advance_pg_sequence_if_needed(
          async fn(sql, params) { tx.query(sql, params) },
          n,
        )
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
    StorageError::Driver(d) => StorageError::Driver(d)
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
  let mapping = self.require_entity(entity_name)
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
) -> Unit raise StorageError {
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
    for idx_ddl in self.compile_entity_indexes_sql(m) {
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
        for ddl in self.compile_join_table_sql(r) {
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
    @driver.Dialect::Sqlite =>
      self.sync_next_id_with_query(async fn(sql, params) {
        driver.query(sql, params)
      })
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

  // Validate all supplied property names up front
  let supplied_keys : Array[String] = []
  data.each(fn(k, _v) { supplied_keys.push(k) })
  for k in supplied_keys {
    let _ = require_column(mapping, k)
  }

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
    let (value, was_populated) = if col.property_name == "id" {
      (@driver.SqlValue::Text(record_id), true)
    } else {
      match data.get(col.property_name) {
        Some(v) => (normalize_value_for_column(col, v), true)
        None =>
          match col.default_value {
            Some(dv) => (normalize_value_for_column(col, dv), true)
            None => (@driver.SqlValue::Null, false)
          }
      }
    }
    insert_cols.push(self.dialect.quote_identifier(col.column_name))
    params.push(value)
    placeholders.push(self.dialect.placeholder(params.length()))
    stored_fields.set(col.property_name, value)
    if was_populated {
      changed_keys.push(col.property_name)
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
            entity_name,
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
      } else {
        // Set-semantic observe hit existing row: re-select in same transaction, no Create event
        let mut match_exp = MatchExp::All
        for i = 0; i < ident.properties.length(); i = i + 1 {
          let pname = ident.properties[i]
          let val = stored_fields.get(pname).unwrap_or(@driver.SqlValue::Null)
          let atom = MatchExp::Eq(pname, val)
          match_exp = if i == 0 { atom } else { MatchExp::And(match_exp, atom) }
        }
        match self.find_one_in_tx(tx, entity_name, match_exp) {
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
            entity_name,
            mapping.managed_constraints,
            err,
            stored_fields,
          )
      }
      if has_explicit_id {
        self.observe_explicit_id_in_tx(tx, record_id)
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
  }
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
async fn ERStorage::hydrate_relation(
  self : ERStorage,
  run_query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow],
  parent_entity : String,
  parent_internals : Array[Map[String, @driver.SqlValue]],
  records : Array[Record],
  rq : RelationQuery,
) -> Unit raise StorageError {
  let endpoint = self.require_relation_endpoint(parent_entity, rq.property)
  let rel_mapping = self.require_relation(endpoint.relation_name)
  let target_mapping = self.require_entity(endpoint.target_entity)
  let target_visible_props = expand_field_list(
    target_mapping,
    rq.fields,
    "RelationQuery.fields(" + rq.property + ")",
  )

  if parent_internals.length() == 0 {
    return
  }

  match rel_mapping.layout {
    RelationLayout::InlineForeignKey(fk_property~, ..) =>
      if is_fk_on_outer(rel_mapping, endpoint.direction) {
        // Parent holds the inline FK column pointing to target.id
        let distinct_fk_ids : Array[String] = []
        for pf in parent_internals {
          match pf.get(fk_property) {
            Some(@driver.SqlValue::Text(fk_id)) =>
              append_unique_str(distinct_fk_ids, fk_id)
            _ => ()
          }
        }
        if distinct_fk_ids.length() == 0 {
          for rec in records {
            rec.relations.set(rq.property, HydratedRelation::One(None))
          }
          return
        }
        let target_select_props : Array[String] = []
        for p in target_visible_props {
          target_select_props.push(p)
        }
        append_unique_str(target_select_props, "id")
        let id_vals = distinct_fk_ids.map(fn(s) { @driver.SqlValue::Text(s) })
        let combined_match = MatchExp::And(
          MatchExp::In("id", id_vals),
          rq.match_exp,
        )
        let (sql, params) = self.build_select_sql_for_props(
          target_mapping, target_select_props, combined_match,
        )
        let rows = run_query(sql, params) catch {
          err => raise lift_driver_or_storage_error(err)
        }
        let by_id : Map[String, RelatedRecord] = Map([])
        for row in rows {
          let decoded = decode_row_to_fields(
            target_mapping.column_by_property,
            row,
          )
          match decoded.get("id") {
            Some(@driver.SqlValue::Text(tid)) => {
              let vis = extract_visible_fields(decoded, target_visible_props)
              by_id.set(tid, RelatedRecord::new(fields=vis))
            }
            _ => ()
          }
        }
        for i = 0; i < records.length(); i = i + 1 {
          let hydrated = match parent_internals[i].get(fk_property) {
            Some(@driver.SqlValue::Text(fk_id)) =>
              match by_id.get(fk_id) {
                Some(tr) => HydratedRelation::One(Some(tr.clone()))
                None => HydratedRelation::One(None)
              }
            _ => HydratedRelation::One(None)
          }
          records[i].relations.set(rq.property, hydrated)
        }
      } else {
        // Target holds the inline FK column pointing to parent.id
        let parent_ids : Array[String] = []
        for pf in parent_internals {
          match pf.get("id") {
            Some(@driver.SqlValue::Text(pid)) =>
              append_unique_str(parent_ids, pid)
            _ => ()
          }
        }
        let target_select_props : Array[String] = []
        for p in target_visible_props {
          target_select_props.push(p)
        }
        append_unique_str(target_select_props, "id")
        append_unique_str(target_select_props, fk_property)
        let id_vals = parent_ids.map(fn(s) { @driver.SqlValue::Text(s) })
        let combined_match = MatchExp::And(
          MatchExp::In(fk_property, id_vals),
          rq.match_exp,
        )
        let (sql, params) = self.build_select_sql_for_props(
          target_mapping, target_select_props, combined_match,
        )
        let rows = run_query(sql, params) catch {
          err => raise lift_driver_or_storage_error(err)
        }
        let grouped : Map[String, Array[RelatedRecord]] = Map([])
        for row in rows {
          let decoded = decode_row_to_fields(
            target_mapping.column_by_property,
            row,
          )
          match decoded.get(fk_property) {
            Some(@driver.SqlValue::Text(pid)) => {
              let vis = extract_visible_fields(decoded, target_visible_props)
              let bucket = match grouped.get(pid) {
                Some(arr) => arr
                None => {
                  let arr : Array[RelatedRecord] = []
                  grouped.set(pid, arr)
                  arr
                }
              }
              bucket.push(RelatedRecord::new(fields=vis))
            }
            _ => ()
          }
        }
        for i = 0; i < records.length(); i = i + 1 {
          let list = match parent_internals[i].get("id") {
            Some(@driver.SqlValue::Text(pid)) =>
              match grouped.get(pid) {
                Some(arr) => arr.map(fn(r) { r.clone() })
                None => []
              }
            _ => []
          }
          let hydrated = if endpoint.is_to_many {
            HydratedRelation::Many(list)
          } else if list.length() > 0 {
            HydratedRelation::One(Some(list[0]))
          } else {
            HydratedRelation::One(None)
          }
          records[i].relations.set(rq.property, hydrated)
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
      let target_select_props : Array[String] = []
      for p in target_visible_props {
        target_select_props.push(p)
      }
      append_unique_str(target_select_props, "id")
      let target_alias = "t0"
      let join_alias = "j0"
      let parent_key_col = "__axiom_parent_id"
      let is_sym_self = rel_mapping.is_symmetric &&
        rel_mapping.source_entity == rel_mapping.target_entity

      let grouped : Map[String, Array[(String, RelatedRecord)]] = Map([])
      let seen_per_parent : Map[String, Map[String, Bool]] = Map([])

      let query_direction = async fn(
        outer_join_col : String,
        target_join_col : String,
      ) -> Unit raise StorageError {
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
        for pid in parent_ids {
          params.push(@driver.SqlValue::Text(pid))
          in_placeholders.push(self.dialect.placeholder(params.length()))
        }
        let (inner_sql, _) = self.compile_match_exp_with_alias(
          target_mapping,
          rq.match_exp,
          target_alias,
          params,
          1,
        )
        let sql = "SELECT " +
          cols.join(", ") +
          " FROM " +
          self.dialect.quote_identifier(table_name) +
          " AS " +
          self.dialect.quote_identifier(join_alias) +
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
          ") AND (" +
          inner_sql +
          ") ORDER BY " +
          self.qualified_col(target_alias, "id") +
          " ASC"
        let rows = run_query(sql, params) catch {
          err => raise lift_driver_or_storage_error(err)
        }
        for row in rows {
          let decoded = decode_row_to_fields(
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
                    let arr : Array[(String, RelatedRecord)] = []
                    grouped.set(pid, arr)
                    arr
                  }
                }
                bucket.push((tid, RelatedRecord::new(fields=vis)))
              }
            }
            _ => ()
          }
        }
      }

      if is_sym_self {
        query_direction(source_column, target_column)
        query_direction(target_column, source_column)
        grouped.each(fn(_pid, arr) {
          arr.sort_by(fn(a, b) { a.0.compare(b.0) })
        })
      } else {
        let (outer_col, target_col) = match endpoint.direction {
          RelationDirection::SourceToTarget => (source_column, target_column)
          RelationDirection::TargetToSource => (target_column, source_column)
        }
        query_direction(outer_col, target_col)
      }

      for i = 0; i < records.length(); i = i + 1 {
        let list = match parent_internals[i].get("id") {
          Some(@driver.SqlValue::Text(pid)) =>
            match grouped.get(pid) {
              Some(arr) => arr.map(fn(pair) { pair.1.clone() })
              None => []
            }
          _ => []
        }
        records[i].relations.set(rq.property, HydratedRelation::Many(list))
      }
    }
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
  for_update~ : Bool = false,
) -> Array[Record] raise StorageError {
  let mapping = self.require_entity(entity_name)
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

  // Up-front validation of every requested relation query (fails fast even on 0 parent rows)
  let internal_select_props : Array[String] = []
  for p in visible_props {
    internal_select_props.push(p)
  }
  if rel_queries.length() > 0 {
    append_unique_str(internal_select_props, "id")
    for rq in rel_queries {
      let endpoint = self.require_relation_endpoint(entity_name, rq.property)
      let rel_mapping = self.require_relation(endpoint.relation_name)
      let target_mapping = self.require_entity(endpoint.target_entity)
      let _ = expand_field_list(
        target_mapping,
        rq.fields,
        "RelationQuery.fields(" + rq.property + ")",
      )
      // Validate inner match_exp against target_mapping
      let dummy_params : Array[@driver.SqlValue] = []
      let _ = self.compile_match_exp_with_alias(
        target_mapping,
        rq.match_exp,
        "t0",
        dummy_params,
        1,
      )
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
    match_exp,
    limit~,
    for_update~,
  )
  let rows = run_query(sql, params) catch {
    err => raise lift_driver_or_storage_error(err)
  }
  let parent_internals : Array[Map[String, @driver.SqlValue]] = []
  let out : Array[Record] = []
  for row in rows {
    let decoded = decode_row_to_fields(mapping.column_by_property, row)
    parent_internals.push(decoded)
    let visible = extract_visible_fields(decoded, visible_props)
    out.push(Record::new(fields=visible))
  }
  for rq in rel_queries {
    self.hydrate_relation(run_query, entity_name, parent_internals, out, rq)
  }
  out
}

///|
/// Queries records matching `match_exp` inside an active transaction,
/// supporting `All`, `Fields`, and `Tree` one-level relation hydration,
/// plus optional PostgreSQL `FOR UPDATE` row locking.
pub async fn ERStorage::find_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  entity_name : String,
  match_exp~ : MatchExp = MatchExp::All,
  query~ : AttributeQuery = AttributeQuery::All,
  limit~ : Int32? = None,
  for_update~ : Bool = false,
) -> Array[Record] raise StorageError {
  self.find_with_query_fn(
    async fn(sql, params) { tx.query(sql, params) },
    entity_name,
    match_exp,
    query,
    limit~,
    for_update~,
  )
}

///|
/// Queries at most one record matching `match_exp` inside an active transaction,
/// with optional PostgreSQL `FOR UPDATE` row locking.
pub async fn ERStorage::find_one_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  entity_name : String,
  match_exp : MatchExp,
  query~ : AttributeQuery = AttributeQuery::All,
  for_update~ : Bool = false,
) -> Record? raise StorageError {
  let rows = self.find_in_tx(tx, entity_name, match_exp~, query~, for_update~)
  if rows.length() == 0 {
    None
  } else {
    Some(rows[0])
  }
}

///|
/// Updates matching records inside an active transaction and appends `Update` mutation events
/// with normalized before/after snapshots and exact `changed_keys`.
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
    for col in mapping.columns {
      let k = col.property_name
      match patch.get(k) {
        Some(raw_val) => {
          let new_val = normalize_value_for_column(col, raw_val)
          params.push(new_val)
          set_clauses.push(
            self.dialect.quote_identifier(col.column_name) +
            " = " +
            self.dialect.placeholder(params.length()),
          )
          let old_val = match old_rec.get(k) {
            Some(ov) => normalize_value_for_column(col, ov)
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
          new_rec.fields.set(k, new_val)
        }
        None => ()
      }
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
      err =>
        raise classify_managed_write_error(
          self.dialect,
          entity_name,
          mapping.managed_constraints,
          err,
          new_rec.fields,
        )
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
async fn ERStorage::cleanup_relations_for_deleted_record(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  entity_name : String,
  rec_id : String,
  events : Array[RecordMutationEvent],
) -> Unit raise StorageError {
  let rels : Array[RelationMapping] = []
  self.table_map.relations.each(fn(_k, r) { rels.push(r) })
  for rel in rels {
    match rel.layout {
      RelationLayout::JoinTable(table_name~, source_column~, target_column~) => {
        let touches_src = rel.source_entity == entity_name
        let touches_tgt = rel.target_entity == entity_name
        if !touches_src && !touches_tgt {
          continue
        }
        let select_cols = rel.columns.map(fn(c) {
          self.dialect.quote_identifier(c.column_name) +
          " AS " +
          self.dialect.quote_identifier(c.property_name)
        })
        let params : Array[@driver.SqlValue] = []
        let conds : Array[String] = []
        if touches_src {
          params.push(@driver.SqlValue::Text(rec_id))
          conds.push(
            self.dialect.quote_identifier(source_column) +
            " = " +
            self.dialect.placeholder(params.length()),
          )
        }
        if touches_tgt {
          params.push(@driver.SqlValue::Text(rec_id))
          conds.push(
            self.dialect.quote_identifier(target_column) +
            " = " +
            self.dialect.placeholder(params.length()),
          )
        }
        let sel_sql = "SELECT " +
          select_cols.join(", ") +
          " FROM " +
          self.dialect.quote_identifier(table_name) +
          " WHERE " +
          conds.join(" OR ") +
          " ORDER BY " +
          self.dialect.quote_identifier("id") +
          " ASC"
        let rows = tx.query(sel_sql, params) catch {
          err => raise StorageError::Driver(err)
        }
        for row in rows {
          let decoded = decode_row_to_fields(rel.column_by_property, row)
          let link_rec = Record::new(fields=decoded)
          let link_id = match link_rec.id() {
            Some(id) => id
            None => ""
          }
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
          events.push(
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
        target_entity~,
        ..
      ) =>
        if target_entity == entity_name {
          let patch : Map[String, @driver.SqlValue] = Map([])
          patch.set(fk_property, @driver.SqlValue::Null)
          let _ = self.update_in_tx(
            tx,
            host_entity,
            MatchExp::Eq(fk_property, @driver.SqlValue::Text(rec_id)),
            patch,
            events,
          )
        }
    }
  }
}

///|
/// Deletes matching records inside an active transaction, consistently cleaning up
/// join-table links and referencing inline foreign keys, and appends `Delete` (and unlink) events.
pub async fn ERStorage::delete_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  entity_name : String,
  match_exp : MatchExp,
  events : Array[RecordMutationEvent],
) -> Array[Record] raise StorageError {
  let mapping = self.require_entity(entity_name)
  let existing = self.find_in_tx(tx, entity_name, match_exp~)
  let deleted_snapshots : Array[Record] = []
  for initial_rec in existing {
    let rec_id = match initial_rec.id() {
      Some(id) => id
      None =>
        raise StorageError::InvalidRecord(
          "stored record missing id in entity " + entity_name,
        )
    }
    self.cleanup_relations_for_deleted_record(tx, entity_name, rec_id, events)
    let snapshot_rec = match
      self.find_one_in_tx(
        tx,
        entity_name,
        MatchExp::Eq("id", @driver.SqlValue::Text(rec_id)),
      ) {
      Some(fresh) => fresh
      None => continue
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
        old_record=Some(snapshot_rec.clone()),
        changed_keys=[],
      ),
    )
    deleted_snapshots.push(snapshot_rec)
  }
  deleted_snapshots
}

///|
/// Creates a link in `relation_name` between `source_id` and `target_id` inside an active transaction.
/// For `ManyToMany` join tables, inserts the join row and emits a `Create` event with `record_name = relation_name`.
/// For `InlineForeignKey` relations, updates the host entity's FK column and emits an `Update` event.
pub async fn ERStorage::create_relation_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  relation_name : String,
  source_id : String,
  target_id : String,
  events : Array[RecordMutationEvent],
  properties~ : Map[String, @driver.SqlValue] = Map([]),
) -> Record raise StorageError {
  let rel = self.require_relation(relation_name)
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
      let updated = self.update_in_tx(
        tx,
        host_entity,
        MatchExp::Eq("id", @driver.SqlValue::Text(host_id)),
        patch,
        events,
      )
      if updated.length() == 0 {
        raise StorageError::RecordNotFound(entity=host_entity, id=host_id)
      }
      updated[0]
    }
    RelationLayout::JoinTable(table_name~, ..) => {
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
        if !rel.column_by_property.contains(k) {
          raise StorageError::UnknownProperty(entity=relation_name, property=k)
        }
      }
      let link_id = self.allocate_id_in_tx(tx)
      let insert_cols : Array[String] = []
      let placeholders : Array[String] = []
      let params : Array[@driver.SqlValue] = []
      let stored_fields : Map[String, @driver.SqlValue] = Map([])
      let changed_keys : Array[String] = []
      for col in rel.columns {
        let (value, was_populated) = if col.property_name == "id" {
          (@driver.SqlValue::Text(link_id), true)
        } else if col.property_name == "source_id" {
          (@driver.SqlValue::Text(source_id), true)
        } else if col.property_name == "target_id" {
          (@driver.SqlValue::Text(target_id), true)
        } else {
          match properties.get(col.property_name) {
            Some(v) => (normalize_value_for_column(col, v), true)
            None =>
              match col.default_value {
                Some(dv) => (normalize_value_for_column(col, dv), true)
                None => (@driver.SqlValue::Null, false)
              }
          }
        }
        insert_cols.push(self.dialect.quote_identifier(col.column_name))
        params.push(value)
        placeholders.push(self.dialect.placeholder(params.length()))
        stored_fields.set(col.property_name, value)
        if was_populated {
          changed_keys.push(col.property_name)
        }
      }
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
            relation_name,
            rel.managed_constraints,
            err,
            stored_fields,
          )
      }
      let link_rec = Record::new(fields=stored_fields)
      events.push(
        RecordMutationEvent::new(
          kind=@core.MutationEventKind::Create,
          record_name=relation_name,
          record_id=link_id,
          record=Some(link_rec.clone()),
          old_record=None,
          changed_keys~,
        ),
      )
      link_rec
    }
  }
}

///|
/// Removes a link in `relation_name` between `source_id` and `target_id` inside an active transaction.
/// For `ManyToMany` join tables, deletes the matching link row(s) and emits `Delete` events.
/// For `InlineForeignKey` relations, sets the host FK column to `NULL` if currently linked and emits an `Update` event.
pub async fn ERStorage::delete_relation_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  relation_name : String,
  source_id : String,
  target_id : String,
  events : Array[RecordMutationEvent],
) -> Array[Record] raise StorageError {
  let rel = self.require_relation(relation_name)
  match rel.layout {
    RelationLayout::InlineForeignKey(host_entity~, fk_property~, ..) => {
      let (host_id, ref_id) = match rel.cardinality {
        @core.Cardinality::OneToMany => (target_id, source_id)
        _ => (source_id, target_id)
      }
      let patch : Map[String, @driver.SqlValue] = Map([])
      patch.set(fk_property, @driver.SqlValue::Null)
      self.update_in_tx(
        tx,
        host_entity,
        MatchExp::And(
          MatchExp::Eq("id", @driver.SqlValue::Text(host_id)),
          MatchExp::Eq(fk_property, @driver.SqlValue::Text(ref_id)),
        ),
        patch,
        events,
      )
    }
    RelationLayout::JoinTable(table_name~, source_column~, target_column~) => {
      let select_cols = rel.columns.map(fn(c) {
        self.dialect.quote_identifier(c.column_name) +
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
        "(" +
        self.dialect.quote_identifier(source_column) +
        " = " +
        p1 +
        " AND " +
        self.dialect.quote_identifier(target_column) +
        " = " +
        p2 +
        ") OR (" +
        self.dialect.quote_identifier(source_column) +
        " = " +
        p3 +
        " AND " +
        self.dialect.quote_identifier(target_column) +
        " = " +
        p4 +
        ")"
      } else {
        params.push(@driver.SqlValue::Text(source_id))
        let p1 = self.dialect.placeholder(params.length())
        params.push(@driver.SqlValue::Text(target_id))
        let p2 = self.dialect.placeholder(params.length())
        self.dialect.quote_identifier(source_column) +
        " = " +
        p1 +
        " AND " +
        self.dialect.quote_identifier(target_column) +
        " = " +
        p2
      }
      let sel_sql = "SELECT " +
        select_cols.join(", ") +
        " FROM " +
        self.dialect.quote_identifier(table_name) +
        " WHERE " +
        where_sql +
        " ORDER BY " +
        self.dialect.quote_identifier("id") +
        " ASC"
      let rows = tx.query(sel_sql, params) catch {
        err => raise StorageError::Driver(err)
      }
      let deleted : Array[Record] = []
      for row in rows {
        let decoded = decode_row_to_fields(rel.column_by_property, row)
        let old_link = Record::new(fields=decoded)
        let link_id = match old_link.id() {
          Some(id) => id
          None => ""
        }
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
        events.push(
          RecordMutationEvent::new(
            kind=@core.MutationEventKind::Delete,
            record_name=relation_name,
            record_id=link_id,
            record=None,
            old_record=Some(old_link.clone()),
            changed_keys=[],
          ),
        )
        deleted.push(old_link)
      }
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
  let rel = self.require_relation(relation_name)
  match rel.layout {
    RelationLayout::JoinTable(table_name~, source_column~, target_column~) => {
      let select_cols = rel.columns.map(fn(c) {
        self.dialect.quote_identifier(c.column_name) +
        " AS " +
        self.dialect.quote_identifier(c.property_name)
      })
      let params : Array[@driver.SqlValue] = []
      let conds : Array[String] = []
      match source_id {
        Some(sid) => {
          params.push(@driver.SqlValue::Text(sid))
          conds.push(
            self.dialect.quote_identifier(source_column) +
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
            self.dialect.quote_identifier(target_column) +
            " = " +
            self.dialect.placeholder(params.length()),
          )
        }
        None => ()
      }
      let where_sql = if conds.length() == 0 {
        "1 = 1"
      } else {
        conds.join(" AND ")
      }
      let sql = "SELECT " +
        select_cols.join(", ") +
        " FROM " +
        self.dialect.quote_identifier(table_name) +
        " WHERE " +
        where_sql +
        " ORDER BY " +
        self.dialect.quote_identifier("id") +
        " ASC"
      let rows = run_query(sql, params) catch {
        err => raise lift_driver_or_storage_error(err)
      }
      let out : Array[Record] = []
      for row in rows {
        out.push(
          Record::new(fields=decode_row_to_fields(rel.column_by_property, row)),
        )
      }
      out
    }
    RelationLayout::InlineForeignKey(host_entity~, fk_property~, ..) => {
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
  )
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
  )
}

///|
/// Queries records outside an explicit transaction directly on `driver`.
pub async fn ERStorage::find(
  self : ERStorage,
  driver : &@driver.DatabaseDriver,
  entity_name : String,
  match_exp~ : MatchExp = MatchExp::All,
  query~ : AttributeQuery = AttributeQuery::All,
  limit~ : Int32? = None,
) -> Array[Record] raise StorageError {
  self.find_with_query_fn(
    async fn(sql, params) { driver.query(sql, params) },
    entity_name,
    match_exp,
    query,
    limit~,
  )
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

///|
/// Inserts a new entity record in an atomic transaction on `driver`.
/// Mutation events are appended to `events` only after the transaction commits.
pub async fn ERStorage::create(
  self : ERStorage,
  driver : &@driver.DatabaseDriver,
  entity_name : String,
  data : Map[String, @driver.SqlValue],
  events : Array[RecordMutationEvent],
) -> Record raise StorageError {
  let (rec, tx_events) = @driver.with_transaction(driver, async fn(tx) {
    let local_events : Array[RecordMutationEvent] = []
    let created = self.create_in_tx(tx, entity_name, data, local_events)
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
/// Updates matching entity records in an atomic transaction on `driver`.
/// Mutation events are appended to `events` only after the transaction commits.
pub async fn ERStorage::update(
  self : ERStorage,
  driver : &@driver.DatabaseDriver,
  entity_name : String,
  match_exp : MatchExp,
  patch : Map[String, @driver.SqlValue],
  events : Array[RecordMutationEvent],
) -> Array[Record] raise StorageError {
  let (recs, tx_events) = @driver.with_transaction(driver, async fn(tx) {
    let local_events : Array[RecordMutationEvent] = []
    let updated = self.update_in_tx(
      tx, entity_name, match_exp, patch, local_events,
    )
    (updated, local_events)
  }) catch {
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
  driver : &@driver.DatabaseDriver,
  entity_name : String,
  match_exp : MatchExp,
  events : Array[RecordMutationEvent],
) -> Array[Record] raise StorageError {
  let (recs, tx_events) = @driver.with_transaction(driver, async fn(tx) {
    let local_events : Array[RecordMutationEvent] = []
    let deleted = self.delete_in_tx(tx, entity_name, match_exp, local_events)
    (deleted, local_events)
  }) catch {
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
  driver : &@driver.DatabaseDriver,
  relation_name : String,
  source_id : String,
  target_id : String,
  events : Array[RecordMutationEvent],
  properties~ : Map[String, @driver.SqlValue] = Map([]),
) -> Record raise StorageError {
  let (rec, tx_events) = @driver.with_transaction(driver, async fn(tx) {
    let local_events : Array[RecordMutationEvent] = []
    let created = self.create_relation_in_tx(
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
  driver : &@driver.DatabaseDriver,
  relation_name : String,
  source_id : String,
  target_id : String,
  events : Array[RecordMutationEvent],
) -> Array[Record] raise StorageError {
  let (recs, tx_events) = @driver.with_transaction(driver, async fn(tx) {
    let local_events : Array[RecordMutationEvent] = []
    let deleted = self.delete_relation_in_tx(
      tx, relation_name, source_id, target_id, local_events,
    )
    (deleted, local_events)
  }) catch {
    err => raise lift_driver_or_storage_error(err)
  }
  for ev in tx_events {
    events.push(ev)
  }
  recs
}
