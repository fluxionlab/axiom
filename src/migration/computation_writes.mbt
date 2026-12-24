///|
/// The computation `manifest` describes, as the binding of `schema` declares
/// it. What a rebuild writes for the computation, and under whose name it keeps
/// state, is decided against this value and not against what a handle reports.
fn rebuilt_computation_owner(
  schema : @core.Schema,
  manifest : ComputationManifest,
) -> @runtime.ComputationOwner raise MigrationError {
  for binding in schema.resolved_bindings() {
    if binding.computation_id() == manifest.id {
      return @runtime.ComputationOwner::of_binding(binding)
    }
  }
  raise MigrationError::UnrebuildableComputation(
    data_context=manifest.data_context,
    computation_id=manifest.id,
    reason="No computation binding of the schema has the id '" +
      manifest.id +
      "'",
  )
}

///|
/// Applies `authorize_computation_write` to a write the migration makes for
/// `owner`: for what the computation returned, for what a handler of the
/// operator returned in its place, for a mapping of its states, or because the
/// migration computes its output itself. A refusal is the failure of the
/// computation.
fn authorize_rebuild_write(
  storage : @storage.ERStorage,
  owner : @runtime.ComputationOwner,
  request : @runtime.ComputationWriteRequest,
) -> Unit raise MigrationError {
  @runtime.authorize_computation_write(
    @kernel.Cap::mint(),
    schema=storage.schema,
    table_map=storage.table_map(@kernel.Cap::mint()),
    owner=Some(owner),
    request~,
  ) catch {
    err =>
      raise MigrationError::Runtime(@runtime.output_write_error(owner.id, err))
  }
}

///|
/// Writes `patch` for `owner` into the row `id` of `record`, an entity or a
/// relation, as the scheduler does with a patch it is given: a patch that sets
/// `_isDeleted_` deletes the row, any other changes the columns whose value
/// differs. Every column or entry a rebuild gives a value of its own goes
/// through here or through `write_migration_scalar_value_in_tx`.
async fn write_computation_columns_in_tx(
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  owner : @runtime.ComputationOwner,
  record : String,
  id : String,
  patch : Map[String, @driver.SqlValue],
  emitted_out : Array[@storage.RecordMutationEvent],
) -> Unit raise MigrationError {
  authorize_rebuild_write(
    storage,
    owner,
    RecordColumns(record~, columns=patch.keys().collect()),
  )
  let cap = @kernel.Cap::mint()
  let is_relation = storage
    .table_map(@kernel.Cap::mint())
    .is_relation_or_relation_view(record)
  let by_id = @storage.MatchExp::Eq("id", @driver.SqlValue::Text(id))
  let found = try {
    if is_relation {
      storage.find_relation_by_id_in_tx(tx, record, id)
    } else {
      storage.find_one_in_tx(tx, record, by_id)
    }
  } catch {
    err => raise MigrationError::Storage(err)
  }
  guard found is Some(row) else { return }
  let patch = patch.copy()
  let deletes = @runtime.settle_deletion(storage, record, patch) catch {
    err => raise MigrationError::Runtime(err)
  }
  if deletes {
    if !is_relation {
      let _ = storage.delete_in_tx(cap, tx, record, by_id, emitted_out) catch {
        err => raise MigrationError::Storage(err)
      }
    } else if row.get("source_id") is Some(Text(source_id)) &&
      row.get("target_id") is Some(Text(target_id)) {
      let _ = storage.delete_relation_in_tx(
        cap, tx, record, source_id, target_id, emitted_out,
      ) catch {
        err => raise MigrationError::Storage(err)
      }
    }
    return
  }
  let changed : Map[String, @driver.SqlValue] = Map([])
  for column, value in patch {
    refuse_value_of_other_kind(storage.table_map(cap), record, column, value)
    if row.get(column) != Some(value) {
      changed[column] = value
    }
  }
  if changed.is_empty() {
    return
  }
  if is_relation {
    let _ = storage.update_relation_by_id_in_tx(
      cap, tx, record, id, changed, emitted_out,
    ) catch {
      err => raise MigrationError::Storage(err)
    }
  } else {
    let _ = storage.update_in_tx(cap, tx, record, by_id, changed, emitted_out) catch {
      err => raise MigrationError::Storage(err)
    }
  }
}

///|
/// Deletes every row of the entity, or every link of the relation, that `owner`
/// computes. Nothing for a computation of another target.
async fn delete_computation_rows_in_tx(
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  owner : @runtime.ComputationOwner,
  emitted_out : Array[@storage.RecordMutationEvent],
) -> Unit raise MigrationError {
  match owner.target {
    Entity(entity) => {
      authorize_rebuild_write(storage, owner, EntityRows(entity~, columns=[]))
      let _ = storage.delete_in_tx(
        @kernel.Cap::mint(),
        tx,
        entity,
        @storage.MatchExp::All,
        emitted_out,
      ) catch {
        err => raise MigrationError::Storage(err)
      }
    }
    Relation(relation) => {
      authorize_rebuild_write(
        storage,
        owner,
        RelationLinks(relation~, columns=[]),
      )
      let links = storage.find_relations_in_tx(tx, relation) catch {
        err => raise MigrationError::Storage(err)
      }
      for link in links {
        guard link.get("source_id") is Some(Text(source_id)) &&
          link.get("target_id") is Some(Text(target_id)) else {
          continue
        }
        let _ = storage.delete_relation_in_tx(
          @kernel.Cap::mint(),
          tx,
          relation,
          source_id,
          target_id,
          emitted_out,
        ) catch {
          err => raise MigrationError::Storage(err)
        }
      }
    }
    Global(_) | Property(..) | Properties(..) => ()
  }
}
