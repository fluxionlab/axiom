// A data-based computation may be offered all pending events of a wave at once
// (`ComputationHandle::compute_batch_incremental`). Its answer only says
// whether the scheduler still has to deliver the events one by one; what it
// wrote before answering is propagated in both cases.
//
// The scenarios use an application-built handle for the derived entity `Out`
// (schema, spy and helpers of `computation_write_events_test.mbt`) and create
// two `Trig` rows in one transaction, so that the wave has two events.

///|
/// For the batch it creates the row `batch`, changes everything it was handed
/// and answers `processed`; for a single event it creates a row named after the
/// `note` of the event.
priv struct CweBatchHandle {
  handle_id : String
  handle_target : @runtime.ComputationTarget
  processed : Bool
  writes_in_batch : Bool
  reported : Array[String]
}

///|
impl @runtime.ComputationHandle for CweBatchHandle with fn id(self) {
  self.handle_id
}

///|
impl @runtime.ComputationHandle for CweBatchHandle with fn target(self) {
  self.handle_target
}

///|
impl @runtime.ComputationHandle for CweBatchHandle with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for CweBatchHandle with fn data_dep_sources(
  _self,
) {
  ["Trig"]
}

///|
impl @runtime.ComputationHandle for CweBatchHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for CweBatchHandle with fn plan_incremental(
  _self,
  _ev,
) {
  @runtime.IncrementalPlan::Incremental([], false)
}

///|
impl @runtime.ComputationHandle for CweBatchHandle with fn resolve_target_ids(
  _self,
  _ctx,
  _ev,
) {
  []
}

///|
impl @runtime.ComputationHandle for CweBatchHandle with fn compute_full(
  _self,
  _ctx,
  _id,
) {
  @runtime.ComputationOutput::Skip
}

///|
impl @runtime.ComputationHandle for CweBatchHandle with fn compute_incremental(
  self,
  ctx,
  ev,
  _id,
  _last,
) {
  let _ = cwe_write_out(ctx, cwe_field(ev, "note"), self.reported)
  @runtime.ComputationOutput::Mutations
}

///|
impl @runtime.ComputationHandle for CweBatchHandle with fn compute_batch_incremental(
  self,
  ctx,
  events,
  skip_hosts,
) {
  if self.writes_in_batch {
    let (rec, emitted) = cwe_write_out(ctx, "batch", self.reported)
    cwe_tamper_record(Some(rec))
    for ev in emitted {
      cwe_tamper_event(ev)
    }
  }
  for ev in events {
    cwe_tamper_event(ev)
  }
  events.clear()
  skip_hosts.set("made-up", true)
  self.processed
}

///|
impl @runtime.ComputationHandle for CweBatchHandle with fn apply_event(
  _self,
  _ctx,
  _ev,
  _id,
  _last,
) {
  @runtime.ComputationOutput::Skip
}

///|
/// Records the hosts of the synchronous-output notifications, in order.
priv struct CweNotified {
  hosts : Array[String]
}

///|
impl @runtime.AsyncTaskLifecycleHook for CweNotified with fn on_setup(
  _self,
  _s,
  _d,
) {
  ()
}

///|
impl @runtime.AsyncTaskLifecycleHook for CweNotified with fn should_skip_setup_init(
  _self,
  _id,
  _target,
) {
  false
}

///|
impl @runtime.AsyncTaskLifecycleHook for CweNotified with fn on_sync_output_produced(
  self,
  _tx,
  id,
  _target,
  host_id,
) {
  if id == "out_writer" {
    self.hosts.push(host_id.unwrap_or("-"))
  }
}

///|
impl @runtime.AsyncTaskLifecycleHook for CweNotified with fn on_async_scheduled(
  _self,
  _tx,
  _id,
  _target,
  _host_id,
  _payload,
) {
  ()
}

///|
impl @runtime.AsyncTaskLifecycleHook for CweNotified with fn on_mutations_propagated(
  _self,
  _tx,
  _events,
) {
  ()
}

///|
async fn cwe_batch_run(
  driver : &@driver.DatabaseDriver,
  processed : Bool,
  writes_in_batch : Bool,
) -> String raise Error {
  let schema = cwe_entity_schema(false)
  let reported : Array[String] = []
  let registry = @computations.builtin_computation_registry()
  registry.register_custom_factory("out_writer", fn(id, target, _spec) {
    let handle : &@runtime.ComputationHandle = CweBatchHandle::{
      handle_id: id,
      handle_target: target,
      processed,
      writes_in_batch,
      reported,
    }
    handle
  })
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    @kernel.Cap::mint(),
    registry~,
  )
  let outbox = @async_computations.OutboxEngine::new(schema)
  outbox.attach(ctrl)
  let spy = CweSpy::new(reported)
  ctrl.register_hook(spy)
  let notified = CweNotified::{ hosts: [], }
  ctrl.register_async_hook(notified)
  ctrl.setup()
  spy.events.clear()
  notified.hosts.clear()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_facts_batch("Trig", [
      Map([("mode", cwe_text("go")), ("note", cwe_text("one"))]),
      Map([("mode", cwe_text("go")), ("note", cwe_text("two"))]),
    ])
  let rows = ctrl.find_records("Out")
  let names : Map[String, String] = Map([])
  for r in rows {
    names.set(
      r.id().unwrap_or(""),
      r.get("code").bind(@driver.SqlValue::as_text).unwrap_or("?"),
    )
  }
  "rows=[" +
  rows.map(fn(r) { names.get(r.id().unwrap_or("")).unwrap_or("?") }).join(",") +
  "] count=" +
  @debug.to_string(ctrl.get_global_value("out_count")) +
  " trig=" +
  cwe_outbox(outbox, driver, "trig.created") +
  " " +
  cwe_same_as_reported(spy, "Out") +
  " notified=[" +
  notified.hosts.map(fn(h) { names.get(h).unwrap_or(h) }).join(",") +
  "]"
}

///|
let cwe_two_trigs : String = "trig=create{\"note\":\"one\"} create{\"note\":\"two\"}"

///|
async test "computation write events: the writes of a processed batch are propagated and notified by row" {
  cwe_on_both(
    "batch_true",
    "rows=[batch] count=Some(Int(1)) " +
    cwe_two_trigs +
    " propagated=reported(1) notified=[batch]",
    async fn(driver) { cwe_batch_run(driver, true, true) },
  )
}

///|
async test "computation write events: the writes a batch made before it is delivered event by event are propagated" {
  cwe_on_both(
    "batch_false",
    "rows=[batch,one,two] count=Some(Int(3)) " +
    cwe_two_trigs +
    " propagated=reported(3) notified=[-,-]",
    async fn(driver) { cwe_batch_run(driver, false, true) },
  )
}

///|
async test "computation write events: a processed batch without a write propagates nothing" {
  cwe_on_both(
    "batch_none",
    "rows=[] count=Some(Int(0)) " +
    cwe_two_trigs +
    " propagated=reported(0) notified=[]",
    async fn(driver) { cwe_batch_run(driver, true, false) },
  )
}
