///|
priv struct AsyncComputationEntry {
  def : AsyncComputationDef
  task_table_name : String
}

///|
/// The tables of every controller the engine was attached to, keyed as
/// `other_table_names` keys them. Grows only. The driver-only methods, which
/// get no schema, check against these; `bound` is false until the first
/// `attach`.
priv struct BoundTables {
  names : Map[String, String]
  mut bound : Bool
}

///|
/// What `attach` registers with a controller as its
/// `@runtime.AsyncTaskLifecycleHook`: the engine together with that
/// controller's tables. The hooks get only a transaction, so the tables of the
/// database a hook's statements land in are the ones fixed here, when the
/// controller and the engine are bound. Not visible outside the package: the
/// engine itself is no lifecycle hook, so it cannot be registered with a
/// controller except through `attach`.
priv struct ControllerBoundHook {
  engine : AsyncComputationEngine
  tables : Map[String, String]
}

///|
/// Cross-transaction asynchronous computation task queue engine.
/// Owns task table DDL, transactional task scheduling/invalidation/detachment via
/// the `@runtime.AsyncTaskLifecycleHook` that `attach` registers for each
/// controller, and transactional `handle_async_return` delivery.
/// Holds zero back-references to `@runtime.Controller` (strictly acyclic for Perceus RC).
pub struct AsyncComputationEngine {
  priv entries : Array[AsyncComputationEntry]
  priv index_by_id : Map[String, Int32]
  priv table_owners : Map[String, String]
  priv property_entries_by_host : Map[String, Array[Int32]]
  priv bound : BoundTables
}

///|
/// Creates an empty `AsyncComputationEngine`.
pub fn AsyncComputationEngine::new() -> AsyncComputationEngine {
  {
    entries: [],
    index_by_id: Map([]),
    table_owners: Map([]),
    property_entries_by_host: Map([]),
    bound: { names: Map([]), bound: false, },
  }
}

///|
/// Registers an `AsyncComputationDef` with this engine, resolving and validating
/// uniqueness of its computation ID and dedicated SQL task table name.
pub fn AsyncComputationEngine::register(
  self : AsyncComputationEngine,
  def : AsyncComputationDef,
) -> Unit raise AsyncError {
  // The engine keeps its own copy of the target: the definition's value stays
  // with the application and must not change what the engine later scopes
  // writes to.
  let def = { ..def, target: def.target.owned_copy(), }
  if def.id.length() == 0 {
    raise AsyncError::InvalidConfiguration(
      "async computation id must not be empty",
    )
  }
  if self.index_by_id.contains(def.id) {
    raise AsyncError::DuplicateComputation(def.id)
  }
  let task_table_name = resolve_task_table_name(def.target, def.config)
  match self.table_owners.get(task_table_name) {
    Some(existing_id) =>
      raise AsyncError::InvalidConfiguration(
        "async task table '" +
        task_table_name +
        "' is already claimed by computation '" +
        existing_id +
        "'",
      )
    None => ()
  }
  let idx = self.entries.length()
  self.entries.push({ def, task_table_name, })
  self.index_by_id.set(def.id, idx)
  self.table_owners.set(task_table_name, def.id)
  match def.target {
    @runtime.ComputationTarget::Property(entity~, ..) =>
      match self.property_entries_by_host.get(entity) {
        Some(list) => list.push(idx)
        None => self.property_entries_by_host.set(entity, [idx])
      }
    _ => ()
  }
}

///|
/// Attaches this engine to `controller`: registers, as the controller's
/// `@runtime.AsyncTaskLifecycleHook`, the engine bound to `controller`'s tables
/// (the only way the engine's lifecycle hooks reach a controller) and offers an immutable `AsyncComputationHandle`
/// adapter for every registered async computation definition through
/// `@runtime.Controller::register_declared_computation`, so `setup` fails unless
/// the schema declares an asynchronous computation binding on each definition's
/// target.
///
/// Before registering anything it raises `AsyncError::InvalidConfiguration` when
/// a definition's task table name is also the physical name of an entity's
/// table, a relation's join table or a framework table of `controller`'s schema:
/// the engine's statements on its task table would otherwise act on that table.
/// Nothing is registered and no DDL has run when it raises. A definition
/// registered later is checked against the tables of the database each
/// statement lands in before the engine executes it on that definition's task
/// table, whichever path reaches it (`admission_refusal`): the lifecycle hooks
/// registered here check against `controller`'s tables.
pub fn AsyncComputationEngine::attach(
  self : AsyncComputationEngine,
  controller : @runtime.Controller,
) -> Unit raise AsyncError {
  let tables = controller_tables(controller)
  self.admit_all(Some(tables))
  controller.register_async_hook(ControllerBoundHook::{ engine: self, tables, })
  for key, description in tables {
    if !self.bound.names.contains(key) {
      self.bound.names.set(key, description)
    }
  }
  self.bound.bound = true
  for entry in self.entries {
    controller.register_declared_computation(
      AsyncComputationHandle::new(entry.def),
    )
  }
}

///|
/// The tables of `controller`'s database other than task tables
/// (`other_table_names` of its schema's table map).
fn controller_tables(controller : @runtime.Controller) -> Map[String, String] {
  other_table_names(@storage.EntityToTableMap::from_schema(controller.schema))
}

///|
/// The one rule every statement of the engine on a task table goes through:
/// before `entry`'s task table is touched, it must be distinct from every table
/// in `tables`, the tables of the database the statement lands in
/// (`task_table_collision`'s rule). Each path that executes such a statement
/// obtains its entry through `admit`, `admitted_entry`, `admit_all` or
/// `admit_for_hook`, which call this, with the tables of that database: the
/// controller's for the methods that take one, the bound controller's for the
/// lifecycle hooks (`ControllerBoundHook`), and those of every controller the
/// engine was attached to for the driver-only methods. `tables` is `None` when
/// there is no such schema (a driver-only method on an engine never attached),
/// and the task table is then refused, because nothing tells which other tables
/// the database holds. Returns why the task table must not be used; `None`
/// admits it.
fn admission_refusal(
  entry : AsyncComputationEntry,
  tables : Map[String, String]?,
) -> String? {
  let subject = "async task table '" +
    entry.task_table_name +
    "' of computation '" +
    entry.def.id +
    "'"
  match tables {
    None =>
      Some(
        subject +
        " is not used: the engine has not been attached to a controller, so it does not know the database's other tables",
      )
    Some(names) =>
      collision_with_tables(names, entry.task_table_name).map(fn(other) {
        subject + " is also the physical name of " + other
      })
  }
}

///|
/// `admission_refusal` as `AsyncError::InvalidConfiguration`.
fn admit(
  entry : AsyncComputationEntry,
  tables : Map[String, String]?,
) -> Unit raise AsyncError {
  match admission_refusal(entry, tables) {
    Some(message) => raise AsyncError::InvalidConfiguration(message)
    None => ()
  }
}

///|
/// `admit` for every registered definition, before any statement.
fn AsyncComputationEngine::admit_all(
  self : AsyncComputationEngine,
  tables : Map[String, String]?,
) -> Unit raise AsyncError {
  for entry in self.entries {
    admit(entry, tables)
  }
}

///|
/// `admission_refusal` inside a controller lifecycle hook, as
/// `@runtime.RuntimeError::Unsupported`.
fn admit_for_hook(
  entry : AsyncComputationEntry,
  tables : Map[String, String],
) -> Unit raise @runtime.RuntimeError {
  match admission_refusal(entry, Some(tables)) {
    Some(message) => raise @runtime.RuntimeError::Unsupported(message)
    None => ()
  }
}

///|
/// The tables the driver-only methods check against: those of every
/// controller the engine was attached to, `None` before the first `attach`.
fn AsyncComputationEngine::bound_tables(
  self : AsyncComputationEngine,
) -> Map[String, String]? {
  if self.bound.bound {
    Some(self.bound.names)
  } else {
    None
  }
}

///|
fn AsyncComputationEngine::require_entry(
  self : AsyncComputationEngine,
  computation_id : String,
) -> AsyncComputationEntry raise AsyncError {
  match self.index_by_id.get(computation_id) {
    Some(idx) => self.entries[idx]
    None => raise AsyncError::UnknownComputation(computation_id)
  }
}

///|
/// The entry of `computation_id`, admitted (`admit`) against `tables` for a
/// statement on its task table.
fn AsyncComputationEngine::admitted_entry(
  self : AsyncComputationEngine,
  computation_id : String,
  tables : Map[String, String]?,
) -> AsyncComputationEntry raise AsyncError {
  let entry = self.require_entry(computation_id)
  admit(entry, tables)
  entry
}

///|
/// Returns the dedicated physical SQL task table name for `computation_id`.
pub fn AsyncComputationEngine::task_table_name(
  self : AsyncComputationEngine,
  computation_id : String,
) -> String raise AsyncError {
  self.require_entry(computation_id).task_table_name
}

///|
/// Returns all registered computation IDs in registration order.
pub fn AsyncComputationEngine::registered_computation_ids(
  self : AsyncComputationEngine,
) -> Array[String] {
  self.entries.map(fn(e) { e.def.id })
}

///|
async fn invalidate_unapplied_in_tx(
  tx : &@driver.TransactionConn,
  entry : AsyncComputationEntry,
  scope : AsyncInvalidationScope,
) -> Int64 raise @runtime.RuntimeError {
  let d = tx.dialect()
  let qtable = d.quote_identifier(entry.task_table_name)
  let qstatus = d.quote_identifier("status")
  match (scope, entry.def.target) {
    (
      AsyncInvalidationScope::PropertyHost(host_id),
      @runtime.ComputationTarget::Property(..),
    ) => {
      if host_id.length() == 0 {
        return 0L
      }
      let sql = "DELETE FROM " +
        qtable +
        " WHERE " +
        d.quote_identifier("host_record_id") +
        " = " +
        d.placeholder(1) +
        " AND " +
        qstatus +
        " IN ('pending', 'success')"
      let res = tx.execute(sql, [@driver.SqlValue::Text(host_id)]) catch {
        err => raise @runtime.RuntimeError::Driver(err)
      }
      res.rows_affected
    }
    _ => {
      let sql = "DELETE FROM " +
        qtable +
        " WHERE " +
        qstatus +
        " IN ('pending', 'success')"
      let res = tx.execute(sql, []) catch {
        err => raise @runtime.RuntimeError::Driver(err)
      }
      res.rows_affected
    }
  }
}

///|
async fn insert_pending_task_in_tx(
  tx : &@driver.TransactionConn,
  entry : AsyncComputationEntry,
  host_id : String?,
  args : Json,
  freshness_key : String,
) -> Int64 raise @runtime.RuntimeError {
  let d = tx.dialect()
  let qtable = d.quote_identifier(entry.task_table_name)
  let args_text = args.stringify()
  match entry.def.target {
    @runtime.ComputationTarget::Property(..)
    | @runtime.ComputationTarget::Properties(..) => {
      // 1:1 host link displacement: detach any previously linked task for this host
      // before linking the newly scheduled task.
      match host_id {
        Some(rid) if rid.length() > 0 => {
          let detach_sql = "UPDATE " +
            qtable +
            " SET " +
            d.quote_identifier("host_record_id") +
            " = NULL WHERE " +
            d.quote_identifier("host_record_id") +
            " = " +
            d.placeholder(1)
          let _ = tx.execute(detach_sql, [@driver.SqlValue::Text(rid)]) catch {
            err => raise @runtime.RuntimeError::Driver(err)
          }
        }
        _ => ()
      }
      let host_val = match host_id {
        Some(rid) if rid.length() > 0 => @driver.SqlValue::Text(rid)
        _ => @driver.SqlValue::Null
      }
      let ins_sql = "INSERT INTO " +
        qtable +
        " (" +
        d.quote_identifier("status") +
        ", " +
        d.quote_identifier("args") +
        ", " +
        d.quote_identifier("result") +
        ", " +
        d.quote_identifier("freshness_key") +
        ", " +
        d.quote_identifier("host_record_id") +
        ") VALUES (" +
        d.placeholder(1) +
        ", " +
        d.placeholder(2) +
        ", NULL, " +
        d.placeholder(3) +
        ", " +
        d.placeholder(4) +
        ") RETURNING " +
        d.quote_identifier("id")
      let rows = tx.query(ins_sql, [
        @driver.SqlValue::Text(AsyncTaskStatus::Pending.to_db_string()),
        @driver.SqlValue::Text(args_text),
        @driver.SqlValue::Text(freshness_key),
        host_val,
      ]) catch {
        err => raise @runtime.RuntimeError::Driver(err)
      }
      if rows.length() == 0 {
        raise @runtime.RuntimeError::ComputationFailed(
          computation=entry.def.id,
          message="INSERT async task returned no id row",
        )
      }
      match rows[0].get("id") {
        Some(@driver.SqlValue::Int(id)) => id
        _ =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=entry.def.id,
            message="INSERT async task returned non-integer id",
          )
      }
    }
    @runtime.ComputationTarget::Global(ctx_name)
    | @runtime.ComputationTarget::Entity(ctx_name)
    | @runtime.ComputationTarget::Relation(ctx_name) => {
      let ctx_col = scope_context_column_name(entry.def.target)
      let ins_sql = "INSERT INTO " +
        qtable +
        " (" +
        d.quote_identifier("status") +
        ", " +
        d.quote_identifier("args") +
        ", " +
        d.quote_identifier("result") +
        ", " +
        d.quote_identifier("freshness_key") +
        ", " +
        d.quote_identifier(ctx_col) +
        ") VALUES (" +
        d.placeholder(1) +
        ", " +
        d.placeholder(2) +
        ", NULL, " +
        d.placeholder(3) +
        ", " +
        d.placeholder(4) +
        ") RETURNING " +
        d.quote_identifier("id")
      let rows = tx.query(ins_sql, [
        @driver.SqlValue::Text(AsyncTaskStatus::Pending.to_db_string()),
        @driver.SqlValue::Text(args_text),
        @driver.SqlValue::Text(freshness_key),
        @driver.SqlValue::Text(ctx_name),
      ]) catch {
        err => raise @runtime.RuntimeError::Driver(err)
      }
      if rows.length() == 0 {
        raise @runtime.RuntimeError::ComputationFailed(
          computation=entry.def.id,
          message="INSERT async task returned no id row",
        )
      }
      match rows[0].get("id") {
        Some(@driver.SqlValue::Int(id)) => id
        _ =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=entry.def.id,
            message="INSERT async task returned non-integer id",
          )
      }
    }
  }
}

///|
async fn detach_host_tasks_on_delete_in_tx(
  tx : &@driver.TransactionConn,
  entry : AsyncComputationEntry,
  host_record_id : String,
) -> Unit raise @runtime.RuntimeError {
  let d = tx.dialect()
  let qtable = d.quote_identifier(entry.task_table_name)
  let qhost = d.quote_identifier("host_record_id")
  match entry.def.config.orphan_policy {
    @core.OrphanTaskPolicy::DeleteOnHostDelete => {
      let del_sql = "DELETE FROM " +
        qtable +
        " WHERE " +
        qhost +
        " = " +
        d.placeholder(1) +
        " AND " +
        d.quote_identifier("status") +
        " IN ('pending', 'success')"
      let _ = tx.execute(del_sql, [@driver.SqlValue::Text(host_record_id)]) catch {
        err => raise @runtime.RuntimeError::Driver(err)
      }
      let upd_sql = "UPDATE " +
        qtable +
        " SET " +
        qhost +
        " = NULL WHERE " +
        qhost +
        " = " +
        d.placeholder(1)
      let _ = tx.execute(upd_sql, [@driver.SqlValue::Text(host_record_id)]) catch {
        err => raise @runtime.RuntimeError::Driver(err)
      }
    }
    @core.OrphanTaskPolicy::ParkOrphanedRecord => {
      let upd_sql = "UPDATE " +
        qtable +
        " SET " +
        qhost +
        " = NULL WHERE " +
        qhost +
        " = " +
        d.placeholder(1)
      let _ = tx.execute(upd_sql, [@driver.SqlValue::Text(host_record_id)]) catch {
        err => raise @runtime.RuntimeError::Driver(err)
      }
    }
  }
}

///|
impl @runtime.AsyncTaskLifecycleHook for ControllerBoundHook with fn on_setup(
  hook,
  storage,
  driver,
) {
  let self = hook.engine
  for entry in self.entries {
    admit_for_hook(entry, hook.tables)
  }
  for entry in self.entries {
    setup_async_task_table(
      storage.schema_dialect,
      driver,
      entry.def.target,
      entry.task_table_name,
    )
  }
}

///|
impl @runtime.AsyncTaskLifecycleHook for ControllerBoundHook with fn should_skip_setup_init(
  hook,
  computation_id,
  _target,
) {
  let self = hook.engine
  match self.index_by_id.get(computation_id) {
    Some(idx) => self.entries[idx].def.skip_setup_init
    None => false
  }
}

///|
impl @runtime.AsyncTaskLifecycleHook for ControllerBoundHook with fn on_sync_output_produced(
  hook,
  tx,
  computation_id,
  _target,
  host_id,
) {
  let self = hook.engine
  match self.index_by_id.get(computation_id) {
    None => ()
    Some(idx) => {
      let entry = self.entries[idx]
      admit_for_hook(entry, hook.tables)
      let scope = match entry.def.target {
        @runtime.ComputationTarget::Property(..)
        | @runtime.ComputationTarget::Properties(..) =>
          match host_id {
            Some(rid) => AsyncInvalidationScope::PropertyHost(rid)
            None => return
          }
        @runtime.ComputationTarget::Global(_)
        | @runtime.ComputationTarget::Entity(_)
        | @runtime.ComputationTarget::Relation(_) => AsyncInvalidationScope::All
      }
      let _ = invalidate_unapplied_in_tx(tx, entry, scope)
    }
  }
}

///|
impl @runtime.AsyncTaskLifecycleHook for ControllerBoundHook with fn on_async_scheduled(
  hook,
  tx,
  computation_id,
  _target,
  host_id,
  payload,
) {
  let self = hook.engine
  match self.index_by_id.get(computation_id) {
    None => ()
    Some(idx) => {
      let entry = self.entries[idx]
      admit_for_hook(entry, hook.tables)
      let (args, freshness_key) = decode_async_schedule_envelope(
        payload,
        entry.def.target,
        entry.def.config,
        host_id,
      )
      let _ = insert_pending_task_in_tx(tx, entry, host_id, args, freshness_key)
    }
  }
}

///|
impl @runtime.AsyncTaskLifecycleHook for ControllerBoundHook with fn on_mutations_propagated(
  hook,
  tx,
  events,
) {
  let self = hook.engine
  let seen : Map[String, Bool] = Map([])
  for ev in events {
    if ev.kind != @core.MutationEventKind::Delete || ev.record_id.length() == 0 {
      continue
    }
    let pair_key = ev.record_name + "\u{0001}" + ev.record_id
    if seen.contains(pair_key) {
      continue
    }
    seen.set(pair_key, true)
    match self.property_entries_by_host.get(ev.record_name) {
      Some(entry_indices) => {
        for idx in entry_indices {
          admit_for_hook(self.entries[idx], hook.tables)
        }
        for idx in entry_indices {
          detach_host_tasks_on_delete_in_tx(tx, self.entries[idx], ev.record_id)
        }
      }
      None => ()
    }
  }
}

///|
fn build_select_task_columns(
  d : @driver.Dialect,
  target : @runtime.ComputationTarget,
) -> String {
  d.quote_identifier("id") +
  ", " +
  d.quote_identifier("status") +
  ", " +
  d.quote_identifier("args") +
  ", " +
  d.quote_identifier("result") +
  ", " +
  d.quote_identifier("freshness_key") +
  ", " +
  d.quote_identifier(scope_context_column_name(target))
}

///|
/// Lists all persisted task rows for `computation_id` ordered deterministically by `id ASC`.
pub async fn AsyncComputationEngine::list_tasks(
  self : AsyncComputationEngine,
  driver : &@driver.DatabaseDriver,
  computation_id : String,
) -> Array[AsyncTaskRecord] raise AsyncError {
  let entry = self.admitted_entry(computation_id, self.bound_tables())
  let d = driver.dialect()
  let sql = "SELECT " +
    build_select_task_columns(d, entry.def.target) +
    " FROM " +
    d.quote_identifier(entry.task_table_name) +
    " ORDER BY " +
    d.quote_identifier("id") +
    " ASC"
  let rows = driver.query(sql, []) catch {
    err => raise AsyncError::Driver(err)
  }
  let out : Array[AsyncTaskRecord] = []
  for row in rows {
    let task = decode_async_task_row(entry.def.target, row) catch {
      err => raise AsyncError::Storage(err)
    }
    out.push(task)
  }
  out
}

///|
/// Loads a single persisted task row by numeric `task_id` for `computation_id`.
pub async fn AsyncComputationEngine::find_task(
  self : AsyncComputationEngine,
  driver : &@driver.DatabaseDriver,
  computation_id : String,
  task_id : Int64,
) -> AsyncTaskRecord? raise AsyncError {
  let entry = self.admitted_entry(computation_id, self.bound_tables())
  let d = driver.dialect()
  let sql = "SELECT " +
    build_select_task_columns(d, entry.def.target) +
    " FROM " +
    d.quote_identifier(entry.task_table_name) +
    " WHERE " +
    d.quote_identifier("id") +
    " = " +
    d.placeholder(1)
  let rows = driver.query(sql, [@driver.SqlValue::Int(task_id)]) catch {
    err => raise AsyncError::Driver(err)
  }
  if rows.length() == 0 {
    return None
  }
  let task = decode_async_task_row(entry.def.target, rows[0]) catch {
    err => raise AsyncError::Storage(err)
  }
  Some(task)
}

///|
/// Simulates an external worker completing a task by blind-writing `result` and `status = 'success'`
/// by numeric `task_id`. Returns `rows_affected` (`0L` when the task was physically invalidated).
pub async fn AsyncComputationEngine::complete_task_as_worker(
  self : AsyncComputationEngine,
  driver : &@driver.DatabaseDriver,
  computation_id : String,
  task_id : Int64,
  result : Json,
) -> Int64 raise AsyncError {
  let entry = self.admitted_entry(computation_id, self.bound_tables())
  let d = driver.dialect()
  let sql = "UPDATE " +
    d.quote_identifier(entry.task_table_name) +
    " SET " +
    d.quote_identifier("result") +
    " = " +
    d.placeholder(1) +
    ", " +
    d.quote_identifier("status") +
    " = " +
    d.placeholder(2) +
    " WHERE " +
    d.quote_identifier("id") +
    " = " +
    d.placeholder(3)
  let res = driver.execute(sql, [
    @driver.SqlValue::Text(result.stringify()),
    @driver.SqlValue::Text(AsyncTaskStatus::Success.to_db_string()),
    @driver.SqlValue::Int(task_id),
  ]) catch {
    err => raise AsyncError::Driver(err)
  }
  res.rows_affected
}

///|
/// Explicitly invalidates (physically deletes) all unapplied (`pending`/`success`) tasks
/// for `computation_id` within `scope` inside a retryable framework transaction.
pub async fn AsyncComputationEngine::invalidate_unapplied_tasks(
  self : AsyncComputationEngine,
  controller : @runtime.Controller,
  computation_id : String,
  scope : AsyncInvalidationScope,
  options~ : @runtime.DispatchOptions = @runtime.DispatchOptions::default(),
) -> Int64 raise AsyncError {
  let entry = self.admitted_entry(
    computation_id,
    Some(controller_tables(controller)),
  )
  let (removed, _attempts, _iso) = controller.run_in_retryable_framework_transaction(
    @kernel.Cap::mint(),
    "invalidateAsyncTasks:" + entry.task_table_name,
    async fn(tx, _iso, _attempt) {
      invalidate_unapplied_in_tx(tx, entry, scope)
    },
    options~,
  ) catch {
    err => raise AsyncError::Runtime(err)
  }
  removed
}

///|
async fn mark_task_status_in_tx(
  tx : &@driver.TransactionConn,
  task_table_name : String,
  task_id : Int64,
  status : AsyncTaskStatus,
) -> Unit raise @runtime.RuntimeError {
  let d = tx.dialect()
  let sql = "UPDATE " +
    d.quote_identifier(task_table_name) +
    " SET " +
    d.quote_identifier("status") +
    " = " +
    d.placeholder(1) +
    " WHERE " +
    d.quote_identifier("id") +
    " = " +
    d.placeholder(2)
  let _ = tx.execute(sql, [
    @driver.SqlValue::Text(status.to_db_string()),
    @driver.SqlValue::Int(task_id),
  ]) catch {
    err => raise @runtime.RuntimeError::Driver(err)
  }
}

///|
/// Delivers a persisted async task inside an independent retryable framework transaction
/// following the 7-step freshness, locking, orphan guard, and downstream propagation protocol:
/// 1. Pre-read `freshness_key`; missing -> `Skipped(MissingTask)`.
/// 2. On drivers supporting `FOR UPDATE` (PostgreSQL), lock all surviving rows in the same
///    `freshness_key` partition in `ORDER BY id ASC FOR UPDATE` order (deadlock-free serialization).
/// 3. Re-read target task under lock; missing -> `MissingTask`; terminal -> `AlreadyHandled`.
/// 4. For `Property` scope, verify `host_record_id` is linked and the host record still exists;
///    otherwise mark `skipped` and return `Skipped(OrphanedRecord)`.
/// 5. Check table-global partition freshness (`MAX(id)` across all surviving rows for `freshness_key`,
///    including terminal and orphan rows); non-latest -> mark `skipped` and return `Skipped(StaleTask)`.
/// 6. If status != `Success` (still `Pending`) -> no-op, return `Skipped(TaskNotSuccess)`.
/// 7. Invoke `async_return`, write result to target scope, propagate downstream via `Scheduler`,
///    mark task `applied` prior to `before_commit`, invoke `before_commit`, commit, and notify `after_commit`.
///
/// Before any of this, raises `AsyncError::InvalidConfiguration` when the schema
/// declares no asynchronous computation binding on the definition's target.
pub async fn AsyncComputationEngine::handle_async_return(
  self : AsyncComputationEngine,
  controller : @runtime.Controller,
  computation_id : String,
  task_id : Int64,
  options~ : @runtime.DispatchOptions = @runtime.DispatchOptions::default(),
) -> AsyncReturnOutcome raise AsyncError {
  let entry = self.admitted_entry(
    computation_id,
    Some(controller_tables(controller)),
  )
  // The result is applied under this definition's target. An engine can be
  // asked to apply a result without ever having been attached, so the target is
  // checked against the schema here as well.
  let target_key = entry.def.target.source_key()
  if !@runtime.schema_declares_async_computation_on(
      controller.schema,
      target_key,
    ) {
    raise AsyncError::InvalidConfiguration(
      "async computation '" +
      computation_id +
      "' targets '" +
      target_key +
      "' but the schema declares no asynchronous computation binding on it",
    )
  }
  let use_for_update = controller.capabilities().supports_for_update
  let op_name = "asyncReturn:" + entry.task_table_name
  let ((outcome, emitted), _attempts, _iso) : (
    (AsyncReturnOutcome, Array[@storage.RecordMutationEvent]),
    Int32,
    @driver.IsolationLevel,
  ) = controller.run_in_retryable_framework_transaction(
    @kernel.Cap::mint(),
    op_name,
    async fn(tx, isolation, attempt) {
      let d = tx.dialect()
      let qtable = d.quote_identifier(entry.task_table_name)
      let qid = d.quote_identifier("id")
      let qfk = d.quote_identifier("freshness_key")

      // Step 1: Pre-read freshness_key without lock
      let pre_sql = "SELECT " +
        qfk +
        " FROM " +
        qtable +
        " WHERE " +
        qid +
        " = " +
        d.placeholder(1)
      let pre_rows = tx.query(pre_sql, [@driver.SqlValue::Int(task_id)]) catch {
        err => raise @runtime.RuntimeError::Driver(err)
      }
      if pre_rows.length() == 0 {
        return (
          AsyncReturnOutcome::Skipped(AsyncReturnSkipReason::MissingTask),
          [],
        )
      }
      let pre_fk = match pre_rows[0].get("freshness_key") {
        Some(@driver.SqlValue::Text(s)) => s
        _ =>
          raise @runtime.RuntimeError::Storage(
            @storage.StorageError::InvalidRecord(
              "async task row missing freshness_key",
            ),
          )
      }

      // Step 2: Lock entire freshness_key partition in ascending id order on PG
      if use_for_update {
        let lock_sql = "SELECT " +
          qid +
          " FROM " +
          qtable +
          " WHERE " +
          qfk +
          " = " +
          d.placeholder(1) +
          " ORDER BY " +
          qid +
          " ASC FOR UPDATE"
        let _ = tx.query(lock_sql, [@driver.SqlValue::Text(pre_fk)]) catch {
          err => raise @runtime.RuntimeError::Driver(err)
        }
      }

      // Step 3: Re-read full task row under lock
      let read_sql = "SELECT " +
        build_select_task_columns(d, entry.def.target) +
        " FROM " +
        qtable +
        " WHERE " +
        qid +
        " = " +
        d.placeholder(1)
      let rows = tx.query(read_sql, [@driver.SqlValue::Int(task_id)]) catch {
        err => raise @runtime.RuntimeError::Driver(err)
      }
      if rows.length() == 0 {
        return (
          AsyncReturnOutcome::Skipped(AsyncReturnSkipReason::MissingTask),
          [],
        )
      }
      let task = decode_async_task_row(entry.def.target, rows[0]) catch {
        err => raise @runtime.RuntimeError::Storage(err)
      }
      if task.status.is_terminal() {
        return (
          AsyncReturnOutcome::Skipped(AsyncReturnSkipReason::AlreadyHandled),
          [],
        )
      }

      // Step 4: Orphaned-record guard for Property scope (prior to freshness check and async_return)
      match entry.def.target {
        @runtime.ComputationTarget::Property(entity~, ..) =>
          match task.host_record_id {
            None => {
              mark_task_status_in_tx(
                tx,
                entry.task_table_name,
                task_id,
                AsyncTaskStatus::Skipped,
              )
              return (
                AsyncReturnOutcome::Skipped(
                  AsyncReturnSkipReason::OrphanedRecord,
                ),
                [],
              )
            }
            Some(rid) => {
              let host_row = if controller.storage(@kernel.Cap::mint()).table_map.is_relation_or_relation_view(
                  entity,
                ) {
                controller
                .storage(@kernel.Cap::mint())
                .find_relation_by_id_in_tx(tx, entity, rid) catch {
                  err => raise @runtime.RuntimeError::Storage(err)
                }
              } else {
                controller
                .storage(@kernel.Cap::mint())
                .find_one_in_tx(
                  tx,
                  entity,
                  @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
                ) catch {
                  err => raise @runtime.RuntimeError::Storage(err)
                }
              }
              if host_row is None {
                mark_task_status_in_tx(
                  tx,
                  entry.task_table_name,
                  task_id,
                  AsyncTaskStatus::Skipped,
                )
                return (
                  AsyncReturnOutcome::Skipped(
                    AsyncReturnSkipReason::OrphanedRecord,
                  ),
                  [],
                )
              }
            }
          }
        _ => ()
      }

      // Step 5: Table-global freshness check across ALL surviving rows in the partition
      let latest_sql = "SELECT " +
        qid +
        " FROM " +
        qtable +
        " WHERE " +
        qfk +
        " = " +
        d.placeholder(1) +
        " ORDER BY " +
        qid +
        " DESC LIMIT 1"
      let latest_rows = tx.query(latest_sql, [
        @driver.SqlValue::Text(task.freshness_key),
      ]) catch {
        err => raise @runtime.RuntimeError::Driver(err)
      }
      let is_latest = if latest_rows.length() == 0 {
        false
      } else {
        match latest_rows[0].get("id") {
          Some(@driver.SqlValue::Int(latest_id)) => latest_id == task_id
          _ => false
        }
      }
      if !is_latest {
        mark_task_status_in_tx(
          tx,
          entry.task_table_name,
          task_id,
          AsyncTaskStatus::Skipped,
        )
        return (
          AsyncReturnOutcome::Skipped(AsyncReturnSkipReason::StaleTask),
          [],
        )
      }

      // Step 6: Must be in `success` status to apply
      if task.status != AsyncTaskStatus::Success {
        return (
          AsyncReturnOutcome::Skipped(AsyncReturnSkipReason::TaskNotSuccess),
          [],
        )
      }

      // Step 7: Invoke async_return, apply result, propagate downstream, mark `applied`, before_commit
      let comp_ctx = @runtime.ComputationContext::new(
        @kernel.Cap::mint(),
        storage=controller.storage(@kernel.Cap::mint()),
        tx~,
        now_ms=controller.now_ms(),
        active_owner=Some(entry.def.target),
      )
      let rctx : AsyncReturnContext = {
        comp_ctx,
        isolation,
        attempt,
        host_id: task.host_record_id,
      }
      let apply_res = (entry.def.async_return)(rctx, task.result, task.args) catch {
        err => raise lift_async_callback_error(entry.def.id, err)
      }
      let emitted : Array[@storage.RecordMutationEvent] = []
      apply_return_result_in_tx(
        comp_ctx,
        entry.def.target,
        task.host_record_id,
        apply_res,
        emitted,
      )
      controller.propagate_mutations_in_tx(
        @kernel.Cap::mint(),
        tx,
        emitted,
        from_computation_id=Some(entry.def.id),
        run_before_commit=false,
        now_ms=Some(comp_ctx.now_ms),
      )
      mark_task_status_in_tx(
        tx,
        entry.task_table_name,
        task_id,
        AsyncTaskStatus::Applied,
      )
      controller.notify_before_commit_in_tx(@kernel.Cap::mint(), tx, emitted)
      (AsyncReturnOutcome::Applied, emitted)
    },
    options~,
  ) catch {
    err => raise AsyncError::Runtime(err)
  }
  if outcome == AsyncReturnOutcome::Applied {
    controller.notify_after_commit(op_name + ":" + task_id.to_string(), emitted) catch {
      err => raise AsyncError::Runtime(err)
    }
  }
  outcome
}

///|
fn build_placeholder_list(
  d : @driver.Dialect,
  start_idx : Int32,
  count : Int32,
) -> String {
  let parts : Array[String] = []
  for i = 0; i < count; i = i + 1 {
    parts.push(d.placeholder(start_idx + i))
  }
  parts.join(", ")
}

///|
fn task_record_to_storage_record(
  target : @runtime.ComputationTarget,
  task : AsyncTaskRecord,
) -> @storage.Record {
  let fields : Map[String, @driver.SqlValue] = Map([])
  fields.set("id", @driver.SqlValue::Int(task.id))
  fields.set("status", @driver.SqlValue::Text(task.status.to_db_string()))
  fields.set("args", @driver.SqlValue::Text(task.args.stringify()))
  match task.result {
    Some(r) => fields.set("result", @driver.SqlValue::Text(r.stringify()))
    None => fields.set("result", @driver.SqlValue::Null)
  }
  fields.set("freshness_key", @driver.SqlValue::Text(task.freshness_key))
  match target {
    @runtime.ComputationTarget::Property(..)
    | @runtime.ComputationTarget::Properties(..) =>
      match task.host_record_id {
        Some(hid) => fields.set("host_record_id", @driver.SqlValue::Text(hid))
        None => fields.set("host_record_id", @driver.SqlValue::Null)
      }
    @runtime.ComputationTarget::Global(_) =>
      match task.global_key {
        Some(gk) => fields.set("global_key", @driver.SqlValue::Text(gk))
        None => fields.set("global_key", @driver.SqlValue::Null)
      }
    @runtime.ComputationTarget::Entity(_) =>
      match task.entity_name {
        Some(en) => fields.set("entity_name", @driver.SqlValue::Text(en))
        None => fields.set("entity_name", @driver.SqlValue::Null)
      }
    @runtime.ComputationTarget::Relation(_) =>
      match task.relation_name {
        Some(rn) => fields.set("relation_name", @driver.SqlValue::Text(rn))
        None => fields.set("relation_name", @driver.SqlValue::Null)
      }
  }
  @storage.Record::new(fields~)
}

///|
async fn cleanup_single_task_table_in_tx(
  controller : @runtime.Controller,
  entry : AsyncComputationEntry,
  statuses : Array[AsyncTaskStatus],
  use_for_update : Bool,
  on_tasks_deleted : (async (AsyncCleanupHookContext) -> Unit)?,
  tx : &@driver.TransactionConn,
  isolation : @driver.IsolationLevel,
  attempt : Int32,
) -> (Int64, Array[@storage.RecordMutationEvent]) raise @runtime.RuntimeError {
  let d = tx.dialect()
  let qtable = d.quote_identifier(entry.task_table_name)
  let qid = d.quote_identifier("id")
  let qstatus = d.quote_identifier("status")
  let qfk = d.quote_identifier("freshness_key")

  // Step A: Snapshot all `freshness_key` partitions that still contain any undelivered
  // protocol row (`pending` or `success`). Removing terminal rows from such a partition
  // would allow an older undelivered row to become the partition MAX(id) and resurrect.
  let live_sql = if use_for_update {
    "SELECT " +
    qid +
    ", " +
    qfk +
    " FROM " +
    qtable +
    " WHERE " +
    qstatus +
    " IN ('pending', 'success') ORDER BY " +
    qid +
    " ASC FOR UPDATE"
  } else {
    "SELECT DISTINCT " +
    qfk +
    " FROM " +
    qtable +
    " WHERE " +
    qstatus +
    " IN ('pending', 'success')"
  }
  let live_rows = tx.query(live_sql, []) catch {
    err => raise @runtime.RuntimeError::Driver(err)
  }
  let live_key_set : Map[String, Bool] = Map([])
  let live_keys : Array[String] = []
  for row in live_rows {
    match row.get("freshness_key") {
      Some(@driver.SqlValue::Text(fk)) =>
        if !live_key_set.contains(fk) {
          live_key_set.set(fk, true)
          live_keys.push(fk)
        }
      _ => ()
    }
  }

  // Step B: Delete only requested terminal rows in partitions with zero undelivered rows.
  let params : Array[@driver.SqlValue] = []
  for st in statuses {
    params.push(@driver.SqlValue::Text(st.to_db_string()))
  }
  let mut where_sql = qstatus +
    " IN (" +
    build_placeholder_list(d, 1, statuses.length()) +
    ")"
  if live_keys.length() > 0 {
    if live_keys.length() <= 250 {
      let fk_start = params.length() + 1
      for fk in live_keys {
        params.push(@driver.SqlValue::Text(fk))
      }
      where_sql = where_sql +
        " AND " +
        qfk +
        " NOT IN (" +
        build_placeholder_list(d, fk_start, live_keys.length()) +
        ")"
    } else {
      let live_alias = d.quote_identifier("__axiom_live")
      where_sql = where_sql +
        " AND NOT EXISTS (SELECT 1 FROM " +
        qtable +
        " AS " +
        live_alias +
        " WHERE " +
        live_alias +
        "." +
        qfk +
        " = " +
        qtable +
        "." +
        qfk +
        " AND " +
        live_alias +
        "." +
        qstatus +
        " IN ('pending', 'success'))"
    }
  }

  let ret_cols = build_select_task_columns(d, entry.def.target)
  let deleted_tasks : Array[AsyncTaskRecord] = []
  if use_for_update {
    // Acquire row locks in ascending `id` order across candidate terminal rows (disjoint
    // partitions from live rows), guaranteeing deadlock freedom with `handle_async_return`.
    let lock_sql = "SELECT " +
      qid +
      " FROM " +
      qtable +
      " WHERE " +
      where_sql +
      " ORDER BY " +
      qid +
      " ASC FOR UPDATE"
    let cand_rows = tx.query(lock_sql, params) catch {
      err => raise @runtime.RuntimeError::Driver(err)
    }
    let cand_ids : Array[Int64] = []
    for row in cand_rows {
      match row.get("id") {
        Some(@driver.SqlValue::Int(id)) => cand_ids.push(id)
        _ => ()
      }
    }
    let chunk_size = 500
    let mut offset = 0
    while offset < cand_ids.length() {
      let end_idx = if offset + chunk_size < cand_ids.length() {
        offset + chunk_size
      } else {
        cand_ids.length()
      }
      let chunk_params : Array[@driver.SqlValue] = []
      for i = offset; i < end_idx; i = i + 1 {
        chunk_params.push(@driver.SqlValue::Int(cand_ids[i]))
      }
      let del_sql = "DELETE FROM " +
        qtable +
        " WHERE " +
        qid +
        " IN (" +
        build_placeholder_list(d, 1, chunk_params.length()) +
        ") RETURNING " +
        ret_cols
      let del_rows = tx.query(del_sql, chunk_params) catch {
        err => raise @runtime.RuntimeError::Driver(err)
      }
      for row in del_rows {
        let rec = decode_async_task_row(entry.def.target, row) catch {
          err => raise @runtime.RuntimeError::Storage(err)
        }
        deleted_tasks.push(rec)
      }
      offset = end_idx
    }
  } else {
    let del_sql = "DELETE FROM " +
      qtable +
      " WHERE " +
      where_sql +
      " RETURNING " +
      ret_cols
    let del_rows = tx.query(del_sql, params) catch {
      err => raise @runtime.RuntimeError::Driver(err)
    }
    for row in del_rows {
      let rec = decode_async_task_row(entry.def.target, row) catch {
        err => raise @runtime.RuntimeError::Storage(err)
      }
      deleted_tasks.push(rec)
    }
  }

  deleted_tasks.sort_by(fn(a, b) { a.id.compare(b.id) })

  // Step C: Emit task-row Delete mutation events and invoke delete hooks / downstream
  // computations inside the same retryable transaction (supporting SERIALIZABLE upgrade).
  let deleted_events : Array[@storage.RecordMutationEvent] = []
  if deleted_tasks.length() > 0 {
    for task in deleted_tasks {
      deleted_events.push(
        @storage.RecordMutationEvent::new(
          kind=@core.MutationEventKind::Delete,
          record_name=entry.task_table_name,
          record_id=task.id.to_string(),
          record=None,
          old_record=Some(task_record_to_storage_record(entry.def.target, task)),
          changed_keys=[],
        ),
      )
    }
    match on_tasks_deleted {
      Some(cb) => {
        let hook_ctx : AsyncCleanupHookContext = {
          storage: controller.storage(@kernel.Cap::mint()),
          tx,
          isolation,
          attempt,
          computation_id: entry.def.id,
          task_table_name: entry.task_table_name,
          deleted_tasks,
        }
        cb(hook_ctx) catch {
          err => raise lift_async_callback_error(entry.def.id, err)
        }
      }
      None => ()
    }
    controller.propagate_mutations_in_tx(
      @kernel.Cap::mint(),
      tx,
      deleted_events,
      run_before_commit=true,
    )
  }

  (deleted_tasks.length().to_int64(), deleted_events)
}

///|
fn format_cleanup_error(err : @runtime.RuntimeError) -> String {
  match err {
    @runtime.RuntimeError::ComputationFailed(computation~, message~) =>
      "ComputationFailed(" + computation + "): " + message
    @runtime.RuntimeError::TransactionRetryExhausted(
      operation~,
      attempts~,
      isolation~,
      last_error~,
    ) => {
      let iso_str = match isolation {
        @driver.IsolationLevel::ReadCommitted => "ReadCommitted"
        @driver.IsolationLevel::Serializable => "Serializable"
      }
      "TransactionRetryExhausted(operation=" +
      operation +
      ", attempts=" +
      attempts.to_string() +
      ", isolation=" +
      iso_str +
      ", last_error=" +
      last_error +
      ")"
    }
    @runtime.RuntimeError::RetryableWriteConflict(reason~) =>
      "RetryableWriteConflict: " + reason
    @runtime.RuntimeError::RequireSerializableRetry(reason~) =>
      "RequireSerializableRetry: " + reason
    @runtime.RuntimeError::Unsupported(msg) => "Unsupported: " + msg
    @runtime.RuntimeError::Driver(derr) =>
      match derr {
        @driver.DriverError::RetryableConflict(sqlstate~, message~) =>
          "DriverError::RetryableConflict(sqlstate=" +
          sqlstate.unwrap_or("none") +
          ", message=" +
          message +
          ")"
        @driver.DriverError::QueryFailed(sqlstate~, message~) =>
          "DriverError::QueryFailed(sqlstate=" +
          sqlstate.unwrap_or("none") +
          ", message=" +
          message +
          ")"
        @driver.DriverError::TransactionCapability(msg) =>
          "DriverError::TransactionCapability: " + msg
        @driver.DriverError::ConnectionFailed(msg) =>
          "DriverError::ConnectionFailed: " + msg
        _ => {
          let g : Error = derr
          g.to_string()
        }
      }
    @runtime.RuntimeError::Storage(serr) =>
      match serr {
        @storage.StorageError::InvalidRecord(msg) =>
          "StorageError::InvalidRecord: " + msg
        @storage.StorageError::InvalidQuery(msg) =>
          "StorageError::InvalidQuery: " + msg
        @storage.StorageError::Unsupported(msg) =>
          "StorageError::Unsupported: " + msg
        _ => {
          let g : Error = serr
          g.to_string()
        }
      }
    _ => {
      let g : Error = err
      g.to_string()
    }
  }
}

///|
/// Explicitly cleans up terminal async task rows (`Applied` / `Skipped`) across all
/// registered async computation task tables:
/// - Rejects empty status arrays or any live protocol status (`Pending` / `Success`)
///   immediately with `AsyncError::InvalidCleanupStatus` before starting any transaction.
/// - Skips all terminal rows in any `freshness_key` partition that still contains at
///   least one undelivered (`Pending` / `Success`) row (anti-stale-resurrection protection).
/// - Executes each task table inside its own independent retryable framework transaction
///   (supporting `RequireSerializableRetry` automatic upgrade to `SERIALIZABLE`).
/// - Isolates per-table failures: a failing table rolls back only its own transaction
///   while remaining tables continue; once all tables have run, any collected failures
///   are reported via `AsyncError::MaintenanceFailed` alongside all committed reports.
pub async fn AsyncComputationEngine::cleanup_async_tasks(
  self : AsyncComputationEngine,
  controller : @runtime.Controller,
  statuses~ : Array[AsyncTaskStatus] = [
    AsyncTaskStatus::Applied,
    AsyncTaskStatus::Skipped,
  ],
  options~ : @runtime.DispatchOptions = @runtime.DispatchOptions::default(),
  on_tasks_deleted~ : (async (AsyncCleanupHookContext) -> Unit)? = None,
) -> Array[AsyncCleanupTableReport] raise AsyncError {
  if statuses.length() == 0 {
    raise AsyncError::InvalidCleanupStatus([])
  }
  let illegal : Array[AsyncTaskStatus] = []
  let dedup_statuses : Array[AsyncTaskStatus] = []
  for st in statuses {
    if !st.is_terminal() {
      illegal.push(st)
    } else if !dedup_statuses.contains(st) {
      dedup_statuses.push(st)
    }
  }
  if illegal.length() > 0 {
    raise AsyncError::InvalidCleanupStatus(illegal)
  }

  self.admit_all(Some(controller_tables(controller)))
  let use_for_update = controller.capabilities().supports_for_update
  let reports : Array[AsyncCleanupTableReport] = []
  let failures : Array[AsyncCleanupFailure] = []

  for entry in self.entries {
    let op_name = "cleanup_async_tasks:" + entry.task_table_name
    try {
      let ((removed, deleted_events), _attempts, _iso) : (
        (Int64, Array[@storage.RecordMutationEvent]),
        Int32,
        @driver.IsolationLevel,
      ) = controller.run_in_retryable_framework_transaction(
        @kernel.Cap::mint(),
        op_name,
        async fn(tx, isolation, attempt) {
          cleanup_single_task_table_in_tx(
            controller, entry, dedup_statuses, use_for_update, on_tasks_deleted,
            tx, isolation, attempt,
          )
        },
        options~,
      )
      reports.push({
        computation_id: entry.def.id,
        task_table_name: entry.task_table_name,
        removed,
      })
      if deleted_events.length() > 0 {
        controller.notify_after_commit(op_name, deleted_events)
      }
    } catch {
      err =>
        failures.push({
          computation_id: entry.def.id,
          task_table_name: entry.task_table_name,
          error: format_cleanup_error(err),
        })
    }
  }

  if failures.length() > 0 {
    raise AsyncError::MaintenanceFailed(
      operation="cleanup_async_tasks",
      report=reports,
      failures~,
    )
  }
  reports
}
