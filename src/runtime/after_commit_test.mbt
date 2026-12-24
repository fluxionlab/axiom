// What the framework does once a transaction has committed: who is told, by which way, and what the
// result of a dispatch says about it.

///|
/// The lines of the sources of this package, tests left aside, that have `text`, each with the name
/// of its file. The sources are the same for every target, so it is enough to look at them on one.
#cfg(target="js")
extern "js" fn source_lines_with(text : String) -> String =
  #| (text) => {
  #|   const fs = require("node:fs"), dir = "src/runtime";
  #|   return fs.readdirSync(dir)
  #|     .filter(name => name.endsWith(".mbt") && !/_(wb)?test\.mbt$/.test(name))
  #|     .flatMap(name => fs.readFileSync(dir + "/" + name, "utf8").split("\n")
  #|       .filter(line => line.includes(text)).map(line => name + ": " + line.trim()))
  #|     .join("\n");
  #| }

///|
/// The compiler refuses a hook events that are still wrapped (`KeptEvents`), but cannot tell where
/// an array of them comes from. So there is one place that calls the hooks after a commit, and it
/// makes a copy for each, without the secret columns.
#cfg(target="js")
test "the hooks are told of a commit in one place" {
  assert_eq(
    source_lines_with(".after_commit("),
    "after_commit.mbt: hook.after_commit(operation_id, self.told_events(events)) catch {",
  )
}

///|
/// `Later` asks to be run again at 9000, once for each `key`.
fn deferring_schema() -> @core.Schema raise {
  @core.Schema::compile([
    @core.SchemaModule::new("deferring", interactions=[
      @core.Interaction::public(
        name="Later",
        action=@core.Action::new("later"),
        payload=Some(
          @core.Payload::new([
            @core.PayloadItem::new("key", Scalar(String), required=true),
          ]),
        ),
        idempotency=Some(@core.IdempotencySpec::new("payload.key")),
      ),
    ]),
  ])
}

///|
async test "a dispatch tells the deferral that its action asked for, and tells it again for the same key" {
  let run = async fn(driver : &@driver.DatabaseDriver) -> Array[Int64?] {
    let ctrl = @runtime.Controller::new(deferring_schema(), driver)
    let calls = Ref(0)
    ctrl.register_action("Later", (writer, _ctx) => {
      calls.val += 1
      writer.defer_scheduled_trigger(9000L)
    })
    ctrl.register_post_commit("Later", c => {
      c.after_dispatch_context.clear()
      None
    })
    ctrl.setup()
    let ctx = (key : String) => {
      @runtime.InteractionContext::new(
        payload=Map([("key", @driver.SqlValue::Text(key))]),
      )
    }
    let told : Array[Int64?] = []
    for key in ["a", "a"] {
      let result = ctrl.dispatch("Later", ctx(key))
      assert_eq(result.after_dispatch_context.length(), 0)
      told.push(result.scheduled_trigger_deferred_to_ms)
    }
    let together = ctrl.run_in_business_transaction(
      @runtime.BusinessTransactionOptions::default(),
      async fn(bt) { bt.dispatch("Later", ctx("b")) },
    )
    told.push(together.value.scheduled_trigger_deferred_to_ms)
    told.push(together.dispatch_results[0].scheduled_trigger_deferred_to_ms)
    assert_eq(calls.val, 2)
    told
  }
  let wanted : Array[Int64?] = [
    Some(9000L),
    Some(9000L),
    Some(9000L),
    Some(9000L),
  ]
  let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  assert_eq(run(sqlite), wanted)
  sqlite.close()
  @driver.with_isolated_pg_db("after_commit_deferral", async fn(pg) {
    assert_eq(run(pg), wanted)
  })
}

///|
priv struct RefusingHook {
  told : Array[String]
}

///|
impl @runtime.RuntimeHook for RefusingHook with fn on_setup(_self, _s, _d) {
  ()
}

///|
impl @runtime.RuntimeHook for RefusingHook with fn before_commit(
  _self,
  _tx,
  _events,
) {
  ()
}

///|
impl @runtime.RuntimeHook for RefusingHook with fn after_commit(
  self,
  operation,
  _events,
) {
  self.told.push(operation)
  raise @runtime.RuntimeError::Unsupported("refused")
}

///|
impl @runtime.RuntimeHook for RefusingHook with fn on_async_scheduled(
  _self,
  _ctx,
  _comp_id,
  _target,
  _host_id,
  _payload,
) {
  ()
}

///|
async test "a recomputation that has committed says so where hooks refuse the commit, and tells each" {
  let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let ctrl = @runtime.Controller::new(deferring_schema(), sqlite)
  let told : Array[String] = []
  ctrl.register_hook(RefusingHook::{ told, })
  ctrl.register_hook(RefusingHook::{ told, })
  ctrl.setup()
  let said = try ctrl.recompute_time_dependent() catch {
    AfterCommitFailed(operation~, failures~) =>
      "\{operation}: \{failures.map(failure => failure.message).join(", ")}"
    _ => "another error"
  } noraise {
    _ => "nothing"
  }
  sqlite.close()
  assert_eq(said, "recompute_time_dependent: refused, refused")
  assert_eq(told, ["recompute_time_dependent", "recompute_time_dependent"])
}
