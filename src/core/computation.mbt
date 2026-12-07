///|
/// Record mutation event kinds emitted by storage and consumed by event-based computations & side effects.
#derive(Eq, Debug)
pub(all) enum MutationEventKind {
  Create
  Update
  Delete
  Any
}

///|
/// Execution phase ordering for event dependencies.
#derive(Eq, Debug)
pub(all) enum ComputationPhase {
  BeforeAll
  Normal
  AfterAll
}

///|
/// Freshness key strategy for cross-transaction asynchronous computation tasks.
#derive(Eq, Debug)
pub(all) enum AsyncFreshnessStrategy {
  ByRecordAndComputation
  ByComputationGlobal
  CustomKey(String)
}

///|
/// Policy for pending async tasks when their host record is deleted.
#derive(Eq, Debug)
pub(all) enum OrphanTaskPolicy {
  ParkOrphanedRecord
  DeleteOnHostDelete
}

///|
/// Declarative asynchronous execution configuration for computations that may
/// schedule cross-transaction tasks (`Q-06`).
#derive(Eq, Debug)
pub(all) struct AsyncConfig {
  task_record_name : String
  freshness_strategy : AsyncFreshnessStrategy
  max_retries : Int32
  timeout_ms : Int64?
  orphan_policy : OrphanTaskPolicy
  retention_ms : Int64?
}

///|
pub fn AsyncConfig::new(
  task_record_name~ : String = "",
  freshness_strategy~ : AsyncFreshnessStrategy = AsyncFreshnessStrategy::ByRecordAndComputation,
  max_retries~ : Int32 = 0,
  timeout_ms~ : Int64? = None,
  orphan_policy~ : OrphanTaskPolicy = OrphanTaskPolicy::ParkOrphanedRecord,
  retention_ms~ : Int64? = None,
) -> AsyncConfig {
  {
    task_record_name,
    freshness_strategy,
    max_retries,
    timeout_ms,
    orphan_policy,
    retention_ms,
  }
}

///|
/// Data dependency target kind for data-based computations.
#derive(Eq, Debug)
pub(all) enum DataDepKind {
  RecordDep(
    record_name~ : String,
    attribute_query~ : Array[String],
    match_exp~ : BoolExp?,
  )
  PropertyDep(property_path~ : String)
  DictionaryDep(dictionary_name~ : String)
}

///|
/// Named data dependency entry.
#derive(Eq, Debug)
pub(all) struct DataDepSpec {
  alias_name : String
  dep : DataDepKind
}

///|
pub fn DataDepSpec::new(alias_name : String, dep : DataDepKind) -> DataDepSpec {
  { alias_name, dep, }
}

///|
/// Named event dependency entry for event-based computations (`Transform`, `Custom`).
#derive(Eq, Debug)
pub(all) struct EventDepSpec {
  alias_name : String
  record_name : String
  mutation_type : MutationEventKind
  keys : Array[String]
  phase : ComputationPhase
}

///|
pub fn EventDepSpec::new(
  alias_name : String,
  record_name : String,
  mutation_type~ : MutationEventKind = MutationEventKind::Create,
  keys~ : Array[String] = [],
  phase~ : ComputationPhase = ComputationPhase::Normal,
) -> EventDepSpec {
  { alias_name, record_name, mutation_type, keys, phase, }
}

///|
/// State node declaration for `StateMachine`.
#derive(Eq, Debug)
pub(all) struct StateNodeSpec {
  name : String
  compute_value_name : String?
}

///|
pub fn StateNodeSpec::new(
  name : String,
  compute_value_name~ : String? = None,
) -> StateNodeSpec {
  { name, compute_value_name, }
}

///|
/// State transition edge declaration for `StateMachine`.
#derive(Eq, Debug)
pub(all) struct StateTransferSpec {
  current : String
  next : String
  trigger_record : String
  trigger_mutation : MutationEventKind
  trigger_match : BoolExp?
  trigger_keys : Array[String]
  target_id_path : String
  compute_target_name : String?
}

///|
pub fn StateTransferSpec::new(
  current~ : String,
  next~ : String,
  trigger_record~ : String,
  target_id_path~ : String,
  trigger_mutation~ : MutationEventKind = MutationEventKind::Create,
  trigger_match~ : BoolExp? = None,
  trigger_keys~ : Array[String] = [],
  compute_target_name~ : String? = None,
) -> StateTransferSpec {
  {
    current,
    next,
    trigger_record,
    trigger_mutation,
    trigger_match,
    trigger_keys,
    target_id_path,
    compute_target_name,
  }
}

///|
/// Declarative state machine specification.
#derive(Eq, Debug)
pub(all) struct StateMachineSpec {
  states : Array[StateNodeSpec]
  initial_state : String
  transfers : Array[StateTransferSpec]
}

///|
pub fn StateMachineSpec::new(
  states~ : Array[StateNodeSpec],
  initial_state~ : String,
  transfers~ : Array[StateTransferSpec],
) -> StateMachineSpec {
  { states, initial_state, transfers, }
}

///|
/// Scope dimension item for `ScopedSequence`.
#derive(Eq, Debug)
pub(all) enum ScopedSequenceScopeItem {
  ScalarScope(name~ : String, scalar_type~ : ScalarType, path~ : String)
  RefScope(name~ : String, base_entity~ : String, path~ : String)
}

///|
/// Seed initializer for `ScopedSequence` migration/takeover.
#derive(Eq, Debug)
pub(all) struct ScopedSequenceInitializer {
  record_name : String
  value_path : String
  scope_paths : Array[(String, String)]
  match_exp : BoolExp?
}

///|
/// Declarative `ScopedSequence` specification for monotonic per-scope numbering.
#derive(Eq, Debug)
pub(all) struct ScopedSequenceSpec {
  name : String
  scope : Array[ScopedSequenceScopeItem]
  match_exp : BoolExp?
  initial_value : Int64
  step : Int64
  allow_manual_value : Bool
  initialize_from : ScopedSequenceInitializer?
}

///|
pub fn ScopedSequenceSpec::new(
  name~ : String,
  scope~ : Array[ScopedSequenceScopeItem],
  match_exp~ : BoolExp? = None,
  initial_value~ : Int64 = 1L,
  step~ : Int64 = 1L,
  allow_manual_value~ : Bool = false,
  initialize_from~ : ScopedSequenceInitializer? = None,
) -> ScopedSequenceSpec {
  {
    name,
    scope,
    match_exp,
    initial_value,
    step,
    allow_manual_value,
    initialize_from,
  }
}

///|
/// Declarative `Count` computation specification (global record count or property-level relation count).
#derive(Eq, Debug)
pub(all) struct CountSpec {
  record_name : String
  property_name : String?
  match_exp : BoolExp?
  attribute_query : Array[String]
  callback_name : String?
}

///|
pub fn CountSpec::new(
  record_name~ : String,
  property_name~ : String? = None,
  match_exp~ : BoolExp? = None,
  attribute_query~ : Array[String] = [],
  callback_name~ : String? = None,
) -> CountSpec {
  { record_name, property_name, match_exp, attribute_query, callback_name, }
}

///|
/// Declarative `Summation` computation specification.
#derive(Eq, Debug)
pub(all) struct SummationSpec {
  record_name : String
  property_name : String?
  value_field : String
  match_exp : BoolExp?
  attribute_query : Array[String]
  callback_name : String?
}

///|
/// Declarative `WeightedSummation` computation specification.
#derive(Eq, Debug)
pub(all) struct WeightedSummationSpec {
  record_name : String
  property_name : String?
  weight_field : String
  value_field : String
  match_exp : BoolExp?
  attribute_query : Array[String]
  callback_name : String?
}

///|
/// Declarative `Average` computation specification.
#derive(Eq, Debug)
pub(all) struct AverageSpec {
  record_name : String
  property_name : String?
  value_field : String
  match_exp : BoolExp?
  attribute_query : Array[String]
  callback_name : String?
}

///|
/// Declarative `Every` computation specification.
#derive(Eq, Debug)
pub(all) struct EverySpec {
  record_name : String
  property_name : String?
  match_exp : BoolExp?
  attribute_query : Array[String]
  callback_name : String?
  not_empty : Bool
}

///|
/// Declarative `Any` computation specification.
#derive(Eq, Debug)
pub(all) struct AnySpec {
  record_name : String
  property_name : String?
  match_exp : BoolExp?
  attribute_query : Array[String]
  callback_name : String?
}

///|
/// Execution track for `Transform`: data-based projection or event-based creation/projection.
#derive(Eq, Debug)
pub(all) enum TransformTrack {
  DataTrack(record_name~ : String, attribute_query~ : Array[String])
  EventTrack(event_deps~ : Array[EventDepSpec])
}

///|
/// Declarative `Transform` computation specification.
#derive(Eq, Debug)
pub(all) struct TransformSpec {
  track : TransformTrack
  callback_name : String
  async_config : AsyncConfig?
}

///|
/// Declarative `RealTime` computation specification driven by an injectable clock.
#derive(Eq, Debug)
pub(all) struct RealTimeSpec {
  data_deps : Array[DataDepSpec]
  attribute_query : Array[String]
  callback_name : String
  next_recompute_name : String?
}

///|
/// Declarative `RealDictionary` computation specification.
#derive(Eq, Debug)
pub(all) struct DictionaryComputationSpec {
  dictionary_name : String
  data_deps : Array[DataDepSpec]
  callback_name : String
}

///|
/// Declarative `Custom` computation specification (supports both sync and async execution).
#derive(Eq, Debug)
pub(all) struct CustomComputationSpec {
  name : String
  data_deps : Array[DataDepSpec]
  event_deps : Array[EventDepSpec]
  attribute_query : Array[String]
  use_last_value : Bool
  async_config : AsyncConfig?
  config : Json?
}

///|
/// Complete immutable algebraic data type covering all 12 synchronous operators
/// (`Q-04`) and cross-transaction asynchronous computation configuration (`Q-06`).
#derive(Eq, Debug)
pub(all) enum ComputationSpec {
  Count(CountSpec)
  Summation(SummationSpec)
  WeightedSummation(WeightedSummationSpec)
  Average(AverageSpec)
  Every(EverySpec)
  Any(AnySpec)
  Transform(TransformSpec)
  StateMachine(StateMachineSpec)
  RealTime(RealTimeSpec)
  ScopedSequence(ScopedSequenceSpec)
  RealDictionary(DictionaryComputationSpec)
  Custom(CustomComputationSpec)
}

///|
/// Returns true if the computation operates on the event-driven track.
pub fn ComputationSpec::is_event_based(self : ComputationSpec) -> Bool {
  match self {
    StateMachine(_) | ScopedSequence(_) => true
    Transform(t) =>
      match t.track {
        EventTrack(_) => true
        DataTrack(_) => false
      }
    Custom(c) => c.event_deps.length() > 0 && c.data_deps.length() == 0
    _ => false
  }
}

///|
/// Returns the optional asynchronous execution configuration attached to this computation.
pub fn ComputationSpec::async_config(self : ComputationSpec) -> AsyncConfig? {
  match self {
    Transform(t) => t.async_config
    Custom(c) => c.async_config
    _ => None
  }
}
