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
    // The callback asked for the write itself: the refusal names that write.
    @runtime.RuntimeError::DerivedFieldWriteForbidden(entity~, field~) =>
      @runtime.RuntimeError::DerivedFieldWriteForbidden(entity~, field~)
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
    @storage.StorageError::OlderInternalState(key~, message~) =>
      @runtime.RuntimeError::Storage(
        @storage.StorageError::OlderInternalState(key~, message~),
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
) -> Unit raise @runtime.RuntimeError {
  let emitted : Array[@storage.RecordMutationEvent] = []
  let _ = ctx.delete_owned_entity(entity_name, @storage.MatchExp::All, emitted)
  for rec_fields in new_records {
    let _ = ctx.create_owned_entity(entity_name, rec_fields, emitted)
  }
}

///|
/// Single authoritative writer replacing all links of a derived `Relation` inside `tx`.
async fn replace_relation_links_in_tx(
  ctx : @runtime.ComputationContext,
  relation_name : String,
  new_links : Array[AsyncRelationLink],
) -> Unit raise @runtime.RuntimeError {
  let emitted : Array[@storage.RecordMutationEvent] = []
  let existing = ctx.find_relations(relation_name)
  let seen_pairs : Map[String, Bool] = Map([])
  for row in existing {
    match (row.get("source_id"), row.get("target_id")) {
      (Some(@driver.SqlValue::Text(sid)), Some(@driver.SqlValue::Text(tid))) => {
        let pair_key = sid + "\u{0001}" + tid
        if !seen_pairs.contains(pair_key) {
          seen_pairs.set(pair_key, true)
          let _ = ctx.delete_owned_relation(relation_name, sid, tid, emitted)
        }
      }
      _ => ()
    }
  }
  for link in new_links {
    let _ = ctx.create_owned_relation(
      relation_name,
      link.source_id,
      link.target_id,
      emitted,
      properties=link.properties,
    )
  }
}

///|
/// What `result` is at the moment the definition returns it: the definition can
/// keep the arrays and the maps, but from here on it cannot change what is asked
/// about and written.
fn AsyncReturnApplyResult::settled(
  self : AsyncReturnApplyResult,
) -> AsyncReturnApplyResult {
  match self {
    EntityRecords(records) => EntityRecords(records.map(fn(r) { r.copy() }))
    RelationLinks(links) =>
      RelationLinks(
        links.map(fn(link) {
          {
            source_id: link.source_id,
            target_id: link.target_id,
            properties: link.properties.copy(),
          }
        }),
      )
    Value(_) | Mutations | NoOp => self
  }
}

///|
/// Applies an `AsyncReturnApplyResult` directly into storage inside `tx`. Everything is
/// written through `ctx`, which records the events. Rows and links with a column that
/// `computation`, the one that returned `result`, may not write are its own failure; a
/// value goes to `target` itself, which is always its own.
async fn apply_return_result_in_tx(
  computation : String,
  ctx : @runtime.ComputationContext,
  target : @runtime.ComputationTarget,
  host_id : String?,
  result : AsyncReturnApplyResult,
) -> Unit raise @runtime.RuntimeError {
  match result.settled() {
    AsyncReturnApplyResult::NoOp | AsyncReturnApplyResult::Mutations => ()
    AsyncReturnApplyResult::EntityRecords(records) =>
      match target {
        @runtime.ComputationTarget::Entity(entity_name) =>
          replace_entity_records_in_tx(ctx, entity_name, records) catch {
            err => raise @runtime.output_write_error(computation, err)
          }
        _ =>
          raise @runtime.RuntimeError::Unsupported(
            "AsyncReturnApplyResult::EntityRecords is only valid for Entity targets",
          )
      }
    AsyncReturnApplyResult::RelationLinks(links) =>
      match target {
        @runtime.ComputationTarget::Relation(rel_name) =>
          replace_relation_links_in_tx(ctx, rel_name, links) catch {
            err => raise @runtime.output_write_error(computation, err)
          }
        _ =>
          raise @runtime.RuntimeError::Unsupported(
            "AsyncReturnApplyResult::RelationLinks is only valid for Relation targets",
          )
      }
    AsyncReturnApplyResult::Value(new_val) =>
      match target {
        @runtime.ComputationTarget::Global(key) =>
          ctx.set_owned_global_value(key, new_val)
        @runtime.ComputationTarget::Property(entity~, property~) =>
          match host_id {
            Some(rid) =>
              if ctx
                .table_map(@kernel.Cap::mint())
                .is_relation_or_relation_view(entity) {
                let existing = ctx.find_relation_by_id(entity, rid)
                match existing {
                  None => ()
                  Some(rec) =>
                    if rec.get(property) != Some(new_val) {
                      ctx.update_owned_property(
                        entity,
                        rid,
                        property,
                        new_val,
                        [],
                      )
                    }
                }
              } else {
                let existing = ctx.find_one(
                  entity,
                  @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
                )
                match existing {
                  None => ()
                  Some(rec) =>
                    if rec.get(property) != Some(new_val) {
                      ctx.update_owned_property(
                        entity,
                        rid,
                        property,
                        new_val,
                        [],
                      )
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
/// Calls a function of the definition `id` with `ctx` lent to it; its failure becomes one of
/// that computation.
async fn[T] lend_to_definition(
  ctx : @runtime.ComputationContext,
  id : String,
  function : String,
  call : async (@runtime.ComputationContext) -> T,
) -> T raise @runtime.RuntimeError {
  ctx.lend(@kernel.Cap::mint(), "callback", id + "." + function, async fn(
    lent,
  ) raise @runtime.RuntimeError {
    call(lent) catch {
      err => raise lift_async_callback_error(id, err)
    }
  })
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
    AsyncComputeOutcome::SyncMutations => @runtime.ComputationOutput::Mutations
    AsyncComputeOutcome::SyncEntityRecords(records) => {
      apply_return_result_in_tx(
        def.id,
        ctx,
        def.target,
        host_id,
        AsyncReturnApplyResult::EntityRecords(records),
      )
      @runtime.ComputationOutput::Mutations
    }
    AsyncComputeOutcome::SyncRelationLinks(links) => {
      apply_return_result_in_tx(
        def.id,
        ctx,
        def.target,
        host_id,
        AsyncReturnApplyResult::RelationLinks(links),
      )
      @runtime.ComputationOutput::Mutations
    }
    AsyncComputeOutcome::Resolved(result~, args~) => {
      let applied = lend_to_definition(ctx, def.id, "async_return", comp_ctx => {
        let rctx : AsyncReturnContext = {
          comp_ctx,
          isolation: @driver.IsolationLevel::ReadCommitted,
          attempt: 1,
          host_id,
        }
        (def.async_return)(rctx, Some(result), args)
      })
      match applied {
        AsyncReturnApplyResult::Value(v) => @runtime.ComputationOutput::Value(v)
        AsyncReturnApplyResult::EntityRecords(_)
        | AsyncReturnApplyResult::RelationLinks(_) => {
          apply_return_result_in_tx(def.id, ctx, def.target, host_id, applied)
          @runtime.ComputationOutput::Mutations
        }
        AsyncReturnApplyResult::Mutations | AsyncReturnApplyResult::NoOp =>
          // `Mutations` still triggers `on_sync_output_produced`, so pending/success tasks
          // for this context are invalidated on a `Resolved` short-circuit that is a no-op.
          @runtime.ComputationOutput::Mutations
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
/// (strictly cycle-free under Perceus RC). Its target is its own: the array of a
/// target of several columns is copied when it comes in and when it goes out, since
/// whoever holds the registry of a controller can ask the handles in it.
pub struct AsyncComputationHandle {
  priv def : AsyncComputationDef
}

///|
pub fn AsyncComputationHandle::new(
  def : AsyncComputationDef,
) -> AsyncComputationHandle {
  { def: { ..def, target: def.target.owned_copy(), }, }
}

///|
pub impl @runtime.ComputationHandle for AsyncComputationHandle with fn id(self) {
  self.def.id
}

///|
pub impl @runtime.ComputationHandle for AsyncComputationHandle with fn target(
  self,
) {
  self.def.target.owned_copy()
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
      lend_to_definition(ctx, self.def.id, "resolve_target_ids", lent => {
        resolver(lent, event)
      })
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
            let rows = if ctx
              .table_map(@kernel.Cap::mint())
              .is_relation_or_relation_view(entity) {
              ctx.find_relations(entity)
            } else {
              ctx.find_records(entity)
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
  let outcome = lend_to_definition(ctx, self.def.id, "compute", lent => {
    (self.def.compute)(lent, host_id)
  })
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
  let outcome = lend_to_definition(ctx, self.def.id, "compute", lent => {
    (self.def.compute)(lent, host_id)
  })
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
