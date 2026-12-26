///|
/// Classifies why a conditional `compare_and_set_record_in_tx` matched 0 rows against
/// the current database snapshot of `record_id`.
fn ERStorage::classify_cas_mismatch(
  self : ERStorage,
  mapping : EntityMapping,
  current : Record,
  expected_state : (String, @driver.SqlValue)?,
  expected_version : (String, @driver.SqlValue)?,
  expected_fence : (String, @driver.SqlValue)?,
) -> CasUpdateOutcome raise StorageError {
  match expected_state {
    Some((prop, exp_val)) => {
      let col = require_column(mapping, prop)
      let norm_exp = self.normalize_local_literal(col, exp_val)
      let actual = current.get(prop).unwrap_or(@driver.SqlValue::Null)
      if actual != norm_exp {
        return CasUpdateOutcome::StateMismatch(actual~)
      }
    }
    None => ()
  }
  match expected_version {
    Some((prop, exp_val)) => {
      let col = require_column(mapping, prop)
      let norm_exp = self.normalize_local_literal(col, exp_val)
      let actual = current.get(prop).unwrap_or(@driver.SqlValue::Null)
      if actual != norm_exp {
        return CasUpdateOutcome::VersionMismatch(actual~)
      }
    }
    None => ()
  }
  match expected_fence {
    Some((prop, exp_val)) => {
      let col = require_column(mapping, prop)
      let norm_exp = self.normalize_local_literal(col, exp_val)
      let actual = current.get(prop).unwrap_or(@driver.SqlValue::Null)
      if actual != norm_exp {
        return CasUpdateOutcome::FenceMismatch(actual~)
      }
    }
    None => ()
  }
  CasUpdateOutcome::NotFound
}

///|
fn build_cas_match_exp(
  record_id : String,
  view_match_opt : MatchExp?,
  expected_state : (String, @driver.SqlValue)?,
  expected_version : (String, @driver.SqlValue)?,
  expected_fence : (String, @driver.SqlValue)?,
) -> MatchExp {
  let mut cond = MatchExp::Eq("id", @driver.SqlValue::Text(record_id))
  match view_match_opt {
    Some(vm) => cond = MatchExp::And(vm, cond)
    None => ()
  }
  match expected_state {
    Some((prop, val)) => cond = MatchExp::And(cond, MatchExp::Eq(prop, val))
    None => ()
  }
  match expected_version {
    Some((prop, val)) => cond = MatchExp::And(cond, MatchExp::Eq(prop, val))
    None => ()
  }
  match expected_fence {
    Some((prop, val)) => cond = MatchExp::And(cond, MatchExp::Eq(prop, val))
    None => ()
  }
  cond
}

///|
/// Atomically updates a single record in-place conditioned on optional `expected_state`,
/// `expected_version`, and `expected_fence` guards using a single database-level
/// `UPDATE ... WHERE id = $1 AND ... RETURNING ...` statement.
///
/// - When the conditional update hits 1 row, emits a single consolidated multi-column
///   `Update` mutation event (plus view diffs) and returns `CasUpdateOutcome::Applied(Record)`.
/// - When 0 rows match, performs a single-row re-select to distinguish `NotFound`,
///   `StateMismatch(actual~)`, `VersionMismatch(actual~)`, and `FenceMismatch(actual~)`.
pub async fn ERStorage::compare_and_set_record_in_tx(
  self : ERStorage,
  _cap : @kernel.Cap,
  tx : &@driver.TransactionConn,
  entity_name : String,
  record_id : String,
  patch : Map[String, @driver.SqlValue],
  events : Array[RecordMutationEvent],
  expected_state~ : (String, @driver.SqlValue)? = None,
  expected_version~ : (String, @driver.SqlValue)? = None,
  expected_fence~ : (String, @driver.SqlValue)? = None,
  old_record_policy~ : UpdateOldRecordPolicy = UpdateOldRecordPolicy::PlanDriven,
) -> CasUpdateOutcome raise StorageError {
  self.noting_blobs(tx, events, async fn() raise StorageError {
    self.compare_and_set_record_in_tx_inner(
      tx,
      entity_name,
      record_id,
      patch,
      events,
      expected_state~,
      expected_version~,
      expected_fence~,
      old_record_policy~,
    )
  }) catch {
    err => raise self.sanitize_write_error(entity_name, patch, err)
  }
}

///|
async fn ERStorage::compare_and_set_record_in_tx_inner(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  entity_name : String,
  record_id : String,
  patch : Map[String, @driver.SqlValue],
  events : Array[RecordMutationEvent],
  expected_state~ : (String, @driver.SqlValue)? = None,
  expected_version~ : (String, @driver.SqlValue)? = None,
  expected_fence~ : (String, @driver.SqlValue)? = None,
  old_record_policy~ : UpdateOldRecordPolicy = UpdateOldRecordPolicy::PlanDriven,
) -> CasUpdateOutcome raise StorageError {
  let (mapping, view_match_opt) = self.resolve_entity_target(entity_name)
  let base_entity_name = mapping.entity_name
  let patch_keys : Array[String] = []
  patch.each(fn(k, _v) { patch_keys.push(k) })
  if patch_keys.length() == 0 {
    raise StorageError::InvalidRecord(
      "compare_and_set_record_in_tx requires non-empty patch on entity " +
      entity_name,
    )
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
  match expected_state {
    Some((prop, _)) => {
      let _ = require_column(mapping, prop)
    }
    None => ()
  }
  match expected_version {
    Some((prop, _)) => {
      let _ = require_column(mapping, prop)
    }
    None => ()
  }
  match expected_fence {
    Some((prop, _)) => {
      let _ = require_column(mapping, prop)
    }
    None => ()
  }

  let patch = self.offload_external_blob_fields(
    tx,
    entity_name,
    base_entity_name,
    mapping.columns,
    patch,
  )

  let exec_plan = self.resolve_update_execution_plan(
    entity_name, mapping, target_input_opt, patch_keys, old_record_policy,
  )
  let cas_match = build_cas_match_exp(
    record_id, view_match_opt, expected_state, expected_version, expected_fence,
  )
  let returning_sql = compile_returning_columns_sql(self.dialect, mapping)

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
              id=record_id,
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
      let root_alias = "t0"
      let (where_sql, _) = self.compile_match_exp_with_alias(
        mapping, cas_match, root_alias, params, 1,
      )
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
      if rows.length() > 0 {
        let new_rec = Record::new(
          fields=self.decode_row_to_fields(mapping.column_by_property, rows[0]),
        )
        self.push_mutation_event(
          events,
          RecordMutationEvent::new(
            kind=@core.MutationEventKind::Update,
            record_name=base_entity_name,
            record_id~,
            record=Some(new_rec.clone()),
            old_record=None,
            changed_keys=ordered_patch_keys,
          ),
        )
        return CasUpdateOutcome::Applied(new_rec)
      }
      match
        self.find_one_in_tx(
          tx,
          entity_name,
          MatchExp::Eq("id", @driver.SqlValue::Text(record_id)),
        ) {
        None => CasUpdateOutcome::NotFound
        Some(current) =>
          self.classify_cas_mismatch(
            mapping, current, expected_state, expected_version, expected_fence,
          )
      }
    }
    _ => {
      // Acquire FOR UPDATE row lock on PostgreSQL so ReadCommitted concurrent CAS races
      // observe the latest committed state before view checks and conditional UPDATE.
      let existing_opt = self.find_one_in_tx(
        tx,
        entity_name,
        MatchExp::Eq("id", @driver.SqlValue::Text(record_id)),
        lock_mode=Some(RowLockMode::ForUpdate),
      )
      let old_rec = match existing_opt {
        None => return CasUpdateOutcome::NotFound
        Some(r) => r
      }
      match
        self.classify_cas_mismatch(
          mapping, old_rec, expected_state, expected_version, expected_fence,
        ) {
        CasUpdateOutcome::NotFound => ()
        mismatch => return mismatch
      }
      self.validate_matched_entity_rows_anti_pollution(
        mapping,
        [old_rec],
        patch,
        [],
      )
      let ledger = MembershipLedger::new()
      let local_before_map : Map[String, Record] = Map([])
      local_before_map.set(record_id, old_rec)
      let before_checks = self.collect_entity_trigger_checks_in_tx(
        tx,
        base_entity_name,
        [record_id],
        Some(patch_keys),
        include_self_stay=true,
        local_before_records=Some(local_before_map),
      )
      let (fk_transitions, fk_endpoint_checks) = self.collect_inline_fk_transition_checks_in_tx(
        tx,
        base_entity_name,
        [old_rec],
        patch,
      )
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
              id=record_id,
            )
            let new_val = self.decode_value_for_column(col, db_val)
            params.push(db_val)
            set_clauses.push(
              self.dialect.quote_identifier(col.column_name) +
              " = " +
              self.dialect.placeholder(params.length()),
            )
            let old_val = old_rec.get(k).unwrap_or(@driver.SqlValue::Null)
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
      let (where_sql, _) = self.compile_match_exp_with_alias(
        mapping, cas_match, root_alias, params, 1,
      )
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
            new_rec_candidate.fields,
          )
      }
      if rows.length() == 0 {
        match
          self.find_one_in_tx(
            tx,
            entity_name,
            MatchExp::Eq("id", @driver.SqlValue::Text(record_id)),
          ) {
          None => return CasUpdateOutcome::NotFound
          Some(current) =>
            return self.classify_cas_mismatch(
              mapping, current, expected_state, expected_version, expected_fence,
            )
        }
      }
      let new_rec = Record::new(
        fields=self.decode_row_to_fields(mapping.column_by_property, rows[0]),
      )
      self.push_mutation_event(
        events,
        RecordMutationEvent::new(
          kind=@core.MutationEventKind::Update,
          record_name=base_entity_name,
          record_id~,
          record=Some(new_rec.clone()),
          old_record=Some(old_rec.clone()),
          changed_keys~,
        ),
      )
      let direct_entity_updates : Map[
        String,
        (String, Record, Record, Array[String]),
      ] = Map([])
      if changed_keys.length() > 0 {
        direct_entity_updates.set(
          record_id,
          (base_entity_name, old_rec.clone(), new_rec.clone(), changed_keys),
        )
      }
      let local_after_map : Map[String, Record] = Map([])
      local_after_map.set(record_id, new_rec)
      self.settle_before_view_checks_in_tx(
        tx,
        before_checks,
        events,
        ledger,
        direct_entity_updates~,
        local_after_records=Some(local_after_map),
      )
      self.settle_inline_fk_transitions_in_tx(
        tx, fk_transitions, events, ledger,
      )
      self.settle_before_view_checks_in_tx(
        tx, fk_endpoint_checks, events, ledger,
      )
      CasUpdateOutcome::Applied(new_rec)
    }
  }
}

///|
/// Non-transactional convenience wrapper around `compare_and_set_record_in_tx`.
pub async fn ERStorage::compare_and_set_record(
  self : ERStorage,
  _cap : @kernel.Cap,
  driver : &@driver.DatabaseDriver,
  entity_name : String,
  record_id : String,
  patch : Map[String, @driver.SqlValue],
  events : Array[RecordMutationEvent],
  expected_state~ : (String, @driver.SqlValue)? = None,
  expected_version~ : (String, @driver.SqlValue)? = None,
  expected_fence~ : (String, @driver.SqlValue)? = None,
  old_record_policy~ : UpdateOldRecordPolicy = UpdateOldRecordPolicy::PlanDriven,
) -> CasUpdateOutcome raise StorageError {
  let (outcome, tx_events) = @driver.with_transaction(
    @kernel.Cap::mint(),
    driver,
    async fn(tx) {
      let local_events : Array[RecordMutationEvent] = []
      let out = self.compare_and_set_record_in_tx(
        @kernel.Cap::mint(),
        tx,
        entity_name,
        record_id,
        patch,
        local_events,
        expected_state~,
        expected_version~,
        expected_fence~,
        old_record_policy~,
      )
      (out, local_events)
    },
  ) catch {
    err => raise lift_driver_or_storage_error(err)
  }
  for ev in tx_events {
    events.push(ev)
  }
  outcome
}

///|
/// Atomically updates attached properties of a single join-table relation link
/// conditioned on optional `expected_state`, `expected_version`, and `expected_fence`
/// guards using a single database-level `UPDATE <rel_table> SET ... WHERE id = $1 AND ... RETURNING ...`.
pub async fn ERStorage::compare_and_set_relation_in_tx(
  self : ERStorage,
  _cap : @kernel.Cap,
  tx : &@driver.TransactionConn,
  relation_name : String,
  link_id : String,
  patch : Map[String, @driver.SqlValue],
  events : Array[RecordMutationEvent],
  expected_state~ : (String, @driver.SqlValue)? = None,
  expected_version~ : (String, @driver.SqlValue)? = None,
  expected_fence~ : (String, @driver.SqlValue)? = None,
) -> CasUpdateOutcome raise StorageError {
  self.noting_blobs(tx, events, async fn() raise StorageError {
    self.compare_and_set_relation_in_tx_inner(
      tx,
      relation_name,
      link_id,
      patch,
      events,
      expected_state~,
      expected_version~,
      expected_fence~,
    )
  }) catch {
    err => raise self.sanitize_write_error(relation_name, patch, err)
  }
}

///|
async fn ERStorage::compare_and_set_relation_in_tx_inner(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  relation_name : String,
  link_id : String,
  patch : Map[String, @driver.SqlValue],
  events : Array[RecordMutationEvent],
  expected_state~ : (String, @driver.SqlValue)? = None,
  expected_version~ : (String, @driver.SqlValue)? = None,
  expected_fence~ : (String, @driver.SqlValue)? = None,
) -> CasUpdateOutcome raise StorageError {
  let (rel, _) = self.resolve_relation_target(relation_name)
  let base_rel_name = rel.relation_name
  if patch.length() == 0 {
    raise StorageError::InvalidRecord(
      "compare_and_set_relation_in_tx requires non-empty patch on relation " +
      relation_name,
    )
  }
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
      raise StorageError::InvalidQuery(
        "relation '" +
        relation_name +
        "' has no updatable attached properties for compare_and_set_relation_in_tx",
      )
  }
  match expected_state {
    Some((prop, _)) => {
      let _ = require_column(rel_mapping, prop)
    }
    None => ()
  }
  match expected_version {
    Some((prop, _)) => {
      let _ = require_column(rel_mapping, prop)
    }
    None => ()
  }
  match expected_fence {
    Some((prop, _)) => {
      let _ = require_column(rel_mapping, prop)
    }
    None => ()
  }
  let patch = self.offload_external_blob_fields(
    tx,
    relation_name,
    base_rel_name,
    rel.columns,
    patch,
  )

  // Acquire FOR UPDATE row lock on PostgreSQL so ReadCommitted concurrent CAS races
  // observe the latest committed relation row before view checks and conditional UPDATE.
  let existing_opt = self.find_first_relation_by_fields_in_tx(
    tx,
    relation_name,
    [("id", @driver.SqlValue::Text(link_id))],
    lock_mode=Some(RowLockMode::ForUpdate),
  )
  let old_rec = match existing_opt {
    None => return CasUpdateOutcome::NotFound
    Some(r) => r
  }
  match
    self.classify_cas_mismatch(
      rel_mapping, old_rec, expected_state, expected_version, expected_fence,
    ) {
    CasUpdateOutcome::NotFound => ()
    mismatch => return mismatch
  }
  if rel.has_discriminator {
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
  let ledger = MembershipLedger::new()
  let before_map : Map[String, Record] = Map([])
  before_map.set(link_id, old_rec)
  let src_ids : Array[String] = []
  let tgt_ids : Array[String] = []
  match old_rec.get("source_id") {
    Some(@driver.SqlValue::Text(sid)) => append_unique_str(src_ids, sid)
    _ => ()
  }
  match old_rec.get("target_id") {
    Some(@driver.SqlValue::Text(tid)) => append_unique_str(tgt_ids, tid)
    _ => ()
  }
  let direct_rel_checks = self.collect_direct_join_rel_view_checks_in_tx(
    tx,
    rel,
    [link_id],
    before_map,
  )
  let before_ep_checks = self.collect_link_endpoint_checks_in_tx(
    tx, rel, src_ids, tgt_ids,
  )

  let set_clauses : Array[String] = []
  let params : Array[@driver.SqlValue] = []
  let new_rec_candidate = old_rec.clone()
  let changed_keys : Array[String] = []
  for col in rel.columns {
    let k = col.property_name
    match patch.get(k) {
      Some(raw_val) => {
        let db_val = self.encode_value_for_column(
          col,
          raw_val,
          of=relation_name,
          id=link_id,
        )
        let new_val = self.decode_value_for_column(col, db_val)
        params.push(db_val)
        set_clauses.push(
          self.dialect.quote_identifier(col.column_name) +
          " = " +
          self.dialect.placeholder(params.length()),
        )
        let old_val = old_rec.get(k).unwrap_or(@driver.SqlValue::Null)
        if old_val != new_val {
          changed_keys.push(k)
        }
        new_rec_candidate.fields.set(k, new_val)
      }
      None => ()
    }
  }
  validate_check_constraints_for_row(
    base_rel_name,
    rel.managed_constraints,
    new_rec_candidate.fields,
  )
  let cas_match = build_cas_match_exp(
    link_id,
    None,
    expected_state,
    expected_version,
    expected_fence,
  )
  let returning_sql = compile_returning_columns_sql(self.dialect, rel_mapping)
  let root_alias = "t0"
  let (where_sql, _) = self.compile_match_exp_with_alias(
    rel_mapping, cas_match, root_alias, params, 1,
  )
  let sql = "UPDATE " +
    self.dialect.quote_identifier(rel_mapping.table_name) +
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
        base_rel_name,
        rel.managed_constraints,
        err,
        new_rec_candidate.fields,
      )
  }
  if rows.length() == 0 {
    match self.find_relation_by_id_in_tx(tx, relation_name, link_id) {
      None => return CasUpdateOutcome::NotFound
      Some(current) =>
        return self.classify_cas_mismatch(
          rel_mapping, current, expected_state, expected_version, expected_fence,
        )
    }
  }
  let new_rec = Record::new(
    fields=self.decode_row_to_fields(rel.column_by_property, rows[0]),
  )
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
  let direct_rel_updates : Map[String, (String, Record, Record, Array[String])] = Map([],
  )
  if changed_keys.length() > 0 {
    direct_rel_updates.set(
      link_id,
      (base_rel_name, old_rec.clone(), new_rec.clone(), changed_keys),
    )
  }
  self.settle_before_view_checks_in_tx(
    tx,
    direct_rel_checks,
    events,
    ledger,
    direct_rel_updates~,
  )
  self.settle_before_view_checks_in_tx(tx, before_ep_checks, events, ledger)
  CasUpdateOutcome::Applied(new_rec)
}

///|
/// Non-transactional convenience wrapper around `compare_and_set_relation_in_tx`.
pub async fn ERStorage::compare_and_set_relation(
  self : ERStorage,
  _cap : @kernel.Cap,
  driver : &@driver.DatabaseDriver,
  relation_name : String,
  link_id : String,
  patch : Map[String, @driver.SqlValue],
  events : Array[RecordMutationEvent],
  expected_state~ : (String, @driver.SqlValue)? = None,
  expected_version~ : (String, @driver.SqlValue)? = None,
  expected_fence~ : (String, @driver.SqlValue)? = None,
) -> CasUpdateOutcome raise StorageError {
  let (outcome, tx_events) = @driver.with_transaction(
    @kernel.Cap::mint(),
    driver,
    async fn(tx) {
      let local_events : Array[RecordMutationEvent] = []
      let out = self.compare_and_set_relation_in_tx(
        @kernel.Cap::mint(),
        tx,
        relation_name,
        link_id,
        patch,
        local_events,
        expected_state~,
        expected_version~,
        expected_fence~,
      )
      (out, local_events)
    },
  ) catch {
    err => raise lift_driver_or_storage_error(err)
  }
  for ev in tx_events {
    events.push(ev)
  }
  outcome
}

///|
/// Atomically upserts an entity record by natural `key_properties` backed by a physical unique index:
/// - Executes `INSERT ... ON CONFLICT (<key_cols>) DO NOTHING RETURNING ...`.
/// - On insert (`rows.length() == 1`): emits `Create` (plus view events) and returns `UpsertOutcome::Inserted`.
/// - On conflict (`rows.length() == 0`): re-selects the existing row with `FOR UPDATE` on PostgreSQL,
///   strictly preserves its primary key `id`, and either returns `UpsertOutcome::Unchanged` (0 writes,
///   0 events) or applies an in-place `UPDATE` for changed fields and returns `UpsertOutcome::Updated`.
///
/// `insert_only_fields` are column values that apply only when this call inserts the row: they are
/// part of the inserted row and of its `Create` event (for a key present in both maps, the
/// insert-only value is the one inserted), and they never enter the conflict branch, whose update
/// patch is built from `fields` alone.
pub async fn ERStorage::upsert_by_key_in_tx(
  self : ERStorage,
  _cap : @kernel.Cap,
  tx : &@driver.TransactionConn,
  entity_name : String,
  key_properties : Array[String],
  fields : Map[String, @driver.SqlValue],
  events : Array[RecordMutationEvent],
  insert_only_fields~ : Map[String, @driver.SqlValue] = Map([]),
) -> UpsertOutcome raise StorageError {
  self.noting_blobs(tx, events, async fn() raise StorageError {
    self.upsert_by_key_in_tx_inner(
      tx, entity_name, key_properties, fields, insert_only_fields, events,
    )
  }) catch {
    err =>
      raise self.sanitize_write_error(
        entity_name,
        overlay_fields(fields, insert_only_fields),
        err,
      )
  }
}

///|
/// `base` with every entry of `overlay` set on top of it; `base` itself is not mutated.
fn overlay_fields(
  base : Map[String, @driver.SqlValue],
  overlay : Map[String, @driver.SqlValue],
) -> Map[String, @driver.SqlValue] {
  if overlay.is_empty() {
    return base
  }
  let out = base.copy()
  overlay.each(fn(k, v) { out.set(k, v) })
  out
}

///|
async fn ERStorage::upsert_by_key_in_tx_inner(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  entity_name : String,
  key_properties : Array[String],
  caller_fields : Map[String, @driver.SqlValue],
  insert_only_fields : Map[String, @driver.SqlValue],
  events : Array[RecordMutationEvent],
) -> UpsertOutcome raise StorageError {
  if key_properties.length() == 0 {
    raise StorageError::InvalidQuery(
      "upsert_by_key_in_tx requires non-empty key_properties on entity " +
      entity_name,
    )
  }
  if self.table_map.is_abstract_entity(entity_name) {
    raise StorageError::InvalidRecord(
      "cannot directly upsert record on merged (abstract) entity '" +
      entity_name +
      "'; upsert via a concrete input entity instead",
    )
  }
  let merged_input_opt = self.table_map.get_merged_entity_input(entity_name)
  let mapping = match merged_input_opt {
    Some(inp) => self.require_entity(inp.physical_base_name)
    None => {
      match self.table_map.get_view(entity_name) {
        Some(v) if v.is_entity_view() =>
          raise StorageError::InvalidRecord(
            "cannot directly upsert record on filtered entity '" +
            entity_name +
            "'; upsert on base entity '" +
            v.resolved_base_name +
            "' instead",
          )
        _ => ()
      }
      self.require_entity(entity_name)
    }
  }
  let phys_entity_name = mapping.entity_name
  // The inserted row: the caller's fields with the insert-only values on top.
  let fields = overlay_fields(caller_fields, insert_only_fields)
  let supplied_keys : Array[String] = []
  fields.each(fn(k, _v) { supplied_keys.push(k) })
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
  let key_cols : Array[String] = []
  for kp in key_properties {
    let col = require_column(mapping, kp)
    key_cols.push(col.column_name)
  }

  let caller_fields = self.offload_external_blob_fields(
    tx,
    entity_name,
    phys_entity_name,
    mapping.columns,
    caller_fields,
  )
  let fields = if insert_only_fields.is_empty() {
    caller_fields
  } else {
    overlay_fields(
      caller_fields,
      self.offload_external_blob_fields(
        tx,
        entity_name,
        phys_entity_name,
        mapping.columns,
        insert_only_fields,
      ),
    )
  }

  let (record_id, has_explicit_id) = match fields.get("id") {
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

  let insert_cols : Array[String] = []
  let placeholders : Array[String] = []
  let params : Array[@driver.SqlValue] = []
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
      match fields.get(col.property_name) {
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
  for kp in key_properties {
    match stored_fields.get(kp) {
      None | Some(@driver.SqlValue::Null) =>
        raise StorageError::InvalidRecord(
          "upsert natural key property '" +
          kp +
          "' must not be null on " +
          entity_name,
        )
      Some(_) => ()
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

  let ledger = MembershipLedger::new()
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

  let qkey_cols = key_cols.map(fn(c) { self.dialect.quote_identifier(c) })
  let returning_sql = compile_returning_columns_sql(self.dialect, mapping)
  let sql = "INSERT INTO " +
    self.dialect.quote_identifier(mapping.table_name) +
    " (" +
    insert_cols.join(", ") +
    ") VALUES (" +
    placeholders.join(", ") +
    ") ON CONFLICT (" +
    qkey_cols.join(", ") +
    ") DO NOTHING RETURNING " +
    returning_sql
  validate_compiled_sql(self.dialect, sql, params)
  let rows = tx.query(sql, params) catch {
    err =>
      raise classify_managed_write_error(
        self.dialect,
        phys_entity_name,
        mapping.managed_constraints,
        err,
        stored_fields,
      )
  }
  if rows.length() > 0 {
    if has_explicit_id {
      self.observe_explicit_id_in_tx(tx, record_id)
    }
    let created = Record::new(
      fields=self.decode_row_to_fields(mapping.column_by_property, rows[0]),
    )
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
    return UpsertOutcome::Inserted(created)
  }

  // Conflict on natural key: re-select with FOR UPDATE on PostgreSQL and preserve primary key `id`.
  let mut key_match = MatchExp::All
  for i = 0; i < key_properties.length(); i = i + 1 {
    let kp = key_properties[i]
    let kv = stored_fields.get(kp).unwrap_or(@driver.SqlValue::Null)
    let atom = MatchExp::Eq(kp, kv)
    key_match = if i == 0 { atom } else { MatchExp::And(key_match, atom) }
  }
  let existing = match
    self.find_one_in_tx(
      tx,
      entity_name,
      key_match,
      lock_mode=Some(RowLockMode::ForUpdate),
    ) {
    Some(r) => r
    None =>
      raise StorageError::InvalidRecord(
        "upsert_by_key_in_tx conflict did not find existing record for " +
        entity_name,
      )
  }
  let existing_id = match existing.id() {
    Some(id) => id
    None =>
      raise StorageError::InvalidRecord(
        "existing record missing id during upsert on " + entity_name,
      )
  }
  let update_patch : Map[String, @driver.SqlValue] = Map([])
  for col in mapping.columns {
    let k = col.property_name
    if k == "id" || (mapping.has_discriminator && k == merged_type_column_name) {
      continue
    }
    // Only the caller's own fields update an existing row; insert-only values never do.
    match caller_fields.get(k) {
      Some(raw_val) => {
        let new_val = if insert_only_fields.contains(k) {
          // The inserted row carried the insert-only value for this key.
          self.decode_value_for_column(
            col,
            self.encode_value_for_column(
              col,
              raw_val,
              of=entity_name,
              id=existing_id,
            ),
          )
        } else {
          stored_fields.get(k).unwrap_or(@driver.SqlValue::Null)
        }
        let old_val = existing.get(k).unwrap_or(@driver.SqlValue::Null)
        if old_val != new_val {
          update_patch.set(k, raw_val)
        }
      }
      None => ()
    }
  }
  if update_patch.length() == 0 {
    return UpsertOutcome::Unchanged(existing)
  }
  let updated = self.update_in_tx_with_ledger(
    tx,
    entity_name,
    MatchExp::Eq("id", @driver.SqlValue::Text(existing_id)),
    update_patch,
    events,
    ledger,
    old_record_policy=UpdateOldRecordPolicy::FullSnapshot,
  )
  if updated.length() > 0 {
    UpsertOutcome::Updated(updated[0])
  } else {
    UpsertOutcome::Unchanged(existing)
  }
}

///|
/// Idempotently ensures a record exists for unique `key_properties` inside `tx`.
/// Executes `INSERT INTO <table> (...) VALUES (...) ON CONFLICT (<key_cols>) DO NOTHING RETURNING *`.
/// - When newly inserted: emits `Create` (plus creation view events) into `events` and
///   returns `(created_record, true)`.
/// - On unique conflict: re-selects the existing record with `RowLockMode::ForUpdate` on
///   PostgreSQL (without mutating its fields or emitting any event) and returns
///   `(existing_record, false)`.
pub async fn ERStorage::ensure_record_by_key_in_tx(
  self : ERStorage,
  _cap : @kernel.Cap,
  tx : &@driver.TransactionConn,
  entity_name : String,
  key_properties : Array[String],
  fields : Map[String, @driver.SqlValue],
  events : Array[RecordMutationEvent],
) -> (Record, Bool) raise StorageError {
  self.noting_blobs(tx, events, async fn() raise StorageError {
    self.ensure_record_by_key_in_tx_inner(
      tx, entity_name, key_properties, fields, events,
    )
  }) catch {
    err => raise self.sanitize_write_error(entity_name, fields, err)
  }
}

///|
async fn ERStorage::ensure_record_by_key_in_tx_inner(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  entity_name : String,
  key_properties : Array[String],
  fields : Map[String, @driver.SqlValue],
  events : Array[RecordMutationEvent],
) -> (Record, Bool) raise StorageError {
  if key_properties.length() == 0 {
    raise StorageError::InvalidQuery(
      "ensure_record_by_key_in_tx requires non-empty key_properties on entity " +
      entity_name,
    )
  }
  if self.table_map.is_abstract_entity(entity_name) {
    raise StorageError::InvalidRecord(
      "cannot directly create record on merged (abstract) entity '" +
      entity_name +
      "'",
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
            "'",
          )
        _ => ()
      }
      self.require_entity(entity_name)
    }
  }
  let phys_entity_name = mapping.entity_name
  let supplied_keys : Array[String] = []
  fields.each(fn(k, _v) { supplied_keys.push(k) })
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
  let key_cols : Array[String] = []
  for kp in key_properties {
    let col = require_column(mapping, kp)
    key_cols.push(col.column_name)
  }

  let fields = self.offload_external_blob_fields(
    tx,
    entity_name,
    phys_entity_name,
    mapping.columns,
    fields,
  )

  let qkey_cols = key_cols.map(fn(c) { self.dialect.quote_identifier(c) })
  let returning_sql = compile_returning_columns_sql(self.dialect, mapping)

  for attempt = 0; attempt < 2; attempt = attempt + 1 {
    ignore(attempt)
    let (record_id, has_explicit_id) = match fields.get("id") {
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

    let insert_cols : Array[String] = []
    let placeholders : Array[String] = []
    let params : Array[@driver.SqlValue] = []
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
        match fields.get(col.property_name) {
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
    for kp in key_properties {
      match stored_fields.get(kp) {
        None | Some(@driver.SqlValue::Null) =>
          raise StorageError::InvalidRecord(
            "ensure key property '" +
            kp +
            "' must not be null on " +
            entity_name,
          )
        Some(_) => ()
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

    let ledger = MembershipLedger::new()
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

    let sql = "INSERT INTO " +
      self.dialect.quote_identifier(mapping.table_name) +
      " (" +
      insert_cols.join(", ") +
      ") VALUES (" +
      placeholders.join(", ") +
      ") ON CONFLICT (" +
      qkey_cols.join(", ") +
      ") DO NOTHING RETURNING " +
      returning_sql
    validate_compiled_sql(self.dialect, sql, params)
    let rows = tx.query(sql, params) catch {
      err =>
        raise classify_managed_write_error(
          self.dialect,
          phys_entity_name,
          mapping.managed_constraints,
          err,
          stored_fields,
        )
    }
    if rows.length() > 0 {
      if has_explicit_id {
        self.observe_explicit_id_in_tx(tx, record_id)
      }
      let created = Record::new(
        fields=self.decode_row_to_fields(mapping.column_by_property, rows[0]),
      )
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
      return (created, true)
    }

    // Conflict on unique key: re-select with FOR UPDATE on PostgreSQL
    let mut key_match = MatchExp::All
    for i = 0; i < key_properties.length(); i = i + 1 {
      let kp = key_properties[i]
      let kv = stored_fields.get(kp).unwrap_or(@driver.SqlValue::Null)
      let atom = MatchExp::Eq(kp, kv)
      key_match = if i == 0 { atom } else { MatchExp::And(key_match, atom) }
    }
    match
      self.find_one_in_tx(
        tx,
        entity_name,
        key_match,
        lock_mode=Some(RowLockMode::ForUpdate),
      ) {
      Some(existing) => return (existing, false)
      None => ()
    }
  }
  raise StorageError::Driver(
    @driver.DriverError::RetryableConflict(
      sqlstate=Some("40001"),
      message="ensure_record_by_key_in_tx conflict raced with concurrent delete on " +
        entity_name,
    ),
  )
}

///|
/// Non-transactional convenience wrapper around `upsert_by_key_in_tx`.
pub async fn ERStorage::upsert_by_key(
  self : ERStorage,
  _cap : @kernel.Cap,
  driver : &@driver.DatabaseDriver,
  entity_name : String,
  key_properties : Array[String],
  fields : Map[String, @driver.SqlValue],
  events : Array[RecordMutationEvent],
) -> UpsertOutcome raise StorageError {
  let (outcome, tx_events) = @driver.with_transaction(
    @kernel.Cap::mint(),
    driver,
    async fn(tx) {
      let local_events : Array[RecordMutationEvent] = []
      let out = self.upsert_by_key_in_tx(
        @kernel.Cap::mint(),
        tx,
        entity_name,
        key_properties,
        fields,
        local_events,
      )
      (out, local_events)
    },
  ) catch {
    err => raise lift_driver_or_storage_error(err)
  }
  for ev in tx_events {
    events.push(ev)
  }
  outcome
}

///|
fn ERStorage::encode_delta_assignment_sql(
  self : ERStorage,
  col : ColumnMapping,
  raw_delta : @driver.SqlValue,
  params : Array[@driver.SqlValue],
) -> String raise StorageError {
  if raw_delta.is_null() {
    raise StorageError::InvalidRecord(
      "atomic_delta_in_tx delta for '" +
      col.property_name +
      "' must not be null",
    )
  }
  let qcol = self.dialect.quote_identifier(col.column_name)
  match col.logical_kind {
    ColumnLogicalKind::Int => {
      let delta_i64 = match raw_delta {
        @driver.SqlValue::Int(i) => i
        _ =>
          raise StorageError::InvalidRecord(
            "atomic_delta_in_tx requires Int delta for Int column '" +
            col.property_name +
            "'",
          )
      }
      qcol +
      " = " +
      sum_sql(
        self.dialect,
        "COALESCE(" + qcol + ", 0)",
        Int(delta_i64),
        params,
        pg_type="bigint",
        gives=Int,
      )
    }
    ColumnLogicalKind::Float => {
      let delta_f = match raw_delta {
        @driver.SqlValue::Float(f) => f
        @driver.SqlValue::Int(i) => i.to_double()
        _ =>
          raise StorageError::InvalidRecord(
            "atomic_delta_in_tx requires Float or Int delta for Float column '" +
            col.property_name +
            "'",
          )
      }
      if delta_f.is_nan() || delta_f.is_inf() {
        raise StorageError::InvalidRecord(
          "atomic_delta_in_tx delta for '" +
          col.property_name +
          "' must be finite",
        )
      }
      qcol +
      " = " +
      sum_sql(
        self.dialect,
        "COALESCE(" + qcol + ", 0.0)",
        Float(delta_f),
        params,
        pg_type="double precision",
        gives=Float,
      )
    }
    ColumnLogicalKind::Decimal(precision~, scale~) => {
      let db_delta = encode_decimal_for_column(
        self.dialect,
        raw_delta,
        precision,
        scale,
      )
      params.push(db_delta)
      let ph = self.dialect.placeholder(params.length())
      match self.dialect {
        @driver.Dialect::Postgres =>
          qcol + " = COALESCE(" + qcol + ", 0) + " + ph + "::numeric"
        @driver.Dialect::Sqlite => qcol + " = COALESCE(" + qcol + ", 0) + " + ph
      }
    }
    _ =>
      raise StorageError::InvalidQuery(
        "atomic_delta_in_tx only supports Int, Float, or Decimal columns, got '" +
        col.property_name +
        "'",
      )
  }
}

///|
/// The sum is not shown: less the delta it is what the column held, which may be secret.
fn validate_returned_decimal_precisions(
  mapping : EntityMapping,
  delta_keys : Array[String],
  rec : Record,
) -> Unit raise StorageError {
  for k in delta_keys {
    match mapping.column_by_property.get(k) {
      Some(col) =>
        match col.logical_kind {
          ColumnLogicalKind::Decimal(precision~, scale~) =>
            match rec.get(k) {
              Some(@driver.SqlValue::Decimal(d)) =>
                if !d.fits_precision(precision, scale) {
                  raise StorageError::InvalidRecord(
                    "atomic_delta_in_tx result overflows Decimal(" +
                    precision.to_string() +
                    ", " +
                    scale.to_string() +
                    ") on column '" +
                    k +
                    "'",
                  )
                }
              _ => ()
            }
          _ => ()
        }
      None => ()
    }
  }
}

///|
/// Atomically applies parameterized SQL additive deltas (`SET col = COALESCE(col, 0) + $delta`)
/// to matching records inside an active transaction, returning updated records via `RETURNING`.
/// Supports `Int`, `Float`, and exact `Decimal(precision, scale)` (scaled 64-bit integer delta on
/// SQLite and `NUMERIC` delta on PostgreSQL), enforcing database `CHECK`/`UNIQUE` constraints and
/// emitting accurate `Update` mutation events (and view diffs when present).
pub async fn ERStorage::atomic_delta_in_tx(
  self : ERStorage,
  _cap : @kernel.Cap,
  tx : &@driver.TransactionConn,
  entity_name : String,
  match_exp : MatchExp,
  deltas : Map[String, @driver.SqlValue],
  events : Array[RecordMutationEvent],
  old_record_policy~ : UpdateOldRecordPolicy = UpdateOldRecordPolicy::PlanDriven,
) -> Array[Record] raise StorageError {
  let (mapping, view_match_opt) = self.resolve_entity_target(entity_name)
  let base_entity_name = mapping.entity_name
  if deltas.length() == 0 {
    return []
  }
  let target_input_opt = self.table_map.resolve_merged_entity_input(entity_name)
  let supplied_keys : Array[String] = []
  deltas.each(fn(k, _v) { supplied_keys.push(k) })
  for k in supplied_keys {
    if k == "id" {
      raise StorageError::InvalidRecord(
        "cannot apply atomic delta to primary key 'id' on entity " + entity_name,
      )
    }
    if mapping.has_discriminator && k == merged_type_column_name {
      raise StorageError::InvalidRecord(
        "cannot apply atomic delta to discriminator column '" +
        merged_type_column_name +
        "' on entity '" +
        entity_name +
        "'",
      )
    }
    match mapping.identity {
      Some(ident) =>
        if ident.properties.contains(k) {
          raise StorageError::InvalidRecord(
            "cannot apply atomic delta to immutable identity property '" +
            k +
            "' on entity " +
            entity_name,
          )
        }
      None => ()
    }
    match target_input_opt {
      Some(inp) =>
        if !inp.writable_properties.contains(k) {
          raise StorageError::UnknownProperty(entity=entity_name, property=k)
        }
      None => ()
    }
    let _ = require_column(mapping, k)
  }
  if self.patch_touches_inline_fk(base_entity_name, supplied_keys) {
    raise StorageError::InvalidQuery(
      "atomic_delta_in_tx cannot target inline foreign key columns on " +
      entity_name,
    )
  }

  // Build deterministic column-ordered delta list & validate numeric types up front.
  let ordered_delta_cols : Array[(ColumnMapping, @driver.SqlValue)] = []
  let ordered_delta_keys : Array[String] = []
  for col in mapping.columns {
    match deltas.get(col.property_name) {
      Some(raw_delta) => {
        ordered_delta_cols.push((col, raw_delta))
        ordered_delta_keys.push(col.property_name)
      }
      None => ()
    }
  }

  let exec_plan = self.resolve_update_execution_plan(
    entity_name, mapping, target_input_opt, ordered_delta_keys, old_record_policy,
  )
  let returning_sql = compile_returning_columns_sql(self.dialect, mapping)

  match exec_plan {
    UpdateExecutionPlan::BlindSetUpdate => {
      let set_clauses : Array[String] = []
      let params : Array[@driver.SqlValue] = []
      for pair in ordered_delta_cols {
        set_clauses.push(
          self.encode_delta_assignment_sql(pair.0, pair.1, params),
        )
      }
      let effective_match = match view_match_opt {
        Some(vm) => MatchExp::And(vm, match_exp)
        None => match_exp
      }
      let root_alias = "t0"
      let (where_sql, _) = self.compile_match_exp_with_alias(
        mapping, effective_match, root_alias, params, 1,
      )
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
        err if is_sum_out_of_range(err) =>
          raise sum_out_of_range(
            ordered_delta_keys.join("', '") + "' of '" + entity_name,
          )
        err =>
          raise classify_managed_write_error(
            self.dialect,
            base_entity_name,
            mapping.managed_constraints,
            err,
            Map([]),
          )
      }
      let updated_records : Array[Record] = []
      for row in rows {
        let decoded = self.decode_row_to_fields(mapping.column_by_property, row)
        let rec = Record::new(fields=decoded)
        validate_returned_decimal_precisions(mapping, ordered_delta_keys, rec)
        updated_records.push(rec)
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
            changed_keys=ordered_delta_keys.copy(),
          ),
        )
      }
      return updated_records
    }
    _ => {
      // Lock matching rows with FOR UPDATE on PostgreSQL so old_record & view diffs are race-free.
      let existing = self.find_in_tx(
        tx,
        entity_name,
        match_exp~,
        lock_mode=Some(RowLockMode::ForUpdate),
      )
      if existing.length() == 0 {
        return []
      }
      self.validate_matched_entity_rows_anti_pollution(
        mapping,
        existing,
        deltas,
        [],
      )
      let existing_ids : Array[String] = []
      let old_by_id : Map[String, Record] = Map([])
      for r in existing {
        match r.id() {
          Some(id) => {
            existing_ids.push(id)
            old_by_id.set(id, r)
          }
          None => ()
        }
      }
      let ledger = MembershipLedger::new()
      let before_checks = self.collect_entity_trigger_checks_in_tx(
        tx,
        base_entity_name,
        existing_ids,
        Some(ordered_delta_keys),
        include_self_stay=true,
        local_before_records=Some(old_by_id),
      )
      let updated_records : Array[Record] = []
      let local_after_map : Map[String, Record] = Map([])
      let direct_entity_updates : Map[
        String,
        (String, Record, Record, Array[String]),
      ] = Map([])
      for id_chunk in chunk_strings(existing_ids, 200) {
        let set_clauses : Array[String] = []
        let params : Array[@driver.SqlValue] = []
        for pair in ordered_delta_cols {
          set_clauses.push(
            self.encode_delta_assignment_sql(pair.0, pair.1, params),
          )
        }
        let id_vals = id_chunk.map(fn(s) { @driver.SqlValue::Text(s) })
        let root_alias = "t0"
        let (where_sql, _) = self.compile_match_exp_with_alias(
          mapping,
          MatchExp::In("id", id_vals),
          root_alias,
          params,
          1,
        )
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
          err if is_sum_out_of_range(err) =>
            raise sum_out_of_range(
              ordered_delta_keys.join("', '") + "' of '" + entity_name,
            )
          err =>
            raise classify_managed_write_error(
              self.dialect,
              base_entity_name,
              mapping.managed_constraints,
              err,
              Map([]),
            )
        }
        for row in rows {
          let decoded = self.decode_row_to_fields(
            mapping.column_by_property,
            row,
          )
          let new_rec = Record::new(fields=decoded)
          validate_returned_decimal_precisions(
            mapping, ordered_delta_keys, new_rec,
          )
          updated_records.push(new_rec)
        }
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
        let old_rec = match old_by_id.get(rec_id) {
          Some(r) => r
          None => new_rec.clone()
        }
        let changed_keys : Array[String] = []
        for k in ordered_delta_keys {
          let ov = old_rec.get(k).unwrap_or(@driver.SqlValue::Null)
          let nv = new_rec.get(k).unwrap_or(@driver.SqlValue::Null)
          if ov != nv {
            changed_keys.push(k)
          }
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
      }
      self.settle_before_view_checks_in_tx(
        tx,
        before_checks,
        events,
        ledger,
        direct_entity_updates~,
        local_after_records=Some(local_after_map),
      )
      updated_records
    }
  }
}

///|
/// Non-transactional convenience wrapper around `atomic_delta_in_tx`.
pub async fn ERStorage::atomic_delta(
  self : ERStorage,
  _cap : @kernel.Cap,
  driver : &@driver.DatabaseDriver,
  entity_name : String,
  match_exp : MatchExp,
  deltas : Map[String, @driver.SqlValue],
  events : Array[RecordMutationEvent],
  old_record_policy~ : UpdateOldRecordPolicy = UpdateOldRecordPolicy::PlanDriven,
) -> Array[Record] raise StorageError {
  let (recs, tx_events) = @driver.with_transaction(
    @kernel.Cap::mint(),
    driver,
    async fn(tx) {
      let local_events : Array[RecordMutationEvent] = []
      let updated = self.atomic_delta_in_tx(
        @kernel.Cap::mint(),
        tx,
        entity_name,
        match_exp,
        deltas,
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
