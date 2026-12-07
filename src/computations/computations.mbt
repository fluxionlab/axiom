///|
/// Observable execution counter tracking how many times a computation executed
/// incrementally, via full recomputation, or skipped.
pub struct ExecutionTrace {
  priv mut incremental_hits : Int32
  priv mut full_recompute_hits : Int32
  priv mut skip_hits : Int32
}

///|
pub fn ExecutionTrace::new() -> ExecutionTrace {
  { incremental_hits: 0, full_recompute_hits: 0, skip_hits: 0, }
}

///|
pub fn ExecutionTrace::record_incremental(self : ExecutionTrace) -> Unit {
  self.incremental_hits = self.incremental_hits + 1
}

///|
pub fn ExecutionTrace::record_full_recompute(self : ExecutionTrace) -> Unit {
  self.full_recompute_hits = self.full_recompute_hits + 1
}

///|
pub fn ExecutionTrace::record_skip(self : ExecutionTrace) -> Unit {
  self.skip_hits = self.skip_hits + 1
}

///|
pub fn ExecutionTrace::incremental_count(self : ExecutionTrace) -> Int32 {
  self.incremental_hits
}

///|
pub fn ExecutionTrace::full_recompute_count(self : ExecutionTrace) -> Int32 {
  self.full_recompute_hits
}

///|
pub fn ExecutionTrace::skip_count(self : ExecutionTrace) -> Int32 {
  self.skip_hits
}

///|
/// Data-based `Count` computation handle (vertical spine skeleton; expanded in M-03).
pub struct CountHandle {
  priv handle_id : String
  priv target_scope : @runtime.ComputationTarget
  priv spec : @core.CountSpec
  trace : ExecutionTrace
}

///|
pub fn CountHandle::new(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.CountSpec,
) -> CountHandle {
  { handle_id: id, target_scope: target, spec, trace: ExecutionTrace::new(), }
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
  [self.spec.record_name]
}

///|
pub impl @runtime.ComputationHandle for CountHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
pub impl @runtime.ComputationHandle for CountHandle with fn plan_incremental(
  self,
  event,
) {
  if event.record_name != self.spec.record_name {
    return @runtime.IncrementalPlan::Skip("unrelated entity")
  }
  match event.kind {
    @core.MutationEventKind::Create | @core.MutationEventKind::Delete =>
      match self.spec.match_exp {
        None => @runtime.IncrementalPlan::Incremental([], true)
        Some(_) =>
          @runtime.IncrementalPlan::FullRecompute(
            "filtered count recompute fallback",
          )
      }
    @core.MutationEventKind::Update =>
      match self.spec.match_exp {
        None =>
          @runtime.IncrementalPlan::Skip("unfiltered count ignores update")
        Some(_) =>
          @runtime.IncrementalPlan::FullRecompute(
            "filtered count update recompute",
          )
      }
    @core.MutationEventKind::Any =>
      @runtime.IncrementalPlan::FullRecompute("generic mutation event")
  }
}

///|
pub impl @runtime.ComputationHandle for CountHandle with fn resolve_target_ids(
  self,
  _ctx,
  event,
) {
  match self.target_scope {
    @runtime.ComputationTarget::Property(entity~, ..) =>
      if event.record_name == entity && event.record_id.length() > 0 {
        [event.record_id]
      } else {
        []
      }
    _ => []
  }
}

///|
pub impl @runtime.ComputationHandle for CountHandle with fn compute_full(
  self,
  ctx,
  _host_id,
) {
  self.trace.record_full_recompute()
  let rows = ctx.storage.find_in_tx(ctx.tx, self.spec.record_name) catch {
    err => raise @runtime.RuntimeError::Storage(err)
  }
  @runtime.ComputationOutput::Value(
    @driver.SqlValue::Int(rows.length().to_int64()),
  )
}

///|
pub impl @runtime.ComputationHandle for CountHandle with fn compute_incremental(
  self,
  _ctx,
  event,
  _host_id,
  last_value,
) {
  let base = match last_value {
    Some(@driver.SqlValue::Int(v)) => v
    _ => 0L
  }
  let delta = match event.kind {
    @core.MutationEventKind::Create => 1L
    @core.MutationEventKind::Delete => -1L
    _ => {
      self.trace.record_skip()
      return @runtime.ComputationOutput::Skip
    }
  }
  self.trace.record_incremental()
  let next = if base + delta < 0L { 0L } else { base + delta }
  @runtime.ComputationOutput::Value(@driver.SqlValue::Int(next))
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

///|
/// Event-based `StateMachine` computation handle (vertical spine skeleton; expanded in M-03).
pub struct StateMachineHandle {
  priv handle_id : String
  priv target_scope : @runtime.ComputationTarget
  priv spec : @core.StateMachineSpec
  trace : ExecutionTrace
}

///|
pub fn StateMachineHandle::new(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.StateMachineSpec,
) -> StateMachineHandle {
  { handle_id: id, target_scope: target, spec, trace: ExecutionTrace::new(), }
}

///|
pub fn StateMachineHandle::initial_state(self : StateMachineHandle) -> String {
  self.spec.initial_state
}

///|
pub impl @runtime.ComputationHandle for StateMachineHandle with fn id(self) {
  self.handle_id
}

///|
pub impl @runtime.ComputationHandle for StateMachineHandle with fn target(self) {
  self.target_scope
}

///|
pub impl @runtime.ComputationHandle for StateMachineHandle with fn kind(_self) {
  @runtime.ComputationKind::EventBased
}

///|
pub impl @runtime.ComputationHandle for StateMachineHandle with fn data_dep_sources(
  _self,
) {
  []
}

///|
pub impl @runtime.ComputationHandle for StateMachineHandle with fn event_dep_sources(
  self,
) {
  let sources : Array[String] = []
  for tr in self.spec.transfers {
    if !sources.contains(tr.trigger_record) {
      sources.push(tr.trigger_record)
    }
  }
  sources
}

///|
pub impl @runtime.ComputationHandle for StateMachineHandle with fn plan_incremental(
  _self,
  _event,
) {
  @runtime.IncrementalPlan::Skip("event-based computation uses apply_event")
}

///|
pub impl @runtime.ComputationHandle for StateMachineHandle with fn resolve_target_ids(
  _self,
  _ctx,
  _event,
) {
  []
}

///|
pub impl @runtime.ComputationHandle for StateMachineHandle with fn compute_full(
  self,
  _ctx,
  _host_id,
) {
  self.trace.record_full_recompute()
  @runtime.ComputationOutput::Value(
    @driver.SqlValue::Text(self.spec.initial_state),
  )
}

///|
pub impl @runtime.ComputationHandle for StateMachineHandle with fn compute_incremental(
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
pub impl @runtime.ComputationHandle for StateMachineHandle with fn apply_event(
  self,
  _ctx,
  event,
  _host_id,
  _current_value,
) {
  for tr in self.spec.transfers {
    if tr.trigger_record == event.record_name &&
      (
        tr.trigger_mutation == @core.MutationEventKind::Any ||
        tr.trigger_mutation == event.kind
      ) {
      self.trace.record_incremental()
      return @runtime.ComputationOutput::Value(@driver.SqlValue::Text(tr.next))
    }
  }
  self.trace.record_skip()
  @runtime.ComputationOutput::Skip
}

///|
/// Constructs a built-in `&@runtime.ComputationHandle` from a declarative `ComputationSpec`.
/// Computations scheduled for `Q-04` return a typed `RuntimeError::Unsupported`.
pub fn build_computation_handle(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.ComputationSpec,
) -> &@runtime.ComputationHandle raise @runtime.RuntimeError {
  match spec {
    @core.ComputationSpec::Count(c) =>
      (CountHandle::new(id, target, c) : &@runtime.ComputationHandle)
    @core.ComputationSpec::StateMachine(sm) =>
      (StateMachineHandle::new(id, target, sm) : &@runtime.ComputationHandle)
    _ =>
      raise @runtime.RuntimeError::Unsupported(
        "computation operator reserved for Q-04 (id=" + id + ")",
      )
  }
}
