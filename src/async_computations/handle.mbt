///|
fn lift_async_callback_error(
  comp_id : String,
  err : Error,
) -> @runtime.RuntimeError {
  match err {
    @runtime.RuntimeError::RequireSerializableRetry(reason~) =>
      @runtime.RuntimeError::RequireSerializableRetry(reason~)
    @runtime.RuntimeError::RetryableWriteConflict(reason~) =>
      @runtime.RuntimeError::RetryableWriteConflict(reason~)
    @runtime.RuntimeError::Driver(d) => @runtime.RuntimeError::Driver(d)
    @runtime.RuntimeError::Storage(s) => @runtime.RuntimeError::Storage(s)
    @runtime.RuntimeError::ComputationFailed(computation~, message~) =>
      @runtime.RuntimeError::ComputationFailed(computation~, message~)
    @runtime.RuntimeError::Unsupported(s) =>
      @runtime.RuntimeError::Unsupported(s)
    @storage.StorageError::Driver(d) => @runtime.RuntimeError::Driver(d)
    @storage.StorageError::UnknownEntity(e) =>
      @runtime.RuntimeError::Storage(@storage.StorageError::UnknownEntity(e))
    @storage.StorageError::UnknownProperty(entity~, property~) =>
      @runtime.RuntimeError::Storage(
        @storage.StorageError::UnknownProperty(entity~, property~),
      )
    @storage.StorageError::UnknownRelation(owner~, relation~) =>
      @runtime.RuntimeError::Storage(
        @storage.StorageError::UnknownRelation(owner~, relation~),
      )
    @storage.StorageError::RecordNotFound(entity~, id~) =>
      @runtime.RuntimeError::Storage(
        @storage.StorageError::RecordNotFound(entity~, id~),
      )
    @storage.StorageError::UniqueConstraintViolation(
      entity~,
      constraint~,
      violation_code~,
      message~,
    ) =>
      @runtime.RuntimeError::Storage(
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
      @runtime.RuntimeError::Storage(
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
      @runtime.RuntimeError::Storage(
        @storage.StorageError::CheckConstraintViolation(
          entity~,
          constraint~,
          violation_code~,
          message~,
        ),
      )
    @storage.StorageError::InvalidRecord(s) =>
      @runtime.RuntimeError::Storage(@storage.StorageError::InvalidRecord(s))
    @storage.StorageError::InvalidQuery(s) =>
      @runtime.RuntimeError::Storage(@storage.StorageError::InvalidQuery(s))
    @storage.StorageError::Unsupported(s) =>
      @runtime.RuntimeError::Storage(@storage.StorageError::Unsupported(s))
    @driver.DriverError::ConnectionFailed(s) =>
      @runtime.RuntimeError::Driver(@driver.DriverError::ConnectionFailed(s))
    @driver.DriverError::QueryFailed(sqlstate~, message~) =>
      @runtime.RuntimeError::Driver(
        @driver.DriverError::QueryFailed(sqlstate~, message~),
      )
    @driver.DriverError::UniqueViolation(constraint~, message~) =>
      @runtime.RuntimeError::Driver(
        @driver.DriverError::UniqueViolation(constraint~, message~),
      )
    @driver.DriverError::CheckViolation(constraint~, message~) =>
      @runtime.RuntimeError::Driver(
        @driver.DriverError::CheckViolation(constraint~, message~),
      )
    @driver.DriverError::ForeignKeyViolation(message~) =>
      @runtime.RuntimeError::Driver(
        @driver.DriverError::ForeignKeyViolation(message~),
      )
    @driver.DriverError::NotNullViolation(column~, message~) =>
      @runtime.RuntimeError::Driver(
        @driver.DriverError::NotNullViolation(column~, message~),
      )
    @driver.DriverError::RetryableConflict(sqlstate~, message~) =>
      @runtime.RuntimeError::Driver(
        @driver.DriverError::RetryableConflict(sqlstate~, message~),
      )
    @driver.DriverError::TransactionCapability(s) =>
      @runtime.RuntimeError::Driver(
        @driver.DriverError::TransactionCapability(s),
      )
    @driver.DriverError::Closed =>
      @runtime.RuntimeError::Driver(@driver.DriverError::Closed)
    @driver.DriverError::Unsupported(s) =>
      @runtime.RuntimeError::Driver(@driver.DriverError::Unsupported(s))
    other =>
      @runtime.RuntimeError::ComputationFailed(
        computation=comp_id,
        message=other.to_string(),
      )
  }
}

///|
/// Single authoritative writer replacing all records of a derived `Entity` inside `tx`.
async fn replace_entity_records_in_tx(
  ctx : @runtime.ComputationContext,
  entity_name : String,
  new_records : Array[Map[String, @driver.SqlValue]],
  emitted : Array[@storage.RecordMutationEvent],
) -> Unit raise @runtime.RuntimeError {
  let _ = ctx.storage.delete_in_tx(
    ctx.tx,
    entity_name,
    @storage.MatchExp::All,
    emitted,
  ) catch {
    err => raise @runtime.RuntimeError::Storage(err)
  }
  for rec_fields in new_records {
    let _ = ctx.storage.create_in_tx(ctx.tx, entity_name, rec_fields, emitted) catch {
      err => raise @runtime.RuntimeError::Storage(err)
    }
  }
}

///|
/// Single authoritative writer replacing all links of a derived `Relation` inside `tx`.
async fn replace_relation_links_in_tx(
  ctx : @runtime.ComputationContext,
  relation_name : String,
  new_links : Array[AsyncRelationLink],
  emitted : Array[@storage.RecordMutationEvent],
) -> Unit raise @runtime.RuntimeError {
  let existing = ctx.storage.find_relations_in_tx(ctx.tx, relation_name) catch {
    err => raise @runtime.RuntimeError::Storage(err)
  }
  let seen_pairs : Map[String, Bool] = Map([])
  for row in existing {
    match (row.get("source_id"), row.get("target_id")) {
      (Some(@driver.SqlValue::Text(sid)), Some(@driver.SqlValue::Text(tid))) => {
        let pair_key = sid + "\u{0001}" + tid
        if !seen_pairs.contains(pair_key) {
          seen_pairs.set(pair_key, true)
          let _ = ctx.storage.delete_relation_in_tx(
            ctx.tx,
            relation_name,
            sid,
            tid,
            emitted,
          ) catch {
            err => raise @runtime.RuntimeError::Storage(err)
          }
        }
      }
      _ => ()
    }
  }
  for link in new_links {
    let _ = ctx.storage.create_relation_in_tx(
      ctx.tx,
      relation_name,
      link.source_id,
      link.target_id,
      emitted,
      properties=link.properties,
    ) catch {
      err => raise @runtime.RuntimeError::Storage(err)
    }
  }
}

///|
/// Applies an `AsyncReturnApplyResult` directly into storage inside `tx`, collecting all
/// resulting `RecordMutationEvent`s into `emitted` for downstream propagation.
async fn apply_return_result_in_tx(
  ctx : @runtime.ComputationContext,
  target : @runtime.ComputationTarget,
  host_id : String?,
  result : AsyncReturnApplyResult,
  emitted : Array[@storage.RecordMutationEvent],
) -> Unit raise @runtime.RuntimeError {
  match result {
    AsyncReturnApplyResult::NoOp => ()
    AsyncReturnApplyResult::Mutations(muts) =>
      for m in muts {
        emitted.push(m)
      }
    AsyncReturnApplyResult::EntityRecords(records) =>
      match target {
        @runtime.ComputationTarget::Entity(entity_name) =>
          replace_entity_records_in_tx(ctx, entity_name, records, emitted)
        _ =>
          raise @runtime.RuntimeError::Unsupported(
            "AsyncReturnApplyResult::EntityRecords is only valid for Entity targets",
          )
      }
    AsyncReturnApplyResult::RelationLinks(links) =>
      match target {
        @runtime.ComputationTarget::Relation(rel_name) =>
          replace_relation_links_in_tx(ctx, rel_name, links, emitted)
        _ =>
          raise @runtime.RuntimeError::Unsupported(
            "AsyncReturnApplyResult::RelationLinks is only valid for Relation targets",
          )
      }
    AsyncReturnApplyResult::Value(new_val) =>
      match target {
        @runtime.ComputationTarget::Global(key) => {
          let old_val = ctx.storage.get_global_value_in_tx(ctx.tx, key) catch {
            err => raise @runtime.RuntimeError::Storage(err)
          }
          if old_val != Some(new_val) {
            ctx.storage.set_global_value_in_tx(ctx.tx, key, new_val) catch {
              err => raise @runtime.RuntimeError::Storage(err)
            }
            let new_fields : Map[String, @driver.SqlValue] = Map([])
            new_fields.set("key", @driver.SqlValue::Text(key))
            new_fields.set("value", new_val)
            let old_rec = match old_val {
              Some(ov) => {
                let ofields : Map[String, @driver.SqlValue] = Map([])
                ofields.set("key", @driver.SqlValue::Text(key))
                ofields.set("value", ov)
                Some(@storage.Record::new(fields=ofields))
              }
              None => None
            }
            let kind = match old_val {
              None => @core.MutationEventKind::Create
              Some(_) => @core.MutationEventKind::Update
            }
            emitted.push(
              @storage.RecordMutationEvent::new(
                kind~,
                record_name=@runtime.real_dictionary_table_name,
                record_id=key,
                record=Some(@storage.Record::new(fields=new_fields)),
                old_record=old_rec,
                changed_keys=["value"],
              ),
            )
          }
        }
        @runtime.ComputationTarget::Property(entity~, property~) =>
          match host_id {
            Some(rid) =>
              if ctx.storage.table_map.is_relation_or_relation_view(entity) {
                let existing = ctx.storage.find_relation_by_id_in_tx(
                  ctx.tx,
                  entity,
                  rid,
                ) catch {
                  err => raise @runtime.RuntimeError::Storage(err)
                }
                match existing {
                  None => ()
                  Some(rec) =>
                    if rec.get(property) != Some(new_val) {
                      let patch : Map[String, @driver.SqlValue] = Map([])
                      patch.set(property, new_val)
                      let _ = ctx.storage.update_relation_by_id_in_tx(
                        ctx.tx,
                        entity,
                        rid,
                        patch,
                        emitted,
                      ) catch {
                        err => raise @runtime.RuntimeError::Storage(err)
                      }
                    }
                }
              } else {
                let existing = ctx.storage.find_one_in_tx(
                  ctx.tx,
                  entity,
                  @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
                ) catch {
                  err => raise @runtime.RuntimeError::Storage(err)
                }
                match existing {
                  None => ()
                  Some(rec) =>
                    if rec.get(property) != Some(new_val) {
                      let patch : Map[String, @driver.SqlValue] = Map([])
                      patch.set(property, new_val)
                      let _ = ctx.storage.update_in_tx(
                        ctx.tx,
                        entity,
                        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
                        patch,
                        emitted,
                      ) catch {
                        err => raise @runtime.RuntimeError::Storage(err)
                      }
                    }
                }
              }
            None => ()
          }
        @runtime.ComputationTarget::Properties(..)
        | @runtime.ComputationTarget::Entity(_)
        | @runtime.ComputationTarget::Relation(_) =>
          raise @runtime.RuntimeError::Unsupported(
            "AsyncReturnApplyResult::Value is only valid for Global or Property targets",
          )
      }
  }
}

///|
/// Converts an `AsyncComputeOutcome` returned inside `Scheduler::propagate` into a
/// `@runtime.ComputationOutput`, executing `Resolved` short-circuit and `SyncEntityRecords` /
/// `SyncRelationLinks` atomically inside `ctx.tx`.
async fn execute_compute_outcome_in_tx(
  def : AsyncComputationDef,
  ctx : @runtime.ComputationContext,
  host_id : String?,
  outcome : AsyncComputeOutcome,
) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
  match outcome {
    AsyncComputeOutcome::Skip => @runtime.ComputationOutput::Skip
    AsyncComputeOutcome::SyncValue(v) => @runtime.ComputationOutput::Value(v)
    AsyncComputeOutcome::SyncMutations(muts) =>
      @runtime.ComputationOutput::Mutations(muts)
    AsyncComputeOutcome::SyncEntityRecords(records) => {
      let emitted : Array[@storage.RecordMutationEvent] = []
      apply_return_result_in_tx(
        ctx,
        def.target,
        host_id,
        AsyncReturnApplyResult::EntityRecords(records),
        emitted,
      )
      @runtime.ComputationOutput::Mutations(emitted)
    }
    AsyncComputeOutcome::SyncRelationLinks(links) => {
      let emitted : Array[@storage.RecordMutationEvent] = []
      apply_return_result_in_tx(
        ctx,
        def.target,
        host_id,
        AsyncReturnApplyResult::RelationLinks(links),
        emitted,
      )
      @runtime.ComputationOutput::Mutations(emitted)
    }
    AsyncComputeOutcome::Resolved(result~, args~) => {
      let rctx : AsyncReturnContext = {
        comp_ctx: ctx,
        isolation: @driver.IsolationLevel::ReadCommitted,
        attempt: 1,
        host_id,
      }
      let applied = (def.async_return)(rctx, Some(result), args) catch {
        err => raise lift_async_callback_error(def.id, err)
      }
      match applied {
        AsyncReturnApplyResult::Value(v) => @runtime.ComputationOutput::Value(v)
        AsyncReturnApplyResult::EntityRecords(records) => {
          let emitted : Array[@storage.RecordMutationEvent] = []
          apply_return_result_in_tx(
            ctx,
            def.target,
            host_id,
            AsyncReturnApplyResult::EntityRecords(records),
            emitted,
          )
          @runtime.ComputationOutput::Mutations(emitted)
        }
        AsyncReturnApplyResult::RelationLinks(links) => {
          let emitted : Array[@storage.RecordMutationEvent] = []
          apply_return_result_in_tx(
            ctx,
            def.target,
            host_id,
            AsyncReturnApplyResult::RelationLinks(links),
            emitted,
          )
          @runtime.ComputationOutput::Mutations(emitted)
        }
        AsyncReturnApplyResult::Mutations(muts) =>
          @runtime.ComputationOutput::Mutations(muts)
        AsyncReturnApplyResult::NoOp =>
          // Emitting empty Mutations still triggers `on_sync_output_produced` so
          // pending/success tasks for this context are invalidated on Resolved short-circuit.
          @runtime.ComputationOutput::Mutations([])
      }
    }
    AsyncComputeOutcome::Async(args~, freshness_key~) => {
      let resolved_fk = resolve_freshness_key(
        def.target,
        def.config,
        host_id,
        args,
        freshness_key,
      )
      let envelope = encode_async_schedule_envelope(args, resolved_fk)
      @runtime.ComputationOutput::AsyncScheduled(envelope)
    }
  }
}

///|
/// Immutable `@runtime.ComputationHandle` adapter bridging an `AsyncComputationDef`
/// into `Scheduler`. Holds zero back-references to `Controller` or `AsyncComputationEngine`
/// (strictly cycle-free under Perceus RC).
pub struct AsyncComputationHandle {
  priv def : AsyncComputationDef
}

///|
pub fn AsyncComputationHandle::new(
  def : AsyncComputationDef,
) -> AsyncComputationHandle {
  { def, }
}

///|
pub impl @runtime.ComputationHandle for AsyncComputationHandle with fn id(self) {
  self.def.id
}

///|
pub impl @runtime.ComputationHandle for AsyncComputationHandle with fn target(
  self,
) {
  self.def.target
}

///|
pub impl @runtime.ComputationHandle for AsyncComputationHandle with fn kind(
  _self,
) {
  @runtime.ComputationKind::DataBased
}

///|
pub impl @runtime.ComputationHandle for AsyncComputationHandle with fn data_dep_sources(
  self,
) {
  self.def.data_dep_sources.copy()
}

///|
pub impl @runtime.ComputationHandle for AsyncComputationHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
pub impl @runtime.ComputationHandle for AsyncComputationHandle with fn plan_incremental(
  self,
  event,
) {
  match self.def.target {
    @runtime.ComputationTarget::Property(entity~, property~) => {
      if event.kind == @core.MutationEventKind::Delete &&
        event.record_name == entity {
        return @runtime.IncrementalPlan::Skip("host record deleted")
      }
      if event.kind == @core.MutationEventKind::Update {
        if event.changed_keys.length() == 0 {
          return @runtime.IncrementalPlan::Skip("no changed properties")
        }
        if event.record_name == entity {
          let mut only_self_prop = true
          for k in event.changed_keys {
            if k != property {
              only_self_prop = false
              break
            }
          }
          if only_self_prop {
            return @runtime.IncrementalPlan::Skip(
              "self target property update ignored",
            )
          }
        }
      }
    }
    _ =>
      if event.kind == @core.MutationEventKind::Update &&
        event.changed_keys.length() == 0 {
        return @runtime.IncrementalPlan::Skip("no changed properties")
      }
  }
  if event.kind == @core.MutationEventKind::Update {
    match self.def.watched_properties.get(event.record_name) {
      Some(watched) if watched.length() > 0 => {
        let mut matched = false
        for k in event.changed_keys {
          if watched.contains(k) {
            matched = true
            break
          }
        }
        if !matched {
          return @runtime.IncrementalPlan::Skip(
            "watched dependency properties unchanged",
          )
        }
      }
      _ => ()
    }
  }
  @runtime.IncrementalPlan::FullRecompute("async computation trigger")
}

///|
pub impl @runtime.ComputationHandle for AsyncComputationHandle with fn resolve_target_ids(
  self,
  ctx,
  event,
) {
  match self.def.resolve_target_ids {
    Some(resolver) =>
      resolver(ctx, event) catch {
        err => raise lift_async_callback_error(self.def.id, err)
      }
    None =>
      match self.def.target {
        @runtime.ComputationTarget::Property(entity~, ..) =>
          if event.record_name == entity {
            if event.record_id.length() > 0 {
              [event.record_id]
            } else {
              []
            }
          } else {
            let rows = if ctx.storage.table_map.is_relation_or_relation_view(
                entity,
              ) {
              ctx.storage.find_relations_in_tx(ctx.tx, entity) catch {
                err => raise @runtime.RuntimeError::Storage(err)
              }
            } else {
              ctx.storage.find_in_tx(ctx.tx, entity) catch {
                err => raise @runtime.RuntimeError::Storage(err)
              }
            }
            let ids : Array[String] = []
            for row in rows {
              match row.id() {
                Some(rid) => ids.push(rid)
                None => ()
              }
            }
            ids
          }
        _ => []
      }
  }
}

///|
pub impl @runtime.ComputationHandle for AsyncComputationHandle with fn compute_full(
  self,
  ctx,
  host_id,
) {
  let outcome = (self.def.compute)(ctx, host_id) catch {
    err => raise lift_async_callback_error(self.def.id, err)
  }
  execute_compute_outcome_in_tx(self.def, ctx, host_id, outcome)
}

///|
pub impl @runtime.ComputationHandle for AsyncComputationHandle with fn compute_incremental(
  self,
  ctx,
  _event,
  host_id,
  _last_value,
) {
  let outcome = (self.def.compute)(ctx, host_id) catch {
    err => raise lift_async_callback_error(self.def.id, err)
  }
  execute_compute_outcome_in_tx(self.def, ctx, host_id, outcome)
}

///|
pub impl @runtime.ComputationHandle for AsyncComputationHandle with fn apply_event(
  _self,
  _ctx,
  _event,
  _host_id,
  _current_value,
) {
  @runtime.ComputationOutput::Skip
}
