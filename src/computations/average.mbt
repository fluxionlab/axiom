///|
/// Data-based `Average` computation handle supporting `Global` and `Property` scopes.
/// Persists numerator (`sum`) and denominator (`count`) transactionally in `_RealDictionary_`
/// under `Average` keys so aborted transactions
/// atomically roll back both the derived value and internal state, with `Null`/non-finite
/// values counted as `0.0` in the numerator and included in the denominator.
pub struct AverageHandle {
  priv handle_id : String
  priv target_scope : @runtime.ComputationTarget
  priv spec : @core.AverageSpec
  priv binding : AggRelationBinding
  priv local_filter_keys : Array[String]
  priv local_value_fields : Array[String]
  priv filter_is_local : Bool
  priv nested_filter_deps : Array[NestedDepRule]
  priv output_kind : AggNumericOutputKind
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
  join_key~ : @core.JoinKeySpec? = None,
  schema~ : @core.Schema? = None,
  auto_create_host~ : Bool = false,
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
    join_key~,
    auto_create_host~,
  )
  let (local_filter_keys, filter_is_local, nested_filter_deps) = analyze_agg_filter(
    binding,
    spec.record_name,
    spec.match_exp,
    table_map,
  )
  let local_value_fields = extract_local_keys_from_fields(value_fields, [])
  let output_kind = resolve_target_column_numeric_kind(
    target, table_map, schema,
  )
  {
    handle_id: id,
    target_scope: target,
    spec,
    binding,
    local_filter_keys,
    local_value_fields,
    filter_is_local,
    nested_filter_deps,
    output_kind,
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
  AverageHandle::from_table_map(
    id,
    target,
    spec,
    table_map,
    t,
    callbacks,
    schema~,
  )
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
fn AverageHandle::resolve_decimal_evaluator(
  self : AverageHandle,
) -> ((@storage.Record) -> @core.DecimalValue) raise @runtime.RuntimeError {
  match self.spec.callback_name {
    Some(cb_name) =>
      match self.callbacks {
        Some(cbs) =>
          match cbs.get_average_callback(cb_name) {
            Some(f) =>
              fn(rec) {
                let d = sanitize_double(f(rec))
                @core.DecimalValue::from_string(d.to_string()) catch {
                  _ => decimal_zero()
                }
              }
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
      fn(rec) { extract_decimal_field(rec, vf) }
    }
  }
}

///|
fn compute_decimal_average_output(
  handle_id : String,
  sum : @core.DecimalValue,
  count : Int64,
  precision : Int32,
  scale : Int32,
) -> @driver.SqlValue raise @runtime.RuntimeError {
  if count <= 0L {
    return encode_decimal_output(
      handle_id,
      decimal_zero(scale~),
      precision,
      scale,
    )
  }
  let denom = @core.DecimalValue::from_int64(count) catch {
    err =>
      raise @runtime.RuntimeError::ComputationFailed(
        computation=handle_id,
        message="failed to encode average denominator: " +
          decimal_error_message(err),
      )
  }
  let avg = sum.div_trunc(denom, scale) catch {
    err =>
      raise @runtime.RuntimeError::ComputationFailed(
        computation=handle_id,
        message="failed to compute decimal average: " +
          decimal_error_message(err),
      )
  }
  encode_decimal_output(handle_id, avg, precision, scale)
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
pub impl @runtime.ComputationHandle for AverageHandle with fn watched_fields_for_source(
  self,
  source_record,
) {
  collect_agg_watched_fields_for_source(
    self.binding,
    self.local_filter_keys,
    self.local_value_fields,
    self.spec.attribute_query,
    self.spec.callback_name is Some(_),
    source_record,
  )
}

///|
pub impl @runtime.ComputationHandle for AverageHandle with fn interactions_heard(
  self,
  event_entity,
) {
  @runtime.declared_interactions_heard(
    self.target_scope,
    Average(self.spec),
    None,
    event_entity,
  )
}

///|
pub impl @runtime.ComputationHandle for AverageHandle with fn plan_incremental(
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
  let state_slot = @storage.InternalStateSlot::Average(host_id~)
  match lock_entity_host_for_update_if_pg(ctx, self.target_scope, host_id) {
    HostLockOutcome::Missing => {
      self.trace.record_skip()
      return @runtime.ComputationOutput::Skip
    }
    HostLockOutcome::Locked(_) => ()
    HostLockOutcome::NotApplicable =>
      lock_internal_state_for_update_if_pg(ctx, state_slot)
  }
  self.trace.record_full_recompute()
  match self.output_kind {
    AggNumericOutputKind::Decimal(precision~, scale~) => {
      let eval_decimal = self.resolve_decimal_evaluator()
      let (dsum, count) = compute_agg_decimal_full(
        self.handle_id,
        self.spec.record_name,
        self.binding,
        self.spec.match_exp,
        self.filter_is_local,
        true,
        ctx,
        host_id,
        fn(_rec) { true },
        eval_decimal,
      )
      let clean_sum = if count <= 0L { decimal_zero(scale~) } else { dsum }
      write_decimal_sum_count_state(ctx, state_slot, clean_sum, count)
      @runtime.ComputationOutput::Value(
        compute_decimal_average_output(
          self.handle_id,
          clean_sum,
          count,
          precision,
          scale,
        ),
      )
    }
    AggNumericOutputKind::Int | AggNumericOutputKind::Float => {
      let output_is_int = self.output_kind == AggNumericOutputKind::Int
      let eval_value = self.resolve_evaluator()
      let (sum, count) = compute_agg_full(
        self.handle_id,
        self.spec.record_name,
        self.binding,
        self.spec.match_exp,
        self.filter_is_local,
        true,
        ctx,
        host_id,
        fn(_rec) { true },
        eval_value,
      )
      let clean_sum = if count <= 0L { 0.0 } else { sanitize_double(sum) }
      write_sum_count_state(ctx, state_slot, clean_sum, count)
      let avg = if count > 0L {
        sanitize_double(clean_sum / count.to_double())
      } else {
        0.0
      }
      @runtime.ComputationOutput::Value(
        encode_numeric_output(avg, output_is_int),
      )
    }
  }
}

///|
pub impl @runtime.ComputationHandle for AverageHandle with fn compute_incremental(
  self,
  ctx,
  event,
  host_id,
  last_value,
) {
  let state_slot = @storage.InternalStateSlot::Average(host_id~)
  let mut locked_host_rec : @storage.Record? = None
  match lock_entity_host_for_update_if_pg(ctx, self.target_scope, host_id) {
    HostLockOutcome::Missing => {
      self.trace.record_skip()
      return @runtime.ComputationOutput::Skip
    }
    HostLockOutcome::Locked(rec) => locked_host_rec = Some(rec)
    HostLockOutcome::NotApplicable => {
      lock_internal_state_for_update_if_pg(ctx, state_slot)
      match (self.target_scope, last_value) {
        (@runtime.ComputationTarget::Property(entity~, ..), _) if ctx.dialect() ==
          @driver.Dialect::Postgres &&
          ctx
          .table_map(@kernel.Cap::mint())
          .is_relation_or_relation_view(entity) =>
          match host_id {
            Some(rid) =>
              match ctx.find_relation_by_id(entity, rid) {
                Some(rel_rec) => locked_host_rec = Some(rel_rec)
                None => {
                  self.trace.record_skip()
                  return @runtime.ComputationOutput::Skip
                }
              }
            None => {
              self.trace.record_skip()
              return @runtime.ComputationOutput::Skip
            }
          }
        (@runtime.ComputationTarget::Property(..), None) => {
          // Host record disappeared (e.g. deleted in this transaction or outside host view).
          self.trace.record_skip()
          return @runtime.ComputationOutput::Skip
        }
        _ => ()
      }
    }
  }
  match self.output_kind {
    AggNumericOutputKind::Decimal(precision~, scale~) => {
      let (old_sum, old_count) = match
        read_decimal_sum_count_state(ctx, state_slot) {
        Some(prev) => prev
        None =>
          return @runtime.ComputationOutput::FullRecomputeFallback(
            "missing persisted decimal average sum/count state",
          )
      }
      let eval_decimal = self.resolve_decimal_evaluator()
      match
        compute_agg_decimal_delta(
          self.binding,
          self.spec.match_exp,
          true,
          ctx,
          event,
          host_id,
          fn(_rec) { true },
          eval_decimal,
          locked_host_rec~,
        ) {
        DecimalIncrementalDelta::Fallback(reason) =>
          @runtime.ComputationOutput::FullRecomputeFallback(reason)
        DecimalIncrementalDelta::Delta(sum_delta~, count_delta~) => {
          if sum_delta.is_zero() && count_delta == 0L {
            self.trace.record_skip()
            return @runtime.ComputationOutput::Skip
          }
          let new_count = old_count + count_delta
          if new_count < 0L {
            return @runtime.ComputationOutput::FullRecomputeFallback(
              "negative count detected in incremental decimal average",
            )
          }
          let new_sum = if new_count == 0L {
            decimal_zero(scale~)
          } else {
            old_sum.add(sum_delta)
          }
          write_decimal_sum_count_state(ctx, state_slot, new_sum, new_count)
          self.trace.record_incremental()
          @runtime.ComputationOutput::Value(
            compute_decimal_average_output(
              self.handle_id,
              new_sum,
              new_count,
              precision,
              scale,
            ),
          )
        }
        DecimalIncrementalDelta::ExactSingle(sum~, count~) => {
          let clean_sum = if count <= 0L { decimal_zero(scale~) } else { sum }
          if clean_sum.numeric_eq(old_sum) && count == old_count {
            self.trace.record_skip()
            return @runtime.ComputationOutput::Skip
          }
          write_decimal_sum_count_state(ctx, state_slot, clean_sum, count)
          self.trace.record_incremental()
          @runtime.ComputationOutput::Value(
            compute_decimal_average_output(
              self.handle_id,
              clean_sum,
              count,
              precision,
              scale,
            ),
          )
        }
      }
    }
    AggNumericOutputKind::Int | AggNumericOutputKind::Float => {
      let output_is_int = self.output_kind == AggNumericOutputKind::Int
      let (old_sum, old_count) = match read_sum_count_state(ctx, state_slot) {
        Some(prev) => prev
        None =>
          return @runtime.ComputationOutput::FullRecomputeFallback(
            "missing persisted average sum/count state",
          )
      }
      let eval_value = self.resolve_evaluator()
      match
        compute_agg_delta(
          self.binding,
          self.spec.match_exp,
          true,
          ctx,
          event,
          host_id,
          fn(_rec) { true },
          eval_value,
          locked_host_rec~,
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
          write_sum_count_state(ctx, state_slot, new_sum, new_count)
          self.trace.record_incremental()
          let avg = if new_count > 0L {
            sanitize_double(new_sum / new_count.to_double())
          } else {
            0.0
          }
          @runtime.ComputationOutput::Value(
            encode_numeric_output(avg, output_is_int),
          )
        }
        NumericIncrementalDelta::ExactSingle(sum~, count~) => {
          let clean_sum = if count <= 0L { 0.0 } else { sanitize_double(sum) }
          if clean_sum == old_sum && count == old_count {
            self.trace.record_skip()
            return @runtime.ComputationOutput::Skip
          }
          write_sum_count_state(ctx, state_slot, clean_sum, count)
          self.trace.record_incremental()
          let avg = if count > 0L {
            sanitize_double(clean_sum / count.to_double())
          } else {
            0.0
          }
          @runtime.ComputationOutput::Value(
            encode_numeric_output(avg, output_is_int),
          )
        }
      }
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
