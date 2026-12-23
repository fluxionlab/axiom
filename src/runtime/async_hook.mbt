///|
/// Purely additive lifecycle hook trait for cross-transaction asynchronous computation engines.
/// Registered via `Controller::register_async_hook` so existing `RuntimeHook` and `ComputationHandle`
/// implementations remain strictly backward-compatible across parallel worktrees.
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
  /// Whether this hook keeps the tasks of the computation on the target. Two
  /// hooks that do would queue two for one schedule, so the runtime raises
  /// `DuplicateComputation` instead of calling either.
  fn keeps_tasks_of(Self, ComputationTarget) -> Bool raise RuntimeError = _
}

///|
impl AsyncTaskLifecycleHook with fn keeps_tasks_of(_self, _target) {
  false
}

///|
/// Each hook is asked about a target of its own: the array in it is one the
/// caller goes on with.
fn require_one_task_keeper(
  async_hooks : Array[&AsyncTaskLifecycleHook],
  computation_id : String,
  target : ComputationTarget,
) -> Unit raise RuntimeError {
  if async_hooks.length() < 2 {
    return
  }
  let mut kept = false
  for ahook in async_hooks {
    if ahook.keeps_tasks_of(target.owned_copy()) {
      if kept {
        raise RuntimeError::DuplicateComputation(computation_id)
      }
      kept = true
    }
  }
}

///|
/// Each hook is given a payload and a target of its own: the one that keeps the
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
  require_one_task_keeper(async_hooks, computation_id, target)
  for ahook in async_hooks {
    ahook.on_async_scheduled(
      tx,
      computation_id,
      target.owned_copy(),
      host_id,
      detached_json(payload),
    )
  }
}

///|
/// Each hook is given a target of its own: the caller goes on to write the
/// output by `target`.
async fn notify_sync_output_produced(
  async_hooks : Array[&AsyncTaskLifecycleHook],
  tx : &@driver.TransactionConn,
  computation_id : String,
  target : ComputationTarget,
  host_id : String?,
) -> Unit raise RuntimeError {
  require_one_task_keeper(async_hooks, computation_id, target)
  for ahook in async_hooks {
    ahook.on_sync_output_produced(
      tx,
      computation_id,
      target.owned_copy(),
      host_id,
    )
  }
}
