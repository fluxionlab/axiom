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
/// The factory of the built-in computations: they go by the tables and types of the schema it
/// is given, which is that of the controller they are resolved for.
fn builtin_computation_factory(
  tracer : ExecutionTraceBook?,
  callbacks : ComputationCallbacks?,
) -> @runtime.SchemaComputationFactory {
  schema => {
    if callbacks is Some(callbacks) {
      require_optional_callbacks_used(schema, callbacks)
    }
    let table_map = Some(@storage.EntityToTableMap::from_schema(schema))
    (id, target, binding) => {
      require_callbacks(id, target, binding.spec, callbacks)
      build_handle_with_table_map(
        id,
        target,
        binding.spec,
        table_map,
        tracer,
        callbacks,
        join_key=binding.join_key,
        schema=Some(schema),
        auto_create_host=binding.auto_create_host,
      )
    }
  }
}

///|
/// Registers the built-in computations into `registry`. They are built for the schema of the
/// controller that is given the registry.
pub fn register_builtin_computations(
  registry : @runtime.ComputationRegistry,
  tracer~ : ExecutionTraceBook? = None,
  callbacks~ : ComputationCallbacks? = None,
) -> Unit {
  registry.register_schema_factory(
    registered_builtin_operator_keys,
    builtin_computation_factory(tracer, callbacks),
  )
}

///|
/// Creates a new `@runtime.ComputationRegistry` with the built-in computations.
pub fn builtin_computation_registry(
  tracer~ : ExecutionTraceBook? = None,
  callbacks~ : ComputationCallbacks? = None,
) -> @runtime.ComputationRegistry {
  let registry = @runtime.ComputationRegistry::new()
  register_builtin_computations(registry, tracer~, callbacks~)
  registry
}

///|
/// Constructs a `Controller` that computes what `schema` declares: the built-in computations are
/// built from that very schema, with the application's `callbacks`. A computation the
/// application builds by itself is registered on the controller
/// (`Controller::register_custom_computation_factory` and its neighbours).
pub fn new_controller(
  schema : @core.Schema,
  driver : &@driver.DatabaseDriver,
  clock~ : &@runtime.Clock = @runtime.ManualClock::new(),
  callbacks~ : ComputationCallbacks? = None,
  tracer~ : ExecutionTraceBook? = None,
  config~ : @runtime.ControllerConfig = @runtime.ControllerConfig::default(),
  read_replica_driver~ : &@driver.DatabaseDriver? = None,
  telemetry_sink~ : &@runtime.TelemetrySink? = None,
  blob_store~ : &@storage.ExternalBlobStore? = None,
) -> @runtime.Controller {
  @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    clock~,
    registry=builtin_computation_registry(tracer~, callbacks~),
    config~,
    read_replica_driver~,
    telemetry_sink~,
    blob_store~,
  )
}
