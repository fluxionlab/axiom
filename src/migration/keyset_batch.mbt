///|
/// Default Keyset pagination batch size for atomic-mode scanning and fallback resume.
let default_migration_keyset_batch_size : Int32 = 256

///|
/// Compares two strings strictly by UTF-8 byte order (identical to Unicode codepoint order,
/// SQLite `BINARY` collation, and PostgreSQL `COLLATE "C"`).
fn utf8_codepoint_compare(a : String, b : String) -> Int32 {
  let ba = @storage.utf8_encode_string(a)
  let bb = @storage.utf8_encode_string(b)
  let na = ba.length()
  let nb = bb.length()
  let n = if na < nb { na } else { nb }
  for i = 0; i < n; i = i + 1 {
    let va = ba[i].to_int()
    let vb = bb[i].to_int()
    if va < vb {
      return -1
    }
    if va > vb {
      return 1
    }
  }
  if na < nb {
    -1
  } else if na > nb {
    1
  } else {
    0
  }
}

///|
fn decode_join_table_row_fields(
  storage : @storage.ERStorage,
  col_by_prop : Map[String, @storage.ColumnMapping],
  row : @driver.SqlRow,
) -> Map[String, @driver.SqlValue] raise MigrationError {
  let fields : Map[String, @driver.SqlValue] = Map([])
  let dialect = storage.dialect
  for i = 0; i < row.columns.length(); i = i + 1 {
    let prop = row.columns[i]
    let raw = row.values[i]
    let decoded = match col_by_prop.get(prop) {
      Some(col) =>
        if raw.is_null() {
          @driver.SqlValue::Null
        } else {
          match col.logical_kind {
            @storage.ColumnLogicalKind::Decimal(precision~, scale~) =>
              @storage.decode_decimal_for_column(dialect, raw, precision, scale) catch {
                err => raise MigrationError::Storage(err)
              }
            @storage.ColumnLogicalKind::Bool =>
              match raw {
                @driver.SqlValue::Int(0L) => @driver.SqlValue::Bool(false)
                @driver.SqlValue::Int(_) => @driver.SqlValue::Bool(true)
                other => other
              }
            @storage.ColumnLogicalKind::Custom(type_name) =>
              match storage.property_types.get(type_name) {
                Some(codec) =>
                  match codec.from_db {
                    Some(f) =>
                      f(raw, dialect) catch {
                        err => raise MigrationError::Storage(err)
                      }
                    None => raw
                  }
                None => raw
              }
            _ => raw
          }
        }
      None => raw
    }
    fields.set(prop, decoded)
  }
  fields
}

///|
/// Reads a single Keyset page (`WHERE "id" > $last_id ORDER BY "id" ASC LIMIT $batch_size`)
/// from an entity or entity view (`FilteredEntity` / `MergedEntity` / `MergedEntityInput`)
/// using `ERStorage`'s deterministic UTF-8 codepoint ordering (`COLLATE "C"` on PG, `BINARY`
/// on SQLite).
async fn fetch_entity_keyset_batch_in_tx(
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  entity_name : String,
  last_id : String?,
  batch_size : Int32,
  base_match~ : @storage.MatchExp = @storage.MatchExp::All,
  query~ : @storage.AttributeQuery = @storage.AttributeQuery::All,
) -> Array[@storage.Record] raise MigrationError {
  let eff_bs = if batch_size > 0 {
    batch_size
  } else {
    default_migration_keyset_batch_size
  }
  let effective_match = match last_id {
    None => base_match
    Some(cursor) => {
      let gt = @storage.MatchExp::Gt("id", @driver.SqlValue::Text(cursor))
      match base_match {
        @storage.MatchExp::All => gt
        other => @storage.MatchExp::And(other, gt)
      }
    }
  }
  let modifier = @storage.Modifier::new(
    order_by=[@storage.OrderBy::asc("id")],
    limit=Some(eff_bs),
  )
  storage.find_in_tx(
    tx,
    entity_name,
    match_exp=effective_match,
    query~,
    modifier=Some(modifier),
  ) catch {
    err => raise MigrationError::Storage(err)
  }
}

///|
/// Reads a single Keyset page (`ORDER BY "id" [COLLATE "C"] ASC LIMIT $batch_size`) from a
/// relation or relation view.
async fn fetch_relation_keyset_batch_in_tx(
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  relation_name : String,
  last_id : String?,
  batch_size : Int32,
) -> Array[@storage.Record] raise MigrationError {
  let eff_bs = if batch_size > 0 {
    batch_size
  } else {
    default_migration_keyset_batch_size
  }
  let tm = storage.table_map(@kernel.Cap::mint())
  let merged_input_opt = tm.get_merged_relation_input(relation_name)
  let view_opt = tm.get_view(relation_name)
  let base_rel_name = tm.resolve_base_relation_name(relation_name)
  let is_complex_view = view_opt is Some(_) && merged_input_opt is None

  if !is_complex_view {
    match tm.get_relation(base_rel_name) {
      Some(rel) =>
        match rel.layout {
          @storage.RelationLayout::JoinTable(table_name~, ..) => {
            let d = tx.dialect()
            let j = "j0"
            let qj = d.quote_identifier(j)
            let select_cols : Array[String] = []
            for c in rel.columns {
              select_cols.push(
                qj +
                "." +
                d.quote_identifier(c.column_name) +
                " AS " +
                d.quote_identifier(c.property_name),
              )
            }
            let params : Array[@driver.SqlValue] = []
            let conds : Array[String] = []
            match merged_input_opt {
              Some(mi) => {
                params.push(@driver.SqlValue::Text(mi.discriminator_value))
                conds.push(
                  qj +
                  "." +
                  d.quote_identifier(@storage.merged_type_column_name) +
                  " = " +
                  d.placeholder(params.length()),
                )
              }
              None => ()
            }
            let id_expr = collated_id_expr(d, qj)
            match last_id {
              Some(cursor) => {
                params.push(@driver.SqlValue::Text(cursor))
                conds.push(id_expr + " > " + d.placeholder(params.length()))
              }
              None => ()
            }
            let where_sql = if conds.length() == 0 {
              ""
            } else {
              " WHERE " + conds.join(" AND ")
            }
            let sql = "SELECT " +
              select_cols.join(", ") +
              " FROM " +
              d.quote_identifier(table_name) +
              " AS " +
              qj +
              where_sql +
              " ORDER BY " +
              id_expr +
              " ASC LIMIT " +
              eff_bs.to_string()
            let rows = tx.query(sql, params) catch {
              err => raise MigrationError::Driver(err)
            }
            let out : Array[@storage.Record] = []
            for row in rows {
              out.push(
                @storage.Record::new(
                  fields=decode_join_table_row_fields(
                    storage,
                    rel.column_by_property,
                    row,
                  ),
                ),
              )
            }
            return out
          }
          @storage.RelationLayout::InlineForeignKey(
            host_entity~,
            fk_property~,
            ..
          ) => {
            let host_rows = fetch_entity_keyset_batch_in_tx(
              storage,
              tx,
              host_entity,
              last_id,
              eff_bs,
              base_match=@storage.MatchExp::IsNotNull(fk_property),
              query=@storage.AttributeQuery::Fields(["id", fk_property]),
            )
            let out : Array[@storage.Record] = []
            for hr in host_rows {
              let fields : Map[String, @driver.SqlValue] = Map([])
              let hid = hr.id().unwrap_or("")
              if hid.length() > 0 {
                fields.set("id", @driver.SqlValue::Text(hid))
              }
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
              out.push(@storage.Record::new(fields~))
            }
            return out
          }
        }
      None => ()
    }
  }

  // Fallback for complex FilteredRelation views: sort in deterministic UTF-8 codepoint order
  // and slice strictly to `eff_bs` after `last_id`.
  let all_links = storage.find_relations_in_tx(tx, relation_name) catch {
    err => raise MigrationError::Storage(err)
  }
  all_links.sort_by(fn(a, b) {
    utf8_codepoint_compare(
      canonical_relation_link_id(a),
      canonical_relation_link_id(b),
    )
  })
  let out : Array[@storage.Record] = []
  for rec in all_links {
    let cid = canonical_relation_link_id(rec)
    let keep = match last_id {
      None => true
      Some(cur) => utf8_codepoint_compare(cid, cur) > 0
    }
    if keep {
      out.push(rec)
      if out.length() >= eff_bs {
        break
      }
    }
  }
  out
}

///|
/// Unified Keyset batch reader for both entities and relations; records batch statistics
/// when `stats` is provided.
async fn fetch_record_keyset_batch_in_tx(
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  record_name : String,
  last_id : String?,
  batch_size : Int32,
  base_match~ : @storage.MatchExp = @storage.MatchExp::All,
  query~ : @storage.AttributeQuery = @storage.AttributeQuery::All,
  stats~ : ExecutionStatsTracker? = None,
) -> Array[@storage.Record] raise MigrationError {
  let rows = if storage
    .table_map(@kernel.Cap::mint())
    .is_relation_or_relation_view(record_name) {
    fetch_relation_keyset_batch_in_tx(
      storage, tx, record_name, last_id, batch_size,
    )
  } else {
    fetch_entity_keyset_batch_in_tx(
      storage,
      tx,
      record_name,
      last_id,
      batch_size,
      base_match~,
      query~,
    )
  }
  record_keyset_batch_opt(stats, rows.length())
  rows
}

///|
fn extract_batch_last_id(
  rows : Array[@storage.Record],
  is_relation : Bool,
) -> String? {
  if rows.length() == 0 {
    return None
  }
  let last = rows[rows.length() - 1]
  match last.id() {
    Some(id) if id.length() > 0 => Some(id)
    _ =>
      if is_relation {
        let cid = canonical_relation_link_id(last)
        if cid.length() > 0 {
          Some(cid)
        } else {
          None
        }
      } else {
        None
      }
  }
}

///|
fn check_recompute_batch_fault_opt(
  injector : MigrationFaultInjector?,
  batch_index : Int32,
) -> Unit raise MigrationError {
  match injector {
    Some(inj) => inj.check_recompute_batch(batch_index)
    None => ()
  }
}

///|
/// Determines whether a migration plan contains any atomic-rollback-coupled items (atomic rollback coupling rules
/// (a) & (b)) that MUST execute Phase 2..4 inside a single `SERIALIZABLE` atomic transaction
/// (with internal Keyset pagination) rather than across committed short transactions:
/// - (a) Any destructive deletion audit, `DestructiveScope`, target with
///   `_isDeleted_`, `Transform` / `Entity` / `Relation` computed output, or `Entity`/`Relation`
///   takeover;
/// - (b) Any constraint tightening/rebuild (`Unique` / `PartialUnique` / `Check` / `NonNull`)
///   on an existing retained table.
fn has_atomic_rollback_coupling(
  previous_manifest : MigrationManifest,
  next_manifest : MigrationManifest,
  schema_plan : MigrationSchemaPlan,
  rebuild_plan : Array[ComputationRebuildItem],
  approved_diff : MigrationDiff,
  deletion_scope : Array[DestructiveScopeEntry],
  dropped_tables : Map[String, Bool],
  storage : @storage.ERStorage,
) -> Bool {
  // (a) Destructive deletion audit / DestructiveScope / Transform / Entity / Relation / _isDeleted_
  if deletion_scope.length() > 0 {
    return true
  }
  for dec in approved_diff.decisions {
    match dec {
      MigrationDecision::DestructiveScope(..) => return true
      MigrationDecision::ComputationTakeover(
        target_type=TakeoverTargetType::Entity
        | TakeoverTargetType::Relation,
        ..
      ) => return true
      _ => ()
    }
  }
  let comp_by_id : Map[String, ComputationManifest] = Map([])
  for c in next_manifest.computations {
    comp_by_id.set(c.id, c)
  }
  for item in rebuild_plan {
    if !item.rebuild_output && !item.rebuild_state {
      continue
    }
    match comp_by_id.get(item.computation_id) {
      Some(c) => {
        if c.target_kind == "entity" || c.target_kind == "relation" {
          return true
        }
        if c.decides_existence() {
          return true
        }
        if c.computation_type == "Transform" {
          return true
        }
        if get_destructive_scope_record_name(c, item, previous_manifest)
          is Some(_) {
          return true
        }
      }
      None => ()
    }
  }
  if writes_constrained_columns(storage, next_manifest, rebuild_plan) {
    return true
  }

  // (b) The version before reads other numbers in a converted column, and has no way back
  if !schema_plan.column_promotions.is_empty() {
    return true
  }

  // (c) Existing retained table constraint tightening / rebuild
  let prev_retained_tables : Map[String, Bool] = Map([])
  for t in previous_manifest.storage.tables {
    if !dropped_tables.contains(t.table_name) {
      prev_retained_tables.set(t.table_name, true)
    }
  }
  for cc in schema_plan.constraint_changes {
    if prev_retained_tables.contains(cc.table_name) {
      match cc.constraint_kind {
        @storage.ManagedConstraintKind::Unique
        | @storage.ManagedConstraintKind::PartialUnique
        | @storage.ManagedConstraintKind::Check
        | @storage.ManagedConstraintKind::NonNull
        | @storage.ManagedConstraintKind::EntityIdentity => return true
      }
    }
  }
  if !schema_plan.relation_index_changes.is_empty() {
    return true
  }
  // Also guard added/changed `unique = true` ManagedIndexSpec on existing retained tables
  let prev_idx_by_key : Map[String, ManagedIndexManifest] = Map([])
  for idx in previous_manifest.storage.managed_indexes {
    prev_idx_by_key.set(idx.table_name + "\u0000" + idx.physical_name, idx)
  }
  for idx in next_manifest.storage.managed_indexes {
    if idx.unique && prev_retained_tables.contains(idx.table_name) {
      let k = idx.table_name + "\u0000" + idx.physical_name
      match prev_idx_by_key.get(k) {
        Some(prev_idx) if prev_idx == idx => ()
        _ => return true
      }
    }
  }
  false
}

///|
/// Whether a computation of `rebuild_plan` writes a column that a constraint or a
/// unique index is about: whether the database takes the values is only known when
/// they are written, and then all of them have to go again.
fn writes_constrained_columns(
  storage : @storage.ERStorage,
  next : MigrationManifest,
  rebuild_plan : Array[ComputationRebuildItem],
) -> Bool {
  let table_map = storage.table_map(@kernel.Cap::mint())
  let constraints = table_map.managed_constraints()
  let indexes = table_map.managed_indexes()
  for item in rebuild_plan {
    guard (item.rebuild_output || item.rebuild_state) &&
      next.computations.iter().find_first(c => c.id == item.computation_id)
      is Some(c) &&
      resolve_host_table_and_columns(storage, c.target_record)
      is Some((table, columns)) else {
      continue
    }
    let written = c.target_properties.copy()
    if c.target_property is Some(property) {
      written.push(property)
    }
    for property in written {
      guard columns.get(property) is Some({ column_name, .. }) else { continue }
      // What the condition of an index is about is not looked into.
      if constraints
        .iter()
        .any(k => {
          k.table_name == table &&
          (k.columns.contains(column_name) || k.where_clause is Some(_))
        }) ||
        indexes
        .iter()
        .any(k => {
          k.table_name == table &&
          k.unique &&
          (k.columns.contains(column_name) || k.where_clause is Some(_))
        }) {
        return true
      }
    }
  }
  false
}

///|
async fn[T] with_migration_tx(
  driver : &@driver.DatabaseDriver,
  isolation : @driver.IsolationLevel,
  phase_label : String,
  body : async (&@driver.TransactionConn) -> T,
) -> T raise MigrationError {
  @driver.with_transaction(@kernel.Cap::mint(), driver, isolation~, async fn(
    tx,
  ) {
    body(tx)
  }) catch {
    err => raise normalize_migration_error(err, phase_label)
  }
}

///|
/// The key, in the log of a run, of the plan its checkpoint counts the items of.
fn recompute_plan_op_key(plan : Array[ComputationRebuildItem]) -> String {
  let items = plan.map(item => {
    "\{item.data_context}\u{0}\{item.computation_id}\u{0}\{item.rebuild_output}\u{0}\{item.rebuild_state}"
  })
  recompute_plan_op_prefix + @core.sha256_hex(items.join("\n"))
}

///|
/// Executes Phase 2 (`schema-applied -> computation-applied`) across independent `ReadCommitted`
/// short transactions with Keyset cursor pagination (`WHERE "id" > $last_id ORDER BY "id" ASC
/// LIMIT $batch_size`), persisting `MigrationBatchCheckpoint` atomically into
/// `_MigrationRunState_.checkpoint_json` on every committed batch, refreshing SQLite lease lock
/// heartbeats per batch, and checking `MigrationFaultInjector::check_recompute_batch` right
/// after each committed batch. Returns how many asynchronous tasks it invalidated, and how
/// many counters of sequences it seeded.
async fn run_batched_short_tx_phase2(
  controller : @runtime.Controller,
  driver : &@driver.DatabaseDriver,
  lock_guard : MigrationLockGuard?,
  own : RunOwnership,
  previous_manifest : MigrationManifest,
  next_manifest : MigrationManifest,
  approved_diff : MigrationDiff,
  schema_plan : MigrationSchemaPlan,
  rebuild_plan : Array[ComputationRebuildItem],
  handlers : MigrationHandlers,
  batch_size : Int32,
  fault_injector : MigrationFaultInjector?,
  stats_tracker : ExecutionStatsTracker,
  next_ts : () -> Int64,
) -> (Int64, Int32) raise MigrationError {
  stats_tracker.mark_batched_short_tx()
  let run = own.run
  let steps : RunSteps = {
    storage: controller.storage(@kernel.Cap::mint()),
    previous: previous_manifest,
    sequences: next_manifest.sequences,
    keep_state: approved_diff.decisions.filter_map(decision => {
      match decision {
        UnclaimedComputationState(computation_id~, decision=Keep, ..) =>
          Some(computation_id)
        _ => None
      }
    }),
    next_ts,
    own,
  }
  let mut invalidated_async_tasks : Int64 = 0L

  // Decode existing checkpoint (if resuming an interrupted batched run)
  let mut cp : MigrationBatchCheckpoint = match run.checkpoint_json {
    Some(raw) => MigrationBatchCheckpoint::from_json_string(raw)
    None =>
      {
        stage: "init",
        item_index: 0,
        last_id: None,
        processed_rows: 0L,
        batches_completed: 0,
      }
  }

  let meta = prepare_recompute_plan_metadata(
    controller, previous_manifest, next_manifest, approved_diff, rebuild_plan,
  )

  // Stage 0: Pre-recompute setup (constraint cleanup, takeover live-count check, retired async
  // task invalidation, state left under the id of a computation by another target, entity
  // identity indexes) — runs once before batch 1.
  if cp.stage == "init" {
    heartbeat_lock_opt(lock_guard, driver, controller.now_ms())
    let stage0_invalidated = steps.step(async fn(tx, _) {
      assert_computation_takeover_in_tx(
        controller.storage(@kernel.Cap::mint()),
        tx,
        previous_manifest,
        next_manifest,
        approved_diff,
      )
      assert_unseeded_sequence_hosts_empty_in_tx(controller, tx, approved_diff)
      let catalog_in_tx = introspect_database_catalog_in_tx(tx)
      let inv_tables : Map[String, Bool] = Map([])
      let inv_cnt = invalidate_retired_async_task_tables_in_tx(
        tx, previous_manifest, next_manifest, catalog_in_tx, inv_tables,
      )
      clear_leavings_of_earlier_targets_in_tx(
        controller, tx, previous_manifest, next_manifest, approved_diff, catalog_in_tx,
      )
      ensure_entity_identity_indexes_in_tx(
        controller.storage(@kernel.Cap::mint()),
        tx,
        skip_entities=meta.deferred_identity_entities,
      )
      let next_cp : MigrationBatchCheckpoint = {
        stage: "fact-backfill",
        item_index: 0,
        last_id: None,
        processed_rows: 0L,
        batches_completed: 0,
      }
      update_migration_run_checkpoint_in_tx(
        tx,
        run.id,
        Some(next_cp),
        next_ts(),
      )
      cp = next_cp
      inv_cnt
    })
    invalidated_async_tasks = invalidated_async_tasks + stage0_invalidated
  }

  // Stage 1: Newly added fact property default backfills (set-based SQL fast path or Keyset batches)
  if cp.stage == "fact-backfill" {
    let backfills = schema_plan.fact_property_backfills
    let tm = controller
      .storage(@kernel.Cap::mint())
      .table_map(@kernel.Cap::mint())
    let now_ms = controller.now_ms()
    let mut bf_idx = cp.item_index
    while bf_idx < backfills.length() {
      let bf = backfills[bf_idx]
      let skip_bf = if tm.is_abstract_entity(bf.record_name) ||
        tm.is_abstract_relation(bf.record_name) {
        true
      } else {
        let is_concrete_merged_input = tm.get_merged_entity_input(
            bf.record_name,
          )
          is Some(_) ||
          tm.get_merged_relation_input(bf.record_name) is Some(_)
        !is_concrete_merged_input && tm.get_view(bf.record_name) is Some(_)
      }
      if skip_bf {
        bf_idx = bf_idx + 1
        cp = { ..cp, item_index: bf_idx, last_id: None, }
        continue
      }

      // Fast path: set-based parameterized SQL backfill when starting fresh on this item
      let mut done_with_bf = false
      if cp.last_id is None {
        heartbeat_lock_opt(lock_guard, driver, controller.now_ms())
        let used_set_sql = steps.step(async fn(tx, writes) {
          if try_backfill_fact_property_set_sql_in_tx(
              controller,
              tx,
              bf,
              now_ms,
              Some(stats_tracker),
            ) {
            writes.whole_columns.push((bf.record_name, bf.property_name))
            let next_cp : MigrationBatchCheckpoint = {
              stage: "fact-backfill",
              item_index: bf_idx + 1,
              last_id: None,
              processed_rows: cp.processed_rows,
              batches_completed: cp.batches_completed,
            }
            update_migration_run_checkpoint_in_tx(
              tx,
              run.id,
              Some(next_cp),
              next_ts(),
            )
            cp = next_cp
            true
          } else {
            false
          }
        })
        if used_set_sql {
          done_with_bf = true
        }
      }

      // Keyset batched short-transaction fallback (e.g. NamedGenerator)
      let is_rel = tm.is_relation_or_relation_view(bf.record_name)
      while !done_with_bf {
        heartbeat_lock_opt(lock_guard, driver, controller.now_ms())
        let (rows_read, finished_item) = steps.step(async fn(tx, writes) {
          let base_match = if is_rel {
            @storage.MatchExp::All
          } else {
            @storage.MatchExp::IsNull(bf.property_name)
          }
          let rows = fetch_record_keyset_batch_in_tx(
            controller.storage(@kernel.Cap::mint()),
            tx,
            bf.record_name,
            cp.last_id,
            batch_size,
            base_match~,
            stats=Some(stats_tracker),
          )
          let batch_events = writes.events
          for rec in rows {
            apply_fact_backfill_row_in_tx(
              controller, tx, bf, rec, now_ms, handlers, batch_events,
            )
          }
          let n_read = rows.length()
          let new_processed = cp.processed_rows + n_read.to_int64()
          let new_batches = if n_read > 0 {
            cp.batches_completed + 1
          } else {
            cp.batches_completed
          }
          let (next_cp, is_done) = if n_read < batch_size {
            (
              MigrationBatchCheckpoint::{
                stage: "fact-backfill",
                item_index: bf_idx + 1,
                last_id: None,
                processed_rows: new_processed,
                batches_completed: new_batches,
              },
              true,
            )
          } else {
            let next_cursor = extract_batch_last_id(rows, is_rel)
            match next_cursor {
              Some(cid) =>
                (
                  MigrationBatchCheckpoint::{
                    stage: "fact-backfill",
                    item_index: bf_idx,
                    last_id: Some(cid),
                    processed_rows: new_processed,
                    batches_completed: new_batches,
                  },
                  false,
                )
              None =>
                (
                  MigrationBatchCheckpoint::{
                    stage: "fact-backfill",
                    item_index: bf_idx + 1,
                    last_id: None,
                    processed_rows: new_processed,
                    batches_completed: new_batches,
                  },
                  true,
                )
            }
          }
          update_migration_run_checkpoint_in_tx(
            tx,
            run.id,
            Some(next_cp),
            next_ts(),
          )
          cp = next_cp
          (n_read, is_done)
        })
        if rows_read > 0 {
          check_recompute_batch_fault_opt(fault_injector, cp.batches_completed)
        }
        if finished_item {
          done_with_bf = true
        }
      }
      bf_idx = cp.item_index
    }

    // Transition checkpoint from "fact-backfill" -> "recompute"
    heartbeat_lock_opt(lock_guard, driver, controller.now_ms())
    steps.step(async fn(tx, _) -> Unit {
      let next_cp : MigrationBatchCheckpoint = {
        stage: "recompute",
        item_index: 0,
        last_id: None,
        processed_rows: cp.processed_rows,
        batches_completed: cp.batches_completed,
      }
      mark_migration_op_complete_in_tx(
        tx,
        run.id,
        recompute_plan_op_key(meta.sorted_plan),
        next_ts(),
      )
      update_migration_run_checkpoint_in_tx(
        tx,
        run.id,
        Some(next_cp),
        next_ts(),
      )
      cp = next_cp
    })
  }

  let mut seeded : Int32 = 0
  // Stage 2: Topological recomputation over `meta.sorted_plan`
  if cp.stage == "recompute" {
    let sorted_plan = meta.sorted_plan
    // The checkpoint counts the items of the plan it was made for.
    if !is_migration_op_complete(
        driver,
        run.id,
        recompute_plan_op_key(sorted_plan),
      ) {
      raise MigrationError::InvalidApprovedDiff(
        message="The unfinished migration run '\{run.id}' has begun to compute with other decisions on the computations than the approved diff has now. Approve the same as when it began",
      )
    }
    let mut item_idx = cp.item_index
    while item_idx < sorted_plan.length() {
      let item = sorted_plan[item_idx]
      let comp_manifest = match meta.comp_by_id.get(item.computation_id) {
        Some(c) => c
        None => {
          item_idx = item_idx + 1
          cp = { ..cp, item_index: item_idx, last_id: None, }
          continue
        }
      }
      let owner = rebuilt_computation_owner(controller.schema, comp_manifest)
      // One transaction: a number is given only when all there are are known.
      if comp_manifest.computation_type == "ScopedSequence" {
        heartbeat_lock_opt(lock_guard, driver, controller.now_ms())
        steps.step(by=Some(comp_manifest), async fn(tx, writes) -> Unit {
          writes.had_counters = steps.has_counters_in_tx(tx, comp_manifest)
          seeded = seeded +
            number_rows_of_sequence_in_tx(
              controller,
              tx,
              controller.now_ms(),
              comp_manifest,
              owner,
              meta.handle_by_id.get(owner.id),
              approved_diff,
              writes.events,
              after_batch=() => steps.note_events(Some(comp_manifest), writes),
              stats=Some(stats_tracker),
              batch_size~,
            )
          let next_cp : MigrationBatchCheckpoint = {
            stage: "recompute",
            item_index: item_idx + 1,
            last_id: None,
            processed_rows: cp.processed_rows,
            batches_completed: cp.batches_completed,
          }
          update_migration_run_checkpoint_in_tx(
            tx,
            run.id,
            Some(next_cp),
            next_ts(),
          )
          cp = next_cp
        })
        item_idx = cp.item_index
        continue
      }

      let target = owner.target
      let handle_opt = meta.handle_by_id.get(owner.id)
      let schema_spec_opt = find_schema_computation_spec(
        controller.schema,
        target,
      )
      let takeover_entry_opt = meta.takeover_by_ctx.get(item.data_context)
      let is_preserve_takeover = match takeover_entry_opt {
        Some((_, TakeoverStrategy::TakeoverPreserveExisting)) => true
        _ => false
      }
      let is_backfill_takeover = match takeover_entry_opt {
        Some((_, TakeoverStrategy::TakeoverWithBackfill)) => true
        _ => false
      }
      let is_prop_takeover = match takeover_entry_opt {
        Some((tt, TakeoverStrategy::TakeoverWithBackfill)) =>
          is_property_takeover_target(tt)
        _ => false
      }

      // 2a. TakeoverPreserveExisting: validate & sync atomically per item using Keyset pagination
      if is_preserve_takeover {
        heartbeat_lock_opt(lock_guard, driver, controller.now_ms())
        steps.step(by=Some(comp_manifest), async fn(tx, _) -> Unit {
          validate_and_sync_takeover_preserve_existing_in_tx(
            controller,
            tx,
            item,
            owner,
            schema_spec_opt,
            batch_size~,
          )
          let next_cp : MigrationBatchCheckpoint = {
            stage: "recompute",
            item_index: item_idx + 1,
            last_id: None,
            processed_rows: cp.processed_rows,
            batches_completed: cp.batches_completed,
          }
          update_migration_run_checkpoint_in_tx(
            tx,
            run.id,
            Some(next_cp),
            next_ts(),
          )
          cp = next_cp
        })
        item_idx = cp.item_index
        continue
      }

      // 2b. StateMachine / RecordStateMachine pre-rebuild state-graph mapping & legality guard (runs once per item)
      if !is_backfill_takeover {
        match schema_spec_opt {
          Some(@core.ComputationSpec::StateMachine(_))
          | Some(@core.ComputationSpec::RecordStateMachine(_)) => {
            let sm_op_key = "recompute:sm-state:" + item.computation_id
            if cp.last_id is None &&
              !is_migration_op_complete(driver, run.id, sm_op_key) {
              heartbeat_lock_opt(lock_guard, driver, controller.now_ms())
              steps.step(by=Some(comp_manifest), async fn(tx, writes) -> Unit {
                let remap_events = writes.events
                match meta.state_graph_mapping_by_ctx.get(item.data_context) {
                  Some(mapping) =>
                    match schema_spec_opt {
                      Some(@core.ComputationSpec::StateMachine(sm_spec)) => {
                        let _ = apply_state_graph_mapping_in_tx(
                          controller,
                          tx,
                          owner,
                          sm_spec,
                          mapping,
                          handlers,
                          remap_events,
                          align_output=!item.rebuild_output,
                          batch_size~,
                          after_batch=() => {
                            steps.note_events(Some(comp_manifest), writes)
                          },
                        )
                      }
                      Some(@core.ComputationSpec::RecordStateMachine(rsm_spec)) => {
                        let _ = apply_rsm_state_graph_mapping_in_tx(
                          controller,
                          tx,
                          owner,
                          rsm_spec,
                          mapping,
                          handlers,
                          remap_events,
                          align_output=!item.rebuild_output,
                          batch_size~,
                          after_batch=() => {
                            steps.note_events(Some(comp_manifest), writes)
                          },
                        )
                      }
                      _ => ()
                    }
                  None => ()
                }
                if item.rebuild_state || item.rebuild_output {
                  match schema_spec_opt {
                    Some(@core.ComputationSpec::StateMachine(sm_spec)) =>
                      assert_persisted_states_legal_in_tx(
                        controller,
                        tx,
                        item.data_context,
                        owner,
                        sm_spec,
                        batch_size~,
                      )
                    Some(@core.ComputationSpec::RecordStateMachine(rsm_spec)) =>
                      assert_rsm_persisted_states_legal_in_tx(
                        controller,
                        tx,
                        item.data_context,
                        target,
                        rsm_spec,
                        batch_size~,
                      )
                    _ => ()
                  }
                }
                mark_migration_op_complete_in_tx(
                  tx,
                  run.id,
                  sm_op_key,
                  next_ts(),
                )
                if !item.rebuild_output {
                  let next_cp : MigrationBatchCheckpoint = {
                    stage: "recompute",
                    item_index: item_idx + 1,
                    last_id: None,
                    processed_rows: cp.processed_rows,
                    batches_completed: cp.batches_completed,
                  }
                  update_migration_run_checkpoint_in_tx(
                    tx,
                    run.id,
                    Some(next_cp),
                    next_ts(),
                  )
                  cp = next_cp
                }
              })
              if !item.rebuild_output {
                item_idx = cp.item_index
                continue
              }
            }
          }
          _ => ()
        }
      }

      if !item.rebuild_output {
        heartbeat_lock_opt(lock_guard, driver, controller.now_ms())
        steps.step(by=Some(comp_manifest), async fn(tx, _) -> Unit {
          let next_cp : MigrationBatchCheckpoint = {
            stage: "recompute",
            item_index: item_idx + 1,
            last_id: None,
            processed_rows: cp.processed_rows,
            batches_completed: cp.batches_completed,
          }
          update_migration_run_checkpoint_in_tx(
            tx,
            run.id,
            Some(next_cp),
            next_ts(),
          )
          cp = next_cp
        })
        item_idx = cp.item_index
        continue
      }

      // 2c. Async computation
      if comp_manifest.is_async {
        let handler_ref = match
          meta.async_handler_by_ctx.get(item.data_context) {
          Some(r) => r
          None =>
            raise MigrationError::AsyncMigrationComputation(
              data_context=item.data_context,
              computation_id=item.computation_id,
              reason="Missing approved async-completion-handler decision for " +
                item.data_context,
            )
        }
        let handler_fn = match handlers.async_completion.get(handler_ref) {
          Some(f) => f
          None =>
            raise MigrationError::AsyncMigrationComputation(
              data_context=item.data_context,
              computation_id=item.computation_id,
              reason="Missing registered async_completion handler '" +
                handler_ref +
                "' for " +
                item.data_context,
            )
        }
        match target {
          @runtime.ComputationTarget::Property(entity~, ..)
          | @runtime.ComputationTarget::Properties(record=entity, ..) => {
            let is_rel = controller
              .storage(@kernel.Cap::mint())
              .table_map(@kernel.Cap::mint())
              .is_relation_or_relation_view(entity)
            let mut done_item = false
            while !done_item {
              heartbeat_lock_opt(lock_guard, driver, controller.now_ms())
              let (rows_read, inv_cnt, finished_item) = steps.step(
                by=Some(comp_manifest),
                async fn(tx, writes) {
                  let mut local_inv : Int64 = 0L
                  if cp.last_id is None {
                    let cat_tx = introspect_database_catalog_in_tx(tx)
                    let inv_tbls : Map[String, Bool] = Map([])
                    local_inv = invalidate_async_tasks_for_target_in_tx(
                      controller.schema,
                      tx,
                      target,
                      cat_tx,
                      inv_tbls,
                    )
                  }
                  let rows = fetch_record_keyset_batch_in_tx(
                    controller.storage(@kernel.Cap::mint()),
                    tx,
                    entity,
                    cp.last_id,
                    batch_size,
                    stats=Some(stats_tracker),
                  )
                  let batch_events = writes.events
                  for rec in rows {
                    apply_async_row_in_tx(
                      controller,
                      tx,
                      item.data_context,
                      owner,
                      rec,
                      is_prop_takeover,
                      handler_fn,
                      batch_events,
                    )
                  }
                  let n_read = rows.length()
                  let new_processed = cp.processed_rows + n_read.to_int64()
                  let new_batches = if n_read > 0 {
                    cp.batches_completed + 1
                  } else {
                    cp.batches_completed
                  }
                  let (next_cp, is_done) = if n_read < batch_size {
                    (
                      MigrationBatchCheckpoint::{
                        stage: "recompute",
                        item_index: item_idx + 1,
                        last_id: None,
                        processed_rows: new_processed,
                        batches_completed: new_batches,
                      },
                      true,
                    )
                  } else {
                    match extract_batch_last_id(rows, is_rel) {
                      Some(cid) =>
                        (
                          MigrationBatchCheckpoint::{
                            stage: "recompute",
                            item_index: item_idx,
                            last_id: Some(cid),
                            processed_rows: new_processed,
                            batches_completed: new_batches,
                          },
                          false,
                        )
                      None =>
                        (
                          MigrationBatchCheckpoint::{
                            stage: "recompute",
                            item_index: item_idx + 1,
                            last_id: None,
                            processed_rows: new_processed,
                            batches_completed: new_batches,
                          },
                          true,
                        )
                    }
                  }
                  update_migration_run_checkpoint_in_tx(
                    tx,
                    run.id,
                    Some(next_cp),
                    next_ts(),
                  )
                  cp = next_cp
                  (n_read, local_inv, is_done)
                },
              )
              invalidated_async_tasks = invalidated_async_tasks + inv_cnt
              if rows_read > 0 {
                check_recompute_batch_fault_opt(
                  fault_injector,
                  cp.batches_completed,
                )
              }
              if finished_item {
                done_item = true
              }
            }
          }
          _ => {
            heartbeat_lock_opt(lock_guard, driver, controller.now_ms())
            let inv_cnt = steps.step(by=Some(comp_manifest), async fn(
              tx,
              writes,
            ) {
              let cat_tx = introspect_database_catalog_in_tx(tx)
              let inv_tbls : Map[String, Bool] = Map([])
              let local_inv = invalidate_async_tasks_for_target_in_tx(
                controller.schema,
                tx,
                target,
                cat_tx,
                inv_tbls,
              )
              let batch_events = writes.events
              let hctx = MigrationHandlerContext::new(
                controller.reading_in(@kernel.Cap::mint(), tx),
                item.data_context,
                record=None,
              )
              match target {
                @runtime.ComputationTarget::Global(_) =>
                  match handler_fn(hctx) {
                    Some(val) =>
                      write_migration_scalar_value_in_tx(
                        controller.storage(@kernel.Cap::mint()),
                        tx,
                        owner,
                        target,
                        None,
                        val,
                        batch_events,
                      )
                    None => ()
                  }
                _ =>
                  refuse_value_for_whole_record(
                    "AsyncCompletionHandler",
                    item.data_context,
                    handler_fn(hctx),
                  )
              }
              let next_cp : MigrationBatchCheckpoint = {
                stage: "recompute",
                item_index: item_idx + 1,
                last_id: None,
                processed_rows: cp.processed_rows,
                batches_completed: cp.batches_completed,
              }
              update_migration_run_checkpoint_in_tx(
                tx,
                run.id,
                Some(next_cp),
                next_ts(),
              )
              cp = next_cp
              local_inv
            })
            invalidated_async_tasks = invalidated_async_tasks + inv_cnt
          }
        }
        item_idx = cp.item_index
        continue
      }

      // 2d. Event-based computation (StateMachine, RecordStateMachine, custom event handlers)
      if comp_manifest.is_event_based {
        let handler_ref = match
          meta.event_handler_by_ctx.get(item.data_context) {
          Some(r) => r
          None =>
            raise MigrationError::UnrebuildableComputation(
              data_context=item.data_context,
              computation_id=item.computation_id,
              reason="Missing approved event-rebuild-handler decision for " +
                item.data_context,
            )
        }
        let handler_fn = match handlers.event_rebuild.get(handler_ref) {
          Some(f) => f
          None =>
            raise MigrationError::UnrebuildableComputation(
              data_context=item.data_context,
              computation_id=item.computation_id,
              reason="Missing registered event_rebuild handler '" +
                handler_ref +
                "' for " +
                item.data_context,
            )
        }
        let is_state_machine = match schema_spec_opt {
          Some(@core.ComputationSpec::StateMachine(_)) => true
          _ => false
        }
        let rsm_opt : @core.RecordStateMachineSpec? = match schema_spec_opt {
          Some(@core.ComputationSpec::RecordStateMachine(rsm)) => Some(rsm)
          _ => None
        }
        let (rsm_allowed_set, rsm_allowed_states) : (
          Map[String, Bool],
          Array[String],
        ) = match rsm_opt {
          Some(rsm) => collect_rsm_allowed_states(rsm)
          None => (Map([]), [])
        }
        match target {
          @runtime.ComputationTarget::Property(entity~, property~) => {
            let is_rel = controller
              .storage(@kernel.Cap::mint())
              .table_map(@kernel.Cap::mint())
              .is_relation_or_relation_view(entity)
            let mut done_item = false
            while !done_item {
              heartbeat_lock_opt(lock_guard, driver, controller.now_ms())
              let (rows_read, finished_item) = steps.step(
                by=Some(comp_manifest),
                async fn(tx, writes) {
                  let rows = fetch_record_keyset_batch_in_tx(
                    controller.storage(@kernel.Cap::mint()),
                    tx,
                    entity,
                    cp.last_id,
                    batch_size,
                    stats=Some(stats_tracker),
                  )
                  let batch_events = writes.events
                  for rec in rows {
                    apply_event_rebuild_property_row_in_tx(
                      controller,
                      tx,
                      item.data_context,
                      owner,
                      property,
                      rec,
                      is_prop_takeover,
                      is_backfill_takeover,
                      is_state_machine,
                      schema_spec_opt,
                      rsm_opt,
                      rsm_allowed_set,
                      rsm_allowed_states,
                      handler_fn,
                      batch_events,
                    )
                  }
                  let n_read = rows.length()
                  let new_processed = cp.processed_rows + n_read.to_int64()
                  let new_batches = if n_read > 0 {
                    cp.batches_completed + 1
                  } else {
                    cp.batches_completed
                  }
                  let is_done = n_read < batch_size ||
                    extract_batch_last_id(rows, is_rel) is None
                  if is_done && is_backfill_takeover {
                    match schema_spec_opt {
                      Some(@core.ComputationSpec::StateMachine(sm_spec)) =>
                        assert_persisted_states_legal_in_tx(
                          controller,
                          tx,
                          item.data_context,
                          owner,
                          sm_spec,
                          batch_size~,
                        )
                      Some(@core.ComputationSpec::RecordStateMachine(rsm_spec)) =>
                        assert_rsm_persisted_states_legal_in_tx(
                          controller,
                          tx,
                          item.data_context,
                          target,
                          rsm_spec,
                          require_non_null=true,
                          batch_size~,
                        )
                      _ => ()
                    }
                  }
                  let next_cp : MigrationBatchCheckpoint = if is_done {
                    {
                      stage: "recompute",
                      item_index: item_idx + 1,
                      last_id: None,
                      processed_rows: new_processed,
                      batches_completed: new_batches,
                    }
                  } else {
                    {
                      stage: "recompute",
                      item_index: item_idx,
                      last_id: extract_batch_last_id(rows, is_rel),
                      processed_rows: new_processed,
                      batches_completed: new_batches,
                    }
                  }
                  update_migration_run_checkpoint_in_tx(
                    tx,
                    run.id,
                    Some(next_cp),
                    next_ts(),
                  )
                  cp = next_cp
                  (n_read, is_done)
                },
              )
              if rows_read > 0 {
                check_recompute_batch_fault_opt(
                  fault_injector,
                  cp.batches_completed,
                )
              }
              if finished_item {
                done_item = true
              }
            }
          }
          @runtime.ComputationTarget::Properties(record~, properties~) => {
            let is_rel = controller
              .storage(@kernel.Cap::mint())
              .table_map(@kernel.Cap::mint())
              .is_relation_or_relation_view(record)
            let col_by_prop : Map[String, @storage.ColumnMapping] = match
              resolve_host_table_and_columns(
                controller.storage(@kernel.Cap::mint()),
                record,
              ) {
              Some((_, cmap)) => cmap
              None => Map([])
            }
            let mut done_item = false
            while !done_item {
              heartbeat_lock_opt(lock_guard, driver, controller.now_ms())
              let (rows_read, finished_item) = steps.step(
                by=Some(comp_manifest),
                async fn(tx, writes) {
                  let rows = fetch_record_keyset_batch_in_tx(
                    controller.storage(@kernel.Cap::mint()),
                    tx,
                    record,
                    cp.last_id,
                    batch_size,
                    stats=Some(stats_tracker),
                  )
                  let batch_events = writes.events
                  for rec in rows {
                    apply_handler_properties_row_in_tx(
                      controller,
                      tx,
                      "EventRebuildHandler",
                      item.data_context,
                      owner,
                      record,
                      properties,
                      col_by_prop,
                      rec,
                      is_prop_takeover,
                      rsm_opt,
                      rsm_allowed_set,
                      rsm_allowed_states,
                      handler_fn,
                      batch_events,
                    )
                  }
                  let n_read = rows.length()
                  let new_processed = cp.processed_rows + n_read.to_int64()
                  let new_batches = if n_read > 0 {
                    cp.batches_completed + 1
                  } else {
                    cp.batches_completed
                  }
                  let is_done = n_read < batch_size ||
                    extract_batch_last_id(rows, is_rel) is None
                  if is_done && is_backfill_takeover {
                    match schema_spec_opt {
                      Some(@core.ComputationSpec::RecordStateMachine(rsm_spec)) =>
                        assert_rsm_persisted_states_legal_in_tx(
                          controller,
                          tx,
                          item.data_context,
                          target,
                          rsm_spec,
                          require_non_null=true,
                          batch_size~,
                        )
                      _ => ()
                    }
                  }
                  let next_cp : MigrationBatchCheckpoint = if is_done {
                    {
                      stage: "recompute",
                      item_index: item_idx + 1,
                      last_id: None,
                      processed_rows: new_processed,
                      batches_completed: new_batches,
                    }
                  } else {
                    {
                      stage: "recompute",
                      item_index: item_idx,
                      last_id: extract_batch_last_id(rows, is_rel),
                      processed_rows: new_processed,
                      batches_completed: new_batches,
                    }
                  }
                  update_migration_run_checkpoint_in_tx(
                    tx,
                    run.id,
                    Some(next_cp),
                    next_ts(),
                  )
                  cp = next_cp
                  (n_read, is_done)
                },
              )
              if rows_read > 0 {
                check_recompute_batch_fault_opt(
                  fault_injector,
                  cp.batches_completed,
                )
              }
              if finished_item {
                done_item = true
              }
            }
          }
          @runtime.ComputationTarget::Global(_) => {
            heartbeat_lock_opt(lock_guard, driver, controller.now_ms())
            steps.step(by=Some(comp_manifest), async fn(tx, writes) -> Unit {
              let batch_events = writes.events
              let pstate = if is_state_machine {
                read_persisted_sm_state_in_tx(
                  controller.storage(@kernel.Cap::mint()),
                  tx,
                  owner,
                  None,
                )
              } else {
                None
              }
              let hctx = MigrationHandlerContext::new(
                controller.reading_in(@kernel.Cap::mint(), tx),
                item.data_context,
                record=None,
                persisted_state=pstate,
              )
              match handler_fn(hctx) {
                Some(val) =>
                  write_migration_scalar_value_in_tx(
                    controller.storage(@kernel.Cap::mint()),
                    tx,
                    owner,
                    target,
                    None,
                    val,
                    batch_events,
                  )
                None => ()
              }
              let next_cp : MigrationBatchCheckpoint = {
                stage: "recompute",
                item_index: item_idx + 1,
                last_id: None,
                processed_rows: cp.processed_rows,
                batches_completed: cp.batches_completed,
              }
              update_migration_run_checkpoint_in_tx(
                tx,
                run.id,
                Some(next_cp),
                next_ts(),
              )
              cp = next_cp
            })
          }
          _ => {
            heartbeat_lock_opt(lock_guard, driver, controller.now_ms())
            steps.step(by=Some(comp_manifest), async fn(tx, _) -> Unit {
              let pstate = if is_state_machine {
                read_persisted_sm_state_in_tx(
                  controller.storage(@kernel.Cap::mint()),
                  tx,
                  owner,
                  None,
                )
              } else {
                None
              }
              let hctx = MigrationHandlerContext::new(
                controller.reading_in(@kernel.Cap::mint(), tx),
                item.data_context,
                record=None,
                persisted_state=pstate,
              )
              refuse_value_for_whole_record(
                "EventRebuildHandler",
                item.data_context,
                handler_fn(hctx),
              )
              let next_cp : MigrationBatchCheckpoint = {
                stage: "recompute",
                item_index: item_idx + 1,
                last_id: None,
                processed_rows: cp.processed_rows,
                batches_completed: cp.batches_completed,
              }
              update_migration_run_checkpoint_in_tx(
                tx,
                run.id,
                Some(next_cp),
                next_ts(),
              )
              cp = next_cp
            })
          }
        }
        item_idx = cp.item_index
        continue
      }

      // 2e. Data-based computation (sync): set-based SQL fast path or Keyset short-tx batches
      let handle = match handle_opt {
        Some(h) => h
        None =>
          raise MigrationError::UnrebuildableComputation(
            data_context=item.data_context,
            computation_id=item.computation_id,
            reason="No ComputationHandle registered on Controller for " +
              item.data_context,
          )
      }
      let comp_type_replaced = match
        meta.prev_comp_by_ctx.get(item.data_context) {
        Some(prev_c) =>
          prev_c.computation_type != comp_manifest.computation_type
        None => false
      }
      let clear_tf = comp_type_replaced &&
        comp_manifest.computation_type != "Transform"

      match target {
        @runtime.ComputationTarget::Global(_) => {
          heartbeat_lock_opt(lock_guard, driver, controller.now_ms())
          steps.step(by=Some(comp_manifest), async fn(tx, writes) -> Unit {
            clear_computation_internal_cache_in_tx(
              controller.storage(@kernel.Cap::mint()),
              tx,
              owner,
              clear_transform_state=clear_tf,
            )
            let comp_ctx = controller.rebuild_context(
              @kernel.Cap::mint(),
              tx~,
              now_ms=controller.now_ms(),
              owner=@runtime.ComputationOwner::of_handle(handle),
            )
            let out = handle.compute_full(comp_ctx, None) catch {
              err => raise MigrationError::Runtime(err)
            }
            let batch_events = writes.events
            apply_migration_computation_output_in_tx(
              comp_ctx,
              controller.storage(@kernel.Cap::mint()),
              tx,
              item.data_context,
              owner,
              None,
              out,
              false,
              batch_events,
            )
            let next_cp : MigrationBatchCheckpoint = {
              stage: "recompute",
              item_index: item_idx + 1,
              last_id: None,
              processed_rows: cp.processed_rows,
              batches_completed: cp.batches_completed,
            }
            update_migration_run_checkpoint_in_tx(
              tx,
              run.id,
              Some(next_cp),
              next_ts(),
            )
            cp = next_cp
          })
        }
        @runtime.ComputationTarget::Property(entity~, ..)
        | @runtime.ComputationTarget::Properties(record=entity, ..) => {
          let is_rel = controller
            .storage(@kernel.Cap::mint())
            .table_map(@kernel.Cap::mint())
            .is_relation_or_relation_view(entity)
          let binding_opt = find_schema_computation_binding(
            controller.schema,
            target,
          )
          let mut done_item = false
          while !done_item {
            heartbeat_lock_opt(lock_guard, driver, controller.now_ms())
            let (rows_read, used_set_sql, finished_item) = steps.step(
              by=Some(comp_manifest),
              async fn(tx, writes) {
                let is_first_batch = cp.last_id is None
                if is_first_batch {
                  clear_computation_internal_cache_in_tx(
                    controller.storage(@kernel.Cap::mint()),
                    tx,
                    owner,
                    clear_transform_state=clear_tf,
                  )
                  if try_recompute_computation_set_sql_in_tx(
                      controller,
                      tx,
                      owner,
                      binding_opt,
                      schema_spec_opt,
                      Some(stats_tracker),
                    ) {
                    match target {
                      Property(entity~, property~) =>
                        writes.whole_columns.push((entity, property))
                      Properties(record~, properties~) =>
                        for property in properties {
                          writes.whole_columns.push((record, property))
                        }
                      _ => ()
                    }
                    let next_cp : MigrationBatchCheckpoint = {
                      stage: "recompute",
                      item_index: item_idx + 1,
                      last_id: None,
                      processed_rows: cp.processed_rows,
                      batches_completed: cp.batches_completed,
                    }
                    update_migration_run_checkpoint_in_tx(
                      tx,
                      run.id,
                      Some(next_cp),
                      next_ts(),
                    )
                    cp = next_cp
                    return (0, true, true)
                  }
                }
                let rows = fetch_record_keyset_batch_in_tx(
                  controller.storage(@kernel.Cap::mint()),
                  tx,
                  entity,
                  cp.last_id,
                  batch_size,
                  stats=Some(stats_tracker),
                )
                let comp_ctx = controller.rebuild_context(
                  @kernel.Cap::mint(),
                  tx~,
                  now_ms=controller.now_ms(),
                  owner=@runtime.ComputationOwner::of_handle(handle),
                )
                let batch_events = writes.events
                for rec in rows {
                  let rid = rec.id().unwrap_or("")
                  if rid.length() == 0 {
                    continue
                  }
                  let out = handle.compute_full(comp_ctx, Some(rid)) catch {
                    err => raise MigrationError::Runtime(err)
                  }
                  apply_migration_computation_output_in_tx(
                    comp_ctx,
                    controller.storage(@kernel.Cap::mint()),
                    tx,
                    item.data_context,
                    owner,
                    Some(rid),
                    out,
                    is_prop_takeover &&
                    comp_manifest.computation_type != "Lookup",
                    batch_events,
                  )
                }
                let n_read = rows.length()
                let new_processed = cp.processed_rows + n_read.to_int64()
                let new_batches = if n_read > 0 {
                  cp.batches_completed + 1
                } else {
                  cp.batches_completed
                }
                let is_done = n_read < batch_size ||
                  extract_batch_last_id(rows, is_rel) is None
                let next_cp : MigrationBatchCheckpoint = if is_done {
                  {
                    stage: "recompute",
                    item_index: item_idx + 1,
                    last_id: None,
                    processed_rows: new_processed,
                    batches_completed: new_batches,
                  }
                } else {
                  {
                    stage: "recompute",
                    item_index: item_idx,
                    last_id: extract_batch_last_id(rows, is_rel),
                    processed_rows: new_processed,
                    batches_completed: new_batches,
                  }
                }
                update_migration_run_checkpoint_in_tx(
                  tx,
                  run.id,
                  Some(next_cp),
                  next_ts(),
                )
                cp = next_cp
                (n_read, false, is_done)
              },
            )
            if !used_set_sql && rows_read > 0 {
              check_recompute_batch_fault_opt(
                fault_injector,
                cp.batches_completed,
              )
            }
            if finished_item {
              done_item = true
            }
          }
        }
        _ => {
          // Entity/Relation targets are routed to atomic mode by `has_atomic_rollback_coupling`.
          heartbeat_lock_opt(lock_guard, driver, controller.now_ms())
          steps.step(by=Some(comp_manifest), async fn(tx, _) -> Unit {
            let next_cp : MigrationBatchCheckpoint = {
              stage: "recompute",
              item_index: item_idx + 1,
              last_id: None,
              processed_rows: cp.processed_rows,
              batches_completed: cp.batches_completed,
            }
            update_migration_run_checkpoint_in_tx(
              tx,
              run.id,
              Some(next_cp),
              next_ts(),
            )
            cp = next_cp
          })
        }
      }
      item_idx = cp.item_index
    }
  }

  // Stage 3: advance durable phase -> `computation-applied`
  heartbeat_lock_opt(lock_guard, driver, controller.now_ms())
  steps.step(async fn(tx, _) {
    check_fault_opt(
      fault_injector,
      MigrationFaultPoint::BeforeComputationApplied,
    )
    let done_cp : MigrationBatchCheckpoint = {
      stage: "recompute-done",
      item_index: meta.sorted_plan.length(),
      last_id: None,
      processed_rows: cp.processed_rows,
      batches_completed: cp.batches_completed,
    }
    update_migration_run_checkpoint_in_tx(tx, run.id, Some(done_cp), next_ts())
    update_migration_run_phase_in_tx(
      tx,
      run.id,
      MigrationPhase::ComputationApplied,
      MigrationRunStatus::Running,
      next_ts(),
    )
    cp = done_cp
  })
  check_fault_opt(fault_injector, MigrationFaultPoint::AfterComputationApplied)

  (invalidated_async_tasks, seeded)
}
