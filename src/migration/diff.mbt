///|
/// Category of a blocking change detected during migration planning or validation.
#derive(Eq, Debug)
pub(all) enum BlockingChangeKind {
  PhysicalPathMove
  UnsupportedDestructiveSchemaChange
  UnrebuildableComputation
  AsyncComputation
  DestructiveComputedOutput
}

///|
pub fn BlockingChangeKind::as_str(self : BlockingChangeKind) -> String {
  match self {
    BlockingChangeKind::PhysicalPathMove => "physical-path-move"
    BlockingChangeKind::UnsupportedDestructiveSchemaChange =>
      "unsupported-destructive-schema-change"
    BlockingChangeKind::UnrebuildableComputation => "unrebuildable-computation"
    BlockingChangeKind::AsyncComputation => "async-computation"
    BlockingChangeKind::DestructiveComputedOutput =>
      "destructive-computed-output"
  }
}

///|
/// Structured record describing a single migration-blocking condition.
#derive(Eq, Debug)
pub(all) struct StorageBlockingChange {
  kind : BlockingChangeKind
  logical_path : String
  computation_id : String?
  old_physical_path : String?
  new_physical_path : String?
  reason : String
}

///|
/// Kind of structural or constraint change in a migration diff.
#derive(Eq, Debug)
pub(all) enum ChangeType {
  Added
  Removed
  Changed
  Blocked
}

///|
pub fn ChangeType::as_str(self : ChangeType) -> String {
  match self {
    ChangeType::Added => "added"
    ChangeType::Removed => "removed"
    ChangeType::Changed => "changed"
    ChangeType::Blocked => "blocked"
  }
}

///|
/// Planned additive DDL operation executed before recomputation.
#derive(Eq, Debug)
pub(all) enum AdditiveDDLOp {
  CreateTable(
    table_name~ : String,
    logical_path~ : String,
    description~ : String,
  )
  AddColumn(
    table_name~ : String,
    column_name~ : String,
    logical_path~ : String,
    sqlite_type~ : String,
    postgres_type~ : String,
    description~ : String,
  )
}

///|
/// Planned managed constraint reconciliation change derived from live catalog comparison.
#derive(Eq, Debug)
pub(all) struct MigrationConstraintChange {
  change_type : ChangeType
  constraint_kind : @storage.ManagedConstraintKind
  object_type : @storage.ManagedConstraintObjectType
  table_name : String
  physical_name : String
  record_name : String?
  constraint_name : String?
  previous_definition : String?
  next_definition : String?
  requires_approval : Bool
  reason : String
}

///|
/// Planned default-value backfill for a newly added fact property on an existing record.
#derive(Eq, Debug)
pub(all) struct FactPropertyBackfillPlan {
  record_name : String
  property_name : String
  table_name : String
  column_name : String
  default_value_json : Json
}

///|
/// Complete schema-level plan computed from `(previous_manifest, next_manifest, live_catalog)`.
#derive(Eq, Debug)
pub(all) struct MigrationSchemaPlan {
  pre_recompute_ddl : Array[AdditiveDDLOp]
  text_collations : Array[TextCollationOp]
  column_promotions : Array[ColumnPromotionOp]
  constraint_changes : Array[MigrationConstraintChange]
  relation_index_changes : Array[RelationIndexChange]
  blocking_changes : Array[StorageBlockingChange]
  fact_property_backfills : Array[FactPropertyBackfillPlan]
}

///|
/// Classification of how a declared computation changed between two manifests.
#derive(Eq, Debug)
pub(all) enum ComputationChangeType {
  Added
  Removed
  Changed
  StateOnly
  PossiblyChanged
  Unchanged
}

///|
pub fn ComputationChangeType::as_str(self : ComputationChangeType) -> String {
  match self {
    ComputationChangeType::Added => "added"
    ComputationChangeType::Removed => "removed"
    ComputationChangeType::Changed => "changed"
    ComputationChangeType::StateOnly => "state-only"
    ComputationChangeType::PossiblyChanged => "possibly-changed"
    ComputationChangeType::Unchanged => "unchanged"
  }
}

///|
/// Planner recommendation for a computation change.
#derive(Eq, Debug)
pub(all) enum ComputationRecommendation {
  Rebuild
  Ignore
  NeedsReview
  Blocked
}

///|
pub fn ComputationRecommendation::as_str(
  self : ComputationRecommendation,
) -> String {
  match self {
    ComputationRecommendation::Rebuild => "rebuild"
    ComputationRecommendation::Ignore => "ignore"
    ComputationRecommendation::NeedsReview => "needs-review"
    ComputationRecommendation::Blocked => "blocked"
  }
}

///|
/// Operator approval decision for a computation change.
#derive(Eq, Debug)
pub(all) enum ComputationDecisionKind {
  Changed
  Unchanged
  StateOnly
  Unrebuildable
}

///|
pub fn ComputationDecisionKind::as_str(
  self : ComputationDecisionKind,
) -> String {
  match self {
    ComputationDecisionKind::Changed => "changed"
    ComputationDecisionKind::Unchanged => "unchanged"
    ComputationDecisionKind::StateOnly => "state-only"
    ComputationDecisionKind::Unrebuildable => "unrebuildable"
  }
}

///|
/// Strategy governing how pre-existing fact values are handled during a
/// fact-to-computation takeover.
#derive(Eq, Debug)
pub(all) enum TakeoverStrategy {
  TakeoverWithBackfill
  TakeoverPreserveExisting
}

///|
pub fn TakeoverStrategy::as_str(self : TakeoverStrategy) -> String {
  match self {
    TakeoverStrategy::TakeoverWithBackfill => "takeover-with-backfill"
    TakeoverStrategy::TakeoverPreserveExisting => "takeover-preserve-existing"
  }
}

///|
/// Parses a `MigrationDecision::ComputationTakeover.old_data_strategy` string,
/// accepting `"takeover-with-backfill"`, `"takeover-preserve-existing"`, and the
/// backward-compatible v1 alias `"discard-and-rebuild"` (mapped to `TakeoverWithBackfill`).
pub fn TakeoverStrategy::parse(raw : String) -> TakeoverStrategy? {
  match raw {
    "takeover-with-backfill" | "discard-and-rebuild" =>
      Some(TakeoverStrategy::TakeoverWithBackfill)
    "takeover-preserve-existing" =>
      Some(TakeoverStrategy::TakeoverPreserveExisting)
    _ => None
  }
}

///|
/// What becomes of the state the database has under the id of a computation the
/// previous version of the schema does not declare.
#derive(Eq, Debug)
pub(all) enum UnclaimedStateDecision {
  /// The computation goes on from it.
  Keep
  /// It is deleted, and the computation starts without any.
  Discard
}

///|
pub fn UnclaimedStateDecision::as_str(self : UnclaimedStateDecision) -> String {
  match self {
    Keep => "keep"
    Discard => "discard"
  }
}

///|
/// Target scope for a fact-to-computation takeover.
#derive(Eq, Debug)
pub(all) enum TakeoverTargetType {
  Property
  Properties
  Entity
  Relation
}

///|
pub fn TakeoverTargetType::as_str(self : TakeoverTargetType) -> String {
  match self {
    TakeoverTargetType::Property => "property"
    TakeoverTargetType::Properties => "properties"
    TakeoverTargetType::Entity => "entity"
    TakeoverTargetType::Relation => "relation"
  }
}

///|
fn is_property_takeover_target(tt : TakeoverTargetType) -> Bool {
  tt == TakeoverTargetType::Property || tt == TakeoverTargetType::Properties
}

///|
/// Seeding mode for a `ScopedSequence` initialization decision.
#derive(Eq, Debug)
pub(all) enum ScopedSequenceSeedMode {
  Max
  Replace
}

///|
pub fn ScopedSequenceSeedMode::as_str(self : ScopedSequenceSeedMode) -> String {
  match self {
    ScopedSequenceSeedMode::Max => "max"
    ScopedSequenceSeedMode::Replace => "replace"
  }
}

///|
/// Difference between two `StateMachine` state graphs.
#derive(Eq, Debug)
pub(all) struct StateGraphChange {
  removed_state_names : Array[String]
  added_state_names : Array[String]
  previous_initial_state_name : String
  next_initial_state_name : String
}

///|
/// Fine-grained change detection flags for a single computation entry.
#derive(Eq, Debug)
pub(all) struct ComputationDetected {
  data_deps_changed : Bool
  event_deps_changed : Bool
  args_changed : Bool
  output_signature_changed : Bool
  state_signature_changed : Bool
  state_graph_changed : Bool
  allocation_signature_changed : Bool
  function_signature_changed : Bool
  needs_event_rebuild_handler : Bool
  needs_async_completion_handler : Bool
}

///|
/// Single diff item surfaced in `MigrationDiff.changes`.
#derive(Eq, Debug)
pub(all) enum MigrationChange {
  Record(
    id~ : String,
    change_type~ : ChangeType,
    data_context~ : String,
    reason~ : String,
  )
  Property(
    id~ : String,
    change_type~ : ChangeType,
    data_context~ : String,
    reason~ : String,
  )
  Relation(
    id~ : String,
    change_type~ : ChangeType,
    data_context~ : String,
    reason~ : String,
  )
  Dictionary(
    id~ : String,
    change_type~ : ChangeType,
    data_context~ : String,
    reason~ : String,
  )
  FilteredPredicate(
    id~ : String,
    record_name~ : String,
    is_relation~ : Bool,
    data_context~ : String,
    previous_filter_json~ : Json?,
    next_filter_json~ : Json?,
    reason~ : String,
  )
  Computation(
    id~ : String,
    data_context~ : String,
    computation_type~ : String,
    change_type~ : ComputationChangeType,
    detected~ : ComputationDetected,
    recommendation~ : ComputationRecommendation,
    reason~ : String,
  )
  ComputationTakeover(
    id~ : String,
    data_context~ : String,
    computation_id~ : String,
    target_type~ : TakeoverTargetType,
    expected_existing_count~ : Int32,
    expected_host_count~ : Int32?,
    reason~ : String,
  )
  EmptyFactRecordRemoval(
    id~ : String,
    record_name~ : String,
    table_name~ : String,
    expected_count~ : Int32,
    reason~ : String,
  )
  Storage(
    id~ : String,
    change_type~ : ChangeType,
    data_context~ : String,
    reason~ : String,
  )
  ColumnPromotion(
    id~ : String,
    table_name~ : String,
    column_name~ : String,
    data_context~ : String,
    evolution_kind~ : ColumnEvolutionKind,
    old_logical_kind~ : String,
    new_logical_kind~ : String,
    old_nullable~ : Bool,
    new_nullable~ : Bool,
    reason~ : String,
  )
  /// `columns` of the table are given the collation of text; see
  /// `TextCollationOp`.
  TextCollation(
    id~ : String,
    table_name~ : String,
    columns~ : Array[String],
    data_context~ : String,
    reason~ : String,
  )
  Constraint(
    id~ : String,
    change_type~ : ChangeType,
    data_context~ : String,
    constraint_kind~ : @storage.ManagedConstraintKind,
    table_name~ : String,
    physical_name~ : String,
    previous_definition~ : String?,
    next_definition~ : String?,
    reason~ : String,
  )
}

///|
/// Required review item generated by `generate_migration_diff` and enforced by `validate_approved_diff`.
#derive(Eq, Debug)
pub(all) enum MigrationDecisionRequirement {
  Computation(
    id~ : String,
    data_context~ : String,
    recommended_decision~ : ComputationDecisionKind,
    reason~ : String,
  )
  ComputationTakeover(
    data_context~ : String,
    computation_id~ : String,
    target_type~ : TakeoverTargetType,
    old_data_strategy~ : String,
    expected_existing_count~ : Int32,
    expected_host_count~ : Int32?,
    destructive_scope_ref~ : String?,
    reason~ : String,
  )
  EventRebuildHandler(data_context~ : String, reason~ : String)
  StateGraphMapping(
    data_context~ : String,
    removed_state_names~ : Array[String],
    added_state_names~ : Array[String],
    next_node_names~ : Array[String],
    previous_initial_state_name~ : String,
    next_initial_state_name~ : String,
    reason~ : String,
  )
  AsyncCompletionHandler(data_context~ : String, reason~ : String)
  DestructiveScope(
    data_context~ : String,
    record_name~ : String?,
    ids~ : Array[String],
    reason~ : String,
  )
  EmptyFactRecordRemoval(
    record_name~ : String,
    table_name~ : String,
    expected_count~ : Int32,
    reason~ : String,
  )
  ScopedSequenceSeed(
    id~ : String,
    data_context~ : String,
    sequence_name~ : String,
    host_record~ : String,
    target_property~ : String,
    scope_signature~ : String,
    value_path~ : String,
    mode~ : ScopedSequenceSeedMode,
    reason~ : String,
  )
  ScopedSequenceNoSeed(
    id~ : String,
    data_context~ : String,
    sequence_name~ : String,
    host_record~ : String,
    target_property~ : String,
    scope_signature~ : String,
    expected_host_count~ : Int32,
    reason~ : String,
  )
  ConstraintRemoval(
    table_name~ : String,
    physical_name~ : String,
    constraint_kind~ : @storage.ManagedConstraintKind,
    previous_definition~ : String,
    record_name~ : String?,
    constraint_name~ : String?,
    reason~ : String,
  )
  /// `entries` pieces of state and timers that wait are in the database under
  /// the id of a computation the previous version does not declare.
  UnclaimedComputationState(
    computation_id~ : String,
    data_context~ : String,
    entries~ : Int32,
    reason~ : String,
  )
  /// `entries` pieces of work of the declaration `name` on `host_record` are not
  /// finished, and the next version has no declaration that would take them up.
  UnfinishedWork(
    kind~ : UnfinishedWorkKind,
    name~ : String,
    host_record~ : String,
    topics~ : Array[String],
    entries~ : Int64,
    reason~ : String,
  )
  /// The database has `entries` links of `relation`, `place` says where, that no relation
  /// of the next version would read. Those in `rename_to` can take them over.
  UnclaimedLinks(
    relation~ : String,
    place~ : String,
    entries~ : Int64,
    rename_to~ : Array[String],
    reason~ : String,
  )
}

///|
/// Operator approval decision recorded in `MigrationDiff.decisions`.
#derive(Eq, Debug)
pub(all) enum MigrationDecision {
  Computation(
    id~ : String,
    data_context~ : String,
    decision~ : ComputationDecisionKind,
    reason~ : String,
  )
  ComputationTakeover(
    data_context~ : String,
    computation_id~ : String,
    target_type~ : TakeoverTargetType,
    old_data_strategy~ : String,
    expected_existing_count~ : Int32,
    expected_host_count~ : Int32?,
    destructive_scope_ref~ : String?,
    reason~ : String,
  )
  EventRebuildHandler(
    data_context~ : String,
    handler_ref~ : String,
    reason~ : String,
  )
  StateGraphMapping(
    data_context~ : String,
    mapping~ : Map[String, String?],
    reason~ : String,
  )
  AsyncCompletionHandler(
    data_context~ : String,
    handler_ref~ : String,
    reason~ : String,
  )
  DestructiveScope(
    data_context~ : String,
    record_name~ : String?,
    ids~ : Array[String],
    reason~ : String,
  )
  EmptyFactRecordRemoval(
    record_name~ : String,
    table_name~ : String,
    expected_count~ : Int32,
    reason~ : String,
  )
  ScopedSequenceSeed(
    id~ : String,
    data_context~ : String,
    sequence_name~ : String,
    host_record~ : String,
    target_property~ : String,
    scope_signature~ : String,
    value_path~ : String,
    mode~ : ScopedSequenceSeedMode,
    reason~ : String,
  )
  ScopedSequenceNoSeed(
    id~ : String,
    data_context~ : String,
    sequence_name~ : String,
    host_record~ : String,
    target_property~ : String,
    scope_signature~ : String,
    expected_host_count~ : Int32,
    reason~ : String,
  )
  ConstraintRemoval(
    table_name~ : String,
    physical_name~ : String,
    constraint_kind~ : @storage.ManagedConstraintKind,
    previous_definition~ : String,
    record_name~ : String?,
    constraint_name~ : String?,
    reason~ : String,
  )
  UnclaimedComputationState(
    computation_id~ : String,
    data_context~ : String,
    decision~ : UnclaimedStateDecision,
    reason~ : String,
  )
  /// Also on work that is finished by the time the migration comes to it.
  UnfinishedWork(
    kind~ : UnfinishedWorkKind,
    name~ : String,
    host_record~ : String,
    decision~ : UnfinishedWorkDecision,
    reason~ : String,
  )
  UnclaimedLinks(
    relation~ : String,
    decision~ : UnclaimedLinksDecision,
    reason~ : String,
  )
}

///|
/// Destructive deletion scope entry attached to `MigrationSafetyReview`.
#derive(Eq, Debug)
pub(all) struct DestructiveScopeEntry {
  data_context : String
  record_name : String?
  ids : Array[String]
  count : Int32
  reason : String
}

///|
/// Summary entry for a fact-to-computation takeover in `MigrationDiffSummary`.
#derive(Eq, Debug)
pub(all) struct ComputationTakeoverSummary {
  data_context : String
  computation_id : String
  target_type : TakeoverTargetType
  expected_existing_count : Int32
  expected_host_count : Int32?
}

///|
/// High-level summary counts for a generated or approved `MigrationDiff`.
#derive(Eq, Debug)
pub(all) struct MigrationDiffSummary {
  change_count : Int32
  required_decision_count : Int32
  blocking_change_count : Int32
  computation_takeovers : Array[ComputationTakeoverSummary]
}

///|
/// Safety section of a `MigrationDiff` listing blocking changes and destructive scopes.
#derive(Eq, Debug)
pub(all) struct MigrationSafetyReview {
  blocking_changes : Array[StorageBlockingChange]
  destructive_scopes : Array[DestructiveScopeEntry]
}

///|
/// Lifecycle status of a `MigrationDiff` document.
#derive(Eq, Debug)
pub(all) enum MigrationDiffStatus {
  Generated
  Approved
}

///|
pub fn MigrationDiffStatus::as_str(self : MigrationDiffStatus) -> String {
  match self {
    MigrationDiffStatus::Generated => "generated"
    MigrationDiffStatus::Approved => "approved"
  }
}

///|
/// Immutable, canonically hashed migration diff & approval document.
#derive(Eq, Debug)
pub(all) struct MigrationDiff {
  version : Int32
  status : MigrationDiffStatus
  from_model_hash : String
  to_model_hash : String
  diff_hash : String
  generator_version : String
  summary : MigrationDiffSummary
  changes : Array[MigrationChange]
  required_decisions : Array[MigrationDecisionRequirement]
  decisions : Array[MigrationDecision]
  safety : MigrationSafetyReview
  compatibility : MigrationCompatibility
}

///|
/// Options controlling `MigrationEngine::generate_migration_diff`.
#derive(Eq, Debug)
pub(all) struct GenerateMigrationDiffOptions {
  include_destructive_scope : Bool
  dry_run : Bool
  seed_mode : ScopedSequenceSeedMode
}

///|
pub fn GenerateMigrationDiffOptions::default() -> GenerateMigrationDiffOptions {
  {
    include_destructive_scope: true,
    dry_run: true,
    seed_mode: ScopedSequenceSeedMode::Max,
  }
}

///|
pub fn GenerateMigrationDiffOptions::new(
  include_destructive_scope~ : Bool = true,
  dry_run~ : Bool = true,
  seed_mode~ : ScopedSequenceSeedMode = ScopedSequenceSeedMode::Max,
) -> GenerateMigrationDiffOptions {
  { include_destructive_scope, dry_run, seed_mode, }
}

///|
/// Transient context passed to migration event-rebuild and async-completion handlers.
/// `MigrationHandlerContext::new` gives it a copy of the row: the migration goes on
/// from the row it read, whatever the handler does to `record`.
pub(all) struct MigrationHandlerContext {
  controller : @runtime.Controller
  data_context : String
  record : @storage.Record?
  persisted_state : String?
}

///|
pub fn MigrationHandlerContext::new(
  controller : @runtime.Controller,
  data_context : String,
  record~ : @storage.Record? = None,
  persisted_state~ : String? = None,
) -> MigrationHandlerContext {
  {
    controller,
    data_context,
    record: record.map(fn(row) { row.clone() }),
    persisted_state,
  }
}

///|
pub type EventRebuildHandlerFn = async (MigrationHandlerContext) -> @driver.SqlValue? raise MigrationError

///|
pub type AsyncCompletionHandlerFn = async (MigrationHandlerContext) -> @driver.SqlValue? raise MigrationError

///|
pub type DefaultGeneratorFn = (String, String, @storage.Record, Int64) -> @driver.SqlValue raise MigrationError

///|
pub type StateValueMigrationFn = (
  @driver.SqlValue?,
  @storage.RecordMutationEvent?,
) -> @driver.SqlValue raise @runtime.RuntimeError

///|
/// External handler callbacks supplied to `validate_approved_diff` and `migrate`.
pub(all) struct MigrationHandlers {
  event_rebuild : Map[String, EventRebuildHandlerFn]
  async_completion : Map[String, AsyncCompletionHandlerFn]
  default_generators : Map[String, DefaultGeneratorFn]
  state_values : Map[String, StateValueMigrationFn]
}

///|
pub fn MigrationHandlers::empty() -> MigrationHandlers {
  {
    event_rebuild: Map([]),
    async_completion: Map([]),
    default_generators: Map([]),
    state_values: Map([]),
  }
}

///|
pub fn MigrationHandlers::new(
  event_rebuild~ : Map[String, EventRebuildHandlerFn] = Map([]),
  async_completion~ : Map[String, AsyncCompletionHandlerFn] = Map([]),
  default_generators~ : Map[String, DefaultGeneratorFn] = Map([]),
  state_values~ : Map[String, StateValueMigrationFn] = Map([]),
) -> MigrationHandlers {
  { event_rebuild, async_completion, default_generators, state_values, }
}

///|
/// Single computation entry scheduled in a migration recomputation plan.
#derive(Eq, Debug)
pub(all) struct ComputationRebuildItem {
  computation_id : String
  data_context : String
  rebuild_state : Bool
  rebuild_output : Bool
  is_seed : Bool
}

///|
/// Complete validated dry-run migration plan returned by `validate_approved_diff`.
#derive(Eq, Debug)
pub(all) struct DryRunPlan {
  diff : MigrationDiff
  schema_plan : MigrationSchemaPlan
  rebuild_plan : Array[ComputationRebuildItem]
  blocking_changes : Array[StorageBlockingChange]
  final_compatibility : MigrationCompatibility
  deletion_scope : Array[DestructiveScopeEntry]
}

///|
fn quote_sql_ident(name : String) -> String {
  let buf = StringBuilder()
  buf.write_char('\u{22}')
  for c in name.to_array() {
    if c == '\u{22}' {
      buf.write_string("\"\"")
    } else {
      buf.write_char(c)
    }
  }
  buf.write_char('\u{22}')
  buf.to_string()
}

///|
fn sql_value_to_int32(val : @driver.SqlValue) -> Int32 {
  match val {
    @driver.SqlValue::Int(v) => v.to_int()
    @driver.SqlValue::Float(f) => f.to_int()
    @driver.SqlValue::Text(s) => {
      let mut acc = 0
      let mut neg = false
      let chars = s.trim().to_owned().to_array()
      for i = 0; i < chars.length(); i = i + 1 {
        let c = chars[i]
        if i == 0 && c == '-' {
          neg = true
        } else if c >= '0' && c <= '9' {
          acc = acc * 10 + (c.to_int() - '0'.to_int())
        } else {
          break
        }
      }
      if neg {
        -acc
      } else {
        acc
      }
    }
    _ => 0
  }
}

///|
fn sql_value_to_id_string(val : @driver.SqlValue) -> String {
  match val {
    @driver.SqlValue::Text(s) => s
    @driver.SqlValue::Int(v) => v.to_string()
    @driver.SqlValue::Float(f) => f.to_string()
    @driver.SqlValue::Decimal(d) => d.to_string()
    @driver.SqlValue::Bool(b) => if b { "true" } else { "false" }
    _ => ""
  }
}

///|
fn blocking_change_to_json(b : StorageBlockingChange) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("kind", Json::string(b.kind.as_str()))
  obj.set("logical_path", Json::string(b.logical_path))
  obj.set("computation_id", opt_string_to_json(b.computation_id))
  obj.set("old_physical_path", opt_string_to_json(b.old_physical_path))
  obj.set("new_physical_path", opt_string_to_json(b.new_physical_path))
  obj.set("reason", Json::string(b.reason))
  Json::object(obj)
}

///|
fn computation_detected_to_json(d : ComputationDetected) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("data_deps_changed", Json::boolean(d.data_deps_changed))
  obj.set("event_deps_changed", Json::boolean(d.event_deps_changed))
  obj.set("args_changed", Json::boolean(d.args_changed))
  obj.set("output_signature_changed", Json::boolean(d.output_signature_changed))
  obj.set("state_signature_changed", Json::boolean(d.state_signature_changed))
  obj.set("state_graph_changed", Json::boolean(d.state_graph_changed))
  obj.set(
    "allocation_signature_changed",
    Json::boolean(d.allocation_signature_changed),
  )
  obj.set(
    "function_signature_changed",
    Json::boolean(d.function_signature_changed),
  )
  obj.set(
    "needs_event_rebuild_handler",
    Json::boolean(d.needs_event_rebuild_handler),
  )
  obj.set(
    "needs_async_completion_handler",
    Json::boolean(d.needs_async_completion_handler),
  )
  Json::object(obj)
}

///|
fn migration_change_to_json(c : MigrationChange) -> Json {
  let obj : Map[String, Json] = Map([])
  match c {
    MigrationChange::Record(id~, change_type~, data_context~, reason~) => {
      obj.set("kind", Json::string("record"))
      obj.set("id", Json::string(id))
      obj.set("change_type", Json::string(change_type.as_str()))
      obj.set("data_context", Json::string(data_context))
      obj.set("reason", Json::string(reason))
    }
    MigrationChange::Property(id~, change_type~, data_context~, reason~) => {
      obj.set("kind", Json::string("property"))
      obj.set("id", Json::string(id))
      obj.set("change_type", Json::string(change_type.as_str()))
      obj.set("data_context", Json::string(data_context))
      obj.set("reason", Json::string(reason))
    }
    MigrationChange::Relation(id~, change_type~, data_context~, reason~) => {
      obj.set("kind", Json::string("relation"))
      obj.set("id", Json::string(id))
      obj.set("change_type", Json::string(change_type.as_str()))
      obj.set("data_context", Json::string(data_context))
      obj.set("reason", Json::string(reason))
    }
    MigrationChange::Dictionary(id~, change_type~, data_context~, reason~) => {
      obj.set("kind", Json::string("dictionary"))
      obj.set("id", Json::string(id))
      obj.set("change_type", Json::string(change_type.as_str()))
      obj.set("data_context", Json::string(data_context))
      obj.set("reason", Json::string(reason))
    }
    MigrationChange::FilteredPredicate(
      id~,
      record_name~,
      is_relation~,
      data_context~,
      previous_filter_json~,
      next_filter_json~,
      reason~,
    ) => {
      obj.set("kind", Json::string("filtered-predicate"))
      obj.set("id", Json::string(id))
      obj.set("record_name", Json::string(record_name))
      obj.set("is_relation", Json::boolean(is_relation))
      obj.set("data_context", Json::string(data_context))
      obj.set("previous_filter", opt_json_to_json(previous_filter_json))
      obj.set("next_filter", opt_json_to_json(next_filter_json))
      obj.set("reason", Json::string(reason))
    }
    MigrationChange::Computation(
      id~,
      data_context~,
      computation_type~,
      change_type~,
      detected~,
      recommendation~,
      reason~,
    ) => {
      obj.set("kind", Json::string("computation"))
      obj.set("id", Json::string(id))
      obj.set("data_context", Json::string(data_context))
      obj.set("computation_type", Json::string(computation_type))
      obj.set("change_type", Json::string(change_type.as_str()))
      obj.set("detected", computation_detected_to_json(detected))
      obj.set("recommendation", Json::string(recommendation.as_str()))
      obj.set("reason", Json::string(reason))
    }
    MigrationChange::ComputationTakeover(
      id~,
      data_context~,
      computation_id~,
      target_type~,
      expected_existing_count~,
      expected_host_count~,
      reason~,
    ) => {
      obj.set("kind", Json::string("computation-takeover"))
      obj.set("id", Json::string(id))
      obj.set("data_context", Json::string(data_context))
      obj.set("computation_id", Json::string(computation_id))
      obj.set("target_type", Json::string(target_type.as_str()))
      obj.set(
        "expected_existing_count",
        Json::number(expected_existing_count.to_double()),
      )
      obj.set(
        "expected_host_count",
        match expected_host_count {
          Some(c) => Json::number(c.to_double())
          None => Json::null()
        },
      )
      obj.set("reason", Json::string(reason))
    }
    MigrationChange::EmptyFactRecordRemoval(
      id~,
      record_name~,
      table_name~,
      expected_count~,
      reason~,
    ) => {
      obj.set("kind", Json::string("empty-fact-record-removal"))
      obj.set("id", Json::string(id))
      obj.set("record_name", Json::string(record_name))
      obj.set("table_name", Json::string(table_name))
      obj.set("expected_count", Json::number(expected_count.to_double()))
      obj.set("reason", Json::string(reason))
    }
    MigrationChange::Storage(id~, change_type~, data_context~, reason~) => {
      obj.set("kind", Json::string("storage"))
      obj.set("id", Json::string(id))
      obj.set("change_type", Json::string(change_type.as_str()))
      obj.set("data_context", Json::string(data_context))
      obj.set("reason", Json::string(reason))
    }
    MigrationChange::ColumnPromotion(
      id~,
      table_name~,
      column_name~,
      data_context~,
      evolution_kind~,
      old_logical_kind~,
      new_logical_kind~,
      old_nullable~,
      new_nullable~,
      reason~,
    ) => {
      obj.set("kind", Json::string("column-promotion"))
      obj.set("id", Json::string(id))
      obj.set("table_name", Json::string(table_name))
      obj.set("column_name", Json::string(column_name))
      obj.set("data_context", Json::string(data_context))
      obj.set("evolution_kind", Json::string(evolution_kind.as_str()))
      obj.set("old_logical_kind", Json::string(old_logical_kind))
      obj.set("new_logical_kind", Json::string(new_logical_kind))
      obj.set("old_nullable", Json::boolean(old_nullable))
      obj.set("new_nullable", Json::boolean(new_nullable))
      obj.set("reason", Json::string(reason))
    }
    TextCollation(id~, table_name~, columns~, data_context~, reason~) => {
      obj.set("kind", Json::string("text-collation"))
      obj.set("id", Json::string(id))
      obj.set("table_name", Json::string(table_name))
      obj.set("columns", string_array_to_json(columns))
      obj.set("data_context", Json::string(data_context))
      obj.set("reason", Json::string(reason))
    }
    MigrationChange::Constraint(
      id~,
      change_type~,
      data_context~,
      constraint_kind~,
      table_name~,
      physical_name~,
      previous_definition~,
      next_definition~,
      reason~,
    ) => {
      obj.set("kind", Json::string("constraint"))
      obj.set("id", Json::string(id))
      obj.set("change_type", Json::string(change_type.as_str()))
      obj.set("data_context", Json::string(data_context))
      obj.set(
        "constraint_kind",
        Json::string(managed_constraint_kind_str(constraint_kind)),
      )
      obj.set("table_name", Json::string(table_name))
      obj.set("physical_name", Json::string(physical_name))
      obj.set("previous_definition", opt_string_to_json(previous_definition))
      obj.set("next_definition", opt_string_to_json(next_definition))
      obj.set("reason", Json::string(reason))
    }
  }
  Json::object(obj)
}

///|
fn requirement_to_json(req : MigrationDecisionRequirement) -> Json {
  let obj : Map[String, Json] = Map([])
  match req {
    MigrationDecisionRequirement::Computation(
      id~,
      data_context~,
      recommended_decision~,
      reason~,
    ) => {
      obj.set("kind", Json::string("computation"))
      obj.set("id", Json::string(id))
      obj.set("data_context", Json::string(data_context))
      obj.set(
        "recommended_decision",
        Json::string(recommended_decision.as_str()),
      )
      obj.set("reason", Json::string(reason))
    }
    MigrationDecisionRequirement::ComputationTakeover(
      data_context~,
      computation_id~,
      target_type~,
      old_data_strategy~,
      expected_existing_count~,
      expected_host_count~,
      destructive_scope_ref~,
      reason~,
    ) => {
      obj.set("kind", Json::string("computation-takeover"))
      obj.set("data_context", Json::string(data_context))
      obj.set("computation_id", Json::string(computation_id))
      obj.set("target_type", Json::string(target_type.as_str()))
      obj.set("old_data_strategy", Json::string(old_data_strategy))
      obj.set(
        "expected_existing_count",
        Json::number(expected_existing_count.to_double()),
      )
      obj.set(
        "expected_host_count",
        match expected_host_count {
          Some(c) => Json::number(c.to_double())
          None => Json::null()
        },
      )
      obj.set(
        "destructive_scope_ref",
        opt_string_to_json(destructive_scope_ref),
      )
      obj.set("reason", Json::string(reason))
    }
    MigrationDecisionRequirement::EventRebuildHandler(data_context~, reason~) => {
      obj.set("kind", Json::string("event-rebuild-handler"))
      obj.set("data_context", Json::string(data_context))
      obj.set("reason", Json::string(reason))
    }
    MigrationDecisionRequirement::StateGraphMapping(
      data_context~,
      removed_state_names~,
      added_state_names~,
      next_node_names~,
      previous_initial_state_name~,
      next_initial_state_name~,
      reason~,
    ) => {
      obj.set("kind", Json::string("state-graph-mapping"))
      obj.set("data_context", Json::string(data_context))
      obj.set(
        "removed_state_names",
        string_array_to_json(sorted_strings(removed_state_names)),
      )
      obj.set(
        "added_state_names",
        string_array_to_json(sorted_strings(added_state_names)),
      )
      obj.set(
        "next_node_names",
        string_array_to_json(sorted_strings(next_node_names)),
      )
      obj.set(
        "previous_initial_state_name",
        Json::string(previous_initial_state_name),
      )
      obj.set("next_initial_state_name", Json::string(next_initial_state_name))
      obj.set("reason", Json::string(reason))
    }
    MigrationDecisionRequirement::AsyncCompletionHandler(data_context~, reason~) => {
      obj.set("kind", Json::string("async-completion-handler"))
      obj.set("data_context", Json::string(data_context))
      obj.set("reason", Json::string(reason))
    }
    MigrationDecisionRequirement::DestructiveScope(
      data_context~,
      record_name~,
      ids~,
      reason~,
    ) => {
      obj.set("kind", Json::string("destructive-scope"))
      obj.set("data_context", Json::string(data_context))
      obj.set("record_name", opt_string_to_json(record_name))
      obj.set("ids", string_array_to_json(sorted_strings(ids)))
      obj.set("reason", Json::string(reason))
    }
    MigrationDecisionRequirement::UnclaimedComputationState(
      computation_id~,
      data_context~,
      entries~,
      reason~,
    ) => {
      obj.set("kind", Json::string("unclaimed-computation-state"))
      obj.set("computation_id", Json::string(computation_id))
      obj.set("data_context", Json::string(data_context))
      obj.set("entries", Json::number(entries.to_double()))
      obj.set("reason", Json::string(reason))
    }
    MigrationDecisionRequirement::UnfinishedWork(
      kind~,
      name~,
      host_record~,
      topics~,
      entries~,
      reason~,
    ) => {
      obj.set("kind", Json::string("unfinished-work"))
      obj.set("work_kind", Json::string(kind.as_str()))
      obj.set("name", Json::string(name))
      obj.set("host_record", Json::string(host_record))
      obj.set("topics", string_array_to_json(topics))
      obj.set("entries", @text.json_of_int(entries))
      obj.set("reason", Json::string(reason))
    }
    MigrationDecisionRequirement::UnclaimedLinks(
      relation~,
      place~,
      entries~,
      rename_to~,
      reason~,
    ) => {
      obj.set("kind", Json::string("unclaimed-links"))
      obj.set("relation", Json::string(relation))
      obj.set("place", Json::string(place))
      obj.set("entries", @text.json_of_int(entries))
      obj.set("rename_to", string_array_to_json(rename_to))
      obj.set("reason", Json::string(reason))
    }
    MigrationDecisionRequirement::EmptyFactRecordRemoval(
      record_name~,
      table_name~,
      expected_count~,
      reason~,
    ) => {
      obj.set("kind", Json::string("empty-fact-record-removal"))
      obj.set("record_name", Json::string(record_name))
      obj.set("table_name", Json::string(table_name))
      obj.set("expected_count", Json::number(expected_count.to_double()))
      obj.set("reason", Json::string(reason))
    }
    MigrationDecisionRequirement::ScopedSequenceSeed(
      id~,
      data_context~,
      sequence_name~,
      host_record~,
      target_property~,
      scope_signature~,
      value_path~,
      mode~,
      reason~,
    ) => {
      obj.set("kind", Json::string("scoped-sequence-seed"))
      obj.set("id", Json::string(id))
      obj.set("data_context", Json::string(data_context))
      obj.set("sequence_name", Json::string(sequence_name))
      obj.set("host_record", Json::string(host_record))
      obj.set("target_property", Json::string(target_property))
      obj.set("scope_signature", Json::string(scope_signature))
      obj.set("value_path", Json::string(value_path))
      obj.set("mode", Json::string(mode.as_str()))
      obj.set("reason", Json::string(reason))
    }
    MigrationDecisionRequirement::ScopedSequenceNoSeed(
      id~,
      data_context~,
      sequence_name~,
      host_record~,
      target_property~,
      scope_signature~,
      expected_host_count~,
      reason~,
    ) => {
      obj.set("kind", Json::string("scoped-sequence-no-seed"))
      obj.set("id", Json::string(id))
      obj.set("data_context", Json::string(data_context))
      obj.set("sequence_name", Json::string(sequence_name))
      obj.set("host_record", Json::string(host_record))
      obj.set("target_property", Json::string(target_property))
      obj.set("scope_signature", Json::string(scope_signature))
      obj.set(
        "expected_host_count",
        Json::number(expected_host_count.to_double()),
      )
      obj.set("reason", Json::string(reason))
    }
    MigrationDecisionRequirement::ConstraintRemoval(
      table_name~,
      physical_name~,
      constraint_kind~,
      previous_definition~,
      record_name~,
      constraint_name~,
      reason~,
    ) => {
      obj.set("kind", Json::string("constraint-removal"))
      obj.set("table_name", Json::string(table_name))
      obj.set("physical_name", Json::string(physical_name))
      obj.set(
        "constraint_kind",
        Json::string(managed_constraint_kind_str(constraint_kind)),
      )
      obj.set("previous_definition", Json::string(previous_definition))
      obj.set("record_name", opt_string_to_json(record_name))
      obj.set("constraint_name", opt_string_to_json(constraint_name))
      obj.set("reason", Json::string(reason))
    }
  }
  Json::object(obj)
}

///|
fn destructive_scope_entry_to_json(s : DestructiveScopeEntry) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("data_context", Json::string(s.data_context))
  obj.set("record_name", opt_string_to_json(s.record_name))
  obj.set("ids", string_array_to_json(sorted_strings(s.ids)))
  obj.set("count", Json::number(s.count.to_double()))
  obj.set("reason", Json::string(s.reason))
  Json::object(obj)
}

///|
/// Computes the deterministic SHA-256 hash over the immutable reviewable content of a
/// `MigrationDiff` (excluding `status`, `decisions`, and `diff_hash` itself).
/// Any tampering with `changes`, `required_decisions`, `safety`, `from_model_hash`,
/// or `to_model_hash` alters the hash and is caught by `validate_approved_diff`.
pub fn compute_migration_diff_hash(diff : MigrationDiff) -> String {
  let obj : Map[String, Json] = Map([])
  obj.set("version", Json::number(diff.version.to_double()))
  obj.set("generator_version", Json::string(diff.generator_version))
  obj.set("from_model_hash", Json::string(diff.from_model_hash))
  obj.set("to_model_hash", Json::string(diff.to_model_hash))
  obj.set("changes", Json::array(diff.changes.map(migration_change_to_json)))
  obj.set(
    "required_decisions",
    Json::array(diff.required_decisions.map(requirement_to_json)),
  )
  obj.set(
    "blocking_changes",
    Json::array(diff.safety.blocking_changes.map(blocking_change_to_json)),
  )
  obj.set(
    "destructive_scopes",
    Json::array(
      diff.safety.destructive_scopes.map(destructive_scope_entry_to_json),
    ),
  )
  sha256_canonical_json(Json::object(obj))
}

///|
fn change_key(c : MigrationChange) -> String {
  match c {
    MigrationChange::Record(id~, ..) => "record:" + id
    MigrationChange::Property(id~, ..) => "property:" + id
    MigrationChange::Relation(id~, ..) => "relation:" + id
    MigrationChange::Dictionary(id~, ..) => "dictionary:" + id
    MigrationChange::FilteredPredicate(id~, ..) => "filtered-predicate:" + id
    MigrationChange::Computation(id~, ..) => "computation:" + id
    MigrationChange::ComputationTakeover(data_context~, ..) =>
      "computation-takeover:" + data_context
    MigrationChange::EmptyFactRecordRemoval(record_name~, ..) =>
      "empty-fact-record-removal:" + record_name
    MigrationChange::Storage(id~, change_type~, ..) =>
      "storage:" + change_type.as_str() + ":" + id
    MigrationChange::ColumnPromotion(table_name~, column_name~, ..) =>
      "column-promotion:" + table_name + ":" + column_name
    TextCollation(table_name~, ..) => "text-collation:" + table_name
    MigrationChange::Constraint(table_name~, physical_name~, ..) =>
      "constraint:" + table_name + ":" + physical_name
  }
}

///|
fn constraint_removal_fingerprint_key(
  table_name : String,
  physical_name : String,
  previous_definition : String,
) -> String {
  "constraint-removal:" +
  table_name +
  ":" +
  physical_name +
  ":" +
  previous_definition
}

///|
fn requirement_key(req : MigrationDecisionRequirement) -> String {
  match req {
    MigrationDecisionRequirement::Computation(id~, ..) => "computation:" + id
    MigrationDecisionRequirement::ComputationTakeover(data_context~, ..) =>
      "computation-takeover:" + data_context
    MigrationDecisionRequirement::EventRebuildHandler(data_context~, ..) =>
      "event-rebuild-handler:" + data_context
    MigrationDecisionRequirement::StateGraphMapping(data_context~, ..) =>
      "state-graph-mapping:" + data_context
    MigrationDecisionRequirement::AsyncCompletionHandler(data_context~, ..) =>
      "async-completion-handler:" + data_context
    MigrationDecisionRequirement::DestructiveScope(
      data_context~,
      record_name~,
      ..
    ) => "destructive-scope:" + data_context + ":" + record_name.unwrap_or("")
    MigrationDecisionRequirement::EmptyFactRecordRemoval(record_name~, ..) =>
      "empty-fact-record-removal:" + record_name
    MigrationDecisionRequirement::ScopedSequenceSeed(id~, ..) =>
      "scoped-sequence-seed:" + id
    MigrationDecisionRequirement::ScopedSequenceNoSeed(id~, ..) =>
      "scoped-sequence-no-seed:" + id
    MigrationDecisionRequirement::UnclaimedComputationState(computation_id~, ..) =>
      "unclaimed-computation-state:" + computation_id
    MigrationDecisionRequirement::UnfinishedWork(kind~, name~, host_record~, ..) =>
      unfinished_work_key(kind, name, host_record)
    MigrationDecisionRequirement::UnclaimedLinks(relation~, ..) =>
      unclaimed_links_key(relation)
    MigrationDecisionRequirement::ConstraintRemoval(
      table_name~,
      physical_name~,
      previous_definition~,
      ..
    ) =>
      constraint_removal_fingerprint_key(
        table_name, physical_name, previous_definition,
      )
  }
}

///|
fn decision_key(dec : MigrationDecision) -> String {
  match dec {
    MigrationDecision::Computation(id~, ..) => "computation:" + id
    MigrationDecision::ComputationTakeover(data_context~, ..) =>
      "computation-takeover:" + data_context
    MigrationDecision::EventRebuildHandler(data_context~, ..) =>
      "event-rebuild-handler:" + data_context
    MigrationDecision::StateGraphMapping(data_context~, ..) =>
      "state-graph-mapping:" + data_context
    MigrationDecision::AsyncCompletionHandler(data_context~, ..) =>
      "async-completion-handler:" + data_context
    MigrationDecision::DestructiveScope(data_context~, record_name~, ..) =>
      "destructive-scope:" + data_context + ":" + record_name.unwrap_or("")
    MigrationDecision::EmptyFactRecordRemoval(record_name~, ..) =>
      "empty-fact-record-removal:" + record_name
    MigrationDecision::ScopedSequenceSeed(id~, ..) =>
      "scoped-sequence-seed:" + id
    MigrationDecision::ScopedSequenceNoSeed(id~, ..) =>
      "scoped-sequence-no-seed:" + id
    MigrationDecision::UnclaimedComputationState(computation_id~, ..) =>
      "unclaimed-computation-state:" + computation_id
    MigrationDecision::UnfinishedWork(kind~, name~, host_record~, ..) =>
      unfinished_work_key(kind, name, host_record)
    MigrationDecision::UnclaimedLinks(relation~, ..) =>
      unclaimed_links_key(relation)
    MigrationDecision::ConstraintRemoval(
      table_name~,
      physical_name~,
      previous_definition~,
      ..
    ) =>
      constraint_removal_fingerprint_key(
        table_name, physical_name, previous_definition,
      )
  }
}

///|
/// Computes the `StateGraphChange` between two `StateMachine` computation manifests.
/// Returns `None` if either side lacks a `state_graph` (non-StateMachine or newly added).
fn get_state_graph_change(
  previous : ComputationManifest?,
  next : ComputationManifest,
) -> StateGraphChange? {
  match (previous, next.state_graph) {
    (Some(prev), Some(next_sg)) =>
      match prev.state_graph {
        Some(prev_sg) => {
          let removed : Array[String] = []
          for name in prev_sg.node_names {
            if !next_sg.node_names.contains(name) {
              removed.push(name)
            }
          }
          removed.sort()
          let added : Array[String] = []
          for name in next_sg.node_names {
            if !prev_sg.node_names.contains(name) {
              added.push(name)
            }
          }
          added.sort()
          Some({
            removed_state_names: removed,
            added_state_names: added,
            previous_initial_state_name: prev_sg.initial_state_name,
            next_initial_state_name: next_sg.initial_state_name,
          })
        }
        None => None
      }
    _ => None
  }
}

///|
/// Whether a `StateGraphChange` requires an explicit `state-graph-mapping` decision.
/// Purely adding states without removing any state or changing initial state requires no mapping.
fn requires_state_graph_mapping(change : StateGraphChange) -> Bool {
  change.removed_state_names.length() > 0 ||
  change.previous_initial_state_name != change.next_initial_state_name
}

///|
fn lookup_property_manifest(
  manifest : MigrationManifest,
  record_name : String,
  prop_name : String,
) -> PropertyManifest? {
  for e in manifest.entities {
    if e.name == record_name {
      for p in e.properties {
        if p.name == prop_name {
          return Some(p)
        }
      }
    }
  }
  for r in manifest.relations {
    if r.name == record_name {
      for p in r.properties {
        if p.name == prop_name {
          return Some(p)
        }
      }
    }
  }
  None
}

///|
fn is_physical_storage_record(rec : StorageRecordManifest) -> Bool {
  !rec.is_synthetic && rec.kind != "entity_view" && rec.kind != "relation_view"
}

///|
/// The tables of `next` whose rows say which input they are of, and did not in
/// `previous`, or the other way round.
fn tables_of_other_rows(
  previous : MigrationManifest,
  next : MigrationManifest,
) -> Array[StorageTableManifest] {
  next.storage.tables.filter(table => {
    previous.storage.tables
    .iter()
    .any(t => {
      t.table_name == table.table_name &&
      t.has_discriminator != table.has_discriminator
    })
  })
}

///|
/// Detects storage-level blocking changes between `previous_manifest` and `next_manifest`:
/// removed records, removed attributes, physical table/layout moves (`InlineForeignKey <-> JoinTable`),
/// fact attribute physical path moves, and column type / logical kind / collection flag changes
/// (including computed properties and custom `PropertyType` dialect type changes).
fn get_storage_blocking_changes(
  previous_manifest : MigrationManifest,
  next_manifest : MigrationManifest,
) -> Array[StorageBlockingChange] {
  let blocking : Array[StorageBlockingChange] = []
  let old_records : Map[String, StorageRecordManifest] = Map([])
  for r in previous_manifest.storage.records {
    if is_physical_storage_record(r) {
      old_records.set(r.record_name, r)
    }
  }
  let new_records : Map[String, StorageRecordManifest] = Map([])
  for r in next_manifest.storage.records {
    if is_physical_storage_record(r) {
      new_records.set(r.record_name, r)
    }
  }
  let is_computed_output_record = fn(rname : String) -> Bool {
    for c in previous_manifest.computations {
      if (c.target_kind == "entity" || c.target_kind == "relation") &&
        c.target_record == rname {
        return true
      }
    }
    false
  }

  // 1. Removed physical records
  for old_rec in previous_manifest.storage.records {
    if !is_physical_storage_record(old_rec) {
      continue
    }
    if !new_records.contains(old_rec.record_name) {
      let reason = if old_rec.record_name.has_prefix("_ASYNC_TASK__") {
        "framework-generated async task record cleanup is not supported by compute-route schema migration"
      } else if is_computed_output_record(old_rec.record_name) {
        "computed output record physical cleanup is not supported by compute-route schema migration"
      } else {
        "fact record was removed from the new schema"
      }
      blocking.push({
        kind: BlockingChangeKind::UnsupportedDestructiveSchemaChange,
        logical_path: old_rec.record_name,
        computation_id: None,
        old_physical_path: old_rec.table_name,
        new_physical_path: None,
        reason,
      })
    }
  }

  // 1b. A table whose rows say which input they are of, or no longer do. The rows there are
  // would be of no input, or all of them of the record itself.
  for table in tables_of_other_rows(previous_manifest, next_manifest) {
    let how = if table.has_discriminator {
      "is made of others in the new schema, and was not"
    } else {
      "was made of others, and is not in the new schema"
    }
    blocking.push({
      kind: BlockingChangeKind::PhysicalPathMove,
      logical_path: table.table_name,
      computation_id: None,
      old_physical_path: Some(table.table_name),
      new_physical_path: Some(table.table_name),
      reason: "what the table '\{table.table_name}' has the rows of \{how}. Give it another name",
    })
  }

  // 2. Existing physical records: table/layout moves, removed attributes, attribute moves/retypes
  for new_rec in next_manifest.storage.records {
    if !is_physical_storage_record(new_rec) {
      continue
    }
    match old_records.get(new_rec.record_name) {
      None => ()
      Some(old_rec) => {
        if old_rec.table_name != new_rec.table_name {
          blocking.push({
            kind: BlockingChangeKind::PhysicalPathMove,
            logical_path: new_rec.record_name,
            computation_id: None,
            old_physical_path: old_rec.table_name,
            new_physical_path: new_rec.table_name,
            reason: "record physical table changed",
          })
        }
        if old_rec.layout_kind != new_rec.layout_kind ||
          old_rec.layout_signature != new_rec.layout_signature {
          blocking.push({
            kind: BlockingChangeKind::PhysicalPathMove,
            logical_path: new_rec.record_name,
            computation_id: None,
            old_physical_path: old_rec.layout_signature,
            new_physical_path: new_rec.layout_signature,
            reason: "relation physical layout changed (" +
            old_rec.layout_kind.unwrap_or("none") +
            " -> " +
            new_rec.layout_kind.unwrap_or("none") +
            ")",
          })
        }
        let old_attrs : Map[String, StorageAttributeManifest] = Map([])
        for a in old_rec.attributes {
          old_attrs.set(a.name, a)
        }
        let new_attrs : Map[String, StorageAttributeManifest] = Map([])
        for a in new_rec.attributes {
          new_attrs.set(a.name, a)
        }

        // Removed attributes
        for old_attr in old_rec.attributes {
          if !new_attrs.contains(old_attr.name) &&
            !old_attr.name.has_prefix("_") {
            let reason = if old_attr.computed {
              "computed attribute physical cleanup is not supported by compute-route schema migration"
            } else {
              "fact attribute was removed from the new schema"
            }
            blocking.push({
              kind: BlockingChangeKind::UnsupportedDestructiveSchemaChange,
              logical_path: old_rec.record_name + "." + old_attr.name,
              computation_id: None,
              old_physical_path: Some(
                old_attr.table_name + "." + old_attr.column_name,
              ),
              new_physical_path: None,
              reason,
            })
          }
        }

        // Modified attributes
        for new_attr in new_rec.attributes {
          match old_attrs.get(new_attr.name) {
            None => ()
            Some(old_attr) => {
              let attr_computed = old_attr.computed || new_attr.computed
              let old_phys = old_attr.table_name + "." + old_attr.column_name
              let new_phys = new_attr.table_name + "." + new_attr.column_name
              if !attr_computed && old_phys != new_phys {
                blocking.push({
                  kind: BlockingChangeKind::PhysicalPathMove,
                  logical_path: new_rec.record_name + "." + new_attr.name,
                  computation_id: None,
                  old_physical_path: Some(old_phys),
                  new_physical_path: Some(new_phys),
                  reason: "fact attribute physical path changed",
                })
              }
              let old_prop = lookup_property_manifest(
                previous_manifest,
                new_rec.record_name,
                new_attr.name,
              )
              let new_prop = lookup_property_manifest(
                next_manifest,
                new_rec.record_name,
                new_attr.name,
              )
              let old_col_flag = match old_prop {
                Some(p) => p.collection
                None => false
              }
              let new_col_flag = match new_prop {
                Some(p) => p.collection
                None => false
              }
              let evo = classify_column_evolution(
                old_attr,
                new_attr,
                old_prop~,
                new_prop~,
              )
              match evo {
                ColumnEvolutionKind::LossyOrIncompatible(reason=evo_reason) => {
                  let reason = if attr_computed {
                    "computed attribute column type, field type, or collection flag changed (" +
                    evo_reason +
                    ") — lossless ALTER COLUMN promotion is not supported"
                  } else {
                    "fact attribute column type, field type, or collection flag changed (" +
                    evo_reason +
                    ")"
                  }
                  blocking.push({
                    kind: BlockingChangeKind::UnsupportedDestructiveSchemaChange,
                    logical_path: new_rec.record_name + "." + new_attr.name,
                    computation_id: None,
                    old_physical_path: Some(
                      old_attr.logical_kind +
                      "/" +
                      old_attr.sqlite_type +
                      "/" +
                      old_attr.postgres_type +
                      "/" +
                      old_col_flag.to_string(),
                    ),
                    new_physical_path: Some(
                      new_attr.logical_kind +
                      "/" +
                      new_attr.sqlite_type +
                      "/" +
                      new_attr.postgres_type +
                      "/" +
                      new_col_flag.to_string(),
                    ),
                    reason,
                  })
                }
                _ => ()
              }
            }
          }
        }
      }
    }
  }

  blocking.sort_by(fn(a, b) {
    let c1 = a.logical_path.compare(b.logical_path)
    if c1 != 0 {
      c1
    } else {
      a.kind.as_str().compare(b.kind.as_str())
    }
  })
  blocking
}

///|
fn find_previous_constraint_manifest(
  previous_manifest : MigrationManifest,
  table_name : String,
  physical_name : String,
) -> ManagedConstraintManifest? {
  for mc in previous_manifest.storage.managed_constraints {
    if mc.table_name == table_name && mc.physical_name == physical_name {
      return Some(mc)
    }
  }
  None
}

///|
/// Plans additive pre-recompute DDL, live-catalog managed constraint reconciliation
/// changes, storage blocking changes, and new fact property default backfill items.
/// First raises when two things of the new schema would have one name in the
/// database, or a task table recorded in `previous_manifest` is another table of
/// the new schema (`require_distinct_physical_names`). Raises too when a table SQLite
/// has to make anew has something undeclared that cannot be taken over.
fn plan_migration_schema(
  previous_manifest : MigrationManifest,
  next_manifest : MigrationManifest,
  next_storage : @storage.ERStorage,
  catalog : DatabaseCatalog,
) -> MigrationSchemaPlan raise MigrationError {
  require_distinct_physical_names(next_storage, previous=previous_manifest)
  // Those that are not there are made, and so are the columns that one lacks, if they can be.
  refuse_violations(
    framework_tables_less(next_storage, catalog, to_migrate=true),
    next_manifest.model_hash,
    previous_manifest.model_hash,
    Exact,
  )
  let pre_recompute_ddl : Array[AdditiveDDLOp] = []
  let prev_tables_map : Map[String, StorageTableManifest] = Map([])
  for t in previous_manifest.storage.tables {
    prev_tables_map.set(t.table_name, t)
  }

  // 1. Pre-recompute additive DDL (new tables and new columns on existing tables).
  //    Computed from previous_manifest -> next_manifest unioned with live catalog absence so
  //    resuming after a `schema-applied` crash keeps `pre_recompute_ddl` invariant while
  //    executors (`apply_pre_recompute_ddl_with_op_log` / `apply_pre_recompute_ddl_in_tx`)
  //    skip already-created tables/columns via `_MigrationOpLog_` + live catalog checks.
  for tbl in next_manifest.storage.tables {
    let logical_path = if tbl.record_names.length() == 1 {
      tbl.record_names[0]
    } else {
      tbl.table_name
    }
    let prev_tbl_opt = prev_tables_map.get(tbl.table_name)
    let cat_tbl_opt = catalog.tables.get(tbl.table_name)
    match (prev_tbl_opt, cat_tbl_opt) {
      (None, _) | (_, None) =>
        pre_recompute_ddl.push(
          AdditiveDDLOp::CreateTable(
            table_name=tbl.table_name,
            logical_path~,
            description="create table " + tbl.table_name,
          ),
        )
      (Some(prev_tbl), Some(cat_tbl)) => {
        let prev_cols : Map[String, Bool] = Map([])
        for pc in prev_tbl.columns {
          prev_cols.set(pc.column_name, true)
        }
        for col in tbl.columns {
          if !prev_cols.contains(col.column_name) ||
            !cat_tbl.columns.contains(col.column_name) {
            pre_recompute_ddl.push(
              AdditiveDDLOp::AddColumn(
                table_name=tbl.table_name,
                column_name=col.column_name,
                logical_path=logical_path + "." + col.property_name,
                sqlite_type=col.sqlite_type,
                postgres_type=col.postgres_type,
                description="add column " +
                  tbl.table_name +
                  "." +
                  col.column_name,
              ),
            )
          }
        }
      }
    }
  }

  // 2. Managed constraint reconciliation against the live database catalog
  let constraint_changes : Array[MigrationConstraintChange] = []
  let declared_specs = next_storage
    .table_map(@kernel.Cap::mint())
    .managed_constraints()
  let declared_index_keys : Map[String, Bool] = Map([])
  let declared_check_keys : Map[String, Bool] = Map([])

  for spec in declared_specs {
    let key = spec.table_name + "\u0000" + spec.physical_name
    let col_map = resolve_column_map_for_constraint(
      next_storage.table_map(@kernel.Cap::mint()),
      spec,
    )
    let next_ddl = @storage.compile_managed_constraint_ddl(
      next_storage.schema_dialect,
      spec,
      col_map,
    ) catch {
      @storage.StorageError::Unsupported(reason) =>
        "-- unsupported-dialect-constraint:" + spec.physical_name + ":" + reason
      err => raise MigrationError::Storage(err)
    }
    let tbl_label = if prev_tables_map.contains(spec.table_name) {
      "table"
    } else {
      "new table"
    }
    match spec.object_type {
      @storage.ManagedConstraintObjectType::Index => {
        declared_index_keys.set(key, true)
        match catalog.tables.get(spec.table_name) {
          None =>
            constraint_changes.push({
              change_type: ChangeType::Added,
              constraint_kind: spec.kind,
              object_type: spec.object_type,
              table_name: spec.table_name,
              physical_name: spec.physical_name,
              record_name: Some(spec.record_name),
              constraint_name: Some(spec.constraint_name),
              previous_definition: None,
              next_definition: Some(next_ddl),
              requires_approval: false,
              reason: "managed index '" +
              spec.physical_name +
              "' will be created on " +
              tbl_label +
              " '" +
              spec.table_name +
              "'",
            })
          Some(cat_tbl) =>
            match cat_tbl.indexes.get(spec.physical_name) {
              None =>
                constraint_changes.push({
                  change_type: ChangeType::Added,
                  constraint_kind: spec.kind,
                  object_type: spec.object_type,
                  table_name: spec.table_name,
                  physical_name: spec.physical_name,
                  record_name: Some(spec.record_name),
                  constraint_name: Some(spec.constraint_name),
                  previous_definition: None,
                  next_definition: Some(next_ddl),
                  requires_approval: false,
                  reason: "managed index '" +
                  spec.physical_name +
                  "' will be created on " +
                  tbl_label +
                  " '" +
                  spec.table_name +
                  "'",
                })
              Some(actual_idx) =>
                if !catalog_index_matches_spec(
                    next_storage.schema_dialect,
                    spec,
                    col_map,
                    actual_idx,
                  ) {
                  constraint_changes.push({
                    change_type: ChangeType::Changed,
                    constraint_kind: spec.kind,
                    object_type: spec.object_type,
                    table_name: spec.table_name,
                    physical_name: spec.physical_name,
                    record_name: Some(spec.record_name),
                    constraint_name: Some(spec.constraint_name),
                    previous_definition: Some(actual_idx.definition),
                    next_definition: Some(next_ddl),
                    requires_approval: true,
                    reason: "managed index '" +
                    spec.physical_name +
                    "' on '" +
                    spec.table_name +
                    "' definition changed and requires drop-and-recreate approval",
                  })
                }
            }
        }
      }
      @storage.ManagedConstraintObjectType::Check => {
        declared_check_keys.set(key, true)
        match catalog.tables.get(spec.table_name) {
          None =>
            constraint_changes.push({
              change_type: ChangeType::Added,
              constraint_kind: spec.kind,
              object_type: spec.object_type,
              table_name: spec.table_name,
              physical_name: spec.physical_name,
              record_name: Some(spec.record_name),
              constraint_name: Some(spec.constraint_name),
              previous_definition: None,
              next_definition: Some(next_ddl),
              requires_approval: false,
              reason: "managed CHECK constraint '" +
              spec.physical_name +
              "' will be created on " +
              tbl_label +
              " '" +
              spec.table_name +
              "'",
            })
          Some(cat_tbl) =>
            match cat_tbl.checks.get(spec.physical_name) {
              None =>
                constraint_changes.push({
                  change_type: ChangeType::Added,
                  constraint_kind: spec.kind,
                  object_type: spec.object_type,
                  table_name: spec.table_name,
                  physical_name: spec.physical_name,
                  record_name: Some(spec.record_name),
                  constraint_name: Some(spec.constraint_name),
                  previous_definition: None,
                  next_definition: Some(next_ddl),
                  requires_approval: false,
                  reason: "managed CHECK constraint '" +
                  spec.physical_name +
                  "' will be created on " +
                  tbl_label +
                  " '" +
                  spec.table_name +
                  "'",
                })
              Some(actual_chk) =>
                if !catalog_check_matches_spec(
                    next_storage.schema_dialect,
                    spec,
                    col_map,
                    actual_chk,
                  ) {
                  constraint_changes.push({
                    change_type: ChangeType::Changed,
                    constraint_kind: spec.kind,
                    object_type: spec.object_type,
                    table_name: spec.table_name,
                    physical_name: spec.physical_name,
                    record_name: Some(spec.record_name),
                    constraint_name: Some(spec.constraint_name),
                    previous_definition: Some(actual_chk.definition),
                    next_definition: Some(next_ddl),
                    requires_approval: true,
                    reason: "managed CHECK constraint '" +
                    spec.physical_name +
                    "' on '" +
                    spec.table_name +
                    "' definition changed and requires drop-and-recreate approval",
                  })
                }
            }
        }
      }
    }
  }

  // Detect removed managed constraints on any table from previous or next manifest
  let scope_tables : Array[String] = []
  for t in previous_manifest.storage.tables {
    if !scope_tables.contains(t.table_name) {
      scope_tables.push(t.table_name)
    }
  }
  for t in next_manifest.storage.tables {
    if !scope_tables.contains(t.table_name) {
      scope_tables.push(t.table_name)
    }
  }
  scope_tables.sort()

  for tname in scope_tables {
    match catalog.tables.get(tname) {
      None => ()
      Some(cat_tbl) => {
        let idx_names : Array[String] = []
        cat_tbl.indexes.each(fn(k, _v) { idx_names.push(k) })
        idx_names.sort()
        for iname in idx_names {
          match cat_tbl.indexes.get(iname) {
            Some(idx) =>
              match
                classify_managed_index_name(
                  iname,
                  idx.definition,
                  catalog.dialect,
                ) {
                Some(kind) => {
                  let key = tname + "\u0000" + iname
                  if !declared_index_keys.contains(key) {
                    let prev_mc = find_previous_constraint_manifest(
                      previous_manifest, tname, iname,
                    )
                    constraint_changes.push({
                      change_type: ChangeType::Removed,
                      constraint_kind: kind,
                      object_type: @storage.ManagedConstraintObjectType::Index,
                      table_name: tname,
                      physical_name: iname,
                      record_name: prev_mc.map(fn(m) { m.record_name }),
                      constraint_name: prev_mc.map(fn(m) { m.constraint_name }),
                      previous_definition: Some(idx.definition),
                      next_definition: None,
                      requires_approval: true,
                      reason: "managed index '" +
                      iname +
                      "' on '" +
                      tname +
                      "' is no longer declared and requires removal approval",
                    })
                  }
                }
                None => ()
              }
            None => ()
          }
        }
        let chk_names : Array[String] = []
        cat_tbl.checks.each(fn(k, _v) { chk_names.push(k) })
        chk_names.sort()
        for cname in chk_names {
          match classify_managed_check_name(cname) {
            Some(chk_kind) => {
              let key = tname + "\u0000" + cname
              if !declared_check_keys.contains(key) {
                match cat_tbl.checks.get(cname) {
                  Some(chk) => {
                    let prev_mc = find_previous_constraint_manifest(
                      previous_manifest, tname, cname,
                    )
                    constraint_changes.push({
                      change_type: ChangeType::Removed,
                      constraint_kind: chk_kind,
                      object_type: @storage.ManagedConstraintObjectType::Check,
                      table_name: tname,
                      physical_name: cname,
                      record_name: prev_mc.map(fn(m) { m.record_name }),
                      constraint_name: prev_mc.map(fn(m) { m.constraint_name }),
                      previous_definition: Some(chk.definition),
                      next_definition: None,
                      requires_approval: true,
                      reason: "managed CHECK constraint '" +
                      cname +
                      "' on '" +
                      tname +
                      "' is no longer declared and requires removal approval",
                    })
                  }
                  None => ()
                }
              }
            }
            None => ()
          }
        }
      }
    }
  }
  constraint_changes.sort_by(fn(a, b) {
    let c1 = a.table_name.compare(b.table_name)
    if c1 != 0 {
      c1
    } else {
      a.physical_name.compare(b.physical_name)
    }
  })

  let relation_index_changes = plan_relation_index_changes(
    next_storage, previous_manifest, next_manifest, catalog,
  )

  // 3. Safe lossless column promotions & storage blocking changes
  let column_promotions = collect_column_promotions(
    previous_manifest, next_manifest,
  )
  let blocking_changes = get_storage_blocking_changes(
    previous_manifest, next_manifest,
  )

  // 4. New fact property backfill plans (entities AND relations on existing records)
  let fact_property_backfills : Array[FactPropertyBackfillPlan] = []
  let prev_entities : Map[String, EntityManifest] = Map([])
  for e in previous_manifest.entities {
    prev_entities.set(e.name, e)
  }
  let next_storage_records : Map[String, StorageRecordManifest] = Map([])
  for r in next_manifest.storage.records {
    next_storage_records.set(r.record_name, r)
  }

  let collect_backfills = fn(
    record_name : String,
    prev_props : Array[PropertyManifest],
    next_props : Array[PropertyManifest],
  ) -> Unit {
    let prev_prop_names : Map[String, Bool] = Map([])
    for p in prev_props {
      prev_prop_names.set(p.name, true)
    }
    match next_storage_records.get(record_name) {
      None => ()
      Some(srec) =>
        for prop in next_props {
          if !prop.computed && !prev_prop_names.contains(prop.name) {
            // A generator declared for the rows that are there goes before the default.
            let value_json = match prop.backfill_generator {
              Some(generator) =>
                Some(
                  Json::object(
                    Map([
                      ("tag", Json::string("BackfillGenerator")),
                      ("name", Json::string(generator)),
                    ]),
                  ),
                )
              None => prop.default_value_json
            }
            match value_json {
              Some(dv_json) =>
                for attr in srec.attributes {
                  if attr.name == prop.name {
                    fact_property_backfills.push({
                      record_name,
                      property_name: prop.name,
                      table_name: attr.table_name,
                      column_name: attr.column_name,
                      default_value_json: dv_json,
                    })
                    break
                  }
                }
              None => ()
            }
          }
        }
    }
  }

  for e in next_manifest.entities {
    match prev_entities.get(e.name) {
      Some(prev_e) => collect_backfills(e.name, prev_e.properties, e.properties)
      None => ()
    }
  }
  let prev_relations : Map[String, RelationManifest] = Map([])
  for r in previous_manifest.relations {
    prev_relations.set(r.name, r)
  }
  for r in next_manifest.relations {
    match prev_relations.get(r.name) {
      Some(prev_r) => collect_backfills(r.name, prev_r.properties, r.properties)
      None => ()
    }
  }
  fact_property_backfills.sort_by(fn(a, b) {
    let c1 = a.record_name.compare(b.record_name)
    if c1 != 0 {
      c1
    } else {
      a.property_name.compare(b.property_name)
    }
  })

  let _ = prev_tables_map
  let plan : MigrationSchemaPlan = {
    pre_recompute_ddl,
    text_collations: plan_text_collations(next_storage, catalog),
    column_promotions,
    constraint_changes,
    relation_index_changes,
    blocking_changes,
    fact_property_backfills,
  }
  if next_storage.dialect is Sqlite {
    require_sqlite_rebuild_keeps_undeclared_parts(
      next_storage, previous_manifest, plan, catalog,
    )
  }
  plan
}

///|
/// Classifies whether code built for `previous_manifest` remains read-compatible
/// after migrating the database to `next_manifest`.
/// Pass `decisions = None` for provisional classification at diff generation time,
/// or `Some(approved_decisions)` for final classification written to `_MigrationManifest_`.
fn classify_migration_compatibility(
  previous_manifest : MigrationManifest,
  next_manifest : MigrationManifest,
  constraint_changes : Array[MigrationConstraintChange],
  required_decisions : Array[MigrationDecisionRequirement],
  decisions : Array[MigrationDecision]?,
  fact_property_backfills : Array[FactPropertyBackfillPlan],
  column_promotions~ : Array[ColumnPromotionOp] = [],
  relation_index_changes~ : Array[RelationIndexChange] = [],
) -> MigrationCompatibility {
  let reasons : Array[String] = []
  for change in relation_index_changes {
    if change.index.unique {
      reasons.push("relation \"\{change.record_name}\": \{change.reason()}")
    }
  }
  for v in find_model_superset_violations(previous_manifest, next_manifest) {
    reasons.push(v.reason)
  }

  let prev_tables : Map[String, Bool] = Map([])
  for t in previous_manifest.storage.tables {
    prev_tables.set(t.table_name, true)
  }
  for op in column_promotions {
    if !prev_tables.contains(op.table_name) {
      continue
    }
    match op.evolution_kind {
      ColumnEvolutionKind::NullableRelaxed
      | ColumnEvolutionKind::NullableTightened =>
        reasons.push(
          "column nullability changed on existing table \"" +
          op.table_name +
          "\".\"" +
          op.column_name +
          "\": " +
          op.evolution_kind.as_str(),
        )
      _ => ()
    }
  }
  for cc in constraint_changes {
    if !prev_tables.contains(cc.table_name) {
      continue
    }
    let subj = match cc.constraint_name {
      Some(cn) => "\"" + cn + "\" (" + cc.physical_name + ")"
      None => cc.physical_name
    }
    reasons.push(
      "constraint " +
      cc.change_type.as_str() +
      " on existing table \"" +
      cc.table_name +
      "\": " +
      managed_constraint_kind_str(cc.constraint_kind) +
      " " +
      subj,
    )
  }

  let next_comps : Map[String, ComputationManifest] = Map([])
  for c in next_manifest.computations {
    next_comps.set(c.id, c)
  }
  for prev_c in previous_manifest.computations {
    match next_comps.get(prev_c.id) {
      None =>
        reasons.push("existing computation removed: " + prev_c.data_context)
      Some(next_c) =>
        if next_c.signature != prev_c.signature {
          match decisions {
            None =>
              reasons.push(
                "existing computation changed: " +
                next_c.data_context +
                " (not yet decided; approve as 'unchanged' if the change is not semantic)",
              )
            Some(ds) => {
              let mut decided_unchanged = false
              let mut decided_label = "none"
              for d in ds {
                match d {
                  MigrationDecision::Computation(id~, decision~, ..) if id ==
                    prev_c.id => {
                    decided_label = decision.as_str()
                    if decision == ComputationDecisionKind::Unchanged {
                      decided_unchanged = true
                    }
                  }
                  _ => ()
                }
              }
              if !decided_unchanged {
                reasons.push(
                  "existing computation changed: " +
                  next_c.data_context +
                  " (decision: " +
                  decided_label +
                  ")",
                )
              }
            }
          }
        }
    }
  }

  let takeover_contexts : Array[String] = []
  match decisions {
    None =>
      for req in required_decisions {
        match req {
          MigrationDecisionRequirement::ComputationTakeover(data_context~, ..) =>
            if !takeover_contexts.contains(data_context) {
              takeover_contexts.push(data_context)
            }
          _ => ()
        }
      }
    Some(ds) =>
      for d in ds {
        match d {
          MigrationDecision::ComputationTakeover(data_context~, ..) =>
            if !takeover_contexts.contains(data_context) {
              takeover_contexts.push(data_context)
            }
          _ => ()
        }
      }
  }
  takeover_contexts.sort()
  for dc in takeover_contexts {
    reasons.push("existing fact taken over by a computation: " + dc)
  }

  let remap_contexts : Array[String] = []
  for req in required_decisions {
    match req {
      MigrationDecisionRequirement::StateGraphMapping(data_context~, ..) =>
        if !remap_contexts.contains(data_context) {
          remap_contexts.push(data_context)
        }
      _ => ()
    }
  }
  match decisions {
    Some(ds) =>
      for d in ds {
        match d {
          MigrationDecision::StateGraphMapping(data_context~, ..) =>
            if !remap_contexts.contains(data_context) {
              remap_contexts.push(data_context)
            }
          _ => ()
        }
      }
    None => ()
  }
  remap_contexts.sort()
  for dc in remap_contexts {
    reasons.push(
      "StateMachine state remap: " +
      dc +
      " (persisted state names change; previous code would keep writing old names)",
    )
  }

  let prev_record_names : Map[String, Bool] = Map([])
  for e in previous_manifest.entities {
    prev_record_names.set(e.name, true)
  }
  for r in previous_manifest.relations {
    prev_record_names.set(r.name, true)
  }
  for bf in fact_property_backfills {
    if prev_record_names.contains(bf.record_name) {
      reasons.push(
        "new fact property " +
        bf.record_name +
        "." +
        bf.property_name +
        " relies on an application-side default value; previous code inserts NULL",
      )
    }
  }

  // Newly added non-nullable fact properties on existing records break N-1 writes (previous code inserts NULL)
  let prev_entity_props : Map[String, Map[String, Bool]] = Map([])
  for e in previous_manifest.entities {
    let pm : Map[String, Bool] = Map([])
    for p in e.properties {
      pm.set(p.name, true)
    }
    prev_entity_props.set(e.name, pm)
  }
  for e in next_manifest.entities {
    match prev_entity_props.get(e.name) {
      Some(pm) =>
        for p in e.properties {
          if !pm.contains(p.name) &&
            !p.computed &&
            !p.nullable &&
            p.default_value_json is None {
            reasons.push(
              "new non-nullable fact property " +
              e.name +
              "." +
              p.name +
              " added on existing entity; previous code inserts NULL",
            )
          }
        }
      None => ()
    }
  }
  let prev_rel_props : Map[String, Map[String, Bool]] = Map([])
  for r in previous_manifest.relations {
    let pm : Map[String, Bool] = Map([])
    for p in r.properties {
      pm.set(p.name, true)
    }
    prev_rel_props.set(r.name, pm)
  }
  for r in next_manifest.relations {
    match prev_rel_props.get(r.name) {
      Some(pm) =>
        for p in r.properties {
          if !pm.contains(p.name) &&
            !p.computed &&
            !p.nullable &&
            p.default_value_json is None {
            reasons.push(
              "new non-nullable fact property " +
              r.name +
              "." +
              p.name +
              " added on existing relation; previous code inserts NULL",
            )
          }
        }
      None => ()
    }
  }

  // Managed secondary index evolution on existing tables:
  // - Adding a NON-UNIQUE secondary index (explicit or Pass 5 inferred) is N-1 compatible;
  // - Adding/modifying a UNIQUE secondary index or dropping/changing a previously declared
  //   secondary index on an existing table is N-1 incompatible.
  let prev_idx_map : Map[String, ManagedIndexManifest] = Map([])
  for idx in previous_manifest.storage.managed_indexes {
    prev_idx_map.set(idx.table_name + "\u0000" + idx.physical_name, idx)
  }
  let next_idx_map : Map[String, ManagedIndexManifest] = Map([])
  for idx in next_manifest.storage.managed_indexes {
    next_idx_map.set(idx.table_name + "\u0000" + idx.physical_name, idx)
  }
  for idx in next_manifest.storage.managed_indexes {
    if !prev_tables.contains(idx.table_name) {
      continue
    }
    let key = idx.table_name + "\u0000" + idx.physical_name
    match prev_idx_map.get(key) {
      None =>
        if idx.unique {
          reasons.push(
            "unique secondary index added on existing table \"" +
            idx.table_name +
            "\": " +
            idx.physical_name,
          )
        }
      Some(old_idx) =>
        if old_idx.columns != idx.columns ||
          old_idx.unique != idx.unique ||
          !is_same_json(old_idx.where_clause_json, idx.where_clause_json) ||
          !is_same_json(
            Some(old_idx.index_method_json),
            Some(idx.index_method_json),
          ) {
          reasons.push(
            "secondary index changed on existing table \"" +
            idx.table_name +
            "\": " +
            idx.physical_name,
          )
        }
    }
  }
  for old_idx in previous_manifest.storage.managed_indexes {
    if !prev_tables.contains(old_idx.table_name) {
      continue
    }
    let key = old_idx.table_name + "\u0000" + old_idx.physical_name
    if !next_idx_map.contains(key) {
      reasons.push(
        "secondary index removed on existing table \"" +
        old_idx.table_name +
        "\": " +
        old_idx.physical_name,
      )
    }
  }

  {
    from_model_hash: previous_manifest.model_hash,
    compatible: reasons.length() == 0,
    reasons,
  }
}

///|
fn lookup_sequence_manifest(
  manifest : MigrationManifest,
  comp_id : String,
) -> ScopedSequenceManifest? {
  for s in manifest.sequences {
    if s.id == comp_id {
      return Some(s)
    }
  }
  None
}

///|
fn extract_initializer_value_path(init_json : Json) -> String? {
  match init_json {
    Json::Object(obj) =>
      match obj.get("value_path") {
        Some(Json::String(vp)) => Some(vp)
        _ => None
      }
    _ => None
  }
}

///|
fn is_fact_to_computation_takeover(
  previous_manifest : MigrationManifest,
  next_manifest : MigrationManifest,
  comp : ComputationManifest,
) -> Bool {
  match comp.target_kind {
    "property" =>
      match comp.target_property {
        Some(prop_name) => {
          let prev_prop = lookup_property_manifest(
            previous_manifest,
            comp.target_record,
            prop_name,
          )
          let next_prop = lookup_property_manifest(
            next_manifest,
            comp.target_record,
            prop_name,
          )
          match (prev_prop, next_prop) {
            (Some(pp), Some(np)) => !pp.computed && np.computed
            _ => false
          }
        }
        None => false
      }
    "properties" => {
      let mut any_taken_over = false
      for prop_name in comp.target_properties {
        let prev_prop = lookup_property_manifest(
          previous_manifest,
          comp.target_record,
          prop_name,
        )
        let next_prop = lookup_property_manifest(
          next_manifest,
          comp.target_record,
          prop_name,
        )
        match (prev_prop, next_prop) {
          (Some(pp), Some(np)) =>
            if !pp.computed && np.computed {
              any_taken_over = true
            }
          _ => ()
        }
      }
      any_taken_over
    }
    "entity" => {
      let mut prev_exists_as_fact = false
      for e in previous_manifest.entities {
        if e.name == comp.target_record && !e.is_derived {
          prev_exists_as_fact = true
        }
      }
      let mut prev_has_owner = false
      for c in previous_manifest.computations {
        if c.data_context == comp.data_context {
          prev_has_owner = true
        }
      }
      let mut next_exists = false
      for e in next_manifest.entities {
        if e.name == comp.target_record {
          next_exists = true
        }
      }
      prev_exists_as_fact && !prev_has_owner && next_exists
    }
    "relation" => {
      let mut prev_exists_as_fact = false
      for r in previous_manifest.relations {
        if r.name == comp.target_record && !r.is_derived {
          prev_exists_as_fact = true
        }
      }
      let mut prev_has_owner = false
      for c in previous_manifest.computations {
        if c.data_context == comp.data_context {
          prev_has_owner = true
        }
      }
      let mut next_exists = false
      for r in next_manifest.relations {
        if r.name == comp.target_record {
          next_exists = true
        }
      }
      prev_exists_as_fact && !prev_has_owner && next_exists
    }
    _ => false
  }
}

///|
fn takeover_target_type_for_comp(
  comp : ComputationManifest,
) -> TakeoverTargetType {
  match comp.target_kind {
    "property" => TakeoverTargetType::Property
    "properties" => TakeoverTargetType::Properties
    "entity" => TakeoverTargetType::Entity
    _ => TakeoverTargetType::Relation
  }
}

///|
fn can_review_empty_fact_record_removal(
  previous_manifest : MigrationManifest,
  next_manifest : MigrationManifest,
  record_name : String,
) -> String? {
  let mut old_rec_opt : StorageRecordManifest? = None
  for r in previous_manifest.storage.records {
    if r.record_name == record_name && is_physical_storage_record(r) {
      old_rec_opt = Some(r)
      break
    }
  }
  let old_rec = match old_rec_opt {
    Some(r) => r
    None => return None
  }
  let table_name = match old_rec.table_name {
    Some(t) => t
    None => return None
  }
  // InlineForeignKey relations live on their host entity table, not an exclusive table
  if old_rec.layout_kind == Some("InlineForeignKey") {
    return None
  }
  let mut prev_owners = 0
  for r in previous_manifest.storage.records {
    if is_physical_storage_record(r) &&
      r.table_name == Some(table_name) &&
      r.layout_kind != Some("InlineForeignKey") {
      prev_owners = prev_owners + 1
    }
  }
  let mut next_owners = 0
  for r in next_manifest.storage.records {
    if is_physical_storage_record(r) &&
      r.table_name == Some(table_name) &&
      r.layout_kind != Some("InlineForeignKey") {
      next_owners = next_owners + 1
    }
  }
  if prev_owners == 1 && next_owners == 0 {
    Some(table_name)
  } else {
    None
  }
}

///|
fn is_removed_fact_record_blocking(b : StorageBlockingChange) -> Bool {
  b.kind == BlockingChangeKind::UnsupportedDestructiveSchemaChange &&
  b.reason == "fact record was removed from the new schema" &&
  b.old_physical_path is Some(_)
}

///|
fn diff_property_lists(
  record_name : String,
  prev_props : Array[PropertyManifest],
  next_props : Array[PropertyManifest],
  changes_out : Array[MigrationChange],
) -> Unit {
  let prev_map : Map[String, PropertyManifest] = Map([])
  for p in prev_props {
    prev_map.set(p.name, p)
  }
  let next_map : Map[String, PropertyManifest] = Map([])
  for p in next_props {
    next_map.set(p.name, p)
  }
  for p in prev_props {
    if !next_map.contains(p.name) {
      let dc = "property:" + record_name + "." + p.name
      changes_out.push(
        MigrationChange::Property(
          id=dc,
          change_type=ChangeType::Removed,
          data_context=dc,
          reason="property no longer exists in the new model",
        ),
      )
    }
  }
  for p in next_props {
    let dc = "property:" + record_name + "." + p.name
    match prev_map.get(p.name) {
      None =>
        changes_out.push(
          MigrationChange::Property(
            id=dc,
            change_type=ChangeType::Added,
            data_context=dc,
            reason="property was added",
          ),
        )
      Some(old_p) =>
        if !is_same_json(
            Some(property_manifest_to_json(old_p)),
            Some(property_manifest_to_json(p)),
          ) {
          let diffs : Array[String] = []
          if old_p.kind_tag != p.kind_tag ||
            old_p.scalar_type != p.scalar_type ||
            old_p.custom_type_name != p.custom_type_name {
            diffs.push("type")
          }
          if old_p.sqlite_type != p.sqlite_type ||
            old_p.postgres_type != p.postgres_type {
            diffs.push("dialect field type")
          }
          if !is_same_json(old_p.custom_args, p.custom_args) {
            diffs.push("args")
          }
          if old_p.collection != p.collection {
            diffs.push("collection")
          }
          if old_p.nullable != p.nullable {
            diffs.push("nullable")
          }
          if !is_same_json(old_p.default_value_json, p.default_value_json) {
            diffs.push("default_value")
          }
          if old_p.backfill_generator != p.backfill_generator {
            diffs.push("backfill_generator")
          }
          if old_p.computed != p.computed {
            diffs.push("computed")
          }
          if !is_same_json(old_p.sensitivity_json, p.sensitivity_json) {
            diffs.push("sensitivity")
          }
          if old_p.external_blob != p.external_blob {
            diffs.push("storage mode")
          }
          changes_out.push(
            MigrationChange::Property(
              id=dc,
              change_type=ChangeType::Changed,
              data_context=dc,
              reason="property " + diffs.join(", ") + " changed",
            ),
          )
        }
    }
  }
}

///|
fn build_migration_diff_pure(
  previous_manifest : MigrationManifest,
  next_manifest : MigrationManifest,
  schema_plan : MigrationSchemaPlan,
  seed_mode : ScopedSequenceSeedMode,
) -> MigrationDiff {
  let changes : Array[MigrationChange] = []
  let required_decisions : Array[MigrationDecisionRequirement] = []

  // 1. Entities & their properties + filtered predicates
  let prev_entities : Map[String, EntityManifest] = Map([])
  for e in previous_manifest.entities {
    prev_entities.set(e.name, e)
  }
  let next_entities : Map[String, EntityManifest] = Map([])
  for e in next_manifest.entities {
    next_entities.set(e.name, e)
  }
  for old_e in previous_manifest.entities {
    if !next_entities.contains(old_e.name) {
      changes.push(
        MigrationChange::Record(
          id="entity:" + old_e.name,
          change_type=ChangeType::Removed,
          data_context="entity:" + old_e.name,
          reason="entity no longer exists in the new model",
        ),
      )
    }
  }
  for e in next_manifest.entities {
    match prev_entities.get(e.name) {
      None => {
        changes.push(
          MigrationChange::Record(
            id="entity:" + e.name,
            change_type=ChangeType::Added,
            data_context="entity:" + e.name,
            reason="entity was added",
          ),
        )
        diff_property_lists(e.name, [], e.properties, changes)
      }
      Some(old_e) => {
        if old_e.is_derived != e.is_derived ||
          !is_same_json(old_e.identity_json, e.identity_json) ||
          !is_same_json(old_e.retention_json, e.retention_json) ||
          !is_same_json(old_e.merged_json, e.merged_json) {
          let parts : Array[String] = []
          if old_e.is_derived != e.is_derived {
            parts.push("derived authority")
          }
          if !is_same_json(old_e.identity_json, e.identity_json) {
            parts.push("application identity")
          }
          if !is_same_json(old_e.retention_json, e.retention_json) {
            parts.push("retention")
          }
          if !is_same_json(old_e.merged_json, e.merged_json) {
            parts.push("merged inputs")
          }
          changes.push(
            MigrationChange::Record(
              id="entity:" + e.name,
              change_type=ChangeType::Changed,
              data_context="entity:" + e.name,
              reason="entity " + parts.join(", ") + " changed",
            ),
          )
        }
        if !is_same_json(old_e.filtered_json, e.filtered_json) &&
          e.filtered_json is Some(_) {
          changes.push(
            MigrationChange::FilteredPredicate(
              id="filtered-predicate:" + e.name,
              record_name=e.name,
              is_relation=false,
              data_context="entity:" + e.name,
              previous_filter_json=old_e.filtered_json,
              next_filter_json=e.filtered_json,
              reason="filtered entity '" +
                e.name +
                "' predicate changed; existing memberships will be re-evaluated and downstream computations rebuilt",
            ),
          )
        }
        diff_property_lists(e.name, old_e.properties, e.properties, changes)
      }
    }
  }

  // 2. Relations & their properties + filtered predicates
  let prev_rels : Map[String, RelationManifest] = Map([])
  for r in previous_manifest.relations {
    prev_rels.set(r.name, r)
  }
  let next_rels : Map[String, RelationManifest] = Map([])
  for r in next_manifest.relations {
    next_rels.set(r.name, r)
  }
  for old_r in previous_manifest.relations {
    if !next_rels.contains(old_r.name) {
      changes.push(
        MigrationChange::Relation(
          id="relation:" + old_r.name,
          change_type=ChangeType::Removed,
          data_context="relation:" + old_r.name,
          reason="relation no longer exists in the new model",
        ),
      )
    }
  }
  for r in next_manifest.relations {
    match prev_rels.get(r.name) {
      None => {
        changes.push(
          MigrationChange::Relation(
            id="relation:" + r.name,
            change_type=ChangeType::Added,
            data_context="relation:" + r.name,
            reason="relation was added",
          ),
        )
        diff_property_lists(r.name, [], r.properties, changes)
      }
      Some(old_r) => {
        if old_r.source != r.source ||
          old_r.target != r.target ||
          old_r.source_property != r.source_property ||
          old_r.target_property != r.target_property ||
          old_r.cardinality != r.cardinality ||
          old_r.is_symmetric != r.is_symmetric ||
          old_r.is_target_reliance != r.is_target_reliance ||
          old_r.is_derived != r.is_derived ||
          !is_same_json(old_r.layout_json, r.layout_json) ||
          !is_same_json(old_r.merged_json, r.merged_json) {
          changes.push(
            MigrationChange::Relation(
              id="relation:" + r.name,
              change_type=ChangeType::Changed,
              data_context="relation:" + r.name,
              reason="relation endpoints, cardinality, reliance, layout, or derived flag changed",
            ),
          )
        }
        if !is_same_json(old_r.filtered_json, r.filtered_json) &&
          r.filtered_json is Some(_) {
          changes.push(
            MigrationChange::FilteredPredicate(
              id="filtered-predicate:" + r.name,
              record_name=r.name,
              is_relation=true,
              data_context="relation:" + r.name,
              previous_filter_json=old_r.filtered_json,
              next_filter_json=r.filtered_json,
              reason="filtered relation '" +
                r.name +
                "' predicate changed; existing memberships will be re-evaluated and downstream computations rebuilt",
            ),
          )
        }
        diff_property_lists(r.name, old_r.properties, r.properties, changes)
      }
    }
  }

  // 3. Dictionaries
  let prev_dicts : Map[String, DictionaryManifest] = Map([])
  for d in previous_manifest.dictionaries {
    prev_dicts.set(d.name, d)
  }
  let next_dicts : Map[String, DictionaryManifest] = Map([])
  for d in next_manifest.dictionaries {
    next_dicts.set(d.name, d)
  }
  for old_d in previous_manifest.dictionaries {
    if !next_dicts.contains(old_d.name) {
      changes.push(
        MigrationChange::Dictionary(
          id="global:" + old_d.name,
          change_type=ChangeType::Removed,
          data_context="global:" + old_d.name,
          reason="dictionary no longer exists in the new model",
        ),
      )
    }
  }
  for d in next_manifest.dictionaries {
    match prev_dicts.get(d.name) {
      None =>
        changes.push(
          MigrationChange::Dictionary(
            id="global:" + d.name,
            change_type=ChangeType::Added,
            data_context="global:" + d.name,
            reason="dictionary was added",
          ),
        )
      Some(old_d) =>
        if !is_same_json(
            Some(dictionary_manifest_to_json(old_d)),
            Some(dictionary_manifest_to_json(d)),
          ) {
          changes.push(
            MigrationChange::Dictionary(
              id="global:" + d.name,
              change_type=ChangeType::Changed,
              data_context="global:" + d.name,
              reason="dictionary type, collection, default_value, or computed flag changed",
            ),
          )
        }
    }
  }

  // 4. Computations (all 12 sync/async kinds, ScopedSequence, StateMachine state graphs)
  let prev_comps : Map[String, ComputationManifest] = Map([])
  for c in previous_manifest.computations {
    prev_comps.set(c.id, c)
  }
  let next_comps : Map[String, ComputationManifest] = Map([])
  for c in next_manifest.computations {
    next_comps.set(c.id, c)
  }
  for old_c in previous_manifest.computations {
    if !next_comps.contains(old_c.id) {
      changes.push(
        MigrationChange::Computation(
          id=old_c.id,
          data_context=old_c.data_context,
          computation_type=old_c.computation_type,
          change_type=ComputationChangeType::Removed,
          detected={
            data_deps_changed: false,
            event_deps_changed: false,
            args_changed: false,
            output_signature_changed: false,
            state_signature_changed: false,
            state_graph_changed: false,
            allocation_signature_changed: false,
            function_signature_changed: false,
            needs_event_rebuild_handler: false,
            needs_async_completion_handler: false,
          },
          recommendation=ComputationRecommendation::Ignore,
          reason="computation no longer exists in the new model",
        ),
      )
    }
  }

  for c in next_manifest.computations {
    let old_opt = prev_comps.get(c.id)
    let sg_change = get_state_graph_change(old_opt, c)
    let sg_needs_mapping = match sg_change {
      Some(ch) => requires_state_graph_mapping(ch)
      None => false
    }
    let is_scoped_seq = c.computation_type == "ScopedSequence"
    let detected : ComputationDetected = match old_opt {
      None =>
        {
          data_deps_changed: true,
          event_deps_changed: c.is_event_based,
          args_changed: true,
          output_signature_changed: true,
          state_signature_changed: true,
          state_graph_changed: false,
          allocation_signature_changed: c.allocation_signature is Some(_),
          function_signature_changed: true,
          needs_event_rebuild_handler: c.is_event_based && !is_scoped_seq,
          needs_async_completion_handler: c.is_async,
        }
      Some(old_c) =>
        {
          data_deps_changed: old_c.data_deps_signature != c.data_deps_signature,
          event_deps_changed: old_c.event_deps_signature !=
          c.event_deps_signature,
          args_changed: old_c.args_signature != c.args_signature,
          output_signature_changed: old_c.output_signature != c.output_signature,
          state_signature_changed: old_c.state_signature != c.state_signature,
          state_graph_changed: sg_needs_mapping,
          allocation_signature_changed: old_c.allocation_signature !=
          c.allocation_signature,
          function_signature_changed: old_c.function_signature !=
          c.function_signature,
          needs_event_rebuild_handler: c.is_event_based && !is_scoped_seq,
          needs_async_completion_handler: c.is_async,
        }
    }

    let (change_type, recommendation, recommended_decision, reason) = match
      old_opt {
      None =>
        if is_scoped_seq {
          (
            ComputationChangeType::Added,
            ComputationRecommendation::NeedsReview,
            ComputationDecisionKind::Unrebuildable,
            "new scoped sequence allocation computation requires approved initialization decision",
          )
        } else {
          (
            ComputationChangeType::Added,
            ComputationRecommendation::Rebuild,
            ComputationDecisionKind::Changed,
            "new computation requires approved rebuild",
          )
        }
      Some(old_c) =>
        if old_c.allocation_signature != c.allocation_signature {
          (
            ComputationChangeType::Changed,
            ComputationRecommendation::NeedsReview,
            ComputationDecisionKind::Unrebuildable,
            "scoped sequence allocation specification changed",
          )
        } else if old_c.computation_type != c.computation_type ||
          old_c.is_event_based != c.is_event_based ||
          old_c.is_async != c.is_async ||
          old_c.data_deps_signature != c.data_deps_signature ||
          old_c.event_deps_signature != c.event_deps_signature ||
          old_c.args_signature != c.args_signature ||
          old_c.output_signature != c.output_signature {
          (
            ComputationChangeType::Changed,
            ComputationRecommendation::NeedsReview,
            ComputationDecisionKind::Changed,
            "computation structure, type, dependencies, or args changed",
          )
        } else if old_c.state_signature != c.state_signature {
          (
            ComputationChangeType::StateOnly,
            ComputationRecommendation::NeedsReview,
            ComputationDecisionKind::StateOnly,
            "computation state changed without output structure changes",
          )
        } else if old_c.function_signature != c.function_signature {
          (
            ComputationChangeType::PossiblyChanged,
            ComputationRecommendation::NeedsReview,
            ComputationDecisionKind::Changed,
            "computation function version or callback changed and requires semantic review",
          )
        } else {
          (
            ComputationChangeType::Unchanged,
            ComputationRecommendation::Ignore,
            ComputationDecisionKind::Unchanged,
            "computation is structurally unchanged",
          )
        }
    }

    changes.push(
      MigrationChange::Computation(
        id=c.id,
        data_context=c.data_context,
        computation_type=c.computation_type,
        change_type~,
        detected~,
        recommendation~,
        reason~,
      ),
    )

    if recommendation != ComputationRecommendation::Ignore {
      required_decisions.push(
        MigrationDecisionRequirement::Computation(
          id=c.id,
          data_context=c.data_context,
          recommended_decision~,
          reason~,
        ),
      )
      if is_scoped_seq {
        match lookup_sequence_manifest(next_manifest, c.id) {
          Some(seq) =>
            match seq.initialize_from_json {
              Some(init_json) =>
                match extract_initializer_value_path(init_json) {
                  Some(vp) =>
                    required_decisions.push(
                      MigrationDecisionRequirement::ScopedSequenceSeed(
                        id=seq.id,
                        data_context=seq.data_context,
                        sequence_name=seq.sequence_name,
                        host_record=seq.host_record,
                        target_property=seq.target_property,
                        scope_signature=seq.scope_signature,
                        value_path=vp,
                        mode=seed_mode,
                        reason="ScopedSequence '" +
                          seq.sequence_name +
                          "' requires approved seed initialization from " +
                          seq.host_record +
                          "." +
                          vp,
                      ),
                    )
                  None => ()
                }
              None => ()
            }
          None => ()
        }
      }
    }

    // StateMachine state-graph mapping requirement is emitted independently of recommendation
    match (sg_change, c.state_graph) {
      (Some(ch), Some(next_sg)) if requires_state_graph_mapping(ch) =>
        required_decisions.push(
          MigrationDecisionRequirement::StateGraphMapping(
            data_context=c.data_context,
            removed_state_names=ch.removed_state_names.copy(),
            added_state_names=ch.added_state_names.copy(),
            next_node_names=next_sg.node_names.copy(),
            previous_initial_state_name=ch.previous_initial_state_name,
            next_initial_state_name=ch.next_initial_state_name,
            reason="StateMachine state graph changed (removed: [" +
              ch.removed_state_names.join(", ") +
              "], added: [" +
              ch.added_state_names.join(", ") +
              "], initialState: " +
              ch.previous_initial_state_name +
              " -> " +
              ch.next_initial_state_name +
              "); persisted states require explicit mapping",
          ),
        )
      _ => ()
    }
  }

  // 5. Storage DDL & blocking changes
  for op in schema_plan.pre_recompute_ddl {
    match op {
      AdditiveDDLOp::CreateTable(logical_path~, description~, ..) =>
        changes.push(
          MigrationChange::Storage(
            id=logical_path,
            change_type=ChangeType::Added,
            data_context=logical_path,
            reason=description,
          ),
        )
      AdditiveDDLOp::AddColumn(logical_path~, description~, ..) =>
        changes.push(
          MigrationChange::Storage(
            id=logical_path,
            change_type=ChangeType::Added,
            data_context=logical_path,
            reason=description,
          ),
        )
    }
  }
  for op in schema_plan.text_collations {
    changes.push(
      TextCollation(
        id=op.table_name,
        table_name=op.table_name,
        columns=op.columns.copy(),
        data_context=op.table_name,
        reason=op.description,
      ),
    )
  }
  for op in schema_plan.column_promotions {
    changes.push(
      MigrationChange::ColumnPromotion(
        id=op.table_name + "." + op.column_name,
        table_name=op.table_name,
        column_name=op.column_name,
        data_context=op.logical_path,
        evolution_kind=op.evolution_kind,
        old_logical_kind=op.old_logical_kind,
        new_logical_kind=op.new_logical_kind,
        old_nullable=op.old_nullable,
        new_nullable=op.new_nullable,
        reason=op.description,
      ),
    )
  }
  for b in schema_plan.blocking_changes {
    changes.push(
      MigrationChange::Storage(
        id=b.logical_path,
        change_type=ChangeType::Blocked,
        data_context=b.logical_path,
        reason=b.reason,
      ),
    )
  }

  for change in schema_plan.relation_index_changes {
    changes.push(
      MigrationChange::Storage(
        id=change.index.name,
        change_type=change.change_type,
        data_context="relation:" + change.record_name,
        reason=change.reason(),
      ),
    )
  }

  // 6. Managed constraint changes & removal approval requirements
  for cc in schema_plan.constraint_changes {
    let dc = "constraint:" +
      cc.record_name.unwrap_or(cc.table_name) +
      "." +
      cc.constraint_name.unwrap_or(cc.physical_name)
    changes.push(
      MigrationChange::Constraint(
        id=cc.physical_name,
        change_type=cc.change_type,
        data_context=dc,
        constraint_kind=cc.constraint_kind,
        table_name=cc.table_name,
        physical_name=cc.physical_name,
        previous_definition=cc.previous_definition,
        next_definition=cc.next_definition,
        reason=cc.reason,
      ),
    )
    if cc.requires_approval {
      match cc.previous_definition {
        Some(prev_def) =>
          required_decisions.push(
            MigrationDecisionRequirement::ConstraintRemoval(
              table_name=cc.table_name,
              physical_name=cc.physical_name,
              constraint_kind=cc.constraint_kind,
              previous_definition=prev_def,
              record_name=cc.record_name,
              constraint_name=cc.constraint_name,
              reason=cc.reason,
            ),
          )
        None => ()
      }
    }
  }

  // 7. v2 Managed secondary indexes, PolicyBindings, Outboxes, ScheduledTriggers & ExternalProcesses
  let prev_mi_map : Map[String, ManagedIndexManifest] = Map([])
  for mi in previous_manifest.storage.managed_indexes {
    prev_mi_map.set(mi.table_name + "\u0000" + mi.physical_name, mi)
  }
  let next_mi_map : Map[String, ManagedIndexManifest] = Map([])
  for mi in next_manifest.storage.managed_indexes {
    next_mi_map.set(mi.table_name + "\u0000" + mi.physical_name, mi)
  }
  for mi in previous_manifest.storage.managed_indexes {
    let key = mi.table_name + "\u0000" + mi.physical_name
    if !next_mi_map.contains(key) {
      let dc = "index:" + mi.table_name + "." + mi.physical_name
      changes.push(
        MigrationChange::Storage(
          id=dc,
          change_type=ChangeType::Removed,
          data_context=dc,
          reason="managed secondary index '" +
            mi.physical_name +
            "' on '" +
            mi.table_name +
            "' was removed",
        ),
      )
    }
  }
  for mi in next_manifest.storage.managed_indexes {
    let key = mi.table_name + "\u0000" + mi.physical_name
    let dc = "index:" + mi.table_name + "." + mi.physical_name
    match prev_mi_map.get(key) {
      None =>
        changes.push(
          MigrationChange::Storage(
            id=dc,
            change_type=ChangeType::Added,
            data_context=dc,
            reason="managed secondary index '" +
              mi.physical_name +
              "' on '" +
              mi.table_name +
              "' was added",
          ),
        )
      Some(old_mi) =>
        if old_mi.columns != mi.columns ||
          old_mi.unique != mi.unique ||
          !is_same_json(old_mi.where_clause_json, mi.where_clause_json) ||
          !is_same_json(
            Some(old_mi.index_method_json),
            Some(mi.index_method_json),
          ) {
          changes.push(
            MigrationChange::Storage(
              id=dc,
              change_type=ChangeType::Changed,
              data_context=dc,
              reason="managed secondary index '" +
                mi.physical_name +
                "' on '" +
                mi.table_name +
                "' definition changed",
            ),
          )
        }
    }
  }

  let prev_ob_map : Map[String, OutboxManifest] = Map([])
  for ob in previous_manifest.outboxes {
    prev_ob_map.set(ob.name, ob)
  }
  let next_ob_map : Map[String, OutboxManifest] = Map([])
  for ob in next_manifest.outboxes {
    next_ob_map.set(ob.name, ob)
  }
  for ob in previous_manifest.outboxes {
    if !next_ob_map.contains(ob.name) {
      let dc = "outbox:" + ob.name
      changes.push(
        MigrationChange::Storage(
          id=dc,
          change_type=ChangeType::Removed,
          data_context=dc,
          reason="outbox '" + ob.name + "' was removed",
        ),
      )
    }
  }
  for ob in next_manifest.outboxes {
    let dc = "outbox:" + ob.name
    match prev_ob_map.get(ob.name) {
      None =>
        changes.push(
          MigrationChange::Storage(
            id=dc,
            change_type=ChangeType::Added,
            data_context=dc,
            reason="outbox '" + ob.name + "' was added",
          ),
        )
      Some(old_ob) =>
        if old_ob.signature != ob.signature {
          changes.push(
            MigrationChange::Storage(
              id=dc,
              change_type=ChangeType::Changed,
              data_context=dc,
              reason="outbox '" + ob.name + "' specification changed",
            ),
          )
        }
    }
  }

  let prev_st_map : Map[String, ScheduledTriggerManifest] = Map([])
  for st in previous_manifest.scheduled_triggers {
    prev_st_map.set(st.name, st)
  }
  let next_st_map : Map[String, ScheduledTriggerManifest] = Map([])
  for st in next_manifest.scheduled_triggers {
    next_st_map.set(st.name, st)
  }
  for st in previous_manifest.scheduled_triggers {
    if !next_st_map.contains(st.name) {
      let dc = "scheduled-trigger:" + st.name
      changes.push(
        MigrationChange::Storage(
          id=dc,
          change_type=ChangeType::Removed,
          data_context=dc,
          reason="scheduled trigger '" + st.name + "' was removed",
        ),
      )
    }
  }
  for st in next_manifest.scheduled_triggers {
    let dc = "scheduled-trigger:" + st.name
    match prev_st_map.get(st.name) {
      None =>
        changes.push(
          MigrationChange::Storage(
            id=dc,
            change_type=ChangeType::Added,
            data_context=dc,
            reason="scheduled trigger '" + st.name + "' was added",
          ),
        )
      Some(old_st) =>
        if old_st.signature != st.signature {
          changes.push(
            MigrationChange::Storage(
              id=dc,
              change_type=ChangeType::Changed,
              data_context=dc,
              reason="scheduled trigger '" + st.name + "' specification changed",
            ),
          )
        }
    }
  }

  let prev_ep_map : Map[String, ExternalProcessManifest] = Map([])
  for ep in previous_manifest.external_processes {
    prev_ep_map.set(ep.name, ep)
  }
  let next_ep_map : Map[String, ExternalProcessManifest] = Map([])
  for ep in next_manifest.external_processes {
    next_ep_map.set(ep.name, ep)
  }
  for ep in previous_manifest.external_processes {
    if !next_ep_map.contains(ep.name) {
      let dc = "external-process:" + ep.name
      changes.push(
        MigrationChange::Storage(
          id=dc,
          change_type=ChangeType::Removed,
          data_context=dc,
          reason="external process '" + ep.name + "' was removed",
        ),
      )
    }
  }
  for ep in next_manifest.external_processes {
    let dc = "external-process:" + ep.name
    match prev_ep_map.get(ep.name) {
      None =>
        changes.push(
          MigrationChange::Storage(
            id=dc,
            change_type=ChangeType::Added,
            data_context=dc,
            reason="external process '" + ep.name + "' was added",
          ),
        )
      Some(old_ep) =>
        if old_ep.signature != ep.signature {
          changes.push(
            MigrationChange::Storage(
              id=dc,
              change_type=ChangeType::Changed,
              data_context=dc,
              reason="external process '" + ep.name + "' specification changed",
            ),
          )
        }
    }
  }

  let prev_pb_set : Map[String, Bool] = Map([])
  for pb in previous_manifest.policy_bindings {
    prev_pb_set.set(pb.interaction_name + ":" + pb.signature, true)
  }
  let next_pb_set : Map[String, Bool] = Map([])
  for pb in next_manifest.policy_bindings {
    next_pb_set.set(pb.interaction_name + ":" + pb.signature, true)
  }
  for pb in previous_manifest.policy_bindings {
    let k = pb.interaction_name + ":" + pb.signature
    if !next_pb_set.contains(k) {
      let dc = "policy:" + k
      changes.push(
        MigrationChange::Storage(
          id=dc,
          change_type=ChangeType::Removed,
          data_context=dc,
          reason="policy binding on interaction '" +
            pb.interaction_name +
            "' was removed",
        ),
      )
    }
  }
  for pb in next_manifest.policy_bindings {
    let k = pb.interaction_name + ":" + pb.signature
    if !prev_pb_set.contains(k) {
      let dc = "policy:" + k
      changes.push(
        MigrationChange::Storage(
          id=dc,
          change_type=ChangeType::Added,
          data_context=dc,
          reason="policy binding on interaction '" +
            pb.interaction_name +
            "' was added",
        ),
      )
    }
  }

  finalize_diff_structure(
    previous_manifest,
    next_manifest,
    changes,
    required_decisions,
    schema_plan.blocking_changes.copy(),
    [],
    schema_plan.constraint_changes,
    schema_plan.fact_property_backfills,
    column_promotions=schema_plan.column_promotions,
    relation_index_changes=schema_plan.relation_index_changes,
  )
}

///|
fn finalize_diff_structure(
  previous_manifest : MigrationManifest,
  next_manifest : MigrationManifest,
  changes : Array[MigrationChange],
  required_decisions : Array[MigrationDecisionRequirement],
  blocking_changes : Array[StorageBlockingChange],
  destructive_scopes : Array[DestructiveScopeEntry],
  constraint_changes : Array[MigrationConstraintChange],
  fact_property_backfills : Array[FactPropertyBackfillPlan],
  column_promotions~ : Array[ColumnPromotionOp] = [],
  relation_index_changes~ : Array[RelationIndexChange] = [],
) -> MigrationDiff {
  // Deduplicate & sort changes deterministically by canonical key
  let change_map : Map[String, MigrationChange] = Map([])
  for c in changes {
    change_map.set(change_key(c), c)
  }
  let change_keys : Array[String] = []
  change_map.each(fn(k, _v) { change_keys.push(k) })
  change_keys.sort()
  let sorted_changes : Array[MigrationChange] = []
  for k in change_keys {
    match change_map.get(k) {
      Some(c) => sorted_changes.push(c)
      None => ()
    }
  }

  // Deduplicate & sort requirements deterministically by canonical key
  let req_map : Map[String, MigrationDecisionRequirement] = Map([])
  for r in required_decisions {
    req_map.set(requirement_key(r), r)
  }
  let req_keys : Array[String] = []
  req_map.each(fn(k, _v) { req_keys.push(k) })
  req_keys.sort()
  let sorted_reqs : Array[MigrationDecisionRequirement] = []
  for k in req_keys {
    match req_map.get(k) {
      Some(r) => sorted_reqs.push(r)
      None => ()
    }
  }

  let sorted_blocking = blocking_changes.copy()
  sorted_blocking.sort_by(fn(a, b) {
    let c1 = a.logical_path.compare(b.logical_path)
    if c1 != 0 {
      c1
    } else {
      a.kind.as_str().compare(b.kind.as_str())
    }
  })

  let scope_map : Map[String, DestructiveScopeEntry] = Map([])
  for s in destructive_scopes {
    scope_map.set(s.data_context + ":" + s.record_name.unwrap_or(""), s)
  }
  let scope_keys : Array[String] = []
  scope_map.each(fn(k, _v) { scope_keys.push(k) })
  scope_keys.sort()
  let sorted_scopes : Array[DestructiveScopeEntry] = []
  for k in scope_keys {
    match scope_map.get(k) {
      Some(s) => sorted_scopes.push(s)
      None => ()
    }
  }

  let takeovers : Array[ComputationTakeoverSummary] = []
  for r in sorted_reqs {
    match r {
      MigrationDecisionRequirement::ComputationTakeover(
        data_context~,
        computation_id~,
        target_type~,
        expected_existing_count~,
        expected_host_count~,
        ..
      ) =>
        takeovers.push({
          data_context,
          computation_id,
          target_type,
          expected_existing_count,
          expected_host_count,
        })
      _ => ()
    }
  }

  let compatibility = classify_migration_compatibility(
    previous_manifest,
    next_manifest,
    constraint_changes,
    sorted_reqs,
    None,
    fact_property_backfills,
    column_promotions~,
    relation_index_changes~,
  )

  let draft : MigrationDiff = {
    version: 2,
    status: MigrationDiffStatus::Generated,
    from_model_hash: previous_manifest.model_hash,
    to_model_hash: next_manifest.model_hash,
    diff_hash: "",
    generator_version: migration_manifest_generator_version,
    summary: {
      change_count: sorted_changes.length(),
      required_decision_count: sorted_reqs.length(),
      blocking_change_count: sorted_blocking.length(),
      computation_takeovers: takeovers,
    },
    changes: sorted_changes,
    required_decisions: sorted_reqs,
    decisions: [],
    safety: {
      blocking_changes: sorted_blocking,
      destructive_scopes: sorted_scopes,
    },
    compatibility,
  }
  let diff_hash = compute_migration_diff_hash(draft)
  { ..draft, diff_hash, }
}

///|
async fn query_table_row_count(
  driver : &@driver.DatabaseDriver,
  table_name : String,
) -> Int32 raise MigrationError {
  let sql = "SELECT COUNT(*) AS cnt FROM " + quote_sql_ident(table_name)
  let rows = driver.query(sql, []) catch {
    err => raise MigrationError::Driver(err)
  }
  if rows.length() == 0 {
    return 0
  }
  match rows[0].get("cnt") {
    Some(v) => sql_value_to_int32(v)
    None => 0
  }
}

///|
async fn query_table_non_null_count(
  driver : &@driver.DatabaseDriver,
  table_name : String,
  column_name : String,
) -> Int32 raise MigrationError {
  let sql = "SELECT COUNT(" +
    quote_sql_ident(column_name) +
    ") AS cnt FROM " +
    quote_sql_ident(table_name)
  let rows = driver.query(sql, []) catch {
    err => raise MigrationError::Driver(err)
  }
  if rows.length() == 0 {
    return 0
  }
  match rows[0].get("cnt") {
    Some(v) => sql_value_to_int32(v)
    None => 0
  }
}

///|
fn find_storage_record(
  manifest : MigrationManifest,
  record_name : String,
) -> StorageRecordManifest? {
  for r in manifest.storage.records {
    if r.record_name == record_name {
      return Some(r)
    }
  }
  None
}

///|
/// The inputs whose rows are rows of `record_name`, when these share a table
/// with other inputs of a merged record; none when the table is its own.
fn merged_inputs_in_manifest(
  manifest : MigrationManifest,
  record_name : String,
) -> Array[String] {
  let merged : Map[String, Array[String]] = Map([])
  let bases : Map[String, String] = Map([])
  let add = fn(
    name : String,
    merged_json : Json?,
    inputs_key : String,
    filtered_json : Json?,
    base_key : String,
  ) {
    if merged_json is Some(Object(fields)) {
      merged[name] = extract_string_array_field(fields, inputs_key)
    }
    if filtered_json is Some(Object(fields)) &&
      extract_non_empty_string_field(fields, base_key) is Some(base) {
      bases[name] = base
    }
  }
  for e in manifest.entities {
    add(e.name, e.merged_json, "input_entities", e.filtered_json, "base_entity")
  }
  for r in manifest.relations {
    add(
      r.name,
      r.merged_json,
      "input_relations",
      r.filtered_json,
      "base_relation",
    )
  }
  // The records with rows of their own that `name` is made of.
  let own_rows = fn(name : String) -> Array[String] {
    let out : Array[String] = []
    let pending = [name]
    while pending.pop() is Some(next) {
      if merged.get(next) is Some(inputs) {
        pending.append(inputs)
      } else if bases.get(next) is Some(base) {
        pending.push(base)
      } else if !out.contains(next) {
        out.push(next)
      }
    }
    out
  }
  let rows = own_rows(record_name)
  if merged.keys().any(name => own_rows(name).contains(rows[0])) {
    rows
  } else {
    []
  }
}

///|
/// The ids of the rows of `record_name` in a database `manifest` describes; for
/// a relation kept in a foreign key, those of the rows that have a link. It is
/// for a computation that takes the record over, and its approval: the rows of
/// other records in the same table are not among them.
///
/// The migration deletes by `ERStorage::match_foreign_key_hosts` and the like,
/// which know the schema it leads to. Here only the manifest is there for the
/// schema the tables still have, so the same rule is read from that.
async fn query_live_record_ids(
  driver : &@driver.DatabaseDriver,
  manifest : MigrationManifest,
  record_name : String,
) -> Array[String] raise MigrationError {
  guard find_storage_record(manifest, record_name) is Some(stored) &&
    stored.table_name is Some(table) else {
    return []
  }
  let mut rows_of = record_name
  let conditions : Array[String] = []
  if stored.layout_kind is Some("InlineForeignKey") &&
    stored.attributes is [key, ..] &&
    manifest.relations.iter().find_first(r => r.name == record_name)
    is Some(relation) {
    rows_of = if relation.cardinality == @core.Cardinality::OneToMany.as_str() {
      relation.target
    } else {
      relation.source
    }
    // A property of that name in the table is the column of the key.
    let column = manifest.storage.records
      .iter()
      .filter(r => r.kind == "entity" && r.table_name == Some(table))
      .flat_map(r => r.attributes.iter())
      .find_first(a => a.name == key.name)
      .map_or(key.column_name, a => a.column_name)
    conditions.push(quote_sql_ident(column) + " IS NOT NULL")
  }
  let inputs = merged_inputs_in_manifest(manifest, rows_of)
  if !inputs.is_empty() {
    let dialect = driver.dialect()
    let places = inputs.mapi((i, _) => dialect.placeholder(i + 1)).join(", ")
    conditions.push(
      quote_sql_ident(@storage.merged_type_column_name) + " IN (\{places})",
    )
  }
  let sql = "SELECT \"id\" AS row_id FROM " +
    quote_sql_ident(table) +
    (if conditions.is_empty() { "" } else { " WHERE " }) +
    conditions.join(" AND ")
  let ids = driver
    .query(sql, inputs.map(input => @driver.SqlValue::Text(input)))
    .filter_map(row => row.get("row_id").map(sql_value_to_id_string))
    .filter(id => !id.is_empty()) catch {
      err => raise MigrationError::Driver(err)
    }
  ids.sort()
  ids
}

///|
async fn query_table_any_non_null_count(
  driver : &@driver.DatabaseDriver,
  table_name : String,
  column_names : Array[String],
) -> Int32 raise MigrationError {
  if column_names.length() == 0 {
    return 0
  }
  let preds : Array[String] = []
  for c in column_names {
    preds.push(quote_sql_ident(c) + " IS NOT NULL")
  }
  let sql = "SELECT COUNT(*) AS cnt FROM " +
    quote_sql_ident(table_name) +
    " WHERE (" +
    preds.join(" OR ") +
    ")"
  let rows = driver.query(sql, []) catch {
    err => raise MigrationError::Driver(err)
  }
  if rows.length() == 0 {
    return 0
  }
  match rows[0].get("cnt") {
    Some(v) => sql_value_to_int32(v)
    None => 0
  }
}

///|
async fn read_live_takeover_scope(
  driver : &@driver.DatabaseDriver,
  previous_manifest : MigrationManifest,
  comp : ComputationManifest,
) -> (Int32, Int32?, Array[String]) raise MigrationError {
  match find_storage_record(previous_manifest, comp.target_record) {
    None => (0, None, [])
    Some(srec) =>
      match comp.target_kind {
        "property" => {
          let tbl = match srec.table_name {
            Some(t) => t
            None => return (0, Some(0), [])
          }
          let prop_name = comp.target_property.unwrap_or("")
          let mut col_name = prop_name
          for a in srec.attributes {
            if a.name == prop_name {
              col_name = a.column_name
              break
            }
          }
          let host_count = query_table_row_count(driver, tbl)
          let existing_count = query_table_non_null_count(driver, tbl, col_name)
          (existing_count, Some(host_count), [])
        }
        "properties" => {
          let tbl = match srec.table_name {
            Some(t) => t
            None => return (0, Some(0), [])
          }
          let col_names : Array[String] = []
          for prop_name in comp.target_properties {
            match
              lookup_property_manifest(
                previous_manifest,
                comp.target_record,
                prop_name,
              ) {
              Some(pp) if !pp.computed =>
                for a in srec.attributes {
                  if a.name == prop_name && !col_names.contains(a.column_name) {
                    col_names.push(a.column_name)
                    break
                  }
                }
              _ => ()
            }
          }
          let host_count = query_table_row_count(driver, tbl)
          let existing_count = query_table_any_non_null_count(
            driver, tbl, col_names,
          )
          (existing_count, Some(host_count), [])
        }
        _ => {
          let ids = query_live_record_ids(
            driver,
            previous_manifest,
            comp.target_record,
          )
          (ids.length(), None, ids)
        }
      }
  }
}

///|
/// Propagates dirty computation seeds using the single authoritative property-level
/// `MigrationDependencyGraph` (`dependency_graph.mbt`).
fn build_affected_rebuild_plan_from_seeds(
  previous_manifest : MigrationManifest,
  next_manifest : MigrationManifest,
  seed_output_ids : Map[String, Bool],
  seed_state_only_ids : Map[String, Bool],
  seed_state_remap_ids~ : Map[String, Bool] = Map([]),
  preserve_takeover_ids~ : Map[String, Bool] = Map([]),
  other_links~ : Array[String] = [],
) -> Array[ComputationRebuildItem] {
  let graph = MigrationDependencyGraph::from_manifest(next_manifest)
  let dirty = ChannelClosure::new()
  // Links the next version did not read become those of a relation of it, or are gone
  for relation in other_links {
    for name in touched_by_links_of(previous_manifest, next_manifest, relation) {
      let _ = dirty.add_channel("lifecycle:" + name)
    }
  }

  // Seed dirty lifecycle channels from added/changed filtered & merged views (entities and relations)
  let prev_entities : Map[String, EntityManifest] = Map([])
  for e in previous_manifest.entities {
    prev_entities.set(e.name, e)
  }
  for e in next_manifest.entities {
    if e.filtered_json is Some(_) {
      match prev_entities.get(e.name) {
        None => {
          let _ = dirty.add_channel("lifecycle:" + e.name)
        }
        Some(prev_e) =>
          if !is_same_json(prev_e.filtered_json, e.filtered_json) {
            let _ = dirty.add_channel("lifecycle:" + e.name)
          }
      }
    }
    if e.merged_json is Some(_) {
      match prev_entities.get(e.name) {
        None => {
          let _ = dirty.add_channel("lifecycle:" + e.name)
        }
        Some(prev_e) =>
          if !is_same_json(prev_e.merged_json, e.merged_json) {
            let _ = dirty.add_channel("lifecycle:" + e.name)
          }
      }
    }
  }
  let prev_rels : Map[String, RelationManifest] = Map([])
  for r in previous_manifest.relations {
    prev_rels.set(r.name, r)
  }
  for r in next_manifest.relations {
    if r.filtered_json is Some(_) {
      match prev_rels.get(r.name) {
        None => {
          let _ = dirty.add_channel("lifecycle:" + r.name)
        }
        Some(prev_r) =>
          if !is_same_json(prev_r.filtered_json, r.filtered_json) {
            let _ = dirty.add_channel("lifecycle:" + r.name)
          }
      }
    }
    if r.merged_json is Some(_) {
      match prev_rels.get(r.name) {
        None => {
          let _ = dirty.add_channel("lifecycle:" + r.name)
        }
        Some(prev_r) =>
          if !is_same_json(prev_r.merged_json, r.merged_json) {
            let _ = dirty.add_channel("lifecycle:" + r.name)
          }
      }
    }
  }

  // A dictionary gives its default as long as nothing is stored: with another default it may give
  // another value. Whether something is stored is not known here. One that is computed holds its
  // default where there was no row to compute from, so it is computed again.
  let of_another_default : Map[String, Bool] = Map([])
  for d in next_manifest.dictionaries {
    let before = previous_manifest.dictionaries
      .iter()
      .find_first(p => p.name == d.name && p.computed == d.computed)
    let is_same = match before {
      Some(before) =>
        is_same_json(before.default_value_json, d.default_value_json) &&
        (d.default_value_json is None || before.scalar_type == d.scalar_type)
      // A computation that is new is a change of its own.
      None => d.computed || d.default_value_json is None
    }
    if !is_same {
      if d.computed {
        of_another_default["global:" + d.name] = true
      } else {
        let _ = dirty.add_channel("dict:" + d.name)
      }
    }
  }

  let output_rebuild : Map[String, Bool] = Map([])
  let state_rebuild : Map[String, Bool] = Map([])
  let is_seed_map : Map[String, Bool] = Map([])

  for c in next_manifest.computations {
    if seed_output_ids.contains(c.id) {
      output_rebuild.set(c.id, true)
      state_rebuild.set(c.id, true)
      is_seed_map.set(c.id, true)
      let _ = graph.seed_computation_output(c, dirty, include_deleting=true)
    } else if seed_state_only_ids.contains(c.id) {
      state_rebuild.set(c.id, true)
      is_seed_map.set(c.id, true)
      // StateOnly + StateGraphMapping aligns persisted state AND
      // property/global output columns/dictionaries without invoking EventRebuildHandler
      // (`rebuild_output=false`), so downstream views and data computations MUST observe its
      // exact output channel (`prop:<R>.<P>`, `dict:<D>`, or `lifecycle:<R>` for `_isDeleted_`).
      // Pure StateOnly (without StateGraphMapping) leaves outputs untouched and does not dirty downstream.
      if seed_state_remap_ids.contains(c.id) &&
        (
          c.target_kind == "property" ||
          c.target_kind == "properties" ||
          c.target_kind == "global"
        ) {
        let _ = graph.seed_computation_output(c, dirty, include_deleting=true)
      }
    }
    if of_another_default.contains(c.data_context) &&
      !output_rebuild.contains(c.id) {
      output_rebuild.set(c.id, true)
      state_rebuild.set(c.id, true)
      let _ = graph.seed_computation_output(c, dirty, include_deleting=true)
    }
  }

  // Fixpoint propagation across the single authoritative three-channel graph:
  // multi-hop reliance cascades, Filtered*/Merged* view triggers & property projections,
  // and downstream data-based computations.
  let mut progress = true
  while progress {
    progress = false
    graph.expand_channel_closure(dirty)
    for c in next_manifest.computations {
      if output_rebuild.contains(c.id) {
        continue
      }
      // Keep a StateOnly+StateGraphMapping StateMachine or TakeoverPreserveExisting at rebuild_output=false
      if (
          preserve_takeover_ids.contains(c.id) ||
          (
            seed_state_remap_ids.contains(c.id) &&
            seed_state_only_ids.contains(c.id)
          )
        ) &&
        !seed_output_ids.contains(c.id) {
        continue
      }
      if graph.is_computation_dirtied(c, dirty) {
        output_rebuild.set(c.id, true)
        state_rebuild.set(c.id, true)
        let _ = graph.seed_computation_output(c, dirty, include_deleting=true)
        progress = true
      }
    }
  }

  let plan : Array[ComputationRebuildItem] = []
  for c in next_manifest.computations {
    if state_rebuild.contains(c.id) || output_rebuild.contains(c.id) {
      plan.push({
        computation_id: c.id,
        data_context: c.data_context,
        rebuild_state: state_rebuild.contains(c.id),
        rebuild_output: output_rebuild.contains(c.id),
        is_seed: is_seed_map.contains(c.id),
      })
    }
  }
  plan
}

///|
fn build_provisional_rebuild_plan(
  previous_manifest : MigrationManifest,
  next_manifest : MigrationManifest,
  changes : Array[MigrationChange],
  other_links~ : Array[String] = [],
) -> Array[ComputationRebuildItem] {
  let seed_output : Map[String, Bool] = Map([])
  let seed_state_only : Map[String, Bool] = Map([])
  let seed_state_remap : Map[String, Bool] = Map([])
  for ch in changes {
    match ch {
      MigrationChange::Computation(
        id~,
        change_type~,
        detected~,
        recommendation~,
        ..
      ) =>
        if recommendation != ComputationRecommendation::Ignore {
          if detected.state_graph_changed {
            seed_state_remap.set(id, true)
          }
          match change_type {
            ComputationChangeType::StateOnly => seed_state_only.set(id, true)
            ComputationChangeType::Added
            | ComputationChangeType::Changed
            | ComputationChangeType::PossiblyChanged =>
              seed_output.set(id, true)
            _ => ()
          }
        }
      _ => ()
    }
  }
  build_affected_rebuild_plan_from_seeds(
    previous_manifest,
    next_manifest,
    seed_output,
    seed_state_only,
    seed_state_remap_ids=seed_state_remap,
    other_links~,
  )
}

///|
fn record_existed_in_manifest(
  manifest : MigrationManifest,
  record_name : String,
) -> Bool {
  for e in manifest.entities {
    if e.name == record_name {
      return true
    }
  }
  for r in manifest.relations {
    if r.name == record_name {
      return true
    }
  }
  false
}

///|
/// Generates a complete two-phase `MigrationDiff` comparing the database's stored
/// `_MigrationManifest_` and live catalog against `controller.schema`.
/// Never mutates the database (`dry_run` preview; any cascade deletion scope simulation
/// executes inside a rolled-back `SERIALIZABLE` transaction).
pub async fn MigrationEngine::generate_migration_diff(
  self : MigrationEngine,
  controller : @runtime.Controller,
  options~ : GenerateMigrationDiffOptions = GenerateMigrationDiffOptions::default(),
  handlers~ : MigrationHandlers = MigrationHandlers::empty(),
) -> MigrationDiff raise MigrationError {
  self.run_generate_diff(controller, options, handlers) catch {
    err => raise whole_migration_error(err)
  }
}

///|
async fn MigrationEngine::run_generate_diff(
  self : MigrationEngine,
  controller : @runtime.Controller,
  options : GenerateMigrationDiffOptions,
  handlers : MigrationHandlers,
) -> MigrationDiff raise MigrationError {
  let driver = controller.driver(@kernel.Cap::mint())
  refuse_database_of_others(driver, new=false, phase="pre-run")
  let previous_manifest = match load_migration_manifest(driver) {
    Some(m) => m
    None => refuse_without_manifest(driver, "Cannot generate migration diff")
  }
  let next_manifest = self.build_manifest(controller.schema)
  let catalog = introspect_database_catalog(driver)
  require_new_tables_are_not_taken(
    driver,
    controller.storage(@kernel.Cap::mint()),
    previous_manifest,
    next_manifest,
    catalog,
    ignore_unsupported_index_methods=self.ignore_unsupported_index_methods,
  )
  let schema_plan = plan_migration_schema(
    previous_manifest,
    next_manifest,
    controller.storage(@kernel.Cap::mint()),
    catalog,
  )
  // Which computations will write is not decided yet, nor which rows go. What is not
  // asked for here is before the migration begins.
  let written = written_by_rows_of(
    controller.storage(@kernel.Cap::mint()),
    next_manifest.computations.filter(c => c.writes_whole_rows()),
    cascades=true,
  )
  require_relation_indexes_can_be_made(
    driver,
    controller.storage(@kernel.Cap::mint()),
    catalog,
    schema_plan.relation_index_changes,
    table => written.has_links(table),
  )
  let broken = rows_there_against_rules(
    driver,
    controller.storage(@kernel.Cap::mint()),
    catalog,
    schema_plan,
    Map([]),
    columns_written_by(
      controller.storage(@kernel.Cap::mint()),
      next_manifest.computations,
      schema_plan.fact_property_backfills,
      cascades=true,
    ),
  )
  if !broken.is_empty() {
    raise rows_against_schema(broken, computed=false)
  }
  let previous_manifest = previous_manifest.with_live_managed_indexes(
    controller.storage(@kernel.Cap::mint()),
    catalog,
    ignore_unsupported_index_methods=self.ignore_unsupported_index_methods,
  )
  let base_diff = build_migration_diff_pure(
    previous_manifest,
    next_manifest,
    schema_plan,
    options.seed_mode,
  )
  enrich_diff_with_live_db(
    controller,
    previous_manifest,
    next_manifest,
    schema_plan,
    base_diff,
    options,
    handlers~,
  )
}

///|
/// The manifest with the secondary indexes that the database has. An index made by a version that
/// read its condition as another one, or by hand, is not what the manifest says: it is taken here
/// as the database defines it, or left out where there is none, so that what is compared with
/// the manifest finds it changed, or added.
fn MigrationManifest::with_live_managed_indexes(
  self : MigrationManifest,
  storage : @storage.ERStorage,
  catalog : DatabaseCatalog,
  ignore_unsupported_index_methods~ : Bool,
) -> MigrationManifest raise MigrationError {
  let table_map = storage.table_map(@kernel.Cap::mint())
  let ignore = ignore_unsupported_index_methods ||
    storage.ignore_unsupported_index_methods
  let declared : Map[(String, String), @storage.ManagedIndexSpec] = Map([])
  for spec in table_map.managed_indexes() {
    if !@storage.should_skip_managed_index(storage.dialect, spec, ignore) {
      declared[(spec.table_name, spec.physical_name)] = spec
    }
  }
  let managed_indexes : Array[ManagedIndexManifest] = []
  for index in self.storage.managed_indexes {
    guard declared.get((index.table_name, index.physical_name)) is Some(spec) &&
      catalog.tables.get(index.table_name) is Some(table) else {
      managed_indexes.push(index)
      continue
    }
    guard table.indexes.get(index.physical_name) is Some(actual) else {
      continue
    }
    if catalog_secondary_index_matches_spec(
        storage.schema_dialect,
        spec,
        resolve_column_map_for_managed_index(table_map, spec),
        actual,
      ) {
      managed_indexes.push(index)
    } else {
      managed_indexes.push({
        ..index,
        unique: actual.is_unique,
        where_clause_json: Some(Json::string(actual.definition)),
      })
    }
  }
  { ..self, storage: { ..self.storage, managed_indexes, }, }
}

///|
async fn enrich_diff_with_live_db(
  controller : @runtime.Controller,
  previous_manifest : MigrationManifest,
  next_manifest : MigrationManifest,
  schema_plan : MigrationSchemaPlan,
  base_diff : MigrationDiff,
  options : GenerateMigrationDiffOptions,
  handlers~ : MigrationHandlers = MigrationHandlers::empty(),
  resumed~ : MigrationDiff? = None,
) -> MigrationDiff raise MigrationError {
  let driver = controller.driver(@kernel.Cap::mint())
  let changes = base_diff.changes.copy()
  let required_decisions = base_diff.required_decisions.copy()
  let mut blocking_changes = base_diff.safety.blocking_changes.copy()
  let destructive_scopes = base_diff.safety.destructive_scopes.copy()
  let provisional_decisions : Array[MigrationDecision] = []
  let approved_empty_tables : Map[String, Bool] = Map([])

  // 1. Convert 0-row exclusive removed fact records from blocking to empty-fact-record-removal review
  let approved_empty_candidates : Map[String, Bool] = Map([])
  for b in blocking_changes {
    if !is_removed_fact_record_blocking(b) {
      continue
    }
    let rec_name = b.logical_path
    match
      can_review_empty_fact_record_removal(
        previous_manifest, next_manifest, rec_name,
      ) {
      Some(tbl_name) => {
        let count = query_table_row_count(driver, tbl_name)
        if count == 0 {
          approved_empty_candidates.set(rec_name, true)
          approved_empty_tables.set(tbl_name, true)
          let reason = "empty fact record was removed from the new schema and requires explicit approval before cleanup"
          changes.push(
            MigrationChange::EmptyFactRecordRemoval(
              id="empty-fact-record-removal:" + rec_name,
              record_name=rec_name,
              table_name=tbl_name,
              expected_count=0,
              reason~,
            ),
          )
          required_decisions.push(
            MigrationDecisionRequirement::EmptyFactRecordRemoval(
              record_name=rec_name,
              table_name=tbl_name,
              expected_count=0,
              reason~,
            ),
          )
          provisional_decisions.push(
            MigrationDecision::EmptyFactRecordRemoval(
              record_name=rec_name,
              table_name=tbl_name,
              expected_count=0,
              reason~,
            ),
          )
        }
      }
      None => ()
    }
  }
  if approved_empty_candidates.length() > 0 {
    blocking_changes = blocking_changes.filter(fn(b) {
      !(is_removed_fact_record_blocking(b) &&
      approved_empty_candidates.contains(b.logical_path))
    })
    // Also remove the blocked Storage change entry for converted empty fact records
    let filtered_changes : Array[MigrationChange] = []
    for ch in changes {
      match ch {
        MigrationChange::Storage(id~, change_type=ChangeType::Blocked, ..) if approved_empty_candidates.contains(
            id,
          ) => ()
        _ => filtered_changes.push(ch)
      }
    }
    changes.clear()
    for ch in filtered_changes {
      changes.push(ch)
    }
  }

  // 1b. Links under names the next version does not have
  let live = introspect_database_catalog(driver)
  let links_left = find_links_left(
    driver.dialect(),
    (sql, params) => driver.query(sql, params),
    live,
    previous_manifest,
    next_manifest,
    controller.storage(@kernel.Cap::mint()),
  )
  let misread = misread_links(
    driver.dialect(),
    (sql, params) => driver.query(sql, params),
    live,
    previous_manifest,
    next_manifest,
  )
  for one in misread {
    // What else is told of it is about the same.
    let (relation, store, blocking) = one
    let own = { relation: relation.name, store, entries: 1L, }
    blocking_changes = blocking_changes.filter(b => {
      !is_about_links(b, own) &&
      b.logical_path != relation.name &&
      !b.logical_path.has_prefix(relation.name + ".")
    })
    blocking_changes.push(blocking)
  }
  for left in links_left {
    // Refused above, whatever is decided on them.
    if misread.iter().any(one => one.0.name == left.relation) {
      continue
    }
    if left.entries > 0L {
      required_decisions.push(
        left.requirement(previous_manifest, next_manifest),
      )
    }
    let mine = blocking_changes.filter(b => is_about_links(b, left))
    blocking_changes = blocking_changes.filter(b => !is_about_links(b, left))
    changes.retain(change => {
      !(change is Storage(id~, change_type=Blocked, ..) &&
      mine.iter().any(b => b.logical_path == id))
    })
  }
  // Rows of an input of a merged entity have no other name to go to
  for
    rows in unclaimed_inputs(
      driver.dialect(),
      (sql, params) => driver.query(sql, params),
      controller.storage(@kernel.Cap::mint()),
    ) {
    if rows.place is Input(table~, input~, links=false) &&
      !blocking_changes.iter().any(b => b.logical_path == input) {
      blocking_changes.push({
        kind: UnsupportedDestructiveSchemaChange,
        logical_path: input,
        computation_id: None,
        old_physical_path: Some(table),
        new_physical_path: None,
        reason: "the next version would not read \{rows.text()}. Declare it as an input under this name, or delete them with the version that has them",
      })
    }
  }

  // 2. ScopedSequence no-seed review when host has 0 rows and initialize_from is absent
  for req in base_diff.required_decisions {
    match req {
      MigrationDecisionRequirement::Computation(
        id~,
        recommended_decision=ComputationDecisionKind::Unrebuildable,
        ..
      ) =>
        match lookup_sequence_manifest(next_manifest, id) {
          Some(seq) if seq.initialize_from_json is None => {
            let host_count = match
              find_storage_record(previous_manifest, seq.host_record) {
              Some(srec) =>
                match srec.table_name {
                  Some(tbl) => query_table_row_count(driver, tbl)
                  None => 0
                }
              None => 0
            }
            if host_count == 0 {
              required_decisions.push(
                MigrationDecisionRequirement::ScopedSequenceNoSeed(
                  id=seq.id,
                  data_context=seq.data_context,
                  sequence_name=seq.sequence_name,
                  host_record=seq.host_record,
                  target_property=seq.target_property,
                  scope_signature=seq.scope_signature,
                  expected_host_count=0,
                  reason="ScopedSequence '" +
                    seq.sequence_name +
                    "' has no initialize_from and host record '" +
                    seq.host_record +
                    "' is empty (0 rows); approve no-seed initialization",
                ),
              )
            }
          }
          _ => ()
        }
      _ => ()
    }
  }

  // 3. Fact-to-computation takeover review (property / entity / relation)
  let takeover_scope_keys : Map[String, Bool] = Map([])
  for c in next_manifest.computations {
    if !is_fact_to_computation_takeover(previous_manifest, next_manifest, c) {
      continue
    }
    let target_type = takeover_target_type_for_comp(c)
    let (existing_count, host_count, ids) = read_live_takeover_scope(
      driver, previous_manifest, c,
    )
    let destructive_scope_ref = if is_property_takeover_target(target_type) {
      None
    } else {
      Some(c.data_context + ":" + c.target_record)
    }
    let reason = c.data_context +
      " changes from fact authority to computation authority and existing output must be discarded before rebuild"
    changes.push(
      MigrationChange::ComputationTakeover(
        id="computation-takeover:" + c.data_context,
        data_context=c.data_context,
        computation_id=c.id,
        target_type~,
        expected_existing_count=existing_count,
        expected_host_count=host_count,
        reason~,
      ),
    )
    required_decisions.push(
      MigrationDecisionRequirement::ComputationTakeover(
        data_context=c.data_context,
        computation_id=c.id,
        target_type~,
        old_data_strategy="discard-and-rebuild",
        expected_existing_count=existing_count,
        expected_host_count=host_count,
        destructive_scope_ref~,
        reason~,
      ),
    )
    provisional_decisions.push(
      MigrationDecision::ComputationTakeover(
        data_context=c.data_context,
        computation_id=c.id,
        target_type~,
        old_data_strategy="discard-and-rebuild",
        expected_existing_count=existing_count,
        expected_host_count=host_count,
        destructive_scope_ref~,
        reason~,
      ),
    )
    if !is_property_takeover_target(target_type) {
      let scope_reason = "fact output records will be discarded during computation takeover"
      takeover_scope_keys.set(
        audit_scope_key(c.data_context, Some(c.target_record)),
        true,
      )
      destructive_scopes.push({
        data_context: c.data_context,
        record_name: Some(c.target_record),
        ids: ids.copy(),
        count: existing_count,
        reason: scope_reason,
      })
      required_decisions.push(
        MigrationDecisionRequirement::DestructiveScope(
          data_context=c.data_context,
          record_name=Some(c.target_record),
          ids~,
          reason=scope_reason,
        ),
      )
    }
  }

  // State under the ids of computations the previous version does not declare.
  // An interrupted run has begun to write state of its own there, or has cleared
  // what there was; the questions are the ones it was approved with.
  match resumed {
    Some(diff) =>
      for requirement in diff.required_decisions {
        if requirement is (UnclaimedComputationState(..) | UnfinishedWork(..)) {
          required_decisions.push(requirement)
        }
      }
    None =>
      required_decisions.append(
        find_unclaimed_state(driver, previous_manifest, next_manifest)..append(
          require_unfinished_work_decisions(
            driver, previous_manifest, next_manifest,
          ),
        ),
      )
  }

  // 4. Provisional rebuild plan -> handler requirements & cascade-aware destructive scope
  let rebuild_plan = build_provisional_rebuild_plan(
    previous_manifest,
    next_manifest,
    changes,
    other_links=required_decisions.filter_map(requirement => {
      match requirement {
        UnclaimedLinks(relation~, ..) => Some(relation)
        _ => None
      }
    }),
  )
  let comp_by_id : Map[String, ComputationManifest] = Map([])
  for c in next_manifest.computations {
    comp_by_id.set(c.id, c)
  }
  for item in rebuild_plan {
    if !item.rebuild_output {
      continue
    }
    match comp_by_id.get(item.computation_id) {
      None => ()
      Some(c) => {
        if c.computation_type == "ScopedSequence" {
          continue
        }
        if c.is_event_based {
          required_decisions.push(
            MigrationDecisionRequirement::EventRebuildHandler(
              data_context=c.data_context,
              reason="event-based computation needs an external migration rebuild handler",
            ),
          )
          if handlers.event_rebuild.contains(c.data_context) {
            provisional_decisions.push(
              MigrationDecision::EventRebuildHandler(
                data_context=c.data_context,
                handler_ref=c.data_context,
                reason="provisional simulation",
              ),
            )
          }
        }
        if c.is_async {
          required_decisions.push(
            MigrationDecisionRequirement::AsyncCompletionHandler(
              data_context=c.data_context,
              reason="async computation needs an external migration completion handler",
            ),
          )
          if handlers.async_completion.contains(c.data_context) {
            provisional_decisions.push(
              MigrationDecision::AsyncCompletionHandler(
                data_context=c.data_context,
                handler_ref=c.data_context,
                reason="provisional simulation",
              ),
            )
          }
        }
      }
    }
  }

  if options.include_destructive_scope {
    // Where the states of a graph go that are no more is not decided yet, nor whether what
    // follows the graph is kept or made again. For the rows that other computations delete it
    // need only be possible: such states go to none, and without a handler the values are kept.
    let kept : Map[String, Bool] = Map([])
    let mut mapped = ""
    for requirement in required_decisions {
      if requirement
        is StateGraphMapping(data_context~, removed_state_names~, ..) {
        provisional_decisions.push(
          StateGraphMapping(
            data_context~,
            mapping=Map::from_iter(
              removed_state_names.iter().map(name => (name, None)),
            ),
            reason="provisional simulation",
          ),
        )
        kept[data_context] = !handlers.event_rebuild.contains(data_context)
        mapped = ". These go when the states that '\{data_context}' has no more are mapped to none; by another mapping others may, which migrate then lists"
      }
    }
    let rebuild_plan = rebuild_plan.map(item => {
      match comp_by_id.get(item.computation_id) {
        Some(c) if kept.get(c.data_context) == Some(true) &&
          !c.decides_existence() => { ..item, rebuild_output: false, }
        _ => item
      }
    })
    let scope_res = get_cascade_aware_deletion_scope(
      controller,
      previous_manifest,
      next_manifest,
      schema_plan,
      rebuild_plan,
      provisional_decisions~,
      handlers~,
      dropped_tables=approved_empty_tables,
    )
    for entry in scope_res.entries {
      let key = audit_scope_key(entry.data_context, entry.record_name)
      if takeover_scope_keys.contains(key) {
        continue
      }
      let entry = { ..entry, reason: entry.reason + mapped, }
      destructive_scopes.push(entry)
      required_decisions.push(
        MigrationDecisionRequirement::DestructiveScope(
          data_context=entry.data_context,
          record_name=entry.record_name,
          ids=entry.ids.copy(),
          reason=entry.reason,
        ),
      )
    }
  }

  finalize_diff_structure(
    previous_manifest,
    next_manifest,
    changes,
    required_decisions,
    blocking_changes,
    destructive_scopes,
    schema_plan.constraint_changes,
    schema_plan.fact_property_backfills,
    column_promotions=schema_plan.column_promotions,
    relation_index_changes=schema_plan.relation_index_changes,
  )
}
