// What a computation writes through its context comes before what the scheduler
// writes from the output it returns, and the propagated events keep that order.
//
// Schema, spy and helpers of `computation_write_events_test.mbt`.

///|
/// Creates one `Item` (base 1) whose computation writes `derived` = 10 through
/// the context and returns `output`. Returns the propagated updates of the
/// row, in order: the changed keys and the new values of the derived columns.
async fn cwe_order_run(
  driver : &@driver.DatabaseDriver,
  two_columns : Bool,
  output : @runtime.ComputationOutput,
) -> String raise Error {
  let schema = cwe_item_schema(two_columns, None)
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_custom_handlers(
    "item_derived",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(async fn(
        ctx,
        hid,
        _deps,
      ) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
        cwe_write_derived(ctx, hid.unwrap_or(""), 10L)
        output
      }),
    ),
  )
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(cbs),
    ),
  )
  let spy = CweSpy::new([])
  ctrl.register_hook(spy)
  ctrl.setup()
  spy.events.clear()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Item", Map([("base", cwe_int(1L))]))
  let shown : Array[String] = []
  for d in spy.events {
    if d.has_prefix("Update Item/") {
      let new_part = d.split(" old=").collect()[0].to_owned()
      let values = ["derived=Int(10)", "derived=Int(11)", "second=Int(12)"].filter(fn(
          v,
        ) {
          new_part.contains(v)
        },
      )
      shown.push(
        d.split(" keys=").collect()[1].to_owned() + "{" + values.join(" ") + "}",
      )
    }
  }
  shown.join(" then ")
}

///|
async test "computation write order: a write through the context comes before the returned Value" {
  cwe_on_both(
    "order_value",
    "derived{derived=Int(10)} then derived{derived=Int(11)}",
    async fn(driver) {
      cwe_order_run(
        driver,
        false,
        @runtime.ComputationOutput::Value(cwe_int(11L)),
      )
    },
  )
}

///|
async test "computation write order: a write through the context comes before the returned RecordPatch" {
  cwe_on_both(
    "order_patch",
    "derived{derived=Int(10)} then second{derived=Int(10) second=Int(12)}",
    async fn(driver) {
      cwe_order_run(
        driver,
        true,
        @runtime.ComputationOutput::RecordPatch(Map([("second", cwe_int(12L))])),
      )
    },
  )
}
