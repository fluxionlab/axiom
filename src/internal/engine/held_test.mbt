// Each lock and each step of the locking is shown to be needed: the same two dispatches meet at the
// same point, once as they are and once with that one thing left out, and then it goes wrong.

///|
/// On PostgreSQL, where two can be under way at once.
async fn at_once(
  name : String,
  program : @plan.Program,
  codes : @code.Codes,
  f : async (@trial.Bench) -> Unit,
) -> Unit {
  @trial.on_postgres(name, async fn(url) {
    let bench = @trial.Bench::postgres(
      url~,
      schema="axiom_test_bench",
      program,
      codes,
    )
    plainly(() => f(bench))
    bench.close()
  })
}

///|
/// What came of a dispatch, in a word.
async fn end_of(engine : @engine.Engine, cause : @run.Cause) -> String {
  let done = @engine.dispatch(engine, cause) catch {
    @run.Stop::Refused(plan, ..) => return plan.code
    @run.Stop::Broken(why) => return "broken: \{why}"
    error => raise error
  }
  if done.nowhere {
    "nowhere"
  } else if done.replayed {
    "replayed"
  } else {
    "done"
  }
}

///|
/// The first stands at the point until the second is through, or waits for it. `without` is left out
/// of both.
async fn meet(
  bench : @trial.Bench,
  one : @run.Cause,
  other : @run.Cause,
  at : (@run.Point) -> Bool,
  without~ : Array[@plan.Spot] = [],
) -> (String, String, Array[@run.Point]) {
  let mut met = false
  let first = @trial.Stops::new(point => {
    if !met && at(point) {
      met = true
      true
    } else {
      false
    }
  })
  let second = @trial.Stops::new(_ => false)
  let unchecked = without is [_, ..]
  let mut a = ""
  let mut b = ""
  @async.with_task_group(async fn(group) {
    group.spawn_bg(async fn() {
      a = end_of(bench.engine.probed(first.probe(without~, unchecked~)), one)
    })
    ignore(first.reached())
    group.spawn_bg(async fn() {
      b = end_of(bench.engine.probed(second.probe(without~, unchecked~)), other)
    })
    waits_or(bench, () => b != "")
    first.let_go()
  })
  (a, b, second.seen())
}

///|
/// Until the second is through or waits for a lock, however slow the machine is.
async fn waits_or(bench : @trial.Bench, through : () -> Bool) -> Unit {
  for n = 0; !through() && !somebody_waits(bench); n = n + 1 {
    guard n < 3000 else { fail("the second is neither through nor waiting") }
    @async.sleep(10)
  }
}

///|
/// Whether anybody waits for a lock in this database.
async fn somebody_waits(bench : @trial.Bench) -> Bool {
  bench.engine.env.driver.query(
    "SELECT 1 FROM pg_locks l JOIN pg_stat_activity a ON a.pid = l.pid WHERE NOT l.granted AND a.datname = current_database()",
    [],
  )
  is [_, ..]
}

///|
fn landing(point : @run.Point) -> Bool {
  point is BeforeLanding
}

///|
async fn paid(bench : @trial.Bench) -> (@plan.Value?, Int32) {
  let order = bench.table("Order")[0]
  (order.cells.get("paid_out"), bench.table("Payout").length())
}

///|
async test "two at once pay out of one order, and it is not paid out twice" {
  at_once("total", payments, payments_codes, async fn(bench) {
    bench.seed(people)
    let (a, b, _) = meet(
      bench,
      paying("ann", "o1", 60L, "k1"),
      paying("ann", "o1", 60L, "k2"),
      landing,
    )
    assert_eq((a, b), ("done", "more_than_there_is"))
    assert_eq(paid(bench), (Some(Int(60L)), 1))
  })
  at_once("total_out", payments, payments_codes, async fn(bench) {
    bench.seed(people)
    let (a, b, _) = meet(
      bench,
      paying("ann", "o1", 60L, "k1"),
      paying("ann", "o1", 60L, "k2"),
      landing,
      // The order is asked for the request that is sent as well.
      without=[..payments.rows_for(Total), ..payments.rows_for(SentUp)],
    )
    // Both go by what there was, and the database refuses the one that comes too late.
    assert_eq((a, b), ("more_than_there_is", "done"))
    assert_eq(paid(bench), (Some(Int(60L)), 1))
  })
}

///|
/// The plan without the guess that what is decided is about the order that was named, and without what
/// is asked of it for the request: the lock is found out only when the row is born.
let late : @plan.Program = {
  ..payments,
  doors: [],
  roots: payments.roots.map(root => {
    if root.root is Asked(_) {
      {
        ..root,
        rows: root.rows.filter(l => {
          !(l.why is SentUp || (l.why is Total && l.when is Round(_)))
        }),
      }
    } else {
      root
    }
  }),
}

///|
async test "what was read before a late lock and has changed since is read again" {
  at_once("late", late, payments_codes, async fn(bench) {
    bench.seed(people)
    let (a, b, _) = meet(
      bench,
      paying("ann", "o1", 60L, "k1"),
      paying("ann", "o1", 60L, "k2"),
      point => point is Held,
    )
    assert_eq((a, b), ("more_than_there_is", "done"))
    assert_eq(paid(bench), (Some(Int(60L)), 1))
  })
}

///|
/// The same, and to find whom else to hold it has to look at the order before that is held.
let looked : @plan.Program = {
  ..late,
  roots: late.roots.map(root => {
    if root.root is Asked(_) {
      {
        ..root,
        rows: [
          ..root.rows,
          lock(
            "User",
            Told(
              node=1,
              cell(Event, "Payout", "owner", Id("User"), hops=[
                { via: "order", to: "Order", maybe: false, now: false, },
              ]),
            ),
            KeyShare,
            Mine,
            when=Node(1),
          ),
        ],
      }
    } else {
      root
    }
  }),
}

///|
async test "a row looked at on the way to another lock, and changed before it is held itself" {
  at_once("looked", looked, payments_codes, async fn(bench) {
    bench.seed(people)
    let late : (@run.Point) -> Bool = point => {
      point is BeforeRow({ entity: "Order", .. }, Change, _)
    }
    let first = @trial.Stops::new(late)
    let mut a = ""
    @async.with_task_group(async fn(group) {
      group.spawn_bg(async fn() {
        a = end_of(
          bench.engine.probed(first.probe()),
          paying("ann", "o1", 60L, "k1"),
        )
      })
      ignore(first.reached())
      assert_eq(end_of(bench.engine, paying("ann", "o1", 60L, "k2")), "done")
      first.let_go()
      // It begins again, and holds the order from the start.
      ignore(first.reached())
      first.let_go()
    })
    assert_eq(a, "more_than_there_is")
    assert_eq(paid(bench), (Some(Int(60L)), 1))
    assert_eq(first.seen().filter(p => p is Again(_)).length(), 1)
  })
}

///|
async test "the same thing asked twice at once is done once, and told twice" {
  let run = async fn(without : Array[@plan.Spot]) {
    let mut again = false
    at_once("once", payments, payments_codes, async fn(bench) {
      bench.seed(people)
      let (a, b, seen) = meet(
        bench,
        paying("ann", "o1", 10L, "k1"),
        paying("ann", "o1", 10L, "k1"),
        landing,
        without~,
      )
      assert_eq((a, b), ("done", "replayed"))
      assert_eq(paid(bench), (Some(Int(10L)), 1))
      again = seen.iter().any(p => p is Again(_))
    })
    again
  }
  // Without the lock the database finds it out, and only at the very end.
  assert_eq((run([]), run(payments.keys_for(Once))), (false, true))
}

///|
async fn asking(
  bench : @trial.Bench,
  id : String,
  amount : Int64,
) -> (@plan.RowKey, @run.Cause) {
  let done = @engine.dispatch(bench.engine, paying("ann", "o1", amount, id))
  guard done.result is Some((row, _)) else { fail("nothing was asked") }
  let env = bench.engine.env
  let kept : @land.Received = {
    id,
    cause: Completed("SendPayout"),
    host: Some(row),
    their_key: None,
    at: 1L,
    by: [],
    cells: Map([("reference", Text(id))]),
  }
  @driver.with_transaction(env.cap, env.driver, async fn(tx) {
    ignore(@land.keep(tx, bench.engine.tables, kept))
  })
  (
    row,
    Answered(
      received=Some(id),
      process="SendPayout",
      host=row,
      against=None,
      Completed(kept.cells),
    ),
  )
}

///|
async test "two answers at once add up on the order" {
  let run = async fn(without : Array[@plan.Spot]) {
    let mut sent = None
    at_once("host", payments, payments_codes, async fn(bench) {
      bench.seed(people)
      let (_, one) = asking(bench, "r1", 10L)
      let (_, other) = asking(bench, "r2", 20L)
      let (a, b, _) = meet(bench, one, other, landing, without~)
      assert_eq((a, b), ("done", "done"))
      sent = bench.table("Order")[0].cells.get("sent")
    })
    sent
  }
  assert_eq(
    (run([]), run(payments.rows_for(Host))),
    (Some(Int(30L)), Some(Int(10L))),
  )
}

///|
async test "one answer told twice at once is done once" {
  let run = async fn(without : Array[@plan.Spot]) {
    let mut out = ("", 0)
    at_once("answer", payments, payments_codes, async fn(bench) {
      bench.seed(people)
      let (row, one) = asking(bench, "r1", 10L)
      let other = @run.Cause::Answered(
        received=None,
        process="SendPayout",
        host=row,
        against=None,
        Completed(Map([("reference", Text("again"))])),
      )
      let (a, b, _) = meet(bench, one, other, landing, without~)
      assert_eq(a, "done")
      out = (b, bench.table("Entry").length())
    })
    out
  }
  assert_eq(run([]), ("nowhere", 1))
  assert_eq(
    run([..payments.rows_for(Answered), ..payments.rows_for(Host)]),
    ("done", 2),
  )
}

///|
async test "whoever had to wait takes the time after he has waited" {
  at_once("now", payments, payments_codes, async fn(bench) {
    bench.seed(people)
    let first = @trial.Stops::new(landing)
    let second = @trial.Stops::new(_ => false)
    let mut through = false
    @async.with_task_group(async fn(group) {
      group.spawn_bg(async fn() {
        ignore(
          @engine.dispatch(
            bench.engine.probed(first.probe()),
            paying("ann", "o1", 10L, "k1"),
          ),
        )
      })
      ignore(first.reached())
      group.spawn_bg(async fn() {
        ignore(
          @engine.dispatch(
            bench.engine.probed(second.probe()),
            paying("ann", "o1", 10L, "k2"),
          ),
        )
        through = true
      })
      waits_or(bench, () => through)
      assert_true(!through)
      bench.clock.pass(5000L)
      first.let_go()
    })
    let time = (stops : @trial.Stops) => {
      let out = []
      for point in stops.seen() {
        if point is Now(now) {
          out.push(now)
        }
      }
      out
    }
    // It is taken again when more has to be held; the last is the one that counts.
    guard (time(first), time(second)) is ([.., one], [.., other]) else {
      fail("each takes the time")
    }
    assert_eq(other - one, 5000L)
  })
}

///|
/// What keeps the plan right: a dispatch in a test ends where it goes by something that it does not hold,
/// or holds so loosely that another could still change it.
async test "what is held only so that it stays there is not held for what stands in it" {
  let loose : @plan.Program = {
    ..payments,
    roots: payments.roots.map(root => {
      ..root,
      rows: root.rows.map(l => { ..l, strength: KeyShare, }),
    }),
  }
  plainly(() => {
    @trial.on_both("loosely", loose, payments_codes, async fn(bench) {
      bench.seed(people)
      assert_eq(
        end_of(bench.engine, paying("ann", "o1", 60L, "k1")),
        "broken: Order o1.paid_out is asked for and the row is not held",
      )
    })
  })
}
