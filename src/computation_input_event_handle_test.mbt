// The event the scheduler hands to a computation is a copy: a handle built by
// the application may change it in any of the methods it is handed to, and the
// events the transaction propagates stay as the storage layer reported them.
//
// `computation_write_events_test.mbt` covers the callbacks of the built-in
// handles, which get a further copy from their handle; here the handle itself
// is the application's (schema, spy and helpers of that file).

///|
/// Owns `Item.derived` and changes the event it is handed in the method named
/// by `tampers_in`. Never writes.
priv struct CweInputHandle {
  handle_id : String
  handle_target : @runtime.ComputationTarget
  handle_kind : @runtime.ComputationKind
  tampers_in : String
  called : Array[String]
}

///|
fn CweInputHandle::handed(
  self : CweInputHandle,
  where_ : String,
  ev : @storage.RecordMutationEvent,
) -> Unit {
  if self.tampers_in == where_ {
    self.called.push(where_)
    cwe_tamper_event(ev)
  }
}

///|
impl @runtime.ComputationHandle for CweInputHandle with fn id(self) {
  self.handle_id
}

///|
impl @runtime.ComputationHandle for CweInputHandle with fn target(self) {
  self.handle_target
}

///|
impl @runtime.ComputationHandle for CweInputHandle with fn kind(self) {
  self.handle_kind
}

///|
impl @runtime.ComputationHandle for CweInputHandle with fn data_dep_sources(
  self,
) {
  if self.handle_kind == @runtime.ComputationKind::DataBased {
    ["Item"]
  } else {
    []
  }
}

///|
impl @runtime.ComputationHandle for CweInputHandle with fn event_dep_sources(
  self,
) {
  if self.handle_kind == @runtime.ComputationKind::EventBased {
    ["Item"]
  } else {
    []
  }
}

///|
impl @runtime.ComputationHandle for CweInputHandle with fn plan_incremental(
  self,
  ev,
) {
  self.handed("plan", ev)
  @runtime.IncrementalPlan::Incremental([], false)
}

///|
impl @runtime.ComputationHandle for CweInputHandle with fn resolve_target_ids(
  self,
  _ctx,
  ev,
) {
  self.handed("resolve", ev)
  [ev.record_id]
}

///|
impl @runtime.ComputationHandle for CweInputHandle with fn compute_full(
  _self,
  _ctx,
  _id,
) {
  @runtime.ComputationOutput::Skip
}

///|
impl @runtime.ComputationHandle for CweInputHandle with fn compute_incremental(
  self,
  _ctx,
  ev,
  _id,
  _last,
) {
  self.handed("incremental", ev)
  @runtime.ComputationOutput::Skip
}

///|
impl @runtime.ComputationHandle for CweInputHandle with fn apply_event(
  self,
  _ctx,
  ev,
  _id,
  _last,
) {
  self.handed("apply", ev)
  @runtime.ComputationOutput::Skip
}

///|
/// Updates one `Item` and returns how often the tampering method ran for the
/// update and whether the propagated update is the one storage reported.
async fn cwe_input_run(
  driver : &@driver.DatabaseDriver,
  kind : @runtime.ComputationKind,
  tampers_in : String,
) -> String raise Error {
  let schema = cwe_item_schema(
    false,
    None,
    event_based=kind == @runtime.ComputationKind::EventBased,
  )
  let called : Array[String] = []
  let registry = @computations.builtin_computation_registry()
  registry.register_custom_factory("item_derived", fn(id, target, _spec) {
    let handle : &@runtime.ComputationHandle = CweInputHandle::{
      handle_id: id,
      handle_target: target,
      handle_kind: kind,
      tampers_in,
      called,
    }
    handle
  })
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    registry~,
  )
  let spy = CweSpy::new([])
  ctrl.register_hook(spy)
  ctrl.setup()
  let tw = ctrl.test_writer(@test_support.TestCap::mint())
  let item = tw.create_fact("Item", Map([("base", cwe_int(1L))]))
  spy.events.clear()
  called.clear()
  let _ = tw.update_fact(
    "Item",
    @storage.MatchExp::Eq("id", cwe_text(item.id().unwrap_or(""))),
    Map([("base", cwe_int(2L))]),
  )
  "called=" +
  called.length().to_string() +
  " propagated=" +
  spy.events
  .filter(fn(d) { d.contains(" Item/") })
  .map(fn(d) {
    if d.contains("tampered") {
      "tampered"
    } else if d.contains("base=Int(2)") {
      "real"
    } else {
      d
    }
  })
  .join(",")
}

///|
async test "computation input event: a data-based handle that changes the event while planning changes only its copy" {
  cwe_on_both("handle_plan", "called=1 propagated=real", async fn(driver) {
    cwe_input_run(driver, @runtime.ComputationKind::DataBased, "plan")
  })
}

///|
async test "computation input event: a data-based handle that changes the event while resolving rows changes only its copy" {
  cwe_on_both("handle_resolve", "called=1 propagated=real", async fn(driver) {
    cwe_input_run(driver, @runtime.ComputationKind::DataBased, "resolve")
  })
}

///|
async test "computation input event: a data-based handle that changes the event while computing changes only its copy" {
  cwe_on_both("handle_inc", "called=1 propagated=real", async fn(driver) {
    cwe_input_run(driver, @runtime.ComputationKind::DataBased, "incremental")
  })
}

///|
async test "computation input event: an event-based handle that changes the event while resolving rows changes only its copy" {
  cwe_on_both("handle_ev_resolve", "called=1 propagated=real", async fn(
    driver,
  ) {
    cwe_input_run(driver, @runtime.ComputationKind::EventBased, "resolve")
  })
}

///|
async test "computation input event: an event-based handle that changes the event while applying it changes only its copy" {
  cwe_on_both("handle_apply", "called=1 propagated=real", async fn(driver) {
    cwe_input_run(driver, @runtime.ComputationKind::EventBased, "apply")
  })
}
