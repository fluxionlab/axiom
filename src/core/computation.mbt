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
/// schedule cross-transaction tasks.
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
    attribute_query~ : ReadOnlyArray[String],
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
  keys : ReadOnlyArray[String]
  phase : ComputationPhase
  interaction_names : ReadOnlyArray[String]
}

///|
pub fn EventDepSpec::new(
  alias_name : String,
  record_name : String,
  mutation_type~ : MutationEventKind = MutationEventKind::Create,
  keys~ : ArrayView[String] = [],
  phase~ : ComputationPhase = ComputationPhase::Normal,
  interaction_names~ : ArrayView[String] = [],
) -> EventDepSpec {
  {
    alias_name,
    record_name,
    mutation_type,
    keys: ReadOnlyArray::from_array(keys),
    phase,
    interaction_names: ReadOnlyArray::from_array(interaction_names),
  }
}

///|
/// Convenience constructor subscribing exclusively to the named interactions on
/// `_InteractionEvent_` (`Create` mutation) without triggering wildcard routing.
pub fn EventDepSpec::for_interactions(
  alias_name : String,
  interaction_names : ArrayView[String],
  keys~ : ArrayView[String] = [],
  phase~ : ComputationPhase = ComputationPhase::Normal,
) -> EventDepSpec {
  {
    alias_name,
    record_name: interaction_event_entity_name,
    mutation_type: MutationEventKind::Create,
    keys: ReadOnlyArray::from_array(keys),
    phase,
    interaction_names: ReadOnlyArray::from_array(interaction_names),
  }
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
  trigger_keys : ReadOnlyArray[String]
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
  trigger_keys~ : ArrayView[String] = [],
  compute_target_name~ : String? = None,
) -> StateTransferSpec {
  {
    current,
    next,
    trigger_record,
    trigger_mutation,
    trigger_match,
    trigger_keys: ReadOnlyArray::from_array(trigger_keys),
    target_id_path,
    compute_target_name,
  }
}

///|
/// Declarative state machine specification.
#derive(Eq, Debug)
pub(all) struct StateMachineSpec {
  states : ReadOnlyArray[StateNodeSpec]
  initial_state : String
  transfers : ReadOnlyArray[StateTransferSpec]
}

///|
pub fn StateMachineSpec::new(
  states~ : ArrayView[StateNodeSpec],
  initial_state~ : String,
  transfers~ : ArrayView[StateTransferSpec],
) -> StateMachineSpec {
  {
    states: ReadOnlyArray::from_array(states),
    initial_state,
    transfers: ReadOnlyArray::from_array(transfers),
  }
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
  scope_paths : ReadOnlyArray[(String, String)]
  match_exp : BoolExp?
}

///|
pub fn ScopedSequenceInitializer::new(
  record_name~ : String,
  value_path~ : String,
  scope_paths~ : ArrayView[(String, String)] = [],
  match_exp~ : BoolExp? = None,
) -> ScopedSequenceInitializer {
  {
    record_name,
    value_path,
    scope_paths: ReadOnlyArray::from_array(scope_paths),
    match_exp,
  }
}

///|
/// Declarative `ScopedSequence` specification for monotonic per-scope numbering.
#derive(Eq, Debug)
pub(all) struct ScopedSequenceSpec {
  name : String
  scope : ReadOnlyArray[ScopedSequenceScopeItem]
  match_exp : BoolExp?
  initial_value : Int64
  step : Int64
  allow_manual_value : Bool
  initialize_from : ScopedSequenceInitializer?
}

///|
pub fn ScopedSequenceSpec::new(
  name~ : String,
  scope~ : ArrayView[ScopedSequenceScopeItem],
  match_exp~ : BoolExp? = None,
  initial_value~ : Int64 = 1L,
  step~ : Int64 = 1L,
  allow_manual_value~ : Bool = false,
  initialize_from~ : ScopedSequenceInitializer? = None,
) -> ScopedSequenceSpec {
  {
    name,
    scope: ReadOnlyArray::from_array(scope),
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
  attribute_query : ReadOnlyArray[String]
  callback_name : String?
}

///|
pub fn CountSpec::new(
  record_name~ : String,
  property_name~ : String? = None,
  match_exp~ : BoolExp? = None,
  attribute_query~ : ArrayView[String] = [],
  callback_name~ : String? = None,
) -> CountSpec {
  {
    record_name,
    property_name,
    match_exp,
    attribute_query: ReadOnlyArray::from_array(attribute_query),
    callback_name,
  }
}

///|
/// Traversal direction along a physical `Relation` in `JoinKeySpec`.
#derive(Eq, Debug)
pub(all) enum JoinDirection {
  FromSource
  FromTarget
}

///|
/// Single attribute equi-join pair aligning a host property to a source property.
#derive(Eq, Debug)
pub(all) struct KeyEquiJoinPair {
  host_property : String
  source_property : String
}

///|
pub fn KeyEquiJoinPair::new(
  host_property~ : String,
  source_property~ : String,
) -> KeyEquiJoinPair {
  { host_property, source_property, }
}

///|
/// Logical join key decoupling keyed group-by aggregations and lookups from physical `Relation`s.
#derive(Eq, Debug)
pub(all) enum JoinKeySpec {
  RelationPath(relation_name~ : String, direction~ : JoinDirection)
  KeyEquiJoin(pairs~ : ReadOnlyArray[KeyEquiJoinPair])
}

///|
pub fn JoinKeySpec::relation_path(
  relation_name : String,
  direction~ : JoinDirection = JoinDirection::FromSource,
) -> JoinKeySpec {
  JoinKeySpec::RelationPath(relation_name~, direction~)
}

///|
pub fn JoinKeySpec::equi_join(
  pairs : ArrayView[KeyEquiJoinPair],
) -> JoinKeySpec {
  JoinKeySpec::KeyEquiJoin(pairs=ReadOnlyArray::from_array(pairs))
}

///|
/// Declarative `Summation` computation specification.
#derive(Eq, Debug)
pub(all) struct SummationSpec {
  record_name : String
  property_name : String?
  value_field : String
  match_exp : BoolExp?
  attribute_query : ReadOnlyArray[String]
  callback_name : String?
}

///|
pub fn SummationSpec::new(
  record_name~ : String,
  value_field~ : String,
  property_name~ : String? = None,
  match_exp~ : BoolExp? = None,
  attribute_query~ : ArrayView[String] = [],
  callback_name~ : String? = None,
) -> SummationSpec {
  {
    record_name,
    property_name,
    value_field,
    match_exp,
    attribute_query: ReadOnlyArray::from_array(attribute_query),
    callback_name,
  }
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
  attribute_query : ReadOnlyArray[String]
  callback_name : String?
}

///|
pub fn WeightedSummationSpec::new(
  record_name~ : String,
  weight_field~ : String,
  value_field~ : String,
  property_name~ : String? = None,
  match_exp~ : BoolExp? = None,
  attribute_query~ : ArrayView[String] = [],
  callback_name~ : String? = None,
) -> WeightedSummationSpec {
  {
    record_name,
    property_name,
    weight_field,
    value_field,
    match_exp,
    attribute_query: ReadOnlyArray::from_array(attribute_query),
    callback_name,
  }
}

///|
/// Declarative `Average` computation specification.
#derive(Eq, Debug)
pub(all) struct AverageSpec {
  record_name : String
  property_name : String?
  value_field : String
  match_exp : BoolExp?
  attribute_query : ReadOnlyArray[String]
  callback_name : String?
}

///|
pub fn AverageSpec::new(
  record_name~ : String,
  value_field~ : String,
  property_name~ : String? = None,
  match_exp~ : BoolExp? = None,
  attribute_query~ : ArrayView[String] = [],
  callback_name~ : String? = None,
) -> AverageSpec {
  {
    record_name,
    property_name,
    value_field,
    match_exp,
    attribute_query: ReadOnlyArray::from_array(attribute_query),
    callback_name,
  }
}

///|
/// Declarative `Every` computation specification.
#derive(Eq, Debug)
pub(all) struct EverySpec {
  record_name : String
  property_name : String?
  match_exp : BoolExp?
  attribute_query : ReadOnlyArray[String]
  callback_name : String?
  not_empty : Bool
}

///|
pub fn EverySpec::new(
  record_name~ : String,
  property_name~ : String? = None,
  match_exp~ : BoolExp? = None,
  attribute_query~ : ArrayView[String] = [],
  callback_name~ : String? = None,
  not_empty~ : Bool = false,
) -> EverySpec {
  {
    record_name,
    property_name,
    match_exp,
    attribute_query: ReadOnlyArray::from_array(attribute_query),
    callback_name,
    not_empty,
  }
}

///|
/// Declarative `Any` computation specification.
#derive(Eq, Debug)
pub(all) struct AnySpec {
  record_name : String
  property_name : String?
  match_exp : BoolExp?
  attribute_query : ReadOnlyArray[String]
  callback_name : String?
}

///|
pub fn AnySpec::new(
  record_name~ : String,
  property_name~ : String? = None,
  match_exp~ : BoolExp? = None,
  attribute_query~ : ArrayView[String] = [],
  callback_name~ : String? = None,
) -> AnySpec {
  {
    record_name,
    property_name,
    match_exp,
    attribute_query: ReadOnlyArray::from_array(attribute_query),
    callback_name,
  }
}

///|
/// Execution track for `Transform`: data-based projection or event-based creation/projection.
#derive(Eq, Debug)
pub(all) enum TransformTrack {
  DataTrack(record_name~ : String, attribute_query~ : ReadOnlyArray[String])
  EventTrack(event_deps~ : ReadOnlyArray[EventDepSpec])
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
pub fn TransformSpec::new(
  track~ : TransformTrack,
  callback_name~ : String,
  async_config~ : AsyncConfig? = None,
) -> TransformSpec {
  { track, callback_name, async_config, }
}

///|
/// Declarative `RealTime` computation specification driven by an injectable clock.
#derive(Eq, Debug)
pub(all) struct RealTimeSpec {
  data_deps : ReadOnlyArray[DataDepSpec]
  attribute_query : ReadOnlyArray[String]
  callback_name : String
  next_recompute_name : String?
}

///|
pub fn RealTimeSpec::new(
  callback_name~ : String,
  data_deps~ : ArrayView[DataDepSpec] = [],
  attribute_query~ : ArrayView[String] = [],
  next_recompute_name~ : String? = None,
) -> RealTimeSpec {
  {
    data_deps: ReadOnlyArray::from_array(data_deps),
    attribute_query: ReadOnlyArray::from_array(attribute_query),
    callback_name,
    next_recompute_name,
  }
}

///|
/// Declarative `RealDictionary` computation specification.
#derive(Eq, Debug)
pub(all) struct DictionaryComputationSpec {
  dictionary_name : String
  data_deps : ReadOnlyArray[DataDepSpec]
  callback_name : String
}

///|
pub fn DictionaryComputationSpec::new(
  dictionary_name~ : String,
  callback_name~ : String,
  data_deps~ : ArrayView[DataDepSpec] = [],
) -> DictionaryComputationSpec {
  {
    dictionary_name,
    data_deps: ReadOnlyArray::from_array(data_deps),
    callback_name,
  }
}

///|
/// Declarative `Custom` computation specification (supports both sync and async execution).
#derive(Eq, Debug)
pub(all) struct CustomComputationSpec {
  name : String
  data_deps : ReadOnlyArray[DataDepSpec]
  event_deps : ReadOnlyArray[EventDepSpec]
  attribute_query : ReadOnlyArray[String]
  use_last_value : Bool
  async_config : AsyncConfig?
  config : JsonLiteral?
}

///|
pub fn CustomComputationSpec::new(
  name~ : String,
  data_deps~ : ArrayView[DataDepSpec] = [],
  event_deps~ : ArrayView[EventDepSpec] = [],
  attribute_query~ : ArrayView[String] = [],
  use_last_value~ : Bool = false,
  async_config~ : AsyncConfig? = None,
  config~ : Json? = None,
) -> CustomComputationSpec {
  {
    name,
    data_deps: ReadOnlyArray::from_array(data_deps),
    event_deps: ReadOnlyArray::from_array(event_deps),
    attribute_query: ReadOnlyArray::from_array(attribute_query),
    use_last_value,
    async_config,
    config: config.map(JsonLiteral::new),
  }
}

///|
/// Declarative semilattice minimum (`Min`) aggregation specification.
#derive(Eq, Debug)
pub(all) struct MinSpec {
  record_name : String
  property_name : String?
  join_key : JoinKeySpec?
  value_field : String
  match_exp : BoolExp?
  attribute_query : ReadOnlyArray[String]
  version : String?
}

///|
pub fn MinSpec::new(
  record_name~ : String,
  value_field~ : String,
  property_name~ : String? = None,
  join_key~ : JoinKeySpec? = None,
  match_exp~ : BoolExp? = None,
  attribute_query~ : ArrayView[String] = [],
  version~ : String? = None,
) -> MinSpec {
  {
    record_name,
    property_name,
    join_key,
    value_field,
    match_exp,
    attribute_query: ReadOnlyArray::from_array(attribute_query),
    version,
  }
}

///|
/// Declarative semilattice maximum (`Max`) aggregation specification.
#derive(Eq, Debug)
pub(all) struct MaxSpec {
  record_name : String
  property_name : String?
  join_key : JoinKeySpec?
  value_field : String
  match_exp : BoolExp?
  attribute_query : ReadOnlyArray[String]
  version : String?
}

///|
pub fn MaxSpec::new(
  record_name~ : String,
  value_field~ : String,
  property_name~ : String? = None,
  join_key~ : JoinKeySpec? = None,
  match_exp~ : BoolExp? = None,
  attribute_query~ : ArrayView[String] = [],
  version~ : String? = None,
) -> MaxSpec {
  {
    record_name,
    property_name,
    join_key,
    value_field,
    match_exp,
    attribute_query: ReadOnlyArray::from_array(attribute_query),
    version,
  }
}

///|
/// Declarative `LatestBy` aggregation selecting `value_field` from the row maximizing `order_field`.
#derive(Eq, Debug)
pub(all) struct LatestBySpec {
  record_name : String
  property_name : String?
  join_key : JoinKeySpec?
  order_field : String
  value_field : String
  tie_breaker_field : String?
  match_exp : BoolExp?
  attribute_query : ReadOnlyArray[String]
  version : String?
}

///|
pub fn LatestBySpec::new(
  record_name~ : String,
  order_field~ : String,
  value_field~ : String,
  property_name~ : String? = None,
  join_key~ : JoinKeySpec? = None,
  tie_breaker_field~ : String? = None,
  match_exp~ : BoolExp? = None,
  attribute_query~ : ArrayView[String] = [],
  version~ : String? = None,
) -> LatestBySpec {
  {
    record_name,
    property_name,
    join_key,
    order_field,
    value_field,
    tie_breaker_field,
    match_exp,
    attribute_query: ReadOnlyArray::from_array(attribute_query),
    version,
  }
}

///|
/// Single target-to-host column mapping inside a `LookupSpec`.
#derive(Eq, Debug)
pub(all) struct LookupProjectionField {
  host_property : String
  target_property : String
  default_value : JsonLiteral?
}

///|
pub fn LookupProjectionField::new(
  host_property~ : String,
  target_property~ : String,
  default_value~ : Json? = None,
) -> LookupProjectionField {
  {
    host_property,
    target_property,
    default_value: default_value.map(JsonLiteral::new),
  }
}

///|
/// Cross-entity pointer/foreign-key dereference projecting 1..K fields onto a host record.
#derive(Eq, Debug)
pub(all) struct LookupSpec {
  pointer_property : String
  target_entity : String
  target_key : String
  projections : ReadOnlyArray[LookupProjectionField]
  join_key : JoinKeySpec?
  version : String?
}

///|
pub fn LookupSpec::new(
  pointer_property~ : String,
  target_entity~ : String,
  projections~ : ArrayView[LookupProjectionField],
  target_key~ : String = "id",
  join_key~ : JoinKeySpec? = None,
  version~ : String? = None,
) -> LookupSpec {
  {
    pointer_property,
    target_entity,
    target_key,
    projections: ReadOnlyArray::from_array(projections),
    join_key,
    version,
  }
}

///|
/// Returns the list of host property names owned by this `LookupSpec`.
pub fn LookupSpec::owned_properties(self : LookupSpec) -> Array[String] {
  [
    for p in self.projections => p.host_property
  ]
}

///|
/// Single driving source entry inside a multi-source `KeyedProjectionSpec`.
#derive(Eq, Debug)
pub(all) struct KeyedProjectionSourceSpec {
  alias_name : String
  record_name : String
  attribute_query : ReadOnlyArray[String]
  match_exp : BoolExp?
}

///|
pub fn KeyedProjectionSourceSpec::new(
  alias_name~ : String,
  record_name~ : String,
  attribute_query~ : ArrayView[String] = [],
  match_exp~ : BoolExp? = None,
) -> KeyedProjectionSourceSpec {
  {
    alias_name,
    record_name,
    attribute_query: ReadOnlyArray::from_array(attribute_query),
    match_exp,
  }
}

///|
/// Natural-key identity data projection view supporting single-source and multi-source fan-in.
#derive(Eq, Debug)
pub(all) struct KeyedProjectionSpec {
  sources : ReadOnlyArray[KeyedProjectionSourceSpec]
  key_properties : ReadOnlyArray[String]
  callback_name : String
  data_deps : ReadOnlyArray[DataDepSpec]
  async_config : AsyncConfig?
  version : String?
}

///|
pub fn KeyedProjectionSpec::new(
  sources~ : ArrayView[KeyedProjectionSourceSpec],
  key_properties~ : ArrayView[String],
  callback_name~ : String,
  data_deps~ : ArrayView[DataDepSpec] = [],
  async_config~ : AsyncConfig? = None,
  version~ : String? = None,
) -> KeyedProjectionSpec {
  {
    sources: ReadOnlyArray::from_array(sources),
    key_properties: ReadOnlyArray::from_array(key_properties),
    callback_name,
    data_deps: ReadOnlyArray::from_array(data_deps),
    async_config,
    version,
  }
}

///|
/// Convenience constructor for a single-source `KeyedProjectionSpec`.
pub fn KeyedProjectionSpec::single_source(
  record_name~ : String,
  key_properties~ : ArrayView[String],
  callback_name~ : String,
  attribute_query~ : ArrayView[String] = [],
  match_exp~ : BoolExp? = None,
  data_deps~ : ArrayView[DataDepSpec] = [],
  async_config~ : AsyncConfig? = None,
  version~ : String? = None,
) -> KeyedProjectionSpec {
  KeyedProjectionSpec::new(
    sources=[
      KeyedProjectionSourceSpec::new(
        alias_name="source",
        record_name~,
        attribute_query~,
        match_exp~,
      ),
    ],
    key_properties~,
    callback_name~,
    data_deps~,
    async_config~,
    version~,
  )
}

///|
/// Optimistic CAS conflict handling policy for `RecordStateMachineSpec`.
#derive(Eq, Debug)
pub(all) enum CasConflictPolicy {
  FailWithConflict
  IgnoreStale
}

///|
/// Per-transfer optimistic CAS guard mode for a `RecordStateTransferSpec` edge.
///
/// - `Inherit`: inherits the parent `RecordStateMachineSpec`'s `expected_version_path`
///   or `expected_fence_path` (fail-closed when configured, host snapshot CAS when `None`).
/// - `RequirePath(String)`: extracts the expected integer guard from the given dotted
///   event path on this edge (fail-closed, overriding the parent path).
/// - `HostSnapshot`: explicitly exempts this edge from extracting an external CAS token
///   from the trigger event and performs SQL `WHERE` CAS against the pre-read host record
///   snapshot instead.
#derive(Eq, Debug)
pub(all) enum TransferCasGuard {
  Inherit
  RequirePath(String)
  HostSnapshot
}

///|
/// Multi-column atomic state transition edge for `RecordStateMachineSpec`.
#derive(Eq, Debug)
pub(all) struct RecordStateTransferSpec {
  current : String
  from_states : ReadOnlyArray[String]
  next : String
  trigger_record : String
  trigger_mutation : MutationEventKind
  trigger_match : BoolExp?
  host_match : BoolExp?
  trigger_keys : ReadOnlyArray[String]
  target_id_path : String
  compute_target_name : String?
  compute_patch_name : String?
  patch_fields : ReadOnlyArray[FieldPatchSpec]
  version_guard : TransferCasGuard
  fence_guard : TransferCasGuard
}

///|
pub fn RecordStateTransferSpec::new(
  current~ : String,
  next~ : String,
  trigger_record~ : String,
  target_id_path~ : String,
  from_states~ : ArrayView[String] = [],
  trigger_mutation~ : MutationEventKind = MutationEventKind::Create,
  trigger_match~ : BoolExp? = None,
  host_match~ : BoolExp? = None,
  trigger_keys~ : ArrayView[String] = [],
  compute_target_name~ : String? = None,
  compute_patch_name~ : String? = None,
  patch_fields~ : ArrayView[FieldPatchSpec] = [],
  version_guard~ : TransferCasGuard = TransferCasGuard::Inherit,
  fence_guard~ : TransferCasGuard = TransferCasGuard::Inherit,
) -> RecordStateTransferSpec {
  {
    current,
    from_states: ReadOnlyArray::from_array(from_states),
    next,
    trigger_record,
    trigger_mutation,
    trigger_match,
    host_match,
    trigger_keys: ReadOnlyArray::from_array(trigger_keys),
    target_id_path,
    compute_target_name,
    compute_patch_name,
    patch_fields: ReadOnlyArray::from_array(patch_fields),
    version_guard,
    fence_guard,
  }
}

///|
/// Constructs a multi-source `RecordStateTransferSpec` transitioning from any state in
/// `from_states` to `next` when both the event trigger and optional `host_match` hold.
pub fn RecordStateTransferSpec::from_many(
  from_states~ : ArrayView[String],
  next~ : String,
  trigger_record~ : String,
  target_id_path~ : String,
  trigger_mutation~ : MutationEventKind = MutationEventKind::Create,
  trigger_match~ : BoolExp? = None,
  host_match~ : BoolExp? = None,
  trigger_keys~ : ArrayView[String] = [],
  compute_target_name~ : String? = None,
  compute_patch_name~ : String? = None,
  patch_fields~ : ArrayView[FieldPatchSpec] = [],
  version_guard~ : TransferCasGuard = TransferCasGuard::Inherit,
  fence_guard~ : TransferCasGuard = TransferCasGuard::Inherit,
) -> RecordStateTransferSpec {
  let current = if from_states.length() > 0 { from_states[0] } else { "" }
  {
    current,
    from_states: ReadOnlyArray::from_array(from_states),
    next,
    trigger_record,
    trigger_mutation,
    trigger_match,
    host_match,
    trigger_keys: ReadOnlyArray::from_array(trigger_keys),
    target_id_path,
    compute_target_name,
    compute_patch_name,
    patch_fields: ReadOnlyArray::from_array(patch_fields),
    version_guard,
    fence_guard,
  }
}

///|
/// Returns the deduplicated list of source states for this transfer edge.
/// When `from_states` is non-empty, returns its unique elements in declaration order;
/// otherwise falls back to `[current]` (when non-empty).
pub fn RecordStateTransferSpec::source_states(
  self : RecordStateTransferSpec,
) -> Array[String] {
  let out : Array[String] = []
  if self.from_states.length() > 0 {
    for st in self.from_states {
      if st.length() > 0 && !out.contains(st) {
        out.push(st)
      }
    }
  } else if self.current.length() > 0 {
    out.push(self.current)
  }
  out
}

///|
/// Record-level multi-column atomic state machine with built-in SQL state/version/fence CAS.
#derive(Eq, Debug)
pub(all) struct RecordStateMachineSpec {
  state_property : String
  owned_properties : ReadOnlyArray[String]
  states : ReadOnlyArray[StateNodeSpec]
  initial_state : String
  initial_state_rules : ReadOnlyArray[(BoolExp, String)]
  transfers : ReadOnlyArray[RecordStateTransferSpec]
  target_lookup_key : String?
  version_property : String?
  expected_version_path : String?
  fence_property : String?
  expected_fence_path : String?
  cas_conflict_policy : CasConflictPolicy
  version : String?
  allow_implicit_cas_paths : Bool
}

///|
pub fn RecordStateMachineSpec::new(
  state_property~ : String,
  states~ : ArrayView[StateNodeSpec],
  initial_state~ : String,
  transfers~ : ArrayView[RecordStateTransferSpec],
  initial_state_rules~ : ArrayView[(BoolExp, String)] = [],
  owned_properties~ : ArrayView[String] = [],
  target_lookup_key~ : String? = None,
  version_property~ : String? = None,
  expected_version_path~ : String? = None,
  fence_property~ : String? = None,
  expected_fence_path~ : String? = None,
  cas_conflict_policy~ : CasConflictPolicy = CasConflictPolicy::FailWithConflict,
  version~ : String? = None,
  allow_implicit_cas_paths~ : Bool = false,
) -> RecordStateMachineSpec {
  {
    state_property,
    owned_properties: ReadOnlyArray::from_array(owned_properties),
    states: ReadOnlyArray::from_array(states),
    initial_state,
    initial_state_rules: ReadOnlyArray::from_array(initial_state_rules),
    transfers: ReadOnlyArray::from_array(transfers),
    target_lookup_key,
    version_property,
    expected_version_path,
    fence_property,
    expected_fence_path,
    cas_conflict_policy,
    version,
    allow_implicit_cas_paths,
  }
}

///|
/// Returns all host properties governed by this `RecordStateMachineSpec`
/// (`state_property`, `owned_properties`, and optional `version_property`, deduplicated).
pub fn RecordStateMachineSpec::all_owned_properties(
  self : RecordStateMachineSpec,
) -> Array[String] {
  let out : Array[String] = []
  let seen : Map[String, Bool] = Map([])
  let add = fn(name : String) -> Unit {
    if !seen.contains(name) {
      seen[name] = true
      out.push(name)
    }
  }
  add(self.state_property)
  for p in self.owned_properties {
    add(p)
  }
  match self.version_property {
    Some(vp) => add(vp)
    None => ()
  }
  out
}

///|
/// Returns `true` when `state_property` of this `RecordStateMachineSpec` is
/// guaranteed to be atomically materialized at insert time (not the read-only
/// `fence_property`, and neither `initial_state` nor any `initial_state_rules`
/// target node declares a custom `compute_value_name` callback).
pub fn RecordStateMachineSpec::is_state_insert_materializable(
  self : RecordStateMachineSpec,
) -> Bool {
  match self.fence_property {
    Some(fp) if fp == self.state_property => return false
    _ => ()
  }
  let initial_targets : Array[String] = [self.initial_state]
  for rule in self.initial_state_rules {
    if !initial_targets.contains(rule.1) {
      initial_targets.push(rule.1)
    }
  }
  for st in self.states {
    if initial_targets.contains(st.name) && st.compute_value_name is Some(_) {
      return false
    }
  }
  true
}

///|
/// Complete immutable algebraic data type covering all Axiom v1 & v2 synchronous operators
/// and cross-transaction asynchronous computation configuration.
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
  Min(MinSpec)
  Max(MaxSpec)
  LatestBy(LatestBySpec)
  Lookup(LookupSpec)
  KeyedProjection(KeyedProjectionSpec)
  RecordStateMachine(RecordStateMachineSpec)
}

///|
/// Returns true if the computation operates on the event-driven track.
pub fn ComputationSpec::is_event_based(self : ComputationSpec) -> Bool {
  match self {
    StateMachine(_) | RecordStateMachine(_) | ScopedSequence(_) => true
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
    KeyedProjection(k) => k.async_config
    _ => None
  }
}

///|
/// The name of the kind of computation this declares.
pub fn ComputationSpec::kind_key(self : ComputationSpec) -> String {
  match self {
    Count(_) => "Count"
    Summation(_) => "Summation"
    WeightedSummation(_) => "WeightedSummation"
    Average(_) => "Average"
    Every(_) => "Every"
    Any(_) => "Any"
    Transform(_) => "Transform"
    StateMachine(_) => "StateMachine"
    RealTime(_) => "RealTime"
    ScopedSequence(_) => "ScopedSequence"
    RealDictionary(_) => "RealDictionary"
    Custom(_) => "Custom"
    Min(_) => "Min"
    Max(_) => "Max"
    LatestBy(_) => "LatestBy"
    Lookup(_) => "Lookup"
    KeyedProjection(_) => "KeyedProjection"
    RecordStateMachine(_) => "RecordStateMachine"
  }
}
