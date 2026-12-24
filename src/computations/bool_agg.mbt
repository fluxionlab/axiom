///|
/// O(1) incremental boolean aggregation engine for `Every` and `Any` backed by
/// transactionally persisted `(total_count, matched_count)` dual counters in
/// `_RealDictionary_` (`BooleanCounters` keys), delegating ALL
/// relation binding, planning, full recomputation, and O(1) incremental step
/// derivation to the single authoritative shared engine in `agg_common.mbt`.
fn bool_agg_eval_counts(
  mode : BoolAggMode,
  total_count : Int64,
  matched_count : Int64,
) -> Bool {
  match mode {
    BoolAggMode::Every(not_empty~) =>
      if total_count == 0L {
        !not_empty
      } else {
        matched_count == total_count
      }
    BoolAggMode::Any => matched_count > 0L
  }
}

///|
/// Boolean projection of the single authoritative `compute_agg_full_summary`
/// in `agg_common.mbt`. Evaluates the predicate against the FULL collection
/// membership, persists `(total_count, matched_count)` dual counters into
/// `_RealDictionary_` under `BooleanCounters` keys, and
/// persists cross-entity `JoinTableLink` per-edge state via `agg_common.mbt`.
async fn compute_bool_agg_full(
  mode : BoolAggMode,
  handle_id : String,
  record_name : String,
  binding : AggRelationBinding,
  match_exp : @core.BoolExp?,
  filter_is_local : Bool,
  inline_host_needs_target : Bool,
  ctx : @runtime.ComputationContext,
  host_id : String?,
  item_predicate : (@storage.Record) -> Bool,
) -> Bool raise @runtime.RuntimeError {
  let summary = compute_agg_full_summary(
    handle_id,
    record_name,
    binding,
    match_exp,
    filter_is_local,
    inline_host_needs_target,
    true,
    ctx,
    host_id,
    item_predicate,
    fn(_rec) { 0.0 },
  )
  let state_slot = @storage.InternalStateSlot::BooleanCounters(host_id~)
  write_bool_counts_state(
    ctx,
    state_slot,
    summary.total_count,
    summary.matched_count,
  )
  bool_agg_eval_counts(mode, summary.total_count, summary.matched_count)
}

///|
/// O(1) dual-counter incremental step for `Every` and `Any`.
/// Acquires PostgreSQL `FOR UPDATE` row lock on Entity hosts before reading or
/// mutating persisted `(total_count, matched_count)` counters in `_RealDictionary_`,
/// and computes exact `(delta_total, delta_matched)` transitions with zero source
/// table scans. Falls back to `compute_full` only when persisted dual counters are
/// missing (legacy unseeded DB) or detectably inconsistent.
async fn compute_bool_agg_incremental(
  mode : BoolAggMode,
  target_scope : @runtime.ComputationTarget,
  binding : AggRelationBinding,
  match_exp : @core.BoolExp?,
  inline_host_needs_target : Bool,
  trace : ExecutionTrace,
  ctx : @runtime.ComputationContext,
  event : @storage.RecordMutationEvent,
  host_id : String?,
  last_value : @driver.SqlValue?,
  item_predicate : (@storage.Record) -> Bool,
) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
  let state_slot = @storage.InternalStateSlot::BooleanCounters(host_id~)
  let mut locked_host_rec : @storage.Record? = None
  let effective_last_value = match
    lock_entity_host_for_update_if_pg(ctx, target_scope, host_id) {
    HostLockOutcome::Missing => {
      trace.record_skip()
      return @runtime.ComputationOutput::Skip
    }
    HostLockOutcome::Locked(rec) => {
      locked_host_rec = Some(rec)
      match target_scope {
        @runtime.ComputationTarget::Property(property~, ..) => rec.get(property)
        _ => last_value
      }
    }
    HostLockOutcome::NotApplicable => {
      lock_internal_state_for_update_if_pg(ctx, state_slot)
      match target_scope {
        @runtime.ComputationTarget::Global(name) =>
          if ctx.dialect() == @driver.Dialect::Postgres {
            ctx.get_global_value(name)
          } else {
            last_value
          }
        @runtime.ComputationTarget::Property(entity~, property~) =>
          if ctx.dialect() == @driver.Dialect::Postgres &&
            ctx
            .table_map(@kernel.Cap::mint())
            .is_relation_or_relation_view(entity) {
            match host_id {
              Some(rid) =>
                match ctx.find_relation_by_id(entity, rid) {
                  Some(rel_rec) => {
                    locked_host_rec = Some(rel_rec)
                    rel_rec.get(property)
                  }
                  None => {
                    trace.record_skip()
                    return @runtime.ComputationOutput::Skip
                  }
                }
              None => {
                trace.record_skip()
                return @runtime.ComputationOutput::Skip
              }
            }
          } else {
            match last_value {
              None => {
                trace.record_skip()
                return @runtime.ComputationOutput::Skip
              }
              Some(_) => last_value
            }
          }
        _ => last_value
      }
    }
  }
  let last_bool : Bool? = match effective_last_value {
    Some(@driver.SqlValue::Bool(b)) => Some(b)
    Some(@driver.SqlValue::Int(i)) => Some(i != 0L)
    _ => None
  }

  match
    compute_agg_incremental_step(
      binding,
      match_exp,
      inline_host_needs_target,
      ctx,
      event,
      host_id,
      item_predicate,
      fn(_rec) { 0.0 },
      locked_host_rec~,
    ) {
    AggIncrementalStep::Fallback(reason) =>
      @runtime.ComputationOutput::FullRecomputeFallback(reason)
    AggIncrementalStep::ExactSingle(item) => {
      let total_count = if item.present { 1L } else { 0L }
      let matched_count = if item.present && item.matched { 1L } else { 0L }
      let state_slot = @storage.InternalStateSlot::BooleanCounters(host_id~)
      let prev_counts = read_bool_counts_state(ctx, state_slot)
      let next_bool = bool_agg_eval_counts(mode, total_count, matched_count)
      match prev_counts {
        Some((old_t, old_m)) if old_t == total_count &&
          old_m == matched_count &&
          last_bool == Some(next_bool) => {
          trace.record_skip()
          return @runtime.ComputationOutput::Skip
        }
        _ => ()
      }
      write_bool_counts_state(ctx, state_slot, total_count, matched_count)
      trace.record_incremental()
      if last_bool == Some(next_bool) {
        @runtime.ComputationOutput::Skip
      } else {
        @runtime.ComputationOutput::Value(@driver.SqlValue::Bool(next_bool))
      }
    }
    AggIncrementalStep::Transitions(list) => {
      if list.length() == 0 {
        trace.record_skip()
        return @runtime.ComputationOutput::Skip
      }
      let mut delta_total = 0L
      let mut delta_matched = 0L
      for pair in list {
        let (old_item, new_item) = pair
        let old_t = if old_item.present { 1L } else { 0L }
        let new_t = if new_item.present { 1L } else { 0L }
        let old_m = if old_item.present && old_item.matched { 1L } else { 0L }
        let new_m = if new_item.present && new_item.matched { 1L } else { 0L }
        delta_total = delta_total + (new_t - old_t)
        delta_matched = delta_matched + (new_m - old_m)
      }
      if delta_total == 0L && delta_matched == 0L {
        trace.record_skip()
        return @runtime.ComputationOutput::Skip
      }
      let state_slot = @storage.InternalStateSlot::BooleanCounters(host_id~)
      let (old_total, old_matched) = match
        read_bool_counts_state(ctx, state_slot) {
        Some(prev) => prev
        None =>
          return @runtime.ComputationOutput::FullRecomputeFallback(
            "missing persisted boolean aggregation dual counters",
          )
      }
      let total_count = old_total + delta_total
      let matched_count = old_matched + delta_matched
      if total_count < 0L || matched_count < 0L || matched_count > total_count {
        return @runtime.ComputationOutput::FullRecomputeFallback(
          "inconsistent dual counters detected in incremental boolean aggregation",
        )
      }
      write_bool_counts_state(ctx, state_slot, total_count, matched_count)
      let next_bool = bool_agg_eval_counts(mode, total_count, matched_count)
      trace.record_incremental()
      if last_bool == Some(next_bool) {
        @runtime.ComputationOutput::Skip
      } else {
        @runtime.ComputationOutput::Value(@driver.SqlValue::Bool(next_bool))
      }
    }
  }
}

///|
/// Data-based `Every` computation handle supporting `Global` and `Property`
/// scopes, `not_empty = false/true` empty-set semantics, declarative 3VL
/// `match_exp`, custom predicates, short-circuit incremental updates, and
/// explicit `IncrementalPlan::FullRecompute` / `FullRecomputeFallback` on
/// irreversible boundaries.
pub struct EveryHandle {
  priv handle_id : String
  priv target_scope : @runtime.ComputationTarget
  priv spec : @core.EverySpec
  priv binding : AggRelationBinding
  priv local_filter_keys : Array[String]
  priv filter_is_local : Bool
  priv nested_filter_deps : Array[NestedDepRule]
  priv callbacks : ComputationCallbacks?
  trace : ExecutionTrace
}

///|
fn EveryHandle::from_table_map(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.EverySpec,
  table_map : @storage.EntityToTableMap?,
  trace : ExecutionTrace,
  callbacks : ComputationCallbacks?,
  join_key~ : @core.JoinKeySpec? = None,
  auto_create_host~ : Bool = false,
) -> EveryHandle {
  let binding = resolve_agg_binding(
    target,
    spec.record_name,
    spec.property_name,
    spec.match_exp,
    [],
    spec.attribute_query,
    spec.callback_name is Some(_),
    table_map,
    join_key~,
    auto_create_host~,
  )
  let (local_filter_keys, filter_is_local, nested_filter_deps) = analyze_agg_filter(
    binding,
    spec.record_name,
    spec.match_exp,
    table_map,
  )
  {
    handle_id: id,
    target_scope: target,
    spec,
    binding,
    local_filter_keys,
    filter_is_local,
    nested_filter_deps,
    callbacks,
    trace,
  }
}

///|
pub fn EveryHandle::new(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.EverySpec,
  schema~ : @core.Schema? = None,
  trace~ : ExecutionTrace? = None,
  callbacks~ : ComputationCallbacks? = None,
) -> EveryHandle {
  let table_map = match schema {
    Some(s) => Some(@storage.EntityToTableMap::from_schema(s))
    None => None
  }
  let t = match trace {
    Some(existing) => existing
    None => ExecutionTrace::new()
  }
  EveryHandle::from_table_map(id, target, spec, table_map, t, callbacks)
}

///|
fn EveryHandle::inline_host_needs_target(self : EveryHandle) -> Bool {
  self.spec.match_exp is Some(_) || self.spec.callback_name is Some(_)
}

///|
fn EveryHandle::lookup_callback(
  self : EveryHandle,
) -> ((@storage.Record) -> Bool)? {
  match (self.spec.callback_name, self.callbacks) {
    (Some(cb_name), Some(cbs)) => cbs.get_every_predicate(cb_name)
    _ => None
  }
}

///|
fn EveryHandle::resolve_predicate(
  self : EveryHandle,
) -> ((@storage.Record) -> Bool) raise @runtime.RuntimeError {
  match self.spec.callback_name {
    None => fn(_rec) { true }
    Some(cb_name) =>
      match self.lookup_callback() {
        Some(f) => f
        None =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=self.handle_id,
            message="unregistered Every callback: " + cb_name,
          )
      }
  }
}

///|
pub impl @runtime.ComputationHandle for EveryHandle with fn id(self) {
  self.handle_id
}

///|
pub impl @runtime.ComputationHandle for EveryHandle with fn target(self) {
  self.target_scope
}

///|
pub impl @runtime.ComputationHandle for EveryHandle with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
pub impl @runtime.ComputationHandle for EveryHandle with fn data_dep_sources(
  self,
) {
  collect_agg_data_dep_sources(
    self.target_scope,
    self.spec.record_name,
    self.binding,
    self.local_filter_keys,
    [],
    self.spec.attribute_query,
    self.nested_filter_deps,
    self.inline_host_needs_target(),
  )
}

///|
pub impl @runtime.ComputationHandle for EveryHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
pub impl @runtime.ComputationHandle for EveryHandle with fn watched_fields_for_source(
  self,
  source_record,
) {
  collect_agg_watched_fields_for_source(
    self.binding,
    self.local_filter_keys,
    [],
    self.spec.attribute_query,
    self.spec.callback_name is Some(_),
    source_record,
  )
}

///|
pub impl @runtime.ComputationHandle for EveryHandle with fn interactions_heard(
  self,
  event_entity,
) {
  @runtime.declared_interactions_heard(
    self.target_scope,
    Every(self.spec),
    None,
    event_entity,
  )
}

///|
pub impl @runtime.ComputationHandle for EveryHandle with fn plan_incremental(
  self,
  event,
) {
  plan_agg_incremental(
    self.spec.record_name,
    self.binding,
    self.local_filter_keys,
    [],
    self.spec.attribute_query,
    self.spec.callback_name is Some(_),
    self.filter_is_local,
    self.nested_filter_deps,
    self.inline_host_needs_target(),
    self.trace,
    event,
  )
}

///|
pub impl @runtime.ComputationHandle for EveryHandle with fn resolve_target_ids(
  self,
  ctx,
  event,
) {
  resolve_agg_target_ids(
    self.target_scope,
    self.binding,
    self.nested_filter_deps,
    ctx,
    event,
  )
}

///|
pub impl @runtime.ComputationHandle for EveryHandle with fn compute_full(
  self,
  ctx,
  host_id,
) {
  match lock_entity_host_for_update_if_pg(ctx, self.target_scope, host_id) {
    HostLockOutcome::Missing => {
      self.trace.record_skip()
      return @runtime.ComputationOutput::Skip
    }
    HostLockOutcome::Locked(_) => ()
    HostLockOutcome::NotApplicable =>
      lock_internal_state_for_update_if_pg(ctx, BooleanCounters(host_id~))
  }
  self.trace.record_full_recompute()
  let pred = self.resolve_predicate()
  let result = compute_bool_agg_full(
    BoolAggMode::Every(not_empty=self.spec.not_empty),
    self.handle_id,
    self.spec.record_name,
    self.binding,
    self.spec.match_exp,
    self.filter_is_local,
    self.inline_host_needs_target(),
    ctx,
    host_id,
    pred,
  )
  @runtime.ComputationOutput::Value(@driver.SqlValue::Bool(result))
}

///|
pub impl @runtime.ComputationHandle for EveryHandle with fn compute_incremental(
  self,
  ctx,
  event,
  host_id,
  last_value,
) {
  let pred = self.resolve_predicate()
  compute_bool_agg_incremental(
    BoolAggMode::Every(not_empty=self.spec.not_empty),
    self.target_scope,
    self.binding,
    self.spec.match_exp,
    self.inline_host_needs_target(),
    self.trace,
    ctx,
    event,
    host_id,
    last_value,
    pred,
  )
}

///|
pub impl @runtime.ComputationHandle for EveryHandle with fn apply_event(
  self,
  _ctx,
  _event,
  _host_id,
  _current_value,
) {
  self.trace.record_skip()
  @runtime.ComputationOutput::Skip
}

///|
/// Data-based `Any` computation handle supporting `Global` and `Property`
/// scopes, declarative 3VL `match_exp`, custom predicates, short-circuit
/// incremental updates, and explicit `IncrementalPlan::FullRecompute` /
/// `FullRecomputeFallback` on irreversible boundaries.
pub struct AnyHandle {
  priv handle_id : String
  priv target_scope : @runtime.ComputationTarget
  priv spec : @core.AnySpec
  priv binding : AggRelationBinding
  priv local_filter_keys : Array[String]
  priv filter_is_local : Bool
  priv nested_filter_deps : Array[NestedDepRule]
  priv callbacks : ComputationCallbacks?
  trace : ExecutionTrace
}

///|
fn AnyHandle::from_table_map(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.AnySpec,
  table_map : @storage.EntityToTableMap?,
  trace : ExecutionTrace,
  callbacks : ComputationCallbacks?,
  join_key~ : @core.JoinKeySpec? = None,
  auto_create_host~ : Bool = false,
) -> AnyHandle {
  let binding = resolve_agg_binding(
    target,
    spec.record_name,
    spec.property_name,
    spec.match_exp,
    [],
    spec.attribute_query,
    spec.callback_name is Some(_),
    table_map,
    join_key~,
    auto_create_host~,
  )
  let (local_filter_keys, filter_is_local, nested_filter_deps) = analyze_agg_filter(
    binding,
    spec.record_name,
    spec.match_exp,
    table_map,
  )
  {
    handle_id: id,
    target_scope: target,
    spec,
    binding,
    local_filter_keys,
    filter_is_local,
    nested_filter_deps,
    callbacks,
    trace,
  }
}

///|
pub fn AnyHandle::new(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.AnySpec,
  schema~ : @core.Schema? = None,
  trace~ : ExecutionTrace? = None,
  callbacks~ : ComputationCallbacks? = None,
) -> AnyHandle {
  let table_map = match schema {
    Some(s) => Some(@storage.EntityToTableMap::from_schema(s))
    None => None
  }
  let t = match trace {
    Some(existing) => existing
    None => ExecutionTrace::new()
  }
  AnyHandle::from_table_map(id, target, spec, table_map, t, callbacks)
}

///|
fn AnyHandle::inline_host_needs_target(self : AnyHandle) -> Bool {
  self.spec.match_exp is Some(_) || self.spec.callback_name is Some(_)
}

///|
fn AnyHandle::lookup_callback(self : AnyHandle) -> ((@storage.Record) -> Bool)? {
  match (self.spec.callback_name, self.callbacks) {
    (Some(cb_name), Some(cbs)) => cbs.get_any_predicate(cb_name)
    _ => None
  }
}

///|
fn AnyHandle::resolve_predicate(
  self : AnyHandle,
) -> ((@storage.Record) -> Bool) raise @runtime.RuntimeError {
  match self.spec.callback_name {
    None => fn(_rec) { true }
    Some(cb_name) =>
      match self.lookup_callback() {
        Some(f) => f
        None =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=self.handle_id,
            message="unregistered Any callback: " + cb_name,
          )
      }
  }
}

///|
pub impl @runtime.ComputationHandle for AnyHandle with fn id(self) {
  self.handle_id
}

///|
pub impl @runtime.ComputationHandle for AnyHandle with fn target(self) {
  self.target_scope
}

///|
pub impl @runtime.ComputationHandle for AnyHandle with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
pub impl @runtime.ComputationHandle for AnyHandle with fn data_dep_sources(self) {
  collect_agg_data_dep_sources(
    self.target_scope,
    self.spec.record_name,
    self.binding,
    self.local_filter_keys,
    [],
    self.spec.attribute_query,
    self.nested_filter_deps,
    self.inline_host_needs_target(),
  )
}

///|
pub impl @runtime.ComputationHandle for AnyHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
pub impl @runtime.ComputationHandle for AnyHandle with fn watched_fields_for_source(
  self,
  source_record,
) {
  collect_agg_watched_fields_for_source(
    self.binding,
    self.local_filter_keys,
    [],
    self.spec.attribute_query,
    self.spec.callback_name is Some(_),
    source_record,
  )
}

///|
pub impl @runtime.ComputationHandle for AnyHandle with fn interactions_heard(
  self,
  event_entity,
) {
  @runtime.declared_interactions_heard(
    self.target_scope,
    Any(self.spec),
    None,
    event_entity,
  )
}

///|
pub impl @runtime.ComputationHandle for AnyHandle with fn plan_incremental(
  self,
  event,
) {
  plan_agg_incremental(
    self.spec.record_name,
    self.binding,
    self.local_filter_keys,
    [],
    self.spec.attribute_query,
    self.spec.callback_name is Some(_),
    self.filter_is_local,
    self.nested_filter_deps,
    self.inline_host_needs_target(),
    self.trace,
    event,
  )
}

///|
pub impl @runtime.ComputationHandle for AnyHandle with fn resolve_target_ids(
  self,
  ctx,
  event,
) {
  resolve_agg_target_ids(
    self.target_scope,
    self.binding,
    self.nested_filter_deps,
    ctx,
    event,
  )
}

///|
pub impl @runtime.ComputationHandle for AnyHandle with fn compute_full(
  self,
  ctx,
  host_id,
) {
  match lock_entity_host_for_update_if_pg(ctx, self.target_scope, host_id) {
    HostLockOutcome::Missing => {
      self.trace.record_skip()
      return @runtime.ComputationOutput::Skip
    }
    HostLockOutcome::Locked(_) => ()
    HostLockOutcome::NotApplicable =>
      lock_internal_state_for_update_if_pg(ctx, BooleanCounters(host_id~))
  }
  self.trace.record_full_recompute()
  let pred = self.resolve_predicate()
  let result = compute_bool_agg_full(
    BoolAggMode::Any,
    self.handle_id,
    self.spec.record_name,
    self.binding,
    self.spec.match_exp,
    self.filter_is_local,
    self.inline_host_needs_target(),
    ctx,
    host_id,
    pred,
  )
  @runtime.ComputationOutput::Value(@driver.SqlValue::Bool(result))
}

///|
pub impl @runtime.ComputationHandle for AnyHandle with fn compute_incremental(
  self,
  ctx,
  event,
  host_id,
  last_value,
) {
  let pred = self.resolve_predicate()
  compute_bool_agg_incremental(
    BoolAggMode::Any,
    self.target_scope,
    self.binding,
    self.spec.match_exp,
    self.inline_host_needs_target(),
    self.trace,
    ctx,
    event,
    host_id,
    last_value,
    pred,
  )
}

///|
pub impl @runtime.ComputationHandle for AnyHandle with fn apply_event(
  self,
  _ctx,
  _event,
  _host_id,
  _current_value,
) {
  self.trace.record_skip()
  @runtime.ComputationOutput::Skip
}
