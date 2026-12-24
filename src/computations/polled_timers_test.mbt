///|
/// Of an application that recomputes what time has changed by calling
/// `Controller::recompute_time_dependent` itself: the timers its computations set
/// are kept by that, and nothing has to be stored for them.
struct PolledTimers {}

///|
impl @runtime.RuntimeHook for PolledTimers with fn keeps_timers(_self) {
  true
}

///|
impl @runtime.RuntimeHook for PolledTimers with fn on_setup(
  _self,
  _storage,
  _driver,
) {
  ()
}

///|
impl @runtime.RuntimeHook for PolledTimers with fn before_commit(
  _self,
  _tx,
  _events,
) {
  ()
}

///|
impl @runtime.RuntimeHook for PolledTimers with fn after_commit(
  _self,
  _operation,
  _events,
) {
  ()
}

///|
impl @runtime.RuntimeHook for PolledTimers with fn on_async_scheduled(
  _self,
  _ctx,
  _computation,
  _target,
  _host,
  _payload,
) {
  ()
}
