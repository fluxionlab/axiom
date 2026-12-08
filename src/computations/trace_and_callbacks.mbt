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
/// Optional state value computation callback for `StateNodeSpec.compute_value_name`.
pub type StateValueFn = (@driver.SqlValue?, @storage.RecordMutationEvent?) -> @driver.SqlValue raise @runtime.RuntimeError

///|
/// Optional dynamic target resolver callback for `StateTransferSpec.compute_target_name`.
pub type StateTargetFn = async (
  @runtime.ComputationContext,
  @storage.RecordMutationEvent,
) -> Array[String] raise @runtime.RuntimeError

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
fn ComputationCallbacks::get_state_target(
  self : ComputationCallbacks,
  name : String,
) -> StateTargetFn? {
  self.state_targets.get(name)
}
