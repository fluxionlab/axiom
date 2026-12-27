///|
let clerk : @plan.ByPlan = by(Account, "clerk")

///|
/// What is left for somebody: the declaration and why.
async fn left(desk : Desk) -> Array[(String, String)] {
  desk.leftovers(clerk).map(l => (l.at, l.why))
}

///|
async test "what is received is done once, however often it is sent" {
  on_both("once", async fn(bench) {
    let desk = bench.process()
    assert_eq(told(desk.receive(paid("a", 5L))), "done")
    // The letter is another one, and what it says is the same.
    assert_eq(told(desk.receive(paid("a", 5L, letter="second"))), "done before")
    assert_eq(told(desk.receive(answered("b1", Completed(receipt)))), "done")
    assert_eq(
      told(desk.receive(answered("b1", Completed(receipt)))),
      "done before",
    )
    assert_eq(bench.did, ["a 5", "b1 completed"])
    assert_eq(bench.lines(), 2L)
    assert_eq(left(desk), [])
  })
}

///|
async test "what cannot be done stays, and stands before what comes after it" {
  on_both("stays", async fn(bench) {
    let desk = bench.process()
    bench.ways["a 5"] = Breaks
    assert_eq(told(desk.receive(paid("a", 5L))), "waiting")
    bench.now += 1L
    // It has nothing to do with the first, but nobody can know that.
    assert_eq(told(desk.receive(paid("b", 6L))), "waiting")
    assert_eq(bench.did, [])
    bench.ways.clear()
    // Another process, without anybody sending it again.
    let other = bench.process()
    let round = other.received_round(Counts::new(), @run.Halt::new())
    assert_eq(round, { did: 2, more: false, next_at: None, })
    assert_eq(bench.did, ["a 5", "b 6"])
  })
}

///|
async test "a refusal is an end: it is left for somebody and holds nothing up" {
  on_both("refused", async fn(bench) {
    let desk = bench.process()
    bench.ways["a 5"] = Says("moved_on")
    assert_eq(told(desk.receive(paid("a", 5L))), "moved_on")
    bench.now += 1L
    assert_eq(told(desk.receive(paid("b", 6L))), "done")
    assert_eq(left(desk), [("Paid", "moved_on")])
    // Sent again it is tried again.
    assert_eq(told(desk.receive(paid("a", 5L))), "moved_on")
    bench.ways.clear()
    assert_eq(told(desk.receive(paid("a", 5L))), "done")
    assert_eq(left(desk), [])
    assert_eq(bench.did, ["b 6", "a 5"])
  })
}

///|
async test "after so many failures, each long enough after the last, it is given up" {
  on_both("given_up", async fn(bench) {
    let desk = bench.process()
    let counts : Counts = Counts::new()
    let halt = @run.Halt::new()
    bench.ways["a 5"] = Breaks
    assert_eq(told(desk.receive(paid("a", 5L))), "waiting")
    bench.now += 1L
    assert_eq(told(desk.receive(paid("b", 6L))), "waiting")
    // Close together they count as one.
    for _ in 0..<10 {
      let round = desk.received_round(counts, halt)
      assert_eq(round.did, 0)
      assert_eq(round.next_at, Some(bench.now + 60_000L))
      bench.now += 100L
    }
    bench.now += 60_000L
    assert_eq(desk.received_round(counts, halt).did, 0)
    assert_eq(bench.did, [])
    bench.now += 60_000L
    assert_eq(desk.received_round(counts, halt).did, 2)
    assert_eq(bench.did, ["b 6"])
    assert_eq(left(desk), [("Paid", "gave_up")])
  })
}

///|
/// Tries it, and the process ends in the middle.
async fn Bench::dies(self : Bench) -> Unit {
  let hold = Hold::none()
  let desk = self.process(hold~)
  let there = Ref(false)
  hold.landed = Some(async fn() {
    there.val = true
    @async.sleep(60_000)
  })
  @async.with_task_group(async fn(group) {
    let task = group.spawn(
      () => desk.received_round(Counts::new(), @run.Halt::new()),
      allow_failure=true,
    )
    // Where it is not even begun with, it comes back by itself.
    while !there.val && task.try_wait() is None {
      @async.sleep(5)
    }
    task.cancel()
  })
}

///|
async test "what ends the process three times is given up too" {
  on_both("ends", async fn(bench) {
    let desk = bench.process()
    bench.ways["a 5"] = Breaks
    assert_eq(told(desk.receive(paid("a", 5L))), "waiting")
    bench.ways.clear()
    // The first try was counted a moment ago.
    for _ in 0..<3 {
      bench.now += 60_000L
      bench.dies()
    }
    assert_eq(bench.lines(), 0L)
    // Until then somebody might still be at it.
    bench.now += 60_000L
    assert_eq(desk.received_round(Counts::new(), @run.Halt::new()), {
      did: 1,
      more: false,
      next_at: None,
    })
    assert_eq(bench.lines(), 0L)
    assert_eq(left(desk), [("Paid", "gave_up")])
  })
}

///|
async test "a process that ended twice, one after the other within a minute, counts once" {
  on_both("ends_close", async fn(bench) {
    let desk = bench.process()
    bench.ways["a 5"] = Breaks
    assert_eq(told(desk.receive(paid("a", 5L))), "waiting")
    bench.ways.clear()
    bench.now += 60_000L
    for _ in 0..<5 {
      bench.dies()
      bench.now += 100L
    }
    assert_eq(desk.received_round(Counts::new(), @run.Halt::new()).did, 1)
    assert_eq(bench.did, ["a 5"])
  })
}

///|
async test "another telling of the same thing is kept, and somebody chooses" {
  on_both("differs", async fn(bench) {
    let desk = bench.process()
    bench.ways["a 5"] = Says("too_little")
    assert_eq(told(desk.receive(paid("a", 5L))), "too_little")
    bench.now += 1L
    assert_eq(told(desk.receive(paid("a", 50L))), "kept_for_review")
    assert_eq(told(desk.receive(paid("a", 50L))), "kept_for_review")
    // Whose it is counts as well.
    bench.now += 1L
    assert_eq(told(desk.receive(paid("a", 5L, payer="Bob"))), "kept_for_review")
    // It holds nothing up.
    assert_eq(told(desk.receive(paid("b", 6L))), "done")
    let there = desk.leftovers(clerk)
    assert_eq(there.map(l => l.why), ["too_little", "differs", "differs"])
    assert_eq(told(desk.try_again(clerk, there[1].id)), "done")
    // Then the others cannot be done any more.
    bench.ways.clear()
    for i in [0, 2] {
      assert_eq(told(desk.try_again(clerk, there[i].id)), "already_done")
      desk.close(clerk, there[i].id, "the other one was right")
    }
    assert_eq(left(desk), [])
    assert_eq(told(desk.try_again(clerk, there[0].id)), "already_closed")
    assert_eq(told(desk.try_again(clerk, there[1].id)), "already_done")
    assert_eq(told(desk.try_again(clerk, "nothing")), "not_found")
    assert_eq(bench.did, ["b 6", "a 50"])
  })
}

///|
async test "closing the wrong telling leaves the way free for the right one" {
  on_both("wrong", async fn(bench) {
    let desk = bench.process()
    bench.ways["a 5"] = Breaks
    assert_eq(told(desk.receive(paid("a", 5L))), "waiting")
    bench.now += 1L
    assert_eq(told(desk.receive(paid("a", 50L))), "kept_for_review")
    let right = desk.leftovers(clerk)[0].id
    // The first may be done at any moment.
    assert_eq(told(desk.try_again(clerk, right)), "kept_waiting")
    bench.now += 3_600_000L
    let wrong = desk.leftovers(clerk)[0]
    assert_eq(wrong.why, "still_tried")
    desk.close(clerk, wrong.id, "a slip")
    assert_eq(told(desk.try_again(clerk, right)), "done")
    assert_eq(told(desk.receive(paid("a", 5L))), "already_closed")
    assert_eq(told(desk.receive(paid("a", 50L))), "done before")
    assert_eq(bench.did, ["a 50"])
    assert_eq(left(desk), [])
  })
}

///|
async test "an answer under a key nobody has sent is not kept" {
  on_both("key", async fn(bench) {
    let desk = bench.process()
    for
      key in [
        "",
        request_key("Collect", { entity: "Bill", id: "", }),
        request_key("Collect", { entity: "Bill", id: "b3", }),
        request_key("Other", { entity: "Bill", id: "b1", }),
        request_key("Collect", { entity: "Other", id: "b1", }),
      ] {
      let heard = desk.receive(
        Answered(
          process="Collect",
          by=by(System, "system"),
          key~,
          Completed(receipt),
        ),
      )
      assert_eq((key, told(heard)), (key, "not_found"))
    }
    assert_eq(bench.lines(), 0L)
  })
}

///|
async test "what is left is for those who were named, and closed it tells by whom and why, or that nobody says why" {
  on_both("clerks", async fn(bench) {
    let desk = bench.process()
    bench.ways["a 5"] = Says("moved_on")
    assert_eq(told(desk.receive(paid("a", 5L))), "moved_on")
    let id = desk.leftovers(clerk)[0].id
    let guest = by(Account, "guest")
    let mut refused = 0
    let _ = desk.leftovers(guest) catch {
      @run.Stop::Refused({ code: "not_allowed", }, ..) => {
        refused += 1
        []
      }
      err => raise err
    }
    let _ = desk.try_again(guest, id) catch {
      @run.Stop::Refused({ code: "not_allowed", }, ..) => {
        refused += 1
        Waiting
      }
      err => raise err
    }
    desk.close(guest, id, "why") catch {
      @run.Stop::Refused({ code: "not_allowed", }, ..) => refused += 1
      err => raise err
    }
    assert_eq(refused, 3)
    assert_eq(left(desk), [("Paid", "moved_on")])
    let why = async fn() {
      bench.one_word("SELECT \"reason\" FROM \"_Received_\"")
    }
    desk.close(clerk, id, " ")
    assert_eq(left(desk), [])
    assert_eq(why(), "clerk clerk: NO REASON is given")
  })
}

///|
async test "what is still tried after an hour is told, and can be closed" {
  on_both("hour", async fn(bench) {
    let desk = bench.process()
    bench.ways["a 5"] = Breaks
    assert_eq(told(desk.receive(paid("a", 5L))), "waiting")
    bench.now += 3_599_999L
    assert_eq(left(desk), [])
    bench.now += 1L
    assert_eq(left(desk), [("Paid", "still_tried")])
    desk.close(clerk, desk.leftovers(clerk)[0].id, "it never works")
    assert_eq(desk.received_round(Counts::new(), @run.Halt::new()), {
      did: 0,
      more: false,
      next_at: None,
    })
  })
}

///|
async test "an older version keeps what it is told and leaves it to the new one" {
  on_both("older", async fn(bench) {
    let desk = bench.process()
    let counts : Counts = Counts::new()
    bench.ways["a 5"] = Older
    assert_eq(told(desk.receive(paid("a", 5L))), "waiting")
    for _ in 0..<5 {
      bench.now += 60_000L
      assert_eq(desk.received_round(counts, @run.Halt::new()).did, 0)
    }
    bench.ways.clear()
    assert_eq(desk.received_round(counts, @run.Halt::new()).did, 1)
    assert_eq(bench.did, ["a 5"])
  })
}

///|
async test "an older version writes nothing but what it is told" {
  on_both("older_writes", async fn(bench) {
    let desk = bench.process()
    bench.ways["a 5"] = Says("moved_on")
    assert_eq(told(desk.receive(paid("a", 5L))), "moved_on")
    let id = desk.leftovers(clerk)[0].id
    bench.older(true)
    assert_eq(told(desk.receive(paid("b", 6L))), "waiting")
    let mut outdated = 0
    let count = (err : Error) => {
      guard err is @run.Stop::Outdated else { raise err }
      outdated += 1
    }
    let _ = desk.received_round(Counts::new(), @run.Halt::new()) catch {
      err => {
        count(err)
        { did: 0, more: false, next_at: None, }
      }
    }
    let _ = desk.try_again(clerk, id) catch {
      err => {
        count(err)
        Waiting
      }
    }
    desk.close(clerk, id, "why") catch {
      err => count(err)
    }
    assert_eq(outdated, 3)
    assert_eq(bench.did, [])
    bench.older(false)
    assert_eq(left(desk), [("Paid", "moved_on")])
    assert_eq(desk.received_round(Counts::new(), @run.Halt::new()).did, 1)
    assert_eq(bench.did, ["b 6"])
  })
}

///|
async test "what the database has no time for was not tried" {
  on_both("no_time", async fn(bench) {
    let desk = bench.process()
    let counts : Counts = Counts::new()
    bench.ways["a 5"] = NoTime
    assert_eq(told(desk.receive(paid("a", 5L))), "waiting")
    for _ in 0..<20 {
      bench.now += 60_000L
      assert_eq(desk.received_round(counts, @run.Halt::new()).did, 0)
    }
    bench.ways.clear()
    assert_eq(desk.received_round(counts, @run.Halt::new()).did, 1)
    assert_eq(bench.did, ["a 5"])
  })
}

///|
async test "postgres: two that close the same: one of them has" {
  on_postgres("two_close", async fn(bench) {
    let hold = Hold::none()
    let one = bench.process(hold~)
    let two = bench.process()
    bench.ways["a 5"] = Says("moved_on")
    assert_eq(told(two.receive(paid("a", 5L))), "moved_on")
    let id = two.leftovers(clerk)[0].id
    let answer = Ref("")
    @async.with_task_group(async fn(group) {
      hold.landed = None
      // The first pause is that of asking who may: `close` writes in one transaction.
      hold.kept = Some(async fn() {
        group.spawn_bg(async fn() {
          two.close(clerk, id, "second") catch {
            @run.Stop::Refused(why, ..) => answer.val = why.code
            err => raise err
          }
        })
        bench.waits(1L)
      })
      one.close(clerk, id, "first")
    })
    assert_eq(answer.val, "already_closed")
    let rows = bench.driver.query("SELECT \"reason\" FROM \"_Received_\"", [])
    assert_true(rows[0].get_at(0) is Some(Text("clerk clerk: first")))
  })
}

///|
async test "a round takes up nothing more once it is told to stop" {
  on_both("halt", async fn(bench) {
    let desk = bench.process()
    bench.ways["a 5"] = Breaks
    assert_eq(told(desk.receive(paid("a", 5L))), "waiting")
    bench.ways.clear()
    let halt = @run.Halt::new()
    halt.ask()
    assert_eq(desk.received_round(Counts::new(), halt), {
      did: 0,
      more: true,
      next_at: None,
    })
    assert_eq(bench.did, [])
  })
}

///|
async test "postgres: whoever asks what came first waits for what is being written down" {
  on_postgres("first", async fn(bench) {
    let hold = Hold::none()
    let one = bench.process(hold~)
    let two = bench.process()
    let answer = Ref("")
    @async.with_task_group(async fn(group) {
      hold.kept = Some(async fn() {
        // It bears the time 1000 and nobody can see it yet.
        bench.now += 1L
        group.spawn_bg(async fn() {
          answer.val = told(two.receive(paid("b", 6L)))
        })
        bench.waits(1L)
      })
      assert_true(told(one.receive(paid("a", 5L))) is ("done" | "done before"))
    })
    assert_eq(answer.val, "done")
    assert_eq(bench.did, ["a 5", "b 6"])
    assert_eq(bench.lines(), 2L)
  })
}

///|
async test "postgres: the time of what is received is taken once the lock is held" {
  on_postgres("time", async fn(bench) {
    let desk = bench.process()
    let asking = bench.driver.begin_transaction(ReadCommitted)
    inbox_lock(asking, alone=true)
    @async.with_task_group(async fn(group) {
      group.spawn_bg(async fn() {
        assert_eq(told(desk.receive(paid("a", 5L))), "done")
      })
      bench.waits(1L)
      // Whoever asks has seen that there was nothing up to now.
      bench.now = 5000L
      bench.driver.commit(asking)
    })
    let rows = bench.driver.query("SELECT \"at\" FROM \"_Received_\"", [])
    assert_true(rows[0].get_at(0) is Some(Int(5000L)))
  })
}

///|
async test "postgres: two processes that are told the same thing at once do it once" {
  on_postgres("same", async fn(bench) {
    let hold = Hold::none()
    let one = bench.process(hold~)
    let two = bench.process()
    let answer = Ref("")
    @async.with_task_group(async fn(group) {
      hold.landed = Some(async fn() {
        group.spawn_bg(async fn() {
          answer.val = told(two.receive(paid("a", 5L)))
        })
        bench.waits(1L)
      })
      assert_eq(told(one.receive(paid("a", 5L))), "done")
    })
    assert_eq(answer.val, "done before")
    assert_eq(bench.lines(), 1L)
  })
}

///|
/// The second is told while the first is written down and not yet committed. From then on nobody waits for
/// anybody, and each does first whatever came before its own: which of the two does the first is a matter
/// of who is quicker. So it is said here. The other one stands still until that one is through.
async fn Bench::at_once(
  self : Bench,
  first : Told,
  second : Told,
  quicker~ : Int32,
) -> String {
  let (hold, other) = (Hold::none(), Hold::none())
  let one = self.process(hold~)
  let two = self.process(hold=other)
  let (mine, answer) = (Ref(""), Ref(""))
  let until = (there : Ref[String]) => {
    Some(async fn() {
      while there.val == "" {
        @async.sleep(5)
      }
    })
  }
  @async.with_timeout(60_000, () => {
    @async.with_task_group(async fn(group) {
      if quicker == 1 {
        // Not before its own is committed: the first could not be looked for while it is being written.
        other.kept = Some(() => other.begins = until(mine))
      }
      hold.kept = Some(async fn() {
        group.spawn_bg(async fn() { answer.val = told(two.receive(second)) })
        self.waits(1L)
        if quicker == 2 {
          hold.begins = until(answer)
        }
      })
      mine.val = told(one.receive(first))
    })
  })
  "\{mine.val}, \{answer.val}"
}

///|
async test "postgres: of two tellings that arrive at once one counts" {
  for quicker in 1..<=2 {
    on_postgres("tellings_\{quicker}", async fn(bench) {
      // Whoever comes to it second is told that it was done.
      let (own, the_first) = if quicker == 1 {
        ("done, done before", "done")
      } else {
        ("done before, done", "done before")
      }
      assert_eq(bench.at_once(paid("a", 5L), paid("a", 5L), quicker~), own)
      assert_eq(bench.did, ["a 5"])
      assert_eq(
        bench.at_once(
          answered("b1", failed("no")),
          answered("b1", failed("never")),
          quicker~,
        ),
        "\{the_first}, kept_for_review",
      )
      assert_eq(bench.did, ["a 5", "b1 failed no"])
      assert_eq(bench.lines(), 2L)
    })
  }
}

///|
async test "postgres: the last attempt is not given up while it is under way" {
  on_postgres("under_way", async fn(bench) {
    let desk = bench.process()
    bench.ways["a 5"] = Breaks
    assert_eq(told(desk.receive(paid("a", 5L))), "waiting")
    bench.ways.clear()
    for _ in 0..<2 {
      bench.now += 60_000L
      bench.dies()
    }
    bench.now += 60_000L
    let hold = Hold::none()
    let one = bench.process(hold~)
    @async.with_task_group(async fn(group) {
      hold.landed = Some(async fn() {
        group.spawn_bg(async fn() {
          let round = desk.received_round(Counts::new(), @run.Halt::new())
          ignore(round)
        })
        bench.waits(1L)
      })
      assert_eq(one.received_round(Counts::new(), @run.Halt::new()).did, 1)
    })
    assert_eq(bench.did, ["a 5"])
    assert_eq(left(desk), [])
  })
}

///|
async test "an answer for a row that is gone, or has gone on, is on record" {
  on_both("nowhere", async fn(bench) {
    let desk = bench.process()
    ignore(bench.driver.execute("DELETE FROM \"Bill\" WHERE \"id\" = 'b1'", []))
    ignore(
      bench.driver.execute(
        "UPDATE \"Bill\" SET \"state\" = 'Off' WHERE \"id\" = 'b2'",
        [],
      ),
    )
    for id in ["b1", "b2"] {
      guard desk.receive(answered(id, Completed(receipt))) is Done(o) &&
        o.nowhere else {
        fail("not received")
      }
    }
    // For the row that has gone on the process says that it is enough to record it.
    assert_eq(left(desk), [("Collect", "nowhere")])
    assert_eq(desk.received_round(Counts::new(), @run.Halt::new()).did, 0)
    // The other side changes its mind about a row that is gone: that ends too.
    guard desk.receive(answered("b1", Failed(code="x", message=""))) is Done(o) &&
      o.nowhere else {
      fail("not received")
    }
    assert_eq(desk.received_round(Counts::new(), @run.Halt::new()).did, 0)
    assert_eq(bench.did, [])
  })
}

///|
/// One is ending it, and has not committed, when the other finds that it is refused.
async fn ends_while_refused(
  name : String,
  ends : async (Desk, @land.Received) -> Unit,
  then : String,
) -> Unit {
  on_postgres(name, async fn(bench) {
    let hold = Hold::none()
    let one = bench.process(hold~)
    bench.ways["a 5"] = NoTime
    assert_eq(told(one.receive(paid("a", 5L))), "waiting")
    let rows = bench.driver.query("SELECT \"id\" FROM \"_Received_\"", [])
    guard rows[0].get_at(0) is Some(Text(id)) else { fail("no id") }
    let it = one.look(id)
    @async.with_task_group(async fn(group) {
      let ending = Ref(false)
      let two : Desk = {
        ..bench.process(),
        dispatch: async fn(_) {
          hold.kept = Some(async fn() {
            ending.val = true
            bench.waits(1L)
          })
          group.spawn_bg(() => ends(one, it))
          while !ending.val {
            @async.sleep(5)
          }
          raise @run.Refused({ code: "moved_on", }, at="a rule", about=None)
        },
      }
      assert_eq(told(two.receive(paid("a", 5L))), then)
    })
  })
}

///|
async test "postgres: who could not do it does not end it otherwise than somebody has" {
  ends_while_refused(
    "end_closed",
    (one, it) => one.close(clerk, it.id, "enough"),
    "already_closed",
  )
  // One that was given up keeps timers waiting, one that is refused does not.
  ends_while_refused(
    "end_given_up",
    (one, it) => assert_true(one.conclude(it, GaveUp)),
    "kept_for_review",
  )
}

///|
async test "two tellings that differ by one in a great number are two" {
  on_both("great", async fn(bench) {
    let desk = bench.process()
    assert_eq(told(desk.receive(paid("a", 9007199254740993L))), "done")
    assert_eq(told(desk.receive(paid("a", 9007199254740993L))), "done before")
    assert_eq(
      told(desk.receive(paid("a", 9007199254740992L))),
      "kept_for_review",
    )
    assert_eq(bench.did, ["a 9007199254740993"])
  })
}

///|
async test "what is changed while it is being written down is kept as it was told" {
  on_both("changed", async fn(bench) {
    let hold = Hold::none()
    let desk = bench.process(hold~)
    guard paid("a", 5L) is Reported(interaction~, by~, cells~) else {
      fail("no report")
    }
    hold.begins = Some(fn() {
      cells["amount"] = Int(6L)
      cells["number"] = Text("b")
    })
    assert_eq(told(desk.receive(Reported(interaction~, by~, cells~))), "done")
    assert_eq(bench.did, ["a 5"])
    assert_eq(told(desk.receive(paid("a", 5L))), "done before")
  })
}

///|
async test "an answer that comes after somebody was erased is kept without what is his" {
  on_both("erased_by_then", async fn(bench) {
    let given = []
    let inner = bench.process()
    let desk = {
      ..inner,
      dispatch: cause => {
        if cause is Answered(host~, Completed(cells), ..) {
          given.push((host.id, cells.get("by")))
        }
        (inner.dispatch)(cause)
      },
    }
    let kept = async fn() {
      bench.driver.query("SELECT \"item\" FROM \"_Personal_\"", []).length()
    }
    let signed = receipt_with("by", Text("Ann"))
    bench.ways["b1 completed"] = NoTime
    bench.ways["b2 completed"] = NoTime
    assert_eq(told(desk.receive(answered("b1", Completed(signed)))), "waiting")
    assert_eq(kept(), 1)
    bench.run(
      "INSERT INTO \"_Erasing_\" (\"who\", \"id\", \"event\") VALUES ('Firm', 'fb2', 'e')",
    )
    assert_eq(told(desk.receive(answered("b2", Completed(signed)))), "waiting")
    assert_eq(kept(), 1)
    // The first stands before the second, so it is tried again.
    assert_eq(given, [("b1", Some(Text("Ann"))), ("b1", Some(Text("Ann")))])
    // What was put down before that does not go into a row any more either.
    bench.run(
      "INSERT INTO \"_Erasing_\" (\"who\", \"id\", \"event\") VALUES ('Firm', 'fb1', 'e')",
    )
    given.clear()
    // The rest of it is done.
    bench.ways.clear()
    assert_eq(desk.received_round(Counts::new(), @run.Halt::new()).did, 2)
    assert_eq(bench.did, ["b1 completed", "b2 completed"])
    assert_eq(given, [("b1", Some(Gone)), ("b2", Some(Gone))])
  })
}

///|
async test "postgres: whoever is erased while an answer with something of his is written down" {
  on_postgres("erased_meanwhile", async fn(bench) {
    let hold = Hold::none()
    let desk = bench.process(hold~)
    bench.ways["b1 completed"] = NoTime
    let left = async fn() {
      bench.driver
      .query("SELECT 1 FROM \"_Personal_\" WHERE \"who\" = 'Firm'", [])
      .length()
    }
    @async.with_task_group(async fn(group) {
      // It is seen that he is not erased, and nothing of it is committed.
      hold.kept = Some(async fn() {
        group.spawn_bg(async fn() {
          @driver.with_transaction(@kernel.Cap::mint(), bench.driver, async fn(
            tx,
          ) {
            // As the dispatch that erases him does.
            let _ = tx.query(
              "SELECT 1 FROM \"Firm\" WHERE \"id\" = 'fb1' FOR UPDATE",
              [],
            )
            for
              sql in [
                "INSERT INTO \"_Erasing_\" (\"who\", \"id\", \"event\") VALUES ('Firm', 'fb1', 'e')",
                "DELETE FROM \"_Personal_\" WHERE \"who\" = 'Firm' AND \"id\" = 'fb1'",
              ] {
              let _ = tx.execute(sql, [])
            }
          })
        })
        bench.waits(1L)
      })
      let signed = receipt_with("by", Text("Ann"))
      assert_eq(
        told(desk.receive(answered("b1", Completed(signed)))),
        "waiting",
      )
    })
    assert_true(hold.kept is None)
    assert_eq(left(), 0)
  })
}

///|
async test "nobody can try out who was behind a report" {
  on_both("no_guess", async fn(bench) {
    let plain = bench.process()
    let asks = plain.program.asks.map(ask => {
      ..ask,
      items: ask.items.map(i => {
        if i.name == "number" {
          { ..i, ty: Personal(i.ty, on_record=false), }
        } else {
          i
        }
      }),
    })
    let desk = {
      ..plain,
      program: { ..plain.program, asks, digest_keys: ["phones"], },
      digest: (name, text) => @digest.sha256_hex("of \{name}: \{text}"),
    }
    // One is done, one is refused, one is still to be done.
    bench.ways["b 5"] = Says("not_now")
    bench.ways["c 5"] = NoTime
    for number in ["a", "b", "c"] {
      ignore(desk.receive(paid(number, 5L)))
    }
    let rows = bench.driver.query("SELECT \"their_key\" FROM \"_Received_\"", [])
    assert_eq(rows.length(), 3)
    for number in ["a", "b", "c"] {
      guard paid(number, 5L) is Reported(cells~, ..) else { fail("no report") }
      let tried = plain.report_key("Paid", cells)
      assert_true(rows.iter().all(row => row.get_at(0) != Some(Text(tried))))
      // And it is known again.
      assert_true(
        rows
        .iter()
        .any(row => {
          row.get_at(0) == Some(Text(try! desk.report_key("Paid", cells)))
        }),
      )
    }
    let none = { ..desk, program: { ..desk.program, digest_keys: [], }, }
    let mut broken = false
    ignore(none.receive(paid("d", 5L))) catch {
      @run.Stop::Broken(_) => broken = true
      err => raise err
    }
    assert_true(broken)
  })
}

///|
async test "an answer the dispatch finds nothing to do for, and does not end, is left to somebody" {
  on_both("no_end", async fn(bench) {
    let desk = {
      ..bench.process(),
      dispatch: _ => { ..nothing_done, nowhere: true, },
    }
    assert_eq(
      told(desk.receive(answered("b1", Completed(receipt)))),
      "kept_for_review",
    )
    assert_eq(left(desk), [("Collect", "earlier_not_done")])
    assert_eq(desk.received_round(Counts::new(), @run.Halt::new()).did, 0)
  })
}

///|
/// The database refuses to write this into a table.
async fn Bench::forbids(self : Bench, table : String, when_ : String) -> Unit {
  let how = if table == "_Trouble_" { "INSERT" } else { "UPDATE" }
  if self.driver.dialect() is Postgres {
    self.run(
      "CREATE FUNCTION no() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN RAISE EXCEPTION ''no''; END'",
    )
    self.run(
      "CREATE TRIGGER no BEFORE \{how} ON \"\{table}\" FOR EACH ROW WHEN (\{when_}) EXECUTE FUNCTION no()",
    )
  } else {
    self.run(
      "CREATE TRIGGER no BEFORE \{how} ON \"\{table}\" WHEN \{when_} BEGIN SELECT RAISE(ABORT, 'no'); END",
    )
  }
}

///|
async fn Bench::allows(self : Bench, table : String) -> Unit {
  self.run(
    if self.driver.dialect() is Postgres {
      "DROP TRIGGER no ON \"\{table}\""
    } else {
      "DROP TRIGGER no"
    },
  )
}

///|
/// Rounds a minute apart, and what each has done; -1 for one that only tells what went wrong.
async fn rounds(
  bench : Bench,
  n : Int32,
  round : async () -> @run.Round,
) -> Array[Int32] {
  let out = []
  for _ in 0..<n {
    out.push(
      round().did catch {
        @run.Stop::Broken(_) => -1
        err => raise err
      },
    )
    bench.now += 60_000L
  }
  out
}

///|
async test "what goes wrong and cannot even be written down holds up nothing for ever" {
  on_both("aside", async fn(bench) {
    let desk = bench.process()
    let counts = Counts::new()
    let round = async fn() { desk.received_round(counts, @run.Halt::new()) }
    bench.ways["b 5"] = Breaks
    bench.forbids("_Received_", "NEW.\"conclusion\" = 'gave_up'")
    for number in ["a", "b", "c"] {
      ignore(desk.receive(paid(number, 5L)))
      bench.now += 1L
    }
    assert_eq(bench.did, ["a 5"])
    let did = rounds(bench, 6, round)
    // It is told, and what came after it is done.
    assert_true(did.contains(-1))
    assert_eq(bench.did, ["a 5", "c 5"])
    // The same process does it once it can be done.
    bench.allows("_Received_")
    bench.ways.clear()
    ignore(rounds(bench, 2, round))
    assert_eq(bench.did, ["a 5", "c 5", "b 5"])
    assert_eq(counts.aside.length(), 0)
  })
}

///|
async test "a timer that goes wrong and of which nobody can be told holds up no other for ever" {
  on_both("aside_timer", async fn(bench) {
    let desk = bench.process()
    let counts = Counts::new()
    let round = async fn() { desk.due_round(counts, @run.Halt::new()) }
    bench.sets("b1", "lapses", bench.now)
    bench.sets("b2", "lapses", bench.now + 1L)
    bench.now += 1L
    bench.ways["b1 Lapse"] = Breaks
    bench.forbids("_Trouble_", "NEW.\"kind\" = 'gave_up'")
    let did = rounds(bench, 6, round)
    assert_true(did.contains(-1))
    assert_eq(bench.did, ["b2 Lapse"])
    bench.allows("_Trouble_")
    bench.ways.clear()
    ignore(rounds(bench, 2, round))
    assert_eq(bench.did, ["b2 Lapse", "b1 Lapse"])
  })
}

///|
async test "whose an answer is, is known while it waits; closing it leaves nothing of him" {
  on_both("whose", async fn(bench) {
    let desk = bench.process()
    let kept = async fn() {
      bench.driver
      .query("SELECT \"who\", \"id\" FROM \"_Personal_\"", [])
      .map(r => (r.get_at(0), r.get_at(1)))
    }
    bench.ways["b1 completed"] = Says("not_now")
    let signed = receipt_with("by", Text("Ann"))
    assert_eq(told(desk.receive(answered("b1", Completed(signed)))), "not_now")
    assert_eq(kept(), [(Some(Text("Firm")), Some(Text("fb1")))])
    // It can still be done, with all that was in it.
    let id = desk.leftovers(clerk)[0].id
    assert_eq(told(desk.try_again(clerk, id)), "not_now")
    assert_eq(kept().length(), 1)
    desk.close(clerk, id, "no use")
    assert_eq(kept(), [])
  })
}

///|
async test "left out and given as nothing are one telling, in a report and in an answer" {
  on_both("left_out", async fn(bench) {
    let desk = bench.process()
    guard paid("a", 5L) is Reported(interaction~, by~, cells~) else {
      fail("a report")
    }
    cells.remove("bill")
    assert_eq(told(desk.receive(Reported(interaction~, by~, cells~))), "done")
    assert_eq(told(desk.receive(paid("a", 5L))), "done before")
    assert_eq(bench.lines(), 1L)
    let short = receipt.copy()
    short.remove("by")
    assert_eq(told(desk.receive(answered("b1", Completed(short)))), "done")
    assert_eq(
      told(desk.receive(answered("b1", Completed(receipt_with("by", Null))))),
      "done before",
    )
  })
}

///|
async test "several that are told at once in one process are done one after the other, and each is told what came of it" {
  on_both("in_line", async fn(bench) {
    let hold = Hold::none()
    let desk = bench.process(hold~, line=Line::new())
    bench.ways["c 7"] = Says("too_little")
    let answers : Map[String, String] = Map([])
    let told_at_once = async fn(all : Array[(String, Int64)]) {
      @async.with_task_group(group => {
        for one in all {
          group.spawn_bg(async fn() {
            answers[one.0] = told(desk.receive(paid(one.0, one.1)))
          })
        }
      })
    }
    told_at_once([("a", 5L), ("b", 6L), ("c", 7L), ("d", 8L)])
    assert_eq(["a", "b", "c", "d"].map(name => answers[name]), [
      "done", "done", "too_little", "done",
    ])
    assert_eq(bench.did.length(), 3)
    assert_eq(bench.lines(), 3L)
    // Where one does not end, whatever was told after it waits, and nobody waits for his turn for ever.
    bench.ways["e 1"] = Breaks
    told_at_once([("e", 1L)])
    told_at_once([("f", 2L), ("g", 3L)])
    assert_eq(["e", "f", "g"].map(name => answers[name]), [
      "waiting", "waiting", "waiting",
    ])
    bench.ways.clear()
    assert_eq(desk.received_round(Counts::new(), @run.Halt::new()).did, 3)
    assert_true(desk.line is Some(line) && line.waiting.is_empty())
  })
}
