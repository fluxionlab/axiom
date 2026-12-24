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
    @runtime.RuntimeError::UndeclaredComputationSource(
      computation~,
      source~,
      remedy~,
    ) =>
      @runtime.RuntimeError::UndeclaredComputationSource(
        computation~,
        source~,
        remedy~,
      )
    @runtime.RuntimeError::KeeperMissing(computation~, work~) =>
      @runtime.RuntimeError::KeeperMissing(computation~, work~)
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
    @driver.DriverError::ConnectionBusy(s) =>
      @runtime.RuntimeError::Driver(@driver.DriverError::ConnectionBusy(s))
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
        @runtime.ComputationTarget::Property(..)
        | @runtime.ComputationTarget::Properties(..) => {
          guard target.host_columns() is Some((record, [column])) else {
            raise @runtime.RuntimeError::Unsupported(
              "AsyncReturnApplyResult::Value is not valid for a target of several columns: write them through the context and return Mutations",
            )
          }
          guard host_id is Some(rid) else { return }
          let row = if ctx
            .table_map(@kernel.Cap::mint())
            .is_relation_or_relation_view(record) {
            ctx.find_relation_by_id(record, rid)
          } else {
            ctx.find_one(
              record,
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
            )
          }
          // The value that deletes the row is written whatever the column holds.
          if row is Some(row) &&
            (
              row.get(column) != Some(new_val) ||
              (
                column == @core.hard_deletion_property_name &&
                @runtime.is_hard_deletion_truthy(new_val)
              )
            ) {
            ctx.update_owned_property(record, rid, column, new_val, [])
          }
        }
        @runtime.ComputationTarget::Entity(_)
        | @runtime.ComputationTarget::Relation(_) =>
          raise @runtime.RuntimeError::Unsupported(
            "AsyncReturnApplyResult::Value is not valid for Entity or Relation targets",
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
/// (strictly cycle-free under Perceus RC).
pub struct AsyncComputationHandle {
  priv def : AsyncComputationDef
  /// Those of the definition, or, where it names none, those its binding declares.
  priv sources : ReadOnlyArray[String]
  /// The declaration the sources are of, when the definition names none.
  priv declared : (@core.ComputationSpec, @storage.EntityToTableMap)?
}

///|
/// The handle of `def` for a controller of `schema`, whose binding on the target of `def` says what
/// the computation depends on when `def` does not. Raises `RuntimeError::Unsupported` when
/// neither says it: `def` leaves its sources out and the binding declares events only, which an
/// asynchronous computation does not follow.
pub fn AsyncComputationHandle::new(
  def : AsyncComputationDef,
  schema : @core.Schema,
) -> AsyncComputationHandle raise @runtime.RuntimeError {
  let (sources, declared) = effective_data_dep_sources(def, schema)
  { def, sources, declared, }
}

///|
fn effective_data_dep_sources(
  def : AsyncComputationDef,
  schema : @core.Schema,
) -> (
  ReadOnlyArray[String],
  (@core.ComputationSpec, @storage.EntityToTableMap)?,
) raise @runtime.RuntimeError {
  if def.data_dep_sources is Some(named) {
    return (named, None)
  }
  let key = def.target.source_key()
  guard schema
    .resolved_bindings()
    .iter()
    .find_first(binding => {
      binding.spec.async_config() is Some(_) &&
      binding.target.canonical_key() == key
    })
    is Some(binding) else {
    // Every use of such a definition is refused (`pin_refusal`).
    return ([], None)
  }
  let table_map = @storage.EntityToTableMap::from_schema(schema)
  match
    @runtime.declared_data_dep_sources(
      @runtime.ComputationTarget::of_binding_target(binding.target),
      binding.spec,
      Some(table_map),
    ) {
    Some(declared) =>
      (ReadOnlyArray::from_array(declared), Some((binding.spec, table_map)))
    None =>
      raise @runtime.RuntimeError::Unsupported(
        "asynchronous computation '" +
        def.id +
        "' leaves out data_dep_sources, and its binding on '" +
        key +
        "' declares events only: name in the definition what a change of runs it again",
      )
  }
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
  [..self.sources]
}

///|
pub impl @runtime.ComputationHandle for AsyncComputationHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
pub impl @runtime.ComputationHandle for AsyncComputationHandle with fn interactions_heard(
  self,
  event_entity,
) {
  guard self.declared is Some((spec, table_map)) else { return None }
  @runtime.declared_interactions_heard(
    self.def.target,
    spec,
    Some(table_map),
    event_entity,
  )
}

///|
pub impl @runtime.ComputationHandle for AsyncComputationHandle with fn needs_keeper(
  _self,
) {
  Some(AsyncTasks)
}

///|
pub impl @runtime.ComputationHandle for AsyncComputationHandle with fn plan_incremental(
  self,
  event,
) {
  match self.def.target.host_columns() {
    Some((entity, columns)) => {
      if event.kind == @core.MutationEventKind::Delete &&
        event.record_name == entity {
        return @runtime.IncrementalPlan::Skip("host record deleted")
      }
      if event.kind == @core.MutationEventKind::Update {
        if event.changed_keys.length() == 0 {
          return @runtime.IncrementalPlan::Skip("no changed properties")
        }
        if event.record_name == entity {
          if event.changed_keys.all(k => columns.contains(k)) {
            return @runtime.IncrementalPlan::Skip(
              "self target property update ignored",
            )
          }
        }
      }
    }
    None =>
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
      match self.def.target.host_columns() {
        Some((entity, _)) =>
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
        None => []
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
