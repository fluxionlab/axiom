// Whoever writes has the definitions of the asynchronous computations, or keeps their tasks
// itself: `setup` asks for it. Tests of migrations, which queue no task, say here that somebody
// does.

///|
/// Keeps the tasks of every asynchronous computation, and drops them.
priv struct TasksKept {}

///|
fn tasks_kept(ctrl : @runtime.Controller) -> Unit {
  let hook : TasksKept = TasksKept::{ }
  ctrl.register_async_hook(hook)
}

///|
impl @runtime.AsyncTaskLifecycleHook for TasksKept with fn keeps_tasks_of(
  _self,
  _target,
) {
  true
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
