///|
/// Strict short-circuit incremental & explicit `FullRecompute` truth table for
/// `Every` and `Any` boolean aggregations, delegating ALL relation binding,
/// planning, full recomputation, and O(1) incremental step derivation (including
/// cross-entity `JoinTableLink` transactional per-edge state in `_RealDictionary_`)
/// to the single authoritative shared engine in `agg_common.mbt`.
priv enum BoolTransitionResult {
  ShortCircuitValue(Bool)
  PreserveLast
  NoOpSkip
  NeedsFullRecompute(String)
}

///|
fn bool_agg_eval_counts(
  mode : BoolAggMode,
  total : Int64,
  matched : Int64,
) -> Bool {
  match mode {
    BoolAggMode::Every(not_empty~) =>
      if total == 0L {
        !not_empty
      } else {
        matched == total
      }
    BoolAggMode::Any => matched > 0L
  }
}

///|
/// Exact single-member transition truth table for `Every(not_empty)` and `Any`.
/// Never performs any database query; irreversible transitions explicitly return
/// `NeedsFullRecompute` so the scheduler runs `compute_full`.
fn apply_bool_transition(
  mode : BoolAggMode,
  last_bool : Bool,
  old_state : Bool?,
  new_state : Bool?,
) -> BoolTransitionResult {
  match (old_state, new_state) {
    (None, None) => BoolTransitionResult::NoOpSkip
    (Some(true), Some(true)) | (Some(false), Some(false)) =>
      BoolTransitionResult::NoOpSkip
    (None, Some(false)) =>
      match mode {
        BoolAggMode::Every(_) => BoolTransitionResult::ShortCircuitValue(false)
        BoolAggMode::Any => BoolTransitionResult::NoOpSkip
      }
    (Some(true), Some(false)) =>
      match mode {
        BoolAggMode::Every(_) => BoolTransitionResult::ShortCircuitValue(false)
        BoolAggMode::Any =>
          BoolTransitionResult::NeedsFullRecompute(
            "Any: member transitioned true -> false",
          )
      }
    (None, Some(true)) =>
      match mode {
        BoolAggMode::Every(not_empty~) =>
          if !not_empty || last_bool {
            BoolTransitionResult::PreserveLast
          } else {
            BoolTransitionResult::NeedsFullRecompute(
              "Every(not_empty): added true member while last value is false",
            )
          }
        BoolAggMode::Any => BoolTransitionResult::ShortCircuitValue(true)
      }
    (Some(false), Some(true)) =>
      match mode {
        BoolAggMode::Every(_) =>
          BoolTransitionResult::NeedsFullRecompute(
            "Every: member transitioned false -> true",
          )
        BoolAggMode::Any => BoolTransitionResult::ShortCircuitValue(true)
      }
    (Some(true), None) =>
      match mode {
        BoolAggMode::Every(not_empty~) =>
          if not_empty {
            BoolTransitionResult::NeedsFullRecompute(
              "Every(not_empty): removed true member may leave empty collection",
            )
          } else {
            BoolTransitionResult::PreserveLast
          }
        BoolAggMode::Any =>
          BoolTransitionResult::NeedsFullRecompute(
            "Any: removed true member may clear match",
          )
      }
    (Some(false), None) =>
      match mode {
        BoolAggMode::Every(_) =>
          BoolTransitionResult::NeedsFullRecompute(
            "Every: removed false member may restore truth",
          )
        BoolAggMode::Any => BoolTransitionResult::NoOpSkip
      }
  }
}

///|
fn emit_bool_transition(
  result : BoolTransitionResult,
  last_bool : Bool,
  trace : ExecutionTrace,
) -> @runtime.ComputationOutput {
  match result {
    BoolTransitionResult::ShortCircuitValue(v) => {
      trace.record_incremental()
      if v == last_bool {
        @runtime.ComputationOutput::Skip
      } else {
        @runtime.ComputationOutput::Value(@driver.SqlValue::Bool(v))
      }
    }
    BoolTransitionResult::PreserveLast => {
      trace.record_incremental()
      @runtime.ComputationOutput::Skip
    }
    BoolTransitionResult::NoOpSkip => {
      trace.record_skip()
      @runtime.ComputationOutput::Skip
    }
    BoolTransitionResult::NeedsFullRecompute(reason) =>
      @runtime.ComputationOutput::FullRecomputeFallback(reason)
  }
}

///|
/// Boolean projection of the single authoritative `compute_agg_full_summary`
/// in `agg_common.mbt`. Always evaluates the predicate against the FULL
/// collection membership and persists cross-entity `JoinTableLink` per-edge
/// state via `agg_common.mbt`.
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
  bool_agg_eval_counts(mode, summary.total_count, summary.matched_count)
}

///|
/// Boolean projection of the single authoritative `compute_agg_incremental_step`
/// in `agg_common.mbt`. Strictly forbids full table scans and never duplicates
/// cross-entity `JoinTableLink` DB lookup or snapshot stitching; irreversible
/// transitions explicitly return `ComputationOutput::FullRecomputeFallback`.
async fn compute_bool_agg_incremental(
  mode : BoolAggMode,
  handle_id : String,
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
    HostLockOutcome::NotApplicable => last_value
  }
  let last_bool = match (target_scope, effective_last_value) {
    (_, Some(@driver.SqlValue::Bool(b))) => b
    (_, Some(@driver.SqlValue::Int(i))) => i != 0L
    (@runtime.ComputationTarget::Property(..), None) => {
      trace.record_skip()
      return @runtime.ComputationOutput::Skip
    }
    _ =>
      return @runtime.ComputationOutput::FullRecomputeFallback(
        "missing persisted boolean baseline for incremental bool aggregation",
      )
  }

  match
    compute_agg_incremental_step(
      handle_id,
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
      let total = if item.present { 1L } else { 0L }
      let matched = if item.matched { 1L } else { 0L }
      let next_bool = bool_agg_eval_counts(mode, total, matched)
      if next_bool == last_bool {
        trace.record_skip()
        @runtime.ComputationOutput::Skip
      } else {
        trace.record_incremental()
        @runtime.ComputationOutput::Value(@driver.SqlValue::Bool(next_bool))
      }
    }
    AggIncrementalStep::Transitions(list) => {
      if list.length() == 0 {
        trace.record_skip()
        return @runtime.ComputationOutput::Skip
      }
      let mut short_circuit : Bool? = None
      let mut saw_preserve = false
      for pair in list {
        let (old_item, new_item) = pair
        let old_st = agg_join_item_to_bool_state(old_item)
        let new_st = agg_join_item_to_bool_state(new_item)
        match apply_bool_transition(mode, last_bool, old_st, new_st) {
          BoolTransitionResult::NeedsFullRecompute(reason) =>
            return @runtime.ComputationOutput::FullRecomputeFallback(reason)
          BoolTransitionResult::ShortCircuitValue(v) => short_circuit = Some(v)
          BoolTransitionResult::PreserveLast => saw_preserve = true
          BoolTransitionResult::NoOpSkip => ()
        }
      }
      let combined = match short_circuit {
        Some(v) => BoolTransitionResult::ShortCircuitValue(v)
        None =>
          if saw_preserve {
            BoolTransitionResult::PreserveLast
          } else {
            BoolTransitionResult::NoOpSkip
          }
      }
      emit_bool_transition(combined, last_bool, trace)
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
pub impl @runtime.ComputationHandle for EveryHandle with fn plan_incremental(
  self,
  event,
) {
  plan_bool_agg_incremental(
    BoolAggMode::Every(not_empty=self.spec.not_empty),
    self.spec.record_name,
    self.binding,
    self.spec.match_exp,
    self.local_filter_keys,
    self.spec.attribute_query,
    self.spec.callback_name is Some(_),
    self.lookup_callback(),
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
    _ => ()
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
    self.handle_id,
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
pub impl @runtime.ComputationHandle for AnyHandle with fn plan_incremental(
  self,
  event,
) {
  plan_bool_agg_incremental(
    BoolAggMode::Any,
    self.spec.record_name,
    self.binding,
    self.spec.match_exp,
    self.local_filter_keys,
    self.spec.attribute_query,
    self.spec.callback_name is Some(_),
    self.lookup_callback(),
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
    _ => ()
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
    self.handle_id,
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
