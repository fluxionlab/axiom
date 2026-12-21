///|
/// Builds the `_RealDictionary_` key storing persisted `StateMachine` state, matching
/// `src/computations/state_machine.mbt` (`__axiom_sm__:<handle_id>:<host_id|__global__>`).
fn sm_migration_state_key(handle_id : String, host_id : String?) -> String {
  match host_id {
    Some(hid) => "__axiom_sm__:" + handle_id + ":" + hid
    None => "__axiom_sm__:" + handle_id + ":__global__"
  }
}

///|
/// Derives the default computation handle ID matching `ComputationRegistry::resolve_schema_handles`.
fn default_handle_id_for_target(target : @runtime.ComputationTarget) -> String {
  match target {
    @runtime.ComputationTarget::Global(name) => "global:" + name
    @runtime.ComputationTarget::Entity(name) => "entity:" + name
    @runtime.ComputationTarget::Relation(name) => "relation:" + name
    @runtime.ComputationTarget::Property(entity~, property~) =>
      entity + "." + property
    @runtime.ComputationTarget::Properties(..) => target.source_key()
  }
}

///|
/// Reads a `StateMachine`'s persisted state name from `_RealDictionary_` inside `tx`.
async fn read_persisted_sm_state_in_tx(
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  handle_id : String,
  host_id : String?,
) -> String? raise MigrationError {
  let key = sm_migration_state_key(handle_id, host_id)
  let val = storage.get_global_value_in_tx(tx, key) catch {
    err => raise MigrationError::Storage(err)
  }
  match val {
    Some(@driver.SqlValue::Text(s)) if s.length() > 0 => Some(s)
    _ => None
  }
}

///|
/// Writes a `StateMachine`'s persisted state name into `_RealDictionary_` inside `tx`.
async fn write_persisted_sm_state_in_tx(
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  handle_id : String,
  host_id : String?,
  state_name : String,
) -> Unit raise MigrationError {
  let key = sm_migration_state_key(handle_id, host_id)
  storage.set_global_value_in_tx(
    @kernel.Cap::mint(),
    tx,
    key,
    @driver.SqlValue::Text(state_name),
  ) catch {
    err => raise MigrationError::Storage(err)
  }
}

///|
fn resolve_remapped_sm_output_value(
  node_by_name : Map[String, @core.StateNodeSpec],
  next_state : String,
  prev_val : @driver.SqlValue?,
  handlers : MigrationHandlers,
) -> @driver.SqlValue? raise MigrationError {
  match node_by_name.get(next_state) {
    Some(node) =>
      match node.compute_value_name {
        None => Some(@driver.SqlValue::Text(node.name))
        Some(fn_name) =>
          match handlers.state_values.get(fn_name) {
            Some(val_fn) => {
              let computed = val_fn(prev_val, None) catch {
                err => raise MigrationError::Runtime(err)
              }
              Some(computed)
            }
            None => None
          }
      }
    None => Some(@driver.SqlValue::Text(next_state))
  }
}

///|
/// Applies an approved `StateGraphMapping` to a `StateMachine`'s persisted state in
/// `_RealDictionary_` inside `tx`:
/// - Remaps only records/global state whose persisted state name is a key in `mapping`
///   (`Some(target)` -> `target`, `None` -> `sm_spec.initial_state`);
/// - Leaves records already in legal states untouched;
/// - When `align_output == true` (`StateOnly`), aligns property/global output values for
///   remapped entries (plain state names directly, or via `handlers.state_values` when
///   `compute_value_name` is declared) and emits real storage events into `emitted_out`
///   for routing through the single audited sink `finalize_item_events`;
/// - When `align_output == false` (`Changed` / `rebuild_output == true`), migrates ONLY
///   persisted `__axiom_sm__` state and leaves output writing & hard deletion exclusively
///   to the subsequent rebuild channel (`EventRebuildHandler`).
async fn apply_state_graph_mapping_in_tx(
  controller : @runtime.Controller,
  tx : &@driver.TransactionConn,
  handle_id : String,
  target : @runtime.ComputationTarget,
  sm_spec : @core.StateMachineSpec,
  mapping : Map[String, String?],
  handlers : MigrationHandlers,
  emitted_out : Array[@storage.RecordMutationEvent],
  align_output~ : Bool = true,
  batch_size~ : Int32 = default_migration_keyset_batch_size,
) -> Int32 raise MigrationError {
  let storage = controller.storage(@kernel.Cap::mint())
  let node_by_name : Map[String, @core.StateNodeSpec] = Map([])
  for st in sm_spec.states {
    node_by_name.set(st.name, st)
  }
  let mut remapped_count : Int32 = 0
  match target {
    @runtime.ComputationTarget::Property(entity~, property~) => {
      let is_rel = storage.table_map.is_relation_or_relation_view(entity)
      let mut last_id : String? = None
      while true {
        let rows = fetch_record_keyset_batch_in_tx(
          storage, tx, entity, last_id, batch_size,
        )
        if rows.length() == 0 {
          break
        }
        for rec in rows {
          let rid = rec.id().unwrap_or("")
          if rid.length() == 0 {
            continue
          }
          let persisted = read_persisted_sm_state_in_tx(
            storage,
            tx,
            handle_id,
            Some(rid),
          )
          let current_opt = match persisted {
            Some(s) => Some(s)
            None =>
              match rec.get(property) {
                Some(@driver.SqlValue::Text(s)) if mapping.contains(s) =>
                  Some(s)
                _ => None
              }
          }
          match current_opt {
            Some(cur_state) if mapping.contains(cur_state) => {
              let next_state = match mapping.get(cur_state) {
                Some(Some(t)) => t
                _ => sm_spec.initial_state
              }
              write_persisted_sm_state_in_tx(
                storage,
                tx,
                handle_id,
                Some(rid),
                next_state,
              )
              remapped_count = remapped_count + 1
              if align_output {
                match
                  resolve_remapped_sm_output_value(
                    node_by_name,
                    next_state,
                    rec.get(property),
                    handlers,
                  ) {
                  Some(out_val) =>
                    write_migration_scalar_value_in_tx(
                      storage,
                      tx,
                      target,
                      Some(rid),
                      out_val,
                      emitted_out,
                    )
                  None => ()
                }
              }
            }
            _ => ()
          }
        }
        if rows.length() < batch_size {
          break
        }
        match extract_batch_last_id(rows, is_rel) {
          Some(cid) => last_id = Some(cid)
          None => break
        }
      }
    }
    @runtime.ComputationTarget::Global(dict_name) => {
      let persisted = read_persisted_sm_state_in_tx(
        storage,
        tx,
        handle_id,
        None,
      )
      let prev_dict_val = storage.get_global_value_in_tx(tx, dict_name) catch {
        err => raise MigrationError::Storage(err)
      }
      let current_opt = match persisted {
        Some(s) => Some(s)
        None =>
          match prev_dict_val {
            Some(@driver.SqlValue::Text(s)) if mapping.contains(s) => Some(s)
            _ => None
          }
      }
      match current_opt {
        Some(cur_state) if mapping.contains(cur_state) => {
          let next_state = match mapping.get(cur_state) {
            Some(Some(t)) => t
            _ => sm_spec.initial_state
          }
          write_persisted_sm_state_in_tx(
            storage,
            tx,
            handle_id,
            None,
            next_state,
          )
          remapped_count = remapped_count + 1
          if align_output {
            match
              resolve_remapped_sm_output_value(
                node_by_name, next_state, prev_dict_val, handlers,
              ) {
              Some(out_val) =>
                write_migration_scalar_value_in_tx(
                  storage,
                  tx,
                  target,
                  None,
                  out_val,
                  emitted_out,
                )
              None => ()
            }
          }
        }
        _ => ()
      }
    }
    @runtime.ComputationTarget::Properties(..)
    | @runtime.ComputationTarget::Entity(_)
    | @runtime.ComputationTarget::Relation(_) => {
      let persisted = read_persisted_sm_state_in_tx(
        storage,
        tx,
        handle_id,
        None,
      )
      match persisted {
        Some(cur_state) if mapping.contains(cur_state) => {
          let next_state = match mapping.get(cur_state) {
            Some(Some(t)) => t
            _ => sm_spec.initial_state
          }
          write_persisted_sm_state_in_tx(
            storage,
            tx,
            handle_id,
            None,
            next_state,
          )
          remapped_count = remapped_count + 1
        }
        _ => ()
      }
    }
  }
  remapped_count
}

///|
/// Enforces the persisted state-name legality invariant for every
/// `StateMachine` touched by the migration rebuild plan (including `state-only` items where
/// `rebuild_output == false`). Raises `MigrationError::InvalidPersistedState` on the first
/// persisted state outside the target state graph so the surrounding transaction rolls back.
async fn assert_persisted_states_legal_in_tx(
  controller : @runtime.Controller,
  tx : &@driver.TransactionConn,
  data_context : String,
  handle_id : String,
  target : @runtime.ComputationTarget,
  sm_spec : @core.StateMachineSpec,
  batch_size~ : Int32 = default_migration_keyset_batch_size,
) -> Unit raise MigrationError {
  let storage = controller.storage(@kernel.Cap::mint())
  let allowed_set : Map[String, Bool] = Map([])
  let allowed_states : Array[String] = []
  let mut all_nodes_plain_text = true
  for st in sm_spec.states {
    if !allowed_set.contains(st.name) {
      allowed_set.set(st.name, true)
      allowed_states.push(st.name)
    }
    if st.compute_value_name is Some(_) {
      all_nodes_plain_text = false
    }
  }
  allowed_states.sort()
  if allowed_states.length() == 0 {
    return
  }

  let check_state = fn(
    host_id : String,
    persisted_state : String,
  ) -> Unit raise MigrationError {
    if !allowed_set.contains(persisted_state) {
      raise MigrationError::InvalidPersistedState(
        data_context~,
        host_id~,
        persisted_state~,
        allowed_states~,
        message="StateMachine " +
          data_context +
          " (host '" +
          host_id +
          "') has persisted state '" +
          persisted_state +
          "' outside the target state graph [" +
          allowed_states.join(", ") +
          "]. Provide a state-graph-mapping decision covering every removed state or fix the corrupted persisted state before migrating.",
      )
    }
  }

  match target {
    @runtime.ComputationTarget::Property(entity~, property~) => {
      let is_rel = storage.table_map.is_relation_or_relation_view(entity)
      let mut last_id : String? = None
      while true {
        let rows = fetch_record_keyset_batch_in_tx(
          storage, tx, entity, last_id, batch_size,
        )
        if rows.length() == 0 {
          break
        }
        for rec in rows {
          let rid = rec.id().unwrap_or("")
          if rid.length() == 0 {
            continue
          }
          match
            read_persisted_sm_state_in_tx(storage, tx, handle_id, Some(rid)) {
            Some(s) => check_state(rid, s)
            None =>
              if all_nodes_plain_text {
                match rec.get(property) {
                  Some(@driver.SqlValue::Text(s)) if s.length() > 0 =>
                    check_state(rid, s)
                  _ => ()
                }
              }
          }
        }
        if rows.length() < batch_size {
          break
        }
        match extract_batch_last_id(rows, is_rel) {
          Some(cid) => last_id = Some(cid)
          None => break
        }
      }
    }
    @runtime.ComputationTarget::Global(dict_name) =>
      match read_persisted_sm_state_in_tx(storage, tx, handle_id, None) {
        Some(s) => check_state("__global__", s)
        None =>
          if all_nodes_plain_text {
            let gval = storage.get_global_value_in_tx(tx, dict_name) catch {
              err => raise MigrationError::Storage(err)
            }
            match gval {
              Some(@driver.SqlValue::Text(s)) if s.length() > 0 =>
                check_state("__global__", s)
              _ => ()
            }
          }
      }
    @runtime.ComputationTarget::Properties(..)
    | @runtime.ComputationTarget::Entity(_)
    | @runtime.ComputationTarget::Relation(_) =>
      match read_persisted_sm_state_in_tx(storage, tx, handle_id, None) {
        Some(s) => check_state("__global__", s)
        None => ()
      }
  }
}

///|
fn resolve_rsm_host_record(target : @runtime.ComputationTarget) -> String? {
  match target {
    @runtime.ComputationTarget::Property(entity~, ..) => Some(entity)
    @runtime.ComputationTarget::Properties(record~, ..) => Some(record)
    _ => None
  }
}

///|
/// Applies an approved `StateGraphMapping` to a `RecordStateMachine`'s physical
/// `state_property` column on its host Entity or Relation inside `tx`:
/// - Remaps rows whose persisted `state_property` value is a key in `mapping`
///   (`Some(target)` -> `target`, `None` -> `rsm_spec.initial_state`);
/// - Leaves rows already in legal states untouched;
/// - When `align_output == true` (`StateOnly`), writes via `write_migration_scalar_value_in_tx`
///   (supporting custom `handlers.state_values` and emitting storage mutation events);
/// - When `align_output == false` (`Changed` / `rebuild_output == true`), updates the physical
///   `state_property` column directly to the remapped state name so subsequent legality checks
///   and `EventRebuildHandler` observe the remapped persisted state without prematurely triggering
///   hard-deletion semantics.
async fn apply_rsm_state_graph_mapping_in_tx(
  controller : @runtime.Controller,
  tx : &@driver.TransactionConn,
  target : @runtime.ComputationTarget,
  rsm_spec : @core.RecordStateMachineSpec,
  mapping : Map[String, String?],
  handlers : MigrationHandlers,
  emitted_out : Array[@storage.RecordMutationEvent],
  align_output~ : Bool = true,
  batch_size~ : Int32 = default_migration_keyset_batch_size,
) -> Int32 raise MigrationError {
  let host_record = match resolve_rsm_host_record(target) {
    Some(h) => h
    None => return 0
  }
  let storage = controller.storage(@kernel.Cap::mint())
  let node_by_name : Map[String, @core.StateNodeSpec] = Map([])
  for st in rsm_spec.states {
    node_by_name.set(st.name, st)
  }
  let state_prop = rsm_spec.state_property
  let state_target = @runtime.ComputationTarget::Property(
    entity=host_record,
    property=state_prop,
  )
  let is_rel = storage.table_map.is_relation_or_relation_view(host_record)
  let mut remapped_count : Int32 = 0
  let mut last_id : String? = None
  while true {
    let rows = fetch_record_keyset_batch_in_tx(
      storage, tx, host_record, last_id, batch_size,
    )
    if rows.length() == 0 {
      break
    }
    for rec in rows {
      let rid = rec.id().unwrap_or("")
      if rid.length() == 0 {
        continue
      }
      match rec.get(state_prop) {
        Some(@driver.SqlValue::Text(cur_state)) if mapping.contains(cur_state) => {
          let next_state = match mapping.get(cur_state) {
            Some(Some(t)) => t
            _ => rsm_spec.initial_state
          }
          remapped_count = remapped_count + 1
          if align_output {
            let out_val = match
              resolve_remapped_sm_output_value(
                node_by_name,
                next_state,
                rec.get(state_prop),
                handlers,
              ) {
              Some(v) => v
              None => @driver.SqlValue::Text(next_state)
            }
            write_migration_scalar_value_in_tx(
              storage,
              tx,
              state_target,
              Some(rid),
              out_val,
              emitted_out,
            )
          } else {
            let patch : Map[String, @driver.SqlValue] = Map([])
            patch.set(state_prop, @driver.SqlValue::Text(next_state))
            if is_rel {
              let _ = storage.update_relation_by_id_in_tx(
                @kernel.Cap::mint(),
                tx,
                host_record,
                rid,
                patch,
                emitted_out,
              ) catch {
                err => raise MigrationError::Storage(err)
              }
            } else {
              let _ = storage.update_in_tx(
                @kernel.Cap::mint(),
                tx,
                host_record,
                @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
                patch,
                emitted_out,
              ) catch {
                err => raise MigrationError::Storage(err)
              }
            }
          }
        }
        _ => ()
      }
    }
    if rows.length() < batch_size {
      break
    }
    match extract_batch_last_id(rows, is_rel) {
      Some(cid) => last_id = Some(cid)
      None => break
    }
  }
  remapped_count
}

///|
/// Enforces the persisted state-name legality invariant for a `RecordStateMachine`
/// by validating its physical `state_property` column across all rows of its host
/// Entity or Relation inside `tx`. Raises `MigrationError::InvalidPersistedState`
/// on the first row holding a state outside `rsm_spec.states`.
async fn assert_rsm_persisted_states_legal_in_tx(
  controller : @runtime.Controller,
  tx : &@driver.TransactionConn,
  data_context : String,
  target : @runtime.ComputationTarget,
  rsm_spec : @core.RecordStateMachineSpec,
  require_non_null~ : Bool = false,
  batch_size~ : Int32 = default_migration_keyset_batch_size,
) -> Unit raise MigrationError {
  let host_record = match resolve_rsm_host_record(target) {
    Some(h) => h
    None => return
  }
  let storage = controller.storage(@kernel.Cap::mint())
  let allowed_set : Map[String, Bool] = Map([])
  let allowed_states : Array[String] = []
  let mut all_nodes_plain_text = true
  for st in rsm_spec.states {
    if !allowed_set.contains(st.name) {
      allowed_set.set(st.name, true)
      allowed_states.push(st.name)
    }
    if st.compute_value_name is Some(_) {
      all_nodes_plain_text = false
    }
  }
  allowed_states.sort()
  if allowed_states.length() == 0 || !all_nodes_plain_text {
    return
  }
  let state_prop = rsm_spec.state_property
  let is_rel = storage.table_map.is_relation_or_relation_view(host_record)
  let mut last_id : String? = None
  while true {
    let rows = fetch_record_keyset_batch_in_tx(
      storage, tx, host_record, last_id, batch_size,
    )
    if rows.length() == 0 {
      break
    }
    for rec in rows {
      let rid = rec.id().unwrap_or("")
      if rid.length() == 0 {
        continue
      }
      match rec.get(state_prop) {
        None | Some(@driver.SqlValue::Null) =>
          if require_non_null {
            raise MigrationError::InvalidPersistedState(
              data_context~,
              host_id=rid,
              persisted_state="NULL",
              allowed_states~,
              message="RecordStateMachine " +
                data_context +
                " (host '" +
                rid +
                "') has NULL state in '" +
                state_prop +
                "' outside the target state graph [" +
                allowed_states.join(", ") +
                "].",
            )
          }
        Some(@driver.SqlValue::Text(s)) =>
          if !allowed_set.contains(s) {
            raise MigrationError::InvalidPersistedState(
              data_context~,
              host_id=rid,
              persisted_state=s,
              allowed_states~,
              message="RecordStateMachine " +
                data_context +
                " (host '" +
                rid +
                "') has persisted state '" +
                s +
                "' in '" +
                state_prop +
                "' outside the target state graph [" +
                allowed_states.join(", ") +
                "]. Provide a state-graph-mapping decision covering every removed state or fix the corrupted persisted state before migrating.",
            )
          }
        Some(other) => {
          let actual = describe_sql_value_for_error(Some(other))
          raise MigrationError::InvalidPersistedState(
            data_context~,
            host_id=rid,
            persisted_state=actual,
            allowed_states~,
            message="RecordStateMachine " +
              data_context +
              " (host '" +
              rid +
              "') has non-text persisted state '" +
              actual +
              "' in '" +
              state_prop +
              "' outside the target state graph [" +
              allowed_states.join(", ") +
              "].",
          )
        }
      }
    }
    if rows.length() < batch_size {
      break
    }
    match extract_batch_last_id(rows, is_rel) {
      Some(cid) => last_id = Some(cid)
      None => break
    }
  }
}
