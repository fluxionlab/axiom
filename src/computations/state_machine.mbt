///|
/// Event-based `StateMachine` computation handle supporting all 4 target scopes
/// (`Property` on Entity and Relation hosts, `Global`, `Entity`, and `Relation`)
/// with transactional persisted `current_state` in `_RealDictionary_`, dynamic
/// `compute_value` / `StateMutationFn`, `trigger_match` / `trigger_keys` validation,
/// `target_id_path` & `compute_target` routing, strict skip of illegal transitions,
/// and fail-fast rejection of ambiguous transitions leading to distinct target states.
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
fn sm_state_key(handle_id : String, host_id : String?) -> String {
  match host_id {
    Some(hid) => "__axiom_sm__:" + handle_id + ":" + hid
    None => "__axiom_sm__:" + handle_id + ":__global__"
  }
}

///|
async fn read_persisted_sm_state(
  ctx : @runtime.ComputationContext,
  handle_id : String,
  host_id : String?,
) -> String? raise @runtime.RuntimeError {
  match ctx.get_global_value(sm_state_key(handle_id, host_id)) {
    Some(@driver.SqlValue::Text(s)) if s.length() > 0 => Some(s)
    _ => None
  }
}

///|
async fn write_persisted_sm_state(
  ctx : @runtime.ComputationContext,
  handle_id : String,
  host_id : String?,
  state_name : String,
) -> Unit raise @runtime.RuntimeError {
  set_internal_state_in_tx(
    ctx,
    sm_state_key(handle_id, host_id),
    @driver.SqlValue::Text(state_name),
  )
}

///|
fn transfer_keys_match_changed(
  trigger_keys : Array[String],
  changed_keys : Array[String],
) -> Bool {
  for k in trigger_keys {
    let stripped = if k.has_prefix("record.") {
      k[7:].to_owned()
    } else if k.has_prefix("old_record.") {
      k[11:].to_owned()
    } else {
      k
    }
    let top = top_level_segment(stripped)
    let ep_hit = match relation_endpoint_storage_key(stripped) {
      Some(sk) => changed_keys.contains(sk)
      None => false
    }
    if changed_keys.contains(k) ||
      changed_keys.contains(stripped) ||
      changed_keys.contains(top) ||
      ep_hit {
      return true
    }
  }
  false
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
    !transfer_keys_match_changed(tr.trigger_keys, event.changed_keys) {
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
            Some(target_fn) => target_fn(ctx, event_for_callback(event))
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
                Some(val_fn) => val_fn(prev_val, event.map(event_for_callback))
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
fn StateMachineHandle::require_state_mutation(
  self : StateMachineHandle,
  fn_name : String,
) -> StateMutationFn raise @runtime.RuntimeError {
  match self.callbacks {
    Some(cbs) =>
      match cbs.get_state_mutation(fn_name) {
        Some(mut_fn) => mut_fn
        None =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=self.handle_id,
            message="unregistered StateMachine compute_mutation callback: " +
              fn_name,
          )
      }
    None =>
      raise @runtime.RuntimeError::ComputationFailed(
        computation=self.handle_id,
        message="unregistered StateMachine compute_mutation callback: " +
          fn_name,
      )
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
fn join_state_names(names : Array[String]) -> String {
  let buf = StringBuilder()
  for i = 0; i < names.length(); i = i + 1 {
    if i > 0 {
      buf.write_string(", ")
    }
    buf.write_char('\'')
    buf.write_string(names[i])
    buf.write_char('\'')
  }
  buf.to_string()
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
  let add_prop_dep = fn(record_name : String, raw_key : String) -> Bool {
    let stripped = if raw_key.has_prefix("old_record.") {
      raw_key[11:].to_owned()
    } else if raw_key.has_prefix("record.") {
      raw_key[7:].to_owned()
    } else {
      raw_key
    }
    let mut added = false
    match relation_endpoint_storage_key(stripped) {
      Some(sk) =>
        if !self.is_self_property_dep(record_name, sk) {
          push_unique_str(sources, record_name + "." + sk)
          added = true
        }
      None => ()
    }
    match extract_event_dep_field(raw_key) {
      Some(field) =>
        if !self.is_self_property_dep(record_name, field) {
          push_unique_str(sources, record_name + "." + field)
          added = true
        }
      None => ()
    }
    added
  }
  for tr in self.spec.transfers {
    let mut added_specific_update_key = false
    if tr.trigger_mutation == @core.MutationEventKind::Update &&
      tr.trigger_keys.length() > 0 {
      for k in tr.trigger_keys {
        if add_prop_dep(tr.trigger_record, k) {
          added_specific_update_key = true
        }
      }
    }
    if !added_specific_update_key {
      push_unique_str(sources, tr.trigger_record)
      for k in tr.trigger_keys {
        let _ = add_prop_dep(tr.trigger_record, k)
      }
    }
    match tr.trigger_match {
      Some(expr) =>
        for rk in expr.referenced_keys() {
          let _ = add_prop_dep(tr.trigger_record, rk)
        }
      None => ()
    }
  }
  sources
}

///|
pub impl @runtime.ComputationHandle for StateMachineHandle with fn event_interaction_names(
  self,
) {
  let names : Array[String] = []
  let mut has_interaction_transfer = false
  for tr in self.spec.transfers {
    if tr.trigger_record == @core.interaction_event_entity_name {
      has_interaction_transfer = true
      match @core.extract_constrained_interaction_names(tr.trigger_match) {
        None => return []
        Some(tr_names) =>
          for n in tr_names {
            push_unique_str(names, n)
          }
      }
    }
  }
  if !has_interaction_transfer {
    []
  } else {
    names
  }
}

///|
pub impl @runtime.ComputationHandle for StateMachineHandle with fn watched_fields_for_source(
  self,
  source_record,
) {
  let fields : Array[String] = []
  let mut has_update_transfer = false
  for tr in self.spec.transfers {
    if tr.trigger_record != source_record {
      continue
    }
    if tr.trigger_mutation == @core.MutationEventKind::Update ||
      tr.trigger_mutation == @core.MutationEventKind::Any {
      has_update_transfer = true
      if tr.trigger_keys.length() == 0 {
        return []
      }
      for k in tr.trigger_keys {
        let stripped = if k.has_prefix("record.") {
          k[7:].to_owned()
        } else if k.has_prefix("old_record.") {
          k[11:].to_owned()
        } else {
          k
        }
        let top = top_level_segment(stripped)
        match relation_endpoint_storage_key(stripped) {
          Some(sk) => push_unique_str(fields, sk)
          None => ()
        }
        if top.length() > 0 {
          push_unique_str(fields, top)
        }
        if stripped.length() > 0 {
          push_unique_str(fields, stripped)
        }
        if k.length() > 0 {
          push_unique_str(fields, k)
        }
      }
    }
  }
  if !has_update_transfer {
    []
  } else {
    fields
  }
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
  ctx,
  host_id,
) {
  match self.target_scope {
    @runtime.ComputationTarget::Entity(_)
    | @runtime.ComputationTarget::Relation(_) =>
      match read_persisted_sm_state(ctx, self.handle_id, None) {
        Some(_) => {
          // Idempotent across repeated setup/initialize_all calls.
          self.trace.record_skip()
          @runtime.ComputationOutput::Skip
        }
        None => {
          let init_state = self.spec.initial_state
          let mut_fn_opt = match self.state_map.get(init_state) {
            Some(node) =>
              match node.compute_value_name {
                Some(fn_name) => Some(self.require_state_mutation(fn_name))
                None => None
              }
            None => None
          }
          write_persisted_sm_state(ctx, self.handle_id, None, init_state)
          self.trace.record_full_recompute()
          match mut_fn_opt {
            Some(mut_fn) => {
              mut_fn(ctx, None, init_state, None)
              @runtime.ComputationOutput::Mutations
            }
            None => @runtime.ComputationOutput::Skip
          }
        }
      }
    @runtime.ComputationTarget::Global(_)
    | @runtime.ComputationTarget::Property(..)
    | @runtime.ComputationTarget::Properties(..) => {
      let initial_val = self.resolve_state_value(
        self.spec.initial_state,
        None,
        None,
      )
      write_persisted_sm_state(
        ctx,
        self.handle_id,
        host_id,
        self.spec.initial_state,
      )
      self.trace.record_full_recompute()
      @runtime.ComputationOutput::Value(initial_val)
    }
  }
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
  match self.target_scope {
    @runtime.ComputationTarget::Property(entity~, ..) =>
      match host_id {
        None => {
          self.trace.record_skip()
          return @runtime.ComputationOutput::Skip
        }
        Some(hid) =>
          if current_value is None {
            let exists = if ctx.table_map().is_relation_or_relation_view(entity) {
              ctx.find_relation_by_id(entity, hid)
            } else {
              ctx.find_one(
                entity,
                @storage.MatchExp::Eq("id", @driver.SqlValue::Text(hid)),
              )
            }
            if exists is None {
              self.trace.record_skip()
              return @runtime.ComputationOutput::Skip
            }
          }
      }
    _ => ()
  }

  let effective_host_id = match self.target_scope {
    @runtime.ComputationTarget::Property(..) => host_id
    _ => None
  }

  let current_state = match
    read_persisted_sm_state(ctx, self.handle_id, effective_host_id) {
    Some(s) =>
      if self.state_map.contains(s) {
        s
      } else {
        self.trace.record_skip()
        return @runtime.ComputationOutput::Skip
      }
    None =>
      match self.target_scope {
        @runtime.ComputationTarget::Entity(_)
        | @runtime.ComputationTarget::Relation(_) => self.spec.initial_state
        _ =>
          match self.identify_current_state(current_value) {
            Some(s) => s
            None => {
              self.trace.record_skip()
              return @runtime.ComputationOutput::Skip
            }
          }
      }
  }

  // Scan ALL matching outgoing transfers from `current_state` to detect ambiguity.
  let distinct_nexts : Array[String] = []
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
    push_unique_str(distinct_nexts, tr.next)
  }

  if distinct_nexts.length() == 0 {
    self.trace.record_skip()
    return @runtime.ComputationOutput::Skip
  }
  if distinct_nexts.length() > 1 {
    raise @runtime.RuntimeError::ComputationFailed(
      computation=self.handle_id,
      message="ambiguous StateMachine transition from state '" +
        current_state +
        "' on event '" +
        event.record_name +
        "': matched multiple distinct target states [" +
        join_state_names(distinct_nexts) +
        "]",
    )
  }

  let next_state = distinct_nexts[0]
  match self.target_scope {
    @runtime.ComputationTarget::Entity(_)
    | @runtime.ComputationTarget::Relation(_) => {
      let mut_fn_opt = match self.state_map.get(next_state) {
        Some(node) =>
          match node.compute_value_name {
            Some(fn_name) => Some(self.require_state_mutation(fn_name))
            None => None
          }
        None => None
      }
      write_persisted_sm_state(ctx, self.handle_id, None, next_state)
      match mut_fn_opt {
        Some(mut_fn) =>
          mut_fn(
            ctx,
            Some(current_state),
            next_state,
            Some(event_for_callback(event)),
          )
        None => ()
      }
      self.trace.record_incremental()
      @runtime.ComputationOutput::Mutations
    }
    @runtime.ComputationTarget::Global(_)
    | @runtime.ComputationTarget::Property(..)
    | @runtime.ComputationTarget::Properties(..) => {
      let next_val = self.resolve_state_value(
        next_state,
        current_value,
        Some(event),
      )
      write_persisted_sm_state(
        ctx,
        self.handle_id,
        effective_host_id,
        next_state,
      )
      self.trace.record_incremental()
      @runtime.ComputationOutput::Value(next_val)
    }
  }
}
