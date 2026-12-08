///|
fn avg_state_key(handle_id : String, host_id : String?) -> String {
  let host_key = match host_id {
    Some(hid) => hid
    None => "__global__"
  }
  "__axiom_avg__:" + handle_id + ":" + host_key
}

///|
/// Data-based `Average` computation handle supporting `Global` and `Property` scopes.
/// Persists numerator (`sum`) and denominator (`count`) transactionally in `_RealDictionary_`
/// under the `__axiom_avg__:<handle_id>:<host_key>` namespace (`D-01`) so aborted transactions
/// atomically roll back both the derived value and internal state, with `Null`/non-finite
/// values counted as `0.0` in the numerator and included in the denominator (`D-02`).
pub struct AverageHandle {
  priv handle_id : String
  priv target_scope : @runtime.ComputationTarget
  priv spec : @core.AverageSpec
  priv binding : AggRelationBinding
  priv local_filter_keys : Array[String]
  priv local_value_fields : Array[String]
  priv filter_is_local : Bool
  priv nested_filter_deps : Array[NestedDepRule]
  priv output_is_int : Bool
  priv callbacks : ComputationCallbacks?
  trace : ExecutionTrace
}

///|
fn AverageHandle::from_table_map(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.AverageSpec,
  table_map : @storage.EntityToTableMap?,
  trace : ExecutionTrace,
  callbacks : ComputationCallbacks?,
) -> AverageHandle {
  let value_fields = if spec.value_field.length() > 0 {
    [spec.value_field]
  } else {
    []
  }
  let binding = resolve_agg_binding(
    target,
    spec.record_name,
    spec.property_name,
    spec.match_exp,
    value_fields,
    spec.attribute_query,
    spec.callback_name is Some(_),
    table_map,
  )
  let (_all_fkeys, local_filter_keys, filter_is_local) = extract_filter_metadata(
    spec.match_exp,
  )
  let local_value_fields = extract_local_keys_from_fields(value_fields, [])
  let filter_base = binding_filter_base_entity(binding, spec.record_name)
  let nested_filter_deps = resolve_nested_filter_deps(
    filter_base,
    spec.match_exp,
    table_map,
  )
  let output_is_int = resolve_target_column_is_int(target, table_map)
  {
    handle_id: id,
    target_scope: target,
    spec,
    binding,
    local_filter_keys,
    local_value_fields,
    filter_is_local,
    nested_filter_deps,
    output_is_int,
    callbacks,
    trace,
  }
}

///|
pub fn AverageHandle::new(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.AverageSpec,
  schema~ : @core.Schema? = None,
  trace~ : ExecutionTrace? = None,
  callbacks~ : ComputationCallbacks? = None,
) -> AverageHandle {
  let table_map = match schema {
    Some(s) => Some(@storage.EntityToTableMap::from_schema(s))
    None => None
  }
  let t = match trace {
    Some(existing) => existing
    None => ExecutionTrace::new()
  }
  AverageHandle::from_table_map(id, target, spec, table_map, t, callbacks)
}

///|
fn AverageHandle::resolve_evaluator(
  self : AverageHandle,
) -> ((@storage.Record) -> Double) raise @runtime.RuntimeError {
  match self.spec.callback_name {
    Some(cb_name) =>
      match self.callbacks {
        Some(cbs) =>
          match cbs.get_average_callback(cb_name) {
            Some(f) => fn(rec) { sanitize_double(f(rec)) }
            None =>
              raise @runtime.RuntimeError::ComputationFailed(
                computation=self.handle_id,
                message="unregistered Average callback: " + cb_name,
              )
          }
        None =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=self.handle_id,
            message="unregistered Average callback: " + cb_name,
          )
      }
    None => {
      let vf = self.spec.value_field
      fn(rec) { extract_numeric_field(rec, vf) }
    }
  }
}

///|
pub impl @runtime.ComputationHandle for AverageHandle with fn id(self) {
  self.handle_id
}

///|
pub impl @runtime.ComputationHandle for AverageHandle with fn target(self) {
  self.target_scope
}

///|
pub impl @runtime.ComputationHandle for AverageHandle with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
pub impl @runtime.ComputationHandle for AverageHandle with fn data_dep_sources(
  self,
) {
  collect_agg_data_dep_sources(
    self.target_scope,
    self.spec.record_name,
    self.binding,
    self.local_filter_keys,
    self.local_value_fields,
    self.spec.attribute_query,
    self.nested_filter_deps,
    true,
  )
}

///|
pub impl @runtime.ComputationHandle for AverageHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
pub impl @runtime.ComputationHandle for AverageHandle with fn plan_incremental(
  self,
  event,
) {
  plan_numeric_agg_incremental(
    self.spec.record_name,
    self.binding,
    self.spec.match_exp,
    self.local_filter_keys,
    self.local_value_fields,
    self.spec.attribute_query,
    self.spec.callback_name is Some(_),
    self.filter_is_local,
    self.nested_filter_deps,
    self.trace,
    event,
  )
}

///|
pub impl @runtime.ComputationHandle for AverageHandle with fn resolve_target_ids(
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
pub impl @runtime.ComputationHandle for AverageHandle with fn compute_full(
  self,
  ctx,
  host_id,
) {
  self.trace.record_full_recompute()
  let eval_value = self.resolve_evaluator()
  let (sum, count) = compute_numeric_agg_full(
    self.handle_id,
    self.spec.record_name,
    self.binding,
    self.spec.match_exp,
    ctx,
    host_id,
    eval_value,
  )
  let clean_sum = if count <= 0L { 0.0 } else { sanitize_double(sum) }
  let state_key = avg_state_key(self.handle_id, host_id)
  write_sum_count_state(ctx, state_key, clean_sum, count)
  let avg = if count > 0L {
    sanitize_double(clean_sum / count.to_double())
  } else {
    0.0
  }
  @runtime.ComputationOutput::Value(
    encode_numeric_output(avg, self.output_is_int),
  )
}

///|
pub impl @runtime.ComputationHandle for AverageHandle with fn compute_incremental(
  self,
  ctx,
  event,
  host_id,
  last_value,
) {
  match (self.target_scope, last_value) {
    (@runtime.ComputationTarget::Property(..), None) => {
      // Host record disappeared (e.g. deleted in this transaction or outside host view).
      self.trace.record_skip()
      return @runtime.ComputationOutput::Skip
    }
    _ => ()
  }
  let state_key = avg_state_key(self.handle_id, host_id)
  let (old_sum, old_count) = match read_sum_count_state(ctx, state_key) {
    Some(prev) => prev
    None =>
      return @runtime.ComputationOutput::FullRecomputeFallback(
        "missing persisted average sum/count state",
      )
  }
  let eval_value = self.resolve_evaluator()
  match
    compute_numeric_agg_delta(
      self.handle_id,
      self.binding,
      self.spec.match_exp,
      ctx,
      event,
      host_id,
      eval_value,
    ) {
    NumericIncrementalDelta::Fallback(reason) =>
      @runtime.ComputationOutput::FullRecomputeFallback(reason)
    NumericIncrementalDelta::Delta(sum_delta~, count_delta~) => {
      if sum_delta == 0.0 && count_delta == 0L {
        self.trace.record_skip()
        return @runtime.ComputationOutput::Skip
      }
      let new_count = old_count + count_delta
      if new_count < 0L {
        return @runtime.ComputationOutput::FullRecomputeFallback(
          "negative count detected in incremental average",
        )
      }
      let new_sum = if new_count == 0L {
        0.0
      } else {
        sanitize_double(old_sum + sum_delta)
      }
      write_sum_count_state(ctx, state_key, new_sum, new_count)
      self.trace.record_incremental()
      let avg = if new_count > 0L {
        sanitize_double(new_sum / new_count.to_double())
      } else {
        0.0
      }
      @runtime.ComputationOutput::Value(
        encode_numeric_output(avg, self.output_is_int),
      )
    }
    NumericIncrementalDelta::ExactSingle(sum~, count~) => {
      let clean_sum = if count <= 0L { 0.0 } else { sanitize_double(sum) }
      if clean_sum == old_sum && count == old_count {
        self.trace.record_skip()
        return @runtime.ComputationOutput::Skip
      }
      write_sum_count_state(ctx, state_key, clean_sum, count)
      self.trace.record_incremental()
      let avg = if count > 0L {
        sanitize_double(clean_sum / count.to_double())
      } else {
        0.0
      }
      @runtime.ComputationOutput::Value(
        encode_numeric_output(avg, self.output_is_int),
      )
    }
  }
}

///|
pub impl @runtime.ComputationHandle for AverageHandle with fn apply_event(
  self,
  _ctx,
  _event,
  _host_id,
  _current_value,
) {
  self.trace.record_skip()
  @runtime.ComputationOutput::Skip
}
