///|
/// Built-in `RealTime` computation handle supporting `Global` and `Property`
/// (entity and relation host) scopes driven by an injectable `Clock` (`ctx.now_ms`)
/// and `@runtime.clock_tick_event_record_name` (`"_ClockTick_"`).
/// Persists `last_recompute_time` and `next_recompute_time` inside `_RealDictionary_`
/// under `__axiom_rt__:<handle_id>:<host_key>:{last,next}` so aborts roll back atomically.
pub struct RealTimeHandle {
  priv handle_id : String
  priv target_scope : @runtime.ComputationTarget
  priv spec : @core.RealTimeSpec
  priv table_map : @storage.EntityToTableMap?
  trace : ExecutionTrace
  priv callbacks : ComputationCallbacks?
}

///|
fn RealTimeHandle::from_table_map(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.RealTimeSpec,
  table_map : @storage.EntityToTableMap?,
  trace : ExecutionTrace,
  callbacks : ComputationCallbacks?,
) -> RealTimeHandle raise @runtime.RuntimeError {
  match target {
    @runtime.ComputationTarget::Global(_)
    | @runtime.ComputationTarget::Property(..) =>
      {
        handle_id: id,
        target_scope: target,
        spec,
        table_map,
        trace,
        callbacks,
      }
    _ =>
      raise @runtime.RuntimeError::ComputationFailed(
        computation=id,
        message="RealTime only supports Global or Property target scope",
      )
  }
}

///|
pub fn RealTimeHandle::new(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.RealTimeSpec,
  schema~ : @core.Schema? = None,
  trace~ : ExecutionTrace? = None,
  callbacks~ : ComputationCallbacks? = None,
) -> RealTimeHandle raise @runtime.RuntimeError {
  let table_map = match schema {
    Some(s) => Some(@storage.EntityToTableMap::from_schema(s))
    None => None
  }
  let resolved_trace = match trace {
    Some(t) => t
    None => ExecutionTrace::new()
  }
  RealTimeHandle::from_table_map(
    id, target, spec, table_map, resolved_trace, callbacks,
  )
}

///|
fn rt_host_key(host_id : String?) -> String {
  match host_id {
    Some(rid) => rid
    None => "__global__"
  }
}

///|
fn rt_last_time_key(handle_id : String, host_id : String?) -> String {
  "__axiom_rt__:" + handle_id + ":" + rt_host_key(host_id) + ":last"
}

///|
fn rt_next_time_key(handle_id : String, host_id : String?) -> String {
  "__axiom_rt__:" + handle_id + ":" + rt_host_key(host_id) + ":next"
}

///|
fn RealTimeHandle::require_value_fn(
  self : RealTimeHandle,
) -> RealTimeValueFn raise @runtime.RuntimeError {
  match self.callbacks {
    Some(cbs) =>
      match cbs.get_realtime_value(self.spec.callback_name) {
        Some(f) => f
        None =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=self.handle_id,
            message="unregistered RealTime value callback: " +
              self.spec.callback_name,
          )
      }
    None =>
      raise @runtime.RuntimeError::ComputationFailed(
        computation=self.handle_id,
        message="unregistered RealTime value callback: " +
          self.spec.callback_name,
      )
  }
}

///|
fn RealTimeHandle::resolve_next_fn(
  self : RealTimeHandle,
) -> RealTimeNextFn? raise @runtime.RuntimeError {
  match self.spec.next_recompute_name {
    None => None
    Some(next_name) =>
      match self.callbacks {
        Some(cbs) =>
          match cbs.get_realtime_next(next_name) {
            Some(f) => Some(f)
            None =>
              raise @runtime.RuntimeError::ComputationFailed(
                computation=self.handle_id,
                message="unregistered RealTime next_recompute callback: " +
                  next_name,
              )
          }
        None =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=self.handle_id,
            message="unregistered RealTime next_recompute callback: " +
              next_name,
          )
      }
  }
}

///|
async fn RealTimeHandle::is_host_due(
  self : RealTimeHandle,
  ctx : @runtime.ComputationContext,
  host_id : String?,
) -> Bool raise @runtime.RuntimeError {
  let last_val = ctx.get_global_value(rt_last_time_key(self.handle_id, host_id))
  let next_val = ctx.get_global_value(rt_next_time_key(self.handle_id, host_id))
  match (last_val, next_val) {
    (None, None) => true
    (_, Some(@driver.SqlValue::Int(next_ms))) => ctx.now_ms >= next_ms
    _ => false
  }
}

///|
async fn RealTimeHandle::evaluate_and_persist(
  self : RealTimeHandle,
  ctx : @runtime.ComputationContext,
  host_id : String?,
) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
  let value_fn = self.require_value_fn()
  let next_fn = self.resolve_next_fn()
  let deps = resolve_data_deps_in_tx(
    ctx,
    self.target_scope,
    host_id,
    self.spec.data_deps,
    self.spec.attribute_query,
    None,
  )
  let computed_val = value_fn(ctx, ctx.now_ms, deps)
  let next_ms_opt = match next_fn {
    Some(nf) => nf(ctx, ctx.now_ms, deps)
    None => None
  }
  set_internal_state_in_tx(
    ctx,
    rt_last_time_key(self.handle_id, host_id),
    @driver.SqlValue::Int(ctx.now_ms),
  )
  let next_sql = match next_ms_opt {
    Some(next_ms) => @driver.SqlValue::Int(next_ms)
    None => @driver.SqlValue::Null
  }
  set_internal_state_in_tx(
    ctx,
    rt_next_time_key(self.handle_id, host_id),
    next_sql,
  )
  @runtime.ComputationOutput::Value(computed_val)
}

///|
pub impl @runtime.ComputationHandle for RealTimeHandle with fn id(self) {
  self.handle_id
}

///|
pub impl @runtime.ComputationHandle for RealTimeHandle with fn target(self) {
  self.target_scope
}

///|
pub impl @runtime.ComputationHandle for RealTimeHandle with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
pub impl @runtime.ComputationHandle for RealTimeHandle with fn data_dep_sources(
  self,
) {
  let out : Array[String] = [@runtime.clock_tick_event_record_name]
  let dep_keys = collect_data_dep_sources(
    self.target_scope,
    self.table_map,
    self.spec.data_deps,
    self.spec.attribute_query,
  )
  for k in dep_keys {
    push_unique_str(out, k)
  }
  out
}

///|
pub impl @runtime.ComputationHandle for RealTimeHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
pub impl @runtime.ComputationHandle for RealTimeHandle with fn plan_incremental(
  self,
  event,
) {
  if event.record_name == @runtime.clock_tick_event_record_name {
    return @runtime.IncrementalPlan::Incremental([], false)
  }
  match self.target_scope {
    @runtime.ComputationTarget::Property(entity~, ..) if event.record_name ==
      entity &&
      event.kind == @core.MutationEventKind::Delete => {
      self.trace.record_skip()
      return @runtime.IncrementalPlan::Skip("RealTime host record deleted")
    }
    _ => ()
  }
  if data_deps_event_relevant(
      self.target_scope,
      self.table_map,
      self.spec.data_deps,
      self.spec.attribute_query,
      event,
    ) {
    @runtime.IncrementalPlan::FullRecompute("RealTime data dependency changed")
  } else {
    self.trace.record_skip()
    @runtime.IncrementalPlan::Skip("unrelated event for RealTime")
  }
}

///|
pub impl @runtime.ComputationHandle for RealTimeHandle with fn resolve_target_ids(
  self,
  ctx,
  event,
) {
  match self.target_scope {
    @runtime.ComputationTarget::Property(entity~, ..) =>
      if event.record_name == @runtime.clock_tick_event_record_name {
        let all_ids = find_all_host_ids(ctx, entity)
        let due_ids : Array[String] = []
        for rid in all_ids {
          if self.is_host_due(ctx, Some(rid)) {
            due_ids.push(rid)
          }
        }
        if due_ids.length() == 0 {
          self.trace.record_skip()
        }
        due_ids
      } else if event.record_name == entity ||
        same_physical_entity(ctx.storage.table_map, event.record_name, entity) {
        if event.kind == @core.MutationEventKind::Delete {
          []
        } else if event.record_id.length() > 0 {
          [event.record_id]
        } else {
          []
        }
      } else {
        find_all_host_ids(ctx, entity)
      }
    _ => []
  }
}

///|
pub impl @runtime.ComputationHandle for RealTimeHandle with fn compute_full(
  self,
  ctx,
  host_id,
) {
  let out = self.evaluate_and_persist(ctx, host_id)
  self.trace.record_full_recompute()
  out
}

///|
pub impl @runtime.ComputationHandle for RealTimeHandle with fn compute_incremental(
  self,
  ctx,
  event,
  host_id,
  _last_value,
) {
  if event.record_name == @runtime.clock_tick_event_record_name {
    if !self.is_host_due(ctx, host_id) {
      self.trace.record_skip()
      return @runtime.ComputationOutput::Skip
    }
    let out = self.evaluate_and_persist(ctx, host_id)
    self.trace.record_incremental()
    out
  } else {
    @runtime.ComputationOutput::FullRecomputeFallback(
      "non-clock dependency mutation falls back to compute_full",
    )
  }
}

///|
pub impl @runtime.ComputationHandle for RealTimeHandle with fn apply_event(
  self,
  _ctx,
  _event,
  _host_id,
  _current_value,
) {
  self.trace.record_skip()
  @runtime.ComputationOutput::Skip
}
