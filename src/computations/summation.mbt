///|
fn sum_uses_direct_sql_delta(
  target_scope : @runtime.ComputationTarget,
  binding : AggRelationBinding,
  output_kind : AggNumericOutputKind,
  source_is_exact_int : Bool,
  source_decimal_fits_target_scale : Bool,
  table_map : @storage.EntityToTableMap?,
) -> Bool {
  if !can_use_sql_delta_pushdown(target_scope, binding, table_map) {
    return false
  }
  match output_kind {
    AggNumericOutputKind::Float => true
    AggNumericOutputKind::Decimal(..) => source_decimal_fits_target_scale
    AggNumericOutputKind::Int => source_is_exact_int
  }
}

///|
/// Shared full-recompute execution for `Summation` and `WeightedSummation`.
/// Supports `Int` (exact or fractional-shadow via `_RealDictionary_`), `Float`,
/// and exact `Decimal(precision, scale)` (never truncating through `Double`).
async fn execute_sum_full(
  handle_id : String,
  target_scope : @runtime.ComputationTarget,
  record_name : String,
  binding : AggRelationBinding,
  match_exp : @core.BoolExp?,
  filter_is_local : Bool,
  output_kind : AggNumericOutputKind,
  source_is_exact_int : Bool,
  source_decimal_fits_target_scale : Bool,
  trace : ExecutionTrace,
  ctx : @runtime.ComputationContext,
  host_id : String?,
  eval_value : (@storage.Record) -> Double,
  eval_decimal : (@storage.Record) -> @core.DecimalValue,
) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
  let uses_decimal_shadow = match output_kind {
    AggNumericOutputKind::Decimal(..) => !source_decimal_fits_target_scale
    _ => false
  }
  let needs_host_lock = binding_uses_join_edge_state(binding) ||
    uses_decimal_shadow ||
    (output_kind == AggNumericOutputKind::Int && !source_is_exact_int)
  if needs_host_lock {
    match lock_entity_host_for_update_if_pg(ctx, target_scope, host_id) {
      HostLockOutcome::Missing => {
        trace.record_skip()
        return @runtime.ComputationOutput::Skip
      }
      _ => ()
    }
  }
  trace.record_full_recompute()
  match output_kind {
    AggNumericOutputKind::Decimal(precision~, scale~) => {
      let (dsum, count) = compute_agg_decimal_full(
        handle_id,
        record_name,
        binding,
        match_exp,
        filter_is_local,
        true,
        ctx,
        host_id,
        fn(_rec) { true },
        eval_decimal,
      )
      let clean = if count <= 0L { decimal_zero(scale~) } else { dsum }
      if uses_decimal_shadow {
        write_decimal_sum_count_state(
          ctx,
          @storage.InternalStateSlot::Sum(host_id~),
          clean,
          count,
        )
      }
      @runtime.ComputationOutput::Value(
        encode_decimal_output(handle_id, clean, precision, scale),
      )
    }
    AggNumericOutputKind::Int => {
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
      if !source_is_exact_int {
        write_sum_count_state(
          ctx,
          @storage.InternalStateSlot::Sum(host_id~),
          clean_sum,
          count,
        )
      }
      @runtime.ComputationOutput::Value(encode_numeric_output(clean_sum, true))
    }
    AggNumericOutputKind::Float => {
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
      @runtime.ComputationOutput::Value(encode_numeric_output(clean_sum, false))
    }
  }
}

///|
/// Shared O(1) incremental execution for `Summation` and `WeightedSummation`.
/// Uses parameterized SQL `atomic_delta_in_tx` pushdown for entity hosts (`Int`,
/// `Float`, and exact `Decimal`), and PostgreSQL `FOR UPDATE` host row locks for
/// composite `_RealDictionary_` shadow state (`Int`-shadow or fine-scale `Decimal`).
async fn execute_sum_incremental(
  handle_id : String,
  target_scope : @runtime.ComputationTarget,
  binding : AggRelationBinding,
  match_exp : @core.BoolExp?,
  output_kind : AggNumericOutputKind,
  source_is_exact_int : Bool,
  source_decimal_fits_target_scale : Bool,
  use_sql_delta_pushdown : Bool,
  trace : ExecutionTrace,
  ctx : @runtime.ComputationContext,
  event : @storage.RecordMutationEvent,
  host_id : String?,
  last_value : @driver.SqlValue?,
  eval_value : (@storage.Record) -> Double,
  eval_decimal : (@storage.Record) -> @core.DecimalValue,
) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
  match output_kind {
    AggNumericOutputKind::Decimal(precision~, scale~) => {
      if !source_decimal_fits_target_scale {
        // Exact fine-scale Decimal shadow path (zero truncation drift across updates/deletes)
        let mut locked_host_rec : @storage.Record? = None
        match lock_entity_host_for_update_if_pg(ctx, target_scope, host_id) {
          HostLockOutcome::Missing => {
            trace.record_skip()
            return @runtime.ComputationOutput::Skip
          }
          HostLockOutcome::Locked(rec) => locked_host_rec = Some(rec)
          HostLockOutcome::NotApplicable =>
            match (target_scope, last_value) {
              (@runtime.ComputationTarget::Property(..), None) => {
                trace.record_skip()
                return @runtime.ComputationOutput::Skip
              }
              _ => ()
            }
        }
        let state_slot = @storage.InternalStateSlot::Sum(host_id~)
        let (old_sum, old_count) = match
          read_decimal_sum_count_state(ctx, state_slot) {
          Some(prev) => prev
          None =>
            return @runtime.ComputationOutput::FullRecomputeFallback(
              "missing persisted fine-scale decimal sum state",
            )
        }
        match
          compute_agg_decimal_delta(
            binding,
            match_exp,
            true,
            ctx,
            event,
            host_id,
            fn(_rec) { true },
            eval_decimal,
            locked_host_rec~,
          ) {
          DecimalIncrementalDelta::Fallback(reason) =>
            return @runtime.ComputationOutput::FullRecomputeFallback(reason)
          DecimalIncrementalDelta::Delta(sum_delta~, count_delta~) => {
            if sum_delta.is_zero() && count_delta == 0L {
              trace.record_skip()
              return @runtime.ComputationOutput::Skip
            }
            let new_count = old_count + count_delta
            if new_count < 0L {
              return @runtime.ComputationOutput::FullRecomputeFallback(
                "negative count detected in incremental decimal summation",
              )
            }
            let new_sum = if new_count == 0L {
              decimal_zero(scale~)
            } else {
              old_sum.add(sum_delta)
            }
            write_decimal_sum_count_state(ctx, state_slot, new_sum, new_count)
            trace.record_incremental()
            return @runtime.ComputationOutput::Value(
              encode_decimal_output(handle_id, new_sum, precision, scale),
            )
          }
          DecimalIncrementalDelta::ExactSingle(sum~, count~) => {
            let clean = if count <= 0L { decimal_zero(scale~) } else { sum }
            if clean.numeric_eq(old_sum) && count == old_count {
              trace.record_skip()
              return @runtime.ComputationOutput::Skip
            }
            write_decimal_sum_count_state(ctx, state_slot, clean, count)
            trace.record_incremental()
            return @runtime.ComputationOutput::Value(
              encode_decimal_output(handle_id, clean, precision, scale),
            )
          }
        }
      }
      if use_sql_delta_pushdown {
        match (target_scope, host_id) {
          (@runtime.ComputationTarget::Property(entity~, property~), Some(rid)) => {
            let mut locked_host_rec : @storage.Record? = None
            if binding_uses_join_edge_state(binding) {
              match
                lock_entity_host_for_update_if_pg(ctx, target_scope, host_id) {
                HostLockOutcome::Missing => {
                  trace.record_skip()
                  return @runtime.ComputationOutput::Skip
                }
                HostLockOutcome::Locked(rec) => locked_host_rec = Some(rec)
                HostLockOutcome::NotApplicable => ()
              }
            }
            match
              compute_agg_decimal_delta(
                binding,
                match_exp,
                true,
                ctx,
                event,
                host_id,
                fn(_rec) { true },
                eval_decimal,
                locked_host_rec~,
              ) {
              DecimalIncrementalDelta::Fallback(reason) =>
                return @runtime.ComputationOutput::FullRecomputeFallback(reason)
              DecimalIncrementalDelta::Delta(sum_delta~, ..) => {
                if sum_delta.is_zero() {
                  trace.record_skip()
                  return @runtime.ComputationOutput::Skip
                }
                let rescaled_delta = sum_delta.rescale(scale) catch {
                  err =>
                    raise @runtime.RuntimeError::ComputationFailed(
                      computation=handle_id,
                      message="failed to rescale decimal delta: " +
                        decimal_error_message(err),
                    )
                }
                let out = apply_sql_atomic_delta_in_tx(
                  ctx,
                  entity,
                  property,
                  rid,
                  @driver.SqlValue::Decimal(rescaled_delta),
                )
                match out {
                  @runtime.ComputationOutput::Skip => trace.record_skip()
                  _ => trace.record_incremental()
                }
                return out
              }
              DecimalIncrementalDelta::ExactSingle(sum~, count~) => {
                let clean = if count <= 0L { decimal_zero(scale~) } else { sum }
                trace.record_incremental()
                return @runtime.ComputationOutput::Value(
                  encode_decimal_output(handle_id, clean, precision, scale),
                )
              }
            }
          }
          _ => ()
        }
      }
      let base = match (target_scope, last_value) {
        (_, Some(@driver.SqlValue::Decimal(d))) => d
        (_, Some(@driver.SqlValue::Int(i))) =>
          @core.DecimalValue::from_int64(i, scale~) catch {
            _ => decimal_zero(scale~)
          }
        (@runtime.ComputationTarget::Property(..), None) => {
          trace.record_skip()
          return @runtime.ComputationOutput::Skip
        }
        _ =>
          return @runtime.ComputationOutput::FullRecomputeFallback(
            "missing persisted decimal baseline for incremental summation",
          )
      }
      match
        compute_agg_decimal_delta(
          binding,
          match_exp,
          true,
          ctx,
          event,
          host_id,
          fn(_rec) { true },
          eval_decimal,
        ) {
        DecimalIncrementalDelta::Fallback(reason) =>
          @runtime.ComputationOutput::FullRecomputeFallback(reason)
        DecimalIncrementalDelta::Delta(sum_delta~, ..) =>
          if sum_delta.is_zero() {
            trace.record_skip()
            @runtime.ComputationOutput::Skip
          } else {
            trace.record_incremental()
            @runtime.ComputationOutput::Value(
              encode_decimal_output(
                handle_id,
                base.add(sum_delta),
                precision,
                scale,
              ),
            )
          }
        DecimalIncrementalDelta::ExactSingle(sum~, count~) => {
          let clean = if count <= 0L { decimal_zero(scale~) } else { sum }
          let encoded = encode_decimal_output(
            handle_id, clean, precision, scale,
          )
          match encoded {
            @driver.SqlValue::Decimal(ed) if ed.numeric_eq(base) => {
              trace.record_skip()
              @runtime.ComputationOutput::Skip
            }
            _ => {
              trace.record_incremental()
              @runtime.ComputationOutput::Value(encoded)
            }
          }
        }
      }
    }
    AggNumericOutputKind::Int => {
      if use_sql_delta_pushdown && source_is_exact_int {
        match (target_scope, host_id) {
          (@runtime.ComputationTarget::Property(entity~, property~), Some(rid)) => {
            let mut locked_host_rec : @storage.Record? = None
            if binding_uses_join_edge_state(binding) {
              match
                lock_entity_host_for_update_if_pg(ctx, target_scope, host_id) {
                HostLockOutcome::Missing => {
                  trace.record_skip()
                  return @runtime.ComputationOutput::Skip
                }
                HostLockOutcome::Locked(rec) => locked_host_rec = Some(rec)
                HostLockOutcome::NotApplicable => ()
              }
            }
            match
              compute_agg_delta(
                binding,
                match_exp,
                true,
                ctx,
                event,
                host_id,
                fn(_rec) { true },
                eval_value,
                locked_host_rec~,
              ) {
              NumericIncrementalDelta::Fallback(reason) =>
                return @runtime.ComputationOutput::FullRecomputeFallback(reason)
              NumericIncrementalDelta::Delta(sum_delta~, ..) => {
                let delta_i64 = sanitize_double(sum_delta).to_int64()
                if delta_i64 == 0L {
                  trace.record_skip()
                  return @runtime.ComputationOutput::Skip
                }
                let out = apply_sql_atomic_delta_in_tx(
                  ctx,
                  entity,
                  property,
                  rid,
                  @driver.SqlValue::Int(delta_i64),
                )
                match out {
                  @runtime.ComputationOutput::Skip => trace.record_skip()
                  _ => trace.record_incremental()
                }
                return out
              }
              NumericIncrementalDelta::ExactSingle(sum~, ..) => {
                trace.record_incremental()
                return @runtime.ComputationOutput::Value(
                  encode_numeric_output(sum, true),
                )
              }
            }
          }
          _ => ()
        }
      }
      // Int-shadow path: lock host row FOR UPDATE on PostgreSQL before reading/writing _RealDictionary_.
      let mut locked_host_rec : @storage.Record? = None
      match lock_entity_host_for_update_if_pg(ctx, target_scope, host_id) {
        HostLockOutcome::Missing => {
          trace.record_skip()
          return @runtime.ComputationOutput::Skip
        }
        HostLockOutcome::Locked(rec) => locked_host_rec = Some(rec)
        HostLockOutcome::NotApplicable =>
          match (target_scope, last_value) {
            (@runtime.ComputationTarget::Property(..), None) => {
              trace.record_skip()
              return @runtime.ComputationOutput::Skip
            }
            _ => ()
          }
      }
      let state_slot = @storage.InternalStateSlot::Sum(host_id~)
      let (old_sum, old_count) = match read_sum_count_state(ctx, state_slot) {
        Some(prev) => prev
        None =>
          return @runtime.ComputationOutput::FullRecomputeFallback(
            "missing persisted exact sum state for Int target column",
          )
      }
      match
        compute_agg_delta(
          binding,
          match_exp,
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
          write_sum_count_state(ctx, state_slot, new_sum, new_count)
          trace.record_incremental()
          @runtime.ComputationOutput::Value(
            encode_numeric_output(new_sum, true),
          )
        }
        NumericIncrementalDelta::ExactSingle(sum~, count~) => {
          let clean_sum = if count <= 0L { 0.0 } else { sanitize_double(sum) }
          if clean_sum == old_sum && count == old_count {
            trace.record_skip()
            return @runtime.ComputationOutput::Skip
          }
          write_sum_count_state(ctx, state_slot, clean_sum, count)
          trace.record_incremental()
          @runtime.ComputationOutput::Value(
            encode_numeric_output(clean_sum, true),
          )
        }
      }
    }
    AggNumericOutputKind::Float => {
      if use_sql_delta_pushdown {
        match (target_scope, host_id) {
          (@runtime.ComputationTarget::Property(entity~, property~), Some(rid)) => {
            let mut locked_host_rec : @storage.Record? = None
            if binding_uses_join_edge_state(binding) {
              match
                lock_entity_host_for_update_if_pg(ctx, target_scope, host_id) {
                HostLockOutcome::Missing => {
                  trace.record_skip()
                  return @runtime.ComputationOutput::Skip
                }
                HostLockOutcome::Locked(rec) => locked_host_rec = Some(rec)
                HostLockOutcome::NotApplicable => ()
              }
            }
            match
              compute_agg_delta(
                binding,
                match_exp,
                true,
                ctx,
                event,
                host_id,
                fn(_rec) { true },
                eval_value,
                locked_host_rec~,
              ) {
              NumericIncrementalDelta::Fallback(reason) =>
                return @runtime.ComputationOutput::FullRecomputeFallback(reason)
              NumericIncrementalDelta::Delta(sum_delta~, ..) => {
                let clean_delta = sanitize_double(sum_delta)
                if clean_delta == 0.0 {
                  trace.record_skip()
                  return @runtime.ComputationOutput::Skip
                }
                let out = apply_sql_atomic_delta_in_tx(
                  ctx,
                  entity,
                  property,
                  rid,
                  @driver.SqlValue::Float(clean_delta),
                )
                match out {
                  @runtime.ComputationOutput::Skip => trace.record_skip()
                  _ => trace.record_incremental()
                }
                return out
              }
              NumericIncrementalDelta::ExactSingle(sum~, ..) => {
                trace.record_incremental()
                return @runtime.ComputationOutput::Value(
                  encode_numeric_output(sum, false),
                )
              }
            }
          }
          _ => ()
        }
      }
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
            @runtime.ComputationOutput::Value(
              encode_numeric_output(clean, false),
            )
          }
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
  priv output_kind : AggNumericOutputKind
  priv source_is_exact_int : Bool
  priv source_decimal_fits_target_scale : Bool
  priv use_sql_delta_pushdown : Bool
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
  join_key~ : @core.JoinKeySpec? = None,
  schema~ : @core.Schema? = None,
  auto_create_host~ : Bool = false,
) -> SummationHandle {
  let value_fields = if spec.value_field.length() > 0 {
    [spec.value_field]
  } else {
    []
  }
  let has_cb = spec.callback_name is Some(_)
  let binding = resolve_agg_binding(
    target,
    spec.record_name,
    spec.property_name,
    spec.match_exp,
    value_fields,
    spec.attribute_query,
    has_cb,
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
  let source_is_exact_int = resolve_source_fields_are_exact_int(
    spec.record_name,
    binding,
    value_fields,
    has_cb,
    table_map,
  )
  let source_decimal_fits_target_scale = match output_kind {
    AggNumericOutputKind::Decimal(scale~, ..) =>
      resolve_source_fields_decimal_fit_scale(
        spec.record_name,
        binding,
        value_fields,
        false,
        has_cb,
        scale,
        table_map,
      )
    _ => true
  }
  let use_sql_delta_pushdown = sum_uses_direct_sql_delta(
    target, binding, output_kind, source_is_exact_int, source_decimal_fits_target_scale,
    table_map,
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
    source_is_exact_int,
    source_decimal_fits_target_scale,
    use_sql_delta_pushdown,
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
  SummationHandle::from_table_map(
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
fn SummationHandle::resolve_decimal_evaluator(
  self : SummationHandle,
) -> ((@storage.Record) -> @core.DecimalValue) raise @runtime.RuntimeError {
  match self.spec.callback_name {
    Some(cb_name) =>
      match self.callbacks {
        Some(cbs) =>
          match cbs.get_summation_callback(cb_name) {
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
      fn(rec) { extract_decimal_field(rec, vf) }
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
pub impl @runtime.ComputationHandle for SummationHandle with fn watched_fields_for_source(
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
pub impl @runtime.ComputationHandle for SummationHandle with fn interactions_heard(
  self,
  event_entity,
) {
  @runtime.declared_interactions_heard(
    self.target_scope,
    Summation(self.spec),
    None,
    event_entity,
  )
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
    needs_last_value=!self.use_sql_delta_pushdown,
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
  let eval_decimal = self.resolve_decimal_evaluator()
  execute_sum_full(
    self.handle_id,
    self.target_scope,
    self.spec.record_name,
    self.binding,
    self.spec.match_exp,
    self.filter_is_local,
    self.output_kind,
    self.source_is_exact_int,
    self.source_decimal_fits_target_scale,
    self.trace,
    ctx,
    host_id,
    eval_value,
    eval_decimal,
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
  let eval_decimal = self.resolve_decimal_evaluator()
  execute_sum_incremental(
    self.handle_id,
    self.target_scope,
    self.binding,
    self.spec.match_exp,
    self.output_kind,
    self.source_is_exact_int,
    self.source_decimal_fits_target_scale,
    self.use_sql_delta_pushdown,
    self.trace,
    ctx,
    event,
    host_id,
    last_value,
    eval_value,
    eval_decimal,
  )
}

///|
pub impl @runtime.ComputationHandle for SummationHandle with fn compute_batch_incremental(
  self,
  ctx,
  events,
  skip_hosts,
) {
  if !self.use_sql_delta_pushdown ||
    self.output_kind != AggNumericOutputKind::Int ||
    !self.source_is_exact_int {
    return false
  }
  let value_field = self.spec.value_field
  try_coalesce_int_create_batch_delta(
    ctx,
    self.binding,
    self.target_scope,
    self.spec.match_exp,
    self.spec.callback_name is Some(_),
    events,
    skip_hosts,
    fn(rec) {
      match rec.get(value_field) {
        None | Some(@driver.SqlValue::Null) => Some(0L)
        Some(@driver.SqlValue::Int(i)) => Some(i)
        _ => None
      }
    },
    self.trace,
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
  priv output_kind : AggNumericOutputKind
  priv source_is_exact_int : Bool
  priv source_decimal_fits_target_scale : Bool
  priv use_sql_delta_pushdown : Bool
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
  join_key~ : @core.JoinKeySpec? = None,
  schema~ : @core.Schema? = None,
  auto_create_host~ : Bool = false,
) -> WeightedSummationHandle {
  let value_fields : Array[String] = []
  if spec.weight_field.length() > 0 {
    value_fields.push(spec.weight_field)
  }
  if spec.value_field.length() > 0 {
    value_fields.push(spec.value_field)
  }
  let has_cb = spec.callback_name is Some(_)
  let binding = resolve_agg_binding(
    target,
    spec.record_name,
    spec.property_name,
    spec.match_exp,
    value_fields,
    spec.attribute_query,
    has_cb,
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
  let source_is_exact_int = resolve_source_fields_are_exact_int(
    spec.record_name,
    binding,
    value_fields,
    has_cb,
    table_map,
  )
  let source_decimal_fits_target_scale = match output_kind {
    AggNumericOutputKind::Decimal(scale~, ..) =>
      resolve_source_fields_decimal_fit_scale(
        spec.record_name,
        binding,
        value_fields,
        true,
        has_cb,
        scale,
        table_map,
      )
    _ => true
  }
  let use_sql_delta_pushdown = sum_uses_direct_sql_delta(
    target, binding, output_kind, source_is_exact_int, source_decimal_fits_target_scale,
    table_map,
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
    source_is_exact_int,
    source_decimal_fits_target_scale,
    use_sql_delta_pushdown,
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
fn WeightedSummationHandle::resolve_decimal_evaluator(
  self : WeightedSummationHandle,
) -> ((@storage.Record) -> @core.DecimalValue) raise @runtime.RuntimeError {
  match self.spec.callback_name {
    Some(cb_name) =>
      match self.callbacks {
        Some(cbs) =>
          match cbs.get_weighted_summation_callback(cb_name) {
            Some(f) =>
              fn(rec) {
                let (w, v) = f(rec)
                if w.is_nan() || w.is_inf() || v.is_nan() || v.is_inf() {
                  decimal_zero()
                } else {
                  let dw = @core.DecimalValue::from_string(w.to_string()) catch {
                    _ => decimal_zero()
                  }
                  let dv = @core.DecimalValue::from_string(v.to_string()) catch {
                    _ => decimal_zero()
                  }
                  dw.mul(dv)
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
        let w = extract_decimal_field(rec, wf)
        let v = extract_decimal_field(rec, vf)
        w.mul(v)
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
pub impl @runtime.ComputationHandle for WeightedSummationHandle with fn watched_fields_for_source(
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
pub impl @runtime.ComputationHandle for WeightedSummationHandle with fn interactions_heard(
  self,
  event_entity,
) {
  @runtime.declared_interactions_heard(
    self.target_scope,
    WeightedSummation(self.spec),
    None,
    event_entity,
  )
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
    needs_last_value=!self.use_sql_delta_pushdown,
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
  let eval_decimal = self.resolve_decimal_evaluator()
  execute_sum_full(
    self.handle_id,
    self.target_scope,
    self.spec.record_name,
    self.binding,
    self.spec.match_exp,
    self.filter_is_local,
    self.output_kind,
    self.source_is_exact_int,
    self.source_decimal_fits_target_scale,
    self.trace,
    ctx,
    host_id,
    eval_value,
    eval_decimal,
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
  let eval_decimal = self.resolve_decimal_evaluator()
  execute_sum_incremental(
    self.handle_id,
    self.target_scope,
    self.binding,
    self.spec.match_exp,
    self.output_kind,
    self.source_is_exact_int,
    self.source_decimal_fits_target_scale,
    self.use_sql_delta_pushdown,
    self.trace,
    ctx,
    event,
    host_id,
    last_value,
    eval_value,
    eval_decimal,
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
