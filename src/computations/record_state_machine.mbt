///|
/// Record-level multi-column atomic state machine handle (`RecordStateMachineHandle`)
/// targeting `ComputationTarget::Properties` or single `ComputationTarget::Property`
/// on both `Entity` and `Relation` hosts.
///
/// Key invariants:
/// - Single target resolution per event (per-`(tx_id, event)` resolver cache keyed
///   by `(compute_target_name, target_id_path)` avoids redundant callback invocations).
/// - Strict write boundary: Phase A (`compute_full`) and Phase B (`apply_event`)
///   only ever write columns in `allowed_properties` and NEVER write the read-only
///   `fence_property` guard or any unowned column (rejecting violations with
///   `RuntimeError::ComputationFailed`).
/// - Atomic multi-column CAS: Entity hosts execute a single conditional
///   `ERStorage::compare_and_set_record_in_tx` and Relation hosts execute a single
///   conditional `ERStorage::compare_and_set_relation_in_tx` (`expected_state`, optional
///   `expected_version` and `expected_fence`), emitting strictly 1 consolidated
///   multi-column `Update` event (zero Torn Rows).
/// - Exact conflict classification semantics: events not matching any transfer trigger
///   always `Skip`; events matching >= 1 transfer trigger whose host state/version/fence
///   fail CAS either raise `RuntimeError::ConcurrencyConflict(StateCasMismatch |
///   VersionConflict | FenceLost)` (`FailWithConflict`) or `Skip` (`IgnoreStale`);
///   ambiguous matching outgoing transitions to distinct `next` states raise
///   `RuntimeError::ComputationFailed`.

///|
priv struct RsmResolvedEventCache {
  event : @storage.RecordMutationEvent
  by_resolver : Map[String, Array[String]]
}

///|
pub struct RecordStateMachineHandle {
  priv handle_id : String
  priv target_scope : @runtime.ComputationTarget
  priv host_record : String
  priv allowed_properties : Array[String]
  priv allowed_set : Map[String, Bool]
  priv spec : @core.RecordStateMachineSpec
  priv state_map : Map[String, @core.StateNodeSpec]
  priv col_kinds : Map[String, @storage.ColumnLogicalKind]
  priv callbacks : ComputationCallbacks?
  priv resolved_targets_cache : Map[Int64, RsmResolvedEventCache]
  trace : ExecutionTrace
}

///|
fn rsm_extract_target_info(
  handle_id : String,
  target : @runtime.ComputationTarget,
) -> (String, Array[String]) raise @runtime.RuntimeError {
  match target {
    @runtime.ComputationTarget::Properties(record~, properties~) =>
      (record, [..properties])
    @runtime.ComputationTarget::Property(entity~, property~) =>
      (entity, [property])
    _ =>
      raise @runtime.RuntimeError::ComputationFailed(
        computation=handle_id,
        message="RecordStateMachineHandle requires Property or Properties target",
      )
  }
}

///|
pub fn RecordStateMachineHandle::from_table_map(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.RecordStateMachineSpec,
  table_map : @storage.EntityToTableMap?,
  trace : ExecutionTrace,
  callbacks : ComputationCallbacks?,
) -> RecordStateMachineHandle raise @runtime.RuntimeError {
  let (host_record, allowed_properties) = rsm_extract_target_info(id, target)
  let allowed_set : Map[String, Bool] = Map([])
  for p in allowed_properties {
    allowed_set.set(p, true)
  }
  let state_map : Map[String, @core.StateNodeSpec] = Map([])
  for st in spec.states {
    state_map.set(st.name, st)
  }
  let col_kinds : Map[String, @storage.ColumnLogicalKind] = Map([])
  match table_map {
    Some(tm) => {
      let inspect_props : Array[String] = []
      for p in allowed_properties {
        push_unique_str(inspect_props, p)
      }
      push_unique_str(inspect_props, spec.state_property)
      for p in spec.owned_properties {
        push_unique_str(inspect_props, p)
      }
      match spec.version_property {
        Some(vp) => push_unique_str(inspect_props, vp)
        None => ()
      }
      match spec.fence_property {
        Some(fp) => push_unique_str(inspect_props, fp)
        None => ()
      }
      match spec.target_lookup_key {
        Some(lk) if lk != "id" => push_unique_str(inspect_props, lk)
        _ => ()
      }
      for p in inspect_props {
        match lookup_find_host_column_mapping(tm, host_record, p) {
          Some(cm) => col_kinds.set(p, cm.logical_kind)
          None => ()
        }
      }
    }
    None => ()
  }
  {
    handle_id: id,
    target_scope: target,
    host_record,
    allowed_properties,
    allowed_set,
    spec,
    state_map,
    col_kinds,
    callbacks,
    resolved_targets_cache: Map([]),
    trace,
  }
}

///|
pub fn RecordStateMachineHandle::new(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.RecordStateMachineSpec,
  trace~ : ExecutionTrace? = None,
  callbacks~ : ComputationCallbacks? = None,
) -> RecordStateMachineHandle raise @runtime.RuntimeError {
  let t = match trace {
    Some(existing) => existing
    None => ExecutionTrace::new()
  }
  RecordStateMachineHandle::from_table_map(id, target, spec, None, t, callbacks)
}

///|
pub fn RecordStateMachineHandle::initial_state(
  self : RecordStateMachineHandle,
) -> String {
  self.spec.initial_state
}

///|
pub fn RecordStateMachineHandle::allowed_properties(
  self : RecordStateMachineHandle,
) -> Array[String] {
  self.allowed_properties.copy()
}

///|
fn RecordStateMachineHandle::is_writable_property(
  self : RecordStateMachineHandle,
  prop : String,
) -> Bool {
  if !self.allowed_set.contains(prop) {
    return false
  }
  match self.spec.fence_property {
    Some(fp) if fp == prop => false
    _ => true
  }
}

///|
fn RecordStateMachineHandle::require_writable_property(
  self : RecordStateMachineHandle,
  prop : String,
) -> Unit raise @runtime.RuntimeError {
  match self.spec.fence_property {
    Some(fp) if fp == prop =>
      raise @runtime.RuntimeError::ComputationFailed(
        computation=self.handle_id,
        message="RecordStateMachine cannot write read-only fence_property '" +
          prop +
          "' on '" +
          self.host_record +
          "'",
      )
    _ => ()
  }
  if !self.allowed_set.contains(prop) {
    raise @runtime.RuntimeError::ComputationFailed(
      computation=self.handle_id,
      message="RecordStateMachine attempted to write unowned property '" +
        prop +
        "' on '" +
        self.host_record +
        "'",
    )
  }
}

///|
fn rsm_transfer_matches_event(
  tr : @core.RecordStateTransferSpec,
  event : @storage.RecordMutationEvent,
) -> Bool {
  if tr.trigger_record != event.record_name {
    return false
  }
  let kind_ok = tr.trigger_mutation == @core.MutationEventKind::Any ||
    tr.trigger_mutation == event.kind
  if !kind_ok {
    return false
  }
  if tr.trigger_keys.length() > 0 &&
    !transfer_keys_match_changed(tr.trigger_keys, event.changed_keys) {
    return false
  }
  match tr.trigger_match {
    None => true
    Some(expr) => eval_event_bool_exp(expr, event)
  }
}

///|
fn rsm_resolver_key(tr : @core.RecordStateTransferSpec) -> String {
  match tr.compute_target_name {
    Some(fn_name) => "fn:" + fn_name
    None => "path:" + tr.target_id_path
  }
}

///|
async fn RecordStateMachineHandle::extract_transfer_targets(
  self : RecordStateMachineHandle,
  tr : @core.RecordStateTransferSpec,
  ctx : @runtime.ComputationContext,
  event : @storage.RecordMutationEvent,
) -> Array[String] raise @runtime.RuntimeError {
  match tr.compute_target_name {
    Some(fn_name) =>
      match self.callbacks {
        Some(cbs) =>
          match cbs.get_state_target(fn_name) {
            Some(target_fn) => target_fn(ctx, event_for_callback(event))
            None =>
              raise @runtime.RuntimeError::ComputationFailed(
                computation=self.handle_id,
                message="unregistered RecordStateMachine compute_target callback: " +
                  fn_name,
              )
          }
        None =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=self.handle_id,
            message="unregistered RecordStateMachine compute_target callback: " +
              fn_name,
          )
      }
    None =>
      match self.spec.target_lookup_key {
        Some(lk) if lk != "id" => {
          let key_kind = self.col_kinds.get(lk)
          match
            extract_event_value_for_kind(
              self.handle_id,
              event,
              tr.target_id_path,
              key_kind,
            ) {
            None | Some(@driver.SqlValue::Null) => []
            Some(raw_val) => {
              let lookup_val = normalize_patch_value_for_column(
                self.handle_id,
                lk,
                raw_val,
                key_kind,
              )
              let matched_opt = if ctx
                .table_map(@kernel.Cap::mint())
                .is_relation_or_relation_view(self.host_record) {
                ctx.find_first_relation_by_fields_for_update(
                  self.host_record,
                  [(lk, lookup_val)],
                  lock_mode=None,
                )
              } else {
                ctx.find_one(
                  self.host_record,
                  @storage.MatchExp::Eq(lk, lookup_val),
                )
              }
              match matched_opt {
                Some(rec) =>
                  match rec.id() {
                    Some(rid) if rid.length() > 0 => [rid]
                    _ => []
                  }
                None => []
              }
            }
          }
        }
        _ => extract_id_strings_from_event(event, tr.target_id_path)
      }
  }
}

///|
async fn RecordStateMachineHandle::resolve_targets_for_event_cached(
  self : RecordStateMachineHandle,
  ctx : @runtime.ComputationContext,
  event : @storage.RecordMutationEvent,
) -> Map[String, Array[String]] raise @runtime.RuntimeError {
  let tx_id = ctx.tx_id()
  match self.resolved_targets_cache.get(tx_id) {
    Some(cached) if cached.event == event => return cached.by_resolver
    _ => ()
  }
  let by_resolver : Map[String, Array[String]] = Map([])
  for tr in self.spec.transfers {
    if !rsm_transfer_matches_event(tr, event) {
      continue
    }
    let rkey = rsm_resolver_key(tr)
    if !by_resolver.contains(rkey) {
      let raw_ids = self.extract_transfer_targets(tr, ctx, event)
      let dedup : Array[String] = []
      let seen : Map[String, Bool] = Map([])
      for rid in raw_ids {
        if rid.length() > 0 && !seen.contains(rid) {
          seen.set(rid, true)
          dedup.push(rid)
        }
      }
      by_resolver.set(rkey, dedup)
    }
  }
  if self.resolved_targets_cache.length() >= 16 {
    self.resolved_targets_cache.clear()
  }
  self.resolved_targets_cache.set(tx_id, { event, by_resolver, })
  by_resolver
}

///|
fn RecordStateMachineHandle::resolve_state_value(
  self : RecordStateMachineHandle,
  state_name : String,
  prev_val : @driver.SqlValue?,
  event : @storage.RecordMutationEvent?,
) -> @driver.SqlValue raise @runtime.RuntimeError {
  let raw = match self.state_map.get(state_name) {
    Some(node) =>
      match node.compute_value_name {
        None => @driver.SqlValue::Text(node.name)
        Some(fn_name) =>
          match self.callbacks {
            Some(cbs) =>
              match cbs.get_state_value(fn_name) {
                Some(val_fn) => val_fn(prev_val, event.map(event_for_callback))
                None =>
                  raise @runtime.RuntimeError::ComputationFailed(
                    computation=self.handle_id,
                    message="unregistered RecordStateMachine compute_value callback: " +
                      fn_name,
                  )
              }
            None =>
              raise @runtime.RuntimeError::ComputationFailed(
                computation=self.handle_id,
                message="unregistered RecordStateMachine compute_value callback: " +
                  fn_name,
              )
          }
      }
    None => @driver.SqlValue::Text(state_name)
  }
  normalize_patch_value_for_column(
    self.handle_id,
    self.spec.state_property,
    raw,
    self.col_kinds.get(self.spec.state_property),
  )
}

///|
fn RecordStateMachineHandle::resolve_initial_state(
  self : RecordStateMachineHandle,
  host_rec : @storage.Record,
) -> String {
  for rule in self.spec.initial_state_rules {
    let (rule_expr, target_state) = rule
    if eval_record_bool_exp(rule_expr, host_rec) {
      return target_state
    }
  }
  self.spec.initial_state
}

///|
fn RecordStateMachineHandle::identify_current_state(
  self : RecordStateMachineHandle,
  host_rec : @storage.Record,
  current_value : @driver.SqlValue?,
) -> String? {
  match current_value {
    None | Some(@driver.SqlValue::Null) =>
      Some(self.resolve_initial_state(host_rec))
    Some(@driver.SqlValue::Text(s)) => {
      if self.state_map.contains(s) {
        return Some(s)
      }
      for st in self.spec.states {
        if st.compute_value_name is Some(_) {
          let probe = self.resolve_state_value(st.name, None, None) catch {
            _ => continue
          }
          if probe == @driver.SqlValue::Text(s) {
            return Some(st.name)
          }
        }
      }
      None
    }
    Some(other_val) => {
      for st in self.spec.states {
        if st.compute_value_name is Some(_) {
          let probe = self.resolve_state_value(st.name, None, None) catch {
            _ => continue
          }
          if probe == other_val {
            return Some(st.name)
          }
        }
      }
      None
    }
  }
}

///|
fn RecordStateMachineHandle::handle_cas_conflict(
  self : RecordStateMachineHandle,
  kind : @runtime.ConcurrencyConflictKind,
  record_id : String,
  detail : String,
) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
  match self.spec.cas_conflict_policy {
    @core.CasConflictPolicy::FailWithConflict =>
      raise @runtime.RuntimeError::ConcurrencyConflict(
        kind~,
        entity=self.host_record,
        record_id~,
        detail~,
      )
    @core.CasConflictPolicy::IgnoreStale => {
      self.trace.record_skip()
      @runtime.ComputationOutput::Skip
    }
  }
}

///|
fn RecordStateMachineHandle::is_self_owned_dep(
  self : RecordStateMachineHandle,
  record_name : String,
  field : String,
) -> Bool {
  record_name == self.host_record && self.allowed_set.contains(field)
}

///|
pub impl @runtime.ComputationHandle for RecordStateMachineHandle with fn id(
  self,
) {
  self.handle_id
}

///|
pub impl @runtime.ComputationHandle for RecordStateMachineHandle with fn target(
  self,
) {
  self.target_scope
}

///|
pub impl @runtime.ComputationHandle for RecordStateMachineHandle with fn kind(
  _self,
) {
  @runtime.ComputationKind::EventBased
}

///|
/// Exposes non-owned host columns referenced by declarative `patch_fields` so the
/// scheduler's topological DAG orders upstream derived columns on the same host
/// before this `RecordStateMachine` without routing spurious data events.
pub impl @runtime.ComputationHandle for RecordStateMachineHandle with fn data_dep_sources(
  self,
) {
  let deps : Array[String] = []
  let referenced : Array[String] = []
  for rule in self.spec.initial_state_rules {
    let (rule_expr, _) = rule
    for rk in rule_expr.referenced_keys() {
      let top = top_level_segment(rk)
      if top.length() > 0 {
        push_unique_str(referenced, top)
      }
    }
  }
  for tr in self.spec.transfers {
    match tr.host_match {
      Some(hm) =>
        for rk in hm.referenced_keys() {
          let top = top_level_segment(rk)
          if top.length() > 0 {
            push_unique_str(referenced, top)
          }
        }
      None => ()
    }
    for pf in tr.patch_fields {
      collect_field_patch_host_fields(pf.expr, referenced)
    }
  }
  for field in referenced {
    if !self.allowed_set.contains(field) && field != "id" {
      push_unique_str(deps, self.host_record + "." + field)
    }
  }
  deps
}

///|
pub impl @runtime.ComputationHandle for RecordStateMachineHandle with fn event_dep_sources(
  self,
) {
  let sources : Array[String] = []
  let add_prop_dep = fn(record_name : String, raw_key : String) -> Bool {
    let stripped = if raw_key.has_prefix("old_record.") {
      raw_key[11:].to_owned()
    } else if raw_key.has_prefix("record.") {
      raw_key[7:].to_owned()
    } else {
      raw_key
    }
    let mut added = false
    match relation_endpoint_storage_key(stripped) {
      Some(sk) =>
        if !self.is_self_owned_dep(record_name, sk) {
          push_unique_str(sources, record_name + "." + sk)
          added = true
        }
      None => ()
    }
    match extract_event_dep_field(raw_key) {
      Some(field) =>
        if !self.is_self_owned_dep(record_name, field) {
          push_unique_str(sources, record_name + "." + field)
          added = true
        }
      None => ()
    }
    added
  }
  for tr in self.spec.transfers {
    let mut added_specific_update_key = false
    if tr.trigger_mutation == @core.MutationEventKind::Update &&
      tr.trigger_keys.length() > 0 {
      for k in tr.trigger_keys {
        if add_prop_dep(tr.trigger_record, k) {
          added_specific_update_key = true
        }
      }
    }
    if !added_specific_update_key {
      push_unique_str(sources, tr.trigger_record)
      for k in tr.trigger_keys {
        let _ = add_prop_dep(tr.trigger_record, k)
      }
    }
    match tr.trigger_match {
      Some(expr) =>
        for rk in expr.referenced_keys() {
          let _ = add_prop_dep(tr.trigger_record, rk)
        }
      None => ()
    }
  }
  sources
}

///|
pub impl @runtime.ComputationHandle for RecordStateMachineHandle with fn event_interaction_names(
  self,
) {
  let names : Array[String] = []
  let mut has_interaction_transfer = false
  for tr in self.spec.transfers {
    if tr.trigger_record == @core.interaction_event_entity_name {
      has_interaction_transfer = true
      match @core.extract_constrained_interaction_names(tr.trigger_match) {
        None => return []
        Some(tr_names) =>
          for n in tr_names {
            push_unique_str(names, n)
          }
      }
    }
  }
  if !has_interaction_transfer {
    []
  } else {
    names
  }
}

///|
pub impl @runtime.ComputationHandle for RecordStateMachineHandle with fn watched_fields_for_source(
  self,
  source_record,
) {
  let fields : Array[String] = []
  let mut has_update_transfer = false
  for tr in self.spec.transfers {
    if tr.trigger_record != source_record {
      continue
    }
    if tr.trigger_mutation == @core.MutationEventKind::Update ||
      tr.trigger_mutation == @core.MutationEventKind::Any {
      has_update_transfer = true
      if tr.trigger_keys.length() == 0 {
        return []
      }
      for k in tr.trigger_keys {
        let stripped = if k.has_prefix("record.") {
          k[7:].to_owned()
        } else if k.has_prefix("old_record.") {
          k[11:].to_owned()
        } else {
          k
        }
        let top = top_level_segment(stripped)
        match relation_endpoint_storage_key(stripped) {
          Some(sk) => push_unique_str(fields, sk)
          None => ()
        }
        if top.length() > 0 {
          push_unique_str(fields, top)
        }
        if stripped.length() > 0 {
          push_unique_str(fields, stripped)
        }
        if k.length() > 0 {
          push_unique_str(fields, k)
        }
      }
    }
  }
  if !has_update_transfer {
    []
  } else {
    fields
  }
}

///|
pub impl @runtime.ComputationHandle for RecordStateMachineHandle with fn plan_incremental(
  _self,
  _event,
) {
  @runtime.IncrementalPlan::Skip("event-based computation uses apply_event")
}

///|
pub impl @runtime.ComputationHandle for RecordStateMachineHandle with fn resolve_target_ids(
  self,
  ctx,
  event,
) {
  let by_resolver = self.resolve_targets_for_event_cached(ctx, event)
  let out : Array[String] = []
  let seen : Map[String, Bool] = Map([])
  for tr in self.spec.transfers {
    if !rsm_transfer_matches_event(tr, event) {
      continue
    }
    match by_resolver.get(rsm_resolver_key(tr)) {
      Some(ids) =>
        for rid in ids {
          if rid.length() > 0 && !seen.contains(rid) {
            seen.set(rid, true)
            out.push(rid)
          }
        }
      None => ()
    }
  }
  if out.length() == 0 {
    self.trace.record_skip()
  }
  out
}

///|
fn rsm_patch_reads_host_fields(expr : @core.FieldPatchExpr) -> Bool {
  let host_refs : Array[String] = []
  collect_field_patch_host_fields(expr, host_refs)
  host_refs.length() > 0
}

///|
fn RecordStateMachineHandle::needs_pg_self_loop_row_lock(
  self : RecordStateMachineHandle,
  transfers : ArrayView[@core.RecordStateTransferSpec],
) -> Bool {
  if self.spec.version_property is Some(_) {
    return false
  }
  for tr in transfers {
    if tr.host_match is Some(_) {
      return true
    }
    if tr.source_states().contains(tr.next) {
      if tr.compute_patch_name is Some(_) {
        return true
      }
      for fp in tr.patch_fields {
        if rsm_patch_reads_host_fields(fp.expr) {
          return true
        }
      }
    }
  }
  false
}

///|
async fn RecordStateMachineHandle::fetch_host_record(
  self : RecordStateMachineHandle,
  ctx : @runtime.ComputationContext,
  rid : String,
  for_update~ : Bool = false,
) -> @storage.Record? raise @runtime.RuntimeError {
  if ctx
    .table_map(@kernel.Cap::mint())
    .is_relation_or_relation_view(self.host_record) {
    if for_update && ctx.dialect() == @driver.Dialect::Postgres {
      ctx.find_first_relation_by_fields_for_update(
        self.host_record,
        [("id", @driver.SqlValue::Text(rid))],
        lock_mode=Some(@storage.RowLockMode::ForUpdate),
      )
    } else {
      ctx.find_relation_by_id(self.host_record, rid)
    }
  } else {
    ctx.find_one(
      self.host_record,
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
      for_update=for_update && ctx.dialect() == @driver.Dialect::Postgres,
    )
  }
}

///|
pub impl @runtime.ComputationHandle for RecordStateMachineHandle with fn compute_full(
  self,
  ctx,
  host_id,
) {
  let rid = match host_id {
    Some(id) if id.length() > 0 => id
    _ => {
      self.trace.record_skip()
      return @runtime.ComputationOutput::Skip
    }
  }
  let host_rec = match self.fetch_host_record(ctx, rid) {
    Some(rec) => rec
    None => {
      self.trace.record_skip()
      return @runtime.ComputationOutput::Skip
    }
  }
  let patch : Map[String, @driver.SqlValue] = Map([])
  if self.is_writable_property(self.spec.state_property) {
    match host_rec.get(self.spec.state_property) {
      None | Some(@driver.SqlValue::Null) => {
        let init_state_name = self.resolve_initial_state(host_rec)
        let init_val = self.resolve_state_value(init_state_name, None, None)
        patch.set(self.spec.state_property, init_val)
      }
      Some(_) => ()
    }
  }
  match self.spec.version_property {
    Some(vp) if self.is_writable_property(vp) =>
      match host_rec.get(vp) {
        None | Some(@driver.SqlValue::Null) =>
          patch.set(vp, @driver.SqlValue::Int(0L))
        Some(_) => ()
      }
    _ => ()
  }
  if patch.length() == 0 {
    self.trace.record_skip()
    @runtime.ComputationOutput::Skip
  } else {
    self.trace.record_full_recompute()
    @runtime.ComputationOutput::RecordPatch(patch)
  }
}

///|
pub impl @runtime.ComputationHandle for RecordStateMachineHandle with fn compute_incremental(
  self,
  _ctx,
  _event,
  _host_id,
  _last_value,
) {
  self.trace.record_skip()
  @runtime.ComputationOutput::Skip
}

///|
fn resolve_transfer_guard_path(
  guard_spec : @core.TransferCasGuard,
  parent_path : String?,
) -> String? {
  match guard_spec {
    @core.TransferCasGuard::Inherit => parent_path
    @core.TransferCasGuard::RequirePath(path) => Some(path)
    @core.TransferCasGuard::HostSnapshot => None
  }
}

///|
priv enum ExpectedIntGuardResult {
  NotConfigured
  Guard(String, @driver.SqlValue)
  MissingOrInvalid(String)
}

///|
fn RecordStateMachineHandle::extract_expected_int_guard(
  self : RecordStateMachineHandle,
  prop_opt : String?,
  path_opt : String?,
  host_rec : @storage.Record,
  event : @storage.RecordMutationEvent,
) -> ExpectedIntGuardResult {
  match prop_opt {
    None => ExpectedIntGuardResult::NotConfigured
    Some(prop) =>
      match path_opt {
        None =>
          match host_rec.get(prop) {
            Some(cur_val) => ExpectedIntGuardResult::Guard(prop, cur_val)
            None => ExpectedIntGuardResult::Guard(prop, @driver.SqlValue::Null)
          }
        Some(path) => {
          let extracted = extract_event_value_for_kind(
            self.handle_id,
            event,
            path,
            Some(@storage.ColumnLogicalKind::Int),
          ) catch {
            _ =>
              return ExpectedIntGuardResult::MissingOrInvalid(
                "failed to extract integer guard at '" +
                path +
                "' for '" +
                self.host_record +
                "." +
                prop +
                "'",
              )
          }
          match extracted {
            None =>
              ExpectedIntGuardResult::MissingOrInvalid(
                "missing expected value at '" +
                path +
                "' for '" +
                self.host_record +
                "." +
                prop +
                "'",
              )
            Some(@driver.SqlValue::Null) =>
              ExpectedIntGuardResult::MissingOrInvalid(
                "null expected value at '" +
                path +
                "' for '" +
                self.host_record +
                "." +
                prop +
                "'",
              )
            Some(v) => {
              let norm = normalize_patch_value_for_column(
                self.handle_id,
                prop,
                v,
                Some(@storage.ColumnLogicalKind::Int),
              ) catch {
                _ =>
                  return ExpectedIntGuardResult::MissingOrInvalid(
                    "non-integer expected value " +
                    patch_sql_value_desc(v) +
                    " at '" +
                    path +
                    "' for '" +
                    self.host_record +
                    "." +
                    prop +
                    "'",
                  )
              }
              match norm {
                @driver.SqlValue::Int(i) =>
                  ExpectedIntGuardResult::Guard(prop, @driver.SqlValue::Int(i))
                _ =>
                  ExpectedIntGuardResult::MissingOrInvalid(
                    "non-integer expected value " +
                    patch_sql_value_desc(v) +
                    " at '" +
                    path +
                    "' for '" +
                    self.host_record +
                    "." +
                    prop +
                    "'",
                  )
              }
            }
          }
        }
      }
  }
}

///|
pub impl @runtime.ComputationHandle for RecordStateMachineHandle with fn apply_event(
  self,
  ctx,
  event,
  host_id,
  _current_value,
) {
  let rid = match host_id {
    Some(id) if id.length() > 0 => id
    _ => {
      self.trace.record_skip()
      return @runtime.ComputationOutput::Skip
    }
  }

  let by_resolver = self.resolve_targets_for_event_cached(ctx, event)
  let event_matched_transfers : Array[@core.RecordStateTransferSpec] = []
  for tr in self.spec.transfers {
    if !rsm_transfer_matches_event(tr, event) {
      continue
    }
    let targets = by_resolver.get(rsm_resolver_key(tr)).unwrap_or([])
    if targets.contains(rid) {
      event_matched_transfers.push(tr)
    }
  }

  // Conflict rule 1: if the event does not match any transfer trigger targeting `rid`, always Skip.
  if event_matched_transfers.length() == 0 {
    self.trace.record_skip()
    return @runtime.ComputationOutput::Skip
  }

  let need_row_lock = self.needs_pg_self_loop_row_lock(event_matched_transfers)
  let host_rec = match
    self.fetch_host_record(ctx, rid, for_update=need_row_lock) {
    Some(rec) => rec
    None => {
      self.trace.record_skip()
      return @runtime.ComputationOutput::Skip
    }
  }

  let host_state_raw = host_rec.get(self.spec.state_property)
  let current_state_opt = self.identify_current_state(host_rec, host_state_raw)

  // Partition event-matched transfers by whether `cur_state` is in `tr.source_states()` first
  // so an unsatisfied `host_match` on `cur_state` always `Skip`s even when another state
  // declares an enabled transfer for the same trigger event.
  let cur_state_event_transfers : Array[@core.RecordStateTransferSpec] = []
  match current_state_opt {
    Some(cur_state) =>
      for tr in event_matched_transfers {
        if tr.source_states().contains(cur_state) {
          cur_state_event_transfers.push(tr)
        }
      }
    None => ()
  }

  let state_matched_transfers : Array[@core.RecordStateTransferSpec] = []
  let distinct_nexts : Array[String] = []
  if cur_state_event_transfers.length() > 0 {
    for tr in cur_state_event_transfers {
      let host_ok = match tr.host_match {
        None => true
        Some(hm) => eval_record_bool_exp(hm, host_rec)
      }
      if host_ok {
        state_matched_transfers.push(tr)
        push_unique_str(distinct_nexts, tr.next)
      }
    }
    // Current state has >= 1 event-matched transfer, but all failed `host_match` -> Skip.
    if state_matched_transfers.length() == 0 {
      self.trace.record_skip()
      return @runtime.ComputationOutput::Skip
    }
  } else {
    // Current state is not in any event-matched transfer's source states:
    // if >= 1 transfer from other states satisfies `host_match` -> StateCasMismatch;
    // otherwise all transfers failed `host_match` -> Skip.
    let other_guard_matched : Array[@core.RecordStateTransferSpec] = []
    for tr in event_matched_transfers {
      let host_ok = match tr.host_match {
        None => true
        Some(hm) => eval_record_bool_exp(hm, host_rec)
      }
      if host_ok {
        other_guard_matched.push(tr)
      }
    }
    if other_guard_matched.length() == 0 {
      self.trace.record_skip()
      return @runtime.ComputationOutput::Skip
    }
    let actual_desc = match host_state_raw {
      Some(v) => patch_sql_value_desc(v)
      None => "NULL"
    }
    let expected_states : Array[String] = []
    for tr in other_guard_matched {
      for st in tr.source_states() {
        push_unique_str(expected_states, st)
      }
    }
    return self.handle_cas_conflict(
      @runtime.ConcurrencyConflictKind::StateCasMismatch,
      rid,
      "state CAS mismatch on '" +
      self.host_record +
      "." +
      self.spec.state_property +
      "' (expected one of [" +
      join_state_names(expected_states) +
      "], actual " +
      actual_desc +
      ")",
    )
  }

  if distinct_nexts.length() > 1 {
    let cur_label = current_state_opt.unwrap_or("<unknown>")
    raise @runtime.RuntimeError::ComputationFailed(
      computation=self.handle_id,
      message="ambiguous RecordStateMachine transition from state '" +
        cur_label +
        "' on event '" +
        event.record_name +
        "': matched multiple distinct target states [" +
        join_state_names(distinct_nexts) +
        "]",
    )
  }

  let tr = state_matched_transfers[0]
  if state_matched_transfers.length() > 1 {
    for i = 1; i < state_matched_transfers.length(); i = i + 1 {
      let other = state_matched_transfers[i]
      if other.version_guard != tr.version_guard ||
        other.fence_guard != tr.fence_guard {
        let cur_label = current_state_opt.unwrap_or("<unknown>")
        raise @runtime.RuntimeError::ComputationFailed(
          computation=self.handle_id,
          message="ambiguous RecordStateMachine transition from state '" +
            cur_label +
            "' to '" +
            tr.next +
            "' on event '" +
            event.record_name +
            "': matched multiple transfers with conflicting CAS guards",
        )
      }
    }
  }

  let effective_version_path = resolve_transfer_guard_path(
    tr.version_guard,
    self.spec.expected_version_path,
  )
  let effective_fence_path = resolve_transfer_guard_path(
    tr.fence_guard,
    self.spec.expected_fence_path,
  )

  // Fail-closed per-transfer version/fence guard extraction before patch evaluation:
  // when an effective path is resolved (via `Inherit` + parent path or `RequirePath`),
  // missing, `Null`, or non-integer event values must never fall back to `host_rec`.
  let expected_version : (String, @driver.SqlValue)? = match
    self.extract_expected_int_guard(
      self.spec.version_property,
      effective_version_path,
      host_rec,
      event,
    ) {
    ExpectedIntGuardResult::NotConfigured => None
    ExpectedIntGuardResult::Guard(p, v) => Some((p, v))
    ExpectedIntGuardResult::MissingOrInvalid(detail) =>
      return self.handle_cas_conflict(
        @runtime.ConcurrencyConflictKind::VersionConflict,
        rid,
        "version CAS guard failed on '" + self.host_record + "': " + detail,
      )
  }
  let expected_fence : (String, @driver.SqlValue)? = match
    self.extract_expected_int_guard(
      self.spec.fence_property,
      effective_fence_path,
      host_rec,
      event,
    ) {
    ExpectedIntGuardResult::NotConfigured => None
    ExpectedIntGuardResult::Guard(p, v) => Some((p, v))
    ExpectedIntGuardResult::MissingOrInvalid(detail) => {
      // Preserve strict `State -> Version -> Fence` conflict precedence when
      // an explicit expected_version already mismatches the host record.
      match expected_version {
        Some((vp, ev)) => {
          let cur_v = host_rec.get(vp).unwrap_or(@driver.SqlValue::Null)
          if cur_v != ev {
            return self.handle_cas_conflict(
              @runtime.ConcurrencyConflictKind::VersionConflict,
              rid,
              "version CAS mismatch on '" +
              self.host_record +
              "' (actual " +
              patch_sql_value_desc(cur_v) +
              ")",
            )
          }
        }
        None => ()
      }
      return self.handle_cas_conflict(
        @runtime.ConcurrencyConflictKind::FenceLost,
        rid,
        "fence CAS guard failed on '" + self.host_record + "': " + detail,
      )
    }
  }

  // Evaluate all multi-column patch fields against the pre-transition `host_rec`
  // snapshot to eliminate field-order dependencies and partial/torn updates.
  let patch : Map[String, @driver.SqlValue] = Map([])
  self.require_writable_property(self.spec.state_property)
  let next_state_val = self.resolve_state_value(
    tr.next,
    host_state_raw,
    Some(event),
  )
  patch.set(self.spec.state_property, next_state_val)

  for pf in tr.patch_fields {
    self.require_writable_property(pf.property)
    let col_kind = self.col_kinds.get(pf.property)
    let raw_val = eval_field_patch_expr(
      self.handle_id,
      pf.expr,
      host_rec,
      Some(event),
      ctx.now_ms,
      target_kind=col_kind,
    )
    let norm_val = normalize_patch_value_for_column(
      self.handle_id,
      pf.property,
      raw_val,
      col_kind,
    )
    patch.set(pf.property, norm_val)
  }

  match tr.compute_patch_name {
    Some(fn_name) => {
      let patch_fn = match self.callbacks {
        Some(cbs) =>
          match cbs.get_record_state_patch(fn_name) {
            Some(f) => f
            None =>
              raise @runtime.RuntimeError::ComputationFailed(
                computation=self.handle_id,
                message="unregistered RecordStateMachine compute_patch callback: " +
                  fn_name,
              )
          }
        None =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=self.handle_id,
            message="unregistered RecordStateMachine compute_patch callback: " +
              fn_name,
          )
      }
      let extra_patch = patch_fn(
        ctx,
        host_rec.clone(),
        event_for_callback(event),
      )
      let extra_keys : Array[String] = []
      extra_patch.each(fn(k, _v) { extra_keys.push(k) })
      for k in extra_keys {
        self.require_writable_property(k)
        match extra_patch.get(k) {
          Some(raw_v) => {
            let norm_v = normalize_patch_value_for_column(
              self.handle_id,
              k,
              raw_v,
              self.col_kinds.get(k),
            )
            patch.set(k, norm_v)
          }
          None => ()
        }
      }
    }
    None => ()
  }

  match self.spec.version_property {
    Some(vp) if self.is_writable_property(vp) && !patch.contains(vp) => {
      let cur_ver = match host_rec.get(vp) {
        Some(@driver.SqlValue::Int(n)) => n
        _ => 0L
      }
      patch.set(vp, @driver.SqlValue::Int(cur_ver + 1L))
    }
    _ => ()
  }

  let matched_cur_state = current_state_opt.unwrap_or(tr.current)
  let expected_state_val = match host_state_raw {
    None | Some(@driver.SqlValue::Null) => @driver.SqlValue::Null
    Some(_) => self.resolve_state_value(matched_cur_state, None, None)
  }
  let expected_state = Some((self.spec.state_property, expected_state_val))

  let emitted : Array[@storage.RecordMutationEvent] = []
  let outcome = if ctx
    .table_map(@kernel.Cap::mint())
    .is_relation_or_relation_view(self.host_record) {
    // Relation host: single SQL conditional UPDATE <rel_table> SET ... WHERE id = $1 AND state = $2 ... RETURNING *
    ctx.compare_and_set_relation_owned(
      self.host_record,
      rid,
      patch,
      emitted,
      expected_state~,
      expected_version~,
      expected_fence~,
    )
  } else {
    // Entity host: single SQL conditional UPDATE ... WHERE id = $1 AND state = $2 ... RETURNING *
    ctx.compare_and_set_owned(
      self.host_record,
      rid,
      patch,
      emitted,
      expected_state~,
      expected_version~,
      expected_fence~,
      old_record_policy=@storage.UpdateOldRecordPolicy::PlanDriven,
    )
  }
  match outcome {
    @storage.CasUpdateOutcome::Applied(_) => {
      self.trace.record_incremental()
      // The scheduler deletes the row for a patch that gives `_isDeleted_`, as for any other
      // computation; the guarded write above has settled that the transition takes place.
      match patch.get(@core.hard_deletion_property_name) {
        Some(value) if @runtime.is_hard_deletion_truthy(value) =>
          @runtime.ComputationOutput::RecordPatch(
            Map([(@core.hard_deletion_property_name, value)]),
          )
        _ => @runtime.ComputationOutput::Mutations
      }
    }
    @storage.CasUpdateOutcome::NotFound => {
      self.trace.record_skip()
      @runtime.ComputationOutput::Skip
    }
    @storage.CasUpdateOutcome::StateMismatch(actual~) =>
      self.handle_cas_conflict(
        @runtime.ConcurrencyConflictKind::StateCasMismatch,
        rid,
        "state CAS mismatch on '" +
        self.host_record +
        "." +
        self.spec.state_property +
        "' (expected '" +
        matched_cur_state +
        "', actual " +
        patch_sql_value_desc(actual) +
        ")",
      )
    @storage.CasUpdateOutcome::VersionMismatch(actual~) =>
      self.handle_cas_conflict(
        @runtime.ConcurrencyConflictKind::VersionConflict,
        rid,
        "version CAS mismatch on '" +
        self.host_record +
        "' (actual " +
        patch_sql_value_desc(actual) +
        ")",
      )
    @storage.CasUpdateOutcome::FenceMismatch(actual~) =>
      self.handle_cas_conflict(
        @runtime.ConcurrencyConflictKind::FenceLost,
        rid,
        "fence CAS mismatch on '" +
        self.host_record +
        "' (actual " +
        patch_sql_value_desc(actual) +
        ")",
      )
  }
}
