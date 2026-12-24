///|
/// Observable execution counter tracking how many times a computation executed
/// incrementally, via full recomputation, or skipped.
pub struct ExecutionTrace {
  priv mut incremental_hits : Int32
  priv mut full_recompute_hits : Int32
  priv mut skip_hits : Int32
}

///|
pub fn ExecutionTrace::new() -> ExecutionTrace {
  { incremental_hits: 0, full_recompute_hits: 0, skip_hits: 0, }
}

///|
pub fn ExecutionTrace::record_incremental(self : ExecutionTrace) -> Unit {
  self.incremental_hits = self.incremental_hits + 1
}

///|
pub fn ExecutionTrace::record_full_recompute(self : ExecutionTrace) -> Unit {
  self.full_recompute_hits = self.full_recompute_hits + 1
}

///|
pub fn ExecutionTrace::record_skip(self : ExecutionTrace) -> Unit {
  self.skip_hits = self.skip_hits + 1
}

///|
pub fn ExecutionTrace::incremental_count(self : ExecutionTrace) -> Int32 {
  self.incremental_hits
}

///|
pub fn ExecutionTrace::full_recompute_count(self : ExecutionTrace) -> Int32 {
  self.full_recompute_hits
}

///|
pub fn ExecutionTrace::skip_count(self : ExecutionTrace) -> Int32 {
  self.skip_hits
}

///|
pub fn ExecutionTrace::reset(self : ExecutionTrace) -> Unit {
  self.incremental_hits = 0
  self.full_recompute_hits = 0
  self.skip_hits = 0
}

///|
/// Per-controller collection of `ExecutionTrace` instances indexed by computation ID.
/// Holds no global state and forms a strictly acyclic ownership edge to `ExecutionTrace`.
pub struct ExecutionTraceBook {
  priv traces : Map[String, ExecutionTrace]
}

///|
pub fn ExecutionTraceBook::new() -> ExecutionTraceBook {
  { traces: Map([]), }
}

///|
/// Returns the existing `ExecutionTrace` for `computation_id`, or creates and stores a new one.
pub fn ExecutionTraceBook::get_or_create(
  self : ExecutionTraceBook,
  computation_id : String,
) -> ExecutionTrace {
  match self.traces.get(computation_id) {
    Some(t) => t
    None => {
      let t = ExecutionTrace::new()
      self.traces.set(computation_id, t)
      t
    }
  }
}

///|
/// Looks up the `ExecutionTrace` associated with `computation_id`.
pub fn ExecutionTraceBook::get(
  self : ExecutionTraceBook,
  computation_id : String,
) -> ExecutionTrace? {
  self.traces.get(computation_id)
}

///|
/// Returns all tracked computation IDs in this trace book.
pub fn ExecutionTraceBook::ids(self : ExecutionTraceBook) -> Array[String] {
  let out : Array[String] = []
  self.traces.each(fn(k, _v) { out.push(k) })
  out
}

///|
/// Resets all counters across every tracked computation in this trace book.
pub fn ExecutionTraceBook::reset_all(self : ExecutionTraceBook) -> Unit {
  self.traces.each(fn(_k, t) { t.reset() })
}

///|
/// Optional predicate callback for `CountSpec.callback_name`.
pub type CountPredicateFn = (@storage.Record) -> Bool

///|
/// Optional boolean predicate callback for `EverySpec.callback_name` and `AnySpec.callback_name`.
pub type BoolPredicateFn = (@storage.Record) -> Bool

///|
/// Optional numeric extractor callback for `SummationSpec.callback_name` and `AverageSpec.callback_name`.
pub type ValueExtractorFn = (@storage.Record) -> Double

///|
/// Optional `(weight, value)` extractor callback for `WeightedSummationSpec.callback_name`.
pub type WeightedValueFn = (@storage.Record) -> (Double, Double)

///|
/// The copy of the triggering event an application callback receives. It shares
/// no mutable part with `event`, which the operator goes on reading after the
/// callback returns.
fn event_for_callback(
  event : @storage.RecordMutationEvent,
) -> @storage.RecordMutationEvent {
  @storage.RecordMutationEvent::new(
    kind=event.kind,
    record_name=event.record_name,
    record_id=event.record_id,
    record=event.record.map(fn(r) { r.clone() }),
    old_record=event.old_record.map(fn(r) { r.clone() }),
    changed_keys=event.changed_keys.copy(),
  )
}

///|
/// Optional state value computation callback for `StateNodeSpec.compute_value_name`.
pub type StateValueFn = (@driver.SqlValue?, @storage.RecordMutationEvent?) -> @driver.SqlValue raise @runtime.RuntimeError

///|
/// Optional dynamic target resolver callback for `StateTransferSpec.compute_target_name`.
pub type StateTargetFn = async (
  @runtime.ComputationContext,
  @storage.RecordMutationEvent,
) -> Array[String] raise @runtime.RuntimeError

///|
/// Optional mutation-producing callback for `Entity`- or `Relation`-scoped
/// `StateMachine` nodes (`StateNodeSpec.compute_value_name`).
/// Receives `(ctx, prev_state, next_state, triggering_event)`. What it writes
/// through `ctx` is propagated from the events the storage layer reports, so it
/// has nothing to return.
pub type StateMutationFn = async (
  @runtime.ComputationContext,
  String?,
  String,
  @storage.RecordMutationEvent?,
) -> Unit raise @runtime.RuntimeError

///|
/// Optional multi-column patch callback for `RecordStateTransferSpec.compute_patch_name`.
/// Receives `(ctx, host_record, triggering_event)` and returns additional owned property
/// updates merged into the atomic CAS patch for this transition.
pub type RecordStatePatchFn = async (
  @runtime.ComputationContext,
  @storage.Record,
  @storage.RecordMutationEvent,
) -> Map[String, @driver.SqlValue] raise @runtime.RuntimeError

///|
/// Output item emitted by a `Transform` callback targeting an `Entity` or `Relation`.
#derive(Eq, Debug)
pub(all) enum TransformRowOutput {
  EntityRow(Map[String, @driver.SqlValue])
  RelationLink(
    source_id~ : String,
    target_id~ : String,
    properties~ : Map[String, @driver.SqlValue],
  )
}

///|
pub fn TransformRowOutput::entity(
  fields : Map[String, @driver.SqlValue],
) -> TransformRowOutput {
  TransformRowOutput::EntityRow(fields)
}

///|
pub fn TransformRowOutput::relation(
  source_id~ : String,
  target_id~ : String,
  properties~ : Map[String, @driver.SqlValue] = Map([]),
) -> TransformRowOutput {
  TransformRowOutput::RelationLink(source_id~, target_id~, properties~)
}

///|
/// Resolved value for a single declarative `@core.DataDepSpec` entry.
#derive(Eq, Debug)
pub(all) enum ResolvedDataDep {
  Records(Array[@storage.Record])
  Value(@driver.SqlValue?)
  PropertyValues(
    records~ : Array[@storage.Record],
    values~ : Array[@driver.SqlValue?],
  )
}

///|
/// Structured collection of resolved `data_deps` (and optional host record for
/// `Property`-scoped computations) passed to `RealTime`, `RealDictionary`, and `Custom`.
#derive(Eq, Debug)
pub struct ResolvedDataDeps {
  priv entries : Map[String, ResolvedDataDep]
  priv host : @storage.Record?
}

///|
pub fn ResolvedDataDeps::empty(
  host~ : @storage.Record? = None,
) -> ResolvedDataDeps {
  { entries: Map([]), host, }
}

///|
pub fn ResolvedDataDeps::new(
  entries : Map[String, ResolvedDataDep],
  host~ : @storage.Record? = None,
) -> ResolvedDataDeps {
  { entries, host, }
}

///|
pub fn ResolvedDataDeps::get(
  self : ResolvedDataDeps,
  alias_name : String,
) -> ResolvedDataDep? {
  self.entries.get(alias_name)
}

///|
pub fn ResolvedDataDeps::get_records(
  self : ResolvedDataDeps,
  alias_name : String,
) -> Array[@storage.Record] {
  match self.entries.get(alias_name) {
    Some(ResolvedDataDep::Records(rows)) => rows
    Some(ResolvedDataDep::PropertyValues(records~, ..)) => records
    _ => []
  }
}

///|
pub fn ResolvedDataDeps::get_value(
  self : ResolvedDataDeps,
  alias_name : String,
) -> @driver.SqlValue? {
  match self.entries.get(alias_name) {
    Some(ResolvedDataDep::Value(v)) => v
    Some(ResolvedDataDep::PropertyValues(values~, ..)) =>
      if values.length() > 0 {
        values[0]
      } else {
        None
      }
    _ => None
  }
}

///|
pub fn ResolvedDataDeps::get_property_values(
  self : ResolvedDataDeps,
  alias_name : String,
) -> Array[@driver.SqlValue?] {
  match self.entries.get(alias_name) {
    Some(ResolvedDataDep::PropertyValues(values~, ..)) => values
    Some(ResolvedDataDep::Value(v)) => [v]
    _ => []
  }
}

///|
pub fn ResolvedDataDeps::host_record(
  self : ResolvedDataDeps,
) -> @storage.Record? {
  self.host
}

///|
pub fn ResolvedDataDeps::keys(self : ResolvedDataDeps) -> Array[String] {
  let out : Array[String] = []
  self.entries.each(fn(k, _v) { out.push(k) })
  out
}

///|
/// Callback for `KeyedProjection` targeting an `Entity` or `Relation`.
/// Receives `(ctx, source_alias, source_record, resolved_data_deps)` and returns
/// zero or more `TransformRowOutput` rows containing all declared natural `key_properties`.
pub type KeyedProjectionFn = async (
  @runtime.ComputationContext,
  String,
  @storage.Record,
  ResolvedDataDeps,
) -> Array[TransformRowOutput] raise @runtime.RuntimeError

///|
/// Callback for `DataTrack` `Transform` targeting an `Entity` or `Relation`.
pub type TransformDataFn = async (@runtime.ComputationContext, @storage.Record) -> Array[
  TransformRowOutput,
] raise @runtime.RuntimeError

///|
/// Callback for `DataTrack` `Transform` targeting a `Property` or `Global`.
pub type TransformPropertyFn = async (
  @runtime.ComputationContext,
  @storage.Record?,
) -> @driver.SqlValue? raise @runtime.RuntimeError

///|
/// Callback for `EventTrack` `Transform` targeting an `Entity` or `Relation`.
pub type TransformEventFn = async (
  @runtime.ComputationContext,
  @storage.RecordMutationEvent,
) -> Array[TransformRowOutput] raise @runtime.RuntimeError

///|
/// Callback for `EventTrack` `Transform` targeting a `Property` or `Global`.
pub type TransformEventPropertyFn = async (
  @runtime.ComputationContext,
  @storage.RecordMutationEvent,
  String?,
  @driver.SqlValue?,
) -> @driver.SqlValue? raise @runtime.RuntimeError

///|
/// Optional target host resolver for `EventTrack` `Transform` mounted on a `Property`.
pub type TransformEventTargetFn = async (
  @runtime.ComputationContext,
  @storage.RecordMutationEvent,
) -> Array[String] raise @runtime.RuntimeError

///|
/// Value callback for `RealTimeSpec.callback_name` evaluated at injected `now_ms`.
pub type RealTimeValueFn = async (
  @runtime.ComputationContext,
  Int64,
  ResolvedDataDeps,
) -> @driver.SqlValue raise @runtime.RuntimeError

///|
/// Next-recompute timestamp callback for `RealTimeSpec.next_recompute_name`.
/// Returns `Some(next_epoch_ms)` to schedule the next boundary, or `None` to stop
/// further clock-tick recomputations until a `data_deps` mutation refreshes it.
pub type RealTimeNextFn = async (
  @runtime.ComputationContext,
  Int64,
  ResolvedDataDeps,
) -> Int64? raise @runtime.RuntimeError

///|
/// Full computation callback for `DictionaryComputationSpec.callback_name`.
pub type DictionaryComputeFn = async (
  @runtime.ComputationContext,
  ResolvedDataDeps,
) -> @driver.SqlValue raise @runtime.RuntimeError

///|
/// Optional incremental computation callback for `RealDictionaryHandle`.
pub type DictionaryIncrementalFn = async (
  @runtime.ComputationContext,
  @storage.RecordMutationEvent,
  @driver.SqlValue?,
  ResolvedDataDeps,
) -> @runtime.ComputationOutput raise @runtime.RuntimeError

///|
/// Optional incremental planner callback for `RealDictionaryHandle`.
pub type DictionaryPlanFn = (@storage.RecordMutationEvent) -> @runtime.IncrementalPlan

///|
/// Optional `plan_incremental` callback for `CustomComputationSpec`.
pub type CustomPlanFn = (@storage.RecordMutationEvent) -> @runtime.IncrementalPlan

///|
/// Full computation callback for `CustomComputationSpec`.
pub type CustomFullFn = async (
  @runtime.ComputationContext,
  String?,
  ResolvedDataDeps,
) -> @runtime.ComputationOutput raise @runtime.RuntimeError

///|
/// Incremental computation callback for `CustomComputationSpec`.
pub type CustomIncrementalFn = async (
  @runtime.ComputationContext,
  @storage.RecordMutationEvent,
  String?,
  @driver.SqlValue?,
  ResolvedDataDeps,
) -> @runtime.ComputationOutput raise @runtime.RuntimeError

///|
/// Event handler callback for event-based `CustomComputationSpec`.
pub type CustomEventFn = async (
  @runtime.ComputationContext,
  @storage.RecordMutationEvent,
  String?,
  @driver.SqlValue?,
) -> @runtime.ComputationOutput raise @runtime.RuntimeError

///|
/// Optional host target resolver callback for `Property`-scoped `CustomComputationSpec`.
pub type CustomTargetFn = async (
  @runtime.ComputationContext,
  @storage.RecordMutationEvent,
) -> Array[String] raise @runtime.RuntimeError

///|
/// Handler bundle registered for a named `@core.ComputationSpec::Custom` computation.
pub struct CustomComputationHandlers {
  plan_incremental : CustomPlanFn?
  compute_full : CustomFullFn?
  compute_incremental : CustomIncrementalFn?
  apply_event : CustomEventFn?
  resolve_target_ids : CustomTargetFn?
}

///|
pub fn CustomComputationHandlers::new(
  plan_incremental~ : CustomPlanFn? = None,
  compute_full~ : CustomFullFn? = None,
  compute_incremental~ : CustomIncrementalFn? = None,
  apply_event~ : CustomEventFn? = None,
  resolve_target_ids~ : CustomTargetFn? = None,
) -> CustomComputationHandlers {
  {
    plan_incremental,
    compute_full,
    compute_incremental,
    apply_event,
    resolve_target_ids,
  }
}

///|
/// Per-controller callback registry for optional named computation hooks.
pub struct ComputationCallbacks {
  priv count_predicates : Map[String, CountPredicateFn]
  priv every_predicates : Map[String, BoolPredicateFn]
  priv any_predicates : Map[String, BoolPredicateFn]
  priv summation_callbacks : Map[String, ValueExtractorFn]
  priv weighted_summation_callbacks : Map[String, WeightedValueFn]
  priv average_callbacks : Map[String, ValueExtractorFn]
  priv state_values : Map[String, StateValueFn]
  priv state_targets : Map[String, StateTargetFn]
  priv state_mutations : Map[String, StateMutationFn]
  priv record_state_patches : Map[String, RecordStatePatchFn]
  priv transform_data : Map[String, TransformDataFn]
  priv transform_property : Map[String, TransformPropertyFn]
  priv transform_event : Map[String, TransformEventFn]
  priv transform_event_property : Map[String, TransformEventPropertyFn]
  priv transform_event_targets : Map[String, TransformEventTargetFn]
  priv keyed_projections : Map[String, KeyedProjectionFn]
  priv realtime_values : Map[String, RealTimeValueFn]
  priv realtime_nexts : Map[String, RealTimeNextFn]
  priv dictionary_computes : Map[String, DictionaryComputeFn]
  priv dictionary_incrementals : Map[String, DictionaryIncrementalFn]
  priv dictionary_plans : Map[String, DictionaryPlanFn]
  priv custom_handlers : Map[String, CustomComputationHandlers]
}

///|
pub fn ComputationCallbacks::new() -> ComputationCallbacks {
  {
    count_predicates: Map([]),
    every_predicates: Map([]),
    any_predicates: Map([]),
    summation_callbacks: Map([]),
    weighted_summation_callbacks: Map([]),
    average_callbacks: Map([]),
    state_values: Map([]),
    state_targets: Map([]),
    state_mutations: Map([]),
    record_state_patches: Map([]),
    transform_data: Map([]),
    transform_property: Map([]),
    transform_event: Map([]),
    transform_event_property: Map([]),
    transform_event_targets: Map([]),
    keyed_projections: Map([]),
    realtime_values: Map([]),
    realtime_nexts: Map([]),
    dictionary_computes: Map([]),
    dictionary_incrementals: Map([]),
    dictionary_plans: Map([]),
    custom_handlers: Map([]),
  }
}

///|
pub fn ComputationCallbacks::register_count_predicate(
  self : ComputationCallbacks,
  name : String,
  predicate : CountPredicateFn,
) -> Unit {
  self.count_predicates.set(name, predicate)
}

///|
pub fn ComputationCallbacks::register_every_predicate(
  self : ComputationCallbacks,
  name : String,
  predicate : BoolPredicateFn,
) -> Unit {
  self.every_predicates.set(name, predicate)
}

///|
pub fn ComputationCallbacks::register_any_predicate(
  self : ComputationCallbacks,
  name : String,
  predicate : BoolPredicateFn,
) -> Unit {
  self.any_predicates.set(name, predicate)
}

///|
pub fn ComputationCallbacks::register_summation_callback(
  self : ComputationCallbacks,
  name : String,
  extractor : ValueExtractorFn,
) -> Unit {
  self.summation_callbacks.set(name, extractor)
}

///|
pub fn ComputationCallbacks::register_weighted_summation_callback(
  self : ComputationCallbacks,
  name : String,
  extractor : WeightedValueFn,
) -> Unit {
  self.weighted_summation_callbacks.set(name, extractor)
}

///|
pub fn ComputationCallbacks::register_average_callback(
  self : ComputationCallbacks,
  name : String,
  extractor : ValueExtractorFn,
) -> Unit {
  self.average_callbacks.set(name, extractor)
}

///|
pub fn ComputationCallbacks::register_state_value(
  self : ComputationCallbacks,
  name : String,
  compute_fn : StateValueFn,
) -> Unit {
  self.state_values.set(name, compute_fn)
}

///|
pub fn ComputationCallbacks::register_state_target(
  self : ComputationCallbacks,
  name : String,
  target_fn : StateTargetFn,
) -> Unit {
  self.state_targets.set(name, target_fn)
}

///|
pub fn ComputationCallbacks::register_state_mutation(
  self : ComputationCallbacks,
  name : String,
  mutation_fn : StateMutationFn,
) -> Unit {
  self.state_mutations.set(name, mutation_fn)
}

///|
pub fn ComputationCallbacks::register_record_state_patch(
  self : ComputationCallbacks,
  name : String,
  patch_fn : RecordStatePatchFn,
) -> Unit {
  self.record_state_patches.set(name, patch_fn)
}

///|
pub fn ComputationCallbacks::register_transform_data(
  self : ComputationCallbacks,
  name : String,
  handler : TransformDataFn,
) -> Unit {
  self.transform_data.set(name, handler)
}

///|
pub fn ComputationCallbacks::register_transform_property(
  self : ComputationCallbacks,
  name : String,
  handler : TransformPropertyFn,
) -> Unit {
  self.transform_property.set(name, handler)
}

///|
pub fn ComputationCallbacks::register_transform_event(
  self : ComputationCallbacks,
  name : String,
  handler : TransformEventFn,
) -> Unit {
  self.transform_event.set(name, handler)
}

///|
pub fn ComputationCallbacks::register_transform_event_property(
  self : ComputationCallbacks,
  name : String,
  handler : TransformEventPropertyFn,
) -> Unit {
  self.transform_event_property.set(name, handler)
}

///|
pub fn ComputationCallbacks::register_transform_event_target(
  self : ComputationCallbacks,
  name : String,
  target_fn : TransformEventTargetFn,
) -> Unit {
  self.transform_event_targets.set(name, target_fn)
}

///|
pub fn ComputationCallbacks::register_keyed_projection(
  self : ComputationCallbacks,
  name : String,
  handler : KeyedProjectionFn,
) -> Unit {
  self.keyed_projections.set(name, handler)
}

///|
pub fn ComputationCallbacks::register_realtime_value(
  self : ComputationCallbacks,
  name : String,
  value_fn : RealTimeValueFn,
) -> Unit {
  self.realtime_values.set(name, value_fn)
}

///|
pub fn ComputationCallbacks::register_realtime_next(
  self : ComputationCallbacks,
  name : String,
  next_fn : RealTimeNextFn,
) -> Unit {
  self.realtime_nexts.set(name, next_fn)
}

///|
pub fn ComputationCallbacks::register_dictionary_compute(
  self : ComputationCallbacks,
  name : String,
  compute_fn : DictionaryComputeFn,
) -> Unit {
  self.dictionary_computes.set(name, compute_fn)
}

///|
pub fn ComputationCallbacks::register_dictionary_incremental(
  self : ComputationCallbacks,
  name : String,
  inc_fn : DictionaryIncrementalFn,
  plan_fn~ : DictionaryPlanFn? = None,
) -> Unit {
  self.dictionary_incrementals.set(name, inc_fn)
  match plan_fn {
    Some(pf) => self.dictionary_plans.set(name, pf)
    None => ()
  }
}

///|
pub fn ComputationCallbacks::register_custom_handlers(
  self : ComputationCallbacks,
  name : String,
  handlers : CustomComputationHandlers,
) -> Unit {
  self.custom_handlers.set(name, handlers)
}

///|
fn ComputationCallbacks::get_count_predicate(
  self : ComputationCallbacks,
  name : String,
) -> CountPredicateFn? {
  self.count_predicates.get(name)
}

///|
fn ComputationCallbacks::get_every_predicate(
  self : ComputationCallbacks,
  name : String,
) -> BoolPredicateFn? {
  self.every_predicates.get(name)
}

///|
fn ComputationCallbacks::get_any_predicate(
  self : ComputationCallbacks,
  name : String,
) -> BoolPredicateFn? {
  self.any_predicates.get(name)
}

///|
fn ComputationCallbacks::get_summation_callback(
  self : ComputationCallbacks,
  name : String,
) -> ValueExtractorFn? {
  self.summation_callbacks.get(name)
}

///|
fn ComputationCallbacks::get_weighted_summation_callback(
  self : ComputationCallbacks,
  name : String,
) -> WeightedValueFn? {
  self.weighted_summation_callbacks.get(name)
}

///|
fn ComputationCallbacks::get_average_callback(
  self : ComputationCallbacks,
  name : String,
) -> ValueExtractorFn? {
  self.average_callbacks.get(name)
}

///|
fn ComputationCallbacks::get_state_value(
  self : ComputationCallbacks,
  name : String,
) -> StateValueFn? {
  self.state_values.get(name)
}

///|
/// Calls the callback registered as `name` with `ctx` lent to it. Each `get_` below whose
/// callback is given a context returns one that is called this way.
async fn[T] lend_to(
  ctx : @runtime.ComputationContext,
  name : String,
  callback : async (@runtime.ComputationContext) -> T raise @runtime.RuntimeError,
) -> T raise @runtime.RuntimeError {
  ctx.lend(@kernel.Cap::mint(), "callback", name, callback)
}

///|
fn ComputationCallbacks::get_state_target(
  self : ComputationCallbacks,
  name : String,
) -> StateTargetFn? {
  self.state_targets
  .get(name)
  .map(f => (ctx, event) => lend_to(ctx, name, lent => f(lent, event)))
}

///|
fn ComputationCallbacks::get_state_mutation(
  self : ComputationCallbacks,
  name : String,
) -> StateMutationFn? {
  self.state_mutations
  .get(name)
  .map(f => {
    (ctx, from, to, event) => {
      lend_to(ctx, name, lent => f(lent, from, to, event))
    }
  })
}

///|
fn ComputationCallbacks::get_record_state_patch(
  self : ComputationCallbacks,
  name : String,
) -> RecordStatePatchFn? {
  self.record_state_patches
  .get(name)
  .map(f => {
    (ctx, host, event) => lend_to(ctx, name, lent => f(lent, host, event))
  })
}

///|
fn ComputationCallbacks::get_transform_data(
  self : ComputationCallbacks,
  name : String,
) -> TransformDataFn? {
  self.transform_data
  .get(name)
  .map(f => (ctx, row) => lend_to(ctx, name, lent => f(lent, row)))
}

///|
fn ComputationCallbacks::get_transform_property(
  self : ComputationCallbacks,
  name : String,
) -> TransformPropertyFn? {
  self.transform_property
  .get(name)
  .map(f => (ctx, row) => lend_to(ctx, name, lent => f(lent, row)))
}

///|
fn ComputationCallbacks::get_transform_event(
  self : ComputationCallbacks,
  name : String,
) -> TransformEventFn? {
  self.transform_event
  .get(name)
  .map(f => (ctx, event) => lend_to(ctx, name, lent => f(lent, event)))
}

///|
fn ComputationCallbacks::get_transform_event_property(
  self : ComputationCallbacks,
  name : String,
) -> TransformEventPropertyFn? {
  self.transform_event_property
  .get(name)
  .map(f => {
    (ctx, event, host_id, current) => {
      lend_to(ctx, name, lent => f(lent, event, host_id, current))
    }
  })
}

///|
fn ComputationCallbacks::get_transform_event_target(
  self : ComputationCallbacks,
  name : String,
) -> TransformEventTargetFn? {
  self.transform_event_targets
  .get(name)
  .map(f => (ctx, event) => lend_to(ctx, name, lent => f(lent, event)))
}

///|
fn ComputationCallbacks::get_keyed_projection(
  self : ComputationCallbacks,
  name : String,
) -> KeyedProjectionFn? {
  self.keyed_projections
  .get(name)
  .map(f => {
    (ctx, source_alias, row, deps) => {
      lend_to(ctx, name, lent => f(lent, source_alias, row, deps))
    }
  })
}

///|
fn ComputationCallbacks::get_realtime_value(
  self : ComputationCallbacks,
  name : String,
) -> RealTimeValueFn? {
  self.realtime_values
  .get(name)
  .map(f => {
    (ctx, now_ms, deps) => lend_to(ctx, name, lent => f(lent, now_ms, deps))
  })
}

///|
fn ComputationCallbacks::get_realtime_next(
  self : ComputationCallbacks,
  name : String,
) -> RealTimeNextFn? {
  self.realtime_nexts
  .get(name)
  .map(f => {
    (ctx, now_ms, deps) => lend_to(ctx, name, lent => f(lent, now_ms, deps))
  })
}

///|
fn ComputationCallbacks::get_dictionary_compute(
  self : ComputationCallbacks,
  name : String,
) -> DictionaryComputeFn? {
  self.dictionary_computes
  .get(name)
  .map(f => (ctx, deps) => lend_to(ctx, name, lent => f(lent, deps)))
}

///|
fn ComputationCallbacks::get_dictionary_incremental(
  self : ComputationCallbacks,
  name : String,
) -> DictionaryIncrementalFn? {
  self.dictionary_incrementals
  .get(name)
  .map(f => {
    (ctx, event, last, deps) => {
      lend_to(ctx, name, lent => f(lent, event, last, deps))
    }
  })
}

///|
fn ComputationCallbacks::get_dictionary_plan(
  self : ComputationCallbacks,
  name : String,
) -> DictionaryPlanFn? {
  self.dictionary_plans.get(name)
}

///|
fn ComputationCallbacks::get_custom_handlers(
  self : ComputationCallbacks,
  name : String,
) -> CustomComputationHandlers? {
  guard self.custom_handlers.get(name) is Some(given) else { return None }
  Some({
    ..given,
    compute_full: given.compute_full.map(f => {
      (ctx, host_id, deps) => lend_to(ctx, name, lent => f(lent, host_id, deps))
    }),
    compute_incremental: given.compute_incremental.map(f => {
      (ctx, event, host_id, last, deps) => {
        lend_to(ctx, name, lent => f(lent, event, host_id, last, deps))
      }
    }),
    apply_event: given.apply_event.map(f => {
      (ctx, event, host_id, current) => {
        lend_to(ctx, name, lent => f(lent, event, host_id, current))
      }
    }),
    resolve_target_ids: given.resolve_target_ids.map(f => {
      (ctx, event) => lend_to(ctx, name, lent => f(lent, event))
    }),
  })
}
