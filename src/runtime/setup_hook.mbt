///|
/// Setup execution mode for `Controller::setup_with_mode`, allowing migration engines
/// to distinguish fresh installation from attaching to an existing database without
/// destructively re-initializing computations.
#derive(Eq, Debug)
pub(all) enum SetupMode {
  Default
  Install
  Attach
}

///|
/// Control-flow directive returned by `SetupAcceptanceHook::before_setup`.
#derive(Eq, Debug)
pub(all) enum SetupAction {
  /// Run normal physical storage setup, hooks, scheduler build, and computation initialization.
  Proceed
  /// Skip physical DDL and computation initialization; only build/attach the scheduler and run `after_setup`.
  SkipInit
  /// Hook completely handled setup; return immediately without running storage setup, initialization, or `after_setup`.
  Handled
}

///|
/// Purely additive setup acceptance lifecycle hook for online schema migration and
/// declared read-compatibility engines. Registered via `Controller::register_setup_hook`
/// without altering existing `RuntimeHook` or `Controller::setup` contracts.
pub(open) trait SetupAcceptanceHook {
  async fn before_setup(
    Self,
    @core.Schema,
    @storage.ERStorage,
    &@driver.DatabaseDriver,
    SetupMode,
  ) -> SetupAction raise RuntimeError
  async fn after_setup(
    Self,
    @core.Schema,
    @storage.ERStorage,
    &@driver.DatabaseDriver,
    SetupMode,
  ) -> Unit raise RuntimeError
}
