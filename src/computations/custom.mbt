///|
/// Built-in `Custom` computation handle supporting all 4 target scopes
/// (`Global`, `Entity`, `Relation`, `Property`), both `DataBased` and `EventBased`
/// tracks, explicit `plan_incremental` (including `IncrementalPlan::Async`
/// pass-through to `RuntimeHook::on_async_scheduled`), `use_last_value` enforcement,
/// fail-fast dual non-empty `data_deps` + `event_deps` rejection,
/// and fail-fast missing handler errors.
pub struct CustomHandle {
  priv handle_id : String
  priv target_scope : @runtime.ComputationTarget
  priv spec : @core.CustomComputationSpec
  priv is_event_track : Bool
  priv table_map : @storage.EntityToTableMap?
  trace : ExecutionTrace
  priv callbacks : ComputationCallbacks?
}

///|
fn CustomHandle::from_table_map(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.CustomComputationSpec,
  table_map : @storage.EntityToTableMap?,
  trace : ExecutionTrace,
  callbacks : ComputationCallbacks?,
) -> CustomHandle raise @runtime.RuntimeError {
  // Enforce track exclusivity: reject ambiguous dual non-empty data_deps + event_deps declaration
  // rather than silently dropping event_deps in the single-track Scheduler router.
  if spec.data_deps.length() > 0 && spec.event_deps.length() > 0 {
    raise @runtime.RuntimeError::ComputationFailed(
      computation=id,
      message="Custom computation '" +
        spec.name +
        "' cannot declare both non-empty data_deps and event_deps; choose either DataBased (data_deps) or EventBased (event_deps)",
    )
  }
  let is_event_track = spec.event_deps.length() > 0 &&
    spec.data_deps.length() == 0
  {
    handle_id: id,
    target_scope: target,
    spec,
    is_event_track,
    table_map,
    trace,
    callbacks,
  }
}

///|
pub fn CustomHandle::new(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.CustomComputationSpec,
  schema~ : @core.Schema? = None,
  trace~ : ExecutionTrace? = None,
  callbacks~ : ComputationCallbacks? = None,
) -> CustomHandle raise @runtime.RuntimeError {
  let table_map = match schema {
    Some(s) => Some(@storage.EntityToTableMap::from_schema(s))
    None => None
  }
  let resolved_trace = match trace {
    Some(t) => t
    None => ExecutionTrace::new()
  }
  CustomHandle::from_table_map(
    id, target, spec, table_map, resolved_trace, callbacks,
  )
}

///|
fn CustomHandle::lookup_handlers(
  self : CustomHandle,
) -> CustomComputationHandlers? {
  match self.callbacks {
    Some(cbs) => cbs.get_custom_handlers(self.spec.name)
    None => None
  }
}

///|
fn CustomHandle::require_handlers(
  self : CustomHandle,
) -> CustomComputationHandlers raise @runtime.RuntimeError {
  match self.lookup_handlers() {
    Some(h) => h
    None =>
      raise @runtime.RuntimeError::ComputationFailed(
        computation=self.handle_id,
        message="unregistered Custom computation handlers: " + self.spec.name,
      )
  }
}

///|
/// Single authoritative enforcement of `CustomComputationSpec.use_last_value`
/// shared across both `DataBased` (`compute_incremental`) and `EventBased`
/// (`apply_event`) callback invocations.
fn CustomHandle::clamp_last_value(
  self : CustomHandle,
  val : @driver.SqlValue?,
) -> @driver.SqlValue? {
  if self.spec.use_last_value {
    val
  } else {
    None
  }
}

///|
pub impl @runtime.ComputationHandle for CustomHandle with fn id(self) {
  self.handle_id
}

///|
pub impl @runtime.ComputationHandle for CustomHandle with fn target(self) {
  self.target_scope
}

///|
pub impl @runtime.ComputationHandle for CustomHandle with fn kind(self) {
  if self.is_event_track {
    @runtime.ComputationKind::EventBased
  } else {
    @runtime.ComputationKind::DataBased
  }
}

///|
pub impl @runtime.ComputationHandle for CustomHandle with fn data_dep_sources(
  self,
) {
  @runtime.declared_data_dep_sources(
    self.target_scope,
    Custom(self.spec),
    self.table_map,
  ).unwrap_or([])
}

///|
pub impl @runtime.ComputationHandle for CustomHandle with fn event_dep_sources(
  self,
) {
  if self.is_event_track {
    collect_event_dep_sources(self.spec.event_deps)
  } else {
    []
  }
}

///|
pub impl @runtime.ComputationHandle for CustomHandle with fn event_interaction_names(
  self,
) {
  if self.is_event_track {
    collect_event_dep_interaction_names(self.spec.event_deps)
  } else {
    []
  }
}

///|
/// A computation that is declared as asynchronous and has no handlers here is one an engine
/// has the definition of; without that engine nothing computes it.
pub impl @runtime.ComputationHandle for CustomHandle with fn needs_keeper(self) {
  if self.spec.async_config is Some(_) && self.lookup_handlers() is None {
    Some(AsyncTasks)
  } else {
    None
  }
}

///|
pub impl @runtime.ComputationHandle for CustomHandle with fn interactions_heard(
  self,
  event_entity,
) {
  @runtime.declared_interactions_heard(
    self.target_scope,
    Custom(self.spec),
    self.table_map,
    event_entity,
  )
}

///|
pub impl @runtime.ComputationHandle for CustomHandle with fn plan_incremental(
  self,
  event,
) {
  if self.is_event_track {
    self.trace.record_skip()
    return @runtime.IncrementalPlan::Skip(
      "EventBased Custom computation executes via apply_event",
    )
  }
  match self.lookup_handlers() {
    Some(h) =>
      match h.plan_incremental {
        Some(pf) =>
          match pf(event_for_callback(event)) {
            @runtime.IncrementalPlan::Skip(reason) => {
              self.trace.record_skip()
              @runtime.IncrementalPlan::Skip(reason)
            }
            @runtime.IncrementalPlan::Incremental(dep_keys, needs_lv) =>
              @runtime.IncrementalPlan::Incremental(
                dep_keys,
                needs_lv && self.spec.use_last_value,
              )
            @runtime.IncrementalPlan::FullRecompute(reason) =>
              @runtime.IncrementalPlan::FullRecompute(reason)
            @runtime.IncrementalPlan::Async(payload) =>
              @runtime.IncrementalPlan::Async(payload)
          }
        None => {
          let has_declared_deps = self.spec.data_deps.length() > 0 ||
            self.spec.attribute_query.length() > 0
          if has_declared_deps &&
            !data_deps_event_relevant(
              self.target_scope,
              self.table_map,
              self.spec.data_deps,
              self.spec.attribute_query,
              event,
            ) {
            self.trace.record_skip()
            return @runtime.IncrementalPlan::Skip("unrelated event for Custom")
          }
          match h.compute_incremental {
            Some(_) =>
              @runtime.IncrementalPlan::Incremental(
                [],
                self.spec.use_last_value,
              )
            None =>
              @runtime.IncrementalPlan::FullRecompute(
                "Custom computation has no incremental handler",
              )
          }
        }
      }
    None =>
      // Allow Scheduler to proceed into compute_full so missing handler raises
      // a structured RuntimeError::ComputationFailed inside the transaction.
      @runtime.IncrementalPlan::FullRecompute(
        "unregistered Custom handler fail-fast",
      )
  }
}

///|
pub impl @runtime.ComputationHandle for CustomHandle with fn resolve_target_ids(
  self,
  ctx,
  event,
) {
  match self.target_scope.host_columns() {
    Some((entity, _)) => {
      if self.is_event_track {
        if !event_matches_any_dep(self.spec.event_deps, event) {
          self.trace.record_skip()
          return []
        }
        let h = self.require_handlers()
        if h.apply_event is None {
          raise @runtime.RuntimeError::ComputationFailed(
            computation=self.handle_id,
            message="Custom EventBased computation '" +
              self.spec.name +
              "' is missing required apply_event handler",
          )
        }
        match h.resolve_target_ids {
          Some(resolver) => return resolver(ctx, event_for_callback(event))
          None =>
            return resolve_event_property_default_target_ids(ctx, entity, event)
        }
      }
      let has_custom_plan = match self.lookup_handlers() {
        Some(h) => {
          match h.resolve_target_ids {
            Some(resolver) => return resolver(ctx, event_for_callback(event))
            None => ()
          }
          h.plan_incremental is Some(_)
        }
        None => false
      }
      resolve_property_data_dep_target_ids(
        ctx,
        self.target_scope,
        self.spec.data_deps,
        self.spec.attribute_query,
        event,
        fallback_all_on_irrelevant=has_custom_plan,
      )
    }
    None => []
  }
}

///|
pub impl @runtime.ComputationHandle for CustomHandle with fn compute_full(
  self,
  ctx,
  host_id,
) {
  let handlers = self.require_handlers()
  if self.is_event_track {
    if handlers.apply_event is None {
      raise @runtime.RuntimeError::ComputationFailed(
        computation=self.handle_id,
        message="Custom EventBased computation '" +
          self.spec.name +
          "' is missing required apply_event handler",
      )
    }
    match handlers.compute_full {
      Some(full_fn) => {
        let resolved = resolve_data_deps_in_tx(
          ctx,
          self.target_scope,
          host_id,
          self.spec.data_deps,
          self.spec.attribute_query,
          None,
        )
        let out = full_fn(ctx, host_id, resolved)
        match out {
          @runtime.ComputationOutput::Skip => self.trace.record_skip()
          _ => self.trace.record_full_recompute()
        }
        return out
      }
      None => {
        // EventBased Custom computations without an initializer skip initialize_all / Phase A.
        self.trace.record_skip()
        return @runtime.ComputationOutput::Skip
      }
    }
  }
  match handlers.compute_full {
    None =>
      raise @runtime.RuntimeError::ComputationFailed(
        computation=self.handle_id,
        message="Custom DataBased computation '" +
          self.spec.name +
          "' is missing required compute_full handler",
      )
    Some(full_fn) => {
      let resolved = resolve_data_deps_in_tx(
        ctx,
        self.target_scope,
        host_id,
        self.spec.data_deps,
        self.spec.attribute_query,
        None,
      )
      let out = full_fn(ctx, host_id, resolved)
      match out {
        @runtime.ComputationOutput::Skip => self.trace.record_skip()
        _ => self.trace.record_full_recompute()
      }
      out
    }
  }
}

///|
pub impl @runtime.ComputationHandle for CustomHandle with fn compute_incremental(
  self,
  ctx,
  event,
  host_id,
  last_value,
) {
  if self.is_event_track {
    self.trace.record_skip()
    return @runtime.ComputationOutput::Skip
  }
  let handlers = self.require_handlers()
  match handlers.compute_incremental {
    None =>
      raise @runtime.RuntimeError::ComputationFailed(
        computation=self.handle_id,
        message="Custom computation '" +
          self.spec.name +
          "' returned Incremental plan without a registered compute_incremental handler",
      )
    Some(inc_fn) => {
      let selected_keys : Array[String] = match handlers.plan_incremental {
        Some(pf) =>
          match pf(event_for_callback(event)) {
            @runtime.IncrementalPlan::Incremental(keys, _) => keys
            _ => []
          }
        None => []
      }
      let resolved = resolve_data_deps_in_tx(
        ctx,
        self.target_scope,
        host_id,
        self.spec.data_deps,
        self.spec.attribute_query,
        Some(selected_keys),
      )
      let effective_last = self.clamp_last_value(last_value)
      let out = inc_fn(
        ctx,
        event_for_callback(event),
        host_id,
        effective_last,
        resolved,
      )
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
pub impl @runtime.ComputationHandle for CustomHandle with fn apply_event(
  self,
  ctx,
  event,
  host_id,
  current_value,
) {
  if !self.is_event_track {
    self.trace.record_skip()
    return @runtime.ComputationOutput::Skip
  }
  let handlers = self.require_handlers()
  if !event_matches_any_dep(self.spec.event_deps, event) {
    self.trace.record_skip()
    return @runtime.ComputationOutput::Skip
  }
  match handlers.apply_event {
    None =>
      raise @runtime.RuntimeError::ComputationFailed(
        computation=self.handle_id,
        message="Custom EventBased computation '" +
          self.spec.name +
          "' is missing required apply_event handler",
      )
    Some(ev_fn) => {
      let effective_current = self.clamp_last_value(current_value)
      let out = ev_fn(
        ctx,
        event_for_callback(event),
        host_id,
        effective_current,
      )
      match out {
        @runtime.ComputationOutput::Skip => self.trace.record_skip()
        @runtime.ComputationOutput::FullRecomputeFallback(_) => ()
        _ => self.trace.record_incremental()
      }
      out
    }
  }
}
