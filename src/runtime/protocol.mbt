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
  Properties(record~ : String, properties~ : ReadOnlyArray[String])
  Relation(String)
}

///|
/// The canonical key of this computation target: the `canonical_key` of the
/// binding target it denotes, so a handle's target and a declared one are
/// compared through a single encoding. Two targets have one key exactly when
/// they are the same target, whatever strings they are made of; for
/// `Properties` that is the same record and the same set of columns, in any
/// order and with repetitions ignored.
pub fn ComputationTarget::source_key(self : ComputationTarget) -> String {
  self.binding_target().canonical_key()
}

///|
/// The record the target is on, or the dictionary entry it is.
pub fn ComputationTarget::record_name(self : ComputationTarget) -> String {
  match self {
    Global(name) | Entity(name) | Relation(name) => name
    Property(entity~, ..) => entity
    Properties(record~, ..) => record
  }
}

///|
/// The record whose rows a computation runs for, and the columns of them that it writes. `None`
/// for a computation that has no such rows: of a dictionary entry, an entity or a relation.
pub fn ComputationTarget::host_columns(
  self : ComputationTarget,
) -> (String, ReadOnlyArray[String])? {
  match self {
    Property(entity~, property~) => Some((entity, [property]))
    Properties(record~, properties~) => Some((record, properties))
    Global(_) | Entity(_) | Relation(_) => None
  }
}

///|
/// The binding target this computation target denotes.
fn ComputationTarget::binding_target(
  self : ComputationTarget,
) -> @core.BindingTarget {
  match self {
    Global(name) => @core.BindingTarget::Global(name)
    Entity(name) => @core.BindingTarget::Entity(name)
    Relation(name) => @core.BindingTarget::Relation(name)
    Property(entity~, property~) =>
      @core.BindingTarget::Property(record=entity, property~)
    Properties(record~, properties~) =>
      @core.BindingTarget::Properties(record~, properties~)
  }
}

///|
/// The computation target a binding target denotes.
pub fn ComputationTarget::of_binding_target(
  target : @core.BindingTarget,
) -> ComputationTarget {
  match target {
    @core.BindingTarget::Global(name) => Global(name)
    @core.BindingTarget::Entity(name) => Entity(name)
    @core.BindingTarget::Relation(name) => Relation(name)
    @core.BindingTarget::Property(record~, property~) =>
      Property(entity=record, property~)
    @core.BindingTarget::Properties(record~, properties~) =>
      Properties(record~, properties~)
  }
}

///|
/// Result emitted by a computation invocation.
/// - `Value(v)`: scalar/column result persisted by the scheduler to a `Global` or `Property` target.
/// - `RecordPatch(patch)`: multi-column atomic patch persisted by the scheduler to a `Properties`
///   (or single `Property`) target in a single `UPDATE` emitting one consolidated mutation event.
/// - `Mutations`: the output of this invocation is what it wrote through its `ComputationContext`
///   (an `Entity` or `Relation` computation); the scheduler has nothing left to write.
/// - `Skip`: the scheduler has nothing to write.
/// - `AsyncScheduled(payload)`: defer execution to the hook that keeps the tasks of the target
///   (`AsyncTaskLifecycleHook` or `RuntimeHook`); `KeeperMissing` when there is none.
/// - `FullRecomputeFallback(reason)`: fall back to `compute_full`.
///
/// The variant only says what the scheduler itself still has to write. Every write an invocation
/// made through its `ComputationContext` is propagated downstream whatever the variant is, from
/// the events the storage layer reported for it.
#derive(Eq, Debug)
pub(all) enum ComputationOutput {
  Value(@driver.SqlValue)
  RecordPatch(Map[String, @driver.SqlValue])
  Mutations
  Skip
  AsyncScheduled(Json)
  FullRecomputeFallback(String)
}

///|
/// What `ComputationContext::schedule_timer` hands to `RuntimeHook::on_schedule_timer`:
/// a timer the computation `computation_id` sets or cancels. `trigger_key` is the
/// `@storage.ComputationTimer::key` of the timer; `record_name` is the record the
/// computation is on, or its dictionary entry, and `record_id` the row of it the
/// timer is for (`"__global__"` for none).
#derive(Eq, Debug)
pub(all) struct TimerScheduleRequest {
  computation_id : String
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
  computation_id~ : String,
  trigger_key~ : String,
  record_name~ : String,
  record_id~ : String,
  due_at_ms~ : Int64,
  generation_fence~ : Int64 = 0L,
  payload_json~ : String? = None,
  cancel~ : Bool = false,
) -> TimerScheduleRequest {
  {
    computation_id,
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
/// Direct storage and transaction handles are encapsulated as private fields so
/// computation code can only perform controlled reads and owner-scoped writes.
/// Lent to the callback it is passed to (`lend`): once that has returned, failed
/// or been cancelled, every method that reads or writes the database raises
/// `Driver(DriverError::TransactionCapability(_))`. If a task the callback
/// started is still inside such a method then, the transaction does not commit.
pub struct ComputationContext {
  priv storage : @storage.ERStorage
  priv tx : ContextTx
  now_ms : Int64
  priv hooks : RuntimeHooks
  priv full_old_record_entities : Map[String, Bool]?
  /// The computation this context runs for; `None` for the context of a
  /// runtime hook, which may write and keep nothing for a computation.
  priv active_owner : ComputationOwner?
  priv allow_external_process_fence : Bool
  priv auto_created_host_events : Array[@storage.RecordMutationEvent]?
  /// The events the storage layer reported for the writes made through the
  /// write methods of this context, in write order: the only source of the
  /// propagation of those writes (`take_recorded_events`). They share no
  /// mutable part with anything a write method hands out. Contexts derived by
  /// `with_owner_scope` record into the same array. `None` for the context of
  /// a runtime hook, whose events are propagated from what the hook returns.
  priv recorded_events : Array[@storage.RecordMutationEvent]?
  /// The events of the writes that were taken back, for the secret values in
  /// them only: they are propagated to nothing. Shared like `recorded_events`.
  priv undone_events : Array[@storage.RecordMutationEvent]
  /// The secret values of the rows read through this context, to redact from what
  /// a callback raises (`lend`). Shared like `recorded_events`.
  priv read_secrets : @secret_values.SecretValues
  /// For how long the callback this context was lent to may use it; `None` for
  /// the context the framework keeps for itself (`lend`).
  priv loan : Loan?
  /// Set when a callback this context was lent to has ended and an operation of
  /// its loan has not.
  priv left_running : Ref[Bool]
}

///|
/// Constructs a `ComputationContext` for transactional execution outside a controller. A timer set
/// through it is told to `hooks` only, and to nobody when there are none.
pub fn ComputationContext::new(
  _cap : @kernel.Cap,
  storage~ : @storage.ERStorage,
  tx~ : &@driver.TransactionConn,
  now_ms~ : Int64,
  hooks~ : Array[&RuntimeHook] = [],
  active_owner~ : ComputationOwner? = None,
) -> ComputationContext {
  {
    storage,
    tx: ContextTx::new(tx),
    now_ms,
    hooks: { ..RuntimeHooks::of_application(hooks), timers_need_keeper: false, },
    full_old_record_entities: None,
    active_owner,
    allow_external_process_fence: false,
    auto_created_host_events: None,
    recorded_events: Some([]),
    undone_events: [],
    read_secrets: @secret_values.SecretValues::new(),
    loan: None,
    left_running: Ref(false),
  }
}

///|
fn ComputationContext::with_full_old_record_entities(
  storage~ : @storage.ERStorage,
  tx~ : &@driver.TransactionConn,
  now_ms~ : Int64,
  hooks~ : RuntimeHooks,
  full_old_record_entities : Map[String, Bool]?,
  auto_created_host_events~ : Array[@storage.RecordMutationEvent]? = None,
  left_running~ : Ref[Bool] = Ref(false),
) -> ComputationContext {
  {
    storage,
    tx: ContextTx::new(tx),
    now_ms,
    hooks,
    full_old_record_entities,
    active_owner: None,
    allow_external_process_fence: false,
    auto_created_host_events,
    recorded_events: Some([]),
    undone_events: [],
    read_secrets: @secret_values.SecretValues::new(),
    loan: None,
    left_running,
  }
}

///|
fn ComputationContext::for_runtime_hook(
  storage~ : @storage.ERStorage,
  tx~ : &@driver.TransactionConn,
  now_ms~ : Int64,
  hooks~ : RuntimeHooks,
  full_old_record_entities~ : Map[String, Bool]? = None,
  left_running~ : Ref[Bool] = Ref(false),
) -> ComputationContext {
  {
    storage,
    tx: ContextTx::new(tx),
    now_ms,
    hooks,
    full_old_record_entities,
    active_owner: None,
    allow_external_process_fence: true,
    auto_created_host_events: None,
    recorded_events: None,
    undone_events: [],
    read_secrets: @secret_values.SecretValues::new(),
    loan: None,
    left_running,
  }
}

///|
fn ComputationContext::with_owner_scope(
  self : ComputationContext,
  owner : ComputationOwner?,
) -> ComputationContext {
  { ..self, active_owner: owner, allow_external_process_fence: false, }
}

///|
/// Runs `callback`, which is code of the application, with this context lent to
/// it: whatever way it ends, what it was given can do nothing in the transaction
/// from then on. Raises when an operation of the lent context is still running
/// at that time, and the transaction may not be committed then. `what` is the
/// kind of the callback, for the messages, as in `hook`.
///
/// Every callback that is given a context is run by this. The one who lends goes
/// on using its own context: it shares the recorded events with the lent one,
/// and neither its use nor that of another loan ends with it. A context that is
/// lent itself can be lent on, for no longer than it is lent.
pub async fn[T] ComputationContext::lend(
  self : ComputationContext,
  _cap : @kernel.Cap,
  what : String,
  name : String,
  callback : async (ComputationContext) -> T raise RuntimeError,
) -> T raise RuntimeError {
  let loan = Loan::new(
    what,
    name,
    within=self.loan,
    left_running=self.left_running,
  )
  loan.lasts_for(self.tx, async fn() raise RuntimeError {
    callback({ ..self, loan: Some(loan), })
  }) catch {
    err => raise redact_runtime_error(err, self.seen_secrets())
  }
}

///|
/// The secret values of what was read and written through this context.
fn ComputationContext::seen_secrets(
  self : ComputationContext,
) -> @secret_values.SecretValues {
  let seen = self.read_secrets.copy()
  for
    events in [
      self.recorded_events.unwrap_or([]),
      self.undone_events,
      self.auto_created_host_events.unwrap_or([]),
    ] {
    collect_secret_values_from_events(
      self.storage.schema.plan(),
      self.storage.table_map(@kernel.Cap::mint()),
      events,
      seen,
    )
  }
  seen
}

///|
/// Notes rows read through this context, and gives them back.
fn ComputationContext::has_read(
  self : ComputationContext,
  record_name : String,
  records : Array[@storage.Record],
) -> Array[@storage.Record] {
  for record in records {
    append_record_secret_values(
      self.storage.schema.plan(),
      self.storage.table_map(@kernel.Cap::mint()),
      record_name,
      record,
      self.read_secrets,
    )
  }
  records
}

///|
/// Notes the groups read through this context. The highest, the lowest, the sum and the average of a
/// secret column tell a value of it where they are of few rows.
fn ComputationContext::has_grouped(
  self : ComputationContext,
  record_name : String,
  request : @storage.AggregateRequest,
  rows : Array[@storage.AggregateRow],
) -> Unit {
  let secret = collect_secret_columns(
    self.storage.schema.plan(),
    self.storage.table_map(@kernel.Cap::mint()),
    record_name,
  )
  for row in rows {
    for column in request.group_by {
      if secret.contains(column) && row.group_keys.get(column) is Some(value) {
        self.read_secrets.add(value)
      }
    }
    for metric in request.metrics {
      match metric.op {
        Min(column) | Max(column) | Sum(column) | Avg(column) =>
          if secret.contains(column) &&
            row.metrics.get(metric.alias_name) is Some(value) {
            self.read_secrets.add(value)
          }
        CountAll | Count(_) | CountDistinct(_) => ()
      }
    }
  }
}

///|
async fn[T] ComputationContext::read(
  self : ComputationContext,
  statements : async (&@driver.TransactionConn) -> T raise RuntimeError,
) -> T raise RuntimeError {
  self.tx.read(self.loan, statements)
}

///|
/// Every write of this context: `statements` puts its events into the array it
/// is given, and `record` gets that array where the write takes effect.
async fn[T] ComputationContext::write(
  self : ComputationContext,
  record : (Array[@storage.RecordMutationEvent]) -> Unit,
  statements : async (
    &@driver.TransactionConn,
    Array[@storage.RecordMutationEvent],
  ) -> T raise RuntimeError,
) -> T raise RuntimeError {
  self.tx.write(
    self.loan,
    record=(_, written) => record(written),
    undone=written => self.undone_events.append(written),
    statements,
  )
}

///|
/// A copy of `event` that shares no mutable part with it: the field maps, the
/// values inside its relations and the changed keys are all new.
fn detached_event(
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
/// Copies of `events` for the application: what it does to them reaches
/// neither the other readers nor what the framework writes.
fn detached_events(
  events : Array[@storage.RecordMutationEvent],
) -> Array[@storage.RecordMutationEvent] {
  events.map(detached_event)
}

///|
/// A copy of `fields` that shares no object and no array with it, at any depth.
fn detached_fields(fields : Map[String, Json]) -> Map[String, Json] {
  let copied : Map[String, Json] = Map([])
  for key, value in fields {
    copied.set(key, @text.copied_json(value))
  }
  copied
}

///|
/// What `output` is at the moment the computation returns it. The computation
/// can keep the patch or the payload it returned; from here on it cannot change
/// what is asked about and written.
fn ComputationOutput::settled(self : ComputationOutput) -> ComputationOutput {
  match self {
    RecordPatch(patch) => RecordPatch(patch.copy())
    AsyncScheduled(payload) => AsyncScheduled(@text.copied_json(payload))
    Value(_) | Mutations | Skip | FullRecomputeFallback(_) => self
  }
}

///|
/// What `plan` is at the moment the computation returns it; see
/// `ComputationOutput::settled`.
fn IncrementalPlan::settled(self : IncrementalPlan) -> IncrementalPlan {
  match self {
    Async(payload) => Async(@text.copied_json(payload))
    // The source names of an `Incremental` are not read.
    Incremental(_, _) | FullRecompute(_) | Skip(_) => self
  }
}

///|
/// Records the events of one write (`written`, filled by the storage layer)
/// and hands them to the caller of the write method through `emitted`. For a
/// write that took effect: one that failed has left no rows and no events.
fn ComputationContext::report_write(
  self : ComputationContext,
  written : Array[@storage.RecordMutationEvent],
  emitted : Array[@storage.RecordMutationEvent],
) -> Unit {
  match self.recorded_events {
    Some(recorded) =>
      for ev in written {
        recorded.push(detached_event(ev))
      }
    None => ()
  }
  for ev in written {
    emitted.push(ev)
  }
}

///|
/// Takes the events recorded since the last call: what the computation wrote
/// through this context (and the contexts derived from it) in between. The
/// caller propagates them; every recorded event is returned exactly once.
pub fn ComputationContext::take_recorded_events(
  self : ComputationContext,
  _cap : @kernel.Cap,
) -> Array[@storage.RecordMutationEvent] {
  match self.recorded_events {
    Some(recorded) => {
      let taken = recorded.copy()
      recorded.clear()
      taken
    }
    None => []
  }
}

///|
fn resolve_runtime_update_policy(
  storage : @storage.ERStorage,
  hooks : RuntimeHooks,
  full_old_record_entities : Map[String, Bool]?,
  entity_name : String,
) -> @storage.UpdateOldRecordPolicy {
  let full_map = match full_old_record_entities {
    Some(m) => m
    None => return @storage.UpdateOldRecordPolicy::FullSnapshot
  }
  if full_map.contains("*") {
    return @storage.UpdateOldRecordPolicy::FullSnapshot
  }
  let base_entity = storage
    .table_map(@kernel.Cap::mint())
    .resolve_base_entity_name(entity_name)
  let checked_names : Array[String] = [entity_name]
  if base_entity != entity_name {
    checked_names.push(base_entity)
  }
  match storage.table_map(@kernel.Cap::mint()).get_entity(base_entity) {
    Some(mapping) if mapping.has_discriminator =>
      match
        storage
        .table_map(@kernel.Cap::mint())
        .resolve_merged_entity_input(entity_name) {
        Some(inp) =>
          if !checked_names.contains(inp.input_name) {
            checked_names.push(inp.input_name)
          }
        None =>
          storage.table_map(@kernel.Cap::mint()).merged_entity_inputs.each(fn(
            _k,
            inp,
          ) {
            if inp.physical_base_name == base_entity &&
              !checked_names.contains(inp.input_name) {
              checked_names.push(inp.input_name)
            }
          })
      }
    _ => ()
  }
  for hook in hooks {
    for cname in checked_names {
      if (hook.requires_full_old_record)(cname) {
        return @storage.UpdateOldRecordPolicy::FullSnapshot
      }
    }
  }
  for cname in checked_names {
    if full_map.contains(cname) {
      return @storage.UpdateOldRecordPolicy::FullSnapshot
    }
  }
  @storage.UpdateOldRecordPolicy::PlanDriven
}

///|
fn ComputationContext::update_old_record_policy(
  self : ComputationContext,
  entity_name : String,
) -> @storage.UpdateOldRecordPolicy {
  resolve_runtime_update_policy(
    self.storage,
    self.hooks,
    self.full_old_record_entities,
    entity_name,
  )
}

///|
fn ComputationContext::effective_old_record_policy(
  self : ComputationContext,
  requested : @storage.UpdateOldRecordPolicy,
) -> @storage.UpdateOldRecordPolicy {
  match requested {
    @storage.UpdateOldRecordPolicy::FullSnapshot =>
      @storage.UpdateOldRecordPolicy::FullSnapshot
    @storage.UpdateOldRecordPolicy::PlanDriven =>
      match self.full_old_record_entities {
        Some(m) if m.contains("*") =>
          @storage.UpdateOldRecordPolicy::FullSnapshot
        _ => @storage.UpdateOldRecordPolicy::PlanDriven
      }
  }
}

///|
/// Sets the durable timer `name` of the computation this context runs for, or
/// with `cancel` cancels it, through every registered
/// `RuntimeHook::on_schedule_timer` in the active transaction. Setting a timer
/// that is set already moves it. Raises `KeeperMissing` when no hook of the controller keeps timers.
///
/// A computation reaches its own timers only: the computation and the record
/// it is on come from its binding. `host_id` is the row of that record the
/// timer is for; `authorize_computation_write` says which computations give
/// one. Two timers of a computation on one row differ by `name`.
///
/// Once a hook of the application has given way to another task, everything else
/// asked of this context is refused until the hook ends. A hook that ends without
/// giving way, and an engine that was attached to the controller, are waited for.
pub async fn ComputationContext::schedule_timer(
  self : ComputationContext,
  host_id~ : String?,
  due_at_ms~ : Int64,
  name~ : String? = None,
  generation_fence~ : Int64 = 0L,
  payload_json~ : String? = None,
  cancel~ : Bool = false,
) -> Unit raise RuntimeError {
  let hosts : Array[@storage.RecordMutationEvent] = []
  let record = written => {
    self.report_write(written, [])
    if self.auto_created_host_events is Some(created) {
      created.append(hosts)
    }
  }
  errdefer self.undone_events.append(hosts)
  self.write(record, async fn(tx, written) raise RuntimeError {
    self.authorize_write(Timer(host_id~))
    guard self.active_owner is Some(owner) else { return }
    if self.hooks.timers_need_keeper {
      self.hooks.require_timer_keeper(owner.id)
    }
    let request = TimerScheduleRequest::new(
      computation_id=owner.id,
      trigger_key=@storage.ComputationTimer::{
        computation_id: owner.id,
        name,
        host_id,
      }.key(),
      record_name=owner.target.record_name(),
      record_id=timer_record_id(host_id),
      due_at_ms~,
      generation_fence~,
      payload_json~,
      cancel~,
    )
    // The hooks write inside this write, with turns of their own. What else is asked of this
    // context waits for a statement of the kernel, but not for code of the application that gives
    // way.
    for hook in self.hooks {
      let call = async fn(inside : ContextTx) raise RuntimeError {
        let ctx = {
          ..self,
          tx: inside,
          recorded_events: self.recorded_events.map(_ => written),
          auto_created_host_events: Some(hosts),
        }
        ctx.lend(@kernel.Cap::mint(), "hook", "on_schedule_timer", async fn(
          lent,
        ) raise RuntimeError {
          (hook.on_schedule_timer)(tx, lent, request)
        })
      }
      if hook.of_kernel {
        call(self.tx.inside())
      } else {
        self.tx.run_inside(call)
      }
    }
  })
}

///|
/// Raises `DerivedFieldWriteForbidden` unless `request` is one that
/// `schedule_timer` makes for the computation this context runs for. For a hook
/// that acts on requests, since its `on_schedule_timer` may be called with one
/// that never went through `schedule_timer`.
pub fn ComputationContext::require_own_timer(
  self : ComputationContext,
  request : TimerScheduleRequest,
) -> Unit raise RuntimeError {
  let host_id = match self.own_timer(request.trigger_key) {
    Some(timer) => timer.host_id
    None => raise forbidden_timer(request.record_name)
  }
  self.authorize_write(Timer(host_id~))
  guard self.active_owner is Some(owner) &&
    request.computation_id == owner.id &&
    request.record_name == owner.target.record_name() &&
    request.record_id == timer_record_id(host_id) else {
    raise forbidden_timer(request.record_name)
  }
}

///|
/// The `record_id` of the request for a timer on `host_id`.
fn timer_record_id(host_id : String?) -> String {
  host_id.unwrap_or("__global__")
}

///|
/// The timer a trigger key names, if it is one of the computation this context
/// runs for: tells a computation whether the timer behind a clock tick is its
/// own, and which.
pub fn ComputationContext::own_timer(
  self : ComputationContext,
  trigger_key : String,
) -> @storage.ComputationTimer? {
  match (@storage.ComputationTimer::from_key(trigger_key), self.active_owner) {
    (Some(timer), Some(owner)) if timer.computation_id == owner.id =>
      Some(timer)
    _ => None
  }
}

///|
/// Returns the active SQL dialect for this transaction.
pub fn ComputationContext::dialect(
  self : ComputationContext,
) -> @driver.Dialect {
  self.storage.dialect
}

///|
/// Returns the monotonically increasing transaction identifier for the active transaction.
pub fn ComputationContext::tx_id(self : ComputationContext) -> Int64 {
  self.tx.conn.tx_id()
}

///|
/// Returns the compiled `Schema` the kernel goes by: this very value, not a copy. Nothing in it
/// can be changed.
pub fn ComputationContext::schema(self : ComputationContext) -> @core.Schema {
  self.storage.schema
}

///|
/// The mapping the kernel writes by, for the computations of the kernel (`ERStorage::table_map`).
/// One of its own `EntityToTableMap::from_schema` makes from `schema()`.
pub fn ComputationContext::table_map(
  self : ComputationContext,
  _cap : @kernel.Cap,
) -> @storage.EntityToTableMap {
  self.storage.table_map(@kernel.Cap::mint())
}

///|
/// Reads a persisted global dictionary / global computation value inside the active transaction.
/// Raises `DerivedFieldWriteForbidden` for a key of the framework: the state a
/// computation keeps is read with `get_internal_state`, and only its own.
pub async fn ComputationContext::get_global_value(
  self : ComputationContext,
  key : String,
) -> @driver.SqlValue? raise RuntimeError {
  self.read(async fn(tx) raise RuntimeError {
    if key.has_prefix("__axiom_") {
      raise RuntimeError::DerivedFieldWriteForbidden(
        entity=real_dictionary_table_name,
        field=key,
      )
    }
    self.storage.get_global_value_in_tx(tx, key) catch {
      err => raise RuntimeError::Storage(err)
    }
  })
}

///|
/// Queries entity records inside the active transaction.
pub async fn ComputationContext::find_records(
  self : ComputationContext,
  entity_name : String,
  match_exp~ : @storage.MatchExp = @storage.MatchExp::All,
  query~ : @storage.AttributeQuery = @storage.AttributeQuery::All,
  modifier~ : @storage.Modifier? = None,
) -> Array[@storage.Record] raise RuntimeError {
  let match_exp = match_exp.detached()
  let query = query.detached()
  let modifier = modifier.map(@storage.Modifier::detached)
  let found = self.read(async fn(tx) raise RuntimeError {
    self.storage.find_in_tx(tx, entity_name, match_exp~, query~, modifier~) catch {
      err => raise RuntimeError::Storage(err)
    }
  })
  self.has_read(entity_name, found)
}

///|
/// Queries a single entity record inside the active transaction.
pub async fn ComputationContext::find_one(
  self : ComputationContext,
  entity_name : String,
  match_exp : @storage.MatchExp,
  query~ : @storage.AttributeQuery = @storage.AttributeQuery::All,
  modifier~ : @storage.Modifier? = None,
  for_update~ : Bool = false,
  lock_mode~ : @storage.RowLockMode? = None,
) -> @storage.Record? raise RuntimeError {
  let match_exp = match_exp.detached()
  let query = query.detached()
  let modifier = modifier.map(@storage.Modifier::detached)
  let found = self.read(async fn(tx) raise RuntimeError {
    self.storage.find_one_in_tx(
      tx,
      entity_name,
      match_exp,
      query~,
      modifier~,
      for_update~,
      lock_mode~,
    ) catch {
      err => raise RuntimeError::Storage(err)
    }
  })
  if found is Some(record) {
    ignore(self.has_read(entity_name, [record]))
  }
  found
}

///|
/// Queries relation links inside the active transaction.
pub async fn ComputationContext::find_relations(
  self : ComputationContext,
  relation_name : String,
  source_id~ : String? = None,
  target_id~ : String? = None,
) -> Array[@storage.Record] raise RuntimeError {
  let found = self.read(async fn(tx) raise RuntimeError {
    self.storage.find_relations_in_tx(tx, relation_name, source_id~, target_id~) catch {
      err => raise RuntimeError::Storage(err)
    }
  })
  self.has_read(relation_name, found)
}

///|
/// Queries a single join-table relation link by its `id` inside the active transaction.
pub async fn ComputationContext::find_relation_by_id(
  self : ComputationContext,
  relation_name : String,
  link_id : String,
) -> @storage.Record? raise RuntimeError {
  let found = self.read(async fn(tx) raise RuntimeError {
    self.storage.find_relation_by_id_in_tx(tx, relation_name, link_id) catch {
      err => raise RuntimeError::Storage(err)
    }
  })
  if found is Some(record) {
    ignore(self.has_read(relation_name, [record]))
  }
  found
}

///|
/// Finds the first join-table relation link matching all `(property, value)` equality pairs
/// inside the active transaction, optionally acquiring a `FOR UPDATE` row lock on PostgreSQL.
pub async fn ComputationContext::find_first_relation_by_fields_for_update(
  self : ComputationContext,
  relation_name : String,
  eq_fields : Array[(String, @driver.SqlValue)],
  lock_mode~ : @storage.RowLockMode? = Some(@storage.RowLockMode::ForUpdate),
  symmetric_endpoints~ : Bool = false,
) -> @storage.Record? raise RuntimeError {
  let eq_fields = eq_fields.copy()
  let found = self.read(async fn(tx) raise RuntimeError {
    self.storage.find_first_relation_by_fields_in_tx(
      tx,
      relation_name,
      eq_fields,
      lock_mode~,
      symmetric_endpoints~,
    ) catch {
      err => raise RuntimeError::Storage(err)
    }
  })
  if found is Some(record) {
    ignore(self.has_read(relation_name, [record]))
  }
  found
}

///|
/// The key of a piece of state of the computation this context runs for. Every
/// access to state goes through here: what a computation names is `slot`, and
/// whose state it is follows from its binding.
fn ComputationContext::own_state_key(
  self : ComputationContext,
  slot : @storage.InternalStateSlot,
) -> String raise RuntimeError {
  let family = slot.family()
  self.authorize_write(InternalState(family~))
  guard state_namespace_owner(self.storage.schema, self.active_owner, family)
    is Some(owner) else {
    raise forbidden_state(family)
  }
  @storage.internal_state_key(owner, slot)
}

///|
/// Reads a piece of state the computation this context runs for keeps.
pub async fn ComputationContext::get_internal_state(
  self : ComputationContext,
  slot : @storage.InternalStateSlot,
) -> @driver.SqlValue? raise RuntimeError {
  self.read(async fn(tx) raise RuntimeError {
    let key = self.own_state_key(slot)
    self.storage.get_global_value_in_tx(tx, key) catch {
      err => raise RuntimeError::Storage(err)
    }
  })
}

///|
/// Reads a piece of state the computation this context runs for keeps, and on
/// PostgreSQL holds an exclusive row lock on it until the transaction ends. A
/// piece that does not exist yet is locked too, so that transactions creating
/// it run one after the other.
pub async fn ComputationContext::lock_internal_state(
  self : ComputationContext,
  slot : @storage.InternalStateSlot,
) -> @driver.SqlValue? raise RuntimeError {
  self.write(_ => (), async fn(tx, _) raise RuntimeError {
    let key = self.own_state_key(slot)
    self.storage.lock_global_key_in_tx(@kernel.Cap::mint(), tx, key) catch {
      err => raise RuntimeError::Storage(err)
    }
  })
}

///|
/// Writes a piece of state the computation this context runs for keeps.
pub async fn ComputationContext::set_internal_state(
  self : ComputationContext,
  _cap : @kernel.Cap,
  slot : @storage.InternalStateSlot,
  value : @driver.SqlValue,
) -> Unit raise RuntimeError {
  self.write(_ => (), async fn(tx, _) raise RuntimeError {
    let key = self.own_state_key(slot)
    self.storage.set_global_value_in_tx(@kernel.Cap::mint(), tx, key, value) catch {
      err => raise RuntimeError::Storage(err)
    }
  })
}

///|
/// Writes `next` to a piece of state the computation this context runs for
/// keeps, if it is `expected` now; says whether it was. A piece that does not
/// exist, or is null, counts as `default_value`.
pub async fn ComputationContext::atomic_compare_and_set_internal_state(
  self : ComputationContext,
  slot : @storage.InternalStateSlot,
  expected : @driver.SqlValue,
  next : @driver.SqlValue,
  default_value~ : @driver.SqlValue? = None,
) -> Bool raise RuntimeError {
  self.write(_ => (), async fn(tx, _) raise RuntimeError {
    let key = self.own_state_key(slot)
    self.storage.atomic_compare_and_set_global_in_tx(
      @kernel.Cap::mint(),
      tx,
      key,
      expected,
      next,
      default_value~,
    ) catch {
      err => raise RuntimeError::Storage(err)
    }
  })
}

///|
/// Adds `delta` to a piece of state the computation this context runs for
/// keeps, a number that starts at zero, and gives the sum.
pub async fn ComputationContext::atomic_increment_internal_state(
  self : ComputationContext,
  slot : @storage.InternalStateSlot,
  delta : @driver.SqlValue,
) -> @driver.SqlValue raise RuntimeError {
  self.write(_ => (), async fn(tx, _) raise RuntimeError {
    let key = self.own_state_key(slot)
    self.storage.atomic_increment_global_in_tx(
      @kernel.Cap::mint(),
      tx,
      key,
      delta,
    ) catch {
      err => raise RuntimeError::Storage(err)
    }
  })
}

///|
/// The sequence whose binding this context runs for, as the schema declares
/// it; `None` when it runs for no computation or another one.
pub fn ComputationContext::declared_sequence(
  self : ComputationContext,
) -> @core.ScopedSequenceSpec? {
  self.active_owner.bind(fn(owner) {
    sequence_of_owner(self.storage.schema, owner)
  })
}

///|
/// Writes the owned `Global(key)` dictionary entry inside the active transaction.
/// The active owner must be `Global(key)`, and the write one that
/// `authorize_computation_write` allows it. A change propagates like that of a
/// value the computation returns; the value the entry has already writes and
/// propagates nothing.
pub async fn ComputationContext::set_owned_global_value(
  self : ComputationContext,
  key : String,
  value : @driver.SqlValue,
) -> Unit raise RuntimeError {
  let record = written => self.report_write(written, [])
  self.write(record, async fn(tx, written) raise RuntimeError {
    self.authorize_write(GlobalValue(key~))
    let change = self.storage.change_global_value_in_tx(
      @kernel.Cap::mint(),
      tx,
      key,
      value,
    ) catch {
      err => raise RuntimeError::Storage(err)
    }
    if change is Some(event) {
      written.push(event)
    }
  })
}

///|
/// Creates a record in a derived entity owned by the active computation scope.
/// The active owner must be `Entity(entity_name)`, and the write one that
/// `authorize_computation_write` allows it.
pub async fn ComputationContext::create_owned_entity(
  self : ComputationContext,
  entity_name : String,
  fields : Map[String, @driver.SqlValue],
  emitted : Array[@storage.RecordMutationEvent],
) -> @storage.Record raise RuntimeError {
  let fields = fields.copy()
  let record = written => self.report_write(written, emitted)
  self.write(record, async fn(tx, written) raise RuntimeError {
    self.authorize_write(
      EntityRows(entity=entity_name, columns=given_columns(fields)),
    )
    let deletes = settle_deletion(self.storage, entity_name, fields)
    let row = insert_entity_row_in_tx(
      self.storage,
      tx,
      entity_name,
      fields,
      written,
      self.now_ms,
    )
    if deletes && row.id() is Some(id) {
      delete_written_row_in_tx(self.storage, tx, entity_name, id, written)
    }
    row
  })
}

///|
/// Takes out of `fields` the values given for sequence columns of
/// `record_name`. The number of a row is settled when the row is created, so
/// these are part of a new row only; for a row that exists they are compared
/// (`require_settled_values`) and never written.
fn ComputationContext::take_settled_values(
  self : ComputationContext,
  record_name : String,
  fields : Map[String, @driver.SqlValue],
) -> Map[String, @driver.SqlValue] {
  let settled : Map[String, @driver.SqlValue] = Map([])
  for column in given_columns(fields) {
    if self.storage.schema.accepts_manual_value(record_name, column) &&
      fields.get(column) is Some(value) {
      settled[column] = value
      fields.remove(column)
    }
  }
  settled
}

///|
/// Raises `DerivedFieldWriteForbidden` when one of `rows`, which exist already,
/// has another number than `settled` gives for it.
fn require_settled_values(
  record_name : String,
  rows : Array[@storage.Record],
  settled : Map[String, @driver.SqlValue],
) -> Unit raise RuntimeError {
  for row in rows {
    for column, given in settled {
      let same = match (row.get(column), given) {
        (Some(Int(has)), Float(value)) | (Some(Float(value)), Int(has)) =>
          has.to_double() == value
        (Some(has), given) => has == given
        (None, given) => given.is_null()
      }
      if !same {
        raise RuntimeError::DerivedFieldWriteForbidden(
          entity=record_name,
          field=column,
        )
      }
    }
  }
}

///|
/// Updates records in a derived entity owned by the active computation scope.
/// The active owner must be `Entity(entity_name)`, and the write one that
/// `authorize_computation_write` allows it. `patch` may repeat the number a
/// sequence column of the rows has, and may not change it.
pub async fn ComputationContext::update_owned_entity(
  self : ComputationContext,
  entity_name : String,
  match_exp : @storage.MatchExp,
  patch : Map[String, @driver.SqlValue],
  emitted : Array[@storage.RecordMutationEvent],
  old_record_policy~ : @storage.UpdateOldRecordPolicy = @storage.UpdateOldRecordPolicy::PlanDriven,
) -> Array[@storage.Record] raise RuntimeError {
  let match_exp = match_exp.detached()
  let patch = patch.copy()
  let record = written => self.report_write(written, emitted)
  self.write(record, async fn(tx, written) raise RuntimeError {
    self.authorize_write(
      EntityRows(entity=entity_name, columns=given_columns(patch)),
    )
    let settled = self.take_settled_values(entity_name, patch)
    if !settled.is_empty() {
      let rows = self.storage.find_in_tx(tx, entity_name, match_exp~) catch {
        err => raise RuntimeError::Storage(err)
      }
      require_settled_values(entity_name, rows, settled)
      if patch.is_empty() {
        return rows
      }
    }
    if settle_deletion(self.storage, entity_name, patch) {
      return self.storage.delete_in_tx(
        @kernel.Cap::mint(),
        tx,
        entity_name,
        match_exp,
        written,
      ) catch {
        err => raise RuntimeError::Storage(err)
      }
    }
    let rows = self.storage.update_in_tx(
      @kernel.Cap::mint(),
      tx,
      entity_name,
      match_exp,
      patch,
      written,
      old_record_policy=self.effective_old_record_policy(old_record_policy),
    ) catch {
      err => raise RuntimeError::Storage(err)
    }
    // Rows that came to match after they were compared.
    require_settled_values(entity_name, rows, settled)
    rows
  })
}

///|
/// Upserts a record by natural key in a derived entity owned by the active computation scope.
/// The active owner must be `Entity(entity_name)`, and the write one that
/// `authorize_computation_write` allows it. A number given for a sequence
/// column is that of a new row; for a row that exists it may repeat the number
/// the row has, and may not change it.
pub async fn ComputationContext::upsert_owned_entity_by_key(
  self : ComputationContext,
  entity_name : String,
  key_properties : Array[String],
  fields : Map[String, @driver.SqlValue],
  emitted : Array[@storage.RecordMutationEvent],
) -> @storage.UpsertOutcome raise RuntimeError {
  let fields = fields.copy()
  let key_properties = key_properties.copy()
  let record = written => self.report_write(written, emitted)
  self.write(record, async fn(tx, written) raise RuntimeError {
    self.authorize_write(
      EntityRows(
        entity=entity_name,
        columns=key_properties + given_columns(fields),
      ),
    )
    let deletes = settle_deletion(self.storage, entity_name, fields)
    // A sequence column that is part of the key is found by, not written.
    let settled = self.take_settled_values(entity_name, fields)
    for column in key_properties {
      if settled.get(column) is Some(value) {
        fields[column] = value
        settled.remove(column)
      }
    }
    if !settled.is_empty() {
      let mut by_key = @storage.MatchExp::All
      for i, column in key_properties {
        let is_key = @storage.MatchExp::Eq(
          column,
          fields.get(column).unwrap_or(@driver.SqlValue::Null),
        )
        by_key = if i == 0 {
          is_key
        } else {
          @storage.MatchExp::And(by_key, is_key)
        }
      }
      if !key_properties.is_empty() {
        let rows = self.storage.find_in_tx(tx, entity_name, match_exp=by_key) catch {
          err => raise RuntimeError::Storage(err)
        }
        require_settled_values(entity_name, rows, settled)
      }
    }
    let outcome = upsert_entity_row_by_key_in_tx(
      self.storage,
      tx,
      entity_name,
      key_properties,
      fields,
      written,
      self.now_ms,
      new_row_only=settled,
    )
    match outcome {
      Inserted(_) => ()
      // A row another transaction created after the comparison.
      Updated(row) | Unchanged(row) =>
        require_settled_values(entity_name, [row], settled)
    }
    if deletes {
      let Inserted(row) | Updated(row) | Unchanged(row) = outcome
      if row.id() is Some(id) {
        delete_written_row_in_tx(self.storage, tx, entity_name, id, written)
      }
    }
    outcome
  })
}

///|
/// Deletes records from a derived entity owned by the active computation scope.
/// The active owner must be `Entity(entity_name)`, and the write one that
/// `authorize_computation_write` allows it.
pub async fn ComputationContext::delete_owned_entity(
  self : ComputationContext,
  entity_name : String,
  match_exp : @storage.MatchExp,
  emitted : Array[@storage.RecordMutationEvent],
) -> Array[@storage.Record] raise RuntimeError {
  let match_exp = match_exp.detached()
  let record = written => self.report_write(written, emitted)
  self.write(record, async fn(tx, written) raise RuntimeError {
    self.authorize_write(EntityRows(entity=entity_name, columns=[]))
    self.storage.delete_in_tx(
      @kernel.Cap::mint(),
      tx,
      entity_name,
      match_exp,
      written,
    ) catch {
      err => raise RuntimeError::Storage(err)
    }
  })
}

///|
/// Creates a link in a derived relation owned by the active computation scope.
/// The active owner must be `Relation(relation_name)`, and the write one that
/// `authorize_computation_write` allows it.
pub async fn ComputationContext::create_owned_relation(
  self : ComputationContext,
  relation_name : String,
  source_id : String,
  target_id : String,
  emitted : Array[@storage.RecordMutationEvent],
  properties~ : Map[String, @driver.SqlValue] = Map([]),
) -> @storage.Record raise RuntimeError {
  let properties = properties.copy()
  let record = written => self.report_write(written, emitted)
  self.write(record, async fn(tx, written) raise RuntimeError {
    self.authorize_write(
      RelationLinks(relation=relation_name, columns=given_columns(properties)),
    )
    let deletes = settle_deletion(self.storage, relation_name, properties)
    let link = insert_relation_link_in_tx(
      self.storage,
      tx,
      relation_name,
      source_id,
      target_id,
      properties,
      written,
      self.now_ms,
    )
    if deletes && link.id() is Some(id) {
      delete_written_row_in_tx(self.storage, tx, relation_name, id, written)
    }
    link
  })
}

///|
/// Updates a join-table link by `id` in a derived relation owned by the active computation scope.
/// The active owner must be `Relation(relation_name)`, and the write one that
/// `authorize_computation_write` allows it. `patch` may repeat the number a
/// sequence column of the link has, and may not change it.
pub async fn ComputationContext::update_owned_relation_by_id(
  self : ComputationContext,
  relation_name : String,
  link_id : String,
  patch : Map[String, @driver.SqlValue],
  emitted : Array[@storage.RecordMutationEvent],
) -> @storage.Record raise RuntimeError {
  let patch = patch.copy()
  let record = written => self.report_write(written, emitted)
  self.write(record, async fn(tx, written) raise RuntimeError {
    self.authorize_write(
      RelationLinks(relation=relation_name, columns=given_columns(patch)),
    )
    let settled = self.take_settled_values(relation_name, patch)
    if !settled.is_empty() {
      let link = self.storage.find_relation_by_id_in_tx(
        tx, relation_name, link_id,
      ) catch {
        err => raise RuntimeError::Storage(err)
      }
      if link is Some(link) {
        require_settled_values(relation_name, [link], settled)
        if patch.is_empty() {
          return link
        }
      }
    }
    if settle_deletion(self.storage, relation_name, patch) {
      let link = self.storage.find_relation_by_id_in_tx(
        tx, relation_name, link_id,
      ) catch {
        err => raise RuntimeError::Storage(err)
      }
      if link is Some(link) {
        let _ = hard_delete_host_in_tx(
          self.storage,
          tx,
          relation_name,
          link_id,
          written,
        )
        return link
      }
    }
    self.storage.update_relation_by_id_in_tx(
      @kernel.Cap::mint(),
      tx,
      relation_name,
      link_id,
      patch,
      written,
    ) catch {
      err => raise RuntimeError::Storage(err)
    }
  })
}

///|
/// Deletes a link in a derived relation owned by the active computation scope.
/// The active owner must be `Relation(relation_name)`, and the write one that
/// `authorize_computation_write` allows it.
pub async fn ComputationContext::delete_owned_relation(
  self : ComputationContext,
  relation_name : String,
  source_id : String,
  target_id : String,
  emitted : Array[@storage.RecordMutationEvent],
) -> Array[@storage.Record] raise RuntimeError {
  let record = written => self.report_write(written, emitted)
  self.write(record, async fn(tx, written) raise RuntimeError {
    self.authorize_write(RelationLinks(relation=relation_name, columns=[]))
    self.storage.delete_relation_in_tx(
      @kernel.Cap::mint(),
      tx,
      relation_name,
      source_id,
      target_id,
      written,
    ) catch {
      err => raise RuntimeError::Storage(err)
    }
  })
}

///|
/// Ensures that `host_entity` has a row with the values `fields` gives for
/// `key_properties`, for a grouped aggregate on a property of that entity whose
/// binding declares `auto_create_host = true`. The key and the fields are the
/// host columns of the binding's `KeyEquiJoin`; anything else is refused
/// (`authorize_computation_write`). Events of a new row go to the active
/// scheduler's propagation buffer. Returns the row and whether this call
/// inserted it.
pub async fn ComputationContext::ensure_group_host_by_key(
  self : ComputationContext,
  _cap : @kernel.Cap,
  host_entity : String,
  key_properties : Array[String],
  fields : Map[String, @driver.SqlValue],
) -> (@storage.Record, Bool) raise RuntimeError {
  let key_properties = key_properties.copy()
  let fields = fields.copy()
  let record = written => {
    if self.auto_created_host_events is Some(created) {
      created.append(detached_events(written))
    }
  }
  self.write(record, async fn(tx, written) raise RuntimeError {
    self.authorize_write(
      GroupHost(
        entity=host_entity,
        key_columns=key_properties,
        columns=given_columns(fields),
      ),
    )
    ensure_entity_row_by_key_in_tx(
      self.storage,
      tx,
      host_entity,
      key_properties,
      fields,
      written,
      self.now_ms,
    )
  })
}

///|
/// Updates a single derived property on an entity or join-table relation row owned by
/// the active `Property` or `Properties` computation scope.
pub async fn ComputationContext::update_owned_property(
  self : ComputationContext,
  record_name : String,
  record_id : String,
  property : String,
  value : @driver.SqlValue,
  emitted : Array[@storage.RecordMutationEvent],
) -> Unit raise RuntimeError {
  let patch : Map[String, @driver.SqlValue] = Map([])
  patch.set(property, value)
  let record = written => self.report_write(written, emitted)
  self.write(record, async fn(tx, written) raise RuntimeError {
    self.authorize_write(RecordColumns(record=record_name, columns=[property]))
    if settle_deletion(self.storage, record_name, patch) {
      let _ = hard_delete_host_in_tx(
        self.storage,
        tx,
        record_name,
        record_id,
        written,
      )
      return
    }
    if self.storage
      .table_map(@kernel.Cap::mint())
      .is_relation_or_relation_view(record_name) {
      let link = self.storage.find_relation_by_id_in_tx(
        tx, record_name, record_id,
      ) catch {
        err => raise RuntimeError::Storage(err)
      }
      // A link that is gone, with a value before this one perhaps, has nothing to write to;
      // as for an entity.
      guard link is Some(_) else { return }
      let _ = self.storage.update_relation_by_id_in_tx(
        @kernel.Cap::mint(),
        tx,
        record_name,
        record_id,
        patch,
        written,
      ) catch {
        err => raise RuntimeError::Storage(err)
      }
    } else {
      let _ = self.storage.update_in_tx(
        @kernel.Cap::mint(),
        tx,
        record_name,
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(record_id)),
        patch,
        written,
        old_record_policy=self.update_old_record_policy(record_name),
      ) catch {
        err => raise RuntimeError::Storage(err)
      }
    }
  })
}

///|
/// Applies an atomic SQL additive delta on properties owned by the active computation scope.
pub async fn ComputationContext::atomic_delta_owned(
  self : ComputationContext,
  entity_name : String,
  record_id : String,
  deltas : Map[String, @driver.SqlValue],
  emitted : Array[@storage.RecordMutationEvent],
  old_record_policy~ : @storage.UpdateOldRecordPolicy = @storage.UpdateOldRecordPolicy::PlanDriven,
) -> Array[@storage.Record] raise RuntimeError {
  let deltas = deltas.copy()
  let record = written => self.report_write(written, emitted)
  self.write(record, async fn(tx, written) raise RuntimeError {
    self.authorize_write(
      RecordColumns(record=entity_name, columns=given_columns(deltas)),
    )
    let rows = self.storage.atomic_delta_in_tx(
      @kernel.Cap::mint(),
      tx,
      entity_name,
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(record_id)),
      deltas,
      written,
      old_record_policy=self.effective_old_record_policy(old_record_policy),
    ) catch {
      err => raise RuntimeError::Storage(err)
    }
    if deltas.contains(@core.hard_deletion_property_name) {
      for row in rows {
        if deletes_row(entity_name, row.fields) {
          delete_written_row_in_tx(
            self.storage,
            tx,
            entity_name,
            record_id,
            written,
          )
        }
      }
    }
    rows
  })
}

///|
/// Performs a database-level conditional compare-and-set update on an entity row for
/// properties owned by the active computation scope.
pub async fn ComputationContext::compare_and_set_owned(
  self : ComputationContext,
  entity_name : String,
  record_id : String,
  patch : Map[String, @driver.SqlValue],
  emitted : Array[@storage.RecordMutationEvent],
  expected_state~ : (String, @driver.SqlValue)? = None,
  expected_version~ : (String, @driver.SqlValue)? = None,
  expected_fence~ : (String, @driver.SqlValue)? = None,
  old_record_policy~ : @storage.UpdateOldRecordPolicy = @storage.UpdateOldRecordPolicy::PlanDriven,
) -> @storage.CasUpdateOutcome raise RuntimeError {
  let patch = patch.copy()
  let record = written => self.report_write(written, emitted)
  self.write(record, async fn(tx, written) raise RuntimeError {
    self.authorize_write(
      RecordColumns(record=entity_name, columns=given_columns(patch)),
    )
    let deletes = settle_deletion(self.storage, entity_name, patch)
    let outcome = self.storage.compare_and_set_record_in_tx(
      @kernel.Cap::mint(),
      tx,
      entity_name,
      record_id,
      patch,
      written,
      expected_state~,
      expected_version~,
      expected_fence~,
      old_record_policy=self.effective_old_record_policy(old_record_policy),
    ) catch {
      err => raise RuntimeError::Storage(err)
    }
    if outcome is Applied(_) && deletes {
      delete_written_row_in_tx(
        self.storage,
        tx,
        entity_name,
        record_id,
        written,
      )
    }
    outcome
  })
}

///|
/// Performs a database-level conditional compare-and-set update on a join-table relation row
/// for properties owned by the active computation scope.
pub async fn ComputationContext::compare_and_set_relation_owned(
  self : ComputationContext,
  relation_name : String,
  link_id : String,
  patch : Map[String, @driver.SqlValue],
  emitted : Array[@storage.RecordMutationEvent],
  expected_state~ : (String, @driver.SqlValue)? = None,
  expected_version~ : (String, @driver.SqlValue)? = None,
  expected_fence~ : (String, @driver.SqlValue)? = None,
) -> @storage.CasUpdateOutcome raise RuntimeError {
  let patch = patch.copy()
  let record = written => self.report_write(written, emitted)
  self.write(record, async fn(tx, written) raise RuntimeError {
    self.authorize_write(
      RecordColumns(record=relation_name, columns=given_columns(patch)),
    )
    let deletes = settle_deletion(self.storage, relation_name, patch)
    let outcome = self.storage.compare_and_set_relation_in_tx(
      @kernel.Cap::mint(),
      tx,
      relation_name,
      link_id,
      patch,
      written,
      expected_state~,
      expected_version~,
      expected_fence~,
    ) catch {
      err => raise RuntimeError::Storage(err)
    }
    if outcome is Applied(_) && deletes {
      delete_written_row_in_tx(
        self.storage,
        tx,
        relation_name,
        link_id,
        written,
      )
    }
    outcome
  })
}

///|
/// Advances the declared `attempt_fence_property` of a compiled `ExternalProcessSpec`
/// inside a Phase 1 `RuntimeHook` context. Rejects calls from computation handle scopes
/// or undeclared process names with `DerivedFieldWriteForbidden`.
pub async fn ComputationContext::advance_external_process_fence(
  self : ComputationContext,
  _cap : @kernel.Cap,
  process_name : String,
  record_id : String,
  next_fence : Int64,
  emitted : Array[@storage.RecordMutationEvent],
) -> Array[@storage.Record] raise RuntimeError {
  let record = written => self.report_write(written, emitted)
  self.write(record, async fn(tx, written) raise RuntimeError {
    if !self.allow_external_process_fence {
      raise RuntimeError::DerivedFieldWriteForbidden(
        entity=process_name,
        field="attempt_fence",
      )
    }
    let mut matched_proc : @core.ExternalProcessSpec? = None
    for proc in self.storage.schema.external_processes {
      if proc.name == process_name {
        matched_proc = Some(proc)
        break
      }
    }
    let proc = match matched_proc {
      Some(p) => p
      None =>
        raise RuntimeError::DerivedFieldWriteForbidden(
          entity=process_name,
          field="attempt_fence",
        )
    }
    self.authorize_write(
      ProcessFence(process=process_name, entity=proc.host_entity, columns=[
        proc.attempt_fence_property,
      ]),
    )
    self.storage.update_in_tx(
      @kernel.Cap::mint(),
      tx,
      proc.host_entity,
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(record_id)),
      Map([(proc.attempt_fence_property, @driver.SqlValue::Int(next_fence))]),
      written,
      old_record_policy=self.effective_old_record_policy(
        @storage.UpdateOldRecordPolicy::PlanDriven,
      ),
    ) catch {
      err => raise RuntimeError::Storage(err)
    }
  })
}

///|
/// Counts records matching `match_exp` inside the active transaction.
pub async fn ComputationContext::count(
  self : ComputationContext,
  entity_name : String,
  match_exp~ : @storage.MatchExp = @storage.MatchExp::All,
) -> Int64 raise RuntimeError {
  let match_exp = match_exp.detached()
  self.read(async fn(tx) raise RuntimeError {
    self.storage.count_in_tx(tx, entity_name, match_exp~) catch {
      err => raise RuntimeError::Storage(err)
    }
  })
}

///|
/// Runs a parameterized SQL `GROUP BY` / aggregate query inside the active transaction.
pub async fn ComputationContext::aggregate(
  self : ComputationContext,
  entity_name : String,
  request : @storage.AggregateRequest,
) -> Array[@storage.AggregateRow] raise RuntimeError {
  let request = request.detached()
  let rows = self.read(async fn(tx) raise RuntimeError {
    self.storage.aggregate_in_tx(tx, entity_name, request) catch {
      err => raise RuntimeError::Storage(err)
    }
  })
  self.has_grouped(entity_name, request, rows)
  rows
}

///|
/// Runs a paginated SQL query inside the active transaction.
pub async fn ComputationContext::find_page(
  self : ComputationContext,
  entity_name : String,
  match_exp~ : @storage.MatchExp = @storage.MatchExp::All,
  query~ : @storage.AttributeQuery = @storage.AttributeQuery::All,
  order_by~ : Array[@storage.OrderBy] = [],
  page~ : @storage.PageRequest,
  include_total~ : Bool = false,
) -> @storage.PageResult raise RuntimeError {
  let match_exp = match_exp.detached()
  let query = query.detached()
  let order_by = order_by.map(@storage.OrderBy::detached)
  let page = self.read(async fn(tx) raise RuntimeError {
    self.storage.find_page_in_tx(
      tx,
      entity_name,
      match_exp~,
      query~,
      order_by~,
      page~,
      include_total~,
    ) catch {
      err => raise RuntimeError::Storage(err)
    }
  })
  ignore(self.has_read(entity_name, page.items))
  page
}

///|
/// Pluggable computation handle protocol implemented by `src/computations`
/// and cross-transaction asynchronous computation adapters.
pub(open) trait ComputationHandle {
  fn id(Self) -> String
  fn target(Self) -> ComputationTarget
  fn kind(Self) -> ComputationKind
  fn data_dep_sources(Self) -> Array[String]
  fn event_dep_sources(Self) -> Array[String]
  fn event_interaction_names(Self) -> Array[String] = _
  fn watched_fields_for_source(Self, String) -> Array[String] = _
  /// The work this computation is known, before it runs, to leave to a hook of the controller.
  /// `Controller::setup` raises `KeeperMissing` when no hook keeps it. `None` promises nothing:
  /// what the computation leaves when it runs is checked then.
  fn needs_keeper(Self) -> KeptWork? = _
  /// What the computation is known, before it runs, to compute by and not to have. Whoever writes
  /// refuses with `HandlersMissing` when there is any.
  fn missing_callbacks(Self) -> Array[MissingHandler] = _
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
  /// Offers all pending events of a data-based computation at once. `true`:
  /// the computation has processed them. `false`: the scheduler goes on to
  /// deliver them one by one. The writes made through the context are
  /// propagated in both cases.
  async fn compute_batch_incremental(
    Self,
    ComputationContext,
    Array[@storage.RecordMutationEvent],
    Map[String, Bool],
  ) -> Bool raise RuntimeError = _
  /// Whether the events that created rows are applied before the rows created
  /// without a value are given one, and not after. For an event-based computation
  /// that gives values the writers of other rows may have given already.
  /// `take_in_rows` is then called with the rows no such event tells of.
  fn applies_creations_first(Self) -> Bool = _
  /// Tells the computation of rows of its target that have a value already.
  /// `Controller::setup` and a migration do, of all such rows, in parts, before
  /// the first row without a value is given one. A dispatch does of a row another
  /// computation has made the host of.
  async fn take_in_rows(Self, ComputationContext, Array[@storage.Record]) -> Unit raise RuntimeError = _
  async fn apply_event(
    Self,
    ComputationContext,
    @storage.RecordMutationEvent,
    String?,
    @driver.SqlValue?,
  ) -> ComputationOutput raise RuntimeError
}

///|
impl ComputationHandle with fn event_interaction_names(_self) {
  []
}

///|
impl ComputationHandle with fn watched_fields_for_source(_self, _source_record) {
  []
}

///|
impl ComputationHandle with fn needs_keeper(_self) {
  None
}

///|
impl ComputationHandle with fn missing_callbacks(_self) {
  []
}

///|
impl ComputationHandle with fn compute_batch_incremental(
  _self,
  _ctx,
  _events,
  _skip_hosts,
) {
  false
}

///|
impl ComputationHandle with fn applies_creations_first(_self) {
  false
}

///|
impl ComputationHandle with fn take_in_rows(_self, _ctx, _rows) {
  ()
}

///|
/// Factory closure constructing a `&ComputationHandle` from a declarative `@core.ComputationSpec`.
pub type ComputationBuilder = (String, ComputationTarget, @core.ComputationSpec) -> &ComputationHandle raise RuntimeError

///|
/// Binding-aware factory closure constructing a `&ComputationHandle` from a full
/// normalized `@core.ComputationBinding` (exposing `join_key`, `version`, `module_name`, etc.).
/// Registered via `ComputationRegistry::register_binding_factory` and prioritized over
/// legacy `ComputationBuilder` factories.
pub type ComputationBindingBuilder = (
  String,
  ComputationTarget,
  @core.ComputationBinding,
) -> &ComputationHandle raise RuntimeError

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
/// Makes, from the schema computations are resolved for, the builder of their handles.
pub type SchemaComputationFactory = (@core.Schema) -> ComputationBindingBuilder raise RuntimeError

///|
/// The builders the schema factories of a registry make for one schema, each made once.
priv struct BoundFactories {
  schema : @core.Schema
  builders : Map[Int32, ComputationBindingBuilder]
}

///|
fn BoundFactories::to(schema : @core.Schema) -> BoundFactories {
  { schema, builders: Map([]), }
}

///|
/// Pluggable per-controller registry mapping declarative `@core.ComputationSpec`
/// and `@core.ComputationBinding` operators to concrete `&ComputationHandle` factories
/// plus directly registered handles.
pub struct ComputationRegistry {
  priv factories : Map[String, ComputationBuilder]
  priv custom_factories : Map[String, ComputationBuilder]
  priv binding_factories : Map[String, ComputationBindingBuilder]
  priv custom_binding_factories : Map[String, ComputationBindingBuilder]
  // By operator kind, the place in `schema_factories` of the one that serves it.
  priv schema_factory_of : Map[String, Int32]
  priv schema_factories : Array[SchemaComputationFactory]
  priv handles : Array[&ComputationHandle]
  // Parallel to `handles`: true for a handle offered through
  // `register_declared_handle`, which is checked against the schema and pinned
  // when handles are resolved.
  priv needs_declaration : Array[Bool]
}

///|
pub fn ComputationRegistry::new() -> ComputationRegistry {
  {
    factories: Map([]),
    custom_factories: Map([]),
    binding_factories: Map([]),
    custom_binding_factories: Map([]),
    schema_factory_of: Map([]),
    schema_factories: [],
    handles: [],
    needs_declaration: [],
  }
}

///|
/// Registers a factory builder for an operator kind (e.g. `"Count"`, `"StateMachine"`,
/// `"Min"`, `"Max"`, `"LatestBy"`, `"Lookup"`, `"KeyedProjection"`, `"RecordStateMachine"`).
pub fn ComputationRegistry::register_factory(
  self : ComputationRegistry,
  kind_key : String,
  factory : ComputationBuilder,
) -> Unit {
  self.schema_factory_of.remove(kind_key)
  self.binding_factories.remove(kind_key)
  self.factories.set(kind_key, factory)
}

///|
/// Registers a binding-aware factory builder for an operator kind. Takes precedence
/// over `register_factory` when resolving `schema.resolved_bindings()`, giving operators
/// direct access to `binding.join_key`, `binding.version`, and binding metadata.
pub fn ComputationRegistry::register_binding_factory(
  self : ComputationRegistry,
  kind_key : String,
  factory : ComputationBindingBuilder,
) -> Unit {
  self.schema_factory_of.remove(kind_key)
  self.binding_factories.set(kind_key, factory)
}

///|
/// Registers one factory for the operator kinds, in place of what they had. It is given the
/// schema of the controller the computations are resolved for, so what it builds goes by the
/// tables and types of that schema and of no other.
pub fn ComputationRegistry::register_schema_factory(
  self : ComputationRegistry,
  kind_keys : ArrayView[String],
  factory : SchemaComputationFactory,
) -> Unit {
  let at = self.schema_factories.length()
  self.schema_factories.push(factory)
  for key in kind_keys {
    self.binding_factories.remove(key)
    self.factories.remove(key)
    self.schema_factory_of.set(key, at)
  }
}

///|
/// The builder for an operator kind: what was registered last of a binding-aware factory and a
/// schema factory.
fn ComputationRegistry::binding_builder(
  self : ComputationRegistry,
  kind_key : String,
  bound : BoundFactories,
) -> ComputationBindingBuilder? raise RuntimeError {
  match self.schema_factory_of.get(kind_key) {
    None => self.binding_factories.get(kind_key)
    Some(at) =>
      match bound.builders.get(at) {
        Some(builder) => Some(builder)
        None => {
          let builder = self.schema_factories[at](bound.schema)
          bound.builders.set(at, builder)
          Some(builder)
        }
      }
  }
}

///|
/// Registers a factory builder for a named `@core.ComputationSpec::Custom` operator.
pub fn ComputationRegistry::register_custom_factory(
  self : ComputationRegistry,
  custom_name : String,
  factory : ComputationBuilder,
) -> Unit {
  self.custom_binding_factories.remove(custom_name)
  self.custom_factories.set(custom_name, factory)
}

///|
/// Registers a binding-aware factory builder for a named `@core.ComputationSpec::Custom` operator.
/// Takes precedence over `register_custom_factory`.
pub fn ComputationRegistry::register_custom_binding_factory(
  self : ComputationRegistry,
  custom_name : String,
  factory : ComputationBindingBuilder,
) -> Unit {
  self.custom_binding_factories.set(custom_name, factory)
}

///|
/// Directly registers a pre-constructed computation handle instance. It needs
/// no schema binding, so this entry requires the kernel capability. On a target
/// the schema declares a computation for, the handle stands for that computation
/// and has its id.
pub fn ComputationRegistry::register_handle(
  self : ComputationRegistry,
  _cap : @kernel.Cap,
  handle : &ComputationHandle,
) -> Unit {
  self.handles.push(handle)
  self.needs_declaration.push(false)
}

///|
/// The computation, as the schema declares it, of the asynchronous computation
/// binding whose target has exactly this canonical key.
pub fn declared_async_computation(
  schema : @core.Schema,
  target_key : String,
) -> ComputationOwner? {
  for binding in schema.resolved_bindings() {
    if binding.target.canonical_key() == target_key &&
      binding.spec.async_config() is Some(_) {
      return Some(ComputationOwner::of_binding(binding))
    }
  }
  None
}

///|
/// Offers an application-built handle for a computation the schema declares as
/// asynchronous. Nothing is trusted here: `resolve_schema_handles` reads the
/// handle's target once, requires an asynchronous computation binding on
/// exactly that target, and pins the target and the id of that binding as it
/// does for a factory-built handle; a handle without such a binding raises
/// `RuntimeError::Unsupported`, so `Controller::setup` fails closed.
pub fn ComputationRegistry::register_declared_handle(
  self : ComputationRegistry,
  handle : &ComputationHandle,
) -> Unit {
  self.handles.push(handle)
  self.needs_declaration.push(true)
}

///|
fn ComputationRegistry::missing_factory(
  self : ComputationRegistry,
  id : String,
  spec : @core.ComputationSpec,
) -> MissingHandler {
  match spec {
    Custom(custom) =>
      MissingHandler::new(
        CustomComputation,
        custom.name,
        declared_by=id,
        similar=@text.similar_names(
          custom.name,
          [
            ..self.custom_binding_factories.keys(),
            ..self.custom_factories.keys(),
          ],
        ),
      )
    _ =>
      MissingHandler::new(
        ComputationFactory,
        computation_spec_kind_key(spec),
        declared_by=id,
        similar=[],
      )
  }
}

///|
/// Returns true if a factory (binding-aware or legacy) is registered for the given `ComputationSpec`.
pub fn ComputationRegistry::has_factory(
  self : ComputationRegistry,
  spec : @core.ComputationSpec,
) -> Bool {
  match spec {
    @core.ComputationSpec::Custom(cc) =>
      self.custom_binding_factories.contains(cc.name) ||
      self.custom_factories.contains(cc.name) ||
      self.schema_factory_of.contains("Custom") ||
      self.binding_factories.contains("Custom") ||
      self.factories.contains("Custom")
    _ => {
      let key = computation_spec_kind_key(spec)
      self.schema_factory_of.contains(key) ||
      self.binding_factories.contains(key) ||
      self.factories.contains(key)
    }
  }
}

///|
/// Builds a `&ComputationHandle` for a normalized `@core.ComputationBinding`,
/// preferring binding-aware factories (`register_binding_factory` / `register_custom_binding_factory`)
/// over legacy `register_factory` / `register_custom_factory`. `schema` is the one the binding
/// is declared in; a `register_schema_factory` factory builds by it.
///
/// The factory is application code, and the target its handle reports is the
/// owner of every write the handle performs through its context. The declared
/// target is fixed before the factory runs; the handle's reported target is then
/// read once and must be `target`, its columns in any order. Otherwise this raises
/// `RuntimeError::Unsupported`. The returned handle keeps the declared target. Its
/// `id()` is `id`, whatever id the factory's handle has: the id names the state and the
/// timers the computation may touch.
pub fn ComputationRegistry::build_handle_from_binding(
  self : ComputationRegistry,
  id : String,
  target : ComputationTarget,
  binding : @core.ComputationBinding,
  schema~ : @core.Schema,
) -> &ComputationHandle raise RuntimeError {
  self.build_bound_handle(id, target, binding, BoundFactories::to(schema))
}

///|
fn ComputationRegistry::build_bound_handle(
  self : ComputationRegistry,
  id : String,
  target : ComputationTarget,
  binding : @core.ComputationBinding,
  bound : BoundFactories,
) -> &ComputationHandle raise RuntimeError {
  let handle = self.build_handle_from_binding_unchecked(
    id, target, binding, bound,
  )
  let reported = handle.target()
  guard reported.source_key() == target.source_key() else {
    raise RuntimeError::Unsupported(
      "computation handle for binding '" +
      id +
      "' reports target '" +
      reported.source_key() +
      "' but the schema declares '" +
      target.source_key() +
      "'",
    )
  }
  PinnedHandle::{ inner: handle, pinned: target, pinned_id: id, }
}

///|
/// A handle with the target and the id that were fixed when handles were
/// resolved. Every other method is forwarded to the wrapped handle, with the
/// context lent to it; what it returns is copied before anything else runs, so
/// that the scheduler and the migration work on what was returned.
priv struct PinnedHandle {
  inner : &ComputationHandle
  pinned : ComputationTarget
  pinned_id : String
}

///|
async fn[T] PinnedHandle::lend(
  self : PinnedHandle,
  ctx : ComputationContext,
  method_ : async (ComputationContext) -> T raise RuntimeError,
) -> T raise RuntimeError {
  ctx.lend(@kernel.Cap::mint(), "computation", self.pinned_id, method_)
}

///|
impl ComputationHandle for PinnedHandle with fn id(self) {
  self.pinned_id
}

///|
impl ComputationHandle for PinnedHandle with fn target(self) {
  self.pinned
}

///|
impl ComputationHandle for PinnedHandle with fn kind(self) {
  self.inner.kind()
}

///|
impl ComputationHandle for PinnedHandle with fn data_dep_sources(self) {
  self.inner.data_dep_sources()
}

///|
impl ComputationHandle for PinnedHandle with fn event_dep_sources(self) {
  self.inner.event_dep_sources()
}

///|
impl ComputationHandle for PinnedHandle with fn applies_creations_first(self) {
  self.inner.applies_creations_first()
}

///|
impl ComputationHandle for PinnedHandle with fn take_in_rows(self, ctx, rows) {
  self.lend(ctx, async fn(lent) raise RuntimeError {
    self.inner.take_in_rows(lent, rows)
  })
}

///|
impl ComputationHandle for PinnedHandle with fn event_interaction_names(self) {
  self.inner.event_interaction_names()
}

///|
impl ComputationHandle for PinnedHandle with fn watched_fields_for_source(
  self,
  source,
) {
  self.inner.watched_fields_for_source(source)
}

///|
impl ComputationHandle for PinnedHandle with fn needs_keeper(self) {
  self.inner.needs_keeper()
}

///|
impl ComputationHandle for PinnedHandle with fn missing_callbacks(self) {
  self.inner.missing_callbacks()
}

///|
impl ComputationHandle for PinnedHandle with fn plan_incremental(self, event) {
  self.inner.plan_incremental(event).settled()
}

///|
impl ComputationHandle for PinnedHandle with fn resolve_target_ids(
  self,
  ctx,
  event,
) {
  self.lend(ctx, async fn(lent) raise RuntimeError {
    self.inner.resolve_target_ids(lent, event)
  })
}

///|
impl ComputationHandle for PinnedHandle with fn compute_full(self, ctx, id) {
  self.lend(ctx, async fn(lent) raise RuntimeError {
    self.inner.compute_full(lent, id).settled()
  })
}

///|
impl ComputationHandle for PinnedHandle with fn compute_incremental(
  self,
  ctx,
  event,
  id,
  last,
) {
  self.lend(ctx, async fn(lent) raise RuntimeError {
    self.inner.compute_incremental(lent, event, id, last).settled()
  })
}

///|
impl ComputationHandle for PinnedHandle with fn compute_batch_incremental(
  self,
  ctx,
  events,
  seen,
) {
  self.lend(ctx, async fn(lent) raise RuntimeError {
    self.inner.compute_batch_incremental(lent, events, seen)
  })
}

///|
impl ComputationHandle for PinnedHandle with fn apply_event(
  self,
  ctx,
  event,
  id,
  last,
) {
  self.lend(ctx, async fn(lent) raise RuntimeError {
    self.inner.apply_event(lent, event, id, last).settled()
  })
}

///|
fn ComputationRegistry::build_handle_from_binding_unchecked(
  self : ComputationRegistry,
  id : String,
  target : ComputationTarget,
  binding : @core.ComputationBinding,
  bound : BoundFactories,
) -> &ComputationHandle raise RuntimeError {
  match binding.spec {
    @core.ComputationSpec::Custom(cc) =>
      match self.custom_binding_factories.get(cc.name) {
        Some(factory) => factory(id, target, binding)
        None =>
          match self.custom_factories.get(cc.name) {
            Some(factory) => factory(id, target, binding.spec)
            None =>
              match self.binding_builder("Custom", bound) {
                Some(factory) => factory(id, target, binding)
                None =>
                  match self.factories.get("Custom") {
                    Some(factory) => factory(id, target, binding.spec)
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
          }
      }
    _ => {
      let kind_key = computation_spec_kind_key(binding.spec)
      match self.binding_builder(kind_key, bound) {
        Some(factory) => factory(id, target, binding)
        None =>
          match self.factories.get(kind_key) {
            Some(factory) => factory(id, target, binding.spec)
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
}

///|
/// Returns a copy of the list of handles registered directly or offered through
/// `register_declared_handle`.
pub fn ComputationRegistry::registered_handles(
  self : ComputationRegistry,
) -> Array[&ComputationHandle] {
  self.handles.copy()
}

///|
/// The targets, by their keys, of the handles registered here, not made by a factory; `None` when
/// one is offered (`register_declared_handle`) for a target on which `schema` declares no
/// asynchronous computation.
fn ComputationRegistry::handled_targets(
  self : ComputationRegistry,
  schema : @core.Schema,
) -> Array[String]? {
  let out = []
  for idx, handle in self.handles {
    let key = handle.target().source_key()
    if self.needs_declaration[idx] &&
      declared_async_computation(schema, key) is None {
      return None
    }
    out.push(key)
  }
  Some(out)
}

///|
/// Resolves all handles for `schema`: combines directly registered handles with
/// schema-declared computations built via registered factories (direct handles take
/// precedence when targeting the same canonical `ComputationTarget::source_key()`).
/// A handle offered through `register_declared_handle` is kept only when the
/// schema declares an asynchronous computation binding on the target it reports,
/// otherwise this raises `RuntimeError::Unsupported`.
///
/// The id of every resolved handle is the one its binding declares
/// (`@core.ComputationBinding::computation_id`), whatever the handle reports. A directly
/// registered handle on a target without a binding keeps the id it reports,
/// read once. No two resolved handles have one id, and no handle without a
/// binding has the id of one: `RuntimeError::DuplicateComputation` otherwise,
/// since the id names the state and the timers a computation may touch.
/// Traverses `schema.resolved_bindings()`, which holds the inline computations
/// too. A declared computation that has neither a handle nor a factory would leave its target
/// unset and tell nobody, so `RuntimeError::HandlersMissing` names every such computation, and
/// every callback the factories did not find.
pub fn ComputationRegistry::resolve_schema_handles(
  self : ComputationRegistry,
  schema : @core.Schema,
) -> Array[&ComputationHandle] raise RuntimeError {
  let declared_ids : Map[String, String] = Map([])
  let taken_ids : Map[String, Bool] = Map([])
  for binding in schema.resolved_bindings() {
    let id = binding.computation_id()
    declared_ids.set(binding.target.canonical_key(), id)
    taken_ids.set(id, true)
  }
  let out : Array[&ComputationHandle] = []
  let covered_targets : Map[String, Bool] = Map([])
  for idx, h in self.handles {
    let reported = h.target()
    let key = reported.source_key()
    if self.needs_declaration[idx] {
      guard declared_async_computation(schema, key) is Some(declared) else {
        raise RuntimeError::Unsupported(
          "asynchronous computation '" +
          h.id() +
          "' reports target '" +
          key +
          "' but the schema declares no asynchronous computation binding on it",
        )
      }
      out.push(PinnedHandle::{
        inner: h,
        pinned: declared.target,
        pinned_id: declared.id,
      })
    } else {
      let pinned_id = match declared_ids.get(key) {
        Some(id) => id
        None => {
          let id = h.id()
          if taken_ids.contains(id) {
            raise RuntimeError::DuplicateComputation(id)
          }
          id
        }
      }
      out.push(PinnedHandle::{ inner: h, pinned: reported, pinned_id, })
    }
    covered_targets.set(key, true)
  }

  let bound = BoundFactories::to(schema)
  let missing : Array[MissingHandler] = []
  let try_add_binding = fn(
    id : String,
    target : ComputationTarget,
    binding : @core.ComputationBinding,
  ) -> Unit raise RuntimeError {
    let tkey = target.source_key()
    if covered_targets.contains(tkey) {
      return
    }
    if !self.has_factory(binding.spec) {
      missing.push(self.missing_factory(id, binding.spec))
      return
    }
    let handle = self.build_bound_handle(id, target, binding, bound) catch {
      RuntimeError::HandlersMissing(missing=callbacks, ..) => {
        missing.append(callbacks)
        return
      }
      err => raise err
    }
    out.push(handle)
    covered_targets.set(tkey, true)
  }

  for binding in schema.resolved_bindings() {
    try_add_binding(
      binding.computation_id(),
      ComputationTarget::of_binding_target(binding.target),
      binding,
    )
  }
  if !missing.is_empty() {
    for handle in out {
      missing.append(handle.missing_callbacks())
    }
    raise RuntimeError::HandlersMissing(
      needed_by="ComputationRegistry::resolve_schema_handles",
      missing~,
    )
  }
  let resolved_ids : Map[String, Bool] = Map([])
  for h in out {
    let id = h.id()
    if resolved_ids.contains(id) {
      raise RuntimeError::DuplicateComputation(id)
    }
    resolved_ids.set(id, true)
  }
  out
}

///|
/// Two-phase transactional & lifecycle extension hook interface.
/// - Phase 1 (`after_propagation_before_finalize`): runs after propagation converges
///   and BEFORE `after_dispatch` and idempotency finalization. Returned events are
///   propagated in one more wave, for which Phase 1 is not run again. Only where an
///   engine settles an external process or fires a scheduled trigger is it run again,
///   for the events that wave added, and so on until it returns none; if it still
///   returns some after `max_chain_depth` waves, the transaction fails.
/// - Phase 2 (`before_commit`): runs after idempotency finalization and right before
///   SQL `COMMIT` (e.g., atomic `_Outbox_` / `_ScheduledTrigger_` persistence).
/// - `on_schedule_timer`: bridges synchronous computations (e.g., `RealTime`) to
///   durable `_ScheduledTrigger_` storage in the same transaction.
/// - `keeps_timers`: whether `on_schedule_timer` stores the timers it is given, so that they fire.
///   A computation that sets a timer while no hook does fails with `KeeperMissing`.
/// - `keeps_tasks_of`: whether `on_async_scheduled` sees to it that the asynchronous output of the
///   computation on the target is computed. Of all hooks of a controller, those given to
///   `register_async_hook` included, exactly one does: with none, whatever writes is refused before
///   it writes (`HandlersMissing`, `HandlerKind::AsyncDefinition`), with several the computation
///   fails with `DuplicateComputation`.
/// - `external_blobs_in_use`: which of the given URIs of contents kept outside the database something
///   that the hook has still to do refers to. They are not deleted yet, although no row refers to
///   them any more, and it is asked again later. A queue in a table of the database is better noted
///   there (`@storage.external_blob_queue_statements`), as those of the framework are: it is then
///   found by a process without the hook too. A hook that hands on to another one hands this on too.
/// - `on_registered`: tells the hook the schema of the controller it now runs for,
///   as part of `Controller::register_hook`. The other methods do not say which
///   controller they run for, and not every controller is set up by its process.
pub(open) trait RuntimeHook {
  fn on_registered(Self, @core.Schema) -> Unit = _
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
  async fn on_schedule_timer(
    Self,
    &@driver.TransactionConn,
    ComputationContext,
    TimerScheduleRequest,
  ) -> Unit raise RuntimeError = _
  fn keeps_timers(Self) -> Bool = _
  fn keeps_tasks_of(Self, ComputationTarget) -> Bool = _
  fn on_rollback(Self, Int64) -> Unit = _
  fn requires_full_old_record(Self, String) -> Bool = _
  async fn external_blobs_in_use(Self, &@driver.TransactionConn, Array[String]) -> Array[
    String,
  ] raise RuntimeError = _
}

///|
/// The hooks of a controller, in the order they were registered.
priv struct RuntimeHooks {
  entries : Array[RegisteredHook]
  /// Whether a timer that none of them keeps is an error. It is not in a context made outside a
  /// controller: a migration finds out in one, which it takes back, what it would delete.
  timers_need_keeper : Bool
}

///|
/// A hook, taken apart when it is registered. Nothing here has the hook itself, so that its
/// `after_commit` cannot be called with events that are not its own: `after_commit` takes them only
/// as they are kept (`@kept_events.Receiver`).
priv struct RegisteredHook {
  on_setup : async (@storage.ERStorage, &@driver.DatabaseDriver) -> Unit raise RuntimeError
  after_propagation_before_finalize : async (
    ComputationContext,
    Array[@storage.RecordMutationEvent],
  ) -> Array[@storage.RecordMutationEvent] raise RuntimeError
  before_commit : async (
    &@driver.TransactionConn,
    Array[@storage.RecordMutationEvent],
  ) -> Unit raise RuntimeError
  after_commit : @kept_events.Receiver[
    String,
    Array[@storage.RecordMutationEvent],
    Unit,
  ]
  on_async_scheduled : async (
    ComputationContext,
    String,
    ComputationTarget,
    String?,
    Json,
  ) -> Unit raise RuntimeError
  on_schedule_timer : async (
    &@driver.TransactionConn,
    ComputationContext,
    TimerScheduleRequest,
  ) -> Unit raise RuntimeError
  keeps_timers : () -> Bool
  keeps_tasks_of : (ComputationTarget) -> Bool
  on_rollback : (Int64) -> Unit
  requires_full_old_record : (String) -> Bool
  external_blobs_in_use : async (&@driver.TransactionConn, Array[String]) -> Array[
    String,
  ] raise RuntimeError
  /// An engine of the kernel, given to `Controller::register_engine_hook`. A hook cannot say so
  /// itself: one of the application that hands on to an engine would say it too.
  of_kernel : Bool
}

///|
fn RegisteredHook::new(
  hook : &RuntimeHook,
  of_kernel~ : Bool,
) -> RegisteredHook {
  {
    on_setup: (storage, driver) => hook.on_setup(storage, driver),
    after_propagation_before_finalize: (ctx, events) => {
      hook.after_propagation_before_finalize(ctx, events)
    },
    before_commit: (tx, events) => hook.before_commit(tx, events),
    after_commit: @kept_events.Receiver::new((operation, events) => {
      hook.after_commit(operation, events)
    }),
    on_async_scheduled: (ctx, computation, target, host, args) => {
      hook.on_async_scheduled(ctx, computation, target, host, args)
    },
    on_schedule_timer: (tx, ctx, request) => {
      hook.on_schedule_timer(tx, ctx, request)
    },
    keeps_timers: () => hook.keeps_timers(),
    keeps_tasks_of: target => hook.keeps_tasks_of(target),
    on_rollback: tx_id => hook.on_rollback(tx_id),
    requires_full_old_record: name => hook.requires_full_old_record(name),
    external_blobs_in_use: (tx, uris) => hook.external_blobs_in_use(tx, uris),
    of_kernel,
  }
}

///|
fn RuntimeHooks::of_application(hooks : Array[&RuntimeHook]) -> RuntimeHooks {
  {
    entries: hooks.map(hook => RegisteredHook::new(hook, of_kernel=false)),
    timers_need_keeper: true,
  }
}

///|
fn RuntimeHooks::push(
  self : RuntimeHooks,
  hook : &RuntimeHook,
  of_kernel~ : Bool,
) -> Unit {
  self.entries.push(RegisteredHook::new(hook, of_kernel~))
}

///|
fn RuntimeHooks::has_of_application(self : RuntimeHooks) -> Bool {
  self.entries.iter().any(entry => !entry.of_kernel)
}

///|
fn RuntimeHooks::iter(self : RuntimeHooks) -> Iter[RegisteredHook] {
  self.entries.iter()
}

///|
fn RuntimeHooks::length(self : RuntimeHooks) -> Int32 {
  self.entries.length()
}

///|
fn RuntimeHooks::require_timer_keeper(
  self : RuntimeHooks,
  computation : String,
) -> Unit raise RuntimeError {
  if !self.iter().any(hook => (hook.keeps_timers)()) {
    raise RuntimeError::KeeperMissing(computation~, work=Timers)
  }
}

///|
/// Default for a hook that does not go by declarations. One that hands its calls
/// on to another hook hands this one on too.
impl RuntimeHook with fn on_registered(_self, _schema) {
  ()
}

///|
impl RuntimeHook with fn after_propagation_before_finalize(_self, _ctx, _events) {
  []
}

///|
impl RuntimeHook with fn external_blobs_in_use(_self, _tx, _uris) {
  []
}

///|
impl RuntimeHook with fn on_schedule_timer(_self, _tx, _ctx, _request) {
  ()
}

///|
/// Default for a hook that only looks on. One that hands its calls on to another hook hands this
/// one on too.
impl RuntimeHook with fn keeps_timers(_self) {
  false
}

///|
/// Default for a hook that only looks on. One that hands its calls on to another hook hands this
/// one on too.
impl RuntimeHook with fn keeps_tasks_of(_self, _target) {
  false
}

///|
/// Default no-op rollback cleanup hook invoked whenever a transaction or savepoint attempt
/// rolls back so hooks holding per-`tx_id` ephemeral state can deterministically release it.
impl RuntimeHook with fn on_rollback(_self, _tx_id) {
  ()
}

///|
/// Conservative default: custom/dynamic `RuntimeHook` implementations receive full `old_record`
/// snapshots on entity updates unless they explicitly opt into `PlanDriven` optimization
/// by overriding `requires_full_old_record` to return `false`.
impl RuntimeHook with fn requires_full_old_record(_self, _record_name) {
  true
}

///|
/// Subject erasure mode passed to `PiiErasureHook::on_erase_subject`.
#derive(Eq, Debug)
pub(all) enum PiiErasureMode {
  Erase
  Pseudonymize(String)
}

///|
/// Semantic alias constructor for `PiiErasureMode::Erase`.
pub fn PiiErasureMode::delete() -> PiiErasureMode {
  PiiErasureMode::Erase
}

///|
/// Pre-erasure record snapshot captured before Phase B overwrite or deletion,
/// with all Pass 4 `@secret` / `SecretPii` plaintext fields stripped.
#derive(Eq, Debug)
pub(all) struct PiiErasureSnapshot {
  record_name : String
  is_relation : Bool
  record_id : String
  record : @storage.Record
  affected_columns : Array[String]
}

///|
pub fn PiiErasureSnapshot::new(
  record_name~ : String,
  is_relation~ : Bool,
  record_id~ : String,
  record~ : @storage.Record,
  affected_columns~ : Array[String] = [],
) -> PiiErasureSnapshot {
  { record_name, is_relation, record_id, record, affected_columns, }
}

///|
/// Transactional context passed to `PiiErasureHook::on_erase_subject_with_context`,
/// carrying redacted pre-erasure snapshots and deduplicated `ExternalBlobDescriptor`s
/// scheduled for strict post-commit reclamation.
#derive(Eq, Debug)
pub(all) struct PiiErasureHookContext {
  subject_kind : String
  subject_id : String
  mode : PiiErasureMode
  before_snapshots : Array[PiiErasureSnapshot]
  external_blobs : Array[@storage.ExternalBlobDescriptor]
}

///|
pub fn PiiErasureHookContext::new(
  subject_kind~ : String,
  subject_id~ : String,
  mode~ : PiiErasureMode,
  before_snapshots~ : Array[PiiErasureSnapshot] = [],
  external_blobs~ : Array[@storage.ExternalBlobDescriptor] = [],
) -> PiiErasureHookContext {
  { subject_kind, subject_id, mode, before_snapshots, external_blobs, }
}

///|
/// A context that shares no mutable part with this one.
fn PiiErasureHookContext::detached(
  self : PiiErasureHookContext,
) -> PiiErasureHookContext {
  {
    ..self,
    before_snapshots: self.before_snapshots.map(snapshot => {
      ..snapshot,
      record: snapshot.record.clone(),
      affected_columns: snapshot.affected_columns.copy(),
    }),
    external_blobs: self.external_blobs.copy(),
  }
}

///|
/// Additive transactional hook trait enabling downstream modules (such as `_Outbox_`)
/// to participate atomically in `@pii` subject erasure without reverse dependencies.
/// `on_registered` tells the hook the schema of the controller it now runs for, as
/// part of `Controller::register_pii_erasure_hook`.
pub(open) trait PiiErasureHook {
  fn on_registered(Self, @core.Schema) -> Unit = _
  async fn on_erase_subject(
    Self,
    &@driver.TransactionConn,
    String,
    String,
    PiiErasureMode,
  ) -> Int32 raise RuntimeError
  async fn on_erase_subject_with_context(
    Self,
    &@driver.TransactionConn,
    PiiErasureHookContext,
  ) -> Int32 raise RuntimeError = _
}

///|
/// Default for a hook that does not go by declarations. One that hands its calls
/// on to another hook hands this one on too.
impl PiiErasureHook with fn on_registered(_self, _schema) {
  ()
}

///|
impl PiiErasureHook with fn on_erase_subject_with_context(self, tx, ctx) {
  self.on_erase_subject(tx, ctx.subject_kind, ctx.subject_id, ctx.mode)
}

///|
/// Immutable write guard enforcing unidirectional data flow: derived entities,
/// derived relations, derived properties, and derived dictionary entries cannot be directly
/// written by external fact writes.
pub struct DerivedFieldGuard {
  priv derived_entities : Map[String, Bool]
  priv derived_relations : Map[String, Bool]
  priv derived_fields : Map[String, Map[String, Bool]]
  priv co_owned_guard_cols : Map[String, Map[String, Array[String]]]
  priv derived_globals : Map[String, Bool]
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
  // Guard inline foreign-key properties mapped onto host entities (and any MergedEntity
  // concrete members) by derived relations (`OneToOne`/`ManyToOne` -> source.source_property;
  // `OneToMany` -> target.target_property), querying the compiled `@core.Schema` single
  // authority (`schema.is_derived_relation`) so inline & external bindings stay identical.
  let table_map = @storage.EntityToTableMap::from_schema(schema)
  let add_derived_field_with_merged = fn(
    record_name : String,
    prop_name : String,
  ) -> Unit {
    add_derived_field(record_name, prop_name)
    for m in table_map.merged_entity_member_names(record_name) {
      add_derived_field(m, prop_name)
    }
    for m in table_map.merged_relation_member_names(record_name) {
      add_derived_field(m, prop_name)
    }
  }
  for rel in schema.relations {
    if schema.is_derived_relation(rel.name) {
      match rel.cardinality {
        @core.Cardinality::OneToOne | @core.Cardinality::ManyToOne =>
          add_derived_field_with_merged(rel.source, rel.source_property)
        @core.Cardinality::OneToMany =>
          add_derived_field_with_merged(rel.target, rel.target_property)
        @core.Cardinality::ManyToMany => ()
      }
    }
  }
  let host_rsm_versions : Map[String, Array[String]] = Map([])
  let add_host_version = fn(rec_name : String, ver_prop : String) -> Unit {
    for owner in schema.merged_record_owners(rec_name) {
      match host_rsm_versions.get(owner) {
        Some(arr) => if !arr.contains(ver_prop) { arr.push(ver_prop) }
        None => host_rsm_versions.set(owner, [ver_prop])
      }
    }
  }
  for e in schema.entities {
    for p in e.declared_properties() {
      match p.computation {
        Some(@core.ComputationSpec::RecordStateMachine(rsm)) =>
          match rsm.version_property {
            Some(vp) => add_host_version(e.name, vp)
            None => ()
          }
        _ => ()
      }
    }
  }
  for b in schema.computation_bindings {
    match b.spec {
      @core.ComputationSpec::RecordStateMachine(rsm) =>
        match rsm.version_property {
          Some(vp) =>
            match b.target {
              @core.BindingTarget::Property(record~, ..)
              | @core.BindingTarget::Properties(record~, ..) =>
                add_host_version(record, vp)
              _ => ()
            }
          None => ()
        }
      _ => ()
    }
  }
  let co_owned_guard_cols : Map[String, Map[String, Array[String]]] = Map([])
  let add_co_owned_guards = fn(
    entity_name : String,
    prop_name : String,
    guards : Array[String],
  ) -> Unit {
    let prop_map = match co_owned_guard_cols.get(entity_name) {
      Some(m) => m
      None => {
        let m : Map[String, Array[String]] = Map([])
        co_owned_guard_cols.set(entity_name, m)
        m
      }
    }
    let existing = match prop_map.get(prop_name) {
      Some(arr) => arr
      None => {
        let arr : Array[String] = []
        prop_map.set(prop_name, arr)
        arr
      }
    }
    for g in guards {
      if !existing.contains(g) {
        existing.push(g)
      }
    }
  }
  for ep in schema.external_processes {
    if ep.co_owned_properties.length() == 0 {
      continue
    }
    for owner in schema.merged_record_owners(ep.host_entity) {
      let owner_guards : Array[String] = [ep.attempt_fence_property]
      match host_rsm_versions.get(ep.host_entity) {
        Some(vers) =>
          for v in vers {
            if !owner_guards.contains(v) {
              owner_guards.push(v)
            }
          }
        None => ()
      }
      if owner != ep.host_entity {
        match host_rsm_versions.get(owner) {
          Some(vers) =>
            for v in vers {
              if !owner_guards.contains(v) {
                owner_guards.push(v)
              }
            }
          None => ()
        }
      }
      for prop in ep.co_owned_properties {
        add_co_owned_guards(owner, prop, owner_guards)
      }
    }
  }
  let derived_globals : Map[String, Bool] = Map([])
  for binding in schema.resolved_bindings() {
    if binding.target is @core.BindingTarget::Global(key) {
      derived_globals.set(key, true)
    }
  }
  {
    derived_entities,
    derived_relations,
    derived_fields,
    co_owned_guard_cols,
    derived_globals,
  }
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
/// Returns the required optimistic guard columns (`attempt_fence_property` and any
/// same-host `RecordStateMachineSpec.version_property`) for an `ExternalProcessSpec`
/// co-owned property, or `None` when the property is not declared co-owned.
pub fn DerivedFieldGuard::co_owned_guard_columns(
  self : DerivedFieldGuard,
  entity_name : String,
  property_name : String,
) -> Array[String]? {
  match self.co_owned_guard_cols.get(entity_name) {
    Some(prop_map) =>
      match prop_map.get(property_name) {
        Some(cols) => Some(cols.copy())
        None => None
      }
    None => None
  }
}

///|
fn visibility_allows_co_owned_write(
  visibility : @core.InteractionVisibility,
) -> Bool {
  match visibility {
    @core.InteractionVisibility::Public => false
    @core.InteractionVisibility::Protected
    | @core.InteractionVisibility::Internal => true
  }
}

///|
/// Returns `true` only when every satisfying assignment of `expr` constrains at least
/// one column in `guard_cols` via an exact equality (`Eq`) or `IsNull` predicate.
fn match_exp_constrains_any_column(
  expr : @storage.MatchExp,
  guard_cols : Array[String],
) -> Bool {
  match expr {
    @storage.MatchExp::Eq(col, _) => guard_cols.contains(col)
    @storage.MatchExp::IsNull(col) => guard_cols.contains(col)
    @storage.MatchExp::And(_, _) =>
      expr
      .terms()
      .any(term => match_exp_constrains_any_column(term, guard_cols))
    @storage.MatchExp::Or(_, _) =>
      expr
      .terms()
      .all(term => match_exp_constrains_any_column(term, guard_cols))
    _ => false
  }
}

///|
/// Validates a fact `create_fact`/`create_facts_batch` write executed inside an
/// interaction action handler. Permits initial values for `ExternalProcessSpec`
/// `co_owned_properties` only under `Protected` visibility while strictly blocking
/// all other derived fields and all `Public` writes.
pub fn DerivedFieldGuard::check_action_create(
  self : DerivedFieldGuard,
  entity_name : String,
  fields : Map[String, @driver.SqlValue],
  visibility : @core.InteractionVisibility,
) -> Unit raise RuntimeError {
  if !visibility_allows_co_owned_write(visibility) {
    return self.check_write(entity_name, fields)
  }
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
          match self.co_owned_guard_cols.get(entity_name) {
            Some(prop_map) if prop_map.contains(k) => ()
            _ =>
              raise RuntimeError::DerivedFieldWriteForbidden(
                entity=entity_name,
                field=k,
              )
          }
        }
      }
    }
    None => ()
  }
}

///|
/// Validates a fact `update_fact` write executed inside an interaction action handler.
/// Permits updating `ExternalProcessSpec` `co_owned_properties` only under `Protected`
/// visibility when `match_exp` explicitly constrains at least one required optimistic
/// guard column (`attempt_fence_property` or host `RecordStateMachine.version_property`).
pub fn DerivedFieldGuard::check_action_update(
  self : DerivedFieldGuard,
  entity_name : String,
  match_exp : @storage.MatchExp,
  patch : Map[String, @driver.SqlValue],
  visibility : @core.InteractionVisibility,
) -> Unit raise RuntimeError {
  if !visibility_allows_co_owned_write(visibility) {
    return self.check_write(entity_name, patch)
  }
  if self.is_derived_entity(entity_name) {
    raise RuntimeError::DerivedFieldWriteForbidden(
      entity=entity_name,
      field="*",
    )
  }
  match self.derived_fields.get(entity_name) {
    Some(field_map) => {
      let keys : Array[String] = []
      patch.each(fn(k, _v) { keys.push(k) })
      for k in keys {
        if field_map.contains(k) {
          let allowed = match self.co_owned_guard_cols.get(entity_name) {
            Some(prop_map) =>
              match prop_map.get(k) {
                Some(guard_cols) =>
                  match_exp_constrains_any_column(match_exp, guard_cols)
                None => false
              }
            None => false
          }
          if !allowed {
            raise RuntimeError::DerivedFieldWriteForbidden(
              entity=entity_name,
              field=k,
            )
          }
        }
      }
    }
    None => ()
  }
}

///|
/// Validates an atomic write executed inside an interaction action handler. A column is held
/// to `check_action_update`: the write is an update of the one row under the condition that
/// it has the id and, for a compare-and-set, that the column holds `expected`. A dictionary
/// entry is refused when a computation has it as its target, or when its key begins with
/// `__axiom_`: there the kernel keeps the state of computations and of external processes.
fn DerivedFieldGuard::check_action_atomic(
  self : DerivedFieldGuard,
  target : @storage.AtomicTarget,
  expected : @driver.SqlValue?,
  visibility : @core.InteractionVisibility,
) -> Unit raise RuntimeError {
  match target {
    RecordField(entity~, record_id~, property~) => {
      let of_row = @storage.MatchExp::Eq("id", Text(record_id))
      let condition = match expected {
        Some(value) => @storage.MatchExp::And(of_row, Eq(property, value))
        None => of_row
      }
      self.check_action_update(
        entity,
        condition,
        Map([(property, expected.unwrap_or(Null))]),
        visibility,
      )
    }
    GlobalKey(key) =>
      if self.derived_globals.contains(key) || key.has_prefix("__axiom_") {
        raise RuntimeError::DerivedFieldWriteForbidden(
          entity=real_dictionary_table_name,
          field=key,
        )
      }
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
