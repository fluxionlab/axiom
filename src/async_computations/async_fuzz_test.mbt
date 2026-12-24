///|
priv struct AsyncFuzzRng {
  mut state : UInt32
}

///|
fn AsyncFuzzRng::new(seed : Int32) -> AsyncFuzzRng {
  let u = seed.reinterpret_as_uint()
  { state: u * 0x9E3779B9U + 0x7F4A7C15U, }
}

///|
fn AsyncFuzzRng::next_u32(self : AsyncFuzzRng) -> UInt32 {
  self.state = self.state + 0x6D2B79F5U
  let mut t = self.state
  t = (t ^ (t >> 15)) * (t | 1U)
  t = t ^ (t + (t ^ (t >> 7)) * (t | 61U))
  t ^ (t >> 14)
}

///|
fn AsyncFuzzRng::next_int(self : AsyncFuzzRng, bound : Int32) -> Int32 {
  if bound <= 1 {
    return 0
  }
  (self.next_u32() % bound.reinterpret_as_uint()).reinterpret_as_int()
}

///|
fn AsyncFuzzRng::chance(
  self : AsyncFuzzRng,
  numerator : Int32,
  denominator : Int32,
) -> Bool {
  self.next_int(denominator) < numerator
}

///|
fn[T] AsyncFuzzRng::pick(self : AsyncFuzzRng, items : Array[T]) -> T {
  items[self.next_int(items.length())]
}

///|
fn async_fuzz_seed_count() -> Int32 {
  match @driver.get_env("AXIOM_ASYNC_FUZZ_SEEDS") {
    Some(raw) => {
      let trimmed = raw.trim().to_owned()
      if trimmed.length() == 0 {
        return 40
      }
      let mut acc = 0
      let mut ok = true
      for ch in trimmed {
        if ch >= '0' && ch <= '9' {
          acc = acc * 10 + (ch.to_int() - '0'.to_int())
        } else {
          ok = false
          break
        }
      }
      if ok && acc > 0 {
        acc
      } else {
        40
      }
    }
    None => 40
  }
}

///|
async fn async_fuzz_reset_pg_schema(pg : &@driver.DatabaseDriver) -> Unit {
  let _ = pg.execute("DROP SCHEMA IF EXISTS public CASCADE", [])
  let _ = pg.execute("CREATE SCHEMA public", [])
}

///|
#derive(Eq)
priv enum AsyncFuzzFault {
  NoFault
  SkipInvalidation
  WrongInvalidationScope
  StaleApplyAllowed
  OrphanApplyAllowed
  CleanupMissingPartitionGuard
}

///|
#derive(Eq)
priv enum FuzzTableKind {
  Property
  Global
}

///|
priv struct FuzzHostState {
  mut input : Int64
  mut mode : String
}

///|
priv struct OracleTask {
  seq : Int64
  mut real_id : Int64
  partition : String
  mut status : @async_computations.AsyncTaskStatus
  arg_value : Int64
  mut result : String?
  mut linked_to : String?
}

///|
priv struct OracleTarget {
  table : FuzzTableKind
  task_index : Int32
  real_id : Int64
  arg_value : Int64
  status_before : @async_computations.AsyncTaskStatus
  scope_label : String
}

///|
priv struct DeletedTaskRef {
  table : FuzzTableKind
  real_id : Int64
}

///|
priv struct AsyncFuzzCoverage {
  mut custom_key_seeds : Int32
  mut default_key_seeds : Int32
  mut creates : Int32
  mut updates : Int32
  mut same_value_updates : Int32
  mut deletes : Int32
  mut worker_completes : Int32
  mut return_applied : Int32
  mut return_stale_task : Int32
  mut return_orphaned_record : Int32
  mut return_task_not_success : Int32
  mut return_already_handled : Int32
  mut stale_blind_writes : Int32
  mut cleanups : Int32
  mut cleanup_removed_rows : Int64
  mut cleanup_protected_skips : Int32
}

///|
fn AsyncFuzzCoverage::new() -> AsyncFuzzCoverage {
  {
    custom_key_seeds: 0,
    default_key_seeds: 0,
    creates: 0,
    updates: 0,
    same_value_updates: 0,
    deletes: 0,
    worker_completes: 0,
    return_applied: 0,
    return_stale_task: 0,
    return_orphaned_record: 0,
    return_task_not_success: 0,
    return_already_handled: 0,
    stale_blind_writes: 0,
    cleanups: 0,
    cleanup_removed_rows: 0L,
    cleanup_protected_skips: 0,
  }
}

///|
fn assert_full_fuzz_coverage(
  cov : AsyncFuzzCoverage,
  db_label : String,
) -> Unit raise {
  assert_true(
    cov.custom_key_seeds > 0,
    msg=db_label + ": custom_key_seeds == 0",
  )
  assert_true(
    cov.default_key_seeds > 0,
    msg=db_label + ": default_key_seeds == 0",
  )
  assert_true(cov.creates > 0, msg=db_label + ": creates == 0")
  assert_true(cov.updates > 0, msg=db_label + ": updates == 0")
  assert_true(
    cov.same_value_updates > 0,
    msg=db_label + ": same_value_updates == 0",
  )
  assert_true(cov.deletes > 0, msg=db_label + ": deletes == 0")
  assert_true(
    cov.worker_completes > 0,
    msg=db_label + ": worker_completes == 0",
  )
  assert_true(cov.return_applied > 0, msg=db_label + ": return_applied == 0")
  assert_true(
    cov.return_stale_task > 0,
    msg=db_label + ": return_stale_task == 0",
  )
  assert_true(
    cov.return_orphaned_record > 0,
    msg=db_label + ": return_orphaned_record == 0",
  )
  assert_true(
    cov.return_task_not_success > 0,
    msg=db_label + ": return_task_not_success == 0",
  )
  assert_true(
    cov.return_already_handled > 0,
    msg=db_label + ": return_already_handled == 0",
  )
  assert_true(
    cov.stale_blind_writes > 0,
    msg=db_label + ": stale_blind_writes == 0",
  )
  assert_true(cov.cleanups > 0, msg=db_label + ": cleanups == 0")
  assert_true(
    cov.cleanup_removed_rows > 0L,
    msg=db_label + ": cleanup_removed_rows == 0",
  )
  assert_true(
    cov.cleanup_protected_skips > 0,
    msg=db_label + ": cleanup_protected_skips == 0",
  )
}

///|
/// Independent pure in-memory state-model oracle for the cross-transaction async
/// computation lifecycle (Property + Global scopes, 4 return modes, custom vs default
/// freshnessKey partitioning, data-context physical invalidation, 1:1 host link
/// displacement, host-delete orphan parking, and anti-resurrection cleanup).
priv struct AsyncLifecycleOracle {
  use_custom_keys : Bool
  dict_name : String
  fault : AsyncFuzzFault
  hosts : Map[String, FuzzHostState]
  host_order : Array[String]
  property_values : Map[String, String?]
  mut property_tasks : Array[OracleTask]
  mut global_value : String?
  mut global_tasks : Array[OracleTask]
  mut next_seq : Int64
  mut max_seen_prop_id : Int64
  mut max_seen_global_id : Int64
}

///|
fn AsyncLifecycleOracle::new(
  use_custom_keys : Bool,
  dict_name : String,
  fault : AsyncFuzzFault,
) -> AsyncLifecycleOracle {
  {
    use_custom_keys,
    dict_name,
    fault,
    hosts: Map([]),
    host_order: [],
    property_values: Map([]),
    property_tasks: [],
    global_value: None,
    global_tasks: [],
    next_seq: 1L,
    max_seen_prop_id: 0L,
    max_seen_global_id: 0L,
  }
}

///|
fn AsyncLifecycleOracle::alloc_seq(self : AsyncLifecycleOracle) -> Int64 {
  let s = self.next_seq
  self.next_seq = self.next_seq + 1L
  s
}

///|
fn AsyncLifecycleOracle::produce_sync_property(
  self : AsyncLifecycleOracle,
  host_id : String,
  value : String,
) -> Unit {
  if self.fault == AsyncFuzzFault::SkipInvalidation {
    // Injected fault: skip physical deletion of unapplied rows on Sync/Resolved.
    ()
  } else if self.fault == AsyncFuzzFault::WrongInvalidationScope {
    // Injected fault: invalidate by default freshnessKey (host_id) instead of data context (host_record_id).
    let kept : Array[OracleTask] = []
    for t in self.property_tasks {
      let is_open = t.status == @async_computations.AsyncTaskStatus::Pending ||
        t.status == @async_computations.AsyncTaskStatus::Success
      if !(t.partition == host_id && is_open) {
        kept.push(t)
      }
    }
    self.property_tasks = kept
  } else {
    let kept : Array[OracleTask] = []
    for t in self.property_tasks {
      let is_open = t.status == @async_computations.AsyncTaskStatus::Pending ||
        t.status == @async_computations.AsyncTaskStatus::Success
      if !(t.linked_to == Some(host_id) && is_open) {
        kept.push(t)
      }
    }
    self.property_tasks = kept
  }
  self.property_values.set(host_id, Some(value))
}

///|
fn AsyncLifecycleOracle::produce_async_property(
  self : AsyncLifecycleOracle,
  host_id : String,
  input_val : Int64,
  partition : String,
) -> Unit {
  // 1:1 host link displacement: detach any previously linked task for this host.
  for t in self.property_tasks {
    if t.linked_to == Some(host_id) {
      t.linked_to = None
    }
  }
  self.property_tasks.push({
    seq: self.alloc_seq(),
    real_id: 0L,
    partition,
    status: @async_computations.AsyncTaskStatus::Pending,
    arg_value: input_val,
    result: None,
    linked_to: Some(host_id),
  })
}

///|
fn AsyncLifecycleOracle::recompute_property(
  self : AsyncLifecycleOracle,
  host_id : String,
) -> Unit {
  match self.hosts.get(host_id) {
    None => ()
    Some(h) =>
      if h.mode == "sync" {
        self.produce_sync_property(host_id, "sync:" + h.input.to_string())
      } else if h.mode == "resolved" {
        self.produce_sync_property(
          host_id,
          "ret(res:" + h.input.to_string() + ")",
        )
      } else if h.mode == "async" {
        let partition = if self.use_custom_keys {
          "crawl-" + h.input.to_string()
        } else {
          host_id
        }
        self.produce_async_property(host_id, h.input, partition)
      } else {
        // skip: no-op
        ()
      }
  }
}

///|
fn AsyncLifecycleOracle::produce_global_sync(
  self : AsyncLifecycleOracle,
  value : String,
) -> Unit {
  if self.fault == AsyncFuzzFault::SkipInvalidation {
    ()
  } else if self.fault == AsyncFuzzFault::WrongInvalidationScope {
    // Injected fault: invalidate only rows with default freshnessKey (dict_name) instead of whole table.
    let kept : Array[OracleTask] = []
    for t in self.global_tasks {
      let is_open = t.status == @async_computations.AsyncTaskStatus::Pending ||
        t.status == @async_computations.AsyncTaskStatus::Success
      if !(t.partition == self.dict_name && is_open) {
        kept.push(t)
      }
    }
    self.global_tasks = kept
  } else {
    let kept : Array[OracleTask] = []
    for t in self.global_tasks {
      if t.status.is_terminal() {
        kept.push(t)
      }
    }
    self.global_tasks = kept
  }
  self.global_value = Some(value)
}

///|
fn AsyncLifecycleOracle::recompute_global(self : AsyncLifecycleOracle) -> Unit {
  let mut sum = 0L
  for hid in self.host_order {
    match self.hosts.get(hid) {
      Some(h) => sum = sum + h.input
      None => ()
    }
  }
  let branch = (sum % 4L + 4L) % 4L
  if branch == 0L {
    self.produce_global_sync("gsync:" + sum.to_string())
  } else if branch == 1L {
    self.produce_global_sync("ret(gres:" + sum.to_string() + ")")
  } else if branch == 2L {
    let partition = if self.use_custom_keys {
      "g-" + sum.to_string()
    } else {
      self.dict_name
    }
    self.global_tasks.push({
      seq: self.alloc_seq(),
      real_id: 0L,
      partition,
      status: @async_computations.AsyncTaskStatus::Pending,
      arg_value: sum,
      result: None,
      linked_to: None,
    })
  } else {
    // branch == 3L: skip
    ()
  }
}

///|
fn AsyncLifecycleOracle::register_create(
  self : AsyncLifecycleOracle,
  host_id : String,
  input_val : Int64,
  mode : String,
) -> Unit {
  self.hosts.set(host_id, { input: input_val, mode, })
  self.host_order.push(host_id)
  self.property_values.set(host_id, None)
  self.recompute_property(host_id)
  self.recompute_global()
}

///|
fn AsyncLifecycleOracle::register_update(
  self : AsyncLifecycleOracle,
  host_id : String,
  new_input : Int64?,
  new_mode : String?,
) -> Unit {
  match self.hosts.get(host_id) {
    None => ()
    Some(h) => {
      let input_changed = match new_input {
        Some(v) => v != h.input
        None => false
      }
      let mode_changed = match new_mode {
        Some(m) => m != h.mode
        None => false
      }
      match new_input {
        Some(v) => h.input = v
        None => ()
      }
      match new_mode {
        Some(m) => h.mode = m
        None => ()
      }
      if input_changed || mode_changed {
        self.recompute_property(host_id)
      }
      if input_changed {
        self.recompute_global()
      }
    }
  }
}

///|
fn AsyncLifecycleOracle::register_delete(
  self : AsyncLifecycleOracle,
  host_id : String,
) -> Unit {
  self.hosts.remove(host_id)
  self.property_values.remove(host_id)
  let next_order : Array[String] = []
  for hid in self.host_order {
    if hid != host_id {
      next_order.push(hid)
    }
  }
  self.host_order.clear()
  for hid in next_order {
    self.host_order.push(hid)
  }
  // Detach linked tasks for the deleted host (parked as orphans).
  for t in self.property_tasks {
    if t.linked_to == Some(host_id) {
      t.linked_to = None
    }
  }
  self.recompute_global()
}

///|
fn AsyncLifecycleOracle::is_latest_in_partition(
  self : AsyncLifecycleOracle,
  table : FuzzTableKind,
  task_seq : Int64,
  partition : String,
) -> Bool {
  let pool = match table {
    FuzzTableKind::Property => self.property_tasks
    FuzzTableKind::Global => self.global_tasks
  }
  let mut max_seq = -1L
  for t in pool {
    if t.partition == partition && t.seq > max_seq {
      max_seq = t.seq
    }
  }
  task_seq == max_seq
}

///|
fn AsyncLifecycleOracle::worker_complete(
  self : AsyncLifecycleOracle,
  table : FuzzTableKind,
  task_index : Int32,
  result_str : String,
) -> Unit {
  let pool = match table {
    FuzzTableKind::Property => self.property_tasks
    FuzzTableKind::Global => self.global_tasks
  }
  pool[task_index].status = @async_computations.AsyncTaskStatus::Success
  pool[task_index].result = Some(result_str)
}

///|
fn AsyncLifecycleOracle::daemon_return(
  self : AsyncLifecycleOracle,
  table : FuzzTableKind,
  task_index : Int32,
) -> @async_computations.AsyncReturnOutcome {
  let pool = match table {
    FuzzTableKind::Property => self.property_tasks
    FuzzTableKind::Global => self.global_tasks
  }
  let task = pool[task_index]
  if task.status.is_terminal() {
    return @async_computations.AsyncReturnOutcome::Skipped(
      @async_computations.AsyncReturnSkipReason::AlreadyHandled,
    )
  }
  if table == FuzzTableKind::Property &&
    task.linked_to is None &&
    self.fault != AsyncFuzzFault::OrphanApplyAllowed {
    task.status = @async_computations.AsyncTaskStatus::Skipped
    return @async_computations.AsyncReturnOutcome::Skipped(
      @async_computations.AsyncReturnSkipReason::OrphanedRecord,
    )
  }
  if self.fault != AsyncFuzzFault::StaleApplyAllowed &&
    !self.is_latest_in_partition(table, task.seq, task.partition) {
    task.status = @async_computations.AsyncTaskStatus::Skipped
    return @async_computations.AsyncReturnOutcome::Skipped(
      @async_computations.AsyncReturnSkipReason::StaleTask,
    )
  }
  if task.status != @async_computations.AsyncTaskStatus::Success {
    return @async_computations.AsyncReturnOutcome::Skipped(
      @async_computations.AsyncReturnSkipReason::TaskNotSuccess,
    )
  }
  task.status = @async_computations.AsyncTaskStatus::Applied
  let res_val = match task.result {
    Some(s) => "ret(" + s + ")"
    None => "ret(none)"
  }
  match table {
    FuzzTableKind::Property =>
      match task.linked_to {
        Some(hid) => self.property_values.set(hid, Some(res_val))
        None => ()
      }
    FuzzTableKind::Global => self.global_value = Some(res_val)
  }
  @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[])
}

///|
fn cleanup_oracle_pool(
  pool : Array[OracleTask],
  statuses : Array[@async_computations.AsyncTaskStatus],
  missing_guard : Bool,
) -> (Array[OracleTask], Int64, Array[Int64], Int32) {
  let live_partitions : Map[String, Bool] = Map([])
  if !missing_guard {
    for t in pool {
      if !t.status.is_terminal() {
        live_partitions.set(t.partition, true)
      }
    }
  }
  let kept : Array[OracleTask] = []
  let removed_ids : Array[Int64] = []
  let mut protected_skips = 0
  for t in pool {
    let status_matches = statuses.contains(t.status)
    let is_protected = live_partitions.contains(t.partition)
    if status_matches && is_protected {
      protected_skips = protected_skips + 1
    }
    let should_remove = status_matches && !is_protected
    if should_remove {
      if t.real_id > 0L {
        removed_ids.push(t.real_id)
      }
    } else {
      kept.push(t)
    }
  }
  (kept, removed_ids.length().to_int64(), removed_ids, protected_skips)
}

///|
fn AsyncLifecycleOracle::cleanup_tasks(
  self : AsyncLifecycleOracle,
  statuses : Array[@async_computations.AsyncTaskStatus],
) -> (Int64, Int64, Array[DeletedTaskRef], Int32) {
  let missing_guard = self.fault == AsyncFuzzFault::CleanupMissingPartitionGuard
  let (next_prop, prop_removed, prop_ids, prop_prot) = cleanup_oracle_pool(
    self.property_tasks,
    statuses,
    missing_guard,
  )
  let (next_glob, glob_removed, glob_ids, glob_prot) = cleanup_oracle_pool(
    self.global_tasks,
    statuses,
    missing_guard,
  )
  self.property_tasks = next_prop
  self.global_tasks = next_glob
  let deleted : Array[DeletedTaskRef] = []
  for id in prop_ids {
    deleted.push({ table: FuzzTableKind::Property, real_id: id, })
  }
  for id in glob_ids {
    deleted.push({ table: FuzzTableKind::Global, real_id: id, })
  }
  (prop_removed, glob_removed, deleted, prop_prot + glob_prot)
}

///|
fn AsyncLifecycleOracle::collect_targets(
  self : AsyncLifecycleOracle,
  statuses : Array[@async_computations.AsyncTaskStatus],
) -> Array[OracleTarget] {
  let out : Array[OracleTarget] = []
  for i = 0; i < self.property_tasks.length(); i = i + 1 {
    let t = self.property_tasks[i]
    if statuses.contains(t.status) {
      let host_lbl = match t.linked_to {
        Some(hid) => hid
        None => "orphan"
      }
      out.push({
        table: FuzzTableKind::Property,
        task_index: i,
        real_id: t.real_id,
        arg_value: t.arg_value,
        status_before: t.status,
        scope_label: "prop@" + host_lbl,
      })
    }
  }
  for i = 0; i < self.global_tasks.length(); i = i + 1 {
    let t = self.global_tasks[i]
    if statuses.contains(t.status) {
      out.push({
        table: FuzzTableKind::Global,
        task_index: i,
        real_id: t.real_id,
        arg_value: t.arg_value,
        status_before: t.status,
        scope_label: "global",
      })
    }
  }
  out
}

///|
fn AsyncLifecycleOracle::snapshot_open_real_ids(
  self : AsyncLifecycleOracle,
) -> (Array[Int64], Array[Int64]) {
  let prop_ids : Array[Int64] = []
  for t in self.property_tasks {
    if !t.status.is_terminal() && t.real_id > 0L {
      prop_ids.push(t.real_id)
    }
  }
  let glob_ids : Array[Int64] = []
  for t in self.global_tasks {
    if !t.status.is_terminal() && t.real_id > 0L {
      glob_ids.push(t.real_id)
    }
  }
  (prop_ids, glob_ids)
}

///|
fn AsyncLifecycleOracle::collect_newly_invalidated(
  self : AsyncLifecycleOracle,
  before : (Array[Int64], Array[Int64]),
  out : Array[DeletedTaskRef],
) -> Unit {
  let (before_prop, before_glob) = before
  let live_prop : Map[Int64, Bool] = Map([])
  for t in self.property_tasks {
    if t.real_id > 0L {
      live_prop.set(t.real_id, true)
    }
  }
  for id in before_prop {
    if !live_prop.contains(id) {
      out.push({ table: FuzzTableKind::Property, real_id: id, })
    }
  }
  let live_glob : Map[Int64, Bool] = Map([])
  for t in self.global_tasks {
    if t.real_id > 0L {
      live_glob.set(t.real_id, true)
    }
  }
  for id in before_glob {
    if !live_glob.contains(id) {
      out.push({ table: FuzzTableKind::Global, real_id: id, })
    }
  }
}

///|
fn opt_str_label(v : String?) -> String {
  match v {
    Some(s) => "Some(" + s + ")"
    None => "None"
  }
}

///|
fn opt_i64_label(v : Int64?) -> String {
  match v {
    Some(i) => "Some(" + i.to_string() + ")"
    None => "None"
  }
}

///|
fn format_prop_task_summary(
  tasks : Array[@async_computations.AsyncTaskRecord],
) -> String {
  let parts : Array[String] = []
  for t in tasks {
    let lnk = match t.host_record_id {
      Some(s) => s
      None => "orphan"
    }
    parts.push(
      "#" +
      t.id.to_string() +
      ":" +
      t.status.to_db_string() +
      "/" +
      t.freshness_key +
      "@" +
      lnk,
    )
  }
  "[" + parts.join(", ") + "]"
}

///|
fn format_oracle_task_summary(tasks : Array[OracleTask]) -> String {
  let parts : Array[String] = []
  for t in tasks {
    let lnk = match t.linked_to {
      Some(s) => s
      None => "orphan"
    }
    parts.push(
      "#" +
      t.real_id.to_string() +
      ":" +
      t.status.to_db_string() +
      "/" +
      t.partition +
      "@" +
      lnk,
    )
  }
  "[" + parts.join(", ") + "]"
}

///|
fn format_outcome_label(o : @async_computations.AsyncReturnOutcome) -> String {
  match o {
    @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]) =>
      "applied"
    @async_computations.AsyncReturnOutcome::Applied(..) =>
      "applied, and an error after the commit"
    @async_computations.AsyncReturnOutcome::Skipped(r) =>
      "skipped(" + r.to_reason_string() + ")"
  }
}

///|
fn format_op_log_tail(op_log : Array[String]) -> String {
  let start = if op_log.length() > 10 { op_log.length() - 10 } else { 0 }
  let tail : Array[String] = []
  for i = start; i < op_log.length(); i = i + 1 {
    tail.push(op_log[i])
  }
  tail.join(" | ")
}

///|
fn fuzz_fail(
  db_label : String,
  seed : Int32,
  step : Int32,
  use_custom_keys : Bool,
  detail : String,
  op_log : Array[String],
) -> Unit raise {
  let ck = if use_custom_keys { "true" } else { "false" }
  fail(
    "[async-fuzz db=" +
    db_label +
    " seed=" +
    seed.to_string() +
    " step=" +
    step.to_string() +
    " customKeys=" +
    ck +
    "] " +
    detail +
    " | op_log_tail: " +
    format_op_log_tail(op_log),
  )
}

///|
async fn run_async_fuzz_seed(
  db_label : String,
  driver : &@driver.DatabaseDriver,
  seed : Int32,
  ops_count : Int32,
  fault : AsyncFuzzFault,
  cov : AsyncFuzzCoverage,
  force_custom_keys~ : Bool? = None,
) -> Int32 {
  let rng = AsyncFuzzRng::new(seed)
  let use_custom_keys = match force_custom_keys {
    Some(v) => v
    None => rng.chance(1, 2)
  }
  if use_custom_keys {
    cov.custom_key_seeds = cov.custom_key_seeds + 1
  } else {
    cov.default_key_seeds = cov.default_key_seeds + 1
  }
  let host_name = "FuzzHost"
  let dict_name = "fuzz_global_out"
  let prop_comp_id = "prop:FuzzHost.output"
  let global_comp_id = "global:fuzz_global_out"

  let host_entity = @core.Entity::new(host_name, properties=[
    @core.Property::int("input", nullable=false),
    @core.Property::string("mode", nullable=false),
    @core.Property::string(
      "output",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Custom({
          name: "fuzz_async_prop",
          data_deps: [],
          event_deps: [],
          attribute_query: [],
          use_last_value: false,
          config: None,
          async_config: Some(@core.AsyncConfig::new()),
        }),
      ),
    ),
  ])
  let global_dict = @core.RealDictionary::new(
    dict_name,
    @core.ScalarType::String,
    computation=Some(
      @core.ComputationSpec::Custom({
        name: "fuzz_async_global",
        data_deps: [
          @core.DataDepSpec::new(
            "fuzzhost",
            RecordDep(
              record_name="FuzzHost",
              attribute_query=[],
              match_exp=None,
            ),
          ),
        ],
        event_deps: [],
        attribute_query: [],
        use_last_value: false,
        config: None,
        async_config: Some(@core.AsyncConfig::new()),
      }),
    ),
  )
  let schema = @core.Schema::new(entities=[host_entity], dictionaries=[
    global_dict,
  ])
  let controller = @runtime.Controller::new(schema, driver)
  let engine = @async_computations.AsyncComputationEngine::new()

  let prop_def = @async_computations.AsyncComputationDef::new(
    prop_comp_id,
    @runtime.ComputationTarget::Property(entity=host_name, property="output"),
    data_dep_sources=[host_name, host_name + ".input", host_name + ".mode"],
    watched_properties=Map([(host_name, ["input", "mode"])]),
    compute=async fn(ctx, host_id) {
      let rid = match host_id {
        Some(id) => id
        None => return @async_computations.AsyncComputeOutcome::Skip
      }
      let rec = ctx.find_one(
        host_name,
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
      )
      match rec {
        None => @async_computations.AsyncComputeOutcome::Skip
        Some(row) => {
          let input_val = match row.get("input") {
            Some(@driver.SqlValue::Int(i)) => i
            _ => 0L
          }
          let mode = match row.get("mode") {
            Some(@driver.SqlValue::Text(s)) => s
            _ => "skip"
          }
          if mode == "sync" {
            @async_computations.AsyncComputeOutcome::SyncValue(
              @driver.SqlValue::Text("sync:" + input_val.to_string()),
            )
          } else if mode == "resolved" {
            let args_map : Map[String, Json] = Map([])
            args_map.set("via", Json::string("resolved"))
            if use_custom_keys {
              args_map.set(
                "freshnessKey",
                Json::string("crawl-" + input_val.to_string()),
              )
            }
            @async_computations.AsyncComputeOutcome::Resolved(
              result=Json::string("res:" + input_val.to_string()),
              args=Json::object(args_map),
            )
          } else if mode == "async" {
            let fk : String? = if use_custom_keys {
              Some("crawl-" + input_val.to_string())
            } else {
              None
            }
            @async_computations.AsyncComputeOutcome::Async(
              args=Json::object(
                Map([("input", Json::number(input_val.to_double()))]),
              ),
              freshness_key=fk,
            )
          } else {
            @async_computations.AsyncComputeOutcome::Skip
          }
        }
      }
    },
    async_return=fn(_rctx, result, _args) {
      let s = match result {
        Some(String(v)) => v
        _ => "none"
      }
      @async_computations.AsyncReturnApplyResult::Value(
        @driver.SqlValue::Text("ret(" + s + ")"),
      )
    },
  )

  let global_def = @async_computations.AsyncComputationDef::new(
    global_comp_id,
    @runtime.ComputationTarget::Global(dict_name),
    data_dep_sources=[host_name, host_name + ".input"],
    watched_properties=Map([(host_name, ["input"])]),
    compute=async fn(ctx, _host_id) {
      let rows = ctx.find_records(host_name)
      let mut sum = 0L
      for r in rows {
        match r.get("input") {
          Some(@driver.SqlValue::Int(i)) => sum = sum + i
          _ => ()
        }
      }
      let branch = (sum % 4L + 4L) % 4L
      if branch == 0L {
        @async_computations.AsyncComputeOutcome::SyncValue(
          @driver.SqlValue::Text("gsync:" + sum.to_string()),
        )
      } else if branch == 1L {
        let args_map : Map[String, Json] = Map([])
        args_map.set("via", Json::string("g"))
        if use_custom_keys {
          args_map.set("freshnessKey", Json::string("g-" + sum.to_string()))
        }
        @async_computations.AsyncComputeOutcome::Resolved(
          result=Json::string("gres:" + sum.to_string()),
          args=Json::object(args_map),
        )
      } else if branch == 2L {
        let fk : String? = if use_custom_keys {
          Some("g-" + sum.to_string())
        } else {
          None
        }
        @async_computations.AsyncComputeOutcome::Async(
          args=Json::object(Map([("sum", Json::number(sum.to_double()))])),
          freshness_key=fk,
        )
      } else {
        @async_computations.AsyncComputeOutcome::Skip
      }
    },
    async_return=fn(_rctx, result, _args) {
      let s = match result {
        Some(String(v)) => v
        _ => "none"
      }
      @async_computations.AsyncReturnApplyResult::Value(
        @driver.SqlValue::Text("ret(" + s + ")"),
      )
    },
  )

  engine.register(prop_def)
  engine.register(global_def)
  engine.attach(controller)
  controller.setup()

  let oracle = AsyncLifecycleOracle::new(use_custom_keys, dict_name, fault)
  let op_log : Array[String] = []
  let deleted_tasks : Array[DeletedTaskRef] = []

  let reconcile_all = async fn(step : Int32, context : String) {
    // 1. Reconcile live host records and their derived `output` property
    let db_hosts = controller.find_records(host_name)
    if db_hosts.length() != oracle.hosts.length() {
      fuzz_fail(
        db_label,
        seed,
        step,
        use_custom_keys,
        context +
        ": host count DB=" +
        db_hosts.length().to_string() +
        " vs oracle=" +
        oracle.hosts.length().to_string(),
        op_log,
      )
    }
    for row in db_hosts {
      let hid = row.id().unwrap()
      let actual_out : String? = match row.get("output") {
        Some(@driver.SqlValue::Text(s)) => Some(s)
        Some(@driver.SqlValue::Null) | None => None
        _ => Some("<non-text>")
      }
      let expected_out : String? = match oracle.property_values.get(hid) {
        Some(v) => v
        None => None
      }
      if actual_out != expected_out {
        fuzz_fail(
          db_label,
          seed,
          step,
          use_custom_keys,
          context +
          ": host #" +
          hid +
          " output DB=" +
          opt_str_label(actual_out) +
          " vs oracle=" +
          opt_str_label(expected_out),
          op_log,
        )
      }
    }

    // 2. Reconcile global dictionary visible value
    let actual_glob : String? = match controller.get_global_value(dict_name) {
      Some(@driver.SqlValue::Text(s)) => Some(s)
      Some(@driver.SqlValue::Null) | None => None
      _ => Some("<non-text>")
    }
    if actual_glob != oracle.global_value {
      fuzz_fail(
        db_label,
        seed,
        step,
        use_custom_keys,
        context +
        ": global dict DB=" +
        opt_str_label(actual_glob) +
        " vs oracle=" +
        opt_str_label(oracle.global_value),
        op_log,
      )
    }

    // 3. Reconcile Property task table row-by-row (ordered by id ASC, incl. orphan bucket)
    let prop_rows = engine.list_tasks(driver, prop_comp_id)
    if prop_rows.length() != oracle.property_tasks.length() {
      fuzz_fail(
        db_label,
        seed,
        step,
        use_custom_keys,
        context +
        ": property task count DB=" +
        prop_rows.length().to_string() +
        " vs oracle=" +
        oracle.property_tasks.length().to_string() +
        " | DB=" +
        format_prop_task_summary(prop_rows) +
        " | oracle=" +
        format_oracle_task_summary(oracle.property_tasks),
        op_log,
      )
    }
    let mut prev_pid = 0L
    for i = 0; i < prop_rows.length(); i = i + 1 {
      let row = prop_rows[i]
      let task = oracle.property_tasks[i]
      if row.id <= prev_pid {
        fuzz_fail(
          db_label,
          seed,
          step,
          use_custom_keys,
          context +
          ": property task id not strictly ascending at idx=" +
          i.to_string() +
          " (" +
          row.id.to_string() +
          " <= " +
          prev_pid.to_string() +
          ")",
          op_log,
        )
      }
      prev_pid = row.id
      if task.real_id == 0L {
        if row.id <= oracle.max_seen_prop_id {
          fuzz_fail(
            db_label,
            seed,
            step,
            use_custom_keys,
            context +
            ": property task id reused/non-monotonic: new id=" +
            row.id.to_string() +
            " <= max_seen=" +
            oracle.max_seen_prop_id.to_string(),
            op_log,
          )
        }
        task.real_id = row.id
        oracle.max_seen_prop_id = row.id
      } else if row.id != task.real_id {
        fuzz_fail(
          db_label,
          seed,
          step,
          use_custom_keys,
          context +
          ": property task #" +
          i.to_string() +
          " id mismatch DB=" +
          row.id.to_string() +
          " vs oracle=" +
          task.real_id.to_string(),
          op_log,
        )
      }
      if row.status != task.status ||
        row.freshness_key != task.partition ||
        row.host_record_id != task.linked_to {
        fuzz_fail(
          db_label,
          seed,
          step,
          use_custom_keys,
          context +
          ": property task #" +
          i.to_string() +
          " mismatch DB=(" +
          row.status.to_db_string() +
          "/" +
          row.freshness_key +
          "@" +
          row.host_record_id.unwrap_or("orphan") +
          ") vs oracle=(" +
          task.status.to_db_string() +
          "/" +
          task.partition +
          "@" +
          task.linked_to.unwrap_or("orphan") +
          ")",
          op_log,
        )
      }
    }

    // 4. Reconcile Global task table row-by-row (ordered by id ASC)
    let glob_rows = engine.list_tasks(driver, global_comp_id)
    if glob_rows.length() != oracle.global_tasks.length() {
      fuzz_fail(
        db_label,
        seed,
        step,
        use_custom_keys,
        context +
        ": global task count DB=" +
        glob_rows.length().to_string() +
        " vs oracle=" +
        oracle.global_tasks.length().to_string() +
        " | DB=" +
        format_prop_task_summary(glob_rows) +
        " | oracle=" +
        format_oracle_task_summary(oracle.global_tasks),
        op_log,
      )
    }
    let mut prev_gid = 0L
    for i = 0; i < glob_rows.length(); i = i + 1 {
      let row = glob_rows[i]
      let task = oracle.global_tasks[i]
      if row.id <= prev_gid {
        fuzz_fail(
          db_label,
          seed,
          step,
          use_custom_keys,
          context +
          ": global task id not strictly ascending at idx=" +
          i.to_string(),
          op_log,
        )
      }
      prev_gid = row.id
      if task.real_id == 0L {
        if row.id <= oracle.max_seen_global_id {
          fuzz_fail(
            db_label,
            seed,
            step,
            use_custom_keys,
            context +
            ": global task id reused/non-monotonic: new id=" +
            row.id.to_string() +
            " <= max_seen=" +
            oracle.max_seen_global_id.to_string(),
            op_log,
          )
        }
        task.real_id = row.id
        oracle.max_seen_global_id = row.id
      } else if row.id != task.real_id {
        fuzz_fail(
          db_label,
          seed,
          step,
          use_custom_keys,
          context +
          ": global task #" +
          i.to_string() +
          " id mismatch DB=" +
          row.id.to_string() +
          " vs oracle=" +
          task.real_id.to_string(),
          op_log,
        )
      }
      if row.status != task.status || row.freshness_key != task.partition {
        fuzz_fail(
          db_label,
          seed,
          step,
          use_custom_keys,
          context +
          ": global task #" +
          i.to_string() +
          " mismatch DB=(" +
          row.status.to_db_string() +
          "/" +
          row.freshness_key +
          ") vs oracle=(" +
          task.status.to_db_string() +
          "/" +
          task.partition +
          ")",
          op_log,
        )
      }
    }
  }

  reconcile_all(0, "after_setup")

  let mode_menu : Array[String] = ["sync", "resolved", "async", "skip"]
  // Weighted op menu: create=0, update=1, delete=2, workerComplete=3,
  // daemonReturn=4, daemonReturnRaw=5, staleBlindWrite=6, cleanup=7
  let op_menu : Array[Int32] = [0, 0, 1, 1, 1, 2, 3, 3, 4, 4, 4, 5, 6, 7, 7]

  let op_feasible = fn(op : Int32) -> Bool {
    if op == 0 {
      oracle.host_order.length() < 6
    } else if op == 1 || op == 2 {
      oracle.host_order.length() > 0
    } else if op == 3 {
      oracle
      .collect_targets([@async_computations.AsyncTaskStatus::Pending])
      .length() >
      0
    } else if op == 4 {
      oracle
      .collect_targets([
        @async_computations.AsyncTaskStatus::Pending,
        @async_computations.AsyncTaskStatus::Success,
      ])
      .length() >
      0
    } else if op == 5 {
      oracle
      .collect_targets([
        @async_computations.AsyncTaskStatus::Applied,
        @async_computations.AsyncTaskStatus::Skipped,
      ])
      .length() >
      0
    } else if op == 6 {
      deleted_tasks.length() > 0
    } else {
      oracle
      .collect_targets([
        @async_computations.AsyncTaskStatus::Applied,
        @async_computations.AsyncTaskStatus::Skipped,
      ])
      .length() >
      0
    }
  }

  let mut executed = 0
  for step = 1; step <= ops_count; step = step + 1 {
    let mut op = if oracle.host_order.length() == 0 && step <= 2 {
      0
    } else {
      rng.pick(op_menu)
    }
    let mut attempt = 0
    while attempt < 10 && !op_feasible(op) {
      op = rng.pick(op_menu)
      attempt = attempt + 1
    }
    if !op_feasible(op) {
      op = if oracle.host_order.length() == 0 { 0 } else { 1 }
    }

    if op == 0 {
      // createHost
      let input_val = rng.next_int(8).to_int64()
      let mode = rng.pick(mode_menu)
      let before = oracle.snapshot_open_real_ids()
      let fields : Map[String, @driver.SqlValue] = Map([])
      fields.set("input", @driver.SqlValue::Int(input_val))
      fields.set("mode", @driver.SqlValue::Text(mode))
      let created = controller
        .test_writer(@test_support.TestCap::mint())
        .create_fact(host_name, fields)
      let hid = created.id().unwrap()
      oracle.register_create(hid, input_val, mode)
      oracle.collect_newly_invalidated(before, deleted_tasks)
      op_log.push(
        "s" +
        step.to_string() +
        ":create(" +
        hid +
        ",in=" +
        input_val.to_string() +
        ",m=" +
        mode +
        ")",
      )
      executed = executed + 1
      cov.creates = cov.creates + 1
      reconcile_all(step, "createHost")
    } else if op == 1 {
      // updateHost (includes intentional ~15% same-value no-op writes)
      let hid = rng.pick(oracle.host_order)
      let cur = oracle.hosts.get(hid).unwrap()
      let prev_in = cur.input
      let prev_mode = cur.mode
      let patch : Map[String, @driver.SqlValue] = Map([])
      let mut new_input : Int64? = None
      let mut new_mode : String? = None
      if rng.chance(15, 100) {
        patch.set("input", @driver.SqlValue::Int(cur.input))
        patch.set("mode", @driver.SqlValue::Text(cur.mode))
        new_input = Some(cur.input)
        new_mode = Some(cur.mode)
      } else {
        if rng.chance(65, 100) {
          let m = rng.pick(mode_menu)
          patch.set("mode", @driver.SqlValue::Text(m))
          new_mode = Some(m)
        }
        if rng.chance(55, 100) {
          let iv = rng.next_int(8).to_int64()
          patch.set("input", @driver.SqlValue::Int(iv))
          new_input = Some(iv)
        }
        if new_input is None && new_mode is None {
          let m = rng.pick(mode_menu)
          patch.set("mode", @driver.SqlValue::Text(m))
          new_mode = Some(m)
        }
      }
      let is_same_val = (match new_input {
          Some(v) => v == prev_in
          None => true
        }) &&
        (match new_mode {
          Some(m) => m == prev_mode
          None => true
        })
      let before = oracle.snapshot_open_real_ids()
      let _ = controller
        .test_writer(@test_support.TestCap::mint())
        .update_fact(
          host_name,
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(hid)),
          patch,
        )
      oracle.register_update(hid, new_input, new_mode)
      oracle.collect_newly_invalidated(before, deleted_tasks)
      op_log.push(
        "s" +
        step.to_string() +
        ":update(" +
        hid +
        ",in=" +
        opt_i64_label(new_input) +
        ",m=" +
        opt_str_label(new_mode) +
        ")",
      )
      executed = executed + 1
      cov.updates = cov.updates + 1
      if is_same_val {
        cov.same_value_updates = cov.same_value_updates + 1
      }
      reconcile_all(step, "updateHost")
    } else if op == 2 {
      // deleteHost
      let hid = rng.pick(oracle.host_order)
      let before = oracle.snapshot_open_real_ids()
      let _ = controller
        .test_writer(@test_support.TestCap::mint())
        .delete_fact(
          host_name,
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(hid)),
        )
      oracle.register_delete(hid)
      oracle.collect_newly_invalidated(before, deleted_tasks)
      op_log.push("s" + step.to_string() + ":delete(" + hid + ")")
      executed = executed + 1
      cov.deletes = cov.deletes + 1
      reconcile_all(step, "deleteHost")
    } else if op == 3 {
      // workerComplete
      let targets = oracle.collect_targets([
        @async_computations.AsyncTaskStatus::Pending,
      ])
      let target = rng.pick(targets)
      let (comp_id, res_str) = match target.table {
        FuzzTableKind::Property =>
          (prop_comp_id, "crawl:" + target.arg_value.to_string())
        FuzzTableKind::Global =>
          (global_comp_id, "gcrawl:" + target.arg_value.to_string())
      }
      let affected = engine.complete_task_as_worker(
        driver,
        comp_id,
        target.real_id,
        Json::string(res_str),
      )
      if affected != 1L {
        fuzz_fail(
          db_label,
          seed,
          step,
          use_custom_keys,
          "workerComplete expected rows_affected=1 for task #" +
          target.real_id.to_string() +
          " (" +
          target.scope_label +
          "), got " +
          affected.to_string(),
          op_log,
        )
      }
      oracle.worker_complete(target.table, target.task_index, res_str)
      op_log.push(
        "s" +
        step.to_string() +
        ":worker(" +
        target.scope_label +
        ",#" +
        target.real_id.to_string() +
        ")",
      )
      executed = executed + 1
      cov.worker_completes = cov.worker_completes + 1
      reconcile_all(step, "workerComplete")
    } else if op == 4 {
      // daemonReturn (on pending/success, including stale & orphan rows)
      let targets = oracle.collect_targets([
        @async_computations.AsyncTaskStatus::Pending,
        @async_computations.AsyncTaskStatus::Success,
      ])
      let target = rng.pick(targets)
      let comp_id = match target.table {
        FuzzTableKind::Property => prop_comp_id
        FuzzTableKind::Global => global_comp_id
      }
      let actual = engine.handle_async_return(
        controller,
        comp_id,
        target.real_id,
      )
      let expected = oracle.daemon_return(target.table, target.task_index)
      if actual != expected {
        fuzz_fail(
          db_label,
          seed,
          step,
          use_custom_keys,
          "daemonReturn(" +
          target.scope_label +
          ",#" +
          target.real_id.to_string() +
          ",before=" +
          target.status_before.to_db_string() +
          ") returned " +
          format_outcome_label(actual) +
          " vs oracle " +
          format_outcome_label(expected),
          op_log,
        )
      }
      match actual {
        @async_computations.AsyncReturnOutcome::Applied(post_commit_failures=[]) =>
          cov.return_applied = cov.return_applied + 1
        @async_computations.AsyncReturnOutcome::Skipped(
          @async_computations.AsyncReturnSkipReason::StaleTask,
        ) => cov.return_stale_task = cov.return_stale_task + 1
        @async_computations.AsyncReturnOutcome::Skipped(
          @async_computations.AsyncReturnSkipReason::OrphanedRecord,
        ) => cov.return_orphaned_record = cov.return_orphaned_record + 1
        @async_computations.AsyncReturnOutcome::Skipped(
          @async_computations.AsyncReturnSkipReason::TaskNotSuccess,
        ) => cov.return_task_not_success = cov.return_task_not_success + 1
        _ => ()
      }
      op_log.push(
        "s" +
        step.to_string() +
        ":return(" +
        target.scope_label +
        ",#" +
        target.real_id.to_string() +
        "->" +
        format_outcome_label(actual) +
        ")",
      )
      executed = executed + 1
      reconcile_all(step, "daemonReturn")
    } else if op == 5 {
      // daemonReturnRaw (duplicate delivery on terminal applied/skipped rows -> AlreadyHandled)
      let targets = oracle.collect_targets([
        @async_computations.AsyncTaskStatus::Applied,
        @async_computations.AsyncTaskStatus::Skipped,
      ])
      let target = rng.pick(targets)
      let comp_id = match target.table {
        FuzzTableKind::Property => prop_comp_id
        FuzzTableKind::Global => global_comp_id
      }
      let actual = engine.handle_async_return(
        controller,
        comp_id,
        target.real_id,
      )
      let expected = @async_computations.AsyncReturnOutcome::Skipped(
        @async_computations.AsyncReturnSkipReason::AlreadyHandled,
      )
      if actual != expected {
        fuzz_fail(
          db_label,
          seed,
          step,
          use_custom_keys,
          "daemonReturnRaw(" +
          target.scope_label +
          ",#" +
          target.real_id.to_string() +
          ",status=" +
          target.status_before.to_db_string() +
          ") returned " +
          format_outcome_label(actual) +
          " vs expected skipped(already-handled)",
          op_log,
        )
      }
      cov.return_already_handled = cov.return_already_handled + 1
      op_log.push(
        "s" +
        step.to_string() +
        ":returnRaw(" +
        target.scope_label +
        ",#" +
        target.real_id.to_string() +
        ")",
      )
      executed = executed + 1
      reconcile_all(step, "daemonReturnRaw")
    } else if op == 6 {
      // staleBlindWrite on physically deleted/cleaned task row -> 0 rows affected, zero resurrection, MissingTask
      let target = rng.pick(deleted_tasks)
      let comp_id = match target.table {
        FuzzTableKind::Property => prop_comp_id
        FuzzTableKind::Global => global_comp_id
      }
      let affected = engine.complete_task_as_worker(
        driver,
        comp_id,
        target.real_id,
        Json::string("STALE"),
      )
      if affected != 0L {
        fuzz_fail(
          db_label,
          seed,
          step,
          use_custom_keys,
          "staleBlindWrite on deleted task #" +
          target.real_id.to_string() +
          " affected " +
          affected.to_string() +
          " rows (expected 0)",
          op_log,
        )
      }
      let found = engine.find_task(driver, comp_id, target.real_id)
      if !(found is None) {
        fuzz_fail(
          db_label,
          seed,
          step,
          use_custom_keys,
          "staleBlindWrite resurrected deleted task #" +
          target.real_id.to_string(),
          op_log,
        )
      }
      let ret_missing = engine.handle_async_return(
        controller,
        comp_id,
        target.real_id,
      )
      if ret_missing !=
        @async_computations.AsyncReturnOutcome::Skipped(
          @async_computations.AsyncReturnSkipReason::MissingTask,
        ) {
        fuzz_fail(
          db_label,
          seed,
          step,
          use_custom_keys,
          "handle_async_return on deleted task #" +
          target.real_id.to_string() +
          " returned " +
          format_outcome_label(ret_missing) +
          " (expected skipped(missing-task))",
          op_log,
        )
      }
      cov.stale_blind_writes = cov.stale_blind_writes + 1
      op_log.push(
        "s" +
        step.to_string() +
        ":staleBlind(#" +
        target.real_id.to_string() +
        ")",
      )
      executed = executed + 1
      reconcile_all(step, "staleBlindWrite")
    } else {
      // cleanup_async_tasks with anti-stale-resurrection partition protection
      let mode_choice = rng.next_int(3)
      let statuses : Array[@async_computations.AsyncTaskStatus] = if mode_choice ==
        0 {
        [
          @async_computations.AsyncTaskStatus::Applied,
          @async_computations.AsyncTaskStatus::Skipped,
        ]
      } else if mode_choice == 1 {
        [@async_computations.AsyncTaskStatus::Applied]
      } else {
        [@async_computations.AsyncTaskStatus::Skipped]
      }
      let reports = engine.cleanup_async_tasks(controller, statuses~)
      let (exp_prop_rem, exp_glob_rem, cleaned_refs, prot_skips) = oracle.cleanup_tasks(
        statuses,
      )
      for r in cleaned_refs {
        deleted_tasks.push(r)
      }
      if reports.length() != 2 {
        fuzz_fail(
          db_label,
          seed,
          step,
          use_custom_keys,
          "cleanup_async_tasks expected 2 table reports, got " +
          reports.length().to_string(),
          op_log,
        )
      }
      if reports[0].computation_id != prop_comp_id ||
        reports[0].removed != exp_prop_rem {
        fuzz_fail(
          db_label,
          seed,
          step,
          use_custom_keys,
          "cleanup_async_tasks property removed DB=" +
          reports[0].removed.to_string() +
          " vs oracle=" +
          exp_prop_rem.to_string(),
          op_log,
        )
      }
      if reports[1].computation_id != global_comp_id ||
        reports[1].removed != exp_glob_rem {
        fuzz_fail(
          db_label,
          seed,
          step,
          use_custom_keys,
          "cleanup_async_tasks global removed DB=" +
          reports[1].removed.to_string() +
          " vs oracle=" +
          exp_glob_rem.to_string(),
          op_log,
        )
      }
      cov.cleanups = cov.cleanups + 1
      cov.cleanup_removed_rows = cov.cleanup_removed_rows +
        exp_prop_rem +
        exp_glob_rem
      cov.cleanup_protected_skips = cov.cleanup_protected_skips + prot_skips
      op_log.push(
        "s" +
        step.to_string() +
        ":cleanup(prop=-" +
        exp_prop_rem.to_string() +
        ",glob=-" +
        exp_glob_rem.to_string() +
        ")",
      )
      executed = executed + 1
      reconcile_all(step, "cleanupAsyncTasks")
    }
  }
  if executed == 0 && ops_count > 0 {
    fuzz_fail(db_label, seed, 0, use_custom_keys, "executed 0 ops", op_log)
  }
  executed
}

///|
async test "async_computation_generative_fuzz (mulberry32, SQLite & real PostgreSQL, 4 modes + custom freshnessKey + orphan + staleBlindWrite + cleanup reconciled against independent state-model oracle)" {
  let seeds = async_fuzz_seed_count()
  let ops_per_seed = 40

  // 1. SQLite: fresh in-memory DB per seed
  let sqlite_cov = AsyncFuzzCoverage::new()
  for seed = 1; seed <= seeds; seed = seed + 1 {
    let sqlite = @driver.SqliteDriver::open_memory()
    let drv : &@driver.DatabaseDriver = sqlite
    let executed = run_async_fuzz_seed(
      "sqlite",
      drv,
      seed,
      ops_per_seed,
      AsyncFuzzFault::NoFault,
      sqlite_cov,
    )
    assert_eq(executed, ops_per_seed)
    @driver.DatabaseDriver::close(sqlite)
  }
  assert_full_fuzz_coverage(sqlite_cov, "sqlite")

  // 2. Real PostgreSQL (127.0.0.1:55439): single isolated DB with per-seed schema reset
  @driver.with_isolated_pg_db("q06_c3_z1_fuzz", max_connections=4, async fn(
    pg,
  ) {
    let drv : &@driver.DatabaseDriver = pg
    let pg_cov = AsyncFuzzCoverage::new()
    for seed = 1; seed <= seeds; seed = seed + 1 {
      async_fuzz_reset_pg_schema(drv)
      let executed = run_async_fuzz_seed(
        "pg",
        drv,
        seed,
        ops_per_seed,
        AsyncFuzzFault::NoFault,
        pg_cov,
      )
      assert_eq(executed, ops_per_seed)
    }
    assert_full_fuzz_coverage(pg_cov, "pg")
    assert_eq(pg.active_tx_count(), 0)
    assert_eq(pg.in_flight_count(), 0)
  })
}

///|
async test "async_computation_generative_fuzz bad-truth sensitivity qualification (5 injected faults caught with seed and step on SQLite & real PostgreSQL)" {
  // Each entry: (fault_name, fault_variant, required_error_substring, force_custom_keys)
  let faults : Array[(String, AsyncFuzzFault, String, Bool?)] = [
    ("skip-invalidation", AsyncFuzzFault::SkipInvalidation, "task count", None),
    (
      "wrong-invalidation-scope",
      AsyncFuzzFault::WrongInvalidationScope,
      "task count",
      Some(true),
    ),
    (
      "stale-apply-allowed",
      AsyncFuzzFault::StaleApplyAllowed,
      "skipped(stale-task)",
      None,
    ),
    (
      "orphan-apply-allowed",
      AsyncFuzzFault::OrphanApplyAllowed,
      "skipped(orphaned-record)",
      None,
    ),
    (
      "cleanup-missing-partition-guard",
      AsyncFuzzFault::CleanupMissingPartitionGuard,
      "cleanup_async_tasks",
      None,
    ),
  ]

  // 1. Verify all 5 faults are caught deterministically with seed+step+expected invariant on SQLite
  for entry in faults {
    let (fault_name, fault, expected_sig, force_ck) = entry
    let mut caught = false
    let mut err_msg = ""
    let cov = AsyncFuzzCoverage::new()
    for seed = 1; seed <= 25 && !caught; seed = seed + 1 {
      let sqlite = @driver.SqliteDriver::open_memory()
      let drv : &@driver.DatabaseDriver = sqlite
      try {
        let _ = run_async_fuzz_seed(
          "sqlite-bad-truth",
          drv,
          seed,
          45,
          fault,
          cov,
          force_custom_keys=force_ck,
        )
      } catch {
        err => {
          caught = true
          err_msg = err.to_string()
        }
      }
      @driver.DatabaseDriver::close(sqlite)
    }
    assert_true(
      caught,
      msg="SQLite bad-truth fault '" +
        fault_name +
        "' was NOT caught by async_computation_generative_fuzz",
    )
    assert_true(
      err_msg.contains("[async-fuzz") &&
      err_msg.contains("seed=") &&
      err_msg.contains("step=") &&
      err_msg.contains(expected_sig),
      msg="SQLite bad-truth fault '" +
        fault_name +
        "' error lacked expected context (" +
        expected_sig +
        "): " +
        err_msg,
    )
  }

  // 2. Verify all 5 faults are caught deterministically with seed+step+expected invariant on real PostgreSQL
  @driver.with_isolated_pg_db("q06_c3_z2_bad_truth", max_connections=4, async fn(
    pg,
  ) {
    let drv : &@driver.DatabaseDriver = pg
    for entry in faults {
      let (fault_name, fault, expected_sig, force_ck) = entry
      let mut caught = false
      let mut err_msg = ""
      let cov = AsyncFuzzCoverage::new()
      for seed = 1; seed <= 25 && !caught; seed = seed + 1 {
        async_fuzz_reset_pg_schema(drv)
        try {
          let _ = run_async_fuzz_seed(
            "pg-bad-truth",
            drv,
            seed,
            45,
            fault,
            cov,
            force_custom_keys=force_ck,
          )
        } catch {
          err => {
            caught = true
            err_msg = err.to_string()
          }
        }
      }
      assert_true(
        caught,
        msg="PostgreSQL bad-truth fault '" +
          fault_name +
          "' was NOT caught by async_computation_generative_fuzz",
      )
      assert_true(
        err_msg.contains("[async-fuzz") &&
        err_msg.contains("seed=") &&
        err_msg.contains("step=") &&
        err_msg.contains(expected_sig),
        msg="PostgreSQL bad-truth fault '" +
          fault_name +
          "' error lacked expected context (" +
          expected_sig +
          "): " +
          err_msg,
      )
    }
    assert_eq(pg.active_tx_count(), 0)
    assert_eq(pg.in_flight_count(), 0)
  })
}
