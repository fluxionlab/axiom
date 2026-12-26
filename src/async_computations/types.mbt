///|
/// Lifecycle status of a persisted asynchronous computation task row.
#derive(Eq, Debug)
pub(all) enum AsyncTaskStatus {
  Pending
  Success
  Applied
  Skipped
}

///|
/// Encodes `AsyncTaskStatus` to its canonical database text value.
pub fn AsyncTaskStatus::to_db_string(self : AsyncTaskStatus) -> String {
  match self {
    Pending => "pending"
    Success => "success"
    Applied => "applied"
    Skipped => "skipped"
  }
}

///|
/// Decodes a canonical database status string into `AsyncTaskStatus`.
pub fn AsyncTaskStatus::from_db_string(raw : String) -> AsyncTaskStatus? {
  match raw {
    "pending" => Some(Pending)
    "success" => Some(Success)
    "applied" => Some(Applied)
    "skipped" => Some(Skipped)
    _ => None
  }
}

///|
/// Returns true when the task status is terminal (`Applied` or `Skipped`).
pub fn AsyncTaskStatus::is_terminal(self : AsyncTaskStatus) -> Bool {
  match self {
    Applied | Skipped => true
    Pending | Success => false
  }
}

///|
/// Structured skip reason returned by `AsyncComputationEngine::handle_async_return`.
#derive(Eq, Debug)
pub(all) enum AsyncReturnSkipReason {
  MissingTask
  AlreadyHandled
  OrphanedRecord
  StaleTask
  TaskNotSuccess
}

///|
/// Canonical wire/log reason string matching the async return protocol contract.
pub fn AsyncReturnSkipReason::to_reason_string(
  self : AsyncReturnSkipReason,
) -> String {
  match self {
    MissingTask => "missing-task"
    AlreadyHandled => "already-handled"
    OrphanedRecord => "orphaned-record"
    StaleTask => "stale-task"
    TaskNotSuccess => "task-not-success"
  }
}

///|
/// Result of attempting to deliver a persisted async task via `handle_async_return`.
///
/// `post_commit_failures` are the errors of the hooks that were told of the commit. The result is
/// applied all the same, and is not to be delivered again.
#derive(Eq, Debug)
pub(all) enum AsyncReturnOutcome {
  Applied(post_commit_failures~ : Array[@runtime.PostCommitPhaseFailure])
  Skipped(AsyncReturnSkipReason)
}

///|
/// Relation link payload emitted by a `Relation`-scope sync or async computation.
#derive(Eq, Debug)
pub(all) struct AsyncRelationLink {
  source_id : String
  target_id : String
  properties : Map[String, @driver.SqlValue]
}

///|
pub fn AsyncRelationLink::new(
  source_id : String,
  target_id : String,
  properties~ : Map[String, @driver.SqlValue] = Map([]),
) -> AsyncRelationLink {
  { source_id, target_id, properties, }
}

///|
/// Concrete output produced by an async computation's `async_return` callback
/// (for both `Resolved` synchronous short-circuit and `handle_async_return` delivery).
/// `Mutations` and `NoOp` leave nothing for the engine to write: `Mutations` says that the
/// result is what the callback wrote through `comp_ctx`. The writes a callback makes through
/// `comp_ctx` are propagated whatever it returns.
#derive(Eq, Debug)
pub(all) enum AsyncReturnApplyResult {
  Value(@driver.SqlValue)
  EntityRecords(Array[Map[String, @driver.SqlValue]])
  RelationLinks(Array[AsyncRelationLink])
  Mutations
  NoOp
}

///|
/// Dynamic outcome returned by an async computation's `compute` callback on each trigger.
/// Supports arbitrary per-execution interleaving across synchronous direct values,
/// resolved short-circuit (`async_return` in-tx), deferred async task scheduling, and no-op skip.
/// `SyncMutations` says that the output is what `compute` wrote through its context. The writes
/// `compute` makes through its context are propagated whatever it returns.
#derive(Eq, Debug)
pub(all) enum AsyncComputeOutcome {
  SyncValue(@driver.SqlValue)
  SyncEntityRecords(Array[Map[String, @driver.SqlValue]])
  SyncRelationLinks(Array[AsyncRelationLink])
  SyncMutations
  Resolved(result~ : Json, args~ : Json)
  Async(args~ : Json, freshness_key~ : String?)
  Skip
}

///|
/// Transactional execution context passed to `async_return` callbacks.
pub(all) struct AsyncReturnContext {
  comp_ctx : @runtime.ComputationContext
  isolation : @driver.IsolationLevel
  attempt : Int32
  host_id : String?
}

///|
/// Persisted row loaded from a computation's dedicated SQL async task table.
#derive(Eq, Debug)
pub(all) struct AsyncTaskRecord {
  id : Int64
  status : AsyncTaskStatus
  args : Json
  result : Json?
  freshness_key : String
  host_record_id : String?
  global_key : String?
  entity_name : String?
  relation_name : String?
}

///|
/// Per-table committed cleanup summary produced by `cleanup_async_tasks`.
#derive(Eq, Debug)
pub(all) struct AsyncCleanupTableReport {
  computation_id : String
  task_table_name : String
  removed : Int64
  /// The errors of the hooks that were told of the removal, which has committed.
  post_commit_failures : Array[@runtime.PostCommitPhaseFailure]
}

///|
/// Per-table error entry collected when a single task table fails during `cleanup_async_tasks`.
#derive(Eq, Debug)
pub(all) struct AsyncCleanupFailure {
  computation_id : String
  task_table_name : String
  error : String
}

///|
/// Transactional execution context passed to `on_tasks_deleted` callbacks inside each
/// per-table retryable transaction of `AsyncComputationEngine::cleanup_async_tasks`.
///
/// What is read by its methods is taken out of an error of the callback where it is secret. What is
/// read by `tx` or `storage` themselves is not.
pub(all) struct AsyncCleanupHookContext {
  priv reads : @runtime.HandlerReads
  storage : @storage.ERStorage
  tx : &@driver.TransactionConn
  isolation : @driver.IsolationLevel
  attempt : Int32
  computation_id : String
  task_table_name : String
  deleted_tasks : Array[AsyncTaskRecord]
}

///|
pub async fn AsyncCleanupHookContext::find_records(
  self : AsyncCleanupHookContext,
  entity_name : String,
  match_exp~ : @storage.MatchExp = @storage.MatchExp::All,
  query~ : @storage.AttributeQuery = @storage.AttributeQuery::All,
) -> Array[@storage.Record] raise @runtime.RuntimeError {
  self.reads.find_records(entity_name, match_exp, query)
}

///|
pub async fn AsyncCleanupHookContext::find_one(
  self : AsyncCleanupHookContext,
  entity_name : String,
  match_exp : @storage.MatchExp,
  query~ : @storage.AttributeQuery = @storage.AttributeQuery::All,
) -> @storage.Record? raise @runtime.RuntimeError {
  self.reads.find_one(entity_name, match_exp, query)
}

///|
pub async fn AsyncCleanupHookContext::find_relations(
  self : AsyncCleanupHookContext,
  relation_name : String,
  source_id~ : String? = None,
  target_id~ : String? = None,
) -> Array[@storage.Record] raise @runtime.RuntimeError {
  self.reads.find_relations(relation_name, source_id, target_id)
}

///|
/// What `Controller::read_external_blob` reads, and what this transaction has written and not yet
/// committed, which that does not. If the descriptor is of a secret column, the content is taken out
/// of an error that is raised afterwards, as the column itself is.
pub async fn AsyncCleanupHookContext::read_external_blob(
  self : AsyncCleanupHookContext,
  descriptor : @storage.ExternalBlobDescriptor,
) -> Bytes raise @storage.ExternalBlobReadError {
  self.reads.read_external_blob(descriptor)
}

///|
/// Which unapplied tasks of a computation to invalidate: those of one row
/// (`PropertyHost`, for a computation of a property or properties of a record; refused
/// for any other) or `All` of them.
#derive(Eq, Debug)
pub(all) enum AsyncInvalidationScope {
  PropertyHost(String)
  All
}

///|
/// Structured errors emitted by the asynchronous computation task queue engine.
#derive(Eq, Debug)
pub(all) suberror AsyncError {
  UnknownComputation(String)
  DuplicateComputation(String)
  InvalidConfiguration(String)
  InvalidCleanupStatus(Array[AsyncTaskStatus])
  MaintenanceFailed(
    operation~ : String,
    report~ : Array[AsyncCleanupTableReport],
    failures~ : Array[AsyncCleanupFailure],
  )
  Runtime(@runtime.RuntimeError)
  Storage(@storage.StorageError)
  Driver(@driver.DriverError)
}

///|
/// Immutable definition of a cross-transaction asynchronous computation mounted on any
/// of the four Axiom scopes (`Property`, `Global`, `Entity`, `Relation`).
pub struct AsyncComputationDef {
  id : String
  target : @runtime.ComputationTarget
  config : @core.AsyncConfig
  /// What a change of runs `compute` again. `None`, not written: everything the binding declares.
  /// An array is taken as it is, also where it has less than the binding declares, which narrows
  /// the computation on purpose; the empty one says that nothing but a new host row runs it.
  data_dep_sources : ReadOnlyArray[String]?
  watched_properties : @sorted_map.SortedMap[String, ReadOnlyArray[String]]
  skip_setup_init : Bool
  resolve_target_ids : (async (
    @runtime.ComputationContext,
    @storage.RecordMutationEvent,
  ) -> Array[String])?
  compute : async (@runtime.ComputationContext, String?) -> AsyncComputeOutcome
  async_return : async (AsyncReturnContext, Json?, Json) -> AsyncReturnApplyResult
}

///|
/// Constructs an `AsyncComputationDef` with sensible scope-aware defaults:
/// - `skip_setup_init` defaults to `false` for `Property` and `true` for `Global`/`Entity`/`Relation`.
/// - `data_dep_sources`, left out, are those the binding declares on the target. Writing fewer, or
///   none (`[]`), narrows the computation on purpose.
pub fn AsyncComputationDef::new(
  id : String,
  target : @runtime.ComputationTarget,
  data_dep_sources? : ArrayView[String],
  watched_properties~ : Map[String, Array[String]] = Map([]),
  config~ : @core.AsyncConfig = @core.AsyncConfig::new(),
  skip_setup_init~ : Bool? = None,
  resolve_target_ids~ : (async (
    @runtime.ComputationContext,
    @storage.RecordMutationEvent,
  ) -> Array[String])? = None,
  compute~ : async (@runtime.ComputationContext, String?) -> AsyncComputeOutcome,
  async_return~ : async (AsyncReturnContext, Json?, Json) -> AsyncReturnApplyResult,
) -> AsyncComputationDef {
  let effective_skip_setup = match skip_setup_init {
    Some(v) => v
    None =>
      match target {
        @runtime.ComputationTarget::Property(..)
        | @runtime.ComputationTarget::Properties(..) => false
        @runtime.ComputationTarget::Global(_)
        | @runtime.ComputationTarget::Entity(_)
        | @runtime.ComputationTarget::Relation(_) => true
      }
  }
  {
    id,
    target,
    config,
    data_dep_sources: data_dep_sources.map(sources => {
      ReadOnlyArray::from_array(sources)
    }),
    watched_properties: @sorted_map.from_iter(
      watched_properties
      .iter()
      .map(entry => (entry.0, ReadOnlyArray::from_array(entry.1))),
    ),
    skip_setup_init: effective_skip_setup,
    resolve_target_ids,
    compute,
    async_return,
  }
}
