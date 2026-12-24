///|
/// Refuses, before anything is computed, a computation whose declaration names a callback the
/// application did not register. An asynchronous one computes by its definition, and what it names
/// need not be there: whoever writes asks for the definition (`Controller::require_registered`).
fn require_callbacks(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.ComputationSpec,
  callbacks : ComputationCallbacks?,
) -> Unit raise @runtime.RuntimeError {
  let given = callbacks.unwrap_or_else(() => ComputationCallbacks::new())
  let missing : Array[@runtime.MissingHandler] = []
  let need = fn(name : String?, registered : Iter[String]) {
    guard name is Some(name) else { return }
    let registered = registered.collect()
    if !registered.contains(name) && !missing.iter().any(it => it.name == name) {
      missing.push(
        @runtime.MissingHandler::new(
          ComputationCallback,
          name,
          declared_by=id,
          similar=@text.similar_names(name, registered),
        ),
      )
    }
  }
  if spec.async_config() is Some(_) {
    return
  }
  match spec {
    Count(it) => need(it.callback_name, given.count_predicates.keys())
    Summation(it) => need(it.callback_name, given.summation_callbacks.keys())
    WeightedSummation(it) =>
      need(it.callback_name, given.weighted_summation_callbacks.keys())
    Average(it) => need(it.callback_name, given.average_callbacks.keys())
    Every(it) => need(it.callback_name, given.every_predicates.keys())
    Any(it) => need(it.callback_name, given.any_predicates.keys())
    Transform(it) => {
      let of_rows = target is (Entity(_) | Relation(_))
      let registered = match (it.track, of_rows) {
        (DataTrack(..), true) => given.transform_data.keys()
        (DataTrack(..), false) => given.transform_property.keys()
        (EventTrack(..), true) => given.transform_event.keys()
        (EventTrack(..), false) => given.transform_event_property.keys()
      }
      need(Some(it.callback_name), registered)
    }
    KeyedProjection(it) =>
      need(Some(it.callback_name), given.keyed_projections.keys())
    RealTime(it) => {
      need(Some(it.callback_name), given.realtime_values.keys())
      need(it.next_recompute_name, given.realtime_nexts.keys())
    }
    RealDictionary(it) =>
      need(Some(it.callback_name), given.dictionary_computes.keys())
    Custom(it) => need(Some(it.name), given.custom_handlers.keys())
    StateMachine(it) => {
      let of_rows = target is (Entity(_) | Relation(_))
      for state in it.states {
        need(
          state.compute_value_name,
          if of_rows {
            given.state_mutations.keys()
          } else {
            given.state_values.keys()
          },
        )
      }
      for transfer in it.transfers {
        need(transfer.compute_target_name, given.state_targets.keys())
      }
    }
    RecordStateMachine(it) => {
      for state in it.states {
        need(state.compute_value_name, given.state_values.keys())
      }
      for transfer in it.transfers {
        need(transfer.compute_target_name, given.state_targets.keys())
        need(transfer.compute_patch_name, given.record_state_patches.keys())
      }
    }
    Min(_) | Max(_) | LatestBy(_) | Lookup(_) | ScopedSequence(_) => ()
  }
  if !missing.is_empty() {
    raise @runtime.RuntimeError::HandlersMissing(needed_by=id, missing~)
  }
}

///|
/// Refuses a callback no computation of `schema` asks for where its absence is not told: a
/// computation whose incremental form or whose choice of rows is not found goes on without it.
/// Any other name of `callbacks` may be another schema's, which can share them. The plan of a
/// dictionary is given with its incremental form, by the same name.
fn require_optional_callbacks_used(
  schema : @core.Schema,
  callbacks : ComputationCallbacks,
) -> Unit raise @runtime.RuntimeError {
  let dictionaries : Array[String] = []
  let event_columns : Array[String] = []
  for binding in schema.resolved_bindings() {
    match binding.spec {
      RealDictionary(it) => dictionaries.push(it.callback_name)
      Transform({ track: EventTrack(..), callback_name, .. }) =>
        event_columns.push(callback_name)
      _ => ()
    }
  }
  // Told by the full form it goes with: registered with it, both may be another schema's.
  for name in callbacks.dictionary_incrementals.keys() {
    if !dictionaries.contains(name) &&
      !callbacks.dictionary_computes.contains(name) {
      raise UnknownHandlerName(
        kind=ComputationCallback,
        name~,
        similar=@text.similar_names(name, dictionaries),
      )
    }
  }
  for name in callbacks.transform_event_targets.keys() {
    if !event_columns.contains(name) &&
      !callbacks.transform_event_property.contains(name) {
      raise UnknownHandlerName(
        kind=ComputationCallback,
        name~,
        similar=@text.similar_names(name, event_columns),
      )
    }
  }
}

///|
/// What to raise where a computation comes to run and what it computes by is not there. An
/// asynchronous one computes by its definition: it is that which is missing.
fn not_registered(
  id : String,
  async_config : @core.AsyncConfig?,
  message : String,
) -> @runtime.RuntimeError {
  match async_config {
    Some(_) => KeeperMissing(computation=id, work=AsyncTasks)
    None => ComputationFailed(computation=id, message~)
  }
}
