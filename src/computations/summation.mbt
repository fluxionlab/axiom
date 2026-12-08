///|
fn sum_state_key(handle_id : String, host_id : String?) -> String {
  let host_key = match host_id {
    Some(hid) => hid
    None => "__global__"
  }
  "__axiom_sum__:" + handle_id + ":" + host_key
}

///|
/// Shared full-recompute execution for `Summation` and `WeightedSummation`.
/// When mounted on an `Int` target column (`output_is_int == true`), persists the exact
/// un-truncated `(sum, count)` in `_RealDictionary_` inside `ctx.tx` (`D-01`) so subsequent
/// incremental updates accumulate exact `Double` totals without cumulative truncation drift.
async fn execute_sum_full(
  handle_id : String,
  record_name : String,
  binding : AggRelationBinding,
  match_exp : @core.BoolExp?,
  filter_is_local : Bool,
  output_is_int : Bool,
  trace : ExecutionTrace,
  ctx : @runtime.ComputationContext,
  host_id : String?,
  eval_value : (@storage.Record) -> Double,
) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
  trace.record_full_recompute()
  let (sum, count) = compute_agg_full(
    handle_id,
    record_name,
    binding,
    match_exp,
    filter_is_local,
    true,
    ctx,
    host_id,
    fn(_rec) { true },
    eval_value,
  )
  let clean_sum = if count <= 0L { 0.0 } else { sanitize_double(sum) }
  if output_is_int {
    write_sum_count_state(
      ctx,
      sum_state_key(handle_id, host_id),
      clean_sum,
      count,
    )
  }
  @runtime.ComputationOutput::Value(
    encode_numeric_output(clean_sum, output_is_int),
  )
}

///|
/// Shared O(1) incremental execution for `Summation` and `WeightedSummation`.
/// On `Int` target columns, reads and updates the transactional exact `(sum, count)`
/// state in `_RealDictionary_` before converting to `Int64`, guaranteeing 100% parity
/// with `compute_full` under fractional values, deletions, and transaction rollbacks.
async fn execute_sum_incremental(
  handle_id : String,
  target_scope : @runtime.ComputationTarget,
  binding : AggRelationBinding,
  match_exp : @core.BoolExp?,
  output_is_int : Bool,
  trace : ExecutionTrace,
  ctx : @runtime.ComputationContext,
  event : @storage.RecordMutationEvent,
  host_id : String?,
  last_value : @driver.SqlValue?,
  eval_value : (@storage.Record) -> Double,
) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
  if output_is_int {
    match (target_scope, last_value) {
      (@runtime.ComputationTarget::Property(..), None) => {
        trace.record_skip()
        return @runtime.ComputationOutput::Skip
      }
      _ => ()
    }
    let state_key = sum_state_key(handle_id, host_id)
    let (old_sum, old_count) = match read_sum_count_state(ctx, state_key) {
      Some(prev) => prev
      None =>
        return @runtime.ComputationOutput::FullRecomputeFallback(
          "missing persisted exact sum state for Int target column",
        )
    }
    match
      compute_agg_delta(
        handle_id,
        binding,
        match_exp,
        true,
        ctx,
        event,
        host_id,
        fn(_rec) { true },
        eval_value,
      ) {
      NumericIncrementalDelta::Fallback(reason) =>
        @runtime.ComputationOutput::FullRecomputeFallback(reason)
      NumericIncrementalDelta::Delta(sum_delta~, count_delta~) => {
        if sum_delta == 0.0 && count_delta == 0L {
          trace.record_skip()
          return @runtime.ComputationOutput::Skip
        }
        let new_count = old_count + count_delta
        if new_count < 0L {
          return @runtime.ComputationOutput::FullRecomputeFallback(
            "negative count detected in incremental Int summation",
          )
        }
        let new_sum = if new_count == 0L {
          0.0
        } else {
          sanitize_double(old_sum + sum_delta)
        }
        write_sum_count_state(ctx, state_key, new_sum, new_count)
        trace.record_incremental()
        @runtime.ComputationOutput::Value(encode_numeric_output(new_sum, true))
      }
      NumericIncrementalDelta::ExactSingle(sum~, count~) => {
        let clean_sum = if count <= 0L { 0.0 } else { sanitize_double(sum) }
        if clean_sum == old_sum && count == old_count {
          trace.record_skip()
          return @runtime.ComputationOutput::Skip
        }
        write_sum_count_state(ctx, state_key, clean_sum, count)
        trace.record_incremental()
        @runtime.ComputationOutput::Value(
          encode_numeric_output(clean_sum, true),
        )
      }
    }
  } else {
    let base = match (target_scope, last_value) {
      (_, Some(@driver.SqlValue::Float(v))) => sanitize_double(v)
      (_, Some(@driver.SqlValue::Int(i))) => sanitize_double(i.to_double())
      (@runtime.ComputationTarget::Property(..), None) => {
        trace.record_skip()
        return @runtime.ComputationOutput::Skip
      }
      _ =>
        return @runtime.ComputationOutput::FullRecomputeFallback(
          "missing persisted numeric baseline for incremental summation",
        )
    }
    match
      compute_agg_delta(
        handle_id,
        binding,
        match_exp,
        true,
        ctx,
        event,
        host_id,
        fn(_rec) { true },
        eval_value,
      ) {
      NumericIncrementalDelta::Fallback(reason) =>
        @runtime.ComputationOutput::FullRecomputeFallback(reason)
      NumericIncrementalDelta::Delta(sum_delta~, ..) =>
        if sum_delta == 0.0 {
          trace.record_skip()
          @runtime.ComputationOutput::Skip
        } else {
          trace.record_incremental()
          @runtime.ComputationOutput::Value(
            encode_numeric_output(base + sum_delta, false),
          )
        }
      NumericIncrementalDelta::ExactSingle(sum~, ..) => {
        let clean = sanitize_double(sum)
        if clean == base {
          trace.record_skip()
          @runtime.ComputationOutput::Skip
        } else {
          trace.record_incremental()
          @runtime.ComputationOutput::Value(encode_numeric_output(clean, false))
        }
      }
    }
  }
}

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
  let (local_filter_keys, filter_is_local, nested_filter_deps) = analyze_agg_filter(
    binding,
    spec.record_name,
    spec.match_exp,
    table_map,
  )
  let local_value_fields = extract_local_keys_from_fields(value_fields, [])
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
  plan_agg_incremental(
    self.spec.record_name,
    self.binding,
    self.local_filter_keys,
    self.local_value_fields,
    self.spec.attribute_query,
    self.spec.callback_name is Some(_),
    self.filter_is_local,
    self.nested_filter_deps,
    true,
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
  let eval_value = self.resolve_evaluator()
  execute_sum_full(
    self.handle_id,
    self.spec.record_name,
    self.binding,
    self.spec.match_exp,
    self.filter_is_local,
    self.output_is_int,
    self.trace,
    ctx,
    host_id,
    eval_value,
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
  let eval_value = self.resolve_evaluator()
  execute_sum_incremental(
    self.handle_id,
    self.target_scope,
    self.binding,
    self.spec.match_exp,
    self.output_is_int,
    self.trace,
    ctx,
    event,
    host_id,
    last_value,
    eval_value,
  )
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
  let (local_filter_keys, filter_is_local, nested_filter_deps) = analyze_agg_filter(
    binding,
    spec.record_name,
    spec.match_exp,
    table_map,
  )
  let local_value_fields = extract_local_keys_from_fields(value_fields, [])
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
  plan_agg_incremental(
    self.spec.record_name,
    self.binding,
    self.local_filter_keys,
    self.local_value_fields,
    self.spec.attribute_query,
    self.spec.callback_name is Some(_),
    self.filter_is_local,
    self.nested_filter_deps,
    true,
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
  let eval_value = self.resolve_evaluator()
  execute_sum_full(
    self.handle_id,
    self.spec.record_name,
    self.binding,
    self.spec.match_exp,
    self.filter_is_local,
    self.output_is_int,
    self.trace,
    ctx,
    host_id,
    eval_value,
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
  let eval_value = self.resolve_evaluator()
  execute_sum_incremental(
    self.handle_id,
    self.target_scope,
    self.binding,
    self.spec.match_exp,
    self.output_is_int,
    self.trace,
    ctx,
    event,
    host_id,
    last_value,
    eval_value,
  )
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
