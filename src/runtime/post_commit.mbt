///|
/// Completion status of Stage P (`post_commit` handlers, `RecordMutationSideEffect`s and
/// `RuntimeHook::after_commit`). It is `Failed` too when the telemetry of a dispatch was not taken,
/// also of one that writes nothing and has no Stage P.
#derive(Eq, Debug)
pub(all) enum PostCommitPhaseStatus {
  Complete
  Failed
  NotRun
}

///|
/// Single structured failure captured during Stage P without rolling back committed facts.
#derive(Eq, Debug)
pub(all) struct PostCommitPhaseFailure {
  name : String
  record_name : String?
  record_id : String?
  mutation_kind : @core.MutationEventKind?
  message : String
}

///|
/// Aggregate Stage P (`post_commit` + `RecordMutationSideEffect`) outcome on `DispatchResult`
/// and `PostCommitRerunResult`.
#derive(Eq, Debug)
pub(all) struct PostCommitPhase {
  status : PostCommitPhaseStatus
  failures : Array[PostCommitPhaseFailure]
}

///|
pub fn PostCommitPhase::complete() -> PostCommitPhase {
  { status: PostCommitPhaseStatus::Complete, failures: [], }
}

///|
pub fn PostCommitPhase::not_run() -> PostCommitPhase {
  { status: PostCommitPhaseStatus::NotRun, failures: [], }
}

///|
/// Of a dispatch that has written nothing: nothing runs after it but its telemetry.
fn PostCommitPhase::of_uncommitted(
  failures : Array[PostCommitPhaseFailure],
) -> PostCommitPhase {
  { status: if failures.is_empty() { NotRun } else { Failed }, failures, }
}

///|
fn PostCommitPhase::of(
  failures : Array[PostCommitPhaseFailure],
) -> PostCommitPhase {
  { status: if failures.is_empty() { Complete } else { Failed }, failures, }
}

///|
pub fn PostCommitPhase::is_complete(self : PostCommitPhase) -> Bool {
  self.status == PostCommitPhaseStatus::Complete
}

///|
/// Official predicate: this `DispatchResult`'s Stage P ran to completion with zero failures.
pub fn is_post_commit_phase_complete(result : DispatchResult) -> Bool {
  result.post_commit_phase.is_complete()
}

///|
/// Independent execution outcome of a single post-commit handler or `RecordMutationSideEffect`.
#derive(Eq, Debug)
pub(all) enum SideEffectExecutionOutcome {
  Succeeded(Json?)
  Failed(String)
}

///|
/// Per-effect structured outcome entry recorded in `DispatchResult.side_effect_results`
/// and `PostCommitRerunResult.side_effect_results`.
#derive(Eq, Debug)
pub(all) struct SideEffectResultEntry {
  name : String
  record_name : String?
  record_id : String?
  mutation_kind : @core.MutationEventKind?
  outcome : SideEffectExecutionOutcome
}

///|
/// Outcome returned by explicit compensation entry points
/// `Controller::rerun_post_commit` and `Controller::rerun_create_mutation_side_effects`.
#derive(Eq, Debug)
pub(all) struct PostCommitRerunResult {
  effects : Array[@storage.RecordMutationEvent]
  side_effect_results : Array[SideEffectResultEntry]
  post_commit_phase : PostCommitPhase
}

///|
/// Read-only context passed to `after_dispatch` handlers inside the main transaction
/// before `COMMIT` (or directly on the driver during `ReadOnlyQuery` execution).
/// Any error raised from an `after_dispatch` handler rolls back the active transaction
/// (or `SAVEPOINT` inside a business transaction) and skips Stage P.
pub struct AfterDispatchContext {
  priv reads : HandlerReads
  priv current_ms : Int64
  priv isolation : @driver.IsolationLevel
  priv interaction_name : String
  event_id : String
  interaction_ctx : InteractionContext
  mutations : Array[@storage.RecordMutationEvent]
}

///|
pub fn AfterDispatchContext::now_ms(self : AfterDispatchContext) -> Int64 {
  self.current_ms
}

///|
pub fn AfterDispatchContext::current_isolation(
  self : AfterDispatchContext,
) -> @driver.IsolationLevel {
  self.isolation
}

///|
pub async fn AfterDispatchContext::find_records(
  self : AfterDispatchContext,
  entity_name : String,
  match_exp~ : @storage.MatchExp = @storage.MatchExp::All,
  query~ : @storage.AttributeQuery = @storage.AttributeQuery::All,
) -> Array[@storage.Record] raise RuntimeError {
  self.reads.find_records(entity_name, match_exp, query)
}

///|
pub async fn AfterDispatchContext::find_one(
  self : AfterDispatchContext,
  entity_name : String,
  match_exp : @storage.MatchExp,
  query~ : @storage.AttributeQuery = @storage.AttributeQuery::All,
) -> @storage.Record? raise RuntimeError {
  self.reads.find_one(entity_name, match_exp, query)
}

///|
pub async fn AfterDispatchContext::find_relations(
  self : AfterDispatchContext,
  relation_name : String,
  source_id~ : String? = None,
  target_id~ : String? = None,
) -> Array[@storage.Record] raise RuntimeError {
  self.reads.find_relations(relation_name, source_id, target_id)
}

///|
pub async fn AfterDispatchContext::get_global_value(
  self : AfterDispatchContext,
  key : String,
) -> @driver.SqlValue? raise RuntimeError {
  self.reads.get_global_value(key)
}

///|
pub async fn AfterDispatchContext::count(
  self : AfterDispatchContext,
  entity_name : String,
  match_exp~ : @storage.MatchExp = @storage.MatchExp::All,
) -> Int64 raise RuntimeError {
  self.reads.count(entity_name, match_exp)
}

///|
pub async fn AfterDispatchContext::aggregate(
  self : AfterDispatchContext,
  entity_name : String,
  request : @storage.AggregateRequest,
) -> Array[@storage.AggregateRow] raise RuntimeError {
  self.reads.aggregate(entity_name, request)
}

///|
pub async fn AfterDispatchContext::find_page(
  self : AfterDispatchContext,
  entity_name : String,
  match_exp~ : @storage.MatchExp = @storage.MatchExp::All,
  query~ : @storage.AttributeQuery = @storage.AttributeQuery::All,
  order_by~ : Array[@storage.OrderBy] = [],
  page~ : @storage.PageRequest,
  include_total~ : Bool = false,
  include_distance_as~ : String? = None,
  iterative_scan~ : @storage.HnswIterativeScan? = None,
) -> @storage.PageResult raise RuntimeError {
  self.reads.find_page(
    entity_name,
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
/// What `Controller::read_external_blob` reads, and what this transaction has written and not yet
/// committed, which that does not. If the descriptor is of a secret column, the content is taken out
/// of an error that is raised afterwards, as the column itself is.
pub async fn AfterDispatchContext::read_external_blob(
  self : AfterDispatchContext,
  descriptor : @storage.ExternalBlobDescriptor,
) -> Bytes raise @storage.ExternalBlobReadError {
  self.reads.read_external_blob(descriptor)
}

///|
/// Batch-hydrates cross-entity equi-join lookups onto cloned `records` using constant
/// $K$ parameterized SQL queries and automatic Pass 4 `@secret`/`@secretPii` redaction.
pub async fn AfterDispatchContext::hydrate_lookups(
  self : AfterDispatchContext,
  records : Array[@storage.Record],
  lookups : Array[@storage.EquiJoinLookupSpec],
) -> Array[@storage.Record] raise RuntimeError {
  self.reads.hydrate_lookups(records, lookups)
}

///|
/// Explicitly rejects nested `dispatch` calls from within `after_dispatch` handlers.
pub fn AfterDispatchContext::dispatch(
  self : AfterDispatchContext,
  nested_interaction_name : String,
  _ctx : InteractionContext,
) -> DispatchResult raise RuntimeError {
  raise RuntimeError::NestedDispatch(
    outer_interaction=self.interaction_name,
    nested_interaction=nested_interaction_name,
    message="Nested dispatch is not supported inside after_dispatch (outer=" +
      self.interaction_name +
      ", nested=" +
      nested_interaction_name +
      ")",
  )
}

///|
/// Maximum allowed recursion depth for follow-up dispatches initiated from
/// `PostCommitContext` handlers (prevents unbounded self-triggering post-commit loops).
pub let max_post_commit_dispatch_depth : Int32 = 16

///|
/// Non-transactional context passed to `post_commit` handlers strictly after `COMMIT`.
/// Borrows `controller` exclusively on the active invocation call stack so registered
/// post-commit closures never capture `Controller` (strictly Perceus cycle-free).
pub struct PostCommitContext {
  priv reads : HandlerReads
  priv controller : Controller
  priv post_commit_depth : Int32
  priv current_ms : Int64
  interaction_name : String
  event_id : String
  interaction_ctx : InteractionContext
  mutations : Array[@storage.RecordMutationEvent]
  after_dispatch_context : Map[String, Json]
}

///|
pub fn PostCommitContext::now_ms(self : PostCommitContext) -> Int64 {
  self.current_ms
}

///|
pub async fn PostCommitContext::find_records(
  self : PostCommitContext,
  entity_name : String,
  match_exp~ : @storage.MatchExp = @storage.MatchExp::All,
  query~ : @storage.AttributeQuery = @storage.AttributeQuery::All,
) -> Array[@storage.Record] raise RuntimeError {
  self.reads.find_records(entity_name, match_exp, query)
}

///|
pub async fn PostCommitContext::find_one(
  self : PostCommitContext,
  entity_name : String,
  match_exp : @storage.MatchExp,
  query~ : @storage.AttributeQuery = @storage.AttributeQuery::All,
) -> @storage.Record? raise RuntimeError {
  self.reads.find_one(entity_name, match_exp, query)
}

///|
pub async fn PostCommitContext::find_relations(
  self : PostCommitContext,
  relation_name : String,
  source_id~ : String? = None,
  target_id~ : String? = None,
) -> Array[@storage.Record] raise RuntimeError {
  self.reads.find_relations(relation_name, source_id, target_id)
}

///|
pub async fn PostCommitContext::get_global_value(
  self : PostCommitContext,
  key : String,
) -> @driver.SqlValue? raise RuntimeError {
  self.reads.get_global_value(key)
}

///|
pub async fn PostCommitContext::count(
  self : PostCommitContext,
  entity_name : String,
  match_exp~ : @storage.MatchExp = @storage.MatchExp::All,
) -> Int64 raise RuntimeError {
  self.reads.count(entity_name, match_exp)
}

///|
pub async fn PostCommitContext::aggregate(
  self : PostCommitContext,
  entity_name : String,
  request : @storage.AggregateRequest,
) -> Array[@storage.AggregateRow] raise RuntimeError {
  self.reads.aggregate(entity_name, request)
}

///|
pub async fn PostCommitContext::find_page(
  self : PostCommitContext,
  entity_name : String,
  match_exp~ : @storage.MatchExp = @storage.MatchExp::All,
  query~ : @storage.AttributeQuery = @storage.AttributeQuery::All,
  order_by~ : Array[@storage.OrderBy] = [],
  page~ : @storage.PageRequest,
  include_total~ : Bool = false,
  include_distance_as~ : String? = None,
  iterative_scan~ : @storage.HnswIterativeScan? = None,
) -> @storage.PageResult raise RuntimeError {
  self.reads.find_page(
    entity_name,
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
/// What `Controller::read_external_blob` reads. If the descriptor is of a secret column, the content
/// is taken out of an error that is raised afterwards, as the column itself is.
pub async fn PostCommitContext::read_external_blob(
  self : PostCommitContext,
  descriptor : @storage.ExternalBlobDescriptor,
) -> Bytes raise @storage.ExternalBlobReadError {
  self.reads.read_external_blob(descriptor)
}

///|
/// Batch-hydrates cross-entity equi-join lookups onto cloned `records` using constant
/// $K$ parameterized SQL queries and automatic Pass 4 `@secret`/`@secretPii` redaction.
pub async fn PostCommitContext::hydrate_lookups(
  self : PostCommitContext,
  records : Array[@storage.Record],
  lookups : Array[@storage.EquiJoinLookupSpec],
) -> Array[@storage.Record] raise RuntimeError {
  self.reads.hydrate_lookups(records, lookups)
}

///|
/// Dispatches a follow-up interaction strictly after the outer transaction has committed,
/// borrowing the owning `Controller` on the call stack (zero Perceus reference cycles)
/// with a hard recursion depth guard (`max_post_commit_dispatch_depth = 16`).
pub async fn PostCommitContext::dispatch(
  self : PostCommitContext,
  interaction_name : String,
  ctx : InteractionContext,
  options~ : DispatchOptions = DispatchOptions::default(),
) -> DispatchResult raise RuntimeError {
  if self.post_commit_depth >= max_post_commit_dispatch_depth {
    raise RuntimeError::ActionFailed(
      interaction=interaction_name,
      message="PostCommitContext dispatch recursion depth limit (" +
        max_post_commit_dispatch_depth.to_string() +
        ") exceeded while dispatching '" +
        interaction_name +
        "' from '" +
        self.interaction_name +
        "'",
    )
  }
  self.controller.dispatch_with_post_commit_depth(
    interaction_name,
    ctx,
    options~,
    post_commit_depth=self.post_commit_depth + 1,
  )
}

///|
/// Dispatches a follow-up `EventSource` strictly after the outer transaction has committed,
/// borrowing the owning `Controller` on the call stack (zero Perceus reference cycles)
/// with a hard recursion depth guard (`max_post_commit_dispatch_depth = 16`).
pub async fn PostCommitContext::dispatch_event_source(
  self : PostCommitContext,
  event_source_name : String,
  ctx : InteractionContext,
  options~ : DispatchOptions = DispatchOptions::default(),
) -> DispatchResult raise RuntimeError {
  if self.post_commit_depth >= max_post_commit_dispatch_depth {
    raise RuntimeError::ActionFailed(
      interaction=event_source_name,
      message="PostCommitContext dispatch_event_source recursion depth limit (" +
        max_post_commit_dispatch_depth.to_string() +
        ") exceeded while dispatching '" +
        event_source_name +
        "' from '" +
        self.interaction_name +
        "'",
    )
  }
  self.controller.dispatch_event_source_with_post_commit_depth(
    event_source_name,
    ctx,
    options~,
    post_commit_depth=self.post_commit_depth + 1,
  )
}

///|
/// Runs an atomic cross-table PII subject erasure strictly after the outer transaction has
/// committed, borrowing the owning `Controller` on the call stack (zero Perceus reference cycles).
pub async fn PostCommitContext::erase_subject(
  self : PostCommitContext,
  subject_kind : String,
  subject_id : String,
  mode : PiiErasureMode,
  options~ : DispatchOptions = DispatchOptions::default(),
) -> SubjectErasureReport raise RuntimeError {
  if self.post_commit_depth >= max_post_commit_dispatch_depth {
    raise RuntimeError::ActionFailed(
      interaction="erase_subject",
      message="PostCommitContext erase_subject recursion depth limit (" +
        max_post_commit_dispatch_depth.to_string() +
        ") exceeded from '" +
        self.interaction_name +
        "'",
    )
  }
  self.controller.erase_subject(subject_kind, subject_id, mode, options~)
}

///|
/// Non-transactional context passed to `RecordMutationSideEffect` handlers after `COMMIT`.
pub struct SideEffectContext {
  priv reads : HandlerReads
  priv current_ms : Int64
  side_effect_name : String
}

///|
pub fn SideEffectContext::now_ms(self : SideEffectContext) -> Int64 {
  self.current_ms
}

///|
pub async fn SideEffectContext::find_records(
  self : SideEffectContext,
  entity_name : String,
  match_exp~ : @storage.MatchExp = @storage.MatchExp::All,
  query~ : @storage.AttributeQuery = @storage.AttributeQuery::All,
) -> Array[@storage.Record] raise RuntimeError {
  self.reads.find_records(entity_name, match_exp, query)
}

///|
pub async fn SideEffectContext::find_one(
  self : SideEffectContext,
  entity_name : String,
  match_exp : @storage.MatchExp,
  query~ : @storage.AttributeQuery = @storage.AttributeQuery::All,
) -> @storage.Record? raise RuntimeError {
  self.reads.find_one(entity_name, match_exp, query)
}

///|
pub async fn SideEffectContext::find_relations(
  self : SideEffectContext,
  relation_name : String,
  source_id~ : String? = None,
  target_id~ : String? = None,
) -> Array[@storage.Record] raise RuntimeError {
  self.reads.find_relations(relation_name, source_id, target_id)
}

///|
pub async fn SideEffectContext::get_global_value(
  self : SideEffectContext,
  key : String,
) -> @driver.SqlValue? raise RuntimeError {
  self.reads.get_global_value(key)
}

///|
pub async fn SideEffectContext::count(
  self : SideEffectContext,
  entity_name : String,
  match_exp~ : @storage.MatchExp = @storage.MatchExp::All,
) -> Int64 raise RuntimeError {
  self.reads.count(entity_name, match_exp)
}

///|
pub async fn SideEffectContext::aggregate(
  self : SideEffectContext,
  entity_name : String,
  request : @storage.AggregateRequest,
) -> Array[@storage.AggregateRow] raise RuntimeError {
  self.reads.aggregate(entity_name, request)
}

///|
pub async fn SideEffectContext::find_page(
  self : SideEffectContext,
  entity_name : String,
  match_exp~ : @storage.MatchExp = @storage.MatchExp::All,
  query~ : @storage.AttributeQuery = @storage.AttributeQuery::All,
  order_by~ : Array[@storage.OrderBy] = [],
  page~ : @storage.PageRequest,
  include_total~ : Bool = false,
  include_distance_as~ : String? = None,
  iterative_scan~ : @storage.HnswIterativeScan? = None,
) -> @storage.PageResult raise RuntimeError {
  self.reads.find_page(
    entity_name,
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
/// What `Controller::read_external_blob` reads. If the descriptor is of a secret column, the content
/// is taken out of an error that is raised afterwards, as the column itself is.
pub async fn SideEffectContext::read_external_blob(
  self : SideEffectContext,
  descriptor : @storage.ExternalBlobDescriptor,
) -> Bytes raise @storage.ExternalBlobReadError {
  self.reads.read_external_blob(descriptor)
}

///|
/// Batch-hydrates cross-entity equi-join lookups onto cloned `records` using constant
/// $K$ parameterized SQL queries and automatic Pass 4 `@secret`/`@secretPii` redaction.
pub async fn SideEffectContext::hydrate_lookups(
  self : SideEffectContext,
  records : Array[@storage.Record],
  lookups : Array[@storage.EquiJoinLookupSpec],
) -> Array[@storage.Record] raise RuntimeError {
  self.reads.hydrate_lookups(records, lookups)
}

///|
priv struct PostCommitHandlerEntry {
  name : String
  /// Its context is given to it without the events, which it gets from the receiver.
  handler : @kept_events.Receiver[
    PostCommitContext,
    Array[@storage.RecordMutationEvent],
    Json?,
  ]
}

///|
/// Registers an in-transaction `after_dispatch` handler for `interaction_name`.
/// Runs inside the main transaction before `COMMIT`; raising an error rolls back the transaction.
pub fn Controller::register_after_dispatch(
  self : Controller,
  interaction_name : String,
  handler : async (AfterDispatchContext) -> Map[String, Json],
) -> Unit raise RuntimeError {
  require_name_in(
    AfterDispatch,
    interaction_name,
    dispatched_names(self.schema),
  )
  match self.after_dispatch_handlers.get(interaction_name) {
    Some(list) => list.push(handler)
    None => self.after_dispatch_handlers.set(interaction_name, [handler])
  }
}

///|
/// Registers a post-commit handler for `interaction_name`.
/// Runs strictly after the owning transaction commits; failures never roll back committed facts.
pub fn Controller::register_post_commit(
  self : Controller,
  interaction_name : String,
  handler : async (PostCommitContext) -> Json?,
  name~ : String = "__postCommit",
) -> Unit raise RuntimeError {
  require_name_in(PostCommit, interaction_name, dispatched_names(self.schema))
  self.require_commit(interaction_name)
  let entry : PostCommitHandlerEntry = {
    name,
    handler: @kept_events.Receiver::new((ctx, mutations) => {
      handler({ ..ctx, mutations, })
    }),
  }
  match self.post_commit_handlers.get(interaction_name) {
    Some(list) => list.push(entry)
    None => self.post_commit_handlers.set(interaction_name, [entry])
  }
}

///|
/// Registers the async handler implementation for a `RecordMutationSideEffect` declared in `Schema.side_effects`.
pub fn Controller::register_side_effect_handler(
  self : Controller,
  handler_name : String,
  handler : async (SideEffectContext, @storage.RecordMutationEvent) -> Json?,
) -> Unit raise RuntimeError {
  require_name_in(
    SideEffect,
    handler_name,
    [
      ..self.schema.side_effects.iter().map(it => it.handler_name).collect(),
      ..self.extra_side_effects.map(it => it.handler_name),
    ],
  )
  self.side_effect_handlers.set(
    handler_name,
    @kept_events.Receiver::new(handler),
  )
}

///|
/// Registers an additional `RecordMutationSideEffect` descriptor and its handler directly on the controller.
/// Like `Schema::compile`, raises `Unsupported` if other rows decide which rows are of its record,
/// because nothing would tell it of those that they let in or out.
pub fn Controller::register_record_mutation_side_effect(
  self : Controller,
  spec : @core.RecordMutationSideEffect,
  handler : async (SideEffectContext, @storage.RecordMutationEvent) -> Json?,
) -> Unit raise RuntimeError {
  let records = [
    ..self.schema.entities.iter().map(it => it.name).collect(),
    ..self.schema.relations.iter().map(it => it.name).collect(),
    @core.interaction_event_entity_name,
  ]
  require_name_in(WatchedRecord, spec.record_name, records)
  if self.schema.untold_changes_of(spec.record_name) is Some(detail) {
    raise Unsupported("the side effect '\{spec.name}': \{detail}")
  }
  if self.collect_side_effect_specs().iter().any(it => it.name == spec.name) {
    raise RuntimeError::Unsupported(
      "there is a side effect named '" +
      spec.name +
      "' already, and only one of a name runs",
    )
  }
  self.extra_side_effects.push(spec)
  self.register_side_effect_handler(spec.handler_name, handler)
}

///|
fn mutation_kind_matches(
  declared : ArrayView[@core.MutationEventKind],
  actual : @core.MutationEventKind,
) -> Bool {
  for kind in declared {
    if kind == @core.MutationEventKind::Any || kind == actual {
      return true
    }
  }
  false
}

///|
fn Controller::collect_side_effect_specs(
  self : Controller,
) -> Array[@core.RecordMutationSideEffect] {
  let out : Array[@core.RecordMutationSideEffect] = []
  let seen : Map[String, Bool] = Map([])
  for se in self.schema.side_effects {
    if !seen.contains(se.name) {
      seen.set(se.name, true)
      out.push(se)
    }
  }
  for se in self.extra_side_effects {
    if !seen.contains(se.name) {
      seen.set(se.name, true)
      out.push(se)
    }
  }
  out
}

///|
async fn Controller::run_post_commit_handlers(
  self : Controller,
  interaction_name : String,
  ctx : InteractionContext,
  event_id : String,
  events : @kept_events.KeptEvents,
  after_dispatch_context : Map[String, Json],
  results : Array[SideEffectResultEntry],
  failures : Array[PostCommitPhaseFailure],
  secret_keys~ : Map[String, Bool] = Map([]),
  secret_values~ : @secret_values.SecretValues = @secret_values.SecretValues::new(),
  post_commit_depth~ : Int32 = 0,
) -> Unit noraise {
  let entries = self.post_commit_handlers.get(interaction_name).unwrap_or([])
  let current_ms = self.clock.now_ms()
  let told_row = self.told_row()
  let reads : HandlerReads = {
    reader: Driver(self.driver),
    storage: self.storage,
    secret_values,
  }
  for entry in entries {
    let outcome = try {
      let value = entry.handler.tell(
        {
          reads,
          controller: self,
          post_commit_depth,
          current_ms,
          interaction_name,
          event_id,
          interaction_ctx: ctx,
          mutations: [],
          after_dispatch_context: detached_fields(after_dispatch_context),
        },
        events,
        told_row,
      )
      SideEffectExecutionOutcome::Succeeded(
        value.map(json => {
          @secret_values.json_without(
            handler_json(interaction_name, "result", json),
            secret_keys,
          )
        }),
      )
    } catch {
      err => Failed(post_commit_error_text(err, secret_values))
    }
    results.push({
      name: entry.name,
      record_name: None,
      record_id: None,
      mutation_kind: None,
      outcome,
    })
    if outcome is Failed(message) {
      failures.push({
        name: entry.name,
        record_name: None,
        record_id: None,
        mutation_kind: None,
        message,
      })
    }
  }
}

///|
async fn Controller::run_record_mutation_side_effects(
  self : Controller,
  events : @kept_events.KeptEvents,
  results : Array[SideEffectResultEntry],
  failures : Array[PostCommitPhaseFailure],
  secret_keys~ : Map[String, Bool] = Map([]),
  secret_values~ : @secret_values.SecretValues = @secret_values.SecretValues::new(),
) -> Unit noraise {
  let specs = self.collect_side_effect_specs()
  if specs.length() == 0 || events.is_empty() {
    return
  }
  let current_ms = self.clock.now_ms()
  let told_row = self.told_row()
  let reads : HandlerReads = {
    reader: Driver(self.driver),
    storage: self.storage,
    secret_values,
  }
  for event in events {
    for spec in specs {
      if spec.record_name != event.record_name() ||
        !mutation_kind_matches(spec.mutation_types, event.kind()) {
        continue
      }
      let outcome = match self.side_effect_handlers.get(spec.handler_name) {
        None =>
          SideEffectExecutionOutcome::Failed(
            "unregistered side-effect handler: " + spec.handler_name,
          )
        Some(handler) =>
          try {
            let value = handler.tell_one(
              { reads, current_ms, side_effect_name: spec.name, },
              event,
              told_row,
            )
            SideEffectExecutionOutcome::Succeeded(
              value.map(json => {
                @secret_values.json_without(
                  handler_json(spec.name, "result", json),
                  secret_keys,
                )
              }),
            )
          } catch {
            err => Failed(post_commit_error_text(err, secret_values))
          }
      }
      results.push({
        name: spec.name,
        record_name: Some(event.record_name()),
        record_id: Some(event.record_id()),
        mutation_kind: Some(event.kind()),
        outcome,
      })
      if outcome is Failed(message) {
        failures.push({
          name: spec.name,
          record_name: Some(event.record_name()),
          record_id: Some(event.record_id()),
          mutation_kind: Some(event.kind()),
          message,
        })
      }
    }
  }
}

///|
/// Executes Stage P (`post_commit` handlers -> `RecordMutationSideEffect`s -> `RuntimeHook::after_commit`)
/// outside the committed database transaction and returns the structured phase summary. Whatever
/// fails in it, the hooks included, is a failure of the phase and not of the dispatch.
/// `also_let_go` is as for `tell_committed`; `earlier_failures` are those of the telemetry of the
/// dispatch, which is sent before.
async fn Controller::run_post_commit_phase(
  self : Controller,
  interaction_name : String,
  ctx : InteractionContext,
  event_id : String,
  events : @kept_events.KeptEvents,
  after_dispatch_context : Map[String, Json],
  also_let_go~ : Array[String] = [],
  earlier_failures~ : Array[PostCommitPhaseFailure] = [],
  secret_keys~ : Map[String, Bool] = Map([]),
  secret_values~ : @secret_values.SecretValues = @secret_values.SecretValues::new(),
  post_commit_depth~ : Int32 = 0,
) -> (PostCommitPhase, Array[SideEffectResultEntry]) noraise {
  let results : Array[SideEffectResultEntry] = []
  let failures = earlier_failures.copy()
  self.run_post_commit_handlers(
    interaction_name,
    ctx,
    event_id,
    events,
    after_dispatch_context,
    results,
    failures,
    secret_keys~,
    secret_values~,
    post_commit_depth~,
  )
  self.run_record_mutation_side_effects(
    events,
    results,
    failures,
    secret_keys~,
    secret_values~,
  )
  failures.append(
    self.tell_committed(event_id, events, also_let_go~, secret_values~),
  )
  (PostCommitPhase::of(failures), results)
}

///|
/// Explicitly reruns the `post_commit` handlers for `interaction_name`, the name of an
/// interaction or of an event source, outside any active transaction. Does NOT run
/// `RecordMutationSideEffect`s.
/// Fails fast with `RuntimeError::PostCommitRerun` on invalid or unknown names.
pub async fn Controller::rerun_post_commit(
  self : Controller,
  interaction_name : String,
  ctx : InteractionContext,
  event_id~ : String = "",
  mutations~ : Array[@storage.RecordMutationEvent] = [],
  after_dispatch_context~ : Map[String, Json] = Map([]),
) -> PostCommitRerunResult raise RuntimeError {
  self.refuse_within("run again what follows a commit")
  if interaction_name.trim().length() == 0 {
    raise RuntimeError::PostCommitRerun(
      code=PostCommitRerunErrorCode::InvalidInput,
      record_name=Some(interaction_name),
      record_id=None,
      business_transaction_name=None,
      message="rerun_post_commit requires a non-empty interaction_name",
    )
  }
  let secret_keys = match self.schema.find_event_source(interaction_name) {
    _ if self.schema.find_interaction(interaction_name) is Some(_) =>
      collect_interaction_secret_keys(self.schema, interaction_name)
    Some(es) => {
      let keys = collect_all_schema_secret_keys(self.schema)
      for col in self.collect_event_source_secret_columns(es) {
        keys.set(col, true)
      }
      keys
    }
    None =>
      raise sanitize_runtime_error(
        RuntimeError::PostCommitRerun(
          code=PostCommitRerunErrorCode::UnknownRecordName,
          record_name=Some(interaction_name),
          record_id=None,
          business_transaction_name=None,
          message="neither an interaction nor an event source '" +
            interaction_name +
            "' is declared in the schema",
        ),
        [],
      )
  }
  let payload_secrets = if self.schema.find_interaction(interaction_name)
    is Some(_) {
    self.interaction_payload_secrets(interaction_name)
  } else {
    self.event_source_payload_secrets(interaction_name)
  }
  for name, value in after_dispatch_context {
    if @text.json_is_too_deep(value) {
      raise sanitize_runtime_error(
        RuntimeError::PostCommitRerun(
          code=PostCommitRerunErrorCode::InvalidInput,
          record_name=Some(interaction_name),
          record_id=None,
          business_transaction_name=None,
          message="after_dispatch_context '\{name}' \{@text.too_deep}",
        ),
        [],
      )
    }
  }
  let secret_values = self.collect_secret_values_from_context(
    ctx, secret_keys, payload_secrets,
  )
  collect_secret_values_from_events(
    self.schema.plan(),
    self.storage.table_map(@kernel.Cap::mint()),
    mutations,
    secret_values,
  )
  let redacted_ctx = self.redact_interaction_context_secrets(
    ctx, secret_keys, payload_secrets,
  )
  // The caller may change what it gave while a handler runs
  let events = @kept_events.KeptEvents::new(detached_events(mutations))
  let redacted_after_ctx = @secret_values.fields_without(
    after_dispatch_context, secret_keys,
  )
  let results : Array[SideEffectResultEntry] = []
  let failures : Array[PostCommitPhaseFailure] = []
  self.run_post_commit_handlers(
    interaction_name,
    redacted_ctx,
    event_id,
    events,
    redacted_after_ctx,
    results,
    failures,
    secret_keys~,
    secret_values~,
  )
  let phase = PostCommitPhase::of(failures)
  { effects: [], side_effect_results: results, post_commit_phase: phase, }
}

///|
/// Reconstructs a `Create` mutation event from the currently persisted entity or relation row
/// and reruns every matching `RecordMutationSideEffect` registered for `record_name`.
/// Does NOT run `post_commit` handlers.
/// Fails fast with `RuntimeError::PostCommitRerun` for invalid input, non-`Create` mutation kinds,
/// unknown record names, or nonexistent record IDs without polluting any failure ledger.
pub async fn Controller::rerun_create_mutation_side_effects(
  self : Controller,
  record_name : String,
  record_id : String,
  mutation_kind~ : @core.MutationEventKind = @core.MutationEventKind::Create,
) -> PostCommitRerunResult raise RuntimeError {
  self.refuse_within("run again what follows a commit")
  if record_name.trim().length() == 0 || record_id.trim().length() == 0 {
    raise sanitize_runtime_error(
      RuntimeError::PostCommitRerun(
        code=PostCommitRerunErrorCode::InvalidInput,
        record_name=Some(record_name),
        record_id=Some(record_id),
        business_transaction_name=None,
        message="rerun_create_mutation_side_effects requires non-empty record_name and record_id",
      ),
      [],
    )
  }
  if mutation_kind != @core.MutationEventKind::Create {
    raise sanitize_runtime_error(
      RuntimeError::PostCommitRerun(
        code=PostCommitRerunErrorCode::UnsupportedMutationType,
        record_name=Some(record_name),
        record_id=Some(record_id),
        business_transaction_name=None,
        message="only Create mutation events can be reconstructed for rerun; Update, Delete, and Any are unsupported without stored history",
      ),
      [],
    )
  }
  let is_entity = self.schema.find_entity(record_name) is Some(_)
  let is_relation = self.schema.find_relation(record_name) is Some(_)
  if !is_entity && !is_relation {
    raise sanitize_runtime_error(
      RuntimeError::PostCommitRerun(
        code=PostCommitRerunErrorCode::UnknownRecordName,
        record_name=Some(record_name),
        record_id=Some(record_id),
        business_transaction_name=None,
        message="record_name '" +
          record_name +
          "' is not in the compiled storage schema",
      ),
      [],
    )
  }
  let loaded_opt : @storage.Record? = if is_entity {
    self.storage.find_one(
      self.driver,
      record_name,
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(record_id)),
    ) catch {
      err => raise RuntimeError::Storage(err)
    }
  } else {
    let rels = self.storage.find_relations(self.driver, record_name) catch {
      err => raise RuntimeError::Storage(err)
    }
    let mut found : @storage.Record? = None
    for r in rels {
      if r.id() == Some(record_id) {
        found = Some(r)
        break
      }
    }
    found
  }
  let loaded = match loaded_opt {
    Some(r) => r
    None =>
      raise sanitize_runtime_error(
        RuntimeError::PostCommitRerun(
          code=PostCommitRerunErrorCode::RecordNotFound,
          record_name=Some(record_name),
          record_id=Some(record_id),
          business_transaction_name=None,
          message="no record exists for record_name='" +
            record_name +
            "' and id='" +
            record_id +
            "'",
        ),
        [],
      )
  }
  let reconstructed = @storage.RecordMutationEvent::new(
    kind=@core.MutationEventKind::Create,
    record_name~,
    record_id~,
    record=Some(loaded),
  )
  let secret_keys = collect_all_schema_secret_keys(self.schema)
  let secret_values = @secret_values.SecretValues::new()
  collect_secret_values_from_events(
    self.schema.plan(),
    self.storage.table_map(@kernel.Cap::mint()),
    [reconstructed],
    secret_values,
  )
  let events = @kept_events.KeptEvents::new([reconstructed])
  let results : Array[SideEffectResultEntry] = []
  let failures : Array[PostCommitPhaseFailure] = []
  self.run_record_mutation_side_effects(
    events,
    results,
    failures,
    secret_keys~,
    secret_values~,
  )
  let phase = PostCommitPhase::of(failures)
  {
    effects: self.told_events(events),
    side_effect_results: results,
    post_commit_phase: phase,
  }
}
