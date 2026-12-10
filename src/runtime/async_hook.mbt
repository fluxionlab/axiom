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
}
