// Unified top-level `@axiom` facade re-exporting the public API surface of all
// seven active `fluxionlab/axiom/*` subpackages.

///|
/// Core declarative schema, entity, property, relation, constraint, computation,
/// and interaction model (`fluxionlab/axiom/core`).
pub using @core {
  type DecimalError,
  type SchemaError,
  type Action,
  type ActionKind,
  type AdmissionLockMode,
  type AdmissionSnapshot,
  type AnySpec,
  type AsyncConfig,
  type AsyncFreshnessStrategy,
  type AutoEraseMode,
  type AutoEraseSubjectSpec,
  type AverageSpec,
  type BindingTarget,
  type BoolExp,
  type Cardinality,
  type CasConflictPolicy,
  type CheckConstraint,
  type CompileOptions,
  type CompiledSchemaPlan,
  type ComputationBinding,
  type ComputationPhase,
  type ComputationRoutingPlan,
  type ComputationSpec,
  type Condition,
  type Conditions,
  type CountSpec,
  type CustomComputationSpec,
  type CustomPropertyTypeDesc,
  type Data,
  type DataDepKind,
  type DataDepSpec,
  type DataPolicy,
  type DecimalValue,
  type DefaultValueSpec,
  type DictionaryComputationSpec,
  type Entity,
  type EntityIdentity,
  type EntityRetention,
  type EventDepSpec,
  type EventPersistence,
  type EventSource,
  type EventSourceExecutionPlan,
  type EverySpec,
  type ExecutionIsolation,
  type ExecutionMode,
  type ExternalBlobColumn,
  type ExternalProcessSpec,
  type FieldPatchExpr,
  type FieldPatchSpec,
  type FieldSensitivity,
  type FilteredEntitySpec,
  type FilteredRelationSpec,
  type HierarchyDirection,
  type IdempotencyScope,
  type IdempotencySpec,
  type IndexMethod,
  type IndexSpec,
  type InferredIndexSpec,
  type Interaction,
  type InteractionExecutionPlan,
  type InteractionVisibility,
  type JoinDirection,
  type JoinKeySpec,
  type KeyEquiJoinPair,
  type KeyedProjectionSourceSpec,
  type KeyedProjectionSpec,
  type LatestBySpec,
  type LookupProjectionField,
  type LookupSpec,
  type MatchAtom,
  type MatchOp,
  type MaxSpec,
  type MergedEntitySpec,
  type MergedRelationSpec,
  type MinSpec,
  type MutationEventKind,
  type NonNullConstraint,
  type OrphanTaskPolicy,
  type OutboxSpec,
  type Payload,
  type PayloadItem,
  type PayloadItemType,
  type PiiFieldBinding,
  type PolicyBinding,
  type Property,
  type PropertyKind,
  type ReadConsistency,
  type RealDictionary,
  type RealTimeSpec,
  type RecordAnalysisPlan,
  type RecordGuardSpec,
  type RecordMutationSideEffect,
  type RecordMutationWatch,
  type RecordStateMachineSpec,
  type RecordStateTransferSpec,
  type Relation,
  type RetentionTtl,
  type ScalarBinaryOp,
  type ScalarCompareOp,
  type ScalarExpr,
  type ScalarType,
  type ScheduledTriggerSpec,
  type Schema,
  type SchemaModule,
  type ScopedSequenceInitializer,
  type ScopedSequenceScopeItem,
  type ScopedSequenceSpec,
  type StateMachineSpec,
  type StateNodeSpec,
  type StateTransferSpec,
  type StorageMode,
  type SummationSpec,
  type TransferCasGuard,
  type TransformSpec,
  type TransformTrack,
  type UniqueConstraint,
  type VectorMetric,
  type WeightedSummationSpec,
  canonical_json_stringify,
  extract_constrained_interaction_names,
  hard_deletion_property_name,
  interaction_event_entity_name,
  is_reserved_property_type_name,
  is_valid_dotted_path,
  is_valid_identifier,
  is_valid_namespaced_identifier,
  sha256_canonical_json,
  sha256_hex,
}

///|
/// Unified SQLite & PostgreSQL database driver abstraction (`fluxionlab/axiom/driver`).
pub using @driver {
  type DriverError,
  type Dialect,
  type DriverCapability,
  type ExecResult,
  type IsolationLevel,
  type PostgresDriver,
  type SqlRow,
  type SqlValue,
  type SqliteDriver,
  trait AdvisoryLockHandle,
  trait DatabaseDriver,
  trait TransactionConn,
  current_time_ms,
  get_env,
  test_pg_base_url,
  test_pg_wt_hash,
  validate_test_pg_url,
  with_isolated_pg_db,
}

///|
/// Entity-Relation SQL compiler, queries, constraints, and view storage (`fluxionlab/axiom/storage`).
pub using @storage {
  type StorageError,
  type AggregateMetric,
  type AggregateOp,
  type AggregateRequest,
  type AggregateRow,
  type AtomicTarget,
  type AttributeQuery,
  type CasUpdateOutcome,
  type ColumnLogicalKind,
  type ColumnMapping,
  type CompiledCustomMatch,
  type DecimalJsonMode,
  type DispatchIdempotencyClaimOutcome,
  type DispatchIdempotencyRow,
  type DispatchIdempotencyState,
  type DistanceMetric,
  type ERStorage,
  type EntityMapping,
  type EntityToTableMap,
  type EquiJoinLookupSpec,
  type ExternalBlobDescriptor,
  type ExternalBlobReadError,
  type FieldRefOp,
  type HavingExp,
  type HnswIterativeScan,
  type HydratedNode,
  type HydratedNodeLinks,
  type HydratedRelation,
  type IdentityMapping,
  type InMemoryBlobStore,
  type Int64JsonMode,
  type JsonDecodeOptions,
  type ManagedConstraintKind,
  type ManagedConstraintObjectType,
  type ManagedConstraintSpec,
  type ManagedIndexSource,
  type ManagedIndexSpec,
  type MatchExp,
  type MergedInputMapping,
  type Modifier,
  type NestedRelationQueryNode,
  type NestedWriteNode,
  type NullsOrder,
  type OrderBy,
  type OrderByExpr,
  type PageRequest,
  type PageResult,
  type PropertyTypeCodec,
  type PropertyTypeMatchContext,
  type PropertyTypeRegistry,
  type Record,
  type RecordJsonEncodeOptions,
  type RecordMutationEvent,
  type RelatedRecord,
  type RelationDirection,
  type RelationEndpoint,
  type RelationLayout,
  type RelationMapping,
  type RelationQuery,
  type RelationWriteOp,
  type RowLockMode,
  type SchemaDialect,
  type SortDirection,
  type UpdateOldRecordPolicy,
  type UpsertOutcome,
  type ViewDepPath,
  type ViewKind,
  type ViewMapping,
  type WriteWithRelations,
  trait ExternalBlobStore,
  bool_exp_to_match_exp,
  check_decimal_dialect_support,
  compile_check_constraint_ddl,
  compile_managed_constraint_ddl,
  compile_managed_index_ddl,
  decode_decimal_for_column,
  decode_entity_fields_json,
  decode_interaction_payload_fields_json,
  dispatch_idempotency_key_hash,
  dispatch_idempotency_table_name,
  encode_decimal_for_column,
  encode_record_json,
  external_blob_ref_marker_key,
  external_blob_uri_prefix,
  is_index_method_supported,
  is_local_only_match_exp,
  managed_check_constraint_name,
  managed_identity_index_name,
  managed_index_name,
  managed_keyed_projection_index_name,
  managed_non_null_check_name,
  managed_unique_index_name,
  merged_type_column_name,
  postgres_id_sequence_name,
  readable_physical_identifier,
  real_dictionary_table_name,
  redacted_secret_placeholder,
  sanitize_driver_error,
  sanitize_secret_text,
  sanitize_storage_error,
  sha256_bytes_hex,
  should_skip_managed_index,
  utf8_decode_bytes,
  utf8_encode_string,
}

///|
/// Transactional controller, scheduler, clocks, and lifecycle hooks (`fluxionlab/axiom/runtime`).
/// Note: `@runtime.NodeId` is exposed directly as `NodeId` and also via the
/// backward-compatible alias `ComputationNodeId` below.
pub using @runtime {
  type RuntimeError,
  type ActionWriteContext,
  type AdmissionSnapshotView,
  type AfterDispatchContext,
  type AuditRecordDelta,
  type BusinessTransactionBoundaryCode,
  type BusinessTransactionOnDispatchError,
  type BusinessTransactionOptions,
  type BusinessTransactionResult,
  type BusinessTransactionScope,
  type ComputationContext,
  type ComputationKind,
  type ComputationNode,
  type ComputationOutput,
  type ComputationRegistry,
  type ComputationSourceMap,
  type ComputationTarget,
  type ConcurrencyConflictKind,
  type ConditionCheckContext,
  type Controller,
  type ControllerConfig,
  type DerivedFieldGuard,
  type DispatchOptions,
  type DispatchOutcome,
  type DispatchResult,
  type EntityRetentionHookOutcome,
  type GetQueryOptions,
  type HandlerClosureViolation,
  type HandlerClosureViolationKind,
  type IdempotencyErrorCode,
  type InMemoryTelemetrySink,
  type IncrementalPlan,
  type InteractionContext,
  type InternalDispatchCredential,
  type LockRecordTarget,
  type ManualClock,
  type NodeId,
  type PiiErasureHookContext,
  type PiiErasureMode,
  type PiiErasureSnapshot,
  type PolicyDecision,
  type PostCommitContext,
  type PostCommitPhase,
  type PostCommitPhaseFailure,
  type PostCommitPhaseStatus,
  type PostCommitRerunErrorCode,
  type PostCommitRerunResult,
  type RetentionEntityReport,
  type RetentionReport,
  type Scheduler,
  type SetupAction,
  type SetupMode,
  type SideEffectContext,
  type SideEffectExecutionOutcome,
  type SideEffectResultEntry,
  type StorageTransactionScope,
  type SubjectErasureRecordReport,
  type SubjectErasureReport,
  type SystemClock,
  type TelemetryEvent,
  type TimerScheduleRequest,
  type TransactionalAuditContext,
  type ComputationBindingBuilder,
  type ComputationBuilder,
  trait AsyncTaskLifecycleHook,
  trait Clock,
  trait ComputationHandle,
  trait PiiErasureHook,
  trait RecordReader,
  trait RuntimeHook,
  trait SetupAcceptanceHook,
  trait TelemetrySink,
  clock_tick_event_record_name,
  computation_spec_kind_key,
  decode_entity_patch_json,
  decode_interaction_payload_json,
  extract_deferred_trigger_due_at_ms,
  is_post_commit_phase_complete,
  max_post_commit_dispatch_depth,
  read_count,
  read_one,
  read_page,
  read_records,
  read_relations,
  sanitize_runtime_error,
  scheduled_trigger_defer_due_at_key,
}

///|
/// Built-in synchronous data-based and event-based computation handles (`fluxionlab/axiom/computations`).
pub using @computations {
  type AnyHandle,
  type AverageHandle,
  type ComputationCallbacks,
  type CountHandle,
  type CustomComputationHandlers,
  type CustomHandle,
  type EveryHandle,
  type ExecutionTrace,
  type ExecutionTraceBook,
  type KeyedProjectionHandle,
  type LatestByHandle,
  type LookupHandle,
  type MaxHandle,
  type MinHandle,
  type RealDictionaryHandle,
  type RealTimeHandle,
  type RecordStateMachineHandle,
  type ReservedSequenceRange,
  type ResolvedDataDep,
  type ResolvedDataDeps,
  type ScopedSequenceHandle,
  type StateMachineHandle,
  type SummationHandle,
  type TransformHandle,
  type TransformRowOutput,
  type WeightedSummationHandle,
  type BoolPredicateFn,
  type CountPredicateFn,
  type CustomEventFn,
  type CustomFullFn,
  type CustomIncrementalFn,
  type CustomPlanFn,
  type CustomTargetFn,
  type DictionaryComputeFn,
  type DictionaryIncrementalFn,
  type DictionaryPlanFn,
  type KeyedProjectionFn,
  type RealTimeNextFn,
  type RealTimeValueFn,
  type RecordStatePatchFn,
  type StateMutationFn,
  type StateTargetFn,
  type StateValueFn,
  type TransformDataFn,
  type TransformEventFn,
  type TransformEventPropertyFn,
  type TransformEventTargetFn,
  type TransformPropertyFn,
  type ValueExtractorFn,
  type WeightedValueFn,
  build_computation_handle,
  build_computation_handle_from_binding,
  builtin_computation_registry,
  encode_scoped_sequence_key,
  register_builtin_computations,
  register_builtin_computations_on_controller,
  reserve_sequence_range,
}

///|
/// Cross-transaction async computations, transactional `_Outbox_`, persistent
/// `_ScheduledTrigger_` timers, and fenced `ExternalProcess` ports (`fluxionlab/axiom/async_computations`).
pub using @async_computations {
  type AsyncError,
  type AsyncCleanupFailure,
  type AsyncCleanupHookContext,
  type AsyncCleanupTableReport,
  type AsyncComputationDef,
  type AsyncComputationEngine,
  type AsyncComputationHandle,
  type AsyncComputeOutcome,
  type AsyncInvalidationScope,
  type AsyncRelationLink,
  type AsyncReturnApplyResult,
  type AsyncReturnContext,
  type AsyncReturnOutcome,
  type AsyncReturnSkipReason,
  type AsyncTaskRecord,
  type AsyncTaskStatus,
  type DrainTriggerOutcome,
  type ExternalProcessCommand,
  type ExternalProcessEngine,
  type ExternalProcessOutcome,
  type ManagedWorker,
  type ManagedWorkerConfig,
  type ManagedWorkerTickReport,
  type OutboxEngine,
  type OutboxEntry,
  type OutboxFailOutcome,
  type OutboxStatus,
  type OutboxSubjectRef,
  type ScheduledTriggerEngine,
  type ScheduledTriggerEntry,
  type ScheduledTriggerKind,
  type ScheduledTriggerStatus,
  type SettleOutcome,
  bounded_async_index_name,
  compile_outbox_ddl,
  compile_scheduled_trigger_ddl,
  drain_due_triggers,
  outbox_table_name,
  parse_external_process_command,
  resolve_task_table_name,
  scheduled_trigger_table_name,
  settle_external_process,
}

///|
/// Online schema migration, manifest hashing, diff approval, and backfill engine (`fluxionlab/axiom/migration`).
pub using @migration {
  type MigrationError,
  type AdditiveDDLOp,
  type AuditedDeletionEntry,
  type BlockingChangeKind,
  type CascadeDeletionScopeResult,
  type CatalogCheckConstraint,
  type CatalogColumn,
  type CatalogIndex,
  type CatalogTable,
  type ChangeType,
  type ColumnEvolutionKind,
  type ColumnPromotionOp,
  type ComputationChangeType,
  type ComputationDecisionKind,
  type ComputationDetected,
  type ComputationManifest,
  type ComputationRebuildItem,
  type ComputationRecommendation,
  type ComputationTakeoverSummary,
  type ConstraintMismatchStatus,
  type CustomPropertyTypeManifest,
  type DatabaseCatalog,
  type DestructiveScopeEntry,
  type DictionaryManifest,
  type DriverFaultState,
  type DryRunPlan,
  type EntityManifest,
  type ExternalProcessManifest,
  type FactPropertyBackfillPlan,
  type FaultInjectingDriver,
  type GenerateMigrationDiffOptions,
  type InteractionManifest,
  type ManagedConstraintManifest,
  type ManagedIndexManifest,
  type MigrationAuditMode,
  type MigrationBatchCheckpoint,
  type MigrationChange,
  type MigrationCompatibility,
  type MigrationConstraintChange,
  type MigrationDecision,
  type MigrationDecisionRequirement,
  type MigrationDeletionAudit,
  type MigrationDiff,
  type MigrationDiffStatus,
  type MigrationDiffSummary,
  type MigrationEngine,
  type MigrationExecutionStats,
  type MigrationFaultInjector,
  type MigrationFaultPoint,
  type MigrationHandlerContext,
  type MigrationHandlers,
  type MigrationLockLease,
  type MigrationManifest,
  type MigrationOpLogEntry,
  type MigrationOptions,
  type MigrationPhase,
  type MigrationPlan,
  type MigrationRunState,
  type MigrationRunStatus,
  type MigrationSafetyReview,
  type MigrationSchemaPlan,
  type MigrationSetupHook,
  type OutboxManifest,
  type PolicyBindingManifest,
  type PropertyManifest,
  type RecomputeExecutionOutcome,
  type RelationManifest,
  type ScheduledTriggerManifest,
  type SchemaSupersetViolation,
  type SchemaSupersetViolationKind,
  type ScopedSequenceManifest,
  type ScopedSequenceSeedMode,
  type SetupAcceptance,
  type SetupManifestMode,
  type SetupMigrationOptions,
  type SetupOutcome,
  type StateGraphChange,
  type StateGraphManifest,
  type StorageAttributeManifest,
  type StorageBlockingChange,
  type StorageColumnManifest,
  type StorageManifest,
  type StorageRecordManifest,
  type StorageTableManifest,
  type TakeoverStrategy,
  type TakeoverTargetType,
  type AsyncCompletionHandlerFn,
  type DefaultGeneratorFn,
  type EventRebuildHandlerFn,
  type StateValueMigrationFn,
  all_migration_fault_points,
  approve_migration_diff,
  build_migration_manifest,
  classify_column_evolution,
  compute_migration_diff_hash,
  declare_migration_compatibility,
  default_migration_lock_lease_ttl_ms,
  discard_unfinished_migration_run,
  introspect_database_catalog,
  list_migration_runs,
  load_latest_migration_run,
  load_migration_lock_lease,
  load_migration_manifest,
  load_unfinished_migration_run,
  migration_advisory_lock_key,
  migration_lock_table_name,
  migration_manifest_table_name,
  save_migration_manifest,
}

///|
/// Backward-compatible alias for `@runtime.NodeId` (computation dependency graph arena node ID).
/// `@runtime.NodeId` is also re-exported directly as `@axiom.NodeId`.
pub type ComputationNodeId = @runtime.NodeId

///|
/// Ergonomic helper to close any `DatabaseDriver` implementation (`SqliteDriver`,
/// `PostgresDriver`, or custom drivers) directly through the `@axiom` facade without
/// requiring an explicit trait object annotation at call sites.
pub async fn close_driver(driver : &DatabaseDriver) -> Unit raise DriverError {
  driver.close()
}

///|
fn schema_has_realtime_computation(schema : Schema) -> Bool {
  for b in schema.computation_bindings {
    if b.spec is ComputationSpec::RealTime(_) {
      return true
    }
  }
  for e in schema.entities {
    for p in e.properties {
      if p.computation is Some(ComputationSpec::RealTime(_)) {
        return true
      }
    }
  }
  for r in schema.relations {
    for p in r.properties {
      if p.computation is Some(ComputationSpec::RealTime(_)) {
        return true
      }
    }
  }
  for d in schema.dictionaries {
    if d.computation is Some(ComputationSpec::RealTime(_)) {
      return true
    }
  }
  false
}

///|
/// Acyclic immutable runtime bundle returned by `new_managed_controller`.
/// Holds the wired `Controller` alongside automatically attached managed-effect engines
/// (`OutboxEngine`, `ScheduledTriggerEngine`, `ExternalProcessEngine`) without introducing
/// any back-reference cycles under native Perceus reference counting.
pub struct ManagedRuntime {
  controller : Controller
  outbox : OutboxEngine?
  triggers : ScheduledTriggerEngine?
  external_processes : ExternalProcessEngine?
}

///|
/// One-stop ergonomic runtime factory that constructs a `Controller` with all built-in
/// computations registered and automatically instantiates and attaches `OutboxEngine`,
/// `ScheduledTriggerEngine`, and `ExternalProcessEngine` based on the compiled `Schema`.
pub fn new_managed_controller(
  schema : Schema,
  driver : &DatabaseDriver,
  clock~ : &Clock = SystemClock::new(),
  callbacks~ : ComputationCallbacks? = None,
  tracer~ : ExecutionTraceBook? = None,
  config~ : ControllerConfig = ControllerConfig::default(),
  read_replica_driver~ : &DatabaseDriver? = None,
  telemetry_sink~ : &TelemetrySink? = None,
  blob_store~ : &ExternalBlobStore? = None,
) -> ManagedRuntime {
  let registry = builtin_computation_registry(schema, tracer~, callbacks~)
  let controller = Controller::new(
    schema,
    driver,
    clock~,
    registry~,
    config~,
    read_replica_driver~,
    telemetry_sink~,
    blob_store~,
  )
  let need_outbox = schema.outboxes.length() > 0 ||
    schema.external_processes.length() > 0
  let need_triggers = schema.scheduled_triggers.length() > 0 ||
    schema.external_processes.length() > 0 ||
    schema_has_realtime_computation(schema)
  let need_external_processes = schema.external_processes.length() > 0

  let outbox : OutboxEngine? = if need_outbox {
    let eng = OutboxEngine::new(schema, clock~)
    eng.attach(controller)
    Some(eng)
  } else {
    None
  }
  let triggers : ScheduledTriggerEngine? = if need_triggers {
    let eng = ScheduledTriggerEngine::new(schema, clock~)
    eng.attach(controller)
    Some(eng)
  } else {
    None
  }
  let external_processes : ExternalProcessEngine? = if need_external_processes {
    let eng = ExternalProcessEngine::new(schema, clock~)
    eng.attach(controller)
    Some(eng)
  } else {
    None
  }
  { controller, outbox, triggers, external_processes, }
}

///|
/// Initializes database tables, constraints, indexes, and attached engine tables.
pub async fn ManagedRuntime::setup(
  self : ManagedRuntime,
  mode~ : SetupMode = SetupMode::Default,
  ignore_unsupported_index_methods~ : Bool = false,
) -> Unit raise RuntimeError {
  if mode == SetupMode::Default && !ignore_unsupported_index_methods {
    self.controller.setup()
  } else {
    self.controller.setup_with_mode(mode, ignore_unsupported_index_methods~)
  }
}

///|
/// Creates a fact record through the managed controller, enforcing `DerivedFieldGuard`
/// and propagating reactive computations and attached engine hooks.
pub async fn ManagedRuntime::create_fact(
  self : ManagedRuntime,
  entity_name : String,
  data : Map[String, SqlValue],
) -> Record raise RuntimeError {
  self.controller.create_fact(entity_name, data)
}

///|
/// Batch-creates fact records in a single transaction through the managed controller,
/// enforcing `DerivedFieldGuard` and propagating reactive computations and attached
/// engine hooks in one coalesced pass.
pub async fn ManagedRuntime::create_facts_batch(
  self : ManagedRuntime,
  entity_name : String,
  rows : Array[Map[String, SqlValue]],
) -> Array[Record] raise RuntimeError {
  self.controller.create_facts_batch(entity_name, rows)
}

///|
/// Queries a single record matching `match_exp` through the managed controller.
pub async fn ManagedRuntime::find_one(
  self : ManagedRuntime,
  record_name : String,
  match_exp : MatchExp,
  query~ : AttributeQuery = AttributeQuery::All,
  modifier~ : Modifier? = None,
  include_distance_as~ : String? = None,
  iterative_scan~ : HnswIterativeScan? = None,
) -> Record? raise RuntimeError {
  self.controller.find_one(
    record_name,
    match_exp,
    query~,
    modifier~,
    include_distance_as~,
    iterative_scan~,
  )
}

///|
/// Queries records matching `match_exp` through the managed controller.
pub async fn ManagedRuntime::find_records(
  self : ManagedRuntime,
  record_name : String,
  match_exp~ : MatchExp = MatchExp::All,
  query~ : AttributeQuery = AttributeQuery::All,
  modifier~ : Modifier? = None,
  include_distance_as~ : String? = None,
  iterative_scan~ : HnswIterativeScan? = None,
) -> Array[Record] raise RuntimeError {
  self.controller.find_records(
    record_name,
    match_exp~,
    query~,
    modifier~,
    include_distance_as~,
    iterative_scan~,
  )
}

///|
/// Executes paginated SQL queries (`Offset` or `Keyset` cursor) through the managed controller.
pub async fn ManagedRuntime::find_page(
  self : ManagedRuntime,
  record_name : String,
  match_exp~ : MatchExp = MatchExp::All,
  query~ : AttributeQuery = AttributeQuery::All,
  order_by~ : Array[OrderBy] = [],
  page~ : PageRequest,
  include_total~ : Bool = false,
  include_distance_as~ : String? = None,
  iterative_scan~ : HnswIterativeScan? = None,
) -> PageResult raise RuntimeError {
  self.controller.find_page(
    record_name,
    match_exp~,
    query~,
    order_by~,
    page~,
    include_total~,
    include_distance_as~,
    iterative_scan~,
  )
}

///|
/// Batch-hydrates cross-entity equi-join lookups onto `records` in constant SQL
/// queries while automatically stripping `@secret`/`@secretPii` columns.
pub async fn ManagedRuntime::hydrate_lookups(
  self : ManagedRuntime,
  records : Array[Record],
  lookups : Array[EquiJoinLookupSpec],
) -> Array[Record] raise RuntimeError {
  self.controller.hydrate_lookups(records, lookups)
}

///|
/// Decodes an incoming JSON interaction payload against this runtime's compiled `Schema`.
pub fn ManagedRuntime::decode_interaction_payload_json(
  self : ManagedRuntime,
  interaction_name : String,
  raw : Json,
  allow_unknown_fields~ : Bool = false,
) -> Map[String, SqlValue] raise RuntimeError {
  self.controller.decode_interaction_payload_json(
    interaction_name,
    raw,
    allow_unknown_fields~,
  )
}

///|
/// Decodes an entity patch JSON object against this runtime's compiled `Schema`.
pub fn ManagedRuntime::decode_entity_patch_json(
  self : ManagedRuntime,
  entity_name : String,
  raw : Json,
  options~ : JsonDecodeOptions = JsonDecodeOptions::default(),
) -> Map[String, SqlValue] raise RuntimeError {
  self.controller.decode_entity_patch_json(entity_name, raw, options~)
}

///|
/// Encodes a `Record` into schema-aware lossless JSON with Pass 4 `@secret`/`@secretPii` stripping.
pub fn ManagedRuntime::encode_record_json(
  self : ManagedRuntime,
  record_name : String,
  record : Record,
  options~ : RecordJsonEncodeOptions = RecordJsonEncodeOptions::default(),
) -> Json {
  self.controller.encode_record_json(record_name, record, options~)
}

///|
/// Queries relation links through the managed controller.
pub async fn ManagedRuntime::find_relations(
  self : ManagedRuntime,
  relation_name : String,
  source_id~ : String? = None,
  target_id~ : String? = None,
) -> Array[Record] raise RuntimeError {
  self.controller.find_relations(relation_name, source_id~, target_id~)
}

///|
/// Counts records matching `match_exp` through the managed controller.
pub async fn ManagedRuntime::count(
  self : ManagedRuntime,
  record_name : String,
  match_exp~ : MatchExp = MatchExp::All,
) -> Int64 raise RuntimeError {
  self.controller.count(record_name, match_exp~)
}

///|
/// Executes a parameterized SQL `GROUP BY` / aggregate query through the managed controller.
pub async fn ManagedRuntime::aggregate(
  self : ManagedRuntime,
  record_name : String,
  request : AggregateRequest,
) -> Array[AggregateRow] raise RuntimeError {
  self.controller.aggregate(record_name, request)
}

///|
/// Reads a persisted global dictionary / global computation value through the managed controller.
pub async fn ManagedRuntime::get_global_value(
  self : ManagedRuntime,
  key : String,
) -> SqlValue? raise RuntimeError {
  self.controller.get_global_value(key)
}

///|
/// Returns the current timestamp in Unix epoch milliseconds from the managed controller's `Clock`.
pub fn ManagedRuntime::now_ms(self : ManagedRuntime) -> Int64 {
  self.controller.now_ms()
}

///|
pub impl RecordReader for ManagedRuntime with fn find_one(
  self,
  entity_name,
  match_exp,
  query~,
) {
  ManagedRuntime::find_one(self, entity_name, match_exp, query~)
}

///|
pub impl RecordReader for ManagedRuntime with fn find_records(
  self,
  entity_name,
  match_exp~,
  query~,
) {
  ManagedRuntime::find_records(self, entity_name, match_exp~, query~)
}

///|
pub impl RecordReader for ManagedRuntime with fn find_page(
  self,
  entity_name,
  match_exp~,
  query~,
  order_by~,
  page~,
  include_total~,
) {
  ManagedRuntime::find_page(
    self,
    entity_name,
    match_exp~,
    query~,
    order_by~,
    page~,
    include_total~,
  )
}

///|
pub impl RecordReader for ManagedRuntime with fn find_relations(
  self,
  relation_name,
  source_id~,
  target_id~,
) {
  ManagedRuntime::find_relations(self, relation_name, source_id~, target_id~)
}

///|
pub impl RecordReader for ManagedRuntime with fn count(
  self,
  entity_name,
  match_exp~,
) {
  ManagedRuntime::count(self, entity_name, match_exp~)
}

///|
pub impl RecordReader for ManagedRuntime with fn aggregate(
  self,
  entity_name,
  request,
) {
  ManagedRuntime::aggregate(self, entity_name, request)
}

///|
pub impl RecordReader for ManagedRuntime with fn get_global_value(self, key) {
  ManagedRuntime::get_global_value(self, key)
}

///|
pub impl RecordReader for ManagedRuntime with fn now_ms(self) {
  ManagedRuntime::now_ms(self)
}

///|
/// Dispatches an interaction through the managed controller.
pub async fn ManagedRuntime::dispatch(
  self : ManagedRuntime,
  interaction_name : String,
  ctx : InteractionContext,
  options~ : DispatchOptions = DispatchOptions::default(),
) -> DispatchResult raise RuntimeError {
  self.controller.dispatch(interaction_name, ctx, options~)
}

///|
/// Dispatches an `InteractionVisibility::Internal` (or any) interaction through
/// the managed controller with an explicit `InternalDispatchCredential`.
pub async fn ManagedRuntime::dispatch_internal(
  self : ManagedRuntime,
  interaction_name : String,
  ctx : InteractionContext,
  credential~ : InternalDispatchCredential = InternalDispatchCredential::system(
    "internal",
  ),
  options~ : DispatchOptions = DispatchOptions::default(),
) -> DispatchResult raise RuntimeError {
  self.controller.dispatch_internal(
    interaction_name,
    ctx,
    credential~,
    options~,
  )
}

///|
/// Settles an active external process attempt under generation-fence protection.
pub async fn ManagedRuntime::settle_external_process(
  self : ManagedRuntime,
  process_name : String,
  record_id : String,
  attempt_fence : Int64,
  outcome : ExternalProcessOutcome,
  now_ms~ : Int64? = None,
  options~ : DispatchOptions = DispatchOptions::default(),
  max_chain_depth~ : Int32 = 8,
) -> SettleOutcome raise AsyncError {
  settle_external_process(
    self.controller,
    process_name,
    record_id,
    attempt_fence,
    outcome,
    now_ms~,
    options~,
    max_chain_depth~,
  )
}

///|
/// Drains due persistent scheduled triggers using the attached `ScheduledTriggerEngine`
/// (or a default engine bound to the managed controller).
pub async fn ManagedRuntime::drain_due_triggers(
  self : ManagedRuntime,
  now_ms~ : Int64? = None,
  limit~ : Int32 = 50,
  lease_owner~ : String = "default-timer-worker",
  lease_timeout_ms~ : Int64? = None,
  options~ : DispatchOptions = DispatchOptions::default(),
  max_chain_depth~ : Int32 = 8,
) -> Array[DrainTriggerOutcome] raise AsyncError {
  match self.triggers {
    Some(eng) =>
      eng.drain_due_triggers(
        self.controller,
        now_ms~,
        limit~,
        lease_owner~,
        lease_timeout_ms~,
        options~,
        max_chain_depth~,
      )
    None =>
      drain_due_triggers(
        self.controller,
        now_ms~,
        limit~,
        lease_owner~,
        lease_timeout_ms~,
        options~,
        max_chain_depth~,
      )
  }
}

///|
/// Creates a Perceus cycle-free `ManagedWorker` wired to this runtime's controller
/// and attached managed-effect engines (`OutboxEngine`, `ScheduledTriggerEngine`,
/// `ExternalProcessEngine`).
pub fn ManagedRuntime::new_worker(
  self : ManagedRuntime,
  config~ : ManagedWorkerConfig = ManagedWorkerConfig::default(),
) -> ManagedWorker {
  ManagedWorker::new(
    self.controller,
    outbox=self.outbox,
    triggers=self.triggers,
    external_processes=self.external_processes,
    config~,
  )
}

///|
/// Closes the primary database driver owned by this managed runtime.
pub async fn ManagedRuntime::close(
  self : ManagedRuntime,
) -> Unit raise DriverError {
  self.controller.driver(@kernel.Cap::mint()).close()
}
