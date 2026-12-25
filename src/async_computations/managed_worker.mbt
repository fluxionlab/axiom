///|
/// Configuration for `ManagedWorker`, controlling batch limits, lease timeouts,
/// advisory-lock namespace/key, chained settlement depth, and Fail-Closed topic closure.
#derive(Eq, Debug)
pub(all) struct ManagedWorkerConfig {
  worker_id : String
  outbox_batch_limit : Int32
  outbox_lease_timeout_ms : Int64?
  trigger_batch_limit : Int32
  trigger_lease_timeout_ms : Int64?
  trigger_lock_namespace : String
  trigger_advisory_lock_key : Int64?
  max_chain_depth : Int32
  require_topic_closure : Bool
}

///|
pub fn ManagedWorkerConfig::default() -> ManagedWorkerConfig {
  {
    worker_id: "managed-worker",
    outbox_batch_limit: 50,
    outbox_lease_timeout_ms: None,
    trigger_batch_limit: 50,
    trigger_lease_timeout_ms: None,
    trigger_lock_namespace: "axiom_managed_worker_triggers",
    trigger_advisory_lock_key: None,
    max_chain_depth: 8,
    require_topic_closure: true,
  }
}

///|
pub fn ManagedWorkerConfig::new(
  worker_id~ : String = "managed-worker",
  outbox_batch_limit~ : Int32 = 50,
  outbox_lease_timeout_ms~ : Int64? = None,
  trigger_batch_limit~ : Int32 = 50,
  trigger_lease_timeout_ms~ : Int64? = None,
  trigger_lock_namespace~ : String = "axiom_managed_worker_triggers",
  trigger_advisory_lock_key~ : Int64? = None,
  max_chain_depth~ : Int32 = 8,
  require_topic_closure~ : Bool = true,
) -> ManagedWorkerConfig {
  {
    worker_id,
    outbox_batch_limit,
    outbox_lease_timeout_ms,
    trigger_batch_limit,
    trigger_lease_timeout_ms,
    trigger_lock_namespace,
    trigger_advisory_lock_key,
    max_chain_depth,
    require_topic_closure,
  }
}

///|
fn hex_nibble_value(ch : Char) -> Int64 {
  if ch >= '0' && ch <= '9' {
    (ch.to_int() - '0'.to_int()).to_int64()
  } else if ch >= 'a' && ch <= 'f' {
    (ch.to_int() - 'a'.to_int() + 10).to_int64()
  } else if ch >= 'A' && ch <= 'F' {
    (ch.to_int() - 'A'.to_int() + 10).to_int64()
  } else {
    0L
  }
}

///|
fn derive_advisory_lock_key(lock_ns : String) -> Int64 {
  let hex = @core.sha256_hex("axiom:managed_worker:triggers:" + lock_ns)
  let mut acc : Int64 = 0L
  let mut count = 0
  for ch in hex {
    if count >= 16 {
      break
    }
    acc = (acc << 4) | hex_nibble_value(ch)
    count += 1
  }
  acc
}

///|
/// Returns the effective 64-bit advisory lock key for trigger draining. On PostgreSQL a key that is
/// not given as `trigger_advisory_lock_key` is that of an application in the schema `public`; one in
/// another schema has a key made of this one and the name of its schema.
pub fn ManagedWorkerConfig::resolved_trigger_lock_key(
  self : ManagedWorkerConfig,
) -> Int64 {
  match self.trigger_advisory_lock_key {
    Some(k) => k
    None => derive_advisory_lock_key(self.trigger_lock_namespace)
  }
}

///|
/// Summary returned by `ManagedWorker::poll_outbox_once`, `poll_triggers_once`,
/// and `tick_once`.
///
/// `outbox_errors` tells in words of every entry that was not acknowledged. Those of them that are
/// done all the same are in `outbox_unacknowledged`, by the `id` of the entry: only the
/// acknowledgement was not written down. The handler has done its work, or the attempt was over
/// before this round and the handler was not called; `outbox_errors` says which.
#derive(Eq, Debug)
pub(all) struct ManagedWorkerTickReport {
  reclaimed_outbox_leases : Int64
  outbox_claimed : Int32
  outbox_acked : Int32
  outbox_failed : Int32
  outbox_unacknowledged : Array[Int64]
  external_process_outcomes : Array[SettleOutcome]
  triggers_skipped_due_to_lock : Bool
  trigger_outcomes : Array[DrainTriggerOutcome]
  outbox_errors : Array[String]
  trigger_errors : Array[String]
  external_blobs : @storage.ExternalBlobReport
  /// The errors of the round on them itself, not of the external store, and why nothing that rows have
  /// let go of is deleted (`ExternalBlobReport::queues_not_known`)
  external_blob_errors : Array[String]
}

///|
pub fn ManagedWorkerTickReport::empty() -> ManagedWorkerTickReport {
  {
    reclaimed_outbox_leases: 0L,
    outbox_claimed: 0,
    outbox_acked: 0,
    outbox_failed: 0,
    outbox_unacknowledged: [],
    external_process_outcomes: [],
    triggers_skipped_due_to_lock: false,
    trigger_outcomes: [],
    outbox_errors: [],
    trigger_errors: [],
    external_blobs: @storage.ExternalBlobReport::empty(),
    external_blob_errors: [],
  }
}

///|
/// Process-wide fallback mutex map used ONLY when a custom `DatabaseDriver` raises
/// `DriverError::Unsupported` from `try_acquire_advisory_lock`.
/// Stores plain booleans keyed by namespace string (zero Perceus cycles).
let fallback_trigger_mutex_by_ns : Map[String, Bool] = Map([])

///|
/// Perceus cycle-free managed worker unifying multi-topic single-SQL `_Outbox_`
/// polling, `ExternalProcess` execution with automatic fenced settlement,
/// advisory-lock-gated `_ScheduledTrigger_` draining, and Fail-Closed topic closure.
/// Holds strictly unidirectional references to `Controller` and optional engines.
pub struct ManagedWorker {
  priv controller : @runtime.Controller
  priv outbox : OutboxEngine
  priv triggers : ScheduledTriggerEngine?
  priv external_processes : ExternalProcessEngine?
  config : ManagedWorkerConfig
  priv outbox_handlers : Map[String, async (OutboxEntry) -> Unit]
  priv ep_handlers : Map[
    String,
    async (ExternalProcessCommand) -> ExternalProcessOutcome,
  ]
  priv ep_topics : Map[String, Array[String]]
  priv ignored_topics : Map[String, Bool]
}

///|
/// Constructs a `ManagedWorker` referencing `controller` and optional managed engines.
/// The engines must be of `controller`'s schema, attached to it or not: with one
/// whose schema does not say the same, every poll raises
/// `AsyncError::InvalidConfiguration` before anything is claimed.
pub fn ManagedWorker::new(
  controller : @runtime.Controller,
  outbox~ : OutboxEngine? = None,
  triggers~ : ScheduledTriggerEngine? = None,
  external_processes~ : ExternalProcessEngine? = None,
  config~ : ManagedWorkerConfig = ManagedWorkerConfig::default(),
) -> ManagedWorker {
  {
    controller,
    outbox: outbox
    .unwrap_or_else(() => OutboxEngine::new(controller.schema))
    .bound_to(controller),
    triggers: triggers.map(e => e.bound_to(controller)),
    external_processes: external_processes.map(e => e.bound_to(controller)),
    config,
    outbox_handlers: Map([]),
    ep_handlers: Map([]),
    ep_topics: Map([]),
    ignored_topics: Map([]),
  }
}

///|
/// `; did you mean ...` with the declared names `name` may have been meant for, or nothing.
fn meant_instead(name : String, declared : Array[String]) -> String {
  let similar = @text.similar_names(name, declared)
  if similar.is_empty() {
    ""
  } else {
    "; did you mean " + similar.map(it => "\"" + it + "\"").join(", ") + "?"
  }
}

///|
/// Refuses a topic nothing the schema declares is ever queued under.
fn ManagedWorker::require_declared_topic(
  self : ManagedWorker,
  topic : String,
) -> Unit raise AsyncError {
  let declared = [
    ..self.controller.schema.outboxes.iter().map(it => it.topic).collect(),
    ..self.controller.schema.external_processes
    .iter()
    .map(it => it.outbox_topic)
    .collect(),
  ]
  if !declared.contains(topic) {
    raise AsyncError::InvalidConfiguration(
      "the schema declares no topic \"" +
      @text.without_half_pairs(topic) +
      "\"" +
      meant_instead(topic, declared),
    )
  }
}

///|
/// Registers an async handler for a raw `_Outbox_` topic the schema declares.
pub fn ManagedWorker::register_outbox_handler(
  self : ManagedWorker,
  topic : String,
  handler : async (OutboxEntry) -> Unit,
) -> Unit raise AsyncError {
  if topic.trim().length() == 0 {
    raise AsyncError::InvalidConfiguration(
      "ManagedWorker::register_outbox_handler requires a non-empty topic",
    )
  }
  if self.ep_topics.contains(topic) {
    raise AsyncError::InvalidConfiguration(
      "ManagedWorker topic '" +
      @text.without_half_pairs(topic) +
      "' is already bound to an ExternalProcess handler",
    )
  }
  self.require_declared_topic(topic)
  self.ignored_topics.remove(topic)
  self.outbox_handlers.set(topic, handler)
}

///|
/// Registers an async handler for a declared `ExternalProcessSpec`.
/// Incoming `_Outbox_` entries on `spec.outbox_topic` are automatically decoded into
/// lossless `ExternalProcessCommand` values, executed, settled via
/// `settle_external_process`, and acknowledged/failed in `_Outbox_`.
pub fn ManagedWorker::register_external_process_handler(
  self : ManagedWorker,
  process_name : String,
  handler : async (ExternalProcessCommand) -> ExternalProcessOutcome,
) -> Unit raise AsyncError {
  if process_name.trim().length() == 0 {
    raise AsyncError::InvalidConfiguration(
      "ManagedWorker::register_external_process_handler requires a non-empty process_name",
    )
  }
  let mut matched_spec : @core.ExternalProcessSpec? = None
  for ep in self.controller.schema.external_processes {
    if ep.name == process_name {
      matched_spec = Some(ep)
      break
    }
  }
  let spec = match matched_spec {
    Some(s) => s
    None =>
      raise AsyncError::InvalidConfiguration(
        "ManagedWorker unknown ExternalProcessSpec \"" +
        @text.without_half_pairs(process_name) +
        "\"" +
        meant_instead(
          process_name,
          self.controller.schema.external_processes
          .iter()
          .map(ep => ep.name)
          .collect(),
        ),
      )
  }
  if self.outbox_handlers.contains(spec.outbox_topic) {
    raise AsyncError::InvalidConfiguration(
      "ManagedWorker topic '" +
      spec.outbox_topic +
      "' is already bound to a raw outbox handler",
    )
  }
  self.ignored_topics.remove(spec.outbox_topic)
  self.ep_handlers.set(process_name, handler)
  match self.ep_topics.get(spec.outbox_topic) {
    Some(list) => if !list.contains(process_name) { list.push(process_name) }
    None => self.ep_topics.set(spec.outbox_topic, [process_name])
  }
}

///|
/// Explicitly excludes `topic` from this worker's polling set while satisfying
/// `verify_topic_closure()`.
pub fn ManagedWorker::ignore_topic(
  self : ManagedWorker,
  topic : String,
) -> Unit raise AsyncError {
  if topic.trim().length() == 0 {
    raise AsyncError::InvalidConfiguration(
      "ManagedWorker::ignore_topic requires a non-empty topic",
    )
  }
  if self.outbox_handlers.contains(topic) || self.ep_topics.contains(topic) {
    raise AsyncError::InvalidConfiguration(
      "ManagedWorker cannot ignore topic '" +
      @text.without_half_pairs(topic) +
      "' because a handler is already registered for it",
    )
  }
  self.require_declared_topic(topic)
  self.ignored_topics.set(topic, true)
}

///|
/// Returns the deterministically sorted list of schema-declared outbox topics
/// (`OutboxSpec.topic` and `ExternalProcessSpec.outbox_topic`) that are neither
/// registered with a handler nor explicitly ignored.
pub fn ManagedWorker::unregistered_topics(
  self : ManagedWorker,
) -> Array[String] {
  let missing : Array[String] = []
  for ob in self.controller.schema.outboxes {
    let covered = self.outbox_handlers.contains(ob.topic) ||
      self.ignored_topics.contains(ob.topic)
    if !covered && !missing.contains(ob.topic) {
      missing.push(ob.topic)
    }
  }
  for ep in self.controller.schema.external_processes {
    let covered = self.ep_handlers.contains(ep.name) ||
      self.outbox_handlers.contains(ep.outbox_topic) ||
      self.ignored_topics.contains(ep.outbox_topic)
    if !covered {
      let label = if self.ep_topics.contains(ep.outbox_topic) {
        ep.outbox_topic + " (process=" + ep.name + ")"
      } else {
        ep.outbox_topic
      }
      if !missing.contains(label) {
        missing.push(label)
      }
    }
  }
  missing.sort_by(fn(a, b) { a.lexical_compare(b) })
  missing
}

///|
/// Fail-Closed self-check ensuring every `OutboxSpec.topic` and
/// `ExternalProcessSpec.outbox_topic` declared in the compiled `Schema` is either
/// handled or explicitly ignored on this `ManagedWorker`.
pub fn ManagedWorker::verify_topic_closure(
  self : ManagedWorker,
) -> Unit raise AsyncError {
  let missing = self.unregistered_topics()
  if !missing.is_empty() {
    raise AsyncError::InvalidConfiguration(
      "ManagedWorker topic closure check failed; unregistered schema topics: " +
      missing.join(", "),
    )
  }
}

///|
/// Returns the sorted unique list of active polling topics registered on this worker.
pub fn ManagedWorker::registered_topics(self : ManagedWorker) -> Array[String] {
  let topics : Array[String] = []
  self.outbox_handlers.each(fn(topic, _h) {
    if !topics.contains(topic) {
      topics.push(topic)
    }
  })
  self.ep_topics.each(fn(topic, _procs) {
    if !topics.contains(topic) {
      topics.push(topic)
    }
  })
  topics.sort_by(fn(a, b) { a.lexical_compare(b) })
  topics
}

///|
/// Raises unless every engine is of the controller's schema. One that is not
/// would scrub error texts by its own, and use up the attempts of triggers and
/// entries whose commits are going to be refused.
fn ManagedWorker::require_own_engines(
  self : ManagedWorker,
) -> Unit raise AsyncError {
  let _ = self.outbox.schema.require()
  if self.triggers is Some(engine) {
    let _ = engine.schema.require()
  }
  if self.external_processes is Some(engine) {
    let _ = engine.schema.require()
  }
}

///|
/// What the driver says where `err` is a statement that was not run because another transaction
/// kept the connection. It says nothing about the entry a worker is at, so it is not counted
/// against it.
fn connection_busy(err : Error) -> String? {
  match err {
    AsyncError::Driver(err) => connection_busy(err)
    AsyncError::Storage(err) => connection_busy(err)
    AsyncError::Runtime(err) => connection_busy(err)
    @runtime.RuntimeError::Driver(err) => connection_busy(err)
    @runtime.RuntimeError::Storage(err) => connection_busy(err)
    @storage.StorageError::Driver(err) => connection_busy(err)
    @driver.DriverError::ConnectionBusy(message) => Some(message)
    _ => None
  }
}

///|
/// Reports what went wrong with `entry`, and counts a failed attempt against it. `false`: none is
/// counted, because the connection was busy, or because the count could not be written down; `entry`
/// stays leased, and is claimed again once the lease has expired. It raises nothing, so that what
/// became of the other entries is reported.
async fn ManagedWorker::count_failure(
  self : ManagedWorker,
  entry : OutboxEntry,
  err : Error,
  message : String,
  now_ms : Int64,
  errors : Array[String],
) -> Bool noraise {
  let mut left = connection_busy(err)
  if left is None {
    errors.push(message)
    try
      self.outbox.fail_outbox(
        self.controller.driver(@kernel.Cap::mint()),
        entry.id,
        self.config.worker_id,
        err,
        now_ms=Some(now_ms),
      )
    catch {
      err =>
        left = Some(connection_busy(err).unwrap_or(async_error_message(err)))
    } noraise {
      _ => return true
    }
  }
  errors.push(entry_stays_leased(entry, left.unwrap_or("")))
  false
}

///|
fn entry_stays_leased(entry : OutboxEntry, why : String) -> String {
  "outbox entry #\{entry.id} (topic=\{entry.topic}) stays leased: \{why}"
}

///|
/// Acknowledges `entry`, for which there is nothing left to do; `because` says why not. `false`: it
/// is not acknowledged, and `errors` says so. That is no failed attempt, and it raises nothing:
/// what the handler, or the settlement, has done is done.
async fn ManagedWorker::acknowledge(
  self : ManagedWorker,
  entry : OutboxEntry,
  because : String,
  now_ms : Int64,
  errors : Array[String],
) -> Bool noraise {
  let acked = self.outbox.ack_outbox(
    self.controller.driver(@kernel.Cap::mint()),
    entry.id,
    self.config.worker_id,
    now_ms=Some(now_ms),
  ) catch {
    err => {
      errors.push(
        entry_stays_leased(
          entry,
          "\{because}, but it was not acknowledged: " +
          connection_busy(err).unwrap_or(async_error_message(err)),
        ),
      )
      return false
    }
  }
  if !acked {
    errors.push(
      "outbox lease lost before ack for entry #\{entry.id} (topic=\{entry.topic})",
    )
  }
  acked
}

///|
async fn ManagedWorker::drain_triggers(
  self : ManagedWorker,
  now_ms : Int64,
  options : @runtime.DispatchOptions,
) -> ManagedWorkerTickReport raise AsyncError {
  let engine = self.triggers.unwrap_or_else(() => {
    ScheduledTriggerEngine::new(self.controller.schema)
  })
  let trigger_outcomes = engine.drain_due_triggers(
    self.controller,
    now_ms=Some(now_ms),
    limit=self.config.trigger_batch_limit,
    lease_owner=self.config.worker_id,
    lease_timeout_ms=self.config.trigger_lease_timeout_ms,
    options~,
    max_chain_depth=self.config.max_chain_depth,
  ) catch {
    err if connection_busy(err) is Some(_) =>
      return {
        ..ManagedWorkerTickReport::empty(),
        trigger_errors: [async_error_message(err)],
      }
    err => raise err
  }
  { ..ManagedWorkerTickReport::empty(), trigger_outcomes, }
}

///|
/// Reclaims expired leases and polls one batch across all registered topics using
/// a single parameterized `WHERE ... "topic" IN (...)` SQL statement per step,
/// dispatching raw outbox handlers and `ExternalProcess` handlers (with automatic
/// `settle_external_process` and `ack_outbox`/`fail_outbox`).
///
/// A statement given up because another transaction kept the connection (`ConnectionBusy`) is
/// reported in `outbox_errors` and is no failed attempt: the entry stays leased, and is claimed
/// again once its lease has expired.
///
/// An entry of an external process whose attempt is over (settled, replaced by a later one, its
/// host gone or no longer waiting for it) is acknowledged, and its handler is not called. The
/// handler may be called a second time only where it was called and the attempt is not over yet: it
/// was cut off, what it answered was not settled, or it answered `Started`. Where it cannot be read
/// whether the attempt is over, the handler is not called, and the entry stays leased.
///
/// Raises before anything is claimed what this program lacks to deliver what it polls: a handler of
/// a topic or a process, and, where it settles a process, what computes
/// (`RuntimeError::HandlersMissing`, `KeeperMissing`). When a handler raises such an error itself,
/// because it dispatches in a program that cannot, the entry and those claimed after it are given
/// back uncounted. The poll raises it when that was its first entry; otherwise it ends there, and
/// tells it in `outbox_errors` beside what became of the entries before.
pub async fn ManagedWorker::poll_outbox_once(
  self : ManagedWorker,
  now_ms~ : Int64? = None,
  options~ : @runtime.DispatchOptions = @runtime.DispatchOptions::default(),
) -> ManagedWorkerTickReport raise AsyncError {
  let options = options.detached()
  self.require_own_engines()
  if self.config.worker_id.trim().length() == 0 {
    raise AsyncError::InvalidConfiguration(
      "ManagedWorker requires a non-empty worker_id",
    )
  }
  self.require_ready(
    "ManagedWorker::poll_outbox_once",
    delivers=true,
    fires=false,
  )
  self.deliver_outbox(now_ms, options)
}

///|
/// `poll_outbox_once` in a program that has been found to have what that takes.
async fn ManagedWorker::deliver_outbox(
  self : ManagedWorker,
  now_ms : Int64?,
  options : @runtime.DispatchOptions,
) -> ManagedWorkerTickReport raise AsyncError {
  let topics = self.registered_topics()
  if topics.is_empty() {
    return ManagedWorkerTickReport::empty()
  }
  let outbox_eng = self.outbox
  let driver = self.controller.driver(@kernel.Cap::mint())
  let effective_now = now_ms.unwrap_or(self.controller.now_ms())
  let mut reclaimed = 0L
  let claimed = try {
    reclaimed = outbox_eng.reclaim_expired_leases(
      driver,
      topics=Some(topics),
      now_ms=Some(effective_now),
    )
    outbox_eng.claim_outbox_batch(
      driver,
      self.config.worker_id,
      topics=Some(topics),
      limit=self.config.outbox_batch_limit,
      lease_timeout_ms=self.config.outbox_lease_timeout_ms,
      now_ms=Some(effective_now),
    )
  } catch {
    err if connection_busy(err) is Some(_) =>
      return {
        ..ManagedWorkerTickReport::empty(),
        reclaimed_outbox_leases: reclaimed,
        outbox_errors: [async_error_message(err)],
      }
    err => raise err
  }

  let mut acked = 0
  let mut failed = 0
  let ep_outcomes : Array[SettleOutcome] = []
  let outbox_errors : Array[String] = []
  let unacknowledged : Array[Int64] = []

  for idx, entry in claimed {
    let give_back = async fn() noraise {
      release_leases(
        driver,
        outbox_table_name,
        claimed[idx:]
        .iter()
        .map(it => (it.id, it.lease_expires_at_ms))
        .collect(),
        self.config.worker_id,
        effective_now,
      )
    }
    let over = external_process_entry_over(self.controller, entry, options) catch {
      err => {
        outbox_errors.push(
          entry_stays_leased(
            entry,
            "it was not run, as it could not be read whether it is settled: " +
            connection_busy(err).unwrap_or(async_error_message(err)),
          ),
        )
        continue
      }
    }
    if over is Some(outcome) {
      ep_outcomes.push(outcome)
      let because = "its handler was not called in this round, as the attempt is over"
      if self.acknowledge(entry, because, effective_now, outbox_errors) {
        acked += 1
      } else {
        unacknowledged.push(entry.id)
      }
      continue
    }
    if self.ep_topics.contains(entry.topic) {
      try {
        let cmd = ExternalProcessCommand::from_outbox_entry(entry)
        let handler = match self.ep_handlers.get(cmd.process_name) {
          Some(h) => h
          None if find_external_process_spec(
              self.controller.schema,
              cmd.process_name,
            )
            is Some(_) =>
            raise AsyncError::Runtime(
              HandlersMissing(
                needed_by="ManagedWorker::poll_outbox_once",
                missing=self.missing_deliverers().0,
              ),
            )
          // Queued by a version of the schema that declared it.
          None =>
            raise AsyncError::InvalidConfiguration(
              "ManagedWorker no ExternalProcess handler registered for '" +
              cmd.process_name +
              "' on topic '" +
              entry.topic +
              "'",
            )
        }
        let outcome = handler(cmd)
        let settle_res = settle_external_process(
          self.controller,
          cmd.process_name,
          cmd.record_id,
          cmd.attempt_fence,
          outcome,
          now_ms=Some(effective_now),
          options~,
          max_chain_depth=self.config.max_chain_depth,
        )
        ep_outcomes.push(settle_res)
        if self.acknowledge(
            entry, "its handler is done", effective_now, outbox_errors,
          ) {
          acked += 1
        } else {
          unacknowledged.push(entry.id)
        }
      } catch {
        err if program_incomplete(err) is Some(incomplete) => {
          give_back()
          if idx == 0 {
            raise incomplete
          }
          outbox_errors.push(async_error_message(incomplete))
          break
        }
        err => {
          // `to_string` tells only the name of an error of the framework, as its
          // text may repeat a value. Of a refused text (22021), and of JSON that is
          // too deep, it is told that it was; not in the words of the error, which a
          // handler may have raised.
          let msg = match err {
            AsyncError::Driver(QueryFailed(sqlstate=Some("22021"), ..)) =>
              "a text has half a surrogate pair or a NUL, which the database cannot hold (22021)"
            AsyncError::Storage(InvalidRecord(why)) if why.has_suffix(
                @text.too_deep,
              ) => "JSON in the answer \{@text.too_deep}"
            _ => @text.without_half_pairs(err.to_string())
          }
          if self.count_failure(entry, err, msg, effective_now, outbox_errors) {
            failed += 1
          }
        }
      }
    } else {
      match self.outbox_handlers.get(entry.topic) {
        Some(handler) =>
          try {
            handler(entry)
            if self.acknowledge(
                entry, "its handler is done", effective_now, outbox_errors,
              ) {
              acked += 1
            } else {
              unacknowledged.push(entry.id)
            }
          } catch {
            err if program_incomplete(err) is Some(incomplete) => {
              give_back()
              if idx == 0 {
                raise incomplete
              }
              outbox_errors.push(async_error_message(incomplete))
              break
            }
            err =>
              if self.count_failure(
                  entry,
                  err,
                  @text.without_half_pairs(err.to_string()),
                  effective_now,
                  outbox_errors,
                ) {
                failed += 1
              }
          }
        None => {
          let msg = "ManagedWorker no handler registered for topic '" +
            entry.topic +
            "'"
          if self.count_failure(
              entry,
              AsyncError::InvalidConfiguration(msg),
              msg,
              effective_now,
              outbox_errors,
            ) {
            failed += 1
          }
        }
      }
    }
  }

  {
    reclaimed_outbox_leases: reclaimed,
    outbox_claimed: claimed.length(),
    outbox_acked: acked,
    outbox_failed: failed,
    outbox_unacknowledged: unacknowledged,
    external_process_outcomes: ep_outcomes,
    triggers_skipped_due_to_lock: false,
    trigger_outcomes: [],
    outbox_errors,
    trigger_errors: [],
    external_blobs: @storage.ExternalBlobReport::empty(),
    external_blob_errors: [],
  }
}

///|
/// Drains due `_ScheduledTrigger_` entries under mutual exclusion:
/// - On PostgreSQL (`PostgresDriver`), acquires a session-scoped advisory lock via
///   `driver.try_acquire_advisory_lock(lock_key)`.
/// - On SQLite (`SqliteDriver`), acquires the driver's database-scoped in-process
///   advisory lock (falling back to namespace-keyed in-process mutual exclusion for
///   custom drivers without advisory-lock support).
/// If another worker holds the lock, returns immediately with
/// `triggers_skipped_due_to_lock = true`. If another transaction kept the connection
/// (`ConnectionBusy`), nothing is claimed and `trigger_errors` says so. Always releases the lock on both normal
/// completion and error/cancellation paths; where that fails, `trigger_errors` says so beside the outcomes.
pub async fn ManagedWorker::poll_triggers_once(
  self : ManagedWorker,
  now_ms~ : Int64? = None,
  options~ : @runtime.DispatchOptions = @runtime.DispatchOptions::default(),
) -> ManagedWorkerTickReport raise AsyncError {
  let options = options.detached()
  self.require_own_engines()
  if self.config.worker_id.trim().length() == 0 {
    raise AsyncError::InvalidConfiguration(
      "ManagedWorker requires a non-empty worker_id",
    )
  }
  self.require_ready(
    "ManagedWorker::poll_triggers_once",
    delivers=false,
    fires=true,
  )
  let driver = self.controller.driver(@kernel.Cap::mint())
  let effective_now = now_ms.unwrap_or(self.controller.now_ms())
  let mut lock_key = self.config.resolved_trigger_lock_key()
  if driver.dialect() is Postgres &&
    self.config.trigger_advisory_lock_key is None {
    lock_key = @own_schema.own_lock_key(
      (sql, params) => driver.query(sql, params),
      lock_key,
    ) catch {
      err => raise AsyncError::Driver(err)
    }
  }

  let mut used_fallback = false
  let lock_handle : &@driver.AdvisoryLockHandle? = driver.try_acquire_advisory_lock(
    lock_key,
  ) catch {
    @driver.DriverError::Unsupported(_) => {
      used_fallback = true
      None
    }
    err => raise AsyncError::Driver(err)
  }

  if used_fallback {
    let ns = self.config.trigger_lock_namespace
    if fallback_trigger_mutex_by_ns.get(ns) == Some(true) {
      return {
        ..ManagedWorkerTickReport::empty(),
        triggers_skipped_due_to_lock: true,
      }
    }
    fallback_trigger_mutex_by_ns.set(ns, true)
    errdefer fallback_trigger_mutex_by_ns.remove(ns)
    let report = self.drain_triggers(effective_now, options)
    fallback_trigger_mutex_by_ns.remove(ns)
    return report
  }

  match lock_handle {
    None =>
      {
        ..ManagedWorkerTickReport::empty(),
        triggers_skipped_due_to_lock: true,
      }
    Some(handle) => {
      errdefer (@async.protect_from_cancel(async fn() {
        handle.release() catch {
          _ => ()
        }
      }) catch {
        _ => ()
      })
      let report = self.drain_triggers(effective_now, options)
      // What has fired has been committed: it is told whatever becomes of the lock.
      handle.release() catch {
        err =>
          report.trigger_errors.push(
            "the lock of the triggers may still be held, and no round fires them while it is: " +
            async_error_message(Driver(err)),
          )
      }
      report
    }
  }
}

///|
/// Executes one combined worker tick: drains multi-topic `_Outbox_` entries and
/// mutex-gated due `_ScheduledTrigger_` entries, and does what is left to do on the contents kept
/// outside the database (`Controller::maintain_external_blobs`), returning a merged report.
pub async fn ManagedWorker::tick_once(
  self : ManagedWorker,
  now_ms~ : Int64? = None,
  options~ : @runtime.DispatchOptions = @runtime.DispatchOptions::default(),
) -> ManagedWorkerTickReport raise AsyncError {
  self.require_own_engines()
  self.require_ready("ManagedWorker::tick_once", delivers=true, fires=true)
  let options = options.detached()
  let outbox_rep = self.poll_outbox_once(now_ms~, options~)
  // What became of the entries has been committed: it is told whatever becomes of the triggers.
  let trig_rep = self.poll_triggers_once(now_ms~, options~) catch {
    err =>
      {
        ..ManagedWorkerTickReport::empty(),
        trigger_errors: [async_error_message(err)],
      }
  }
  let external_blob_errors : Array[String] = []
  let external_blobs = self.controller.maintain_external_blobs(now_ms~) catch {
    err => {
      external_blob_errors.push(async_error_message(AsyncError::Runtime(err)))
      @storage.ExternalBlobReport::empty()
    }
  }
  external_blob_errors.append(external_blobs.queues_not_known)
  {
    reclaimed_outbox_leases: outbox_rep.reclaimed_outbox_leases,
    outbox_claimed: outbox_rep.outbox_claimed,
    outbox_acked: outbox_rep.outbox_acked,
    outbox_failed: outbox_rep.outbox_failed,
    outbox_unacknowledged: outbox_rep.outbox_unacknowledged,
    external_process_outcomes: outbox_rep.external_process_outcomes,
    triggers_skipped_due_to_lock: trig_rep.triggers_skipped_due_to_lock,
    trigger_outcomes: trig_rep.trigger_outcomes,
    outbox_errors: outbox_rep.outbox_errors,
    trigger_errors: trig_rep.trigger_errors,
    external_blobs,
    external_blob_errors,
  }
}
