///|
async fn Bench::sets(
  self : Bench,
  id : String,
  column : String,
  at : Int64,
) -> Unit {
  self.run("UPDATE \"Bill\" SET \"\{column}\" = \{at} WHERE \"id\" = '\{id}'")
}

///|
/// One process that goes on from round to round.
priv struct Runs {
  desk : Desk
  counts : Counts
}

///|
fn Bench::runs(self : Bench, hold~ : Hold = Hold::none()) -> Runs {
  { desk: self.process(hold~), counts: Counts::new(), }
}

///|
async fn Runs::due(self : Runs) -> Int32 {
  self.desk.due_round(self.counts, @run.Halt::new()).did
}

///|
async test "a timer goes off when its moment has come, and once" {
  on_both("once", async fn(bench) {
    let one = bench.runs()
    bench.sets("b1", "reminds", 2000L)
    let round = one.desk.due_round(one.counts, @run.Halt::new())
    assert_eq(round, { did: 0, more: false, next_at: Some(2000L), })
    bench.now = 1999L
    assert_eq(one.due(), 0)
    bench.now = 2000L
    assert_eq(one.due(), 1)
    // It leaves the row as it is.
    for _ in 0..<3 {
      bench.now += 60_000L
      assert_eq(one.due(), 0)
    }
    assert_eq(bench.did, ["b1 Remind"])
    // Another moment: the old one does not count any more, the new one does, once.
    bench.sets("b1", "reminds", 500_000L)
    assert_eq(one.due(), 0)
    bench.sets("b1", "reminds", 600_000L)
    bench.now = 500_000L
    assert_eq(one.due(), 0)
    bench.now = 600_000L
    assert_eq(one.due(), 1)
    assert_eq(one.due(), 0)
    assert_eq(bench.did, ["b1 Remind", "b1 Remind"])
  })
}

///|
async test "timers and what was received go by their moments, whoever does them" {
  for way in ["due", "received", "receive"] {
    on_both("order_\{way}", async fn(bench) {
      let one = bench.runs()
      bench.sets("b1", "lapses", 4000L)
      bench.sets("b1", "reminds", 2000L)
      bench.sets("b2", "lapses", 3000L)
      bench.sets("b2", "reminds", 9000L)
      // Received, and nobody has had time for it.
      for one in [(3000L, "a"), (2000L, "b"), (3500L, "c")] {
        bench.now = one.0
        bench.ways["\{one.1} 1"] = NoTime
        let quiet : Desk = { ..bench.process(), program: small(Every(1L)), }
        let _ = { ..quiet, program: { ..quiet.program, timers: [], }, }.receive(
          paid(one.1, 1L),
        )
      }
      bench.ways.clear()
      bench.now = 5000L
      let order = ["b 1", "b1 Remind", "a 1", "b2 Lapse", "c 1", "b1 Lapse"]
      match way {
        "due" => {
          assert_eq(one.due(), 6)
          assert_eq(bench.did, order)
        }
        "received" => {
          // The last timer is not before anything received.
          let round = one.desk.received_round(one.counts, @run.Halt::new())
          assert_eq(round.did, 5)
          assert_eq(bench.did, order[:5].to_owned())
        }
        _ => {
          assert_eq(told(one.desk.receive(paid("d", 1L))), "done")
          assert_eq(bench.did, [..order, "d 1"])
        }
      }
    })
  }
}

///|
async test "what cannot be done keeps timers waiting; when it is given up, only those it names" {
  on_both("held", async fn(bench) {
    let one = bench.runs()
    bench.sets("b1", "lapses", 5000L)
    bench.sets("b1", "reminds", 900L)
    bench.sets("b2", "lapses", 6000L)
    bench.ways["a 5"] = Breaks
    // Received after the first moment and before the others.
    assert_eq(told(one.desk.receive(paid("a", 5L, bill="b1"))), "waiting")
    assert_eq(bench.did, ["b1 Remind"])
    bench.now = 7000L
    let round = one.desk.due_round(one.counts, @run.Halt::new())
    assert_eq(round, { did: 0, more: false, next_at: Some(67_000L), })
    bench.now += 60_000L
    assert_eq(one.due(), 0)
    bench.now += 60_000L
    // It has failed three times.
    assert_eq(one.due(), 2)
    assert_eq(bench.did, ["b1 Remind", "b2 Lapse"])
    assert_eq(left(one.desk), [("Paid", "gave_up")])
    assert_eq(one.due(), 0)
    one.desk.close(clerk, one.desk.leftovers(clerk)[0].id, "enough")
    assert_eq(one.due(), 1)
    assert_eq(bench.did, ["b1 Remind", "b2 Lapse", "b1 Lapse"])
  })
}

///|
async test "what was received after the moment keeps nothing waiting" {
  on_both("not_held", async fn(bench) {
    let one = bench.runs()
    bench.ways["b1 completed"] = Says("moved_on")
    bench.ways["a 5"] = Says("moved_on")
    // Refused by the business: it has been heard, and that was the answer.
    assert_eq(told(one.desk.receive(paid("a", 5L, bill="b1"))), "moved_on")
    bench.sets("b1", "lapses", 2000L)
    bench.ways["b 5"] = Breaks
    bench.now = 2001L
    let quiet : Desk = {
      ..one.desk,
      program: { ..one.desk.program, timers: [], },
    }
    assert_eq(told(quiet.receive(paid("b", 5L, bill="b1"))), "waiting")
    // Nor does what somebody has to see to.
    assert_eq(told(quiet.receive(paid("a", 6L, bill="b1"))), "kept_for_review")
    assert_eq(one.due(), 1)
    assert_eq(bench.did, ["b1 Lapse"])
  })
}

///|
async test "a change of mind nobody has seen to keeps the timers of its row waiting" {
  on_both("turned_held", async fn(bench) {
    let one = bench.runs()
    let desk = one.desk
    // Failed, then done, and that cannot be taken in.
    assert_eq(
      told(desk.receive(answered("b1", Failed(code="x", message="")))),
      "done",
    )
    bench.run("UPDATE \"Bill\" SET \"state\" = 'Asking' WHERE \"id\" = 'b1'")
    bench.ways["b1 turned completed"] = Says("moved_on")
    assert_eq(
      told(desk.receive(answered("b1", Completed(receipt)))),
      "moved_on",
    )
    bench.sets("b1", "lapses", 2000L)
    bench.sets("b2", "lapses", 2000L)
    bench.now = 2000L
    assert_eq(one.due(), 1)
    assert_eq(bench.did, ["b1 failed x", "b2 Lapse"])
    bench.ways.clear()
    // Somebody has it done after all; then the old letter comes once more.
    bench.now = 3000L
    assert_eq(told(desk.try_again(clerk, desk.leftovers(clerk)[0].id)), "done")
    bench.run("UPDATE \"Bill\" SET \"state\" = 'Asking' WHERE \"id\" = 'b1'")
    assert_eq(
      told(desk.receive(answered("b1", Failed(code="x", message="")))),
      "kept_for_review",
    )
    bench.sets("b1", "lapses", 4000L)
    bench.now = 4000L
    assert_eq(one.due(), 0)
    for l in desk.leftovers(clerk) {
      desk.close(clerk, l.id, "seen to")
    }
    assert_eq(one.due(), 1)
    assert_eq(bench.did, [
      "b1 failed x", "b2 Lapse", "b1 turned completed", "b1 Lapse",
    ])
  })
}

///|
async test "where nobody looks at what is left, no timer waits for that" {
  on_both("nobody", async fn(bench) {
    let one = bench.process()
    let program : @plan.Program = {
      ..one.program,
      unfinished: Some({
        who: None,
        why: "it is a test",
        tries: 1,
        apart: 60_000L,
      }),
    }
    let one : Runs = { desk: { ..one, program, }, counts: Counts::new(), }
    bench.ways["a 5"] = Breaks
    assert_eq(told(one.desk.receive(paid("a", 5L, bill="b1"))), "waiting")
    bench.sets("b1", "lapses", 2000L)
    bench.now = 2000L
    assert_eq(one.due(), 2)
    assert_eq(bench.did, ["b1 Lapse"])
  })
}

///|
async test "a timer that hangs on another row goes by what that is now" {
  on_both("by_reference", async fn(bench) {
    let one = bench.runs()
    bench.sets("b1", "reminds", 2000L)
    bench.sets("b2", "reminds", 3000L)
    bench.run("UPDATE \"Firm\" SET \"title\" = 'Apex' WHERE \"id\" = 'fb1'")
    bench.now = 4000L
    assert_eq(one.due(), 1)
    assert_eq(bench.did, ["b2 Remind"])
    bench.run("UPDATE \"Firm\" SET \"title\" = 'Acme'")
    assert_eq(one.due(), 1)
    assert_eq(bench.did, ["b2 Remind", "b1 Remind"])
  })
}

///|
async test "a timer that is refused waits for somebody, and nothing waits for it" {
  on_both("timer_refused", async fn(bench) {
    let one = bench.runs()
    let desk = one.desk
    bench.sets("b1", "reminds", 2000L)
    bench.sets("b1", "lapses", 3000L)
    bench.sets("b2", "lapses", 3000L)
    bench.now = 3000L
    bench.ways["b1 Remind"] = Says("too_many")
    bench.ways["b2 Lapse"] = Says("too_many")
    assert_eq(one.due(), 3)
    assert_eq(one.due(), 0)
    assert_eq(bench.did, ["b1 Lapse"])
    assert_eq(left(desk), [("Lapse", "too_many"), ("Remind", "too_many")])
    let id = (at : String) => {
      async fn() {
        desk.leftovers(clerk).iter().find_first(l => l.at == at).unwrap().id
      }
    }
    let lapse = id("Lapse")()
    // It is still refused, then it is not.
    assert_eq(told(desk.try_again(clerk, lapse)), "too_many")
    assert_eq(one.due(), 0)
    bench.ways.clear()
    assert_eq(told(desk.try_again(clerk, lapse)), "done")
    assert_eq(bench.did, ["b1 Lapse", "b2 Lapse"])
    assert_eq(told(desk.try_again(clerk, lapse)), "not_found")
    // The row has gone on: that is no more to be done.
    let remind = id("Remind")()
    guard desk.try_again(clerk, remind) is Done({ nowhere: true, .. }) else {
      fail("done")
    }
    assert_eq(left(desk), [])
  })
}

///|
async test "a timer that is closed does not go off for that moment, but for another" {
  on_both("timer_closed", async fn(bench) {
    let one = bench.runs()
    let desk = one.desk
    bench.sets("b1", "reminds", 2000L)
    bench.now = 2000L
    bench.ways["b1 Remind"] = Says("too_many")
    assert_eq(one.due(), 1)
    bench.ways.clear()
    let id = desk.leftovers(clerk)[0].id
    desk.close(clerk, id, "enough")
    assert_eq(one.due(), 0)
    let mut again = ""
    desk.close(clerk, id, "enough") catch {
      @run.Stop::Refused(why, ..) => again = why.code
      err => raise err
    }
    assert_eq(again, "already_closed")
    assert_eq(told(desk.try_again(clerk, id)), "already_closed")
    bench.sets("b1", "reminds", 3000L)
    bench.now = 3000L
    assert_eq(one.due(), 1)
    assert_eq(bench.did, ["b1 Remind"])
  })
}

///|
async test "a timer that fails is tried again, and what comes after it waits" {
  on_both("timer_fails", async fn(bench) {
    let one = bench.runs()
    bench.sets("b1", "lapses", 2000L)
    bench.sets("b2", "lapses", 3000L)
    bench.now = 3000L
    bench.ways["b1 Lapse"] = Breaks
    for _ in 0..<2 {
      assert_eq(one.due(), 0)
      // At once again does not count.
      assert_eq(one.due(), 0)
      assert_eq(told(one.desk.receive(paid("a", 5L))), "waiting")
      assert_eq(left(one.desk), [])
      bench.now += 60_000L
    }
    assert_eq(one.due(), 3)
    assert_eq(bench.did, ["a 5", "b2 Lapse"])
    assert_eq(left(one.desk), [("Lapse", "gave_up")])
  })
}

///|
/// A process that ends in the middle of a timer.
async fn Bench::dies_at_it(self : Bench) -> Bool {
  let hold = Hold::none()
  let one = self.runs(hold~)
  let there = Ref(false)
  hold.asked = Some(async fn() {
    there.val = true
    @async.sleep(60_000)
  })
  @async.with_task_group(async fn(group) {
    let task = group.spawn(() => one.due(), allow_failure=true)
    while !there.val && task.try_wait() is None {
      @async.sleep(5)
    }
    task.cancel()
  })
  there.val
}

///|
async test "a timer that ends the process three times is given up too" {
  on_both("timer_ends", async fn(bench) {
    bench.sets("b1", "lapses", 2000L)
    bench.sets("b2", "lapses", 3000L)
    bench.now = 3000L
    // Twice within a minute counts once.
    assert_true(bench.dies_at_it())
    for _ in 0..<3 {
      assert_true(bench.dies_at_it())
      bench.now += 60_000L
    }
    let one = bench.runs()
    // Until now somebody might still have been at it.
    assert_eq(left(one.desk), [])
    assert_eq(one.due(), 2)
    assert_eq(bench.did, ["b2 Lapse"])
    assert_eq(left(one.desk), [("Lapse", "gave_up")])
    // Nothing of the counting is left, and it can be done once more.
    let counted = async fn() {
      bench.driver
      .query("SELECT 1 FROM \"_Trouble_\" WHERE \"kind\" = '\{Trying}'", [])
      .length()
    }
    assert_eq(counted(), 0)
    let id = one.desk.leftovers(clerk)[0].id
    assert_eq(told(one.desk.try_again(clerk, id)), "done")
    assert_eq(bench.did, ["b2 Lapse", "b1 Lapse"])
    assert_eq(counted(), 0)
  })
}

///|
async test "a timer the database has no time for was not tried" {
  on_both("timer_no_time", async fn(bench) {
    let one = bench.runs()
    bench.sets("b1", "lapses", 2000L)
    bench.now = 2000L
    bench.ways["b1 Lapse"] = NoTime
    for _ in 0..<20 {
      assert_eq(one.due(), 0)
      bench.now += 60_000L
    }
    bench.ways.clear()
    assert_eq(one.due(), 1)
    assert_eq(left(one.desk), [])
  })
}

///|
async test "an older version lets no timer go off" {
  on_both("timer_older", async fn(bench) {
    let one = bench.runs()
    bench.sets("b1", "lapses", 2000L)
    bench.now = 2000L
    bench.older = true
    let mut outdated = false
    let _ = one.due() catch {
      @run.Stop::Outdated => {
        outdated = true
        0
      }
      err => raise err
    }
    assert_true(outdated)
    assert_eq(bench.did, [])
  })
}

///|
async test "whoever is asked to stop finishes what he is at, and takes nothing more" {
  on_both("timer_halt", async fn(bench) {
    let hold = Hold::none()
    let one = bench.runs(hold~)
    bench.sets("b1", "lapses", 2000L)
    bench.sets("b2", "lapses", 2001L)
    bench.now = 3000L
    let halt = @run.Halt::new()
    hold.landed = Some(fn() { halt.ask() })
    assert_eq(one.desk.due_round(one.counts, halt), {
      did: 1,
      more: true,
      next_at: None,
    })
    assert_eq(bench.did, ["b1 Lapse"])
  })
}

///|
async test "a timer nobody does is told after an hour, and can be called off" {
  on_both("not_fired", async fn(bench) {
    let one = bench.runs()
    let desk = one.desk
    bench.sets("b1", "lapses", 2000L)
    bench.sets("b1", "reminds", 2000L)
    bench.run("UPDATE \"Firm\" SET \"title\" = 'Apex'")
    bench.now = 3_601_999L
    assert_eq(left(desk), [])
    bench.now += 1L
    assert_eq(left(desk), [("Lapse", "not_fired")])
    let id = desk.leftovers(clerk)[0].id
    assert_eq(told(desk.try_again(clerk, id)), "kept_waiting")
    desk.close(clerk, id, "enough")
    assert_eq(left(desk), [])
    assert_eq(one.due(), 0)
  })
}

///|
async test "more rows than are read at a time" {
  on_both("pages", async fn(bench) {
    let one = bench.runs()
    // None of the first goes off, and many have the same moment.
    for i in 0..<120 {
      for sql in rows_of("c\{1000 + i}") {
        bench.run(sql)
      }
    }
    bench.run("UPDATE \"Bill\" SET \"reminds\" = 2000")
    bench.run(
      "UPDATE \"Firm\" SET \"title\" = 'Apex' WHERE \"id\" <> 'fc1119' AND \"id\" <> 'fc1070'",
    )
    bench.now = 2000L
    assert_eq(one.due(), 2)
    assert_eq(bench.did, ["c1070 Remind", "c1119 Remind"])
  })
}

///|
async test "postgres: two that see the same timer: it goes off once" {
  on_postgres("timer_twice", async fn(bench) {
    let hold = Hold::none()
    let one = bench.runs(hold~)
    let two = bench.runs()
    bench.sets("b1", "reminds", 2000L)
    bench.now = 2000L
    let second = Ref(-1)
    @async.with_task_group(async fn(group) {
      hold.landed = Some(async fn() {
        group.spawn_bg(async fn() { second.val = two.due() })
        bench.waits(1L)
      })
      assert_eq(one.due(), 1)
    })
    assert_eq(second.val, 0)
    assert_eq(bench.lines(), 1L)
    assert_eq(left(one.desk), [])
  })
}

///|
async test "postgres: a timer waits for what is just being written down" {
  on_postgres("timer_gate", async fn(bench) {
    let hold = Hold::none()
    let one = bench.process(hold~)
    let two = bench.runs()
    bench.sets("b1", "lapses", 2000L)
    bench.now = 2000L
    @async.with_task_group(async fn(group) {
      // Received at the very moment, and not committed when the timer is due.
      hold.kept = Some(async fn() {
        bench.now = 3000L
        group.spawn_bg(async fn() { ignore(two.due()) })
        bench.waits(1L)
      })
      let _ = one.receive(paid("a", 5L))
    })
    assert_eq(bench.did, ["a 5", "b1 Lapse"])
  })
}

///|
async test "postgres: a moment that is put off while the timer goes for it" {
  on_postgres("timer_put_off", async fn(bench) {
    let hold = Hold::none()
    let one = bench.runs(hold~)
    bench.sets("b1", "lapses", 2000L)
    bench.now = 2000L
    hold.asked = Some(async fn() { bench.sets("b1", "lapses", 9000L) })
    assert_eq(one.due(), 0)
    assert_eq(bench.did, [])
    bench.now = 9000L
    assert_eq(one.due(), 1)
  })
}

///|
async test "what was put down as something else is not done, and keeps the timers of its row waiting" {
  on_both("otherwise", async fn(bench) {
    let one = bench.runs()
    bench.ways["a 5"] = NoTime
    assert_eq(told(one.desk.receive(paid("a", 5L, bill="b1"))), "waiting")
    // As a version put it down to which the amount had two digits after the point.
    bench.run(
      "UPDATE \"_Received_\" SET \"shape\" = REPLACE(\"shape\", 'whole number', 'number with 2 digits after the point')",
    )
    bench.ways.clear()
    bench.sets("b1", "lapses", 2000L)
    bench.sets("b2", "lapses", 2000L)
    bench.now = 2000L
    assert_eq(one.due(), 2)
    assert_eq(bench.did, ["b2 Lapse"])
    assert_eq(left(one.desk), [("Paid", "told_otherwise: amount")])
    // It is not done by anybody's wish either, but the next version may read it.
    let id = one.desk.leftovers(clerk)[0].id
    assert_eq(told(one.desk.try_again(clerk, id)), "told_otherwise")
    bench.run(
      "UPDATE \"_Received_\" SET \"shape\" = REPLACE(\"shape\", 'number with 2 digits after the point', 'whole number')",
    )
    assert_eq(told(one.desk.try_again(clerk, id)), "done")
    assert_eq(one.due(), 1)
    assert_eq(bench.did, ["b2 Lapse", "a 5", "b1 Lapse"])
  })
}

///|
async test "a round that goes wrong tells what it has done before" {
  on_both("part", async fn(bench) {
    bench.sets("b1", "lapses", 900L)
    bench.sets("b2", "lapses", 901L)
    let one = bench.process()
    let away = Ref(true)
    let desk : Desk = {
      ..one,
      current: tx => {
        (one.current)(tx)
        if away.val && bench.did.length() == 1 {
          raise @run.Broken("the database is away")
        }
      },
    }
    let counts : Counts = Counts::new()
    let halt = @run.Halt::new()
    let round = desk.due_round(counts, halt)
    assert_eq((round.did, round.more), (1, true))
    let mut told = false
    let _ = desk.due_round(counts, halt) catch {
      @run.Stop::Broken(_) => {
        told = true
        round
      }
      err => raise err
    }
    assert_true(told)
    away.val = false
    assert_eq(desk.due_round(counts, halt).did, 1)
    assert_eq(bench.did, ["b1 Lapse", "b2 Lapse"])
  })
}

///|
async test "an item that is gone, is new, or is something else in an answer: it is not done" {
  on_both("otherwise_items", async fn(bench) {
    let desk = bench.process()
    let shape = async fn(from : String, to : String) {
      bench.run(
        "UPDATE \"_Received_\" SET \"shape\" = REPLACE(\"shape\", '\{from}', '\{to}') WHERE \"conclusion\" IS NULL",
      )
    }
    let round = async fn() {
      ignore(desk.received_round(Counts::new(), @run.Halt::new()))
    }
    // It had another name.
    bench.ways["a 5"] = NoTime
    ignore(desk.receive(paid("a", 5L)))
    shape("\"amount\"", "\"sum\"")
    round()
    bench.now += 1L
    // It had one more.
    bench.ways["b 5"] = NoTime
    ignore(desk.receive(paid("b", 5L)))
    shape("{", "{\"more\":\"text\",")
    round()
    bench.now += 1L
    // The receipt was a number.
    bench.ways["b1 completed"] = NoTime
    ignore(desk.receive(answered("b1", Completed(receipt))))
    shape("\"receipt\":\"text\"", "\"receipt\":\"whole number\"")
    round()
    assert_eq(left(desk), [
      ("Paid", "told_otherwise: sum, amount"),
      ("Paid", "told_otherwise: more"),
      ("Collect", "told_otherwise: receipt"),
    ])
    assert_eq(bench.did, [])
  })
}
