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
  /// Here and after `SkipInit`, a database is still refused where a table of the application would be found in a later
  /// schema of the `search_path` on PostgreSQL.
  Handled
}

///|
/// Purely additive setup acceptance lifecycle hook for online schema migration and
/// declared read-compatibility engines. Registered via `Controller::register_setup_hook`
/// without altering existing `RuntimeHook` or `Controller::setup` contracts.
pub(open) trait SetupAcceptanceHook {
  /// Whether a `setup` that does not say so is to install all the same, because the hook has been
  /// told to. It makes a difference on PostgreSQL where the schema of the application has no table
  /// and a later one in the `search_path` has: only an installation goes on there.
  fn installs(Self) -> Bool = _
  async fn before_setup(
    Self,
    @core.Schema,
    @storage.ERStorage,
    &@driver.DatabaseDriver,
    SetupMode,
  ) -> SetupAction raise RuntimeError
  /// Asked on SQLite when every `before_setup` has let the setup proceed, right before the first
  /// table is made. The connection has been taken for the setup by then: no other task runs
  /// anything on it until `after_setup` has returned, so what is found now stays. The driver given
  /// is the one to use; the application's own would wait for this setup. On PostgreSQL there is no
  /// such time, and this is not asked.
  async fn before_install(
    Self,
    @core.Schema,
    @storage.ERStorage,
    &@driver.DatabaseDriver,
    SetupMode,
  ) -> SetupAction raise RuntimeError = _
  async fn after_setup(
    Self,
    @core.Schema,
    @storage.ERStorage,
    &@driver.DatabaseDriver,
    SetupMode,
  ) -> Unit raise RuntimeError
  /// Told before anything else of a setup: whether it was called to leave out the indexes of a
  /// method the database does not have.
  fn setup_begins(Self, ignore_unsupported_index_methods~ : Bool) -> Unit = _
  /// Whether this hook compares the manifest of the database with the schema. If none does,
  /// `setup` itself refuses a database whose manifest is of another model.
  fn reads_manifest(Self) -> Bool = _
}

///|
impl SetupAcceptanceHook with fn setup_begins(
  _self,
  ignore_unsupported_index_methods~,
) {
  ignore(ignore_unsupported_index_methods)
}

///|
impl SetupAcceptanceHook with fn reads_manifest(_self) {
  false
}

///|
impl SetupAcceptanceHook with fn installs(_self) {
  false
}

///|
impl SetupAcceptanceHook with fn before_install(
  _self,
  _schema,
  _storage,
  _driver,
  _mode,
) {
  SetupAction::Proceed
}
