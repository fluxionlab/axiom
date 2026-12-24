///|
/// Internal SQLSTATE sentinel used by `FaultInjectingDriver` to distinguish injected crash
/// faults from real SQLite/PostgreSQL errors.
let fault_injected_sqlstate : String = "AXFLT"

///|
/// Phase boundary hook points exposed by `MigrationEngine::migrate` for deterministic
/// kill-resume fault injection.
#derive(Eq, Debug)
pub(all) enum MigrationFaultPoint {
  BeforePending
  AfterPending
  BeforeSchemaApplied
  AfterSchemaApplied
  BeforeComputationApplied
  AfterComputationApplied
  BeforeConstraintsApplied
  AfterConstraintsApplied
  BeforeManifestWritten
  AfterManifestWrittenInTx
  AfterManifestWrittenPostCommit
}

///|
pub fn MigrationFaultPoint::as_str(self : MigrationFaultPoint) -> String {
  match self {
    MigrationFaultPoint::BeforePending => "before:pending"
    MigrationFaultPoint::AfterPending => "after:pending"
    MigrationFaultPoint::BeforeSchemaApplied => "before:schema-applied"
    MigrationFaultPoint::AfterSchemaApplied => "after:schema-applied"
    MigrationFaultPoint::BeforeComputationApplied =>
      "before:computation-applied"
    MigrationFaultPoint::AfterComputationApplied => "after:computation-applied"
    MigrationFaultPoint::BeforeConstraintsApplied =>
      "before:constraints-applied"
    MigrationFaultPoint::AfterConstraintsApplied => "after:constraints-applied"
    MigrationFaultPoint::BeforeManifestWritten => "before:manifest-written"
    MigrationFaultPoint::AfterManifestWrittenInTx =>
      "after-in-tx:manifest-written"
    MigrationFaultPoint::AfterManifestWrittenPostCommit =>
      "after-commit:manifest-written"
  }
}

///|
/// Parses a phase boundary name (accepting both explicit `before:`/`after:` prefixes and
/// shorthand phase names like `"pending"`, `"schema-applied"`, `"manifest-written"`).
pub fn MigrationFaultPoint::from_str(name : String) -> MigrationFaultPoint? {
  match name {
    "before:pending" => Some(MigrationFaultPoint::BeforePending)
    "pending" | "after:pending" => Some(MigrationFaultPoint::AfterPending)
    "before:schema-applied" => Some(MigrationFaultPoint::BeforeSchemaApplied)
    "schema-applied" | "after:schema-applied" =>
      Some(MigrationFaultPoint::AfterSchemaApplied)
    "before:computation-applied" =>
      Some(MigrationFaultPoint::BeforeComputationApplied)
    "computation-applied" | "after:computation-applied" =>
      Some(MigrationFaultPoint::AfterComputationApplied)
    "before:constraints-applied" =>
      Some(MigrationFaultPoint::BeforeConstraintsApplied)
    "constraints-applied" | "after:constraints-applied" =>
      Some(MigrationFaultPoint::AfterConstraintsApplied)
    "before:manifest-written" =>
      Some(MigrationFaultPoint::BeforeManifestWritten)
    "after-in-tx:manifest-written" | "after:manifest-written" =>
      Some(MigrationFaultPoint::AfterManifestWrittenInTx)
    "after-commit:manifest-written" | "manifest-written" =>
      Some(MigrationFaultPoint::AfterManifestWrittenPostCommit)
    _ => None
  }
}

///|
/// Returns all 11 phase boundary points in strict execution order.
pub fn all_migration_fault_points() -> Array[MigrationFaultPoint] {
  [
    MigrationFaultPoint::BeforePending,
    MigrationFaultPoint::AfterPending,
    MigrationFaultPoint::BeforeSchemaApplied,
    MigrationFaultPoint::AfterSchemaApplied,
    MigrationFaultPoint::BeforeComputationApplied,
    MigrationFaultPoint::AfterComputationApplied,
    MigrationFaultPoint::BeforeConstraintsApplied,
    MigrationFaultPoint::AfterConstraintsApplied,
    MigrationFaultPoint::BeforeManifestWritten,
    MigrationFaultPoint::AfterManifestWrittenInTx,
    MigrationFaultPoint::AfterManifestWrittenPostCommit,
  ]
}

///|
/// Pure interface-level phase fault injector passed via `MigrationOptions.fault_injector`.
/// Holds only primitive/value state and an optional pure callback (strictly acyclic).
pub struct MigrationFaultInjector {
  priv target_point : MigrationFaultPoint?
  priv mut remaining_triggers : Int32
  priv mut trigger_count : Int32
  priv observed_points : Array[MigrationFaultPoint]
  priv on_point : ((MigrationFaultPoint) -> String?)?
  priv target_recompute_batch : Int32?
  priv mut remaining_batch_triggers : Int32
  priv mut observed_recompute_batches : Int32
}

///|
pub fn MigrationFaultInjector::none() -> MigrationFaultInjector {
  {
    target_point: None,
    remaining_triggers: 0,
    trigger_count: 0,
    observed_points: [],
    on_point: None,
    target_recompute_batch: None,
    remaining_batch_triggers: 0,
    observed_recompute_batches: 0,
  }
}

///|
pub fn MigrationFaultInjector::at_point(
  point : MigrationFaultPoint,
  max_triggers~ : Int32 = 1,
) -> MigrationFaultInjector {
  {
    target_point: Some(point),
    remaining_triggers: max_triggers,
    trigger_count: 0,
    observed_points: [],
    on_point: None,
    target_recompute_batch: None,
    remaining_batch_triggers: 0,
    observed_recompute_batches: 0,
  }
}

///|
pub fn MigrationFaultInjector::at_phase_name(
  phase_name : String,
  max_triggers~ : Int32 = 1,
) -> MigrationFaultInjector raise MigrationError {
  match MigrationFaultPoint::from_str(phase_name) {
    Some(pt) => MigrationFaultInjector::at_point(pt, max_triggers~)
    None =>
      raise MigrationError::InvalidSetupOptions(
        message="Unknown migration fault phase name: '" +
          @text.without_half_pairs(phase_name) +
          "'",
      )
  }
}

///|
pub fn MigrationFaultInjector::with_callback(
  cb : (MigrationFaultPoint) -> String?,
) -> MigrationFaultInjector {
  {
    target_point: None,
    remaining_triggers: 1,
    trigger_count: 0,
    observed_points: [],
    on_point: Some(cb),
    target_recompute_batch: None,
    remaining_batch_triggers: 0,
    observed_recompute_batches: 0,
  }
}

///|
/// Creates a fault injector that raises `MigrationError::FaultInjected(phase="recompute-batch", call_index=batch_index, ...)`
/// right after the `batch_index`-th (1-indexed) Keyset short-transaction batch commits,
/// without modifying the 11-variant `MigrationFaultPoint` enum.
pub fn MigrationFaultInjector::at_recompute_batch(
  batch_index~ : Int32,
  max_triggers~ : Int32 = 1,
) -> MigrationFaultInjector {
  {
    target_point: None,
    remaining_triggers: 0,
    trigger_count: 0,
    observed_points: [],
    on_point: None,
    target_recompute_batch: Some(batch_index),
    remaining_batch_triggers: max_triggers,
    observed_recompute_batches: 0,
  }
}

///|
pub fn MigrationFaultInjector::trigger_count(
  self : MigrationFaultInjector,
) -> Int32 {
  self.trigger_count
}

///|
pub fn MigrationFaultInjector::observed_points(
  self : MigrationFaultInjector,
) -> Array[MigrationFaultPoint] {
  self.observed_points.copy()
}

///|
pub fn MigrationFaultInjector::observed_recompute_batches(
  self : MigrationFaultInjector,
) -> Int32 {
  self.observed_recompute_batches
}

///|
pub fn MigrationFaultInjector::disarm(self : MigrationFaultInjector) -> Unit {
  self.remaining_triggers = 0
  self.remaining_batch_triggers = 0
}

///|
/// Checks whether a mid-batch recompute fault should be raised after committing the
/// `batch_index`-th (1-indexed) Keyset batch.
pub fn MigrationFaultInjector::check_recompute_batch(
  self : MigrationFaultInjector,
  batch_index : Int32,
) -> Unit raise MigrationError {
  self.observed_recompute_batches = self.observed_recompute_batches + 1
  match self.target_recompute_batch {
    Some(target) if target == batch_index && self.remaining_batch_triggers > 0 => {
      self.remaining_batch_triggers = self.remaining_batch_triggers - 1
      self.trigger_count = self.trigger_count + 1
      raise MigrationError::FaultInjected(
        phase="recompute-batch",
        call_index=batch_index,
        message="[fault-injection] simulated crash after recompute batch #" +
          batch_index.to_string(),
      )
    }
    _ => ()
  }
}

///|
/// Checks whether a fault should be raised at `point`, recording observation regardless.
pub fn MigrationFaultInjector::check(
  self : MigrationFaultInjector,
  point : MigrationFaultPoint,
) -> Unit raise MigrationError {
  self.observed_points.push(point)
  match self.on_point {
    Some(cb) =>
      match cb(point) {
        Some(msg) => {
          self.trigger_count = self.trigger_count + 1
          raise MigrationError::FaultInjected(
            phase=point.as_str(),
            call_index=self.trigger_count,
            message=msg,
          )
        }
        None => ()
      }
    None => ()
  }
  match self.target_point {
    Some(target) if target == point && self.remaining_triggers > 0 => {
      self.remaining_triggers = self.remaining_triggers - 1
      self.trigger_count = self.trigger_count + 1
      raise MigrationError::FaultInjected(
        phase=point.as_str(),
        call_index=self.trigger_count,
        message="[fault-injection] simulated crash at migration phase boundary '" +
          point.as_str() +
          "'",
      )
    }
    _ => ()
  }
}

///|
/// Acyclic shared counter/fault state for `FaultInjectingDriver` and `FaultInjectingTxConn`.
/// Contains only primitive fields; neither driver nor transaction handle is referenced here.
pub struct DriverFaultState {
  priv mut armed : Bool
  priv mut killed : Bool
  priv mut fail_on_call : Int32
  priv mut call_count : Int32
  priv mut triggered_at : Int32?
  priv mut triggered_op : String?
  priv mut triggered_sql : String?
  priv intercept_queries : Bool
  priv intercept_executes : Bool
  priv intercept_commits : Bool
  priv fail_after_execute : Bool
  priv hard_kill_after_trigger : Bool
}

///|
fn DriverFaultState::should_intercept(
  self : DriverFaultState,
  op : String,
) -> Bool {
  match op {
    "query" | "tx.query" => self.intercept_queries
    "execute" | "tx.execute" => self.intercept_executes
    "commit" => self.intercept_commits
    _ => false
  }
}

///|
fn DriverFaultState::maybe_fault_before(
  self : DriverFaultState,
  op : String,
  sql : String,
) -> Unit raise @driver.DriverError {
  if self.killed {
    raise @driver.DriverError::QueryFailed(
      sqlstate=Some(fault_injected_sqlstate),
      message="[fault-injection] driver hard-killed after call #" +
        self.triggered_at.unwrap_or(self.call_count).to_string() +
        " (" +
        op +
        ")",
    )
  }
  if !self.armed || !self.should_intercept(op) {
    return
  }
  if !self.fail_after_execute {
    self.call_count = self.call_count + 1
    if self.fail_on_call > 0 && self.call_count >= self.fail_on_call {
      self.armed = false
      self.triggered_at = Some(self.call_count)
      self.triggered_op = Some(op)
      self.triggered_sql = Some(sql)
      if self.hard_kill_after_trigger {
        self.killed = true
      }
      raise @driver.DriverError::QueryFailed(
        sqlstate=Some(fault_injected_sqlstate),
        message="[fault-injection] simulated crash before db call #" +
          self.call_count.to_string() +
          " (" +
          op +
          ")",
      )
    }
  }
}

///|
fn DriverFaultState::maybe_fault_after(
  self : DriverFaultState,
  op : String,
  sql : String,
) -> Unit raise @driver.DriverError {
  if !self.armed || !self.fail_after_execute || !self.should_intercept(op) {
    return
  }
  self.call_count = self.call_count + 1
  if self.fail_on_call > 0 && self.call_count >= self.fail_on_call {
    self.armed = false
    self.triggered_at = Some(self.call_count)
    self.triggered_op = Some(op)
    self.triggered_sql = Some(sql)
    if self.hard_kill_after_trigger {
      self.killed = true
    }
    raise @driver.DriverError::QueryFailed(
      sqlstate=Some(fault_injected_sqlstate),
      message="[fault-injection] simulated crash after db call #" +
        self.call_count.to_string() +
        " (" +
        op +
        ")",
    )
  }
}

///|
/// Pure interface-level `&@driver.DatabaseDriver` wrapper that injects a deterministic
/// crash fault on the Nth SQL call without modifying `src/driver/**`.
/// Never intercepts `rollback`, ensuring underlying SQLite/PostgreSQL transactions always
/// clean up without leaking connections or locks.
pub struct FaultInjectingDriver {
  priv inner : &@driver.DatabaseDriver
  priv state : DriverFaultState
}

///|
priv struct FaultInjectingTxConn {
  inner : &@driver.TransactionConn
  state : DriverFaultState
}

///|
/// Wraps `inner` with a fault-injecting driver. Starts disarmed unless `armed=true` and
/// `fail_on_call > 0`.
pub fn FaultInjectingDriver::wrap(
  inner : &@driver.DatabaseDriver,
  fail_on_call~ : Int32 = 0,
  armed~ : Bool = false,
  intercept_queries~ : Bool = false,
  intercept_executes~ : Bool = true,
  intercept_commits~ : Bool = true,
  fail_after_execute~ : Bool = false,
  hard_kill_after_trigger~ : Bool = false,
) -> FaultInjectingDriver {
  {
    inner,
    state: {
      armed: armed && fail_on_call > 0,
      killed: false,
      fail_on_call,
      call_count: 0,
      triggered_at: None,
      triggered_op: None,
      triggered_sql: None,
      intercept_queries,
      intercept_executes,
      intercept_commits,
      fail_after_execute,
      hard_kill_after_trigger,
    },
  }
}

///|
/// Arms the driver to inject a fault on the `fail_on_call`-th intercepted DB operation
/// (1-indexed), resetting the call counter and any prior kill latch.
pub fn FaultInjectingDriver::arm(
  self : FaultInjectingDriver,
  fail_on_call : Int32,
) -> Unit {
  self.state.call_count = 0
  self.state.fail_on_call = fail_on_call
  self.state.armed = fail_on_call > 0
  self.state.killed = false
  self.state.triggered_at = None
  self.state.triggered_op = None
  self.state.triggered_sql = None
}

///|
/// Disarms the driver and clears any hard-kill latch so subsequent calls pass through cleanly.
pub fn FaultInjectingDriver::disarm(self : FaultInjectingDriver) -> Unit {
  self.state.armed = false
  self.state.killed = false
}

///|
pub fn FaultInjectingDriver::call_count(self : FaultInjectingDriver) -> Int32 {
  self.state.call_count
}

///|
pub fn FaultInjectingDriver::triggered_at(
  self : FaultInjectingDriver,
) -> Int32? {
  self.state.triggered_at
}

///|
pub fn FaultInjectingDriver::triggered_op(
  self : FaultInjectingDriver,
) -> String? {
  self.state.triggered_op
}

///|
pub fn FaultInjectingDriver::triggered_sql(
  self : FaultInjectingDriver,
) -> String? {
  self.state.triggered_sql
}

///|
pub fn FaultInjectingDriver::inner(
  self : FaultInjectingDriver,
) -> &@driver.DatabaseDriver {
  self.inner
}

///|
impl @driver.TransactionConn for FaultInjectingTxConn with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for FaultInjectingTxConn with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @driver.TransactionConn for FaultInjectingTxConn with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for FaultInjectingTxConn with fn query(
  self,
  sql,
  params,
) {
  if sql == foreign_keys_sql {
    return self.inner.query(sql, params)
  }
  self.state.maybe_fault_before("tx.query", sql)
  let rows = self.inner.query(sql, params)
  self.state.maybe_fault_after("tx.query", sql)
  rows
}

///|
impl @driver.TransactionConn for FaultInjectingTxConn with fn execute(
  self,
  sql,
  params,
) {
  // `@driver.with_connection_held` begins and ends its transactions by statements: they are
  // treated as the calls of the driver are.
  if sql is ("BEGIN" | "BEGIN IMMEDIATE" | "ROLLBACK") ||
    sql == foreign_keys_on_sql {
    return self.inner.execute(sql, params)
  }
  let op = if sql == "COMMIT" { "commit" } else { "tx.execute" }
  self.state.maybe_fault_before(op, sql)
  let res = self.inner.execute(sql, params)
  self.state.maybe_fault_after(op, sql)
  res
}

///|
impl @driver.TransactionConn for FaultInjectingTxConn with fn savepoint(
  self,
  name,
) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for FaultInjectingTxConn with fn release_savepoint(
  self,
  name,
) {
  self.inner.release_savepoint(name)
}

///|
impl @driver.TransactionConn for FaultInjectingTxConn with fn rollback_to_savepoint(
  self,
  name,
) {
  self.inner.rollback_to_savepoint(name)
}

///|
pub impl @driver.DatabaseDriver for FaultInjectingDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
pub impl @driver.DatabaseDriver for FaultInjectingDriver with fn capabilities(
  self,
) {
  self.inner.capabilities()
}

///|
pub impl @driver.DatabaseDriver for FaultInjectingDriver with fn query(
  self,
  sql,
  params,
) {
  if sql.contains(migration_lock_table_name) {
    return self.inner.query(sql, params)
  }
  self.state.maybe_fault_before("query", sql)
  let rows = self.inner.query(sql, params)
  self.state.maybe_fault_after("query", sql)
  rows
}

///|
pub impl @driver.DatabaseDriver for FaultInjectingDriver with fn execute(
  self,
  sql,
  params,
) {
  if sql.contains(migration_lock_table_name) {
    return self.inner.execute(sql, params)
  }
  self.state.maybe_fault_before("execute", sql)
  let res = self.inner.execute(sql, params)
  self.state.maybe_fault_after("execute", sql)
  res
}

///|
pub impl @driver.DatabaseDriver for FaultInjectingDriver with fn begin_transaction(
  self,
  isolation,
) {
  let inner_tx = self.inner.begin_transaction(isolation)
  FaultInjectingTxConn::{ inner: inner_tx, state: self.state, }
}

///|
pub impl @driver.DatabaseDriver for FaultInjectingDriver with fn commit(
  self,
  tx,
) {
  self.state.maybe_fault_before("commit", "COMMIT")
  self.inner.commit(tx)
  self.state.maybe_fault_after("commit", "COMMIT")
}

///|
pub impl @driver.DatabaseDriver for FaultInjectingDriver with fn rollback(
  self,
  tx,
) {
  self.inner.rollback(tx)
}

///|
pub impl @driver.DatabaseDriver for FaultInjectingDriver with fn try_acquire_advisory_lock(
  self,
  key,
) {
  self.state.maybe_fault_before("advisory_lock", "ADVISORY_LOCK")
  let handle = self.inner.try_acquire_advisory_lock(key)
  errdefer (@async.protect_from_cancel(async fn() {
    match handle {
      Some(h) => h.release() catch { _ => () }
      None => ()
    }
  }) catch {
    _ => ()
  })
  self.state.maybe_fault_after("advisory_lock", "ADVISORY_LOCK")
  handle
}

///|
pub impl @driver.DatabaseDriver for FaultInjectingDriver with fn close(self) {
  self.inner.close()
}

///|
fn parse_ascii_int32(s : String) -> Int32 {
  let mut acc : Int32 = 0
  for c in s.to_array() {
    if c >= '0' && c <= '9' {
      acc = acc * 10 + (c.to_int() - '0'.to_int())
    }
  }
  acc
}

///|
fn extract_call_index_from_fault_msg(msg : String) -> Int32 {
  let chars = msg.to_array()
  let n = chars.length()
  for i = 0; i < n; i = i + 1 {
    if chars[i] == '#' {
      let buf = StringBuilder()
      let mut j = i + 1
      while j < n && chars[j] >= '0' && chars[j] <= '9' {
        buf.write_char(chars[j])
        j = j + 1
      }
      let digits = buf.to_string()
      if digits.length() > 0 {
        return parse_ascii_int32(digits)
      }
    }
  }
  0
}

///|
/// Detects whether `err` is an injected fault raised by `FaultInjectingDriver`, returning
/// `(call_index, message)` if so.
fn extract_fault_injected_driver_error(
  err : @driver.DriverError,
) -> (Int32, String)? {
  match err {
    @driver.DriverError::QueryFailed(sqlstate=Some(st), message~) if st ==
      fault_injected_sqlstate =>
      Some((extract_call_index_from_fault_msg(message), message))
    _ => None
  }
}
