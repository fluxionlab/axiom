///|
fn build_handle_with_table_map(
  id : String,
  target : @runtime.ComputationTarget,
  spec : @core.ComputationSpec,
  table_map : @storage.EntityToTableMap?,
  tracer : ExecutionTraceBook?,
  callbacks : ComputationCallbacks?,
  join_key~ : @core.JoinKeySpec? = None,
  schema~ : @core.Schema? = None,
  auto_create_host~ : Bool = false,
) -> &@runtime.ComputationHandle raise @runtime.RuntimeError {
  let trace = match tracer {
    Some(book) => book.get_or_create(id)
    None => ExecutionTrace::new()
  }
  match spec {
    @core.ComputationSpec::Count(c) =>
      (
        CountHandle::from_table_map(
          id,
          target,
          c,
          table_map,
          trace,
          callbacks,
          join_key~,
          auto_create_host~,
        ) : &@runtime.ComputationHandle)
    @core.ComputationSpec::Summation(s) =>
      (
        SummationHandle::from_table_map(
          id,
          target,
          s,
          table_map,
          trace,
          callbacks,
          join_key~,
          schema~,
          auto_create_host~,
        ) : &@runtime.ComputationHandle)
    @core.ComputationSpec::WeightedSummation(ws) =>
      (
        WeightedSummationHandle::from_table_map(
          id,
          target,
          ws,
          table_map,
          trace,
          callbacks,
          join_key~,
          schema~,
          auto_create_host~,
        ) : &@runtime.ComputationHandle)
    @core.ComputationSpec::Average(a) =>
      (
        AverageHandle::from_table_map(
          id,
          target,
          a,
          table_map,
          trace,
          callbacks,
          join_key~,
          schema~,
          auto_create_host~,
        ) : &@runtime.ComputationHandle)
    @core.ComputationSpec::Every(e) =>
      (
        EveryHandle::from_table_map(
          id,
          target,
          e,
          table_map,
          trace,
          callbacks,
          join_key~,
          auto_create_host~,
        ) : &@runtime.ComputationHandle)
    @core.ComputationSpec::Any(a) =>
      (
        AnyHandle::from_table_map(
          id,
          target,
          a,
          table_map,
          trace,
          callbacks,
          join_key~,
          auto_create_host~,
        ) : &@runtime.ComputationHandle)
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
    @core.ComputationSpec::Min(m) =>
      (
        MinHandle::from_table_map(
          id,
          target,
          m,
          table_map,
          trace,
          join_key~,
          schema~,
          auto_create_host~,
        ) : &@runtime.ComputationHandle)
    @core.ComputationSpec::Max(m) =>
      (
        MaxHandle::from_table_map(
          id,
          target,
          m,
          table_map,
          trace,
          join_key~,
          schema~,
          auto_create_host~,
        ) : &@runtime.ComputationHandle)
    @core.ComputationSpec::LatestBy(lb) =>
      (
        LatestByHandle::from_table_map(
          id,
          target,
          lb,
          table_map,
          trace,
          join_key~,
          schema~,
          auto_create_host~,
        ) : &@runtime.ComputationHandle)
    @core.ComputationSpec::Lookup(lk) =>
      (
        LookupHandle::from_table_map(
          id,
          target,
          lk,
          table_map,
          trace,
          join_key~,
          schema~,
        ) : &@runtime.ComputationHandle)
    @core.ComputationSpec::KeyedProjection(kp) =>
      (
        KeyedProjectionHandle::from_table_map(
          id, target, kp, table_map, trace, callbacks,
        ) : &@runtime.ComputationHandle)
    @core.ComputationSpec::RecordStateMachine(rsm) =>
      (
        RecordStateMachineHandle::from_table_map(
          id, target, rsm, table_map, trace, callbacks,
        ) : &@runtime.ComputationHandle)
  }
}

///|
/// Constructs a built-in `&@runtime.ComputationHandle` from a full
/// `@core.ComputationBinding`, preserving open-schema `join_key` metadata
/// (`KeyEquiJoin` / `RelationPath`).
pub fn build_computation_handle_from_binding(
  id : String,
  target : @runtime.ComputationTarget,
  binding : @core.ComputationBinding,
  schema~ : @core.Schema? = None,
  tracer~ : ExecutionTraceBook? = None,
  callbacks~ : ComputationCallbacks? = None,
) -> &@runtime.ComputationHandle raise @runtime.RuntimeError {
  let table_map = match schema {
    Some(s) => Some(@storage.EntityToTableMap::from_schema(s))
    None => None
  }
  build_handle_with_table_map(
    id,
    target,
    binding.spec,
    table_map,
    tracer,
    callbacks,
    join_key=binding.join_key,
    schema~,
    auto_create_host=binding.auto_create_host,
  )
}

///|
/// Constructs a built-in `&@runtime.ComputationHandle` from a declarative `ComputationSpec`.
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
  build_handle_with_table_map(
    id,
    target,
    spec,
    table_map,
    tracer,
    callbacks,
    schema~,
  )
}

///|
let registered_builtin_operator_keys : Array[String] = [
  "Count", "Summation", "WeightedSummation", "Average", "Every", "Any", "Min", "Max",
  "LatestBy", "Lookup", "KeyedProjection", "StateMachine", "RecordStateMachine",
  "Transform", "RealTime", "ScopedSequence", "RealDictionary", "Custom",
]

///|
/// Registers built-in computation factories (both binding-aware and legacy spec factories)
/// into `registry` using physical relation mappings compiled from `schema`.
pub fn register_builtin_computations(
  registry : @runtime.ComputationRegistry,
  schema : @core.Schema,
  tracer~ : ExecutionTraceBook? = None,
  callbacks~ : ComputationCallbacks? = None,
) -> Unit {
  let table_map = Some(@storage.EntityToTableMap::from_schema(schema))
  let schema_opt = Some(schema)
  let binding_factory : @runtime.ComputationBindingBuilder = fn(
    id,
    target,
    binding,
  ) raise @runtime.RuntimeError {
    build_handle_with_table_map(
      id,
      target,
      binding.spec,
      table_map,
      tracer,
      callbacks,
      join_key=binding.join_key,
      schema=schema_opt,
      auto_create_host=binding.auto_create_host,
    )
  }
  let factory : @runtime.ComputationBuilder = fn(
    id,
    target,
    spec,
  ) raise @runtime.RuntimeError {
    build_handle_with_table_map(
      id,
      target,
      spec,
      table_map,
      tracer,
      callbacks,
      schema=schema_opt,
    )
  }
  for key in registered_builtin_operator_keys {
    registry.register_binding_factory(key, binding_factory)
    registry.register_factory(key, factory)
  }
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
/// Registers built-in computation factories (both binding-aware and legacy spec factories)
/// directly onto an existing `@runtime.Controller` using `controller.schema`.
pub fn register_builtin_computations_on_controller(
  controller : @runtime.Controller,
  tracer~ : ExecutionTraceBook? = None,
  callbacks~ : ComputationCallbacks? = None,
) -> Unit {
  let table_map = Some(
    @storage.EntityToTableMap::from_schema(controller.schema),
  )
  let schema_opt = Some(controller.schema)
  let binding_factory : @runtime.ComputationBindingBuilder = fn(
    id,
    target,
    binding,
  ) raise @runtime.RuntimeError {
    build_handle_with_table_map(
      id,
      target,
      binding.spec,
      table_map,
      tracer,
      callbacks,
      join_key=binding.join_key,
      schema=schema_opt,
      auto_create_host=binding.auto_create_host,
    )
  }
  let factory : @runtime.ComputationBuilder = fn(
    id,
    target,
    spec,
  ) raise @runtime.RuntimeError {
    build_handle_with_table_map(
      id,
      target,
      spec,
      table_map,
      tracer,
      callbacks,
      schema=schema_opt,
    )
  }
  for key in registered_builtin_operator_keys {
    controller.register_computation_binding_factory(key, binding_factory)
    controller.register_computation_factory(key, factory)
  }
}
