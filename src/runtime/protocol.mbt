///|
/// Execution plan returned by a data-based computation's `plan_incremental` hook.
/// - `Incremental(dep_keys, needs_last_value)`: execute incremental path with selected deps.
/// - `FullRecompute(reason)`: skip incremental and invoke `compute_full`.
/// - `Skip(reason)`: ignore mutation event without reading or writing state.
/// - `Async(payload)`: defer execution to an asynchronous task queue via `RuntimeHook::on_async_scheduled`.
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
/// Canonical dependency key produced by this computation target.
pub fn ComputationTarget::source_key(self : ComputationTarget) -> String {
  match self {
    Global(name) => "global:" + name
    Entity(name) => "entity:" + name
    Property(entity~, property~) => "property:" + entity + "." + property
    Relation(name) => "relation:" + name
  }
}

///|
/// Result emitted by a computation invocation.
/// - `Value(v)`: scalar/column result persisted by the scheduler to a `Global` or `Property` target.
/// - `Mutations(events)`: transactional `RecordMutationEvent`s produced by an `Entity` or `Relation`
///   computation handle so the scheduler propagates them downstream and initializes derived properties
///   on newly created records.
/// - `Skip`: no state change.
/// - `AsyncScheduled(payload)`: defer execution via `RuntimeHook::on_async_scheduled`.
/// - `FullRecomputeFallback(reason)`: fall back to `compute_full`.
#derive(Eq, Debug)
pub(all) enum ComputationOutput {
  Value(@driver.SqlValue)
  Mutations(Array[@storage.RecordMutationEvent])
  Skip
  AsyncScheduled(Json)
  FullRecomputeFallback(String)
}

///|
/// Declarative timer scheduling or cancellation request forwarded from synchronous
/// computations (such as `RealTime`) to durable `_ScheduledTrigger_` hooks via
/// `RuntimeHook::on_schedule_timer` (`REQ-06`, `D-10`).
#derive(Eq, Debug)
pub(all) struct TimerScheduleRequest {
  trigger_key : String
  record_name : String
  record_id : String
  due_at_ms : Int64
  generation_fence : Int64
  payload_json : String?
  cancel : Bool
}

///|
pub fn TimerScheduleRequest::new(
  trigger_key~ : String,
  record_name~ : String,
  record_id~ : String,
  due_at_ms~ : Int64,
  generation_fence~ : Int64 = 0L,
  payload_json~ : String? = None,
  cancel~ : Bool = false,
) -> TimerScheduleRequest {
  {
    trigger_key,
    record_name,
    record_id,
    due_at_ms,
    generation_fence,
    payload_json,
    cancel,
  }
}

///|
/// Transactional execution context passed to computation handles and lifecycle hooks.
pub struct ComputationContext {
  storage : @storage.ERStorage
  tx : &@driver.TransactionConn
  now_ms : Int64
  priv hooks : Array[&RuntimeHook]
}

///|
/// Constructs a `ComputationContext` for transactional execution.
pub fn ComputationContext::new(
  storage~ : @storage.ERStorage,
  tx~ : &@driver.TransactionConn,
  now_ms~ : Int64,
  hooks~ : Array[&RuntimeHook] = [],
) -> ComputationContext {
  { storage, tx, now_ms, hooks, }
}

///|
/// Forwards a declarative timer scheduling or cancellation request to all registered
/// `RuntimeHook::on_schedule_timer` hooks within the active transaction (`D-10`).
pub async fn ComputationContext::schedule_timer(
  self : ComputationContext,
  request : TimerScheduleRequest,
) -> Unit raise RuntimeError {
  for hook in self.hooks {
    hook.on_schedule_timer(self, request)
  }
}

///|
/// Reads a persisted global dictionary / global computation value inside the active transaction.
pub async fn ComputationContext::get_global_value(
  self : ComputationContext,
  key : String,
) -> @driver.SqlValue? raise RuntimeError {
  self.storage.get_global_value_in_tx(self.tx, key) catch {
    err => raise RuntimeError::Storage(err)
  }
}

///|
/// Queries entity records inside the active transaction.
pub async fn ComputationContext::find_records(
  self : ComputationContext,
  entity_name : String,
  match_exp~ : @storage.MatchExp = @storage.MatchExp::All,
  query~ : @storage.AttributeQuery = @storage.AttributeQuery::All,
) -> Array[@storage.Record] raise RuntimeError {
  self.storage.find_in_tx(self.tx, entity_name, match_exp~, query~) catch {
    err => raise RuntimeError::Storage(err)
  }
}

///|
/// Queries a single entity record inside the active transaction.
pub async fn ComputationContext::find_one(
  self : ComputationContext,
  entity_name : String,
  match_exp : @storage.MatchExp,
  query~ : @storage.AttributeQuery = @storage.AttributeQuery::All,
) -> @storage.Record? raise RuntimeError {
  self.storage.find_one_in_tx(self.tx, entity_name, match_exp, query~) catch {
    err => raise RuntimeError::Storage(err)
  }
}

///|
/// Queries relation links inside the active transaction.
pub async fn ComputationContext::find_relations(
  self : ComputationContext,
  relation_name : String,
  source_id~ : String? = None,
  target_id~ : String? = None,
) -> Array[@storage.Record] raise RuntimeError {
  self.storage.find_relations_in_tx(
    self.tx,
    relation_name,
    source_id~,
    target_id~,
  ) catch {
    err => raise RuntimeError::Storage(err)
  }
}

///|
/// Queries a single join-table relation link by its `id` inside the active transaction.
pub async fn ComputationContext::find_relation_by_id(
  self : ComputationContext,
  relation_name : String,
  link_id : String,
) -> @storage.Record? raise RuntimeError {
  self.storage.find_relation_by_id_in_tx(self.tx, relation_name, link_id) catch {
    err => raise RuntimeError::Storage(err)
  }
}

///|
/// Pluggable computation handle protocol implemented by `src/computations` (`Q-04`)
/// and cross-transaction asynchronous computation adapters (`Q-06`).
pub(open) trait ComputationHandle {
  fn id(Self) -> String
  fn target(Self) -> ComputationTarget
  fn kind(Self) -> ComputationKind
  fn data_dep_sources(Self) -> Array[String]
  fn event_dep_sources(Self) -> Array[String]
  fn plan_incremental(Self, @storage.RecordMutationEvent) -> IncrementalPlan
  async fn resolve_target_ids(
    Self,
    ComputationContext,
    @storage.RecordMutationEvent,
  ) -> Array[String] raise RuntimeError
  async fn compute_full(Self, ComputationContext, String?) -> ComputationOutput raise RuntimeError
  async fn compute_incremental(
    Self,
    ComputationContext,
    @storage.RecordMutationEvent,
    String?,
    @driver.SqlValue?,
  ) -> ComputationOutput raise RuntimeError
  async fn apply_event(
    Self,
    ComputationContext,
    @storage.RecordMutationEvent,
    String?,
    @driver.SqlValue?,
  ) -> ComputationOutput raise RuntimeError
}

///|
/// Factory closure constructing a `&ComputationHandle` from a declarative `@core.ComputationSpec`.
pub type ComputationBuilder = (String, ComputationTarget, @core.ComputationSpec) -> &ComputationHandle raise RuntimeError

///|
/// Canonical operator kind key for a declarative `@core.ComputationSpec`.
pub fn computation_spec_kind_key(spec : @core.ComputationSpec) -> String {
  match spec {
    @core.ComputationSpec::Count(_) => "Count"
    @core.ComputationSpec::Summation(_) => "Summation"
    @core.ComputationSpec::WeightedSummation(_) => "WeightedSummation"
    @core.ComputationSpec::Average(_) => "Average"
    @core.ComputationSpec::Every(_) => "Every"
    @core.ComputationSpec::Any(_) => "Any"
    @core.ComputationSpec::Transform(_) => "Transform"
    @core.ComputationSpec::StateMachine(_) => "StateMachine"
    @core.ComputationSpec::RealTime(_) => "RealTime"
    @core.ComputationSpec::ScopedSequence(_) => "ScopedSequence"
    @core.ComputationSpec::RealDictionary(_) => "RealDictionary"
    @core.ComputationSpec::Custom(_) => "Custom"
    @core.ComputationSpec::Min(_) => "Min"
    @core.ComputationSpec::Max(_) => "Max"
    @core.ComputationSpec::LatestBy(_) => "LatestBy"
    @core.ComputationSpec::Lookup(_) => "Lookup"
    @core.ComputationSpec::KeyedProjection(_) => "KeyedProjection"
    @core.ComputationSpec::RecordStateMachine(_) => "RecordStateMachine"
  }
}

///|
/// Pluggable per-controller registry mapping declarative `@core.ComputationSpec`
/// operators to concrete `&ComputationHandle` factories plus directly registered handles.
pub struct ComputationRegistry {
  priv factories : Map[String, ComputationBuilder]
  priv custom_factories : Map[String, ComputationBuilder]
  priv handles : Array[&ComputationHandle]
}

///|
pub fn ComputationRegistry::new() -> ComputationRegistry {
  { factories: Map([]), custom_factories: Map([]), handles: [], }
}

///|
/// Registers a factory builder for an operator kind (e.g. `"Count"`, `"StateMachine"`).
pub fn ComputationRegistry::register_factory(
  self : ComputationRegistry,
  kind_key : String,
  factory : ComputationBuilder,
) -> Unit {
  self.factories.set(kind_key, factory)
}

///|
/// Registers a factory builder for a named `@core.ComputationSpec::Custom` operator.
pub fn ComputationRegistry::register_custom_factory(
  self : ComputationRegistry,
  custom_name : String,
  factory : ComputationBuilder,
) -> Unit {
  self.custom_factories.set(custom_name, factory)
}

///|
/// Directly registers a pre-constructed computation handle instance.
pub fn ComputationRegistry::register_handle(
  self : ComputationRegistry,
  handle : &ComputationHandle,
) -> Unit {
  self.handles.push(handle)
}

///|
/// Returns true if a factory is registered for the given `ComputationSpec`.
pub fn ComputationRegistry::has_factory(
  self : ComputationRegistry,
  spec : @core.ComputationSpec,
) -> Bool {
  match spec {
    @core.ComputationSpec::Custom(cc) =>
      self.custom_factories.contains(cc.name) ||
      self.factories.contains("Custom")
    _ => self.factories.contains(computation_spec_kind_key(spec))
  }
}

///|
/// Builds a `&ComputationHandle` for `spec` via the registered factory,
/// or raises `RuntimeError::Unsupported` if no factory is registered.
pub fn ComputationRegistry::build_handle(
  self : ComputationRegistry,
  id : String,
  target : ComputationTarget,
  spec : @core.ComputationSpec,
) -> &ComputationHandle raise RuntimeError {
  match spec {
    @core.ComputationSpec::Custom(cc) =>
      match self.custom_factories.get(cc.name) {
        Some(factory) => factory(id, target, spec)
        None =>
          match self.factories.get("Custom") {
            Some(factory) => factory(id, target, spec)
            None =>
              raise RuntimeError::Unsupported(
                "no custom computation factory registered for '" +
                cc.name +
                "' (id=" +
                id +
                ")",
              )
          }
      }
    _ => {
      let kind_key = computation_spec_kind_key(spec)
      match self.factories.get(kind_key) {
        Some(factory) => factory(id, target, spec)
        None =>
          raise RuntimeError::Unsupported(
            "no computation factory registered for operator '" +
            kind_key +
            "' (id=" +
            id +
            ")",
          )
      }
    }
  }
}

///|
/// Returns a copy of directly registered handles.
pub fn ComputationRegistry::registered_handles(
  self : ComputationRegistry,
) -> Array[&ComputationHandle] {
  self.handles.copy()
}

///|
/// Resolves all handles for `schema`: combines directly registered handles with
/// schema-declared computations built via registered factories (direct handles take
/// precedence when targeting the same `ComputationTarget`). When `strict=true`,
/// any schema-declared computation lacking both a direct handle and a factory raises
/// `RuntimeError::Unsupported`.
pub fn ComputationRegistry::resolve_schema_handles(
  self : ComputationRegistry,
  schema : @core.Schema,
  strict~ : Bool = false,
) -> Array[&ComputationHandle] raise RuntimeError {
  let out : Array[&ComputationHandle] = []
  let covered_targets : Map[String, Bool] = Map([])
  for h in self.handles {
    out.push(h)
    covered_targets.set(h.target().source_key(), true)
  }

  let try_add = fn(
    id : String,
    target : ComputationTarget,
    spec : @core.ComputationSpec,
  ) -> Unit raise RuntimeError {
    let tkey = target.source_key()
    if covered_targets.contains(tkey) {
      return
    }
    if self.has_factory(spec) {
      let handle = self.build_handle(id, target, spec)
      out.push(handle)
      covered_targets.set(tkey, true)
    } else if strict {
      let _ = self.build_handle(id, target, spec)
    }
  }

  for binding in schema.resolved_bindings() {
    match binding.target {
      @core.BindingTarget::Global(name) => {
        let cid = if binding.id == binding.target.canonical_key() {
          "global:" + name
        } else {
          binding.id
        }
        try_add(cid, ComputationTarget::Global(name), binding.spec)
      }
      @core.BindingTarget::Entity(name) => {
        let cid = if binding.id == binding.target.canonical_key() {
          "entity:" + name
        } else {
          binding.id
        }
        try_add(cid, ComputationTarget::Entity(name), binding.spec)
      }
      @core.BindingTarget::Relation(name) => {
        let cid = if binding.id == binding.target.canonical_key() {
          "relation:" + name
        } else {
          binding.id
        }
        try_add(cid, ComputationTarget::Relation(name), binding.spec)
      }
      @core.BindingTarget::Property(record~, property~) => {
        let cid = if binding.id == binding.target.canonical_key() {
          record + "." + property
        } else {
          binding.id
        }
        try_add(
          cid,
          ComputationTarget::Property(entity=record, property~),
          binding.spec,
        )
      }
      @core.BindingTarget::Properties(..) => ()
    }
  }
  for e in schema.entities {
    match e.computation {
      Some(spec) =>
        try_add("entity:" + e.name, ComputationTarget::Entity(e.name), spec)
      None => ()
    }
    for p in e.declared_properties() {
      match p.computation {
        Some(spec) =>
          try_add(
            e.name + "." + p.name,
            ComputationTarget::Property(entity=e.name, property=p.name),
            spec,
          )
        None => ()
      }
    }
  }
  for r in schema.relations {
    match r.computation {
      Some(spec) =>
        try_add("relation:" + r.name, ComputationTarget::Relation(r.name), spec)
      None => ()
    }
    for p in r.declared_properties() {
      match p.computation {
        Some(spec) =>
          try_add(
            r.name + "." + p.name,
            ComputationTarget::Property(entity=r.name, property=p.name),
            spec,
          )
        None => ()
      }
    }
  }
  for d in schema.dictionaries {
    match d.computation {
      Some(spec) =>
        try_add("global:" + d.name, ComputationTarget::Global(d.name), spec)
      None => ()
    }
  }
  out
}

///|
/// Two-phase transactional & lifecycle extension hook interface (`REQ-06`, `D-10`).
/// - Phase 1 (`after_propagation_before_finalize`): runs after `Scheduler::propagate`
///   converges and BEFORE `after_dispatch` and idempotency finalization. Returned
///   events trigger a single non-reentrant propagation wave (never re-invoking Phase 1).
/// - Phase 2 (`before_commit`): runs after idempotency finalization and right before
///   SQL `COMMIT` (e.g., atomic `_Outbox_` / `_ScheduledTrigger_` persistence).
/// - `on_schedule_timer`: bridges synchronous computations (e.g., `RealTime`) to
///   durable `_ScheduledTrigger_` storage in the same transaction.
pub(open) trait RuntimeHook {
  async fn on_setup(Self, @storage.ERStorage, &@driver.DatabaseDriver) -> Unit raise RuntimeError
  async fn after_propagation_before_finalize(
    Self,
    ComputationContext,
    Array[@storage.RecordMutationEvent],
  ) -> Array[@storage.RecordMutationEvent] raise RuntimeError = _
  async fn before_commit(
    Self,
    &@driver.TransactionConn,
    Array[@storage.RecordMutationEvent],
  ) -> Unit raise RuntimeError
  async fn after_commit(Self, String, Array[@storage.RecordMutationEvent]) -> Unit raise RuntimeError
  async fn on_async_scheduled(
    Self,
    ComputationContext,
    String,
    ComputationTarget,
    String?,
    Json,
  ) -> Unit raise RuntimeError
  async fn on_schedule_timer(Self, ComputationContext, TimerScheduleRequest) -> Unit raise RuntimeError = _
}

///|
impl RuntimeHook with fn after_propagation_before_finalize(_self, _ctx, _events) {
  []
}

///|
impl RuntimeHook with fn on_schedule_timer(_self, _ctx, _request) {
  ()
}

///|
/// Subject erasure mode passed to `PiiErasureHook::on_erase_subject` (`REQ-06`, `D-10`).
#derive(Eq, Debug)
pub(all) enum PiiErasureMode {
  Erase
  Pseudonymize(String)
}

///|
/// Additive transactional hook trait enabling downstream modules (such as `_Outbox_`)
/// to participate atomically in `@pii` subject erasure without reverse dependencies.
pub(open) trait PiiErasureHook {
  async fn on_erase_subject(
    Self,
    &@driver.TransactionConn,
    String,
    String,
    PiiErasureMode,
  ) -> Int32 raise RuntimeError
}

///|
/// Immutable write guard enforcing unidirectional data flow: derived entities,
/// derived relations, and derived properties cannot be directly written by external fact writes.
pub struct DerivedFieldGuard {
  priv derived_entities : Map[String, Bool]
  priv derived_relations : Map[String, Bool]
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
  let derived_relations : Map[String, Bool] = Map([])
  for name in schema.derived_relations() {
    derived_relations.set(name, true)
  }
  let derived_fields : Map[String, Map[String, Bool]] = Map([])
  let add_derived_field = fn(entity_name : String, prop_name : String) -> Unit {
    match derived_fields.get(entity_name) {
      Some(field_map) => field_map.set(prop_name, true)
      None => {
        let field_map : Map[String, Bool] = Map([])
        field_map.set(prop_name, true)
        derived_fields.set(entity_name, field_map)
      }
    }
  }
  for pair in schema.derived_fields() {
    let (entity_name, prop_name) = pair
    add_derived_field(entity_name, prop_name)
  }
  // Propagate any derived fields declared on MergedEntity / MergedRelation onto their concrete inputs.
  let table_map = @storage.EntityToTableMap::from_schema(schema)
  for e in schema.entities {
    match e.merged {
      Some(_) => {
        let members = table_map.merged_entity_member_names(e.name)
        for p in e.declared_properties() {
          if p.is_derived() {
            for m in members {
              add_derived_field(m, p.name)
            }
          }
        }
      }
      None => ()
    }
  }
  for r in schema.relations {
    match r.merged {
      Some(_) => {
        let members = table_map.merged_relation_member_names(r.name)
        for p in r.declared_properties() {
          if p.is_derived() {
            for m in members {
              add_derived_field(m, p.name)
            }
          }
        }
      }
      None => ()
    }
  }
  // Also guard inline foreign-key properties mapped onto host entities by derived relations
  // (`OneToOne`/`ManyToOne` -> source.source_property; `OneToMany` -> target.target_property).
  for rel in schema.relations {
    if rel.is_derived() {
      match rel.cardinality {
        @core.Cardinality::OneToOne | @core.Cardinality::ManyToOne =>
          add_derived_field(rel.source, rel.source_property)
        @core.Cardinality::OneToMany =>
          add_derived_field(rel.target, rel.target_property)
        @core.Cardinality::ManyToMany => ()
      }
    }
  }
  { derived_entities, derived_relations, derived_fields, }
}

///|
pub fn DerivedFieldGuard::is_derived_entity(
  self : DerivedFieldGuard,
  entity_name : String,
) -> Bool {
  self.derived_entities.contains(entity_name)
}

///|
pub fn DerivedFieldGuard::is_derived_relation(
  self : DerivedFieldGuard,
  relation_name : String,
) -> Bool {
  self.derived_relations.contains(relation_name)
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

///|
/// Rejects direct creation of a derived relation or writing derived relation properties.
pub fn DerivedFieldGuard::check_relation_write(
  self : DerivedFieldGuard,
  relation_name : String,
  properties : Map[String, @driver.SqlValue],
) -> Unit raise RuntimeError {
  if self.is_derived_relation(relation_name) {
    raise RuntimeError::DerivedFieldWriteForbidden(
      entity=relation_name,
      field="*",
    )
  }
  match self.derived_fields.get(relation_name) {
    Some(field_map) => {
      let keys : Array[String] = []
      properties.each(fn(k, _v) { keys.push(k) })
      for k in keys {
        if field_map.contains(k) {
          raise RuntimeError::DerivedFieldWriteForbidden(
            entity=relation_name,
            field=k,
          )
        }
      }
    }
    None => ()
  }
}

///|
/// Rejects direct deletion of a derived relation.
pub fn DerivedFieldGuard::check_relation_delete(
  self : DerivedFieldGuard,
  relation_name : String,
) -> Unit raise RuntimeError {
  if self.is_derived_relation(relation_name) {
    raise RuntimeError::DerivedFieldWriteForbidden(
      entity=relation_name,
      field="*",
    )
  }
}
