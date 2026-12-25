///|
/// Execution mode for `MigrationDeletionAudit`:
/// - `Simulate`: discovers cascade-aware deletion IDs inside a rolled-back transaction;
/// - `Enforce`: collects actual executed deletions during real migration for bidirectional audit.
#derive(Eq, Debug)
pub(all) enum MigrationAuditMode {
  Simulate
  Enforce
}

///|
/// Aggregated deleted record IDs collected for a single `(data_context, record_name)` pair.
#derive(Eq, Debug)
pub(all) struct AuditedDeletionEntry {
  data_context : String
  record_name : String
  ids : Array[String]
}

///|
/// Transactional collector for computation output deletions during migration simulation and execution.
pub struct MigrationDeletionAudit {
  mode : MigrationAuditMode
  collected : Map[String, AuditedDeletionEntry]
  /// What is in `collected`, as links that go with many rows are many.
  priv told : Map[String, Bool]
}

///|
pub fn MigrationDeletionAudit::new(
  mode : MigrationAuditMode,
) -> MigrationDeletionAudit {
  { mode, collected: Map([]), told: Map([]), }
}

///|
fn audit_scope_key(data_context : String, record_name : String?) -> String {
  data_context + ":" + record_name.unwrap_or("")
}

///|
pub fn MigrationDeletionAudit::record_deletion(
  self : MigrationDeletionAudit,
  data_context : String,
  record_name : String,
  id : String,
) -> Unit {
  if id.length() == 0 {
    return
  }
  let key = audit_scope_key(data_context, Some(record_name))
  let row = created_row_key(key, id)
  if self.told.contains(row) {
    return
  }
  self.told[row] = true
  match self.collected.get(key) {
    Some(entry) => entry.ids.push(id)
    None => self.collected.set(key, { data_context, record_name, ids: [id], })
  }
}

///|
/// Returns all collected deletion entries in deterministic sorted order with sorted IDs.
pub fn MigrationDeletionAudit::entries(
  self : MigrationDeletionAudit,
) -> Array[AuditedDeletionEntry] {
  let keys : Array[String] = []
  self.collected.each(fn(k, _v) { keys.push(k) })
  keys.sort()
  let out : Array[AuditedDeletionEntry] = []
  for k in keys {
    match self.collected.get(k) {
      Some(entry) =>
        out.push({
          data_context: entry.data_context,
          record_name: entry.record_name,
          ids: sorted_strings(entry.ids),
        })
      None => ()
    }
  }
  out
}

///|
/// The rows a rebuild deletes, found by trying it in a transaction that is rolled back.
priv struct CascadeDeletionScopeResult {
  entries : Array[DestructiveScopeEntry]
  /// Why it could not be tried; no entry names a row then.
  infeasible : MigrationError?
}

///|
/// Whether the target has `_isDeleted_`, alone or among other columns: a value
/// the computation gives there ends the existence of the row it is on. The one
/// definition of which computations on a row delete rows.
fn ComputationManifest::decides_existence(self : ComputationManifest) -> Bool {
  self.target_property == Some(@core.hard_deletion_property_name) ||
  self.target_properties.contains(@core.hard_deletion_property_name)
}

///|
/// Returns the pre-existing target record name whose actual `Delete` mutations produced
/// by `comp` MUST be audited regardless of `item.rebuild_output`.
/// Applies to `entity`/`relation` outputs and targets with `_isDeleted_` on records that
/// already existed in `previous_manifest` (excluding `ScopedSequence`).
fn get_auditable_deletion_record_name(
  comp : ComputationManifest,
  previous_manifest : MigrationManifest,
) -> String? {
  if comp.computation_type == "ScopedSequence" {
    return None
  }
  let candidate : String? = if comp.target_kind == "entity" ||
    comp.target_kind == "relation" ||
    comp.decides_existence() {
    Some(comp.target_record)
  } else {
    None
  }
  match candidate {
    Some(rec_name) =>
      if record_existed_in_manifest(previous_manifest, rec_name) {
        Some(rec_name)
      } else {
        None
      }
    None => None
  }
}

///|
/// Single source of truth for upfront destructive-scope approval applicability:
/// A rebuild item requires upfront destructive-scope surfacing even on 0 deletions if and only if:
/// 1. `item.rebuild_output == true` (`state-only` and `unchanged` do not surface superfluous
///    0-row approval prompts when they delete nothing);
/// 2. Its output can delete records (`entity`/`relation` output or a target with `_isDeleted_`);
/// 3. The deletable record type already existed in `previous_manifest` (records created in
///    the same migration have zero pre-existing rows and never require destructive approval).
fn get_destructive_scope_record_name(
  comp : ComputationManifest,
  item : ComputationRebuildItem,
  previous_manifest : MigrationManifest,
) -> String? {
  if !item.rebuild_output {
    return None
  }
  get_auditable_deletion_record_name(comp, previous_manifest)
}

///|
fn created_row_key(record_name : String, record_id : String) -> String {
  record_name + "\u0000" + record_id
}

///|
/// Whether `name` is a declared entity or relation that is not a view of others:
/// an event under the name of a view tells of a row that has been told already.
fn has_rows_of_its_own(schema : @core.Schema, name : String) -> Bool {
  schema.entities
  .iter()
  .any(e => e.name == name && e.filtered is None && e.merged is None) ||
  schema.relations
  .iter()
  .any(r => r.name == name && r.filtered is None && r.merged is None)
}

///|
/// Records computation output deletions from `events` into `audit`, covering EVERY
/// computation targeting a pre-existing `entity`/`relation` or a target with `_isDeleted_`
/// regardless of `item.rebuild_output`, and the rows that go with those: what depends on
/// them, and the links that have rows. Not told are filtered-view exits, links that are a
/// column of a row that stays, and rows created earlier in the same migration.
fn collect_audited_deletions(
  audit : MigrationDeletionAudit,
  storage : @storage.ERStorage,
  comp : ComputationManifest,
  _item : ComputationRebuildItem,
  events : Array[@storage.RecordMutationEvent],
  previous_manifest : MigrationManifest,
  created_in_migration~ : Map[String, Bool] = Map([]),
) -> Unit {
  let record_name = match
    get_auditable_deletion_record_name(comp, previous_manifest) {
    Some(rn) => rn
    None => return
  }

  // Check if `record_name` is an InlineForeignKey relation (where unlinking emits an
  // Update event clearing `fk_property` to NULL on `host_entity`).
  let inline_fk_info : (String, String)? = match
    storage
    .table_map(@kernel.Cap::mint())
    .get_relation(
      storage
      .table_map(@kernel.Cap::mint())
      .resolve_base_relation_name(record_name),
    ) {
    Some(rm) =>
      match rm.layout {
        @storage.RelationLayout::InlineForeignKey(
          host_entity~,
          fk_property~,
          ..
        ) => Some((host_entity, fk_property))
        _ => None
      }
    None => None
  }

  let told : Map[String, Bool] = Map([(record_name, true)])
  let is_told = fn(name : String) {
    told.get_or_init(name, () => {
      has_rows_of_its_own(storage.schema, name) &&
      record_existed_in_manifest(previous_manifest, name)
    })
  }

  for ev in events {
    if ev.kind == @core.MutationEventKind::Delete &&
      ev.record_id.length() > 0 &&
      is_told(ev.record_name) {
      if !created_in_migration.contains(
          created_row_key(ev.record_name, ev.record_id),
        ) {
        audit.record_deletion(comp.data_context, ev.record_name, ev.record_id)
      }
    } else {
      match inline_fk_info {
        Some((host_entity, fk_property)) =>
          if ev.kind == @core.MutationEventKind::Update &&
            ev.record_name == host_entity &&
            ev.record_id.length() > 0 &&
            ev.changed_keys.contains(fk_property) {
            let had_old = match ev.old_record {
              Some(old_r) =>
                match old_r.get(fk_property) {
                  Some(v) => !v.is_null()
                  None => false
                }
              None => false
            }
            let cleared_now = match ev.record {
              Some(new_r) =>
                match new_r.get(fk_property) {
                  Some(v) => v.is_null()
                  None => true
                }
              None => true
            }
            if had_old &&
              cleared_now &&
              !created_in_migration.contains(
                created_row_key(record_name, ev.record_id),
              ) {
              audit.record_deletion(
                comp.data_context,
                record_name,
                ev.record_id,
              )
            }
          }
        None => ()
      }
    }
  }
}

///|
/// Validates approved `DestructiveScope` decisions against an expected `actual_scope`.
/// When `id_exactness == true` (cascade simulation succeeded), enforces
/// bidirectional exact ID equality while allowing an approved empty scope (`ids == []`)
/// when zero deletions occur. When `id_exactness == false` (analytic fallback), enforces
/// decision presence and defers exact ID comparison to `assert_executed_deletions_approved`.
fn assert_destructive_scope_allowed(
  approved_diff : MigrationDiff,
  actual_scope : Array[DestructiveScopeEntry],
  id_exactness~ : Bool = true,
) -> Unit raise MigrationError {
  let approved_map : Map[String, (String, String?, Array[String])] = Map([])
  let takeover_contexts : Map[String, Bool] = Map([])
  for dec in approved_diff.decisions {
    match dec {
      MigrationDecision::DestructiveScope(data_context~, record_name~, ids~, ..) =>
        approved_map.set(
          audit_scope_key(data_context, record_name),
          (data_context, record_name, sorted_strings(ids)),
        )
      MigrationDecision::ComputationTakeover(data_context~, target_type~, ..) =>
        if !is_property_takeover_target(target_type) {
          takeover_contexts.set(data_context, true)
        }
      _ => ()
    }
  }

  let actual_map : Map[String, DestructiveScopeEntry] = Map([])
  for entry in actual_scope {
    actual_map.set(
      audit_scope_key(entry.data_context, entry.record_name),
      entry,
    )
  }

  if id_exactness {
    let app_keys : Array[String] = []
    approved_map.each(fn(k, _v) { app_keys.push(k) })
    app_keys.sort()
    for k in app_keys {
      match approved_map.get(k) {
        Some((dc, rn, app_ids)) =>
          if !takeover_contexts.contains(dc) &&
            !actual_map.contains(k) &&
            app_ids.length() > 0 {
            raise MigrationError::DestructiveComputedOutput(
              data_context=dc,
              record_name=rn,
              unexpected_ids=[],
              missing_ids=app_ids,
              reason="Destructive migration scope mismatch for " +
                dc +
                ": approved deletions [" +
                app_ids.join(", ") +
                "] will not execute",
            )
          }
        None => ()
      }
    }
  }

  let actual_keys : Array[String] = []
  actual_map.each(fn(k, _v) { actual_keys.push(k) })
  actual_keys.sort()
  for k in actual_keys {
    let item = match actual_map.get(k) {
      Some(v) => v
      None => continue
    }
    let actual_ids = sorted_strings(item.ids)
    match approved_map.get(k) {
      None =>
        raise MigrationError::DestructiveComputedOutput(
          data_context=item.data_context,
          record_name=item.record_name,
          unexpected_ids=actual_ids,
          missing_ids=[],
          reason="Destructive migration scope mismatch for " +
            item.data_context +
            ": no approved destructive-scope decision (expected deletions: [" +
            actual_ids.join(", ") +
            "])",
        )
      Some((_dc, _rn, app_ids)) =>
        if id_exactness {
          // unexpected_ids = actual deletions not approved; missing_ids = approved IDs not in actual deletions
          let (unapproved, unexecuted) = diff_id_sets(actual_ids, app_ids)
          if unapproved.length() > 0 || unexecuted.length() > 0 {
            raise MigrationError::DestructiveComputedOutput(
              data_context=item.data_context,
              record_name=item.record_name,
              unexpected_ids=unapproved,
              missing_ids=unexecuted,
              reason="Destructive migration scope mismatch for " +
                item.data_context +
                ": approved ids [" +
                app_ids.join(", ") +
                "] != expected deletions [" +
                actual_ids.join(", ") +
                "]",
            )
          }
        }
    }
  }
}

///|
/// Bidirectional execution-time deletion audit executed inside the migration `SERIALIZABLE`
/// transaction right before commit.
/// Raises `MigrationError::DestructiveComputedOutput` (aborting & rolling back the entire
/// transaction) if any executed deletion was not approved (`unexpected_ids`) or any approved
/// deletion did not execute (`missing_ids`).
fn assert_executed_deletions_approved(
  approved_diff : MigrationDiff,
  audit : MigrationDeletionAudit,
) -> Unit raise MigrationError {
  let approved_map : Map[String, (String, String?, Array[String])] = Map([])
  for dec in approved_diff.decisions {
    match dec {
      MigrationDecision::DestructiveScope(data_context~, record_name~, ids~, ..) =>
        approved_map.set(
          audit_scope_key(data_context, record_name),
          (data_context, record_name, sorted_strings(ids)),
        )
      _ => ()
    }
  }

  let all_keys_set : Map[String, Bool] = Map([])
  approved_map.each(fn(k, _v) { all_keys_set.set(k, true) })
  audit.collected.each(fn(k, _v) { all_keys_set.set(k, true) })
  let all_keys : Array[String] = []
  all_keys_set.each(fn(k, _v) { all_keys.push(k) })
  all_keys.sort()

  for k in all_keys {
    let (dc, rn, app_ids) = match approved_map.get(k) {
      Some(v) => v
      None =>
        match audit.collected.get(k) {
          Some(a) => (a.data_context, Some(a.record_name), [])
          None => continue
        }
    }
    let exec_ids = match audit.collected.get(k) {
      Some(a) => sorted_strings(a.ids)
      None => []
    }
    let (unexpected, missing) = diff_id_sets(exec_ids, app_ids)
    if unexpected.length() > 0 || missing.length() > 0 {
      raise MigrationError::DestructiveComputedOutput(
        data_context=dc,
        record_name=rn,
        unexpected_ids=unexpected,
        missing_ids=missing,
        reason="Destructive migration scope mismatch between executed and approved deletions for " +
          dc +
          " (" +
          rn.unwrap_or("?") +
          "): executed deletions [" +
          exec_ids.join(", ") +
          "] != approved ids [" +
          app_ids.join(", ") +
          "]; the migration transaction is rolled back (no data was destroyed).",
      )
    }
  }
}

///|
priv suberror SimulationRollbackSentinel {
  Rollback
  /// The rebuild cannot be tried.
  Infeasible(Error)
}

///|
fn make_simulation_diff(
  previous_manifest : MigrationManifest,
  next_manifest : MigrationManifest,
  decisions : Array[MigrationDecision],
) -> MigrationDiff {
  {
    version: 2,
    status: MigrationDiffStatus::Approved,
    from_model_hash: previous_manifest.model_hash,
    to_model_hash: next_manifest.model_hash,
    diff_hash: "",
    generator_version: migration_manifest_generator_version,
    summary: {
      change_count: 0,
      required_decision_count: 0,
      blocking_change_count: 0,
      computation_takeovers: [],
    },
    changes: [],
    required_decisions: [],
    decisions,
    safety: { blocking_changes: [], destructive_scopes: [], },
    compatibility: {
      from_model_hash: previous_manifest.model_hash,
      compatible: true,
      reasons: [],
    },
  }
}

///|
async fn simulate_cascade_deletion_scope_inner(
  controller : @runtime.Controller,
  previous_manifest : MigrationManifest,
  next_manifest : MigrationManifest,
  schema_plan : MigrationSchemaPlan,
  rebuild_plan : Array[ComputationRebuildItem],
  approved_diff~ : MigrationDiff? = None,
  provisional_decisions~ : Array[MigrationDecision] = [],
  handlers~ : MigrationHandlers = MigrationHandlers::empty(),
  dropped_tables~ : Map[String, Bool] = Map([]),
  propagate_faults~ : Bool = false,
  ignore_unsupported_index_methods~ : Bool = false,
) -> CascadeDeletionScopeResult raise MigrationError {
  let driver = controller.driver(@kernel.Cap::mint())
  let sim_diff = match approved_diff {
    Some(d) => d
    None =>
      make_simulation_diff(
        previous_manifest, next_manifest, provisional_decisions,
      )
  }
  let effective_dropped = if dropped_tables.length() > 0 {
    dropped_tables
  } else {
    collect_approved_dropped_tables(sim_diff, previous_manifest, next_manifest)
  }

  let audit = MigrationDeletionAudit::new(MigrationAuditMode::Simulate)
  let trial : Result[Unit, Error] = with_table_evolutions_tx(
    driver,
    previous_manifest,
    schema_plan,
    effective_dropped,
    async fn(tx) -> Result[Unit, Error] {
      try {
        // The transaction's clock reading for the rows the rebuild inserts.
        let tx_now_ms = controller.now_ms()
        let pre_catalog = introspect_database_catalog_in_tx(tx)
        apply_pre_recompute_ddl_in_tx(
          controller.storage(@kernel.Cap::mint()),
          tx,
          schema_plan,
          pre_catalog,
        )
        let pre_catalog = if sim_diff.decisions
          .iter()
          .any(d => d is UnclaimedLinks(..)) {
          let _ = settle_links_in_tx(
            tx,
            controller.storage(@kernel.Cap::mint()),
            previous_manifest,
            next_manifest,
            sim_diff,
          )
          introspect_database_catalog_in_tx(tx)
        } else {
          pre_catalog
        }
        apply_table_evolutions_in_tx(
          controller.storage(@kernel.Cap::mint()),
          tx,
          previous_manifest,
          schema_plan,
          pre_catalog,
          effective_dropped,
          // How exactly numbers are kept is asked before and after the trial.
          (_, _) => true,
        )
        drop_relation_indexes_in_tx(tx, schema_plan.relation_index_changes)
        apply_pre_recompute_constraint_cleanup_in_tx(
          tx,
          schema_plan,
          dropped_tables=effective_dropped,
        )
        backfill_new_fact_property_defaults_in_tx(
          controller,
          tx,
          schema_plan.fact_property_backfills,
          handlers,
        )
        let _ = run_migration_recomputations_in_tx(
          controller,
          tx,
          tx_now_ms,
          previous_manifest,
          next_manifest,
          sim_diff,
          rebuild_plan,
          handlers,
          audit=Some(audit),
        )
      } catch {
        err => raise SimulationRollbackSentinel::Infeasible(err)
      }
      // What the rows come to is known now. That the database does not take them is
      // told before the migration begins.
      if approved_diff is Some(approved) {
        let _ = settle_schema_in_tx(
          controller.storage(@kernel.Cap::mint()),
          tx,
          previous_manifest,
          approved,
          ignore_unsupported_index_methods~,
        )
      }
      raise SimulationRollbackSentinel::Rollback
    },
  ) catch {
    SimulationRollbackSentinel::Rollback => Ok(())
    SimulationRollbackSentinel::Infeasible(err) => Err(err)
    err => raise normalize_migration_error(err, "simulation")
  }
  if trial is Err(err) {
    match normalize_migration_error(err, "simulation") {
      MigrationError::FaultInjected(..) as fault if propagate_faults =>
        raise fault
      // Not that the trial cannot be run, only that it was not: the scope is not to be guessed.
      busy if connection_busy(busy) is Some(_) => raise busy
      err => return { entries: [], infeasible: Some(err), }
    }
  }

  let comp_by_id : Map[String, ComputationManifest] = Map([])
  for c in next_manifest.computations {
    comp_by_id.set(c.id, c)
  }
  let by_key : Map[String, DestructiveScopeEntry] = Map([])
  let target_by_context : Map[String, String] = Map([])
  for c in next_manifest.computations {
    target_by_context[c.data_context] = c.target_record
  }
  for a in audit.entries() {
    let k = audit_scope_key(a.data_context, Some(a.record_name))
    by_key.set(k, {
      data_context: a.data_context,
      record_name: Some(a.record_name),
      ids: a.ids.copy(),
      count: a.ids.length(),
      reason: match target_by_context.get(a.data_context) {
        Some(target) if target != a.record_name =>
          "deleted together with the rows of '" +
          target +
          "' they belong to (found by trying the rebuild in a rolled-back transaction)"
        _ =>
          "cascade-aware deletion scope (collected by executing the rebuild plan in a rolled-back transaction)"
      },
    })
  }
  // Ensure existing-host `_isDeleted_` computations with `rebuild_output == true` always
  // surface an explicit `DestructiveScopeEntry` (even when 0 rows matched), preserving the
  // approval existence gate and review visibility.
  for item in rebuild_plan {
    match comp_by_id.get(item.computation_id) {
      Some(c) if c.decides_existence() =>
        match get_destructive_scope_record_name(c, item, previous_manifest) {
          Some(rec_name) => {
            let k = audit_scope_key(c.data_context, Some(rec_name))
            if !by_key.contains(k) {
              by_key.set(k, {
                data_context: c.data_context,
                record_name: Some(rec_name),
                ids: [],
                count: 0,
                reason: "hard deletion computed property on existing record '" +
                rec_name +
                "' (cascade-aware simulation found 0 deletions)",
              })
            }
          }
          None => ()
        }
      _ => ()
    }
  }

  let keys : Array[String] = []
  by_key.each(fn(k, _v) { keys.push(k) })
  keys.sort()
  let out : Array[DestructiveScopeEntry] = []
  for k in keys {
    match by_key.get(k) {
      Some(e) => out.push(e)
      None => ()
    }
  }
  { entries: out, infeasible: None, }
}

///|
/// What may delete rows when the rebuild cannot be tried (e.g. an event-based computation
/// without its handler when the diff is made), and `why` not. Which rows is not guessed: an
/// approval names the rows that go, and none that stay.
async fn get_destructive_deletion_scope(
  driver : &@driver.DatabaseDriver,
  previous_manifest : MigrationManifest,
  next_manifest : MigrationManifest,
  rebuild_plan : Array[ComputationRebuildItem],
  why : String,
) -> Array[DestructiveScopeEntry] raise MigrationError {
  let comp_by_id : Map[String, ComputationManifest] = Map([])
  for c in next_manifest.computations {
    comp_by_id.set(c.id, c)
  }
  let out : Array[DestructiveScopeEntry] = []
  let seen : Map[String, Bool] = Map([])
  for item in rebuild_plan {
    match comp_by_id.get(item.computation_id) {
      None => ()
      Some(c) =>
        match get_destructive_scope_record_name(c, item, previous_manifest) {
          None => ()
          Some(rec_name) => {
            let k = audit_scope_key(c.data_context, Some(rec_name))
            if seen.contains(k) {
              continue
            }
            seen.set(k, true)
            let live_ids = query_live_record_ids(
              driver, previous_manifest, rec_name,
            )
            if c.decides_existence() || !live_ids.is_empty() {
              out.push({
                data_context: c.data_context,
                record_name: Some(rec_name),
                ids: [],
                count: live_ids.length(),
                reason: "the rebuild of '" +
                c.data_context +
                "' may delete rows of '" +
                rec_name +
                "', which has " +
                live_ids.length().to_string() +
                "; which ones is not known, as it could not be tried (" +
                why +
                "). With that among the handlers given to generate_migration_diff they are listed. Approved like this no row may go: migrate refuses before it begins and lists those that would",
              })
            }
          }
        }
    }
  }
  out
}

///|
/// Cascade-aware deletion scope entry point:
/// 1. Fast-paths to empty exact scope when no item in `rebuild_plan` can delete stored rows;
/// 2. Attempts `simulate_cascade_deletion_scope_inner` in a rolled-back `SERIALIZABLE` transaction;
/// 3. Falls back to `get_destructive_deletion_scope`, which names no row, if it cannot be tried.
async fn get_cascade_aware_deletion_scope(
  controller : @runtime.Controller,
  previous_manifest : MigrationManifest,
  next_manifest : MigrationManifest,
  schema_plan : MigrationSchemaPlan,
  rebuild_plan : Array[ComputationRebuildItem],
  approved_diff~ : MigrationDiff? = None,
  provisional_decisions~ : Array[MigrationDecision] = [],
  handlers~ : MigrationHandlers = MigrationHandlers::empty(),
  dropped_tables~ : Map[String, Bool] = Map([]),
  ignore_unsupported_index_methods~ : Bool = false,
) -> CascadeDeletionScopeResult raise MigrationError {
  let comp_by_id : Map[String, ComputationManifest] = Map([])
  for c in next_manifest.computations {
    comp_by_id.set(c.id, c)
  }
  let state_remap_ctxs : Map[String, Bool] = Map([])
  match approved_diff {
    Some(d) =>
      for dec in d.decisions {
        match dec {
          MigrationDecision::StateGraphMapping(data_context~, ..) =>
            state_remap_ctxs.set(data_context, true)
          _ => ()
        }
      }
    None =>
      for dec in provisional_decisions {
        match dec {
          MigrationDecision::StateGraphMapping(data_context~, ..) =>
            state_remap_ctxs.set(data_context, true)
          _ => ()
        }
      }
  }
  // The rows they become are to be tried against the rules of the relation they become.
  let mut may_delete = approved_diff is Some(d) &&
    d.decisions.iter().any(decision => decision is UnclaimedLinks(..))
  for item in rebuild_plan {
    match comp_by_id.get(item.computation_id) {
      Some(c) if get_destructive_scope_record_name(c, item, previous_manifest)
        is Some(_) ||
        (
          !item.rebuild_output &&
          state_remap_ctxs.contains(c.data_context) &&
          get_auditable_deletion_record_name(c, previous_manifest) is Some(_)
        ) => {
        may_delete = true
        break
      }
      _ => ()
    }
  }
  if !may_delete {
    return { entries: [], infeasible: None, }
  }
  let tried = simulate_cascade_deletion_scope_inner(
    controller,
    previous_manifest,
    next_manifest,
    schema_plan,
    rebuild_plan,
    approved_diff~,
    provisional_decisions~,
    handlers~,
    dropped_tables~,
    propagate_faults=true,
    ignore_unsupported_index_methods~,
  )
  guard tried.infeasible is Some(err) else { return tried }
  let entries = get_destructive_deletion_scope(
    controller.driver(@kernel.Cap::mint()),
    previous_manifest,
    next_manifest,
    rebuild_plan,
    err.message(),
  )
  { entries, infeasible: Some(err), }
}
