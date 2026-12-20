///|
/// Failure propagation mode for `bt.dispatch(...)` inside `Controller::run_in_business_transaction`.
/// - `Abort`: dispatch raises, marks the business transaction aborted, and rolls back the outer transaction.
/// - `Continue`: failed dispatch rolls back its own `SAVEPOINT` and returns a `DispatchResult` with `error = Some(...)`.
#derive(Eq, Debug)
pub(all) enum BusinessTransactionOnDispatchError {
  Abort
  Continue
}

///|
/// Options controlling `Controller::run_in_business_transaction`.
#derive(Eq, Debug)
pub(all) struct BusinessTransactionOptions {
  name : String
  isolation : @driver.IsolationLevel
  on_dispatch_error : BusinessTransactionOnDispatchError
  max_retries : Int32
  retry_backoff_ms : Array[Int32]
}

///|
pub fn BusinessTransactionOptions::default() -> BusinessTransactionOptions {
  {
    name: "business_transaction",
    isolation: @driver.IsolationLevel::ReadCommitted,
    on_dispatch_error: BusinessTransactionOnDispatchError::Abort,
    max_retries: 5,
    retry_backoff_ms: [2, 5, 10, 25, 50],
  }
}

///|
pub fn BusinessTransactionOptions::new(
  name~ : String = "business_transaction",
  isolation~ : @driver.IsolationLevel = @driver.IsolationLevel::ReadCommitted,
  on_dispatch_error~ : BusinessTransactionOnDispatchError = BusinessTransactionOnDispatchError::Abort,
  max_retries~ : Int32 = 5,
  retry_backoff_ms~ : Array[Int32] = [2, 5, 10, 25, 50],
) -> BusinessTransactionOptions {
  { name, isolation, on_dispatch_error, max_retries, retry_backoff_ms, }
}

///|
/// Final committed outcome returned by `Controller::run_in_business_transaction`.
/// `dispatch_results` carries each applied dispatch after its deferred Stage P
/// (`post_commit` + `RecordMutationSideEffect`) has been flushed post-commit.
#derive(Eq, Debug)
pub(all) struct BusinessTransactionResult[T] {
  value : T
  dispatch_results : Array[DispatchResult]
  entity_retention : EntityRetentionHookOutcome?
}

///|
/// Returns `true` ONLY for same-connection SAVEPOINT-retryable errors inside a business
/// transaction: `40001` (`serialization_failure`), `40P01` (`deadlock_detected`), and
/// `RuntimeError::RetryableWriteConflict`.
/// Connection-fatal errors (`Closed`, `ConnectionFailed`, `57P01`, `SQLITE_BUSY`) and
/// `RuntimeError::RequireSerializableRetry` MUST fail fast without SAVEPOINT retry.
fn is_bt_savepoint_retryable_error(err : RuntimeError) -> Bool {
  match err {
    RuntimeError::RetryableWriteConflict(..) => true
    RuntimeError::Driver(
      @driver.DriverError::RetryableConflict(sqlstate=Some(code), ..),
    ) => code == "40001" || code == "40P01"
    RuntimeError::Storage(
      @storage.StorageError::Driver(
        @driver.DriverError::RetryableConflict(sqlstate=Some(code), ..),
      ),
    ) => code == "40001" || code == "40P01"
    _ => false
  }
}

///|
priv struct DeferredPostCommitItem {
  interaction_name : String
  ctx : InteractionContext
  event_id : String
  mutations : Array[@storage.RecordMutationEvent]
  data : Array[@storage.Record]
  after_dispatch_context : Map[String, Json]
  outcome : DispatchOutcome?
  attempts : Int32
  isolation : @driver.IsolationLevel
  secret_keys : Map[String, Bool]
  secret_values : Array[String]
}

///|
priv struct DeferredAuditInteraction {
  interaction_name : String
  event_entity_name : String
  event_id : String
  user_id : String?
  interaction_ctx : InteractionContext
  secret_keys : Map[String, Bool]
  secret_values : Array[String]
}

///|
/// Explicit scoped capability handle passed into `Controller::run_in_business_transaction`.
/// Owns a single database transaction connection without any reverse reference from `Controller`
/// (acyclic for Perceus safety and safe for concurrent business transactions on one `Controller`).
pub struct BusinessTransactionScope {
  priv controller : Controller
  priv tx : &@driver.TransactionConn
  name : String
  isolation : @driver.IsolationLevel
  on_dispatch_error : BusinessTransactionOnDispatchError
  priv max_retries : Int32
  priv retry_backoff_ms : Array[Int32]
  priv deferred : Array[DeferredPostCommitItem]
  priv deferred_telemetry : Array[TelemetryEvent]
  priv pending_blobs_to_delete : Array[@storage.ExternalBlobDescriptor]
  priv audit_entries : Array[DeferredAuditInteraction]
  priv audit_events : Array[@storage.RecordMutationEvent]
  priv direct_events : Array[@storage.RecordMutationEvent]
  priv direct_secret_values : Array[String]
  priv tx_baseline_snapshots : Map[String, (@storage.Record, Array[String])]
  /// `Controller` clock read when the transaction started; the clock value
  /// (`DefaultValueSpec::NowMs`) of the rows the scope's own write calls insert,
  /// of the rows computations insert while propagating those writes, and of the
  /// rows the commit-time phase 1 hooks and transactional audit callbacks insert.
  /// Dispatches inside the transaction use their own `now_ms`.
  priv tx_started_at_ms : Int64
  priv mut active : Bool
  priv mut aborted : Bool
  priv mut savepoint_seq : Int32
}

///|
pub fn BusinessTransactionScope::is_active(
  self : BusinessTransactionScope,
) -> Bool {
  self.active
}

///|
pub fn BusinessTransactionScope::is_aborted(
  self : BusinessTransactionScope,
) -> Bool {
  self.aborted
}

///|
pub fn BusinessTransactionScope::now_ms(
  self : BusinessTransactionScope,
) -> Int64 {
  self.controller.now_ms()
}

///|
pub fn BusinessTransactionScope::current_isolation(
  self : BusinessTransactionScope,
) -> @driver.IsolationLevel {
  self.isolation
}

///|
pub fn BusinessTransactionScope::deferred_count(
  self : BusinessTransactionScope,
) -> Int32 {
  self.deferred.length()
}

///|
fn BusinessTransactionScope::assert_usable(
  self : BusinessTransactionScope,
) -> Unit raise RuntimeError {
  if !self.active || self.aborted {
    raise RuntimeError::BusinessTransactionBoundary(
      code=BusinessTransactionBoundaryCode::Aborted,
      business_transaction_name=Some(self.name),
      message="business transaction '" +
        self.name +
        "' is already aborted or closed; further operations are rejected",
    )
  }
}

///|
/// Explicitly rejects re-entering `run_in_business_transaction` inside an active business transaction.
pub fn[T] BusinessTransactionScope::run_in_business_transaction(
  self : BusinessTransactionScope,
  _options : BusinessTransactionOptions,
  _f : async (BusinessTransactionScope) -> T,
) -> BusinessTransactionResult[T] raise RuntimeError {
  raise RuntimeError::BusinessTransactionBoundary(
    code=BusinessTransactionBoundaryCode::Reentrant,
    business_transaction_name=Some(self.name),
    message="run_in_business_transaction cannot be nested or re-entered (active=" +
      self.name +
      ")",
  )
}

///|
/// Explicitly rejects `rerun_post_commit` while inside an active business transaction.
pub fn BusinessTransactionScope::rerun_post_commit(
  self : BusinessTransactionScope,
  interaction_name : String,
  _ctx : InteractionContext,
  event_id~ : String = "",
  mutations~ : Array[@storage.RecordMutationEvent] = [],
  after_dispatch_context~ : Map[String, Json] = Map([]),
) -> PostCommitRerunResult raise RuntimeError {
  let _ = event_id
  let _ = mutations
  let _ = after_dispatch_context
  if !self.active {
    raise RuntimeError::BusinessTransactionBoundary(
      code=BusinessTransactionBoundaryCode::Aborted,
      business_transaction_name=Some(self.name),
      message="business transaction '" + self.name + "' is already closed",
    )
  }
  raise RuntimeError::PostCommitRerun(
    code=PostCommitRerunErrorCode::InBusinessTransaction,
    record_name=Some(interaction_name),
    record_id=None,
    business_transaction_name=Some(self.name),
    message="rerun_post_commit cannot run inside an active business transaction (" +
      self.name +
      ")",
  )
}

///|
/// Explicitly rejects `rerun_create_mutation_side_effects` while inside an active business transaction.
pub fn BusinessTransactionScope::rerun_create_mutation_side_effects(
  self : BusinessTransactionScope,
  record_name : String,
  record_id : String,
  mutation_kind~ : @core.MutationEventKind = @core.MutationEventKind::Create,
) -> PostCommitRerunResult raise RuntimeError {
  let _ = mutation_kind
  if !self.active {
    raise RuntimeError::BusinessTransactionBoundary(
      code=BusinessTransactionBoundaryCode::Aborted,
      business_transaction_name=Some(self.name),
      message="business transaction '" + self.name + "' is already closed",
    )
  }
  raise RuntimeError::PostCommitRerun(
    code=PostCommitRerunErrorCode::InBusinessTransaction,
    record_name=Some(record_name),
    record_id=Some(record_id),
    business_transaction_name=Some(self.name),
    message="rerun_create_mutation_side_effects cannot run inside an active business transaction (" +
      self.name +
      ")",
  )
}

///|
/// Dispatches an `InteractionVisibility::Internal` (or any) interaction inside this business
/// transaction authorized with an explicit `InternalDispatchCredential`.
pub async fn BusinessTransactionScope::dispatch_internal(
  self : BusinessTransactionScope,
  interaction_name : String,
  ctx : InteractionContext,
  credential~ : InternalDispatchCredential = InternalDispatchCredential::system(
    "internal",
  ),
  max_retries~ : Int32? = None,
  query~ : GetQueryOptions? = None,
) -> DispatchResult raise RuntimeError {
  self.dispatch(
    interaction_name,
    ctx,
    max_retries~,
    query~,
    internal_credential=Some(credential),
  )
}

///|
/// Dispatches an interaction inside this business transaction using a dedicated `SAVEPOINT`
/// per attempt. Reuses the outer transaction handle (`ReadExecutor::Tx`) for `ReadOnlyQuery`
/// `ActionKind::Get` interactions so read-your-own-writes is preserved without writing
/// `_InteractionEvent_`, and defers Stage P (`post_commit` + `RecordMutationSideEffect`)
/// and post-commit external blob reclamation until the outer business transaction commits.
pub async fn BusinessTransactionScope::dispatch(
  self : BusinessTransactionScope,
  interaction_name : String,
  ctx : InteractionContext,
  max_retries~ : Int32? = None,
  query~ : GetQueryOptions? = None,
  internal_credential~ : InternalDispatchCredential? = None,
) -> DispatchResult raise RuntimeError {
  self.assert_usable()
  let effective_max_retries = match max_retries {
    Some(r) => r
    None => self.max_retries
  }
  if effective_max_retries < 0 {
    raise RuntimeError::Unsupported(
      "dispatch max_retries must be non-negative (got " +
      effective_max_retries.to_string() +
      ")",
    )
  }
  let secret_keys = collect_interaction_secret_keys(
    self.controller.schema,
    interaction_name,
  )
  let secret_values = collect_secret_values_from_context(ctx, secret_keys)
  let mut attempts_done = 0
  try {
    let interaction = match
      self.controller.schema.find_interaction(interaction_name) {
      Some(i) => i
      None => raise RuntimeError::UnknownInteraction(interaction_name)
    }
    enforce_internal_visibility_gate(interaction, internal_credential)
    validate_payload(interaction, ctx)
    let plan_opt = self.controller.schema
      .plan()
      .find_interaction_plan(interaction_name)
    let now_ms = self.controller.clock.now_ms()

    match plan_opt {
      Some(plan) if plan.execution_mode == @core.ExecutionMode::ReadOnlyQuery => {
        attempts_done = 1
        self.savepoint_seq = self.savepoint_seq + 1
        let sp_name = "axiom_bt_sp_" + self.savepoint_seq.to_string()
        self.tx.savepoint(sp_name) catch {
          err => raise RuntimeError::Driver(err)
        }
        try {
          let ro_res = self.controller.execute_readonly_get_dispatch(
            ReadExecutor::Tx(self.tx),
            interaction,
            ctx,
            query,
            now_ms,
            self.isolation,
          )
          self.tx.release_savepoint(sp_name) catch {
            err => raise RuntimeError::Driver(err)
          }
          if plan.emit_telemetry && self.controller.telemetry_sink is Some(_) {
            let payload_json = self.controller.serialize_interaction_payload_json(
              interaction,
              plan_opt,
              ctx.payload,
            ) catch {
              _ =>
                serialize_payload_json(
                  ctx.payload,
                  redacted_items=plan.redacted_payload_items,
                )
            }
            self.deferred_telemetry.push({
              interaction_name,
              is_event_source: false,
              event_id: ro_res.event_id,
              user_id: ctx.user_id,
              payload_json,
              read_only: true,
              result_count: ro_res.data.length(),
              mutation_count: 0,
              occurred_at_ms: now_ms,
            })
          }
          return ro_res
        } catch {
          err => {
            let mut sp_rb_ok = true
            self.tx.rollback_to_savepoint(sp_name) catch {
              _ => sp_rb_ok = false
            }
            if sp_rb_ok {
              self.tx.release_savepoint(sp_name) catch {
                _ => ()
              }
            }
            self.controller.notify_rollback(self.tx.tx_id())
            raise lift_runtime_error(interaction_name, err)
          }
        }
      }
      _ => ()
    }

    let participation = resolve_idempotency_participation(
      self.controller.schema,
      interaction,
      ctx,
    )
    let sched = self.controller.ensure_scheduler()
    let use_for_update = self.controller.driver.capabilities().supports_for_update
    let max_attempts = effective_max_retries + 1

    let mut final_ev_id = ""
    let mut final_events : Array[@storage.RecordMutationEvent] = []
    let mut final_data : Array[@storage.Record] = []
    let mut final_outcome : DispatchOutcome? = None
    let mut final_after_ctx : Map[String, Json] = Map([])
    let mut final_payload_json : String? = None
    let mut final_blobs_to_delete : Array[@storage.ExternalBlobDescriptor] = []

    for ;; {
      attempts_done = attempts_done + 1
      self.savepoint_seq = self.savepoint_seq + 1
      let sp_name = "axiom_bt_sp_" + self.savepoint_seq.to_string()
      self.tx.savepoint(sp_name) catch {
        err => raise RuntimeError::Driver(err)
      }
      try {
        let attempt_out = self.controller.execute_dispatch_attempt_in_tx(
          self.tx,
          interaction,
          plan_opt,
          ctx,
          query,
          participation,
          sched,
          now_ms,
          self.isolation,
          use_for_update,
          secret_keys,
          secret_values,
          defer_transactional_audit=true,
          force_audit_full_snapshot=!self.controller.transactional_audit_callbacks.is_empty(),
        )
        self.tx.release_savepoint(sp_name) catch {
          err => raise RuntimeError::Driver(err)
        }
        final_ev_id = attempt_out.event_id
        final_events = attempt_out.events
        final_data = attempt_out.data
        final_outcome = attempt_out.outcome
        final_after_ctx = attempt_out.after_dispatch_context
        final_payload_json = attempt_out.persisted_payload_json
        final_blobs_to_delete = attempt_out.blobs_to_delete
        break
      } catch {
        err => {
          let mut sp_rollback_ok = true
          self.tx.rollback_to_savepoint(sp_name) catch {
            _ => sp_rollback_ok = false
          }
          if sp_rollback_ok {
            self.tx.release_savepoint(sp_name) catch {
              _ => ()
            }
          }
          self.controller.notify_rollback(self.tx.tx_id())
          let lifted = lift_runtime_error(interaction_name, err)
          if sp_rollback_ok && is_bt_savepoint_retryable_error(lifted) {
            if attempts_done < max_attempts {
              let delay = retry_backoff_delay_ms(
                self.retry_backoff_ms,
                attempts_done - 1,
              )
              if delay > 0 {
                @async.sleep(delay)
              }
              continue
            }
            let generic : Error = lifted
            raise RuntimeError::TransactionRetryExhausted(
              operation=interaction_name,
              attempts=attempts_done,
              isolation=self.isolation,
              last_error=generic.to_string(),
            )
          }
          raise lifted
        }
      }
    }

    collect_secret_values_from_events(
      self.controller.schema.plan(),
      self.controller.storage.table_map,
      final_events,
      secret_values,
    )
    let redacted_events = self.controller.redact_mutation_events(final_events)
    let redacted_ctx = redact_interaction_context_secrets(ctx, secret_keys)
    let redacted_after_ctx = redact_json_map_secrets(
      final_after_ctx, secret_keys, secret_values,
    )

    if final_outcome != Some(DispatchOutcome::Replayed) {
      for desc in final_blobs_to_delete {
        self.pending_blobs_to_delete.push(desc)
      }
      for ev in final_events {
        self.audit_events.push(ev)
      }
      if is_transactional_audit_persistence(interaction.persistence) {
        self.audit_entries.push({
          interaction_name,
          event_entity_name: interaction.event_entity_name,
          event_id: final_ev_id,
          user_id: ctx.user_id,
          interaction_ctx: redacted_ctx,
          secret_keys,
          secret_values: secret_values.copy(),
        })
      }
      let emit_telemetry = match plan_opt {
        Some(p) => p.emit_telemetry
        None => false
      }
      if emit_telemetry && self.controller.telemetry_sink is Some(_) {
        let payload_json = match final_payload_json {
          Some(s) => s
          None =>
            self.controller.serialize_interaction_payload_json(
              interaction,
              plan_opt,
              ctx.payload,
            ) catch {
              _ => {
                let redacted = match plan_opt {
                  Some(p) => p.redacted_payload_items
                  None => []
                }
                serialize_payload_json(ctx.payload, redacted_items=redacted)
              }
            }
        }
        self.deferred_telemetry.push({
          interaction_name,
          is_event_source: false,
          event_id: final_ev_id,
          user_id: ctx.user_id,
          payload_json,
          read_only: false,
          result_count: final_data.length(),
          mutation_count: redacted_events.length(),
          occurred_at_ms: now_ms,
        })
      }
      self.deferred.push({
        interaction_name,
        ctx: redacted_ctx,
        event_id: final_ev_id,
        mutations: redacted_events,
        data: final_data,
        after_dispatch_context: redacted_after_ctx,
        outcome: final_outcome,
        attempts: attempts_done,
        isolation: self.isolation,
        secret_keys,
        secret_values: secret_values.copy(),
      })
    }
    {
      event_id: final_ev_id,
      interaction_name,
      mutations: redacted_events,
      data: final_data,
      read_only: false,
      entity_retention: None,
      outcome: final_outcome,
      attempts: attempts_done,
      isolation: self.isolation,
      post_commit_phase: PostCommitPhase::not_run(),
      side_effect_results: [],
      after_dispatch_context: redacted_after_ctx,
      error: None,
    }
  } catch {
    err => {
      let lifted = sanitize_runtime_error_with_keys(
        lift_runtime_error(interaction_name, err),
        secret_keys,
        secret_values,
      )
      match self.on_dispatch_error {
        BusinessTransactionOnDispatchError::Abort => {
          self.aborted = true
          raise lifted
        }
        BusinessTransactionOnDispatchError::Continue =>
          {
            event_id: "",
            interaction_name,
            mutations: [],
            data: [],
            read_only: false,
            entity_retention: None,
            outcome: None,
            attempts: if attempts_done == 0 {
              1
            } else {
              attempts_done
            },
            isolation: self.isolation,
            post_commit_phase: PostCommitPhase::not_run(),
            side_effect_results: [],
            after_dispatch_context: Map([]),
            error: Some(lifted),
          }
      }
    }
  }
}

///|
/// Runs `f` inside a nested SQL `SAVEPOINT` within this business transaction.
/// If `f` succeeds, releases the savepoint and preserves all database writes, accumulated
/// direct-write events, baseline snapshots, and deferred dispatches.
/// If `f` raises, rolls back to the savepoint, truncates all direct-write events and deferred
/// dispatches recorded inside the savepoint, restores `tx_baseline_snapshots` to its
/// pre-savepoint state, notifies `RuntimeHook::on_rollback`, and re-raises the error.
pub async fn[T] BusinessTransactionScope::with_savepoint(
  self : BusinessTransactionScope,
  f : async (BusinessTransactionScope) -> T,
) -> T raise RuntimeError {
  self.assert_usable()
  self.savepoint_seq = self.savepoint_seq + 1
  let sp_name = "axiom_bt_user_sp_" + self.savepoint_seq.to_string()
  let saved_direct_events_len = self.direct_events.length()
  let saved_direct_secret_len = self.direct_secret_values.length()
  let saved_deferred_len = self.deferred.length()
  let saved_telemetry_len = self.deferred_telemetry.length()
  let saved_blobs_len = self.pending_blobs_to_delete.length()
  let saved_audit_entries_len = self.audit_entries.length()
  let saved_audit_events_len = self.audit_events.length()
  let saved_baselines = clone_tx_baseline_snapshots(self.tx_baseline_snapshots)
  self.tx.savepoint(sp_name) catch {
    err => raise RuntimeError::Driver(err)
  }
  try {
    let value = f(self)
    self.tx.release_savepoint(sp_name) catch {
      err => raise RuntimeError::Driver(err)
    }
    value
  } catch {
    err => {
      let mut sp_rb_ok = true
      self.tx.rollback_to_savepoint(sp_name) catch {
        _ => sp_rb_ok = false
      }
      if sp_rb_ok {
        self.tx.release_savepoint(sp_name) catch {
          _ => ()
        }
      }
      let err_secrets : Array[String] = self.direct_secret_values.copy()
      let sp_events : Array[@storage.RecordMutationEvent] = []
      for i = saved_direct_events_len
          i < self.direct_events.length()
          i = i + 1 {
        sp_events.push(self.direct_events[i])
      }
      collect_secret_values_from_events(
        self.controller.schema.plan(),
        self.controller.storage.table_map,
        sp_events,
        err_secrets,
      )
      truncate_array(self.direct_events, saved_direct_events_len)
      truncate_array(self.direct_secret_values, saved_direct_secret_len)
      truncate_array(self.deferred, saved_deferred_len)
      truncate_array(self.deferred_telemetry, saved_telemetry_len)
      truncate_array(self.pending_blobs_to_delete, saved_blobs_len)
      truncate_array(self.audit_entries, saved_audit_entries_len)
      truncate_array(self.audit_events, saved_audit_events_len)
      restore_tx_baseline_snapshots(self.tx_baseline_snapshots, saved_baselines)
      self.controller.notify_rollback(self.tx.tx_id())
      raise sanitize_runtime_error_with_keys(
        lift_runtime_error(self.name, err),
        collect_all_schema_secret_keys(self.controller.schema),
        err_secrets,
      )
    }
  }
}

///|
pub async fn BusinessTransactionScope::create_fact(
  self : BusinessTransactionScope,
  entity_name : String,
  data : Map[String, @driver.SqlValue],
) -> @storage.Record raise RuntimeError {
  self.assert_usable()
  self.controller.derived_guard.check_write(entity_name, data)
  let sched = self.controller.ensure_scheduler()
  let now_ms = self.controller.clock.now_ms()
  let dyn_full = self.controller.compute_dynamic_full_old_record_entities(
    force_full_old_record=!self.controller.transactional_audit_callbacks.is_empty(),
  )
  let field_secrets = collect_secret_values_from_fields(
    self.controller.schema.plan(),
    self.controller.storage.table_map,
    entity_name,
    data,
  )
  let events : Array[@storage.RecordMutationEvent] = []
  let rec = try {
    let r = insert_entity_row_in_tx(
      self.controller.storage,
      self.tx,
      entity_name,
      data,
      events,
      self.tx_started_at_ms,
    )
    sched.propagate_with_insert_clock(
      self.controller.storage,
      self.tx,
      now_ms,
      events,
      self.controller.hooks,
      self.controller.async_hooks,
      full_old_record_entities=Some(dyn_full),
      insert_clock_ms=Some(self.tx_started_at_ms),
    )
    r
  } catch {
    err => {
      collect_secret_values_from_events(
        self.controller.schema.plan(),
        self.controller.storage.table_map,
        events,
        field_secrets,
      )
      raise sanitize_runtime_error(
        lift_runtime_error("create_fact", err),
        field_secrets,
      )
    }
  }
  for sv in field_secrets {
    self.direct_secret_values.push(sv)
  }
  for ev in events {
    self.direct_events.push(ev)
    self.audit_events.push(ev)
  }
  rec
}

///|
/// Inserts a batch of fact records inside the active business transaction,
/// performing a single unified reactive propagation pass and accumulating all
/// mutation events for outer pre-commit hooks (`Outbox`, `ExternalProcess`,
/// `ScheduledTrigger`) and `SAVEPOINT` rollback truncation.
pub async fn BusinessTransactionScope::create_facts_batch(
  self : BusinessTransactionScope,
  entity_name : String,
  rows : Array[Map[String, @driver.SqlValue]],
) -> Array[@storage.Record] raise RuntimeError {
  self.assert_usable()
  let field_secrets : Array[String] = []
  for data in rows {
    self.controller.derived_guard.check_write(entity_name, data)
    for
      sv in collect_secret_values_from_fields(
        self.controller.schema.plan(),
        self.controller.storage.table_map,
        entity_name,
        data,
      ) {
      field_secrets.push(sv)
    }
  }
  let sched = self.controller.ensure_scheduler()
  let now_ms = self.controller.clock.now_ms()
  let dyn_full = self.controller.compute_dynamic_full_old_record_entities(
    force_full_old_record=!self.controller.transactional_audit_callbacks.is_empty(),
  )
  let events : Array[@storage.RecordMutationEvent] = []
  let recs = try {
    let created = insert_entity_rows_in_tx(
      self.controller.storage,
      self.tx,
      entity_name,
      rows,
      events,
      self.tx_started_at_ms,
    )
    if events.length() > 0 {
      sched.propagate_with_insert_clock(
        self.controller.storage,
        self.tx,
        now_ms,
        events,
        self.controller.hooks,
        self.controller.async_hooks,
        full_old_record_entities=Some(dyn_full),
        insert_clock_ms=Some(self.tx_started_at_ms),
      )
    }
    created
  } catch {
    err => {
      collect_secret_values_from_events(
        self.controller.schema.plan(),
        self.controller.storage.table_map,
        events,
        field_secrets,
      )
      raise sanitize_runtime_error(
        lift_runtime_error("create_facts_batch", err),
        field_secrets,
      )
    }
  }
  for sv in field_secrets {
    self.direct_secret_values.push(sv)
  }
  for ev in events {
    self.direct_events.push(ev)
    self.audit_events.push(ev)
  }
  recs
}

///|
pub async fn BusinessTransactionScope::update_fact(
  self : BusinessTransactionScope,
  entity_name : String,
  match_exp : @storage.MatchExp,
  patch : Map[String, @driver.SqlValue],
) -> Array[@storage.Record] raise RuntimeError {
  self.assert_usable()
  self.controller.derived_guard.check_write(entity_name, patch)
  let sched = self.controller.ensure_scheduler()
  let now_ms = self.controller.clock.now_ms()
  let dyn_full = self.controller.compute_dynamic_full_old_record_entities(
    force_full_old_record=!self.controller.transactional_audit_callbacks.is_empty(),
  )
  let policy = if has_tx_baseline_for_entity(
      self.controller.storage,
      self.tx_baseline_snapshots,
      entity_name,
    ) {
    @storage.UpdateOldRecordPolicy::FullSnapshot
  } else {
    resolve_runtime_update_policy(
      self.controller.storage,
      self.controller.hooks,
      Some(dyn_full),
      entity_name,
    )
  }
  let field_secrets = collect_secret_values_from_fields(
    self.controller.schema.plan(),
    self.controller.storage.table_map,
    entity_name,
    patch,
  )
  let events : Array[@storage.RecordMutationEvent] = []
  let updated = try {
    let recs = self.controller.storage.update_in_tx(
      self.tx,
      entity_name,
      match_exp,
      patch,
      events,
      old_record_policy=policy,
    ) catch {
      err => raise RuntimeError::Storage(err)
    }
    merge_tx_baseline_snapshots_into_events(
      self.controller.storage,
      self.tx_baseline_snapshots,
      events,
      0,
    )
    sched.propagate_with_insert_clock(
      self.controller.storage,
      self.tx,
      now_ms,
      events,
      self.controller.hooks,
      self.controller.async_hooks,
      full_old_record_entities=Some(dyn_full),
      insert_clock_ms=Some(self.tx_started_at_ms),
    )
    recs
  } catch {
    err => {
      collect_secret_values_from_events(
        self.controller.schema.plan(),
        self.controller.storage.table_map,
        events,
        field_secrets,
      )
      raise sanitize_runtime_error(
        lift_runtime_error("update_fact", err),
        field_secrets,
      )
    }
  }
  for sv in field_secrets {
    self.direct_secret_values.push(sv)
  }
  for ev in events {
    self.direct_events.push(ev)
    self.audit_events.push(ev)
  }
  updated
}

///|
pub async fn BusinessTransactionScope::delete_fact(
  self : BusinessTransactionScope,
  entity_name : String,
  match_exp : @storage.MatchExp,
) -> Array[@storage.Record] raise RuntimeError {
  self.assert_usable()
  self.controller.derived_guard.check_delete(entity_name)
  let sched = self.controller.ensure_scheduler()
  let now_ms = self.controller.clock.now_ms()
  let dyn_full = self.controller.compute_dynamic_full_old_record_entities(
    force_full_old_record=!self.controller.transactional_audit_callbacks.is_empty(),
  )
  let events : Array[@storage.RecordMutationEvent] = []
  let deleted = try {
    let recs = self.controller.storage.delete_in_tx(
      self.tx,
      entity_name,
      match_exp,
      events,
    ) catch {
      err => raise RuntimeError::Storage(err)
    }
    clear_tx_baselines_for_deleted_events(
      self.controller.storage,
      self.tx_baseline_snapshots,
      events,
      0,
    )
    sched.propagate_with_insert_clock(
      self.controller.storage,
      self.tx,
      now_ms,
      events,
      self.controller.hooks,
      self.controller.async_hooks,
      full_old_record_entities=Some(dyn_full),
      insert_clock_ms=Some(self.tx_started_at_ms),
    )
    recs
  } catch {
    err => {
      let err_secrets : Array[String] = []
      collect_secret_values_from_events(
        self.controller.schema.plan(),
        self.controller.storage.table_map,
        events,
        err_secrets,
      )
      raise sanitize_runtime_error(
        lift_runtime_error("delete_fact", err),
        err_secrets,
      )
    }
  }
  for ev in events {
    self.direct_events.push(ev)
    self.audit_events.push(ev)
  }
  deleted
}

///|
pub async fn BusinessTransactionScope::create_relation(
  self : BusinessTransactionScope,
  relation_name : String,
  source_id : String,
  target_id : String,
  properties~ : Map[String, @driver.SqlValue] = Map([]),
) -> @storage.Record raise RuntimeError {
  self.assert_usable()
  self.controller.derived_guard.check_relation_write(relation_name, properties)
  let sched = self.controller.ensure_scheduler()
  let now_ms = self.controller.clock.now_ms()
  let dyn_full = self.controller.compute_dynamic_full_old_record_entities(
    force_full_old_record=!self.controller.transactional_audit_callbacks.is_empty(),
  )
  let field_secrets = collect_secret_values_from_fields(
    self.controller.schema.plan(),
    self.controller.storage.table_map,
    relation_name,
    properties,
  )
  let events : Array[@storage.RecordMutationEvent] = []
  let rec = try {
    let r = insert_relation_link_in_tx(
      self.controller.storage,
      self.tx,
      relation_name,
      source_id,
      target_id,
      properties,
      events,
      self.tx_started_at_ms,
    )
    sched.propagate_with_insert_clock(
      self.controller.storage,
      self.tx,
      now_ms,
      events,
      self.controller.hooks,
      self.controller.async_hooks,
      full_old_record_entities=Some(dyn_full),
      insert_clock_ms=Some(self.tx_started_at_ms),
    )
    r
  } catch {
    err => {
      collect_secret_values_from_events(
        self.controller.schema.plan(),
        self.controller.storage.table_map,
        events,
        field_secrets,
      )
      raise sanitize_runtime_error(
        lift_runtime_error("create_relation", err),
        field_secrets,
      )
    }
  }
  for sv in field_secrets {
    self.direct_secret_values.push(sv)
  }
  for ev in events {
    self.direct_events.push(ev)
    self.audit_events.push(ev)
  }
  rec
}

///|
pub async fn BusinessTransactionScope::update_relation(
  self : BusinessTransactionScope,
  relation_name : String,
  link_id : String,
  properties : Map[String, @driver.SqlValue],
) -> @storage.Record raise RuntimeError {
  self.assert_usable()
  self.controller.derived_guard.check_relation_write(relation_name, properties)
  let sched = self.controller.ensure_scheduler()
  let now_ms = self.controller.clock.now_ms()
  let dyn_full = self.controller.compute_dynamic_full_old_record_entities(
    force_full_old_record=!self.controller.transactional_audit_callbacks.is_empty(),
  )
  let field_secrets = collect_secret_values_from_fields(
    self.controller.schema.plan(),
    self.controller.storage.table_map,
    relation_name,
    properties,
  )
  let events : Array[@storage.RecordMutationEvent] = []
  let rec = try {
    let r = self.controller.storage.update_relation_by_id_in_tx(
      self.tx,
      relation_name,
      link_id,
      properties,
      events,
    ) catch {
      err => raise RuntimeError::Storage(err)
    }
    sched.propagate_with_insert_clock(
      self.controller.storage,
      self.tx,
      now_ms,
      events,
      self.controller.hooks,
      self.controller.async_hooks,
      full_old_record_entities=Some(dyn_full),
      insert_clock_ms=Some(self.tx_started_at_ms),
    )
    r
  } catch {
    err => {
      collect_secret_values_from_events(
        self.controller.schema.plan(),
        self.controller.storage.table_map,
        events,
        field_secrets,
      )
      raise sanitize_runtime_error(
        lift_runtime_error("update_relation", err),
        field_secrets,
      )
    }
  }
  for sv in field_secrets {
    self.direct_secret_values.push(sv)
  }
  for ev in events {
    self.direct_events.push(ev)
    self.audit_events.push(ev)
  }
  rec
}

///|
pub async fn BusinessTransactionScope::delete_relation(
  self : BusinessTransactionScope,
  relation_name : String,
  source_id : String,
  target_id : String,
) -> Array[@storage.Record] raise RuntimeError {
  self.assert_usable()
  self.controller.derived_guard.check_relation_delete(relation_name)
  let sched = self.controller.ensure_scheduler()
  let now_ms = self.controller.clock.now_ms()
  let dyn_full = self.controller.compute_dynamic_full_old_record_entities(
    force_full_old_record=!self.controller.transactional_audit_callbacks.is_empty(),
  )
  let events : Array[@storage.RecordMutationEvent] = []
  let deleted = try {
    let recs = self.controller.storage.delete_relation_in_tx(
      self.tx,
      relation_name,
      source_id,
      target_id,
      events,
    ) catch {
      err => raise RuntimeError::Storage(err)
    }
    sched.propagate_with_insert_clock(
      self.controller.storage,
      self.tx,
      now_ms,
      events,
      self.controller.hooks,
      self.controller.async_hooks,
      full_old_record_entities=Some(dyn_full),
      insert_clock_ms=Some(self.tx_started_at_ms),
    )
    recs
  } catch {
    err => {
      let err_secrets : Array[String] = []
      collect_secret_values_from_events(
        self.controller.schema.plan(),
        self.controller.storage.table_map,
        events,
        err_secrets,
      )
      raise sanitize_runtime_error(
        lift_runtime_error("delete_relation", err),
        err_secrets,
      )
    }
  }
  for ev in events {
    self.direct_events.push(ev)
    self.audit_events.push(ev)
  }
  deleted
}

///|
pub async fn BusinessTransactionScope::find_records(
  self : BusinessTransactionScope,
  entity_name : String,
  match_exp~ : @storage.MatchExp = @storage.MatchExp::All,
  query~ : @storage.AttributeQuery = @storage.AttributeQuery::All,
  for_update~ : Bool = false,
  lock_mode~ : @storage.RowLockMode? = None,
) -> Array[@storage.Record] raise RuntimeError {
  self.assert_usable()
  let rows = self.controller.storage.find_in_tx(
    self.tx,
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
      self.controller.schema.plan(),
      self.controller.storage.table_map,
      entity_name,
      rec,
      self.direct_secret_values,
    )
  }
  rows
}

///|
pub async fn BusinessTransactionScope::find_one(
  self : BusinessTransactionScope,
  entity_name : String,
  match_exp : @storage.MatchExp,
  query~ : @storage.AttributeQuery = @storage.AttributeQuery::All,
  for_update~ : Bool = false,
  lock_mode~ : @storage.RowLockMode? = None,
) -> @storage.Record? raise RuntimeError {
  self.assert_usable()
  let rec_opt = self.controller.storage.find_one_in_tx(
    self.tx,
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
        self.controller.schema.plan(),
        self.controller.storage.table_map,
        entity_name,
        rec,
        self.direct_secret_values,
      )
    None => ()
  }
  rec_opt
}

///|
pub async fn BusinessTransactionScope::lock_records(
  self : BusinessTransactionScope,
  targets : Array[LockRecordTarget],
  lock_mode~ : @storage.RowLockMode = @storage.RowLockMode::ForUpdate,
) -> Array[@storage.Record] raise RuntimeError {
  self.assert_usable()
  lock_records_in_tx(
    self.controller.storage,
    self.tx,
    targets,
    lock_mode,
    secret_values_out=Some(self.direct_secret_values),
  )
}

///|
pub async fn BusinessTransactionScope::find_relations(
  self : BusinessTransactionScope,
  relation_name : String,
  source_id~ : String? = None,
  target_id~ : String? = None,
) -> Array[@storage.Record] raise RuntimeError {
  self.assert_usable()
  let rows = self.controller.storage.find_relations_in_tx(
    self.tx,
    relation_name,
    source_id~,
    target_id~,
  ) catch {
    err => raise RuntimeError::Storage(err)
  }
  for rec in rows {
    append_record_secret_values(
      self.controller.schema.plan(),
      self.controller.storage.table_map,
      relation_name,
      rec,
      self.direct_secret_values,
    )
  }
  rows
}

///|
pub async fn BusinessTransactionScope::get_global_value(
  self : BusinessTransactionScope,
  key : String,
) -> @driver.SqlValue? raise RuntimeError {
  self.assert_usable()
  self.controller.storage.get_global_value_in_tx(self.tx, key) catch {
    err => raise RuntimeError::Storage(err)
  }
}

///|
pub async fn BusinessTransactionScope::count(
  self : BusinessTransactionScope,
  entity_name : String,
  match_exp~ : @storage.MatchExp = @storage.MatchExp::All,
) -> Int64 raise RuntimeError {
  self.assert_usable()
  self.controller.storage.count_in_tx(self.tx, entity_name, match_exp~) catch {
    err => raise RuntimeError::Storage(err)
  }
}

///|
pub async fn BusinessTransactionScope::aggregate(
  self : BusinessTransactionScope,
  entity_name : String,
  request : @storage.AggregateRequest,
) -> Array[@storage.AggregateRow] raise RuntimeError {
  self.assert_usable()
  self.controller.storage.aggregate_in_tx(self.tx, entity_name, request) catch {
    err => raise RuntimeError::Storage(err)
  }
}

///|
pub async fn BusinessTransactionScope::find_page(
  self : BusinessTransactionScope,
  entity_name : String,
  match_exp~ : @storage.MatchExp = @storage.MatchExp::All,
  query~ : @storage.AttributeQuery = @storage.AttributeQuery::All,
  order_by~ : Array[@storage.OrderBy] = [],
  page~ : @storage.PageRequest,
  include_total~ : Bool = false,
  include_distance_as~ : String? = None,
  iterative_scan~ : @storage.HnswIterativeScan? = None,
) -> @storage.PageResult raise RuntimeError {
  self.assert_usable()
  let page_res = self.controller.storage.find_page_in_tx(
    self.tx,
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
  for rec in page_res.items {
    append_record_secret_values(
      self.controller.schema.plan(),
      self.controller.storage.table_map,
      entity_name,
      rec,
      self.direct_secret_values,
    )
  }
  page_res
}

///|
/// Batch-hydrates cross-entity equi-join lookups onto cloned `records` inside the active
/// business transaction using constant $K$ parameterized SQL queries and automatic Pass 4
/// `@secret`/`@secretPii` redaction.
pub async fn BusinessTransactionScope::hydrate_lookups(
  self : BusinessTransactionScope,
  records : Array[@storage.Record],
  lookups : Array[@storage.EquiJoinLookupSpec],
) -> Array[@storage.Record] raise RuntimeError {
  self.assert_usable()
  ReadExecutor::Tx(self.tx).hydrate_lookups(
    self.controller.storage,
    records,
    lookups,
  )
}

///|
pub async fn BusinessTransactionScope::atomic_increment(
  self : BusinessTransactionScope,
  target : @storage.AtomicTarget,
  delta : @driver.SqlValue,
) -> @driver.SqlValue raise RuntimeError {
  self.assert_usable()
  let use_for_update = self.controller.driver.capabilities().supports_for_update
  let pre_read = pre_read_tx_baseline_if_needed(
    self.controller.storage,
    self.tx,
    self.tx_baseline_snapshots,
    target,
    use_for_update,
  )
  let next_val = self.controller.storage.atomic_increment_in_tx(
    self.tx,
    target,
    delta,
  ) catch {
    err => raise RuntimeError::Storage(err)
  }
  record_tx_baseline_after_atomic(
    self.controller.storage,
    self.tx_baseline_snapshots,
    target,
    pre_read,
  )
  next_val
}

///|
pub async fn BusinessTransactionScope::atomic_compare_and_set(
  self : BusinessTransactionScope,
  target : @storage.AtomicTarget,
  expected : @driver.SqlValue,
  next : @driver.SqlValue,
  default_value~ : @driver.SqlValue? = None,
) -> Bool raise RuntimeError {
  self.assert_usable()
  let use_for_update = self.controller.driver.capabilities().supports_for_update
  let pre_read = pre_read_tx_baseline_if_needed(
    self.controller.storage,
    self.tx,
    self.tx_baseline_snapshots,
    target,
    use_for_update,
  )
  let ok = self.controller.storage.atomic_compare_and_set_in_tx(
    self.tx,
    target,
    expected,
    next,
    default_value~,
    supports_for_update=Some(use_for_update),
  ) catch {
    err => raise RuntimeError::Storage(err)
  }
  if ok {
    record_tx_baseline_after_atomic(
      self.controller.storage,
      self.tx_baseline_snapshots,
      target,
      pre_read,
    )
  }
  ok
}

///|
/// Explicit capability handle for a non-business-transaction storage transaction opened via
/// `Controller::run_in_storage_transaction`.
/// Rejects `dispatch` (`DispatchInNonBtTransaction`) and `run_in_business_transaction`
/// (`NestedStorageTransaction`) to enforce transaction path uniqueness.
pub struct StorageTransactionScope {
  priv controller : Controller
  priv tx : &@driver.TransactionConn
  isolation : @driver.IsolationLevel
  /// `Controller` clock read when the transaction started; the clock value
  /// (`DefaultValueSpec::NowMs`) of the rows the scope's write calls insert and
  /// of the rows computations insert while propagating those writes.
  priv tx_started_at_ms : Int64
  priv mut active : Bool
}

///|
pub fn StorageTransactionScope::is_active(
  self : StorageTransactionScope,
) -> Bool {
  self.active
}

///|
fn StorageTransactionScope::assert_active(
  self : StorageTransactionScope,
) -> Unit raise RuntimeError {
  if !self.active {
    raise RuntimeError::BusinessTransactionBoundary(
      code=BusinessTransactionBoundaryCode::Aborted,
      business_transaction_name=None,
      message="storage transaction scope is no longer active",
    )
  }
}

///|
/// Explicitly rejects `dispatch` inside a non-BT storage transaction (`DispatchInNonBtTransaction`).
pub fn StorageTransactionScope::dispatch(
  self : StorageTransactionScope,
  interaction_name : String,
  _ctx : InteractionContext,
  options~ : DispatchOptions = DispatchOptions::default(),
) -> DispatchResult raise RuntimeError {
  let _ = self
  let _ = options
  raise RuntimeError::BusinessTransactionBoundary(
    code=BusinessTransactionBoundaryCode::DispatchInNonBtTransaction,
    business_transaction_name=None,
    message="dispatch ('" +
      interaction_name +
      "') cannot run inside a non-business storage transaction; use Controller::run_in_business_transaction instead",
  )
}

///|
/// Explicitly rejects starting `run_in_business_transaction` inside an existing storage transaction
/// (`NestedStorageTransaction`).
pub fn[T] StorageTransactionScope::run_in_business_transaction(
  self : StorageTransactionScope,
  options : BusinessTransactionOptions,
  _f : async (BusinessTransactionScope) -> T,
) -> BusinessTransactionResult[T] raise RuntimeError {
  let _ = self
  raise RuntimeError::BusinessTransactionBoundary(
    code=BusinessTransactionBoundaryCode::NestedStorageTransaction,
    business_transaction_name=Some(options.name),
    message="run_in_business_transaction ('" +
      options.name +
      "') must own the outermost storage transaction; it cannot start inside run_in_storage_transaction",
  )
}

///|
pub async fn StorageTransactionScope::create_fact(
  self : StorageTransactionScope,
  entity_name : String,
  data : Map[String, @driver.SqlValue],
) -> @storage.Record raise RuntimeError {
  self.assert_active()
  self.controller.derived_guard.check_write(entity_name, data)
  let sched = self.controller.ensure_scheduler()
  let now_ms = self.controller.clock.now_ms()
  let events : Array[@storage.RecordMutationEvent] = []
  let rec = insert_entity_row_in_tx(
    self.controller.storage,
    self.tx,
    entity_name,
    data,
    events,
    self.tx_started_at_ms,
  )
  sched.propagate_with_insert_clock(
    self.controller.storage,
    self.tx,
    now_ms,
    events,
    self.controller.hooks,
    self.controller.async_hooks,
    insert_clock_ms=Some(self.tx_started_at_ms),
  )
  rec
}

///|
pub async fn StorageTransactionScope::create_facts_batch(
  self : StorageTransactionScope,
  entity_name : String,
  rows : Array[Map[String, @driver.SqlValue]],
) -> Array[@storage.Record] raise RuntimeError {
  self.assert_active()
  for data in rows {
    self.controller.derived_guard.check_write(entity_name, data)
  }
  let sched = self.controller.ensure_scheduler()
  let now_ms = self.controller.clock.now_ms()
  let events : Array[@storage.RecordMutationEvent] = []
  let recs = insert_entity_rows_in_tx(
    self.controller.storage,
    self.tx,
    entity_name,
    rows,
    events,
    self.tx_started_at_ms,
  )
  if events.length() > 0 {
    sched.propagate_with_insert_clock(
      self.controller.storage,
      self.tx,
      now_ms,
      events,
      self.controller.hooks,
      self.controller.async_hooks,
      insert_clock_ms=Some(self.tx_started_at_ms),
    )
  }
  recs
}

///|
pub async fn StorageTransactionScope::find_records(
  self : StorageTransactionScope,
  entity_name : String,
  match_exp~ : @storage.MatchExp = @storage.MatchExp::All,
  query~ : @storage.AttributeQuery = @storage.AttributeQuery::All,
) -> Array[@storage.Record] raise RuntimeError {
  self.assert_active()
  self.controller.storage.find_in_tx(self.tx, entity_name, match_exp~, query~) catch {
    err => raise RuntimeError::Storage(err)
  }
}

///|
pub async fn StorageTransactionScope::find_one(
  self : StorageTransactionScope,
  entity_name : String,
  match_exp : @storage.MatchExp,
  query~ : @storage.AttributeQuery = @storage.AttributeQuery::All,
) -> @storage.Record? raise RuntimeError {
  self.assert_active()
  self.controller.storage.find_one_in_tx(
    self.tx,
    entity_name,
    match_exp,
    query~,
  ) catch {
    err => raise RuntimeError::Storage(err)
  }
}

///|
pub async fn StorageTransactionScope::count(
  self : StorageTransactionScope,
  entity_name : String,
  match_exp~ : @storage.MatchExp = @storage.MatchExp::All,
) -> Int64 raise RuntimeError {
  self.assert_active()
  self.controller.storage.count_in_tx(self.tx, entity_name, match_exp~) catch {
    err => raise RuntimeError::Storage(err)
  }
}

///|
pub async fn StorageTransactionScope::aggregate(
  self : StorageTransactionScope,
  entity_name : String,
  request : @storage.AggregateRequest,
) -> Array[@storage.AggregateRow] raise RuntimeError {
  self.assert_active()
  self.controller.storage.aggregate_in_tx(self.tx, entity_name, request) catch {
    err => raise RuntimeError::Storage(err)
  }
}

///|
pub async fn StorageTransactionScope::find_page(
  self : StorageTransactionScope,
  entity_name : String,
  match_exp~ : @storage.MatchExp = @storage.MatchExp::All,
  query~ : @storage.AttributeQuery = @storage.AttributeQuery::All,
  order_by~ : Array[@storage.OrderBy] = [],
  page~ : @storage.PageRequest,
  include_total~ : Bool = false,
  include_distance_as~ : String? = None,
  iterative_scan~ : @storage.HnswIterativeScan? = None,
) -> @storage.PageResult raise RuntimeError {
  self.assert_active()
  self.controller.storage.find_page_in_tx(
    self.tx,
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
}

///|
/// Batch-hydrates cross-entity equi-join lookups onto cloned `records` inside the active
/// storage transaction using constant $K$ parameterized SQL queries and automatic Pass 4
/// `@secret`/`@secretPii` redaction.
pub async fn StorageTransactionScope::hydrate_lookups(
  self : StorageTransactionScope,
  records : Array[@storage.Record],
  lookups : Array[@storage.EquiJoinLookupSpec],
) -> Array[@storage.Record] raise RuntimeError {
  self.assert_active()
  ReadExecutor::Tx(self.tx).hydrate_lookups(
    self.controller.storage,
    records,
    lookups,
  )
}

///|
/// Opens a pure non-BT storage transaction returning a `StorageTransactionScope` that
/// strictly forbids `dispatch` (`DispatchInNonBtTransaction`) and nested
/// `run_in_business_transaction` (`NestedStorageTransaction`).
pub async fn[T] Controller::run_in_storage_transaction(
  self : Controller,
  f : async (StorageTransactionScope) -> T,
  isolation~ : @driver.IsolationLevel = @driver.IsolationLevel::ReadCommitted,
) -> T raise RuntimeError {
  let caps = self.driver.capabilities()
  caps.check_isolation(isolation) catch {
    err => raise RuntimeError::Driver(err)
  }
  let mut scope_opt : StorageTransactionScope? = None
  let value : T = self.with_hooked_transaction(isolation~, async fn(tx) {
    let scope : StorageTransactionScope = {
      controller: self,
      tx,
      isolation,
      tx_started_at_ms: self.clock.now_ms(),
      active: true,
    }
    scope_opt = Some(scope)
    f(scope)
  }) catch {
    err => {
      match scope_opt {
        Some(s) => s.active = false
        None => ()
      }
      raise lift_runtime_error("run_in_storage_transaction", err)
    }
  }
  match scope_opt {
    Some(s) => s.active = false
    None => ()
  }
  value
}

///|
/// Multi-step atomic business transaction boundary owning the outermost `BEGIN`/`COMMIT`.
/// Each `bt.dispatch(...)` inside `f` runs within its own `SAVEPOINT`.
/// Stage P (`post_commit` + `RecordMutationSideEffect` + `RuntimeHook::after_commit`) is
/// deferred until the outermost transaction commits, and discarded completely on rollback.
pub async fn[T] Controller::run_in_business_transaction(
  self : Controller,
  options : BusinessTransactionOptions,
  f : async (BusinessTransactionScope) -> T,
) -> BusinessTransactionResult[T] raise RuntimeError {
  let caps = self.driver.capabilities()
  if !caps.supports_transactions {
    raise RuntimeError::BusinessTransactionBoundary(
      code=BusinessTransactionBoundaryCode::TransactionsUnsupported,
      business_transaction_name=Some(options.name),
      message="run_in_business_transaction requires a driver with transaction support",
    )
  }
  if !caps.supports_savepoints {
    raise RuntimeError::BusinessTransactionBoundary(
      code=BusinessTransactionBoundaryCode::SavepointUnsupported,
      business_transaction_name=Some(options.name),
      message="run_in_business_transaction requires SAVEPOINT support on the active driver",
    )
  }
  caps.check_isolation(options.isolation) catch {
    err => raise RuntimeError::Driver(err)
  }
  if options.max_retries < 0 {
    raise RuntimeError::Unsupported(
      "business transaction max_retries must be non-negative (got " +
      options.max_retries.to_string() +
      ")",
    )
  }
  let mut scope_opt : BusinessTransactionScope? = None
  let value : T = self.with_hooked_transaction(isolation=options.isolation, async fn(
    tx,
  ) {
    let bt : BusinessTransactionScope = {
      controller: self,
      tx,
      name: options.name,
      isolation: options.isolation,
      on_dispatch_error: options.on_dispatch_error,
      max_retries: options.max_retries,
      retry_backoff_ms: options.retry_backoff_ms,
      deferred: [],
      deferred_telemetry: [],
      pending_blobs_to_delete: [],
      audit_entries: [],
      audit_events: [],
      direct_events: [],
      direct_secret_values: [],
      tx_baseline_snapshots: Map([]),
      tx_started_at_ms: self.clock.now_ms(),
      active: true,
      aborted: false,
      savepoint_seq: 0,
    }
    scope_opt = Some(bt)
    let res = f(bt)
    if bt.aborted {
      raise RuntimeError::BusinessTransactionBoundary(
        code=BusinessTransactionBoundaryCode::Aborted,
        business_transaction_name=Some(bt.name),
        message="business transaction '" +
          bt.name +
          "' was aborted by a failed dispatch and cannot commit",
      )
    }
    if bt.direct_events.length() > 0 {
      let sched = self.ensure_scheduler()
      let now_ms = self.clock.now_ms()
      let before_phase1_len = bt.direct_events.length()
      self.run_phase1_hooks_and_propagate_once(
        sched,
        tx,
        now_ms,
        bt.direct_events,
        force_full_old_record=!self.transactional_audit_callbacks.is_empty(),
        insert_clock_ms=Some(bt.tx_started_at_ms),
      )
      for i = before_phase1_len; i < bt.direct_events.length(); i = i + 1 {
        bt.audit_events.push(bt.direct_events[i])
      }
      self.notify_before_commit_in_tx(tx, bt.direct_events)
    }
    if !bt.audit_entries.is_empty() &&
      !self.transactional_audit_callbacks.is_empty() {
      let primary = bt.audit_entries[0]
      let all_names : Array[String] = []
      let all_event_ids : Array[String] = []
      let extra_ignored : Array[String] = []
      let merged_secret_keys : Map[String, Bool] = Map([])
      let merged_secret_values : Array[String] = bt.direct_secret_values.copy()
      let mut resolved_user_id : String? = primary.user_id
      for item in bt.deferred {
        item.secret_keys.each(fn(k, v) { merged_secret_keys.set(k, v) })
        for sv in item.secret_values {
          merged_secret_values.push(sv)
        }
      }
      for ae in bt.audit_entries {
        all_names.push(ae.interaction_name)
        if ae.event_id.length() > 0 {
          all_event_ids.push(ae.event_id)
        }
        if !extra_ignored.contains(ae.event_entity_name) {
          extra_ignored.push(ae.event_entity_name)
        }
        if resolved_user_id is None && ae.user_id is Some(_) {
          resolved_user_id = ae.user_id
        }
        ae.secret_keys.each(fn(k, v) { merged_secret_keys.set(k, v) })
        for sv in ae.secret_values {
          merged_secret_values.push(sv)
        }
      }
      self.run_transactional_audit_callbacks_in_tx(
        tx,
        primary.interaction_name,
        primary.event_id,
        resolved_user_id,
        primary.interaction_ctx,
        self.clock.now_ms(),
        bt.isolation,
        bt.audit_events,
        merged_secret_keys,
        merged_secret_values,
        extra_ignored_record_names=extra_ignored,
        interaction_names=all_names,
        event_ids=all_event_ids,
        business_transaction_name=Some(bt.name),
        insert_clock_ms=Some(bt.tx_started_at_ms),
      )
    }
    res
  }) catch {
    err => {
      let err_secrets : Array[String] = []
      match scope_opt {
        Some(bt) => {
          for sv in bt.direct_secret_values {
            err_secrets.push(sv)
          }
          collect_secret_values_from_events(
            self.schema.plan(),
            self.storage.table_map,
            bt.direct_events,
            err_secrets,
          )
          bt.active = false
          bt.aborted = true
          bt.deferred.clear()
          bt.deferred_telemetry.clear()
          bt.pending_blobs_to_delete.clear()
          bt.audit_entries.clear()
          bt.audit_events.clear()
          bt.direct_events.clear()
          bt.direct_secret_values.clear()
          bt.tx_baseline_snapshots.clear()
        }
        None => ()
      }
      raise sanitize_runtime_error_with_keys(
        lift_runtime_error(options.name, err),
        collect_all_schema_secret_keys(self.schema),
        err_secrets,
      )
    }
  }

  let (
    deferred_items,
    deferred_telemetry,
    pending_blobs,
    direct_events,
    direct_secret_values,
  ) : (
    Array[DeferredPostCommitItem],
    Array[TelemetryEvent],
    Array[@storage.ExternalBlobDescriptor],
    Array[@storage.RecordMutationEvent],
    Array[String],
  ) = match scope_opt {
    Some(bt) => {
      bt.active = false
      let drained = bt.deferred.copy()
      bt.deferred.clear()
      let drained_tel = bt.deferred_telemetry.copy()
      bt.deferred_telemetry.clear()
      let drained_blobs = bt.pending_blobs_to_delete.copy()
      bt.pending_blobs_to_delete.clear()
      bt.audit_entries.clear()
      bt.audit_events.clear()
      let drained_direct = bt.direct_events.copy()
      bt.direct_events.clear()
      let drained_secrets = bt.direct_secret_values.copy()
      bt.direct_secret_values.clear()
      bt.tx_baseline_snapshots.clear()
      (drained, drained_tel, drained_blobs, drained_direct, drained_secrets)
    }
    None => ([], [], [], [], [])
  }

  // Strictly post-commit: reclaim all external blobs queued by committed
  // same-transaction tail-phase subject erasures only after outer COMMIT succeeded.
  self.reclaim_committed_external_blobs(pending_blobs)

  for tel_ev in deferred_telemetry {
    self.emit_telemetry_best_effort(tel_ev)
  }

  let finalized_results : Array[DispatchResult] = []
  for item in deferred_items {
    let (phase, se_results) = self.run_post_commit_phase(
      item.interaction_name,
      item.ctx,
      item.event_id,
      item.mutations,
      item.after_dispatch_context,
      secret_keys=item.secret_keys,
      secret_values=item.secret_values,
    )
    finalized_results.push({
      event_id: item.event_id,
      interaction_name: item.interaction_name,
      mutations: item.mutations,
      data: item.data,
      read_only: false,
      entity_retention: None,
      outcome: item.outcome,
      attempts: item.attempts,
      isolation: item.isolation,
      post_commit_phase: phase,
      side_effect_results: se_results,
      after_dispatch_context: item.after_dispatch_context,
      error: None,
    })
  }

  if direct_events.length() > 0 {
    collect_secret_values_from_events(
      self.schema.plan(),
      self.storage.table_map,
      direct_events,
      direct_secret_values,
    )
    let redacted_direct_events = self.redact_mutation_events(direct_events)
    for hook in self.hooks {
      hook.after_commit(options.name, redacted_direct_events) catch {
        err => raise sanitize_runtime_error(err, direct_secret_values)
      }
    }
  }

  let entity_retention : EntityRetentionHookOutcome? = if finalized_results.length() >
    0 &&
    self.config.run_retention_after_dispatch {
    let ret_outcome = try {
      let report = self.maintain_entity_retention()
      EntityRetentionHookOutcome::Complete(report)
    } catch {
      err => {
        let generic : Error = err
        EntityRetentionHookOutcome::Failed(
          error=err,
          message=generic.to_string(),
        )
      }
    }
    Some(ret_outcome)
  } else {
    None
  }

  let dispatch_results : Array[DispatchResult] = match entity_retention {
    None => finalized_results
    Some(_) =>
      finalized_results.map(fn(r) {
        {
          event_id: r.event_id,
          interaction_name: r.interaction_name,
          mutations: r.mutations,
          data: r.data,
          read_only: r.read_only,
          entity_retention,
          outcome: r.outcome,
          attempts: r.attempts,
          isolation: r.isolation,
          post_commit_phase: r.post_commit_phase,
          side_effect_results: r.side_effect_results,
          after_dispatch_context: r.after_dispatch_context,
          error: r.error,
        }
      })
  }

  { value, dispatch_results, entity_retention, }
}
