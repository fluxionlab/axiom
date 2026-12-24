///|
/// Per-entity summary produced by `Controller::maintain_entity_retention`.
#derive(Eq, Debug)
pub(all) struct RetentionEntityReport {
  entity_name : String
  removed : Int32
}

///|
/// Aggregate retention maintenance summary returned by `Controller::maintain_entity_retention`.
#derive(Eq, Debug)
pub(all) struct RetentionReport {
  entities : Array[RetentionEntityReport]
  removed : Int32
  /// The errors of the hooks that were told of it. What the report counts has committed.
  post_commit_failures : Array[PostCommitPhaseFailure]
}

///|
/// Outcome of optional post-dispatch retention maintenance (`ControllerConfig::run_retention_after_dispatch`).
/// Attached to `DispatchResult.entity_retention`; failures never roll back the committed main transaction.
#derive(Eq, Debug)
pub(all) enum EntityRetentionHookOutcome {
  Complete(RetentionReport)
  Failed(error~ : RuntimeError, message~ : String)
}

///|
fn is_retryable_retention_error(err : RuntimeError) -> Bool {
  match err {
    RuntimeError::Driver(@driver.DriverError::RetryableConflict(..)) => true
    RuntimeError::Storage(
      @storage.StorageError::Driver(@driver.DriverError::RetryableConflict(..)),
    ) => true
    _ => false
  }
}

///|
/// What a run has removed so far. Each batch is a transaction of its own and is noted here once it
/// has committed, so that it is told also where a later one fails.
priv struct RetentionProgress {
  entities : Array[RetentionEntityReport]
  mut removed : Int32
  failures : Array[PostCommitPhaseFailure]
}

///|
fn RetentionProgress::note(
  self : RetentionProgress,
  entity_name : String,
  removed : Int32,
) -> Unit {
  merge_retention_entity_report(self.entities, entity_name, removed)
  self.removed += removed
}

///|
fn RetentionProgress::report(self : RetentionProgress) -> RetentionReport {
  {
    entities: self.entities,
    removed: self.removed,
    post_commit_failures: self.failures,
  }
}

///|
/// Removes one batch of rows of `entity_name` and tells the hooks of it. `remove` gives how many
/// rows it found and how many it removed.
async fn Controller::remove_batch(
  self : Controller,
  op_name : String,
  entity_name : String,
  progress : RetentionProgress,
  remove : async (&@driver.TransactionConn, Array[@storage.RecordMutationEvent]) -> (
    Int32,
    Int32,
  ) raise RuntimeError,
) -> (Int32, Int32) raise RuntimeError {
  self
  .run_retention_batch_tx(op_name, async fn(tx, events) {
    let (found, removed) = remove(tx, events)
    (found, removed, @kept_events.KeptEvents::new(events))
  })
  .then(async fn(batch) noraise {
    let (found, removed, events) = batch
    progress.note(entity_name, removed)
    if !events.is_empty() {
      progress.failures.append(self.tell_committed(op_name, events))
    }
    (found, removed)
  })
}

///|
async fn[T] Controller::run_retention_batch_tx(
  self : Controller,
  op_name : String,
  f : async (&@driver.TransactionConn, Array[@storage.RecordMutationEvent]) -> T,
) -> @committed.Committed[T] raise RuntimeError {
  let max_attempts = 5
  let mut attempt = 0
  for ;; {
    attempt = attempt + 1
    try {
      return @committed.Committed::new(
        @driver.with_transaction(@kernel.Cap::mint(), self.driver, async fn(
          tx,
        ) {
          self.with_attempt_events(op_name, async fn(events) { f(tx, events) })
        }),
      )
    } catch {
      err => {
        let lifted = lift_runtime_error(op_name, err)
        if attempt < max_attempts && is_retryable_retention_error(lifted) {
          continue
        }
        raise lifted
      }
    }
  }
}

///|
fn side_effect_watches_delete(
  se : @core.RecordMutationSideEffect,
  entity_name : String,
) -> Bool {
  if se.record_name != entity_name && se.record_name != "*" {
    return false
  }
  if se.mutation_types.length() == 0 {
    return true
  }
  se.mutation_types.contains(@core.MutationEventKind::Delete)
}

///|
/// Determines whether `EntityRetention::Cap` on `entity_name` can be pushed down to a
/// single SQL `ROW_NUMBER() OVER (...)` window `DELETE` with zero `SELECT` round-trips.
/// Returns `false` whenever any downstream `Delete` subscriber, hook, side effect, derived view,
/// merged discriminator, relation endpoint, or incoming foreign key requires `delete_in_tx` +
/// `Scheduler::propagate`.
fn Controller::can_use_direct_window_cap_delete(
  self : Controller,
  sched : Scheduler,
  entity_name : String,
) -> Bool {
  if self.hooks.length() > 0 || self.async_hooks.length() > 0 {
    return false
  }
  let mapping = match
    self.storage.table_map(@kernel.Cap::mint()).entities.get(entity_name) {
    Some(m) => m
    None => return false
  }
  let all_props : Array[String] = []
  for col in mapping.columns {
    all_props.push(col.property_name)
  }
  if sched.has_delete_subscribers(entity_name, all_props) {
    return false
  }
  for se in self.schema.side_effects {
    if side_effect_watches_delete(se, entity_name) {
      return false
    }
  }
  for se in self.extra_side_effects {
    if side_effect_watches_delete(se, entity_name) {
      return false
    }
  }
  let mut has_view_dep = false
  self.storage.table_map(@kernel.Cap::mint()).views.each(fn(_vname, vm) {
    if vm.direct_base_name == entity_name ||
      vm.resolved_base_name == entity_name ||
      vm.dep_entities.contains(entity_name) {
      has_view_dep = true
    }
  })
  if has_view_dep {
    return false
  }
  // The contents outside that the rows refer to have to be noted.
  if self.storage.may_refer_to_external_blobs(@kernel.Cap::mint(), entity_name) {
    return false
  }
  if mapping.has_discriminator || mapping.relation_endpoints.length() > 0 {
    return false
  }
  let mut has_incoming_fk = false
  self.storage.table_map(@kernel.Cap::mint()).entities.each(fn(_ename, other) {
    if other.table_name != mapping.table_name {
      for col in other.columns {
        if col.references_table == Some(mapping.table_name) {
          has_incoming_fk = true
        }
      }
    }
  })
  if has_incoming_fk {
    return false
  }
  self.storage.table_map(@kernel.Cap::mint()).relations.each(fn(_rname, rel) {
    if rel.source_entity == entity_name || rel.target_entity == entity_name {
      has_incoming_fk = true
    }
  })
  !has_incoming_fk
}

///|
async fn Controller::delete_expired_by_ttl(
  self : Controller,
  sched : Scheduler,
  entity_name : String,
  ttl : @core.RetentionTtl,
  now_ms : Int64,
  batch_size : Int32,
  progress : RetentionProgress,
) -> Unit raise RuntimeError {
  let cutoff = now_ms - ttl.max_age_ms
  let match_exp = @storage.MatchExp::Lte(
    ttl.timestamp_property,
    @driver.SqlValue::Int(cutoff),
  )
  let op_name = "maintain_entity_retention:" + entity_name
  for ;; {
    let (found_count, deleted_count) = self.remove_batch(
      op_name,
      entity_name,
      progress,
      async fn(tx, events) raise RuntimeError {
        let expired = self.storage.find_in_tx(
          tx,
          entity_name,
          match_exp~,
          query=@storage.AttributeQuery::Fields(["id"]),
          limit=Some(batch_size),
        ) catch {
          err => raise RuntimeError::Storage(err)
        }
        if expired.length() == 0 {
          return (0, 0)
        }
        let id_vals : Array[@driver.SqlValue] = []
        for row in expired {
          match row.id() {
            Some(rid) => id_vals.push(@driver.SqlValue::Text(rid))
            None => ()
          }
        }
        if id_vals.length() == 0 {
          return (0, 0)
        }
        let deleted = self.storage.delete_in_tx(
          @kernel.Cap::mint(),
          tx,
          entity_name,
          @storage.MatchExp::In("id", id_vals),
          events,
        ) catch {
          err => raise RuntimeError::Storage(err)
        }
        sched.propagate_with_async_hooks(
          self.storage,
          tx,
          now_ms,
          events,
          self.hooks,
          self.async_hooks,
        )
        self.notify_before_commit_in_tx(@kernel.Cap::mint(), tx, events)
        (expired.length(), deleted.length())
      },
    )
    if found_count < batch_size || deleted_count == 0 {
      break
    }
  }
}

///|
/// Enforces `EntityRetention::Cap` using pure SQL `ROW_NUMBER() OVER (...)` window pushdown:
/// - Without downstream `Delete` subscribers/hooks/relations: executes a single SQL window `DELETE`
///   with zero `SELECT` round-trips.
/// - With downstream `Delete` subscribers: queries ONLY excess record IDs (`__rn > retain_latest`,
///   `LIMIT batch_size`) in SQL without pulling or sorting the full table in memory, then deletes
///   via `delete_in_tx` and propagates through `Scheduler::propagate_with_async_hooks`.
async fn Controller::delete_beyond_cap(
  self : Controller,
  sched : Scheduler,
  entity_name : String,
  partition_by : Array[String],
  retain_latest : Int32,
  order_by : Array[String],
  now_ms : Int64,
  batch_size : Int32,
  progress : RetentionProgress,
) -> Unit raise RuntimeError {
  let op_name = "maintain_entity_retention:" + entity_name
  if self.can_use_direct_window_cap_delete(sched, entity_name) {
    self
    .run_retention_batch_tx(op_name, async fn(tx, _) {
      self.storage.delete_beyond_cap_window_in_tx(
        @kernel.Cap::mint(),
        tx,
        entity_name,
        partition_by,
        retain_latest,
        order_by,
      ) catch {
        err => raise RuntimeError::Storage(err)
      }
    })
    .then(removed => progress.note(entity_name, removed))
    return
  }
  for ;; {
    let (fetched_count, deleted_count) = self.remove_batch(
      op_name,
      entity_name,
      progress,
      async fn(tx, events) raise RuntimeError {
        let excess_ids = self.storage.find_beyond_cap_ids_in_tx(
          tx,
          entity_name,
          partition_by,
          retain_latest,
          order_by,
          limit=Some(batch_size),
        ) catch {
          err => raise RuntimeError::Storage(err)
        }
        if excess_ids.length() == 0 {
          return (0, 0)
        }
        let batch_id_vals : Array[@driver.SqlValue] = []
        for rid in excess_ids {
          batch_id_vals.push(@driver.SqlValue::Text(rid))
        }
        let deleted = self.storage.delete_in_tx(
          @kernel.Cap::mint(),
          tx,
          entity_name,
          @storage.MatchExp::In("id", batch_id_vals),
          events,
        ) catch {
          err => raise RuntimeError::Storage(err)
        }
        sched.propagate_with_async_hooks(
          self.storage,
          tx,
          now_ms,
          events,
          self.hooks,
          self.async_hooks,
        )
        self.notify_before_commit_in_tx(@kernel.Cap::mint(), tx, events)
        (excess_ids.length(), deleted.length())
      },
    )
    if fetched_count < batch_size || deleted_count == 0 {
      break
    }
  }
}

///|
/// Cleans up expired `_InteractionEvent_` audit rows for a single interaction that declared
/// `EventPersistence::TransactionalAudit(retention_ttl_ms=Some(ttl_ms))`.
async fn Controller::delete_expired_audit_for_interaction(
  self : Controller,
  sched : Scheduler,
  event_entity_name : String,
  interaction_name : String,
  ttl_ms : Int64,
  now_ms : Int64,
  batch_size : Int32,
  progress : RetentionProgress,
) -> Unit raise RuntimeError {
  let cutoff = now_ms - ttl_ms
  let match_exp = @storage.MatchExp::And(
    @storage.MatchExp::Eq(
      "interaction_name",
      @driver.SqlValue::Text(interaction_name),
    ),
    @storage.MatchExp::Lte("created_at", @driver.SqlValue::Int(cutoff)),
  )
  let op_name = "maintain_audit_retention:" + interaction_name
  for ;; {
    let (found_count, deleted_count) = self.remove_batch(
      op_name,
      event_entity_name,
      progress,
      async fn(tx, events) raise RuntimeError {
        let expired = self.storage.find_in_tx(
          tx,
          event_entity_name,
          match_exp~,
          query=@storage.AttributeQuery::Fields(["id"]),
          limit=Some(batch_size),
        ) catch {
          err => raise RuntimeError::Storage(err)
        }
        if expired.length() == 0 {
          return (0, 0)
        }
        let id_vals : Array[@driver.SqlValue] = []
        for row in expired {
          match row.id() {
            Some(rid) => id_vals.push(@driver.SqlValue::Text(rid))
            None => ()
          }
        }
        if id_vals.length() == 0 {
          return (0, 0)
        }
        let deleted = self.storage.delete_in_tx(
          @kernel.Cap::mint(),
          tx,
          event_entity_name,
          @storage.MatchExp::In("id", id_vals),
          events,
        ) catch {
          err => raise RuntimeError::Storage(err)
        }
        sched.propagate_with_async_hooks(
          self.storage,
          tx,
          now_ms,
          events,
          self.hooks,
          self.async_hooks,
        )
        self.notify_before_commit_in_tx(@kernel.Cap::mint(), tx, events)
        (expired.length(), deleted.length())
      },
    )
    if found_count < batch_size || deleted_count == 0 {
      break
    }
  }
}

///|
fn merge_retention_entity_report(
  reports : Array[RetentionEntityReport],
  entity_name : String,
  removed : Int32,
) -> Unit {
  for i = 0; i < reports.length(); i = i + 1 {
    if reports[i].entity_name == entity_name {
      reports[i] = { entity_name, removed: reports[i].removed + removed, }
      return
    }
  }
  reports.push({ entity_name, removed, })
}

///|
/// Enforces declared `Entity.retention` policies (`Forever`, `Ttl`, `Cap` with optional `ttl`)
/// and `EventPersistence::TransactionalAudit(retention_ttl_ms=Some(...))` per-interaction audit
/// TTL policies in independent batched retryable transactions, propagating deletions through
/// `Scheduler::propagate` so downstream synchronous derived computations converge accurately.
///
/// Where a batch fails after others have committed, `RuntimeError::RetentionIncomplete` gives what
/// was removed beside the error. Any other error means that nothing was removed.
pub async fn Controller::maintain_entity_retention(
  self : Controller,
  now_ms~ : Int64? = None,
  entity_names~ : Array[String]? = None,
  batch_size~ : Int32? = None,
) -> RetentionReport raise RuntimeError {
  self.refuse_within("remove expired rows")
  let effective_now = match now_ms {
    Some(t) => t
    None => self.clock.now_ms()
  }
  let effective_batch_size = match batch_size {
    Some(b) => b
    None => self.config.retention_batch_size
  }
  if effective_batch_size <= 0 {
    raise RuntimeError::Storage(
      @storage.StorageError::InvalidQuery(
        "maintain_entity_retention batch_size must be positive",
      ),
    )
  }

  let filter_set : Map[String, Bool]? = match entity_names {
    None => None
    Some(names) => {
      let set : Map[String, Bool] = Map([])
      for name in names {
        if name.length() == 0 ||
          (
            self.schema.find_entity(name) is None &&
            name != @core.interaction_event_entity_name
          ) {
          raise sanitize_runtime_error(
            Storage(@storage.StorageError::UnknownEntity(name)),
            [],
          )
        }
        set.set(name, true)
      }
      Some(set)
    }
  }

  let progress : RetentionProgress = { entities: [], removed: 0, failures: [], }
  self.remove_expired_rows(
    filter_set, effective_now, effective_batch_size, progress,
  ) catch {
    err if progress.removed == 0 && progress.failures.is_empty() => raise err
    err =>
      raise RuntimeError::RetentionIncomplete(
        report=progress.report(),
        error=err,
      )
  }
  progress.report()
}

///|
async fn Controller::remove_expired_rows(
  self : Controller,
  filter_set : Map[String, Bool]?,
  now_ms : Int64,
  batch_size : Int32,
  progress : RetentionProgress,
) -> Unit raise RuntimeError {
  let sched = self.ensure_scheduler()
  for entity in self.schema.entities {
    match filter_set {
      Some(set) if !set.contains(entity.name) => continue
      _ => ()
    }
    // State-derived views are recomputed from their sources and never carry a
    // retention policy (`Schema::compile` rejects it). Event-folded entities are
    // authoritative state and are pruned exactly like fact entities.
    if self.schema.is_derived_entity(entity.name) &&
      !self.schema.is_event_folded_entity(entity.name) {
      continue
    }
    match entity.retention {
      None | Some(@core.EntityRetention::Forever) => continue
      Some(@core.EntityRetention::Ttl(ttl~, ..)) =>
        self.delete_expired_by_ttl(
          sched,
          entity.name,
          ttl,
          now_ms,
          batch_size,
          progress,
        )
      Some(
        @core.EntityRetention::Cap(
          partition_by~,
          retain_latest~,
          order_by~,
          ttl~,
        ),
      ) => {
        if ttl is Some(ttl) {
          self.delete_expired_by_ttl(
            sched,
            entity.name,
            ttl,
            now_ms,
            batch_size,
            progress,
          )
        }
        self.delete_beyond_cap(
          sched,
          entity.name,
          [..partition_by],
          retain_latest,
          [..order_by],
          now_ms,
          batch_size,
          progress,
        )
      }
    }
  }

  // Per-interaction TransactionalAudit TTL cleanup
  for ip in self.schema.plan().interaction_plans {
    guard ip.audit_retention_ttl_ms is Some(ttl_ms) else { continue }
    let event_entity_name = match
      self.schema.find_interaction(ip.interaction_name) {
      Some(interaction) => interaction.event_entity_name
      None => @core.interaction_event_entity_name
    }
    if filter_set is Some(set) && !set.contains(event_entity_name) {
      continue
    }
    self.delete_expired_audit_for_interaction(
      sched,
      event_entity_name,
      ip.interaction_name,
      ttl_ms,
      now_ms,
      batch_size,
      progress,
    )
  }
}
