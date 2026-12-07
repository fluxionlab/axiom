///|
/// Execution plan returned by a data-based computation's `plan_incremental` hook.
#derive(Eq, Debug)
pub(all) enum IncrementalPlan {
  Incremental(Array[String], Bool)
  FullRecompute(String)
  Skip(String)
  Async(Json)
}

///|
/// Classification of synchronous computation execution model.
#derive(Eq, Debug)
pub(all) enum ComputationKind {
  DataBased
  EventBased
}

///|
/// Target mounting scope of a computation.
#derive(Eq, Debug)
pub(all) enum ComputationTarget {
  Global(String)
  Entity(String)
  Property(entity~ : String, property~ : String)
  Relation(String)
}

///|
/// Result emitted by a computation invocation.
#derive(Eq, Debug)
pub(all) enum ComputationOutput {
  Value(@driver.SqlValue)
  Skip
  AsyncScheduled(Json)
  FullRecomputeFallback(String)
}

///|
/// Transactional execution context passed to computation handles.
pub(all) struct ComputationContext {
  storage : @storage.ERStorage
  tx : &@driver.TransactionConn
  now_ms : Int64
}

///|
/// Pluggable computation handle protocol implemented by `src/computations` and `Q-06` async tasks.
pub(open) trait ComputationHandle {
  fn id(Self) -> String
  fn target(Self) -> ComputationTarget
  fn kind(Self) -> ComputationKind
  fn data_dep_sources(Self) -> Array[String]
  fn event_dep_sources(Self) -> Array[String]
  fn plan_incremental(Self, @storage.RecordMutationEvent) -> IncrementalPlan
  async fn compute_full(Self, ComputationContext, String?) -> ComputationOutput raise RuntimeError
  async fn compute_incremental(
    Self,
    ComputationContext,
    @storage.RecordMutationEvent,
    @driver.SqlValue?,
  ) -> ComputationOutput raise RuntimeError
  async fn apply_event(Self, ComputationContext, @storage.RecordMutationEvent) -> ComputationOutput raise RuntimeError
}

///|
/// Lifecycle extension hook interface reserved for `Q-06` async tasks and `Q-07` schema migration.
pub(open) trait RuntimeHook {
  async fn on_setup(Self, @storage.ERStorage, &@driver.DatabaseDriver) -> Unit raise RuntimeError
  async fn before_commit(
    Self,
    &@driver.TransactionConn,
    Array[@storage.RecordMutationEvent],
  ) -> Unit raise RuntimeError
  async fn after_commit(Self, String, Array[@storage.RecordMutationEvent]) -> Unit raise RuntimeError
  async fn on_async_scheduled(Self, String, Json) -> Unit raise RuntimeError
}

///|
/// Immutable write guard enforcing unidirectional data flow: derived entities
/// and derived properties cannot be directly written by external fact writes.
pub struct DerivedFieldGuard {
  priv derived_entities : Map[String, Bool]
  priv derived_fields : Map[String, Map[String, Bool]]
}

///|
/// Builds a `DerivedFieldGuard` from a validated `@core.Schema`.
pub fn DerivedFieldGuard::from_schema(
  schema : @core.Schema,
) -> DerivedFieldGuard {
  let derived_entities : Map[String, Bool] = Map([])
  for name in schema.derived_entities() {
    derived_entities.set(name, true)
  }
  let derived_fields : Map[String, Map[String, Bool]] = Map([])
  for pair in schema.derived_fields() {
    let (entity_name, prop_name) = pair
    match derived_fields.get(entity_name) {
      Some(field_map) => field_map.set(prop_name, true)
      None => {
        let field_map : Map[String, Bool] = Map([])
        field_map.set(prop_name, true)
        derived_fields.set(entity_name, field_map)
      }
    }
  }
  { derived_entities, derived_fields, }
}

///|
pub fn DerivedFieldGuard::is_derived_entity(
  self : DerivedFieldGuard,
  entity_name : String,
) -> Bool {
  self.derived_entities.contains(entity_name)
}

///|
pub fn DerivedFieldGuard::is_derived_field(
  self : DerivedFieldGuard,
  entity_name : String,
  property_name : String,
) -> Bool {
  match self.derived_fields.get(entity_name) {
    Some(field_map) => field_map.contains(property_name)
    None => false
  }
}

///|
/// Rejects any direct fact write targeting a derived entity or derived property.
pub fn DerivedFieldGuard::check_write(
  self : DerivedFieldGuard,
  entity_name : String,
  fields : Map[String, @driver.SqlValue],
) -> Unit raise RuntimeError {
  if self.is_derived_entity(entity_name) {
    raise RuntimeError::DerivedFieldWriteForbidden(
      entity=entity_name,
      field="*",
    )
  }
  match self.derived_fields.get(entity_name) {
    Some(field_map) => {
      let keys : Array[String] = []
      fields.each(fn(k, _v) { keys.push(k) })
      for k in keys {
        if field_map.contains(k) {
          raise RuntimeError::DerivedFieldWriteForbidden(
            entity=entity_name,
            field=k,
          )
        }
      }
    }
    None => ()
  }
}

///|
/// Rejects direct deletion of a derived entity.
pub fn DerivedFieldGuard::check_delete(
  self : DerivedFieldGuard,
  entity_name : String,
) -> Unit raise RuntimeError {
  if self.is_derived_entity(entity_name) {
    raise RuntimeError::DerivedFieldWriteForbidden(
      entity=entity_name,
      field="*",
    )
  }
}
