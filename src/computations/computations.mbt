///|
fn build_handle_with_table_map(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.ComputationSpec,
  table_map : @storage.EntityToTableMap?,
  tracer : ExecutionTraceBook?,
  callbacks : ComputationCallbacks?,
) -> &@runtime.ComputationHandle raise @runtime.RuntimeError {
  let trace = match tracer {
    Some(book) => book.get_or_create(id)
    None => ExecutionTrace::new()
  }
  match spec {
    @core.ComputationSpec::Count(c) =>
      (
        CountHandle::from_table_map(id, target, c, table_map, trace, callbacks) :
        &@runtime.ComputationHandle)
    @core.ComputationSpec::Summation(s) =>
      (
        SummationHandle::from_table_map(
          id, target, s, table_map, trace, callbacks,
        ) : &@runtime.ComputationHandle)
    @core.ComputationSpec::WeightedSummation(ws) =>
      (
        WeightedSummationHandle::from_table_map(
          id, target, ws, table_map, trace, callbacks,
        ) : &@runtime.ComputationHandle)
    @core.ComputationSpec::Average(a) =>
      (
        AverageHandle::from_table_map(
          id, target, a, table_map, trace, callbacks,
        ) : &@runtime.ComputationHandle)
    @core.ComputationSpec::Every(e) =>
      (
        EveryHandle::from_table_map(id, target, e, table_map, trace, callbacks) :
        &@runtime.ComputationHandle)
    @core.ComputationSpec::Any(a) =>
      (
        AnyHandle::from_table_map(id, target, a, table_map, trace, callbacks) :
        &@runtime.ComputationHandle)
    @core.ComputationSpec::StateMachine(sm) =>
      (
        StateMachineHandle::new(id, target, sm, trace=Some(trace), callbacks~) :
        &@runtime.ComputationHandle)
    @core.ComputationSpec::Transform(tf) =>
      (
        TransformHandle::from_table_map(
          id, target, tf, table_map, trace, callbacks,
        ) : &@runtime.ComputationHandle)
    @core.ComputationSpec::RealTime(rt) =>
      (
        RealTimeHandle::from_table_map(
          id, target, rt, table_map, trace, callbacks,
        ) : &@runtime.ComputationHandle)
    @core.ComputationSpec::RealDictionary(dc) =>
      (
        RealDictionaryHandle::from_table_map(
          id, target, dc, table_map, trace, callbacks,
        ) : &@runtime.ComputationHandle)
    @core.ComputationSpec::Custom(cc) =>
      (
        CustomHandle::from_table_map(
          id, target, cc, table_map, trace, callbacks,
        ) : &@runtime.ComputationHandle)
    @core.ComputationSpec::ScopedSequence(sq) =>
      (
        ScopedSequenceHandle::from_table_map(id, target, sq, table_map, trace) :
        &@runtime.ComputationHandle)
    @core.ComputationSpec::Min(_)
    | @core.ComputationSpec::Max(_)
    | @core.ComputationSpec::LatestBy(_)
    | @core.ComputationSpec::Lookup(_)
    | @core.ComputationSpec::KeyedProjection(_)
    | @core.ComputationSpec::RecordStateMachine(_) =>
      raise @runtime.RuntimeError::Unsupported(
        "Computation operator '" +
        @runtime.computation_spec_kind_key(spec) +
        "' runtime handle is not yet implemented in computations",
      )
  }
}

///|
/// Constructs a built-in `&@runtime.ComputationHandle` from a declarative `ComputationSpec`
/// across all 12 synchronous built-in operators.
pub fn build_computation_handle(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.ComputationSpec,
  schema~ : @core.Schema? = None,
  tracer~ : ExecutionTraceBook? = None,
  callbacks~ : ComputationCallbacks? = None,
) -> &@runtime.ComputationHandle raise @runtime.RuntimeError {
  let table_map = match schema {
    Some(s) => Some(@storage.EntityToTableMap::from_schema(s))
    None => None
  }
  build_handle_with_table_map(id, target, spec, table_map, tracer, callbacks)
}

///|
/// Registers built-in computation factories into `registry`
/// using physical relation mappings compiled from `schema`.
pub fn register_builtin_computations(
  registry : @runtime.ComputationRegistry,
  schema : @core.Schema,
  tracer~ : ExecutionTraceBook? = None,
  callbacks~ : ComputationCallbacks? = None,
) -> Unit {
  let table_map = Some(@storage.EntityToTableMap::from_schema(schema))
  let factory : @runtime.ComputationBuilder = fn(
    id,
    target,
    spec,
  ) raise @runtime.RuntimeError {
    build_handle_with_table_map(id, target, spec, table_map, tracer, callbacks)
  }
  registry.register_factory("Count", factory)
  registry.register_factory("Summation", factory)
  registry.register_factory("WeightedSummation", factory)
  registry.register_factory("Average", factory)
  registry.register_factory("Every", factory)
  registry.register_factory("Any", factory)
  registry.register_factory("StateMachine", factory)
  registry.register_factory("Transform", factory)
  registry.register_factory("RealTime", factory)
  registry.register_factory("ScopedSequence", factory)
  registry.register_factory("RealDictionary", factory)
  registry.register_factory("Custom", factory)
}

///|
/// Creates a new `@runtime.ComputationRegistry` pre-populated with built-in
/// computation factories bound to `schema`.
pub fn builtin_computation_registry(
  schema : @core.Schema,
  tracer~ : ExecutionTraceBook? = None,
  callbacks~ : ComputationCallbacks? = None,
) -> @runtime.ComputationRegistry {
  let registry = @runtime.ComputationRegistry::new()
  register_builtin_computations(registry, schema, tracer~, callbacks~)
  registry
}

///|
/// Registers built-in computation factories directly onto an existing
/// `@runtime.Controller` using `controller.schema`.
pub fn register_builtin_computations_on_controller(
  controller : @runtime.Controller,
  tracer~ : ExecutionTraceBook? = None,
  callbacks~ : ComputationCallbacks? = None,
) -> Unit {
  let table_map = Some(
    @storage.EntityToTableMap::from_schema(controller.schema),
  )
  let factory : @runtime.ComputationBuilder = fn(
    id,
    target,
    spec,
  ) raise @runtime.RuntimeError {
    build_handle_with_table_map(id, target, spec, table_map, tracer, callbacks)
  }
  controller.register_computation_factory("Count", factory)
  controller.register_computation_factory("Summation", factory)
  controller.register_computation_factory("WeightedSummation", factory)
  controller.register_computation_factory("Average", factory)
  controller.register_computation_factory("Every", factory)
  controller.register_computation_factory("Any", factory)
  controller.register_computation_factory("StateMachine", factory)
  controller.register_computation_factory("Transform", factory)
  controller.register_computation_factory("RealTime", factory)
  controller.register_computation_factory("ScopedSequence", factory)
  controller.register_computation_factory("RealDictionary", factory)
  controller.register_computation_factory("Custom", factory)
}
