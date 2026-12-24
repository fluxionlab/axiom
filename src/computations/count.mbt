///|
/// Data-based `Count` computation handle supporting `Global` and `Property`
/// (entity & relation hosts; `1:1`, `1:n`, `n:1`, `n:n`, self-symmetric,
/// `Filtered*`/`Merged*` views, forward `target.*` / reverse `source.*` / mixed
/// link+target predicates, callbacks, and nested agg-over-agg), delegating all
/// binding, planning, full recomputation, and O(1) incremental updates to the
/// single authoritative shared engine in `agg_common.mbt`.
pub struct CountHandle {
  priv handle_id : String
  priv target_scope : @runtime.ComputationTarget
  priv spec : @core.CountSpec
  priv binding : AggRelationBinding
  priv local_filter_keys : Array[String]
  priv filter_is_local : Bool
  priv nested_filter_deps : Array[NestedDepRule]
  priv use_sql_delta_pushdown : Bool
  priv callbacks : ComputationCallbacks?
  trace : ExecutionTrace
}

///|
fn CountHandle::from_table_map(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.CountSpec,
  table_map : @storage.EntityToTableMap?,
  trace : ExecutionTrace,
  callbacks : ComputationCallbacks?,
  join_key~ : @core.JoinKeySpec? = None,
  auto_create_host~ : Bool = false,
) -> CountHandle {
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
  let use_sql_delta_pushdown = can_use_sql_delta_pushdown(
    target, binding, table_map,
  )
  {
    handle_id: id,
    target_scope: target,
    spec,
    binding,
    local_filter_keys,
    filter_is_local,
    nested_filter_deps,
    use_sql_delta_pushdown,
    callbacks,
    trace,
  }
}

///|
pub fn CountHandle::new(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.CountSpec,
  schema~ : @core.Schema? = None,
  trace~ : ExecutionTrace? = None,
  callbacks~ : ComputationCallbacks? = None,
) -> CountHandle {
  let table_map = match schema {
    Some(s) => Some(@storage.EntityToTableMap::from_schema(s))
    None => None
  }
  let t = match trace {
    Some(existing) => existing
    None => ExecutionTrace::new()
  }
  CountHandle::from_table_map(id, target, spec, table_map, t, callbacks)
}

///|
fn CountHandle::inline_host_needs_target(self : CountHandle) -> Bool {
  self.spec.match_exp is Some(_) || self.spec.callback_name is Some(_)
}

///|
fn CountHandle::resolve_predicate(
  self : CountHandle,
) -> ((@storage.Record) -> Bool) raise @runtime.RuntimeError {
  match self.spec.callback_name {
    None => fn(_rec) { true }
    Some(cb_name) =>
      match self.callbacks {
        Some(cbs) =>
          match cbs.get_count_predicate(cb_name) {
            Some(f) => f
            None =>
              raise @runtime.RuntimeError::ComputationFailed(
                computation=self.handle_id,
                message="unregistered Count callback: " + cb_name,
              )
          }
        None =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=self.handle_id,
            message="unregistered Count callback: " + cb_name,
          )
      }
  }
}

///|
pub impl @runtime.ComputationHandle for CountHandle with fn id(self) {
  self.handle_id
}

///|
pub impl @runtime.ComputationHandle for CountHandle with fn target(self) {
  self.target_scope
}

///|
pub impl @runtime.ComputationHandle for CountHandle with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
pub impl @runtime.ComputationHandle for CountHandle with fn data_dep_sources(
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
pub impl @runtime.ComputationHandle for CountHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
pub impl @runtime.ComputationHandle for CountHandle with fn watched_fields_for_source(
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
pub impl @runtime.ComputationHandle for CountHandle with fn interactions_heard(
  self,
  event_entity,
) {
  @runtime.declared_interactions_heard(
    self.target_scope,
    Count(self.spec),
    None,
    event_entity,
  )
}

///|
pub impl @runtime.ComputationHandle for CountHandle with fn plan_incremental(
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
    needs_last_value=!self.use_sql_delta_pushdown,
  )
}

///|
pub impl @runtime.ComputationHandle for CountHandle with fn resolve_target_ids(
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
pub impl @runtime.ComputationHandle for CountHandle with fn compute_full(
  self,
  ctx,
  host_id,
) {
  if binding_uses_join_edge_state(self.binding) {
    match lock_entity_host_for_update_if_pg(ctx, self.target_scope, host_id) {
      HostLockOutcome::Missing => {
        self.trace.record_skip()
        return @runtime.ComputationOutput::Skip
      }
      _ => ()
    }
  }
  self.trace.record_full_recompute()
  let pred = self.resolve_predicate()
  let (_sum, total) = compute_agg_full(
    self.handle_id,
    self.spec.record_name,
    self.binding,
    self.spec.match_exp,
    self.filter_is_local,
    self.inline_host_needs_target(),
    ctx,
    host_id,
    pred,
    fn(_rec) { 1.0 },
  )
  @runtime.ComputationOutput::Value(@driver.SqlValue::Int(total))
}

///|
pub impl @runtime.ComputationHandle for CountHandle with fn compute_incremental(
  self,
  ctx,
  event,
  host_id,
  last_value,
) {
  if self.use_sql_delta_pushdown {
    match (self.target_scope, host_id) {
      (@runtime.ComputationTarget::Property(entity~, property~), Some(rid)) => {
        let mut locked_host_rec : @storage.Record? = None
        if binding_uses_join_edge_state(self.binding) {
          match
            lock_entity_host_for_update_if_pg(ctx, self.target_scope, host_id) {
            HostLockOutcome::Missing => {
              self.trace.record_skip()
              return @runtime.ComputationOutput::Skip
            }
            HostLockOutcome::Locked(rec) => locked_host_rec = Some(rec)
            HostLockOutcome::NotApplicable => ()
          }
        }
        let pred = self.resolve_predicate()
        match
          compute_agg_delta(
            self.binding,
            self.spec.match_exp,
            self.inline_host_needs_target(),
            ctx,
            event,
            host_id,
            pred,
            fn(_rec) { 1.0 },
            locked_host_rec~,
          ) {
          NumericIncrementalDelta::Fallback(reason) =>
            return @runtime.ComputationOutput::FullRecomputeFallback(reason)
          NumericIncrementalDelta::Delta(count_delta~, ..) =>
            if count_delta == 0L {
              self.trace.record_skip()
              return @runtime.ComputationOutput::Skip
            } else {
              let out = apply_sql_atomic_delta_in_tx(
                ctx,
                entity,
                property,
                rid,
                @driver.SqlValue::Int(count_delta),
              )
              match out {
                @runtime.ComputationOutput::Skip => self.trace.record_skip()
                _ => self.trace.record_incremental()
              }
              return out
            }
          NumericIncrementalDelta::ExactSingle(count~, ..) => {
            self.trace.record_incremental()
            return @runtime.ComputationOutput::Value(
              @driver.SqlValue::Int(count),
            )
          }
        }
      }
      _ => ()
    }
  }
  let base = match (self.target_scope, last_value) {
    (_, Some(@driver.SqlValue::Int(v))) => v
    (@runtime.ComputationTarget::Property(..), None) => {
      self.trace.record_skip()
      return @runtime.ComputationOutput::Skip
    }
    _ =>
      return @runtime.ComputationOutput::FullRecomputeFallback(
        "missing persisted integer baseline for incremental count",
      )
  }
  let pred = self.resolve_predicate()
  match
    compute_agg_delta(
      self.binding,
      self.spec.match_exp,
      self.inline_host_needs_target(),
      ctx,
      event,
      host_id,
      pred,
      fn(_rec) { 1.0 },
    ) {
    NumericIncrementalDelta::Fallback(reason) =>
      @runtime.ComputationOutput::FullRecomputeFallback(reason)
    NumericIncrementalDelta::Delta(count_delta~, ..) =>
      if count_delta == 0L {
        self.trace.record_skip()
        @runtime.ComputationOutput::Skip
      } else {
        self.trace.record_incremental()
        let next = if base + count_delta < 0L { 0L } else { base + count_delta }
        @runtime.ComputationOutput::Value(@driver.SqlValue::Int(next))
      }
    NumericIncrementalDelta::ExactSingle(count~, ..) =>
      if count == base {
        self.trace.record_skip()
        @runtime.ComputationOutput::Skip
      } else {
        self.trace.record_incremental()
        @runtime.ComputationOutput::Value(@driver.SqlValue::Int(count))
      }
  }
}

///|
pub impl @runtime.ComputationHandle for CountHandle with fn compute_batch_incremental(
  self,
  ctx,
  events,
  skip_hosts,
) {
  if !self.use_sql_delta_pushdown {
    return false
  }
  try_coalesce_int_create_batch_delta(
    ctx,
    self.binding,
    self.target_scope,
    self.spec.match_exp,
    self.spec.callback_name is Some(_),
    events,
    skip_hosts,
    fn(_rec) { Some(1L) },
    self.trace,
  )
}

///|
pub impl @runtime.ComputationHandle for CountHandle with fn apply_event(
  self,
  _ctx,
  _event,
  _host_id,
  _current_value,
) {
  self.trace.record_skip()
  @runtime.ComputationOutput::Skip
}
