///|
/// Built-in `RealDictionary` computation handle mounted on `Global` scope.
/// Resolves `RecordDep`, `PropertyDep`, and `DictionaryDep` dependencies,
/// supports cascading dictionary derivations, optional incremental planning/execution,
/// and transactional rollback.
pub struct RealDictionaryHandle {
  priv handle_id : String
  priv target_scope : @runtime.ComputationTarget
  priv target_global_name : String
  priv spec : @core.DictionaryComputationSpec
  priv table_map : @storage.EntityToTableMap?
  trace : ExecutionTrace
  priv callbacks : ComputationCallbacks?
}

///|
fn RealDictionaryHandle::from_table_map(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.DictionaryComputationSpec,
  table_map : @storage.EntityToTableMap?,
  trace : ExecutionTrace,
  callbacks : ComputationCallbacks?,
) -> RealDictionaryHandle raise @runtime.RuntimeError {
  match target {
    @runtime.ComputationTarget::Global(name) =>
      {
        handle_id: id,
        target_scope: target,
        target_global_name: name,
        spec,
        table_map,
        trace,
        callbacks,
      }
    _ =>
      raise @runtime.RuntimeError::ComputationFailed(
        computation=id,
        message="RealDictionary computation only supports Global target scope",
      )
  }
}

///|
pub fn RealDictionaryHandle::new(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.DictionaryComputationSpec,
  schema~ : @core.Schema? = None,
  trace~ : ExecutionTrace? = None,
  callbacks~ : ComputationCallbacks? = None,
) -> RealDictionaryHandle raise @runtime.RuntimeError {
  let table_map = match schema {
    Some(s) => Some(@storage.EntityToTableMap::from_schema(s))
    None => None
  }
  let resolved_trace = match trace {
    Some(t) => t
    None => ExecutionTrace::new()
  }
  RealDictionaryHandle::from_table_map(
    id, target, spec, table_map, resolved_trace, callbacks,
  )
}

///|
fn RealDictionaryHandle::effective_data_deps(
  self : RealDictionaryHandle,
) -> Array[@core.DataDepSpec] {
  if self.spec.dictionary_name == self.target_global_name {
    return [..self.spec.data_deps]
  }
  let out = [..self.spec.data_deps]
  let mut already_present = false
  for d in out {
    match d.dep {
      @core.DataDepKind::DictionaryDep(dictionary_name~) if dictionary_name ==
        self.spec.dictionary_name => already_present = true
      _ => ()
    }
    if d.alias_name == self.spec.dictionary_name {
      already_present = true
    }
  }
  if !already_present {
    out.push(
      @core.DataDepSpec::new(
        self.spec.dictionary_name,
        @core.DataDepKind::DictionaryDep(
          dictionary_name=self.spec.dictionary_name,
        ),
      ),
    )
  }
  out
}

///|
fn RealDictionaryHandle::require_compute_fn(
  self : RealDictionaryHandle,
) -> DictionaryComputeFn raise @runtime.RuntimeError {
  match self.callbacks {
    Some(cbs) =>
      match cbs.get_dictionary_compute(self.spec.callback_name) {
        Some(f) => f
        None =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=self.handle_id,
            message="unregistered RealDictionary callback: " +
              self.spec.callback_name,
          )
      }
    None =>
      raise @runtime.RuntimeError::ComputationFailed(
        computation=self.handle_id,
        message="unregistered RealDictionary callback: " +
          self.spec.callback_name,
      )
  }
}

///|
fn RealDictionaryHandle::lookup_incremental_fn(
  self : RealDictionaryHandle,
) -> DictionaryIncrementalFn? {
  match self.callbacks {
    Some(cbs) => cbs.get_dictionary_incremental(self.spec.callback_name)
    None => None
  }
}

///|
fn RealDictionaryHandle::lookup_plan_fn(
  self : RealDictionaryHandle,
) -> DictionaryPlanFn? {
  match self.callbacks {
    Some(cbs) => cbs.get_dictionary_plan(self.spec.callback_name)
    None => None
  }
}

///|
pub impl @runtime.ComputationHandle for RealDictionaryHandle with fn id(self) {
  self.handle_id
}

///|
pub impl @runtime.ComputationHandle for RealDictionaryHandle with fn target(
  self,
) {
  self.target_scope
}

///|
pub impl @runtime.ComputationHandle for RealDictionaryHandle with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
pub impl @runtime.ComputationHandle for RealDictionaryHandle with fn data_dep_sources(
  self,
) {
  collect_data_dep_sources(
    self.target_scope,
    self.table_map,
    self.effective_data_deps(),
    [],
  )
}

///|
pub impl @runtime.ComputationHandle for RealDictionaryHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
pub impl @runtime.ComputationHandle for RealDictionaryHandle with fn interactions_heard(
  self,
  event_entity,
) {
  @runtime.declared_interactions_heard(
    self.target_scope,
    RealDictionary(self.spec),
    self.table_map,
    event_entity,
  )
}

///|
pub impl @runtime.ComputationHandle for RealDictionaryHandle with fn plan_incremental(
  self,
  event,
) {
  let deps = self.effective_data_deps()
  if deps.length() > 0 &&
    !data_deps_event_relevant(
      self.target_scope,
      self.table_map,
      deps,
      [],
      event,
    ) {
    self.trace.record_skip()
    return @runtime.IncrementalPlan::Skip("unrelated event for RealDictionary")
  }
  match self.lookup_plan_fn() {
    Some(pf) => {
      let plan = pf(event_for_callback(event))
      match plan {
        @runtime.IncrementalPlan::Skip(_) => self.trace.record_skip()
        _ => ()
      }
      plan
    }
    None =>
      match self.lookup_incremental_fn() {
        Some(_) => @runtime.IncrementalPlan::Incremental([], true)
        None =>
          @runtime.IncrementalPlan::FullRecompute(
            "RealDictionary data dependency changed",
          )
      }
  }
}

///|
pub impl @runtime.ComputationHandle for RealDictionaryHandle with fn resolve_target_ids(
  _self,
  _ctx,
  _event,
) {
  []
}

///|
pub impl @runtime.ComputationHandle for RealDictionaryHandle with fn compute_full(
  self,
  ctx,
  _host_id,
) {
  let compute_fn = self.require_compute_fn()
  let resolved = resolve_data_deps_in_tx(
    ctx,
    self.target_scope,
    None,
    self.effective_data_deps(),
    [],
    None,
  )
  let val = compute_fn(ctx, resolved)
  self.trace.record_full_recompute()
  @runtime.ComputationOutput::Value(val)
}

///|
pub impl @runtime.ComputationHandle for RealDictionaryHandle with fn compute_incremental(
  self,
  ctx,
  event,
  _host_id,
  last_value,
) {
  match self.lookup_incremental_fn() {
    None =>
      @runtime.ComputationOutput::FullRecomputeFallback(
        "no incremental callback registered for RealDictionary",
      )
    Some(inc_fn) => {
      let selected_keys : Array[String] = match self.lookup_plan_fn() {
        Some(pf) =>
          match pf(event_for_callback(event)) {
            @runtime.IncrementalPlan::Incremental(keys, _) => keys
            _ => []
          }
        None => []
      }
      let resolved = if selected_keys.length() == 0 {
        ResolvedDataDeps::empty()
      } else {
        resolve_data_deps_in_tx(
          ctx,
          self.target_scope,
          None,
          self.effective_data_deps(),
          [],
          Some(selected_keys),
        )
      }
      let out = inc_fn(ctx, event_for_callback(event), last_value, resolved)
      match out {
        @runtime.ComputationOutput::Skip => self.trace.record_skip()
        @runtime.ComputationOutput::FullRecomputeFallback(_) => ()
        _ => self.trace.record_incremental()
      }
      out
    }
  }
}

///|
pub impl @runtime.ComputationHandle for RealDictionaryHandle with fn apply_event(
  self,
  _ctx,
  _event,
  _host_id,
  _current_value,
) {
  self.trace.record_skip()
  @runtime.ComputationOutput::Skip
}
