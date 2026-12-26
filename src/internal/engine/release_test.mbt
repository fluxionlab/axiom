///|
let people : Array[(String, String, @plan.Cells)] = [
  ("User", "ann", Map([("name", Text("Ann")), ("standing", Text("Active"))])),
  ("User", "bob", Map([("name", Text("Bob")), ("standing", Text("Active"))])),
  ("User", "cat", Map([("name", Text("Cat")), ("standing", Text("Stopped"))])),
  ("Order", "o1", Map([("owner", Text("ann")), ("amount", Int(100L))])),
  ("Order", "o2", Map([("owner", Text("cat")), ("amount", Int(100L))])),
]

///|
fn paying(
  who : String,
  order : String,
  amount : Int64,
  key : String,
) -> @run.Cause {
  Asked(
    interaction="PayOut",
    by=by_user(who),
    cells=Map([
      ("order", Text(order)),
      ("amount", Int(amount)),
      ("key", Text(key)),
    ]),
    seen=Map([]),
  )
}

///|
/// The code it is refused with.
async fn refused(f : async () -> @run.Outcome) -> String {
  ignore(f()) catch {
    @run.Stop::Refused(plan, ..) => return plan.code
    error => raise error
  }
  "it went through"
}

///|
async fn payouts_once(bench : @trial.Bench) -> Unit {
  let engine = bench.engine
  bench.seed(people)
  let done = @engine.dispatch(engine, paying("ann", "o1", 60L, "k1"))
  guard done.result is Some((row, Some("Asking"))) && done.event is Some(_) else {
    fail("the answer is \{@debug.to_string(done)}")
  }
  assert_eq(done.born, [row])
  guard bench.table("Payout") is [one] else { fail("there is one payout") }
  assert_eq(
    one.cells,
    cells([
      ("order", Text("o1")),
      ("amount", Int(60L)),
      ("state", Text("Asking")),
      ("reference", Null),
    ]),
  )
  assert_eq(bench.table("Order")[0].cells.get("paid_out"), Some(Int(60L)))
  // More than there is left: nothing of it stays.
  assert_eq(
    refused(() => @engine.dispatch(engine, paying("ann", "o1", 41L, "k2"))),
    "more_than_there_is",
  )
  assert_eq(bench.table("Payout").length(), 1)
  assert_eq(bench.table("Order")[0].cells.get("paid_out"), Some(Int(60L)))
  // Not his, not there, and one who no longer counts.
  assert_eq(
    refused(() => @engine.dispatch(engine, paying("bob", "o1", 1L, "k3"))),
    "not_found",
  )
  assert_eq(
    refused(() => @engine.dispatch(engine, paying("ann", "o9", 1L, "k4"))),
    "not_found",
  )
  assert_eq(
    refused(() => @engine.dispatch(engine, paying("cat", "o2", 1L, "k5"))),
    "stopped",
  )
  assert_eq(
    refused(() => @engine.dispatch(engine, paying("ann", "o1", 0L, "k6"))),
    "nothing_to_pay",
  )
  // The same thing asked again is told what came of it, but for the versions, and done once.
  let again = @engine.dispatch(engine, paying("ann", "o1", 60L, "k1"))
  assert_eq(again, { ..done, versions: Map([]), replayed: true, })
  assert_eq(bench.table("Payout").length(), 1)
  assert_eq(
    refused(() => @engine.dispatch(engine, paying("ann", "o1", 61L, "k1"))),
    "replay_mismatch",
  )
  // The other side has answered.
  let env = engine.env
  let received = "r1"
  @driver.with_transaction(env.cap, env.driver, async fn(tx) {
    ignore(
      @land.keep(tx, engine.tables, {
        id: received,
        cause: Completed("SendPayout"),
        host: Some(row),
        their_key: None,
        at: 1L,
        by: [],
        cells: Map([("reference", Text("b7"))]),
      }),
    )
  })
  let answer = @run.Cause::Answered(
    received=Some(received),
    process="SendPayout",
    host=row,
    against=None,
    Completed(Map([("reference", Text("b7"))])),
  )
  let sent = @engine.dispatch(engine, answer)
  assert_eq(sent.nowhere, false)
  guard bench.table("Payout") is [one] else { fail("there is one payout") }
  assert_eq(one.cells.get("state"), Some(Text("Sent")))
  assert_eq(one.cells.get("reference"), Some(Text("b7")))
  assert_eq(one.version, 2)
  assert_eq(bench.table("Order")[0].cells.get("sent"), Some(Int(60L)))
  assert_eq(bench.table("Entry").map(r => r.cells), [
    cells([("order", Text("o1")), ("before", Int(0L)), ("after", Int(60L))]),
  ])
  // It is not waiting any more, so that a second answer finds nothing to do.
  let late = @engine.dispatch(engine, answer)
  assert_eq((late.nowhere, late.event), (true, None))
  assert_eq(bench.table("Entry").length(), 1)
  let how = async fn(id : String) {
    let found = env.driver.query(
      "SELECT id FROM \{@names.kernel_table(Received)} WHERE id = '\{id}' AND conclusion = 'done'",
      [],
    )
    let troubles = @driver.with_transaction(env.cap, env.driver, async fn(tx) {
      @land.troubles(tx, engine.tables, "nowhere")
    })
    (found.length(), troubles.length())
  }
  assert_eq(how("r1"), (1, 0))
  // One that has not been done finds nothing to do either. That is its end.
  @driver.with_transaction(env.cap, env.driver, async fn(tx) {
    ignore(
      @land.keep(tx, engine.tables, {
        id: "r2",
        cause: Completed("SendPayout"),
        host: Some(row),
        their_key: None,
        at: 2L,
        by: [],
        cells: Map([("reference", Text("b8"))]),
      }),
    )
  })
  assert_eq(how("r2"), (0, 0))
  let late = @engine.dispatch(
    engine,
    Answered(
      received=Some("r2"),
      process="SendPayout",
      host=row,
      against=None,
      Completed(Map([("reference", Text("b8"))])),
    ),
  )
  assert_eq((late.nowhere, late.event), (true, None))
  assert_eq(how("r2"), (1, 0))
}

///|
async test "one payout, from the asking to the answer, on SQLite" {
  @trial.on_sqlite(payments, payments_codes, bench => {
    plainly(() => payouts_once(bench))
  })
}

///|
async test "one payout, from the asking to the answer, on PostgreSQL" {
  @trial.on_postgres("payout", async fn(url) {
    let bench = @trial.Bench::postgres(
      url~,
      schema="axiom_test_bench",
      payments,
      payments_codes,
    )
    plainly(() => payouts_once(bench))
    bench.close()
  })
}
