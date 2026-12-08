///|
/// Data-based `Summation` computation handle supporting `Global` and `Property`
/// (entity & relation hosts, `InlineFkChild`, `InlineFkHost`, `JoinTableLink`,
/// `Filtered*`/`Merged*` views, custom callbacks, and multi-level agg-over-agg),
/// with strict O(1) incremental updates and zero hidden table scans.
pub struct SummationHandle {
  priv handle_id : String
  priv target_scope : @runtime.ComputationTarget
  priv spec : @core.SummationSpec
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
fn SummationHandle::from_table_map(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.SummationSpec,
  table_map : @storage.EntityToTableMap?,
  trace : ExecutionTrace,
  callbacks : ComputationCallbacks?,
) -> SummationHandle {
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
pub fn SummationHandle::new(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.SummationSpec,
  schema~ : @core.Schema? = None,
  trace~ : ExecutionTrace? = None,
  callbacks~ : ComputationCallbacks? = None,
) -> SummationHandle {
  let table_map = match schema {
    Some(s) => Some(@storage.EntityToTableMap::from_schema(s))
    None => None
  }
  let t = match trace {
    Some(existing) => existing
    None => ExecutionTrace::new()
  }
  SummationHandle::from_table_map(id, target, spec, table_map, t, callbacks)
}

///|
fn SummationHandle::resolve_evaluator(
  self : SummationHandle,
) -> ((@storage.Record) -> Double) raise @runtime.RuntimeError {
  match self.spec.callback_name {
    Some(cb_name) =>
      match self.callbacks {
        Some(cbs) =>
          match cbs.get_summation_callback(cb_name) {
            Some(f) => fn(rec) { sanitize_double(f(rec)) }
            None =>
              raise @runtime.RuntimeError::ComputationFailed(
                computation=self.handle_id,
                message="unregistered Summation callback: " + cb_name,
              )
          }
        None =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=self.handle_id,
            message="unregistered Summation callback: " + cb_name,
          )
      }
    None => {
      let vf = self.spec.value_field
      fn(rec) { extract_numeric_field(rec, vf) }
    }
  }
}

///|
pub impl @runtime.ComputationHandle for SummationHandle with fn id(self) {
  self.handle_id
}

///|
pub impl @runtime.ComputationHandle for SummationHandle with fn target(self) {
  self.target_scope
}

///|
pub impl @runtime.ComputationHandle for SummationHandle with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
pub impl @runtime.ComputationHandle for SummationHandle with fn data_dep_sources(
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
pub impl @runtime.ComputationHandle for SummationHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
pub impl @runtime.ComputationHandle for SummationHandle with fn plan_incremental(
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
pub impl @runtime.ComputationHandle for SummationHandle with fn resolve_target_ids(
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
pub impl @runtime.ComputationHandle for SummationHandle with fn compute_full(
  self,
  ctx,
  host_id,
) {
  self.trace.record_full_recompute()
  let eval_value = self.resolve_evaluator()
  let (sum, _count) = compute_numeric_agg_full(
    self.handle_id,
    self.spec.record_name,
    self.binding,
    self.spec.match_exp,
    ctx,
    host_id,
    eval_value,
  )
  @runtime.ComputationOutput::Value(
    encode_numeric_output(sum, self.output_is_int),
  )
}

///|
pub impl @runtime.ComputationHandle for SummationHandle with fn compute_incremental(
  self,
  ctx,
  event,
  host_id,
  last_value,
) {
  let base = match (self.target_scope, last_value) {
    (_, Some(@driver.SqlValue::Float(v))) => sanitize_double(v)
    (_, Some(@driver.SqlValue::Int(i))) => sanitize_double(i.to_double())
    (@runtime.ComputationTarget::Property(..), None) => {
      self.trace.record_skip()
      return @runtime.ComputationOutput::Skip
    }
    _ =>
      return @runtime.ComputationOutput::FullRecomputeFallback(
        "missing persisted numeric baseline for incremental summation",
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
    NumericIncrementalDelta::Delta(sum_delta~, ..) =>
      if sum_delta == 0.0 {
        self.trace.record_skip()
        @runtime.ComputationOutput::Skip
      } else {
        self.trace.record_incremental()
        @runtime.ComputationOutput::Value(
          encode_numeric_output(base + sum_delta, self.output_is_int),
        )
      }
    NumericIncrementalDelta::ExactSingle(sum~, ..) => {
      let clean = sanitize_double(sum)
      if clean == base {
        self.trace.record_skip()
        @runtime.ComputationOutput::Skip
      } else {
        self.trace.record_incremental()
        @runtime.ComputationOutput::Value(
          encode_numeric_output(clean, self.output_is_int),
        )
      }
    }
  }
}

///|
pub impl @runtime.ComputationHandle for SummationHandle with fn apply_event(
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
/// Data-based `WeightedSummation` computation handle supporting `Global` and `Property`
/// (including join-table weight × target-entity value, `InlineFkChild`, `InlineFkHost`,
/// custom callbacks, and `NULL`/non-finite normalization to `0.0`), with strict O(1)
/// incremental updates and zero hidden table scans.
pub struct WeightedSummationHandle {
  priv handle_id : String
  priv target_scope : @runtime.ComputationTarget
  priv spec : @core.WeightedSummationSpec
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
fn WeightedSummationHandle::from_table_map(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.WeightedSummationSpec,
  table_map : @storage.EntityToTableMap?,
  trace : ExecutionTrace,
  callbacks : ComputationCallbacks?,
) -> WeightedSummationHandle {
  let value_fields : Array[String] = []
  if spec.weight_field.length() > 0 {
    value_fields.push(spec.weight_field)
  }
  if spec.value_field.length() > 0 {
    value_fields.push(spec.value_field)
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
pub fn WeightedSummationHandle::new(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.WeightedSummationSpec,
  schema~ : @core.Schema? = None,
  trace~ : ExecutionTrace? = None,
  callbacks~ : ComputationCallbacks? = None,
) -> WeightedSummationHandle {
  let table_map = match schema {
    Some(s) => Some(@storage.EntityToTableMap::from_schema(s))
    None => None
  }
  let t = match trace {
    Some(existing) => existing
    None => ExecutionTrace::new()
  }
  WeightedSummationHandle::from_table_map(
    id, target, spec, table_map, t, callbacks,
  )
}

///|
fn WeightedSummationHandle::resolve_evaluator(
  self : WeightedSummationHandle,
) -> ((@storage.Record) -> Double) raise @runtime.RuntimeError {
  match self.spec.callback_name {
    Some(cb_name) =>
      match self.callbacks {
        Some(cbs) =>
          match cbs.get_weighted_summation_callback(cb_name) {
            Some(f) =>
              fn(rec) {
                let (w, v) = f(rec)
                if w.is_nan() || w.is_inf() || v.is_nan() || v.is_inf() {
                  0.0
                } else {
                  sanitize_double(w * v)
                }
              }
            None =>
              raise @runtime.RuntimeError::ComputationFailed(
                computation=self.handle_id,
                message="unregistered WeightedSummation callback: " + cb_name,
              )
          }
        None =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=self.handle_id,
            message="unregistered WeightedSummation callback: " + cb_name,
          )
      }
    None => {
      let wf = self.spec.weight_field
      let vf = self.spec.value_field
      fn(rec) {
        let w = extract_numeric_field(rec, wf)
        let v = extract_numeric_field(rec, vf)
        sanitize_double(w * v)
      }
    }
  }
}

///|
pub impl @runtime.ComputationHandle for WeightedSummationHandle with fn id(self) {
  self.handle_id
}

///|
pub impl @runtime.ComputationHandle for WeightedSummationHandle with fn target(
  self,
) {
  self.target_scope
}

///|
pub impl @runtime.ComputationHandle for WeightedSummationHandle with fn kind(
  _self,
) {
  @runtime.ComputationKind::DataBased
}

///|
pub impl @runtime.ComputationHandle for WeightedSummationHandle with fn data_dep_sources(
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
pub impl @runtime.ComputationHandle for WeightedSummationHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
pub impl @runtime.ComputationHandle for WeightedSummationHandle with fn plan_incremental(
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
pub impl @runtime.ComputationHandle for WeightedSummationHandle with fn resolve_target_ids(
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
pub impl @runtime.ComputationHandle for WeightedSummationHandle with fn compute_full(
  self,
  ctx,
  host_id,
) {
  self.trace.record_full_recompute()
  let eval_value = self.resolve_evaluator()
  let (sum, _count) = compute_numeric_agg_full(
    self.handle_id,
    self.spec.record_name,
    self.binding,
    self.spec.match_exp,
    ctx,
    host_id,
    eval_value,
  )
  @runtime.ComputationOutput::Value(
    encode_numeric_output(sum, self.output_is_int),
  )
}

///|
pub impl @runtime.ComputationHandle for WeightedSummationHandle with fn compute_incremental(
  self,
  ctx,
  event,
  host_id,
  last_value,
) {
  let base = match (self.target_scope, last_value) {
    (_, Some(@driver.SqlValue::Float(v))) => sanitize_double(v)
    (_, Some(@driver.SqlValue::Int(i))) => sanitize_double(i.to_double())
    (@runtime.ComputationTarget::Property(..), None) => {
      self.trace.record_skip()
      return @runtime.ComputationOutput::Skip
    }
    _ =>
      return @runtime.ComputationOutput::FullRecomputeFallback(
        "missing persisted numeric baseline for incremental weighted summation",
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
    NumericIncrementalDelta::Delta(sum_delta~, ..) =>
      if sum_delta == 0.0 {
        self.trace.record_skip()
        @runtime.ComputationOutput::Skip
      } else {
        self.trace.record_incremental()
        @runtime.ComputationOutput::Value(
          encode_numeric_output(base + sum_delta, self.output_is_int),
        )
      }
    NumericIncrementalDelta::ExactSingle(sum~, ..) => {
      let clean = sanitize_double(sum)
      if clean == base {
        self.trace.record_skip()
        @runtime.ComputationOutput::Skip
      } else {
        self.trace.record_incremental()
        @runtime.ComputationOutput::Value(
          encode_numeric_output(clean, self.output_is_int),
        )
      }
    }
  }
}

///|
pub impl @runtime.ComputationHandle for WeightedSummationHandle with fn apply_event(
  self,
  _ctx,
  _event,
  _host_id,
  _current_value,
) {
  self.trace.record_skip()
  @runtime.ComputationOutput::Skip
}
