///|
/// What an application registers by name with a controller, or with what the controller
/// computes by.
#derive(Eq, Debug)
pub(all) enum HandlerKind {
  /// `Controller::register_action`, by the name of an interaction.
  Action
  /// `Controller::register_condition` or `register_policy_condition`, by
  /// `Condition.handler_name`.
  Condition
  /// `Controller::register_after_dispatch`, by the name of an interaction or an event source.
  AfterDispatch
  /// `Controller::register_post_commit`, by the name of an interaction or an event source.
  PostCommit
  /// `Controller::register_side_effect_handler`, by `RecordMutationSideEffect.handler_name`.
  SideEffect
  /// The record a side effect given to `Controller::register_record_mutation_side_effect`
  /// watches.
  WatchedRecord
  /// A factory of a kind of computation (`computation_spec_kind_key`).
  ComputationFactory
  /// A factory of a `Custom` computation, by `CustomComputationSpec.name`.
  CustomComputation
  /// A callback of a computation, by the name its declaration gives.
  ComputationCallback
  /// `ManagedWorker::register_outbox_handler`, by the topic of an outbox.
  OutboxTopic
  /// `ManagedWorker::register_external_process_handler`, by the name of the process.
  ExternalProcess
}

///|
/// What a call is going to run of what the schema leaves to the application.
#derive(Eq, Debug)
pub(all) enum HandledWork {
  /// A dispatch: actions, conditions, computations, and the side effects that follow the commit.
  Dispatch
  /// Computations alone: a write that no interaction makes.
  Compute
}

///|
/// A handler that `declared_by` leaves to the application and that is not registered.
#derive(Eq, Debug)
pub(all) struct MissingHandler {
  kind : HandlerKind
  name : String
  declared_by : String
  /// The names registered for `kind` that `name` may have been meant for.
  similar : Array[String]
}

///|
/// Every kind a computation is declared as (`computation_spec_kind_key`).
let computation_kind_keys : Array[String] = [
  "Count", "Summation", "WeightedSummation", "Average", "Every", "Any", "Transform",
  "StateMachine", "RealTime", "ScopedSequence", "RealDictionary", "Custom", "Min",
  "Max", "LatestBy", "Lookup", "KeyedProjection", "RecordStateMachine",
]

///|
fn require_name_in(
  kind : HandlerKind,
  name : String,
  declared : Array[String],
) -> Unit raise RuntimeError {
  guard !declared.contains(name) else { return }
  raise RuntimeError::UnknownHandlerName(
    kind~,
    name~,
    similar=@text.similar_names(name, declared),
  )
}

///|
fn collect_condition_handlers(
  conditions : @core.Conditions,
  out : Array[(String, String)],
) -> Unit {
  match conditions {
    Single(condition) =>
      if condition.handler_name is Some(handler) {
        out.push((handler, condition.name))
      }
    And(left, right) | Or(left, right) => {
      collect_condition_handlers(left, out)
      collect_condition_handlers(right, out)
    }
    Not(inner) => collect_condition_handlers(inner, out)
  }
}

///|
/// Every handler a condition of an interaction names, with the condition.
fn declared_condition_handlers(
  schema : @core.Schema,
) -> Array[(String, String)] {
  let out : Array[(String, String)] = []
  for interaction in schema.interactions {
    if schema.effective_conditions(interaction.name) is Some(conditions) {
      collect_condition_handlers(conditions, out)
    }
  }
  out
}

///|
/// The names something is dispatched under: those of interactions and of event sources.
fn dispatched_names(schema : @core.Schema) -> Array[String] {
  [
    ..schema.interactions.iter().map(it => it.name).collect(),
    ..schema.event_sources.iter().map(es => es.name).collect(),
  ]
}

///|
/// The names of the `Custom` computations of `schema`.
fn custom_computation_names(schema : @core.Schema) -> Array[String] {
  let out : Array[String] = []
  for binding in schema.resolved_bindings() {
    if binding.spec is Custom(custom) {
      out.push(custom.name)
    }
  }
  out
}

///|
/// Refuses a handler that is to run after the commit of a dispatch that has none.
fn Controller::require_commit(
  self : Controller,
  name : String,
) -> Unit raise RuntimeError {
  if self.schema.plan().find_interaction_plan(name) is Some(plan) &&
    plan.execution_mode == @core.ExecutionMode::ReadOnlyQuery {
    raise RuntimeError::Unsupported(
      "interaction '" +
      name +
      "' only reads, outside a transaction, so nothing commits and a post_commit " +
      "handler of it would never run; register_after_dispatch runs for it",
    )
  }
}

///|
/// The handlers the schema leaves to the application that are not registered.
///
/// Of the interactions without an action handler only those are named that would leave
/// nothing behind and say nothing: their row is not kept (`Ephemeral`), there is no condition
/// to answer, no handler under their name, no subject to erase, and no hook of the
/// application that could do something. Whether any other needs one its declaration does not
/// tell (`handler_closure_violations`).
fn Controller::missing_handlers(self : Controller) -> Array[MissingHandler] {
  let missing : Array[MissingHandler] = []
  let add = fn(
    kind : HandlerKind,
    name : String,
    declared_by : String,
    registered : Array[String],
  ) {
    if !missing.iter().any(it => it.kind == kind && it.name == name) {
      missing.push({
        kind,
        name,
        declared_by,
        similar: @text.similar_names(name, registered),
      })
    }
  }
  let conditions = [
    ..self.condition_handlers.keys(),
    ..self.policy_condition_handlers.keys(),
  ]
  for entry in declared_condition_handlers(self.schema) {
    let (handler, condition) = entry
    if !conditions.contains(handler) {
      add(Condition, handler, condition, conditions)
    }
  }
  let side_effects = self.side_effect_handlers.keys().collect()
  for spec in self.schema.side_effects {
    if !side_effects.contains(spec.handler_name) {
      add(SideEffect, spec.handler_name, spec.name, side_effects)
    }
  }
  if !self.hooks.has_of_application() {
    let actions = self.action_handlers.keys().collect()
    for interaction in self.schema.interactions {
      let name = interaction.name
      if interaction.action.kind != @core.ActionKind::Get &&
        interaction.persistence == @core.EventPersistence::Ephemeral &&
        interaction.auto_erase_subject is None &&
        self.schema.effective_conditions(name) is None &&
        !self.action_handlers.contains(name) &&
        !self.after_dispatch_handlers.contains(name) &&
        !self.post_commit_handlers.contains(name) {
        add(Action, name, name, actions)
      }
    }
  }
  missing
}

///|
/// The factories and callbacks of computations that the schema leaves to the application and that
/// are not there; raises `UnknownHandlerName` for a callback that is there and that nothing asks
/// for. What else is wrong with the computations is left to who comes to them.
fn Controller::missing_computations(
  self : Controller,
) -> Array[MissingHandler] raise RuntimeError {
  let _ = self.ensure_scheduler() catch {
    RuntimeError::HandlersMissing(missing~, ..) => return missing
    RuntimeError::UnknownHandlerName(..) as err => raise err
    _ => return []
  }
  []
}

///|
/// Raises `HandlersMissing` with all that `work` needs and that is not there, and with
/// `also_missing`, which the caller has found. What else is wrong with the computations is not
/// told here.
///
/// A migration asks this before it writes anything: it computes, but dispatches nothing.
pub fn Controller::require_registered(
  self : Controller,
  _cap : @kernel.Cap,
  needed_by : String,
  work : HandledWork,
  also_missing~ : Array[MissingHandler] = [],
) -> Unit raise RuntimeError {
  let missing = [
    ..also_missing,
    ..if work is Dispatch {
      self.missing_handlers()
    } else {
      []
    },
    ..self.missing_computations(),
  ]
  if !missing.is_empty() {
    raise RuntimeError::HandlersMissing(needed_by~, missing~)
  }
}

///|
/// Refuses `work` in a program that could not carry it out, whatever row it came to: something
/// the schema leaves to the application is not registered (`HandlersMissing`), the computations
/// cannot be put together, or no hook keeps what one of them leaves to a hook (`KeeperMissing`).
///
/// Every entry that writes calls this before it opens a transaction, and before it claims a row or
/// runs a handler: what the program lacks is no failure of the row.
pub fn Controller::require_ready(
  self : Controller,
  cap : @kernel.Cap,
  needed_by : String,
  work : HandledWork,
  also_missing~ : Array[MissingHandler] = [],
) -> Unit raise RuntimeError {
  let known = match self.ready_for {
    Some(Dispatch) => true
    Some(Compute) => work is Compute
    None => false
  }
  if known && !self.scheduler_dirty && also_missing.is_empty() {
    return
  }
  self.require_registered(cap, needed_by, work, also_missing~)
  let _ = self.ensure_scheduler()
  self.require_keepers()
  self.ready_for = Some(work)
}
