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
  events : @kept_events.KeptEvents
  data : Array[@storage.Record]
  after_dispatch_context : Map[String, Json]
  deferred_to_ms : Int64?
  outcome : DispatchOutcome?
  attempts : Int32
  isolation : @driver.IsolationLevel
  secret_keys : Map[String, Bool]
  blobs_to_delete : Array[@storage.ExternalBlobDescriptor]
}

///|
priv struct DeferredAuditInteraction {
  interaction_name : String
  event_entity_name : String
  event_id : String
  user_id : String?
  interaction_ctx : InteractionContext
  secret_keys : Map[String, Bool]
}

///|
/// What the scopes of one business transaction, the body's and one for each savepoint, share. It
/// refers to none of them.
priv struct BusinessTransactionState {
  /// The body has not returned
  mut active : Bool
  /// The transaction cannot commit, whichever scope it was that made it so
  mut aborted : Bool
  /// The dispatches and the calls of `with_savepoint` that have not ended, on any scope, a
  /// closed one included
  mut running : Int32
  /// The reads that have not ended, on any scope, a closed one included
  mut reading : Int32
  /// Counts the savepoints, so that no name is given twice
  mut savepoint_seq : Int32
}

///|
/// What writes through a scope, and so has it to itself.
priv enum ScopeOccupant {
  Dispatch
  Savepoint
}

///|
/// Explicit scoped capability handle passed into `Controller::run_in_business_transaction`.
/// Owns a single database transaction connection without any reverse reference from `Controller`
/// (acyclic for Perceus safety and safe for concurrent business transactions on one `Controller`).
/// Lent to the body: when the body returns or raises, the scope is closed, before the audit
/// callbacks run and before the transaction ends. While a dispatch runs, the scope is refused to
/// everything else, the callbacks of that dispatch included.
///
/// Reads run beside each other. While one runs, no dispatch and no savepoint begins on any scope
/// of the transaction: it is refused, and does not wait. A read whose scope is closed before it
/// ends raises, and what it found is not returned.
///
/// `with_savepoint` lends its callback another scope of the same transaction. Until that call has
/// ended, this scope is refused, to other tasks and to the callback itself: use the one the
/// callback was given. What is refused raises `RuntimeError::BusinessTransactionBoundary`.
pub struct BusinessTransactionScope {
  priv controller : Controller
  priv tx : &@driver.TransactionConn
  name : String
  isolation : @driver.IsolationLevel
  on_dispatch_error : BusinessTransactionOnDispatchError
  priv max_retries : Int32
  priv retry_backoff_ms : Array[Int32]
  priv deferred : Array[DeferredPostCommitItem]
  /// Each with the item of `deferred` it is of. A read has none.
  priv deferred_telemetry : Array[(TelemetryEvent, Int32?)]
  priv audit_entries : Array[DeferredAuditInteraction]
  priv audit_events : Array[@storage.RecordMutationEvent]
  /// The secret values registered in this transaction: those in the rows the scope's own reads
  /// return, and, for each dispatch, however it ends, those in its payload, in the rows its
  /// admission locks, in what its conditions and its handler read or its handler writes, and in
  /// every mutation event it recorded. A dispatch adds to this list as it runs. Not
  /// registered: what `aggregate` returns, what `after_dispatch` handlers, audit callbacks and
  /// `ComputationContext` read, and the existing row an insert meets under its natural key.
  /// Redacted from the errors that leave the transaction, a savepoint, or a dispatch, and from
  /// nothing else. Only grows while the transaction runs: rolling back a savepoint does not take
  /// back what the application has seen.
  priv known_secret_values : @secret_values.SecretValues
  /// Of the whole transaction, as are the lists above: the scope of a savepoint has the same ones
  priv state : BusinessTransactionState
  /// This scope is that of a savepoint whose callback has ended
  priv mut closed : Bool
  priv mut occupant : ScopeOccupant?
}

///|
/// Whether the callback this scope was given to, the body or that of a savepoint, has not ended.
pub fn BusinessTransactionScope::is_active(
  self : BusinessTransactionScope,
) -> Bool {
  self.state.active && !self.closed
}

///|
/// Whether the transaction can no longer commit: the same on every scope of it.
pub fn BusinessTransactionScope::is_aborted(
  self : BusinessTransactionScope,
) -> Bool {
  self.state.aborted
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
  if !self.state.active || self.state.aborted {
    raise RuntimeError::BusinessTransactionBoundary(
      code=BusinessTransactionBoundaryCode::Aborted,
      business_transaction_name=Some(self.name),
      message="business transaction '" +
        self.name +
        "' is already aborted or closed; further operations are rejected",
    )
  }
  if self.closed {
    raise RuntimeError::BusinessTransactionBoundary(
      code=BusinessTransactionBoundaryCode::Aborted,
      business_transaction_name=Some(self.name),
      message="the savepoint of business transaction '" +
        self.name +
        "' that this scope was given for has ended",
    )
  }
  match self.occupant {
    None => ()
    Some(Dispatch) =>
      raise RuntimeError::BusinessTransactionBoundary(
        code=BusinessTransactionBoundaryCode::Reentrant,
        business_transaction_name=Some(self.name),
        message="a dispatch of business transaction '" +
          self.name +
          "' is running; its scope cannot be used until that dispatch ends",
      )
    Some(Savepoint) =>
      raise RuntimeError::BusinessTransactionBoundary(
        code=BusinessTransactionBoundaryCode::Reentrant,
        business_transaction_name=Some(self.name),
        message="a savepoint of business transaction '" +
          self.name +
          "' is open; until it ends, only the scope its callback was given can be used",
      )
  }
}

///|
/// Takes the scope for one dispatch or one savepoint, until `vacate`. Refused while a read runs:
/// the locks it has yet to take would be let go of with a savepoint, and the rows it has yet to
/// see might be taken back.
fn BusinessTransactionScope::occupy(
  self : BusinessTransactionScope,
  occupant : ScopeOccupant,
) -> Unit raise RuntimeError {
  self.assert_usable()
  if self.state.reading > 0 {
    raise RuntimeError::BusinessTransactionBoundary(
      code=BusinessTransactionBoundaryCode::Reentrant,
      business_transaction_name=Some(self.name),
      message="a read of business transaction '" +
        self.name +
        "' is running; no dispatch and no savepoint can begin until it ends",
    )
  }
  self.occupant = Some(occupant)
  self.state.running = self.state.running + 1
}

///|
fn BusinessTransactionScope::vacate(self : BusinessTransactionScope) -> Unit {
  self.occupant = None
  self.state.running = self.state.running - 1
}

///|
/// Runs one read, beside others if there are. What it found is not handed out where the scope
/// was closed meanwhile: the savepoint it was read in may have been rolled back.
async fn[T] BusinessTransactionScope::read(
  self : BusinessTransactionScope,
  f : async () -> T raise RuntimeError,
) -> T raise RuntimeError {
  self.assert_usable()
  self.state.reading = self.state.reading + 1
  defer {
    self.state.reading = self.state.reading - 1
  }
  let found = f()
  if !self.is_active() {
    raise RuntimeError::BusinessTransactionBoundary(
      code=BusinessTransactionBoundaryCode::Aborted,
      business_transaction_name=Some(self.name),
      message="the scope of business transaction '" +
        self.name +
        "' was closed while this read was running",
    )
  }
  found
}

///|
fn BusinessTransactionScope::next_savepoint_name(
  self : BusinessTransactionScope,
  prefix : String,
) -> String {
  self.state.savepoint_seq = self.state.savepoint_seq + 1
  prefix + self.state.savepoint_seq.to_string()
}

///|
/// Undoes what was written since `SAVEPOINT sp_name`; `false` where the database refused. What is
/// left in the transaction is then not known, so it can no longer commit. For an `errdefer`: a
/// cancellation passes every `catch`, and must not reach the rollback itself.
async fn BusinessTransactionScope::undo_savepoint(
  self : BusinessTransactionScope,
  sp_name : String,
) -> Bool nocancel {
  let undone = @async.protect_from_cancel(async fn() -> Bool noraise {
    try {
      self.tx.rollback_to_savepoint(sp_name)
      // Left in place it holds nothing: the next savepoint or the end of the transaction
      // takes it away
      self.tx.release_savepoint(sp_name) catch {
        _ => ()
      }
      true
    } catch {
      _ => false
    }
  })
  if !undone {
    self.state.aborted = true
  }
  self.controller.notify_rollback(self.tx.tx_id())
  undone
}

///|
/// Whether something that writes through any scope of the transaction has not ended.
fn BusinessTransactionScope::is_running(
  self : BusinessTransactionScope,
) -> Bool {
  self.state.running > 0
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
  if !self.is_active() {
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
  if !self.is_active() {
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
///
/// The transaction is already open, so the interaction runs at its isolation. One that
/// `Controller::dispatch` would run at a stricter one, by its plan or because it has an action
/// handler, is refused with `RuntimeError::InsufficientIsolation` before anything is run,
/// also when its idempotency key has been used. A read-only query is never refused.
/// One that comes to a computation that needs a stricter one, which the plan did not foresee, is
/// refused with the same error and rolled back to its savepoint.
///
/// One dispatch runs at a time. Another one started before it has ended, by a callback of it or
/// by a concurrent task, is refused: `BusinessTransactionBoundaryCode::Reentrant` is raised, also
/// under `Continue`, and nothing is run, audited, or added to the results. So is one on a scope
/// that has a savepoint open, and one started while a read of the transaction is running; on the
/// scope of a savepoint that has ended, `Aborted` is raised.
/// Under `Abort` the transaction cannot commit after any dispatch that did not succeed, one
/// refused for its options or for these reasons included, wherever its error is caught.
///
/// A dispatch that is cancelled, by `@async.with_timeout` for one, is rolled back to its
/// savepoint. Under `Continue` the transaction can go on after that, unless the rollback fails:
/// it then cannot commit. That is so where the cancellation meets a statement PostgreSQL has not
/// answered yet, on native, since it costs the connection. On js that wait cannot be cancelled:
/// the dispatch runs on past the timeout to the next point that can be, and if there is none it
/// ends as if there had been no timeout, and `@async.with_timeout` returns its result.
pub async fn BusinessTransactionScope::dispatch(
  self : BusinessTransactionScope,
  interaction_name : String,
  ctx : InteractionContext,
  max_retries~ : Int32? = None,
  query~ : GetQueryOptions? = None,
  internal_credential~ : InternalDispatchCredential? = None,
) -> DispatchResult raise RuntimeError {
  let query = query.map(GetQueryOptions::detached)
  // Refused while the scope is occupied or a read runs, or once its savepoint has ended. After
  // the body has returned nothing is left to abort
  {
    errdefer (if self.state.active &&
      self.on_dispatch_error == BusinessTransactionOnDispatchError::Abort {
      self.state.aborted = true
    })
    self.occupy(Dispatch)
  }
  defer self.vacate()
  // Under `Continue` a failure is returned, so only a cancellation, or nothing, leaves here
  errdefer (if self.on_dispatch_error ==
    BusinessTransactionOnDispatchError::Abort {
    self.state.aborted = true
  })
  let effective_max_retries = match max_retries {
    Some(r) => r
    None => self.max_retries
  }
  let secret_keys = collect_interaction_secret_keys(
    self.controller.schema,
    interaction_name,
  )
  // The dispatch redacts by, and adds to, the values of the whole transaction: its handlers
  // may hold what was known before it, and however it ends, the application may hold what it
  // was given, read, or wrote
  let secret_values = self.known_secret_values
  let payload_secrets = self.controller.interaction_payload_secrets(
    interaction_name,
  )
  secret_values.append(
    self.controller.collect_secret_values_from_context(
      ctx, secret_keys, payload_secrets,
    ),
  )
  let mut attempts_done = 0
  try {
    if effective_max_retries < 0 {
      raise RuntimeError::Unsupported(
        "dispatch max_retries must be non-negative (got " +
        effective_max_retries.to_string() +
        ")",
      )
    }
    let interaction = match
      self.controller.schema.find_interaction(interaction_name) {
      Some(i) => i
      None => raise RuntimeError::UnknownInteraction(interaction_name)
    }
    enforce_internal_visibility_gate(interaction, internal_credential)
    validate_payload(interaction, ctx)
    self.controller.refuse_unreadable_records(
      interaction_name,
      ctx.payload,
      payload_secrets,
    )
    let plan_opt = self.controller.schema
      .plan()
      .find_interaction_plan(interaction_name)
    let now_ms = self.controller.clock.now_ms()

    match plan_opt {
      Some(plan) if plan.execution_mode == @core.ExecutionMode::ReadOnlyQuery => {
        attempts_done = 1
        let sp_name = self.next_savepoint_name("axiom_bt_sp_")
        self.tx.savepoint(sp_name) catch {
          err => raise RuntimeError::Driver(err)
        }
        try {
          errdefer self.undo_savepoint(sp_name) |> ignore
          let ro_res = self.controller.execute_readonly_get_dispatch(
            ReadExecutor::Tx(self.tx),
            interaction,
            ctx,
            query,
            now_ms,
            self.isolation,
            secret_keys,
            secret_values,
          )
          self.tx.release_savepoint(sp_name) catch {
            err => raise RuntimeError::Driver(err)
          }
          if plan.emit_telemetry && self.controller.telemetry_sink is Some(_) {
            let payload_json = self.controller.interaction_telemetry_payload_json(
              interaction,
              plan_opt,
              ctx.payload,
            )
            self.deferred_telemetry.push(
              (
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
                None,
              ),
            )
          }
          return ro_res
        } catch {
          err => raise lift_runtime_error(interaction_name, err)
        }
      }
      _ => ()
    }

    let required = self.controller.resolve_dispatch_isolation(
        interaction,
        plan_opt,
        DispatchOptions::default(),
      ).isolation
    if !isolation_satisfies(self.isolation, required) {
      raise RuntimeError::InsufficientIsolation(
        interaction=interaction_name,
        required~,
        actual=self.isolation,
        business_transaction_name=self.name,
      )
    }

    let idem = self.controller.idempotent_dispatch(
      interaction, plan_opt, ctx, internal_credential,
    )
    let sched = self.controller.ensure_scheduler()
    let use_for_update = self.controller.driver.capabilities().supports_for_update
    let max_attempts = effective_max_retries + 1

    let mut final_ev_id = ""
    let mut final_events : Array[@storage.RecordMutationEvent] = []
    let mut final_data : Array[@storage.Record] = []
    let mut final_outcome : DispatchOutcome? = None
    let mut final_after_ctx : Map[String, Json] = Map([])
    let mut final_deferred_to_ms : Int64? = None
    let mut final_payload_json : String? = None
    let mut final_blobs_to_delete : Array[@storage.ExternalBlobDescriptor] = []

    for ;; {
      attempts_done = attempts_done + 1
      let sp_name = self.next_savepoint_name("axiom_bt_sp_")
      self.tx.savepoint(sp_name) catch {
        err => raise RuntimeError::Driver(err)
      }
      let mut undone = true
      let left_running = Ref(false)
      try {
        errdefer {
          undone = self.undo_savepoint(sp_name)
          if left_running.val {
            // The rollback does not reach what the action has yet to write
            undone = false
            self.state.aborted = true
          }
        }
        let attempt_out = self.controller.execute_dispatch_attempt_in_tx(
          self.tx,
          interaction,
          plan_opt,
          ctx,
          query,
          idem,
          sched,
          now_ms,
          self.isolation,
          use_for_update,
          secret_keys,
          secret_values,
          defer_transactional_audit=true,
          force_audit_full_snapshot=!self.controller.transactional_audit_callbacks.is_empty(),
          left_running~,
        )
        self.tx.release_savepoint(sp_name) catch {
          err => raise RuntimeError::Driver(err)
        }
        final_ev_id = attempt_out.event_id
        final_events = attempt_out.events
        final_data = attempt_out.data
        final_outcome = attempt_out.outcome
        final_after_ctx = attempt_out.after_dispatch_context
        final_deferred_to_ms = attempt_out.deferred_to_ms
        final_payload_json = attempt_out.persisted_payload_json
        final_blobs_to_delete = attempt_out.blobs_to_delete
        break
      } catch {
        err => {
          let lifted = lift_runtime_error(interaction_name, err)
          if is_require_serializable_retry(lifted) &&
            self.isolation is ReadCommitted {
            // Only a transaction begun anew can run at another isolation.
            raise RuntimeError::InsufficientIsolation(
              interaction=interaction_name,
              required=Serializable,
              actual=self.isolation,
              business_transaction_name=self.name,
            )
          }
          if undone && is_bt_savepoint_retryable_error(lifted) {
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

    let events = @kept_events.KeptEvents::new(final_events)
    let redacted_ctx = self.controller.redact_interaction_context_secrets(
      ctx, secret_keys, payload_secrets,
    )

    if final_outcome != Some(DispatchOutcome::Replayed) {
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
            self.controller.interaction_telemetry_payload_json(
              interaction,
              plan_opt,
              ctx.payload,
            )
        }
        self.deferred_telemetry.push(
          (
            {
              interaction_name,
              is_event_source: false,
              event_id: final_ev_id,
              user_id: ctx.user_id,
              payload_json,
              read_only: false,
              result_count: final_data.length(),
              mutation_count: events.length(),
              occurred_at_ms: now_ms,
            },
            Some(self.deferred.length()),
          ),
        )
      }
      self.deferred.push({
        interaction_name,
        ctx: redacted_ctx,
        event_id: final_ev_id,
        events,
        data: final_data.map(row => row.clone()),
        after_dispatch_context: detached_fields(final_after_ctx),
        deferred_to_ms: final_deferred_to_ms,
        outcome: final_outcome,
        attempts: attempts_done,
        isolation: self.isolation,
        secret_keys,
        blobs_to_delete: final_blobs_to_delete,
      })
    }
    {
      event_id: final_ev_id,
      interaction_name,
      mutations: self.controller.told_events(events),
      data: final_data,
      read_only: false,
      entity_retention: None,
      outcome: final_outcome,
      attempts: attempts_done,
      isolation: self.isolation,
      post_commit_phase: PostCommitPhase::not_run(),
      side_effect_results: [],
      after_dispatch_context: final_after_ctx,
      scheduled_trigger_deferred_to_ms: final_deferred_to_ms,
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
        BusinessTransactionOnDispatchError::Abort => raise lifted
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
            scheduled_trigger_deferred_to_ms: None,
            error: Some(lifted),
          }
      }
    }
  }
}

///|
/// Runs `f` inside a nested SQL `SAVEPOINT` within this business transaction, on a scope of its
/// own.
/// If `f` succeeds, releases the savepoint and preserves all database writes and deferred
/// dispatches.
/// If `f` raises or is cancelled, rolls back to the savepoint, drops what the dispatches inside
/// the savepoint recorded (deferred Stage P, telemetry, blob reclamation, and audit entries),
/// notifies `RuntimeHook::on_rollback`, and re-raises the error with every secret value known so
/// far in the transaction redacted.
///
/// Use the scope `f` is given, not the one the savepoint is opened on: until this call has ended,
/// that one, and every one around it, is refused with
/// `BusinessTransactionBoundaryCode::Reentrant`, to `f` and to every other task, for reads too.
/// What another task wrote there would be rolled back with the savepoint, though the task had
/// been told it was done. For the same reason a second savepoint cannot be opened beside this
/// one; one inside it can, on the scope `f` is given. That scope is closed when `f` ends. Nor can
/// one be opened while a read of the transaction is running: `Reentrant` is raised, and `f` is
/// not called. A lock such a read had yet to take would be let go of with the savepoint.
///
/// If a dispatch or a savepoint that `f` started on its scope is still running when `f` ends, the
/// transaction cannot commit, and this call raises `BusinessTransactionBoundaryCode::Aborted`
/// where `f` returned.
pub async fn[T] BusinessTransactionScope::with_savepoint(
  self : BusinessTransactionScope,
  f : async (BusinessTransactionScope) -> T,
) -> T raise RuntimeError {
  self.occupy(Savepoint)
  defer self.vacate()
  let sp_name = self.next_savepoint_name("axiom_bt_user_sp_")
  let saved_deferred_len = self.deferred.length()
  let saved_telemetry_len = self.deferred_telemetry.length()
  let saved_audit_entries_len = self.audit_entries.length()
  let saved_audit_events_len = self.audit_events.length()
  self.tx.savepoint(sp_name) catch {
    err => raise RuntimeError::Driver(err)
  }
  try {
    errdefer {
      let _ = self.undo_savepoint(sp_name)
      truncate_array(self.deferred, saved_deferred_len)
      truncate_array(self.deferred_telemetry, saved_telemetry_len)
      truncate_array(self.audit_entries, saved_audit_entries_len)
      truncate_array(self.audit_events, saved_audit_events_len)
    }
    let inner : BusinessTransactionScope = {
      ..self,
      closed: false,
      occupant: None,
    }
    let value = {
      // However `f` ends, and before the savepoint does: the database is not to be given
      // anything more in between
      defer {
        inner.closed = true
        if inner.occupant is Some(_) {
          self.state.aborted = true
        }
      }
      f(inner)
    }
    if inner.occupant is Some(_) {
      raise RuntimeError::BusinessTransactionBoundary(
        code=BusinessTransactionBoundaryCode::Aborted,
        business_transaction_name=Some(self.name),
        message="the callback of a savepoint of business transaction '" +
          self.name +
          "' returned while a dispatch or a savepoint it started was still running; the transaction cannot commit",
      )
    }
    self.tx.release_savepoint(sp_name) catch {
      err => raise RuntimeError::Driver(err)
    }
    value
  } catch {
    err =>
      raise sanitize_runtime_error_with_keys(
        lift_runtime_error(self.name, self.controller.raised_by_handler(err)),
        collect_all_schema_secret_keys(self.controller.schema),
        self.known_secret_values,
      )
  }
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
  self.read(async fn() raise RuntimeError {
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
        self.controller.storage.table_map(@kernel.Cap::mint()),
        entity_name,
        rec,
        self.known_secret_values,
      )
    }
    rows
  })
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
  self.read(async fn() raise RuntimeError {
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
          self.controller.storage.table_map(@kernel.Cap::mint()),
          entity_name,
          rec,
          self.known_secret_values,
        )
      None => ()
    }
    rec_opt
  })
}

///|
pub async fn BusinessTransactionScope::lock_records(
  self : BusinessTransactionScope,
  targets : Array[LockRecordTarget],
  lock_mode~ : @storage.RowLockMode = @storage.RowLockMode::ForUpdate,
) -> Array[@storage.Record] raise RuntimeError {
  self.read(async fn() raise RuntimeError {
    lock_records_in_tx(
      self.controller.storage,
      self.tx,
      targets,
      lock_mode,
      secret_values_out=Some(self.known_secret_values),
    )
  })
}

///|
pub async fn BusinessTransactionScope::find_relations(
  self : BusinessTransactionScope,
  relation_name : String,
  source_id~ : String? = None,
  target_id~ : String? = None,
) -> Array[@storage.Record] raise RuntimeError {
  self.read(async fn() raise RuntimeError {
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
        self.controller.storage.table_map(@kernel.Cap::mint()),
        relation_name,
        rec,
        self.known_secret_values,
      )
    }
    rows
  })
}

///|
pub async fn BusinessTransactionScope::get_global_value(
  self : BusinessTransactionScope,
  key : String,
) -> @driver.SqlValue? raise RuntimeError {
  self.read(async fn() raise RuntimeError {
    self.controller.storage.get_global_value_in_tx(self.tx, key) catch {
      err => raise RuntimeError::Storage(err)
    }
  })
}

///|
pub async fn BusinessTransactionScope::count(
  self : BusinessTransactionScope,
  entity_name : String,
  match_exp~ : @storage.MatchExp = @storage.MatchExp::All,
) -> Int64 raise RuntimeError {
  self.read(async fn() raise RuntimeError {
    self.controller.storage.count_in_tx(self.tx, entity_name, match_exp~) catch {
      err => raise RuntimeError::Storage(err)
    }
  })
}

///|
pub async fn BusinessTransactionScope::aggregate(
  self : BusinessTransactionScope,
  entity_name : String,
  request : @storage.AggregateRequest,
) -> Array[@storage.AggregateRow] raise RuntimeError {
  let request = request.detached()
  self.read(async fn() raise RuntimeError {
    let rows = self.controller.storage.aggregate_in_tx(
      self.tx,
      entity_name,
      request,
    ) catch {
      err => raise RuntimeError::Storage(err)
    }
    note_groups_read(
      self.controller.storage,
      entity_name,
      request,
      rows,
      self.known_secret_values,
    )
    rows
  })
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
  let order_by = order_by.map(@storage.OrderBy::detached)
  self.read(async fn() raise RuntimeError {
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
    note_page_read(
      self.controller.storage,
      entity_name,
      order_by,
      page_res,
      self.known_secret_values,
    )
    page_res
  })
}

///|
/// What `Controller::read_external_blob` reads. If the descriptor is of a secret column, the content
/// is taken out of an error that is raised afterwards, as the column itself is.
pub async fn BusinessTransactionScope::read_external_blob(
  self : BusinessTransactionScope,
  descriptor : @storage.ExternalBlobDescriptor,
) -> Bytes raise @storage.ExternalBlobReadError {
  read_noted_blob(self.controller.storage, descriptor, self.known_secret_values)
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
  self.read(async fn() raise RuntimeError {
    ReadExecutor::Tx(self.tx).hydrate_lookups(
      self.controller.storage,
      records,
      lookups,
    )
  })
}

///|
/// Multi-step atomic business transaction boundary owning the outermost `BEGIN`/`COMMIT`.
/// Each `bt.dispatch(...)` inside `f` runs within its own `SAVEPOINT`.
/// Stage P (`post_commit` + `RecordMutationSideEffect` + `RuntimeHook::after_commit`) is
/// deferred until the outermost transaction commits, and discarded completely on rollback.
///
/// The scope is closed when `f` returns or raises. If a dispatch or a savepoint that `f`
/// started is still running then, the transaction is rolled back and the call raises
/// `BusinessTransactionBoundaryCode::Aborted`.
pub async fn[T] Controller::run_in_business_transaction(
  self : Controller,
  options : BusinessTransactionOptions,
  f : async (BusinessTransactionScope) -> T,
) -> BusinessTransactionResult[T] raise RuntimeError {
  let options = {
    ..options,
    retry_backoff_ms: options.retry_backoff_ms.copy(),
  }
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
  let committed = self.with_hooked_transaction(
    options.name,
    isolation=options.isolation,
    async fn(tx, _) {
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
        audit_entries: [],
        audit_events: [],
        known_secret_values: @secret_values.SecretValues::new(),
        state: {
          active: true,
          aborted: false,
          running: 0,
          reading: 0,
          savepoint_seq: 0,
        },
        closed: false,
        occupant: None,
      }
      scope_opt = Some(bt)
      let res = {
        // Also when the body fails: nothing that kept the scope runs in what is left of the
        // transaction
        defer {
          bt.state.active = false
        }
        f(bt)
      }
      if bt.is_running() {
        raise RuntimeError::BusinessTransactionBoundary(
          code=BusinessTransactionBoundaryCode::Aborted,
          business_transaction_name=Some(bt.name),
          message="the body of business transaction '" +
            bt.name +
            "' returned while a dispatch or a savepoint it started was still running; it cannot commit",
        )
      }
      if bt.state.aborted {
        raise RuntimeError::BusinessTransactionBoundary(
          code=BusinessTransactionBoundaryCode::Aborted,
          business_transaction_name=Some(bt.name),
          message="business transaction '" +
            bt.name +
            "' was aborted by a failed dispatch, or by a savepoint that could not be rolled back or that ended while something it started was still running, and cannot commit",
        )
      }
      if !bt.audit_entries.is_empty() &&
        !self.transactional_audit_callbacks.is_empty() {
        let primary = bt.audit_entries[0]
        let all_names : Array[String] = []
        let all_event_ids : Array[String] = []
        let extra_ignored : Array[String] = []
        let merged_secret_keys : Map[String, Bool] = Map([])
        let mut resolved_user_id : String? = primary.user_id
        for item in bt.deferred {
          item.secret_keys.each(fn(k, v) { merged_secret_keys.set(k, v) })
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
          bt.known_secret_values,
          extra_ignored_record_names=extra_ignored,
          interaction_names=all_names,
          event_ids=all_event_ids,
          business_transaction_name=Some(bt.name),
        )
      }
      res
    },
  ) catch {
    err => {
      let err_secrets = @secret_values.SecretValues::new()
      match scope_opt {
        Some(bt) => {
          err_secrets.append(bt.known_secret_values)
          bt.state.aborted = true
          bt.deferred.clear()
          bt.deferred_telemetry.clear()
          bt.audit_entries.clear()
          bt.audit_events.clear()
          // What the body left running still redacts its own error by them
          if !bt.is_running() {
            bt.known_secret_values.clear()
          }
        }
        None => ()
      }
      raise sanitize_runtime_error_with_keys(
        lift_runtime_error(options.name, self.raised_by_handler(err)),
        collect_all_schema_secret_keys(self.schema),
        err_secrets,
      )
    }
  }

  committed.then(async fn(value) noraise {
    let (deferred_items, deferred_telemetry, known_secret_values) : (
      Array[DeferredPostCommitItem],
      Array[(TelemetryEvent, Int32?)],
      @secret_values.SecretValues,
    ) = match scope_opt {
      Some(bt) => {
        let drained = bt.deferred.copy()
        bt.deferred.clear()
        let drained_tel = bt.deferred_telemetry.copy()
        bt.deferred_telemetry.clear()
        bt.audit_entries.clear()
        bt.audit_events.clear()
        let drained_secrets = bt.known_secret_values.copy()
        bt.known_secret_values.clear()
        (drained, drained_tel, drained_secrets)
      }
      None => ([], [], @secret_values.SecretValues::new())
    }

    let asked : Map[String, Bool] = Map([])
    let earlier_failures : Array[Array[PostCommitPhaseFailure]] = []
    for item in deferred_items {
      earlier_failures.push(
        self.delete_blobs_of_committed(
          item.blobs_to_delete,
          asked~,
          secret_values=known_secret_values,
        ),
      )
    }

    for sent in deferred_telemetry {
      let (event, item) = sent
      let failures = self.emit_telemetry_best_effort(event, known_secret_values)
      // The result has nothing of a read.
      if item is Some(item) {
        earlier_failures[item].append(failures)
      }
    }

    let finalized_results : Array[DispatchResult] = []
    for i, item in deferred_items {
      let (phase, se_results) = self.run_post_commit_phase(
        item.interaction_name,
        item.ctx,
        item.event_id,
        item.events,
        item.after_dispatch_context,
        earlier_failures=earlier_failures[i],
        secret_keys=item.secret_keys,
        secret_values=known_secret_values,
      )
      finalized_results.push({
        event_id: item.event_id,
        interaction_name: item.interaction_name,
        mutations: self.told_events(item.events),
        data: item.data,
        read_only: false,
        entity_retention: None,
        outcome: item.outcome,
        attempts: item.attempts,
        isolation: item.isolation,
        post_commit_phase: phase,
        side_effect_results: se_results,
        after_dispatch_context: item.after_dispatch_context,
        scheduled_trigger_deferred_to_ms: item.deferred_to_ms,
        error: None,
      })
    }

    let entity_retention : EntityRetentionHookOutcome? = if finalized_results.length() >
      0 &&
      self.config.run_retention_after_dispatch {
      Some(self.retention_after_dispatch(known_secret_values))
    } else {
      None
    }

    let dispatch_results : Array[DispatchResult] = match entity_retention {
      None => finalized_results
      Some(_) =>
        finalized_results.map(result => { ..result, entity_retention, })
    }

    { value, dispatch_results, entity_retention, }
  })
}

///|
fn[T] truncate_array(arr : Array[T], target_len : Int32) -> Unit {
  while arr.length() > target_len {
    let _ = arr.pop()
  }
}
