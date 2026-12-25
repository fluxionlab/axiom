///|
/// Creates an `Approved` copy of a generated `MigrationDiff` with the supplied operator
/// `decisions`, preserving `diff_hash`, `changes`, `required_decisions`, and `safety`.
pub fn approve_migration_diff(
  diff : MigrationDiff,
  decisions : Array[MigrationDecision],
) -> MigrationDiff {
  { ..diff, status: MigrationDiffStatus::Approved, decisions, }
}

///|
fn find_computation_manifest(
  manifest : MigrationManifest,
  comp_id : String,
) -> ComputationManifest? {
  for c in manifest.computations {
    if c.id == comp_id {
      return Some(c)
    }
  }
  None
}

///|
fn find_computation_manifest_by_context(
  manifest : MigrationManifest,
  data_context : String,
) -> ComputationManifest? {
  for c in manifest.computations {
    if c.data_context == data_context {
      return Some(c)
    }
  }
  None
}

///|
fn build_approved_rebuild_plan(
  previous_manifest : MigrationManifest,
  next_manifest : MigrationManifest,
  approved_diff : MigrationDiff,
) -> Array[ComputationRebuildItem] raise MigrationError {
  let seed_output : Map[String, Bool] = Map([])
  let seed_state_only : Map[String, Bool] = Map([])
  let seed_state_remap : Map[String, Bool] = Map([])
  let prev_comp_ids : Map[String, Bool] = Map([])
  for c in previous_manifest.computations {
    prev_comp_ids.set(c.id, true)
  }
  let next_comp_by_id : Map[String, ComputationManifest] = Map([])
  let next_comp_by_ctx : Map[String, ComputationManifest] = Map([])
  for c in next_manifest.computations {
    next_comp_by_id.set(c.id, c)
    next_comp_by_ctx.set(c.data_context, c)
  }

  let has_scoped_seq_approval = fn(comp_id : String) -> Bool {
    for d in approved_diff.decisions {
      match d {
        MigrationDecision::ScopedSequenceSeed(id~, ..) if id == comp_id =>
          return true
        MigrationDecision::ScopedSequenceNoSeed(id~, ..) if id == comp_id =>
          return true
        _ => ()
      }
    }
    false
  }

  let preserve_takeover_ids : Map[String, Bool] = Map([])
  for dec in approved_diff.decisions {
    match dec {
      MigrationDecision::ComputationTakeover(
        computation_id~,
        old_data_strategy~,
        ..
      ) =>
        match TakeoverStrategy::parse(old_data_strategy) {
          Some(TakeoverStrategy::TakeoverPreserveExisting) =>
            preserve_takeover_ids.set(computation_id, true)
          _ => ()
        }
      _ => ()
    }
  }

  for dec in approved_diff.decisions {
    match dec {
      MigrationDecision::Computation(id~, decision~, ..) =>
        match decision {
          ComputationDecisionKind::Changed =>
            if preserve_takeover_ids.contains(id) {
              seed_state_only.set(id, true)
            } else {
              seed_output.set(id, true)
            }
          ComputationDecisionKind::StateOnly => seed_state_only.set(id, true)
          ComputationDecisionKind::Unchanged => ()
          ComputationDecisionKind::Unrebuildable =>
            match next_comp_by_id.get(id) {
              Some(comp) => {
                let exempt_scoped_seq = comp.computation_type ==
                  "ScopedSequence" &&
                  has_scoped_seq_approval(id)
                if exempt_scoped_seq {
                  // It gives numbers to the rows that have none, and what reads
                  // the numbers comes after it.
                  seed_output.set(id, true)
                } else {
                  raise MigrationError::UnrebuildableComputation(
                    data_context=comp.data_context,
                    computation_id=comp.id,
                    reason="Computation '" +
                      comp.id +
                      "' (" +
                      comp.data_context +
                      ") was marked unrebuildable and blocks migration",
                  )
                }
              }
              // Unknown computation IDs are rejected with InvalidApprovedDiff in the decision loop
              None => ()
            }
        }
      MigrationDecision::StateGraphMapping(data_context~, ..) =>
        match next_comp_by_ctx.get(data_context) {
          Some(c) => seed_state_remap.set(c.id, true)
          None => ()
        }
      _ => ()
    }
  }

  // Every newly added computation must be approved as Changed or StateOnly (except
  // ScopedSequence approved as Unrebuildable with a valid seed or no-seed decision).
  for c in next_manifest.computations {
    if !prev_comp_ids.contains(c.id) &&
      !seed_output.contains(c.id) &&
      !seed_state_only.contains(c.id) {
      if c.computation_type == "ScopedSequence" {
        let mut approved_unrebuildable = false
        for d in approved_diff.decisions {
          match d {
            MigrationDecision::Computation(
              id~,
              decision=ComputationDecisionKind::Unrebuildable,
              ..
            ) if id == c.id => approved_unrebuildable = true
            _ => ()
          }
        }
        if approved_unrebuildable && has_scoped_seq_approval(c.id) {
          continue
        }
        raise MigrationError::UnrebuildableComputation(
          data_context=c.data_context,
          computation_id=c.id,
          reason="ScopedSequence '" +
            c.id +
            "' is an allocation computation and requires an approved scoped-sequence-seed or scoped-sequence-no-seed decision",
        )
      }
      raise MigrationError::InvalidApprovedDiff(
        message="New computation '" +
          c.id +
          "' (" +
          c.data_context +
          ") requires an approved 'changed' computation decision",
      )
    }
  }

  build_affected_rebuild_plan_from_seeds(
    previous_manifest,
    next_manifest,
    seed_output,
    seed_state_only,
    seed_state_remap_ids=seed_state_remap,
    preserve_takeover_ids~,
    other_links=approved_diff.decisions.filter_map(decision => {
      match decision {
        UnclaimedLinks(relation~, ..) => Some(relation)
        _ => None
      }
    }),
  )
}

///|
fn effective_requirements_for_approved_plan(
  expected_diff : MigrationDiff,
  previous_manifest : MigrationManifest,
  next_manifest : MigrationManifest,
  approved_rebuild_plan : Array[ComputationRebuildItem],
  live_destructive_ids : Map[String, Array[String]],
  live_destructive_scopes~ : Array[DestructiveScopeEntry] = [],
  use_simulated_scopes~ : Bool = false,
) -> Array[MigrationDecisionRequirement] {
  let output_rebuild_contexts : Map[String, Bool] = Map([])
  for item in approved_rebuild_plan {
    if item.rebuild_output {
      output_rebuild_contexts.set(item.data_context, true)
    }
  }
  let takeover_contexts : Map[String, Bool] = Map([])
  for req in expected_diff.required_decisions {
    match req {
      MigrationDecisionRequirement::ComputationTakeover(data_context~, ..) =>
        takeover_contexts.set(data_context, true)
      _ => ()
    }
  }

  let out_map : Map[String, MigrationDecisionRequirement] = Map([])
  for req in expected_diff.required_decisions {
    let keep = match req {
      MigrationDecisionRequirement::EventRebuildHandler(data_context~, ..) =>
        output_rebuild_contexts.contains(data_context)
      MigrationDecisionRequirement::AsyncCompletionHandler(data_context~, ..) =>
        output_rebuild_contexts.contains(data_context)
      MigrationDecisionRequirement::DestructiveScope(data_context~, ..) =>
        if use_simulated_scopes {
          takeover_contexts.contains(data_context)
        } else {
          takeover_contexts.contains(data_context) ||
          output_rebuild_contexts.contains(data_context)
        }
      _ => true
    }
    if keep {
      out_map.set(requirement_key(req), req)
    }
  }

  if use_simulated_scopes {
    for entry in live_destructive_scopes {
      let req = MigrationDecisionRequirement::DestructiveScope(
        data_context=entry.data_context,
        record_name=entry.record_name,
        ids=entry.ids.copy(),
        reason=entry.reason,
      )
      let k = requirement_key(req)
      if !out_map.contains(k) {
        out_map.set(k, req)
      }
    }
  }

  // Ensure any computation scheduled with rebuild_output=true has its handler requirements
  let comp_by_id : Map[String, ComputationManifest] = Map([])
  for c in next_manifest.computations {
    comp_by_id.set(c.id, c)
  }
  for item in approved_rebuild_plan {
    if !item.rebuild_output {
      continue
    }
    match comp_by_id.get(item.computation_id) {
      None => ()
      Some(c) => {
        if c.computation_type == "ScopedSequence" {
          continue
        }
        if c.is_event_based {
          let req = MigrationDecisionRequirement::EventRebuildHandler(
            data_context=c.data_context,
            reason="event-based computation needs an external migration rebuild handler",
          )
          let k = requirement_key(req)
          if !out_map.contains(k) {
            out_map.set(k, req)
          }
        }
        if c.is_async {
          let req = MigrationDecisionRequirement::AsyncCompletionHandler(
            data_context=c.data_context,
            reason="async computation needs an external migration completion handler",
          )
          let k = requirement_key(req)
          if !out_map.contains(k) {
            out_map.set(k, req)
          }
        }
        if !use_simulated_scopes &&
          c.decides_existence() &&
          record_existed_in_manifest(previous_manifest, c.target_record) {
          let k = "destructive-scope:" + c.data_context + ":" + c.target_record
          if !out_map.contains(k) {
            let live_ids = match live_destructive_ids.get(c.data_context) {
              Some(ids) => ids.copy()
              None => []
            }
            out_map.set(
              k,
              MigrationDecisionRequirement::DestructiveScope(
                data_context=c.data_context,
                record_name=Some(c.target_record),
                ids=live_ids,
                reason="hard-deletion computed property on existing record '" +
                  c.target_record +
                  "' requires approved destructive-scope decision",
              ),
            )
          }
        }
      }
    }
  }

  let keys : Array[String] = []
  out_map.each(fn(k, _v) { keys.push(k) })
  keys.sort()
  let out : Array[MigrationDecisionRequirement] = []
  for k in keys {
    match out_map.get(k) {
      Some(r) => out.push(r)
      None => ()
    }
  }
  out
}

///|
fn get_recompute_blocking_changes(
  previous_manifest : MigrationManifest,
  next_manifest : MigrationManifest,
  approved_diff : MigrationDiff,
  handlers : MigrationHandlers,
  rebuild_plan : Array[ComputationRebuildItem],
) -> Array[StorageBlockingChange] {
  let blocking : Array[StorageBlockingChange] = []
  let comp_by_id : Map[String, ComputationManifest] = Map([])
  for c in next_manifest.computations {
    comp_by_id.set(c.id, c)
  }

  let has_event_handler = fn(dc : String) -> Bool {
    for d in approved_diff.decisions {
      match d {
        MigrationDecision::EventRebuildHandler(data_context~, handler_ref~, ..) if data_context ==
          dc => return handlers.event_rebuild.contains(handler_ref)
        _ => ()
      }
    }
    false
  }
  let has_async_handler = fn(dc : String) -> Bool {
    for d in approved_diff.decisions {
      match d {
        MigrationDecision::AsyncCompletionHandler(
          data_context~,
          handler_ref~,
          ..
        ) if data_context == dc =>
          return handlers.async_completion.contains(handler_ref)
        _ => ()
      }
    }
    false
  }
  let has_destructive_scope = fn(dc : String) -> Bool {
    for d in approved_diff.decisions {
      match d {
        MigrationDecision::DestructiveScope(data_context~, ..) if data_context ==
          dc => return true
        _ => ()
      }
    }
    false
  }

  // Also check any changed ScopedSequence that did not get a seed or no-seed decision
  let prev_by_id : Map[String, ComputationManifest] = Map([])
  for c in previous_manifest.computations {
    prev_by_id.set(c.id, c)
  }
  for seq in next_manifest.sequences {
    let needs_init = match prev_by_id.get(seq.id) {
      None => true
      Some(old_c) =>
        old_c.allocation_signature != Some(seq.allocation_signature)
    }
    if needs_init {
      let mut has_seed_or_no_seed = false
      for d in approved_diff.decisions {
        match d {
          MigrationDecision::ScopedSequenceSeed(id~, ..) if id == seq.id =>
            has_seed_or_no_seed = true
          MigrationDecision::ScopedSequenceNoSeed(id~, ..) if id == seq.id =>
            has_seed_or_no_seed = true
          _ => ()
        }
      }
      if !has_seed_or_no_seed {
        blocking.push({
          kind: BlockingChangeKind::UnrebuildableComputation,
          logical_path: seq.data_context,
          computation_id: Some(seq.id),
          old_physical_path: None,
          new_physical_path: None,
          reason: "ScopedSequence '" +
          seq.sequence_name +
          "' is an allocation computation and cannot be rebuilt without an approved scoped-sequence-seed or scoped-sequence-no-seed decision",
        })
      }
    }
  }

  for item in rebuild_plan {
    if !item.rebuild_output {
      continue
    }
    match comp_by_id.get(item.computation_id) {
      None => ()
      Some(c) => {
        if c.computation_type == "ScopedSequence" {
          continue
        }
        if c.decides_existence() &&
          record_existed_in_manifest(previous_manifest, c.target_record) &&
          !has_destructive_scope(c.data_context) {
          blocking.push({
            kind: BlockingChangeKind::DestructiveComputedOutput,
            logical_path: c.data_context,
            computation_id: Some(c.id),
            old_physical_path: None,
            new_physical_path: None,
            reason: "destructive computed output '" +
            c.data_context +
            "' requires an approved destructive-scope decision",
          })
        }
        if c.is_async && !has_async_handler(c.data_context) {
          blocking.push({
            kind: BlockingChangeKind::AsyncComputation,
            logical_path: c.data_context,
            computation_id: Some(c.id),
            old_physical_path: None,
            new_physical_path: None,
            reason: "async computation '" +
            c.data_context +
            "' requires an approved async-completion-handler decision and registered handler",
          })
        }
        if (c.target_kind == "entity" || c.target_kind == "relation") &&
          (c.computation_type != "Transform" || c.is_event_based) &&
          !has_event_handler(c.data_context) {
          blocking.push({
            kind: BlockingChangeKind::UnrebuildableComputation,
            logical_path: c.data_context,
            computation_id: Some(c.id),
            old_physical_path: None,
            new_physical_path: None,
            reason: "entity/relation computed output '" +
            c.data_context +
            "' requires a data-based Transform or an approved event-rebuild-handler",
          })
        }
        if c.is_event_based && !has_event_handler(c.data_context) {
          blocking.push({
            kind: BlockingChangeKind::UnrebuildableComputation,
            logical_path: c.data_context,
            computation_id: Some(c.id),
            old_physical_path: None,
            new_physical_path: None,
            reason: "event-based computation '" +
            c.data_context +
            "' requires an approved event-rebuild-handler decision and registered handler",
          })
        }
      }
    }
  }
  blocking
}

///|
/// The changes to the storage that no decision of `approved_diff` makes possible.
fn blocking_whatever_is_decided(
  expected_diff : MigrationDiff,
  approved_diff : MigrationDiff,
) -> Array[StorageBlockingChange] {
  expected_diff.safety.blocking_changes.filter(b => {
    !(is_removed_fact_record_blocking(b) &&
    approved_diff.decisions
    .iter()
    .any(d => {
      d is EmptyFactRecordRemoval(record_name~, ..) &&
      record_name == b.logical_path
    }))
  })
}

///|
fn raise_on_blocking_changes(
  blocking : Array[StorageBlockingChange],
) -> Unit raise MigrationError {
  if blocking.length() == 0 {
    return
  }
  let first = blocking[0]
  match first.kind {
    BlockingChangeKind::PhysicalPathMove
    | BlockingChangeKind::UnsupportedDestructiveSchemaChange =>
      raise MigrationError::PhysicalLayoutChange(
        logical_path=first.logical_path,
        old_physical_path=first.old_physical_path,
        new_physical_path=first.new_physical_path,
        reason=first.reason,
      )
    BlockingChangeKind::UnrebuildableComputation =>
      raise MigrationError::UnrebuildableComputation(
        data_context=first.logical_path,
        computation_id=first.computation_id.unwrap_or(first.logical_path),
        reason=first.reason,
      )
    BlockingChangeKind::AsyncComputation =>
      raise MigrationError::AsyncMigrationComputation(
        data_context=first.logical_path,
        computation_id=first.computation_id.unwrap_or(first.logical_path),
        reason=first.reason,
      )
    BlockingChangeKind::DestructiveComputedOutput =>
      raise MigrationError::DestructiveComputedOutput(
        data_context=first.logical_path,
        record_name=None,
        unexpected_ids=[],
        missing_ids=[],
        reason=first.reason,
      )
  }
}

///|
fn diff_id_sets(
  approved_ids : Array[String],
  expected_ids : Array[String],
) -> (Array[String], Array[String]) {
  let app_sorted = sorted_strings(approved_ids)
  let exp_sorted = sorted_strings(expected_ids)
  let unexpected : Array[String] = []
  let missing : Array[String] = []
  for id in app_sorted {
    if !exp_sorted.contains(id) && !unexpected.contains(id) {
      unexpected.push(id)
    }
  }
  for id in exp_sorted {
    if !app_sorted.contains(id) && !missing.contains(id) {
      missing.push(id)
    }
  }
  (unexpected, missing)
}

///|
/// Pure validation of an `approved_diff` against `previous_manifest`, `next_manifest`,
/// `handlers`, and a freshly computed `expected_diff`.
/// Returns the approved `Array[ComputationRebuildItem]` on success, or raises a typed
/// `MigrationError` on any staleness, tampering, missing/extra/invalid decision,
/// constraint fingerprint drift, handler absence, or blocking condition.

///|
fn approved_changes_match_expected(
  approved_changes : Array[MigrationChange],
  expected_changes : Array[MigrationChange],
  previous_manifest : MigrationManifest,
  next_manifest : MigrationManifest,
  live_catalog : DatabaseCatalog?,
  resuming_checkpointed_run~ : Bool = false,
) -> Bool {
  if approved_changes == expected_changes {
    return true
  }
  let catalog = match live_catalog {
    Some(c) => c
    None => return false
  }
  // Every change currently expected MUST still be present verbatim in approved_changes.
  let approved_by_key : Map[String, MigrationChange] = Map([])
  for ch in approved_changes {
    approved_by_key.set(change_key(ch), ch)
  }
  let expected_by_key : Map[String, MigrationChange] = Map([])
  for ch in expected_changes {
    let k = change_key(ch)
    expected_by_key.set(k, ch)
    match approved_by_key.get(k) {
      Some(ach) if ach == ch => ()
      Some(
        MigrationChange::ComputationTakeover(
          id=aid,
          data_context=adc,
          computation_id=acid,
          target_type=att,
          expected_host_count=ahost,
          reason=areason,
          ..
        ),
      ) if resuming_checkpointed_run && is_property_takeover_target(att) =>
        match ch {
          MigrationChange::ComputationTakeover(
            id=eid,
            data_context=edc,
            computation_id=ecid,
            target_type=ett,
            expected_host_count=ehost,
            reason=ereason,
            ..
          ) if aid == eid &&
            adc == edc &&
            acid == ecid &&
            att == ett &&
            ahost == ehost &&
            areason == ereason => ()
          _ => return false
        }
      _ => return false
    }
  }
  // Any extra change in approved_changes is permitted ONLY if it is an Added constraint on a
  // brand-new table (absent from previous_manifest, present in next_manifest) that was already
  // materialized during an interrupted `schema-applied` pre-recompute DDL phase (e.g. inline
  // NonNull CHECK or EntityIdentity index).
  let prev_tables : Map[String, Bool] = Map([])
  for t in previous_manifest.storage.tables {
    prev_tables.set(t.table_name, true)
  }
  let next_tables : Map[String, Bool] = Map([])
  for t in next_manifest.storage.tables {
    next_tables.set(t.table_name, true)
  }
  for ch in approved_changes {
    let k = change_key(ch)
    if expected_by_key.contains(k) {
      continue
    }
    match ch {
      // Done, by this run before it was interrupted or by hand
      TextCollation(..) => ()
      MigrationChange::Constraint(
        change_type=ChangeType::Added,
        table_name~,
        physical_name~,
        ..
      ) => {
        if prev_tables.contains(table_name) || !next_tables.contains(table_name) {
          return false
        }
        match catalog.tables.get(table_name) {
          Some(cat_tbl) =>
            if !cat_tbl.indexes.contains(physical_name) &&
              !cat_tbl.checks.contains(physical_name) {
              return false
            }
          None => return false
        }
      }
      _ => return false
    }
  }
  true
}

///|
fn validate_approved_diff_pure(
  approved_diff_opt : MigrationDiff?,
  previous_manifest : MigrationManifest,
  next_manifest : MigrationManifest,
  handlers : MigrationHandlers,
  expected_diff : MigrationDiff,
  live_destructive_ids~ : Map[String, Array[String]] = Map([]),
  live_destructive_scopes~ : Array[DestructiveScopeEntry] = [],
  use_simulated_scopes~ : Bool = false,
  destructive_scope_exact~ : Bool = true,
  live_catalog~ : DatabaseCatalog? = None,
  resuming_checkpointed_run~ : Bool = false,
) -> Array[ComputationRebuildItem] raise MigrationError {
  let approved_diff = match approved_diff_opt {
    Some(d) => d
    None =>
      raise MigrationError::InvalidApprovedDiff(
        message="Migration requires an approved diff. Call generate_migration_diff(), review it, approve it, then pass it to migrate().",
      )
  }
  if approved_diff.version != 2 {
    raise MigrationError::InvalidApprovedDiff(
      message="Invalid migration approved_diff version: expected 2, got " +
        approved_diff.version.to_string(),
    )
  }
  if approved_diff.generator_version != migration_manifest_generator_version {
    raise MigrationError::UnsupportedGeneratorVersion(
      expected=migration_manifest_generator_version,
      actual=approved_diff.generator_version,
      message="approved_diff generator_version mismatch",
    )
  }
  if approved_diff.status != MigrationDiffStatus::Approved {
    raise MigrationError::InvalidApprovedDiff(
      message="Migration approved_diff must have status Approved (got " +
        approved_diff.status.as_str() +
        ")",
    )
  }
  if approved_diff.from_model_hash != previous_manifest.model_hash {
    raise MigrationError::InvalidApprovedDiff(
      message="Migration approved_diff is stale: from_model_hash '" +
        approved_diff.from_model_hash +
        "' does not match current database manifest '" +
        previous_manifest.model_hash +
        "'",
    )
  }
  if approved_diff.to_model_hash != next_manifest.model_hash {
    raise MigrationError::InvalidApprovedDiff(
      message="Migration approved_diff is stale: to_model_hash '" +
        approved_diff.to_model_hash +
        "' does not match current declared schema '" +
        next_manifest.model_hash +
        "'",
    )
  }
  let recomputed_hash = compute_migration_diff_hash(approved_diff)
  if approved_diff.diff_hash != recomputed_hash {
    raise MigrationError::InvalidApprovedDiff(
      message="Migration approved_diff diff_hash mismatch (expected " +
        recomputed_hash +
        ", got " +
        approved_diff.diff_hash +
        "): diff was tampered with after generation",
    )
  }

  // Check duplicate decision keys before anything else
  let decision_keys : Map[String, Bool] = Map([])
  for dec in approved_diff.decisions {
    let k = decision_key(dec)
    if decision_keys.contains(k) {
      raise MigrationError::InvalidApprovedDiff(
        message="Duplicate migration decision: " + k,
      )
    }
    decision_keys.set(k, true)
  }

  let change_keys : Map[String, Bool] = Map([])
  for ch in expected_diff.changes {
    change_keys.set(change_key(ch), true)
  }

  // Compute approved rebuild plan (also checks newly added computations are approved)
  let rebuild_plan = build_approved_rebuild_plan(
    previous_manifest, next_manifest, approved_diff,
  )

  let takeover_contexts : Map[String, Bool] = Map([])
  for req in expected_diff.required_decisions {
    match req {
      MigrationDecisionRequirement::ComputationTakeover(data_context~, ..) =>
        takeover_contexts.set(data_context, true)
      _ => ()
    }
  }

  let effective_reqs = effective_requirements_for_approved_plan(
    expected_diff,
    previous_manifest,
    next_manifest,
    rebuild_plan,
    live_destructive_ids,
    live_destructive_scopes~,
    use_simulated_scopes~,
  ).filter(requirement => {
    // Rows that stay need no approval of their deletion.
    !(requirement is DestructiveScope(data_context~, ..) &&
    approved_diff.decisions
    .iter()
    .any(decision => {
      decision is ComputationTakeover(data_context=kept, old_data_strategy~, ..) &&
      kept == data_context &&
      TakeoverStrategy::parse(old_data_strategy)
      is Some(TakeoverPreserveExisting)
    }))
  })
  let req_map : Map[String, MigrationDecisionRequirement] = Map([])
  for req in effective_reqs {
    req_map.set(requirement_key(req), req)
  }

  // Nothing is asked for that would be decided on in vain.
  raise_on_blocking_changes(
    blocking_whatever_is_decided(expected_diff, approved_diff),
  )
  require_unfinished_work_decided(
    expected_diff.required_decisions,
    decision_keys,
  )
  require_links_decided(expected_diff.required_decisions, decision_keys)

  // Validate every supplied decision
  for dec in approved_diff.decisions {
    let k = decision_key(dec)
    match dec {
      MigrationDecision::Computation(id~, data_context~, ..) => {
        if !change_keys.contains("computation:" + id) {
          raise MigrationError::InvalidApprovedDiff(
            message="Migration decision references a computation not present in diff: " +
              id,
          )
        }
        match find_computation_manifest(next_manifest, id) {
          None =>
            raise MigrationError::InvalidApprovedDiff(
              message="Migration decision references unknown computation: " + id,
            )
          Some(c) =>
            if c.data_context != data_context {
              raise MigrationError::InvalidApprovedDiff(
                message="Migration computation decision data_context mismatch for " +
                  id,
              )
            }
        }
      }
      MigrationDecision::ComputationTakeover(
        data_context~,
        computation_id~,
        target_type~,
        old_data_strategy~,
        expected_existing_count~,
        expected_host_count~,
        ..
      ) => {
        let req = match req_map.get(k) {
          Some(MigrationDecisionRequirement::ComputationTakeover(..) as r) => r
          _ =>
            raise MigrationError::InvalidApprovedDiff(
              message="Computation takeover decision does not match a required review item: " +
                data_context,
            )
        }
        let strategy = match TakeoverStrategy::parse(old_data_strategy) {
          Some(s) => s
          None =>
            raise MigrationError::InvalidApprovedDiff(
              message="Invalid computation takeover old_data_strategy '" +
                old_data_strategy +
                "' for " +
                data_context +
                " (expected 'takeover-with-backfill', 'takeover-preserve-existing', or 'discard-and-rebuild')",
            )
        }
        if expected_existing_count < 0 {
          raise MigrationError::InvalidApprovedDiff(
            message="Invalid negative expected_existing_count for computation takeover " +
              data_context,
          )
        }
        match expected_host_count {
          Some(hc) if hc < 0 =>
            raise MigrationError::InvalidApprovedDiff(
              message="Invalid negative expected_host_count for computation takeover " +
                data_context,
            )
          _ => ()
        }
        let comp = match
          find_computation_manifest(next_manifest, computation_id) {
          Some(c) if c.data_context == data_context => c
          _ =>
            raise MigrationError::InvalidApprovedDiff(
              message="Computation takeover references unknown computation: " +
                computation_id,
            )
        }
        if strategy == TakeoverStrategy::TakeoverPreserveExisting &&
          keeps_account_of_rows(comp) {
          raise MigrationError::InvalidApprovedDiff(
            message="Computation takeover strategy 'takeover-preserve-existing' is not for " +
              data_context +
              ": the Transform makes its rows from the data, and would not know those there are for its own",
          )
        }
        if strategy == TakeoverStrategy::TakeoverPreserveExisting &&
          comp.computation_type == "KeyedProjection" &&
          !approved_diff.decisions
          .iter()
          .any(kept => {
            kept
            is UnclaimedComputationState(computation_id=id, decision=Keep, ..) &&
            id == computation_id
          }) {
          raise MigrationError::InvalidApprovedDiff(
            message="Computation takeover strategy 'takeover-preserve-existing' is not for " +
              data_context +
              " without the state of the projection: which sources each of its rows is from is kept there and nowhere else. Decide to keep the state under its id; where there is none, the rows cannot stay",
          )
        }
        if takeover_target_type_for_comp(comp) != target_type {
          raise MigrationError::InvalidApprovedDiff(
            message="Computation takeover target_type does not match data_context: " +
              data_context,
          )
        }
        if !is_fact_to_computation_takeover(
            previous_manifest, next_manifest, comp,
          ) {
          raise MigrationError::InvalidApprovedDiff(
            message="Computation takeover can only replace previous fact authority: " +
              data_context,
          )
        }
        // Verify live count matches requirement snapshot (on a resumed checkpointed batched run,
        // earlier committed batches may already have populated/overwritten target property values,
        // so allow `expected_existing_count` drift while still enforcing `expected_host_count`).
        match req {
          MigrationDecisionRequirement::ComputationTakeover(
            expected_existing_count=req_existing,
            expected_host_count=req_host,
            ..
          ) => {
            let existing_mismatch = !resuming_checkpointed_run &&
              expected_existing_count != req_existing
            if existing_mismatch || expected_host_count != req_host {
              raise MigrationError::InvalidApprovedDiff(
                message="Computation takeover count mismatch for " +
                  data_context +
                  ": approved existing=" +
                  expected_existing_count.to_string() +
                  " vs live existing=" +
                  req_existing.to_string(),
              )
            }
          }
          _ => ()
        }
        // Must have companion Computation decision
        let has_scoped_seq = comp.computation_type == "ScopedSequence" &&
          (
            decision_keys.contains("scoped-sequence-seed:" + comp.id) ||
            decision_keys.contains("scoped-sequence-no-seed:" + comp.id)
          )
        let mut has_comp_approval = false
        for d in approved_diff.decisions {
          match d {
            MigrationDecision::Computation(id~, decision~, ..) if id ==
              computation_id =>
              if decision == ComputationDecisionKind::Changed ||
                (
                  strategy == TakeoverStrategy::TakeoverPreserveExisting &&
                  decision == ComputationDecisionKind::StateOnly
                ) ||
                (
                  has_scoped_seq &&
                  decision == ComputationDecisionKind::Unrebuildable
                ) {
                has_comp_approval = true
              }
            _ => ()
          }
        }
        if !has_comp_approval {
          let expected_desc = if strategy ==
            TakeoverStrategy::TakeoverPreserveExisting {
            "'changed' or 'state-only'"
          } else {
            "'changed'"
          }
          raise MigrationError::InvalidApprovedDiff(
            message="Computation takeover requires an approved " +
              expected_desc +
              " computation decision for " +
              computation_id,
          )
        }
        if !is_property_takeover_target(target_type) &&
          strategy != TakeoverStrategy::TakeoverPreserveExisting {
          let ds_key = "destructive-scope:" +
            data_context +
            ":" +
            comp.target_record
          if !decision_keys.contains(ds_key) {
            raise MigrationError::DestructiveComputedOutput(
              data_context~,
              record_name=Some(comp.target_record),
              unexpected_ids=[],
              missing_ids=[],
              reason="Entity/relation computation takeover requires an approved destructive-scope decision for " +
                data_context,
            )
          }
        }
      }
      MigrationDecision::UnclaimedComputationState(
        computation_id~,
        data_context~,
        decision~,
        ..
      ) =>
        if !(req_map.get(k)
          is Some(
            MigrationDecisionRequirement::UnclaimedComputationState(
              data_context=required,
              ..
            ),
          ) &&
          required == data_context) {
          raise MigrationError::InvalidApprovedDiff(
            message="The decision on the state under the id of '" +
              computation_id +
              "' matches no required review item",
          )
        } else if decision is Keep &&
          find_computation_manifest(next_manifest, computation_id) is Some(comp) &&
          keeps_account_of_rows(comp) {
          raise MigrationError::InvalidApprovedDiff(
            message="The state under the id of '" +
              computation_id +
              "' cannot be kept for " +
              data_context +
              ": a Transform of data goes by it as the account of the rows it made, and the migration makes them anew. Discard it, or, if the rows and the state are its own, record the schema with create_migration_baseline",
          )
        }
      MigrationDecision::UnfinishedWork(
        kind~,
        name~,
        host_record~,
        decision~,
        ..
      ) =>
        validate_unfinished_work_decision(
          kind,
          name,
          host_record,
          decision,
          previous_manifest,
          next_manifest,
          required=req_map.contains(k),
        )
      MigrationDecision::UnclaimedLinks(relation~, decision~, ..) =>
        validate_links_decision(
          relation,
          decision,
          req_map.get(k),
          approved_diff,
          previous_manifest,
          next_manifest,
        )
      MigrationDecision::ScopedSequenceSeed(
        id~,
        data_context~,
        sequence_name~,
        host_record~,
        target_property~,
        scope_signature~,
        value_path~,
        ..
      ) =>
        match req_map.get(k) {
          Some(
            MigrationDecisionRequirement::ScopedSequenceSeed(
              sequence_name=req_sn,
              host_record=req_hr,
              target_property=req_tp,
              scope_signature=req_ss,
              value_path=req_vp,
              ..
            ),
          ) => {
            match lookup_sequence_manifest(next_manifest, id) {
              Some(seq) if seq.data_context == data_context &&
                seq.initialize_from_json is Some(_) => ()
              _ =>
                raise MigrationError::InvalidApprovedDiff(
                  message="ScopedSequence seed decision references unknown or uninitialized sequence: " +
                    id,
                )
            }
            if sequence_name != req_sn ||
              host_record != req_hr ||
              target_property != req_tp ||
              scope_signature != req_ss ||
              value_path != req_vp {
              raise MigrationError::InvalidApprovedDiff(
                message="ScopedSequence seed decision does not match generated requirement for " +
                  data_context,
              )
            }
          }
          _ =>
            raise MigrationError::InvalidApprovedDiff(
              message="ScopedSequence seed decision does not match a required review item: " +
                data_context,
            )
        }
      MigrationDecision::ScopedSequenceNoSeed(
        id~,
        data_context~,
        sequence_name~,
        host_record~,
        target_property~,
        scope_signature~,
        expected_host_count~,
        ..
      ) => {
        if expected_host_count != 0 {
          raise MigrationError::InvalidApprovedDiff(
            message="ScopedSequence no-seed decision requires expected_host_count == 0 for " +
              data_context,
          )
        }
        match lookup_sequence_manifest(next_manifest, id) {
          Some(seq) if seq.data_context == data_context &&
            seq.initialize_from_json is None => ()
          _ =>
            raise MigrationError::InvalidApprovedDiff(
              message="ScopedSequence no-seed decision references unknown or initialize_from-configured sequence: " +
                id,
            )
        }
        match req_map.get(k) {
          Some(
            MigrationDecisionRequirement::ScopedSequenceNoSeed(
              sequence_name=req_sn,
              host_record=req_hr,
              target_property=req_tp,
              scope_signature=req_ss,
              expected_host_count=req_hc,
              ..
            ),
          ) =>
            if sequence_name != req_sn ||
              host_record != req_hr ||
              target_property != req_tp ||
              scope_signature != req_ss ||
              expected_host_count != req_hc {
              raise MigrationError::InvalidApprovedDiff(
                message="ScopedSequence no-seed decision does not match generated requirement for " +
                  data_context,
              )
            }
          _ =>
            raise MigrationError::InvalidApprovedDiff(
              message="ScopedSequence no-seed decision is invalid or host record '" +
                host_record +
                "' is no longer empty for " +
                data_context,
            )
        }
      }
      MigrationDecision::EmptyFactRecordRemoval(
        record_name~,
        table_name~,
        expected_count~,
        ..
      ) => {
        if expected_count != 0 {
          raise MigrationError::InvalidApprovedDiff(
            message="Empty fact record removal requires expected_count == 0 for " +
              record_name,
          )
        }
        match
          can_review_empty_fact_record_removal(
            previous_manifest, next_manifest, record_name,
          ) {
          Some(prev_tbl) if prev_tbl == table_name => ()
          _ =>
            raise MigrationError::InvalidApprovedDiff(
              message="Empty fact record removal decision does not match an exclusive removed fact table: " +
                record_name,
            )
        }
        if !req_map.contains(k) {
          raise MigrationError::PhysicalLayoutChange(
            logical_path=record_name,
            old_physical_path=Some(table_name),
            new_physical_path=None,
            reason="Empty fact record removal rejected: table '" +
              table_name +
              "' for '" +
              record_name +
              "' is no longer empty",
          )
        }
      }
      MigrationDecision::StateGraphMapping(data_context~, mapping~, ..) => {
        let (removed_states, next_nodes, next_initial) = match req_map.get(k) {
          Some(
            MigrationDecisionRequirement::StateGraphMapping(
              removed_state_names~,
              next_node_names~,
              next_initial_state_name~,
              ..
            ),
          ) => (removed_state_names, next_node_names, next_initial_state_name)
          _ =>
            raise MigrationError::InvalidApprovedDiff(
              message="State graph mapping decision does not match a required review item: " +
                data_context,
            )
        }
        // Check extra keys (keys not in removed_states)
        let extra_keys : Array[String] = []
        mapping.each(fn(mk, _mv) {
          if !removed_states.contains(mk) {
            extra_keys.push(mk)
          }
        })
        if extra_keys.length() > 0 {
          extra_keys.sort()
          raise MigrationError::InvalidApprovedDiff(
            message="State graph mapping for " +
              data_context +
              " maps state names that remain legal in the new graph: [" +
              extra_keys.join(", ") +
              "]. Only [" +
              removed_states.join(", ") +
              "] require mapping.",
          )
        }
        // Check missing keys
        let missing_keys : Array[String] = []
        for rem in removed_states {
          if !mapping.contains(rem) {
            missing_keys.push(rem)
          }
        }
        if missing_keys.length() > 0 {
          missing_keys.sort()
          raise MigrationError::InvalidApprovedDiff(
            message="State graph mapping for " +
              data_context +
              " is missing entries for removed state names: [" +
              missing_keys.join(", ") +
              "]. Map each to a legal name (" +
              next_nodes.join(", ") +
              ") or None (falls back to initial state '" +
              next_initial +
              "').",
          )
        }
        // Check target values are legal or None
        let illegal_targets : Array[String] = []
        mapping.each(fn(mk, mv) {
          match mv {
            Some(target) =>
              if !next_nodes.contains(target) {
                illegal_targets.push(mk + " -> " + target)
              }
            None => ()
          }
        })
        if illegal_targets.length() > 0 {
          illegal_targets.sort()
          raise MigrationError::InvalidApprovedDiff(
            message="State graph mapping for " +
              data_context +
              " maps to names outside the new state graph: [" +
              illegal_targets.join(", ") +
              "]. Legal targets: [" +
              next_nodes.join(", ") +
              "] or None.",
          )
        }
        // Contradiction check: cannot pair StateGraphMapping with Unchanged or Unrebuildable
        match
          find_computation_manifest_by_context(next_manifest, data_context) {
          Some(comp) =>
            for d in approved_diff.decisions {
              match d {
                MigrationDecision::Computation(id~, decision~, ..) if id ==
                  comp.id =>
                  if decision == ComputationDecisionKind::Unchanged ||
                    decision == ComputationDecisionKind::Unrebuildable {
                    raise MigrationError::InvalidApprovedDiff(
                      message="Computation decision '" +
                        decision.as_str() +
                        "' for " +
                        data_context +
                        " contradicts approved state-graph-mapping; approve 'changed' or 'state-only'.",
                    )
                  }
                _ => ()
              }
            }
          None => ()
        }
      }
      MigrationDecision::ConstraintRemoval(
        table_name~,
        physical_name~,
        previous_definition~,
        ..
      ) =>
        if !req_map.contains(k) {
          raise MigrationError::InvalidApprovedDiff(
            message="Constraint removal decision does not match live database definition for '" +
              physical_name +
              "' on '" +
              table_name +
              "' (approved fingerprint: " +
              previous_definition +
              "). Regenerate the diff and review again.",
          )
        }
      MigrationDecision::EventRebuildHandler(data_context~, handler_ref~, ..) => {
        if !req_map.contains(k) {
          raise MigrationError::InvalidApprovedDiff(
            message="Event rebuild handler decision does not match a required review item: " +
              data_context,
          )
        }
        if !handlers.event_rebuild.contains(handler_ref) {
          let comp_id = match
            find_computation_manifest_by_context(next_manifest, data_context) {
            Some(c) => c.id
            None => data_context
          }
          raise MigrationError::UnrebuildableComputation(
            data_context~,
            computation_id=comp_id,
            reason="Missing registered event_rebuild handler '" +
              handler_ref +
              "' for " +
              data_context,
          )
        }
      }
      MigrationDecision::AsyncCompletionHandler(data_context~, handler_ref~, ..) => {
        if !req_map.contains(k) {
          raise MigrationError::InvalidApprovedDiff(
            message="Async completion handler decision does not match a required review item: " +
              data_context,
          )
        }
        if !handlers.async_completion.contains(handler_ref) {
          let comp_id = match
            find_computation_manifest_by_context(next_manifest, data_context) {
            Some(c) => c.id
            None => data_context
          }
          raise MigrationError::AsyncMigrationComputation(
            data_context~,
            computation_id=comp_id,
            reason="Missing registered async_completion handler '" +
              handler_ref +
              "' for " +
              data_context,
          )
        }
      }
      MigrationDecision::DestructiveScope(data_context~, record_name~, ids~, ..) =>
        match req_map.get(k) {
          Some(MigrationDecisionRequirement::DestructiveScope(ids=req_ids, ..)) =>
            if destructive_scope_exact ||
              takeover_contexts.contains(data_context) {
              let (unexpected, missing) = diff_id_sets(ids, req_ids)
              if unexpected.length() > 0 || missing.length() > 0 {
                raise MigrationError::DestructiveComputedOutput(
                  data_context~,
                  record_name~,
                  unexpected_ids=unexpected,
                  missing_ids=missing,
                  reason="Destructive-scope decision IDs do not match expected deletion scope for " +
                    data_context,
                )
              }
            }
          _ =>
            if ids.length() > 0 {
              raise MigrationError::DestructiveComputedOutput(
                data_context~,
                record_name~,
                unexpected_ids=sorted_strings(ids),
                missing_ids=[],
                reason="Destructive-scope decision approves deletions that will not execute for " +
                  data_context,
              )
            }
        }
    }
  }

  // Verify every effective requirement is satisfied
  for req in effective_reqs {
    let k = requirement_key(req)
    if !decision_keys.contains(k) {
      match req {
        MigrationDecisionRequirement::EventRebuildHandler(data_context~, ..) => {
          let comp_id = match
            find_computation_manifest_by_context(next_manifest, data_context) {
            Some(c) => c.id
            None => data_context
          }
          raise MigrationError::UnrebuildableComputation(
            data_context~,
            computation_id=comp_id,
            reason="Missing required event-rebuild-handler decision for " +
              data_context,
          )
        }
        MigrationDecisionRequirement::AsyncCompletionHandler(data_context~, ..) => {
          let comp_id = match
            find_computation_manifest_by_context(next_manifest, data_context) {
            Some(c) => c.id
            None => data_context
          }
          raise MigrationError::AsyncMigrationComputation(
            data_context~,
            computation_id=comp_id,
            reason="Missing required async-completion-handler decision for " +
              data_context,
          )
        }
        MigrationDecisionRequirement::DestructiveScope(
          data_context~,
          record_name~,
          ids~,
          ..
        ) =>
          raise MigrationError::DestructiveComputedOutput(
            data_context~,
            record_name~,
            unexpected_ids=[],
            missing_ids=ids.copy(),
            reason="Missing required destructive-scope decision for " +
              data_context,
          )
        MigrationDecisionRequirement::ConstraintRemoval(
          table_name~,
          physical_name~,
          constraint_kind~,
          previous_definition~,
          ..
        ) =>
          raise MigrationError::InvalidApprovedDiff(
            message="Migration removes or redefines " +
              managed_constraint_kind_str(constraint_kind) +
              " constraint '" +
              physical_name +
              "' on '" +
              table_name +
              "' (installed: " +
              previous_definition +
              ") without an approved constraint-removal decision.",
          )
        _ =>
          raise MigrationError::InvalidApprovedDiff(
            message="Missing migration decision for required review item: " + k,
          )
      }
    }
  }

  // Guard against forged approved_diff whose changes list was altered even if diff_hash was recomputed
  if !approved_changes_match_expected(
      approved_diff.changes,
      expected_diff.changes,
      previous_manifest,
      next_manifest,
      live_catalog,
      resuming_checkpointed_run~,
    ) {
    raise MigrationError::InvalidApprovedDiff(
      message="Migration approved_diff changes no longer match live database and schema state; regenerate the diff and review again.",
    )
  }

  // Check remaining blocking changes (storage + recompute)
  let all_blocking = blocking_whatever_is_decided(expected_diff, approved_diff)
  let recompute_blocking = get_recompute_blocking_changes(
    previous_manifest, next_manifest, approved_diff, handlers, rebuild_plan,
  )
  for b in recompute_blocking {
    all_blocking.push(b)
  }
  raise_on_blocking_changes(all_blocking)

  rebuild_plan
}

///|
/// The diff as it is when it is handed over: a copy that shares no array, map
/// or JSON object with it. The application can keep the one it approved; from
/// here on it cannot change what is approved, executed or recorded.
fn MigrationDiff::handed_over(self : MigrationDiff) -> MigrationDiff {
  let changes = self.changes.map(change => {
    match change {
      FilteredPredicate(
        id~,
        record_name~,
        is_relation~,
        data_context~,
        previous_filter_json~,
        next_filter_json~,
        reason~,
      ) =>
        MigrationChange::FilteredPredicate(
          id~,
          record_name~,
          is_relation~,
          data_context~,
          previous_filter_json=previous_filter_json.map(@text.copied_json),
          next_filter_json=next_filter_json.map(@text.copied_json),
          reason~,
        )
      TextCollation(id~, table_name~, columns~, data_context~, reason~) =>
        TextCollation(
          id~,
          table_name~,
          columns=columns.copy(),
          data_context~,
          reason~,
        )
      Record(..)
      | Property(..)
      | Relation(..)
      | Dictionary(..)
      | Computation(..)
      | ComputationTakeover(..)
      | EmptyFactRecordRemoval(..)
      | Storage(..)
      | ColumnPromotion(..)
      | Constraint(..) => change
    }
  })
  let required_decisions = self.required_decisions.map(requirement => {
    match requirement {
      StateGraphMapping(
        data_context~,
        removed_state_names~,
        added_state_names~,
        next_node_names~,
        previous_initial_state_name~,
        next_initial_state_name~,
        reason~,
      ) =>
        MigrationDecisionRequirement::StateGraphMapping(
          data_context~,
          removed_state_names=removed_state_names.copy(),
          added_state_names=added_state_names.copy(),
          next_node_names=next_node_names.copy(),
          previous_initial_state_name~,
          next_initial_state_name~,
          reason~,
        )
      DestructiveScope(data_context~, record_name~, ids~, reason~) =>
        MigrationDecisionRequirement::DestructiveScope(
          data_context~,
          record_name~,
          ids=ids.copy(),
          reason~,
        )
      UnfinishedWork(kind~, name~, host_record~, topics~, entries~, reason~) =>
        MigrationDecisionRequirement::UnfinishedWork(
          kind~,
          name~,
          host_record~,
          topics=topics.copy(),
          entries~,
          reason~,
        )
      UnclaimedLinks(relation~, place~, entries~, rename_to~, reason~) =>
        MigrationDecisionRequirement::UnclaimedLinks(
          relation~,
          place~,
          entries~,
          rename_to=rename_to.copy(),
          reason~,
        )
      Computation(..)
      | ComputationTakeover(..)
      | UnclaimedComputationState(..)
      | EventRebuildHandler(..)
      | AsyncCompletionHandler(..)
      | EmptyFactRecordRemoval(..)
      | ScopedSequenceSeed(..)
      | ScopedSequenceNoSeed(..)
      | ConstraintRemoval(..) => requirement
    }
  })
  let decisions = self.decisions.map(decision => {
    match decision {
      DestructiveScope(data_context~, record_name~, ids~, reason~) =>
        MigrationDecision::DestructiveScope(
          data_context~,
          record_name~,
          ids=ids.copy(),
          reason~,
        )
      StateGraphMapping(data_context~, mapping~, reason~) =>
        MigrationDecision::StateGraphMapping(
          data_context~,
          mapping=mapping.copy(),
          reason~,
        )
      Computation(..)
      | ComputationTakeover(..)
      | UnclaimedComputationState(..)
      | UnfinishedWork(..)
      | UnclaimedLinks(..)
      | EventRebuildHandler(..)
      | AsyncCompletionHandler(..)
      | EmptyFactRecordRemoval(..)
      | ScopedSequenceSeed(..)
      | ScopedSequenceNoSeed(..)
      | ConstraintRemoval(..) => decision
    }
  })
  {
    ..self,
    summary: {
      ..self.summary,
      computation_takeovers: self.summary.computation_takeovers.copy(),
    },
    changes,
    required_decisions,
    decisions,
    safety: {
      blocking_changes: self.safety.blocking_changes.copy(),
      destructive_scopes: self.safety.destructive_scopes.map(scope => {
        ..scope,
        ids: scope.ids.copy(),
      }),
    },
    compatibility: {
      ..self.compatibility,
      reasons: self.compatibility.reasons.copy(),
    },
  }
}

///|
/// End-to-end two-phase approval validation and dry-run planning against the live database.
/// Re-introspects the live catalog and live row counts, enforces all
/// structural/semantic/fingerprint/handler/blocking gates, and computes the final
/// post-approval `MigrationCompatibility` classification without mutating the database.
pub async fn MigrationEngine::validate_approved_diff(
  self : MigrationEngine,
  controller : @runtime.Controller,
  approved_diff : MigrationDiff?,
  handlers~ : MigrationHandlers = MigrationHandlers::empty(),
) -> DryRunPlan raise MigrationError {
  self.run_validate_diff(controller, approved_diff, handlers) catch {
    err => raise whole_migration_error(err)
  }
}

///|
async fn MigrationEngine::run_validate_diff(
  self : MigrationEngine,
  controller : @runtime.Controller,
  approved_diff : MigrationDiff?,
  handlers : MigrationHandlers,
) -> DryRunPlan raise MigrationError {
  let approved_diff = approved_diff.map(d => d.handed_over())
  let driver = controller.driver(@kernel.Cap::mint())
  refuse_database_of_others(driver, new=false, phase="pre-run")
  let previous_manifest = match load_migration_manifest(driver) {
    Some(m) => m
    None => refuse_without_manifest(driver, "Cannot validate migration diff")
  }
  let next_manifest = self.build_manifest(controller.schema)
  let catalog = introspect_database_catalog(driver)
  require_new_tables_are_not_taken(
    driver,
    controller.storage(@kernel.Cap::mint()),
    previous_manifest,
    next_manifest,
    catalog,
    ignore_unsupported_index_methods=self.ignore_unsupported_index_methods,
  )
  let schema_plan = plan_migration_schema(
    previous_manifest,
    next_manifest,
    controller.storage(@kernel.Cap::mint()),
    catalog,
  )
  let previous_manifest = previous_manifest.with_live_managed_indexes(
    controller.storage(@kernel.Cap::mint()),
    catalog,
    ignore_unsupported_index_methods=self.ignore_unsupported_index_methods,
  )
  let base_diff = build_migration_diff_pure(
    previous_manifest,
    next_manifest,
    schema_plan,
    ScopedSequenceSeedMode::Max,
  )
  let resumed = if approved_diff is Some(d) &&
    load_unfinished_migration_run(driver) is Some(run) &&
    run.target_model_hash == next_manifest.model_hash &&
    run.approved_diff_hash == d.diff_hash {
    Some((run, d))
  } else {
    None
  }
  let expected_diff = enrich_diff_with_live_db(
    controller,
    previous_manifest,
    next_manifest,
    schema_plan,
    base_diff,
    GenerateMigrationDiffOptions::new(include_destructive_scope=false),
    handlers~,
    resumed=resumed.map(pair => pair.1),
  )

  // Fast-path structural header & duplicate-decision checks before running rolled-back
  // simulation so missing/stale/tampered/duplicate approved diffs fail immediately.
  let can_simulate = match approved_diff {
    Some(d) => {
      let header_ok = d.version == 2 &&
        d.generator_version == migration_manifest_generator_version &&
        d.status == MigrationDiffStatus::Approved &&
        d.from_model_hash == previous_manifest.model_hash &&
        d.to_model_hash == next_manifest.model_hash &&
        d.diff_hash == compute_migration_diff_hash(d)
      if !header_ok {
        false
      } else {
        let seen_keys : Map[String, Bool] = Map([])
        let mut no_dups = true
        for dec in d.decisions {
          let dk = decision_key(dec)
          if seen_keys.contains(dk) {
            no_dups = false
            break
          }
          seen_keys.set(dk, true)
        }
        no_dups
      }
    }
    None => false
  }

  let (scope_entries, infeasible, use_sim, broken) = if can_simulate {
    let d = approved_diff.unwrap()
    raise_on_blocking_changes(blocking_whatever_is_decided(expected_diff, d))
    let planned = build_approved_rebuild_plan(
      previous_manifest, next_manifest, d,
    )
    let broken = rows_there_against_rules(
      driver,
      controller.storage(@kernel.Cap::mint()),
      catalog,
      schema_plan,
      collect_approved_dropped_tables(d, previous_manifest, next_manifest),
      columns_written_by_plan(
        controller.storage(@kernel.Cap::mint()),
        next_manifest,
        planned,
        schema_plan.fact_property_backfills,
      ),
    )
    let scope_res = get_cascade_aware_deletion_scope(
      controller,
      previous_manifest,
      next_manifest,
      schema_plan,
      planned,
      approved_diff=Some(d),
      handlers~,
      dropped_tables=collect_approved_dropped_tables(
        d, previous_manifest, next_manifest,
      ),
      ignore_unsupported_index_methods=self.ignore_unsupported_index_methods,
    ) catch {
      // Those that the trial has left as they are, are there to be found.
      RowsAgainstSchema(found~, ..) as err => {
        let left = broken.filter(rule => {
          found
          .iter()
          .any(f => f.table_name == rule.table_name && f.rule == rule.rule)
        })
        raise if left.is_empty() {
          err
        } else {
          rows_against_schema(left, computed=false)
        }
      }
      err => raise err
    }
    (scope_res.entries, scope_res.infeasible, true, broken)
  } else {
    ([], None, false, [])
  }
  let scope_exact = infeasible is None

  let resuming_checkpointed_run = resumed is Some((run, _)) &&
    run.checkpoint_json is Some(_)

  let rebuild_plan = validate_approved_diff_pure(
    approved_diff,
    previous_manifest,
    next_manifest,
    handlers,
    expected_diff,
    live_destructive_scopes=scope_entries,
    use_simulated_scopes=use_sim,
    destructive_scope_exact=scope_exact,
    live_catalog=Some(catalog),
    resuming_checkpointed_run~,
  )
  require_account_of_replaced_rows(
    controller, previous_manifest, next_manifest, rebuild_plan,
  )
  let written = written_by_rows_of(
    controller.storage(@kernel.Cap::mint()),
    next_manifest.computations.filter(c => {
      c.writes_whole_rows() &&
      rebuild_plan
      .iter()
      .any(item => item.computation_id == c.id && item.rebuild_output)
    }),
    cascades=false,
  )
  require_relation_indexes_can_be_made(
    driver,
    controller.storage(@kernel.Cap::mint()),
    catalog,
    schema_plan.relation_index_changes,
    table => !scope_entries.is_empty() || written.has_links(table),
  )
  // Where rows go, the migration has been tried, and those that stay were asked then,
  // unless these rows are why it could not be.
  if (scope_entries.is_empty() || !scope_exact) && !broken.is_empty() {
    raise rows_against_schema(broken, computed=false)
  }
  // What the rebuild cannot be tried for, it would fail for once the migration has begun.
  // Where a run goes on, part of it is done, and only that part may be in the way.
  if infeasible is Some(err) && resumed is None {
    raise err
  }
  let verified_diff = approved_diff.unwrap()
  assert_destructive_scope_allowed(
    verified_diff,
    scope_entries,
    id_exactness=scope_exact,
  )
  let final_compatibility = classify_migration_compatibility(
    previous_manifest,
    next_manifest,
    schema_plan.constraint_changes,
    expected_diff.required_decisions,
    Some(verified_diff.decisions),
    schema_plan.fact_property_backfills,
    column_promotions=schema_plan.column_promotions,
    relation_index_changes=schema_plan.relation_index_changes,
  )
  {
    diff: verified_diff,
    schema_plan,
    rebuild_plan,
    blocking_changes: [],
    final_compatibility,
    deletion_scope: scope_entries,
  }
}
