// Which of the answers about one row came first, and which timers come before them, are two questions: the one
// goes by the order in which they were put down, the other by the moment at which each was received.

///|
const Hour : Int64 = 3_600_000

///|
/// Puts it down and goes no farther, as if the database had no time for it.
async fn Bench::put_down(
  self : Bench,
  desk : Desk,
  told_ : Told,
  what : String,
) -> Unit {
  self.ways[what] = NoTime
  let quiet : Desk = { ..desk, program: { ..desk.program, timers: [], }, }
  assert_eq(told(quiet.receive(told_)), "waiting")
  self.ways.remove(what)
}

///|
/// What is done by whoever comes next: with an answer of his own, or in his rounds.
async fn Bench::goes_on(self : Bench, one : Runs, way : String) -> Unit {
  match way {
    "receive" => assert_eq(told(one.desk.receive(paid("later", 1L))), "done")
    "received" => ignore(one.desk.received_round(one.counts, @run.Halt::new()))
    _ => ignore(one.due())
  }
  self.did.retain(what => what != "later 1")
}

///|
async test "what takes an answer back at the very moment of a timer comes before it, as the answer did" {
  on_both("same_moment", async fn(bench) {
    let one = bench.runs()
    // Of another row, so that it goes off whatever becomes of the first.
    bench.sets("b2", "reminds", 1000L)
    assert_eq(
      told(one.desk.receive(answered("b1", Completed(receipt)))),
      "done",
    )
    assert_eq(told(one.desk.receive(answered("b1", failed("no")))), "done")
    assert_eq(
      told(one.desk.receive(answered("b1", failed("no")))),
      "done before",
    )
    assert_eq(bench.did, ["b1 completed", "b1 turned failed no"])
    assert_eq(one.due(), 1)
    assert_eq(bench.did, ["b1 completed", "b1 turned failed no", "b2 Remind"])
    // Each stands there under the moment at which it was received.
    assert_eq(
      bench.driver
      .query("SELECT \"at\" FROM \"_Received_\"", [])
      .map(r => r.get_at(0)),
      [Some(Int(1000L)), Some(Int(1000L))],
    )
  })
}

///|
async test "what takes an answer back when a timer is due and has not gone off comes after it, but for the very moment" {
  for later in [0L, 1L, 5L] {
    on_both("due_already", async fn(bench) {
      let one = bench.runs()
      assert_eq(
        told(one.desk.receive(answered("b1", Completed(receipt)))),
        "done",
      )
      bench.now += 10L
      bench.sets("b2", "reminds", bench.now)
      bench.now += later
      assert_eq(told(one.desk.receive(answered("b1", failed("no")))), "done")
      ignore(one.due())
      assert_eq(
        bench.did,
        if later == 0L {
          ["b1 completed", "b1 turned failed no", "b2 Remind"]
        } else {
          ["b1 completed", "b2 Remind", "b1 turned failed no"]
        },
      )
    })
  }
}

///|
/// However often it is said, no moment is made up that lies after now.
async test "what is said three times within a moment is done in the order in which it was said, and no timer of the next moment goes off" {
  on_both("three_times", async fn(bench) {
    let one = bench.runs()
    let other : @code.Reply = Completed(receipt_with("receipt", Text("y")))
    bench.sets("b2", "reminds", bench.now + 1L)
    for reply in [@code.Reply::Completed(receipt), failed("no"), other] {
      assert_eq(told(one.desk.receive(answered("b1", reply))), "done")
    }
    assert_eq(one.due(), 0)
    let said = ["b1 completed", "b1 turned failed no", "b1 turned completed"]
    assert_eq(bench.did, said)
    bench.now += 1L
    assert_eq(one.due(), 1)
    assert_eq(bench.did, [..said, "b2 Remind"])
  })
}

///|
async test "no timer goes off early because the clock of whoever took the answer before is ahead" {
  on_both("clock_ahead", async fn(bench) {
    let ahead = bench.process(behind=-Hour)
    let one = bench.runs()
    assert_eq(told(ahead.receive(answered("b1", Completed(receipt)))), "done")
    bench.sets("b2", "reminds", bench.now + Hour / 2L)
    bench.now += 60_000L
    assert_eq(told(one.desk.receive(answered("b1", failed("no")))), "done")
    assert_eq(one.due(), 0)
    assert_eq(bench.did, ["b1 completed", "b1 turned failed no"])
    bench.now += Hour / 2L
    assert_eq(one.due(), 1)
    assert_eq(bench.did, ["b1 completed", "b1 turned failed no", "b2 Remind"])
  })
}

///|
/// By its moment the second would be the first of all, and it cannot be done before the one it takes back.
async test "an answer nobody has had time for is done before the one that takes it back, though it has a later moment" {
  for way in ["receive", "received", "due"] {
    on_both("first_in_line_\{way}", async fn(bench) {
      let one = bench.runs()
      bench.put_down(
        bench.process(behind=-Hour),
        answered("b1", Completed(receipt)),
        "b1 completed",
      )
      bench.now += 10L
      bench.put_down(one.desk, answered("b1", failed("no")), "b1 completed")
      // One that comes before both of them, one at the moment of the second, and one long after it.
      bench.sets("b2", "lapses", bench.now)
      bench.sets("b2", "reminds", bench.now - 5L)
      bench.now += 10L
      bench.goes_on(one, way)
      bench.goes_on(one, "due")
      assert_eq(bench.did, [
        "b2 Remind", "b1 completed", "b1 turned failed no", "b2 Lapse",
      ])
      assert_eq(left(one.desk), [("Collect", "turned")])
    })
  }
}

///|
/// The first cannot be done, and somebody has to see to it. Until then the second is not done, does not go past
/// it, and keeps nobody waiting: it is left as well, and goes on as soon as he has.
async test "where the answer before could not be done the one that takes it back is left with it, whichever has the later moment" {
  for ahead in [0L, Hour] {
    for sees_to_it in ["closes", "tries"] {
      on_both("left_with_it", async fn(bench) {
        let one = bench.runs()
        bench.ways["b1 completed"] = Says("too_late")
        assert_eq(
          told(
            bench
            .process(behind=-ahead)
            .receive(answered("b1", Completed(receipt))),
          ),
          "too_late",
        )
        bench.now += 10L
        assert_eq(
          told(one.desk.receive(answered("b1", failed("no")))),
          "kept_for_review",
        )
        assert_eq(bench.did, [])
        let there = left(one.desk).map(l => l.1)
        assert_eq(there.length(), 2)
        assert_true(
          there.contains("too_late") && there.contains("earlier_not_done"),
        )
        // What comes after them is done.
        bench.goes_on(one, "received")
        assert_eq(told(one.desk.receive(answered("b2", failed("no")))), "done")
        let first = one.desk
          .leftovers(clerk)
          .iter()
          .find_first(l => l.why == "too_late")
          .unwrap()
        bench.ways.clear()
        if sees_to_it == "closes" {
          one.desk.close(clerk, first.id, "it was a mistake")
        } else {
          assert_eq(told(one.desk.try_again(clerk, first.id)), "done")
        }
        bench.goes_on(one, "received")
        assert_eq(
          bench.did,
          if sees_to_it == "closes" {
            ["b2 failed no", "b1 failed no"]
          } else {
            ["b2 failed no", "b1 completed", "b1 turned failed no"]
          },
        )
      })
    }
  }
}
