///|
/// Built-in `RealTime` computation handle supporting `Global` and `Property`
/// (entity and relation host) scopes driven by an injectable `Clock` (`ctx.now_ms`)
/// and `@runtime.clock_tick_event_record_name` (`"_ClockTick_"`).
/// Persists `last_recompute_time`, `next_recompute_time`, and monotonic timer
/// `generation_fence` inside `_RealDictionary_` under
/// `__axiom_rt__:<handle_id>:<host_key>:{last,next,gen}` so aborts roll back
/// atomically, and forwards finite wake-up / cancellation requests to
/// `ctx.schedule_timer` (`D-07`, `REQ-05`).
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
fn rt_gen_key(handle_id : String, host_id : String?) -> String {
  "__axiom_rt__:" + handle_id + ":" + rt_host_key(host_id) + ":gen"
}

///|
fn rt_target_record_name(target : @runtime.ComputationTarget) -> String {
  match target {
    @runtime.ComputationTarget::Property(entity~, ..) => entity
    @runtime.ComputationTarget::Properties(record~, ..) => record
    @runtime.ComputationTarget::Entity(name) => name
    @runtime.ComputationTarget::Relation(name) => name
    @runtime.ComputationTarget::Global(name) => name
  }
}

///|
async fn RealTimeHandle::bump_timer_generation_in_tx(
  self : RealTimeHandle,
  ctx : @runtime.ComputationContext,
  host_id : String?,
) -> Int64 raise @runtime.RuntimeError {
  let gen_key = rt_gen_key(self.handle_id, host_id)
  let prev_gen : Int64 = match ctx.get_global_value(gen_key) {
    Some(@driver.SqlValue::Int(g)) => g
    _ => 0L
  }
  let next_gen = prev_gen + 1L
  set_internal_state_in_tx(ctx, gen_key, @driver.SqlValue::Int(next_gen))
  next_gen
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
  let prev_next_val = ctx.get_global_value(
    rt_next_time_key(self.handle_id, host_id),
  )
  let had_finite_prev = match prev_next_val {
    Some(@driver.SqlValue::Int(_)) => true
    _ => false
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
  let host_key = rt_host_key(host_id)
  let trigger_key = "realtime:" + self.handle_id + ":" + host_key
  let record_name = rt_target_record_name(self.target_scope)
  match next_ms_opt {
    Some(due_at_ms) => {
      let gen = self.bump_timer_generation_in_tx(ctx, host_id)
      ctx.schedule_timer(
        @runtime.TimerScheduleRequest::new(
          trigger_key~,
          record_name~,
          record_id=host_key,
          due_at_ms~,
          generation_fence=gen,
          cancel=false,
        ),
      )
    }
    None =>
      if had_finite_prev {
        let gen = self.bump_timer_generation_in_tx(ctx, host_id)
        ctx.schedule_timer(
          @runtime.TimerScheduleRequest::new(
            trigger_key~,
            record_name~,
            record_id=host_key,
            due_at_ms=ctx.now_ms,
            generation_fence=gen,
            cancel=true,
          ),
        )
      }
  }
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
  match
    classify_data_dep_event_impact(
      self.target_scope,
      self.table_map,
      self.spec.data_deps,
      self.spec.attribute_query,
      event,
    ) {
    DataDepEventImpact::Irrelevant => {
      self.trace.record_skip()
      @runtime.IncrementalPlan::Skip("unrelated event for RealTime")
    }
    DataDepEventImpact::SingleHost(_) | DataDepEventImpact::AllHosts =>
      @runtime.IncrementalPlan::FullRecompute(
        "RealTime data dependency changed",
      )
  }
}

///|
/// Extracted targeted wake-up metadata from a synthetic `_ClockTick_` event emitted
/// by `ScheduledTriggerEngine::execute_realtime_trigger`.
priv struct TargetedClockTick {
  host_entity : String
  record_id : String
  trigger_key : String?
  generation_fence : Int64?
}

///|
fn extract_targeted_clock_tick(
  event : @storage.RecordMutationEvent,
) -> TargetedClockTick? {
  match event.record {
    None => None
    Some(rec) => {
      let host_entity = match
        rec.get("host_entity").bind(@driver.SqlValue::as_text) {
        Some(s) if s.length() > 0 => s
        _ => return None
      }
      let record_id = match
        rec.get("record_id").bind(@driver.SqlValue::as_text) {
        Some(s) if s.length() > 0 => s
        _ => return None
      }
      let trigger_key = match
        rec.get("trigger_key").bind(@driver.SqlValue::as_text) {
        Some(s) if s.length() > 0 => Some(s)
        _ => None
      }
      let generation_fence = match rec.get("generation_fence") {
        Some(@driver.SqlValue::Int(g)) => Some(g)
        _ => None
      }
      Some({ host_entity, record_id, trigger_key, generation_fence, })
    }
  }
}

///|
async fn RealTimeHandle::matches_targeted_clock_tick(
  self : RealTimeHandle,
  ctx : @runtime.ComputationContext,
  tick : TargetedClockTick,
  host_id : String?,
) -> Bool raise @runtime.RuntimeError {
  if tick.host_entity != rt_target_record_name(self.target_scope) {
    return false
  }
  let expected_host_key = rt_host_key(host_id)
  if tick.record_id != expected_host_key {
    return false
  }
  match tick.trigger_key {
    Some(tk) => {
      let expected_tk = "realtime:" + self.handle_id + ":" + expected_host_key
      if tk != expected_tk {
        return false
      }
    }
    None => ()
  }
  match tick.generation_fence {
    Some(fence) =>
      match ctx.get_global_value(rt_gen_key(self.handle_id, host_id)) {
        Some(@driver.SqlValue::Int(stored_gen)) if stored_gen != fence =>
          return false
        _ => ()
      }
    None => ()
  }
  self.is_host_due(ctx, host_id)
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
        match extract_targeted_clock_tick(event) {
          Some(tick) => {
            if tick.host_entity != entity {
              self.trace.record_skip()
              return []
            }
            let rid = tick.record_id
            if self.matches_targeted_clock_tick(ctx, tick, Some(rid)) {
              [rid]
            } else {
              self.trace.record_skip()
              []
            }
          }
          None => {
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
          }
        }
      } else {
        resolve_property_data_dep_target_ids(
          ctx,
          self.target_scope,
          self.spec.data_deps,
          self.spec.attribute_query,
          event,
        )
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
    let is_due = match extract_targeted_clock_tick(event) {
      Some(tick) => self.matches_targeted_clock_tick(ctx, tick, host_id)
      None => self.is_host_due(ctx, host_id)
    }
    if !is_due {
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
