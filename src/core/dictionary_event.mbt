///|
/// Global key-value state dictionary declaration (`RealDictionary`).
/// Dictionary values use built-in logical scalar types stored in the framework dictionary table.
/// A `Schema` compiled from it shares the arrays in it: do not change them afterwards.
#derive(Eq, Debug)
pub(all) struct RealDictionary {
  name : String
  scalar_type : ScalarType
  collection : Bool
  default_value : DefaultValueSpec?
  computation : ComputationSpec?
  computation_version : String?
}

///|
pub fn RealDictionary::new(
  name : String,
  scalar_type : ScalarType,
  collection~ : Bool = false,
  default_value~ : DefaultValueSpec? = None,
  computation~ : ComputationSpec? = None,
  computation_version~ : String? = None,
) -> RealDictionary {
  {
    name,
    scalar_type,
    collection,
    default_value,
    computation,
    computation_version,
  }
}

///|
/// Idempotency ledger namespace scope for `EventSource` and `Interaction`.
#derive(Eq, Debug)
pub(all) enum IdempotencyScope {
  EventSourceScope
  InteractionScope
  CustomScope(String)
}

///|
/// Declarative idempotency key configuration.
#derive(Eq, Debug)
pub(all) struct IdempotencySpec {
  key_path : String
  scope : IdempotencyScope
}

///|
pub fn IdempotencySpec::new(
  key_path : String,
  scope~ : IdempotencyScope = IdempotencyScope::EventSourceScope,
) -> IdempotencySpec {
  { key_path, scope, }
}

///|
/// Immutable declarative event source abstraction mapping dispatch events to an event entity.
#derive(Eq, Debug)
pub(all) struct EventSource {
  name : String
  entity_name : String
  idempotency : IdempotencySpec?
  idempotency_interaction_key : String?
  persistence : EventPersistence
}

///|
pub fn EventSource::new(
  name : String,
  entity_name : String,
  idempotency~ : IdempotencySpec? = None,
  idempotency_interaction_key~ : String? = None,
  persistence~ : EventPersistence = EventPersistence::Auto,
) -> EventSource {
  { name, entity_name, idempotency, idempotency_interaction_key, persistence, }
}

///|
/// Declarative post-commit record mutation side-effect subscription.
/// Side effects execute strictly after transaction commit with independent failure recording.
#derive(Eq, Debug)
pub(all) struct RecordMutationSideEffect {
  name : String
  record_name : String
  mutation_types : Array[MutationEventKind]
  handler_name : String
}

///|
pub fn RecordMutationSideEffect::new(
  name~ : String,
  record_name~ : String,
  handler_name~ : String,
  mutation_types~ : Array[MutationEventKind] = [MutationEventKind::Any],
) -> RecordMutationSideEffect {
  { name, record_name, mutation_types, handler_name, }
}
