// Whoever writes has the definitions of the asynchronous computations, or keeps their tasks
// itself. Tests about something else say here that somebody does.

///|
/// Keeps the tasks of every asynchronous computation but those on `except`, and drops them.
priv struct TasksKept {
  except : Array[@runtime.ComputationTarget]
  mut on : Bool
}

///|
/// The hook, registered on `ctrl`. `ends` is for a test in which an engine comes to have the
/// definition after the database is made.
fn tasks_kept(
  ctrl : @runtime.Controller,
  except~ : Array[@runtime.ComputationTarget] = [],
) -> TasksKept {
  let hook : TasksKept = { except, on: true, }
  ctrl.register_async_hook(hook)
  hook
}

///|
fn TasksKept::ends(self : TasksKept) -> Unit {
  self.on = false
}

///|
impl @runtime.AsyncTaskLifecycleHook for TasksKept with fn keeps_tasks_of(
  self,
  target,
) {
  self.on &&
  !self.except.iter().any(it => it.source_key() == target.source_key())
}

///|
impl @runtime.AsyncTaskLifecycleHook for TasksKept with fn should_skip_setup_init(
  _self,
  _id,
  _target,
) {
  false
}

///|
impl @runtime.AsyncTaskLifecycleHook for TasksKept with fn on_setup(
  _self,
  _storage,
  _driver,
) {

}

///|
impl @runtime.AsyncTaskLifecycleHook for TasksKept with fn on_sync_output_produced(
  _self,
  _tx,
  _id,
  _target,
  _host,
) {

}

///|
impl @runtime.AsyncTaskLifecycleHook for TasksKept with fn on_async_scheduled(
  _self,
  _tx,
  _id,
  _target,
  _host,
  _payload,
) {

}

///|
impl @runtime.AsyncTaskLifecycleHook for TasksKept with fn on_mutations_propagated(
  _self,
  _tx,
  _events,
) {

}
