///|
/// Whether the version `self` describes has no computation of the id of `c` on
/// the target of `c`. State and timers are of an id together with a target: a
/// computation the version before lacks starts without any, and one the version
/// after lacks leaves none. The one definition of which computations follow
/// another and not themselves.
fn MigrationManifest::lacks(
  self : MigrationManifest,
  c : ComputationManifest,
) -> Bool {
  self.computations
  .iter()
  .all(same => same.id != c.id || same.data_context != c.data_context)
}

///|
/// The kinds of state kept under the id of a computation. The counters of a
/// sequence are not among them: they are kept under its name, and a sequence
/// goes on counting wherever it is declared.
///
/// Every kind has an arm, which says whether it is one of them and which kind
/// comes next, and there is no arm for the rest: a new kind does not compile
/// until it is given its place here. One left out would be read by the next
/// computation of the same id as its own.
fn computation_state_families() -> Array[@storage.InternalStateFamily] {
  let kept : Array[@storage.InternalStateFamily] = []
  let mut current : @storage.InternalStateFamily? = Some(JoinItem)
  while current is Some(family) {
    let (by_id, next) : (Bool, @storage.InternalStateFamily?) = match family {
      JoinItem => (true, Some(Sum))
      Sum => (true, Some(Average))
      Average => (true, Some(BooleanCounters))
      BooleanCounters => (true, Some(RealTime))
      RealTime => (true, Some(StateMachine))
      StateMachine => (true, Some(Extremum))
      Extremum => (true, Some(ProjectionKey))
      ProjectionKey => (true, Some(ProjectionSource))
      ProjectionSource => (true, Some(TransformSource))
      TransformSource => (true, Some(TransformIndex))
      TransformIndex => (true, Some(SequenceCounter))
      SequenceCounter => (false, Some(Application))
      Application => (true, None)
    }
    if by_id {
      kept.push(family)
    }
    current = next
  }
  kept
}

///|
/// Clears what computations of `previous` left under their ids and what a
/// computation of `next` on another target would take for its own: the state
/// under the ids `next` has on a target anew, and the timers that wait, also
/// under the ids `next` has no more. To be done once in a migration, before
/// anything is rebuilt.
async fn clear_leavings_of_earlier_targets_in_tx(
  controller : @runtime.Controller,
  tx : &@driver.TransactionConn,
  previous : MigrationManifest,
  next : MigrationManifest,
  catalog : DatabaseCatalog,
) -> Unit raise MigrationError {
  let storage = controller.storage(@kernel.Cap::mint())
  let moved = next.computations.filter(c => previous.lacks(c))
  for c in moved {
    clear_computation_state_in_tx(
      storage,
      tx,
      rebuilt_computation_owner(controller.schema, c),
      computation_state_families(),
    )
  }
  let gone = previous.computations.filter(c => next.lacks(c))
  let ids : Array[String] = []
  for c in [..moved, ..gone] {
    if !ids.contains(c.id) {
      ids.push(c.id)
    }
  }
  clear_waiting_timers_in_tx(tx, catalog, ids)
}

///|
/// Deletes the timers set by the computations `ids` that have yet to fire, also
/// those a worker has leased: a lease that ends without an outcome is taken up
/// again. What has fired or was given up stays, as a record of the past. Timers
/// under the older key format, which the engine refuses to run beside, are not
/// touched.
async fn clear_waiting_timers_in_tx(
  tx : &@driver.TransactionConn,
  catalog : DatabaseCatalog,
  ids : Array[String],
) -> Unit raise MigrationError {
  let table = @async_computations.scheduled_trigger_table_name
  // The table is there once something that sets triggers has been set up.
  if !catalog.tables.contains(table) {
    return
  }
  let d = tx.dialect()
  let column = name => d.quote_identifier(name)
  let waiting = [@async_computations.ScheduledTriggerStatus::Pending, Leased]
    .map(status => "'" + status.to_db_string() + "'")
    .join(", ")
  // A declared trigger may have the name of a computation, but no such key.
  let sql = "DELETE FROM \{column(table)} WHERE \{column("spec_name")} = \{d.placeholder(1)} AND \{column("status")} IN (\{waiting}) AND NOT (\{@storage.not_computation_timer_sql(column("trigger_key"))})"
  for id in ids {
    let _ = tx.execute(sql, [Text(id)]) catch {
      err => raise MigrationError::Driver(err)
    }
  }
}

///|
/// Clears the state of the given kinds that is kept under the id of `owner`.
async fn clear_computation_state_in_tx(
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  owner : @runtime.ComputationOwner,
  families : Array[@storage.InternalStateFamily],
) -> Unit raise MigrationError {
  for family in families {
    authorize_rebuild_write(storage, owner, InternalState(family~))
  }
  storage.clear_internal_state_in_tx(
    @kernel.Cap::mint(),
    tx,
    owner.id,
    families,
  ) catch {
    err => raise MigrationError::Storage(err)
  }
}

///|
/// The rows or links an earlier computation of a record made, by the account it
/// kept of them.
priv enum EarlierRows {
  Rows(Array[String])
  /// The two ends of each link.
  Links(Array[(String, String)])
}

///|
/// The computations in `rebuild_plan` that make the rows of their record anew
/// and have no account of those there are, each with the earlier one on that
/// record. A computation has an account if it kept one under the same id. When
/// the identity of the record changes, all its rows go and none is asked for.
fn replaced_computations(
  table_map : @storage.EntityToTableMap,
  previous : MigrationManifest,
  next : MigrationManifest,
  rebuild_plan : Array[ComputationRebuildItem],
) -> Array[(ComputationManifest, ComputationManifest)] {
  let new_identity = entities_of_new_identity(table_map, previous, next)
  let out : Array[(ComputationManifest, ComputationManifest)] = []
  for c in next.computations {
    if keeps_account_of_rows(c) &&
      rebuild_plan
      .iter()
      .any(item => item.computation_id == c.id && item.rebuild_output) &&
      !(c.target_kind == "entity" &&
      new_identity.contains(table_map.resolve_base_entity_name(c.target_record))) &&
      previous.computations
      .iter()
      .find_first(p => p.data_context == c.data_context)
      is Some(earlier) &&
      !(earlier.id == c.id && keeps_account_of_rows(earlier)) {
      out.push((c, earlier))
    }
  }
  out
}

///|
/// The rows each of `replaced_computations` finds made by the one it replaces,
/// by target. They are read from the state of the earlier computation, so
/// before any is cleared. Without an account of them no row can be told from
/// one an application wrote: if there is any, the rebuild does not go on.
async fn rows_of_replaced_computations_in_tx(
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  replaced : Array[(ComputationManifest, ComputationManifest)],
) -> Map[String, EarlierRows] raise MigrationError {
  let out : Map[String, EarlierRows] = Map([])
  for pair in replaced {
    let (c, earlier) = pair
    if keeps_account_of_rows(earlier) &&
      read_account_of_rows_in_tx(tx, earlier) is Some(rows) {
      out[c.data_context] = rows
      continue
    }
    let has_rows = try {
      if c.target_kind == "entity" {
        storage.find_one_in_tx(tx, c.target_record, All) is Some(_)
      } else {
        !storage.find_relations_in_tx(tx, c.target_record).is_empty()
      }
    } catch {
      err => raise MigrationError::Storage(err)
    }
    if has_rows {
      raise MigrationError::UnrebuildableComputation(
        data_context=c.data_context,
        computation_id=c.id,
        reason="'" +
          c.id +
          "' is to make the rows of '" +
          c.data_context +
          "' anew, and the computation '" +
          earlier.id +
          "' kept no account of those it made there, so that they cannot be told from others. Remove '" +
          earlier.id +
          "' in a migration of its own; the takeover by '" +
          c.id +
          "' then asks what becomes of the rows.",
      )
    }
  }
  out
}

///|
/// Refuses, before a migration run begins, what
/// `rows_of_replaced_computations_in_tx` refuses in it.
async fn require_account_of_replaced_rows(
  controller : @runtime.Controller,
  previous : MigrationManifest,
  next : MigrationManifest,
  rebuild_plan : Array[ComputationRebuildItem],
) -> Unit raise MigrationError {
  let cap = @kernel.Cap::mint()
  let replaced = replaced_computations(
    controller.storage(cap).table_map(@kernel.Cap::mint()),
    previous,
    next,
    rebuild_plan,
  )
  if replaced.is_empty() {
    return
  }
  with_migration_tx(
    controller.driver(cap),
    @driver.IsolationLevel::ReadCommitted,
    "pre-run",
    async fn(tx) -> Unit {
      let _ = rows_of_replaced_computations_in_tx(
        controller.storage(cap),
        tx,
        replaced,
      )
    },
  )
}

///|
/// Whether `c` keeps under its id which rows it made: of the computations of
/// whole records only a Transform of data does, unless a worker makes them. It
/// is also the only one whose rows a migration makes anew by itself.
fn keeps_account_of_rows(c : ComputationManifest) -> Bool {
  c.computation_type == "Transform" &&
  !c.is_event_based &&
  !c.is_async &&
  c.target_kind is ("entity" | "relation")
}

///|
/// The entries `TransformHandle` keeps for each source, of the Transform `c`;
/// `None` for what is not in their format.
async fn read_account_of_rows_in_tx(
  tx : &@driver.TransactionConn,
  c : ComputationManifest,
) -> EarlierRows? raise MigrationError {
  let d = tx.dialect()
  let key = d.quote_identifier("key")
  let of_transform = match d {
    Postgres => "starts_with(\{key}, \{d.placeholder(1)})"
    Sqlite => "instr(\{key}, \{d.placeholder(1)}) = 1"
  }
  let stored = tx.query(
    "SELECT \{d.quote_identifier("value_text")} FROM \{d.quote_identifier("_RealDictionary_")} WHERE \{of_transform}",
    [Text(@storage.internal_state_namespace(TransformSource, c.id))],
  ) catch {
    err => raise MigrationError::Driver(err)
  }
  let rows : Array[String] = []
  let links : Array[(String, String)] = []
  for entry_row in stored {
    guard entry_row.get("value_text") is Some(Text(raw)) else { continue }
    let account = @text.parse_json(raw) catch { _ => return None }
    guard account is Array(entries) else { return None }
    for entry in entries {
      match (c.target_kind, entry) {
        ("entity", { "id": String(id), .. }) => rows.push(id)
        (
          "relation",
          { "source_id": String(source_id), "target_id": String(target_id), .. },
        ) => links.push((source_id, target_id))
        _ => return None
      }
    }
  }
  Some(if c.target_kind == "entity" { Rows(rows) } else { Links(links) })
}

///|
/// Deletes the rows of the record of `owner` that the computation it replaces
/// made.
async fn delete_rows_of_replaced_computation_in_tx(
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  owner : @runtime.ComputationOwner,
  earlier : EarlierRows,
  emitted_out : Array[@storage.RecordMutationEvent],
) -> Unit raise MigrationError {
  let cap = @kernel.Cap::mint()
  let record = owner.target.record_name()
  match earlier {
    Rows(ids) => {
      authorize_rebuild_write(
        storage,
        owner,
        EntityRows(entity=record, columns=[]),
      )
      for id in ids {
        let by_id = @storage.MatchExp::Eq("id", Text(id))
        let _ = storage.delete_in_tx(cap, tx, record, by_id, emitted_out) catch {
          err => raise MigrationError::Storage(err)
        }
      }
    }
    Links(links) => {
      authorize_rebuild_write(
        storage,
        owner,
        RelationLinks(relation=record, columns=[]),
      )
      for link in links {
        let (source_id, target_id) = link
        let _ = storage.delete_relation_in_tx(
          cap, tx, record, source_id, target_id, emitted_out,
        ) catch {
          err => raise MigrationError::Storage(err)
        }
      }
    }
  }
}
