///|
/// Event-based `StateMachine` computation handle supporting `Property`-level
/// (and `Global`) state machines with initial state assignment, multi-step
/// transitions, `trigger_match` / `trigger_keys` validation, `target_id_path`
/// (including `payload.*` JSON extraction), optional `compute_value` /
/// `compute_target` callbacks, and strict rejection (skip) of illegal transitions.
pub struct StateMachineHandle {
  priv handle_id : String
  priv target_scope : @runtime.ComputationTarget
  priv spec : @core.StateMachineSpec
  priv state_map : Map[String, @core.StateNodeSpec]
  priv callbacks : ComputationCallbacks?
  trace : ExecutionTrace
}

///|
pub fn StateMachineHandle::new(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.StateMachineSpec,
  trace~ : ExecutionTrace? = None,
  callbacks~ : ComputationCallbacks? = None,
) -> StateMachineHandle {
  let state_map : Map[String, @core.StateNodeSpec] = Map([])
  for st in spec.states {
    state_map.set(st.name, st)
  }
  let t = match trace {
    Some(existing) => existing
    None => ExecutionTrace::new()
  }
  { handle_id: id, target_scope: target, spec, state_map, callbacks, trace: t, }
}

///|
pub fn StateMachineHandle::initial_state(self : StateMachineHandle) -> String {
  self.spec.initial_state
}

///|
fn transfer_matches_event(
  tr : @core.StateTransferSpec,
  event : @storage.RecordMutationEvent,
) -> Bool {
  if tr.trigger_record != event.record_name {
    return false
  }
  let kind_ok = tr.trigger_mutation == @core.MutationEventKind::Any ||
    tr.trigger_mutation == event.kind
  if !kind_ok {
    return false
  }
  if tr.trigger_keys.length() > 0 &&
    !keys_intersect(tr.trigger_keys, event.changed_keys) {
    return false
  }
  match tr.trigger_match {
    None => true
    Some(expr) => eval_event_bool_exp(expr, event)
  }
}

///|
async fn StateMachineHandle::extract_transfer_targets(
  self : StateMachineHandle,
  tr : @core.StateTransferSpec,
  ctx : @runtime.ComputationContext,
  event : @storage.RecordMutationEvent,
) -> Array[String] raise @runtime.RuntimeError {
  match tr.compute_target_name {
    Some(fn_name) =>
      match self.callbacks {
        Some(cbs) =>
          match cbs.get_state_target(fn_name) {
            Some(target_fn) => target_fn(ctx, event)
            None =>
              raise @runtime.RuntimeError::ComputationFailed(
                computation=self.handle_id,
                message="unregistered StateMachine compute_target callback: " +
                  fn_name,
              )
          }
        None =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=self.handle_id,
            message="unregistered StateMachine compute_target callback: " +
              fn_name,
          )
      }
    None => extract_id_strings_from_event(event, tr.target_id_path)
  }
}

///|
fn StateMachineHandle::resolve_state_value(
  self : StateMachineHandle,
  state_name : String,
  prev_val : @driver.SqlValue?,
  event : @storage.RecordMutationEvent?,
) -> @driver.SqlValue raise @runtime.RuntimeError {
  match self.state_map.get(state_name) {
    Some(node) =>
      match node.compute_value_name {
        None => @driver.SqlValue::Text(node.name)
        Some(fn_name) =>
          match self.callbacks {
            Some(cbs) =>
              match cbs.get_state_value(fn_name) {
                Some(val_fn) => val_fn(prev_val, event)
                None =>
                  raise @runtime.RuntimeError::ComputationFailed(
                    computation=self.handle_id,
                    message="unregistered StateMachine compute_value callback: " +
                      fn_name,
                  )
              }
            None =>
              raise @runtime.RuntimeError::ComputationFailed(
                computation=self.handle_id,
                message="unregistered StateMachine compute_value callback: " +
                  fn_name,
              )
          }
      }
    None => @driver.SqlValue::Text(state_name)
  }
}

///|
fn StateMachineHandle::identify_current_state(
  self : StateMachineHandle,
  current_value : @driver.SqlValue?,
) -> String? {
  match current_value {
    None | Some(@driver.SqlValue::Null) => Some(self.spec.initial_state)
    Some(@driver.SqlValue::Text(s)) => {
      if self.state_map.contains(s) {
        return Some(s)
      }
      for st in self.spec.states {
        if st.compute_value_name is Some(_) {
          let probe = self.resolve_state_value(st.name, None, None) catch {
            _ => continue
          }
          if probe == @driver.SqlValue::Text(s) {
            return Some(st.name)
          }
        }
      }
      None
    }
    Some(other_val) => {
      for st in self.spec.states {
        if st.compute_value_name is Some(_) {
          let probe = self.resolve_state_value(st.name, None, None) catch {
            _ => continue
          }
          if probe == other_val {
            return Some(st.name)
          }
        }
      }
      None
    }
  }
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
fn extract_event_dep_field(raw_key : String) -> String? {
  let stripped = if raw_key.has_prefix("old_record.") {
    raw_key[11:].to_owned()
  } else if raw_key.has_prefix("record.") {
    raw_key[7:].to_owned()
  } else {
    raw_key
  }
  if stripped.length() == 0 ||
    stripped == "payload" ||
    stripped.has_prefix("payload.") {
    return None
  }
  let root = if stripped.contains(".") {
    split_dotted(stripped)[0]
  } else {
    stripped
  }
  if root.length() == 0 ||
    root == "id" ||
    root == "record_id" ||
    root == "record_name" ||
    root == "payload" {
    return None
  }
  Some(root)
}

///|
fn StateMachineHandle::is_self_property_dep(
  self : StateMachineHandle,
  record_name : String,
  field : String,
) -> Bool {
  match self.target_scope {
    @runtime.ComputationTarget::Property(entity~, property~) =>
      record_name == entity && field == property
    _ => false
  }
}

///|
pub impl @runtime.ComputationHandle for StateMachineHandle with fn event_dep_sources(
  self,
) {
  let sources : Array[String] = []
  let add_prop_dep = fn(record_name : String, raw_key : String) -> Unit {
    match extract_event_dep_field(raw_key) {
      Some(field) =>
        if !self.is_self_property_dep(record_name, field) {
          push_unique_str(sources, record_name + "." + field)
        }
      None => ()
    }
  }
  for tr in self.spec.transfers {
    push_unique_str(sources, tr.trigger_record)
    for k in tr.trigger_keys {
      add_prop_dep(tr.trigger_record, k)
    }
    match tr.trigger_match {
      Some(expr) =>
        for rk in expr.referenced_keys() {
          add_prop_dep(tr.trigger_record, rk)
        }
      None => ()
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
  self,
  ctx,
  event,
) {
  match self.target_scope {
    @runtime.ComputationTarget::Property(..) => {
      let out : Array[String] = []
      let seen : Map[String, Bool] = Map([])
      for tr in self.spec.transfers {
        if transfer_matches_event(tr, event) {
          let ids = self.extract_transfer_targets(tr, ctx, event)
          for rid in ids {
            if rid.length() > 0 && !seen.contains(rid) {
              seen.set(rid, true)
              out.push(rid)
            }
          }
        }
      }
      if out.length() == 0 {
        self.trace.record_skip()
      }
      out
    }
    _ => []
  }
}

///|
pub impl @runtime.ComputationHandle for StateMachineHandle with fn compute_full(
  self,
  _ctx,
  _host_id,
) {
  self.trace.record_full_recompute()
  let initial_val = self.resolve_state_value(
    self.spec.initial_state,
    None,
    None,
  )
  @runtime.ComputationOutput::Value(initial_val)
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
  ctx,
  event,
  host_id,
  current_value,
) {
  match (self.target_scope, host_id, current_value) {
    (@runtime.ComputationTarget::Property(entity~, ..), Some(hid), None) => {
      let exists = ctx.find_one(
        entity,
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(hid)),
      )
      if exists is None {
        self.trace.record_skip()
        return @runtime.ComputationOutput::Skip
      }
    }
    _ => ()
  }

  let current_state = match self.identify_current_state(current_value) {
    Some(s) => s
    None => {
      self.trace.record_skip()
      return @runtime.ComputationOutput::Skip
    }
  }

  for tr in self.spec.transfers {
    if tr.current != current_state {
      continue
    }
    if !transfer_matches_event(tr, event) {
      continue
    }
    let target_ok = match (self.target_scope, host_id) {
      (@runtime.ComputationTarget::Property(..), Some(hid)) => {
        let targets = self.extract_transfer_targets(tr, ctx, event)
        targets.contains(hid)
      }
      (@runtime.ComputationTarget::Property(..), None) => false
      _ => true
    }
    if !target_ok {
      continue
    }
    let next_val = self.resolve_state_value(tr.next, current_value, Some(event))
    self.trace.record_incremental()
    return @runtime.ComputationOutput::Value(next_val)
  }

  self.trace.record_skip()
  @runtime.ComputationOutput::Skip
}
