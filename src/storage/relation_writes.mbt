///|
fn relation_as_entity_mapping(rel : RelationMapping) -> EntityMapping? {
  match rel.layout {
    RelationLayout::JoinTable(table_name~, ..) =>
      Some({
        entity_name: rel.relation_name,
        table_name,
        columns: rel.columns,
        column_by_property: rel.column_by_property,
        relation_endpoints: Map([]),
        unique_indexes: [],
        fk_indexes: [],
        identity: None,
        managed_constraints: rel.managed_constraints,
        indexes: rel.indexes,
        has_discriminator: rel.has_discriminator,
        is_synthetic_base: rel.is_synthetic_base,
      })
    RelationLayout::InlineForeignKey(..) => None
  }
}

///|
fn validate_relation_property_map(
  logical_name : String,
  rel : RelationMapping,
  properties : Map[String, @driver.SqlValue],
  merged_input_opt~ : MergedInputMapping? = None,
  check_null_required~ : Bool = false,
) -> Unit raise StorageError {
  let keys : Array[String] = []
  properties.each(fn(k, _v) { keys.push(k) })
  for k in keys {
    if k == "id" || k == "source_id" || k == "target_id" {
      raise StorageError::InvalidRecord(
        "cannot override or mutate reserved relation column '" +
        k +
        "' on relation " +
        logical_name,
      )
    }
    if rel.has_discriminator && k == merged_type_column_name {
      raise StorageError::InvalidRecord(
        "cannot override or mutate discriminator column '" +
        merged_type_column_name +
        "' on relation '" +
        logical_name +
        "'",
      )
    }
    match merged_input_opt {
      Some(inp) => {
        if !inp.writable_properties.contains(k) {
          raise StorageError::UnknownProperty(entity=logical_name, property=k)
        }
        if check_null_required && inp.required_properties.contains(k) {
          match properties.get(k) {
            Some(@driver.SqlValue::Null) =>
              raise StorageError::InvalidRecord(
                "cannot set required property '" +
                k +
                "' to null on relation '" +
                logical_name +
                "'",
              )
            _ => ()
          }
        }
      }
      None => ()
    }
    if !rel.column_by_property.contains(k) {
      raise StorageError::UnknownProperty(entity=logical_name, property=k)
    }
  }
}

///|
async fn ERStorage::find_relation_by_id_with_query_fn(
  self : ERStorage,
  run_query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow],
  relation_name : String,
  link_id : String,
) -> Record? raise StorageError {
  let (rel, rel_view_opt) = self.resolve_relation_target(relation_name)
  match rel.layout {
    RelationLayout::InlineForeignKey(..) => None
    RelationLayout::JoinTable(table_name~, source_column~, target_column~) => {
      let join_alias = "j0"
      let select_cols = rel.columns.map(fn(c) {
        self.qualified_col(join_alias, c.column_name) +
        " AS " +
        self.dialect.quote_identifier(c.property_name)
      })
      let params : Array[@driver.SqlValue] = [@driver.SqlValue::Text(link_id)]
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
        self.qualified_col(join_alias, "id") +
        " = " +
        self.dialect.placeholder(1) +
        view_clause
      let rows = self.checked_run_query(run_query, sql, params)
      if rows.length() == 0 {
        None
      } else {
        Some(
          Record::new(
            fields=self.decode_row_to_fields(rel.column_by_property, rows[0]),
          ),
        )
      }
    }
  }
}

///|
/// Finds a single join-table relation link record by its `id` inside an active transaction.
pub async fn ERStorage::find_relation_by_id_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  relation_name : String,
  link_id : String,
) -> Record? raise StorageError {
  self.find_relation_by_id_with_query_fn(
    async fn(sql, params) { tx.query(sql, params) },
    relation_name,
    link_id,
  ) catch {
    err => raise sanitize_storage_error(err, [])
  }
}

///|
/// Finds the first join-table relation link matching all `(property, value)` equality pairs
/// inside an active transaction, optionally acquiring `FOR UPDATE` on PostgreSQL.
/// Supports base relations, `FilteredRelation` views, `MergedRelation` inputs, and
/// symmetric endpoint matching when `symmetric_endpoints=true`.
pub async fn ERStorage::find_first_relation_by_fields_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  relation_name : String,
  eq_fields : Array[(String, @driver.SqlValue)],
  lock_mode~ : RowLockMode? = None,
  symmetric_endpoints~ : Bool = false,
) -> Record? raise StorageError {
  self.find_first_relation_by_fields_in_tx_internal(
    tx, relation_name, eq_fields, lock_mode, symmetric_endpoints,
  ) catch {
    err => raise sanitize_storage_error(err, [])
  }
}

///|
async fn ERStorage::find_first_relation_by_fields_in_tx_internal(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  relation_name : String,
  eq_fields : Array[(String, @driver.SqlValue)],
  lock_mode : RowLockMode?,
  symmetric_endpoints : Bool,
) -> Record? raise StorageError {
  let merged_inp_opt = self.table_map.get_merged_relation_input(relation_name)
  let (rel, rel_view_opt) : (RelationMapping, ViewMapping?) = match
    merged_inp_opt {
    Some(inp) => (self.require_relation(inp.physical_base_name), None)
    None => self.resolve_relation_target(relation_name)
  }
  match rel.layout {
    RelationLayout::InlineForeignKey(..) => None
    RelationLayout::JoinTable(table_name~, source_column~, target_column~) => {
      let join_alias = "j0"
      let select_cols = rel.columns.map(fn(c) {
        self.qualified_col(join_alias, c.column_name) +
        " AS " +
        self.dialect.quote_identifier(c.property_name)
      })
      let params : Array[@driver.SqlValue] = []
      let where_parts : Array[String] = []
      let mut sym_src_val : @driver.SqlValue? = None
      let mut sym_tgt_val : @driver.SqlValue? = None
      if symmetric_endpoints &&
        rel.is_symmetric &&
        rel.source_entity == rel.target_entity {
        for pair in eq_fields {
          let (prop, raw_val) = pair
          if prop == "source_id" && !raw_val.is_null() {
            sym_src_val = Some(raw_val)
          } else if prop == "target_id" && !raw_val.is_null() {
            sym_tgt_val = Some(raw_val)
          }
        }
      }
      let use_symmetric_pair = sym_src_val is Some(_) && sym_tgt_val is Some(_)
      if use_symmetric_pair {
        match
          (
            rel.column_by_property.get("source_id"),
            rel.column_by_property.get("target_id"),
            sym_src_val,
            sym_tgt_val,
          ) {
          (Some(sc), Some(tc), Some(sv), Some(tv)) => {
            let enc_s = self.encode_match_value_for_column(sc, sv)
            let enc_t = self.encode_match_value_for_column(tc, tv)
            let qsc = self.qualified_col(join_alias, sc.column_name)
            let qtc = self.qualified_col(join_alias, tc.column_name)
            params.push(enc_s)
            let p1 = self.dialect.placeholder(params.length())
            params.push(enc_t)
            let p2 = self.dialect.placeholder(params.length())
            params.push(enc_t)
            let p3 = self.dialect.placeholder(params.length())
            params.push(enc_s)
            let p4 = self.dialect.placeholder(params.length())
            where_parts.push(
              "((" +
              qsc +
              " = " +
              p1 +
              " AND " +
              qtc +
              " = " +
              p2 +
              ") OR (" +
              qsc +
              " = " +
              p3 +
              " AND " +
              qtc +
              " = " +
              p4 +
              "))",
            )
          }
          _ => ()
        }
      }
      for pair in eq_fields {
        let (prop, raw_val) = pair
        if use_symmetric_pair && (prop == "source_id" || prop == "target_id") {
          continue
        }
        let col = match rel.column_by_property.get(prop) {
          Some(c) => c
          None =>
            raise StorageError::UnknownProperty(
              entity=relation_name,
              property=prop,
            )
        }
        let qcol = self.qualified_col(join_alias, col.column_name)
        if raw_val.is_null() {
          where_parts.push(qcol + " IS NULL")
        } else {
          let db_val = self.encode_match_value_for_column(col, raw_val)
          params.push(db_val)
          where_parts.push(
            qcol + " = " + self.dialect.placeholder(params.length()),
          )
        }
      }
      match merged_inp_opt {
        Some(inp) =>
          match rel.column_by_property.get("__merged_type__") {
            Some(dcol) => {
              params.push(@driver.SqlValue::Text(inp.discriminator_value))
              where_parts.push(
                self.qualified_col(join_alias, dcol.column_name) +
                " = " +
                self.dialect.placeholder(params.length()),
              )
            }
            None => ()
          }
        None => ()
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
            "(" + rv_sql + ")",
          )
        }
        None => ("", "")
      }
      if view_clause.length() > 0 {
        where_parts.push(view_clause)
      }
      let where_sql = if where_parts.length() > 0 {
        " WHERE " + where_parts.join(" AND ")
      } else {
        ""
      }
      let lock_sql = match (self.dialect, lock_mode) {
        (@driver.Dialect::Postgres, Some(RowLockMode::ForUpdate)) =>
          match rel_view_opt {
            Some(_) =>
              " FOR UPDATE OF " + self.dialect.quote_identifier(join_alias)
            None => " FOR UPDATE"
          }
        (@driver.Dialect::Postgres, Some(RowLockMode::ForShare)) =>
          match rel_view_opt {
            Some(_) =>
              " FOR SHARE OF " + self.dialect.quote_identifier(join_alias)
            None => " FOR SHARE"
          }
        _ => ""
      }
      let sql = "SELECT " +
        select_cols.join(", ") +
        " FROM " +
        self.dialect.quote_identifier(table_name) +
        " AS " +
        self.dialect.quote_identifier(join_alias) +
        join_clauses +
        where_sql +
        " ORDER BY " +
        self.qualified_col(join_alias, "id") +
        " ASC LIMIT 1" +
        lock_sql
      let rows = self.checked_query_tx(tx, sql, params)
      if rows.length() == 0 {
        None
      } else {
        Some(
          Record::new(
            fields=self.decode_row_to_fields(rel.column_by_property, rows[0]),
          ),
        )
      }
    }
  }
}

///|
/// Finds a single join-table relation link record by its `id` directly on `driver`.
pub async fn ERStorage::find_relation_by_id(
  self : ERStorage,
  driver : &@driver.DatabaseDriver,
  relation_name : String,
  link_id : String,
) -> Record? raise StorageError {
  self.find_relation_by_id_with_query_fn(
    async fn(sql, params) { driver.query(sql, params) },
    relation_name,
    link_id,
  ) catch {
    err => raise sanitize_storage_error(err, [])
  }
}

///|
/// Updates attached properties on relation links matching `match_exp` inside an active transaction,
/// emitting `Update` mutation events with before/after snapshots, exact `changed_keys`,
/// and stateless view membership diff events.
pub async fn ERStorage::update_relation_in_tx(
  self : ERStorage,
  _cap : @kernel.Cap,
  tx : &@driver.TransactionConn,
  relation_name : String,
  match_exp : MatchExp,
  patch : Map[String, @driver.SqlValue],
  events : Array[RecordMutationEvent],
) -> Array[Record] raise StorageError {
  self.noting_blobs(tx, events, async fn() raise StorageError {
    self.update_relation_in_tx_with_ledger(
      tx,
      relation_name,
      match_exp,
      patch,
      events,
      MembershipLedger::new(),
    )
  }) catch {
    err => raise self.sanitize_write_error(relation_name, patch, err)
  }
}

///|
async fn ERStorage::update_relation_in_tx_with_ledger(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  relation_name : String,
  match_exp : MatchExp,
  patch : Map[String, @driver.SqlValue],
  events : Array[RecordMutationEvent],
  ledger : MembershipLedger,
) -> Array[Record] raise StorageError {
  let (rel, rel_view_opt) = self.resolve_relation_target(relation_name)
  let base_rel_name = rel.relation_name
  let target_rel_input_opt = self.table_map.resolve_merged_relation_input(
    relation_name,
  )
  validate_relation_property_map(
    relation_name,
    rel,
    patch,
    merged_input_opt=target_rel_input_opt,
    check_null_required=true,
  )
  let rel_mapping = match relation_as_entity_mapping(rel) {
    Some(m) => m
    None =>
      if patch.length() == 0 {
        return []
      } else {
        raise StorageError::InvalidQuery(
          "relation '" +
          relation_name +
          "' has no updatable attached properties",
        )
      }
  }
  let rows = match (rel.layout, rel_view_opt) {
    (
      RelationLayout::JoinTable(table_name~, source_column~, target_column~),
      Some(rv),
    ) => {
      let join_alias = "t0"
      let select_cols = rel.columns.map(fn(c) {
        self.qualified_col(join_alias, c.column_name) +
        " AS " +
        self.dialect.quote_identifier(c.property_name)
      })
      let params : Array[@driver.SqlValue] = []
      let src_m = self.require_entity(rel.source_entity)
      let tgt_m = self.require_entity(rel.target_entity)
      // Compile `rv_sql` BEFORE `user_where` to match the left-to-right SQL clause order
      // `WHERE (rv_sql) AND (user_where)` for SQLite positional `?` and PG `$1..$N`.
      let (rv_sql, na1) = self.compile_relation_match_exp_with_aliases(
        rel,
        src_m,
        tgt_m,
        rv.resolved_match_exp,
        Some(join_alias),
        "s0",
        "v0",
        params,
        1,
      )
      let (user_where, _) = self.compile_match_exp_with_alias(
        rel_mapping, match_exp, join_alias, params, na1,
      )
      if patch.length() == 0 {
        return []
      }
      let sel_sql = "SELECT " +
        select_cols.join(", ") +
        " FROM " +
        self.dialect.quote_identifier(table_name) +
        " AS " +
        self.dialect.quote_identifier(join_alias) +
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
        self.dialect.quote_identifier("v0") +
        " ON " +
        self.qualified_col("v0", "id") +
        " = " +
        self.qualified_col(join_alias, target_column) +
        " WHERE (" +
        rv_sql +
        ") AND (" +
        user_where +
        ") ORDER BY " +
        self.qualified_col(join_alias, "id") +
        " ASC"
      self.checked_query_tx(tx, sel_sql, params)
    }
    _ => {
      let all_props = rel.columns.map(fn(c) { c.property_name })
      let (sel_sql, sel_params) = self.build_select_sql_for_props(
        rel_mapping, all_props, match_exp,
      )
      if patch.length() == 0 {
        return []
      }
      tx.query(sel_sql, sel_params) catch {
        err => raise StorageError::Driver(err)
      }
    }
  }
  if rows.length() == 0 {
    return []
  }
  let patch = self.offload_external_blob_fields(
    tx,
    relation_name,
    base_rel_name,
    rel.columns,
    patch,
  )
  let old_links : Array[Record] = []
  let link_ids : Array[String] = []
  let before_map : Map[String, Record] = Map([])
  let src_ids : Array[String] = []
  let tgt_ids : Array[String] = []
  for row in rows {
    let old_fields = self.decode_row_to_fields(rel.column_by_property, row)
    let old_rec = Record::new(fields=old_fields)
    let link_id = match old_rec.id() {
      Some(id) => id
      None =>
        raise StorageError::InvalidRecord(
          "stored relation link missing id in relation " + relation_name,
        )
    }
    old_links.push(old_rec)
    link_ids.push(link_id)
    before_map.set(link_id, old_rec)
    match old_rec.get("source_id") {
      Some(@driver.SqlValue::Text(sid)) => append_unique_str(src_ids, sid)
      _ => ()
    }
    match old_rec.get("target_id") {
      Some(@driver.SqlValue::Text(tid)) => append_unique_str(tgt_ids, tid)
      _ => ()
    }
  }
  if rel.has_discriminator {
    for old_rec in old_links {
      match old_rec.get(merged_type_column_name) {
        Some(@driver.SqlValue::Text(row_type)) =>
          match self.table_map.resolve_merged_relation_input(row_type) {
            Some(row_inp) =>
              validate_relation_property_map(
                row_type,
                rel,
                patch,
                merged_input_opt=Some(row_inp),
                check_null_required=true,
              )
            None => ()
          }
        _ => ()
      }
    }
  }
  let direct_rel_checks = self.collect_direct_join_rel_view_checks_in_tx(
    tx, rel, link_ids, before_map,
  )
  let before_ep_checks = self.collect_link_endpoint_checks_in_tx(
    tx, rel, src_ids, tgt_ids,
  )
  let direct_rel_updates : Map[String, (String, Record, Record, Array[String])] = Map([],
  )
  let updated : Array[Record] = []
  for old_rec in old_links {
    let link_id = old_rec.id().unwrap_or("")
    let set_clauses : Array[String] = []
    let params : Array[@driver.SqlValue] = []
    let new_rec = old_rec.clone()
    let changed_keys : Array[String] = []
    for col in rel.columns {
      let k = col.property_name
      match patch.get(k) {
        Some(raw_val) => {
          let db_val = self.encode_value_for_column(
            col,
            raw_val,
            of=rel.relation_name,
            id=link_id,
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
            changed_keys.push(k)
          }
          new_rec.fields.set(k, new_val)
        }
        None => ()
      }
    }
    validate_check_constraints_for_row(
      base_rel_name,
      rel.managed_constraints,
      new_rec.fields,
    )
    params.push(@driver.SqlValue::Text(link_id))
    let upd_sql = "UPDATE " +
      self.dialect.quote_identifier(rel_mapping.table_name) +
      " SET " +
      set_clauses.join(", ") +
      " WHERE " +
      self.dialect.quote_identifier("id") +
      " = " +
      self.dialect.placeholder(params.length())
    validate_compiled_sql(self.dialect, upd_sql, params)
    try {
      let _ = tx.execute(upd_sql, params)
    } catch {
      err =>
        raise classify_managed_write_error(
          self.dialect,
          base_rel_name,
          rel.managed_constraints,
          err,
          new_rec.fields,
        )
    }
    self.push_mutation_event(
      events,
      RecordMutationEvent::new(
        kind=@core.MutationEventKind::Update,
        record_name=base_rel_name,
        record_id=link_id,
        record=Some(new_rec.clone()),
        old_record=Some(old_rec.clone()),
        changed_keys~,
      ),
    )
    if changed_keys.length() > 0 {
      direct_rel_updates.set(
        link_id,
        (base_rel_name, old_rec.clone(), new_rec.clone(), changed_keys),
      )
    }
    updated.push(new_rec)
  }
  self.settle_before_view_checks_in_tx(
    tx,
    direct_rel_checks,
    events,
    ledger,
    direct_rel_updates~,
  )
  self.settle_before_view_checks_in_tx(tx, before_ep_checks, events, ledger)
  updated
}

///|
/// Updates attached properties on matching relation links in an atomic transaction on `driver`.
pub async fn ERStorage::update_relation(
  self : ERStorage,
  _cap : @kernel.Cap,
  driver : &@driver.DatabaseDriver,
  relation_name : String,
  match_exp : MatchExp,
  patch : Map[String, @driver.SqlValue],
  events : Array[RecordMutationEvent],
) -> Array[Record] raise StorageError {
  let (recs, tx_events) = @driver.with_transaction(
    @kernel.Cap::mint(),
    driver,
    async fn(tx) {
      let local_events : Array[RecordMutationEvent] = []
      let updated = self.update_relation_in_tx(
        @kernel.Cap::mint(),
        tx,
        relation_name,
        match_exp,
        patch,
        local_events,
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
/// Updates attached properties of a single relation link by `link_id` inside an active transaction.
/// Raises `RecordNotFound` if `link_id` does not exist.
pub async fn ERStorage::update_relation_by_id_in_tx(
  self : ERStorage,
  _cap : @kernel.Cap,
  tx : &@driver.TransactionConn,
  relation_name : String,
  link_id : String,
  patch : Map[String, @driver.SqlValue],
  events : Array[RecordMutationEvent],
) -> Record raise StorageError {
  self.noting_blobs(tx, events, async fn() raise StorageError {
    self.update_relation_by_id_in_tx_with_ledger(
      tx,
      relation_name,
      link_id,
      patch,
      events,
      MembershipLedger::new(),
    )
  }) catch {
    err => raise self.sanitize_write_error(relation_name, patch, err)
  }
}

///|
async fn ERStorage::update_relation_by_id_in_tx_with_ledger(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  relation_name : String,
  link_id : String,
  patch : Map[String, @driver.SqlValue],
  events : Array[RecordMutationEvent],
  ledger : MembershipLedger,
) -> Record raise StorageError {
  let (rel, _) = self.resolve_relation_target(relation_name)
  let target_rel_input_opt = self.table_map.resolve_merged_relation_input(
    relation_name,
  )
  validate_relation_property_map(
    relation_name,
    rel,
    patch,
    merged_input_opt=target_rel_input_opt,
    check_null_required=true,
  )
  let existing = match
    self.find_relation_by_id_in_tx(tx, relation_name, link_id) {
    Some(r) => r
    None => raise StorageError::RecordNotFound(entity=relation_name, id=link_id)
  }
  if patch.length() == 0 {
    return existing
  }
  let updated = self.update_relation_in_tx_with_ledger(
    tx,
    relation_name,
    MatchExp::Eq("id", @driver.SqlValue::Text(link_id)),
    patch,
    events,
    ledger,
  )
  if updated.length() == 0 {
    raise StorageError::RecordNotFound(entity=relation_name, id=link_id)
  }
  updated[0]
}

///|
/// Updates attached properties of a single relation link by `link_id` in an atomic transaction on `driver`.
pub async fn ERStorage::update_relation_by_id(
  self : ERStorage,
  _cap : @kernel.Cap,
  driver : &@driver.DatabaseDriver,
  relation_name : String,
  link_id : String,
  patch : Map[String, @driver.SqlValue],
  events : Array[RecordMutationEvent],
) -> Record raise StorageError {
  let (rec, tx_events) = @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(
    tx,
  ) {
    let local_events : Array[RecordMutationEvent] = []
    let updated = self.update_relation_by_id_in_tx(
      @kernel.Cap::mint(),
      tx,
      relation_name,
      link_id,
      patch,
      local_events,
    )
    (updated, local_events)
  }) catch {
    err => raise lift_driver_or_storage_error(err)
  }
  for ev in tx_events {
    events.push(ev)
  }
  rec
}

///|
fn ERStorage::validate_nested_write_node(
  self : ERStorage,
  entity_name : String,
  fields : Map[String, @driver.SqlValue],
  relations : Map[String, RelationWriteOp],
  nested_nodes : Array[NestedWriteNode],
  is_update : Bool,
  visiting : Map[Int32, Bool],
) -> Unit raise StorageError {
  let ent_input_opt = if is_update {
    self.table_map.resolve_merged_entity_input(entity_name)
  } else {
    self.table_map.get_merged_entity_input(entity_name)
  }
  if !is_update {
    if self.table_map.is_abstract_entity(entity_name) {
      raise StorageError::InvalidRecord(
        "cannot directly create record on merged (abstract) entity '" +
        entity_name +
        "'; create via a concrete input entity instead",
      )
    }
    if ent_input_opt is None {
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
    }
  }
  let (mapping, _) = self.resolve_entity_target(entity_name)
  let field_keys : Array[String] = []
  fields.each(fn(k, _v) { field_keys.push(k) })
  for k in field_keys {
    if is_update && k == "id" {
      raise StorageError::InvalidRecord(
        "cannot mutate primary key 'id' on entity " + entity_name,
      )
    }
    if mapping.has_discriminator && k == merged_type_column_name {
      raise StorageError::InvalidRecord(
        "cannot explicitly set or mutate discriminator column '" +
        merged_type_column_name +
        "' on entity '" +
        entity_name +
        "'",
      )
    }
    match ent_input_opt {
      Some(inp) => {
        if !inp.writable_properties.contains(k) {
          raise StorageError::UnknownProperty(entity=entity_name, property=k)
        }
        if is_update && inp.required_properties.contains(k) {
          match fields.get(k) {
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
  let rel_keys : Array[String] = []
  relations.each(fn(k, _v) { rel_keys.push(k) })
  for rel_prop in rel_keys {
    if fields.contains(rel_prop) {
      raise StorageError::InvalidRecord(
        "conflicting write to relation property '" +
        rel_prop +
        "' in both fields and relations on entity " +
        entity_name,
      )
    }
    match ent_input_opt {
      Some(inp) =>
        if !inp.writable_relations.contains(rel_prop) {
          raise StorageError::UnknownRelation(
            owner=entity_name,
            relation=rel_prop,
          )
        }
      None => ()
    }
    let endpoint = self.require_relation_endpoint(entity_name, rel_prop)
    let rel_input_opt = self.table_map.get_merged_relation_input(
      endpoint.relation_name,
    )
    if self.table_map.is_abstract_relation(endpoint.relation_name) {
      match relations.get(rel_prop) {
        Some(RelationWriteOp::Unlink) => ()
        _ =>
          raise StorageError::InvalidRecord(
            "cannot write relation links through merged (abstract) relation property '" +
            rel_prop +
            "' (" +
            endpoint.relation_name +
            "); write through a concrete input relation instead",
          )
      }
    } else if rel_input_opt is None {
      match self.table_map.get_view(endpoint.relation_name) {
        Some(rv) if rv.is_relation_view() =>
          raise StorageError::InvalidRecord(
            "cannot write relation links through filtered relation property '" +
            rel_prop +
            "' (" +
            endpoint.relation_name +
            "); write through base relation '" +
            rv.resolved_base_name +
            "' instead",
          )
        _ => ()
      }
    }
    let (rel, _) = self.resolve_relation_target(endpoint.relation_name)
    match relations.get(rel_prop) {
      None => ()
      Some(op) =>
        match op {
          RelationWriteOp::Unlink => ()
          RelationWriteOp::LinkId(id~, properties~) => {
            if id.length() == 0 {
              raise StorageError::InvalidRecord(
                "target id must not be empty for relation property '" +
                rel_prop +
                "' on entity " +
                entity_name,
              )
            }
            validate_relation_property_map(
              endpoint.relation_name,
              rel,
              properties,
              merged_input_opt=rel_input_opt,
            )
          }
          RelationWriteOp::LinkManyIds(entries) => {
            if !endpoint.is_to_many {
              raise StorageError::InvalidRecord(
                "cannot bind multiple targets to to-one relation property '" +
                rel_prop +
                "' on entity " +
                entity_name,
              )
            }
            for entry in entries {
              let (tid, props) = entry
              if tid.length() == 0 {
                raise StorageError::InvalidRecord(
                  "target id must not be empty for relation property '" +
                  rel_prop +
                  "' on entity " +
                  entity_name,
                )
              }
              validate_relation_property_map(
                endpoint.relation_name,
                rel,
                props,
                merged_input_opt=rel_input_opt,
              )
            }
          }
          RelationWriteOp::CreateNested(node_index~, properties~) => {
            validate_relation_property_map(
              endpoint.relation_name,
              rel,
              properties,
              merged_input_opt=rel_input_opt,
            )
            if node_index < 0 || node_index >= nested_nodes.length() {
              raise StorageError::InvalidRecord(
                "nested_nodes index out of range (" +
                node_index.to_string() +
                ") for relation property '" +
                rel_prop +
                "' on entity " +
                entity_name,
              )
            }
            if visiting.contains(node_index) {
              raise StorageError::InvalidRecord(
                "cyclic nested_nodes reference detected at index " +
                node_index.to_string(),
              )
            }
            visiting.set(node_index, true)
            let child = nested_nodes[node_index]
            self.validate_nested_write_node(
              endpoint.target_entity,
              child.fields,
              child.relations,
              nested_nodes,
              false,
              visiting,
            )
            visiting.remove(node_index)
          }
          RelationWriteOp::CreateNestedMany(entries) => {
            if !endpoint.is_to_many {
              raise StorageError::InvalidRecord(
                "cannot create multiple nested targets for to-one relation property '" +
                rel_prop +
                "' on entity " +
                entity_name,
              )
            }
            for entry in entries {
              let (node_index, props) = entry
              validate_relation_property_map(
                endpoint.relation_name,
                rel,
                props,
                merged_input_opt=rel_input_opt,
              )
              if node_index < 0 || node_index >= nested_nodes.length() {
                raise StorageError::InvalidRecord(
                  "nested_nodes index out of range (" +
                  node_index.to_string() +
                  ") for relation property '" +
                  rel_prop +
                  "' on entity " +
                  entity_name,
                )
              }
              if visiting.contains(node_index) {
                raise StorageError::InvalidRecord(
                  "cyclic nested_nodes reference detected at index " +
                  node_index.to_string(),
                )
              }
              visiting.set(node_index, true)
              let child = nested_nodes[node_index]
              self.validate_nested_write_node(
                endpoint.target_entity,
                child.fields,
                child.relations,
                nested_nodes,
                false,
                visiting,
              )
              visiting.remove(node_index)
            }
          }
        }
    }
  }
}

///|
async fn ERStorage::ensure_record_exists_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  entity_name : String,
  record_id : String,
) -> Unit raise StorageError {
  match
    self.find_one_in_tx(
      tx,
      entity_name,
      MatchExp::Eq("id", @driver.SqlValue::Text(record_id)),
      query=AttributeQuery::Fields(["id"]),
    ) {
    Some(_) => ()
    None => raise StorageError::RecordNotFound(entity=entity_name, id=record_id)
  }
}

///|
/// Unbinds any exclusive-side conflicting edge(s) that would prevent linking `(source_id, target_id)` in `rel`.
async fn ERStorage::unbind_exclusive_conflicts_for_link_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  logical_rel_name : String,
  rel : RelationMapping,
  source_id : String,
  target_id : String,
  events : Array[RecordMutationEvent],
  ledger : MembershipLedger,
) -> Unit raise StorageError {
  match rel.layout {
    RelationLayout::InlineForeignKey(host_entity~, fk_property~, ..) =>
      if rel.cardinality == @core.Cardinality::OneToOne {
        // Host is source_entity and fk_property has a UNIQUE index on target_id.
        // If another source currently points to target_id, clear it first.
        let conflicting = self.find_in_tx(
          tx,
          host_entity,
          match_exp=self.match_foreign_key_hosts(
            rel,
            MatchExp::And(
              MatchExp::Eq(fk_property, @driver.SqlValue::Text(target_id)),
              MatchExp::Ne("id", @driver.SqlValue::Text(source_id)),
            ),
          ),
          query=AttributeQuery::Fields(["id"]),
        )
        if conflicting.length() > 0 {
          let patch : Map[String, @driver.SqlValue] = Map([])
          patch.set(fk_property, @driver.SqlValue::Null)
          let ids = conflicting.map(fn(r) {
            @driver.SqlValue::Text(r.id().unwrap_or(""))
          })
          let _ = self.update_in_tx_with_ledger(
            tx,
            host_entity,
            MatchExp::In("id", ids),
            patch,
            events,
            ledger,
          )
        }
      }
    RelationLayout::JoinTable(..) => {
      let source_is_exclusive = rel.cardinality == @core.Cardinality::OneToOne ||
        rel.cardinality == @core.Cardinality::ManyToOne
      let target_is_exclusive = rel.cardinality == @core.Cardinality::OneToOne ||
        rel.cardinality == @core.Cardinality::OneToMany
      if source_is_exclusive {
        let existing_from_src = self.find_relations_in_tx(
          tx,
          logical_rel_name,
          source_id=Some(source_id),
        )
        for link in existing_from_src {
          match link.get("target_id") {
            Some(@driver.SqlValue::Text(old_tid)) if old_tid != target_id => {
              let _ = self.delete_relation_in_tx_with_ledger(
                tx, logical_rel_name, source_id, old_tid, events, ledger,
              )
            }
            _ => ()
          }
        }
      }
      if target_is_exclusive {
        let existing_to_tgt = self.find_relations_in_tx(
          tx,
          logical_rel_name,
          target_id=Some(target_id),
        )
        for link in existing_to_tgt {
          match link.get("source_id") {
            Some(@driver.SqlValue::Text(old_sid)) if old_sid != source_id => {
              let _ = self.delete_relation_in_tx_with_ledger(
                tx, logical_rel_name, old_sid, target_id, events, ledger,
              )
            }
            _ => ()
          }
        }
      }
    }
  }
}

///|
/// Unlinks all existing edges attached to `owner_id` along `endpoint`, except targets in `keep_target_ids`.
/// Returns a map of kept `target_id -> existing_link_id` (for JoinTable) or `target_id -> ""` (for InlineForeignKey).
async fn ERStorage::prune_existing_links_for_owner_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  endpoint : RelationEndpoint,
  rel : RelationMapping,
  owner_id : String,
  keep_target_ids : Map[String, Bool],
  events : Array[RecordMutationEvent],
  ledger : MembershipLedger,
) -> Map[String, String] raise StorageError {
  let kept : Map[String, String] = Map([])
  match rel.layout {
    RelationLayout::InlineForeignKey(host_entity~, fk_property~, ..) =>
      if is_fk_on_outer(rel, endpoint.direction) {
        // Owner holds the inline FK column.
        match
          self.find_one_in_tx(
            tx,
            host_entity,
            MatchExp::Eq("id", @driver.SqlValue::Text(owner_id)),
            query=AttributeQuery::Fields(["id", fk_property]),
          ) {
          Some(rec) =>
            match rec.get(fk_property) {
              Some(@driver.SqlValue::Text(cur_tid)) =>
                if keep_target_ids.contains(cur_tid) {
                  kept.set(cur_tid, "")
                } else {
                  let patch : Map[String, @driver.SqlValue] = Map([])
                  patch.set(fk_property, @driver.SqlValue::Null)
                  let _ = self.update_in_tx_with_ledger(
                    tx,
                    host_entity,
                    MatchExp::Eq("id", @driver.SqlValue::Text(owner_id)),
                    patch,
                    events,
                    ledger,
                  )
                }
              _ => ()
            }
          None => ()
        }
      } else {
        // Target records hold the inline FK column pointing to owner_id.
        let targets = self.find_in_tx(
          tx,
          host_entity,
          match_exp=self.match_foreign_key_hosts(
            rel,
            MatchExp::Eq(fk_property, @driver.SqlValue::Text(owner_id)),
          ),
          query=AttributeQuery::Fields(["id"]),
        )
        let to_unlink_ids : Array[@driver.SqlValue] = []
        for t in targets {
          match t.id() {
            Some(tid) =>
              if keep_target_ids.contains(tid) {
                kept.set(tid, "")
              } else {
                to_unlink_ids.push(@driver.SqlValue::Text(tid))
              }
            None => ()
          }
        }
        if to_unlink_ids.length() > 0 {
          let patch : Map[String, @driver.SqlValue] = Map([])
          patch.set(fk_property, @driver.SqlValue::Null)
          let _ = self.update_in_tx_with_ledger(
            tx,
            host_entity,
            MatchExp::In("id", to_unlink_ids),
            patch,
            events,
            ledger,
          )
        }
      }
    RelationLayout::JoinTable(..) => {
      let logical_rel_name = endpoint.relation_name
      let is_sym_self = rel.is_symmetric &&
        rel.source_entity == rel.target_entity
      let links = if is_sym_self {
        self.find_relations_in_tx(
          tx,
          logical_rel_name,
          source_id=Some(owner_id),
        )
      } else {
        match endpoint.direction {
          RelationDirection::SourceToTarget =>
            self.find_relations_in_tx(
              tx,
              logical_rel_name,
              source_id=Some(owner_id),
            )
          RelationDirection::TargetToSource =>
            self.find_relations_in_tx(
              tx,
              logical_rel_name,
              target_id=Some(owner_id),
            )
        }
      }
      for link in links {
        let sid = match link.get("source_id") {
          Some(@driver.SqlValue::Text(s)) => s
          _ => continue
        }
        let tid = match link.get("target_id") {
          Some(@driver.SqlValue::Text(s)) => s
          _ => continue
        }
        let other_id = if is_sym_self {
          if sid == owner_id {
            tid
          } else {
            sid
          }
        } else {
          match endpoint.direction {
            RelationDirection::SourceToTarget => tid
            RelationDirection::TargetToSource => sid
          }
        }
        let lid = link.id().unwrap_or("")
        if keep_target_ids.contains(other_id) {
          kept.set(other_id, lid)
        } else {
          let _ = self.delete_relation_in_tx_with_ledger(
            tx, logical_rel_name, sid, tid, events, ledger,
          )
        }
      }
    }
  }
  kept
}

///|
async fn ERStorage::create_nested_node_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  entity_name : String,
  fields : Map[String, @driver.SqlValue],
  relations : Map[String, RelationWriteOp],
  nested_nodes : Array[NestedWriteNode],
  prebound_outer_fks : Map[String, @driver.SqlValue],
  events : Array[RecordMutationEvent],
  ledger : MembershipLedger,
) -> Record raise StorageError {
  let effective_fields : Map[String, @driver.SqlValue] = Map([])
  fields.each(fn(k, v) { effective_fields.set(k, v) })
  prebound_outer_fks.each(fn(k, v) { effective_fields.set(k, v) })

  let deferred_rels : Array[
    (String, RelationEndpoint, RelationMapping, RelationWriteOp),
  ] = []
  let rel_keys : Array[String] = []
  relations.each(fn(k, _v) { rel_keys.push(k) })
  rel_keys.sort()

  // Step 1: Handle outer inline FKs before inserting the current record so it is created in a single INSERT.
  for rel_prop in rel_keys {
    let op = match relations.get(rel_prop) {
      Some(o) => o
      None => continue
    }
    let endpoint = self.require_relation_endpoint(entity_name, rel_prop)
    let (rel, _) = self.resolve_relation_target(endpoint.relation_name)
    let is_outer_fk = match rel.layout {
      RelationLayout::InlineForeignKey(..) =>
        is_fk_on_outer(rel, endpoint.direction)
      RelationLayout::JoinTable(..) => false
    }
    if is_outer_fk {
      match op {
        RelationWriteOp::Unlink =>
          effective_fields.set(rel_prop, @driver.SqlValue::Null)
        RelationWriteOp::LinkId(id~, ..) => {
          self.ensure_record_exists_in_tx(tx, endpoint.target_entity, id)
          if rel.cardinality == @core.Cardinality::OneToOne {
            // Free exclusive target if currently claimed by another source.
            self.unbind_exclusive_conflicts_for_link_in_tx(
              tx,
              endpoint.relation_name,
              rel,
              "",
              id,
              events,
              ledger,
            )
          }
          effective_fields.set(rel_prop, @driver.SqlValue::Text(id))
        }
        RelationWriteOp::CreateNested(node_index~, ..) => {
          let child_node = nested_nodes[node_index]
          let created_target = self.create_nested_node_in_tx(
            tx,
            endpoint.target_entity,
            child_node.fields,
            child_node.relations,
            nested_nodes,
            Map([]),
            events,
            ledger,
          )
          let target_id = match created_target.id() {
            Some(id) => id
            None =>
              raise StorageError::InvalidRecord(
                "nested created record missing id for entity " +
                endpoint.target_entity,
              )
          }
          effective_fields.set(rel_prop, @driver.SqlValue::Text(target_id))
        }
        _ => ()
      }
    } else {
      deferred_rels.push((rel_prop, endpoint, rel, op))
    }
  }

  // Step 2: Insert the current record.
  let created = self.create_in_tx_with_ledger(
    tx, entity_name, effective_fields, events, ledger,
  )
  let owner_id = match created.id() {
    Some(id) => id
    None =>
      raise StorageError::InvalidRecord(
        "created record missing id for entity " + entity_name,
      )
  }

  // Step 3: Process remaining relations (inner inline FKs where child holds FK, and JoinTables).
  for item in deferred_rels {
    let (_rel_prop, endpoint, rel, op) = item
    let desired : Array[(String, Map[String, @driver.SqlValue])] = []
    match op {
      RelationWriteOp::Unlink => ()
      RelationWriteOp::LinkId(id~, properties~) => {
        self.ensure_record_exists_in_tx(tx, endpoint.target_entity, id)
        desired.push((id, properties))
      }
      RelationWriteOp::LinkManyIds(entries) =>
        for entry in entries {
          let (tid, props) = entry
          self.ensure_record_exists_in_tx(tx, endpoint.target_entity, tid)
          desired.push((tid, props))
        }
      RelationWriteOp::CreateNested(node_index~, properties~) => {
        let child_node = nested_nodes[node_index]
        match rel.layout {
          RelationLayout::InlineForeignKey(fk_property~, ..) => {
            let child_prebound : Map[String, @driver.SqlValue] = Map([])
            child_prebound.set(fk_property, @driver.SqlValue::Text(owner_id))
            let _ = self.create_nested_node_in_tx(
              tx,
              endpoint.target_entity,
              child_node.fields,
              child_node.relations,
              nested_nodes,
              child_prebound,
              events,
              ledger,
            )
          }
          RelationLayout::JoinTable(..) => {
            let child_rec = self.create_nested_node_in_tx(
              tx,
              endpoint.target_entity,
              child_node.fields,
              child_node.relations,
              nested_nodes,
              Map([]),
              events,
              ledger,
            )
            desired.push((child_rec.id().unwrap_or(""), properties))
          }
        }
      }
      RelationWriteOp::CreateNestedMany(entries) =>
        for entry in entries {
          let (node_index, props) = entry
          let child_node = nested_nodes[node_index]
          match rel.layout {
            RelationLayout::InlineForeignKey(fk_property~, ..) => {
              let child_prebound : Map[String, @driver.SqlValue] = Map([])
              child_prebound.set(fk_property, @driver.SqlValue::Text(owner_id))
              let _ = self.create_nested_node_in_tx(
                tx,
                endpoint.target_entity,
                child_node.fields,
                child_node.relations,
                nested_nodes,
                child_prebound,
                events,
                ledger,
              )
            }
            RelationLayout::JoinTable(..) => {
              let child_rec = self.create_nested_node_in_tx(
                tx,
                endpoint.target_entity,
                child_node.fields,
                child_node.relations,
                nested_nodes,
                Map([]),
                events,
                ledger,
              )
              desired.push((child_rec.id().unwrap_or(""), props))
            }
          }
        }
    }
    for entry in desired {
      let (related_id, props) = entry
      let (src_id, tgt_id) = match endpoint.direction {
        RelationDirection::SourceToTarget => (owner_id, related_id)
        RelationDirection::TargetToSource => (related_id, owner_id)
      }
      self.unbind_exclusive_conflicts_for_link_in_tx(
        tx,
        endpoint.relation_name,
        rel,
        src_id,
        tgt_id,
        events,
        ledger,
      )
      let _ = self.create_relation_in_tx_with_ledger(
        tx,
        endpoint.relation_name,
        src_id,
        tgt_id,
        events,
        ledger,
        properties=props,
      )
    }
  }
  created
}

///|
/// Creates a record along with arbitrary-depth nested related records and/or relation links
/// inside an active transaction, failing fast before any write if any field or relation is invalid.
pub async fn ERStorage::create_with_relations_in_tx(
  self : ERStorage,
  _cap : @kernel.Cap,
  tx : &@driver.TransactionConn,
  entity_name : String,
  input : WriteWithRelations,
  events : Array[RecordMutationEvent],
) -> Record raise StorageError {
  try {
    self.validate_nested_write_node(
      entity_name,
      input.fields,
      input.relations,
      input.nested_nodes,
      false,
      Map([]),
    )
    let ledger = MembershipLedger::new()
    self.noting_blobs(tx, events, async fn() raise StorageError {
      self.create_nested_node_in_tx(
        tx,
        entity_name,
        input.fields,
        input.relations,
        input.nested_nodes,
        Map([]),
        events,
        ledger,
      )
    })
  } catch {
    err => raise self.sanitize_write_with_relations_error(input, err)
  }
}

///|
/// Creates a record with nested relations in an atomic transaction on `driver`.
pub async fn ERStorage::create_with_relations(
  self : ERStorage,
  _cap : @kernel.Cap,
  driver : &@driver.DatabaseDriver,
  entity_name : String,
  input : WriteWithRelations,
  events : Array[RecordMutationEvent],
) -> Record raise StorageError {
  let (rec, tx_events) = @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(
    tx,
  ) {
    let local_events : Array[RecordMutationEvent] = []
    let created = self.create_with_relations_in_tx(
      @kernel.Cap::mint(),
      tx,
      entity_name,
      input,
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
/// Updates matching records' scalar fields and/or relation links (including nested creation,
/// exclusive-side rebinding with old-edge unbind, and `Unlink`) inside an active transaction.
/// Validates all fields, relation names, and nested payloads up front (fail-fast).
pub async fn ERStorage::update_with_relations_in_tx(
  self : ERStorage,
  _cap : @kernel.Cap,
  tx : &@driver.TransactionConn,
  entity_name : String,
  match_exp : MatchExp,
  input : WriteWithRelations,
  events : Array[RecordMutationEvent],
) -> Array[Record] raise StorageError {
  self.noting_blobs(tx, events, async fn() raise StorageError {
    self.update_with_relations_in_tx_inner(
      tx, entity_name, match_exp, input, events,
    )
  }) catch {
    err => raise self.sanitize_write_with_relations_error(input, err)
  }
}

///|
async fn ERStorage::update_with_relations_in_tx_inner(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  entity_name : String,
  match_exp : MatchExp,
  input : WriteWithRelations,
  events : Array[RecordMutationEvent],
) -> Array[Record] raise StorageError {
  self.validate_nested_write_node(
    entity_name,
    input.fields,
    input.relations,
    input.nested_nodes,
    true,
    Map([]),
  )
  let (base_mapping, _) = self.resolve_entity_target(entity_name)
  let base_entity_name = base_mapping.entity_name
  let existing = self.find_in_tx(tx, entity_name, match_exp~)
  if existing.length() == 0 {
    return []
  }

  let ledger = MembershipLedger::new()
  let rel_keys : Array[String] = []
  input.relations.each(fn(k, _v) { rel_keys.push(k) })
  rel_keys.sort()
  // Unified per-row `__type` anti-pollution guard for BOTH scalar fields AND all relations
  // (InlineForeignKey + JoinTable) before any physical write occurs.
  self.validate_matched_entity_rows_anti_pollution(
    base_mapping,
    existing,
    input.fields,
    rel_keys,
  )

  let updated_out : Array[Record] = []
  for old_rec in existing {
    let owner_id = match old_rec.id() {
      Some(id) => id
      None =>
        raise StorageError::InvalidRecord(
          "stored record missing id in entity " + entity_name,
        )
    }

    let combined_patch : Map[String, @driver.SqlValue] = Map([])
    input.fields.each(fn(k, v) { combined_patch.set(k, v) })
    let deferred_rels : Array[
      (String, RelationEndpoint, RelationMapping, RelationWriteOp),
    ] = []

    // Pre-process outer inline FK relations so they merge into the owner's single UPDATE.
    for rel_prop in rel_keys {
      let op = match input.relations.get(rel_prop) {
        Some(o) => o
        None => continue
      }
      let endpoint = self.require_relation_endpoint(entity_name, rel_prop)
      let (rel, _) = self.resolve_relation_target(endpoint.relation_name)
      let is_outer_fk = match rel.layout {
        RelationLayout::InlineForeignKey(..) =>
          is_fk_on_outer(rel, endpoint.direction)
        RelationLayout::JoinTable(..) => false
      }
      if is_outer_fk {
        match op {
          RelationWriteOp::Unlink =>
            match old_rec.get(rel_prop) {
              None | Some(@driver.SqlValue::Null) => ()
              Some(_) => combined_patch.set(rel_prop, @driver.SqlValue::Null)
            }
          RelationWriteOp::LinkId(id~, ..) => {
            self.ensure_record_exists_in_tx(tx, endpoint.target_entity, id)
            let already_linked = old_rec.get(rel_prop) ==
              Some(@driver.SqlValue::Text(id))
            if !already_linked {
              self.unbind_exclusive_conflicts_for_link_in_tx(
                tx,
                endpoint.relation_name,
                rel,
                owner_id,
                id,
                events,
                ledger,
              )
              combined_patch.set(rel_prop, @driver.SqlValue::Text(id))
            }
          }
          RelationWriteOp::CreateNested(node_index~, ..) => {
            let child_node = input.nested_nodes[node_index]
            let created_target = self.create_nested_node_in_tx(
              tx,
              endpoint.target_entity,
              child_node.fields,
              child_node.relations,
              input.nested_nodes,
              Map([]),
              events,
              ledger,
            )
            let tid = created_target.id().unwrap_or("")
            combined_patch.set(rel_prop, @driver.SqlValue::Text(tid))
          }
          _ => ()
        }
      } else {
        deferred_rels.push((rel_prop, endpoint, rel, op))
      }
    }

    if combined_patch.length() > 0 {
      let _ = self.update_in_tx_with_ledger(
        tx,
        entity_name,
        MatchExp::Eq("id", @driver.SqlValue::Text(owner_id)),
        combined_patch,
        events,
        ledger,
      )
    }

    // Apply non-outer relation updates (inner inline FKs and JoinTables).
    for item in deferred_rels {
      let (_rel_prop, endpoint, rel, op) = item
      let desired : Array[(String, Map[String, @driver.SqlValue])] = []
      let keep_ids : Map[String, Bool] = Map([])
      match op {
        RelationWriteOp::Unlink => ()
        RelationWriteOp::LinkId(id~, properties~) => {
          self.ensure_record_exists_in_tx(tx, endpoint.target_entity, id)
          desired.push((id, properties))
          keep_ids.set(id, true)
        }
        RelationWriteOp::LinkManyIds(entries) =>
          for entry in entries {
            let (tid, props) = entry
            self.ensure_record_exists_in_tx(tx, endpoint.target_entity, tid)
            if !keep_ids.contains(tid) {
              keep_ids.set(tid, true)
              desired.push((tid, props))
            }
          }
        RelationWriteOp::CreateNested(node_index~, properties~) => {
          let child_node = input.nested_nodes[node_index]
          let child_rec = self.create_nested_node_in_tx(
            tx,
            endpoint.target_entity,
            child_node.fields,
            child_node.relations,
            input.nested_nodes,
            Map([]),
            events,
            ledger,
          )
          let tid = child_rec.id().unwrap_or("")
          keep_ids.set(tid, true)
          desired.push((tid, properties))
        }
        RelationWriteOp::CreateNestedMany(entries) =>
          for entry in entries {
            let (node_index, props) = entry
            let child_node = input.nested_nodes[node_index]
            let child_rec = self.create_nested_node_in_tx(
              tx,
              endpoint.target_entity,
              child_node.fields,
              child_node.relations,
              input.nested_nodes,
              Map([]),
              events,
              ledger,
            )
            let tid = child_rec.id().unwrap_or("")
            if !keep_ids.contains(tid) {
              keep_ids.set(tid, true)
              desired.push((tid, props))
            }
          }
      }

      // First prune old edges on owner_id that are not in desired set.
      let already_kept = self.prune_existing_links_for_owner_in_tx(
        tx, endpoint, rel, owner_id, keep_ids, events, ledger,
      )

      // Then bind new edges (unbinding exclusive conflicts on the target side first)
      // or update properties on retained join-table edges.
      for entry in desired {
        let (related_id, props) = entry
        match already_kept.get(related_id) {
          Some(existing_link_id) =>
            if existing_link_id.length() > 0 && props.length() > 0 {
              let _ = self.update_relation_by_id_in_tx_with_ledger(
                tx,
                endpoint.relation_name,
                existing_link_id,
                props,
                events,
                ledger,
              )
            }
          None => {
            let (src_id, tgt_id) = match endpoint.direction {
              RelationDirection::SourceToTarget => (owner_id, related_id)
              RelationDirection::TargetToSource => (related_id, owner_id)
            }
            self.unbind_exclusive_conflicts_for_link_in_tx(
              tx,
              endpoint.relation_name,
              rel,
              src_id,
              tgt_id,
              events,
              ledger,
            )
            let _ = self.create_relation_in_tx_with_ledger(
              tx,
              endpoint.relation_name,
              src_id,
              tgt_id,
              events,
              ledger,
              properties=props,
            )
          }
        }
      }
    }

    match
      self.find_one_in_tx(
        tx,
        base_entity_name,
        MatchExp::Eq("id", @driver.SqlValue::Text(owner_id)),
      ) {
      Some(fresh) => updated_out.push(fresh)
      None => ()
    }
  }
  updated_out
}

///|
/// Updates matching records with nested relations/rebinding in an atomic transaction on `driver`.
pub async fn ERStorage::update_with_relations(
  self : ERStorage,
  _cap : @kernel.Cap,
  driver : &@driver.DatabaseDriver,
  entity_name : String,
  match_exp : MatchExp,
  input : WriteWithRelations,
  events : Array[RecordMutationEvent],
) -> Array[Record] raise StorageError {
  let (recs, tx_events) = @driver.with_transaction(
    @kernel.Cap::mint(),
    driver,
    async fn(tx) {
      let local_events : Array[RecordMutationEvent] = []
      let updated = self.update_with_relations_in_tx(
        @kernel.Cap::mint(),
        tx,
        entity_name,
        match_exp,
        input,
        local_events,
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
