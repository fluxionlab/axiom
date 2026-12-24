// A timer a computation asks for is stored, or the request is refused: where no hook of the
// controller keeps timers, nothing would ever fire it.
//
// Every scenario runs on SQLite and on PostgreSQL. Helpers of `timers_set_in_migration_test.mbt`
// and `timer_set_in_async_return_test.mbt`.

///|
async test "a schema whose computations wait for the time is refused without an engine for timers" {
  let targets : Array[@core.BindingTarget] = [
    Property(record="Host", property="n"),
    Global("g"),
  ]
  for target in targets {
    css_on_both("tkr_setup", async fn(db) {
      let schema = tsm_schema([("timed", target)])
      let without = tsm_controller(db, schema)
      let refused = css_outcome(async fn() raise Error { without.setup() })
      assert_true(refused.contains("timed"))
      let with_engine = tsm_controller(db, schema)
      let _ = tsm_engine(with_engine)
      with_engine.setup()
    })
  }
}

///|
async test "a timer set in a dispatch without an engine for timers fails the dispatch" {
  css_on_both("tkr_dispatch", async fn(db) {
    let schema = tsm_schema([("own", Property(record="Host", property="n"))])
    let ctrl = tsm_controller(db, schema)
    ctrl.setup()
    let refused = css_outcome(async fn() raise Error {
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact("Host", Map([("id", css_text("h"))]))
    })
    assert_true(refused.contains("own"))
    assert_eq(ctrl.find_records("Host").length(), 0)
  })
}

///|
async test "a timer set in async_return without an engine for timers leaves the task to be applied" {
  css_on_both("tkr_async", async fn(db) {
    let (ctrl, engine, _) = tar_run(
      db,
      {
        target: Property(record="Host", property="n"),
        at_once: false,
        returns: async fn(ctx, host_id) {
          ctx.schedule_timer(host_id~, due_at_ms=4_000L)
        },
        ticks: [],
      },
      timers=false,
    )
    assert_eq(tar_deliver(db, ctrl, engine), "failed Success")
  })
}
