///|
/// A registry that has a factory for every kind of computation. Each builds a handle that
/// depends on nothing and gives `Skip`, so what is declared as computed stays unwritten. It is
/// for a test whose schema declares a computation the test does not run.
fn idle_computations() -> @runtime.ComputationRegistry {
  let registry = @runtime.ComputationRegistry::new()
  for
    kind_key in [
      "Count", "Summation", "WeightedSummation", "Average", "Every", "Any", "Transform",
      "StateMachine", "RealTime", "ScopedSequence", "RealDictionary", "Custom", "Min",
      "Max", "LatestBy", "Lookup", "KeyedProjection", "RecordStateMachine",
    ] {
    registry.register_factory(kind_key, fn(id, target, _spec) {
      make_noop_mock_handle(id, target)
    })
  }
  registry
}
