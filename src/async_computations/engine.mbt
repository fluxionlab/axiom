///|
priv struct AsyncComputationEntry {
  def : AsyncComputationDef
  task_table_name : String
}

///|
/// What a controller's schema declares about the database the engine's
/// statements land in, as `admission_refusal` needs it:
/// - `others`: the tables that are not asynchronous task tables
///   (`other_table_names`);
/// - `event_names`: what else events tell of, by its name in them
///   (`other_event_names`);
/// - `computation_ids`: for each target (canonical key) with an asynchronous
///   computation binding, the id the schema declares there;
/// - `async_configs`: for each such target, the `async_config` declared there;
/// - `task_tables`: for each `@core.table_name_key` of a task table an asynchronous
///   computation binding declares, the targets (canonical keys) declaring it.
priv struct DeclaredTables {
  others : Map[String, String]
  event_names : Map[String, String]
  computation_ids : Map[String, String]
  async_configs : Map[String, Array[@core.AsyncConfig]]
  task_tables : Map[String, Array[String]]
}

///|
/// What `attach` registers with a controller as its
/// `@runtime.AsyncTaskLifecycleHook`: the engine together with what that
/// controller's schema declares. The hooks get only a transaction, so the
/// declarations of the database a hook's statements land in are the ones fixed
/// here, when the controller and the engine are bound. Not visible outside the
/// package: the engine itself is no lifecycle hook, so it cannot be registered
/// with a controller except through `attach`.
priv struct ControllerBoundHook {
  engine : AsyncComputationEngine
  declared : DeclaredTables
}

///|
/// Cross-transaction asynchronous computation task queue engine.
/// The id of a definition names it to the engine's callers only; what the
/// scheduler and the engine say to each other about a computation goes by its
/// target, and the computation runs, keeps state and fails under the id the
/// schema declares.
/// Owns task table DDL, transactional task scheduling/invalidation/detachment via
/// the `@runtime.AsyncTaskLifecycleHook` that `attach` registers for each
/// controller, and transactional `handle_async_return` delivery.
/// Holds zero back-references to `@runtime.Controller` (strictly acyclic for Perceus RC).
pub struct AsyncComputationEngine {
  priv entries : Array[AsyncComputationEntry]
  priv index_by_id : Map[String, Int32]
  priv indices_by_target : Map[String, Array[Int32]]
  priv table_owners : Map[String, String]
  priv entries_by_host : Map[String, Array[Int32]]
  // What the schema of every controller the engine was attached to declares
  // (`attach` appends, nothing removes). The driver-only methods, which get no
  // schema, check against each of these.
  priv bound : Array[DeclaredTables]
}

///|
/// Creates an empty `AsyncComputationEngine`.
pub fn AsyncComputationEngine::new() -> AsyncComputationEngine {
  {
    entries: [],
    index_by_id: Map([]),
    indices_by_target: Map([]),
    table_owners: Map([]),
    entries_by_host: Map([]),
    bound: [],
  }
}

///|
/// Registers an `AsyncComputationDef` with this engine, resolving and validating
/// uniqueness of its computation ID and dedicated SQL task table name.
pub fn AsyncComputationEngine::register(
  self : AsyncComputationEngine,
  def : AsyncComputationDef,
) -> Unit raise AsyncError {
  if def.id.length() == 0 {
    raise AsyncError::InvalidConfiguration(
      "async computation id must not be empty",
    )
  }
  if self.index_by_id.contains(def.id) {
    raise AsyncError::DuplicateComputation(def.id)
  }
  let task_table_name = resolve_task_table_name(def.target, def.config)
  // Claimed under `@core.table_name_key`: two definitions whose task table names may
  // be one table in a database never share an engine.
  let task_table_key = @core.table_name_key(task_table_name)
  match self.table_owners.get(task_table_key) {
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
  let target_key = def.target.source_key()
  match self.indices_by_target.get(target_key) {
    Some(indices) => indices.push(idx)
    None => self.indices_by_target.set(target_key, [idx])
  }
  self.table_owners.set(task_table_key, def.id)
  if def.target.host_columns() is Some((record, _)) {
    match self.entries_by_host.get(record) {
      Some(list) => list.push(idx)
      None => self.entries_by_host.set(record, [idx])
    }
  }
}

///|
/// Attaches this engine to `controller`: registers, as the controller's
/// `@runtime.AsyncTaskLifecycleHook`, the engine bound to what `controller`'s
/// schema declares (the only way the engine's lifecycle hooks reach a
/// controller) and offers an immutable `AsyncComputationHandle`
/// adapter for every registered async computation definition through
/// `@runtime.Controller::register_declared_computation`, so `setup` fails unless
/// the schema declares an asynchronous computation binding on each definition's
/// target.
///
/// Before registering anything it raises `AsyncError::InvalidConfiguration` when
/// a definition's task table name is also the physical name of an entity's
/// table, a relation's join table or a framework table of `controller`'s schema,
/// or the task table the schema declares for an asynchronous computation on
/// another target (`collision_refusal`): the engine's statements on its task
/// table would otherwise act on that table. So it does when the name is that of
/// something else in events, a view or a relation for example: the events of a
/// cleanup would otherwise be taken for changes of that. So it does, last, when a definition leaves
/// out `data_dep_sources` and its binding does not tell them. Nothing is registered and no DDL has
/// run when it raises. `attach` itself executes no statement on a task table.
/// Every statement the engine later executes on a definition's task table,
/// whichever path reaches it and whenever the definition was registered, is
/// first admitted against the declarations of the database the statement lands
/// in (`admission_refusal`): the lifecycle hooks registered here check against
/// `controller`'s.
pub fn AsyncComputationEngine::attach(
  self : AsyncComputationEngine,
  controller : @runtime.Controller,
) -> Unit raise AsyncError {
  let declared = controller_tables(controller)
  for entry in self.entries {
    match collision_refusal(entry, declared) {
      Some(message) => raise AsyncError::InvalidConfiguration(message)
      None => ()
    }
  }
  let handles : Array[AsyncComputationHandle] = []
  for entry in self.entries {
    let id = declared.computation_id(entry)
    handles.push(
      AsyncComputationHandle::new({ ..entry.def, id, }, controller.schema) catch {
        Unsupported(message) => raise AsyncError::InvalidConfiguration(message)
        err => raise AsyncError::Runtime(err)
      },
    )
  }
  controller.know_engine_errors(@kernel.Cap::mint(), async_error_cause)
  controller.register_async_hook(ControllerBoundHook::{
    engine: self,
    declared,
  })
  self.bound.push(declared)
  for handle in handles {
    controller.register_declared_computation(handle)
  }
}

///|
/// What `controller`'s schema declares about its database (`DeclaredTables`):
/// the tables other than task tables (`other_table_names` of the schema's table
/// map) and, from the schema's asynchronous computation bindings, the declared
/// `async_config` of each target and the task table it names.
fn controller_tables(controller : @runtime.Controller) -> DeclaredTables {
  let schema = controller.schema
  let table_map = @storage.EntityToTableMap::from_schema(schema)
  let computation_ids : Map[String, String] = Map([])
  let async_configs : Map[String, Array[@core.AsyncConfig]] = Map([])
  let task_tables : Map[String, Array[String]] = Map([])
  for binding in schema.resolved_bindings() {
    match binding.spec.async_config() {
      Some(config) => {
        let target_key = binding.target.canonical_key()
        computation_ids.set(target_key, binding.computation_id())
        match async_configs.get(target_key) {
          Some(configs) => configs.push(config)
          None => async_configs.set(target_key, [config])
        }
        let table_key = @core.table_name_key(
          resolve_task_table_name(
            @runtime.ComputationTarget::of_binding_target(binding.target),
            config,
          ),
        )
        match task_tables.get(table_key) {
          Some(targets) =>
            if !targets.contains(target_key) {
              targets.push(target_key)
            }
          None => task_tables.set(table_key, [target_key])
        }
      }
      None => ()
    }
  }
  {
    others: other_table_names(table_map),
    event_names: other_event_names(schema, table_map),
    computation_ids,
    async_configs,
    task_tables,
  }
}

///|
/// The id the schema declares for the computation `entry` defines; the
/// definition's own while the schema declares none on its target, which every
/// use of the definition is then refused for (`pin_refusal`).
fn DeclaredTables::computation_id(
  self : DeclaredTables,
  entry : AsyncComputationEntry,
) -> String {
  self.computation_ids
  .get(entry.def.target.source_key())
  .unwrap_or(entry.def.id)
}

///|
/// Why `entry`'s task table must not be used in the database `declared`
/// describes because it may be another declared table there
/// (`@core.table_name_key`): the table of an entity, a relation's join table, a
/// framework table or a migration's transient table (`collision_with_tables`),
/// or the task table the schema declares for an asynchronous computation on a
/// target other than `entry`'s; or because its name is that of something else
/// in events (`other_event_names`). `None` when it is none of them.
fn collision_refusal(
  entry : AsyncComputationEntry,
  declared : DeclaredTables,
) -> String? {
  let subject = "async task table '" +
    entry.task_table_name +
    "' of computation '" +
    entry.def.id +
    "'"
  match collision_with_tables(declared.others, entry.task_table_name) {
    Some(other) =>
      return Some(subject + " is also the physical name of " + other)
    None => ()
  }
  match declared.event_names.get(entry.task_table_name) {
    Some(other) =>
      return Some(subject + " is also the name events have for " + other)
    None => ()
  }
  let target_key = entry.def.target.source_key()
  match declared.task_tables.get(@core.table_name_key(entry.task_table_name)) {
    Some(targets) =>
      for other_target in targets {
        if other_target != target_key {
          return Some(
            subject +
            " is also the task table of the asynchronous computation the schema declares on '" +
            other_target +
            "'",
          )
        }
      }
    None => ()
  }
  None
}

///|
/// Why `entry` is not the asynchronous computation `declared`'s schema
/// declares on its target: the schema has no asynchronous computation binding
/// there, or the binding's `async_config` is not equal to the definition's
/// `config`. The task table and what the engine does with its rows come from
/// that configuration, so a definition that differs from the declaration would
/// have the engine act where, or as, the schema does not say. `None` when a
/// binding on the target declares exactly the definition's configuration.
fn pin_refusal(
  entry : AsyncComputationEntry,
  declared : DeclaredTables,
) -> String? {
  let target_key = entry.def.target.source_key()
  let subject = "asynchronous computation '" + entry.def.id + "' is not used: "
  match declared.async_configs.get(target_key) {
    None =>
      Some(
        subject +
        "the schema declares no asynchronous computation binding on its target '" +
        target_key +
        "'",
      )
    Some(configs) => {
      if configs.contains(entry.def.config) {
        return None
      }
      let differing : Array[String] = []
      for declared_config in configs {
        let config = entry.def.config
        if declared_config.task_record_name != config.task_record_name {
          differing.push("task_record_name")
        }
        if declared_config.freshness_strategy != config.freshness_strategy {
          differing.push("freshness_strategy")
        }
        if declared_config.max_retries != config.max_retries {
          differing.push("max_retries")
        }
        if declared_config.timeout_ms != config.timeout_ms {
          differing.push("timeout_ms")
        }
        if declared_config.orphan_policy != config.orphan_policy {
          differing.push("orphan_policy")
        }
        if declared_config.retention_ms != config.retention_ms {
          differing.push("retention_ms")
        }
      }
      Some(
        subject +
        "its configuration differs from the async_config of the asynchronous computation binding the schema declares on its target '" +
        target_key +
        "' (" +
        differing.join(", ") +
        ")",
      )
    }
  }
}

///|
/// The one rule every statement of the engine on a task table goes through.
/// Before `entry`'s task table is touched in the database `declared`
/// describes:
/// 1. the table must not be another declared table of that database, nor have
///    the name of something else in events (`collision_refusal`);
/// 2. the definition must be the asynchronous computation the schema declares
///    on its target, with an equal configuration (`pin_refusal`).
/// The collision is reported first when both fail. Each path that executes such
/// a statement obtains its entry through `admit`, `admitted_entry`,
/// `admit_all`, `admit_for_hook` or `bound_entry`, which call this with the
/// declarations of the database the statement lands in: the controller's for
/// the methods that take one, the bound controller's for the lifecycle hooks
/// (`ControllerBoundHook`), and those of every controller the engine was
/// attached to for the driver-only methods (`bound_refusal`). Returns why the
/// task table must not be used; `None` admits it.
fn admission_refusal(
  entry : AsyncComputationEntry,
  declared : DeclaredTables,
) -> String? {
  match collision_refusal(entry, declared) {
    Some(message) => Some(message)
    None => pin_refusal(entry, declared)
  }
}

///|
/// `admission_refusal` as `AsyncError::InvalidConfiguration`.
fn admit(
  entry : AsyncComputationEntry,
  declared : DeclaredTables,
) -> Unit raise AsyncError {
  match admission_refusal(entry, declared) {
    Some(message) => raise AsyncError::InvalidConfiguration(message)
    None => ()
  }
}

///|
/// `admit` for every registered definition, before any statement. Gives those it
/// has admitted, in an array of its own: a definition can be registered while
/// the caller waits, and that one has not been admitted.
fn AsyncComputationEngine::admit_all(
  self : AsyncComputationEngine,
  declared : DeclaredTables,
) -> Array[AsyncComputationEntry] raise AsyncError {
  let entries = self.entries.copy()
  for entry in entries {
    admit(entry, declared)
  }
  entries
}

///|
/// `admission_refusal` inside a controller lifecycle hook, as
/// `@runtime.RuntimeError::Unsupported`.
fn admit_for_hook(
  entry : AsyncComputationEntry,
  declared : DeclaredTables,
) -> Unit raise @runtime.RuntimeError {
  match admission_refusal(entry, declared) {
    Some(message) => raise @runtime.RuntimeError::Unsupported(message)
    None => ()
  }
}

///|
/// `admission_refusal` for the driver-only methods, which get no schema: the
/// statement may land in the database of any controller the engine was attached
/// to, so `entry` must be admitted against the declarations of every one of
/// them. An engine never attached knows no declaration of the driver's
/// database, and the task table is then refused.
fn AsyncComputationEngine::bound_refusal(
  self : AsyncComputationEngine,
  entry : AsyncComputationEntry,
) -> String? {
  if self.bound.length() == 0 {
    return Some(
      "async task table '" +
      entry.task_table_name +
      "' of computation '" +
      entry.def.id +
      "' is not used: the engine has not been attached to a controller, so it does not know the database's other tables",
    )
  }
  for declared in self.bound {
    match admission_refusal(entry, declared) {
      Some(message) => return Some(message)
      None => ()
    }
  }
  None
}

///|
fn AsyncComputationEngine::require_entry(
  self : AsyncComputationEngine,
  computation_id : String,
) -> AsyncComputationEntry raise AsyncError {
  match self.index_by_id.get(computation_id) {
    Some(idx) => self.entries[idx]
    None =>
      raise AsyncError::UnknownComputation(
        @text.without_half_pairs(computation_id),
      )
  }
}

///|
/// The entry of `computation_id`, admitted (`admit`) against `declared` for a
/// statement on its task table.
fn AsyncComputationEngine::admitted_entry(
  self : AsyncComputationEngine,
  computation_id : String,
  declared : DeclaredTables,
) -> AsyncComputationEntry raise AsyncError {
  let entry = self.require_entry(computation_id)
  admit(entry, declared)
  entry
}

///|
/// The entry of `computation_id`, admitted for a statement of a driver-only
/// method on its task table (`bound_refusal`).
fn AsyncComputationEngine::bound_entry(
  self : AsyncComputationEngine,
  computation_id : String,
) -> AsyncComputationEntry raise AsyncError {
  let entry = self.require_entry(computation_id)
  match self.bound_refusal(entry) {
    Some(message) => raise AsyncError::InvalidConfiguration(message)
    None => ()
  }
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
/// Deletes the tasks of `entry` in `scope` whose result has not been applied, and
/// no other. The table is the one the computation's pinned declaration names;
/// a scope of one row is refused where the tasks belong to no row.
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
      @runtime.ComputationTarget::Property(..)
      | @runtime.ComputationTarget::Properties(..),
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
    (AsyncInvalidationScope::PropertyHost(_), _) =>
      raise @runtime.RuntimeError::Unsupported(
        "AsyncInvalidationScope::PropertyHost is only valid for Property and Properties targets",
      )
    (AsyncInvalidationScope::All, _) => {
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
  computation : String,
  host_id : String?,
  args : Json,
  freshness_key : String,
) -> Int64 raise @runtime.RuntimeError {
  let d = tx.dialect()
  let qtable = d.quote_identifier(entry.task_table_name)
  if @text.json_is_too_deep(args) {
    raise @runtime.RuntimeError::ComputationFailed(
      computation~,
      message="the arguments of the task \{@text.too_deep}",
    )
  }
  let args_text = @text.json_text(args)
  refuse_blob_uri_not_found(
    "the arguments of a task of '\{computation}'",
    args_text,
  )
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
          computation~,
          message="INSERT async task returned no id row",
        )
      }
      match rows[0].get("id") {
        Some(@driver.SqlValue::Int(id)) => id
        _ =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation~,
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
          computation~,
          message="INSERT async task returned no id row",
        )
      }
      match rows[0].get("id") {
        Some(@driver.SqlValue::Int(id)) => id
        _ =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation~,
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
    admit_for_hook(entry, hook.declared)
  }
  for table in @runtime.AsyncTaskLifecycleHook::task_tables(hook, storage) {
    execute_managed_ddl(driver, [..table.statements])
  }
}

///|
impl @runtime.AsyncTaskLifecycleHook for ControllerBoundHook with fn task_tables(
  hook,
  storage,
) {
  let tables = []
  for entry in hook.engine.entries {
    let statements = async_task_setup_statements(
      storage.schema_dialect,
      entry.def.target,
      entry.task_table_name,
    ) catch {
      err => raise @runtime.RuntimeError::Storage(err)
    }
    tables.push(@storage.FrameworkTable::new(entry.task_table_name, statements))
  }
  tables
}

///|
/// This engine's definition of the computation the scheduler runs on `target`;
/// `None` when it has none there. Of several definitions on one target at most
/// one is what the schema declares; when none is, the one given is refused by
/// `admit_for_hook`.
fn ControllerBoundHook::entry_on(
  self : ControllerBoundHook,
  target : @runtime.ComputationTarget,
) -> AsyncComputationEntry? {
  guard self.engine.indices_by_target.get(target.source_key()) is Some(indices) else {
    return None
  }
  let entries = indices.map(idx => self.engine.entries[idx])
  for entry in entries {
    if admission_refusal(entry, self.declared) is None {
      return Some(entry)
    }
  }
  entries.get(0)
}

///|
impl @runtime.AsyncTaskLifecycleHook for ControllerBoundHook with fn keeps_tasks_of(
  hook,
  target,
) {
  match hook.entry_on(target) {
    Some(entry) => {
      admit_for_hook(entry, hook.declared)
      true
    }
    None => false
  }
}

///|
impl @runtime.AsyncTaskLifecycleHook for ControllerBoundHook with fn should_skip_setup_init(
  hook,
  _computation_id,
  target,
) {
  match hook.entry_on(target) {
    Some(entry) => entry.def.skip_setup_init
    None => false
  }
}

///|
impl @runtime.AsyncTaskLifecycleHook for ControllerBoundHook with fn on_sync_output_produced(
  hook,
  tx,
  _computation_id,
  target,
  host_id,
) {
  match hook.entry_on(target) {
    None => ()
    Some(entry) => {
      admit_for_hook(entry, hook.declared)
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
  target,
  host_id,
  payload,
) {
  match hook.entry_on(target) {
    None => ()
    Some(entry) => {
      admit_for_hook(entry, hook.declared)
      let (args, freshness_key) = decode_async_schedule_envelope(
        payload,
        entry.def.target,
        entry.def.config,
        host_id,
      )
      let _ = insert_pending_task_in_tx(
        tx, entry, computation_id, host_id, args, freshness_key,
      )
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
    match self.entries_by_host.get(ev.record_name) {
      Some(entry_indices) => {
        for idx in entry_indices {
          admit_for_hook(self.entries[idx], hook.declared)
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
  let entry = self.bound_entry(computation_id)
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
  let entry = self.bound_entry(computation_id)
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
/// Completes a task that waits for its result: stores `result` and sets the status from `pending`
/// to `success`. Returns the number of tasks completed: `0L` when the task is not there any more
/// (invalidated), when it has a result already, which stays as it is, and when it has been applied
/// or skipped, so that no result is applied twice.
///
/// A worker that writes to the task table itself does it by the same statement, with the same
/// condition on the status.
pub async fn AsyncComputationEngine::complete_task_as_worker(
  self : AsyncComputationEngine,
  driver : &@driver.DatabaseDriver,
  computation_id : String,
  task_id : Int64,
  result : Json,
) -> Int64 raise AsyncError {
  let entry = self.bound_entry(computation_id)
  if @text.json_is_too_deep(result) {
    raise AsyncError::Storage(
      InvalidRecord(
        "the result of a task of '\{computation_id}' \{@text.too_deep}",
      ),
    )
  }
  let result = @text.json_text(result)
  @storage.refuse_blob_uri_written_otherwise(
    "the result of a task of '\{computation_id}'",
    result,
  ) catch {
    err => raise AsyncError::Storage(err)
  }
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
    d.placeholder(3) +
    " AND " +
    d.quote_identifier("status") +
    " = " +
    d.placeholder(4)
  let res = driver.execute(sql, [
    @driver.SqlValue::Text(result),
    @driver.SqlValue::Text(AsyncTaskStatus::Success.to_db_string()),
    @driver.SqlValue::Int(task_id),
    @driver.SqlValue::Text(AsyncTaskStatus::Pending.to_db_string()),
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
  let entry = self.admitted_entry(computation_id, controller_tables(controller))
  let committed = controller.run_in_retryable_framework_transaction(
    @kernel.Cap::mint(),
    "invalidateAsyncTasks:" + entry.task_table_name,
    async fn(tx, _iso, _attempt, _records) {
      invalidate_unapplied_in_tx(tx, entry, scope)
    },
    options~,
  ) catch {
    err => raise AsyncError::Runtime(err)
  }
  committed.then(done => done.0)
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
/// 4. For a target on rows, verify `host_record_id` is linked and the host record still exists;
///    otherwise mark `skipped` and return `Skipped(OrphanedRecord)`.
/// 5. Check table-global partition freshness (`MAX(id)` across all surviving rows for `freshness_key`,
///    including terminal and orphan rows); non-latest -> mark `skipped` and return `Skipped(StaleTask)`.
/// 6. If status != `Success` (still `Pending`) -> no-op, return `Skipped(TaskNotSuccess)`.
/// 7. Invoke `async_return`, write result to target scope, mark task `applied`, propagate
///    downstream via `Scheduler`, invoke `before_commit`, commit, and notify `after_commit`.
///
/// Before any of this, the definition is admitted against `controller`'s
/// schema (`admission_refusal`), whether or not the engine was ever attached:
/// `AsyncError::InvalidConfiguration` when its task table is another declared
/// table, or when the schema declares no asynchronous computation binding on
/// the definition's target with the definition's configuration. The result is
/// applied under that target, so this is also what keeps a result from being
/// applied under a target the schema does not declare.
pub async fn AsyncComputationEngine::handle_async_return(
  self : AsyncComputationEngine,
  controller : @runtime.Controller,
  computation_id : String,
  task_id : Int64,
  options~ : @runtime.DispatchOptions = @runtime.DispatchOptions::default(),
) -> AsyncReturnOutcome raise AsyncError {
  let declared = controller_tables(controller)
  let entry = self.admitted_entry(computation_id, declared)
  controller.require_ready(@kernel.Cap::mint(), "handle_async_return", Compute) catch {
    err => raise AsyncError::Runtime(err)
  }
  let owner = @runtime.ComputationOwner::{
    id: declared.computation_id(entry),
    target: entry.def.target,
  }
  let use_for_update = controller.capabilities().supports_for_update
  let op_name = "asyncReturn:" + entry.task_table_name
  let committed = controller.run_in_retryable_framework_transaction(
    @kernel.Cap::mint(),
    op_name,
    async fn(tx, isolation, attempt, records) {
      controller.require_isolation_of(@kernel.Cap::mint(), tx, owner.id)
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

      // Step 4: Orphaned-record guard for a target on rows (prior to freshness check and async_return)
      match entry.def.target.host_columns() {
        Some((entity, _)) =>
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
              let host_row = if controller
                .storage(@kernel.Cap::mint())
                .table_map(@kernel.Cap::mint())
                .is_relation_or_relation_view(entity) {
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
              if host_row is Some(host) {
                records.has_read(@kernel.Cap::mint(), entity, host)
              } else {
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
        None => ()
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
      let comp_ctx = controller.rebuild_context(
        @kernel.Cap::mint(),
        tx~,
        now_ms=controller.now_ms(),
        owner~,
      )
      // Both the writes `async_return` made through its context and those of
      // the result it gives, in write order.
      let emitted = records.events
      errdefer emitted.append(
        comp_ctx.take_recorded_events(@kernel.Cap::mint()),
      )
      let apply_res = lend_to_definition(comp_ctx, owner.id, "async_return", lent => {
        let rctx : AsyncReturnContext = {
          comp_ctx: lent,
          isolation,
          attempt,
          host_id: task.host_record_id,
        }
        (entry.def.async_return)(rctx, task.result, task.args)
      })
      apply_return_result_in_tx(
        owner.id,
        comp_ctx,
        entry.def.target,
        task.host_record_id,
        apply_res,
      )
      // Before what follows from the result: that may delete the tasks of the host that are not
      // applied yet, and this one is.
      mark_task_status_in_tx(
        tx,
        entry.task_table_name,
        task_id,
        AsyncTaskStatus::Applied,
      )
      emitted.append(comp_ctx.take_recorded_events(@kernel.Cap::mint()))
      controller.propagate_mutations_in_tx(
        @kernel.Cap::mint(),
        tx,
        emitted,
        from_computation_id=Some(owner.id),
        run_before_commit=false,
        now_ms=Some(comp_ctx.now_ms),
      )
      controller.notify_before_commit_in_tx(@kernel.Cap::mint(), tx, emitted)
      (AsyncReturnOutcome::Applied(post_commit_failures=[]), emitted)
    },
    options~,
  ) catch {
    err => raise AsyncError::Runtime(err)
  }
  committed.then(async fn(done) noraise {
    let ((outcome, emitted), _, _) = done
    if outcome is Applied(post_commit_failures~) {
      post_commit_failures.append(
        controller.notify_after_commit(
          op_name + ":" + task_id.to_string(),
          @kept_events.KeptEvents::new(emitted),
        ),
      )
    }
    outcome
  })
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
  fields.set("args", @driver.SqlValue::Text(@text.json_text(task.args)))
  match task.result {
    Some(r) => fields.set("result", @driver.SqlValue::Text(@text.json_text(r)))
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
  computation : String,
  statuses : Array[AsyncTaskStatus],
  use_for_update : Bool,
  on_tasks_deleted : (async (AsyncCleanupHookContext) -> Unit)?,
  tx : &@driver.TransactionConn,
  isolation : @driver.IsolationLevel,
  attempt : Int32,
  deleted_events : Array[@storage.RecordMutationEvent],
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
  // Counted before the callback has the list
  let removed = deleted_tasks.length().to_int64()
  if removed > 0L {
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
        let storage = controller.storage(@kernel.Cap::mint())
        let reads = @runtime.HandlerReads::within(
          @kernel.Cap::mint(),
          storage,
          tx,
        )
        let hook_ctx : AsyncCleanupHookContext = {
          reads,
          storage,
          tx,
          isolation,
          attempt,
          computation_id: entry.def.id,
          task_table_name: entry.task_table_name,
          deleted_tasks,
        }
        cb(hook_ctx) catch {
          err =>
            raise reads.redact(
              @kernel.Cap::mint(),
              lift_async_callback_error(computation, err),
            )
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

  (removed, deleted_events)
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
        @driver.DriverError::ConnectionBusy(msg) =>
          "DriverError::ConnectionBusy: " + msg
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
/// - Works on the definitions registered when it is called. One that is registered while it
///   runs is left for the next call.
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
  let options = options.detached()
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

  let declared = controller_tables(controller)
  let entries = self.admit_all(declared)
  let use_for_update = controller.capabilities().supports_for_update
  let reports : Array[AsyncCleanupTableReport] = []
  let failures : Array[AsyncCleanupFailure] = []

  for entry in entries {
    let op_name = "cleanup_async_tasks:" + entry.task_table_name
    try {
      let committed = controller.run_in_retryable_framework_transaction(
        @kernel.Cap::mint(),
        op_name,
        async fn(tx, isolation, attempt, records) {
          cleanup_single_task_table_in_tx(
            controller,
            entry,
            declared.computation_id(entry),
            dedup_statuses,
            use_for_update,
            on_tasks_deleted,
            tx,
            isolation,
            attempt,
            records.events,
          )
        },
        options~,
      )
      committed.then(async fn(done) noraise {
        let ((removed, deleted_events), _, _) = done
        reports.push({
          computation_id: entry.def.id,
          task_table_name: entry.task_table_name,
          removed,
          post_commit_failures: if deleted_events.is_empty() {
            []
          } else {
            controller.notify_after_commit(
              op_name,
              @kept_events.KeptEvents::new(deleted_events),
            )
          },
        })
      })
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
