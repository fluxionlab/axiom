///|
/// Lifecycle hook trait for cross-transaction asynchronous computation engines, registered with
/// `Controller::register_async_hook`. An `AsyncComputationEngine` is not registered there: its
/// `attach` does that.
pub(open) trait AsyncTaskLifecycleHook {
  async fn on_setup(Self, @storage.ERStorage, &@driver.DatabaseDriver) -> Unit raise RuntimeError
  fn should_skip_setup_init(Self, String, ComputationTarget) -> Bool
  async fn on_sync_output_produced(
    Self,
    &@driver.TransactionConn,
    String,
    ComputationTarget,
    String?,
  ) -> Unit raise RuntimeError
  async fn on_async_scheduled(
    Self,
    &@driver.TransactionConn,
    String,
    ComputationTarget,
    String?,
    Json,
  ) -> Unit raise RuntimeError
  async fn on_mutations_propagated(
    Self,
    &@driver.TransactionConn,
    Array[@storage.RecordMutationEvent],
  ) -> Unit raise RuntimeError
  /// Whether this hook keeps the tasks of the computation on the target. With
  /// no hook that does, the asynchronous output would be lost; with two, one
  /// schedule would queue two tasks. The runtime raises `KeeperMissing` or
  /// `DuplicateComputation` instead of calling any.
  fn keeps_tasks_of(Self, ComputationTarget) -> Bool raise RuntimeError = _
  /// As for `RuntimeHook::external_blobs_in_use`.
  async fn external_blobs_in_use(Self, &@driver.TransactionConn, Array[String]) -> Array[
    String,
  ] raise RuntimeError = _
}

///|
impl AsyncTaskLifecycleHook with fn external_blobs_in_use(_self, _tx, _uris) {
  []
}

///|
impl AsyncTaskLifecycleHook with fn keeps_tasks_of(_self, _target) {
  false
}

///|
fn count_task_keepers(
  hooks : RuntimeHooks,
  async_hooks : Array[&AsyncTaskLifecycleHook],
  computation : String,
  target : ComputationTarget,
) -> Int32 raise RuntimeError {
  let mut keepers = 0
  for hook in hooks {
    if (hook.keeps_tasks_of)(target) {
      keepers += 1
    }
  }
  for ahook in async_hooks {
    if ahook.keeps_tasks_of(target) {
      keepers += 1
    }
  }
  if keepers > 1 {
    raise RuntimeError::DuplicateComputation(computation)
  }
  keepers
}

///|
fn require_one_task_keeper(
  hooks : RuntimeHooks,
  async_hooks : Array[&AsyncTaskLifecycleHook],
  computation : String,
  target : ComputationTarget,
) -> Unit raise RuntimeError {
  if count_task_keepers(hooks, async_hooks, computation, target) == 0 {
    raise RuntimeError::KeeperMissing(computation~, work=AsyncTasks)
  }
}

///|
/// Each hook is given a payload of its own: the one that keeps the
/// task stores it as the computation returned it, in the queue of that
/// computation, whatever another did to its own.
async fn notify_async_scheduled(
  async_hooks : Array[&AsyncTaskLifecycleHook],
  tx : &@driver.TransactionConn,
  computation_id : String,
  target : ComputationTarget,
  host_id : String?,
  payload : Json,
) -> Unit raise RuntimeError {
  for ahook in async_hooks {
    ahook.on_async_scheduled(
      tx,
      computation_id,
      target,
      host_id,
      @text.copied_json(payload),
    )
  }
}

///|
async fn notify_sync_output_produced(
  hooks : RuntimeHooks,
  async_hooks : Array[&AsyncTaskLifecycleHook],
  tx : &@driver.TransactionConn,
  computation_id : String,
  target : ComputationTarget,
  host_id : String?,
) -> Unit raise RuntimeError {
  let _ = count_task_keepers(hooks, async_hooks, computation_id, target)
  for ahook in async_hooks {
    ahook.on_sync_output_produced(tx, computation_id, target, host_id)
  }
}
