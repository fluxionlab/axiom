///|
/// Synthetic clock-tick record name emitted internally by `Controller::recompute_time_dependent`
/// to trigger time-dependent (`RealTime`) computations subscribing to `"_ClockTick_"`.
pub let clock_tick_event_record_name : String = "_ClockTick_"

///|
/// Runtime configuration for `Controller` lifecycle behavior (such as post-dispatch retention).
#derive(Eq, Debug)
pub(all) struct ControllerConfig {
  run_retention_after_dispatch : Bool
  retention_batch_size : Int32
  ignore_unsupported_index_methods : Bool
}

///|
pub fn ControllerConfig::default() -> ControllerConfig {
  {
    run_retention_after_dispatch: false,
    retention_batch_size: 500,
    ignore_unsupported_index_methods: false,
  }
}

///|
pub fn ControllerConfig::new(
  run_retention_after_dispatch~ : Bool = false,
  retention_batch_size~ : Int32 = 500,
  ignore_unsupported_index_methods~ : Bool = false,
) -> ControllerConfig {
  {
    run_retention_after_dispatch,
    retention_batch_size,
    ignore_unsupported_index_methods,
  }
}

///|
/// Committed outcome returned by `Controller::dispatch`, `Controller::dispatch_event_source`,
/// or `BusinessTransactionScope::dispatch` (or soft-error outcome inside
/// `BusinessTransactionOnDispatchError::Continue`).
#derive(Eq, Debug)
pub(all) struct DispatchResult {
  event_id : String
  interaction_name : String
  mutations : Array[@storage.RecordMutationEvent]
  data : Array[@storage.Record]
  read_only : Bool
  entity_retention : EntityRetentionHookOutcome?
  outcome : DispatchOutcome?
  attempts : Int32
  isolation : @driver.IsolationLevel
  post_commit_phase : PostCommitPhase
  side_effect_results : Array[SideEffectResultEntry]
  after_dispatch_context : Map[String, Json]
  /// When the action asked for the scheduled trigger that dispatched it to come back
  /// (`ActionWriteContext::defer_scheduled_trigger`). It tells what was asked: a trigger goes by
  /// what the framework keeps, not by this.
  scheduled_trigger_deferred_to_ms : Int64?
  error : RuntimeError?
}

///|
/// Returns the converged final snapshot of a surviving record mutated during this
/// dispatch, folded strictly in causal `self.mutations` order without modifying
/// `self.mutations`.
///
/// - When `record_id` is provided, tracks `Create`/`Update` snapshots for that
///   specific primary key and clears it on any subsequent `Delete`.
/// - When `record_id` is omitted, returns the most recently written record of
///   `record_name` that still survives at the end of the transaction (falling
///   back to an earlier surviving record if the last written record was deleted).
/// - Always returns a cloned `@storage.Record` so callers cannot mutate
///   `self.mutations`.
pub fn DispatchResult::latest_record(
  self : DispatchResult,
  record_name : String,
  record_id? : String,
) -> @storage.Record? {
  match record_id {
    Some(rid) => {
      let mut latest : @storage.Record? = None
      for m in self.mutations {
        if m.record_name != record_name || m.record_id != rid {
          continue
        }
        match m.kind {
          @core.MutationEventKind::Create | @core.MutationEventKind::Update =>
            match m.record {
              Some(rec) => latest = Some(rec)
              None => ()
            }
          @core.MutationEventKind::Delete => latest = None
          @core.MutationEventKind::Any => ()
        }
      }
      latest.map(fn(r) { r.clone() })
    }
    None => {
      let live : Map[String, @storage.Record] = Map([])
      let touched_ids : Array[String] = []
      for m in self.mutations {
        if m.record_name != record_name {
          continue
        }
        match m.kind {
          @core.MutationEventKind::Create | @core.MutationEventKind::Update =>
            match m.record {
              Some(rec) => {
                live.set(m.record_id, rec)
                touched_ids.push(m.record_id)
              }
              None => ()
            }
          @core.MutationEventKind::Delete => live.remove(m.record_id)
          @core.MutationEventKind::Any => ()
        }
      }
      let mut i = touched_ids.length() - 1
      while i >= 0 {
        let rid = touched_ids[i]
        match live.get(rid) {
          Some(rec) => return Some(rec.clone())
          None => i = i - 1
        }
      }
      None
    }
  }
}

///|
/// Returns all surviving records of `record_name` mutated during this dispatch,
/// folded in causal `self.mutations` order with `Create`/`Update` overrides and
/// `Delete` removals, ordered by each record's first appearance in `self.mutations`.
/// Always returns cloned `@storage.Record` values without modifying `self.mutations`.
pub fn DispatchResult::final_records(
  self : DispatchResult,
  record_name : String,
) -> Array[@storage.Record] {
  let first_order : Array[String] = []
  let seen : Map[String, Bool] = Map([])
  let live : Map[String, @storage.Record] = Map([])
  for m in self.mutations {
    if m.record_name != record_name {
      continue
    }
    match m.kind {
      @core.MutationEventKind::Create | @core.MutationEventKind::Update =>
        match m.record {
          Some(rec) => {
            if seen.get(m.record_id) is None {
              seen.set(m.record_id, true)
              first_order.push(m.record_id)
            }
            live.set(m.record_id, rec)
          }
          None => ()
        }
      @core.MutationEventKind::Delete => live.remove(m.record_id)
      @core.MutationEventKind::Any => ()
    }
  }
  let out : Array[@storage.Record] = []
  for rid in first_order {
    match live.get(rid) {
      Some(rec) => out.push(rec.clone())
      None => ()
    }
  }
  out
}

///|
/// Read-only context passed to interaction admission condition evaluators.
/// Uses `ReadExecutor::Driver` during transaction-free `ReadOnlyQuery` execution and
/// `ReadExecutor::Tx` inside active transactions.
pub struct ConditionCheckContext {
  priv reads : HandlerReads
  priv current_ms : Int64
  priv isolation : @driver.IsolationLevel
  priv snapshot : AdmissionSnapshotView
  priv interaction_name : String
  interaction_ctx : InteractionContext
}

///|
pub fn ConditionCheckContext::now_ms(self : ConditionCheckContext) -> Int64 {
  self.current_ms
}

///|
pub fn ConditionCheckContext::current_isolation(
  self : ConditionCheckContext,
) -> @driver.IsolationLevel {
  self.isolation
}

///|
/// Returns the sealed `AdmissionSnapshotView` populated from declared `AdmissionSnapshot` locks.
pub fn ConditionCheckContext::snapshot(
  self : ConditionCheckContext,
) -> AdmissionSnapshotView {
  self.snapshot
}

///|
/// Looks up a single locked record from the sealed `AdmissionSnapshotView`.
pub fn ConditionCheckContext::get_locked_record(
  self : ConditionCheckContext,
  record_name : String,
  id : String,
) -> @storage.Record? {
  self.snapshot.get(record_name, id)
}

///|
/// Looks up all locked records for `record_name` from the sealed `AdmissionSnapshotView`.
pub fn ConditionCheckContext::get_locked_records(
  self : ConditionCheckContext,
  record_name : String,
) -> Array[@storage.Record] {
  self.snapshot.get_all(record_name)
}

///|
pub async fn ConditionCheckContext::find_records(
  self : ConditionCheckContext,
  entity_name : String,
  match_exp~ : @storage.MatchExp = @storage.MatchExp::All,
  query~ : @storage.AttributeQuery = @storage.AttributeQuery::All,
) -> Array[@storage.Record] raise RuntimeError {
  self.reads.find_records(entity_name, match_exp, query)
}

///|
pub async fn ConditionCheckContext::find_one(
  self : ConditionCheckContext,
  entity_name : String,
  match_exp : @storage.MatchExp,
  query~ : @storage.AttributeQuery = @storage.AttributeQuery::All,
) -> @storage.Record? raise RuntimeError {
  self.reads.find_one(entity_name, match_exp, query)
}

///|
pub async fn ConditionCheckContext::find_relations(
  self : ConditionCheckContext,
  relation_name : String,
  source_id~ : String? = None,
  target_id~ : String? = None,
) -> Array[@storage.Record] raise RuntimeError {
  self.reads.find_relations(relation_name, source_id, target_id)
}

///|
pub async fn ConditionCheckContext::get_global_value(
  self : ConditionCheckContext,
  key : String,
) -> @driver.SqlValue? raise RuntimeError {
  self.reads.get_global_value(key)
}

///|
pub async fn ConditionCheckContext::count(
  self : ConditionCheckContext,
  entity_name : String,
  match_exp~ : @storage.MatchExp = @storage.MatchExp::All,
) -> Int64 raise RuntimeError {
  self.reads.count(entity_name, match_exp)
}

///|
pub async fn ConditionCheckContext::aggregate(
  self : ConditionCheckContext,
  entity_name : String,
  request : @storage.AggregateRequest,
) -> Array[@storage.AggregateRow] raise RuntimeError {
  self.reads.aggregate(entity_name, request)
}

///|
pub async fn ConditionCheckContext::find_page(
  self : ConditionCheckContext,
  entity_name : String,
  match_exp~ : @storage.MatchExp = @storage.MatchExp::All,
  query~ : @storage.AttributeQuery = @storage.AttributeQuery::All,
  order_by~ : Array[@storage.OrderBy] = [],
  page~ : @storage.PageRequest,
  include_total~ : Bool = false,
  include_distance_as~ : String? = None,
  iterative_scan~ : @storage.HnswIterativeScan? = None,
) -> @storage.PageResult raise RuntimeError {
  self.reads.find_page(
    entity_name,
    match_exp~,
    query~,
    order_by~,
    page~,
    include_total~,
    include_distance_as~,
    iterative_scan~,
  )
}

///|
/// What `Controller::read_external_blob` reads, and what this transaction has written and not yet
/// committed, which that does not. If the descriptor is of a secret column, the content is taken out
/// of an error that is raised afterwards, as the column itself is.
pub async fn ConditionCheckContext::read_external_blob(
  self : ConditionCheckContext,
  descriptor : @storage.ExternalBlobDescriptor,
) -> Bytes raise @storage.ExternalBlobReadError {
  self.reads.read_external_blob(descriptor)
}

///|
/// Batch-hydrates cross-entity equi-join lookups onto cloned `records` using constant
/// $K$ parameterized SQL queries and automatic Pass 4 `@secret`/`@secretPii` redaction.
pub async fn ConditionCheckContext::hydrate_lookups(
  self : ConditionCheckContext,
  records : Array[@storage.Record],
  lookups : Array[@storage.EquiJoinLookupSpec],
) -> Array[@storage.Record] raise RuntimeError {
  self.reads.hydrate_lookups(records, lookups)
}

///|
/// Explicitly rejects nested `dispatch` calls from within admission condition guards.
pub fn ConditionCheckContext::dispatch(
  self : ConditionCheckContext,
  nested_interaction_name : String,
  _ctx : InteractionContext,
) -> DispatchResult raise RuntimeError {
  raise RuntimeError::NestedDispatch(
    outer_interaction=self.interaction_name,
    nested_interaction=nested_interaction_name,
    message="Nested dispatch is not supported inside condition evaluation (outer=" +
      self.interaction_name +
      ", nested=" +
      nested_interaction_name +
      ")",
  )
}

///|
priv struct ScheduledSubjectErasure {
  subject_kind : String
  subject_id : String
  mode : PiiErasureMode
}

///|
/// Guarded transactional write context passed to interaction action handlers.
/// Enforces `DerivedFieldGuard` on every mutation, and records the events of each.
/// Lent to the action: once the action has returned, failed or been cancelled, every method that
/// reads, writes or leaves something to be done raises
/// `Driver(DriverError::TransactionCapability(_))`. If a task the action started is still inside
/// such a method then, the transaction does not commit.
pub struct ActionWriteContext {
  priv loan : Loan
  priv tx : ContextTx
  priv storage : @storage.ERStorage
  priv derived_guard : DerivedFieldGuard
  priv events : Array[@storage.RecordMutationEvent]
  priv current_ms : Int64
  priv isolation : @driver.IsolationLevel
  priv supports_for_update : Bool
  priv interaction_name : String
  priv interaction_visibility : @core.InteractionVisibility
  priv hooks : RuntimeHooks
  priv full_old_record_entities : Map[String, Bool]
  priv touched_secret_values : @secret_values.SecretValues
  priv scheduled_erasures : Array[ScheduledSubjectErasure]
  priv deferred_trigger_due_at_ms : Array[Int64]
}

///|
pub fn ActionWriteContext::now_ms(self : ActionWriteContext) -> Int64 {
  self.current_ms
}

///|
pub fn ActionWriteContext::current_isolation(
  self : ActionWriteContext,
) -> @driver.IsolationLevel {
  self.isolation
}

///|
async fn[T] ActionWriteContext::read(
  self : ActionWriteContext,
  statements : async (&@driver.TransactionConn) -> T raise RuntimeError,
) -> T raise RuntimeError {
  self.tx.read(Some(self.loan), statements)
}

///|
/// Every write of this context: `statements` puts its events into the array it is given. Where it
/// takes effect, they are recorded.
async fn[T] ActionWriteContext::write(
  self : ActionWriteContext,
  statements : async (
    &@driver.TransactionConn,
    Array[@storage.RecordMutationEvent],
  ) -> T raise RuntimeError,
) -> T raise RuntimeError {
  self.tx.write(
    Some(self.loan),
    record=(_, written) => self.events.append(written),
    undone=written => {
      // The error may show what the statements have met.
      collect_secret_values_from_events(
        self.storage.schema.plan(),
        self.storage.table_map(@kernel.Cap::mint()),
        written,
        self.touched_secret_values,
      )
    },
    statements,
  )
}

///|
/// As every write method of this context, it takes the columns and the
/// condition as they are when it is called: what the rule is asked about is
/// what is written, whatever the action does to its own maps and arrays later.
pub async fn ActionWriteContext::create_fact(
  self : ActionWriteContext,
  entity_name : String,
  data : Map[String, @driver.SqlValue],
) -> @storage.Record raise RuntimeError {
  let data = data.copy()
  self.touched_secret_values.append(
    collect_secret_values_from_fields(
      self.storage.schema.plan(),
      self.storage.table_map(@kernel.Cap::mint()),
      entity_name,
      data,
    ),
  )
  self.write(async fn(tx, written) raise RuntimeError {
    self.derived_guard.check_action_create(
      entity_name,
      data,
      self.interaction_visibility,
    )
    insert_entity_row_in_tx(
      self.storage,
      tx,
      entity_name,
      data,
      written,
      self.current_ms,
    )
  })
}

///|
/// Inserts a batch of fact records inside the active action transaction,
/// enforcing `DerivedFieldGuard` on every row and appending all mutation events
/// for unified post-action reactive propagation.
pub async fn ActionWriteContext::create_facts_batch(
  self : ActionWriteContext,
  entity_name : String,
  rows : Array[Map[String, @driver.SqlValue]],
) -> Array[@storage.Record] raise RuntimeError {
  let rows = rows.map(row => row.copy())
  for data in rows {
    self.touched_secret_values.append(
      collect_secret_values_from_fields(
        self.storage.schema.plan(),
        self.storage.table_map(@kernel.Cap::mint()),
        entity_name,
        data,
      ),
    )
  }
  self.write(async fn(tx, written) raise RuntimeError {
    for data in rows {
      self.derived_guard.check_action_create(
        entity_name,
        data,
        self.interaction_visibility,
      )
    }
    insert_entity_rows_in_tx(
      self.storage,
      tx,
      entity_name,
      rows,
      written,
      self.current_ms,
    )
  })
}

///|
pub async fn ActionWriteContext::update_fact(
  self : ActionWriteContext,
  entity_name : String,
  match_exp : @storage.MatchExp,
  patch : Map[String, @driver.SqlValue],
) -> Array[@storage.Record] raise RuntimeError {
  let match_exp = match_exp.detached()
  let patch = patch.copy()
  self.touched_secret_values.append(
    collect_secret_values_from_fields(
      self.storage.schema.plan(),
      self.storage.table_map(@kernel.Cap::mint()),
      entity_name,
      patch,
    ),
  )
  self.write(async fn(tx, written) raise RuntimeError {
    self.derived_guard.check_action_update(
      entity_name,
      match_exp,
      patch,
      self.interaction_visibility,
    )
    let policy = resolve_runtime_update_policy(
      self.storage,
      self.hooks,
      Some(self.full_old_record_entities),
      entity_name,
    )
    self.storage.update_in_tx(
      @kernel.Cap::mint(),
      tx,
      entity_name,
      match_exp,
      patch,
      written,
      old_record_policy=policy,
    ) catch {
      err => raise RuntimeError::Storage(err)
    }
  })
}

///|
pub async fn ActionWriteContext::delete_fact(
  self : ActionWriteContext,
  entity_name : String,
  match_exp : @storage.MatchExp,
) -> Array[@storage.Record] raise RuntimeError {
  let match_exp = match_exp.detached()
  self.write(async fn(tx, written) raise RuntimeError {
    self.derived_guard.check_delete(entity_name)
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
pub async fn ActionWriteContext::create_relation(
  self : ActionWriteContext,
  relation_name : String,
  source_id : String,
  target_id : String,
  properties~ : Map[String, @driver.SqlValue] = Map([]),
) -> @storage.Record raise RuntimeError {
  let properties = properties.copy()
  self.touched_secret_values.append(
    collect_secret_values_from_fields(
      self.storage.schema.plan(),
      self.storage.table_map(@kernel.Cap::mint()),
      relation_name,
      properties,
    ),
  )
  self.write(async fn(tx, written) raise RuntimeError {
    self.derived_guard.check_relation_write(relation_name, properties)
    insert_relation_link_in_tx(
      self.storage,
      tx,
      relation_name,
      source_id,
      target_id,
      properties,
      written,
      self.current_ms,
    )
  })
}

///|
pub async fn ActionWriteContext::update_relation(
  self : ActionWriteContext,
  relation_name : String,
  link_id : String,
  properties : Map[String, @driver.SqlValue],
) -> @storage.Record raise RuntimeError {
  let properties = properties.copy()
  self.touched_secret_values.append(
    collect_secret_values_from_fields(
      self.storage.schema.plan(),
      self.storage.table_map(@kernel.Cap::mint()),
      relation_name,
      properties,
    ),
  )
  self.write(async fn(tx, written) raise RuntimeError {
    self.derived_guard.check_relation_write(relation_name, properties)
    self.storage.update_relation_by_id_in_tx(
      @kernel.Cap::mint(),
      tx,
      relation_name,
      link_id,
      properties,
      written,
    ) catch {
      err => raise RuntimeError::Storage(err)
    }
  })
}

///|
pub async fn ActionWriteContext::delete_relation(
  self : ActionWriteContext,
  relation_name : String,
  source_id : String,
  target_id : String,
) -> Array[@storage.Record] raise RuntimeError {
  self.write(async fn(tx, written) raise RuntimeError {
    self.derived_guard.check_relation_delete(relation_name)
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
pub async fn ActionWriteContext::find_records(
  self : ActionWriteContext,
  entity_name : String,
  match_exp~ : @storage.MatchExp = @storage.MatchExp::All,
  query~ : @storage.AttributeQuery = @storage.AttributeQuery::All,
  for_update~ : Bool = false,
  lock_mode~ : @storage.RowLockMode? = None,
) -> Array[@storage.Record] raise RuntimeError {
  let match_exp = match_exp.detached()
  let query = query.detached()
  self.read(async fn(tx) raise RuntimeError {
    let rows = self.storage.find_in_tx(
      tx,
      entity_name,
      match_exp~,
      query~,
      for_update~,
      lock_mode~,
    ) catch {
      err => raise RuntimeError::Storage(err)
    }
    for rec in rows {
      append_record_secret_values(
        self.storage.schema.plan(),
        self.storage.table_map(@kernel.Cap::mint()),
        entity_name,
        rec,
        self.touched_secret_values,
      )
    }
    rows
  })
}

///|
pub async fn ActionWriteContext::find_one(
  self : ActionWriteContext,
  entity_name : String,
  match_exp : @storage.MatchExp,
  query~ : @storage.AttributeQuery = @storage.AttributeQuery::All,
  for_update~ : Bool = false,
  lock_mode~ : @storage.RowLockMode? = None,
) -> @storage.Record? raise RuntimeError {
  let match_exp = match_exp.detached()
  let query = query.detached()
  self.read(async fn(tx) raise RuntimeError {
    let rec_opt = self.storage.find_one_in_tx(
      tx,
      entity_name,
      match_exp,
      query~,
      for_update~,
      lock_mode~,
    ) catch {
      err => raise RuntimeError::Storage(err)
    }
    match rec_opt {
      Some(rec) =>
        append_record_secret_values(
          self.storage.schema.plan(),
          self.storage.table_map(@kernel.Cap::mint()),
          entity_name,
          rec,
          self.touched_secret_values,
        )
      None => ()
    }
    rec_opt
  })
}

///|
pub async fn ActionWriteContext::lock_records(
  self : ActionWriteContext,
  targets : Array[LockRecordTarget],
  lock_mode~ : @storage.RowLockMode = @storage.RowLockMode::ForUpdate,
) -> Array[@storage.Record] raise RuntimeError {
  let targets = targets.copy()
  self.read(async fn(tx) raise RuntimeError {
    lock_records_in_tx(
      self.storage,
      tx,
      targets,
      lock_mode,
      secret_values_out=Some(self.touched_secret_values),
    )
  })
}

///|
pub async fn ActionWriteContext::find_relations(
  self : ActionWriteContext,
  relation_name : String,
  source_id~ : String? = None,
  target_id~ : String? = None,
) -> Array[@storage.Record] raise RuntimeError {
  self.read(async fn(tx) raise RuntimeError {
    let rows = self.storage.find_relations_in_tx(
      tx,
      relation_name,
      source_id~,
      target_id~,
    ) catch {
      err => raise RuntimeError::Storage(err)
    }
    for rec in rows {
      append_record_secret_values(
        self.storage.schema.plan(),
        self.storage.table_map(@kernel.Cap::mint()),
        relation_name,
        rec,
        self.touched_secret_values,
      )
    }
    rows
  })
}

///|
pub async fn ActionWriteContext::get_global_value(
  self : ActionWriteContext,
  key : String,
) -> @driver.SqlValue? raise RuntimeError {
  self.read(async fn(tx) raise RuntimeError {
    self.storage.get_global_value_in_tx(tx, key) catch {
      err => raise RuntimeError::Storage(err)
    }
  })
}

///|
pub async fn ActionWriteContext::count(
  self : ActionWriteContext,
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
pub async fn ActionWriteContext::aggregate(
  self : ActionWriteContext,
  entity_name : String,
  request : @storage.AggregateRequest,
) -> Array[@storage.AggregateRow] raise RuntimeError {
  let request = request.detached()
  self.read(async fn(tx) raise RuntimeError {
    self.storage.aggregate_in_tx(tx, entity_name, request) catch {
      err => raise RuntimeError::Storage(err)
    }
  })
}

///|
pub async fn ActionWriteContext::find_page(
  self : ActionWriteContext,
  entity_name : String,
  match_exp~ : @storage.MatchExp = @storage.MatchExp::All,
  query~ : @storage.AttributeQuery = @storage.AttributeQuery::All,
  order_by~ : Array[@storage.OrderBy] = [],
  page~ : @storage.PageRequest,
  include_total~ : Bool = false,
  include_distance_as~ : String? = None,
  iterative_scan~ : @storage.HnswIterativeScan? = None,
) -> @storage.PageResult raise RuntimeError {
  let match_exp = match_exp.detached()
  let query = query.detached()
  let order_by = order_by.map(@storage.OrderBy::detached)
  self.read(async fn(tx) raise RuntimeError {
    let page_res = self.storage.find_page_in_tx(
      tx,
      entity_name,
      match_exp~,
      query~,
      order_by~,
      page~,
      include_total~,
      include_distance_as~,
      iterative_scan~,
    ) catch {
      err => raise RuntimeError::Storage(err)
    }
    note_rows_read(
      self.storage,
      entity_name,
      page_res.items,
      self.touched_secret_values,
    )
    page_res
  })
}

///|
/// What `Controller::read_external_blob` reads, and what this transaction has written and not yet
/// committed, which that does not. If the descriptor is of a secret column, the content is taken out
/// of an error that is raised afterwards, as the column itself is.
pub async fn ActionWriteContext::read_external_blob(
  self : ActionWriteContext,
  descriptor : @storage.ExternalBlobDescriptor,
) -> Bytes raise @storage.ExternalBlobReadError {
  read_noted_blob(
    self.storage,
    (sql, params) => {
      self.read(async fn(tx) raise RuntimeError {
        tx.query(sql, params) catch {
          err => raise RuntimeError::Driver(err)
        }
      }) catch {
        err => raise as_driver_error(err)
      }
    },
    descriptor,
    self.touched_secret_values,
  )
}

///|
/// Batch-hydrates cross-entity equi-join lookups onto cloned `records` inside the active
/// transaction using constant $K$ parameterized SQL queries and automatic Pass 4
/// `@secret`/`@secretPii` redaction.
pub async fn ActionWriteContext::hydrate_lookups(
  self : ActionWriteContext,
  records : Array[@storage.Record],
  lookups : Array[@storage.EquiJoinLookupSpec],
) -> Array[@storage.Record] raise RuntimeError {
  let records = records.map(@storage.Record::clone)
  let lookups = lookups.map(@storage.EquiJoinLookupSpec::detached)
  self.read(async fn(tx) raise RuntimeError {
    ReadExecutor::Tx(tx).hydrate_lookups(self.storage, records, lookups)
  })
}

///|
/// Of what an atomic write to `target` is given or finds, `values` are secret
/// where the column is: they are kept out of what the dispatch tells.
fn ActionWriteContext::note_atomic_secrets(
  self : ActionWriteContext,
  target : @storage.AtomicTarget,
  values : Array[@driver.SqlValue],
) -> Unit {
  guard target is RecordField(entity~, property~, ..) else { return }
  for value in values {
    self.touched_secret_values.append(
      collect_secret_values_from_fields(
        self.storage.schema.plan(),
        self.storage.table_map(@kernel.Cap::mint()),
        entity,
        Map([(property, value)]),
      ),
    )
  }
}

///|
/// How much of the row before the write the events of an atomic write carry, as
/// for `update_fact`.
fn ActionWriteContext::atomic_policy(
  self : ActionWriteContext,
  target : @storage.AtomicTarget,
) -> @storage.UpdateOldRecordPolicy {
  match target {
    RecordField(entity~, ..) =>
      resolve_runtime_update_policy(
        self.storage,
        self.hooks,
        Some(self.full_old_record_entities),
        entity,
      )
    GlobalKey(_) => FullSnapshot
  }
}

///|
/// Adds `delta` to a record field or `_RealDictionary_` key inside the active dispatch transaction
/// and gives the sum; a null counts as zero, and so does a key that is not there, unless its
/// dictionary declares a default, from which it goes. The database adds, so
/// increments of transactions that run at the same time are all counted.
///
/// A key holds a value of any type. An integer added to a float gives a float, as in a float
/// column; a key that holds neither, a decimal included, is refused and keeps what it holds.
///
/// It is a write as `update_fact` is one. A target that a declaration owns is refused, as is a
/// name `update_fact` does not take; the change has its own events, and the computations that read
/// the target follow it. The row must be there.
pub async fn ActionWriteContext::atomic_increment(
  self : ActionWriteContext,
  target : @storage.AtomicTarget,
  delta : @driver.SqlValue,
) -> @driver.SqlValue raise RuntimeError {
  self.note_atomic_secrets(target, [delta])
  self.write(async fn(tx, written) raise RuntimeError {
    self.derived_guard.check_action_atomic(
      target,
      None,
      self.interaction_visibility,
    )
    self.storage.atomic_increment_in_tx(
      @kernel.Cap::mint(),
      tx,
      target,
      delta,
      written,
      old_record_policy=self.atomic_policy(target),
    ) catch {
      err => raise RuntimeError::Storage(err)
    }
  })
}

///|
/// Gives a record field or `_RealDictionary_` key the value `next` inside the active dispatch
/// transaction, if it has `expected` now, and says whether it did. A null counts as
/// `default_value`, and so does a key that is not there, unless its dictionary declares a default,
/// which it has then. Of transactions that run at the same time and expect the same
/// value, one sets.
///
/// It is a write as `update_fact` is one. A target that a declaration owns is refused, as is a
/// name `update_fact` does not take; where it sets, the change has its own events, and the
/// computations that read the target follow it. Where it does not, nothing has changed: there is
/// no event.
pub async fn ActionWriteContext::atomic_compare_and_set(
  self : ActionWriteContext,
  target : @storage.AtomicTarget,
  expected : @driver.SqlValue,
  next : @driver.SqlValue,
  default_value~ : @driver.SqlValue? = None,
) -> Bool raise RuntimeError {
  self.note_atomic_secrets(target, [
    expected,
    next,
    default_value.unwrap_or(Null),
  ])
  self.write(async fn(tx, written) raise RuntimeError {
    self.derived_guard.check_action_atomic(
      target,
      Some(expected),
      self.interaction_visibility,
    )
    self.storage.atomic_compare_and_set_in_tx(
      @kernel.Cap::mint(),
      tx,
      target,
      expected,
      next,
      written,
      default_value~,
      supports_for_update=Some(self.supports_for_update),
      old_record_policy=self.atomic_policy(target),
    ) catch {
      err => raise RuntimeError::Storage(err)
    }
  })
}

///|
/// Raises a structured domain-level `RuntimeError::ActionRejected` error for the current
/// interaction, aborting and rolling back the active transaction (or `SAVEPOINT`) without
/// downgrading the error into `RuntimeError::ActionFailed`.
pub fn ActionWriteContext::reject(
  self : ActionWriteContext,
  code~ : String,
  message~ : String,
  status_hint~ : Int32? = None,
  retryable~ : Bool = false,
  params~ : Map[String, Json]? = None,
) -> Unit raise RuntimeError {
  raise RuntimeError::ActionRejected(
    interaction=self.interaction_name,
    code~,
    message~,
    status_hint~,
    retryable~,
    params~,
  )
}

///|
/// Queues an atomic subject PII erasure to run in the tail phase of
/// this interaction's database transaction (committing or rolling back together with the
/// action's writes, while external blob deletion runs strictly post-commit).
pub fn ActionWriteContext::schedule_erase_subject(
  self : ActionWriteContext,
  subject_kind : String,
  subject_id : String,
  mode : PiiErasureMode,
) -> Unit raise RuntimeError {
  self.loan.enter()
  defer self.loan.leave()
  self.scheduled_erasures.push({ subject_kind, subject_id, mode, })
}

///|
/// Emits an explicit `_ScheduledTrigger_` deferral signal for the current interaction,
/// instructing `ScheduledTriggerEngine` to short-circuit remaining trigger stages and
/// reschedule the trigger to `next_due_at_ms` (`> 0`) with `attempts = 0`.
pub fn ActionWriteContext::defer_scheduled_trigger(
  self : ActionWriteContext,
  next_due_at_ms : Int64,
) -> Unit raise RuntimeError {
  self.loan.enter()
  defer self.loan.leave()
  if next_due_at_ms <= 0L {
    raise RuntimeError::InvalidPayload(
      interaction=self.interaction_name,
      detail="defer_scheduled_trigger requires next_due_at_ms > 0 (got " +
        next_due_at_ms.to_string() +
        ")",
    )
  }
  self.deferred_trigger_due_at_ms.clear()
  self.deferred_trigger_due_at_ms.push(next_due_at_ms)
}

///|
/// Explicitly rejects nested `dispatch` calls from within interaction action handlers.
pub fn ActionWriteContext::dispatch(
  self : ActionWriteContext,
  nested_interaction_name : String,
  _ctx : InteractionContext,
) -> DispatchResult raise RuntimeError {
  raise RuntimeError::NestedDispatch(
    outer_interaction=self.interaction_name,
    nested_interaction=nested_interaction_name,
    message="Nested dispatch is not supported inside action handler (outer=" +
      self.interaction_name +
      ", nested=" +
      nested_interaction_name +
      ")",
  )
}

///|
/// Transactional interaction controller coordinating admission, fact writes,
/// event persistence, topological reactive scheduling, and lifecycle hooks.
pub struct Controller {
  schema : @core.Schema
  priv storage : @storage.ERStorage
  derived_guard : DerivedFieldGuard
  config : ControllerConfig
  priv driver : &@driver.DatabaseDriver
  /// The transaction the reads go through, for a controller made by `reading_in`.
  priv within : &@driver.TransactionConn?
  priv mut read_replica_driver : &@driver.DatabaseDriver?
  priv mut telemetry_sink : &TelemetrySink?
  priv clock : &Clock
  priv registry : ComputationRegistry
  priv mut scheduler : Scheduler?
  priv mut scheduler_dirty : Bool
  /// What `require_ready` has found nothing missing for. What is registered is never taken away
  /// again.
  priv mut ready_for : HandledWork?
  priv mut engine_error_cause : (Error) -> Error?
  priv condition_handlers : Map[String, async (ConditionCheckContext) -> Bool]
  priv policy_condition_handlers : Map[
    String,
    async (ConditionCheckContext) -> PolicyDecision,
  ]
  priv action_handlers : Map[
    String,
    async (ActionWriteContext, InteractionContext) -> Unit,
  ]
  priv after_dispatch_handlers : Map[
    String,
    Array[async (AfterDispatchContext) -> Map[String, Json]],
  ]
  priv post_commit_handlers : Map[String, Array[PostCommitHandlerEntry]]
  priv transactional_audit_callbacks : Array[TransactionalAuditHandlerEntry]
  priv side_effect_handlers : Map[
    String,
    @kept_events.Receiver[
      SideEffectContext,
      @storage.RecordMutationEvent,
      Json?,
    ],
  ]
  priv extra_side_effects : Array[@core.RecordMutationSideEffect]
  priv hooks : RuntimeHooks
  priv async_hooks : Array[&AsyncTaskLifecycleHook]
  priv setup_hooks : Array[&SetupAcceptanceHook]
  priv pii_erasure_hooks : Array[&PiiErasureHook]
}

///|
/// Constructs a new `Controller` bound to `schema`, `driver`, `clock`, `registry`, and `config`,
/// with optional `read_replica_driver`, `telemetry_sink`, and `blob_store`.
///
/// What a controller computes by goes by its schema, so an application does not bring it:
/// `@computations.new_controller` makes a controller that has the built-in computations.
pub fn Controller::new(
  schema : @core.Schema,
  driver : &@driver.DatabaseDriver,
  _cap : @kernel.Cap,
  clock~ : &Clock = ManualClock::new(),
  registry~ : ComputationRegistry = ComputationRegistry::new(),
  config~ : ControllerConfig = ControllerConfig::default(),
  read_replica_driver~ : &@driver.DatabaseDriver? = None,
  telemetry_sink~ : &TelemetrySink? = None,
  blob_store~ : &@storage.ExternalBlobStore? = None,
) -> Controller {
  let storage = @storage.ERStorage::new(
    schema,
    driver.dialect(),
    blob_store~,
    ignore_unsupported_index_methods=config.ignore_unsupported_index_methods,
  )
  let derived_guard = DerivedFieldGuard::from_schema(schema)
  {
    schema,
    storage,
    derived_guard,
    config,
    driver,
    within: None,
    read_replica_driver,
    telemetry_sink,
    clock,
    registry,
    scheduler: None,
    scheduler_dirty: true,
    ready_for: None,
    engine_error_cause: _err => None,
    condition_handlers: Map([]),
    policy_condition_handlers: Map([]),
    action_handlers: Map([]),
    after_dispatch_handlers: Map([]),
    post_commit_handlers: Map([]),
    transactional_audit_callbacks: [],
    side_effect_handlers: Map([]),
    extra_side_effects: [],
    hooks: RuntimeHooks::of_application([]),
    async_hooks: [],
    setup_hooks: [],
    pii_erasure_hooks: [],
  }
}

///|
/// Configures or clears the optional read-replica driver used by `ReadOnlyQuery` interactions
/// annotated with `ReadConsistency::Replica`.
pub fn Controller::set_read_replica_driver(
  self : Controller,
  driver : &@driver.DatabaseDriver?,
) -> Unit {
  self.read_replica_driver = driver
}

///|
/// Returns the currently configured read-replica driver, if any.
pub fn Controller::read_replica_driver(
  self : Controller,
  _cap : @kernel.Cap,
) -> &@driver.DatabaseDriver? {
  self.read_replica_driver
}

///|
/// Configures or clears the pluggable `TelemetrySink` for `EventPersistence::TelemetryStream`.
pub fn Controller::set_telemetry_sink(
  self : Controller,
  sink : &TelemetrySink?,
) -> Unit {
  self.telemetry_sink = sink
}

///|
/// Returns the currently active `ExternalBlobStore` bound to this controller's storage, if any.
pub fn Controller::blob_store(
  self : Controller,
  _cap : @kernel.Cap,
) -> &@storage.ExternalBlobStore? {
  self.storage.blob_store(@kernel.Cap::mint())
}

///|
/// Reads the payload that `descriptor` (an `@storageMode(ExternalBlobRef)`
/// reference stored in a record) refers to from the `ExternalBlobStore` held by
/// this controller's storage engine. Forwards to `ERStorage::read_external_blob`:
/// read-only, never binds or hands out the store. Raises
/// `@storage.ExternalBlobReadError::NotFound` when no store is bound or nothing
/// is stored at the URI, `@storage.ExternalBlobReadError::Store` when the store
/// itself fails, and `@storage.ExternalBlobReadError::ContentMismatch` when what
/// it holds has not the digest and the length the descriptor tells.
/// A function that is given a context reads by the method of the same name of that context: only
/// that one knows of which errors to take the content out.
pub async fn Controller::read_external_blob(
  self : Controller,
  descriptor : @storage.ExternalBlobDescriptor,
) -> Bytes raise @storage.ExternalBlobReadError {
  self.storage.read_external_blob(self.driver, descriptor)
}

///|
pub fn Controller::register_condition(
  self : Controller,
  name : String,
  handler : async (ConditionCheckContext) -> Bool,
) -> Unit raise RuntimeError {
  require_name_in(
    Condition,
    name,
    declared_condition_handlers(self.schema).map(entry => entry.0),
  )
  self.policy_condition_handlers.remove(name)
  self.condition_handlers.set(name, handler)
}

///|
/// Registers a structured admission policy condition handler returning `PolicyDecision`
/// (`Allow` or `Deny(code~, status_hint~, reason~, params~)`). Overrides any previously
/// registered handler with the same `name`.
pub fn Controller::register_policy_condition(
  self : Controller,
  name : String,
  handler : async (ConditionCheckContext) -> PolicyDecision,
) -> Unit raise RuntimeError {
  require_name_in(
    Condition,
    name,
    declared_condition_handlers(self.schema).map(entry => entry.0),
  )
  self.condition_handlers.remove(name)
  self.policy_condition_handlers.set(name, handler)
}

///|
/// Registers a transactional write action handler for `interaction_name`.
/// Strictly rejects `ActionKind::Get` interactions with `RuntimeError::Unsupported`
/// because read interactions execute `interaction.data` and must never perform fact writes.
pub fn Controller::register_action(
  self : Controller,
  interaction_name : String,
  handler : async (ActionWriteContext, InteractionContext) -> Unit,
) -> Unit raise RuntimeError {
  require_name_in(
    Action,
    interaction_name,
    self.schema.interactions.iter().map(it => it.name).collect(),
  )
  match self.schema.find_interaction(interaction_name) {
    Some(inter) if inter.action.kind == @core.ActionKind::Get =>
      raise RuntimeError::Unsupported(
        "ActionKind::Get interaction '" +
        interaction_name +
        "' is read-only and cannot register a write action handler",
      )
    _ => ()
  }
  self.action_handlers.set(interaction_name, handler)
}

///|
/// Registers a pre-constructed handle with no schema binding behind it. The
/// handle's target is taken as reported, so this entry requires the kernel
/// capability; computations declared in the schema are built through the
/// registered factories instead, whose handles are checked against their binding.
pub fn Controller::register_computation(
  self : Controller,
  cap : @kernel.Cap,
  handle : &ComputationHandle,
) -> Unit {
  self.registry.register_handle(cap, handle)
  self.scheduler_dirty = true
}

///|
/// Offers an application-built handle for a computation the schema declares as
/// asynchronous; see `ComputationRegistry::register_declared_handle`. Nothing
/// the handle reports is trusted: when handles are resolved, a handle whose
/// target has no asynchronous computation binding in the schema fails setup.
pub fn Controller::register_declared_computation(
  self : Controller,
  handle : &ComputationHandle,
) -> Unit {
  self.registry.register_declared_handle(handle)
  self.scheduler_dirty = true
}

///|
pub fn Controller::register_computation_factory(
  self : Controller,
  kind_key : String,
  factory : ComputationBuilder,
) -> Unit raise RuntimeError {
  require_name_in(ComputationFactory, kind_key, computation_kind_keys)
  self.registry.register_factory(kind_key, factory)
  self.scheduler_dirty = true
}

///|
/// Registers a binding-aware computation factory builder on this controller's registry
/// (takes precedence over `register_computation_factory`, exposing `join_key` & `version`).
pub fn Controller::register_computation_binding_factory(
  self : Controller,
  kind_key : String,
  factory : ComputationBindingBuilder,
) -> Unit raise RuntimeError {
  require_name_in(ComputationFactory, kind_key, computation_kind_keys)
  self.registry.register_binding_factory(kind_key, factory)
  self.scheduler_dirty = true
}

///|
/// Registers one factory for the operator kinds, which is given the schema of this controller
/// (`ComputationRegistry::register_schema_factory`).
pub fn Controller::register_computation_schema_factory(
  self : Controller,
  kind_keys : ArrayView[String],
  factory : SchemaComputationFactory,
) -> Unit raise RuntimeError {
  for kind_key in kind_keys {
    require_name_in(ComputationFactory, kind_key, computation_kind_keys)
  }
  self.registry.register_schema_factory(kind_keys, factory)
  self.scheduler_dirty = true
}

///|
pub fn Controller::register_custom_computation_factory(
  self : Controller,
  custom_name : String,
  factory : ComputationBuilder,
) -> Unit raise RuntimeError {
  require_name_in(
    CustomComputation,
    custom_name,
    custom_computation_names(self.schema),
  )
  self.registry.register_custom_factory(custom_name, factory)
  self.scheduler_dirty = true
}

///|
/// Registers a binding-aware factory builder for a named `Custom` computation operator.
pub fn Controller::register_custom_computation_binding_factory(
  self : Controller,
  custom_name : String,
  factory : ComputationBindingBuilder,
) -> Unit raise RuntimeError {
  require_name_in(
    CustomComputation,
    custom_name,
    custom_computation_names(self.schema),
  )
  self.registry.register_custom_binding_factory(custom_name, factory)
  self.scheduler_dirty = true
}

///|
/// Registers `hook` and tells it the schema it runs for (`on_registered`).
///
/// It is a hook of the application, whatever it hands its calls on to: once its
/// `on_schedule_timer` has given way to another task, every other use of the context
/// the timer is asked of is refused until it ends.
pub fn Controller::register_hook(
  self : Controller,
  hook : &RuntimeHook,
) -> Unit {
  hook.on_registered(self.schema)
  self.hooks.push(hook, of_kernel=false)
}

///|
/// As `register_hook`, for an engine of the kernel, whose `on_schedule_timer` runs no code of the
/// application: what else is asked of the context waits for it, as for any statement of a write.
pub fn Controller::register_engine_hook(
  self : Controller,
  _cap : @kernel.Cap,
  hook : &RuntimeHook,
) -> Unit {
  hook.on_registered(self.schema)
  self.hooks.push(hook, of_kernel=true)
}

///|
fn extract_dep_source_record_name(src : String) -> String? {
  if src.has_prefix("global:") || src.has_prefix("dict:") {
    return None
  }
  let stripped = if src.has_prefix("properties:") {
    src[11:].to_owned()
  } else if src.has_prefix("property:") {
    src[9:].to_owned()
  } else if src.has_prefix("relation:") {
    src[9:].to_owned()
  } else if src.has_prefix("entity:") {
    src[7:].to_owned()
  } else if src.has_prefix("record:") {
    src[7:].to_owned()
  } else if src.has_prefix("event:") {
    src[6:].to_owned()
  } else {
    src
  }
  if stripped.length() == 0 {
    return None
  }
  let chars = stripped.to_array()
  for i = 0; i < chars.length(); i = i + 1 {
    if chars[i] == '.' {
      let head = stripped[:i].to_owned()
      return if head.length() > 0 { Some(head) } else { None }
    }
  }
  Some(stripped)
}

///|
/// Computes the set of entities that require conservative `FullSnapshot` pre-reads due to
/// dynamically registered runtime consumers not visible to `Schema::compile` Pass 3:
/// - `RecordMutationSideEffect`s registered via `register_record_mutation_side_effect`
///   matching `Update`/`Any`.
/// - ALL `ComputationHandle`s registered via `register_computation` or
///   `register_declared_computation` (regardless of whether their target overlaps a `Schema`
///   declaration such as a `Custom(...)` placeholder), covering all `data_dep_sources`,
///   `event_dep_sources`, and the host entity of `Property`/`Properties` targets.
fn Controller::compute_dynamic_full_old_record_entities(
  self : Controller,
  force_full_old_record~ : Bool = false,
) -> Map[String, Bool] {
  let full_map : Map[String, Bool] = Map([])
  if force_full_old_record {
    full_map.set("*", true)
    return full_map
  }
  let mark = fn(rec_name : String) -> Unit {
    if rec_name == "*" {
      for ename in self.storage.table_map(@kernel.Cap::mint()).entity_order {
        full_map.set(ename, true)
      }
      return
    }
    full_map.set(rec_name, true)
    let base = self.storage
      .table_map(@kernel.Cap::mint())
      .resolve_base_entity_name(rec_name)
    full_map.set(base, true)
  }
  for se in self.extra_side_effects {
    if mutation_kind_matches(se.mutation_types, @core.MutationEventKind::Update) {
      mark(se.record_name)
    }
  }
  for h in self.registry.registered_handles() {
    match h.target() {
      ComputationTarget::Property(entity~, ..) => mark(entity)
      ComputationTarget::Properties(record~, ..) => mark(record)
      ComputationTarget::Global(_)
      | ComputationTarget::Entity(_)
      | ComputationTarget::Relation(_) => ()
    }
    for dep in h.data_dep_sources() {
      match extract_dep_source_record_name(dep) {
        Some(rname) => mark(rname)
        None => ()
      }
    }
    for dep in h.event_dep_sources() {
      match extract_dep_source_record_name(dep) {
        Some(rname) => mark(rname)
        None => ()
      }
    }
  }
  full_map
}

///|
/// Resolves the effective `UpdateOldRecordPolicy` for `entity_name` from compiled column liveness:
/// returns `FullSnapshot` when any registered `RuntimeHook` returns
/// `requires_full_old_record == true`, when a dynamically registered `RecordMutationSideEffect`
/// watches `Update`/`Any` on `entity_name`, or when any `ComputationHandle` registered with
/// `register_computation` or `register_declared_computation` targets a property on
/// `entity_name` or subscribes to `entity_name`; otherwise returns `PlanDriven`.
pub fn Controller::effective_update_old_record_policy(
  self : Controller,
  entity_name : String,
) -> @storage.UpdateOldRecordPolicy {
  let full_map = self.compute_dynamic_full_old_record_entities()
  resolve_runtime_update_policy(
    self.storage,
    self.hooks,
    Some(full_map),
    entity_name,
  )
}

///|
/// Registers a purely additive `AsyncTaskLifecycleHook` for cross-transaction
/// asynchronous computation engines without affecting existing `RuntimeHook` implementations.
pub fn Controller::register_async_hook(
  self : Controller,
  hook : &AsyncTaskLifecycleHook,
) -> Unit {
  self.async_hooks.push(hook)
}

///|
/// Registers a purely additive `SetupAcceptanceHook` for schema migration acceptance
/// and manifest lifecycle coordination.
pub fn Controller::register_setup_hook(
  self : Controller,
  hook : &SetupAcceptanceHook,
) -> Unit {
  self.setup_hooks.push(hook)
}

///|
/// Registers a purely additive `PiiErasureHook` so downstream modules (such as `_Outbox_`)
/// can participate atomically in `@pii` subject erasure inside the erasure transaction.
/// Tells it the schema it runs for (`on_registered`).
pub fn Controller::register_pii_erasure_hook(
  self : Controller,
  hook : &PiiErasureHook,
) -> Unit {
  hook.on_registered(self.schema)
  self.pii_erasure_hooks.push(hook)
}

///|
/// Invokes all registered `PiiErasureHook::on_erase_subject_with_context` callbacks
/// inside an active transaction `tx`, returning the total number of erased
/// rows reported. Legacy hooks implementing only `on_erase_subject` are dispatched
/// automatically via the trait's default implementation. Each hook is given a context of its own.
///
/// The kernel capability parameter keeps it inside this module: it is the second half of an
/// erasure, and called alone it would leave the fact rows as they were.
pub async fn Controller::notify_pii_erasure_hooks_with_context_in_tx(
  self : Controller,
  _cap : @kernel.Cap,
  tx : &@driver.TransactionConn,
  ctx : PiiErasureHookContext,
) -> Int32 raise RuntimeError {
  let mut total = 0
  for hook in self.pii_erasure_hooks {
    total = total + hook.on_erase_subject_with_context(tx, ctx.detached())
  }
  total
}

///|
/// Returns the relational storage handle this controller built from its schema.
/// The kernel capability parameter keeps the handle inside this module: code
/// outside the module cannot mint the capability and therefore cannot reach the
/// storage handle through a controller.
pub fn Controller::storage(
  self : Controller,
  _cap : @kernel.Cap,
) -> @storage.ERStorage {
  self.storage
}

///|
/// The context in which the output of `owner` is made inside `tx` outside the
/// propagation of a dispatch: when a migration makes it anew, and when the
/// result of an asynchronous task is applied. A timer the computation asks for
/// goes to the hooks of this controller, as in a dispatch, and so is stored in
/// `tx` by whichever of them stores timers. The hooks hear of nothing else
/// through it, and what they need of a row before it is updated is not asked,
/// for a context made by `new` always reads the whole row.
pub fn Controller::rebuild_context(
  self : Controller,
  cap : @kernel.Cap,
  tx~ : &@driver.TransactionConn,
  now_ms~ : Int64,
  owner~ : ComputationOwner,
) -> ComputationContext {
  {
    ..ComputationContext::new(
      cap,
      storage=self.storage,
      tx~,
      now_ms~,
      active_owner=Some(owner),
    ),
    hooks: self.hooks,
  }
}

///|
/// Returns the underlying database driver bound to this controller for migration orchestration.
pub fn Controller::driver(
  self : Controller,
  _cap : @kernel.Cap,
) -> &@driver.DatabaseDriver {
  self.driver
}

///|
/// This controller as a callback that runs inside `tx` is given it: what it reads is read through
/// `tx`, so also what `tx` has written and not committed, and never waits for it. Whatever has to
/// open a transaction of its own, or to write, is refused at once with
/// `Driver(DriverError::TransactionCapability(_))`, and so is a read once `tx` has ended.
pub fn Controller::reading_in(
  self : Controller,
  _cap : @kernel.Cap,
  tx : &@driver.TransactionConn,
) -> Controller {
  {
    ..self,
    driver: ReadsWithin::{ tx, capabilities: self.driver.capabilities(), },
    within: Some(tx),
    read_replica_driver: None,
  }
}

///|
/// Refuses `what` to a controller made by `reading_in`, for what does not always come to open a
/// transaction, or runs what is meant for a time after the commit.
fn Controller::refuse_within(
  self : Controller,
  what : String,
) -> Unit raise RuntimeError {
  if self.within is Some(_) {
    raise RuntimeError::Driver(
      @driver.DriverError::TransactionCapability(refusal_within(what)),
    )
  }
}

///|
/// What the reads of this controller go through.
fn Controller::reader(self : Controller) -> ReadExecutor {
  match self.within {
    Some(tx) => ReadExecutor::Tx(tx)
    None => ReadExecutor::Driver(self.driver)
  }
}

///|
/// Resolves all computation handles attached to this controller's schema and registry.
pub fn Controller::resolved_handles(
  self : Controller,
) -> Array[&ComputationHandle] raise RuntimeError {
  self.registry.resolve_schema_handles(self.schema)
}

///|
/// Clears the cached topological scheduler so the next operation rebuilds it cleanly.
pub fn Controller::reset_scheduler(self : Controller) -> Unit {
  self.scheduler = None
  self.scheduler_dirty = true
}

///|
/// Builds or refreshes the controller's in-memory topological scheduler without executing
/// physical DDL or mutating persisted computation outputs.
pub fn Controller::initialize_scheduler_only(
  self : Controller,
) -> Scheduler raise RuntimeError {
  self.ensure_scheduler()
}

///|
/// Returns the SQL dialect of the underlying database driver bound to this controller.
pub fn Controller::dialect(self : Controller) -> @driver.Dialect {
  self.driver.dialect()
}

///|
/// Returns the driver capabilities of the underlying database driver bound to this controller.
pub fn Controller::capabilities(self : Controller) -> @driver.DriverCapability {
  self.driver.capabilities()
}

///|
/// What an attempt of a framework transaction has read and written. If the attempt fails, the
/// secret values among it are redacted from its error, so a row and an event belong here before
/// anything that comes after them can fail.
pub struct AttemptRecords {
  /// The mutation events of the attempt.
  events : Array[@storage.RecordMutationEvent]
  priv controller : Controller
  priv secret_values : @secret_values.SecretValues
}

///|
/// Notes a row the attempt has read.
pub fn AttemptRecords::has_read(
  self : AttemptRecords,
  _cap : @kernel.Cap,
  record_name : String,
  record : @storage.Record,
) -> Unit {
  append_record_secret_values(
    self.controller.schema.plan(),
    self.controller.storage.table_map(@kernel.Cap::mint()),
    record_name,
    record,
    self.secret_values,
  )
}

///|
/// `text` without the secret values of the rows the attempt has read.
pub fn AttemptRecords::redacted(
  self : AttemptRecords,
  _cap : @kernel.Cap,
  text : String,
) -> String {
  self.secret_values.redact(text)
}

///|
/// Executes `f` inside a retryable framework database transaction reusing the controller's
/// authoritative isolation upgrade (`RequireSerializableRetry`) and conflict retry engine.
/// Each attempt is given records of its own (`AttemptRecords`).
pub async fn[T] Controller::run_in_retryable_framework_transaction(
  self : Controller,
  _cap : @kernel.Cap,
  operation : String,
  f : async (
    &@driver.TransactionConn,
    @driver.IsolationLevel,
    Int32,
    AttemptRecords,
  ) -> T,
  options~ : DispatchOptions = DispatchOptions::default(),
) -> @committed.Committed[(T, Int32, @driver.IsolationLevel)] raise RuntimeError {
  run_with_transaction_retry(
    self.driver,
    operation,
    options,
    async fn(tx, isolation, attempt) {
      let secret_values = @secret_values.SecretValues::new()
      self.with_attempt_events(operation, secret_values~, async fn(events) {
        f(tx, isolation, attempt, { events, controller: self, secret_values, })
      })
    },
    on_rollback=fn(tid) { self.notify_rollback(tid) },
  ) catch {
    err => raise redact_runtime_error(err, @secret_values.SecretValues::new())
  }
}

///|
/// Invokes all registered `RuntimeHook::on_rollback` callbacks after a transaction
/// or savepoint attempt rolls back so per-transaction ephemeral hook state is cleaned up.
pub fn Controller::notify_rollback(self : Controller, tx_id : Int64) -> Unit {
  for hook in self.hooks {
    (hook.on_rollback)(tx_id)
  }
}

///|
/// Runs `f` in a transaction of the framework's own, and runs it again when the transaction has
/// lost to another or a computation asks for `Serializable`. The array `f` is given is for its
/// mutation events (`with_attempt_events`).
async fn[T] Controller::in_own_transaction(
  self : Controller,
  operation : String,
  f : async (&@driver.TransactionConn, Array[@storage.RecordMutationEvent]) -> T,
  driver~ : &@driver.DatabaseDriver = self.driver,
) -> @committed.Committed[T] raise RuntimeError {
  run_with_transaction_retry(
    driver,
    operation,
    DispatchOptions::default(),
    async fn(tx, _isolation, _attempt) {
      self.with_attempt_events(operation, async fn(events) { f(tx, events) })
    },
    on_rollback=fn(tid) { self.notify_rollback(tid) },
  ).then(done => @committed.Committed::new(done.0))
}

///|
/// Runs `f`, which is the application's and is not run a second time, in one transaction. The array
/// it is given is for its mutation events (`with_attempt_events`).
async fn[T] Controller::with_hooked_transaction(
  self : Controller,
  operation : String,
  f : async (&@driver.TransactionConn, Array[@storage.RecordMutationEvent]) -> T,
  isolation~ : @driver.IsolationLevel = @driver.IsolationLevel::ReadCommitted,
) -> @committed.Committed[T] {
  let mut tx_id_opt : Int64? = None
  errdefer (match tx_id_opt {
    Some(tid) => self.notify_rollback(tid)
    None => ()
  })
  @committed.Committed::new(
    @driver.with_transaction(@kernel.Cap::mint(), self.driver, isolation~, async fn(
      tx,
    ) {
      tx_id_opt = Some(tx.tx_id())
      self.with_attempt_events(operation, async fn(events) { f(tx, events) })
    }),
  )
}

///|
/// Propagates `events` through the controller's topological `Scheduler` inside an active
/// transaction `tx`. When `from_computation_id` is supplied, propagation starts strictly
/// downstream of that producer node (`topo_rank + 1`) to prevent self-retriggering loops.
/// When `run_before_commit` is true (default), invokes `RuntimeHook::before_commit` after
/// propagation completes. `now_ms` is the clock value of the propagation (read from the
/// controller's `Clock` when omitted); a caller that already took the transaction's clock
/// reading passes it, so that every row the transaction inserts gets the same value for a
/// `DefaultValueSpec::NowMs` column.
pub async fn Controller::propagate_mutations_in_tx(
  self : Controller,
  _cap : @kernel.Cap,
  tx : &@driver.TransactionConn,
  events : Array[@storage.RecordMutationEvent],
  from_computation_id~ : String? = None,
  run_before_commit~ : Bool = true,
  now_ms~ : Int64? = None,
) -> Unit raise RuntimeError {
  let sched = self.ensure_scheduler()
  let now_ms = now_ms.unwrap_or(self.clock.now_ms())
  let start_rank : Int32 = match from_computation_id {
    Some(cid) =>
      match sched.source_map.find_node(cid) {
        Some(node) => sched.source_map.topo_rank[node.node_id.index] + 1
        None => 0
      }
    None => 0
  }
  sched.propagate_with_async_hooks(
    self.storage,
    tx,
    now_ms,
    events,
    self.hooks,
    self.async_hooks,
    start_rank~,
  )
  if run_before_commit {
    self.notify_before_commit_in_tx(@kernel.Cap::mint(), tx, events)
  }
}

///|
/// Propagates `events` through the controller's topological `Scheduler` inside an active
/// transaction `tx`, followed by bounded-depth Phase 1 hook waves (`after_propagation_before_finalize`)
/// so chained `ExternalProcess` triggers and scheduled-trigger cascades converge atomically in the
/// same database transaction.
///
/// Raises `RuntimeError::ComputationFailed` if Phase 1 hooks continue triggering new mutations
/// beyond `max_chain_depth` (default `8`), rolling back cyclic workflow configurations.
pub async fn Controller::propagate_mutations_with_phase1_in_tx(
  self : Controller,
  _cap : @kernel.Cap,
  tx : &@driver.TransactionConn,
  events : Array[@storage.RecordMutationEvent],
  now_ms~ : Int64? = None,
  from_computation_id~ : String? = None,
  max_chain_depth~ : Int32 = 8,
  run_before_commit~ : Bool = true,
) -> Unit raise RuntimeError {
  errdefer self.notify_rollback(tx.tx_id())
  if max_chain_depth < 0 {
    raise RuntimeError::ComputationFailed(
      computation="external_process_chain",
      message="max_chain_depth must be non-negative",
    )
  }
  let sched = self.ensure_scheduler()
  let effective_now = now_ms.unwrap_or(self.clock.now_ms())
  let start_rank : Int32 = match from_computation_id {
    Some(cid) =>
      match sched.source_map.find_node(cid) {
        Some(node) => sched.source_map.topo_rank[node.node_id.index] + 1
        None => 0
      }
    None => 0
  }
  let dyn_full = self.compute_dynamic_full_old_record_entities()
  sched.propagate_with_async_hooks(
    self.storage,
    tx,
    effective_now,
    events,
    self.hooks,
    self.async_hooks,
    start_rank~,
    full_old_record_entities=Some(dyn_full),
  )

  if self.hooks.length() > 0 && events.length() > 0 {
    let mut depth = 0
    let mut wave_input = events.copy()
    while wave_input.length() > 0 {
      let phase1_ctx = ComputationContext::for_runtime_hook(
        storage=self.storage,
        tx~,
        now_ms=effective_now,
        hooks=self.hooks,
      )
      let phase1_wave : Array[@storage.RecordMutationEvent] = []
      self.ask_phase1_hooks(phase1_ctx, wave_input, phase1_wave)
      if phase1_wave.length() == 0 {
        break
      }
      if depth >= max_chain_depth {
        raise RuntimeError::ComputationFailed(
          computation="external_process_chain",
          message="chained external process propagation exceeded max_chain_depth (\{max_chain_depth})",
        )
      }
      depth += 1
      let seed_len = phase1_wave.length()
      for i = 0; i < seed_len; i = i + 1 {
        events.push(phase1_wave[i])
      }
      sched.propagate_with_async_hooks(
        self.storage,
        tx,
        effective_now,
        phase1_wave,
        self.hooks,
        self.async_hooks,
        full_old_record_entities=Some(dyn_full),
      )
      let next_wave : Array[@storage.RecordMutationEvent] = []
      for i = seed_len; i < phase1_wave.length(); i = i + 1 {
        events.push(phase1_wave[i])
        next_wave.push(phase1_wave[i])
      }
      wave_input = next_wave
    }
  }

  if run_before_commit {
    self.notify_before_commit_in_tx(@kernel.Cap::mint(), tx, events)
  }
}

///|
/// Invokes all registered `RuntimeHook::before_commit` callbacks inside an active transaction `tx`.
/// The only place that does. Each hook, the framework's own engines among them, is given
/// events of its own: what it does to them reaches neither the next hook nor what is read
/// from `events` afterwards.
pub async fn Controller::notify_before_commit_in_tx(
  self : Controller,
  _cap : @kernel.Cap,
  tx : &@driver.TransactionConn,
  events : Array[@storage.RecordMutationEvent],
) -> Unit raise RuntimeError {
  for hook in self.hooks {
    (hook.before_commit)(tx, detached_events(events))
  }
}

///|
/// Returns the current timestamp in Unix epoch milliseconds from this controller's injected `Clock`.
pub fn Controller::now_ms(self : Controller) -> Int64 {
  self.clock.now_ms()
}

///|
/// Triggers time-dependent computations (such as `RealTime` handles subscribing to
/// `clock_tick_event_record_name` / `"_ClockTick_"`) inside a single atomic transaction
/// using the controller's injected `Clock`, returning all resulting derived mutation events.
///
/// Raises `RuntimeError::AfterCommitFailed` when they have committed and a hook that was told so
/// raised an error.
pub async fn Controller::recompute_time_dependent(
  self : Controller,
) -> Array[@storage.RecordMutationEvent] raise RuntimeError {
  self.require_ready(@kernel.Cap::mint(), "recompute_time_dependent", Compute)
  let sched = self.ensure_scheduler()
  let now_ms = self.clock.now_ms()
  let committed = self.in_own_transaction("recompute_time_dependent", async fn(
    tx,
    tx_events,
  ) {
    let tick_fields : Map[String, @driver.SqlValue] = Map([])
    tick_fields.set("now_ms", @driver.SqlValue::Int(now_ms))
    let tick_event = @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Update,
      record_name=clock_tick_event_record_name,
      record_id=now_ms.to_string(),
      record=Some(@storage.Record::new(fields=tick_fields)),
      old_record=None,
      changed_keys=["now_ms"],
    )
    tx_events.push(tick_event)
    sched.propagate_with_async_hooks(
      self.storage,
      tx,
      now_ms,
      tx_events,
      self.hooks,
      self.async_hooks,
    )
    let derived_events : Array[@storage.RecordMutationEvent] = []
    for i = 1; i < tx_events.length(); i = i + 1 {
      derived_events.push(tx_events[i])
    }
    self.notify_before_commit_in_tx(@kernel.Cap::mint(), tx, derived_events)
    (@kept_events.KeptEvents::new(derived_events), derived_events)
  }) catch {
    err => raise lift_runtime_error("recompute_time_dependent", err)
  }
  self.told_events(
    self.value_of_committed(committed, _events => "recompute_time_dependent"),
  )
}

///|
/// Returns the number of registered/resolved computation handles attached to this controller.
pub fn Controller::computation_count(self : Controller) -> Int32 {
  let handles = self.registry.resolve_schema_handles(self.schema) catch {
    _ => self.registry.registered_handles()
  }
  handles.length()
}

///|
fn Controller::ensure_scheduler(
  self : Controller,
) -> Scheduler raise RuntimeError {
  match self.scheduler {
    Some(sched) if !self.scheduler_dirty => sched
    _ => {
      let handles = self.registry.resolve_schema_handles(self.schema)
      let sched = Scheduler::new_with_schema(
        @kernel.Cap::mint(),
        handles,
        self.schema,
      )
      self.scheduler = Some(sched)
      self.scheduler_dirty = false
      sched
    }
  }
}

///|
/// Asks for the transaction to be run again at `Serializable`
/// (`RuntimeError::RequireSerializableRetry`) when `computation_id` needs that and `tx` runs at
/// less. For whoever writes what a computation gives without going through a propagation.
pub fn Controller::require_isolation_of(
  self : Controller,
  _cap : @kernel.Cap,
  tx : &@driver.TransactionConn,
  computation_id : String,
) -> Unit raise RuntimeError {
  if computations_at_serializable(self.schema).contains(computation_id) {
    require_serializable(tx, computation_id)
  }
}

///|
/// Builds and validates the acyclic `ComputationSourceMap` for this controller,
/// raising `RuntimeError::CyclicComputationDependency` on any cycle.
///
/// It is made anew by each call and is the caller's own: this controller does not run by it.
pub fn Controller::build_source_map(
  self : Controller,
) -> ComputationSourceMap raise RuntimeError {
  let sched = self.ensure_scheduler()
  ComputationSourceMap::build_with_schema(sched.handles, self.schema)
}

///|
/// Returns the total `(event, handle)` candidate wakeups routed during the most recent
/// scheduler propagation run on this controller (returns `0` before any propagation).
pub fn Controller::last_routed_candidate_count(self : Controller) -> Int32 {
  match self.scheduler {
    Some(sched) => sched.last_routed_candidate_count()
    None => 0
  }
}

///|
/// Returns the deduplicated computation IDs woken during the most recent scheduler
/// propagation run on this controller.
pub fn Controller::last_routed_computation_ids(
  self : Controller,
) -> Array[String] {
  match self.scheduler {
    Some(sched) => sched.last_routed_computation_ids()
    None => []
  }
}

///|
fn lift_runtime_error(op_name : String, err : Error) -> RuntimeError {
  match err {
    RuntimeError::UnknownInteraction(x) => RuntimeError::UnknownInteraction(x)
    RuntimeError::InvalidPayload(interaction~, detail~) =>
      RuntimeError::InvalidPayload(interaction~, detail~)
    RuntimeError::AdmissionDenied(
      interaction~,
      condition~,
      reason~,
      code~,
      status_hint~,
      params~,
    ) =>
      RuntimeError::AdmissionDenied(
        interaction~,
        condition~,
        reason~,
        code~,
        status_hint~,
        params~,
      )
    RuntimeError::ActionRejected(
      interaction~,
      code~,
      message~,
      status_hint~,
      retryable~,
      params~,
    ) =>
      RuntimeError::ActionRejected(
        interaction~,
        code~,
        message~,
        status_hint~,
        retryable~,
        params~,
      )
    RuntimeError::ActionFailed(interaction~, message~) =>
      RuntimeError::ActionFailed(interaction~, message~)
    RuntimeError::DerivedFieldWriteForbidden(entity~, field~) =>
      RuntimeError::DerivedFieldWriteForbidden(entity~, field~)
    RuntimeError::CyclicComputationDependency(cycle) =>
      RuntimeError::CyclicComputationDependency(cycle)
    RuntimeError::DuplicateComputation(cid) =>
      RuntimeError::DuplicateComputation(cid)
    RuntimeError::Storage(e) => RuntimeError::Storage(e)
    RuntimeError::Driver(e) => RuntimeError::Driver(e)
    RuntimeError::ComputationFailed(computation~, message~) =>
      RuntimeError::ComputationFailed(computation~, message~)
    RuntimeError::Unsupported(s) => RuntimeError::Unsupported(s)
    RuntimeError::ManifestMismatch(
      declared_model_hash~,
      database_model_hash~,
      message~,
    ) =>
      RuntimeError::ManifestMismatch(
        declared_model_hash~,
        database_model_hash~,
        message~,
      )
    RuntimeError::UnfinishedMigration(
      migration_id~,
      target_model_hash~,
      phase~,
      changed~,
      message~,
    ) =>
      RuntimeError::UnfinishedMigration(
        migration_id~,
        target_model_hash~,
        phase~,
        changed~,
        message~,
      )
    RuntimeError::UnfinishedWork(found~, message~) =>
      RuntimeError::UnfinishedWork(found~, message~)
    RuntimeError::UnclaimedRows(found~, message~) =>
      RuntimeError::UnclaimedRows(found~, message~)
    RuntimeError::KeeperMissing(computation~, work~) =>
      RuntimeError::KeeperMissing(computation~, work~)
    RuntimeError::UnknownHandlerName(kind~, name~, similar~) =>
      RuntimeError::UnknownHandlerName(kind~, name~, similar~)
    RuntimeError::HandlersMissing(needed_by~, missing~) =>
      RuntimeError::HandlersMissing(needed_by~, missing~)
    RuntimeError::SequenceExhausted(sequence~, scope~) =>
      RuntimeError::SequenceExhausted(sequence~, scope~)
    RuntimeError::AfterCommitFailed(operation~, failures~) =>
      RuntimeError::AfterCommitFailed(operation~, failures~)
    RuntimeError::RetentionIncomplete(report~, error~) =>
      RuntimeError::RetentionIncomplete(report~, error~)
    RuntimeError::ConcurrencyConflict(kind~, entity~, record_id~, detail~) =>
      RuntimeError::ConcurrencyConflict(kind~, entity~, record_id~, detail~)
    RuntimeError::RetryableWriteConflict(reason~) =>
      RuntimeError::RetryableWriteConflict(reason~)
    RuntimeError::RequireSerializableRetry(reason~) =>
      RuntimeError::RequireSerializableRetry(reason~)
    RuntimeError::TransactionRetryExhausted(
      operation~,
      attempts~,
      isolation~,
      last_error~,
    ) =>
      RuntimeError::TransactionRetryExhausted(
        operation~,
        attempts~,
        isolation~,
        last_error~,
      )
    RuntimeError::Idempotency(
      code~,
      scope_namespace~,
      idempotency_key~,
      interaction~,
      message~,
    ) =>
      RuntimeError::Idempotency(
        code~,
        scope_namespace~,
        idempotency_key~,
        interaction~,
        message~,
      )
    RuntimeError::NestedDispatch(
      outer_interaction~,
      nested_interaction~,
      message~,
    ) =>
      RuntimeError::NestedDispatch(
        outer_interaction~,
        nested_interaction~,
        message~,
      )
    RuntimeError::BusinessTransactionBoundary(
      code~,
      business_transaction_name~,
      message~,
    ) =>
      RuntimeError::BusinessTransactionBoundary(
        code~,
        business_transaction_name~,
        message~,
      )
    RuntimeError::InsufficientIsolation(
      interaction~,
      required~,
      actual~,
      business_transaction_name~,
    ) =>
      RuntimeError::InsufficientIsolation(
        interaction~,
        required~,
        actual~,
        business_transaction_name~,
      )
    RuntimeError::PostCommitRerun(
      code~,
      record_name~,
      record_id~,
      business_transaction_name~,
      message~,
    ) =>
      RuntimeError::PostCommitRerun(
        code~,
        record_name~,
        record_id~,
        business_transaction_name~,
        message~,
      )
    @storage.StorageError::UnknownEntity(e) =>
      RuntimeError::Storage(@storage.StorageError::UnknownEntity(e))
    @storage.StorageError::UnknownProperty(entity~, property~) =>
      RuntimeError::Storage(
        @storage.StorageError::UnknownProperty(entity~, property~),
      )
    @storage.StorageError::UnknownRelation(owner~, relation~) =>
      RuntimeError::Storage(
        @storage.StorageError::UnknownRelation(owner~, relation~),
      )
    @storage.StorageError::RecordNotFound(entity~, id~) =>
      RuntimeError::Storage(@storage.StorageError::RecordNotFound(entity~, id~))
    @storage.StorageError::UniqueConstraintViolation(
      entity~,
      constraint~,
      violation_code~,
      message~,
    ) =>
      RuntimeError::Storage(
        @storage.StorageError::UniqueConstraintViolation(
          entity~,
          constraint~,
          violation_code~,
          message~,
        ),
      )
    @storage.StorageError::NonNullConstraintViolation(
      entity~,
      constraint~,
      property~,
      violation_code~,
      message~,
    ) =>
      RuntimeError::Storage(
        @storage.StorageError::NonNullConstraintViolation(
          entity~,
          constraint~,
          property~,
          violation_code~,
          message~,
        ),
      )
    @storage.StorageError::CheckConstraintViolation(
      entity~,
      constraint~,
      violation_code~,
      message~,
    ) =>
      RuntimeError::Storage(
        @storage.StorageError::CheckConstraintViolation(
          entity~,
          constraint~,
          violation_code~,
          message~,
        ),
      )
    @storage.StorageError::Driver(d) => RuntimeError::Driver(d)
    @storage.ExternalBlobReadError::Store(e) => lift_runtime_error(op_name, e)
    @storage.StorageError::OlderInternalState(key~, message~) =>
      RuntimeError::Storage(
        @storage.StorageError::OlderInternalState(key~, message~),
      )
    @storage.StorageError::InvalidRecord(s) =>
      RuntimeError::Storage(@storage.StorageError::InvalidRecord(s))
    @storage.StorageError::InvalidQuery(s) =>
      RuntimeError::Storage(@storage.StorageError::InvalidQuery(s))
    @storage.StorageError::Unsupported(s) =>
      RuntimeError::Storage(@storage.StorageError::Unsupported(s))
    @driver.DriverError::ConnectionFailed(s) =>
      RuntimeError::Driver(@driver.DriverError::ConnectionFailed(s))
    @driver.DriverError::QueryFailed(sqlstate~, message~) =>
      RuntimeError::Driver(
        @driver.DriverError::QueryFailed(sqlstate~, message~),
      )
    @driver.DriverError::UniqueViolation(constraint~, message~) =>
      RuntimeError::Driver(
        @driver.DriverError::UniqueViolation(constraint~, message~),
      )
    @driver.DriverError::CheckViolation(constraint~, message~) =>
      RuntimeError::Driver(
        @driver.DriverError::CheckViolation(constraint~, message~),
      )
    @driver.DriverError::ForeignKeyViolation(message~) =>
      RuntimeError::Driver(@driver.DriverError::ForeignKeyViolation(message~))
    @driver.DriverError::NotNullViolation(column~, message~) =>
      RuntimeError::Driver(
        @driver.DriverError::NotNullViolation(column~, message~),
      )
    @driver.DriverError::RetryableConflict(sqlstate~, message~) =>
      RuntimeError::Driver(
        @driver.DriverError::RetryableConflict(sqlstate~, message~),
      )
    @driver.DriverError::TransactionCapability(s) =>
      RuntimeError::Driver(@driver.DriverError::TransactionCapability(s))
    @driver.DriverError::ConnectionBusy(s) =>
      RuntimeError::Driver(@driver.DriverError::ConnectionBusy(s))
    @driver.DriverError::Closed =>
      RuntimeError::Driver(@driver.DriverError::Closed)
    @driver.DriverError::Unsupported(s) =>
      RuntimeError::Driver(@driver.DriverError::Unsupported(s))
    other =>
      RuntimeError::ActionFailed(interaction=op_name, message=other.to_string())
  }
}

///|
/// Raises `KeeperMissing` for a computation that is known to leave work to a hook
/// (`ComputationHandle::needs_keeper`) which no hook of this controller keeps. What only shows
/// when a computation runs is refused there.
///
/// It runs before anything is written. Computations that make no graph at all are not judged
/// here: `setup` raises what is wrong with them when it comes to them, after the hooks have
/// compared their definitions with the schema, which tells more.
fn Controller::require_keepers(self : Controller) -> Unit raise RuntimeError {
  let scheduler = self.ensure_scheduler() catch { _ => return }
  for handle in scheduler.handles {
    match handle.needs_keeper() {
      Some(Timers) => self.hooks.require_timer_keeper(handle.id())
      Some(AsyncTasks) =>
        require_one_task_keeper(
          self.hooks,
          self.async_hooks,
          handle.id(),
          handle.target(),
        )
      None => ()
    }
  }
}

///|
/// Executes controller setup under an explicit `SetupMode` (`Default`, `Install`, or `Attach`),
/// coordinating any registered `SetupAcceptanceHook`s while preserving `Controller::setup` semantics.
pub async fn Controller::setup_with_mode(
  self : Controller,
  mode : SetupMode,
  ignore_unsupported_index_methods~ : Bool = false,
) -> Unit raise RuntimeError {
  self.setup_on(
    @kernel.Cap::mint(),
    self.driver,
    mode,
    ignore_unsupported_index_methods~,
  )
}

///|
/// `setup_with_mode` by statements on `driver`, which is that of this controller or its connection
/// held by the caller.
pub async fn Controller::setup_on(
  self : Controller,
  cap : @kernel.Cap,
  driver : &@driver.DatabaseDriver,
  mode : SetupMode,
  ignore_unsupported_index_methods~ : Bool = false,
) -> Unit raise RuntimeError {
  self.refuse_within("set up the database")
  self.require_registered(cap, "setup", Dispatch)
  self.require_keepers()
  let new = match mode {
    Install => true
    Attach => false
    Default => self.setup_hooks.iter().any(hook => hook.installs())
  }
  refuse_tables_further_on(driver, new~)
  for hook in self.setup_hooks {
    hook.setup_begins(ignore_unsupported_index_methods~)
  }
  if !self.setup_hooks.any(hook => hook.reads_manifest()) {
    if !self.refuse_another_model(driver) {
      self.refuse_unclaimed_rows(driver)
    }
    self.refuse_unfinished_work(driver)
  }
  if self.setup_hooks.is_empty() {
    refuse_between_two_versions(driver)
    if mode == SetupMode::Attach {
      self.refuse_tables_elsewhere(driver)
      self.require_text_collation(driver)
      let _ = self.ensure_scheduler()
    } else {
      self.install_on(driver, ignore_unsupported_index_methods~)
    }
    return
  }
  // Asked before the connection is taken: a database that is only attached to is not written, and
  // to take the connection is to begin a transaction that could write.
  match
    ask_setup_hooks(self.setup_hooks, hook => {
      hook.before_setup(self.schema, self.storage, driver, mode)
    }) {
    Handled => {
      self.refuse_tables_elsewhere(driver)
      return
    }
    SkipInit => {
      refuse_between_two_versions(driver)
      self.refuse_tables_elsewhere(driver)
      self.require_text_collation(driver)
      let _ = self.ensure_scheduler()
      for hook in self.setup_hooks {
        hook.after_setup(self.schema, self.storage, driver, mode)
      }
      return
    }
    Proceed => refuse_between_two_versions(driver)
  }
  @driver.with_connection_held(cap, driver, async fn(held) {
    let action = if held.dialect() is Sqlite {
      ask_setup_hooks(self.setup_hooks, hook => {
        hook.before_install(self.schema, self.storage, held, mode)
      })
    } else {
      Proceed
    }
    match action {
      Handled => return
      SkipInit => {
        let _ = self.ensure_scheduler()
      }
      Proceed => self.install_on(held, ignore_unsupported_index_methods~)
    }
    for hook in self.setup_hooks {
      hook.after_setup(self.schema, self.storage, held, mode)
    }
  }) catch {
    RuntimeError::_ as err => raise err
    err => raise lift_runtime_error("setup", err)
  }
}

///|
/// `@own_schema.tables_further_on`, before anything is read or made.
async fn refuse_tables_further_on(
  driver : &@driver.DatabaseDriver,
  new~ : Bool,
) -> Unit raise RuntimeError {
  guard driver.dialect() is Postgres else { return }
  let refused = @own_schema.tables_further_on(
    (sql, params) => driver.query(sql, params),
    new~,
  ) catch {
    err => raise RuntimeError::Driver(err)
  }
  if refused is Some(message) {
    raise RuntimeError::Storage(Unsupported(message))
  }
}

///|
/// Makes the tables of the outbox and of the timers also for a model that declares nothing for them, if
/// the `search_path` goes on to another schema: a worker looks into them, and would find those of the
/// application there, now or once it is installed.
async fn make_queues_beside_others(
  storage : @storage.ERStorage,
  driver : &@driver.DatabaseDriver,
) -> Unit raise RuntimeError {
  guard driver.dialect() is Postgres else { return }
  try {
    if @own_schema.goes_on((sql, params) => driver.query(sql, params)) {
      for table in @own_tables.queues(storage.schema_dialect) {
        for sql in table.statements {
          ignore(driver.execute(sql, []))
        }
      }
    }
  } catch {
    err => raise RuntimeError::Driver(err)
  }
}

///|
/// Refuses to work on a database where one of the tables would be another application's.
async fn Controller::refuse_tables_elsewhere(
  self : Controller,
  driver : &@driver.DatabaseDriver,
) -> Unit raise RuntimeError {
  guard driver.dialect() is Postgres else { return }
  let tasks = []
  for hook in self.async_hooks {
    tasks.append(hook.task_tables(self.storage))
  }
  let refused = @own_tables.refused_for_tables_elsewhere(
    (sql, params) => driver.query(sql, params),
    self.storage,
    tasks~,
  ) catch {
    err => raise RuntimeError::Driver(err)
  }
  if refused is Some(message) {
    raise RuntimeError::Storage(Unsupported(message))
  }
}

///|
/// Raises `ManifestMismatch` where the manifest of the database is not that of this controller's
/// schema, and is whether there is one. A database without one has never been installed by the
/// migration engine.
async fn Controller::refuse_another_model(
  self : Controller,
  driver : &@driver.DatabaseDriver,
) -> Bool raise RuntimeError {
  let there = @unfinished_run.manifest_hash(driver) catch {
    err => raise lift_runtime_error("setup", err)
  }
  guard there is Some(database_model_hash) else { return false }
  let declared_model_hash = @manifest.build_migration_manifest(self.schema).model_hash
  if declared_model_hash != database_model_hash {
    raise ManifestMismatch(
      declared_model_hash~,
      database_model_hash~,
      message="Cannot set up: the manifest of the database is of the model \{database_model_hash}, and the controller's schema is the model \{declared_model_hash}. Nothing was changed. Migrate the database with MigrationEngine, or register MigrationEngine::as_setup_hook on the controller, which also knows the function versions and the models that are compatible",
    )
  }
  true
}

///|
/// Raises `UnclaimedRows` where the database has rows that nothing of the schema reads. Asked
/// only without a manifest: with one, another name is another model.
async fn Controller::refuse_unclaimed_rows(
  self : Controller,
  driver : &@driver.DatabaseDriver,
) -> Unit raise RuntimeError {
  let found = @unclaimed_rows.left_behind(
    driver.dialect(),
    (sql, params) => driver.query(sql, params),
    self.storage.table_map(@kernel.Cap::mint()),
  ) catch {
    err => raise lift_runtime_error("setup", err)
  }
  if !found.is_empty() {
    raise UnclaimedRows(
      found=found.map(rows => rows.text()),
      message=@unclaimed_rows.message(
        "Cannot set up", "the controller's schema", found,
      ),
    )
  }
}

///|
/// Raises `UnfinishedWork` where the database has work that the controller's schema has
/// no declaration for, on an entity or a relation of that schema.
async fn Controller::refuse_unfinished_work(
  self : Controller,
  driver : &@driver.DatabaseDriver,
) -> Unit raise RuntimeError {
  let found = @unfinished_work.by_declaration(
    @unfinished_work.rows_not_declared(
      driver.dialect(),
      (sql, params) => driver.query(sql, params),
      {
        hosts: [
          ..self.schema.entities.map(e => e.name),
          ..self.schema.relations.map(r => r.name),
        ],
        topics: [..self.schema.outboxes.map(o => o.topic)],
        timers: [
          ..self.schema.scheduled_triggers.map(t => (t.name, t.host_entity)),
        ],
        processes: [
          ..self.schema.external_processes.map(p => {
            (p.name, p.host_entity, p.outbox_topic)
          }),
        ],
      },
    ),
  ) catch {
    err => raise lift_runtime_error("setup", err)
  }
  if !found.is_empty() {
    raise UnfinishedWork(
      found=found.map(work => work.text()),
      message=@unfinished_work.message(
        "Cannot set up", "the controller's schema", found, @unfinished_work.way_for_setup,
      ),
    )
  }
}

///|
/// Raises `UnfinishedMigration` for the version before a migration that has not
/// finished and has changed what that version reads or writes. No hook has to know
/// of migrations for it.
async fn refuse_between_two_versions(
  driver : &@driver.DatabaseDriver,
) -> Unit raise RuntimeError {
  let refused = @unfinished_run.attach_version_before(driver, accepted=None) catch {
    err => raise lift_runtime_error("setup", err)
  }
  if refused is Some(run) {
    raise UnfinishedMigration(
      migration_id=run.migration_id,
      target_model_hash=run.target_model_hash,
      phase=run.phase,
      changed=run.changed,
      message=run.message("Cannot set up"),
    )
  }
}

///|
/// Of a database whose tables are not made here: making them asks the same.
async fn Controller::require_text_collation(
  self : Controller,
  driver : &@driver.DatabaseDriver,
) -> Unit raise RuntimeError {
  self.storage.require_text_collation(driver) catch {
    err => raise RuntimeError::Storage(err)
  }
}

///|
/// What the hooks make of a setup: the first that handles it ends the asking, and one that skips
/// the initialization is enough to skip it.
async fn ask_setup_hooks(
  hooks : Array[&SetupAcceptanceHook],
  ask : async (&SetupAcceptanceHook) -> SetupAction raise RuntimeError,
) -> SetupAction raise RuntimeError {
  let mut action = SetupAction::Proceed
  for hook in hooks {
    match ask(hook) {
      Handled => return Handled
      SkipInit => action = SkipInit
      Proceed => ()
    }
  }
  action
}

///|
/// Makes the tables and computes the initial values.
async fn Controller::install_on(
  self : Controller,
  driver : &@driver.DatabaseDriver,
  ignore_unsupported_index_methods~ : Bool,
) -> Unit raise RuntimeError {
  self.storage.setup(driver, ignore_unsupported_index_methods~) catch {
    err => raise RuntimeError::Storage(err)
  }
  make_queues_beside_others(self.storage, driver)
  for hook in self.hooks {
    (hook.on_setup)(self.storage, driver)
  }
  for ahook in self.async_hooks {
    ahook.on_setup(self.storage, driver)
  }
  self.refuse_tables_elsewhere(driver)
  let sched = self.ensure_scheduler()
  let now_ms = self.clock.now_ms()
  self
  .in_own_transaction("setup", driver~, async fn(tx, _) {
    sched.initialize_all_with_async_hooks(
      self.storage,
      tx,
      now_ms,
      self.hooks,
      self.async_hooks,
    )
  })
  .then(_done => ()) catch {
    err => raise lift_runtime_error("setup", err)
  }
}

///|
/// The runtime's own copy of JSON a handler of `operation` gave under `name`.
fn handler_json(
  operation : String,
  name : String,
  value : Json,
) -> Json raise RuntimeError {
  if @text.json_is_too_deep(value) {
    raise ActionFailed(
      interaction=operation,
      message="what a handler gave as '\{name}' \{@text.too_deep}",
    )
  }
  @text.copied_json(value)
}

///|
/// Initializes physical storage tables, creates the transactional `_RealDictionary_`
/// state table, invokes `RuntimeHook::on_setup` hooks, validates the acyclic
/// `ComputationSourceMap`, and computes initial values for all registered computations.
pub async fn Controller::setup(self : Controller) -> Unit raise RuntimeError {
  self.setup_with_mode(SetupMode::Default)
}

///|
fn validate_payload(
  interaction : @core.Interaction,
  ctx : InteractionContext,
  json_limit~ : Int32 = @text.MAX_JSON_DEPTH,
) -> Unit raise RuntimeError {
  match interaction.payload {
    None => ()
    Some(payload_spec) =>
      for item in payload_spec.items {
        if item.item_type is Scalar(Json) &&
          ctx.payload.get(item.name) is Some(Text(text)) &&
          @text.json_text_is_too_deep(text, limit=json_limit) {
          raise RuntimeError::InvalidPayload(
            interaction=interaction.name,
            detail="payload item '\{item.name}' has more than \{json_limit} arrays and objects in one another",
          )
        }
        if item.required {
          match ctx.payload.get(item.name) {
            None | Some(@driver.SqlValue::Null) =>
              raise RuntimeError::InvalidPayload(
                interaction=interaction.name,
                detail="missing required payload item: " + item.name,
              )
            Some(_) => ()
          }
        }
      }
  }
}

///|
fn sql_value_equals_json(
  val : @driver.SqlValue?,
  expected : @core.JsonLiteral,
) -> Bool {
  // An array or an object equals no value of a column, and is not copied to find that out.
  guard expected.is_scalar() else { return false }
  let expected = expected.to_json()
  match (val, expected) {
    (Some(@driver.SqlValue::Text(s)), String(e)) => s == e
    (Some(@driver.SqlValue::Bool(b)), True) => b
    (Some(@driver.SqlValue::Bool(b)), False) => !b
    (Some(@driver.SqlValue::Int(1L)), True) => true
    (Some(@driver.SqlValue::Int(0L)), False) => true
    (Some(@driver.SqlValue::Null), Null) | (None, Null) => true
    (Some(val), _) => @exact_int.compare_with_json(val, expected) == Some(0)
    (None, _) => false
  }
}

///|
fn eval_payload_ordered_compare(
  actual : @driver.SqlValue?,
  expected : @core.JsonLiteral,
) -> Int32? {
  // An array or an object equals no value of a column, and is not copied to find that out.
  guard actual is Some(actual) && expected.is_scalar() else { return None }
  @exact_int.compare_with_json(actual, expected.to_json())
}

///|
fn eval_payload_bool_exp(exp : @core.BoolExp, ctx : InteractionContext) -> Bool {
  match exp {
    @core.BoolExp::True => true
    @core.BoolExp::False => false
    @core.BoolExp::Not(inner) => !eval_payload_bool_exp(inner, ctx)
    @core.BoolExp::And(_, _) =>
      exp.terms().all(term => eval_payload_bool_exp(term, ctx))
    @core.BoolExp::Or(_, _) =>
      exp.terms().any(term => eval_payload_bool_exp(term, ctx))
    @core.BoolExp::FieldRef(lhs~, op~, rhs~) => {
      let resolve_key = fn(raw_key : String) -> @driver.SqlValue? {
        if raw_key == "user_id" {
          match ctx.user_id {
            Some(u) => Some(@driver.SqlValue::Text(u))
            None => Some(@driver.SqlValue::Null)
          }
        } else {
          let lookup_key = if raw_key.has_prefix("payload.") {
            raw_key[8:].to_owned()
          } else {
            raw_key
          }
          ctx.payload.get(lookup_key)
        }
      }
      match eval_field_ref_tri_runtime(resolve_key(lhs), op, resolve_key(rhs)) {
        RsmInitTriBool::True => true
        _ => false
      }
    }
    @core.BoolExp::HierarchyMatch(..)
    | @core.BoolExp::Exists(..)
    | @core.BoolExp::NotExists(..) => false
    @core.BoolExp::Atom(atom) => {
      let lookup_key = if atom.key.has_prefix("payload.") {
        atom.key[8:].to_owned()
      } else {
        atom.key
      }
      let actual = if atom.key == "user_id" {
        match ctx.user_id {
          Some(u) => Some(@driver.SqlValue::Text(u))
          None => Some(@driver.SqlValue::Null)
        }
      } else {
        ctx.payload.get(lookup_key)
      }
      match atom.op {
        @core.MatchOp::Eq(expected) => sql_value_equals_json(actual, expected)
        @core.MatchOp::Ne(expected) => !sql_value_equals_json(actual, expected)
        @core.MatchOp::Gt(expected) =>
          match eval_payload_ordered_compare(actual, expected) {
            Some(cmp) => cmp > 0
            None => false
          }
        @core.MatchOp::Gte(expected) =>
          match eval_payload_ordered_compare(actual, expected) {
            Some(cmp) => cmp >= 0
            None => false
          }
        @core.MatchOp::Lt(expected) =>
          match eval_payload_ordered_compare(actual, expected) {
            Some(cmp) => cmp < 0
            None => false
          }
        @core.MatchOp::Lte(expected) =>
          match eval_payload_ordered_compare(actual, expected) {
            Some(cmp) => cmp <= 0
            None => false
          }
        @core.MatchOp::In(items) => {
          for item in items[:] {
            if sql_value_equals_json(actual, item) {
              return true
            }
          }
          false
        }
        @core.MatchOp::NotIn(items) => {
          for item in items[:] {
            if sql_value_equals_json(actual, item) {
              return false
            }
          }
          true
        }
        @core.MatchOp::Contains(sub) =>
          match actual {
            Some(@driver.SqlValue::Text(s)) => s.contains(sub)
            _ => false
          }
        @core.MatchOp::StartsWith(pre) =>
          match actual {
            Some(@driver.SqlValue::Text(s)) => s.has_prefix(pre)
            _ => false
          }
        @core.MatchOp::EndsWith(suf) =>
          match actual {
            Some(@driver.SqlValue::Text(s)) => s.has_suffix(suf)
            _ => false
          }
        @core.MatchOp::IsNull =>
          match actual {
            None | Some(@driver.SqlValue::Null) => true
            _ => false
          }
        @core.MatchOp::IsNotNull =>
          match actual {
            None | Some(@driver.SqlValue::Null) => false
            _ => true
          }
      }
    }
  }
}

///|
priv struct ConditionEvalFailure {
  condition : String
  reason : String
  code : String?
  status_hint : Int32?
  params : Map[String, Json]?
}

///|
/// What a function of the application has raised, told as it is: an error of the driver, of the
/// storage or of the kernel says what went wrong, and is neither a refusal nor a failure of that
/// function. `otherwise` gives the error for any other, by its text.
pub fn handler_error(
  _cap : @kernel.Cap,
  err : Error,
  otherwise : (String) -> RuntimeError,
) -> RuntimeError {
  if err is RuntimeError::ActionFailed(interaction~, message~) {
    return ActionFailed(interaction~, message~)
  }
  match lift_runtime_error("", err) {
    // The error is none of these, or it would be told as what it is.
    ActionFailed(message~, ..) => otherwise(message)
    known => known
  }
}

///|
/// Has the controller know the errors of an engine, which are of another package: `cause` gives the
/// error of the driver, of the storage or of the kernel that one of them wraps, if it does. It is
/// kept as long as the controller, so it must not hold it.
pub fn Controller::know_engine_errors(
  self : Controller,
  _cap : @kernel.Cap,
  cause : (Error) -> Error?,
) -> Unit {
  self.engine_error_cause = cause
}

///|
/// What a function of the application has raised, without what an engine it asked has put around it.
fn Controller::raised_by_handler(self : Controller, err : Error) -> Error {
  (self.engine_error_cause)(err).unwrap_or(err)
}

///|
/// Only what says no refuses: an error of the application is a failure like any other, as the kernel
/// does not know what it means. Nothing is admitted either way.
fn lift_condition_handler_error(
  interaction_name : String,
  cond : @core.Condition,
  err : Error,
) -> RuntimeError {
  handler_error(@kernel.Cap::mint(), err, text => {
    ActionFailed(
      interaction=interaction_name,
      message="condition '\{cond.name}': \{text}",
    )
  })
}

///|
async fn Controller::evaluate_conditions(
  self : Controller,
  interaction_name : String,
  conds : @core.Conditions,
  check_ctx : ConditionCheckContext,
) -> (Bool, ConditionEvalFailure) raise RuntimeError {
  match conds {
    @core.Conditions::Single(cond) => {
      let default_failure : ConditionEvalFailure = {
        condition: cond.name,
        reason: "admission condition evaluated to false",
        code: cond.violation_code,
        status_hint: cond.status_hint,
        params: None,
      }
      match cond.record_guard {
        Some(rg) =>
          match
            extract_payload_strict_text_path(
              interaction_name,
              check_ctx.interaction_ctx,
              rg.id_path,
            ) {
            None => {
              let (fail_code, fail_status) = match rg.not_found_code {
                Some(code) =>
                  (Some(code), Some(cond.status_hint.unwrap_or(404)))
                None => {
                  let fallback_code = match cond.violation_code {
                    Some(vc) => Some(vc)
                    None => rg.forbidden_code
                  }
                  (fallback_code, Some(cond.status_hint.unwrap_or(400)))
                }
              }
              return (
                false,
                {
                  condition: cond.name,
                  reason: "record_guard failed: missing or non-text target id at '" +
                  rg.id_path +
                  "'",
                  code: fail_code,
                  status_hint: fail_status,
                  params: None,
                },
              )
            }
            Some(target_id) =>
              match check_ctx.snapshot.get(rg.record_name, target_id) {
                None => {
                  let (fail_code, fail_status, fail_reason) = match
                    rg.not_found_code {
                    Some(code) =>
                      (
                        Some(code),
                        Some(cond.status_hint.unwrap_or(404)),
                        "record_guard failed: '" +
                        rg.record_name +
                        "' id='" +
                        target_id +
                        "' not found",
                      )
                    None =>
                      (
                        rg.forbidden_code,
                        Some(cond.status_hint.unwrap_or(403)),
                        "record_guard failed: '" +
                        rg.record_name +
                        "' id='" +
                        target_id +
                        "' not found or forbidden",
                      )
                  }
                  return (
                    false,
                    {
                      condition: cond.name,
                      reason: fail_reason,
                      code: fail_code,
                      status_hint: fail_status,
                      params: None,
                    },
                  )
                }
                Some(rec) =>
                  match rg.owner_field {
                    Some(owner_col) => {
                      let is_owner = match check_ctx.interaction_ctx.user_id {
                        Some(uid) if uid.length() > 0 =>
                          match rec.get(owner_col) {
                            Some(@driver.SqlValue::Text(actual_owner)) =>
                              actual_owner == uid
                            _ => false
                          }
                        _ => false
                      }
                      if !is_owner {
                        return (
                          false,
                          {
                            condition: cond.name,
                            reason: "record_guard failed: caller is not owner of '" +
                            rg.record_name +
                            "' id='" +
                            target_id +
                            "' via '" +
                            owner_col +
                            "'",
                            code: rg.forbidden_code,
                            status_hint: Some(cond.status_hint.unwrap_or(403)),
                            params: None,
                          },
                        )
                      }
                    }
                    None => ()
                  }
              }
          }
        None => ()
      }
      match cond.predicate {
        Some(pred) =>
          if !eval_payload_bool_exp(pred, check_ctx.interaction_ctx) {
            return (false, default_failure)
          }
        None => ()
      }
      match cond.handler_name {
        Some(hname) =>
          match self.policy_condition_handlers.get(hname) {
            Some(policy_handler) => {
              let decision = policy_handler(check_ctx) catch {
                err =>
                  raise lift_condition_handler_error(
                    interaction_name,
                    cond,
                    self.raised_by_handler(err),
                  )
              }
              match decision {
                PolicyDecision::Allow => ()
                PolicyDecision::Deny(code~, status_hint~, reason~, params~) => {
                  let effective_code : String? = if code.length() > 0 {
                    Some(code)
                  } else {
                    cond.violation_code
                  }
                  let effective_reason = if reason.length() > 0 {
                    reason
                  } else {
                    "admission condition evaluated to false"
                  }
                  let effective_status_hint : Int32? = match status_hint {
                    Some(sh) => Some(sh)
                    None => cond.status_hint
                  }
                  return (
                    false,
                    {
                      condition: cond.name,
                      reason: effective_reason,
                      code: effective_code,
                      status_hint: effective_status_hint,
                      params,
                    },
                  )
                }
              }
            }
            None =>
              match self.condition_handlers.get(hname) {
                Some(handler) => {
                  let ok = handler(check_ctx) catch {
                    err =>
                      raise lift_condition_handler_error(
                        interaction_name,
                        cond,
                        self.raised_by_handler(err),
                      )
                  }
                  if !ok {
                    return (false, default_failure)
                  }
                }
                None =>
                  raise RuntimeError::Unsupported(
                    "condition '\{cond.name}' of interaction '\{interaction_name}': no handler is registered as '\{hname}'",
                  )
              }
          }
        None => ()
      }
      (true, default_failure)
    }
    @core.Conditions::And(_, _) | @core.Conditions::Or(_, _) => {
      // The first that decides it for all, or else the last
      let decides = conds is Or(_, _)
      let terms = conds.terms()
      for i = 0; i < terms.length() - 1; i = i + 1 {
        let (ok, info) = self.evaluate_conditions(
          interaction_name,
          terms[i],
          check_ctx,
        )
        if ok == decides {
          return (ok, info)
        }
      }
      self.evaluate_conditions(
        interaction_name,
        terms[terms.length() - 1],
        check_ctx,
      )
    }
    @core.Conditions::Not(inner) => {
      let (ok, info) = self.evaluate_conditions(
        interaction_name, inner, check_ctx,
      )
      if ok {
        (
          false,
          {
            condition: info.condition,
            reason: "admission condition evaluated to false",
            code: info.code,
            status_hint: info.status_hint,
            params: None,
          },
        )
      } else {
        (
          true,
          {
            condition: info.condition,
            reason: "admission condition evaluated to false",
            code: None,
            status_hint: None,
            params: None,
          },
        )
      }
    }
  }
}

///|
fn sql_value_to_json(val : @driver.SqlValue) -> Json {
  match val {
    @driver.SqlValue::Null => Json::null()
    @driver.SqlValue::Int(i) => @text.json_of_int(i)
    @driver.SqlValue::Float(f) => Json::number(f)
    @driver.SqlValue::Decimal(d) => Json::string(d.to_string())
    @driver.SqlValue::Text(s) => Json::string(s)
    @driver.SqlValue::Bool(b) => Json::boolean(b)
    @driver.SqlValue::Bytes(b) => {
      let arr : Array[Json] = []
      for i = 0; i < b.length(); i = i + 1 {
        arr.push(Json::number(b[i].to_int().to_double()))
      }
      Json::array(arr)
    }
  }
}

///|
/// A payload item that is stored or told, without the secret fields of the entity or the relation it
/// is declared as, which are added to `found`. Nothing is kept of an item that begins as JSON and
/// cannot be read: nobody can say what is in it.
fn Controller::payload_item_kept(
  self : Controller,
  item : String,
  value : @driver.SqlValue,
  secrets : @core.PayloadSecrets,
  found~ : @secret_values.SecretValues = @secret_values.SecretValues::new(),
) -> @driver.SqlValue? {
  guard secrets.parts.iter().find_first(part => part.item == item) is Some(part) else {
    return Some(value)
  }
  match value {
    Text(text) =>
      Some(
        Text(
          @secret_values.record_text_without(
            text,
            self.schema.plan().secret_records,
            part.record,
            found,
          ),
        ),
      ) catch {
        _ => None
      }
    Bytes(_) => None
    _ => Some(value)
  }
}

///|
/// Refuses an item that is declared as a record with secrets and cannot be read, and so could be
/// neither stored nor told of without them. What is in it is not told.
fn Controller::refuse_unreadable_records(
  self : Controller,
  operation : String,
  payload : InteractionFields,
  secrets : @core.PayloadSecrets,
) -> Unit raise RuntimeError {
  for part in secrets.parts {
    if !secrets.items.contains(part.item) &&
      payload.get(part.item) is Some(value) &&
      self.payload_item_kept(part.item, value, secrets) is None {
      raise RuntimeError::InvalidPayload(
        interaction=operation,
        detail="payload item '\{part.item}' is neither an id nor JSON that can be read",
      )
    }
  }
}

///|
/// Serializes an interaction payload map into RFC 8259 compliant JSON with full
/// escaping of quotes, backslashes, control characters, and Unicode, without the
/// `@secret` payload items and the secret columns of the records in the others. An item with half a surrogate pair is refused.
fn Controller::serialize_payload_json(
  self : Controller,
  interaction_name : String,
  payload : InteractionFields,
  secrets : @core.PayloadSecrets,
) -> String raise RuntimeError {
  let obj : Map[String, Json] = Map([])
  for name, value in payload {
    if !secrets.items.contains(name) &&
      self.payload_item_kept(name, value, secrets) is Some(value) {
      refuse_item_with_half_pair(interaction_name, name, value)
      self.refuse_blob_in_item(interaction_name, name, value)
      obj.set(name, sql_value_to_json(value))
    }
  }
  @text.json_text(Json::object(obj))
}

///|
/// Refuses an item that is not declared `ExternalBlobRef` and refers to an external content.
fn Controller::refuse_blob_in_item(
  self : Controller,
  interaction_name : String,
  item : String,
  value : @driver.SqlValue,
) -> Unit raise RuntimeError {
  self.storage.refuse_external_blob_reference(
    @kernel.Cap::mint(),
    "\{interaction_name}.\{item}",
    value,
  ) catch {
    err => raise RuntimeError::Storage(err)
  }
}

///|
/// Not left to the driver: a large text goes to the blob store, and telemetry to
/// a sink. The name of the item is told; its value is not.
fn refuse_item_with_half_pair(
  interaction_name : String,
  name : String,
  value : @driver.SqlValue,
) -> Unit raise RuntimeError {
  if @text.has_half_pair(name) ||
    (value is Text(text) && @text.has_half_pair(text)) {
    raise RuntimeError::InvalidPayload(
      interaction=interaction_name,
      detail="payload item '\{name}' has half a surrogate pair, which cannot be stored",
    )
  }
}

///|
/// Stands in telemetry for an item of a payload that cannot be told as it would
/// be stored. Why is not looked into: what failed may be the very step that
/// keeps a large text out.
fn omitted_payload_item() -> Json {
  Json::object(Map([("__axiom_payload_omitted__", Json::boolean(true))]))
}

///|
/// The payload for telemetry, which is told of what has happened and so cannot
/// refuse it. It leaves out the same `secrets` as what is stored. Of an item that is too large to
/// be stored inline it has the digest and the length: no row would ever refer to its content.
async fn Controller::telemetry_payload_json(
  self : Controller,
  name : String,
  payload : InteractionFields,
  secrets~ : @core.PayloadSecrets,
  blob_thresholds~ : Map[String, Int32],
) -> String noraise {
  let obj : Map[String, Json] = Map([])
  for item, value in payload {
    guard !secrets.items.contains(item) &&
      self.payload_item_kept(item, value, secrets) is Some(value) else {
      continue
    }
    let json = payload_item_json(
      name,
      item,
      value,
      blob_thresholds.get(item),
      refer=_ => (),
      refuse=_ => (),
      keep=content => {
        Json::object(
          Map([
            ("__axiom_payload_large__", Json::boolean(true)),
            ("sha256", Json::string(@storage.sha256_bytes_hex(content))),
            ("byte_length", Json::number(content.length().to_double())),
          ]),
        )
      },
    ) catch {
      _ => omitted_payload_item()
    }
    // In the descriptor of a blob the half may have been escaped.
    let told = if @text.json_has_half_pair(json) {
      omitted_payload_item()
    } else {
      json
    }
    obj.set(@text.without_half_pairs(item), told)
  }
  @text.json_text(Json::object(obj))
}

///|
/// `telemetry_payload_json` for an interaction.
async fn Controller::interaction_telemetry_payload_json(
  self : Controller,
  interaction : @core.Interaction,
  plan_opt : @core.InteractionExecutionPlan?,
  payload : InteractionFields,
) -> String noraise {
  self.telemetry_payload_json(
    interaction.name,
    payload,
    secrets=self.payload_secrets(plan_opt.map(plan => plan.payload_secrets)),
    blob_thresholds=payload_blob_thresholds(interaction),
  )
}

///|
/// `telemetry_payload_json` for an event source, which declares no
/// item to be kept elsewhere.
async fn Controller::event_source_telemetry_payload_json(
  self : Controller,
  es : @core.EventSource,
  payload : InteractionFields,
) -> String noraise {
  self.telemetry_payload_json(
    es.name,
    payload,
    secrets=self.event_source_payload_secrets(es.name),
    blob_thresholds=Map([]),
  )
}

///|
/// What of a payload is neither stored nor told, as the plan of its operation says. An operation
/// that has no plan is not of this schema, and is not trusted with the name of any secret.
fn Controller::payload_secrets(
  self : Controller,
  planned : @core.PayloadSecrets?,
) -> @core.PayloadSecrets {
  planned.unwrap_or_else(() => {
    items: ReadOnlyArray::from_iter(
      collect_all_schema_secret_keys(self.schema).keys(),
    ),
    parts: [],
  })
}

///|
fn Controller::interaction_payload_secrets(
  self : Controller,
  name : String,
) -> @core.PayloadSecrets {
  self.payload_secrets(
    self.schema
    .plan()
    .find_interaction_plan(name)
    .map(plan => plan.payload_secrets),
  )
}

///|
fn Controller::event_source_payload_secrets(
  self : Controller,
  name : String,
) -> @core.PayloadSecrets {
  self.payload_secrets(
    self.schema
    .plan()
    .find_event_source_plan(name)
    .map(plan => plan.payload_secrets),
  )
}

///|
/// For each payload item declared `ExternalBlobRef`, how many bytes it may have
/// and still be kept with the others.
fn payload_blob_thresholds(
  interaction : @core.Interaction,
) -> Map[String, Int32] {
  let thresholds : Map[String, Int32] = Map([])
  if interaction.payload is Some(spec) {
    for item in spec.items {
      if item.storage_mode
        is @core.StorageMode::ExternalBlobRef(max_inline_bytes~) {
        thresholds.set(item.name, max_inline_bytes)
      }
    }
  }
  thresholds
}

///|
/// The JSON of one payload item. One that has a threshold and is beyond it goes
/// to `keep`, and what that gives stands in its place; `refer` is told of one that stands for a
/// content that is kept already. `refuse` is asked of one that has no threshold.
async fn payload_item_json(
  interaction_name : String,
  item : String,
  value : @driver.SqlValue,
  max_inline_bytes : Int32?,
  keep~ : async (Bytes) -> Json raise RuntimeError,
  refer~ : async (@storage.ExternalBlobDescriptor) -> Unit raise RuntimeError,
  refuse~ : (@driver.SqlValue) -> Unit raise RuntimeError,
) -> Json raise RuntimeError {
  refuse_item_with_half_pair(interaction_name, item, value)
  guard max_inline_bytes is Some(max_inline_bytes) else {
    refuse(value)
    return sql_value_to_json(value)
  }
  let referred_to = @storage.external_blob_reference(
    "\{interaction_name}.\{item}",
    value,
  ) catch {
    err => raise RuntimeError::Storage(err)
  }
  if referred_to is Some(descriptor) {
    refer(descriptor)
    return descriptor.to_json()
  }
  let json = sql_value_to_json(value)
  if value is Null {
    return json
  }
  let raw = match value {
    @driver.SqlValue::Text(s) => @storage.utf8_encode_string(s)
    @driver.SqlValue::Bytes(b) => b
    _ => @storage.utf8_encode_string(@text.json_text(json))
  }
  if raw.length() <= max_inline_bytes {
    return json
  }
  keep(raw)
}

///|
/// Serializes an interaction payload map into RFC 8259 JSON while:
/// 1. Stripping the payload items that are secret, and the secret fields of those declared as an
///    entity or a relation (`PayloadSecrets`), and
/// 2. Automatically offloading Pass 4 `@storageMode(ExternalBlobRef)` payload items
///    whose UTF-8 or raw byte length exceeds `max_inline_bytes` into `ExternalBlobStore`,
/// replacing them with canonical `ExternalBlobDescriptor` JSON objects.
async fn Controller::serialize_interaction_payload_json(
  self : Controller,
  tx : &@driver.TransactionConn,
  interaction : @core.Interaction,
  plan_opt : @core.InteractionExecutionPlan?,
  payload : InteractionFields,
) -> String raise RuntimeError {
  let secrets = self.payload_secrets(plan_opt.map(plan => plan.payload_secrets))
  let thresholds = payload_blob_thresholds(interaction)
  let obj : Map[String, Json] = Map([])
  for item, value in payload {
    if !secrets.items.contains(item) &&
      self.payload_item_kept(item, value, secrets) is Some(value) {
      let json = payload_item_json(
        interaction.name,
        item,
        value,
        thresholds.get(item),
        refer=async fn(descriptor) raise RuntimeError {
          self.storage.refer_to_external_blob_in_tx(
            @kernel.Cap::mint(),
            tx,
            descriptor,
          ) catch {
            err => raise RuntimeError::Storage(err)
          }
        },
        refuse=value => self.refuse_blob_in_item(interaction.name, item, value),
        keep=async fn(content) raise RuntimeError {
          let kept = self.storage.keep_external_blob_in_tx(
            @kernel.Cap::mint(),
            tx,
            content,
          ) catch {
            err => raise RuntimeError::Storage(err)
          }
          kept.to_json()
        },
      )
      obj.set(item, json)
    }
  }
  @text.json_text(Json::object(obj))
}

///|
/// Delivers a `TelemetryEvent` to the configured `TelemetrySink`. An error of the sink rolls back
/// no committed transaction and fails no read: it is given back, for the report of what comes
/// after the commit.
/// It has U+FFFD for half a surrogate pair in the id of the user: a sink writes it out.
async fn Controller::emit_telemetry_best_effort(
  self : Controller,
  event : TelemetryEvent,
  secret_values : @secret_values.SecretValues,
) -> Array[PostCommitPhaseFailure] noraise {
  guard self.telemetry_sink is Some(sink) else { return [] }
  try
    sink.emit({ ..event, user_id: event.user_id.map(@text.without_half_pairs), })
  catch {
    err =>
      [
        {
          name: "telemetry",
          record_name: None,
          record_id: None,
          mutation_kind: None,
          message: post_commit_error_text(err, secret_values),
        },
      ]
  } noraise {
    _ => []
  }
}

///|
fn Controller::collect_event_source_secret_columns(
  self : Controller,
  es : @core.EventSource,
) -> Array[String] {
  let secret_set = collect_secret_columns(
    self.schema.plan(),
    self.storage.table_map(@kernel.Cap::mint()),
    es.entity_name,
  )
  let schema_secrets = collect_all_schema_secret_keys(self.schema)
  schema_secrets.each(fn(k, _v) { secret_set.set(k, true) })
  let out : Array[String] = []
  secret_set.each(fn(k, _v) { out.push(k) })
  out
}

///|
/// Adds to `wave` what each `RuntimeHook::after_propagation_before_finalize` returns for
/// `events`.
async fn Controller::ask_phase1_hooks(
  self : Controller,
  ctx : ComputationContext,
  events : Array[@storage.RecordMutationEvent],
  wave : Array[@storage.RecordMutationEvent],
) -> Unit raise RuntimeError {
  for hook in self.hooks {
    let extra = ctx.lend(
      @kernel.Cap::mint(),
      "hook",
      "after_propagation_before_finalize",
      async fn(lent) raise RuntimeError {
        (hook.after_propagation_before_finalize)(lent, detached_events(events))
      },
    )
    for ev in extra {
      wave.push(detached_event(ev))
    }
  }
}

///|
/// Phase 1 transactional hook runner:
/// Invokes `RuntimeHook::after_propagation_before_finalize` once per hook after initial
/// `Scheduler::propagate` convergence. If hooks return controlled state-advancement events
/// (such as `ExternalProcess` `attempt_fence` increments), runs a single strictly NON-REENTRANT
/// downstream `Scheduler::propagate` wave on ONLY those returned events (never re-invoking
/// `after_propagation_before_finalize`). However it ends, `events` then holds them and what
/// the wave added.
async fn Controller::run_phase1_hooks_and_propagate_once(
  self : Controller,
  sched : Scheduler,
  tx : &@driver.TransactionConn,
  now_ms : Int64,
  events : Array[@storage.RecordMutationEvent],
  force_full_old_record~ : Bool = false,
  left_running~ : Ref[Bool] = Ref(false),
) -> Unit raise RuntimeError {
  if self.hooks.length() == 0 {
    return
  }
  let dyn_full = self.compute_dynamic_full_old_record_entities(
    force_full_old_record~,
  )
  let phase1_ctx = ComputationContext::for_runtime_hook(
    storage=self.storage,
    tx~,
    now_ms~,
    hooks=self.hooks,
    full_old_record_entities=Some(dyn_full),
    left_running~,
  )
  let phase1_wave : Array[@storage.RecordMutationEvent] = []
  // Also when a hook or the propagation fails
  defer events.append(phase1_wave)
  self.ask_phase1_hooks(phase1_ctx, events, phase1_wave)
  if phase1_wave.length() > 0 {
    sched.propagate_with_async_hooks(
      self.storage,
      tx,
      now_ms,
      phase1_wave,
      self.hooks,
      self.async_hooks,
      full_old_record_entities=Some(dyn_full),
      left_running~,
    )
  }
}

///|
/// Executes an `ExecutionMode::ReadOnlyQuery` `ActionKind::Get` interaction via `reader`
/// without persisting `_InteractionEvent_`, waking `Scheduler`, or running retention.
/// - Top-level `Controller::dispatch` passes `ReadExecutor::Driver(self.driver)` (zero SQL transaction).
/// - `BusinessTransactionScope::dispatch` passes `ReadExecutor::Tx(self.tx)` (reusing outer transaction).
/// The secret values its conditions read are added to the caller's `secret_values`.
async fn Controller::execute_readonly_get_dispatch(
  self : Controller,
  reader : ReadExecutor,
  interaction : @core.Interaction,
  ctx : InteractionContext,
  query_opt : GetQueryOptions?,
  now_ms : Int64,
  isolation : @driver.IsolationLevel,
  secret_keys : Map[String, Bool],
  secret_values : @secret_values.SecretValues,
) -> DispatchResult raise RuntimeError {
  let interaction_name = interaction.name
  try {
    match self.schema.effective_conditions(interaction_name) {
      Some(conds) => {
        let empty_snapshot = AdmissionSnapshotView::new()
        empty_snapshot.seal()
        let check_ctx : ConditionCheckContext = {
          reads: { reader, storage: self.storage, secret_values, },
          current_ms: now_ms,
          isolation,
          snapshot: empty_snapshot,
          interaction_name,
          interaction_ctx: ctx,
        }
        let (admitted, fail_info) = self.evaluate_conditions(
          interaction_name, conds, check_ctx,
        )
        if !admitted {
          raise RuntimeError::AdmissionDenied(
            interaction=interaction_name,
            condition=fail_info.condition,
            reason=fail_info.reason,
            code=fail_info.code,
            status_hint=fail_info.status_hint,
            params=fail_info.params,
          )
        }
      }
      None => ()
    }
    let data = self.execute_get_query(reader, interaction, query_opt)
    let after_dispatch_context : Map[String, Json] = Map([])
    match self.after_dispatch_handlers.get(interaction_name) {
      Some(handlers) => {
        let after_ctx : AfterDispatchContext = {
          reads: { reader, storage: self.storage, secret_values, },
          current_ms: now_ms,
          isolation,
          interaction_name,
          event_id: "",
          interaction_ctx: ctx,
          mutations: [],
        }
        for handler in handlers {
          let partial = handler(after_ctx) catch {
            err =>
              raise lift_runtime_error(
                interaction_name,
                self.raised_by_handler(err),
              )
          }
          for k, v in partial {
            after_dispatch_context.set(k, handler_json(interaction_name, k, v))
          }
        }
      }
      None => ()
    }
    let clean_after_ctx = @secret_values.fields_without(
      after_dispatch_context, secret_keys,
    )
    {
      event_id: "",
      interaction_name,
      mutations: [],
      data,
      read_only: true,
      entity_retention: None,
      outcome: None,
      attempts: 1,
      isolation,
      post_commit_phase: PostCommitPhase::not_run(),
      side_effect_results: [],
      after_dispatch_context: clean_after_ctx,
      scheduled_trigger_deferred_to_ms: None,
      error: None,
    }
  } catch {
    err =>
      raise sanitize_runtime_error_with_keys(err, secret_keys, secret_values)
  }
}

///|
/// Enforces fail-closed access control for `InteractionVisibility::Internal` interactions.
/// Rejects any dispatch lacking a valid `InternalDispatchCredential` with
/// `RuntimeError::AdmissionDenied(code=Some("INTERNAL_INTERACTION_FORBIDDEN"), status_hint=Some(403))`.
fn enforce_internal_visibility_gate(
  interaction : @core.Interaction,
  internal_credential : InternalDispatchCredential?,
) -> Unit raise RuntimeError {
  match interaction.visibility {
    @core.InteractionVisibility::Internal =>
      match internal_credential {
        Some(cred) if cred.caller().trim().length() > 0 => ()
        _ =>
          raise RuntimeError::AdmissionDenied(
            interaction=interaction.name,
            condition="__internal_visibility",
            reason="Interaction '" +
              interaction.name +
              "' has visibility Internal and cannot be dispatched without an InternalDispatchCredential",
            code=Some("INTERNAL_INTERACTION_FORBIDDEN"),
            status_hint=Some(403),
            params=None,
          )
      }
    @core.InteractionVisibility::Public
    | @core.InteractionVisibility::Protected => ()
  }
}

///|
priv struct DispatchAttemptOutput {
  event_id : String
  deferred_to_ms : Int64?
  events : Array[@storage.RecordMutationEvent]
  data : Array[@storage.Record]
  outcome : DispatchOutcome?
  after_dispatch_context : Map[String, Json]
  persisted_payload_json : String?
  /// As for `Controller::tell_committed`.
  also_let_go : Array[String]
}

///|
/// Executes one transactional dispatch attempt inside `tx` (shared single authoritative pipeline for both
/// `Controller::dispatch` and `BusinessTransactionScope::dispatch`). `secret_values` holds the
/// secret values known before the attempt: they are redacted from its error, and from
/// nothing it returns or keeps. The attempt adds to them those it reads and writes. `left_running` tells, however the attempt ends, that a task of
/// its action was still using the write context when the action ended, or one of another
/// callback the context that was lent to it.
async fn Controller::execute_dispatch_attempt_in_tx(
  self : Controller,
  tx : &@driver.TransactionConn,
  interaction : @core.Interaction,
  plan_opt : @core.InteractionExecutionPlan?,
  ctx : InteractionContext,
  query_opt : GetQueryOptions?,
  idem : IdempotentDispatch?,
  sched : Scheduler,
  now_ms : Int64,
  attempt_isolation : @driver.IsolationLevel,
  use_for_update : Bool,
  secret_keys : Map[String, Bool],
  secret_values : @secret_values.SecretValues,
  defer_transactional_audit~ : Bool = false,
  force_audit_full_snapshot~ : Bool = false,
  left_running~ : Ref[Bool] = Ref(false),
) -> DispatchAttemptOutput raise RuntimeError {
  errdefer self.notify_rollback(tx.tx_id())
  self.with_attempt_events(interaction.name, secret_keys~, secret_values~, async fn(
    events,
  ) {
    self.execute_dispatch_attempt_in_tx_inner(
      tx,
      interaction,
      plan_opt,
      ctx,
      query_opt,
      idem,
      sched,
      now_ms,
      attempt_isolation,
      use_for_update,
      secret_keys,
      secret_values,
      events,
      defer_transactional_audit~,
      force_audit_full_snapshot~,
      left_running~,
    )
  })
}

///|
/// Runs one attempt of an operation, which records its mutation events in the array it is
/// given. However the attempt fails, the secret values of those events are added to
/// `secret_values` and redacted from its error. This is the one place that does it: a stage
/// has only to record its events in that array before it can fail.
async fn[T] Controller::with_attempt_events(
  self : Controller,
  operation : String,
  attempt : async (Array[@storage.RecordMutationEvent]) -> T,
  secret_keys~ : Map[String, Bool] = Map([]),
  secret_values~ : @secret_values.SecretValues = @secret_values.SecretValues::new(),
) -> T raise RuntimeError {
  let events : Array[@storage.RecordMutationEvent] = []
  attempt(events) catch {
    err => {
      collect_secret_values_from_events(
        self.schema.plan(),
        self.storage.table_map(@kernel.Cap::mint()),
        events,
        secret_values,
      )
      raise sanitize_runtime_error_with_keys(
        lift_runtime_error(operation, self.raised_by_handler(err)),
        secret_keys,
        secret_values,
      )
    }
  }
}

///|
/// Whether `err`, with which it ended to look whether a dispatch is admitted, says that it is not. A
/// condition handler says so with either of these. Any other is a failure to find out: it is told as
/// it is, so that the attempt is made again where it can be, and after a failed statement PostgreSQL
/// answers nothing more in the transaction.
fn refuses_admission(err : RuntimeError) -> Bool {
  err is (AdmissionDenied(..) | ActionRejected(..))
}

///|
/// Locks what the conditions of `interaction` are to look at, and raises `AdmissionDenied` where
/// they do not hold, or what a condition handler has raised.
async fn Controller::admit_in_tx(
  self : Controller,
  tx : &@driver.TransactionConn,
  interaction : @core.Interaction,
  ctx : InteractionContext,
  now_ms : Int64,
  attempt_isolation : @driver.IsolationLevel,
  use_for_update : Bool,
  secret_values : @secret_values.SecretValues,
) -> Unit raise RuntimeError {
  let interaction_name = interaction.name
  let snapshot = acquire_admission_snapshot(
    self.storage,
    tx,
    interaction,
    ctx,
    use_for_update,
  )
  collect_secret_values_from_snapshot(
    self.schema.plan(),
    self.storage.table_map(@kernel.Cap::mint()),
    snapshot,
    secret_values,
  )
  match self.schema.effective_conditions(interaction_name) {
    Some(conds) => {
      let check_ctx : ConditionCheckContext = {
        reads: { reader: Tx(tx), storage: self.storage, secret_values, },
        current_ms: now_ms,
        isolation: attempt_isolation,
        snapshot,
        interaction_name,
        interaction_ctx: ctx,
      }
      let (admitted, fail_info) = self.evaluate_conditions(
        interaction_name, conds, check_ctx,
      )
      if !admitted {
        raise RuntimeError::AdmissionDenied(
          interaction=interaction_name,
          condition=fail_info.condition,
          reason=fail_info.reason,
          code=fail_info.code,
          status_hint=fail_info.status_hint,
          params=fail_info.params,
        )
      }
    }
    None => ()
  }
}

///|
/// What a dispatch that was not admitted, because of `err`, is told. It may itself have changed what
/// admitted it: made again, it is told that it is done, but no longer what came of it; and not even
/// that where anybody could be asking.
async fn Controller::not_admitted(
  self : Controller,
  tx : &@driver.TransactionConn,
  idem : IdempotentDispatch?,
  name : String,
  err : RuntimeError,
) -> RuntimeError raise RuntimeError {
  if refuses_admission(err) &&
    idem is Some(idem) &&
    idem.known_caller &&
    self.earlier_dispatch(tx, idem) is Some(row) &&
    idem.made(row) {
    idem.error(
      AlreadyDone,
      name,
      "The dispatch is done and is no longer admitted",
    )
  } else {
    err
  }
}

///|
async fn Controller::execute_dispatch_attempt_in_tx_inner(
  self : Controller,
  tx : &@driver.TransactionConn,
  interaction : @core.Interaction,
  plan_opt : @core.InteractionExecutionPlan?,
  ctx : InteractionContext,
  query_opt : GetQueryOptions?,
  idem : IdempotentDispatch?,
  sched : Scheduler,
  now_ms : Int64,
  attempt_isolation : @driver.IsolationLevel,
  use_for_update : Bool,
  secret_keys : Map[String, Bool],
  secret_values : @secret_values.SecretValues,
  events : Array[@storage.RecordMutationEvent],
  defer_transactional_audit~ : Bool = false,
  force_audit_full_snapshot~ : Bool = false,
  left_running~ : Ref[Bool],
) -> DispatchAttemptOutput raise RuntimeError {
  let interaction_name = interaction.name
  let is_get = interaction.action.kind == @core.ActionKind::Get
  let persist_event = match plan_opt {
    Some(p) => p.persist_interaction_event
    None => !is_get
  }
  let skip_scheduler = match plan_opt {
    Some(p) => p.skip_scheduler_wakeup
    None => false
  }
  let capture_result_ids = match plan_opt {
    Some(p) => p.capture_result_ids
    None => false
  }
  self.admit_in_tx(
    tx, interaction, ctx, now_ms, attempt_isolation, use_for_update, secret_values,
  ) catch {
    err => raise self.not_admitted(tx, idem, interaction_name, err)
  }
  if idem is Some(idem) &&
    self.replay_or_claim(tx, idem, interaction_name, now_ms, secret_keys)
    is Some(replayed) {
    return {
      event_id: replayed.event_id,
      deferred_to_ms: replayed.deferred_to_ms,
      events: replayed.events,
      data: [],
      outcome: Some(DispatchOutcome::Replayed),
      after_dispatch_context: replayed.after_dispatch_context,
      persisted_payload_json: None,
      also_let_go: [],
    }
  }

  let (ev_id, persisted_payload_json) : (String, String?) = if persist_event {
    let payload_json = self.serialize_interaction_payload_json(
      tx,
      interaction,
      plan_opt,
      ctx.payload,
    )
    let event_data : Map[String, @driver.SqlValue] = Map([])
    event_data.set("interaction_name", @driver.SqlValue::Text(interaction_name))
    event_data.set(
      "user_id",
      match ctx.user_id {
        Some(u) => @driver.SqlValue::Text(u)
        None => @driver.SqlValue::Null
      },
    )
    event_data.set("payload_json", @driver.SqlValue::Text(payload_json))
    event_data.set("created_at", @driver.SqlValue::Int(now_ms))

    let event_rec = insert_entity_row_in_tx(
      self.storage,
      tx,
      interaction.event_entity_name,
      event_data,
      events,
      now_ms,
    )
    let id = match event_rec.id() {
      Some(id) => id
      None => ""
    }
    (id, Some(payload_json))
  } else {
    ("", None)
  }

  let is_tx_audit = is_transactional_audit_persistence(interaction.persistence)
  let need_audit_full_snapshot = !self.transactional_audit_callbacks.is_empty() &&
    (is_tx_audit || force_audit_full_snapshot)
  let dyn_full = self.compute_dynamic_full_old_record_entities(
    force_full_old_record=need_audit_full_snapshot,
  )
  let scheduled_erasures : Array[ScheduledSubjectErasure] = []
  let deferred_trigger_due_at_ms : Array[Int64] = []
  if !is_get {
    match self.action_handlers.get(interaction_name) {
      Some(action_fn) => {
        let loan = Loan::new("action", interaction_name, left_running~)
        let context_tx = ContextTx::new(tx)
        let write_ctx : ActionWriteContext = {
          loan,
          tx: context_tx,
          storage: self.storage,
          derived_guard: self.derived_guard,
          events,
          current_ms: now_ms,
          isolation: attempt_isolation,
          supports_for_update: use_for_update,
          interaction_name,
          interaction_visibility: interaction.visibility,
          hooks: self.hooks,
          full_old_record_entities: dyn_full,
          touched_secret_values: secret_values,
          scheduled_erasures,
          deferred_trigger_due_at_ms,
        }
        loan.lasts_for(context_tx, async fn() raise RuntimeError {
          action_fn(write_ctx, ctx) catch {
            err =>
              raise lift_runtime_error(
                interaction_name,
                self.raised_by_handler(err),
              )
          }
        })
      }
      None => ()
    }
  }

  let should_skip_propagation = skip_scheduler &&
    events.length() == 0 &&
    self.registry.registered_handles().length() == 0
  if !should_skip_propagation {
    sched.propagate_with_async_hooks(
      self.storage,
      tx,
      now_ms,
      events,
      self.hooks,
      self.async_hooks,
      full_old_record_entities=Some(dyn_full),
      left_running~,
    )
  }

  // Phase 1 hook (non-reentrant): runs after propagation converges and BEFORE
  // tail-phase auto `erase_subject`, `Get` query readback, `after_dispatch`, and idempotency finalization.
  self.run_phase1_hooks_and_propagate_once(
    sched,
    tx,
    now_ms,
    events,
    force_full_old_record=need_audit_full_snapshot,
    left_running~,
  )

  // Same-transaction tail-phase subject PII erasure (imperative `schedule_erase_subject`
  // + declarative `Interaction.auto_erase_subject`). Preserves the in-flight interaction's
  // own `_InteractionEvent_` and `_DispatchIdempotency_` rows, merges all erasure mutations
  // into `events` for a single unified `before_commit`, and collects external blob descriptors
  // strictly for post-commit reclamation.
  match interaction.auto_erase_subject {
    Some(auto_spec) => {
      let resolved_sid = match
        extract_context_path_string(
          interaction_name,
          ctx,
          auto_spec.subject_id_path,
        ) {
        Some(sid) => sid
        None =>
          raise RuntimeError::InvalidPayload(
            interaction=interaction_name,
            detail="auto_erase_subject failed to resolve non-empty subject_id at path '" +
              auto_spec.subject_id_path +
              "'",
          )
      }
      let pii_mode = auto_erase_mode_to_pii_erasure_mode(auto_spec.mode)
      let mut already_queued = false
      for req in scheduled_erasures {
        if req.subject_kind == auto_spec.subject_kind &&
          req.subject_id == resolved_sid &&
          req.mode == pii_mode {
          already_queued = true
          break
        }
      }
      if !already_queued {
        scheduled_erasures.push({
          subject_kind: auto_spec.subject_kind,
          subject_id: resolved_sid,
          mode: pii_mode,
        })
      }
    }
    None => ()
  }
  let also_let_go : Array[String] = []
  if scheduled_erasures.length() > 0 {
    let skip_ev : (String, String)? = if ev_id.length() > 0 {
      Some((interaction.event_entity_name, ev_id))
    } else {
      None
    }
    let skip_idem_pair = idem.map(idem => {
      (
        idem.scope_namespace,
        @storage.dispatch_idempotency_key_hash(idem.stored_key),
      )
    })
    for req in scheduled_erasures {
      let erase_events : Array[@storage.RecordMutationEvent] = []
      let (_rep, erased_let_go) = {
        // Also when the erasure fails half way
        defer events.append(erase_events)
        self.erase_subject_in_tx(
          tx,
          sched,
          now_ms,
          req.subject_kind,
          req.subject_id,
          req.mode,
          erase_events,
          skip_event=skip_ev,
          skip_idempotency_key=skip_idem_pair,
          run_before_commit=false,
          force_full_old_record=need_audit_full_snapshot,
          left_running~,
        )
      }
      also_let_go.append(@storage.external_blobs_let_go(erase_events))
      also_let_go.append(erased_let_go)
    }
  }

  let want_get_audit_ids = is_get &&
    persist_event &&
    capture_result_ids &&
    ev_id.length() > 0
  let (data, captured_get_ids) : (Array[@storage.Record], Array[String]) = if is_get {
    self.execute_get_query_with_audit_ids(
      ReadExecutor::Tx(tx),
      interaction,
      query_opt,
      capture_ids=want_get_audit_ids,
    )
  } else {
    ([], [])
  }

  // Persist ordered result IDs into `_InteractionEvent_.result_ids_json` in the same tx
  // when `EventPersistence::TransactionalAudit(capture_result_ids=true)` is active.
  if persist_event && capture_result_ids && ev_id.length() > 0 {
    let has_result_ids_col = match
      self.storage.table_map(@kernel.Cap::mint()).entities.get(
        interaction.event_entity_name,
      ) {
      Some(m) => m.column_by_property.contains("result_ids_json")
      None => false
    }
    if has_result_ids_col {
      let result_ids : Array[Json] = []
      if is_get {
        for rid in captured_get_ids {
          result_ids.push(Json::string(rid))
        }
      } else {
        let seen_ids : Map[String, Bool] = Map([])
        for ev in events {
          if ev.record_name != interaction.event_entity_name &&
            ev.record_id.length() > 0 &&
            !seen_ids.contains(ev.record_id) {
            seen_ids.set(ev.record_id, true)
            result_ids.push(Json::string(ev.record_id))
          }
        }
      }
      let ids_json = @text.json_text(Json::array(result_ids))
      let audit_events : Array[@storage.RecordMutationEvent] = []
      let _ = self.storage.update_in_tx(
        @kernel.Cap::mint(),
        tx,
        interaction.event_entity_name,
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(ev_id)),
        Map([("result_ids_json", @driver.SqlValue::Text(ids_json))]),
        audit_events,
        old_record_policy=@storage.UpdateOldRecordPolicy::PlanDriven,
      ) catch {
        err => raise RuntimeError::Storage(err)
      }
    }
  }

  let after_dispatch_context : Map[String, Json] = Map([])
  match self.after_dispatch_handlers.get(interaction_name) {
    Some(handlers) => {
      let after_ctx : AfterDispatchContext = {
        reads: { reader: Tx(tx), storage: self.storage, secret_values, },
        current_ms: now_ms,
        isolation: attempt_isolation,
        interaction_name,
        event_id: ev_id,
        interaction_ctx: ctx,
        mutations: [],
      }
      for handler in handlers {
        let partial = handler({
          ..after_ctx,
          mutations: detached_events(events),
        }) catch {
          err =>
            raise lift_runtime_error(
              interaction_name,
              self.raised_by_handler(err),
            )
        }
        for k, v in partial {
          after_dispatch_context.set(k, handler_json(interaction_name, k, v))
        }
      }
    }
    None => ()
  }

  collect_secret_values_from_events(
    self.schema.plan(),
    self.storage.table_map(@kernel.Cap::mint()),
    events,
    secret_values,
  )
  let clean_after_dispatch_context = @secret_values.fields_without(
    after_dispatch_context, secret_keys,
  )

  if !defer_transactional_audit &&
    is_tx_audit &&
    !self.transactional_audit_callbacks.is_empty() {
    self.run_transactional_audit_callbacks_in_tx(
      tx,
      interaction_name,
      ev_id,
      ctx.user_id,
      ctx,
      now_ms,
      attempt_isolation,
      events,
      secret_keys,
      secret_values,
      extra_ignored_record_names=[interaction.event_entity_name],
    )
  }

  if idem is Some(idem) {
    self.keep_for_replay(
      tx,
      idem,
      interaction_name,
      ev_id,
      events,
      clean_after_dispatch_context,
      deferred_trigger_due_at_ms.get(0),
      now_ms,
    )
  }

  // Phase 2 hook: runs after idempotency finalization and right before SQL COMMIT.
  self.notify_before_commit_in_tx(@kernel.Cap::mint(), tx, events)
  let outcome = idem.map(_ => DispatchOutcome::Applied)
  {
    event_id: ev_id,
    deferred_to_ms: deferred_trigger_due_at_ms.get(0),
    events,
    data,
    outcome,
    after_dispatch_context: clean_after_dispatch_context,
    persisted_payload_json,
    also_let_go,
  }
}

///|
/// Static isolation for a transactional `Controller::dispatch` of `interaction`,
/// decided before BEGIN: the Pass 6 per-interaction isolation `plan_iso`, raised to
/// `Serializable` when the schema has a computation that needs it
/// (`CompiledSchemaPlan::serializable_computation_ids`) and `interaction` is not
/// a `Get` and has a registered action handler. A handler may write any record, so
/// the records it touches are not limited to `Interaction.data` or the admission
/// locked records that Pass 6 starts from; a declared `data` does not exempt it.
fn Controller::dispatch_static_isolation(
  self : Controller,
  interaction : @core.Interaction,
  plan_iso : @core.ExecutionIsolation,
) -> @core.ExecutionIsolation {
  if interaction.action.kind != @core.ActionKind::Get &&
    self.action_handlers.contains(interaction.name) &&
    self.schema.plan().serializable_computation_ids.length() > 0 {
    @core.ExecutionIsolation::Serializable
  } else {
    plan_iso
  }
}

///|
/// The options a transactional dispatch of `interaction` runs with: `options` at the
/// isolation it asks for or, when it asks for none, at `dispatch_static_isolation`.
fn Controller::resolve_dispatch_isolation(
  self : Controller,
  interaction : @core.Interaction,
  plan_opt : @core.InteractionExecutionPlan?,
  options : DispatchOptions,
) -> DispatchOptions {
  match plan_opt {
    Some(plan) =>
      resolve_plan_isolation(
        self.dispatch_static_isolation(interaction, plan.isolation),
        options,
      )
    None => options
  }
}

///|
/// Whether a transaction at `actual` satisfies `required` (`ReadCommitted` < `Serializable`).
/// An interaction planned `ReadOnly` is run at `ReadCommitted`, so every transaction does.
fn isolation_satisfies(
  actual : @driver.IsolationLevel,
  required : @driver.IsolationLevel,
) -> Bool {
  match (actual, required) {
    (Serializable, _) | (_, ReadCommitted) => true
    (ReadCommitted, Serializable) => false
  }
}

///|
/// Dispatches an `InteractionVisibility::Internal` (or any) interaction authorized with
/// an explicit `InternalDispatchCredential`.
pub async fn Controller::dispatch_internal(
  self : Controller,
  interaction_name : String,
  ctx : InteractionContext,
  credential~ : InternalDispatchCredential = InternalDispatchCredential::system(
    "internal",
  ),
  options~ : DispatchOptions = DispatchOptions::default(),
) -> DispatchResult raise RuntimeError {
  self.dispatch(
    interaction_name,
    ctx,
    options=options.with_internal_credential(credential),
  )
}

///|
/// Dispatches an interaction according to its `CompiledSchemaPlan` execution mode:
/// - `ExecutionMode::ReadOnlyQuery` (unsubscribed `ActionKind::Get` without locks/idempotency):
///   executes transaction-free via `ReadExecutor::Driver` (routing to `read_replica_driver`
///   when `plan.route_to_read_replica == true` and a replica driver is configured) with zero
///   `_InteractionEvent_` writes, zero write transaction locks, zero scheduler wakeups, and
///   zero retention hooks.
/// - `ExecutionMode::TransactionalRead` / `ExecutionMode::TransactionalWrite`:
///   runs inside a retryable atomic transaction at Pass 6 static isolation, raised before BEGIN to
///   `Serializable` when a write action handler is registered and a computation needs it
///   (unless `options.isolation_override` is set):
///   `AdmissionSnapshot` locking -> effective admission conditions -> idempotency check/claim ->
///   optional `_InteractionEvent_` insert -> guarded action execution -> topological `Scheduler`
///   propagation -> Phase 1 non-reentrant `after_propagation_before_finalize` hook ->
///   optional tail-phase same-tx subject erasure -> optional `Get` data query ->
///   in-transaction `after_dispatch` -> idempotency finish -> Phase 2 `before_commit` hooks ->
///   commit -> post-commit blob reclaim / telemetry / Stage P -> optional post-dispatch retention.
pub async fn Controller::dispatch(
  self : Controller,
  interaction_name : String,
  ctx : InteractionContext,
  options~ : DispatchOptions = DispatchOptions::default(),
) -> DispatchResult raise RuntimeError {
  self.dispatch_with_post_commit_depth(
    interaction_name,
    ctx,
    options~,
    post_commit_depth=0,
  )
}

///|
/// What a dispatch is made under, when it is only to be made while something the caller holds in
/// the database still stands.
///
/// `take` runs in the transaction of the dispatch, before anything else in it, and again in each
/// attempt. It looks at what is held and says whether to go on. With `takes_effect` it also writes
/// down that the dispatch has been made, which commits with the dispatch or not at all. Where it
/// says not to go on, what it wrote commits, no handler is called, and the dispatch leaves nothing:
/// no event, no idempotency record, no outbox entry.
///
/// `settle` runs last in the same transaction, with the mutation events of the dispatch and the time
/// its action has deferred the scheduled trigger to.
///
/// A dispatch that writes nothing has no transaction of its own: a `Get` that only reads, an event
/// source that is neither persisted nor idempotent. There `take` runs in a transaction before it
/// without `takes_effect` and in another one after it with `takes_effect`, and `settle` does not
/// run. Such a dispatch can be made once more when the process is gone in between.
pub(all) struct DispatchClaim {
  take : async (&@driver.TransactionConn, Bool) -> Bool
  settle : async (
    &@driver.TransactionConn,
    Array[@storage.RecordMutationEvent],
    Int64?,
  ) -> Unit
}

///|
/// Takes `claim` in a transaction of its own, for a dispatch that has none.
async fn Controller::take_claim(
  self : Controller,
  claim : DispatchClaim?,
  operation : String,
  options : DispatchOptions,
  takes_effect~ : Bool,
) -> Bool raise RuntimeError {
  guard claim is Some(claim) else { return true }
  run_with_transaction_retry(
    self.driver,
    operation,
    options,
    async fn(tx, _isolation, _attempt_num) { (claim.take)(tx, takes_effect) },
    on_rollback=fn(tid) { self.notify_rollback(tid) },
  ).then(done => done.0)
}

///|
/// Dispatches an interaction under `claim`. `None` says that the claim no longer stood and that
/// nothing was dispatched.
pub async fn Controller::dispatch_under_claim(
  self : Controller,
  _cap : @kernel.Cap,
  interaction_name : String,
  ctx : InteractionContext,
  claim : DispatchClaim,
  options~ : DispatchOptions = DispatchOptions::default(),
) -> DispatchResult? raise RuntimeError {
  self.dispatch_claimed(interaction_name, ctx, options, 0, Some(claim))
}

///|
/// Dispatches an event source under `claim`. `None` says that the claim no longer stood and that
/// nothing was dispatched.
pub async fn Controller::dispatch_event_source_under_claim(
  self : Controller,
  _cap : @kernel.Cap,
  event_source_name : String,
  ctx : InteractionContext,
  claim : DispatchClaim,
  options~ : DispatchOptions = DispatchOptions::default(),
) -> DispatchResult? raise RuntimeError {
  self.dispatch_event_source_claimed(
    event_source_name,
    ctx,
    options,
    0,
    Some(claim),
  )
}

///|
/// The result of a dispatch made under no claim, which nothing can refuse.
fn unclaimed_result(
  name : String,
  result : DispatchResult?,
) -> DispatchResult raise RuntimeError {
  match result {
    Some(res) => res
    None =>
      raise RuntimeError::Unsupported(
        "the dispatch of '" + name + "' was refused by a claim it does not have",
      )
  }
}

///|
async fn Controller::dispatch_with_post_commit_depth(
  self : Controller,
  interaction_name : String,
  ctx : InteractionContext,
  options~ : DispatchOptions = DispatchOptions::default(),
  post_commit_depth~ : Int32 = 0,
) -> DispatchResult raise RuntimeError {
  unclaimed_result(
    interaction_name,
    self.dispatch_claimed(
      interaction_name,
      ctx,
      options,
      post_commit_depth,
      None,
    ),
  )
}

///|
async fn Controller::dispatch_claimed(
  self : Controller,
  interaction_name : String,
  ctx : InteractionContext,
  options : DispatchOptions,
  post_commit_depth : Int32,
  claim : DispatchClaim?,
) -> DispatchResult? raise RuntimeError {
  let options = options.detached()
  let secret_keys = collect_interaction_secret_keys(
    self.schema,
    interaction_name,
  )
  let payload_secrets = self.interaction_payload_secrets(interaction_name)
  let secret_values = self.collect_secret_values_from_context(
    ctx, secret_keys, payload_secrets,
  )
  try {
    let interaction = match self.schema.find_interaction(interaction_name) {
      Some(i) => i
      None => raise RuntimeError::UnknownInteraction(interaction_name)
    }
    enforce_internal_visibility_gate(interaction, options.internal_credential)
    // Under a claim the payload is of the columns of a record that is there already.
    let json_limit = if claim is Some(_) {
      @text.MAX_READ_JSON_DEPTH
    } else {
      @text.MAX_JSON_DEPTH
    }
    validate_payload(interaction, ctx, json_limit~)
    self.refuse_unreadable_records(
      interaction_name,
      ctx.payload,
      payload_secrets,
    )
    let plan_opt = self.schema.plan().find_interaction_plan(interaction_name)
    let now_ms = self.clock.now_ms()
    let emit_telemetry = match plan_opt {
      Some(plan) => plan.emit_telemetry
      None => false
    }

    match plan_opt {
      Some(plan) if plan.execution_mode == @core.ExecutionMode::ReadOnlyQuery => {
        let target_driver : &@driver.DatabaseDriver = if plan.route_to_read_replica {
          match self.read_replica_driver {
            Some(replica) => {
              if replica.dialect() != self.driver.dialect() {
                raise RuntimeError::Unsupported(
                  "read_replica_driver dialect does not match primary driver dialect",
                )
              }
              replica
            }
            None => self.driver
          }
        } else {
          self.driver
        }
        if !self.take_claim(
            claim,
            interaction_name,
            options,
            takes_effect=false,
          ) {
          return None
        }
        let ro_res = self.execute_readonly_get_dispatch(
          match self.within {
            Some(tx) => ReadExecutor::Tx(tx)
            None => ReadExecutor::Driver(target_driver)
          },
          interaction,
          ctx,
          options.query,
          now_ms,
          @driver.IsolationLevel::ReadCommitted,
          secret_keys,
          secret_values,
        )
        let mut telemetry_failures : Array[PostCommitPhaseFailure] = []
        if emit_telemetry && self.telemetry_sink is Some(_) {
          let payload_json = self.interaction_telemetry_payload_json(
            interaction,
            plan_opt,
            ctx.payload,
          )
          telemetry_failures = self.emit_telemetry_best_effort(
            {
              interaction_name,
              is_event_source: false,
              event_id: ro_res.event_id,
              user_id: ctx.user_id,
              payload_json,
              read_only: true,
              result_count: ro_res.data.length(),
              mutation_count: 0,
              occurred_at_ms: now_ms,
            },
            secret_values,
          )
        }
        if !self.take_claim(claim, interaction_name, options, takes_effect=true) {
          return None
        }
        return Some({
          ..ro_res,
          post_commit_phase: PostCommitPhase::of_uncommitted(telemetry_failures),
        })
      }
      _ => ()
    }

    let effective_options = self.resolve_dispatch_isolation(
      interaction, plan_opt, options,
    )
    let run_retention_hook = match plan_opt {
      Some(plan) => plan.run_retention_hook
      None => true
    }
    let idem = self.idempotent_dispatch(
      interaction,
      plan_opt,
      ctx,
      options.internal_credential,
    )
    // A claim lets a dispatch through once, and each firing of a trigger is another dispatch,
    // whatever key its row gives it.
    let idem = if claim is Some(_) { None } else { idem }
    self.require_ready(@kernel.Cap::mint(), "dispatch", Dispatch)
    let sched = self.ensure_scheduler()
    let use_for_update = self.driver.capabilities().supports_for_update

    run_with_transaction_retry(
      self.driver,
      interaction_name,
      effective_options,
      async fn(tx, attempt_isolation, _attempt_num) {
        if claim is Some(claim) && !(claim.take)(tx, true) {
          return None
        }
        let out = self.execute_dispatch_attempt_in_tx(
          tx,
          interaction,
          plan_opt,
          ctx,
          options.query,
          idem,
          sched,
          now_ms,
          attempt_isolation,
          use_for_update,
          secret_keys,
          secret_values,
        )
        if claim is Some(claim) {
          (claim.settle)(tx, out.events, out.deferred_to_ms)
        }
        Some(out)
      },
      on_rollback=fn(tid) { self.notify_rollback(tid) },
    ).then(async fn(done) noraise {
      let (attempt_out, attempts, committed_isolation) = done
      guard attempt_out is Some(attempt_out) else { return None }
      let event_id = attempt_out.event_id
      let events = @kept_events.KeptEvents::new(attempt_out.events)
      let data = attempt_out.data
      let outcome = attempt_out.outcome
      let after_dispatch_context = attempt_out.after_dispatch_context
      let persisted_payload_json = attempt_out.persisted_payload_json

      if outcome == Some(DispatchOutcome::Replayed) {
        return Some({
          event_id,
          interaction_name,
          mutations: self.told_events(events),
          data: [],
          read_only: false,
          entity_retention: None,
          outcome,
          attempts,
          isolation: committed_isolation,
          post_commit_phase: PostCommitPhase::not_run(),
          side_effect_results: [],
          after_dispatch_context,
          scheduled_trigger_deferred_to_ms: attempt_out.deferred_to_ms,
          error: None,
        })
      }

      let earlier_failures : Array[PostCommitPhaseFailure] = []
      let redacted_ctx = self.redact_interaction_context_secrets(
        ctx, secret_keys, payload_secrets,
      )

      if emit_telemetry && self.telemetry_sink is Some(_) {
        let payload_json = match persisted_payload_json {
          Some(s) => s
          None =>
            self.interaction_telemetry_payload_json(
              interaction,
              plan_opt,
              ctx.payload,
            )
        }
        earlier_failures.append(
          self.emit_telemetry_best_effort(
            {
              interaction_name,
              is_event_source: false,
              event_id,
              user_id: ctx.user_id,
              payload_json,
              read_only: false,
              result_count: data.length(),
              mutation_count: events.length(),
              occurred_at_ms: now_ms,
            },
            secret_values,
          ),
        )
      }

      let (post_commit_phase, side_effect_results) = self.run_post_commit_phase(
        interaction_name,
        redacted_ctx,
        event_id,
        events,
        after_dispatch_context,
        also_let_go=attempt_out.also_let_go,
        earlier_failures~,
        secret_keys~,
        secret_values~,
        post_commit_depth~,
      )

      let entity_retention : EntityRetentionHookOutcome? = if self.config.run_retention_after_dispatch &&
        run_retention_hook {
        Some(self.retention_after_dispatch(secret_values))
      } else {
        None
      }
      Some({
        event_id,
        interaction_name,
        mutations: self.told_events(events),
        data,
        read_only: false,
        entity_retention,
        outcome,
        attempts,
        isolation: committed_isolation,
        post_commit_phase,
        side_effect_results,
        after_dispatch_context,
        scheduled_trigger_deferred_to_ms: attempt_out.deferred_to_ms,
        error: None,
      })
    })
  } catch {
    err =>
      raise sanitize_runtime_error_with_keys(err, secret_keys, secret_values)
  }
}

///|
/// Builds the persisted row map for an `EventSource` target entity, supporting both
/// `_InteractionEvent_` and custom domain event entities (webhooks, system bootstrap events).
/// Framework system columns (`interaction_name`, `event_source_name`, `user_id`,
/// `payload_json`, `created_at`) are ALWAYS assigned authoritatively by the runtime
/// and can never be spoofed by `ctx.payload`.
fn Controller::build_event_source_row_data(
  self : Controller,
  es : @core.EventSource,
  ctx : InteractionContext,
  now_ms : Int64,
) -> Map[String, @driver.SqlValue] raise RuntimeError {
  let secrets = self.event_source_payload_secrets(es.name)
  let event_data : Map[String, @driver.SqlValue] = Map([])
  if es.entity_name == @core.interaction_event_entity_name {
    event_data.set("interaction_name", @driver.SqlValue::Text(es.name))
    event_data.set(
      "user_id",
      match ctx.user_id {
        Some(u) => @driver.SqlValue::Text(u)
        None => @driver.SqlValue::Null
      },
    )
    event_data.set(
      "payload_json",
      @driver.SqlValue::Text(
        self.serialize_payload_json(es.name, ctx.payload, secrets),
      ),
    )
    event_data.set("created_at", @driver.SqlValue::Int(now_ms))
    return event_data
  }
  let base_name = self.storage
    .table_map(@kernel.Cap::mint())
    .resolve_base_entity_name(es.entity_name)
  let entity_mapping_opt = match
    self.storage.table_map(@kernel.Cap::mint()).get_entity(es.entity_name) {
    Some(m) => Some(m)
    None => self.storage.table_map(@kernel.Cap::mint()).get_entity(base_name)
  }
  let has_col = fn(col : String) -> Bool {
    match entity_mapping_opt {
      Some(m) => m.column_by_property.contains(col)
      None => false
    }
  }
  ctx.payload.each(fn(k, v) { if has_col(k) { event_data.set(k, v) } })
  // Authoritatively overwrite framework system columns so external payloads cannot spoof them.
  if has_col("interaction_name") {
    event_data.set("interaction_name", @driver.SqlValue::Text(es.name))
  }
  if has_col("event_source_name") {
    event_data.set("event_source_name", @driver.SqlValue::Text(es.name))
  }
  if has_col("user_id") {
    event_data.set(
      "user_id",
      match ctx.user_id {
        Some(u) => @driver.SqlValue::Text(u)
        None => @driver.SqlValue::Null
      },
    )
  }
  if has_col("payload_json") {
    event_data.set(
      "payload_json",
      @driver.SqlValue::Text(
        self.serialize_payload_json(es.name, ctx.payload, secrets),
      ),
    )
  }
  if has_col("created_at") {
    event_data.set("created_at", @driver.SqlValue::Int(now_ms))
  }
  event_data
}

///|
/// Dispatches a non-user `EventSource` (such as an external webhook or system bootstrap event)
/// honoring its `CompiledSchemaPlan` (`EventSourceExecutionPlan`) for event persistence,
/// idempotency deduplication, Pass 6 static transaction isolation, topological computation
/// propagation, two-phase transactional hooks, and Stage P side effects.
pub async fn Controller::dispatch_event_source(
  self : Controller,
  event_source_name : String,
  ctx : InteractionContext,
  options~ : DispatchOptions = DispatchOptions::default(),
) -> DispatchResult raise RuntimeError {
  self.dispatch_event_source_with_post_commit_depth(
    event_source_name,
    ctx,
    options~,
    post_commit_depth=0,
  )
}

///|
async fn Controller::dispatch_event_source_with_post_commit_depth(
  self : Controller,
  event_source_name : String,
  ctx : InteractionContext,
  options~ : DispatchOptions = DispatchOptions::default(),
  post_commit_depth~ : Int32 = 0,
) -> DispatchResult raise RuntimeError {
  unclaimed_result(
    event_source_name,
    self.dispatch_event_source_claimed(
      event_source_name,
      ctx,
      options,
      post_commit_depth,
      None,
    ),
  )
}

///|
async fn Controller::dispatch_event_source_claimed(
  self : Controller,
  event_source_name : String,
  ctx : InteractionContext,
  options : DispatchOptions,
  post_commit_depth : Int32,
  claim : DispatchClaim?,
) -> DispatchResult? raise RuntimeError {
  let options = options.detached()
  let secret_keys = collect_all_schema_secret_keys(self.schema)
  let payload_secrets = self.event_source_payload_secrets(event_source_name)
  let secret_values = self.collect_secret_values_from_context(
    ctx, secret_keys, payload_secrets,
  )
  try {
    let es = match self.schema.find_event_source(event_source_name) {
      Some(s) => s
      None => raise RuntimeError::UnknownInteraction(event_source_name)
    }
    self.refuse_unreadable_records(
      event_source_name,
      ctx.payload,
      payload_secrets,
    )
    for col in self.collect_event_source_secret_columns(es) {
      secret_keys.set(col, true)
    }
    let es_plan_opt = self.schema
      .plan()
      .find_event_source_plan(event_source_name)
    let persist_event = match es_plan_opt {
      Some(p) => p.persist_event
      None => true
    }
    let emit_telemetry = match es_plan_opt {
      Some(p) => p.emit_telemetry
      None => false
    }
    let skip_scheduler = match es_plan_opt {
      Some(p) => p.skip_scheduler_wakeup
      None => false
    }
    let effective_options = match es_plan_opt {
      Some(p) => resolve_plan_isolation(p.isolation, options)
      None => options
    }
    let idem = self.idempotent_event_source_dispatch(es, ctx)
    let now_ms = self.clock.now_ms()

    let prepared_event_data : Map[String, @driver.SqlValue]? = if persist_event {
      let data = self.build_event_source_row_data(es, ctx, now_ms)
      self.derived_guard.check_write(es.entity_name, data)
      Some(data)
    } else {
      None
    }

    if !persist_event && idem is None {
      if !self.take_claim(claim, event_source_name, options, takes_effect=false) {
        return None
      }
      let mut telemetry_failures : Array[PostCommitPhaseFailure] = []
      if emit_telemetry && self.telemetry_sink is Some(_) {
        telemetry_failures = self.emit_telemetry_best_effort(
          {
            interaction_name: event_source_name,
            is_event_source: true,
            event_id: "",
            user_id: ctx.user_id,
            payload_json: self.event_source_telemetry_payload_json(
              es,
              ctx.payload,
            ),
            read_only: false,
            result_count: 0,
            mutation_count: 0,
            occurred_at_ms: now_ms,
          },
          secret_values,
        )
      }
      if !self.take_claim(claim, event_source_name, options, takes_effect=true) {
        return None
      }
      return Some({
        event_id: "",
        interaction_name: event_source_name,
        mutations: [],
        data: [],
        read_only: false,
        entity_retention: None,
        outcome: None,
        attempts: 1,
        isolation: effective_options.isolation,
        post_commit_phase: PostCommitPhase::of_uncommitted(telemetry_failures),
        side_effect_results: [],
        after_dispatch_context: Map([]),
        scheduled_trigger_deferred_to_ms: None,
        error: None,
      })
    }

    // As for an interaction, a claim is enough.
    let idem = if claim is Some(_) { None } else { idem }
    self.require_ready(@kernel.Cap::mint(), "dispatch_event_source", Dispatch)
    let sched = self.ensure_scheduler()

    run_with_transaction_retry(
      self.driver,
      event_source_name,
      effective_options,
      async fn(tx, attempt_isolation, _attempt_num) {
        if claim is Some(claim) && !(claim.take)(tx, true) {
          return None
        }
        let out = self.with_attempt_events(
          event_source_name,
          secret_keys~,
          secret_values~,
          async fn(events) {
            if idem is Some(idem) &&
              self.replay_or_claim(
                tx, idem, event_source_name, now_ms, secret_keys,
              )
              is Some(replayed) {
              return (
                replayed.event_id,
                replayed.events,
                Some(DispatchOutcome::Replayed),
                replayed.after_dispatch_context,
              )
            }

            let ev_id = match prepared_event_data {
              Some(event_data) => {
                let event_rec = insert_entity_row_in_tx(
                  self.storage,
                  tx,
                  es.entity_name,
                  event_data,
                  events,
                  now_ms,
                )
                match event_rec.id() {
                  Some(id) => id
                  None => ""
                }
              }
              None => ""
            }

            let should_skip_propagation = skip_scheduler &&
              events.length() == 0 &&
              self.registry.registered_handles().length() == 0
            if !should_skip_propagation {
              sched.propagate_with_async_hooks(
                self.storage,
                tx,
                now_ms,
                events,
                self.hooks,
                self.async_hooks,
              )
            }

            self.run_phase1_hooks_and_propagate_once(sched, tx, now_ms, events)

            let after_dispatch_context : Map[String, Json] = Map([])
            match self.after_dispatch_handlers.get(event_source_name) {
              Some(handlers) => {
                let after_ctx : AfterDispatchContext = {
                  reads: {
                    reader: Tx(tx),
                    storage: self.storage,
                    secret_values,
                  },
                  current_ms: now_ms,
                  isolation: attempt_isolation,
                  interaction_name: event_source_name,
                  event_id: ev_id,
                  interaction_ctx: ctx,
                  mutations: [],
                }
                for handler in handlers {
                  let partial = handler({
                    ..after_ctx,
                    mutations: detached_events(events),
                  }) catch {
                    err =>
                      raise lift_runtime_error(
                        event_source_name,
                        self.raised_by_handler(err),
                      )
                  }
                  for k, v in partial {
                    after_dispatch_context.set(
                      k,
                      handler_json(event_source_name, k, v),
                    )
                  }
                }
              }
              None => ()
            }

            collect_secret_values_from_events(
              self.schema.plan(),
              self.storage.table_map(@kernel.Cap::mint()),
              events,
              secret_values,
            )
            let clean_after_dispatch_context = @secret_values.fields_without(
              after_dispatch_context, secret_keys,
            )

            if idem is Some(idem) {
              self.keep_for_replay(
                tx,
                idem,
                event_source_name,
                ev_id,
                events,
                clean_after_dispatch_context,
                None,
                now_ms,
              )
            }

            self.notify_before_commit_in_tx(@kernel.Cap::mint(), tx, events)
            let outcome = idem.map(_ => DispatchOutcome::Applied)
            (ev_id, events, outcome, clean_after_dispatch_context)
          },
        )
        if claim is Some(claim) {
          (claim.settle)(tx, out.1, None)
        }
        Some(out)
      },
      on_rollback=fn(tid) { self.notify_rollback(tid) },
    ).then(async fn(done) noraise {
      let (attempt_out, attempts, committed_isolation) = done
      guard attempt_out
        is Some((event_id, events, outcome, after_dispatch_context)) else {
        return None
      }
      let events = @kept_events.KeptEvents::new(events)

      if outcome == Some(DispatchOutcome::Replayed) {
        return Some({
          event_id,
          interaction_name: event_source_name,
          mutations: self.told_events(events),
          data: [],
          read_only: false,
          entity_retention: None,
          outcome,
          attempts,
          isolation: committed_isolation,
          post_commit_phase: PostCommitPhase::not_run(),
          side_effect_results: [],
          after_dispatch_context,
          scheduled_trigger_deferred_to_ms: None,
          error: None,
        })
      }

      let redacted_ctx = self.redact_interaction_context_secrets(
        ctx, secret_keys, payload_secrets,
      )

      let mut telemetry_failures : Array[PostCommitPhaseFailure] = []
      if emit_telemetry && self.telemetry_sink is Some(_) {
        telemetry_failures = self.emit_telemetry_best_effort(
          {
            interaction_name: event_source_name,
            is_event_source: true,
            event_id,
            user_id: ctx.user_id,
            payload_json: self.event_source_telemetry_payload_json(
              es,
              ctx.payload,
            ),
            read_only: false,
            result_count: 0,
            mutation_count: events.length(),
            occurred_at_ms: now_ms,
          },
          secret_values,
        )
      }

      let (post_commit_phase, side_effect_results) = self.run_post_commit_phase(
        event_source_name,
        redacted_ctx,
        event_id,
        events,
        after_dispatch_context,
        earlier_failures=telemetry_failures,
        secret_keys~,
        secret_values~,
        post_commit_depth~,
      )

      let entity_retention : EntityRetentionHookOutcome? = if self.config.run_retention_after_dispatch &&
        persist_event {
        Some(self.retention_after_dispatch(secret_values))
      } else {
        None
      }
      Some({
        event_id,
        interaction_name: event_source_name,
        mutations: self.told_events(events),
        data: [],
        read_only: false,
        entity_retention,
        outcome,
        attempts,
        isolation: committed_isolation,
        post_commit_phase,
        side_effect_results,
        after_dispatch_context,
        scheduled_trigger_deferred_to_ms: None,
        error: None,
      })
    })
  } catch {
    err =>
      raise sanitize_runtime_error_with_keys(err, secret_keys, secret_values)
  }
}

///|
/// Queries records from the controller's underlying `ERStorage`.
pub async fn Controller::find_records(
  self : Controller,
  entity_name : String,
  match_exp~ : @storage.MatchExp = @storage.MatchExp::All,
  query~ : @storage.AttributeQuery = @storage.AttributeQuery::All,
  modifier~ : @storage.Modifier? = None,
  include_distance_as~ : String? = None,
  iterative_scan~ : @storage.HnswIterativeScan? = None,
) -> Array[@storage.Record] raise RuntimeError {
  self
  .reader()
  .find_records(
    self.storage,
    entity_name,
    match_exp~,
    query~,
    modifier~,
    include_distance_as~,
    iterative_scan~,
  )
}

///|
/// Queries a single record from the controller's underlying `ERStorage`.
pub async fn Controller::find_one(
  self : Controller,
  entity_name : String,
  match_exp : @storage.MatchExp,
  query~ : @storage.AttributeQuery = @storage.AttributeQuery::All,
  modifier~ : @storage.Modifier? = None,
  include_distance_as~ : String? = None,
  iterative_scan~ : @storage.HnswIterativeScan? = None,
) -> @storage.Record? raise RuntimeError {
  self
  .reader()
  .find_one(
    self.storage,
    entity_name,
    match_exp,
    query~,
    modifier~,
    include_distance_as~,
    iterative_scan~,
  )
}

///|
/// Counts records matching `match_exp` via SQL `SELECT COUNT(*)`.
pub async fn Controller::count(
  self : Controller,
  entity_name : String,
  match_exp~ : @storage.MatchExp = @storage.MatchExp::All,
) -> Int64 raise RuntimeError {
  self.reader().count(self.storage, entity_name, match_exp~)
}

///|
/// Executes a parameterized SQL `GROUP BY` / aggregate query via `ERStorage`.
pub async fn Controller::aggregate(
  self : Controller,
  entity_name : String,
  request : @storage.AggregateRequest,
) -> Array[@storage.AggregateRow] raise RuntimeError {
  self.reader().aggregate(self.storage, entity_name, request)
}

///|
/// Executes paginated SQL queries (`Offset` or `Keyset` cursor) via `ERStorage`.
pub async fn Controller::find_page(
  self : Controller,
  entity_name : String,
  match_exp~ : @storage.MatchExp = @storage.MatchExp::All,
  query~ : @storage.AttributeQuery = @storage.AttributeQuery::All,
  order_by~ : Array[@storage.OrderBy] = [],
  page~ : @storage.PageRequest,
  include_total~ : Bool = false,
  include_distance_as~ : String? = None,
  iterative_scan~ : @storage.HnswIterativeScan? = None,
) -> @storage.PageResult raise RuntimeError {
  self
  .reader()
  .find_page(
    self.storage,
    entity_name,
    match_exp~,
    query~,
    order_by~,
    page~,
    include_total~,
    include_distance_as~,
    iterative_scan~,
  )
}

///|
/// Batch-hydrates cross-entity equi-join lookups onto cloned `records` using constant
/// $K$ deduplicated parameterized SQL queries and automatic Pass 4 `@secret`/`@secretPii` redaction.
pub async fn Controller::hydrate_lookups(
  self : Controller,
  records : Array[@storage.Record],
  lookups : Array[@storage.EquiJoinLookupSpec],
) -> Array[@storage.Record] raise RuntimeError {
  self.reader().hydrate_lookups(self.storage, records, lookups)
}

///|
/// Queries relation links from the controller's underlying `ERStorage`.
pub async fn Controller::find_relations(
  self : Controller,
  relation_name : String,
  source_id~ : String? = None,
  target_id~ : String? = None,
) -> Array[@storage.Record] raise RuntimeError {
  self
  .reader()
  .find_relations(self.storage, relation_name, source_id~, target_id~)
}

///|
/// Reads a persisted global dictionary / global computation value from `_RealDictionary_`.
pub async fn Controller::get_global_value(
  self : Controller,
  key : String,
) -> @driver.SqlValue? raise RuntimeError {
  self.reader().get_global_value(self.storage, key)
}
