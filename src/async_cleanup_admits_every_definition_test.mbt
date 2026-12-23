// A cleanup admits every definition the engine has before it executes a statement. One that may
// not have its task table is refused although another came before it, and no task of that one is
// deleted.
//
// Runs on SQLite and on PostgreSQL. Helpers of `async_task_table_late_registration_test.mbt`.

///|
async test "a cleanup is refused for the second definition before it deletes tasks of the first" {
  css_on_both("aca", async fn(driver) {
    let schema = ltr_schema(true)
    let ctrl = @runtime.Controller::new(
      schema,
      driver,
      registry=@computations.builtin_computation_registry(schema),
    )
    let engine = @async_computations.AsyncComputationEngine::new()
    engine.register(
      ltr_def(ltr_summary_id, Property(entity="Hst", property="summary"), ""),
    )
    engine.attach(ctrl)
    ctrl.setup()
    let writer = ctrl.test_writer(@test_support.TestCap::mint())
    let _ = writer.create_fact(
      "Hst",
      Map([("id", css_text("h")), ("name", css_text("h"))]),
    )
    let _ = writer.create_fact(
      "Tk",
      Map([("label", css_text("t")), ("status", css_text("applied"))]),
    )
    for task in engine.list_tasks(driver, ltr_summary_id) {
      let _ = engine.complete_task_as_worker(
        driver,
        ltr_summary_id,
        task.id,
        Json::null(),
      )
      let _ = engine.handle_async_return(ctrl, ltr_summary_id, task.id)
    }
    let own = driver
      .dialect()
      .quote_identifier(engine.task_table_name(ltr_summary_id))
    // The table of the entity `Tk`
    engine.register(ltr_late_def("", "Tk"))
    let outcome = ltr_outcome("Tk", async fn() raise Error {
      let _ = engine.cleanup_async_tasks(ctrl)
    })
    assert_eq(
      (
        outcome,
        driver.query("SELECT 1 FROM \{own}", []).length(),
        ltr_tk_rows(ctrl),
      ),
      ("refused", 1, [("t", "applied")]),
    )
  })
}
